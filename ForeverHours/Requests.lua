-- ForeverHours: everything the auction tabs ask the server goes through one polite queue. Created by Baj.
-- One request at a time, only when the auction house says it's ready, and well under the game's limit of 100
-- item searches a minute. Requests only ever come from something the player clicked. Nothing here posts,
-- buys, bids or cancels: those run directly in the click that asked for them.
local _, ns = ...

ns.SEARCHES_PER_MINUTE = 80
local GAP = 0.2          -- seconds between two requests, so the game has time to say it's busy

local queue, searches, lastSent, ticker = {}, {}, -1, nil

local function Clock() return GetTime() end

local function SearchesLeft()
  local now = Clock()
  while searches[1] and now - searches[1] >= 60 do table.remove(searches, 1) end
  return ns.SEARCHES_PER_MINUTE - #searches
end

local function Step()
  local r = queue[1]
  if not r or not ns.ahOpen then
    if ticker then ticker:Cancel() ticker = nil end
    return
  end
  if Clock() - lastSent < GAP or not ns.ServerReady() then return end
  if r.search and SearchesLeft() <= 0 then return end
  table.remove(queue, 1)
  lastSent = Clock()
  if r.search then searches[#searches + 1] = lastSent end
  ns.sending = true   -- so our notes of the player's own searches leave this one out (see Events)
  local ok, err = pcall(r.fn)
  ns.sending = false
  if not ok and r.failed then r.failed(err) end
end

-- May a post, purchase or cancel be sent now? The auction house drops what comes too soon, and Blizzard's own
-- buttons wait for the same signal.
ns.BUSY = "The auction house is busy for a moment. Press again."
function ns.CanSend() return ns.ahOpen and ns.ServerReady() end

-- group: a name, so a newer search can replace an older one. opts.search = counts as an item search.
function ns.Request(group, fn, opts)
  if not ns.ahOpen then return end
  queue[#queue + 1] = { group = group, fn = fn, search = opts and opts.search, failed = opts and opts.failed }
  if not ticker then ticker = C_Timer.NewTicker(0.1, Step) end
  Step()
end

-- Forget requests that haven't been sent yet.
function ns.DropRequests(group)
  for i = #queue, 1, -1 do if not group or queue[i].group == group then table.remove(queue, i) end end
end

function ns.RequestsWaiting(group)
  local n = 0
  for _, r in ipairs(queue) do if r.group == group then n = n + 1 end end
  return n
end

local function Sorts(...)
  local out = {}
  for i, name in ipairs({ ... }) do out[i] = { sortOrder = Enum.AuctionHouseSortOrder[name], reverseSort = false } end
  return out
end
ns.Sorts = Sorts

-- Every listing of one item, cheapest first. The answer arrives through ns.On("listings", ...).
function ns.RequestListings(group, itemKey)
  ns.Request(group, function()
    C_AuctionHouse.SendSearchQuery(itemKey, ns.IsCommodity(itemKey) and Sorts("Price", "Name") or Sorts("Buyout", "Bid"), true)
  end, { search = true })
end

-- Your own auctions, again (after posting or cancelling). Several requests in a row become one.
function ns.RequestOwned()
  ns.DropRequests("owned")
  ns.Request("owned", function() C_AuctionHouse.QueryOwnedAuctions({}) end)
end
