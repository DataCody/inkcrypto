-- One saved interval for the dashboard and the sleep screen.
local M = {default = 60}
local options = {60, 300, 900, 1800, 3600, 0}
local labels = {[60]="AUTO 1 MIN", [300]="AUTO 5 MIN", [900]="AUTO 15 MIN",
  [1800]="AUTO 30 MIN", [3600]="AUTO 1 HOUR", [0]="MANUAL"}

function M.read(saved)
  local sec = tonumber(saved.refresh_sec)
  return labels[sec] and sec or M.default
end

function M.next(sec)
  for i, value in ipairs(options) do
    if sec == value then return options[i % #options + 1] end
  end
  return M.default
end

function M.label(sec)
  return labels[sec]
end

return M
