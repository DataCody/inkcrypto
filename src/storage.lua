-- storage.lua
-- Persistence on top of the host's `C.storage` (the app's files directory):
--   market.json   cached data + per-source update times, so the screen is populated before the first refresh
--   prefs.json    choices made on screen (auto-refresh interval)
--   settings.txt  hand-written settings; currently only `cg_demo_key=<CoinGecko Demo key>`
--
-- All functions are failure-tolerant: a missing or corrupt file just means "no data".

local M = {}

local CACHE_FILE = "market.json"
local SETTINGS_FILE = "settings.txt"

local PREFS_FILE = "prefs.json"

-- Data tables of the app state that are persisted as-is.
local CACHED_TABLES = {"market", "global_stats", "sentiment", "trend", "chart", "news"}

-- Restore the cache into `state` (mutates it). Leaves `state` untouched on any error.
-- Per-source freshness (`state.src[name].last_ok` epoch seconds, `.stamp` "HH:MM")
-- is restored for the sources already present in `state.src`.
function M.load_cache(C, state)
  if not C or not C.storage then return end
  local ok, raw = pcall(function() return C.storage:read(CACHE_FILE) end)
  if not ok or type(raw) ~= "string" then return end
  local good, data = pcall(function() return C.json:decode(raw) end)
  if not good or type(data) ~= "table" then return end
  for _, k in ipairs(CACHED_TABLES) do state[k] = data[k] or {} end
  local saved = type(data.src) == "table" and data.src or {}
  for name, s in pairs(state.src) do
    local d = type(saved[name]) == "table" and saved[name] or {}
    s.last_ok = tonumber(d.last_ok) or 0
    s.stamp = d.stamp
  end
end

-- Change the cache file in place: mutate(data) edits the decoded table (data.src exists) and the
-- result is written back, so everything it does not touch is kept. For the lock screen, which
-- refreshes a few sources without the app's full state.
function M.patch_cache(C, mutate)
  if not C or not C.storage then return end
  local data = {}
  local ok, raw = pcall(function() return C.storage:read(CACHE_FILE) end)
  if ok and type(raw) == "string" then
    local good, decoded = pcall(function() return C.json:decode(raw) end)
    if good and type(decoded) == "table" then data = decoded end
  end
  if type(data.src) ~= "table" then data.src = {} end
  mutate(data)
  pcall(function() C.storage:write(CACHE_FILE, C.json:encode(data)) end)
end

-- Write the persisted part of `state` to the cache file.
function M.save_cache(C, state)
  if not C or not C.storage then return end
  local payload = {src = {}}
  for _, k in ipairs(CACHED_TABLES) do payload[k] = state[k] end
  for name, s in pairs(state.src) do
    payload.src[name] = {last_ok = s.last_ok, stamp = s.stamp}
  end
  pcall(function() C.storage:write(CACHE_FILE, C.json:encode(payload)) end)
end

-- User preferences chosen on screen (currently {refresh_sec}); {} when none saved.
function M.load_prefs(C)
  if not C or not C.storage then return {} end
  local ok, raw = pcall(function() return C.storage:read(PREFS_FILE) end)
  if not ok or type(raw) ~= "string" then return {} end
  local good, data = pcall(function() return C.json:decode(raw) end)
  return (good and type(data) == "table") and data or {}
end

function M.save_prefs(C, prefs)
  if not C or not C.storage then return end
  pcall(function() C.storage:write(PREFS_FILE, C.json:encode(prefs)) end)
end

-- CoinGecko Demo API key from settings.txt, or nil when not configured.
function M.read_cg_key(C)
  if not C or not C.storage then return nil end
  local ok, s = pcall(function() return C.storage:read(SETTINGS_FILE) end)
  if not ok or type(s) ~= "string" then return nil end
  return s:match("cg_demo_key=([^\r\n]+)")
end

return M
