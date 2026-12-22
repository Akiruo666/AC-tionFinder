-- AC-tionFinder: Window helpers: background, text size (DirectWrite), auto size.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

-------------------------------------------------------------------------------- tower window

-- Window background: CSP's default, or dark with the chosen opacity. The window ID is the
-- ID in manifest.ini (CSP's own apps call ac.setWindowBackground('main', ...) the same way).
bgApplied = {}
function applyBackground(windowId, key)
  local v = settings[key]
  if bgApplied[windowId] == v then return end
  bgApplied[windowId] = v
  if not hasFunction(ac, 'setWindowBackground') then return end
  if v < 0 then
    pcall(ac.setWindowBackground, windowId, nil)
  else
    pcall(ac.setWindowBackground, windowId, rgbm(0.06, 0.06, 0.06, v / 100))
  end
end

function backgroundSetting(key)
  ui.text('Background')
  if not hasFunction(ac, 'setWindowBackground') then
    ui.textColored('This CSP version has no ac.setWindowBackground.', WARN)
    return
  end
  local current = settings[key] < 0 and 60 or settings[key]
  ui.setNextItemWidth(150)
  local value, changed = ui.slider('##' .. key, current, 0, 100,
    settings[key] < 0 and 'CSP default' or 'Opacity %.0f%%')
  if changed then setSetting(key, math.floor(value + 0.5)) end
  ui.sameLine()
  if ui.button('Default##' .. key) then setSetting(key, -1) end
end

-------------------------------------------------------------------------------- text size, window size

-- The tower and the relative window draw their text with DirectWrite, which takes any
-- font size (ui.dwriteDrawText); without it, the normal UI font (one fixed size) is used.
DWRITE = hasFunction(ui, 'dwriteDrawText') and hasFunction(ui, 'measureDWriteText')
widthCache, widthCacheCount, heightCache = {}, 0, {}

function textW(text, size)
  if not DWRITE then return ui.measureText(text).x end
  local key = size .. '|' .. text
  local w = widthCache[key]
  if not w then
    local ok, v = pcall(ui.measureDWriteText, text, size)
    w = (ok and v) and v.x or ui.measureText(text).x
    if widthCacheCount > 4000 then widthCache, widthCacheCount = {}, 0 end
    widthCache[key], widthCacheCount = w, widthCacheCount + 1
  end
  return w
end

function textH(size)
  if not DWRITE then return ui.textLineHeight() end
  local hgt = heightCache[size]
  if not hgt then
    local ok, v = pcall(ui.measureDWriteText, 'Ag', size)
    hgt = (ok and v) and v.y or ui.textLineHeight()
    heightCache[size] = hgt
  end
  return hgt
end

function textAt(text, x, y, colour, size)
  if DWRITE then
    ui.dwriteDrawText(text, size, vec2(x, y), colour)
  else
    ui.setCursor(vec2(x, y))
    ui.textColored(text, colour)
  end
end

-- Runs a window function with the DirectWrite font set (Segoe UI), and always pops it.
function withFont(draw)
  return function(dt)
    -- checked again while drawing: some CSP versions may offer the functions only later
    if not DWRITE then DWRITE = hasFunction(ui, 'dwriteDrawText') and hasFunction(ui, 'measureDWriteText') end
    if not DWRITE then return draw(dt) end
    ui.pushDWriteFont('Segoe UI')
    local ok, err = pcall(draw, dt)
    ui.popDWriteFont()
    if not ok then error(err, 0) end
  end
end

function fontSetting(key)
  ui.text('Font size')
  ui.sameLine(110)
  if ui.button('<##' .. key, vec2(22, 0)) then setSetting(key, math.max(8, settings[key] - 1)) end
  ui.sameLine()
  ui.text(tostring(settings[key]))
  ui.sameLine()
  if ui.button('>##' .. key, vec2(22, 0)) then setSetting(key, math.min(32, settings[key] + 1)) end
  if not DWRITE then ui.textColored('This CSP version cannot change the font size.', WARN) end
end

function autoSizeSetting(key)
  local keep = ui.SelectableFlags and ui.SelectableFlags.DontClosePopups or nil
  if ui.menuItem('Auto size', settings[key], keep) then setSetting(key, not settings[key]) end
  if ui.itemHovered() then
    ui.setTooltip('On: the window takes the size of what it shows.\nOff: drag the window to the size you want.')
  end
end

-- Window size: with auto size the window gets exactly the size of its content
-- (ac.setWindowSizeConstraints with the same minimum and maximum); without, the user drags
-- it. The space around the content (title bar, padding) is the window size minus the
-- available space at the start of the window function; the smallest value seen is kept,
-- so a scroll bar that shows for a moment does not make the window grow.
sizeState, overheadMin = {}, {}

function windowOverhead(windowId)
  local ok, size = pcall(ui.windowSize)
  if not ok or not size then return nil end
  local o = vec2(size.x - ui.availableSpaceX(), size.y - ui.availableSpaceY())
  local m = overheadMin[windowId]
  if not m or o.x < m.x or o.y < m.y then
    m = vec2(m and math.min(m.x, o.x) or o.x, m and math.min(m.y, o.y) or o.y)
    overheadMin[windowId] = m
  end
  return m, size
end

function sizeWindow(windowId, auto, contentW, contentH, overhead, current)
  if not hasFunction(ac, 'setWindowSizeConstraints') then return end
  if auto and overhead and current then
    local target = vec2(math.ceil(contentW + overhead.x), math.ceil(contentH + overhead.y))
    if sizeState[windowId] ~= 'auto' or math.abs(target.x - current.x) > 1 or math.abs(target.y - current.y) > 1 then
      pcall(ac.setWindowSizeConstraints, windowId, target, target)
      sizeState[windowId] = 'auto'
    end
  elseif not auto and sizeState[windowId] ~= 'free' then
    pcall(ac.setWindowSizeConstraints, windowId, vec2(80, 40), vec2(4000, 4000))
    sizeState[windowId] = 'free'
  end
end

end
