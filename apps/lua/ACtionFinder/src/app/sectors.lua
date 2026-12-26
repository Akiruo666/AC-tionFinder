-- AC-tionFinder: Current lap and sector times per car, with the F1 colours (SPEC 11.25).
-- Part of the app split over several files; all parts share one environment, set up in
-- ACtionFinder.lua: names defined at the top of one part are visible in the others. Load
-- order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-- The sector lines of the track (sim.lapSplits, thirds when unknown) are taken when the
-- times are measured, so the number of sectors follows the track (2, 3, 4 ...).
sectorInfo = { splits = { 0, 1 / 3, 2 / 3 }, n = 3 }

-- Live: sectors measured from the history of every car's progress (src/timing.lua), as the
-- car crosses each sector line; colours decided at that moment.
liveSectors = {}           -- car -> { [lap] = { [k] = { s = seconds, colour = ... } } }
lastSectorProg = {}        -- car -> progress at the previous update
liveSectorState = SectorCalc and SectorCalc.newColourState() or nil

-- Replays: all sectors of the whole replay from the replay file, once after the laps are
-- known; a sector shows only from the moment it is done.
replayCrossings = nil      -- car -> SectorCalc.splitCrossings(...)
replaySectors = nil        -- car -> { [lap] = { [k] = { s, colour, at } } }

function resetSectorTimes()
  liveSectors, lastSectorProg = {}, {}
  liveSectorState = SectorCalc and SectorCalc.newColourState() or nil
end

function forgetSectorCar(index)
  liveSectors[index], lastSectorProg[index] = nil, nil
end

-- A sector faster than 120 m/s (430 km/h) on average is not real (a teleport to the pits or
-- a reset jumps over a sector line): it would stay purple for ever, so it is left out.
local MAX_SECTOR_MS = 120
local function plausible(splits, k, seconds)
  local L = field(sim, 'trackLengthM') or 0
  if L <= 0 or seconds <= 0 then return seconds > 0 end
  local fraction = (splits[k + 1] or 1) - splits[k]
  return fraction * L / seconds <= MAX_SECTOR_MS
end

-- The sector lines exactly as the track has them; the first one is the finish line, where a
-- lap starts (not the zero of the AI line: on some tracks the line is a little after it, and
-- adding a line at 0 made a fake first sector of a few metres, 0.065 s in the user's test).
-- Lines before the first one in the lap (e.g. finish at 0.998, then 0.30, 0.65) get +1, so they
-- run upwards from the finish line: 0.998, 1.30, 1.65.
local function currentSplits()
  local raw = lapSplits()
  local splits = {}
  for k, v in ipairs(raw) do
    splits[k] = (k > 1 and v < raw[1]) and v + 1 or v
  end
  table.sort(splits)
  return splits
end

-- Called at the end of the lap job (src/app/replay.lua).
function computeReplaySectors()
  if not SectorCalc or not lapData.sampleS then return end
  local splits = currentSplits()
  sectorInfo = { splits = splits, n = #splits }
  replayCrossings, replaySectors = {}, {}
  local events = {}
  for index, prog in pairs(lapData.progress) do
    local cr = SectorCalc.splitCrossings(prog, lapData.count, lapData.sampleS, splits)
    replayCrossings[index] = cr
    local byLap = {}
    replaySectors[index] = byLap
    for n in pairs(cr) do
      for k = 1, #splits do
        local a, b = SectorCalc.sectorSpan(cr, n, k, #splits)
        if a and plausible(splits, k, b - a) and not brokenBetween(index, a, b) then
          local e = { car = index, lap = n, k = k, s = b - a, at = b }
          events[#events + 1] = e
          byLap[n] = byLap[n] or {}
          byLap[n][k] = e
        end
      end
    end
  end
  SectorCalc.assignColours(events)
end

-- Live: the sectors a car completed since the previous update.
local function updateLive(rows)
  local splits = currentSplits()
  if #splits ~= sectorInfo.n then
    sectorInfo = { splits = splits, n = #splits }
    resetSectorTimes()
  end
  local n = #splits
  for _, row in ipairs(rows) do
    local p, last = row.progress, lastSectorProg[row.index]
    lastSectorProg[row.index] = p
    local h = history[row.index]
    if last and h and p > last and p - last < 0.5 then
      for lap = math.floor(last), math.floor(p) do
        for s = 1, n do
          local target = lap + splits[s]
          if target > last and target <= p then
            -- the sector that ends here started at the previous sector line
            local pLap, pk = lap, s - 1
            if pk < 1 then pLap, pk = lap - 1, n end
            local tEnd = Timing.timeAt(h, target)
            local tStart = Timing.timeAt(h, pLap + splits[pk])
            local tp = lastTeleportClock and lastTeleportClock[row.index]
            local broken = tp ~= nil and tStart ~= nil and tEnd ~= nil and tp > tStart and tp <= tEnd + 0.5
            if tEnd and tStart and tEnd > tStart and not broken and plausible(splits, pk, tEnd - tStart) then
              local secs = tEnd - tStart
              local byLap = liveSectors[row.index]
              if not byLap then byLap = {}; liveSectors[row.index] = byLap end
              byLap[pLap] = byLap[pLap] or {}
              byLap[pLap][pk] = { s = secs, colour = SectorCalc.colourFor(liveSectorState, row.index, pk, secs) }
            end
          end
        end
      end
    end
  end
end

-- Per row: curLapS (time in the current lap) and sectorCells[k] = { s, colour } of the
-- current lap; for `settings.sectorHoldS` seconds after the line the previous lap stays.
function updateSectorRows(rows, useFile)
  if not SectorCalc or not Timing then return end
  local nowS
  if useFile then
    if not replaySectors or not timingFrame or not frameMs() then return end
    nowS = timingFrame * frameMs() / 1000
  else
    updateLive(rows)
    nowS = simClock
  end
  local splits = sectorInfo.splits
  for _, row in ipairs(rows) do
    local p = row.tprog or row.progress
    if p and p == p then
      local lap = math.floor(p - splits[1])        -- laps run from finish line to finish line
      local lineT
      if useFile then
        local cr = replayCrossings[row.index]
        lineT = cr and cr[lap] and cr[lap][1]
      elseif history[row.index] then
        lineT = Timing.timeAt(history[row.index], lap + splits[1])
      end
      if lineT and lineT <= nowS then row.curLapS = nowS - lineT end
      local function sectorsOf(l)
        local src = useFile and (replaySectors[row.index] or {})[l] or (liveSectors[row.index] or {})[l]
        local cells = {}
        if src then
          for k = 1, sectorInfo.n do
            local e = src[k]
            if e and (not useFile or e.at <= nowS) then cells[k] = e end
          end
        end
        return cells
      end
      if row.curLapS and row.curLapS < settings.sectorHoldS then
        local previous = sectorsOf(lap - 1)
        if previous[sectorInfo.n] then
          row.sectorCells, row.sectorsOfPrevious = previous, true
        else
          row.sectorCells = sectorsOf(lap)
        end
      else
        row.sectorCells = sectorsOf(lap)
      end
    end
  end
end

end
