-- ForeverHours: Blizzard's own look, for our pages inside its auction house window. Created by Baj.
-- Controls.lua asks this file how to draw a control when it is made inside a frame with .native set. The
-- pictures and templates are the ones Blizzard's auction house uses itself, so they follow the game's look.
local _, ns = ...

local K = ns.UI
local N = {}
K.Native = N

N.HEAD, N.ROW = 19, 20     -- the heights of Blizzard's own list headers and rows
N.TOP, N.SIDE, N.SCROLL = 23, 4, 18

local NO_BORDER = { Color = function() end }   -- the template draws it

local function Atlas(parent, layer, name, sub)
  local t = parent:CreateTexture(nil, layer, nil, sub)
  t:SetAtlas(name, true)
  return t
end

-- The stone behind everything in Blizzard's window, so that ours covers its page without a visible edge.
function N.Stone(f, streaks)
  local base = K.Tex(f, "BACKGROUND", "window")
  base:SetAllPoints()
  base:SetDrawLayer("BACKGROUND", -7)
  local rock = f:CreateTexture(nil, "BACKGROUND", nil, -6)
  rock:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
  rock:SetHorizTile(true) rock:SetVertTile(true)
  rock:SetAllPoints()
  if streaks then
    local s = f:CreateTexture(nil, "BORDER")
    s:SetAtlas("_UI-Frame-TopTileStreaks")
    s:SetHorizTile(true)
    s:SetHeight(43)
    s:SetPoint("TOPLEFT", 4, 0) s:SetPoint("TOPRIGHT")
  end
end

-- look: nil = a sunken panel, "thin" = one line around it, "dialog" = a window of its own
function N.Box(f, color, look)
  f.border = NO_BORDER
  if look == "thin" then
    f.bg = K.Tex(f, "BACKGROUND", color)
    f.bg:SetAllPoints()
    f.border = K.Border(f)
    return
  end
  f.frame = CreateFrame("Frame", nil, f, look == "dialog" and "DialogBorderOpaqueTemplate" or "InsetFrameTemplate")
  f.frame:SetAllPoints()
  if color == "input" then   -- a darker one
    f.bg = K.Tex(f, "BACKGROUND", "input", 0.7)
    f.bg:SetPoint("TOPLEFT", 3, -3) f.bg:SetPoint("BOTTOMRIGHT", -3, 3)
  end
end

