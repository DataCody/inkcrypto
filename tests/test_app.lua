-- End-to-end check of the bundled app against a fake device (run after `python3 bundle.py`):
--   lua tests/test_app.lua
-- Covers the host contract (on_tick), per-source failure isolation and manual refresh.
dofile("index.lua")

local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

local files, drawn, hits, fail, tick_ms, last_url, saved_prefs = {}, {}, {}, {}, nil, nil, nil
local epoch = 1796288700   -- 2026-12-03 09:05:00 UTC; the fake clock runs on UTC
local millis = 0
local invalidations = 0
local timers = {}
local clock_timer
-- Runs the oldest pending ticker timer and returns the delay it was set with.
local function run_timer()
  for _, t in ipairs(timers) do
    if t ~= clock_timer and not t.done then t.done = true; t.fn(); return t.ms end
  end
end
local function pending_timers()
  local n = 0
  for _, t in ipairs(timers) do if t ~= clock_timer and not t.done then n = n + 1 end end
  return n
end
-- An RSS document of {title, pub, summary, author, cats} items.
local function feed(items)
  local out = {"<rss><channel><title>CoinDesk</title>"}
  for _, it in ipairs(items) do
    out[#out + 1] = "<item><title><![CDATA[" .. it.title .. "]]></title><description><![CDATA[" .. (it.summary or "") ..
      "]]></description><dc:creator>" .. (it.author or "") .. "</dc:creator>" .. (it.cats or "<category>News</category>") ..
      "<pubDate>" .. it.pub .. "</pubDate></item>"
  end
  out[#out + 1] = "</channel></rss>"
  return table.concat(out)
end
-- Today (UTC, the fake clock's zone): two headlines, one of them long enough for two ticker pages.
-- The live blog and the item from yesterday must not reach the ticker.
local news_body = feed({
  {title = "Fed &amp; bitcoin: calm before the storm", pub = "Thu, 03 Dec 2026 08:30:00 +0000", summary = "<p>Rates hold steady.</p>",
   author = "Ann Writer", cats = "<category>Markets</category><category>News</category>"},
  {title = "Second headline that is long enough to need a second line on the ticker", pub = "Thu, 03 Dec 2026 07:00:00 +0000",
   summary = "More detail.", author = "Bob Reporter"},
  {title = "Live updates: bitcoin keeps falling today", pub = "Thu, 03 Dec 2026 08:00:00 +0000",
   cats = "<category>Markets</category><category>Live News</category>"},
  {title = "Yesterday's headline is old news now", pub = "Wed, 02 Dec 2026 20:00:00 +0000"},
})

-- Ordered: the klines URL also contains "binance", so it must be matched first.
local BODIES = {
  {"klines", '{{1,"1","2","1","100","5"},{2,"1","2","1","110","6"},{3,"1","2","1","105","4"},{4,"1","2","1","105","4"},{5,"1","2","1","105","4"},{6,"1","2","1","105","4"},{7,"1","2","1","105","4"},{8,"1","2","1","105","4"}}'},
  {"binance", '{{symbol="BTCUSDT",lastPrice="100",priceChangePercent="1",highPrice="200",lowPrice="50",quoteVolume="3"}}'},
  {"markets", '{{current_price=150,price_change_percentage_24h=2}}'},
  {"global", '{data={total_market_cap={usd=2e12},total_volume={usd=1e11},market_cap_percentage={btc=50}}}'},
  {"alternative", '{data={{value="60",value_classification="Greed"}}}'},
  {"coindesk", function() return news_body end},
  {"theblock", function() return news_body end},
  {"kraken", '{error={},result={XXMRZUSD={{1,"100","110","90","105","102","12",3},{2,"105","120","100","115","110","24",4}},last=2}}'},
}
local C = {
  fonts = {},
  clock = {
    now = function()
      local day_s = epoch % 86400
      return {epoch_sec = epoch, year = 2026, month = 12, day = 3, hour = day_s // 3600, minute = day_s % 3600 // 60}
    end,
    millis = function() return millis end,
  },
  json = {
    decode = function(_, s) if s == "PREFS" then return saved_prefs end; return load("return " .. s)() end,
    encode = function(_, t)
      if t.assets then
        saved_prefs = {assets = {table.unpack(t.assets)}, refresh_sec = t.refresh_sec, chart_tf = t.chart_tf, chart_asset = t.chart_asset}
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
        if type(body) == "function" then body = body() end
        if r.url:find(key, 1, true) then
          hits[key] = (hits[key] or 0) + 1
          last_url = r.url
          if fail[key] then cb(nil, {status = tonumber(fail[key]) or 500, body = "err"}) else cb(nil, {status = 200, body = body}) end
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
  invalidate = function() invalidations = invalidations + 1 end,
}
local g = {clear = function() drawn = {} end, text = function(_, x, y, s) drawn[#drawn + 1] = s end, line = function() end,
     rect = function() end, polyline = function() end}
local function screen() return table.concat(drawn, " | ") end
local function reset_hits() hits = {} end

-- load: default 1 min tick, everything fetched once
on_load(C)
clock_timer = timers[1]
eq(clock_timer.ms, 60000, "clock scheduled at the next minute")
eq(invalidations, 1, "one redraw for all startup requests")
eq(tick_ms, 60000, "default tick is 60 s")
eq(hits.binance, 1, "binance on load")
eq(hits.klines, 5, "klines: four trends + the 1h chart")
eq(hits.markets, nil, "unselected xmr is not fetched")
eq(hits.global, 1, "global on load")
eq(hits.alternative, 1, "fng on load")
eq(hits.coindesk, 1, "news on load, for the ticker")
on_draw(C, g)
assert(screen():find("Fed & bitcoin: calm before the storm", 1, true), "ticker shows the newest headline of today")
assert(not screen():find("Live updates", 1, true), "the live blog is filtered out")
eq(pending_timers(), 1, "ticker rolling started on load")

-- Rolling: the one-page headline stays for its 30 s slot, the long one shows its two pages, each
-- for half its slot, then the cycle starts again.
eq(run_timer(), 30000, "slot of a one-page headline is 60 s / 2")
on_draw(C, g)
assert(screen():find("Second headline", 1, true) and not screen():find("Fed & bitcoin", 1, true), "ticker moves to the second headline")
assert(not screen():find("ticker", 1, true), "first page of a long headline")
local before = invalidations
local dwell = run_timer()
eq(dwell, 15000, "two pages share one 30-second slot")
assert(invalidations > before, "a page change redraws")
on_draw(C, g)
assert(screen():find("second line on the ticker", 1, true), "second page")
local runs = 0
repeat
  run_timer()
  runs = runs + 1
  on_draw(C, g)
until screen():find("Fed & bitcoin", 1, true) or runs > 40
eq(runs, 1, "no repeated pages")
assert(not screen():find("Second headline", 1, true), "back at the newest headline after the passes")
assert(not screen():find("1/2", 1, true) and not screen():find("%d/%d"), "no position counter")
eq(pending_timers(), 1, "and it keeps rolling")

-- Only prices need a refresh after one minute.
before = invalidations
reset_hits(); epoch = epoch + 60
on_tick(C, 60000)
eq(invalidations, before + 1, "one price redraw")
eq(hits.binance, 1, "binance on tick")
eq(hits.global, nil, "global waits")
eq(hits.alternative, nil, "fng waits")
eq(hits.klines, nil, "trend and chart wait")
eq(hits.coindesk, nil, "news waits")
eq(hits.markets, nil, "unselected xmr remains inactive")
on_draw(C, g)
assert(screen():find("Refreshed at 2026-12-03 09:06", 1, true), "price timestamp advances independently")
eq(pending_timers(), 1, "an unchanged cycle keeps its timer")
assert(screen():find("Fed & bitcoin", 1, true), "and its place")
assert(not screen():find("CoinGecko", 1, true), "global source label hidden after loading")
assert(not screen():find("cached", 1, true), "nothing flagged when all fresh")
assert(not screen():find("updated", 1, true), "no status chatter")

-- binance failing: block flagged, price kept, others untouched
fail.binance = true
reset_hits(); epoch = epoch + 60
on_tick(C, 60000)
on_draw(C, g)
assert(screen():find("Binance (cached)", 1, true), "binance flagged cached")
assert(screen():find("Prices 1 min old | 09:06", 1, true), "error shown on the bottom line")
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
before = invalidations
reset_hits(); epoch = epoch + 20
on_input(C, {type = "pointer", phase = "up", x = 400, y = 760})
eq(invalidations, before + 1, "manual refresh draws once")
eq(hits.binance, 1, "forced binance")
eq(hits.klines, 5, "forced trend and chart")
eq(hits.markets, nil, "unselected xmr is not forced")
eq(hits.global, 1, "forced global")
eq(hits.alternative, 1, "forced fng")
eq(hits.coindesk, 1, "forced news")
on_draw(C, g)
assert(not screen():find("cached", 1, true), "recovered after manual refresh")
assert(not screen():find("error", 1, true), "error line gone after recovery")

-- Every AUTO choice drives the host tick and is saved for the lock screen.
for _, sec in ipairs({300, 900, 1800, 3600, 0}) do
  on_input(C, {type = "pointer", phase = "up", x = 50, y = 760})
  eq(tick_ms, sec * 1000, "host tick")
  eq(saved_prefs.refresh_sec, sec, "saved shared interval")
end
eq(tick_ms, 0, "manual stops the tick")
eq(pending_timers(), 0, "and the ticker rolling")
local before, requests = invalidations, hits.binance
epoch = epoch + 67
clock_timer.done = true
clock_timer.fn()
clock_timer = timers[#timers]
eq(clock_timer.ms, (60 - epoch % 60) * 1000, "late clock callback realigns with wall time")
eq(invalidations, before + 1, "clock redraws in manual mode")
eq(hits.binance, requests, "clock does not fetch prices")
epoch = epoch - 67
on_input(C, {type = "pointer", phase = "up", x = 50, y = 760})
eq(tick_ms, 60000, "back to 1 min")
eq(pending_timers(), 1, "rolling resumes")

-- chart tabs fetch and cache the selected interval
reset_hits()
on_input(C, {type = "pointer", phase = "up", x = 390, y = 525})
eq(hits.klines, 1, "1d candles fetched on first selection")
assert(last_url:find("interval=1d", 1, true), "1d interval requested")
on_input(C, {type = "pointer", phase = "up", x = 390, y = 525})
eq(hits.klines, 1, "1d is fresh, no refetch")
on_input(C, {type = "pointer", phase = "up", x = 440, y = 525})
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

-- A failing feed keeps the last headlines without hiding the footer.
fail.coindesk = true
reset_hits(); epoch = epoch + 900
on_tick(C, 900000)
on_draw(C, g)
eq(hits.coindesk, 1, "news due after 15 minutes")
assert(not screen():find("News unavailable", 1, true), "cached news remains available")
assert(screen():find("Fed & bitcoin", 1, true), "last headlines kept")
fail.coindesk = false
reset_hits(); epoch = epoch + 20
on_input(C, {type = "pointer", phase = "up", x = 400, y = 760})
eq(hits.coindesk, 1, "manual refresh includes news")

-- A changed cycle continues at the headline that was showing.
run_timer()
on_draw(C, g)
assert(screen():find("Second headline", 1, true), "second headline showing")
news_body = feed({
  {title = "A brand new headline just arrived", pub = "Thu, 03 Dec 2026 09:00:00 +0000"},
  {title = "Fed &amp; bitcoin: calm before the storm", pub = "Thu, 03 Dec 2026 08:30:00 +0000"},
  {title = "Second headline that is long enough to need a second line on the ticker", pub = "Thu, 03 Dec 2026 07:00:00 +0000"},
})
epoch = epoch + 900
on_tick(C, 900000)
on_draw(C, g)
assert(screen():find("Second headline", 1, true) and not screen():find("brand new", 1, true), "cycle of three continues at the headline it was on")

-- The reader: a busy day of twelve headlines, each with a long summary.
local items = {}
for i = 1, 12 do
  items[i] = {title = string.format("Headline number %02d of the busy day", i), pub = string.format("Thu, 03 Dec 2026 08:%02d:00 +0000", 59 - i),
    summary = string.rep("Summary words for item " .. i .. ". ", 8), author = "Cy Reporter", cats = "<category>Markets</category>"}
end
news_body = feed(items)
epoch = epoch + 900
on_tick(C, 900000)
on_draw(C, g)
assert(screen():find("Headline number 01", 1, true), "the newest of the twelve")
eq(run_timer(), 12000, "the cycle is the newest five, 60 s / 5 each")
before = invalidations
run_timer(); run_timer(); run_timer()
assert(invalidations > before, "ticker keeps redrawing on the dashboard")
on_draw(C, g)
assert(screen():find("Headline number 05", 1, true), "ticker at the fifth headline")
run_timer()
on_draw(C, g)
assert(screen():find("Headline number 01", 1, true) and not screen():find("Headline number 06", 1, true), "the cycle stops at five and starts over")
run_timer(); run_timer(); run_timer(); run_timer()
-- The ticker is at headline 5 again: tapping it opens the reader there.
on_draw(C, g)
assert(screen():find("Headline number 05", 1, true), "ticker at the fifth headline")
on_input(C, {type = "pointer", phase = "up", x = 200, y = 125})
on_draw(C, g)
assert(screen():find("TODAY'S NEWS", 1, true) and screen():find("12 items", 1, true), "reader opens")
assert(screen():find("Headline number 05", 1, true) and not screen():find("Headline number 04", 1, true), "positioned at the headline on the ticker")
assert(screen():find("Cy Reporter - Markets", 1, true) and screen():find("Summary words for item 5", 1, true), "meta line and summary")
assert(not screen():find("MARKET WATCH", 1, true), "reader covers the dashboard")
before = invalidations
run_timer()
eq(invalidations, before, "the ticker stays quiet while the reader is open")

-- Scrolling: swipe, buttons, bar, keys; the page cannot leave its bounds.
local function first_visible()
  for n = 1, 12 do
    if screen():find(string.format("Headline number %02d", n), 1, true) then return n end
  end
end
local function at(input)
  on_input(C, input)
  on_draw(C, g)
  return first_visible()
end
eq(first_visible(), 5, "the reader opened at the fifth headline")
eq(at({type = "pointer", phase = "up", gesture = "swipe_down", x = 240, down_y = 100, y = 9000}), 1, "swiping down past the top stops at the top")
local swiped = at({type = "pointer", phase = "up", gesture = "swipe_up", x = 240, down_y = 500, y = 200})
assert(swiped > 1 and swiped < 4, "a swipe up moves the content up by about the swipe distance")
local paged = at({type = "pointer", phase = "up", x = 400, y = 710})
assert(paged > swiped, "DOWN pages down")
local barred = at({type = "pointer", phase = "up", x = 458, y = 660})
assert(barred > paged, "tapping the bar below its thumb pages down")
assert(at({type = "pointer", phase = "up", x = 458, y = 60}) < barred, "tapping the bar above its thumb pages up")
local up_to = at({type = "pointer", phase = "up", x = 80, y = 710})
assert(up_to < paged, "UP pages up")
local resting = screen()
press("down"); press("down")
on_draw(C, g)
assert(screen() ~= resting, "the Down key scrolls a few lines")
press("up"); press("up")
on_draw(C, g)
eq(screen(), resting, "and the Up key scrolls back")
assert(at({type = "pointer", phase = "up", gesture = "swipe_up", x = 240, down_y = 5000, y = 0}) >= 8, "swiping up past the end stops at the end")
assert(screen():find("Headline number 12", 1, true), "the last headline is on the last page")
on_input(C, {type = "pointer", phase = "up", x = 240, y = 710})
on_draw(C, g)
assert(screen():find("MARKET WATCH", 1, true), "BACK returns to the dashboard")


-- Keys: the ticker is the first focus target; OK opens the reader, OK again closes it.
press("down")
on_draw(C, g)
press("ok")
on_draw(C, g)
assert(screen():find("TODAY'S NEWS", 1, true), "OK on the focused ticker opens the reader")
press("ok")
on_draw(C, g)
assert(screen():find("MARKET WATCH", 1, true), "OK closes the reader")

-- Restore the small feed for the remaining checks.
news_body = feed({{title = "Fed &amp; bitcoin: calm before the storm", pub = "Thu, 03 Dec 2026 08:30:00 +0000"}})
epoch = epoch + 900
on_tick(C, 900000)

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
on_input(C, {type = "pointer", phase = "up", x = 340, y = 525})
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

-- Down enters dashboard focus at the ticker, the next Down reaches the first asset row; OK opens its picker.
on_input(C, {type = "key", phase = "down", key = "down"})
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

fail.coindesk = 429
reset_hits(); epoch = epoch + 900
on_tick(C, 900000)
eq(hits.coindesk, 1, "rate limited")
reset_hits(); epoch = epoch + 1799
on_input(C, {type = "pointer", phase = "up", x = 400, y = 760})
eq(hits.coindesk, nil, "manual refresh respects rate limit")
eq(hits.theblock, nil, "no immediate fallback")
on_draw(C, g)
assert(screen():find("Fed & bitcoin", 1, true) and not screen():find("News unavailable", 1, true))
news_body = feed({{title = "A fresh headline after the rate limit", pub = "Thu, 03 Dec 2026 10:00:00 +0000"}})
epoch = epoch + 1
on_tick(C, 60000)
eq(hits.theblock, 1, "alternate feed at 30 minutes")
on_draw(C, g)
assert(screen():find("A fresh headline", 1, true), "ticker recovers")
fail.coindesk = false
epoch = epoch + 900
on_tick(C, 900000)
eq(hits.coindesk, 1, "return to primary after recovery")
local selected, attempts = false, 0
C.lockscreen = {
  is_default = function() return selected end,
  set_default = function() attempts = attempts + 1; selected = attempts > 1 end,
  clear_default = function() selected = false end,
}
local shackle_end
g.polyline = function(_, points)
  if points[2] == 767 then shackle_end = points[#points] end
end
local function tap_lock()
  shackle_end = nil
  on_input(C, {type="pointer", phase="up", x=250, y=766})
  on_draw(C, g)
end
tap_lock()
assert(not selected and shackle_end == 762, "cancel keeps original selection")
tap_lock()
assert(selected and shackle_end == 767, "lock enabled")
tap_lock()
assert(not selected and shackle_end == 762, "lock cleared")
C.lockscreen = nil
tap_lock()
assert(screen():find("Check firmware", 1, true), "unsupported host")
C.device = {battery = function() return {percent = 87, charging = true} end}
on_draw(C, g)
assert(screen():find("87%", 1, true) and not screen():find("USD / USDT", 1, true))
assert(not screen():find("LOCK ", 1, true), "no lock labels")
on_input(C, {type="key", phase="down", key="up"})
on_input(C, {type="key", phase="down", key="up"})
on_input(C, {type="key", phase="down", key="up"})
on_input(C, {type="key", phase="down", key="ok"})
eq(tick_ms, 300000, "side keys reach AUTO after refresh and lock")
-- Only the runtime schedule changes. A low battery must never overwrite AUTO.
local b = {percent = 19, charging = false}
C.device.battery = function() return b end
reset_hits()
on_tick(C, 300000)
eq(tick_ms, 1800000, "19% lowers refresh frequency")
assert(not next(hits), "no request on transition to a longer interval")
on_draw(C, g)
assert(screen():find("Low battery - Auto 30 min", 1, true))
eq(saved_prefs.refresh_sec, 300, "original setting preserved")
b.percent = 9
on_tick(C, 1800000)
eq(tick_ms, 0, "critical battery pauses the tick")
on_tick(C, 1800000)
assert(not next(hits), "even a pending tick cannot fetch")
on_draw(C, g)
assert(screen():find("Auto paused", 1, true))
epoch = epoch + 61
on_input(C, {type="pointer", phase="up", x=400, y=760})
eq(hits.binance, 1, "REFRESH works under 10%")
on_leave()
reset_hits()
on_load(C)
assert(not next(hits), "no automatic requests on low-battery startup")
b.charging = true
local minute = timers[#timers]
minute.done = true
minute.fn()
eq(tick_ms, 300000, "charging restores saved tick without user input")
on_draw(C, g)
before = invalidations
on_input(C, {type="pointer", phase="up", x=200, y=380})
eq(invalidations, before, "blank tap leaves dashboard alone")
on_leave()
for _, timer in ipairs(timers) do assert(timer.done, "timer left running") end
print("test_app: ok")
