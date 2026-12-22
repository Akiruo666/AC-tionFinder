-- Sector times and their F1 colours (src/sectorcalc.lua).
--   luajit tests/test_sectors.lua
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path
local ffi = require('ffi')
local SC = require('src/sectorcalc')
local failures = 0
local function check(label, ok, detail)
  if not ok then failures = failures + 1 end
  print(string.format('%-55s %s%s', label, ok and 'OK' or 'WRONG', detail and ('  ' .. detail) or ''))
end

-- 1. The user's example: 2 cars, 2 sectors, a lap of about a minute.
--    Lap 1: car 1 30 / 30, car 2 31 / 29. Lap 2: car 1 30 / 28, car 2 31 / 29.
local events = {
  { car = 1, k = 1, s = 30, at = 30 }, { car = 2, k = 1, s = 31, at = 31 },
  { car = 1, k = 2, s = 30, at = 60 }, { car = 2, k = 2, s = 29, at = 60.5 },
  { car = 1, k = 1, s = 30, at = 90 }, { car = 2, k = 1, s = 31, at = 91.5 },
  { car = 1, k = 2, s = 28, at = 118 }, { car = 2, k = 2, s = 29, at = 120.5 },
}
SC.assignColours(events)
local expected = { 'purple', 'green', 'purple', 'purple', 'purple', 'green', 'purple', 'green' }
local got = {}
for i, e in ipairs(events) do got[i] = e.colour end
check("user's example (purple/green/yellow)", table.concat(got, ' ') == table.concat(expected, ' '),
  table.concat(got, ' '))
-- the 29.5 variant: faster than his own 30, slower than car 2's 29 -> green
local s = SC.newColourState()
SC.colourFor(s, 1, 2, 30); SC.colourFor(s, 2, 2, 29)
check('29.5 after own 30 and another 29 -> green', SC.colourFor(s, 1, 2, 29.5) == 'green')
check('31 after own 29.5 -> yellow', SC.colourFor(s, 1, 2, 31) == 'yellow')

-- 2. Crossings: 3 sectors at 0, 0.35, 0.7 of a lap; laps of 90 s at constant speed, start at 10 s
local splits = { 0, 0.35, 0.7 }
local sampleS, count = 0.09, 3000
local prog = ffi.new('double[?]', count)
for k = 0, count - 1 do prog[k] = (k * sampleS - 10) / 90 end
local cr = SC.splitCrossings(prog, count, sampleS, splits)
local a, b = SC.sectorSpan(cr, 0, 2, 3)
check('sector 2 of lap 1: 31.5 s, from 41.5 to 73.0',
  a and math.abs(a - 41.5) < 0.001 and math.abs(b - a - 31.5) < 0.001, a and string.format('%.3f -> %.3f', a, b))
local a3, b3 = SC.sectorSpan(cr, 1, 3, 3)
check('last sector of lap 2 ends at the line: 27.0 s', a3 and math.abs(b3 - a3 - 27) < 0.001)
check('lap 1 starts at 10.0 s', cr[0] and math.abs(cr[0][1] - 10) < 0.001)

-- 3. The finish line is not at the zero of the AI line (the user's track: a fake first sector
--    of 0.065 s appeared). Lines 0.02, 0.40, 0.70 -> 3 sectors of 0.38, 0.30, 0.32 laps; lines
--    0.98, 1.30, 1.65 (finish line just before the zero) -> 0.32, 0.35, 0.33 laps. 90 s laps.
for _, case in ipairs({ { { 0.02, 0.40, 0.70 }, { 0.38, 0.30, 0.32 } }, { { 0.98, 1.30, 1.65 }, { 0.32, 0.35, 0.33 } } }) do
  local sp, lens = case[1], case[2]
  local crs = SC.splitCrossings(prog, count, sampleS, sp)
  local ok, got = true, {}
  for k = 1, 3 do
    local a2, b2 = SC.sectorSpan(crs, 0, k, 3)
    got[k] = a2 and string.format('%.3f', b2 - a2) or 'nil'
    if not a2 or math.abs((b2 - a2) - lens[k] * 90) > 0.001 then ok = false end
  end
  check(string.format('lines %s: sectors %s s', table.concat(sp, '/'), table.concat(got, ' ')), ok)
end

print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
