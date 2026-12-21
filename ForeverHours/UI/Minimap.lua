-- ForeverHours: the minimap button. No libraries: drag to move it, right-click for help. Created by Baj.
local _, ns = ...

-- Blizzard's round button ring (MiniMap-TrackingBorder) is a 64x64 image, and its hole is not in the middle
-- of it. Measured from the image itself: the hole's centre is 19.2 across and 18.3 down, its radius 11.
local TEX, HOLE_X, HOLE_Y, HOLE_R = 64, 19.2, 18.3, 11
local RING = 53                       -- size the ring is drawn at
local ICON = 21                       -- slightly wider than the hole, so the ring covers the icon's edge
local OUT = 5                         -- how far outside the map's edge the button's centre sits
ns.MinimapArt = { ring = RING, icon = ICON, holeX = RING * HOLE_X / TEX, holeY = RING * HOLE_Y / TEX, holeR = RING * HOLE_R / TEX }

-- Which corners of the minimap are round, for each shape other addons can report with GetMinimapShape():
-- top right, top left, bottom left, bottom right.
local ROUND = {
  ROUND = { true, true, true, true },
  SQUARE = { false, false, false, false },
  ["CORNER-TOPLEFT"] = { false, true, false, false },
  ["CORNER-TOPRIGHT"] = { true, false, false, false },
  ["CORNER-BOTTOMLEFT"] = { false, false, true, false },
  ["CORNER-BOTTOMRIGHT"] = { false, false, false, true },
  ["SIDE-LEFT"] = { false, true, true, false },
  ["SIDE-RIGHT"] = { true, false, false, true },
  ["SIDE-TOP"] = { true, true, false, false },
  ["SIDE-BOTTOM"] = { false, false, true, true },
  ["TRICORNER-TOPLEFT"] = { true, true, true, false },
  ["TRICORNER-TOPRIGHT"] = { true, true, false, true },
  ["TRICORNER-BOTTOMLEFT"] = { false, true, true, true },
  ["TRICORNER-BOTTOMRIGHT"] = { true, false, true, true },
}

-- Where the button's centre goes, from the map's centre. The angle is in degrees, 0 = right, 90 = up.
function ns.MinimapOffset(width, height, angle, shape)
  local a = math.rad(angle)
  local c, s = math.cos(a), math.sin(a)
  local rx, ry = width / 2 + OUT, height / 2 + OUT
  local quarter = s >= 0 and (c >= 0 and 1 or 2) or (c < 0 and 3 or 4)
  if (ROUND[shape or "ROUND"] or ROUND.ROUND)[quarter] then return c * rx, s * ry end
  -- straight sides: go out in the same direction until the edge
  local k = math.min(rx / math.max(math.abs(c), 1e-6), ry / math.max(math.abs(s), 1e-6))
  return c * k, s * k
end

local function Crisp(t)   -- draw exactly where it's put, not at the nearest whole pixel
  if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
  if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
end

local function Create()
  local saved = ForeverHoursDB.minimap
  local b = CreateFrame("Button", "ForeverHoursMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  -- icon, ring hole and click area all share one centre
  local icon = b:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(ICON, ICON)
  icon:SetPoint("CENTER")
  icon:SetTexture(ns.ICON_ROUND)
  Crisp(icon)
  local ring = b:CreateTexture(nil, "OVERLAY")
  ring:SetSize(RING, RING)
  ring:SetPoint("TOPLEFT", b, "CENTER", -ns.MinimapArt.holeX, ns.MinimapArt.holeY)
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  Crisp(ring)
  b.icon, b.ring = icon, ring
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local function Position()
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", ns.MinimapOffset(Minimap:GetWidth(), Minimap:GetHeight(), saved.angle,
      GetMinimapShape and GetMinimapShape()))
  end
  b.Position = Position
  Position()
  Minimap:HookScript("OnSizeChanged", Position)
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local px, py = GetCursorPosition()
      local sc = Minimap:GetEffectiveScale()
      saved.angle = math.deg(math.atan2(py / sc - my, px / sc - mx))
      Position()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then ns.Show("help") else ns.Toggle() end
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cff4fc3f7Forever|rHours")
    GameTooltip:AddLine("Created by Baj", 0.55, 0.58, 0.64)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: open / close", 1, 1, 1)
    GameTooltip:AddLine("Right-click: help", 1, 1, 1)
    GameTooltip:AddLine("Drag: move    /fh minimap: hide", 0.55, 0.58, 0.64)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  ns.minimapButton = b
end

-- Show or hide the button as the player chose.
function ns.UpdateMinimapButton()
  if not Minimap then return end
  ForeverHoursDB.minimap = ForeverHoursDB.minimap or {}
  local saved = ForeverHoursDB.minimap
  saved.angle = saved.angle or 200
  if not saved.hide and not ns.minimapButton then Create() end
  if ns.minimapButton then
    ns.minimapButton:SetShown(not saved.hide)
    ns.minimapButton.Position()   -- other addons may have changed the map's shape by now
  end
end

-- Addon compartment (the addons button by the minimap), set in the .toc
function ForeverHours_OnCompartmentClick() ns.Toggle() end
