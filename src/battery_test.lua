-- Optional device-only measurement. A marker enables one continuous run per AUTO
-- interval. Sample only on existing lock wakes, never schedule measurement wakes.
local M = {}
local DAY = 24 * 3600
local ACTIVE = "battery-active.json"

local function enabled(c)
  local raw = c.storage:read("battery-test.txt")
  return type(raw) == "string" and raw:match("^%s*on%s*$")
end

local function read(c, name)
  local raw = c.storage:read(name)
  if raw then return c.json:decode(raw) end
end

local function write(c, name, data)
  c.storage:write(name, c.json:encode(data))
end

-- Unlocking invalidates an unfinished run, but keeps completed measurements.
function M.interrupt(c)
  if not enabled(c) then return end
  local run = read(c, ACTIVE)
  if run and run.start then
    write(c, "battery-interrupted.json", run)
    write(c, ACTIVE, {})
  end
end

function M.sample(c, now, battery, requested, effective)
  if not enabled(c) then return end
  if not battery or battery.charging or requested == 0 or requested ~= effective or now <= 0 then
    return M.interrupt(c)
  end
  local result = "battery-" .. requested .. ".json"
  if c.storage:read(result) then return end
  local run = read(c, ACTIVE) or {}
  if run.interval_sec ~= requested or now < run.last or now - run.last > requested * 2 + 60 then
    if run.start then write(c, "battery-interrupted.json", run) end
    run = {interval_sec = requested, start = now, start_pct = battery.percent,
      samples = 0, max_gap_sec = 0, no_net = 0, last = now}
  end
  run.max_gap_sec = math.max(run.max_gap_sec, now - run.last)
  run.last, run.end_pct = now, battery.percent
  run.elapsed_sec = now - run.start
  run.drop_pp = run.start_pct - battery.percent
  run.samples = run.samples + 1
  if not c.net then run.no_net = run.no_net + 1 end
  if run.elapsed_sec >= DAY then
    write(c, result, run)
    write(c, ACTIVE, {})
  else
    write(c, ACTIVE, run)
  end
end

return M
