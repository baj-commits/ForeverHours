-- ForeverHours: which item is which (keys, random suffixes), vendor prices, deposits and your bags. Created by Baj.
local _, ns = ...

local GEAR = { [2] = true, [4] = true }   -- weapons and armour: the only items with random suffixes

function ns.ItemIDOf(key)
  if type(key) == "number" then return key end
  return tonumber(tostring(key):match("^(%d+)"))
end

local function ClassOf(id)
  if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
  return (select(6, C_Item.GetItemInfoInstant(id)))
end

-- Could this item have a random suffix?
function ns.MayVary(id) return GEAR[ClassOf(id)] or false end

-- Trade goods (cloth, herbs, ore, leather, meat...) are what "worth gathering" means.
function ns.IsGatherable(key)
  local id = ns.ItemIDOf(key)
  local class = id and ClassOf(id)
  return class == nil or class == 7
end

-------------------------------------------------------------------- item keys
-- Random-suffix gear ("of the Eagle") is a different market from "of the Monkey", so such items are keyed
-- "itemID:suffix", with the suffix number the auction house uses. Everything else is its plain itemID.
--
-- Item links don't hold that number: on Forever they carry the suffix as a bonus ID, which is a different
-- number. Whenever the game shows both for the same item (auction searches, your bags, your auctions) the
-- pair is learned and saved in ForeverHoursDB.suffixes. Until then the key is "itemID:b<bonus>", and what
-- was recorded under it moves over once the pair is known.
--   suffixes[bonus] = suffix, or false for a bonus that isn't a suffix at all
local LINK = "item:(%d+):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%-?%d*):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:(%d*):?([%d:]*)"

local function MakeKey(id, suffix)
  suffix = tonumber(suffix)
  if suffix and suffix ~= 0 then return id .. ":" .. math.abs(suffix) end
  return id
end

-- The bonus that says which suffix a link has: suffix (if known), bonus (if not).
local function SuffixOf(count, list)
  local known, unknown, n = ForeverHoursDB.suffixes, nil, 0
  local left = tonumber(count) or 0
  for b in list:gmatch("%d+") do
    if left <= 0 then break end
    left = left - 1
    b = tonumber(b)
    local s = known[b]
    if s then return s end
    if s == nil then unknown, n = unknown or b, n + 1 end
  end
  return nil, unknown, n
end

function ns.KeyFromLink(link)
  if type(link) ~= "string" then return nil end
  local id, old, count, list = link:match(LINK)
  if not id then
    id = tonumber(link:match("item:(%d+)"))
    return id
  end
  id = tonumber(id)
  if old ~= "" and old ~= "0" then return MakeKey(id, old) end
  if count == "" or count == "0" or not ns.MayVary(id) then return id end
  local suffix, bonus = SuffixOf(count, list)
  if suffix then return MakeKey(id, suffix) end
  if bonus then return id .. ":b" .. bonus end
  return id
end

function ns.KeyFromItemKey(ik)
  return ik and ik.itemID and MakeKey(ik.itemID, ik.itemSuffix)
end

-- The up-to-date form of a key that may have been made before its suffix was learned.
function ns.Canon(key)
  if type(key) ~= "string" then return key end
  local id, b = key:match("^(%d+):b(%d+)$")
  if not id then return key end
  local s = ForeverHoursDB.suffixes[tonumber(b)]
  if s then return MakeKey(tonumber(id), s) end
  if s == false then return tonumber(id) end
  return key
end

