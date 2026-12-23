-- RLC_Catalog.lua
-- The loot catalogue: every notable item the addon has seen drop, filed
-- under instance and boss, with how many kills it dropped in. Browsed on the
-- Catalogue tab and used to pick reserves.
--
-- Where drops come from:
--   * Your own loot windows inside a dungeon or raid. A loot window opened
--     within BOSS_WINDOW seconds of a boss kill in the same instance counts
--     for that boss; anything else is filed under Trash.
--   * ENCOUNTER_LOOT_RECEIVED, which names the encounter directly.
--   * Other raiders: whoever opens a corpse broadcasts each drop ("CD") to
--     the group, so raiders who never open the corpse still record it.
--
-- Counting: an item's `n` is the number of distinct kills it dropped in,
-- and a boss's `kills` is how many kills were seen. Each is keyed by a kill
-- id so the same kill seen twice (own window plus a broadcast) counts once.
-- Boss kills use "E<encounterID>:<10-minute bucket>", the same on every
-- client present; trash uses the corpse GUID.
--
-- Sharing with players who were not there: on login a client sends a digest
-- of its catalogue to its guild (and to its group when it joins one). A
-- peer that knows more about an instance waits a random moment, then sends
-- that instance; anyone else about to answer sees it and stays quiet.
-- Everyone listening merges what goes past. Merging keeps the larger count
-- and the later time, so it is safe to receive the same data many times.
--
-- Heard is not seen: besides the shown counts (kills, n, the larger of
-- seen and heard) each boss and item keeps the count we saw ourselves
-- (ok, on). Only those go into our digest and our answers, so a fake number
-- dies with whoever heard it. Saved data without ok/on is all our own.
-- Only wire data is held to the caps, so our own drops always fit; what we
-- serve is cut to the same caps, so a capped receiver can catch up.
--
-- The data functions at the top are pure Lua (tests/test_catalog.lua loads
-- them under stock lua5.1); the event glue is at the bottom.
local _, NS = ...
local Rules = NS.Rules

local Catalog = {}
NS.Catalog = Catalog

Catalog.MAX_INSTANCES = 300
Catalog.MAX_BOSSES = 80
Catalog.MAX_ITEMS = 150
Catalog.MAX_COUNT = 9999
Catalog.MAX_RECORDS = 20000 -- items across the whole catalogue
Catalog.KILL_MEMORY = 4 -- recent kill ids remembered per item and boss
Catalog.MAX_BY = 5 -- other players remembered per item as having seen it drop (saved per record)

-- ---- data (pure) -----------------------------------------------------------

local function cleanName(s)
    if type(s) ~= "string" then
        return nil
    end
    s = Rules.Cut(s:gsub("[%c%^|]", ""), 60)
    return s ~= "" and s or nil
end

local int = Rules.Int

local function count(t)
    local n = 0
    for _ in pairs(t) do
        n = n + 1
    end
    return n
end

-- Item records in the whole catalogue, counted once and then kept up to
-- date as records are added. Catalog.Forget resets it after a deletion.
local totals = setmetatable({}, { __mode = "k" })
local function total(cat)
    if not totals[cat] then
        local n = 0
        for _, inst in pairs(cat) do
            for _, boss in pairs(inst.b) do
                n = n + count(boss.i)
            end
        end
        totals[cat] = n
    end
    return totals[cat]
end

-- itemID -> { { boss, rec }, ... }, built on first lookup, extended as records
-- are added and dropped on deletion. Entries are the live tables, so counts
-- that rise later show without a rebuild.
local index = setmetatable({}, { __mode = "k" })

local full = setmetatable({}, { __mode = "k" }) -- cat -> true: nothing heard-only to evict

function Catalog.Forget(cat)
    totals[cat], index[cat], full[cat] = nil, nil, nil
end

local function addHit(idx, id, boss, rec)
    idx[id] = idx[id] or {}
    table.insert(idx[id], { boss = boss, rec = rec })
end

Catalog.MAX_WISH = 5 -- starred items per raid instance (Rules.MAX_WISH must match)
NS.MAX_WISH = Catalog.MAX_WISH

-- The starred item IDs that drop in one instance, sorted.
function Catalog.WishesIn(cat, wish, instID)
    local out, seen, inst = {}, {}, cat[instID]
    for _, boss in pairs(inst and inst.b or {}) do
        for id in pairs(boss.i) do
            if wish[id] and not seen[id] then
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    table.sort(out)
    return out
end

-- May this item be starred? True, or false and the name of an instance it
-- drops in that already holds max stars. Unstarring is always allowed.
function Catalog.CanWish(cat, wish, itemID, max)
    if wish[itemID] then
        return true
    end
    for instID, inst in pairs(cat) do
        for _, boss in pairs(inst.b) do
            if boss.i[itemID] and #Catalog.WishesIn(cat, wish, instID) >= max then
                return false, inst.name
            end
        end
    end
    return true
end

-- An instance's boss keys in the order they were first seen, trash last.
-- Bosses on Catalog.LIST (boss.o, set by Catalog.Seed) come after the
-- others, in fight order: a timestamp is far below 1e10.
local function rank(boss)
    return boss.o and 1e10 + boss.o or boss.f or 0
