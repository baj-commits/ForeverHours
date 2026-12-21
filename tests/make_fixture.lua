-- Writes tests/fixture_1_2_3.lua: saved data made by the real ForeverHours 1.2.3, for the upgrade test.
--   lua tests/make_fixture.lua <folder of ForeverHours 1.2.3>/ > tests/fixture_1_2_3.lua
local here = arg[0]:match("^(.*[/\\])") or ""
local Mock, api = dofile(here .. "mock.lua"), dofile(here .. "forever_api.lua")
math.randomseed(5)
local NOW = 1797940800 - 6 * 86400
local W = Mock.new({ api = api, now = NOW, suffixes = { [14303] = { bonus = 12718, name = "of the Eagle" }, [14305] = { bonus = 12721, name = "of the Monkey" } } })
W:AddItem(100, { name = "Copper Ore", vendor = 5, class = 7, commodity = true, stack = 20 })
W:AddItem(200, { name = "Iron Sword", vendor = 10000, class = 2, quality = 2, level = 30 })
W:AddItem(300, { name = "Scouting Tunic", vendor = 900, class = 4, quality = 2, level = 24 })
W:LoadAddon(arg[1])
W:Login(nil)
W.ns.ToggleWatch(100)
W:Slash("/fh deal 12") W:Slash("deal 12") W:Slash("min 5s")
for _ = 1, 6 * 4 do
  W.ah.listings = {}
  for i = 1, 6 do W:AddListing({ id = 100, qty = 20, price = 1000 + math.random(300) + i }) end
  W:AddListing({ id = 200, price = 90000 + math.random(9000) })
  W:AddListing({ id = 300, suffix = 14303, price = 50000 + math.random(5000) })
  W:AddListing({ id = 300, suffix = 14305, price = 2000 + math.random(500) })
  W:OpenAH() W:Advance(1)
  W:Hardware(W.ns.StartScan) W:Advance(5)
  W.G.C_AuctionHouse.SendBrowseQuery({ searchString = "Scouting", sorts = {}, filters = {} })
  W:Advance(2) W:CloseAH()
  W:Advance(6 * 3600 - 8, 60)
end
local db = W:Logout()
local function Dump(v, ind)
  if type(v) ~= "table" then return type(v) == "string" and ("%q"):format(v) or tostring(v) end
  local keys, out = {}, {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for _, k in ipairs(keys) do out[#out + 1] = ind .. "  [" .. (type(k) == "string" and ("%q"):format(k) or tostring(k)) .. "] = " .. Dump(v[k], ind .. "  ") end
  return "{\n" .. table.concat(out, ",\n") .. "\n" .. ind .. "}"
end
print("-- Made by tests/make_fixture.lua with ForeverHours 1.2.3. Don't edit.")
print("return " .. Dump(db, ""))
