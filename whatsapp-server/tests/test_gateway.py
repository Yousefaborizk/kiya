"""Runs the real gateway against fake Meta and Supabase servers. Nothing leaves the machine."""
import hashlib
import hmac
import json
import os
import sys
from pathlib import Path

import httpx
import pytest

os.environ.update(
    SUPABASE_URL="https://db.test", SUPABASE_SERVICE_ROLE_KEY="service-key", META_APP_SECRET="app-secret",
    META_VERIFY_TOKEN="verify", WHATSAPP_PHONE_NUMBER_ID="N1", WHATSAPP_ACCESS_TOKEN="wa-token",
    FACEBOOK_PAGE_ID="P1", FACEBOOK_PAGE_ACCESS_TOKEN="fb-token", SENDS_PER_MINUTE="5",
)
sys.path.insert(0, str(Path(__file__).parents[1]))

from fastapi.testclient import TestClient  # noqa: E402

import main  # noqa: E402

CONV = "11111111-1111-1111-1111-111111111111"
AUTH = {"Authorization": "Bearer good"}


class Fake:
    def __init__(self):
        self.calls, self.role, self.conv, self.meta_error, self.save_fails = [], "employee", {}, None, False

    def named(self, part):
        return [c for c in self.calls if part in c[1]]

    def __call__(self, req: httpx.Request) -> httpx.Response:
        body = req.content
        try:
            parsed = json.loads(body) if body else None
        except ValueError:
            parsed = body
        self.calls.append((req.method, str(req.url), parsed, dict(req.headers)))
        host, path = req.url.host, req.url.path
        if host == "db.test":
            if path == "/auth/v1/user":
                ok = req.headers["authorization"] == "Bearer good"
                return httpx.Response(200 if ok else 403, json={"id": "u1"} if ok else {})
            if path.endswith("gateway_authorize"):
                if self.role is None:
                    return httpx.Response(200, json={"allowed": False})
                out = {"allowed": True, "orgs": ["o1"], "can_write": self.role != "viewer"}
                if "p_channel" in parsed:
                    out |= {"conversation_id": CONV, "org_id": "o1", "contact": parsed.get("p_contact") or "201000000000", "locked": False} | self.conv
                return httpx.Response(200, json=out)
            if path.endswith("gateway_save_message"):
                if self.save_fails:
                    return httpx.Response(500, json={"code": "X"})
                return httpx.Response(200, json={"id": "m1", "conversation_id": CONV, "org_id": "o1", "is_new": True})
            if path.endswith("gateway_org"):
                return httpx.Response(200, json="o1")
            if path.endswith("gateway_set_status"):
                return httpx.Response(200, json=True)
            if path.endswith("social_comments") and req.method == "GET":
                return httpx.Response(200, json=[{"org_id": "o1"}] if "5_6" in str(req.url) else [])
            return httpx.Response(200, json=1)
        if host == "lookaside.fbsbx.com":
            return httpx.Response(200, content=b"IMG", headers={"content-type": "image/jpeg"})
        if self.meta_error:
            return httpx.Response(400, json={"error": self.meta_error})
        if path.endswith("/posts"):
            return httpx.Response(200, json={"data": [{"id": "1", "message": "hi", "x": 1}], "paging": {"next": "https://graph/?access_token=fb-token"}})
        if path.endswith("/media"):
            return httpx.Response(200, json={"id": "up1"})
        if path.endswith("/messages"):
            return httpx.Response(200, json={"messages": [{"id": "wamid.1"}], "message_id": "mid.1"})
        if path.endswith("/media-1"):
            return httpx.Response(200, json={"url": "https://lookaside.fbsbx.com/x"})
        return httpx.Response(200, json={"name": "Mona", "id": "c"})


@pytest.fixture
def fake():
    return Fake()


@pytest.fixture
def client(fake):
    main._recent.clear()
    main.app.state.transport = httpx.MockTransport(fake)
    with TestClient(main.app) as c:
        yield c