end
function Catalog.SortedBosses(inst)
    local keys = {}
    for key in pairs(inst.b) do
        keys[#keys + 1] = key
    end
    table.sort(keys, function(a, b)
        if (a == 0) ~= (b == 0) then
            return b == 0 -- trash last
        end
        return rank(inst.b[a]) < rank(inst.b[b])
    end)
    return keys
end

-- A character's wishlist for a raid in instID (nil: not known): what is on
-- it now (cur) and still starred, then the stars that drop there. An item
-- added by hand that drops elsewhere stays while starred. At most max, the
-- items already on it first; ok(itemID) == false leaves one out (it does
-- not suit the loot spec). Sorted item IDs.
function Catalog.RaidWishes(cat, wish, instID, cur, max, ok)
    local out, seen = {}, {}
    local function add(id)
        if #out < max and wish[id] and not seen[id] and (not ok or ok(id) ~= false) then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    for _, id in ipairs(cur) do
        add(id)
    end
    for _, id in ipairs(instID and Catalog.WishesIn(cat, wish, instID) or {}) do
        add(id)
    end
    table.sort(out)
    return out
end

Catalog.FIND_MAX = 20
-- Item IDs for what a player typed: digits match an ID or its start, other
-- text is a plain, case-blind part of the name (nameOf(itemString) may give
-- nil while an item loads). instID limits it to one instance.
function Catalog.FindItems(cat, text, nameOf, instID)
    text = tostring(text or ""):lower()
    if text == "" then
        return {}
    end
    local digits = text:find("^%d+$") ~= nil
    local seen, hits = {}, {}
    for id, inst in pairs(cat) do
        if instID == nil or id == instID then
            for _, boss in pairs(inst.b) do
                for itemID, rec in pairs(boss.i) do
                    if not seen[itemID] then
                        local name = nameOf(rec.s)
                        name = type(name) == "string" and name:lower() or nil
                        local ok
                        if digits then
                            ok = tostring(itemID):sub(1, #text) == text
                        else
                            ok = name ~= nil and name:find(text, 1, true) ~= nil
                        end
                        if ok then
                            seen[itemID] = true
                            hits[#hits + 1] = { id = itemID, name = name or "" }
                        end
                    end
                end
            end
        end
    end
    table.sort(hits, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.id < b.id
    end)
    local out = {}
    for i = 1, math.min(#hits, Catalog.FIND_MAX) do
        out[i] = hits[i].id
    end
    return out
end

-- Where an item drops: a list of { boss, rec }, or nil.
function Catalog.Find(cat, itemID)
    if not index[cat] then
        local idx = {}
        for _, inst in pairs(cat) do
            for _, boss in pairs(inst.b) do
                for id, rec in pairs(boss.i) do
                    addHit(idx, id, boss, rec)
                end
            end
        end
        index[cat] = idx
    end
    return index[cat][itemID]
end

-- An itemString whose id fits the wire's integer range.
local function validItem(s)
    return Rules.ValidItemString(s) and (Rules.ItemIDOf(s) or 0) <= Rules.MAX_ID
end

-- Kills and drop count we saw ourselves (old saved data: all of it).
local function ownKills(boss)
    return boss.ok or (boss.w and 0 or boss.kills)
end
local function ownN(rec)
    return rec.on or (rec.w and 0 or rec.n)
end
Catalog.OwnKills, Catalog.OwnN = ownKills, ownN

-- Whether an instance, boss or item record holds only heard data.
local function heardOnly(e)
    if e.b then
        for _, boss in pairs(e.b) do
            if not heardOnly(boss) then
                return false
            end
        end
        return true
    elseif e.i then
        if ownKills(e) > 0 then
            return false
        end
        for _, rec in pairs(e.i) do
            if ownN(rec) > 0 then
                return false
            end
        end
        return true
    end
    return ownN(e) == 0
end

-- Make room under a cap: drop one entry of t that holds only heard data,
-- so junk from the wire cannot fill a cap for good. False if none.
local function evict(cat, t)
    for k, e in pairs(t) do
        if heardOnly(e) then
            t[k] = nil
            if e.s and totals[cat] then
                -- One item record: count it off and take it out of the
                -- search index, so a flood at the cap does not recount or
                -- reindex the whole catalogue per message.
                totals[cat] = totals[cat] - 1
                local hits = index[cat] and index[cat][k]
                for i = #(hits or {}), 1, -1 do
                    if hits[i].rec == e then
                        table.remove(hits, i)
                    end
                end
                if hits and #hits == 0 then
                    index[cat][k] = nil
                end
            else
                Catalog.Forget(cat)
            end
            return true
        end
    end
    return false
end

-- evict, anywhere in the catalogue (the whole-catalogue cap). A failed
-- search is remembered until the catalogue changes, so a flood at the cap
-- costs one scan, not one per message.
local function evictAny(cat)
    if full[cat] then
        return false
    end
    for _, inst in pairs(cat) do
        for _, boss in pairs(inst.b) do
            if evict(cat, boss.i) then
                return true
            end
        end
    end
    full[cat] = true
    return false
end

-- A new item record, or nil when a cap says no (wire data only).
local function newRecord(cat, boss, itemString, wire)
    if
        wire
        and (
            (count(boss.i) >= Catalog.MAX_ITEMS and not evict(cat, boss.i))
            or (total(cat) >= Catalog.MAX_RECORDS and not evictAny(cat))
        )
    then
        return nil
    end
    totals[cat] = total(cat) + 1
    local rec, id = { s = itemString, n = 0, on = 0, t = 0 }, Rules.ItemIDOf(itemString)
    boss.i[id] = rec
    if index[cat] then
        addHit(index[cat], id, boss, rec)
    end
    return rec
end

-- Remember a kill id in a short list. Returns false if it was already
-- there. Several ids, not one: re-opening an older corpse after a newer one
-- must not count it again. A plain string is the old one-id form.
local function remember(holder, field, killId)
    local list = holder[field]
    if type(list) ~= "table" then
        list = { list }
        holder[field] = list
    end
    for _, id in ipairs(list) do
        if id == killId then
            return false
        end
    end
    table.insert(list, 1, killId)
    list[Catalog.KILL_MEMORY + 1] = nil
    return true
end

-- Note that `by` saw this item drop: the sender of a CD or CE that names
-- it (a CE carries only the sender's own sightings). rec.by is a list of
-- names, ours never in it. True when the name is new.
local function sawIt(rec, by)
    if not by then
        return false
    end
    rec.by = rec.by or {}
    for _, name in ipairs(rec.by) do
        if name == by then
            return false
        end
    end
    if #rec.by >= Catalog.MAX_BY then
        return false
    end
    rec.by[#rec.by + 1] = by
    return true
end

-- Names from bare CI ops: a CI alone never makes an instance (300 of them
-- would fill the cap), it only names one a later CB or CE makes.
-- The group size a CI carries is kept the same way (heardSizes).
local heardNames, heardSizes, heardNameCount = {}, {}, 0

-- Find or create an instance, respecting the cap for wire data.
function Catalog.Instance(cat, instID, instName, wire)
    local inst = cat[instID]
    if not inst then
        if wire and count(cat) >= Catalog.MAX_INSTANCES and not evict(cat, cat) then
            return nil
        end
        inst = { name = instName or heardNames[instID] or ("Instance " .. instID), hs = heardSizes[instID], b = {} }
        cat[instID] = inst
    elseif instName and not wire then
        inst.name = instName -- what we saw ourselves beats a heard name
    end
    return inst
end

-- Find or create a boss. Returns nil when a cap stops a NEW entry from
-- the wire.
function Catalog.Boss(cat, instID, instName, bossKey, bossName, t, wire)
    local inst = Catalog.Instance(cat, instID, instName, wire)
    if not inst then
        return nil
    end
    local boss = inst.b[bossKey]
    if not boss then
        if wire and count(inst.b) >= Catalog.MAX_BOSSES and not evict(cat, inst.b) then
            return nil
        end
        boss = {
            name = bossName or (bossKey == 0 and "Trash" or ("Boss " .. bossKey)),
            kills = 0,
            ok = 0,
            f = t or 0,
            i = {},
        }
        inst.b[bossKey] = boss
    elseif bossName and (not wire or boss.name:find("^Boss %d")) then
        boss.name = bossName -- ours, or a real name for a placeholder
    end
    if t and t > 0 and (boss.f == 0 or t < boss.f) then
        boss.f = t
    end
    return boss
end

-- Group size by instance ID, for when the game has not told us (see
-- Catalog.SizeOf: what the game says while we are inside comes first). From the Forever client's
-- own tables, build 1.60.1.70888, as listed per instance on
-- wowforevertalents.com/dungeons (read 2026-11-15). Barrow Deeps and Hyjal
-- Summit were not in that build: an instance missing here is placed once
-- you, or a player who shares their catalogue with you, has been inside.
local KNOWN_SIZE = {
    [33] = 5, -- Shadowfang Keep
    [34] = 5, -- Stormwind Stockade
    [36] = 5, -- Deadmines
    [43] = 5, -- Wailing Caverns
    [47] = 5, -- Razorfen Kraul
    [48] = 5, -- Blackfathom Deeps
    [70] = 5, -- Uldaman
    [90] = 5, -- Gnomeregan
    [109] = 5, -- Sunken Temple
    [129] = 5, -- Razorfen Downs
    [189] = 5, -- Scarlet Monastery
    [209] = 5, -- Zul'Farrak
    [230] = 5, -- Blackrock Depths
    [289] = 5, -- Scholomance
    [329] = 5, -- Stratholme
    [349] = 5, -- Maraudon
    [389] = 5, -- Ragefire Chasm
    [429] = 5, -- Dire Maul
    [2784] = 5, -- Demon Fall Canyon
    [2875] = 5, -- Karazhan Crypts
    -- New in Forever.
    [2959] = 5, -- City of Dalaran
    [2970] = 5, -- The Drowned City
    [2974] = 5, -- Blackmaw Hold
    [2994] = 5, -- Alcaz Prison
    [2998] = 5, -- Excavation Site: Wetlands
    [2999] = 5, -- Ruins of Lordaeron
    [3001] = 5, -- The Shaper's Terrace
    [3065] = 5, -- The Hall of Thanes
    [3109] = 5, -- Manor Mistmantle
    [3039] = 10, -- Krol'dok Stronghold
    [3052] = 10, -- The Barrow Deeps
    [2981] = 20, -- Hyjal Summit
    [229] = 10, -- Blackrock Spire
    [309] = 20, -- Zul'Gurub
    [509] = 20, -- Ruins of Ahn'Qiraj
    [2832] = 25, -- Nightmare Grove
    [249] = 40, -- Onyxia's Lair
    [409] = 40, -- Molten Core
    [469] = 40, -- Blackwing Lair
    [531] = 40, -- Temple of Ahn'Qiraj
    [533] = 40, -- Naxxramas
    [2789] = 40, -- The Tainted Scar
    [2791] = 40, -- Storm Cliffs
    [2804] = 40, -- The Crystal Vale
    [2856] = 40, -- Scarlet Enclave
}

-- Raid names a sheet may use for an instance above (Catalog.InstanceOf):
-- the game's name and the short ones guilds type, lower case.
local RAID_NAMES = {
    [229] = { "blackrock spire", "ubrs" },
    [309] = { "zul'gurub", "zg" },
    [509] = { "ruins of ahn'qiraj", "aq20" },
    [2832] = { "nightmare grove" },
    [3039] = { "krol'dok stronghold" },
    [249] = { "onyxia's lair", "onyxia", "ony" },
    [409] = { "molten core", "mc" },
    [469] = { "blackwing lair", "bwl" },
    [531] = { "temple of ahn'qiraj", "aq40" },
    [533] = { "naxxramas", "naxx" },
    [2789] = { "the tainted scar", "tainted scar" },
    [2791] = { "storm cliffs" },
    [2804] = { "the crystal vale", "crystal vale" },
    [2856] = { "scarlet enclave" },
    [2981] = { "hyjal summit", "hyjal" },
    [3052] = { "the barrow deeps", "barrow deeps" },
}

-- The instance a raid title names ("Molten Core", "MC week 3", "Naxx
-- 12/12"): the catalogue's own names first (as the game spells them, new
-- raids too), then RAID_NAMES. A name must end at a word's end. nil when
-- none does.
function Catalog.InstanceOf(cat, title)
    title = tostring(title or ""):lower()
    local function starts(name)
        return name ~= "" and title:sub(1, #name) == name and not title:sub(#name + 1, #name + 1):find("[%w\128-\255]")
    end
    for id, inst in pairs(cat or {}) do
        if
            type(id) == "number"
            and type(inst) == "table"
            and type(inst.name) == "string"
            and starts(inst.name:lower())
        then
            return id
        end
    end
    for id, list in pairs(RAID_NAMES) do
        for _, name in ipairs(list) do
            if starts(name) then
                return id
            end
        end
    end
end

-- The Catalogue's sections, by group size. A section shows only when an
-- instance is in it.
Catalog.SIZES = { 5, 10, 20, 25, 40 }

-- Which section an instance goes in: one of SIZES, or nil when its size is
-- not known. In order: inst.size (what the game said while we were inside),
-- the table above, then inst.hs (what another player's addon said: only a
-- last resort, it cannot be checked).
function Catalog.SizeOf(inst, instID)
    local n = inst.size or KNOWN_SIZE[instID] or inst.hs
    if type(n) ~= "number" or n < 1 then
        return nil
    end
    for _, size in ipairs(Catalog.SIZES) do
        if n <= size then
            return size
        end
    end
    return Catalog.SIZES[#Catalog.SIZES]
end

-- Drop everything we only heard: shown counts fall back to our own, and
-- items, bosses and instances with nothing of our own go. Undoes a
-- poisoned merge. Returns how many item records were dropped.
-- What the raids drop, before anyone has seen it: item IDs from Wowhead's
-- WoW: Forever pages, each checked against the game's own item data
-- (2026-12-20). Catalog.Seed files them with no drops, so the Catalogue,
-- its search and wishlist stars know them at once. Real drops still count
-- up from 0, and an item raiders see that is not here is kept as before.
-- { instance ID, name, { encounter ID, boss name, "item IDs" }, ... },
-- in fight order. Encounter 0 is Trash: drops of bosses without an
-- encounter (Solakar Flamewreath, Jed Runewatcher, Goraluk Anvilcrack) and
-- items whose boss is not known yet. Records with no drops are never sent
-- to others (Catalog.Served), so the list costs no addon messages.
Catalog.LIST = {
    {
        3052,
        "The Barrow Deeps",
        { 3491, "Chillhowl", "18204 278555 278607 278611 278615 278616 278656 278657 278666 279493" },
        { 3483, "Well of Sorrow", "278661 278667 278927 278928 278929 278930 278931 278932 278933 279495" },
        { 3484, "Amethrax", "278614 278658 278662 278663 278914 278918 278919 278920 278921 279494" },
        { 3489, "Khalith the Dreadspinner", "278659 278660 278664 278934 278935 278936 278938 278939 278942 279496" },
        { 3486, "Elder Tangleclaw", "278668 278669 278947 278958 278959 278960 278961 278962 278963 279497" },
        {
            3485,
            "Torment of the Sayaad",
            "278556 278670 278916 278964 278965 278966 278967 278968 278969 279034 279035 279036 279498",
        },
        { 3487, "Del'lynar Songwood", "278665 278671 278937 278940 278941 278943 278945 278971 278975 279499" },
        {
            3490,
            "Sonya Darkhallow",
            "269027 276786 278944 278957 278976 278977 278978 278979 278980 278981 279037 279038 279039 279503",
        },
        {
            3488,
            "Umbrinoth",
            "278608 278613 278655 278678 278913 278917 278922 278923 278924 278925 278926 278946 278951 278956 278970 278973 278985 278986 278988 278990 280573",
        },
        { 0, "Trash", "278915 278972 278974 278991 278992 279511 279512" },
    },
    {
        2981,
        "Hyjal Summit",
        {
            3337,
            "Bandalar, Summit Guardian",
            "18202 278202 278203 278204 278205 278206 278207 278208 278209 278210 278211 278212 278213 278214 278215 278496 278509 278513 278519",
        },
        {
            3338,
            "Old Gloomlurker",
            "278226 278227 278413 278414 278416 278417 278418 278419 278420 278421 278422 278424 278425 278426 278503 278508 278510 278514",
        },
        {
            3339,
            "Time-Lost Battalion",
            "278218 278254 278255 278256 278257 278258 278259 278260 278263 278264 278266 278267 278268 278269 278498 278520 278526 278539 279489",
        },
        {
            3340,
            "Sylvestris and Stormwraith",
            "18203 278219 278220 278272 278273 278274 278275 278277 278278 278280 278294 278295 278296 278297 278298 278499 278537 278546 278547",
        },
        {
            3341,
            "Priestess of the Eclipse",
            "278221 278299 278300 278301 278302 278303 278304 278305 278306 278307 278308 278309 278310 278311 278500 278524 278538 278540 279487",
        },
        {
            3342,
            "The Restoration of Ala'ro",
            "278222 278223 278312 278313 278314 278315 278316 278317 278318 278319 278320 278321 278322 278323 278480 278501 278541 278542 278544",
        },
        { 3343, "Tracker Stillwind", "278224 278389 278390 278393 278410 278412 278451 278502 279040 279041 279042" },
        {
            3344,
            "Ancient of Decay",
            "272403 278216 278217 278236 278237 278238 278239 278240 278247 278248 278250 278251 278253 278270 278271 278497 278511 279484 279485 279486",
        },
        {
            3345,
            "Gharalis the Abyssal",
            "278228 278428 278430 278431 278432 278433 278434 278435 278436 278438 278439 278440 278442 278504 278545 279491 279492 280206",
        },
        { 3346, "Kathris the Haunted", "278229 278445 278449 278450 278453 278463 278474 278505 279028 279029 279030" },
        {
            3347,
            "Council of Thorns",
            "278392 278407 278409 278411 278443 278446 278447 278454 278455 278456 278457 278458 278459 278460 278481 278522 279488 279490 291869",
        },
        { 3348, "Nythus the Dreambound", "278394 278405 278429 278464 278473 278475" },
        {
            3349,
            "The Wild King",
            "278427 278477 278478 278486 278487 278495 279024 279025 279026 279482 280205 280207 280208 280209 280210 280211 280212 280213",
        },
        { 0, "Trash", "279513 279514 279515 279516 279517 279518 279519" },
    },
    {
        229,
        "Blackrock Spire",
        { 3062, "Pyroguard Emberseer", "12905 12926 12927 12929 16672" },
        {
            3063,
            "Warchief Rend Blackhand",
            "1728 12583 12587 12590 12935 12936 12939 12940 12952 12953 12960 16669 16733 18102 18103 18104 22225 22247",
        },
        { 3068, "The Beast", "12709 12963 12964 12965 12966 12967 12968 12969 16729 22311" },
        {
            3069,
            "General Drakkisath",
            "12592 12602 13098 13141 13142 16666 16674 16688 16690 16700 16706 16721 16726 16730 22253 22267 22268 22269 272017",
        },
        { 3070, "Lord Valthalak", "22302 22335 22336 22337 22339 22340 22342 22343" },
        { 3761, "Mor Grayhoof", "22306 22319 22322 22325 22398" },
        { 0, "Trash", "12589 12603 12604 12605 12606 12609 12930 13498 13502 16695 18047 18048" },
    },
}

-- File every item on Catalog.LIST that the catalogue lacks, with no drops.
-- Returns how many it added. Safe to run again: it adds only what is missing.
function Catalog.Seed(cat)
    local added = 0
    for _, inst in ipairs(Catalog.LIST) do
        for i = 3, #inst do
            local key, name, ids = inst[i][1], inst[i][2], inst[i][3]
            local boss = Catalog.Boss(cat, inst[1], inst[2], key, name, 0)
            if key ~= 0 then
                boss.o = i -- fight order (SortedBosses)
            end
            for id in ids:gmatch("%d+") do
                if not boss.i[tonumber(id)] then
                    newRecord(cat, boss, "item:" .. id)
                    added = added + 1
                end
            end
        end
    end
    return added
end

function Catalog.ForgetHeard(cat)
    local dropped = 0
    for instID, inst in pairs(cat) do
        for key, boss in pairs(inst.b) do
            boss.ok = ownKills(boss)
            boss.kills = boss.ok
            for id, rec in pairs(boss.i) do
                local heard = rec.n > ownN(rec)
                rec.on = ownN(rec)
                rec.n = rec.on
                rec.by = nil
                if rec.n == 0 then
                    boss.i[id] = nil
                    dropped = dropped + (heard and 1 or 0) -- the list's items come back below
                end
            end
            if boss.kills == 0 and next(boss.i) == nil then
                inst.b[key] = nil
            end
        end
        inst.hs = nil
        if next(inst.b) == nil then
            cat[instID] = nil
        end
    end
    Catalog.Forget(cat)
    Catalog.Seed(cat)
    return dropped
end

-- Drop instances with no bosses (left by older versions' bare CI ops).
function Catalog.Prune(cat)
    for instID, inst in pairs(cat) do
        if next(inst.b) == nil then
            cat[instID] = nil
        end
    end
    Catalog.Forget(cat)
end

-- One kill of a boss, counted once per kill id.
function Catalog.CountKill(cat, instID, instName, bossKey, bossName, killId, t)
    local boss = Catalog.Boss(cat, instID, instName, bossKey, bossName, t)
    if boss and remember(boss, "lk", killId) then
        boss.ok = math.min(Catalog.MAX_COUNT, ownKills(boss) + 1)
        boss.kills = math.min(Catalog.MAX_COUNT, boss.kills + 1)
        return true
    end
    return false
end

-- One drop, counted once per kill id. Returns true when it was new.
-- `wire`: heard from a raider (CD), so capped and not counted as ours.
function Catalog.Record(cat, instID, instName, bossKey, bossName, itemString, killId, t, wire)
    if not validItem(itemString) then
        return false
    end
    local boss = Catalog.Boss(cat, instID, instName, bossKey, bossName, t, wire)
    if not boss then
        return false
    end
    local rec = boss.i[Rules.ItemIDOf(itemString)] or newRecord(cat, boss, itemString, wire)
    if not rec or not remember(rec, "k", killId) then
        return false
    end
    local bo, ro = ownKills(boss), ownN(rec)
    rec.on = wire and ro or math.min(Catalog.MAX_COUNT, ro + 1)
    rec.n = math.min(Catalog.MAX_COUNT, rec.n + 1)
    rec.t = math.max(rec.t, t or 0)
    -- A drop is proof of at least that many kills.
    boss.ok = math.max(bo, rec.on)
    boss.kills = math.max(boss.kills, rec.n)
    return true
end

-- Kill ids only stop one kill counting twice, which matters for minutes.
-- Drop them from items last seen before `cutoff`: trash ids are corpse
-- GUIDs, and 20000 records of them would bloat saved data.
function Catalog.TrimKills(cat, cutoff)
    for _, inst in pairs(cat) do
        for _, boss in pairs(inst.b) do
            for _, rec in pairs(boss.i) do
                if rec.t < cutoff then
                    rec.k = nil
                end
            end
        end
    end
end

-- What we serve of an instance: our own counts only, cut to the caps a
-- receiver applies (most-seen items, lowest boss keys first).
-- { { key, boss, kills, recs }, ... }
function Catalog.Served(inst)
    local out = {}
    for key, boss in pairs(inst.b) do
        local recs = {}
        for _, rec in pairs(boss.i) do
            if ownN(rec) > 0 then
                recs[#recs + 1] = rec
            end
        end
        table.sort(recs, function(a, b)
            return ownN(a) > ownN(b) or ownN(a) == ownN(b) and a.s < b.s
        end)
        for i = #recs, Catalog.MAX_ITEMS + 1, -1 do
            recs[i] = nil
        end
        -- The kills sent must cover each count sent, or the receiver refuses it.
        local kills = math.max(ownKills(boss), recs[1] and ownN(recs[1]) or 0)
        if kills > 0 then
            out[#out + 1] = { key = key, boss = boss, kills = kills, recs = recs }
        end
    end
    table.sort(out, function(a, b)
        return a.key < b.key
    end)
    for i = #out, Catalog.MAX_BOSSES + 1, -1 do
        out[i] = nil
    end
    return out
end

-- Per instance: entries, sum of drop counts, sum of kills. `own`: only what
-- we would serve (Served), for at most MAX_INSTANCES instances.
function Catalog.Digest(cat, own)
    local out, ids = {}, {}
    for instID in pairs(cat) do
        ids[#ids + 1] = instID
    end
    table.sort(ids)
    local kept = 0
    for _, instID in ipairs(ids) do
        local e, n, k = 0, 0, 0
        if own then
            for _, b in ipairs(Catalog.Served(cat[instID])) do
                k = k + b.kills
                for _, rec in ipairs(b.recs) do
                    e, n = e + 1, n + ownN(rec)
                end
            end
        else
            for _, boss in pairs(cat[instID].b) do
                k = k + boss.kills
                for _, rec in pairs(boss.i) do
                    if rec.n > 0 then -- a list item nobody saw drop (Seed) is no news
                        e, n = e + 1, n + rec.n
                    end
                end
            end
        end
        if not own or (k > 0 and kept < Catalog.MAX_INSTANCES) then
            kept = kept + 1
            out[instID] = { e = e, n = n, k = k }
        end
    end
    return out
end

-- Whether `mine` knows something `theirs` (nil = they have nothing) does not.
function Catalog.Covers(mine, theirs)
    if not mine then
        return false
    end
    if not theirs then
        return mine.e > 0 or mine.k > 0
    end
    return mine.e > theirs.e or mine.n > theirs.n or mine.k > theirs.k
end

-- Ops that carry one instance's data.
-- New entries (instances, bosses, items) one sender may add per session.
-- A full honest answer fits; a guildmate sending junk fills only this much,
-- not the whole catalogue, so real drops still find room.
Catalog.SENDER_NEW = 5000

-- Whether merging op would add an entry the catalogue does not have yet.
function Catalog.IsNew(cat, op)
    if op[1] == "CI" then
        return false -- a bare CI adds nothing
    end
    local inst = cat[tonumber(op[2])]
    if not inst then
        return true
    end
    local boss = inst.b[tonumber(op[op[1] == "CD" and 4 or 3])]
    if not boss then
        return true
    end
    local s = op[1] == "CD" and op[6] or op[4]
    return op[1] ~= "CB" and boss.i[Rules.ItemIDOf(type(s) == "string" and s or "") or 0] == nil
end

-- Only our own observations (Served): never re-serve what we only heard.
function Catalog.InstanceOps(cat, instID)
    local inst = cat[instID]
    local ops = { { "CI", instID, inst.name, inst.size or 0 } } -- only a size we saw ourselves
    for _, b in ipairs(Catalog.Served(inst)) do
        ops[#ops + 1] = { "CB", instID, b.key, b.boss.name, b.kills, b.boss.f }
        for _, rec in ipairs(b.recs) do
            ops[#ops + 1] = { "CE", instID, b.key, rec.s, ownN(rec), rec.t }
        end
    end
    return ops
end

-- Note one heard answer op against our own instance: heard[boss or rec] =
-- the highest kills or count anyone sent for it, up to our own. A claim
-- above our own count is one we cannot check, so it never silences us:
-- a guildmate sending 9999 would otherwise stop every honest answer.
-- An honest peer who knows more costs one extra answer, nothing else.
-- Only a sender's first claim per entry counts: sweeping 1, 2, 3... to hit
-- our count would otherwise keep us quiet.
function Catalog.NoteHeard(inst, heard, op, sender)
    local key = inst and inst.b[int(op[3], 0, 1e9) or false]
    local own = key and ownKills(key)
    if key and op[1] == "CE" then
        key = validItem(op[4]) and key.i[Rules.ItemIDOf(op[4])]
        own = key and ownN(key)
    elseif op[1] ~= "CB" then
        key = nil
    end
    local v = int(op[5], 0, Catalog.MAX_COUNT)
    if key and sender then
        heard.by = heard.by or {}
        local claimed = heard.by[sender] or {}
        heard.by[sender] = claimed
        if claimed[key] then
            return
        end
        claimed[key] = true
    end
    if key and v and v <= own then
        heard[key] = math.max(heard[key] or 0, v)
    end
end

-- Whether the heard answers carry everything we would send for inst.
function Catalog.Covered(inst, heard)
    for _, b in ipairs(Catalog.Served(inst)) do
        if (heard[b.boss] or 0) < b.kills then
            return false
        end
        for _, rec in ipairs(b.recs) do
            if (heard[rec] or 0) < ownN(rec) then
                return false
            end
        end
    end
    return true
end

-- A raider may send one new boss kill id per boss per KILL_GAP seconds,
-- and TRASH_IDS new trash kill ids (corpse GUIDs) per TRASH_GAP, so fresh
-- ids cannot pump our counts. seen: sender -> bossKey -> { at, ids, n },
-- at most KILL_KEYS boss keys per raider, so junk keys cannot grow it.
Catalog.KILL_GAP = 600
Catalog.TRASH_IDS, Catalog.TRASH_GAP = 10, 60
Catalog.KILL_KEYS = 20
Catalog.KILL_ITEMS = 12 -- different items one kill id may report
function Catalog.KillAllowed(seen, sender, op, now)
    local bossKey = int(op[4], 0, 1e9)
    if not bossKey then
        return false
    end
    local mine, killId = seen[sender] or {}, tostring(op[7])
    seen[sender] = mine
    local max, gap = 1, Catalog.KILL_GAP
    if bossKey == 0 then
        max, gap = Catalog.TRASH_IDS, Catalog.TRASH_GAP
    end
    local s = mine[bossKey]
    if not s and count(mine) >= Catalog.KILL_KEYS then
        for k, old in pairs(mine) do
            if now - old.at >= Catalog.KILL_GAP then
                mine[k] = nil
            end
        end
        if count(mine) >= Catalog.KILL_KEYS then
            return false
        end
    end
    if not s or now - s.at >= gap then
        s = { at = now, ids = {}, n = 0 }
        mine[bossKey] = s
    end
    local items = s.ids[killId]
    if not items then
        if s.n >= max then
            return false
        end
        items, s.n = { n = 0 }, s.n + 1
        s.ids[killId] = items
    end
    -- A kill drops a handful of items: one kill id cannot carry hundreds.
    local item = tostring(op[6])
    if not items[item] then
        if items.n >= Catalog.KILL_ITEMS then
            return false
        end
        items[item], items.n = true, items.n + 1
    end
    return true
end

-- Whether a CD's drop is in the catalogue under its kill id (it was valid
-- and is recorded), so our own broadcast of it can stay quiet.
function Catalog.HasDrop(cat, op)
    local inst = cat[int(op[2], 1, 1e9) or false]
    local boss = inst and inst.b[int(op[4], 0, 1e9) or false]
    local rec = boss and validItem(op[6]) and boss.i[Rules.ItemIDOf(op[6])]
    if rec and rec.k == op[7] then
        return true -- the old one-id form
    end
    for _, id in ipairs(rec and type(rec.k) == "table" and rec.k or {}) do
        if id == op[7] then
            return true
        end
    end
    return false
end

-- Merge one received data op. Untrusted: every field is checked, counts are
-- capped, times end at now + 1 hour, and a merge only ever raises the shown
-- counts, never our own (ok, on). `by`: the sender, noted on the item as
-- having seen it drop. Returns true if anything changed.
function Catalog.ApplyOp(cat, op, now, by)
    local kind = op[1]
    local instID = int(op[2], 1, 1e9)
    if not instID then
        return false
    end
    local function time(v)
        v = int(v, 0, 4e9)
        return v and math.min(v, now + 3600)
    end
    if kind == "CI" then
        local name = cleanName(op[3])
        if not name then
            return false
        end
        -- CI instID name [size]: the group size the sender saw inside (0 or
        -- missing from an older version: not known).
        local size = int(op[4], 1, 40)
        local inst = cat[instID]
        if not inst then
            -- Only remembered: the instance is made by a CB or CE for it.
            if heardNameCount >= Catalog.MAX_INSTANCES then
                heardNames, heardSizes, heardNameCount = {}, {}, 0
            end
            heardNameCount = heardNameCount + (heardNames[instID] and 0 or 1)
            heardNames[instID], heardSizes[instID] = name, size
            return false
        end
        local changed = false
        -- A placeholder name (made by a CB/CE that arrived first) gives way.
        if inst.name ~= name and inst.name:find("^Instance %d") then
            inst.name, changed = name, true
        end
        if size and inst.hs ~= size then
            inst.hs, changed = size, true
        end
        return changed
    elseif kind == "CD" then
        -- A live drop broadcast by a raider who opened the corpse:
        -- CD instID instName bossKey bossName itemString killId time
        local bossKey, t = int(op[4], 0, 1e9), time(op[8])
        local killId = type(op[7]) == "string" and #op[7] <= 80 and op[7] or nil
        if not bossKey or not killId or not t then
            return false
        end
        local changed = Catalog.Record(cat, instID, cleanName(op[3]), bossKey, cleanName(op[5]), op[6], killId, t, true)
        -- Also when the kill was already counted: the sender still saw it.
        local boss = cat[instID] and cat[instID].b[bossKey]
        local rec = boss and validItem(op[6]) and boss.i[Rules.ItemIDOf(op[6])]
        return rec and sawIt(rec, by) or changed
    end
    local bossKey = int(op[3], 0, 1e9)
    if not bossKey then
        return false
    end
    if kind == "CB" then
        local kills = int(op[5], 0, Catalog.MAX_COUNT)
        if not kills then
            return false
        end
        local boss = Catalog.Boss(cat, instID, nil, bossKey, cleanName(op[4]), time(op[6]), true)
        if boss and kills > boss.kills then
            boss.ok, boss.kills = ownKills(boss), kills
            return true
        end
        return false
    elseif kind == "CE" then
        local s, n, t = op[4], int(op[5], 1, Catalog.MAX_COUNT), time(op[6])
        if not validItem(s) or not n or not t then
            return false
        end
        -- An item cannot drop in more kills than its boss has (CB comes first).
        local boss = cat[instID] and cat[instID].b[bossKey]
        if not boss or n > boss.kills then
            return false
        end
        local rec = boss.i[Rules.ItemIDOf(s)] or newRecord(cat, boss, s, true)
        if not rec then
            return false
        end
        local changed = n > rec.n or t > rec.t
        rec.on, rec.n, rec.t = ownN(rec), math.max(rec.n, n), math.max(rec.t, t)
        return sawIt(rec, by) or changed
    end
    return false
end

-- ---- glue ------------------------------------------------------------------

if not NS.On then
    return -- loaded by the test suite without the client
end

local BOSS_WINDOW = 300 -- seconds after a kill that a loot window counts for the boss
local ASK_EVERY = 600 -- seconds between catalogue requests per destination

local function cat()
    return NS.DB.catalog
end

-- The instance we are in: its ID, name and group size.
local function where()
    local name, instanceType, _, _, maxPlayers, _, _, instID = GetInstanceInfo()
    if (instanceType == "raid" or instanceType == "party") and instID then
        return instID, name, maxPlayers
    end
end

-- Keep the group size the game gave for the instance we recorded in.
local function sized(instID, size)
    local inst = cat()[instID]
    if inst and type(size) == "number" and size > 0 then
        inst.size = size
    end
end

local lastKill -- { instID, encID, name, key, at }
-- Each boss's latest kill this session, encID -> { name, key }: loot handed
-- out after the next boss died still belongs to its own kill.
local kills = {}

-- Drops heard from other raiders, "instID bossKey itemString killId" ->
-- true, so only one looter broadcasts each drop. Wiped at each kill. The
-- instance and boss are in the key: a CD filed under another boss must not
-- silence the real looter's broadcast.
local heardDrop = {}
local function dropKey(op)
    return (int(op[2], 1, 1e9) or "?") .. " " .. (int(op[4], 0, 1e9) or "?") .. " " .. op[6] .. " " .. op[7]
end
-- Boss kill ids heard per raider and boss, for Catalog.KillAllowed.
local killSeen = {}

local function killKey(encID)
    return "E" .. encID .. ":" .. math.floor(GetServerTime() / 600)
end

-- A boss kill. ENCOUNTER_END and BOSS_KILL can both report one kill:
-- the second within KILL_ECHO seconds is the same kill.
local KILL_ECHO = 60
-- How long after a drop was recorded a loot event for it is the same drop.
local LATE_LOOT = 4 * 3600
local function onKill(encID, encName)
    if NS.Demo and NS.Demo.active then
        return -- NS.DB is the fake raid's: a real kill would be lost with it
    end
    local instID, instName, size = where()
    if not instID then
        return
    elseif lastKill and lastKill.encID == encID and GetTime() - lastKill.at < KILL_ECHO then
        return
    end
    lastKill = { instID = instID, encID = encID, name = encName, key = killKey(encID), at = GetTime() }
    kills[encID] = lastKill
    wipe(heardDrop)
    for sender, mine in pairs(killSeen) do
        for key, seen in pairs(mine) do
            if GetTime() - seen.at >= Catalog.KILL_GAP then
                mine[key] = nil
            end
        end
        if next(mine) == nil then
            killSeen[sender] = nil
        end
    end
    Catalog.CountKill(cat(), instID, instName, encID, encName, lastKill.key, GetServerTime())
    sized(instID, size)
    NS.Refresh()
end

NS.On("ENCOUNTER_END", function(encID, encName, _, _, success)
    -- Checked before any comparison: comparing a secret value throws.
    if NS.CanRead(encID, encName, success) and success == 1 then
        onKill(encID, encName)
    end
end)
-- A second report of the kill, in case ENCOUNTER_END is missing or unreadable.
NS.On("BOSS_KILL", function(encID, encName)
    if NS.CanRead(encID, encName) and type(encID) == "number" then
        onKill(encID, encName)
    end
end)

-- Boss key, boss name and kill id that loot opened now belongs to.
local function attribution(instID, sourceGUID)
    if lastKill and lastKill.instID == instID and GetTime() - lastKill.at < BOSS_WINDOW then
        return lastKill.encID, lastKill.name, lastKill.key
    end
    return 0, "Trash", sourceGUID or ("T" .. GetServerTime())
end

-- Read on LOOT_READY too: fast-loot addons empty slots before LOOT_OPENED.
-- Each loot-window entry is recorded once (e.cat), whichever event saw it.
local function fromLootWindow()
    if NS.Demo and NS.Demo.active then
        return
    end
    local instID, instName, size = where()
    if not instID then
        return
    end
    local now = GetServerTime()
    local news = {}
    for _, e in ipairs(NS.Loot.LootSlots()) do
        if not e.cat then
            e.cat = true
            local bossKey, bossName, killId = attribution(instID, e.source)
            if Catalog.Record(cat(), instID, instName, bossKey, bossName, e.itemString, killId, now) then
                news[#news + 1] = { "CD", instID, instName, bossKey, bossName, e.itemString, killId, now }
            end
        end
    end
    -- Under group loot the whole raid opens the corpse. Each waits a random
    -- moment and stays quiet if someone else already sent the drop.
    if #news > 0 then
        C_Timer.After(math.random() * 3, function()
            for _, op in ipairs(news) do
                if not heardDrop[dropKey(op)] then
                    NS.Net.QueueCatalog(op, "GROUP")
                end
            end
        end)
    end
    sized(instID, size)
    NS.Refresh()
end
NS.On("LOOT_READY", fromLootWindow)
NS.On("LOOT_OPENED", fromLootWindow)

NS.On("ENCOUNTER_LOOT_RECEIVED", function(encID, _, itemLink)
    if not NS.CanRead(encID, itemLink) then
        return
    end
    local instID, instName = where()
    local s = NS.ItemStringOf(itemLink)
    if not instID or not s then
        return
    end
    local quality = C_Item.GetItemQualityByID(s)
    if quality and quality < NS.DB.minQuality then
        return
    end
    -- Same kill id as the loot window path, so one kill never counts twice.
    local kill = kills[encID]
    if not kill then
        -- No kill of that boss seen since login (a /reload after it): a
        -- drop recorded under a kill of it in the last hours is this one,
        -- and a new kill id would count it twice. By the kill ids, not
        -- rec.t: a guildmate's catalogue raises that too.
        local inst = cat()[instID]
        local boss = inst and inst.b[encID]
        local rec = boss and boss.i[Rules.ItemIDOf(s)]
        local ids = rec and rec.k
        for _, id in ipairs(type(ids) == "table" and ids or { ids }) do
            local bucket = tonumber(tostring(id):match("^E" .. encID .. ":(%d+)$"))
            if bucket and GetServerTime() - bucket * 600 < LATE_LOOT then
                return
            end
        end
    end
    Catalog.Record(
        cat(),
        instID,
        instName,
        encID,
        kill and kill.name,
        s,
        kill and kill.key or killKey(encID),
        GetServerTime()
    )
    NS.Refresh()
end)

-- A wished item dropped (the Catalogue wishlist): one chat line and a
-- sound. Record is true once per kill and item, whether we opened the
-- corpse or a raider's CD told us, so this never repeats.
local record = Catalog.Record
function Catalog.Record(c, instID, instName, bossKey, bossName, itemString, ...)
    local new = record(c, instID, instName, bossKey, bossName, itemString, ...)
    if new and c == NS.DB.catalog and NS.Wish()[Rules.ItemIDOf(itemString)] then
        local S = NS.S()
        NS.Print(
            "On your wishlist: %s dropped from %s.%s",
            NS.LinkOf(itemString),
            bossName or "this boss",
            S
                    and S.phase == "live"
                    and (Rules.Wished(S, NS.Me(), Rules.ItemIDOf(itemString)) and " It is on your raid wishlist: you are in for it." or " Click I want this when it comes up.")
                or ""
        )
        if NS.DB.wishSound ~= false then -- /rlc wishsound
            PlaySound(SOUNDKIT.RAID_WARNING)
        end
    end
    return new
end

-- ---- sharing ---------------------------------------------------------------

local lastAsk = {}

-- Send our digest to "GUILD" or "GROUP"; peers who know more answer.
function Catalog.Ask(dest, force)
    local now = GetTime()
    if not force and lastAsk[dest] and now - lastAsk[dest] < ASK_EVERY then
        return
    end
    lastAsk[dest] = now
    -- Everything we hold, heard or seen, so nobody re-sends it.
    for instID, d in pairs(Catalog.Digest(cat())) do
        NS.Net.QueueCatalog({ "CQ", instID, d.e, d.n, d.k }, dest)
    end
    -- Our version and class ride along (older clients ignore them).
    NS.Net.QueueCatalog({ "CQE", NS.VERSION, NS.MyClass() }, dest)
end

local asking = {} -- dest .. sender -> { dest, digest, n } while their request arrives
local pending = {} -- dest .. instID -> heard answers (Catalog.NoteHeard) while we wait
local servedSender = {} -- dest .. sender -> GetTime() we last answered them
local servedDest = {} -- dest -> GetTime() we last answered anyone there
local SENDER_COOLDOWN = 600 -- one answer per asker per 10 minutes
local DEST_COOLDOWN = 60 -- and one per channel per minute: our answer reaches everyone there
local ANSWER_OPS = 300 -- ops in one answer; whole instances only

local addedBy = {} -- sender -> new entries they added this session

local function answer(who, req)
    local now = GetTime()
    if
        (servedSender[who] and now - servedSender[who] < SENDER_COOLDOWN)
        or (servedDest[req.dest] and now - servedDest[req.dest] < DEST_COOLDOWN)
    then
        return
    end
    -- Before the plan: an empty plan still costs a Digest, so it is rate-limited too.
    servedSender[who] = now
    -- Instances the asker listed first; the rest only fill what the cap leaves.
    local plan = {}
    for instID, d in pairs(Catalog.Digest(cat(), true)) do
        if Catalog.Covers(d, req.digest[instID]) then
            table.insert(plan, req.digest[instID] and 1 or #plan + 1, instID)
            pending[req.dest .. instID] = {}
        end
    end
    if #plan == 0 then
        return
    end
    servedDest[req.dest] = now
    C_Timer.After(2 + math.random() * 6, function()
        local busy = NS.Net.CatalogBacklog and NS.Net.CatalogBacklog(req.dest) > 0
        local sent = 0
        for _, instID in ipairs(plan) do
            local heard, inst = pending[req.dest .. instID], cat()[instID]
            pending[req.dest .. instID] = nil
            -- Quiet if our queue is still busy or someone already sent all we know.
            if not busy and inst and not Catalog.Covered(inst, heard or {}) then
                local ops = Catalog.InstanceOps(cat(), instID)
                if sent == 0 or sent + #ops <= ANSWER_OPS then
                    sent = sent + #ops
                    for _, op in ipairs(ops) do
                        NS.Net.QueueCatalog(op, req.dest)
                    end
                end
            end
        end
    end)
end

function Catalog.OnMessage(ops, dest, sender)
    if not NS.DB then
        return
    end
    local changed = false
    for _, op in ipairs(ops) do
        local kind = op[1]
        if kind == "CQ" then
            local instID = int(op[2], 1, 1e9)
            local e, n, k = int(op[3], 0, 1e7), int(op[4], 0, 1e9), int(op[5], 0, 1e9)
            local req = asking[dest .. sender] or { dest = dest, digest = {}, n = 0 }
            asking[dest .. sender] = req
            if instID and e and n and k and req.n < Catalog.MAX_INSTANCES and not req.digest[instID] then
                req.digest[instID] = { e = e, n = n, k = k }
                req.n = req.n + 1
            end
        elseif kind == "CQE" then
            NS.NoteVersion(sender, op[2])
            NS.NoteClass(sender, op[3])
            answer(dest .. sender, asking[dest .. sender] or { dest = dest, digest = {} })
            asking[dest .. sender] = nil
        elseif kind == "CV" then
            NS.OnVersion(sender, op, dest) -- who has the addon: RLC_Core.lua
        else
            local instID = int(op[2], 1, 1e9)
            if instID and pending[dest .. instID] then
                Catalog.NoteHeard(cat()[instID], pending[dest .. instID], op, sender)
            end
            if kind == "CD" then
                -- A live drop only counts from someone in our group: from
                -- the guild channel it would be a kill nobody here saw. And
                -- only for the instance we are in: we were at that kill.
                if
                    dest ~= "GROUP"
                    or not NS.roster[sender]
                    or instID ~= where()
                    or not Catalog.KillAllowed(killSeen, sender, op, GetTime())
                then
                    op = nil
                end
            end
            local s = op and (op[1] == "CD" and op[6] or op[4])
            if op and op[1] ~= "CI" and op[1] ~= "CB" and not C_Item.GetItemInfoInstant(tostring(s)) then
                op = nil -- an item id the game does not know is junk
            end
            if op and Catalog.IsNew(cat(), op) then
                if (addedBy[sender] or 0) >= Catalog.SENDER_NEW then
                    op = nil
                else
                    addedBy[sender] = (addedBy[sender] or 0) + 1
                end
            end
            changed = op ~= nil and Catalog.ApplyOp(cat(), op, GetServerTime(), sender) or changed
            -- Only a valid, recorded drop silences our own broadcast of it.
            if op and kind == "CD" and Catalog.HasDrop(cat(), op) then
                heardDrop[dropKey(op)] = true
            end
        end
    end
    if changed then
        NS.Refresh()
    end
end

NS.On("PLAYER_ENTERING_WORLD", function(isInitialLogin, isReload)
    if isInitialLogin or isReload then
        if NS.DB then
            Catalog.Prune(cat())
            Catalog.Seed(cat())
        end
        -- Once the game has settled: the guild's catalogue and versions
        -- (each copy answers a version ask at most once a minute), and the
        -- group's.
        C_Timer.After(30, function()
            Catalog.Ask("GUILD")
            if IsInGroup() then
                Catalog.Ask("GROUP")
            end
            NS.AskVersions(true)
        end)
    end
end)

local wasGrouped = false
NS.On("GROUP_ROSTER_UPDATE", function()
    local grouped = IsInGroup()
    if grouped and not wasGrouped then
        C_Timer.After(10, function()
            Catalog.Ask("GROUP")
            NS.AskVersions()
        end)
    end
    wasGrouped = grouped
end)
