-- Run from the project root:  lua tests/test_api.lua
package.path = "src/?.lua;" .. package.path
local Api = require("api")

local function eq(a, b, msg)
  if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

-- backoff_sec: doubles from 60 s, capped at 15 min
eq(Api.backoff_sec(0), 0, "no failure")
eq(Api.backoff_sec(1), 60, "first failure")
eq(Api.backoff_sec(3), 240, "third failure")
eq(Api.backoff_sec(20), 900, "cap")

-- health flags
eq(Api.health({fails = 0, session_ok = true}, true), nil, "fresh")
eq(Api.health({fails = 2, session_ok = true}, true), "cached", "failing with data")
eq(Api.health({fails = 2, session_ok = false}, false), "unavailable", "failing without data")
eq(Api.health({fails = 0, session_ok = false}, true), "cached", "restored from cache")
eq(Api.health({fails = 0, session_ok = false}, false), "loading", "nothing yet")

-- request_json: HTTP errors and bad bodies reach `done` as failures and trigger a redraw
local function run(resp, decode)
  local result, redraws = {}, 0
  local C = {
    net = {
      keep_wifi = function() end,
      request = function(_, _, cb) cb(nil, resp) end,
    },
    json = {decode = decode or function() return {ok = true} end},
    invalidate = function() redraws = redraws + 1 end,
  }
  Api.request_json(C, "http://x", nil, function(data, err) result.data, result.err = data, err end)
  return result, redraws
end

local r, redraws = run({status = 429, body = "{}"})
eq(r.err, "HTTP 429", "http error")
eq(redraws, 1, "redraw after error")
eq(run({status = 200}).err, "empty response", "no body")
eq(run({status = 200, body = "x"}, function() return "str" end).err, "invalid JSON", "non-table json")
eq(run({status = 200, body = "{}"}).data.ok, true, "success")
local no_net
Api.request_json(nil, "u", nil, function(_, e) no_net = e end)
eq(no_net, "network API unavailable", "no net")

-- Requests are serialised: the host refuses a second one while one is in flight
local pending, order, refused = {}, {}, 0
local batch_draws = 0
local C2 = {
  net = {
    keep_wifi = function() end,
    request = function(_, r, cb)
      if #pending > 0 then refused = refused + 1; return nil, "busy" end
      pending[1] = {url = r.url, cb = cb}
    end,
  },
  json = {decode = function() return {ok = true} end},
  invalidate = function() batch_draws = batch_draws + 1 end,
}
for _, name in ipairs({"a", "b", "c"}) do
  Api.request_json(C2, name, nil, function(data, err) order[#order + 1] = name .. (data and ":ok" or ":" .. tostring(err)) end)
end
eq(#pending, 1, "only one request in flight")
for _ = 1, 3 do
  eq(batch_draws, 0, "no intermediate redraw")
  local p = table.remove(pending, 1)
  p.cb(nil, {status = 200, body = "{}"})
end
eq(table.concat(order, ","), "a:ok,b:ok,c:ok", "queued requests complete in order")
eq(batch_draws, 1, "one redraw after all asynchronous responses")
eq(refused, 0, "host never saw a concurrent request")

-- A rate-limited feed may have no body. Remember the cooldown across hosts.
local now, files, urls, status = 10000, {}, {}, 429
local function news()
  local result
  local host = {
    clock = {now = function() return {epoch_sec = now} end},
    storage = {
      read = function(_, k) return files[k] end,
      write = function(_, k, v) files[k] = v end,
    },
    net = {
      keep_wifi = function() end,
      request = function(_, req, cb)
        local primary = req.url:find("coindesk", 1, true)
        urls[#urls+1] = req.url
        if primary then cb(nil, {status = status})
        else cb(nil, {status = 200, body = "<rss/>"}) end
      end,
    },
  }
  Api.fetch_news(host, function(body, err) result = body or err end)
  return result
end
eq(news(), "HTTP 429", "no immediate fallback")
eq(#urls, 1, "one request only")
now = now + 1799
Api = dofile("src/api.lua")
eq(news(), "HTTP 429", "pause survives restart")
eq(#urls, 1, "both feeds paused")
now = now + 1
eq(news(), "<rss/>", "backup at expiry")
assert(urls[2]:find("theblock.co", 1, true))
for name, sec in pairs({global=300, chart_BTCUSDT_1h=300, trend=300, fng=3600, news=900}) do
  eq(Api.due(name, 100, 99+sec), false, name .. " not yet due")
  eq(Api.due(name, 100, 100+sec), true, name .. " due")
end
print("test_api: ok")
