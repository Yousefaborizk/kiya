"""Settings, read once from the environment. No value is ever logged or returned."""
import os

from dotenv import load_dotenv

load_dotenv()


def _list(name: str, default: str) -> list[str]:
    return [v.strip().rstrip("/") for v in os.getenv(name, default).split(",") if v.strip()]


SUPABASE_URL = (os.getenv("SUPABASE_URL") or "").rstrip("/")
SUPABASE_KEY = os.getenv("SUPABASE_SERVICE_ROLE_KEY") or ""

GRAPH_VERSION = os.getenv("WHATSAPP_API_VERSION", "v26.0")
GRAPH = f"https://graph.facebook.com/{GRAPH_VERSION}"

WA_TOKEN = os.getenv("WHATSAPP_ACCESS_TOKEN") or ""
WA_PHONE_ID = os.getenv("WHATSAPP_PHONE_NUMBER_ID") or ""
FB_PAGE_ID = os.getenv("FACEBOOK_PAGE_ID") or ""
FB_TOKEN = os.getenv("FACEBOOK_PAGE_ACCESS_TOKEN") or ""

VERIFY_TOKEN = os.getenv("META_VERIFY_TOKEN") or ""
# App secret from the Meta dashboard. Without it no webhook is accepted. Use a comma
# when WhatsApp and Facebook belong to two different Meta apps.
APP_SECRETS = _list("META_APP_SECRET", "")

# Only needed when more than one company exists and the account is not linked to one.
DEFAULT_ORG_ID = os.getenv("KIYA_ORG_ID") or None

ALLOWED_ORIGINS = _list("ALLOWED_ORIGINS", "https://kiya-delta.vercel.app")
# `flutter run -d chrome` uses a random local port.
ALLOWED_ORIGIN_REGEX = r"http://(localhost|127\.0\.0\.1)(:\d+)?"

MAX_FILE_BYTES = 25 * 1024 * 1024
MEDIA_BUCKET = "chat-media"
SENDS_PER_MINUTE = int(os.getenv("SENDS_PER_MINUTE", "30"))
