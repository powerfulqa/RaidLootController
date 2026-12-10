-- RLC_UI_Raid.lua
-- The Raid page: new raid, start, reserves, specs, the player list and the
-- officer buttons. Loads after RLC_UI.lua, which owns the window and the
-- shared widgets (NS.UI); hands its redraw to UI.refresh and its glowing
-- buttons to UI.STEP_BUTTON (the next-step breadcrumbs).
local _, NS = ...
local Rules = NS.Rules
local Loot = NS.Loot
local UI = NS.UI
local Text, Button, Tip, List, InputBox, ItemTooltip, page, itemKey =
    UI.Text, UI.Button, UI.Tip, UI.List, UI.InputBox, UI.ItemTooltip, UI.page, UI.itemKey
local AddGlow = NS.Kit.AddGlow
local rollOpen, showPage, specName, showFlyout, showPlayerSpecMenu =
    UI.rollOpen, UI.showPage, UI.specName, UI.showFlyout, UI.showPlayerSpecMenu

local rpg = page("raid")
local raidSel

local titleBox = InputBox(rpg, 180, "Raid name (optional)")
titleBox:SetPoint("TOPLEFT", 8, -2)
titleBox:SetMaxLetters(40)
local newBtn = Button(rpg, "New raid", 90, function()
    local function start()
        NS.NewSession(titleBox:GetText() or "")
        titleBox:ClearFocus()
    end
    local S = NS.S()
    if S and S.phase ~= "ended" then
        NS.Confirm("Start a new raid? The raid running now ends for everyone.", start)
    else
        start()
    end
end)
newBtn:SetPoint("LEFT", titleBox, "RIGHT", 6, 0)
local beginBtn = Button(rpg, "Start raid", 90, function()
    NS.Act("PHASE", "live")
end)
beginBtn:SetPoint("LEFT", newBtn, "RIGHT", 6, 0)
local endBtn = Button(rpg, "End raid", 90, function()
    NS.Confirm("End the raid for everyone? It stays in History.", function()
        NS.Act("PHASE", "ended")
    end)
end)
endBtn:SetPoint("TOPLEFT", 0, 0) -- New raid's row is hidden while live: never both
AddGlow(newBtn)
AddGlow(beginBtn)

-- The host's setup checklist while reserves are open: what is ready and
-- what is not, one line each. The Next box says what to click.
local setupText = Text(rpg)
setupText:SetPoint("TOPLEFT", 0, -30)
setupText:SetPoint("TOPRIGHT", 0, -30)
setupText:SetSpacing(4)
setupText:SetWordWrap(true) -- one line per check; wraps only at a narrow window
setupText:SetMaxLines(8)
local SETUP_LINE = 18
-- A slim line between the page's steps (the Commands page's section rule).
local function Rule()
    local t = rpg:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(unpack(NS.Kit.DIVIDER))
    t:SetHeight(1)
    return t
end
local rules = { Rule(), Rule(), Rule() }
local function ruleAt(i, y)
    rules[i]:SetPoint("TOPLEFT", 0, y)
    rules[i]:SetPoint("TOPRIGHT", 0, y)