-- Move everything recorded under "itemID:b<bonus>" keys to their real keys, in the background.
local function RekeyAll(pause)
  while ns.scan.state == "saving" do ns.JobWait(0.5) end   -- it adds to the same records
  local function MoveKeys(t)
    local moved = {}
    for k in pairs(t) do if ns.Canon(k) ~= k then moved[#moved + 1] = k end end
    for _, k in ipairs(moved) do
      if t[ns.Canon(k)] == nil then t[ns.Canon(k)] = t[k] end
      t[k] = nil
    end
    return #moved
  end
  if MoveKeys(ForeverHoursDB.watch) > 0 then ns.Changed("watch") end
  MoveKeys(ns.live) MoveKeys(ns.ladder) MoveKeys(ns.ladderAt)
  for _, a in ipairs(ns.mine) do a.key = ns.Canon(a.key) end
  for k in pairs(ns.deals) do if ns.Canon(k) ~= k then ns.deals[k] = nil end end
  local houses, moved = {}, 0
  for _, house in pairs(ForeverHoursDB.houses) do houses[#houses + 1] = house end
  for _, house in ipairs(houses) do
    local function St() local now = ns.Store() return now.house == house and now or ns.OpenStore(house) end
    for _, key in ipairs(St():Keys()) do
      pause()
      local canon = ns.Canon(key)
      if canon ~= key then St():Rekey(key, canon) moved = moved + 1 end
    end
  end
  ForeverHoursDB.moving = nil
  if moved > 0 then ns.Changed("prices", "deals") end
end

-- Called at login: carry on if you logged out before everything had been moved.
function ns.FinishMoving()
  if ForeverHoursDB.moving then ns.Job("suffixes", RekeyAll) end
end

-- An item link and the auction house's key for the same item: learn which bonus is which suffix.
-- sure = the key is certainly this very item's (a key from a search may have its suffix left out)
function ns.LearnSuffix(link, itemKey, sure)
  if type(link) ~= "string" or not itemKey then return end
  local id, _, count, list = link:match(LINK)
  if not id or count == "" or count == "0" or tonumber(id) ~= itemKey.itemID or not ns.MayVary(tonumber(id)) then return end
  local suffix = itemKey.itemSuffix and math.abs(itemKey.itemSuffix) or 0
  local known, bonus, n = SuffixOf(count, list)
  if suffix ~= 0 and n == 0 and not known and count == "1" then bonus, n = tonumber(list:match("%d+")), 1 end   -- was thought not to be one
  if known or n ~= 1 then return end   -- nothing new, or can't tell which bonus it is
  if suffix ~= 0 then ForeverHoursDB.suffixes[bonus] = suffix
  elseif sure then ForeverHoursDB.suffixes[bonus] = false
  else return end
  ForeverHoursDB.moving = true
  ns.Job("suffixes", RekeyAll)
end

-- Remember a gear variant's full name ("Scouting Tunic of the Eagle") from a link.
function ns.LearnName(key, link)
  local names = ns.Store().house.names
  if type(key) == "string" and link and not names[key] then names[key] = link:match("%[(.-)%]") end
end

function ns.ItemName(key)
  local house = ForeverHoursDB.houses[ns.HouseKey()]
  local n = house and house.names and house.names[key]
  if n then return n end
  local id = ns.ItemIDOf(key)
  local base = id and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  if base and type(key) == "string" then return base .. " (variant)" end
  return base
end

function ns.VendorPrice(key)
  local id = ns.ItemIDOf(key)
  if not (id and C_Item and C_Item.GetItemInfo) then return nil end
  return (select(11, C_Item.GetItemInfo(id)))
end

-- The auction house's key for an item without a suffix or item level (anything sold by the stack).
function ns.PlainKey(id) return C_AuctionHouse.MakeItemKey(id) end

-- Is this sold by the stack, all listings in one pile? nil while the game hasn't loaded the item.
local commodity = {}
function ns.IsCommodity(itemKey)
  local id = itemKey.itemID
  if commodity[id] == nil then
    local info = ns.Ask(C_AuctionHouse.GetItemKeyInfo, itemKey)
    if info then commodity[id] = info.isCommodity or false end
  end
  return commodity[id]
end

function ns.QualityName(q) return _G["ITEM_QUALITY" .. q .. "_DESC"] or ("quality " .. q) end

-------------------------------------------------------------------- bags
local bagSlot = {}   -- key -> where one of them is

-- The key of an item in your bags. Your bags are the surest place to learn a suffix we don't know yet.
function ns.KeyFromLocation(loc, link)
  link = link or C_Item and ns.Ask(C_Item.GetItemLink, loc)
  local key = ns.KeyFromLink(link)
  if type(key) == "string" then
    if key:find(":b", 1, true) and C_AuctionHouse then
      ns.LearnSuffix(link, ns.Ask(C_AuctionHouse.GetItemKeyFromItem, loc), true)
      key = ns.Canon(key)
    end
    ns.LearnName(key, link)
  end
  return key
end

-- Remember where an item is, so its exact deposit can be asked.
function ns.RememberSlot(key, loc, count)
  if not (key and loc and loc.GetBagAndSlot) then return end
  local bag, slot = loc:GetBagAndSlot()
  if bag and slot then bagSlot[key] = { bag = bag, slot = slot, count = bagSlot[key] and bagSlot[key].count or count or 1 } end
end

-- What you could sell: { {id = key, count, vendor, bag, slot}, ... }. Includes the reagent bag.
function ns.BagItems()
  local out, byId = {}, {}
  bagSlot = {}
  if not (C_Container and C_Container.GetContainerNumSlots) then return out end
  for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or 5 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID and not info.isBound then
        local key = ns.KeyFromLink(info.hyperlink) or info.itemID
        if type(key) == "string" and ItemLocation then
          key = ns.KeyFromLocation(ItemLocation:CreateFromBagAndSlot(bag, slot), info.hyperlink)
        end
        local e = byId[key]
        if not e then
          e = { id = key, count = 0, vendor = ns.VendorPrice(key) or 0, bag = bag, slot = slot }
          byId[key], bagSlot[key] = e, e
          out[#out + 1] = e
        end
        e.count = e.count + (info.stackCount or 1)
        e.stacks = e.stacks or {}
        e.stacks[#e.stacks + 1] = { bag = bag, slot = slot, count = info.stackCount or 1 }
      end
    end
  end
  return out
end

-------------------------------------------------------------------- deposits
-- The duration chosen in the auction house's own sell window (1 = 12, 2 = 24, 3 = 48 hours).
function ns.Duration()
  local d = tonumber(GetCVar and GetCVar("auctionHouseDurationDropdown")) or 2
  return (d == 1 or d == 3) and d or 2
end

-- Deposit per unit, and whether it's an estimate. For something in your bags, or anything sold by the
-- stack, the game gives the exact figure; other gear is estimated from its vendor price.
local depCache, depKey = {}, nil
function ns.Deposit(key, qty, duration)
  duration = duration or ns.Duration()
  local house = ns.HouseKey()
  if depKey ~= house then depCache, depKey = {}, house end
  local at = bagSlot[key]
  local id = ns.ItemIDOf(key)
  -- deposits have a minimum, so ask about a realistic amount, not one unit
  if not qty then
    qty = at and at.count
    if not qty then qty = id and C_Item and C_Item.GetItemInfo and select(8, C_Item.GetItemInfo(id)) or 1 end
  end
  qty = math.max(1, qty)
  local ck = tostring(key) .. "|" .. duration .. "|" .. qty
  local c = depCache[ck]
  if c then return c, false end
  local vendor = ns.VendorPrice(key)
  local neutral = house:find("Blackwater", 1, true) ~= nil
  local rateKey = neutral and "neutral" or "faction"
  if C_AuctionHouse and ns.ahOpen and id then
    local d = ns.Ask(C_AuctionHouse.CalculateCommodityDeposit, id, duration, qty)
    if not (type(d) == "number" and d > 0) and at and ItemLocation then   -- 0 may just mean "not a commodity"
      local loc = ItemLocation:CreateFromBagAndSlot(at.bag, at.slot)
      -- the bag may have changed since: only ask about the item we mean
      if ns.KeyFromLink(C_Item and ns.Ask(C_Item.GetItemLink, loc)) == key then
        d = ns.Ask(C_AuctionHouse.CalculateItemDeposit, loc, duration, qty)
      end
    end
    if type(d) == "number" and d > 0 then
      depCache[ck] = d / qty
      -- learn what share of the vendor price the game really charges, for items it can't be asked about
      if vendor and d > 1000 then ForeverHoursDB.depositRate[rateKey] = d / (vendor * qty * ns.DURATION_FACTOR[duration]) end
      return d / qty, false
    end
  end
  return ns.DepositEstimate(vendor, duration, neutral, ForeverHoursDB.depositRate[rateKey]), true
end
