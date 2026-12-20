-- AC-tionFinder, proof of concept (see docs/SPEC.md, section 2 step 1).
--
-- Tabs:
--  * Classification: every car at the current moment, ordered by lap + spline position,
--    with estimated gaps to the car ahead and to the leader. Click a row to follow that car.
--  * Jump test: tests ac.setReplayPosition (jump in the replay) together with ac.focusCar.
--  * Replay file: finds the replay that plays, reads it and lists its cars (reading speed
--    and whether the car order in the file matches the car order in the game).
--  * CSP check: which CSP functions and fields this CSP version has, and live car fields.
--
-- The gaps here are estimates from the game's own car data (SPEC 5.1). The exact gaps
-- from the replay analysis come in a later step.

local ffi = require('ffi')
local sim = ac.getSim()

local okReplayFile, ReplayFile = pcall(require, 'src/replayfile')
if not okReplayFile then ReplayFile = nil end
local okNames, Names = pcall(require, 'src/names')
if not okNames then Names = nil end
local okTiming, Timing = pcall(require, 'src/timing')
if not okTiming then Timing = nil end

-------------------------------------------------------------------------------- helpers

-- Reads a field without failing when this CSP version does not have it.
local function field(obj, name)
  if obj == nil then return nil end
  local ok, value = pcall(function() return obj[name] end)
  if ok then return value end
  return nil
end

local function hasFunction(tbl, name)
  return type(tbl) == 'table' and type(tbl[name]) == 'function'
end

local function cspVersion()
  local v = hasFunction(ac, 'getPatchVersion') and select(2, pcall(ac.getPatchVersion)) or nil
  local code = hasFunction(ac, 'getPatchVersionCode') and select(2, pcall(ac.getPatchVersionCode)) or nil
  return string.format('CSP %s (build %s)', tostring(v or '?'), tostring(code or '?'))
end

local function clock()
  if hasFunction(os, 'preciseClock') then return os.preciseClock() end
  return os.clock()
end

local function hex(h, alpha)
  local r, g, b = h:match('#(%x%x)(%x%x)(%x%x)')
  return rgbm(tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255, alpha or 1)
end

local function fileName(path)
  return path and (path:match('([^/\\]+)$') or path) or ''
end

-- 75.3 -> "1:15.3", 8.25 -> "8.3"
local function fmtTime(s)
  if s == nil then return '-' end
  local neg = s < 0
  s = math.abs(s)
  local m = math.floor(s / 60)
  local text = m > 0 and string.format('%d:%04.1f', m, s - m * 60) or string.format('%.1f', s)
  return (neg and '-' or '') .. text
end

-- Gap in seconds: "+0.42", "+12.3", "+1:02.3"
local function fmtGap(s)
  if s == nil then return '-' end
  if s < 10 then return string.format('+%.2f', s) end
  if s < 60 then return string.format('+%.1f', s) end
  return '+' .. fmtTime(s)
end

local function fmtLaps(n)
  return n == 1 and '+1 lap' or string.format('+%d laps', n)
end

-------------------------------------------------------------------------------- settings

local settings = {
  closeS = 1.0,      -- gap that counts as a real fight (yellow up to here)
  battleS = 2.0,     -- still in battle (grey up to here)
  feet = false,      -- distances in feet instead of metres
  view = 'track',    -- 'track': order on the track with gaps; 'times': ordered by best lap
  towerInitials = false,  -- tower: initials instead of full names
  -- tower: header and extra columns (right click on the tower)
  towerHeader = true,
  towerLeaderGap = false,
  towerDistance = false,
  towerLap = false,
  towerLastLap = false,
  towerBestLap = false,
  towerSpeed = false,
  towerNumber = false,
  -- relative window (gear icon or right click)
  relAhead = 3,          -- cars shown ahead of the followed car (1..5)
  relBehind = 3,         -- cars shown behind it (1..5)
  relPosition = false,   -- race position (P4)
  relIcon = true,        -- livery icon
  relInitials = false,   -- initials (at most 3 characters) instead of full names
  relTime = true,
  relDistance = true,
  relBgOpacity = -1,     -- background opacity in % (0..100); -1: CSP's default background
  relGapNext = false,    -- gaps between neighbouring cars instead of to the followed car
  relHidePit = false,    -- leave out cars in the pit lane: only cars that are driving
  relCloseColours = 'near', -- yellow/orange/red rows: 'near' (only the cars right ahead of and
                            -- behind the followed car), 'all' or 'off'
  towerBgOpacity = -1,   -- tower background opacity, like relBgOpacity
  towerFont = 14,        -- font size of the tower (8..32)
  towerAutoSize = true,  -- the tower window takes the size of its content
  relFont = 14,          -- font size of the relative window
  relAutoSize = true,    -- the relative window takes the size of its content
  relClickFollow = true, -- a click on a row of the relative window follows that car
  -- tyre compound per car: 'icon' (coloured ring with the letter), 'letter' or 'off'
  clsTyres = 'icon',     -- main window
  towerTyres = 'icon',
  relTyres = 'icon',
  -- time gaps: 'timing' (how long ago the car ahead was at this spot) or 'estimate'
  -- (distance / speed of the car behind, the method up to version 0.15)
  gapMethod = 'timing',
  -- trend arrows (gaining / losing on the car ahead, updated at every sector line)
  clsTrend = true,
  towerTrend = true,
  relTrend = true,
  -- pit stops and laps on the current tyres
  clsPitInfo = true,     -- main window: columns Stops and Tyre laps
  towerPitStops = false, -- tower: extra columns (right click / gear)
  towerTyreAge = false,
  relPitStops = false,   -- relative window
  relTyreAge = false,
  -- after a sector line the gap shows the change since the previous one for a few seconds
  relSectorFlash = true,
  relFlashS = 3,
  towerSectorFlash = false,
  towerFlashS = 3,
  -- what the label shows: 'change' (since the previous sector line, e.g. -0.23) or 'gap'
  -- (the gap measured at the sector line, e.g. +1.42; the colour still shows the trend)
  relFlashShow = 'change',
  towerFlashShow = 'change',
}

local STORED_KEYS = { 'feet', 'towerInitials', 'towerHeader', 'towerLeaderGap', 'towerDistance', 'towerLap',
  'towerLastLap', 'towerBestLap', 'towerSpeed', 'towerNumber', 'relAhead', 'relBehind', 'relPosition', 'relIcon',
  'relInitials', 'relTime', 'relDistance', 'relBgOpacity', 'relGapNext', 'towerBgOpacity', 'relHidePit', 'relCloseColours',
  'towerFont', 'towerAutoSize', 'relFont', 'relAutoSize',
  'relClickFollow', 'clsTyres', 'towerTyres', 'relTyres', 'gapMethod',
  'clsTrend', 'towerTrend', 'relTrend', 'clsPitInfo', 'towerPitStops', 'towerTyreAge', 'relPitStops', 'relTyreAge',
  'relSectorFlash', 'relFlashS', 'towerSectorFlash', 'towerFlashS',
  'relFlashShow', 'towerFlashShow' }

-- Settings kept between sessions (Documents\Assetto Corsa\cfg\extension\state\lua).
local stored = nil
do
  local layout = {}
  for _, key in ipairs(STORED_KEYS) do layout[key] = settings[key] end
  local ok, s = pcall(ac.storage, layout)
  if ok and s ~= nil then
    stored = s
    for _, key in ipairs(STORED_KEYS) do
      pcall(function()
        local v = stored[key]
        if type(v) == type(settings[key]) then settings[key] = v end
      end)
    end
  end
end

local function setSetting(key, value)
  settings[key] = value
  if stored then pcall(function() stored[key] = value end) end
end

local function fmtDist(m)
  if m == nil then return '-' end
  if settings.feet then return string.format('%.0f ft', m * 3.28084) end
  return string.format('%.0f m', m)
end

-------------------------------------------------------------------------------- colours (SPEC 5.4)

local LEVELS = {
  red = { strong = hex('#e53935'), light = hex('#ffcdd2') },
  orange = { strong = hex('#fb8c00'), light = hex('#ffe0b2') },
  yellow = { strong = hex('#fdd835'), light = hex('#fff9c4') },
  grey = { strong = hex('#9e9e9e'), light = hex('#eeeeee') },
}
local DARK_TEXT = rgbm(0.08, 0.08, 0.08, 1)
local WHITE = rgbm(1, 1, 1, 1)
local DIM = rgbm(0.65, 0.65, 0.65, 1)
local WARN = rgbm(1, 0.65, 0.25, 1)
local GOOD = rgbm(0.45, 0.85, 0.45, 1)

local SIDE_BY_SIDE_M = 4

-- Coloured text that wraps at the window edge (for long messages).
local function textWrappedColored(text, colour)
  ui.pushStyleColor(ui.StyleColor.Text, colour)
  ui.textWrapped(text)
  ui.popStyleColor()
end

local function gapLevel(gapS, gapM)
  if gapM ~= nil and math.abs(gapM) < SIDE_BY_SIDE_M then return LEVELS.red end
  if gapS == nil then return nil end
  if gapS < 0.2 then return LEVELS.red end
  if gapS < 0.5 then return LEVELS.orange end
  if gapS <= settings.closeS then return LEVELS.yellow end
  if gapS <= settings.battleS then return LEVELS.grey end
  return nil
end

-------------------------------------------------------------------------------- replay state

local function replayActive()
  return field(sim, 'isReplayActive') and true or false
end

local function frameMs()
  local ms = field(sim, 'replayFrameMs')
  if type(ms) == 'number' and ms > 0 then return ms end
  return nil
end

-- Time in the replay in seconds, or nil when this CSP version does not tell.
local function replayTime()
  local frame, ms = field(sim, 'replayCurrentFrame'), frameMs()
  if type(frame) == 'number' and ms then return frame * ms / 1000 end
  local t = field(sim, 'replayCurrentTime')
  if type(t) == 'number' then return t end
  return nil
end

local function replayDuration()
  local frames, ms = field(sim, 'replayFrames'), frameMs()
  if type(frames) == 'number' and ms then return frames * ms / 1000 end
  return nil
end

local notice = nil   -- last message about something that went wrong, shown on top

-------------------------------------------------------------------------------- focus

local function focusCar(index)
  if not hasFunction(ac, 'focusCar') then
    notice = 'This CSP version has no ac.focusCar, so the app cannot follow a car (' .. cspVersion() .. ').'
    return false
  end
  local ok, err = pcall(ac.focusCar, index)
  if not ok then
    notice = 'ac.focusCar failed: ' .. tostring(err)
    return false
  end
  return true
end

local function focusedCar()
  local f = field(sim, 'focusedCar')
  if type(f) == 'number' and f >= 0 then return f end
  return nil
end

local function driverName(index)
  if hasFunction(ac, 'getDriverName') then
    local ok, name = pcall(ac.getDriverName, index)
    if ok and name and name ~= '' then return name end
  end
  return 'Car ' .. tostring(index + 1)
end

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
local tracking = {}        -- car index -> { laps = own lap counter, spline = last spline }
local lastTrackFrame = nil

-- A car that teleports (back to the pits, a reset) lands somewhere else on the lap,
-- often just before the line, and would jump to the top. Until it is out of the pits
-- and driving again, it keeps the progress it had on the track (`pitHold`).
local lastOnTrack = {}     -- car index -> progress at the last update on the track
local pitHold = {}         -- car index -> progress kept while back in the pits
local lastPos = {}         -- car index -> { x, y, z } at the last update
local TELEPORT_M = 80      -- more than this between two updates (0.1 s) is a teleport

-- Live history of every car's progress for the timing gaps (src/timing.lua): about
-- 200 s at 10 updates a second. The clock is the simulation time (stops when paused,
-- follows replay slow motion).
local history = {}         -- car index -> ring buffer
local simClock = 0

-- Pit stops and tyres per car (see updatePitStats) and the gaps measured at the sector
-- lines for the trend arrows (see updateSectorTrends).
local pitStats = {}        -- car index -> { stops, fit (progress when the tyres were fitted), ... }
local sectorGaps = {}      -- car behind -> { [car ahead] = { prev = s, cur = s } }
local lastSector = {}      -- car index -> sector it was in at the last update

local function resetTracking()
  tracking = {}
  lastTrackFrame = nil
  lastOnTrack, pitHold, lastPos = {}, {}, {}
  history = {}
  pitStats, sectorGaps, lastSector = {}, {}, {}
end

