-- InkCrypto 0.1.0
-- Xteink X4 Pro / XTOS Licorice InkApps
-- API 2.0; tested API family: 2.26 (firmware 26111201+)
--
-- Data:
--   Binance market-data-only REST: BTC/ETH/SOL USDT 24h tickers
--   CoinGecko /global: total market cap + BTC dominance (optional Demo API key)
--   Alternative.me Fear & Greed: current value + classification
--
-- E-ink design: no filled black panels; refresh only on data changes / user taps.

local APP = {
  width = 480,
  height = 800,
  refresh_ms = 30000,
  metrics_ms = 1800000,
  xmr_ms = 1800000,
  fng_ms = 3600000,
  symbols = {"BTCUSDT", "ETHUSDT", "SOLUSDT"},
  assets = {
    {symbol="BTCUSDT", name="BTC"},
    {symbol="ETHUSDT", name="ETH"},
    {symbol="SOLUSDT", name="SOL"},
    {symbol="XMRUSDT", name="XMR"}
  }
}

local C
local market = {}
local global_stats = {}
local sentiment = {}
local last_market = 0
local last_global = 0
local last_xmr = 0
local last_fng = 0
local busy = {market=false, global=false, xmr=false, fng=false}
local status = "Starting..."
local updated_text = "No data yet"

local function now_sec()
  if not C then return 0 end
  local ok, t = pcall(function() return C.clock:now() end)
  if ok and type(t) == "table" then return tonumber(t.epoch_sec) or 0 end
  return 0
end

local function font(name)
  if C and C.fonts then return C.fonts[name] end
  return nil
end

local function draw_text(g, x, y, s, size)
  local opts = {}
  local f = font(size or "small")
  if f then opts.font = f end
  g:text(x, y, tostring(s or "-"), opts)
end

local function fmt_price(v)
  local n = tonumber(v)
  if not n then return "--" end
  if n >= 1000 then return string.format("$%.0f", n) end
  if n >= 1 then return string.format("$%.2f", n) end
  return string.format("$%.4f", n)
end

local function fmt_pct(v)
  local n = tonumber(v)
  if not n then return "--" end
  return string.format("%+.2f%%", n)
end

local function fmt_big(v)
  local n = tonumber(v)
  if not n then return "--" end
  if n >= 1e12 then return string.format("$%.2fT", n / 1e12) end
  if n >= 1e9 then return string.format("$%.1fB", n / 1e9) end
  if n >= 1e6 then return string.format("$%.1fM", n / 1e6) end
  return string.format("$%.0f", n)
end

local function request_json(url, headers, done)
  if not C or not C.net then
    done(nil, "network API unavailable")
    return
  end
  local ok, err = pcall(function()
    C.net:keep_wifi(5 * 60 * 1000)
    C.net:request({
      url = url,
      method = "GET",
      headers = headers or {["User-Agent"] = "InkCrypto/0.1"},
      timeout_ms = 20000
    }, function(_ctx, resp)
      local ok2, result = pcall(function()
        if type(resp) ~= "table" or type(resp.body) ~= "string" then
          done(nil, "empty response")
          return
        end
        local code = tonumber(resp.status or resp.code)
        if code and (code < 200 or code >= 300) then
          done(nil, "HTTP " .. tostring(code))
          return
        end
        local decoded = C.json:decode(resp.body)
        if type(decoded) ~= "table" then
          done(nil, "invalid JSON")
          return
        end
        done(decoded, nil, resp.body)
      end)
      if not ok2 then done(nil, tostring(result)) end
      pcall(function() C:invalidate() end)
    end)
  end)
  if not ok then done(nil, tostring(err)) end
end

local function parse_tickers(data)
  local out = {}
  if type(data) ~= "table" then return out end
  for _, item in ipairs(data) do
    if type(item) == "table" and item.symbol then
      out[item.symbol] = {
        price = tonumber(item.lastPrice),
        change = tonumber(item.priceChangePercent),
        high = tonumber(item.highPrice),
        low = tonumber(item.lowPrice),
        quote_volume = tonumber(item.quoteVolume)
      }
    end
  end
  return out
end

