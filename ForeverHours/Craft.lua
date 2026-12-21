-- ForeverHours: what a recipe costs to make, what it sells for, and the profit. Created by Baj.
-- Pure Lua (no WoW calls). A missing price is never counted as zero: it's listed as missing instead.
local _, ns = ...
ns = ns or {}

local floor, max, min = math.floor, math.max, math.min

-- Supplies that ordinary trade vendors sell. No prices here: they're learned when you visit one. Until then this
-- only lets the addon say where to go for a missing price.
ns.VENDOR_SOLD = {}
for id in ([[2320 2321 4291 8343 14341  3371 3372 8925  2880 3466 3857  2678 2692 3713 159 4289
  2324 2604 2605 6260 2325 4340 4341 4342 6261 10290  4399 4400 10648 10647]]):gmatch("%d+") do ns.VENDOR_SOLD[tonumber(id)] = true end

-- One recipe as saved: { o = item made, n = how many on average, r = { {quantity, itemID, other itemIDs...}, ... } }.
-- schematic is C_TradeSkillUI.GetRecipeSchematic's answer. nil when it doesn't make an item from items.
function ns.ReadRecipe(schematic, basic, currency)
  if not schematic or schematic.isRecraft then return nil end
  local out = { o = schematic.outputItemID, n = max(1, ((schematic.quantityMin or 1) + (schematic.quantityMax or 1)) / 2), r = {} }
  for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
    if slot.required and slot.reagentType == basic then
      local part = { slot.quantityRequired }
      if slot.dataSlotType ~= currency then
        for _, reagent in ipairs(slot.reagents or {}) do if reagent.itemID then part[#part + 1] = reagent.itemID end end
      end
      out.r[#out.r + 1] = part   -- without any itemID: something that can't be priced
    end
  end
  if #out.r == 0 then return nil end
  return out
end

-- What `qty` of an item costs. ctx.buyPrice(id, qty) -> total, how ("ah", "usual", "vendor", "auctionator")
-- or nil. If you know recipes for it (ctx.recipesFor gives a list) and making it is cheaper, or it can't be bought,
-- make it. Returns total, how, whether it's an estimate.
local function PartCost(id, qty, ctx, seen, depth)
  local total, how = ctx.buyPrice(id, qty)
  local estimate = how == "usual" or how == "auctionator"
  local own = depth < 4 and not seen[id] and ctx.recipesFor and ctx.recipesFor(id)
  for _, recipe in ipairs(own or {}) do
    local c = ns.CraftCost(recipe, ctx, seen, depth + 1)
    local made = floor(c.cost * qty / recipe.n + 0.5)
    if c.missing[1] == nil and (not total or made < total) then total, how, estimate = made, "make", c.estimate end
  end
  return total, how, estimate
end

-- { cost, estimate = true if any price isn't today's, missing = { ids }, parts = { {id, qty, total, how}, ... } }
function ns.CraftCost(recipe, ctx, seen, depth)
  seen, depth = seen or {}, depth or 0
  local out = { cost = 0, missing = {}, parts = {}, estimate = false }
  local before = recipe.o and seen[recipe.o]
  if recipe.o then seen[recipe.o] = true end
  for _, part in ipairs(recipe.r) do
    local qty, best = part[1], nil
    for i = 2, #part do   -- any one of these will do: take the cheapest
      local total, how, estimate = PartCost(part[i], qty, ctx, seen, depth)
      if total and (not best or total < best.total) then best = { id = part[i], qty = qty, total = total, how = how, estimate = estimate } end
    end
    if best then
      out.cost = out.cost + best.total
      out.estimate = out.estimate or best.estimate or false
    else
      best = { id = part[2], qty = qty }
      out.missing[#out.missing + 1] = part[2] or false
    end
    out.parts[#out.parts + 1] = best
  end
  if recipe.o then seen[recipe.o] = before end
  return out
end

-- What making it once brings in.
-- { cost, missing, parts, estimate, post (price each), net (each, after the fee and lost deposits), vendor = true if a
--   vendor pays more, profit (nil if anything is unknown), why (the reason there's no profit figure) }
function ns.CraftResult(recipe, s, ctx, vendorSell, key)
  local c = ns.CraftCost(recipe, ctx)
  local r = { cost = c.cost, missing = c.missing, parts = c.parts, estimate = c.estimate, n = recipe.n, id = key or recipe.o }
  vendorSell = vendorSell or 0
  if not recipe.o then r.why = "noitem" return r end
  if ctx.soulbound and ctx.soulbound(recipe.o) then r.why = "soulbound" return r end
  if s and s.nobs >= ns.MIN_OBS_FOR_USUAL then
    local live = ctx.live and ctx.live[r.id]
    r.post = ns.PostPrice(s, ctx.ladder and ctx.ladder[r.id], live and ctx.now - live.ts <= 3600 and live.price or nil, ctx)
    r.net = ns.NetSale(r.id, s, ctx, r.post)
    r.dead = ns.DoesNotSell(s)
    r.turn = s.turn
    if s.external or s.turn == nil then r.estimate = true end
  end
  -- a vendor pays more, or is the only sale that's certain (and it covers the cost)
  if vendorSell > 0 and vendorSell >= (r.net or 0) and (r.net or vendorSell * recipe.n > c.cost) then r.net, r.vendor = vendorSell, true end
  if not r.net then r.why = "nosale" return r end
  if c.missing[1] ~= nil then r.why = "missing" return r end
  r.profit = floor(r.net * recipe.n - c.cost + 0.5)
  return r
end

-- The Crafting list: what pays best per day first, then recipes that can't be judged yet.
-- recipes = { [recipeID] = recipe }, statsOf(id) and vendorOf(id) look an item up.
function ns.BuildCraft(recipes, statsOf, vendorOf, ctx, pause)
  local out, best = {}, {}
  local ids = {}
  for id in pairs(recipes) do ids[#ids + 1] = id end
  for _, id in ipairs(ids) do
    if pause then pause() end
    local recipe = recipes[id]
    if recipe and recipe.o then
      local s = ns.StatsOr(statsOf(recipe.o), ctx, recipe.o)
      local r = ns.CraftResult(recipe, s, ctx, vendorOf(recipe.o))
      r.recipe, r.craft = id, true
      if s then
        local pat = ns.Pattern(s)
        if pat then for k, v in pairs(pat) do r[k] = v end end
      end
      local keep = false
      if r.profit then
        -- how many a day you could sell: a quarter of the market, as on the Farming list. A vendor takes any number.
        r.share = r.vendor and 20 or s.turn and min(s.turn * 0.25, max(1, ns.Absorb(s))) or nil
        r.perDay = r.share and floor(r.profit * r.share / recipe.n) or nil
        keep = r.profit > 0 and (r.vendor or not r.dead)
        r.score = r.perDay and r.perDay * (s and s.conf or 1) or r.profit / 1e6
      elseif r.why == "missing" then keep, r.score = true, -1e6 - #r.missing end
      -- two recipes for the same item: only the better one
      local other = best[recipe.o]
      if keep and (not other or r.score > other.score) then best[recipe.o] = r end
    end
  end
  for _, r in pairs(best) do out[#out + 1] = r end
  ns.Sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end, pause)
  return out
end

-- What `qty` units cost from a list of listings { {price, count}, ... }, cheapest first. If fewer are listed, the
-- rest is counted at the last price; second result: how many are really there.
function ns.LadderCost(ladder, qty)
  local total, got, last = 0, 0, nil
  for _, u in ipairs(ladder) do
    if got >= qty then break end
    local n = min(u[2], qty - got)
    total, got, last = total + n * u[1], got + n, u[1]
  end
  if not last then return nil, 0 end
  return total + (qty - got) * last, got
end

-------------------------------------------------------------------- what should I do right now?
-- Picks the best few things out of the other lists. Every row is one of theirs, plus `tab` (which list it came
-- from, so it's drawn the same way) and `verb`. from = { undercut, deals, sell, shop, craft, farm }.
local PLAN = {   -- list, verb, how many at most, which rows count
  { "deals", "Buy", 2, function(r, ctx) return ctx.now - r.ts <= 3600 end },
  { "undercut", "Cancel", 1, function() return true end },
  { "sell", "Sell", 2, function(r) return (r.advice == "now" or r.advice == "vendor") and r.value > 0 end },
  { "shop", "Buy", 1, function(r) return r.cheapNow end },
  { "craft", "Craft", 2, function(r) return r.profit ~= nil and r.profit > 0 end },
  { "farm", "Farm", 2, function(r) return r.perDay > 0 end },
}
function ns.BuildNow(from, ctx)
  local out, seen = {}, {}
  for _, p in ipairs(PLAN) do
    local n = 0
    for _, r in ipairs(from[p[1]] or {}) do
      if n >= p[3] then break end
      if not r.nodata and not r.unknown and not seen[r.id] and p[4](r, ctx) then
        local row = {}
        for k, v in pairs(r) do row[k] = v end
        row.tab, row.verb = p[1] == "undercut" and "sell" or p[1], p[2]
        out[#out + 1], seen[r.id], n = row, true, n + 1
      end
    end
  end
  return out
end

return ns
