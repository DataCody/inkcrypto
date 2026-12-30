local Power = dofile("src/power.lua")
local Freshness = dofile("src/freshness.lua")
local Test = dofile("src/battery_test.lua")

assert(Power.read({}) == nil)
assert(Power.interval(60, nil) == 60)
for _, n in ipairs({0, 9, 10, 19, 20, 100}) do
  for _, sec in ipairs({0, 60, 300, 900, 1800, 3600}) do
    local b = {percent = n, charging = true}
    assert(Power.interval(sec, b) == sec)
    b.charging = false
    local expected = sec
    if n < 10 then expected = 0
    elseif n < 20 and sec > 0 and sec < 1800 then expected = 1800 end
    assert(Power.interval(sec, b) == expected)
  end
end

local quote = {last_ok = 1000, stamp = "2026-12-03 09:05"}
local status = {interval = 60, requested = 60}
assert(Freshness.line(quote, 1119, status) == "Refreshed at " .. quote.stamp)
assert(Freshness.line(quote, 1120, status) == "Prices 2 min old | 09:05")
status.offline = true
assert(Freshness.line(quote, 4900, status) == "Offline | Prices 1h 5m old | 09:05")
assert(Freshness.line({}, 4900, status) == "Offline | No prices yet")
assert(Freshness.line(quote, 900, status) == "Offline | Last 09:05")

local limited = {interval=1800, requested=60, failed=true}
assert(Freshness.line(quote, 1720, limited) == "Prices 12 min old | Auto 30 min")
limited.offline = true
assert(Freshness.line(quote, 1720, limited) == "Offline 12 min old | Auto 30 min")

-- Synthetic wake samples exercise the recorder, not device endurance.
local files = {}
local c = {
  storage = {read = function(_, k) return files[k] end, write = function(_, k, v) files[k] = v end},
  json = {encode = function(_, v) return v end, decode = function(_, v) return v end},
  net = {},
}
Test.sample(c, 1000, {percent=90}, 60, 60)
assert(next(files) == nil)
files["battery-test.txt"] = "on\n"
for _, sec in ipairs({60, 300, 900, 1800, 3600}) do
  local key = "battery-" .. sec .. ".json"
  Test.sample(c, 1000, {percent=99}, sec, sec)
  Test.interrupt(c)
  Test.sample(c, 1001, {percent=98}, sec, sec)
  Test.sample(c, 1002, {percent=98, charging=true}, sec, sec)
  for elapsed = 0, 86400, sec do
    assert(not files[key])
    Test.sample(c, 2000 + elapsed, {percent=95 - math.floor(elapsed / 7200)}, sec, sec)
  end
  local run = files[key]
  assert(run.elapsed_sec == 86400 and run.samples == 86400 / sec + 1)
  assert(run.drop_pp == 12 and run.max_gap_sec == sec and run.no_net == 0)
end
print("test_power: ok")
