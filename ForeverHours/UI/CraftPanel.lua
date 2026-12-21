-- ForeverHours: a panel under the crafting window: cost, sale price, profit, and a search for the reagents.
-- Created by Baj.
local _, ns = ...

local K, T = ns.UI, ns.Theme
local Money = ns.Money
local panel, current

local HOW = { ah = "auction house now", vendor = "vendor, last price seen", usual = "normal price", auctionator = "Auctionator",
  lowest = "lowest price seen", some = "too few listed, the rest at its normal price", make = "make it yourself" }

local function Name(id) return id and (ns.ItemName(id) or "item " .. id) or "something that can't be bought" end

-- Which prices are missing, in full and in short. r = ns.CraftResult's answer.
function ns.MissingText(r)
  local n, id = #r.missing, r.missing[1]
  local short = n == 1 and "1 price missing" or n .. " prices missing"
  if n > 1 then
    return "prices missing for " .. Name(id) .. (n == 2 and " and " or ", ") .. Name(r.missing[2]) .. (n > 2 and (" and %d more"):format(n - 2) or ""), short
  elseif r.few[id] then return "too few listed: " .. Name(id), "too few reagents listed"
  elseif ns.VENDOR_SOLD[id] then return ("visit a vendor who sells %s once, to learn its price"):format(Name(id)), "visit a vendor to learn a price" end
  return "no price known for " .. Name(id), short
end

-- Every reagent with what it costs, and what the result brings in.
function ns.PartLines(tip, r)
  for _, p in ipairs(r.parts) do
    local why = p.how == "few" and "too few listed" or ns.VENDOR_SOLD[p.id or 0] and "visit a vendor to learn its price" or "price not known"
    K.TipPair(tip, ("%d x %s"):format(p.qty, Name(p.id)),
      p.total and (p.estimate and "~" or "") .. Money(p.total) .. "  " .. T.Color("muted", HOW[p.how] or "") or T.Color("warn", why))
  end
  if r.vendor then
    K.TipPair(tip, "A vendor pays", Money(r.net) .. (r.n ~= 1 and T.Color("muted", " each") or ""))
  elseif r.post then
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
  panel.age = 0
  local ready = not current or ns.WarmRecipe(current)
  if not ready then   -- its history is being read: what's shown for this recipe can stay until then
    if panel.shown == current then return end
    panel.result, panel.shown = nil, nil
    panel.t1:SetText(T.Color("muted", "Working it out..."))
    panel.t2:SetText("")
    panel.search:SetEnabled(false)
    return
  end
  local r = current and ns.JudgeRecipe(current)
  panel.result, panel.shown = r, current
  if not r then
    panel.t1:SetText(T.Color("muted", current and "This one isn't made from items with a price." or "Choose a recipe to see what it costs."))
    panel.t2:SetText("")
    panel.search:SetEnabled(false)
    return
  end
  local about = r.estimate and "~" or ""
  local cost = r.missing[1] ~= nil and (r.cost > 0 and "Costs more than " .. Money(r.cost) or "Cost not known")
    or "Costs " .. about .. Money(r.cost)
  local sale, profit
  if r.net and r.vendor then sale = "a vendor pays " .. Money(r.net * r.n)
  elseif r.net then sale = "brings in " .. about .. Money(math.floor(r.net * r.n)) .. (r.dead and T.Color("warn", " but hardly sells") or "") end
  if r.profit then
    profit = r.profit > 0 and T.Color("good", about .. Money(r.profit) .. " profit") or T.Color("bad", about .. Money(-r.profit) .. " loss")
  end
  local DOT = "  ·  "
  K.Fit(panel.t1, cost .. (sale and DOT .. sale or "") .. (profit and DOT .. profit or ""), cost .. DOT .. (profit or sale or ""))

  local entries, vendor = ns.ReagentSearch(r)
  local point = " Point here for details."
  if r.why == "missing" then
    local full, short = ns.MissingText(r)
    K.Fit(panel.t2, T.Color("warn", "No profit figure: " .. full .. "."), T.Color("warn", "No profit figure: " .. short .. ".") .. point)
  else
    local second
    if r.why == "noitem" then second = "This doesn't make an item, so there's nothing to sell."
    elseif r.why == "soulbound" then second = "It's bound to you, and vendors don't buy it."
    elseif r.why == "nosale" then second = T.Color("warn", "Its sale price isn't known yet. Scan or search for it.")
    elseif r.bound then second = "It's bound to you, so only a vendor buys it."
    elseif r.estimate then second = "~ is an estimate: not every price is a listing from the last hour." .. point
    else second = (vendor > 0 and "Listings from the last hour, and vendors' prices." or "Prices from the last hour.") .. point end
    K.Fit(panel.t2, second .. (ns.ahOpen and "" or "  Open the auction house to search."), second)
  end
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
  panel:SetScript("OnUpdate", function(self, elapsed)   -- once a minute: listings get too old to count on
    self.age = (self.age or 0) + elapsed
    if self.age >= 60 then ns.UpdateCraftPanel() end
  end)
  ns.UpdateCraftPanel()
end

local pending
ns.On("changed", function(what)
  if not panel or not panel:IsVisible() or pending then return end
  pending = true
  C_Timer.After(what == "warm" and 0 or 0.5, function() pending = false ns.UpdateCraftPanel() end)
end)
