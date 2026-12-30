-- AC-tionFinder: The main window: classification, jump test, replay file, CSP check.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

function statusLine()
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
function fmtLapTime(ms)
  if not ms then return '-' end
  local s = ms / 1000
  local m = math.floor(s / 60)
  return string.format('%d:%06.3f', m, s - m * 60)
end

function fmtLapDelta(ms)
  if not ms then return '-' end
  return string.format('+%.3f', ms / 1000)
end

TIME_COLUMNS = {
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
  { title = 'Fuel', x = 790, fuel = true },
  { title = 'Laps left', x = 855, fuel = true, fuelLaps = true },
  { title = '', x = 930 },
}

function timeRowCells(row)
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
    fmtFuel(row.fuel),
    fmtFuelLaps(row.fuelLaps),
    row.pit and 'PIT' or '',
  }
end

COLUMNS = {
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
  { title = 'Fuel', x = 765, fuel = true },
  { title = 'Laps left', x = 830, fuel = true, fuelLaps = true },
  { title = '', x = 905 },
}

function rowCells(row)
  local ahead, dist, leader
  if row.disconnected then
    ahead, dist, leader = 'Disconnected', '', ''
  elseif row.pos == 1 then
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
    fmtFuel(row.fuel),
    fmtFuelLaps(row.fuelLaps),
    row.pit and 'PIT' or '',
  }
end

