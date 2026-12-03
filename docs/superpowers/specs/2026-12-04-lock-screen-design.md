# Lock screen design

## Goal

Keep the dashboard current while the device is locked, at a pace that follows the
app's own auto-refresh choice, and avoid anything that would make the app fight the
system's own lock or power settings.

## What the host does

Documented in the inkemu notes (the device contract, section 15); none of it could
be checked on a device:

- When the device locks or sleeps, the app session ends (`on_leave`): no tick, no
  timers, no requests. Unlocking starts a new session (`on_load`).
- An app may declare a lock screen: a separate entry file that runs one short session
  on lock and one on every wake, at an interval of 30 to 3600 s that the file can set
  with `ctx.lock:set_interval`. With `net` set, the host gives the session the network
  only when it allows it (battery, failed connections) and at most once per
  `net_interval_sec` (the interval by default).
- `ctx.system:act("sleep")` works only inside an input event, so the app cannot lock
  the device after idle time by itself. `ctx.device.lock_timer` is only a flag that
  the device supports lock-screen timers, not the system's idle timeout. The idle lock
  therefore stays the system's setting; the app adds no idle timer of its own.

## Design

`manifest.json` declares `lockscreen.lua` with `net` and a 60 s first interval.
`bundle.py` now writes two files, `index.lua` and `lockscreen.lua`, from the same
modules; the entry files `main.lua` and `lockscreen.lua` are the only ones not wrapped
as modules.

Each lock-screen session:

1. Reads the saved preferences. Its next wake is the auto-refresh choice (60 or 300 s,
   never outside 30 to 3600); in manual mode, 3600 s.
2. If the host gave it the network and the app is not in manual mode, refreshes four
   sources into the shared cache: prices of the watchlist (not XMR), global stats,
   Fear & Greed and the headlines. Each result is merged into `market.json` with
   `Storage.patch_cache`, which keeps everything else in the file, including the
   chart, the trends and the other sources' freshness. Trends and the chart are not
   refreshed, to keep a wake short.
3. Draws the dashboard from the cache with the normal renderer. The buttons are
   replaced by a note, "LOCKED  updates every N min" or "LOCKED  manual refresh only".
   The ticker line shows the newest headline of today, first page. The session then ends.

A wake without the network just redraws the cache, so the screen stays valid and the
clock moves on.

## Costs and limits

Every networked wake turns on Wi-Fi, makes four requests and redraws the screen, so
at one-minute wakes the battery cost is real; the 5 minute choice is gentler. The host
decides when the network is allowed. The simulator does not emulate that rule or the
battery, so the whole lock screen is unverified on a device.

## Verification

- `tests/test_lockscreen.lua`: the next-wake interval for each preference (including the
  30 s floor and manual mode), which sources are requested, that the cache keeps what it
  held, what is drawn (price, clock, headline, the note, no buttons), and a session with
  no network.
- Simulator: lock, let it wake with the live network, and check the log and the screen.
