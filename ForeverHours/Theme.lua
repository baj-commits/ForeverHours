-- ForeverHours: every colour, font size and distance used on screen. Created by Baj.
-- Nothing else in the addon may contain a colour value (tests/test_theme.lua checks), so changing the look
-- means changing this file only. Item quality colours come from the game.
local _, ns = ...
ns = ns or {}

local T = {}
ns.Theme = T

T.colors = {
  window  = "0e1116",   -- behind everything
  panel   = "151a21",   -- header, footer, boxes on the window
  input   = "0b0e12",   -- text fields and lists inside a panel
  hover   = "1c232c",   -- row or button under the mouse
  selected = "192b36",  -- the chosen row
  stripe  = "12161c",   -- every other row
  border  = "2a3441",
  text    = "e6edf3",
  muted   = "8a93a3",
  label   = "8a93a3",   -- what a field or column is called
  title   = "ffd100",   -- the game's own yellow
  faint   = "5b6472",   -- switched-off controls and empty stars only: not for reading
  accent  = "4fc3f7",   -- selected tab, main button, focus, key highlights
  onAccent = "071018",  -- text on a filled accent button
  good    = "5fd38d",
  bad     = "ff7a6b",
  warn    = "ffc857",
  danger  = "e2584d",   -- the button for "yes, do it anyway"
  -- blue = cheap, orange = pricey: told apart with every common kind of colour blindness
  cheap   = "4f9fe0",
  middle  = "6f7883",
  dear    = "f08c2e",
  none    = "2c333d",   -- an hour without data
  gold    = "ffd24a",
  silver  = "d0d4dc",
  copper  = "e0975a",
}

-- The same names inside Blizzard's auction house window, where our pages follow its look: white text, yellow
-- labels, dark stone. A name that isn't here keeps the colour above.
T.blizzard = {
  window = "1c1a18", panel = "24211e", input = "0b0a09", hover = "3a3228", selected = "3f3417", stripe = "141210", border = "6e6250",
  text = "ffffff", muted = "b8b0a4", label = "ffd100", faint = "7f7a72", cheap = "66b0f0", accent = "ffd100", onAccent = "1a1206",
}

T.size = { tiny = 10, small = 11, normal = 12, title = 13, big = 14, huge = 17 }
T.space = { pad = 12, gap = 8, tight = 4, row = 24, button = 24, input = 22, header = 22, tab = 28, bar = 40, scroll = 6 }
T.shadow = 0.8

local ours, theirs = {}, {}
-- red, green, blue from 0 to 1; native = as used inside Blizzard's window
function T.RGB(name, native)
  local rgb = native and theirs or ours
  local c = rgb[name]
  if not c then
    local hex = native and T.blizzard[name] or T.colors[name] or error("no colour called " .. tostring(name), 2)
    c = { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
    rgb[name] = c
  end
  return c[1], c[2], c[3]
end

-- Text in a colour: T.Color("good", "Buy now")
function T.Color(name, text) return "|cff" .. T.colors[name] .. text .. "|r" end

-- Text without its colours, as typed into a field.
function T.Plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- Part way from one colour to another (t from 0 to 1).
function T.Mix(a, b, t)
  local r1, g1, b1 = T.RGB(a)
  local r2, g2, b2 = T.RGB(b)
  return r1 + (r2 - r1) * t, g1 + (g2 - g1) * t, b1 + (b2 - b1) * t
end

-- Contrast between two colours as WCAG defines it (4.5 or more reads well).
function T.Contrast(a, b, native)
  local function Lum(name)
    local l = {}
    for i, v in ipairs({ T.RGB(name, native) }) do l[i] = v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
    return 0.2126 * l[1] + 0.7152 * l[2] + 0.0722 * l[3]
  end
  local x, y = Lum(a), Lum(b)
  if x < y then x, y = y, x end
  return (x + 0.05) / (y + 0.05)
end

-- The name of the game, coloured
T.NAME = T.Color("accent", "Forever") .. "Hours"
T.PREFIX = T.Color("accent", "ForeverHours") .. ": "

return ns
