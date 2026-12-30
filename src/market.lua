-- market.lua
-- Price data: the list of tracked assets, parsers for the Binance and CoinGecko
-- price payloads, and price / percentage formatters.
--
-- Pure module: no device APIs, so it can be unit-tested with a plain Lua interpreter.
-- Every quote is normalised to the same shape:
--   { price, change (24h %), change_abs (24h, USD), high, low, quote_volume }
-- CoinGecko quotes also carry `spark`: the last 24 hourly prices.

local M = {}

-- Assets shown on screen, in display order. `symbol` is the key used in the
-- market table; XMR is not on Binance's data API, so it comes from CoinGecko.
M.ASSETS = {
  {symbol = "BTCUSDT", name = "BTC", full = "Bitcoin"},
  {symbol = "ETHUSDT", name = "ETH", full = "Ethereum"},
  {symbol = "SOLUSDT", name = "SOL", full = "Solana"},
  {symbol = "XRPUSDT", name = "XRP", full = "XRP"},
}

M.CHOICES = {
  M.ASSETS[1], M.ASSETS[2], M.ASSETS[3], M.ASSETS[4],
  {symbol = "BNBUSDT", name = "BNB"}, {symbol = "DOGEUSDT", name = "DOGE"},
  {symbol = "ADAUSDT", name = "ADA"}, {symbol = "AVAXUSDT", name = "AVAX"},
  {symbol = "LINKUSDT", name = "LINK"}, {symbol = "XMRUSDT", name = "XMR"},
  {symbol = "TRXUSDT", name = "TRX"}, {symbol = "BCHUSDT", name = "BCH"},
  {symbol = "LTCUSDT", name = "LTC"}, {symbol = "SUIUSDT", name = "SUI"},
  {symbol = "DOTUSDT", name = "DOT"}, {symbol = "UNIUSDT", name = "UNI"},
  {symbol = "AAVEUSDT", name = "AAVE"}, {symbol = "ATOMUSDT", name = "ATOM"},
  {symbol = "NEARUSDT", name = "NEAR"}, {symbol = "ETCUSDT", name = "ETC"},
  {symbol = "FILUSDT", name = "FIL"}, {symbol = "APTUSDT", name = "APT"},
  {symbol = "SHIBUSDT", name = "SHIB"}, {symbol = "PEPEUSDT", name = "PEPE"},
  {symbol = "ZECUSDT", name = "ZEC"},
  {symbol = "ZAMAUSDT", name = "ZAMA"}, {symbol = "PAXGUSDT", name = "PAXG"},
  {symbol = "XAUTUSDT", name = "XAUT"}, {symbol = "HYPEUSDT", name = "HYPE"},
  {symbol = "ONDOUSDT", name = "ONDO"}, {symbol = "RENDERUSDT", name = "RENDER"},
  {symbol = "TAOUSDT", name = "TAO"}, {symbol = "ARBUSDT", name = "ARB"},
  {symbol = "OPUSDT", name = "OP"}, {symbol = "POLUSDT", name = "POL"},
  {symbol = "INJUSDT", name = "INJ"}, {symbol = "PENDLEUSDT", name = "PENDLE"},
  {symbol = "ENAUSDT", name = "ENA"}, {symbol = "JUPUSDT", name = "JUP"},
  {symbol = "SKYUSDT", name = "SKY"},
}

function M.asset(symbol)
  for _, asset in ipairs(M.CHOICES) do if asset.symbol == symbol then return asset end end
end

-- Symbols requested from Binance in a single 24h ticker call.
M.BINANCE_SYMBOLS = {"BTCUSDT", "ETHUSDT", "SOLUSDT"}

-- Candle sizes offered on the BTC chart, shortest first. The chart always shows the
-- last CHART_CANDLES candles of the chosen size.
M.TIMEFRAMES = {"1h", "1d", "1y"}
M.CHART_CANDLES = 48

-- Key under which the CoinGecko XMR quote is stored in the market table.
M.XMR_SYMBOL = "XMRUSDT"

-- Parse Binance `/api/v3/ticker/24hr` (array of tickers) into
-- { [symbol] = quote }. Malformed entries are skipped; bad input gives {}.
function M.parse_tickers(data)
  local out = {}
  if type(data) ~= "table" then return out end
  for _, item in ipairs(data) do
    if type(item) == "table" and item.symbol then
      out[item.symbol] = {
        price = tonumber(item.lastPrice),
        change = tonumber(item.priceChangePercent),
        change_abs = tonumber(item.priceChange),
        high = tonumber(item.highPrice),
        low = tonumber(item.lowPrice),
        quote_volume = tonumber(item.quoteVolume),
      }
    end
  end
  return out
end

