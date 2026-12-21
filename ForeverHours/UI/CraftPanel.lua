-- ForeverHours: a panel under the crafting window: cost, sale price, profit, and a search for the reagents.
-- Created by Baj.
local _, ns = ...

local K, T = ns.UI, ns.Theme
local Money = ns.Money
local panel, current

local HOW = { ah = "auction house now", vendor = "vendor", usual = "normal price", auctionator = "Auctionator", make = "make it yourself" }

local function Name(id) return id and (ns.ItemName(id) or "item " .. id) or "something that can't be bought" end

-- "price missing for A and B"
function ns.MissingText(missing)
  local names = {}
  for i, id in ipairs(missing) do if i <= 2 then names[i] = Name(id) end end
  if #missing == 1 and ns.VENDOR_SOLD[missing[1]] then return ("visit a vendor who sells %s once, to learn its price"):format(names[1]) end
  return "no price known for " .. table.concat(names, #missing > 2 and ", " or " and ") .. (#missing > 2 and (" and %d more"):format(#missing - 2) or "")
end

-- Every reagent with what it costs, and what the result brings in.
function ns.PartLines(tip, r)
  for _, p in ipairs(r.parts) do
    K.TipPair(tip, ("%d x %s"):format(p.qty, Name(p.id)),
      p.total and Money(p.total) .. "  " .. T.Color("muted", HOW[p.how] or "") or T.Color("warn", "price not known"))
  end
  if r.post then
    K.TipPair(tip, "Sells for", Money(r.post) .. (r.n ~= 1 and T.Color("muted", " each") or ""))
    K.TipPair(tip, "After the fee and lost deposits", Money(r.net))
  end
end
local function Tip(tip) if panel.result then ns.PartLines(tip, panel.result) end end

local function Build(parent)
  panel = K.Box(parent, "window")
  panel:SetHeight(50)
  panel:EnableMouse(true)
  local icon = panel:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20) icon:SetPoint("LEFT", 10, 0) icon:SetTexture(ns.ICON)
  panel.t1 = K.Line(panel, "normal")
  panel.t1:SetPoint("TOPLEFT", 40, -9) panel.t1:SetPoint("TOPRIGHT", -150, -9)
  panel.t2 = K.Line(panel, "small", "muted")
  panel.t2:SetPoint("TOPLEFT", 40, -28) panel.t2:SetPoint("TOPRIGHT", -150, -28)
  panel.search = K.Button(panel, 128, "Search reagents", "main")
  panel.search:SetPoint("RIGHT", -10, 0)
  panel.search:SetScript("OnClick", function()
    if not panel.result then return end
    local entries = ns.ReagentSearch(panel.result)
    if #entries > 0 and ns.ahOpen then
      ns.OpenAHTab("shop")
      ns.SearchFor(entries, "reagents for " .. panel.title)
    end
  end)
  K.Tip(panel, "What it costs to make", nil, Tip)
end

-- Under the crafting window, or above it when the screen ends there.
local function Place()
  local window = ProfessionsFrame
  local above = (window:GetBottom() or 100) < 54
  if panel.above == above then return end
  panel.above = above
  panel:ClearAllPoints()
  if above then
    panel:SetPoint("BOTTOMLEFT", window, "TOPLEFT", 0, 12)   -- clear of the round portrait
    panel:SetPoint("BOTTOMRIGHT", window, "TOPRIGHT", 0, 12)
  else
    panel:SetPoint("TOPLEFT", window, "BOTTOMLEFT", 0, -2)
    panel:SetPoint("TOPRIGHT", window, "BOTTOMRIGHT", 0, -2)
  end
end

function ns.UpdateCraftPanel()
  if not panel or not panel:IsVisible() then return end
  Place()
  local r = current and ns.JudgeRecipe(current)
  panel.result = r
  if not r then
    panel.t1:SetText(T.Color("muted", current and "This one isn't made from items with a price." or "Choose a recipe to see what it costs."))
    panel.t2:SetText("")
    panel.search:SetEnabled(false)
    return
  end
  local about = r.estimate and "~" or ""
  local cost = r.missing[1] ~= nil and (r.cost > 0 and "Costs more than " .. Money(r.cost) or "Cost not known")
    or "Costs " .. about .. Money(r.cost)
  local sale, second
  if r.net and r.vendor then sale = "a vendor pays " .. Money(r.net * r.n)
  elseif r.net then sale = "brings in " .. about .. Money(math.floor(r.net * r.n)) .. (r.dead and T.Color("warn", " but hardly sells") or "") end
  if r.profit then
    sale = sale .. "  ·  " .. (r.profit > 0 and T.Color("good", about .. Money(r.profit) .. " profit") or T.Color("bad", Money(-r.profit) .. " loss"))
  end
  if r.why == "missing" then second = T.Color("warn", "Can't work out the profit: " .. ns.MissingText(r.missing) .. ".")
  elseif r.why == "noitem" then second = "This doesn't make an item, so there's nothing to sell."
  elseif r.why == "soulbound" then second = "What it makes can't be sold."
  elseif r.why == "nosale" then second = T.Color("warn", "Its sale price isn't known yet. Scan or search for it on the auction house.")
  elseif r.estimate then second = "~ means some prices aren't from the last hour. Point here for details."
  else second = "Prices from the last hour. Point here for details." end
  local entries, vendor = ns.ReagentSearch(r)
  if not ns.ahOpen then second = second .. "  Open the auction house to search." end
  panel.t1:SetText(cost .. (sale and "  ·  " .. sale or ""))
  panel.t2:SetText(second)
  panel.search:SetEnabled((ns.ahOpen and #entries > 0) or false)
  panel.search:SetText(#entries == 0 and vendor > 0 and "All from vendors" or "Search reagents")
end

-- Blizzard's crafting window loads the first time you open a profession.
function ns.AttachCrafting()
  local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
  local form = page and page.SchematicForm
  if not form or panel then return end
  Build(page)
  panel:SetFrameLevel(page:GetFrameLevel() + 20)
  hooksecurefunc(form, "Init", function(_, info)
    current, panel.title = info and info.recipeID, info and info.name or ""
    ns.UpdateCraftPanel()
  end)
  local info = form.GetRecipeInfo and form:GetRecipeInfo()
  current, panel.title = info and info.recipeID, info and info.name or ""
  panel:SetScript("OnShow", ns.UpdateCraftPanel)
  ns.UpdateCraftPanel()
end

local pending
ns.On("changed", function()
  if not panel or not panel:IsVisible() or pending then return end
  pending = true
  C_Timer.After(0.5, function() pending = false ns.UpdateCraftPanel() end)
end)
