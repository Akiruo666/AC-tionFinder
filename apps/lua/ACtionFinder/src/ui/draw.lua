-- AC-tionFinder: Drawing shared by the windows: tyres, trend arrows, sector label, shared menu items.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-------------------------------------------------------------------------------- UI

-- Tyre compound colours (F1 style); other compounds grey.
TYRE_COLOURS = {
  S = hex('#e53935'), SOFT = hex('#e53935'),
  M = hex('#fdd835'), MEDIUM = hex('#fdd835'),
  H = hex('#f5f5f5'), HARD = hex('#f5f5f5'),
  SS = hex('#ab47bc'), US = hex('#ec407a'), HS = hex('#ec407a'),
  I = hex('#43a047'), INT = hex('#43a047'),
  W = hex('#1e88e5'), WET = hex('#1e88e5'), R = hex('#1e88e5'),
}
TYRE_OTHER = hex('#9e9e9e')
TYRE_DISC = rgbm(0.08, 0.08, 0.08, 1)

function tyreColour(short)
  return short and TYRE_COLOURS[short:upper()] or TYRE_OTHER
end

-- Letters shown for a compound: the short name, at most 2 characters.
function tyreLetters(short)
  if not short then return '?' end
  return short:sub(1, 2)
end

function drawLetters(text, x, y, size, colour)
  if hasFunction(ui, 'dwriteDrawText') and size then
    ui.dwriteDrawText(text, size, vec2(x, y), colour)
  else
    ui.drawText(text, vec2(x, y), colour)
  end
end

function lettersWidth(text, size)
  if hasFunction(ui, 'measureDWriteText') and size then
    local ok, v = pcall(ui.measureDWriteText, text, size)
    if ok and v then return v.x, v.y end
  end
  local v = ui.measureText(text)
  return v.x, v.y
end

