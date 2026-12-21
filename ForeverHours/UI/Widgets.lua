-- ForeverHours: the small building blocks of the windows. Created by Baj.
local _, ns = ...
local ACCENT = ns.ACCENT

local function Tex(parent, layer, r, g, b, a)
  local t = parent:CreateTexture(nil, layer)
  t:SetColorTexture(r, g, b, a or 1)
  return t
end

local function Font(parent, size, flags, layer)
  local fs = parent:CreateFontString(nil, layer or "OVERLAY")
  fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, flags or "")
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(0, 0, 0, 0.8)
  fs:SetJustifyH("LEFT")
  return fs
end

-- 24 small cells, left = the current hour, right = 23 hours later. Green = cheap, red = dear.
local function MakeHourStrip(parent)
  local strip = CreateFrame("Frame", nil, parent)
  strip:SetSize(24 * 7, 8)
  strip.cells = {}
  for i = 0, 23 do
    local c = Tex(strip, "ARTWORK", 0.2, 0.22, 0.26, 1)
    c:SetSize(6, i == 0 and 10 or 6)   -- the taller first cell is "now"
    c:SetPoint("LEFT", i * 7, 0)
    strip.cells[i] = c
  end
  return strip
end

local function PaintStrip(strip, s, now)
  local cur = ns.CurrentUTCHour(now)
  for i = 0, 23 do
    local p = s.hours[(cur + i) % 24]
    local c = strip.cells[i]
    if p then
      local d = math.max(-20, math.min(20, p - 100)) / 20  -- -1 cheap .. +1 dear
      -- colour-blind-safe: blue = cheap, orange = dear
      if d < 0 then c:SetColorTexture(0.35 + 0.25 * d, 0.55 - 0.05 * d, 0.70 - 0.25 * d, 1)
      else c:SetColorTexture(0.55 + 0.4 * d, 0.50 + 0.05 * d, 0.40 - 0.25 * d, 1) end
    else
      c:SetColorTexture(0.2, 0.22, 0.26, 1)
    end
  end
end

local function FlatButton(parent, w, label)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, 24)
  b.bg = Tex(b, "BACKGROUND", ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
  b.bg:SetAllPoints()
  b.hl = Tex(b, "HIGHLIGHT", ACCENT[1], ACCENT[2], ACCENT[3], 0.18)
  b.hl:SetAllPoints()
  b.label = Font(b, 12)
  b.label:SetPoint("CENTER")
  b.label:SetJustifyH("CENTER")
  function b:SetText(t) self.label:SetText(t) end
  b:SetScript("OnDisable", function(self) self.label:SetTextColor(0.5, 0.52, 0.56) self.bg:SetAlpha(0.4) end)
  b:SetScript("OnEnable", function(self) self.label:SetTextColor(1, 1, 1) self.bg:SetAlpha(1) end)
  b:SetText(label)
  return b
end


ns.Tex, ns.Font, ns.FlatButton, ns.MakeHourStrip, ns.PaintStrip = Tex, Font, FlatButton, MakeHourStrip, PaintStrip
