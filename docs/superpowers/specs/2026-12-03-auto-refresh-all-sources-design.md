# Auto-refresh all active sources design

## Goal

Make the footer's `AUTO 1 MIN` / `AUTO 5 MIN` setting control the refresh
cadence for every currently active data source, not only prices. The footer's
`Refreshed at` value must advance with successful global-stat refreshes at that
same cadence.

## Refresh behavior

On each automatic host tick, request all active sources: market prices, trend
candles for the watchlist, the selected chart, global market statistics, and
Fear & Greed. Request XMR market data only when XMR is in the watchlist. The
selected chart asset/timeframe remains the only chart source fetched.

The existing busy guard prevents overlapping fetches for a source, and the
existing failure backoff remains in force so a repeatedly failing source is
not retried on every tick. When automatic refresh is set to MANUAL, host ticks
remain disabled. The manual `REFRESH` action continues to force all active
sources as it does today.

## Timestamp

Display the global-stat source's last successful timestamp. Since global
statistics are requested on each eligible automatic tick, the footer timestamp
tracks the selected auto interval whenever that source succeeds. A failed
global-stat request does not advance the timestamp.

## Request volume and constraints

At a one-minute interval there can be 1,440 automatic ticks per day, but this
is not the total HTTP request count: a tick fans out to multiple requests,
including one trend request per watchlist symbol. The existing API layer
serializes requests through a queue, while the source-level backoff handles
failures. The change does not add parallel requests or alter endpoint limits.
Real-device monitoring should confirm that the selected interval works with
the upstream APIs and that queues drain before the next tick.

## Verification

Update the fake-host app test to assert that a regular tick fetches all active
sources, including trend/chart candles and global/Fear & Greed data, while
excluding unselected XMR. Confirm the footer timestamp reflects the global
source. Retain checks for failure backoff, manual refresh, and interval-button
behavior, then run the Lua tests after regenerating `index.lua`.