-- Draws the tyre of a row in the box (x, y, w, h): a dark disc with a ring in the compound
-- colour and the letter in it ('icon'), or the letter in the compound colour ('letter').
-- `size` is the DirectWrite font size, or nil for the normal UI font.
function drawTyre(mode, short, x, y, w, h, size)
  if mode == 'off' then return end
  local colour = tyreColour(short)
  local letters = tyreLetters(short)
  if mode == 'icon' then
    local r = math.floor(math.min(w, h) / 2) - 1
    local c = vec2(x + w / 2, y + h / 2)
    ui.drawCircleFilled(c, r, TYRE_DISC, 20)
    ui.drawCircle(c, r - 1, colour, 20, math.max(2, r * 0.28))
    local ls = size and math.max(6, math.floor(r * (#letters > 1 and 0.85 or 1.05))) or nil
    local tw, th = lettersWidth(letters, ls)
    drawLetters(letters, c.x - tw / 2, c.y - th / 2, ls, colour)
  else
    local tw, th = lettersWidth(letters, size)
    drawLetters(letters, x + (w - tw) / 2, y + (h - th) / 2, size, colour)
  end
end

-- Width of the tyre column for a mode at a row height / font size.
function tyreColumnW(mode, h, size)
  if mode == 'icon' then return h - 2 + 6 end
  if mode == 'letter' then return lettersWidth('SS', size) + 10 end
  return 0
end

-- Trend arrow: the arrow shows how the gap changed since the previous sector line
-- (down: smaller, up: bigger), the colour whether that is good for the driver it is
-- shown for (green) or bad (red). Changes under 0.05 s get no arrow.
TREND_GOOD = hex('#00e676')
TREND_BAD = hex('#ff1744')
TREND_MIN_S = 0.05

function drawTrend(delta, x, y, size, goodWhenSmaller)
  if not delta or math.abs(delta) < TREND_MIN_S then return end
  local smaller = delta < 0
  local colour = (smaller == goodWhenSmaller) and TREND_GOOD or TREND_BAD
  local w, hgt = size, size * 0.85
  if smaller then
    ui.drawTriangleFilled(vec2(x, y), vec2(x + w, y), vec2(x + w / 2, y + hgt), colour)
  else
    ui.drawTriangleFilled(vec2(x + w / 2, y), vec2(x + w, y + hgt), vec2(x, y + hgt), colour)
  end
end

-- The sector change shown for a few seconds in place of the gap: returns the text, or nil
-- when there is nothing to show (no change, too small, or longer ago than `seconds`).
-- `gapText` (optional): shown instead of the change, for the setting 'gap at the line'.
function sectorFlash(delta, at, seconds, gapText)
  if not delta or not at or math.abs(delta) < TREND_MIN_S then return nil end
  if clock() - at > seconds then return nil end
  return gapText or string.format('%+.2f', delta)
end

-- (a filled label reads better than coloured text on a dark label: red text on black was
-- hard to read)
FLASH_GOOD_BG = hex('#00c853')
FLASH_BAD_BG = hex('#e53935')
FLASH_GOOD_TEXT = rgbm(0.02, 0.02, 0.02, 1)
FLASH_BAD_TEXT = rgbm(1, 1, 1, 1)

-- Draws the flash text right-aligned at `right`: dark text on a green label (good for the
-- driver) or white text on a red label (bad).
function drawFlash(text, right, y, h, size, good, measure, draw)
  local w = measure(text) + 8
  ui.drawRectFilled(vec2(right - w - 2, y + 2), vec2(right + 2, y + h - 2), good and FLASH_GOOD_BG or FLASH_BAD_BG, 3)
  draw(text, right - w + 2, good and FLASH_GOOD_TEXT or FLASH_BAD_TEXT)
end

function flashSecondsSetting(onKey, secondsKey, showKey)
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  if ui.menuItem('Show the sector change', settings[onKey], keep) then setSetting(onKey, not settings[onKey]) end
  if ui.itemHovered() then
    ui.setTooltip('After a sector line, a green (good for the driver) or red (bad) label\n'
      .. 'replaces the gap for a few seconds.')
  end
  if settings[onKey] then
    if ui.menuItem('  the change (e.g. -0.23)', settings[showKey] == 'change', keep) then setSetting(showKey, 'change') end
    if ui.itemHovered() then ui.setTooltip('How much the gap changed since the previous sector line.') end
    if ui.menuItem('  the gap at the line (e.g. +1.42)', settings[showKey] == 'gap', keep) then setSetting(showKey, 'gap') end
    if ui.itemHovered() then ui.setTooltip('The gap measured at the sector line, like F1 at a timing loop.') end
    ui.text('  for')
    ui.sameLine(110)
    if ui.button('<##' .. secondsKey, vec2(22, 0)) then setSetting(secondsKey, math.max(1, settings[secondsKey] - 1)) end
    ui.sameLine()
    ui.text(settings[secondsKey] .. ' s')
    ui.sameLine()
    if ui.button('>##' .. secondsKey, vec2(22, 0)) then setSetting(secondsKey, math.min(10, settings[secondsKey] + 1)) end
  end
end

-- Fuel: litres, and laps the fuel lasts. Under 6 laps the laps get a coloured label:
-- 5 and 4 yellow, 3 and 2 orange, 1 and 0 red (the user's choice).
FUEL_LABELS = {
  yellow = { bg = hex('#fdd835'), text = rgbm(0.05, 0.05, 0.05, 1) },
  orange = { bg = hex('#fb8c00'), text = rgbm(0.05, 0.05, 0.05, 1) },
  red = { bg = hex('#e53935'), text = rgbm(1, 1, 1, 1) },
}

function fmtFuel(litres)
  if not litres then return '-' end
  return string.format('%.1f L', litres)
end

function fmtFuelLaps(laps)
  if not laps then return '-' end
  return string.format('%.1f', laps)
end

function fuelLabel(laps)
  if not laps then return nil end
  local n = math.floor(laps)
  if n >= 6 then return nil end
  if n >= 4 then return FUEL_LABELS.yellow end
  if n >= 2 then return FUEL_LABELS.orange end
  return FUEL_LABELS.red
end

-- Draws the laps of fuel right-aligned at `right`: plain text, or a coloured label under 6.
function drawFuelLaps(laps, right, y, h, normalColour, measure, draw)
  local text = fmtFuelLaps(laps)
  local label = fuelLabel(laps)
  local w = measure(text)
  if label then
    ui.drawRectFilled(vec2(right - w - 6, y + 2), vec2(right + 2, y + h - 2), label.bg, 3)
    draw(text, right - w - 2, label.text)
  else
    draw(text, right - w - 2, normalColour)
  end
end

-- Sector times and the current lap. F1 colours as a filled label (readable on every row):
-- purple = fastest of all so far, green = the driver's own best, yellow = slower.
SECTOR_LABELS = {
  purple = { bg = hex('#aa00ff'), text = rgbm(1, 1, 1, 1) },
  green = { bg = hex('#00c853'), text = rgbm(0.05, 0.05, 0.05, 1) },
  yellow = { bg = hex('#fdd835'), text = rgbm(0.05, 0.05, 0.05, 1) },
}

-- 28.312, or 1:02.104 for a sector over a minute
function fmtSector(seconds)
  if not seconds then return '' end
  if seconds < 60 then return string.format('%.3f', seconds) end
  local m = math.floor(seconds / 60)
  return string.format('%d:%06.3f', m, seconds - m * 60)
end

-- 1:12.4
function fmtCurrentLap(seconds)
  if not seconds then return '-' end
  local m = math.floor(seconds / 60)
  return string.format('%d:%04.1f', m, seconds - m * 60)
end

-- Draws a sector cell right-aligned at `right`: a coloured label (when the colours are on)
-- or plain text; nothing for a sector not done yet.
function drawSectorCell(cell, right, y, h, normalColour, measure, draw)
  if not cell then return end
  local text = fmtSector(cell.s)
  local w = measure(text)
  local label = settings.sectorColours and SECTOR_LABELS[cell.colour] or nil
  if label then
    ui.drawRectFilled(vec2(right - w - 6, y + 2), vec2(right + 2, y + h - 2), label.bg, 3)
    draw(text, right - w - 2, label.text)
  else
    draw(text, right - w - 2, normalColour)
  end
end

-- Menu items shared by the tower and the main window.
function sectorSettings()
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  if ui.menuItem('Sector colours (purple / green / yellow)', settings.sectorColours, keep) then
    setSetting('sectorColours', not settings.sectorColours)
  end
  if ui.itemHovered() then
    ui.setTooltip('Purple: fastest of all so far in that sector. Green: the driver\'s own best.\n'
      .. 'Yellow: slower than his own best. Decided when the sector is done.')
  end
  ui.text('  Previous lap stays')
  ui.sameLine(150)
  if ui.button('<##sectorHoldS', vec2(22, 0)) then setSetting('sectorHoldS', math.max(1, settings.sectorHoldS - 1)) end
  ui.sameLine()
  ui.text(settings.sectorHoldS .. ' s')
  ui.sameLine()
  if ui.button('>##sectorHoldS', vec2(22, 0)) then setSetting('sectorHoldS', math.min(10, settings.sectorHoldS + 1)) end
end

function trendText(delta)
  if not delta then return nil end
  return string.format('Since the previous sector line: %+.2f s', delta)
end

-- Menu items to choose the time gap method (one setting for all windows).
function gapMethodSetting()
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  ui.textColored('Time gaps', DIM)
  if ui.menuItem('Timing (how long ago the car ahead was here)', settings.gapMethod == 'timing', keep) then
    setSetting('gapMethod', 'timing')
  end
  if ui.menuItem('Estimate (distance / speed, as before)', settings.gapMethod == 'estimate', keep) then
    setSetting('gapMethod', 'estimate')
  end
end

-- Menu items to choose how the tyre is shown.
function tyreSetting(key)
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  ui.textColored('Tyres', DIM)
  if ui.menuItem('Tyre icon', settings[key] == 'icon', keep) then setSetting(key, 'icon') end
  if ui.menuItem('Tyre letter', settings[key] == 'letter', keep) then setSetting(key, 'letter') end
  if ui.menuItem('No tyres', settings[key] == 'off', keep) then setSetting(key, 'off') end
end

-- Classification order (shared by the main window and the tower).
ORDER_CHOICES = { { 'auto', 'Automatic' }, { 'track', 'On track' }, { 'best', 'Best lap' } }

-- What Automatic chooses now, e.g. "best lap (qualifying, from the file name)".
function orderAutoText()
  local kind, source = currentSessionKind()
  local what = bestLapOrder() and 'best lap' or 'on track'
  if settings.order ~= 'auto' then return nil end
  if kind == nil then return what .. ' (session type not known)' end
  return string.format('%s (%s%s)', what, sessionLabel(kind):lower(), source and (', from the ' .. source) or '')
end

function orderTooltip()
  ui.setTooltip('Order of the main window and the tower.\n'
    .. 'Automatic: by best lap in practice and qualifying, on track in a race.\n'
    .. 'Replays: the session type comes from the letter in the file name (R, Q, P), or for a\n'
    .. 'renamed file from the start (in a race nearly the whole field starts at once).\n'
    .. 'Best lap: the difference in best lap to the car above instead of the gap on the track.')
end

function orderMenu()
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  ui.textColored('Order', DIM)
  for _, c in ipairs(ORDER_CHOICES) do
    if ui.menuItem(c[2], settings.order == c[1], keep) then setSetting('order', c[1]) end
    if ui.itemHovered() then orderTooltip() end
  end
  local auto = orderAutoText()
  if auto then ui.textColored('  now: ' .. auto, DIM) end
end

-- Driver label of a window: initials, first name or full name (settings `initialsKey` and
-- `firstKey`; `useShort` takes the initials of at most 3 characters, for the relative window).
function driverLabel(row, initialsKey, firstKey, useShort)
  local meta = tower.meta[row.index] or {}
  if settings[initialsKey] then
    return useShort and (meta.short or meta.initials or row.name) or (meta.initials or row.name)
  end
  if settings[firstKey] then return meta.first or row.name end
  return row.name
end

-- Menu items for the names: full / first name / initials (two settings, one choice).
function nameMenu(initialsKey, firstKey)
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  if ui.menuItem('Full names', not settings[initialsKey] and not settings[firstKey], keep) then
    setSetting(initialsKey, false); setSetting(firstKey, false)
  end
  if ui.menuItem('First names', settings[firstKey] and not settings[initialsKey], keep) then
    setSetting(initialsKey, false); setSetting(firstKey, true)
  end
  if ui.itemHovered() then ui.setTooltip('Equal first names get the first letter of the surname (Philip S.).') end
  if ui.menuItem('Initials', settings[initialsKey], keep) then
    setSetting(initialsKey, true); setSetting(firstKey, false)
  end
end

-- Car of a row for the car column (`mode` 'full', 'short' or 'brand'), or nil.
function carLabel(row, mode)
  if mode ~= 'full' and mode ~= 'short' and mode ~= 'brand' then return nil end
  local meta = tower.meta[row.index] or {}
  if mode == 'short' then return meta.carShort or meta.carName end
  if mode == 'brand' then return meta.carBrand or meta.carName end
  return meta.carName
end

function carColumnOn(mode)
  return mode == 'full' or mode == 'short' or mode == 'brand'
end

-- Sample text for the width of a car column without auto size.
CAR_SAMPLES = { full = 'Trabant P 601 RS', short = 'P 601 RS', brand = 'Lamborghini' }

-- Gear as the game gives it (car.gear: -1 reverse, 0 neutral): R, N, 1, 2 ...; '-' when not known.
function fmtGear(gear)
  if type(gear) ~= 'number' then return '-' end
  if gear < 0 then return 'R' end
  if gear == 0 then return 'N' end
  return tostring(math.floor(gear))
end

-- Menu items for a car column: off / full name / short name.
CAR_CHOICES = { { 'off', 'Off' }, { 'full', 'Full name' }, { 'short', 'Short name' }, { 'brand', 'Brand' } }
function carMenu(key)
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  ui.textColored('Car', DIM)
  for _, c in ipairs(CAR_CHOICES) do
    if ui.menuItem(c[2] .. '##' .. key, settings[key] == c[1], keep) then setSetting(key, c[1]) end
    if c[1] == 'short' and ui.itemHovered() then
      ui.setTooltip('The car name without the brand, at most 14 characters (Trabant P 601 RS -> P 601 RS).')
    elseif c[1] == 'brand' and ui.itemHovered() then
      ui.setTooltip('Only the brand (Trabant, Ferrari, Alfa Romeo).')
    end
  end
end

-- The text cut to fit `w` pixels (ending in a dot when cut).
function fitText(text, w, measure)
  if not text or measure(text) <= w then return text end
  local chars = {}
  for c in text:gmatch('[%z\1-\127\194-\244][\128-\191]*') do chars[#chars + 1] = c end
  for n = #chars - 1, 1, -1 do
    local t = table.concat(chars, '', 1, n) .. '.'
    if measure(t) <= w then return t end
  end
  return ''
end

end
