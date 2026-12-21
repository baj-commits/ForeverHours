-- Settings for luacheck (https://github.com/lunarmodules/luacheck): run "luacheck ForeverHours tests".
std = "lua51"
max_line_length = 160
exclude_files = { "tests/forever_api.lua", "tests/fixture_1_2_3.lua" }

files["ForeverHours"] = {
  ignore = { "212/self" },   -- methods that don't need themselves
  globals = {
    "ForeverHoursDB", "ForeverHours_OnCompartmentClick", "ForeverHours_SniperStepKey", "SlashCmdList",
    "SLASH_FOREVERHOURS1", "SLASH_FOREVERHOURS2", "BINDING_HEADER_FOREVERHOURS",
    "BINDING_NAME_FOREVERHOURS_SNIPERSTEP", "BINDING_NAME_FOREVERHOURS_TOGGLE",
  },
  read_globals = {
    "Auctionator", "AuctionHouseFrame", "AuctionHouseFrameDisplayMode", "C_AddOns", "C_AuctionHouse", "C_Container",
    "C_GameRules", "C_Item", "C_Map", "C_Timer", "ChatEdit_InsertLink", "ChatFrameUtil", "CreateFrame", "Enum",
    "GameTooltip", "GetCVar", "GetCurrentRegion", "GetCursorPosition", "GetMinimapShape", "GetPhysicalScreenSize", "GetMinimapZoneText", "GetRealmName",
    "GetServerTime", "GetSubZoneText", "GetTime", "GetTimePreciseSec", "GetZoneText", "ITEM_QUALITY_COLORS", "IsAltKeyDown", "IsShiftKeyDown", "IsModifiedClick",
    "ItemLocation", "GetMoney", "StaticPopup_Hide", "PanelTemplates_DeselectTab", "PanelTemplates_SelectTab", "PanelTemplates_TabResize", "AuctionHouseFrameTab", "Minimap",
    "GetMerchantNumItems", "GetMerchantItemID", "GetProfessions", "GetProfessionInfo", "C_MerchantFrame", "C_TradeSkillUI", "ProfessionsFrame", "NUM_BAG_SLOTS", "NUM_TOTAL_EQUIPPED_BAG_SLOTS", "PlaySound", "SOUNDKIT", "STANDARD_TEXT_FONT", "TooltipDataProcessor",
    "UIParent", "UISpecialFrames", "UnitExists", "UnitFactionGroup", "UnitFullName", "UnitName", "date", "debugprofilestop",
    "hooksecurefunc", "time", "tinsert", "geterrorhandler",
  },
}
files["tests"] = { globals = { "HIRES_CLOCK", "RENDER_FILTER" }, std = "max", max_line_length = 200, ignore = { "211/.*2", "212" } }
files["tests/mock.lua"] = { read_globals = { "TEXT_WIDTH" }, max_line_length = false, ignore = { "212", "213", "432" } }   -- game callbacks keep their full argument lists
