-- Run from the project root:  lua tests/test_market.lua
package.path = "src/?.lua;" .. package.path
local M = require("market")

local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

-- fmt_price
eq(M.fmt_price(0.0000067), "$0.0000067", "tiny price stays nonzero")
eq(M.fmt_num(0.00000001), "0.00000001", "eight decimal chart label")
eq(M.fmt_price(1e-10), "$1.00e-10", "sub-satoshi precision")
eq(M.fmt_price(67890.4), "$67,890", "large price")
eq(M.fmt_price(1234), "$1,234", "thousands")
eq(M.fmt_num(59274), "59,274", "no currency sign")
eq(M.fmt_price(12.345), "$12.35", "mid price")
eq(M.fmt_price(0.12345), "$0.1235", "small price")
eq(M.fmt_price("abc"), "--", "non-numeric price")
eq(M.fmt_price(nil), "--", "nil price")

-- fmt_change
eq(M.fmt_change(-660.014), "-660.01", "negative change")
eq(M.fmt_change(1.5), "+1.50", "positive change")
eq(M.fmt_change(0.01234), "+0.0123", "sub-unit change")
eq(M.fmt_change(nil), "--", "nil change")

-- fmt_pct
eq(M.fmt_pct(1.256), "+1.26%", "positive pct")
eq(M.fmt_pct(-0.5), "-0.50%", "negative pct")
eq(M.fmt_pct(nil), "--", "nil pct")

-- parse_tickers: strings from Binance become numbers, bad entries are skipped
local t = M.parse_tickers({
  {symbol = "BTCUSDT", lastPrice = "100.5", priceChangePercent = "-2.1",
   highPrice = "110", lowPrice = "95", quoteVolume = "1e6", priceChange = "-3.5"},
  {lastPrice = "1"},
  "junk",
})
eq(t.BTCUSDT.price, 100.5, "ticker price")
eq(t.BTCUSDT.change, -2.1, "ticker change")
eq(t.BTCUSDT.high, 110, "ticker high")
eq(t.BTCUSDT.change_abs, -3.5, "ticker absolute change")
eq(t.BTCUSDT.low, 95, "ticker low")
eq(t.BTCUSDT.quote_volume, 1e6, "ticker volume")
eq(next(M.parse_tickers(nil)), nil, "nil payload gives empty table")

-- parse_coingecko_market
local q = M.parse_coingecko_market({{current_price = 150.2, price_change_percentage_24h = 1.5,
  high_24h = 155, low_24h = 148, total_volume = 5e7}})
eq(q.price, 150.2, "xmr price")
eq(q.change, 1.5, "xmr change")
eq(q.spark, nil, "no sparkline in payload")
local prices = {}
for i = 1, 168 do prices[i] = i end
local q2 = M.parse_coingecko_market({{current_price = 1, sparkline_in_7d = {price = prices}}})
eq(#q2.spark, 24, "last 24 hourly prices")
eq(q2.spark[1], 145, "starts 24 h ago")
eq(q2.spark[24], 168, "ends now")
eq(M.parse_coingecko_market({}), nil, "empty array")
eq(M.parse_coingecko_market({error = "rate limited"}), nil, "error object")
eq(M.parse_coingecko_market(nil), nil, "nil payload")

-- parse_klines: close is index 5 (a string); needs at least 2 usable candles
local c = M.parse_klines({{1, "o", "h", "l", "100.5"}, {2, "o", "h", "l", "101"}, "junk"})
local daily = {}
for i = 1, 8 do daily[i] = {i, i + 2, i - 1, i + 1, i} end
local weekly = M.aggregate_weekly(daily)
local kraken = M.parse_kraken_candles({error = {}, result = {XXMRZUSD = {{1, "1", "4", "1", "3", "2", "9", 1}, {2, "3", "5", "2", "4", "3", "7", 1}}, last = 2}}, 48)
eq(kraken[1][5], 9, "Kraken volume uses field seven")
eq(kraken[2][4], 4, "Kraken closing price")
eq(M.parse_kraken_candles({error = {"unknown pair"}, result = {}}, 48), nil, "Kraken error rejected")
eq(#weekly, 2, "weekly groups")
eq(weekly[1][1], 1, "partial first group")
eq(weekly[2][1], 2, "weekly open")
eq(weekly[2][2], 10, "weekly high")
eq(weekly[2][3], 1, "weekly low")
eq(weekly[2][4], 9, "weekly close")
eq(weekly[2][5], 35, "weekly volume")
eq(#c, 2, "two closes")
eq(c[1], 100.5, "oldest first")
eq(M.parse_klines({{1, "o", "h", "l", "100"}}), nil, "single candle")
eq(M.parse_klines({code = -1121}), nil, "error payload")

-- parse_candles: {open, high, low, close, volume}, bad rows skipped
local cs = M.parse_candles({{1, "10", "12", "9", "11", "5.5"}, {2, "11", "13", "10", "12"}, {3, "x"}})
eq(#cs, 2, "two candles")
eq(cs[1][2], 12, "high")
eq(cs[1][5], 5.5, "volume")
eq(cs[2][5], 0, "missing volume is 0")
eq(M.parse_candles({{1, "1", "1", "1", "1"}}), nil, "single candle")

print("test_market: ok")
