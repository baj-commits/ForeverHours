-- ForeverHours: the button under the auction house window, and the price helper in Blizzard's own sell
-- window. The helper's "Use" button only fills in the price box; you press Post yourself. Created by Baj.
local _, ns = ...

local floor, format = math.floor, string.format
local ACCENT, GOOD, WARN, DIM = ns.ACCENT, ns.GOOD, ns.WARN, ns.DIM
local Money, Tex, Font, FlatButton, HourText = ns.Money, ns.Tex, ns.Font, ns.FlatButton, ns.HourText

local ahButton
local function AHButton()
  local ah = AuctionHouseFrame
  if ah and not ahButton then
    ahButton = CreateFrame("Button", nil, ah)
    ahButton:SetSize(170, 26)
    ahButton:SetPoint("TOPRIGHT", ah, "BOTTOMRIGHT", 0, -2)
    ahButton.bg = Tex(ahButton, "BACKGROUND", 0.055, 0.063, 0.08, 0.95)
    ahButton.bg:SetAllPoints()
    ahButton.line = Tex(ahButton, "BORDER", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    ahButton.line:SetPoint("TOPLEFT") ahButton.line:SetPoint("TOPRIGHT") ahButton.line:SetHeight(1)
    ahButton.hl = Tex(ahButton, "HIGHLIGHT", 1, 1, 1, 0.06)
    ahButton.hl:SetAllPoints()
    ahButton.icon = ahButton:CreateTexture(nil, "ARTWORK")
    ahButton.icon:SetSize(20, 20)
    ahButton.icon:SetPoint("LEFT", 4, 0)
    ahButton.icon:SetTexture(ns.ICON)
    ahButton.text = Font(ahButton, 11)
    ahButton.text:SetPoint("LEFT", ahButton.icon, "RIGHT", 6, 0)
    ahButton:SetScript("OnClick", function() ns.Toggle() end)
    ahButton.text:SetText("|cff4fc3f7Forever|rHours")
    C_Timer.NewTicker(1, function()
      if not ahButton:IsShown() then return end
      local cd = ns.ScanCooldown()
      ahButton.text:SetText("|cff4fc3f7Forever|rHours  " .. (cd > 0 and format("%sscan %d:%02d|r", DIM, floor(cd / 60), cd % 60) or (GOOD .. "scan ready|r")))
    end)
  end
end

-------------------------------------------------------------------- price helper in the AH's own sell window
-- When you put an item into Blizzard's sell window, a small panel suggests a price and how fast it
-- sells. "Use" fills the price box; you still press Post yourself.
local helpers = {}
local function SellHelper(sellFrame)
  if not sellFrame or helpers[sellFrame] then return end
  local p = CreateFrame("Frame", nil, sellFrame)
  p:SetSize(260, 52)
  p:SetPoint("TOPLEFT", sellFrame, "BOTTOMLEFT", 0, -4)
  p.bg = Tex(p, "BACKGROUND", 0.055, 0.063, 0.08, 0.95) p.bg:SetAllPoints()
  p.line = Tex(p, "BORDER", ACCENT[1], ACCENT[2], ACCENT[3], 1)
  p.line:SetPoint("TOPLEFT") p.line:SetPoint("TOPRIGHT") p.line:SetHeight(1)
  p.icon = p:CreateTexture(nil, "ARTWORK") p.icon:SetSize(18, 18) p.icon:SetPoint("TOPLEFT", 6, -6) p.icon:SetTexture(ns.ICON)
  p.t1 = Font(p, 11) p.t1:SetPoint("TOPLEFT", p.icon, "TOPRIGHT", 6, -1) p.t1:SetWidth(170) p.t1:SetWordWrap(false)
  p.t2 = Font(p, 10) p.t2:SetPoint("TOPLEFT", p.t1, "BOTTOMLEFT", 0, -4) p.t2:SetWidth(230) p.t2:SetWordWrap(false)
  p.t2:SetTextColor(0.6, 0.63, 0.7)
  p.use = FlatButton(p, 54, "Use")
  p.use:SetPoint("TOPRIGHT", -6, -6)
  p.use:SetScript("OnClick", function()
    if p.price and sellFrame.PriceInput and sellFrame.PriceInput.SetAmount then
      pcall(sellFrame.PriceInput.SetAmount, sellFrame.PriceInput, p.price)
      if sellFrame.UpdatePostState then pcall(sellFrame.UpdatePostState, sellFrame) end
    end
  end)
  p:Hide()
  helpers[sellFrame] = p
  local function Update(self, itemLocation)
    local loc = itemLocation or (self.GetItem and self:GetItem())
    p.frame, p.loc = self, loc
    local key = loc and ns.KeyFromLocation(loc)
    local ctx = ns.Context()
    local s = key and ns.StatsOr(ns.Store():Stats(key, ns.Now()), ctx, key)
    if not s then
      p.key, p.price = key, nil
      if key then p.t1:SetText("|cff4fc3f7ForeverHours|r: no prices learned yet") p.t2:SetText("Scan the AH to learn this item") p.use:Hide() p:Show()
      else p:Hide() end
      return
    end
    local live = ns.live[key]
    local price, why, _, stale = ns.PostPrice(s, ctx.ladder and ctx.ladder[key], live and ctx.now - live.ts <= 3600 and live.price or nil, ctx)
    p.price, p.key = price, key
    local vend = ns.VendorPrice(key) or 0
    local stack = math.max(1, C_Item and ns.Ask(C_Item.GetStackCount, loc) or 1)
    ns.RememberSlot(key, loc, stack)
    local keep = ns.NetSale(key, s, ctx, price)
    local days = ns.DaysToSell(s, ns.UnitsAhead(ctx.ladder[key], price), stack)
    p.t1:SetText("Post at " .. Money(price) .. DIM .. "  (" .. why .. ")|r")
    local bits = { "you keep ~" .. Money(keep) }
    if s.external then bits[#bits + 1] = ns.ExternalText(s.external, s.extAge, true) end
    if days == math.huge then bits[#bits + 1] = WARN .. "hardly sells here|r"
    elseif days then bits[#bits + 1] = days < 1 and "sells within a day" or format("~%.0f days", days) end
    if vend >= keep and vend > 0 then bits[#bits + 1] = WARN .. "vendor pays more (" .. Money(vend) .. ")|r" end
    local pat = ns.Pattern(s)
    if pat and pat.gapPct >= 3 then bits[#bits + 1] = "priciest " .. HourText(pat.highH, ctx.now) end
    p.t2:SetText(table.concat(bits, " · "))
    p.use:Show()
    -- no recent listings: don't offer to fill in a guess
    if stale then p.use:Disable() else p.use:Enable() end
    p:Show()
  end
  p.Update = Update
  if hooksecurefunc and sellFrame.SetItem then hooksecurefunc(sellFrame, "SetItem", Update) end
  if hooksecurefunc and sellFrame.OnDurationUpdated then
    hooksecurefunc(sellFrame, "OnDurationUpdated", function(self)
      if p:IsShown() then Update(self, p.loc) end
      ns.Changed("bags")   -- My Bags shows what you keep after the deposit too
    end)
  end
  sellFrame:HookScript("OnHide", function() p:Hide() end)
end

-- Fresh listings for an item arrived (you clicked into it, or the sell window loaded them): update.
function ns.OnListingsUpdated(key)
  for _, p in pairs(helpers) do
    if p:IsShown() and ns.Canon(p.key) == key and p.Update then pcall(p.Update, p.frame, p.loc) end
  end
end

function ns.AttachToAH()
  AHButton()
  local ah = AuctionHouseFrame
  if ah then
    pcall(SellHelper, ah.CommoditiesSellFrame)
    pcall(SellHelper, ah.ItemSellFrame)
  end
end
