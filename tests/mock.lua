-- A pretend World of Warcraft: Forever client, just big enough to load ForeverHours and use it.
--
--   local Mock = dofile("tests/mock.lua")
--   local W = Mock.new({ api = dofile("tests/forever_api.lua") })
--   W:LoadAddon("ForeverHours/")   W:Login()   W:OpenAH()   W:Click(button)   W:Advance(seconds)
--
-- What it checks for you:
--   * Widget methods and C_ functions that Forever doesn't have are nil here too, so calling one fails.
--     Registering an event that doesn't exist fails, as it does in the game.
--   * Restricted calls (post, cancel, buy, bid) only work during a click. W.violations lists every
--     restricted call made without one, and every click that made more than one.
--   * Frames have real positions (W:Rect), so tests can measure layout.
-- It is not the game: timings, taint and server behaviour are only approximations.
local Mock = {}

local unpack = unpack or table.unpack
local floor, max, min = math.floor, math.max, math.min

-- Lua 5.1 has setfenv; later versions take the environment when loading.
local function LoadIn(path, env)
  if setfenv then
    local fn = assert(loadfile(path))
    setfenv(fn, env)
    return fn
  end
  return assert(loadfile(path, "t", env))
end

local function Strip(s)
  s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
  return (s:gsub("|A:coin%-(%a).-|a", "%1"):gsub("|T.-|t", "##"):gsub("|A.-|a", "##"))   -- a gold coin reads as "g"
end
Mock.Strip = Strip
-- the text without its pictures, and how wide those are
local function Pictures(s)
  local w = 0
  s = s:gsub("|A:[^:|]+:(%d+):(%d+).-|a", function(_, wide) w = w + tonumber(wide) return "" end)
  return s, w
end

local function Utf8Len(s) return (select(2, s:gsub("[^\128-\191]", ""))) end

-------------------------------------------------------------------- widgets
local CLASS_DOCS = {
  Region = { "SimpleFrameScriptObjectAPI", "SimpleObjectAPI", "SimpleScriptRegionAPI", "SimpleScriptRegionResizingAPI", "SimpleRegionAPI", "SimpleAnimatableObjectAPI" },
  Texture = { "SimpleTextureBaseAPI", "SimpleTextureAPI" }, FontString = { "SimpleFontStringAPI" }, Line = { "SimpleTextureBaseAPI", "SimpleLineAPI" },
  MaskTexture = { "SimpleTextureBaseAPI", "SimpleTextureAPI" },
  Frame = { "SimpleFrameAPI" }, Button = { "SimpleFrameAPI", "SimpleButtonAPI" }, CheckButton = { "SimpleFrameAPI", "SimpleButtonAPI", "SimpleCheckboxAPI" },
  EditBox = { "SimpleFrameAPI", "SimpleEditBoxAPI" }, ScrollFrame = { "SimpleFrameAPI", "SimpleScrollFrameAPI" },
  Slider = { "SimpleFrameAPI", "SimpleSliderAPI" }, StatusBar = { "SimpleFrameAPI", "SimpleStatusBarAPI" },
  GameTooltip = { "SimpleFrameAPI", "FrameAPITooltip" }, Minimap = { "SimpleFrameAPI" },
}

local STRATA = { WORLD = 0, BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }

local function AxisOf(point)
  local h = point:find("LEFT") and 0 or point:find("RIGHT") and 1 or 0.5
  local v = point:find("BOTTOM") and 0 or point:find("TOP") and 1 or 0.5
  return h, v
end

