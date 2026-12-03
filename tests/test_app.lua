-- End-to-end check of the bundled app against a fake device (run after `python3 bundle.py`):
--   lua tests/test_app.lua
-- Covers the host contract (on_tick), per-source failure isolation and manual refresh.
dofile("index.lua")

local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

local files, drawn, hits, fail, tick_ms, last_url, saved_prefs = {}, {}, {}, {}, nil, nil, nil
local epoch = 100000
local millis = 0
local clock_minute = 5
local timers = {}
-- Runs the oldest pending host timer and returns the delay it was set with.
local function run_timer()
  for _, t in ipairs(timers) do
    if not t.done then t.done = true; t.fn(); return t.ms end
  end
end
local function pending_timers()
  local n = 0
  for _, t in ipairs(timers) do if not t.done then n = n + 1 end end
  return n
end
-- Ordered: the klines URL also contains "binance", so it must be matched first.
local BODIES = {
  {"klines", '{{1,"1","2","1","100","5"},{2,"1","2","1","110","6"},{3,"1","2","1","105","4"},{4,"1","2","1","105","4"},{5,"1","2","1","105","4"},{6,"1","2","1","105","4"},{7,"1","2","1","105","4"},{8,"1","2","1","105","4"}}'},
  {"binance", '{{symbol="BTCUSDT",lastPrice="100",priceChangePercent="1",highPrice="200",lowPrice="50",quoteVolume="3"}}'},
  {"markets", '{{current_price=150,price_change_percentage_24h=2}}'},
  {"global", '{data={total_market_cap={usd=2e12},total_volume={usd=1e11},market_cap_percentage={btc=50}}}'},
  {"alternative", '{data={{value="60",value_classification="Greed"}}}'},
  {"coindesk", '<rss><channel><title>CoinDesk</title><item><title><![CDATA[Fed &amp; bitcoin: calm before the storm]]></title><pubDate>Thu, 03 Dec 2026 12:10:56 +0000</pubDate></item><item><title>Second headline that is long enough to need a second line on the ticker</title></item></channel></rss>'},
  {"kraken", '{error={},result={XXMRZUSD={{1,"100","110","90","105","102","12",3},{2,"105","120","100","115","110","24",4}},last=2}}'},
}
local C = {
  fonts = {},
  clock = {
    now = function() return {epoch_sec = epoch, hour = 9, minute = clock_minute} end,
    millis = function() return millis end,
  },
  json = {
    decode = function(_, s) if s == "PREFS" then return saved_prefs end; return load("return " .. s)() end,
    encode = function(_, t)
      if t.assets then
        saved_prefs = {assets = {table.unpack(t.assets)}, refresh_sec = t.refresh_sec, chart_tf = t.chart_tf, chart_asset = t.chart_asset, show_news = t.show_news}
        return "PREFS"
      end
      return "{}"
    end,
  },
  storage = {read = function(_, n) return files[n] end, write = function(_, n, d) files[n] = d end},
  net = {
    keep_wifi = function() end,
    request = function(_, r, cb)
      for _, entry in ipairs(BODIES) do
        local key, body = entry[1], entry[2]
        if r.url:find(key, 1, true) then
          hits[key] = (hits[key] or 0) + 1
          last_url = r.url
          if fail[key] then cb(nil, {status = 500, body = "err"}) else cb(nil, {status = 200, body = body}) end
          return
        end
      end
    end,
  },
  set_tick = function(_, ms) tick_ms = ms end,
  after = function(_, ms, fn)
    local t = {ms = ms, fn = fn}
    t.cancel = function() t.done = true end
    timers[#timers + 1] = t
    return t
  end,
  invalidate = function() end,
}
local g = {clear = function() drawn = {} end, text = function(_, x, y, s) drawn[#drawn + 1] = s end, line = function() end,
     rect = function() end, polyline = function() end}
local function screen() return table.concat(drawn, " | ") end
local function reset_hits() hits = {} end

-- load: default 1 min tick, everything fetched once
on_load(C)
eq(tick_ms, 60000, "default tick is 60 s")
eq(hits.binance, 1, "binance on load")
eq(hits.klines, 5, "klines: four trends + the 1h chart")
eq(hits.markets, nil, "unselected xmr is not fetched")
eq(hits.global, 1, "global on load")
eq(hits.alternative, 1, "fng on load")
eq(hits.coindesk, 1, "news on load, for the ticker")
on_draw(C, g)
assert(screen():find("Fed & bitcoin: calm before the storm", 1, true), "ticker shows the first headline")
assert(screen():find("1/2", 1, true), "ticker position")
eq(pending_timers(), 1, "ticker playback started on load")

-- Playback: a one-page headline holds 5 s, then the long one is shown page by page (1 s), holds
-- 5 s on its last page, and the line returns to headline 1 and stays still.
eq(run_timer(), 5000, "single-page headline pauses before the next one")
on_draw(C, g)
assert(screen():find("2/2", 1, true) and screen():find("Second headline", 1, true), "ticker moves to the second headline")
assert(not screen():find("ticker", 1, true), "first page of a long headline")
eq(run_timer(), 1000, "page interval")
on_draw(C, g)
assert(screen():find("second line on the ticker", 1, true) and screen():find("2/2", 1, true), "second page")
eq(run_timer(), 5000, "last page pauses")
on_draw(C, g)
assert(screen():find("1/2", 1, true) and screen():find("Fed & bitcoin", 1, true), "returns to the first headline")
eq(pending_timers(), 0, "ticker stays still after one round")

-- Every active source follows the selected auto-refresh interval.
reset_hits(); epoch = epoch + 60; clock_minute = 6
on_tick(C, 60000)
eq(hits.binance, 1, "binance on tick")
eq(hits.global, 1, "global on tick")
eq(hits.alternative, 1, "fng on tick")
eq(hits.klines, 5, "trend and chart on tick")
eq(hits.coindesk, 1, "news on tick")
eq(hits.markets, nil, "unselected xmr remains inactive")
on_draw(C, g)
assert(screen():find("Refreshed at 09:06", 1, true), "global freshness follows the auto tick")
eq(pending_timers(), 1, "a tick replays the ticker")
assert(screen():find("1/2", 1, true), "ticker restarts at the first headline")
assert(not screen():find("CoinGecko", 1, true), "global source label hidden after loading")
assert(not screen():find("cached", 1, true), "nothing flagged when all fresh")
assert(not screen():find("updated", 1, true), "no status chatter")

-- binance failing: block flagged, price kept, others untouched
fail.binance = true
reset_hits(); epoch = epoch + 60
on_tick(C, 60000)
on_draw(C, g)
assert(screen():find("Binance (cached)", 1, true), "binance flagged cached")
assert(screen():find("Price error: HTTP 500", 1, true), "error shown on the bottom line")
assert(screen():find("$100.00", 1, true), "last price kept")
assert(not screen():find("CoinGecko (", 1, true), "coingecko not flagged")

-- backoff: next tick right after failure (60 s backoff) is allowed, but a second failure waits 120 s
reset_hits(); epoch = epoch + 60
on_tick(C, 60000)
eq(hits.binance, 1, "retry after first backoff")
reset_hits(); epoch = epoch + 60
on_tick(C, 60000)
eq(hits.binance, nil, "second backoff holds off the retry")

-- manual refresh forces every source, ignoring backoff and intervals
fail.binance = false
reset_hits(); epoch = epoch + 20
on_input(C, {type = "pointer", phase = "up", x = 400, y = 760})
eq(hits.binance, 1, "forced binance")
eq(hits.klines, 5, "forced trend and chart")
eq(hits.markets, nil, "unselected xmr is not forced")
eq(hits.global, 1, "forced global")
eq(hits.alternative, 1, "forced fng")
eq(hits.coindesk, 1, "forced news")
on_draw(C, g)
assert(not screen():find("cached", 1, true), "recovered after manual refresh")
assert(not screen():find("error", 1, true), "error line gone after recovery")

-- interval button cycles 1 min -> 5 min -> manual -> 1 min and drives the host tick
on_input(C, {type = "pointer", phase = "up", x = 50, y = 760})
eq(tick_ms, 300000, "5 min")
on_input(C, {type = "pointer", phase = "up", x = 50, y = 760})
eq(tick_ms, 0, "manual stops the tick")
on_input(C, {type = "pointer", phase = "up", x = 50, y = 760})
eq(tick_ms, 60000, "back to 1 min")

-- chart tabs fetch and cache the selected interval
reset_hits()
on_input(C, {type = "pointer", phase = "up", x = 320, y = 525})
eq(hits.klines, 1, "1d candles fetched on first selection")
assert(last_url:find("interval=1d", 1, true), "1d interval requested")
on_input(C, {type = "pointer", phase = "up", x = 320, y = 525})
eq(hits.klines, 1, "1d is fresh, no refetch")
on_input(C, {type = "pointer", phase = "up", x = 370, y = 525})
eq(hits.klines, 2, "1y candles fetched on first selection")
assert(last_url:find("interval=1d", 1, true) and last_url:find("limit=365", 1, true), "1y requests 365 daily candles")
on_draw(C, g)
assert(not screen():find("candles", 1, true), "no chart caption")

-- Side-key press helper used from here on.
local function press(key, gap)
  millis = millis + (gap or 600)
  on_input(C, {type = "key", phase = "down", key = key})
  on_input(C, {type = "key", phase = "up", key = key})
end

-- Tapping the ticker opens the NEWS panel; headlines always refresh, a hidden chart does not.
on_input(C, {type = "pointer", phase = "up", x = 200, y = 125})
eq(saved_prefs.show_news, true, "tapping the ticker opens NEWS")
on_input(C, {type = "pointer", phase = "up", x = 320, y = 525})
eq(saved_prefs.show_news, false, "back to the chart")
reset_hits()
on_input(C, {type = "pointer", phase = "up", x = 430, y = 525})
eq(hits.coindesk, nil, "news is already fresh from the ticker")
eq(hits.klines, nil, "chart is not fetched while news is shown")
eq(saved_prefs.show_news, true, "news selection saved")
on_draw(C, g)
assert(screen():find("HEADLINES", 1, true), "news title")
assert(screen():find("Fed & bitcoin: calm before the storm", 1, true), "parsed headline drawn")
assert(screen():find("Second headline", 1, true), "second headline drawn")
on_input(C, {type = "pointer", phase = "up", x = 430, y = 525})
eq(hits.coindesk, nil, "fresh news is not refetched on selection")
reset_hits(); epoch = epoch + 60
on_tick(C, 60000)
eq(hits.coindesk, 1, "news follows the auto tick")
eq(hits.klines, 4, "only the four trend requests run, no chart candles")
on_input(C, {type = "pointer", phase = "up", x = 40, y = 525})
on_draw(C, g)
assert(not screen():find("SELECT CHART ASSET", 1, true), "chart asset is not selectable while news is shown")
fail.coindesk = true
reset_hits(); epoch = epoch + 60
on_tick(C, 60000)
on_draw(C, g)
assert(screen():find("(cached)", 1, true), "news flagged cached")
assert(screen():find("News unavailable: HTTP 500", 1, true), "news error on the bottom line")
assert(screen():find("Second headline", 1, true), "last headlines kept")
fail.coindesk = false
reset_hits(); epoch = epoch + 20
on_input(C, {type = "pointer", phase = "up", x = 400, y = 760})
eq(hits.coindesk, 1, "manual refresh includes news")
-- The key focus order skips the hidden chart selector: Up from the 1H tab reaches the last watchlist row.
for _ = 1, 7 do press("up") end
press("ok")
on_draw(C, g)
assert(screen():find("SELECT ASSET FOR ROW 4", 1, true), "focus skips the chart asset while news is shown")
on_input(C, {type = "pointer", phase = "up", x = 240, y = 710})
reset_hits()
on_input(C, {type = "pointer", phase = "up", x = 320, y = 525})
eq(saved_prefs.show_news, false, "chart tab leaves news")
eq(hits.klines, nil, "1d chart is still fresh")
on_draw(C, g)
assert(not screen():find("HEADLINES", 1, true), "chart is back")

-- Select DOGE for the fourth row and restore the persisted selection on restart.
on_input(C, {type = "pointer", phase = "up", x = 45, y = 316})
on_draw(C, g)
assert(screen():find("SELECT ASSET FOR ROW 4", 1, true), "asset picker opens")
assert(screen():find("CURRENT", 1, true) and screen():find("ROW 1", 1, true), "picker marks current and occupied rows")
on_input(C, {type = "pointer", phase = "up", x = 45, y = 90 + 5 * 58 + 10})
eq(saved_prefs.assets[4], "DOGEUSDT", "asset choice saved")
on_draw(C, g)
assert(screen():find("DOGE", 1, true), "chosen asset shown")
on_load(C)
on_draw(C, g)
assert(screen():find("DOGE", 1, true), "asset choice restored")
on_input(C, {type = "pointer", phase = "up", x = 45, y = 316})
on_input(C, {type = "pointer", phase = "up", x = 395, y = 710})
on_draw(C, g)
assert(screen():find("Page 2/4", 1, true), "picker advances to second page")
assert(screen():find("TRX", 1, true), "second page assets shown")
on_input(C, {type = "pointer", phase = "up", x = 45, y = 100})
eq(saved_prefs.assets[4], "TRXUSDT", "second page selection saved")

-- Chart selection shares the picker but has independent preferences and sources.
on_input(C, {type = "pointer", phase = "up", x = 270, y = 525})
on_input(C, {type = "pointer", phase = "up", x = 40, y = 525})
on_draw(C, g)
assert(screen():find("SELECT CHART ASSET", 1, true), "chart picker opens")
assert(not screen():find("ROW 1", 1, true) and not screen():find("CURRENT", 1, true), "chart picker has no watchlist occupancy labels")
on_input(C, {type = "pointer", phase = "up", x = 45, y = 90 + 9 * 58 + 10})
eq(saved_prefs.chart_asset, "XMRUSDT", "chart selection saved")
eq(hits.kraken, 1, "XMR chart uses Kraken")
on_draw(C, g)
assert(not screen():find("No chart data", 1, true), "XMR candles rendered")
on_load(C)
on_draw(C, g)
assert(not screen():find("No chart data", 1, true), "XMR chart restored")

-- Side keys: without a focus, OK retains the existing global refresh action.
reset_hits(); epoch = epoch + 20
on_input(C, {type = "key", phase = "down", key = "ok"})
eq(hits.binance, 1, "unfocused OK refreshes")
reset_hits()
on_input(C, {type = "key", phase = "up", key = "ok"})
eq(hits.binance, nil, "key release ignored")

-- Down enters dashboard focus at its first touch target; OK opens its picker.
on_input(C, {type = "key", phase = "down", key = "down"})
on_input(C, {type = "key", phase = "down", key = "ok"})
on_draw(C, g)
assert(screen():find("SELECT ASSET FOR ROW 1", 1, true), "focused asset opens picker")

-- Repeated events are ignored. At the last row, one more down advances a page;
-- the new first row can then be selected with OK.
on_input(C, {type = "key", phase = "repeat", key = "ok"})
on_draw(C, g)
assert(screen():find("SELECT ASSET FOR ROW 1", 1, true), "key repeat ignored")
for _ = 1, 9 do press("down") end
press("down")
on_draw(C, g)
assert(screen():find("Page 2/4", 1, true), "down at final row advances picker page")
on_input(C, {type = "key", phase = "down", key = "ok"})
eq(saved_prefs.assets[1], "TRXUSDT", "picker OK selects focused asset")

-- At the first row, up returns to the preceding page and puts focus on its last row.
on_input(C, {type = "key", phase = "down", key = "down"})
on_input(C, {type = "key", phase = "down", key = "ok"})
for _ = 1, 10 do press("down") end
press("up")
on_draw(C, g)
assert(screen():find("Page 1/4", 1, true), "up at first row returns picker page")
press("ok")
eq(saved_prefs.assets[1], "XMRUSDT", "upwards page turn focuses the last row")

-- Fast presses turn from inside a page. Duplicate down events without a
-- release and explicit repeat events must not count as a second press.
on_input(C, {type = "pointer", phase = "up", x = 45, y = 205})
on_input(C, {type = "pointer", phase = "up", x = 45, y = 100})
eq(saved_prefs.assets[1], "BTCUSDT", "reset row before double-press checks")
press("down")
press("ok")
millis = millis + 600
on_input(C, {type = "key", phase = "down", key = "down"})
millis = millis + 30
on_input(C, {type = "key", phase = "down", key = "down"})
on_input(C, {type = "key", phase = "repeat", key = "down"})
on_input(C, {type = "key", phase = "up", key = "down"})
on_draw(C, g)
assert(screen():find("Page 1/4", 1, true), "a held key does not turn the page")
press("down", 120)
on_draw(C, g)
assert(screen():find("Page 2/4", 1, true), "double down turns to the next page")
press("down", 120)
on_draw(C, g)
assert(screen():find("Page 2/4", 1, true), "a third press starts a new gesture")
press("down")
press("up")
press("up", 160)
on_draw(C, g)
assert(screen():find("Page 1/4", 1, true), "double up turns to the previous page")
press("ok")
eq(saved_prefs.assets[1], "XMRUSDT", "double up focuses the previous page's last row")

print("test_app: ok")