def hook(client, payload, secret="app-secret"):
    raw = json.dumps(payload).encode()
    sig = "sha256=" + hmac.new(secret.encode(), raw, hashlib.sha256).hexdigest()
    return client.post("/webhook", content=raw, headers={"x-hub-signature-256": sig})


def wa(value, number="N1"):
    return {"object": "whatsapp_business_account", "entry": [{"changes": [{"value": {"metadata": {"phone_number_id": number}, **value}}]}]}


def page(page_id="P1", **kw):
    return {"object": "page", "entry": [{"id": page_id, **kw}]}


@pytest.mark.parametrize("method,path", [("post", "/send"), ("post", "/send/facebook"), ("post", "/send/media"), ("post", "/reply-comment"), ("get", "/posts")])
@pytest.mark.parametrize("headers", [{}, {"Authorization": "Bearer bad"}, {"Authorization": "good"}])
def test_login_required(client, fake, method, path, headers):
    assert getattr(client, method)(path, headers=headers).status_code == 401
    assert not fake.named("graph.facebook.com")


def test_removed_and_hidden_endpoints(client):
    assert client.post("/admin/fix-null-org-ids", headers=AUTH).status_code == 404
    assert client.get("/openapi.json").status_code == client.get("/docs").status_code == 404
    assert client.get("/health").json() == {"status": "ok"}


def test_roles(client, fake):
    fake.role = "viewer"
    assert client.post("/send", headers=AUTH, json={"phone": "201", "text": "x"}).status_code == 403
    assert client.get("/posts", headers=AUTH).status_code == 200
    fake.role = None
    assert client.get("/posts", headers=AUTH).status_code == 403


def test_send_uses_login_not_agent_id(client, fake):
    r = client.post("/send", headers=AUTH, json={"phone": "201000000000", "text": " hi ", "agent_id": "someone-else"})
    assert r.json() == {"success": True, "saved": True}
    sent = fake.named("N1/messages")[0]
    assert sent[2]["to"] == "201000000000" and sent[2]["text"]["body"] == "hi"
    saved = fake.named("gateway_save_message")[0][2]
    assert saved["p_sender"] == "u1" and saved["p_message_id"] == "wamid.1"


def test_send_only_to_own_unlocked_conversation(client, fake):
    fake.conv = {"conversation_id": None}
    assert client.post("/send", headers=AUTH, json={"phone": "999", "text": "x"}).status_code == 404
    fake.conv = {"locked": True}
    assert client.post("/send", headers=AUTH, json={"phone": "999", "text": "x"}).status_code == 409
    assert not fake.named("graph.facebook.com")


def test_contact_without_phone(client, fake):
    fake.conv = {"contact": "EG.12ab", "wa_user_id": "EG.12ab"}
    client.post("/send", headers=AUTH, json={"conversation_id": CONV, "text": "x"})
    body = fake.named("N1/messages")[0][2]
    assert body["recipient"] == "EG.12ab" and "to" not in body


def test_failed_save_is_not_a_failed_send(client, fake):
    fake.save_fails = True
    assert client.post("/send", headers=AUTH, json={"phone": "201", "text": "x"}).json() == {"success": True, "saved": False}


def test_meta_error_is_explained_without_details(client, fake):
    fake.meta_error = {"code": 131047, "message": "raw wa-token"}
    r = client.post("/send", headers=AUTH, json={"phone": "201", "text": "x"})
    assert r.status_code == 502 and "24" in r.json()["detail"] and "wa-token" not in r.text


def test_rate_limit(client):
    codes = [client.post("/send", headers=AUTH, json={"phone": "201", "text": "x"}).status_code for _ in range(6)]
    assert codes == [200] * 5 + [429]


def test_tokens_never_in_addresses(client, fake):
    client.post("/send/facebook", headers=AUTH, json={"phone": "9", "text": "x"})
    client.post("/reply-comment", headers=AUTH, json={"comment_id": "5_6", "text": "x"})
    client.get("/posts", headers=AUTH)
    assert len(fake.named("graph.facebook.com")) == 3
    assert not [c for c in fake.calls if "token" in c[1]]


