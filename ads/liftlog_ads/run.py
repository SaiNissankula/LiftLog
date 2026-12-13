"""Daily run: pull a snapshot, decide, maybe apply, write the report.

python -m liftlog_ads.run --policy ads/policy.toml --history H.json --out DIR [--fixture F.json] [--apply]

Writes happen only when BOTH policy.safety.dry_run is false AND --apply is
passed. Without Apple Ads credentials in the environment it needs --fixture.
"""
import argparse
import datetime as dt
import json
import os
import sys
from pathlib import Path

from . import apple_ads, policy, report

ENV = ("APPLE_ADS_CLIENT_ID", "APPLE_ADS_TEAM_ID", "APPLE_ADS_KEY_ID", "APPLE_ADS_PRIVATE_KEY", "APPLE_ADS_AD_ACCOUNT_ID")


def live_client():
    missing = [k for k in ENV if not os.environ.get(k)]
    if missing:
        return None, missing
    e = os.environ
    return apple_ads.AppleAds(e["APPLE_ADS_CLIENT_ID"], e["APPLE_ADS_TEAM_ID"], e["APPLE_ADS_KEY_ID"],
                              e["APPLE_ADS_PRIVATE_KEY"], e["APPLE_ADS_AD_ACCOUNT_ID"]), []


def apply(client, actions, currency):
    done = []
    for a in actions:
        if a.kind == "pause_campaign":
            client.pause_campaign(a.target_id)
        elif a.kind == "pause_keyword":
            client.pause_keyword(a.target_id)
        elif a.kind == "set_bid":
            client.set_keyword_bid(a.target_id, a.value, currency)
        done.append(a)
    return done


def main(argv=None, today=None):
    p = argparse.ArgumentParser()
    p.add_argument("--policy", required=True)
    p.add_argument("--history", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--fixture")
    p.add_argument("--asc", help="JSON with d7_retention and organic_downloads (until AD-2 pulls them)")
    p.add_argument("--apply", action="store_true")
    args = p.parse_args(argv)

    pol = policy.load(args.policy)
    today = today or dt.date.today()
    start = pol["test"]["start_date"]
    end = min(today, dt.date.fromisoformat(pol["test"]["kill_date"])).isoformat()

    client = None
    if args.fixture:
        snap = json.loads(Path(args.fixture).read_text())
        source = "fixture"
    else:
        client, missing = live_client()
        if not client:
            print(f"No Apple Ads credentials ({', '.join(missing)}); pass --fixture for a dry run.", file=sys.stderr)
            return 2
        if dt.date.fromisoformat(start) > today:
            print(f"Test starts {start}; nothing to pull yet.")
            return 0
        snap = apple_ads.snapshot(client, start, end)
        source = "live"

    asc = json.loads(Path(args.asc).read_text()) if args.asc else None
    decision = policy.decide(snap, pol, today, asc)

    writes = args.apply and not pol["safety"]["dry_run"] and client is not None
    if writes:
        apply(client, decision.actions, pol["test"]["currency"])
    mode = "live" if writes else "dry run"

    entry = {
        "date": today.isoformat(), "source": source, "mode": mode,
        "metrics": decision.metrics, "flags": decision.flags,
        "actions": [a.as_dict() for a in decision.actions],
    }
    hist_path = Path(args.history)
    history = json.loads(hist_path.read_text()) if hist_path.exists() else []
    history = [h for h in history if h["date"] != entry["date"]] + [entry]
    hist_path.parent.mkdir(parents=True, exist_ok=True)
    hist_path.write_text(json.dumps(history, indent=1) + "\n")

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    (out / "summary.md").write_text(report.markdown(entry))
    (out / "index.html").write_text(report.dashboard(history, snap.get("keywords", [])))
    (out / "snapshot.json").write_text(json.dumps(snap, indent=1) + "\n")
    print(report.markdown(entry))
    return 0


if __name__ == "__main__":
    sys.exit(main())
