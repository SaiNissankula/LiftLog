"""Decide what the bot does today. Pure functions: no network, no clock.

Order of precedence:
1. Kill date reached -> pause every enabled campaign, nothing else.
2. Lifetime spend at the pause threshold -> pause every enabled campaign.
3. Otherwise per keyword: clamp bids into [floor, ceiling], pause keywords
   that burned money with no install, lower expensive ones, raise cheap ones.
Kill rules (retention, organic ratio) only raise flags: Sai makes the call.
"""
import datetime as dt
import tomllib
from dataclasses import dataclass, field


def load(path):
    with open(path, "rb") as fh:
        return tomllib.load(fh)


@dataclass
class Action:
    kind: str            # pause_campaign | pause_keyword | set_bid
    target_id: int
    label: str
    reason: str
    value: float | None = None

    def as_dict(self):
        return {k: v for k, v in self.__dict__.items() if v is not None}


@dataclass
class Decision:
    actions: list = field(default_factory=list)
    flags: list = field(default_factory=list)
    metrics: dict = field(default_factory=dict)
    skipped: list = field(default_factory=list)


def cpi(spend, installs):
    return spend / installs if installs else None


def decide(snap, policy, today: dt.date, asc=None):
    d = Decision()
    budget, bids, kw, kill, safety = (policy[k] for k in ("budget", "bids", "keywords", "kill", "safety"))
    kill_date = dt.date.fromisoformat(policy["test"]["kill_date"])
    campaigns = snap.get("campaigns", [])
    live = [c for c in campaigns if c.get("status") == "ENABLED"]

    spend = round(sum(c["spend"] for c in campaigns), 2)
    installs = sum(c["installs"] for c in campaigns)
    taps = sum(c["taps"] for c in campaigns)
    impressions = sum(c.get("impressions", 0) for c in campaigns)
    last_day = round(sum(c.get("spend_last_day", 0) for c in campaigns), 2)
    d.metrics = {
        "spend": spend, "installs": installs, "taps": taps, "impressions": impressions,
        "cpi": cpi(spend, installs), "ttr": taps / impressions if impressions else None,
        "conversion": installs / taps if taps else None,
        "cap": budget["lifetime_cap"], "cap_used": spend / budget["lifetime_cap"],
        "spend_last_day": last_day, "days_to_kill": (kill_date - today).days,
    }

    # Kill rules: flags only.
    asc = asc or {}
    if asc.get("d7_retention") is not None and asc["d7_retention"] < kill["min_d7_retention"]:
        d.flags.append(f"Kill rule 1: Day-7 retention {asc['d7_retention']:.0%} is under {kill['min_d7_retention']:.0%}")
    if asc.get("organic_downloads") is not None and installs:
        ratio = asc["organic_downloads"] / installs
        d.metrics["organic_per_paid"] = ratio
        if ratio < kill["min_organic_per_paid"]:
            d.flags.append(f"Kill rule 2: {ratio:.2f} organic downloads per paid install, under {kill['min_organic_per_paid']:.2f}")
    if last_day > budget["daily_cap"] * 1.2:
        d.flags.append(f"Spent ${last_day:.2f} on the last day, over the ${budget['daily_cap']:.2f} daily cap: check the Apple Ads daily budget")

    # 1 and 2: stop everything.
    stop = None
    if today >= kill_date:
        stop = f"kill date {kill_date} reached"
    elif spend >= budget["lifetime_cap"] * budget["pause_at_fraction"]:
        stop = f"spent ${spend:.2f} of the ${budget['lifetime_cap']:.2f} cap"
    if stop:
        d.flags.append(f"All campaigns paused: {stop}")
        d.actions = [Action("pause_campaign", c["id"], c["name"], stop) for c in live]
        return d

    # 3: keywords in live campaigns.
    live_ids = {c["id"] for c in live}
    for k in snap.get("keywords", []):
        if k["campaign_id"] not in live_ids or k.get("status") != "ENABLED":
            continue
        action = keyword_action(k, bids, kw)
        if action:
            d.actions.append(action)

    limit = safety["max_changes_per_run"]
    if len(d.actions) > limit:
        # Pauses first: they only ever save money.
        d.actions.sort(key=lambda a: a.kind != "pause_keyword")
        d.skipped = d.actions[limit:]
        d.actions = d.actions[:limit]
        d.flags.append(f"{len(d.skipped)} more changes held back by max_changes_per_run = {limit}")
    return d


def keyword_action(k, bids, kw):
    label = f"{k['text']} ({k.get('match_type', '').lower()})"
    bid = k.get("bid") or 0.0
    if bid > bids["ceiling"]:
        return Action("set_bid", k["id"], label, f"bid ${bid:.2f} is over the ${bids['ceiling']:.2f} ceiling", bids["ceiling"])
    if k["installs"] == 0 and k["spend"] >= kw["pause_spend_without_install"]:
        return Action("pause_keyword", k["id"], label, f"${k['spend']:.2f} spent, no installs")
    if k["taps"] < kw["min_taps_to_judge"] or not bid:
        return None
    k_cpi = cpi(k["spend"], k["installs"])
    if k_cpi is not None and k_cpi > kw["lower_if_cpi_above"]:
        new = round(max(bids["floor"], bid - bids["step"]), 2)
        if new < bid:
            return Action("set_bid", k["id"], label, f"cost per install ${k_cpi:.2f} over ${kw['lower_if_cpi_above']:.2f}", new)
    if k_cpi is not None and k_cpi < kw["raise_if_cpi_below"] and k["installs"] >= kw["raise_min_installs"]:
        new = round(min(bids["ceiling"], bid + bids["step"]), 2)
        if new > bid:
            return Action("set_bid", k["id"], label, f"cost per install ${k_cpi:.2f} under ${kw['raise_if_cpi_below']:.2f}", new)
    return None
