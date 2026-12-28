-- AC-tionFinder: The classification: lap counting, timing gaps, trends, pit stops (SPEC 5, 6, 11).
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-------------------------------------------------------------------------------- live classification (SPEC 5.1)

-- Progress = laps + spline position. Every car has its own lap counter here:
--  * it starts from the game's lap count (-1 for a car on the grid behind the line);
--  * it counts crossings of the line itself (spline position from > 0.8 to < 0.2, or back),
--    because the game's lap count changes a moment before or after the spline wraps, and
--    in replays it never changes for online cars;
--  * live, it takes the game's lap count again whenever they differ away from the line
--    (after a teleport to the pits, a new session, a counting error);
--  * it is cleared on a new session, a replay start/stop/jump, a car teleport and when a
--    driver connects or disconnects (their car slot is reused).
tracking = {}        -- car index -> { laps = own lap counter, spline = last spline }
lastTrackFrame = nil

-- A car that teleports (back to the pits, a reset) lands somewhere else on the lap,
-- often just before the line, and would jump to the top. Until it is out of the pits
-- and driving again, it keeps the progress it had on the track (`pitHold`).
lastOnTrack = {}     -- car index -> progress at the last update on the track
pitHold = {}         -- car index -> progress kept while back in the pits
lastPos = {}         -- car index -> { x, y, z } at the last update
TELEPORT_M = 80      -- more than this between two updates (0.1 s) is a teleport

-- Live history of every car's progress for the timing gaps (src/timing.lua): about
-- 200 s at 10 updates a second. The clock is the simulation time (stops when paused,
-- follows replay slow motion).
history = {}         -- car index -> ring buffer
simClock = 0

-- Pit stops and tyres per car (see updatePitStats) and the gaps measured at the sector
-- lines for the trend arrows (see updateSectorTrends).
pitStats = {}        -- car index -> { stops, fit (progress when the tyres were fitted), ... }
fuelStats = {}       -- car index -> { last, frozenS, lapFuel, lap, perLap } (see updateFuel)
sectorGaps = {}      -- car behind -> { [car ahead] = { prev = s, cur = s } }
lastSector = {}      -- car index -> sector it was in at the last update

function resetTracking()
  tracking = {}
  lastTrackFrame = nil
  lastOnTrack, pitHold, lastPos = {}, {}, {}
  history = {}
  pitStats, sectorGaps, lastSector = {}, {}, {}
  fuelStats = {}
  if resetSectorTimes then resetSectorTimes() end
end

-- Live: when a car last teleported (simClock), so no sector time is taken over it.
lastTeleportClock = {}
function markTeleport(index)
  lastTeleportClock[index] = simClock
  if pitHold[index] == nil and lastOnTrack[index] ~= nil then pitHold[index] = lastOnTrack[index] end
end

function resetCar(index)
  if type(index) == 'number' then tracking[index] = nil end
end

function carTeleported(index)
  if type(index) ~= 'number' then return end
  markTeleport(index)
  tracking[index] = nil
end

-- Events that make the counted laps invalid. Every call is guarded: older CSP versions
-- may lack some of them (the CSP check tab lists which ones are there).
events = {}
function listen(name, ...)
  if not hasFunction(ac, name) then events[name] = false return end
  local ok = pcall(ac[name], ...)
  events[name] = ok
end
listen('onReplay', function(event)
  if event == 'jump' or event == 'start' or event == 'stop' then resetTracking() end
end)
listen('onSessionStart', function() resetTracking() end)
listen('onCarJumped', -1, carTeleported)
function newDriver(index)
  if type(index) ~= 'number' then return end
  tracking[index], lastOnTrack[index], pitHold[index], lastPos[index] = nil, nil, nil, nil
  history[index] = nil
  pitStats[index], sectorGaps[index], lastSector[index] = nil, nil, nil
  fuelStats[index] = nil
  if forgetSectorCar then forgetSectorCar(index) end
  for _, byAhead in pairs(sectorGaps) do byAhead[index] = nil end
end
listen('onClientConnected', newDriver)
listen('onClientDisconnected', newDriver)

