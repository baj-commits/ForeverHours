-- ForeverHours offline tests for History.lua and Advice.lua (no WoW needed).
-- Run from the repository root:   lua5.1 tests/run.lua ForeverHours/
-- (Not listed in the .toc; the game never loads this file.)
local dir = arg[1] or "ForeverHours/"
local ns = {}
for _, f in ipairs({ "History.lua", "Advice.lua" }) do assert(loadfile(dir .. f))("ForeverHours", ns) end

local passed, failed = 0, 0
local function test(name, fn)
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
  assert(d, "deal found"); eq(d.qty, 3); eq(d.post, math.floor(9800 * 0.99))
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

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
