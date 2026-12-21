-- RLC_Specs.lua
-- Which class specs an item suits, and which spec the player is.
--
-- Suitability is three plain rules per spec, not stat weights. Weights
-- score hunters and rogues almost the same on agility leather, so they
-- cannot stop a hunter rolling on a rogue item; armor type can.
--   1. Armor: the spec only takes the heaviest armor its class wears
--      (mail for hunters and shamans, plate for warriors and paladins, from
--      level 40 items; the next lighter type below that). Cloaks, rings,
--      necks, trinkets and off-hands have no armor rule. Shields and relics
--      go only to the classes and specs that use them.
--   2. Weapons: the spec must use that weapon type.
--   3. Stats: if the item has any of the stats that tell specs apart
--      (strength, agility, intellect, spirit, attack power, ranged or feral
--      attack power, spell damage, healing, defense), the spec must want at
--      least one of them, and one of the item's stats from each stat group
--      it carries. An item with none of those (stamina only, say) passes.
-- The item's own "Classes:" line, if any, limits it further. Officers see
-- the result as the item's spec list and can change it.
--
-- The player's spec comes from their talents: the tab with the most points.
-- They can pick it by hand instead (Feral cat or bear look the same in
-- talents). The host locks it once the raid starts.
--
-- The data and SuitedSpecs at the top are pure Lua (tests/test_specs.lua);
-- talent detection and the item reader are the client glue at the bottom.
local _, NS = ...
local Rules = NS.Rules

local Specs = {}
NS.Specs = Specs
-- A secret tooltip line reads as none (string methods on a secret throw).
-- The test suite loads this file without the kit.
local canRead = NS.Kit and NS.Kit.CanRead or function()
    return true
end

-- Item weapon subclasses (Enum.ItemWeaponSubclass).
local AXE1, AXE2, BOW, GUN, MACE1, MACE2, POLE, SWORD1, SWORD2 = 0, 1, 2, 3, 4, 5, 6, 7, 8
local STAFF, FIST, DAGGER, THROWN, XBOW, WAND = 10, 13, 15, 16, 18, 19

local function set(...)
    local t = {}
    for i = 1, select("#", ...) do
        t[select(i, ...)] = true
    end
    return t
end

local RANGED = { BOW, GUN, XBOW, THROWN }
local function with(list, ...)
    local t = set(...)
    for _, v in ipairs(list) do
        t[v] = true
    end
    return t
end

-- Armor subclass each class prefers: { from level 40 items, below that }.
-- 1 cloth, 2 leather, 3 mail, 4 plate.
local ARMOR = {
    WARRIOR = { 4, 3 },
    PALADIN = { 4, 3 },
    HUNTER = { 3, 2 },
    SHAMAN = { 3, 2 },
    ROGUE = { 2, 2 },
    DRUID = { 2, 2 },
    PRIEST = { 1, 1 },
    MAGE = { 1, 1 },
    WARLOCK = { 1, 1 },
}

-- Relic subclasses (librams, idols, totems; 11 is the generic relic).
local RELIC = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" }

local MELEE = set("STR", "AGI", "AP")
local CASTER = set("INT", "SP")
local HEALER = set("INT", "SPI", "HEAL")
local HUNTER_STATS = set("AGI", "AP", "RAP", "INT")
local HUNTER_WEAPONS = with(RANGED, AXE1, AXE2, SWORD1, SWORD2, POLE, STAFF) -- never daggers or fist weapons
local ROGUE_WEAPONS = with(RANGED, DAGGER, SWORD1, MACE1, FIST)
local CLOTH_WEAPONS = set(SWORD1, STAFF, DAGGER, WAND)
local PRIEST_WEAPONS = set(MACE1, STAFF, DAGGER, WAND)

