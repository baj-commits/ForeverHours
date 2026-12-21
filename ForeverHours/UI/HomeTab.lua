-- ForeverHours: the ForeverHours tab on the auction house: scanning, what has been learned, and every setting.
-- Created by Baj.
local _, ns = ...

local K, T = ns.UI, ns.Theme
local Money = ns.Money
local floor, max, min = math.floor, math.max, math.min

local page = { depends = { scan = true, prices = true, settings = true, house = true } }
local f, controls = {}, {}

local function Set(key, value)
  ForeverHoursDB.settings[key] = value
  ns.Changed("settings")
end

-------------------------------------------------------------------- the settings, in two columns
-- { "check", label, setting, tip } / { "number", label, setting, unit, lowest, highest, tip } / { "money", ... } / { "head", text } / { "custom", fn }
local LEFT = {
  { "head", "Tabs on the auction house" },
  { "check", "Shopping", "tabShop" }, { "check", "Selling", "tabSell" }, { "check", "Cancelling", "tabCancel" },
  { "check", "ForeverHours", "tabHome", "This tab. Type /fh tabs to get it back." },
  { "head", "Windows and sounds" },
  { "check", "Open our window automatically", "openWithAH",
    "Shows the separate ForeverHours window each time you open the auction house. Off by default." },
  { "check", "Dock it beside the auction house", "dock", "Where the separate window goes when you open it at the auction house." },
  { "check", "Prices in item tooltips", "tooltip" },
  { "check", "Sound for new sniper deals", "sound" },
  { "minimap" },
  { "check", "Show the Flip tab in our window", "advanced" },
  { "check", "Use Auctionator's prices as a fallback", "auctionator", "Only for items ForeverHours hasn't seen enough of yet." },
}
local RIGHT = {
  { "head", "Selling" },
  { "undercut" },
  { "number", "Undercut percentage", "undercutPct", "%", 1, 50 },
  { "money", "Undercut amount", "undercutFixed" },
  { "check", "After posting, pick the next item", "sellNext" },
  { "head", "What counts as a good price" },
  { "number", "Cheap: under normal by", "buyPct", "%", 1, 60 },
  { "number", "Deals: profit at least", "dealPct", "%", 0, 200 },
  { "number", "Flips: daily swing from", "flipPct", "%", 1, 300 },
  { "number", "Shopping list looks", "lookahead", "h", 0, 12 },
  { "money", "Skip items worth under", "minPrice" },
  { "head", "Your auction house" },
  { "rules" }, { "fee" },
}

function ns.SetMinimapShown(on)
  ForeverHoursDB.minimap = ForeverHoursDB.minimap or { angle = 200 }
  ForeverHoursDB.minimap.hide = not on or nil
  ns.UpdateMinimapButton()
end

function ns.SetRules(rules)   -- nil = as the game reports it
  ForeverHoursDB.rulesOverride[ns.CharKey()] = rules
  ns.Detect()
  ns.Store()
  ns.Changed("settings")
end

