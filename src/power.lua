-- Battery readings are optional on some hosts. Never persist an override to prefs.
local M = {}

function M.read(c)
  local ok, b = pcall(function() return c.device:battery() end)
  if not ok or type(b) ~= "table" then return nil end
  local n = tonumber(b.percent)
  if n and n >= 0 and n <= 100 then
    return {percent = math.floor(n), charging = b.charging == true or b.charging == 1}
  end
end

function M.interval(requested, battery)
  if requested == 0 or not battery or battery.charging then return requested end
  if battery.percent < 10 then return 0 end
  if battery.percent < 20 then return math.max(requested, 1800) end
  return requested
end

return M