local function markTeleport(index)
  if pitHold[index] == nil and lastOnTrack[index] ~= nil then pitHold[index] = lastOnTrack[index] end
end

local function resetCar(index)
  if type(index) == 'number' then tracking[index] = nil end
end

local function carTeleported(index)
  if type(index) ~= 'number' then return end
  markTeleport(index)
  tracking[index] = nil
end

-- Events that make the counted laps invalid. Every call is guarded: older CSP versions
-- may lack some of them (the CSP check tab lists which ones are there).
local events = {}
local function listen(name, ...)
  if not hasFunction(ac, name) then events[name] = false return end
  local ok = pcall(ac[name], ...)
  events[name] = ok
end
listen('onReplay', function(event)
  if event == 'jump' or event == 'start' or event == 'stop' then resetTracking() end
end)
listen('onSessionStart', function() resetTracking() end)
listen('onCarJumped', -1, carTeleported)
local function newDriver(index)
  if type(index) ~= 'number' then return end
  tracking[index], lastOnTrack[index], pitHold[index], lastPos[index] = nil, nil, nil, nil
  history[index] = nil
  pitStats[index], sectorGaps[index], lastSector[index] = nil, nil, nil
  for _, byAhead in pairs(sectorGaps) do byAhead[index] = nil end
end
listen('onClientConnected', newDriver)
listen('onClientDisconnected', newDriver)

-- Session change without the event (older CSP): watch the session index and type.
local session = { index = nil, kind = nil, changes = 0 }
local function checkSession()
  local index, kind = field(sim, 'currentSessionIndex'), field(sim, 'raceSessionType')
  if index ~= session.index or kind ~= session.kind then
    if session.index ~= nil or session.kind ~= nil then session.changes = session.changes + 1 end
    session.index, session.kind = index, kind
    resetTracking()
  end
end

local SESSION_NAMES = { [0] = 'Session', 'Practice', 'Qualifying', 'Race', 'Hotlap', 'Time attack', 'Drift', 'Drag' }
local function isRaceSession()
  return session.kind == 3
end
local function sessionName()
  return SESSION_NAMES[session.kind or 0] or 'Session'
end

-- Laps from the replay file (filled by the lap job further down): per car the progress
-- over the race (laps + fraction along the AI line) at every `step`-th frame. With it,
-- the lap of every car is known right after a jump, also for online cars whose lap count
-- is not in the replay.
local lapData = { state = 'none', percent = 0, message = nil, step = 3, count = 0, progress = {}, crossings = {} }

-- Race progress of a car at the current replay frame from the replay file, or nil.
local function fileProgress(index)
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

local function carProgress(car, index, lengthM)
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
      local km = field(car, 'distanceDrivenSessionKm')
      if type(km) == 'number' and km * 1000 < spline * lengthM * 0.5 then gameLaps = -1 end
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
local function estimateSeconds(dp, row, lengthM, aheadRow)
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
local function fileSpeedKmh(index)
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
local function fileTiming()
  return Timing ~= nil and lapData.state == 'ready' and replayActive() and lapData.sampleS ~= nil
end

-- How long ago the car of `aheadRow` was at progress `target` (laps + fraction), or nil
-- when the history does not go back that far.
-- The replay frame of the last classification update: the progress values of the rows
-- belong to that moment, so the timing must use it too (with the current frame the gaps
-- crept a frame further every screen frame and jumped back at every update: flicker).
local timingFrame = nil

local function secondsSince(aheadRow, target)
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
local function gapSeconds(dp, behindRow, aheadRow, lengthM)
  if settings.gapMethod == 'timing' and aheadRow.tprog then
    local g = secondsSince(aheadRow, aheadRow.tprog - dp)
    if g and g >= 0 then return g, true end
  end
  return estimateSeconds(dp, behindRow, lengthM, aheadRow), false
end

-- Last and best lap of a car from the replay file, up to the moment `nowS` (seconds into
-- the replay), so no lap from later in the replay shows. Laps under 10 s (a glitch) are
-- left out. Returns lastMs, bestMs (or nil).
local MIN_LAP_S = 10
local function fileLapTimes(index, nowS)
  local out = lapData.crossings and lapData.crossings[index]
  if not out then return nil end
  local last, best = nil, nil
  local n = 1
  while out[n] ~= nil and out[n] <= nowS do
    if out[n - 1] ~= nil then
      local lap = out[n] - out[n - 1]
      if lap >= MIN_LAP_S then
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
local function updatePitStats(rows)
  for _, row in ipairs(rows) do
    local st = pitStats[row.index]
    if not st then
      st = { stops = 0, fit = row.progress, compound = row.tyre, inLane = false, stopped = false }
      pitStats[row.index] = st
    end
    if row.pit then
      st.inLane = true
      if row.speedKmh < 5 then st.stopped = true end
    elseif st.inLane then
      if st.stopped then
        st.stops = st.stops + 1
        st.fit = row.progress
      end
      st.inLane, st.stopped = false, false
    end
    if row.tyre ~= st.compound then
      if st.compound ~= nil then st.fit = row.progress end
      st.compound = row.tyre
    end
    row.stops = st.stops
    row.tyreLaps = math.max(0, math.floor(row.progress - st.fit))
  end
end

-- Sector lines of the track (normalised positions), from CSP; thirds when unknown.
local function lapSplits()
  local out = {}
  local ok = pcall(function()
    local splits = sim.lapSplits
    for k = 0, #splits - 1 do out[#out + 1] = splits[k] end
  end)
  if not ok or #out == 0 then out = { 0, 1 / 3, 2 / 3 } end
  return out
end

local function sectorOf(splits, spline)
  local s = 1
  for k = 2, #splits do
    if spline >= splits[k] then s = k end
  end
  return s
end

-- Trend: every time a car crosses a sector line, the gap from it to every car ahead of it
-- on the track (how long ago that car was here, like F1 timing at a timing loop) is stored;
-- the trend is the change since the previous sector line. Cars in the pits are skipped.
local function updateSectorTrends(rows, lengthM)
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
local function sectorTrend(behind, ahead)
  local byAhead = sectorGaps[behind]
  local e = byAhead and byAhead[ahead]
  if not e or not e.prev or not e.cur then return nil end
  return e.cur - e.prev, e.at, e.cur
end

-- Tyre compound of a car: short name (e.g. 'S', 'M', 'H', 'W') and long name, or nil.
local function tyreShortName(index)
  if not hasFunction(ac, 'getTyresName') then return nil end
  local ok, name = pcall(ac.getTyresName, index, -1)
  if ok and type(name) == 'string' and name ~= '' then return name end
  return nil
end

local function tyreLongName(index)
  if not hasFunction(ac, 'getTyresLongName') then return nil end
  local ok, name = pcall(ac.getTyresLongName, index, -1, true)
  if ok and type(name) == 'string' and name ~= '' then return name end
  return nil
end

local cls = { rows = {}, timeRows = {}, lengthM = 0, updated = -1 }

