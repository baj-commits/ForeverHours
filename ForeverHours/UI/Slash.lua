-- ForeverHours: slash commands and key binding names. Created by Baj.
local _, ns = ...

local floor, max, min = math.floor, math.max, math.min
local Money = ns.Money

BINDING_HEADER_FOREVERHOURS = "ForeverHours"
BINDING_NAME_FOREVERHOURS_SNIPERSTEP = "Next sniper search (one item per press)"
BINDING_NAME_FOREVERHOURS_TOGGLE = "Open / close ForeverHours"

function ns.ParseMoney(str)
  local total, found, n = 0, false
  repeat str, n = str:gsub("(%d),(%d%d%d)", "%1%2") until n == 0   -- 1,234g
  for ns_, u in str:lower():gmatch("(%d+%.?%d*)%s*([gsc]?)") do
    found = true
    n = tonumber(ns_)
    total = total + math.floor((u == "g" and n * 10000 or u == "s" and n * 100 or n) + 0.5)
  end
  return found and total or nil
end

local ParseMoney = ns.ParseMoney

local HELP = {
  ns.Theme.Color("muted", "ForeverHours, created by Baj"),
  "/fh - open or close the window      /fh scan - scan the AH (once per 15 min)",
  "/fh snipe - sniper on or off         /fh advanced - show the Flip tab and settings",
  "/fh reset - forget the prices for this auction house      /fh help all - every command",
}
local HELP_ALL = {
  "/fh now, /fh deals, /fh shop, /fh bags, /fh craft, /fh farm, /fh help - open a tab",
  "/fh pct N - cheap = N% under normal      /fh deal N - deals need N% profit",
  "/fh flip N - flips need an N% swing      /fh fee N or auto - AH fee (auto: 5%, Blackwater 15%)",
  "/fh min 10s - ignore cheaper items       /fh hours N - shopping list looks N hours ahead",
  "/fh sound, /fh tooltip, /fh autoopen, /fh dock, /fh minimap - turn each on or off",
  "/fh tabs - show or hide our tabs on the auction house",
  "/fh auctionator - use Auctionator's prices for items without enough history (on by default)",
  "/fh house normal/pvp/rp/rppvp/hardcore/auto - correct the detected ruleset",
  "Key binding (Keybindings > AddOns): ForeverHours - next sniper search, one item per press",
}

