-- AC-tionFinder: Colours of close cars, replay state, following a car.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-------------------------------------------------------------------------------- colours (SPEC 5.4)

LEVELS = {
  red = { strong = hex('#e53935'), light = hex('#ffcdd2') },
  orange = { strong = hex('#fb8c00'), light = hex('#ffe0b2') },
  yellow = { strong = hex('#fdd835'), light = hex('#fff9c4') },
  grey = { strong = hex('#9e9e9e'), light = hex('#eeeeee') },
}
DARK_TEXT = rgbm(0.08, 0.08, 0.08, 1)
WHITE = rgbm(1, 1, 1, 1)
DIM = rgbm(0.65, 0.65, 0.65, 1)
WARN = rgbm(1, 0.65, 0.25, 1)
GOOD = rgbm(0.45, 0.85, 0.45, 1)

SIDE_BY_SIDE_M = 4

-- Coloured text that wraps at the window edge (for long messages).
function textWrappedColored(text, colour)
  ui.pushStyleColor(ui.StyleColor.Text, colour)
  ui.textWrapped(text)
  ui.popStyleColor()
end

function gapLevel(gapS, gapM)
  if gapM ~= nil and math.abs(gapM) < SIDE_BY_SIDE_M then return LEVELS.red end
  if gapS == nil then return nil end
  if gapS < 0.2 then return LEVELS.red end
  if gapS < 0.5 then return LEVELS.orange end
  if gapS <= settings.closeS then return LEVELS.yellow end
  if gapS <= settings.battleS then return LEVELS.grey end
  return nil
end

-------------------------------------------------------------------------------- replay state

function replayActive()
  return field(sim, 'isReplayActive') and true or false
end

function frameMs()
  local ms = field(sim, 'replayFrameMs')
  if type(ms) == 'number' and ms > 0 then return ms end
  return nil
end

-- Time in the replay in seconds, or nil when this CSP version does not tell.
function replayTime()
  local frame, ms = field(sim, 'replayCurrentFrame'), frameMs()
  if type(frame) == 'number' and ms then return frame * ms / 1000 end
  local t = field(sim, 'replayCurrentTime')
  if type(t) == 'number' then return t end
  return nil
end

function replayDuration()
  local frames, ms = field(sim, 'replayFrames'), frameMs()
  if type(frames) == 'number' and ms then return frames * ms / 1000 end
  return nil
end

notice = nil   -- last message about something that went wrong, shown on top

-------------------------------------------------------------------------------- focus

function focusCar(index)
  if not hasFunction(ac, 'focusCar') then
    notice = 'This CSP version has no ac.focusCar, so the app cannot follow a car (' .. cspVersion() .. ').'
    return false
  end
  local ok, err = pcall(ac.focusCar, index)
  if not ok then
    notice = 'ac.focusCar failed: ' .. tostring(err)
    return false
  end
  return true
end

function focusedCar()
  local f = field(sim, 'focusedCar')
  if type(f) == 'number' and f >= 0 then return f end
  return nil
end

function driverName(index)
  if hasFunction(ac, 'getDriverName') then
    local ok, name = pcall(ac.getDriverName, index)
    if ok and name and name ~= '' then return name end
  end
  return 'Car ' .. tostring(index + 1)
end

end
