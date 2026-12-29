"""Calls to the Meta Graph API (WhatsApp Cloud API and Messenger)."""
import json
from urllib.parse import urlparse

import httpx

import config

_MEDIA_HOSTS = ("fbcdn.net", "fbsbx.com", "facebook.com", "whatsapp.net", "cdninstagram.com")

_ERRORS = {
    190: "صلاحية الربط مع Meta انتهت. لازم توكن جديد.",
    131047: "عدّى أكتر من 24 ساعة على آخر رسالة من العميل، وواتساب بيمنع الرد لحد ما العميل يبعت تاني.",
    131026: "الرسالة ماوصلتش: الرقم مش على واتساب أو نسخة التطبيق عنده قديمة.",
    131053: "واتساب رفض الملف: نوعه مش مدعوم.",
    131056: "رسايل كتير لنفس العميل في وقت قصير. استنى شوية وجرب تاني.",
    130429: "رسايل كتير في وقت قصير. استنى شوية وجرب تاني.",
    133010: "رقم واتساب مش متسجل على منصة الأعمال.",
}


class MetaError(Exception):
    def __init__(self, status: int, code: int | None = None, subcode: int | None = None):
        super().__init__(f"Meta error status={status} code={code} subcode={subcode}")
        self.code, self.subcode = code, subcode

    @property
    def user_message(self) -> str:
        if self.subcode == 2018278:
            return "عدّى أكتر من 24 ساعة على آخر رسالة من العميل، وفيسبوك بيمنع الرد لحد ما العميل يبعت تاني."
        return describe(self.code)


def describe(code: int | None) -> str:
    return _ERRORS.get(code, f"Meta رفضت الطلب (كود {code or 'غير معروف'}).")


def wa_kind(mime: str) -> str:
    """How WhatsApp should show the file. Formats it cannot play go as documents."""
    if mime in ("image/jpeg", "image/png"):
        return "image"
    if mime in ("video/mp4", "video/3gpp"):
        return "video"
    if mime in ("audio/aac", "audio/mp4", "audio/mpeg", "audio/amr", "audio/ogg"):
        return "audio"
    return "document"


def fb_kind(mime: str) -> str:
    kind = mime.split("/")[0]
    return kind if kind in ("image", "video", "audio") else "file"


class Meta:
    def __init__(self, http: httpx.AsyncClient):
        self.http = http

    async def _call(self, method: str, path: str, token: str, **kw) -> dict:
        # The token goes in a header: addresses end up in logs and in error text.
        res = await self.http.request(method, f"{config.GRAPH}/{path}", headers={"Authorization": f"Bearer {token}"}, **kw)
        try:
            body = res.json()
        except ValueError:
            body = {}
        if res.status_code != 200 or "error" in body:
            err = body.get("error") or {}
            raise MetaError(res.status_code, err.get("code"), err.get("error_subcode"))
        return body

    # ── WhatsApp ──
    async def _wa_send(self, contact: dict, message: dict) -> str:
        body = await self._call("POST", f"{config.WA_PHONE_ID}/messages", config.WA_TOKEN,
                                json={"messaging_product": "whatsapp", **contact, **message})
        return body["messages"][0]["id"]

    async def wa_text(self, contact: dict, text: str) -> str:
        return await self._wa_send(contact, {"type": "text", "text": {"body": text}})

    async def wa_file(self, contact: dict, data: bytes, mime: str, name: str, caption: str) -> str:
        up = await self._call("POST", f"{config.WA_PHONE_ID}/media", config.WA_TOKEN,
                              data={"messaging_product": "whatsapp"}, files={"file": (name, data, mime)})
        kind = wa_kind(mime)
        media = {"id": up["id"]}
        if caption and kind != "audio":
            media["caption"] = caption
        if kind == "document":
            media["filename"] = name
        return await self._wa_send(contact, {"type": kind, kind: media})

    async def wa_download(self, media_id: str) -> tuple[bytes, str]:
        info = await self._call("GET", media_id, config.WA_TOKEN)
        return await self.download(info["url"], config.WA_TOKEN)

    # ── Messenger ──
    async def fb_text(self, psid: str, text: str) -> str:
        body = await self._call("POST", "me/messages", config.FB_TOKEN, json={
            "recipient": {"id": psid}, "messaging_type": "RESPONSE", "message": {"text": text}})
        return body["message_id"]

    async def fb_file(self, psid: str, data: bytes, mime: str, name: str) -> str:
        body = await self._call("POST", "me/messages", config.FB_TOKEN, data={
            "recipient": json.dumps({"id": psid}), "messaging_type": "RESPONSE",
            "message": json.dumps({"attachment": {"type": fb_kind(mime), "payload": {}}}),
        }, files={"filedata": (name, data, mime)})
        return body["message_id"]

    async def fb_name(self, psid: str) -> str | None:
        try:
            return (await self._call("GET", psid, config.FB_TOKEN, params={"fields": "name"})).get("name")
        except (MetaError, httpx.HTTPError):
            return None

    async def fb_posts(self, limit: int) -> list[dict]:
        fields = ("id", "message", "full_picture", "created_time", "permalink_url")
        body = await self._call("GET", f"{config.FB_PAGE_ID}/posts", config.FB_TOKEN, params={"fields": ",".join(fields), "limit": limit})
        # Meta adds paging links that contain the page token, so only these fields leave the server.
        return [{k: p[k] for k in fields if k in p} for p in body.get("data", [])]

    async def fb_reply_comment(self, comment_id: str, text: str) -> None:
        await self._call("POST", f"{comment_id}/comments", config.FB_TOKEN, data={"message": text})

    async def download(self, url: str, token: str | None = None) -> tuple[bytes, str]:
        host = urlparse(url).hostname or ""
        if urlparse(url).scheme != "https" or not any(host == h or host.endswith("." + h) for h in _MEDIA_HOSTS):
            raise ValueError("Unexpected media address")
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        data = bytearray()
        async with self.http.stream("GET", url, headers=headers) as res:
            if res.status_code != 200:
                raise MetaError(res.status_code)
            async for chunk in res.aiter_bytes():
                data += chunk
                if len(data) > config.MAX_FILE_BYTES:
                    raise ValueError("File is too large")
            return bytes(data), res.headers.get("content-type", "application/octet-stream").split(";")[0].strip()
