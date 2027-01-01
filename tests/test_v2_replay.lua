-- A v2 replay (CSP 0.3.2) through the app, with a fake ac.ReplayFile() that gives the positions
-- of the OvertakeFinder reader (which matches CSP's own values to within millimetres), and a fake
-- AI line made from one real lap of a car. Checks that the app reads the replay this way and that
-- its lap times match the lap times the OvertakeFinder reader finds.
--   python tests/make_v2_fixture.py <OvertakeFinder> <replay> <fixture folder>
--   luajit tests/test_v2_replay.lua <fixture folder> <replay> [table|cdata]
-- With cdata (the default) sample() returns a C struct, as CSP's API usually does; 0.30 only
-- accepted a Lua table and found no positions in the game.
local fixture, replayPath = assert(arg[1]), assert(arg[2])
local kind = arg[3] or 'cdata'
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path
local ffi = require('ffi')
ffi.cdef('typedef struct { float x, y, z; } fake_vec3; typedef struct { fake_vec3 position; fake_vec3 velocity; bool connected; } fake_sample;')

-- fixture: positions every 30 ms per car
local cars, names, laps = {}, {}, {}
local fh = assert(io.open(fixture .. '/info.txt'))
fh:read('*l')
for line in fh:lines() do
  local idx, driver, _, has = line:match('^(%d+)|(.-)|(.-)|(%d)$')
  idx = tonumber(idx)
  names[idx] = driver
  if has == '1' then
    local f = assert(io.open(fixture .. '/car' .. idx .. '.bin', 'rb'))
    local data = f:read('*a'); f:close()
    local n = #data / 12
    local arr = ffi.new('float[?]', n * 3)
    ffi.copy(arr, data, #data)
    cars[idx] = { n = n, p = arr }
  end
end
fh:close()
for line in io.lines(fixture .. '/laps.txt') do
  local idx, rest = line:match('^(%d+)%s*(.*)$')
  local list = {}
  for ms in rest:gmatch('%d+') do list[#list + 1] = tonumber(ms) end
  laps[tonumber(idx)] = list
end
local teleports = {}
for line in io.lines(fixture .. '/teleports.txt') do
  local car, t, d, k = line:match('^(%d+) ([%d.]+) ([%d.e+]+) (%d+)$')
  if car then teleports[#teleports + 1] = { type = 'teleport', car = tonumber(car), time = tonumber(t), distance = tonumber(d),
    kind = tonumber(k) } end
end
-- car 15 (12 laps) is not connected from 1000 s on in this fake
local DISC_CAR, DISC_S = 15, 1000
local frames30 = math.huge
for _, c in pairs(cars) do frames30 = math.min(frames30, c.n) end
local duration = (frames30 - 1) * 0.03

local function posAt(c, t)
  local f = t / 0.03
  local k = math.max(0, math.min(c.n - 2, math.floor(f)))
  local w = math.max(0, math.min(1, f - k))
  local a, b = c.p + 3 * k, c.p + 3 * (k + 1)
  return a[0] + (b[0] - a[0]) * w, a[1] + (b[1] - a[1]) * w, a[2] + (b[2] - a[2]) * w
end

-- car 4 jumps 20 s ahead at 600 s (a teleport that skips part of the track, like the user's
-- teleport to the pits in a practice replay): that lap must not count
local SKIP_CAR, SKIP_AT, SKIP_S = 4, 600, 20
local function carPos(i, t)
  if i == SKIP_CAR and t >= SKIP_AT then t = t + SKIP_S end
  return posAt(cars[i], t)
end

-- fake AI line: car 2's path over one lap (from 300 s until it is back within 3 m), indexed in a
-- grid of 4 m cells for a fast nearest-point search
local line, cum = {}, { 0 }
do
  local c = cars[2]
  local t0 = 300
  local sx, sy, sz = posAt(c, t0)
  local t = t0
  repeat
    local x, y, z = posAt(c, t)
    line[#line + 1] = { x, y, z }
    t = t + 0.06
  until (t - t0 > 40 and (x - sx) ^ 2 + (z - sz) ^ 2 < 9) or t - t0 > 200
  for i = 2, #line do
    local a, b = line[i - 1], line[i]
    cum[i] = cum[i - 1] + math.sqrt((b[1] - a[1]) ^ 2 + (b[3] - a[3]) ^ 2)
  end
end
local lineLength = cum[#cum]
local grid = {}
local function cell(x, z) return math.floor(x / 4) .. ':' .. math.floor(z / 4) end
for i, p in ipairs(line) do
  local key = cell(p[1], p[3])
  grid[key] = grid[key] or {}
  table.insert(grid[key], i)
end
local function progressOf(x, z)
  local best, bi = math.huge, nil
  local cx, cz = math.floor(x / 4), math.floor(z / 4)
  for r = 0, 6 do
    for dx = -r, r do
      for dz = -r, r do
        if math.max(math.abs(dx), math.abs(dz)) == r then
          local list = grid[(cx + dx) .. ':' .. (cz + dz)]
          if list then
            for _, i in ipairs(list) do
              local d = (line[i][1] - x) ^ 2 + (line[i][3] - z) ^ 2
              if d < best then best, bi = d, i end
            end
          end
        end
      end
    end
    if bi and r >= 1 then break end
  end
  if not bi then return -1 end
  return cum[bi] / lineLength
end

-- fake game
function vec2(x, y) return setmetatable({ x = x or 0, y = y or 0 }, { __add = function(a, b) return vec2(a.x + b.x, a.y + b.y) end }) end
function vec3(x, y, z)
  return { x = x or 0, y = y or 0, z = z or 0, set = function(self, a, b, c) self.x, self.y, self.z = a, b, c end }
end
function rgbm() return {} end
local sim = { isReplayActive = true, replayFrameMs = 15, replayFrames = math.floor(duration / 0.015),
  replayCurrentFrame = 0, replayPlaybackRate = 1, carsCount = 26, focusedCar = 0, trackLengthM = lineLength }
local sampleCalls = 0
ac = {
  getSim = function() return sim end,
  getCar = function(i)
    local c = cars[i]
    if not c then return { index = i, isActive = false } end
    local x, y, z = carPos(i, sim.replayCurrentFrame * 0.015)
    return { index = i, isActive = true, position = vec3(x, y, z), splinePosition = math.max(0, progressOf(x, z)),
      lapCount = 0, speedKmh = 120 }
  end,
  getDriverName = function(i) return names[i] end,
  getReplayFilename = function() return replayPath end,
  getFolder = function() return '/fake' end,
  FolderID = {},
  INIConfig = { load = function() return nil end },
  hasTrackSpline = function() return true end,
  worldCoordinateToTrackProgress = function(v) return progressOf(v.x, v.z) end,
  focusCar = function() end,
  ReplayFile = function()
    return {
      info = function() return { duration = duration, interval = 15, cars = (function()
        local t = {}
        for i = 0, 25 do t[i + 1] = { driver = names[i] } end
        return t
      end)() } end,
      sample = function(self, i, t)
        sampleCalls = sampleCalls + 1
        local c = cars[i]
        if not c then return nil end
        local x, y, z = carPos(i, t)
        local x2, y2, z2 = carPos(i, t + 0.03)
        local vx, vy, vz = (x2 - x) / 0.03, (y2 - y) / 0.03, (z2 - z) / 0.03
        local on = not (i == DISC_CAR and t >= DISC_S)
        if kind == 'cdata' then
          local s = ffi.new('fake_sample')
          s.position.x, s.position.y, s.position.z, s.connected = x, y, z, on
          s.velocity.x, s.velocity.y, s.velocity.z = vx, vy, vz
          return s
        end
        return { position = vec3(x, y, z), velocity = vec3(vx, vy, vz), connected = on }
      end,
      events = function() return teleports end,
      close = function() end,
    }
  end,
}
io.loadAsync = function(path, cb) local f = io.open(path, 'rb'); local d = f:read('*a'); f:close(); cb(nil, d) end
io.fileExists = function(p) local f = io.open(p, 'rb'); if f then f:close() return true end return false end
local fakeT = 0
os.preciseClock = function() return fakeT end
ui = setmetatable({}, { __index = function() return function() return false end end })
script = {}
dofile('apps/lua/ACtionFinder/ACtionFinder.lua')
local App = script._app

-- run until the laps are ready
local t0 = os.clock()
for _ = 1, 200000 do
  fakeT = fakeT + 0.02
  script.update(0.02)
  if App.lapData.state == 'ready' or App.lapData.state == 'failed' then break end
end
print('sample() returns ' .. kind)
print(string.format('state %s (%s), %d sample() calls, %.1f s', App.lapData.state, tostring(App.lapData.message),
  sampleCalls, os.clock() - t0))

-- overtakes, battles and stunts (0.43): run until ready, report the work time
for _ = 1, 20000 do
  fakeT = fakeT + 0.02
  script.update(0.02)
  if App.actionsData.state == 'ready' or App.actionsData.state == 'failed' then break end
end
print(string.format('actions: %s, %s', App.actionsData.state, tostring(App.actionsData.message)))

-- the tab Actions: draws every list, filters and sorts, a click jumps and follows the car
do
  local function check2(label, ok, info)
    print(string.format('%-60s %s%s', label, ok and 'OK' or 'WRONG', info and ('  ' .. tostring(info)) or ''))
    if not ok then ACTION_FAILURES = (ACTION_FAILURES or 0) + 1 end
  end
  local drawn, clicked, jumps, focused = {}, nil, {}, nil
  ui = setmetatable({
    getCursor = function() return vec2(0, 0) end, setCursor = function() end,
    availableSpaceX = function() return 900 end, availableSpaceY = function() return 400 end,
    textLineHeightWithSpacing = function() return 18 end, measureText = function(t) return vec2(#t * 7, 14) end,
    childWindow = function(id, size, border, fn) fn() end, tabBar = function(id, fn) fn() end,
    tabItem = function(name, fn) fn() end,
    textColored = function(t) drawn[#drawn + 1] = t end, text = function(t) drawn[#drawn + 1] = t end,
    invisibleButton = function(id) return id == clicked end,
    slider = function(label, v) return v, false end,
  }, { __index = function() return function() return false end end })
  local realSet, realFocus = ac.setReplayPosition, ac.focusCar
  ac.setReplayPosition = function(f) jumps[#jumps + 1] = f; sim.replayCurrentFrame = f end
  ac.focusCar = function(i) focused = i end
  local S = App.settings
  local okAll = true
  for _, list in ipairs({ 'overtakes', 'battles', 'stunts' }) do
    S.actList = list
    drawn = {}
    local ok, err = pcall(App.drawActions)
    if not ok then okAll = false; print('  ' .. list .. ': ' .. tostring(err)) end
  end
  check2('tab Actions draws the three lists', okAll)
  S.actList, S.actSort = 'overtakes', 'score'
  local shown = App.filteredActions('overtakes')
  local sorted = true
  for i = 2, #shown do if (shown[i].score or 0) > (shown[i - 1].score or 0) then sorted = false end end
  check2('overtakes sorted by score', #shown > 0 and sorted, #shown .. ' shown')
  S.actOvLapping, S.actOvStart = false, false
  local clean = App.filteredActions('overtakes')
  local okF = true
  for _, o in ipairs(clean) do if o.lapping or o.start then okF = false end end
  check2('filter: without lapping and the start', okF and #clean < #shown, #clean .. ' of ' .. #shown)
  S.actOvLapping, S.actOvStart = true, true
  S.actMinScore = 30
  local high = App.filteredActions('overtakes')
  local okM = true
  for _, o in ipairs(high) do if (o.score or 0) < 30 then okM = false end end
  check2('filter: min score 30', okM and #high < #shown, #high .. ' left')
  S.actMinScore = 0
  -- click the first row: jump 3 s before the pass, follow the overtaker
  S.actSort = 'time'
  local first = App.filteredActions('overtakes')[1]
  clicked = '##actovertakes1'
  pcall(App.drawActions)
  clicked = nil
  local want = math.max(0, (first.sample * App.lapData.sampleS - 3) / App.lapData.sampleS * App.lapData.step)
  check2('click: jumps 3 s before the pass and follows the overtaker', jumps[1] and math.abs(jumps[1] - want) <= 1
    and focused == first.over, string.format('frame %s (want %.0f), car %s (want %d)', tostring(jumps[1]), want,
    tostring(focused), first.over))
  S.actFollowed = true
  sim.focusedCar = first.passed
  local mine = App.filteredActions('overtakes')
  local okC = true
  for _, o in ipairs(mine) do if o.over ~= first.passed and o.passed ~= first.passed then okC = false end end
  check2('filter: only the followed car', okC and #mine > 0, #mine .. ' with car ' .. first.passed)
  S.actFollowed = false
  ac.setReplayPosition, ac.focusCar = realSet, realFocus
  ui = setmetatable({}, { __index = function() return function() return false end end })
end

-- lap times of the app (all laps, line crossings of the fake AI line) against the reader's
local failures = (App.lapData.state == 'ready') and 0 or 1
local endS = duration
local compared, worst = 0, 0
for idx, list in pairs(laps) do
  local cr = App.lapData.crossings[idx]
  if cr and #list > 2 then
    local mine = {}
    local n = 1
    while cr[n] do
      if cr[n - 1] and cr[n] - cr[n - 1] > 10 and not App.brokenBetween(idx, cr[n - 1], cr[n]) then
        mine[#mine + 1] = cr[n] - cr[n - 1]
      end
      n = n + 1
    end
    -- best laps: the app's line (start of the fake AI line) is not the real finish line, so a
    -- single lap is measured over a shifted stretch; the best lap stays within about a second
    local bestMine, bestTheirs = math.huge, math.huge
    for _, v in ipairs(mine) do bestMine = math.min(bestMine, v) end
    for _, v in ipairs(list) do if v > 10000 then bestTheirs = math.min(bestTheirs, v / 1000) end end
    local d = math.abs(bestMine - bestTheirs)
    worst = math.max(worst, d)
    compared = compared + 1
    print(string.format('  car %2d %-22s laps %2d (reader %2d)  best %.3f (reader %.3f)', idx, names[idx], #mine, #list,
      bestMine, bestTheirs))
    if idx ~= SKIP_CAR and math.abs(#mine - #list) > 1 then failures = failures + 1 end
  end
end
if compared == 0 or worst > 1.0 then failures = failures + 1 end
print(string.format('%d cars compared, largest best-lap difference %.3f s', compared, worst))

-- the lap of car 4 with the jump: not counted, its best lap stays a real one
do
  local _, best4 = App.fileLapTimes(SKIP_CAR, duration)
  local cr = App.lapData.crossings[SKIP_CAR]
  local brokenLap = nil
  local n = 1
  while cr[n] do
    if cr[n - 1] and cr[n - 1] < SKIP_AT and cr[n] >= SKIP_AT then brokenLap = cr[n] - cr[n - 1] end
    n = n + 1
  end
  local okLap = best4 and best4 / 1000 > 60 and brokenLap and brokenLap < 60
  print(string.format('%-60s %s  lap over the jump %.3f s (left out), best %.3f s', 'car 4 jumps 20 s ahead at 600 s',
    okLap and 'OK' or 'WRONG', brokenLap or -1, (best4 or 0) / 1000))
  if not okLap then failures = failures + 1 end
  -- and no sector time over the jump
  local sectorOk = true
  for _, ks in pairs(App.replaySectors[SKIP_CAR] or {}) do
    for _, e in pairs(ks) do
      if e.at - e.s < SKIP_AT and e.at >= SKIP_AT then sectorOk = false end
    end
  end
  print(string.format('%-60s %s', 'car 4: no sector time over the jump', sectorOk and 'OK' or 'WRONG'))
  if not sectorOk then failures = failures + 1 end
end

-- connected state and returns to the pits, at a few replay times
local function rowsAt(seconds)
  sim.replayCurrentFrame = math.floor(seconds / 0.015)
  for _ = 1, 3 do fakeT = fakeT + 0.2; script.update(0.2) end
  local byIndex = {}
  for _, r in ipairs(App.cls.rows) do byIndex[r.index] = r end
  return App.cls.rows, byIndex
end
local function check(label, ok, info)
  print(string.format('%-60s %s%s', label, ok and 'OK' or 'WRONG', info and ('  ' .. info) or ''))
  if not ok then failures = failures + 1 end
end
print(string.format('race start %.1f s; %s', App.lapData.startFrame * 0.015, tostring(App.v2Extra.summary)))
local rows, by = rowsAt(500)
check('500 s: car 15 connected, nobody in the pits', not by[DISC_CAR].disconnected and (function()
  for _, r in ipairs(rows) do if r.pit then return false end end
  return true end)())
rows, by = rowsAt(1200)
check('1200 s: car 15 disconnected, last, OUT in the tower', by[DISC_CAR].disconnected and rows[#rows].index == DISC_CAR
  and App.towerGap(by[DISC_CAR]) == 'OUT', 'pos ' .. by[DISC_CAR].pos .. ' of ' .. #rows)
local stopsOk = true
for _, r in ipairs(rows) do if (r.stops or 0) ~= 0 then stopsOk = false end end
check('1200 s: no stops (grid teleports and glitches do not count)', stopsOk)
-- after the finish: cars teleported back to the pits stand there
rows, by = rowsAt(duration - 2)
local inPits, names2 = 0, {}
for _, r in ipairs(rows) do if r.pit then inPits = inPits + 1; names2[#names2 + 1] = r.index end end
stopsOk = true
for _, r in ipairs(rows) do if (r.stops or 0) ~= 0 then stopsOk = false end end
check('end: cars back in the pits after the finish show PIT, no stops', by[0].pit and by[2].pit and inPits >= 8 and stopsOk,
  inPits .. ' in the pits: ' .. table.concat(names2, ' '))
-- a return to the pits mid-race that the car drives out of again is a pit stop
App.v2Extra.teleports[4] = App.v2Extra.teleports[4] or {}
table.insert(App.v2Extra.teleports[4], 1, { t = 700, dist = 400, leftAt = 760 })
-- (and one after which the car never crosses the line again: no stop)
table.insert(App.v2Extra.teleports[4], 2, { t = 1660, dist = 400, leftAt = 1662 })
rows, by = rowsAt(730)
check('fake return to the pits at 700 s: PIT at 730 s', by[4].pit and (by[4].stops or 0) == 0)
rows, by = rowsAt(800)
check('... drove out at 760 s: 1 stop at 800 s', not by[4].pitAfterTeleport and by[4].stops == 1, 'stops ' .. tostring(by[4].stops))
rows, by = rowsAt(300)
check('... jump back to 300 s: 0 stops', (by[4].stops or 0) == 0)
rows, by = rowsAt(duration - 1)
check('... a later one without a lap after it: still 1 stop', by[4].stops == 1, 'stops ' .. tostring(by[4].stops))
failures = failures + (ACTION_FAILURES or 0)
print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
