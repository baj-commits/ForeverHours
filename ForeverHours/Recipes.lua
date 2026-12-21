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
--   "usual" = its normal price, "auctionator": these are estimates
function ns.BuyPrice(id, qty)
  local ctx = ns.Context()
  local total, how
  local ladder = ns.LadderFor(id)
  if ladder and ladder[1] then total, how = ns.LadderCost(ladder, qty), "ah" end
  local s = ns.StatsOr(ns.Store():Stats(id, ctx.now), ctx, id)
  if not total then
    local live = ns.live[id]
    if live and ctx.now - live.ts <= 3600 then total, how = live.price * qty, "ah"
    elseif s and s.nobs >= ns.MIN_OBS_FOR_USUAL then total, how = ns.RefPrice(s) * qty, s.external and "auctionator" or "usual" end
  end
  local vendor = ForeverHoursDB.vendorBuy[id]
  if vendor then
    vendor = math.floor(vendor * qty + 0.5)
    if not total or vendor <= total then return vendor, "vendor" end
  end
  return total, how
end

-------------------------------------------------------------------- your recipes
-- ForeverHoursDB.recipes[recipeID] = { o, n, r = {...}, c = { [character] = true } } (see ns.ReadRecipe)
local byItem, byItemOf
local function RecipesFor(id)   -- the recipes this character knows for an item
  local me = ns.CharKey()
  if not byItem or byItemOf ~= me then
    byItem, byItemOf = {}, me
    for _, r in pairs(ForeverHoursDB.recipes) do if r.o and r.c[me] then byItem[r.o] = byItem[r.o] or {} table.insert(byItem[r.o], r) end end
  end
  return byItem[id]
end

function ns.MyRecipes()
  local out, me = {}, ns.CharKey()
  for id, r in pairs(ForeverHoursDB.recipes) do if r.c[me] then out[id] = r end end
  return out
end

local function Soulbound(id) return select(14, C_Item.GetItemInfo(id)) == 1 end

function ns.CraftContext()
  local ctx = ns.Context()
  ctx.buyPrice, ctx.recipesFor, ctx.soulbound = ns.BuyPrice, RecipesFor, Soulbound
  return ctx
end

local function Read(id)
  local schematic = ns.Ask(C_TradeSkillUI.GetRecipeSchematic, id, false)
  return schematic, ns.ReadRecipe(schematic, Enum.CraftingReagentType.Basic, 3)
end

-- One recipe with its cost and profit, for the panel under the crafting window.
function ns.JudgeRecipe(id)
  local _, recipe = Read(id)
  if not recipe then return nil end
  local ctx = ns.CraftContext()
  local s = recipe.o and ns.StatsOr(ns.Store():Stats(recipe.o, ctx.now), ctx, recipe.o) or nil
  return ns.CraftResult(recipe, s, ctx, recipe.o and ns.VendorPrice(recipe.o) or 0), recipe
end

-- Remember every recipe in the crafting window that you know. Runs in the background.
function ns.LearnRecipes()
  if not (C_TradeSkillUI and C_TradeSkillUI.GetFilteredRecipeIDs) or ns.JobRunning("recipes") then return end
  if ns.Ask(C_TradeSkillUI.IsNPCCrafting) then return end
  local ids = {}
  for i, id in ipairs(ns.Ask(C_TradeSkillUI.GetFilteredRecipeIDs) or {}) do ids[i] = id end
  ns.Job("recipes", function(pause)
    local db, me, count, changed = ForeverHoursDB.recipes, ns.CharKey(), 0, false
    for _ in pairs(db) do count = count + 1 end
    for _, id in ipairs(ids) do
      pause()
      local info = ns.Ask(C_TradeSkillUI.GetRecipeInfo, id)
      if info and info.learned and not info.isDummyRecipe and not info.isGatheringRecipe and not info.isSalvageRecipe and not info.isRecraft then
        local old = db[id]
        if not (old and old.c[me]) then
          local _, recipe = Read(id)
          if recipe and (old or count < ns.MAX_RECIPES) then
            if not old then count = count + 1 end
            recipe.c = old and old.c or {}
            recipe.c[me] = true
            db[id], changed = recipe, true
          end
        end
      end
    end
    if changed then byItem = nil ns.Changed("recipes") end
  end)
end

-- What to look up on the auction house for a recipe: { {k = itemID, need = how many}, ... }, and what a vendor sells.
function ns.ReagentSearch(result)
  local out, vendor = {}, 0
  for _, p in ipairs(result.parts) do
    if p.id and p.how ~= "vendor" then out[#out + 1] = { k = p.id, need = p.qty }
    elseif p.id then vendor = vendor + 1 end
  end
  return out, vendor
end
