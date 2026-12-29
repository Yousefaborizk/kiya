"""WhatsApp and Facebook gateway for KIYA.

/webhook accepts only requests signed by Meta. Every other endpoint, except the
health check, needs the Supabase login of a team member who has a role.
"""
import hmac
import json
import logging
import re
import time
import uuid
from collections import defaultdict, deque
from contextlib import asynccontextmanager
from datetime import datetime, timezone

import httpx
from fastapi import Depends, FastAPI, File, Form, HTTPException, Query, Request, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, PlainTextResponse
from pydantic import BaseModel, Field

import config
from meta import Meta, MetaError, fb_kind, wa_kind
from store import Store, StoreError
from webhook import Webhook, extension, signature_ok

logging.basicConfig(level=logging.INFO)
logging.getLogger("httpx").setLevel(logging.WARNING)
log = logging.getLogger("gateway")


@asynccontextmanager
async def lifespan(app: FastAPI):
    if not config.APP_SECRETS:
        log.error("META_APP_SECRET is missing: incoming messages will be refused")
    transport = getattr(app.state, "transport", None)  # set by the tests
    async with httpx.AsyncClient(timeout=30, transport=transport, follow_redirects=False) as http:
        app.state.store, app.state.meta = Store(http), Meta(http)
        app.state.webhook = Webhook(app.state.store, app.state.meta)
        yield
        await app.state.webhook.drain()


