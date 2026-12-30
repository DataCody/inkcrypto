-- main.lua
-- InkCrypto 0.1.0: crypto market dashboard for Xteink X4 Pro (XTOS Licorice InkApps).
-- Manifest API 2.26 (firmware build 26111201+).
--
-- This file owns the app state, the refresh schedule and the host lifecycle hooks
-- (on_load / on_draw / on_input / on_tick / on_leave). Everything else lives in modules:
--   api        HTTP + remote endpoints, retry backoff, freshness flags
--   market     price parsing / formatting
--   indicators global stats + Fear & Greed parsing, local calculations
--   storage    cache, preferences, CoinGecko key
--   renderer   drawing and footer hit-testing
--
-- Data sources ("source" = key of SOURCES below):
--   market  Binance (market-data-only)  selected assets vs USDT 24h tickers
--   trend   Binance klines              watchlist 24 hourly closes (sparklines)
--   chart_* Binance klines              BTC candles + volume for the chart; one source per
--                                       timeframe (1h / 1d / 1y), only the selected one runs
--   xmr     CoinGecko /coins/markets    XMR price + 24 h sparkline (when XMR is watched)
--   global  CoinGecko /global           market cap, volume, BTC dominance
--   fng     Alternative.me              Fear & Greed
--   news    CoinDesk RSS                headlines: today's roll in one line under the market strip,
--                                       all of them (with summaries) are in the reader page
-- The host tick checks each source independently; failures use backoff.
--
-- Each source is independent: a failure marks only its own block "cached" /
-- "unavailable" and keeps the last good data. Failed sources retry with backoff.
-- A manual refresh (button or OK key) forces every source once, regardless of interval.
--
-- E-ink: the screen is redrawn only when data arrives or the user interacts.

local Api = require("api")
local Market = require("market")
local Indicators = require("indicators")
local News = require("news")
local Clock = require("clock")
local Refresh = require("refresh_options")
local Power = require("power")
local BatteryTest = require("battery_test")
local Freshness = require("freshness")
local Storage = require("storage")
local Renderer = require("renderer")

-- Ignore a forced refresh of a source that was fetched less than this long ago.
local MANUAL_MIN_GAP_SEC = 10
local PICKER_DOUBLE_PRESS_MS = 450
local PICKER_KEY_DEBOUNCE_MS = 250

-- Device context handed to on_load; nil until then.
local C

local function new_source()
  return {
    last_ok = 0,           -- epoch seconds of the last success (persisted)
    stamp = nil,           -- "YYYY-MM-DD HH:MM" of the last success (persisted)
    last_try = 0,          -- epoch seconds of the last attempt
    fails = 0,             -- consecutive failures
    next_try = 0,          -- epoch seconds before which a scheduled retry is skipped
    session_ok = false,    -- fetched successfully since the app started
    busy = false,          -- request in flight
    error = nil,           -- message of the last failure, cleared by the next success
  }
end

-- Everything drawn on screen.
local state = {
  market = {},          -- [symbol] = quote (see market.lua)
  global_stats = {},    -- {market_cap, volume, btc_dominance}
  sentiment = {},       -- {value, label}
  trend = {},           -- [symbol] = hourly closes, oldest first (Binance symbols)
  news = {},            -- {{title, epoch, summary, author, section}, ...} newest first (see news.lua)
  chart = {},           -- [timeframe] = BTC candles {open, high, low, close, volume}
  src = {market = new_source(), trend = new_source(), xmr = new_source(), global = new_source(), fng = new_source(), news = new_source()},
  status = nil,         -- last unexpected error (startup / tick / input), shown at the bottom
}

-- User choices, persisted by storage.lua: auto-refresh interval and chart timeframe.
local prefs = {refresh_sec = Refresh.default, chart_tf = Market.TIMEFRAMES[1], chart_asset = "BTCUSDT",
  assets = {"BTCUSDT", "ETHUSDT", "SOLUSDT", "XRPUSDT"}}
