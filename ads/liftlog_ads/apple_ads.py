"""Thin client for the Apple Ads Platform API (v1, api.ads.apple.com).

Docs: https://developer.apple.com/documentation/apple-ads-platform-api
Only the calls the bot needs: reports, keyword query, and three writes
(pause a keyword, set a keyword bid, pause a campaign).
"""
import json
import time
import urllib.parse
import urllib.request

from . import es256

TOKEN_URL = "https://appleid.apple.com/auth/oauth2/token"
BASE_URL = "https://api.ads.apple.com/v1"
PAGE_SIZE = 1000


def http(method, url, headers=None, body=None):
    """Default transport. Returns (status, parsed JSON)."""
    data = None if body is None else (body if isinstance(body, bytes) else json.dumps(body).encode())
    req = urllib.request.Request(url, data=data, method=method, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.status, json.loads(resp.read() or b"{}")
    except urllib.error.HTTPError as err:
        try:
            payload = json.loads(err.read() or b"{}")
        except ValueError:
            payload = {}
        return err.code, payload


class ApiError(RuntimeError):
    pass


class AppleAds:
    def __init__(self, client_id, team_id, key_id, private_key_pem, ad_account_id, transport=http):
        self.client_id, self.team_id, self.key_id = client_id, team_id, key_id
        self.private_key_pem = private_key_pem
        self.ad_account_id = ad_account_id
        self.transport = transport
        self._token = None

    # -- auth ---------------------------------------------------------------
    def token(self):
        if self._token:
            return self._token
        secret = es256.client_secret(self.private_key_pem, self.client_id, self.team_id, self.key_id)
        form = urllib.parse.urlencode({
            "grant_type": "client_credentials", "client_id": self.client_id,
            "client_secret": secret, "scope": "searchadsorg",
        }).encode()
        status, body = self.transport("POST", TOKEN_URL,
                                      {"Content-Type": "application/x-www-form-urlencoded"}, form)
        if status != 200 or "access_token" not in body:
            raise ApiError(f"token request failed: HTTP {status} {body.get('error', '')}")
        self._token = body["access_token"]
        return self._token

    def call(self, method, path, body=None):
        headers = {
            "Authorization": f"Bearer {self.token()}",
            "X-AP-Context": f"adAccountId={self.ad_account_id}",
            "Content-Type": "application/json",
        }
        for attempt in range(4):
            status, payload = self.transport(method, BASE_URL + path, headers, body)
            if status == 429 or status >= 500:
                time.sleep(2 ** attempt)
                continue
            if status >= 400:
                err = payload.get("error") or {}
                raise ApiError(f"{method} {path}: HTTP {status} {err.get('code', '')} {err.get('message', '')}")
            return payload
        raise ApiError(f"{method} {path}: gave up after retries (HTTP {status})")

    def _pages(self, path, body):
        offset = 0
        while True:
            page = dict(body, pagination={"offset": offset, "pageSize": PAGE_SIZE})
            payload = self.call("POST", path, page)
            result = payload.get("result") or {}
            rows = result.get("rows", []) if isinstance(result, dict) else result
            yield from rows
            total = (payload.get("pagination") or {}).get("totalCount", 0)
            offset += PAGE_SIZE
            if offset >= total or not rows:
                return

    # -- reads --------------------------------------------------------------
    def campaign_report(self, start, end):
        body = {"timeRange": {"start": start, "end": end, "timeZone": "ORTZ", "granularity": "DAILY"}}
        return list(self._pages("/reports/apps/campaigns/query", body))

    def keyword_report(self, campaign_id, start, end):
        body = {
            "filters": [{"field": "campaignId", "operator": "EQUALS", "value": str(campaign_id)}],
            "timeRange": {"start": start, "end": end, "timeZone": "ORTZ", "granularity": "DAILY"},
        }
        return list(self._pages("/reports/apps/keywords/query", body))

    def keywords(self, campaign_id):
        body = {"filters": [{"field": "campaignId", "operator": "EQUALS", "value": campaign_id}]}
        return list(self._pages("/keywords/query", body))

    # -- writes (only reached when dry run is off) --------------------------
    def pause_keyword(self, keyword_id):
        return self.call("PUT", f"/keywords/{keyword_id}", {"status": "PAUSED"})

    def set_keyword_bid(self, keyword_id, amount, currency):
        return self.call("PUT", f"/keywords/{keyword_id}", {"bid": {"amount": f"{amount:.2f}", "currency": currency}})

    def pause_campaign(self, campaign_id):
        return self.call("PUT", f"/campaigns/{campaign_id}", {"status": "PAUSED"})


def money(value):
    return float((value or {}).get("amount", 0) or 0)


def snapshot(client, start, end):
    """Pull everything the policy needs into one plain dict."""
    campaigns, keywords = [], []
    for row in client.campaign_report(start, end):
        meta, total = row.get("metadata", {}), row.get("totalMetrics", {})
        daily = row.get("granularMetrics") or []
        campaigns.append({
            "id": meta.get("id"), "name": meta.get("name", ""), "status": meta.get("status", ""),
            "spend": money(total.get("localSpend")), "taps": total.get("taps", 0),
            "installs": total.get("tapInstalls", 0), "impressions": total.get("impressions", 0),
            "spend_last_day": money(daily[-1].get("localSpend")) if daily else 0.0,
        })
    for camp in campaigns:
        bids = {k.get("id"): k for k in client.keywords(camp["id"])}
        for row in client.keyword_report(camp["id"], start, end):
            meta, total = row.get("metadata", {}), row.get("totalMetrics", {})
            entity = bids.get(meta.get("id"), {})
            keywords.append({
                "id": meta.get("id"), "campaign_id": camp["id"], "ad_group_id": meta.get("adGroupId"),
                "text": meta.get("text", ""), "match_type": meta.get("matchType", ""),
                "status": meta.get("status", ""), "bid": money(entity.get("bid")),
                "spend": money(total.get("localSpend")), "taps": total.get("taps", 0),
                "installs": total.get("tapInstalls", 0), "impressions": total.get("impressions", 0),
            })
    return {"start": start, "end": end, "campaigns": campaigns, "keywords": keywords}
