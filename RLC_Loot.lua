-- RLC_Loot.lua
-- Where items come from and how they reach the winner.
--
--   * Rolls: the Roll button calls the game's own /roll. The server picks
--     the number and prints it to the group, so nobody can fake one. The
--     HOST reads those lines here and turns each into a ROLLSEEN request;
--     Rules decides whether it counts.
--   * In: an officer adds items from an open loot window (master loot), by
--     dropping an item from their bags on the window, or with /rlc add.
--   * Out: on an award the host gives the item by master loot when the
--     loot window holds it; otherwise the winner is owed the item and it is
--     put into the trade window the next time the host trades them.
local _, NS = ...
local Rules = NS.Rules

local Loot = {}
NS.Loot = Loot

-- The master looter's unit, or nil when loot is not on Master Looter.
-- The second return says whether loot is on Master Looter.
local function masterLooterUnit()
    local method, partyID, raidID = C_PartyInfo.GetLootMethod()
    if method ~= Enum.LootMethod.Masterlooter then
        return nil, false
    end
    return raidID and ("raid" .. raidID) or partyID == 0 and "player" or partyID and ("party" .. partyID) or nil, true
end
Loot.MasterLooter = masterLooterUnit -- the host's setup checklist (Raid tab)

-- ---- rolls -----------------------------------------------------------------

-- Inventory slots an item would replace, by equip location. Two slots for
-- rings, trinkets and one-hand weapons: both are sent.
-- ponytail: ranged/relic assume slot 18 (Classic layout); Forever unmeasured.
local SLOTS = {
    INVTYPE_HEAD = { 1 },
    INVTYPE_NECK = { 2 },
    INVTYPE_SHOULDER = { 3 },
    INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_2HWEAPON = { 16, 17 }, -- replaces the off hand too
    INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_THROWN = { 18 },
    INVTYPE_RELIC = { 18 },
}