app = FastAPI(title="KIYA gateway", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
app.add_middleware(
    CORSMiddleware, allow_origins=config.ALLOWED_ORIGINS, allow_origin_regex=config.ALLOWED_ORIGIN_REGEX,
    allow_methods=["GET", "POST"], allow_headers=["Authorization", "Content-Type"],
)


@app.exception_handler(MetaError)
async def on_meta_error(_, e: MetaError):
    log.error("%s", e)
    return _error(502, e.user_message)


@app.exception_handler(StoreError)
async def on_store_error(_, e: StoreError):
    log.error("Database: %s", e)
    return _error(503, "قاعدة البيانات مش متاحة دلوقتي. جرب تاني.")


@app.exception_handler(httpx.HTTPError)
async def on_network_error(_, e: httpx.HTTPError):
    log.error("Network: %s", type(e).__name__)
    return _error(504, "الاتصال اتأخر. اتأكد من المحادثة قبل ما تبعت تاني.")


def _error(status: int, message: str):
    return JSONResponse({"success": False, "detail": message}, status_code=status)


# ── Who is calling ─────────────────────────────────────────────────────────
class Caller(BaseModel):
    id: str
    orgs: list[str]
    can_write: bool


async def caller(request: Request) -> Caller:
    scheme, _, token = (request.headers.get("authorization") or "").partition(" ")
    if scheme.lower() != "bearer" or not token.strip():
        raise HTTPException(401, "لازم تسجل دخول الأول.")
    store: Store = request.app.state.store
    user = await store.user_id(token.strip())
    if not user:
        raise HTTPException(401, "الجلسة انتهت. سجل دخول تاني.")
    who = await store.rpc("gateway_authorize", p_user=user)
    if not who.get("allowed"):
        raise HTTPException(403, "حسابك مالوش صلاحية على المحادثات.")
    return Caller(id=user, orgs=who["orgs"], can_write=who["can_write"])


_recent: dict[str, deque] = defaultdict(deque)


async def writer(who: Caller = Depends(caller)) -> Caller:
    if not who.can_write:
        raise HTTPException(403, "حسابك للعرض بس.")
    times, now = _recent[who.id], time.monotonic()
    while times and now - times[0] > 60:
        times.popleft()
    if len(times) >= config.SENDS_PER_MINUTE:
        raise HTTPException(429, "بعت رسايل كتير في وقت قصير. استنى دقيقة.")
    times.append(now)
    return who


async def _conversation(store: Store, who: Caller, channel: str, contact: str | None, conversation_id: str | None) -> dict:
    """Only an existing chat of the caller's company can be answered, never any number."""
    if not contact and not conversation_id:
        raise HTTPException(422, "المحادثة مش محددة.")
    c = await store.rpc("gateway_authorize", p_user=who.id, p_channel=channel, p_contact=contact, p_conversation=conversation_id)
    if not c.get("conversation_id"):
        raise HTTPException(404, "المحادثة مش موجودة.")
    if c.get("locked"):
        raise HTTPException(409, "المحادثة مع موظف تاني.")
    return c


def _wa_contact(c: dict) -> dict:
    # A contact who hides their number has only a WhatsApp user id.
    return {"to": c["contact"]} if re.fullmatch(r"\+?\d{6,20}", c["contact"] or "") else {"recipient": c.get("wa_user_id") or c["contact"]}


async def _saved(store: Store, who: Caller, channel: str, c: dict, message_id: str, text: str, **extra) -> dict:
    """The message has already gone out, so a failed save must not look like a failed send."""
    account = config.WA_PHONE_ID if channel == "whatsapp" else config.FB_PAGE_ID
    try:
        await store.save_message(channel, account, c["contact"], message_id, True, text, sender=who.id, **extra)
        return {"success": True, "saved": True}
    except (StoreError, httpx.HTTPError) as e:
        log.error("Sent but not saved: %s", e)
        return {"success": True, "saved": False}


# ── Meta webhook ───────────────────────────────────────────────────────────
@app.get("/webhook")
async def verify_webhook(
    mode: str = Query("", alias="hub.mode"), challenge: str = Query("", alias="hub.challenge"),
    token: str = Query("", alias="hub.verify_token"),
):
    if config.VERIFY_TOKEN and mode == "subscribe" and hmac.compare_digest(token.encode(), config.VERIFY_TOKEN.encode()):
        return PlainTextResponse(challenge)
    raise HTTPException(403, "Verification failed")


@app.post("/webhook")
async def receive_webhook(request: Request):
    body = await request.body()
    if not signature_ok(body, request.headers.get("x-hub-signature-256")):
        raise HTTPException(403, "Invalid signature")
    try:
        payload = json.loads(body)
    except ValueError:
        raise HTTPException(400, "Invalid body")
    if isinstance(payload, dict):
        await request.app.state.webhook.handle(payload)
    return {"status": "ok"}


# ── Sending ────────────────────────────────────────────────────────────────
class SendRequest(BaseModel):
    phone: str | None = None  # phone number, or the Messenger id for Facebook
    conversation_id: uuid.UUID | None = None
    text: str = Field(min_length=1, max_length=4096)


async def _send_text(request: Request, who: Caller, channel: str, req: SendRequest) -> dict:
    store, meta = request.app.state.store, request.app.state.meta
    text = req.text.strip()
    if not text:
        raise HTTPException(422, "الرسالة فاضية.")
    if channel == "facebook" and len(text) > 2000:
        raise HTTPException(422, "رسالة فيسبوك أقصاها 2000 حرف.")
    c = await _conversation(store, who, channel, req.phone, str(req.conversation_id) if req.conversation_id else None)
    if channel == "whatsapp":
        message_id = await meta.wa_text(_wa_contact(c), text)
    else:
        message_id = await meta.fb_text(c["contact"], text)
    return await _saved(store, who, channel, c, message_id, text)


@app.post("/send")
async def send_whatsapp(req: SendRequest, request: Request, who: Caller = Depends(writer)):
    return await _send_text(request, who, "whatsapp", req)


@app.post("/send/facebook")
async def send_facebook(req: SendRequest, request: Request, who: Caller = Depends(writer)):
    return await _send_text(request, who, "facebook", req)


_BLOCKED = {"text/html", "image/svg+xml", "application/xhtml+xml", "application/javascript", "text/javascript"}
_WA_LIMIT_MB = {"image": 5, "video": 16, "audio": 16, "document": 25}


@app.post("/send/media")
async def send_media(
    request: Request, who: Caller = Depends(writer), channel: str = Form(pattern="^(whatsapp|facebook)$"),
    conversation_id: uuid.UUID = Form(), caption: str = Form("", max_length=1024), file: UploadFile = File(),
):
    store, meta = request.app.state.store, request.app.state.meta
    c = await _conversation(store, who, channel, None, str(conversation_id))
    mime = (file.content_type or "application/octet-stream").split(";")[0].strip().lower()
    name = re.sub(r"[\x00-\x1f\"\\/]", "_", file.filename or "file")[-120:]
    if mime in _BLOCKED:
        raise HTTPException(415, "نوع الملف ده مش مسموح.")
    kind = wa_kind(mime) if channel == "whatsapp" else fb_kind(mime)
    limit = _WA_LIMIT_MB[kind] if channel == "whatsapp" else (8 if kind == "image" else 25)
    data = await file.read(limit * 1024 * 1024 + 1)
    if not data:
        raise HTTPException(422, "الملف فاضي.")
    if len(data) > limit * 1024 * 1024:
        raise HTTPException(413, f"الملف كبير. الأقصى {limit} ميجا.")

    caption = caption.strip()
    shown = "file" if kind == "document" else kind
    item = {"type": shown, "mime": mime, "name": name, "size": len(data), "state": "ready",
            "path": f"{c['org_id'] or who.orgs[0]}/{c['conversation_id']}/{uuid.uuid4()}{extension(name, mime)}"}
    await store.upload(item["path"], data, mime)
    if channel == "whatsapp":
        message_id = await meta.wa_file(_wa_contact(c), data, mime, name, caption)
        separate = caption if kind == "audio" else ""
        shown_text = "" if separate else caption
    else:
        message_id = await meta.fb_file(c["contact"], data, mime, name)
        separate, shown_text = caption, ""  # Messenger has no captions
    result = await _saved(store, who, channel, c, message_id, shown_text, type=shown, attachments=[item])
    if separate:
        try:
            text_id = await (meta.wa_text(_wa_contact(c), separate) if channel == "whatsapp" else meta.fb_text(c["contact"], separate))
            await _saved(store, who, channel, c, text_id, separate)
        except (MetaError, httpx.HTTPError) as e:
            log.error("File sent, caption not sent: %s", type(e).__name__)
            result["warning"] = "الملف اتبعت، بس الكلام اللي معاه ماتبعتش."
    return result


# ── Facebook page ──────────────────────────────────────────────────────────
class CommentReply(BaseModel):
    comment_id: str = Field(pattern=r"^\d{1,30}(_\d{1,30})?$")
    text: str = Field(min_length=1, max_length=4000)


@app.post("/reply-comment")
async def reply_to_comment(req: CommentReply, request: Request, who: Caller = Depends(writer)):
    store = request.app.state.store
    if await store.comment_org(req.comment_id) not in who.orgs:
        raise HTTPException(404, "التعليق مش موجود.")
    await request.app.state.meta.fb_reply_comment(req.comment_id, req.text.strip())
    try:
        await store.update_comment(req.comment_id, {
            "is_replied": True, "replied_by": who.id, "replied_at": datetime.now(timezone.utc).isoformat()})
    except (StoreError, httpx.HTTPError) as e:
        log.error("Comment answered but not marked: %s", e)
    return {"success": True}


@app.get("/posts")
async def get_posts(request: Request, limit: int = Query(20, ge=1, le=50), who: Caller = Depends(caller)):
    if await request.app.state.store.org("facebook", config.FB_PAGE_ID) not in who.orgs:
        raise HTTPException(403, "حسابك مالوش صلاحية على الصفحة.")
    return {"data": await request.app.state.meta.fb_posts(limit)}


@app.get("/health")
@app.get("/")
def health():
    return {"status": "ok"}
