-- ForeverHours: settings, which auction house you're at, and its price store. Created by Baj.
local _, ns = ...

local floor, max = math.floor, math.max
function ns.Print(msg) print(ns.Theme.PREFIX .. msg) end

local function Now() return (GetServerTime and GetServerTime()) or time() end
ns.Now = Now

-- Call a game function that may be missing or may refuse: returns its first result, or nil.
function ns.Ask(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if ok then return v end
end

ns.DEFAULTS = {
  lookahead = 3,      -- hours ahead the Buy list looks
  buyPct = 10,        -- "cheap" = at least this % under usual
  dealPct = 10,       -- deals need this % profit after reselling at usual minus the AH cut
  flipPct = 15,       -- flips need this % gap between the cheapest and dearest hour
  cutPct = false,     -- AH cut; false = automatic (5% faction AH, 15% Blackwater)
  minPrice = 1000,    -- ignore items usually worth less than this (copper) - 10 silver
  minTurn = 0.5,      -- ignore items with fewer est. units leaving the AH per day (when known)
  recordFloor = 20,   -- don't record history for items whose lowest price is under this (copper)
  sound = true,       -- play a sound when a sniper search finds a new deal
  tooltip = true,
  openWithAH = false, -- open our window by itself when you open the auction house
  dock = true,        -- put it beside the auction house when it is opened there
  advanced = false,   -- show the Flip tab and the settings in Help
  auctionator = true, -- use Auctionator's saved prices for items ForeverHours hasn't seen enough
  undercutMode = "step",  -- "step" (one copper), "percent", "fixed" or "match"
  undercutPct = 5, undercutFixed = 100,
  duration = false,   -- posting time on the Selling tab: 1, 2 or 3; false = as in Blizzard's window
  sellNext = true,    -- after posting, pick the next item
  autoScan = false,   -- start a full scan when the auction house opens, if one is allowed
  tabShop = true, tabSell = true, tabCancel = true, tabHome = true,   -- our tabs on the auction house
}

function ns.Setting(k)
  local v = ForeverHoursDB.settings[k]
  if v == nil then v = ns.DEFAULTS[k] end
  return v
end

-------------------------------------------------------------------- telling each other
-- ns.On("listings", fn) runs fn whenever ns.Emit("listings", ...) is called.
local listeners = {}
function ns.On(what, fn)
  listeners[what] = listeners[what] or {}
  table.insert(listeners[what], fn)
end
function ns.Emit(what, ...)
  for _, fn in ipairs(listeners[what] or {}) do fn(...) end
end

-------------------------------------------------------------------- what changed
-- Every list on screen says which of these it depends on, and is only rebuilt when one of them changed:
--   prices (browsing, item searches), scan (a full scan finished), deals, bags, mine (your auctions),
--   watch (stars), settings, house, recipes, warm (statistics worked out); and on the auction tabs: lists, results, buy, sell
ns.versions = {}
function ns.Changed(...)
  for i = 1, select("#", ...) do
    local what = select(i, ...)
    ns.versions[what] = (ns.versions[what] or 0) + 1
  end
  ns.Emit("changed", ...)
end

-------------------------------------------------------------------- which auction house
-- Forever has one AH per region, ruleset and faction, plus the neutral Blackwater AH
-- (Booty Bay, Gadgetzan, Everlook) with a 15% cut. Each is its own market.
local REGIONS = { [1] = "US", [2] = "KR", [3] = "EU", [4] = "TW", [5] = "CN" }
local NEUTRAL_AREAS = { 35, 976, 2255 }   -- Booty Bay, Gadgetzan, Everlook: area ids, so any language works

-- Ruleset of the character you're on, from the game's own rules (ids as fallback if a name is missing).
local function Ruleset()
  if not (C_GameRules and C_GameRules.IsGameRuleActive) then return "Normal", false end
  local R = (Enum and Enum.GameRule) or {}
  local function On(rule) return ns.Ask(C_GameRules.IsGameRuleActive, rule) == true end
  if On(R.HardcoreRuleset or 10) then return "Hardcore", true end
  local pvp, rp = On(R.PvPRuleset or 213), On(R.RPRuleset or 214)
  if pvp and rp then return "RP-PvP", true end
  if pvp then return "PvP", true end
  if rp then return "RP", true end
  return "Normal", true
end
ns.Ruleset = Ruleset

-- Blackwater: the auctioneer you're talking to has no faction (goblins). If the auctioneer can't be read,
-- compare where you are with the game's own names for the three goblin towns.
function ns.AtNeutralAH()
  if UnitExists and UnitExists("npc") then
    local f = UnitFactionGroup("npc")
    return f ~= "Alliance" and f ~= "Horde"
  end
  local here = {}
  for _, fn in ipairs({ GetZoneText or false, GetSubZoneText or false, GetMinimapZoneText or false }) do
    local text = fn and fn()
    if text and text ~= "" then here[text] = true end
  end
  for _, area in ipairs(NEUTRAL_AREAS) do
    local name = C_Map and ns.Ask(C_Map.GetAreaInfo, area)
    if name and here[name] then return true end
  end
  return false
end

-- Region, ruleset and faction of the character you're on. Re-checked at login and every AH visit.
-- A per-character ruleset override (/fh house) wins over detection, in case the game reports it wrong.
function ns.CharKey()
  local name, realm
  if UnitFullName then name, realm = UnitFullName("player") end
  if GetRealmName and GetRealmName() then realm = GetRealmName() end   -- the form 1.2.3 saved overrides under
  return (name or UnitName("player") or "?") .. "-" .. (realm or "")
end

function ns.Detect()
  local rules, known = Ruleset()
  local override = ForeverHoursDB and ForeverHoursDB.rulesOverride and ForeverHoursDB.rulesOverride[ns.CharKey()]
  ns.rules, ns.rulesKnown, ns.rulesOverridden = override or rules, known, override ~= nil
  local rid = GetCurrentRegion and GetCurrentRegion() or 0
  ns.region = REGIONS[rid] or ("Region" .. rid)
  ns.faction = UnitFactionGroup("player") or "Alliance"
end

-- Names of your characters on this account, so the full scan can tell your auctions from others'.
function ns.IsMyName(owner)
  if not owner or owner == "" then return false end
  local base = owner:match("^([^%-]+)") or owner
  if base == UnitName("player") then return true end
  return ForeverHoursDB.alts and ForeverHoursDB.alts[base] or false
end

function ns.HouseKey()
  if not ns.rules then ns.Detect() end
  local side = ns.neutral and "Blackwater" or ns.faction
  return ("%s-%s-%s"):format(ns.region, ns.rules, side)
end

function ns.HouseName()
  if not ns.rules then ns.Detect() end
  return ("%s AH · %s %s"):format(ns.neutral and "Blackwater" or ns.faction, ns.region, ns.rules)
end

function ns.CutPct()
  local v = ns.Setting("cutPct")
  if v then return v end
  return ns.HouseKey():find("Blackwater", 1, true) and 15 or 5
end

-------------------------------------------------------------------- the store for the current house
local store, storeKey

local function ForgetSession()
  ns.live, ns.ladder, ns.ladderAt, ns.deals, ns.mine, ns.owned = {}, {}, {}, {}, {}, {}
  ns.farmList, ns.flipList = nil, nil
  ns.ForgetTrimmed()
end

function ns.Store()
  local key = ns.HouseKey()
  if store and storeKey == key then return store end
  if store then
    store:Flush()
    store:Evict()
    if ns.ClearExternal then ns.ClearExternal() end
    ForgetSession()
  end
  ForeverHoursDB.houses[key] = ForeverHoursDB.houses[key] or {}
  store, storeKey = ns.OpenStore(ForeverHoursDB.houses[key]), key
  store.pruneBefore = Now() - ns.WINDOW
  ns.Changed("house")
  return store
end

-- Write everything unsaved. Called when the AH closes and at logout.
function ns.SaveStore()
  if store then store:Flush() store:Evict() end
end

function ns.ResetStore()
  store, storeKey = nil, nil
  ForgetSession()
  ns.Changed("house")
end

-- Delete everything learned about the current auction house (the player asked twice).
function ns.ForgetHouse()
  ns.CancelJob("scan") ns.CancelJob("browse")
  ns.scan.state = "idle"
  ForeverHoursDB.houses[ns.HouseKey()] = {}
  ns.ResetStore()
  ns.Print("price history for " .. ns.HouseName() .. " deleted.")
end

-- Drop old data from every saved auction house, once per session, a little at a time.
function ns.PruneAll()
  ns.Job("prune", function(pause)
    local now, keys = Now(), {}
    for key in pairs(ForeverHoursDB.houses) do keys[#keys + 1] = key end
    for _, key in ipairs(keys) do
      local house = ForeverHoursDB.houses[key]
      if house then
        local current = key == storeKey
        local st = current and store or ns.OpenStore(house)
        st:Prune(now, pause)
        if not current and key ~= storeKey and not next(house.items) and not next(house.hours) then
          ForeverHoursDB.houses[key] = nil
        end
      end
    end
  end)
end

-- Statistics by item key, worked out when first asked for.
local statsProxy = setmetatable({}, { __index = function(_, key) return ns.Store():Stats(key, Now()) end })
function ns.GetStats() return statsProxy end

-- Number of items with any history (counted again only when it can have changed).
local countKey, count
function ns.ItemCount()
  local key = table.concat({ tostring(storeKey), ns.versions.scan or 0, ns.versions.house or 0, ns.versions.prices or 0 }, ":")
  if countKey ~= key then
    countKey, count = key, 0
    for _ in pairs(ns.Store().house.items) do count = count + 1 end
  end
  return count
end

-- Items worth working out in full for the Farming and Flip lists: ones with a measured sales speed. That
-- check reads only the start of each record, so thousands of items cost little.
local function Candidates(st, minTurn, minPrice, wanted, pause)
  local out, keys, now = {}, st:Keys(), Now()
  for i = 1, #keys do
    pause()
    local id = keys[i]
    if not wanted or wanted(id) then
      local h = st:Head(id)
      if h and h.c >= 3300 and h.d * 86400 / h.c >= minTurn * 0.9 and max(h.lm, h.lk) >= minPrice / 4 then
        out[id] = st:Stats(id, now)
        pause()
      end
    end
  end
  return out
end

-- The same as GetStats, but nil for items whose statistics aren't worked out yet (see ns.Warm).
local readyStats = setmetatable({}, { __index = function(_, key)
  local st, now = ns.Store(), Now()
  return st:HasStats(key, now) and st:Stats(key, now) or nil
end })
function ns.ReadyStats() return readyStats end

-- Are the statistics of these items ready? If not, work them out in the background ("warm" when done).
local cold = {}
function ns.Warm(ids)
  local st, now, more = ns.Store(), Now(), {}
  for _, id in ipairs(ids) do if not st:HasStats(id, now) then more[#more + 1] = id end end
  if #more <= 1 then return true end
  for _, id in ipairs(more) do cold[#cold + 1] = id end   -- added to a job that's already running, too
  if not ns.JobRunning("warm") then
    ns.Job("warm", function(pause)
      while cold[1] do
        local list = cold
        cold = {}
        for _, id in ipairs(list) do
          pause()
          if not ns.Store():HasStats(id, Now()) then ns.Store():Stats(id, Now()) end
        end
        ns.Changed("warm")   -- redrawing may ask for more
      end
    end, function() cold = {} end)
  end
  return false
end

-- The Crafting list. Prices change all the time while you browse, so for those alone it's rebuilt at most
-- every 20 seconds. It's also rebuilt when a listing it counted on turns an hour old, and a few times when the game
-- hadn't loaded some items yet.
local craftTimer, craftTries = false, 0
local function CraftAgain(seconds)   -- whoever shows the list asks for it again then
  if craftTimer then return end
  craftTimer = true
  C_Timer.After(seconds, function() craftTimer = false ns.Emit("changed", "craft") end)
end

function ns.CraftList()
  local V, now = ns.versions, Now()
  local key = table.concat({ V.scan or 0, V.settings or 0, V.house or 0, V.recipes or 0, floor(now / 3600), ns.CharKey() }, ":")
  local have = ns.craftList
  if have and have.key == key and now < have.expires then
    if have.prices == V.prices then return have, false end
    if now - have.at < 20 then CraftAgain(20 - (now - have.at)) return have, false end
  end
  if not ns.JobRunning("list craft") then
    local st, prices = ns.Store(), V.prices
    ns.Job("list craft", function(pause)
      local ctx = ns.CraftContext(pause)
      local list = ns.BuildCraft(ns.MyRecipes(), function(id) return st:Stats(id, now) end, ns.VendorPrice, ctx, pause)
      list.key, list.prices, list.at, list.expires = key, prices, now, ctx.oldest and ctx.oldest + 3601 or math.huge
      if not list.incomplete then craftTries = 0
      elseif craftTries < 3 then
        craftTries, list.expires = craftTries + 1, now + 5
        CraftAgain(6)
      end
      if st == store then ns.craftList = list end
      ns.Emit("changed", "craft")
    end)
  end
  return have and have.key == key and have or {}, true
end

-- Farming and Flip look at every item, so they are built in the background; the last result stays on
-- screen until then. They change when a full scan does, not with every search.
local BUILDERS = {
  farm = { field = "farmList", build = "BuildFarm", gather = true, turn = 0.5 },
  flip = { field = "flipList", build = "BuildFlip", turn = 1 },
}
function ns.BackgroundList(kind)
  local B = BUILDERS[kind]
  local V = ns.versions
  local key = table.concat({ V.scan or 0, V.settings or 0, V.house or 0, floor(Now() / 3600) }, ":")
  local have = ns[B.field]
  if have and have.key == key then return have, false end
  local job = "list " .. kind
  if ns.listKeys == nil then ns.listKeys = {} end
  if not (ns.JobRunning(job) and ns.listKeys[kind] == key) then
    ns.listKeys[kind] = key
    local st, ctx = ns.Store(), ns.Context()
    ns.Job(job, function(pause)
      local c = Candidates(st, max(B.turn, ctx.minTurn), ctx.minPrice, B.gather and ctx.isGatherable or nil, pause)
      local list = ns[B.build](c, ctx, pause)
      list.key = key
      if st == store then
        ns[B.field] = list
        ns.Emit("changed", kind)
      end
    end)
  end
  return have or {}, true
end

-------------------------------------------------------------------- listings seen this session
ns.live = {}     -- key -> {price = lowest, ts}
ns.ladder = {}   -- key -> { {unitPrice, qty}, ... } other players' listings (full scan or item search)
ns.ladderAt = {} -- key -> when that ladder was read
ns.mine = {}     -- your own active auctions: { {key=, unit=, qty=}, ... }
ns.deals = {}    -- key -> deal from scans/browsing

-- Other players' listings of an item, from a full scan or an item search, if under an hour old. Browsing
-- since then may have shown a higher lowest price: the listings under it are gone, so leave them out.
-- (ns.ladder itself stays as it was: the next scan compares against it.)
local trimmed = {}
function ns.LadderFor(key)
  local at = ns.ladderAt[key]
  if not at or Now() - at > 3600 then return nil end
  local list, live = ns.ladder[key], ns.live[key]
  if not (live and live.ts > at and list[1] and list[1][1] < live.price) then return list end
  local t = trimmed[key]
  if not (t and t.from == list and t.price == live.price) then
    t = { from = list, price = live.price, list = {} }
    for _, u in ipairs(list) do if u[1] >= live.price then t.list[#t.list + 1] = u end end
    trimmed[key] = t
  end
  return t.list
end
function ns.ForgetTrimmed() trimmed = {} end
local ladderProxy = setmetatable({}, { __index = function(_, k) return ns.LadderFor(k) end })

-- Drop listing data that's too old to use, except the last full scan's: the next scan compares against it.
function ns.CleanLadders()
  local now, st = Now(), ns.Store()
  local lastScan = st.house.fullScans[#st.house.fullScans]
  for k, at in pairs(ns.ladderAt) do
    if now - at > 3600 and (at ~= lastScan or now - at > ns.MAX_GAP) then ns.ladder[k], ns.ladderAt[k] = nil, nil end
  end
  ns.ForgetTrimmed()
  for k, l in pairs(ns.live) do if now - l.ts > 3600 then ns.live[k] = nil end end
end

-------------------------------------------------------------------- outside prices (Auctionator)
-- If Auctionator is installed, its saved prices stand in for items ForeverHours hasn't seen enough
-- yet. Auctionator keeps the latest lowest price per item from its scans, and the day it last saw it.
-- On Forever it keeps one price list per ruleset and faction, like ForeverHours, but no separate one
-- for the neutral Blackwater AH. So: plain items only (random-suffix gear is keyed differently), not
-- at Blackwater, and only prices seen in the last few days (ns.EXT_MAX_AGE).
-- Caveat: prices from an Auctionator scan done AT Blackwater are filed under your faction.
local extCache, extCacheAt, extHooked = {}, 0, false

-- Forget cached outside prices (Auctionator's prices changed, setting toggled, or you changed AH).
function ns.ClearExternal() extCache, extCacheAt = {}, 0 end

function ns.ExternalPrice(key)
  if not ns.Setting("auctionator") or ns.neutral or type(key) ~= "number" then return nil end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not api then return nil end
  -- Auctionator tells us when its prices change (after its scans); the timer is only a backstop
  if not extHooked then
    extHooked = true
    ns.Ask(api.RegisterForDBUpdate, "ForeverHours", function() ns.ClearExternal() ns.Changed("prices") end)
  end
  local now = Now()
  if now - extCacheAt > 900 then extCache, extCacheAt = {}, now end
  local c = extCache[key]
  if c == nil then
    c = ns.ReadExternal(api, key, "Auctionator") or false
    extCache[key] = c
  end
  return c or nil
end

-------------------------------------------------------------------- everything the price maths needs to know
-- The smallest price step: some auction houses take whole silver only.
function ns.PriceStep()
  return C_AuctionHouse and ns.Ask(C_AuctionHouse.SupportsCopperValues) == false and 100 or 1
end

function ns.UndercutRule()
  local mode = ns.Setting("undercutMode")
  if mode == "percent" then return { mode = mode, value = ns.Setting("undercutPct") }
  elseif mode == "fixed" then return { mode = mode, value = ns.Setting("undercutFixed") } end
  return { mode = mode }
end

function ns.Context(sum)
  local st = ns.Store()
  sum = sum or st:Summary(Now())
  local scans = st.house.fullScans
  return {
    now = Now(), lookahead = ns.Setting("lookahead"), buyPct = ns.Setting("buyPct"),
    dealPct = ns.Setting("dealPct"), flipPct = ns.Setting("flipPct"), cutPct = ns.CutPct(),
    minPrice = ns.Setting("minPrice"), minTurn = ns.Setting("minTurn"), live = ns.live,
    hasTurnover = sum.turnReady, deposit = ns.Deposit, ladder = ladderProxy, isGatherable = ns.IsGatherable,
    undercut = ns.UndercutRule(),
    external = ns.ExternalPrice, step = ns.PriceStep(), ladderAt = ns.ladderAt, scannedAt = scans[#scans],
  }
end

function ns.ToggleWatch(id)
  ForeverHoursDB.watch[id] = not ForeverHoursDB.watch[id] or nil
  ns.CancelJob("sniper")   -- a list being worked out right now would miss it
  ns.sniper.queue, ns.sniper.ready = {}, false
  ns.Changed("watch")
  return ForeverHoursDB.watch[id]
end

-------------------------------------------------------------------- saved data
ns.DB_VERSION = 6

-- Upgrade saved data from any earlier version, one step at a time.
function ns.OpenDB(db)
  db = db or {}
  for _, k in ipairs({ "houses", "settings", "watch", "alts", "rulesOverride", "suffixes", "depositRate",
    "lists", "columns", "hidden", "recipes", "vendorBuy" }) do db[k] = db[k] or {} end
  local v = db.version or 2
  if v < 3 then v = 3 end   -- 1.2.2: records gain a 9th field (read either way)
  if v < 4 then
    -- 1.3.0: until now a full scan lumped every suffix of an item ("of the Eagle", "of the Monkey") into
    -- one record under the plain item, while browsing filed them separately. An item that has suffix
    -- records only ever exists with a suffix, so its plain record is such a mix: keep it, but don't use it.
    for _, house in pairs(db.houses) do
      local mixed
      for key in pairs(house.items or {}) do
        local id = type(key) == "string" and tonumber(key:match("^(%d+):"))
        if id and house.items[id] then mixed = mixed or {} mixed[id] = true end
      end
      house.mixed = mixed
      -- a star on such an item becomes a star on each of its known suffixes
      for id in pairs(mixed or {}) do
        if db.watch[id] then
          db.watch[id] = nil
          for key in pairs(house.items) do
            if type(key) == "string" and tonumber(key:match("^(%d+):")) == id then db.watch[key] = true end
          end
        end
      end
    end
    v = 4
  end
  if v < 5 then v = 5 end   -- 2.0.0: lists, columns, hidden items (all start empty)
  if v < 6 then db.settings.openWithAH = nil v = 6 end   -- 2.0.0: our window no longer opens by itself, unless asked to from now on
  -- the first list is the starred items; its exact items are db.watch
  if not db.lists[1] then db.lists[1] = { name = "Starred items", items = {} } end
  for _, list in ipairs(db.lists) do list.items = list.items or {} end
  db.version = max(v, db.version or 0)
  return db
end
