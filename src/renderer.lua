-- renderer.lua
-- Drawing for the 480x800 e-ink screen. Reads the app state, never mutates it.
-- Black on white, hairline rules and frames only: solid areas ghost on e-ink and
-- the host has no grey. Coordinates are absolute pixels, top-left origin.
--
--   y=6    header: logo, clock and battery
--   y=62   global strip: market cap | 24 h volume | BTC dominance (CoinGecko), with dividers,
--          and below them one rolling headline (tap it to open the news reader)
--   y=140  MARKET WATCH: column heads, then symbol, price, 24 h change, 24 h trend line
--          (dashed = current price)
--   y=346  FEAR & GREED gauge (left) and BTC 24H RANGE (right)
--   y=510  BTC PRICE CHART: candles with volume bars along the bottom, tabs 1H / 1D / 1Y
--   y=724  footer: price freshness, refresh interval, lock and refresh buttons
--
-- Every block names its data source. A block whose source is stale or failing gets
-- a flag ("cached" / "unavailable" / "loading") next to that name, so the rest of
-- the page keeps showing the last good data.
--
-- The host runs at most ~1024 draw commands per redraw (the rest is silently
-- dropped): one polyline per curve, and no dashed grids. A full page is ~350.
--
-- `view` (computed by main.lua):
--   flags         source -> nil (fresh) or a flag string; keys: market, trend, chart
--                 (Binance), xmr, global (CoinGecko), fng (Alternative.me)
--   refresh_label text of the interval button
--   chart_tf      selected chart timeframe, one of market.TIMEFRAMES
--   ticker        what the line under the market strip shows: {title, page} (a headline and
--                 which of its one-line pages), or nil
--   reader        the news reader page when open: {items, scroll, layout}; items are today's
--                 headlines, layout is reader_layout() of them
--   lock_note     lock screen only: a line that takes the place of the buttons
--   error         message for the bottom line, or nil
--   clock         "HH:MM" or nil

local Market = require("market")
local Indicators = require("indicators")
local News = require("news")

local M = {}

M.WIDTH = 480
M.HEIGHT = 800

local LEFT, RIGHT = 18, 462

-- Touch targets. Footer: everything below BUTTON_MIN_Y is a button row, the right
-- part refreshes and the left part cycles the auto-refresh interval. Chart tabs sit
-- on the chart title row.
local BUTTON_MIN_Y = 745
local LOCK_X, RIGHT_BUTTON_X = 208, 282
local TAB_Y, TAB_H, TAB_W, TAB_GAP = 514, 28, 44, 4

-- Tabs right-aligned on the title row, one per chart timeframe.
local TABS = {}
do
  local x = RIGHT
  for i = #Market.TIMEFRAMES, 1, -1 do
    x = x - TAB_W
    TABS[i] = {id = "tf:" .. Market.TIMEFRAMES[i], label = string.upper(Market.TIMEFRAMES[i]), x = x, w = TAB_W}
    x = x - TAB_GAP
  end
end

