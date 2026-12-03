# InkCrypto

An e-ink cryptocurrency dashboard for the Xteink X4 Pro running XTOS Licorice. InkCrypto displays a customizable watchlist, market indicators, and a selectable candlestick chart in a compact monochrome interface.

[简体中文](README.zh-CN.md)

![InkCrypto dashboard in the inkemu simulator](docs/screenshot.png)

*Simulator screenshot with live market data; prices are illustrative. InkCrypto is a source prototype and has not yet been verified on a physical device.*

![Asset picker showing current and occupied watchlist rows](docs/asset-picker.png)

*Asset picker: CURRENT marks the row being edited; ROW 1–4 show assets already in the watchlist.*

## What it shows

- **Market overview:** total market capitalization, 24-hour trading volume, and BTC dominance.
- **Watchlist:** four selectable assets with price, 24-hour change, and a 24-hour trend. The default is BTC, ETH, SOL, and XRP. Tap an asset name, use PREV / NEXT to browse the 40 available choices, and tap a replacement. CURRENT identifies the asset in the row being edited, while ROW 1–4 identify assets used in other rows. Selecting an asset already in another row swaps the two rows. Choices are saved on the device.
- **Fear & Greed:** the latest index value and classification.
- **BTC range:** the 24-hour high and low, with a marker at the current price.
- **Selectable chart:** tap its asset name to open the same asset picker used by the watchlist. The selection is saved independently. Tap 1H, 1D, or 1Y to change the interval; chart data is cached separately per asset and interval. The 1H and 1D views show the most recent 48 hourly or daily candles. The 1Y view fetches 365 daily candles and groups them in batches of up to seven; its boundaries follow daily candles rather than an exact rolling calendar year. Volume bars are hollow for rising or unchanged candles and filled for falling candles.
- **News:** the fourth chart tab, NEWS, replaces the chart with the three latest [CoinDesk](https://www.coindesk.com/) headlines and their local publication times. A single line under the market-cap strip also plays the headlines once after each news refresh: long titles are split into one-line pages shown for 1 s each, the last page of a headline stays for 5 s, and the line then returns to the first headline and stays still. Each page change redraws the screen, so expect a few extra partial refreshes per cycle; tap the line to open NEWS. A CoinGecko status message replaces that line while the source has a problem. Headlines are fetched on every refresh; a hidden chart is not. The tab is remembered across restarts, and the chart asset selector is hidden while it is shown. The roughly 31 KB feed has been checked in the simulator only, not yet on a device.
- **Refresh and cache:** choose manual, one-minute, or five-minute refresh intervals for all active data using the bottom-left button; tap REFRESH or press OK when no key target is focused to request a refresh. Data and preferences are stored locally so the last available data can be shown at startup.
- **Side-key navigation:** press Up/Down to focus the dashboard's tappable controls and OK to activate one. In an asset picker, Up/Down moves through assets. Quickly pressing the same direction twice or pressing past the first or last row changes page when available. OK selects the focused asset.

The dotted line in each watchlist trend marks the current price. The header clock is read from the device clock when the screen redraws; it is not a continuously running clock and the app does not report its time zone. The footer's `Refreshed at` timestamp is the last successful global-stat update and follows the selected auto-refresh interval. An error message replaces the timestamp when a source reports an error.

## Data sources

| Data | Source | Normal refresh |
| --- | --- | --- |
| Selected Binance assets and BTC 24-hour range | Binance public ticker API, quoted in USDT | Manual / 1 minute (default) / 5 minutes |
| Binance asset trends and selected asset candles, except XMR | Binance klines | Selected interval |
| XMR chart candles and volume | Kraken XMR/USD OHLC | Selected interval |
| XMR price and trend, when selected | CoinGecko markets | Selected interval |
| Global market cap, volume, and BTC dominance | CoinGecko global | Selected interval |
| Fear & Greed Index | Alternative.me | Selected interval |
| Top three headlines | CoinDesk RSS | Selected interval |

All active sources refresh on each selected auto-refresh tick; in manual mode, automatic ticks are disabled. Each tick fans out to multiple serialized HTTP requests, including one trend request per watchlist symbol. When a request fails, the app retains available cached data and retries with exponential backoff, starting at one minute and capped at 15 minutes. Manual refresh bypasses normal intervals and backoff, subject to a 10-second per-source minimum. Binance USDT prices are used as an approximation of USD. XMR watchlist data comes from CoinGecko while its chart uses Kraken XMR/USD, so prices may differ.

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

## Build and install on a device

The manifest targets API 2.26 and requests network permission. Check the device firmware and API compatibility before installing. Packaging requires the upstream [touch-licorice-apps](https://github.com/omer-faruq-xteink/touch-licorice-apps) tools; the following example uses macOS:

```bash
brew install git python@3.12
git clone https://github.com/omer-faruq-xteink/touch-licorice-apps.git
cd touch-licorice-apps
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip cryptography
cp -R /path/to/inkcrypto ./apps/inkcrypto
python apps/inkcrypto/bundle.py
python xtpack.py apps/inkcrypto
```

Find the resulting `.xtapp` under `dist/`, subject to the packer's output. Copy it to the SD card in USB mode, safely eject the device, then open the file in **All Files** to install it. The app can then be opened from **Ink App**. The Chinese guide includes additional device-menu notes.

The device build and installation flow have not yet been verified on physical hardware. In particular, check layout, refresh behavior, network access, and firmware compatibility on your device.

## CoinGecko API key

A CoinGecko Demo API key is optional. Without one, requests are still attempted but may be rate limited or rejected. To configure it, create `XTApps/inkcrypto/files/settings.txt` on the device:

```text
cg_demo_key=YOUR_DEMO_KEY
```

The key is sent in the `x-cg-demo-api-key` header. Keep the file private and do not commit the key.

## Development

The device runs the generated `index.lua`; edit the modules in `src/`, then rebuild and test from the project root:

```bash
python3 bundle.py
lua tests/test_api.lua
lua tests/test_market.lua
lua tests/test_indicators.lua
lua tests/test_news.lua
lua tests/test_app.lua
```

`src/main.lua` handles state, scheduling, and device hooks; `api.lua` serializes HTTP requests; `market.lua` parses market data and defines the asset list; `indicators.lua` performs display calculations; `news.lua` parses RSS headlines; `storage.lua` handles cache and preferences; and `renderer.lua` draws the interface and handles hit testing. `tests/test_app.lua` exercises the bundled app with a fake device.

The host permits only one HTTP request at a time, so network calls must go through the queue in `api.lua`. The host also has a drawing-command limit; keep new graphics economical. The upstream packer may include files such as tests and documentation in the package, so inspect its output if package size matters.

InkCrypto is a market display, not a trading or order-entry system.

## Contributing

Issues and pull requests are welcome. To propose a change:

1. Fork the repository on GitHub and clone your fork.
2. Create a branch for your change and edit the files in `src/` rather than `index.lua`.
3. Run `python3 bundle.py` and the Lua tests listed above. Include the regenerated `index.lua` when source changes affect it.
4. Push your branch to your fork and open a pull request against this repository. Describe the change and how you tested it; include a screenshot for visible UI changes when possible.

You can also fork and modify InkCrypto for your own use without opening a pull request. If you find it useful, a GitHub star is appreciated.

## License

InkCrypto is available under the [MIT License](LICENSE). You may use, modify, and distribute it, including commercially, provided that you retain the copyright and license notice in copies or substantial portions of the software. See the license for the complete terms.