local function AddControl(parent, d, x, y, width)
  local kind = d[1]
  local function Label(text)
    local l = K.Line(parent, "normal")
    l:SetPoint("TOPLEFT", x, y - 4)
    l:SetWidth(width - 88)
    l:SetText(text)
  end
  if kind == "head" then
    local h = K.Font(parent, "normal", "accent")
    h:SetPoint("TOPLEFT", x, y - 6)
    h:SetText(d[2])
    return 24
  elseif kind == "check" then
    local c = K.Check(parent, d[2], function() return ns.Setting(d[3]) end, function(v)
      if d[3] == "auctionator" then ns.ClearExternal() end
      Set(d[3], v)
    end)
    c:SetPoint("TOPLEFT", x, y)
    if d[4] then K.Tip(c, d[2], d[4]) end
    controls[#controls + 1] = c
    return 22
  elseif kind == "minimap" then
    local c = K.Check(parent, "Minimap button", function() return not (ForeverHoursDB.minimap and ForeverHoursDB.minimap.hide) end, ns.SetMinimapShown)
    c:SetPoint("TOPLEFT", x, y)
    controls[#controls + 1] = c
    return 22
  elseif kind == "number" then
    Label(d[2])
    local e = K.Number(parent, 50)
    e:SetPoint("TOPRIGHT", parent, "TOPLEFT", x + width - 22, y)
    local u = K.Font(parent, "normal", "muted")
    u:SetPoint("LEFT", e, "RIGHT", 5, 0)
    u:SetText(d[4])
    function e:OnDone()
      local n = self:Get()
      if n then Set(d[3], max(d[5], min(d[6], n))) end
      self:Update()
    end
    function e:Update() if not self:HasFocus() then self:Set(tostring(ns.Setting(d[3]))) end end
    controls[#controls + 1] = e
    return 28
  elseif kind == "money" then
    Label(d[2])
    local e = K.Input(parent, 72)
    e:SetPoint("TOPRIGHT", parent, "TOPLEFT", x + width, y)
    function e:OnDone()
      local c = self:GetText() ~= self.shown and ns.ParseMoney(self:GetText())   -- untouched: keep it to the copper
      if c and c > 0 then Set(d[3], c) end
      self:Update()
    end
    function e:Update()
      if self:HasFocus() then return end
      self.shown = T.Plain(Money(ns.Setting(d[3])))
      self:Set(self.shown)
    end
    K.Tip(e, d[2], "For example: 1g 50s")
    controls[#controls + 1] = e
    return 28
  end
  local label, choices, get, set
  if kind == "undercut" then
    label = "Usual price"
    choices = function() return { { "step", "1c under the lowest" }, { "percent", "a percentage under" }, { "fixed", "an amount under" },
      { "match", "same as the lowest" } } end
    get, set = function() return ns.Setting("undercutMode") end, function(v) Set("undercutMode", v) end
  elseif kind == "rules" then
    label = "Realm rules"
    choices = function()
      return { { false, "Automatic" }, { "Normal", "Normal" }, { "PvP", "PvP" }, { "RP", "RP" }, { "RP-PvP", "RP-PvP" }, { "Hardcore", "Hardcore" } }
    end
    get, set = function() return ForeverHoursDB.rulesOverride[ns.CharKey()] or false end, function(v) ns.SetRules(v or nil) end
  elseif kind == "fee" then
    label = "Auction fee"
    choices = function() return { { false, "Automatic" }, { 5, "5%" }, { 15, "15%" } } end
    get, set = function() return ns.Setting("cutPct") end, function(v) Set("cutPct", v) end
  end
  Label(label)
  local dd = K.Dropdown(parent, 150, choices, get, set)
  dd:SetHeight(22)
  dd:SetPoint("TOPRIGHT", parent, "TOPLEFT", x + width, y)
  controls[#controls + 1] = dd
  return 28
end

-------------------------------------------------------------------- the page
function page:build(parent)
  f.house = K.Line(parent, "title", "text")
  f.house:SetPoint("TOPLEFT", 62, -7) f.house:SetWidth(400)
  f.window = K.Button(parent, 190, "Open the ForeverHours window")
  f.window:SetPoint("TOPRIGHT", 0, -2)
  f.window:SetScript("OnClick", function() ns.Toggle() end)
  K.Tip(f.window, "ForeverHours window", "Deals, crafting, farming and what to do right now. Works anywhere: type /fh.")
  local box = K.Box(parent, "panel")
  box:SetWidth(250)
  box:SetPoint("TOPLEFT", 0, -32) box:SetPoint("BOTTOMLEFT")
  local h = K.Font(box, "big")
  h:SetPoint("TOPLEFT", 14, -12) h:SetText("Full scan")
  f.about = K.Font(box, "small", "muted")
  f.about:SetPoint("TOPLEFT", 14, -34) f.about:SetWidth(222)
  f.about:SetText("Reads every auction at once, which teaches prices, best hours and what sells. The game allows one every 15 minutes.")
  f.scan = K.Button(box, 222, "Scan", "main")
  f.scan:SetPoint("TOPLEFT", 14, -84)
  f.scan:SetScript("OnClick", ns.StartScan)
  f.back = K.Box(box, "input", "thin")
  f.back:SetPoint("TOPLEFT", 14, -114) f.back:SetSize(222, 8)
  f.fill = K.Tex(f.back, "ARTWORK", "accent")
  f.fill:SetPoint("TOPLEFT", 1, -1) f.fill:SetPoint("BOTTOMLEFT", 1, 1)
  f.state = K.Line(box, "small", "muted")
  f.state:SetPoint("TOPLEFT", 14, -128) f.state:SetWidth(222)
  f.auto = K.Check(box, "Scan when I open the auction house", function() return ns.Setting("autoScan") end, function(v) Set("autoScan", v) end)
  f.auto:SetPoint("TOPLEFT", 14, -150)
  K.Tip(f.auto, "Automatic scan", "Starts one full scan when you open the auction house, if 15 minutes have passed since the last one. Off by default.")
  local line = K.Tex(box, "BORDER", "border")
  line:SetPoint("TOPLEFT", 14, -180) line:SetPoint("TOPRIGHT", -14, -180) line:SetHeight(1)
  local h2 = K.Font(box, "big")
  h2:SetPoint("TOPLEFT", 14, -192) h2:SetText("What it has learned")
  f.data = K.Font(box, "small", "text")
  f.data:SetPoint("TOPLEFT", 14, -214) f.data:SetWidth(222) f.data:SetSpacing(4)
  f.reset = K.Button(box, 222, "Forget these prices...")
  f.reset:SetPoint("BOTTOMLEFT", 14, 12)
  f.reset:SetScript("OnClick", function(b)
    K.Menu(b, { { text = "Delete all prices learned here?", title = true },
      { text = T.Color("bad", "Yes, start again"), onClick = ns.ForgetHouse }, { text = "No, keep them", onClick = function() end } }, 222)
  end)

  local set = K.Box(parent, "panel")
  set:SetPoint("TOPLEFT", 258, -32) set:SetPoint("BOTTOMRIGHT")
  for i, list in ipairs({ LEFT, RIGHT }) do
    local y = -8
    for _, d in ipairs(list) do y = y - AddControl(set, d, i == 1 and 14 or 268, y, i == 1 and 236 or 240) end
  end
end

local function Count(n, what) return n .. " " .. what .. (n == 1 and "" or "s") end

local function RefreshScan()
  local S, cd = ns.scan, ns.ScanCooldown()
  local part, state, label = 0, "", "Scan"
  if S.state == "reading" or S.state == "saving" then
    part = S.total > 0 and S.done / S.total or 0
    label = "Scanning..."
    state = ("%s: %d of %d"):format(S.label, S.done, S.total)
  elseif S.state == "waiting" then label, state = "Scanning...", "Waiting for the auction house..."
  elseif cd > 0 then
    label = ("Next scan in %d:%02d"):format(floor(cd / 60), cd % 60)
    part = 1 - cd / 900
  else state = "Ready." end
  f.scan:SetText(label)
  local can = S.state == "idle" and cd <= 0
  if can ~= f.scan:IsEnabled() then f.scan:SetEnabled(can) end
  f.fill:SetWidth(max(0.01, 220 * min(1, part)))
  f.state:SetText(state)
end
ns.On("scan", function() if f.scan and ns.ahTab == "home" then RefreshScan() end end)

function page:refresh()
  RefreshScan()
  local now, st = ns.Now(), ns.Store()
  local sum = st:Summary(now)
  local scans = st.house.fullScans
  f.house:SetText(ns.HouseName())
  local lines = { Count(ns.ItemCount(), "item"),
    ("Prices from %s over %s"):format(Count(sum.hours, "hour"), Count(sum.days, "day")), Count(sum.fullScans, "full scan") .. " in 14 days",
    "Last full scan: " .. (scans[#scans] and ns.Ago(scans[#scans], now) or "never") }
  local notes = ns.HistoryNotes(sum)
  lines[#lines + 1] = ""
  lines[#lines + 1] = notes[1] and T.Color("warn", notes[1]) or T.Color("good", "Best hours known for the whole day.")
  if not sum.turnReady then lines[#lines + 1] = T.Color("warn", ("What sells: %d of 60 minutes watched. Scan twice within 2 hours."):format(sum.watchedMin)) end
  f.data:SetText(table.concat(lines, "\n"))
  f.auto:Update()
  for _, c in ipairs(controls) do c:Update() end
end

function page:tick() RefreshScan() end
ns.AddPage("home", page)
