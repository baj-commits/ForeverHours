-- ForeverHours: what to sell and at what price, and posting it. Created by Baj.
local _, ns = ...

local floor, max = math.floor, math.max

local sell = { item = nil }
ns.sell = sell

-- What's in your bags that the auction house takes: BagItems' entries plus name, icon, quality, loc, hidden.
function ns.SellItems(filter, showHidden)
  local out, hiddenCount = {}, 0
  filter = filter and ns.Lower(filter) or ""
  for _, b in ipairs(ns.BagItems()) do
    -- stack by stack: a damaged or partly used one can't be sold, the others can
    local loc, count = nil, 0
    for _, st in ipairs(b.stacks) do
      local at = ItemLocation:CreateFromBagAndSlot(st.bag, st.slot)
      if ns.Ask(C_AuctionHouse.IsSellItemValid, at, false) ~= false then
        if not loc then loc, b.bag, b.slot = at, st.bag, st.slot end
        count = count + st.count
      end
    end
    if loc then
      b.count = count
      local hidden = ForeverHoursDB.hidden[b.id] or false
      if hidden then hiddenCount = hiddenCount + 1 end
      local name = ns.ItemName(b.id)
      if (showHidden or not hidden) and (filter == "" or name and ns.Lower(name):find(filter, 1, true)) then
        b.name, b.loc, b.hidden = name, loc, hidden
        b.icon, b.quality = C_Item.GetItemIconByID(ns.ItemIDOf(b.id)), C_Item.GetItemQualityByID(ns.ItemIDOf(b.id))
        out[#out + 1] = b
      end
    end
  end
  table.sort(out, function(x, y)
    if (x.name or "~") ~= (y.name or "~") then return (x.name or "~") < (y.name or "~") end
    return tostring(x.id) < tostring(y.id)
  end)
  return out, hiddenCount
end

function ns.HideItem(key, hide)
  ForeverHoursDB.hidden[key] = hide and true or nil
  ns.Changed("bags")
end

-- The duration used on our Selling tab: your choice there, or else the one in Blizzard's own window.
function ns.SellDuration() return ns.Setting("duration") or ns.Duration() end

-------------------------------------------------------------------- the item being sold
-- Choose an item from the list. Its listings are asked for (the player clicked it).
function ns.PickItem(b)
  ns.DropRequests("sell")
  sell.pending, sell.note = nil, nil
  if not b then sell.item = nil ns.Changed("sell") return end
  local itemKey = ns.Ask(C_AuctionHouse.GetItemKeyFromItem, b.loc)
  local status = ns.Ask(C_AuctionHouse.GetItemCommodityStatus, b.loc) or 0
  sell.item = { key = b.id, loc = b.loc, itemKey = itemKey, commodity = status == 2, known = status ~= 0, name = b.name, icon = b.icon,
    quality = b.quality, count = b.count, max = ns.Ask(C_AuctionHouse.GetAvailablePostCount, b.loc) or b.count, vendor = b.vendor }
  if itemKey then
    if status == 2 then itemKey = ns.PlainKey(ns.ItemIDOf(b.id)) sell.item.itemKey = itemKey end
    ns.RequestListings("sell", itemKey)
  end
  ns.Changed("sell")
end

-- The price to post at, why, and what we know. Falls back to the cheapest listing when there's no history.
function ns.SuggestPrice(key, ctx)
  local s = ns.StatsOr(ns.Store():Stats(key, ctx.now), ctx, key)
  local ladder, live = ns.LadderFor(key), ns.live[key]
  live = live and ctx.now - live.ts <= 3600 and live.price or nil
  if s and s.nobs >= ns.MIN_OBS_FOR_USUAL then
    local price, why, hold, stale = ns.PostPrice(s, ladder, live, ctx)
    return price, why, s, hold, stale
  end
  local lowest = ladder and ladder[1] and ladder[1][1] or live
  if lowest then return ns.Undercut(lowest, ctx), ns.UndercutText(ctx, lowest) .. " the cheapest (normal price not known yet)", s end
  if ladder then return nil, "nobody else is selling this, and its normal price isn't known yet", s end
  return nil, "no prices known yet", s
end

-- Everything the summary shows for a price, quantity and duration.
function ns.SaleSummary(item, price, qty, duration, ctx)
  ns.RememberSlot(item.key, item.loc, item.count)
  local depEach, estimate = ns.Deposit(item.key, qty, duration)
  local s = ns.StatsOr(ns.Store():Stats(item.key, ctx.now), ctx, item.key)
  local total = price * qty
  local fee = floor(total * ctx.cutPct / 100 + 0.5)
  return {
    total = total, fee = fee, keep = total - fee, deposit = floor(depEach * qty + 0.5), depositEstimate = estimate,
    days = ns.DaysToSell(s, ns.UnitsAhead(ns.LadderFor(item.key), price), qty),
    warnings = ns.PostWarnings(price, s, item.vendor, ctx, ns.Coins), stats = s,
  }
end

-------------------------------------------------------------------- posting: one auction per click
-- Returns true if the game was asked to post. The game may answer that it wants a confirmation: that is a
-- second click of its own (ns.ConfirmPost).
function ns.Post(item, price, qty, duration)
  if sell.busy then return false end   -- until it's answered, or our tab gives up waiting
  if not ns.CanSend() then
    sell.note, sell.noteColor = ns.BUSY, "warn"
    ns.Changed("sell")
    return false
  end
  local loc = item.loc
  if not (loc and loc:IsValid()) or ns.KeyFromLocation(loc) ~= ns.Canon(item.key) then
    sell.note, sell.noteColor = "That item has moved. Pick it again.", "warn"
    ns.Changed("bags", "sell")
    return false
  end
  price = ns.RoundPrice(price, { step = ns.PriceStep() })
  sell.busy, sell.last = GetTime(), { name = item.name, qty = qty, price = price, key = item.key }
  sell.note, sell.noteColor = "Posting...", "muted"
  sell.series = not item.commodity and qty > 1 and { done = 0, created = 0, total = qty } or nil
  local confirm
  if item.commodity then confirm = C_AuctionHouse.PostCommodity(loc, duration, qty, price)
  else confirm = C_AuctionHouse.PostItem(loc, duration, qty, nil, price) end
  if confirm then
    sell.busy = nil
    sell.pending = { item = item, loc = loc, duration = duration, qty = qty, price = price }
    sell.note, sell.noteColor = "The game asks you to confirm this one. Press Confirm to post it.", "warn"
    -- Blizzard's own question can only confirm what was posted from its own window, so close it
    C_Timer.After(0, function() if sell.pending and StaticPopup_Hide then StaticPopup_Hide("AUCTION_HOUSE_POST_WARNING") end end)
  end
  ns.Changed("sell")
  return true
end

-- Anything changed since the game asked: forget the question.
function ns.DropPending()
  if sell.pending then sell.pending, sell.series, sell.note = nil, nil, nil ns.Changed("sell") end
end

function ns.ConfirmPost()
  local p = sell.pending
  if not p then return end
  if not p.loc:IsValid() or ns.KeyFromLocation(p.loc) ~= ns.Canon(p.item.key) then
    ns.DropPending()
    sell.note, sell.noteColor = "That item has moved. Pick it again.", "warn"
    ns.Changed("bags", "sell")
    return
  end
  if not ns.CanSend() then sell.note, sell.noteColor = ns.BUSY, "warn" ns.Changed("sell") return end
  sell.pending, sell.busy = nil, GetTime()
  sell.note, sell.noteColor = "Posting...", "muted"
  if p.item.commodity then C_AuctionHouse.ConfirmPostCommodity(p.loc, p.duration, p.qty, p.price)
  else C_AuctionHouse.ConfirmPostItem(p.loc, p.duration, p.qty, nil, p.price) end
  ns.Changed("sell")
end

local function Posted()
  local key = sell.last.key
  sell.note, sell.noteColor = ("Posted %d x %s at %s each."):format(sell.last.qty, sell.last.name or "item", ns.Coins(sell.last.price)), "good"
  sell.busy, sell.last, sell.series = nil, nil, nil
  ns.Emit("posted", key)
end

-- Several pieces of gear go up as separate auctions, one after another. `done` = how many so far.
local function Progress(done)
  local S = sell.series
  S.done = max(S.done, done)
  sell.busy = GetTime()   -- still going
  if S.done >= S.total then
    -- events still to come belong to these; if none came at all, this server doesn't send them
    sell.late = S.created > 0 and { n = S.total - S.created, at = GetTime() } or nil
    Posted()
  else
    sell.note, sell.noteColor = ("Posting: %d of %d are up..."):format(S.done, S.total), "muted"
    ns.Changed("sell")
  end
end

function ns.OnAuctionCreated()
  local late = sell.late
  if late and late.n > 0 and GetTime() - late.at < 2 then late.n = late.n - 1
  elseif sell.busy and sell.series then
    sell.series.created = sell.series.created + 1
    Progress(sell.series.created)
  elseif sell.busy and sell.last then Posted() end
  ns.RequestOwned()
end
function ns.OnSeriesUpdate(done, total)
  if sell.busy and sell.series and total == sell.series.total then Progress(done) end
end

-- It stopped part of the way, or never got an answer: say how far it came.
function ns.StopSeries(why)
  local S = sell.series
  sell.busy, sell.series = nil, nil
  sell.note, sell.noteColor = ("%s %d of %d are up. Look at your auctions before posting the rest."):format(why, S.done, S.total), "warn"
  ns.Changed("sell", "bags")
  ns.RequestOwned()
end
function ns.OnSeriesFailed() if sell.busy and sell.series then ns.StopSeries("Posting stopped.") end end

-- The auction house dropped a request because too many came at once. It doesn't say which one.
function ns.OnPostDropped()
  if not sell.busy or sell.series and sell.series.done > 0 then return end
  sell.busy, sell.series = nil, nil
  sell.note, sell.noteColor = "The auction house was too busy, so this may not be up. Look at your auctions before trying again.", "warn"
  ns.Changed("sell")
end

function ns.OnPostFailed()
  if sell.busy then
    if sell.series and sell.series.done > 0 then ns.StopSeries("Posting stopped.") return end
    sell.busy, sell.pending, sell.series = nil, nil, nil
    sell.note, sell.noteColor = "The auction house refused it. Check your gold for the deposit, then try again.", "bad"
    ns.Changed("sell")
  end
end

-- How much to post at once: no more than sells in about five days, when that's known.
function ns.SuggestQuantity(item, s)
  local n = ns.Sellable(s)
  if n >= 1 and n < item.max then return n, true end
  return max(1, item.max), false
end
