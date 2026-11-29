-- indicators.lua
-- Market-wide indicators: global market stats (CoinGecko `/global`) and the
-- Fear & Greed index (Alternative.me), plus a compact large-number formatter.
--
-- Pure module: no device APIs, so it can be unit-tested with a plain Lua interpreter.

local M = {}

-- Parse CoinGecko `/global` into
--   { market_cap, volume, btc_dominance }  (USD values; dominance in %)
-- Returns nil when the payload has no `data` object.
function M.parse_global(data)
  local d = type(data) == "table" and data.data
  if type(d) ~= "table" then return nil end
  return {
    market_cap = d.total_market_cap and tonumber(d.total_market_cap.usd),
    volume = d.total_volume and tonumber(d.total_volume.usd),
    btc_dominance = d.market_cap_percentage and tonumber(d.market_cap_percentage.btc),
  }
end

-- Alternative.me's classification for a 0-100 index value; "Unknown" without one.
function M.fng_label(value)
  local v = tonumber(value)
  if not v then return "Unknown" end
  if v <= 24 then return "Extreme Fear" end
  if v <= 46 then return "Fear" end
  if v <= 54 then return "Neutral" end
  if v <= 75 then return "Greed" end
  return "Extreme Greed"
end

-- Parse Alternative.me `/fng/?limit=1` into { value (0-100), label }.
-- The label is derived locally when the API omits it.
-- Returns nil when the payload has no reading.
function M.parse_fng(data)
  local list = type(data) == "table" and data.data
  local row = type(list) == "table" and list[1]
  if type(row) ~= "table" then return nil end
  local value = tonumber(row.value)
  if not value then return nil end
  return {
    value = value,
    label = row.value_classification and tostring(row.value_classification) or M.fng_label(value),
  }
end

-- Where `price` sits between the 24h `low` and `high`, from 0 (at the low) to 1
-- (at the high), clamped. nil when the range is missing or degenerate.
function M.range_position(low, high, price)
  low, high, price = tonumber(low), tonumber(high), tonumber(price)
  if not (low and high and price) or high <= low then return nil end
  return math.max(0, math.min(1, (price - low) / (high - low)))
end

-- Abbreviate a USD amount: "$2.45T", "$98.5B", "$12.3M", else "$1234".
-- "--" when unavailable.
function M.fmt_big(v)
  local n = tonumber(v)
  if not n then return "--" end
  if n >= 1e12 then return string.format("$%.2fT", n / 1e12) end
  if n >= 1e9 then return string.format("$%.1fB", n / 1e9) end
  if n >= 1e6 then return string.format("$%.1fM", n / 1e6) end
  return string.format("$%.0f", n)
end

-- Dominance as "54.3%"; "--" when unavailable.
function M.fmt_dominance(v)
  local n = tonumber(v)
  if not n then return "--" end
  return string.format("%.1f%%", n)
end

return M
