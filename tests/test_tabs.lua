-- Our own tabs on the auction house: shopping, selling, cancelling, scanning and settings, clicked through
-- in the mock client. Loaded by run.lua.
return function(T)
  local test, eq, World, Start, History = T.test, T.eq, T.World, T.Start, T.History
  local NOW = 1797940800

  local function Market(W)
    for i = 1, 30 do W:AddListing({ id = 100, qty = 20, price = 1000 + i * 10 }) end
    W:AddListing({ id = 101, qty = 50, price = 400 })
    W:AddListing({ id = 200, price = 60000 })
    W:AddListing({ id = 200, price = 99000 })
    W:AddListing({ id = 300, suffix = 14303, price = 50000 })
    W:AddListing({ id = 300, suffix = 14305, price = 45000 })
  end
  local function Items(ns)
    return { [100] = History(ns, 1234, { sold = 400, watched = 86400, lf = NOW - 1800, qty = 700 }), [200] = History(ns, 95000, { sold = 9, watched = 86400 }) }
  end

  -- the first visible frame under root for which fits(frame) is true
  local function Seek(root, fits)
    if not root.__shown then return end
    if fits(root) then return root end
    for _, c in ipairs(root.__children or {}) do
      local f = Seek(c, fits)
      if f then return f end
    end
  end
  local function Strip(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|A:coin%-(%a).-|a", "%1")) end
  local function Button(root, text)
    local function Find(exact)
      return Seek(root, function(f)
        local l = f.__type == "Button" and f.label
        local says = l and Strip(l:GetText() or "")
        return says and (says == text or not exact and says:find(text, 1, true))
      end)
    end
    return Find(true) or Find(false)
  end
  local function Press(W, text, root) W:Click(assert(Button(root or W.G.AuctionHouseFrame, text), "no button \"" .. text .. "\"")) W:Advance(1) end
  local function Menu(W, text)   -- choose from the open menu
    local f = assert(Seek(W.UIParent, function(x) return x.__type == "Button" and x:GetFrameStrata() == "FULLSCREEN_DIALOG"
      and Seek(x, function(t) return t.__type == "FontString" and Strip(t:GetText() or ""):find(text, 1, true) end) end), "no menu entry " .. text)
    W:Click(f) W:Advance(0.5)
  end
  local function Row(W, fits) return assert(Seek(W.G.AuctionHouseFrame, function(f) return f.row ~= nil and type(f.row) == "table" and fits(f.row) end), "row not on screen") end
  local function Text(W, text) return T.FindText(W, W.G.AuctionHouseFrame, text) end
  local function Calls(W, name)
    local n = 0
    for _, c in ipairs(W.ah.calls or {}) do if not name or c.name == name then n = n + 1 end end
    return n
  end
  local function Sent(W, name)
    local n = 0
    for _, c in ipairs(W.ah.log) do if c.name == name then n = n + 1 end end
    return n
  end
  local function Go(opts)
    opts = opts or {}
    local W = World({ setup = opts.setup or Market })
    W.money = opts.money or 10000000
    for i, b in ipairs(opts.bags or {}) do W.bags[0][i] = b end
    local ns = Start(W, opts.items or Items(W.ns), opts.db)
    W:OpenAH() W:Advance(1)
    if opts.tab then
      W:Click(assert(Seek(W.G.AuctionHouseFrame, function(f) return f.tabKey and f.label:GetText() == opts.tab end)))
      W:Advance(1)
    end
    return W, ns
  end

  -------------------------------------------------------------------- the window itself
  test("our tabs open over Blizzard's window and leave it alone", function()
    local W, ns = Go()
    local ah = W.G.AuctionHouseFrame
    local before = {}
    for k, v in pairs(ah) do if type(k) == "string" and not k:find("^__") then before[k] = v end end
    for _, t in ipairs({ "Shopping", "Selling", "Cancelling", "ForeverHours" }) do Press(W, t) end
    eq(ns.ahTab, "home") eq(ah.selectedTab, 1)
    for k, v in pairs(ah) do if type(k) == "string" and not k:find("^__") and k ~= "title" then assert(before[k] == v, "changed Blizzard's " .. k) end end
    -- its own tabs still work, also the one that was open before
    W:Click(ah.BuyTab) W:Advance(0.5)
    eq(ns.ahTab, nil) eq(ah.CategoriesList:IsShown(), true) eq(ah.BuyTab.selected, true) eq(ah.title, "Browse Auctions", "its own title again")
    Press(W, "Selling")
    W:Click(ah.AuctionsTab) W:Advance(0.5)
    eq(ns.ahTab, nil) eq(ah.AuctionsFrame:IsShown(), true) eq(ah.AuctionsTab.selected, true)
    Press(W, "Shopping")
    W:CloseAH() W:Advance(1) W:OpenAH() W:Advance(1)
    eq(ns.ahTab, nil, "opens on Blizzard's own page")
    W:Check()
  end)

  test("tabs can be hidden, and get their own row when Auctionator has tabs too", function()
    local W, ns = Go()
    local ah = W.G.AuctionHouseFrame
    local first = Button(ah, "Shopping")
    local _, by = W:Rect(ah.AuctionsTab)
    W.G.ForeverHoursDB.settings.tabShop = false
    ns.Changed("settings") W:Advance(0.5)
    eq(Button(ah, "Shopping"), nil)
    W.G.C_AddOns = { IsAddOnLoaded = function(n) return n == "Auctionator" end }
    W.G.ForeverHoursDB.settings.tabShop = true
    ns.Changed("settings") W:Advance(0.5)
    local _, _, _, top = W:Rect(first)
    assert(top <= by + 6, "below Blizzard's tabs")
    W:Slash("tabs") eq(Button(ah, "Selling"), nil)
    W:Slash("tabs") assert(Button(ah, "Selling"))
    W:Check()
  end)

  -------------------------------------------------------------------- shopping
  test("shopping: a whole list is searched with as few requests as possible", function()
    local W, ns = Go({ tab = "Shopping", db = { watch = { [100] = true, [101] = true, [200] = true, ["300:14303"] = true } } })
    local n = W.ah.sent
    Press(W, "Search this list") W:Advance(4)
    eq(ns.search.running, false) eq(#ns.search.rows, 4) eq(W.ah.sent - n, 3, "one for both stackables, one for each piece of gear")
    local by = {}
    for _, r in ipairs(ns.search.rows) do by[r.key] = r end
    eq(by[100].price, 1010) eq(by[100].qty, 600) eq(by[100].verdict, "now") eq(by[101].verdict, "unknown") eq(by[200].price, 60000)
    eq(by["300:14303"].price, 50000) eq(by["300:14305"], nil, "the other suffix wasn't asked for")
    assert(Text(W, "Copper Ore")) assert(Text(W, "Buy now")) assert(Text(W, "Not enough data"))
    W:Check()
  end)

  test("shopping: filters, exact names, categories and price limits", function()
    local W, ns = Go({ tab = "Shopping" })
    local function Search(e) W:Hardware(ns.SearchFor, { e }, "test") W:Advance(3) eq(ns.search.running, false) return #ns.search.rows end
    eq(Search({ t = "o" }), 5) eq(Search({ t = "copper" }), 1) eq(Search({ t = "copper", exact = true }), 0) eq(Search({ t = "Copper Ore", exact = true }), 1)
    eq(Search({ t = "", class = 7 }), 2) eq(Search({ t = "", qmin = 2 }), 3) eq(Search({ t = "", qmax = 1 }), 2)
    eq(Search({ t = "", pmax = 1100 }), 2) eq(Search({ t = "", pmin = 46000, pmax = 55000 }), 1) eq(Search({ t = "", imin = 25 }), 1)
    -- by hand, through the search box
    local box = Seek(W.G.AuctionHouseFrame, function(f) return f.__type == "EditBox" and f.hint and f.hint:GetText() == "Search the auction house" end)
    W:Type(box, "\"Linen Cloth\"") W:Hardware(function() W:RunScript(box, "OnEnterPressed") end) W:Advance(2)
    eq(#ns.search.rows, 1) eq(ns.search.rows[1].key, 101)
    local csv = ns.ResultsCSV()
    assert(csv:find("Linen Cloth", 1, true) and csv:find("400", 1, true), csv)
    W:Check()
  end)

  test("shopping: results arriving in several pages, and item names arriving late", function()
    local W, ns = Go({ tab = "Shopping", setup = function(W)
      for i = 1, 1200 do W:AddItem(5000 + i, { name = "Thing " .. i, class = 7, commodity = true, quality = 1 }) W:AddListing({ id = 5000 + i, qty = 2, price = 100 + i }) end
      W.items[5003].unloaded = true
    end, items = {} })
    W:Hardware(ns.SearchFor, { { t = "thing", qmin = 1 } }, "things") W:Advance(4)
    eq(#ns.search.rows, 1200) eq(ns.search.running, false)
    W.items[5003].unloaded = nil
    W:Fire("ITEM_KEY_ITEM_INFO_RECEIVED", 5003) W:Advance(0.5)
    eq(ns.search.byKey[5003].name, "Thing 3")
    W:Check()
  end)

  test("shopping: a new search, or closing the auction house, ends the old one", function()
    local W, ns = Go({ tab = "Shopping" })
    W:Hardware(ns.SearchFor, { { t = "copper" }, { t = "linen" }, { t = "sword" } }, "three")
    W:Hardware(ns.SearchFor, { { t = "linen" } }, "one") W:Advance(4)
    eq(ns.search.label, "one") eq(#ns.search.rows, 1) eq(ns.search.rows[1].key, 101)
    W:Hardware(ns.SearchFor, { { t = "copper" }, { t = "linen" } }, "two") W:Advance(0.1)
    W:CloseAH() W:Advance(3)
    eq(ns.search.running, false)
    W:Check()
  end)

  test("shopping: lists can be made, renamed, moved, deleted, exported and imported", function()
    local W, ns = Go({ tab = "Shopping", db = { watch = { [100] = true } } })
    eq(#ns.Lists(), 1) eq(#ns.ListItems(1), 1) eq(ns.ListItems(1)[1].k, 100, "stars are the first list")
    local a, b = ns.NewList("Potions"), ns.NewList("Potions")
    assert(ns.Lists()[b].name ~= "Potions", "names stay different")
    eq(ns.AddToList(a, { t = "mana", qmin = 1 }), true) eq(ns.AddToList(a, { t = "mana", qmin = 1 }), false, "no doubles")
    ns.AddToList(a, { k = 200 }) ns.RenameList(b, "Ore")
    eq(ns.MoveList(b, -1), 2) eq(ns.Lists()[2].name, "Ore")
    eq(ns.MoveList(2, -1), 2, "the starred list stays first") eq(ns.DeleteList(1), false)
    local text = ns.ExportList(3)
    ns.DeleteList(3) eq(#ns.Lists(), 2)
    eq((ns.ImportLists(text)), 1)
    local items = ns.ListItems(3)
    eq(#items, 2) eq(items[1].t, "mana") eq(items[1].qmin, 1) eq(items[2].k, 200)
    -- starring in the main window and in the list is the same thing
    ns.ToggleWatch(101) eq(#ns.ListItems(1), 2)
    ns.RemoveFromList(1, { k = 101 }) eq(W.G.ForeverHoursDB.watch[101], nil)
    W:Advance(1) W:Check()
    -- and it's all still there after logging in again
    local db = W:Logout()
    local W2 = World({ setup = Market }) W2:Login(db) W2:Advance(1)
    eq(#W2.ns.Lists(), 3) eq(W2.ns.ListItems(3)[1].t, "mana") eq(W2.ns.ListItems(1)[1].k, 100)
  end)

  -------------------------------------------------------------------- buying
  local function PickResult(W, key) W:Click(Row(W, function(r) return r.key == key and r.itemKey end)) W:Advance(1.5) end

  test("buying a stack takes two clicks: ask the price, then confirm", function()
    local W, ns = Go({ tab = "Shopping", db = { watch = { [100] = true } } })
    Press(W, "Search this list") W:Advance(2)
    PickResult(W, 100)
    eq(Calls(W), 0, "looking buys nothing")
    local box = Seek(W.G.AuctionHouseFrame, function(f) return f.__type == "EditBox" and f:GetText() == "1" end)
    W:Type(box, "25") W:Advance(0.3)
    Press(W, "Buy 25")
    eq(Calls(W, "StartCommoditiesPurchase"), 1) eq(ns.buy.state, "quoted") eq(ns.buy.total, 20 * 1010 + 5 * 1020)
    W:Advance(3) eq(Calls(W), 1, "waiting never buys")
    Press(W, "Confirm: 2g 53s")
    eq(Calls(W), 2) eq(ns.buy.state, nil) assert(ns.buy.note:find("Bought 25", 1, true), ns.buy.note)
    eq(ns.Listings(ns.PlainKey(100))[1].qty, 15, "the listings are looked up again")
    W:Check()
  end)

  test("buying far above normal needs an extra click, and never happens without gold", function()
    local W, ns = Go({ tab = "Shopping", db = { watch = { [100] = true } }, setup = function(W) W:AddListing({ id = 100, qty = 5, price = 12340 }) end })
    Press(W, "Search this list") W:Advance(2)
    PickResult(W, 100)
    Press(W, "Buy 1") eq(ns.buy.state, "quoted")
    Press(W, "Confirm") eq(W.ah.confirmed or 0, 0, "first click only warns")
    assert(Text(W, "10 times"), "says it looks like an extra digit")
    Press(W, "Buy it anyway") eq(W.ah.confirmed, 1)
    W.money = 100
    ns.Changed("buy") W:Advance(0.5)
    eq(Button(W.G.AuctionHouseFrame, "Buy 1"):IsEnabled(), false)
    W:Check()
  end)

  test("buying a piece of gear: choose, click, confirm", function()
    local W, ns = Go({ tab = "Shopping", db = { watch = { [200] = true } } })
    Press(W, "Search this list") W:Advance(2)
    PickResult(W, 200)
    W:Click(assert(Button(W.G.AuctionHouseFrame, "Buy"))) W:Advance(0.3)
    eq(Calls(W), 0) eq(ns.buy.state, "quoted")
    Press(W, "Confirm: 6g")
    eq(Calls(W, "PlaceBid"), 1) eq(W.ah.calls[1].args[2], 60000)
    assert(ns.buy.note:find("Bought 1", 1, true)) eq(ns.Listings(ns.search.rows[1].itemKey)[1].unit, 99000)
    W:Check()
  end)

  test("somebody else was faster: the purchase fails cleanly", function()
    local W, ns = Go({ tab = "Shopping", db = { watch = { [200] = true } } })
    Press(W, "Search this list") W:Advance(2)
    PickResult(W, 200)
    W:Click(assert(Button(W.G.AuctionHouseFrame, "Buy"))) W:Advance(0.3)
    for i, l in ipairs(W.ah.listings) do if l.id == 200 then table.remove(W.ah.listings, i) break end end
    Press(W, "Confirm: 6g")
    eq(ns.buy.state, nil) assert(ns.buy.note:find("refused", 1, true))
    W:Check()
  end)

  -------------------------------------------------------------------- selling
  local BAGS = { { id = 100, count = 40 }, { id = 101, count = 12 }, { id = 200, count = 1 } }
  local function Bags() local out = {} for i, b in ipairs(BAGS) do out[i] = { id = b.id, count = b.count } end return out end
  local function PickBag(W, key) W:Click(Row(W, function(r) return r.id == key and r.bag end)) W:Advance(1.5) end
  local function PriceBox(W) return Seek(W.G.AuctionHouseFrame, function(f) return f.Get and f.Set and f.SetCopperShown end) end

  test("selling: pick, post, and the next item is picked but not posted", function()
    local W, ns = Go({ tab = "Selling", bags = Bags() })
    PickBag(W, 100)
    eq(Calls(W), 0) eq(ns.sell.item.key, 100)
    local price = ns.SuggestPrice(100, ns.Context())
    eq(PriceBox(W):Get(), price, "suggested price filled in")
    Press(W, "Post 40 for") W:Advance(2)
    eq(Calls(W), 1)
    local a = W.ah.calls[1].args
    eq(W.ah.calls[1].name, "PostCommodity") eq(a[2], 2) eq(a[3], 40) eq(a[4], price)
    eq(ns.sell.item.key, 200, "the next in the list (by name)") eq(#ns.owned, 1) assert(ns.sell.note:find("Posted 40", 1, true))
    W:Advance(5) eq(Calls(W), 1)
    Press(W, "Post 1 for") W:Advance(1)
    eq(W.ah.calls[2].name, "PostItem") eq(W.ah.calls[2].args[4], nil, "no starting bid") eq(#ns.owned, 2)
    W:Check()
  end)

  test("selling: when the game wants a confirmation, that is a click of its own", function()
    local W, ns = Go({ tab = "Selling", bags = Bags() })
    PickBag(W, 100)
    W.ah.needsConfirmation = true
    Press(W, "Post 40 for")
    eq(Calls(W), 1) assert(ns.sell.pending) assert((W.popupsHidden or 0) > 0, "Blizzard's question can't confirm ours")
    W:Advance(5) eq(Calls(W), 1)
    Press(W, "Confirm") eq(Calls(W, "ConfirmPostCommodity"), 1) eq(ns.sell.pending, nil)
    W:Check()
  end)

  test("selling: below vendor price, or with a digit missing, needs a second click", function()
    local W, ns = Go({ tab = "Selling", bags = Bags() })
    PickBag(W, 200)
    local box = PriceBox(W)
    for _, case in ipairs({ { 9000, "vendor" }, { 9500, "digit" } }) do
      box:Set(case[1]) box.OnEdit(box) W:Advance(0.3)
      local kinds = {}
      for _, w in ipairs(ns.SaleSummary(ns.sell.item, case[1], 1, 2, ns.Context()).warnings) do kinds[w[1]] = true end
      assert(kinds[case[2]], case[2] .. " warning")
      local n = Calls(W)
      Press(W, "Post 1 for") eq(Calls(W), n, "first click only warns")
      assert(Button(W.G.AuctionHouseFrame, "Post it anyway"))
    end
    Press(W, "Post it anyway") eq(Calls(W, "PostItem"), 1)
    W:Check()
  end)

  test("selling: undercut settings change the suggested price", function()
    local W, ns = Go({ bags = Bags(), db = { settings = { undercutMode = "match" } } })
    T.Scan(W)
    local S = W.G.ForeverHoursDB.settings
    local function Price() ns.Changed("settings") return (ns.SuggestPrice(101, ns.Context())) end
    eq(Price(), 400)
    S.undercutMode = "step" eq(Price(), 399)
    S.undercutMode, S.undercutPct = "percent", 10 eq(Price(), 360)
    S.undercutMode, S.undercutFixed = "fixed", 25 eq(Price(), 375)
    W:Check()
  end)

  test("selling: hidden items stay hidden, and moved items are never posted by mistake", function()
    local W, ns = Go({ tab = "Selling", bags = Bags() })
    eq(#ns.SellItems(), 3)
    ns.HideItem(101, true)
    local list, hidden = ns.SellItems()
    eq(#list, 2) eq(hidden, 1) eq(#ns.SellItems("", true), 3) eq(#ns.SellItems("sword"), 1)
    PickBag(W, 100)
    W.bags[0][1], W.bags[0][3] = W.bags[0][3], W.bags[0][1]   -- swapped; the game hasn't told us yet
    W:Click(assert(Button(W.G.AuctionHouseFrame, "Post 40 for")))
    eq(Calls(W), 0) assert(ns.sell.note:find("moved", 1, true))
    W:Check()
  end)

  test("selling: right-clicking an item in your bags picks it on our tab", function()
    local W, ns = Go({ tab = "Selling", bags = Bags() })
    local ah = W.G.AuctionHouseFrame
    ah:SetPostItem(W.G.ItemLocation:CreateFromBagAndSlot(0, 3)) W:Advance(1)
    eq(ns.ahTab, "sell") eq(ns.sell.item.key, 200)
    W:Click(ah.BuyTab) W:Advance(1)
    ah:SetPostItem(W.G.ItemLocation:CreateFromBagAndSlot(0, 1)) W:Advance(1)
    eq(ns.ahTab, nil, "with Blizzard's tab open it stays Blizzard's")
    W:Check()
  end)

  -------------------------------------------------------------------- cancelling
  local function MyAuctions(W)
    Market(W)
    W:AddListing({ id = 100, qty = 10, price = 1300, mine = true })
    W:AddListing({ id = 100, qty = 15, price = 1310, mine = true })
    W:AddListing({ id = 101, qty = 5, price = 390, mine = true })
    W:AddListing({ id = 200, price = 98000, mine = true })
  end

  test("cancelling: checks item by item, then one cancel per click", function()
    local W, ns = Go({ tab = "Cancelling", setup = MyAuctions })
    eq(#ns.owned, 4) eq(#ns.CancelRows(ns.Context()), 4)
    local n = Sent(W, "SendSearchQuery")
    Press(W, "Check for undercuts") W:Advance(4)
    eq(Sent(W, "SendSearchQuery") - n, 3, "one search for each item") eq(ns.check.running, false)
    local by = {}
    for _, r in ipairs(ns.CancelRows(ns.Context())) do by[r.unit] = r end
    eq(by[390].state, "ok") assert(by[1300].state ~= "ok") eq(by[1300].by, 290)
    local cancels, left = 0, 0
    for _, r in ipairs(ns.CancelRows(ns.Context())) do if r.state == "cancel" then left = left + 1 end end
    assert(left > 0, "something to cancel")
    while true do
      local b = Button(W.G.AuctionHouseFrame, "Cancel next")
      if not b then break end
      local before = Calls(W)
      W:Click(b) eq(Calls(W), before + 1, "one per click") W:Advance(2)
      eq(Calls(W), before + 1, "and none by itself")
      cancels = cancels + 1
      assert(cancels <= left)
    end
    eq(cancels, left) eq(#ns.owned, 4 - left)
    W:Check()
  end)

  test("cancelling: says so when waiting is better", function()
    local W, ns = Go({ tab = "Cancelling", setup = function(W)
      W:AddListing({ id = 100, qty = 5, price = 1100 }) W:AddListing({ id = 100, qty = 10, price = 1200, mine = true })
    end })
    Press(W, "Check for undercuts") W:Advance(2)
    local r = ns.CancelRows(ns.Context())[1]
    eq(r.state, "leave") eq(r.ahead, 5) assert(Text(W, "Leave it up"))
    eq(ns.NextToCancel({ r }), nil)
    -- it can still be cancelled by choosing it
    W:Click(Row(W, function(x) return x.id == r.id end)) W:Advance(0.3)
    Press(W, "Cancel the selected one") eq(Calls(W, "CancelAuction"), 1) eq(#ns.owned, 0)
    W:Check()
  end)

  test("cancelling: an auction with a bid costs money, so it asks first", function()
    local W, ns = Go({ tab = "Cancelling", setup = function(W)
      W:AddListing({ id = 200, price = 50000 }) W:AddListing({ id = 200, price = 98000, mine = true, bidder = "Someone" })
    end })
    W:Click(Row(W, function(x) return x.unit == 98000 end)) W:Advance(0.3)
    Press(W, "Cancel the selected one") eq(Calls(W), 0)
    Press(W, "costs 49s") eq(Calls(W, "CancelAuction"), 1)
    eq(#ns.owned, 0) W:Check()
  end)

  -------------------------------------------------------------------- being polite
  test("requests wait for the throttle and stay under the search limit", function()
    local W, ns = Go({ tab = "Cancelling", items = {}, setup = function(W)
      for i = 1, 200 do W:AddItem(5000 + i, { name = "Thing " .. i, class = 7, commodity = true }) W:AddListing({ id = 5000 + i, price = 500, mine = true }) end
    end })
    W.ah.ready = false
    Press(W, "Check for undercuts") W:Advance(5)
    eq(Sent(W, "SendSearchQuery"), 0, "the game said to wait")
    W.ah.ready = true
    W:Advance(200, 0.05)
    eq(ns.check.done, 200) eq(ns.check.running, false)
    local at = {}
    for _, c in ipairs(W.ah.log) do if c.name == "SendSearchQuery" then at[#at + 1] = c.at end end
    eq(#at, 200)
    for i = 1, #at do
      local n = 0
      for j = i, #at do if at[j] - at[i] < 60 then n = n + 1 end end
      assert(n <= 80, n .. " searches in a minute")
    end
    W:Check()
  end)

  test("the sniper keeps quiet while you use our tabs", function()
    local W, ns = Go({ db = { watch = { [100] = true } } })
    W:Hardware(ns.ToggleSniper) W:Advance(5)
    Press(W, "Shopping") W:Advance(1)
    local n = W.ah.sent
    W:Advance(60, 0.1) eq(W.ah.sent, n)
    W:Click(W.G.AuctionHouseFrame.BuyTab) W:Advance(60, 0.1) assert(W.ah.sent > n, "and carries on afterwards")
    W:Check()
  end)

  test("automatic scanning is off unless switched on, and respects the 15 minutes", function()
    local W = Go() W:Advance(5) eq(Sent(W, "ReplicateItems"), 0)
    W = Go({ db = { settings = { autoScan = true } } }) W:Advance(8) eq(Sent(W, "ReplicateItems"), 1)
    W:CloseAH() W:Advance(60) W:OpenAH() W:Advance(5) eq(Sent(W, "ReplicateItems"), 1)
    W:CloseAH() W:Advance(900) W:OpenAH() W:Advance(5) eq(Sent(W, "ReplicateItems"), 2)
    W:Check()
  end)

  test("settings: every control works and is remembered", function()
    local W, ns = Go({ tab = "ForeverHours" })
    local S = W.G.ForeverHoursDB.settings
    local function Check(text) W:Click(assert(Button(W.G.AuctionHouseFrame, text), text)) W:Advance(0.3) end
    for text, key in pairs({ ["Prices in item tooltips"] = "tooltip", ["Dock it beside"] = "dock", ["window automatically"] = "openWithAH",
      ["Scan when I open"] = "autoScan", ["After posting"] = "sellNext",
      ["Show the Flip tab"] = "advanced", ["Use Auctionator"] = "auctionator", ["Sound for new"] = "sound" }) do
      local was = ns.Setting(key)
      Check(text) eq(S[key], not was, key)
    end
    Check("Minimap button") eq(W.G.ForeverHoursDB.minimap.hide, true) Check("Minimap button") eq(W.G.ForeverHoursDB.minimap.hide, nil)
    Check("1c under the lowest") Menu(W, "a percentage under") eq(S.undercutMode, "percent")
    -- numbers are kept within sensible limits
    local pct = Seek(W.G.AuctionHouseFrame, function(f) return f.__type == "EditBox" and f:GetText() == "5" end)
    W:Type(pct, "900") pct:ClearFocus() W:RunScript(pct, "OnEditFocusLost") eq(S.undercutPct, 50)
    eq(pct:GetText(), "50")
    W:Check()
  end)

  test("tooltips: price with its age, vendor price, and the stack's total while Shift is held", function()
    local W = Go({ bags = Bags() })
    T.Scan(W) W:Advance(600, 0.5)
    local G = W.G
    G.C_Item.GetItemLocation = function(guid) return guid == "mine" and G.ItemLocation:CreateFromBagAndSlot(0, 1) or nil end
    local function Tip(data)
      G.GameTooltip.__lines = {}
      W.tooltipPost(G.GameTooltip, data)
      return Strip(table.concat(G.GameTooltip.__lines, "\n"))
    end
    local text = Tip({ id = 100, guid = "mine" })
    assert(text:find("Auction price (10 min ago)", 1, true), text) assert(text:find("10s 10c", 1, true), text)
    assert(text:find("Vendor pays", 1, true) and text:find("Cheapest", 1, true) or text:find("Same price", 1, true), text)
    assert(not text:find("all 40", 1, true))
    G.IsShiftKeyDown = function() return true end
    text = Tip({ id = 100, guid = "mine" })
    assert(text:find("Auction, all 40", 1, true) and text:find("4g 4s", 1, true) and text:find("Vendor, all 40", 1, true), text)
    assert(not Tip({ id = 100 }):find("all", 1, true) or not Tip({ id = 100 }):find("all 40", 1, true), "a stack we can't see has no total")
    text = Tip({ id = 101 }) assert(text:find("not known yet", 1, true), text)
    eq(Tip({ id = 999 }), "", "nothing to say about an unknown item")
    W:Check()
  end)

  -------------------------------------------------------------------- one click, one action, on every tab
  -------------------------------------------------------------------- found by the second review
  local function OneBox(W, text) return Seek(W.G.AuctionHouseFrame, function(f) return f.__type == "EditBox" and f:GetText() == text end) end
  local function Things(n, more) return function(W)
    for i = 1, n do W:AddItem(5000 + i, { name = "Thing " .. i, class = 7, commodity = true, quality = 1 }) W:AddListing({ id = 5000 + i, qty = 2, price = 100 + i }) end
    if more then more(W) end
  end end

  test("buying: the answer to an earlier question is never taken for the new one", function()
    local W, ns = Go({ tab = "Shopping", db = { watch = { [100] = true } } })
    Press(W, "Search this list") W:Advance(2)
    PickResult(W, 100)
    local box = OneBox(W, "1")
    W.ah.latency = 1
    W:Click(Button(W.G.AuctionHouseFrame, "Buy 1")) W:Advance(0.7)
    W:Type(box, "25") W:Advance(0.1)
    W:Click(Button(W.G.AuctionHouseFrame, "Buy 25")) W:Advance(0.4)
    assert(ns.buy.state ~= "quoted" or ns.buy.total == 20 * 1010 + 5 * 1020, "a stale price is on the button")
    W:Advance(3)
    W:Click(Button(W.G.AuctionHouseFrame, "Buy 25") or Button(W.G.AuctionHouseFrame, "Confirm")) W:Advance(1.5)
    eq(ns.buy.state, "quoted") eq(ns.buy.qty, 25) eq(ns.buy.total, 20 * 1010 + 5 * 1020)
    -- the price moves while the button waits: the new one is shown, and nothing is bought
    W:Fire("COMMODITY_PRICE_UPDATED", 1100, 27500) W:Advance(0.5)
    eq(ns.buy.total, 27500) assert(Button(W.G.AuctionHouseFrame, "Confirm: 2g 75s")) eq(Calls(W, "ConfirmCommoditiesPurchase"), 0)
    W:Check()
  end)

  test("buying: the button never says more than it asks for", function()
    local W = Go({ tab = "Shopping", db = { watch = { [100] = true } } })
    Press(W, "Search this list") W:Advance(2) PickResult(W, 100)
    W:Type(OneBox(W, "1"), "250000") W:Advance(0.3)
    eq(Button(W.G.AuctionHouseFrame, "Buy 250000"), nil) assert(Button(W.G.AuctionHouseFrame, "Buy 100000"))
    W:Check()
  end)

  test("selling: a waiting confirmation is dropped by any change, and by closing the auction house", function()
    local W, ns = Go({ tab = "Selling", bags = Bags() })
    PickBag(W, 100) W.ah.needsConfirmation = true
    Press(W, "Post 40 for") assert(ns.sell.pending)
    W:Type(PriceBox(W).boxes[1], "9") W:Advance(0.5)
    eq(ns.sell.pending, nil) eq(Button(W.G.AuctionHouseFrame, "Confirm"), nil)
    Press(W, "Post") if not ns.sell.pending then Press(W, "Post it anyway") end
    assert(ns.sell.pending)
    -- something else is in that slot now: never confirm it
    W.bags[0][1], W.bags[0][3] = W.bags[0][3], W.bags[0][1]
    W:Click(Button(W.G.AuctionHouseFrame, "Confirm")) W:Advance(0.5)
    eq(Calls(W, "ConfirmPostCommodity"), 0) eq(ns.sell.pending, nil)
    W:Fire("BAG_UPDATE_DELAYED") W:Advance(1)
    PickBag(W, 100) Press(W, "Post 40 for") assert(ns.sell.pending)
    W:CloseAH() W:Advance(1) eq(ns.sell.pending, nil)
    W:Check()
  end)

  test("selling: several pieces of gear are done when the last one is up", function()
    local W, ns = Go({ tab = "Selling", bags = { { id = 200, count = 3 }, { id = 100, count = 5 } } })
    PickBag(W, 200)
    Press(W, "Post 3 for") W:Advance(0.3)   -- one of three is up
    eq(ns.sell.item.key, 200, "not done yet") assert(ns.sell.note:find("1 of 3", 1, true), ns.sell.note)
    local calls = Calls(W)
    ns.Post(ns.sell.item, 95000, 1, 2) eq(Calls(W), calls, "one at a time")
    W:Advance(3)
    assert(ns.sell.note:find("Posted 3", 1, true), ns.sell.note) eq(ns.sell.item.key, 100, "then the next item") eq(#ns.owned, 3)
    -- and when it stops half way, it says how far it got
    W.bags[0][1] = { id = 200, count = 3 } W:Fire("BAG_UPDATE_DELAYED") W:Advance(1)
    PickBag(W, 200) W.ah.multiFail = 2
    Press(W, "Post 3 for") W:Advance(3)
    assert(ns.sell.note:find("1 of 3", 1, true), ns.sell.note) eq(ns.sell.busy, nil)
    W:Check()
  end)

  test("no post, buy or cancel is sent while the auction house is busy", function()
    local W, ns = Go({ tab = "Selling", bags = Bags() })
    PickBag(W, 100) W.ah.ready = false
    Press(W, "Post 40 for") eq(Calls(W), 0) assert(Text(W, "busy")) eq(ns.sell.busy, nil)
    W.ah.ready = true Press(W, "Post 40 for") eq(Calls(W), 1)
    W:Check()
    W = Go({ tab = "Cancelling", setup = MyAuctions }) Press(W, "Check for undercuts") W:Advance(3)
    W.ah.ready = false Press(W, "Cancel next") eq(Calls(W), 0) assert(Text(W, "busy"))
    W.ah.ready = true Press(W, "Cancel next") eq(Calls(W), 1) W:Check()
    W, ns = Go({ tab = "Shopping", db = { watch = { [100] = true } } }) Press(W, "Search this list") W:Advance(2) PickResult(W, 100)
    W.ah.ready = false Press(W, "Buy 1") eq(Calls(W), 0) assert(Text(W, "busy"))
    W.ah.ready = true Press(W, "Buy 1") eq(ns.buy.state, "quoted") W.ah.ready = false Press(W, "Confirm") eq(Calls(W), 1) eq(ns.buy.state, "quoted")
    W:Check()
  end)

  test("selling: a request the auction house drops isn't reported as posted", function()
    local W, ns = Go({ tab = "Selling", bags = Bags() })
    PickBag(W, 100) W.ah.latency = 100 Press(W, "Post 40 for") assert(ns.sell.busy)
    W:Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") W:Advance(0.5)
    eq(ns.sell.busy, nil) assert(Text(W, "Look at your auctions"))
    W:Check()
  end)

  test("shopping: results of the old search never land in the new one", function()
    local W, ns = Go({ tab = "Shopping", items = {}, setup = Things(1200, function(W) W:AddListing({ id = 101, qty = 50, price = 400 }) end) })
    W:Hardware(ns.SearchFor, { { t = "thing" } }, "things")
    for _ = 1, 2000 do W:Advance(1 / 60) if #ns.search.rows > 0 then break end end
    ns.search.pages = { { step = ns.search.step, results = W.ah.browse, token = ns.search.token } }   -- a page still waiting its turn
    W:Hardware(ns.SearchFor, { { t = "linen" } }, "linen") W:Advance(6)
    eq(#ns.search.rows, 1) eq(ns.search.rows[1].key, 101) eq(ns.search.running, false)
    W:Check()
  end)

  test("shopping: a page that never comes ends the search with a note", function()
    local W, ns = Go({ tab = "Shopping", items = {}, setup = Things(1200) })
    W.G.C_AuctionHouse.RequestMoreBrowseResults = function() end
    W:Hardware(ns.SearchFor, { { t = "thing" } }, "things") W:Advance(60, 0.1)
    eq(ns.search.running, false) assert(ns.search.note:find("didn't answer", 1, true)) eq(#ns.search.rows, 500)
    W:Check()
  end)

  test("shopping: your own search in Blizzard's window ends ours, and so does leaving the tab", function()
    local W, ns = Go({ tab = "Shopping" })
    W.ah.latency = 1
    W:Hardware(ns.SearchFor, { { t = "linen" }, { t = "copper" } }, "two") W:Advance(0.3)
    W:Hardware(W.G.C_AuctionHouse.SendBrowseQuery, { searchString = "sword", sorts = {}, filters = {}, itemClassFilters = {} }) W:Advance(8)
    eq(ns.search.running, false) for _, r in ipairs(ns.search.rows) do assert(r.key ~= 200, "Blizzard's results taken for ours") end
    local sent = Sent(W, "SendBrowseQuery")
    W:Hardware(ns.SearchFor, { { t = "linen" }, { t = "copper" }, { t = "sword" } }, "three") W:Advance(0.3)
    W:Click(W.G.AuctionHouseFrame.BuyTab) W:Advance(8)
    eq(Sent(W, "SendBrowseQuery"), sent + 1, "nothing more is asked after leaving") eq(ns.search.running, false)
    W:Check()
  end)

  test("listings at the same price as another character of yours can still be bought", function()
    local W, ns = Go({ tab = "Shopping", db = { watch = { [100] = true } }, setup = function(W)
      W:AddListing({ id = 100, qty = 5, price = 1000, account = true }) W:AddListing({ id = 100, qty = 500, price = 1000 })
      W:AddListing({ id = 100, qty = 7, price = 900, mine = true }) W:AddListing({ id = 100, qty = 20, price = 900 })
      W:AddListing({ id = 100, qty = 9, price = 800, account = true })
    end })
    Press(W, "Search this list") W:Advance(2) PickResult(W, 100)
    local l = ns.Listings(ns.PlainKey(100))
    eq(l[1].own, true) eq(l[2].own, false) eq(l[2].qty, 20, "yours don't count") eq(l[3].own, false) eq(l[3].qty, 505)
    eq((ns.CostOf(l, 30)), 20 * 900 + 10 * 1000)
    W:Check()
  end)

  test("selling: an unsellable stack doesn't hide the sellable ones", function()
    local W, ns = Go({ tab = "Selling", bags = { { id = 100, count = 5 }, { id = 100, count = 20 }, { id = 100, count = 7 } } })
    local real = W.G.C_AuctionHouse.IsSellItemValid
    W.G.C_AuctionHouse.IsSellItemValid = function(loc, ...) if loc.slotIndex == 1 then return false end return real(loc, ...) end
    local rows = ns.SellItems("", false)
    eq(#rows, 1) eq(rows[1].count, 27) eq(rows[1].loc.slotIndex, 2)
    W:Check()
  end)

  test("cancelling: a cancel without an answer can be tried again, and the cost is the one at the click", function()
    local W, ns = Go({ tab = "Cancelling", setup = MyAuctions }) Press(W, "Check for undercuts") W:Advance(3)
    local before = W.ah.latency
    W.ah.latency = 1000 Press(W, "Cancel next") W.ah.latency = before
    W:Advance(20) assert(Button(W.G.AuctionHouseFrame, "Cancel next"), "stuck on cancelling")
    local r = ns.NextToCancel(ns.CancelRows(ns.Context()))
    for _, l in ipairs(W.ah.listings) do if l.auctionID == r.id then l.bidder = "Someone" end end
    local calls = Calls(W)
    Press(W, "Cancel next") eq(Calls(W), calls, "a bid came in: that costs money, so ask") assert(Button(W.G.AuctionHouseFrame, "costs"))
    W:Check()
  end)

  test("selling: no posting without the gold for the deposit", function()
    local W = Go({ tab = "Selling", bags = Bags(), money = 0 }) PickBag(W, 200)
    local post = Seek(W.G.AuctionHouseFrame, function(f) return f.__type == "Button" and f.label and (f.label:GetText() or ""):find("Post 1", 1, true) end)
    eq(post:IsEnabled(), false) W:Check()
  end)

  test("settings: clicking in and out of an amount doesn't change it", function()
    local W, ns = Go({ tab = "ForeverHours", db = { settings = { minPrice = 123405 } } })
    local box = Seek(W.G.AuctionHouseFrame, function(f) return f.__type == "EditBox" and f:GetText():find("12g", 1, true) end)
    box:SetFocus() box:ClearFocus() W:Advance(0.3)
    eq(ns.Setting("minPrice"), 123405)
    eq(ns.ParseMoney("1,234g 50s"), 12345000) eq(ns.ParseMoney("1g 50s"), 15000)
    W:Check()
  end)

  test("our tabs are there on the first visit even if Blizzard's window loads late", function()
    local W = World({ setup = Market }) W.lateFrame = true
    Start(W, Items(W.ns))
    W:OpenAH() W:Advance(1)
    assert(Seek(W.G.AuctionHouseFrame, function(f) return f.tabKey and f.label:GetText() == "Shopping" end))
    W:Check()
  end)

  test("our tabs: no button posts, buys or cancels more than one thing per click", function()
    local tried = 0
    for _, tab in ipairs({ "Shopping", "Selling", "Cancelling", "ForeverHours" }) do
      local W, ns = Go({ tab = tab, setup = MyAuctions, bags = Bags(), db = { watch = { [100] = true, [200] = true } } })
      if tab == "Shopping" then Press(W, "Search this list") W:Advance(2) PickResult(W, 100)
      elseif tab == "Selling" then PickBag(W, 100)
      elseif tab == "Cancelling" then Press(W, "Check for undercuts") W:Advance(3) end
      for _ = 1, 3 do
        local all = {}
        local function walk(f)
          if not f.__children or not f.__shown then return end
          if f.__type == "Button" and f.__scripts and f.__scripts.OnClick and not f.closes then all[#all + 1] = f end
          for _, c in ipairs(f.__children) do walk(c) end
        end
        walk(W.UIParent)
        for _, b in ipairs(all) do
          for _, which in ipairs({ "LeftButton", "RightButton" }) do
            -- Blizzard's own buttons (its tabs would close ours) are tested elsewhere
            local ours = b.label or b.row or b:GetFrameStrata() == "FULLSCREEN_DIALOG"
            if ours and b:IsVisible() and b:IsEnabled() then
              local before = Calls(W)
              W:Click(b, which)
              assert(Calls(W) - before <= 1, "one click made several calls")
              local after = Calls(W)
              W:Advance(0.6)
              eq(Calls(W), after, "calls made after the click, by a timer")
              tried = tried + 1
              if not ns.ahTab then   -- one of the switches hid this very tab
                local S = W.G.ForeverHoursDB.settings
                S.tabShop, S.tabSell, S.tabCancel, S.tabHome = nil, nil, nil, nil
                ns.Changed("settings") W:Advance(0.3)
                ns.OpenAHTab(({ Shopping = "shop", Selling = "sell", Cancelling = "cancel", ForeverHours = "home" })[tab]) W:Advance(0.3)
              end
            end
          end
        end
      end
      W:Check()
    end
    assert(tried > 200, "only " .. tried .. " clicks tried")
  end)
end