function drawClassification()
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
      ui.textColored(lapData.percent > 0 and string.format('Laps: reading the replay (new format, via CSP) ... %.0f %%',
        lapData.percent) or 'Laps: reading the replay file ...', DIM)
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
  ui.textColored('Order:', DIM)
  for _, c in ipairs(ORDER_CHOICES) do
    ui.sameLine()
    if ui.radioButton(c[2] .. '##order', settings.order == c[1]) then setSetting('order', c[1]) end
    if ui.itemHovered() then orderTooltip() end
  end
  local autoText = orderAutoText()
  if autoText then
    ui.sameLine()
    ui.textColored(autoText, DIM)
  end
  local byTimes = bestLapOrder()
  if not byTimes then
    ui.sameLine(0, 30)
    if ui.radioButton('Metres', not settings.feet) then setSetting('feet', false) end
    ui.sameLine()
    if ui.radioButton('Feet', settings.feet) then setSetting('feet', true) end
  end
  ui.sameLine(0, 30)
  ui.textColored('Tower:', DIM)
  ui.sameLine()
  if ui.radioButton('Names', not settings.towerInitials and not settings.towerFirstName) then
    setSetting('towerInitials', false); setSetting('towerFirstName', false)
  end
  ui.sameLine()
  if ui.radioButton('First names', settings.towerFirstName and not settings.towerInitials) then
    setSetting('towerInitials', false); setSetting('towerFirstName', true)
  end
  ui.sameLine()
  if ui.radioButton('Initials', settings.towerInitials) then
    setSetting('towerInitials', true); setSetting('towerFirstName', false)
  end
  ui.sameLine(0, 30)
  ui.textColored('Tyres:', DIM)
  ui.sameLine()
  if ui.radioButton('Icon##clsTyres', settings.clsTyres == 'icon') then setSetting('clsTyres', 'icon') end
  ui.sameLine()
  if ui.radioButton('Letter##clsTyres', settings.clsTyres == 'letter') then setSetting('clsTyres', 'letter') end
  ui.sameLine()
  if ui.radioButton('Off##clsTyres', settings.clsTyres == 'off') then setSetting('clsTyres', 'off') end
  ui.sameLine(0, 30)
  ui.textColored('Car:', DIM)
  for _, c in ipairs(CAR_CHOICES) do
    ui.sameLine()
    if ui.radioButton(c[2] .. '##clsCar', settings.clsCar == c[1]) then setSetting('clsCar', c[1]) end
    if c[1] == 'short' and ui.itemHovered() then
      ui.setTooltip('The car name without the brand, at most 14 characters (Trabant P 601 RS -> P 601 RS).')
    elseif c[1] == 'brand' and ui.itemHovered() then
      ui.setTooltip('Only the brand (Trabant, Ferrari, Alfa Romeo).')
    end
  end
  if ui.checkbox('Trend arrows', settings.clsTrend) then setSetting('clsTrend', not settings.clsTrend) end
  if ui.itemHovered() then
    ui.setTooltip('Arrow next to the gap to the car ahead, updated at every sector line:\n'
      .. 'down = the gap got smaller, up = bigger; green = good for this driver, red = bad.')
  end
  ui.sameLine(0, 30)
  if ui.checkbox('Pit stops and tyre laps', settings.clsPitInfo) then setSetting('clsPitInfo', not settings.clsPitInfo) end
  ui.sameLine(0, 30)
  if ui.checkbox('Gear', settings.clsGear) then setSetting('clsGear', not settings.clsGear) end
  if ui.itemHovered() then ui.setTooltip('The gear each car is in (R, N, 1, 2 ...), as the game gives it.') end
  ui.sameLine(0, 30)
  if ui.checkbox('Fuel', settings.clsFuel) then setSetting('clsFuel', not settings.clsFuel) end
  ui.sameLine(0, 30)
  if ui.checkbox('Current lap and sectors', settings.clsSectors) then setSetting('clsSectors', not settings.clsSectors) end
  if ui.itemHovered() then
    ui.setTooltip('The time in the current lap and its sector times (as many sectors as the track has).\n'
      .. 'Purple: fastest of all, green: own best, yellow: slower. Settings: right click on this box.')
  end
  ui.itemPopup(ui.MouseButton and ui.MouseButton.Right or 1, function() sectorSettings() end)
  if ui.itemHovered() then
    ui.setTooltip('Fuel in the tank and the laps it lasts (yellow from 5, orange from 3, red from 1 lap).\n'
      .. 'Other players online and cars in replays may have no real fuel value: then it shows -.')
  end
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
  -- car column right of the driver: the columns after it move to the right
  local carMode = settings.clsCar
  local carW = (carMode == 'full' and 180) or (carMode == 'short' and 110) or (carMode == 'brand' and 100) or 0
  -- (copies of the columns, those from x on moved w to the right)
  local function shifted(cols, fromX, w)
    local moved = {}
    for k, c in ipairs(cols) do
      local m = {}
      for key, v in pairs(c) do m[key] = v end
      if c.x >= fromX then m.x = c.x + w end
      moved[k] = m
    end
    return moved
  end
  if carW > 0 then columns = shifted(columns, 41, carW) end
  local carX = 250
  -- gear column left of the tyre
  local gearW = settings.clsGear and 45 or 0
  local gearX = nil
  if gearW > 0 then
    for _, c in ipairs(columns) do if c.tyre then gearX = c.x end end
    gearX = gearX or columns[#columns].x
    columns = shifted(columns, gearX, gearW)
  end
  local start = ui.getCursor()
  for _, c in ipairs(columns) do
    if not (c.tyre and settings.clsTyres == 'off') and not (c.pitInfo and not settings.clsPitInfo)
        and not (c.fuel and not settings.clsFuel) then
      ui.setCursor(vec2(start.x + c.x, start.y))
      ui.textColored(c.title, DIM)
    end
  end
  if carW > 0 then
    ui.setCursor(vec2(start.x + carX, start.y))
    ui.textColored('Car', DIM)
  end
  if gearW > 0 then
    ui.setCursor(vec2(start.x + gearX, start.y))
    ui.textColored('Gear', DIM)
  end
  -- current lap and sectors: right of the other columns, one per sector of the track
  local sectorX = columns[#columns].x + 45
  local sectorW = ui.measureText('99.999').x + 14
  if settings.clsSectors then
    ui.setCursor(vec2(start.x + sectorX, start.y))
    ui.textColored('Current', DIM)
    for k = 1, sectorInfo.n do
      ui.setCursor(vec2(start.x + sectorX + 60 + (k - 1) * sectorW, start.y))
      ui.textColored('S' .. k, DIM)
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
      local colour = level and DARK_TEXT or (row.disconnected and DIM or WHITE)
      for k, c in ipairs(columns) do
        if c.tyre then
          drawTyre(settings.clsTyres, row.tyre, p.x + c.x, p.y, ui.measureText('Tyre').x, h, nil)
        elseif c.fuelLaps then
          if settings.clsFuel then
            drawFuelLaps(row.fuelLaps, p.x + c.x + ui.measureText('Laps left').x, p.y, h, colour,
              function(t) return ui.measureText(t).x end, function(t, x, col) ui.drawText(t, vec2(x, p.y), col) end)
          end
        elseif not (c.pitInfo and not settings.clsPitInfo) and not (c.fuel and not settings.clsFuel) then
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
      if gearW > 0 then
        ui.setCursor(vec2(p.x + gearX + 8, p.y))
        ui.textColored(fmtGear(row.gear), colour)
      end
      if carW > 0 then
        ui.setCursor(vec2(p.x + carX, p.y))
        ui.textColored(fitText(carLabel(row, carMode) or '-', carW - 12, function(t) return ui.measureText(t).x end), colour)
      end
      if settings.clsSectors then
        ui.setCursor(vec2(p.x + sectorX, p.y))
        ui.textColored(fmtCurrentLap(row.curLapS), colour)
        for k = 1, sectorInfo.n do
          local right = p.x + sectorX + 60 + k * sectorW - 14
          drawSectorCell(row.sectorCells and row.sectorCells[k], right, p.y, h, colour,
            function(t) return ui.measureText(t).x end, function(t, x, col) ui.drawText(t, vec2(x, p.y), col) end)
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

function drawJumpTest()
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

function drawReplayFile()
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
  if v2Extra and v2Extra.ready then
    local nConn, nTp, nPit = 0, 0, 0
    for _ in pairs(v2Extra.conn) do nConn = nConn + 1 end
    for car, list in pairs(v2Extra.teleports) do
      nTp = nTp + #list
      local stops = v2PitInfo(car, math.huge)
      nPit = nPit + (stops or 0)
    end
    textWrappedColored(string.format('New format, via ac.ReplayFile(): %s; connected state for %d cars; %d teleports, '
      .. '%d of them returns to the pits the car drove out of again (pit stops).', v2Extra.summary or 'events: -',
      nConn, nTp, nPit), DIM)
    if v2Extra.firstTeleport then textWrappedColored('First teleport event: ' .. v2Extra.firstTeleport, DIM) end
  end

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
  if not info.v2 and type(frames) == 'number' and frames > 0 and math.abs(frames - info.frames) > 2 then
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
        fmtLapTime(bestFile), fmtLapTime(bestCalc), info.v2 and 'via CSP' or (c.hasPositions and 'yes' or 'none (left out)') }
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

function yesNo(v) return v and 'yes' or 'NO' end

function drawCspCheck()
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
  local function fmtSplits(list)
    local t = {}
    for i, v in ipairs(list) do t[i] = string.format('%.4f', v) end
    return #t > 0 and table.concat(t, ' ') or 'none'
  end
  ui.text('Sector lines of the track:')
  ui.textColored('  sim.lapSplits: ' .. fmtSplits(rawLapSplits()), DIM)
  ui.textColored('  used by the app: ' .. fmtSplits(lapSplits()) .. string.format(' (%d sectors)', #lapSplits()), DIM)
  ui.text('Kind of the API calls the windows need (function or cdata = available):')
  for _, item in ipairs({ { ui, 'ui', 'dwriteDrawText' }, { ui, 'ui', 'measureDWriteText' }, { ui, 'ui', 'pushDWriteFont' },
    { ac, 'ac', 'setWindowBackground' }, { ac, 'ac', 'setWindowSizeConstraints' }, { ac, 'ac', 'setWindowOpen' },
    { ac, 'ac', 'isWindowOpen' }, { ac, 'ac', 'getCarName' }, { ac, 'ac', 'getCarBrand' },
    { ac, 'ac', 'forceFadingIn' }, { ac, 'ac', 'windowFading' } }) do
    local kind = apiKind(item[1], item[3])
    ui.textColored(string.format('  %s.%s: %s', item[2], item[3], kind), hasFunction(item[1], item[3]) and WHITE or WARN)
  end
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
        'isActive', 'bestLapTimeMs', 'previousLapTimeMs', 'racePosition', 'fuel', 'maxFuel', 'fuelPerLap' }) do
        ui.textColored('  car.' .. n .. ': ' .. tostring(field(car, n)), DIM)
      end
    end
  end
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

end
