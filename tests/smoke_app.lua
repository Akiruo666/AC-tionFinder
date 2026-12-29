-- Smoke test: runs the app outside the game with fake `ac`, `ui` and `io` functions,
-- to catch Lua errors (nil calls, typos) in every tab. It does not test what the game
-- really does.
--   luajit tests/smoke_app.lua <file.acreplay>
local replayPath = assert(arg[1], 'usage: luajit tests/smoke_app.lua <file.acreplay>')
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path

-- vec2 / rgbm
local V = {}
V.__index = V
V.__add = function(a, b) return vec2(a.x + b.x, a.y + b.y) end
function vec2(x, y) return setmetatable({ x = x or 0, y = y or 0 }, V) end
function rgbm(r, g, b, m) return { r = r, g = g, b = b, mult = m } end
local V3 = {}
V3.__index = V3
function V3:set(x, y, z) self.x, self.y, self.z = x, y, z end
function vec3(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V3) end
-- Fake AI line: the angle around a centre point of the test track, as 0..1.
CENTRE_X, CENTRE_Z = 0, 0

local sim = { isReplayActive = true, replayCurrentFrame = 1000, replayFrames = 7107, replayFrameMs = 30,
  replayPlaybackRate = 1, carsCount = 6, focusedCar = 2, trackLengthM = 2500 }
local cars = {}
for i = 0, 5 do
  cars[i] = { index = i, splinePosition = (0.95 - i * 0.01) % 1, lapCount = 0, speedKmh = 150, isActive = true,
    isInPitlane = false, bestLapTimeMs = 0, previousLapTimeMs = 0, distanceDrivenSessionKm = 0 }
