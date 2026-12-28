-- AC-tionFinder: The tower window.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

TOWER_STRIPE = rgbm(1, 1, 1, 0.04)
TOWER_HEADER_BG = rgbm(0, 0, 0, 0.45)
REPLAY_TAG = hex('#64b5f6')         -- light blue
LIVE_TAG = hex('#ff5252')           -- red
LEADER_BG = hex('#1e88e5')          -- the leader stands out in bright blue

function fmtLapsUpper(n)
  return n == 1 and '+1 LAP' or string.format('+%d LAPS', n)
end

-- 1:02:03 or 12:34
function fmtClock(seconds)
  seconds = math.max(0, math.floor(seconds))
  local h, m, sec = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
  if h > 0 then return string.format('%d:%02d:%02d', h, m, sec) end
  return string.format('%d:%02d', m, sec)
end

-- The interval: the time to the car ahead first; when the time cannot be estimated,
-- the distance; PIT or '-' only when neither is known.
function towerGap(row)
  if row.disconnected then return 'OUT' end    -- not connected (v2 replays, online)
  if row.bestMode then                         -- ordered by best lap: the leader's time, else the difference
    if row.pos == 1 then return row.bestMs and fmtLapTime(row.bestMs) or '-' end
    return row.bestAheadMs and fmtLapDelta(row.bestAheadMs) or '-'
  end
  if row.pos == 1 then return '' end           -- the blue row shows the leader
  if row.aheadLaps then return fmtLapsUpper(row.aheadLaps) end
  if row.aheadS then return fmtGap(row.aheadS) end
  if row.aheadM and not row.pit then return fmtDist(row.aheadM) end
  return row.pit and 'PIT' or '-'
end

-- Extra columns, chosen with a right click on the tower (right of the interval).
TOWER_EXTRAS = {
  { key = 'towerGear', title = 'Gear', label = 'Gear', sample = 'N', text = function(row)
    return fmtGear(row.gear)
  end },
  { key = 'towerLeaderGap', title = 'To leader', label = 'Gap to the leader', sample = '+1:02.3', text = function(row)
    if row.pos == 1 then return '' end
    if row.bestMode then return row.bestLeaderMs and fmtLapDelta(row.bestLeaderMs) or '' end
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
  { key = 'towerFuel', title = 'Fuel', label = 'Fuel', sample = '99.9 L', text = function(row)
    return fmtFuel(row.fuel)
  end },
  { key = 'towerFuelLaps', title = 'Laps left', label = 'Laps of fuel left', sample = '99.9', text = function(row)
    return fmtFuelLaps(row.fuelLaps)
  end, fuelLaps = true },
  { key = 'towerCurrentLap', title = 'Current', label = 'Current lap', sample = '9:59.9', text = function(row)
    return fmtCurrentLap(row.curLapS)
  end },
  -- one column per sector of the track (S1, S2 ...), see the expansion in drawTower
  { key = 'towerSectors', title = 'S', label = 'Sector times', sample = '99.999', text = function() return '' end,
    sectors = true },
  { key = 'towerNumber', title = 'No.', label = 'Car number', sample = '#999', text = function(row, meta)
    return (type(meta.number) == 'number' and meta.number > 0) and ('#' .. meta.number) or ''
  end },
}

-- Header: lap of the leader (of the total when known) and the race time.
function towerHeader(rows)
  local s = safeCall(ac.getSession, session.index or field(sim, 'currentSessionIndex') or 0)
  local live = not replayActive()
  local timed = live and s ~= nil and field(s, 'isTimedRace') == true
  local left, right
  local kind = live and session.kind or replaySessionKind()
  if live and not isRaceSession() then
    left = sessionName():upper()
  elseif not live and kind ~= nil and kind ~= 3 then
    left = sessionLabel(kind):upper()            -- a replay of practice or qualifying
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

function towerMenu()
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  ui.textColored('Names', DIM)
  nameMenu('towerInitials', 'towerFirstName')
  ui.separator()
  carMenu('towerCar')
  ui.separator()
  orderMenu()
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
  sectorSettings()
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

function drawTower(dt)
  if field(sim, 'isMakingScreenshot') == true then return end   -- not on the photo
  applyBackground('tower', 'towerBgOpacity')
  local overhead, winSize = windowOverhead('tower')
  local auto = settings.towerAutoSize
  local fs = settings.towerFont
  local rows = bestLapOrder() and bestLapRows() or cls.rows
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
    return driverLabel(row, 'towerInitials', 'towerFirstName')
  end
  -- car column, between the name and the tyre: as wide as the longest car (auto size), else
  -- as wide as a sample
  local carMode = settings.towerCar
  local carW = 0
  if carColumnOn(carMode) then
    carW = textW(CAR_SAMPLES[carMode], fs)
    if auto then
      carW = textW('Car', fs)
      for _, row in ipairs(rows) do carW = math.max(carW, textW(carLabel(row, carMode) or '', fs)) end
    end
    carW = carW + 12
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
      -- the sector column becomes S1, S2 ... as many as the track has
      local defs = { e }
      if e.sectors then
        defs = {}
        for k = 1, sectorInfo.n do
          defs[k] = { title = 'S' .. k, sample = e.sample, sector = k, text = e.text }
        end
      end
      for _, d in ipairs(defs) do
        local w = math.max(textW(d.sample, fs), textW(d.title, fs)) + 14
        -- (without auto size only the columns that fit: the interval and a short name first)
        if auto or nameX + nameW + 8 + carW + tyreW + gapW + extrasW + w <= width then
          extras[#extras + 1] = { def = d, w = w }
          extrasW = extrasW + w
        end
      end
    end
  end
  local left, right = nil, nil
  if settings.towerHeader then left, right = towerHeader(cls.rows) end     -- (the lap of the race leader)
  if auto then
    width = nameX + nameW + 8 + carW + tyreW + gapW + extrasW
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
    if carW > 0 then textAt('Car', p.x + gapRight - gapW - tyreW - carW + 4, p.y, DIM, fs) end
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
    local colour = (level and not leader) and DARK_TEXT or (row.disconnected and DIM or WHITE)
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
    if carW > 0 then
      nameEnd = nameEnd - carW
      local car = fitText(carLabel(row, carMode) or '', carW - 8, function(t) return textW(t, fs) end)
      textAt(car, nameEnd + 4, ty, colour, fs)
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
      if c.def.sector then
        drawSectorCell(row.sectorCells and row.sectorCells[c.def.sector], x - 4, p.y, h, colour,
          function(t) return textW(t, fs) end, function(t, tx, col) textAt(t, tx, ty, col, fs) end)
      elseif c.def.fuelLaps then
        drawFuelLaps(row.fuelLaps, x - 4, p.y, h, colour, function(t) return textW(t, fs) end,
          function(t, tx, col) textAt(t, tx, ty, col, fs) end)
      elseif text ~= '' then
        textAt(text, x - textW(text, fs) - 6, ty, colour, fs)
      end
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

end
