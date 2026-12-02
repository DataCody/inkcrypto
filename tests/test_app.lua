-- End-to-end check of the bundled app against a fake device (run after `python3 bundle.py`):
--   lua tests/test_app.lua
-- Covers the host contract (on_tick), per-source failure isolation and manual refresh.
dofile("index.lua")

local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

local files, drawn, hits, fail, tick_ms, last_url = {}, {}, {}, {}, nil, nil
local epoch = 100000
-- Ordered: the klines URL also contains "binance", so it must be matched first.
local BODIES = {
  {"klines", '{{1,"1","2","1","100","5"},{2,"1","2","1","110","6"},{3,"1","2","1","105","4"}}'},
  {"binance", '{{symbol="BTCUSDT",lastPrice="100",priceChangePercent="1",highPrice="200",lowPrice="50",quoteVolume="3"}}'},
  {"markets", '{{current_price=150,price_change_percentage_24h=2}}'},
  {"global", '{data={total_market_cap={usd=2e12},total_volume={usd=1e11},market_cap_percentage={btc=50}}}'},
  {"alternative", '{data={{value="60",value_classification="Greed"}}}'},
}
local C = {
  fonts = {},
  clock = {now = function() return {epoch_sec = epoch, hour = 9, minute = 5} end},
  json = {
    decode = function(_, s) return load("return " .. s)() end,
    encode = function(_, t) return "{}" end,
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
eq(hits.klines, 4, "klines: BTC/ETH/SOL trends + the 1h chart")
eq(hits.markets, 1, "xmr on load")
eq(hits.global, 1, "global on load")
eq(hits.alternative, 1, "fng on load")

-- tick: only prices are due
reset_hits(); epoch = epoch + 60
on_tick(C, 60000)
eq(hits.binance, 1, "binance on tick")
eq(hits.global, nil, "global not due")
eq(hits.klines, nil, "trend not due")
on_draw(C, g)
assert(screen():find("Global 09:05", 1, true), "freshness line")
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
eq(hits.klines, 4, "forced trend and chart")
eq(hits.markets, 1, "forced xmr")
eq(hits.global, 1, "forced global")
eq(hits.alternative, 1, "forced fng")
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

-- chart tabs: 4H fetches 4h candles once, then switching back and forth is free while fresh
reset_hits()
on_input(C, {type = "pointer", phase = "up", x = 390, y = 525})
eq(hits.klines, 1, "4h candles fetched on first selection")
assert(last_url:find("interval=4h", 1, true), "4h interval requested")
on_input(C, {type = "pointer", phase = "up", x = 390, y = 525})
eq(hits.klines, 1, "4h is fresh, no refetch")
on_draw(C, g)
assert(not screen():find("candles", 1, true), "no chart caption")

print("test_app: ok")
