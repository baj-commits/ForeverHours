-- ForeverHours: the Shopping tab on the auction house. Created by Baj.
local _, ns = ...

local K, T = ns.UI, ns.Theme
local Money = ns.Money
local max, min = math.max, math.min

local listIndex = 1
local picked                -- the search result being looked at
local listings, choice = {}, nil   -- its listings, and the chosen one (gear)
local filters = {}          -- the filter box: same fields as a list entry
local guard = K.Guard()

local page = { depends = { lists = true, watch = true, results = true, judged = true, buy = true, prices = true, settings = true, house = true } }
local f = {}                -- the page's controls

local function Entries() return ns.ListItems(listIndex) end

-------------------------------------------------------------------- the search box and its filters
local CLASSES = { 2, 4, 1, 0, 7, 9, 5, 6, 11, 12, 15 }   -- weapons, armour, bags, consumables, trade goods, recipes...
local function ClassChoices()
  local out = { { false, "Any category" } }
  for _, c in ipairs(CLASSES) do
    local name = C_Item.GetItemClassInfo(c)
    if name and name ~= "" then out[#out + 1] = { c, name } end
  end
  return out
end
local function SubChoices()
  local out = { { false, "Any type" } }
  if filters.class then
    for s = 0, 20 do
      local name = C_Item.GetItemSubClassInfo(filters.class, s)
      if name and name ~= "" then out[#out + 1] = { s, name } end
    end
  end
  return out
end
local function QualityChoices()
  local out = { { false, "Any quality" } }
  for q = 0, 5 do out[#out + 1] = { q, ns.QualityName(q) } end
  return out
end

local FIELDS = { "qmin", "qmax", "lmin", "lmax", "imin", "imax", "pmin", "pmax", "class", "sub" }

-- The search box and filters as a list entry; nil if there's nothing to search for.
local function Typed()
  local e = { t = ns.CleanText(f.search:GetText()), exact = f.exact.on or nil }
  local quoted = e.t:match('^"(.+)"$')
  if quoted then e.t, e.exact = quoted, true end
  for _, k in ipairs(FIELDS) do e[k] = filters[k] or nil end
  if e.t == "" and not (e.class or e.qmin or e.lmin or e.imin) then return nil end
  return e
end

local function CountFilters()
  local n = 0
  for _, k in ipairs({ { "qmin", "qmax" }, { "lmin", "lmax" }, { "imin", "imax" }, { "pmin", "pmax" }, { "class" } }) do
    if filters[k[1]] or k[2] and filters[k[2]] then n = n + 1 end
  end
  return n
end

local function ShowFilterCount()
  local n = CountFilters()
  f.filterBtn:SetText(n > 0 and T.Color("accent", "Filters (" .. n .. ")") or "Filters")
end

local function SearchTyped()
  local e = Typed()
  if not e then
    f.status:SetText(T.Color("warn", "Type a name, or choose a category, quality or level first."))
    return
  end
  picked = nil
  ns.SearchFor({ e }, ns.EntryLabel(e))
end

local function BuildFilters(parent)
  local box = K.Box(parent, "panel")
  box:SetSize(330, 206)
  box:SetFrameLevel(parent:GetFrameLevel() + 40)
  box:EnableMouse(true)
  box:Hide()
  local y = -12
  local function Label(text)
    local l = K.Font(box, "small", "muted")
    l:SetPoint("TOPLEFT", 12, y - 5)
    l:SetText(text)
  end
  local drops, numbers = {}, {}
  Label("Category")
  local class = K.Dropdown(box, 112, ClassChoices, function() return filters.class or false end, function(v)
    filters.class, filters.sub = v or nil, nil
    drops[2]:Update() ShowFilterCount()
  end)
  class:SetPoint("TOPLEFT", 90, y)
  local sub = K.Dropdown(box, 112, SubChoices, function() return filters.sub or false end, function(v) filters.sub = v or nil end)
  sub:SetPoint("LEFT", class, "RIGHT", 4, 0)
  drops[1], drops[2] = class, sub
  y = y - 32
  Label("Quality")
  local q1 = K.Dropdown(box, 112, QualityChoices, function() return filters.qmin or false end, function(v)
    filters.qmin = v or nil
    if filters.qmax and v and filters.qmax < v then filters.qmax = v drops[4]:Update() end
    ShowFilterCount()
  end)
  q1:SetPoint("TOPLEFT", 90, y)
  local q2 = K.Dropdown(box, 112, function() local c = QualityChoices() c[1][2] = "or better" return c end,
    function() return filters.qmax or false end, function(v) filters.qmax = v or nil ShowFilterCount() end)
  q2:SetPoint("LEFT", q1, "RIGHT", 4, 0)
  drops[3], drops[4] = q1, q2
  local function Range(text, a, b)
    y = y - 32
    Label(text)
    local lo, hi = K.Number(box, 54, "from"), K.Number(box, 54, "to")
    lo:SetPoint("TOPLEFT", 90, y) hi:SetPoint("LEFT", lo, "RIGHT", 4, 0)
    lo.nextInput, hi.nextInput = hi, lo
    for _, p in ipairs({ { lo, a }, { hi, b } }) do
      local e, key = p[1], p[2]
      e.OnEdit = function(self) filters[key] = self:Get() ShowFilterCount() end
      e.OnEnter = SearchTyped
      numbers[#numbers + 1] = { e, key }
    end
  end
  Range("Needs level", "lmin", "lmax")
  Range("Item level", "imin", "imax")
  -- prices in gold, with decimals
  y = y - 32
  Label("Price (gold)")
  local lo, hi = K.Input(box, 54, "from"), K.Input(box, 54, "to")
  lo:SetPoint("TOPLEFT", 90, y) hi:SetPoint("LEFT", lo, "RIGHT", 4, 0)
  lo.nextInput, hi.nextInput = hi, lo
  for _, p in ipairs({ { lo, "pmin" }, { hi, "pmax" } }) do
    p[1].OnEdit = function(self)
      local n = tonumber((self:GetText():gsub(",", ".")))
      filters[p[2]] = n and n >= 0 and math.floor(n * 10000 + 0.5) or nil
      ShowFilterCount()
    end
    p[1].OnEnter = SearchTyped
  end
  local clear = K.Button(box, 88, "Clear all")
  clear:SetPoint("BOTTOMRIGHT", -12, 12)
  clear:SetScript("OnClick", function()
    filters = {}
    for _, d in ipairs(drops) do d:Update() end
    for _, n in ipairs(numbers) do n[1]:Set("") end
    lo:Set("") hi:Set("")
    ShowFilterCount()
  end)
  return box
end

-------------------------------------------------------------------- lists: the left column
local function ListMenu(owner)
  local lists = ns.Lists()
  local starred = listIndex == 1
  local items = {
    { text = "New list...", onClick = function()
      K.Dialog({ title = "New list", note = "What should it be called?", button = "Create", onOk = function(name)
        listIndex = ns.NewList(name) or listIndex
        page:refresh({})
      end })
    end },
  }
  local function Add(text, fn) items[#items + 1] = { text = text, onClick = fn } end
  Add("Rename...", function()
    local list = lists[listIndex]   -- the one the question is about, whatever is chosen when it's answered
    K.Dialog({ title = "Rename list", text = list.name, button = "Rename", onOk = function(name)
      for i, l in ipairs(ns.Lists()) do if l == list then ns.RenameList(i, name) return end end
    end })
  end)
  if not starred then
    if listIndex > 2 then Add("Move up", function() listIndex = ns.MoveList(listIndex, -1) end) end
    if listIndex < #lists then Add("Move down", function() listIndex = ns.MoveList(listIndex, 1) end) end
  end
  Add("Import from text...", function()
    K.Dialog({ title = "Import lists", multi = true, button = "Import", onOk = function(text)
      local n, bad = ns.ImportLists(text)
      if n > 0 then listIndex = #ns.Lists() - n + 1 end
      f.status:SetText((n > 0 and ("Imported %d list%s."):format(n, n == 1 and "" or "s") or "Nothing to import found.")
        .. (bad > 0 and (" %d lines made no sense and were skipped."):format(bad) or ""))
      page:refresh({})
    end, note = "Paste a list here: one item name per line, or text copied from another player's list." })
  end)
  Add("Export as text...", function()
    K.Dialog({ title = "Export: " .. lists[listIndex].name, multi = true, readonly = true, button = "Done", text = ns.ExportList(listIndex),
      note = "Press Ctrl+C to copy." })
  end)
  if not starred then
    Add(T.Color("bad", "Delete list..."), function()
      K.Menu(owner, {
        { text = ("Delete \"%s\"?"):format(lists[listIndex].name), title = true },
        { text = T.Color("bad", "Yes, delete it"), onClick = function()
          if ns.DeleteList(listIndex) then listIndex = max(1, listIndex - 1) page:refresh({}) end end },
        { text = "No, keep it", onClick = function() end },
      }, 190)
    end)
  end
  K.Menu(owner, items, 190)
end

local function BuildLists(parent)
  local box = K.Box(parent, "panel")
  box:SetWidth(196)
  box:SetPoint("TOPLEFT") box:SetPoint("BOTTOMLEFT")
  f.pick = K.Dropdown(box, 140, function()
    local out = {}
    for i, l in ipairs(ns.Lists()) do out[i] = { i, l.name } end
    return out
  end, function() return listIndex end, function(i) listIndex = i f.entries.offset = 0 page:refresh({}) end)
  f.pick:SetPoint("TOPLEFT", 8, -8)
  f.more = K.Button(box, 36, "...")
  f.more:SetPoint("LEFT", f.pick, "RIGHT", 4, 0)
  f.more:SetScript("OnClick", function(self) ListMenu(self) end)
  K.Tip(f.more, "This list", "New, rename, move, delete, import and export.")
  f.entries = K.Table(box, {
    id = "entries", row = 20,
    columns = { { key = "name", title = "Item or search", flex = true, fixed = true, text = function(r) return r.label end } },
    empty = function()
      return listIndex == 1 and "Nothing starred yet. Star an item with the button below the results, or in the main window."
        or "This list is empty. Search for something, then press Add to list."
    end,
    click = function(r, _, button)
      if button == "RightButton" then
        K.Menu(f.entries, { { text = r.label, title = true }, { text = "Remove from list", onClick = function() ns.RemoveFromList(listIndex, r.e) end } }, 180)
      else picked = nil ns.SearchFor({ r.e }, r.label) end
    end,
  })
  f.entries:SetPoint("TOPLEFT", 8, -40)
  f.entries:SetPoint("BOTTOMRIGHT", -8, 72)
  local hint = K.Font(box, "tiny", "muted")
  hint:SetPoint("BOTTOMLEFT", 8, 40) hint:SetPoint("BOTTOMRIGHT", -8, 40)
  hint:SetText("Click: search just that one. Right-click: remove.")
  hint:SetHeight(26)
  f.searchList = K.Button(box, 180, "Search this list", "main")
  f.searchList:SetPoint("BOTTOMLEFT", 8, 8)
  f.searchList:SetScript("OnClick", function()
    if ns.search.running then ns.StopSearch() return end
    picked = nil
    ns.SearchFor(Entries(), ns.Lists()[listIndex].name)
  end)
end

-------------------------------------------------------------------- results
local RANK = { now = 1, fair = 2, wait = 3, high = 4, unknown = 5 }

local function Pick(row)
  if picked ~= row then
    picked, listings, choice = row, {}, nil
    guard:Reset()
    ns.ResetBuy()
    ns.buy.note = nil
    ns.DropRequests("look")
    f.qty:Set(tostring(row.entry and row.entry.need or 1))
    ns.RequestListings("look", row.itemKey)
  end
  page:refresh({})
end

local function BuildResults(parent)
  f.results = K.Table(parent, {
    id = "results",
    columns = {
      { key = "name", title = "Item", flex = true, width = 150, fixed = true, text = function(r) return r.name or "..." end,
        sort = function(r) return r.name end, item = function(r) return ns.ItemLook(r.icon, r.quality) end },
      { key = "price", title = "Price each", width = 92, justify = "RIGHT", text = function(r) return Money(r.price) end,
        sort = function(r) return r.price end },
      { key = "qty", title = "Listed", width = 54, justify = "RIGHT", text = function(r) return r.qty end, sort = function(r) return r.qty end,
        descFirst = true },
      { key = "pct", title = "vs normal", width = 64, justify = "RIGHT", tip = "The price now compared with what's normal.",
        text = function(r) return r.pct and T.Color(r.pct <= 90 and "cheap" or r.pct >= 115 and "dear" or "text", ns.Pct(r.pct)) or T.Color("muted", "?") end,
        sort = function(r) return r.pct end },
      { key = "when", title = "Buy now?", width = 118, tip = "Cheap now, or usually clearly cheaper at another hour today?",
        text = function(r) return ns.VerdictText(r, ns.Now()) end, sort = function(r) return RANK[r.verdict] end },
      { key = "normal", title = "Normal price", width = 92, justify = "RIGHT", off = true, text = function(r) return r.normal and Money(r.normal) or "" end,
        sort = function(r) return r.normal end },
      { key = "sells", title = "Sell a day", width = 66, justify = "RIGHT", off = true, tip = "About how many leave the auction house each day.",
        text = function(r) return r.stats and r.stats.turn and "~" .. r.stats.turn or "" end, sort = function(r) return r.stats
          and r.stats.turn end, descFirst = true },
      { key = "ilvl", title = "Item level", width = 66, justify = "RIGHT", off = true, text = function(r) return r.ilvl or "" end,
        sort = function(r) return r.ilvl end },
      { key = "level", title = "Needs level", width = 72, justify = "RIGHT", off = true, text = function(r) return r.level and r.level > 0 and r.level
        or "" end,
        sort = function(r) return r.level end },
    },
    empty = function()
      if ns.search.running then return "Searching..." end
      if ns.search.label then return "Nothing found for " .. ns.search.label .. "." end
      return "Search for an item above, or search a whole list at once on the left."
    end,
    selected = function(r) return r == picked end,
    click = function(r) Pick(r) end,
    enter = function(r, line) ns.ItemTip(line, r.key, ns.Ask(C_AuctionHouse.GetItemKeySampleLink, r.itemKey)) end,
  })
end

-------------------------------------------------------------------- the chosen item and buying it
local function Wanted() return min(f.qty:Get() or 0, ns.MAX_BUY) end
local function BuyClick()
  local b = ns.buy
  if b.state == "quoted" then
    local s = picked and picked.stats
    local warn = ns.BuyWarnings(b.unit, s, nil, Money)[1]
    -- the price can have moved between asking and answering
    if guard:Go(table.concat({ b.itemID, b.qty, b.total }, "|"), warn ~= nil) then ns.ConfirmBuy() else page:refresh({}) end
    return
  end
  if not picked then return end
  if picked.commodity then ns.AskPrice(picked.itemKey.itemID, Wanted())
  elseif choice then ns.ArmBuy(choice, picked.itemKey.itemID) end
end

local function BuildDetail(parent)
  local d = K.Box(parent, "panel")
  d:SetPoint("BOTTOMLEFT", 204, 24) d:SetPoint("BOTTOMRIGHT", 0, 24)
  d:SetHeight(176)
  f.detail = d
  f.dname = K.Line(d, "title")
  f.dname:SetPoint("TOPLEFT", 10, -8) f.dname:SetWidth(250)
  f.dnormal = K.Line(d, "tiny", "muted")
  f.dnormal:SetPoint("TOPLEFT", 10, -26) f.dnormal:SetWidth(268)
  f.chart = ns.ItemChart(d, 264)
  f.chart:SetPoint("TOPLEFT", 10, -44)
  f.offers = K.Table(d, {
    id = "offers", row = 18,
    columns = {
      { key = "unit", title = "Each", flex = true, justify = "RIGHT", fixed = true, text = function(r) return Money(r.unit) end },
      { key = "qty", title = "Listed", width = 56, justify = "RIGHT", fixed = true, text = function(r) return r.qty end },
      { key = "own", title = "", width = 44, fixed = true, text = function(r) return r.own and T.Color("accent", "yours") or "" end },
    },
    empty = function() return picked and (listings.loaded and "None for sale." or "Loading...") or "" end,
    selected = function(r) return r == choice end,
    click = function(r)
      if not picked or r.own then return end
      ns.ResetBuy() guard:Reset() ns.buy.note = nil
      if picked.commodity then   -- up to and including this price
        local n = 0
        for _, l in ipairs(listings) do if not l.own and l.unit <= r.unit then n = n + l.qty end end
        f.qty:Set(tostring(n))
      else choice = r end
      page:refresh({})
    end,
  })
  f.offers:SetPoint("TOPLEFT", 286, -8)
  f.offers:SetSize(282, 88)
  f.star = K.Button(d, 90, "")
  f.star:SetPoint("BOTTOMRIGHT", -8, 8)
  f.star:SetScript("OnClick", function()
    if not picked then return end
    local entry = { k = picked.key }
    if listIndex == 1 and ForeverHoursDB.watch[picked.key] or listIndex > 1 and ns.FindEntry(ns.Lists()[listIndex], entry) then
      ns.RemoveFromList(listIndex, entry)
    else ns.AddToList(listIndex, entry) end
  end)
  K.Tip(f.star, function() end, function() return "Adds this exact item to the list on the left, or takes it off." end)
  f.qtyLabel = K.Font(d, "small", "muted")
  f.qtyLabel:SetPoint("TOPLEFT", 286, -107)
  f.qtyLabel:SetText("How many")
  f.qty = K.Number(d, 60)
  f.qty:SetPoint("LEFT", f.qtyLabel, "RIGHT", 6, 0)
  f.qty.OnEdit = function() ns.ResetBuy() guard:Reset() page:refresh({}) end
  f.cost = K.Line(d, "small", "text")
  f.cost:SetPoint("LEFT", f.qty, "RIGHT", 8, 0)
  f.cost:SetWidth(150)
  f.note = K.Font(d, "tiny", "muted")
  f.note:SetPoint("TOPLEFT", 286, -124) f.note:SetPoint("TOPRIGHT", -8, -124)
  f.note:SetHeight(24) f.note:SetJustifyV("TOP") f.note:SetMaxLines(2)
  f.buy = K.Button(d, 184, "Buy", "main")
  f.buy:SetPoint("BOTTOMLEFT", 286, 8)
  f.buy:SetScript("OnClick", BuyClick)
  d.none = K.Font(d, "normal", "muted", "CENTER")
  d.none:SetPoint("LEFT", 30, 0) d.none:SetPoint("RIGHT", -30, 0)
  d.none:SetText("Click a result to see its price history, best hours and listings, and to buy it.")
end

local DETAIL = { "dname", "dnormal", "chart", "offers", "star", "buy", "note", "cost" }

local function RefreshDetail()
  local b, now = ns.buy, ns.Now()
  for _, name in ipairs(DETAIL) do f[name]:SetShown(picked ~= nil) end
  f.detail.none:SetShown(picked == nil)
  local stack = picked and picked.commodity
  f.qty:SetShown(stack or false) f.qtyLabel:SetShown(stack or false)
  if not picked then return end
  local _, r, g, bl = ns.ItemLook(nil, picked.quality)
  f.dname:SetText(picked.name or "...")
  if r then f.dname:SetTextColor(r, g, bl) else K.TextColor(f.dname, "text") end
  f.dnormal:SetText(ns.NormalText(picked.stats))
  f.chart:Set(picked.key, picked.stats)
  f.offers:SetRows(listings, true)
  local entry = { k = picked.key }
  local on = listIndex == 1 and ForeverHoursDB.watch[picked.key] or listIndex > 1 and ns.FindEntry(ns.Lists()[listIndex], entry)
  f.star:SetText(listIndex == 1 and (on and "Unstar" or "Star") or on and "Off the list" or "Add to list")

  local want, total, got, top, name
  if stack then
    want = Wanted()
    total, got, top = ns.CostOf(listings, want)
  else
    want, total, got, top = 1, choice and choice.unit or 0, choice and 1 or 0, choice and choice.unit or 0
  end
  local note, color = b.note, b.noteColor
  local kind, can = "main", got > 0
  if b.state == "quoted" then
    total, top = b.total, b.unit
    local warn = ns.BuyWarnings(b.unit, picked.stats, nil, Money)[1]
    local armed = guard:IsArmed(table.concat({ b.itemID, b.qty, b.total }, "|"))
    name = ("Confirm: %s"):format(Money(b.total))
    if warn then
      kind, note, color = "danger", warn[2], "warn"
      name = armed and "Buy it anyway" or name
      if not armed then note = note .. " Press twice to buy anyway." end
    elseif not note then
      local left = ns.QuoteLeft()
      note = "Press again to buy." .. (left and (" This price holds for %d s."):format(left) or "")
    end
  elseif b.state == "asking" or b.state == "buying" then name, can = b.state == "asking" and "Asking..." or "Buying...", false
  elseif stack then
    name = want > 0 and ("Buy %d"):format(want) or "Buy"
    if listings.loaded and want > 0 and got < want and not note then note, color = ("Only %d in the listings loaded so far."):format(got), "warn" end
  else
    name = "Buy"
    if not choice and listings[1] and not note then note = "Choose a listing above." end
  end
  if not note and got > 0 then
    local w = ns.BuyWarnings(stack and total / got or top, picked.stats, nil, Money)[1]
    if w then note, color = w[2], "warn"
    else
      note = picked.verdict == "wait" and ("Usually about %d%% of normal around %s."):format(picked.hourPct, ns.HourText(picked.hour, now)) or ""
    end
  end
  f.cost:SetText(got > 0 and (stack and "about " or "") .. Money(total) or "")
  if can and b.state ~= "asking" and total > GetMoney() then can, note, color = false, "You don't have enough gold.", "bad" end
  f.note:SetText(T.Color(color or "muted", note or ""))
  f.buy:SetText(name) f.buy:SetKind(kind)
  if can ~= f.buy:IsEnabled() then f.buy:SetEnabled(can) end
end

-------------------------------------------------------------------- the page
function page:build(parent)
  BuildLists(parent)
  f.search = K.Input(parent, 230, "Search the auction house")
  f.search:SetPoint("TOPLEFT", 204, 0)
  f.search:SetHeight(24)
  f.search.OnEnter = SearchTyped
  f.exact = K.Check(parent, "Exact", function() return f.exact and f.exact.on end, function(v) f.exact.on = v end)
  f.exact:SetPoint("LEFT", f.search, "RIGHT", 8, 0)
  K.Tip(f.exact, "Exact name", "Only items with exactly this name. Typing \"quotes\" around a name does the same.")
  f.filterBtn = K.Button(parent, 84, "Filters")
  f.filterBtn:SetPoint("LEFT", f.exact, "RIGHT", 8, 0)
  f.filters = BuildFilters(parent)
  f.filters:SetPoint("TOPRIGHT", f.filterBtn, "BOTTOMRIGHT", 0, -4)
  f.filterBtn:SetScript("OnClick", function() f.filters:SetShown(not f.filters:IsShown()) end)
  f.go = K.Button(parent, 84, "Search", "main")
  f.go:SetPoint("LEFT", f.filterBtn, "RIGHT", 6, 0)
  f.go:SetScript("OnClick", function() f.filters:Hide() SearchTyped() end)
  f.add = K.Button(parent, 84, "Add to list")
  f.add:SetPoint("LEFT", f.go, "RIGHT", 6, 0)
  f.add:SetScript("OnClick", function()
    local e = Typed()
    if e and ns.AddToList(listIndex, e) then f.status:SetText(("Added \"%s\" to %s."):format(ns.EntryLabel(e), ns.Lists()[listIndex].name))
    else f.status:SetText(e
      and (#ns.ListItems(listIndex) >= ns.MAX_ENTRIES and "That list is full." or "That's already on the list.")
      or T.Color("warn", "Type a name or choose a filter first.")) end
  end)
  K.Tip(f.add, "Add to list", "Saves this search, with its filters, on the list on the left.")
  BuildDetail(parent)
  BuildResults(parent)
  f.results:SetPoint("TOPLEFT", 204, -32)
  f.results:SetPoint("BOTTOMRIGHT", 0, 208)
  f.status = K.Line(parent, "small", "muted")
  f.status:SetPoint("BOTTOMLEFT", 206, 3)
  f.status:SetWidth(470)
  f.csv = K.Button(parent, 90, "Export CSV")
  f.csv:SetHeight(18)
  f.csv:SetPoint("BOTTOMRIGHT")
  f.csv:SetScript("OnClick", function()
    K.Dialog({ title = "Results as CSV", multi = true, readonly = true, button = "Done", text = ns.ResultsCSV(),
      note = "Press Ctrl+C to copy, then paste it into a spreadsheet. Prices are in copper." })
  end)
end

function page:refresh(what)
  local lists, S = ns.Lists(), ns.search
  if not lists[listIndex] then listIndex = 1 end
  f.pick:Update()
  if not what.buy or what.lists or what.watch or what.open then
    local rows = {}
    for i, e in ipairs(Entries()) do rows[i] = { e = e, label = ns.EntryLabel(e) } end
    f.entries:SetRows(rows, true)
    f.searchList:SetEnabled(#rows > 0 or S.running)
  end
  f.searchList:SetText(S.running and "Stop" or "Search this list")
  f.searchList:SetKind(S.running and "danger" or "main")
  if picked and S.byKey[picked.key] ~= picked then picked = nil end   -- a new search replaced it
  if (what.prices or what.settings or what.house) and not S.running then
    ns.Rejudge()
  end
  f.results:SetRows(S.rows, true)
  if what.results or what.open then
    local text
    if S.running then text = ("Searching %s: %d of %d, %d found"):format(S.label or "", S.done, max(S.total, S.done), #S.rows)
    elseif S.label then text = ("%s: %d found"):format(S.label, #S.rows) end
    if text then f.status:SetText(text .. (S.note and "  ·  " .. T.Color("warn", S.note) or "")) end
  end
  f.csv:SetEnabled(#S.rows > 0)
  RefreshDetail()
end

function page:listings(key)
  if picked and picked.key == key then
    listings = ns.Listings(picked.itemKey)
    listings.loaded = true
    -- keep the chosen listing if it's still there
    local was = choice and choice.id
    choice = nil
    if not picked.commodity then
      for _, l in ipairs(listings) do if l.id == was then choice = l end end
      if not choice and not was then for _, l in ipairs(listings) do if not l.own then choice = l break end end end
    end
    ns.Judge(picked, ns.Context())
    self:refresh({})
  end
end

function page:tick()
  ns.CheckQuote()
  if ns.buy.state == "quoted" then RefreshDetail() end
end

function page:open() ShowFilterCount() end
function page:close() ns.StopSearch() f.filters:Hide() ns.ResetBuy() guard:Reset() end

-- After buying (or finding somebody was faster): look at the listings again.
ns.On("bought", function() if picked and ns.ahTab == "shop" then ns.RequestListings("look", picked.itemKey) end end)
ns.AddPage("shop", page)