local function updateClassification()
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
        tyreLong = tyreLongName(i),
      }
      rows[#rows + 1] = row
    end
  end
  table.sort(rows, function(a, b)
    if a.progress ~= b.progress then return a.progress > b.progress end
    return a.index < b.index
  end)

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
    if k > 1 then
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

-------------------------------------------------------------------------------- jump test

local jump = { pending = nil, result = nil, resultGood = nil, lastTarget = nil }

-- Jumps to a replay frame, then follows `carIndex` (if given). The result is checked
-- in script.update: did the replay frame really move there?
local function jumpToFrame(frame, carIndex)
  if not replayActive() then
    jump.result, jump.resultGood = 'No replay is playing.', false
    return false
  end
  if not hasFunction(ac, 'setReplayPosition') then
    jump.result = 'This CSP version has no ac.setReplayPosition: jumping in the replay is not possible ('
      .. cspVersion() .. ').'
    jump.resultGood = false
    return false
  end
  local frames = field(sim, 'replayFrames')
  frame = math.floor(frame + 0.5)
  if type(frames) == 'number' and frames > 0 then frame = math.min(frame, frames - 1) end
  frame = math.max(0, frame)
  local ok, err = pcall(ac.setReplayPosition, frame, 0)
  if not ok then
    jump.result, jump.resultGood = 'ac.setReplayPosition failed: ' .. tostring(err), false
    return false
  end
  resetTracking()
  jump.lastTarget = frame
  jump.pending = { target = frame, from = field(sim, 'replayCurrentFrame'), at = clock(), car = carIndex }
  if carIndex then focusCar(carIndex) end
  return true
end

local function jumpToTime(seconds, carIndex)
  local ms = frameMs()
  if not ms then
    jump.result, jump.resultGood = 'This CSP version does not tell the replay frame length (sim.replayFrameMs).', false
    return false
  end
  return jumpToFrame(seconds * 1000 / ms, carIndex)
end

local function checkJump()
  local p = jump.pending
  if not p then return end
  local now = field(sim, 'replayCurrentFrame')
  local elapsed = clock() - p.at
  local ms = frameMs() or 30
  local rate = math.abs(field(sim, 'replayPlaybackRate') or 1)
  -- while playing, the replay moves on after the jump: allow for that
  local tolerance = 5 + elapsed * 1000 / ms * math.max(rate, 1) * 1.5
  if type(now) == 'number' and math.abs(now - p.target) <= tolerance and elapsed > 0.1 then
    local text = string.format('Jump worked: frame %s -> %d (now %d, %.2f s after the call).',
      tostring(p.from), p.target, now, elapsed)
    if p.car then
      local f = focusedCar()
      if f == p.car then
        text = text .. ' Following ' .. driverName(p.car) .. '.'
      else
        -- the jump may have reset the camera: focus once more
        focusCar(p.car)
        text = text .. string.format(' The followed car was %s after the jump, so %s was focused again.',
          f and driverName(f) or 'none', driverName(p.car))
      end
    end
    jump.result, jump.resultGood, jump.pending = text, true, nil
  elseif elapsed > 1.5 then
    jump.result = string.format('Jump did not move the replay: asked frame %d, the replay is at frame %s '
      .. '(was %s). Try again with the replay paused, and tell which one works.', p.target, tostring(now),
      tostring(p.from))
    jump.resultGood, jump.pending = false, nil
  end
end

-------------------------------------------------------------------------------- replay file test

local REPLAY_DIR = ac.getFolder(ac.FolderID.Replays)
local RACE_INI = ac.getFolder(ac.FolderID.Cfg) .. '/race.ini'

local rf = { path = nil, source = nil, status = nil, statusGood = nil, info = nil, loading = false }

local function fileExists(path)
  if hasFunction(io, 'fileExists') then
    local ok, r = pcall(io.fileExists, path)
    if ok then return r end
  end
  if hasFunction(io, 'exists') then
    local ok, r = pcall(io.exists, path)
    if ok then return r end
  end
  return true   -- cannot tell: try to read it
end

-- FILENAME in race.ini can be a bare name, a path relative to the replay folder
-- (e.g. "temp\name.acreplay") or a full path.
local function resolveReplayPath(name)
  local path = name
  if not (name:match('^%a:') or name:match('^[/\\]')) then path = REPLAY_DIR .. '/' .. name end
  if not fileExists(path) and not path:lower():match('%.acreplay$') and fileExists(path .. '.acreplay') then
    path = path .. '.acreplay'
  end
  return path
end

local function raceIniReplay()
  local ok, ini = pcall(ac.INIConfig.load, RACE_INI)
  if not ok or not ini then return nil end
  local function get(key)
    local v = ini:get('REPLAY', key, '')
    if type(v) == 'table' then v = v[1] end
    return v ~= nil and tostring(v) or ''
  end
  local name = get('FILENAME')
  if name == '' or get('ACTIVE') == '0' then return nil end
  return name
end

local function findReplay()
  if hasFunction(ac, 'getReplayFilename') then
    local ok, name = pcall(ac.getReplayFilename)
    if ok and type(name) == 'string' and name ~= '' then
      rf.path, rf.source = name, 'ac.getReplayFilename()'
      return
    end
  end
  local name = raceIniReplay()
  if name then
    rf.path, rf.source = resolveReplayPath(name), 'race.ini [REPLAY] FILENAME = ' .. name
    return
  end
  rf.path, rf.source = nil, nil
end

-- Lap job: turns the sampled positions of every car into progress along the AI line
-- (ac.worldCoordinateToTrackProgress) and unwraps it over the laps. Runs in slices of a
-- few milliseconds per frame (script.update).
local lapJob = nil
local LAP_JOB_BUDGET_S = 0.004

local function startLapJob(info, positions)
  local frames = field(sim, 'replayFrames')
  if type(frames) == 'number' and frames > 0 and math.abs(frames - info.frames) > 2 then
    lapData.state = 'failed'
    lapData.message = string.format('The replay that plays has %d frames, the file %d: not the same replay, '
      .. 'so the laps from the file are not used.', frames, info.frames)
    return
  end
  if not hasFunction(ac, 'worldCoordinateToTrackProgress') then
    lapData.state, lapData.message = 'failed', 'This CSP version has no ac.worldCoordinateToTrackProgress ('
      .. cspVersion() .. ').'
    return
  end
  if hasFunction(ac, 'hasTrackSpline') and not ac.hasTrackSpline() then
    lapData.state, lapData.message = 'failed', 'This track has no AI line (fast_lane.ai): laps cannot be '
      .. 'taken from the replay file.'
    return
  end
  local lengthM = field(sim, 'trackLengthM') or 0
  local count = positions.count
  lapData.step, lapData.count = positions.step, count
  -- the moment the field starts moving, for the race time in the tower
  local okStart, foundStart = pcall(ReplayFile.findStart, positions, positions.step * info.intervalMs / 1000, 15)
  local startSample = (okStart and type(foundStart) == 'number') and foundStart or nil
  lapData.startFrame = startSample and startSample * positions.step or nil
  lapData.state, lapData.percent, lapData.progress = 'computing', 0, {}
  local cars = {}
  for index, c in pairs(positions.cars) do cars[#cars + 1] = { index = index, pos = c } end
  table.sort(cars, function(a, b) return a.index < b.index end)

  lapJob = coroutine.create(function()
    local v = vec3()
    local raw = ffi.new('float[?]', count)
    local total = math.max(1, #cars * count)
    local doneSamples = 0
    for _, car in ipairs(cars) do
      local x, y, z = car.pos.x, car.pos.y, car.pos.z
      for k = 0, count - 1 do
        if x[k] == 0 and y[k] == 0 and z[k] == 0 then
          raw[k] = -1
        else
          v:set(x[k], y[k], z[k])
          raw[k] = ac.worldCoordinateToTrackProgress(v)
        end
        if k % 200 == 199 then
          lapData.percent = (doneSamples + k) / total * 100
          if clock() > lapData.deadline then coroutine.yield() end
        end
      end
      doneSamples = doneSamples + count
      local prog = ffi.new('double[?]', count)
      ReplayFile.unwrapProgress(raw, count, prog, nil, lengthM, 250, startSample)
      lapData.progress[car.index] = prog
      lapData.crossings[car.index] = ReplayFile.lapCrossings(prog, count,
        positions.step * info.intervalMs / 1000)
    end
    lapData.percent = 100
    lapData.positions = positions                     -- kept for the speed (fileSpeedKmh)
    lapData.sampleS = positions.step * info.intervalMs / 1000
    lapData.state = 'ready'
    lapData.message = string.format('Laps from the replay file (%d cars).', #cars)
  end)
end

local function runLapJob()
  if not lapJob then return end
  lapData.deadline = clock() + LAP_JOB_BUDGET_S
  local ok, err = coroutine.resume(lapJob)
  if not ok then
    lapData.state, lapData.message = 'failed', 'Computing the laps failed: ' .. tostring(err)
    lapJob = nil
  elseif coroutine.status(lapJob) == 'dead' then
    lapJob = nil
  end
end

local function readReplay()
  if not ReplayFile then
    rf.status, rf.statusGood = 'The module src/replayfile.lua could not be loaded: ' .. tostring(select(2,
      pcall(require, 'src/replayfile'))), false
    return
  end
  if not rf.path then
    rf.status, rf.statusGood = 'No replay file found. Use "Open file...".', false
    lapData.state, lapData.message = 'failed', 'The replay file was not found (Replay file tab: "Open file...").'
    return
  end
  local path = rf.path
  rf.info, rf.loading = nil, true
  lapData.state, lapData.percent, lapData.message, lapData.progress, lapData.startFrame = 'reading', 0, nil, {}, nil
  lapData.crossings = {}
  lapData.positions = nil
  rf.status, rf.statusGood = 'Reading ' .. fileName(path) .. ' ...', nil
  local t0 = clock()
  local function done(err, data)
    rf.loading = false
    local t1 = clock()
    if err or type(data) ~= 'string' then
      rf.status, rf.statusGood = 'Could not read the file: ' .. tostring(err or 'no data'), false
      lapData.state, lapData.message = 'failed', 'The replay file could not be read: ' .. tostring(err or 'no data')
      return
    end
    local info, perr = ReplayFile.readHeader(data)
    local t2 = clock()
    if not info then
      rf.status, rf.statusGood = 'Not a replay this app can read: ' .. tostring(perr), false
      lapData.state, lapData.message = 'failed', 'The replay file could not be read: ' .. tostring(perr)
    else
      info.sizeMB = #data / 1e6
      info.loadMs = (t1 - t0) * 1000
      info.parseMs = (t2 - t1) * 1000
      local ok, positions = pcall(ReplayFile.readPositions, data, info, lapData.step)
      info.positionsMs = (clock() - t2) * 1000
      rf.info = info
      rf.status, rf.statusGood = string.format('Read %.1f MB in %.0f ms (car list in %.1f ms, positions in %.0f ms).',
        info.sizeMB, info.loadMs, info.parseMs, info.positionsMs), true
      if ok then
        startLapJob(info, positions)
      else
        lapData.state, lapData.message = 'failed', 'Reading the positions failed: ' .. tostring(positions)
      end
    end
    data = nil
    collectgarbage()
  end
  if hasFunction(io, 'loadAsync') then
    rf.async = true
    local ok, err = pcall(io.loadAsync, path, done)
    if not ok then done(err, nil) end
  else
    rf.async = false
    local ok, data = pcall(io.load, path)
    done(not ok and data or nil, ok and data or nil)
  end
end

local function openReplayDialog()
  if not hasFunction(os, 'openFileDialog') then
    rf.status, rf.statusGood = 'This CSP version has no os.openFileDialog.', false
    return
  end
  os.openFileDialog({
    title = 'Open replay',
    folder = REPLAY_DIR,
    fileTypes = { { name = 'Replays', mask = '*.acreplay' } },
    addAllFilesFileType = true,
  }, function(err, filename)
    if err then
      rf.status, rf.statusGood = 'Could not open the file dialog: ' .. tostring(err), false
    elseif filename and filename ~= '' then
      rf.path, rf.source = filename, 'chosen by hand'
      rf.info = nil
      readReplay()
    end
  end)
end

-------------------------------------------------------------------------------- tower data

-- Per car: label (full name or initials) and livery icon. Refreshed every 2 s, because
-- online a car slot can get another driver or skin.
local tower = { meta = {}, refreshed = -100, shotHidden = false, windowId = 'tower', windowResult = nil }
local CARS_DIR = ac.getFolder(ac.FolderID.ContentCars) or ''

local function safeCall(fn, ...)
  if type(fn) ~= 'function' then return nil end
  local ok, value = pcall(fn, ...)
  if ok then return value end
  return nil
end

-- The skin's livery.png; if that file is not there, CSP's own livery icon of the car.
local function liveryImage(index)
  local carId, skin = safeCall(ac.getCarID, index), safeCall(ac.getCarSkinID, index)
  if type(carId) == 'string' and type(skin) == 'string' and CARS_DIR ~= '' then
    local path = CARS_DIR .. '/' .. carId .. '/skins/' .. skin .. '/livery.png'
    if fileExists(path) then return path, carId .. '/' .. skin end
  end
  return 'car' .. index .. '::special::livery', tostring(carId) .. '/' .. tostring(skin)
end

local function refreshTowerMeta()
  local count = field(sim, 'carsCount') or 0
  local drivers = {}
  for i = 0, count - 1 do drivers[i] = driverName(i) end
  local initials = Names and Names.uniqueInitials(drivers) or {}
  local short = Names and Names.uniqueInitials(drivers, 3) or {}
  for i = 0, count - 1 do
    local m = tower.meta[i] or {}
    m.name = drivers[i]
    m.initials = initials[i] or drivers[i]
    m.short = short[i] or m.initials
    m.number = safeCall(ac.getDriverNumber, i)
    local key = tostring(safeCall(ac.getCarID, i)) .. '/' .. tostring(safeCall(ac.getCarSkinID, i))
    if m.skinKey ~= key then m.image, m.skinKey = liveryImage(i) end
    tower.meta[i] = m
  end
end

-- The tower hides itself while CSP makes a screenshot (photo mode): the window is
-- closed for the shot and opened again afterwards.
local function hideTowerForScreenshot()
  local shooting = field(sim, 'isMakingScreenshot') == true
  if shooting and not tower.shotHidden then
    if hasFunction(ac, 'isWindowOpen') and hasFunction(ac, 'setWindowOpen') then
      local ok, open = pcall(ac.isWindowOpen, tower.windowId)
      if ok and open then
        local okClose, err = pcall(ac.setWindowOpen, tower.windowId, false)
        tower.windowResult = okClose and 'closed for a screenshot' or ('could not close: ' .. tostring(err))
        tower.shotHidden = okClose
      end
    end
  elseif not shooting and tower.shotHidden then
    pcall(ac.setWindowOpen, tower.windowId, true)
    tower.shotHidden = false
    tower.windowResult = 'opened again after the screenshot'
  end
end

local function updateTower()
  hideTowerForScreenshot()
  local now = clock()
  if now - tower.refreshed >= 2 then
    tower.refreshed = now
    local ok, err = pcall(refreshTowerMeta)
    if not ok then notice = 'Tower: ' .. tostring(err) end
  end
end

-------------------------------------------------------------------------------- update

local wasReplay = false

function script.update(dt)
  simClock = simClock + (field(sim, 'dt') or dt or 0)
  checkSession()
  local replay = replayActive()
  if replay ~= wasReplay then
    wasReplay = replay
    resetTracking()
    if replay then
      if rf.source ~= 'chosen by hand' then findReplay() end
      readReplay()                     -- laps from the file (SPEC 4)
    else
      lapJob, lapData.state, lapData.progress = nil, 'none', {}
    end
  end
  runLapJob()
  checkJump()
  updateTower()
  local now = clock()
  if now - cls.updated >= 0.1 then
    cls.updated = now
    local ok, err = pcall(updateClassification)
    if not ok then notice = 'Classification failed: ' .. tostring(err) end
  end
end

-------------------------------------------------------------------------------- UI

-- Tyre compound colours (F1 style); other compounds grey.
local TYRE_COLOURS = {
  S = hex('#e53935'), SOFT = hex('#e53935'),
  M = hex('#fdd835'), MEDIUM = hex('#fdd835'),
  H = hex('#f5f5f5'), HARD = hex('#f5f5f5'),
  SS = hex('#ab47bc'), US = hex('#ec407a'), HS = hex('#ec407a'),
  I = hex('#43a047'), INT = hex('#43a047'),
  W = hex('#1e88e5'), WET = hex('#1e88e5'), R = hex('#1e88e5'),
}
local TYRE_OTHER = hex('#9e9e9e')
local TYRE_DISC = rgbm(0.08, 0.08, 0.08, 1)

local function tyreColour(short)
  return short and TYRE_COLOURS[short:upper()] or TYRE_OTHER
end

-- Letters shown for a compound: the short name, at most 2 characters.
local function tyreLetters(short)
  if not short then return '?' end
  return short:sub(1, 2)
end

local function drawLetters(text, x, y, size, colour)
  if hasFunction(ui, 'dwriteDrawText') and size then
    ui.dwriteDrawText(text, size, vec2(x, y), colour)
  else
    ui.drawText(text, vec2(x, y), colour)
  end
end

local function lettersWidth(text, size)
  if hasFunction(ui, 'measureDWriteText') and size then
    local ok, v = pcall(ui.measureDWriteText, text, size)
    if ok and v then return v.x, v.y end
  end
  local v = ui.measureText(text)
  return v.x, v.y
end

-- Draws the tyre of a row in the box (x, y, w, h): a dark disc with a ring in the compound
-- colour and the letter in it ('icon'), or the letter in the compound colour ('letter').
-- `size` is the DirectWrite font size, or nil for the normal UI font.
local function drawTyre(mode, short, x, y, w, h, size)
  if mode == 'off' then return end
  local colour = tyreColour(short)
  local letters = tyreLetters(short)
  if mode == 'icon' then
    local r = math.floor(math.min(w, h) / 2) - 1
    local c = vec2(x + w / 2, y + h / 2)
    ui.drawCircleFilled(c, r, TYRE_DISC, 20)
    ui.drawCircle(c, r - 1, colour, 20, math.max(2, r * 0.28))
    local ls = size and math.max(6, math.floor(r * (#letters > 1 and 0.85 or 1.05))) or nil
    local tw, th = lettersWidth(letters, ls)
    drawLetters(letters, c.x - tw / 2, c.y - th / 2, ls, colour)
  else
    local tw, th = lettersWidth(letters, size)
    drawLetters(letters, x + (w - tw) / 2, y + (h - th) / 2, size, colour)
  end
end

-- Width of the tyre column for a mode at a row height / font size.
local function tyreColumnW(mode, h, size)
  if mode == 'icon' then return h - 2 + 6 end
  if mode == 'letter' then return lettersWidth('SS', size) + 10 end
  return 0
end

-- Trend arrow: the arrow shows how the gap changed since the previous sector line
-- (down: smaller, up: bigger), the colour whether that is good for the driver it is
-- shown for (green) or bad (red). Changes under 0.05 s get no arrow.
local TREND_GOOD = hex('#00e676')
local TREND_BAD = hex('#ff1744')
local TREND_MIN_S = 0.05

local function drawTrend(delta, x, y, size, goodWhenSmaller)
  if not delta or math.abs(delta) < TREND_MIN_S then return end
  local smaller = delta < 0
  local colour = (smaller == goodWhenSmaller) and TREND_GOOD or TREND_BAD
  local w, hgt = size, size * 0.85
  if smaller then
    ui.drawTriangleFilled(vec2(x, y), vec2(x + w, y), vec2(x + w / 2, y + hgt), colour)
  else
    ui.drawTriangleFilled(vec2(x + w / 2, y), vec2(x + w, y + hgt), vec2(x, y + hgt), colour)
  end
end

-- The sector change shown for a few seconds in place of the gap: returns the text, or nil
-- when there is nothing to show (no change, too small, or longer ago than `seconds`).
-- `gapText` (optional): shown instead of the change, for the setting 'gap at the line'.
local function sectorFlash(delta, at, seconds, gapText)
  if not delta or not at or math.abs(delta) < TREND_MIN_S then return nil end
  if clock() - at > seconds then return nil end
  return gapText or string.format('%+.2f', delta)
end

-- (a filled label reads better than coloured text on a dark label: red text on black was
-- hard to read)
local FLASH_GOOD_BG = hex('#00c853')
local FLASH_BAD_BG = hex('#e53935')
local FLASH_GOOD_TEXT = rgbm(0.02, 0.02, 0.02, 1)
local FLASH_BAD_TEXT = rgbm(1, 1, 1, 1)

-- Draws the flash text right-aligned at `right`: dark text on a green label (good for the
-- driver) or white text on a red label (bad).
local function drawFlash(text, right, y, h, size, good, measure, draw)
  local w = measure(text) + 8
  ui.drawRectFilled(vec2(right - w - 2, y + 2), vec2(right + 2, y + h - 2), good and FLASH_GOOD_BG or FLASH_BAD_BG, 3)
  draw(text, right - w + 2, good and FLASH_GOOD_TEXT or FLASH_BAD_TEXT)
end

local function flashSecondsSetting(onKey, secondsKey, showKey)
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  if ui.menuItem('Show the sector change', settings[onKey], keep) then setSetting(onKey, not settings[onKey]) end
  if ui.itemHovered() then
    ui.setTooltip('After a sector line, a green (good for the driver) or red (bad) label\n'
      .. 'replaces the gap for a few seconds.')
  end
  if settings[onKey] then
    if ui.menuItem('  the change (e.g. -0.23)', settings[showKey] == 'change', keep) then setSetting(showKey, 'change') end
    if ui.itemHovered() then ui.setTooltip('How much the gap changed since the previous sector line.') end
    if ui.menuItem('  the gap at the line (e.g. +1.42)', settings[showKey] == 'gap', keep) then setSetting(showKey, 'gap') end
    if ui.itemHovered() then ui.setTooltip('The gap measured at the sector line, like F1 at a timing loop.') end
    ui.text('  for')
    ui.sameLine(110)
    if ui.button('<##' .. secondsKey, vec2(22, 0)) then setSetting(secondsKey, math.max(1, settings[secondsKey] - 1)) end
    ui.sameLine()
    ui.text(settings[secondsKey] .. ' s')
    ui.sameLine()
    if ui.button('>##' .. secondsKey, vec2(22, 0)) then setSetting(secondsKey, math.min(10, settings[secondsKey] + 1)) end
  end
end

local function trendText(delta)
  if not delta then return nil end
  return string.format('Since the previous sector line: %+.2f s', delta)
end

-- Menu items to choose the time gap method (one setting for all windows).
local function gapMethodSetting()
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  ui.textColored('Time gaps', DIM)
  if ui.menuItem('Timing (how long ago the car ahead was here)', settings.gapMethod == 'timing', keep) then
    setSetting('gapMethod', 'timing')
  end
  if ui.menuItem('Estimate (distance / speed, as before)', settings.gapMethod == 'estimate', keep) then
    setSetting('gapMethod', 'estimate')
  end
end

-- Menu items to choose how the tyre is shown.
local function tyreSetting(key)
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  ui.textColored('Tyres', DIM)
  if ui.menuItem('Tyre icon', settings[key] == 'icon', keep) then setSetting(key, 'icon') end
  if ui.menuItem('Tyre letter', settings[key] == 'letter', keep) then setSetting(key, 'letter') end
  if ui.menuItem('No tyres', settings[key] == 'off', keep) then setSetting(key, 'off') end
end

local function statusLine()
  if replayActive() then
    local t, d = replayTime(), replayDuration()
    ui.text(string.format('Replay %s / %s   frame %s / %s   speed %sx', fmtTime(t), fmtTime(d),
      tostring(field(sim, 'replayCurrentFrame') or '?'), tostring(field(sim, 'replayFrames') or '?'),
      tostring(field(sim, 'replayPlaybackRate') or '?')))
  else
    local count = field(sim, 'sessionsCount')
    ui.text(string.format('Live: %s%s', sessionName(), (session.index and type(count) == 'number' and count > 0)
      and string.format(' (session %d of %d)', session.index + 1, count) or ''))
  end
  if notice then
    textWrappedColored(notice, WARN)
    ui.sameLine()
    if ui.button('OK##notice') then notice = nil end
  end
end

-- 1:23.456
local function fmtLapTime(ms)
  if not ms then return '-' end
  local s = ms / 1000
  local m = math.floor(s / 60)
  return string.format('%d:%06.3f', m, s - m * 60)
end

local function fmtLapDelta(ms)
  if not ms then return '-' end
  return string.format('+%.3f', ms / 1000)
end

local TIME_COLUMNS = {
  { title = 'Pos', x = 4 },
  { title = 'Driver', x = 40 },
  { title = 'Best lap', x = 250 },
  { title = 'Gap ahead', x = 335 },
  { title = 'To P1', x = 415 },
  { title = 'Last lap', x = 495 },
  { title = 'Laps', x = 580 },
  { title = 'Tyre', x = 625, tyre = true },
  { title = 'Stops', x = 670, pitInfo = true },
  { title = 'Tyre laps', x = 715, pitInfo = true },
  { title = '', x = 790 },
}

local function timeRowCells(row)
  return {
    tostring(row.timePos),
    row.name,
    fmtLapTime(row.bestMs),
    row.timePos == 1 and (row.bestMs and 'Fastest' or '') or fmtLapDelta(row.bestAheadMs),
    row.timePos == 1 and '' or fmtLapDelta(row.bestLeaderMs),
    fmtLapTime(row.lastMs),
    tostring(row.lapCount),
    '',
    tostring(row.stops or 0),
    row.tyreLaps and (row.tyreLaps .. 'L') or '-',
    row.pit and 'PIT' or '',
  }
end

local COLUMNS = {
  { title = 'Pos', x = 4 },
  { title = 'Driver', x = 40 },
  { title = 'Lap', x = 250 },
  { title = 'Gap ahead', x = 290 },
  { title = 'Distance', x = 370 },
  { title = 'To leader', x = 440 },
  { title = 'Speed', x = 530 },
  { title = 'Tyre', x = 600, tyre = true },
  { title = 'Stops', x = 645, pitInfo = true },
  { title = 'Tyre laps', x = 690, pitInfo = true },
  { title = '', x = 765 },
}

local function rowCells(row)
  local ahead, dist, leader
  if row.pos == 1 then
    ahead, dist, leader = 'Leader', '', ''
  else
    ahead = row.aheadLaps and fmtLaps(row.aheadLaps) or fmtGap(row.aheadS)
    dist = row.aheadLaps and '' or fmtDist(row.aheadM)
    leader = row.leaderLaps and fmtLaps(row.leaderLaps) or fmtGap(row.leaderS)
  end
  return {
    tostring(row.pos),
    row.name,
    tostring(row.lap),
    ahead,
    dist,
    leader,
    string.format('%.0f km/h', row.speedKmh),
    '',
    tostring(row.stops or 0),
    row.tyreLaps and (row.tyreLaps .. 'L') or '-',
    row.pit and 'PIT' or '',
  }
end

local function drawClassification()
  ui.textColored('Time gaps:', DIM)
  ui.sameLine()
  if ui.radioButton('Timing##gap', settings.gapMethod == 'timing') then setSetting('gapMethod', 'timing') end
  if ui.itemHovered() then
    ui.setTooltip('How long ago the car ahead was at the spot where this car is now (like race timing).\n'
      .. 'In replays from the replay file; live from the last minutes of driving.')
  end
  ui.sameLine()
  if ui.radioButton('Estimate##gap', settings.gapMethod == 'estimate') then setSetting('gapMethod', 'estimate') end
  if ui.itemHovered() then ui.setTooltip('Distance / speed of the car behind (the method up to version 0.15).') end
  ui.sameLine(0, 20)
  if settings.gapMethod == 'timing' then
    ui.textColored(fileTiming() and '(from the replay file)' or '(live history; estimate until it is long enough)', DIM)
  else
    ui.textColored('(estimate)', DIM)
  end
  if replayActive() then
    if lapData.state == 'ready' then
      ui.textColored(lapData.message, DIM)
    elseif lapData.state == 'reading' then
      ui.textColored('Laps: reading the replay file ...', DIM)
    elseif lapData.state == 'computing' then
      ui.textColored(string.format('Laps: reading the replay file ... %.0f %%', lapData.percent), DIM)
    else
      textWrappedColored('Laps from the game: online cars stay on lap 1 in a replay, so the order is wrong. '
        .. (lapData.message or ''), WARN)
    end
  end
  if cls.lengthM <= 0 then
    ui.textColored('This track has no AI line length (sim.trackLengthM): gaps cannot be estimated.', WARN)
  end
  if ui.radioButton('On track', settings.view == 'track') then settings.view = 'track' end
  if ui.itemHovered() then ui.setTooltip('Order on the track now, with the time and distance to the car ahead.') end
  ui.sameLine()
  if ui.radioButton('Lap times', settings.view == 'times') then settings.view = 'times' end
  if ui.itemHovered() then ui.setTooltip('Ordered by best lap, like the classification of practice and qualifying.') end
  local byTimes = settings.view == 'times'
  if not byTimes then
    ui.sameLine(0, 30)
    if ui.radioButton('Metres', not settings.feet) then setSetting('feet', false) end
    ui.sameLine()
    if ui.radioButton('Feet', settings.feet) then setSetting('feet', true) end
  end
  ui.sameLine(0, 30)
  ui.textColored('Tower:', DIM)
  ui.sameLine()
  if ui.radioButton('Names', not settings.towerInitials) then setSetting('towerInitials', false) end
  ui.sameLine()
  if ui.radioButton('Initials', settings.towerInitials) then setSetting('towerInitials', true) end
  ui.sameLine(0, 30)
  ui.textColored('Tyres:', DIM)
  ui.sameLine()
  if ui.radioButton('Icon##clsTyres', settings.clsTyres == 'icon') then setSetting('clsTyres', 'icon') end
  ui.sameLine()
  if ui.radioButton('Letter##clsTyres', settings.clsTyres == 'letter') then setSetting('clsTyres', 'letter') end
  ui.sameLine()
  if ui.radioButton('Off##clsTyres', settings.clsTyres == 'off') then setSetting('clsTyres', 'off') end
  if ui.checkbox('Trend arrows', settings.clsTrend) then setSetting('clsTrend', not settings.clsTrend) end
  if ui.itemHovered() then
    ui.setTooltip('Arrow next to the gap to the car ahead, updated at every sector line:\n'
      .. 'down = the gap got smaller, up = bigger; green = good for this driver, red = bad.')
  end
  ui.sameLine(0, 30)
  if ui.checkbox('Pit stops and tyre laps', settings.clsPitInfo) then setSetting('clsPitInfo', not settings.clsPitInfo) end
  if ui.itemHovered() then
    ui.setTooltip('Stops: times the car stood still in the pit lane.\n'
      .. 'Tyre laps: laps since the last stop or change of compound (the game does not tell\n'
      .. 'whether tyres were changed at a stop, so every stop counts as new tyres).')
  end
  ui.textColored('Click a row to follow that car. The tower is a separate window in the app bar.', DIM)
  if byTimes and replayActive() then
    ui.textColored('In replays the game often has no lap times for online cars.', DIM)
  end

  local columns = byTimes and TIME_COLUMNS or COLUMNS
  local rows = byTimes and cls.timeRows or cls.rows
  local cellsOf = byTimes and timeRowCells or rowCells
  local start = ui.getCursor()
  for _, c in ipairs(columns) do
    if not (c.tyre and settings.clsTyres == 'off') and not (c.pitInfo and not settings.clsPitInfo) then
      ui.setCursor(vec2(start.x + c.x, start.y))
      ui.textColored(c.title, DIM)
    end
  end
  ui.separator()

  ui.childWindow('##classification', vec2(0, ui.availableSpaceY()), false, function()
    local focused = focusedCar()
    local width = ui.availableSpaceX()
    local h = ui.textLineHeightWithSpacing()
    for _, row in ipairs(rows) do
      local p = ui.getCursor()
      local level = (not byTimes) and row.level or nil
      if level then ui.drawRectFilled(p, vec2(p.x + width, p.y + h), level.light) end
      local cells = cellsOf(row)
      local colour = level and DARK_TEXT or WHITE
      for k, c in ipairs(columns) do
        if c.tyre then
          drawTyre(settings.clsTyres, row.tyre, p.x + c.x, p.y, ui.measureText('Tyre').x, h, nil)
        elseif not (c.pitInfo and not settings.clsPitInfo) then
          ui.setCursor(vec2(p.x + c.x, p.y))
          local text = cells[k]
          if k == 1 and row.index == focused then text = '> ' .. text end
          ui.textColored(text, colour)
          if c.title == 'Gap ahead' and settings.clsTrend and not byTimes then
            local a = math.floor(h * 0.55)
            drawTrend(row.trend, p.x + c.x + ui.measureText(text).x + 5, p.y + (h - a) / 2 - 1, a, true)
          end
        end
      end
      ui.setCursor(p)
      if ui.invisibleButton('##row' .. row.index, vec2(width, h)) then focusCar(row.index) end
      if ui.itemHovered() then
        ui.drawRect(p, vec2(p.x + width, p.y + h), WHITE)
        local tt = trendText(row.trend)
        ui.setTooltip('Follow ' .. row.name .. (row.tyreLong and ('\nTyres: ' .. row.tyreLong) or '')
          .. (tt and ('\nGap to the car ahead. ' .. tt) or '')
          .. ((row.bestFromFile or row.lastFromFile) and '\nLap times calculated from the replay file.' or ''))
      end
      if row.index == focused then
        ui.drawRect(p, vec2(p.x + width, p.y + h), level and level.strong or DIM)
      end
    end
    if #rows == 0 then ui.textColored('No cars.', DIM) end
  end)
end

local function drawJumpTest()
  if not replayActive() then
    ui.textColored('Start a replay to test jumping.', DIM)
    return
  end
  if not hasFunction(ac, 'setReplayPosition') then
    ui.textColored('This CSP version has no ac.setReplayPosition: jumping is not possible (' .. cspVersion() .. ').', WARN)
    return
  end
  local t, d = replayTime() or 0, replayDuration() or 0
  local followed = focusedCar()
  ui.text('Jump and keep following the same car' .. (followed and (' (' .. driverName(followed) .. ')') or '') .. ':')
  for _, step in ipairs({ -60, -10, -1, 1, 10, 60 }) do
    if ui.button(string.format('%+d s', step)) then jumpToTime(math.max(0, t + step), followed) end
    ui.sameLine()
  end
  if ui.button('Start') then jumpToFrame(0, followed) end
  ui.sameLine()
  if ui.button('Middle') then jumpToTime(d / 2, followed) end

  ui.text('Drag to jump:')
  ui.setNextItemWidth(ui.availableSpaceX())
  local value, changed = ui.slider('##position', t, 0, math.max(d, 1), fmtTime(t) .. ' / ' .. fmtTime(d))
  if changed then jumpToTime(value, nil) end

  ui.separator()
  ui.text('Jump back 10 s and follow another car (tests jump + focus together):')
  for _, row in ipairs(cls.rows) do
    if row.pos <= 6 then
      if ui.button(row.pos .. '. ' .. row.name .. '##jf' .. row.index) then
        jumpToTime(math.max(0, t - 10), row.index)
      end
      if row.pos % 3 ~= 0 then ui.sameLine() end
    end
  end
  ui.newLine()
  ui.separator()
  if jump.pending then
    ui.textColored('Checking the jump ...', DIM)
  elseif jump.result then
    textWrappedColored(jump.result, jump.resultGood and GOOD or WARN)
  end
end

local function drawReplayFile()
  if rf.source == nil and not rf.loading then findReplay() end
  ui.text('Replay file: ' .. (rf.path and fileName(rf.path) or 'not found'))
  if rf.path then
    ui.textColored('  ' .. rf.path, DIM)
    ui.textColored('  found by: ' .. tostring(rf.source), DIM)
    if hasFunction(io, 'fileSize') then
      local ok, size = pcall(io.fileSize, rf.path)
      if ok and type(size) == 'number' and size >= 0 then ui.textColored(string.format('  size: %.1f MB', size / 1e6), DIM) end
    end
  end
  if ui.button(rf.loading and 'Reading ...' or 'Read file (speed test)') and not rf.loading then readReplay() end
  ui.sameLine()
  if ui.button('Open file...') then openReplayDialog() end
  ui.sameLine()
  if ui.button('Search again') then rf.source = nil; rf.info = nil; findReplay() end
  if rf.status then textWrappedColored(rf.status, rf.statusGood == false and WARN or rf.statusGood and GOOD or DIM) end

  if lapData.message or lapData.state == 'computing' then
    local text = lapData.state == 'computing' and string.format('Laps: %.0f %%', lapData.percent) or lapData.message
    textWrappedColored(text, lapData.state == 'failed' and WARN or lapData.state == 'ready' and GOOD or DIM)
  end
  local info = rf.info
  if not info then return end
  ui.text(string.format('Format %d, %s ms per frame, %d frames (%s), track %s %s, %d cars.', info.version,
    tostring(info.intervalMs), info.frames, fmtTime(info.durationS), info.track, info.layout, info.numCars))
  if info.warning then ui.textColored(info.warning, WARN) end
  local frames = field(sim, 'replayFrames')
  if type(frames) == 'number' and frames > 0 and math.abs(frames - info.frames) > 2 then
    ui.textColored(string.format('The replay that plays has %d frames, this file %d: is it the same replay?',
      frames, info.frames), WARN)
  end

  -- Is car N in the file the same as car N in the game? (needed to focus the right car)
  local same, total = 0, 0
  for _, c in ipairs(info.cars) do
    if c.hasPositions then
      total = total + 1
      if driverName(c.index) == c.driver then same = same + 1 end
    end
  end
  ui.textColored(string.format('Car order: %d of %d cars have the same driver in the file and in the game.', same, total),
    same == total and GOOD or WARN)

  ui.childWindow('##cars', vec2(0, ui.availableSpaceY()), false, function()
    local p = ui.getCursor()
    -- Best lap in the file (only cars whose lap times are stored, e.g. the one that recorded
    -- the replay) next to the best lap calculated from the line crossings, to check them
    local cols = { 0, 30, 230, 430, 500, 580, 680, 790 }
    local titles = { '#', 'Driver in file', 'Driver in game', 'Frames', 'Laps in file', 'Best (file)', 'Best (calc.)',
      'Position data' }
    local endS = info.frames * info.intervalMs / 1000
    for k, x in ipairs(cols) do
      ui.setCursor(vec2(p.x + x, p.y))
      ui.textColored(titles[k], DIM)
    end
    for _, c in ipairs(info.cars) do
      p = ui.getCursor()
      local game = driverName(c.index)
      local bestFile = nil
      for _, ms in ipairs(c.laps) do
        if ms > 0 and (not bestFile or ms < bestFile) then bestFile = ms end
      end
      local _, bestCalc = fileLapTimes(c.index, endS)
      local cells = { tostring(c.index), c.driver, game, tostring(c.frameCount), tostring(#c.laps),
        fmtLapTime(bestFile), fmtLapTime(bestCalc), c.hasPositions and 'yes' or 'none (left out)' }
      for k, x in ipairs(cols) do
        ui.setCursor(vec2(p.x + x, p.y))
        local colour = WHITE
        if k == 3 and game ~= c.driver then colour = WARN end
        if not c.hasPositions then colour = DIM end
        ui.textColored(cells[k], colour)
      end
    end
  end)
end

local function yesNo(v) return v and 'yes' or 'NO' end

local function drawCspCheck()
  ui.text(cspVersion())
  ui.text('Functions:')
  for _, n in ipairs({ 'setReplayPosition', 'focusCar', 'getReplayFilename', 'onReplay', 'getDriverName',
    'worldCoordinateToTrackProgress', 'hasTrackSpline' }) do
    ui.textColored('  ac.' .. n .. ': ' .. yesNo(hasFunction(ac, n)), hasFunction(ac, n) and WHITE or WARN)
  end
  for _, n in ipairs({ 'loadAsync', 'load', 'fileSize' }) do
    ui.textColored('  io.' .. n .. ': ' .. yesNo(hasFunction(io, n)), hasFunction(io, n) and WHITE or WARN)
  end
  ui.textColored('  os.openFileDialog: ' .. yesNo(hasFunction(os, 'openFileDialog')), WHITE)
  ui.text('Events used for resetting the lap count:')
  for _, n in ipairs({ 'onReplay', 'onSessionStart', 'onCarJumped', 'onClientConnected', 'onClientDisconnected' }) do
    ui.textColored('  ac.' .. n .. ': ' .. yesNo(events[n]), events[n] and WHITE or WARN)
  end
  ui.textColored(string.format('  session changes seen: %d', session.changes), DIM)
  ui.text('Tower:')
  ui.textColored('  module src/names.lua: ' .. (Names and 'loaded' or 'NOT loaded'), Names and WHITE or WARN)
  ui.textColored('  settings kept between sessions (ac.storage): ' .. yesNo(stored ~= nil), stored and WHITE or WARN)
  local okOpen, open = pcall(ac.isWindowOpen, tower.windowId)
  ui.textColored('  ac.isWindowOpen(\'' .. tower.windowId .. '\'): ' .. (okOpen and tostring(open) or 'not available'), DIM)
  ui.textColored('  hide for screenshots: ' .. tostring(tower.windowResult or 'no screenshot yet'), DIM)
  local f = focusedCar()
  if f and tower.meta[f] then ui.textColored('  livery of the followed car: ' .. tostring(tower.meta[f].image), DIM) end
  ui.text('Windows of this app known to CSP (ac.getAppWindows):')
  local okW, windows = pcall(ac.getAppWindows)
  if okW and type(windows) == 'table' then
    for _, w in ipairs(windows) do
      local name, title = tostring(w.name), tostring(w.title)
      if (name .. title):lower():find('action', 1, true) then
        ui.textColored(string.format('  name "%s", title "%s"', name, title), DIM)
      end
    end
  else
    ui.textColored('  not available', DIM)
  end
  ui.textColored('  module src/replayfile.lua: ' .. (ReplayFile and 'loaded' or 'NOT loaded'), ReplayFile and WHITE or WARN)
  ui.text('Sim fields:')
  for _, n in ipairs({ 'isReplayActive', 'replayCurrentFrame', 'replayFrames', 'replayFrameMs', 'replayPlaybackRate',
    'carsCount', 'focusedCar', 'trackLengthM', 'currentSessionIndex', 'sessionsCount', 'raceSessionType',
    'isSessionStarted' }) do
    ui.textColored('  sim.' .. n .. ': ' .. tostring(field(sim, n)), DIM)
  end
  local f = focusedCar()
  if f then
    local ok, car = pcall(ac.getCar, f)
    if ok and car then
      ui.text('Followed car (' .. driverName(f) .. '), fields used for the classification:')
      for _, n in ipairs({ 'splinePosition', 'lapCount', 'distanceDrivenSessionKm', 'speedKmh', 'isInPitlane',
        'isActive', 'bestLapTimeMs', 'previousLapTimeMs', 'racePosition' }) do
        ui.textColored('  car.' .. n .. ': ' .. tostring(field(car, n)), DIM)
      end
    end
  end
end

-------------------------------------------------------------------------------- tower window

-- Window background: CSP's default, or dark with the chosen opacity. The window ID is the
-- ID in manifest.ini (CSP's own apps call ac.setWindowBackground('main', ...) the same way).
local bgApplied = {}
local function applyBackground(windowId, key)
  local v = settings[key]
  if bgApplied[windowId] == v then return end
  bgApplied[windowId] = v
  if not hasFunction(ac, 'setWindowBackground') then return end
  if v < 0 then
    pcall(ac.setWindowBackground, windowId, nil)
  else
    pcall(ac.setWindowBackground, windowId, rgbm(0.06, 0.06, 0.06, v / 100))
  end
end

local function backgroundSetting(key)
  ui.text('Background')
  if not hasFunction(ac, 'setWindowBackground') then
    ui.textColored('This CSP version has no ac.setWindowBackground.', WARN)
    return
  end
  local current = settings[key] < 0 and 60 or settings[key]
  ui.setNextItemWidth(150)
  local value, changed = ui.slider('##' .. key, current, 0, 100,
    settings[key] < 0 and 'CSP default' or 'Opacity %.0f%%')
  if changed then setSetting(key, math.floor(value + 0.5)) end
  ui.sameLine()
  if ui.button('Default##' .. key) then setSetting(key, -1) end
end

-------------------------------------------------------------------------------- text size, window size

-- The tower and the relative window draw their text with DirectWrite, which takes any
-- font size (ui.dwriteDrawText); without it, the normal UI font (one fixed size) is used.
local DWRITE = hasFunction(ui, 'dwriteDrawText') and hasFunction(ui, 'measureDWriteText')
local widthCache, widthCacheCount, heightCache = {}, 0, {}

local function textW(text, size)
  if not DWRITE then return ui.measureText(text).x end
  local key = size .. '|' .. text
  local w = widthCache[key]
  if not w then
    local ok, v = pcall(ui.measureDWriteText, text, size)
    w = (ok and v) and v.x or ui.measureText(text).x
    if widthCacheCount > 4000 then widthCache, widthCacheCount = {}, 0 end
    widthCache[key], widthCacheCount = w, widthCacheCount + 1
  end
  return w
end

local function textH(size)
  if not DWRITE then return ui.textLineHeight() end
  local hgt = heightCache[size]
  if not hgt then
    local ok, v = pcall(ui.measureDWriteText, 'Ag', size)
    hgt = (ok and v) and v.y or ui.textLineHeight()
    heightCache[size] = hgt
  end
  return hgt
end

local function textAt(text, x, y, colour, size)
  if DWRITE then
    ui.dwriteDrawText(text, size, vec2(x, y), colour)
  else
    ui.setCursor(vec2(x, y))
    ui.textColored(text, colour)
  end
end

-- Runs a window function with the DirectWrite font set (Segoe UI), and always pops it.
local function withFont(draw)
  return function(dt)
    if not DWRITE then return draw(dt) end
    ui.pushDWriteFont('Segoe UI')
    local ok, err = pcall(draw, dt)
    ui.popDWriteFont()
    if not ok then error(err, 0) end
  end
end

local function fontSetting(key)
  ui.text('Font size')
  ui.sameLine(110)
  if ui.button('<##' .. key, vec2(22, 0)) then setSetting(key, math.max(8, settings[key] - 1)) end
  ui.sameLine()
  ui.text(tostring(settings[key]))
  ui.sameLine()
  if ui.button('>##' .. key, vec2(22, 0)) then setSetting(key, math.min(32, settings[key] + 1)) end
  if not DWRITE then ui.textColored('This CSP version cannot change the font size.', WARN) end
end

local function autoSizeSetting(key)
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  if ui.menuItem('Auto size', settings[key], keep) then setSetting(key, not settings[key]) end
  if ui.itemHovered() then
    ui.setTooltip('On: the window takes the size of what it shows.\nOff: drag the window to the size you want.')
  end
end

-- Window size: with auto size the window gets exactly the size of its content
-- (ac.setWindowSizeConstraints with the same minimum and maximum); without, the user drags
-- it. The space around the content (title bar, padding) is the window size minus the
-- available space at the start of the window function; the smallest value seen is kept,
-- so a scroll bar that shows for a moment does not make the window grow.
local sizeState, overheadMin = {}, {}

local function windowOverhead(windowId)
  local ok, size = pcall(ui.windowSize)
  if not ok or not size then return nil end
  local o = vec2(size.x - ui.availableSpaceX(), size.y - ui.availableSpaceY())
  local m = overheadMin[windowId]
  if not m or o.x < m.x or o.y < m.y then
    m = vec2(m and math.min(m.x, o.x) or o.x, m and math.min(m.y, o.y) or o.y)
    overheadMin[windowId] = m
  end
  return m, size
end

local function sizeWindow(windowId, auto, contentW, contentH, overhead, current)
  if not hasFunction(ac, 'setWindowSizeConstraints') then return end
  if auto and overhead and current then
    local target = vec2(math.ceil(contentW + overhead.x), math.ceil(contentH + overhead.y))
    if sizeState[windowId] ~= 'auto' or math.abs(target.x - current.x) > 1 or math.abs(target.y - current.y) > 1 then
      pcall(ac.setWindowSizeConstraints, windowId, target, target)
      sizeState[windowId] = 'auto'
    end
  elseif not auto and sizeState[windowId] ~= 'free' then
    pcall(ac.setWindowSizeConstraints, windowId, vec2(80, 40), vec2(4000, 4000))
    sizeState[windowId] = 'free'
  end
end

local TOWER_STRIPE = rgbm(1, 1, 1, 0.04)
local TOWER_HEADER_BG = rgbm(0, 0, 0, 0.45)
local REPLAY_TAG = hex('#64b5f6')         -- light blue
local LIVE_TAG = hex('#ff5252')           -- red
local LEADER_BG = hex('#1e88e5')          -- the leader stands out in bright blue

local function fmtLapsUpper(n)
  return n == 1 and '+1 LAP' or string.format('+%d LAPS', n)
end

-- 1:02:03 or 12:34
local function fmtClock(seconds)
  seconds = math.max(0, math.floor(seconds))
  local h, m, sec = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
  if h > 0 then return string.format('%d:%02d:%02d', h, m, sec) end
  return string.format('%d:%02d', m, sec)
end

-- The interval: the time to the car ahead first; when the time cannot be estimated,
-- the distance; PIT or '-' only when neither is known.
local function towerGap(row)
  if row.pos == 1 then return '' end           -- the blue row shows the leader
  if row.aheadLaps then return fmtLapsUpper(row.aheadLaps) end
  if row.aheadS then return fmtGap(row.aheadS) end
  if row.aheadM and not row.pit then return fmtDist(row.aheadM) end
  return row.pit and 'PIT' or '-'
end

-- Extra columns, chosen with a right click on the tower (right of the interval).
local TOWER_EXTRAS = {
  { key = 'towerLeaderGap', title = 'To leader', label = 'Gap to the leader', sample = '+1:02.3', text = function(row)
    if row.pos == 1 then return '' end
    if row.leaderLaps then return fmtLapsUpper(row.leaderLaps) end
    return fmtGap(row.leaderS)
  end },
  { key = 'towerDistance', title = 'Distance', label = 'Distance to the car ahead', sample = '9999 ft', text = function(row)
    if row.pos == 1 or row.aheadLaps then return '' end
    return fmtDist(row.aheadM)
  end },
  { key = 'towerLap', title = 'Lap', label = 'Lap', sample = 'L99', text = function(row) return 'L' .. row.lap end },
  { key = 'towerLastLap', title = 'Last lap', label = 'Last lap', sample = '1:23.456', text = function(row) return fmtLapTime(row.lastMs) end },
  { key = 'towerBestLap', title = 'Best lap', label = 'Best lap', sample = '1:23.456', text = function(row) return fmtLapTime(row.bestMs) end },
  { key = 'towerSpeed', title = 'Speed', label = 'Speed', sample = '999 km/h', text = function(row)
    if settings.feet then return string.format('%.0f mph', row.speedKmh / 1.609344) end
    return string.format('%.0f km/h', row.speedKmh)
  end },
  { key = 'towerPitStops', title = 'Stops', label = 'Pit stops', sample = '99', text = function(row)
    return tostring(row.stops or 0)
  end },
  { key = 'towerTyreAge', title = 'Tyre', label = 'Laps on these tyres', sample = '99L', text = function(row)
    return row.tyreLaps and (row.tyreLaps .. 'L') or '-'
  end },
  { key = 'towerNumber', title = 'No.', label = 'Car number', sample = '#999', text = function(row, meta)
    return (type(meta.number) == 'number' and meta.number > 0) and ('#' .. meta.number) or ''
  end },
}

-- Header: lap of the leader (of the total when known) and the race time.
local function towerHeader(rows)
  local s = safeCall(ac.getSession, session.index or field(sim, 'currentSessionIndex') or 0)
  local live = not replayActive()
  local timed = live and s ~= nil and field(s, 'isTimedRace') == true
  local left, right
  if live and not isRaceSession() then
    left = sessionName():upper()
  elseif rows[1] then
    local total = (live and s ~= nil and not timed) and (field(s, 'laps') or 0) or 0
    left = total > 0 and string.format('LAP %d/%d', math.min(rows[1].lap, total), total)
      or string.format('LAP %d', rows[1].lap)
  end
  if not live then
    local f, ms = field(sim, 'replayCurrentFrame'), frameMs()
    if lapData.startFrame and type(f) == 'number' and ms then
      local t = (f - lapData.startFrame) * ms / 1000
      right = t < 0 and 'START' or fmtClock(t)
    end
  else
    local remaining = field(sim, 'sessionTimeLeft')
    if (timed or not isRaceSession()) and type(remaining) == 'number' and remaining > 0 then
      right = fmtClock(remaining / 1000) .. ' left'
    else
      local t = field(sim, 'currentSessionTime')
      if type(t) == 'number' and t ~= 0 then
        right = fmtClock(t / 1000)
      elseif s ~= nil then
        local start, now = field(s, 'startTime'), field(sim, 'time')
        if type(start) == 'number' and type(now) == 'number' and start > 0 then right = fmtClock((now - start) / 1000) end
      end
    end
  end
  return left, right
end

local function towerMenu()
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  ui.textColored('Names', DIM)
  if ui.menuItem('Full names', not settings.towerInitials, keep) then setSetting('towerInitials', false) end
  if ui.menuItem('Initials', settings.towerInitials, keep) then setSetting('towerInitials', true) end
  ui.separator()
  ui.textColored('Show', DIM)
  if ui.menuItem('Lap and race time', settings.towerHeader, keep) then setSetting('towerHeader', not settings.towerHeader) end
  if ui.menuItem('Trend arrows (at sector lines)', settings.towerTrend, keep) then setSetting('towerTrend', not settings.towerTrend) end
  flashSecondsSetting('towerSectorFlash', 'towerFlashS', 'towerFlashShow')
  for _, e in ipairs(TOWER_EXTRAS) do
    if ui.menuItem(e.label, settings[e.key], keep) then setSetting(e.key, not settings[e.key]) end
  end
  ui.separator()
  tyreSetting('towerTyres')
  ui.separator()
  gapMethodSetting()
end

-- Settings of the tower, opened by the gear icon in its title bar (or a right click).
function script.windowTowerSettings(dt)
  towerMenu()
  ui.separator()
  fontSetting('towerFont')
  autoSizeSetting('towerAutoSize')
  ui.separator()
  backgroundSetting('towerBgOpacity')
end

local function drawTower(dt)
  if field(sim, 'isMakingScreenshot') == true then return end   -- not on the photo
  applyBackground('tower', 'towerBgOpacity')
  local overhead, winSize = windowOverhead('tower')
  local auto = settings.towerAutoSize
  local fs = settings.towerFont
  local rows = cls.rows
  local lineH = textH(fs)
  local h = math.floor(lineH + fs * 0.55 + 2)
  local icon = h - 6
  local focused = focusedCar()
  local posRight = textW('88', fs) + 10          -- right edge of the position number
  local ix = posRight + 6                         -- livery icon
  local nameX = ix + icon + 6
  local trendW = settings.towerTrend and math.floor(lineH * 0.6) + 6 or 0
  local gapW = math.max(textW('+1 LAPS', fs), textW('Interval', fs)) + 12 + trendW
  local tagW = textW('PIT', fs) + 8
  local tyreMode = settings.towerTyres
  local tyreW = tyreColumnW(tyreMode, icon, DWRITE and fs or nil)

  local function labelOf(row)
    local meta = tower.meta[row.index] or {}
    return settings.towerInitials and (meta.initials or row.name) or row.name
  end

  -- widths: with auto size from the content, otherwise from the window
  local nameW = textW('WWWWW', fs)
  if auto then
    for _, row in ipairs(rows) do
      local w = textW(labelOf(row), fs)
      if row.pit and towerGap(row) ~= 'PIT' then w = w + tagW end
      nameW = math.max(nameW, w)
    end
  end
  local extras, extrasW = {}, 0
  local width = auto and math.huge or ui.availableSpaceX()
  for _, e in ipairs(TOWER_EXTRAS) do
    if settings[e.key] then
      local w = math.max(textW(e.sample, fs), textW(e.title, fs)) + 14
      -- (without auto size only the columns that fit: the interval and a short name first)
      if auto or nameX + nameW + 8 + tyreW + gapW + extrasW + w <= width then
        extras[#extras + 1] = { def = e, w = w }
        extrasW = extrasW + w
      end
    end
  end
  local left, right = nil, nil
  if settings.towerHeader then left, right = towerHeader(rows) end
  if auto then
    width = nameX + nameW + 8 + tyreW + gapW + extrasW
    if left or right then
      width = math.max(width, textW(left or '', fs) + textW(right or '', fs) + textW('REPLAY', fs) + 46)
    end
  end
  local gapRight = width - extrasW            -- right edge of the interval column
  local top = ui.getCursor().y

  if settings.towerHeader then
    local p = ui.getCursor()
    ui.drawRectFilled(p, vec2(p.x + width, p.y + h), TOWER_HEADER_BG)
    local ty = p.y + (h - lineH) / 2
    if left then textAt(left, p.x + 6, ty, WHITE, fs) end
    -- replay or live, next to the lap
    local tag = replayActive() and 'REPLAY' or 'LIVE'
    textAt(tag, p.x + 6 + (left and textW(left, fs) + 14 or 0), ty, replayActive() and REPLAY_TAG or LIVE_TAG, fs)
    if right then textAt(right, p.x + width - textW(right, fs) - 6, ty, WHITE, fs) end
    ui.setCursor(vec2(p.x, p.y + h + 2))
  end

  -- column titles, as soon as there is more than one number per row
  if #extras > 0 then
    local p = ui.getCursor()
    local function title(text, rightEdge)
      textAt(text, rightEdge - textW(text, fs) - 6, p.y, DIM, fs)
    end
    title('Interval', p.x + gapRight)
    local x = p.x + gapRight
    for _, c in ipairs(extras) do
      x = x + c.w
      title(c.def.title, x)
    end
    ui.setCursor(vec2(p.x, p.y + lineH + 2))
  end

  if #rows == 0 then
    local p = ui.getCursor()
    textAt('No cars.', p.x, p.y, DIM, fs)
    ui.setCursor(vec2(p.x, p.y + h))
  end
  for _, row in ipairs(rows) do
    local p = ui.getCursor()
    local level = row.level
    local leader = row.pos == 1
    if leader then
      ui.drawRectFilled(p, vec2(p.x + width, p.y + h), LEADER_BG)
    elseif level then
      ui.drawRectFilled(p, vec2(p.x + width, p.y + h), level.light)
    elseif row.pos % 2 == 0 then
      ui.drawRectFilled(p, vec2(p.x + width, p.y + h), TOWER_STRIPE)
    end
    local colour = (level and not leader) and DARK_TEXT or WHITE
    local ty = p.y + (h - lineH) / 2
    local meta = tower.meta[row.index] or {}

    local posText = tostring(row.pos)
    textAt(posText, p.x + posRight - textW(posText, fs), ty, colour, fs)

    if meta.image then
      pcall(ui.drawImage, meta.image, vec2(p.x + ix, p.y + 3), vec2(p.x + ix + icon, p.y + 3 + icon))
    end

    local gap = towerGap(row)
    local nameEnd = p.x + gapRight - gapW - tyreW
    if tyreW > 0 then
      drawTyre(tyreMode, row.tyre, nameEnd + 3, p.y + 3, tyreW - 6, h - 6, DWRITE and fs or nil)
    end
    if row.pit and gap ~= 'PIT' then
      -- small PIT tag between the name and the interval
      nameEnd = nameEnd - tagW
      textAt('PIT', nameEnd + 4, ty, (level and not leader) and DARK_TEXT or DIM, fs)
    end
    ui.pushClipRect(vec2(p.x + nameX, p.y), vec2(nameEnd, p.y + h))
    textAt(labelOf(row), p.x + nameX, ty, colour, fs)
    ui.popClipRect()

    local flash = settings.towerSectorFlash and sectorFlash(row.trend, row.trendAt, settings.towerFlashS,
      settings.towerFlashShow == 'gap' and row.trendGap and fmtGap(row.trendGap) or nil) or nil
    if flash then
      gap = flash
      drawFlash(flash, p.x + gapRight - 6, p.y, h, fs, row.trend < 0, function(t) return textW(t, fs) end,
        function(t, x, c) textAt(t, x, ty, c, fs) end)
    else
      textAt(gap, p.x + gapRight - textW(gap, fs) - 6, ty, colour, fs)
    end
    if trendW > 0 then
      local a = trendW - 6
      drawTrend(row.trend, p.x + gapRight - textW(gap, fs) - 6 - trendW + 2, p.y + (h - a) / 2, a, true)
    end

    local x = p.x + gapRight
    for _, c in ipairs(extras) do
      local text = c.def.text(row, meta)
      x = x + c.w
      if text ~= '' then textAt(text, x - textW(text, fs) - 6, ty, colour, fs) end
    end

    ui.setCursor(p)
    if ui.invisibleButton('##tower' .. row.index, vec2(width, h)) then focusCar(row.index) end
    if ui.itemHovered() then
      ui.drawRect(p, vec2(p.x + width, p.y + h), WHITE)
      local tt = trendText(row.trend)
      ui.setTooltip(row.name .. (row.tyreLong and ('\nTyres: ' .. row.tyreLong) or '')
        .. (tt and ('\nInterval. ' .. tt) or '')
        .. '\nClick: follow this car. Gear icon or right click: settings.')
    end
    if row.index == focused then
      ui.drawRect(p, vec2(p.x + width, p.y + h), (level and not leader) and level.strong or WHITE, 0, nil, 2)
    end
  end

  sizeWindow('tower', auto, width, ui.getCursor().y - top, overhead, winSize)

  -- one menu for the whole tower
  if ui.windowHovered() and ui.mouseClicked(ui.MouseButton and ui.MouseButton.Right or 1) then
    ui.openPopup('##towerMenu')
  end
  if ui.beginPopup('##towerMenu') then
    script.windowTowerSettings(0)
    ui.endPopup()
  end
end

script.windowTower = withFont(drawTower)

-------------------------------------------------------------------------------- relative window

-- The cars around the followed car as they drive on the track now, not in race order:
-- everything up to half a lap ahead on the track above, up to half a lap behind below.
-- A leader that is right behind on the track is shown behind, with a negative gap.

local REL_ME_BG = rgbm(1, 1, 1, 0.14)
local REL_ME_TEXT = hex('#ffd600')     -- the followed driver in yellow, like AC's realtime app
-- name colours for the lap difference, on the dark window and on a light (close) row
-- (vivid, so they stand out at a glance; a bar of the same colour at the left of the row)
local LAP_DOWN = { dark = hex('#40c4ff'), light = hex('#0d47a1'), bar = hex('#2196f3') }  -- blue: laps behind
local LAP_UP = { dark = hex('#69f0ae'), light = hex('#1b5e20'), bar = hex('#00c853') }    -- green: laps ahead
local REL_BAR_W = 4

-- Returns ahead (nearest first), behind (nearest first) and the followed row.
-- Computed once per classification update (10 times a second), like the other windows,
-- not every screen frame.
local relCache = {}

local function computeRelativeCars(focused)
  local rows = cls.rows
  local me = nil
  for _, r in ipairs(rows) do if r.index == focused then me = r break end end
  if not me then return nil end
  local L = cls.lengthM
  local ahead, behind = {}, {}
  for _, r in ipairs(rows) do
    if r ~= me and not (settings.relHidePit and r.pit) then
      local ds = r.spline - me.spline
      ds = ds - math.floor(ds + 0.5)            -- wrapped to -0.5 .. 0.5 of a lap
      local laps = math.floor(r.progress - me.progress - ds + 0.5)
      local e = { row = r, ds = ds, laps = laps, metres = L > 0 and ds * L or nil }
      -- time for the car behind to reach the spot of the car ahead
      if ds >= 0 then
        e.seconds = gapSeconds(ds, me, r, L)
        ahead[#ahead + 1] = e
      else
        e.seconds = gapSeconds(-ds, r, me, L)
        behind[#behind + 1] = e
      end
    end
  end
  table.sort(ahead, function(a, b) return a.ds < b.ds end)
  table.sort(behind, function(a, b) return a.ds > b.ds end)
  -- gaps between neighbours: every car to the next one towards the followed car
  for k, e in ipairs(ahead) do
    local nearer = k == 1 and { row = me, ds = 0 } or ahead[k - 1]
    local d = e.ds - nearer.ds
    e.nextMetres = L > 0 and d * L or nil
    e.nextSeconds = gapSeconds(d, nearer.row, e.row, L)
  end
  for k, e in ipairs(behind) do
    local nearer = k == 1 and { row = me, ds = 0 } or behind[k - 1]
    local d = nearer.ds - e.ds
    e.nextMetres = L > 0 and -d * L or nil
    e.nextSeconds = gapSeconds(d, e.row, nearer.row, L)
  end
  return ahead, behind, me
end

local function relativeCars()
  local focused = focusedCar()
  if relCache.stamp == cls.updated and relCache.focused == focused and relCache.hidePit == settings.relHidePit
      and relCache.method == settings.gapMethod then
    return relCache.ahead, relCache.behind, relCache.me
  end
  local ahead, behind, me = computeRelativeCars(focused)
  relCache = { stamp = cls.updated, focused = focused, hidePit = settings.relHidePit, method = settings.gapMethod,
    ahead = ahead, behind = behind, me = me }
  return ahead, behind, me
end

local function relativeMenu()
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  local function stepper(label, key)
    ui.text(label)
    ui.sameLine(110)
    if ui.button('-##' .. key, vec2(22, 0)) then setSetting(key, math.max(1, settings[key] - 1)) end
    ui.sameLine()
    ui.text(tostring(settings[key]))
    ui.sameLine()
    if ui.button('+##' .. key, vec2(22, 0)) then setSetting(key, math.min(5, settings[key] + 1)) end
  end
  stepper('Cars ahead', 'relAhead')
  stepper('Cars behind', 'relBehind')
  ui.separator()
  if ui.menuItem('Full names', not settings.relInitials, keep) then setSetting('relInitials', false) end
  if ui.menuItem('Initials', settings.relInitials, keep) then setSetting('relInitials', true) end
  ui.separator()
  if ui.menuItem('Race position', settings.relPosition, keep) then setSetting('relPosition', not settings.relPosition) end
  if ui.menuItem('Livery icon', settings.relIcon, keep) then setSetting('relIcon', not settings.relIcon) end
  if ui.menuItem('Time', settings.relTime, keep) then
    setSetting('relTime', not settings.relTime)
    if not settings.relTime and not settings.relDistance then setSetting('relDistance', true) end
  end
  if ui.menuItem('Distance', settings.relDistance, keep) then
    setSetting('relDistance', not settings.relDistance)
    if not settings.relTime and not settings.relDistance then setSetting('relTime', true) end
  end
  ui.separator()
  if ui.menuItem('Gap to the followed car', not settings.relGapNext, keep) then setSetting('relGapNext', false) end
  if ui.itemHovered() then ui.setTooltip('Every car: time and distance to the followed car (like AC\'s realtime app).') end
  if ui.menuItem('Gap to the next car', settings.relGapNext, keep) then setSetting('relGapNext', true) end
  if ui.itemHovered() then ui.setTooltip('Every car: time and distance to its neighbour towards the followed car (like the tower).') end
  ui.separator()
  if ui.menuItem('Click a name to follow that car', settings.relClickFollow, keep) then
    setSetting('relClickFollow', not settings.relClickFollow)
  end
  if ui.itemHovered() then ui.setTooltip('Off: clicking in the window does nothing, so no car gets followed by accident.') end
  ui.separator()
  if ui.menuItem('Hide cars in the pits', settings.relHidePit, keep) then setSetting('relHidePit', not settings.relHidePit) end
  if ui.itemHovered() then ui.setTooltip('Only cars that are driving on the track.') end
  ui.separator()
  ui.textColored('Close-car colours', DIM)
  if ui.menuItem('Only next to the followed car', settings.relCloseColours == 'near', keep) then setSetting('relCloseColours', 'near') end
  if ui.itemHovered() then ui.setTooltip('Yellow/orange/red only for the car right ahead and right behind, by its gap to the followed car.') end
  if ui.menuItem('All cars', settings.relCloseColours == 'all', keep) then setSetting('relCloseColours', 'all') end
  if ui.menuItem('Off', settings.relCloseColours == 'off', keep) then setSetting('relCloseColours', 'off') end
  ui.separator()
  gapMethodSetting()
  if ui.menuItem('Trend arrows (at sector lines)', settings.relTrend, keep) then setSetting('relTrend', not settings.relTrend) end
  flashSecondsSetting('relSectorFlash', 'relFlashS', 'relFlashShow')
  ui.separator()
  tyreSetting('relTyres')
  if ui.menuItem('Laps on these tyres', settings.relTyreAge, keep) then setSetting('relTyreAge', not settings.relTyreAge) end
  if ui.menuItem('Pit stops', settings.relPitStops, keep) then setSetting('relPitStops', not settings.relPitStops) end
  ui.separator()
  fontSetting('relFont')
  autoSizeSetting('relAutoSize')
  ui.separator()
  backgroundSetting('relBgOpacity')
end

local function fmtRelTime(seconds, sign)
  if seconds == nil then return '-' end
  if seconds < 10 then return string.format('%s%.2f', sign, seconds) end
  return string.format('%s%.1f', sign, seconds)
end

local function drawRelative(dt)
  if field(sim, 'isMakingScreenshot') == true then return end   -- not on the photo
  applyBackground('relative', 'relBgOpacity')
  local overhead, winSize = windowOverhead('relative')
  local auto = settings.relAutoSize
  local fs = settings.relFont
  local ahead, behind, me = relativeCars()
  local lineH = textH(fs)
  local h = math.floor(lineH + fs * 0.4 + 2)
  local icon = h - 6
  local hovered = ui.windowHovered()
  local top = ui.getCursor().y
  local width = auto and 0 or ui.availableSpaceX()

  if not me then
    local p = ui.getCursor()
    textAt('No car followed.', p.x, p.y, DIM, fs)
    ui.setCursor(vec2(p.x, p.y + h))
    width = math.max(width, textW('No car followed.', fs) + 8)
  else
    -- rows: furthest ahead at the top, the followed car in the middle
    local list = {}
    for k = math.min(settings.relAhead, #ahead), 1, -1 do list[#list + 1] = ahead[k] end
    list[#list + 1] = { row = me, me = true }
    for k = 1, math.min(settings.relBehind, #behind) do list[#list + 1] = behind[k] end

    -- the followed car is blue when a car shown behind it is a lap or more ahead of it
    local meLapped = false
    for k = 1, math.min(settings.relBehind, #behind) do
      if behind[k].laps > 0 then meLapped = true end
    end

    local timeW = settings.relTime and textW('-88.88', fs) + 12 or 0
    local distW = settings.relDistance and textW('-8888 ft', fs) + 12 or 0
    local posW = settings.relPosition and textW('P88', fs) + 8 or 0
    local iconW = settings.relIcon and icon + 5 or 0
    local nameX = REL_BAR_W + 4 + posW + iconW
    local tyreMode = settings.relTyres
    local tyreW = tyreColumnW(tyreMode, icon, DWRITE and fs or nil)
    local ageW = settings.relTyreAge and textW('99L', fs) + 8 or 0
    local stopsW = settings.relPitStops and textW('9x', fs) + 8 or 0
    local trendW = settings.relTrend and math.floor(lineH * 0.6) + 6 or 0
    tyreW = tyreW + ageW + stopsW

    local function labelOf(r, isMe)
      local meta = tower.meta[r.index] or {}
      local label = settings.relInitials and (meta.short or meta.initials or r.name) or r.name
      if r.pit and not isMe then label = label .. ' (PIT)' end
      return label
    end
    if auto then
      local nameW = textW('WWW', fs)
      for _, e in ipairs(list) do nameW = math.max(nameW, textW(labelOf(e.row, e.me), fs)) end
      width = nameX + nameW + 10 + tyreW + trendW + timeW + distW
    end

    for _, e in ipairs(list) do
      local r = e.row
      local p = ui.getCursor()
      local seconds, metres = e.seconds, e.metres
      if settings.relGapNext and not e.me then seconds, metres = e.nextSeconds, e.nextMetres end
      -- close colours: all rows, only the cars right next to the followed car, or none
      local level = nil
      if not e.me and settings.relCloseColours ~= 'off' then
        if settings.relCloseColours == 'all' then
          level = gapLevel(seconds, metres and math.abs(metres))
        elseif e == ahead[1] or e == behind[1] then
          level = gapLevel(e.seconds, e.metres and math.abs(e.metres))
        end
      end
      if e.me then
        ui.drawRectFilled(p, vec2(p.x + width, p.y + h), REL_ME_BG)
      elseif level then
        ui.drawRectFilled(p, vec2(p.x + width, p.y + h), level.light)
      end
      local light = level ~= nil
      local base = light and DARK_TEXT or WHITE
      local nameColour = base
      local lapColours = nil
      if e.me then
        if meLapped then lapColours = LAP_DOWN end
      elseif e.laps < 0 then
        lapColours = LAP_DOWN
      elseif e.laps > 0 then
        lapColours = LAP_UP
      end
      if r.pit and not e.me then base, lapColours = DIM, nil end
      if lapColours then
        nameColour = light and lapColours.light or lapColours.dark
        ui.drawRectFilled(p, vec2(p.x + REL_BAR_W, p.y + h), lapColours.bar)
      elseif r.pit and not e.me then
        nameColour = DIM
      end
      if e.me then base, nameColour = REL_ME_TEXT, REL_ME_TEXT end   -- the bar still shows a lap down
      local ty = p.y + (h - lineH) / 2
      local x = p.x + REL_BAR_W + 4

      if settings.relPosition then
        textAt('P' .. r.pos, x, ty, base, fs)
        x = x + posW
      end
      local meta = tower.meta[r.index] or {}
      if settings.relIcon then
        if meta.image then
          pcall(ui.drawImage, meta.image, vec2(x, p.y + 3), vec2(x + icon, p.y + 3 + icon))
        end
        x = x + iconW
      end
      local right = p.x + width - timeW - distW - tyreW - trendW
      ui.pushClipRect(vec2(x, p.y), vec2(right, p.y + h))
      textAt(labelOf(r, e.me), x, ty, nameColour, fs)
      ui.popClipRect()
      local tx = right
      local tyreIconW = tyreW - ageW - stopsW
      if tyreIconW > 0 then
        drawTyre(tyreMode, r.tyre, tx + 3, p.y + 3, tyreIconW - 6, h - 6, DWRITE and fs or nil)
        tx = tx + tyreIconW
      end
      if ageW > 0 then
        textAt(r.tyreLaps and (r.tyreLaps .. 'L') or '-', tx + 2, ty, base, fs)
        tx = tx + ageW
      end
      if stopsW > 0 then
        textAt((r.stops or 0) .. 'x', tx + 2, ty, base, fs)
        tx = tx + stopsW
      end
      -- trend relative to the followed driver: a car ahead of it -> its gap to that car;
      -- a car behind it -> that car's gap to it (smaller is then bad for the driver)
      local trend, trendAt, trendGap = nil, nil, nil
      if not e.me then
        if e.ds >= 0 then trend, trendAt, trendGap = sectorTrend(me.index, r.index)
        else trend, trendAt, trendGap = sectorTrend(r.index, me.index) end
      end
      if not e.me and trendW > 0 then
        local a = trendW - 6
        drawTrend(trend, tx + 2, p.y + (h - a) / 2, a, e.ds >= 0)
      end

      if not e.me then
        local sign = e.ds >= 0 and '+' or '-'
        -- for a few seconds after a sector line: the change instead of the time (or the
        -- distance when the time is not shown)
        local flash = settings.relSectorFlash and sectorFlash(trend, trendAt, settings.relFlashS,
          settings.relFlashShow == 'gap' and trendGap and fmtRelTime(trendGap, sign) or nil) or nil
        local good = flash and ((trend < 0) == (e.ds >= 0))
        local function flashAt(right)
          drawFlash(flash, right, p.y, h, fs, good, function(t) return textW(t, fs) end,
            function(t, x, c) textAt(t, x, ty, c, fs) end)
        end
        if settings.relTime then
          if flash then
            flashAt(p.x + width - distW - 6)
          else
            local t = fmtRelTime(seconds, sign)
            textAt(t, p.x + width - distW - textW(t, fs) - 6, ty, base, fs)
          end
        end
        if settings.relDistance then
          if flash and not settings.relTime then
            flashAt(p.x + width - 6)
          else
            local d = metres and (sign .. fmtDist(math.abs(metres))) or '-'
            textAt(d, p.x + width - textW(d, fs) - 6, ty, base, fs)
          end
        end
      end

      ui.setCursor(p)
      -- (the row stays an item when clicking is off, so a click does not drag the window)
      if ui.invisibleButton('##rel' .. r.index, vec2(width, h)) and settings.relClickFollow then focusCar(r.index) end
      if ui.itemHovered() then
        local lapText = (e.laps or 0) == 0 and 'same lap'
          or string.format('%+d lap%s', e.laps, math.abs(e.laps) == 1 and '' or 's')
        local tt = trendText(trend)
        ui.setTooltip(r.name .. (e.me and '' or (' (' .. lapText .. ')'))
          .. (r.tyreLong and ('\nTyres: ' .. r.tyreLong) or '')
          .. (tt and ('\nGap to you. ' .. tt) or '')
          .. ((settings.relPitStops or settings.relTyreAge) and string.format('\nPit stops: %d, laps on these tyres: %s',
            r.stops or 0, tostring(r.tyreLaps or '-')) or '')
          .. (settings.relClickFollow and '\nClick: follow this car.' or '')
          .. '\nGear icon or right click: settings.')
      end
    end
  end

  sizeWindow('relative', auto, width, ui.getCursor().y - top, overhead, winSize)

  -- the gear icon in the title bar (manifest FUNCTION_SETTINGS) opens the same settings
  if hovered and ui.mouseClicked(ui.MouseButton and ui.MouseButton.Right or 1) then
    ui.openPopup('##relMenu')
  end
  if ui.beginPopup('##relMenu') then
    relativeMenu()
    ui.endPopup()
  end
end

script.windowRelative = withFont(drawRelative)

-- Settings of the relative window, opened by the gear icon in its title bar.
function script.windowRelativeSettings(dt)
  relativeMenu()
end

function script.windowMain(dt)
  statusLine()
  ui.tabBar('##tabs', function()
    ui.tabItem('Classification', drawClassification)
    ui.tabItem('Jump test', drawJumpTest)
    ui.tabItem('Replay file', drawReplayFile)
    ui.tabItem('CSP check', drawCspCheck)
  end)
end
