-- Shopping lists, filters, warnings and advice (pure Lua). Loaded by run.lua.
return function(T)
  local test, eq, ns = T.test, T.eq, T.pure
  local NOW = 1797940800
  local function money(c) return c .. "c" end
  local function S(t)
    local s = { base = 10000, low = 10000, usual = 10000, turn = 10, qty = 20, nobs = 30, days = 10, conf = 1, hours = {}, noise = 0 }
    for k, v in pairs(t or {}) do s[k] = v end
    return s
  end
  local ctx = { now = NOW, cutPct = 5, buyPct = 10, dealPct = 10, minPrice = 1, minTurn = 0.5 }

  test("lists survive a trip through text", function()
    local list = { name = "Ore; and | bars", items = { { k = 2770 }, { k = "300:14303" }, { t = "Linen Cloth", exact = true },
      { t = "sword", qmin = 2, qmax = 4, lmin = 10, pmax = 50000, class = 2, sub = 7 }, { t = "", class = 7 } } }
    local back, bad = ns.ReadLists(ns.ListText(list, function(k) return "Name " .. tostring(k) end))
    eq(bad, 0) eq(#back, 1) eq(back[1].name, "Ore and bars") eq(#back[1].items, 5)
    for i, e in ipairs(list.items) do for k, v in pairs(e) do eq(back[1].items[i][k], v, i .. "." .. k) end end
    for i, e in ipairs(back[1].items) do for k, v in pairs(e) do eq(list.items[i][k], v, i .. "." .. k) end end
  end)
  test("import: plain names, other addons' lines, rubbish and duplicates", function()
    local lists, bad = ns.ReadLists("Copper Ore\r\n\"Tin Ore\"\nCopper Ore\nitem=abc\n;;\n# Second\n  Silk Cloth  \nHerbs^Peacebloom^\"Silverleaf\"^Briar;1;2;3", "Mine")
    eq(#lists, 3) eq(lists[1].name, "Mine") eq(#lists[1].items, 2) eq(lists[1].items[2].exact, true) eq(lists[1].items[2].t, "Tin Ore")
    eq(lists[2].items[1].t, "Silk Cloth") eq(lists[3].name, "Herbs") eq(lists[3].items[3].t, "Briar") eq(bad, 2)
    eq(#ns.ReadLists(nil), 0)
  end)
  test("lists: unique names, no doubles, moving", function()
    local lists = { { name = "Ore", items = {} } }
    eq(ns.UniqueName(lists, "Ore"), "Ore 2") eq(ns.UniqueName(lists, " \n "), "List")
    eq(ns.AddEntry(lists[1], { k = 5 }), true) eq(ns.AddEntry(lists[1], { k = 5 }), false)
    local t = { "a", "b", "c" }
    ns.MoveItem(t, 3, 1) eq(table.concat(t), "cab") eq(ns.MoveItem(t, 1, 4), false)
  end)
  test("CSV quotes commas and defuses formulas", function()
    eq(ns.CSV({ { 'Bag, "big"', -5 }, { "=1+1" } }, { { "Name", function(r) return r[1] end }, { "N", function(r) return r[2] end } }),
      'Name,N\n"Bag, ""big""",-5\n\'=1+1,')
  end)
  test("filters: each one, and unknown facts don't hide a result", function()
    local info = { name = "Iron Sword", quality = 2, level = 30, ilvl = 35, price = 5000, class = 2, sub = 7 }
    eq(ns.Matches({ t = "iron sword", exact = true }, info), true) eq(ns.Matches({ t = "iron", exact = true }, info), false)
    eq(ns.Matches({ t = "iron" }, info), true)
    for _, f in ipairs({ { qmin = 3 }, { lmax = 29 }, { imin = 36 }, { pmax = 4999 }, { class = 4 }, { class = 2, sub = 1 } }) do f.t = "" eq(ns.Matches(f, info), false) end
    local ok, unknown = ns.Matches({ t = "", lmin = 10 }, { name = "x" })
    eq(ok, true) eq(unknown, true)
  end)

  test("posting warnings: vendor, far below normal, missing and extra digit", function()
    local function kinds(price, vendor, s) local k = {} for _, w in ipairs(ns.PostWarnings(price, s or S(), vendor, ctx, money)) do k[#k + 1] = w[1] end return table.concat(k, " ") end
    eq(kinds(9999, 100), "") eq(kinds(4900, 100), "low") eq(kinds(1000, 100), "digit") eq(kinds(100000, 100), "digit")
    eq(kinds(9000, 8600), "vendor") eq(kinds(1000, 5000), "digit vendor")
    eq(kinds(1000, 5000, S({ nobs = 2 })), "vendor", "no opinion on normal without enough data")
  end)
  test("buying warnings", function()
    eq(#ns.BuyWarnings(14000, S(), ctx, money), 0) eq(ns.BuyWarnings(16000, S(), ctx, money)[1][1], "high")
    eq(ns.BuyWarnings(100000, S(), ctx, money)[1][1], "digit") eq(#ns.BuyWarnings(100000, nil, ctx, money), 0)
  end)
  test("is now a good time to buy", function()
    local hours = {} for h = 0, 23 do hours[h] = 100 end
    local cur = ns.CurrentUTCHour(NOW)
    eq(ns.BuyVerdict(S({ hours = hours }), 8500, ctx).verdict, "now") eq(ns.BuyVerdict(S({ hours = hours }), 10100, ctx).verdict, "fair")
    eq(ns.BuyVerdict(S({ hours = hours }), 14000, ctx).verdict, "high") eq(ns.BuyVerdict(S({ nobs = 1 }), 10, ctx).verdict, "unknown")
    hours[(cur + 5) % 24] = 80
    local v = ns.BuyVerdict(S({ hours = hours }), 10100, ctx)
    eq(v.verdict, "wait") eq(v.hour, (cur + 5) % 24) eq(v.wait, 5) eq(v.hourPct, 80)
    eq(ns.BuyVerdict(S({ hours = hours, noise = 30 }), 10100, ctx).verdict, "fair", "a swing inside the noise isn't worth waiting for")
  end)
  test("cancel or leave an undercut auction", function()
    local mine = { unit = 10000, qty = 1, left = 86400, key = 1 }
    eq(ns.CancelAdvice(mine, nil, S(), ctx).state, "unknown") eq(ns.CancelAdvice(mine, {}, S(), ctx).state, "ok")
    eq(ns.CancelAdvice(mine, { { 10000, 5 } }, S(), ctx).state, "ok", "same price isn't an undercut")
    local r = ns.CancelAdvice(mine, { { 9500, 2 }, { 9900, 40 } }, S(), ctx)
    eq(r.state, "cancel") eq(r.by, 500) eq(r.ahead, 42) eq(r.repost, 9499)
    eq(ns.CancelAdvice(mine, { { 9500, 2 } }, S(), ctx).state, "leave", "2 cheaper, 10 sell a day")
    eq(ns.CancelAdvice(mine, { { 3000, 30 }, { 12000, 2 } }, S(), ctx).state, "leave", "a lone very cheap one")
    eq(ns.CancelAdvice(mine, { { 9500, 9 } }, S({ turn = 0 }), ctx).state, "leave", "hardly sells")
    eq(ns.CancelAdvice(mine, { { 9500, 9 } }, S(), ctx, 9400).state, "leave", "vendor pays more")
    eq(ns.CancelAdvice(mine, { { 9500, 9 } }, nil, ctx).state, "cancel", "nothing known: undercut is undercut")
  end)

  test("names in other alphabets: upper and lower case, and cut between letters", function()
    eq(ns.Lower("Медная РУДА Ёж"), "медная руда ёж") eq(ns.Lower("ÉPÉE Über ŒUF"), "épée über œuf") eq(ns.Lower("铜矿石"), "铜矿石")
    eq((ns.Matches({ t = "медная руда", exact = true }, { name = "Медная руда" })), true)
    local long = ("Ж"):rep(100)
    local name = ns.UniqueName({}, long)
    eq(#name % 2, 0) assert(#name >= 58 and #name <= 60)
    eq(ns.CutText("abc", 2), "ab") eq(ns.CutText("矿矿", 4), "矿")
  end)

  test("importing the biggest text allowed is quick", function()
    local out = {}
    for l = 1, 80 do out[#out + 1] = "# L" .. l for i = 1, 500 do out[#out + 1] = "a" .. i end out[#out + 1] = "a7" end
    local t = os.clock()
    local lists = ns.ReadLists(table.concat(out, "\n"))
    eq(#lists, 80) eq(#lists[1].items, 500, "no doubles")
    assert(os.clock() - t < 3, "took " .. (os.clock() - t) .. " s")
  end)
end
