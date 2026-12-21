-- luacheck config for RaidLootController (WoW: Forever, Lua 5.1).
-- Globals the client provides are listed explicitly so a typo still warns.
-- luacheck cannot see event names, widget methods or template names: those
-- are strings resolved at runtime. Lint the addon with the wow MCP
-- wow_lua_lint (flavor "forever") as well; it checks event names.
std = "lua51"
max_line_length = false
ignore = {
    "212", -- unused argument (event handler signatures)
}
globals = {
    "RaidLootControllerDB",
    "SLASH_RAIDLOOTCONTROLLER1",
    "SLASH_RAIDLOOTCONTROLLER2",
    "SlashCmdList",
    "RaidLootController_OnAddonCompartmentClick",
    "RaidLootController_Toggle",
    "BINDING_HEADER_RAIDLOOTCONTROLLER",
    "BINDING_NAME_RAIDLOOTCONTROLLER_TOGGLE",
    "UISpecialFrames",
    "StaticPopupDialogs",
}
read_globals = {
    "C_AddOns", "C_AddOnProfiler", "C_EncodingUtil", "UpdateAddOnMemoryUsage", "GetAddOnMemoryUsage", "C_ChatInfo", "C_ClassColor", "C_Container", "C_Item", "C_Timer", "C_TooltipInfo",
    "ChatEdit_InsertLink", "ChatFrameUtil", "ClearCursor", "ClickTradeButton", "CopyTable",
    "CreateFrame", "StaticPopup_Show", "StaticPopup_StandardEditBoxOnEscapePressed", "YES", "NO", "OKAY", "CANCEL", "DEFAULT_CHAT_FRAME", "Enum", "ERR_TRADE_COMPLETE", "GameTooltip", "GameTooltip_Hide",
    "GetClassInfo", "GetCursorInfo", "GetInstanceInfo", "GetInventoryItemLink", "PlaySound", "SOUNDKIT", "GetLootSlotInfo", "GetLootSlotLink",
    "GetLootSourceInfo", "GetMasterLootCandidate", "GetNormalizedRealmName", "GetNumClasses",
    "GetNumGroupMembers", "GetNumLootItems", "GetNumSubgroupMembers", "GetServerTime", "GetCursorPosition", "GetMinimapShape", "GetTime", "GetTradePlayerItemLink",
    "GiveMasterLoot", "Constants", "RegionalUniqueNamesEnabled", "C_SpecializationInfo", "C_Traits", "HandleModifiedItemClick", "hooksecurefunc", "IsInGroup", "IsInGuild", "IsModifiedClick", "IsAltKeyDown", "IsInRaid", "ITEM_CLASSES_ALLOWED",
    "LE_PARTY_CATEGORY_INSTANCE", "NUM_BAG_SLOTS", "RANDOM_ROLL_RESULT", "RandomRoll",
    "ButtonFrameTemplate_HidePortrait", "Minimap", "UIParent", "UnitClass", "UnitFullName", "UnitIsGroupAssistant",
    "UnitIsGroupLeader", "UnitName", "canaccessvalue", "date", "time", "IsShiftKeyDown", "strtrim", "tinsert", "wipe", "GetGuildRosterInfo", "GetNumGuildMembers", "C_GuildInfo", "IsGuildLeader",
    "GetBuildInfo", "geterrorhandler", "InCombatLockdown", "C_InstanceEncounter", "TradeFrame",
    "ERR_LOOT_MASTER_INV_FULL", "ERR_LOOT_MASTER_UNIQUE_ITEM", "ERR_LOOT_MASTER_OTHER", "BIND_TRADE_TIME_REMAINING",
    "GetLocale", "LinkUtil", "LinkProcessorResponse", "UnitIsUnit", "UnitIsConnected", "UnitGUID", "IsMouseButtonDown", "IsInInstance", "C_PartyInfo", "TooltipDataProcessor", "ItemRefTooltip", "LibStub",
    "IsTrialAccount", "IsVeteranTrialAccount",
}
files["tests/*.lua"] = { std = "lua51", globals = { "GetServerTime", "CopyTable" } } -- client stubs -- client stubs
