-- ForeverHours: the sniper, which searches your starred and most valuable items one by one. Created by Baj.
local _, ns = ...

local max = math.max
local Now, Print = ns.Now, ns.Print

-- Searches a list of items one after another (one search every 3 s) while the AH is open.
-- New deals play a sound. Buying is always your own click.
ns.sniper = { active = false, queue = {}, pos = 0, ready = false }

-- What to search for: starred items first, then the 40 most valuable, fastest-moving ones you have
-- history for. Looks at every item, so it's worked out in the background.
local function FindTargets()
  if ns.JobRunning("sniper") then return end
  local st, ctx = ns.Store(), ns.Context()
  ns.Job("sniper", function(pause)
    local list, seen, ranked, stars, named = {}, {}, {}, {}, {}
    for id in pairs(ForeverHoursDB.watch) do stars[#stars + 1] = id seen[id] = true end
    table.sort(stars, function(a, b) return tostring(a) < tostring(b) end)
    -- searches go by name, so one search covers every suffix of an item
    for _, id in ipairs(stars) do
      local base = ns.ItemIDOf(id)
      if not named[base] then named[base] = true list[#list + 1] = id end
    end
    for _, id in ipairs(st:Keys()) do
      pause()
      local h = not seen[id] and st:Head(id)
      local price = h and max(h.lk, h.lm)
      if h and price >= ctx.minPrice then
        ranked[#ranked + 1] = { id = id, v = price * max(1, h.c >= 3300 and h.d * 86400 / h.c or 1) }
      end
    end
    ns.Sort(ranked, function(a, b) return a.v > b.v end, pause)
    local added = 0
    for _, r in ipairs(ranked) do
      if added >= 40 then break end
      local s = not named[ns.ItemIDOf(r.id)] and st:Stats(r.id, Now())
      if s and s.usual >= ctx.minPrice and s.nobs >= ns.MIN_OBS_FOR_USUAL and not ns.DoesNotSell(s) then
        list[#list + 1], added = r.id, added + 1
        named[ns.ItemIDOf(r.id)] = true
      end
      pause()
    end
    ns.sniper.queue, ns.sniper.pos, ns.sniper.ready = list, 0, true
  end)
end

-- Has the server dealt with our last request? Asking faster than this only gets you throttled.
function ns.ServerReady()
  return not (C_AuctionHouse and ns.Ask(C_AuctionHouse.IsThrottledMessageSystemReady) == false)
end

local function SniperStop(why)
  local sn = ns.sniper
  if sn.active then
    sn.active = false
    if why then Print("sniper stopped: " .. why) end
  end
  ns.Emit("scan")
end
ns.SniperStop = SniperStop

local function SniperStep(gen)
  local sn = ns.sniper
  if not sn.active or gen ~= sn.gen then return end
  if not ns.ahOpen then SniperStop("auction house closed.") return end
  -- don't fight the player's own searches, and respect the AH's message throttle
  local busy = (Now() - (ns.lastManualSearch or 0) < 20) or ns.scan.state ~= "idle"
  -- its results would push yours off our own auction tabs
  if ns.ahTab and ns.ahTab ~= "home" then busy = true end
  -- only search while the AH shows its normal browse list (not while you're in an item, buying or selling)
  local ah = AuctionHouseFrame
  if not busy and ah and ah.GetDisplayMode and AuctionHouseFrameDisplayMode then
    local ok, mode = pcall(ah.GetDisplayMode, ah)
    if ok and mode and mode ~= AuctionHouseFrameDisplayMode.Buy then busy = true end
  end
  if not busy and not ns.ServerReady() then busy = true end
  if busy then sn.status = "paused while you use the AH" C_Timer.After(1, function() SniperStep(gen) end) return end
  if #sn.queue == 0 and not sn.ready then
    FindTargets()
    sn.status = "getting ready..."
    C_Timer.After(1, function() SniperStep(gen) end)
    return
  end
  if #sn.queue == 0 then
    SniperStop("no items to search yet. Scan first, or watch items with the star.")
    return
  end
  if not ns.SniperSendNext() then SniperStop("this client refused automatic searches. Use the rows' Find instead.") return end
  C_Timer.After(3, function() SniperStep(gen) end)
end

-- Search the next item in the sniper's list once. Returns false if the client refused.
function ns.SniperSendNext()
  local sn = ns.sniper
  sn.pos = sn.pos % #sn.queue + 1
  local key = sn.queue[sn.pos]
  local id = ns.ItemIDOf(key)
  local name = id and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id)
  if name then
    ns.sniperQuerying, ns.sniperQueryAt = true, Now()
    local ok = pcall(C_AuctionHouse.SendBrowseQuery, {
      searchString = name, minLevel = 0, maxLevel = 0, filters = {}, itemClassFilters = {},
      sorts = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } },
    })
    ns.sniperQuerying = false
    if not ok then return false end
    sn.current, sn.status = name, nil
  elseif id and C_Item and C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(id)
  end
  return true
end

-- Key binding "ForeverHours: next sniper search": one search per key press. A key press counts as
-- your own action, so this works even where the game blocks automatic searches.
function ForeverHours_SniperStepKey()
  if not ns.ahOpen then Print("open the auction house first.") return end
  if ns.scan.state ~= "idle" or not ns.ServerReady() then return end   -- too soon: press again in a moment
  if #ns.sniper.queue == 0 then
    if ns.sniper.ready then Print("no items to search yet. Scan first, or watch items with the star.")
    else Print("working out what to search. Press again in a second.") end
    FindTargets()
    return
  end
  if not ns.SniperSendNext() then Print("the game refused the search.") end
end

function ns.ToggleSniper()
  local sn = ns.sniper
  if sn.active then SniperStop() return end
  if not ns.ahOpen then Print("open the auction house first.") return end
  if ns.sniperBlocked then
    Print("the game blocked automatic searches this session. Bind a key to " .. ns.Theme.Color("accent", "ForeverHours: next sniper search") .. " "
      .. "(Esc > Options > Keybindings > AddOns) and press it to search one item at a time.")
    return
  end
  sn.active, sn.queue, sn.ready, sn.status = true, {}, false, "getting ready..."
  sn.gen = (sn.gen or 0) + 1
  Print("sniper on: it searches your starred items first, then valuable ones, one every 3 s. "
    .. "Your AH list will change as it searches; it pauses while you use the AH. New deals beep.")
  ns.Emit("scan")
  SniperStep(sn.gen)
end

-- The game refused something this addon did. Only a refused search is about the sniper.
function ns.OnBlocked(what)
  local sn = ns.sniper
  local search = type(what) == "string" and what:find("SendBrowseQuery", 1, true)
  if what == nil then search = sn.active and Now() - (ns.sniperQueryAt or 0) <= 2 end
  if not search then return end
  ns.sniperBlocked = true
  SniperStop("the game blocked automatic searches. Bind a key to \"ForeverHours: next sniper search\" "
    .. "(Keybindings > AddOns) to search one item per press, or use Find on each row.")
end
