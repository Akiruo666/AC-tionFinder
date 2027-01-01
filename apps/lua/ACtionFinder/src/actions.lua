-- AC-tionFinder: overtakes, battles and stunts found in a replay (0.43).
-- Pure Lua (no CSP), so it can be tested outside the game: luajit tests/test_actions.lua
-- The rules follow AC Overtake Finder (overtakes.py, battles.py, actions.py), on the app's
-- samples (every few frames) instead of every frame.
--
-- Input `ctx`:
--   count, sampleS       number of samples and seconds between them
--   lengthM              track length (m) of the AI line
--   startSample          sample where the field starts moving (or nil)
--   cars[index] = {
--     prog   progress over the race in laps (double array, NaN = no data)
--     x, y, z            positions (float arrays; 0,0,0 = no data)
--     speed  km/h (float array, may be nil), brake 0..255 (uint8, may be nil),
--     dirt   lowest tyre dirt of the four wheels (uint8, may be nil: > 0 = all four off),
--     air    wheels in the air, bits 0-3 (uint8, may be nil: no wheel load in the replay),
--     tilt   degrees the car leans over (uint8, may be nil),
--     breaks { {from, to}, ... } seconds where the car jumped or had no data
--   }
-- Every finder is a coroutine-friendly function: it calls ctx.yield() (when given) now and then,
-- so the app can spread the work over frames.

local M = {}
local floor, abs, sqrt, max, min = math.floor, math.abs, math.sqrt, math.max, math.min

-------------------------------------------------------------------------------- settings
M.DEADBAND_M = 3.0        -- a car must be this far in front before it counts as passed
M.MAX_GAP_M = 60.0        -- ignore "passes" between cars that were never this close
M.WINDOW_S = 3.0          -- off track / contact within this time of the pass count
M.OFF_S = 0.15            -- all four wheels off for at least this long
M.CONTACT_SPAN_S = 0.2    -- speed lost within this time ...
M.CONTACT_DROP_KMH = 12.0 -- ... this much without braking, or
M.CONTACT_HARD_DROP_KMH = 30.0   -- this much even with braking, is a contact
M.CONTACT_MIN_SPEED_KMH = 40.0
M.CONTACT_BRAKE_MAX = 40

M.CLOSE_S = 1.0           -- battles: gap that counts as a real fight
M.BATTLE_S = 2.0          -- gap within which the battle goes on (a pause)
M.MAX_PAUSE_S = 20.0      -- longest pause
M.MIN_CLOSE_S = 5.0       -- least close time
M.MIN_PAUSE_S = 1.5       -- shorter pauses belong to the close phase
M.DROPOUT_S = 1.0         -- unknown gap tolerated for this long
M.CAR_OVERLAP_M = 4.0     -- closer along the track: side by side
M.PREFILTER_M = 250.0     -- only pairs this close get a time gap
M.MOVING_KMH = 15.0       -- slower: stopped / pit stop, no battle
M.RED_S = 0.2
M.START_GROUP = 4         -- the start ends when no group of this many cars is left ...
M.START_MAX_S = 120.0     -- ... or after this long
M.SCORE_MIN_S = 30.0
M.PASS_MARGIN_S = 3.0

M.JUMP_MIN_S = 0.2
M.JUMP_MIN_KMH = 20.0
M.TWO_WHEELS_MIN_S = 0.5
M.TWO_WHEELS_MIN_KMH = 10.0
M.TWO_WHEELS_MIN_DEG = 15
M.SIDE_DEG = 70
M.ROOF_DEG = 135
M.SIDE_MIN_S = 0.5
M.LEFT_WHEELS, M.RIGHT_WHEELS, M.ALL_WHEELS = 5, 10, 15      -- 0b0101, 0b1010, 0b1111
M.AFTER_FINISH = 0.5      -- score factor of a stunt after the car's finish

-------------------------------------------------------------------------------- helpers
local function yield(ctx, fraction)
  if fraction and ctx.onProgress then ctx.onProgress(fraction) end
  if ctx.yield then ctx.yield() end
end

local function known(p) return p == p end

local function broken(car, a, b)
  for _, br in ipairs(car.breaks or {}) do
    if br[1] >= b then return false end
    if br[2] > a then return true end
  end
  return false
end

