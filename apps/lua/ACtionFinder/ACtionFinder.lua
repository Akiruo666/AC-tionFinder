-- AC-tionFinder: in-game app for replays and live races (see README.md, docs/SPEC.md and
-- docs/SETTINGS.md). Three windows: the main window, the tower and the relative window.
--
-- The code is split over the modules below. They all run in one shared environment (`App`,
-- falling back to the normal globals): a name defined at the top of one module is visible in
-- the others, so the windows share one calculation of the race and one set of settings. The
-- order matters only for code that runs while loading (tables, settings); functions look
-- names up when they are called.

local MODULES = {
  'src/app/core',          -- shared libraries and helpers
  'src/app/settings',      -- settings (docs/SETTINGS.md)
  'src/app/common',        -- colours of close cars, replay state, following a car
  'src/app/race',          -- classification, lap counting, timing gaps, trends, pit stops
  'src/app/replay',        -- jumping in the replay, the replay file, laps and lap times
  'src/app/actionsjob',    -- overtakes, battles and stunts of the replay (src/actions.lua)
  'src/app/cars',          -- names, initials, livery per car; hiding for screenshots
  'src/app/sectors',       -- current lap and sector times, F1 colours
  'src/app/update',        -- script.update
  'src/ui/draw',           -- tyres, trend arrows, sector label, shared menu items
  'src/windows/main',      -- main window
  'src/windows/actions',   -- main window: the tab Actions (overtakes, battles, stunts)
  'src/ui/window',         -- background, text size, auto size
  'src/ui/controls',       -- building blocks of the settings windows (tabs, one-line choices)
  'src/windows/tower',     -- tower window
  'src/windows/relative',  -- relative window
}

-- Falls back to the environment this file runs in (CSP may give an app its own environment
-- with `ac`, `ui`, `script` ...), or the normal globals.
local base = (type(getfenv) == 'function' and getfenv(1)) or _G
local App = setmetatable({}, { __index = base })
local problem = nil

if type(setfenv) ~= 'function' then
  problem = 'AC-tionFinder cannot start: this CSP version has no setfenv (needed to load the app\'s modules).'
else
  for _, name in ipairs(MODULES) do
    local ok, init = pcall(require, name)
    if not ok or type(init) ~= 'function' then
      problem = 'AC-tionFinder cannot load ' .. name .. '.lua: ' .. tostring(init)
      break
    end
    local okInit, err = pcall(init, App)
    if not okInit then
      problem = 'AC-tionFinder: error while loading ' .. name .. '.lua: ' .. tostring(err)
      break
    end
  end
end

-- (for the tests outside the game: the shared environment)
script._app = App

if problem then
  local function showProblem()
    ui.textWrapped(problem)
  end
  script.windowMain = showProblem
  script.windowTower = showProblem
  script.windowRelative = showProblem
  script.windowTowerSettings = showProblem
  script.windowRelativeSettings = showProblem
  script.update = nil
end
