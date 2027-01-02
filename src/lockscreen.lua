-- lockscreen.lua
-- The app's lock screen (a separate entry file, declared in manifest.json). The host runs a short
-- session when the device locks and one on every wake, at an interval this file sets: the saved
-- dashboard interval, or an hour in manual mode. A session refreshes prices, global stats, Fear &
-- Greed and the headlines into the shared cache when the host allows the network, then draws the
-- dashboard from the cache with a note in place of the buttons. Trends and the chart are not
-- refreshed here, so they show what the app last fetched.
--
-- Bundled by bundle.py with the same modules as index.lua; edit this file, not lockscreen.lua.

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

local MAX_INTERVAL_SEC = 3600
local AGE_STEP_SEC = 3600
local ATTEMPT_FILE = "lock-price-attempt.txt"

local C, price_status, price_epoch

-- The app's saved choices with its defaults: refresh interval, chart asset and timeframe, watchlist.
local function load_prefs()
  local prefs = {chart_tf = Market.TIMEFRAMES[1], chart_asset = "BTCUSDT",
    assets = {"BTCUSDT", "ETHUSDT", "SOLUSDT", "XRPUSDT"}}
  local saved = Storage.load_prefs(C)
  if Market.asset(saved.chart_asset) then prefs.chart_asset = saved.chart_asset end
  if type(saved.assets) == "table" then
    for i = 1, 4 do
      if Market.asset(saved.assets[i]) then prefs.assets[i] = saved.assets[i] end
    end
  end
  prefs.refresh_sec = Refresh.read(saved)
  for _, tf in ipairs(Market.TIMEFRAMES) do
    if saved.chart_tf == tf then prefs.chart_tf = tf end
  end
  return prefs
end

local function clock_now()
  local ok, t = pcall(function() return C.clock:now() end)
  return ok and type(t) == "table" and t or nil
end

-- Record one refreshed source in the cache: apply(data) stores its result.
local function patch(name, apply)
  local updated
  Storage.patch_cache(C, function(data)
    apply(data)
    local t = clock_now()
    updated = t and tonumber(t.epoch_sec) or 0
    data.src[name] = {last_ok = updated, stamp = t and Clock.stamp(t) or nil}
  end)
  return updated
end