def test_posts_do_not_leak_token(client):
    r = client.get("/posts", headers=AUTH)
    assert r.json() == {"data": [{"id": "1", "message": "hi"}]} and "fb-token" not in r.text


@pytest.mark.parametrize("bad", ["me/feed?x=", "../P1/feed", "5_6/../x", "abc", "5_6\n"])
def test_comment_id_format(client, fake, bad):
    assert client.post("/reply-comment", headers=AUTH, json={"comment_id": bad, "text": "x"}).status_code == 422
    assert not fake.named("graph.facebook.com")


def test_unknown_comment(client, fake):
    assert client.post("/reply-comment", headers=AUTH, json={"comment_id": "7_7", "text": "x"}).status_code == 404
    assert not fake.named("graph.facebook.com")


def test_cors(client):
    def allowed(origin):
        r = client.options("/send", headers={"Origin": origin, "Access-Control-Request-Method": "POST", "Access-Control-Request-Headers": "authorization"})
        return r.headers.get("access-control-allow-origin") == origin
    assert allowed("https://kiya-delta.vercel.app") and allowed("http://localhost:5123")
    assert not allowed("https://evil.example") and not allowed("http://localhost.evil.example")


def test_media(client, fake):
    r = client.post("/send/media", headers=AUTH, data={"channel": "whatsapp", "conversation_id": CONV, "caption": "c"}, files={"file": ("a.jpg", b"JPG", "image/jpeg")})
    assert r.json()["success"]
    body = fake.named("N1/messages")[0][2]
    assert body["type"] == "image" and body["image"] == {"id": "up1", "caption": "c"}
    saved = fake.named("gateway_save_message")[0][2]
    assert saved["p_type"] == "image" and saved["p_attachments"][0]["path"].startswith(f"o1/{CONV}/")
    r = client.post("/send/media", headers=AUTH, data={"channel": "facebook", "conversation_id": CONV, "caption": "c"}, files={"file": ("a.pdf", b"P", "application/pdf")})
    assert r.json()["success"] and len(fake.named("me/messages")) == 2


@pytest.mark.parametrize("name,data,mime,code", [("a.html", b"x", "text/html", 415), ("a.jpg", b"", "image/jpeg", 422), ("a.jpg", b"0" * (5 * 1024 * 1024 + 1), "image/jpeg", 413)])
def test_media_refused(client, fake, name, data, mime, code):
    r = client.post("/send/media", headers=AUTH, data={"channel": "whatsapp", "conversation_id": CONV}, files={"file": (name, data, mime)})
    assert r.status_code == code and not fake.named("graph.facebook.com") and not fake.named("/storage/")


def test_webhook_signature(client, fake):
    msg = wa({"messages": [{"id": "w1", "from": "201", "type": "text", "text": {"body": "x"}}]})
    assert client.post("/webhook", json=msg).status_code == 403
    assert client.post("/webhook", json=msg, headers={"x-hub-signature-256": "sha256=é".encode()}).status_code == 403
    assert hook(client, msg, "wrong").status_code == 403
    assert not fake.calls
    assert hook(client, msg).status_code == 200 and fake.named("gateway_save_message")


def test_webhook_without_secret_is_closed(client, fake, monkeypatch):
    monkeypatch.setattr(main.config, "APP_SECRETS", [])
    assert hook(client, wa({"messages": [{"id": "w1", "from": "1", "type": "text"}]}), "").status_code == 403


def test_webhook_verify(client):
    q = {"hub.mode": "subscribe", "hub.challenge": "42", "hub.verify_token": "verify"}
    assert client.get("/webhook", params=q).text == "42"
    assert client.get("/webhook", params=q | {"hub.verify_token": "no"}).status_code == 403