end
local names = { [0] = 'Akiruo', 'Maxim Shaymiev', 'Bernt Grøndal', 'Jonathan Olson', 'Renaud Kuppens - Bas Leinders', 'Other' }
local calls = {}
ac = {
  getSim = function() return sim end,
  getCar = function(i) return cars[i] end,
  getDriverName = function(i) return names[i] end,
  focusCar = function(i) calls[#calls + 1] = 'focus ' .. i; sim.focusedCar = i end,
  setReplayPosition = function(f, c) calls[#calls + 1] = 'jump ' .. f; sim.replayCurrentFrame = f end,
  hasTrackSpline = function() return true end,
  worldCoordinateToTrackProgress = function(v)
    return (math.atan2(v.z - CENTRE_Z, v.x - CENTRE_X) / (2 * math.pi)) % 1
  end,
  getCarID = function(i) return 'dw_gillet_vertigo' end,
  getCarSkinID = function(i) return 'skin' .. i end,
  storage = function(layout)
    for k in pairs(layout) do if k:match('^tower') then layout[k] = true end end   -- all tower columns on
    return layout
  end,
  getSession = function(i) return { laps = 15, isTimedRace = false, startTime = 0 } end,
  getDriverNumber = function(i) return i + 1 end,
  getTyresName = function(i) return ({ 'S', 'M', 'H', 'W', 'SS', 'ST' })[i + 1] end,
  getTyresLongName = function(i) return ({ 'Soft (S)', 'Medium (M)', 'Hard (H)', 'Wet (W)', 'Supersoft (SS)', 'Street (ST)' })[i + 1] end,
  setWindowBackground = function(id, c) calls[#calls + 1] = 'background ' .. id end,
  setWindowSizeConstraints = function(id, a, b)
    SIZES = SIZES or {}
    SIZES[id] = string.format('%dx%d', a.x, a.y)
  end,
  getAppWindows = function() return { { name = 'ACtionFinder/relative', title = 'AC-tionFinder Relative' } } end,
  isWindowOpen = function(id) return true end,
  setWindowOpen = function(id, open) calls[#calls + 1] = (open and 'open ' or 'close ') .. id end,
  getPatchVersion = function() return '0.2.x' end,
  getPatchVersionCode = function() return 3000 end,
  getReplayFilename = function() return nil end,
  onReplay = function(cb) end,
  getFolder = function(id) return '/fake/' .. tostring(id) end,
  FolderID = { Replays = 'replay', Cfg = 'cfg', ContentCars = 'cars' },
  INIConfig = { load = function(p)
    return { get = function(self, s, k, d) if k == 'FILENAME' then return { replayPath } end return { '1' } end }
  end },
}
io.loadAsync = function(path, cb)
  local fh = io.open(path, 'rb'); local d = fh:read('*a'); fh:close(); cb(nil, d)
end
io.fileExists = function(p) local fh = io.open(p, 'rb'); if fh then fh:close() return true end return false end
io.fileSize = function(p) return 15391155 end
os.preciseClock = os.clock
os.openFileDialog = function() end

CURSOR = vec2(8, 32)
local clickRow = nil
local function noop() end
ui = setmetatable({
  getCursor = function() return vec2(CURSOR.x, CURSOR.y) end,
  setCursor = function(v) CURSOR = vec2(v.x, v.y) end,
  measureText = function(t) return vec2(#t * 7, 14) end,
  drawCircle = function(c, r, col) RINGS = (RINGS or 0) + 1 end,
  drawText = function(t) LETTERS = (LETTERS or 0) + 1 end,
  dwriteDrawText = function(t) LETTERS = (LETTERS or 0) + 1 end,
  measureDWriteText = function(t, size) return vec2(#t * size * 0.5, size * 1.25) end,
  windowSize = function() return vec2(300, 400) end,
  textLineHeight = function() return 14 end,
  MouseButton = { Right = 1 }, SelectableFlags = {},
  availableSpaceX = function() return 300 - 16 end,
  availableSpaceY = function() return 400 - 40 end,
  textLineHeightWithSpacing = function() return 18 end,
  button = function(label) return (label == '+10 s' and STEP == 5) end,
  radioButton = function() return false end,
  invisibleButton = function(id, size) CURSOR = vec2(CURSOR.x, CURSOR.y + size.y + 4) return id == clickRow end,
  itemHovered = function() return true end,
  slider = function(label, v) return v, false end,
  childWindow = function(id, size, border, fn) fn() end,
  tabBar = function(id, fn) fn() end,
  tabItem = function(label, fn) fn() end,
  StyleColor = { Text = 0 },
}, { __index = function() return noop end })

script = {}
dofile('apps/lua/ACtionFinder/ACtionFinder.lua')

for step = 1, 80 do
  STEP = step
  for i = 0, 5 do
    local c = cars[i]
    c.splinePosition = c.splinePosition + 0.004 - i * 0.0001
    if c.splinePosition >= 1 then c.splinePosition = c.splinePosition - 1 end
    if step > 20 and c.splinePosition < 0.5 then c.lapCount = 1 end   -- lap count comes late
    c.distanceDrivenSessionKm = step * 0.01
  end
  sim.replayCurrentFrame = sim.replayCurrentFrame + 3
  clickRow = step == 10 and '##row4' or nil
  local t = os.clock(); while os.clock() - t < 0.105 do end   -- let the classification update
  sim.isMakingScreenshot = (step == 30 or step == 31)
  script.update(0.1)
  script.windowMain(0.1)
  CURSOR = vec2(8, 32); script.windowTower(0.1)
  CURSOR = vec2(8, 32); script.windowRelative(0.1)
  script.windowRelativeSettings(0.1)
  script.windowTowerSettings(0.1)
end
-- print the classification (found through the upvalues of script.update)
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
for _, r in ipairs(cls.rows) do
  print(string.format('%d %-30s lap %d progress %.3f ahead %s s / %s m leader %s s level %s', r.pos, r.name, r.lap,
    r.progress, tostring(r.aheadS and string.format('%.2f', r.aheadS)), tostring(r.aheadM and string.format('%.1f', r.aheadM)),
    tostring(r.leaderS and string.format('%.2f', r.leaderS)), r.level and 'yes' or 'no'))
end

print('calls: ' .. table.concat(calls, ', '))
local lapData = upvalue(upvalue(script.update, 'runLapJob'), 'lapData')
print('lap data: ' .. lapData.state .. ' ' .. tostring(lapData.message) .. string.format(' %.0f%%', lapData.percent))
if lapData.state == 'ready' then
  for i = 0, 5 do
    local p = lapData.progress[i]
    print(string.format('car %d progress at 0:30 %.3f, 2:00 %.3f, end %.3f', i, p[333], p[1333], p[lapData.count - 1]))
  end
end


-- Paused replay where the game reports speed 0: the time gap must still be there
-- (speed from the positions in the replay file).
for i = 0, 5 do cars[i].speedKmh = 0 end
sim.replayCurrentFrame = 3000
local t = os.clock(); while os.clock() - t < 0.105 do end
script.update(0)
local missing = 0
for _, r in ipairs(cls.rows) do
  if r.pos > 1 and not r.aheadLaps and r.aheadS == nil then missing = missing + 1 end
end
print(string.format('paused replay, speed 0 from the game: %d of %d gaps missing, speed from the file %.0f km/h: %s',
  missing, #cls.rows - 1, cls.rows[2].speedKmh, missing == 0 and 'OK' or 'WRONG'))

-- Auto size: the size the windows asked for, at font size 14 and 20
local settings = upvalue(script.windowTowerSettings, 'settings') or upvalue(upvalue(script.windowTower, 'draw'), 'settings')
print('window sizes at font 14: tower ' .. tostring(SIZES and SIZES.tower) .. ', relative ' .. tostring(SIZES and SIZES.relative))
settings.towerFont, settings.relFont = 20, 20
CURSOR = vec2(8, 32); script.windowTower(0.1); CURSOR = vec2(8, 32); script.windowRelative(0.1)
print('window sizes at font 20: tower ' .. tostring(SIZES.tower) .. ', relative ' .. tostring(SIZES.relative))
settings.towerAutoSize, settings.relAutoSize = false, false
CURSOR = vec2(8, 32); script.windowTower(0.1); CURSOR = vec2(8, 32); script.windowRelative(0.1)
print('auto size off: tower ' .. tostring(SIZES.tower) .. ', relative ' .. tostring(SIZES.relative))

-- Relative window: a click on a row follows the car only when that setting is on.
local function clickRelative(index)
  local before = #calls
  clickRow = '##rel' .. index
  CURSOR = vec2(8, 32); script.windowRelative(0.1)
  clickRow = nil
  for k = before + 1, #calls do if calls[k] == 'focus ' .. index then return true end end
  return false
end
local target = (sim.focusedCar + 1) % 6
settings.relClickFollow = false
local off = clickRelative(target)
settings.relClickFollow = true
local on = clickRelative(target)
print(string.format('relative click: setting off -> follows %s, on -> follows %s: %s', tostring(off), tostring(on),
  (not off and on) and 'OK' or 'WRONG'))

-- Tyres: icon, letter and off in all three windows
local tyres = {}
for _, r in ipairs(cls.rows) do tyres[#tyres + 1] = tostring(r.tyre) end
settings.towerAutoSize, settings.relAutoSize = true, true
for _, mode in ipairs({ 'icon', 'letter', 'off' }) do
  settings.clsTyres, settings.towerTyres, settings.relTyres = mode, mode, mode
  RINGS, LETTERS = 0, 0
  CURSOR = vec2(8, 32); script.windowMain(0.1)
  CURSOR = vec2(8, 32); script.windowTower(0.1)
  CURSOR = vec2(8, 32); script.windowRelative(0.1)
  print(string.format('tyres %-6s: %d rings drawn, tower size %s, relative size %s', mode, RINGS,
    tostring(SIZES.tower), tostring(SIZES.relative)))
end
print('tyres of the cars: ' .. table.concat(tyres, ' '))

-- Timing gaps in a replay come from the replay file (also right after a jump)
settings.gapMethod = 'timing'
sim.replayCurrentFrame = 4000
-- the game's spline positions as in the replay file at this moment (the fake cars above move
-- on their own, which does not match the file)
local lapData = upvalue(upvalue(script.update, 'runLapJob'), 'lapData')
for i = 0, 5 do
  local p = lapData.progress[i]
  if p then cars[i].splinePosition = p[math.floor(4000 / 3)] % 1; cars[i].speedKmh = 150 end
end
local t0 = os.clock(); while os.clock() - t0 < 0.105 do end
script.update(0)
local timed, n, list = 0, 0, {}
for k = 2, #cls.rows do
  local r = cls.rows[k]
  if not r.aheadLaps then
    n = n + 1
    if r.aheadTimed then timed = timed + 1 end
    list[#list + 1] = string.format('%.2f', r.aheadS or -1)
  end
end
print(string.format('replay timing gaps from the file: %d of %d (%s): %s', timed, n, table.concat(list, ' '),
  (n > 0 and timed == n) and 'OK' or 'WRONG'))

-- Relative window: between two classification updates the replay frame moves on, but the
-- gaps must stay the same (they flickered by a frame in version 0.16)
local relativeCars = upvalue(upvalue(script.windowRelative, 'draw'), 'relativeCars')
local function gapsNow()
  local a, b = relativeCars()
  local out = {}
  for _, list in ipairs({ a or {}, b or {} }) do
    for _, e in ipairs(list) do out[#out + 1] = string.format('%.3f', e.seconds or -99) end
  end
  return table.concat(out, ' ')
end
local before = gapsNow()
for _ = 1, 3 do
  sim.replayCurrentFrame = sim.replayCurrentFrame + 1
  script.update(0.016)                         -- no classification update within 0.1 s
end
local after = gapsNow()
print(string.format('relative gaps between updates: %s -> %s: %s', before, after, before == after and 'OK' or 'WRONG'))

-- Pit stops, tyre age and trend arrows on in all three windows
settings.relTyreAge, settings.relPitStops, settings.relTrend = true, true, true
settings.towerPitStops, settings.towerTyreAge, settings.towerTrend = true, true, true
script._app.setTowerColumn('towerPitStops', true)      -- (the tower's column list, 0.38)
script._app.setTowerColumn('towerTyreAge', true)
settings.clsPitInfo, settings.clsTrend = true, true
TRIANGLES = 0
ui.drawTriangleFilled = function() TRIANGLES = TRIANGLES + 1 end
local fakeT = os.clock() + 1
os.preciseClock = function() return fakeT end      -- the app's clock, 0.11 s per update
sim.replayCurrentFrame = 1500
for _ = 1, 1200 do                                 -- 2:15 of replay: cars cross several sector lines
  sim.replayCurrentFrame = sim.replayCurrentFrame + 3
  for i = 0, 5 do
    local p = lapData.progress[i]
    if p then cars[i].splinePosition = p[math.floor(sim.replayCurrentFrame / 3)] % 1 end
  end
  fakeT = fakeT + 0.11
  script.update(0.1)
end
CURSOR = vec2(8, 32); script.windowMain(0.1)
CURSOR = vec2(8, 32); script.windowTower(0.1)
CURSOR = vec2(8, 32); script.windowRelative(0.1)
local withTrend, info = 0, {}
for _, r in ipairs(cls.rows) do
  if r.trend then withTrend = withTrend + 1 end
  info[#info + 1] = string.format('%s:%dx/%sL', r.index, r.stops or -1, tostring(r.tyreLaps))
end
print(string.format('trends on %d rows, %d arrows drawn, stops/tyre laps %s: %s', withTrend, TRIANGLES,
  table.concat(info, ' '), (withTrend > 0 and TRIANGLES > 0) and 'OK' or 'WRONG'))

-- Sector change flash: right after a sector line the change replaces the gap, and it is
-- gone after the chosen number of seconds
settings.towerSectorFlash, settings.towerFlashS = true, 3
settings.relSectorFlash, settings.relFlashS = true, 3
local pills = 0
ui.drawRectFilled = function(p1, p2, c, rounding)    -- only the labels of the sector change
  local A = script._app
  if rounding == 3 and (c == A.FLASH_GOOD_BG or c == A.FLASH_BAD_BG) then pills = pills + 1 end
end
local function flashesNow()                       -- counts the dark pills behind a flash
  pills = 0
  CURSOR = vec2(8, 32); script.windowTower(0.1)
  CURSOR = vec2(8, 32); script.windowRelative(0.1)
  return pills
end
-- drive until some car has just crossed a sector line with a trend
local found = 0
for _ = 1, 400 do
  sim.replayCurrentFrame = sim.replayCurrentFrame + 3
  for i = 0, 5 do
    local p = lapData.progress[i]
    if p then cars[i].splinePosition = p[math.floor(sim.replayCurrentFrame / 3)] % 1 end
  end
  fakeT = fakeT + 0.11
  script.update(0.1)
  found = flashesNow()
  if found > 0 then break end
end
-- the same moment with 'gap at the line': the label shows the measured gap, not the change
local texts = {}
local oldDraw = ui.dwriteDrawText
ui.dwriteDrawText = function(t) texts[#texts + 1] = t end
settings.towerFlashShow, settings.relFlashShow = 'gap', 'gap'
local gapPills = flashesNow()
local expected = {}
for _, r in ipairs(cls.rows) do
  if r.trendGap then expected[#expected + 1] = r.trendGap end
end
local shownGap = false
for _, t in ipairs(texts) do
  for _, g in ipairs(expected) do
    if t == string.format('+%.2f', g) or t == string.format('-%.2f', g) then shownGap = true end
  end
end
local changeShown = false
for _, t in ipairs(texts) do
  for _, r in ipairs(cls.rows) do
    if r.trend and t == string.format('%+.2f', r.trend) and r.trendGap and math.abs(r.trend) ~= r.trendGap then changeShown = true end
  end
end
print(string.format('sector flash showing the gap at the line: %d labels, gap shown %s, change shown %s: %s', gapPills,
  tostring(shownGap), tostring(changeShown), (gapPills > 0 and shownGap and not changeShown) and 'OK' or 'WRONG'))
settings.towerFlashShow, settings.relFlashShow = 'change', 'change'
ui.dwriteDrawText = oldDraw

fakeT = fakeT + 4
local later = flashesNow()
print(string.format('sector flash: %d shown right after a sector line, %d after 4 s: %s', found, later,
  (found > 0 and later == 0) and 'OK' or 'WRONG'))

-- Lap times from the replay file: the game gives none here (fake cars), so they come from
-- the line crossings. The test replay also holds the real lap times of its cars: compare.
-- (The fake AI line of this test starts at another point than the real finish line, so a lap
-- here is measured over a shifted stretch: close to, not equal to, the real lap time.)
for i = 0, 5 do cars[i].bestLapTimeMs, cars[i].previousLapTimeMs = 0, 0 end
sim.replayCurrentFrame = 7000
for i = 0, 5 do
  local p = lapData.progress[i]
  if p then cars[i].splinePosition = p[math.floor(7000 / 3)] % 1 end
end
fakeT = fakeT + 0.2
script.update(0.1)
local rf = upvalue(upvalue(script.windowMain, 'drawReplayFile'), 'rf')
local withTimes = 0
for _, r in ipairs(cls.rows) do
  local real = {}
  for _, ms in ipairs(rf.info and rf.info.cars[r.index + 1].laps or {}) do real[#real + 1] = string.format('%.3f', ms / 1000) end
  if r.bestMs then withTimes = withTimes + 1 end
  print(string.format('  car %d: last %s best %s (from file: %s) | real laps in the file: %s', r.index,
    r.lastMs and string.format('%.3f', r.lastMs / 1000) or '-', r.bestMs and string.format('%.3f', r.bestMs / 1000) or '-',
    tostring(r.bestFromFile), table.concat(real, ' ')))
end
print(string.format('lap times from the replay file: %d of %d cars: %s', withTimes, #cls.rows,
  withTimes > 0 and 'OK' or 'WRONG'))

-- Current lap and sector times in a replay (from the replay file): every shown sector is
-- done before the current replay moment; the windows draw them without errors
settings.towerCurrentLap, settings.towerSectors, settings.clsSectors = true, true, true
script._app.setTowerColumn('towerCurrentLap', true)
script._app.setTowerColumn('towerSectors', true)
sim.replayCurrentFrame = 5200
for i = 0, 5 do
  local p = lapData.progress[i]
  if p then cars[i].splinePosition = p[math.floor(5200 / 3)] % 1 end
end
fakeT = fakeT + 0.2
script.update(0.1)
local App3 = script._app
local nowS = 5200 * 30 / 1000
local shown, future, withCurrent, colours = 0, 0, 0, {}
for _, r in ipairs(cls.rows) do
  if r.curLapS then withCurrent = withCurrent + 1 end
  for k = 1, App3.sectorInfo.n do
    local c = r.sectorCells and r.sectorCells[k]
    if c then
      shown = shown + 1
      if c.at and c.at > nowS + 1e-6 then future = future + 1 end
      colours[#colours + 1] = string.format('%d.S%d %s %s', r.index, k, App3.fmtSector(c.s), c.colour)
    end
  end
end
CURSOR = vec2(8, 32); script.windowMain(0.1)
CURSOR = vec2(8, 32); script.windowTower(0.1)
print(string.format('replay sectors: %d shown, %d from the future, current lap on %d of %d cars: %s', shown, future,
  withCurrent, #cls.rows, (shown > 0 and future == 0 and withCurrent > 0) and 'OK' or 'WRONG'))
print('  ' .. table.concat(colours, ', '))
