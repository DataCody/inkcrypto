-- Price age measures elapsed time since a successful ticker response.
local M = {}

local function age_text(seconds)
  if seconds < 60 then return "<1 min" end
  local minutes = math.floor(seconds / 60)
  if minutes < 60 then return minutes .. " min" end
  return math.floor(minutes / 60) .. "h " .. minutes % 60 .. "m"
end

function M.line(market, now, status)
  local last = tonumber(market.last_ok) or 0
  local age = last > 0 and now >= last and now - last or nil
  local stamp = market.stamp or "--:--"
  local short = stamp:match("%d%d:%d%d$") or "--:--"
  local interval = status.interval
  if interval == 0 and status.requested > 0 then
    return "Low battery - Auto paused | " .. short
  end

  -- Allow one minute of scheduling jitter, but report an actual failure immediately.
  local limited = interval > status.requested
  local offline = interval > 0 and status.offline
  local overdue = interval > 0 and age and age >= interval + 60
  if offline or status.failed or overdue then
    if limited then
      local message = offline and "Offline" or "Update failed"
      if age then message = (offline and "Offline " or "Prices ") .. age_text(age) .. " old" end
      return message .. " | Auto 30 min"
    end
    local prefix = offline and "Offline" or "Price update failed"
    if not market.stamp and not age then return prefix .. " | No prices yet" end
    if not age then return prefix .. " | Last " .. short end
    return (offline and "Offline | Prices " or "Prices ") .. age_text(age) .. " old | " .. short
  end
  if limited then return "Low battery - Auto 30 min | " .. short end
  if status.warning then return "Prices " .. short .. " | " .. status.warning end
  return "Refreshed at " .. stamp
end

return M
