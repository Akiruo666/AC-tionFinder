-- Lap times from the replay file (replayfile.lapCrossings): a car with known lap times.
--   luajit tests/test_laptimes.lua
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path
local ffi = require('ffi')
local RF = require('src/replayfile')

local laps = { 95.250, 91.870, 92.315, 90.004 }   -- lap times in seconds
local sampleS, start = 0.09, 12.0                -- the car crosses the line first at 12.0 s
local total = start
for _, l in ipairs(laps) do total = total + l end
local count = math.floor((total + 5) / sampleS)
local prog = ffi.new('double[?]', count)
for k = 0, count - 1 do
  local t = k * sampleS
  if t < 3 then
    prog[k] = 0 / 0                               -- not on track yet (gap in the data)
  elseif t < start then
    prog[k] = (t - start) / laps[1]               -- driving towards the line
  else
    local done, rest, n = 0, t - start, 1
    while n <= #laps and rest >= laps[n] do rest = rest - laps[n]; done = done + 1; n = n + 1 end
    prog[k] = done + rest / (laps[n] or laps[#laps]) -- after the last lap it drives on
  end
end

local out = RF.lapCrossings(prog, count, sampleS)
local failures = 0
local function check(label, got, expected)
  local ok = got ~= nil and math.abs(got - expected) < 0.01
  if not ok then failures = failures + 1 end
  print(string.format('%-30s %s (expected %.3f) %s', label, got and string.format('%.3f', got) or 'nil', expected,
    ok and 'OK' or 'WRONG'))
end
check('first time over the line', out[0], start)
for n = 1, #laps do check('lap ' .. n, out[n] - out[n - 1], laps[n]) end
print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