end
local READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t "
local WAIT = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14|t "
local function setupLines(S)
    local lines = { READY .. "Raid open. Players check their spec and reserve now." }
    if not IsInGroup() then
        lines[#lines + 1] = WAIT .. "Invite your raid."
    else
        local _, ml = Loot.MasterLooter()
        lines[#lines + 1] = ml and (READY .. "Loot is on Master Looter.")
            or (WAIT .. "Set loot to Master Looter (right-click your portrait). Without it, whoever loots must trade.")
        local n, total = 0, 0
        for name in pairs(NS.roster) do
            total = total + 1
            if name == NS.Me() or NS.versions[name] then
                n = n + 1
            end
        end
        lines[#lines + 1] = (n == total and READY or WAIT)
            .. ("%d of %d in the group have the addon."):format(n, total)
            .. (n < total and " Options > Versions can whisper them the link." or "")
    end
    lines[#lines + 1] = WAIT .. "Start raid when the raid begins."
    return lines
end

-- Reserve controls.
local resLabel = Text(rpg, "GameFontNormal")
resLabel:SetWidth(600)
local resBox = InputBox(rpg, 180, "Shift-click an item or ID")
local function doReserve()
    local text = resBox:GetText() or ""
    local id = NS.ItemIDFrom(text)
    if id then
        NS.Act("RES", id)
        resBox:SetText("")
        resBox:ClearFocus()
    else
        NS.Notice("Shift-click an item into the box, or type its item ID.")
    end
end
resBox:SetScript("OnEnterPressed", doReserve)
local resBtn = Button(rpg, "Reserve", 80, doReserve)
resBtn:SetPoint("LEFT", resBox, "RIGHT", 6, 0)
-- Most items to reserve are not in your bags to shift-click: offer the
-- wishlist, and the Catalogue to browse.
local pickBtn = Button(rpg, "Pick...", 64, function(self)
    local entries = {}
    for id in pairs(NS.Wish()) do
        if type(id) == "number" then
            entries[#entries + 1] = {
                text = NS.LinkOf("item:" .. id),
                sort = itemKey("item:" .. id),
                onClick = function()
                    NS.Act("RES", id)
                end,
            }
        end
    end
    table.sort(entries, function(a, b)
        return a.sort < b.sort
    end)
    table.insert(entries, 1, { text = #entries > 0 and "From your wishlist:" or "Your wishlist is empty." })
    entries[#entries + 1] = {
        text = "Browse the Catalogue...",
        onClick = function()
            showPage("catalog")
        end,
    }
    showFlyout(self, entries, true)
end)
pickBtn:SetPoint("LEFT", resBtn, "RIGHT", 4, 0)
local unresBtn = Button(rpg, "Clear", 60, function()
    NS.Act("RES", 0)
end)
unresBtn:SetPoint("LEFT", pickBtn, "RIGHT", 4, 0)
-- A soft glow on the reserve box: reserving is a choice, not a must.
local resGlow = CreateFrame("Frame", nil, rpg)
resGlow:SetPoint("TOPLEFT", resBox, "TOPLEFT", -6, 2)
resGlow:SetPoint("BOTTOMRIGHT", resBtn, "BOTTOMRIGHT", 2, -2)
resGlow:SetAlpha(0.5)
AddGlow(resGlow)

-- Shift-clicking an item while the reserve box has focus fills it in.
local function onInsertLink(text)
    if resBox:HasFocus() and type(text) == "string" then
        resBox:SetText(text)
    end
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then
    hooksecurefunc(ChatFrameUtil, "InsertLink", onInsertLink)
end
-- The deprecated global is a separate reference to the same function, so
-- callers that still use it would miss the hook above.
if ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", onInsertLink)
end

-- Your spec, from talents or picked by hand.
local mySpecLabel = Text(rpg, "GameFontNormal")
mySpecLabel:SetWidth(600)
mySpecLabel:SetWordWrap(true)
local mySpecBtn = Button(rpg, "Change loot spec", 120, function(self)
    showPlayerSpecMenu(self, NS.Me())
end)
-- Dual spec: talents say what you play tonight, not what you loot for. A
-- detected spec stays a guess until the player confirms it once.
local confirmSpecBtn = Button(rpg, "Confirm", 70, function()
    local spec = NS.Specs.Mine()
    if spec then
        NS.Specs.Choose(spec)
    end
end)
confirmSpecBtn:SetPoint("LEFT", mySpecBtn, "RIGHT", 6, 0)
AddGlow(mySpecBtn)
AddGlow(confirmSpecBtn)

-- Who rolls first tonight and who is on the bench (or, while reserving,
-- who has no reserve yet), one wrapped line each. The list sits below.
local firstText = Text(rpg)
firstText:SetWordWrap(true)
firstText:SetMaxLines(6)
firstText:SetSpacing(5) -- the Bench and Regulars lines read as two blocks

local players = List(rpg, 690, 205, { 110, 100, 170, 60, 200 }, false, function(name)
    raidSel = name
    NS.Refresh()
end, { "Player", "Spec", "Reserve", "Won", "Status" })
players.frame:SetPoint("TOPLEFT", firstText, "BOTTOMLEFT", 4, -26)
players.frame:SetPoint("BOTTOMLEFT", rpg, "BOTTOMLEFT", 4, 62)
players.frame:SetPoint("BOTTOMRIGHT", rpg, "BOTTOMRIGHT", -26, 62)
players.onEnter = function(row, name)
    local S = NS.S()
    local id = S and S.reserves[name]
    if id then
        ItemTooltip(row, "item:" .. id)
        GameTooltip:AddLine(" ")
    else
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    end
    GameTooltip:AddLine(NS.ColorName(name)) -- the full name: the list shows first names
    local v = name == NS.Me() and NS.VERSION or NS.versions[name]
    GameTooltip:AddLine("Addon: " .. (v or "not heard from yet"), 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local lockBtn = Button(rpg, "Unlock", 100, function()
    local S = NS.S()
    if raidSel and S then
        NS.Act("LOCK", raidSel, S.locks[raidSel] and 0 or 1)
    end
end)
local offBtn = Button(rpg, "Make officer", 110, function()
    local S = NS.S()
    if raidSel and S then
        NS.Act("OFF", raidSel, S.officers[raidSel] and 0 or 1)
    end
end)
offBtn:SetPoint("LEFT", lockBtn, "RIGHT", 6, 0)
local setSpecBtn = Button(rpg, "Set spec", 90, function(self)
    if raidSel then
        showPlayerSpecMenu(self, raidSel)
    end
end)
setSpecBtn:SetPoint("LEFT", offBtn, "RIGHT", 6, 0)

-- Add by name...: anyone, even a player who never raided with us. Fills
-- in the rest of a guild member's name, highlighted, while the player adds
-- letters (not while they delete: typedLen is the length they typed).
local function askBenchName()
    if IsInGuild() then
        C_GuildInfo.GuildRoster() -- ask the server for a fresh roster
    end
    NS.GuildClasses(true)
    local typedLen = 0
    NS.Confirm(
        "Bench which player? Type their full name (First Surname). Guild members fill in as you type.",
        NS.BenchByName,
        function(edit)
            local text = edit:GetText() or ""
            local grew = #text > typedLen
            typedLen = #text
            if not grew or #text < 2 then
                return
            end
            local hit = Rules.GuildMatch(NS.GuildClasses(), text)
            if hit and #hit > #text then
                edit:SetText(hit) -- not user input: this does not call back
                edit:HighlightText(#text, #hit)
            end
        end
    )
end

-- Officers: mark players from recent raids who are not in the group as
-- bench (standby) tonight. Bench counts as being there for attendance.
local BENCH_RAIDS, BENCH_MAX = 8, 45
local function showBenchMenu(owner)
    local S = NS.S()
    if not S then
        return
    end
    local ids = {}
    for id, rec in pairs(NS.DB.history) do
        if id ~= S.id and rec.started then
            ids[#ids + 1] = id
        end
    end
    table.sort(ids, function(a, b)
        return (NS.DB.history[a].created or 0) > (NS.DB.history[b].created or 0)
    end)
    local cand = {}
    for name in pairs(S.bench or {}) do
        cand[name] = true
    end
    for i = 1, math.min(#ids, BENCH_RAIDS) do
        local rec = NS.DB.history[ids[i]]
        for name in pairs(Rules.SeenIn(rec)) do
            cand[name] = true
        end
        for name in pairs(rec.att or {}) do
            cand[name] = true
        end
    end
    local names = {}
    for name in pairs(cand) do
        if not NS.roster[name] or (S.bench and S.bench[name]) then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    local entries = {
        { text = "Bench tonight" },
        {
            text = "|cff66ccffAdd by name...|r",
            onClick = askBenchName,
        },
    }
    if #names == 0 then
        entries[3] = { text = "|cff999999Nobody from recent raids is missing.|r" }
    end
    for i = 1, math.min(#names, BENCH_MAX) do
        local name = names[i]
        entries[#entries + 1] = {
            text = NS.ColorName(name),
            col = i > 1 and (i - 1) % 15 == 0,
            checked = function()
                local now = NS.S()
                return now ~= nil and now.bench ~= nil and now.bench[name] == true
            end,
            onClick = function()
                local now = NS.S()
                NS.Act("BENCH", name, (now and now.bench and now.bench[name]) and 0 or 1)
            end,
        }
    end
    showFlyout(owner, entries)
end
-- Until a player is picked, one hint instead of three greyed-out buttons.
local pickHint = Text(rpg, "GameFontDisableSmall")
pickHint:SetText("Click a player in the list to lock them, make them officer or set their spec.")

-- Options...: the settings and tools nobody needs every night, in one list
-- so the page shows only the steps.
local TIMER_STEPS = { 15, 20, 30, 45, 60 }
local function canLead()
    return not IsInGroup() or UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
end
local function showOptions(owner)
    local S = NS.S()
    local running = S ~= nil and S.phase ~= "ended"
    local officer = NS.IsOfficer()
    local entries = { { text = "Options" } }
    if running then
        entries[#entries + 1] = {
            text = "Resync (window out of date)",
            onClick = function()
                NS.RequestSync(0)
            end,
        }
    end
    if canLead() or officer then
        entries[#entries + 1] = {
            text = "Versions: who has the addon",
            onClick = function()
                NS.ShowPage("versions")
            end,
        }
    end
    if officer then
        entries[#entries + 1] = {
            text = "Bench...",
            onClick = function()
                showBenchMenu(owner)
            end,
        }
    end
    if NS.IsHost() then
        entries[#entries + 1] = {
            text = "Announce in raid chat",
            checked = function()
                return NS.DB.announce == true
            end,
            onClick = function()
                SlashCmdList.RAIDLOOTCONTROLLER("announce")
            end,
        }
    end
    if officer then
        entries[#entries + 1] = { text = "Roll timer", col = true }
        for _, secs in ipairs(TIMER_STEPS) do
            entries[#entries + 1] = {
                text = secs .. " seconds",
                checked = function()
                    return Rules.RollWait(NS.S()) == secs
                end,
                onClick = function()
                    NS.Act("TIMER", secs)
                end,
            }
        end
    end
    showFlyout(owner, entries)
end
local optBtn = Button(rpg, "Options...", 90, function(self)
    showOptions(self)
end)
optBtn:SetPoint("TOPRIGHT", 0, 0)
local owedText = Text(rpg)
owedText:SetPoint("BOTTOMLEFT", 0, 4)
owedText:SetWidth(600)
local owedClearBtn = Button(rpg, "Clear list", 80, function()
    NS.Confirm("Clear the whole still-to-trade list?", function()
        SlashCmdList.RAIDLOOTCONTROLLER("owed")
    end)
end)
owedClearBtn:SetPoint("BOTTOMRIGHT", 0, 0)
owedText:SetWordWrap(true)
owedText:SetMaxLines(2)
Tip(newBtn, "Start a new raid and open it for reserves. For the group leader and assistants.")
Tip(beginBtn, "Close reserves and start handing out loot.")
Tip(endBtn, "End the raid. It stays in History.")
Tip(optBtn, "Resync, who has the addon, and for officers: bench, raid chat and the roll timer.")
Tip(resBtn, "Reserve the item in the box.")
Tip(unresBtn, "Take your reserve back.")
Tip(pickBtn, "Reserve an item from your wishlist, or find one in the Catalogue (Reserve this).")
Tip(mySpecBtn, "Pick the spec you want loot for.")
Tip(confirmSpecBtn, "Confirm the spec read from your talents as your loot spec.")
Tip(lockBtn, "A player who won an item is locked out of normal rolls. This sets or lifts that for the picked player.")
Tip(offBtn, "Let the picked player run loot with you, or take that back.")
Tip(setSpecBtn, "Set the picked player's loot spec for them.")
Tip(owedClearBtn, "Empty the list of items still to trade.")
rpg:SetScript("OnSizeChanged", function(_, width)
    owedText:SetWidth(width - 70)
end)

local function refreshRaid(S)
    local me = NS.Me()
    -- Setting up a raid has no place while one runs (New raid would end it).
    local lead = canLead()
    local canStart = lead and not (S and S.phase == "live")
    titleBox:SetShown(canStart)
    newBtn:SetShown(canStart)
    local officer = NS.IsOfficer()
    beginBtn:SetShown(officer and S and S.phase == "reserve")
    endBtn:SetShown(NS.IsHost() and S.phase == "live")
    local running = S ~= nil and S.phase ~= "ended"
    optBtn:SetShown(running or lead or officer)

    -- Top to bottom in the order things happen: setup (host), your spec,
    -- your reserve, then the raid.
    local reserving = S ~= nil and S.phase == "reserve"
    local y = -30
    local setup = reserving and NS.IsHost()
    setupText:SetShown(setup)
    if setup then
        local lines = setupLines(S)
        setupText:SetText(table.concat(lines, "\n"))
        y = y - #lines * SETUP_LINE - 4
    end
    ruleAt(1, y)
    y = y - 10

    mySpecLabel:SetPoint("TOPLEFT", 0, y)

    local mine = S and S.reserves[me]
    resLabel:SetText(
        (reserving and "2. " or "")
            .. (S and S.phase == "ended" and "Your reserve last raid: " or "Your reserve: ")
            .. (mine and NS.LinkOf("item:" .. mine) or (reserving and "none (optional)" or "none"))
    )
    resLabel:SetShown(S ~= nil)
    -- Reserves close at the first item on the list.
    local resOpen = reserving and next(S.items) == nil
    resBox:SetShown(reserving)
    resBtn:SetShown(reserving)
    resBtn:SetEnabled(resOpen)
    pickBtn:SetShown(reserving)
    pickBtn:SetEnabled(resOpen)
    unresBtn:SetShown(reserving and mine ~= nil)
    unresBtn:SetEnabled(resOpen)

    -- First names only, unless two players here share one: surnames make
    -- every line twice as long. Hovering a row shows the full name.
    local firstCount = {}
    do
        local all = {}
        for name in pairs(NS.roster) do
            all[name] = true
        end
        for _, set in ipairs(S and { S.reserves, S.locks, S.bench or {}, S.dry or {} } or {}) do
            for name in pairs(set) do
                all[name] = true
            end
        end
        for name in pairs(all) do
            local fn = NS.Short(name):match("^(%S+)")
            firstCount[fn] = (firstCount[fn] or 0) + 1
        end
    end
    local function nameOf(name)
        return NS.ColorName(name, firstCount[NS.Short(name):match("^(%S+)")] == 1)
    end
    local function colored(set)
        local out = {}
        for name in pairs(set or {}) do
            out[#out + 1] = name
        end
        table.sort(out)
        for i, name in ipairs(out) do
            out[i] = nameOf(name)
        end
        return out
    end
    local first, bench = colored(S and S.dry), colored(S and S.bench)
    local lines = {}
    if #bench > 0 then
        lines[#lines + 1] = "|cff66ccffBench:|r " .. table.concat(bench, ", ")
    end
    if S and S.phase ~= "reserve" then
        -- A count, not the names: the list below marks each regular.
        lines[#lines + 1] = "|cffffd100Regulars roll first tonight:|r "
            .. (
                #first > 0 and (#first .. (#first == 1 and " player" or " players") .. ", marked Regular below.")
                or "|cff999999nobody yet (not enough past raids)|r"
            )
    elseif S then
        -- Reserving: who in the group has not reserved yet.
        local none = {}
        for name in pairs(NS.roster) do
            if not S.reserves[name] then
                none[name] = true
            end
        end
        local missing = colored(none)
        lines[#lines + 1] = #missing > 0 and ("|cffffd100No reserve yet:|r " .. table.concat(missing, ", "))
            or "|cff66ff66Everyone in the group has a reserve.|r"
    end
    firstText:SetText(table.concat(lines, "\n"))

    -- Everyone in the group plus anyone the session knows about.
    local names, seen = {}, {}
    local function add(name)
        if name and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    for name in pairs(NS.roster) do
        add(name)
    end
    local won = {}
    if S then
        for name in pairs(S.reserves) do
            add(name)
        end
        for name in pairs(S.locks) do
            add(name)
        end
        for name in pairs(S.bench or {}) do
            add(name)
        end
        for _, item in pairs(S.items) do
            if item.state == "done" then
                won[item.winner] = (won[item.winner] or 0) + 1
            end
        end
    end
    table.sort(names)
    players:Sort(names, {
        NS.Short,
        function(name)
            local spec = S and S.specs[name]
            return spec and specName(spec) or ""
        end,
        function(name)
            local res = S and S.reserves[name]
            return res and itemKey("item:" .. res) or ""
        end,
        function(name)
            return won[name] or 0
        end,
        function(name)
            return S and ((S.locks[name] and 4 or 0) + (S.host == name and 2 or (S.officers[name] and 1) or 0)) or 0
        end,
    })
    players:Set(#names, function(r, i)
        local name = names[i]
        r.data = name
        -- Bench or gone: said in Status, where it has room (not after the name).
        r.cols[1]:SetText(nameOf(name))
        local res = S and S.reserves[name]
        local spec = S and S.specs[name]
        r.cols[2]:SetText(spec and specName(spec) or "|cff999999-|r")
        r.cols[3]:SetText(res and NS.LinkOf("item:" .. res) or "")
        r.cols[4]:SetText(won[name] and (won[name] .. " won") or "")
        -- Only what sets a player apart: "can roll" on every row hid the rest.
        local st = {}
        if S then
            if not NS.roster[name] then
                st[#st + 1] = (S.bench and S.bench[name]) and "|cff66ccffOn the bench|r"
                    or "|cff999999Not in the group|r"
            end
            if S.locks[name] then
                st[#st + 1] = "|cffff8800Has an item|r"
            end
            if S.dry and S.dry[name] then
                st[#st + 1] = "|cff66ff66Regular|r"
            end
            if S.host == name then
                st[#st + 1] = "Host"
            elseif S.officers[name] then
                st[#st + 1] = "Officer"
            end
        end
        if Rules.VersionNewer(NS.VERSION, NS.versions[name]) then
            st[#st + 1] = "|cffff3333old addon|r"
        end
        r.cols[5]:SetText(table.concat(st, ", "))
        return name == raidSel
    end)

    -- Locks and specs wait until an open roll is closed (the host refuses).
    local rolling = rollOpen(S)
    -- Officer tools are for a raid still running, not one that has ended.
    local rowPicked = officer and running and raidSel ~= nil
    lockBtn:SetShown(rowPicked)
    lockBtn:SetEnabled(not rolling)
    pickHint:SetShown(officer and running and raidSel == nil)
    lockBtn:SetText((S and raidSel and S.locks[raidSel]) and "Unlock" or "Lock")
    offBtn:SetShown(rowPicked and NS.IsHost())
    offBtn:SetEnabled(raidSel ~= me)
    offBtn:SetText((S and raidSel and S.officers[raidSel]) and "Remove officer" or "Make officer")
    setSpecBtn:SetShown(rowPicked)
    setSpecBtn:SetEnabled(not rolling)

    -- Own spec: what we would report, and what the raid has on record.
    local mySpec, picked = NS.Specs.Mine()
    local onRecord = S and S.specs[me]
    local line = (reserving and "1. " or "")
        .. "Your loot spec: "
        .. (mySpec and specName(mySpec) or "|cffff8800unknown, pick one|r")
        .. (mySpec and (picked and " (confirmed)" or " |cffff8800(from talents: confirm it)|r") or "")
    confirmSpecBtn:SetShown(mySpec ~= nil and not picked)
    if onRecord and onRecord ~= mySpec then
        line = line .. "\n|cffff8800Raid has you as " .. specName(onRecord) .. " (locked).|r"
    end
    mySpecLabel:SetText(line)
    y = y - (line:find("\n") and 36 or 22)
    mySpecBtn:SetPoint("TOPLEFT", 8, y)
    y = y - 30
    ruleAt(2, y)
    rules[2]:SetShown(S ~= nil)
    y = y - 10
    resLabel:SetPoint("TOPLEFT", 0, y)
    if S then
        y = y - 22
    end
    resBox:SetPoint("TOPLEFT", 8, y)
    if reserving then
        y = y - 28
    end
    ruleAt(3, y)
    rules[3]:SetShown(S ~= nil)
    y = y - 10
    firstText:SetPoint("TOPLEFT", 0, y)
    firstText:SetPoint("TOPRIGHT", 0, y)

    local parts, owedNames = {}, {}
    for name in pairs(NS.DB.owed) do
        owedNames[#owedNames + 1] = name
    end
    table.sort(owedNames) -- the same order on every redraw
    for _, name in ipairs(owedNames) do
        for _, s in ipairs(NS.DB.owed[name]) do
            local left = Loot.TradeTimeLeft(s)
            parts[#parts + 1] = NS.ColorName(name)
                .. ": "
                .. NS.LinkOf(s)
                .. (left and (" |cffffd100(" .. left .. " left)|r") or "")
        end
    end
    owedText:SetShown(#parts > 0)
    owedClearBtn:SetShown(#parts > 0)
    owedText:SetText("Still to trade: " .. table.concat(parts, ", "))

    -- The list runs down to whatever is shown under it, so a raider with no
    -- officer buttons and nothing owed gets the whole height.
    local owed = #parts > 0
    local btnY = owed and 40 or 0
    lockBtn:SetPoint("BOTTOMLEFT", 0, btnY)
    pickHint:SetPoint("BOTTOMLEFT", 0, btnY + 6)
    local tools = officer and running
    local top = tools and (btnY + 22) or owed and 22 or nil
    local listY = top and (top + 12) or 6
    players.frame:SetPoint("BOTTOMLEFT", rpg, "BOTTOMLEFT", 4, listY)
    players.frame:SetPoint("BOTTOMRIGHT", rpg, "BOTTOMRIGHT", -26, listY)
end

UI.refresh.raid = refreshRaid
local steps = UI.STEP_BUTTON
steps.begin, steps.new, steps.spec, steps.confirm, steps.reserve = beginBtn, newBtn, mySpecBtn, confirmSpecBtn, resGlow
