-- ForeverHours: the Selling tab on the auction house. Created by Baj.
local _, ns = ...

local K, T = ns.UI, ns.Theme
local Money = ns.Money
local max, min = math.max, math.min

local page = { depends = { bags = true, sell = true, prices = true, settings = true, house = true, mine = true } }
local f = {}
local showHidden, edited, listings = false, false, {}
local guard = K.Guard()
local suggested, why, stale

local DURATIONS = { { 1, "12 hours" }, { 2, "24 hours" }, { 3, "48 hours" } }

-------------------------------------------------------------------- the bag list
local rows = {}
local function Rows(ctx)
  local hiddenCount
  rows, hiddenCount = ns.SellItems(f.filter:GetText(), showHidden)
  local st, cold = ns.Store(), {}
  for _, b in ipairs(rows) do
    if st:HasStats(b.id, ctx.now) then
      b.price = ns.SuggestPrice(b.id, ctx)
      b.total = b.price and b.price * b.count or nil
    else cold[#cold + 1] = b.id end
  end
  if #cold > 0 and not ns.JobRunning("bagprices") then   -- work these out in small steps, then fill them in
    ns.Job("bagprices", function(pause)
      for _, id in ipairs(cold) do pause() st:Stats(id, ctx.now) end
      ns.Changed("bags")
    end)
  end
  f.hiddenBox.label:SetText(hiddenCount > 0 and ("Show hidden (%d)"):format(hiddenCount) or "Show hidden")
  return rows
end

local function Pick(b)
  edited = false
  listings = {}
  guard:Reset()
  ns.PickItem(b)
end

local function BuildBags(parent)
  local box = K.Box(parent, "panel")
  box:SetWidth(262)
  box:SetPoint("TOPLEFT") box:SetPoint("BOTTOMLEFT")
  f.filter = K.Input(box, 246, "Filter your bags")
  f.filter:SetPoint("TOPLEFT", 8, -8)
  f.filter.OnEdit = function() page:refresh({ bags = true }) end
  f.bags = K.Table(box, {
    id = "bags",
    columns = {
      { key = "name", title = "Item", flex = true, width = 90, fixed = true, text = function(r) return (r.hidden and T.Color("muted", "(hidden) ")
        or "") .. (r.name or "...") end,
        sort = function(r) return r.name end, item = function(r) return ns.ItemLook(r.icon, r.quality) end },
      { key = "count", title = "Have", width = 40, justify = "RIGHT", text = function(r) return r.count end,
        sort = function(r) return r.count end, descFirst = true },
      { key = "price", title = "Post at", width = 78, justify = "RIGHT", text = function(r) return r.price and Money(r.price) or T.Color("muted", "?") end,
        sort = function(r) return r.price end, descFirst = true },
      { key = "total", title = "Together", width = 78, justify = "RIGHT", off = true, text = function(r) return r.total and Money(r.total) or "" end,
        sort = function(r) return r.total end, descFirst = true },
      { key = "vendor", title = "Vendor", width = 70, justify = "RIGHT", off = true, text = function(r) return r.vendor > 0 and Money(r.vendor) or "" end,
        sort = function(r) return r.vendor end },
    },
    empty = "Nothing in your bags that can be sold here.",
    selected = function(r) return ns.sell.item and r.id == ns.sell.item.key end,
    enter = function(r, line) ns.ItemTip(line, r.id, ns.Ask(C_Item.GetItemLink, r.loc)) end,
    click = function(r, _, button)
      if button == "RightButton" then
        K.Menu(f.bags, { { text = r.name or "Item", title = true },
          { text = r.hidden and "Show it again" or "Hide this item", onClick = function() ns.HideItem(r.id, not r.hidden) end } }, 170)
      else Pick(r) end
    end,
  })
  f.bags:SetPoint("TOPLEFT", 8, -38)
  f.bags:SetPoint("BOTTOMRIGHT", -8, 34)
  f.hiddenBox = K.Check(box, "Show hidden", function() return showHidden end, function(v) showHidden = v page:refresh({ bags = true }) end)
  f.hiddenBox:SetPoint("BOTTOMLEFT", 8, 9)
  f.hiddenBox:SetWidth(150)
  K.Tip(f.hiddenBox, "Hidden items", "Right-click an item to hide it here, or to show it again.")
end

-------------------------------------------------------------------- the auction being made
local function Edited() guard:Reset() ns.DropPending() end   -- something changed: start again

local function Quantity() return max(0, min(f.qty:Get() or 0, ns.sell.item and ns.sell.item.max or 0)) end

local function GuardKey(price, qty, duration) return table.concat({ tostring(ns.sell.item.key), price, qty, duration }, "|") end

local function PostClick()
  local item = ns.sell.item
  if not item then return end
  if ns.sell.pending then ns.ConfirmPost() return end
  local price, qty, duration = ns.RoundPrice(f.price:Get(), { step = ns.PriceStep() }), Quantity(), ns.SellDuration()
  if f.price:Get() <= 0 or qty < 1 then return end
  local sum = ns.SaleSummary(item, price, qty, duration, ns.Context())
  if not guard:Go(GuardKey(price, qty, duration), #sum.warnings > 0) then page:refresh({}) return end
  ns.Post(item, price, qty, duration)
end

local function Line(parent, y, label)
  local l = K.Font(parent, "small", "muted")
  l:SetPoint("TOPLEFT", 12, y - 5)
  l:SetText(label)
  return l
end

local function BuildForm(parent)
  local box = K.Box(parent, "panel")
  box:SetPoint("TOPLEFT", 270, 0) box:SetPoint("TOPRIGHT")
  box:SetHeight(292)
  f.form = box
  f.icon = box:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(34, 34) f.icon:SetPoint("TOPLEFT", 12, -10)
  f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  f.name = K.Line(box, "big")
  f.name:SetPoint("TOPLEFT", 54, -10) f.name:SetPoint("TOPRIGHT", -12, -10)
  f.normal = K.Line(box, "small", "muted")
  f.normal:SetPoint("TOPLEFT", 54, -30) f.normal:SetPoint("TOPRIGHT", -12, -30)

  Line(box, -56, "Suggested")
  f.suggest = K.Line(box, "normal")
  f.suggest:SetPoint("TOPLEFT", 100, -60) f.suggest:SetWidth(300)
  f.use = K.Button(box, 84, "Use this")
  f.use:SetPoint("TOPRIGHT", -12, -54)
  f.use:SetScript("OnClick", function() edited = false Edited() page:refresh({}) end)
  K.Tip(f.use, "Use the suggested price", "Fills in the price. It doesn't post anything.")

  Line(box, -86, "Price each")
  f.price = K.MoneyInput(box)
  f.price:SetPoint("TOPLEFT", 100, -84)
  f.price.OnEdit = function() edited = true Edited() page:refresh({}) end
  f.rule = K.Dropdown(box, 176, function()
    return { { "step", ns.PriceStep() == 100 and "Undercut by 1 silver" or "Undercut by 1 copper" },
      { "percent", ("Undercut by %d%%"):format(ns.Setting("undercutPct")) },
      { "fixed", "Undercut by " .. Money(ns.Setting("undercutFixed")) }, { "match", "Match the lowest" } }
  end, function() return ns.Setting("undercutMode") end, function(v)
    ForeverHoursDB.settings.undercutMode = v edited = false Edited() ns.Changed("settings") end)
  f.rule:SetPoint("TOPRIGHT", -12, -83)

  Line(box, -116, "Quantity")
  f.qty = K.Number(box, 62)
  f.qty:SetPoint("TOPLEFT", 100, -114)
  f.qty.OnEdit = function() Edited() page:refresh({}) end
  f.max = K.Button(box, 74, "All")
  f.max:SetHeight(22)
  f.max:SetPoint("LEFT", f.qty, "RIGHT", 6, 0)
  f.max:SetScript("OnClick", function() if ns.sell.item then f.qty:Set(tostring(ns.sell.item.max)) Edited() page:refresh({}) end end)
  f.qtyNote = K.Line(box, "small", "muted")
  f.qtyNote:SetPoint("LEFT", f.max, "RIGHT", 8, 0) f.qtyNote:SetWidth(244)

  Line(box, -146, "Duration")
  f.duration = K.Dropdown(box, 142, function() return DURATIONS end, ns.SellDuration, function(v)
    ForeverHoursDB.settings.duration = v Edited() ns.Changed("settings")
  end)
  f.duration:SetPoint("TOPLEFT", 100, -143)

  local line = K.Tex(box, "BORDER", "border")
  line:SetPoint("TOPLEFT", 12, -174) line:SetPoint("TOPRIGHT", -12, -174) line:SetHeight(1)
  f.sums = {}
  for i, s in ipairs({ { "keep", "You keep" }, { "fee", "Auction fee" }, { "deposit", "Deposit" }, { "days", "Sells" } }) do
    local x = 12 + (i - 1) * 122
    local l = K.Font(box, "tiny", "muted")
    l:SetPoint("TOPLEFT", x, -182) l:SetText(s[2])
    local v = K.Line(box, "normal")
    v:SetPoint("TOPLEFT", x, -196) v:SetWidth(118)
    f.sums[s[1]] = v
  end
  f.warn = K.Font(box, "small", "warn")
  f.warn:SetPoint("TOPLEFT", 12, -216) f.warn:SetPoint("TOPRIGHT", -12, -216)
  f.warn:SetHeight(32) f.warn:SetJustifyV("TOP") f.warn:SetMaxLines(2)
  f.post = K.Button(box, 190, "Post", "main")
  f.post:SetPoint("BOTTOMLEFT", 12, 10)
  f.post:SetScript("OnClick", PostClick)
  f.next = K.Check(box, "Then pick the next item", function() return ns.Setting("sellNext") end, function(v) ForeverHoursDB.settings.sellNext = v end)
  f.next:SetPoint("LEFT", f.post, "RIGHT", 14, 0)

  f.none = K.Font(parent, "normal", "muted", "CENTER")
  f.none:SetPoint("TOPLEFT", box, "TOPLEFT", 40, -90) f.none:SetPoint("TOPRIGHT", box, "TOPRIGHT", -40, -90)
  f.none:SetSpacing(4)
end

local function BuildMarket(parent)
  local box = K.Box(parent, "panel")
  box:SetPoint("TOPLEFT", 270, -300) box:SetPoint("BOTTOMRIGHT")
  f.market = box
  f.chart = ns.ItemChart(box, 264)
  f.chart:SetPoint("TOPLEFT", 10, -26)
  local a = K.Font(box, "small", "muted")
  a:SetPoint("TOPLEFT", 10, -8) a:SetText("Lowest price, last 14 days")
  local b = K.Font(box, "small", "muted")
  b:SetPoint("TOPLEFT", 284, -8) b:SetText("For sale now (click to match)")
  f.offers = K.Table(box, {
    id = "sellOffers", row = 18,
    columns = {
      { key = "unit", title = "Each", flex = true, justify = "RIGHT", fixed = true, text = function(r) return Money(r.unit) end },
      { key = "qty", title = "Listed", width = 56, justify = "RIGHT", fixed = true, text = function(r) return r.qty end },
      { key = "own", title = "", width = 44, fixed = true, text = function(r) return r.own and T.Color("accent", "yours") or "" end },
    },
    empty = function() return ns.sell.item and (listings.loaded and "None for sale." or "Loading...") or "" end,
    click = function(r) edited = true f.price:Set(r.unit) Edited() page:refresh({}) end,
  })
  f.offers:SetPoint("TOPLEFT", 284, -24)
  f.offers:SetPoint("BOTTOMRIGHT", -8, 8)
end

-------------------------------------------------------------------- the page
function page:build(parent)
  BuildBags(parent)
  BuildForm(parent)
  BuildMarket(parent)
end

local function RefreshForm(ctx)
  local S, item = ns.sell, ns.sell.item
  f.form:SetShown(item ~= nil) f.market:SetShown(item ~= nil)
  f.none:SetShown(item == nil)
  if not item then
    f.none:SetText((S.note and T.Color(S.noteColor or "muted", S.note) .. "\n\n" or "") .. "Pick an item on the left, or right-click one in your bags.")
    return
  end
  local icon, r, g, b = ns.ItemLook(item.icon, item.quality)
  f.icon:SetTexture(icon)
  f.name:SetText(item.name or "...")
  if r then f.name:SetTextColor(r, g, b) else K.TextColor(f.name, "text") end
  local s, _
  suggested, why, s, _, stale = ns.SuggestPrice(item.key, ctx)
  f.normal:SetText(ns.NormalText(s))
  f.suggest:SetText(suggested and Money(suggested) .. T.Color("muted", "  " .. why) or T.Color("muted", why))
  f.use:SetEnabled(suggested ~= nil and edited)
  f.price:SetCopperShown(ns.PriceStep() == 1)
  if not edited and not S.pending then f.price:Set(suggested) end   -- never under a waiting confirmation
  f.rule:Update() f.duration:Update() f.next:Update()
  if f.for_ ~= item then   -- a different item: suggest how many
    f.for_ = item
    local n, limited = ns.SuggestQuantity(item, s)
    f.qty:Set(tostring(n))
    f.limited = limited
  end
  local qty, price, duration = Quantity(), f.price:Get(), ns.SellDuration()
  f.max:SetText(("All (%d)"):format(item.max))
  f.qtyNote:SetText(f.limited and s and s.turn and qty <= ns.Sellable(s) and ("about what sells in %d days"):format(ns.SATURATED_DAYS)
    or (f.qty:Get() or 0) > item.max and T.Color("warn", ("you only have %d"):format(item.max)) or "")
  local ready = price > 0 and qty > 0 and item.known
  local sum = ready and ns.SaleSummary(item, ns.RoundPrice(price, ctx), qty, duration, ctx)
  f.sums.keep:SetText(sum and Money(sum.keep) or "-")
  f.sums.fee:SetText(sum and Money(sum.fee) .. T.Color("muted", (" (%d%%)"):format(ctx.cutPct)) or "-")
  f.sums.deposit:SetText(sum and (sum.depositEstimate and "~" or "") .. Money(sum.deposit) or "-")
  f.sums.days:SetText(not sum and "-" or not sum.days and T.Color("muted", "not known yet") or sum.days == math.huge and T.Color("warn", "hardly ever")
    or sum.days < 1 and "within a day" or ("in ~%.0f days"):format(sum.days))
  local armed = sum and guard:IsArmed(GuardKey(ns.RoundPrice(price, ctx), qty, duration))
  local kind, label = "main", "Post"
  if S.pending then label, kind = "Confirm", "danger"
  elseif armed then label, kind = "Post it anyway", "danger"
  elseif sum then label = ("Post %d for %s"):format(qty, Money(sum.total)) end
  f.post:SetText(label) f.post:SetKind(kind)
  local can = ready and not S.busy or S.pending ~= nil
  if sum and not S.pending and not sum.depositEstimate and sum.deposit > GetMoney() then can = false end
  if can ~= f.post:IsEnabled() then f.post:SetEnabled(can) end
  local text, color = nil, "warn"
  if S.pending then text = S.note
  elseif sum and sum.warnings[1] then
    text = sum.warnings[1][2] .. (sum.warnings[2] and " " .. sum.warnings[2][2] or "") .. (armed and " Press again to post it anyway." or "")
  elseif sum and sum.deposit > GetMoney() then text, color = "You don't have enough gold for the deposit.", "bad"
  elseif S.note then text, color = S.note, S.noteColor
  elseif stale then text = "No recent listings seen, so this price is a guess."
  elseif not item.known then text = "The game hasn't loaded this item yet. Pick it again in a moment." end
  f.warn:SetText(T.Color(color or "muted", text or ""))
  f.chart:Set(item.key, s)
  f.offers:SetRows(listings, true)
end

function page:refresh(what)
  local ctx = ns.Context()
  if what.bags or what.open or what.settings or what.house then f.bags:SetRows(Rows(ctx), true) end
  -- the item may have been sold or moved out of the bags
  local item = ns.sell.item
  if item and (what.bags or what.open) then
    local still
    for _, b in ipairs(rows) do if b.id == item.key then still = b end end
    if still then
      item.loc, item.count = still.loc, still.count
      item.max = ns.Ask(C_AuctionHouse.GetAvailablePostCount, still.loc) or still.count
    elseif not ns.sell.busy and f.filter:GetText() == "" then ns.DropPending() ns.sell.item = nil end
  end
  RefreshForm(ctx)
end

function page:listings(key)
  local item = ns.sell.item
  for _, b in ipairs(rows) do   -- its price in the list too
    if b.id == key then
      b.price = ns.SuggestPrice(key, ns.Context())
      b.total = b.price and b.price * b.count or nil
    end
  end
  if item and item.key == key then
    listings = ns.Listings(item.itemKey)
    listings.loaded = true
    self:refresh({})
  end
end

function page:tick()
  if ns.sell.busy and GetTime() - ns.sell.busy > 10 then
    if ns.sell.series then ns.StopSeries("No more news from the auction house.") return end
    ns.sell.busy = nil
    ns.sell.note, ns.sell.noteColor = "No answer from the auction house. Look at your auctions before posting again.", "warn"
    self:refresh({ bags = true })
  end
end
function page:close() Edited() end

-- Posted: choose the next item in the list if you want that. Choosing only looks up its listings.
ns.On("posted", function(key)
  guard:Reset()
  local item = ns.sell.item
  if not item or item.key ~= key then return end
  local at
  for i, b in ipairs(rows) do if b.id == key then at = i end end
  local list = f.bags and f.bags.sorted or rows
  for i, b in ipairs(list) do if b.id == key then at = i end end
  local note, color = ns.sell.note, ns.sell.noteColor
  if ns.Setting("sellNext") and ns.ahTab == "sell" then
    Pick(at and (list[at + 1] or at > 1 and list[1]) or nil)
  else
    Pick(nil)
  end
  ns.sell.note, ns.sell.noteColor = note, color
  ns.Changed("sell")
end)

-- An item was right-clicked in your bags while this tab was open.
ns.On("pick", function(loc)
  local key = ns.KeyFromLocation(loc)
  f.filter:Set("")
  page:refresh({ bags = true })
  for _, b in ipairs(rows) do if b.id == key then Pick(b) return end end
end)

ns.AddPage("sell", page)
