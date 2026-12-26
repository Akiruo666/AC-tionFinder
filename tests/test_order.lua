-- The classification order (setting 'order'): Automatic by session type (live from the game,
-- in replays from the letter in the file name or, for a renamed file, from the start of the
-- field), and what the tower shows ordered by best lap.
--   luajit tests/test_order.lua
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
local failures = 0
local function check(label, ok, info)
  print(string.format('%-62s %s%s', label, ok and 'OK' or 'WRONG', info and ('  ' .. info) or ''))
  if not ok then failures = failures + 1 end
end
-- every car drives; best laps differ, car 4 has none
for i = 0, N - 1 do
  truth[i] = 2 + i * 0.03
  cars[i].bestLapTimeMs = (i == 4) and 0 or (90000 + ((i * 7) % N) * 211)
  cars[i].previousLapTimeMs = cars[i].bestLapTimeMs
end
local function run(n)
  for _ = 1, n or 5 do
    for i = 0, N - 1 do
      truth[i] = truth[i] + 0.001
      cars[i].splinePosition, cars[i].lapCount = truth[i] % 1, math.floor(truth[i])
    end
    now = now + 0.1
    script.update(0.1)
  end
end

-- live
App.settings.order = 'auto'
sim.raceSessionType, sim.currentSessionIndex = 2, 1          -- qualifying
run(20)
check('live qualifying, Automatic: best lap', App.bestLapOrder())
sim.raceSessionType, sim.currentSessionIndex = 1, 0          -- practice
run(20)
check('live practice, Automatic: best lap', App.bestLapOrder())
sim.raceSessionType, sim.currentSessionIndex = 3, 2          -- race
run(20)
check('live race, Automatic: on track', not App.bestLapOrder())
App.settings.order = 'best'
check('live race, Best lap chosen: best lap', App.bestLapOrder())
App.settings.order = 'track'
sim.raceSessionType, sim.currentSessionIndex = 2, 1
run(20)
check('live qualifying, On track chosen: on track', not App.bestLapOrder())

-- replays: the letter in the file name, else the start of the field
App.settings.order = 'auto'
sim.isReplayActive = true
local function replayKind(path, raceLike)
  App.rf.path = path
  App.lapData.state, App.lapData.raceLike = 'ready', raceLike
  return App.replaySessionKind(), App.bestLapOrder()
end
local k, best = replayKind('C:/x/AC_221226-223414_R_tmm_trabant_601_knockhill2017_knockhill.acreplay')
check('replay AC_..._R_...: race, on track', k == 3 and not best)
k, best = replayKind('C:/x/AC_221226-223414_Q_tmm_trabant_601_knockhill2017_knockhill.acreplay', true)
check('replay AC_..._Q_... (the letter wins over the start): best lap', k == 2 and best)
k, best = replayKind('C:/x/AC_221226-223414_P_tmm_trabant_601_knockhill2017_knockhill.acreplay')
check('replay AC_..._P_...: practice, best lap', k == 1 and best)
k, best = replayKind('C:/x/my race.acreplay', true)
check('renamed replay, field started at once: race, on track', k == 3 and not best)
k, best = replayKind('C:/x/my session.acreplay', false)
check('renamed replay, cars left at different times: best lap', k == -1 and best)
k, best = replayKind('C:/x/my session.acreplay', nil)
check('renamed replay, not known: on track', k == nil and not best)
check('header of a renamed practice/qualifying replay', (function()
  App.rf.path, App.lapData.raceLike = 'C:/x/my session.acreplay', false
  local left = App.towerHeader(cls.rows)
  return left == 'PRACTICE / QUALIFYING' end)())

-- the tower ordered by best lap
App.settings.order = 'best'
run(5)
local rows = App.bestLapRows()
local orderOk, gapsOk = true, true
for kk, r in ipairs(rows) do
  if r.pos ~= kk then orderOk = false end
  if kk > 1 and rows[kk - 1].bestMs and r.bestMs and rows[kk - 1].bestMs > r.bestMs then orderOk = false end
  local gap = App.towerGap(r)
  if kk == 1 then
    if gap ~= App.fmtLapTime(r.bestMs) then gapsOk = false end
  elseif r.bestMs then
    if gap ~= App.fmtLapDelta(r.bestMs - rows[kk - 1].bestMs) then gapsOk = false end
  elseif gap ~= '-' then gapsOk = false end
end
check('tower by best lap: positions in best-lap order', orderOk)
check('tower by best lap: leader its time, others the difference', gapsOk,
  App.towerGap(rows[1]) .. ' / ' .. App.towerGap(rows[2]))
check('tower by best lap: the car without a lap last', rows[#rows].index == 4 and App.towerGap(rows[#rows]) == '-')
check('tower by best lap: no gap colours or trend arrows', (function()
  for _, r in ipairs(rows) do if r.level or r.trend then return false end end
  return true end)())
local okDraw, errDraw = pcall(script.windowTower, 0.1)
check('tower draws ordered by best lap', okDraw, not okDraw and tostring(errDraw) or nil)
local okMain, errMain = pcall(script.windowMain, 0.1)
check('main window draws ordered by best lap', okMain, not okMain and tostring(errMain) or nil)

print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
