-- news.lua
-- Headlines from an RSS feed (CoinDesk): parsing, ASCII clean-up and time formatting.
-- Pure functions, no host access.

local M = {}

M.COUNT = 3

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
function M.clean(s)
  s = s:gsub("^%s*<!%[CDATA%[(.-)%]%]>%s*$", "%1")
  s = s:gsub("&#[xX](%x+);", function(h) local c = tonumber(h, 16); return PUNCT_CODES[c] or (c < 128 and string.char(c) or "?") end)
  s = s:gsub("&#(%d+);", function(n) local c = tonumber(n); return PUNCT_CODES[c] or (c < 128 and string.char(c) or "?") end)
  s = s:gsub("&(%a+);", function(name) return NAMED[name] end)
  s = s:gsub("\226\128([\147\148\152\153\156\157\166])", function(b)
    return PUNCT_CODES[({["\147"] = 8211, ["\148"] = 8212, ["\152"] = 8216, ["\153"] = 8217, ["\156"] = 8220, ["\157"] = 8221, ["\166"] = 8230})[b]]
  end)
  s = s:gsub("\194\160", " ")
  s = s:gsub("[\194-\244][\128-\191]*", "?")
  s = s:gsub("%s+", " ")
  return (s:gsub("^ ", ""):gsub(" $", ""))
end

-- First `count` items of an RSS document as {{title = "...", epoch = n or nil}, ...};
-- nil when none could be read. The channel's own <title> is outside any <item>.
function M.parse_rss(body, count)
  if type(body) ~= "string" then return nil end
  local items = {}
  for item in body:gmatch("<item[%s>](.-)</item>") do
    local title = item:match("<title>(.-)</title>")
    if title then
      title = M.clean(title)
      if title ~= "" then
        items[#items + 1] = {title = title, epoch = M.parse_date(item:match("<pubDate>(.-)</pubDate>"))}
      end
    end
    if #items >= (count or M.COUNT) then break end
  end
  if #items == 0 then return nil end
  return items
end

return M
