-- End-to-end check of the bundled app against a fake device (run after `python3 bundle.py`):
--   lua tests/test_app.lua
-- Covers the host contract (on_tick), per-source failure isolation and manual refresh.
dofile("index.lua")

local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

local files, drawn, hits, fail, tick_ms = {}, {}, {}, {}, nil
local epoch = 100000
local BODIES = {
  binance = '{{symbol="BTCUSDT",lastPrice="100",priceChangePercent="1",highPrice="200",lowPrice="50",quoteVolume="3"}}',
  markets = '{{current_price=150,price_change_percentage_24h=2}}',
  global = '{data={total_market_cap={usd=2e12},total_volume={usd=1e11},market_cap_percentage={btc=50}}}',
  alternative = '{data={{value="60",value_classification="Greed"}}}',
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
      for key, body in pairs(BODIES) do
        if r.url:find(key) or (key == "global" and r.url:find("/global")) then
          hits[key] = (hits[key] or 0) + 1
          if fail[key] then cb(nil, {status = 500, body = "err"}) else cb(nil, {status = 200, body = body}) end
          return
        end
      end
    end,
  },
  set_tick = function(_, ms) tick_ms = ms end,
  invalidate = function() end,
}
local g = {clear = function() drawn = {} end, text = function(_, x, y, s) drawn[#drawn + 1] = s end, line = function() end}
local function screen() return table.concat(drawn, " | ") end
local function reset_hits() hits = {} end

-- load: default 1 min tick, everything fetched once
on_load(C)
eq(tick_ms, 60000, "default tick is 60 s")
eq(hits.binance, 1, "binance on load")
eq(hits.markets, 1, "xmr on load")
eq(hits.global, 1, "global on load")
eq(hits.alternative, 1, "fng on load")

-- tick: only prices are due
reset_hits(); epoch = epoch + 60
on_tick(C, 60000)
eq(hits.binance, 1, "binance on tick")
eq(hits.global, nil, "global not due")
on_draw(C, g)
assert(screen():find("Prices 09:05 | Global 09:05 | F&G 09:05", 1, true), "freshness line")
assert(not screen():find("cached", 1, true), "nothing flagged when all fresh")

-- binance failing: block flagged, price kept, others untouched
fail.binance = true
reset_hits(); epoch = epoch + 60
on_tick(C, 60000)
on_draw(C, g)
assert(screen():find("Binance (cached)", 1, true), "binance flagged cached")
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
eq(hits.markets, 1, "forced xmr")
eq(hits.global, 1, "forced global")
eq(hits.alternative, 1, "forced fng")
on_draw(C, g)
assert(not screen():find("cached", 1, true), "recovered after manual refresh")

-- interval button cycles 1 min -> 5 min -> manual -> 1 min and drives the host tick
on_input(C, {type = "pointer", phase = "up", x = 50, y = 760})
eq(tick_ms, 300000, "5 min")
on_input(C, {type = "pointer", phase = "up", x = 50, y = 760})
eq(tick_ms, 0, "manual stops the tick")
on_input(C, {type = "pointer", phase = "up", x = 50, y = 760})
eq(tick_ms, 60000, "back to 1 min")

print("test_app: ok")
