-- lockscreen.lua
-- The app's lock screen (a separate entry file, declared in manifest.json). The host runs a short
-- session when the device locks and one on every wake, at an interval this file sets: the app's
-- auto-refresh choice, or an hour in manual mode. A session refreshes prices, global stats, Fear &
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
local Storage = require("storage")
local Renderer = require("renderer")

local MIN_INTERVAL_SEC, MAX_INTERVAL_SEC = 30, 3600   -- the host's limits for set_interval
local DEFAULT_REFRESH_SEC = 60

local C

-- The app's saved choices with its defaults: refresh interval, chart asset and timeframe, watchlist.
local function load_prefs()
  local prefs = {refresh_sec = DEFAULT_REFRESH_SEC, chart_tf = Market.TIMEFRAMES[1], chart_asset = "BTCUSDT",
    assets = {"BTCUSDT", "ETHUSDT", "SOLUSDT", "XRPUSDT"}}
  local saved = Storage.load_prefs(C)
  if Market.asset(saved.chart_asset) then prefs.chart_asset = saved.chart_asset end
  if type(saved.assets) == "table" then
    for i = 1, 4 do
      if Market.asset(saved.assets[i]) then prefs.assets[i] = saved.assets[i] end
    end
  end
  if tonumber(saved.refresh_sec) then prefs.refresh_sec = tonumber(saved.refresh_sec) end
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
  Storage.patch_cache(C, function(data)
    apply(data)
    local t = clock_now()
    data.src[name] = {last_ok = t and tonumber(t.epoch_sec) or 0, stamp = t and Clock.stamp(t) or nil}
  end)
end

local function refresh(prefs)
  local symbols, seen = {"BTCUSDT"}, {BTCUSDT = true}
  for _, symbol in ipairs(prefs.assets) do
    if symbol ~= Market.XMR_SYMBOL and not seen[symbol] then symbols[#symbols + 1], seen[symbol] = symbol, true end
  end
  Api.fetch_tickers(C, symbols, function(data)
    local quotes = data and Market.parse_tickers(data)
    if not quotes or next(quotes) == nil then return end
    patch("market", function(cache)
      cache.market = cache.market or {}
      for symbol, quote in pairs(quotes) do cache.market[symbol] = quote end
    end)
  end)
  local state = {src = {global = {}, fng = {}, news = {}}}
  Storage.load_cache(C, state)
  local t = clock_now()
  local now = t and tonumber(t.epoch_sec) or 0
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
  C = c
  pcall(function()
    local prefs = load_prefs()
    local manual = prefs.refresh_sec <= 0
    local interval = manual and MAX_INTERVAL_SEC or math.max(MIN_INTERVAL_SEC, math.min(MAX_INTERVAL_SEC, math.floor(prefs.refresh_sec)))
    pcall(function() C.lock:set_interval(interval) end)
    if C.net and not manual then Api.batch(C, function() refresh(prefs) end) end
  end)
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
    local news = t and News.today(state.news, tonumber(t.epoch_sec) or 0, Clock.utc_offset(t)) or {}
    local assets = {}
    for i, symbol in ipairs(prefs.assets) do assets[i] = Market.asset(symbol) end
    local manual = prefs.refresh_sec <= 0
    local view = {
      refresh_label = "",
      clock = t and Clock.hm(t) or nil,
      chart_tf = prefs.chart_tf,
      chart_asset = Market.asset(prefs.chart_asset),
      chart_key = "chart_" .. prefs.chart_asset .. "_" .. prefs.chart_tf,
      assets = assets,
      flags = {},
      ticker = news[1] and {title = news[1].title, page = 1} or nil,
      lock_note = manual and "LOCKED  manual refresh only"
        or ("LOCKED  updates every " .. math.max(1, math.floor(prefs.refresh_sec / 60 + 0.5)) .. " min"),
    }
    Renderer.draw(g, c.fonts, state, view)
  end)
  if not ok then pcall(Renderer.draw_error, g, c.fonts, err) end
  if not Api.busy() then pcall(function() c.lock:done() end) end
end
