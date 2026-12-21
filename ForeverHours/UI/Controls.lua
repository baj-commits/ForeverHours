-- ForeverHours: buttons, inputs, menus, tables and charts. Created by Baj.
-- All colours and sizes come from Theme.lua. Nothing here knows about auctions.
-- They have the addon's own look, except inside a frame with .native set: there they look like Blizzard's
-- (see Native.lua). What's made inside a native frame is native too.
local _, ns = ...

local T = ns.Theme
local floor, max, min = math.floor, math.max, math.min
local K = {}
ns.UI = K

-------------------------------------------------------------------- basics
function K.New(kind, parent, template)
  local f = CreateFrame(kind, nil, parent, template)
  f.native = parent.native
  return f
end

function K.Tex(parent, layer, color, alpha)
  local t = parent:CreateTexture(nil, layer)
  t.native = parent.native
  local r, g, b = T.RGB(color, t.native)
  t:SetColorTexture(r, g, b, alpha or 1)
  return t
end

function K.Paint(tex, color, alpha)
  local r, g, b = T.RGB(color, tex.native)
  tex:SetColorTexture(r, g, b, alpha or 1)
end

function K.Font(parent, size, color, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  fs.native = parent.native
  fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", T.size[size or "normal"], "")
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(0, 0, 0, T.shadow)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetTextColor(T.RGB(color or "text", fs.native))
  return fs
end

function K.TextColor(fs, color) fs:SetTextColor(T.RGB(color, fs.native)) end

-- One line of text that ends in "..." when it doesn't fit.
function K.Line(parent, size, color, justify)
  local fs = K.Font(parent, size, color, justify)
  fs:SetWordWrap(false)
  return fs
end

-- Show the first of these texts that fits on the line; the last one if none does. Returns which one.
function K.Fit(fs, ...)
  local width, n = fs:GetWidth(), select("#", ...)
  for i = 1, n do
    fs:SetText((select(i, ...)))
    if width <= 0 or fs:GetUnboundedStringWidth() <= width then return i end
  end
  return n
end

-- Borders exactly one screen pixel thick, whatever the UI scale.
local borders = setmetatable({}, { __mode = "k" })
local function PixelOf(frame)
  local _, h = 0, nil
  if GetPhysicalScreenSize then _, h = GetPhysicalScreenSize() end
  local scale = frame:GetEffectiveScale()
  if not h or h <= 0 or not scale or scale <= 0 then return 1 end
  return 768 / h / scale
end
K.PixelOf = PixelOf

local function SizeBorder(frame, b)
  local px = PixelOf(frame)
  b.top:SetHeight(px) b.bottom:SetHeight(px) b.left:SetWidth(px) b.right:SetWidth(px)
end

function K.Border(frame, color)
  local b = {}
  for _, side in ipairs({ "top", "bottom", "left", "right" }) do b[side] = K.Tex(frame, "BORDER", color or "border") end
  b.top:SetPoint("TOPLEFT") b.top:SetPoint("TOPRIGHT")
  b.bottom:SetPoint("BOTTOMLEFT") b.bottom:SetPoint("BOTTOMRIGHT")
  b.left:SetPoint("TOPLEFT") b.left:SetPoint("BOTTOMLEFT")
  b.right:SetPoint("TOPRIGHT") b.right:SetPoint("BOTTOMRIGHT")
  function b:Color(c) for _, side in ipairs({ "top", "bottom", "left", "right" }) do K.Paint(self[side], c) end end
  borders[frame] = b
  SizeBorder(frame, b)
  return b
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("UI_SCALE_CHANGED")
watcher:RegisterEvent("DISPLAY_SIZE_CHANGED")
local function ResizeBorders() for frame, b in pairs(borders) do SizeBorder(frame, b) end end
watcher:SetScript("OnEvent", ResizeBorders)
K.ResizeBorders = ResizeBorders

-- A filled box with a border. look: see Native.lua. native = in Blizzard's look although the parent isn't ours.
function K.Box(parent, color, look, native)
  local f = K.New("Frame", parent)
  if native then f.native = true end
  if f.native then K.Native.Box(f, color or "panel", look) return f end
  f.bg = K.Tex(f, "BACKGROUND", color or "panel")
  f.bg:SetAllPoints()
  f.border = K.Border(f)
  return f
end

-- Tooltip lines in our text colour (the game's own default is yellow).
function K.TipLine(tooltip, text, wrap)
  local r, g, b = T.RGB("text")
  tooltip:AddLine(text, r, g, b, wrap)
end
function K.TipPair(tooltip, left, right)
  local r, g, b = T.RGB("text")
  tooltip:AddDoubleLine(left, right, r, g, b, r, g, b)
end

-- A tooltip with a title and lines, shown while the mouse is over a control. text may be a function.
-- fill(tooltip) can add lines of its own.
function K.Tip(frame, title, text, fill)
  frame:HookScript("OnEnter", function(self)
    local body = type(text) == "function" and text() or text
    if type(title) ~= "string" and not body and not fill then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if type(title) == "string" then GameTooltip:SetText(T.Color("text", title)) end
    if body then
      local r, g, b = T.RGB("muted")
      GameTooltip:AddLine(body, r, g, b, true)
    end
    if fill then fill(GameTooltip) end
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-------------------------------------------------------------------- buttons
-- kind: nil = quiet, "main" = filled cyan (one per screen), "danger" = red, "bare" = text only
function K.Button(parent, width, text, kind)
  if parent.native then return K.Native.Button(parent, width, text, kind) end
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, T.space.button)
  b.bg = K.Tex(b, "BACKGROUND", "panel")
  b.bg:SetAllPoints()
  b.border = K.Border(b)
  b.hl = K.Tex(b, "HIGHLIGHT", "accent", 0.12)
  b.hl:SetAllPoints()
  b.label = K.Line(b, "normal", "text", "CENTER")
  b.label:SetPoint("LEFT", 6, 0)
  b.label:SetPoint("RIGHT", -6, 0)
  function b:SetText(t)
    self.said = t
    if self.kind == "main" or self.kind == "danger" then t = T.Plain(t) end   -- coloured coins can't be read on a bright button
    if self.shows ~= t then self.shows = t self.label:SetText(t) end
  end
  function b:GetText() return self.said end
  function b:Look()
    local on, k = self:IsEnabled(), self.kind
    self.border:Color((k == "main" or k == "danger") and on and (k == "main" and "accent" or "danger") or "border")
    if k == "bare" then K.Paint(self.bg, "panel", 0)
    elseif on and k == "main" then K.Paint(self.bg, "accent")
    elseif on and k == "danger" then K.Paint(self.bg, "danger")
    else K.Paint(self.bg, on and "hover" or "panel") end
    K.TextColor(self.label, not on and "faint" or (k == "main" or k == "danger") and "onAccent" or "text")
  end
  function b:SetKind(k) if self.kind ~= k then self.kind = k self:SetText(self.said) self:Look() end end
  b:SetScript("OnEnable", b.Look)
  b:SetScript("OnDisable", b.Look)
  b.kind = kind
  b:SetText(text or "")
  b:Look()
  return b
end

-- A row of tabs. tabs = { { key, label }, ... }; choose(key) is called on a click.
function K.Tabs(parent, defs, choose)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetHeight(T.space.tab)
  bar.buttons = {}
  for _, d in ipairs(defs) do
    local b = CreateFrame("Button", nil, bar)
    b.text = K.Line(b, "title", "muted", "CENTER")
    b.text:SetPoint("CENTER")
    b.text:SetText(d[2])
    b:SetSize(floor(b.text:GetStringWidth()) + 26, T.space.tab)
    b.line = K.Tex(b, "ARTWORK", "accent")
    b.line:SetHeight(2)
    b.line:SetPoint("BOTTOMLEFT", 8, 0)
    b.line:SetPoint("BOTTOMRIGHT", -8, 0)
    b.hl = K.Tex(b, "HIGHLIGHT", "text", 0.05)
    b.hl:SetAllPoints()
    b:SetScript("OnClick", function() choose(d[1]) end)
    bar.buttons[d[1]] = b
  end
  -- show only some of them, closed up; pick = the selected one
  function bar:Update(pick, hidden)
    local x = 0
    for _, d in ipairs(defs) do
      local b = self.buttons[d[1]]
      local show = not (hidden and hidden[d[1]])
      b:SetShown(show)
      if show then
        b:ClearAllPoints()
        b:SetPoint("LEFT", x, 0)
        x = x + b:GetWidth() + 2
      end
      b.line:SetShown(d[1] == pick)
      K.TextColor(b.text, d[1] == pick and "text" or "muted")
    end
    self:SetWidth(max(1, x))
  end
  bar:Update()
  return bar
end

-------------------------------------------------------------------- text fields
function K.Input(parent, width, hint)
  local e = K.New("EditBox", parent, parent.native and "InputBoxTemplate" or nil)
  e:SetSize(width, T.space.input)
  e:SetAutoFocus(false)
  e:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", T.size.normal, "")
  e:SetTextColor(T.RGB("text", e.native))
  local inset = e.native and 2 or 6   -- Blizzard's border starts 5 pixels to the left of the box
  e:SetTextInsets(inset, 6, 0, 0)
  e:SetMaxLetters(100)
  if not e.native then
    e.bg = K.Tex(e, "BACKGROUND", "input")
    e.bg:SetAllPoints()
    e.border = K.Border(e)
  end
  e.hint = K.Line(e, "normal", "muted")
  e.hint:SetPoint("LEFT", inset, 0)
  e.hint:SetPoint("RIGHT", -6, 0)
  e.hint:SetText(hint or "")
  local function Hint(self) self.hint:SetShown((self:GetText() or "") == "") end
  e:SetScript("OnEditFocusGained", function(self) if self.border then self.border:Color("accent") end self:HighlightText() end)
  e:SetScript("OnEditFocusLost", function(self)
    if self.border then self.border:Color("border") end
    self:HighlightText(0, 0)
    if self.OnDone then self:OnDone() end
  end)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() if self.OnEnter then self:OnEnter() end end)
  e:SetScript("OnTabPressed", function(self) if self.nextInput then self.nextInput:SetFocus() end end)
  e:SetScript("OnTextChanged", function(self, byPlayer) Hint(self) if byPlayer and self.OnEdit then self:OnEdit() end end)
  function e:Set(text) self:SetText(text or "") Hint(self) end
  Hint(e)
  return e
end

-- Whole numbers only. :Get() returns a number or nil.
function K.Number(parent, width, hint)
  local e = K.Input(parent, width, hint)
  e:SetNumeric(true)
  e:SetMaxLetters(7)
  function e:Get() return tonumber(self:GetText()) end
  return e
end

-- Gold, silver and copper boxes. :Get() returns copper, :Set(copper) fills them, OnEdit is called on typing.
function K.MoneyInput(parent)
  local f = K.New("Frame", parent)
  local gap = f.native and 26 or 14
  f:SetSize(140 + 3 * gap, T.space.input)
  local x, previous = 0, nil
  f.boxes = {}
  for i, c in ipairs({ { "gold", 70, 7, "g" }, { "silver", 38, 2, "s" }, { "copper", 38, 2, "c" } }) do
    local e = K.Number(f, c[2])
    e:SetMaxLetters(c[3])
    e:SetPoint("LEFT", x, 0)
    e.unit = K.Font(e, "normal", c[1])
    e.unit:SetPoint("LEFT", e, "RIGHT", 3, 0)
    e.unit:SetText(f.native and ns.CoinIcon(c[1]) or c[4])
    e.OnEdit = function() if f.OnEdit then f:OnEdit() end end
    e.OnEnter = function() if f.OnEnter then f:OnEnter() end end
    if previous then previous.nextInput = e end
    previous, x, f.boxes[i] = e, x + c[2] + gap, e
  end
  previous.nextInput = f.boxes[1]
  function f:Get()
    local b = self.boxes
    return (b[1]:Get() or 0) * 10000 + (b[2]:Get() or 0) * 100 + (self.noCopper and 0 or b[3]:Get() or 0)
  end
  function f:Set(copper)
    local b = self.boxes
    if not copper then for i = 1, 3 do b[i]:Set("") end return end
    b[1]:Set(tostring(floor(copper / 10000)))
    b[2]:Set(tostring(floor(copper / 100) % 100))
    b[3]:Set(tostring(copper % 100))
  end
  function f:SetCopperShown(on) self.noCopper = not on self.boxes[3]:SetShown(on) end
  return f
end

function K.Check(parent, text, get, set)
  local b = K.New("Button", parent)
  b:SetHeight(18)
  if b.native then b.box, b.mark = K.Native.CheckBox(b)
  else
    b.box = K.Box(b, "input")
    b.box:SetSize(14, 14)
    b.mark = K.Tex(b.box, "ARTWORK", "accent")
    b.mark:SetPoint("TOPLEFT", 3, -3)
    b.mark:SetPoint("BOTTOMRIGHT", -3, 3)
  end
  b.box:SetPoint("LEFT")
  b.label = K.Line(b, "normal", "text")
  b.label:SetPoint("LEFT", b.box, "RIGHT", b.native and 1 or 7, 0)
  b.label:SetText(text)
  b:SetWidth(floor(b.label:GetStringWidth() + 0.99) + 23)
  function b:Update() self.mark:SetShown(get() and true or false) end
  b:SetScript("OnClick", function(self) set(not get()) self:Update() end)
  b:SetScript("OnEnter", function(self) self.box.border:Color("accent") end)
  b:SetScript("OnLeave", function(self) self.box.border:Color("border") end)
  b:Update()
  return b
end

-------------------------------------------------------------------- menus
-- items = { { text = , checked = , onClick = , title = true, keep = true (stay open) }, ... }
local menus = {}   -- one in each look
function K.CloseMenu() for _, menu in pairs(menus) do menu:Hide() menu.owner = nil end end

function K.Menu(owner, items, width)
  local look = owner.native and "native" or "ours"
  local menu = menus[look]
  if menu and menu:IsShown() and menu.owner == owner then K.CloseMenu() return end
  K.CloseMenu()
  if not menu then
    if owner.native then
      menu = CreateFrame("Frame", nil, UIParent)
      menu.native = true
      K.Native.MenuLook(menu)
    else menu = K.Box(UIParent, "panel") end
    menus[look] = menu
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    menu:EnableMouseWheel(true)
    menu:SetClampedToScreen(true)
    -- a click anywhere else closes it
    local away = CreateFrame("Button", nil, menu)
    away:SetFrameStrata("FULLSCREEN")
    away:SetAllPoints(UIParent)
    away:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    away:SetScript("OnClick", K.CloseMenu)
    menu.rows, menu.away = {}, away
    menu:SetScript("OnMouseWheel", function(self, delta) self.top = max(0, min(#self.items - 16, self.top - delta * 3)) self:Fill() end)
    function menu:Fill()
      local n = min(16, #self.items)
      for i = 1, max(n, #self.rows) do
        local r, it = self.rows[i], self.items[self.top + i]
        if i > n then r:Hide()
        else
          if not r then
            r = K.New("Button", self)
            r:SetHeight(20)
            r:SetPoint("TOPLEFT", 1, -(i - 1) * 20 - 4)
            r:SetPoint("TOPRIGHT", -1, -(i - 1) * 20 - 4)
            r.hl = K.Tex(r, "HIGHLIGHT", "accent", 0.15)
            r.hl:SetAllPoints()
            if r.native then r.dot = K.Native.MenuDot(r)
            else r.dot = K.Tex(r, "ARTWORK", "accent") r.dot:SetSize(6, 6) end
            r.dot:SetPoint("CENTER", r, "LEFT", 11, 0)
            r.text = K.Line(r, "normal", "text")
            r.text:SetPoint("LEFT", 20, 0)
            r.text:SetPoint("RIGHT", -8, 0)
            r:SetScript("OnClick", function(row)
              local item = row.item
              if item.title or not item.onClick then return end
              if not item.keep then K.CloseMenu() end
              item.onClick()
              if item.keep and self:IsShown() then self:Fill() end
            end)
            self.rows[i] = r
          end
          r.item = it
          r.text:SetText(it.text)
          K.TextColor(r.text, it.title and "label" or "text")
          r.dot:SetShown(type(it.checked) == "function" and it.checked() or it.checked == true)
          r:Show()
        end
      end
      self:SetHeight(n * 20 + 8)
    end
  end
  menu.items, menu.top, menu.owner = items, 0, owner
  for i, it in ipairs(items) do   -- start where the current choice can be seen
    if it.checked == true and i > 16 then menu.top = min(i - 8, #items - 16) break end
  end
  menu:SetWidth(width or max(140, owner:GetWidth()))
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
  menu:Show()
  menu:Fill()
end

-- choices = function returning { { value, text }, ... }
function K.Dropdown(parent, width, choices, get, set)
  local b
  if parent.native then b = K.Native.DropButton(parent, width)
  else
    b = K.Button(parent, width, "")
    b.label:SetJustifyH("LEFT")
    b.label:SetPoint("RIGHT", -18, 0)
    b.arrow = K.Font(b, "small", "muted")
    b.arrow:SetPoint("RIGHT", -7, 0)
    b.arrow:SetText("v")
  end
  function b:Update()
    local now, text = get(), nil
    for _, c in ipairs(choices()) do if c[1] == now then text = c[2] end end
    self:SetText(text or "-")
  end
  b:SetScript("OnClick", function(self)
    local items, now = {}, get()
    for i, c in ipairs(choices()) do
      items[i] = { text = c[2], checked = c[1] == now, onClick = function() set(c[1]) self:Update() end }
    end
    K.Menu(self, items)
  end)
  b:Update()
  return b
end

-------------------------------------------------------------------- scrollbar
-- Next to anything with .total, .visible, .offset and :ScrollTo(offset).
function K.Scrollbar(parent, view)
  local bar = K.New("Button", parent)
  if bar.native then K.Native.Scrollbar(bar)
  else
    bar:SetWidth(T.space.scroll)
    bar.track = K.Tex(bar, "BACKGROUND", "input")
    bar.track:SetAllPoints()
    bar.thumb = K.Tex(bar, "ARTWORK", "border")
    bar.thumb:SetWidth(T.space.scroll)
  end
  local function Held(on)
    if not bar.native then K.Paint(bar.thumb, on and "accent" or "border") end
  end
  local function Drag()
    local _, y = GetCursorPosition()
    local top, h = bar:GetTop(), bar:GetHeight()
    local th = bar.thumb:GetHeight()
    local at = (top - y / bar:GetEffectiveScale() - th / 2) / max(1, h - th)
    view:ScrollTo(floor(max(0, min(1, at)) * max(0, view.total - view.visible) + 0.5))
  end
  bar:RegisterForClicks("LeftButtonUp")
  bar:SetScript("OnMouseDown", function(self) Held(true) self:SetScript("OnUpdate", Drag) end)
  bar:SetScript("OnMouseUp", function(self) Held(false) self:SetScript("OnUpdate", nil) end)
  bar:SetScript("OnHide", function(self) Held(false) self:SetScript("OnUpdate", nil) end)
  function bar:Update()
    local more = view.total - view.visible
    self:SetShown(more > 0)
    if more <= 0 then return end
    local h = self:GetHeight()
    local th = max(20, h * view.visible / view.total)
    self.thumb:SetHeight(th)
    self.thumb:ClearAllPoints()
    self.thumb:SetPoint("TOP", 0, -(h - th) * view.offset / more)
  end
  return bar
end

-------------------------------------------------------------------- tables
-- opts = {
--   id       name its column choices are saved under (ForeverHoursDB.columns[id])
--   columns  { { key, title, width (or flex = true), justify, text = function(row), sort = function(row),
--              item = function(row) -> icon, r, g, b, off = hidden at first, fixed = can't be hidden, tip }, ... }
--   click, enter = function(row, frame, button)     selected = function(row) -> true
--   row      height of a row
--   empty    text when there is nothing to show (or a function)
-- }
-- Click a header to sort, again to turn it around, a third time for the list's own order. Right-click a
-- header to choose columns. Both are remembered.
function K.Table(parent, opts)
  local t = K.New("Frame", parent)
  local N = t.native and K.Native or nil
  -- TOP: where the first row starts. SIDE, SCROLL: room left of the rows, and for the scrollbar on the right
  local HEAD, ROW = N and N.HEAD or T.space.header, opts.row or N and N.ROW or T.space.row
  local TOP, SIDE, SCROLL = N and N.TOP or HEAD, N and N.SIDE or 1, N and N.SCROLL or T.space.scroll + 2
  t.rows, t.offset, t.total, t.visible, t.lines, t.heads = {}, 0, 0, 0, {}, {}
  if N then N.TableLook(t)
  else
    t.bg = K.Tex(t, "BACKGROUND", "input")
    t.bg:SetAllPoints()
    t.border = K.Border(t)
    t.head = K.Tex(t, "BORDER", "panel")
    t.head:SetPoint("TOPLEFT") t.head:SetPoint("TOPRIGHT") t.head:SetHeight(HEAD)
  end
  t.empty = K.Font(t, "normal", "muted", "CENTER")
  t.empty:SetPoint("TOPLEFT", 24, -HEAD - 24)
  t.empty:SetPoint("TOPRIGHT", -24, -HEAD - 24)
  t.empty:SetSpacing(4)

  local function Saved()
    local all = ForeverHoursDB.columns
    all[opts.id] = all[opts.id] or { hidden = {} }
    all[opts.id].hidden = all[opts.id].hidden or {}
    return all[opts.id]
  end
  local function Hidden(c)
    if c.fixed then return false end
    local h = Saved().hidden[c.key]
    if h == nil then return c.off or false end
    return h
  end

  local function Sort()
    local s = Saved()
    local col
    for _, c in ipairs(opts.columns) do if c.key == s.sort then col = c end end
    if not col or not col.sort then t.sorted = t.rows return end
    local at, list = {}, {}
    for i, r in ipairs(t.rows) do list[i] = r at[r] = { v = col.sort(r), i = i } end
    local desc = s.desc
    table.sort(list, function(a, b)
      local x, y = at[a], at[b]
      if x.v ~= y.v then
        if x.v == nil then return false elseif y.v == nil then return true end   -- unknown ones last either way
        if desc then return x.v > y.v end
        return x.v < y.v
      end
      return x.i < y.i
    end)
    t.sorted = list
  end

  local function ColumnMenu(owner)
    local items = { { text = "Columns", title = true } }
    for _, c in ipairs(opts.columns) do
      if not c.fixed then
        items[#items + 1] = { text = c.title, keep = true, checked = function() return not Hidden(c) end,
          onClick = function() Saved().hidden[c.key] = not Hidden(c) t:Layout() end }
      end
    end
    K.Menu(owner, items, 170)
  end

  local function Head(c)
    local h = N and N.Header(t) or K.New("Button", t)
    h:SetHeight(HEAD)
    h:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    h.text = K.Line(h, "small", N and "text" or "muted", c.justify)
    h.text:SetPoint("LEFT", 4, 0) h.text:SetPoint("RIGHT", -4, 0)
    if not N then
      h.hl = K.Tex(h, "HIGHLIGHT", "text", 0.06)
      h.hl:SetAllPoints()
    end
    h:SetScript("OnClick", function(_, button)
      if button == "RightButton" then ColumnMenu(h) return end
      if not c.sort then return end
      local s = Saved()
      local first = c.descFirst or false
      if s.sort ~= c.key then s.sort, s.desc = c.key, first
      elseif s.desc == first then s.desc = not first
      else s.sort, s.desc = nil, nil end
      Sort()
      t:Layout()
    end)
    K.Tip(h, c.title, (c.tip and c.tip .. "\n" or "") .. "Click to sort. Right-click to choose columns.")
    t.heads[c.key] = h
    return h
  end

  local function Line(i)
    local f = K.New("Button", t)
    f:SetHeight(ROW)
    f:SetPoint("TOPLEFT", SIDE, -TOP - (i - 1) * ROW)
    f:SetPoint("TOPRIGHT", -SCROLL, -TOP - (i - 1) * ROW)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if N then N.RowLook(f)
    else
      f.bg = K.Tex(f, "BACKGROUND", i % 2 == 0 and "stripe" or "input")
      f.bg:SetAllPoints()
      f.hl = K.Tex(f, "HIGHLIGHT", "accent", 0.08)
      f.hl:SetAllPoints()
    end
    f.cells = {}
    f:SetScript("OnClick", function(self, button) if self.row and opts.click then opts.click(self.row, self, button) end end)
    f:SetScript("OnEnter", function(self) if self.row and opts.enter then opts.enter(self.row, self) end end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    t.lines[i] = f
    return f
  end

  local function Cell(f, c)
    local cell = { text = K.Line(f, "normal", "text", c.justify) }
    if c.item then
      cell.icon = f:CreateTexture(nil, "ARTWORK")
      cell.icon:SetSize(ROW - 6, ROW - 6)
      cell.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    end
    f.cells[c.key] = cell
    return cell
  end

  function t:Paint()
    local list = self.sorted or self.rows
    self.total = #list
    self.offset = max(0, min(self.offset, self.total - self.visible))
    for i = 1, max(self.visible, #self.lines) do
      local f = self.lines[i]
      local row = i <= self.visible and list[self.offset + i] or nil
      if row and not f then f = Line(i) self:LayoutLine(f) end
      if f then
        f.row = row
        f:SetShown(row ~= nil)
        if row then
          local chosen, even = opts.selected and opts.selected(row) or false, (self.offset + i) % 2 == 0
          if N then N.PaintRow(f, not even, chosen) else K.Paint(f.bg, chosen and "selected" or even and "stripe" or "input") end
          for _, c in ipairs(self.shown) do
            local cell = f.cells[c.key]
            cell.text:SetText(c.text(row) or "")
            if c.item then
              local icon, r, g, b = c.item(row)
              cell.icon:SetTexture(icon)
              if r then cell.text:SetTextColor(r, g, b) else K.TextColor(cell.text, "text") end
            end
          end
        end
      end
    end
    local why = #list == 0 and (type(opts.empty) == "function" and opts.empty() or opts.empty)
    self.empty:SetShown(why and true or false)
    if why then self.empty:SetText(why) end
    self.bar:Update()
  end

  function t:LayoutLine(f)
    for key, cell in pairs(f.cells) do if not self.at[key] then cell.text:Hide() if cell.icon then cell.icon:Hide() end end end
    for _, c in ipairs(self.shown) do
      local cell = f.cells[c.key] or Cell(f, c)
      local x, w = self.at[c.key], self.wide[c.key]
      cell.text:ClearAllPoints()
      if cell.icon then
        cell.icon:ClearAllPoints()
        cell.icon:SetPoint("LEFT", x + 4, 0)
        cell.icon:Show()
        x, w = x + ROW - 2, w - ROW + 2
      end
      cell.text:SetPoint("LEFT", x + 4, 0)
      cell.text:SetWidth(max(1, w - 8))
      cell.text:Show()
    end
  end

  function t:Layout()
    local s = Saved()
    self.shown, self.at, self.wide = {}, {}, {}
    local fixed, flex = 0, 0
    for _, c in ipairs(opts.columns) do
      if not Hidden(c) then
        self.shown[#self.shown + 1] = c
        if c.flex then flex = flex + 1 else fixed = fixed + c.width end
      end
    end
    local width = (self:GetWidth() or 0) - SCROLL - SIDE
    local x = SIDE
    for _, h in pairs(self.heads) do h:Hide() end
    for _, c in ipairs(self.shown) do
      local w = c.flex and max(c.width or 80, floor((width - fixed) / flex)) or c.width
      self.at[c.key], self.wide[c.key] = x - SIDE, w   -- within the row
      local h = self.heads[c.key] or Head(c)
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", x, 0)
      h:SetWidth(w)
      local sorted = s.sort == c.key
      h.text:SetText(c.title .. (sorted and not N and (s.desc and " -" or " +") or ""))
      if N then N.SortArrow(h, c.justify, sorted, s.desc) else K.TextColor(h.text, sorted and "accent" or "muted") end
      h:Show()
      x = x + w
    end
    self.visible = max(0, floor(((self:GetHeight() or 0) - TOP - SIDE) / ROW))
    for _, f in ipairs(self.lines) do self:LayoutLine(f) end
    self:Paint()
  end

  function t:ScrollTo(offset)
    offset = max(0, min(offset, max(0, self.total - self.visible)))
    if offset ~= self.offset then self.offset = offset self:Paint() end
  end

  -- keep = stay where the player scrolled to
  function t:SetRows(rows, keep)
    self.rows = rows
    if not keep then self.offset = 0 end
    Sort()
    if not self.shown then self:Layout() else self:Paint() end
  end

  t.bar = K.Scrollbar(t, t)
  t.bar:SetPoint("TOPRIGHT", N and -5 or -1, -TOP)
  t.bar:SetPoint("BOTTOMRIGHT", N and -5 or -1, SIDE)
  t:EnableMouseWheel(true)
  t:SetScript("OnMouseWheel", function(self, delta) self:ScrollTo(self.offset - delta * 3) end)
  t:SetScript("OnSizeChanged", function(self) if self.shown then self:Layout() end end)
  return t
end

-------------------------------------------------------------------- the next 24 hours, cheap to pricey
function K.HourBar(parent, cell, height)
  cell, height = cell or 7, height or 6
  local f = K.New("Frame", parent)
  f:SetSize(24 * cell, height + 4)
  f.cells = {}
  for i = 0, 23 do
    local c = K.Tex(f, "ARTWORK", "none")
    c:SetSize(cell - 1, i == 0 and height + 4 or height)   -- the taller first cell is "now"
    c:SetPoint("LEFT", i * cell, 0)
    f.cells[i] = c
  end
  function f:Paint(s, now)
    local cur = ns.CurrentUTCHour(now)
    for i = 0, 23 do
      local p = s and s.hours[(cur + i) % 24]
      if p then
        local d = max(-20, min(20, p - 100)) / 20   -- -1 cheap .. +1 pricey
        local r, g, b = T.Mix("middle", d < 0 and "cheap" or "dear", math.abs(d))
        self.cells[i]:SetColorTexture(r, g, b, 1)
      else
        K.Paint(self.cells[i], "none")
      end
    end
  end
  return f
end

-------------------------------------------------------------------- price history
-- One column per day for the last 14 days: a bar from the day's cheapest to its priciest hour, and a cyan
-- mark at the middle price. days = { [0] = today, [1] = yesterday... } of { low, mid, high }
function K.PriceChart(parent, width, height)
  local f = K.Box(parent, "input")
  f:SetSize(width, height)   -- the height may change later
  f.cols = {}
  f.top = K.Font(f, "tiny", "muted")
  f.top:SetPoint("TOPLEFT", 5, -4)
  f.bottom = K.Font(f, "tiny", "muted")
  f.bottom:SetPoint("BOTTOMLEFT", 5, 4)
  f.note = K.Font(f, "small", "muted", "CENTER")
  f.note:SetPoint("LEFT", 10, 0) f.note:SetPoint("RIGHT", -10, 0)
  f.right = K.Font(f, "tiny", "muted", "RIGHT")
  f.right:SetPoint("BOTTOMRIGHT", -5, 4)
  local left, w = 62, (width - 62 - 8) / 14
  for i = 0, 13 do
    f.cols[i] = { range = K.Tex(f, "ARTWORK", "cheap", 0.35), mid = K.Tex(f, "OVERLAY", "accent") }
    f.cols[i].range:SetWidth(max(2, floor(w * 0.5)))
    f.cols[i].mid:SetSize(max(4, floor(w * 0.8)), 2)
  end
  function f:Draw(days, money)
    local lo, hi, n = nil, nil, 0
    for i = 0, 13 do
      local d = days and days[i]
      if d then lo, hi, n = min(lo or d.low, d.low), max(hi or d.high, d.high), n + 1 end
    end
    self.note:SetText(n == 0 and "No price history yet" or "")
    self.top:SetText(n > 0 and money(hi) or "")
    self.bottom:SetText(n > 0 and money(lo) or "")
    local low = self:GetHeight() < 60   -- no room for a line of text under the columns
    self.right:SetText(n > 0 and not low and "today" or "")
    local floorY = low and 7 or 18
    local room = self:GetHeight() - floorY - (low and 7 or 16)
    for i = 0, 13 do
      local d, c = days and days[i], self.cols[i]
      c.range:SetShown(d and true or false) c.mid:SetShown(d and true or false)
      if d then
        local function y(p) return floorY + (hi > lo and (p - lo) / (hi - lo) or 0.5) * room end
        local x = left + (13 - i) * w + w / 2
        c.range:ClearAllPoints() c.range:SetPoint("BOTTOM", f, "BOTTOMLEFT", x, y(d.low) - 1)
        c.range:SetHeight(max(2, y(d.high) - y(d.low) + 2))
        c.mid:ClearAllPoints() c.mid:SetPoint("CENTER", f, "BOTTOMLEFT", x, y(d.mid))
      end
    end
  end
  return f
end

-------------------------------------------------------------------- dialogs
-- One dialog for everything that needs text: a name, or a box to copy from or paste into.
-- opts = { title, note, text, multi, button, onOk = function(text), readonly }
local dialog
function K.Dialog(opts)
  if not dialog then
    local d = K.Box(UIParent, "panel", "dialog", true)   -- only our auction house pages use it
    d:SetFrameStrata("DIALOG")
    d:SetPoint("CENTER")
    d:EnableMouse(true)
    d.title = K.Font(d, "big", "accent")
    d.title:SetPoint("TOPLEFT", 14, -12)
    d.note = K.Font(d, "small", "muted")
    d.note:SetPoint("TOPLEFT", 14, -34) d.note:SetPoint("TOPRIGHT", -14, -34)
    d.one = K.Input(d, 332)
    d.one:SetPoint("TOPLEFT", 14, -64)
    d.box = K.Box(d, "input")
    d.box:SetPoint("TOPLEFT", 14, -64) d.box:SetPoint("BOTTOMRIGHT", -14, 46)
    local scroll = CreateFrame("ScrollFrame", nil, d.box)
    scroll:SetPoint("TOPLEFT", 6, -6) scroll:SetPoint("BOTTOMRIGHT", -6, 6)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
      self:SetVerticalScroll(max(0, min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - delta * 40)))
    end)
    d.many = CreateFrame("EditBox", nil, scroll)
    d.many:SetMultiLine(true)
    d.many:SetAutoFocus(false)
    d.many:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", T.size.normal, "")
    d.many:SetTextColor(T.RGB("text", true))
    d.many:SetWidth(440)
    d.many:SetScript("OnEscapePressed", function() d:Hide() end)
    scroll:SetScrollChild(d.many)
    d.box:EnableMouse(true)
    d.box:SetScript("OnMouseDown", function() d.many:SetFocus() end)
    d.ok = K.Button(d, 110, "OK", "main")
    d.ok:SetPoint("BOTTOMRIGHT", -14, 12)
    d.cancel = K.Button(d, 90, "Cancel")
    d.cancel:SetPoint("RIGHT", d.ok, "LEFT", -8, 0)
    d.cancel:SetScript("OnClick", function() d:Hide() end)
    local function Ok()
      local o = d.opts
      local text = (o.multi and d.many or d.one):GetText()
      d:Hide()
      if o.onOk then o.onOk(text) end
    end
    d.ok:SetScript("OnClick", Ok)
    d.one.OnEnter = Ok
    dialog = d
    K.dialog = d
  end
  local d = dialog
  d.opts = opts
  d:SetSize(opts.multi and 480 or 360, opts.multi and 360 or 146)
  d.title:SetText(opts.title)
  d.note:SetText(opts.note or "")
  d.one:SetShown(not opts.multi)
  d.box:SetShown(opts.multi and true or false)
  d.ok:SetText(opts.button or "OK")
  d.cancel:SetShown(not opts.readonly)
  d:Show()
  local e = opts.multi and d.many or d.one
  e:SetText(opts.text or "")
  e:SetFocus()
  e:HighlightText()
end

-------------------------------------------------------------------- a second click for risky things
-- guard:Go(what, risky) is called on every click. It returns true when the action may go ahead: at once if
-- it isn't risky, else only on a second click on exactly the same thing (same price, amount and item).
function K.Guard()
  local g = {}
  function g:Go(what, risky)
    if not risky or self.armed == what then self.armed = nil return true end
    self.armed = what
    return false
  end
  function g:IsArmed(what) return self.armed == what end
  function g:Reset() self.armed = nil end
  return g
end