local function BuildWidgets(W)
  local M = {}   -- methods with real behaviour, shared by every widget
  local serial = 0

  local function RunScript(self, name, ...)
    local s = self.__scripts and self.__scripts[name]
    if s then s(self, ...) end
    local hooks = self.__hooks and self.__hooks[name]
    if hooks then for i = 1, #hooks do hooks[i](self, ...) end end
  end
  W.RunScript = function(_, f, name, ...) RunScript(f, name, ...) end

  local function Visible(self)
    local f = self
    while f do
      if not f.__shown then return false end
      f = f.__parent
    end
    return true
  end

  -- geometry, in screen units (y grows upward)
  local function Scale(self)
    local s, f = 1, self
    while f do s = s * (f.__scale or 1) f = f.__parent end
    return s
  end
  local Rect

  local function TextSize(self, width)
    local size = self.__fontSize or 12
    local spacing = self.__spacing or 0
    local w, lines = 0, 0
    for line in (tostring(self.__text or "") .. "\n"):gmatch("(.-)\n") do
      local pictures
      line, pictures = Pictures(line)
      line = Strip(line)
      local lw = pictures + (TEXT_WIDTH and TEXT_WIDTH(line, size) or Utf8Len(line) * size * 0.5)   -- render.py measures a real font
      if width and width > 0 and lw > width and self.__wrap ~= false then
        lines = lines + math.ceil(lw / width)
        lw = width
      else
        lines = lines + 1
      end
      w = max(w, lw)
    end
    if self.__maxLines and self.__maxLines > 0 then lines = min(lines, self.__maxLines) end
    return w, lines * size * 1.2 + max(0, lines - 1) * spacing
  end

  local solving = {}
  function Rect(self)
    if self == W.UIParent then return 0, 0, W.screenW, W.screenH end
    if self.__rectVersion == W.layoutVersion then return self.__l, self.__b, self.__r, self.__t end
    if solving[self] then error("anchor loop: " .. tostring(self.__name or self.__type), 0) end
    solving[self] = true
    local sc = Scale(self)
    local xs, ys = {}, {}
    for _, p in ipairs(self.__points) do
      local l, b, r, t = Rect(p.rel or W.UIParent)
      local rh, rv = AxisOf(p.relPoint)
      local h, v = AxisOf(p.point)
      if l then
        xs[h], ys[v] = l + (r - l) * rh + p.x * sc, b + (t - b) * rv + p.y * sc
      end
    end
    solving[self] = nil
    local w, h = self.__w and self.__w > 0 and self.__w * sc or nil, self.__h and self.__h > 0 and self.__h * sc or nil
    if self.__type == "FontString" then
      local spanW = xs[0] and xs[1] and (xs[1] - xs[0]) or w
      local tw, th = TextSize(self, spanW and spanW / sc)
      w = w or tw * sc
      h = h or th * sc
    end
    local function solve(c, size)
      local lo, hi
      if c[0] and c[1] then lo, hi = c[0], c[1]
      elseif c[0] and c[0.5] then lo, hi = c[0], 2 * c[0.5] - c[0]
      elseif c[1] and c[0.5] then lo, hi = 2 * c[0.5] - c[1], c[1]
      elseif not size then return nil
      elseif c[0] then lo, hi = c[0], c[0] + size
      elseif c[1] then lo, hi = c[1] - size, c[1]
      elseif c[0.5] then lo, hi = c[0.5] - size / 2, c[0.5] + size / 2 end
      return lo, hi
    end
    local l, r = solve(xs, w)
    local b, t = solve(ys, h)
    if not l or not b then l, r, b, t = nil, nil, nil, nil end
    self.__l, self.__b, self.__r, self.__t, self.__rectVersion = l, b, r, t, W.layoutVersion
    return l, b, r, t
  end
  W.Rect = function(_, f) return Rect(f) end
  W.IsVisible = function(_, f) return Visible(f) end
  local function Dirty() W.layoutVersion = W.layoutVersion + 1 end

  function M:SetPoint(point, a, b, c, d)
    local rel, relPoint, x, y = self.__parent, point, 0, 0
    if type(a) == "number" then x, y = a, b or 0
    elseif a ~= nil or b ~= nil then
      if type(a) == "string" then a = W.G[a] end
      rel = a or self.__parent
      if type(b) == "number" then x, y = b, c or 0
      else relPoint, x, y = b or point, c or 0, d or 0 end
    end
    assert(type(point) == "string", "SetPoint needs a point name")
    assert(rel ~= self, "can't anchor to itself")
    for i, p in ipairs(self.__points) do if p.point == point then table.remove(self.__points, i) break end end
    table.insert(self.__points, { point = point, rel = rel, relPoint = relPoint, x = x, y = y })
    Dirty()
  end
  function M:ClearAllPoints() self.__points = {} Dirty() end
  function M:SetAllPoints(rel)
    self.__points = {}
    rel = rel or self.__parent
    self:SetPoint("TOPLEFT", rel, "TOPLEFT", 0, 0)
    self:SetPoint("BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0)
  end
  function M:GetPoint(i)
    local p = self.__points[i or 1]
    if p then return p.point, p.rel, p.relPoint, p.x, p.y end
  end
  function M:GetNumPoints() return #self.__points end
  function M:SetSize(w, h) self.__w, self.__h = w, h or w Dirty() end
  function M:SetWidth(w) self.__w = w Dirty() end
  function M:SetHeight(h) self.__h = h Dirty() end
  local function Units(self, i, j)
    local r = { Rect(self) }
    if not r[1] then return nil end
    local sc = Scale(self)
    return j and (r[j] - r[i]) / sc or r[i] / sc
  end
  function M:GetWidth() return Units(self, 1, 3) or self.__w or 0 end
  function M:GetHeight() return Units(self, 2, 4) or self.__h or 0 end
  function M:GetSize() return self:GetWidth(), self:GetHeight() end
  function M:GetLeft() return Units(self, 1) end
  function M:GetBottom() return Units(self, 2) end
  function M:GetRight() return Units(self, 3) end
  function M:GetTop() return Units(self, 4) end
  function M:GetRect() return self:GetLeft(), self:GetBottom(), self:GetWidth(), self:GetHeight() end   -- (left, bottom, width, height)
  function M:IsObjectType(t) return self.__type == t or t == "Frame" and self.__children ~= nil end
  function M:GetCenter()
    local l, b, r, t = Rect(self)
    if not l then return nil end
    local sc = Scale(self)
    return (l + r) / 2 / sc, (b + t) / 2 / sc
  end
  function M:SetScale(s) assert(s and s > 0, "scale must be positive") self.__scale = s Dirty() end
  function M:GetScale() return self.__scale or 1 end
  function M:GetEffectiveScale() return Scale(self) * W.uiScale end

  -- showing and hiding
  local function Notify(self, script)
    if self.__children then
      if self.__scripts then RunScript(self, script) end
      for _, c in ipairs(self.__children) do if c.__shown and c.__children then Notify(c, script) end end
    end
  end
  function M:Show()
    if self.__shown then return end
    self.__shown = true
    if Visible(self) then Notify(self, "OnShow") end
  end
  function M:Hide()
    if not self.__shown then return end
    local was = Visible(self)
    self.__shown = false
    if was then Notify(self, "OnHide") end
  end
  function M:SetShown(on) if on then self:Show() else self:Hide() end end
  function M:IsShown() return self.__shown end
  function M:IsVisible() return Visible(self) end
  function M:SetParent(p)
    if self.__parent and self.__parent.__children then
      for i, c in ipairs(self.__parent.__children) do if c == self then table.remove(self.__parent.__children, i) break end end
    end
    self.__parent = p
    if p and p.__children then table.insert(p.__children, self) end
    Dirty()
  end
  function M:GetParent() return self.__parent end
  function M:GetName() return self.__name end
  function M:GetObjectType() return self.__type end
  function M:GetChildren()
    local out = {}
    for _, c in ipairs(self.__children) do if c.__children then out[#out + 1] = c end end
    return unpack(out)
  end
  function M:IsForbidden() return false end
  function M:SetAlpha(a) self.__alpha = a end
  function M:GetAlpha() return self.__alpha or 1 end
  function M:SetFrameStrata(s) assert(STRATA[s], "unknown strata " .. tostring(s)) self.__strata = s end
  function M:GetFrameStrata()
    local f = self
    while f do if f.__strata then return f.__strata end f = f.__parent end
    return "MEDIUM"
  end
  function M:SetFrameLevel(l) self.__level = l end
  function M:GetFrameLevel() return self.__level or ((self.__parent and self.__parent.GetFrameLevel and self.__parent:GetFrameLevel() or 0) + 1) end
  function M:SetMovable(on) self.__movable = on end
  function M:IsMovable() return self.__movable end
  function M:IsMouseOver() return W.mouseOver == self end
  function M:StartMoving() self.__moving = true end
  function M:StopMovingOrSizing() self.__moving = false end

  -- scripts and events
  function M:SetScript(name, fn) self.__scripts = self.__scripts or {} self.__scripts[name] = fn if name == "OnUpdate" then W.updaters[self] = fn and true or nil end end
  function M:GetScript(name) return self.__scripts and self.__scripts[name] end
  function M:HookScript(name, fn)
    self.__scripts = self.__scripts or {}
    self.__hooks = self.__hooks or {}
    self.__hooks[name] = self.__hooks[name] or {}
    table.insert(self.__hooks[name], fn)
  end
  function M:RegisterEvent(e)
    assert(W.api.events[e], "Forever has no event " .. tostring(e))
    W.listeners[e] = W.listeners[e] or {}
    for _, f in ipairs(W.listeners[e]) do if f == self then return end end
    table.insert(W.listeners[e], self)
  end
  function M:UnregisterEvent(e)
    for i, f in ipairs(W.listeners[e] or {}) do if f == self then table.remove(W.listeners[e], i) break end end
  end
  function M:UnregisterAllEvents() for e in pairs(W.listeners) do M.UnregisterEvent(self, e) end end
  function M:IsEventRegistered(e) for _, f in ipairs(W.listeners[e] or {}) do if f == self then return true end end return false end

  -- children and regions
  local function Region(kind, parent, layer, sub)
    local r = W:NewWidget(kind, nil, parent)
    r.__layer, r.__sub = layer or "ARTWORK", sub or 0
    return r
  end
  function M:CreateTexture(name, layer, template, sub) return Region("Texture", self, layer, sub) end
  function M:CreateMaskTexture(name, layer) return Region("MaskTexture", self, layer) end
  function M:CreateLine(name, layer) return Region("Line", self, layer) end
  function M:CreateFontString(name, layer, template) local r = Region("FontString", self, layer) if template then r.__fontSize = 12 r.__hasFont = true end return r end
  function M:SetDrawLayer(l, sub) assert(LAYER[l]) self.__layer, self.__sub = l, sub or 0 end

  -- textures
  function M:SetColorTexture(r, g, b, a) self.__color = { r, g, b, a or 1 } self.__file = nil end
  function M:SetTexture(f) self.__file, self.__color = f, nil end
  function M:GetTexture() return self.__file end
  local NATURAL = { ["common-dropdown-a-button"] = { 26, 26 }, ["auctionhouse-ui-sortarrow"] = { 9, 7 }, ["minimal-scrollbar"] = { 8, 8 }, ["!minimal-scrollbar"] = { 8, 8 } }   -- about
  function M:SetAtlas(name, natural)
    assert(W.api.atlases[name], "Blizzard's window code doesn't use a picture called " .. tostring(name))
    self.__atlas, self.__file, self.__color = name, nil, nil
    if natural then for stem, size in pairs(NATURAL) do if name:sub(1, #stem) == stem then self:SetSize(size[1], size[2]) end end end
  end
  function M:SetBlendMode(m) self.__blend = m end
  function M:SetVertexColor(r, g, b, a) self.__vertex = { r, g, b, a or 1 } end
  function M:SetTexCoord(...) self.__coords = { ... } end
  function M:SetStartPoint(p, rel, x, y) self.__from = { p, rel, x or 0, y or 0 } end
  function M:SetEndPoint(p, rel, x, y) self.__to = { p, rel, x or 0, y or 0 } end

  -- text
  function M:SetFont(file, size, flags)
    assert(type(file) == "string" and type(size) == "number" and size > 0, "SetFont needs a file and a size")
    self.__fontSize, self.__hasFont = size, true
    Dirty()
    return true
  end
  function M:SetFontObject(o) self.__hasFont, self.__fontSize = true, type(o) == "table" and o.size or 12 Dirty() end
  function M:GetFont() return "font", self.__fontSize, "" end
  function M:SetText(t)
    if self.__type == "Button" and self.Text then self.Text:SetText(t) return end   -- a template's label
    if self.__type == "FontString" then assert(self.__hasFont, "SetText before SetFont: the game raises \"Font not set\"") end
    if t ~= nil then t = tostring(t) end
    local changed = self.__text ~= (t or "")
    self.__text = t or ""
    if self.__type == "FontString" then Dirty() end
    if self.__type == "EditBox" and changed then RunScript(self, "OnTextChanged", false) end
  end
  function M:SetFormattedText(f, ...) self:SetText(f:format(...)) end
  function M:GetText() return self.__text end
  function M:SetTextColor(r, g, b, a) self.__textColor = { r, g, b, a or 1 } end
  function M:GetTextColor() local c = self.__textColor or { 1, 1, 1, 1 } return unpack(c) end
  function M:SetWordWrap(on) self.__wrap = on Dirty() end
  function M:SetMaxLines(n) self.__maxLines = n Dirty() end
  function M:SetSpacing(n) self.__spacing = n Dirty() end
  function M:SetJustifyH(j) assert(j == "LEFT" or j == "RIGHT" or j == "CENTER") self.__justify = j end
  function M:SetJustifyV(j) assert(j == "TOP" or j == "MIDDLE" or j == "BOTTOM") self.__justifyV = j end
  function M:GetStringWidth() return (TextSize(self)) end
  function M:GetUnboundedStringWidth() return (TextSize(self)) end
  function M:GetStringHeight() local w = self.__w or (Units(self, 1, 3)) return select(2, TextSize(self, w)) end
  function M:IsTruncated()
    local w = Units(self, 1, 3)
    if self.__wrap == false then return w and TextSize(self) > w + 0.5 or false end
    if not self.__h or not w then return false end   -- wraps, and grows as tall as it needs
    local _, tall = TextSize(self, w)
    return tall > self.__h + 0.5
  end

  -- buttons
  function M:Enable() if self.__disabled then self.__disabled = false RunScript(self, "OnEnable") end end
  function M:Disable() if not self.__disabled then self.__disabled = true RunScript(self, "OnDisable") end end
  function M:SetEnabled(on) if on then self:Enable() else self:Disable() end end
  function M:IsEnabled() return not self.__disabled end
  function M:Click(button) if not self.__disabled then RunScript(self, "OnClick", button or "LeftButton", false) end end
  function M:SetChecked(on) self.__checked = on and true or false end
  function M:GetChecked() return self.__checked or false end
  function M:SetHighlightTexture(f) self.__highlight = f end
  function M:SetNormalTexture(f) self.__normal = f end

  -- edit boxes
  function M:SetNumber(n) self:SetText(n) end
  function M:GetNumber() return tonumber(self.__text) or 0 end
  function M:SetFocus() if W.focus ~= self then if W.focus then W.focus:ClearFocus() end W.focus = self RunScript(self, "OnEditFocusGained") end end
  function M:ClearFocus() if W.focus == self then W.focus = nil RunScript(self, "OnEditFocusLost") end end
  function M:HasFocus() return W.focus == self end

  -- sliders and scrolling
  function M:SetMinMaxValues(a, b) self.__min, self.__max = a, b end
  function M:GetMinMaxValues() return self.__min or 0, self.__max or 0 end
  function M:SetValue(v) v = max(self.__min or v, min(self.__max or v, v)) if v ~= self.__value then self.__value = v RunScript(self, "OnValueChanged", v) end end
  function M:GetValue() return self.__value or 0 end
  function M:SetScrollChild(c) self.__scrollChild = c end
  function M:SetVerticalScroll(v) self.__vscroll = v end
  function M:GetVerticalScroll() return self.__vscroll or 0 end

  -- tooltips
  function M:SetOwner(o) self.__owner, self.__lines = o, {} self.__shown = true end
  function M:GetOwner() return self.__owner end
  function M:AddLine(t) self.__lines = self.__lines or {} table.insert(self.__lines, tostring(t)) end
  function M:AddDoubleLine(a, b) self.__lines = self.__lines or {} table.insert(self.__lines, tostring(a) .. "\t" .. tostring(b)) end
  function M:SetItemByID(id) self.__item = id if W.tooltipPost then W.tooltipPost(self, { id = id }) end end
  function M:SetHyperlink(link) self.__item = link if W.tooltipPost then W.tooltipPost(self, { id = tonumber(link:match("item:(%d+)")), hyperlink = link }) end end
  function M:GetItem() local l = self.__item if type(l) == "string" then return W:ItemNameOf(l), l end if l then return W:ItemNameOf(l), W:Link(l) end end
  function M:NumLines() return #(self.__lines or {}) end

  -- what each kind of widget has: Blizzard's documented methods, with behaviour where we have it
  local noop = function() end
  local tables = {}
  local function MethodsFor(kind)
    if tables[kind] then return tables[kind] end
    local out = {}
    for _, group in ipairs({ CLASS_DOCS.Region, CLASS_DOCS[kind] or {} }) do
      for _, doc in ipairs(group) do
        for name in pairs(W.api.widgets[doc] or {}) do out[name] = M[name] or noop end
      end
    end
    if kind == "GameTooltip" then
      -- the tooltip's Lua mixin (TooltipDataHandler) adds these; the generated docs only list C functions
      for _, n in ipairs({ "GetItem", "SetItemByID", "SetHyperlink", "NumLines", "AddLine", "AddDoubleLine", "SetOwner", "GetOwner", "SetText" }) do out[n] = M[n] end
      out.SetText = function(self, t) self.__lines = { t } end
    end
    tables[kind] = out
    return out
  end

  local metas = {}
  function W:NewWidget(kind, name, parent)
    assert(CLASS_DOCS[kind], "no such widget type: " .. tostring(kind))
    serial = serial + 1
    local w = { __type = kind, __name = name, __parent = parent, __points = {}, __shown = true, __serial = serial }
    if not (kind == "Texture" or kind == "FontString" or kind == "Line" or kind == "MaskTexture") then w.__children = {} end
    metas[kind] = metas[kind] or { __index = MethodsFor(kind) }
    setmetatable(w, metas[kind])
    if parent and parent.__children then table.insert(parent.__children, w) end
    if kind == "EditBox" then w.__text = "" end
    if name then W.G[name] = w end
    W.widgetCount = W.widgetCount + 1
    return w
  end
end

-------------------------------------------------------------------- the auction house server
local function BuildAuctionHouse(W)
  local G, api = W.G, W.api
  local AH = { listings = {}, nextID = 1000, copper = true, latency = 0.2, ready = true, log = {}, commodity = {}, sent = 0 }
  W.ah = AH
  local C = {}

  function W:AddListing(l)
    AH.nextID = AH.nextID + 1
    l.auctionID = AH.nextID
    l.qty = l.qty or 1
    if l.mine and not l.owner then l.owner = G.UnitName("player") end
    l.itemKey = { itemID = l.id, itemLevel = l.level or 0, itemSuffix = l.suffix or 0, battlePetSpeciesID = 0 }
    l.link = W:Link(l.id, l.suffix)
    AH.listings[#AH.listings + 1] = l
    return l
  end

  local function SameKey(a, b)
    return a.itemID == b.itemID and (b.itemSuffix == 0 or b.itemSuffix == nil or a.itemSuffix == b.itemSuffix)
  end
  local function Send(name, fn, ...)
    assert(AH.open, "C_AuctionHouse." .. name .. " while the auction house is closed")
    AH.sent = AH.sent + 1
    AH.log[#AH.log + 1] = { name = name, at = W.now, click = W.hardware, args = { ... } }
    local run = function() if AH.open then fn() end end
    W:After(AH.latency, run)
  end
  local function CheckKey(k) assert(type(k) == "table" and type(k.itemID) == "number", "item key expected") end
  local function CheckSorts(s)
    assert(type(s) == "table", "sorts expected")
    for _, x in ipairs(s) do assert(type(x.sortOrder) == "number" and type(x.reverseSort) == "boolean", "bad sort entry") end
  end

  -- restricted calls: only during a click, and only one per click
  local function Restricted(name, fn)
    return function(...)
      AH.calls = AH.calls or {}
      if not W.hardware then
        W.violations[#W.violations + 1] = name .. " without a click"
        W:Fire("ADDON_ACTION_BLOCKED", "ForeverHours", "C_AuctionHouse." .. name .. "()")
        return
      end
      W.clickCalls = W.clickCalls + 1
      if W.clickCalls > 1 then W.violations[#W.violations + 1] = name .. ": more than one restricted call from one click" end
      if not AH.ready then W.violations[#W.violations + 1] = name .. " while the auction house says it's busy" end
      AH.calls[#AH.calls + 1] = { name = name, args = { ... }, at = W.now }
      return fn(...)
    end
  end

  -- full scan
  function C.ReplicateItems()
    AH.log[#AH.log + 1] = { name = "ReplicateItems", at = W.now, click = W.hardware }
    if AH.ignoreReplicate then return end
    W:After(AH.latency, function()
      if not AH.open then return end
      AH.replicate = {}
      for _, l in ipairs(AH.listings) do AH.replicate[#AH.replicate + 1] = l end
      W:Fire("REPLICATE_ITEM_LIST_UPDATE")
    end)
  end
  function C.GetNumReplicateItems() return AH.replicate and #AH.replicate or 0 end
  function C.GetReplicateItemInfo(i)
    local l = AH.replicate and AH.replicate[i + 1]
    if not l then return end
    local loaded = not l.loadAfter or W.now >= l.loadAfter
    return W:ItemNameOf(l.link), 1, l.qty, 2, true, 1, "", 0, 0, l.price * l.qty, 0, nil, nil, l.owner, l.owner, 0, l.id, loaded
  end
  function C.GetReplicateItemLink(i) local l = AH.replicate and AH.replicate[i + 1] return l and l.link end

  -- browsing
  local function Group(filter)
    local by, out = {}, {}
    for _, l in ipairs(AH.listings) do
      if filter(l) then
        local k = l.id .. ":" .. (l.suffix or 0)
        local g = by[k]
        if not g then
          g = { itemKey = l.itemKey, totalQuantity = 0, minPrice = l.price, containsOwnerItem = false }
          by[k] = g
          out[#out + 1] = g
        end
        g.totalQuantity = g.totalQuantity + l.qty
        g.minPrice = min(g.minPrice, l.price)
        g.containsOwnerItem = g.containsOwnerItem or l.mine or false
      end
    end
    table.sort(out, function(a, b) return a.minPrice < b.minPrice end)
    return out
  end
  local PAGE = 500
  local function Deliver(all)
    AH.browseAll, AH.browse = all, {}
    for i = 1, min(PAGE, #all) do AH.browse[i] = all[i] end
    W:Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  end
  function C.SendBrowseQuery(q)
    assert(type(q) == "table" and type(q.searchString) == "string", "browse query expected")
    CheckSorts(q.sorts)
    Send("SendBrowseQuery", function()
      local exact = false
      for _, f in ipairs(q.filters or {}) do if f == G.Enum.AuctionHouseFilter.ExactMatch then exact = true end end
      local want = q.searchString:lower()
      Deliver(Group(function(l)
        local info = W.items[l.id]
        local name = W:ItemNameOf(l.link):lower()
        if exact and name ~= want and info.name:lower() ~= want then return false end
        if not exact and not name:find(want, 1, true) then return false end
        if q.itemClassFilters and #q.itemClassFilters > 0 then
          local hit
          for _, c in ipairs(q.itemClassFilters) do
            assert(type(c.classID) == "number", "class filter needs classID")
            if c.classID == info.class and (not c.subClassID or c.subClassID == info.subclass) then hit = true end
          end
          if not hit then return false end
        end
        if (q.minLevel or 0) > 0 and (info.reqLevel or 0) < q.minLevel then return false end
        if (q.maxLevel or 0) > 0 and (info.reqLevel or 0) > q.maxLevel then return false end
        return true
      end))
    end, q)
  end
  function C.SearchForItemKeys(keys, sorts)
    CheckSorts(sorts)
    assert(#keys <= 100, "too many item keys")
    for _, k in ipairs(keys) do CheckKey(k) end
    Send("SearchForItemKeys", function()
      Deliver(Group(function(l) for _, k in ipairs(keys) do if SameKey(l.itemKey, k) then return true end end return false end))
    end, keys)
  end
  function C.GetBrowseResults() return AH.browse or {} end
  function C.HasFullBrowseResults() return not AH.browseAll or #AH.browse >= #AH.browseAll end
  function C.RequestMoreBrowseResults()
    Send("RequestMoreBrowseResults", function()
      local added = {}
      for i = #AH.browse + 1, min(#AH.browse + PAGE, #AH.browseAll) do AH.browse[i] = AH.browseAll[i] added[#added + 1] = AH.browseAll[i] end
      W:Fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", added)
    end)
  end
  function C.GetItemKeySampleLink(k) return W:Link(k.itemID, k.itemSuffix) end
  function C.GetItemKeyInfo(k)
    CheckKey(k)
    local i = W.items[k.itemID]
    if not i or i.unloaded then return nil end
    return { itemID = k.itemID, itemName = W:ItemNameOf(W:Link(k.itemID, k.itemSuffix)), quality = i.quality, iconFileID = i.icon or 134400,
             isCommodity = i.commodity or false, isEquipment = i.class == 2 or i.class == 4, isPet = false, battlePetSpeciesID = 0 }
  end
  function C.GetItemKeyRequiredLevel(k) return W.items[k.itemID] and W.items[k.itemID].reqLevel or 0 end
  function C.GetExtraBrowseInfo() return 0 end
  function C.MakeItemKey(id, level, suffix) return { itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 } end

  -- item and commodity searches
  local function Search(itemKey, name)
    CheckKey(itemKey)
    Send(name, function()
      local info = W.items[itemKey.itemID]
      if info.commodity then
        local by, rows = {}, {}
        for _, l in ipairs(AH.listings) do
          if l.id == itemKey.itemID then
            local r = by[l.price]
            if not r then
              r = { itemID = l.id, quantity = 0, unitPrice = l.price, auctionID = l.auctionID, owners = {}, totalNumberOfOwners = 0, numOwnerItems = 0,
                    containsOwnerItem = false, containsAccountItem = false }
              by[l.price] = r
              rows[#rows + 1] = r
            end
            r.quantity, r.totalNumberOfOwners = r.quantity + l.qty, r.totalNumberOfOwners + 1
            if l.mine then r.numOwnerItems, r.containsOwnerItem = r.numOwnerItems + l.qty, true end
            if l.account then r.containsAccountItem = true end   -- your other characters
          end
        end
        table.sort(rows, function(a, b) return a.unitPrice < b.unitPrice end)
        AH.commodity[itemKey.itemID] = rows
        W:Fire("COMMODITY_SEARCH_RESULTS_UPDATED", itemKey.itemID)
      else
        local rows = {}
        for _, l in ipairs(AH.listings) do
          if SameKey(l.itemKey, itemKey) then
            rows[#rows + 1] = { itemKey = l.itemKey, itemLink = l.link, auctionID = l.auctionID, quantity = l.qty, buyoutAmount = l.price, owners = {},
                                totalNumberOfOwners = 1, timeLeft = 2, containsOwnerItem = l.mine or false, containsAccountItem = l.account or false }
          end
        end
        table.sort(rows, function(a, b) return a.buyoutAmount < b.buyoutAmount end)
        AH.items = AH.items or {}
        AH.items[itemKey.itemID .. ":" .. (itemKey.itemSuffix or 0)] = rows
        W:Fire("ITEM_SEARCH_RESULTS_UPDATED", itemKey)
      end
    end, itemKey)
  end
  function C.SendSearchQuery(k, sorts, sep) CheckSorts(sorts) assert(type(sep) == "boolean") Search(k, "SendSearchQuery") end
  function C.SendSellSearchQuery(k, sorts, sep) CheckSorts(sorts) assert(type(sep) == "boolean") Search(k, "SendSellSearchQuery") end
  function C.RefreshCommoditySearchResults(id) Search({ itemID = id, itemSuffix = 0 }, "RefreshCommoditySearchResults") end
  function C.RefreshItemSearchResults(k) Search(k, "RefreshItemSearchResults") end
  function C.GetNumCommoditySearchResults(id) return #(AH.commodity[id] or {}) end
  function C.GetCommoditySearchResultInfo(id, i) return (AH.commodity[id] or {})[i] end
  function C.GetCommoditySearchResultsQuantity(id) local n = 0 for _, r in ipairs(AH.commodity[id] or {}) do n = n + r.quantity end return n end
  function C.HasFullCommoditySearchResults() return true end
  function C.HasFullItemSearchResults() return true end
  local function ItemRows(k) return AH.items and AH.items[k.itemID .. ":" .. (k.itemSuffix or 0)] or {} end
  function C.GetNumItemSearchResults(k) return #ItemRows(k) end
  function C.GetItemSearchResultInfo(k, i) return ItemRows(k)[i] end
  function C.HasSearchResults(k) return AH.commodity[k.itemID] ~= nil or #ItemRows(k) > 0 end
  function C.RequestMoreCommoditySearchResults() return true end
  function C.RequestMoreItemSearchResults() return true end

  -- your auctions
  local function Owned()
    local out = {}
    for _, l in ipairs(AH.listings) do
      if l.mine then
        out[#out + 1] = { auctionID = l.auctionID, itemKey = l.itemKey, itemLink = l.link, status = l.sold and 1 or 0, quantity = l.qty, buyoutAmount = l.price,
                          bidder = l.bidder, timeLeftSeconds = l.timeLeft or 40000 }
      end
    end
    return out
  end
  function C.QueryOwnedAuctions(sorts) CheckSorts(sorts) Send("QueryOwnedAuctions", function() AH.owned = Owned() W:Fire("OWNED_AUCTIONS_UPDATED") end) end
  function C.GetNumOwnedAuctions() return #(AH.owned or {}) end
  function C.GetOwnedAuctionInfo(i) return (AH.owned or {})[i] end
  function C.GetOwnedAuctions() return AH.owned or {} end
  function C.HasFullOwnedAuctionResults() return true end
  local function ByID(id)   -- ids only go up, so the list is in order of id
    local lo, hi = 1, #AH.listings
    while lo <= hi do
      local mid = floor((lo + hi) / 2)
      local l = AH.listings[mid]
      if l.auctionID == id then return l, mid elseif l.auctionID < id then lo = mid + 1 else hi = mid - 1 end
    end
  end
  function C.CanCancelAuction(id) local l = ByID(id) return l ~= nil and l.mine == true and not l.sold end
  function C.GetCancelCost(id) local l = ByID(id) return l and l.bidder and floor(l.price * l.qty * 0.05) or 0 end
  C.CancelAuction = Restricted("CancelAuction", function(id)
    assert(type(id) == "number", "auction id expected")
    Send("CancelAuction", function()
      local l, i = ByID(id)
      if l and l.mine then
        table.remove(AH.listings, i)
        AH.owned = Owned()
        W:Fire("AUCTION_CANCELED", id)
        W:Fire("OWNED_AUCTIONS_UPDATED")
      else
        W:Fire("AUCTION_HOUSE_SHOW_ERROR", 4)
      end
    end)
  end)

  -- posting
  local function CheckPrice(p, what)
    if p == nil then return end
    assert(type(p) == "number" and p > 0 and p == floor(p), what .. " must be a whole number of copper")
    if not AH.copper then assert(p % 100 == 0, what .. " must be whole silver here") end
  end
  local function Location(loc)
    assert(type(loc) == "table" and loc.bagID, "item location expected")
    local s = W.bags[loc.bagID] and W.bags[loc.bagID][loc.slotIndex]
    return s
  end
  local RATE = { 0.15, 0.30, 0.60 }
  local function Deposit(id, duration, qty)
    assert(RATE[duration], "duration must be 1, 2 or 3")
    return max(1, floor((W.items[id].vendor or 0) * RATE[duration] * qty * (W.neutral and 5 or 1)))
  end
  function C.CalculateItemDeposit(loc, duration, qty) local s = Location(loc) return s and Deposit(s.id, duration, qty) end
  function C.CalculateCommodityDeposit(id, duration, qty) if not W.items[id] or not W.items[id].commodity then return nil end return Deposit(id, duration, qty) end
  function C.GetItemCommodityStatus(loc) local s = Location(loc) return s and (W.items[s.id].commodity and 2 or 1) or 0 end
  function C.IsSellItemValid(loc) local s = Location(loc) return s ~= nil and not s.bound end
  function C.GetAvailablePostCount(loc)
    local s, n = Location(loc), 0
    if not s then return 0 end
    for _, bag in pairs(W.bags) do for _, o in pairs(bag) do if type(o) == "table" and o.id == s.id and (o.suffix or 0) == (s.suffix or 0) and not o.bound then n = n + o.count end end end
    return n
  end
  function C.GetItemKeyFromItem(loc) local s = Location(loc) return C.MakeItemKey(s.id, W.items[s.id].level or 0, s.suffix or 0) end
  local function Take(id, suffix, qty)
    for _, bag in pairs(W.bags) do
      for slot, o in pairs(bag) do
        if type(o) == "table" and o.id == id and (o.suffix or 0) == (suffix or 0) and qty > 0 then
          local n = min(qty, o.count)
          o.count, qty = o.count - n, qty - n
          if o.count == 0 then bag[slot] = nil end
        end
      end
    end
  end
  local function Post(name)
    return function(loc, duration, qty, a, b)
      local price = name == "PostItem" and b or a
      CheckPrice(price, "price")
      if name == "PostItem" then CheckPrice(a, "bid") end
      assert(duration == 1 or duration == 2 or duration == 3, "bad duration")
      assert(type(qty) == "number" and qty >= 1 and qty == floor(qty), "bad quantity")
      local s = assert(Location(loc), "posting an empty bag slot")
      assert((W.items[s.id].commodity or false) == (name == "PostCommodity"), name .. " used for the wrong kind of item")
      local id, suffix = s.id, s.suffix
      if AH.needsConfirmation then AH.pendingPost = { id = id, suffix = suffix, qty = qty, price = price } return true end
      if name == "PostItem" and qty > 1 then   -- one auction after another, with its own events
        Send(name, function()
          W:Fire("AUCTION_MULTISELL_START", qty)
          for i = 1, qty do
            W:After(0.8 * i, function()
              if not AH.open or AH.multiFail and i > AH.multiFail then return end
              if i == AH.multiFail then W:Fire("AUCTION_MULTISELL_FAILURE") return end
              Take(id, suffix, 1)
              local l = W:AddListing({ id = id, suffix = suffix, qty = 1, price = price, mine = true })
              AH.owned = Owned()
              W:Fire("AUCTION_HOUSE_AUCTION_CREATED", l.auctionID)
              W:Fire("AUCTION_MULTISELL_UPDATE", i, qty)
              W:Fire("BAG_UPDATE_DELAYED")
            end)
          end
        end, id, duration, qty, price)
        return false
      end
      Send(name, function()
        Take(id, suffix, qty)
        local l = W:AddListing({ id = id, suffix = suffix, qty = qty, price = price, mine = true })
        AH.owned = Owned()
        W:Fire("AUCTION_HOUSE_AUCTION_CREATED", l.auctionID)
        W:Fire("OWNED_AUCTIONS_UPDATED")
        W:Fire("BAG_UPDATE_DELAYED")
      end, id, duration, qty, price)
      return false
    end
  end
  C.PostItem = Restricted("PostItem", Post("PostItem"))
  C.PostCommodity = Restricted("PostCommodity", Post("PostCommodity"))
  local function Confirm(name) return Restricted(name, function() local p = AH.pendingPost AH.pendingPost = nil if p then W:AddListing({ id = p.id, suffix = p.suffix, qty = p.qty, price = p.price, mine = true }) end end) end
  C.ConfirmPostItem, C.ConfirmPostCommodity = Confirm("ConfirmPostItem"), Confirm("ConfirmPostCommodity")

  -- buying
  C.StartCommoditiesPurchase = Restricted("StartCommoditiesPurchase", function(id, qty)
    assert(type(id) == "number" and type(qty) == "number" and qty >= 1, "bad purchase")
    Send("StartCommoditiesPurchase", function()
      local rows, left, cost = {}, qty, 0
      for _, l in ipairs(AH.listings) do if l.id == id and not l.mine then rows[#rows + 1] = l end end
      table.sort(rows, function(a, b) return a.price < b.price end)
      for _, l in ipairs(rows) do local n = min(left, l.qty) cost, left = cost + n * l.price, left - n if left == 0 then break end end
      if left > 0 then W:Fire("COMMODITY_PRICE_UNAVAILABLE") return end
      AH.quote = { id = id, qty = qty }
      W:Fire("COMMODITY_PRICE_UPDATED", cost / qty, cost)
    end, id, qty)
  end)
  function C.ConfirmCommoditiesPurchase(id, qty)
    AH.confirmed = (AH.confirmed or 0) + 1
    if not W.hardware then W.violations[#W.violations + 1] = "ConfirmCommoditiesPurchase without a click" end
    AH.calls = AH.calls or {}
    AH.calls[#AH.calls + 1] = { name = "ConfirmCommoditiesPurchase", args = { id, qty }, at = W.now }
    W.clickCalls = W.clickCalls + 1
    if W.clickCalls > 1 then W.violations[#W.violations + 1] = "ConfirmCommoditiesPurchase: more than one from one click" end
    assert(AH.quote and AH.quote.id == id and AH.quote.qty == qty, "confirming a purchase that wasn't quoted")
    AH.quote = nil
    Send("ConfirmCommoditiesPurchase", function()
      local rows, left = {}, qty
      for _, l in ipairs(AH.listings) do if l.id == id and not l.mine then rows[#rows + 1] = l end end
      table.sort(rows, function(a, b) return a.price < b.price end)
      for _, l in ipairs(rows) do
        local n = min(left, l.qty)
        l.qty, left = l.qty - n, left - n
      end
      for i = #AH.listings, 1, -1 do if AH.listings[i].qty <= 0 then table.remove(AH.listings, i) end end
      W:Fire("COMMODITY_PURCHASE_SUCCEEDED")
    end, id, qty)
  end
  function C.CancelCommoditiesPurchase() AH.quote = nil end
  C.PlaceBid = Restricted("PlaceBid", function(auctionID, amount)
    CheckPrice(amount, "bid")
    Send("PlaceBid", function()
      local l, i = ByID(auctionID)
      if l and l.price * (W.items[l.id].commodity and l.qty or 1) <= amount then
        table.remove(AH.listings, i)
        W:Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", auctionID)
      else
        W:Fire("AUCTION_HOUSE_SHOW_ERROR", 4)
      end
    end, auctionID, amount)
  end)

  function C.IsThrottledMessageSystemReady() return AH.ready end
  function C.SupportsCopperValues() return AH.copper end
  function C.ShouldAutoPopulatePrice() return true end
  function C.HasFavorites() return false end
  function C.CloseAuctionHouse() if AH.open then W:CloseAH() end end

  for name in pairs(C) do assert(api.spaces.C_AuctionHouse[name], "mock has a function Forever lacks: " .. name) end
  for name in pairs(api.spaces.C_AuctionHouse) do C[name] = C[name] or function() error("C_AuctionHouse." .. name .. " isn't in the mock yet") end end
  G.C_AuctionHouse = C
end

local function Art(f, kind, layer, sub)   -- only for tests/render.py
  local t = f:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
  t.__art = kind
  t:SetAllPoints()
  return t
end

-- A light copy of the parts of Blizzard's auction house window that addons touch.
local function BuildAHFrame(W)
  local G = W.G
  local ah = W:NewWidget("Frame", "AuctionHouseFrame", W.UIParent)
  ah:SetSize(800, 538)
  ah:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 16, -116)
  ah.__shown = false
  local function sub(name, kind, w, h, point, x, y)
    local f = W:NewWidget(kind or "Frame", nil, ah)
    f.GetAuctionHouseFrame = function() return ah end
    f:SetSize(w or 300, h or 400)
    f:SetPoint(point or "TOPLEFT", x or 4, y or -70)
    f.__shown = false
    ah[name] = f
    return f
  end
  sub("CategoriesList", nil, 168, 440) sub("BrowseResultsFrame", nil, 600, 440, "TOPLEFT", 180, -70) sub("CommoditiesBuyFrame") sub("ItemBuyFrame")
  sub("WoWTokenResults") sub("WoWTokenSellFrame") sub("AuctionsFrame") sub("CommoditiesSellList") sub("ItemSellList") sub("BuyDialog")
  G.AuctionHouseFrameDisplayMode = {
    Buy = { "CategoriesList", "SearchBar", "BrowseResultsFrame" }, WoWTokenBuy = { "CategoriesList", "SearchBar", "WoWTokenResults" },
    CommoditiesBuy = { "CategoriesList", "SearchBar", "CommoditiesBuyFrame" }, ItemBuy = { "CategoriesList", "SearchBar", "ItemBuyFrame" },
    CommoditiesSell = { "CommoditiesSellFrame", "CommoditiesSellList" }, ItemSell = { "ItemSellFrame", "ItemSellList" },
    WoWTokenSell = { "WoWTokenSellFrame" }, Auctions = { "AuctionsFrame" },
  }
  local MODES = G.AuctionHouseFrameDisplayMode
  local bar = sub("SearchBar", nil, 600, 30, "TOPLEFT", 180, -30)
  bar.text = ""
  function bar:SetSearchText(t) self.text = t end
  function bar:StartSearch() ah:SendBrowseQuery(self.text, 0, 0, {}) end
  function ah:SendBrowseQuery(text, lo, hi, filters)
    G.C_AuctionHouse.SendBrowseQuery({ searchString = text, minLevel = lo, maxLevel = hi, filters = filters, itemClassFilters = {}, sorts = {} })
    self:SetDisplayMode(MODES.Buy)
  end
  local tabNames = { "BuyTab", "SellTab", "AuctionsTab" }
  local tabModes = { MODES.Buy, MODES.ItemSell, MODES.Auctions }
  ah.Tabs = {}
  for i, n in ipairs(tabNames) do
    local t = W:NewWidget("Button", "AuctionHouseFrame" .. n, ah)
    t:SetSize(({ 70, 70, 90 })[i], 32)
    t.Text = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t.Text.__fontSize = 10 t.Text:SetPoint("CENTER") t.Text:SetText(({ "Buy", "Sell", "Auctions" })[i]) t.Text:SetTextColor(1, 0.82, 0)
    t.__tabArt = Art(t, "tab")
    t.LeftActive = t.__tabArt
    if i == 1 then t:SetPoint("TOPLEFT", ah, "BOTTOMLEFT", 20, 4) else t:SetPoint("LEFT", ah.Tabs[i - 1], "RIGHT", 3, 0) end
    t.displayMode = tabModes[i]
    t:SetScript("OnClick", function() ah:SetDisplayMode(t.displayMode) end)
    ah.Tabs[i], ah[n] = t, t
  end
  ah.numTabs, ah.selectedTab = 3, 1
  ah.tabsForDisplayMode = { [MODES.Buy] = 1, [MODES.ItemSell] = 2, [MODES.CommoditiesSell] = 2, [MODES.Auctions] = 3, [MODES.WoWTokenBuy] = 1 }
  function ah:GetDisplayMode() return self.displayMode end
  -- what our pages must stay clear of or leave in use: portrait, border, title, gold
  ah.PortraitContainer = W:NewWidget("Frame", nil, ah)
  ah.PortraitContainer:SetSize(62, 62) ah.PortraitContainer:SetPoint("TOPLEFT", -5, 7) ah.PortraitContainer:SetFrameLevel(400)
  Art(ah.PortraitContainer, "portrait", "OVERLAY")
  ah.TitleContainer = W:NewWidget("Frame", nil, ah)
  ah.TitleContainer:SetPoint("TOPLEFT", 58, -1) ah.TitleContainer:SetPoint("TOPRIGHT", -24, -1) ah.TitleContainer:SetHeight(20)
  ah.TitleContainer:SetFrameLevel(510)
  ah.TitleText = ah.TitleContainer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ah.TitleText:SetPoint("LEFT") ah.TitleText:SetPoint("RIGHT") ah.TitleText:SetTextColor(1, 0.82, 0)
  Art(ah, "window", "BACKGROUND", -8)
  ah.MoneyFrameBorder = W:NewWidget("Frame", nil, ah)
  ah.MoneyFrameBorder:SetSize(158, 19) ah.MoneyFrameBorder:SetPoint("BOTTOMLEFT", 5, 6)
  Art(ah.MoneyFrameBorder, "gold")
  function ah:SetTitle(t) self.title = t self.TitleText:SetText(t) end
  function ah:GetTitleText() return self.TitleText end
  function ah:UpdateTitle() self:SetTitle(({ "Browse Auctions", "Post Auctions", "Auctions" })[self.selectedTab]) end
  function ah:SetDisplayMode(mode)
    assert(type(mode) == "table", "SetDisplayMode needs a mode")
    if mode == MODES.ItemSell or mode == MODES.CommoditiesSell then
      if self.ItemSellFrame:GetItem() then mode = MODES.ItemSell elseif self.CommoditiesSellFrame:GetItem() then mode = MODES.CommoditiesSell end
    end
    if self.displayMode == mode then return end
    self.displayMode = mode
    local want = {}
    for _, n in ipairs(mode) do want[n] = true end
    for _, m in pairs(MODES) do for _, n in ipairs(m) do if not want[n] then self[n]:Hide() end end end
    for _, n in ipairs(mode) do self[n]:Show() end
    local tab = self.tabsForDisplayMode[mode]
    if tab then G.PanelTemplates_SetTab(self, tab) self:UpdateTitle() end
  end
  for _, n in ipairs({ "CommoditiesSellFrame", "ItemSellFrame" }) do
    local f = sub(n, nil, 370, 440)
    f.PriceInput = W:NewWidget("Frame", nil, f)
    f.PriceInput.amount = 0
    function f.PriceInput:SetAmount(a) self.amount = a f:UpdatePostState() end
    function f.PriceInput:GetAmount() return self.amount end
    f.QuantityInput = { SetQuantity = function(q, v) q.v = v end, GetQuantity = function(q) return q.v or 1 end }
    f.posts = 0
    function f:UpdatePostState() self.posts = self.posts + 1 end
    function f:OnDurationUpdated() self:UpdatePostState() end
    function f:GetItem() return self.itemLocation end
    function f:GetQuantity() return self.QuantityInput:GetQuantity() end
    function f:GetDuration() return tonumber(G.GetCVar("auctionHouseDurationDropdown")) end
    function f:SetItem(loc)
      self.itemLocation = loc
      self.PriceInput.amount = 0
      if loc then
        self.QuantityInput:SetQuantity(G.C_Item.GetStackCount(loc))
        G.C_AuctionHouse.SendSearchQuery(G.C_AuctionHouse.GetItemKeyFromItem(loc), {}, false)
      end
    end
    f.PostButton = W:NewWidget("Button", nil, f)
    f.PostButton:SetScript("OnClick", function()
      local loc, price = f.itemLocation, f.PriceInput:GetAmount()
      if n == "ItemSellFrame" then G.C_AuctionHouse.PostItem(loc, f:GetDuration(), f:GetQuantity(), nil, price)
      else G.C_AuctionHouse.PostCommodity(loc, f:GetDuration(), f:GetQuantity(), price) end
      f:SetItem(nil)
    end)
  end
  function ah:SetPostItem(loc)
    self.ItemSellFrame:SetItem(nil) self.CommoditiesSellFrame:SetItem(nil)
    if G.C_AuctionHouse.GetItemCommodityStatus(loc) == 2 then self:SetDisplayMode(MODES.CommoditiesSell) self.CommoditiesSellFrame:SetItem(loc)
    else self:SetDisplayMode(MODES.ItemSell) self.ItemSellFrame:SetItem(loc) end
  end
  ah:SetScript("OnShow", function(self) self.displayMode = nil self:SetDisplayMode(MODES.Buy) end)
  return ah
end

-------------------------------------------------------------------- professions and merchants
local function BuildCrafting(W)
  local G, api = W.G, W.api
  W.recipes, W.merchant = {}, {}
  local C = {}
  -- { id =, name =, makes = itemID, min =, max =, reagents = { {itemID, qty}, ... }, unlearned = true }
  function W:AddRecipe(r) W.recipes[#W.recipes + 1] = r return r end
  local function Find(id) for _, r in ipairs(W.recipes) do if r.id == id then return r end end end
  function C.GetRecipeInfo(id)
    local r = Find(id)
    return r and { recipeID = id, name = r.name, learned = not r.unlearned, isDummyRecipe = false, isGatheringRecipe = false, isSalvageRecipe = false, isRecraft = false }
  end
  function C.GetRecipeSchematic(id, isRecraft)
    assert(type(isRecraft) == "boolean", "GetRecipeSchematic needs isRecraft")
    local r, slots = assert(Find(id), "no such recipe"), {}
    for i, p in ipairs(r.reagents) do
      slots[i] = { reagents = { { itemID = p[1] } }, reagentType = 1, dataSlotType = 1, quantityRequired = p[2], required = true, slotIndex = i, dataSlotIndex = i, variableQuantities = {} }
    end
    return { recipeID = id, name = r.name, quantityMin = r.min or 1, quantityMax = r.max or r.min or 1, outputItemID = r.makes, reagentSlotSchematics = slots, isRecraft = isRecraft }
  end
  function C.IsNPCCrafting() return false end
  -- W.professions = { {name, skill line}, ... }
  W.professions = { { "Blacksmithing", 164 } }
  function C.GetChildProfessionInfo() return { professionID = 0 } end
  function C.GetBaseProfessionInfo() local p = W.professions[1] return { professionID = p and p[2] or 0, professionName = p and p[1] or "" } end
  G.GetProfessions = function() local out = {} for i = 1, #W.professions do out[i] = i end return unpack(out, 1, 7) end
  G.GetProfessionInfo = function(i) local p = W.professions[i] return p[1], 134400, 100, 150, 1, 0, p[2], 0 end
  for name in pairs(C) do assert(api.spaces.C_TradeSkillUI[name], "mock has a function Forever lacks: " .. name) end
  function C.GetFilteredRecipeIDs() local out = {} for i, r in ipairs(W.recipes) do out[i] = r.id end return out end   -- these are used by Blizzard's window, but not in its docs
  function C.IsTradeSkillLinked() return false end
  function C.IsTradeSkillGuild() return false end
  function C.IsTradeSkillGuildMember() return false end
  G.C_TradeSkillUI = C
  function W:OpenProfession()
    if not G.ProfessionsFrame then
      local f = W:NewWidget("Frame", "ProfessionsFrame", W.UIParent)
      f:SetSize(673, 594) f:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 830, -116)
      f.CraftingPage = W:NewWidget("Frame", nil, f) f.CraftingPage:SetAllPoints(f)
      local form = W:NewWidget("Frame", nil, f.CraftingPage)
      f.CraftingPage.SchematicForm = form
      function form:Init(info) self.currentRecipeInfo = info end
      function form:GetRecipeInfo() return self.currentRecipeInfo end
    end
    G.ProfessionsFrame:Show()
    W:Fire("TRADE_SKILL_SHOW") W:Fire("TRADE_SKILL_LIST_UPDATE")
  end
  function W:PickRecipe(id) G.ProfessionsFrame.CraftingPage.SchematicForm:Init(C.GetRecipeInfo(id)) end

  -- a vendor's goods: { {itemID, price, stack, available}, ... }
  G.GetMerchantNumItems = function() return #W.merchant end
  G.GetMerchantItemID = function(i) return W.merchant[i][1] end
  G.C_MerchantFrame = { GetItemInfo = function(i)
    local m = W.merchant[i]
    return { name = "x", price = m[2], stackCount = m[3] or 1, numAvailable = m[4] or -1, isPurchasable = true, isUsable = true, hasExtendedCost = m[5] or false }
  end }
end

-------------------------------------------------------------------- the world
function Mock.new(opts)
  opts = opts or {}
  local G = {}
  local W = { G = G, api = assert(opts.api, "pass the api list"), now = opts.now or 1797940800, listeners = {}, timers = {}, updaters = {}, violations = {},
              layoutVersion = 1, widgetCount = 0, screenW = opts.screenW or 1920 / (opts.uiScale or 1) * 0.5625 * 1.0, screenH = opts.screenH or 1080 / (opts.uiScale or 1) * 0.5625,
              uiScale = opts.uiScale or 1, items = {}, bags = { [0] = {} }, prints = {}, clickCalls = 0, sounds = 0, errors = {}, frames = 0,
              clock = HIRES_CLOCK or os.clock, frameCost = {}, cvars = { auctionHouseDurationDropdown = "2" }, suffixes = opts.suffixes or {} }
  -- the UI is 768 units tall at scale 1
  W.screenH = 768 / W.uiScale
  W.screenW = W.screenH * 16 / 9
  for _, k in ipairs({ "assert", "error", "ipairs", "next", "pairs", "pcall", "rawget", "rawset", "select", "setmetatable", "getmetatable", "tonumber",
    "tostring", "type", "xpcall", "string", "coroutine" }) do G[k] = _G[k] end
  G.unpack = unpack
  -- tables the game extends: use copies so nothing leaks between tests
  G.math, G.table = {}, {}
  for k, v in pairs(math) do G.math[k] = v end
  for k, v in pairs(table) do G.table[k] = v end
  G.math.atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
  G.math.pow = G.math.pow or function(a, b) return a ^ b end
  G.table.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  G.wipe, G.tinsert, G.tremove = G.table.wipe, table.insert, table.remove
  G.strsplit = function(sep, s) local out = {} for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end return unpack(out) end
  G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
  G._G = G
  G.print = function(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end W.prints[#W.prints + 1] = table.concat(t, " ") end
  G.date = opts.date or function(f, t) return os.date(f, floor(t or W.now)) end
  G.time = function(t) if t then return os.time(t) end return floor(W.now) end
  G.GetServerTime = function() return floor(W.now) end
  G.GetTime = function() return W.now - 1797000000 end
  G.debugprofilestop = function() return W.clock() * 1000 end
  G.geterrorhandler = function() return function(e) W.errors[#W.errors + 1] = tostring(e) end end
  G.hooksecurefunc = function(t, name, fn)
    if type(t) == "string" then t, name, fn = G, t, name end
    local old = assert(t[name], "hooking a missing function: " .. tostring(name))
    t[name] = function(...)
      local r = { old(...) }
      fn(...)
      return unpack(r)
    end
  end
  G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
  G.UISpecialFrames, G.SlashCmdList, G.StaticPopupDialogs, G.SOUNDKIT = {}, {}, {}, { AUCTION_WINDOW_OPEN = 5274, IG_MAINMENU_OPTION_CHECKBOX_ON = 856, IG_CHARACTER_INFO_TAB = 841 }
  G.PlaySound = function() W.sounds = W.sounds + 1 end
  G.IsShiftKeyDown = function() return W.shift or false end
  G.IsAltKeyDown = function() return W.alt or false end
  G.IsControlKeyDown = function() return W.ctrl or false end
  G.IsModifiedClick = function(k) return k == "CHATLINK" and W.shift or false end
  G.GetCursorPosition = function() return unpack(W.cursor or { 0, 0 }) end
  G.GetCVar = function(k) return W.cvars[k] end
  G.SetCVar = function(k, v) W.cvars[k] = tostring(v) end
  G.GetMoney = function() return W.money or 1e6 end
  G.GetPhysicalScreenSize = function() return 1920, 1080 end
  G.GetLocale = function() return W.locale or "enUS" end
  G.NUM_BAG_SLOTS, G.NUM_REAGENTBAG_SLOTS, G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 4, 1, 5
  G.UnitName = function(u) return u == "player" and "Tester" or nil end
  G.UnitFullName = function() return "Tester", "Realm" end
  G.GetRealmName = function() return "Realm" end
  G.UnitFactionGroup = function(u) if u == "npc" then return not W.neutral and "Horde" or nil end return "Horde" end
  G.UnitExists = function(u) if u == "npc" then return W.npc or false end return u == "player" end
  G.GetCurrentRegion = function() return 1 end
  G.GetZoneText = function() return W.zone or "" end
  G.GetSubZoneText = function() return W.subzone or "" end
  G.GetMinimapZoneText = function() return W.subzone or W.zone or "" end
  G.ITEM_QUALITY_COLORS = {}
  for i, c in ipairs({ { .62, .62, .62 }, { 1, 1, 1 }, { .12, 1, 0 }, { 0, .44, .87 }, { .64, .21, .93 }, { 1, .5, 0 } }) do
    G.ITEM_QUALITY_COLORS[i - 1] = { r = c[1], g = c[2], b = c[3], hex = "|cffffffff" }
  end
  G.Enum = {}
  for k, v in pairs(W.api.enums) do G.Enum[k] = v end
  G.Enum.GameRule = { HardcoreRuleset = 10, PvPRuleset = 213, RPRuleset = 214 }
  G.PanelTemplates_SetTab = function(f, id) f.selectedTab = id for i, t in ipairs(f.Tabs or {}) do if i == id then G.PanelTemplates_SelectTab(t) else G.PanelTemplates_DeselectTab(t) end end end
  G.StaticPopup_Hide = function(n) W.popupsHidden = (W.popupsHidden or 0) + 1 assert(type(n) == "string") end
  for q, n in ipairs({ "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }) do G["ITEM_QUALITY" .. (q - 1) .. "_DESC"] = n end
  G.ERR_AUCTION_STARTED = "Auction created."

  -- items
  function W:AddItem(id, t) t.id = id t.quality = t.quality or 1 W.items[id] = t return t end
  -- suffix gear on Forever: the link carries a bonus ID, the auction house item key a different suffix ID
  function W:Link(id, suffix)
    local i = W.items[id]
    local bonus = suffix and suffix ~= 0 and W.suffixes[suffix]
    local name = i.name .. (bonus and (" " .. bonus.name) or "")
    return ("|cffffffff|Hitem:%d::::::::60:0:::%s|h[%s]|h|r"):format(id, bonus and ("1:" .. bonus.bonus .. "::::::") or ":::::::", name)
  end
  function W:ItemNameOf(x)
    local id = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
    local i = W.items[id]
    if not i then return nil end
    local b = type(x) == "string" and tonumber(x:match("item:%d+:[^|]-:1:(%d+)"))
    for _, s in pairs(W.suffixes) do if s.bonus == b then return i.name .. " " .. s.name end end
    return i.name
  end
  local function ItemOf(x) return W.items[type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)")) or tonumber(x) or -1] end
  local I = {}
  function I.GetItemInfo(x)
    local i = ItemOf(x)
    if not i or i.unloaded then return nil end
    return W:ItemNameOf(x), type(x) == "string" and x or W:Link(i.id), i.quality, i.level or 1, i.reqLevel or 0, "type", "subtype", i.stack or 1, i.equipLoc or "",
      i.icon or 134400, i.vendor or 0, i.class or 7, i.subclass or 0, 0, 0, nil, false
  end
  function I.GetItemInfoInstant(x) local i = ItemOf(x) if i then return i.id, "type", "subtype", i.equipLoc or "", i.icon or 134400, i.class or 7, i.subclass or 0 end end
  local CLASS = { [0] = "Consumable", "Container", "Weapon", nil, "Armor", "Reagent", "Projectile", "Tradeskill", nil, "Recipe", nil, "Quiver", "Quest", nil, nil, "Miscellaneous" }
  function I.GetItemClassInfo(c) return CLASS[c] end
  function I.GetItemSubClassInfo(c, s) return CLASS[c] and s < 8 and CLASS[c] .. " type " .. s or "" end
  function I.GetItemIconByID(x) local i = ItemOf(x) return i and (i.icon or 134400) end
  function I.GetItemQualityByID(x) local i = ItemOf(x) return i and i.quality end
  function I.GetItemNameByID(x) local i = ItemOf(x) if i and not i.unloaded then return W:ItemNameOf(x) end end
  function I.RequestLoadItemDataByID(x)
    local i = ItemOf(x)
    if i and i.unloaded and not i.never then W:After(0.3, function() i.unloaded = nil W:Fire("GET_ITEM_INFO_RECEIVED", i.id, true) end) end
  end
  local function Slot(loc) return loc and W.bags[loc.bagID] and W.bags[loc.bagID][loc.slotIndex] end
  function I.GetItemLink(loc) local s = Slot(loc) return s and W:Link(s.id, s.suffix) end
  function I.GetItemID(loc) local s = Slot(loc) return s and s.id end
  function I.GetStackCount(loc) local s = Slot(loc) return s and s.count or 0 end
  function I.DoesItemExist(loc) return Slot(loc) ~= nil end
  function I.IsBound(loc) local s = Slot(loc) return s and s.bound or false end
  for name in pairs(I) do assert(W.api.spaces.C_Item[name], "mock has C_Item." .. name .. ", Forever doesn't") end
  G.C_Item = I
  G.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot)
    return { bagID = bag, slotIndex = slot, IsValid = function(l) return Slot(l) ~= nil end, GetBagAndSlot = function(l) return l.bagID, l.slotIndex end }
  end }
  G.C_Container = {
    GetContainerNumSlots = function(b) return W.bags[b] and (W.bags[b].size or 16) or 0 end,
    GetContainerItemInfo = function(b, s)
      local o = W.bags[b] and W.bags[b][s]
      if o then return { itemID = o.id, stackCount = o.count, isBound = o.bound or false, isLocked = false, hyperlink = W:Link(o.id, o.suffix), quality = W.items[o.id].quality,
        iconFileID = 134400, hasNoValue = (W.items[o.id].vendor or 0) == 0, itemName = W:ItemNameOf(W:Link(o.id, o.suffix)) } end
    end,
    GetContainerItemLink = function(b, s) local o = W.bags[b] and W.bags[b][s] return o and W:Link(o.id, o.suffix) end,
  }
  G.C_Map = {
    GetBestMapForUnit = function() return W.mapID end,
    GetAreaInfo = function(id) return (W.areas or {})[id] or ("Area" .. id) end,
  }
  G.C_GameRules = { IsGameRuleActive = function(r) return W.rules and W.rules[r] or false end }
  G.C_AddOns = { IsAddOnLoaded = function(n) return n == "Auctionator" and G.Auctionator ~= nil or n == "ForeverHours" end, GetAddOnMetadata = function() return W.version end }

  -- time
  function W:After(d, fn) W.timers[#W.timers + 1] = { at = W.now + d, fn = fn, frame = W.frames } end
  G.C_Timer = {
    After = function(d, fn) assert(type(d) == "number" and type(fn) == "function", "C_Timer.After(seconds, function)") W:After(d, fn) end,
    NewTicker = function(d, fn, n)
      local t = { cancelled = false }
      function t:Cancel() self.cancelled = true end
      function t:IsCancelled() return self.cancelled end
      local left = n
      local function tick()
        if t.cancelled then return end
        fn(t)
        if left then left = left - 1 if left <= 0 then return end end
        W:After(d, tick)
      end
      W:After(d, tick)
      return t
    end,
    NewTimer = function(d, fn) local t = {} function t:Cancel() self.cancelled = true end W:After(d, function() if not t.cancelled then fn(t) end end) return t end,
  }

  local function Guard(fn, ...)
    local args, n = { ... }, select("#", ...)
    local ok, err = xpcall(function() return fn(unpack(args, 1, n)) end, function(e) return debug.traceback(tostring(e), 2) end)
    if not ok then W.errors[#W.errors + 1] = err end
  end

  function W:Fire(event, ...)
    assert(W.api.events[event], "no such event " .. event)
    local list = {}
    for i, f in ipairs(W.listeners[event] or {}) do list[i] = f end
    for _, f in ipairs(list) do
      local s = f.__scripts and f.__scripts.OnEvent
      if s then Guard(s, f, event, ...) end
    end
  end

  -- Runs the game for some seconds, one frame at a time, recording how long each frame's Lua took.
  function W:Advance(seconds, dt)
    dt = dt or 1 / 60
    local stop = W.now + seconds
    while W.now < stop - 1e-6 do
      W.now = W.now + dt
      W.frames = W.frames + 1
      local due, rest = {}, {}
      for _, t in ipairs(W.timers) do
        if t.at <= W.now + 1e-9 and t.frame < W.frames then due[#due + 1] = t else rest[#rest + 1] = t end
      end
      W.timers = rest
      table.sort(due, function(a, b) return a.at < b.at end)
      local t0 = W.clock()
      for _, t in ipairs(due) do Guard(t.fn) end
      for f in pairs(W.updaters) do
        if f:IsVisible() and f.__scripts.OnUpdate then Guard(f.__scripts.OnUpdate, f, dt) end
      end
      if W.profiling then W.frameCost[#W.frameCost + 1] = (W.clock() - t0) * 1000 end
    end
  end

  -- A real mouse click or key press: the only time restricted calls work.
  function W:Hardware(fn, ...)
    W.hardware, W.clickCalls = true, 0
    Guard(fn, ...)
    W.hardware, W.clickCalls = false, 0
  end
  function W:Click(f, button)
    assert(f, "clicking nothing")
    assert(f:IsVisible(), "clicking something that isn't on screen")
    if not f:IsEnabled() then return false end
    W:Hardware(function() f:Click(button) end)
    return true
  end
  function W:Type(box, text)
    box:SetFocus()
    box.__text = text
    W:RunScript(box, "OnTextChanged", true)
  end

  BuildWidgets(W)
  W.UIParent = W:NewWidget("Frame", "UIParent")
  -- The parts of Blizzard's templates that our pages touch. __art is only for tests/render.py.
  local function Label(f, size)
    f.Text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.Text.__fontSize = size
    f.Text:SetPoint("CENTER")
  end
  local TEMPLATES = {
    UIPanelButtonTemplate = function(f) Art(f, "button") Label(f, 12) f.Text:SetTextColor(1, 0.82, 0) end,
    InsetFrameTemplate = function(f) f:SetFrameLevel(f:GetParent():GetFrameLevel()) f.Bg = Art(f, "inset", "BACKGROUND", -5) end,
    DialogBorderOpaqueTemplate = function(f) f:SetFrameLevel(f:GetParent():GetFrameLevel()) f.Bg = Art(f, "dialog", "BACKGROUND", -5) end,
    InputBoxTemplate = function(f) Art(f, "input"):SetPoint("TOPLEFT", -5, 0) end,
    ColumnDisplayButtonShortTemplate = function(f) f:SetSize(10, 19) Art(f, "header") end,
    PanelTabButtonTemplate = function(f)
      f:SetSize(10, 32)
      f:SetFrameLevel(f:GetFrameLevel() + 4)
      f.__tabArt = Art(f, "tab")
      f.LeftActive = f.__tabArt
      Label(f, 10) f.Text:SetTextColor(1, 0.82, 0)
      local p = f:GetParent()
      p.Tabs = p.Tabs or {}
      table.insert(p.Tabs, f)   -- as the template's parentArray does
    end,
  }
  G.CreateFrame = function(kind, name, parent, template)
    local f = W:NewWidget(kind == "DropdownButton" and "Button" or kind, name, parent)
    if template then
      f.__template = template
      if TEMPLATES[template] then
        assert(W.api.templates[template], "Forever has no template " .. template)
        TEMPLATES[template](f)
      else assert(template == "UIPanelCloseButton", "the test client doesn't know the template " .. template) end
    end
    if template == "UIPanelCloseButton" then
      f:SetSize(24, 24)
      f:SetScript("OnClick", function(b) b:GetParent():Hide() end)
    end
    return f
  end
  G.GameTooltip = W:NewWidget("GameTooltip", "GameTooltip", W.UIParent)
  G.GameTooltip.__shown = false
  local cluster = W:NewWidget("Frame", "MinimapCluster", W.UIParent)
  cluster:SetSize(256, 256) cluster:SetPoint("TOPRIGHT")
  W.Minimap = W:NewWidget("Minimap", "Minimap", cluster)
  W.Minimap:SetSize(198, 198) W.Minimap:SetPoint("CENTER", cluster, "TOP", 10, -143)
  G.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) W.tooltipPost = function(...) Guard(fn, ...) end end }
  G.PanelTemplates_GetSelectedTab = function(f) return f.selectedTab end
  G.PanelTemplates_SetNumTabs = function(f, n) f.numTabs = n end
  G.PanelTemplates_SelectTab = function(t) t.selected = true t:Disable() if t.Text then t.Text:SetTextColor(1, 1, 1) end if t.__tabArt then t.__tabArt.__art = "tab on" end end
  G.PanelTemplates_DeselectTab = function(t) t.selected = false t:Enable() if t.Text then t.Text:SetTextColor(1, 0.82, 0) end if t.__tabArt then t.__tabArt.__art = "tab" end end
  G.PanelTemplates_TabResize = function(t, padding, _, least) t:SetWidth(math.max(least or 0, t.Text:GetStringWidth() + 20 + (padding or 0))) end
  G.ChatEdit_InsertLink = function(l) W.chatLink = l return true end
  BuildAuctionHouse(W)
  BuildCrafting(W)

  function W:TocFiles(dir)
    local files = {}
    for line in io.lines(dir .. "ForeverHours.toc") do
      line = line:gsub("\r", ""):gsub("%s+$", "")
      if line ~= "" and not line:find("^#") then files[#files + 1] = (line:gsub("\\", "/")) end
    end
    return files
  end
  function W:LoadAddon(dir)
    local ns = {}
    W.ns = ns
    for _, f in ipairs(W:TocFiles(dir)) do LoadIn(dir .. f, G)("ForeverHours", ns) end
    return ns
  end
  function W:Login(saved)
    if saved ~= nil then G.ForeverHoursDB = saved end
    W:Fire("ADDON_LOADED", "ForeverHours")
    W:Fire("PLAYER_LOGIN")
  end
  function W:OpenAH(neutral)
    W.neutral, W.npc, W.ah.open = neutral or false, true, true
    if W.lateFrame and not G.AuctionHouseFrame then   -- Blizzard's window loads after our event
      W:Fire("AUCTION_HOUSE_SHOW")
      BuildAHFrame(W)
      G.AuctionHouseFrame:Show()
      return
    end
    if not G.AuctionHouseFrame then BuildAHFrame(W) end
    G.AuctionHouseFrame:Show()
    W:Fire("AUCTION_HOUSE_SHOW")
  end
  function W:CloseAH()
    if not W.ah.open then return end
    W.ah.open, W.ah.replicate, W.npc = false, nil, false
    G.AuctionHouseFrame:Hide()
    W:Fire("AUCTION_HOUSE_CLOSED")
  end
  function W:Logout() W:Fire("PLAYER_LOGOUT") return G.ForeverHoursDB end
  function W:Slash(text) W:Hardware(function() G.SlashCmdList.FOREVERHOURS(text) end) end
  function W:Check()
    if #W.errors > 0 then error("addon error: " .. W.errors[1], 2) end
    if #W.violations > 0 then error("rule broken: " .. W.violations[1], 2) end
  end

  -- every visible region and frame, in drawing order: used to draw pictures of the UI
  function W:DrawList(root)
    local out = {}
    local function walk(f, alpha)
      if not f.__shown then return end
      alpha = alpha * (f.__alpha or 1)
      if f.__type == "EditBox" and f.__text ~= "" then   -- what's typed in it
        local l, b, r, t = W:Rect(f)
        if l then
          out[#out + 1] = { f = f, l = l + 6, b = b, r = r - 6, t = t, alpha = alpha, serial = f.__serial,
            order = STRATA[f:GetFrameStrata()] * 1e8 + f:GetFrameLevel() * 1e5 + 4e3 }
        end
      end
      if f.__children then
        for _, c in ipairs(f.__children) do walk(c, alpha) end
      elseif f.__layer ~= "HIGHLIGHT" then
        local l, b, r, t = W:Rect(f)
        if l then
          local p = f.__parent
          out[#out + 1] = { f = f, l = l, b = b, r = r, t = t, alpha = alpha,
            order = STRATA[p:GetFrameStrata()] * 1e8 + p:GetFrameLevel() * 1e5 + LAYER[f.__layer] * 1e3 + (f.__sub or 0) * 10, serial = f.__serial }
        end
      end
    end
    walk(root or W.UIParent, 1)
    table.sort(out, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.serial < b.serial end)
    return out
  end
  return W
end

return Mock