-- Samples where the car lost speed suddenly (a wall, a barrier or another car), one per second.
function M.contactSamples(car, count, sampleS)
  local sp, brake = car.speed, car.brake
  if not sp then return {} end
  local w = max(1, floor(M.CONTACT_SPAN_S / sampleS + 0.5))
  local out = {}
  local k = 0
  while k < count - w do
    local drop = sp[k] - sp[k + w]
    local braking = false
    if brake then
      for j = k, k + w do if brake[j] >= M.CONTACT_BRAKE_MAX then braking = true end end
    end
    if sp[k] >= M.CONTACT_MIN_SPEED_KMH and (drop >= M.CONTACT_HARD_DROP_KMH or (drop >= M.CONTACT_DROP_KMH and not braking)) then
      out[#out + 1] = k + floor(w / 2)
      k = k + max(1, floor(1 / sampleS))
    else
      k = k + 1
    end
  end
  return out
end

-- Whether the car had all four wheels off the track for OFF_S within samples lo..hi.
local function offTrack(car, lo, hi, sampleS)
  local dirt = car.dirt
  if not dirt then return false end
  local need = max(1, floor(M.OFF_S / sampleS + 0.5))
  local run = 0
  for k = lo, hi do
    if dirt[k] > 0 then run = run + 1 else run = 0 end
    if run >= need then return true end
  end
  return false
end

local function anyIn(list, lo, hi)
  for _, k in ipairs(list) do if k >= lo and k <= hi then return true end end
  return false
end

-- Sorted car indexes.
local function carList(ctx)
  local out = {}
  for index, c in pairs(ctx.cars) do if c.prog then out[#out + 1] = index end end
  table.sort(out)
  return out
end

-------------------------------------------------------------------------------- pair gaps
-- Time gap of a pair at every sample, measured from the positions like race timing (battles.py):
-- on the path of car a, the point nearest to car b now, and when a was there. Positive = a ahead
-- (a was there first), negative = b ahead; nil when the cars are far apart, one has no data or is
-- stopped, or b is not near a's path. `side` marks side by side samples (closer than a car along
-- a's path), `laps` the lap difference (lapping). The progress is only used to know roughly where
-- to search, so a drift in it (or an AI line that is not exact) does not change the gap.
M.MATCH_MAX_M = 12.0      -- car b must be this close to car a's path
M.SEARCH_S = 1.5          -- search this far around the guess (seconds of samples) ...
M.SEARCH_WIDE_S = 4.0     -- ... or this far without a good guess
M.CLOSING_MS = 60.0       -- two cars never close in faster than this (skip ahead)

-- Per car, once: distance driven along its own path (m) and the running maximum of its progress.
local function prepare(c, n, dt)
  if c.driven then return end
  local driven = {}
  local total, px, py, pz = 0, nil, nil, nil
  for k = 0, n - 1 do
    local x, y, z = c.x[k], c.y[k], c.z[k]
    if x ~= 0 or z ~= 0 then
      if px then
        local d = sqrt((x - px) ^ 2 + (y - py) ^ 2 + (z - pz) ^ 2)
        if d < 15 then total = total + d end          -- (a teleport is not driven)
      end
      px, py, pz = x, y, z
    end
    driven[k] = total
  end
  c.driven = driven
  local pmax, top = {}, -math.huge
  for k = 0, n - 1 do
    local v = c.prog[k]
    if v == v and v > top then top = v end
    pmax[k] = top
  end
  c.pmax = pmax
  local moving = {}
  for k = 0, n - 1 do
    if c.speed then
      moving[k] = c.speed[k] >= M.MOVING_KMH
    else
      local lo, hi = max(0, k - 2), min(n - 1, k + 2)
      moving[k] = (driven[hi] - driven[lo]) / max(1, hi - lo) / dt * 3.6 >= M.MOVING_KMH
    end
  end
  c.moving = moving
end

local function hasPos(c, k) return c.x[k] ~= 0 or c.z[k] ~= 0 end

local function nearest(c, px, py, pz, lo, hi)
  local best, bestD = nil, math.huge
  for t = lo, hi do
    if hasPos(c, t) then
      local d = (c.x[t] - px) ^ 2 + (c.y[t] - py) ^ 2 + (c.z[t] - pz) ^ 2
      if d < bestD then best, bestD = t, d end
    end
  end
  return best
end

-- Fractional sample and distance of point p to the path of c around sample t.
local function refine(c, t, px, py, pz, n)
  local bt, bd = t, sqrt((c.x[t] - px) ^ 2 + (c.y[t] - py) ^ 2 + (c.z[t] - pz) ^ 2)
  for i = t - 1, t do
    if i >= 0 and i + 1 < n and hasPos(c, i) and hasPos(c, i + 1) then
      local ax, ay, az = c.x[i], c.y[i], c.z[i]
      local dx, dy, dz = c.x[i + 1] - ax, c.y[i + 1] - ay, c.z[i + 1] - az
      local seg = dx * dx + dy * dy + dz * dz
      if seg > 1e-9 then
        local u = ((px - ax) * dx + (py - ay) * dy + (pz - az) * dz) / seg
        if u >= 0 and u <= 1 then
          local d = sqrt((ax + u * dx - px) ^ 2 + (ay + u * dy - py) ^ 2 + (az + u * dz - pz) ^ 2)
          if d < bd then bt, bd = i + u, d end
        end
      end
    end
  end
  return bt, bd
end

-- Where was car c closest to point p, searching guess +- half? nil when there is no true minimum
-- inside the data (the car was never, or not yet, there).
local function match(c, px, py, pz, guess, half, n)
  local lo, hi = max(0, guess - half), min(n - 1, guess + half)
  if lo > hi then return nil end
  local t = nearest(c, px, py, pz, lo, hi)
  if not t then return nil end
  if (t == lo and lo > 0) or (t == hi and hi < n - 1) then
    local lo2, hi2 = max(0, t - 4 * half), min(n - 1, t + 4 * half)
    t = nearest(c, px, py, pz, lo2, hi2)
    if not t or (t == lo2 and lo2 > 0) or (t == hi2 and hi2 < n - 1) then return nil end
  end
  if t == 0 or t == n - 1 then return nil end
  return refine(c, t, px, py, pz, n)
end

local function lowerBound(arr, n, target)
  local lo, hi = 0, n - 1
  if arr[hi] < target then return hi end
  while lo < hi do
    local mid = floor((lo + hi) / 2)
    if arr[mid] < target then lo = mid + 1 else hi = mid end
  end
  return lo
end

function M.pairGaps(ctx, a, b)
  local ca, cb = ctx.cars[a], ctx.cars[b]
  local n, dt, L = ctx.count, ctx.sampleS, ctx.lengthM
  prepare(ca, n, dt)
  prepare(cb, n, dt)
  local gaps, side, laps = {}, {}, {}
  local any = false
  local lock = nil
  local half = max(2, floor((ctx.exactProgress and M.SEARCH_S or M.SEARCH_WIDE_S) / dt + 0.5))
  local prefilter = ctx.exactProgress and M.PREFILTER_M or 450
  local k = 0
  while k < n do
    if k % 512 == 0 then yield(ctx) end
    local x, y = ca.prog[k], cb.prog[k]
    if not (known(x) and known(y) and ca.moving[k] and cb.moving[k] and hasPos(cb, k)) or L <= 0 then
      lock, k = nil, k + 1
    else
      local d = x - y
      local q = floor(d + 0.5)
      local e = (d - q) * L
      if abs(e) > prefilter then
        lock = nil
        k = k + 1 + max(0, floor((abs(e) - prefilter) / (M.CLOSING_MS * dt)))
      else
        local px, py, pz = cb.x[k], cb.y[k], cb.z[k]
        local t, lateral
        if lock then
          t, lateral = match(ca, px, py, pz, lock + 1, 3, n)
        else
          local guess = lowerBound(ca.pmax, n, y + q)
          t, lateral = match(ca, px, py, pz, guess, half, n)
        end
        if not t or lateral > M.MATCH_MAX_M then
          lock = nil
        else
          lock = floor(t + 0.5)
          local i = floor(t)
          local along = ca.driven[k] - (ca.driven[i] + ((ca.driven[min(n - 1, i + 1)] or ca.driven[i]) - ca.driven[i]) * (t - i))
          gaps[k], side[k], laps[k] = (k - t) * dt, abs(along) < M.CAR_OVERLAP_M, q
          any = true
        end
        k = k + 1
      end
    end
  end
  return any and { gaps = gaps, side = side, laps = laps } or nil
end

-------------------------------------------------------------------------------- overtakes
-- Every pass of one car by another: the moment the distance between them along the track
-- (the nearest lap multiple taken off) goes from clearly behind to clearly ahead. Kept and
-- marked, not filtered: lapping, off track (either car), contact.
function M.findOvertakes(ctx)
  local ids = carList(ctx)
  local n, dt, L = ctx.count, ctx.sampleS, ctx.lengthM
  local found = {}
  for ai = 1, #ids do
    for bi = ai + 1, #ids do
      local a, b = ids[ai], ids[bi]
      local pa, pb = ctx.cars[a].prog, ctx.cars[b].prog
      local state, qState, lastCross, prevE = 0, nil, nil, nil
      for k = 0, n - 1 do
        if k % 2048 == 0 then yield(ctx) end
        local x, y = pa[k], pb[k]
        if known(x) and known(y) then
          local d = x - y
          local q = floor(d + 0.5)
          local e = (d - q) * L
          if qState ~= nil and q ~= qState then state, lastCross = 0, nil end
          qState = q
          if prevE ~= nil and (prevE < 0) ~= (e < 0) and abs(e) < M.MAX_GAP_M then lastCross = k end
          prevE = e
          local new = (e > M.DEADBAND_M) and 1 or (e < -M.DEADBAND_M) and -1 or 0
          if new ~= 0 and new ~= state then
            if state ~= 0 and lastCross ~= nil and abs(e) < M.MAX_GAP_M * 2 then
              if new == 1 then
                found[#found + 1] = { k = lastCross, over = a, passed = b, q = q }
              else
                found[#found + 1] = { k = lastCross, over = b, passed = a, q = -q }
              end
            end
            state, lastCross = new, nil
          end
        else
          prevE = nil
        end
      end
    end
    yield(ctx, 0.2 * ai / #ids)
  end
  table.sort(found, function(p, q) return p.k < q.k end)
  local contacts = {}
  for _, i in ipairs(ids) do contacts[i] = M.contactSamples(ctx.cars[i], n, dt) end
  local window = floor(M.WINDOW_S / dt)
  local out = {}
  for _, f in ipairs(found) do
    local lo, hi = max(0, f.k - window), min(n - 1, f.k + window)
    local co, cp = ctx.cars[f.over], ctx.cars[f.passed]
    -- a teleport (to the pits, a reset) right there is no pass
    if not broken(co, (f.k - 2) * dt, (f.k + 2) * dt) and not broken(cp, (f.k - 2) * dt, (f.k + 2) * dt) then
      local o = { kind = 'overtake', sample = f.k, time = f.k * dt, over = f.over, passed = f.passed,
        lap = floor(co.prog[f.k]) + 1, lapping = f.q ~= 0, flags = {} }
      o.overOff = offTrack(co, lo, hi, dt)
      o.passedOff = offTrack(cp, lo, hi, dt)
      o.contact = anyIn(contacts[f.over], lo, hi) or anyIn(contacts[f.passed], lo, hi)
      if co.speed and cp.speed then o.speedDiff = co.speed[f.k] - cp.speed[f.k] end
      if o.lapping then o.flags[#o.flags + 1] = 'lapping' end
      if o.overOff then o.flags[#o.flags + 1] = 'overtaker off track' end
      if o.passedOff then o.flags[#o.flags + 1] = 'passed car off track' end
      if o.contact then o.flags[#o.flags + 1] = 'contact' end
      o.clean = not (o.lapping or o.overOff or o.passedOff or o.contact)
      out[#out + 1] = o
    end
  end
  return out, contacts
end

-------------------------------------------------------------------------------- battles
-- Sample ranges { k0, k1 } of the battles of one pair (see the rules in battles.py).
local function pairBattles(g, kStart, n, dt)
  local out = {}
  local k = kStart
  while k < n do
    local v = g[k]
    if v == nil or abs(v) > M.CLOSE_S then
      k = k + 1
    else
      local k0, lastClose, lastKnown, closeTotal = k, k, k, 0
      local j = k
      while j < n do
        local w = g[j]
        if w == nil then
          if (j - lastKnown) * dt > M.DROPOUT_S then break end
        else
          lastKnown = j
          local aw = abs(w)
          if aw > M.BATTLE_S then break end
          if aw <= M.CLOSE_S then
            lastClose, closeTotal = j, closeTotal + 1
          elseif (j - lastClose) * dt > M.MAX_PAUSE_S then
            break
          end
        end
        j = j + 1
      end
      if closeTotal * dt >= M.MIN_CLOSE_S then out[#out + 1] = { k0, lastClose } end
      k = max(j, lastClose + 1)
    end
  end
  return out
end

-- Numbers of a battle from the gaps of its pairs over samples k0..k1.
local function summarise(b, pairs, pg, k0, k1, dt, overtakes)
  local close, side, absgap = {}, {}, {}
  local lapping = false
  for _, pair in ipairs(pairs) do
    local s = pg[pair[1] .. ':' .. pair[2]]
    if s then
      for k = k0, k1 do
        local g = s.gaps[k]
        if g ~= nil then
          local ag = abs(g)
          if ag <= M.BATTLE_S then
            if absgap[k] == nil or ag < absgap[k] then absgap[k] = ag end
            if ag <= M.CLOSE_S then
              close[k] = true
              if s.laps[k] ~= 0 then lapping = true end
            end
            if s.side[k] then side[k] = true end
          end
        end
      end
    end
  end
  local closeN, redN, sideN, sum, minGap, best, bestGap, firstSide = 0, 0, 0, 0, nil, nil, nil, nil
  for k = k0, k1 do
    if close[k] then
      closeN, sum = closeN + 1, sum + absgap[k]
      if minGap == nil or absgap[k] < minGap then minGap = absgap[k] end
      if side[k] or absgap[k] < M.RED_S then redN = redN + 1 end
      if bestGap == nil or absgap[k] < bestGap then best, bestGap = k, absgap[k] end
    end
    if side[k] then
      sideN = sideN + 1
      firstSide = firstSide or k
    end
  end
  b.lapping = lapping
  b.closeS, b.redS, b.sideS = closeN * dt, redN * dt, sideN * dt
  b.minGap = minGap
  b.meanGap = closeN > 0 and sum / closeN or nil
  b.bestSample = firstSide or best or k0
  -- passes between its cars, just before, in or after the battle
  local lo, hi = (k0 * dt) - M.PASS_MARGIN_S, (k1 * dt) + M.PASS_MARGIN_S
  local inB = {}
  for _, c in ipairs(b.cars) do inB[c] = true end
  b.passes = {}
  for _, o in ipairs(overtakes or {}) do
    if o.time >= lo and o.time <= hi and inB[o.over] and inB[o.passed] then b.passes[#b.passes + 1] = o end
  end
  local minutes = max(M.SCORE_MIN_S, (k1 - k0) * dt) / 60
  b.score = (b.closeS + 2 * b.redS + 3 * b.sideS) / minutes + 10 * #b.passes
end

-- Where the start is over (battles.py _start_end): from 5 s after the field started moving, the
-- cars in order of progress; neighbours closer than BATTLE_S (distance / speed of the car behind)
-- form a group; when no group of START_GROUP cars is left the field has broken up. At most until
-- the leader finished lap 1, or START_MAX_S. Returns the sample and the reason, or nil.
local function startEnd(ctx, ids)
  local n, dt, L = ctx.count, ctx.sampleS, ctx.lengthM
  -- the field starts moving: the start the app found (ReplayFile.findStart, which ignores the
  -- teleports to the grid), else the first car that moves
  local kMove = ctx.startSample
  for k = 0, n - 1 do
    if kMove then break end
    for _, i in ipairs(ids) do
      if ctx.cars[i].moving[k] then kMove = k break end
    end
  end
  if not kMove then return nil end
  local cap, why = nil, 'lap 1'
  for k = kMove, n - 1 do
    for _, i in ipairs(ids) do
      local p = ctx.cars[i].prog[k]
      if p == p and p >= 1 then cap = k break end
    end
    if cap then break end
  end
  if not cap then cap, why = min(n - 1, kMove + floor(M.START_MAX_S / dt)), 'max' end
  local need = min(M.START_GROUP, #ids)
  for k = kMove + floor(5 / dt), cap do
    local order = {}
    for _, i in ipairs(ids) do
      if ctx.cars[i].prog[k] == ctx.cars[i].prog[k] then order[#order + 1] = i end
    end
    table.sort(order, function(p, q) return ctx.cars[p].prog[k] > ctx.cars[q].prog[k] end)
    local group, best = 1, 1
    for j = 2, #order do
      local x, y = order[j - 1], order[j]
      local gapM = (ctx.cars[x].prog[k] - ctx.cars[y].prog[k]) * L
      local c = ctx.cars[y]
      local lo, hi = max(0, k - 2), min(n - 1, k + 2)
      local speed = (c.driven[hi] - c.driven[lo]) / (max(1, hi - lo) * dt)
      if gapM / max(speed, 10) <= M.BATTLE_S then
        group = group + 1
        best = max(best, group)
      else
        group = 1
      end
    end
    if best < need then return k, 'broken up', kMove end
  end
  return cap, why, kMove
end

-- Groups of cars linked by pairs { a, b }: a list of sets (car -> true), each with a key.
local function components(pairsList)
  local parent = {}
  local function root(x)
    if parent[x] == nil then parent[x] = x end
    while parent[x] ~= x do x = parent[x] end
    return x
  end
  for _, pr in ipairs(pairsList) do
    local ra, rb = root(pr[1]), root(pr[2])
    if ra ~= rb then parent[ra] = rb end
  end
  local comps = {}
  for x in pairs(parent) do
    local r = root(x)
    comps[r] = comps[r] or {}
    table.insert(comps[r], x)
  end
  local out = {}
  for _, list in pairs(comps) do
    table.sort(list)
    out[#out + 1] = { cars = list, key = table.concat(list, ',') }
  end
  return out
end

-- Stretches { k0, k1, cars } where the same 3 or more cars are linked by running duels (a
-- train); a car joining or leaving starts a new stretch (battles.py _group_runs).
local function groupRuns(duels, dt)
  local starts, ends, marks = {}, {}, {}
  for x, d in ipairs(duels) do
    starts[d.k0] = starts[d.k0] or {}; table.insert(starts[d.k0], x)
    ends[d.k1 + 1] = ends[d.k1 + 1] or {}; table.insert(ends[d.k1 + 1], x)
    marks[d.k0], marks[d.k1 + 1] = true, true
  end
  local order = {}
  for k in pairs(marks) do order[#order + 1] = k end
  table.sort(order)
  local active, running, out = {}, {}, {}
  local need = M.MIN_CLOSE_S / dt
  for _, k in ipairs(order) do
    for _, x in ipairs(ends[k] or {}) do active[x] = nil end
    for _, x in ipairs(starts[k] or {}) do active[x] = true end
    local pl = {}
    for x in pairs(active) do pl[#pl + 1] = duels[x].pairs[1] end
    local trains = {}
    for _, c in ipairs(components(pl)) do
      if #c.cars >= 3 then trains[c.key] = c.cars end
    end
    for key, r in pairs(running) do
      if not trains[key] then
        running[key] = nil
        if k - 1 - r.k0 >= need then out[#out + 1] = { k0 = r.k0, k1 = k - 1, cars = r.cars } end
      end
    end
    for key, cars in pairs(trains) do
      if not running[key] then running[key] = { k0 = k, cars = cars } end
    end
  end
  table.sort(out, function(p, q) return p.k0 < q.k0 end)
  return out
end

-- Battles of two cars (duels), groups of three or more (trains) and the start.
function M.findBattles(ctx, overtakes)
  local ids = carList(ctx)
  local n, dt = ctx.count, ctx.sampleS
  for _, i in ipairs(ids) do prepare(ctx.cars[i], n, dt) end
  local pg = {}
  for ai = 1, #ids do
    for bi = ai + 1, #ids do
      local s = M.pairGaps(ctx, ids[ai], ids[bi])
      if s then pg[ids[ai] .. ':' .. ids[bi]] = s end
    end
    yield(ctx, 0.2 + 0.7 * (1 - ((#ids - ai) / #ids) ^ 2))
  end
  local kStart, startWhy, kMove = startEnd(ctx, ids)
  local out = {}
  local allPairs = {}
  for key in pairs(pg) do
    local a, c = key:match('^(%d+):(%d+)$')
    allPairs[#allPairs + 1] = { tonumber(a), tonumber(c) }
  end
  if kStart and kMove then
    local b = { kind = 'start', cars = ids, k0 = kMove, k1 = kStart, why = startWhy, flags = {} }
    b.time, b.endTime = b.k0 * dt, b.k1 * dt
    summarise(b, allPairs, pg, b.k0, b.k1, dt, overtakes)
    b.flags[#b.flags + 1] = 'ends: ' .. startWhy
    out[#out + 1] = b
  end
  local from = kStart and kStart + 1 or 0
  local function frontFirst(cars, k)
    table.sort(cars, function(p, q)
      local a, b = ctx.cars[p].prog[k], ctx.cars[q].prog[k]
      return (a == a and a or -1e9) > (b == b and b or -1e9)
    end)
    return cars
  end
  local duels = {}
  for key, s in pairs(pg) do
    local a, c = key:match('^(%d+):(%d+)$')
    a, c = tonumber(a), tonumber(c)
    for _, r in ipairs(pairBattles(s.gaps, from, n, dt)) do
      local b = { kind = 'duel', cars = frontFirst({ a, c }, r[1]), pairs = { { a, c } }, k0 = r[1], k1 = r[2], flags = {} }
      b.time, b.endTime = r[1] * dt, r[2] * dt
      summarise(b, b.pairs, pg, r[1], r[2], dt, overtakes)
      duels[#duels + 1] = b
    end
  end
  table.sort(duels, function(p, q) return p.k0 < q.k0 end)
  yield(ctx)
  -- trains: stretches where the same 3 or more cars are linked by running duels
  for _, run in ipairs(groupRuns(duels, dt)) do
    local inRun = {}
    for _, c in ipairs(run.cars) do inRun[c] = true end
    local pl, members = {}, {}
    for _, d in ipairs(duels) do
      if inRun[d.cars[1]] and inRun[d.cars[2]] and d.k1 >= run.k0 and d.k0 <= run.k1 then
        pl[#pl + 1] = d.pairs[1]
        -- a duel belongs to the train when at least half of it lies in it
        local overlap = min(d.k1, run.k1) - max(d.k0, run.k0)
        if overlap >= 0.5 * (d.k1 - d.k0) then members[#members + 1] = d end
      end
    end
    local g = { kind = 'train', cars = frontFirst(run.cars, run.k0), pairs = pl, k0 = run.k0, k1 = run.k1, flags = {}, duels = members }
    g.time, g.endTime = run.k0 * dt, run.k1 * dt
    summarise(g, pl, pg, run.k0, run.k1, dt, overtakes)
    for _, d in ipairs(members) do d.train = d.train or g end
    out[#out + 1] = g
  end
  for _, d in ipairs(duels) do out[#out + 1] = d end
  for _, b in ipairs(out) do
    if b.lapping then b.flags[#b.flags + 1] = 'lapping' end
    if #b.passes > 0 then b.flags[#b.flags + 1] = #b.passes .. (#b.passes == 1 and ' pass' or ' passes') end
    if b.train then b.flags[#b.flags + 1] = 'part of a train' end
  end
  table.sort(out, function(p, q) return p.k0 < q.k0 end)
  return out, pg, kStart
end

-- Score of every overtake (see score_overtakes in overtakes.py): side by side and close behind
-- before the pass, both braking hard, a counter attack, a pass for the lead or the top 3;
-- minus lapping, off track and contact. `start` marks passes during the start.
function M.scoreOvertakes(ctx, overtakes, pg, kStart)
  local n, dt = ctx.count, ctx.sampleS
  for _, o in ipairs(overtakes) do
    local a, b, k = o.over, o.passed, o.sample
    local key = a < b and (a .. ':' .. b) or (b .. ':' .. a)
    local s = pg and pg[key]
    local score = 0
    if s then
      local side, close = 0, 0
      for j = max(0, k - floor(5 / dt)), min(n - 1, k + floor(5 / dt)) do if s.side[j] then side = side + 1 end end
      for j = max(0, k - floor(10 / dt)), k - 1 do
        local g = s.gaps[j]
        if g ~= nil and abs(g) <= 1.0 then close = close + 1 end
      end
      score = score + 4 * side * dt + 1.5 * close * dt
    end
    local ba, bb = ctx.cars[a].brake, ctx.cars[b].brake
    if ba and bb then
      local ha, hb = false, false
      for j = max(0, k - floor(1 / dt)), min(n - 1, k + floor(1 / dt)) do
        if ba[j] >= 100 then ha = true end
        if bb[j] >= 100 then hb = true end
      end
      if ha and hb then score = score + 10 end
    end
    for _, p in ipairs(overtakes) do
      if p ~= o and ((p.over == a and p.passed == b) or (p.over == b and p.passed == a)) and abs(p.time - o.time) <= 10 then
        score = score + 15
        o.counter = true
        break
      end
    end
    -- position of the overtaker 2 s after the pass
    local j = min(n - 1, k + floor(2 / dt))
    local mine, rank = ctx.cars[a].prog[j], 1
    if mine == mine then
      for _, c in pairs(ctx.cars) do
        local p = c.prog and c.prog[j]
        if p and p == p and p > mine then rank = rank + 1 end
      end
      o.position = rank
      score = score + (rank == 1 and 15 or rank <= 3 and 8 or 0)
    end
    score = score - 15 * (o.lapping and 1 or 0) - 10 * (o.overOff and 1 or 0) - 10 * (o.passedOff and 1 or 0)
      - 5 * (o.contact and 1 or 0)
    o.score = max(0, score)
    o.start = kStart ~= nil and k < kStart
    if o.start then table.insert(o.flags, 1, 'start') end
    if o.counter then o.flags[#o.flags + 1] = 'counter attack' end
  end
end

-------------------------------------------------------------------------------- stunts
-- Runs { first, last } of samples where flag(k) is true for at least `need` samples; breaks of
-- at most `gap` samples are bridged.
local function runs(n, flag, need, gap)
  local out = {}
  local start, last = nil, nil
  for k = 0, n - 1 do
    if flag(k) then
      if start == nil then
        start = k
      elseif k - last > gap + 1 then
        if last - start + 1 >= need then out[#out + 1] = { start, last } end
        start = k
      end
      last = k
    end
  end
  if start ~= nil and last - start + 1 >= need then out[#out + 1] = { start, last } end
  return out
end

-- The sample where each car finished the race: the leader when a car first reaches the highest
-- lap, every other car at its first lap change after that.
function M.finishSamples(ctx)
  local ids = carList(ctx)
  local n = ctx.count
  local top = nil
  for _, i in ipairs(ids) do
    local p = ctx.cars[i].prog[n - 1]
    if p == p then top = max(top or 0, floor(p)) end
  end
  if not top or top < 1 then return {} end
  local lead = nil
  for _, i in ipairs(ids) do
    local prog = ctx.cars[i].prog
    for k = 0, n - 1 do
      if prog[k] == prog[k] and prog[k] >= top then
        if not lead or k < lead then lead = k end
        break
      end
    end
  end
  local out = {}
  if not lead then return out end
  for _, i in ipairs(ids) do
    local prog = ctx.cars[i].prog
    for k = max(1, lead), n - 1 do
      if prog[k] == prog[k] and prog[k - 1] == prog[k - 1] and floor(prog[k]) > floor(prog[k - 1]) then
        out[i] = k
        break
      end
    end
  end
  return out
end

-- Jumps (all four wheels in the air), two wheels (both wheels of one side in the air, leaning
-- over), on its side and on its roof. Jumps and two wheels need the wheel load, side and roof
-- the tilt; cars without them are skipped for those kinds.
function M.findStunts(ctx)
  local ids = carList(ctx)
  local n, dt = ctx.count, ctx.sampleS
  local out = {}
  local function need(s) return max(1, floor(s / dt + 0.5)) end
  for _, i in ipairs(ids) do
    local c = ctx.cars[i]
    local tilt, speed, air = c.tilt, c.speed, c.air
    if tilt and speed then
      local function maxTilt(a, b)
        local m = 0
        for k = a, b do m = max(m, tilt[k]) end
        return m
      end
      if air then
        -- jumps
        for _, r in ipairs(runs(n, function(k) return air[k] == M.ALL_WHEELS end, need(M.JUMP_MIN_S), 0)) do
          local a, b = r[1], r[2]
          if speed[a] >= M.JUMP_MIN_KMH and maxTilt(a, b) <= 45 and not broken(c, (a - 1) * dt, (b + 1) * dt) then
            local ya, yb = c.y[max(0, a - 1)], c.y[min(n - 1, b + 1)]
            local span = max(1, b - a + 2)
            local top, topK = 0, a
            for k = a, b do
              local h = c.y[k] - (ya + (yb - ya) * (k - a + 1) / span)
              if h > top then top, topK = h, k end
            end
            local dist = sqrt((c.x[b] - c.x[a]) ^ 2 + (c.z[b] - c.z[a]) ^ 2)
            local airS = (b - a + 1) * dt
            local land = min(n - 1, b + 1)
            local vy = (c.y[land] - c.y[max(0, land - 2)]) / (2 * dt)
            local s = { kind = 'jump', car = i, k0 = a, k1 = b, bestSample = topK, time = a * dt, endTime = (b + 1) * dt,
              airS = airS, distance = dist, height = top, speedKmh = speed[a], flags = {} }
            if vy < -6 then s.flags[#s.flags + 1] = 'hard landing' end
            s.score = 20 * airS + 0.5 * dist + 5 * top
            out[#out + 1] = s
          end
        end
        -- two wheels
        for _, pair in ipairs({ { M.LEFT_WHEELS, 'left' }, { M.RIGHT_WHEELS, 'right' } }) do
          local mask, sideName = pair[1], pair[2]
          for _, r in ipairs(runs(n, function(k) return air[k] == mask end, need(M.TWO_WHEELS_MIN_S), 1)) do
            local a, b = r[1], r[2]
            local most = maxTilt(a, b)
            if speed[a] >= M.TWO_WHEELS_MIN_KMH and most >= M.TWO_WHEELS_MIN_DEG and most <= M.SIDE_DEG
                and not broken(c, a * dt, (b + 1) * dt) then
              local topSpeed, topK = 0, a
              for k = a, b do
                topSpeed = max(topSpeed, speed[k])
                if tilt[k] > tilt[topK] then topK = k end
              end
              local dur = (b - a + 1) * dt
              out[#out + 1] = { kind = 'two wheels', car = i, k0 = a, k1 = b, bestSample = topK, time = a * dt,
                endTime = (b + 1) * dt, duration = dur, side = sideName, tiltDeg = most, speedKmh = topSpeed,
                flags = { sideName .. ' wheels up' }, score = 20 * dur + topSpeed / 10 }
            end
          end
        end
      end
      -- on its side or roof
      for _, r in ipairs(runs(n, function(k) return tilt[k] >= M.SIDE_DEG end, need(M.SIDE_MIN_S), 2)) do
        local a, b = r[1], r[2]
        if not broken(c, a * dt, b * dt) then
          local most, topK = 0, a
          for k = a, b do if tilt[k] > most then most, topK = tilt[k], k end end
          local kind = most >= M.ROOF_DEG and 'roof' or 'side'
          local dur = (b - a + 1) * dt
          local back = false
          for k = b + 1, min(n - 1, b + floor(10 / dt)) do
            if tilt[k] < 30 and speed[k] > 10 then back = true break end
          end
          out[#out + 1] = { kind = kind, car = i, k0 = a, k1 = b, bestSample = topK, time = a * dt, endTime = (b + 1) * dt,
            duration = dur, tiltDeg = most, flags = { back and 'back on its wheels' or 'stayed down' },
            score = (kind == 'roof' and 60 or 40) + min(30, 2 * dur) + (back and 10 or 0) }
        end
      end
    end
    yield(ctx, 0.9)
  end
  local finish = M.finishSamples(ctx)
  for _, s in ipairs(out) do
    if finish[s.car] and s.k0 > finish[s.car] then
      s.flags[#s.flags + 1] = 'after the finish'
      s.score = s.score * M.AFTER_FINISH
    end
  end
  table.sort(out, function(p, q) return p.k0 < q.k0 end)
  return out
end

-- Everything at once: overtakes (scored), battles and stunts.
function M.findAll(ctx)
  local overtakes = M.findOvertakes(ctx)
  local battles, pg, kStart = M.findBattles(ctx, overtakes)
  M.scoreOvertakes(ctx, overtakes, pg, kStart)
  local stunts = M.findStunts(ctx)
  return { overtakes = overtakes, battles = battles, stunts = stunts, startSample = kStart }
end

return M
