-- Laps from the replay file (replayfile.unwrapProgress), with the situations of online
-- replays: a car that first appears in the pits and is then teleported to the grid.
--   luajit tests/test_unwrap.lua
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path
local ffi = require('ffi')
local RF = require('src/replayfile')

local L = 3200            -- track length in metres
local failures = 0

local function run(label, samples, startSample, checks)
  local n = #samples
  local raw, out = ffi.new('float[?]', n), ffi.new('double[?]', n)
  for k = 1, n do raw[k - 1] = samples[k] end
  RF.unwrapProgress(raw, n, out, nil, L, 250, startSample)
  local ok = true
  for _, c in ipairs(checks) do
    local got = out[c[1]]
    if math.abs(got - c[2]) > 1e-3 then
      ok = false
      print(string.format('  sample %d: %.3f, expected %.3f', c[1], got, c[2]))
    end
  end
  if not ok then failures = failures + 1 end
  print(string.format('%-60s %s', label, ok and 'OK' or 'WRONG'))
end

-- samples: 0-4 in the pits at 0.60, 5-9 teleported to the grid at 0.98, start at 10,
-- then driving over the line and on through the lap
local pitsThenGrid = { 0.60, 0.60, 0.60, 0.60, 0.60, 0.98, 0.98, 0.98, 0.98, 0.98,
  0.981, 0.99, 0.995, 0.002, 0.01, 0.5, 0.9, 0.99, 0.01 }
run('pits -> grid -> start: on the grid before the line', pitsThenGrid, 10,
  { { 5, -0.02 }, { 9, -0.02 }, { 12, -0.005 }, { 13, 0.002 }, { 15, 0.5 }, { 18, 1.01 } })

-- a car that is on the grid from its first sample (the normal case)
run('grid from the first sample', { 0.97, 0.97, 0.97, 0.975, 0.99, 0.01, 0.4 }, 2,
  { { 0, -0.03 }, { 4, -0.01 }, { 5, 0.01 }, { 6, 0.4 } })

-- after the start a teleport back to the pits does not change the lap
run('teleport to the pits after the start', { 0.97, 0.97, 0.99, 0.05, 0.4, 0.92, 0.93 }, 1,
  { { 4, 0.4 }, { 5, 0.92 }, { 6, 0.93 } })

-- without a start sample: grid rule at the first sample only (old behaviour)
run('no start sample', { 0.98, 0.99, 0.01, 0.5 }, nil, { { 0, -0.02 }, { 2, 0.01 }, { 3, 0.5 } })

print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