local function load_cache()
  if not C or not C.storage then return end
  local ok, raw = pcall(function() return C.storage:read("market.json") end)
  if ok and type(raw) == "string" then
    local good, data = pcall(function() return C.json:decode(raw) end)
    if good and type(data) == "table" then
      market = data.market or {}
      global_stats = data.global_stats or {}
      sentiment = data.sentiment or {}
      last_market = tonumber(data.last_market) or 0
      last_global = tonumber(data.last_global) or 0
      last_xmr = tonumber(data.last_xmr) or 0
      last_fng = tonumber(data.last_fng) or 0
      updated_text = data.updated_text or "Cached data"
    end
  end
end

local function save_cache()
  if not C or not C.storage then return end
  local payload = {
    market = market,
    global_stats = global_stats,
    sentiment = sentiment,
    last_market = last_market,
    last_global = last_global,
    last_xmr = last_xmr,
    last_fng = last_fng,
    updated_text = updated_text
  }
  pcall(function() C.storage:write("market.json", C.json:encode(payload)) end)
end

local function read_cg_key()
  if not C or not C.storage then return nil end
  local ok, s = pcall(function() return C.storage:read("settings.txt") end)
  if not ok or type(s) ~= "string" then return nil end
  return s:match("cg_demo_key=([^\r\n]+)")
end

local function refresh_market()
  if busy.market then return end
  busy.market = true
  status = "Updating prices..."
  local encoded = "%5B%22BTCUSDT%22%2C%22ETHUSDT%22%2C%22SOLUSDT%22%5D"
  local url = "https://data-api.binance.vision/api/v3/ticker/24hr?symbols=" .. encoded
  request_json(url, {["User-Agent"]="InkCrypto/0.1"}, function(data, err)
    busy.market = false
    if data then
      market = parse_tickers(data)
      last_market = now_sec()
      local t = C.clock:now()
      updated_text = string.format("%02d:%02d", tonumber(t.hour) or 0, tonumber(t.minute) or 0)
      status = "Prices updated"
      save_cache()
    else
      status = "Price error: " .. tostring(err)
    end
    pcall(function() C:invalidate() end)
  end)
end

local function refresh_global()
  if busy.global then return end
  busy.global = true
  local headers = {["User-Agent"]="InkCrypto/0.1"}
  local key = read_cg_key()
  if key and key ~= "" then headers["x-cg-demo-api-key"] = key end
  request_json("https://api.coingecko.com/api/v3/global", headers, function(data, err)
    busy.global = false
    if data and type(data.data) == "table" then
      local d = data.data
      global_stats = {
        market_cap = d.total_market_cap and tonumber(d.total_market_cap.usd),
        volume = d.total_volume and tonumber(d.total_volume.usd),
        btc_dominance = d.market_cap_percentage and tonumber(d.market_cap_percentage.btc)
      }
      last_global = now_sec()
      status = "Market stats updated"
      save_cache()
    else
      status = "Global stats unavailable: " .. tostring(err)
    end
    pcall(function() C:invalidate() end)
  end)
end

local function refresh_xmr()
  if busy.xmr then return end
  busy.xmr = true
  local headers = {["User-Agent"]="InkCrypto/0.1"}
  local key = read_cg_key()
  if key and key ~= "" then headers["x-cg-demo-api-key"] = key end
  request_json("https://api.coingecko.com/api/v3/coins/markets?vs_currency=usd&ids=monero&price_change_percentage=24h", headers, function(data, err)
    busy.xmr = false
    local row = data and data[1]
    if row then
      market.XMRUSDT = {
        price = tonumber(row.current_price),
        change = tonumber(row.price_change_percentage_24h),
        high = tonumber(row.high_24h),
        low = tonumber(row.low_24h),
        quote_volume = tonumber(row.total_volume)
      }
      last_xmr = now_sec()
      save_cache()
    else
      status = "XMR unavailable: " .. tostring(err)
    end
    pcall(function() C:invalidate() end)
  end)
end

local function refresh_fng()
  if busy.fng then return end
  busy.fng = true
  request_json("https://api.alternative.me/fng/?limit=1", {["User-Agent"]="InkCrypto/0.1"}, function(data, err)
    busy.fng = false
    local row = data and data.data and data.data[1]
    if row then
      sentiment = {
        value = tonumber(row.value),
        label = tostring(row.value_classification or "Unknown")
      }
      last_fng = now_sec()
      save_cache()
    else
      status = "Sentiment unavailable: " .. tostring(err)
    end
    pcall(function() C:invalidate() end)
  end)
end

