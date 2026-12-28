-- AC-tionFinder: Per car: names, initials, livery icon; hiding the tower for screenshots.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-------------------------------------------------------------------------------- tower data

-- Per car: label (full name or initials) and livery icon. Refreshed every 2 s, because
-- online a car slot can get another driver or skin.
tower = { meta = {}, refreshed = -100, shotHidden = false, windowId = 'tower', windowResult = nil }
CARS_DIR = ac.getFolder(ac.FolderID.ContentCars) or ''

function safeCall(fn, ...)
  if type(fn) ~= 'function' then return nil end
  local ok, value = pcall(fn, ...)
  if ok then return value end
  return nil
end

-- The skin's livery.png; if that file is not there, CSP's own livery icon of the car.
function liveryImage(index)
  local carId, skin = safeCall(ac.getCarID, index), safeCall(ac.getCarSkinID, index)
  if type(carId) == 'string' and type(skin) == 'string' and CARS_DIR ~= '' then
    local path = CARS_DIR .. '/' .. carId .. '/skins/' .. skin .. '/livery.png'
    if fileExists(path) then return path, carId .. '/' .. skin end
  end
  return 'car' .. index .. '::special::livery', tostring(carId) .. '/' .. tostring(skin)
end

function refreshTowerMeta()
  local count = field(sim, 'carsCount') or 0
  local drivers = {}
  for i = 0, count - 1 do drivers[i] = driverName(i) end
  local initials = Names and Names.uniqueInitials(drivers) or {}
  local short = Names and Names.uniqueInitials(drivers, 3) or {}
  local firsts = (Names and Names.uniqueFirstNames) and Names.uniqueFirstNames(drivers) or {}
  for i = 0, count - 1 do
    local m = tower.meta[i] or {}
    m.name = drivers[i]
    m.initials = initials[i] or drivers[i]
    m.short = short[i] or m.initials
    m.first = firsts[i] or drivers[i]
    -- the car: full name (from its ui_car.json) and short name (without the brand)
    local carName = safeCall(ac.getCarName, i)
    m.carName = type(carName) == 'string' and carName ~= '' and carName or safeCall(ac.getCarID, i)
    local brand = safeCall(ac.getCarBrand, i)
    m.carShort = (Names and Names.shortCarName) and Names.shortCarName(m.carName, brand) or m.carName
    -- the brand alone (else the first word of the car name)
    m.carBrand = (type(brand) == 'string' and brand ~= '') and brand
      or (type(m.carName) == 'string' and m.carName:match('^%S+')) or m.carName
    m.number = safeCall(ac.getDriverNumber, i)
    local key = tostring(safeCall(ac.getCarID, i)) .. '/' .. tostring(safeCall(ac.getCarSkinID, i))
    if m.skinKey ~= key then m.image, m.skinKey = liveryImage(i) end
    tower.meta[i] = m
  end
end

-- The tower hides itself while CSP makes a screenshot (photo mode): the window is
-- closed for the shot and opened again afterwards.
function hideTowerForScreenshot()
  local shooting = field(sim, 'isMakingScreenshot') == true
  if shooting and not tower.shotHidden then
    if hasFunction(ac, 'isWindowOpen') and hasFunction(ac, 'setWindowOpen') then
      local ok, open = pcall(ac.isWindowOpen, tower.windowId)
      if ok and open then
        local okClose, err = pcall(ac.setWindowOpen, tower.windowId, false)
        tower.windowResult = okClose and 'closed for a screenshot' or ('could not close: ' .. tostring(err))
        tower.shotHidden = okClose
      end
    end
  elseif not shooting and tower.shotHidden then
    pcall(ac.setWindowOpen, tower.windowId, true)
    tower.shotHidden = false
    tower.windowResult = 'opened again after the screenshot'
  end
end

function updateTower()
  hideTowerForScreenshot()
  local now = clock()
  if now - tower.refreshed >= 2 then
    tower.refreshed = now
    local ok, err = pcall(refreshTowerMeta)
    if not ok then notice = 'Tower: ' .. tostring(err) end
  end
end

end
