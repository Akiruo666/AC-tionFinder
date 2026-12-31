-- AC-tionFinder: Building blocks of the settings windows (0.42): a choice on one line, a check
-- box, a counter and a slider, each with a tooltip; the settings windows put them in tabs.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-- Tooltip of the item just drawn.
function tip(text)
  if text and ui.itemHovered() then ui.setTooltip(text) end
end

-- A heading inside a tab.
function heading(text)
  ui.textColored(text, DIM)
end

-- A choice on one line: label, then a radio button per choice { value, text, tooltip }.
-- `get` / `set` (optional) for choices that are not one setting (e.g. names: two settings).
function choiceRow(label, key, choices, labelTip, get, set)
  ui.text(label)
  tip(labelTip)
  local current = get and get() or settings[key]
  for _, c in ipairs(choices) do
    ui.sameLine()
    if ui.radioButton(c[2] .. '##' .. key .. tostring(c[1]), current == c[1]) then
      if set then set(c[1]) else setSetting(key, c[1]) end
    end
    tip(c[3] or labelTip)
  end
end

-- A check box for an on/off setting.
function checkRow(label, key, tooltip, indent)
  if indent then ui.text('  '); ui.sameLine(0, 0) end
  if ui.checkbox(label .. '##' .. key, settings[key] == true) then setSetting(key, not settings[key]) end
  tip(tooltip)
end

-- A counter: label, `-`, the value, `+`.
function stepperRow(label, key, minV, maxV, step, format, tooltip, indent)
  ui.text((indent and '  ' or '') .. label)
  tip(tooltip)
  ui.sameLine(150)
  if ui.button('-##' .. key, vec2(22, 0)) then
    setSetting(key, math.max(minV, math.floor((settings[key] - step) / step + 0.5) * step))
  end
  tip(tooltip)
  ui.sameLine()
  ui.text(string.format(format or '%d', settings[key]))
  ui.sameLine()
  if ui.button('+##' .. key, vec2(22, 0)) then
    setSetting(key, math.min(maxV, math.floor((settings[key] + step) / step + 0.5) * step))
  end
  tip(tooltip)
end

-- A slider 0..100 % (0 shows `zeroText`).
function sliderRow(label, key, zeroText, tooltip)
  ui.text(label)
  tip(tooltip)
  ui.sameLine(150)
  ui.setNextItemWidth(150)
  local v, changed = ui.slider('##' .. key, settings[key], 0, 100, settings[key] == 0 and (zeroText or '0') or '%.0f%%')
  if changed then setSetting(key, math.floor(v + 0.5)) end
  tip(tooltip)
end

-- Where the settings shared by all windows are.
function sharedNote(what)
  ui.textColored((what or 'Order, time gaps, sector colours and metres / feet') .. ': main window, tab Settings.', DIM)
end

-- The three name choices as one row (two settings: initials, first names).
function nameRow(initialsKey, firstKey, shortInitials)
  choiceRow('Names', initialsKey .. 'Names', {
    { 'full', 'Full', 'The full name of the driver.' },
    { 'first', 'First', 'The first name (Pieter van den Broek -> Pieter); equal first names get the first letter\n'
      .. 'of the surname (Philip S., Philip V.).' },
    { 'initials', 'Initials', shortInitials and 'Initials, at most 3 characters (PVD), to keep the window small.'
      or 'First letter of every word (Pieter van den Broek -> PVDB); one word: its first three letters.' },
  }, 'How the drivers are named.', function()
    if settings[initialsKey] then return 'initials' end
    if settings[firstKey] then return 'first' end
    return 'full'
  end, function(v)
    setSetting(initialsKey, v == 'initials')
    setSetting(firstKey, v == 'first')
  end)
end

-- The car choice as one row ('off' optional).
function carRow(key, withOff)
  local choices = {}
  for _, c in ipairs(CAR_CHOICES) do
    if withOff or c[1] ~= 'off' then
      local t = (c[1] == 'full' and 'The car name from its ui_car.json (Trabant P 601 RS).')
        or (c[1] == 'short' and 'The car name without the brand, at most 14 characters (P 601 RS).')
        or (c[1] == 'brand' and 'Only the brand (Trabant, Ferrari, Alfa Romeo).') or 'No car column.'
      choices[#choices + 1] = { c[1], c[1] == 'full' and 'Full' or c[1] == 'short' and 'Short' or c[2], t }
    end
  end
  choiceRow('Car', key, choices, 'What the car column shows.')
end

-- Order of the classification as one row, with what Automatic chose now.
function orderRow()
  choiceRow('Order', 'order', {
    { 'auto', 'Automatic', 'By best lap in practice, qualifying, hotlap and time attack; on track in a race.\n'
      .. 'Replays: the session type comes from the letter in the file name (R, Q, P), or for a renamed\n'
      .. 'file from the start (in a race nearly the whole field starts at once).' },
    { 'track', 'On track', 'The order in which the cars drive now (laps + position in the lap).' },
    { 'best', 'Best lap', 'Ordered by best lap, with the difference in best lap instead of the gap on the track.' },
  }, 'Order of the main window and the tower (shared).')
  local auto = orderAutoText()
  if auto then ui.textColored('  now: ' .. auto, DIM) end
end

-- Time gap method as one row.
function gapMethodRow()
  choiceRow('Time gaps', 'gapMethod', {
    { 'timing', 'Timing', 'How long ago the car ahead was at the spot where this car is now, like race timing.\n'
      .. 'In replays from the replay file (exact, also after a jump); live from the last minutes of driving.' },
    { 'estimate', 'Estimate', 'Distance / speed of the car behind (the method up to version 0.15); reacts to\n'
      .. 'braking and accelerating.' },
  }, 'How the time between two cars is measured (shared by all windows).')
end

-- Sector label settings (shown instead of the gap after a sector line).
function flashRows(onKey, secondsKey, showKey)
  checkRow('Show the sector change', onKey, 'After a sector line a green (good for the driver) or red (bad) label\n'
    .. 'replaces the gap for a few seconds.')
  if settings[onKey] then
    ui.text('  '); ui.sameLine(0, 0)
    choiceRow('Label', showKey, {
      { 'change', 'The change', 'How much the gap changed since the previous sector line (-0.23).' },
      { 'gap', 'The gap at the line', 'The gap measured at the sector line, like F1 at a timing loop (+1.42).' },
    }, 'What the label shows.')
    stepperRow('for', secondsKey, 1, 10, 1, '%d s', 'How long the label stays.', true)
  end
end

-- Sector colours and how long the previous lap stays (shared by the main window and the tower).
function sectorRows()
  checkRow('Sector colours (purple / green / yellow)', 'sectorColours', 'Purple: fastest of all so far in that sector.\n'
    .. 'Green: the driver\'s own best. Yellow: slower than his own best. Decided when the sector is done.')
  stepperRow('Previous lap stays', 'sectorHoldS', 1, 10, 1, '%d s', 'After the finish line the sector times of the lap\n'
    .. 'just finished stay this long before the new lap starts empty.')
end

end