-- Talent tabs in the order the game shows them; `tree` is the tab index.
Specs.LIST = {
    { key = "WARRIOR.ARMS", name = "Arms", tree = 1, wants = MELEE, weapons = with(RANGED, AXE2, MACE2, SWORD2, POLE) },
    {
        key = "WARRIOR.FURY",
        name = "Fury",
        tree = 2,
        wants = MELEE,
        weapons = with(RANGED, AXE1, MACE1, SWORD1, FIST, AXE2, MACE2, SWORD2, POLE),
    },
    {
        key = "WARRIOR.PROT",
        name = "Protection",
        tree = 3,
        wants = set("DEF", "STR", "AGI"),
        weapons = with(RANGED, AXE1, MACE1, SWORD1, FIST),
        shield = true,
    },
    { key = "PALADIN.HOLY", name = "Holy", tree = 1, wants = HEALER, weapons = set(MACE1, SWORD1), shield = true },
    {
        key = "PALADIN.PROT",
        name = "Protection",
        tree = 2,
        wants = set("DEF", "STR"),
        weapons = set(AXE1, MACE1, SWORD1),
        shield = true,
    },
    { key = "PALADIN.RET", name = "Retribution", tree = 3, wants = MELEE, weapons = set(AXE2, MACE2, SWORD2, POLE) },
    { key = "HUNTER.BM", name = "Beast Mastery", tree = 1, wants = HUNTER_STATS, weapons = HUNTER_WEAPONS },
    { key = "HUNTER.MM", name = "Marksmanship", tree = 2, wants = HUNTER_STATS, weapons = HUNTER_WEAPONS },
    { key = "HUNTER.SV", name = "Survival", tree = 3, wants = HUNTER_STATS, weapons = HUNTER_WEAPONS },
    { key = "ROGUE.ASSA", name = "Assassination", tree = 1, wants = MELEE, weapons = ROGUE_WEAPONS },
    { key = "ROGUE.COMBAT", name = "Combat", tree = 2, wants = MELEE, weapons = ROGUE_WEAPONS },
    { key = "ROGUE.SUB", name = "Subtlety", tree = 3, wants = MELEE, weapons = ROGUE_WEAPONS },
    { key = "PRIEST.DISC", name = "Discipline", tree = 1, wants = HEALER, weapons = PRIEST_WEAPONS },
    { key = "PRIEST.HOLY", name = "Holy", tree = 2, wants = HEALER, weapons = PRIEST_WEAPONS },
    { key = "PRIEST.SHADOW", name = "Shadow", tree = 3, wants = set("INT", "SPI", "SP"), weapons = PRIEST_WEAPONS },
    {
        key = "SHAMAN.ELE",
        name = "Elemental",
        tree = 1,
        wants = CASTER,
        weapons = set(MACE1, AXE1, STAFF, DAGGER),
        shield = true,
    },
    {
        key = "SHAMAN.ENH",
        name = "Enhancement",
        tree = 2,
        wants = MELEE,
        weapons = set(AXE1, AXE2, MACE1, MACE2, FIST),
    },
    {
        key = "SHAMAN.RESTO",
        name = "Restoration",
        tree = 3,
        wants = HEALER,
        weapons = set(MACE1, AXE1, STAFF, DAGGER),
        shield = true,
    },
    { key = "MAGE.ARCANE", name = "Arcane", tree = 1, wants = CASTER, weapons = CLOTH_WEAPONS },
    { key = "MAGE.FIRE", name = "Fire", tree = 2, wants = CASTER, weapons = CLOTH_WEAPONS },
    { key = "MAGE.FROST", name = "Frost", tree = 3, wants = CASTER, weapons = CLOTH_WEAPONS },
    { key = "WARLOCK.AFFLI", name = "Affliction", tree = 1, wants = CASTER, weapons = CLOTH_WEAPONS },
    { key = "WARLOCK.DEMO", name = "Demonology", tree = 2, wants = CASTER, weapons = CLOTH_WEAPONS },
    { key = "WARLOCK.DESTRO", name = "Destruction", tree = 3, wants = CASTER, weapons = CLOTH_WEAPONS },
    -- The Feral tab is both cat and bear; detection picks cat (listed
    -- first), and a bear switches by hand.
    {
        key = "DRUID.BALANCE",
        name = "Balance",
        tree = 1,
        wants = set("INT", "SPI", "SP"),
        weapons = set(MACE1, STAFF, DAGGER),
    },
    -- Cat takes attack power, bear takes defense; both take agility,
    -- strength and feral attack power.
    {
        key = "DRUID.CAT",
        name = "Feral (cat)",
        tree = 2,
        wants = set("STR", "AGI", "AP", "FAP"),
        weapons = set(MACE2, STAFF),
    },
    {
        key = "DRUID.BEAR",
        name = "Feral (bear)",
        tree = 2,
        wants = set("DEF", "AGI", "STR", "FAP"),
        weapons = set(MACE2, STAFF),
    },
    { key = "DRUID.RESTO", name = "Restoration", tree = 3, wants = HEALER, weapons = set(MACE1, STAFF, DAGGER) },
}

