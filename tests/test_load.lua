#!/usr/bin/env lua
-- Loads every file the .toc lists, in order, with the game stubbed out, then
-- logs in, turns the demo raid on and draws every tab. No test read the
-- window files before this: a nil upvalue or a missing function after a
-- refactor fails here instead of in game. Run from the repo root:
--   lua tests/test_load.lua
--
-- The game is one self-returning mock: any field is the mock, any call
-- returns it. Calls whose result the addon does arithmetic or comparisons
-- on are given real values below.

local mock = {}
local mt = {}
mt.__index = function()
    return mock
end
mt.__call = function()
    return mock
end
mt.__newindex = function() end
mt.__concat = function(a, b)
    return (a == mock and "mock" or a) .. (b == mock and "mock" or b)
end
mt.__len = function()
    return 0
end
setmetatable(mock, mt)

local now = 1000
local sendResult = 0 -- what SendAddonMessage answers
local beats = {} -- the host's BEAT messages, kept out of `sent`
local timers, tickers, sent, tooltipCalls = {}, {}, {}, {}
-- The group and place the stubs report; the tests change these.
local group = {} -- raid units in order: { first, surname }
local guilded, instance = true, nil -- instance: { name, type, maxPlayers, id }

-- A frame: methods the addon reads numbers, strings or booleans from get
-- real ones; scripts are kept so the test can fire events.
local frameMT = {}
local frames = {}
local function newFrame(_, _, parent)
    local f = setmetatable({ scripts = {}, events = {}, shown = false, text = "", parent = parent }, frameMT)
    frames[#frames + 1] = f
    return f
end
local methods = {
    SetScript = function(self, name, fn)
        self.scripts[name] = fn
    end,
    GetScript = function(self, name)
        return self.scripts[name]
    end,
    HookScript = function(self, name, fn)
        local old = self.scripts[name]
        self.scripts[name] = old and function(...)
            old(...)
            fn(...)
        end or fn
    end,
    SetEnabled = function(self, on)
        self.enabled = on
    end,
    SetFrameStrata = function(self, strata)
        self.strata = strata
    end,
    RegisterEvent = function(self, event)
        assert(not event:find("^BAD_"), "unknown event") -- as the client throws
        local new = not self.events[event] -- false for one it has, as the client
        self.events[event] = true
        return new
    end,
    Show = function(self)
        self.shown = true
    end,
    Hide = function(self)
        self.shown = false
    end,
    SetShown = function(self, on)
        self.shown = on and true or false
    end,
    IsShown = function(self)
        return self.shown
    end,
    IsVisible = function(self)
        return self.shown
    end,
    SetText = function(self, text)
        self.text = text or ""
    end,
    GetText = function(self)
        return self.text
    end,
    GetWidth = function()
        return 700
    end,
    GetHeight = function()
        return 400
    end,
    GetStringWidth = function()
        return 50
    end,
    GetStringHeight = function()
        return 12
    end,
    GetFrameLevel = function()
        return 1
    end,
    GetNumPoints = function()
        return 0
    end,
    GetPoint = function()
        return "CENTER", nil, "CENTER", 0, 0
    end,
    GetName = function()
        return nil
    end,
    GetID = function()
        return 0
    end,
    GetEffectiveScale = function()
        return 1
    end,
    GetScale = function()
        return 1
    end,
    GetCenter = function()
        return 0, 0
    end,
    GetLeft = function()
        return 0
    end,
    GetRight = function()
        return 700
    end,
    GetTop = function()
        return 400
    end,
    GetBottom = function()
        return 0
    end,
    GetVerticalScroll = function()
        return 0
    end,
    GetVerticalScrollRange = function()
        return 0
    end,
    IsMouseOver = function()
        return false
    end,
    IsEnabled = function()
        return true
    end,
    HasFocus = function()
        return false
    end,
    GetChildren = function() end,
    GetRegions = function() end,
    GetObjectType = function()
        return "Frame"
    end,
    NumLines = function()
        return 0
    end,
}
for _, make in ipairs({ "CreateFontString", "CreateTexture", "CreateAnimationGroup", "CreateAnimation" }) do
    methods[make] = newFrame
end
frameMT.__index = function(self, key)
    local m = methods[key]
    if m then
        return m
    end
    -- Sub-frames a template provides (ScrollBar, Text, Inset...) and plain
    -- setters: a sub-frame is made on first read, a setter is a no-op.
    if type(key) == "string" and key:find("^%u") and not key:find("^Set") and not key:find("^Clear") then
        if key:find("^Get") or key:find("^Is") or key:find("^Has") or key:find("^Can") then
            return function() end
        end
        if
            key:find("^Enable")
            or key:find("^Disable")
            or key:find("^Register")
            or key:find("^Unregister")
            or key:find("^Lock")
            or key:find("^Unlock")
            or key:find("^Start")
            or key:find("^Stop")
            or key:find("^Add")
            or key:find("^Raise")
            or key:find("^Lower")
            or key:find("^Play")
            or key:find("^Click")
            or key:find("^Highlight")
            or key:find("^Insert")
        then
            return function() end
        end
        local sub = newFrame()
        rawset(self, key, sub)
        return sub
    end
    return function() end
end

-- Globals: unknown ones are nil unless given here; the C_ namespaces and a
-- few tables are the mock.
local G = {
    CreateFrame = newFrame,
    UIParent = newFrame(),
    Minimap = newFrame(),
    GameTooltip = newFrame(),
    ItemRefTooltip = newFrame(),
    TradeFrame = newFrame(),
    DEFAULT_CHAT_FRAME = newFrame(),
    UISpecialFrames = {},
    SlashCmdList = {},
    SOUNDKIT = {},
    Enum = {
        LootMethod = { Masterlooter = 2, Group = 3 },
        ItemQuality = {},
        TooltipDataType = { Item = 0 },
        RegisterAddonMessagePrefixResult = { Success = 0, DuplicatePrefix = 1 },
        CompressionMethod = { Deflate = 0, Zlib = 1, Gzip = 2 },
        CompressionLevel = { Default = 0, OptimizeForSpeed = 1, OptimizeForSize = 2 },
        AddOnProfilerMetric = { RecentAverageTime = 1, EncounterAverageTime = 2, PeakTime = 4, CountTimeOver5Ms = 6 },
    },
    Constants = {},
    YES = "Yes",
    NO = "No",
    NUM_BAG_SLOTS = 4,
    RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)",
    ITEM_CLASSES_ALLOWED = "Classes: %s",
    ERR_TRADE_COMPLETE = "Trade complete.",
    LE_PARTY_CATEGORY_INSTANCE = 2,
    GetTime = function()
        return now
    end,
    GetServerTime = function()
        return 1800000000
    end,
    date = os.date,
    time = os.time,
    strtrim = function(s)
        return (s:gsub("^%s+", ""):gsub("%s+$", ""))
    end,
    tinsert = table.insert,
    wipe = function(t)
        for k in pairs(t) do
            t[k] = nil
        end
        return t
    end,
    CopyTable = function(t)
        local function copy(v)
            if type(v) ~= "table" then
                return v
            end
            local c = {}
            for k, x in pairs(v) do
                c[k] = copy(x)
            end
            return c
        end
        return copy(t)
    end,
    GetBuildInfo = function()
        return "1.60.1", "70888", "Nov 1 2026", 16001
    end,
    -- Stand-in for the client's zlib: reversible, refuses what it did not
    -- make, and turns tabs and newlines into bytes 0 and 1, so packed
    -- snapshots exercise the escaping.
    C_EncodingUtil = {
        CompressString = function(s)
            return "Z"
                .. s:gsub(".", function(c)
                    return string.char((c:byte() - 9) % 256)
                end)
        end,
        DecompressString = function(s)
            assert(s:sub(1, 1) == "Z", "not zlib data")
            return (
                s:sub(2):gsub(".", function(c)
                    return string.char((c:byte() + 9) % 256)
                end)
            )
        end,
    },
    C_AddOnProfiler = {
        GetAddOnMetric = function(_, metric)
            return metric == 6 and 2 or 0.0125
        end,
    },
    UpdateAddOnMemoryUsage = function() end,
    GetAddOnMemoryUsage = function()
        return 812.4
    end,
    GetLocale = function()
        return "enUS"
    end,
    -- Empty, as on the live client since 2026-11-20: the realm comes from
    -- the save below (this character's own mySpec key).
    GetNormalizedRealmName = function()
        return ""
    end,
    RegionalUniqueNamesEnabled = function()
        return true
    end,
    UnitName = function(unit)
        local who = unit == "player" and { "Tester", "Stub" } or group[tonumber(unit:match("^raid(%d+)$") or 0)]
        if who then
            return who[1], who[2]
        end
    end,
    UnitFullName = function(unit)
        local who = unit == "player" and { "Tester", "Stub" } or group[tonumber(unit:match("^raid(%d+)$") or 0)]
        if who then
            return who[1] .. " " .. who[2], nil
        end
    end,
    UnitClass = function()
        return "Rogue", "ROGUE", 4
    end,
    UnitGUID = function() end,
    UnitIsUnit = function()
        return false
    end,
    UnitIsConnected = function()
        return true
    end,
    UnitIsGroupLeader = function()
        return false
    end,
    UnitIsGroupAssistant = function()
        return false
    end,
    GetNumClasses = function()
        return 0
    end,
    GetClassInfo = function() end,
    GetNumGroupMembers = function()
        return #group
    end,
    GetNumSubgroupMembers = function()
        return 0
    end,
    GetNumLootItems = function()
        return 0
    end,
    GetInstanceInfo = function()
        if instance then
            return instance.name, instance.type, 0, "", instance.maxPlayers, 0, false, instance.id
        end
        return "Elwynn", "none", 0, "", 0, 0, false, 0
    end,
    IsInInstance = function()
        return instance ~= nil, instance and instance.type or "none"
    end,
    IsInGroup = function(category)
        return #group > 0 and category == nil -- a home group, not an instance one
    end,
    IsInRaid = function()
        return #group > 0
    end,
    IsInGuild = function()
        return guilded
    end,
    IsModifiedClick = function()
        return false
    end,
    IsMouseButtonDown = function()
        return false
    end,
    InCombatLockdown = function()
        return false
    end,
    IsShiftKeyDown = function()
        return false
    end,
    GetCursorInfo = function() end,
    GetCursorPosition = function()
        return 0, 0
    end,
    GetMinimapShape = function()
        return "ROUND"
    end,
    GetInventoryItemLink = function() end,
    GetLootSlotInfo = function() end,
    GetLootSlotLink = function() end,
    GetLootSourceInfo = function() end,
    GetMasterLootCandidate = function() end,
    GiveMasterLoot = function() end,
    GetTradePlayerItemLink = function() end,
    RandomRoll = function() end,
    PlaySound = function() end,
    ClearCursor = function() end,
    ClickTradeButton = function() end,
    GameTooltip_Hide = function() end,
    ButtonFrameTemplate_HidePortrait = function() end,
    HandleModifiedItemClick = function() end,
    hooksecurefunc = function() end,
    geterrorhandler = function()
        return error
    end,
    -- The game's secret values: the string "SECRET" stands for one, so the
    -- NS.CanRead refusals run.
    canaccessvalue = function(v)
        return v ~= "SECRET"
    end,
    TooltipDataProcessor = {
        AddTooltipPostCall = function(_, fn)
            tooltipCalls[#tooltipCalls + 1] = fn
        end,
    },
    C_Timer = {
        After = function(_, fn)
            timers[#timers + 1] = fn
        end,
        NewTimer = function(_, fn)
            timers[#timers + 1] = fn
            return { Cancel = function() end }
        end,
        NewTicker = function(_, fn)
            tickers[#tickers + 1] = fn
            return { Cancel = function() end }
        end,
    },
    C_AddOns = {
        GetAddOnMetadata = function()
            return "v9.9.9"
        end,
        IsAddOnLoaded = function()
            return false
        end,
    },
    C_ChatInfo = {
        RegisterAddonMessagePrefix = function()
            return 0 -- Enum.RegisterAddonMessagePrefixResult.Success
        end,
        SendAddonMessage = function(prefix, msg, channel)
            local m = { prefix = prefix, msg = msg, channel = channel }
            if msg:find("^BEAT") and not msg:find("^", 1, true) then
                beats[#beats + 1] = m -- alone in its message: sent while idle
            else
                sent[#sent + 1] = m
            end
            if type(sendResult) == "function" then
                return sendResult(prefix, msg, channel)
            end
            return sendResult
        end,
        SendChatMessage = function() end,
        InChatMessagingLockdown = function()
            return false
        end,
    },
    C_Item = {
        GetItemInfo = function(s)
            return "Item " .. tostring(s), "|cff0070dd|H" .. tostring(s) .. "|h[Item]|h|r", 3, 60, 55
        end,
        GetItemInfoInstant = function()
            return 1, "Armor", "Cloth", "INVTYPE_CHEST", 134400, 4, 1
        end,
        GetItemIconByID = function()
            return 134400
        end,
        GetItemQualityByID = function()
            return 3
        end,
        GetItemQualityColor = function()
            return 0, 0.44, 0.87, "ff0070dd"
        end,
        GetItemStats = function()
            return {}
        end,
        GetItemStatDelta = function()
            return {}
        end,
        GetDetailedItemLevelInfo = function()
            return 60
        end,
        RequestLoadItemDataByID = function() end,
    },
    C_TooltipInfo = {
        GetHyperlink = function()
            return { lines = {} }
        end,
        GetBagItem = function() end,
    },
    C_Container = {
        GetContainerNumSlots = function()
            return 0
        end,
        GetContainerItemLink = function() end,
        GetContainerItemInfo = function() end,
    },
    C_ClassColor = {
        GetClassColor = function() end,
    },
    C_PartyInfo = {
        GetLootMethod = function()
            return 3
        end,
    },
    C_InstanceEncounter = {
        IsEncounterInProgress = function()
            return false
        end,
    },
    C_SpecializationInfo = {
        GetActiveSpecGroup = function()
            return 1
        end,
        GetCombatConfigIDForSpecGroup = function() end,
    },
    C_Traits = {},
}
setmetatable(_G, {
    __index = function(_, key)
        return G[key]
    end,
})

-- Every event handler goes through one frame's OnEvent in the addon; find
-- how files register (NS.On) once Core has loaded.
local NS = {}
-- A save from before the client stopped giving the realm name.
RaidLootControllerDB = { mySpec = { ["Tester Stub-Realm"] = "ROGUE.COMBAT" } }
local files = {}
for line in io.lines("RaidLootController.toc") do
    if line:find("%.lua%s*$") then
        files[#files + 1] = line:gsub("%s+$", "")
    end
end

local passed, failed = 0, 0
local function check(cond, label)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        print("FAIL: " .. label)
    end
end
local function try(label, fn, ...)
    local ok, err = xpcall(fn, debug.traceback, ...)
    check(ok, label .. (ok and "" or ("\n" .. tostring(err))))
    return ok
end
local function runTimers()
    for _ = 1, 20 do -- timers may start timers
        local due = timers
        timers = {}
        if #due == 0 then
            break
        end
        for _, fn in ipairs(due) do
            fn()
        end
    end
    for _, fn in ipairs(tickers) do -- the send queues empty on a ticker
        fn()
    end
end

-- Fire a game event at every frame that registered it.
local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then
            f.scripts.OnEvent(f, event, ...)
        end
    end
end
-- Hover every row and button on screen: tooltips are code too.
local function hoverAll()
    for i = 1, #frames do
        local f = frames[i]
        if f.shown and f.scripts.OnEnter then
            f.scripts.OnEnter(f)
        end
    end
end
-- Click the first button with this label.
local function clickButton(label)
    for _, b in ipairs(frames) do
        if b.text == label and b.scripts.OnClick then
            b.scripts.OnClick(b)
            return
        end
    end
    error("no button " .. label)
end

for _, file in ipairs(files) do
    try("loads: " .. file, function()
        assert(loadfile(file))("RaidLootController", NS)
    end)
end

-- A raid saved before wishlists: a reserve each, no wishlists.
do
    local old = NS.Rules.NewSession("Ann Stub-500", "Ann Stub", "Old", 500)
    old.wishes, old.reserves, old.phase = nil, { ["Ann Stub"] = 16800 }, "ended"
    RaidLootControllerDB.session = old
end
-- The tests below build their own catalogue: a one-item list checks that
-- login seeds it (test_catalog.lua tests Catalog.Seed itself).
NS.Catalog.LIST = { { 9999, "Test Raid", { 1, "Test Boss", "17999" } } }
try("logs in", function()
    fire("ADDON_LOADED", "RaidLootController")
    fire("PLAYER_LOGIN")
    fire("PLAYER_ENTERING_WORLD", true, false)
    runTimers()
end)
check(NS.DB ~= nil and NS.Me() == "Tester Stub", "saved data is set up and we know who we are")
local seeded = NS.DB.catalog[9999]
check(seeded and seeded.b[1].i[17999] and seeded.b[1].i[17999].n == 0, "login seeds the raids' loot list")
NS.DB.catalog[9999], NS.Catalog.LIST = nil, {}
NS.Catalog.Forget(NS.DB.catalog)
do
    for _ = 1, 50 do
        runTimers()
    end
    local asked = false
    for _, m in ipairs(sent) do
        for _, op in ipairs(m.channel == "GUILD" and NS.Rules.Decode(m.msg) or {}) do
            asked = asked or (op[1] == "CV" and op[3] == "?")
        end
    end
    check(asked, "L1: login asks the guild for versions")
end
check(NS.DB.mySpec["Tester Stub"] == "ROGUE.COMBAT" and NS.DB.noRealms, "a v0.12 save loses its realms, spec kept")
check(
    NS.S().wishes["Ann Stub"][16800] and NS.S().reserves == nil,
    "a raid saved before wishlists turns its reserves into wishlists"
)
-- v0.13.0: names lose their realm once, in keys and values, raid ids too.
-- Only realms seen where a name sits are cut, so a title keeps its own.
do
    local db = {
        realm = "Realm",
        classes = { ["Ann Stub-Realm"] = "MAGE", ["Kim Lee-"] = "PRIEST" },
        wish = { ["Ann Stub-Realm"] = { [16800] = true }, ["Ann Stub"] = { [1] = true } },
        history = {
            ["Ann Stub-Realm-100"] = {
                id = "Ann Stub-Realm-100",
                host = "Ann Stub-Realm",
                title = "Night Run-Realm", -- typed text that looks like a name
                att = { ["Kim Lee-Other"] = 60, ["Kim Lee"] = 30 },
                items = { ["1"] = { winner = "Kim Lee-Other", s = "item:16800" } },
                log = { { by = "Ann Stub-Realm", name = "Kim Lee-Other" } },
            },
        },
        catalog = { { b = { { i = { { by = { "Ann Stub-Realm", "Kim Lee-" } } } } } } },
    }
    NS.DropRealms(db)
    local rec = db.history["Ann Stub-100"]
    check(db.classes["Ann Stub"] == "MAGE" and db.classes["Kim Lee"] == "PRIEST", "N2: class keys lose the realm")
    check(db.wish["Ann Stub"][1] and not db.wish["Ann Stub-Realm"], "N2: a name saved both ways keeps the newer")
    check(rec and rec.id == "Ann Stub-100" and rec.host == "Ann Stub", "N2: a raid's id and host")
    check(
        rec.att["Kim Lee"] == 60 and rec.items["1"].winner == "Kim Lee",
        "N2: attendance saved both ways keeps the longer"
    )
    check(rec.log[1].by == "Ann Stub" and rec.log[1].name == "Kim Lee", "N2: the officer log")
    check(db.catalog[1].b[1].i[1].by[2] == "Kim Lee", "N2: the Catalogue's seen-by")
    check(
        rec.title == "Night Run-Realm" and rec.items["1"].s == "item:16800",
        "N2: a raid title and other text are kept"
    )
end

local TABS = { "raid", "loot", "history", "stats", "catalog", "versions", "commands", "help" }
for _, tab in ipairs(TABS) do
    check(NS.UI.refresh[tab] ~= nil, "the " .. tab .. " tab has a redraw")
end
-- Click every list row on screen (rows carry a .sel highlight): selecting
-- is what fills the detail lists and their tooltips.
local function clickRows()
    for i = 1, #frames do
        local f = frames[i]
        if f.shown and rawget(f, "sel") and f.scripts.OnClick then
            f.scripts.OnClick(f)
        end
    end
end
local function drawAll(when)
    for _, tab in ipairs(TABS) do
        try("draws " .. tab .. " (" .. when .. ")", function()
            NS.ShowPage(tab)
            runTimers()
            clickRows()
            runTimers()
            hoverAll()
        end)
    end
end
-- Two views: a raider sees Raid, Catalogue, Help and More; whoever runs a
-- raid sees every tab. The tab row as shown, left to right, then the toggle.
local ALL_TABS = "Raid,Loot,History,Stats,Catalogue,Help"
local function tabRow()
    local out, win = {}, nil
    for _, f in ipairs(frames) do
        if rawget(f, "mark") then
            win = f.parent
            out[#out + 1] = f.shown and f.text or nil
        end
    end
    for _, f in ipairs(frames) do
        if f.parent == win and f.shown and (f.text == "More" or f.text == "Less") then
            out[#out + 1] = f.text
        end
    end
    return table.concat(out, ",")
end
-- The tab carrying the gold bar (the open one).
local function litTab()
    local lit
    for _, f in ipairs(frames) do
        lit = rawget(f, "mark") and f.mark.shown and f.text or lit
    end
    return lit
end
-- The tab row while global `name` is `value` (a role), then put back.
local function rowAs(name, value)
    local was = G[name]
    G[name] = value
    NS.Refresh()
    runTimers()
    local row = tabRow()
    G[name] = was
    NS.Refresh()
    runTimers()
    return row
end
try("raider view", function()
    NS.Show()
    runTimers()
    check(tabRow() == "Raid,Catalogue,Help,More" and not NS.FullView(), "a raider sees Raid, Catalogue, Help, More")
    clickButton("More")
    check(tabRow() == ALL_TABS .. ",Less" and NS.FullView(), "More shows every tab")
    check(RaidLootControllerDB.showAll == true, "and is saved")
    clickButton("Less")
    check(tabRow() == "Raid,Catalogue,Help,More" and RaidLootControllerDB.showAll == nil, "Less hides them again")
    local function player(unit)
        return unit == "player"
    end
    check(rowAs("UnitIsGroupLeader", player) == ALL_TABS, "the group leader sees every tab, no More")
    check(rowAs("UnitIsGroupAssistant", player) == ALL_TABS, "so does an assistant")
    check(rowAs("C_GuildInfo", {
        IsGuildOfficer = function()
            return true
        end,
    }) == ALL_TABS, "and a guild officer")
    check(rowAs("IsGuildLeader", function()
        return true
    end) == ALL_TABS, "and the guild leader")
    check(rowAs("C_GuildInfo", {
        IsGuildOfficer = function()
            return "SECRET"
        end,
    }) == "Raid,Catalogue,Help,More", "a secret answer counts as no")
    check(tabRow() == "Raid,Catalogue,Help,More", "the raider view is back")
    -- Made an officer in the guild: the roster event redraws only then.
    G.C_GuildInfo = {
        IsGuildOfficer = function()
            return true
        end,
    }
    fire("GUILD_ROSTER_UPDATE", false)
    runTimers()
    check(tabRow() == ALL_TABS, "a guild rank change shows every tab")
    G.C_GuildInfo = nil
    fire("PLAYER_GUILD_UPDATE", "player")
    runTimers()
    check(tabRow() == "Raid,Catalogue,Help,More", "and losing it hides them")
    -- With the roll card off, the Loot tab is the only place to roll.
    NS.DB.rollCard = false
    NS.Refresh()
    runTimers()
    check(tabRow() == "Raid,Loot,Catalogue,Help,More", "the card off keeps the Loot tab")
    NS.DB.rollCard = nil
    NS.Refresh()
    runTimers()
    -- Help's Open buttons ask for a tab by name: it opens, with the rest.
    NS.ShowPage("history")
    runTimers()
    check(tabRow() == ALL_TABS .. ",Less" and RaidLootControllerDB.showAll, "Open History shows every tab")
    RaidLootControllerDB.showAll = nil
    NS.Refresh()
    runTimers()
    check(tabRow() == "Raid,Catalogue,Help,More" and litTab() == "Raid", "the History page closes with its tab")
    -- A tab left open by a role lost while the window was shut: it reopens on Raid.
    local leader = G.UnitIsGroupLeader
    G.UnitIsGroupLeader = player
    NS.ShowPage("stats")
    runTimers()
    NS.Toggle()
    G.UnitIsGroupLeader = leader
    NS.Toggle()
    check(litTab() == "Raid" and tabRow() == "Raid,Catalogue,Help,More", "reopened without the role: Raid")
    runTimers()
end)
RaidLootControllerDB.showAll = true -- draw every page
drawAll("no raid")
RaidLootControllerDB.showAll = nil
-- The open tab, and only that one, carries the gold bar.
local marked = {}
for _, f in ipairs(frames) do
    local mark = rawget(f, "mark")
    if mark and mark.shown then
        marked[#marked + 1] = f.text
    end
end
check(#marked == 1 and marked[1] == "Help", "only the open tab is marked")
-- A name the game cannot read yet: the demo says so and starts nothing
-- (it once threw "bad NEW" halfway, made-up data swapped in).
try("demo refused without a name", function()
    local me, real = NS.Me, NS.DB
    NS.Me = function() end
    NS.Demo.Toggle()
    NS.Me = me
    check(not NS.Demo.active and NS.DB == real, "no name, no demo, real data kept")
end)
try("demo on", function()
    NS.Demo.Toggle()
    runTimers()
end)
check(NS.Demo.active, "the demo raid is on")
check(NS.FullView() and tabRow() == ALL_TABS, "a demo shows every tab")
do
    local isOfficer, isHost = NS.IsOfficer, NS.IsHost
    NS.IsOfficer = function()
        return false
    end
    NS.IsHost = NS.IsOfficer
    check(NS.FullView(), "even to a player who runs nothing in it")
    NS.IsOfficer, NS.IsHost = isOfficer, isHost
end
try("a replayed undo keeps a trade owed", function()
    local S = NS.S()
    local key = tostring(S.seq + 1)
    NS.DB.owed["Ann Stub"] = { "item:16800" }
    -- A snapshot replays a win taken back earlier with no time on it.
    NS.ApplyOps({ { "ADD", key, "item:16800", "" }, { "AWARD", key, "Ann Stub", "manual", 0 }, { "UNDO", key } })
    check(#NS.DB.owed["Ann Stub"] == 1, "a snapshot's replay of an undone win leaves Ann's trade owed")
    NS.ApplyOps({ { "AWARD", key, "Ann Stub", "manual", GetServerTime() }, { "UNDO", key } })
    check(#(NS.DB.owed["Ann Stub"] or {}) == 0, "a real undo takes it off")
    NS.ApplyOps({ { "CANCEL", key } })
    NS.DB.owed["Ann Stub"] = nil
end)
try("ADD and CANCEL keep the wins cache", function()
    local S, gen = NS.S(), NS.historyGen
    local key = tostring(S.seq + 1)
    NS.ApplyOps({ { "ADD", key, "item:16800", "" } })
    check(S.items[key] ~= nil and NS.historyGen == gen, "an ADD leaves the wins and stats caches alone")
    NS.ApplyOps({ { "CANCEL", key } })
    check(S.items[key].state == "cancelled" and NS.historyGen == gen, "a CANCEL leaves them alone too")
    NS.ApplyOps({ { "PHASE", S.phase == "live" and "ended" or "live" } })
    check(NS.historyGen == gen + 1, "a PHASE still renews them")
    NS.ApplyOps({ { "PHASE", "live" } }) -- the tests below need the raid running
end)
try("roll card", function()
    NS.Refresh()
    runTimers()
    check(NS.UI.cardFrame.shown, "the roll card shows the demo's roll")
    NS.DB.rollCard = false
    NS.Refresh()
    runTimers()
    check(not NS.UI.cardFrame.shown, "/rlc card off hides it")
    NS.DB.rollCard = nil
    -- In a boss fight a roll is not read, and the fight's end wipes rolls.
    local canRoll, fight = NS.Rules.CanRoll, G.C_InstanceEncounter.IsEncounterInProgress
    NS.Rules.CanRoll = function()
        return true
    end
    G.C_InstanceEncounter.IsEncounterInProgress = function()
        return true
    end
    NS.Refresh()
    runTimers()
    local roll, said = NS.UI.cardFrame.buttons[2], false
    for _, f in ipairs(frames) do
        said = said or (type(f.text) == "string" and f.text:find("after the fight", 1, true) ~= nil)
    end
    check(roll.enabled == false and said, "F1: Roll greys in a boss fight, and says when rolls count")
    NS.Rules.CanRoll, G.C_InstanceEncounter.IsEncounterInProgress = canRoll, fight
    NS.Refresh()
    runTimers()
    check(roll.enabled == true, "F1: and comes back after it")
end)
drawAll("demo raid")
try("bug report", function()
    assert(#NS.BugReport() > 100)
end)
try("demo off", function()
    NS.Demo.Toggle()
    runTimers()
end)

-- ---- messages through the real receive path ----------------------------------
local Rules = NS.Rules
local printed = {}
NS.Print = function(fmt, ...)
    printed[#printed + 1] = select("#", ...) > 0 and fmt:format(...) or fmt
end
-- An addon message arriving on a chat channel from a player ("First Surname").
local function hear(op, channel, sender)
    fire("CHAT_MSG_ADDON", "RLCC", Rules.EncodeOp(op), channel, sender)
end
-- What we sent on a channel since the last call, as "KIND third-field" strings.
local function sentOn(channel)
    local out = {}
    for _, m in ipairs(sent) do
        if m.channel == channel then
            for _, op in ipairs(Rules.Decode(m.msg)) do
                out[#out + 1] = op[1] .. (op[3] and op[3] ~= "" and " " .. op[3] or "")
            end
        end
    end
    return table.concat(out, ",")
end
local function reset()
    runTimers()
    sent, printed = {}, {}
    now = now + 1000 -- past every answer and question gap
end

-- In a raid of two (us and Ann) in Molten Core.
group = { { "Tester", "Stub" }, { "Ann", "Stub" } }
instance = { name = "Molten Core", type = "raid", maxPlayers = 40, id = 409 }
try("joins a raid", function()
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
end)
check(NS.roster["Ann Stub"] ~= nil, "the roster knows Ann")
-- A sender can also be spelled "First-Surname".
check(NS.Canon("Ann Stub") == "Ann Stub", "First Surname is Ann")
check(NS.Canon("Ann-Stub", true) == "Ann Stub", "so is First-Surname, even strictly")
check(
    NS.Canon("Ann Stub-SomeRealm") == "Ann Stub" and NS.Canon("Ann-Stub-SomeRealm") == "Ann Stub",
    "and First Surname-Realm, whatever the realm says"
)

-- Who has the addon: the version ping.
reset()
try("version ping", function()
    hear({ "CV", "v1.0.0", "?", "MAGE" }, "GUILD", "Guildie Stub")
    check(NS.versions["Guildie Stub"] == "v1.0.0", "a ping tells us the asker's version")
    check(NS.classHeard["Guildie Stub"] == "MAGE", "and their class, to colour their name")
    hear({ "CV", "v1.0.0", "", "WIZARD" }, "GUILD", "Guildie Stub")
    check(NS.classHeard["Guildie Stub"] == "MAGE", "a class that does not exist is ignored")
    hear({ "CQE", "v1.0.0", "PRIEST" }, "GUILD", "Other Stub")
    check(NS.classHeard["Other Stub"] == "PRIEST", "the login message carries the class too")
    check(sentOn("GUILD") == "", "the answer waits a moment")
    runTimers()
    check(sentOn("GUILD") == "CV" and sentOn("RAID") == "", "a guild ping is answered in the guild")
    check(Rules.Decode(sent[#sent].msg)[1][4] == "ROGUE", "our answer carries our class")
    reset()
    hear({ "CV", "v1.0.0", "?" }, "RAID", "Stranger Stub")
    runTimers()
    check(#sent == 0, "a group ping from outside the roster gets no answer")
    hear({ "CV", "v1.0.0", "?" }, "RAID", "Ann Stub")
    hear({ "CV", "v1.0.0", "?" }, "RAID", "Ann Stub")
    runTimers()
    check(sentOn("RAID") == "CV", "two pings from a raider get one answer")
    reset()
    hear({ "CV", "v1.0.0" }, "GUILD", "Guildie Stub")
    runTimers()
    check(#sent == 0, "a plain version is not answered")
    reset()
    check(NS.AskVersions(), "the timed ask goes out")
    runTimers()
    check(sentOn("RAID") == "CV ?" and sentOn("GUILD") == "", "and is group only")
    check(not NS.AskVersions(true), "asking again at once is refused")
    reset()
    check(NS.AskVersions(true), "a click asks")
    runTimers()
    check(sentOn("GUILD") == "CV ?" and sentOn("RAID") == "CV ?", "the guild as well as the group")
end)

-- Whisper link: only to raiders never heard from, never twice, never in the demo.
-- Our own Yes/No box (NS.Confirm): fn runs on Yes only, with the typed
-- text when it asks for some.
reset()
try("confirm box", function()
    local ran = 0
    NS.Confirm("Sure?", function()
        ran = ran + 1
    end)
    clickButton("No")
    check(ran == 0, "No does not run it")
    NS.Confirm("Sure?", function()
        ran = ran + 1
    end)
    local box
    for _, b in ipairs(frames) do
        box = box or (b.text == "Yes" and b.scripts.OnClick and b.parent)
    end
    -- As the window's child it took the window's strata, under the Import window.
    check(
        box.shown and box.parent == G.UIParent and box.strata == "FULLSCREEN_DIALOG",
        "the box sits over every window"
    )
    clickButton("Yes")
    check(ran == 1, "Yes runs it")
    clickButton("Yes")
    check(ran == 1, "and only once")
end)

reset()
try("whisper link", function()
    group[3] = { "Bob", "Stub" }
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
    local whispers = {}
    G.C_ChatInfo.SendChatMessage = function(_, kind, _, target)
        whispers[#whispers + 1] = kind .. " " .. tostring(target)
    end
    G.UnitIsGroupLeader = function(unit)
        return unit == "raid1"
    end
    fire("GROUP_ROSTER_UPDATE")
    NS.ShowPage("versions")
    runTimers()
    local button
    for _, f in ipairs(frames) do
        if f.text == "Whisper link" then
            button = f
        end
    end
    button.scripts.OnClick(button)
    check(#whispers == 0, "nothing is sent before the Yes click")
    clickButton("Yes")
    -- Ann answered the ping above, so only Bob has no addon.
    check(#whispers == 1 and whispers[1] == "WHISPER Bob Stub", "the link goes to the raider without the addon")
    button.scripts.OnClick(button)
    check(#whispers == 1 and NS.DB.whispered["Bob Stub"], "and not a second time")
    NS.DB.whispered["Bob Stub"] = nil
    NS.Demo.Toggle()
    button.scripts.OnClick(button)
    NS.Demo.Toggle()
    runTimers()
    check(#whispers == 1, "nobody is whispered from the demo raid")
    group[3] = nil
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
end)

-- The catalogue: a kill, drop reports, who gets named, the wishlist line.
reset()
try("catalogue messages", function()
    fire("ENCOUNTER_END", 663, "Lucifron", 1, 40, 1)
    local inst = NS.DB.catalog[409]
    check(inst and inst.b[663].kills == 1 and inst.size == 40, "a kill is counted and the instance gets its size")
    local serverTime = GetServerTime
    GetServerTime = function()
        return serverTime() + 600 -- the echo lands in the next kill-id bucket
    end
    fire("BOSS_KILL", 663, "Lucifron")
    GetServerTime = serverTime
    check(inst.b[663].kills == 1, "BOSS_KILL after ENCOUNTER_END is the same kill")
    fire("BOSS_KILL", 664, "Magmadar")
    check(inst.b[664] and inst.b[664].kills == 1, "BOSS_KILL alone counts a kill")
    fire("ENCOUNTER_END", 663, "Lucifron", 1, 40, 1)
    NS.Wish()[16800] = true
    local cd = { "CD", 409, "Molten Core", 663, "Lucifron", "item:16800", "E663:1", 100 }
    hear(cd, "GUILD", "Ann Stub")
    hear(cd, "RAID", "Stranger Stub")
    check(inst.b[663].i[16800] == nil, "a drop report from the guild channel or a stranger is ignored")
    hear(cd, "RAID", "Ann Stub")
    local rec = inst.b[663].i[16800]
    check(rec and rec.n == 1 and rec.on == 0 and rec.by[1] == "Ann Stub", "a raider's report counts and names them")
    check(#printed == 1 and printed[1]:find("wishlist", 1, true), "a wished item dropping prints one line")
    hear(cd, "RAID", "Ann Stub")
    check(#printed == 1, "the same kill does not print again")
    hear({ "CD", 409, "Molten Core", 663, "Lucifron", "item:16801", "E663:1", 100 }, "RAID", "Ann Stub")
    check(#printed == 1, "an item not wished for prints nothing")
    hear({ "CE", 409, 663, "item:16800", 1, 100 }, "GUILD", "Guildie Stub")
    check(rec.by[2] == "Guildie Stub", "a guild answer names its sender")
    -- Open the instance, pick the boss, then hover its items: the Seen by
    -- and Won by tooltip lines.
    NS.ShowPage("catalog")
    runTimers()
    -- Tree rows of one kind: "size" headings, "inst" rows or "boss" rows.
    local function treeRows(kind)
        local out = {}
        for i = 1, #frames do
            local f = frames[i]
            local row = f.shown and rawget(f, "sel") and rawget(f, "data")
            if type(row) == "table" and (row.size or row.instID) then
                local k = row.size and "size" or (row.bossKey == nil and "inst" or "boss")
                if k == kind then
                    out[#out + 1] = f
                end
            end
        end
        return out
    end
    -- A size heading folds its section away and opens it again.
    local heading = treeRows("size")[1]
    check(heading and #treeRows("inst") == 1, "the 40-man heading and Molten Core are listed")
    heading.scripts.OnClick(heading)
    runTimers()
    check(#treeRows("inst") == 0 and NS.DB.catSizesClosed[40], "clicking the heading folds the section")
    heading.scripts.OnClick(heading)
    runTimers()
    check(#treeRows("inst") == 1 and not NS.DB.catSizesClosed[40], "clicking it again opens it")
    for _, f in ipairs(treeRows("inst")) do
        f.scripts.OnClick(f)
    end
    runTimers()
    for _, f in ipairs(treeRows("boss")) do
        f.scripts.OnClick(f)
    end
    runTimers()
    local items = 0
    for _, f in ipairs(frames) do
        local shownRec = f.shown and rawget(f, "sel") and rawget(f, "data")
        if type(shownRec) == "table" and shownRec.s then
            items = items + 1
            f.scripts.OnEnter(f)
        end
    end
    check(items == 2, "the boss's two items are listed and their tooltips draw")
    -- A folded section holding the picked boss is lit: unlit, the boss in
    -- view was taken for another one still open (seen in game 2026-12-22).
    local size = treeRows("size")[1]
    check(size and not size.sel.shown, "an open section is not lit")
    size.scripts.OnClick(size)
    runTimers()
    check(size.sel.shown == true, "folded with the picked boss inside, its heading is lit")
    size.scripts.OnClick(size)
    runTimers()
    check(not size.sel.shown, "opened again, the boss row is lit instead")
    -- Wish stars: the 6th in one instance is refused; digits search by item ID.
    for i = 1, 5 do
        NS.Catalog.Record(
            NS.DB.catalog,
            409,
            "Molten Core",
            663,
            "Lucifron",
            "item:" .. (17000 + i),
            "E663:w" .. i,
            100
        )
    end
    NS.Refresh()
    runTimers()
    local function pick(id)
        for _, f in ipairs(frames) do
            local d = f.shown and rawget(f, "sel") and rawget(f, "data")
            if type(d) == "table" and d.s == "item:" .. id then
                f.scripts.OnClick(f)
                return
            end
        end
        error("no row " .. id)
    end
    -- A star is the wishlist: none for an item the host would refuse. (The
    -- stub items are cloth chests, and we are a combat rogue.)
    pick(17001)
    runTimers()
    local refused
    local notice0 = NS.Notice
    NS.Notice = function(text)
        refused = text
    end
    clickButton("Wish")
    NS.Notice = notice0
    check(
        not NS.Wish()[17001] and refused and refused:find("doesn't suit", 1, true),
        "W3: no star for an item that doesn't suit your loot spec"
    )
    local suitsMe = NS.Specs.SuitsMe
    NS.Specs.SuitsMe = function()
        return true
    end
    for i = 1, 4 do -- 16800 is starred already
        pick(17000 + i)
        runTimers()
        clickButton("Wish")
        runTimers()
    end
    check(NS.Wish()[17004], "five stars in an instance are allowed")
    NS.Refresh()
    runTimers()
    pick(16801)
    runTimers()
    local noticed
    local notice = NS.Notice
    NS.Notice = function(text)
        noticed = text
    end
    clickButton("Wish")
    NS.Notice = notice
    check(not NS.Wish()[16801], "a 6th star in one instance is refused")
    check(noticed and noticed:find("5 wishes for Molten Core", 1, true), "the refusal names the instance")
    NS.Specs.SuitsMe = suitsMe
    for _, f in ipairs(frames) do
        local hint = rawget(f, "hint")
        if type(hint) == "table" and hint.text == "Search by name or ID" then
            f:SetText("1700")
            f.scripts.OnTextChanged(f)
        end
    end
    runTimers()
    local found = 0
    for _, f in ipairs(frames) do
        local d = f.shown and rawget(f, "sel") and rawget(f, "data")
        if type(d) == "table" and d.s and d.s:find("item:1700", 1, true) then
            found = found + 1
        end
    end
    check(found == 5, "typing digits finds items by ID")
    -- The game's own item tooltip gets the RaidLoot lines.
    local lines = {}
    G.GameTooltip.GetItem = function()
        return "Item", "|cff0070dd|Hitem:16800::::::::60|h[Item]|h|r"
    end
    G.GameTooltip.AddLine = function(_, text)
        lines[#lines + 1] = text
    end
    check(#tooltipCalls == 1, "the item tooltip hook is registered")
    tooltipCalls[1](G.GameTooltip)
    local all = table.concat(lines, "\n")
    check(
        all:find("On your wishlist", 1, true) and all:find("Drops from Lucifron", 1, true),
        "wishlist and drop lines on the item tooltip"
    )
end)

-- The Catalogue's My spec filter reads at most its budget of tooltips a frame.
try("spec filter budget", function()
    local mine, hyper, reads = NS.Specs.Mine, G.C_TooltipInfo.GetHyperlink, 0
    NS.Specs.Mine = function()
        return "WARRIOR.ARMS"
    end
    G.C_TooltipInfo.GetHyperlink = function(...)
        reads = reads + 1
        return hyper(...)
    end
    local budget = { n = 1 }
    local _, wait1 = NS.Specs.SuitsMe("item:777001", budget)
    local ok2, wait2 = NS.Specs.SuitsMe("item:777002", budget)
    check(reads == 1 and budget.n == 0 and not wait1, "spec filter: one tooltip read in the budget")
    check(ok2 and wait2, "spec filter: past the budget an item shows and asks again")
    NS.Specs.SuitsMe("item:777001", budget)
    check(reads == 1, "spec filter: a judged item is not read again")
    NS.Specs.Mine, G.C_TooltipInfo.GetHyperlink = mine, hyper
end)
-- Why can't I?: the real reason twice, then a joke.
reset()
local notice = NS.Notice
NS.Notice = function(text)
    printed[#printed + 1] = text
end
NS.UI.AskWhy("9", "Your class can't use this item.")
NS.UI.AskWhy("9", "Your class can't use this item.")
NS.UI.AskWhy("9", "Your class can't use this item.")
check(#printed == 3 and printed[2] == "Your class can't use this item.", "the real reason, twice")
check(printed[3]:find("real reason", 1, true) ~= nil, "then a joke, pointing at the real reason")
NS.UI.AskWhy("10", "Your class can't use this item.")
check(printed[4] == "Your class can't use this item.", "a new item starts the count again")
-- The fifth click in a row: the whole story in a window, with the rules and
-- links to the source files.
do
    local S, copied = NS.S(), nil
    local showCopy = NS.ShowCopy
    NS.ShowCopy = function(_, text)
        copied = text
    end
    S.items.why = {
        key = "why",
        itemString = "item:16800",
        state = "rolling",
        mode = "normal",
        specs = { ["MAGE.FIRE"] = true },
        rolls = {},
        wants = {},
    }
    for _ = 1, 4 do
        NS.UI.AskWhy("why", "It isn't for your class.")
    end
    check(copied == nil, "four clicks: still the line and the jokes")
    NS.UI.AskWhy("why", "It isn't for your class.")
    check(copied and copied:find("It isn't for your class.", 1, true), "the fifth click opens the window")
    check(
        copied and copied:find("Combat: no, it is cloth and this class takes leather.", 1, true),
        "with the spec rule"
    )
    check(copied and copied:find("/blob/v9.9.9/RLC_Rules.lua", 1, true), "and a link to the rules, at this version")
    S.items.why, NS.ShowCopy = nil, showCopy
end
NS.Notice = notice
-- The guild roster for the bench box: every spelling of a name, the class kept.
do
    local names = { "Ann Stub-Realm", "Bob-Pine", "Cat", "Dee Oak" }
    local classes = { "MAGE", "PRIEST", "ROGUE", "NOTACLASS" }
    rawset(_G, "IsInGuild", function()
        return true
    end)
    rawset(_G, "GetNumGuildMembers", function()
        return #names
    end)
    rawset(_G, "GetGuildRosterInfo", function(i)
        return names[i], nil, nil, nil, nil, nil, nil, nil, nil, nil, classes[i]
    end)
    local g = NS.GuildClasses(true)
    check(g["Ann Stub"] == "MAGE" and g["Bob Pine"] == "PRIEST", "guild names with a realm or a hyphen are read")
    check(g["Cat"] == nil and g["Dee Oak"] == nil, "a bare first name or an unknown class is left out")
end

-- Secret values: every guarded path refuses them without an error, and the
-- host's roll log (for /rlc report) keeps what it saw.
reset()
try("secret values", function()
    local me, t = NS.Me(), tostring(GetServerTime())
    NS.ApplyOps({ { "NEW", me .. "-" .. t, me, "Molten Core", t } })
    check(NS.IsHost(), "we host a raid")
    local log = RaidLootControllerDB.rollLog
    for i = #log, 1, -1 do
        log[i] = nil
    end
    fire("CHAT_MSG_SYSTEM", "SECRET")
    fire("CHAT_MSG_SYSTEM", "SECRET")
    check(#printed == 1 and printed[1]:find("can't be read", 1, true), "a secret roll line is told once")
    check(#log == 1 and log[1].what == "secret" and log[1].n == 2, "a run of secret lines is one log entry")
    fire("CHAT_MSG_SYSTEM", "Ann Stub rolls 42 (1-100)")
    fire("CHAT_MSG_SYSTEM", "Stranger Stub rolls 7 (1-100)")
    fire("CHAT_MSG_SYSTEM", "Ann Stub rolls a die (1-100)")
    fire("CHAT_MSG_SYSTEM", "You are now away.")
    check(#log == 4, "only roll-like lines are logged")
    check(log[2].what == "read" and log[3].what == "outside group" and log[4].what == "no match", "each marked")
    local report = NS.BugReport()
    check(
        report:find("secret x2", 1, true) and report:find("outside group: Stranger", 1, true),
        "the report lists them"
    )
    check(report:find("RLC2 Success, RLCC Success", 1, true), "prefix results by the game's name")
    check(
        report:find(
            "Performance: recent 0.013 ms, fight 0.013 ms, peak 0.0 ms, frames over 5 ms 2; memory 812 KB",
            1,
            true
        ),
        "the addon's cost"
    )
    for i = 1, NS.Loot.ROLL_LOG_MAX + 5 do
        fire("CHAT_MSG_SYSTEM", "Ann Stub rolls " .. i .. " (1-100)")
    end
    check(#log == NS.Loot.ROLL_LOG_MAX, "the log keeps only the last lines")
    -- The other guarded reads: none may throw on a secret.
    fire("UI_INFO_MESSAGE", 0, "SECRET")
    fire("UI_ERROR_MESSAGE", 0, "SECRET")
    fire("CHAT_MSG_WHISPER", "SECRET", "Ann Stub")
    fire("CHAT_MSG_WHISPER", "!rlc reserve 16800", "SECRET")
    fire("CHAT_MSG_ADDON", "RLC2", "SECRET", "RAID", "Ann Stub")
    fire("CHAT_MSG_ADDON", "RLC2", "x", "RAID", "SECRET")
    fire("CHAT_MSG_ADDON", "SECRET", "x", "RAID", "Ann Stub")
    fire("ENCOUNTER_END", "SECRET", "SECRET", 1, 40, 1)
    fire("ENCOUNTER_LOOT_RECEIVED", 663, 16800, "SECRET", 1, "Ann Stub")
    runTimers()
    check(#sent == 0 or sentOn("WHISPER") == "", "a secret whisper gets no answer")
end)

-- Two raids in one group: the other host's updates are kept out, and our
-- host (or the leader) is told once.
reset()
try("second host", function()
    check(NS.IsHost(), "we still host the raid from above")
    local function fromAnn(op)
        fire("CHAT_MSG_ADDON", "RLC2", Rules.EncodeOp(op), "RAID", "Ann Stub")
    end
    fromAnn({ "PHASE", "ended" })
    check(#printed == 0, "another raid ending is not a warning")
    fromAnn({ "PHASE", "live" })
    check(#printed == 1 and printed[1]:find("second raid", 1, true), "another host's update warns")
    fromAnn({ "PHASE", "live" })
    check(#printed == 1, "once per raid and sender")
    check(NS.S().host == NS.Me(), "our raid is untouched")
end)

-- An ended raid stays saved, but its host is no officer any more: solo loot
-- must not pop the window up.
reset()
try("ended raid", function()
    check(NS.IsOfficer(), "the live host is an officer")
    NS.ApplyOps({ { "PHASE", "ended" } })
    check(not NS.IsOfficer(), "the host of an ended raid is not")
end)

-- A new raid: the host sees the setup checklist, and Options holds the
-- settings that left the page (roll timer among them).
reset()
try("setup checklist and options", function()
    NS.ApplyOps({ { "NEW", NS.Me() .. "-" .. now, NS.Me(), "Setup", now } }, true)
    NS.ShowPage("raid")
    runTimers()
    check(NS.IsHost() and NS.S().phase == "reserve", "a new raid in reserves, hosted by us")
    local function onScreen(pattern)
        for _, f in ipairs(frames) do
            if type(f.text) == "string" and f.text:find(pattern) then
                return true
            end
        end
    end
    check(onScreen("Master Looter") and onScreen("in the group have the addon"), "the host's checklist shows")
    clickButton("Options...")
    check(onScreen("^Roll timer$"), "Options lists the roll timer")
end)

local function fromAnn(prefix, op)
    fire("CHAT_MSG_ADDON", prefix, Rules.EncodeOp(op), "RAID", "Ann Stub")
end
-- What we sent with `prefix` since the last reset, as "KIND second-field".
-- A packed snapshot counts once its last piece went out.
local function sentWith(prefix)
    local out, buf = {}, {}
    for _, m in ipairs(sent) do
        if m.prefix == prefix then
            local ops = m.msg:byte(1) ~= 2 and Rules.Decode(m.msg)
                or Rules.AddPiece(buf, m.msg, G.C_EncodingUtil.DecompressString)
                or {}
            for _, op in ipairs(ops) do
                out[#out + 1] = op[1] .. (op[2] and op[2] ~= "" and " " .. op[2] or "")
            end
        end
    end
    return table.concat(out, ",")
end
-- The send ticker until every queue is empty: a raid takes many messages.
local function drain()
    for _ = 1, 400 do
        runTimers()
    end
end
local function printedHas(text)
    for _, line in ipairs(printed) do
        if line:find(text, 1, true) then
            return true
        end
    end
end

-- Wishlists: our Catalogue stars for the raid's instance are our list; the
-- Raid tab adds and takes off; Ask for wishlists nudges every raider.
reset()
try("wishlist, hosting", function()
    local S, me = NS.S(), NS.Me()
    -- Every stub item suits us, here and on the host's check.
    local suitsMe, describe = NS.Specs.SuitsMe, NS.Specs.DescribeItem
    NS.Specs.SuitsMe = function()
        return true
    end
    NS.Specs.DescribeItem = function()
        return 0, ""
    end
    local said
    local shown = NS.Notice
    NS.Notice = function(text)
        said = text
    end
    -- Outside, a raid named "Setup" has no instance yet: nothing to send.
    instance = nil
    NS.ApplyOps({ { "RES", me, "" } }, true)
    NS.Specs.Report(true) -- our spec on record: a later SPEC can't sync for us
    runTimers()
    check(NS.WishesOpen(S) and NS.RaidInstance(S) == nil, "W4: an open raid, not placed yet")
    check(#Rules.WishList(S, me) == 0, "W4: takes no stars")
    -- Inside Molten Core it has one: our stars there become our wishlist.
    instance = { name = "Molten Core", type = "raid", maxPlayers = 40, id = 409 }
    fire("PLAYER_ENTERING_WORLD", false, false)
    runTimers()
    check(NS.RaidInstance(S) == 409, "W4: placed by the raid instance we are in")
    local mc = NS.Catalog.WishesIn(NS.DB.catalog, NS.Wish(), 409)
    local list = function()
        return table.concat(Rules.WishList(S, me), ",")
    end
    check(#mc == 5 and list() == table.concat(mc, ","), "W4: our stars there are our wishlist")
    NS.ShowPage("raid")
    runTimers()
    local function wishButton(id)
        for _, f in ipairs(frames) do
            if f.shown and rawget(f, "label") and rawget(f, "id") == id then
                return f
            end
        end
    end
    local b = wishButton(mc[1])
    check(b ~= nil and b.label.text:find("item:" .. mc[1], 1, true), "W5: the Raid tab lists each item")
    b.scripts.OnClick(b)
    runTimers()
    check(not NS.Wish()[mc[1]] and #Rules.WishList(S, me) == 4, "W5: a click takes it off and unstars it")
    local box
    for _, f in ipairs(frames) do
        local hint = rawget(f, "hint")
        box = box or (type(hint) == "table" and hint.text == "Item link, ID or name" and f)
    end
    -- Names not loaded yet are asked for as the box gets focus.
    local info0, load, loaded = G.C_Item.GetItemInfo, G.C_Item.RequestLoadItemDataByID, {}
    G.C_Item.GetItemInfo = function(x)
        if tostring(x):find("^item:16801") then
            return nil
        end
        return info0(x)
    end
    G.C_Item.RequestLoadItemDataByID = function(id)
        loaded[id] = true
    end
    box.scripts.OnEditFocusGained(box)
    G.C_Item.GetItemInfo, G.C_Item.RequestLoadItemDataByID = info0, load
    check(loaded[16801], "W5: focus on the box asks the game for Catalogue names not loaded")
    box:SetText("Item item:16801") -- the stub's name for it
    clickButton("Add")
    runTimers()
    check(Rules.Wished(S, me, 16801) and NS.Wish()[16801], "W5: a name from the Catalogue goes on, starred")
    box:SetText("item:1700")
    clickButton("Add")
    local asked
    for _, f in ipairs(frames) do
        asked = asked or f.text == "Which one?" -- only this pick list says it
    end
    check(asked and #Rules.WishList(S, me) == 5, "W5: a name that fits several asks which one")
    box:SetText("19019")
    clickButton("Add")
    check(said and said:find("full", 1, true) and not NS.Wish()[19019], "W5: a sixth is refused")
    NS.Unstar({ 17004 })
    box:SetText("19019")
    clickButton("Add")
    runTimers()
    check(Rules.Wished(S, me, 19019) and NS.Wish()[19019], "W5: an ID from another raid goes on, starred")
    fire("PLAYER_ENTERING_WORLD", false, false)
    runTimers()
    check(Rules.Wished(S, me, 19019) and #Rules.WishList(S, me) == 5, "W5: and stays through the next sync")
    -- A name the Catalogue lacks, but the game knows (seen in a link).
    NS.Unstar({ 19019 })
    runTimers()
    local info = G.C_Item.GetItemInfo
    G.C_Item.GetItemInfo = function(x)
        if x == "Gleaming Test Sword" then
            return "Gleaming Test Sword", "|cffa335ee|Hitem:19020::::::::60:::::|h[Gleaming Test Sword]|h|r"
        end
        return info(x)
    end
    box:SetText("Gleaming Test Sword")
    clickButton("Add")
    runTimers()
    G.C_Item.GetItemInfo = info
    check(Rules.Wished(S, me, 19020), "W5: a name the game knows goes on, Catalogue or not")
    -- An item given by whisper (a raider without the addon).
    reset()
    local whispers = {}
    local chat, guid, instant = G.C_ChatInfo.SendChatMessage, G.UnitGUID, G.C_Item.GetItemInfoInstant
    G.C_ChatInfo.SendChatMessage = function(text)
        whispers[#whispers + 1] = text
    end
    G.UnitGUID = function(unit)
        return unit == "raid2" and "Player-Ann" or nil
    end
    G.C_Item.GetItemInfoInstant = function()
        return 1, "Misc", "Junk", "", 134400, 15, 0 -- not gear: suits anyone
    end
    local function whisper(text)
        now = now + 10
        fire("CHAT_MSG_WHISPER", text, "Ann Stub", "", "", "", "", 0, 0, "", 0, 0, "Player-Ann")
    end
    whisper("!rlc wish 16800")
    whisper("!rlc reserve 16801")
    check(Rules.Wished(S, "Ann Stub", 16800) and Rules.Wished(S, "Ann Stub", 16801), "W6: !rlc wish adds, reserve too")
    check(whispers[2] and whispers[2]:find("(2 of 5)", 1, true), "W6: the answer counts the list")
    whisper("!rlc clear")
    check(#Rules.WishList(S, "Ann Stub") == 0, "W6: !rlc clear empties it")
    G.C_ChatInfo.SendChatMessage, G.UnitGUID, G.C_Item.GetItemInfoInstant = chat, guid, instant
    -- Ask for wishlists: we asked, so no window for us; the group hears it.
    reset()
    clickButton("Ask for wishlists")
    drain()
    check(sentOn("RAID"):find("ASKWISH " .. me, 1, true) and S.wishAsk, "W7: the ask goes to the group")
    check(printedHas("Asked everyone"), "W7: and the asker is told it went out")
    clickButton("Ask for wishlists")
    check(said and said:find("less than a minute", 1, true), "W7: once a minute")
    -- Ann (an officer) asks through us: our list is full, so a chat line.
    NS.ApplyOps({ { "ASKWISH", now, "Ann Stub" } }, true)
    runTimers()
    check(printedHas("Yours (5 of 5)"), "W7: a raider with a wishlist gets one chat line")
    -- Emptied, the next ask opens the window over the main one.
    NS.Unstar(Rules.WishList(S, me))
    now = now + 61 -- past the gap after the ask above
    local before = #frames
    NS.ApplyOps({ { "ASKWISH", now, "Ann Stub" } }, true)
    runTimers()
    local win
    for i = before + 1, #frames do
        win = win or (frames[i].strata == "DIALOG" and frames[i])
    end
    check(win and win.shown and win.parent == G.UIParent, "W7: an empty wishlist gets the window, on UIParent")
    local row
    for i = before + 1, #frames do
        local d = frames[i].shown and rawget(frames[i], "data")
        row = row or (type(d) == "table" and d.id and frames[i])
    end
    check(row ~= nil, "W7: it lists the instance's drops")
    row.scripts.OnClick(row)
    runTimers()
    check(Rules.Wished(S, me, row.data.id), "W7: a click stars it and it goes on the list")
    win:Hide()
    printed = {}
    NS.ApplyOps({ { "ASKWISH", now, "Ann Stub" } }, true)
    runTimers()
    local again = not not win.shown
    for _, line in ipairs(printed) do
        again = again or line:find("asks everyone", 1, true) ~= nil
    end
    check(not again, "W7: a second ask within a minute does nothing on our copy")
    win:Show()
    hoverAll()
    -- Ann's list with one item the host can't take: the rest counts, and
    -- only she is told what was left off.
    local known = G.C_Item.GetItemInfoInstant
    G.C_Item.GetItemInfoInstant = function(id)
        if tostring(id):match("%d+") == "4040" then
            return nil
        end
        return known(id)
    end
    sent = {}
    fromAnn("RLC2", { "?RES", "17003,4040" })
    drain()
    G.C_Item.GetItemInfoInstant = known
    check(
        Rules.Wished(S, "Ann Stub", 17003) and not Rules.Wished(S, "Ann Stub", 4040),
        "W10: a list with one item the host can't take keeps the rest"
    )
    local told
    for _, m in ipairs(sent) do
        for _, op in ipairs(Rules.Decode(m.msg)) do
            told = told or (op[1] == "ERR" and op[2] == "Ann Stub" and op[3]:find("Left off your wishlist", 1, true))
        end
    end
    check(told, "W10: and tells her which was left off")
    -- The first item up closes wishlists, and the window with them.
    NS.ApplyOps({ { "ADD", tostring(S.seq + 1), "item:16800" } }, true)
    runTimers()
    check(not win.shown, "W7: the window closes when wishlists do")
    local sends = #sent
    NS.Unstar({ row.data.id })
    runTimers()
    check(#sent == sends and Rules.Wished(S, me, row.data.id), "W4: after the lock a star change sends nothing")
    NS.Specs.SuitsMe, NS.Specs.DescribeItem, NS.Notice = suitsMe, describe, shown
end)

-- Not the host: the stars go as a request, once.
reset()
try("wishlist, raiding", function()
    local t = GetServerTime()
    local suitsMe = NS.Specs.SuitsMe
    NS.Specs.SuitsMe = function()
        return true
    end
    NS.ApplyOps({ { "NEW", "Ann Stub-" .. t, "Ann Stub", "Molten Core week 3", t } })
    instance = nil -- outside: the raid's name says where it is
    check(not NS.IsHost() and NS.RaidInstance(NS.S()) == 409, "W8: a raid named for its instance")
    NS.Star(17002)
    runTimers()
    drain()
    check(sentWith("RLC2"):find("?RES", 1, true), "W8: a star goes to the host as the whole list")
    sent = {}
    NS.SyncWishes()
    drain()
    check(not sentWith("RLC2"):find("?RES", 1, true), "W8: and not again while the answer is on its way")
    -- The host never answered (the request was dropped): its check-in
    -- sends it again; once it refused (ERR), it waits for a change.
    now = now + 11
    sent = {}
    fromAnn("RLC2", { "BEAT", Rules.Digest(NS.S()) })
    drain()
    check(sentWith("RLC2"):find("?RES", 1, true), "W8: the host's check-in sends an unanswered list again")
    fromAnn("RLC2", { "ERR", NS.Me(), "That item doesn't suit your class or loot spec." })
    now = now + 11
    sent = {}
    fromAnn("RLC2", { "BEAT", Rules.Digest(NS.S()) })
    drain()
    check(not sentWith("RLC2"):find("?RES", 1, true), "W8: a refused list waits for a change")
    -- An item the host holds for us with no star here (a whispered list,
    -- an old reserve, a reinstall) is kept and starred, not dropped.
    now = now + 11
    sent = {}
    NS.ApplyOps({ { "RES", NS.Me(), "17002,17010" } })
    drain()
    check(NS.Wish()[17010] and not sentWith("RLC2"):find("?RES", 1, true), "W8: the host's item gets a star")
    NS.Unstar({ 17010 })
    drain()
    check(sentWith("RLC2"):find("?RES 17002", 1, true), "W8: taken off by hand, it goes")
    sent = {}
    NS.ApplyOps({ { "PHASE", "live", t } })
    now = now + 60
    NS.Star(17003)
    drain()
    check(NS.Wish()[17003] and not sentWith("RLC2"):find("?RES", 1, true), "W8: once the raid starts, nothing is sent")
    instance = { name = "Molten Core", type = "raid", maxPlayers = 40, id = 409 }
    NS.Specs.SuitsMe = suitsMe
    NS.ApplyOps({ { "NEW", NS.Me() .. "-" .. now, NS.Me(), "Setup", now } }, true)
end)

-- Group demo: the leader's made-up raid reaches the group on its own
-- prefix (RLCD). Real raids, the catalogue and older copies never see it.
reset()
try("group demo, hosting", function()
    local real, realS = NS.DB, NS.S()
    G.UnitIsGroupLeader = function(unit)
        return unit == "raid1" or unit == "player"
    end
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
    -- Never over a running raid: its host would stop running it.
    realS.phase = "live"
    SlashCmdList.RAIDLOOTCONTROLLER("groupdemo")
    check(not NS.Demo.active, "no group demo while a raid is running")
    realS.phase = "reserve"
    sent = {}
    SlashCmdList.RAIDLOOTCONTROLLER("groupdemo")
    runTimers()
    check(NS.Demo.active and NS.Demo.group == NS.Me() and NS.DB ~= real, "the leader's group demo is on")
    check(NS.IsHost() and NS.S() ~= realS, "and they host its made-up raid")
    check(NS.S().phase == "reserve" and next(NS.S().items) == nil, "with wishlists open and no loot yet")
    check(sentWith("RLCD") == "DEMO on" and sentWith("RLC2") == "", "the group is asked on the demo prefix only")
    sent = {}
    now = now + 30
    drain()
    check(sentWith("RLCD") == "DEMO again", "the host asks again while a member has not joined")
    sent, printed = {}, {}
    fromAnn("RLCD", { "DEMO", "join" })
    check(printedHas("joined the group demo"), "the host hears who joined")
    drain()
    check(sentWith("RLCD"):find("NEW " .. NS.S().id .. ",", 1, true) == 1, "and sends them the raid at once")
    local piecesSent = 0
    for _, m in ipairs(sent) do
        piecesSent = piecesSent + (m.msg:byte(1) == 2 and 1 or 0)
    end
    check(piecesSent > 0, "packed, in pieces")
    sent = {}
    now = now + 30
    drain()
    check(sentWith("RLCD") == "", "and asks no more once everyone joined")
    beats = {}
    now = now + 61
    drain()
    check(#beats == 1 and beats[1].prefix == "RLCD", "the host sends its fingerprint once a minute")
    check(Rules.Decode(beats[1].msg)[1][2] == Rules.Digest(NS.S()), "of the raid as it is")
    -- A join sent again and again gets no quick resend, and one line.
    sent, printed = {}, {}
    now = now + 10
    fromAnn("RLCD", { "DEMO", "join" })
    drain()
    check(sentWith("RLCD") == "" and not printedHas("joined"), "a repeated join is not answered at once")
    local zlib = G.C_EncodingUtil
    G.C_EncodingUtil = nil -- a client without compression sends plain ops
    reset()
    drain()
    G.C_EncodingUtil = zlib
    check(sentWith("RLCD"):find("NEW", 1, true) == 1, "only at the normal pace")
    check(sent[1] and sent[1].msg:byte(1) ~= 2, "plain, without the client's compression")
    sent = {}
    fromAnn("RLCD", { "?SPEC", "ROGUE.ASSA" })
    drain()
    check(sentWith("RLCD") == "SPEC Ann Stub", "a request runs and is answered on the demo prefix")
    check(NS.S().specs["Ann Stub"] == "ROGUE.ASSA", "the joiner's spec is on record")
    local chest = G.C_Item.GetItemInfoInstant
    G.C_Item.GetItemInfoInstant = function() -- a ring: it suits a rogue
        return 1, "Armor", "Miscellaneous", "INVTYPE_FINGER", 134400, 4, 0
    end
    fromAnn("RLCD", { "?RES", "19140" })
    drain()
    G.C_Item.GetItemInfoInstant = chest
    check(Rules.Wished(NS.S(), "Ann Stub", 19140), "the joiner's wishlist is on record")
    printed = {}
    NS.Act("PHASE", "live")
    runTimers()
    drain()
    local missing, wished = {}, false
    for _, keys in pairs(Rules.CLASS_SPECS) do
        for _, key in ipairs(keys) do
            local found
            for _, item in pairs(NS.S().items) do
                found = found or (item.state == "pending" and item.specs and item.specs[key])
            end
            missing[#missing + 1] = not found and key or nil
        end
    end
    for _, item in pairs(NS.S().items) do
        wished = wished or item.itemID == 19140
    end
    check(
        next(Rules.CLASS_SPECS) and #missing == 0,
        "Start raid: every spec has a waiting item: " .. table.concat(missing, ",")
    )
    check(wished and NS.S().active == nil, "and what a joiner wished for, with nothing up yet")
    check(printedHas("a boss died"), "and the host is told where the loot is")
    check(sentWith("RLCD"):find("ADD", 1, true), "the loot goes to the joiners")
    local count = #NS.S().order
    NS.Demo.OnLive()
    check(#NS.S().order == count, "and drops only once")
    -- Real players' /rolls: the report keeps them, marked.
    local log = RaidLootControllerDB.rollLog
    for i = #log, 1, -1 do
        log[i] = nil
    end
    fire("CHAT_MSG_SYSTEM", "Ann Stub rolls 42 (1-100)")
    check(#log == 1 and log[1].what == "read" and log[1].demo, "a group demo's roll line is logged")
    check(NS.BugReport():find("(group demo) read", 1, true), "and marked in the report")
    reset()
    fromAnn("RLC2", { "?SPEC", "ROGUE.ASSA" })
    fromAnn("RLCC", { "CD", 409, "Molten Core", 663, "Lucifron", "item:16802", "E663:9", 100 })
    drain()
    check(#sent == 0, "real raid and catalogue messages are ignored")
    check(real.catalog[409].b[663].i[16802] == nil, "the real catalogue is untouched")
    reset()
    SlashCmdList.RAIDLOOTCONTROLLER("demo")
    drain()
    check(not NS.Demo.active and NS.Demo.group == nil and NS.DB == real, "/rlc demo ends it")
    check(NS.S() == realS, "the real raid is back")
    check(sentWith("RLCD") == "DEMO off", "and the group is told it is over")
    -- Started again (after a /reload), it is a new raid, not a resend.
    local serverTime, ids = GetServerTime, {}
    for i = 1, 2 do
        GetServerTime = function()
            return serverTime() + i * 60
        end
        SlashCmdList.RAIDLOOTCONTROLLER("groupdemo")
        ids[i] = NS.S().id
        SlashCmdList.RAIDLOOTCONTROLLER("demo")
    end
    GetServerTime = serverTime
    drain()
    check(ids[1] ~= ids[2], "each group demo raid has its own id")
end)

reset()
try("group demo, joining", function()
    local real, realS = NS.DB, NS.S()
    fromAnn("RLCD", { "DEMO", "on" })
    clickButton("Yes")
    check(not NS.Demo.active, "an invite from a player who does not lead is ignored")
    G.UnitIsGroupLeader = function(unit)
        return unit == "raid2"
    end
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
    -- Not while a raid is running, and not once the host has ended it.
    realS.phase = "live"
    fromAnn("RLCD", { "DEMO", "on" })
    clickButton("Yes")
    check(not NS.Demo.active and printedHas("not asked"), "no Join box while a raid is running")
    realS.phase = "reserve"
    reset()
    fromAnn("RLCD", { "DEMO", "on" })
    fromAnn("RLCD", { "DEMO", "off" })
    clickButton("Yes")
    check(not NS.Demo.active and printedHas("has ended"), "a Yes after the host ended it joins nothing")
    reset()
    fromAnn("RLCD", { "DEMO", "on" })
    check(not NS.Demo.active, "the leader's invite asks first")
    clickButton("Yes")
    drain()
    check(NS.Demo.active and NS.Demo.group == "Ann Stub" and NS.DB ~= real, "Yes joins it")
    check(not NS.FullView(), "a joiner sees the raider view, as in a real raid")
    check(NS.S() == nil and next(NS.DB.history) ~= nil, "with the demo history, and no raid until the host sends it")
    check(sentWith("RLCD") == "DEMO join" and sentWith("RLC2") == "", "the host is told, on the demo prefix only")
    reset()
    local t = GetServerTime() - 600
    local id = "Ann Stub-" .. t
    -- The raid comes packed, in pieces, and counts once the last is in,
    -- whatever order they came in.
    local new = { Rules.EncodeOp({ "NEW", id, "Ann Stub", "Barrow Deeps (demo)", t }) }
    local packed = Rules.Pieces(new, G.C_EncodingUtil.CompressString, "7", 40)
    check(#packed >= 3, "a packed raid comes in pieces")
    for i = #packed, 2, -1 do
        fire("CHAT_MSG_ADDON", "RLCD", packed[i], "RAID", "Ann Stub")
    end
    check(NS.S() == nil, "not before its last piece")
    fire("CHAT_MSG_ADDON", "RLCD", packed[1], "RAID", "Ann Stub")
    -- The raider view takes wishlists, and the host's ask reaches it.
    NS.ShowPage("raid")
    runTimers()
    local label
    for _, f in ipairs(frames) do
        label = label or (f.shown and type(f.text) == "string" and f.text:find("^2%. Your wishlist %(") and f)
    end
    check(label and not NS.FullView(), "W9: a joiner's Raid tab takes a wishlist without More")
    local early = sentWith("RLCD") -- our spec went in at once (nothing up yet)
    fromAnn("RLCD", { "ASKWISH", t, "Ann Stub" })
    runTimers()
    local win
    for i = 1, #frames do
        win = win or (frames[i].strata == "DIALOG" and frames[i].shown and frames[i])
    end
    check(win, "W9: and the host's ask opens the wishlist window")
    if win then
        clickButton("Done")
    end
    fromAnn("RLCD", { "PHASE", "live", t })
    fromAnn("RLCD", { "ADD", "1", "item:16800" })
    check(NS.S() and NS.S().id == id and NS.S().items["1"], "the host's raid arrives")
    sent = {}
    now = now + 31
    fromAnn("RLCD", { "BEAT", Rules.Digest(NS.S()) })
    drain()
    check(not sentWith("RLCD"):find("?SYNC", 1, true), "a matching fingerprint asks nothing")
    -- A fingerprint that waited on a throttle, packed before newer ops.
    now = now + 31
    local later = Rules.EncodeOp({ "ADD", tostring(NS.S().seq + 1), "item:16801" })
    fire("CHAT_MSG_ADDON", "RLCD", Rules.EncodeOp({ "BEAT", "1" }) .. "^" .. later, "PARTY", "Ann Stub")
    drain()
    check(not sentWith("RLCD"):find("?SYNC", 1, true), "a fingerprint older than ops after it is not compared")
    fromAnn("RLCD", { "BEAT", "1" })
    drain()
    check(sentWith("RLCD"):find("?SYNC", 1, true), "one that differs asks for the raid again")
    check(NS.S().id == id, "and keeps the raid meanwhile")
    beats = {}
    now = now + 61
    drain()
    check(#beats == 0, "a raider's copy sends no fingerprint")
    -- A real raid started meanwhile goes to neither copy.
    fromAnn("RLC2", { "NEW", "Ann Stub-" .. (t + 1), "Ann Stub", "Real", t + 1 })
    check(NS.S().id == id and real.session == realS, "a real raid's ops are ignored in the demo")
    -- Only the demo's host starts its raid, even on the demo prefix.
    group[3] = { "Bob", "Stub" }
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
    local bobID = "Bob Stub-" .. t
    fire("CHAT_MSG_ADDON", "RLCD", Rules.EncodeOp({ "NEW", bobID, "Bob Stub", "Mine", t }), "RAID", "Bob Stub")
    check(NS.S().id == id, "another group member can't replace the demo raid")
    local bobNew = { Rules.EncodeOp({ "NEW", bobID, "Bob Stub", "Mine", t }) }
    fire(
        "CHAT_MSG_ADDON",
        "RLCD",
        Rules.Pieces(bobNew, G.C_EncodingUtil.CompressString, "1", 250)[1],
        "RAID",
        "Bob Stub"
    )
    check(NS.Net.Dropped():find("piece not from a host", 1, true), "nor send a packed raid, unread")
    local junk = Rules.Pieces(bobNew, function(s)
        return "X" .. s
    end, "2", 250)
    fire("CHAT_MSG_ADDON", "RLCD", junk[1], "RAID", "Ann Stub")
    check(NS.S().id == id and NS.Net.Dropped():find("snapshot unreadable", 1, true), "a damaged packed raid is refused")
    group[3] = nil
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
    drain()
    NS.Act("WANT", "1")
    drain()
    local out = sentWith("RLCD")
    check(
        (early .. out):find("?SPEC", 1, true) and out:find("?WANT 1", 1, true),
        "our spec and clicks go to the demo host"
    )
    check(sentWith("RLC2") == "", "and never to a real raid")
    for _ = 1, 3 do
        sent = {}
        now = now + 31
        fromAnn("RLCD", { "BEAT", "1" })
        drain()
    end
    check(not sentWith("RLCD"):find("?SYNC", 1, true), "but only three times per raid")
    reset()
    fromAnn("RLCD", { "DEMO", "on" })
    drain()
    check(sentWith("RLCD") == "DEMO join", "our host asking again (after a reload) gets a fresh join")
    reset()
    fromAnn("RLCD", { "DEMO", "off" })
    check(not NS.Demo.active and NS.DB == real and NS.S() == realS, "the host ending it brings our data back")
    check(printedHas("ended the group demo"), "and says so")
    -- A pull that started the real raid: no Join box after it.
    reset()
    G.InCombatLockdown = function()
        return true
    end
    fromAnn("RLCD", { "DEMO", "on" })
    realS.phase = "live"
    G.InCombatLockdown = function()
        return false
    end
    local confirm, asked = NS.Confirm, false
    NS.Confirm = function()
        asked = true
    end
    fire("PLAYER_REGEN_ENABLED")
    NS.Confirm = confirm
    check(not asked and not NS.Demo.active, "no Join box after a pull that started the real raid")
    realS.phase = "reserve"
    -- Mid-fight the Join box waits for the fight to end.
    reset()
    G.InCombatLockdown = function()
        return true
    end
    fromAnn("RLCD", { "DEMO", "on" })
    clickButton("Yes")
    check(not NS.Demo.active and printedHas("after this fight"), "no Join box mid-fight")
    G.InCombatLockdown = function()
        return false
    end
    fire("PLAYER_REGEN_ENABLED")
    clickButton("Yes")
    check(NS.Demo.group == "Ann Stub", "it asks once the fight ends")
    -- The host leaving the group ends it too.
    group[2] = nil
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
    check(not NS.Demo.active and NS.DB == real, "the host leaving the group ends it")
    group[2] = { "Ann", "Stub" }
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
    -- The repeated invite: a box only for a copy that missed the first one.
    confirm, asked = NS.Confirm, nil
    NS.Confirm = function()
        asked = true
    end
    reset()
    fromAnn("RLCD", { "DEMO", "again" })
    check(not asked, "a repeated invite after one we saw asks nothing")
    group[3] = { "Bob", "Stub" }
    G.UnitIsGroupLeader = function(unit)
        return unit == "raid3"
    end
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
    reset()
    fire("CHAT_MSG_ADDON", "RLCD", Rules.EncodeOp({ "DEMO", "again" }), "RAID", "Bob Stub")
    check(asked and NS.Demo.invite == "Bob Stub", "one we missed asks as the first would")
    NS.Confirm = confirm
    fire("CHAT_MSG_ADDON", "RLCD", Rules.EncodeOp({ "DEMO", "off" }), "RAID", "Bob Stub")
    group[3] = nil
    G.UnitIsGroupLeader = function(unit)
        return unit == "raid2"
    end
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
end)

-- A send the server refuses: throttles wait longer each time and send the
-- same message again; an error three times in a row gives that message up,
-- so it can't block every later one.
reset()
try("refused sends", function()
    sendResult = 3 -- AddonMessageThrottle
    NS.Net.Queue({ "PING", "a" })
    drain()
    check(#sent == 1, "a throttled send waits")
    now = now + 1.5
    drain()
    check(#sent == 2 and sent[2].msg == sent[1].msg, "then tries the same message again")
    now = now + 1.5
    drain()
    check(#sent == 2, "and waits longer the next time")
    sendResult = 0
    now = now + 1
    drain()
    check(#sent == 3 and sent[3].msg == sent[1].msg, "until it goes")
    check(NS.Net.Status():find("RLC2 code 3, 0 given up", 1, true), "the report names the refusal")
    sent = {}
    sendResult = 9 -- GeneralError
    NS.Net.Queue({ "PING", "b" }) -- one message each (ops queued together share one)
    drain()
    NS.Net.Queue({ "PING", "c" })
    drain()
    check(#sent == 6, "three tries each, then the next message")
    check(sent[1].msg == sent[3].msg and sent[4] and sent[4].msg ~= sent[3].msg, "in order")
    check(NS.Net.Status():find("RLC2 code 9, 2 given up", 1, true), "the report counts what was given up")
    sendResult = 0
    sent = {}
    NS.Net.Queue({ "PING", "d" })
    drain()
    check(#sent == 1, "a later message goes at once")
    -- The two catalogue lanes share a prefix: the group lane's sends going
    -- through must not keep a stuck guild message retrying.
    guilded, sent = true, {}
    sendResult = function(_, _, channel)
        return channel == "GUILD" and 9 or 0
    end
    NS.Net.QueueCatalog({ "PING", "g" }, "GUILD")
    for i = 1, 6 do
        NS.Net.QueueCatalog({ "PING", "r" .. i }, "GROUP")
        for _ = 1, 8 do
            runTimers()
        end
    end
    drain()
    local guildTries = 0
    for _, m in ipairs(sent) do
        guildTries = guildTries + (m.channel == "GUILD" and 1 or 0)
    end
    check(guildTries == 3 and #sent == 9, "a stuck guild message gives up after three tries, the group lane sends")
    sendResult = 0
    -- A loading screen (not a login or reload) holds sends 5 s.
    sent = {}
    fire("PLAYER_ENTERING_WORLD", false, false)
    NS.Net.Queue({ "PING", "e" })
    drain()
    check(#sent == 0, "nothing goes right after a loading screen")
    now = now + 5
    drain()
    check(#sent == 1, "then it goes")
    -- An event name this client lacks is noted, and later setup still runs.
    NS.On("BAD_EVENT", function() end)
    check(NS.badEvents[#NS.badEvents] == "BAD_EVENT", "an unknown event does not throw")
    check(#NS.badEvents == 1, "an event with several handlers is not listed as refused")
    check(NS.BugReport():find("Events refused: BAD_EVENT", 1, true), "and the report names it")
end)

-- History: raids from a sheet come in, and each raid goes out as Discord
-- text or CSV.
reset()
try("history import and export", function()
    local before = #frames
    clickButton("Import raids...")
    local win
    for i = before + 1, #frames do
        win = win or (frames[i].box and frames[i])
    end
    check(win and win.shown, "Import raids opens the paste window")
    win.box:SetText("nonsense")
    clickButton("Import")
    check(printedHas("first line must name the columns"), "junk is refused with the reason")
    local rows = { "Date,Raid,Kind,Player,Class,Item ID,How,Roll" }
    for i = 1, 10 do
        rows[#rows + 1] = "2026-11-02,Molten Core,,P" .. i .. " Stub,MAGE,,,"
    end
    rows[#rows + 1] = "2026-11-02,Molten Core,won,P1 Stub,MAGE,16800,roll,93"
    rows[#rows + 1] = "2026-11-02,Molten Core,,Not A Name,,,,"
    reset()
    win.box:SetText(table.concat(rows, "\n"))
    clickButton("Import")
    check(printedHas("Skipped line 13"), "a bad line is named in chat")
    check(NS.DB.history["import:2026-11-02:molten core:409"] == nil, "nothing is saved before Yes")
    clickButton("Yes")
    local rec = NS.DB.history["import:2026-11-02:molten core:409"]
    check(rec and rec.imported and rec.items["1"].winner == "P1 Stub", "Yes adds the raid to History")
    check(NS.DB.classes["P2 Stub"] == "MAGE" and not win.shown, "with classes, and the window closes")
    check(printedHas("Imported 1 raid into History."), "and says so")
    NS.ShowPage("history")
    runTimers()
    local copied
    local showCopy = NS.ShowCopy
    NS.ShowCopy = function(_, text)
        copied = text
    end
    clickButton("Discord")
    check(copied and copied:find("**Molten Core**", 1, true) and copied:find("Present (10)", 1, true), "Discord text")
    clickButton("CSV")
    check(copied and copied:find(Rules.CSV_HEADER, 1, true) == 1 and copied:find("won,P1 Stub,MAGE", 1, true), "CSV")
    -- A long raid comes to Discord one message per click.
    local big = { "Date,Raid,Kind,Player,Item ID" }
    for i = 1, 60 do
        big[#big + 1] = "2026-11-03,Molten Core,won,P1 Stub," .. (16800 + i)
    end
    win.box:SetText(table.concat(big, "\n"))
    clickButton("Import")
    clickButton("Yes")
    reset()
    clickButton("Discord")
    local first = copied
    check(printedHas("Part 1 of 2"), "a long raid: part 1 of 2")
    clickButton("Discord")
    check(copied ~= first and printedHas("Part 2 of 2"), "click again: the next part")
    -- Shift-click: every raid under one header.
    G.IsShiftKeyDown = function()
        return true
    end
    clickButton("CSV")
    G.IsShiftKeyDown = function()
        return false
    end
    local _, headers = copied:gsub("Date,Raid,Instance", "")
    check(headers == 1 and copied:find("2026-11-02", 1, true) and copied:find("2026-11-03", 1, true), "Shift: all")
    NS.ShowCopy = showCopy
    NS.DB.history["import:2026-11-03:molten core:409"] = nil
    -- A raid post pasted from Discord as it is; an item the addon has no
    -- ID for shows by name, and its tooltip asks for no link.
    win.box:SetText(table.concat({
        "10-man Team, Molten Core attendance, Tue 11/10/26 (2 players)",
        "Mage (2): AnnStub, KimLee",
        "",
        "Tue 11/10, Molten Core",
        "\226\128\162 KimLee [Gloves of Nothing] \194\183 MS 40",
    }, "\n"))
    local confirm, asked = NS.Confirm, nil
    NS.Confirm = function(msg, fn)
        asked = msg
        confirm(msg, fn)
    end
    -- Names still loading: the item may only be unlinked for now, so say so.
    local getInfo = G.C_Item.GetItemInfo
    G.C_Item.GetItemInfo = function() end
    clickButton("Import")
    G.C_Item.GetItemInfo = getInfo
    check(asked and asked:find("still loading", 1, true), "an unlinked item while names load asks for a second try")
    clickButton("No")
    asked = nil
    clickButton("Import")
    check(asked and not asked:find("still loading", 1, true), "with names in, it does not")
    NS.Confirm = confirm
    clickButton("Yes")
    local post = NS.DB.history["import:2026-11-10:10-man team:409"]
    check(post and post.att["Ann Stub"] and post.items["1"].name == "Gloves of Nothing", "a Discord post imports")
    NS.Refresh()
    runTimers()
    local row
    for _, f in ipairs(frames) do
        row = row or (f.data == post.items["1"] and f.shown and f)
    end
    check(row and row.cols[1].text == "[Gloves of Nothing]", "History lists a win known by name")
    local said = {}
    G.GameTooltip.SetHyperlink = function(_, s)
        said[#said + 1] = type(s) == "string" and s or "NO LINK"
    end
    G.GameTooltip.AddLine = function(_, text)
        said[#said + 1] = text
    end
    row.scripts.OnEnter(row)
    check(said[1] == "Gloves of Nothing", "its tooltip names it without a link")
    G.GameTooltip.SetHyperlink, G.GameTooltip.AddLine = nil, nil
    NS.DB.history[post.id] = nil
    -- The demo saves nothing, so it imports nothing.
    SlashCmdList.RAIDLOOTCONTROLLER("demo")
    reset()
    clickButton("Import raids...")
    check(printedHas("Leave the demo first"), "no import in the demo")
    SlashCmdList.RAIDLOOTCONTROLLER("demo")
    NS.DB.history["import:2026-11-02:molten core:409"] = nil
    NS.historyGen = NS.historyGen + 1
end)

-- A roll limited to reservers who never roll: after the wait the host may
-- close it (it widens), so Close roll lights instead of staying grey.
reset()
try("a reserved roll nobody rolled in can close", function()
    NS.Demo.Toggle()
    NS.ApplyOps({ { "CANCEL", "6" }, { "ITEM", "7", "rolling", "reserve", 0, "Fenna-Demo,Tavik-Demo" } })
    local log = RaidLootControllerDB.rollLog
    for i = #log, 1, -1 do
        log[i] = nil
    end
    fire("CHAT_MSG_SYSTEM", "Ann Stub rolls 42 (1-100)")
    check(#log == 0, "a solo demo's rolls stay out of the report")
    NS.ShowPage("loot")
    runTimers()
    -- Items to come that are best for our loot spec carry a tick. (Hidden
    -- rows keep old text: compare counts.)
    local function ticks(spec)
        NS.ApplyOps({ { "SPEC", NS.Me(), spec } })
        NS.Refresh()
        runTimers()
        local n = 0
        for _, f in ipairs(frames) do
            n = n + ((type(f.text) == "string" and f.text:find("ReadyCheck-Ready:12", 1, true)) and 1 or 0)
        end
        return n
    end
    local rogue, mage = ticks("ROGUE.ASSA"), ticks("MAGE.FIRE")
    check(rogue > mage, "a tick on the rogue items to come for a rogue")
    local serverTime = GetServerTime
    GetServerTime = function()
        return serverTime() + 120
    end
    NS.Refresh()
    runTimers()
    local lit = false
    for _, f in ipairs(frames) do
        lit = lit or (type(f.text) == "string" and f.text:find("Next: click Close roll.", 1, true) ~= nil)
    end
    GetServerTime = serverTime
    NS.Demo.Toggle()
    runTimers()
    check(lit, "Next says Close roll once the wait is over")
end)

-- A demo win is made up: trading the winner never hands over a real item.
reset()
try("a demo never trades real items", function()
    local saved = { G.C_Container, G.UnitIsUnit, G.ClickTradeButton }
    G.C_Container = {
        GetContainerNumSlots = function(bag)
            return bag == 0 and 1 or 0
        end,
        GetContainerItemLink = function()
            return "|cff0070dd|Hitem:16800::::::::60|h[Item]|h|r"
        end,
        PickupContainerItem = function() end,
    }
    G.UnitIsUnit = function(a, b)
        return a == b or (a == "raid2" and b == "npc")
    end
    local placed = 0
    G.ClickTradeButton = function()
        placed = placed + 1
    end
    G.TradeFrame.shown = true
    local function tradeAnn()
        NS.DB.owed["Ann Stub"] = { "item:16800" }
        fire("TRADE_SHOW")
        runTimers()
        NS.DB.owed["Ann Stub"] = nil
    end
    tradeAnn()
    check(placed == 1, "a real win owed to Ann goes in the trade window")
    NS.Demo.Toggle()
    tradeAnn()
    NS.Demo.Toggle()
    check(placed == 1, "a demo win owed to Ann does not")
    G.C_Container, G.UnitIsUnit, G.ClickTradeButton = saved[1], saved[2], saved[3]
    G.TradeFrame.shown = false
end)

-- A raider in Ann's raid: an item up pops the roll card, not the window,
-- and the next step never points at a tab the raider does not see.
reset()
try("raider: card, never a hidden tab", function()
    local t = GetServerTime()
    NS.ApplyOps({ { "NEW", NS.Me() .. "-" .. t, NS.Me(), "Mine", t } })
    NS.Refresh()
    runTimers()
    check(NS.FullView() and tabRow() == ALL_TABS, "the host of a raid sees every tab")
    NS.ApplyOps({
        { "NEW", "Ann Stub-" .. t, "Ann Stub", "Molten Core", t },
        { "PHASE", "live", t },
        { "ADD", "1", "item:16800" },
    })
    local win
    for _, f in ipairs(frames) do
        win = win or (rawget(f, "mark") and f.parent)
    end
    win:Hide()
    NS.Refresh()
    runTimers()
    check(not NS.FullView() and tabRow() == "Raid,Catalogue,Help,More", "Ann's raider sees the raider view")
    NS.ApplyOps({ { "ITEM", "1", "rolling", "open", 0, "" } })
    NS.Refresh()
    runTimers()
    check(NS.UI.cardFrame.shown and not win.shown, "an item up shows the card, the window stays shut")
    NS.Show()
    runTimers()
    -- The Next line and the tab cue (the tab button's one child frame).
    local function nextLine()
        for _, f in ipairs(frames) do
            if type(f.text) == "string" and f.text:find("Next: click Roll", 1, true) then
                return f.text
            end
        end
        return ""
    end
    local function cued()
        local out = {}
        for _, b in ipairs(frames) do
            if rawget(b, "mark") then
                for _, c in ipairs(frames) do
                    out[#out + 1] = c.parent == b and c.shown and b.text or nil
                end
            end
        end
        return table.concat(out, ",")
    end
    check(nextLine():find("(roll card)", 1, true) and cued() == "", "Roll points at the card, no tab glows")
    -- With every tab shown, the same step lights the Loot tab.
    RaidLootControllerDB.showAll = true
    NS.Refresh()
    runTimers()
    check(nextLine():find("(Loot tab)", 1, true) and cued() == "Loot", "with More, the Loot tab glows")
    RaidLootControllerDB.showAll = nil
    NS.Refresh()
    runTimers()
    check(cued() == "", "and stops with Less")
end)
reset()
try("a snapshot arriving asks for no wishlist", function()
    G.UnitIsGroupLeader = function(unit)
        return unit == "raid2"
    end
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
    local sync, calls = NS.SyncWishes, 0
    NS.SyncWishes = function(...)
        calls = calls + 1
        return sync(...)
    end
    local t = GetServerTime() - 600
    fromAnn("RLC2", { "NEW", "Ann Stub-" .. t, "Ann Stub", "Snap", t })
    fromAnn("RLC2", { "SPEC", NS.Me(), "ROGUE.ASSA" })
    check(NS.S() and NS.S().id == "Ann Stub-" .. t, "the host's raid arrives")
    runTimers()
    NS.SyncWishes = sync
    check(calls == 1, "S1: one wishlist check, after the snapshot, not one per message: " .. calls)
end)
reset()
try("a raider alone has no New raid", function()
    local saved = {}
    for i, m in pairs(group) do
        saved[i], group[i] = m, nil
    end
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
    local function newShown()
        for _, f in ipairs(frames) do
            if f.text == "New raid" and f.shown then
                return true
            end
        end
        return false
    end
    NS.ShowPage("raid")
    NS.Refresh()
    runTimers()
    check(not NS.FullView() and not newShown(), "N1: the raider view hides New raid")
    RaidLootControllerDB.showAll = true
    NS.Refresh()
    runTimers()
    check(newShown(), "N1: More shows it")
    RaidLootControllerDB.showAll = nil
    for i, m in pairs(saved) do
        group[i] = m
    end
    fire("GROUP_ROSTER_UPDATE")
    runTimers()
end)

-- Delete raid on the last raid: it is also the saved session (one table),
-- so it must go there too, or the next login files it in History again.
-- A raid still running can't be deleted.
reset()
try("delete the last raid", function()
    local S = NS.Rules.NewSession("Tester Stub-2000000000", "Tester Stub", "Kalimdor", 2000000000)
    S.phase = "live"
    NS.DB.session, NS.DB.history[S.id] = S, S
    RaidLootControllerDB.showAll = true -- History stays shown once we stop hosting
    NS.historyGen = NS.historyGen + 1
    NS.ShowPage("history")
    NS.Refresh()
    runTimers()
    for _, f in ipairs(frames) do -- pick it in the raid list
        if f.shown and rawget(f, "data") == S.id and f.scripts.OnClick then
            f.scripts.OnClick(f)
        end
    end
    runTimers()
    local del
    for _, f in ipairs(frames) do
        del = del or (f.text == "Delete raid" and f.scripts.OnClick and f)
    end
    check(del and del.enabled == false, "a running raid can't be deleted")
    -- The Loot tab drops an ended raid's items and points to History.
    NS.Rules.Apply(S, { "ADD", "1", "item:16800", "" })
    local function lootEnded()
        for _, f in ipairs(frames) do
            if f.shown and (f.text or ""):find("The last raid's loot is in History", 1, true) then
                return true
            end
        end
    end
    NS.ShowPage("loot")
    NS.Refresh()
    runTimers()
    check(not lootEnded(), "a running raid's Loot tab is not the ended note")
    S.phase = "ended"
    NS.Refresh()
    runTimers()
    check(lootEnded(), "an ended raid's Loot tab says so")
    NS.ShowPage("history")
    NS.Refresh()
    runTimers()
    check(del.enabled == true, "an ended one can")
    clickButton("Delete raid")
    clickButton("Yes")
    runTimers()
    check(NS.DB.history[S.id] == nil and NS.DB.session == nil, "deleting the last raid drops the saved session too")
    RaidLootControllerDB.showAll = nil
end)

-- The optional wishlist step shows on the Raid tab only: other tabs keep
-- their own hint, and the Raid tab does not glow from them.
reset()
try("an optional step stays on its tab", function()
    local saveInst, saveMine = instance, NS.Specs.Mine
    instance = { name = "Stormwind", type = "none", maxPlayers = 0, id = 0 } -- outside: no Start raid step
    NS.Specs.Mine = function()
        return "Combat", true
    end
    local S = NS.Rules.NewSession("Tester Stub-2000000001", "Tester Stub", "Kalimdor", GetServerTime())
    S.phase = "reserve"
    NS.DB.session = S
    NS.Show()
    local function optional()
        for _, f in ipairs(frames) do
            if type(f.text) == "string" and f.text:find("Next (optional)", 1, true) then
                return true
            end
        end
    end
    NS.ShowPage("raid")
    NS.Refresh()
    runTimers()
    check(optional(), "the Raid tab shows the optional step")
    NS.ShowPage("catalog")
    NS.Refresh()
    runTimers()
    check(not optional(), "the Catalogue keeps its own hint")
    instance, NS.Specs.Mine = saveInst, saveMine
    NS.DB.session = nil
end)

-- Review round 2026-12-23: bugs found by reading, each with its fixture.
do
    local function button(label)
        for _, b in ipairs(frames) do
            if b.text == label and b.scripts.OnClick then
                return b
            end
        end
    end
    local function settle()
        for _ = 1, 5 do
            runTimers()
        end
    end
    local function liveFrom(sender, ops) -- one message on the live prefix
        local enc = {}
        for i, op in ipairs(ops) do
            enc[i] = Rules.EncodeOp(op)
        end
        fire("CHAT_MSG_ADDON", "RLC2", table.concat(enc, "^"), "RAID", sender)
    end
    local saveLeader, saveGroup, saveTime = G.UnitIsGroupLeader, group, GetServerTime
    -- Hours later: past the raids the tests above started (Rules.NEW_BURST).
    GetServerTime = function()
        return 1800010000
    end
    local function inGroup(leaderUnit)
        group = { { "Tester", "Stub" }, { "Ann", "Stub" }, { "Bob", "Stub" } }
        G.UnitIsGroupLeader = function(unit)
            return unit == leaderUnit or (leaderUnit == "raid1" and unit == "player")
        end
        fire("GROUP_ROSTER_UPDATE")
        settle()
    end

    reset()
    now = now + 4000 -- past every earlier raid's start window
    try("a resync keeps the bench and the roll timer", function()
        NS.DB.session = nil
        inGroup("raid2") -- Ann leads
        reset()
        local t = GetServerTime()
        liveFrom("Ann Stub", {
            { "NEW", "Ann Stub-" .. t, "Ann Stub", "Raid", t },
            { "LOG2", t + 1, "Ann Stub", "timer", "", "30" },
            { "LOG2", t + 2, "Ann Stub", "bench", "Zed Stub", "" },
        })
        local S = NS.S()
        check(S and S.wait == 30 and S.bench["Zed Stub"], "fixture: the raid has a 30 s timer and a benched player")
        NS.RequestSync()
        liveFrom("Ann Stub", Rules.Snapshot(S)) -- the host's answer, built from the same state
        S = NS.S()
        check(S.wait == 30 and Rules.RollWait(S) == 30, "the roll timer survives a resync")
        check(S.bench and S.bench["Zed Stub"], "the bench survives a resync")
        check(#S.log == 2, "and the log holds each line once")
    end)

    try("a missed NEW after an ended raid asks for the raid", function()
        local t = GetServerTime()
        liveFrom("Ann Stub", { { "PHASE", "ended", t } })
        check(NS.S().phase == "ended", "fixture: last raid ended the normal way")
        reset()
        liveFrom("Ann Stub", { { "PHASE", "ended", t } })
        liveFrom("Ann Stub", { { "LOG2", t, "Ann Stub", "ended", "", "" } }) -- End raid's second op, alone
        drain()
        check(not sentWith("RLC2"):find("?SYNC", 1, true), "the host's last word on an ended raid asks nothing")
        reset()
        -- Tonight's NEW was lost in a loading screen; the host's next op arrives.
        liveFrom("Ann Stub", { { "SPEC", "Ann Stub", "MAGE.FROST" } })
        drain()
        check(
            sentWith("RLC2"):find("?SYNC", 1, true),
            "an op from a leader while we hold only an ended raid asks ?SYNC"
        )
        check(NS.S().phase == "ended", "and the ended raid is left as it was")
    end)

    try("the leader can replace a live raid someone else hosts", function()
        reset()
        inGroup("raid1") -- we lead
        local S = Rules.NewSession("Ann Stub-" .. GetServerTime(), "Ann Stub", "Night", GetServerTime())
        S.phase, S.started = "live", GetServerTime()
        NS.DB.session = S
        NS.Show()
        NS.ShowPage("raid")
        NS.Refresh()
        settle()
        check(
            not NS.IsHost() and button("New raid").shown,
            "New raid shows for the leader of a live raid they do not host"
        )
        check(not button("End raid").shown, "End raid stays with the host")
        S.host = NS.Me()
        now = now + 5
        NS.Refresh()
        settle()
        check(not button("New raid").shown, "the host of a live raid still has no New raid")
        check(button("End raid").shown, "and has End raid")
    end)

    try("no demo while a raid is live", function()
        reset()
        check(NS.S().phase == "live" and not NS.Demo.active, "fixture: a live raid")
        NS.Demo.Toggle()
        check(not NS.Demo.active, "/rlc demo is refused while a raid is live")
        NS.S().phase = "ended"
        NS.Demo.Toggle()
        check(NS.Demo.active, "and opens once it has ended")
        NS.Demo.Toggle()
        check(not NS.Demo.active, "fixture: demo off again")
        NS.DB.session = nil
    end)

    try("Add from loot reads the raid's list", function()
        reset()
        local save = {
            GetNumLootItems = G.GetNumLootItems,
            GetLootSlotLink = G.GetLootSlotLink,
            GetLootSlotInfo = G.GetLootSlotInfo,
            GetLootSourceInfo = G.GetLootSourceInfo,
            GetItemCount = G.C_Item.GetItemCount,
        }
        G.GetNumLootItems = function()
            return 1
        end
        G.GetLootSlotLink = function()
            return "|cff0070dd|Hitem:16800::::::::60|h[Item]|h|r"
        end
        G.GetLootSlotInfo = function()
            return 1, "Item", 1, nil, 4
        end
        G.GetLootSourceInfo = function()
            return "GUID9"
        end
        G.C_Item.GetItemCount = function()
            return 0
        end
        -- An officer in Ann's raid: the ?ADD goes to a host who never answers.
        local t = GetServerTime()
        NS.ApplyOps({ { "NEW", "Ann Stub-" .. t, "Ann Stub", "MC", t }, { "PHASE", "live", t }, { "OFF", NS.Me(), 1 } })
        check(NS.IsOfficer() and not NS.IsHost(), "fixture: an officer who is not the host")
        fire("LOOT_OPENED")
        check(NS.Loot.PendingFromWindow() == 1, "one drop to add")
        NS.Loot.AddFromWindow()
        settle()
        check(NS.Loot.PendingFromWindow() == 1, "an ask the host never answered leaves the drop to add")
        NS.ApplyOps({ { "ADD", "1", "item:16800::::::::60", "GUID9:1" } })
        check(NS.Loot.PendingFromWindow() == 0, "a drop on the raid's list is not offered again")
        fire("LOOT_CLOSED")
        G.GetNumLootItems, G.GetLootSlotLink, G.GetLootSlotInfo, G.GetLootSourceInfo =
            save.GetNumLootItems, save.GetLootSlotLink, save.GetLootSlotInfo, save.GetLootSourceInfo
        G.C_Item.GetItemCount = save.GetItemCount
        NS.DB.session = nil
    end)

    try("Undo win clears the pick, and End raid the card", function()
        reset()
        group = {}
        fire("GROUP_ROSTER_UPDATE")
        settle()
        NS.NewSession("T")
        settle()
        NS.Act("ADD", "item:16800::::::::60:::::")
        NS.Act("PHASE", "live")
        settle()
        local S, me = NS.S(), NS.Me()
        local key = S.order[1]
        NS.Act("START", key)
        NS.Act("SPECS", key, "")
        NS.ShowPage("loot")
        NS.Act("WANT", key, 1)
        settle()
        for _, f in ipairs(frames) do
            if f.shown and rawget(f, "sel") and f.data == me and f.scripts.OnClick then
                f.scripts.OnClick(f, "LeftButton") -- pick ourselves in the people list
            end
        end
        settle()
        local give = button("Give to player")
        check(give.enabled, "fixture: Give to player is armed for the picked player")
        give.scripts.OnClick(give)
        settle()
        check(S.items[key].winner == me, "fixture: given")
        NS.Act("UNDO", key)
        now = now + 5
        NS.Refresh()
        settle()
        check(not give.enabled, "after Undo win, Give to player waits for a new pick")
        give.scripts.OnClick(give)
        settle()
        check(S.items[key].winner == nil, "and a click gives nothing")
        NS.Act("START", key)
        now = now + 5
        NS.Refresh()
        settle()
        check(NS.UI.cardFrame.shown, "fixture: the roll card is up")
        NS.Act("PHASE", "ended")
        now = now + 5
        NS.Refresh()
        settle()
        check(S.phase == "ended" and not NS.UI.cardFrame.shown, "End raid with an item up takes the roll card down")
        -- As after a /reload: the ended raid's item is news to the window.
        NS.UI.window:Hide()
        S.active = "other"
        now = now + 5
        NS.Refresh()
        settle()
        check(not NS.UI.window.shown, "and an ended raid's item does not pop the window open")
        NS.DB.session = nil
    end)

    try("a missed takeover asks the leader for the raid", function()
        reset()
        inGroup("raid2") -- Ann leads; Bob hosts the raid we hold
        local S = Rules.NewSession("Bob Stub-" .. GetServerTime(), "Bob Stub", "Night", GetServerTime())
        S.phase, S.started = "live", GetServerTime()
        NS.DB.session = S
        reset() -- past the ask that joining the group sends
        liveFrom("Ann Stub", { { "SPEC", "Ann Stub", "MAGE.FROST" } })
        drain()
        check(not sentWith("RLC2"):find("?SYNC", 1, true), "with our host in the group, the leader's ops ask nothing")
        reset()
        group = { { "Tester", "Stub" }, { "Ann", "Stub" } } -- Bob left for the night
        fire("GROUP_ROSTER_UPDATE")
        settle()
        sent = {}
        liveFrom("Ann Stub", { { "SPEC", "Ann Stub", "MAGE.FROST" } })
        drain()
        check(NS.roster["Bob Stub"] == nil, "fixture: the host left the group")
        check(sentWith("RLC2"):find("?SYNC", 1, true), "the leader's ops then ask ?SYNC: we missed their New raid")
        NS.DB.session = nil
    end)

    try("ops for a raid we refused are not applied to the one we hold", function()
        reset()
        NS.DB.session = nil
        inGroup("raid2") -- Ann leads
        -- Ann starts raids until one is refused (Rules.NEW_BURST per half hour).
        local t, held = GetServerTime(), nil
        for i = 1, Rules.NEW_BURST + 1 do
            liveFrom("Ann Stub", { { "NEW", "Ann Stub-" .. (t + i), "Ann Stub", "Raid " .. i, t + i } })
            if NS.S() and NS.S().id == "Ann Stub-" .. (t + i) then
                held = NS.S().id
            else
                break
            end
        end
        local S = NS.S()
        check(
            held and S.id == held and NS.Net.Dropped():find("new raid refused", 1, true),
            "fixture: Ann's next raid is refused"
        )
        reset()
        liveFrom("Ann Stub", { { "SPEC", "Bob Stub", "MAGE.FROST" }, { "ADD", "1", "item:16800", "" } })
        drain()
        S = NS.S()
        check(
            S.id == held and S.specs["Bob Stub"] == nil and #S.order == 0,
            "the refused raid's ops leave our raid alone"
        )
        check(sentWith("RLC2"):find("?SYNC", 1, true), "and we ask for the raid again")
        sent = {}
        now = now + 60
        liveFrom("Ann Stub", { { "SPEC", "Bob Stub", "MAGE.FROST" } })
        drain()
        check(not sentWith("RLC2"):find("?SYNC", 1, true), "but only minutes apart")
        NS.DB.session = nil
    end)

    try("a long 'Left off your wishlist' line still arrives", function()
        reset()
        inGroup("raid1") -- we lead and host
        NS.NewSession("T")
        NS.ApplyOps({ { "SPEC", "Ann Stub", "MAGE.FROST" } }, true)
        drain()
        local known, info = G.C_Item.GetItemInfoInstant, G.C_Item.GetItemInfo
        G.C_Item.GetItemInfoInstant = function(id)
            local n = tonumber(tostring(id):match("%d+"))
            if n and n >= 4041 and n <= 4044 then
                return nil -- four items the host does not know
            end
            return known(id)
        end
        G.C_Item.GetItemInfo = function(x)
            local id = tostring(x):match("%d+")
            return "Item", "|cffa335ee|Hitem:" .. id .. "::::::::60:::::::::|h[A Rather Long Item Name]|h|r"
        end
        sent = {}
        fromAnn("RLC2", { "?RES", "17003,4041,4042,4043,4044" })
        drain()
        G.C_Item.GetItemInfoInstant, G.C_Item.GetItemInfo = known, info
        local told
        for _, m in ipairs(sent) do
            for _, op in ipairs(m.prefix == "RLC2" and m.msg:byte(1) ~= 2 and Rules.Decode(m.msg) or {}) do
                told = op[1] == "ERR" and op[2] == "Ann Stub" and op[3] or told
            end
        end
        check(Rules.Wished(NS.S(), "Ann Stub", 17003), "fixture: the one known item is on her list")
        check(told and told:find("Left off your wishlist", 1, true), "four items left off: she is still told")
        check(told and told:find(" more. ", 1, true), "with the ones that did not fit as a count")
        -- One link too long for a message by itself: a count, never silence.
        reset()
        G.C_Item.GetItemInfoInstant = function(id)
            if tostring(id):match("%d+") == "4041" then
                return nil
            end
            return known(id)
        end
        G.C_Item.GetItemInfo = function()
            return "Item", "|cffa335ee|Hitem:4041|h[" .. ("Long "):rep(40) .. "]|h|r"
        end
        fromAnn("RLC2", { "?RES", "17003,16800,4041" })
        drain()
        G.C_Item.GetItemInfoInstant, G.C_Item.GetItemInfo = known, info
        told = nil
        for _, m in ipairs(sent) do
            for _, op in ipairs(m.prefix == "RLC2" and m.msg:byte(1) ~= 2 and Rules.Decode(m.msg) or {}) do
                told = op[1] == "ERR" and op[2] == "Ann Stub" and op[3] or told
            end
        end
        check(told and told:find("1 item(s)", 1, true), "a link too long for one message is told as a count")
        NS.DB.session = nil
    end)

    try("loot handed out late is not a second drop", function()
        reset()
        local link = "|cff0070dd|Hitem:16800::::::::60|h[Item]|h|r"
        local t = GetServerTime()
        fire("ENCOUNTER_END", 9001, "First Boss", 1, 40, 1)
        fire("ENCOUNTER_LOOT_RECEIVED", 9001, 16800, link, 1, "Ann Stub")
        local inst = NS.DB.catalog[409]
        local b = inst.b[9001]
        check(b.kills == 1 and b.i[16800].n == 1, "fixture: one kill, one drop")
        now = now + 700
        GetServerTime = function()
            return t + 700 -- the next kill-id bucket
        end
        fire("ENCOUNTER_END", 9002, "Second Boss", 1, 40, 1)
        fire("ENCOUNTER_LOOT_RECEIVED", 9001, 16800, link, 1, "Bob Stub")
        check(b.kills == 1 and b.i[16800].n == 1, "a loot event after the next boss died keeps its own kill")
        -- Another item of the first boss, handed out now, and a raider's
        -- report of that drop under the first kill's id: one drop.
        inGroup("raid1")
        fire("ENCOUNTER_LOOT_RECEIVED", 9001, 17003, link:gsub("16800", "17003"), 1, "Bob Stub")
        local kill = "E9001:" .. math.floor(t / 600)
        hear({ "CD", 409, "Molten Core", 9001, "First Boss", "item:17003", kill, t }, "RAID", "Ann Stub")
        check(b.i[17003] and b.i[17003].n == 1, "and files under the first kill's id, as the raid's other copies do")
        -- A boss with no kill seen this session (a /reload since).
        fire("ENCOUNTER_LOOT_RECEIVED", 9003, 16800, link, 1, "Ann Stub")
        local late = inst.b[9003]
        check(late and late.i[16800].n == 1, "fixture: a drop with no kill seen is recorded")
        GetServerTime = function()
            return t + 1400
        end
        fire("ENCOUNTER_LOOT_RECEIVED", 9003, 16800, link, 1, "Ann Stub")
        check(late.i[16800].n == 1, "and the same drop reported again later is not counted twice")
        inst.b[9001], inst.b[9002], inst.b[9003] = nil, nil, nil
    end)
    G.UnitIsGroupLeader, group, GetServerTime = saveLeader, saveGroup, saveTime
end
print(string.format("test_load: %d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
