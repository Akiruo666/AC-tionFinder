-- Sector times: when a car crosses each sector line, and the F1 colours of a sector time.
-- Pure LuaJIT, so it can be tested outside the game: luajit tests/test_sectors.lua
--
-- A lap is split by `splits`: the sector starts as fractions of a lap (first one usually 0),
-- sorted. Sector k of lap n runs from progress n + splits[k] to the next start (or n + 1).

local M = {}

-- Moments (seconds) at which a car's race progress first reaches each sector start:
-- out[n][k] = time of reaching n + splits[k], interpolated between the two samples around it.
-- Unknown samples (NaN) are skipped; going back (reversing) does not count again.
function M.splitCrossings(prog, count, sampleS, splits)
  local out = {}
  local prevP, prevK = nil, nil
  local sMin, sMax = splits[1], splits[#splits]          -- (splits may run past 1, e.g. 0.998, 1.30)
  for k = 0, count - 1 do
    local p = prog[k]
    if p == p then
      if prevP ~= nil and p > prevP then
        for n = math.floor(prevP - sMax), math.floor(p - sMin) do
          for s = 1, #splits do
            local target = n + splits[s]
            if target > prevP and target <= p then
              local lap = out[n]
              if not lap then lap = {}; out[n] = lap end
              if lap[s] == nil then
                lap[s] = (prevK + (k - prevK) * (target - prevP) / (p - prevP)) * sampleS
              end
            end
          end
        end
      end
      prevP, prevK = p, k
    end
  end
  return out
end

-- Sector k of lap n from crossings (see splitCrossings): start, end (seconds), or nil.
function M.sectorSpan(crossings, n, k, sectors)
  local lap = crossings[n]
  local start = lap and lap[k]
  local finish
  if k < sectors then finish = lap and lap[k + 1] else finish = crossings[n + 1] and crossings[n + 1][1] end
  if start and finish and finish > start then return start, finish end
  return nil
end

-- Colours, decided at the moment a sector is done, as in F1:
--   purple: as fast as or faster than anybody so far in that sector;
--   green:  as fast as or faster than the driver himself so far, but not purple;
--   yellow: slower than his own best.
function M.newColourState()
  return { overall = {}, personal = {} }
end

-- Times within half a thousandth count as equal (they are interpolated between samples).
local EQUAL_S = 0.0005

function M.colourFor(state, car, k, seconds)
  local pb = state.personal[car]
  if not pb then pb = {}; state.personal[car] = pb end
  local colour
  if state.overall[k] == nil or seconds <= state.overall[k] + EQUAL_S then
    colour = 'purple'
    if state.overall[k] == nil or seconds < state.overall[k] then state.overall[k] = seconds end
  elseif pb[k] == nil or seconds <= pb[k] + EQUAL_S then
    colour = 'green'
  else
    colour = 'yellow'
  end
  if pb[k] == nil or seconds < pb[k] then pb[k] = seconds end
  return colour
end

-- The same for a whole list of sectors { car, k, s (seconds), at (when done) }: sorted by
-- `at`, each gets `colour`.
function M.assignColours(events)
  table.sort(events, function(a, b) return a.at < b.at end)
  local state = M.newColourState()
  for _, e in ipairs(events) do e.colour = M.colourFor(state, e.car, e.k, e.s) end
  return events
end

return M
