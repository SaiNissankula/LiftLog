import copy
import datetime as dt
import json
import tempfile
import tomllib
import unittest
from pathlib import Path
from unittest import mock

from liftlog_ads import run

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = str(ROOT / "fixtures" / "sample_snapshot.json")
DAY = dt.date(2026, 12, 22)


class Run(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.args = ["--policy", str(ROOT / "policy.toml"), "--history", str(self.tmp / "h.json"), "--out", str(self.tmp / "out")]

    def test_fixture_dry_run_writes_report_and_history(self):
        self.assertEqual(run.main(self.args + ["--fixture", FIXTURE], today=DAY), 0)
        history = json.loads((self.tmp / "h.json").read_text())
        self.assertEqual(history[0]["mode"], "dry run")
        self.assertEqual(len(history[0]["actions"]), 4)
        html = (self.tmp / "out" / "index.html").read_text()
        self.assertIn("workout tracker", html)
        self.assertIn("Would apply (dry run)", (self.tmp / "out" / "summary.md").read_text())

    def test_same_day_rerun_replaces_entry(self):
        run.main(self.args + ["--fixture", FIXTURE], today=DAY)
        run.main(self.args + ["--fixture", FIXTURE], today=DAY)
        run.main(self.args + ["--fixture", FIXTURE], today=DAY + dt.timedelta(days=1))
        self.assertEqual([h["date"] for h in json.loads((self.tmp / "h.json").read_text())], ["2026-12-22", "2026-12-23"])

    def test_no_credentials_and_no_fixture_exits(self):
        with mock.patch.dict("os.environ", {}, clear=True):
            self.assertEqual(run.main(self.args, today=DAY), 2)

    def _live(self, dry_run, apply_flag):
        pol = tomllib.loads((ROOT / "policy.toml").read_text())
        pol["safety"]["dry_run"] = dry_run
        fake = mock.Mock()
        snap = json.loads(Path(FIXTURE).read_text())
        with mock.patch.object(run.policy, "load", return_value=pol), \
             mock.patch.object(run, "live_client", return_value=(fake, [])), \
             mock.patch.object(run.apple_ads, "snapshot", return_value=snap):
            run.main(self.args + (["--apply"] if apply_flag else []), today=DAY)
        return fake

    def test_writes_need_both_policy_and_flag(self):
        for dry_run, flag in [(True, False), (True, True), (False, False)]:
            fake = self._live(dry_run, flag)
            self.assertFalse(fake.pause_keyword.called or fake.set_keyword_bid.called, (dry_run, flag))
        fake = self._live(False, True)
        fake.pause_keyword.assert_called_once_with(2)
        self.assertEqual(fake.set_keyword_bid.call_count, 3)

    def test_fixture_never_writes_even_with_apply(self):
        pol = tomllib.loads((ROOT / "policy.toml").read_text())
        pol["safety"]["dry_run"] = False
        with mock.patch.object(run.policy, "load", return_value=pol), mock.patch.object(run, "apply") as applied:
            run.main(self.args + ["--fixture", FIXTURE, "--apply"], today=DAY)
        applied.assert_not_called()


if __name__ == "__main__":
    unittest.main()
