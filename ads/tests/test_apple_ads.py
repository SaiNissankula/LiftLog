import json
import unittest
from unittest import mock

from liftlog_ads import apple_ads


class FakeApple:
    """Records calls and answers like the Platform API docs' examples."""

    def __init__(self, keyword_rows=3, fail_first=0):
        self.calls, self.keyword_rows, self.fail_first = [], keyword_rows, fail_first

    def __call__(self, method, url, headers, body):
        self.calls.append((method, url, headers, body))
        if url == apple_ads.TOKEN_URL:
            return 200, {"access_token": "tok", "expires_in": 3600}
        if self.fail_first:
            self.fail_first -= 1
            return 429, {}
        path = url[len(apple_ads.BASE_URL):]
        if path == "/reports/apps/campaigns/query":
            return 200, {"result": {"rows": [{"metadata": {"id": 9, "name": "US", "status": "ENABLED"},
                                              "totalMetrics": {"localSpend": {"amount": "12.50", "currency": "USD"}, "taps": 20, "tapInstalls": 4, "impressions": 400},
                                              "granularMetrics": [{"date": "2026-12-15", "localSpend": {"amount": "5.00", "currency": "USD"}}]}]},
                         "pagination": {"totalCount": 1}}
        if path == "/keywords/query":
            return 200, {"result": [{"id": i, "bid": {"amount": "1.10", "currency": "USD"}} for i in range(self.keyword_rows)],
                         "pagination": {"totalCount": self.keyword_rows}}
        if path == "/reports/apps/keywords/query":
            offset = body["pagination"]["offset"]
            rows = [{"metadata": {"id": i, "text": f"kw{i}", "matchType": "EXACT", "status": "ENABLED", "adGroupId": 7},
                     "totalMetrics": {"localSpend": {"amount": "1.00"}, "taps": 2, "tapInstalls": 1}}
                    for i in range(offset, min(offset + apple_ads.PAGE_SIZE, self.keyword_rows))]
            return 200, {"result": {"rows": rows}, "pagination": {"totalCount": self.keyword_rows}}
        if method == "PUT":
            return 200, {"result": json.loads(json.dumps(body))}
        return 404, {"error": {"code": "not_found"}}


def client(fake):
    c = apple_ads.AppleAds("SEARCHADS.c", "SEARCHADS.t", "k", "pem", "123", transport=fake)
    return c


@mock.patch.object(apple_ads.es256, "client_secret", return_value="secret")
class Client(unittest.TestCase):
    def test_snapshot_shapes_and_headers(self, _):
        fake = FakeApple()
        snap = apple_ads.snapshot(client(fake), "2026-12-15", "2026-12-16")
        self.assertEqual(snap["campaigns"][0]["spend"], 12.5)
        self.assertEqual(snap["campaigns"][0]["spend_last_day"], 5.0)
        self.assertEqual([k["bid"] for k in snap["keywords"]], [1.1, 1.1, 1.1])
        api_calls = [c for c in fake.calls if c[1] != apple_ads.TOKEN_URL]
        self.assertTrue(all(c[2]["X-AP-Context"] == "adAccountId=123" for c in api_calls))
        self.assertTrue(all(c[2]["Authorization"] == "Bearer tok" for c in api_calls))
        self.assertEqual(sum(c[1] == apple_ads.TOKEN_URL for c in fake.calls), 1)

    def test_pages_through_large_reports(self, _):
        fake = FakeApple(keyword_rows=apple_ads.PAGE_SIZE + 5)
        snap = apple_ads.snapshot(client(fake), "2026-12-15", "2026-12-16")
        self.assertEqual(len(snap["keywords"]), apple_ads.PAGE_SIZE + 5)

    @mock.patch.object(apple_ads.time, "sleep")
    def test_retries_rate_limits(self, _sleep, _):
        fake = FakeApple(fail_first=2)
        apple_ads.snapshot(client(fake), "2026-12-15", "2026-12-16")
        self.assertEqual(_sleep.call_count, 2)

    def test_writes_send_only_the_changed_field(self, _):
        fake = FakeApple()
        c = client(fake)
        c.pause_keyword(5)
        c.set_keyword_bid(5, 0.9, "USD")
        c.pause_campaign(9)
        puts = [(c[1][len(apple_ads.BASE_URL):], c[3]) for c in fake.calls if c[0] == "PUT"]
        self.assertEqual(puts, [("/keywords/5", {"status": "PAUSED"}),
                                ("/keywords/5", {"bid": {"amount": "0.90", "currency": "USD"}}),
                                ("/campaigns/9", {"status": "PAUSED"})])

    def test_api_errors_raise(self, _):
        fake = FakeApple()
        with self.assertRaises(apple_ads.ApiError):
            client(fake).call("GET", "/nope")


if __name__ == "__main__":
    unittest.main()
