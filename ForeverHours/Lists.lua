-- ForeverHours: shopping lists, search filters, and sharing both as text. Pure Lua. Created by Baj.
--   lists = { { name = "...", items = { entry, ... } }, ... }     lists[1] always holds the starred items
--   entry = { k = item key }                          one exact item (what a star adds)
--        or { t = "text", exact = true, ... }         a search by name, with optional filters:
--             qmin, qmax (quality 0-7), lmin, lmax (required level), imin, imax (item level),
--             pmin, pmax (copper each), class, sub (item class and subclass numbers)
local _, ns = ...
ns = ns or {}

local concat = table.concat

ns.MAX_LISTS, ns.MAX_ENTRIES = 100, 500

local RANGES = { { "quality", "qmin", "qmax" }, { "level", "lmin", "lmax" }, { "ilvl", "imin", "imax" }, { "price", "pmin", "pmax" } }

-- The start of a text, at most n bytes, never ending in the middle of a letter.
function ns.CutText(text, n)
  if #text <= n then return text end
  while n > 0 and text:byte(n + 1) >= 128 and text:byte(n + 1) < 192 do n = n - 1 end
  return text:sub(1, n)
end

-- Lower case, also for accented Latin and Cyrillic letters (Lua's own lower() only knows A to Z).
local function LowerPair(a, b)
  local x, y = a:byte(), b:byte()
  if x == 195 and y >= 128 and y <= 158 and y ~= 151 then return "\195" .. string.char(y + 32)
  elseif x == 197 and y == 146 then return "\197\147"
  elseif x == 208 and y >= 144 and y <= 159 then return "\208" .. string.char(y + 32)
  elseif x == 208 and y >= 160 and y <= 175 then return "\209" .. string.char(y - 32)
  elseif x == 208 and y >= 128 and y <= 143 then return "\209" .. string.char(y + 16) end
end
function ns.Lower(text) return (text:gsub("[A-Z]", string.lower):gsub("([\195\197\208])([\128-\191])", LowerPair)) end

local function Clean(text) return (tostring(text or ""):gsub("[%c;|]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) end
ns.CleanText = Clean

function ns.SameEntry(a, b)
  if a.k or b.k then return a.k == b.k end
  return ns.EntryText(a) == ns.EntryText(b)
end

function ns.FindEntry(list, entry)
  for i, e in ipairs(list.items) do if ns.SameEntry(e, entry) then return i end end
end

-- Add an entry unless it's already there or the list is full. Returns true if added.
function ns.AddEntry(list, entry)
  if #list.items >= ns.MAX_ENTRIES or ns.FindEntry(list, entry) then return false end
  list.items[#list.items + 1] = entry
  return true
end

-- Move item i of any array to position j, shifting the rest.
function ns.MoveItem(t, i, j)
  if not t[i] or j < 1 or j > #t or i == j then return false end
  table.insert(t, j, table.remove(t, i))
  return true
end

-- A name not used yet: "Ore", "Ore 2", "Ore 3"...
function ns.UniqueName(lists, name)
  name = ns.CutText(Clean(name), 60)
  if name == "" then name = "List" end
  local used = {}
  for _, l in ipairs(lists) do used[l.name] = true end
  if not used[name] then return name end
  local n = 2
  while used[name .. " " .. n] do n = n + 1 end
  return name .. " " .. n
end

-------------------------------------------------------------------- lists as text
-- # List name
-- item=2770;Copper Ore                 (the name is only there for people to read)
-- linen;exact;quality=1-3;price=-5000;class=7.5
function ns.EntryText(e, nameOf)
  if e.k then
    local name = nameOf and nameOf(e.k)
    return "item=" .. e.k .. (name and ";" .. Clean(name) or "")
  end
  local out = { Clean(e.t) }
  if e.exact then out[#out + 1] = "exact" end
  for _, r in ipairs(RANGES) do
    local lo, hi = e[r[2]], e[r[3]]
    if lo or hi then out[#out + 1] = ("%s=%s-%s"):format(r[1], lo or "", hi or "") end
  end
  if e.class then out[#out + 1] = "class=" .. e.class .. (e.sub and "." .. e.sub or "") end
  return concat(out, ";")
end

function ns.ListText(list, nameOf)
  local out = { "# " .. Clean(list.name) }
  for _, e in ipairs(list.items) do out[#out + 1] = ns.EntryText(e, nameOf) end
  return concat(out, "\n")
end

local function ReadEntry(line)
  local parts = {}
  for p in (line .. ";"):gmatch("([^;]*);") do parts[#parts + 1] = Clean(p) end
  local key = parts[1]:match("^item=(.+)$")
  if key then
    if key:match("^%d+$") then return { k = tonumber(key) } end
    if key:match("^%d+:b?%d+$") then return { k = key } end
    return nil
  end
  if parts[1] == "" and #parts == 1 then return nil end
  local quoted = parts[1]:match('^"(.*)"$')
  local e = { t = ns.CutText(quoted or parts[1], 200), exact = quoted and true or nil }
  for i = 2, #parts do
    local k, v = parts[i]:match("^(%a+)=(.*)$")
    if parts[i] == "exact" then e.exact = true
    elseif k == "class" then
      local c, s = v:match("^(%d+)%.?(%d*)$")
      e.class, e.sub = tonumber(c), tonumber(s)
    elseif k then
      for _, r in ipairs(RANGES) do
        if r[1] == k then
          local lo, hi = v:match("^(%d*)%-(%d*)$")
          e[r[2]], e[r[3]] = tonumber(lo), tonumber(hi)
        end
      end
    end
  end
  if e.t == "" and not (e.class or e.qmin or e.lmin or e.imin) then return nil end
  return e
end

-- Text back into lists. Also takes plain names, one per line, and "Name^item^item" lines as other addons
-- write them. Returns the lists, and how many lines made no sense.
function ns.ReadLists(text, defaultName)
  local lists, bad, current, have = {}, 0, nil, nil
  local function Put(e)   -- like ns.AddEntry, but quick for long lists
    local id = ns.EntryText(e)
    if not have[id] and #current.items < ns.MAX_ENTRIES then have[id] = true current.items[#current.items + 1] = e end
  end
  local function Open(name)
    current, have = { name = ns.CutText(Clean(name), 60), items = {} }, {}
    if #lists < ns.MAX_LISTS then lists[#lists + 1] = current end
  end
  for line in (tostring(text or ""):sub(1, 200000) .. "\n"):gmatch("(.-)\r?\n") do
    line = line:gsub("^%s+", ""):gsub("%s+$", "")
    if line:sub(1, 1) == "#" then Open(line:sub(2))
    elseif line:find("^", 1, true) then
      local first = true
      for part in (line .. "^"):gmatch("([^^]*)%^") do
        if first then Open(part) first = false
        elseif part ~= "" then
          local name = part:match("^[^;]*")
          local e = ReadEntry(name)
          if e then Put(e) else bad = bad + 1 end
        end
      end
      current = nil
    elseif line ~= "" then
      local e = ReadEntry(line)
      if e then
        if not current then Open(defaultName or "Imported") end
        Put(e)
      else bad = bad + 1 end
    end
  end
  return lists, bad
end

-- Search results or any table as CSV. columns = { { "Title", function(row) return value end }, ... }
function ns.CSV(rows, columns)
  local function Cell(v)
    v = v == nil and "" or tostring(v)
    -- a cell starting with = + - @ could be run as a formula by a spreadsheet
    if v:find("^[=+@-]") and not tonumber(v) then v = "'" .. v end
    if v:find('[",\r\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
    return v
  end
  local out, line = {}, {}
  for i, c in ipairs(columns) do line[i] = Cell(c[1]) end
  out[1] = concat(line, ",")
  for _, row in ipairs(rows) do
    line = {}
    for i, c in ipairs(columns) do line[i] = Cell(c[2](row)) end
    out[#out + 1] = concat(line, ",")
  end
  return concat(out, "\n")
end

-------------------------------------------------------------------- filters
-- Does a result match an entry? info = { name, quality, level (required), ilvl, price, class, sub }. A fact
-- that isn't known yet doesn't rule the result out. Returns match, and whether something was unknown.
function ns.Matches(e, info)
  local unknown = false
  if e.t and e.t ~= "" and e.exact then
    if not info.name then unknown = true
    elseif ns.Lower(info.name) ~= ns.Lower(e.t) then return false end
  end
  local function Within(v, lo, hi)
    if not lo and not hi then return true end
    if v == nil then unknown = true return true end
    return v >= (lo or v) and v <= (hi or v)
  end
  if not (Within(info.quality, e.qmin, e.qmax) and Within(info.level, e.lmin, e.lmax) and Within(info.ilvl, e.imin, e.imax)
    and Within(info.price, e.pmin, e.pmax) and Within(info.class, e.class, e.class) and Within(info.sub, e.sub, e.sub)) then
    return false
  end
  return true, unknown
end

return ns
