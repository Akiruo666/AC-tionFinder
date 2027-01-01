-- AC-tionFinder: Jumping in the replay, finding and reading the replay file, laps and lap times from it.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-------------------------------------------------------------------------------- jump test

jump = { pending = nil, result = nil, resultGood = nil, lastTarget = nil }

-- Jumps to a replay frame, then follows `carIndex` (if given). The result is checked
-- in script.update: did the replay frame really move there?
function jumpToFrame(frame, carIndex)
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

function jumpToTime(seconds, carIndex)
  local ms = frameMs()
  if not ms then
    jump.result, jump.resultGood = 'This CSP version does not tell the replay frame length (sim.replayFrameMs).', false
    return false
  end
  return jumpToFrame(seconds * 1000 / ms, carIndex)
end

function checkJump()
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

REPLAY_DIR = ac.getFolder(ac.FolderID.Replays)
RACE_INI = ac.getFolder(ac.FolderID.Cfg) .. '/race.ini'

rf = { path = nil, source = nil, status = nil, statusGood = nil, info = nil, loading = false }

function fileExists(path)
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
function resolveReplayPath(name)
  local path = name
  if not (name:match('^%a:') or name:match('^[/\\]')) then path = REPLAY_DIR .. '/' .. name end
  if not fileExists(path) and not path:lower():match('%.acreplay$') and fileExists(path .. '.acreplay') then
    path = path .. '.acreplay'
  end
  return path
end

function raceIniReplay()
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

function findReplay()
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
lapJob = nil
RACE_START_WINDOW_S = 8     -- a race: this share of the cars starts moving within this time ...
RACE_START_SHARE = 0.7      -- ... of the first one (a standing start)
LAP_JOB_BUDGET_S = 0.004

function startLapJob(info, positions)
  local frames = field(sim, 'replayFrames')
  if not info.v2 and type(frames) == 'number' and frames > 0 and math.abs(frames - info.frames) > 2 then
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
  -- race or not, from the start of the field (for a replay whose file name says nothing)
  -- (not known when fewer than 3 cars start from standstill: a replay that begins in the middle
  -- of a session, which can also be the end of a long race)
  local okSpread, share, moved, starters = pcall(ReplayFile.startSpread, positions,
    positions.step * info.intervalMs / 1000, 15, RACE_START_WINDOW_S)
  lapData.raceLike = nil
  if okSpread and type(starters) == 'number' and starters >= 3 then lapData.raceLike = share >= RACE_START_SHARE end
  lapData.startShare = okSpread and share or nil
  lapData.state, lapData.percent, lapData.progress = 'computing', 0, {}
  lapData.breaks = {}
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
      local okB, breaks = pcall(ReplayFile.findBreaks, car.pos, count, positions.step * info.intervalMs / 1000)
      lapData.breaks[car.index] = okB and breaks or {}
    end
    lapData.percent = 100
    lapData.positions = positions                     -- kept for the speed (fileSpeedKmh)
    lapData.sampleS = positions.step * info.intervalMs / 1000
    if computeReplaySectors then pcall(computeReplaySectors) end   -- sector times (src/app/sectors.lua)
    lapData.state = 'ready'
    if startActionsJob then pcall(startActionsJob) end             -- overtakes, battles, stunts (0.43)
    lapData.message = string.format('Laps from the replay file (%d cars).', #cars)
  end)
end

function runLapJob()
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

-- v2 replays (CSP 0.3.2): the positions come from CSP's own reader, ac.ReplayFile() (the
-- format is zstd-compressed, which LuaJIT cannot unpack). Every car is sampled about every 90 ms
-- (a whole number of replay frames), in slices with a percentage, into the same arrays the v16
-- reader makes; then the same lap job runs. A sample of a car that is not connected counts as
-- "no data" (0, 0, 0).
-- Reads a field of what ac.ReplayFile() returns, a Lua table or a C struct (cdata), or nil.
local function v2Field(obj, key)
  if obj == nil then return nil end
  local ok, v = pcall(function() return obj[key] end)
  if ok then return v end
  return nil
end

-- x, y, z of a sample (sample.position, or the sample itself if it is a vector), or nil
local function v2Position(s)
  local p = v2Field(s, 'position') or v2Field(s, 'pos')
  if p == nil and v2Field(s, 'x') ~= nil then p = s end
  local x, y, z = tonumber(v2Field(p, 'x')), tonumber(v2Field(p, 'y')), tonumber(v2Field(p, 'z'))
  if not x or not y or not z then return nil end
  return x, y, z
