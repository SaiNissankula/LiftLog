"""Turn a day's run into a Markdown summary and a static dashboard page."""
import html


def fmt_money(v):
    return "–" if v is None else f"${v:,.2f}"


def fmt_pct(v):
    return "–" if v is None else f"{v:.0%}"


def markdown(entry):
    m = entry["metrics"]
    lines = [
        f"## LiftLog ads, {entry['date']} ({entry['mode']})", "",
        "| Spend | Cap used | Installs | Cost per install | Tap-through | Days to kill |",
        "|---|---|---|---|---|---|",
        f"| {fmt_money(m['spend'])} of {fmt_money(m['cap'])} | {fmt_pct(m['cap_used'])} | {m['installs']} | "
        f"{fmt_money(m['cpi'])} | {fmt_pct(m['ttr'])} | {m['days_to_kill']} |", "",
    ]
    if entry["flags"]:
        lines += ["**Flags**", ""] + [f"- {f}" for f in entry["flags"]] + [""]
    verb = "Applied" if entry["mode"] == "live" else "Would apply (dry run)"
    if entry["actions"]:
        lines += [f"**{verb}**", "", "| Action | Target | Reason |", "|---|---|---|"]
        for a in entry["actions"]:
            what = a["kind"].replace("_", " ") + (f" to ${a['value']:.2f}" if "value" in a else "")
            lines.append(f"| {what} | {a['label']} | {a['reason']} |")
    else:
        lines.append("No changes today.")
    return "\n".join(lines) + "\n"


def spend_chart(history, cap, width=640, height=180, pad=32):
    points = [(e["date"], e["metrics"]["spend"]) for e in history]
    if not points:
        return ""
    top = max(cap, max(s for _, s in points)) * 1.05
    n = max(len(points) - 1, 1)
    x = lambda i: pad + (width - 2 * pad) * i / n
    y = lambda v: height - pad - (height - 2 * pad) * v / top
    path = " ".join(f"{'M' if i == 0 else 'L'}{x(i):.1f},{y(v):.1f}" for i, (_, v) in enumerate(points))
    last_i, (last_d, last_v) = len(points) - 1, points[-1]
    return f"""<svg viewBox="0 0 {width} {height}" role="img" aria-label="Cumulative spend against the cap">
  <line x1="{pad}" x2="{width - pad}" y1="{y(cap):.1f}" y2="{y(cap):.1f}" class="cap"/>
  <text x="{width - pad}" y="{y(cap) - 6:.1f}" text-anchor="end" class="muted">cap {fmt_money(cap)}</text>
  <path d="{path}" class="line"/>
  <circle cx="{x(last_i):.1f}" cy="{y(last_v):.1f}" r="4" class="dot"/>
  <text x="{x(last_i):.1f}" y="{y(last_v) - 10:.1f}" text-anchor="end">{fmt_money(last_v)}</text>
  <text x="{pad}" y="{height - 8}" class="muted">{html.escape(points[0][0])}</text>
  <text x="{width - pad}" y="{height - 8}" text-anchor="end" class="muted">{html.escape(last_d)}</text>
</svg>"""


def dashboard(history, keywords):
    latest = history[-1]
    m = latest["metrics"]
    e = html.escape
    tiles = [
        ("Spend", f"{fmt_money(m['spend'])}", f"{fmt_pct(m['cap_used'])} of {fmt_money(m['cap'])}"),
        ("Installs (paid)", str(m["installs"]), f"{m['taps']} taps"),
        ("Cost per install", fmt_money(m["cpi"]), "target in policy.toml"),
        ("Days to kill review", str(m["days_to_kill"]), "pauses everything on the day"),
    ]
    tile_html = "".join(f'<div class="tile"><div class="muted">{e(a)}</div><div class="big">{e(b)}</div>'
                        f'<div class="muted">{e(c)}</div></div>' for a, b, c in tiles)
    flags = "".join(f"<li>{e(f)}</li>" for f in latest["flags"]) or "<li>None</li>"
    kw_rows = "".join(
        f"<tr><td>{e(k['text'])}</td><td>{e(k['status'].lower())}</td><td>{fmt_money(k['bid'])}</td>"
        f"<td>{fmt_money(k['spend'])}</td><td>{k['taps']}</td><td>{k['installs']}</td>"
        f"<td>{fmt_money(k['spend'] / k['installs'] if k['installs'] else None)}</td></tr>"
        for k in sorted(keywords, key=lambda k: -k["spend"]))
    log_rows = "".join(
        f"<tr><td>{e(h['date'])}</td><td>{e(h['mode'])}</td><td>{e(a['kind'].replace('_', ' '))}</td>"
        f"<td>{e(a['label'])}</td><td>{e(a['reason'])}</td></tr>"
        for h in reversed(history) for a in h["actions"])
    return f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>LiftLog ads</title>
<style>
:root {{ color-scheme: light dark; --fg:#1d1d1f; --muted:#6e6e73; --bg:#fff; --card:#f5f5f7; --accent:#0a7cff; --warn:#c93400; }}
@media (prefers-color-scheme: dark) {{ :root {{ --fg:#f5f5f7; --muted:#a1a1a6; --bg:#000; --card:#1c1c1e; --accent:#4da3ff; --warn:#ff9f0a; }} }}
body {{ font: 15px/1.45 -apple-system, system-ui, sans-serif; color:var(--fg); background:var(--bg); max-width:960px; margin:0 auto; padding:24px; }}
h1 {{ font-size:22px; margin:0 0 4px; }} h2 {{ font-size:16px; margin:28px 0 8px; }}
.muted {{ color:var(--muted); font-size:13px; }}
.tiles {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(180px,1fr)); gap:12px; margin-top:16px; }}
.tile {{ background:var(--card); border-radius:12px; padding:14px; }} .big {{ font-size:26px; font-weight:600; }}
svg {{ width:100%; height:auto; background:var(--card); border-radius:12px; }}
svg text {{ fill:var(--fg); font-size:12px; }} svg .muted {{ fill:var(--muted); }}
.line {{ fill:none; stroke:var(--accent); stroke-width:2.5; }} .dot {{ fill:var(--accent); }}
.cap {{ stroke:var(--warn); stroke-dasharray:4 4; }}
table {{ width:100%; border-collapse:collapse; font-size:14px; }} th,td {{ text-align:left; padding:6px 8px; border-bottom:1px solid var(--card); }}
th {{ color:var(--muted); font-weight:500; }} td:nth-child(n+3) {{ font-variant-numeric:tabular-nums; }}
ul.flags li {{ color:var(--warn); }}
</style></head><body>
<h1>LiftLog paid-ads test</h1>
<div class="muted">Updated {e(latest['date'])} · mode: {e(latest['mode'])} · Apple Ads Advanced, rules in ads/policy.toml</div>
<div class="tiles">{tile_html}</div>
<h2>Spend against the cap</h2>{spend_chart(history, m['cap'])}
<h2>Flags</h2><ul class="flags">{flags}</ul>
<h2>Keywords</h2><table><tr><th>Keyword</th><th>Status</th><th>Bid</th><th>Spend</th><th>Taps</th><th>Installs</th><th>Cost per install</th></tr>{kw_rows}</table>
<h2>Bot log</h2><table><tr><th>Date</th><th>Mode</th><th>Action</th><th>Target</th><th>Reason</th></tr>{log_rows or '<tr><td colspan="5">No actions yet</td></tr>'}</table>
</body></html>
"""
