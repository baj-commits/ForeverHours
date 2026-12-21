-- ForeverHours: shopping lists, searching them, and buying. Created by Baj.
local _, ns = ...

local floor, max, min = math.floor, math.max, math.min

-------------------------------------------------------------------- lists
-- ForeverHoursDB.lists[1] is "Starred items": the stars are its exact items (they live in
-- ForeverHoursDB.watch, as they always have) and it can hold name searches like any other list.
function ns.Lists() return ForeverHoursDB.lists end

function ns.ListItems(index)
  local list = ForeverHoursDB.lists[index]
  if not list then return {} end
  if index ~= 1 then return list.items end
  local out = {}
  for key in pairs(ForeverHoursDB.watch) do out[#out + 1] = { k = key, name = ns.ItemName(key) or "" } end
  table.sort(out, function(a, b) if a.name ~= b.name then return a.name < b.name end return tostring(a.k) < tostring(b.k) end)
  for i, e in ipairs(out) do out[i] = { k = e.k } end
  for _, e in ipairs(list.items) do out[#out + 1] = e end
  return out
end

function ns.AddToList(index, entry)
  local list = ForeverHoursDB.lists[index]
  if not list then return false end
  local added
  if index == 1 and entry.k then
    added = not ForeverHoursDB.watch[entry.k]
    if added then ns.ToggleWatch(entry.k) end
  else
    added = ns.AddEntry(list, entry)
  end
  if added then ns.Changed("lists") end
  return added
end

function ns.RemoveFromList(index, entry)
  local list = ForeverHoursDB.lists[index]
  if not list then return end
  if index == 1 and entry.k then
    if ForeverHoursDB.watch[entry.k] then ns.ToggleWatch(entry.k) end
  else
    local i = ns.FindEntry(list, entry)
    if i then table.remove(list.items, i) end
  end
  ns.Changed("lists")
end

function ns.NewList(name, items)
  local lists = ForeverHoursDB.lists
  if #lists >= ns.MAX_LISTS then return nil end
  lists[#lists + 1] = { name = ns.UniqueName(lists, name), items = items or {} }
  ns.Changed("lists")
  return #lists
end

function ns.RenameList(index, name)
  local list = ForeverHoursDB.lists[index]
  if not list or ns.CleanText(name) == list.name or ns.CleanText(name) == "" then return end
  list.name = ns.UniqueName(ForeverHoursDB.lists, name)
  ns.Changed("lists")
end

function ns.DeleteList(index)
  if index <= 1 or not ForeverHoursDB.lists[index] then return false end   -- the starred list always stays
  table.remove(ForeverHoursDB.lists, index)
  ns.Changed("lists")
  return true
end

-- by = -1 or 1. Returns the list's new place.
function ns.MoveList(index, by)
  local to = index + by
  if index <= 1 or to <= 1 or not ns.MoveItem(ForeverHoursDB.lists, index, to) then return index end
  ns.Changed("lists")
  return to
end

-- Pasted text becomes new lists. Returns how many, and how many lines made no sense.
function ns.ImportLists(text)
  local found, bad = ns.ReadLists(text, "Imported")
  local n = 0
  for _, l in ipairs(found) do
    if #l.items > 0 and ns.NewList(l.name, l.items) then n = n + 1 end
  end
  return n, bad
end

function ns.ExportList(index)
  local list = ForeverHoursDB.lists[index]
  return ns.ListText({ name = list.name, items = ns.ListItems(index) }, ns.ItemName)
end

-- An entry in words, for the screen.
function ns.EntryLabel(e)
  if e.k then return ns.ItemName(e.k) or ("Item " .. ns.ItemIDOf(e.k)) end
  local out = { e.t ~= "" and (e.exact and '"' .. e.t .. '"' or e.t) or nil }
  local class = e.class and C_Item.GetItemClassInfo and C_Item.GetItemClassInfo(e.class)
  if class then out[#out + 1] = e.sub and C_Item.GetItemSubClassInfo(e.class, e.sub) or class end
  local function Range(name, lo, hi, show)
    show = show or tostring
    if lo and hi and lo == hi then out[#out + 1] = name .. show(lo)
    elseif lo and hi then out[#out + 1] = name .. show(lo) .. "-" .. show(hi)
    elseif lo then out[#out + 1] = name .. show(lo) .. "+"
    elseif hi then out[#out + 1] = name .. "up to " .. show(hi) end
  end
  Range("", e.qmin, e.qmax, ns.QualityName)
  Range("level ", e.lmin, e.lmax)
  Range("item level ", e.imin, e.imax)
  Range("", e.pmin, e.pmax, ns.Money)
  return #out > 0 and table.concat(out, ", ") or "everything"
end

-------------------------------------------------------------------- searching
ns.MAX_RESULTS = 2000
local search = { rows = {}, byKey = {}, done = 0, total = 0, running = false }
ns.search = search
local TIMEOUT = 12

local function Finish(note)
  search.running, search.step = false, nil
  if note then search.note = note end
  ns.Changed("results")
end

function ns.StopSearch(note)
  ns.DropRequests("shop")
  ns.CancelJob("shop")
  search.token, search.pages = (search.token or 0) + 1, nil
  if search.running then Finish(note or "Stopped.") end
end

-- One query to the server per step: up to 100 stackable items at once, or one name.
local function Plan(entries)
  local steps, keys, wanted, missing = {}, {}, {}, 0
  for _, e in ipairs(entries) do
    if e.k and type(e.k) == "number" and ns.IsCommodity(ns.PlainKey(e.k)) then
      if #keys >= 100 then
        steps[#steps + 1] = { keys = keys, wanted = wanted }
        keys, wanted = {}, {}
      end
      keys[#keys + 1], wanted[e.k] = ns.PlainKey(e.k), e
    elseif e.k then
      local name = C_Item.GetItemInfo(ns.ItemIDOf(e.k))
      if name then steps[#steps + 1] = { text = name, exact = type(e.k) == "number", entry = e }
      else missing = missing + 1 end
    else
      steps[#steps + 1] = { text = e.t, exact = e.exact, entry = e }
    end
  end
  if #keys > 0 then table.insert(steps, 1, { keys = keys, wanted = wanted }) end
  return steps, missing
end

local function Query(step)
  local e, F = step.entry, Enum.AuctionHouseFilter
  local filters = {}
  if step.exact then filters[1] = F.ExactMatch end
  if e.qmin or e.qmax then
    local names = { [0] = "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality", "LegendaryQuality", "ArtifactQuality" }
    for q = e.qmin or 0, min(6, e.qmax or 6) do filters[#filters + 1] = F[names[q]] end
  end
  return {
    searchString = step.text or "", sorts = ns.Sorts("Price", "Name"), filters = filters,
    minLevel = e.lmin or 0, maxLevel = e.lmax or 0,
    itemClassFilters = e.class and { { classID = e.class, subClassID = e.sub } } or {},
  }
end

local Next

local function Watchdog(token, step)
  C_Timer.After(TIMEOUT, function()
    if search.token ~= token or search.step ~= step then return end
    -- still reading, or heard from not long ago: look again later
    if ns.JobRunning("shop") or step.heard and GetTime() - step.heard < TIMEOUT - 1 then Watchdog(token, step)
    elseif step.sent then search.note = "The auction house didn't answer one of the searches." Next(token)
    else Watchdog(token, step) end   -- still waiting for our turn
  end)
end

function Next(token)
  if token ~= search.token then return end
  search.at = (search.at or 0) + 1
  search.done = search.at - 1
  local step = search.steps[search.at]
  search.step = step
  if not step then Finish() return end
  ns.Request("shop", function()
    step.sent = true
    if step.keys then C_AuctionHouse.SearchForItemKeys(step.keys, ns.Sorts("Price", "Name"))
    else C_AuctionHouse.SendBrowseQuery(Query(step)) end
  end, { browse = true, failed = function() search.note = "The game refused one of the searches." Next(token) end })
  Watchdog(token, step)
  ns.Changed("results")
end

-- Start searching. entries = one list's entries, or a single search. Called from the player's click.
function ns.SearchFor(entries, label)
  if not ns.ahOpen then return false end
  ns.StopSearch()
  local token = search.token
  search.rows, search.byKey, search.note, search.label, search.at = {}, {}, nil, label, 0
  local steps, missing = Plan(entries)
  if missing > 0 and not search.waited then
    -- item names still on their way from the server: once more in a second
    search.waited, search.running, search.done, search.total = true, true, 0, #entries
    C_Timer.After(1, function()
      if search.token == token and ns.ahOpen then ns.SearchFor(entries, label) end
      search.waited = nil
    end)
    ns.Changed("results")
    return true
  end
  if missing > 0 then search.note = missing .. " items aren't known to your game yet and were left out. Try again in a moment." end
  search.steps, search.total, search.running = steps, #steps, true
  Next(token)
  return true
end

-- What's known about a search result. Names may arrive later (see ns.OnItemKeyInfo).
local function Facts(row)
  local info = ns.Ask(C_AuctionHouse.GetItemKeyInfo, row.itemKey)
  if info then row.name, row.quality, row.icon, row.commodity = info.itemName, info.quality, info.iconFileID, info.isCommodity end
  local id = row.itemKey.itemID
  row.class, row.sub = select(6, C_Item.GetItemInfoInstant(id))
  if not row.level then row.level = ns.Ask(C_AuctionHouse.GetItemKeyRequiredLevel, row.itemKey) end
  if not row.ilvl then
    local lvl = row.itemKey.itemLevel
    row.ilvl = lvl and lvl > 0 and lvl or select(4, C_Item.GetItemInfo(id))
  end
  return info ~= nil
end

local function Fits(row)
  local e = row.entry
  if e.k then return true end
  local ok, unsure = ns.Matches(e, row)
  row.unsure = unsure
  return ok
end

-- Compared with normal, and whether to buy now or wait.
function ns.Judge(row, ctx)
  local s = ns.StatsOr(ns.Store():Stats(row.key, ctx.now), ctx, row.key)
  local v = ns.BuyVerdict(s, row.price, ctx)
  row.stats, row.pct, row.verdict, row.rank, row.hour, row.hourPct = s, v.pct, v.verdict, v.rank, v.hour, v.hourPct
  row.normal = s and s.nobs >= ns.MIN_OBS_FOR_USUAL and ns.RefPrice(s) or nil
end

-- Prices changed: judge the results again, a few at a time.
function ns.Rejudge()
  if ns.JobRunning("judge") then search.again = true return end
  ns.Job("judge", function(pause)
    repeat
      search.again = false
      local rows, ctx = search.rows, ns.Context()
      for i = 1, min(300, #rows) do
        pause()
        if rows[i] then ns.Judge(rows[i], ctx) end
      end
    until not search.again
    ns.Changed("judged")
  end)
end

local function ReadPages(pause)
  while search.pages and search.pages[1] do
    local page = table.remove(search.pages, 1)
    if page.token ~= search.token then page.results, page.last = {}, false end   -- of a search that's over
    local step, ctx = page.step, ns.Context()
    for _, r in ipairs(page.results) do
      pause()
      local key = ns.KeyFromItemKey(r.itemKey)
      local entry = step.entry or step.wanted[key]
      local right = key and entry and r.minPrice and r.minPrice > 0
      if right and entry.k then right = key == ns.Canon(entry.k) or type(entry.k) == "string" and entry.k:find(":b", 1, true)
        and ns.ItemIDOf(key) == ns.ItemIDOf(entry.k) end
      if right and not search.byKey[key] and #search.rows < ns.MAX_RESULTS then
        local row = { key = key, itemKey = r.itemKey, price = r.minPrice, qty = r.totalQuantity or 0, own = r.containsOwnerItem, entry = entry }
        Facts(row)
        if Fits(row) then
          ns.Judge(row, ctx)
          search.byKey[key] = row
          search.rows[#search.rows + 1] = row
        end
      end
    end
    ns.Changed("results")
    if page.last then Next(page.token) end
  end
end

-- Browse results arrived. Only ours if we asked for them last.
function ns.ShopBrowse(results)
  local step = search.running and search.step
  if not step or not step.sent or not ns.ahOpen then return end
  step.heard, step.page = GetTime(), (step.page or 0) + 1
  local full = ns.Ask(C_AuctionHouse.HasFullBrowseResults) ~= false
  local last = results[#results]
  local pmax = step.entry and step.entry.pmax
  local past = pmax and last and last.minPrice and last.minPrice > pmax   -- cheapest first: the rest is dearer
  local enough = #search.rows + #results >= ns.MAX_RESULTS
  if enough and not full then search.note = "Showing the cheapest " .. ns.MAX_RESULTS .. " or so. Narrow the search to see the rest." end
  local more = not full and not past and not enough
  search.pages = search.pages or {}
  search.pages[#search.pages + 1] = { step = step, results = results, last = not more, token = search.token }
  if not ns.JobRunning("shop") then ns.Job("shop", ReadPages, function() Finish("Something went wrong reading the results.") end) end
  if more then
    local token = search.token
    ns.Request("shop", function() ns.BrowseSent() C_AuctionHouse.RequestMoreBrowseResults() end,
      { browse = true, failed = function() if search.step == step then search.note = "The game refused one of the searches." Next(token) end end })
  end
end

-- Somebody else's search (the player's own in Blizzard's window, or another addon's): its results replace
-- ours, so ours ends here.
function ns.OtherSearch()
  if search.running and not ns.sending then ns.StopSearch("Stopped, because another search was started.") end
end

function ns.ShopBrowseFailed()
  if search.running and search.step and search.step.sent then
    search.note = "The auction house couldn't do one of the searches."
    Next(search.token)
  end
end

-- An item's name and quality arrived: fill it in, and drop results that turn out not to match.
function ns.OnItemKeyInfo(itemID)
  local changed = false
  for i = #search.rows, 1, -1 do
    local row = search.rows[i]
    if row.itemKey.itemID == itemID and (not row.name or row.unsure) then
      Facts(row)
      if not Fits(row) then table.remove(search.rows, i) search.byKey[row.key] = nil end
      changed = true
    end
  end
  if changed then ns.Changed("results") end
end

-- Another auction house: its results mean nothing here.
ns.On("changed", function(what)
  if what == "house" and search.label then
    ns.StopSearch()
    search.rows, search.byKey, search.label, search.note = {}, {}, nil, nil
  end
end)

local WORD = { now = "buy now", wait = "wait", fair = "fair price", high = "above normal", unknown = "not enough data" }
function ns.ResultsCSV()
  return ns.CSV(search.rows, {
    { "Item", function(r) return r.name or r.itemKey.itemID end }, { "Item ID", function(r) return r.itemKey.itemID end },
    { "Price each (copper)", function(r) return r.price end }, { "Quantity", function(r) return r.qty end },
    { "Normal price (copper)", function(r) return r.normal end }, { "Percent of normal", function(r) return r.pct end },
    { "Item level", function(r) return r.ilvl end }, { "Required level", function(r) return r.level end },
    { "Now", function(r) return WORD[r.verdict] .. (r.verdict == "wait" and " until " .. ns.HourText(r.hour, ns.Now()) or "") end },
  })
end

-------------------------------------------------------------------- the listings of one item
-- What the last item search returned, cheapest first: { {unit, qty, own, id (item auctions)}, ... }
-- own = all of it is yours (or your other characters'). At a price you share with others, qty leaves out yours.
local function Yours(r)
  local owners = r.totalNumberOfOwners or 1
  return owners <= 1 and (r.containsOwnerItem or r.containsAccountItem) or owners == 2 and r.containsOwnerItem and r.containsAccountItem or false
end
function ns.Listings(itemKey, limit)
  local out = {}
  if not itemKey then return out end
  limit = limit or 60
  if ns.IsCommodity(itemKey) then
    local id = itemKey.itemID
    for i = 1, min(limit, C_AuctionHouse.GetNumCommoditySearchResults(id) or 0) do
      local r = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
      if r then
        local own = Yours(r)
        local qty = own and r.quantity or r.quantity - (r.containsOwnerItem and r.numOwnerItems or 0)
        if qty > 0 then out[#out + 1] = { unit = r.unitPrice, qty = qty, own = own } end
      end
    end
  else
    for i = 1, min(limit, C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0) do
      local r = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
      if r and r.buyoutAmount and r.buyoutAmount > 0 then
        out[#out + 1] = { unit = r.buyoutAmount, qty = r.quantity or 1, own = Yours(r), id = r.auctionID, link = r.itemLink }
      end
    end
  end
  return out
end

-- What `want` units would cost from these listings: total, how many there really are, dearest one.
function ns.CostOf(listings, want)
  local total, got, top = 0, 0, 0
  for _, l in ipairs(listings) do
    if got >= want then break end
    if not l.own then
      local n = min(l.qty, want - got)
      total, got, top = total + n * l.unit, got + n, max(top, l.unit)
    end
  end
  return total, got, top
end

-------------------------------------------------------------------- buying
-- Always two clicks, each its own: the first asks for the price (stackables) or arms the button (single
-- items), the second buys. Nothing is ever bought by a timer or an event.
--   buy.state: nil, "asking" (waiting for the price), "quoted" (press again to buy), "buying"
local buy = {}
ns.buy = buy

local function SetBuy(state, note, color)
  buy.state, buy.note, buy.noteColor = state, note, color
  ns.Changed("buy")
end

-- The game's answer doesn't say which question it belongs to. So there's never a second question before the
-- first is answered (or long enough ago), even if the first was given up.
local ANSWER = 5
ns.MAX_BUY = 100000
local unanswered

function ns.ResetBuy()
  if buy.state == "asking" or buy.state == "quoted" and buy.commodity then ns.Ask(C_AuctionHouse.CancelCommoditiesPurchase) end
  if buy.state ~= "buying" then buy.itemID, buy.qty, buy.unit, buy.total, buy.auction, buy.commodity = nil, nil, nil, nil, nil, nil SetBuy(nil) end
end

-- First click on a stackable item.
function ns.AskPrice(itemID, qty)
  if buy.state == "asking" or buy.state == "buying" then return end
  if qty < 1 then return end
  if unanswered and GetTime() - unanswered < ANSWER then SetBuy(nil, "Still waiting for the last price. Press again in a moment.", "warn") return end
  if not ns.CanSend() then SetBuy(nil, ns.BUSY, "warn") return end
  qty = min(qty, ns.MAX_BUY)
  unanswered = GetTime()
  buy.itemID, buy.qty, buy.commodity, buy.askedAt = itemID, qty, true, GetTime()
  SetBuy("asking", "Asking for the exact price...")
  C_AuctionHouse.StartCommoditiesPurchase(itemID, qty)
end

-- Second click.
function ns.ConfirmBuy()
  if buy.state ~= "quoted" then return end
  if buy.total > GetMoney() then SetBuy("quoted", "You don't have enough gold.", "bad") return end
  if not ns.CanSend() then SetBuy("quoted", ns.BUSY, "warn") return end
  local id, qty, auction, total = buy.itemID, buy.qty, buy.auction, buy.total
  buy.askedAt = GetTime()
  SetBuy("buying", "Buying...")
  if buy.commodity then C_AuctionHouse.ConfirmCommoditiesPurchase(id, qty)
  else C_AuctionHouse.PlaceBid(auction, total) end
end

-- First click on a single listing: nothing is sent, the button asks to be pressed again.
function ns.ArmBuy(listing, itemID)
  if buy.state == "buying" or listing.own or not listing.id then return end
  -- Blizzard's own Buyout button sends the row's price as it is, for one auction: so do we
  buy.itemID, buy.qty, buy.unit, buy.total, buy.auction, buy.commodity = itemID, 1, listing.unit, listing.unit, listing.id, false
  SetBuy("quoted")
end

function ns.OnPriceQuoted(unit, total)
  if buy.state == "quoted" and buy.commodity then   -- the price moved while the button waited: show the new one
    if total ~= buy.total then
      buy.unit, buy.total = unit, total
      SetBuy("quoted", "The price has just changed. Press again to buy at the new one.", "warn")
    end
    return
  end
  if buy.state ~= "asking" then unanswered = nil return end   -- the answer to a question that was given up
  -- an answer for a different number of items: a very late one. Ours is still to come.
  local whole = unit * buy.qty
  if total < whole * 0.5 or total > whole * 2 then return end
  unanswered = nil
  buy.unit, buy.total = unit, total
  -- does it fit the listings on screen? If not, the market moved, or this is a very late answer about another item
  local expected, got = ns.CostOf(ns.Listings(ns.PlainKey(buy.itemID)), buy.qty)
  if got >= buy.qty and (total < expected * 0.8 or total > expected * 1.25) then
    SetBuy("quoted", "This isn't what the list shows. Look at the price before you confirm.", "warn")
  else SetBuy("quoted") end
end

function ns.OnPriceUnavailable()
  unanswered = nil
  if buy.state ~= "asking" and not (buy.state == "quoted" and buy.commodity) then return end
  buy.commodity = nil
  SetBuy(nil, "That many aren't for sale any more. The list has been refreshed.", "warn")
  ns.Emit("bought")
end

local function Bought()
  local name = ns.ItemName(buy.itemID) or "it"
  local text = ("Bought %d x %s for %s."):format(buy.qty, name, ns.Coins(buy.total))
  buy.itemID, buy.qty, buy.unit, buy.total, buy.auction, buy.commodity = nil, nil, nil, nil, nil, nil
  SetBuy(nil, text, "good")
  ns.Emit("bought")
end
function ns.OnCommodityBought() if buy.state == "buying" and buy.commodity then Bought() end end
function ns.OnItemBought(auctionID) if buy.state == "buying" and buy.auction == auctionID then Bought() end end

-- The auction house dropped a request because too many came at once. It doesn't say which one.
function ns.OnBuyDropped()
  if buy.state == "asking" then
    buy.commodity, unanswered = nil, nil
    SetBuy(nil, ns.BUSY, "warn")
  elseif buy.state == "buying" then
    buy.commodity, buy.auction = nil, nil
    SetBuy(nil, "The auction house was too busy, so this may not have gone through. Check your mail before trying again.", "warn")
  end
end

function ns.OnBuyFailed()
  if buy.state == "asking" then unanswered = nil end
  if buy.state == "asking" or buy.state == "buying" then
    buy.commodity, buy.auction = nil, nil
    SetBuy(nil, "The auction house refused it. Somebody may have been faster.", "bad")
    ns.Emit("bought")
  end
end

-- Called now and then while the buy box is on screen: a price only holds for a while.
function ns.CheckQuote()
  if buy.state == "quoted" and buy.commodity then
    local left = ns.Ask(C_AuctionHouse.GetQuoteDurationRemaining)
    if left and left <= 0 then ns.ResetBuy() SetBuy(nil, "That price has expired. Ask again.", "warn") end
  elseif (buy.state == "asking" or buy.state == "buying") and GetTime() - (buy.askedAt or 0) > 15 then
    buy.commodity = nil
    SetBuy(nil, "No answer from the auction house. Check your mail before trying again.", "warn")
  end
end

-- Seconds a quoted price still holds, or nil.
function ns.QuoteLeft()
  local left = buy.state == "quoted" and buy.commodity and ns.Ask(C_AuctionHouse.GetQuoteDurationRemaining)
  return left and floor(left) or nil
end
