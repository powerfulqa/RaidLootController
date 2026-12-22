-- RLC_UI_Catalog.lua
-- The Catalogue tab. Loads after RLC_UI.lua, which owns the window and
-- the shared widgets (NS.UI), and hands its redraw to UI.refresh.
local _, NS = ...
local Rules = NS.Rules
local UI = NS.UI
local Text, Button, Tip, List, page = UI.Text, UI.Button, UI.Tip, UI.List, UI.page
local ItemTooltip, itemKey = UI.ItemTooltip, UI.itemKey
-- Every item seen drop, by instance and boss. Pick an item and Wish it:
-- the stars are the wishlist (NS.Star), or shift-click it to link it in chat.

local cp = page("catalog")
local Catalog = NS.Catalog
local catBoss -- { instID, bossKey } of the selected boss
local catItem -- itemString of the selected item
local expanded = {} -- instID -> true when its bosses are listed
local expandRev = 0 -- counts expand and collapse clicks (refreshCatalog's skip)
-- Size sections (5-man, 10-man...) closed by a click, saved per account:
-- NS.DB.catSizesClosed[size] = true. All open until clicked.
local function sizesClosed()
    if type(NS.DB.catSizesClosed) ~= "table" then
        NS.DB.catSizesClosed = {}
    end
    return NS.DB.catSizesClosed
end
local catSpec, catWish = nil, false -- filters: only items for my spec (nil: not read yet), only my wishlist

-- A search scans the whole catalogue, so it waits until typing pauses.
local searchTimer
local search = UI.InputBox(cp, 230, "Search by name or ID", function()
    if searchTimer then
        searchTimer:Cancel()
    end
    searchTimer = C_Timer.NewTimer(0.25, NS.Refresh)
end)
search:SetPoint("TOPLEFT", 8, -2)
local CAT_SHOWN_MAX = 200
-- The filters are the game's own tick boxes: a button reading "Wishlist:
-- off" was read as "my wishlist is off". The redraw sets each tick from
-- its filter, so a refused click unticks again.
local function tickBox(label, onClick)
    local cb = CreateFrame("CheckButton", nil, cp, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb.Text:SetFontObject("GameFontHighlightSmall")
    cb.Text:SetText(label)
    cb:SetHitRectInsets(0, -(cb.Text:GetStringWidth() + 4), 0, 0) -- the label clicks too
    cb:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        onClick()
        NS.Refresh()
    end)
    return cb
end
local specBtn = tickBox("My spec", function()
    if not catSpec and not NS.Specs.Mine() then
        NS.Notice("Your spec is not known yet. Pick it on the Raid tab.")
        return
    end
    catSpec = not catSpec
    NS.DB.catMySpec = catSpec or nil -- remembered: it is how you shop for a wishlist
    if catSpec then
        catBoss, catItem = nil, nil -- every boss: what could I wish for?
        search:SetText("")
    end
end)
specBtn:SetPoint("LEFT", search, "RIGHT", 8, 0)
local wishOnlyBtn = tickBox("Wishlist only", function()
    catWish = not catWish
end)
wishOnlyBtn:SetPoint("LEFT", specBtn.Text, "RIGHT", 10, 0)
-- Wished items are saved per character (NS.Wish, by item ID), named in
-- chat when they drop (RLC_Catalog.lua) and marked on item tooltips. While
-- a raid in their instance takes wishlists, they are its wishlist.
local wishBtn = Button(cp, "Wish", 70, function()
    local id = catItem and Rules.ItemIDOf(catItem)
    if id and NS.Wish()[id] then
        NS.Unstar({ id })
        local S = NS.S()
        if S and S.phase ~= "ended" and not NS.WishesOpen(S) and Rules.Wished(S, NS.Me(), id) then
            NS.Notice(
                "Unstarred. Tonight's wishlist is closed, so it still counts tonight: click Not interested when it comes up.",
                true
            )
        end
    elseif id then
        local ok, why = NS.Star(id)
        if not ok then
            NS.Notice(why)
        end
    end
end)
wishBtn:SetPoint("LEFT", wishOnlyBtn.Text, "RIGHT", 12, 0)

-- itemID -> lower-case name, kept once the game knows it: a search reads
-- every record, so it should not ask the item API for each again. A miss is
-- kept as false until the game loads that item (NS.ItemInfoArrived).
local lowerNames = {}
local function lowerName(s)
    local id = Rules.ItemIDOf(s)
    if not id then
        return false
    end
    local name = lowerNames[id]
    if name == nil then
        name = C_Item.GetItemInfo(s)
        name = name and name:lower() or false
        lowerNames[id] = name
    end
    return name
end

-- The last search or wishlist scan: its matches stay until the query, the
-- wishlist, the catalogue or a missing name changes. catRev counts catalogue writes.
local catRev, catSearchKey, catSearchHits = 0, nil, nil
for _, fn in ipairs({ "Record", "ApplyOp", "Forget", "ForgetHeard" }) do
    local orig = Catalog[fn]
    if orig then
        Catalog[fn] = function(...)
            catRev = catRev + 1
            return orig(...)
        end
    end
end

-- The game loaded an item. True when the search was waiting for its name
-- (it may now find it).
function UI.itemArrived(itemID)
    if lowerNames[itemID] == false then
        lowerNames[itemID] = nil
        catRev = catRev + 1
        return true
    end
    return false
end

local tree = List(cp, 260, 330, { 220 }, false, function(row)
    if row.size then
        local closed = sizesClosed()
        closed[row.size] = not closed[row.size] or nil
        expandRev = expandRev + 1
    elseif row.bossKey == nil then
        expanded[row.instID] = not expanded[row.instID] or nil
        expandRev = expandRev + 1
    else
        -- A boss click means "show me this boss": the search and the
        -- wishlist filter would hide its drops.
        catBoss, catItem, catWish = row, nil, false
        search:SetText("")
    end
    NS.Refresh()
end, { "Instance and boss" })
tree.frame:SetPoint("TOPLEFT", 4, -46)
tree.frame:SetPoint("BOTTOMLEFT", cp, "BOTTOMLEFT", 4, 4)

local catItems = List(cp, 420, 330, { 135, 96, 66, 57 }, true, function(rec)
    if IsModifiedClick() then
        -- Only a real link: an uncached item is a "[item 123]" placeholder.
        local link = NS.LinkOf(rec.s) -- also asks the game for it
        if NS.ItemStringOf(link) then
            HandleModifiedItemClick(link)
        end
        return
    end
    catItem = rec.s
    NS.Refresh()
end, { "Item", "Dropped", "Last seen", "Seen by" })
-- Alt + right-click: remove an item from your own Catalogue (a wrong drop,
-- a quest item). Another player's addon can send it back later.
catItems.onRightClick = function(rec)
    if not IsAltKeyDown() or not rec then
        return
    end
    local id = Rules.ItemIDOf(rec.s)
    for _, hit in ipairs(id and Catalog.Find(NS.DB.catalog, id) or {}) do
        if hit.rec == rec then
            NS.Confirm(
                "Remove "
                    .. NS.LinkOf(rec.s)
                    .. " ("
                    .. hit.boss.name
                    .. ") from your Catalogue? It comes back if another player's addon sends it.",
                function()
                    if hit.boss.i[id] == rec then
                        hit.boss.i[id] = nil
                        Catalog.Forget(NS.DB.catalog)
                        if catItem == rec.s then
                            catItem = nil
                        end
                        NS.Refresh()
                    end
                end
            )
            return
        end
    end
end
catItems.frame:SetPoint("TOPLEFT", 270, -46)
catItems.frame:SetPoint("BOTTOMLEFT", cp, "BOTTOMLEFT", 270, 34)
catItems.frame:SetPoint("BOTTOMRIGHT", cp, "BOTTOMRIGHT", -26, 34)
-- In a search the second column names each item's boss (see drawLists).
local dropHead = catItems.headers[2].text
-- Slim lines: bosses | the boss's items, and above the buttons.
local split = UI.Rule(cp, true)
split:SetPoint("TOPLEFT", 264, -30)
split:SetPoint("BOTTOMLEFT", 264, 0)
local overBtns = UI.Rule(cp)
overBtns:SetPoint("BOTTOMLEFT", 270, 28)
overBtns:SetPoint("BOTTOMRIGHT", 0, 28)
-- Why the list is empty, in the middle of it, so a blank list never just looks broken.
local catEmpty = Text(catItems.frame, "GameFontDisable", "CENTER")
catEmpty:SetPoint("LEFT", 20, 0)
catEmpty:SetPoint("RIGHT", -20, 0)
catEmpty:SetWordWrap(true)
-- Who saw an item drop: "You" when we did, then the players heard from.
-- `first`: first names only, for the narrow column.
local function seenBy(rec, first)
    local names = {}
    if Catalog.OwnN(rec) > 0 then
        names[1] = "You"
    end
    for _, name in ipairs(rec.by or {}) do
        names[#names + 1] = NS.ColorName(name, first)
    end
    return names
end
local CAT_NAMES_MAX = 3 -- more than this shows as a count; the tooltip lists them
local WON_MAX = 5 -- "Won by" tooltip lines
catItems.onEnter = function(row, rec)
    ItemTooltip(row, rec.s)
    local names = seenBy(rec)
    if #names > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Seen dropping by:")
        for _, name in ipairs(names) do
            GameTooltip:AddLine(name, 1, 1, 1)
        end
        if #(rec.by or {}) >= Catalog.MAX_BY then
            GameTooltip:AddLine("and maybe more", 0.6, 0.6, 0.6)
        end
    end
    local wins = NS.Wins().byItem[Rules.ItemIDOf(rec.s)] or {}
    if #wins > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Won by:")
        for i = 1, math.min(#wins, WON_MAX) do
            GameTooltip:AddDoubleLine(NS.ColorName(wins[i].winner), date("%d %b %y", wins[i].t), 1, 1, 1, 0.6, 0.6, 0.6)
        end
        if #wins > WON_MAX then
            GameTooltip:AddLine("and " .. (#wins - WON_MAX) .. " more", 0.6, 0.6, 0.6)
        end
    end
    -- How to use the list, where it is wanted, not as a line under the page.
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Grey in the list: seen by another player, not you.", 0.6, 0.6, 0.6)
    GameTooltip:AddLine("Shift-click: link. Alt + right-click: remove.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local catAsk = Button(cp, "Ask guild", 90, function()
    Catalog.Ask("GUILD", true)
    if IsInGroup() then
        Catalog.Ask("GROUP", true)
    end
    NS.AskVersions(true) -- so everyone with the addon shows on the Versions page
    NS.Notice("Asked your guild and group for loot they have seen.", true)
end)
catAsk:SetPoint("BOTTOMLEFT", 266, 0)
-- boss: a tree row { instID, bossKey }. Also Alt + right-click on the row.
local function forgetBoss(boss)
    local inst = boss and NS.DB.catalog[boss.instID]
    local rec = inst and inst.b[boss.bossKey]
    if rec then
        NS.Confirm("Forget every drop seen for " .. rec.name .. " (" .. inst.name .. ")?", function()
            if inst.b[boss.bossKey] ~= rec then
                return -- gone already
            end
            inst.b[boss.bossKey] = nil
            if not next(inst.b) then
                NS.DB.catalog[boss.instID] = nil
            end
            Catalog.Forget(NS.DB.catalog)
            if catBoss and catBoss.instID == boss.instID and catBoss.bossKey == boss.bossKey then
                catBoss, catItem = nil, nil
            end
            NS.Refresh()
        end)
    end
end
tree.onRightClick = function(row)
    if IsAltKeyDown() and row and row.bossKey ~= nil then
        forgetBoss(row)
    end
end
-- Loot other players' addons shared: forget it all, keep what you saw.
local function forgetShared()
    NS.Confirm("Forget all loot other players' addons shared with you? What you saw drop yourself stays.", function()
        local dropped = Catalog.ForgetHeard(NS.DB.catalog) or 0
        catBoss, catItem = nil, nil
        NS.Notice("Kept only loot you saw yourself. Dropped " .. dropped .. " shared items.", true)
        NS.Refresh()
    end)
end
-- Rare and destructive: one menu at the end of the row, each entry with
-- its own Yes/No. Alt + right-click on a boss or an item forgets that one.
local catForget = Button(cp, "Forget...", 90, function(self)
    local entries = { { text = "Forget" } }
    local inst = catBoss and NS.DB.catalog[catBoss.instID]
    if inst and inst.b[catBoss.bossKey] then
        entries[#entries + 1] = {
            text = "The picked boss",
            onClick = function()
                forgetBoss(catBoss)
            end,
        }
    end
    if Catalog.ForgetHeard then
        entries[#entries + 1] = { text = "Loot shared by others", onClick = forgetShared }
    end
    UI.showFlyout(self, entries)
end)
catForget:SetPoint("LEFT", catAsk, "RIGHT", 6, 0)
Tip(
    specBtn,
    "Show only items that suit your loot spec. With no boss picked, it lists them from every boss: handy for building a wishlist."
)
Tip(wishOnlyBtn, "Show only your starred items, from every boss.")
Tip(
    wishBtn,
    "Star the picked item (up to 5 per raid instance). Your stars are your wishlist for a raid where they drop, and you are told when one drops."
)
Tip(catAsk, "Ask your guild and group for drops you have not seen, and who has the addon.")
Tip(
    catForget,
    "Delete the picked boss and its drops, or all loot other players' addons shared with you (what you saw yourself stays)."
)

local sortedBosses = Catalog.SortedBosses

local scrollToPick = false -- once drawn, scroll the tree so the picked boss shows
local function drawLists()
    local cat = NS.DB.catalog
    local insts = {}
    for instID in pairs(cat) do
        insts[#insts + 1] = instID
    end
    table.sort(insts, function(a, b)
        return cat[a].name < cat[b].name
    end)
    -- One section per group size (0: not known), each in name order.
    local bySize, pickedSize = {}, nil
    for _, instID in ipairs(insts) do
        local size = Catalog.SizeOf(cat[instID], instID) or 0
        bySize[size] = bySize[size] or {}
        table.insert(bySize[size], instID)
        if catBoss and catBoss.instID == instID then
            pickedSize = size
        end
    end
    local rows = {}
    local sizes = { unpack(Catalog.SIZES) }
    sizes[#sizes + 1] = 0
    for _, size in ipairs(sizes) do
        if bySize[size] then
            rows[#rows + 1] = { size = size }
        end
        for _, instID in ipairs(not sizesClosed()[size] and bySize[size] or {}) do
            rows[#rows + 1] = { instID = instID }
            if expanded[instID] then
                for _, key in ipairs(sortedBosses(cat[instID])) do
                    rows[#rows + 1] = { instID = instID, bossKey = key }
                end
            end
        end
    end
    tree:Set(#rows, function(r, i)
        local row = rows[i]
        r.data = row
        if row.size then
            r.cols[1]:SetText(
                (sizesClosed()[row.size] and "+ " or "- ")
                    .. "|cff66ccff"
                    .. (row.size > 0 and row.size .. "-man" or "Size not known")
                    .. "|r"
            )
            -- Folded with the picked boss inside: lit, as the game's own
            -- lists light a closed parent. Unlit, the boss in view on the
            -- right was taken for another one still open (seen 2026-12-22).
            return sizesClosed()[row.size] == true and pickedSize == row.size
        end
        local inst = cat[row.instID]
        if row.bossKey == nil then
            r.cols[1]:SetText("  " .. (expanded[row.instID] and "- " or "+ ") .. "|cffffd100" .. inst.name .. "|r")
            return not expanded[row.instID] and catBoss ~= nil and catBoss.instID == row.instID
        end
        local boss = inst.b[row.bossKey]
        r.cols[1]:SetText("       " .. boss.name .. " |cff999999(" .. boss.kills .. " kills)|r")
        return catBoss ~= nil and catBoss.instID == row.instID and catBoss.bossKey == row.bossKey
    end)
    if scrollToPick and catBoss then
        scrollToPick = false
        for i, row in ipairs(rows) do
            if row.instID == catBoss.instID and row.bossKey == catBoss.bossKey then
                C_Timer.After(0, function() -- the scroll range is set once the rows are laid out
                    local sf = tree.frame
                    sf:SetVerticalScroll(math.min(math.max(0, (i - 4) * 22), sf:GetVerticalScrollRange()))
                end)
                break
            end
        end
    end

    -- Right side: the selected boss's items, or every match for the search
    -- (within the wishlist when that filter is on).
    local query = (search:GetText() or ""):lower()
    local byID = query:find("^%d+$") ~= nil -- digits also find an item by ID
    local wish = NS.Wish()
    local shown = {}
    -- My spec with no boss picked: every item, across all bosses.
    local listing = query ~= "" or catWish or (catSpec and not catBoss)
    if listing then
        local key = table.concat({ query, tostring(cat), catRev, tostring(catWish), NS.wishGen, tostring(wish) }, "\0")
        if key ~= catSearchKey then
            catSearchKey, catSearchHits = key, {}
            for _, inst in pairs(cat) do
                for _, boss in pairs(inst.b) do
                    for _, rec in pairs(boss.i) do
                        local name = query ~= "" and lowerName(rec.s)
                        local idHit = byID and tostring(Rules.ItemIDOf(rec.s)):sub(1, #query) == query
                        if
                            (not catWish or wish[Rules.ItemIDOf(rec.s)])
                            and (query == "" or idHit or (name and name:find(query, 1, true)))
                        then
                            catSearchHits[#catSearchHits + 1] = { rec = rec, label = boss.name }
                        end
                    end
                end
            end
        end
        for i, e in ipairs(catSearchHits) do
            shown[i] = e
        end
    elseif catBoss then
        local boss = cat[catBoss.instID] and cat[catBoss.instID].b[catBoss.bossKey]
        if boss then
            -- Our own counts when we have them; numbers only heard from
            -- others are shown dimmed and marked.
            local ok = Catalog.OwnKills(boss)
            for _, rec in pairs(boss.i) do
                local on = Catalog.OwnN(rec)
                local label
                if rec.n == 0 then
                    label = "|cff808080not seen yet|r" -- on the raid's loot list (Catalog.LIST)
                elseif on == 0 then
                    -- Only other players' addons saw it: said in words, not by the grey alone.
                    label = catBoss.bossKey == 0 and ("heard " .. rec.n .. "x")
                        or string.format("heard %d of %d", rec.n, boss.kills)
                    label = "|cff808080" .. label .. "|r"
                elseif catBoss.bossKey == 0 then
                    label = "seen " .. on .. "x"
                else
                    label = string.format(
                        "%d of %d kills (%d%%)",
                        on,
                        math.max(ok, on),
                        math.floor(on / math.max(ok, on, 1) * 100 + 0.5)
                    )
                end
                shown[#shown + 1] = { rec = rec, label = label }
            end
        end
    end
    if catSpec then
        -- At most 100 new items judged per frame (about 3 ms): a whole
        -- catalogue at once held one frame for 10 ms or more.
        local suited, budget, later = {}, { n = 100 }, false
        for _, e in ipairs(shown) do
            local ok, wait = NS.Specs.SuitsMe(e.rec.s, budget)
            later = later or wait
            if ok then
                suited[#suited + 1] = e
            end
        end
        shown = suited
        if later then
            NS.Refresh()
        end
    end
    -- One row frame per match: keep it bounded. After the filter, so the
    -- rows shown are the first matches that pass it.
    local more = #shown > CAT_SHOWN_MAX
    for i = #shown, CAT_SHOWN_MAX + 1, -1 do
        shown[i] = nil
    end
    -- A search lists items from many bosses: its second column names the boss.
    dropHead:SetText(listing and "Boss" or "Dropped")
    if more ~= (UI.catMore == true) then
        UI.catMore = more
        NS.Refresh() -- the tab's hint line says the list stops short
    end
    table.sort(shown, function(a, b)
        if a.rec.n ~= b.rec.n then
            return a.rec.n > b.rec.n
        end
        return a.rec.s < b.rec.s
    end)
    catItems:Sort(shown, {
        function(e)
            return itemKey(e.rec.s)
        end,
        function(e)
            return listing and e.label or e.rec.n
        end,
        function(e)
            return e.rec.t
        end,
        function(e)
            return #seenBy(e.rec)
        end,
    })
    local why
    if #shown == 0 then
        if catWish and not next(wish) then
            why = "Your wishlist is empty. Pick an item and click Wish to star it."
        elseif query ~= "" or catWish then
            why = catWish and "None of your starred items match." or "Nothing matches your search."
        elseif catSpec and (catBoss or next(cat)) then
            why = "Nothing here suits your loot spec. Turn My spec off to see everything."
        elseif catBoss then
            why = "No drops recorded for this boss yet."
        else
            why = "Pick a boss on the left to see what it drops."
        end
    end
    catEmpty:SetText(why or "")
    catEmpty:SetShown(why ~= nil)
    catItems:Set(#shown, function(r, i)
        local e = shown[i]
        r.data = e.rec
        r.icon:SetTexture(NS.IconOf(e.rec.s))
        r.cols[1]:SetText((wish[Rules.ItemIDOf(e.rec.s)] and "|cffffd100*|r " or "") .. NS.LinkOf(e.rec.s))
        r.cols[2]:SetText(e.label)
        r.cols[3]:SetText(e.rec.t > 0 and date("%d %b %y", e.rec.t) or "")
        local names = seenBy(e.rec, true)
        if #names > CAT_NAMES_MAX then
            r.cols[4]:SetText(#names .. (#(e.rec.by or {}) >= Catalog.MAX_BY and "+" or "") .. " players")
        else
            r.cols[4]:SetText(table.concat(names, ", "))
        end
        return e.rec.s == catItem
    end)
end

-- Both lists refill up to 200 rows, and the window redraws on every op and
-- roster change. So they redraw at once for anything clicked or typed here,
-- and for anything else (drops, kills, names, item loads) at most once a
-- second, with a redraw queued for the last change.
-- The first time the tab has something to show, open on a boss instead of
-- an empty pane: the instance we are in, else the one with the latest drop.
local autoPicked = false
local function autoPick()
    autoPicked = true
    local cat = NS.DB.catalog
    if catBoss or catSpec or catWish or (search:GetText() or "") ~= "" then
        return
    end
    local here = select(8, GetInstanceInfo())
    local pick = here and cat[here] and here
    if not pick then
        local latest = -1
        for instID, inst in pairs(cat) do
            for _, boss in pairs(inst.b) do
                for _, rec in pairs(boss.i or {}) do
                    if (rec.t or 0) > latest then
                        latest, pick = rec.t or 0, instID
                    end
                end
            end
        end
    end
    local key = pick and sortedBosses(cat[pick])[1]
    if key then
        expanded[pick] = true
        expandRev = expandRev + 1
        catBoss = { instID = pick, bossKey = key }
        scrollToPick = true
    end
end

local catSig, catDrawn, catQueued = nil, 0, false
local function refreshCatalog()
    if catSpec == nil then
        catSpec = NS.DB.catMySpec == true -- the saved choice, read once
    end
    if catSpec and NS.Specs.Mine() == nil then
        catSpec = nil -- off until the spec is known (talents load late), then the saved choice again
    end
    -- /rlc demo swaps the catalogue: a boss from the other one shows nothing.
    if catBoss and not NS.DB.catalog[catBoss.instID] then
        catBoss, catItem, autoPicked = nil, nil, false
    end
    if not autoPicked and next(NS.DB.catalog) then
        autoPick()
    end
    local sig = table.concat({
        tostring(NS.DB.catalog),
        catRev,
        expandRev,
        tostring(catBoss and catBoss.instID),
        tostring(catBoss and catBoss.bossKey),
        tostring(catItem),
        (search:GetText() or ""):lower(),
        tostring(catSpec),
        tostring(NS.Specs.Mine()),
        tostring(catWish),
        NS.wishGen,
        tostring(NS.Wish()),
        tostring(catItems.sortCol),
        tostring(catItems.desc),
    }, "\0")
    local wait = 1 - (GetTime() - catDrawn)
    if sig ~= catSig or wait <= 0 then
        catSig, catDrawn = sig, GetTime()
        drawLists()
    elseif not catQueued then
        catQueued = true
        C_Timer.After(wait, function()
            catQueued = false
            NS.Refresh()
        end)
    end

    local wish = NS.Wish()
    specBtn:SetChecked(catSpec == true)
    wishOnlyBtn:SetChecked(catWish == true)
    wishBtn:SetEnabled(catItem ~= nil)
    wishBtn:SetText(catItem and wish[Rules.ItemIDOf(catItem)] and "Unwish" or "Wish")
end

UI.refresh.catalog = refreshCatalog
