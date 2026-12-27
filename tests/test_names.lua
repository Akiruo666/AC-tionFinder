-- Checks the initials of the tower (src/names.lua).
--   luajit tests/test_names.lua
package.path = 'apps/lua/ACtionFinder/?.lua;' .. package.path
local Names = require('src/names')

local cases = {
  { 'Philip Stuyck', 'PS' },
  { 'Pieter van den Broek', 'PVDB' },
  { 'Renaud Kuppens - Bas Leinders', 'RK' },
  { 'Grimbor', 'GRI' },
  { 'Jack', 'JAC' },
  { 'YoungsterBen', 'YB' },
  { 'Si Woodc*ck', 'SW' },
  { 'Bernt Grøndal', 'BG' },
  { 'Petr Čížek', 'PČ' },
  { 'Jean-Pierre Dupont', 'JPD' },
  { '[TCR] Oscar Rottink', 'OR' },
  { 'Matthew Williams 77', 'MW' },
  { '', nil },
  { '1234', nil },
}
local failures = 0
for _, c in ipairs(cases) do
  local got = Names.initials(c[1])
  local ok = got == c[2]
  if not ok then failures = failures + 1 end
  print(string.format('%-32s -> %-6s %s', c[1], tostring(got), ok and 'OK' or ('WRONG, expected ' .. tostring(c[2]))))
end

local labels = Names.uniqueInitials({ [0] = 'Philip Stuyck', [3] = 'Peter Smith', [1] = 'Paul Simons', [2] = 'Jack', [5] = '' })
local expect = { [0] = 'PS', [1] = 'PS2', [2] = 'JAC', [3] = 'PS3', [5] = '#6' }
for i, v in pairs(expect) do
  local ok = labels[i] == v
  if not ok then failures = failures + 1 end
  print(string.format('unique car %d -> %-6s %s', i, tostring(labels[i]), ok and 'OK' or ('WRONG, expected ' .. v)))
end
local short = Names.uniqueInitials({ [0] = 'Pieter van den Broek', [1] = 'Paul van Dam', [2] = 'Grimbor' }, 3)
local expectShort = { [0] = 'PVD', [1] = 'PVD2', [2] = 'GRI' }
for i, v in pairs(expectShort) do
  local ok = short[i] == v
  if not ok then failures = failures + 1 end
  print(string.format('max 3 chars, car %d -> %-6s %s', i, tostring(short[i]), ok and 'OK' or ('WRONG, expected ' .. v)))
end
-- first names
local firstCases = {
  { 'Philip Stuyck', 'Philip' }, { 'Pieter van den Broek', 'Pieter' }, { 'Grimbor', 'Grimbor' },
  { 'stuart s', 'stuart' }, { '[TCR] Oscar Rottink', 'Oscar' }, { 'Renaud Kuppens - Bas Leinders', 'Renaud' },
  { 'Jean-Pierre Dupont', 'Jean-Pierre' }, { 'Bernt Grøndal', 'Bernt' }, { '', nil }, { '1234', nil },
}
for _, c in ipairs(firstCases) do
  local got = Names.firstName(c[1])
  local ok = got == c[2]
  if not ok then failures = failures + 1 end
  print(string.format('first name %-26s -> %-12s %s', c[1], tostring(got), ok and 'OK' or ('WRONG, expected ' .. tostring(c[2]))))
end
local firsts = Names.uniqueFirstNames({ [0] = 'Philip Stuyck', [1] = 'Philip Vandenberg', [2] = 'Philip Stone',
  [3] = 'Lars Mars', [4] = '' })
local wantFirst = { [0] = 'Philip S.', [1] = 'Philip V.', [2] = 'Philip S. 2', [3] = 'Lars', [4] = '#5' }
for i = 0, 4 do
  local ok = firsts[i] == wantFirst[i]
  if not ok then failures = failures + 1 end
  print(string.format('unique first name car %d -> %-12s %s', i, tostring(firsts[i]), ok and 'OK' or ('WRONG, expected ' .. wantFirst[i])))
end

-- short car names
local carCases = {
  { 'Trabant P 601 RS', 'Trabant', 'P 601 RS' }, { 'Ferrari F2004', 'Ferrari', 'F2004' },
  { 'Alfa Romeo Giulia Quadrifoglio', 'Alfa Romeo', 'Giulia Quadri.' }, { 'BMW M4 GT3', 'BMW', 'M4 GT3' },
  { 'Porsche', 'Porsche', 'Porsche' }, { 'Mazda MX-5 Cup', nil, 'Mazda MX-5 Cup' },
  { 'Lamborghini Huracán Super Trofeo EVO2', 'Lamborghini', 'Huracán Super.' },
}
for _, c in ipairs(carCases) do
  local got = Names.shortCarName(c[1], c[2])
  local ok = got == c[3]
  if not ok then failures = failures + 1 end
  print(string.format('short car %-36s -> %-16s %s', c[1], tostring(got), ok and 'OK' or ('WRONG, expected ' .. c[3])))
end

print(failures == 0 and 'ALL OK' or (failures .. ' FAILED'))
os.exit(failures == 0 and 0 or 1)