end

-- A short description of what sample() gave, for the message when no positions were found.
local function v2Describe(file, car, t)
  local ok, s = pcall(file.sample, file, car, t)
  if not ok then return 'sample(' .. car .. ', ' .. t .. ') failed: ' .. tostring(s) end
  local text = 'sample(' .. car .. ', ' .. string.format('%.0f', t) .. ') gave ' .. type(s)
  local keys = {}
  if type(s) == 'table' then
    for k in pairs(s) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    text = text .. ' {' .. table.concat(keys, ', ') .. '}'
  else
    text = text .. ' ' .. tostring(s)
  end
  local p = v2Field(s, 'position')
  return text .. ', position = ' .. tostring(p) .. ' (' .. type(p) .. ')'
end

-- Extra data of v2 replays, for the windows: whether a car is connected, and its returns to the
-- pits (teleports). Filled by the v2 job, emptied when another replay is read.
v2Extra = { ready = false, sampleS = nil, count = 0, conn = {}, connEvents = {}, teleports = {}, summary = nil,
  firstTeleport = nil }

PIT_TELEPORT_MIN_M = 3      -- a teleport shorter than this is no return to the pits
PIT_TELEPORT_MAX_M = 5000   -- longer: a glitch (one sample thousands of km away)
PIT_LEFT_M = 30             -- the car left the pits when it is this far from where it landed

-- Connected state from a sample's or an event's value: true, false or nil (not given).
local function v2Bool(v)
  if v == true or v == false then return v end
  if type(v) == 'number' then return v ~= 0 end
  return nil
end

local function v2Text(v)
  if type(v) == 'string' then return v:lower() end
  return nil
end

