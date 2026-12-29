"""Turns Meta webhook events into rows. Every step can safely run twice, because
Meta sends an event again whenever it does not get a 200."""
import asyncio
import hashlib
import hmac
import logging
import mimetypes
from datetime import datetime, timezone

import config
from meta import Meta, describe
from store import Store

log = logging.getLogger("gateway")

_WA_MEDIA = ("image", "video", "audio", "document", "sticker")


def signature_ok(body: bytes, header: str | None) -> bool:
    if not header or not header.startswith("sha256="):
        return False
    return any(
        hmac.compare_digest(hmac.new(s.encode(), body, hashlib.sha256).hexdigest().encode(), header[7:].encode())
        for s in config.APP_SECRETS
    )


def _iso(value, ms: bool = False) -> str | None:
    try:
        return datetime.fromtimestamp(int(value) / (1000 if ms else 1), timezone.utc).isoformat()
    except (TypeError, ValueError, OverflowError, OSError):
        return None


def extension(name: str | None, mime: str) -> str:
    if name and "." in name:
        ext = name.rsplit(".", 1)[1].lower()
        if ext.isascii() and ext.isalnum() and len(ext) <= 5:
            return "." + ext
    return mimetypes.guess_extension(mime) or ""


class Webhook:
    def __init__(self, store: Store, meta: Meta):
        self.store, self.meta = store, meta
        self._tasks: set[asyncio.Task] = set()

    def _background(self, coro) -> None:
        task = asyncio.create_task(coro)
        self._tasks.add(task)
        task.add_done_callback(self._tasks.discard)

    async def drain(self) -> None:
        if self._tasks:
            await asyncio.gather(*list(self._tasks), return_exceptions=True)

    async def handle(self, payload: dict) -> None:
        for entry in payload.get("entry") or []:
            if payload.get("object") == "whatsapp_business_account":
                for change in entry.get("changes") or []:
                    await self._whatsapp(change.get("value") or {})
            elif payload.get("object") == "page":
                if str(entry.get("id")) != config.FB_PAGE_ID:
                    log.warning("Event for a page that is not configured was ignored")
                    continue
                for event in entry.get("messaging") or []:
                    await self._messenger(event)
                for change in entry.get("changes") or []:
                    if change.get("field") == "feed":
                        await self._comment(change.get("value") or {})

    # ── WhatsApp ──
    async def _whatsapp(self, value: dict) -> None:
        if not value.get("messages") and not value.get("statuses"):
            return
        account = str((value.get("metadata") or {}).get("phone_number_id") or "")
        if account != config.WA_PHONE_ID:
            log.warning("Event for a WhatsApp number that is not configured was ignored")
            return

        for msg in value.get("messages") or []:
            kind = msg.get("type") or "unknown"
            if kind in ("reaction", "system", "unsupported") or not msg.get("id"):
                continue
            phone, user_id = msg.get("from"), msg.get("from_user_id")
            name = next((
                (c.get("profile") or {}).get("name") for c in value.get("contacts") or []
                if (phone and c.get("wa_id") == phone) or (user_id and c.get("user_id") == user_id)
            ), None)
            text, attachments, media = _wa_content(kind, msg)
            saved = await self.store.save_message(
                "whatsapp", account, phone, msg["id"], False, text, type=kind, attachments=attachments,
                name=name, wa_user_id=user_id, at=_iso(msg.get("timestamp")))
            if media and saved["is_new"]:
                self._background(self._fetch("whatsapp", saved, attachments, [lambda: self.meta.wa_download(media)]))

        for st in value.get("statuses") or []:
            status = {"played": "read"}.get(st.get("status"), st.get("status"))
            if status not in ("sent", "delivered", "read", "failed"):
                continue
            errors = st.get("errors") or []
            error = describe(errors[0].get("code")) if errors else None
            if not await self._status(st.get("id"), status, error):
                self._background(self._late_status(st.get("id"), status, error))

    async def _status(self, message_id, status, error) -> bool:
        return await self.store.rpc("gateway_set_status", p_channel="whatsapp", p_message_id=message_id, p_status=status, p_error=error)

    async def _late_status(self, message_id, status, error) -> None:
        # The status can arrive before /send has finished saving the message.
        await asyncio.sleep(3)
        await self._status(message_id, status, error)

    # ── Messenger ──
    async def _messenger(self, event: dict) -> None:
        sender = str((event.get("sender") or {}).get("id") or "")
        for field, status in (("delivery", "delivered"), ("read", "read")):
            until = _iso((event.get(field) or {}).get("watermark"), ms=True)
            if until:
                await self.store.rpc("gateway_set_watermark", p_page=config.FB_PAGE_ID, p_psid=sender, p_status=status, p_until=until)

        msg = event.get("message") or {}
        if not msg.get("mid") or msg.get("is_deleted"):
            return
        from_me = bool(msg.get("is_echo"))
        contact = str((event.get("recipient") or {}).get("id") or "") if from_me else sender
        if not contact:
            return
        attachments, sources = [], []
        for a in msg.get("attachments") or []:
            kind = a.get("type") if a.get("type") in ("image", "video", "audio", "file") else "file"
            url = (a.get("payload") or {}).get("url")
            attachments.append({"type": kind, "state": "pending" if url else "failed"})
            sources.append((lambda u: lambda: self.meta.download(u))(url) if url else None)
        name = None if from_me else await self.meta.fb_name(contact)
        saved = await self.store.save_message(
            "facebook", config.FB_PAGE_ID, contact, msg["mid"], from_me, msg.get("text"),
            type=attachments[0]["type"] if attachments else "text",
            attachments=attachments, name=name, at=_iso(event.get("timestamp"), ms=True))
        if any(sources) and saved["is_new"]:
            self._background(self._fetch("facebook", saved, attachments, sources))

    async def _comment(self, v: dict) -> None:
        author = v.get("from") or {}
        if v.get("item") != "comment" or v.get("verb") not in ("add", "edited") or not v.get("comment_id"):
            return
        if str(author.get("id")) == config.FB_PAGE_ID:
            return
        await self.store.save_comment({
            "platform": "facebook", "post_id": str(v.get("post_id") or ""), "comment_id": str(v["comment_id"]),
            "sender_name": author.get("name"), "content": v.get("message") or "",
            "created_at": _iso(v.get("created_time")) or datetime.now(timezone.utc).isoformat(),
            "org_id": await self.store.org("facebook", config.FB_PAGE_ID),
        })

    # ── Files: Meta's links expire, so a copy is kept in private storage ──
    async def _fetch(self, channel: str, saved: dict, attachments: list[dict], sources: list) -> None:
        for i, source in enumerate(sources):
            if source is None:
                continue
            item = attachments[i]
            try:
                data, mime = await source()
                mime = item.get("mime") or mime
                path = f"{saved['org_id']}/{saved['conversation_id']}/{saved['id']}-{i}{extension(item.get('name'), mime)}"
                await self.store.upload(path, data, mime)
                item.update(path=path, mime=mime, size=len(data), state="ready")
            except Exception as e:
                log.error("Could not keep an incoming file: %s", type(e).__name__)
                item["state"] = "failed"
        await self.store.rpc("gateway_set_attachments", p_channel=channel, p_id=saved["id"], p_attachments=attachments)