function N.Button(parent, width, text, kind)
  local b = K.New("Button", parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b.kind = kind
  b.label = b.Text or b:GetFontString()
  if width < 60 then b.label:SetPoint("LEFT", 2, 0) b.label:SetPoint("RIGHT", -2, 0) else b.label:SetPoint("LEFT", 8, 0) b.label:SetPoint("RIGHT", -8, 0) end
  b.label:SetWordWrap(false)
  local set = b.SetText
  function b:SetText(t) self.said = t if self.shows ~= t then self.shows = t set(self, t) end end
  function b:GetText() return self.said end
  function b:Look() end   -- the template looks after it
  function b:SetKind(k) self.kind = k end
  b:SetText(text or "")
  return b
end

-- A button that looks like Blizzard's drop-down boxes.
function N.DropButton(parent, width)
  local b = K.New("Button", parent)
  b:SetSize(width, 25)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAtlas("common-dropdown-textholder")
  b.bg:SetPoint("TOPLEFT", -8, 7) b.bg:SetPoint("BOTTOMRIGHT", 8, -9)
  b.arrow = Atlas(b, "OVERLAY", "common-dropdown-a-button")
  b.arrow:SetPoint("RIGHT", 1, -3)
  b.label = K.Line(b, "normal", "text")
  b.label:SetPoint("LEFT", 7, 0) b.label:SetPoint("RIGHT", -23, 0)
  function b:SetText(t) self.said = t self.label:SetText(t) end
  function b:GetText() return self.said end
  function b:SetKind() end
  local function Arrow(state) return function() b.arrow:SetAtlas("common-dropdown-a-button" .. state, true) end end
  b:SetScript("OnEnter", Arrow("-hover")) b:SetScript("OnLeave", Arrow(""))
  b:SetScript("OnDisable", Arrow("-disabled")) b:SetScript("OnEnable", Arrow(""))
  return b
end

function N.MenuLook(menu)
  menu.border = NO_BORDER
  menu.bg = menu:CreateTexture(nil, "BACKGROUND")
  menu.bg:SetAtlas("common-dropdown-bg")
  menu.bg:SetPoint("TOPLEFT", -10, 3) menu.bg:SetPoint("BOTTOMRIGHT", 10, -10)
end

function N.MenuDot(row)
  local dot = row:CreateTexture(nil, "ARTWORK")
  dot:SetAtlas("common-dropdown-icon-radialtick-yellow")
  dot:SetSize(12, 12)
  return dot
end

function N.CheckBox(b)
  local box = K.New("Frame", b)
  box:SetSize(22, 22)
  box.border = NO_BORDER
  local up = box:CreateTexture(nil, "BACKGROUND")
  up:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
  up:SetAllPoints()
  local mark = box:CreateTexture(nil, "ARTWORK")
  mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
  mark:SetAllPoints()
  return box, mark
end

-- The track of a scrollbar, and its thumb: a frame, so it can be moved and stretched like a texture.
function N.Scrollbar(bar)
  bar:SetWidth(8)
  local function Pieces(f, names)
    local top, bottom = Atlas(f, "ARTWORK", names[1]), Atlas(f, "ARTWORK", names[3])
    top:SetPoint("TOPLEFT") bottom:SetPoint("BOTTOMLEFT")
    local middle = Atlas(f, "ARTWORK", names[2])
    middle:SetPoint("TOPLEFT", top, "BOTTOMLEFT") middle:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT")
  end
  Pieces(bar, { "minimal-scrollbar-track-top", "!minimal-scrollbar-track-middle", "minimal-scrollbar-track-bottom" })
  bar.thumb = CreateFrame("Frame", nil, bar)
  bar.thumb:SetWidth(8)
  Pieces(bar.thumb, { "minimal-scrollbar-small-thumb-top", "minimal-scrollbar-small-thumb-middle", "minimal-scrollbar-small-thumb-bottom" })
end

-------------------------------------------------------------------- lists
function N.TableLook(t)
  t.border = NO_BORDER
  t.frame = CreateFrame("Frame", nil, t, "InsetFrameTemplate")
  t.frame:SetPoint("TOPLEFT", 0, -N.HEAD) t.frame:SetPoint("BOTTOMRIGHT")
  t.bg = t:CreateTexture(nil, "BACKGROUND")
  t.bg:SetAtlas("auctionhouse-background-index")
  t.bg:SetPoint("TOPLEFT", 3, -N.HEAD - 3) t.bg:SetPoint("BOTTOMRIGHT", -3, 3)
end

function N.Header(t)
  local h = K.New("Button", t, "ColumnDisplayButtonShortTemplate")
  h.arrow = Atlas(h, "OVERLAY", "auctionhouse-ui-sortarrow")
  return h
end

-- dir: nil = not sorted by this column, else true for falling
function N.SortArrow(h, justify, sorted, falling)
  h.arrow:SetShown(sorted)
  if not sorted then return end
  local w = math.min(h.text:GetUnboundedStringWidth(), math.max(0, h:GetWidth() - 20))
  h.arrow:ClearAllPoints()
  if justify == "RIGHT" then h.arrow:SetPoint("RIGHT", h, "RIGHT", -w - 9, 0) else h.arrow:SetPoint("LEFT", h, "LEFT", w + 9, 0) end
  h.arrow:SetTexCoord(0, 1, falling and 0 or 1, falling and 1 or 0)
end

function N.RowLook(f)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  f.chosen = f:CreateTexture(nil, "BORDER")
  f.chosen:SetAtlas("auctionhouse-ui-row-select")
  f.chosen:SetBlendMode("ADD")
  f.chosen:SetAllPoints()
  f.hl = f:CreateTexture(nil, "HIGHLIGHT")
  f.hl:SetAtlas("auctionhouse-ui-row-highlight")
  f.hl:SetBlendMode("ADD")
  f.hl:SetAllPoints()
end

function N.PaintRow(f, odd, chosen)
  f.bg:SetAtlas(odd and "auctionhouse-rowstripe-1" or "auctionhouse-rowstripe-2")
  f.chosen:SetShown(chosen)
end
