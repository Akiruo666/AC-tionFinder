-- Overtakes, battles and stunts (src/actions.lua) against AC Overtake Finder on the test replay,
-- with the same progress (tests/make_actions_fixture.py writes it and Overtake Finder's results),
-- and stunts on made-up car data (the test replay has none), like Overtake Finder's test_actions.py.
--   python tests/make_actions_fixture.py <OvertakeFinder> <replay> <fixture folder>
--   luajit tests/test_actions.lua <fixture folder> <replay>
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path
local ffi = require('ffi')
local RF = require('src/replayfile')
local A = require('src/actions')
local fixture, replayPath = assert(arg[1]), assert(arg[2])
local failures = 0
local function check(label, ok, info)
  print(string.format('%-62s %s%s', label, ok and 'OK' or 'WRONG', info and ('  ' .. tostring(info)) or ''))
  if not ok then failures = failures + 1 end
end

-- replay: speed, brake, dirt, wheels in the air, tilt (every 3rd frame). A new-format replay
-- (CSP 0.3.2) cannot be read here: then the positions come from the v2 test data of
-- tests/make_v2_fixture.py (third argument), without speed, dirt, wheel load or tilt.
local f = io.open(replayPath, 'rb'); local data = f:read('*a'); f:close()
local info = assert(RF.readHeader(data))
local pos
if info.v2 then
  local v2 = assert(arg[3], 'a v2 replay needs the v2 fixture folder as third argument')
  pos = { cars = {} }
  for idx in io.lines(v2 .. '/info.txt') do
    local i, has = idx:match('^(%d+)|.-|.-|(%d)$')
    if has == '1' then
      local h = io.open(v2 .. '/car' .. i .. '.bin', 'rb'); local d = h:read('*a'); h:close()
      local all = ffi.new('float[?]', #d / 4); ffi.copy(all, d, #d)
      local n = math.floor(#d / 12 / 3) + 1
      local c = { x = ffi.new('float[?]', n), y = ffi.new('float[?]', n), z = ffi.new('float[?]', n) }
      for k = 0, n - 1 do
        local src = math.min(#d / 12 - 1, k * 3)
        c.x[k], c.y[k], c.z[k] = all[src * 3], all[src * 3 + 1], all[src * 3 + 2]
      end
      pos.cars[tonumber(i)] = c
    end
  end
else
  pos = RF.readPositions(data, info, 3)
end
-- progress (metres, the track model of Overtake Finder without a racing line: no lap multiple)
local lines = {}
for l in io.lines(fixture .. '/progress.txt') do lines[#lines + 1] = l end
local count, step, intervalMs = lines[1]:match('^(%d+) (%d+) ([%d.]+)')
local v2mode = info.v2
count, step, intervalMs = tonumber(count), tonumber(step), tonumber(intervalMs)
local sampleS = step * intervalMs / 1000
local L = 1e7            -- "lap length" so large that every progress difference is on the same lap
local ctx = { count = count, sampleS = sampleS, lengthM = L, cars = {} }
for n = 2, #lines do
  local idx, rest = lines[n]:match('^(%d+) (.*)$')
  idx = tonumber(idx)
  local prog = ffi.new('double[?]', count)
  local k = 0
  for v in rest:gmatch('%S+') do prog[k] = tonumber(v) / L; k = k + 1 end
  local c = pos.cars[idx]
  ctx.cars[idx] = { prog = prog, x = c.x, y = c.y, z = c.z, speed = c.speed, brake = c.brake, dirt = c.dirt,
    air = c.air, tilt = c.tilt, breaks = RF.findBreaks(c, count, sampleS) }
end
pos.count = count
ctx.startSample = RF.findStart(pos, sampleS, 15)

-- what Overtake Finder found
local expOver, expBattles, expStart = {}, {}, nil
for l in io.lines(fixture .. '/expected.txt') do
  local t, a, b = l:match('^overtake ([%d.]+) (%d+) (%d+)')
  if t then expOver[#expOver + 1] = { time = tonumber(t), over = tonumber(a), passed = tonumber(b) } end
  local s0, s1, why = l:match('^start ([%d.]+) ([%d.]+) (.+)$')
  if s0 then expStart = { tonumber(s0), tonumber(s1), why } end
  local kind, b0, b1, cars = l:match('^(%a+) ([%d.]+) ([%d.]+) ([%d,]+)$')
  if kind == 'battle' or kind == 'group' then
    expBattles[#expBattles + 1] = { kind = kind == 'battle' and 'duel' or 'train', t0 = tonumber(b0), t1 = tonumber(b1), cars = cars }
  end
end

local t0 = os.clock()
local res = A.findAll(ctx)
local secs = os.clock() - t0
print(string.format('%d cars, %d samples: %d overtakes, %d battles, %d stunts in %.2f s', #lines - 1, count,
  #res.overtakes, #res.battles, #res.stunts, secs))

-- overtakes: the same passes at the same moments (the same samples as Overtake Finder)
local matched = 0
for _, e in ipairs(expOver) do
  for _, o in ipairs(res.overtakes) do
    if o.over == e.over and o.passed == e.passed and math.abs(o.time - e.time) <= sampleS + 0.01 then matched = matched + 1 break end
  end
end
check('overtakes: the same as Overtake Finder', matched == #expOver and #res.overtakes == #expOver,
  string.format('%d of %d found, %d in total', matched, #expOver, #res.overtakes))
for _, o in ipairs(res.overtakes) do
  print(string.format('  %6.2f  %d passes %d  score %5.1f  %s', o.time, o.over, o.passed, o.score or -1, table.concat(o.flags, ', ')))
end

-- start and battles
local start = res.battles[1]
check('start: from the start of the field until it broke up', start and start.kind == 'start'
  and math.abs(start.time - expStart[1]) <= 0.1 and math.abs(start.endTime - expStart[2]) <= 0.1 and start.why == expStart[3],
  start and string.format('%.2f-%.2f %s (Overtake Finder %.2f-%.2f %s)', start.time, start.endTime, start.why,
    expStart[1], expStart[2], expStart[3]))
local function carsOf(b)
  local t = {}
  for i, c in ipairs(b.cars) do t[i] = c end
  table.sort(t)
  return table.concat(t, ',')
end
local found = 0
for _, e in ipairs(expBattles) do
  local hit = nil
  for _, b in ipairs(res.battles) do
    if b.kind == e.kind and carsOf(b) == e.cars and math.abs(b.time - e.t0) <= 1 and math.abs(b.endTime - e.t1) <= 1 then hit = b end
  end
  print(string.format('  %-5s %7.2f-%7.2f cars %-6s  %s', e.kind, e.t0, e.t1, e.cars,
    hit and string.format('found %.2f-%.2f score %.1f', hit.time, hit.endTime, hit.score) or 'NOT FOUND'))
  if hit then found = found + 1 end
end
print('  found by the app:')
for _, b in ipairs(res.battles) do
  print(string.format('    %-5s %7.2f-%7.2f cars %-8s close %.1fs side %.1fs score %.1f  %s', b.kind, b.time, b.endTime,
    carsOf(b), b.closeS or 0, b.sideS or 0, b.score or 0, table.concat(b.flags, ', ')))
end
check('battles: duels and trains like Overtake Finder (start and end within 1 s)', found == #expBattles,
  string.format('%d of %d', found, #expBattles))
check('stunts: none in this replay (like Overtake Finder)', #res.stunts == 0, #res.stunts)

-- stunts on made-up data: a jump, two wheels, on its side, on its roof
local N, DT = 400, 0.09
local function fakeCar(speed)
  local c = { prog = ffi.new('double[?]', N), x = ffi.new('float[?]', N), y = ffi.new('float[?]', N), z = ffi.new('float[?]', N),
    speed = ffi.new('float[?]', N), brake = ffi.new('uint8_t[?]', N), dirt = ffi.new('uint8_t[?]', N),
    air = ffi.new('uint8_t[?]', N), tilt = ffi.new('uint8_t[?]', N), breaks = {} }
  for k = 0, N - 1 do
    c.x[k] = speed / 3.6 * DT * k
    c.speed[k] = speed
    c.prog[k] = c.x[k] / 5000
  end
  return c
end
local jump, two, side, roof = fakeCar(120), fakeCar(80), fakeCar(60), fakeCar(60)
for k = 100, 105 do jump.air[k] = 15; jump.y[k] = 1.5 end                -- 0.54 s in the air, 1.5 m high
for k = 100, 110 do two.air[k] = 5; two.tilt[k] = 25 end                 -- left wheels up, 25 degrees, 1 s
for k = 100, 115 do side.tilt[k] = 85 end                                -- on its side 1.4 s
for k = 100, 120 do roof.tilt[k] = k < 105 and 90 or 170 end             -- on its roof
for k = 121, N - 1 do roof.speed[k] = 0 end                         -- it stays there
local sctx = { count = N, sampleS = DT, lengthM = 5000, cars = { [0] = jump, [1] = two, [2] = side, [3] = roof } }
local st = A.findStunts(sctx)
local kinds = {}
for _, s in ipairs(st) do kinds[#kinds + 1] = s.kind .. ':' .. s.car end
table.sort(kinds)
check('made-up stunts: jump, two wheels, on its side, on its roof', table.concat(kinds, ' ') == 'jump:0 roof:3 side:2 two wheels:1',
  table.concat(kinds, ' '))
for _, s in ipairs(st) do
  if s.kind == 'jump' then
    check('jump: 0.54 s in the air, 1.5 m high, score 20*air + 0.5*dist + 5*height',
      math.abs(s.airS - 0.54) < 0.01 and math.abs(s.height - 1.5) < 0.01
      and math.abs(s.score - (20 * s.airS + 0.5 * s.distance + 5 * s.height)) < 1e-6,
      string.format('%.2f s, %.2f m, %.1f m far, score %.1f', s.airS, s.height, s.distance, s.score))
  elseif s.kind == 'roof' then
    check('roof: stayed down (no speed after it)', s.flags[1] == 'stayed down', s.flags[1])
  elseif s.kind == 'side' then
    check('side: back on its wheels', s.flags[1] == 'back on its wheels', s.flags[1])
  end
end
-- too little: a jump of 0.1 s, two wheels leaning only 8 degrees (a normal corner)
local small, corner = fakeCar(120), fakeCar(80)
small.air[100] = 15
for k = 100, 110 do corner.air[k] = 10; corner.tilt[k] = 8 end
check('not a stunt: 0.09 s in the air, an inner wheel up in a corner (8 degrees)',
  #A.findStunts({ count = N, sampleS = DT, lengthM = 5000, cars = { [0] = small, [1] = corner } }) == 0)

print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
