-- AC-tionFinder: Shared libraries and small helpers.
-- Part of the app split over several files (version 0.24); all parts share one
-- environment, set up in ACtionFinder.lua: names defined at the top of one part are
-- visible in the others. Load order: see MODULES in ACtionFinder.lua.

return function(App)
setfenv(1, App)

ffi = require('ffi')
sim = ac.getSim()

okReplayFile, ReplayFile = pcall(require, 'src/replayfile')
if not okReplayFile then ReplayFile = nil end
okNames, Names = pcall(require, 'src/names')
if not okNames then Names = nil end
okTiming, Timing = pcall(require, 'src/timing')
if not okTiming then Timing = nil end
okActions, Actions = pcall(require, 'src/actions')
if not okActions then ActionsError, Actions = Actions, nil end
okSectorCalc, SectorCalc = pcall(require, 'src/sectorcalc')
if not okSectorCalc then SectorCalc = nil end

-------------------------------------------------------------------------------- helpers

-- Reads a field without failing when this CSP version does not have it.
function field(obj, name)
  if obj == nil then return nil end
  local ok, value = pcall(function() return obj[name] end)
  if ok then return value end
  return nil
end

-- True when `tbl[name]` can be called. CSP binds many API calls straight to C code (LuaJIT
-- FFI): those are of type 'cdata', not 'function' (CSP 0.3.2 reported ui.dwriteDrawText and
-- ac.setWindowBackground as missing with a check on 'function' only). Callable tables and
-- userdata (a __call metamethod) count too.
function hasFunction(tbl, name)
  if tbl == nil then return false end
  local ok, v = pcall(function() return tbl[name] end)
  local t = type(v)                    -- (not `v == nil`: a NULL cdata pointer equals nil)
  if not ok or t == 'nil' then return false end
  if t == 'function' or t == 'cdata' then return true end
  if t == 'table' or t == 'userdata' then
    local okMt, mt = pcall(getmetatable, v)
    return okMt and type(mt) == 'table' and mt.__call ~= nil
  end
  return false
end

-- What kind of value an API name is ('function', 'cdata', 'nil' ...), for the CSP check tab.
function apiKind(tbl, name)
  if tbl == nil then return 'nil' end
  local ok, v = pcall(function() return tbl[name] end)
  if not ok then return 'error' end
  return type(v)
end

function cspVersion()
  local v = hasFunction(ac, 'getPatchVersion') and select(2, pcall(ac.getPatchVersion)) or nil
  local code = hasFunction(ac, 'getPatchVersionCode') and select(2, pcall(ac.getPatchVersionCode)) or nil
  return string.format('CSP %s (build %s)', tostring(v or '?'), tostring(code or '?'))
end

function clock()
  if hasFunction(os, 'preciseClock') then return os.preciseClock() end
  return os.clock()
end

function hex(h, alpha)
  local r, g, b = h:match('#(%x%x)(%x%x)(%x%x)')
  return rgbm(tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255, alpha or 1)
end

function fileName(path)
  return path and (path:match('([^/\\]+)$') or path) or ''
end

-- 75.3 -> "1:15.3", 8.25 -> "8.3"
function fmtTime(s)
  if s == nil then return '-' end
  local neg = s < 0
  s = math.abs(s)
  local m = math.floor(s / 60)
  local text = m > 0 and string.format('%d:%04.1f', m, s - m * 60) or string.format('%.1f', s)
  return (neg and '-' or '') .. text
end

-- Gap in seconds: "+0.42", "+12.3", "+1:02.3"
function fmtGap(s)
  if s == nil then return '-' end
  if s < 10 then return string.format('+%.2f', s) end
  if s < 60 then return string.format('+%.1f', s) end
  return '+' .. fmtTime(s)
end

function fmtLaps(n)
  return n == 1 and '+1 lap' or string.format('+%d laps', n)
end

end
