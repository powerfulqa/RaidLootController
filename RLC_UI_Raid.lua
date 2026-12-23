-- RLC_UI_Raid.lua
-- The Raid page: new raid, start, wishlists, specs, the player list and the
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

local titleBox = InputBox(rpg, 180, "Raid name, e.g. MC (optional)")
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
local rules = { UI.Rule(rpg), UI.Rule(rpg), UI.Rule(rpg) }
local function ruleAt(i, y)
    rules[i]:SetPoint("TOPLEFT", 0, y)
    rules[i]:SetPoint("TOPRIGHT", 0, y)
end
local READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t "
local WAIT = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14|t "
local function setupLines(S)
    local lines = { READY .. "Raid open. Players check their spec and wishlist now." }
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

-- Your wishlist: a box for an item link, ID or name, Pick... from your
-- stars and Clear on one row; the items on it below, each a click to take
-- it off. Adding stars it in the Catalogue and taking off unstars it: the
-- stars are the wishlist (NS.AddWish, NS.Unstar in RLC_Core.lua).
local Catalog = NS.Catalog
local resLabel = Text(rpg, "GameFontNormal")
local resBox = InputBox(rpg, 170, "Item link, ID or name")
resBox:SetPoint("LEFT", resLabel, "LEFT", 196, 0)
local function itemName(s)
    local name = C_Item.GetItemInfo(s)
    if not name then
        NS.LinkOf(s) -- asks the game for it, once: the next search finds it
    end
    return name