local function refresh(prefs, now)
  local state = {src = {market = {}, global = {}, fng = {}, news = {}}}
  Storage.load_cache(C, state)
  local last = state.src.market.last_ok or 0
  -- Each wake can run in a new Lua VM. A newer successful quote (including
  -- one from the foreground) supersedes the attempt without a second write.
  local ok, raw = pcall(function() return C.storage:read(ATTEMPT_FILE) end)
  local attempt = ok and tonumber(raw) or 0
  local pending = attempt > last and now >= attempt
  if pending then
    -- One attempt per hour of quote age. Without a first quote, only the
    -- attempt time is available. A missed wake never causes catch-up bursts.
    local next_at = attempt + AGE_STEP_SEC
    if last > 0 then
      local attempted_hour = math.floor((attempt - last) / AGE_STEP_SEC)
      next_at = last + (attempted_hour + 1) * AGE_STEP_SEC
    end
    if now < next_at then
      price_status = "Retry in " .. math.ceil((next_at - now) / 60) .. "m"
      return
    end
  end
  -- Keep secondary sources on a healthy AUTO 1 HOUR schedule.
  local recovery = pending or (last > 0 and now - last >= MAX_INTERVAL_SEC + 60)
  price_status = "Updating"
  local symbols, seen = {"BTCUSDT"}, {BTCUSDT = true}
  for _, symbol in ipairs(prefs.assets) do
    if symbol ~= Market.XMR_SYMBOL and not seen[symbol] then symbols[#symbols + 1], seen[symbol] = symbol, true end
  end
  -- Record dispatch before calling the host, even if sleep cuts off the callback.
  if now > 0 then pcall(function() C.storage:write(ATTEMPT_FILE, tostring(now)) end) end
  Api.fetch_tickers(C, symbols, function(data, err)
    local quotes = data and Market.parse_tickers(data)
    if not quotes or not quotes.BTCUSDT or not quotes.BTCUSDT.price then
      Api.discard_pending()
      price_status = (err and tostring(err):match("^HTTP %d%d%d")) or (data and "Bad quotes" or "Request failed")
      return
    end
    price_status = "Cache error"
    price_epoch = patch("market", function(cache)
      cache.market = cache.market or {}
      for symbol, quote in pairs(quotes) do cache.market[symbol] = quote end
    end)
  end)
  -- Let the price callback repaint and finish the wake without waiting for
  -- secondary services. Resume normal batching on the next fresh wake.
  if recovery then return end
  local function due(name)
    return Api.due(name, state.src[name].last_ok, now, true)
  end
  if due("global") then
    Api.fetch_global(C, Storage.read_cg_key(C), function(data)
      local parsed = data and Indicators.parse_global(data)
      if parsed then patch("global", function(cache) cache.global_stats = parsed end) end
    end)
  end
  if due("fng") then
    Api.fetch_fng(C, function(data)
      local parsed = data and Indicators.parse_fng(data)
      if parsed then patch("fng", function(cache) cache.sentiment = parsed end) end
    end)
  end
  if due("news") then
    Api.fetch_news(C, function(body)
      local items = body and News.parse_rss(body, News.COUNT)
      if items then patch("news", function(cache) cache.news = items end) end
    end, state.src.news.last_ok)
  end
end

-- Host hook: a lock-screen session starts. Set the next wake and refresh when allowed.
function on_load(c)
  Api.begin_lock_session()
  C, price_status, price_epoch = c, nil, nil
  local ok = pcall(function()
    local prefs = load_prefs()
    local battery = Power.read(C)
    local sec = Power.interval(prefs.refresh_sec, battery)
    local interval = sec == 0 and MAX_INTERVAL_SEC or sec
    pcall(function() C.lock:set_interval(interval) end)
    local t = clock_now()
    local now = t and tonumber(t.epoch_sec) or 0
    pcall(BatteryTest.sample, C, now, battery, prefs.refresh_sec, sec)
    if sec == 0 then return end
    if not C.net then price_status = "No net API"; return end
    Api.batch(C, function() refresh(prefs, now) end)
  end)
  if not ok then price_status = "Load error" end
end

-- Host hook: draw the dashboard from the cache.
function on_draw(c, g)
  if not g then return end
  local ok, err = pcall(function()
    local prefs = load_prefs()
    local state = {market = {}, global_stats = {}, sentiment = {}, trend = {}, chart = {}, news = {},
      src = {market = {}, global = {}, fng = {}, news = {}}}
    Storage.load_cache(C, state)
    local t = clock_now()
    if price_epoch and state.src.market.last_ok == price_epoch then price_status = nil end
    local news = t and News.today(state.news, tonumber(t.epoch_sec) or 0, Clock.utc_offset(t)) or {}
    local assets = {}
    for i, symbol in ipairs(prefs.assets) do assets[i] = Market.asset(symbol) end
    local battery = Power.read(C)
    local sec = Power.interval(prefs.refresh_sec, battery)
    local paused = sec == 0 and prefs.refresh_sec > 0
    local view = {
      refresh_label = "",
      clock = t and Clock.hm(t) or nil,
      battery = battery,
      freshness = Freshness.line(state.src.market, t and tonumber(t.epoch_sec) or 0, {
        requested = prefs.refresh_sec, interval = sec,
        failed = price_status ~= nil and price_status ~= "Updating", offline = not C.net,
      }),
      chart_tf = prefs.chart_tf,
      chart_asset = Market.asset(prefs.chart_asset),
      chart_key = "chart_" .. prefs.chart_asset .. "_" .. prefs.chart_tf,
      assets = assets,
      flags = {},
      ticker = news[1] and {title = news[1].title, page = 1} or nil,
      lock_note = paused and "LOCKED  power saving" or sec == 0 and "LOCKED  manual refresh only"
        or ("LOCKED  " .. Refresh.label(sec) .. (price_status and " | " .. price_status or "")),
    }
    Renderer.draw(g, c.fonts, state, view)
  end)
  if not ok then pcall(Renderer.draw_error, g, c.fonts, err) end
  if not Api.busy() then pcall(function() c.lock:done() end) end
end
