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

-- Line chart of `values` inside the box (x, y, w, h), scaled so that both the series
-- and `current` fit. Returns the flat point list {x1, y1, x2, y2, ...} and the y of
-- `current` (for a reference line). A flat series is drawn mid-height.
-- nil with fewer than 2 values.
function M.sparkline(values, current, x, y, w, h)
  if type(values) ~= "table" or #values < 2 then return nil end
  local lo, hi = math.huge, -math.huge
  for _, v in ipairs(values) do
    lo, hi = math.min(lo, v), math.max(hi, v)
  end
  current = tonumber(current)
  if current then lo, hi = math.min(lo, current), math.max(hi, current) end
  local span, n, pts = hi - lo, #values, {}
  local function scale(v)
    return math.floor((span > 0 and (y + h - (v - lo) / span * h) or (y + h / 2)) + 0.5)
  end
  for i, v in ipairs(values) do
    pts[#pts + 1] = math.floor(x + (i - 1) * w / (n - 1) + 0.5)
    pts[#pts + 1] = scale(v)
  end
  return pts, current and scale(current) or nil
end

-- Extremes of a candle list (see market.parse_candles): lowest low, highest high,
-- largest volume. nil for an empty list.
function M.chart_range(candles)
  if type(candles) ~= "table" or #candles == 0 then return nil end
  local lo, hi, vmax = math.huge, -math.huge, 0
  for _, c in ipairs(candles) do
    lo, hi, vmax = math.min(lo, c[3]), math.max(hi, c[2]), math.max(vmax, c[5])
  end
  return lo, hi, vmax
end

-- Point on a half-circle gauge centred at (cx, cy): frac 0 is the left end,
-- 0.5 the top, 1 the right end. Returns integer x, y.
function M.gauge_point(cx, cy, r, frac)
  local angle = math.pi * (1 - math.max(0, math.min(1, frac)))
  return math.floor(cx + r * math.cos(angle) + 0.5), math.floor(cy - r * math.sin(angle) + 0.5)
end

return M
