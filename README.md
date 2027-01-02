# InkCrypto v0.1.17

Turn your **Xteink X4 Pro** into an e-ink market dashboard. Follow four assets, check candlestick charts and read today’s headlines. Keep prices on screen while the reader sleeps.

**[Download inkcrypto-0.1.17.xtapp](https://github.com/DataCody/inkcrypto/releases/download/v0.1.17/inkcrypto-0.1.17.xtapp)** · [Release notes](https://github.com/DataCody/inkcrypto/releases/tag/v0.1.17) · [简体中文](README.zh-CN.md)

| Dashboard | Lock screen |
| :---: | :---: |
| <img src="docs/screenshots/v0.1.13/dashboard.png" width="320" alt="Dashboard"> | <img src="docs/screenshots/v0.1.13/lockscreen.png" width="320" alt="Lock screen"> |

Both screens use **AUTO 30 MIN** in this example. On the lock screen, the header shows the last redraw time. **Refreshed at** shows when the app last retrieved prices successfully.

## Install or update

Requires XTOS Licorice with Ink App support. InkCrypto targets API 2.26 and uses Wi-Fi for market data.

1. Download the `.xtapp` above. Put the reader in USB mode and copy the file to the root of its SD card.
2. Safely eject the reader and exit USB mode. Open **All Files**, select the **All** filter, tap the package and confirm **Install**.
3. Connect to Wi-Fi and open **Side menu → Ink App → InkCrypto**. If Ink App is hidden, open **Settings → About** and quickly tap **Model** ten times.

Tap the open padlock and confirm to enable the InkCrypto sleep screen. Tap the closed padlock to disable it. The left button sets the refresh interval for both screens. **REFRESH** requests an immediate update.

## Watchlist and news

Tap a symbol to replace an asset or the headline below the market totals to open the reader. The chart has its own asset selector.

| Asset picker | News reader |
| :---: | :---: |
| <img src="docs/screenshots/v0.1.13/asset-picker.png" width="320" alt="Asset picker"> | <img src="docs/screenshots/v0.1.13/news.png" width="320" alt="News reader"> |

*All four screenshots were captured in inkemu running v0.1.13. Prices are illustrative. Fonts, screen refreshes and power use may vary on hardware.*

## Refresh and battery

- **AUTO** cycles through 1 minute (default), 5, 15 and 30 minutes, 1 hour and MANUAL. The app saves your choice. In manual mode the lock screen wakes hourly to display cached data without network requests.
- **Power saving** increases the minimum automatic interval to 30 minutes at 10–19% charge. Below 10%, automatic network updates pause. REFRESH still works. Charging restores the selected interval at the next power check. See the [device test protocol in Chinese](docs/battery/README.md).
- **Lock-screen recovery** follows the age of the last successful price update. If prices updated at 10:00 and the 10:05 request failed, the next attempt is due at 11:00. The clock still follows AUTO. Each new hour of stale prices allows one price request, even if the reader missed several hours. Other sources resume on the next AUTO wake after recovery. Before the first successful quote, retries are one hour apart. You can always refresh manually in the app.
- **Price age** appears when a Binance ticker request fails or the last success is at least a minute overdue. Global figures, XMR and charts have independent timestamps. Locked sessions update Binance prices and eligible global, sentiment and news data when the firmware permits. Charts, trends and XMR prices stay cached.
- **Controls** let you use Up and Down to focus a control, then OK to activate it. Press OK without a selection to refresh. In the asset picker, double-press Up or Down to change pages. In the news reader, scroll with the side keys or swipe. BACK or OK closes the reader.
- **Charts** show 48 hourly or daily candles in 1H and 1D views. The 1Y view groups 365 daily candles into seven-day periods. The dotted line on each watchlist trend marks the current price.

## Data sources

| Data | Source | Normal refresh |
| --- | --- | --- |
| Selected Binance assets and BTC 24-hour range | Binance public ticker API, quoted in USDT | 1 minute (default), 5, 15 or 30 minutes, 1 hour or manual |
| Binance asset trends and selected asset candles, except XMR | Binance klines | 5 minutes |
| XMR chart candles and volume | Kraken XMR/USD OHLC | 5 minutes |
| XMR price and trend, when selected | CoinGecko markets | Selected interval |
| Global market cap, volume, and BTC dominance | CoinGecko global | 5 minutes |
| Fear & Greed Index | Alternative.me | 1 hour |
| Today's headlines and summaries | CoinDesk / The Block RSS | 15 minutes awake, 30 minutes locked |

Each tick checks which sources are due; in manual mode, automatic ticks are disabled. Due requests run one at a time. A batch normally triggers one redraw. The firmware controls full-screen refreshes. When a foreground request fails, the app retains available cached data and retries with exponential backoff, starting at one minute and capped at 15 minutes. Manual refresh bypasses normal intervals and backoff, subject to a 10-second per-source minimum and the news cooldown. Binance USDT prices are used as an approximation of USD. XMR watchlist data comes from CoinGecko while its chart uses Kraken XMR/USD, so prices may differ.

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
lua tests/test_power.lua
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