-- Session change without the event (older CSP): watch the session index and type.
session = { index = nil, kind = nil, changes = 0 }
function checkSession()
  local index, kind = field(sim, 'currentSessionIndex'), field(sim, 'raceSessionType')
  if index ~= session.index or kind ~= session.kind then
    if session.index ~= nil or session.kind ~= nil then session.changes = session.changes + 1 end
    session.index, session.kind = index, kind
    resetTracking()
  end
end

SESSION_NAMES = { [0] = 'Session', 'Practice', 'Qualifying', 'Race', 'Hotlap', 'Time attack', 'Drift', 'Drag' }
function isRaceSession()
  return session.kind == 3
end
function sessionName()
  return SESSION_NAMES[session.kind or 0] or 'Session'
end

-- Session type of the replay that plays: from the letter in the file name (AC_221226-223414_R_...:
-- R race, Q qualifying, P practice); for a renamed file from the replay itself (a race starts
-- with nearly the whole field moving at once): 3 race, -1 "not a race" (practice or
-- qualifying), nil when not known. Second value: where it came from.
REPLAY_LETTERS = { R = 3, Q = 2, P = 1 }
function replaySessionKind()
  local name = rf and rf.path
  if not name then
    local ok, n = pcall(ac.getReplayFilename)
    name = ok and n or nil
  end
  if type(name) == 'string' then
    local base = name:match('([^/\\]+)$') or name
    local letter = base:match('^AC_%d+%-%d+_(%u)_')
    if letter and REPLAY_LETTERS[letter] then return REPLAY_LETTERS[letter], 'file name' end
  end
  if lapData.state == 'ready' and lapData.raceLike ~= nil then
    return lapData.raceLike and 3 or -1, 'start of the field'
  end
  return nil
end

-- Session type now: live from the game, in replays as above.
function currentSessionKind()
  if replayActive() then return replaySessionKind() end
  return session.kind
end

function sessionLabel(kind)
  if kind == -1 then return 'Practice / qualifying' end
  return SESSION_NAMES[kind or 0] or 'Session'
end

-- Classification by best lap? Setting 'order': 'best', 'track', or 'auto' = best lap in practice,
-- qualifying, hotlap and time attack, on track in a race and when the type is not known.
function bestLapOrder()
  if settings.order == 'best' then return true end
  if settings.order == 'track' then return false end
  local kind = currentSessionKind()
  return kind == -1 or kind == 1 or kind == 2 or kind == 4 or kind == 5
end

-- Rows of the tower ordered by best lap: the same rows, with the position in that order and no
-- gaps on the track (the tower shows the difference in best lap instead, see towerGap).
local BEST_FIELDS = { level = true, trend = true, trendAt = true, trendGap = true, aheadLaps = true, aheadS = true,
  aheadM = true, leaderLaps = true, leaderS = true }
function bestLapRows()
  local out = {}
  for k, row in ipairs(cls.timeRows) do
    out[k] = setmetatable({ pos = row.timePos, bestMode = true, trackPos = row.pos }, { __index = function(_, key)
      if BEST_FIELDS[key] then return nil end
      return row[key]
    end })
  end
  return out
end

-- Laps from the replay file (filled by the lap job further down): per car the progress
-- over the race (laps + fraction along the AI line) at every `step`-th frame. With it,
-- the lap of every car is known right after a jump, also for online cars whose lap count
-- is not in the replay.
lapData = { state = 'none', percent = 0, message = nil, step = 3, count = 0, progress = {}, crossings = {} }

-- Race progress of a car at the current replay frame from the replay file, or nil.
function fileProgress(index)
  if lapData.state ~= 'ready' or not replayActive() then return nil end
  local prog = lapData.progress[index]
  local frame = field(sim, 'replayCurrentFrame')
  if not prog or type(frame) ~= 'number' or lapData.count < 2 then return nil end
  local k = frame / lapData.step
  local k0 = math.max(0, math.min(lapData.count - 2, math.floor(k)))
  local w = math.max(0, math.min(1, k - k0))
  local a, b = prog[k0], prog[k0 + 1]
  if a ~= a then return nil end            -- NaN: the car was not on track yet
  if b ~= b then b = a end
  return a + (b - a) * w