-- Parse CoinGecko `/coins/markets` (array with one coin) into a quote.
-- Returns nil when the payload has no usable first row.
function M.parse_coingecko_market(data)
  local row = type(data) == "table" and data[1]
  if type(row) ~= "table" then return nil end
  -- sparkline_in_7d holds hourly prices for 7 days; keep the last 24 hours.
  local spark
  local raw = type(row.sparkline_in_7d) == "table" and row.sparkline_in_7d.price
  if type(raw) == "table" then
    spark = {}
    for i = math.max(1, #raw - 23), #raw do spark[#spark + 1] = tonumber(raw[i]) end
    if #spark < 2 then spark = nil end
  end
  return {
    price = tonumber(row.current_price),
    change = tonumber(row.price_change_percentage_24h),
    change_abs = tonumber(row.price_change_24h),
    spark = spark,
    high = tonumber(row.high_24h),
    low = tonumber(row.low_24h),
    quote_volume = tonumber(row.total_volume),
  }
end

-- Parse Binance `/api/v3/klines` (array of candles, close price at index 5, as a string)
-- into an array of closing prices, oldest first. nil when fewer than 2 usable candles.
function M.parse_klines(data)
  if type(data) ~= "table" then return nil end
  local closes = {}
  for _, k in ipairs(data) do
    local close = type(k) == "table" and tonumber(k[5])
    if close then closes[#closes + 1] = close end
  end
  if #closes < 2 then return nil end
  return closes
end

-- Parse Binance `/api/v3/klines` into candles {open, high, low, close, volume}
-- (arrays of numbers), oldest first. nil when fewer than 2 usable candles.
function M.parse_candles(data)
  if type(data) ~= "table" then return nil end
  local out = {}
  for _, k in ipairs(data) do
    if type(k) == "table" then
      local o, h, l, c = tonumber(k[2]), tonumber(k[3]), tonumber(k[4]), tonumber(k[5])
      if o and h and l and c then out[#out + 1] = {o, h, l, c, tonumber(k[6]) or 0} end
    end
  end
  if #out < 2 then return nil end
  return out
end

function M.parse_kraken_candles(data, limit)
  if type(data) ~= "table" or type(data.error) ~= "table" or #data.error > 0 or type(data.result) ~= "table" then return nil end
  local rows
  for key, value in pairs(data.result) do
    if key ~= "last" and type(value) == "table" then rows = value; break end
  end
  if not rows then return nil end
  local out = {}
  for i = math.max(1, #rows - limit + 1), #rows do
    local k = rows[i]
    if type(k) == "table" then
      local o, h, l, c, v = tonumber(k[2]), tonumber(k[3]), tonumber(k[4]), tonumber(k[5]), tonumber(k[7])
      if o and h and l and c and v then out[#out + 1] = {o, h, l, c, v} end
    end
  end
  if #out < 2 then return nil end
  return out
end

-- Combine daily candles into groups of up to seven, keeping the newest group aligned.
function M.aggregate_weekly(candles)
  local out = {}
  local first = (#candles - 1) % 7 + 1
  local start = 1
  while start <= #candles do
    local finish = start == 1 and first or math.min(start + 6, #candles)
    local candle = {candles[start][1], candles[start][2], candles[start][3], candles[finish][4], 0}
    for i = start, finish do
      candle[2] = math.max(candle[2], candles[i][2])
      candle[3] = math.min(candle[3], candles[i][3])
      candle[5] = candle[5] + candles[i][5]
    end
    out[#out + 1] = candle
    start = finish + 1
  end
  return out
end

-- Insert thousands separators into a plain digit string: "59274" -> "59,274".
local function group(digits)
  local out = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

-- "$59,274" (>= 1000), "$12.34" (>= 1), "$0.1234" (< 1); "--" when unavailable.
function M.fmt_price(v)
  local n = tonumber(v)
  if not n then return "--" end
  if n >= 1000 then return "$" .. group(string.format("%.0f", n)) end
  if n >= 1 then return string.format("$%.2f", n) end
  if n > 0 and n < 0.0001 then
    if n < 1e-8 then return string.format("$%.2e", n) end
    return (string.format("$%.8f", n):gsub("0+$", ""))
  end
  return string.format("$%.4f", n)
end

-- Same as fmt_price without the "$", for tables where the currency is in the header.
function M.fmt_num(v)
  local s = M.fmt_price(v)
  return (s:gsub("^%$", ""))
end

-- Signed absolute change: "-660.01", "+1.56", "+0.0123" (4 decimals under 1); "--" when unavailable.
function M.fmt_change(v)
  local n = tonumber(v)
  if not n then return "--" end
  return string.format(math.abs(n) < 1 and "%+.4f" or "%+.2f", n)
end

-- Signed percentage such as "+1.25%"; "--" when unavailable.
function M.fmt_pct(v)
  local n = tonumber(v)
  if not n then return "--" end
  return string.format("%+.2f%%", n)
end

return M
