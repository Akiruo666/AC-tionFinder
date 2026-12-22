-- The check whether a CSP API call exists (hasFunction in src/app/core.lua): CSP binds many
-- calls straight to C code (type 'cdata'); CSP 0.3.2 reported them as missing.
--   luajit tests/test_api_check.lua
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path
local ffi = require('ffi')
ac = { getSim = function() return {} end }          -- what core.lua needs while loading
local App = setmetatable({}, { __index = _G })
require('src/app/core')(App)

local callable = setmetatable({}, { __call = function() end })
local api = {
  plain = function() end,
  cfunc = ffi.cast('void (*)(void)', 0),          -- a C function pointer: type 'cdata'
  callableTable = callable,
  number = 5,
}
local cases = {
  { 'plain Lua function', 'plain', true },
  { 'C function (cdata)', 'cfunc', true },
  { 'callable table', 'callableTable', true },
  { 'missing', 'nothing', false },
  { 'not callable (number)', 'number', false },
}
local failures = 0
for _, c in ipairs(cases) do
  local got = App.hasFunction(api, c[2])
  local ok = got == c[3]
  if not ok then failures = failures + 1 end
  print(string.format('%-25s kind %-9s -> %-5s %s', c[1], App.apiKind(api, c[2]), tostring(got), ok and 'OK' or 'WRONG'))
end
local nilOk = App.hasFunction(nil, 'x') == false
if not nilOk then failures = failures + 1 end
print(string.format('%-25s -> false %s', 'no table at all', nilOk and 'OK' or 'WRONG'))
print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
