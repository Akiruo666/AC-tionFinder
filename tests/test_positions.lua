-- The tower styles (0.38): the column list per style (order with arrows, on/off), the
-- positions style (the cars around the followed car or the player's car, the leader on top) and
-- the interval as the gap to the followed car, on track and by best lap.
--   luajit tests/test_positions.lua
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
local App = script._app
local S = App.settings
local failures = 0
local function check(label, ok, info)
  print(string.format('%-64s %s%s', label, ok and 'OK' or 'WRONG', info and ('  ' .. tostring(info)) or ''))
  if not ok then failures = failures + 1 end
end
-- texts drawn with their x position (the tower draws with ui.dwriteDrawText or ui.textColored)
local drawnX, cursorX = {}, 0
ui.dwriteDrawText = function(t, size, p) if type(t) == 'string' then drawnX[t] = p.x end end
ui.setCursor = function(p) cursorX = p.x end
ui.textColored = function(t) if type(t) == 'string' then drawnX[t] = cursorX end end
local function drawTower()
  drawnX = {}
  local ok, err = pcall(script.windowTower, 0.1)
  if not ok then print('  draw error: ' .. tostring(err)) end
  return ok
end

-- a race: car i at progress 3 - i * 0.05 (car 0 leads), every car 120 km/h
for i = 0, N - 1 do
  truth[i] = 3 - i * 0.05
  cars[i].splinePosition, cars[i].lapCount, cars[i].speedKmh = truth[i] % 1, math.floor(truth[i]), 120
  cars[i].bestLapTimeMs = 90000 + ((i * 5) % N) * 100
end
sim.raceSessionType, sim.currentSessionIndex = 3, 2
local function run(n)
  for _ = 1, n or 5 do
    for i = 0, N - 1 do
      truth[i] = truth[i] + 0.0005
      cars[i].splinePosition, cars[i].lapCount = truth[i] % 1, math.floor(truth[i])
    end
    now = now + 0.1
    script.update(0.1)
  end
end
run(30)

-- 1. column lists: made from the old settings, separate per style, order with the arrows
check('tower list made from the settings of before (interval on)', S.towerCols:find('interval:1', 1, true) ~= nil,
  S.towerCols)
check('positions list starts compact', S.posCols:find('tyre:1', 1, true) and S.posCols:find('interval:1', 1, true)
  and not S.posCols:find('towerGear:1', 1, true))
local parsed = App.parseTowerColumns('interval:1,nonsense:1,interval:0,towerGear:1')
check('parse: unknown and double ids left out, missing ones added (off)', parsed[1].id == 'interval' and parsed[1].on
  and parsed[2].id == 'towerGear' and #parsed == #App.towerColumnIds())
App.setTowerColumn('towerGear', true, 'tower')
check('a column on in one style only', S.towerCols:find('towerGear:1', 1, true) and not S.posCols:find('towerGear:1', 1, true))

-- 2. order on screen follows the list: the gear column left of the interval after moving it up
S.towerStyle, S.towerAutoSize = 'tower', true
cars[3].gear = 37
run(3)
drawTower()
local xGear0, xInt0 = drawnX['37'], drawnX['Interval']
local list = App.towerColumns('tower')
local gi, ii
for i, c in ipairs(list) do if c.id == 'towerGear' then gi = i end; if c.id == 'interval' then ii = i end end
while gi > ii do App.moveTowerColumn(gi, -1, 'tower'); gi = gi - 1 end
drawTower()
local xGear1, xInt1 = drawnX['37'], drawnX['Interval']
check('gear right of the interval, moved up: left of it', xGear0 and xInt0 and xGear1 and xInt1 and xGear0 > xInt0
  and xGear1 < xInt1, string.format('before %s/%s, after %s/%s', tostring(xGear0), tostring(xInt0), tostring(xGear1),
  tostring(xInt1)))
App.setTowerColumn('towerGear', false, 'tower')
drawTower()
check('a column switched off is not drawn', drawnX['37'] == nil)

-- 3. positions: around the followed car
S.towerStyle, S.posAhead, S.posBehind, S.posLeader = 'positions', 3, 3, true
local function positions()
  local rows, sep = App.positionsRows(App.cls.rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.pos end
  return table.concat(out, ' '), sep
end
sim.focusedCar = 6                       -- P7
run(2)
local got, sep = positions()
check('followed P7, 3 ahead and behind, leader on top', got == '1 4 5 6 7 8 9 10' and sep == 1, got)
S.posLeader = false
got, sep = positions()
check('... without the leader', got == '4 5 6 7 8 9 10' and sep == nil, got)
S.posLeader = true
sim.focusedCar = 1                       -- P2: near the top, more behind
got, sep = positions()
check('followed P2: P1-P7, no extra leader row', got == '1 2 3 4 5 6 7' and sep == nil, got)
sim.focusedCar = N - 1                   -- last: more ahead
got = positions()
check('followed last (P12): leader, P6-P12', got == '1 6 7 8 9 10 11 12', got)
S.posAhead, S.posBehind = 1, 2
sim.focusedCar = 6
got = positions()
check('1 ahead, 2 behind', got == '1 6 7 8 9', got)
S.posAround = 'mine'                     -- the player's car (index 0, the leader)
got = positions()
check('around my car (car 0, P1)', got == '1 2 3 4', got)
S.posAround, S.posAhead, S.posBehind = 'followed', 3, 3
run(2)
local okDraw = drawTower()
check('positions style draws (8 rows, leader line)', okDraw and drawnX['7'] ~= nil and drawnX['12'] == nil)

-- 4. gap to the followed car: + ahead of it, - behind it, '' for itself
sim.focusedCar = 6
run(2)
local byIndex = {}
for _, r in ipairs(App.cls.rows) do byIndex[r.index] = r end
local ref = byIndex[6]
local g5, g7, g6 = App.towerGapTo(byIndex[5], ref), App.towerGapTo(byIndex[7], ref), App.towerGapTo(ref, ref)
check('gap to the followed car on track: car ahead +, behind -, itself its interval',
  g5:sub(1, 1) == '+' and g7:sub(1, 1) == '-' and g6 == App.towerGap(ref), g5 .. ' / ' .. g7 .. ' / ' .. g6)
-- one car a lap down on the followed car
truth[11] = truth[11] - 1
run(3)
for _, r in ipairs(App.cls.rows) do byIndex[r.index] = r end
local gl = App.towerGapTo(byIndex[11], byIndex[6])
check('... a lap down: -1 LAP', gl == '-1 LAP', gl)
-- by best lap: the difference in best lap
S.order = 'best'
run(2)
local best = App.bestLapRows()
local bi = {}
for _, r in ipairs(best) do bi[r.index] = r end
local gb = App.towerGapTo(bi[1], bi[6])
local want = string.format('%s%.3f', (cars[1].bestLapTimeMs - cars[6].bestLapTimeMs) < 0 and '-' or '+',
  math.abs(cars[1].bestLapTimeMs - cars[6].bestLapTimeMs) / 1000)
check('by best lap: the difference in best lap', gb == want, gb .. ' (expected ' .. want .. ')')
check('by best lap: the followed car shows its interval to the car above', App.towerGapTo(bi[6], bi[6]) == App.towerGap(bi[6])
  and App.towerGap(bi[6]):sub(1, 1) == '+', App.towerGapTo(bi[6], bi[6]))
got = positions()
check('positions by best lap: around the followed car in best-lap order', got:find('1 ', 1, true) == 1 and select(2, got:gsub('%d+', '')) == 8, got)
S.posGapTo = 'followed'
check('positions by best lap draws', drawTower())
S.order = 'auto'
S.towerStyle, S.towerGapTo = 'tower', 'followed'
run(2)
check('tower style with the gap to the followed car draws', drawTower())

-- the Up button in the menu moves a column, and says so
S.towerStyle = 'tower'
local before = App.towerColumns('tower')
local idx
for i, c in ipairs(before) do if c.id == 'towerLastLap' then idx = i end end
local realButton = ui.button
ui.button = function(label) return label == 'Up##uptowertowerLastLap' end
pcall(script.windowTowerSettings, 0.1)
ui.button = realButton
local after = App.towerColumns('tower')
check('menu: Up moves the column one place up and says so', after[idx - 1].id == 'towerLastLap'
  and App.towerMoveInfo == 'moved: Last lap up', tostring(App.towerMoveInfo))

-- the button in the header switches the style
S.towerHeader = true
local realInv = ui.invisibleButton
ui.invisibleButton = function(id) return id == '##towerStyleSwitch' end
drawTower()
local s1 = S.towerStyle
local hasLabel1 = drawnX['Positions'] ~= nil
drawTower()
ui.invisibleButton = realInv
check('header button: Tower -> Positions -> Tower', s1 == 'positions' and S.towerStyle == 'tower' and hasLabel1,
  s1 .. ' then ' .. S.towerStyle)

-- relative: the position of the tower's classification
S.order = 'best'
run(2)
local relOk = true
for _, r in ipairs(App.cls.rows) do if App.relPosition(r) ~= r.timePos then relOk = false end end
S.order = 'track'
run(2)
for _, r in ipairs(App.cls.rows) do if App.relPosition(r) ~= r.pos then relOk = false end end
S.order = 'auto'
check('relative: position by best lap / on track like the tower', relOk)

-- relative: the blue bar flashes when lapping is close
S.relBlueFlash, S.relBlueFlashS = true, 1.0
local lapped = { laps = -1, ds = 0.01, seconds = 0.8, row = {} }
local far = { laps = -1, ds = 0.05, seconds = 2.5, row = {} }
local me = { me = true, row = {} }
local lapper = { laps = 1, ds = -0.01, seconds = 0.7, row = {} }
check('blue flash: a lapped car 0.8 s ahead flashes, 2.5 s not', App.blueFlashOn(lapped, {}) and not App.blueFlashOn(far, {}))
check('blue flash: own row with a car that laps it 0.7 s behind', App.blueFlashOn(me, { lapper })
  and not App.blueFlashOn(me, { far }))
S.relBlueFlash = false
check('blue flash: off', not App.blueFlashOn(lapped, {}) and not App.blueFlashOn(me, { lapper }))
S.relBlueFlash = true
local okRel = pcall(script.windowRelative, 0.1)
check('relative draws', okRel)

-- relative: the title bar fades (CSP's FADING flag) unless the setting is off
local forced = 0
ac.forceFadingIn = function() forced = forced + 1 end
S.relFade = true
pcall(script.windowRelative, 0.1)
local whileOn = forced
S.relFade = false
pcall(script.windowRelative, 0.1)
check('fading on: the app lets CSP fade; off: keeps the window shown', whileOn == 0 and forced == 1,
  string.format('forceFadingIn calls: %d with the setting on, %d after one frame off', whileOn, forced))
S.relFade = true

-- relative: rows without a colour get a dark background with the chosen opacity
local realRgbm, realRect = rgbm, ui.drawRectFilled
rgbm = function(r, g, b, m) return { r = r, g = g, b = b, m = m } end
local rowBgs = 0
ui.drawRectFilled = function(a, b, c) if type(c) == 'table' and c.r == 0 and c.m == 0.5 then rowBgs = rowBgs + 1 end end
S.relRowBg, S.relCloseColours = 50, 'off'
pcall(script.windowRelative, 0.1)
local with = rowBgs
rowBgs = 0
S.relRowBg = 0
pcall(script.windowRelative, 0.1)
rgbm, ui.drawRectFilled = realRgbm, realRect
S.relRowBg, S.relCloseColours = 50, 'near'
check('row background at 50 %: behind every row but the followed car; 0: none', with > 0 and rowBgs == 0,
  string.format('%d rows with a background, then %d', with, rowBgs))
local mf = io.open('apps/lua/ACtionFinder/manifest.ini'):read('*a')
local relSection = mf:match('ID = relative.-\n%[') or mf:match('ID = relative.*$')
check('manifest: the relative window has the FADING flag', relSection:find('FLAGS = SETTINGS, FADING', 1, true) ~= nil)

print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
