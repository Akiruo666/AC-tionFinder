-- Live session test outside the game: qualifying, then a race (the situation where the
-- order was wrong in version 0.2). Fake `ac`/`ui` functions; checks the order and laps
-- of the classification against the known positions of the fake cars.
--   luajit tests/live_sessions.lua
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path

local V = {}
V.__index = V
V.__add = function(a, b) return vec2(a.x + b.x, a.y + b.y) end
function vec2(x, y) return setmetatable({ x = x or 0, y = y or 0 }, V) end
function vec3(x, y, z) return { x = x, y = y, z = z, set = function() end } end
function rgbm(r, g, b, m) return {} end

local N = 12
local sim = { isReplayActive = false, carsCount = N, focusedCar = 0, trackLengthM = 3700,
  currentSessionIndex = 1, sessionsCount = 3, raceSessionType = 2, isSessionStarted = true }
local cars, truth = {}, {}      -- truth[i] = real progress in laps
local callbacks = {}
for i = 0, N - 1 do
  cars[i] = { index = i, splinePosition = 0, lapCount = 0, speedKmh = 150, isActive = true,
    isInPitlane = false, bestLapTimeMs = 90000 + i * 137, previousLapTimeMs = 91000, distanceDrivenSessionKm = 0 }
end
ac = {
  getSim = function() return sim end,
  getCar = function(i) return cars[i] end,
  getDriverName = function(i) return 'Driver ' .. i end,
  focusCar = function(i) sim.focusedCar = i end,
  getFolder = function(id) return '/fake' end,
  FolderID = {},
  INIConfig = { load = function() return nil end },
  onSessionStart = function(cb) callbacks.session = cb end,
  onCarJumped = function(car, cb) callbacks.jumped = cb end,
  onReplay = function(cb) end,
  onClientConnected = function(cb) end,
  onClientDisconnected = function(cb) end,
}
local function noop() end
ui = setmetatable({ getCursor = function() return vec2(0, 0) end, availableSpaceX = function() return 600 end,
  availableSpaceY = function() return 300 end, textLineHeightWithSpacing = function() return 18 end,
  windowSize = function() return vec2(300, 400) end,
  textLineHeight = function() return 14 end, measureText = function(t) return vec2(#t * 7, 14) end,
  MouseButton = { Left = 0, Right = 1 }, Icons = { Settings = 'SETTINGS' }, SelectableFlags = {},
  slider = function(l, v) return v, false end, childWindow = function(id, s, b, fn) fn() end,
  tabBar = function(id, fn) fn() end, tabItem = function(l, fn) fn() end, StyleColor = { Text = 0 } },
  { __index = function() return function() return false end end })

local now = 0
os.preciseClock = function() return now end
script = {}
dofile('apps/lua/ACtionFinder/ACtionFinder.lua')
-- An internal of the app: a real upvalue of `fn` (e.g. `draw` of a window wrapper), otherwise
-- the name in the app's shared environment (script._app, see ACtionFinder.lua).
local function upvalue(fn, name)
  if type(fn) == 'function' then
    for i = 1, 300 do
      local n, v = debug.getupvalue(fn, i)
      if n == nil then break end
      if n == name then return v end
    end
  end
  return script._app[name]
end
local cls = upvalue(script.update, 'cls')

-- Moves every car; the game's lap count follows `lag` updates after the line.
local pendingLap = {}
local frozen = {}          -- cars that stand still in the pits (their spline is set by the test)
local function drive(speeds, lag, useEvent)
  for i = 0, N - 1 do
   if not frozen[i] then
    truth[i] = truth[i] + speeds[i]
    local p = truth[i]
    cars[i].splinePosition = p % 1
    local completed = math.max(0, math.floor(p))
    if completed ~= cars[i].lapCount then
      pendingLap[i] = (pendingLap[i] or 0) + 1
      if pendingLap[i] > lag then cars[i].lapCount, pendingLap[i] = completed, 0 end
    end
    cars[i].distanceDrivenSessionKm = math.max(0, p + 0.03) * 3.7
    -- fuel: 2.5 l per lap from 60 l; car 3 keeps 40 l (an online car whose tank AC does not send)
    cars[i].fuel = (i == 3) and 40 or (60 - math.max(0, p) * 2.5)
   end
  end
  now = now + 0.1
  script.update(0.1)
end

local failures = 0
local function check(label, expectLapOf)
  local rows = cls.rows
  local ok = true
  for k = 2, #rows do
    if truth[rows[k - 1].index] < truth[rows[k].index] then ok = false end
  end
  local lapsOk = true
  for _, r in ipairs(rows) do
    if r.lap ~= math.max(1, math.floor(truth[r.index]) + 1) then lapsOk = false end
  end
  print(string.format('%-45s order %s, laps %s (leader %s lap %d)', label, ok and 'OK' or 'WRONG',
    lapsOk and 'OK' or 'WRONG', rows[1].name, rows[1].lap))
  if not ok or not lapsOk then failures = failures + 1 end
end

-- Qualifying: every car did a different number of laps.
for i = 0, N - 1 do truth[i] = 3 + (i * 0.73) % 6 end
local speeds = {}
for i = 0, N - 1 do speeds[i] = 0.0011 + i * 0.00002 end
for _ = 1, 600 do drive(speeds, 2) end
check('qualifying, 60 s')

-- A car is sent back to the pits (teleport), with and without the event.
truth[5] = math.floor(truth[5]) + 0.97
for _ = 1, 50 do drive(speeds, 2) end
check('qualifying, car 5 teleported to the pits')

-- Session change to the race: lap counts go to 0, cars on the grid behind the line.
sim.currentSessionIndex, sim.raceSessionType, sim.isSessionStarted = 2, 3, false
for i = 0, N - 1 do
  truth[i] = -(0.002 + i * 0.003)     -- grid: 7, 11, 15 ... metres behind the line
  cars[i].lapCount, pendingLap[i] = 0, 0
end
local zero = {}
for i = 0, N - 1 do zero[i] = 0 end
for _ = 1, 20 do drive(zero, 3) end
check('race, on the grid')
sim.isSessionStarted = true
for i = 0, N - 1 do speeds[i] = 0.0011 - i * 0.00003 end
for _ = 1, 3000 do drive(speeds, 3) end
check('race, 5 minutes (lap count 0.3 s late)')
for _ = 1, 6000 do drive(speeds, 3) end
check('race, 15 minutes')

-- Timing gaps: the car ahead drives at a known constant speed, so how long ago it was at the
-- spot of the car behind is (progress difference) / (its speed per second).
local settingsT = upvalue(upvalue(script.windowRelative, 'draw'), 'relativeCars')
settingsT = upvalue(settingsT, 'settings')
local function checkGaps(label, method)
  settingsT.gapMethod = method
  drive(speeds, 3)
  local worst, timed, n = 0, 0, 0
  for k = 2, #cls.rows do
    local r, a = cls.rows[k], cls.rows[k - 1]
    if not r.aheadLaps and r.aheadS and not frozen[r.index] and not frozen[a.index] then
      local expected = (truth[a.index] - truth[r.index]) / (speeds[a.index] * 10)
      worst = math.max(worst, math.abs(r.aheadS - expected))
      n = n + 1
      if r.aheadTimed then timed = timed + 1 end
    end
  end
  print(string.format('%-45s %d gaps, %d timed, worst error %.3f s', label, n, timed, worst))
  return worst, timed, n
end
-- Trend arrows: with constant speeds the gap to the car ahead grows when that car is faster
-- and shrinks when it is slower; the trend (change between two sector lines) must agree.
local trendOk, trends = true, 0
for k = 2, #cls.rows do
  local r, a = cls.rows[k], cls.rows[k - 1]
  if r.trend and not r.aheadLaps and not frozen[r.index] and not frozen[a.index] then
    trends = trends + 1
    local faster = speeds[a.index] > speeds[r.index]
    if (r.trend > 0) ~= faster then trendOk = false end
  end
end
print(string.format('%-45s %d trends, %s', 'trend arrows agree with the speeds', trends,
  (trends > 0 and trendOk) and 'OK' or 'WRONG'))
if trends == 0 or not trendOk then failures = failures + 1 end

-- A pass must not give a sector change of about a lap time: before the pass the car behind
-- was almost a lap "ahead" on the track. With constant speeds (up to 30 % apart in this test)
-- a real change per sector stays well under 20 s; a lap here takes about 90-130 s.
local sectorTrend = upvalue(upvalue(script.update, 'updateClassification'), 'sectorTrend')
local worstTrend, pairCount = 0, 0
for _ = 1, 900 do
  drive(speeds, 3)
  for i = 0, N - 1 do
    for j = 0, N - 1 do
      local d = i ~= j and sectorTrend(i, j)
      if d then worstTrend = math.max(worstTrend, math.abs(d)); pairCount = pairCount + 1 end
    end
  end
end
local passOk = pairCount > 0 and worstTrend < 20
print(string.format('%-45s %d pair trends, largest %.1f s: %s', 'no lap-sized change after a pass', pairCount,
  worstTrend, passOk and 'OK' or 'WRONG'))
if not passOk then failures = failures + 1 end

local wT, tT, nT = checkGaps('gaps with the timing method', 'timing')
local wE = checkGaps('gaps with the estimate (for comparison)', 'estimate')
settingsT.gapMethod = 'timing'
local gapsOk = nT > 0 and tT == nT and wT < 0.02
print(string.format('%-45s %s', 'timing gaps exact', gapsOk and 'OK' or 'WRONG'))
if not gapsOk then failures = failures + 1 end

-- Pit stop: car 9 drives into the pit lane, stands still, and drives out again.
local function rowOf9() for _, r in ipairs(cls.rows) do if r.index == 9 then return r end end end
local lapsBefore = rowOf9().tyreLaps
local saved = speeds[9]
cars[9].isInPitlane = true
for _ = 1, 20 do drive(speeds, 3) end
speeds[9] = 0; cars[9].speedKmh = 0
for _ = 1, 30 do drive(speeds, 3) end
speeds[9] = saved; cars[9].speedKmh = 150
for _ = 1, 20 do drive(speeds, 3) end
cars[9].isInPitlane = false
for _ = 1, 5 do drive(speeds, 3) end
local r9 = rowOf9()
local pitOk = r9.stops == 1 and r9.tyreLaps == 0 and lapsBefore > 0
print(string.format('%-45s stops %d, tyre laps %d -> %d: %s', 'pit stop counted, tyre age reset', r9.stops,
  lapsBefore, r9.tyreLaps, pitOk and 'OK' or 'WRONG'))
if not pitOk then failures = failures + 1 end

-- A car in the middle of the field is sent back to the pits: its pit box is just
-- before the line (spline 0.97), so laps + spline would put it on top.
local function rowOf(index)
  for _, r in ipairs(cls.rows) do if r.index == index then return r end end
end
local before = rowOf(6).pos
frozen[6] = true
cars[6].splinePosition, cars[6].isInPitlane, cars[6].speedKmh = 0.97, true, 0
callbacks.jumped(6)
for _ = 1, 100 do drive(speeds, 3) end
local after = rowOf(6)
local ok = after.pos >= before and after.pit
print(string.format('%-45s position %d -> %d, PIT %s: %s', 'race, car 6 teleported to the pits', before, after.pos,
  tostring(after.pit), ok and 'OK' or 'WRONG'))
if not ok then failures = failures + 1 end
-- Relative window: cars around car 5 on the track, with their lap difference.
sim.focusedCar = 5
for _ = 1, 3 do drive(speeds, 3) end
local relativeCars = upvalue(upvalue(script.windowRelative, 'draw'), 'relativeCars')
local ahead, behind, me = relativeCars()
script.windowRelative(0.1)                       -- must run without errors
local relOk = me and me.index == 5
local function expect(e)
  local d = truth[e.row.index] - truth[5]
  local ds = d - math.floor(d + 0.5)
  return ds, math.floor(d - ds + 0.5)
end
local lapped, lapping = 0, 0
for _, list in ipairs({ ahead, behind }) do
  for k, e in ipairs(list) do
    local ds, laps = expect(e)
    -- (a car in the pits is shown where it stands, grey: its truth here is its old place)
    if not e.row.pit and (math.abs(ds - e.ds) > 0.002 or laps ~= e.laps) then relOk = false end
    if (list == ahead and e.ds < 0) or (list == behind and e.ds >= 0) then relOk = false end
    if k > 1 and math.abs(e.ds) < math.abs(list[k - 1].ds) then relOk = false end
    if e.laps < 0 then lapped = lapped + 1 elseif e.laps > 0 then lapping = lapping + 1 end
  end
end
print(string.format('%-45s %d ahead, %d behind, %d laps down, %d laps up: %s', 'relative window around car 5',
  #ahead, #behind, lapped, lapping, relOk and 'OK' or 'WRONG'))
if not relOk then failures = failures + 1 end
-- 'Gap to the next car': the distances between neighbours add up to the distance to the
-- followed car, and the time of the nearest car is the same in both modes.
local sumOk = true
for _, list in ipairs({ ahead, behind }) do
  local sum = 0
  for k, e in ipairs(list) do
    sum = sum + e.nextMetres
    if math.abs(sum - e.metres) > 0.01 then sumOk = false end
    if k == 1 and e.nextSeconds ~= e.seconds then sumOk = false end
  end
end
print(string.format('%-45s %s', 'relative window, gaps to the next car', sumOk and 'OK' or 'WRONG'))
if not sumOk then failures = failures + 1 end
-- 'Hide cars in the pits': car 6 stands in the pits and must disappear from the list.
local settings = upvalue(relativeCars, 'settings')
local function hasCar(index)
  local a, b = relativeCars()
  for _, list in ipairs({ a, b }) do
    for _, e in ipairs(list) do if e.row.index == index then return true end end
  end
  return false
end
local shownBefore = hasCar(6)
settings.relHidePit = true
local hiddenOk = shownBefore and not hasCar(6)
settings.relCloseColours = 'all'; script.windowRelative(0.1)
settings.relCloseColours = 'off'; script.windowRelative(0.1)
settings.relCloseColours = 'near'; script.windowRelative(0.1)
settings.relHidePit = false
print(string.format('%-45s %s', 'relative window, hide cars in the pits', hiddenOk and 'OK' or 'WRONG'))
if not hiddenOk then failures = failures + 1 end
-- Sector times live (thirds of a lap: the fake game has no sector lines): with a constant
-- speed every sector takes (1/3 lap) / (laps per second); the current lap time is the progress
-- in the lap / speed. Colours: the fastest car purple, every other car green (as fast as its
-- own best, which is equal every lap).
local App2 = script._app
local secOk, secInfo, purple, green = true, {}, 0, 0
for _, r in ipairs(cls.rows) do
  if not frozen[r.index] and not r.pit and r.sectorCells then
    local lapsPerS = speeds[r.index] * 10
    for k = 1, App2.sectorInfo.n do
      local c = r.sectorCells[k]
      if c then
        if math.abs(c.s - (1 / 3) / lapsPerS) > 0.01 then secOk = false end
        if c.colour == 'purple' then purple = purple + 1 elseif c.colour == 'green' then green = green + 1 end
      end
    end
    local inLap = truth[r.index] - math.floor(truth[r.index])
    -- (car 9 stood still for its pit stop in this lap: its lap time is longer, as it should)
    if r.index ~= 9 and (not r.curLapS or (not r.sectorsOfPrevious and math.abs(r.curLapS - inLap / lapsPerS) > 0.2)) then
      secOk = false
    end
    secInfo[#secInfo + 1] = string.format('%d:%s', r.index, App2.fmtCurrentLap(r.curLapS))
  end
end
-- colours over all stored sectors of the race: car 0 (the fastest) purple, the others green
-- (each lap equal to their own best); none yellow
purple, green = 0, 0
local yellow, car0Purple = 0, true
for car, byLap in pairs(App2.liveSectors) do
  if not frozen[car] and car ~= 9 then                    -- (car 9 made a pit stop: slow sectors)
    for _, ks in pairs(byLap) do
      for _, e in pairs(ks) do
        if e.colour == 'purple' then purple = purple + 1 elseif e.colour == 'green' then green = green + 1
        else yellow = yellow + 1 end
        if car == 0 and e.colour ~= 'purple' then car0Purple = false end
      end
    end
  end
end
local colourOk = purple > 0 and green > 0 and car0Purple
print(string.format('%-45s %s (purple %d, green %d, yellow %d)', 'sector times and current lap live',
  (secOk and colourOk) and 'OK' or 'WRONG', purple, green, yellow))
print('  current lap: ' .. table.concat(secInfo, ' '))
if not (secOk and colourOk) then failures = failures + 1 end

-- A track whose finish line is a little after the zero of the AI line (lines 0.02 / 0.40 /
-- 0.70): three real sectors of 0.38 / 0.30 / 0.32 laps, no fake first sector of a few metres
local realSplits = App2.lapSplits
App2.lapSplits = function() return { 0.02, 0.40, 0.70 } end
App2.resetSectorTimes()
for _ = 1, 1500 do drive(speeds, 3) end
local lens, fakeOk, cnt = { 0.38, 0.30, 0.32 }, true, 0
for _, r in ipairs(cls.rows) do
  if not frozen[r.index] and r.index ~= 9 then
    for lap, ks in pairs(App2.liveSectors[r.index] or {}) do
      for k, e in pairs(ks) do
        cnt = cnt + 1
        if math.abs(e.s - lens[k] / (speeds[r.index] * 10)) > 0.01 then fakeOk = false end
      end
    end
  end
end
fakeOk = fakeOk and cnt > 0 and App2.sectorInfo.n == 3
print(string.format('%-45s %d sectors, %d columns: %s', 'finish line after the zero of the AI line', cnt,
  App2.sectorInfo.n, fakeOk and 'OK' or 'WRONG'))
if not fakeOk then failures = failures + 1 end
App2.lapSplits = realSplits
App2.resetSectorTimes()

-- Two sector lines a few metres apart at the finish (the user's replay: 4 columns, a first
-- "sector" of 0.1 s): the second one is dropped, also across the zero of the AI line
local realRaw = App2.rawLapSplits
local cases = {
  { { 0, 0.002, 0.33, 0.66 }, '0.0000 0.3300 0.6600' },
  { { 0.998, 0.0005, 0.30, 0.65 }, '0.9980 0.3000 0.6500' },
  { { 0.02, 0.40, 0.70 }, '0.0200 0.4000 0.7000' },
  {{}, '0.0000 0.3333 0.6667' },
}
local splitOk, splitInfo = true, {}
for _, c in ipairs(cases) do
  App2.rawLapSplits = function() return c[1] end
  local t = {}
  for i, v in ipairs(App2.lapSplits()) do t[i] = string.format('%.4f', v) end
  local got = table.concat(t, ' ')
  if got ~= c[2] then splitOk = false end
  splitInfo[#splitInfo + 1] = got
end
-- and the sectors with the first case: 3 columns, no tiny sector
App2.rawLapSplits = function() return { 0, 0.002, 0.33, 0.66 } end
App2.resetSectorTimes()
for _ = 1, 1500 do drive(speeds, 3) end
local tiny = 0
for car, byLap in pairs(App2.liveSectors) do
  for _, ks in pairs(byLap) do for _, e in pairs(ks) do if e.s < 5 then tiny = tiny + 1 end end end
end
splitOk = splitOk and App2.sectorInfo.n == 3 and tiny == 0
print(string.format('%-45s %s: %s', 'sector lines close together merged', table.concat(splitInfo, ' | '),
  splitOk and 'OK' or 'WRONG'))
if not splitOk then failures = failures + 1 end
App2.rawLapSplits = realRaw
App2.resetSectorTimes()

-- Fuel: litres and laps left (2.5 l per lap measured from lap to lap); car 3's fixed value
-- counts as unknown; colour thresholds of the laps left
for _ = 1, 400 do drive(speeds, 3) end
local App = script._app
local fuelOk, fuelInfo = true, {}
for _, r in ipairs(cls.rows) do
  if r.index == 3 then
    if r.fuel ~= nil then fuelOk = false end
  elseif not frozen[r.index] and not r.pit then
    local expected = (60 - truth[r.index] * 2.5) / 2.5
    if not r.fuelLaps or math.abs(r.fuelLaps - expected) > 0.05 then fuelOk = false end
  end
  fuelInfo[#fuelInfo + 1] = string.format('%d:%s/%s', r.index, App.fmtFuel(r.fuel), App.fmtFuelLaps(r.fuelLaps))
end
print(string.format('%-45s %s', 'fuel and laps left (car 3 unknown)', fuelOk and 'OK' or 'WRONG'))
print('  ' .. table.concat(fuelInfo, ' '))
if not fuelOk then failures = failures + 1 end
local L = App.FUEL_LABELS
local thresholds = { { 6.0, nil }, { 5.9, L.yellow }, { 4.0, L.yellow }, { 3.9, L.orange }, { 2.0, L.orange },
  { 1.9, L.red }, { 0.3, L.red }, { 25, nil } }
local colOk = true
for _, t in ipairs(thresholds) do if App.fuelLabel(t[1]) ~= t[2] then colOk = false end end
print(string.format('%-45s %s', 'laps left colours (5-4 yellow, 3-2 orange, 1-0 red)', colOk and 'OK' or 'WRONG'))
if not colOk then failures = failures + 1 end
print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
