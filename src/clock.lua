-- clock.lua
-- Helpers on the table returned by the device's clock:now(); pure functions.

local M = {}

-- "HH:MM".
function M.hm(t)
  return string.format("%02d:%02d", tonumber(t.hour) or 0, tonumber(t.minute) or 0)
end

-- "YYYY-MM-DD HH:MM"; just "HH:MM" if the clock has no date fields.
function M.stamp(t)
  local y, m, d = tonumber(t.year), tonumber(t.month), tonumber(t.day)
  if y and m and d then return string.format("%04d-%02d-%02d %s", y, m, d, M.hm(t)) end
  return M.hm(t)
end

-- Local time zone offset in seconds, from the difference between the local time of day and
-- the UTC time of day of the same instant; 0 when the clock has no epoch.
function M.utc_offset(t)
  if type(t) ~= "table" or not tonumber(t.epoch_sec) then return 0 end
  local local_min = (tonumber(t.hour) or 0) * 60 + (tonumber(t.minute) or 0)
  local utc_min = math.floor(t.epoch_sec / 60) % 1440
  local diff = (local_min - utc_min) % 1440
  if diff > 720 then diff = diff - 1440 end
  return diff * 60
end

return M
