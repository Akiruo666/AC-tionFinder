-- Time gaps (src/timing.lua): car B drives exactly 1.5 s behind car A on the same speed
-- profile (braking and accelerating), so the gap must be 1.5 s everywhere, both from the
-- live history and from replay-file arrays.
--   luajit tests/test_timing.lua
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path
local ffi = require('ffi')
local Timing = require('src/timing')

-- progress (laps) of a car at time t: a lap of 90 s with slow corners and fast straights
local function progressAt(t)
  if t < 0 then return -0.01 end
  return t / 90 + 0.02 * math.sin(t / 90 * 2 * math.pi * 6)   -- speed varies 6 times a lap
end

local failures = 0
local function check(label, got, expected, tol)
  local ok = got ~= nil and math.abs(got - expected) <= tol
  if not ok then failures = failures + 1 end
  print(string.format('%-55s %s (expected %.3f) %s', label, got and string.format('%.3f', got) or 'nil', expected,
    ok and 'OK' or 'WRONG'))
end

-- live history, 10 updates a second
local a = Timing.newHistory(2048)
local t = 0
for _ = 1, 1500 do
  t = t + 0.1
  Timing.push(a, t, progressAt(t))
end
local worst = 0
for _, now in ipairs({ 60, 75.3, 100.05, 120, 149.9 }) do
  local target = progressAt(now - 1.5)          -- where car B is at `now`
  local gap = now - Timing.timeAt(a, target)
  worst = math.max(worst, math.abs(gap - 1.5))
end
check('live history: worst error over 5 moments', 1.5 + worst, 1.5, 0.01)
local none = Timing.timeAt(a, -5) == nil
if not none then failures = failures + 1 end
print(string.format('%-55s %s', 'live history: target older than the history -> nil', none and 'OK' or 'WRONG'))

-- the same from a replay-file array, a sample every 0.09 s
local sampleS, count = 0.09, 2000
local prog = ffi.new('double[?]', count)
for k = 0, count - 1 do prog[k] = progressAt(k * sampleS) end
prog[0], prog[1] = 0 / 0, 0 / 0                 -- car not on track yet
worst = 0
for _, now in ipairs({ 30, 61.2, 90, 150.3 }) do
  local kNow = now / sampleS
  local gap = now - Timing.timeAtArray(prog, count, sampleS, kNow, progressAt(now - 1.5))
  worst = math.max(worst, math.abs(gap - 1.5))
end
check('replay file: worst error over 4 moments', 1.5 + worst, 1.5, 0.01)
check('replay file: a lap behind (gap ~90 s)', 150 - Timing.timeAtArray(prog, count, sampleS, 150 / sampleS,
  progressAt(150 - 90)), 90, 0.05)

print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