def _wa_content(kind: str, msg: dict) -> tuple[str, list[dict], str | None]:
    """Text to show, the files on the message, and the media id to download."""
    part = msg.get(kind) if isinstance(msg.get(kind), dict) else {}
    if kind == "text":
        return part.get("body", ""), [], None
    if kind in _WA_MEDIA:
        mime = (part.get("mime_type") or "").split(";")[0].strip()
        item = {"type": {"document": "file", "sticker": "image"}.get(kind, kind), "mime": mime or None,
                "name": part.get("filename"), "state": "pending"}
        return part.get("caption", ""), [{k: v for k, v in item.items() if v}], part.get("id")
    if kind == "location":
        return f"📍 {part.get('name') or ''} https://maps.google.com/?q={part.get('latitude')},{part.get('longitude')}", [], None
    if kind == "button":
        return part.get("text", ""), [], None
    if kind == "interactive":
        reply = part.get("button_reply") or part.get("list_reply") or {}
        return reply.get("title", ""), [], None
    if kind == "contacts":
        people = [(c.get("name") or {}).get("formatted_name", "") + " " + ", ".join(p.get("phone", "") for p in c.get("phones") or [])
                  for c in msg.get("contacts") or []]
        return "👤 " + " | ".join(people), [], None
    return "[رسالة من نوع غير مدعوم]", [], None
