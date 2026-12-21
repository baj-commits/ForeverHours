-- ForeverHours: the Cancelling tab on the auction house. Created by Baj.
local _, ns = ...

local K, T = ns.UI, ns.Theme
local Money = ns.Coins

local page = { depends = { mine = true, prices = true, settings = true, house = true } }
local f, rows, chosen = {}, {}, nil
local guard = K.Guard()

local RANK = { cancel = 1, leave = 2, unknown = 3, ok = 4 }
local function State(r)
  if r.going then return T.Color("muted", "cancelling...") end
  if r.state == "cancel" then return T.Color("bad", "Undercut") .. T.Color("muted", r.repost and " - cancel, post at " or " - cancel it") .. (r.repost
    and Money(r.repost) or "")
  elseif r.state == "leave" then return T.Color("warn", "Leave it up") .. T.Color("muted", ": " .. r.why)
  elseif r.state == "ok" then return T.Color("good", "Cheapest") end
  return T.Color("muted", "not checked yet")
end

local function TimeLeft(sec)
  if not sec then return "" end
  if sec < 3600 then return math.max(1, math.floor(sec / 60)) .. " min" end
  return math.floor(sec / 3600 + 0.5) .. " h"
end

-- Cancelling something that has a bid costs money: that needs a second click.
local function Cancel(r)
  if not r then return end
  -- what it costs at this moment: a bid may have come in since the list was made
  local cost = ns.Ask(C_AuctionHouse.GetCancelCost, r.id) or r.cost
  if guard:Go(r.id .. "|" .. cost, cost > 0) then
    if ns.CancelOne(r.id) then chosen = nil end
  else page:refresh({}) end
end

function page:build(parent, strip)
  f.table = K.Table(parent, {
    id = "auctions",
    columns = {
      { key = "name", title = "Item", flex = true, width = 150, fixed = true, text = function(r) return r.name or "..." end,
        sort = function(r) return r.name end,
        item = function(r) return ns.ItemLook(r.icon, r.quality) end },
      { key = "qty", title = "Quantity", width = 54, justify = "RIGHT", text = function(r) return r.qty end, sort = function(r) return r.qty end,
        descFirst = true },
      { key = "unit", title = "Your price", width = 84, justify = "RIGHT", text = function(r) return Money(r.unit) end,
        sort = function(r) return r.unit end, descFirst = true },
      { key = "cheapest", title = "Cheapest", width = 84, justify = "RIGHT", text = function(r) return r.cheapest and Money(r.cheapest) or "" end,
        sort = function(r) return r.cheapest end },
      { key = "by", title = "Undercut by", width = 84, justify = "RIGHT", text = function(r) return (r.by or 0) > 0 and Money(r.by) or "" end,
        sort = function(r) return r.by end, descFirst = true },
      { key = "state", title = "What to do", width = 290, tip = "Weighs the price cut and a new deposit against how fast the cheaper ones should sell.",
        text = State, sort = function(r) return RANK[r.state] end },
      { key = "ahead", title = "Cheaper ones", width = 78, justify = "RIGHT", off = true, text = function(r) return (r.ahead or 0) > 0 and r.ahead or "" end,
        sort = function(r) return r.ahead end, descFirst = true },
      { key = "left", title = "Time left", width = 58, justify = "RIGHT", off = true, text = function(r) return TimeLeft(r.left) end,
        sort = function(r) return r.left end },
      { key = "cost", title = "Cancel cost", width = 72, justify = "RIGHT", off = true, text = function(r) return r.cost > 0 and Money(r.cost) or "free" end,
        sort = function(r) return r.cost end },
    },
    empty = "You have no auctions up here.",
    selected = function(r) return r.id == chosen end,
    click = function(r) chosen = chosen ~= r.id and r.id or nil guard:Reset() page:refresh({}) end,
    enter = function(r, line) ns.ItemTip(line, r.key, r.a.link) end,
  })
  f.table:SetPoint("TOPLEFT", 0, -32) f.table:SetPoint("BOTTOMRIGHT", 0, 154)
  f.info = K.Line(parent, "small", "text")
  f.info:SetPoint("TOPLEFT", 62, -7) f.info:SetPoint("TOPRIGHT", -4, -7)
  -- the chosen auction, or the first one, and its market
  local d = K.Box(parent, "panel")
  d:SetPoint("BOTTOMLEFT") d:SetPoint("BOTTOMRIGHT") d:SetHeight(150)
  f.detail = d
  f.chart = ns.ItemChart(d, 336)
  f.chart:SetPoint("TOPLEFT", 10, -24)
  local a = K.Font(d, "small", "label")
  a:SetPoint("TOPLEFT", 10, -8) a:SetText("Lowest price, last 14 days")
  f.name = K.Line(d, "title")
  f.name:SetPoint("TOPLEFT", 362, -8) f.name:SetPoint("TOPRIGHT", -12, -8)
  f.lines = {}
  for i, text in ipairs({ "Market", "Yours", "Cheapest now", "Cheaper ones", "Time left", "What to do" }) do
    local l = K.Font(d, "small", "label")
    l:SetPoint("TOPLEFT", 362, -11 - i * 19) l:SetText(text)
    local v = K.Line(d, "small", "text")
    v:SetPoint("TOPLEFT", 456, -11 - i * 19) v:SetPoint("TOPRIGHT", -12, -11 - i * 19)
    f.lines[i] = v
  end
  f.check = K.Button(strip, 170, "Check for undercuts")
  f.check:SetPoint("LEFT")
  f.check:SetScript("OnClick", ns.CheckUndercuts)
  K.Tip(f.check, "Check for undercuts", "Looks up the listings of each item you're selling, one after another.")
  f.next = K.Button(strip, 210, "Cancel next", "main")
  f.next:SetPoint("LEFT", f.check, "RIGHT", 8, 0)
  f.next:SetScript("OnClick", function() Cancel(ns.NextToCancel(rows)) end)
  K.Tip(f.next, "Cancel next", "Each click cancels one undercut auction. It comes back by mail and you lose its deposit.")
  f.this = K.Button(strip, 170, "Cancel the selected one")
  f.this:SetPoint("LEFT", f.next, "RIGHT", 8, 0)
  f.this:SetScript("OnClick", function()
    for _, r in ipairs(rows) do if r.id == chosen then Cancel(r) return end end
  end)
