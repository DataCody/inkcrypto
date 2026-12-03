-- news.lua
-- Headlines from an RSS feed (CoinDesk): parsing, quality filter, "today" selection,
-- the ticker's rolling plan, and time formatting. Pure functions, no host access.

local M = {}

-- The feed holds about 25 items; read them all, "today" is picked from them.
M.COUNT = 25
M.MIN_TITLE = 20

-- Categories that mark live blogs (the same story, updated over and over) and paid or
-- non-news content. Compared in lower case.
local BLOCKED_CATEGORIES = {}
for _, name in ipairs({
  "live news", "live_news", "sponsored", "sponsored content", "paid post", "press release", "press releases",
  "advertorial", "opinion", "podcast", "podcasts", "video", "videos",
}) do BLOCKED_CATEGORIES[name] = true end

local MONTHS = {Jan = 1, Feb = 2, Mar = 3, Apr = 4, May = 5, Jun = 6, Jul = 7, Aug = 8, Sep = 9, Oct = 10, Nov = 11, Dec = 12}

-- The device font has no typographic punctuation, so it is mapped to ASCII.
local PUNCT_CODES = {
  [160] = " ", [8211] = "-", [8212] = "-", [8216] = "'", [8217] = "'", [8220] = '"', [8221] = '"', [8230] = "...",
}
local NAMED = {amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " "}

