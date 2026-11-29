-- market.lua
-- Price data: the list of tracked assets, parsers for the Binance and CoinGecko
-- price payloads, and price / percentage formatters.
--
-- Pure module: no device APIs, so it can be unit-tested with a plain Lua interpreter.
-- Every quote is normalised to the same shape:
--   { price, change (24h %), high, low, quote_volume }

local M = {}

-- Assets shown on screen, in display order. `symbol` is the key used in the
-- market table; XMR is not on Binance's data API, so it comes from CoinGecko.
M.ASSETS = {
  {symbol = "BTCUSDT", name = "BTC"},
  {symbol = "ETHUSDT", name = "ETH"},
  {symbol = "SOLUSDT", name = "SOL"},
  {symbol = "XMRUSDT", name = "XMR"},
}

-- Symbols requested from Binance in a single 24h ticker call.
M.BINANCE_SYMBOLS = {"BTCUSDT", "ETHUSDT", "SOLUSDT"}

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
  return {
    price = tonumber(row.current_price),
    change = tonumber(row.price_change_percentage_24h),
    high = tonumber(row.high_24h),
    low = tonumber(row.low_24h),
    quote_volume = tonumber(row.total_volume),
  }
end

-- "$67890" (>= 1000), "$12.34" (>= 1), "$0.1234" (< 1); "--" when unavailable.
function M.fmt_price(v)
  local n = tonumber(v)
  if not n then return "--" end
  if n >= 1000 then return string.format("$%.0f", n) end
  if n >= 1 then return string.format("$%.2f", n) end
  return string.format("$%.4f", n)
end

-- Signed percentage such as "+1.25%"; "--" when unavailable.
function M.fmt_pct(v)
  local n = tonumber(v)
  if not n then return "--" end
  return string.format("%+.2f%%", n)
end

return M