end

local function Detail(r)
  f.detail:SetShown(r ~= nil)
  if not r then return end
  local s = ns.StatsOr(ns.Store():Stats(r.key, ns.Now()), ns.Context(), r.key)
  local _, red, green, blue = ns.ItemLook(nil, r.quality)
  f.name:SetText(r.name or "...")
  if red then f.name:SetTextColor(red, green, blue) else K.TextColor(f.name, "text") end
  f.chart:Set(r.key, s)
  local each = r.qty > 1 and " each" or ""
  f.lines[1]:SetText(ns.NormalText(s))
  f.lines[2]:SetText(("%d at %s%s"):format(r.qty, Money(r.unit), each))
  f.lines[3]:SetText(r.cheapest and Money(r.cheapest) .. each or r.state == "ok" and "yours" or "not checked yet")
  f.lines[4]:SetText((r.ahead or 0) > 0 and ("%d listed before yours"):format(r.ahead) or r.state == "unknown" and "not checked yet" or "none")
  f.lines[5]:SetText((r.left and TimeLeft(r.left) or "not known") .. ("  ·  cancelling costs %s"):format(r.cost > 0 and Money(r.cost) or "only the deposit"))
  f.lines[6]:SetText(State(r))
end

function page:refresh()
  rows = ns.CancelRows(ns.Context())
  local undercut, leave, unknown, picked, oldest = 0, 0, 0, nil, nil
  for _, r in ipairs(rows) do
    local id = ns.ItemIDOf(r.key)
    r.name, r.icon, r.quality = ns.ItemName(r.key), C_Item.GetItemIconByID(id), C_Item.GetItemQualityByID(id)
    if r.state == "cancel" then undercut = undercut + 1
    elseif r.state == "leave" then leave = leave + 1 elseif r.state == "unknown" then unknown = unknown + 1 end
    if r.id == chosen then picked = r end
    if r.checkedAt and (not oldest or r.checkedAt < oldest) then oldest = r.checkedAt end
  end
  if not picked then chosen = nil end
  -- the ones to act on first, until the player sorts the list
  local order = {}
  for i, r in ipairs(rows) do order[r] = i end
  table.sort(rows, function(a, b) if RANK[a.state] ~= RANK[b.state] then return RANK[a.state] < RANK[b.state] end return order[a] < order[b] end)
  f.table:SetRows(rows, true)
  Detail(picked or rows[1])

  local C = ns.check
  f.check:SetText(C.running and "Stop checking" or "Check for undercuts")
  if (#rows > 0) ~= f.check:IsEnabled() then f.check:SetEnabled(#rows > 0) end
  local nextOne = ns.NextToCancel(rows)
  local function Label(b, r, text, again)
    local armed = r and guard:IsArmed(r.id .. "|" .. r.cost)
    b:SetText(armed and ("%s (costs %s)"):format(again, Money(r.cost)) or text)
    b:SetKind(armed and "danger" or b == f.next and "main" or nil)
    local on = r ~= nil and not r.going
    if on ~= b:IsEnabled() then b:SetEnabled(on) end
  end
  Label(f.next, nextOne, nextOne and ("Cancel next (%d left)"):format(undercut) or "Nothing to cancel", "Cancel it")
  Label(f.this, picked, "Cancel the selected one", "Cancel it")
  local text
  if picked and not C.running and picked.state ~= "ok" then text = (picked.name or "") .. "  ·  " .. State(picked)
  elseif C.running then text = ("Checking your auctions: %d of %d"):format(C.done, C.total)
  elseif C.note then text = T.Color("warn", C.note)
  elseif #rows == 0 then text = ""
  elseif unknown == #rows then text = "Press Check for undercuts to compare your auctions with everybody else's."
  else
    text = ("%d undercut, %d better left up, %d not checked."):format(undercut, leave, unknown)
      .. (oldest and "  Oldest check: " .. ns.Ago(oldest, ns.Now()) .. "." or "")
  end
  f.info:SetText(text)
end

-- A cancel that got no answer: offer it again once its time is up.
function page:tick()
  local waiting = false
  for _, r in ipairs(rows) do if r.going then waiting = true end end
  if waiting then self:refresh() end
end

function page:open() ns.RequestOwned() end
function page:close() guard:Reset() ns.StopCheck() end
ns.AddPage("cancel", page)
