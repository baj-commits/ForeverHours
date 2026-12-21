-- Measures how much work ForeverHours does per frame, in the mock client.
--   lua tests/perf.lua ForeverHours/ [listings] [items]
-- Offline timings are only a guide: the game's own API calls, its garbage collector settings and your
-- computer all differ. Compare numbers from the same machine, before and after a change.
local dir = arg[1] or "ForeverHours/"
local LISTINGS, ITEMS = tonumber(arg[2]) or 60000, tonumber(arg[3]) or 12000
local here = arg[0]:match("^(.*[/\\])") or ""
local Mock, api = dofile(here .. "mock.lua"), dofile(here .. "forever_api.lua")
local clock = HIRES_CLOCK or os.clock
local HOUR = 3600
local NOW = 1797940800

math.randomseed(11)
local function Dataset(W)
  for id = 1, ITEMS do
    W:AddItem(id, { name = "Item " .. id, vendor = math.random(5, 4000), class = id % 3 == 0 and 7 or id % 3 == 1 and 4 or 0, commodity = id % 3 == 0, quality = id % 4 + 1 })
  end
  for i = 1, LISTINGS do
    local id = i <= ITEMS and i or math.random(1, ITEMS)
    local base = 200 + (id * 7919) % 90000
    W:AddListing({ id = id, qty = W.items[id].commodity and math.random(1, 20) or 1, price = math.floor(base * (0.7 + math.random() * 0.9)),
      mine = i % 2500 == 0 or nil, owner = i % 2500 == 0 and "Tester" or nil })
  end
end

