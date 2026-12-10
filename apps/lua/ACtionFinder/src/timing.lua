-- Time gaps the way race timing measures them (docs/SPEC.md 6.1): how long ago was the car
-- ahead at the spot where the car behind is now? Works on the progress of a car over the
-- race (laps + fraction of a lap), in two forms:
--  * a history kept live: (time, progress) of the last minutes, in a ring buffer;
--  * the progress arrays from the replay file: one value per sample, sample k at k * sampleS.
-- Pure LuaJIT, so it can be tested outside the game: luajit tests/test_timing.lua

local ffi = require('ffi')
local floor = math.floor

local M = {}

-------------------------------------------------------------------------------- live history

-- A ring buffer for `n` samples of (time in seconds, progress).
function M.newHistory(n)
  n = n or 2048
  return { t = ffi.new('double[?]', n), p = ffi.new('double[?]', n), n = n, head = 0, count = 0 }
end

-- Adds a sample; ignored when the time did not advance (game paused).
function M.push(h, t, p)
  if p ~= p then return end
  if h.count > 0 and t <= h.t[(h.head - 1) % h.n] then return end
  h.t[h.head], h.p[h.head] = t, p
  h.head = (h.head + 1) % h.n
  if h.count < h.n then h.count = h.count + 1 end
end

local function at(h, j)
  local i = (h.head - h.count + j) % h.n
  return h.t[i], h.p[i]
end

-- Time of the newest sample, or nil.
function M.latest(h)
  if h.count == 0 then return nil end
  return (at(h, h.count - 1))
end

-- The moment the car of this history first reached `target` progress (interpolated between
-- two samples), or nil when that lies before the oldest sample or after the newest.
function M.timeAt(h, target)
  if h.count < 2 then return nil end
  local _, pFirst = at(h, 0)
  local _, pLast = at(h, h.count - 1)
  if pFirst > target or pLast < target then return nil end
  local lo, hi = 0, h.count - 1               -- p(lo) <= target < p(hi), or p(hi) == target
  while hi - lo > 1 do
    local mid = floor((lo + hi) / 2)
    local _, pm = at(h, mid)
    if pm <= target then lo = mid else hi = mid end
  end
  local ta, pa = at(h, lo)
  local tb, pb = at(h, hi)
  if pb <= pa then return tb end
  return ta + (tb - ta) * (target - pa) / (pb - pa)
end

-------------------------------------------------------------------------------- replay file

-- Same for a progress array of the replay file (`count` samples, `sampleS` seconds apart),
-- looking only at samples up to `kNow` (the current replay moment, may be fractional).
-- NaN (car not on track yet) counts as "not there yet". Returns the time in seconds.
function M.timeAtArray(prog, count, sampleS, kNow, target)
  local kmax = math.min(count - 1, math.ceil(kNow))
  if kmax < 1 then return nil end
  local first, last = prog[0], prog[kmax]
  if last ~= last or last < target then return nil end
  if first == first and first > target then return nil end
  local lo, hi = 0, kmax
  while hi - lo > 1 do
    local mid = floor((lo + hi) / 2)
    local pm = prog[mid]
    if pm ~= pm or pm <= target then lo = mid else hi = mid end
  end
  local pa, pb = prog[lo], prog[hi]
  if pa ~= pa or pb <= pa then return hi * sampleS end
  return (lo + (target - pa) / (pb - pa)) * sampleS
end

return M
