-- Check of the bundled lock screen against a fake device (run after `python3 bundle.py`):
--   lua tests/test_lockscreen.lua
dofile("lockscreen.lua")

local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

-- JSON stand-in: tables as Lua source, so the cache survives a write and a read like it would on the device.
local function serialize(v)
  if type(v) == "table" then
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = "[" .. serialize(k) .. "]=" .. serialize(x) end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return type(v) == "string" and string.format("%q", v) or tostring(v)
end

local epoch = 1796288700   -- 2026-12-03 09:05:00 UTC
local files, requests, interval, done, drawn = {}, {}, nil, false, {}
local BODIES = {
  {"binance", '{{symbol="BTCUSDT",lastPrice="100",priceChangePercent="1",highPrice="200",lowPrice="50",quoteVolume="3"}}'},
  {"global", '{data={total_market_cap={usd=2e12},total_volume={usd=1e11},market_cap_percentage={btc=50}}}'},
  {"alternative", '{data={{value="60",value_classification="Greed"}}}'},
  {"coindesk", "<rss><channel><title>CoinDesk</title><item><title>Fed and bitcoin: calm before the storm</title><pubDate>Thu, 03 Dec 2026 08:30:00 +0000</pubDate></item></channel></rss>"},
}
local C = {
  fonts = {},
  clock = {now = function()
    local day_s = epoch % 86400
    return {epoch_sec = epoch, year = 2026, month = 12, day = 3, hour = day_s // 3600, minute = day_s % 3600 // 60}
  end},
  json = {decode = function(_, s) return load("return " .. s)() end, encode = function(_, t) return serialize(t) end},
  storage = {read = function(_, n) return files[n] end, write = function(_, n, d) files[n] = d end},
  lock = {set_interval = function(_, n) interval = n end, done = function() done = true end},
  invalidate = function() end,
}
C.net = {
  keep_wifi = function() end,
  request = function(_, r, cb)
    for _, entry in ipairs(BODIES) do
      if r.url:find(entry[1], 1, true) then
        requests[#requests + 1] = entry[1]
        cb(nil, {status = 200, body = entry[2]})
        return
      end
    end
  end,
}
local g = {clear = function() drawn = {} end, text = function(_, x, y, s) drawn[#drawn + 1] = s end, line = function() end,
  rect = function() end, polyline = function() end}
local function screen() return table.concat(drawn, " | ") end
local function session(prefs)
  requests, interval, done = {}, nil, false
  files["prefs.json"] = serialize(prefs)
  on_load(C)
  on_draw(C, g)
end

-- What the app left in the cache: stale data for an asset and the chart, which a wake must not lose.
files["market.json"] = serialize({
  market = {ETHUSDT = {price = 1500, change = -2}},
  chart = {chart_BTCUSDT_1h = {{1, 2, 0.5, 1.5, 3}, {1.5, 2, 1, 1.8, 4}}},
  src = {trend = {last_ok = 5, stamp = "old"}},
  news = {},
})

-- Five-minute auto refresh: the next wake is in 300 s, four sources are refreshed into the cache.
session({refresh_sec = 300, lock_sec = 60})
eq(interval, 300, "wakes follow the auto-refresh choice")
table.sort(requests)
eq(table.concat(requests, ","), "alternative,binance,coindesk,global", "prices, global stats, Fear & Greed and headlines")
local cache = load("return " .. files["market.json"])()
eq(cache.market.BTCUSDT.price, 100, "price stored")
eq(cache.market.ETHUSDT.price, 1500, "an asset not fetched keeps its cached quote")
eq(#cache.chart.chart_BTCUSDT_1h, 2, "the cached chart is kept")
eq(cache.src.trend.stamp, "old", "other sources keep their freshness")
eq(cache.src.market.stamp, "2026-12-03 09:05", "refreshed source gets a stamp")
eq(cache.global_stats.market_cap, 2e12, "global stats stored")
eq(cache.sentiment.value, 60, "Fear & Greed stored")
eq(cache.news[1].title, "Fed and bitcoin: calm before the storm", "headline stored")
assert(screen():find("$100.00", 1, true), "fresh price drawn")
assert(not screen():find("AS OF", 1, true), "no lock-only clock prefix")
local found_clock = false
for _, label in ipairs(drawn) do
  if label == "09:05" then found_clock = true end
end
assert(found_clock, "standalone HH:MM header clock")
assert(screen():find("Fed and bitcoin", 1, true), "newest headline of today drawn")
assert(screen():find("LOCKED  AUTO 5 MIN", 1, true), "the note replaces the buttons")
assert(not screen():find("REFRESH", 1, true), "no buttons on the lock screen")
assert(done, "the session ends itself")

-- Manual mode: wake as rarely as the host allows and keep off the network.
session({refresh_sec = 0})
eq(interval, 3600, "manual: one wake an hour")
eq(#requests, 0, "manual: no requests")
assert(screen():find("manual refresh only", 1, true) and screen():find("$100.00", 1, true), "manual: the cache is still drawn")

-- Default, invalid value and independent hourly mode.
session({})
eq(interval, 60, "default interval")
session({refresh_sec = 10})
eq(interval, 60, "invalid choice falls back to default")
for _, sec in ipairs({60, 300, 900, 1800, 3600}) do
  session({refresh_sec = sec, lock_sec = 0})
  eq(interval, sec, "saved AUTO overrides old independent setting")
  eq(requests[1], "binance", "automatic lock refresh")
end
session({refresh_sec = 0, lock_sec = 3600})
eq(#requests, 0, "manual stays offline")

epoch = epoch + 900
session({})
eq(table.concat(requests, ","), "binance,global", "locked news waits longer")
epoch = epoch + 900
session({})
eq(table.concat(requests, ","), "binance,global,coindesk", "locked news at 30 minutes")
epoch = epoch + 1800
files["coindesk_429.txt"] = tostring(epoch-100)
session({})
eq(table.concat(requests, ","), "binance,global,alternative", "lock respects foreground pause")
assert(screen():find("Fed and bitcoin", 1, true), "cached headline during pause")

local b = {percent = 10, charging = false}
C.device = {battery = function() return b end}
session({refresh_sec=60})
eq(interval, 1800, "power saving on lock")
assert(screen():find("LOCKED  AUTO 30 MIN", 1, true))
b.percent = 9
session({refresh_sec=60})
eq(interval, 3600, "critical battery uses slowest wake")
eq(#requests, 0, "no requests at 9%")
assert(screen():find("Auto paused", 1, true))
b.charging = true
session({refresh_sec=60})
eq(interval, 60, "charging restores short interval")
eq(requests[1], "binance", "charging enables fetching")
local last_success = epoch
epoch = epoch + 720
C.net = {keep_wifi = function() end, request = function(_, _, cb) cb(nil, {status=500}) end}
session({refresh_sec=60})
assert(screen():find("Prices 12 min old", 1, true), "failed lock fetch retains age")

-- The host gives no network (battery low, Wi-Fi unavailable): draw what is cached.
C.net = nil
session({refresh_sec = 60})
eq(interval, 60, "still schedules the next wake")
eq(#requests, 0, "no network, no requests")
assert(screen():find("Offline | Prices 12 min old", 1, true))
assert(screen():find("$100.00", 1, true) and done, "cached data drawn and the session ends")

-- Leave coverage and return without ever loading the foreground app.
local auto = {refresh_sec = 1800}
session(auto)
eq(interval, 1800, "no network does not add wakes")
assert(screen():find("No net API", 1, true))
auto.refresh_sec = 300
b.charging, b.percent = false, 15
session(auto)
eq(interval, 1800, "offline wakes respect low battery")
b.percent = 80
local reply
C.net = {request = function(_, r, cb)
  requests[#requests + 1] = r.url
  if r.url:find("binance") then reply = cb; return 1 end
  return nil, "offline"
end}
epoch = epoch + 3600
session(auto)
local interrupted = reply
assert(interrupted and not done, "first request in flight when host sleeps")
epoch = epoch + 300
session(auto)
eq(#requests, 0, "interrupted attempt consumes this data-age hour")
assert(done)
epoch = last_success + 21 * 3600
reply = nil
session(auto)
assert(screen():find("21h 0m old", 1, true))
assert(requests[1]:find("binance"), "interrupted queue cannot precede current prices")
assert(reply and not done, "lock request starts without keep_wifi and waits for callback")
reply(nil, {ok=false, err="wifi disconnected", body=BODIES[1][2]})
on_draw(C, g)
eq(interval, 300, "failed request leaves AUTO unchanged")
assert(done and screen():find("$100.00", 1, true), "offline session ends with cache intact")
eq(#requests, 1, "no secondary requests while recovering")
assert(screen():find("Request failed", 1, true))
reply = nil
for i = 1, 11 do
  epoch = epoch + interval
  dofile("lockscreen.lua")
  session(auto)
  eq(#requests, 0, "no second attempt in the same data-age hour")
  assert(done and screen():find("Retry in ", 1, true))
end
epoch = epoch + interval
session(auto)
assert(reply and not done, "hourly wake attempts a new request")
reply(nil, {status=200, body=BODIES[1][2]:gsub('"100"', '"125"')})
on_draw(C, g)
eq(interval, 300, "recovery keeps AUTO 5 MIN")
eq(#requests, 1, "only prices on the recovery wake")
interrupted(nil, {status=200, body=BODIES[1][2]})
on_draw(C, g)
assert(done and screen():find("$125.00", 1, true), "fresh quote without unlocking")
eq(load("return " .. files["market.json"])().src.market.last_ok, epoch, "timestamp advanced")

assert(not screen():find("Cache error", 1, true))
epoch = epoch + interval
session(auto)
local write = C.storage.write
C.storage.write = function() error("full") end
reply(nil, {status=200, body=BODIES[1][2]})
C.storage.write = write
on_draw(C, g)
assert(#requests > 1, "secondary services resume after recovery")
assert(screen():find("Cache error", 1, true), "write failure is visible")
assert(screen():find("$125.00", 1, true))

-- A day away from Wi-Fi. Begin with a fresh cache and a normal AUTO wake.
files["lock-price-attempt.txt"] = nil
local count = 0
C.net.request = function(_, r)
  count = count + 1
  requests[#requests + 1] = r.url
  return nil, "offline"
end
local anchor = load("return " .. files["market.json"])().src.market.last_ok
eq(epoch - anchor, 300, "first failed AUTO request is five minutes after success")
for i = 1, 288 do
  dofile("lockscreen.lua")
  session(auto)
  eq(interval, 300, "clock continues at AUTO 5 MIN")
  eq(epoch - anchor, i * 300, "wake follows AUTO")
  eq(#requests, (i == 1 or i % 12 == 0) and 1 or 0, "probe at age 5, 60, 120... minutes")
  if i == 2 then assert(screen():find("Retry in 50m", 1, true), "count from last success") end
  if i == 287 then eq(count, 24, "24 requests before the 24-hour boundary") end
  if requests[1] then assert(requests[1]:find("binance")) end
  assert(done)
  epoch = epoch + interval
end
eq(count, 25, "first failure plus 24 hourly probes including age 24h")
epoch = anchor + 25 * 3600
session({refresh_sec=0})
eq(#requests, 0, "MANUAL blocks even an overdue probe")
b.percent = 9
session(auto)
eq(#requests, 0, "critical battery blocks overdue probe")
b.percent = 80
session(auto)
eq(#requests, 1, "resume when battery recovers")
local fresh = load("return " .. files["market.json"])()
epoch = epoch + 300
fresh.src.market.last_ok = epoch - 1
files["market.json"] = serialize(fresh)
session(auto)
eq(#requests, 1, "new foreground success resets the data-age schedule")
-- A late wake must not shift the following hour. Missed hours never accumulate.
local base = fresh.src.market.last_ok
epoch = base + 20 * 3600 + 55 * 60
session(auto)
eq(#requests, 1, "only one probe after missing multiple hours")
epoch = base + 21 * 3600 - 1
session(auto)
eq(#requests, 0, "one second before age 21h")
epoch = epoch + 1
session(auto)
eq(#requests, 1, "21h boundary even with an attempt five minutes ago")
session(auto)
eq(#requests, 0, "duplicate wake at 21h")
-- A first installation has no successful price timestamp to anchor age.
files["market.json"], files["lock-price-attempt.txt"] = nil, nil
session(auto)
eq(#requests, 1, "initial price request")
epoch = epoch + 3599
session(auto)
eq(#requests, 0, "no initial quote yet, avoid repeated requests")
epoch = epoch + 1
session(auto)
eq(#requests, 1, "first-quote fallback at one hour")
print("test_lockscreen: ok")
