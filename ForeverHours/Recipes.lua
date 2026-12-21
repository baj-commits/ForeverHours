-- ForeverHours: the recipes you've opened, what vendors charge, and prices for crafting. Created by Baj.
local _, ns = ...

ns.MAX_RECIPES = 2000

-------------------------------------------------------------------- what vendors charge
-- Remembered from vendors you visit: only things they always have, for plain money. Trade goods, reagents and
-- consumables (item classes 7, 5 and 0) are enough for crafting.
function ns.LearnVendor()
  if not (GetMerchantNumItems and GetMerchantItemID and C_MerchantFrame) then return end
  local changed
  for i = 1, GetMerchantNumItems() or 0 do
    local id, info = GetMerchantItemID(i), C_MerchantFrame.GetItemInfo(i)
    if id and info and info.price > 0 and info.numAvailable == -1 and not info.hasExtendedCost then
      local class = select(6, C_Item.GetItemInfoInstant(id))
      if class == 7 or class == 5 or class == 0 then
        local each = info.price / math.max(1, info.stackCount or 1)
        if ForeverHoursDB.vendorBuy[id] ~= each then ForeverHoursDB.vendorBuy[id], changed = each, true end
      end
    end
  end
  if changed then ns.Changed("recipes") end
end

-- What `qty` of an item costs: total, how. Prefers whatever is cheaper, a vendor or the auction house.
--   "ah" = from listings seen in the last hour, "vendor" = seen at a vendor
-- These are estimates:
--   "some" = fewer are listed: the rest at the normal price, "lowest" = only the cheapest price has been seen,
--   "usual" = its normal price, "auctionator"
-- nil, "few" = fewer are listed, and there's no normal price to go by
function ns.BuyPrice(id, qty, ctx)
  ctx = ctx or ns.Context()
  local ladder, live = ns.LadderFor(id), ns.live[id]
  local total, how, got, last, s, normal
  if ladder and ladder[1] then total, got, last = ns.LadderCost(ladder, qty) how = "ah" end
  if not total or got < qty then   -- its history is only needed when the listings aren't enough
    s = ns.StatsOr(ns.Store():Stats(id, ctx.now), ctx, id)
    normal = s and s.nobs >= ns.MIN_OBS_FOR_USUAL and ns.RefPrice(s) or nil
  end
  if total then
    if got < qty then
      if normal then total, how = total + (qty - got) * math.max(0, normal - last), "some" else total, how = nil, "few" end
    end
  elseif live and ctx.now - live.ts <= 3600 then
    total, how = live.price + (qty - 1) * math.max(live.price, normal or 0), qty > 1 and "lowest" or "ah"
  elseif normal then total, how = normal * qty, s.external and "auctionator" or "usual" end
  if total then total = math.floor(total + 0.5) end
  if ctx.note then ctx.note(id) end
  local vendor = ForeverHoursDB.vendorBuy[id]
  if vendor then
    vendor = math.floor(vendor * qty + 0.5)
    if not total or vendor <= total then return vendor, "vendor" end
  end
  return total, how
end

-------------------------------------------------------------------- your recipes
-- ForeverHoursDB.recipes[recipeID] = { o, n, r = {...}, c = { [character] = skill line, or true if not known } }
-- (see ns.ReadRecipe)
local byItem, byItemOf, skills

-- The professions this character has now: { [skill line] = true }. Empty while the game hasn't said yet.
local function Skills()
  if skills then return skills end
  skills = {}
  if not (GetProfessions and GetProfessionInfo) then return skills end
  for _, i in pairs({ GetProfessions() }) do   -- pairs: there are gaps where a profession isn't learned
    local line = select(7, GetProfessionInfo(i))
    if line and line ~= 0 then skills[line] = true end
  end
  return skills
end

-- A profession was learned or dropped (this event also comes for every point of skill).
function ns.OnSkills()
  local before = Skills()
  skills = nil
  local same = true
  for line in pairs(Skills()) do same = same and before[line] end
  for line in pairs(before) do same = same and skills[line] end
  if not same then byItem = nil ns.Changed("recipes") end
end

-- Does this character know it? Recipes of a dropped profession stay saved, but don't count.
local function Known(r, me)
  local line = r.c[me]
  return line and (line == true or next(Skills()) == nil or skills[line]) or false
end

local function RecipesFor(id)   -- the recipes this character knows for an item
  local me = ns.CharKey()
  if not byItem or byItemOf ~= me then
    byItem, byItemOf = {}, me
    for _, r in pairs(ForeverHoursDB.recipes) do if r.o and Known(r, me) then byItem[r.o] = byItem[r.o] or {} table.insert(byItem[r.o], r) end end
  end
  return byItem[id]
end

function ns.MyRecipes()
  local out, me = {}, ns.CharKey()
  for id, r in pairs(ForeverHoursDB.recipes) do if Known(r, me) then out[id] = r end end
  return out
end

local function Soulbound(id) return select(14, C_Item.GetItemInfo(id)) == 1 end

