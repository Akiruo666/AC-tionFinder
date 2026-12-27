-- Driver names for the tower: initials, unique per car.
-- Pure Lua, so it can be tested outside the game: luajit tests/test_names.lua

local M = {}

-- UTF-8 characters of a string (Lua patterns work on bytes).
local UTF8_CHAR = '[%z\1-\127\194-\244][\128-\191]*'

local function firstChar(word)
  return word:match(UTF8_CHAR) or ''
end

local function isLetterStart(word)
  local b = word:byte(1)
  if not b then return false end
  if b >= 0xC0 then return true end          -- non-ASCII letter (é, ø, Č ...)
  return (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
end

-- Only the first driver of a shared car ("Renaud Kuppens - Bas Leinders").
local function firstDriver(name)
  for _, sep in ipairs({ ' - ', ' / ', ' & ', ' + ', ' | ' }) do
    local i = name:find(sep, 1, true)
    if i then name = name:sub(1, i - 1) end
  end
  return name
end

-- Words of a name: split on spaces, dots, underscores and hyphens, and on a capital
-- after a small letter ("YoungsterBen" -> "Youngster", "Ben"). Words that do not start
-- with a letter (numbers, "*", "[TAG]"...) are left out.
local function words(name)
  name = name:gsub('%[.-%]', ' '):gsub('%(.-%)', ' ')
  name = name:gsub('(%l)(%u)', '%1 %2')
  local out = {}
  for w in name:gmatch('[^%s%._%-]+') do
    if isLetterStart(w) then out[#out + 1] = w end
  end
  return out
end

-- Initials of one name: "Pieter van den Broek" -> "PVDB", "Grimbor" -> "GRI".
function M.initials(name)
  local list = words(firstDriver(name or ''))
  if #list == 0 then return nil end
  if #list == 1 then
    local w, out, n = list[1], {}, 0
    for c in w:gmatch(UTF8_CHAR) do
      n = n + 1
      out[n] = c
      if n == 3 then break end
    end
    return table.concat(out):upper()
  end
  local out = {}
  for i, w in ipairs(list) do out[i] = firstChar(w) end
  return table.concat(out):upper()
end

-- First `n` UTF-8 characters of a string.
local function firstChars(text, n)
  local out, k = {}, 0
  for c in text:gmatch(UTF8_CHAR) do
    k = k + 1
    if k > n then break end
    out[k] = c
  end
  return table.concat(out)
end

-- Initials for a set of cars: `drivers` maps car index -> name. Cars with the same
-- initials get a number, in car index order ("PS", "PS2"), so a car keeps its label
-- when the order on track changes. `maxChars` (optional) shortens the initials first
-- ("PVDB" -> "PVD" with 3). Returns car index -> label.
function M.uniqueInitials(drivers, maxChars)
  local indices = {}
  for index in pairs(drivers) do indices[#indices + 1] = index end
  table.sort(indices)
  local out, seen = {}, {}
  for _, index in ipairs(indices) do
    local base = M.initials(drivers[index]) or ('#' .. tostring(index + 1))
    if maxChars then base = firstChars(base, maxChars) end
    local n = (seen[base] or 0) + 1
    seen[base] = n
    out[index] = n == 1 and base or (base .. n)
  end
  return out
end

-- First name of a driver: the first word of the first driver, tags left out
-- ("Pieter van den Broek" -> "Pieter", "[RTR] stuart s" -> "stuart", "Grimbor" -> "Grimbor").
local function nameWords(name)
  name = firstDriver(name or ''):gsub('%[.-%]', ' '):gsub('%(.-%)', ' ')
  local out = {}
  for w in name:gmatch('[^%s_]+') do
    if isLetterStart(w) then out[#out + 1] = w end
  end
  return out
end

function M.firstName(name)
  return nameWords(name)[1]
end

-- First names for a set of cars (car index -> name). Equal first names get the first letter of
-- the next word ("Philip S.", "Philip V."), and a number when that is still equal, in car index
-- order. Returns car index -> label.
function M.uniqueFirstNames(drivers)
  local indices = {}
  for index in pairs(drivers) do indices[#indices + 1] = index end
  table.sort(indices)
  local base, count = {}, {}
  for _, index in ipairs(indices) do
    local b = M.firstName(drivers[index]) or ('#' .. tostring(index + 1))
    base[index] = b
    count[b] = (count[b] or 0) + 1
  end
  local out, seen = {}, {}
  for _, index in ipairs(indices) do
    local label = base[index]
    if count[label] > 1 then
      local second = nameWords(drivers[index])[2]
      if second then label = label .. ' ' .. firstChar(second):upper() .. '.' end
    end
    local n = (seen[label] or 0) + 1
    seen[label] = n
    out[index] = n == 1 and label or (label .. ' ' .. n)
  end
  return out
end

-- Short name of a car: the name without the brand in front ("Trabant P 601 RS" with brand
-- "Trabant" -> "P 601 RS", "Ferrari F2004" -> "F2004"), at most `maxChars` characters (default
-- 14; longer names end in a dot). The full name when nothing would be left.
function M.shortCarName(name, brand, maxChars)
  if type(name) ~= 'string' or name == '' then return nil end
  local s = name
  if type(brand) == 'string' and brand ~= '' and s:lower():sub(1, #brand) == brand:lower() then
    local rest = s:sub(#brand + 1):gsub('^[%s%-_]+', '')
    if rest ~= '' then s = rest end
  end
  maxChars = maxChars or 14
  local n = 0
  for _ in s:gmatch(UTF8_CHAR) do n = n + 1 end
  if n > maxChars then s = firstChars(s, maxChars - 1):gsub('%s+$', '') .. '.' end
  return s
end

return M