Specs.BY_KEY = {}
for _, spec in ipairs(Specs.LIST) do
    spec.class = spec.key:match("^(%u+)%.")
    Specs.BY_KEY[spec.key] = spec
    local all = NS.Rules.CLASS_SPECS
    all[spec.class] = all[spec.class] or {}
    table.insert(all[spec.class], spec.key)
end

-- Stat kinds that tell specs apart. Stamina and the like don't. RAP is
-- ranged attack power (hunters), FAP feral attack power (cat and bear).
Specs.TELLING = set("STR", "AGI", "INT", "SPI", "AP", "RAP", "FAP", "SP", "HEAL", "DEF")

-- Stat groups that mark what an item is for. Intellect and spirit are in
-- none: hunters use intellect, so it decides nothing on its own. Casters
-- want SP and healers HEAL, so "damage and healing" (both) suits both, and
-- healing alone or spell damage alone only one side.
local GROUPS = { set("STR", "AGI", "AP"), set("SP", "HEAL"), set("DEF"), set("RAP"), set("FAP") }

local CLASS_ID = Rules.CLASS_ID

local NONE = {}

-- Whether `spec` takes `item` (SuitedSpecs' input) and, when not, the rule
-- that said no: "class", "armor", "shield", "relic", "weapon", "stats" or
-- "group" (third return: that stat group). telling: the item's telling
-- stats. One check for SuitedSpecs and Explain, so the two never disagree.
local function judge(spec, item, telling, loose)
    if not Rules.HasClass(item.classMask or 0, CLASS_ID[spec.class]) then
        return false, "class"
    end
    if item.classID == 4 then -- armor
        local sub = item.subclassID
        if sub >= 1 and sub <= 4 and item.equipLoc ~= "INVTYPE_CLOAK" then
            local pref = ARMOR[spec.class]
            if sub ~= ((item.reqLevel or 60) >= 40 and pref[1] or pref[2]) then
                return false, "armor"
            end
        elseif sub == 6 and not spec.shield then
            return false, "shield"
        elseif RELIC[sub] and RELIC[sub] ~= spec.class then
            return false, "relic"
        elseif sub == 11 and spec.class ~= "PALADIN" and spec.class ~= "DRUID" and spec.class ~= "SHAMAN" then
            return false, "relic"
        end
    elseif item.classID == 2 and spec.weapons[item.subclassID] ~= true then -- weapon
        return false, "weapon"
    end
    if next(telling) then
        -- Wants at least one of the item's telling stats...
        local any = false
        for kind in pairs(telling) do
            if spec.wants[kind] then
                any = true
                break
            end
        end
        if not any then
            return false, "stats"
        end
        -- ...and one of the item's own stats from every stat group it
        -- carries, so intellect alone cannot pull a hunter onto a spell
        -- staff, nor intellect a mage onto healing cloth.
        -- Defense makes it a tank item whatever else is on it (hit, crit).
        local tank = telling.DEF and spec.wants.DEF
        for _, group in ipairs((loose or tank) and NONE or GROUPS) do
            local present, wanted = false, false
            for kind in pairs(group) do
                if telling[kind] then
                    present = true
                    wanted = wanted or spec.wants[kind] == true
                end
            end
            if present and not wanted then
                return false, "group", group
            end
        end
    end
    return true
end

local function tellingOf(item)
    local telling = {}
    for kind in pairs(item.stats or NONE) do
        if Specs.TELLING[kind] then
            telling[kind] = true
        end
    end
    return telling
end

local function pass(item, telling, loose)
    local out = {}
    for _, spec in ipairs(Specs.LIST) do
        if judge(spec, item, telling, loose) then
            out[spec.key] = true
        end
    end
    return out
end

-- item = { classID, subclassID, equipLoc, reqLevel, stats = {KIND = true},
--          classMask }. Returns the set of suited spec keys (possibly empty)
-- and true when the stat groups were skipped (the second try below).
function Specs.SuitedSpecs(item)
    local telling = tellingOf(item)
    local out = pass(item, telling)
    -- The stat groups left nobody (paladin plate with strength and
    -- healing): again without them. Armor and weapon rules still hold, so
    -- it goes to those who can wear it, not to the whole raid.
    if next(telling) and not next(out) then
        return pass(item, telling, true), true
    end
    return out
end

-- Words for Explain (the addon's player text is English).
local STAT_NAME = {
    STR = "strength",
    AGI = "agility",
    INT = "intellect",
    SPI = "spirit",
    AP = "attack power",
    RAP = "ranged attack power",
    FAP = "feral attack power",
    SP = "spell damage",
    HEAL = "healing",
    DEF = "defense",
}
local ARMOR_NAME = { "cloth", "leather", "mail", "plate" }
local WEAPON_NAME = {
    [AXE1] = "one-handed axes",
    [AXE2] = "two-handed axes",
    [BOW] = "bows",
    [GUN] = "guns",
    [MACE1] = "one-handed maces",
    [MACE2] = "two-handed maces",
    [POLE] = "polearms",
    [SWORD1] = "one-handed swords",
    [SWORD2] = "two-handed swords",
    [STAFF] = "staves",
    [FIST] = "fist weapons",
    [DAGGER] = "daggers",
    [THROWN] = "thrown weapons",
    [XBOW] = "crossbows",
    [WAND] = "wands",
}
local function words(keys, map, only)
    local t = {}
    for k in pairs(keys) do
        if not only or only[k] then
            t[#t + 1] = map[k] or tostring(k)
        end
    end
    table.sort(t)
    return table.concat(t, ", ")
end

-- Why SuitedSpecs gave `item` to some specs and not others, as lines for
-- the player: the item's telling stats, then one line per spec in `keys`
-- with the rule that decided. `label(token)` names a class; `mine` marks
-- the player's own spec. Pure, like SuitedSpecs (tests/test_specs.lua).
function Specs.Explain(item, keys, label, mine)
    label = label or tostring
    local telling = tellingOf(item)
    local _, loose = Specs.SuitedSpecs(item)
    local lines = {}
    if next(telling) then
        lines[1] = "Stats on it that tell specs apart: " .. words(telling, STAT_NAME) .. "."
    else
        lines[1] = "It has no stats that tell specs apart, so only its armor or weapon type counts."
    end
    if loose then
        lines[#lines + 1] = "No spec wanted every kind of stat on it, so that check was skipped."
    end
    for _, key in ipairs(keys) do
        local spec = Specs.BY_KEY[key]
        if spec then
            local ok, rule, group = judge(spec, item, telling, loose)
            local why
            if ok then
                why = "yes."
            elseif rule == "class" then
                why = "no, the item's Classes: line leaves this class out."
            elseif rule == "armor" then
                local pref = ARMOR[spec.class]
                local want = (item.reqLevel or 60) >= 40 and pref[1] or pref[2]
                why = ("no, it is %s and this class takes %s%s."):format(
                    ARMOR_NAME[item.subclassID],
                    ARMOR_NAME[want],
                    pref[1] ~= pref[2] and " on an item of this level" or ""
                )
            elseif rule == "shield" then
                why = "no, it is a shield and this spec uses none."
            elseif rule == "relic" then
                why = "no, this relic is for another class."
            elseif rule == "weapon" then
                why = ("no, it is %s. This spec uses %s."):format(
                    WEAPON_NAME[item.subclassID] or "a weapon type",
                    words(spec.weapons, WEAPON_NAME)
                )
            elseif rule == "stats" then
                why = ("no, this spec wants %s, and none of that is on it."):format(words(spec.wants, STAT_NAME))
            else
                why = ("no, it has %s, which this spec does not want."):format(words(group, STAT_NAME, telling))
            end
            lines[#lines + 1] = ("%s %s%s: %s"):format(
                label(spec.class),
                spec.name,
                key == mine and " (yours)" or "",
                why
            )
        end
    end
    return lines
end

-- Stat kinds from the client's stat table keys and the item's "Equip:" and
-- "Use:" lines. The tooltip phrases are English; other clients still get
-- the primary stats from GetItemStats. Dodge and parry are not defense:
-- agility gear carries them too.
local STAT_KEYS = {
    ITEM_MOD_STRENGTH_SHORT = "STR",
    ITEM_MOD_AGILITY_SHORT = "AGI",
    ITEM_MOD_INTELLECT_SHORT = "INT",
    ITEM_MOD_SPIRIT_SHORT = "SPI",
    ITEM_MOD_ATTACK_POWER_SHORT = "AP",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "RAP",
    ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "FAP",
    ITEM_MOD_SPELL_POWER_SHORT = "SP HEAL", -- modern spell power is both
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "SP",
    ITEM_MOD_SPELL_HEALING_DONE_SHORT = "HEAL",
    ITEM_MOD_HIT_SPELL_RATING_SHORT = "SP",
    ITEM_MOD_CRIT_SPELL_RATING_SHORT = "SP",
    ITEM_MOD_HIT_MELEE_RATING_SHORT = "AP",
    ITEM_MOD_CRIT_MELEE_RATING_SHORT = "AP",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "DEF",
    ITEM_MOD_BLOCK_RATING_SHORT = "DEF",
}
-- Lua patterns, tried in order on each lowercased line; a match is cut out
-- so a later, wider pattern does not count it again ("ranged attack power"
-- is not also "attack power", spell hit is not also melee hit).
local LINE_PHRASES = {
    { "damage and healing", "SP HEAL" },
    { "healing done", "HEAL" },
    { "healing spells", "HEAL" },
    { "critical strike with holy spells", "HEAL" },
    { "hit with %a*%s?spells", "SP" },
    { "critical strike with %a*%s?spells", "SP" },
    { "spell damage", "SP" },
    { "damage done by", "SP" }, -- "Increases damage done by Fire spells..."
    { "ranged attack power", "RAP" },
    { "attack power by %d+ in cat", "FAP" }, -- "... in Cat, Bear, and Dire Bear forms only."
    { "attack power", "AP" },
    { "chance to hit", "AP" },
    { "critical strike", "AP" },
    { "defense", "DEF" },
    { "block", "DEF" },
}

-- stats: the client's stat table (keys only are read); lines: tooltip
-- lines ({ leftText = ... }). Either may be nil. Returns { KIND = true }.
function Specs.ItemKinds(stats, lines)
    local kinds = {}
    local function add(list)
        for kind in list:gmatch("%u+") do
            kinds[kind] = true
        end
    end
    for key in pairs(stats or {}) do
        if STAT_KEYS[key] then
            add(STAT_KEYS[key])
        end
    end
    for _, line in ipairs(lines or {}) do
        local text = type(line.leftText) == "string" and canRead(line.leftText) and line.leftText:lower()
        if text and (text:find("^equip:") or text:find("^use:")) then
            for _, p in ipairs(LINE_PHRASES) do
                local n
                text, n = text:gsub(p[1], "")
                if n > 0 then
                    add(p[2])
                end
            end
        end
    end
    return kinds
end

-- Readable list for the UI, e.g. "Rogue, Druid (Feral (cat))". A class with
-- all its specs suited shows as just the class. `label(token)` names a class.
function Specs.Describe(specs, label)
    if not specs then
        return "any spec"
    end
    local byClass, order = {}, {}
    for _, spec in ipairs(Specs.LIST) do
        local c = spec.class
        if not byClass[c] then
            byClass[c] = { all = 0, on = {} }
            order[#order + 1] = c
        end
        byClass[c].all = byClass[c].all + 1
        if specs[spec.key] then
            table.insert(byClass[c].on, spec.name)
        end
    end
    local parts = {}
    for _, c in ipairs(order) do
        local b = byClass[c]
        local name = label and label(c) or c
        if #b.on == b.all then
            parts[#parts + 1] = name
        elseif #b.on > 0 then
            parts[#parts + 1] = name .. " (" .. table.concat(b.on, ", ") .. ")"
        end
    end
    return #parts > 0 and table.concat(parts, ", ") or "nobody"
end

-- ---- glue ------------------------------------------------------------------

if not NS.On then
    return -- loaded by the test suite without the client
end

-- What SuitedSpecs reads about an item, from the client, or nil for an item
-- that is not gear (no spec limit). data: the item's tooltip when known.
function Specs.ItemFacts(itemString, data)
    local _, _, _, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(itemString)
    if classID ~= 2 and classID ~= 4 then
        return nil
    end
    data = data or C_TooltipInfo.GetHyperlink(itemString)
    local _, link, _, _, reqLevel = C_Item.GetItemInfo(itemString)
    return {
        classID = classID,
        subclassID = subclassID,
        equipLoc = equipLoc,
        reqLevel = reqLevel,
        stats = Specs.ItemKinds(C_Item.GetItemStats(link or itemString), data and data.lines),
        classMask = NS.Loot.TooltipClassMask(itemString, data),
    }
end

-- The host's describe() for Rules.Intent ADD: class mask from the item's
-- "Classes:" line, and the suited specs as a list. Items that are not
-- gear get no spec limit; an officer can always change it.
-- data: the item's tooltip when the caller already has it.
function Specs.DescribeItem(itemString, data)
    data = data or C_TooltipInfo.GetHyperlink(itemString) -- read once for both uses
    local facts = Specs.ItemFacts(itemString, data)
    if not facts then
        return NS.Loot.TooltipClassMask(itemString, data), ""
    end
    -- Armor or a weapon no spec takes: "nobody", not "" (any spec).
    local csv = Rules.SetToCSV((Specs.SuitedSpecs(facts)))
    return facts.classMask, csv ~= "" and csv or Rules.NO_SPEC
end

-- Whether an item suits the player's own spec (the Catalogue filter). True
-- for an item with no spec limit, and while the spec or the item is not
-- known yet. The suited specs are kept per item once the game has loaded
-- both its info and its tooltip: a half-loaded item would be kept wrong.
-- itemString -> set of suited specs, or false for no spec limit.
local suitedSet = {}
-- budget (optional): { n = items still to judge this frame }. Judging reads
-- the item's tooltip; past the budget an item counts as suited for now, and
-- the second return says to ask again next frame.
function Specs.SuitsMe(itemString, budget)
    local mine = Specs.Mine()
    if not mine then
        return true
    end
    local suited = suitedSet[itemString]
    if suited == nil then
        if not C_Item.GetItemInfo(itemString) then
            return true
        elseif budget then
            if budget.n <= 0 then
                return true, true
            end
            budget.n = budget.n - 1
        end
        local data = C_TooltipInfo.GetHyperlink(itemString)
        if not data then
            return true
        end
        suited = Rules.CSVToSpecs(select(2, Specs.DescribeItem(itemString, data))) or false
        suitedSet[itemString] = suited
    end
    return not suited or suited[mine] == true
end

-- ---- the player's own spec -------------------------------------------------

-- The talent tab with the most points, read the way the talent window reads
-- it: active spec group -> trait config -> tree -> one group per tab, with
-- the points spent in each. Returns the tab index, or nil when nothing is
-- spent or the data cannot be read.
local function topTalentTab()
    local SI = C_SpecializationInfo
    local configID = SI.GetCombatConfigIDForSpecGroup(SI.GetActiveSpecGroup())
    local config = configID and C_Traits.GetConfigInfo(configID)
    local treeID = config and config.treeIDs and config.treeIDs[1]
    local groups = treeID and C_Traits.GetGroupDisplayInfoByTreeID(treeID)
    if not groups or #groups == 0 then
        return nil
    end
    local ids = {}
    for i, g in ipairs(groups) do
        ids[i] = g.groupID
    end
    local spent = {}
    for _, info in ipairs(C_Traits.GetGroupCurrencyInfo(configID, ids) or {}) do
        local c = info.currencyInfos and info.currencyInfos[1]
        local n = c and c.spent
        if not NS.CanRead(n) then
            return nil
        end
        spent[info.traitNodeGroupID] = n
    end
    local best, most = nil, 0
    for i, g in ipairs(groups) do
        local n = spent[g.groupID] or 0
        if n > most then
            best, most = i, n
        end
    end
    return best
end

local function myClassToken()
    local _, token = UnitClass("player")
    return token
end

-- Spec key from talents, or nil. pcall: an unmeasured call chain must never
-- break the addon; failing just means the player picks by hand. Kept until
-- talents change; a nil (data not ready at login) is read again, at most
-- every 5 seconds.
local detected, failedAt
function Specs.Detect()
    if detected then
        return detected
    end
    if failedAt and GetTime() - failedAt < 5 then
        return nil
    end
    local ok, tab = pcall(topTalentTab)
    local class = myClassToken()
    if not ok or not tab or not class then
        failedAt = GetTime()
        return nil
    end
    for _, spec in ipairs(Specs.LIST) do
        if spec.class == class and spec.tree == tab then
            detected = spec.key -- the first match: cat for the Feral tab
            return detected
        end
    end
    failedAt = GetTime()
end

-- The player's spec and whether they picked it by hand.
function Specs.Mine()
    local chosen = NS.DB.mySpec[NS.Me()]
    local spec = chosen and Specs.BY_KEY[chosen]
    if spec and spec.class == myClassToken() then
        return chosen, true
    end
    return Specs.Detect(), false
end

-- nil goes back to detecting from talents.
function Specs.Choose(key)
    NS.DB.mySpec[NS.Me()] = key
    Specs.Report(true)
    NS.Refresh()
end

-- Tell the host our spec when the session's copy differs. Only while the
-- raid takes reserves, or as a first report from a late joiner: after the
-- start the host would refuse a change anyway (an officer can make it).
local lastReport, nudged, retryPending = 0, nil, false
function Specs.Report(force)
    local S = NS.S()
    if not S or S.phase == "ended" then
        return
    end
    local mine, picked = Specs.Mine()
    -- Once per session: a spec only guessed from talents may be tonight's
    -- role (an off-tank in dps spec), not the one the player loots for.
    if mine and not picked and nudged ~= S.id and S.phase == "reserve" then
        nudged = S.id
        NS.Print(
            "Confirm your loot spec (the spec you want gear for) on the Raid tab. From your talents: %s.",
            Specs.BY_KEY[mine] and Specs.BY_KEY[mine].name or mine
        )
    end
    local onRecord = S.specs[NS.Me()]
    if not mine or onRecord == mine or (S.phase ~= "reserve" and onRecord) then
        return
    end
    -- A late first report waits while an item is up (the host refuses it).
    local cur = S.active and S.items[S.active]
    if not onRecord and cur and (cur.state == "interest" or cur.state == "rolling") then
        if not retryPending then
            retryPending = true
            C_Timer.After(20, function()
                retryPending = false
                Specs.Report(true)
            end)
        end
        return
    end
    if not force and GetTime() - lastReport < 15 then
        return
    end
    lastReport = GetTime()
    NS.Act("SPEC", mine)
end

-- Fires once per point spent: report once the respec has settled.
local respecPending = false
NS.On("TRAIT_CONFIG_UPDATED", function()
    detected, failedAt = nil, nil
    if not respecPending then
        respecPending = true
        C_Timer.After(3, function()
            respecPending = false
            detected, failedAt = nil, nil
            Specs.Report(true)
        end)
    end
end)
NS.On("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(5, Specs.Report)
end)
