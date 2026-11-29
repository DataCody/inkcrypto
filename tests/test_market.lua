-- Run from the project root:  lua tests/test_market.lua
package.path = "src/?.lua;" .. package.path
local M = require("market")

local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

-- fmt_price
eq(M.fmt_price(67890.4), "$67890", "large price")
eq(M.fmt_price(12.345), "$12.35", "mid price")
eq(M.fmt_price(0.12345), "$0.1235", "small price")
eq(M.fmt_price("abc"), "--", "non-numeric price")
eq(M.fmt_price(nil), "--", "nil price")

-- fmt_pct
eq(M.fmt_pct(1.256), "+1.26%", "positive pct")
eq(M.fmt_pct(-0.5), "-0.50%", "negative pct")
eq(M.fmt_pct(nil), "--", "nil pct")

-- parse_tickers: strings from Binance become numbers, bad entries are skipped
local t = M.parse_tickers({
  {symbol = "BTCUSDT", lastPrice = "100.5", priceChangePercent = "-2.1",
   highPrice = "110", lowPrice = "95", quoteVolume = "1e6"},
  {lastPrice = "1"},
  "junk",
})
eq(t.BTCUSDT.price, 100.5, "ticker price")
eq(t.BTCUSDT.change, -2.1, "ticker change")
eq(t.BTCUSDT.high, 110, "ticker high")
eq(t.BTCUSDT.low, 95, "ticker low")
eq(t.BTCUSDT.quote_volume, 1e6, "ticker volume")
eq(next(M.parse_tickers(nil)), nil, "nil payload gives empty table")

-- parse_coingecko_market
local q = M.parse_coingecko_market({{current_price = 150.2, price_change_percentage_24h = 1.5,
  high_24h = 155, low_24h = 148, total_volume = 5e7}})
eq(q.price, 150.2, "xmr price")
eq(q.change, 1.5, "xmr change")
eq(M.parse_coingecko_market({}), nil, "empty array")
eq(M.parse_coingecko_market({error = "rate limited"}), nil, "error object")
eq(M.parse_coingecko_market(nil), nil, "nil payload")

print("test_market: ok")