local selecting, asset_page, pending_assets = nil, 1, {}
-- The news reader page: nil, or {scroll = pixels from the top}. Like the asset picker it covers the dashboard.
local reading, reader_cache = nil, {}
-- Keyboard focus is transient: dashboard targets use their semantic hit id and
-- the picker uses its one-based row number.
local focus, picker_focus = nil, nil
local last_picker_press

local function selected_assets()
  local assets = {}
  for i, symbol in ipairs(prefs.assets) do assets[i] = Market.asset(symbol) end
  return assets
end

local function requested_symbols()
  local symbols, seen = {"BTCUSDT"}, {BTCUSDT = true}
  for _, symbol in ipairs(prefs.assets) do
    if symbol ~= Market.XMR_SYMBOL and not seen[symbol] then
      symbols[#symbols + 1], seen[symbol] = symbol, true
    end
  end
  return symbols
end

-- One bookkeeping entry per chart timeframe, so switching back to a fetched one is instant.
local function chart_key(symbol, tf) return "chart_" .. symbol .. "_" .. tf end
for _, asset in ipairs(Market.CHOICES) do
  for _, tf in ipairs(Market.TIMEFRAMES) do state.src[chart_key(asset.symbol, tf)] = new_source() end
end

-- Current epoch seconds from the device clock; 0 when unavailable.
local function now_sec()
  if not C then return 0 end
  local ok, t = pcall(function() return C.clock:now() end)
  if ok and type(t) == "table" then return tonumber(t.epoch_sec) or 0 end
  return 0
end

-- Wall-clock "HH:MM"; nil when the clock is unavailable.
local function clock_text()
  local ok, t = pcall(function() return C.clock:now() end)
  if not ok or type(t) ~= "table" then return nil end
  return Clock.hm(t)
end

-- "YYYY-MM-DD HH:MM" for the update stamps; just "HH:MM" if the clock has no date fields.
local function stamp_text()
  local ok, t = pcall(function() return C.clock:now() end)
  if not ok or type(t) ~= "table" then return nil end
  return Clock.stamp(t)
end

local function invalidate()
  if C then pcall(function() C:invalidate() end) end
end

-- Re-evaluate even when ticks are disabled, so charging can resume automatic updates.
local effective_sec, battery, last_clock
local schedule_ticker
local function release_if_idle()
  if not Api.busy() and (effective_sec == 0 or effective_sec > 300) then Api.release_wifi(C) end
end

local function sync_power()
  battery = Power.read(C)
  local sec = Power.interval(prefs.refresh_sec, battery)
  if sec == effective_sec then return false end
  local was_paused = effective_sec == 0
  effective_sec = sec
  if was_paused ~= (sec == 0) then schedule_ticker() end
  pcall(function() C:set_tick(sec * 1000) end)
  release_if_idle()
  return true
end

local function network_idle()
  release_if_idle()
  if not selecting and not reading then invalidate() end
end

-- Re-read wall time at each minute boundary so slow callbacks do not accumulate drift.
local minute_timer
local function stop_clock()
  if minute_timer then pcall(function() minute_timer:cancel() end) end
  minute_timer = nil
end

local function schedule_clock()
  stop_clock()
  pcall(function()
    local t = C.clock:now()
    local second = tonumber(t.second) or (tonumber(t.epoch_sec) or 0) % 60
    minute_timer = C:after((60 - second % 60) * 1000, function()
      minute_timer = nil
      local changed = sync_power()
      if not selecting and not reading and not Api.busy() and (changed or clock_text() ~= last_clock) then
        invalidate()
      end
      schedule_clock()
    end)
  end)
end

-- Local time zone offset in seconds, from the device clock; 0 when unavailable.
local function news_offset()
  local ok, t = pcall(function() return C.clock:now() end)
  return ok and Clock.utc_offset(t) or 0
end

-- Headlines dated today, newest first.
local function today_news()
  return News.today(state.news, now_sec(), news_offset())
end

-- Ticker line under the market strip: today's headlines roll one page at a time (see
-- News.plan_cycle). The plan is rebuilt whenever the headlines in the cycle change; the
-- timer keeps running while a modal page is open, it just draws nothing then.
local TICKER_CYCLE_SEC, TICKER_MAX_ITEMS = 60, 5
local ticker = {items = {}, plan = {k = 0, steps = {}}, idx = 1, timer = nil, sig = ""}
local function ticker_step()
  return ticker.plan.steps[ticker.idx]
