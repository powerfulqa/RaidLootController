-- RLC_UI_History.lua
-- The History tab. Loads after RLC_UI.lua, which owns the window and
-- the shared widgets (NS.UI), and hands its redraw to UI.refresh.
local _, NS = ...
local Rules = NS.Rules
local UI = NS.UI
local Text, Button, Tip, List, page = UI.Text, UI.Button, UI.Tip, UI.List, UI.page
local itemKey, HOW_TEXT = UI.itemKey, UI.HOW_TEXT

local hp = page("history")
local histSel

-- Officer actions (manual awards, take-backs, locks, spec changes) so the
-- raid can see who did what.
local LOG_TEXT = {
    award = "gave an item to %s",
    undo = "took back %s's win",
    lock = "locked %s",
    unlock = "unlocked %s",
    spec = "set %s's spec",
    open = "opened an item to everyone",
    cancel = "cancelled an item",
    specs = "changed an item's specs",
    officer = "made %s an officer",
    unofficer = "removed %s as officer",
    close = "closed a roll, won by %s",
    deliv = "marked %s's item delivered",
    live = "started the raid",
    ended = "ended the raid",
    bench = "put %s on the bench",
    unbench = "took %s off the bench",
}
-- rec: the raid the entry belongs to, for the item it names.
local function logLine(e, rec)
    local item = e.key and rec and rec.items and rec.items[e.key]
    local link = item and NS.LinkOf(item.itemString) or "an item"
    local who = e.name and NS.ColorName(e.name) or "?"
    local text
    if e.what == "mlgive" then
        text = "gave " .. link .. " to " .. who .. " from the loot window"
    elseif e.what == "timer" then
        text = "set the roll timer to " .. tostring(e.key) .. " seconds"
    elseif e.what == "void" then
        text = "wiped the rolls on " .. link .. " (a boss was pulled): everyone rolls again"
    else
        text = (LOG_TEXT[e.what] or "%s"):format(e.name and NS.Short(e.name) or "")
    end
    return date("%H:%M", e.t)
        .. "  "
        .. NS.ColorName(e.by)
        .. " "
        .. text
        .. (e.kept and " |cff999999(only on your copy)|r" or "")
end

local raidsList = List(
    hp,
    260,
    380,
    { 70, 150 },
    false,
    function(id) -- as wide as the Catalogue tree: the split sits at 264 on every tab
        histSel = id
        NS.Refresh()
    end,
    { "Date", "Raid" }
)
raidsList.frame:SetPoint("TOPLEFT", 4, -20)
raidsList.frame:SetPoint("BOTTOMLEFT", hp, "BOTTOMLEFT", 4, 34)

