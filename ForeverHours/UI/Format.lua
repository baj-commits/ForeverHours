-- ForeverHours: how prices, times and items are written on screen. Created by Baj.
local ADDON, ns = ...

local floor, format = math.floor, string.format
-- Media paths follow the folder the addon was installed under.
local MEDIA = "Interface\\AddOns\\" .. (ADDON or "ForeverHours") .. "\\Media\\"
ns.ICON = MEDIA .. "ForeverHours"
ns.ICON_ROUND = MEDIA .. "ForeverHoursRound"
ns.LOGO = MEDIA .. "ForeverHoursLogo"

local C = ns.Theme.colors
-- the start of coloured text; end it with |r
ns.GOOD, ns.BAD, ns.WARN, ns.DIM, ns.CYAN = "|cff" .. C.good, "|cff" .. C.bad, "|cff" .. C.warn, "|cff" .. C.muted, "|cff" .. C.accent
local GOLD, SILVER, COPPER = "|cff" .. C.gold, "|cff" .. C.silver, "|cff" .. C.copper
local GOOD, BAD, WARN, DIM = ns.GOOD, ns.BAD, ns.WARN, ns.DIM

-- 12g 34s 5c. Drops copper above 10g and silver above 1000g.
local function Amount(c, gold, silver, copper)
  c = floor((c or 0) + 0.5)
  local g, s, cp = floor(c / 10000), floor(c / 100) % 100, c % 100
  local parts = {}
  if g > 0 then
    local gs = tostring(g):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    parts[#parts + 1] = gold:format(gs)
  end
  if s > 0 and g < 1000 then parts[#parts + 1] = silver:format(s) end
  if (cp > 0 and g < 10) or #parts == 0 then parts[#parts + 1] = copper:format(cp) end
  return table.concat(parts, " ")
end
-- in coloured letters, readable at small sizes
function ns.Money(c) return Amount(c, GOLD .. "%sg|r", SILVER .. "%ds|r", COPPER .. "%dc|r") end
local Money = ns.Money
-- with the game's coin pictures, for our pages inside Blizzard's window
function ns.CoinIcon(coin) return "|A:coin-" .. coin .. ":12:12|a" end
local COINS = { "%s" .. ns.CoinIcon("gold"), "%d" .. ns.CoinIcon("silver"), "%d" .. ns.CoinIcon("copper") }
function ns.Coins(c) return Amount(c, COINS[1], COINS[2], COINS[3]) end

function ns.Pct(p)  -- 88 -> "-12%", 109 -> "+9%"
  local d = p - 100
  if d == 0 then return "±0%" end
  return (d > 0 and "+" or "") .. d .. "%"
end

function ns.HourText(h, now) return (ns.HourLabel(h, now)) end

function ns.ItemData(key)
  local id = ns.ItemIDOf(key)
  local name, _, quality
  if C_Item and C_Item.GetItemInfo then name, _, quality = C_Item.GetItemInfo(id) end
  local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
  if not quality and C_Item and C_Item.GetItemQualityByID then quality = C_Item.GetItemQualityByID(id) end
  if not name and C_Item and C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(id)
    ns.waitingItems = true
  end
  local col = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if name then name = ns.ItemName(key) or name end
  return name or ("Item " .. id), icon or 134400, col
end

-- "Cheapest 03:00 80s · Priciest 21:00 1g 25s · swing 56%"
-- Several versions, longest first (see K.Fit).
function ns.PatternText(r, now)
  if not r.lowH then return DIM .. "best hours: still learning|r" end
  if r.gapPct < 3 then return DIM .. "same price all day|r" end
  local low, high = GOOD .. "Cheapest " .. ns.HourText(r.lowH, now) .. "|r", BAD .. "Priciest " .. ns.HourText(r.highH, now) .. "|r"
  local dot = "  " .. DIM .. "·|r  "
  local swing = format("%sswing %s%d%%|r", dot, WARN, r.gapPct)
  local prices = low .. " " .. Money(r.lowPrice) .. dot .. high .. " " .. Money(r.highPrice)
  return prices .. swing, prices, low .. dot .. high .. swing
end

function ns.Ago(ts, now)
  local m = floor((now - ts) / 60)
  if m < 60 then return m .. " min ago" end
  if m >= 48 * 60 then return floor(m / 1440) .. " days ago" end
  return floor(m / 60) .. " h ago"
end

-- 0.4, 12, 1203: no false precision
function ns.Count(n) return n >= 10 and floor(n + 0.5) or format("%.1f", n):gsub("%.0$", "") .. "" end
function ns.AboutDays(d) return d < 1.5 and "about a day" or format("~%.0f days", d) end
function ns.Days(d)
  if not d then return "" end
  if d == math.huge then return "hardly sells" end
  if d < 1 then return "sells within a day" end
  return "sells in " .. ns.AboutDays(d)
end

function ns.Under(p) return format("%d%% under normal", p) end