-- Days since 1970-01-01 of a proleptic Gregorian date.
local function days_from_civil(y, m, d)
  if m <= 2 then y = y - 1 end
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local mp = (m + 9) % 12
  local doy = math.floor((153 * mp + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end

-- Inverse of days_from_civil: year, month, day.
local function civil_from_days(z)
  z = z + 719468
  local era = math.floor(z / 146097)
  local doe = z - era * 146097
  local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
  local y = yoe + era * 400
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local d = doy - math.floor((153 * mp + 2) / 5) + 1
  local m = mp < 10 and mp + 3 or mp - 9
  if m <= 2 then y = y + 1 end
  return y, m, d
end

-- "Thu, 03 Dec 2026 12:10:56 +0000" -> epoch seconds; nil when it does not parse.
function M.parse_date(s)
  if type(s) ~= "string" then return nil end
  local d, mon, y, hh, mm, ss, sign, oh, om =
    s:match("(%d+)%s+(%a+)%s+(%d+)%s+(%d+):(%d+):?(%d*)%s*([%+%-]?)(%d?%d?)(%d?%d?)")
  local month = MONTHS[mon or ""]
  if not month then return nil end
  local epoch = days_from_civil(tonumber(y), month, tonumber(d)) * 86400
    + tonumber(hh) * 3600 + tonumber(mm) * 60 + (tonumber(ss) or 0)
  local offset = (tonumber(oh) or 0) * 3600 + (tonumber(om) or 0) * 60
  if sign == "-" then epoch = epoch + offset elseif sign == "+" then epoch = epoch - offset end
  return epoch
end

-- "MM-DD HH:MM" of `epoch` shifted by `offset_sec` from UTC.
function M.format_time(epoch, offset_sec)
  local t = math.floor(tonumber(epoch) + (tonumber(offset_sec) or 0))
  local days = math.floor(t / 86400)
  local rest = t - days * 86400
  local _, m, d = civil_from_days(days)
  return string.format("%02d-%02d %02d:%02d", m, d, math.floor(rest / 3600), math.floor(rest % 3600 / 60))
end

-- Decode entities and reduce everything outside ASCII to a printable equivalent.
-- `html`: the text may carry markup, which is removed (summaries; titles are plain text).
function M.clean(s, html)
  s = s:gsub("^%s*<!%[CDATA%[(.-)%]%]>%s*$", "%1")
  s = s:gsub("&#[xX](%x+);", function(h) local c = tonumber(h, 16); return PUNCT_CODES[c] or (c < 128 and string.char(c) or "?") end)
  s = s:gsub("&#(%d+);", function(n) local c = tonumber(n); return PUNCT_CODES[c] or (c < 128 and string.char(c) or "?") end)
  s = s:gsub("&(%a+);", function(name) return NAMED[name] end)
  if html then s = s:gsub("<[^>]*>", " ") end
  s = s:gsub("\226\128([\147\148\152\153\156\157\166])", function(b)
    return PUNCT_CODES[({["\147"] = 8211, ["\148"] = 8212, ["\152"] = 8216, ["\153"] = 8217, ["\156"] = 8220, ["\157"] = 8221, ["\166"] = 8230})[b]]
  end)
  s = s:gsub("\194\160", " ")
  s = s:gsub("[\194-\244][\128-\191]*", "?")
  s = s:gsub("%s+", " ")
  return (s:gsub("^ ", ""):gsub(" $", ""))
end

-- Letters and digits of `title`, lower case, first 40: two items sharing it are the same story.
local function dedupe_key(title)
  return (title:lower():gsub("[^%w]", ""):sub(1, 40))
end

-- Items of an RSS document as {{title, epoch (or nil), summary, author, section}, ...}, in
-- feed order (newest first), after the quality filter, at most `count`; nil when none are left.
-- The channel's own <title> is outside any <item>.
function M.parse_rss(body, count)
  if type(body) ~= "string" then return nil end
  local items, seen = {}, {}
  for item in body:gmatch("<item[%s>](.-)</item>") do
    local title = item:match("<title>(.-)</title>")
    title = title and M.clean(title) or ""
    local blocked, section = false, nil
    for raw in item:gmatch("<category>(.-)</category>") do
      local category = M.clean(raw)
      section = section or category
      if BLOCKED_CATEGORIES[category:lower()] then blocked = true end
    end
    local key = dedupe_key(title)
    if not blocked and #title >= M.MIN_TITLE and not seen[key] then
      seen[key] = true
      items[#items + 1] = {
        title = title,
        epoch = M.parse_date(item:match("<pubDate>(.-)</pubDate>")),
        summary = M.clean(item:match("<description>(.-)</description>") or "", true),
        author = M.clean(item:match("<dc:creator>(.-)</dc:creator>") or ""),
        section = section or "",
      }
    end
    if #items >= (count or M.COUNT) then break end
  end
  if #items == 0 then return nil end
  return items
end

-- The items dated today in the local time zone (`offset_sec` from UTC), newest first. When
-- there are none, e.g. just after midnight, the newest three, so the ticker is never empty.
function M.today(items, now_epoch, offset_sec)
  offset_sec = tonumber(offset_sec) or 0
  local day = math.floor((now_epoch + offset_sec) / 86400)
  local list = {}
  for i, item in ipairs(items) do
    if item.epoch and math.floor((item.epoch + offset_sec) / 86400) == day then list[#list + 1] = {item = item, i = i} end
  end
  table.sort(list, function(a, b)
    if a.item.epoch ~= b.item.epoch then return a.item.epoch > b.item.epoch end
    return a.i < b.i
  end)
  local out = {}
  for _, entry in ipairs(list) do out[#out + 1] = entry.item end
  if #out == 0 then
    for i = 1, math.min(3, #items) do out[i] = items[i] end
  end
  return out
end

-- How many headlines belong to today.
function M.count_today(items, now_epoch, offset_sec)
  return #M.today(items, now_epoch, offset_sec)
end

-- How long one ticker page stays on screen: a fixed allowance for the screen update and for the
-- eye to land on the new text, plus the characters at a reading rate that is easy for a glance.
-- 17 characters per second is Netflix's reading-speed limit for children's subtitles (20 for
-- adults); the 0.8 s allowance is an estimate for the e-ink refresh, not a measured value.
M.READ_CPS = 17
M.PAGE_OVERHEAD_SEC = 0.8
M.MIN_PAGE_SEC = 2

function M.page_seconds(text)
  return math.max(M.MIN_PAGE_SEC, M.PAGE_OVERHEAD_SEC + #text / M.READ_CPS)
end

-- Rolling plan for the ticker line. `page_secs[i]` lists how long each one-line page of
-- headline i (newest first) must stay (see page_seconds). The cycle takes the newest headlines
-- whose single pass (all their pages once) adds up to at most `cycle_sec` (at least one, at most
-- `max_items` when given), gives each the same slot of cycle_sec / K, and fills it: a one-page
-- headline stays put; a longer one repeats its pages in whole passes (at least one), and the
-- last page stays on for what is left of the slot.
-- Returns {k = K, steps = {{item, page, sec}, ...}}; the steps repeat from the start.
function M.plan_cycle(page_secs, cycle_sec, max_items)
  local function pass_sec(i)
    local sum = 0
    for _, sec in ipairs(page_secs[i]) do sum = sum + sec end
    return sum
  end
  local k, total = 0, 0
  for i = 1, #page_secs do
    if max_items and i > max_items then break end
    local pass = pass_sec(i)
    if k > 0 and total + pass > cycle_sec then break end
    k, total = i, total + pass
  end
  local steps = {}
  if k == 0 then return {k = 0, steps = steps} end
  local slot = cycle_sec / k
  for i = 1, k do
    local pages = page_secs[i]
    local first, used = #steps + 1, 0
    if #pages <= 1 then
      steps[#steps + 1] = {item = i, page = 1, sec = slot}
      used = slot
    else
      local pass = pass_sec(i)
      for _ = 1, math.max(1, math.floor(slot / pass + 0.5)) do
        for page, sec in ipairs(pages) do
          steps[#steps + 1] = {item = i, page = page, sec = sec}
          used = used + sec
        end
      end
    end
    if used < slot then steps[#steps].sec = steps[#steps].sec + (slot - used) end
  end
  return {k = k, steps = steps}
end

return M
