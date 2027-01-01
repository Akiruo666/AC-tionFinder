-- Reader for .acreplay files (format version 16), see docs/SPEC.md section 4.
--
-- This module only uses LuaJIT and its FFI, so it can be tested outside the game:
--   luajit tests/test_replayfile.lua <file.acreplay>
--
-- For now it reads the header and the car list (names, frame counts, laps) and checks
-- whether a car has position data. Reading all frames comes in the next step.

local ffi = require('ffi')
local bit = require('bit')

local M = {}

M.CAR_FRAME_SIZE = 256
M.FRAME_GAP = 20
M.SUPPORTED_VERSION = 16
-- CSP 0.3.2 writes a new format ("v2", see the OvertakeFinder docs/v2-format.md): the old header
-- with version 100 and one empty frame per car, then zstd-compressed chunks. This module reads
-- only its car list; the positions come from CSP's own reader, ac.ReplayFile() (src/app/replay.lua).
M.V2_VERSION = 100

-- Offsets inside the 256-byte car frame.
M.OFF_POSITION = 0      -- 3 x float32, metres (x, y = up, z)
M.OFF_VELOCITY = 164    -- 3 x float16, m/s
M.OFF_LAP_TIME = 220    -- uint32 ms, time in the current lap
M.OFF_TIRE_DIRT = 235   -- 4 x uint8
M.OFF_BRAKE = 245       -- uint8
M.OFF_ROTATION = 12     -- 3 x float16, radians: heading, then the two tilt angles
M.OFF_WHEEL_LOAD = 204  -- 4 x float16, newton: front left, front right, rear left, rear right
M.WHEEL_AIR_N = 10.0    -- a wheel with less load than this does not touch the ground
M.OFF_LAP = 246         -- uint8, 0 = first lap

local u8p = ffi.typeof('const uint8_t*')
local u32p = ffi.typeof('const uint32_t*')
local f32p = ffi.typeof('const float*')
local f64p = ffi.typeof('const double*')

-- Reader over a Lua string. The string must stay referenced while the reader is used
-- (the reader keeps it in `self.data`).
local Reader = {}
Reader.__index = Reader