-- Column minimums fit the pane at the smallest window, now it starts at 270.
local histItems = List(hp, 436, 350, { 150, 95, 125 }, true, nil, { "Item", "Winner", "How" })
histItems.frame:SetPoint("TOPLEFT", 270, -20)
histItems.frame:SetPoint("BOTTOMLEFT", hp, "BOTTOMLEFT", 270, 34)
histItems.frame:SetPoint("BOTTOMRIGHT", hp, "BOTTOMRIGHT", -26, 34)
-- Slim lines: raids | the picked raid's items, and above the buttons.
local split = UI.Rule(hp, true)
split:SetPoint("TOPLEFT", 264, -4)
split:SetPoint("BOTTOMLEFT", 264, 0)
local overBtns = UI.Rule(hp)
overBtns:SetPoint("BOTTOMLEFT", 270, 28)
overBtns:SetPoint("BOTTOMRIGHT", 0, 28)
-- Why the list is empty, in the middle of it (as on the Catalogue).
local histEmpty = Text(histItems.frame, "GameFontDisable", "CENTER")
histEmpty:SetPoint("LEFT", 20, 0)
histEmpty:SetPoint("RIGHT", -20, 0)
histEmpty:SetWordWrap(true)
-- Rolls (name -> number) as a list, highest first.
local function byRoll(rolls)
    local out = {}
    for name, n in pairs(rolls or {}) do
        out[#out + 1] = { name = name, n = n }
    end
    table.sort(out, function(a, b)
        return a.n > b.n
    end)
    return out
end

histItems.onEnter = function(row, item)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if item.itemString then
        GameTooltip:SetHyperlink(item.itemString)
    else -- imported, known by name only
        GameTooltip:AddLine(item.name or "?")
        GameTooltip:AddLine("Imported by name: the addon did not know this item's ID.", 0.6, 0.6, 0.6, true)
    end
    local lines = byRoll(item.rolls)
    if #lines > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Rolls")
        for _, l in ipairs(lines) do
            GameTooltip:AddDoubleLine(NS.ColorName(l.name), l.n, 1, 1, 1, 1, 1, 1)
        end
    end
    local wants = {}
    for name in pairs(item.wants) do
        wants[#wants + 1] = NS.ColorName(name)
    end
    if #wants > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Wanted by: " .. table.concat(wants, ", "), 1, 1, 1, true)
    end
    -- A win taken back: who had it, how, and the rolls then.
    local u = item.undone
    if u then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(
            "Taken back from " .. NS.ColorName(u.winner) .. " (" .. (HOW_TEXT[u.how] or "given") .. ")",
            1,
            0.5,
            0.25,
            true
        )
        for _, l in ipairs(byRoll(u.rolls)) do
            GameTooltip:AddDoubleLine(NS.ColorName(l.name), l.n, 1, 1, 1, 0.6, 0.6, 0.6)
        end
    end
    local rec = histSel and NS.DB.history[histSel]
    for _, e in ipairs(rec and rec.log or {}) do
        if e.key == item.key then
            GameTooltip:AddLine(logLine(e, rec), 1, 0.8, 0.2, true)
        end
    end
    GameTooltip:Show()
end

local logBtn = Button(hp, "Officer log", 100, function()
    local rec = histSel and NS.DB.history[histSel]
    local lines = {}
    for _, e in ipairs(rec and rec.log or {}) do
        lines[#lines + 1] = logLine(e, rec)
    end
    NS.ShowCopy("Officer log", #lines > 0 and table.concat(lines, "\n") or "None in this raid.")
end)
logBtn:SetScript("OnEnter", function(self)
    local rec = histSel and NS.DB.history[histSel]
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Officer actions")
    local log = rec and rec.log or {}
    if #log == 0 then
        GameTooltip:AddLine("None in this raid.", 0.6, 0.6, 0.6)
    end
    for i = math.max(1, #log - 29), #log do
        GameTooltip:AddLine(logLine(log[i], rec), 1, 1, 1)
    end
    GameTooltip:Show()
end)
logBtn:SetScript("OnLeave", GameTooltip_Hide)

local delBtn = Button(hp, "Delete raid", 100, function()
    local id = histSel
    if id then
        NS.Confirm("Delete this raid from history? Stats change too.", function()
            NS.DB.history[id] = nil
            -- The last raid is also the saved session (one table): drop it
            -- there too, or the next login files it in History again.
            local S = NS.S()
            if S and S.id == id then
                NS.DB.session = nil
            end
            histSel = nil
            NS.historyGen = NS.historyGen + 1
            NS.Refresh()
        end)
    end
end)
logBtn:SetPoint("BOTTOMLEFT", 266, 0)
-- Item names for export; `loading` says one was not loaded yet (asking
-- for it loads it, so the next click has it).
local loading
local function itemName(s)
    local name = C_Item.GetItemInfo(s)
    loading = loading or name == nil
    return name
end
local function tellLoading()
    if loading then
        NS.Print("Some item names were still loading. Click again in a moment to get them.")
    end
end
local discordAt -- { id, n }: the part of a long raid Discord showed last
local copyBtn = Button(hp, "Discord", 80, function()
    local rec = histSel and NS.DB.history[histSel]
    if rec then
        loading = false
        local _, parts = Rules.HistoryText(rec, date("%d %b %y", rec.started or rec.created or 0), function(s)
            return itemName(s) or ("item " .. (Rules.ItemIDOf(s) or "?"))
        end, NS.Short)
        -- A long raid comes one message at a time: each click the next.
        local n = discordAt and discordAt.id == histSel and discordAt.n % #parts + 1 or 1
        discordAt = { id = histSel, n = loading and n - 1 or n } -- names missing: this part again
        if #parts > 1 then
            NS.ShowCopy(("Raid results for Discord, part %d of %d"):format(n, #parts), parts[n])
            NS.Print("Part %d of %d: paste it as one message, then click Discord for the next.", n, #parts)
        else
            NS.ShowCopy("Raid results for Discord", parts[1])
        end
        tellLoading()
    end
end)
local function classOf(name)
    local r = NS.roster[name]
    return r and r.classFile or NS.DB.classes[name] or NS.classHeard[name]
end
local function csvOf(rec)
    return Rules.HistoryCSV(rec, date("%Y-%m-%d %H:%M", rec.started or rec.created or 0), itemName, classOf)
end
local csvBtn = Button(hp, "CSV", 60, function()
    local rec = histSel and NS.DB.history[histSel]
    loading = false
    if IsShiftKeyDown() then
        -- Every raid, oldest first, under one header row.
        local hist, ids, out = NS.DB.history, {}, {}
        for id in pairs(hist) do
            ids[#ids + 1] = id
        end
        table.sort(ids, function(a, b)
            return (hist[a].created or 0) < (hist[b].created or 0)
        end)
        for i, id in ipairs(ids) do
            local text = csvOf(hist[id])
            out[#out + 1] = i == 1 and text or (text:gsub("^[^\n]*\n?", ""))
        end
        NS.ShowCopy("All raids as CSV", #out > 0 and table.concat(out, "\n") or Rules.CSV_HEADER)
    elseif rec then
        NS.ShowCopy("Raid results as CSV", csvOf(rec))
    end
    tellLoading()
end)
copyBtn:SetPoint("LEFT", logBtn, "RIGHT", 6, 0)
csvBtn:SetPoint("LEFT", copyBtn, "RIGHT", 6, 0)
delBtn:SetPoint("LEFT", csvBtn, "RIGHT", 6, 0) -- the one that deletes, last
Tip(delBtn, "Delete the picked raid from History. Stats change too. A raid still running can't be deleted.")
Tip(
    copyBtn,
    "The picked raid's loot and who was there, as text to paste into Discord. A long raid comes in parts: click again for the next."
)
Tip(
    csvBtn,
    "The picked raid's attendance and loot as CSV, for a spreadsheet. Shift-click: every raid. Import raids reads it back."
)

-- Raids played before the addon: paste a sheet (Rules.ImportCSV), read
-- the summary, then they join History and count like the addon's own.
local pasteWin
local function raids(n)
    return n == 1 and "1 raid" or (n .. " raids")
end
-- Players this copy knows, for names a sheet shortens (Rules.NameIndex):
-- saved classes, History, the group, then guild members not known yet.
local function nameIndex()
    local full, shorts = {}, {}
    local function add(name)
        if type(name) == "string" and not full[name] then
            full[name] = true
            shorts[NS.Short(name):lower()] = true
        end
    end
    for name in pairs(NS.DB.classes) do
        add(name)
    end
    for _, rec in pairs(NS.DB.history) do
        for name in pairs(Rules.SeenIn(rec)) do
            add(name)
        end
    end
    for name in pairs(NS.roster) do
        add(name)
    end
    for typed in pairs(NS.GuildClasses()) do
        if not shorts[typed:lower()] then
            add(NS.Full(typed))
        end
    end
    local list = {}
    for name in pairs(full) do
        list[#list + 1] = name
    end
    return Rules.NameIndex(list)
end
-- Item names the Catalogue and History know, for a sheet without ids.
local function itemIndex()
    local byName = {}
    local function add(id)
        local name = id and C_Item.GetItemInfo(id)
        if name then
            byName[name:lower()] = id
        else
            loading = true
        end
    end
    for _, inst in pairs(NS.DB.catalog or {}) do
        for _, boss in pairs(type(inst) == "table" and inst.b or {}) do
            for id in pairs(type(boss) == "table" and boss.i or {}) do
                add(id)
            end
        end
    end
    for _, rec in pairs(NS.DB.history) do
        for _, it in pairs(rec.items or {}) do
            add(it.itemID)
        end
    end
    return byName
end
local function importText(text)
    local index, byName = nameIndex(), nil -- names carry no realm (NS.Full)
    loading = false
    local res, why = Rules.ImportCSV(text, {
        by = NS.Me(),
        now = GetServerTime(),
        time = function(y, m, d, hh, mm)
            return time({ year = y, month = m, day = d, hour = hh, min = mm })
        end,
        day = function(t)
            return date("%Y-%m-%d", t)
        end,
        canon = function(s)
            return Rules.ImportName(s, nil, index)
        end,
        itemKnown = function(id)
            return C_Item.GetItemInfoInstant(id) ~= nil
        end,
        itemByName = function(name)
            byName = byName or itemIndex()
            return byName[name:lower()]
        end,
        instanceOf = function(title)
            return NS.Catalog.InstanceOf(NS.DB.catalog, title)
        end,
        history = NS.DB.history,
    })
    if not res then
        NS.Print(why)
        return
    end
    for i, line in ipairs(res.problems) do
        if i > 10 then
            NS.Print("  and %d more.", #res.problems - 10)
            break
        end
        NS.Print("Skipped %s.", line)
    end
    for _, line in ipairs(res.dups) do
        NS.Print("Left out %s.", line)
    end
    if #res.raids == 0 then
        NS.Print("No raids to import.")
        return
    end
    local players, items, noInst, unlinked = {}, 0, 0, 0
    for _, raid in ipairs(res.raids) do
        for name in pairs(Rules.SeenIn(raid)) do
            players[name] = true
        end
        items = items + #raid.order
        for _, key in ipairs(raid.order) do
            unlinked = unlinked + (raid.items[key].itemString and 0 or 1)
        end
        noInst = noInst + (raid.inst and 0 or 1)
    end
    local n = 0
    for _ in pairs(players) do
        n = n + 1
    end
    local msg = ("Import %s: %d players, %d items won?"):format(raids(#res.raids), n, items)
        .. (res.replaced > 0 and (" Replaces %s imported before."):format(raids(res.replaced)) or "")
        .. (noInst > 0 and (" %s can't count toward regulars: name the raid as the game does, like Molten Core."):format(
            noInst == #res.raids and "They" or raids(noInst)
        ) or " They count toward regulars.")
        .. (#res.problems + #res.dups > 0 and " Some rows were left out (see chat)." or "")
        -- An item kept by name may only have been loading: a second try links it.
        .. (
            loading
                and unlinked > 0
                and " Some item names were still loading: click No, then Import again in a moment to link them."
            or ""
        )
    NS.Confirm(msg, function()
        for _, raid in ipairs(res.raids) do
            NS.DB.history[raid.id] = raid
            histSel = raid.id
        end
        for name, token in pairs(res.classes) do
            NS.DB.classes[name] = NS.DB.classes[name] or token
        end
        NS.historyGen = NS.historyGen + 1
        pasteWin:Hide()
        NS.Print("Imported %s into History.", raids(#res.raids))
        NS.Refresh()
    end)
end
local function showImport()
    if NS.Demo and NS.Demo.active then
        NS.Print("Leave the demo first (/rlc demo): it saves nothing.")
        return
    end
    if not pasteWin then
        local w = CreateFrame("Frame", "RaidLootControllerImport", UIParent, "ButtonFrameTemplate")
        w:SetSize(520, 360)
        w:SetPoint("CENTER", 40, -40)
        w:SetFrameStrata("DIALOG")
        w:SetToplevel(true)
        w:SetMovable(true)
        w:EnableMouse(true)
        w:RegisterForDrag("LeftButton")
        w:SetScript("OnDragStart", w.StartMoving)
        w:SetScript("OnDragStop", w.StopMovingOrSizing)
        w:SetClampedToScreen(true)
        ButtonFrameTemplate_HidePortrait(w)
        w:SetTitle("Import raids")
        tinsert(UISpecialFrames, "RaidLootControllerImport")
        local hint = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", 14, -30)
        hint:SetPoint("TOPRIGHT", -14, -30)
        hint:SetJustifyH("LEFT")
        hint:SetText(
            "Paste your raid posts from Discord with Ctrl+V, attendance and loot, as many as you like. "
                .. "Rows from a sheet work too (see Help)."
        )
        local sf = CreateFrame("ScrollFrame", nil, w, "UIPanelScrollFrameTemplate")
        -- No bar on an empty box: the template shows it once a paste overflows.
        sf.scrollBarHideable = true
        sf.ScrollBar:Hide()
        sf:SetPoint("TOPLEFT", 12, -60)
        sf:SetPoint("BOTTOMRIGHT", -32, 34)
        local box = CreateFrame("EditBox", nil, sf)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetMaxLetters(0)
        box:SetFontObject("GameFontHighlightSmall")
        box:SetWidth(470)
        box:SetScript("OnEscapePressed", function()
            w:Hide() -- one Escape closes it, focus or not
        end)
        sf:SetScrollChild(box)
        -- The empty box is one line tall: a click anywhere in it types.
        sf:SetScript("OnMouseDown", function()
            box:SetFocus()
        end)
        local go = Button(w, "Import", 100, function()
            importText(box:GetText())
        end)
        go:SetPoint("BOTTOMRIGHT", -8, 6)
        Tip(go, "Read what you pasted, then ask before adding it to History.")
        w.box = box
        pasteWin = w
        if UI.dressWindow then -- RLC_Daylight.lua: the main window's look
            UI.dressWindow(w)
        end
    end
    pasteWin:Show()
    pasteWin:Raise()
    itemIndex() -- asks the server for item names now, so they are in by the Import click
    pasteWin.box:SetFocus()
end
local importBtn = Button(hp, "Import raids...", 120, showImport)
importBtn:SetPoint("BOTTOMLEFT", 0, 0) -- in line with the other page buttons
Tip(importBtn, "Add raids played before the addon: paste your Discord raid posts, or rows from a sheet.")

local function refreshHistory()
    local hist = NS.DB.history
    local ids = {}
    for id in pairs(hist) do
        ids[#ids + 1] = id
    end
    table.sort(ids, function(a, b)
        return (hist[a].created or 0) > (hist[b].created or 0)
    end)
    if not histSel or not hist[histSel] then
        histSel = ids[1]
    end
    raidsList:Sort(ids, {
        function(id)
            return hist[id].created or 0
        end,
        function(id)
            return hist[id].title or ""
        end,
    })
    raidsList:Set(#ids, function(r, i)
        local rec = hist[ids[i]]
        r.data = ids[i]
        r.cols[1]:SetText(date("%d %b %y", rec.created or 0))
        -- Hosted by someone who was not the group leader: not proof of who won.
        r.cols[2]:SetText(
            (rec.title or "?")
                .. (rec.untrusted and " |cff808080(unverified)|r" or "")
                .. (rec.imported and " |cff808080(imported)|r" or "")
        )
        return ids[i] == histSel
    end)
    local rec = histSel and hist[histSel]
    local shown = {}
    if rec then
        for _, key in ipairs(rec.order) do
            local item = rec.items[key]
            -- Won, removed, or a win taken back (and not given again).
            if item.state == "done" or item.state == "cancelled" or item.undone then
                shown[#shown + 1] = item
            end
        end
    end
    -- What the How column says: removed and taken-back items too.
    local function howText(item)
        if item.state == "cancelled" then
            return "|cff999999removed|r"
        elseif item.state ~= "done" then
            return "|cffff8800taken back|r"
        end
        return (HOW_TEXT[item.how] or "")
            .. (item.undone and " |cffff8800(re-given)|r" or "")
            .. (item.delivered and " |cff00ff00delivered|r" or "")
    end
    histItems:Sort(shown, {
        function(item)
            return item.itemString and itemKey(item.itemString) or item.name or ""
        end,
        function(item)
            return item.winner and NS.Short(item.winner) or ""
        end,
        function(item)
            return item.state == "done" and HOW_TEXT[item.how] or item.state
        end,
    })
    histItems:Set(#shown, function(r, i)
        local item = shown[i]
        r.data = item
        r.icon:SetTexture(NS.IconOf(item.itemString))
        r.cols[1]:SetText(item.itemString and NS.LinkOf(item.itemString) or ("[" .. (item.name or "?") .. "]"))
        r.cols[2]:SetText(item.winner and NS.ColorName(item.winner) or "|cff999999-|r")
        r.cols[3]:SetText(howText(item))
    end)
    local S = NS.S()
    delBtn:SetEnabled(rec ~= nil and not (S and S.id == histSel and S.phase ~= "ended"))
    histEmpty:SetText(#ids == 0 and "No raids yet." or (rec and #shown == 0) and "Nothing was won in this raid." or "")
    logBtn:SetEnabled(rec ~= nil)
    copyBtn:SetEnabled(rec ~= nil)
    csvBtn:SetEnabled(rec ~= nil)
end

UI.refresh.history = refreshHistory