SLASH_FOREVERHOURS1 = "/fh"
SLASH_FOREVERHOURS2 = "/foreverhours"
SlashCmdList.FOREVERHOURS = function(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  local S = ForeverHoursDB.settings
  local n = tonumber(arg)
  local TABNAMES = { now = "now", craft = "craft", crafting = "craft",
                     deals = "deals", shop = "shop", shopping = "shop", buy = "shop", sell = "sell", bags = "sell",
                     farm = "farm", farming = "farm", flip = "flip", status = "help" }
  if cmd == "" then ns.Toggle()
  elseif TABNAMES[cmd] and arg == "" then
    if TABNAMES[cmd] == "flip" and not ns.Setting("advanced") then
      ns.Print("Flip is an advanced tab - type /fh advanced to show it.")
    else
      ns.Show(TABNAMES[cmd])
    end
  elseif cmd == "house" then
    local map = { normal = "Normal", pve = "Normal", pvp = "PvP", rp = "RP", rppvp = "RP-PvP", ["rp-pvp"] = "RP-PvP",
                  hardcore = "Hardcore", hc = "Hardcore" }
    if map[arg] then ns.SetRules(map[arg])
    elseif arg == "auto" then ns.SetRules(nil)
    else
      ns.Print("usage: /fh house normal, pvp, rp, rppvp, hardcore, or auto (detect from your character)")
    end
    ns.Print("auction house: " .. ns.HouseName() .. (ns.rulesOverridden and " (set by you)" or " (detected)") .. ".")
  elseif cmd == "advanced" then
    S.advanced = not ns.Setting("advanced")
    ns.Print("advanced mode " .. (S.advanced and "on: Flip tab and settings shown." or "off."))
  elseif cmd == "scan" then ns.StartScan()
  elseif cmd == "snipe" or cmd == "sniper" then ns.ToggleSniper()
  elseif cmd == "hours" and n then S.lookahead = max(0, min(12, floor(n))) ns.Print("shopping list looks " .. S.lookahead .. " h ahead.")
  elseif cmd == "pct" and n then S.buyPct = max(1, min(60, floor(n))) ns.Print("cheap = " .. S.buyPct .. "% under usual.")
  elseif cmd == "deal" and n then S.dealPct = max(0, min(200, floor(n))) ns.Print("deals need " .. S.dealPct .. "% profit after the AH fee.")
  elseif cmd == "flip" and n then S.flipPct = max(1, min(300, floor(n))) ns.Print("flips need a " .. S.flipPct .. "% swing.")
  elseif cmd == "cut" or cmd == "fee" then
    if n then S.cutPct = max(0, min(50, n)) else S.cutPct = false end
    ns.Print("AH fee: " .. ns.CutPct() .. "%" .. (S.cutPct and "" or " (automatic)") .. ".")
  elseif cmd == "min" and ParseMoney(arg) then S.minPrice = ParseMoney(arg) ns.Print("ignoring items under " .. Money(S.minPrice) .. ".")
  elseif cmd == "turn" and n then S.minTurn = max(0, n) ns.Print("minimum leaving AH per day: " .. S.minTurn .. ".")
  elseif cmd == "sound" then S.sound = not ns.Setting("sound") ns.Print("sniper sound " .. (S.sound and "on" or "off") .. ".")
  elseif cmd == "auctionator" then
    S.auctionator = not ns.Setting("auctionator")
    ns.ClearExternal()
    local found = Auctionator and Auctionator.API and Auctionator.API.v1
    ns.Print("Auctionator prices for items without enough history: " .. (S.auctionator and "on" or "off") .. "."
      .. ((S.auctionator and not found) and " (Auctionator isn't loaded.)" or ""))
  elseif cmd == "tooltip" then S.tooltip = not ns.Setting("tooltip") ns.Print("tooltip lines " .. (S.tooltip and "on" or "off") .. ".")
  elseif cmd == "minimap" then
    ns.SetMinimapShown(ForeverHoursDB.minimap and ForeverHoursDB.minimap.hide)
    ns.Print("minimap button " .. (ForeverHoursDB.minimap.hide and "hidden" or "shown") .. ".")
  elseif cmd == "dock" then S.dock = not ns.Setting("dock") ns.Print("dock beside the AH: " .. (S.dock and "on" or "off") .. ".")
  elseif cmd == "autoopen" then S.openWithAH = not ns.Setting("openWithAH") ns.Print("open with the AH: " .. (S.openWithAH and "on" or "off") .. ".")
  elseif cmd == "tabs" then
    local on = not (ns.Setting("tabShop") and ns.Setting("tabSell") and ns.Setting("tabCancel") and ns.Setting("tabHome"))
    S.tabShop, S.tabSell, S.tabCancel, S.tabHome = on, on, on, on
    ns.Print("our tabs on the auction house: " .. (on and "shown" or "hidden") .. ".")
  elseif cmd == "reset" then
    if arg == "yes" then
      ns.ForgetHouse()
    else
      ns.Print("this deletes all price history for " .. ns.HouseName() .. ". Type " .. ns.Theme.Color("warn", "/fh reset yes") .. " to confirm.")
    end
  elseif cmd == "help" and arg == "all" then
    for _, line in ipairs(HELP) do ns.Print(line) end
    for _, line in ipairs(HELP_ALL) do ns.Print(line) end
  elseif cmd == "help" and arg == "" then
    for _, line in ipairs(HELP) do ns.Print(line) end
    ns.Show("help")
  else
    for _, line in ipairs(HELP) do ns.Print(line) end
  end
  ns.Changed("settings")
end