local function newReader(data)
  return setmetatable({ data = data, ptr = ffi.cast(u8p, data), pos = 0, size = #data }, Reader)
end

function Reader:need(n)
  if self.pos + n > self.size then
    error(string.format('The file ended unexpectedly at offset %d.', self.pos), 0)
  end
end

function Reader:u32()
  self:need(4)
  local v = ffi.cast(u32p, self.ptr + self.pos)[0]
  self.pos = self.pos + 4
  return tonumber(v)
end

function Reader:f64()
  self:need(8)
  local v = ffi.cast(f64p, self.ptr + self.pos)[0]
  self.pos = self.pos + 8
  return tonumber(v)
end

function Reader:skip(n)
  if n < 0 then error(string.format('Negative skip at offset %d.', self.pos), 0) end
  self:need(n)
  self.pos = self.pos + n
end

function Reader:string(maxLen)
  local n = self:u32()
  if n > (maxLen or 512) then
    error(string.format('Implausible string length %d at offset %d.', n, self.pos - 4), 0)
  end
  self:need(n)
  local s = ffi.string(self.ptr + self.pos, n)
  self.pos = self.pos + n
  return s
end

-- True when the car has a position other than (0,0,0) in some of up to `samples`
-- frames spread over the recording (online replays list cars without any data).
local function hasPositions(ptr, base, stride, count, samples)
  local step = math.max(1, math.floor(count / samples))
  for f = 0, count - 1, step do
    local p = ffi.cast(f32p, ptr + base + f * stride + M.OFF_POSITION)
    if p[0] ~= 0 or p[1] ~= 0 or p[2] ~= 0 then return true end
  end
  return false
end

local function parse(data)
  local r = newReader(data)
  local info = {}
  info.version = r:u32()
  info.intervalMs = r:f64()
  if not (info.intervalMs >= 1 and info.intervalMs <= 1000) then
    error(string.format('Recording interval %s ms is not plausible.', tostring(info.intervalMs)), 0)
  end
  info.weather, info.track, info.layout = r:string(), r:string(), r:string()
  info.numCars, info.recordingIndex, info.numFrames, info.numTrackObjects = r:u32(), r:u32(), r:u32(), r:u32()
  if info.numCars < 1 or info.numCars > 256 then
    error(string.format('Car count %d is not plausible.', info.numCars), 0)
  end
  if info.numFrames < 1 or info.numFrames > 5000000 or info.numTrackObjects > 100000 then
    error(string.format('Frame/object count (%d/%d) is not plausible.', info.numFrames, info.numTrackObjects), 0)
  end
  r:skip((4 + 12 * info.numTrackObjects) * info.numFrames)

  info.cars = {}
  local minFrames = nil
  for index = 0, info.numCars - 1 do
    local car = { index = index }
    car.model, car.driver, car.nation, car.team, car.skin = r:string(), r:string(), r:string(), r:string(), r:string()
    car.frameCount = r:u32()
    car.wings = r:u32()
    local minCount = (info.version == M.V2_VERSION) and 1 or 2
    if car.frameCount < minCount or car.frameCount > 5000000 or car.wings > 64 then
      error(string.format('Car %d: frame count %d / wings %d not plausible.', index, car.frameCount, car.wings), 0)
    end
    r:skip(M.FRAME_GAP)
    car.base = r.pos
    car.stride = M.CAR_FRAME_SIZE + M.FRAME_GAP + 4 * car.wings
    r:skip((car.frameCount - 1) * car.stride + M.CAR_FRAME_SIZE + 4 * car.wings)
    local lapCount = r:u32()
    if lapCount > 1000 then
      error(string.format('Car %d: lap list length %d not plausible.', index, lapCount), 0)
    end
    car.laps = {}
    for k = 1, lapCount do
      car.laps[k] = r:u32()
      r:u32()             -- flag
    end
    if info.version == M.V2_VERSION then
      car.hasPositions = nil             -- not known from the header: the data is in the chunks
    else
      car.hasPositions = hasPositions(r.ptr, car.base, car.stride, car.frameCount, 400)
    end
    if not minFrames or car.frameCount < minFrames then minFrames = car.frameCount end
    info.cars[#info.cars + 1] = car
  end
  info.frames = minFrames            -- the replay is as long as its shortest car
  info.durationS = minFrames * info.intervalMs / 1000
  info.trailerBytes = r.size - r.pos
  return info
end

-- Copies the position of every car at every `step`-th frame into FFI float arrays, so
-- the file data (hundreds of MB) can be released afterwards.
-- Returns { step, count = samples per car, cars = { [carIndex] = { x, y, z } or nil } }.
-- Cars without position data get nil. A sample at (0,0,0) means "not on track".
-- float16 (IEEE half) to number, through a table of all 65536 values made on first use.
local halfTable = nil
local function halfToNumber(h)
  if not halfTable then
    halfTable = ffi.new('float[65536]')
    for u = 0, 65535 do
      local s = bit.band(bit.rshift(u, 15), 1)
      local e = bit.band(bit.rshift(u, 10), 0x1f)
      local f = bit.band(u, 0x3ff)
      local v
      if e == 0 then v = f * 2 ^ -24
      elseif e == 31 then v = (f == 0) and math.huge or 0 / 0
      else v = (1 + f / 1024) * 2 ^ (e - 15) end
      halfTable[u] = s == 1 and -v or v
    end
  end
  return halfTable[h]
end
M.halfToNumber = halfToNumber

-- Positions of every car at every `step`-th frame, and for the overtakes, battles and stunts
-- (0.43) also: speed (km/h, from the velocity), brake (0-255), the lowest tyre dirt of the four
-- wheels (> 0: all four off the tarmac), the wheels in the air (bits 0-3, load under 10 N) and
-- how far the car leans over (degrees, from the two tilt angles), as AC Overtake Finder reads them.
function M.readPositions(data, info, step)
  step = step or 3
  local ptr = ffi.cast(u8p, data)
  local u16p = ffi.typeof('const uint16_t*')
  local count = math.floor((info.frames - 1) / step) + 1
  local out = { step = step, count = count, cars = {} }
  for _, car in ipairs(info.cars) do
    if car.hasPositions then
      local x, y, z = ffi.new('float[?]', count), ffi.new('float[?]', count), ffi.new('float[?]', count)
      local speed, brake = ffi.new('float[?]', count), ffi.new('uint8_t[?]', count)
      local dirt, air, tilt = ffi.new('uint8_t[?]', count), ffi.new('uint8_t[?]', count), ffi.new('uint8_t[?]', count)
      for k = 0, count - 1 do
        local base = ptr + car.base + k * step * car.stride
        local p = ffi.cast(f32p, base + M.OFF_POSITION)
        x[k], y[k], z[k] = p[0], p[1], p[2]
        local v = ffi.cast(u16p, base + M.OFF_VELOCITY)
        local vx, vy, vz = halfToNumber(v[0]), halfToNumber(v[1]), halfToNumber(v[2])
        local s = 3.6 * math.sqrt(vx * vx + vy * vy + vz * vz)
        speed[k] = (s == s and s < 1500) and s or 0
        brake[k] = base[M.OFF_BRAKE]
        local d = base[M.OFF_TIRE_DIRT]
        for w = 1, 3 do d = math.min(d, base[M.OFF_TIRE_DIRT + w]) end
        dirt[k] = d
        local l = ffi.cast(u16p, base + M.OFF_WHEEL_LOAD)
        local m = 0
        for w = 0, 3 do if halfToNumber(l[w]) < M.WHEEL_AIR_N then m = m + bit.lshift(1, w) end end
        air[k] = m
        local r = ffi.cast(u16p, base + M.OFF_ROTATION)
        local a, b = halfToNumber(r[1]), halfToNumber(r[2])
        local c = (a == a and b == b) and math.cos(a) * math.cos(b) or 1
        tilt[k] = math.floor(math.deg(math.acos(math.max(-1, math.min(1, c)))) + 0.5)
      end
      out.cars[car.index] = { x = x, y = y, z = z, speed = speed, brake = brake, dirt = dirt, air = air, tilt = tilt }
    end
  end
  return out
end

-- Turns the track progress (0..1 along the AI line, -1 = unknown) of the samples of one
-- car into progress over the whole race: laps + fraction, written into `out` (a double
-- array).
--  * Before the race start (`startSample`, see findStart) nobody drives laps yet: a car
--    within `gridM` metres before the line stands on the grid (progress just below 0),
--    anywhere else it counts from 0. This is decided at every sample, because online a car
--    first appears in the pits or the garage and is then teleported to the grid.
--  * From the start on, only a real crossing of the line changes the lap: from above 0.8
--    to below 0.2 (or back when reversing). A teleport (to the pits, a reset) jumps
--    elsewhere on the lap and does not count.
-- Without a start sample the grid rule is applied at the first known sample only.
-- Unknown samples get the last known value; `known` (uint8 array, may be nil) gets 1 for
-- known samples.
function M.unwrapProgress(raw, count, out, known, lengthM, gridM, startSample)
  local laps, prev = 0, nil
  local gridFraction = (lengthM and lengthM > 0) and (gridM or 250) / lengthM or 0
  local last = 0 / 0
  for k = 0, count - 1 do
    local p = raw[k]
    if p >= 0 then
      if prev == nil or (startSample and k <= startSample) then
        laps = (p > 1 - gridFraction) and -1 or 0
      else
        if prev > 0.8 and p < 0.2 then laps = laps + 1
        elseif prev < 0.2 and p > 0.8 then laps = laps - 1 end
      end
      prev = p
      last = laps + p
      if known then known[k] = 1 end
    elseif known then
      known[k] = 0
    end
    out[k] = last
  end
end

-- Moments (seconds) at which a car's race progress first reaches each whole lap:
-- out[n] = time of reaching progress n (n = 0: the line the first time), interpolated
-- between the two samples around it. Unknown samples (NaN) are skipped; going back over the
-- line (reversing) does not count again. Lap n took out[n] - out[n - 1].
function M.lapCrossings(prog, count, sampleS)
  local out = {}
  local prevP, prevK = nil, nil
  for k = 0, count - 1 do
    local p = prog[k]
    if p == p then
      if prevP ~= nil then
        local a, b = math.floor(prevP), math.floor(p)
        for n = a + 1, b do
          if out[n] == nil then
            out[n] = (prevK + (k - prevK) * (n - prevP) / (p - prevP)) * sampleS
          end
        end
      end
      prevP, prevK = p, k
    end
  end
  return out
end

-- Sample at which the field starts moving (SPEC 8.2, same rule as battles.py: the first
-- sample where any car drives at least `minKmh`). `sampleS` is the time between two
-- samples. Returns nil when no car ever moves.
function M.findStart(positions, sampleS, minKmh)
  local limit = (minKmh or 15) / 3.6 * sampleS
  limit = limit * limit
  for k = 1, positions.count - 1 do
    for _, c in pairs(positions.cars) do
      local x0, z0 = c.x[k - 1], c.z[k - 1]
      local x1, z1 = c.x[k], c.z[k]
      if (x0 ~= 0 or z0 ~= 0) and (x1 ~= 0 or z1 ~= 0) then
        local dx, dy, dz = x1 - x0, c.y[k] - c.y[k - 1], z1 - z0
        local d = dx * dx + dy * dy + dz * dz
        -- moving, but not a teleport (> 15 m between two samples)
        if d >= limit and d < 225 then return k end
      end
    end
  end
  return nil
end

-- Stretches a car did not drive the track continuously, as { from, to } sample times (s), sorted:
-- from the last sample before to the first after a jump
-- (teleport to the pits, a reset, a glitch: further than JUMP_M plus 150 m/s between two samples
-- with data) or a gap in the data longer than GAP_S (not connected). A lap or sector with one of
-- these inside is not a real time (the user's practice replay: a teleport to the pits made a lap
-- of 1:00.1 where 1:08 was the best).
M.JUMP_M = 30
M.GAP_S = 1.0
function M.findBreaks(c, count, sampleS)
  local out = {}
  local prev = nil
  for k = 0, count - 1 do
    local x, y, z = c.x[k], c.y[k], c.z[k]
    if x ~= 0 or z ~= 0 then
      if prev then
        local dt = (k - prev) * sampleS
        local dx, dy, dz = x - c.x[prev], y - c.y[prev], z - c.z[prev]
        local maxM = M.JUMP_M + 150 * dt
        if dt > M.GAP_S or dx * dx + dy * dy + dz * dz > maxM * maxM then
          out[#out + 1] = { prev * sampleS, k * sampleS }
        end
      end
      prev = k
    end
  end
  return out
end

-- Whether the replay looks like a race: in a race nearly the whole field starts moving within a
-- few seconds (a standing start from the grid); in practice and qualifying cars leave the pits
-- at different moments. Only a start from standstill counts: a car already moving in its first
-- STILL_S of data (a replay that begins in the middle of a session) is no starter. Returns the
-- share of the cars that ever move which start from standstill within windowS of the first
-- starter, the number of cars that move and the number of starters (for a renamed replay file,
-- whose name no longer says R, Q or P).
M.STILL_S = 3
function M.startSpread(positions, sampleS, minKmh, windowS)
  local limit = (minKmh or 15) / 3.6 * sampleS
  limit = limit * limit
  local firstMove, n = {}, 0
  for index, c in pairs(positions.cars) do
    local s0 = nil
    for k = 1, positions.count - 1 do
      local x0, z0 = c.x[k - 1], c.z[k - 1]
      local x1, z1 = c.x[k], c.z[k]
      if (x0 ~= 0 or z0 ~= 0) and (x1 ~= 0 or z1 ~= 0) then
        s0 = s0 or (k - 1)
        local dx, dy, dz = x1 - x0, c.y[k] - c.y[k - 1], z1 - z0
        local d = dx * dx + dy * dy + dz * dz
        if d >= limit and d < 225 then
          n = n + 1
          if (k - s0) * sampleS >= M.STILL_S then firstMove[index] = k end
          break
        end
      end
    end
  end
  if n == 0 then return 0, 0, 0 end
  local first, starters = nil, 0
  for _, k in pairs(firstMove) do
    starters = starters + 1
    if not first or k < first then first = k end
  end
  local within = 0
  for _, k in pairs(firstMove) do
    if (k - first) * sampleS <= windowS then within = within + 1 end
  end
  return within / n, n, starters
end

-- Reads the header and car list of a replay held in a Lua string.
-- Returns info, or nil and an error message.
function M.readHeader(data)
  if type(data) ~= 'string' or #data < 16 then return nil, 'The file is empty or too small.' end
  local ok, result = pcall(parse, data)
  if not ok then return nil, tostring(result) end
  result.v2 = result.version == M.V2_VERSION
  if not result.v2 and result.version ~= M.SUPPORTED_VERSION then
    result.warning = string.format('Format version %d has not been tested (only %d has).',
      result.version, M.SUPPORTED_VERSION)
  end
  return result
end

return M
