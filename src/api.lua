-- api.lua
-- Network layer: one generic JSON GET helper plus one function per remote endpoint.
--
-- Every fetch_* function takes the device context `C` and a callback
-- `done(data, err)`: `data` is the decoded JSON table, or nil with `err` set.
-- Parsing the payloads is left to market.lua / indicators.lua.

local M = {}

local USER_AGENT = "InkCrypto/0.1"
local WIFI_KEEP_MS = 5 * 60 * 1000
local TIMEOUT_MS = 20000

local BINANCE_URL = "https://data-api.binance.vision/api/v3/ticker/24hr?symbols="
local BINANCE_KLINES_URL = "https://data-api.binance.vision/api/v3/klines"
local COINGECKO_GLOBAL_URL = "https://api.coingecko.com/api/v3/global"
local COINGECKO_XMR_URL = "https://api.coingecko.com/api/v3/coins/markets"
  .. "?vs_currency=usd&ids=monero&price_change_percentage=24h&sparkline=true"
local FNG_URL = "https://api.alternative.me/fng/?limit=1"
local BACKUP_URL = "https://www.theblock.co/rss.xml"
local NEWS_URL = "https://www.coindesk.com/arc/outboundfeeds/rss/"

-- Percent-encode everything except unreserved URL characters.
local function url_encode(s)
  return (s:gsub("[^%w%-_%.~]", function(ch)
    return string.format("%%%02X", ch:byte())
  end))
end

-- Headers for CoinGecko; the optional Demo key lifts the anonymous rate limit.
local function coingecko_headers(key)
  local headers = {["User-Agent"] = USER_AGENT}
  if key and key ~= "" then headers["x-cg-demo-api-key"] = key end
  return headers
end

-- The device (and the emulator) runs ONE HTTP request at a time: a second
-- `net:request` while one is in flight returns `nil, "busy"` and its callback never
-- fires. So requests are queued here and started one after another.
local queue = {}
local inflight = nil
local inflight_since = 0
local STALE_SEC = 3 * TIMEOUT_MS / 1000   -- a request this old is presumed lost

local function epoch(C)
  local ok, t = pcall(function() return C.clock:now() end)
  return (ok and type(t) == "table" and tonumber(t.epoch_sec)) or 0
end

local start_next
local batching = false
local idle_handler

-- The foreground may combine the batch redraw with other UI changes.
function M.on_idle(fn)
  idle_handler = fn
end

-- Queue the entire refresh before dispatch, even on synchronous hosts.
function M.batch(C, fn)
  batching = true
  local ok, err = pcall(fn)
  batching = false
  start_next(C)
  if not ok then error(err, 0) end
end

function M.busy()
  return inflight ~= nil or #queue > 0
end

-- A new lock wake supersedes all uncompleted work from an interrupted session.
function M.begin_lock_session()
  queue, inflight = {}, nil
end

-- Skip queued secondary sources after a failed lock-screen price probe.
function M.discard_pending()
  queue = {}
end

-- Perform one queued request. Its completion starts the next one.
local function run(C, job)
  -- Repaint once when the serialized queue drains, including on errors.
  local function complete(data, err, body)
    if inflight ~= job then return end
    inflight = nil
    local ok, e = pcall(job.done, data, err, body)
    if not ok then pcall(job.done, nil, tostring(e)) end
    if M.busy() then
      start_next(C)
    else
      if idle_handler then pcall(idle_handler)
      else pcall(function() C:invalidate() end) end
    end
  end

  local ok, req_err = pcall(function()
    -- Lock sessions can expose request without the foreground Wi-Fi lease API.
    if not C.lock then pcall(function() C.net:keep_wifi(WIFI_KEEP_MS) end) end
    local handle, err = C.net:request({
      url = job.url,
      method = "GET",
      headers = job.headers,
      timeout_ms = TIMEOUT_MS,
    }, function(_ctx, resp)
      local ok2, data, derr, body = pcall(function()
        if type(resp) ~= "table" then
          return nil, "empty response"
        end
        local code = tonumber(resp.status or resp.code)
        if code and (code < 200 or code >= 300) then return nil, "HTTP " .. tostring(code) end
        if resp.ok == false then return nil, resp.err or "request failed" end
        if type(resp.body) ~= "string" then return nil, "empty response" end
        if job.text then return resp.body, nil, resp.body end
        local decoded = C.json:decode(resp.body)
        if type(decoded) ~= "table" then return nil, "invalid JSON" end
        return decoded, nil, resp.body
      end)
      if ok2 then
        complete(data, derr, body)
      else
        complete(nil, tostring(data))
      end
    end)
    -- A refused request (e.g. "busy") never calls back.
    if err ~= nil then error(tostring(err), 0) end
  end)
  if not ok then complete(nil, tostring(req_err)) end
end

start_next = function(C)
  if batching or #queue == 0 then return end
  if inflight and epoch(C) - inflight_since < STALE_SEC then return end
  inflight = table.remove(queue, 1)
  inflight_since = epoch(C)
  run(C, inflight)
end

