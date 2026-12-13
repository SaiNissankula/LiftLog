import copy
import datetime as dt
import json
import unittest
from pathlib import Path

from liftlog_ads import policy

ROOT = Path(__file__).resolve().parents[1]
POLICY = policy.load(ROOT / "policy.toml")
SNAP = json.loads((ROOT / "fixtures" / "sample_snapshot.json").read_text())
DAY = dt.date(2026, 12, 22)


def by_id(decision):
    return {a.target_id: a for a in decision.actions}


class KeywordRules(unittest.TestCase):
    def test_sample_day(self):
        acts = by_id(policy.decide(SNAP, POLICY, DAY))
        self.assertNotIn(1, acts)                       # $2.50 per install: leave it
        self.assertEqual(acts[2].kind, "pause_keyword")  # $9 spent, 0 installs
        self.assertEqual((acts[3].kind, acts[3].value), ("set_bid", 2.0))   # clamp to ceiling
        self.assertEqual((acts[4].kind, acts[4].value), ("set_bid", 0.9))   # $7 per install: lower
        self.assertEqual((acts[5].kind, acts[5].value), ("set_bid", 0.9))   # $1.50 per install: raise

    def test_never_bids_outside_floor_and_ceiling(self):
        snap = copy.deepcopy(SNAP)
        snap["keywords"][3]["bid"] = 0.35  # expensive keyword already near the floor
        snap["keywords"][4]["bid"] = 1.95  # cheap keyword already near the ceiling
        acts = by_id(policy.decide(snap, POLICY, DAY))
        self.assertEqual(acts[4].value, POLICY["bids"]["floor"])
        self.assertEqual(acts[5].value, POLICY["bids"]["ceiling"])
        for a in acts.values():
            if a.kind == "set_bid":
                self.assertGreaterEqual(a.value, POLICY["bids"]["floor"])
                self.assertLessEqual(a.value, POLICY["bids"]["ceiling"])

    def test_no_bid_changes_before_enough_taps(self):
        snap = copy.deepcopy(SNAP)
        snap["keywords"] = [dict(snap["keywords"][3], taps=5)]
        self.assertEqual(policy.decide(snap, POLICY, DAY).actions, [])

    def test_paused_keywords_and_campaigns_are_left_alone(self):
        snap = copy.deepcopy(SNAP)
        for k in snap["keywords"]:
            k["status"] = "PAUSED"
        self.assertEqual(policy.decide(snap, POLICY, DAY).actions, [])
        snap = copy.deepcopy(SNAP)
        snap["campaigns"][0]["status"] = "PAUSED"
        self.assertEqual(policy.decide(snap, POLICY, DAY).actions, [])

    def test_change_limit_keeps_pauses_first(self):
        pol = copy.deepcopy(POLICY)
        pol["safety"]["max_changes_per_run"] = 1
        d = policy.decide(SNAP, pol, DAY)
        self.assertEqual([a.kind for a in d.actions], ["pause_keyword"])
        self.assertEqual(len(d.skipped), 3)
        self.assertTrue(any("held back" in f for f in d.flags))


class StopRules(unittest.TestCase):
    def test_kill_date_pauses_everything(self):
        d = policy.decide(SNAP, POLICY, dt.date(2027, 1, 5))
        self.assertEqual([(a.kind, a.target_id) for a in d.actions], [("pause_campaign", 444555666)])
        self.assertTrue(any("kill date" in f for f in d.flags))

    def test_cap_pauses_everything(self):
        snap = copy.deepcopy(SNAP)
        snap["campaigns"][0]["spend"] = 237.5  # exactly 95% of $250
        d = policy.decide(snap, POLICY, DAY)
        self.assertEqual([a.kind for a in d.actions], ["pause_campaign"])

    def test_just_under_cap_keeps_running(self):
        snap = copy.deepcopy(SNAP)
        snap["campaigns"][0]["spend"] = 237.49
        self.assertNotIn("pause_campaign", [a.kind for a in policy.decide(snap, POLICY, DAY).actions])


class Flags(unittest.TestCase):
    def test_kill_rules_flag_but_do_not_act(self):
        d = policy.decide(SNAP, POLICY, DAY, {"d7_retention": 0.12, "organic_downloads": 2})
        self.assertTrue(any(f.startswith("Kill rule 1") for f in d.flags))
        self.assertTrue(any(f.startswith("Kill rule 2") for f in d.flags))
        self.assertNotIn("pause_campaign", [a.kind for a in d.actions])

    def test_healthy_numbers_raise_no_kill_flag(self):
        d = policy.decide(SNAP, POLICY, DAY, {"d7_retention": 0.31, "organic_downloads": 10})
        self.assertFalse(any(f.startswith("Kill rule") for f in d.flags))

    def test_daily_overspend_flag(self):
        snap = copy.deepcopy(SNAP)
        snap["campaigns"][0]["spend_last_day"] = 14.0
        self.assertTrue(any("daily cap" in f for f in policy.decide(snap, POLICY, DAY).flags))

    def test_metrics(self):
        m = policy.decide(SNAP, POLICY, DAY).metrics
        self.assertAlmostEqual(m["cpi"], 62.4 / 19)
        self.assertEqual(m["days_to_kill"], 14)


if __name__ == "__main__":
    unittest.main()
