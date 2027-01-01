-- AC-tionFinder: The tab Actions of the main window (0.43): overtakes, battles and stunts of the
-- replay, filtered and sorted; a click jumps to the moment and follows the car.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

ACTION_LEAD_S = 3          -- a click jumps this long before the moment, to see it coming
STUNT_NAMES = { jump = 'Jump', ['two wheels'] = 'Two wheels', side = 'On its side', roof = 'On its roof' }
BATTLE_NAMES = { start = 'Start', train = 'Train', duel = 'Duel' }

local function clockText(seconds)
  if not seconds then return '-' end
  local m = math.floor(seconds / 60)
  return string.format('%d:%04.1f', m, seconds - 60 * m)
end

local function nameOf(i)
  local meta = tower.meta[i] or {}
  return meta.name or driverName(i) or ('#' .. tostring(i + 1))
end

local function hasCar(entry, car)
  if car == nil then return true end
  if entry.over then return entry.over == car or entry.passed == car end
  if entry.car then return entry.car == car end
  for _, c in ipairs(entry.cars or {}) do if c == car then return true end end
  return false
end

-- The entries of the chosen list that pass the filters, in the chosen order.
function filteredActions(list)
  local r = actionsData.result
  if not r then return {}, 0 end
  local src = r[list] or {}
  local car = settings.actFollowed and focusedCar() or nil
  local out = {}
  for _, e in ipairs(src) do
    local keep = (e.score or 0) >= settings.actMinScore and hasCar(e, car)
    if keep and list == 'overtakes' then
      keep = (settings.actOvLapping or not e.lapping) and (settings.actOvOff or not (e.overOff or e.passedOff))
        and (settings.actOvContact or not e.contact) and (settings.actOvStart or not e.start)
    elseif keep and list == 'battles' then
      keep = ((e.kind == 'start' and settings.actBtStart) or (e.kind == 'train' and settings.actBtTrain)
        or (e.kind == 'duel' and settings.actBtDuel)) and (settings.actBtLapping or not e.lapping)
    elseif keep and list == 'stunts' then
      keep = ((e.kind == 'jump' and settings.actStJump) or (e.kind == 'two wheels' and settings.actStTwo)
        or (e.kind == 'side' and settings.actStSide) or (e.kind == 'roof' and settings.actStRoof))
      local after = false
      for _, f in ipairs(e.flags or {}) do if f == 'after the finish' then after = true end end
      keep = keep and (settings.actStAfterFinish or not after)
    end
    if keep then out[#out + 1] = e end
  end
  if settings.actSort == 'score' then
    table.sort(out, function(p, q) return (p.score or 0) > (q.score or 0) end)
  end
  return out, #src
end

-- Jump to an entry: ACTION_LEAD_S before its best moment, following its main car.
function jumpToAction(e, car)
  local k = e.bestSample or e.sample or e.k0 or 0
  local frame = math.max(0, (k * lapData.sampleS - ACTION_LEAD_S) / lapData.sampleS * lapData.step)
  jumpToFrame(frame, car)
end

local function rowTexts(list, e)
  if list == 'overtakes' then
    local what = nameOf(e.over) .. '  passes  ' .. nameOf(e.passed)
    local info = {}
    if e.position then info[#info + 1] = 'for P' .. e.position end
    if e.speedDiff then info[#info + 1] = string.format('%+.0f km/h', e.speedDiff) end
    return clockText(e.time), 'L' .. tostring(e.lap or '-'), what, table.concat(info, ', '), e.over
  elseif list == 'battles' then
    local names = {}
    for i, c in ipairs(e.cars) do
      if i > 4 then names[#names + 1] = '+' .. (#e.cars - 4) break end
      names[#names + 1] = nameOf(c)
    end
    local what = BATTLE_NAMES[e.kind] .. ': ' .. table.concat(names, e.kind == 'start' and ', ' or '  vs  ')
    local info = string.format('%.0f s, close %.0f s', e.endTime - e.time, e.closeS or 0)
    if e.sideS and e.sideS > 0 then info = info .. string.format(', side by side %.1f s', e.sideS) end
    if e.minGap then info = info .. string.format(', min %.2f s', e.minGap) end
    local lap = e.cars[1] and lapData.progress[e.cars[1]] and math.floor(lapData.progress[e.cars[1]][e.k0] or 0) + 1
    return clockText(e.time), lap and ('L' .. lap) or '-', what, info, e.cars[e.kind == 'start' and 1 or 2] or e.cars[1]
  else
    local what = (STUNT_NAMES[e.kind] or e.kind) .. ': ' .. nameOf(e.car)
    local info
    if e.kind == 'jump' then
      info = string.format('%.2f s in the air, %.0f m far, %.1f m high, %.0f km/h', e.airS, e.distance, e.height, e.speedKmh)
    elseif e.kind == 'two wheels' then
      info = string.format('%.1f s, leaning %d deg, %.0f km/h', e.duration, e.tiltDeg, e.speedKmh)
    else
      info = string.format('%.1f s, %d deg', e.duration, e.tiltDeg)
    end
    local prog = lapData.progress[e.car]
    local lap = prog and math.floor(prog[e.k0] or 0) + 1
    return clockText(e.time), lap and ('L' .. lap) or '-', what, info, e.car
  end
end

local LIST_TIPS = {
  overtakes = 'Every time one car gets past another on the track (3 m in front). Marked, not hidden: lapping,\n'
    .. 'a car off the track, contact, during the start. Score: side by side and close behind before the\n'
    .. 'pass, both braking hard, a counter attack, a pass for the lead or the top 3; minus the marks.',
  battles = 'Cars that drive close together (gap 1 s or less, goes on up to 2 s) for at least 5 s: duels of two\n'
    .. 'cars, trains of three or more, and the start until the field broke up. Score per minute: close\n'
    .. 'time, red moments (under 0.2 s) and side by side, plus 10 per pass.',
  stunts = 'Jumps (all four wheels in the air, 0.2 s or more), two wheels (both wheels of one side up, leaning\n'
    .. '15 degrees or more, 0.5 s), on its side (70 degrees) and on its roof (135 degrees).\n'
    .. 'Jumps and two wheels need the wheel load: not in replays of the new format.',
}

function drawActions()
  if not replayActive() then
    ui.textColored('Start a replay: the overtakes, battles and stunts are found in the replay file.', DIM)
    return
  end
  if lapData.state ~= 'ready' then
    ui.textColored('First the laps are read from the replay file (tab Classification shows the progress).', DIM)
    return
  end
  if actionsData.state == 'computing' then
    ui.textColored(string.format('Finding overtakes, battles and stunts ... %.0f %%', actionsData.percent), DIM)
    return
  elseif actionsData.state == 'failed' then
    textWrappedColored(actionsData.message or 'Finding the actions failed.', WARN)
    return
  elseif actionsData.state ~= 'ready' then
    ui.textColored('Not started.', DIM)
    return
  end
  local r = actionsData.result
  choiceRow('List', 'actList', {
    { 'overtakes', string.format('Overtakes (%d)', #r.overtakes), LIST_TIPS.overtakes },
    { 'battles', string.format('Battles (%d)', #r.battles), LIST_TIPS.battles },
    { 'stunts', string.format('Stunts (%d)', #r.stunts), LIST_TIPS.stunts },
  }, 'Which list is shown.')
  local list = settings.actList
  ui.sameLine(0, 30)
  choiceRow('Order', 'actSort', {
    { 'time', 'Time', 'In the order they happened.' },
    { 'score', 'Score', 'The best ones first (the score of each list is explained on its name).' },
  }, 'Order of the list.')
  ui.sameLine(0, 30)
  checkRow('Only the followed car', 'actFollowed', 'Only entries in which the car the camera follows takes part.')
  -- filters of this list
  ui.text('Show')
  if list == 'overtakes' then
    ui.sameLine(); checkRow('Lapping', 'actOvLapping', 'Passes where one car is a lap or more behind the other.')
    ui.sameLine(); checkRow('Off track', 'actOvOff', 'Passes where a car had all four wheels off the track.')
    ui.sameLine(); checkRow('Contact', 'actOvContact', 'Passes with a sudden speed loss without braking (a hit).')
    ui.sameLine(); checkRow('During the start', 'actOvStart', 'Passes before the field broke up after the start.')
  elseif list == 'battles' then
    ui.sameLine(); checkRow('Start', 'actBtStart', 'The start, until the field broke up.')
    ui.sameLine(); checkRow('Trains', 'actBtTrain', 'Three or more cars linked by running duels.')
    ui.sameLine(); checkRow('Duels', 'actBtDuel', 'Two cars.')
    ui.sameLine(); checkRow('Lapping', 'actBtLapping', 'Battles with a lapped car.')
  else
    ui.sameLine(); checkRow('Jumps', 'actStJump', 'All four wheels in the air for 0.2 s or more.')
    ui.sameLine(); checkRow('Two wheels', 'actStTwo', 'Both wheels of one side in the air, leaning over, 0.5 s or more.')
    ui.sameLine(); checkRow('On its side', 'actStSide', 'Leaning over 70 degrees or more for 0.5 s.')
    ui.sameLine(); checkRow('On its roof', 'actStRoof', 'Leaning over 135 degrees or more.')
    ui.sameLine(); checkRow('After the finish', 'actStAfterFinish', 'Stunts on the cool-down lap (half the score).')
  end
  ui.sameLine(0, 30)
  sliderRow('Min score', 'actMinScore', 'All', 'Hide entries with a lower score.')
  if list == 'stunts' and actionsData.noWheelLoad then
    ui.textColored('This replay has no wheel load (new format): no jumps or two wheels, only on its side / roof.', DIM)
  end
  local shown, total = filteredActions(list)
  ui.textColored(string.format('%d of %d shown. Click a row: jump to %d s before the moment and follow the car.', #shown,
    total, ACTION_LEAD_S), DIM)
  ui.separator()
  local cols = { 0, 70, 115, 430 }
  local start = ui.getCursor()
  for i, t in ipairs({ 'Time', 'Lap', list == 'overtakes' and 'Pass' or list == 'battles' and 'Battle' or 'Stunt', 'Details' }) do
    ui.setCursor(vec2(start.x + cols[i], start.y))
    ui.textColored(t, DIM)
  end
  ui.setCursor(vec2(start.x + ui.availableSpaceX() - 48, start.y))
  ui.textColored('Score', DIM)
  ui.childWindow('##actionList', vec2(0, ui.availableSpaceY()), false, function()
    local width = ui.availableSpaceX()
    local h = ui.textLineHeightWithSpacing()
    for n, e in ipairs(shown) do
      local p = ui.getCursor()
      local t, lap, what, info, car = rowTexts(list, e)
      local colour = e.clean == false and DIM or WHITE
      local notes = table.concat(e.flags or {}, ', ')
      local cells = { t, lap, what, info .. (notes ~= '' and ('   [' .. notes .. ']') or '') }
      for i, c in ipairs(cells) do
        ui.setCursor(vec2(p.x + cols[i], p.y))
        ui.textColored(c, colour)
      end
      local right = string.format('%.0f', e.score or 0)
      ui.setCursor(vec2(p.x + width - 40, p.y))
      ui.textColored(right, colour)
      ui.setCursor(p)
      if ui.invisibleButton('##act' .. list .. n, vec2(width, h)) then jumpToAction(e, car) end
      if ui.itemHovered() then
        ui.drawRect(p, vec2(p.x + width, p.y + h), WHITE)
        ui.setTooltip('Jump to ' .. clockText(math.max(0, (e.bestSample or e.sample or e.k0) * lapData.sampleS - ACTION_LEAD_S))
          .. ' and follow ' .. nameOf(car) .. '.\nScore ' .. right .. (notes ~= '' and ('\n' .. notes) or ''))
      end
    end
    if #shown == 0 then ui.textColored('Nothing to show with these filters.', DIM) end
  end)
end

end