def test_whatsapp_text_and_image(client, fake):
    hook(client, wa({"contacts": [{"wa_id": "201", "profile": {"name": "Sara"}}], "messages": [
        {"id": "w1", "from": "201", "from_user_id": "EG.1", "timestamp": "1796000000", "type": "text", "text": {"body": "hi"}},
        {"id": "w2", "from": "201", "type": "image", "image": {"id": "media-1", "mime_type": "image/jpeg", "caption": "look"}},
        {"id": "w3", "from": "201", "type": "reaction", "reaction": {}}]}))
    client.portal.call(main.app.state.webhook.drain)
    a, b = [c[2] for c in fake.named("gateway_save_message")]
    assert (a["p_content"], a["p_name"], a["p_wa_user_id"], a["p_at"][:4]) == ("hi", "Sara", "EG.1", "2026")
    assert b["p_type"] == "image" and b["p_content"] == "look" and b["p_attachments"][0]["state"] == "pending"
    assert fake.named("/storage/v1/object/chat-media/o1/")[0][0] == "POST"
    assert fake.named("gateway_set_attachments")[0][2]["p_attachments"][0]["state"] == "ready"


def test_status_failed_has_reason(client, fake):
    hook(client, wa({"statuses": [{"id": "w1", "status": "failed", "errors": [{"code": 131047}]}, {"id": "w1", "status": "warning"}]}))
    calls = fake.named("gateway_set_status")
    assert len(calls) == 1 and calls[0][2]["p_status"] == "failed" and "24" in calls[0][2]["p_error"]


def test_database_error_asks_meta_to_retry(client, fake):
    fake.save_fails = True
    assert hook(client, wa({"messages": [{"id": "w1", "from": "201", "type": "text", "text": {"body": "x"}}]})).status_code == 503


def test_other_accounts_ignored(client, fake):
    hook(client, wa({"messages": [{"id": "w1", "from": "201", "type": "text", "text": {"body": "x"}}]}, "N2"))
    hook(client, page("P2", messaging=[{"sender": {"id": "9"}, "message": {"mid": "f1", "text": "x"}}]))
    assert not fake.calls


def test_messenger(client, fake):
    hook(client, page(messaging=[
        {"sender": {"id": "9"}, "recipient": {"id": "P1"}, "timestamp": 1796000000000, "message": {"mid": "f1", "attachments": [{"type": "image", "payload": {"url": "https://lookaside.fbsbx.com/x"}}]}},
        {"sender": {"id": "P1"}, "recipient": {"id": "9"}, "message": {"mid": "f2", "text": "echo", "is_echo": True}},
        {"sender": {"id": "9"}, "read": {"watermark": 1796000000000}}]))
    client.portal.call(main.app.state.webhook.drain)
    a, b = [c[2] for c in fake.named("gateway_save_message")]
    assert a["p_name"] == "Mona" and a["p_type"] == "image" and not a["p_from_me"]
    assert b["p_contact"] == "9" and b["p_from_me"] and "p_name" not in b
    assert fake.named("gateway_set_watermark")[0][2]["p_status"] == "read"
    assert fake.named("gateway_set_attachments")[0][2]["p_attachments"][0]["state"] == "ready"


def test_download_only_from_meta(client, fake):
    hook(client, page(messaging=[{"sender": {"id": "9"}, "message": {"mid": "f1", "attachments": [{"type": "image", "payload": {"url": "https://evil-fbcdn.net/x"}}]}}]))
    client.portal.call(main.app.state.webhook.drain)
    assert not fake.named("evil")
    assert fake.named("gateway_set_attachments")[0][2]["p_attachments"][0]["state"] == "failed"


def test_comments_saved(client, fake):
    base = {"item": "comment", "verb": "add", "comment_id": "5_6", "post_id": "5", "message": "nice", "created_time": 1796000000}
    hook(client, page(changes=[{"field": "feed", "value": base | {"from": {"id": "7", "name": "Ali"}}}, {"field": "feed", "value": base | {"from": {"id": "P1"}}}]))
    rows = [c for c in fake.named("social_comments") if c[0] == "POST"]
    assert len(rows) == 1 and rows[0][2]["sender_name"] == "Ali" and rows[0][2]["org_id"] == "o1"
