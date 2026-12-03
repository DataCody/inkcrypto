# News panel design

## Goal

Show recent crypto headlines on the dashboard without adding a page or
shrinking any existing block. The BTC chart area becomes a switchable panel:
the chart, or a list of news headlines.

## Layout

The panel occupies the existing chart area (y=510 to 724). Its tab row gains a
fourth tab, `NEWS`, after `1H`, `1D` and `1Y`; the row moves left to make room.
The rest of the dashboard is unchanged.

With `NEWS` selected, the panel shows the three most recent headlines. Each
shows a local `MM-DD HH:MM` time and up to two lines of title in a font slightly
smaller than the dashboard body text; a longer title ends in `...`. The chart
asset selector is hidden while `NEWS` is active, because the chart is not on
screen, and it is skipped by key focus.

The selected tab is saved in preferences and restored at startup. Existing
`1H` / `1D` / `1Y` behaviour is unchanged.

## Navigation

`NEWS` is the fourth entry in the tab group of the existing key-focus order, so
Up/Down reaches it and OK selects it, like any other tab. Touch uses the same
semantic hit id. No other key behaviour changes.

## Refresh

Only the panel's visible content is fetched on an automatic tick: the selected
chart source for `1H` / `1D` / `1Y`, or the news source for `NEWS`. They are
never fetched together, so request volume stays at the level set by the
all-sources auto-refresh design.

- Selecting `NEWS` fetches immediately when there is no news yet, the last
  fetch failed, or the data is older than 30 minutes.
- The manual `REFRESH` action forces every active source, which includes the
  news source while `NEWS` is selected.
- Failures use the existing per-source backoff and keep the last good headlines
  with the existing `(cached)` flag.
- The footer's `Refreshed at` still shows the global-stats time.

## Data and parsing

Source: the CoinDesk RSS feed (`https://www.coindesk.com/arc/outboundfeeds/rss/`),
the first three `<item>` entries.

`api.lua` only decodes JSON today, so add a plain-text request next to
`request_json`, sharing its queue, timeout and error handling, and a
`fetch_news` wrapper. A pure parsing function in a new `news.lua` module (bundled
like the others) extracts each item's `<title>` and `<pubDate>` with Lua
patterns, and returns `{title, epoch}` entries.

Parsing rules, from the live feed: titles are wrapped in `<![CDATA[...]]>`; they
contain XML/HTML entities (for example `&amp;`) and typographic punctuation. The
parser unwraps CDATA, decodes entities, and maps typographic quotes and dashes
to ASCII so the device font does not show missing-glyph boxes. The RFC 822
`pubDate` is converted to epoch seconds and formatted in the device's local
time. The feed's own channel `<title>` is skipped.

News is cached with the other data in `market.json`, so the panel is populated
at startup.

## Constraints

The feed is about 31 KB. Whether the device's HTTP layer accepts a response that
large is not verified and must be checked on hardware. If it does not, the
fallback is a smaller source or a ranged request, which would be a separate
change.

## Verification

Extend the unit and fake-host tests to cover:

- `news.lua` parsing: CDATA, entities, typographic punctuation, a missing or
  malformed item, and the channel title being skipped.
- `NEWS` tab: it appears, persists, and the chart is not fetched while it is
  selected (and the news is not fetched while a chart is selected).
- Immediate fetch on selection when stale, and failure keeping cached headlines
  with backoff.
- Key navigation reaches the `NEWS` tab.

Run the Lua test suite after regenerating `index.lua`.