end
-- The game loads a name only once asked. Forever has no loot journal to
-- search (EJ_GetNumTiers() is 0, measured 2026-12-20), so the Catalogue is
-- the list: ask for all its names as the box gets focus, so a name typed a
-- few seconds later is found ("\1" matches no name: it only visits them).
resBox:HookScript("OnEditFocusGained", function()
    Catalog.FindItems(NS.DB.catalog, "\1", itemName)
end)
local function addFromBox()
    local text = strtrim(resBox:GetText() or "")
    local id = NS.ItemIDFrom(text)
    if not id and text ~= "" then
        -- A name: the raid's own instance first, then the whole Catalogue.
        local S = NS.S()
        local inst = S and NS.RaidInstance(S)
        local hits = inst and Catalog.FindItems(NS.DB.catalog, text, itemName, inst) or {}
        if #hits == 0 then
            hits = Catalog.FindItems(NS.DB.catalog, text, itemName)
        end
        if #hits == 0 then
            -- Not in the Catalogue: the game finds an item by its exact name
            -- once it knows it (a link or tooltip seen, this session or before).
            hits[1] = NS.ItemIDFrom(select(2, C_Item.GetItemInfo(text)) or "")
        end
        if #hits > 1 then
            local entries = { { text = "Which one?" } }
            for i = 1, math.min(#hits, 12) do
                local hit = hits[i]
                entries[#entries + 1] = {
                    text = NS.LinkOf("item:" .. hit),
                    onClick = function()
                        resBox:SetText("")
                        NS.AddWish(hit)
                    end,
                }
            end
            showFlyout(resBox, entries, true)
            return
        end
        id = hits[1]
    end
    if id then
        resBox:SetText("")
        resBox:ClearFocus()
        NS.AddWish(id)
    elseif text == "" then
        NS.Notice("Shift-click an item into the box, or type its name or item ID.")
    else
        NS.Notice(
            "No item found by that name. Names take a few seconds to load: press Enter again, or type the item ID."
        )
    end
end
resBox:SetScript("OnEnterPressed", addFromBox)
local resBtn = Button(rpg, "Add", 60, addFromBox)
resBtn:SetPoint("LEFT", resBox, "RIGHT", 6, 0)
-- Stars from other raids' Catalogue, and the Catalogue to browse.
local PICK_MAX = 15
local pickBtn = Button(rpg, "Pick...", 64, function(self)
    local S, me = NS.S(), NS.Me()
    local entries = {}
    for id in pairs(NS.Wish()) do
        if type(id) == "number" and not (S and Rules.Wished(S, me, id)) then
            entries[#entries + 1] = {
                text = NS.LinkOf("item:" .. id),
                sort = itemKey("item:" .. id),
                onClick = function()
                    NS.AddWish(id)
                end,
            }
        end
    end
    table.sort(entries, function(a, b)
        return a.sort < b.sort
    end)
    for i = #entries, PICK_MAX + 1, -1 do
        entries[i] = nil
    end
    table.insert(entries, 1, { text = #entries > 0 and "Your other stars:" or "No other stars." })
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
    NS.Confirm("Take every item off your wishlist? Their Catalogue stars go too.", function()
        local S = NS.S()
        NS.Unstar(S and Rules.WishList(S, NS.Me()) or {})
    end)
end)
unresBtn:SetPoint("LEFT", pickBtn, "RIGHT", 4, 0)
-- A soft glow on the box: a wishlist is a choice, not a must.
local resGlow = CreateFrame("Frame", nil, rpg)
resGlow:SetPoint("TOPLEFT", resBox, "TOPLEFT", -6, 2)
resGlow:SetPoint("BOTTOMRIGHT", resBtn, "BOTTOMRIGHT", 2, -2)
resGlow:SetAlpha(0.5)
AddGlow(resGlow)
-- The items on the list, one click each to take off.
local WISH_W = 136
local wishBtns = {}
for i = 1, Rules.MAX_WISH do
    local b = CreateFrame("Button", nil, rpg)
    b:SetSize(WISH_W - 4, 18)
    b.label = Text(b)
    b.label:SetAllPoints()
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b:SetScript("OnClick", function(self)
        if IsModifiedClick() then
            local link = NS.LinkOf("item:" .. self.id)
            if NS.ItemStringOf(link) then
                HandleModifiedItemClick(link)
            end
        elseif self.open then
            NS.Unstar({ self.id })
        end
    end)
    b:SetScript("OnEnter", function(self)
        ItemTooltip(self, "item:" .. self.id)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(
            self.open and "Click: take it off your wishlist (its star goes too)." or "Wishlists are closed.",
            0.6,
            0.6,
            0.6
        )
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    wishBtns[i] = b
end
local wishHint = Text(rpg, "GameFontHighlightSmall") -- an instruction: readable, not dim grey
wishHint:SetText("Star items in the Catalogue or add them here. Wished by you alone, it is yours on your first win.")

-- Shift-clicking an item while the wishlist box has focus fills it in.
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

-- Who rolls first tonight and who is on the bench (or, while wishlists are
-- open, who has none yet), one wrapped line each. The list sits below.
local firstText = Text(rpg)
firstText:SetWordWrap(true)
firstText:SetMaxLines(6)
firstText:SetSpacing(5) -- the Bench and Regulars lines read as two blocks

-- Officers, the host and the group's leader or assistants: everyone gets
-- a nudge to check their wishlist (a window for an empty one).
local askBtn = Button(rpg, "Ask for wishlists", 130, function()
    NS.Act("ASKWISH")
end)
Tip(askBtn, "Ask everyone to check their wishlist. Raiders with none get a window to pick from. Once a minute.")

local players = List(rpg, 690, 205, { 110, 100, 170, 60, 200 }, false, function(name)
    raidSel = name
    NS.Refresh()
end, { "Player", "Spec", "Wishlist", "Won", "Status" })
-- A player's wishlist as item icons: five fit the column. Icon strings are
-- kept per item and the buffer reused, so a 40-player redraw makes little garbage.
local iconText, iconBuf = {}, {}
local function wishIcons(S, name)
    local n = 0
    for _, id in ipairs(S and Rules.WishList(S, name) or {}) do
        local s = iconText[id]
        if not s then
            local icon = NS.IconOf("item:" .. id)
            s = "|T" .. icon .. ":16:16|t"
            if icon ~= 134400 then -- not the "?" icon NS.IconOf gives an unknown item
                iconText[id] = s
            end
        end
        n = n + 1
        iconBuf[n] = s
    end
    return table.concat(iconBuf, " ", 1, n)
end
players.frame:SetPoint("TOPLEFT", firstText, "BOTTOMLEFT", 4, -26)
players.frame:SetPoint("BOTTOMLEFT", rpg, "BOTTOMLEFT", 4, 62)
players.frame:SetPoint("BOTTOMRIGHT", rpg, "BOTTOMRIGHT", -26, 62)
players.onEnter = function(row, name)
    local S = NS.S()
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(NS.ColorName(name)) -- the full name: the list shows first names
    for _, id in ipairs(S and Rules.WishList(S, name) or {}) do
        GameTooltip:AddLine("|T" .. NS.IconOf("item:" .. id) .. ":14:14|t " .. NS.LinkOf("item:" .. id))
    end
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
local pickHint = Text(rpg, "GameFontHighlightSmall") -- an instruction: readable, not dim grey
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
            text = "Refresh raid",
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
-- With no raid running its menu would hold Versions alone: then it is a
-- Versions button and opens that page at once.
local function optRunning()
    local S = NS.S()
    return S ~= nil and S.phase ~= "ended"
end
local optBtn = Button(rpg, "Options...", 90, function(self)
    if optRunning() then
        showOptions(self)
    else
        NS.ShowPage("versions")
    end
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
Tip(
    newBtn,
    "Start a new raid and open it for wishlists. For the group leader and assistants. The leader can also replace a raid whose host has left."
)
Tip(beginBtn, "Close wishlists and start handing out loot.")
Tip(endBtn, "End the raid. It stays in History.")
Tip(optBtn, function()
    return optRunning() and "Refresh raid, who has the addon, and for officers: bench, raid chat and the roll timer."
        or "Who in your group and guild has the addon."
end)
Tip(
    resBtn,
    "Add the item in the box to your wishlist: a shift-clicked link, an item ID, or a name from your Catalogue."
)
Tip(unresBtn, "Take every item off your wishlist.")
Tip(pickBtn, "Add one of your stars from another raid, or find items in the Catalogue.")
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
    -- Setting up a raid has no place while one runs (New raid would end it),
    -- nor in the raider view: a raider alone would host a raid by mistake.
    local lead = canLead()
    -- The group leader still gets it for a live raid someone else hosts:
    -- a host who left for the night would leave the raid stuck (the confirm
    -- says it ends for everyone; Rules.AcceptNew takes it from the leader).
    local takeOver = IsInGroup() and UnitIsGroupLeader("player") and not NS.IsHost()
    local canStart = lead and NS.FullView() and (not (S and S.phase == "live") or takeOver)
    titleBox:SetShown(canStart)
    newBtn:SetShown(canStart)
    local officer = NS.IsOfficer()
    beginBtn:SetShown(officer and S and S.phase == "reserve")
    endBtn:SetShown(NS.IsHost() and S.phase == "live")
    local running = S ~= nil and S.phase ~= "ended"
    optBtn:SetShown(running or lead or officer)
    optBtn:SetText(running and "Options..." or "Versions")

    -- Top to bottom in the order things happen: setup (host), your spec,
    -- your wishlist, then the raid.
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

    local mine = S and Rules.WishList(S, me) or {}
    local head = (reserving and "2. " or "")
        .. (S and S.phase == "ended" and "Your wishlist last raid" or "Your wishlist")
    resLabel:SetText(
        reserving and (head .. (" (%d of %d)"):format(#mine, Rules.MAX_WISH))
            or (head .. (#mine == 0 and ": none" or ":"))
    )
    -- "Your wishlist last raid: none" read as "you have no wishlist": once a
    -- raid has ended, the line shows only when there is something on it.
    local showWish = S ~= nil and (running or #mine > 0)
    resLabel:SetShown(showWish)
    -- Wishlists close at the first item on the list.
    local resOpen = NS.WishesOpen(S)
    resBox:SetShown(reserving)
    resBtn:SetShown(reserving)
    resBtn:SetEnabled(resOpen)
    pickBtn:SetShown(reserving)
    pickBtn:SetEnabled(resOpen)
    unresBtn:SetShown(reserving and #mine > 0)
    unresBtn:SetEnabled(resOpen)
    for i, b in ipairs(wishBtns) do
        b.id, b.open = mine[i] or false, resOpen
        b:SetShown(b.id ~= false)
        if b.id then
            b.label:SetText(NS.LinkOf("item:" .. b.id))
        end
    end
    wishHint:SetShown(reserving and #mine == 0)

    -- The raid below the wishlist: regulars, bench and the player list.
    -- An ended raid has none of these: "No raid running" means it.
    local cur = running and S or nil
    -- With no raid and no group the list would hold only you.
    local showList = cur ~= nil or IsInGroup()
    players.frame:SetShown(showList)
    players.box:SetShown(showList)

    -- First names only, unless two players here share one: surnames make
    -- every line twice as long. Hovering a row shows the full name.
    local firstCount = {}
    do
        local all = {}
        for name in pairs(NS.roster) do
            all[name] = true
        end
        for _, set in ipairs(cur and { cur.wishes, cur.locks, cur.bench or {}, cur.dry or {} } or {}) do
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
    local first, bench = colored(cur and cur.dry), colored(cur and cur.bench)
    local lines = {}
    if #bench > 0 then
        lines[#lines + 1] = "|cff66ccffBench:|r " .. table.concat(bench, ", ")
    end
    if cur and cur.phase == "live" then
        -- A count, not the names: the list below marks each regular.
        lines[#lines + 1] = "|cffffd100Regulars roll first tonight:|r "
            .. (
                #first > 0 and (#first .. (#first == 1 and " player" or " players") .. ", marked Regular below.")
                or "|cff999999nobody yet (not enough past raids)|r"
            )
    elseif cur then
        -- Wishlists open: who in the group has none yet.
        local none = {}
        for name in pairs(NS.roster) do
            if not S.wishes[name] then
                none[name] = true
            end
        end
        local missing = colored(none)
        lines[#lines + 1] = #missing > 0 and ("|cffffd100No wishlist yet:|r " .. table.concat(missing, ", "))
            or "|cff66ff66Everyone in the group has a wishlist.|r"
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
    if cur then
        for name in pairs(S.wishes) do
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
            return cur and #Rules.WishList(cur, name) or 0
        end,
        function(name)
            return won[name] or 0
        end,
        function(name)
            return cur and ((cur.locks[name] and 4 or 0) + (cur.host == name and 2 or (cur.officers[name] and 1) or 0))
                or 0
        end,
    })
    players:Set(#names, function(r, i)
        local name = names[i]
        r.data = name
        -- Bench or gone: said in Status, where it has room (not after the name).
        r.cols[1]:SetText(nameOf(name))
        local spec = S and S.specs[name]
        r.cols[2]:SetText(spec and specName(spec) or "|cff999999-|r")
        r.cols[3]:SetText(wishIcons(cur, name))
        r.cols[4]:SetText(won[name] and (won[name] .. " won") or "")
        -- Only what sets a player apart: "can roll" on every row hid the rest.
        local st = {}
        if cur then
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
    rules[2]:SetShown(showWish or showList)
    y = y - 10
    -- The label with the box beside it while open, then the items.
    resLabel:SetPoint("TOPLEFT", 0, y - (reserving and 4 or 0))
    if showWish then
        y = y - (reserving and 28 or 20)
        for i, b in ipairs(wishBtns) do
            b:SetPoint("TOPLEFT", 8 + (i - 1) * WISH_W, y)
        end
        wishHint:SetPoint("TOPLEFT", 8, y - 3)
        y = y - ((#mine > 0 or reserving) and 22 or 0)
    end
    ruleAt(3, y)
    rules[3]:SetShown(showWish and showList)
    y = y - 10
    local asking = resOpen and (officer or NS.IsLeadOrAssist(me))
    askBtn:SetShown(asking)
    askBtn:SetPoint("TOPRIGHT", 0, y + 4)
    firstText:SetPoint("TOPLEFT", 0, y)
    firstText:SetPoint("TOPRIGHT", asking and -140 or 0, y)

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

-- Ask for wishlists, on each raider's side (NS.OnWishAsk, from the ASKWISH
-- op): an empty wishlist gets a window with the raid instance's drops to
-- star, a wishlist with items one chat line. Never mid-fight: it waits.
do
    local win, list, hint, count, empty
    local rows = {}
    local askedBy -- who asked, for the window's line
    local afterFight -- an ask that came in combat
    local function fill(S)
        local wish = NS.Wish()
        local inst = NS.RaidInstance(S)
        local rec = inst and NS.DB.catalog[inst]
        win:SetTitle("Wishlist" .. (rec and (" for " .. rec.name) or ""))
        wipe(rows)
        for _, key in ipairs(rec and NS.Catalog.SortedBosses(rec) or {}) do
            local boss = rec.b[key]
            local ids = {}
            for id in pairs(boss.i) do
                if NS.Specs.SuitsMe("item:" .. id) then
                    ids[#ids + 1] = id
                end
            end
            table.sort(ids, function(a, b)
                return itemKey("item:" .. a) < itemKey("item:" .. b)
            end)
            if #ids > 0 then
                rows[#rows + 1] = { boss = boss.name }
                for _, id in ipairs(ids) do
                    rows[#rows + 1] = { id = id }
                end
            end
        end
        list:Set(#rows, function(r, i)
            local row = rows[i]
            r.data = row
            if row.boss then
                r.icon:SetTexture(nil)
                r.cols[1]:SetText("|cffffd100" .. row.boss .. "|r")
                return false
            end
            r.icon:SetTexture(NS.IconOf("item:" .. row.id))
            r.cols[1]:SetText((wish[row.id] and "|cffffd100*|r " or "") .. NS.LinkOf("item:" .. row.id))
            return wish[row.id] == true
        end)
        empty:SetShown(#rows == 0)
        empty:SetText(
            NS.RaidInstance(S)
                    and "Your Catalogue has no drops for this raid yet. Open the Catalogue to star items, or add them on the Raid tab."
                or "This raid's instance isn't known yet. It is once you are inside, or when the raid is named after it (MC, BWL). Star items in the Catalogue meanwhile."
        )
        hint:SetText(
            (askedBy and (NS.ColorName(askedBy) .. " asks for wishlists. ") or "")
                .. "Click the items you want, up to "
                .. Rules.MAX_WISH
                .. ". Wished by you alone, an item is yours if it is your first win."
        )
        count:SetText(("%d of %d on your wishlist"):format(#NS.RaidWishes(S), Rules.MAX_WISH))
    end
    local function build()
        win = CreateFrame("Frame", "RaidLootControllerWishes", UIParent, "ButtonFrameTemplate")
        win:SetSize(400, 460)
        win:SetPoint("CENTER", 0, 40)
        -- Over the main window (HIGH): a child would take the window's strata.
        win:SetFrameStrata("DIALOG")
        win:SetToplevel(true)
        win:SetMovable(true)
        win:EnableMouse(true)
        win:RegisterForDrag("LeftButton")
        win:SetScript("OnDragStart", win.StartMoving)
        win:SetScript("OnDragStop", win.StopMovingOrSizing)
        win:SetClampedToScreen(true)
        ButtonFrameTemplate_HidePortrait(win)
        tinsert(UISpecialFrames, "RaidLootControllerWishes") -- Escape closes it
        hint = Text(win, "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", 14, -30)
        hint:SetPoint("TOPRIGHT", -14, -30)
        hint:SetWordWrap(true)
        list = List(win, 380, 330, { 320 }, true, function(row)
            local S = NS.S()
            if not (row and row.id and NS.WishesOpen(S)) then
                return
            end
            if NS.Wish()[row.id] then
                NS.Unstar({ row.id })
            else
                local ok, why = NS.Star(row.id)
                if not ok then
                    NS.Print(why)
                end
            end
            fill(S)
        end)
        list.frame:SetPoint("TOPLEFT", 14, -66)
        list.frame:SetPoint("BOTTOMRIGHT", -32, 36)
        list.onEnter = function(r, row)
            if row and row.id then
                ItemTooltip(r, "item:" .. row.id)
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Click: star it or take the star off.", 0.6, 0.6, 0.6)
                GameTooltip:Show()
            end
        end
        empty = Text(list.frame, "GameFontDisable", "CENTER")
        empty:SetPoint("LEFT", 20, 0)
        empty:SetPoint("RIGHT", -20, 0)
        empty:SetWordWrap(true)
        count = Text(win, "GameFontNormal")
        count:SetPoint("BOTTOMLEFT", 16, 12)
        local done = Button(win, "Done", 80, function()
            win:Hide()
        end)
        done:SetPoint("BOTTOMRIGHT", -8, 6)
        local cat = Button(win, "Catalogue", 90, function()
            win:Hide()
            NS.ShowPage("catalog")
        end)
        cat:SetPoint("RIGHT", done, "LEFT", -6, 0)
        Tip(cat, "Open the Catalogue: every drop seen, from every raid.")
        if UI.dressWindow then -- RLC_Daylight.lua: the main window's look
            UI.dressWindow(win)
        end
    end
    -- On every NS.Refresh (RLC_UI.lua): item names arrive, the raid starts.
    function UI.wishWindow(S)
        if win and win:IsShown() then
            if NS.WishesOpen(S) then
                fill(S)
            else
                win:Hide() -- wishlists closed: nothing left to pick
            end
        end
    end
    -- The host checks the gap too (Rules.WISH_ASK_GAP); this copy does as
    -- well, so a host sending asks in a loop can't keep popping the window.
    local lastAsk = -600
    function NS.OnWishAsk(by)
        local S = NS.S()
        if not NS.WishesOpen(S) or GetTime() - lastAsk < Rules.WISH_ASK_GAP then
            return
        elseif InCombatLockdown() then
            afterFight = by
            return
        end
        lastAsk = GetTime()
        local mine = NS.RaidWishes(S)
        if #mine > 0 then
            local links = {}
            for i, id in ipairs(mine) do
                links[i] = NS.LinkOf("item:" .. id)
            end
            NS.Print(
                "%s asks everyone to check their wishlist. Yours (%d of %d): %s. Change it on the Raid tab.",
                NS.ColorName(by),
                #mine,
                Rules.MAX_WISH,
                table.concat(links, ", ")
            )
            return
        end
        if not win then
            build()
        end
        askedBy = by
        fill(S)
        win:Show()
        win:Raise()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
    end
    NS.On("PLAYER_REGEN_ENABLED", function()
        local by = afterFight
        afterFight = nil
        if by then
            NS.OnWishAsk(by)
        end
    end)
end