-- What this player wears where itemString would go, as the WANT request's
-- worn field ("item:1,item:2"), or nil. Officers see it to judge how big
-- an upgrade is; it is advice, never a rule.
function Loot.WornFor(itemString)
    local equipLoc = select(4, C_Item.GetItemInfoInstant(itemString))
    local parts = {}
    for _, slot in ipairs(SLOTS[equipLoc] or {}) do
        parts[#parts + 1] = NS.ItemStringOf(GetInventoryItemLink("player", slot))
    end
    local worn = table.concat(parts, ",")
    if #worn > Rules.MAX_WORN then
        worn = parts[1] or "" -- two long itemStrings: the first slot is enough
    end
    return worn ~= "" and worn or nil
end

local rollPattern, toldHidden = nil, false
local function resetHidden()
    toldHidden = false
end
NS.On("ENCOUNTER_END", resetHidden)
NS.On("PLAYER_ENTERING_WORLD", resetHidden)

-- The last roll-like system lines the host saw, for /rlc report (saved, so
-- a /reload keeps them). One real raid then shows whether rolls read inside
-- a raid instance and whether a roll from outside the group reaches us.
-- Secret lines carry no text: a run of them is one entry with a count.
Loot.ROLL_LOG_MAX = 30
local function logRoll(what, text)
    local log = RaidLootControllerDB and RaidLootControllerDB.rollLog
    -- A group demo's rolls are real players' /rolls: worth keeping (marked).
    local demo = NS.Demo and NS.Demo.active
    if not log or (demo and not NS.Demo.group) then
        return
    end
    local last = log[#log]
    if what == "secret" and last and last.what == "secret" then
        last.n = last.n + 1
        return
    end
    log[#log + 1] = {
        t = GetServerTime(),
        what = what,
        text = text and Rules.Cut(text, 120),
        n = 1,
        fight = C_InstanceEncounter.IsEncounterInProgress() == true,
        demo = demo or nil,
    }
    while #log > Loot.ROLL_LOG_MAX do
        table.remove(log, 1)
    end
end

NS.On("CHAT_MSG_SYSTEM", function(text)
    if not NS.IsHost() and not NS.debug then
        return
    end
    -- System lines can be secret on this client (a boss fight, some
    -- instances); reading one would throw. The host hears it once per
    -- fight or zone.
    if not NS.CanRead(text) then
        logRoll("secret")
        if not toldHidden then
            toldHidden = true
            NS.Print("Rolls can't be read right now (usually during a boss fight). Ask for them again later.")
        end
        return
    end
    rollPattern = rollPattern or Rules.FormatPattern(RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)")
    local name, roll, low, high = Rules.ParseRoll(text, rollPattern)
    if name then
        logRoll(NS.roster[NS.Canon(name, true) or ""] and "read" or "outside group", text)
    elseif text:find("%(%d+%-%d+%)") then
        logRoll("no match", text)
    end
    if NS.debug and (name or text:find("%(%d+%-%d+%)")) then
        NS.Print("debug: %q -> %s", text, name and (name .. " rolled " .. roll) or ("no match for " .. rollPattern))
    end
    if name and NS.IsHost() then
        NS.HandleRequest(NS.Me(), { "ROLLSEEN", NS.Canon(name, true), roll, low, high })
    end
end)

-- ---- items in ----------------------------------------------------------------

-- Loot-window items at or above the quality setting that this window has
-- not already sent to the session. Keyed by loot source + slot, so a
-- second copy of the same item on the same boss still counts.
local added = {}

-- The open loot window's items at or above the quality setting:
-- { slot, itemString, source (corpse GUID), key }. The catalogue reads it too.
-- Fast-loot addons take slots on LOOT_READY, before
-- LOOT_OPENED, so every read adds to a snapshot kept until LOOT_CLOSED: a
-- slot looted away still counts. Keyed by source + slot, so a slot read on
-- both events is one entry.
-- A loot slot's key: its source (the corpse) and slot number.
local function slotKey(slot)
    return tostring(GetLootSourceInfo(slot)) .. ":" .. slot
end

local snap, snapKeys = {}, {}
function Loot.LootSlots()
    for slot = 1, GetNumLootItems() do
        local link = GetLootSlotLink(slot)
        local _, _, _, _, quality = GetLootSlotInfo(slot)
        local s = NS.ItemStringOf(link)
        if s and quality and quality >= NS.DB.minQuality then
            local source = GetLootSourceInfo(slot)
            local key = slotKey(slot)
            if not snapKeys[key] then
                snapKeys[key] = true
                snap[#snap + 1] = { slot = slot, itemString = s, source = source, key = key }
            end
        end
    end
    return snap
end
NS.On("LOOT_READY", Loot.LootSlots)

function Loot.PendingFromWindow()
    local n = 0
    for _, e in ipairs(Loot.LootSlots()) do
        if not added[e.key] then
            n = n + 1
        end
    end
    return n
end

-- Without Master Looter whoever loots a drop keeps it, so an item that is
-- not in our bags may never reach its winner. Said once per add, never
-- refused: the looter can still trade it.
function Loot.WarnAdd(itemString)
    local id = Rules.ItemIDOf(itemString)
    local _, ml = masterLooterUnit()
    if id and NS.IsOfficer() and not ml and C_Item.GetItemCount(id) == 0 then
        NS.Print(
            "%s is not in your bags and loot is not on Master Looter. Whoever looted it must trade it to the winner.",
            NS.LinkOf(itemString)
        )
    end
end

function Loot.AddFromWindow()
    for _, e in ipairs(Loot.LootSlots()) do
        if not added[e.key] then
            added[e.key] = true
            Loot.WarnAdd(e.itemString)
            NS.Act("ADD", e.itemString, e.key)
        end
    end
end

-- An item picked up from the bags and dropped on the window.
function Loot.AddFromCursor()
    local kind, _, link = GetCursorInfo()
    if kind == "item" then
        local s = NS.ItemStringOf(link)
        ClearCursor()
        if s then
            NS.Act("ADD", s)
        end
    end
end

-- ---- items out ---------------------------------------------------------------

local function sameItem(a, b)
    return a and b and Rules.ItemIDOf(a) == Rules.ItemIDOf(b)
end

-- Two passes: the exact itemString first (right item level and bonuses),
-- then the same item ID, for when the client re-encodes the string.
-- `get(i)` returns the itemString at position i of 1..n.
local function bestMatch(n, get, itemString, skip)
    for pass = 1, 2 do
        for i = 1, n do
            if not (skip and skip[i]) then
                local s = get(i)
                if s and (s == itemString or (pass == 2 and sameItem(s, itemString))) then
                    return i
                end
            end
        end
    end
end

-- Whether `unit` is the master looter's unit (false when unknown).
local function isUnit(unit, mlUnit)
    local same = unit and mlUnit and UnitIsUnit(unit, mlUnit) -- can be secret
    return NS.CanRead(same) and same == true
end

-- Whether this client hands won items over: the master looter when loot
-- is on Master Looter (only they can give from the loot window, and the
-- drops are in their bags otherwise), else the raid host.
function Loot.IAmGiver()
    local unit, ml = masterLooterUnit()
    if ml then
        return isUnit("player", unit)
    end
    return NS.IsHost()
end

-- Whether the canonical `name` is the master looter now. A stale roster
-- entry may be another player, so it never is.
function Loot.IsMasterLooter(name)
    local r = name and NS.roster[name]
    return r ~= nil and not r.stale and isUnit(r.unit, (masterLooterUnit())) or false
end

-- Put a win on the owed list: it goes in the trade window next time.
local function owe(winner, itemString)
    local owed = NS.DB.owed
    owed[winner] = owed[winner] or {}
    table.insert(owed[winner], itemString)
    Loot.OwedChanged()
    if NS.Demo and NS.Demo.active then
        return -- listed to show the step; a demo never trades
    end
    NS.Print(
        "Trade %s to %s. It goes in the trade window when you trade them.",
        NS.LinkOf(itemString),
        NS.ColorName(winner)
    )
end

-- Master loot given and not yet confirmed: loot slot -> { winner, itemString }.
-- A give can fail (full bags, unique item, out of range), so the win only
-- counts as delivered once the slot empties. A failure, or the window
-- closing first, puts it on the owed list instead.
local giving, lastGive = {}, nil
local byHand = {} -- loot slot -> { winner, itemString }: waiting for the master looter

-- The master looter giving a slot from Blizzard's own menu: if it is a
-- win given by hand and goes to its winner, confirm it like our own give.
-- A session item given to anyone but its winner (or before it has one) is
-- logged for the whole raid, so it shows in everyone's History.
local function sessionItemAt(slot)
    local S = NS.S()
    if not S or S.phase == "ended" then
        return
    end
    local src = slotKey(slot)
    local s = NS.ItemStringOf(GetLootSlotLink(slot))
    for _, item in pairs(S.items) do
        if item.src == src and sameItem(s, item.itemString) then
            return item
        end
    end
end

if GiveMasterLoot then
    hooksecurefunc("GiveMasterLoot", function(slot, index)
        local raw = GetMasterLootCandidate(slot, index)
        local name = NS.CanRead(raw) and NS.Canon(raw) or nil
        local g = byHand[slot]
        if g and name then -- given: to the winner it is delivered, to anyone else not owed
            byHand[slot] = nil
            if name == g.winner then
                giving[slot], lastGive = g, slot
            end
        end
        local item = name and sessionItemAt(slot)
        if item and item.winner ~= name then
            NS.Act("MLGAVE", item.key, name)
        end
    end)
end

function Loot.Deliver(item)
    local winner = item.winner
    -- ponytail: master loot is unmeasured on Forever (checklist 3); without
    -- the API the item falls through to the owed list and a trade.
    -- A demo win is made up: it never gives a real item away.
    local demo = NS.Demo and NS.Demo.active
    if not demo and Loot.lootOpen and GetMasterLootCandidate and GiveMasterLoot and select(2, masterLooterUnit()) then
        -- Only the slot this drop was added from (two copies of one item on
        -- a boss: give the right one), and only for a win the rules decided.
        -- An item typed in by ID, or given by hand, is the master looter's
        -- call: an officer could otherwise add any drop and give it away.
        local slot
        for i = 1, GetNumLootItems() do
            if item.src and slotKey(i) == item.src then
                slot = sameItem(NS.ItemStringOf(GetLootSlotLink(i)), item.itemString) and i or nil
                break
            end
        end
        -- The rules decided only if the winner is the top roller, or the one
        -- reserver who did not need to roll. Anything else (given by hand,
        -- or to a lower roller) a person decided: the master looter's call.
        local rolls, reservers = item.rolls or {}, 0
        for name in pairs(item.restrict or {}) do
            reservers = reservers + (NS.ClassOf(name) and 1 or 0)
        end
        local byRules = item.how ~= "manual"
            and (
                Rules.Top({ rolls = rolls }) == winner
                or (item.how == "reserve" and next(rolls) == nil and reservers == 1 and item.restrict[winner])
            )
        if slot and not byRules and winner ~= NS.Me() then
            -- The master looter's call. Delivered only once they give this
            -- slot to the winner (the GiveMasterLoot hook below); an emptied
            -- slot alone could be anyone's doing. Owed if the window closes.
            byHand[slot] = { winner = winner, itemString = item.itemString }
            NS.Print(
                "%s was given %s by hand. Give it from the loot window if that is right.",
                NS.ColorName(winner),
                NS.LinkOf(item.itemString)
            )
            return
        end
        if slot then
            for i = 1, 40 do
                local name = GetMasterLootCandidate(slot, i)
                if NS.CanRead(name) and name and NS.Canon(name) == winner then
                    giving[slot], lastGive = { winner = winner, itemString = item.itemString }, slot
                    GiveMasterLoot(slot, i)
                    return
                end
            end
            NS.Print(
                "%s can't receive master loot (out of range?). Loot the item yourself and trade it.",
                NS.ColorName(winner)
            )
        end
    end
    if winner == NS.Me() then
        Loot.MarkDelivered(winner, item.itemString)
        return -- the giver won it: it is theirs to loot or already in their bags
    end
    owe(winner, item.itemString)
end

NS.On("LOOT_SLOT_CLEARED", function(slot)
    local g = giving[slot]
    if g then
        giving[slot] = nil
        Loot.MarkDelivered(g.winner, g.itemString)
    end
end)

-- The master loot refusals. They do not name the slot, so act only when
-- exactly one give is in flight; with more, LOOT_CLOSED owes what is left.
NS.On("UI_ERROR_MESSAGE", function(_, message)
    local g = lastGive and giving[lastGive]
    if not g or next(giving, next(giving)) ~= nil or not NS.CanRead(message) then
        return
    end
    if
        message == ERR_LOOT_MASTER_INV_FULL
        or message == ERR_LOOT_MASTER_UNIQUE_ITEM
        or message == ERR_LOOT_MASTER_OTHER
    then
        giving[lastGive] = nil
        NS.Print("Master loot to %s failed: %s", NS.ColorName(g.winner), message)
        owe(g.winner, g.itemString)
    end
end)

Loot.lootOpen = false
NS.On("LOOT_OPENED", function()
    Loot.lootOpen = true
    -- Solo loot (a dungeon, a mob in the world) is never a raid's.
    if IsInGroup() and NS.IsOfficer() and Loot.PendingFromWindow() > 0 then
        NS.Show()
    end
    if NS.Refresh then
        NS.Refresh()
    end
end)
NS.On("LOOT_CLOSED", function()
    Loot.lootOpen = false
    snap, snapKeys = {}, {}
    for _, t in ipairs({ giving, byHand }) do
        for slot, g in pairs(t) do
            t[slot] = nil
            owe(g.winner, g.itemString)
        end
    end
    lastGive = nil
    if NS.Refresh then
        NS.Refresh()
    end
end)

-- A win taken back (UNDO): its winner is no longer owed it at loot close.
function Loot.Forget(winner, itemString)
    for _, t in ipairs({ giving, byHand }) do
        for slot, g in pairs(t) do
            if g.winner == winner and sameItem(g.itemString, itemString) then
                t[slot] = nil
            end
        end
    end
end

-- Mark the win of `itemString` by `winner` delivered, if this raid has one
-- not marked yet. Only the host and officers can (the host checks it).
-- Deferred a frame: it is called from inside NS.ApplyOps.
function Loot.MarkDelivered(winner, itemString)
    C_Timer.After(0, function()
        local S = NS.S()
        if not (S and NS.IsOfficer()) then
            return
        end
        for _, key in ipairs(S.order) do
            local it = S.items[key]
            if
                it.state == "done"
                and it.winner == winner
                and not it.delivered
                and sameItem(it.itemString, itemString)
            then
                NS.Act("DELIV", key)
                return
            end
        end
    end)
end

-- The trade in progress: who with, and what was in our slots when either
-- side last accepted. Whatever we hand over in a completed trade comes off
-- the owed list, however it got into the window.
local tradeWho, given = nil, {}

NS.On("TRADE_SHOW", function()
    wipe(given)
    tradeWho = nil
    if NS.Demo and NS.Demo.active then
        return -- the demo's owed list is made up: never put real items in a trade
    end
    -- The trade partner, by unit: their roster name is the one owed lists
    -- use, however the realm part reads for "npc".
    local who
    for name, r in pairs(NS.roster) do
        if not r.stale and isUnit(r.unit, "npc") then
            who = name
        end
    end
    who = who or NS.UnitIdentity("npc")
    tradeWho = who
    if not who then
        if next(NS.DB.owed) then
            NS.Print("Can't read who you are trading with, so won items were not put in. Add them by hand.")
        end
        return
    end
    local list = NS.DB.owed[who]
    if not list or #list == 0 then
        return
    end
    -- Flatten the bags once so bestMatch can scan them by index.
    local bagSlots = {}
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            bagSlots[#bagSlots + 1] = { bag = bag, slot = slot }
        end
    end
    local function bagItem(i)
        local b = bagSlots[i]
        return NS.ItemStringOf(C_Container.GetContainerItemLink(b.bag, b.slot))
    end
    local picks, used = {}, {}
    for _, itemString in ipairs(list) do
        local at = #picks < 6 and bestMatch(#bagSlots, bagItem, itemString, used)
        if at then
            used[at] = true
            picks[#picks + 1] = bagSlots[at]
        end
    end
    -- One item per 0.1 s: placing them all at once can fail. Stop if the trade closed or changed partner.
    for k, b in ipairs(picks) do
        C_Timer.After(0.1 * k, function()
            if tradeWho ~= who or not TradeFrame:IsShown() then
                return
            end
            C_Container.PickupContainerItem(b.bag, b.slot)
            ClickTradeButton(k)
            ClearCursor() -- a failed placement must not ride into the next pickup
        end)
    end
    if #picks > 0 then
        NS.Print(
            "Putting %d won item(s) for %s in the trade window. Check them, then trade.",
            #picks,
            NS.ColorName(who)
        )
    end
end)

-- Accepting locks the window (any change un-accepts), so what is in our
-- slots now is what the trade gives.
NS.On("TRADE_ACCEPT_UPDATE", function()
    wipe(given)
    for slot = 1, 6 do
        given[#given + 1] = NS.ItemStringOf(GetTradePlayerItemLink(slot))
    end
end)

NS.On("UI_INFO_MESSAGE", function(_, message)
    if not tradeWho or #given == 0 or not NS.CanRead(message) or message ~= ERR_TRADE_COMPLETE then
        return
    end
    local list = NS.DB.owed[tradeWho] -- nil if nothing owed, or "/rlc owed" cleared it
    for _, s in ipairs(given) do
        for i = #(list or {}), 1, -1 do
            if sameItem(list[i], s) then
                table.remove(list, i)
                break
            end
        end
        Loot.MarkDelivered(tradeWho, s)
    end
    if list and #list == 0 then
        NS.DB.owed[tradeWho] = nil
    end
    tradeWho = nil
    wipe(given)
    Loot.OwedChanged()
end)

-- How long a bag copy of itemString can still be traded, as the game
-- words it ("1 hour 47 min"), or nil (not in the bags, or no time limit).
-- Each answer is kept 30 s or until the bags change: the Raid tab asks on
-- every redraw, and finding it means scanning every bag slot and building
-- a tooltip. The game shows only minutes anyway.
local tradeTimePattern
local tradeLeft, tradeLeftAt = {}, -100 -- itemID -> text or false
NS.On("BAG_UPDATE_DELAYED", function()
    tradeLeftAt = -100
end)
function Loot.TradeTimeLeft(itemString)
    if not BIND_TRADE_TIME_REMAINING then
        return nil
    end
    tradeTimePattern = tradeTimePattern or Rules.FormatPattern(BIND_TRADE_TIME_REMAINING)
    if GetTime() - tradeLeftAt > 30 then
        wipe(tradeLeft)
        tradeLeftAt = GetTime()
    end
    local id = Rules.ItemIDOf(itemString)
    if not id or tradeLeft[id] ~= nil then
        return id and tradeLeft[id] or nil
    end
    tradeLeft[id] = false
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            if C_Container.GetContainerItemID(bag, slot) == id then
                local data = C_TooltipInfo.GetBagItem(bag, slot)
                for _, line in ipairs(data and data.lines or {}) do
                    -- Tooltip text can be secret in a fight: matching it would throw.
                    local left = NS.CanRead(line.leftText)
                        and type(line.leftText) == "string"
                        and line.leftText:match(tradeTimePattern)
                    if left then
                        tradeLeft[id] = left
                        return left
                    end
                end
            end
        end
    end
end

-- An owed item about to lose its trade time is lost to its winner: warn
-- once per item when 20 minutes or less are left.
local TRADE_WARN_MIN = 20
local tradeWarned = {}
C_Timer.NewTicker(60, function()
    if not (NS.DB and NS.DB.owed and next(NS.DB.owed)) or C_InstanceEncounter.IsEncounterInProgress() then
        return -- nothing owed, or a boss fight (tooltips may be secret): next minute
    end
    for winner, list in pairs(NS.DB.owed) do
        for _, itemString in ipairs(list) do
            local left = Loot.TradeTimeLeft(itemString)
            local mins = Rules.TradeMinutes(left)
            local key = winner .. "\t" .. itemString
            if mins and mins <= TRADE_WARN_MIN and not tradeWarned[key] then
                tradeWarned[key] = true
                PlaySound(SOUNDKIT.RAID_WARNING)
                NS.Print(
                    "|cffff8800Trade %s to %s soon: %s left, then it can't be traded.|r",
                    NS.LinkOf(itemString),
                    NS.ColorName(winner),
                    left
                )
            end
        end
    end
end)

-- ---- class restriction from the tooltip -------------------------------------

local classPattern, classByName

-- Mask of the classes named on the item's "Classes:" line, or 0. `data` is
-- the item's tooltip data when the caller already has it.
function Loot.TooltipClassMask(itemString, data)
    data = data or C_TooltipInfo.GetHyperlink(itemString)
    if not data or not data.lines then
        return 0
    end
    if not classByName then
        classPattern, classByName = Rules.FormatPattern(ITEM_CLASSES_ALLOWED), {}
        for id = 1, GetNumClasses() do
            local className = GetClassInfo(id)
            if className then
                classByName[className] = id
            end
        end
    end
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        local list = type(text) == "string" and text:match(classPattern)
        if list then
            local mask = 0
            for className in list:gmatch("[^,]+") do
                local id = classByName[strtrim(className)]
                if id then
                    mask = mask + Rules.ClassBit(id)
                end
            end
            return mask
        end
    end
    return 0
end

-- ---- tooltip lines and bag marks --------------------------------------------
-- Any item tooltip (bags, chat links, the Loot tab) says what the addon
-- knows about the item: who reserved it tonight, who the host still owes
-- it to, where it drops, and when you last won one. Items the host owes
-- someone are also marked in the bags, ready for the trade.

-- itemID -> list of short names the host still owes it to. Built on first
-- use after Loot.OwedChanged, not on every tooltip update or bag repaint.
local owedCache
local function owedMap()
    if not owedCache then
        owedCache = {}
        for name, list in pairs(NS.DB.owed) do
            for _, s in ipairs(list) do
                local id = Rules.ItemIDOf(s)
                if id then
                    owedCache[id] = owedCache[id] or {}
                    table.insert(owedCache[id], NS.Short(name))
                end
            end
        end
    end
    return owedCache
end

-- When I last won this item in a saved raid, or nil.
local function lastWon(id)
    local me = NS.Me()
    for _, w in ipairs(NS.Wins().byItem[id] or {}) do -- newest first
        if w.winner == me then
            return w.t
        end
    end
end

local function annotate(tooltip)
    if
        not NS.DB
        or NS.DB.tooltip == false
        or (tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip)
        or tooltip:IsForbidden()
    then
        return
    end
    local _, link = tooltip:GetItem()
    if not NS.CanRead(link) then
        return
    end
    local id = link and Rules.ItemIDOf(NS.ItemStringOf(link) or "")
    if not id then
        return
    end
    local lines = {}
    local S = NS.S()
    if S and S.wishes and next(S.wishes) then
        local set, n = Rules.Wishers(S, id)
        if n > 0 then
            local names = {}
            for name in pairs(set) do
                names[#names + 1] = NS.Short(name)
            end
            table.sort(names)
            lines[#lines + 1] = "Wishlisted by " .. table.concat(names, ", ")
        end
    end
    local owed = owedMap()[id]
    if owed then
        lines[#lines + 1] = "|cff00ff00Trade to " .. table.concat(owed, ", ") .. "|r"
    end
    local hits = NS.Catalog.Find(NS.DB.catalog, id)
    if hits then
        -- Own counts (ok, on) when we saw kills ourselves, else what we heard,
        -- dimmed. Saved data without ok/on is all our own (RLC_Catalog.lua).
        local function own(h)
            return NS.Catalog.OwnN(h.rec), NS.Catalog.OwnKills(h.boss)
        end
        local h = hits[1]
        for i = 2, #hits do
            local a, b = own(hits[i]), own(h)
            if a > b or (a == b and hits[i].rec.n > h.rec.n) then
                h = hits[i]
            end
        end
        local more = #hits > 1 and string.format(" and %d more", #hits - 1) or ""
        local n, kills = own(h)
        if h.rec.n == 0 then -- on the raid's loot list, never seen to drop (Catalog.LIST)
            lines[#lines + 1] = string.format("|cff999999Drops from %s (not seen yet)%s|r", h.boss.name, more)
        elseif kills > 0 and n > 0 then
            lines[#lines + 1] = string.format(
                "Drops from %s (%d%%, %d of %d kills)%s",
                h.boss.name,
                math.floor(100 * n / math.max(kills, n) + 0.5),
                n,
                math.max(kills, n),
                more
            )
        else
            lines[#lines + 1] = string.format(
                "|cff999999Drops from %s (%d of %d kills, heard)%s|r",
                h.boss.name,
                h.rec.n,
                math.max(h.boss.kills, h.rec.n),
                more
            )
        end
    end
    if NS.Wish()[id] then
        lines[#lines + 1] = "On your wishlist"
    end
    local last = lastWon(id)
    if last then
        lines[#lines + 1] = "You won this on " .. date("%d %b %y", last)
    end
    for i, text in ipairs(lines) do
        tooltip:AddLine((i == 1 and "|cffff8800RaidLoot:|r " or "    ") .. text, 1, 1, 1)
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, annotate)
end

-- Bag marks. Forever's bags are Mainline container frames: hook each
-- frame's UpdateItems (ContainerFrame_Update does not exist here; measured
-- by WoWClearance 2026-09-19). GetSlotAndBagID returns slot first.
-- Our marks, kept here and not as fields on Blizzard's bag frames and
-- buttons: we never write to frames we do not own.
local markOf = setmetatable({}, { __mode = "k" }) -- item button -> our texture
local frameMarked = setmetatable({}, { __mode = "k" }) -- bag frame -> true while any mark shows
local function paintFrame(frame)
    if not (NS.DB and frame and frame.EnumerateItems) or frame:IsForbidden() then
        return
    end
    local owed = owedMap()
    if not next(owed) and not frameMarked[frame] then
        return -- nothing owed and nothing to clear: the usual case
    end
    local any = false
    for _, button in frame:EnumerateItems() do
        local slot, bag -- not "x and f()": that keeps only f's first return
        if button.GetSlotAndBagID then
            slot, bag = button:GetSlotAndBagID()
        end
        local id = bag and slot and C_Container.GetContainerItemID(bag, slot)
        local on = id ~= nil and owed[id] ~= nil
        if on and not markOf[button] then
            local t = button:CreateTexture(nil, "OVERLAY")
            t:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
            t:SetBlendMode("ADD")
            t:SetVertexColor(0.2, 1, 0.2)
            t:SetAllPoints()
            markOf[button] = t
        end
        if markOf[button] then
            markOf[button]:SetShown(on)
        end
        any = any or on
    end
    frameMarked[frame] = any or nil
end

local frames -- built on first use: the bag frames exist by then
local function containerFrames()
    if not frames then
        frames = { _G.ContainerFrameCombinedBags }
        for i = 1, _G.NUM_CONTAINER_FRAMES or 13 do
            frames[#frames + 1] = _G["ContainerFrame" .. i]
        end
    end
    return frames
end

-- BetterBags (MIT) hides those container frames, so there owed items go in
-- a category of their own instead. Optional: without BetterBags nothing
-- here runs. Its Categories module is internal (AceAddon), so every piece
-- is checked and a failure only reaches the error frame.
local BB_CATEGORY = "RaidLoot: Owed"
local bbCategories, bbContext, bbFiled
local function hookBetterBags()
    local ace = LibStub and LibStub("AceAddon-3.0", true)
    local bb = ace and ace:GetAddon("BetterBags", true)
    local cats = bb and bb:GetModule("Categories", true)
    local ctx = bb and bb:GetModule("Context", true)
    if not (cats and ctx and cats.RegisterCategoryFunction and cats.WipeCategory and cats.ReprocessAllItems) then
        return
    end
    cats:RegisterCategoryFunction("RaidLootController", function(data)
        local id = NS.DB and data and data.itemInfo and data.itemInfo.itemID
        return id and owedMap()[id] and BB_CATEGORY or nil
    end)
    bbCategories, bbContext = cats, ctx
    bbFiled = next(owedMap()) ~= nil
end

-- BetterBags files an item once and keeps it there, so empty the category
-- and have it work every item out again. Costly: only when something is or
-- was owed.
local function refileBetterBags()
    local any = next(owedMap()) ~= nil
    if any or bbFiled then
        local ctx = bbContext:New("RaidLootController")
        bbCategories:WipeCategory(ctx, BB_CATEGORY)
        bbCategories:ReprocessAllItems(ctx)
    end
    bbFiled = any
end

NS.On("PLAYER_LOGIN", function()
    for _, frame in ipairs(containerFrames()) do
        if frame.UpdateItems then
            hooksecurefunc(frame, "UpdateItems", paintFrame)
        end
    end
    hookBetterBags()
end)

-- Call after any change to NS.DB.owed: rebuilds the lookup, repaints open
-- bags and redraws the window.
function Loot.OwedChanged()
    owedCache = nil
    for _, frame in ipairs(containerFrames()) do
        if frame:IsShown() then
            paintFrame(frame)
        end
    end
    if bbCategories then
        local ok, err = pcall(refileBetterBags)
        if not ok then
            geterrorhandler()(err)
        end
    end
    if NS.Refresh then
        NS.Refresh()
    end
end
