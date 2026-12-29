"""Everything the gateway reads from or writes to Supabase."""
import httpx

import config


class StoreError(Exception):
    pass


class Store:
    def __init__(self, http: httpx.AsyncClient):
        self.http = http

    @property
    def _headers(self) -> dict:
        return {"apikey": config.SUPABASE_KEY, "Authorization": f"Bearer {config.SUPABASE_KEY}"}

    async def user_id(self, token: str) -> str | None:
        """The signed-in user behind an app token, or None when it is not valid."""
        res = await self.http.get(
            f"{config.SUPABASE_URL}/auth/v1/user",
            headers={"apikey": config.SUPABASE_KEY, "Authorization": f"Bearer {token}"},
        )
        if res.status_code == 200:
            return res.json().get("id")
        if res.status_code in (400, 401, 403, 404):
            return None
        raise StoreError(f"auth {res.status_code}")

    async def rpc(self, name: str, **args):
        res = await self.http.post(
            f"{config.SUPABASE_URL}/rest/v1/rpc/{name}", headers=self._headers,
            json={k: v for k, v in args.items() if v is not None},
        )
        if res.status_code >= 300:
            raise StoreError(f"{name} {res.status_code} {_code(res)}")
        return res.json() if res.content else None

    async def save_message(self, channel: str, account: str, contact: str | None, message_id: str, from_me: bool, content: str | None, **extra) -> dict:
        return await self.rpc(
            "gateway_save_message", p_channel=channel, p_account=account, p_contact=contact,
            p_message_id=message_id, p_from_me=from_me, p_content=content or "",
            p_default_org=config.DEFAULT_ORG_ID, **{f"p_{k}": v for k, v in extra.items()},
        )

    async def org(self, channel: str, account: str) -> str:
        return await self.rpc("gateway_org", p_channel=channel, p_account=account, p_default=config.DEFAULT_ORG_ID)

    async def _comments(self, method: str, params: dict, body: dict | None = None, prefer: str = "return=representation") -> list:
        res = await self.http.request(
            method, f"{config.SUPABASE_URL}/rest/v1/social_comments", params=params,
            headers={**self._headers, "Prefer": prefer}, json=body,
        )
        if res.status_code >= 300:
            raise StoreError(f"social_comments {res.status_code} {_code(res)}")
        return res.json() if res.content else []

    async def save_comment(self, row: dict) -> None:
        await self._comments("POST", {"on_conflict": "comment_id"}, row, "resolution=merge-duplicates,return=minimal")

    async def comment_org(self, comment_id: str) -> str | None:
        rows = await self._comments("GET", {"comment_id": f"eq.{comment_id}", "select": "org_id"})
        return rows[0]["org_id"] if rows else None

    async def update_comment(self, comment_id: str, values: dict) -> None:
        await self._comments("PATCH", {"comment_id": f"eq.{comment_id}"}, values, "return=minimal")

    async def upload(self, path: str, data: bytes, mime: str) -> None:
        res = await self.http.post(
            f"{config.SUPABASE_URL}/storage/v1/object/{config.MEDIA_BUCKET}/{path}",
            headers={**self._headers, "Content-Type": mime, "x-upsert": "true"}, content=data,
        )
        if res.status_code >= 300:
            raise StoreError(f"storage {res.status_code}")


def _code(res: httpx.Response) -> str:
    try:
        return str(res.json().get("code", ""))
    except Exception:
        return ""
