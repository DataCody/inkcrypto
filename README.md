# InkCrypto v0.1.7

An e-ink crypto dashboard for **Xteink X4 Pro**. Track four assets, explore candlestick charts and read headlines. Set the dashboard as your sleep screen to keep prices visible while the reader is locked.

**[Download inkcrypto-0.1.7.xtapp](https://github.com/DataCody/inkcrypto/releases/download/v0.1.7/inkcrypto-0.1.7.xtapp)** · [Release notes](https://github.com/DataCody/inkcrypto/releases/tag/v0.1.7) · [简体中文](README.zh-CN.md)

## Install or update

Requires XTOS Licorice with Ink App support. InkCrypto targets API 2.26 and uses Wi-Fi for market data.

1. Download the `.xtapp` above. Put the reader in USB mode and copy the file to the root of its SD card.
2. Safely eject the reader and exit USB mode. Open **All Files**, select the **All** filter, tap the package and confirm **Install**.
3. Connect to Wi-Fi and open **Side menu → Ink App → InkCrypto**. If Ink App is hidden, open **Settings → About** and quickly tap **Model** ten times.

Tap **LOCK ON** and confirm the system prompt. Press the power button briefly to test the sleep screen. Tap **LOCK OFF** after unlocking to clear the selection. The left button cycles between one minute, five minutes and manual mode. **REFRESH** requests an immediate update.

## Preview

| Dashboard | Lock screen |
| :---: | :---: |
| <img src="docs/screenshots/v0.1.7/dashboard.png" width="320" alt="Dashboard"> | <img src="docs/screenshots/v0.1.7/lockscreen.png" width="320" alt="Lock screen"> |

| Watchlist picker | News reader |
| :---: | :---: |
| <img src="docs/screenshots/v0.1.7/asset-picker.png" width="320" alt="Watchlist picker"> | <img src="docs/screenshots/v0.1.7/news.png" width="320" alt="News reader"> |


*Captured in inkemu with illustrative prices. Lock-screen wake behavior, power use and screen flashing in v0.1.7 still need hardware testing.*

## What it shows

- **Market overview:** total market capitalization, 24-hour trading volume, and BTC dominance.
- **Watchlist:** four selectable assets with price, 24-hour change, and a 24-hour trend. The default is BTC, ETH, SOL, and XRP. Tap an asset name, use PREV / NEXT to browse the 40 available choices, and tap a replacement. CURRENT identifies the asset in the row being edited, while ROW 1–4 identify assets used in other rows. Selecting an asset already in another row swaps the two rows. Choices are saved on the device.
- **Fear & Greed:** the latest index value and classification.
- **BTC range:** the 24-hour high and low, with a marker at the current price.
- **Selectable chart:** tap its asset name to open the same asset picker used by the watchlist. The selection is saved independently. Tap 1H, 1D, or 1Y to change the interval; chart data is cached separately per asset and interval. The 1H and 1D views show the most recent 48 hourly or daily candles. The 1Y view fetches 365 daily candles and groups them in batches of up to seven; its boundaries follow daily candles rather than an exact rolling calendar year. Volume bars are hollow for rising or unchanged candles and filled for falling candles.
- **News:** After either news feed returns HTTP 429, all news requests pause for 30 minutes, including manual and lock-screen refreshes. Cached headlines remain available. The next refresh tries the other feed. One line under the market-cap strip rolls through today's [CoinDesk](https://www.coindesk.com/) headlines. Each cycle shows up to five recent headlines. Each page appears once per cycle for at least six seconds. Tap the line (or focus it with the side keys and press OK) to open a scrollable page of all of today's headlines, each with its time, author, section, and summary. Scroll by swiping, with the bar on the right edge, with UP / DOWN, or with the Up / Down keys; BACK or OK closes it. Rolling stops in manual mode and while a page is open. Each batch of network requests triggers one redraw when it finishes. The firmware may still perform full refreshes. Low-quality items are filtered out (live blogs, sponsored posts, press releases, opinion, podcasts, videos, very short titles, near-duplicates). A CoinGecko status message replaces the line while that source has a problem. The feed carries only the newest 25 items and a short summary, not the article text (CoinDesk blocks automated article requests), and its roughly 31 KB size has been checked in the simulator only, not yet on a device.
- **Refresh and cache:** choose manual, one-minute, or five-minute refresh intervals for prices using the bottom-left button; tap REFRESH or press OK when no key target is focused to request a refresh. Data and preferences are stored locally so the last available data can be shown at startup.
- **Lock screen:** when the device locks or sleeps the app is closed, so nothing rolls and nothing is fetched; unlocking starts it again with an immediate refresh. The app also declares a lock screen (`lockscreen.lua`): on each lock-screen wake it refreshes prices, global stats, Fear & Greed and headlines when the host allows the network (it does not when the battery is low or Wi-Fi keeps failing), then draws the dashboard from the cache with a "LOCKED" note in place of the buttons. Wakes follow the auto-refresh choice (every 1 or 5 minutes; hourly with no refreshing in manual mode); the host never wakes more often than every 30 seconds. Trends and the chart are not refreshed while locked. The app cannot lock the device after idle time itself: that is the system's setting, and the app does not read it. The lock screen has been tested in the simulator only, so battery use and the manifest entry are unverified on a device.
- **Side-key navigation:** press Up/Down to focus the dashboard's tappable controls and OK to activate one. In an asset picker, Up/Down moves through assets. Quickly pressing the same direction twice or pressing past the first or last row changes page when available. OK selects the focused asset.

The dotted line in each watchlist trend marks the current price. The header clock is read from the device clock when the screen redraws; it is not a continuously running clock and the app does not report its time zone. The footer's `Refreshed at` timestamp is the last successful global-stat update and normally updates every five minutes. An error message replaces the timestamp when a source reports an error.

## Data sources

| Data | Source | Normal refresh |
| --- | --- | --- |
| Selected Binance assets and BTC 24-hour range | Binance public ticker API, quoted in USDT | Manual / 1 minute (default) / 5 minutes |
| Binance asset trends and selected asset candles, except XMR | Binance klines | 5 minutes |
| XMR chart candles and volume | Kraken XMR/USD OHLC | 5 minutes |
| XMR price and trend, when selected | CoinGecko markets | Selected interval |
| Global market cap, volume, and BTC dominance | CoinGecko global | 5 minutes |
| Fear & Greed Index | Alternative.me | 1 hour |
| Today's headlines and summaries | CoinDesk / The Block RSS | 15 minutes awake, 30 minutes locked |

Each tick checks which sources are due; in manual mode, automatic ticks are disabled. Each tick fans out to multiple serialized HTTP requests, including one trend request per watchlist symbol. When a request fails, the app retains available cached data and retries with exponential backoff, starting at one minute and capped at 15 minutes. Manual refresh bypasses normal intervals and backoff, subject to a 10-second per-source minimum and the news cooldown. Binance USDT prices are used as an approximation of USD. XMR watchlist data comes from CoinGecko while its chart uses Kraken XMR/USD, so prices may differ.

## Try it in the simulator

You need Python 3, Lua, and the `inkemu` emulator installed separately. From the project root:

```bash
python3 bundle.py
inkemu window . --net live --fresh --state /tmp/inkcrypto-emu
```

Tap the asset names, chart tabs, and footer buttons to interact. To run headlessly and save a screenshot:

```bash
inkemu run . --net live --fresh --state /tmp/inkcrypto-emu \
  --steps "wait 130s; shot; log" --out /tmp/inkcrypto-output
```

The simulator uses virtual time; `wait 130s` advances its clock without waiting 130 seconds in real time. The application requests live market data in these examples.

## Build from source

The manifest targets API 2.26 and requests network permission. Check the device firmware and API compatibility before installing. Packaging requires the upstream [touch-licorice-apps](https://github.com/omer-faruq-xteink/touch-licorice-apps) tools; the following example uses macOS:

```bash
brew install git python@3.12
git clone https://github.com/omer-faruq-xteink/touch-licorice-apps.git
cd touch-licorice-apps
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip cryptography Pillow
cd /path/to/inkcrypto
python bundle.py
cd -
mkdir -p apps/inkcrypto
cp /path/to/inkcrypto/{manifest.json,index.lua,lockscreen.lua,icon.png} apps/inkcrypto/
python xtpack.py apps/inkcrypto
```

Install the resulting `.xtapp` from `dist/` using the instructions above.

## CoinGecko API key

A CoinGecko Demo API key is optional. Without one, requests are still attempted but may be rate limited or rejected. To configure it, create `XTApps/inkcrypto/files/settings.txt` on the device:

```text
cg_demo_key=YOUR_DEMO_KEY
```

The key is sent in the `x-cg-demo-api-key` header. Keep the file private and do not commit the key.

## Development

The device runs the generated `index.lua` (the app) and `lockscreen.lua` (its lock screen); edit the modules in `src/`, then rebuild and test from the project root:

```bash
python3 bundle.py
lua tests/test_api.lua
lua tests/test_market.lua
lua tests/test_indicators.lua
lua tests/test_news.lua
lua tests/test_app.lua
lua tests/test_lockscreen.lua
```

`src/main.lua` handles state, scheduling, and device hooks; `api.lua` serializes HTTP requests; `market.lua` parses market data and defines the asset list; `indicators.lua` performs display calculations; `news.lua` parses and filters RSS headlines and plans the ticker; `clock.lua` formats clock values; `lockscreen.lua` is the lock-screen entry; `storage.lua` handles cache and preferences; and `renderer.lua` draws the interface and handles hit testing. `tests/test_app.lua` exercises the bundled app with a fake device.

The host permits only one HTTP request at a time, so network calls must go through the queue in `api.lua`. The host also has a drawing-command limit; keep new graphics economical. The upstream packer may include files such as tests and documentation in the package, so inspect its output if package size matters.

InkCrypto is a market display, not a trading or order-entry system.

## Contributing

Issues and pull requests are welcome. To propose a change:

1. Fork the repository on GitHub and clone your fork.
2. Create a branch for your change and edit the files in `src/` rather than the generated `index.lua` and `lockscreen.lua`.
3. Run `python3 bundle.py` and the Lua tests listed above. Include the regenerated `index.lua` and `lockscreen.lua` when source changes affect it.
4. Push your branch to your fork and open a pull request against this repository. Describe the change and how you tested it; include a screenshot for visible UI changes when possible.

You can also fork and modify InkCrypto for your own use without opening a pull request. If you find it useful, a GitHub star is appreciated.

## License

InkCrypto is available under the [MIT License](LICENSE). You may use, modify, and distribute it, including commercially, provided that you retain the copyright and license notice in copies or substantial portions of the software. See the license for the complete terms.
