-- AC-tionFinder: All settings and keeping them between sessions (docs/SETTINGS.md).
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-------------------------------------------------------------------------------- settings

settings = {
  closeS = 1.0,      -- gap that counts as a real fight (yellow up to here)
  battleS = 2.0,     -- still in battle (grey up to here)
  feet = false,      -- distances in feet instead of metres
  order = 'auto',    -- classification order of the main window and the tower: 'auto' (best lap in
                     -- practice and qualifying, on track in a race), 'track' or 'best' (best lap)
  towerInitials = false,  -- tower: initials instead of full names
  towerFirstName = false, -- tower: first names (when not initials)
  towerCar = 'off',       -- tower: car column 'off', 'full' or 'short' (without the brand)
  relCar = 'off',         -- relative: car column, as the tower
  clsCar = 'off',         -- main window: car column, as the tower ('brand': only the brand)
  clsGear = false,        -- main window: gear column
  towerGear = false,      -- tower: gear column
  -- tower styles (0.38): 'tower' (all cars) or 'positions' (the cars around one car); each
  -- style has its own column list: "id:1,id:0,..." in the order shown (see TOWER_COLUMNS)
  towerStyle = 'tower',
  towerCols = '',         -- '' = not made yet: made from the separate settings of before 0.38
  posCols = '',
  towerGapTo = 'above',   -- interval of the tower style: 'above' (car above) or 'followed'
  posGapTo = 'followed',  -- the same for the positions style
  posAround = 'followed', -- positions: around the 'followed' car or 'mine' (the player's car)
  posAhead = 3,           -- positions: cars ahead and behind
  posBehind = 3,
  posLeader = true,       -- positions: the leader always on top
  relBlueFlash = true,    -- relative: the blue bar flashes when the lapping car is close (0.39)
  relBlueFlashS = 1.0,    -- ... closer than this many seconds
  relFade = true,         -- relative: CSP fades the title bar and background when not used (0.40)
  relRowBg = 50,          -- relative: dark background behind rows without a colour, opacity in % (0.41)
  relHeader = false,      -- relative: a title line with the column names on top (0.42)
  -- main window, tab Actions (0.43): which list, order and filters
  actList = 'overtakes',  -- 'overtakes', 'battles' or 'stunts'
  actSort = 'time',       -- 'time' or 'score'
  actMinScore = 0,        -- hide entries with a lower score
  actFollowed = false,    -- only entries with the followed car
  actOvLapping = true, actOvOff = true, actOvContact = true, actOvStart = true,   -- overtakes shown
  actBtStart = true, actBtTrain = true, actBtDuel = true, actBtLapping = true,    -- battles shown
  actStJump = true, actStTwo = true, actStSide = true, actStRoof = true, actStAfterFinish = true,  -- stunts shown
  relFirstName = false,   -- relative: first names (when not initials)
  -- tower: header and extra columns (right click on the tower)
  towerHeader = true,
  towerLeaderGap = false,
  towerDistance = false,
  towerLap = false,
  towerLastLap = false,
  towerBestLap = false,
  towerSpeed = false,
  towerNumber = false,
  -- relative window (gear icon or right click)
  relAhead = 3,          -- cars shown ahead of the followed car (1..5)
  relBehind = 3,         -- cars shown behind it (1..5)
  relPosition = false,   -- race position (P4)
  relIcon = true,        -- livery icon
  relInitials = false,   -- initials (at most 3 characters) instead of full names
  relTime = true,
  relDistance = true,
  relBgOpacity = -1,     -- background opacity in % (0..100); -1: CSP's default background
  relGapNext = false,    -- gaps between neighbouring cars instead of to the followed car
  relHidePit = false,    -- leave out cars in the pit lane: only cars that are driving
  relCloseColours = 'near', -- yellow/orange/red rows: 'near' (only the cars right ahead of and
                            -- behind the followed car), 'all' or 'off'
  towerBgOpacity = -1,   -- tower background opacity, like relBgOpacity
  towerFont = 14,        -- font size of the tower (8..32)
  towerAutoSize = true,  -- the tower window takes the size of its content
  relFont = 14,          -- font size of the relative window
  relAutoSize = true,    -- the relative window takes the size of its content
  relClickFollow = true, -- a click on a row of the relative window follows that car
  -- tyre compound per car: 'icon' (coloured ring with the letter), 'letter' or 'off'
  clsTyres = 'icon',     -- main window
  towerTyres = 'icon',
  relTyres = 'icon',
  -- time gaps: 'timing' (how long ago the car ahead was at this spot) or 'estimate'
  -- (distance / speed of the car behind, the method up to version 0.15)
  gapMethod = 'timing',
  -- trend arrows (gaining / losing on the car ahead, updated at every sector line)
  clsTrend = true,
  towerTrend = true,
  relTrend = true,
  -- pit stops and laps on the current tyres
  clsPitInfo = true,     -- main window: columns Stops and Tyre laps
  towerPitStops = false, -- tower: extra columns (right click / gear)
  towerTyreAge = false,
  relPitStops = false,   -- relative window
  relTyreAge = false,
  -- after a sector line the gap shows the change since the previous one for a few seconds
  relSectorFlash = true,
  relFlashS = 3,
  towerSectorFlash = false,
  towerFlashS = 3,
  -- what the label shows: 'change' (since the previous sector line, e.g. -0.23) or 'gap'
  -- (the gap measured at the sector line, e.g. +1.42; the colour still shows the trend)
  relFlashShow = 'change',
  towerFlashShow = 'change',
  -- fuel in the tank and laps it lasts (coloured from 5 laps down)
  clsFuel = false,       -- main window: columns Fuel and Laps left
  towerFuel = false,     -- tower: extra columns
  towerFuelLaps = false,
  relFuel = false,       -- relative window
  relFuelLaps = false,
  -- current lap and sector times (sector count from the track), F1 colours
  towerCurrentLap = false, -- tower: extra columns
  towerSectors = false,
  clsSectors = false,    -- main window: columns Current and S1, S2 ...
  sectorColours = true,  -- purple / green / yellow (shared by the windows)
  sectorHoldS = 3,       -- after the line the previous lap's sectors stay this long (1..10 s)
}

STORED_KEYS = { 'feet', 'towerInitials', 'towerHeader', 'towerLeaderGap', 'towerDistance', 'towerLap',
  'towerLastLap', 'towerBestLap', 'towerSpeed', 'towerNumber', 'relAhead', 'relBehind', 'relPosition', 'relIcon',
  'relInitials', 'relTime', 'relDistance', 'relBgOpacity', 'relGapNext', 'towerBgOpacity', 'relHidePit', 'relCloseColours',
  'towerFont', 'towerAutoSize', 'relFont', 'relAutoSize',
  'relClickFollow', 'clsTyres', 'towerTyres', 'relTyres', 'gapMethod',
  'clsTrend', 'towerTrend', 'relTrend', 'clsPitInfo', 'towerPitStops', 'towerTyreAge', 'relPitStops', 'relTyreAge',
  'relSectorFlash', 'relFlashS', 'towerSectorFlash', 'towerFlashS',
  'relFlashShow', 'towerFlashShow', 'clsFuel', 'towerFuel', 'towerFuelLaps', 'relFuel', 'relFuelLaps',
  'towerCurrentLap', 'towerSectors', 'clsSectors', 'sectorColours', 'sectorHoldS', 'order',
  'towerFirstName', 'relFirstName', 'towerCar', 'relCar', 'clsCar', 'clsGear', 'towerGear',
  'towerStyle', 'towerCols', 'posCols', 'towerGapTo', 'posGapTo', 'posAround', 'posAhead', 'posBehind', 'posLeader',
  'relBlueFlash', 'relBlueFlashS', 'relFade', 'relRowBg', 'relHeader',
  'actList', 'actSort', 'actMinScore', 'actFollowed', 'actOvLapping', 'actOvOff', 'actOvContact', 'actOvStart',
  'actBtStart', 'actBtTrain', 'actBtDuel', 'actBtLapping', 'actStJump', 'actStTwo', 'actStSide', 'actStRoof',
  'actStAfterFinish' }

-- Settings kept between sessions (Documents\Assetto Corsa\cfg\extension\state\lua).
stored = nil
do
  local layout = {}
  for _, key in ipairs(STORED_KEYS) do layout[key] = settings[key] end
  local ok, s = pcall(ac.storage, layout)
  if ok and s ~= nil then
    stored = s
    for _, key in ipairs(STORED_KEYS) do
      pcall(function()
        local v = stored[key]
        if type(v) == type(settings[key]) then settings[key] = v end
      end)
    end
  end
end

function setSetting(key, value)
  settings[key] = value
  if stored then pcall(function() stored[key] = value end) end
end

function fmtDist(m)
  if m == nil then return '-' end
  if settings.feet then return string.format('%.0f ft', m * 3.28084) end
  return string.format('%.0f m', m)
end

end
