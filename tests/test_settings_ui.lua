-- The settings windows (0.42): tabs, a tooltip on every control, choices on one line, the
-- shared settings in the main window's tab Settings, and the relative window's title line.
--   luajit tests/test_settings_ui.lua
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
for i = 0, N - 1 do truth[i] = 2 - i * 0.03; cars[i].splinePosition = truth[i] % 1; cars[i].lapCount = 1 end
for _ = 1, 20 do now = now + 0.1; script.update(0.1) end

-- record tabs, controls and tooltips
local tabs, controls, tips, untipped, last = {}, 0, 0, {}, nil
local click = nil                         -- label of a control that "is clicked"
local function control(label)
  if last and not last.tipped then untipped[#untipped + 1] = last.label end
  controls = controls + 1
  last = { label = label, tipped = false }
  return label == click
end
ui.tabBar = function(id, fn) fn() end
ui.tabItem = function(name, fn) tabs[#tabs + 1] = name; fn() end
ui.checkbox = function(label) return control(label) end
ui.radioButton = function(label) return control(label) end
ui.button = function(label) return control(label) end
ui.slider = function(label, v) control(label); return v, false end
ui.itemHovered = function() return true end
ui.setTooltip = function() tips = tips + 1; if last then last.tipped = true end end
local function settingsOf(fn)
  tabs, controls, tips, untipped, last = {}, 0, 0, {}, nil
  local ok, err = pcall(fn, 0.1)
  if last and not last.tipped then untipped[#untipped + 1] = last.label end
  return ok, err
end

-- tower
S.towerStyle = 'positions'
local ok, err = settingsOf(script.windowTowerSettings)
check('tower settings: tabs View, Columns, Gaps, Window', ok and table.concat(tabs, ',') == 'View,Columns,Gaps,Window',
  ok and table.concat(tabs, ',') or tostring(err))
check('tower settings: a tooltip on every control', #untipped == 0 and controls > 40,
  controls .. ' controls, without tooltip: ' .. table.concat(untipped, ' '))
-- relative
ok, err = settingsOf(script.windowRelativeSettings)
check('relative settings: tabs Cars, Show, Gaps, Window', ok and table.concat(tabs, ',') == 'Cars,Show,Gaps,Window',
  ok and table.concat(tabs, ',') or tostring(err))
check('relative settings: a tooltip on every control', #untipped == 0 and controls > 25,
  controls .. ' controls, without tooltip: ' .. table.concat(untipped, ' '))
-- main window: the tab Settings
ok, err = settingsOf(App.drawSharedSettings)
check('main window tab Settings: order, time gaps, units, sectors', ok and controls >= 10 and #untipped == 0,
  controls .. ' controls, without tooltip: ' .. table.concat(untipped, ' '))
ok, err = settingsOf(script.windowMain)
check('main window: tab Settings among the tabs', ok and table.concat(tabs, ','):find('Settings', 1, true) ~= nil,
  table.concat(tabs, ','))

-- a choice on one line sets the settings: names (two settings), interval, order
click = 'First##towerInitialsNamesfirst'
S.towerInitials, S.towerFirstName = true, false
settingsOf(script.windowTowerSettings)
check('names: First sets first names and clears initials', S.towerFirstName == true and S.towerInitials == false)
click = 'Best lap##orderbest'
settingsOf(App.drawSharedSettings)
check('order: Best lap in the tab Settings', S.order == 'best')
click = 'Feet##feettrue'
settingsOf(App.drawSharedSettings)
check('units: Feet', S.feet == true)
click = 'To the next car##relGapNexttrue'
settingsOf(script.windowRelativeSettings)
check('relative gap: to the next car', S.relGapNext == true)
click = '+##relBlueFlashS'
S.relBlueFlash, S.relBlueFlashS = true, 1.0
settingsOf(script.windowRelativeSettings)
check('relative blue flash: + goes to 1.5 s', math.abs(S.relBlueFlashS - 1.5) < 1e-9, S.relBlueFlashS)
click = nil
S.order, S.feet, S.relGapNext = 'auto', false, false

-- relative title line
local drawn = {}
ui.dwriteDrawText = function(t) drawn[t] = true end
ui.textColored = function(t) drawn[t] = true end
ui.itemHovered = function() return false end
sim.focusedCar = 5
S.relHeader, S.relTime, S.relDistance = true, true, true
pcall(script.windowRelative, 0.1)
check('relative title line on: Driver, Time, Dist', drawn['Driver'] and drawn['Time'] and drawn['Dist'])
drawn = {}
S.relHeader = false
pcall(script.windowRelative, 0.1)
check('relative title line off', not drawn['Driver'] and not drawn['Time'])

print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