end

-- The headline and its page now on the ticker line, or nil.
local function ticker_view()
  local step = ticker_step()
  local item = step and ticker.items[step.item]
  if not item then return nil end
  return {title = item.title, page = step.page}
end

local function stop_ticker()
  if ticker.timer then pcall(function() ticker.timer:cancel() end) end
  ticker.timer = nil
end

local function advance_ticker()
  ticker.timer = nil
  if Api.busy() then return schedule_ticker() end
  local before = ticker_step()
  ticker.idx = ticker.idx % math.max(#ticker.plan.steps, 1) + 1
  local after = ticker_step()
  if after and before and (after.item ~= before.item or after.page ~= before.page) and not (selecting or reading) then
    invalidate()
  end
  schedule_ticker()
end

-- Arm the timer for the current step. Nothing rolls in manual mode.
schedule_ticker = function()
  stop_ticker()
  local step = ticker_step()
  if not step or effective_sec == 0 then return end
  pcall(function() ticker.timer = C:after(math.floor(step.sec * 1000 + 0.5), advance_ticker) end)
end

-- Recompute today's headlines and the rolling plan. A change in the cycle restarts it, at the
-- headline that was showing when that is still part of it.
local function rebuild_ticker()
  local list = today_news()
  local page_secs, titles = {}, {}
  for i, item in ipairs(list) do
    page_secs[i] = {}
    for page, line in ipairs(Renderer.ticker_pages(C and C.fonts, item.title)) do page_secs[i][page] = News.page_seconds(line) end
  end
  local plan = News.plan_cycle(page_secs, TICKER_CYCLE_SEC, TICKER_MAX_ITEMS)
  for i = 1, plan.k do titles[i] = list[i].title end
  local sig = plan.k .. "|" .. table.concat(titles, "\n")
  if sig == ticker.sig then
    ticker.items = list
    return
  end
  local step = ticker_step()
  local current = step and ticker.items[step.item] and ticker.items[step.item].title
  ticker.items, ticker.plan, ticker.sig, ticker.idx = list, plan, sig, 1
  for i, planned in ipairs(plan.steps) do
    if planned.page == 1 and list[planned.item].title == current then ticker.idx = i; break end
  end
  schedule_ticker()
end

-- A chart is fetched again on selection only when this old.
local CHART_STALE_SEC = 300

-- What each source does. fetch(done) starts the request; apply(data) stores the
-- parsed result and returns true, or returns false and a reason.
local SOURCES = {
  market = {
    fetch = function(done) Api.fetch_tickers(C, requested_symbols(), done) end,
    apply = function(data)
      local quotes = Market.parse_tickers(data)
      if next(quotes) == nil then return false, "no tickers" end
      -- Merge rather than replace: the XMR quote comes from another source.
      for symbol, quote in pairs(quotes) do state.market[symbol] = quote end
      return true
    end,
    fail = "Price error: ",
  },
  trend = {
    fetch = function(done) Api.fetch_klines_many(C, requested_symbols(), "1h", 24, done) end,
    apply = function(data)
      local any = false
      for symbol, raw in pairs(data) do
        local closes = Market.parse_klines(raw)
        if closes then state.trend[symbol] = closes; any = true end
      end
      if not any then return false, "no candles" end
      return true
    end,
    fail = "Trend unavailable: ",
  },
  xmr = {
    fetch = function(done) Api.fetch_xmr(C, Storage.read_cg_key(C), done) end,
    apply = function(data)
      local quote = Market.parse_coingecko_market(data)
      if not quote then return false, "no data" end
      state.market[Market.XMR_SYMBOL] = quote
      return true
    end,
    fail = "XMR unavailable: ",
  },
  global = {
    fetch = function(done) Api.fetch_global(C, Storage.read_cg_key(C), done) end,
    apply = function(data)
      local parsed = Indicators.parse_global(data)
      if not parsed then return false, "no data" end
      state.global_stats = parsed
      return true
    end,
    fail = "Global stats unavailable: ",
  },
  fng = {
    fetch = function(done) Api.fetch_fng(C, done) end,
    apply = function(data)
      local parsed = Indicators.parse_fng(data)
      if not parsed then return false, "no data" end
      state.sentiment = parsed
      return true
    end,
    fail = "Sentiment unavailable: ",
  },
}

SOURCES.news = {
  fetch = function(done) Api.fetch_news(C, done, state.src.news.last_ok) end,
  apply = function(body)
    local items = News.parse_rss(body, News.COUNT)
    if not items then return false, "no headlines" end
    state.news = items
    return true
  end,
  fail = "News unavailable: ",
}

-- A separate source per asset and timeframe keeps requests and caches isolated.
for _, asset in ipairs(Market.CHOICES) do
 for _, tf in ipairs(Market.TIMEFRAMES) do
  local symbol = asset.symbol
  local key = chart_key(symbol, tf)
  SOURCES[key] = {
    fetch = function(done)
      local interval = tf == "1y" and "1d" or tf
      local count = tf == "1y" and 365 or Market.CHART_CANDLES
      if symbol == Market.XMR_SYMBOL then
        Api.fetch_xmr_candles(C, interval, count, done)
      else
        Api.fetch_klines(C, symbol, interval, count, done)
      end
    end,
    apply = function(data)
      local count = tf == "1y" and 365 or Market.CHART_CANDLES
      local candles = symbol == Market.XMR_SYMBOL and Market.parse_kraken_candles(data, count) or (symbol ~= Market.XMR_SYMBOL and Market.parse_candles(data))
      if not candles then return false, "no candles" end
      if tf == "1y" then candles = Market.aggregate_weekly(candles) end
      if #candles < 2 then return false, "not enough candles" end
      state.chart[key] = candles
      return true
    end,
    fail = "Chart unavailable: ",
  }
 end
end

-- Fetch one source now. Records success / failure on its bookkeeping and redraws.
local function fetch(name)
  local s, def = state.src[name], SOURCES[name]
  if s.busy then return end
  if name == "news" and now_sec() < s.next_try and s.paused then return end
  s.paused = false
  s.busy = true
  s.last_try = now_sec()
  def.fetch(function(data, err, retry_at)
    s.busy = false
    local applied, reason = false, err
    if data then applied, reason = def.apply(data) end
    if applied then
      s.fails = 0
      s.started_ok = s.last_try
      s.next_try = 0
      s.session_ok = true
      s.last_ok = now_sec()
      s.stamp = stamp_text() or s.stamp
      s.error = nil
      Storage.save_cache(C, state)
      if name == "news" then rebuild_ticker() end
    else
      s.fails = s.fails + 1
      s.next_try = now_sec() + Api.backoff_sec(s.fails)
      if name == "news" then
        -- A shared, persisted deadline controls 429 retries, not exponential backoff.
        if reason == "HTTP 429" and retry_at then
          s.paused, s.next_try = true, retry_at
        end
        s.error = nil
        if #state.news == 0 then
          s.error = reason == "HTTP 429" and "News paused (429)" or def.fail .. tostring(reason)
        end
      else
        s.error = def.fail .. tostring(reason)
      end
    end
    if pending_assets[name] then
      pending_assets[name] = nil
      fetch(name)
    end
  end)
end

-- Sources the scheduler runs, prices first so they are the first thing on screen.
-- Of the chart sources only the selected timeframe is active.
local function active_sources()
  local sources = {"market", "trend", chart_key(prefs.chart_asset, prefs.chart_tf)}
  for _, symbol in ipairs(prefs.assets) do
    if symbol == Market.XMR_SYMBOL then sources[#sources + 1] = "xmr"; break end
  end
  sources[#sources + 1], sources[#sources + 2], sources[#sources + 3] = "global", "fng", "news"
  return sources
end

-- Should the scheduler fetch this active source on a host tick?
local function is_due(name, now)
  local s = state.src[name]
  if s.busy then return false end
  if s.last_ok == 0 then return now >= s.next_try end   -- never succeeded: keep trying, with backoff
  if now == 0 then return name == "market" end          -- clock unavailable: only the tick-driven source can run
  if now < s.next_try then return false end
  -- Measure from dispatch so request latency does not cost an extra tick.
  return Api.due(name, s.started_ok or s.last_ok, now, false)
end

-- Host tick: fetch whatever is due.
local function enqueue_due()
  local now = now_sec()
  for _, name in ipairs(active_sources()) do
    if is_due(name, now) then fetch(name) end
  end
end

-- Manual refresh: fetch every source once, ignoring intervals and backoff.
local function enqueue_all()
  local now = now_sec()
  for _, name in ipairs(active_sources()) do
    local s = state.src[name]
    if not (now > 0 and now - s.last_try < MANUAL_MIN_GAP_SEC) then fetch(name) end
  end
end

local function refresh_due()
  Api.batch(C, enqueue_due)
end

local function refresh_all()
  Api.batch(C, enqueue_all)
end

local function cycle_refresh()
  prefs.refresh_sec = Refresh.next(prefs.refresh_sec)
  Storage.save_prefs(C, prefs)
  sync_power()
  if prefs.refresh_sec <= 0 then ticker.idx = 1 end
end

-- Footer tabs: show another chart timeframe, fetching it when it is missing or stale.
local function select_timeframe(tf)
  prefs.chart_tf = tf
  Storage.save_prefs(C, prefs)
  local name = chart_key(prefs.chart_asset, tf)
  local s, now = state.src[name], now_sec()
  if s.last_ok == 0 or s.fails > 0 or (now > 0 and now - s.last_ok >= CHART_STALE_SEC) then
    fetch(name)
  end
end

local function dashboard_targets()
  local targets = {"ticker"}
  for i = 1, #prefs.assets do targets[#targets + 1] = "asset:" .. i end
  targets[#targets + 1] = "chart_asset"
  for _, tf in ipairs(Market.TIMEFRAMES) do targets[#targets + 1] = "tf:" .. tf end
  targets[#targets + 1] = "interval"
  targets[#targets + 1] = "lock"
  targets[#targets + 1] = "refresh"
  return targets
end

local function move_dashboard_focus(direction)
  local targets = dashboard_targets()
  local index
  for i, target in ipairs(targets) do if target == focus then index = i; break end end
  if not index then
    focus = direction < 0 and targets[#targets] or targets[1]
  else
    focus = targets[math.max(1, math.min(#targets, index + direction))]
  end
end

local function picker_rows()
  return math.min(10, #Market.CHOICES - (asset_page - 1) * 10)
end

local function picker_pages()
  return math.ceil(#Market.CHOICES / 10)
end

local function move_picker_focus(c, direction)
  local ok, now = pcall(function() return c.clock:millis() end)
  if not ok or type(now) ~= "number" then now = nil end
  local last = last_picker_press
  local elapsed = now and last and last.direction == direction and now - last.time
  if elapsed and elapsed >= 0 and elapsed < PICKER_KEY_DEBOUNCE_MS and not last.released then
    return
  end

  local double_press = elapsed and elapsed >= 0 and elapsed <= PICKER_DOUBLE_PRESS_MS and not last.turned_page
  local next_row = picker_focus + direction
  local next_page = asset_page + direction
  local at_edge = next_row < 1 or next_row > picker_rows()
  local turn_page = (double_press or at_edge) and next_page >= 1 and next_page <= picker_pages()
  if turn_page then
    asset_page = next_page
    picker_focus = direction < 0 and picker_rows() or 1
  elseif not at_edge then
    picker_focus = next_row
  end
  last_picker_press = now and {direction = direction, time = now, turned_page = turn_page or double_press}
end

local function open_picker(target)
  selecting, asset_page, picker_focus = target, 1, 1
  last_picker_press = nil
  focus = nil
end

local function choose_picker_asset(row)
  local index = (asset_page - 1) * 10 + row
  local asset = Market.CHOICES[index]
  if not asset then return end
  local chart_choice = selecting == "chart"
  if chart_choice then
    prefs.chart_asset = asset.symbol
  else
    local previous = prefs.assets[selecting]
    for i = 1, 4 do
      if i ~= selecting and prefs.assets[i] == asset.symbol then prefs.assets[i] = previous; break end
    end
    prefs.assets[selecting] = asset.symbol
  end
  selecting, picker_focus = nil, nil
  Storage.save_prefs(C, prefs)
  if chart_choice then
    select_timeframe(prefs.chart_tf)
  else
    for _, name in ipairs({"market", "trend"}) do
      if state.src[name].busy then pending_assets[name] = true else fetch(name) end
    end
    if asset.symbol == Market.XMR_SYMBOL then fetch("xmr") end
  end
end

-- The reader's page layout for today's headlines, rebuilt only when they change.
local function reader_layout()
  local list = today_news()
  local titles = {}
  for i, item in ipairs(list) do titles[i] = item.title end
  local sig = table.concat(titles, "\n")
  if reader_cache.sig ~= sig then
    reader_cache = {sig = sig, items = list, layout = Renderer.reader_layout(C and C.fonts, list, news_offset())}
  end
  return reader_cache
end

local function reader_max_scroll()
  return math.max(0, reader_layout().layout.height - Renderer.READER_VIEW_H)
end

local function scroll_reader(delta)
  reading.scroll = math.max(0, math.min(reader_max_scroll(), reading.scroll + delta))
end

-- Open the reader at the headline the ticker is showing.
local function open_reader()
  local cache = reader_layout()
  local step = ticker_step()
  reading = {scroll = 0}
  focus = nil
  if step and cache.layout.tops[step.item] then scroll_reader(cache.layout.tops[step.item]) end
end

local READER_KEY_STEP = 72

-- Reader input: swipes and taps on the scroll bar and buttons, side keys. ev is a pointer
-- release or a key press.
local function reader_input(ev)
  local layout = reader_layout().layout
  local page = Renderer.READER_VIEW_H - 36
  local action
  if ev.type == "pointer" then
    if ev.gesture == "swipe_up" or ev.gesture == "swipe_down" then
      scroll_reader((tonumber(ev.down_y) or 0) - (tonumber(ev.y) or 0))
      return
    end
    action = Renderer.reader_hit(tonumber(ev.x) or 0, tonumber(ev.y) or 0, layout.height, reading.scroll)
  elseif ev.key == "up" then
    action = "line_up"
  elseif ev.key == "down" then
    action = "line_down"
  elseif ev.key == "ok" then
    action = "back"
  end
  if action == "back" then reading = nil
  elseif action == "up" or action == "page_up" then scroll_reader(-page)
  elseif action == "down" or action == "page_down" then scroll_reader(page)
  elseif action == "line_up" then scroll_reader(-READER_KEY_STEP)
  elseif action == "line_down" then scroll_reader(READER_KEY_STEP) end
end

-- Read the firmware's selection. A confirmation prompt can be cancelled.
local function lock_selected()
  local ok, selected = pcall(function() return C.lockscreen:is_default() end)
  return ok and selected == true
end

local function toggle_lock()
  local ok, result, err = pcall(function()
    if lock_selected() then return C.lockscreen:clear_default() end
    return C.lockscreen:set_default()
  end)
  if not ok or result == false or (result == nil and err) then
    state.status = "Lock screen unavailable. Check firmware."
  end
end

-- Run one semantic dashboard action. Pointer and keyboard activation share this
-- path so their observable behaviour remains identical.
local function activate_target(hit)
  if hit == "ticker" then
    if #state.news > 0 then open_reader() end
  elseif hit == "refresh" then
    refresh_all()
  elseif hit == "lock" then
    toggle_lock()
  elseif hit == "interval" then
    cycle_refresh()
  elseif hit then
    local tf = hit:match("^tf:(%w+)$")
    local row = hit:match("^asset:(%d+)$")
    if tf then select_timeframe(tf)
    elseif row then open_picker(tonumber(row))
    elseif hit == "chart_asset" then open_picker("chart") end
  end
end

-- Keep secondary failures visible without replacing the price timestamp.
local function secondary_error()
  for _, name in ipairs(active_sources()) do
    if name ~= "market" and state.src[name].error then return state.src[name].error end
  end
end

-- Freshness flag per block, for the renderer.
local function build_view()
  local src = state.src
  local show_xmr = false
  for _, symbol in ipairs(prefs.assets) do if symbol == Market.XMR_SYMBOL then show_xmr = true end end
  return {
    lock_selected = lock_selected(),
    refresh_label = Refresh.label(prefs.refresh_sec),
    error = state.status,
    freshness = Freshness.line(src.market, now_sec(), {
      requested = prefs.refresh_sec, interval = effective_sec,
      failed = src.market.error, offline = not C.net, warning = secondary_error(),
    }),
    clock = clock_text(),
    battery = battery,
    chart_tf = prefs.chart_tf,
    ticker = ticker_view(),
    reader = reading and {items = reader_layout().items, scroll = reading.scroll, layout = reader_layout().layout} or nil,
    chart_asset = Market.asset(prefs.chart_asset),
    chart_key = chart_key(prefs.chart_asset, prefs.chart_tf),
    assets = selected_assets(),
    selecting = selecting,
    asset_page = asset_page,
    focus = focus,
    picker_focus = picker_focus,
    flags = {
      chart = Api.health(src[chart_key(prefs.chart_asset, prefs.chart_tf)], state.chart[chart_key(prefs.chart_asset, prefs.chart_tf)] ~= nil),
      market = Api.health(src.market, state.market.BTCUSDT ~= nil),
      trend = Api.health(src.trend, state.trend.BTCUSDT ~= nil),
      xmr = show_xmr and Api.health(src.xmr, state.market[Market.XMR_SYMBOL] ~= nil) or nil,
      global = Api.health(src.global, state.global_stats.market_cap ~= nil),
      fng = Api.health(src.fng, state.sentiment.value ~= nil),
    },
  }
end

-- Host hook: app started. Show cached data, start ticking, kick off a refresh.
function on_load(c)
  C = c
  local ok, err = pcall(function()
    pcall(BatteryTest.interrupt, C)
    Storage.load_cache(C, state)
    local saved = Storage.load_prefs(C)
    if Market.asset(saved.chart_asset) then prefs.chart_asset = saved.chart_asset end
    if type(saved.assets) == "table" then
      for i = 1, 4 do
        if Market.asset(saved.assets[i]) then prefs.assets[i] = saved.assets[i] end
      end
    end
    for _, tf in ipairs(Market.TIMEFRAMES) do
      if saved.chart_tf == tf then prefs.chart_tf = tf end
    end
    prefs.refresh_sec = Refresh.read(saved)
    effective_sec, last_clock = nil, nil
    Api.on_idle(network_idle)
    sync_power()
    schedule_clock()
    if effective_sec > 0 then refresh_due() end
    rebuild_ticker()   -- cached headlines roll until fresh ones arrive
  end)
  if not ok then state.status = "Startup: " .. tostring(err) end
end

-- Host hook: periodic tick (period set by C:set_tick). Never called in manual mode.
function on_tick(c, dt)
  local previous = effective_sec
  if sync_power() and (effective_sec == 0 or effective_sec > previous) then
    invalidate()
    return
  end
  if effective_sec == 0 then return end
  state.status = nil
  rebuild_ticker()   -- also moves the cycle on at midnight
  local ok, err = pcall(refresh_due)
  if not ok then state.status = "Tick error: " .. tostring(err) end
end

-- Host hook: repaint. Falls back to a plain error screen if drawing fails.
function on_draw(c, g)
  if not g then return end
  local fonts = C and C.fonts
  local ok, err = pcall(function()
    sync_power()
    local view = build_view()
    Renderer.draw(g, fonts, state, view)
    last_clock = view.clock
  end)
  if not ok then pcall(Renderer.draw_error, g, fonts, err) end
end

-- Host hook: touch / key events. Touch keeps its existing direct activation;
-- keys move a visible focus and OK activates it.
-- Returns true to mark the event handled.
function on_input(c, ev)
  local redraw = false
  state.status = nil
  local ok, err = pcall(function()
    if type(ev) ~= "table" then return end
    if reading then
      if (ev.type == "pointer" and ev.phase == "up") or (ev.type == "key" and ev.phase ~= "up" and ev.phase ~= "repeat") then
        redraw = true
        reader_input(ev)
      end
      return
    end
    if ev.type == "pointer" and ev.phase == "up" then
      redraw = true
      local had_focus = focus ~= nil
      focus = nil
      last_picker_press = nil
      local x, y = tonumber(ev.x) or 0, tonumber(ev.y) or 0
      if selecting then
        if x >= 18 and x <= 462 and y >= 90 and y < 90 + 10 * 58 then
          local index = (asset_page - 1) * 10 + math.floor((y - 90) / 58) + 1
          if (y - 90) % 58 < 48 and Market.CHOICES[index] then
            choose_picker_asset(math.floor((y - 90) / 58) + 1)
          end
        elseif y >= 690 and y < 732 then
          if x >= 18 and x <= 153 then
            asset_page = math.max(1, asset_page - 1); picker_focus = 1
          elseif x >= 173 and x <= 308 then
            selecting, picker_focus = nil, nil
          elseif x >= 328 and x <= 462 then
            asset_page = math.min(picker_pages(), asset_page + 1); picker_focus = 1
          end
        end
        return
      end
      local hit = Renderer.hit_test(x, y)
      redraw = had_focus or (hit ~= nil and hit ~= "refresh")
      activate_target(hit)
    elseif ev.type == "key" then
      local key = ev.key
      if ev.phase == "repeat" then return end
      if ev.phase == "up" then
        local last = last_picker_press
        if selecting and last and key == (last.direction < 0 and "up" or "down") then
          last.released = true
        end
        return
      end
      redraw = true
      if selecting then
        if key == "up" then
          move_picker_focus(c, -1)
        elseif key == "down" then
          move_picker_focus(c, 1)
        elseif key == "ok" and picker_focus then
          choose_picker_asset(picker_focus)
        end
      elseif key == "up" then
        move_dashboard_focus(-1)
      elseif key == "down" then
        move_dashboard_focus(1)
      elseif key == "ok" then
        redraw = focus ~= nil and focus ~= "refresh"
        if focus then activate_target(focus) else refresh_all() end
      end
    end
  end)
  if not ok then state.status = "Input error: " .. tostring(err) end
  if not ok or redraw then invalidate() end
  return true
end

-- Host hook: app closing. Stop the ticker and stop holding Wi-Fi up.
function on_leave()
  stop_clock()
  Api.on_idle(nil)
  stop_ticker()
  Api.release_wifi(C)
end