-- GET `url` and decode the body as JSON (or, with `text`, hand it back undecoded),
-- queued behind any request in flight.
-- Calls done(decoded, nil, raw_body) on success or done(nil, reason) on failure,
-- then asks the host to redraw once the queue drains. Never raises.
function M.request_json(C, url, headers, done, text)
  if not C or not C.net then
    done(nil, "network API unavailable")
    return
  end
  queue[#queue + 1] = {url = url, headers = headers or {["User-Agent"] = USER_AGENT}, done = done, text = text}
  start_next(C)
end

-- Binance 24h tickers for `symbols` (array of strings, e.g. {"BTCUSDT"}).
function M.fetch_tickers(C, symbols, done)
  local parts = {}
  for i, s in ipairs(symbols) do parts[i] = '"' .. s .. '"' end
  local url = BINANCE_URL .. url_encode("[" .. table.concat(parts, ",") .. "]")
  M.request_json(C, url, {["User-Agent"] = USER_AGENT}, done)
end

-- Binance candles for one symbol, e.g. ("BTCUSDT", "1h", 24).
function M.fetch_klines(C, symbol, interval, limit, done)
  local url = string.format("%s?symbol=%s&interval=%s&limit=%d", BINANCE_KLINES_URL, symbol, interval, limit)
  M.request_json(C, url, {["User-Agent"] = USER_AGENT}, done)
end

-- Kraken XMR/USD candles include base-asset volume at field 7.
function M.fetch_xmr_candles(C, interval, count, done)
  local minutes = interval == "1h" and 60 or 1440
  local since = math.max(0, math.floor(epoch(C) - count * minutes * 60))
  local url = string.format("https://api.kraken.com/0/public/OHLC?pair=XMRUSD&interval=%d&since=%d", minutes, since)
  M.request_json(C, url, {["User-Agent"] = USER_AGENT}, done)
end

-- Candles for several symbols (queued, one request at a time).
-- done({[symbol] = raw_payload}) when at least one succeeded, else done(nil, first_error).
function M.fetch_klines_many(C, symbols, interval, limit, done)
  local results, pending, first_err = {}, #symbols, nil
  for _, symbol in ipairs(symbols) do
    M.fetch_klines(C, symbol, interval, limit, function(data, err)
      if data then results[symbol] = data else first_err = first_err or err end
      pending = pending - 1
      if pending == 0 then
        if next(results) then done(results) else done(nil, first_err) end
      end
    end)
  end
end

-- CoinGecko global market stats. `key` is the optional Demo API key.
function M.fetch_global(C, key, done)
  M.request_json(C, COINGECKO_GLOBAL_URL, coingecko_headers(key), done)
end

-- CoinGecko market data for Monero.
function M.fetch_xmr(C, key, done)
  M.request_json(C, COINGECKO_XMR_URL, coingecko_headers(key), done)
end

-- Alternative.me Fear & Greed index (latest reading only).
function M.fetch_fng(C, done)
  M.request_json(C, FNG_URL, {["User-Agent"] = USER_AGENT}, done)
end

-- Minimum automatic intervals. The host tick still controls price updates.
function M.due(name, last, now, locked)
  if not last or last <= 0 or now < last then return true end
  local interval = 0
  if name == "news" then interval = locked and 1800 or 900
  elseif name == "fng" then interval = 3600
  elseif name == "global" or name == "trend" or name:match("^chart_") then interval = 300 end
  return now - last >= interval
end

-- A 429 pauses ALL news requests, including manual refresh and lock-screen wakes.
-- Keep the previous version's timestamps so an upgrade respects an existing pause.
local limited = {}
local function limited_at(C, file)
  local ok, saved = pcall(function() return C.storage:read(file) end)
  return math.max(limited[file] or 0, ok and tonumber(saved) or 0)
end

function M.fetch_news(C, done, last_ok)
  local now = epoch(C)
  local primary = limited_at(C, "coindesk_429.txt")
  local backup = limited_at(C, "theblock_429.txt")
  local latest = math.max(primary, backup)
  if latest > 0 and now >= latest and now - latest < 1800 then
    return done(nil, "HTTP 429", latest + 1800)
  end
  -- Try the other feed only after the pause. Resume CoinDesk after recovery.
  local alternate = primary > backup and primary > (last_ok or 0) and now >= primary
  local file = alternate and "theblock_429.txt" or "coindesk_429.txt"
  M.request_json(C, alternate and BACKUP_URL or NEWS_URL, nil, function(body, err)
    if err == "HTTP 429" then
      local t = epoch(C)
      if t > 0 then
        limited[file] = t
        pcall(function() C.storage:write(file, tostring(t)) end)
        return done(nil, err, t + 1800)
      end
    end
    done(body, err)
  end, true)
end

-- Seconds to wait before retrying a source after `fails` consecutive failures:
-- 60, 120, 240 ... capped at 15 minutes. 0 when there is no failure.
function M.backoff_sec(fails)
  if not fails or fails <= 0 then return 0 end
  return math.min(60 * 2 ^ (fails - 1), 900)
end

-- Freshness flag for one data source, shown next to its block on screen.
--   s         per-source bookkeeping: {fails, session_ok}
--   has_data  true when the screen has a value for it (fetched now or restored from cache)
-- Returns nil (fresh), "cached", "unavailable" or "loading".
function M.health(s, has_data)
  if s.fails > 0 then return has_data and "cached" or "unavailable" end
  if s.session_ok then return nil end
  return has_data and "cached" or "loading"
end

-- Release the Wi-Fi hold (call when the app is closed). Never raises.
function M.release_wifi(C)
  if C and C.net then pcall(function() C.net:keep_wifi(1) end) end
end

return M
