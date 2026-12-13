# Ads bot

A daily GitHub Action that runs LiftLog's one-month Apple Ads test inside hard caps. It pulls Apple Ads reports, applies the rules in [`policy.toml`](policy.toml), and writes a dashboard. It is part of the launch plan in [docs/STATUS.md](../docs/STATUS.md): a capped paid-ads test as a learning exercise, with a kill review at release + 30 days (2027-01-05).

Nothing here touches the app. The app still collects no data, has no ads SDK and makes no attribution calls. Paid installs come from Apple Ads' own reports, not from the device.

## What it can and can't do

| The bot can | Only Sai can |
|---|---|
| Pause a keyword that spent 2 × the target cost per install with no install | Create the Apple Ads account, add payment, set budgets |
| Lower a keyword's bid one step when installs cost too much | Launch a campaign or add keywords |
| Raise a keyword's bid one step, never above `bids.ceiling` | Raise a budget or the bid ceiling (a PR to `policy.toml`) |
| Pause every campaign at 95% of the lifetime cap or on the kill date | Turn writes on, and make the kill call |

Kill rules 1 and 2 from STATUS.md only raise flags. Writes need two switches: `safety.dry_run = false` in `policy.toml` **and** the repo variable `ADS_APPLY = true`. Either one off means the bot only logs what it would do. At most `safety.max_changes_per_run` changes happen per day, pauses first.

## Daily loop

1. **Pull.** [Apple Ads Platform API](https://developer.apple.com/documentation/apple-ads-platform-api) (`api.ads.apple.com/v1`): campaign and keyword reports from `test.start_date`, plus current keyword bids.
2. **Decide.** [`policy.py`](liftlog_ads/policy.py): stop rules first (kill date, cap), then one keyword rule each.
3. **Act.** Only with both switches on.
4. **Report.** The run summary goes to the Actions job summary; the dashboard (`index.html`) is a run artifact and is committed with `history.json` to the `ads-data` branch.

## Setup (Sai)

1. Apple Ads Advanced: create the account, add payment, create one search results campaign with the daily budget from `policy.toml`, and leave it paused.
2. In Apple Ads, invite an API user (API Account Manager), then:
   ```sh
   openssl ecparam -genkey -name prime256v1 -noout -out private-key.pem
   openssl ec -in private-key.pem -pubout -out public-key.pem
   ```
   Paste `public-key.pem` under Account Settings > API. Keep `private-key.pem` out of the repo.
3. Add repo secrets: `APPLE_ADS_CLIENT_ID`, `APPLE_ADS_TEAM_ID`, `APPLE_ADS_KEY_ID`, `APPLE_ADS_PRIVATE_KEY` (the PEM text), `APPLE_ADS_AD_ACCOUNT_ID`.
4. Run the **Ads** workflow by hand and check the dry-run summary.
5. Enable the campaign. After a day of dry runs that look right, set `dry_run = false` in a PR and the repo variable `ADS_APPLY` to `true`.

Until the secrets exist, the scheduled run skips, and a manual run shows a demo from [`fixtures/sample_snapshot.json`](fixtures/sample_snapshot.json).

## Run locally

```sh
cd ads
python3 -m unittest discover -s tests -t .
python3 -m liftlog_ads.run --policy policy.toml --history /tmp/h.json --out /tmp/ads --fixture fixtures/sample_snapshot.json
open /tmp/ads/index.html
```

Python 3.11+ and the `openssl` CLI. No third-party packages.

## Not built yet

- App Store Connect Analytics pull for Day-7 retention and organic downloads (AD-2). Until then, pass them with `--asc file.json` (`{"d7_retention": 0.24, "organic_downloads": 12}`) or read them in App Store Connect.
- Weekly keyword proposals as a PR (AD-5) and a custom product page variant (AD-6).