local function refresh_all()
  refresh_market()
  local now = now_sec()
  if now - last_global >= APP.metrics_ms / 1000 then refresh_global() end
  if now - last_xmr >= APP.xmr_ms / 1000 then refresh_xmr() end
  if now - last_fng >= APP.fng_ms / 1000 then refresh_fng() end
end

local function draw_header(g)
  draw_text(g, 18, 14, "INKCRYPTO", "large")
  draw_text(g, 342, 20, "USD  |  LIVE", "small")
  g:line(16, 58, 464, 58)
end

local function draw_prices(g)
  draw_text(g, 18, 72, "MARKET WATCH", "medium")
  draw_text(g, 18, 106, "ASSET", "small")
  draw_text(g, 150, 106, "PRICE", "small")
  draw_text(g, 315, 106, "24H", "small")
  g:line(16, 132, 464, 132)
  for i, asset in ipairs(APP.assets) do
    local y = 145 + (i - 1) * 54
    local q = market[asset.symbol] or {}
    draw_text(g, 20, y, asset.name, "medium")
    draw_text(g, 150, y, fmt_price(q.price), "medium")
    draw_text(g, 315, y, fmt_pct(q.change), "small")
    g:line(16, y + 34, 464, y + 34)
  end
end

local function draw_metrics(g)
  g:line(16, 370, 464, 370)
  draw_text(g, 18, 384, "MARKET INDICATORS", "medium")
  draw_text(g, 18, 422, "TOTAL MARKET CAP", "small")
  draw_text(g, 250, 422, fmt_big(global_stats.market_cap), "medium")
  draw_text(g, 18, 462, "24H MARKET VOLUME", "small")
  draw_text(g, 250, 462, fmt_big(global_stats.volume), "medium")
  draw_text(g, 18, 502, "BTC DOMINANCE", "small")
  draw_text(g, 250, 502, global_stats.btc_dominance and string.format("%.1f%%", global_stats.btc_dominance) or "--", "medium")
  g:line(16, 540, 464, 540)
  draw_text(g, 18, 554, "FEAR & GREED", "medium")
  local fng = sentiment.value and tostring(sentiment.value) or "--"
  draw_text(g, 18, 592, fng .. " / 100", "large")
  draw_text(g, 200, 600, sentiment.label or "No reading", "medium")
  g:line(16, 644, 464, 644)
end

local function draw_footer(g)
  draw_text(g, 18, 658, "BTC 24H RANGE", "small")
  local btc = market.BTCUSDT or {}
  draw_text(g, 18, 686, "L " .. fmt_price(btc.low) .. "     H " .. fmt_price(btc.high), "medium")
  g:line(16, 724, 464, 724)
  draw_text(g, 18, 738, "Updated " .. updated_text, "small")
  draw_text(g, 320, 738, "[ REFRESH ]", "medium")
  if status and status ~= "" then draw_text(g, 18, 770, status, "small") end
end

function on_load(c)
  C = c
  local ok, err = pcall(function()
    load_cache()
    C:set_tick(APP.refresh_ms)
    C.net:keep_wifi(5 * 60 * 1000)
    refresh_all()
  end)
  if not ok then status = "Startup: " .. tostring(err) end
end

function on_draw(c, g)
  if not g then return end
  local ok, err = pcall(function()
    g:clear(0)
    draw_header(g)
    draw_prices(g)
    draw_metrics(g)
    draw_footer(g)
  end)
  if not ok then
    pcall(function()
      g:clear(0)
      draw_text(g, 16, 20, "InkCrypto drawing error", "medium")
      draw_text(g, 16, 60, tostring(err), "small")
    end)
  end
end

function on_input(c, ev)
  local ok, err = pcall(function()
    if type(ev) ~= "table" then return end
    -- Tick delivery is handled by the API-2 host while the app is active.
    if ev.type == "tick" then
      refresh_all()
      return
    end
    if ev.type == "pointer" and ev.phase == "up" then
      local x, y = tonumber(ev.x) or 0, tonumber(ev.y) or 0
      if y >= 710 and x >= 280 then
        refresh_all()
      end
    elseif ev.type == "key" and ev.phase ~= "up" and ev.key == "ok" then
      refresh_all()
    end
  end)
  if not ok then status = "Input error: " .. tostring(err) end
  pcall(function() c:invalidate() end)
  return true
end

function on_leave()
  if C and C.net then pcall(function() C.net:keep_wifi(1) end) end
end
