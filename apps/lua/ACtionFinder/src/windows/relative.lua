-- AC-tionFinder: The relative window.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-------------------------------------------------------------------------------- relative window

-- The cars around the followed car as they drive on the track now, not in race order:
-- everything up to half a lap ahead on the track above, up to half a lap behind below.
-- A leader that is right behind on the track is shown behind, with a negative gap.

REL_ME_BG = rgbm(1, 1, 1, 0.14)
REL_ME_TEXT = hex('#ffd600')     -- the followed driver in yellow, like AC's realtime app
-- name colours for the lap difference, on the dark window and on a light (close) row
-- (vivid, so they stand out at a glance; a bar of the same colour at the left of the row)
LAP_DOWN = { dark = hex('#40c4ff'), light = hex('#0d47a1'), bar = hex('#2196f3') }  -- blue: laps behind
LAP_UP = { dark = hex('#69f0ae'), light = hex('#1b5e20'), bar = hex('#00c853') }    -- green: laps ahead
REL_BAR_W = 4

-- Returns ahead (nearest first), behind (nearest first) and the followed row.
-- Computed once per classification update (10 times a second), like the other windows,
-- not every screen frame.
relCache = {}

function computeRelativeCars(focused)
  local rows = cls.rows
  local me = nil
  for _, r in ipairs(rows) do if r.index == focused then me = r break end end
  if not me then return nil end
  local L = cls.lengthM
  local ahead, behind = {}, {}
  for _, r in ipairs(rows) do
    if r ~= me and not r.disconnected and not (settings.relHidePit and r.pit) then
      local ds = r.spline - me.spline
      ds = ds - math.floor(ds + 0.5)            -- wrapped to -0.5 .. 0.5 of a lap
      local laps = math.floor(r.progress - me.progress - ds + 0.5)
      local e = { row = r, ds = ds, laps = laps, metres = L > 0 and ds * L or nil }
      -- time for the car behind to reach the spot of the car ahead
      if ds >= 0 then
        e.seconds = gapSeconds(ds, me, r, L)
        ahead[#ahead + 1] = e
      else
        e.seconds = gapSeconds(-ds, r, me, L)
        behind[#behind + 1] = e
      end
    end
  end
  table.sort(ahead, function(a, b) return a.ds < b.ds end)
  table.sort(behind, function(a, b) return a.ds > b.ds end)
  -- gaps between neighbours: every car to the next one towards the followed car
  for k, e in ipairs(ahead) do
    local nearer = k == 1 and { row = me, ds = 0 } or ahead[k - 1]
    local d = e.ds - nearer.ds
    e.nextMetres = L > 0 and d * L or nil
    e.nextSeconds = gapSeconds(d, nearer.row, e.row, L)
  end
  for k, e in ipairs(behind) do
    local nearer = k == 1 and { row = me, ds = 0 } or behind[k - 1]
    local d = nearer.ds - e.ds
    e.nextMetres = L > 0 and -d * L or nil
    e.nextSeconds = gapSeconds(d, e.row, nearer.row, L)
  end
  return ahead, behind, me
end

function relativeCars()
  local focused = focusedCar()
  if relCache.stamp == cls.updated and relCache.focused == focused and relCache.hidePit == settings.relHidePit
      and relCache.method == settings.gapMethod then
    return relCache.ahead, relCache.behind, relCache.me
  end
  local ahead, behind, me = computeRelativeCars(focused)
  relCache = { stamp = cls.updated, focused = focused, hidePit = settings.relHidePit, method = settings.gapMethod,
    ahead = ahead, behind = behind, me = me }
  return ahead, behind, me
end

-- The position shown in the relative window: the one of the tower's classification (by best lap
-- in practice and qualifying, by position in a race; see Order), not the order on the track.
function relPosition(r)
  if bestLapOrder() and r.timePos then return r.timePos end
  return r.pos
end

-- Whether a blue bar flashes (setting relBlueFlash): the row of a car a lap or more down just
-- ahead of the followed car, closer than relBlueFlashS seconds; or the followed car's own row
-- when a car that will lap it is that close behind it.
BLUE_FLASH_HZ = 3
function blueFlashOn(e, behind)
  if not settings.relBlueFlash then return false end
  local limit = settings.relBlueFlashS
  if e.me then
    for _, b in ipairs(behind or {}) do
      if b.laps > 0 and b.seconds and b.seconds < limit and not b.row.pit then return true end
    end
    return false
  end
  return e.laps < 0 and e.ds >= 0 and e.seconds ~= nil and e.seconds < limit
end

function relativeMenu()
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  local function stepper(label, key)
    ui.text(label)
    ui.sameLine(110)
    if ui.button('-##' .. key, vec2(22, 0)) then setSetting(key, math.max(1, settings[key] - 1)) end
    ui.sameLine()
    ui.text(tostring(settings[key]))
    ui.sameLine()
    if ui.button('+##' .. key, vec2(22, 0)) then setSetting(key, math.min(5, settings[key] + 1)) end
  end
  stepper('Cars ahead', 'relAhead')
  stepper('Cars behind', 'relBehind')
  ui.separator()
  nameMenu('relInitials', 'relFirstName')
  ui.separator()
  carMenu('relCar')
  ui.separator()
  if ui.menuItem('Race position', settings.relPosition, keep) then setSetting('relPosition', not settings.relPosition) end
  if ui.menuItem('Livery icon', settings.relIcon, keep) then setSetting('relIcon', not settings.relIcon) end
  if ui.menuItem('Time', settings.relTime, keep) then
    setSetting('relTime', not settings.relTime)
    if not settings.relTime and not settings.relDistance then setSetting('relDistance', true) end
  end
  if ui.menuItem('Distance', settings.relDistance, keep) then
    setSetting('relDistance', not settings.relDistance)
    if not settings.relTime and not settings.relDistance then setSetting('relTime', true) end
  end
  ui.separator()
  if ui.menuItem('Gap to the followed car', not settings.relGapNext, keep) then setSetting('relGapNext', false) end
  if ui.itemHovered() then ui.setTooltip('Every car: time and distance to the followed car (like AC\'s realtime app).') end
  if ui.menuItem('Gap to the next car', settings.relGapNext, keep) then setSetting('relGapNext', true) end
  if ui.itemHovered() then ui.setTooltip('Every car: time and distance to its neighbour towards the followed car (like the tower).') end
  ui.separator()
  if ui.menuItem('Hide the title bar when not used', settings.relFade, keep) then
    setSetting('relFade', not settings.relFade)
  end
  if ui.itemHovered() then
    ui.setTooltip('CSP fades the title bar and the background of this window while the mouse is not over it.\n'
      .. 'Needs a CSP version with fading app windows' .. (hasFunction(ac, 'forceFadingIn') and '.' or ' (not found in this one).'))
  end
  ui.separator()
  if ui.menuItem('Flash the blue bar when lapping is close', settings.relBlueFlash, keep) then
    setSetting('relBlueFlash', not settings.relBlueFlash)
  end
  if ui.itemHovered() then
    ui.setTooltip('The blue bar flashes when the followed car is about to lap a car just ahead of it,\n'
      .. 'or (on its own row) when a car that will lap it is right behind it.')
  end
  if settings.relBlueFlash then
    ui.text('  closer than')
    ui.sameLine(110)
    if ui.button('-##relBlueFlashS', vec2(22, 0)) then
      setSetting('relBlueFlashS', math.max(0.5, math.floor(settings.relBlueFlashS * 2 + 0.5) / 2 - 0.5))
    end
    ui.sameLine()
    ui.text(string.format('%.1f s', settings.relBlueFlashS))
    ui.sameLine()
    if ui.button('+##relBlueFlashS', vec2(22, 0)) then
      setSetting('relBlueFlashS', math.min(3, math.floor(settings.relBlueFlashS * 2 + 0.5) / 2 + 0.5))
    end
  end
  ui.separator()
  if ui.menuItem('Click a name to follow that car', settings.relClickFollow, keep) then
    setSetting('relClickFollow', not settings.relClickFollow)
  end
  if ui.itemHovered() then ui.setTooltip('Off: clicking in the window does nothing, so no car gets followed by accident.') end
  ui.separator()
  if ui.menuItem('Hide cars in the pits', settings.relHidePit, keep) then setSetting('relHidePit', not settings.relHidePit) end
  if ui.itemHovered() then ui.setTooltip('Only cars that are driving on the track.') end
  ui.separator()
  ui.textColored('Close-car colours', DIM)
  if ui.menuItem('Only next to the followed car', settings.relCloseColours == 'near', keep) then setSetting('relCloseColours', 'near') end
  if ui.itemHovered() then ui.setTooltip('Yellow/orange/red only for the car right ahead and right behind, by its gap to the followed car.') end
  if ui.menuItem('All cars', settings.relCloseColours == 'all', keep) then setSetting('relCloseColours', 'all') end
  if ui.menuItem('Off', settings.relCloseColours == 'off', keep) then setSetting('relCloseColours', 'off') end
  ui.separator()
  gapMethodSetting()
  if ui.menuItem('Trend arrows (at sector lines)', settings.relTrend, keep) then setSetting('relTrend', not settings.relTrend) end
  flashSecondsSetting('relSectorFlash', 'relFlashS', 'relFlashShow')
  ui.separator()
  tyreSetting('relTyres')
  if ui.menuItem('Laps on these tyres', settings.relTyreAge, keep) then setSetting('relTyreAge', not settings.relTyreAge) end
  if ui.menuItem('Pit stops', settings.relPitStops, keep) then setSetting('relPitStops', not settings.relPitStops) end
  if ui.menuItem('Fuel', settings.relFuel, keep) then setSetting('relFuel', not settings.relFuel) end
  if ui.menuItem('Laps of fuel left', settings.relFuelLaps, keep) then setSetting('relFuelLaps', not settings.relFuelLaps) end
  if ui.itemHovered() then ui.setTooltip('Yellow from 5 laps, orange from 3, red from 1 lap.') end
  ui.separator()
  fontSetting('relFont')
  autoSizeSetting('relAutoSize')
  ui.separator()
  backgroundSetting('relBgOpacity')
  ui.text('Row background')
  ui.setNextItemWidth(150)
  local rowBg, rowChanged = ui.slider('##relRowBg', settings.relRowBg, 0, 100, settings.relRowBg == 0 and 'Off' or 'Opacity %.0f%%')
  if rowChanged then setSetting('relRowBg', math.floor(rowBg + 0.5)) end
  if ui.itemHovered() then
    ui.setTooltip('A dark background behind every car without a colour, so the names stay readable\n'
      .. 'when the window background fades or is transparent. 0 = off.')
  end
end

function fmtRelTime(seconds, sign)
  if seconds == nil then return '-' end
  if seconds < 10 then return string.format('%s%.2f', sign, seconds) end
  return string.format('%s%.1f', sign, seconds)
end

function drawRelative(dt)
  if field(sim, 'isMakingScreenshot') == true then return end   -- not on the photo
  -- The window has CSP's FADING flag (manifest.ini): CSP fades its title bar and background when
  -- it is not hovered or used. With the setting off the app keeps it shown (ac.forceFadingIn).
  if not settings.relFade and hasFunction(ac, 'forceFadingIn') then pcall(ac.forceFadingIn) end
  applyBackground('relative', 'relBgOpacity')
  local overhead, winSize = windowOverhead('relative')
  local auto = settings.relAutoSize
  local fs = settings.relFont
  local ahead, behind, me = relativeCars()
  local lineH = textH(fs)
  local h = math.floor(lineH + fs * 0.4 + 2)
  local icon = h - 6
  local hovered = ui.windowHovered()
  local top = ui.getCursor().y
  local width = auto and 0 or ui.availableSpaceX()

  if not me then
    local p = ui.getCursor()
    textAt('No car followed.', p.x, p.y, DIM, fs)
    ui.setCursor(vec2(p.x, p.y + h))
    width = math.max(width, textW('No car followed.', fs) + 8)
  else
    -- rows: furthest ahead at the top, the followed car in the middle
    local list = {}
    for k = math.min(settings.relAhead, #ahead), 1, -1 do list[#list + 1] = ahead[k] end
    list[#list + 1] = { row = me, me = true }
    for k = 1, math.min(settings.relBehind, #behind) do list[#list + 1] = behind[k] end

    -- the followed car is blue when a car shown behind it is a lap or more ahead of it
    local meLapped = false
    for k = 1, math.min(settings.relBehind, #behind) do
      if behind[k].laps > 0 then meLapped = true end
    end

    local timeW = settings.relTime and textW('-88.88', fs) + 12 or 0
    local distW = settings.relDistance and textW('-8888 ft', fs) + 12 or 0
    local posW = settings.relPosition and textW('P88', fs) + 8 or 0
    local iconW = settings.relIcon and icon + 5 or 0
    local nameX = REL_BAR_W + 4 + posW + iconW
    local tyreMode = settings.relTyres
    local tyreW = tyreColumnW(tyreMode, icon, DWRITE and fs or nil)
    local ageW = settings.relTyreAge and textW('99L', fs) + 8 or 0
    local stopsW = settings.relPitStops and textW('9x', fs) + 8 or 0
    local fuelW = settings.relFuel and textW('99.9 L', fs) + 8 or 0
    local fuelLapsW = settings.relFuelLaps and textW('99.9', fs) + 12 or 0
    local trendW = settings.relTrend and math.floor(lineH * 0.6) + 6 or 0
    tyreW = tyreW + ageW + stopsW + fuelW + fuelLapsW
    -- car column between the name and the tyre
    local carMode = settings.relCar
    local carW = 0
    if carColumnOn(carMode) then
      carW = textW(CAR_SAMPLES[carMode], fs)
      if auto then
        carW = 0
        for _, e in ipairs(list) do carW = math.max(carW, textW(carLabel(e.row, carMode) or '', fs)) end
      end
      carW = carW + 10
    end

    local function labelOf(r, isMe)
      local label = driverLabel(r, 'relInitials', 'relFirstName', true)
      if r.pit and not isMe then label = label .. ' (PIT)' end
      return label
    end
    if auto then
      local nameW = textW('WWW', fs)
      for _, e in ipairs(list) do nameW = math.max(nameW, textW(labelOf(e.row, e.me), fs)) end
      width = nameX + nameW + 10 + carW + tyreW + trendW + timeW + distW
    end

    for _, e in ipairs(list) do
      local r = e.row
      local p = ui.getCursor()
      local seconds, metres = e.seconds, e.metres
      if settings.relGapNext and not e.me then seconds, metres = e.nextSeconds, e.nextMetres end
      -- close colours: all rows, only the cars right next to the followed car, or none
      local level = nil
      if not e.me and settings.relCloseColours ~= 'off' then
        if settings.relCloseColours == 'all' then
          level = gapLevel(seconds, metres and math.abs(metres))
        elseif e == ahead[1] or e == behind[1] then
          level = gapLevel(e.seconds, e.metres and math.abs(e.metres))
        end
      end
      if e.me then
        ui.drawRectFilled(p, vec2(p.x + width, p.y + h), REL_ME_BG)
      elseif level then
        ui.drawRectFilled(p, vec2(p.x + width, p.y + h), level.light)
      elseif settings.relRowBg > 0 then
        -- rows without a colour get their own dark background, so the names stay readable when
        -- the window background is faded (Hide the title bar when not used) or transparent
        ui.drawRectFilled(p, vec2(p.x + width, p.y + h), rgbm(0, 0, 0, settings.relRowBg / 100))
      end
      local light = level ~= nil
      local base = light and DARK_TEXT or WHITE
      local nameColour = base
      local lapColours = nil
      if e.me then
        if meLapped then lapColours = LAP_DOWN end
      elseif e.laps < 0 then
        lapColours = LAP_DOWN
      elseif e.laps > 0 then
        lapColours = LAP_UP
      end
      if r.pit and not e.me then base, lapColours = DIM, nil end
      if lapColours then
        nameColour = light and lapColours.light or lapColours.dark
        -- the blue bar flashes (wider, on and off) when lapping is close: a car a lap down just
        -- ahead (the followed car is about to lap it), or on the followed car's own row a car
        -- that will lap it just behind
        local flash = lapColours == LAP_DOWN and blueFlashOn(e, behind)
        if flash then
          if math.floor(clock() * BLUE_FLASH_HZ * 2) % 2 == 0 then
            ui.drawRectFilled(p, vec2(p.x + REL_BAR_W * 3, p.y + h), lapColours.bar)
          end
        else
          ui.drawRectFilled(p, vec2(p.x + REL_BAR_W, p.y + h), lapColours.bar)
        end
      elseif r.pit and not e.me then
        nameColour = DIM
      end
      if e.me then base, nameColour = REL_ME_TEXT, REL_ME_TEXT end   -- the bar still shows a lap down
      local ty = p.y + (h - lineH) / 2
      local x = p.x + REL_BAR_W + 4

      if settings.relPosition then
        textAt('P' .. relPosition(r), x, ty, base, fs)
        x = x + posW
      end
      local meta = tower.meta[r.index] or {}
      if settings.relIcon then
        if meta.image then
          pcall(ui.drawImage, meta.image, vec2(x, p.y + 3), vec2(x + icon, p.y + 3 + icon))
        end
        x = x + iconW
      end
      local right = p.x + width - timeW - distW - tyreW - trendW
      ui.pushClipRect(vec2(x, p.y), vec2(right - carW, p.y + h))
      textAt(labelOf(r, e.me), x, ty, nameColour, fs)
      ui.popClipRect()
      if carW > 0 then
        local car = fitText(carLabel(r, carMode) or '', carW - 8, function(t) return textW(t, fs) end)
        textAt(car, right - carW + 4, ty, base, fs)
      end
      local tx = right
      local tyreIconW = tyreW - ageW - stopsW - fuelW - fuelLapsW
      if tyreIconW > 0 then
        drawTyre(tyreMode, r.tyre, tx + 3, p.y + 3, tyreIconW - 6, h - 6, DWRITE and fs or nil)
        tx = tx + tyreIconW
      end
      if ageW > 0 then
        textAt(r.tyreLaps and (r.tyreLaps .. 'L') or '-', tx + 2, ty, base, fs)
        tx = tx + ageW
      end
      if stopsW > 0 then
        textAt((r.stops or 0) .. 'x', tx + 2, ty, base, fs)
        tx = tx + stopsW
      end
      if fuelW > 0 then
        textAt(fmtFuel(r.fuel), tx + 2, ty, base, fs)
        tx = tx + fuelW
      end
      if fuelLapsW > 0 then
        drawFuelLaps(r.fuelLaps, tx + fuelLapsW - 4, p.y, h, base, function(t) return textW(t, fs) end,
          function(t, x2, col) textAt(t, x2, ty, col, fs) end)
        tx = tx + fuelLapsW
      end
      -- trend relative to the followed driver: a car ahead of it -> its gap to that car;
      -- a car behind it -> that car's gap to it (smaller is then bad for the driver)
      local trend, trendAt, trendGap = nil, nil, nil
      if not e.me then
        if e.ds >= 0 then trend, trendAt, trendGap = sectorTrend(me.index, r.index)
        else trend, trendAt, trendGap = sectorTrend(r.index, me.index) end
      end
      if not e.me and trendW > 0 then
        local a = trendW - 6
        drawTrend(trend, tx + 2, p.y + (h - a) / 2, a, e.ds >= 0)
      end

      if not e.me then
        local sign = e.ds >= 0 and '+' or '-'
        -- for a few seconds after a sector line: the change instead of the time (or the
        -- distance when the time is not shown)
        local flash = settings.relSectorFlash and sectorFlash(trend, trendAt, settings.relFlashS,
          settings.relFlashShow == 'gap' and trendGap and fmtRelTime(trendGap, sign) or nil) or nil
        local good = flash and ((trend < 0) == (e.ds >= 0))
        local function flashAt(right)
          drawFlash(flash, right, p.y, h, fs, good, function(t) return textW(t, fs) end,
            function(t, x, c) textAt(t, x, ty, c, fs) end)
        end
        if settings.relTime then
          if flash then
            flashAt(p.x + width - distW - 6)
          else
            local t = fmtRelTime(seconds, sign)
            textAt(t, p.x + width - distW - textW(t, fs) - 6, ty, base, fs)
          end
        end
        if settings.relDistance then
          if flash and not settings.relTime then
            flashAt(p.x + width - 6)
          else
            local d = metres and (sign .. fmtDist(math.abs(metres))) or '-'
            textAt(d, p.x + width - textW(d, fs) - 6, ty, base, fs)
          end
        end
      end

      ui.setCursor(p)
      -- (the row stays an item when clicking is off, so a click does not drag the window)
      if ui.invisibleButton('##rel' .. r.index, vec2(width, h)) and settings.relClickFollow then focusCar(r.index) end
      if ui.itemHovered() then
        local lapText = (e.laps or 0) == 0 and 'same lap'
          or string.format('%+d lap%s', e.laps, math.abs(e.laps) == 1 and '' or 's')
        local tt = trendText(trend)
        ui.setTooltip(r.name .. (e.me and '' or (' (' .. lapText .. ')'))
          .. (r.tyreLong and ('\nTyres: ' .. r.tyreLong) or '')
          .. (tt and ('\nGap to you. ' .. tt) or '')
          .. ((settings.relPitStops or settings.relTyreAge) and string.format('\nPit stops: %d, laps on these tyres: %s',
            r.stops or 0, tostring(r.tyreLaps or '-')) or '')
          .. (settings.relClickFollow and '\nClick: follow this car.' or '')
          .. '\nGear icon or right click: settings.')
      end
    end
  end

  sizeWindow('relative', auto, width, ui.getCursor().y - top, overhead, winSize)

  -- the gear icon in the title bar (manifest FUNCTION_SETTINGS) opens the same settings
  if hovered and ui.mouseClicked(ui.MouseButton and ui.MouseButton.Right or 1) then
    ui.openPopup('##relMenu')
  end
  if ui.beginPopup('##relMenu') then
    relativeMenu()
    ui.endPopup()
  end
end

script.windowRelative = withFont(drawRelative)

-- Settings of the relative window, opened by the gear icon in its title bar.
function script.windowRelativeSettings(dt)
  relativeMenu()
end

end
