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
    if computeReplaySectors then pcall(computeReplaySectors) end   -- sector times (src/app/sectors.lua)
    lapData.state = 'ready'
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
  lapJob = coroutine.create(function()
    local positions = { step = step, count = count, cars = {} }
    local total = math.max(1, carCount * count)
    for i = 0, carCount - 1 do
      local x, y, z = ffi.new('float[?]', count), ffi.new('float[?]', count), ffi.new('float[?]', count)
      local any = false
      for k = 0, count - 1 do
        local ok, s = pcall(file.sample, file, i, k * sampleS)
        if ok and s ~= nil and v2Field(s, 'connected') ~= false then
          local px, py, pz = v2Position(s)
          if px and (px ~= 0 or pz ~= 0) then
            x[k], y[k], z[k] = px, py, pz
            any = true
          end
        end
        if k % 200 == 199 then
          lapData.percent = (i * count + k) / total * 100
          if clock() > lapData.deadline then coroutine.yield() end
        end
      end
      if any then positions.cars[i] = { x = x, y = y, z = z } end
    end
    local n = 0
    for _ in pairs(positions.cars) do n = n + 1 end
    if n == 0 then
      lapData.state, lapData.message = 'failed', 'ac.ReplayFile() gave no positions for any car ('
        .. v2Describe(file, 0, duration / 2) .. ').'
      pcall(function() file:close() end)
      return
    end
    pcall(function() file:close() end)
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
  lapData.state, lapData.percent, lapData.message, lapData.progress, lapData.startFrame = 'reading', 0, nil, {}, nil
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
