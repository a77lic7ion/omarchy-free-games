# Free Games

Free game claims for your region from two public store feeds, with cover art and
new-title notifications. No account, no API key.

- **Epic Games Store** — current free games plus the upcoming ones, with windows.
- **Amazon Prime Gaming / Luna** — claimable titles with their claim links.

Region is South Africa (`FREE_GAMES_COUNTRY`, default `ZA`).

## Sources

| Source | Endpoint | Auth |
|---|---|---|
| Epic | `store-site-backend-static.ak.epicgames.com/freeGamesPromotions` | none |
| Prime / Luna | `feed.eikowagenknecht.com/lootscraper_amazon_game.xml` (LootScraper) | none |

Both are undocumented or community-run. The panel shows a plain
"source unavailable" state rather than failing when one of them changes shape.

## Where things live

- Plugin: `~/.config/omarchy/plugins/shaun.free-games`
- Cover cache: `~/.cache/shaun-free-games` (one file per image, downloaded once)
- Settings: `settings.json` beside this file — `notifyNew`, `notifyClosing`,
  plus the `seen`/`warned` lists used to edge-trigger notifications.

## Behaviour

- Refreshes when the panel opens, and every 30 minutes in the background.
- First successful fetch only records a baseline — no notification storm.
- `notifyNew` pings when a title appears that was not in the baseline.
- `notifyClosing` pings once per title when its claim window is under 26 hours.
- Bar button is the gift glyph; it highlights while anything is claimable now.

## Remove

Delete the plugin directory, remove `shaun.free-games` from `plugins[]` and
`bar.layout.right` in `~/.config/omarchy/shell.json`, then
`omarchy restart shell`. The cover cache can be deleted with the plugin.
