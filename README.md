# InkCrypto 0.1.0

A first-pass Lua InkApp for Xteink X4 Pro running XTOS Licorice.

## Features
- Binance public market-data REST: BTC, ETH and SOL vs USDT (USDT-quoted USD proxy).\n- CoinGecko Demo API: Monero (XMR) market data, refreshed every 30 minutes.
- CoinGecko `/global`: total market cap, total 24h volume, BTC dominance.
- Alternative.me Fear & Greed Index.
- 30-second BTC/ETH/SOL refresh; 30-minute XMR and global market metrics refresh; 1-hour sentiment refresh.
- Local JSON cache; manual refresh button.
- Black-and-white, low-fill e-ink layout.

## Firmware / API
Manifest declares API 2.0 and `net` permission. The community reverse-engineered API notes identify API 2.26 as available on Licorice build 26111201. Check Settings > About before installing. API details and signatures can change with firmware.

## CoinGecko Demo API key (recommended)
Create a free Demo key in CoinGecko Developer Dashboard. Create `settings.txt` in:
`XTApps/inkcrypto/files/settings.txt`

Contents:
`cg_demo_key=YOUR_DEMO_KEY`

The app sends it as `x-cg-demo-api-key`. Do not publish this file or commit your key to Git.

Without a key, the app still attempts CoinGecko endpoints; requests may be rate-limited or rejected. The 30-minute schedule keeps Demo-plan usage modest.

## Mac setup
```bash
brew install git python@3.12
mkdir -p ~/Projects && cd ~/Projects
git clone https://github.com/omer-faruq-xteink/touch-licorice-apps.git
cd touch-licorice-apps
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip cryptography
```

Copy this `inkcrypto/` folder into the cloned repository's `apps/` directory:
```bash
cp -R /path/to/inkcrypto ./apps/inkcrypto
python xtpack.py apps/inkcrypto
```
The resulting package is written under `dist/` (confirm the exact output printed by the packer).

Alternative: integrate the folder into the upstream repository and run:
```bash
python build_all.py
```

## Install
1. Put X4 Pro in USB mode and copy `inkcrypto.xtapp` to the SD card root.
2. Eject safely and leave USB mode.
3. On the reader open All Files, tap `inkcrypto.xtapp`, then confirm Install.
4. Reveal Ink App if needed: Settings > About > tap Model ten times quickly.
5. Drawer > Ink App > InkCrypto.

## Important notes
- This is a source prototype, not a verified `.xtapp` binary. It must be packed with the upstream packer.
- It has not been run on your physical device. Validate tick delivery (`ev.type == "tick"`) and API compatibility on your exact firmware. If automatic ticks are not delivered, keep the manual Refresh control and adapt to the event contract used by your build.
- Binance BTC/ETH/SOL prices are USDT-quoted exchange prices, not a consolidated USD index. USDT can trade slightly away from USD. XMR is aggregated by CoinGecko, so its source differs.
- CoinGecko market data is separate from Binance exchange tickers; the sources may differ.
- The screen refreshes only when data arrives / user input occurs; avoid 1-second polling on e-ink.
- Do not use this app as an execution or trading system.
