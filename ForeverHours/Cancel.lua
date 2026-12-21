-- ForeverHours: your own auctions, which are undercut, and cancelling them one click at a time. Created by Baj.
local _, ns = ...

ns.owned = {}      -- your active auctions: { {id, key, itemKey, link, unit, qty, left, bidder}, ... }
local check = { running = false, done = 0, total = 0 }
ns.check = check
local pending = {} -- auction id -> when you cancelled it

-- Everything for the list: each auction with ns.CancelAdvice's verdict.
function ns.CancelRows(ctx)
  local rows = {}
  for _, a in ipairs(ns.owned) do
    local cost = ns.Ask(C_AuctionHouse.GetCancelCost, a.id) or 0
    local s = ns.StatsOr(ns.Store():Stats(a.key, ctx.now), ctx, a.key)
    local ladder = ns.LadderFor(a.key)
    local r = ns.CancelAdvice({ unit = a.unit, qty = a.qty, left = a.left, cost = cost, key = a.key }, ladder, s, ctx, ns.VendorPrice(a.key))
    r.a, r.id, r.key, r.unit, r.qty, r.left, r.cost, r.stats = a, a.id, a.key, a.unit, a.qty, a.left, cost, s
    r.checkedAt = ladder and ns.ladderAt[a.key] or nil
    r.going = pending[a.id] and GetTime() - pending[a.id] < 15 or false
    rows[#rows + 1] = r
  end
  return rows
end

-- The undercut auction to cancel next, or nil.
function ns.NextToCancel(rows)
  for _, r in ipairs(rows) do
    if r.state == "cancel" and not r.going and ns.Ask(C_AuctionHouse.CanCancelAuction, r.id) ~= false then return r end
  end
end

-- Cancel ONE auction. Only ever called from its own click.
function ns.CancelOne(id)
  if pending[id] and GetTime() - pending[id] < 15 then return false end
  if not ns.CanSend() then check.note = ns.BUSY ns.Changed("mine") return false end
  check.note = nil
  pending[id] = GetTime()
  C_AuctionHouse.CancelAuction(id)
  ns.Changed("mine")
  return true
end

function ns.OnAuctionCanceled(id)
  for i = #ns.owned, 1, -1 do if ns.owned[i].id == id then table.remove(ns.owned, i) end end
  pending[id] = nil
  check.note = nil
  ns.Changed("mine")
  ns.RequestOwned()
end

function ns.OnCancelDropped()
  if next(pending) then
    pending = {}
    check.note = "The auction house was too busy, so that one may still be up."
    ns.Changed("mine")
    ns.RequestOwned()
  end
end

function ns.OnCancelFailed()
  if next(pending) then
    pending = {}
    check.note = "The auction house refused it. It may have sold or run out."
    ns.Changed("mine")
    ns.RequestOwned()
  end
end

-------------------------------------------------------------------- checking for undercuts, item by item
local function StopCheck()
  check.running, check.waiting = false, nil
  ns.DropRequests("check")
  ns.Changed("mine")
end
ns.StopCheck = StopCheck

function ns.CheckUndercuts()
  if check.running then StopCheck() return end
  if not ns.ahOpen then return end
  local seen, list = {}, {}
  for _, a in ipairs(ns.owned) do
    if not seen[a.key] and a.itemKey then seen[a.key] = true list[#list + 1] = a end
  end
  check.waiting, check.done, check.total, check.running, check.note = {}, 0, #list, #list > 0, nil
  if #list == 0 then check.note = "You have no auctions up." ns.Changed("mine") return end
  for _, a in ipairs(list) do
    check.waiting[a.key] = true
    ns.RequestListings("check", a.itemKey)
  end
  local run = {}
  check.run = run
  -- if some answers never come, stop waiting for them once everything has been asked
  local function Watch()
    if check.run ~= run or not check.running then return end
    if ns.RequestsWaiting("check") > 0 then check.quiet = nil
    elseif not check.quiet then check.quiet = GetTime()
    elseif GetTime() - check.quiet > 10 then
      check.quiet, check.note = nil, (check.total - check.done) .. " items couldn't be checked."
      StopCheck()
      return
    end
    C_Timer.After(1, Watch)
  end
  Watch()
  ns.Changed("mine")
end

ns.On("listings", function(key)
  if check.running and check.waiting[key] then
    check.waiting[key], check.done = nil, check.done + 1
    if check.done >= check.total then StopCheck() end
  end
end)
