-- An offline race against AI from the grid (the user's race in 0.32): the AI cars have no
-- distance driven (AC keeps it for the player's car only), every car counts as "in the pits"
-- on the grid before the start, and the grid lies behind the line at
-- different distances. Checks: the order and laps in lap 1 (0.32 put every AI car a lap back in
-- the second half of lap 1), no pit stops at the start (0.32: one for every car), tyre laps
-- equal for every car (line crossings), and an early fuel estimate.
--   luajit tests/race_start.lua
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path

local V = {}
V.__index = V
V.__add = function(a, b) return vec2(a.x + b.x, a.y + b.y) end
function vec2(x, y) return setmetatable({ x = x or 0, y = y or 0 }, V) end
function vec3(x, y, z) return { x = x, y = y, z = z, set = function() end } end
function rgbm(r, g, b, m) return {} end

local N = 24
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
  print(string.format('%-55s %s%s', label, ok and 'OK' or 'WRONG', info and ('  ' .. info) or ''))
  if not ok then failures = failures + 1 end
end

-- race session, cars on the grid behind the line, "in the pits", standing
sim.currentSessionIndex, sim.raceSessionType, sim.isSessionStarted = 2, 3, false
local grid = {}
for i = 0, N - 1 do
  grid[i] = -(0.002 + i * 0.004)              -- 7 m, 22 m, 37 m ... behind the line
  truth[i] = grid[i]
  local c = cars[i]
  c.splinePosition, c.lapCount, c.isInPitlane, c.speedKmh = truth[i] % 1, 0, true, 0
  c.distanceDrivenSessionKm = (i == 0) and 0.0001 or 0        -- only the player's car has it
  c.fuel = 60
  c.previousLapTimeMs, c.bestLapTimeMs = 0, 0
  -- the game's own estimate for the player's car, far too high (less than a lap left in the
  -- user's race): not used
  if i == 0 then c.fuelPerLap = 75 end
end
callbacks.session = callbacks.session or function() end
local function step(speeds)
  for i = 0, N - 1 do
    truth[i] = truth[i] + speeds[i]
    local c = cars[i]
    c.splinePosition = truth[i] % 1
    c.lapCount = math.max(0, math.floor(truth[i]))
    c.speedKmh = speeds[i] > 0 and 160 or 0
    if i == 0 then c.distanceDrivenSessionKm = math.max(0.0001, (truth[i] - grid[i]) * 3.7) end
    c.fuel = 60 - (truth[i] - grid[i]) * 2.5
  end
  now = now + 0.1
  script.update(0.1)
end
local zero, speeds = {}, {}
for i = 0, N - 1 do zero[i] = 0; speeds[i] = 0.0011 - i * 0.00001 end
for _ = 1, 30 do step(zero) end
local stopsOk = true
for _, r in ipairs(cls.rows) do if (r.stops or 0) ~= 0 then stopsOk = false end end
check('on the grid: order and no stops', stopsOk and cls.rows[1].index == 0 and cls.rows[N].index == N - 1)

-- start: the cars leave the "pits" (the grid) a few metres after they move
sim.isSessionStarted = true
local function rowsOk()
  local ok = true
  for k, r in ipairs(cls.rows) do
    if k > 1 and truth[cls.rows[k - 1].index] < truth[r.index] then ok = false end
    if r.lap ~= math.max(1, math.floor(truth[r.index]) + 1) then ok = false end
  end
  return ok
end
local lap1Ok, firstFuel, fuelBad = true, nil, 0
for n = 1, 1700 do
  for i = 0, N - 1 do if truth[i] - grid[i] > 0.002 then cars[i].isInPitlane = false end end
  step(speeds)
  local leaderP = truth[0]
  if leaderP > 0.05 and leaderP < 0.98 and not rowsOk() then lap1Ok = false end
  -- fuel: laps left from about a fifth of a lap on, within 3 % of the truth
  for _, r in ipairs(cls.rows) do
    if r.fuelLaps then
      local driven = truth[r.index] - grid[r.index]
      if not firstFuel then firstFuel = driven end
      local expected = cars[r.index].fuel / 2.5
      if math.abs(r.fuelLaps - expected) > expected * 0.03 then fuelBad = fuelBad + 1 end
    end
  end
  if n == 400 then
    local tyre0 = true
    for _, r in ipairs(cls.rows) do if r.tyreLaps ~= 0 then tyre0 = false end end
    check('lap 1 (leader at ' .. string.format('%.2f', truth[0]) .. '): tyre laps 0 for every car', tyre0)
  end
end
check('lap 1: order and laps right all lap (AI without distance)', lap1Ok)
stopsOk = true
for _, r in ipairs(cls.rows) do if (r.stops or 0) ~= 0 then stopsOk = false end end
check('after the start: no pit stops', stopsOk)
local tyreOk, tyreInfo = true, {}
for _, r in ipairs(cls.rows) do
  local want = math.max(0, math.floor(truth[r.index]))
  if r.tyreLaps ~= want then tyreOk = false end
  tyreInfo[#tyreInfo + 1] = r.tyreLaps
end
check(string.format('lap 2 (leader at %.2f): tyre laps = laps completed', truth[0]), tyreOk, table.concat(tyreInfo, ' '))
check('fuel: first estimate after about a fifth of a lap', firstFuel ~= nil and firstFuel >= 0.19 and firstFuel < 0.25,
  string.format('%.3f laps driven', firstFuel or -1))
check('fuel: every estimate within 3 %', fuelBad == 0, fuelBad .. ' off')

-- a real pit stop later: counted, tyre laps start again
for _ = 1, 200 do step(speeds) end
cars[5].isInPitlane = true
local s5 = speeds[5]
for _ = 1, 20 do step(speeds) end
speeds[5] = 0
for _ = 1, 30 do step(speeds) end
speeds[5] = s5
for _ = 1, 20 do step(speeds) end
cars[5].isInPitlane = false
for _ = 1, 10 do step(speeds) end
local r5
for _, r in ipairs(cls.rows) do if r.index == 5 then r5 = r end end
check('a pit stop in the race: 1 stop, tyre laps 0', r5.stops == 1 and r5.tyreLaps == 0,
  'stops ' .. tostring(r5.stops) .. ', tyre laps ' .. tostring(r5.tyreLaps))

-- live: a car jumps 0.3 lap ahead (a teleport, reported by the game): no sector time over it
local s7 = speeds[7]
for _ = 1, 300 do step(speeds) end
truth[7] = truth[7] + 0.3
if callbacks.jumped then callbacks.jumped(7) end
for _ = 1, 1500 do step(speeds) end
local lapS = 0.1 / s7
local shortest, count7, off = math.huge, 0, 0
for _, ks in pairs(App.liveSectors[7] or {}) do
  for _, e in pairs(ks) do
    count7 = count7 + 1
    shortest = math.min(shortest, e.s)
    if math.abs(e.s - lapS / 3) > 0.5 then off = off + 1 end
  end
end
check('live: a car jumps 0.3 lap ahead: no sector time over the jump', count7 > 0 and off == 0,
  string.format('%d sectors, %d off, shortest %.1f s (a third of a lap: %.1f s)', count7, off, shortest, lapS / 3))

print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