-- What a pointer release at (x, y) hits: "ticker", "refresh", "interval", "chart_asset",
-- "asset:<row>", "tf:<timeframe>" or nil.
function M.hit_test(x, y)
  if y >= 112 and y < 140 then return "ticker" end   -- the headline line under the market strip
  if x >= 0 and x < 110 and y >= 510 and y <= 546 then return "chart_asset" end
  if x >= 0 and x < 82 and y >= 198 and y < 342 then
    return "asset:" .. (math.floor((y - 198) / 36) + 1)
  end
  if y >= BUTTON_MIN_Y then
    if x >= RIGHT_BUTTON_X - 4 then return "refresh" end
    if x >= LOCK_X - 4 then return "lock" end
    return "interval"
  end
  if y >= TAB_Y - 4 and y <= TAB_Y + TAB_H + 4 and x >= TABS[1].x - TAB_GAP then
    for _, tab in ipairs(TABS) do
      if x < tab.x + tab.w + TAB_GAP / 2 then return tab.id end
    end
    return TABS[#TABS].id
  end
  return nil
end

-- `ui` = {g = graphics, fonts = C.fonts or nil}; falls back to the default font.
local function font(ui, size)
  return ui.fonts and ui.fonts[size or "small"]
end

local function text(ui, x, y, s, size)
  local opts = {}
  local f = font(ui, size)
  if f then opts.font = f end
  ui.g:text(x, y, tostring(s or "-"), opts)
end

-- Pixel width of `s`; an estimate when the host font cannot measure.
local function text_width(ui, s, size)
  local f = font(ui, size)
  if f and f.measure then
    local ok, w = pcall(function() return f:measure(s) end)
    if ok and tonumber(w) then return tonumber(w) end
  end
  return #s * ((size == "small" or not size) and 8 or 13)
end

-- Text whose right edge is at `x_right`.
local function text_right(ui, x_right, y, s, size)
  text(ui, x_right - text_width(ui, s, size), y, s, size)
end

-- Text centred on `cx`.
local function text_center(ui, cx, y, s, size)
  text(ui, math.floor(cx - text_width(ui, s, size) / 2), y, s, size)
end

-- Draw the selector mark as lines so it does not depend on font glyph coverage.
local function select_mark(ui, x, y)
  ui.g:line(x, y, x + 6, y)
  ui.g:line(x + 1, y + 1, x + 5, y + 1)
  ui.g:line(x + 2, y + 2, x + 4, y + 2)
  ui.g:line(x + 3, y + 3, x + 3, y + 3)
end

local function selectable_center(ui, cx, y, label, size)
  local w = text_width(ui, label, size)
  local x = math.floor(cx - (w + 10) / 2)
  text(ui, x, y, label, size)
  select_mark(ui, x + w + 3, y + 8)
end

local function rule(ui, y)
  ui.g:line(LEFT, y, RIGHT, y)
end

-- "CoinGecko" or "CoinGecko (cached)".
local function source_label(name, flag)
  if flag then return name .. " (" .. flag .. ")" end
  return name
end

-- Solid triangle, 11 px wide and 8 tall, pointing up (dir > 0) or down.
local function arrow(ui, x, y, dir)
  for i = 0, 7 do
    local half = dir > 0 and i * 5 / 7 or (7 - i) * 5 / 7
    ui.g:line(math.floor(x + 5 - half + 0.5), y + i, math.floor(x + 5 + half + 0.5), y + i)
  end
end

-- Dashed horizontal line.
local function dashed(ui, x1, x2, y)
  local x = x1
  while x < x2 do
    ui.g:line(x, y, math.min(x + 4, x2), y)
    x = x + 8
  end
end

-- Half-circle gauge for the Fear & Greed value (0-100): the band up to the value is
-- solid black, the rest an empty outline; ticks mark where the classification changes.
local FNG_ZONE_EDGES = {0, 0.25, 0.47, 0.55, 0.76, 1}
local GAUGE_BAND = 8

-- Arc of radius r from fraction f0 to f1 of the half circle, as one polyline.
local function arc(ui, cx, cy, r, f0, f1)
  local pts = {}
  local steps = math.max(2, math.ceil((f1 - f0) * 40))
  for i = 0, steps do
    local x, y = Indicators.gauge_point(cx, cy, r, f0 + (f1 - f0) * i / steps)
    pts[#pts + 1], pts[#pts + 2] = x, y
  end
  ui.g:polyline(pts)
end

local function draw_gauge(ui, cx, cy, r, value)
  arc(ui, cx, cy, r, 0, 1)
  arc(ui, cx, cy, r - GAUGE_BAND, 0, 1)
  for _, edge in ipairs(FNG_ZONE_EDGES) do
    local ox, oy = Indicators.gauge_point(cx, cy, r, edge)
    local ix, iy = Indicators.gauge_point(cx, cy, r - GAUGE_BAND, edge)
    ui.g:line(ox, oy, ix, iy)
  end
  -- Fill with concentric arcs 1 px apart, one command each.
  local v = tonumber(value)
  if v and v > 0 then
    for k = 1, GAUGE_BAND - 1 do arc(ui, cx, cy, r - k, 0, math.min(v, 100) / 100) end
  end
end

-- Header -------------------------------------------------------------------------

local function draw_header(ui, view)
  -- Compact coin-and-candles mark, drawn at device resolution for legibility.
  local cx, cy = LEFT + 24, 30
  for _, radius in ipairs({22, 21, 20}) do
    local points = {}
    for i = 0, 32 do
      local angle = 2 * math.pi * i / 32
      points[#points + 1] = math.floor(cx + radius * math.cos(angle) + 0.5)
      points[#points + 1] = math.floor(cy + radius * math.sin(angle) + 0.5)
    end
    ui.g:polyline(points)
  end
  ui.g:line(cx - 10, cy + 8, cx - 10, cy - 3)
  ui.g:rect(cx - 12, cy, 5, 5)
  ui.g:line(cx, cy + 7, cx, cy - 7)
  ui.g:rect(cx - 2, cy - 4, 5, 8, {fill = true})
  ui.g:line(cx + 10, cy + 2, cx + 10, cy - 11)
  ui.g:rect(cx + 8, cy - 8, 5, 7)
  local title_x, title = LEFT + 54, "InkCrypto"
  local edge, b = RIGHT, view.battery
  if b then
    local label = b.percent .. "%"
    text_right(ui, RIGHT, 19, label, "medium")
    local x = RIGHT - text_width(ui, label, "medium") - 39
    ui.g:rect(x, 23, 28, 16)
    ui.g:rect(x + 28, 27, 3, 8, {fill = true})
    edge = x - 16
    if b.charging then
      -- Keep the bolt on white at every charge level. The label still shows the percentage.
      ui.g:polyline({
        x+15,25, x+18,25, x+17,26, x+14,26, x+13,27, x+16,27,
        x+15,28, x+12,28, x+11,29, x+14,29, x+19,30, x+10,30,
        x+9,31, x+18,31, x+17,32, x+13,32, x+13,33, x+16,33,
        x+15,34, x+12,34, x+12,35, x+14,35, x+13,36, x+11,36, x+11,37,
      })
    else
      local fill = math.floor(24 * b.percent / 100 + 0.5)
      if fill > 0 then ui.g:rect(x + 2, 25, fill, 12, {fill = true}) end
      if b.percent < 20 then
        text_right(ui, x - 4, 19, "!", "medium")
        edge = edge - 8
      end
    end
  end
  -- Leave a measured gap even when the firmware uses wider fonts.
  local available = edge - title_x - 12
  local size = "large"
  if view.clock then
    local width = text_width(ui, view.clock, "medium")
    local compact = text_width(ui, title, size) + width > available
    if compact then width = text_width(ui, view.clock, "small") end
    if text_width(ui, title, size) + width > available then size = "medium" end
    text_right(ui, edge, compact and 21 or 19, view.clock, compact and "small" or "medium")
  end
  text(ui, title_x, size == "large" and 16 or 19, title, size)
  rule(ui, 62)
end

-- `s` cut to fit `width` px with a trailing "..." only when it does not fit.
local function shorten(ui, s, width, size)
  if text_width(ui, s, size) <= width then return s end
  s = s:gsub("%.%.%.$", "")
  while #s > 1 and text_width(ui, s .. "...", size) > width do s = s:sub(1, -2) end
  return s .. "..."
end

-- `max_lines` lines of `s` wrapped to `width` px, the last one ending in "..." when cut.
local function wrap_lines(ui, s, width, max_lines, size)
  local lines, line = {}, ""
  for word in s:gmatch("%S+") do
    local trial = line == "" and word or (line .. " " .. word)
    if line ~= "" and text_width(ui, trial, size) > width then
      lines[#lines + 1], line = line, word
    else
      line = trial
    end
  end
  lines[#lines + 1] = line
  if #lines > max_lines then
    lines = {table.unpack(lines, 1, max_lines)}
    lines[max_lines] = shorten(ui, lines[max_lines] .. "...", width, size)
  end
  return lines
end

local TICKER_INDENT = 24   -- headline text starts right of the speaker mark
local TICKER_MAX_PAGES = 4

-- A headline split into one-line pages for the ticker under the market strip. main.lua uses
-- the page count to time the playback, draw_global shows one page at a time.
function M.ticker_pages(fonts, title)
  local ui = {fonts = fonts}
  local room = RIGHT - LEFT - TICKER_INDENT - 4
  local pages = wrap_lines(ui, title, room, TICKER_MAX_PAGES, "small")
  -- Even out the pages so the last one is not a stray word: narrow the line while the count holds.
  local count = #pages
  if count > 1 and count < TICKER_MAX_PAGES then
    local width = room
    while width > room / 2 do
      local try = wrap_lines(ui, title, width - 8, TICKER_MAX_PAGES, "small")
      if #try ~= count then break end
      pages, width = try, width - 8
    end
  end
  return pages
end

-- Small loudspeaker mark, 17 px wide and 14 tall, drawn as lines so it does not depend on font glyphs.
local function speaker_mark(ui, x, y)
  ui.g:rect(x, y + 4, 4, 6, {fill = true})
  ui.g:polyline({x + 4, y + 4, x + 9, y, x + 9, y + 13, x + 4, y + 9})
  ui.g:line(x + 12, y + 4, x + 12, y + 9)
  ui.g:line(x + 15, y + 2, x + 15, y + 11)
end

-- Global strip -------------------------------------------------------------------

local function draw_global(ui, state, view)
  local flags = view.flags
  local gs = state.global_stats
  local columns = {
    {LEFT, "MARKET CAP", Indicators.fmt_big(gs.market_cap)},
    {176, "24H VOLUME", Indicators.fmt_big(gs.volume)},
    {334, "BTC DOM.", Indicators.fmt_dominance(gs.btc_dominance)},
  }
  for _, c in ipairs(columns) do
    text(ui, c[1], 68, c[2], "small")
    text(ui, c[1], 90, c[3], "medium")
  end
  ui.g:line(164, 70, 164, 112)
  ui.g:line(322, 70, 322, 112)
  -- One page of the current headline. A source problem takes its place.
  local ticker = view.ticker
  if flags.global then
    text(ui, LEFT, 116, source_label("CoinGecko", flags.global), "small")
  elseif ticker then
    local pages = M.ticker_pages(ui.fonts, ticker.title)
    speaker_mark(ui, LEFT, 118)
    text(ui, LEFT + TICKER_INDENT, 116, pages[math.max(1, math.min(ticker.page, #pages))], "small")
  end
  rule(ui, 140)
end

-- MARKET WATCH -------------------------------------------------------------------

local WATCH_TOP, WATCH_ROW = 198, 36
-- Column centres: every column's head and content are centred on the same x.
local ASSET_CX, PRICE_CX, CHANGE_CX, TREND_CX = 46, 150, 262, 396
local SPARK_W = 124
local SPARK_X = TREND_CX - SPARK_W / 2

local function draw_watch_row(ui, state, asset, top)
  local q = state.market[asset.symbol] or {}
  local asset_font = #asset.name > 4 and "small" or "medium"
  selectable_center(ui, ASSET_CX, top + 4, asset.name, asset_font)
  local price = Market.fmt_price(q.price)
  local compact = text_width(ui, price, "medium") > 104
  if compact and text_width(ui, price, "small") > 104 then
    price = string.format("$%.2e", q.price)
  end
  text_center(ui, PRICE_CX, top + (compact and 7 or 4), price, compact and "small" or "medium")

  -- Arrow + percentage, centred as one unit.
  local pct_text = Market.fmt_pct(q.change)
  local pct = tonumber(q.change)
  local has_arrow = pct and pct ~= 0
  local unit_w = text_width(ui, pct_text, "small") + (has_arrow and 16 or 0)
  local x = math.floor(CHANGE_CX - unit_w / 2)
  if has_arrow then arrow(ui, x, top + 12, pct) end
  text(ui, x + (has_arrow and 16 or 0), top + 7, pct_text, "small")

  -- 24 h line; the dashed line marks the current price.
  local series = state.trend[asset.symbol] or q.spark
  local pts, y_now = Indicators.sparkline(series, q.price, SPARK_X, top + 6, SPARK_W, 22)
  dashed(ui, SPARK_X, SPARK_X + SPARK_W, y_now or top + 17)
  if pts then
    ui.g:polyline(pts)
    local thicker = {}
    for i, value in ipairs(pts) do thicker[i] = value + (i % 2 == 0 and 1 or 0) end
    ui.g:polyline(thicker)
  end
end

-- Which sources are not fresh, e.g. "Binance (cached) | XMR (loading)"; nil when all are fine.
-- (The plain source names "Binance | XMR: CoinGecko" used to be drawn here when fresh.)
local function watch_sources(flags)
  local binance = flags.market or flags.trend
  if not binance and not flags.xmr then return nil end
  if binance and binance == flags.xmr then return "Binance + XMR (" .. binance .. ")" end
  local parts = {}
  if binance then parts[#parts + 1] = "Binance (" .. binance .. ")" end
  if flags.xmr then parts[#parts + 1] = "XMR (" .. flags.xmr .. ")" end
  return table.concat(parts, " | ")
end

local function draw_watch(ui, state, flags, assets)
  text(ui, LEFT, 146, "MARKET WATCH", "medium")
  local sources = watch_sources(flags)
  if sources then
    local room = RIGHT - LEFT - text_width(ui, "MARKET WATCH", "medium") - 12
    if text_width(ui, sources, "small") > room then
      sources = sources:gsub("unavailable", "N/A"):gsub("[()]", "")
    end
    text_right(ui, RIGHT, 150, shorten(ui, sources, room, "small"), "small")
  end
  -- Column heads, centred over the columns drawn by draw_watch_row.
  text_center(ui, ASSET_CX, 172, "ASSET", "small")
  text_center(ui, PRICE_CX, 172, "LAST PRICE", "small")
  text_center(ui, CHANGE_CX, 172, "24H", "small")
  text_center(ui, TREND_CX, 172, "TREND", "small")
  rule(ui, 194)
  for i, asset in ipairs(assets) do
    local top = WATCH_TOP + (i - 1) * WATCH_ROW
    draw_watch_row(ui, state, asset, top)
    if i < #assets then rule(ui, top + WATCH_ROW - 4) end
  end
end

-- FEAR & GREED | BTC 24H RANGE ---------------------------------------------------

local MID_TOP = 346
local MID_SPLIT = 240
local RANGE_X = 254

local function draw_sentiment(ui, state, flags)
  local s = state.sentiment
  text(ui, LEFT, MID_TOP, "FEAR & GREED", "medium")
  local cx = math.floor((LEFT + MID_SPLIT - 14) / 2)
  draw_gauge(ui, cx, 432, 46, s.value)
  text_center(ui, cx, 436, (s.value and tostring(s.value) or "--") .. " / 100", "medium")
  text_center(ui, cx, 462, string.upper(s.label or "No reading"), "small")
  if flags.fng then
    local label = source_label("Alternative.me", flags.fng)
    if text_width(ui, label, "small") > MID_SPLIT - LEFT - 8 then label = "(" .. flags.fng .. ")" end
    text(ui, LEFT, 486, label, "small")
  end
end

local function draw_btc_range(ui, state, flags)
  local btc = state.market.BTCUSDT or {}
  text(ui, RANGE_X, MID_TOP, "BTC 24H RANGE", "medium")
  text(ui, RANGE_X, 382, "LOW", "small")
  text(ui, RANGE_X, 402, Market.fmt_price(btc.low), "medium")
  text_right(ui, RIGHT, 382, "HIGH", "small")
  text_right(ui, RIGHT, 402, Market.fmt_price(btc.high), "medium")
  -- Track with a solid fill up to the current price.
  local pos = Indicators.range_position(btc.low, btc.high, btc.price)
  ui.g:rect(RANGE_X, 440, RIGHT - RANGE_X, 16)
  if pos and pos > 0 then
    ui.g:rect(RANGE_X + 2, 442, math.max(2, math.floor((RIGHT - RANGE_X - 4) * pos)), 12, {fill = true})
  end
  if pos then
    local marker_x = RANGE_X + 2 + math.floor((RIGHT - RANGE_X - 4) * pos)
    ui.g:line(marker_x - 4, 462, marker_x + 4, 462)
    ui.g:line(marker_x - 4, 462, marker_x, 457)
    ui.g:line(marker_x + 4, 462, marker_x, 457)
  end
  text(ui, RANGE_X, 466, "CURRENT " .. Market.fmt_price(btc.price), "small")
  if flags.market then text(ui, RANGE_X, 486, source_label("Binance", flags.market), "small") end
end

-- BTC PRICE CHART ----------------------------------------------------------------

local PLOT_X0, PLOT_TOP, PLOT_BOTTOM = 76, 550, 714
local VOL_H = 36        -- height of the volume bars along the bottom of the plot
local PAD = 4

-- Candlesticks: hollow body when the close is above the open, solid when below.
-- Volume bars share the plot, in a band along the bottom that candles never enter.
local function draw_candles(ui, candles)
  local lo, hi, vmax = Indicators.chart_range(candles)
  local ticks = hi == lo and {hi} or {hi, (hi + lo) / 2, lo}
  local left = PLOT_X0
  for _, v in ipairs(ticks) do
    left = math.max(left, text_width(ui, Market.fmt_num(v), "small") + 16)
  end
  ui.g:rect(left, PLOT_TOP, RIGHT - left, PLOT_BOTTOM - PLOT_TOP)
  local price_bottom = PLOT_BOTTOM - VOL_H - 6
  local function py(v)
    if hi == lo then return math.floor((PLOT_TOP + price_bottom) / 2) end
    return math.floor(price_bottom - (v - lo) / (hi - lo) * (price_bottom - PLOT_TOP - PAD) + 0.5)
  end
  local step = (RIGHT - left) / #candles
  for i, c in ipairs(candles) do
    local cx = math.floor(left + (i - 0.5) * step)
    local o, h, l, cl, v = c[1], c[2], c[3], c[4], c[5]
    ui.g:line(cx, py(h), cx, py(l))
    local top, bottom = py(math.max(o, cl)), py(math.min(o, cl))
    local height = math.max(bottom - top, 1)
    if cl >= o then
      if height < 3 then ui.g:line(cx - 2, top, cx + 2, top) else ui.g:rect(cx - 2, top, 5, height) end
    else
      ui.g:rect(cx - 2, top, 5, math.max(height, 2), {fill = true})
    end
    if vmax > 0 and v > 0 then
      local vh = math.max(1, math.floor(v / vmax * (VOL_H - 2)))
      ui.g:rect(cx - 2, PLOT_BOTTOM - 2 - vh, 5, vh, cl < o and {fill = true} or nil)
    end
  end
  -- Price axis: highest high, middle, lowest low.
  for _, v in ipairs(ticks) do
    local y = py(v)
    ui.g:line(left - 4, y, left, y)
    text_right(ui, left - 8, math.max(PLOT_TOP, math.min(price_bottom - 14, y - 10)), Market.fmt_num(v), "small")
  end
end

-- `active` is the id of the selected tab ("tf:1h", ...).
local function draw_tabs(ui, active)
  for _, tab in ipairs(TABS) do
    ui.g:rect(tab.x, TAB_Y, tab.w, TAB_H)
    -- Fill is solid black on this host, so the active tab gets a second frame instead.
    if tab.id == active then ui.g:rect(tab.x + 3, TAB_Y + 3, tab.w - 6, TAB_H - 6) end
    text_center(ui, tab.x + tab.w / 2, TAB_Y + 4, tab.label, "small")
  end
end

local function draw_chart(ui, state, view)
  rule(ui, 510)
  text(ui, LEFT, TAB_Y, view.chart_asset.name, "medium")
  local title_width = text_width(ui, view.chart_asset.name, "medium")
  select_mark(ui, LEFT + title_width + 4, TAB_Y + 8)
  -- Only a problem is worth a word here.
  if view.flags.chart then text(ui, math.max(80, LEFT + title_width + 16), TAB_Y + 4, "(" .. view.flags.chart .. ")", "small") end
  draw_tabs(ui, "tf:" .. view.chart_tf)
  local candles = state.chart[view.chart_key]
  if candles and #candles >= 2 then
    draw_candles(ui, candles)
  else
    ui.g:rect(PLOT_X0, PLOT_TOP, RIGHT - PLOT_X0, PLOT_BOTTOM - PLOT_TOP)
    text_center(ui, (PLOT_X0 + RIGHT) / 2, (PLOT_TOP + PLOT_BOTTOM) / 2 - 10, "No chart data", "small")
  end
end

-- Footer -------------------------------------------------------------------------

-- A framed button with a 2 px shadow along its right and bottom edges.
local function draw_button(ui, x, y, w, h, label)
  ui.g:rect(x, y, w, h)
  ui.g:line(x + 2, y + h + 1, x + w + 1, y + h + 1)
  ui.g:line(x + w + 1, y + 2, x + w + 1, y + h + 1)
  if not label then return end
  -- Leave room for the inset focus frame and device font differences.
  local compact = text_width(ui, label, "medium") > w - 16
  text_center(ui, x + w / 2, y + (compact and 6 or 4), label, compact and "small" or "medium")
end

local BUTTON_Y, BUTTON_H = 752, 30
local LEFT_BUTTON_W, LOCK_W = LOCK_X - LEFT - 10, RIGHT_BUTTON_X - LOCK_X - 10

-- Draw the current selection without relying on emoji support in the device font.
local function draw_lock(ui, selected)
  draw_button(ui, LOCK_X, BUTTON_Y, LOCK_W, BUTTON_H)
  local x, y = LOCK_X + LOCK_W / 2, BUTTON_Y + 15
  local top = selected and y - 10 or y - 12
  for i = 0, 1 do
    ui.g:polyline({x-6+i,y, x-6+i,top+4, x-3,top+i, x+3,top+i,
      x+6-i,top+4, x+6-i,selected and y or y-5})
  end
  ui.g:rect(x-9,y-1,18,11)
  ui.g:rect(x-8,y,16,9)
  ui.g:rect(x-2,y+2,4,3,{fill=true})
  ui.g:rect(x-1,y+5,2,2,{fill=true})
end

local function draw_footer(ui, view)
  rule(ui, 724)
  text(ui, LEFT, 728, shorten(ui, view.error or view.freshness, RIGHT - LEFT, "small"), "small")
  if view.lock_note then
    text(ui, LEFT, BUTTON_Y + 4, view.lock_note, "medium")
    return
  end
  draw_button(ui, LEFT, BUTTON_Y, LEFT_BUTTON_W, BUTTON_H, view.refresh_label)
  draw_lock(ui, view.lock_selected)
  draw_button(ui, RIGHT_BUTTON_X, BUTTON_Y, RIGHT - RIGHT_BUTTON_X, BUTTON_H, "REFRESH")
end

-- A second, inset frame marks the target that the side-key OK action will use.
-- It is intentionally drawn last so it remains visible over ordinary rules.
local function focus_frame(ui, x, y, w, h)
  ui.g:rect(x, y, w, h)
  ui.g:rect(x + 2, y + 2, w - 4, h - 4)
end

local function draw_focus(ui, view)
  if view.selecting then
    local row = tonumber(view.picker_focus)
    if row then focus_frame(ui, LEFT + 2, 90 + (row - 1) * 58 + 2, RIGHT - LEFT - 4, 44) end
    return
  end
  local hit = view.focus
  if not hit then return end
  local row = hit:match("^asset:(%d+)$")
  for _, tab in ipairs(TABS) do
    if tab.id == hit then
      focus_frame(ui, tab.x - 2, TAB_Y - 2, tab.w + 4, TAB_H + 4)
      return
    end
  end
  if hit == "ticker" then
    focus_frame(ui, LEFT - 2, 113, RIGHT - LEFT + 4, 26)
  elseif row then
    focus_frame(ui, LEFT, WATCH_TOP + (tonumber(row) - 1) * WATCH_ROW, 64, 30)
  elseif hit == "chart_asset" then
    focus_frame(ui, LEFT - 2, TAB_Y - 2, 114, TAB_H + 4)
  elseif hit == "interval" then
    focus_frame(ui, LEFT - 2, BUTTON_Y - 2, LEFT_BUTTON_W + 4, BUTTON_H + 4)
  elseif hit == "lock" then
    focus_frame(ui, LOCK_X - 2, BUTTON_Y - 2, LOCK_W + 4, BUTTON_H + 4)
  elseif hit == "refresh" then
    focus_frame(ui, RIGHT_BUTTON_X - 2, BUTTON_Y - 2, RIGHT - RIGHT_BUTTON_X + 4, BUTTON_H + 4)
  end
end

-- News reader --------------------------------------------------------------------
-- Full-screen page with every headline of today, scrolled by main.lua: the body lies
-- between READER_TOP and READER_BOTTOM, a scroll bar runs along its right edge and
-- three buttons (UP, BACK, DOWN) sit below.

local READER_TOP, READER_BOTTOM = 58, 682
local READER_VIEW_H = READER_BOTTOM - READER_TOP
local READER_BODY_RIGHT = 440
local BAR_X, BAR_W = 452, 14
local READER_BUTTON_Y, READER_BUTTON_H = 690, 42
local LINE_H = {small = 18, medium = 24}
M.READER_VIEW_H = READER_VIEW_H

-- Every headline stacked top to bottom, in pixels from the top of the page:
-- {height, tops = {y of each headline}, lines = {{y, text, size}}, rules = {y}}.
-- A headline is: "MM-DD HH:MM  author - section", its title, its summary.
function M.reader_layout(fonts, items, utc_offset)
  local ui = {fonts = fonts}
  local width = READER_BODY_RIGHT - LEFT
  local lines, tops, rules, y = {}, {}, {}, 0
  local function add(line, size)
    lines[#lines + 1] = {y = y, text = line, size = size}
    y = y + LINE_H[size]
  end
  for i, item in ipairs(items) do
    tops[i] = y
    local meta = {}
    if item.epoch then meta[#meta + 1] = News.format_time(item.epoch, utc_offset) end
    local who = item.author or ""
    if item.section and item.section ~= "" then who = who ~= "" and (who .. " - " .. item.section) or item.section end
    if who ~= "" then meta[#meta + 1] = who end
    if #meta > 0 then add(table.concat(meta, "  "), "small") end
    for _, line in ipairs(wrap_lines(ui, item.title, width, 1000, "medium")) do add(line, "medium") end
    if item.summary and item.summary ~= "" then
      y = y + 4
      for _, line in ipairs(wrap_lines(ui, item.summary, width, 1000, "small")) do add(line, "small") end
    end
    y = y + 8
    rules[#rules + 1] = y
    y = y + 12
  end
  return {height = y, tops = tops, lines = lines, rules = rules}
end

-- Top and bottom y of the scroll bar's thumb for a page `height` px tall scrolled by `scroll`.
function M.reader_thumb(height, scroll)
  if height <= READER_VIEW_H then return READER_TOP, READER_BOTTOM end
  local size = math.max(28, math.floor(READER_VIEW_H * READER_VIEW_H / height))
  local top = READER_TOP + math.floor((READER_VIEW_H - size) * math.min(scroll, height - READER_VIEW_H) / (height - READER_VIEW_H))
  return top, top + size
end

-- What a tap at (x, y) hits in the reader: "up", "back", "down" (buttons), "page_up" or
-- "page_down" (the scroll bar above or below its thumb), or nil.
function M.reader_hit(x, y, height, scroll)
  if y >= READER_BUTTON_Y and y < READER_BUTTON_Y + READER_BUTTON_H then
    if x >= LEFT and x <= 153 then return "up" end
    if x >= 173 and x <= 308 then return "back" end
    if x >= 328 and x <= RIGHT then return "down" end
    return nil
  end
  if x >= BAR_X - 6 and y >= READER_TOP and y < READER_BOTTOM then
    local top, bottom = M.reader_thumb(height, scroll)
    if y < top then return "page_up" end
    if y >= bottom then return "page_down" end
  end
  return nil
end

local function draw_reader(ui, view)
  local reader = view.reader
  text(ui, LEFT, 16, "TODAY'S NEWS", "medium")
  text_right(ui, RIGHT, 22, #reader.items .. " items", "small")
  rule(ui, 50)
  if #reader.items == 0 then
    text_center(ui, 240, 340, "No news yet", "medium")
  end
  local layout = reader.layout
  for _, line in ipairs(layout.lines) do
    local y = line.y - reader.scroll
    if y >= 0 and y + LINE_H[line.size] <= READER_VIEW_H then text(ui, LEFT, READER_TOP + y, line.text, line.size) end
  end
  for _, ry in ipairs(layout.rules) do
    local y = ry - reader.scroll
    if y >= 0 and y < READER_VIEW_H then ui.g:line(LEFT, READER_TOP + y, READER_BODY_RIGHT, READER_TOP + y) end
  end
  ui.g:rect(BAR_X, READER_TOP, BAR_W, READER_VIEW_H)
  local top, bottom = M.reader_thumb(layout.height, reader.scroll)
  ui.g:rect(BAR_X + 2, top + 2, BAR_W - 4, bottom - top - 4, {fill = true})
  for _, button in ipairs({{LEFT, 135, "UP"}, {173, 135, "BACK"}, {328, 134, "DOWN"}}) do
    ui.g:rect(button[1], READER_BUTTON_Y, button[2], READER_BUTTON_H)
    text_center(ui, button[1] + button[2] / 2, READER_BUTTON_Y + 10, button[3], "medium")
  end
end

-- Draw the whole dashboard. May raise; the caller is expected to pcall it.
function M.draw(g, fonts, state, view)
  local ui = {g = g, fonts = fonts}
  g:clear(0)
  if view.reader then
    draw_reader(ui, view)
    return
  end
  if view.selecting then
    local title = view.selecting == "chart" and "SELECT CHART ASSET" or ("SELECT ASSET FOR ROW " .. view.selecting)
    text(ui, LEFT, 20, title, "medium")
    local pages = math.ceil(#Market.CHOICES / 10)
    text(ui, LEFT, 54, "Tap an asset     Page " .. view.asset_page .. "/" .. pages, "small")
    for i = 1, 10 do
      local asset = Market.CHOICES[(view.asset_page - 1) * 10 + i]
      if not asset then break end
      local y = 90 + (i - 1) * 58
      ui.g:rect(LEFT, y, RIGHT - LEFT, 48)
      text(ui, LEFT + 14, y + 12, asset.name, "medium")
      if view.selecting ~= "chart" then
        for row, selected in ipairs(view.assets) do
          if selected.symbol == asset.symbol then
            local label = row == view.selecting and "CURRENT" or ("ROW " .. row)
            text_right(ui, RIGHT - 14, y + 15, label, "small")
            break
          end
        end
      end
    end
    ui.g:rect(LEFT, 690, 135, 42)
    text_center(ui, 85, 700, "PREV", "medium")
    ui.g:rect(173, 690, 135, 42)
    text_center(ui, 240, 700, "CANCEL", "medium")
    ui.g:rect(328, 690, 134, 42)
    text_center(ui, 395, 700, "NEXT", "medium")
    draw_focus(ui, view)
    return
  end
  draw_header(ui, view)
  draw_global(ui, state, view)
  draw_watch(ui, state, view.flags, view.assets)
  rule(ui, 340)
  draw_sentiment(ui, state, view.flags)
  draw_btc_range(ui, state, view.flags)
  ui.g:line(MID_SPLIT, MID_TOP + 4, MID_SPLIT, 502)
  draw_chart(ui, state, view)
  draw_footer(ui, view)
  draw_focus(ui, view)
end

-- Minimal fallback screen shown when M.draw fails.
function M.draw_error(g, fonts, err)
  local ui = {g = g, fonts = fonts}
  g:clear(0)
  text(ui, 16, 20, "InkCrypto drawing error", "medium")
  text(ui, 16, 60, tostring(err), "small")
end

return M