-- ctx.oldest = when the oldest listing used was seen. pause: when it runs in a job.
function ns.CraftContext(pause)
  local ctx = ns.Context()
  ctx.recipesFor, ctx.soulbound, ctx.pause = RecipesFor, Soulbound, pause
  ctx.buyPrice = function(id, qty) return ns.BuyPrice(id, qty, ctx) end
  ctx.note = function(id)
    local at, live = ns.ladderAt[id], ns.live[id]
    if at and ctx.now - at <= 3600 then ctx.oldest = math.min(ctx.oldest or at, at) end
    if live and ctx.now - live.ts <= 3600 then ctx.oldest = math.min(ctx.oldest or live.ts, live.ts) end
  end
  return ctx
end

local function Read(id)
  local schematic = ns.Ask(C_TradeSkillUI.GetRecipeSchematic, id, false)
  return ns.ReadRecipe(schematic, 3)   -- 3 = a slot for a currency (Enum.TradeskillSlotDataType)
end

-- Is the history of everything in this recipe worked out? If not, that starts in the background (see ns.Warm).
function ns.WarmRecipe(id)
  local ids, seen = {}, {}
  local function Add(recipe, depth)
    for _, part in ipairs(recipe and recipe.r or {}) do
      for i = 2, #part do
        local item = part[i]
        if not seen[item] then
          seen[item], ids[#ids + 1] = true, item
          if depth < 4 then for _, own in ipairs(RecipesFor(item) or {}) do Add(own, depth + 1) end end
        end
      end
    end
  end
  local recipe = Read(id)
  if recipe and recipe.o then seen[recipe.o], ids[1] = true, recipe.o end
  Add(recipe, 0)
  return ns.Warm(ids)
end

-- One recipe with its cost and profit, for the panel under the crafting window.
function ns.JudgeRecipe(id)
  local recipe = Read(id)
  if not recipe then return nil end
  local ctx = ns.CraftContext()
  local s = recipe.o and ns.StatsOr(ns.Store():Stats(recipe.o, ctx.now), ctx, recipe.o) or nil
  return ns.CraftResult(recipe, s, ctx, recipe.o and ns.VendorPrice(recipe.o) or 0)
end

-- Somebody else's recipes: an NPC's, a linked profession or a guild member's.
local function NotMine()
  local C = C_TradeSkillUI
  return ns.Ask(C.IsNPCCrafting) or ns.Ask(C.IsTradeSkillLinked) or ns.Ask(C.IsTradeSkillGuild) or ns.Ask(C.IsTradeSkillGuildMember)
end

local function OpenSkill()   -- the same number GetProfessionInfo gives, found the way Blizzard's window does
  local info = ns.Ask(C_TradeSkillUI.GetChildProfessionInfo)
  if not info or (info.professionID or 0) == 0 then info = ns.Ask(C_TradeSkillUI.GetBaseProfessionInfo) end
  local line = info and (info.parentProfessionID or info.professionID)
  return line and line ~= 0 and line or true
end

-- Remember every recipe in the crafting window that you know. Runs in the background.
local again
function ns.LearnRecipes()
  if not (C_TradeSkillUI and C_TradeSkillUI.GetFilteredRecipeIDs) or NotMine() then return end
  if ns.JobRunning("recipes") then again = true return end   -- the list changed while it was being read: once more
  if #(ns.Ask(C_TradeSkillUI.GetFilteredRecipeIDs) or {}) == 0 then return end
  ns.Job("recipes", function(pause)
    local db, me, count, changed = ForeverHoursDB.recipes, ns.CharKey(), 0, false
    for _ in pairs(db) do count = count + 1 end
    repeat
      again = false
      local ids, line = {}, OpenSkill()
      for i, id in ipairs(not NotMine() and ns.Ask(C_TradeSkillUI.GetFilteredRecipeIDs) or {}) do ids[i] = id end
      for _, id in ipairs(ids) do
        pause()
        local old = db[id]
        if old and old.c[me] then
          if old.c[me] ~= line and line ~= true then old.c[me], changed = line, true end
        else
          local info = ns.Ask(C_TradeSkillUI.GetRecipeInfo, id)
          if info and info.learned and not info.isDummyRecipe and not info.isGatheringRecipe and not info.isSalvageRecipe and not info.isRecraft
            and not NotMine() then
            local recipe = Read(id)
            if recipe and (old or count < ns.MAX_RECIPES) then
              if not old then count = count + 1 end
              recipe.c = old and old.c or {}
              recipe.c[me] = line
              db[id], changed = recipe, true
            end
          end
        end
      end
    until not again
    if changed then byItem = nil ns.Changed("recipes") end
  end)
end

-- What to look up on the auction house for a recipe: { {k = itemID, need = how many}, ... }, and what a vendor sells.
-- Things you'd make yourself are looked up along with what they're made from, to compare.
function ns.ReagentSearch(result)
  local out, at, vendor = {}, {}, 0
  local function Add(parts)
    for _, p in ipairs(parts) do
      if p.id and p.how == "vendor" then vendor = vendor + 1
      elseif p.id then
        if not at[p.id] then out[#out + 1] = { k = p.id, need = 0 } at[p.id] = out[#out] end
        at[p.id].need = at[p.id].need + p.qty
        if p.parts then Add(p.parts) end
      end
    end
  end
  Add(result.parts)
  return out, vendor
end
