-- Made-up but realistic data, for the layout tests and for drawing the screens (tests/scene.lua).
return function(T)
local NOW = 1797940800
local H0 = math.floor(NOW / 3600)
-- id, name, vendor, quality, class, normal price, sold a day, swing %, dearest hour (UTC), listings { {price, count}... }
local ITEMS = {
  { 2770, "Copper Ore", 5, 1, 7, 620, 900, 12, 20 }, { 2771, "Tin Ore", 25, 1, 7, 1450, 420, 18, 2 }, { 2772, "Iron Ore", 150, 1, 7, 3900, 380, 15, 21 },
  { 3858, "Mithril Ore", 250, 1, 7, 6400, 310, 20, 0 }, { 10620, "Thorium Ore", 250, 1, 7, 9800, 260, 14, 19 },
  { 2840, "Copper Bar", 10, 1, 7, 720, 300, 8, 18 }, { 2841, "Bronze Bar", 50, 1, 7, 2300, 240, 10, 18 }, { 3860, "Mithril Bar", 400, 1, 7, 7300, 180, 9, 18 },
  { 2589, "Linen Cloth", 13, 1, 7, 480, 1100, 22, 1 }, { 2592, "Wool Cloth", 33, 1, 7, 1250, 600, 17, 22 }, { 4306, "Silk Cloth", 150, 1, 7, 2100, 800, 16, 23 },
  { 14047, "Runecloth", 400, 1, 7, 5200, 700, 12, 20 }, { 2997, "Bolt of Woolen Cloth", 100, 1, 7, 4300, 90, 8, 20 },
  { 765, "Silverleaf", 10, 1, 7, 540, 300, 14, 3 }, { 2450, "Briarthorn", 25, 1, 7, 2600, 280, 19, 0 }, { 13463, "Dreamfoil", 250, 1, 7, 14500, 210, 15, 21 },
  { 4234, "Heavy Leather", 150, 1, 7, 2700, 260, 11, 19 }, { 2320, "Coarse Thread", 2, 1, 7, nil }, { 2321, "Fine Thread", 25, 1, 7, nil },
  { 118, "Minor Healing Potion", 5, 1, 0, 900, 120, 10, 19 }, { 3827, "Mana Potion", 120, 1, 0, 6800, 90, 14, 20 }, { 3371, "Empty Vial", 1, 1, 7, nil },
  { 7913, "Bronze Battle Axe", 1450, 2, 2, 42000, 6, 6, 20 }, { 2316, "Dark Leather Cloak", 700, 2, 4, 18500, 5, 5, 20 }, { 10008, "White Bandit Mask", 1200, 2, 4, 26000, 4, 5, 20 },
  { 5966, "Guardian Gloves", 2100, 2, 4, 31000, 5, 7, 20 }, { 1482, "Shadowfang", 11000, 3, 2, 640000, 2, 6, 20 }, { 868, "Ardent Custodian", 16000, 3, 2, 480000, 1.5, 6, 20 },
}
local function Hist(p, sold, amp, peak)
  local b, m, prev, pm, k = {}, {}, nil, nil, 0
  local latest = p
  for h = H0 - 13 * 24, H0 - 1 do
    if h % 2 == 0 or h % 5 == 0 then
      k = k + 1
      local v = math.floor(p * (1 + amp / 200 * math.cos(2 * math.pi * ((h % 24) - peak) / 24) + ((k * 37) % 11 - 5) / 400) + 0.5)
      b[#b + 1] = (prev and "+" .. (h - prev) or h) .. "=" .. v prev, latest = h, v
      if h % 8 == 0 then local t = h * 3600 + 600 m[#m + 1] = (pm and "+" .. (t - pm) or t) .. "=" .. math.floor(p * 1.04) pm = t end
    end
  end
  return ("%d,200,%d,%d,%.1f,259200,%d,200,%d|%s|%s"):format(NOW - 1800, latest, latest, sold * 3, NOW - 1800, NOW - 1800, table.concat(b, ","), table.concat(m, ","))
end
local SHOPLIST = { { name = "Starred items", items = {} }, { name = "Alchemy", items = { { k = 765 }, { k = 2450 }, { k = 13463 } } },
  { name = "Raid night", items = { { t = "potion" }, { k = 14047 } } } }
-- A busy auction house with two weeks of history. times: multiplies every price.
local function Make(setting, times)
  times = times or 1
  local W = T.World({ setup = function(W)
    for _, i in ipairs(ITEMS) do W:AddItem(i[1], { name = i[2], vendor = i[3], quality = i[4], class = i[5], commodity = i[5] == 7 or i[5] == 0, stack = 20,
      level = i[5] < 5 and i[5] > 0 and 28 or 0 }) end
    local cheap = { [2589] = 0.80, [2450] = 0.72, [13463] = 0.86, [4306] = 0.97, [7913] = 0.62, [3858] = 0.78, [10620] = 1.02 }
    for _, i in ipairs(ITEMS) do
      local p = i[6] and i[6] * times
      if p and i[5] == 7 or i[5] == 0 and p then
        local at = p * (cheap[i[1]] or 0.98 + (i[1] % 5) / 100)
        if cheap[i[1]] and cheap[i[1]] < 0.9 then W:AddListing({ id = i[1], qty = 20, price = math.floor(at) }) W:AddListing({ id = i[1], qty = 35, price = math.floor(at * 1.03) }) at = p * 0.99 end
        for k = 1, 9 do W:AddListing({ id = i[1], qty = 15 + (k * 7 + i[1]) % 50, price = math.floor(at * (1 + k * 0.012)) }) end
      elseif p then
        W:AddListing({ id = i[1], price = math.floor(p * (cheap[i[1]] or 1)) }) W:AddListing({ id = i[1], price = math.floor(p * 1.05) }) W:AddListing({ id = i[1], price = math.floor(p * 1.18) })
      end
    end
    W:AddListing({ id = 2592, qty = 40, price = 1290 * times, mine = true }) W:AddListing({ id = 4306, qty = 60, price = 2030 * times, mine = true })
    W:AddListing({ id = 5966, price = 32500 * times, mine = true }) W:AddListing({ id = 10008, price = 25900 * times, mine = true })
    W:AddListing({ id = 14047, qty = 80, price = 5900 * times, mine = true })
    W:AddRecipe({ id = 1, name = "Dark Leather Cloak", makes = 2316, reagents = { { 4234, 3 }, { 2321, 1 } } })
    W:AddRecipe({ id = 2, name = "Guardian Gloves", makes = 5966, reagents = { { 4234, 4 }, { 2321, 2 } } })
    W:AddRecipe({ id = 3, name = "Mithril Bar", makes = 3860, reagents = { { 3858, 1 } } })
    W:AddRecipe({ id = 4, name = "Mana Potion", makes = 3827, reagents = { { 2450, 1 }, { 765, 1 }, { 3371, 1 } } })
    W:AddRecipe({ id = 5, name = "Bronze Battle Axe", makes = 7913, reagents = { { 2841, 12 }, { 2321, 1 } } })
  end })
  W.money = 3471892 * times
  local bag = { { 2770, 60 }, { 4306, 140 }, { 2589, 85 }, { 2316, 1 }, { 10620, 40 }, { 2450, 25 }, { 1482, 1 }, { 118, 5 }, { 13463, 30 } }
  for i, b in ipairs(bag) do W.bags[0][i] = { id = b[1], count = b[2] } end
  local items, hours = {}, {}
  for _, i in ipairs(ITEMS) do if i[6] then items[i[1]] = Hist(i[6] * times, i[7], i[8], i[9]) end end
  for h = H0 - 13 * 24, H0 - 1 do if h % 2 == 0 or h % 5 == 0 then hours[h] = true end end
  local ns = T.Start(W, nil, { settings = setting or {}, watch = { [13463] = true, [2450] = true, [1482] = true, [3858] = true, [14047] = true }, lists = SHOPLIST,
    houses = { ["US-Normal-Horde"] = { items = items, fullScans = { NOW - 9000, NOW - 5400, NOW - 1800 }, hours = hours, names = {} } } })
  W.merchant = { { 2320, 10, 1 }, { 2321, 100, 1 }, { 3371, 20, 5 } } W:Fire("MERCHANT_SHOW")
  W:OpenAH() W:Advance(1) T.Scan(W)
  W:Hardware(function() W.G.C_AuctionHouse.QueryOwnedAuctions({}) end)
  W:OpenProfession() W:Advance(1) W:PickRecipe(5) W:Advance(1)
  return W, ns
end
local function Find(root, text)
  local found
  local function walk(f)
    for _, c in ipairs(f.__children or {}) do walk(c) end
    if f.label and f.label.GetText and f.label:IsVisible() and (f.label:GetText() or ""):find(text, 1, true) then found = found or f end
  end
  walk(root) return assert(found, "no button " .. text)
end
local function RowOf(root, fits)
  local hit
  local function walk(f) if not f.__shown then return end if type(f.row) == "table" and fits(f.row) then hit = hit or f end for _, c in ipairs(f.__children or {}) do walk(c) end end
  walk(root) return assert(hit, "no row")
end

-- the auction house tabs, each with something to show
local TABS = {
  { "ah-1-shopping", "Shopping", function(W, ah) W:Click(Find(ah, "Search this list")) W:Advance(5)
    W:Click(RowOf(ah, function(r) return r.key == 2450 and r.itemKey end)) W:Advance(3) end },
  { "ah-2-selling", "Selling", function(W, ah) W:Click(RowOf(ah, function(r) return r.id == 4306 and r.bag end)) W:Advance(3) end },
  { "ah-3-cancelling", "Cancelling", function(W, ah) W:Advance(1) W:Click(Find(ah, "Check for undercuts")) W:Advance(15) end },
  { "ah-4-foreverhours", "ForeverHours", function(W) W:Advance(1) end },
}
local WINDOW = { "now", "deals", "shop", "sell", "craft", "farm", "flip", "help" }
-- every screen: calls fn(name, world, frame) for those whose name fits
return function(filter, fn, times)
  local function Wanted(name) return name:find(filter or "", 1, true) end
  for n, t in ipairs(WINDOW) do
    local name = ("window-%d-%s"):format(n, ({ now = "right-now", shop = "shopping-list", sell = "my-bags", craft = "crafting", farm = "farming" })[t] or t)
    if Wanted(name) then
      local W, ns = Make(t == "flip" and { advanced = true } or nil, times) ns.Show(t) W:Advance(5) fn(name, W, W.G.ForeverHoursFrame)
    end
  end
  for _, t in ipairs(TABS) do
    if Wanted(t[1]) then
      local W = Make(nil, times) local ah = W.G.AuctionHouseFrame
      W:Click(Find(ah, t[2])) W:Advance(1.5) t[3](W, ah) fn(t[1], W, ah)
    end
  end
  if Wanted("crafting-panel") then
    local W = Make(nil, times) local t = T.FindText(W, W.G.ProfessionsFrame, "Search reagents") fn("crafting-panel", W, t:GetParent():GetParent())
  end
end
end