-- A short description of one event (its fields), for the Replay file tab.
local function v2DescribeEvent(e)
  if type(e) ~= 'table' then return type(e) .. ' ' .. tostring(e) end
  local parts = {}
  for k, v in pairs(e) do parts[#parts + 1] = tostring(k) .. '=' .. tostring(v) end
  table.sort(parts)
  return '{' .. table.concat(parts, ' ') .. '}'
end

-- Reads file:events(): counts per type, the teleports and connect / disconnect events per car.
-- The field names are not documented for Lua; several spellings are tried.
local function readV2Events(file)
  local ok, list = pcall(function() return file:events() end)
  if not ok or type(list) ~= 'table' then
    v2Extra.summary = 'events: not available (' .. tostring(ok and type(list) or list) .. ')'
    return
  end
  local counts, order = {}, {}
  for _, e in ipairs(list) do
    local kind = v2Text(v2Field(e, 'type')) or v2Text(v2Field(e, 'name')) or v2Text(v2Field(e, 'event'))
      or v2Text(v2Field(e, 'kind')) or '?'
    if not counts[kind] then counts[kind] = 0; order[#order + 1] = kind end
    counts[kind] = counts[kind] + 1
    local car = tonumber(v2Field(e, 'car')) or tonumber(v2Field(e, 'carIndex')) or tonumber(v2Field(e, 'index'))
    local t = tonumber(v2Field(e, 'time')) or tonumber(v2Field(e, 't'))
    if car and t then
      if kind:find('teleport') then
        local list2 = v2Extra.teleports[car] or {}
        v2Extra.teleports[car] = list2
        list2[#list2 + 1] = { t = t, dist = tonumber(v2Field(e, 'distance')) or tonumber(v2Field(e, 'dist')) }
        if not v2Extra.firstTeleport then v2Extra.firstTeleport = v2DescribeEvent(e) end
      elseif kind:find('disconnect') or kind:find('connect') then
        local list2 = v2Extra.connEvents[car] or {}
        v2Extra.connEvents[car] = list2
        list2[#list2 + 1] = { t = t, on = kind:find('disconnect') == nil }
      end
    end
  end
  for _, l in pairs(v2Extra.teleports) do table.sort(l, function(a, b) return a.t < b.t end) end
  for _, l in pairs(v2Extra.connEvents) do table.sort(l, function(a, b) return a.t < b.t end) end
  local parts = {}
  for _, k in ipairs(order) do parts[#parts + 1] = k .. ' ' .. counts[k] end
  v2Extra.summary = 'events: ' .. (#parts > 0 and table.concat(parts, ', ') or 'none')
end

-- For every teleport: when the car left the place it landed (more than PIT_LEFT_M away, before
-- its next teleport), or nil when it stayed there (e.g. back to the pits after the finish).
local function findLeftAt(positions, sampleS, count)
  for car, list in pairs(v2Extra.teleports) do
    local c = positions.cars[car]
    for n, tp in ipairs(list) do
      if c then
        local untilS = list[n + 1] and list[n + 1].t or math.huge
        local k = math.max(0, math.ceil((tp.t + 1) / sampleS))
        while k < count and c.x[k] == 0 and c.z[k] == 0 do k = k + 1 end
        if k < count and k * sampleS < untilS then
          local x0, z0 = c.x[k], c.z[k]
          for j = k + 1, count - 1 do
            if j * sampleS >= untilS then break end
            local x, z = c.x[j], c.z[j]
            if (x ~= 0 or z ~= 0) and (x - x0) ^ 2 + (z - z0) ^ 2 > PIT_LEFT_M * PIT_LEFT_M then
              tp.leftAt = j * sampleS
              break
            end
          end
        end
      end
    end
  end
end

-- Whether a car is connected at replay time nowS: true, false or nil (not known).
function v2Connected(index, nowS)
  if not v2Extra.ready then return nil end
  local c = v2Extra.conn[index]
  if c then
    local k = math.max(0, math.min(v2Extra.count - 1, math.floor(nowS / v2Extra.sampleS + 0.5)))
    if c[k] == 2 then return false elseif c[k] == 1 then return true end
  end
  local state = nil
  for _, e in ipairs(v2Extra.connEvents[index] or {}) do
    if e.t > nowS then break end
    state = e.on
  end
  return state
end

-- Whether a car crossed the finish line after replay time s (from the lap job's crossings):
-- a return to the pits is a pit stop only when the car rejoined the race, not when it drove
-- around after the finish (the user's replay: car 19).
local function crossedAfter(index, s)
  for _, t in pairs(lapData.crossings and lapData.crossings[index] or {}) do
    if type(t) == 'number' and t > s then return true end
  end
  return false
end

-- Returns to the pits of a car up to replay time nowS, from the teleports: the number it drove
-- out again and crossed the line after (pit stops) and whether it stands in the pits after one
-- now. nil when not known (no v2 data, or the race start was not found: the grid teleports must
-- not count).
function v2PitInfo(index, nowS)
  if not v2Extra.ready or not lapData.startFrame or not frameMs() then return nil end
  local startS = lapData.startFrame * frameMs() / 1000
  local stops, inPits = 0, false
  for _, tp in ipairs(v2Extra.teleports[index] or {}) do
    if tp.t > nowS then break end
    if tp.t > startS + 5 and (not tp.dist or (tp.dist >= PIT_TELEPORT_MIN_M and tp.dist <= PIT_TELEPORT_MAX_M)) then
      if tp.leftAt and tp.leftAt <= nowS then
        if tp.rejoined == nil and lapData.state == 'ready' then tp.rejoined = crossedAfter(index, tp.leftAt) end
        if tp.rejoined then stops = stops + 1 end
      else
        inPits = true
      end
    end
  end
  return stops, inPits
end

function startV2Job(info)
  if not hasFunction(ac, 'ReplayFile') then
    lapData.state, lapData.message = 'failed', 'This replay has the new format of CSP 0.3.2; reading it needs '
      .. 'ac.ReplayFile(), which this CSP version does not have (' .. cspVersion() .. ').'
    return
  end
  local okOpen, file, err = pcall(ac.ReplayFile)
  if not okOpen or not file then
    lapData.state, lapData.message = 'failed', 'CSP could not open the replay (new format): '
      .. tostring(okOpen and err or file)
    return
  end
  local okInfo, fileInfo = pcall(function() return file:info() end)
  local duration = okInfo and type(fileInfo) == 'table' and tonumber(fileInfo.duration) or nil
  if not duration or duration <= 0 then
    lapData.state, lapData.message = 'failed', 'CSP gives no length for this replay (ac.ReplayFile():info()).'
    pcall(function() file:close() end)
    return
  end
  local ms = frameMs() or info.intervalMs
  local step = math.max(1, math.floor(90 / ms + 0.5))
  local sampleS = step * ms / 1000
  local count = math.floor(duration / sampleS) + 1
  local carCount = (okInfo and type(fileInfo.cars) == 'table' and #fileInfo.cars > 0) and #fileInfo.cars or info.numCars
  info.v2Duration, info.v2Cars = duration, carCount
  lapData.state, lapData.percent = 'reading', 0
  v2Extra = { ready = false, sampleS = sampleS, count = count, conn = {}, connEvents = {}, teleports = {} }
  lapJob = coroutine.create(function()
    local positions = { step = step, count = count, cars = {} }
    local total = math.max(1, carCount * count)
    for i = 0, carCount - 1 do
      local x, y, z = ffi.new('float[?]', count), ffi.new('float[?]', count), ffi.new('float[?]', count)
      local conn = ffi.new('uint8_t[?]', count)       -- 0 not known, 1 connected, 2 not connected
      -- for the overtakes, battles and stunts (0.43): speed, brake and tilt (no wheel load: CSP's
      -- sample() has none, so no jumps or two wheels in this format)
      local speed, brake, tilt = ffi.new('float[?]', count), ffi.new('uint8_t[?]', count), ffi.new('uint8_t[?]', count)
      local anySpeed, anyBrake, anyTilt = false, false, false
      local any, anyConn = false, false
      for k = 0, count - 1 do
        local ok, s = pcall(file.sample, file, i, k * sampleS)
        if ok and s ~= nil then
          local c = v2Bool(v2Field(s, 'connected'))
          if c ~= nil then conn[k], anyConn = c and 1 or 2, true end
          if c ~= false then
            local px, py, pz = v2Position(s)
            if px and (px ~= 0 or pz ~= 0) then
              x[k], y[k], z[k] = px, py, pz
              any = true
            end
            local vel = v2Field(s, 'velocity')
            local vx, vy, vz = tonumber(v2Field(vel, 'x')), tonumber(v2Field(vel, 'y')), tonumber(v2Field(vel, 'z'))
            if vx and vy and vz then
              speed[k], anySpeed = 3.6 * math.sqrt(vx * vx + vy * vy + vz * vz), true
            end
            local br = tonumber(v2Field(s, 'brake'))
            if br then
              brake[k], anyBrake = math.max(0, math.min(255, math.floor((br <= 1.001 and br * 255 or br) + 0.5))), true
            end
            local uy = tonumber(v2Field(v2Field(s, 'up'), 'y'))
            if uy then
              tilt[k], anyTilt = math.floor(math.deg(math.acos(math.max(-1, math.min(1, uy)))) + 0.5), true
            end
          end
        end
        if k % 200 == 199 then
          lapData.percent = (i * count + k) / total * 100
          if clock() > lapData.deadline then coroutine.yield() end
        end
      end
      if any then
        positions.cars[i] = { x = x, y = y, z = z, speed = anySpeed and speed or nil, brake = anyBrake and brake or nil,
          tilt = anyTilt and tilt or nil }
      end
      if any and anyConn then v2Extra.conn[i] = conn end
    end
    local n = 0
    for _ in pairs(positions.cars) do n = n + 1 end
    if n == 0 then
      lapData.state, lapData.message = 'failed', 'ac.ReplayFile() gave no positions for any car ('
        .. v2Describe(file, 0, duration / 2) .. ').'
      pcall(function() file:close() end)
      return
    end
    local okE, errE = pcall(readV2Events, file)
    if not okE then v2Extra.summary = 'events: ' .. tostring(errE) end
    pcall(function() file:close() end)
    pcall(findLeftAt, positions, sampleS, count)
    v2Extra.ready = true
    -- the same lap job as for v16 replays (it replaces this job)
    startLapJob({ v2 = true, frames = count * step, intervalMs = ms }, positions)
  end)
end

function readReplay()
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
  v2Extra = { ready = false, sampleS = nil, count = 0, conn = {}, connEvents = {}, teleports = {} }
  lapData.state, lapData.percent, lapData.message, lapData.progress, lapData.startFrame = 'reading', 0, nil, {}, nil
  if resetActions then resetActions() end
  lapData.crossings = {}
  lapData.positions = nil
  lapData.step = 3                     -- every 3rd frame (v16); v2 replays choose their own step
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
    elseif info.v2 then
      info.sizeMB = #data / 1e6
      info.loadMs = (t1 - t0) * 1000
      info.parseMs = (t2 - t1) * 1000
      rf.info = info
      rf.status, rf.statusGood = string.format('New replay format of CSP 0.3.2 (%.1f MB): car list read; the '
        .. 'positions come from ac.ReplayFile().', info.sizeMB), true
      startV2Job(info)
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

function openReplayDialog()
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

end
