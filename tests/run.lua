-- ForeverHours offline tests (no WoW needed).
-- Run from the repository root:   lua5.1 tests/run.lua ForeverHours/
-- To split the work over several windows, add a part: "1/4" runs the first of four parts, and so on.
-- (Not listed in the .toc; the game never loads this file.)
local dir = arg[1] or "ForeverHours/"
local ns = {}
for _, f in ipairs({ "Theme.lua", "Jobs.lua", "Price.lua", "History.lua", "Advice.lua", "Lists.lua", "Checks.lua", "Craft.lua" }) do assert(loadfile(dir .. f))("ForeverHours", ns) end

local passed, failed, count = 0, 0, 0
local part, parts = (arg[2] or "1/1"):match("^(%d+)/(%d+)$")
local function test(name, fn)
  count = count + 1
  if count % tonumber(parts) ~= tonumber(part) % tonumber(parts) then return end
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, msg) if a ~= b then error((msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end

local DAY, HOUR = 86400, 3600
local T0 = 1797000000 - 1797000000 % DAY

test("encode/decode round trip (200 random records)", function()
  math.randomseed(7)
  for _ = 1, 200 do
    local r = { lt = T0 + math.random(0, 1e5), lq = math.random(0, 500), lm = 5, lk = 7, d = 12.5, c = 3600.7,
                lf = T0, fq = 3, ta = T0 + 5, b = {}, m = {} }
    for _ = 1, math.random(0, 40) do r.b[499000 + math.random(0, 400)] = math.random(1, 1e7) end
    local ts = T0
    for _ = 1, math.random(0, 20) do ts = ts + math.random(1, 9000); r.m[#r.m + 1] = ts; r.m[#r.m + 1] = math.random(1, 1e6) end
    local d = ns.Decode(ns.Encode(r))
    for k, v in pairs(r.b) do eq(d.b[k], v, "b") end
    eq(#d.m, #r.m, "m length")
    for i = 1, #r.m do eq(d.m[i], r.m[i], "m") end
    eq(d.c, 3600, "c is floored")
    eq(d.ta, r.ta, "ta")
  end
end)

test("old 8-field records still load", function()
  local r = ns.Decode("100,5,30,40,1.5,3600,90,5|499155=8000,+7=10000|1797000000=9000")
  assert(r, "decoded")
  eq(r.ta, 0, "ta defaults to 0"); eq(r.b[499162], 10000, "delta hour")
end)

test("market = cheapest 25% average", function()
  local mn, mkt, q = ns.Market({ { 100, 4 }, { 110, 4 }, { 1000, 2 }, { 105, 10 } })
  eq(mn, 100); eq(q, 20); eq(mkt, 101)
end)

test("hour rule: scan wins, browse only fills empty hours, no min-of-many", function()
  local st = ns.OpenStore({})
  local t = T0 + 5 * HOUR
  st:Observe(1, t, 900)                 -- browse first
  st:Observe(1, t + 60, 500)            -- cheaper browse sample later in the same hour: ignored
  eq(st:Get(1).b[math.floor(t / HOUR)], 900, "first browse value kept")
  st:Observe(1, t + 120, 1000, 1050, 5) -- full scan overrides
  eq(st:Get(1).b[math.floor(t / HOUR)], 1000, "scan value wins")
  st:Observe(1, t + 900, 400, 450, 5)   -- second scan in the same hour: first scan kept
  eq(st:Get(1).b[math.floor(t / HOUR)], 1000, "first scan of the hour kept")
end)

local function scans(st, id, qtys, gap, start)
  local t = start or T0
  for _, q in ipairs(qtys) do
    st:Observe(id, t, 1000, 1000, q)
    st:FullScanDone(t, { [id] = q })
    t = t + gap
  end
  return t - gap
end

test("sales speed: nil until measured, 0 when watched 3h+ and nothing sold", function()
  local st = ns.OpenStore({})
  local last = scans(st, 1, { 10, 10 }, 1800)
  eq(st:Stats(1, last).turn, nil, "30 min watched: unknown")
  last = scans(st, 2, { 10, 10, 10, 10, 10, 10, 10, 10 }, 1800)
  eq(st:Stats(2, last).turn, 0, "3.5 h watched, nothing sold: doesn't sell")
  last = scans(st, 3, { 20, 15, 10 }, 1800)
  eq(st:Stats(3, last).turn, 240, "10 units in 1 h = 240/day")
end)

test("vanished-listing diff beats net change", function()
  local st = ns.OpenStore({})
  st:Observe(1, T0, 1000, 1000, 10); st:FullScanDone(T0, { [1] = 10 })
  -- net quantity unchanged (10 -> 10) but 6 units sold and 6 new were posted at another price
  st:Observe(1, T0 + 3600, 1000, 1000, 10); st:FullScanDone(T0 + 3600, { [1] = 10 }, { [1] = 6 })
  eq(st:Stats(1, T0 + 3600).turn, 144, "6 units in 1 h")
end)

test("incomplete rows are left out of the sales count", function()
  local st = ns.OpenStore({})
  st:Observe(5, T0, 1000, 1000, 10); st:FullScanDone(T0, { [5] = 10 })
  st:FullScanDone(T0 + 3600, {}, nil, { [5] = true })   -- item 5's rows weren't loaded
  eq(st:Get(5).d, 0, "not counted as sold")
end)

local function ctx(extra)
  local c = { now = T0 + 10 * DAY, lookahead = 3, buyPct = 10, dealPct = 10, flipPct = 15, cutPct = 5, minPrice = 100,
              minTurn = 0.5, live = {}, hasTurnover = true }
  for k, v in pairs(extra or {}) do c[k] = v end
  return c
end
local function S(extra)
  local s = { base = 10000, low = 10000, usual = 10000, turn = 10, qty = 20, nobs = 30, conf = 1, hours = {}, noise = 0 }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

test("deposit risk counts reposts, capped at 3", function()
  local c = ctx({ deposit = function() return 100 end })
  local slow = S({ turn = 1, qty = 40 })          -- p = 1/(1+10) -> clamped 0.2 -> 4 reposts, capped 3
  eq(ns.NetSale(1, slow, c, 10000), 9500 - 300)
  local fast = S({ turn = 100, qty = 4 })         -- p = 0.95 -> ~0.05 reposts
  eq(ns.NetSale(1, fast, c, 10000), 9500 - 6)
end)

test("deal resale uses units left at the price you stopped at", function()
  local s = S({ turn = 2.5 })                     -- the market absorbs ~5 units
  -- 3 cheap units, then normal listings: buy all 3, resell just under the next listing
  local ladder = { { 5000, 3 }, { 9800, 5 } }
  local d = ns.DealFor(1, { { 5000, 3 }, { 9800, 5 } }, s, ctx(), 0, "test", T0, ladder)
  assert(d, "deal found"); eq(d.qty, 3); eq(d.post, 9799, "one copper under, as My Bags suggests")
  -- 8 cheap units but you can only sell 5: the 3 you leave at 50s set the resale price -> no deal
  local ladder2 = { { 5000, 8 }, { 9800, 5 } }
  eq(ns.DealFor(1, { { 5000, 8 }, { 9800, 5 } }, s, ctx(), 0, "test", T0, ladder2), nil, "leftover units kill the deal")
end)

test("items that don't sell are never deals", function()
  local d = ns.DealFor(1, { { 5000, 3 } }, S({ turn = 0 }), ctx(), 0, "test", T0, { { 5000, 3 } })
  eq(d, nil)
end)

test("deals need medium confidence", function()
  eq(ns.DealFor(1, { { 5000, 1 } }, S({ conf = 0.3 }), ctx(), 0, "test", T0), nil)
end)

test("post price is capped near normal", function()
  local p, why = ns.PostPrice(S(), { { 30000, 1 } })
  eq(p, 12000); eq(why, "capped near normal price")
  local p2, why2, _, stale = ns.PostPrice(S(), nil, nil)
  eq(stale, true, "no listings = stale")
end)

test("a hour gap inside the noise is not a pattern", function()
  local hours = { [1] = 97, [5] = 100, [9] = 103, [13] = 99 }
  local pat = ns.Pattern(S({ hours = hours, noise = 4 }))
  assert(pat and pat.flat, "flat")
  eq(pat.gapPct, 0)
  local pat2 = ns.Pattern(S({ hours = { [1] = 85, [5] = 100, [9] = 115, [13] = 99 }, noise = 4 }))
  assert(not pat2.flat and pat2.gapPct > 0, "real swing")
end)

test("farming filters to gatherables and counts a realistic share", function()
  local stats = { [1] = S({ turn = 40 }), [2] = S({ turn = 40 }) }
  local c = ctx({ isGatherable = function(id) return id == 1 end })
  local farm = ns.BuildFarm(stats, c)
  eq(#farm, 1); eq(farm[1].id, 1); eq(farm[1].share, 10, "a quarter of 40/day")
end)

test("bag items without history are listed, not hidden", function()
  local rows = ns.BuildSell({ { id = 9, count = 3, vendor = 50 } }, {}, ctx())
  eq(#rows, 1); eq(rows[1].nodata, true)
end)

local function OwnedApi(auctions)
  return { GetNumOwnedAuctions = function() return #auctions end,
           GetOwnedAuctionInfo = function(i) return auctions[i] end }
end
local function keyOf(a) return a.id end

test("own auctions: buyout is per unit for commodities and other items alike", function()
  local mine = ns.ReadOwnedAuctions(OwnedApi({
    { id = 1, status = 0, buyoutAmount = 500, quantity = 20 },   -- commodity stack
    { id = 2, status = 0, buyoutAmount = 70000, quantity = 5 },  -- stackable non-commodity
    { id = 3, status = 0, buyoutAmount = 90000, quantity = 1 },  -- gear
  }), keyOf, 0)
  eq(#mine, 3)
  eq(mine[1].unit, 500); eq(mine[1].qty, 20)
  eq(mine[2].unit, 70000, "not divided by quantity"); eq(mine[2].qty, 5)
  eq(mine[3].unit, 90000)
end)

test("own auctions: sold, bid-only, empty and unknown items are skipped", function()
  local mine = ns.ReadOwnedAuctions(OwnedApi({
    { id = 1, status = 1, buyoutAmount = 500, quantity = 1 },    -- sold
    { id = 2, status = 0, buyoutAmount = nil, quantity = 1 },    -- bid only
    { id = 3, status = 0, buyoutAmount = 500, quantity = 0 },
    { id = nil, status = 0, buyoutAmount = 500, quantity = 1 },  -- no key
    { id = 5, status = 7, buyoutAmount = 800, quantity = 2 },    -- active under a non-zero enum value
  }), keyOf, 7)
  eq(#mine, 1); eq(mine[1].key, 5); eq(mine[1].unit, 800)
  eq(#ns.ReadOwnedAuctions(nil, keyOf, 0), 0, "no API")
end)

test("a stack of 5 listed at 10g each is undercut by a 9g item search result", function()
  local mine = ns.ReadOwnedAuctions(OwnedApi({ { id = 2, status = 0, buyoutAmount = 100000, quantity = 5 } }), keyOf, 0)
  local rows = ns.BuildUndercut(mine, {}, ctx({ ladder = { [2] = { { 90000, 1 } } } }))
  eq(#rows, 1); eq(rows[1].mine, 100000); eq(rows[1].cheapest, 90000); eq(rows[1].count, 5)
  rows = ns.BuildUndercut(mine, {}, ctx({ ladder = { [2] = { { 110000, 1 } } } }))
  eq(#rows, 0, "a dearer listing is not an undercut")
end)

-------------------------------------------------------------------- outside prices (Auctionator)
test("outside price: used only when fresh and positive", function()
  assert(ns.ExternalStats(10000, 0, "X"), "seen today")
  assert(ns.ExternalStats(10000, ns.EXT_MAX_AGE, "X"), "at the age limit")
  eq(ns.ExternalStats(10000, ns.EXT_MAX_AGE + 1, "X"), nil, "too old")
  eq(ns.ExternalStats(10000, nil, "X"), nil, "age unknown (Auctionator: over 21 days)")
  eq(ns.ExternalStats(0, 0, "X"), nil, "no price")
  eq(ns.ExternalStats(nil, 0, "X"), nil, "no price")
  local s = ns.ExternalStats(10000, 1, "X")
  eq(s.turn, nil, "sales speed unknown"); eq(ns.Pattern(s), nil, "no hour pattern")
end)

test("own stats win; the outside price fills in only when they're thin", function()
  local ext = ns.ExternalStats(20000, 0, "X")
  local c = ctx({ external = function() return ext end })
  local own = S()
  eq(ns.StatsOr(own, c, 1), own, "enough history: own stats")
  eq(ns.StatsOr(S({ nobs = 2 }), c, 1), ext, "thin history: outside price")
  eq(ns.StatsOr(nil, c, 1), ext, "no history: outside price")
  eq(ns.StatsOr(nil, ctx(), 1), nil, "no outside source")
end)

test("deals off an outside price need the extra margin and say where the price came from", function()
  local ext = ns.ExternalStats(10000, 0, "Auctionator")
  -- resale ~9405 after the 5% cut: own stats allow buying up to ~85s, an outside price only ~75s
  assert(ns.DealFor(1, { { 8000, 1 } }, S(), ctx(), 0, "test", T0), "own history: deal at 80s")
  eq(ns.DealFor(1, { { 8000, 1 } }, ext, ctx(), 0, "test", T0), nil, "outside price: 80s isn't enough")
  local d = ns.DealFor(1, { { 7000, 1 } }, ext, ctx(), 0, "test", T0)
  assert(d, "outside price: deal at 70s"); eq(d.external, "Auctionator"); eq(d.extAge, 0)
end)

test("outside-price deals buy one unit at most", function()
  local ext = ns.ExternalStats(10000, 0, "Auctionator")
  local d = ns.DealFor(1, { { 6000, 5 } }, ext, ctx(), 0, "test", T0)
  assert(d, "deal"); eq(d.qty, 1, "sales speed unknown: one unit")
  local own = ns.DealFor(1, { { 6000, 5 } }, S(), ctx(), 0, "test", T0)
  eq(own.qty, 5, "own history with known speed: all five")
end)

test("Auctionator reader copes with missing, old, failing and empty APIs", function()
  local function api(price, age)
    return {
      GetAuctionPriceByItemID = function(caller, id) assert(caller == "ForeverHours"); return price end,
      GetAuctionAgeByItemID = function(caller, id) return age end,
    }
  end
  local s = ns.ReadExternal(api(12000, 1), 7)
  assert(s, "fresh price read"); eq(s.base, 12000); eq(s.external, "Auctionator"); eq(s.extAge, 1)
  eq(ns.ReadExternal(nil, 7), nil, "Auctionator not loaded")
  eq(ns.ReadExternal(api(12000, 1), "7:42"), nil, "suffix keys aren't looked up")
  eq(ns.ReadExternal({ GetAuctionPriceByItemID = function() return 12000 end }, 7), nil, "no age API (old Auctionator)")
  eq(ns.ReadExternal(api(nil, nil), 7), nil, "never seen")
  eq(ns.ReadExternal(api(12000, nil), 7), nil, "seen over 21 days ago")
  eq(ns.ReadExternal(api(12000, 9), 7), nil, "too old for us")
  local boom = { GetAuctionPriceByItemID = function() error("db not ready") end, GetAuctionAgeByItemID = function() return 0 end }
  eq(ns.ReadExternal(boom, 7), nil, "price call errors")
  local boom2 = { GetAuctionPriceByItemID = function() return 5 end, GetAuctionAgeByItemID = function() error("x") end }
  eq(ns.ReadExternal(boom2, 7), nil, "age call errors")
end)

test("outside-price labels: long and short forms", function()
  assert(ns.ExternalText("Auctionator", 0):find("price from Auctionator, seen today", 1, true))
  assert(ns.ExternalText("Auctionator", 1):find("seen yesterday", 1, true))
  assert(ns.ExternalText("Auctionator", 3):find("seen 3 days ago", 1, true))
  assert(ns.ExternalText("Auctionator", 2, true):find("Auctionator · 2d ago", 1, true))
  eq(ns.ExternalText(nil, 0), "", "own stats: no label")
end)

test("bag items without history get the outside price, labelled", function()
  local ext = ns.ExternalStats(10000, 2, "Auctionator")
  local c = ctx({ external = function(id) return id == 9 and ext or nil end })
  local rows = ns.BuildSell({ { id = 9, count = 3, vendor = 50 }, { id = 8, count = 1, vendor = 5 } }, {}, c)
  eq(#rows, 2)
  eq(rows[1].id, 9); eq(rows[1].external, "Auctionator"); assert(not rows[1].nodata, "priced")
  eq(rows[2].nodata, true, "no outside price either: still 'not enough data'")
end)

-------------------------------------------------------------------- the whole addon, in a mock client
local here = arg[0]:match("^(.*[/\\])") or ""
local T = { test = test, eq = eq, dir = dir, here = here, pure = ns }
for _, f in ipairs({ "test_lists.lua", "test_craft.lua", "test_theme.lua", "test_game.lua", "test_review.lua", "test_flow.lua",
  "test_tabs.lua", "test_crafting.lua", "test_review2.lua", "test_native.lua", "test_layout.lua" }) do
  dofile(here .. f)(T)
end

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
