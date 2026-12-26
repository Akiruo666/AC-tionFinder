-- Race or not from the start of the field (for renamed replays): the share of the cars that
-- start from standstill within 8 s of the first one. Two real races (a v16 replay and the v2
-- test data of tests/make_v2_fixture.py), the v2 race with the cars leaving 36 s apart (like
-- practice), and the v2 race from minute 9 on (everyone already driving: not known).
--   luajit tests/test_start_spread.lua <v16 race replay> <v2 fixture folder>
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path
local ffi = require('ffi')
local RF = require('src/replayfile')
-- v16
local f = io.open(arg[1], 'rb'); local data = f:read('*a'); f:close()
local info = assert(RF.readHeader(data))
local pos = RF.readPositions(data, info, 3)
local share, n, st = RF.startSpread(pos, 3 * info.intervalMs / 1000, 15, 8)
print(string.format('v16 trackhill: %.2f of %d cars start within 8 s, starters %d', share, n, st))
-- v2 fixture, every 3rd 30 ms sample (90 ms)
local fx = arg[2]
local cars, count = {}, math.huge
for line in io.lines(fx .. '/info.txt') do
  local idx, has = line:match('^(%d+)|.-|.-|(%d)$')
  if has == '1' then
    local h = io.open(fx .. '/car' .. idx .. '.bin', 'rb'); local d = h:read('*a'); h:close()
    local a = ffi.new('float[?]', #d / 4); ffi.copy(a, d, #d)
    cars[tonumber(idx)] = { a = a, n = #d / 12 }
    count = math.min(count, math.floor(#d / 12 / 3))
  end
end
local function build(shift, skip)
  local p = { count = count, cars = {} }
  local i = 0
  for idx, c in pairs(cars) do
    local off = shift and math.floor(i * 400) or 0    -- practice: car i leaves 36 s * i later
    local x, y, z = ffi.new('float[?]', count), ffi.new('float[?]', count), ffi.new('float[?]', count)
    for k = 0, count - 1 do
      local src = (math.max(0, k - off) + (skip or 0)) * 3
      if src >= c.n then src = c.n - 1 end
      x[k], y[k], z[k] = c.a[src * 3], c.a[src * 3 + 1], c.a[src * 3 + 2]
    end
    p.cars[idx] = { x = x, y = y, z = z }
    i = i + 1
  end
  return p
end
share, n, st = RF.startSpread(build(false), 0.09, 15, 8)
print(string.format('v2 knockhill: %.2f of %d cars start within 8 s, starters %d', share, n, st))
share, n, st = RF.startSpread(build(true), 0.09, 15, 8)
print(string.format('v2 knockhill, cars leaving 36 s apart (fake practice): %.2f of %d cars, starters %d', share, n, st))
share, n, st = RF.startSpread(build(false, 6000), 0.09, 15, 8)
print(string.format('v2 knockhill from 9 min on (everyone already driving): %.2f of %d cars, starters %d', share, n, st))

local failures = 0
local function expect(label, got, want)
  print(string.format('%-60s %s', label, got == want and 'OK' or 'WRONG'))
  if got ~= want then failures = failures + 1 end
end
local function kind(p, sampleS)
  local share, _, starters = RF.startSpread(p, sampleS, 15, 8)
  if starters < 3 then return 'unknown' end
  return share >= 0.7 and 'race' or 'not a race'
end
expect('v16 race: race', kind(pos, 3 * info.intervalMs / 1000), 'race')
expect('v2 race: race', kind(build(false), 0.09), 'race')
expect('v2, cars leaving 36 s apart: not a race', kind(build(true), 0.09), 'not a race')
expect('v2 from minute 9 (already driving): unknown', kind(build(false, 6000), 0.09), 'unknown')
print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
