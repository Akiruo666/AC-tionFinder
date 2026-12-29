-- First names and the car column in the three windows: draws the tower, the relative window
-- and the main window with every choice and checks the texts that appear.
--   luajit tests/test_names_cars.lua
DRIVERS = { [0] = 'Philip Stuyck', [1] = 'Philip Vandenberg', [2] = 'Lars Mars', [3] = 'Pieter van den Broek' }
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
  getDriverName = function(i) return DRIVERS[i] or ('Driver ' .. i) end,
  getCarName = function(i) return i % 2 == 0 and 'Trabant P 601 RS' or 'Ferrari F2004' end,
  getCarBrand = function(i) return i % 2 == 0 and 'Trabant' or 'Ferrari' end,
  getCarID = function(i) return i % 2 == 0 and 'tmm_trabant_601' or 'ks_ferrari_f2004' end,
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
local failures = 0
local function check(label, ok, info)
  print(string.format('%-60s %s%s', label, ok and 'OK' or 'WRONG', info and ('  ' .. info) or ''))
  if not ok then failures = failures + 1 end
end
local drawn = {}
local function record(t) if type(t) == 'string' then drawn[t] = true end end
ui.drawText = function(t) record(t) end
ui.dwriteDrawText = function(t) record(t) end
ui.textColored = function(t) record(t) end
ui.text = function(t) record(t) end
for i = 0, N - 1 do truth[i] = 1 + i * 0.01; cars[i].splinePosition = truth[i] % 1; cars[i].lapCount = 1 end
for _ = 1, 25 do now = now + 0.1; script.update(0.1) end
sim.focusedCar = 2
local function draw(fn)
  drawn = {}
  local ok, err = pcall(fn, 0.1)
  return ok, err
end
local function has(...)
  for _, t in ipairs({ ... }) do if not drawn[t] then return false, t end end
  return true
end
local S = App.settings

-- tower
S.towerInitials, S.towerFirstName = false, true
App.setTowerColumn('car', false)
local ok, err = draw(script.windowTower)
local h, miss = has('Philip S.', 'Philip V.', 'Lars', 'Pieter')
check('tower, first names', ok and h and not drawn['Philip Stuyck'], (not ok and tostring(err)) or miss)
S.towerCar = 'short'
App.setTowerColumn('car', true)
ok, err = draw(script.windowTower)
h, miss = has('P 601 RS', 'F2004')
check('tower, car column short', ok and h and not drawn['Trabant P 601 RS'], (not ok and tostring(err)) or miss)
S.towerCar, S.towerAutoSize = 'full', true
ok, err = draw(script.windowTower)
h, miss = has('Trabant P 601 RS', 'Ferrari F2004')
check('tower, car column full (auto size)', ok and h, (not ok and tostring(err)) or miss)
S.towerFirstName, S.towerInitials = false, true
ok, err = draw(script.windowTower)
h, miss = has('PS', 'PV', 'LM')
check('tower, initials still work', ok and h, (not ok and tostring(err)) or miss)
S.towerInitials = false
App.setTowerColumn('car', false)
ok, err = draw(script.windowTower)
h, miss = has('Philip Stuyck', 'Lars Mars')
check('tower, full names, no car', ok and h and not drawn['F2004'] and not drawn['Ferrari F2004'], (not ok and tostring(err)) or miss)

-- relative
S.relFirstName, S.relInitials, S.relCar, S.relAhead, S.relBehind = true, false, 'short', 3, 3
ok, err = draw(script.windowRelative)
h, miss = has('Lars', 'P 601 RS', 'F2004')
check('relative, first names and short car', ok and h and not drawn['Lars Mars'], (not ok and tostring(err)) or miss)
S.relCar, S.relAutoSize = 'full', true
ok, err = draw(script.windowRelative)
h, miss = has('Trabant P 601 RS', 'Ferrari F2004')
check('relative, full car (auto size)', ok and h, (not ok and tostring(err)) or miss)

-- main window
S.clsCar = 'short'
ok, err = draw(script.windowMain)
h, miss = has('Car', 'P 601 RS', 'F2004', 'Philip Stuyck')
check('main window, car column short (full driver names)', ok and h, (not ok and tostring(err)) or miss)
S.clsCar = 'full'
ok, err = draw(script.windowMain)
h, miss = has('Trabant P 601 RS', 'Ferrari F2004')
check('main window, car column full', ok and h, (not ok and tostring(err)) or miss)
S.order = 'best'
ok, err = draw(script.windowMain)
h, miss = has('Trabant P 601 RS')
check('main window by best lap, car column', ok and h, (not ok and tostring(err)) or miss)

-- the brand alone
S.order = 'auto'
S.towerCar, S.relCar, S.clsCar = 'brand', 'brand', 'brand'
App.setTowerColumn('car', true)
ok, err = draw(script.windowTower)
h, miss = has('Trabant', 'Ferrari')
check('tower, car column brand', ok and h and not drawn['F2004'], (not ok and tostring(err)) or miss)
ok, err = draw(script.windowRelative)
h, miss = has('Trabant', 'Ferrari')
check('relative, car column brand', ok and h, (not ok and tostring(err)) or miss)
ok, err = draw(script.windowMain)
h, miss = has('Trabant', 'Ferrari')
check('main window, car column brand', ok and h, (not ok and tostring(err)) or miss)

-- gear: R, N and a number, '-' when the game gives none
cars[0].gear, cars[1].gear, cars[2].gear, cars[3].gear = -1, 0, 37, nil      -- (37: a text no other cell has)
for _ = 1, 3 do now = now + 0.1; script.update(0.1) end
S.clsGear = true
App.setTowerColumn('towerGear', true)
ok, err = draw(script.windowTower)
h, miss = has('Gear', 'R', 'N', '37', '-')
check('tower, gear column', ok and h, (not ok and tostring(err)) or miss)
ok, err = draw(script.windowMain)
h, miss = has('Gear', 'R', 'N', '37')
check('main window, gear column', ok and h, (not ok and tostring(err)) or miss)
S.order = 'best'
ok, err = draw(script.windowMain)
h, miss = has('Gear', 'R', 'N', '37')
check('main window by best lap, gear column', ok and h, (not ok and tostring(err)) or miss)
S.clsGear = false
App.setTowerColumn('towerGear', false)
ok, err = draw(script.windowTower)
check('tower without gear column', ok and not drawn['Gear'], (not ok and tostring(err)) or nil)

print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
