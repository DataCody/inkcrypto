-- Run from the project root:  lua tests/test_indicators.lua
package.path = "src/?.lua;" .. package.path
local I = require("indicators")

local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

-- fmt_big
eq(I.fmt_big(2.456e12), "$2.46T", "trillions")
eq(I.fmt_big(9.85e10), "$98.5B", "billions")
eq(I.fmt_big(1.23e7), "$12.3M", "millions")
eq(I.fmt_big(1234), "$1234", "below a million")
eq(I.fmt_big(nil), "--", "nil")

-- fmt_dominance
eq(I.fmt_dominance(54.321), "54.3%", "dominance")
eq(I.fmt_dominance(nil), "--", "nil dominance")

-- parse_global
local g = I.parse_global({data = {
  total_market_cap = {usd = 2.5e12},
  total_volume = {usd = 9e10},
  market_cap_percentage = {btc = 54.2},
}})
eq(g.market_cap, 2.5e12, "market cap")
eq(g.volume, 9e10, "volume")
eq(g.btc_dominance, 54.2, "dominance")
eq(I.parse_global({data = {}}).market_cap, nil, "missing fields stay nil")
eq(I.parse_global({status = {error_code = 429}}), nil, "error payload")
eq(I.parse_global(nil), nil, "nil payload")

-- parse_fng
local f = I.parse_fng({data = {{value = "72", value_classification = "Greed"}}})
eq(f.value, 72, "fng value")
eq(f.label, "Greed", "fng label")
eq(I.parse_fng({data = {{value = "50"}}}).label, "Neutral", "label derived from value")
eq(I.parse_fng({data = {{value = "n/a"}}}), nil, "unparsable value")
eq(I.parse_fng({data = {}}), nil, "no reading")
eq(I.parse_fng(nil), nil, "nil payload")

-- fng_label boundaries
eq(I.fng_label(24), "Extreme Fear", "24")
eq(I.fng_label(25), "Fear", "25")
eq(I.fng_label(47), "Neutral", "47")
eq(I.fng_label(76), "Extreme Greed", "76")
eq(I.fng_label(nil), "Unknown", "nil")

-- range_position
eq(I.range_position(100, 200, 150), 0.5, "middle")
eq(I.range_position(100, 200, 90), 0, "clamped low")
eq(I.range_position(100, 200, 300), 1, "clamped high")
eq(I.range_position(100, 100, 100), nil, "degenerate range")
eq(I.range_position(nil, 200, 150), nil, "missing low")

-- sparkline: min at the bottom of the box, max at the top, spread across the width
local pts, y_now = I.sparkline({10, 20, 15}, 15, 100, 50, 200, 30)
eq(table.concat(pts, ","), "100,80,200,50,300,65", "scaled points")
eq(y_now, 65, "current price level")
local _, y_hi = I.sparkline({10, 20}, 30, 0, 0, 10, 30)
eq(y_hi, 0, "current price above the series stretches the scale")
eq(I.sparkline({5, 5}, 5, 0, 0, 10, 10)[2], 5, "flat series mid-height")
eq(I.sparkline({1}, 1, 0, 0, 10, 10), nil, "too few values")
eq(select(2, I.sparkline({1, 2}, nil, 0, 0, 10, 10)), nil, "no current price")

-- gauge_point: left end, top, right end, clamped
local x, y = I.gauge_point(100, 100, 40, 0)
eq(x .. "," .. y, "60,100", "left end")
x, y = I.gauge_point(100, 100, 40, 0.5)
eq(x .. "," .. y, "100,60", "top")
x, y = I.gauge_point(100, 100, 40, 2)
eq(x .. "," .. y, "140,100", "clamped right end")

-- chart_range
local lo, hi, vmax = I.chart_range({{10, 12, 9, 11, 5}, {11, 15, 10, 14, 8}})
eq(lo, 9, "lowest low")
eq(hi, 15, "highest high")
eq(vmax, 8, "largest volume")
eq(I.chart_range({}), nil, "empty")

print("test_indicators: ok")
