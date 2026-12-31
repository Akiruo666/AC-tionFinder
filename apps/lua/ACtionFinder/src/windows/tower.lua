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
TOWER_SWITCH_BG = rgbm(1, 1, 1, 0.16) -- the button in the header to the other style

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

-- The columns right of the name (position, livery icon and name stay on the left): the car,
-- the tyre, the interval and the extras above. Each style of the tower ('tower': all cars,
-- 'positions': the cars around one car) has its own list, with the order and on/off chosen in
-- the menu (arrows up / down): settings towerCols / posCols, text "id:1,id:0,...".
TOWER_FIXED = {
  { id = 'car', label = 'Car' },
  { id = 'tyre', label = 'Tyre' },
  { id = 'interval', label = 'Interval' },
}
function towerColumnIds()
  local ids = {}
  for _, c in ipairs(TOWER_FIXED) do ids[#ids + 1] = c.id end
  for _, e in ipairs(TOWER_EXTRAS) do ids[#ids + 1] = e.key end
  return ids
end
function towerColumnLabel(id)
  for _, c in ipairs(TOWER_FIXED) do if c.id == id then return c.label end end
  for _, e in ipairs(TOWER_EXTRAS) do if e.key == id then return e.label end end
  return id
end

-- "id:1,id:0" -> { { id, on }, ... }: unknown ids and doubles left out, missing ones added (off).
function parseTowerColumns(text)
  local known, list, seen = {}, {}, {}
  for _, id in ipairs(towerColumnIds()) do known[id] = true end
  for id, on in tostring(text or ''):gmatch('([%w_]+):([01])') do
    if known[id] and not seen[id] then
      seen[id] = true
      list[#list + 1] = { id = id, on = on == '1' }
    end
  end
  for _, id in ipairs(towerColumnIds()) do
    if not seen[id] then list[#list + 1] = { id = id, on = false } end
  end
  return list
end
function towerColumnsText(list)
  local parts = {}
  for i, c in ipairs(list) do parts[i] = c.id .. ':' .. (c.on and '1' or '0') end
  return table.concat(parts, ',')
end

function towerStyleKey(style)
  return (style or settings.towerStyle) == 'positions' and 'posCols' or 'towerCols'
end
function towerColumns(style)
  return parseTowerColumns(settings[towerStyleKey(style)])
end
function setTowerColumn(id, on, style)
  local list = towerColumns(style)
  for _, c in ipairs(list) do if c.id == id then c.on = on end end
  setSetting(towerStyleKey(style), towerColumnsText(list))
end
function moveTowerColumn(i, d, style)
  local list = towerColumns(style)
  local j = i + d
  if j < 1 or j > #list then return end
  list[i], list[j] = list[j], list[i]
  setSetting(towerStyleKey(style), towerColumnsText(list))
end

-- The tower style's list from the separate settings of before 0.38 (car, tyres, extras), so
-- an update keeps what the user had; the positions style starts compact.
function legacyTowerColumns()
  local list = {
    { id = 'car', on = settings.towerCar ~= nil and settings.towerCar ~= 'off' },
    { id = 'tyre', on = settings.towerTyres ~= 'off' },
    { id = 'interval', on = true },
  }
  for _, e in ipairs(TOWER_EXTRAS) do list[#list + 1] = { id = e.key, on = settings[e.key] == true } end
  return towerColumnsText(list)
end
POSITIONS_DEFAULT = 'tyre:1,interval:1,car:0'
if settings.towerCols == nil or settings.towerCols == '' then setSetting('towerCols', legacyTowerColumns()) end
if settings.posCols == nil or settings.posCols == '' then setSetting('posCols', POSITIONS_DEFAULT) end

-- The interval as the difference with a reference car (the followed car, or the player's car in
-- the positions style): + for cars ahead of it, - for cars behind; by best lap the difference in
-- best lap (+ slower). The reference car itself shows its own interval to the car above, like
-- every row of the tower style (0.39; it was empty, or its best lap).
local function signed(seconds)
  local text = fmtGap(math.abs(seconds))
  if seconds < 0 then text = '-' .. text:sub(2) end
  return text
end
function towerGapTo(row, ref)
  if row.disconnected then return 'OUT' end
  if row.index == ref.index then return towerGap(row) end
  if row.bestMode then
    if not row.bestMs or not ref.bestMs then return '-' end
    local d = (row.bestMs - ref.bestMs) / 1000
    return string.format('%s%.3f', d < 0 and '-' or '+', math.abs(d))
  end
  local dl = (row.progress or 0) - (ref.progress or 0)
  if math.abs(dl) >= 1 then
    local n = math.floor(math.abs(dl))
    return (dl > 0 and '+' or '-') .. (n == 1 and '1 LAP' or (n .. ' LAPS'))
  end
  local tr = row.pos == 1 and 0 or row.leaderS
  local tc = ref.pos == 1 and 0 or ref.leaderS
  if tr and tc then return signed(tc - tr) end
  if cls.lengthM > 0 then
    local m = dl * cls.lengthM
    return (m < 0 and '-' or '+') .. fmtDist(math.abs(m))
  end
  return '-'
end

-- The reference car of the positions style (and of 'gap to the followed car'): index or nil.
function towerReferenceIndex(style)
  if (style or settings.towerStyle) == 'positions' and settings.posAround == 'mine' then return 0 end
  return focusedCar()
end

-- The rows of the positions style: posAhead cars above and posBehind below the reference car
-- (more on one side near the top or the bottom, so the number stays the same), and the leader on
-- top when posLeader is on. Returns the rows and the number of rows before a separator line.
function positionsRows(rows)
  local refIndex = towerReferenceIndex('positions')
  local k = 1
  for i, r in ipairs(rows) do if r.index == refIndex then k = i end end
  local first, last = k - settings.posAhead, k + settings.posBehind
  if first < 1 then last, first = last + (1 - first), 1 end
  if last > #rows then first, last = math.max(1, first - (last - #rows)), #rows end
  local out, sep = {}, nil
  if settings.posLeader and first > 1 and rows[1] then
    out[1], sep = rows[1], 1
  end
  for i = first, last do out[#out + 1] = rows[i] end
  return out, sep
end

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

-- Up / down buttons with text (0.38 used CSP's arrow button, which did nothing in the user's
-- game); the last move is shown under the list, so a click that arrives can be seen.
towerMoveInfo = nil
local function arrow(id, up)
  return ui.button((up and 'Up' or 'Down') .. id, vec2(up and 30 or 44, 0))
end

-- What each column shows (tooltips of the column list).
TOWER_COLUMN_TIPS = {
  car = 'The car: full name, short name or brand (see Car below).',
  tyre = 'The tyre compound as an icon or a letter (see Tyre below).',
  interval = 'The gap to the car above, or to the followed car (tab Gaps). By best lap: the difference in best lap.',
  towerGear = 'The gear each car is in: R, N, 1, 2 ... as the game gives it (- when not known).',
  towerLeaderGap = 'The gap to the leader (by best lap: the difference to P1).',
  towerDistance = 'The distance to the car ahead on the track.',
  towerLap = 'The lap the car is in (L7).',
  towerLastLap = 'The last lap time. In replays for online cars from the line crossings in the replay file.',
  towerBestLap = 'The best lap time so far.',
  towerSpeed = 'The speed now (mph with Feet).',
  towerPitStops = 'Pit stops: times the car stood still in the pit lane, or returned to the pits and drove out again.',
  towerTyreAge = 'Laps on these tyres: line crossings since the last pit stop, change of compound or the race start.',
  towerFuel = 'Fuel in the tank (- when the game gives no real value, e.g. other players online).',
  towerFuelLaps = 'Laps the fuel lasts: yellow from 5 laps, orange from 3, red from 1.',
  towerCurrentLap = 'The time in the current lap.',
  towerSectors = 'Sector times of the current lap, one column per sector of the track (purple / green / yellow).',
  towerNumber = 'The car number (#77).',
}

-- The column list of a style: Up / Down to change the order, a check box to show it.
function towerColumnsMenu(style)
  heading('Columns (Up: further left in the tower, Down: further right)')
  local list = towerColumns(style)
  for i, c in ipairs(list) do
    local t = TOWER_COLUMN_TIPS[c.id]
    if arrow('##up' .. style .. c.id, true) then
      moveTowerColumn(i, -1, style)
      towerMoveInfo = 'moved: ' .. towerColumnLabel(c.id) .. ' up'
    end
    tip('Move ' .. towerColumnLabel(c.id) .. ' one place to the left in the tower.')
    ui.sameLine(0, 2)
    if arrow('##down' .. style .. c.id, false) then
      moveTowerColumn(i, 1, style)
      towerMoveInfo = 'moved: ' .. towerColumnLabel(c.id) .. ' down'
    end
    tip('Move ' .. towerColumnLabel(c.id) .. ' one place to the right in the tower.')
    ui.sameLine(0, 8)
    if ui.checkbox(towerColumnLabel(c.id) .. '##col' .. style .. c.id, c.on) then setTowerColumn(c.id, not c.on, style) end
    tip(t)
  end
  if towerMoveInfo then ui.textColored(towerMoveInfo, DIM) end
end

-- Settings of the tower in four tabs (0.42): View, Columns, Gaps, Window.
function towerMenu()
  local style = settings.towerStyle == 'positions' and 'positions' or 'tower'
  ui.tabBar('##towerSettings', function()
    ui.tabItem('View', function()
      choiceRow('Style', 'towerStyle', {
        { 'tower', 'Tower', 'All cars.' },
        { 'positions', 'Positions', 'Only the cars around one car in the classification (by position in a race,\n'
          .. 'by best lap in practice and qualifying). Each style keeps its own columns.' },
      }, 'Which cars the tower shows. The button in the tower header switches too.')
      if style == 'positions' then
        ui.separator()
        choiceRow('Around', 'posAround', {
          { 'followed', 'The followed car', 'The car the camera follows.' },
          { 'mine', 'My car', 'Always your own car (in replays the car that recorded it).' },
        }, 'The car in the middle of the positions.')
        stepperRow('Cars ahead', 'posAhead', 1, 10, 1, '%d', 'Positions above that car (more below near the top).')
        stepperRow('Cars behind', 'posBehind', 1, 10, 1, '%d', 'Positions below that car (more above near the bottom).')
        checkRow('Show the leader', 'posLeader', 'The leader always on top, with a line under it, when he is not\n'
          .. 'among the cars shown.')
      end
      ui.separator()
      nameRow('towerInitials', 'towerFirstName')
      orderRow()
    end)
    ui.tabItem('Columns', function()
      towerColumnsMenu(style)
      ui.separator()
      carRow('towerCar', false)
      choiceRow('Tyre', 'towerTyres', {
        { 'icon', 'Icon', 'A coloured ring with the letter of the compound.' },
        { 'letter', 'Letter', 'Only the letter(s) of the compound, in its colour.' },
      }, 'What the tyre column shows.', function() return settings.towerTyres == 'letter' and 'letter' or 'icon' end)
    end)
    ui.tabItem('Gaps', function()
      local gapKey = style == 'positions' and 'posGapTo' or 'towerGapTo'
      local toMine = style == 'positions' and settings.posAround == 'mine'
      choiceRow('Interval', gapKey, {
        { 'above', 'To the car above', 'The gap to the car one place higher.' },
        { 'followed', toMine and 'To my car' or 'To the followed car', 'Every row shows its gap to that car: + ahead of it,\n'
          .. '- behind it; by best lap the difference in best lap. That car shows its own interval.' },
      }, 'What the interval column shows (per style).', function() return settings[gapKey] == 'followed' and 'followed' or 'above' end)
      ui.separator()
      checkRow('Trend arrows (at sector lines)', 'towerTrend', 'Arrow next to the interval, updated at every sector line:\n'
        .. 'down = the gap got smaller, up = bigger; green = good for this driver, red = bad.')
      flashRows('towerSectorFlash', 'towerFlashS', 'towerFlashShow')
      ui.separator()
      sharedNote('Time gaps and sector colours')
    end)
    ui.tabItem('Window', function()
      checkRow('Lap and race time', 'towerHeader', 'Header line: lap and race time (or the session name), LIVE or\n'
        .. 'REPLAY, and the button to the other style.')
      fontSetting('towerFont')
      checkRow('Auto size', 'towerAutoSize', 'On: the window takes the size of what it shows. Off: drag it to any size.')
      backgroundSetting('towerBgOpacity')
    end)
  end)
end

-- Settings of the tower, opened by the gear icon in its title bar (or a right click).
function script.windowTowerSettings(dt)
  towerMenu()
end

function drawTower(dt)
  if field(sim, 'isMakingScreenshot') == true then return end   -- not on the photo
  applyBackground('tower', 'towerBgOpacity')
  local overhead, winSize = windowOverhead('tower')
  local auto = settings.towerAutoSize
  local fs = settings.towerFont
  local style = settings.towerStyle == 'positions' and 'positions' or 'tower'
  local allRows = bestLapOrder() and bestLapRows() or cls.rows
  local rows, sepAfter = allRows, nil
  if style == 'positions' then rows, sepAfter = positionsRows(allRows) end
  -- the reference car of 'gap to the followed car'
  local gapTo = settings[style == 'positions' and 'posGapTo' or 'towerGapTo']
  local ref = nil
  if gapTo == 'followed' then
    local refIndex = towerReferenceIndex(style)
    for _, r in ipairs(allRows) do if r.index == refIndex then ref = r end end
  end
  local function gapOf(row)
    if ref then return towerGapTo(row, ref) end
    return towerGap(row)
  end

  local lineH = textH(fs)
  local h = math.floor(lineH + fs * 0.55 + 2)
  local icon = h - 6
  local focused = focusedCar()
  local posRight = textW('88', fs) + 10          -- right edge of the position number
  local ix = posRight + 6                         -- livery icon
  local nameX = ix + icon + 6
  local trendW = settings.towerTrend and math.floor(lineH * 0.6) + 6 or 0
  local tagW = textW('PIT', fs) + 8
  local measure = function(t) return textW(t, fs) end

  local function labelOf(row)
    return driverLabel(row, 'towerInitials', 'towerFirstName')
  end

  -- the columns of this style, in their order; each { id, w, title, def }
  local carMode = (settings.towerCar ~= 'off' and settings.towerCar) or 'full'
  local tyreMode = settings.towerTyres == 'letter' and 'letter' or 'icon'
  local extraOf = {}
  for _, e in ipairs(TOWER_EXTRAS) do extraOf[e.key] = e end
  local wanted = {}
  for _, c in ipairs(towerColumns(style)) do
    if c.on then
      if c.id == 'car' then
        local w = textW(CAR_SAMPLES[carMode] or 'Trabant P 601 RS', fs)
        if auto then
          w = textW('Car', fs)
          for _, row in ipairs(rows) do w = math.max(w, textW(carLabel(row, carMode) or '', fs)) end
        end
        wanted[#wanted + 1] = { id = 'car', w = w + 12, title = 'Car', left = true }
      elseif c.id == 'tyre' then
        wanted[#wanted + 1] = { id = 'tyre', w = tyreColumnW(tyreMode, icon, DWRITE and fs or nil), title = '' }
      elseif c.id == 'interval' then
        local w = math.max(textW('+1 LAPS', fs), textW('Interval', fs), textW('-1:23.456', fs)) + 12 + trendW
        wanted[#wanted + 1] = { id = 'interval', w = w, title = 'Interval' }
      elseif extraOf[c.id] then
        local e = extraOf[c.id]
        -- the sector column becomes S1, S2 ... as many as the track has
        local defs = { e }
        if e.sectors then
          defs = {}
          for k = 1, sectorInfo.n do defs[k] = { title = 'S' .. k, sample = e.sample, sector = k, text = e.text } end
        end
        for _, d in ipairs(defs) do
          wanted[#wanted + 1] = { id = c.id, w = math.max(textW(d.sample, fs), textW(d.title, fs)) + 14, title = d.title,
            def = d, extra = true }
        end
      end
    end
  end

  -- widths: with auto size from the content, otherwise from the window (then only the columns
  -- that fit next to a short name, in their order)
  local nameW = textW('WWWWW', fs)
  if auto then
    for _, row in ipairs(rows) do
      local w = textW(labelOf(row), fs)
      if row.pit and gapOf(row) ~= 'PIT' then w = w + tagW end
      nameW = math.max(nameW, w)
    end
  end
  local width = auto and math.huge or ui.availableSpaceX()
  local columns, colsW = {}, 0
  for _, c in ipairs(wanted) do
    if auto or nameX + nameW + 8 + colsW + c.w <= width then
      columns[#columns + 1] = c
      colsW = colsW + c.w
    end
  end
  local showTitles = false
  for _, c in ipairs(columns) do if c.extra or c.id == 'car' then showTitles = true end end
  local left, right = nil, nil
  if settings.towerHeader then left, right = towerHeader(cls.rows) end     -- (the lap of the race leader)
  if auto then
    width = nameX + nameW + 8 + colsW
    if left or right then
      width = math.max(width, textW(left or '', fs) + textW(right or '', fs) + textW('REPLAY', fs) + 46
        + textW('Positions', fs) + 30)
    end
  end
  local colsX = width - colsW                     -- left edge of the first column
  local top = ui.getCursor().y

  if settings.towerHeader then
    local p = ui.getCursor()
    ui.drawRectFilled(p, vec2(p.x + width, p.y + h), TOWER_HEADER_BG)
    local ty = p.y + (h - lineH) / 2
    if left then textAt(left, p.x + 6, ty, WHITE, fs) end
    -- replay or live, next to the lap
    local tag = replayActive() and 'REPLAY' or 'LIVE'
    local tagX = p.x + 6 + (left and textW(left, fs) + 14 or 0)
    textAt(tag, tagX, ty, replayActive() and REPLAY_TAG or LIVE_TAG, fs)
    if right then textAt(right, p.x + width - textW(right, fs) - 6, ty, WHITE, fs) end
    -- one click to the other style, named after where it goes
    local target = style == 'positions' and 'tower' or 'positions'
    local label = target == 'positions' and 'Positions' or 'Tower'
    local bw = textW(label, fs) + 16
    local bx = tagX + textW(tag, fs) + 14
    ui.drawRectFilled(vec2(bx, p.y + 3), vec2(bx + bw, p.y + h - 3), TOWER_SWITCH_BG, 3)
    textAt(label, bx + 8, ty, WHITE, fs)
    ui.setCursor(vec2(bx, p.y + 3))
    if ui.invisibleButton('##towerStyleSwitch', vec2(bw, h - 6)) then
      setSetting('towerStyle', target)
      towerSwitchClicked = target
    end
    if ui.itemHovered() then
      ui.drawRect(vec2(bx, p.y + 3), vec2(bx + bw, p.y + h - 3), WHITE, 3)
      ui.setTooltip(target == 'positions' and 'Show only the cars around the followed car (style Positions).'
        or 'Show all cars (style Tower).')
    end
    ui.setCursor(vec2(p.x, p.y + h + 2))
  end

  -- column titles, as soon as there is more than one number per row
  if showTitles then
    local p = ui.getCursor()
    local x = p.x + colsX
    for _, c in ipairs(columns) do
      if c.left then
        textAt(c.title, x + 4, p.y, DIM, fs)
      elseif c.title ~= '' then
        textAt(c.title, x + c.w - textW(c.title, fs) - 6, p.y, DIM, fs)
      end
      x = x + c.w
    end
    ui.setCursor(vec2(p.x, p.y + lineH + 2))
  end

  if #rows == 0 then
    local p = ui.getCursor()
    textAt('No cars.', p.x, p.y, DIM, fs)
    ui.setCursor(vec2(p.x, p.y + h))
  end
  for n, row in ipairs(rows) do
    local p = ui.getCursor()
    local level = (not ref) and row.level or nil     -- (gap colours belong to the interval to the car above)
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

    local gap = gapOf(row)
    local nameEnd = p.x + colsX
    if row.pit and gap ~= 'PIT' then
      -- small PIT tag between the name and the columns
      nameEnd = nameEnd - tagW
      textAt('PIT', nameEnd + 4, ty, (level and not leader) and DARK_TEXT or DIM, fs)
    end
    ui.pushClipRect(vec2(p.x + nameX, p.y), vec2(nameEnd, p.y + h))
    textAt(labelOf(row), p.x + nameX, ty, colour, fs)
    ui.popClipRect()

    local x = p.x + colsX
    for _, c in ipairs(columns) do
      local xr = x + c.w                           -- right edge of the column
      if c.id == 'car' then
        textAt(fitText(carLabel(row, carMode) or '', c.w - 8, measure), x + 4, ty, colour, fs)
      elseif c.id == 'tyre' then
        drawTyre(tyreMode, row.tyre, x + 3, p.y + 3, c.w - 6, h - 6, DWRITE and fs or nil)
      elseif c.id == 'interval' then
        local shown = gap
        local flash = (not ref) and settings.towerSectorFlash and sectorFlash(row.trend, row.trendAt, settings.towerFlashS,
          settings.towerFlashShow == 'gap' and row.trendGap and fmtGap(row.trendGap) or nil) or nil
        if flash then
          shown = flash
          drawFlash(flash, xr - 6, p.y, h, fs, row.trend < 0, measure, function(t, tx, col) textAt(t, tx, ty, col, fs) end)
        else
          textAt(gap, xr - textW(gap, fs) - 6, ty, colour, fs)
        end
        if trendW > 0 and not ref then
          local a = trendW - 6
          drawTrend(row.trend, xr - textW(shown, fs) - 6 - trendW + 2, p.y + (h - a) / 2, a, true)
        end
      else
        local d = c.def
        local text = d.text(row, meta)
        if d.sector then
          drawSectorCell(row.sectorCells and row.sectorCells[d.sector], xr - 4, p.y, h, colour, measure,
            function(t, tx, col) textAt(t, tx, ty, col, fs) end)
        elseif d.fuelLaps then
          drawFuelLaps(row.fuelLaps, xr - 4, p.y, h, colour, measure, function(t, tx, col) textAt(t, tx, ty, col, fs) end)
        elseif text ~= '' then
          textAt(text, xr - textW(text, fs) - 6, ty, colour, fs)
        end
      end
      x = xr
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
    if sepAfter == n then
      -- the leader on top of the positions: a line, then the cars around the reference car
      local q = ui.getCursor()
      ui.drawLine(vec2(q.x, q.y + 1), vec2(q.x + width, q.y + 1), DIM, 1)
      ui.setCursor(vec2(q.x, q.y + 4))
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