end

function carProgress(car, index, lengthM)
  local spline = field(car, 'splinePosition') or 0
  local fp = fileProgress(index)
  if fp then
    -- lap from the file, exact position within the lap from the game
    return math.floor(fp - spline + 0.5) + spline
  end
  -- The game's lap count, -1 for a car on the grid behind the line before lap 1.
  local gameLaps = field(car, 'lapCount') or 0
  if gameLaps == 0 and spline > 0.5 then
    if isRaceSession() and field(sim, 'isSessionStarted') == false then
      gameLaps = -1
    elseif lengthM > 0 then
      -- (the app opened after the start, car still on lap 1 behind the line). Only with a known
      -- distance: AC keeps it for the player's car only, AI cars have 0, which put every AI car a
      -- lap back in the second half of lap 1 (the user's offline race, 0.32).
      local km = field(car, 'distanceDrivenSessionKm')
      if type(km) == 'number' and km > 0 and km * 1000 < spline * lengthM * 0.5 then gameLaps = -1 end
    end
  end
  local t = tracking[index]
  if not t then
    t = { laps = gameLaps, spline = spline }
    tracking[index] = t
  else
    if t.spline > 0.8 and spline < 0.2 then t.laps = t.laps + 1
    elseif t.spline < 0.2 and spline > 0.8 then t.laps = t.laps - 1 end
    t.spline = spline
    -- Live the game's count is right away from the line. (In a replay it is not.)
    if not replayActive() and t.laps ~= gameLaps and spline > 0.1 and spline < 0.9 then t.laps = gameLaps end
  end
  return t.laps + spline
end

-- Estimated time for the car behind to cover `dp` laps of progress.
-- Estimated time for the car behind to cover `dp` laps of progress: distance / speed of
-- the car behind; when that car is (nearly) stopped, the speed of the car ahead.
function estimateSeconds(dp, row, lengthM, aheadRow)
  if lengthM <= 0 then return nil end
  local metres = dp * lengthM
  if metres < 400 or not row.refLapMs then
    local v = row.speedKmh
    if v < 15 and aheadRow and aheadRow.speedKmh >= 15 then v = aheadRow.speedKmh end
    if v < 15 then return nil end
    return metres / (v / 3.6)
  end
  return dp * row.refLapMs / 1000
end

-- Speed of a car at the current replay frame from the positions in the replay file
-- (works while the replay is paused, when the game may report 0), or nil.
function fileSpeedKmh(index)
  local pos = lapData.positions
  if lapData.state ~= 'ready' or not pos or not replayActive() then return nil end
  local c = pos.cars[index]
  local frame = field(sim, 'replayCurrentFrame')
  if not c or type(frame) ~= 'number' or pos.count < 2 or not lapData.sampleS then return nil end
  local k = math.max(0, math.min(pos.count - 2, math.floor(frame / pos.step)))
  if (c.x[k] == 0 and c.z[k] == 0) or (c.x[k + 1] == 0 and c.z[k + 1] == 0) then return nil end
  local dx, dy, dz = c.x[k + 1] - c.x[k], c.y[k + 1] - c.y[k], c.z[k + 1] - c.z[k]
  local d = math.sqrt(dx * dx + dy * dy + dz * dz)
  if d > 15 then return nil end                     -- teleport
  return d / lapData.sampleS * 3.6
end

-- The replay file has the progress of every car: then the timing gaps come from it (exact,
-- also right after a jump); otherwise from the live history.
function fileTiming()
  return Timing ~= nil and lapData.state == 'ready' and replayActive() and lapData.sampleS ~= nil
end

-- How long ago the car of `aheadRow` was at progress `target` (laps + fraction), or nil
-- when the history does not go back that far.
-- The replay frame of the last classification update: the progress values of the rows
-- belong to that moment, so the timing must use it too (with the current frame the gaps
-- crept a frame further every screen frame and jumped back at every update: flicker).
timingFrame = nil

function secondsSince(aheadRow, target)
  if not Timing or target == nil or target ~= target then return nil end
  if fileTiming() then
    local prog = lapData.progress[aheadRow.index]
    local frame = timingFrame or field(sim, 'replayCurrentFrame')
    if not prog or type(frame) ~= 'number' then return nil end
    local kNow = frame / lapData.step
    local t = Timing.timeAtArray(prog, lapData.count, lapData.sampleS, kNow, target)
    return t and kNow * lapData.sampleS - t or nil
  end
  local h = history[aheadRow.index]
  if not h then return nil end
  local t = Timing.timeAt(h, target)
  local now = Timing.latest(h)
  return (t and now) and now - t or nil
end

-- Time gap between a car behind and a car ahead that is `dp` laps of progress further:
-- with the timing method how long ago the car ahead was where the car behind is now,
-- otherwise (or when that is not known yet) the estimate distance / speed.
function gapSeconds(dp, behindRow, aheadRow, lengthM)
  if settings.gapMethod == 'timing' and aheadRow.tprog then
    local g = secondsSince(aheadRow, aheadRow.tprog - dp)
    if g and g >= 0 then return g, true end
  end
  return estimateSeconds(dp, behindRow, lengthM, aheadRow), false
end

-- Last and best lap of a car from the replay file, up to the moment `nowS` (seconds into
-- the replay), so no lap from later in the replay shows. Laps under 10 s (a glitch) are
-- left out. Returns lastMs, bestMs (or nil).
MIN_LAP_S = 10
-- Whether a car's drive between replay times a and b (s) was broken by a teleport or a gap in
-- the data (lapData.breaks, from ReplayFile.findBreaks): then a lap or sector time over it is
-- not real. A line crossed during the jump itself (between the two samples) counts as broken too.
function brokenBetween(index, a, b)
  for _, br in ipairs(lapData.breaks and lapData.breaks[index] or {}) do
    if br[1] >= b then return false end
    if br[2] > a then return true end
  end
  return false
end

function fileLapTimes(index, nowS)
  local out = lapData.crossings and lapData.crossings[index]
  if not out then return nil end
  local last, best = nil, nil
  local n = 1
  while out[n] ~= nil and out[n] <= nowS do
    if out[n - 1] ~= nil then
      local lap = out[n] - out[n - 1]
      if lap >= MIN_LAP_S and not brokenBetween(index, out[n - 1], out[n]) then
        last = lap
        if not best or lap < best then best = lap end
      end
    end
    n = n + 1
  end
  return last and math.floor(last * 1000 + 0.5) or nil, best and math.floor(best * 1000 + 0.5) or nil
end

-- Pit stops and laps on the current tyres. A stop is counted when a car leaves the pit
-- lane after it stood still there (a drive-through does not count). The game does not tell
-- whether tyres were changed, so every stop and every change of compound starts the tyre age
-- again. The age is in laps of progress since then (from the moment the app first saw the
-- car, after a session start or a replay jump).
-- Fuel in the tank and laps it lasts. CSP gives `car.fuel` for every car, but for other
-- players online and in replays it is probably not real (AC may not send it): a value that
-- stays exactly the same for 20 s while the car drives counts as unknown. Fuel per lap: the
-- game's own estimate when there is one (only the player's car), otherwise measured from lap
-- to lap (fuel at the line minus fuel at the next line). Refuelling starts the measuring again.
local FUEL_FROZEN_S = 20
-- Fuel per lap from the fuel used over the distance driven (progress), so an estimate is there
-- soon after the start instead of after two line crossings (0.32 needed two crossings, and the
-- lap 1 error then gave values like 69 laps left):
-- * from FUEL_FIRST_LAPS of a lap driven since the reference (the first known value, or the
--   last refuelling): (fuel at the reference - fuel now) / distance;
-- * from one lap on: over the last lap (points every FUEL_POINT_LAPS of a lap).
-- A jump of the progress (replay jump, teleport) starts again. The same for every car: the
-- game's own estimate for the player's car (car.fuelPerLap) was at times far too high (less than
-- one lap left in the user's race, 0.33); it is still shown in the CSP check tab.
FUEL_FIRST_LAPS = 0.2
FUEL_POINT_LAPS = 0.05

function updateFuel(rows, dtS)
  for _, row in ipairs(rows) do
    local fuel = row.fuelRaw
    local st = fuelStats[row.index]
    if not st then st = { frozenS = 0 }; fuelStats[row.index] = st end
    if type(fuel) == 'number' and fuel > 0 then
      if st.last and math.abs(fuel - st.last) < 1e-4 then
        if row.speedKmh > 30 then st.frozenS = st.frozenS + dtS end
      else
        st.frozenS = 0
      end
      local p = row.progress
      local restart = st.last == nil or fuel > st.last + 0.5                          -- first value or refuelled
        or (st.lastP ~= nil and (p < st.lastP - 0.01 or p > st.lastP + 0.3))      -- jump or teleport
      st.last, st.lastP = fuel, p
      local known = st.frozenS < FUEL_FROZEN_S
      if restart or not st.points then
        st.points, st.perLap = { { p = p, f = fuel } }, nil
      elseif known then
        local pts = st.points
        if p - pts[#pts].p >= FUEL_POINT_LAPS then pts[#pts + 1] = { p = p, f = fuel } end
        -- keep one point at or just before a lap ago
        while #pts > 2 and pts[2].p <= p - 1 do table.remove(pts, 1) end
        local ref = pts[1]
        local dist = p - ref.p
        if dist >= FUEL_FIRST_LAPS and ref.f - fuel > 0.001 then
          st.perLap = (ref.f - fuel) / dist
        end
      end
      if known then
        row.fuel = fuel
        if st.perLap and st.perLap > 0 then row.fuelLaps = fuel / st.perLap end
      end
    end
  end
end

-- Whether a race has not started yet (cars on the grid): live from the game, in replays from
-- the start found in the replay file.
function raceNotStarted()
  if replayActive() then
    local frame = field(sim, 'replayCurrentFrame')
    return lapData.state == 'ready' and lapData.startFrame ~= nil and type(frame) == 'number'
      and frame < lapData.startFrame
  end
  return isRaceSession() and field(sim, 'isSessionStarted') == false
end

-- Completed laps (line crossings) at a progress: the grid behind the line (progress below 0)
-- counts as 0, like the start of lap 1.
local function crossings(progress)
  return math.max(0, math.floor(progress))
end

-- Pit stops and laps on the current tyres. A stop: the car stood still in the pit lane (or in the
-- pits after a teleport) and drove out. Visits that started before the race start (cars on the
-- grid count as "in the pits", and are often put there by a teleport from the pits) are no
-- stops: in 0.32 every car got one at the start. Tyre laps: line crossings since the stop or
-- the start, so every car on the grid has 1 lap after lap 1 (0.32 counted the distance since the
-- start, and cars just before or after the line differed by one lap all race).
function updatePitStats(rows)
  local preStart = raceNotStarted()
  for _, row in ipairs(rows) do
    local st = pitStats[row.index]
    if not st then
      st = { stops = 0, fitLap = crossings(row.progress), compound = row.tyre, inLane = false, stopped = false,
        fileStops = row.fileStops or 0 }
      pitStats[row.index] = st
    end
    if preStart then
      -- on the grid: nothing counts, the tyres are fitted at the start of lap 1
      st.inLane, st.stopped, st.viaTeleport, st.fitLap = false, false, false, 0
      st.startVisit = row.pit or nil
    elseif row.pit then
      st.inLane = true
      if row.speedKmh < 5 then st.stopped = true end
      -- a visit that started with a teleport is counted from the replay (v2), not here
      if row.pitAfterTeleport or (row.fileStops and pitHold[row.index] ~= nil) then st.viaTeleport = true end
    elseif st.inLane or st.startVisit then
      local counts = st.stopped and not st.startVisit and not (st.viaTeleport and row.fileStops)
      if counts then
        st.stops = st.stops + 1
        st.fitLap = crossings(row.progress)
      end
      st.inLane, st.stopped, st.viaTeleport, st.startVisit = false, false, false, nil
    end
    if not row.pit and st.startVisit then st.startVisit = nil end
    if (row.fileStops or 0) > st.fileStops then st.fitLap = crossings(row.progress) end    -- stop from the replay (v2)
    st.fileStops = row.fileStops or 0
    if row.tyre ~= st.compound then
      if st.compound ~= nil then st.fitLap = crossings(row.progress) end
      st.compound = row.tyre
    end
    row.stops = st.stops + (row.fileStops or 0)
    row.tyreLaps = math.max(0, crossings(row.progress) - st.fitLap)
  end
end

-- Sector lines of the track (normalised positions), from CSP; thirds when unknown.
-- The sector lines exactly as CSP gives them (for the CSP check tab), or an empty table.
function rawLapSplits()
  local out = {}
  pcall(function()
    local splits = sim.lapSplits
    for k = 0, #splits - 1 do out[#out + 1] = splits[k] end
  end)
  return out
end

-- A line closer than this to a line kept before it (in either direction around the lap) is
-- dropped: some tracks have two lines a few metres apart at the finish, which made a "sector"
-- of 0.1 s (the user's replay: 4 columns, S1 0.065 / 0.1-0.3 s).
SPLIT_MIN_GAP = 0.01

-- The sector lines used by the app: CSP's order (the first is the finish line), lines that
-- nearly coincide with an earlier one dropped; thirds when the track has none.
function lapSplits()
  local out = {}
  for _, v in ipairs(rawLapSplits()) do
    local near = false
    for _, kept in ipairs(out) do
      local d = math.abs(v - kept) % 1
      if math.min(d, 1 - d) < SPLIT_MIN_GAP then near = true end
    end
    if not near then out[#out + 1] = v end
  end
  if #out == 0 then out = { 0, 1 / 3, 2 / 3 } end
  return out
end

function sectorOf(splits, spline)
  local s = 1
  for k = 2, #splits do
    if spline >= splits[k] then s = k end
  end
  return s
end

-- Trend: every time a car crosses a sector line, the gap from it to every car ahead of it
-- on the track (how long ago that car was here, like F1 timing at a timing loop) is stored;
-- the trend is the change since the previous sector line. Cars in the pits are skipped.
function updateSectorTrends(rows, lengthM)
  local splits = lapSplits()
  for _, x in ipairs(rows) do
    local sector = sectorOf(splits, x.spline)
    local before = lastSector[x.index]
    lastSector[x.index] = sector
    if before ~= nil and before ~= sector and not x.pit then
      local byAhead = sectorGaps[x.index]
      if not byAhead then byAhead = {}; sectorGaps[x.index] = byAhead end
      for _, y in ipairs(rows) do
        if y ~= x then
          local ds = (y.spline - x.spline) % 1
          local entry = byAhead[y.index]
          if y.pit or ds <= 0 then
            byAhead[y.index] = nil
          else
            local g = gapSeconds(ds, x, y, lengthM)
            if g then
              if not entry then entry = {}; byAhead[y.index] = entry end
              -- A pass between the two sector lines: before it, the car right behind was
              -- almost a lap "ahead" on the track (a gap of about a lap time), after it, right
              -- ahead. Comparing those gave a change of about a lap (-56 s in the user's test),
              -- so after a pass the measuring starts again. Cars far ahead and real big gains
              -- (cutting the track) are not affected: no filter on the size of the change.
              if entry.ds and math.abs(ds - entry.ds) > 0.5 then entry.cur = nil end
              entry.ds = ds
              entry.prev, entry.cur = entry.cur, g
              entry.at = clock()           -- when this sector line was crossed (for the flash)
            end
          end
        end
      end
    end
  end
end

-- Change of the gap from car `behind` to car `ahead` between their last two sector lines
-- (negative: the car behind gained), or nil.
function sectorTrend(behind, ahead)
  local byAhead = sectorGaps[behind]
  local e = byAhead and byAhead[ahead]
  if not e or not e.prev or not e.cur then return nil end
  return e.cur - e.prev, e.at, e.cur
end

-- Tyre compound of a car: short name (e.g. 'S', 'M', 'H', 'W') and long name, or nil.
function tyreShortName(index)
  if not hasFunction(ac, 'getTyresName') then return nil end
  local ok, name = pcall(ac.getTyresName, index, -1)
  if ok and type(name) == 'string' and name ~= '' then return name end
  return nil
end

function tyreLongName(index)
  if not hasFunction(ac, 'getTyresLongName') then return nil end
  local ok, name = pcall(ac.getTyresLongName, index, -1, true)
  if ok and type(name) == 'string' and name ~= '' then return name end
  return nil
end

cls = { rows = {}, timeRows = {}, lengthM = 0, updated = -1 }

function updateClassification()
  local lengthM = field(sim, 'trackLengthM') or 0
  cls.lengthM = lengthM

  -- A jump in the replay that ac.onReplay did not report: start the unwrapping again.
  local frame = field(sim, 'replayCurrentFrame')
  if replayActive() and type(frame) == 'number' then
    if lastTrackFrame and math.abs(frame - lastTrackFrame) > 150 then resetTracking() end
    lastTrackFrame = frame
  end

  local rows = {}
  local count = field(sim, 'carsCount') or 0
  for i = 0, count - 1 do
    local ok, car = pcall(ac.getCar, i)
    if ok and car and field(car, 'isActive') ~= false then
      local best = field(car, 'bestLapTimeMs') or 0
      local prev = field(car, 'previousLapTimeMs') or 0
      local progress = carProgress(car, i, lengthM)
      local speedKmh = field(car, 'speedKmh') or 0
      if speedKmh < 15 then speedKmh = fileSpeedKmh(i) or speedKmh end
      local pitField = field(car, 'isInPitlane')
      local inPit = pitField == true or field(car, 'isInPit') == true

      -- teleport seen from the position (also in replays, where the event may not come)
      local pos = field(car, 'position')
      if pos then
        local lp = lastPos[i]
        if lp then
          local dx, dy, dz = pos.x - lp.x, pos.y - lp.y, pos.z - lp.z
          if dx * dx + dy * dy + dz * dz > TELEPORT_M * TELEPORT_M then markTeleport(i) end
        end
        lastPos[i] = { x = pos.x, y = pos.y, z = pos.z }
      end
      -- keep the progress from before the teleport until the car is out of the pits
      local hold = pitHold[i]
      if hold ~= nil and not inPit and speedKmh > 30 then
        pitHold[i], hold = nil, nil
      end
      if hold ~= nil and progress > hold then progress = hold end
      if hold == nil and not inPit then lastOnTrack[i] = progress end

      local row = {
        index = i,
        name = driverName(i),
        progress = progress,
        spline = field(car, 'splinePosition') or 0,
        speedKmh = speedKmh,
        pit = inPit or hold ~= nil,
        refLapMs = (best > 0 and best) or (prev > 0 and prev) or nil,
        bestMs = best > 0 and best or nil,
        lastMs = prev > 0 and prev or nil,
        lapCount = field(car, 'lapCount') or 0,
        tyre = tyreShortName(i),
        fuelRaw = field(car, 'fuel'),
        fuelPerLapGame = field(car, 'fuelPerLap'),
        tyreLong = tyreLongName(i),
        gear = field(car, 'gear'),
        -- (only online: offline AI cars may not count as "connected")
        disconnected = (field(sim, 'isOnlineRace') == true and field(car, 'isConnected') == false) or nil,
      }
      rows[#rows + 1] = row
    end
  end

  -- v2 replays: connected state and returns to the pits from the replay (also right after a jump)
  local frameNow, msNow = field(sim, 'replayCurrentFrame'), frameMs()
  if v2Extra and v2Extra.ready and lapData.state == 'ready' and replayActive() and type(frameNow) == 'number'
      and msNow then
    local nowS = frameNow * msNow / 1000
    for _, row in ipairs(rows) do
      if v2Connected(row.index, nowS) == false then row.disconnected = true end
      local stops, inPits = v2PitInfo(row.index, nowS)
      if stops then
        row.fileStops = stops
        if inPits then row.pit, row.pitAfterTeleport = true, true end
      end
    end
  end

  table.sort(rows, function(a, b)
    if a.progress ~= b.progress then return a.progress > b.progress end
    return a.index < b.index
  end)
  -- disconnected cars at the bottom, in their order
  local connectedRows, offRows = {}, {}
  for _, row in ipairs(rows) do
    if row.disconnected then offRows[#offRows + 1] = row else connectedRows[#connectedRows + 1] = row end
  end
  if #offRows > 0 then
    for _, row in ipairs(offRows) do connectedRows[#connectedRows + 1] = row end
    rows = connectedRows
  end

  -- progress used for the timing gaps: from the replay file when there is one, otherwise
  -- the live progress, which is also kept in the history
  local useFile = fileTiming()
  timingFrame = field(sim, 'replayCurrentFrame')
  for _, row in ipairs(rows) do
    if useFile then
      row.tprog = fileProgress(row.index)
    else
      row.tprog = row.progress
      if Timing then
        local h = history[row.index]
        if not h then h = Timing.newHistory(2048); history[row.index] = h end
        Timing.push(h, simClock, row.progress)
      end
    end
  end

  local leader = rows[1]
  for k, row in ipairs(rows) do
    row.pos = k
    row.lap = math.max(1, math.floor(row.progress) + 1)
    if k > 1 and not row.disconnected then
      local ahead = rows[k - 1]
      local dp = ahead.progress - row.progress
      if dp >= 1 then
        row.aheadLaps = math.floor(dp)
      else
        row.aheadM = lengthM > 0 and dp * lengthM or nil
        -- (side by side the car behind can be a little ahead in the file: then the gap is 0)
        local dpT = useFile and math.max(0, (ahead.tprog or 0) - (row.tprog or 0)) or dp
        row.aheadS, row.aheadTimed = gapSeconds(dpT, row, ahead, lengthM)
      end
      local dl = leader.progress - row.progress
      if dl >= 1 then
        row.leaderLaps = math.floor(dl)
      else
        row.leaderS = gapSeconds(useFile and math.max(0, (leader.tprog or 0) - (row.tprog or 0)) or dl, row, leader,
          lengthM)
      end
      row.level = (not row.aheadLaps) and gapLevel(row.aheadS, row.aheadM) or nil
    end
  end
  -- replays: online cars have no lap times in the file, so they come from the line crossings
  -- (the game's own times, e.g. of the car that recorded the replay, keep priority)
  if useFile and timingFrame and frameMs() then
    local nowS = timingFrame * frameMs() / 1000
    for _, row in ipairs(rows) do
      if not row.lastMs or not row.bestMs then
        local last, best = fileLapTimes(row.index, nowS)
        if not row.lastMs and last then row.lastMs, row.lastFromFile = last, true end
        if not row.bestMs and best then row.bestMs, row.bestFromFile = best, true end
        if not row.refLapMs then row.refLapMs = row.bestMs or row.lastMs end
      end
    end
  end
  pcall(updatePitStats, rows)
  pcall(updateFuel, rows, 0.1)
  if updateSectorRows then
    local okS, errS = pcall(updateSectorRows, rows, useFile)
    if not okS then notice = 'Sector times: ' .. tostring(errS) end
  end
  pcall(updateSectorTrends, rows, lengthM)
  for _, row in ipairs(rows) do
    if row.pos > 1 then row.trend, row.trendAt, row.trendGap = sectorTrend(row.index, rows[row.pos - 1].index) end
  end
  cls.rows = rows

  -- The same cars ordered by best lap (cars without a lap time last).
  local times = {}
  for k, row in ipairs(rows) do times[k] = row end
  table.sort(times, function(a, b)
    if (a.bestMs ~= nil) ~= (b.bestMs ~= nil) then return a.bestMs ~= nil end
    if a.bestMs and a.bestMs ~= b.bestMs then return a.bestMs < b.bestMs end
    return a.pos < b.pos
  end)
  for k, row in ipairs(times) do
    row.timePos = k
    row.bestAheadMs = (k > 1 and row.bestMs and times[k - 1].bestMs) and row.bestMs - times[k - 1].bestMs or nil
    row.bestLeaderMs = (k > 1 and row.bestMs and times[1].bestMs) and row.bestMs - times[1].bestMs or nil
  end
  cls.timeRows = times
end

end