-- saved data as 1.2.3 writes it: 14 days, ~5 sightings a day
local function Saved()
  local items = {}
  local first = math.floor(NOW / HOUR) - 14 * 24
  for id = 1, ITEMS do
    local base = 200 + (id * 7919) % 90000
    local b, m, prev, pm = {}, {}, nil, nil
    for d = 0, 13 do
      for k = 0, 4 do
        local h = first + d * 24 + k * 5 + 1
        b[#b + 1] = (prev and "+" .. (h - prev) or h) .. "=" .. math.floor(base * (0.9 + math.random() * 0.2))
        prev = h
      end
      local t = (first + d * 24) * HOUR + 1800
      m[#m + 1] = (pm and "+" .. (t - pm) or t) .. "=" .. base
      pm = t
    end
    local lt = NOW - 1800
    items[id] = ("%d,%d,%d,%d,%.1f,%d,%d,%d,%d|%s|%s"):format(lt, 10, base, base, 20, 36000, lt, 10, lt, table.concat(b, ","), table.concat(m, ","))
  end
  local hours = {}
  for h = first, first + 14 * 24 do hours[h] = true end
  return { version = 3, settings = {}, watch = {}, alts = { Tester = true }, rulesOverride = {},
    houses = { ["US-Normal-Horde"] = { items = items, fullScans = { NOW - 1800 }, hours = hours, names = {}, first = first * HOUR, last = NOW - 1800 } } }
end

local W = Mock.new({ api = api, now = NOW })
W.bags[0] = {}
for i = 1, 16 do W.bags[0][i] = { id = i * 3, count = 5 } end
Dataset(W)
for id = 1, ITEMS do W.items[id].name = "Item " .. id end
-- a character with a lot of recipes: 400, of 2 to 5 reagents each, some made from other recipes' results
for i = 1, 400 do
  local r = { id = 90000 + i, name = "Recipe " .. i, makes = i * 7 + 3000, reagents = {} }
  for k = 1, i % 4 + 2 do r.reagents[k] = { i % 5 == 0 and k == 1 and (i % 390 + 1) * 7 + 3000 or i * 3 + k * 30, k } end
  W:AddRecipe(r)
end
local db = Saved()
W:LoadAddon(dir)
W.profiling = true

-- time inside ForeverHours' own entry points, so the mock's own work isn't counted
local inside
local function Wrap(t, k, label)
  local f = t[k]
  t[k] = function(...)
    if inside then return f(...) end
    inside = true
    local t0 = clock()
    local a, b, c = f(...)
    local d = (clock() - t0) * 1000
    inside = nil
    local w = W.worst[label]
    if not w or d > w then W.worst[label] = d end
    return a, b, c
  end
end
W.worst = {}
for _, k in ipairs({ "RunJobs", "Refresh", "OnBrowseResults", "RefreshAHTab", "OnListings", "OnCommodityResults" }) do if W.ns[k] then Wrap(W.ns, k, k) end end

local function Report(name, fn)
  collectgarbage() collectgarbage()
  W.frameCost, W.worst = {}, {}
  local t0 = clock()
  fn()
  local direct = (clock() - t0) * 1000
  local worst, total, over = 0, 0, 0
  for _, c in ipairs(W.frameCost) do
    worst, total = math.max(worst, c), total + c
    if c > 5 then over = over + 1 end
  end
  print(("%-34s worst frame %7.1f ms   total %8.1f ms   frames over 5 ms %4d"):format(name, #W.frameCost > 0 and worst or direct, #W.frameCost > 0 and total or direct, over))
  local parts = {}
  for k, d in pairs(W.worst) do if d > 1 then parts[#parts + 1] = ("%s %.1f"):format(k, d) end end
  if #parts > 0 then print("     longest calls (ms): " .. table.concat(parts, ", ")) end
end
local function Direct(name, fn)
  collectgarbage() collectgarbage()
  local worst, sum, n = 0, 0, 5
  for _ = 1, n do local t0 = clock() fn() local d = (clock() - t0) * 1000 worst, sum = math.max(worst, d), sum + d end
  print(("%-34s worst       %7.2f ms   average %6.2f ms"):format(name, worst, sum / n))
end

print(("%d listings, %d items, %s"):format(LISTINGS, ITEMS, dir))
Direct("login (one call)", (function() local done return function() if not done then done = true W:Login(db) end end end)())
Report("after login, 3 s", function() W:Advance(3) end)
Direct("open the AH (one call)", (function() local done return function() if not done then done = true W:OpenAH() end end end)())
Report("AH open, first 5 s", function() W:Advance(5) end)
Report("full scan", function() W:Hardware(W.ns.StartScan) W:Advance(30) end)
W:Check()
if W.ns.LearnRecipes then Report("opening a profession, 400 recipes", function() W:OpenProfession() W:Advance(5) end)
  Report("clicking through 20 recipes", function()
    for i = 1, 20 do
      local t0 = clock() W:PickRecipe(90000 + i * 5) W.frameCost[#W.frameCost + 1] = (clock() - t0) * 1000
      W:Advance(0.5)
    end
  end)
end
for _, tab in ipairs({ "now", "craft", "deals", "sell", "farm", "shop" }) do
  Report("switch to the " .. tab .. " tab", function() W.ns.Show(tab) W:Advance(1) end)
  Report("AH open 20 s, " .. tab .. " tab", function() W:Advance(20) end)
end
Report("AH open 20 s, bags changing", function() W.ns.Show("deals") for _ = 1, 20 do W:Fire("BAG_UPDATE_DELAYED") W:Advance(1) end end)
Report("browse results, 500 items", function()
  W.G.C_AuctionHouse.SendBrowseQuery({ searchString = "item", sorts = {}, filters = {} })
  local fire = W.Fire
  function W.Fire(...) local t0 = clock() fire(...) W.frameCost[#W.frameCost + 1] = (clock() - t0) * 1000 end
  W:Advance(3)
  W.Fire = fire
end)
if W.ns.OpenAHTab then   -- our tabs (since 2.0.0)
  Direct("open our Shopping tab (one call)", (function() local done return function() if not done then done = true W.ns.OpenAHTab("shop") end end end)())
  Report("shopping search, 2,000 results", function() W:Hardware(W.ns.SearchFor, { { t = "item" } }, "item") W:Advance(6) end)
  assert(#W.ns.search.rows == 2000, "results: " .. #W.ns.search.rows)
  Report("Shopping tab, idle 20 s", function() W:Advance(20) end)
  for i = 1, 100 do W.bags[1 + math.floor(i / 20)] = W.bags[1 + math.floor(i / 20)] or {} W.bags[1 + math.floor(i / 20)][i % 20 + 1] = { id = 300 + i, count = 1 } end
  W:Fire("BAG_UPDATE_DELAYED")
  Direct("open our Selling tab (one call)", (function() local done return function() if not done then done = true W.ns.OpenAHTab("sell") end end end)())
  Report("Selling tab, 100 bag items, 20 s", function() for _ = 1, 20 do W:Fire("BAG_UPDATE_DELAYED") W:Advance(1) end end)
  Direct("open our Cancelling tab (one call)", (function() local done return function() if not done then done = true W.ns.OpenAHTab("cancel") end end end)())
  Report("checking 24 auctions one by one", function() W:Hardware(W.ns.CheckUndercuts) W:Advance(25) end)
  W.ns.CloseAHTab()
  W:Check()
end
local tip = W.G.GameTooltip
Direct("tooltip, item with history", function() for i = 1, 100 do tip:SetOwner(W.UIParent) tip:SetItemByID(i * 3) end end)
print("   (that is 100 tooltips per call)")

-- memory while the AH sits open
W.ns.Show("deals")
W:Advance(30)
collectgarbage() collectgarbage()
local m0 = collectgarbage("count")
W.profiling = false
W:Advance(300, 0.25)
collectgarbage() collectgarbage()
local m1 = collectgarbage("count")
print(("memory: %.1f MB, %+.0f KB after 5 minutes with the AH open"):format(m1 / 1024, m1 - m0))
Direct("save at logout (one call)", function() W:Logout() end)
W:Check()
