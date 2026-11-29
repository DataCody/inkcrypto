-- renderer.lua
-- Drawing for the 480x800 e-ink screen. Reads the app state, never mutates it.
-- Layout is black-on-white with hairline rules only (no filled panels), to keep
-- e-ink refreshes clean. Coordinates are absolute pixels, top-left origin.
--
--   y=14   header
--   y=72   market watch table: asset, price, 24h change, data source
--   y=370  market indicators (CoinGecko): market cap, volume, BTC dominance
--   y=540  Fear & Greed (Alternative.me)
--   y=644  BTC 24h range (Binance) with a position marker
--   y=724  footer: per-source update times, buttons, status line
--
-- Every block names its data source. A block whose source is stale or failing
-- gets a flag ("cached" / "unavailable" / "loading") next to that name, so the
-- rest of the page keeps showing the last good data.
--
-- `flags` (computed by main.lua) maps a source to nil (fresh) or a flag string:
--   market = Binance, xmr / global = CoinGecko, fng = Alternative.me

local Market = require("market")
local Indicators = require("indicators")

local M = {}

M.WIDTH = 480
M.HEIGHT = 800

local LEFT, RIGHT = 16, 464

-- Touch targets in the footer. Everything below BUTTON_MIN_Y is a button row:
-- the right part refreshes, the left part cycles the auto-refresh interval.
local BUTTON_MIN_Y = 745
local REFRESH_MIN_X = 300

-- What a pointer release at (x, y) hits: "refresh", "interval" or nil.
function M.hit_test(x, y)
  if y < BUTTON_MIN_Y then return nil end
  return x >= REFRESH_MIN_X and "refresh" or "interval"
end

-- `ui` = {g = graphics, fonts = C.fonts or nil}; falls back to the default font.
local function text(ui, x, y, s, size)
  local opts = {}
  local f = ui.fonts and ui.fonts[size or "small"]
  if f then opts.font = f end
  ui.g:text(x, y, tostring(s or "-"), opts)
end

local function rule(ui, y)
  ui.g:line(LEFT, y, RIGHT, y)
end

-- "CoinGecko" or "CoinGecko (cached)".
local function source_label(name, flag)
  if flag then return name .. " (" .. flag .. ")" end
  return name
end

local function draw_header(ui)
  text(ui, 18, 14, "INKCRYPTO", "large")
  text(ui, 360, 20, "USD / USDT", "small")
  rule(ui, 58)
end

local function draw_prices(ui, state, flags)
  text(ui, 18, 72, "MARKET WATCH", "medium")
  text(ui, 18, 106, "ASSET", "small")
  text(ui, 120, 106, "PRICE", "small")
  text(ui, 260, 106, "24H", "small")
  text(ui, 350, 106, "SOURCE", "small")
  rule(ui, 132)
  for i, asset in ipairs(Market.ASSETS) do
    local y = 145 + (i - 1) * 54
    local q = state.market[asset.symbol] or {}
    local is_xmr = asset.symbol == Market.XMR_SYMBOL
    local flag = is_xmr and flags.xmr or flags.market
    text(ui, 20, y, asset.name, "medium")
    text(ui, 120, y, Market.fmt_price(q.price), "medium")
    text(ui, 260, y, Market.fmt_pct(q.change), "small")
    -- With a flag the source name moves up so both lines fit between the rules.
    text(ui, 350, flag and y - 8 or y, is_xmr and "CoinGecko" or "Binance", "small")
    if flag then text(ui, 350, y + 12, flag, "small") end
    rule(ui, y + 34)
  end
end

local function draw_metrics(ui, state, flags)
  local gs, s = state.global_stats, state.sentiment
  rule(ui, 370)
  text(ui, 18, 384, "MARKET INDICATORS", "medium")
  text(ui, 250, 390, source_label("CoinGecko", flags.global), "small")
  text(ui, 18, 422, "TOTAL MARKET CAP", "small")
  text(ui, 250, 422, Indicators.fmt_big(gs.market_cap), "medium")
  text(ui, 18, 462, "24H MARKET VOLUME", "small")
  text(ui, 250, 462, Indicators.fmt_big(gs.volume), "medium")
  text(ui, 18, 502, "BTC DOMINANCE", "small")
  text(ui, 250, 502, Indicators.fmt_dominance(gs.btc_dominance), "medium")
  rule(ui, 540)
  text(ui, 18, 554, "FEAR & GREED", "medium")
  text(ui, 200, 560, source_label("Alternative.me", flags.fng), "small")
  text(ui, 18, 592, (s.value and tostring(s.value) or "--") .. " / 100", "large")
  text(ui, 200, 600, s.label or "No reading", "medium")
  rule(ui, 644)
end

-- BTC range: low / high figures plus a bar with a tick at the current price.
local function draw_btc_range(ui, state, flags)
  local btc = state.market.BTCUSDT or {}
  text(ui, 18, 656, "BTC 24H RANGE", "small")
  text(ui, 250, 656, source_label("Binance", flags.market), "small")
  text(ui, 18, 680, "L " .. Market.fmt_price(btc.low) .. "     H " .. Market.fmt_price(btc.high), "medium")
  local pos = Indicators.range_position(btc.low, btc.high, btc.price)
  if pos then
    local x = math.floor(LEFT + 2 + pos * (RIGHT - LEFT - 4))
    ui.g:line(LEFT, 714, RIGHT, 714)
    ui.g:line(x, 706, x, 722)
  end
end

local function draw_footer(ui, state, view)
  rule(ui, 724)
  local stamp = function(name) return state.src[name].stamp or "--:--" end
  text(ui, 18, 730,
    "Prices " .. stamp("market") .. " | Global " .. stamp("global") .. " | F&G " .. stamp("fng"),
    "small")
  text(ui, 18, 752, "[ " .. view.refresh_label .. " ]", "medium")
  text(ui, 320, 752, "[ REFRESH ]", "medium")
  if state.status and state.status ~= "" then text(ui, 18, 780, state.status, "small") end
end

-- Draw the whole dashboard. May raise; the caller is expected to pcall it.
--   view = {flags = {...}, refresh_label = "AUTO 1 MIN"}
function M.draw(g, fonts, state, view)
  local ui = {g = g, fonts = fonts}
  g:clear(0)
  draw_header(ui)
  draw_prices(ui, state, view.flags)
  draw_metrics(ui, state, view.flags)
  draw_btc_range(ui, state, view.flags)
  draw_footer(ui, state, view)
end

-- Minimal fallback screen shown when M.draw fails.
function M.draw_error(g, fonts, err)
  local ui = {g = g, fonts = fonts}
  g:clear(0)
  text(ui, 16, 20, "InkCrypto drawing error", "medium")
  text(ui, 16, 60, tostring(err), "small")
end

return M
