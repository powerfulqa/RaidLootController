-- RLC_Demo.lua
-- /rlc demo: fill the window with a made-up raid, to see what a full raid,
-- history and catalogue look like.
--
-- The raids and bosses are Forever's own (Barrow Deeps, Hyjal Summit), but
-- their loot is not known yet, so which boss drops which item here is made
-- up. Every item ID is one the Forever client has (checked against an item
-- table read from the client); Classic raid loot such as Molten Core's is
-- not in the client and would only show as "[item 12345]".
--
-- Safe by construction:
--   * The real saved data is swapped out, not touched: NS.DB points at an
--     in-memory demo table until demo mode ends (/rlc demo again or a
--     /reload). Nothing made in demo mode is saved.
--   * RLC_Net sends nothing and ignores incoming messages while demo mode
--     is on, and announcements stay out of raid chat, so nothing reaches
--     the group or the guild.
-- You are the host, so every officer button works on the fake raid.
--
-- /rlc groupdemo: the same raid for a few people at once, to learn the
-- addon together. The group leader (or an assistant) hosts it; everyone in
-- the group with this version is asked to join. Each joiner swaps in the
-- same made-up history and catalogue, and gets tonight's raid from the
-- host like a real one, so I want this, /roll and the officer buttons all
-- run through the real request path. Its messages go on their own prefix
-- (RLC_Net.lua), which real raids and older copies never read. Items are
-- never handed over: no master loot, no trade fill (RLC_Loot.lua).
local _, NS = ...
local Rules = NS.Rules

-- group: in a group demo, its host's full name (ours when we run it).
local Demo = { active = false, group = nil }
NS.Demo = Demo

local REALM = "Demo"

-- name, spec
local RAIDERS = {
    { "Brakk", "WARRIOR.PROT" },
    { "Gorrum", "WARRIOR.FURY" },
    { "Lyssa", "PALADIN.HOLY" },
    { "Aldric", "PALADIN.RET" },
    { "Fenna", "HUNTER.MM" },
    { "Tavik", "HUNTER.BM" },
    { "Shade", "ROGUE.COMBAT" },
    { "Vex", "ROGUE.ASSA" },
    { "Miriel", "PRIEST.HOLY" },
    { "Noct", "PRIEST.SHADOW" },
    { "Ruka", "SHAMAN.RESTO" },
    { "Tor", "SHAMAN.ENH" },
    { "Ilyra", "MAGE.FROST" },
    { "Pyra", "MAGE.FIRE" },
    { "Morv", "WARLOCK.AFFLI" },
    { "Zev", "WARLOCK.DESTRO" },
    { "Oaken", "DRUID.RESTO" },
    { "Fang", "DRUID.CAT" },
    { "Ursa", "DRUID.BEAR" },
    { "Sel", "DRUID.BALANCE" },
}

local BARROW, HYJAL = 2001, 2002 -- made-up instance keys for the demo catalogue

-- Waiting items in a group demo, with the specs each is best for.
local GROUP_ITEMS = {
    { 16731, "WARRIOR.ARMS,WARRIOR.FURY,WARRIOR.PROT" }, -- Helm of Valor
    { 16693, "PRIEST.DISC,PRIEST.HOLY,PRIEST.SHADOW" }, -- Devout Crown
    { 16688, "MAGE.ARCANE,MAGE.FIRE,MAGE.FROST" }, -- Magister's Robes
    { 16698, "WARLOCK.AFFLI,WARLOCK.DEMO,WARLOCK.DESTRO" }, -- Dreadmist Mask
    { 16669, "SHAMAN.ELE,SHAMAN.ENH,SHAMAN.RESTO" }, -- Pauldrons of Elements
    { 18879, "DRUID.BEAR,PALADIN.PROT,WARRIOR.PROT" }, -- a tank ring
    { 18814, "DRUID.BALANCE,DRUID.RESTO,PALADIN.HOLY" }, -- a caster neck
}

local function full(short)
    return short .. "-" .. REALM
end

local function classOf(spec)
    return spec:match("^(%u+)%.")
end

local leave

-- Keeps the fake raiders in the roster (RefreshRoster calls this).
function Demo.AddRoster(roster)
    -- A group demo ends for us once its host is no longer in our group
    -- (they left, or we did): nobody would answer our clicks. Next frame,
    -- as leaving rebuilds the roster.
    if Demo.group and not roster[Demo.group] then
        C_Timer.After(0, function()
            if Demo.group and not NS.roster[Demo.group] then
                leave("The group demo ended: its host is no longer in your group. Your real raid data is back.")
            end
        end)
    end
    for _, r in ipairs(RAIDERS) do
        local token = classOf(r[2])
        roster[full(r[1])] = {
            classID = Rules.CLASS_ID[token],
            classFile = token,
            lead = false,
            assist = r[1] == "Lyssa",
            fake = true,
        }
    end
end

local function apply(S, op)
    return assert(Rules.Apply(S, op))
end

-- A finished item: add, wants and rolls, then the award.
local function wonItem(S, key, itemID, specs, mode, winner, how, rolls, t)
    S = apply(S, { "ADD", key, "item:" .. itemID })
    S = apply(S, { "ITEM", key, "rolling", mode, 0, "", specs or "" })
    for name, n in pairs(rolls or {}) do
        S = apply(S, { "WANT", key, full(name), 1 })
        S = apply(S, { "ROLL", key, full(name), n })
    end
    return apply(S, { "AWARD", key, full(winner), how, t })
end

-- The group demo's boss loot, added when its host clicks Start raid: a rogue
-- dagger, a bow two hunters wished for, something for every spec, and each
-- joiner's wishes. Nothing is up: the host puts the first item up for all.
local function groupLoot(S)
    local ops, key = {}, S.seq or 0
    local function add(itemID, specs)
        for _, it in pairs(S.items) do
            if it.itemID == itemID then
                return
            end
        end
        key = key + 1
        ops[#ops + 1] = { "ADD", tostring(key), "item:" .. itemID }
        if specs then
            ops[#ops + 1] = { "ITEM", tostring(key), "pending", "normal", 0, "", specs }
        end
    end
    add(21404, "ROGUE.ASSA,ROGUE.COMBAT,ROGUE.SUB")
    add(16677) -- on two hunters' wishlists
    add(16466, "HUNTER.BM,HUNTER.MM,HUNTER.SV,SHAMAN.ENH")
    add(18821, "DRUID.CAT,PALADIN.RET") -- a melee ring
    for _, it in ipairs(GROUP_ITEMS) do
        add(it[1], it[2])
    end
    for name, ids in pairs(S.wishes) do
        if NS.roster[name] and not NS.roster[name].fake then
            for id in pairs(ids) do
                add(id)
            end
        end
    end
    return ops
end

-- The host clicked Start raid in its group demo: the boss died.
function Demo.OnLive()
    local S = NS.S()
    local ops = Demo.group and Demo.group == NS.Me() and S and S.phase == "live" and groupLoot(S)
    if ops and ops[1] then
        NS.ApplyOps(ops, true)
        NS.Print("Demo: a boss died. Its loot is on the Loot tab: pick an item and click Start.")
    end
end

-- The live raid: a mix of every item state, one item being rolled for now.
-- A group demo starts with wishlists open instead (the leader asks for
-- them, joiners star items), and its loot comes at Start raid.
local function buildSession(now, group)
    local me = NS.Me()
    -- A new id each time: a group demo started again after the host's
    -- /reload must not read as a resend of the raid joiners already hold.
    local S = apply(nil, { "NEW", me .. "-demo-" .. now, me, "Barrow Deeps (demo)", now - 5400 })
    for _, r in ipairs(RAIDERS) do
        S = apply(S, { "SPEC", full(r[1]), r[2] })
    end
    local mine = NS.Specs.Mine()
    if mine then
        S = apply(S, { "SPEC", me, mine })
    end
    -- Wishlists made before the start (up to 5 each): two hunters want the
    -- same bow, two warriors the same helm.
    local WISHES = {
        Fenna = "16677,16466",
        Tavik = "16677,16674",
        Tor = "16466,16669",
        Gorrum = "16730,16731,16733",
        Brakk = "16731",
        Miriel = "16693,16690",
        Ilyra = "16688,18814",
    }
    for name, ids in pairs(WISHES) do
        S = apply(S, { "RES", full(name), ids })
    end
    if group then
        S.inst, S.attSpan, S.att = BARROW, 0, {}
        return S
    end
    S = apply(S, { "PHASE", "live", now - 4800 })
    S = apply(S, { "OFF", full("Lyssa"), 1 })

    local mageSpecs = "MAGE.ARCANE,MAGE.FIRE,MAGE.FROST"
    local rogueDruid = "DRUID.BEAR,DRUID.CAT,ROGUE.ASSA,ROGUE.COMBAT,ROGUE.SUB"
    S = wonItem(S, "1", 16688, mageSpecs, "normal", "Ilyra", "roll", { Ilyra = 88, Pyra = 41 }, now - 4500)
    S = wonItem(S, "2", 16730, "", "reserve", "Gorrum", "reserve", nil, now - 3600)
    S = wonItem(S, "3", 16453, rogueDruid, "normal", "Shade", "roll", { Shade = 92, Fang = 67, Vex = 15 }, now - 3000)
    S = wonItem(S, "4", 18879, "WARRIOR.PROT", "normal", "Brakk", "manual", nil, now - 2400)
    S = wonItem(S, "5", 18814, "", "open", "Pyra", "open", { Pyra = 77, Ilyra = 54, Noct = 23 }, now - 1800)

    -- A win taken back and given again: History shows who had it first.
    S = wonItem(S, "12", 16700, "", "normal", "Tor", "roll", { Tor = 63, Ruka = 48 }, now - 1200)
    S = apply(S, { "UNDO", "12" })
    S = apply(S, { "AWARD", "12", full("Ruka"), "manual", now - 1100 })

    -- Up now: a rogue dagger. Shade already has an item, so only Vex can
    -- roll unless nobody else wants it.
    S = apply(S, { "ADD", "6", "item:21404" })
    S = apply(S, { "ITEM", "6", "rolling", "normal", 0, "", "ROGUE.ASSA,ROGUE.COMBAT,ROGUE.SUB" })
    S = apply(S, { "WANT", "6", full("Vex"), 1 })
    S = apply(S, { "WANT", "6", full("Shade"), 1 })
    S = apply(S, { "ROLL", "6", full("Vex"), 74 })

    -- Waiting their turn.
    S = apply(S, { "ADD", "7", "item:16677" }) -- on two hunters' wishlists
    S = apply(S, { "ADD", "8", "item:16466" })
    S = apply(S, { "ITEM", "8", "pending", "normal", 0, "", "HUNTER.BM,HUNTER.MM,HUNTER.SV,SHAMAN.ENH" })
    S = apply(S, { "ADD", "9", "item:16455" })
    S = apply(S, { "ITEM", "9", "pending", "normal", 0, "", "ROGUE.ASSA,ROGUE.COMBAT,ROGUE.SUB" })
    S = apply(S, { "ADD", "10", "item:21405" })
    S = apply(S, { "CANCEL", "10" })
    S = apply(S, { "ADD", "11", "item:18821" })

    -- Officer log: the new kinds, so History has one of each.
    local by = full("Lyssa")
    S = apply(S, { "LOG2", now - 4800, me, "live", "", "" })
    S = apply(S, { "LOG2", now - 4700, by, "bench", full("Kaelen"), "" })
    S = apply(S, { "LOG", now - 1200, me, "undo", full("Tor"), "12" })
    S = apply(S, { "LOG", now - 1100, me, "award", full("Ruka"), "12" })
    S = apply(S, { "LOG2", now - 900, by, "void", "", "6" })
    S = apply(S, { "LOG2", now - 600, by, "mlgive", full("Gorrum"), "3" })
    S = apply(S, { "LOG", now - 500, by, "cancel", "", "10" })
    S.log[#S.log].kept = true -- an entry the host's copy no longer has

    -- On the bench tonight: not in the group, counts as there.
    S = apply(S, { "LOG2", now - 400, by, "bench", full("Kaelen"), "" })

    -- Attendance this client saw (local only, never sent). Pyra came late.
    S.inst, S.attSpan, S.att = BARROW, 4800, {}
    for _, r in ipairs(RAIDERS) do
        S.att[full(r[1])] = r[1] == "Pyra" and 1500 or 4800
    end
    S.att[me] = 4800
    return S
end

-- A past raid for the History tab. Everyone was there for the whole raid
-- except `away` (short name -> seconds seen); `bench` sat it out on the bench.
local function pastRaid(title, inst, daysAgo, wins, now, away, bench)
    local t = now - daysAgo * 86400
    local S = apply(nil, { "NEW", "demo-" .. daysAgo, NS.Me(), title, t })
    S = apply(S, { "PHASE", "live", t + 600 })
    for i, w in ipairs(wins) do
        local mode = w[3] == "open" and "open" or "normal"
        S = wonItem(S, tostring(i), w[1], "", mode, w[2], w[3], w[4], t + 600 + i * 300)
    end
    for _, name in ipairs(bench or {}) do
        S = apply(S, { "LOG2", t + 600, NS.Me(), "bench", full(name), "" })
    end
    S.inst, S.attSpan, S.att = inst, 10200, {}
    for _, r in ipairs(RAIDERS) do
        S.att[full(r[1])] = (away or {})[r[1]] or 10200
    end
    S.att[NS.Me()] = 10200
    return apply(S, { "PHASE", "ended", t + 10800 })
end

-- Over several weeks: instance, name, encounter key, boss, kills, items with drops.
local CATALOG = {
    { BARROW, "Barrow Deeps", 900001, "Chillhowl", 8, { { 16688, 5 }, { 16698, 4 }, { 18543, 2 }, { 21406, 1 } } },
    {
        BARROW,
        "Barrow Deeps",
        900002,
        "Elder Tangleclaw",
        8,
        { { 16453, 4 }, { 16455, 3 }, { 21404, 1 }, { 16677, 2 } },
    },
    { BARROW, "Barrow Deeps", 900003, "Khalith the Dreadspinner", 7, { { 16693, 4 }, { 16690, 3 }, { 19140, 2 } } },
    { BARROW, "Barrow Deeps", 900004, "Well of Sorrow", 7, { { 18879, 1 }, { 16730, 3 }, { 16733, 2 }, { 16731, 2 } } },
    { BARROW, "Barrow Deeps", 900005, "Amethrax", 6, { { 16674, 4 }, { 16466, 1 }, { 16669, 3 }, { 16666, 2 } } },
    { BARROW, "Barrow Deeps", 900006, "Del'lynar Songwood", 6, { { 21405, 2 }, { 18821, 3 }, { 21403, 2 } } },
    { BARROW, "Barrow Deeps", 900007, "Ravus and Darlissa", 5, { { 18814, 2 }, { 19147, 2 }, { 16700, 3 } } },
    { BARROW, "Barrow Deeps", 900008, "Sonya Darkhallow", 5, { { 21596, 1 }, { 21583, 2 }, { 21710, 1 } } },
    { BARROW, "Barrow Deeps", 0, "Trash", 0, { { 19083, 4 }, { 20068, 3 } } },
    { HYJAL, "Hyjal Summit", 900101, "Bandalar", 4, { { 21664, 2 }, { 21677, 1 } } },
    { HYJAL, "Hyjal Summit", 900102, "Ancient of Decay", 3, { { 22939, 1 }, { 22943, 2 } } },
}

local function buildCatalog(now)
    local cat = {}
    local C = NS.Catalog
    for order, b in ipairs(CATALOG) do
        local inst, instName, key, name, kills, items = b[1], b[2], b[3], b[4], b[5], b[6]
        local first = now - 40 * 86400 + order * 300
        for k = 1, kills do
            C.CountKill(cat, inst, instName, key, name, "demo" .. key .. ":" .. k, first)
        end
        for _, it in ipairs(items) do
            for k = 1, it[2] do
                local killId = "demo" .. key .. ":" .. k .. ":" .. it[1]
                C.Record(cat, inst, instName, key, name, "item:" .. it[1], killId, now - k * 7 * 86400)
            end
            -- Seen by 0 to 5 other raiders, so the column shows names and a count.
            local by = {}
            for i = 1, (order + it[1]) % 6 do
                by[i] = full(RAIDERS[i][1])
            end
            cat[inst].b[key].i[it[1]].by = by[1] and by or nil
        end
    end
    cat[BARROW].size, cat[HYJAL].size = 10, 20 -- as in the game (Catalog KNOWN_SIZE)
    return cat
end

-- The demo's saved data: made-up history and catalogue, no raid yet.
-- Settings come from the real data and are not saved back.
local function fakeDB(now)
    local real = RaidLootControllerDB
    local db = {
        history = {},
        classes = {},
        owed = {},
        wish = {},
        catalog = buildCatalog(now),
        mySpec = CopyTable(real.mySpec or {}), -- your spec choice; a demo pick is not saved
        announce = false,
        minQuality = real.minQuality,
        minimapButton = real.minimapButton,
        tooltip = real.tooltip,
        minimapAngle = real.minimapAngle,
    }
    for _, r in ipairs(RAIDERS) do
        db.classes[full(r[1])] = classOf(r[2])
    end
    db.classes[full("Kaelen")] = "PRIEST" -- on the bench, not in the group
    local past = {
        pastRaid("Barrow Deeps", BARROW, 7, {
            { 16698, "Morv", "roll", { Morv = 61, Zev = 33 } },
            { 21406, "Shade", "roll", { Shade = 95, Vex = 12, Fang = 50 } },
            { 16690, "Miriel", "roll", { Miriel = 70 } },
            { 16733, "Brakk", "manual" },
        }, now, { Zev = 2400, Sel = 0 }, { "Kaelen" }),
        pastRaid("Barrow Deeps", BARROW, 14, {
            { 16693, "Noct", "roll", { Noct = 44, Miriel = 39 } },
            { 16669, "Tor", "open", { Tor = 81, Brakk = 20 } },
            { 19140, "Lyssa", "roll", { Lyssa = 99, Ruka = 2 } },
        }, now, { Zev = 9000, Fang = 3000 }),
        pastRaid("Hyjal Summit", HYJAL, 21, {
            { 18543, "Pyra", "roll", { Pyra = 58, Ilyra = 57 } },
            { 21403, "Fenna", "roll", { Fenna = 66 } },
        }, now, { Tor = 4000 }),
    }
    for _, S in ipairs(past) do
        db.history[S.id] = S
    end
    return db
end

-- Swap the demo data in, or the real data back. The window redraws.
local function swap(db)
    Demo.active = db ~= RaidLootControllerDB
    NS.DB = db
    NS.Net.DemoSwitched()
    NS.RefreshRoster()
    NS.historyGen = NS.historyGen + 1
    NS.Loot.OwedChanged() -- also redraws
end

function leave(text)
    Demo.group = nil
    swap(RaidLootControllerDB)
    NS.Print(text)
end

-- Demo mode on with the made-up raid, hosted by us.
local function start(group)
    -- The demo raid is hosted in our name: one the game cannot read yet
    -- stopped it halfway, with the made-up data already swapped in.
    if not Rules.ValidName(NS.Me()) then
        NS.Notice("Your character name can't be read yet. Try again in a moment.")
        return false
    end
    local now = GetServerTime()
    local db = fakeDB(now)
    db.owed[full("Shade")] = { "item:16453" }
    swap(db)
    db.session = buildSession(now, group)
    db.history[db.session.id] = db.session
    -- Regulars roll first tonight, from the demo history (the host does this at Start raid).
    for _, name in ipairs(Rules.RegularsFrom(db.history, db.session.id, BARROW)) do
        db.session = apply(db.session, { "DRY", name })
    end
    NS.Show()
    return true
end

-- A real raid is running here: a demo would stop
-- this client seeing (or, for its host, running) it.
local function realRaidLive()
    local S = RaidLootControllerDB.session
    return S ~= nil and S.phase == "live"
end

function Demo.Toggle()
    if not NS.DB then
        return
    elseif Demo.active then
        Demo.Stop()
        return
    end
    if realRaidLive() and IsInGroup() then
        -- The demo hears nothing of the real raid: its host would stop
        -- running it, a raider would miss every item. Out of a group
        -- nothing of the raid arrives anyway (a host who left it running).
        NS.Notice("A raid is running. Open the demo once it has ended.")
        return
    elseif not start() then
        return
    end
    NS.Print("Demo mode on: a made-up raid to look around. Nothing is sent or saved. /rlc demo again to leave.")
    NS.Print("Real Forever raids and bosses, but which boss drops which item is made up.")
end

-- Leave demo mode. The host of a group demo ends it for everyone in it.
function Demo.Stop()
    if Demo.group == NS.Me() then
        NS.Net.Queue({ "DEMO", "off" }) -- queued while still on the demo lane
    end
    leave(
        Demo.group and "Group demo over. Your real raid data is back." or "Demo mode off. Your real raid data is back."
    )
end

-- For 5 minutes after /rlc groupdemo the host asks again every 30 s while
-- a group member has not joined: an invite sent during their loading
-- screen is lost, and nobody should need the leader to type it again.
-- Copies already asked ignore it ("again" in Demo.Heard).
local againUntil, lastAgain, againTicker = 0, 0, nil
local function askAgain()
    if Demo.group ~= NS.Me() or GetTime() > againUntil or GetTime() - lastAgain < 30 then
        return
    end
    for name, r in pairs(NS.roster) do
        if r.unit and not r.stale and name ~= NS.Me() and not Demo.joined[name] and NS.IsOnline(name) ~= false then
            lastAgain = GetTime()
            NS.Net.Queue({ "DEMO", "again" })
            return
        end
    end
end

-- /rlc groupdemo: start a group demo, or ask the group again (for a player
-- who joined the group late, reloaded or said No).
function Demo.StartGroup()
    if not NS.DB then
        return
    elseif realRaidLive() then
        NS.Notice("A raid is running. Start a group demo once it has ended.")
        return
    elseif not IsInGroup() then
        NS.Notice("Join a group first. A group demo shows the made-up raid to everyone in your group.")
        return
    elseif not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then
        NS.Notice("Only the group leader or an assistant can start a group demo.")
        return
    elseif Demo.group and Demo.group ~= NS.Me() then
        NS.Notice("You are in " .. NS.Short(Demo.group) .. "'s group demo. /rlc demo leaves it.")
        return
    end
    if Demo.group ~= NS.Me() then
        if not start(true) then -- a fresh raid, also in place of a solo demo
            return
        end
        Demo.group, Demo.joined = NS.Me(), {}
    end
    NS.Net.Queue({ "DEMO", "on" })
    againUntil, lastAgain = GetTime() + 300, GetTime()
    againTicker = againTicker or C_Timer.NewTicker(5, askAgain)
    NS.Print(
        "Group demo on: everyone in your group with the newest version is asked to join. Nothing is saved. Options... > Versions shows who has it."
    )
    NS.Print(
        "You run the loot: click the glowing buttons and leave I want this to the others. /rlc groupdemo asks again, /rlc demo ends it for everyone."
    )
end

-- Join the group demo `host` runs: the same made-up history and catalogue,
-- and tonight's raid from the host (it answers the join with the raid).
function Demo.Join(host)
    if Demo.invite ~= host then
        NS.Print("That group demo has ended.")
        return
    elseif Demo.group or not NS.roster[host] or realRaidLive() then
        return -- joined one meanwhile, they left the group, or a raid started
    end
    Demo.invite, Demo.group = nil, host
    swap(fakeDB(GetServerTime()))
    NS.Net.Queue({ "DEMO", "join" })
    NS.Show()
    NS.Print(
        "You joined %s's group demo. The raid arrives in a few seconds. Nothing is saved. /rlc demo leaves it.",
        NS.ColorName(host)
    )
end

-- A group demo message from `sender`, a group member (RLC_Net.lua): "on"
-- asks us to join, "join" tells the host who did, "off" ends it. Our own
-- host asking again (after their /reload) gets a fresh join: its answer
-- brings us their raid again.
local lastAsked = -60 -- GetTime() of the last Join box
local askedBy = {} -- hosts whose invite reached us; "again" from them is ignored
local askAfterFight = false -- an invite came in combat: ask once it ends
local function ask(sender)
    NS.Show()
    NS.Confirm(
        NS.Short(sender)
            .. " started a group demo: a made-up raid to learn the addon together. Your real raid data stays safe. Join? (/rlc demo leaves)",
        function()
            Demo.Join(sender)
        end
    )
end
NS.On("PLAYER_REGEN_ENABLED", function()
    if askAfterFight and Demo.invite and not Demo.group and NS.roster[Demo.invite] and not realRaidLive() then
        ask(Demo.invite)
    end
    askAfterFight = false
end)

function Demo.Heard(op, sender)
    local what = op[2]
    if what == "again" then
        if askedBy[sender] then
            return -- we saw the invite: a No stays a No
        end
        what = "on"
    end
    if what == "on" and not Demo.group and NS.IsLeadOrAssist(sender) then
        askedBy[sender] = true
        if realRaidLive() then
            NS.Print("%s started a group demo. Your raid is running, so you were not asked.", NS.ColorName(sender))
        elseif GetTime() - lastAsked >= 10 then -- a leader spamming it can't keep the box up
            lastAsked, Demo.invite = GetTime(), sender
            if InCombatLockdown() then
                askAfterFight = true -- no box popping up mid-pull
                NS.Print("%s started a group demo. You will be asked to join after this fight.", NS.ColorName(sender))
            else
                ask(sender)
            end
        end
    elseif what == "on" and Demo.group == sender and sender ~= NS.Me() then
        NS.Net.Queue({ "DEMO", "join" })
    elseif what == "join" and Demo.group == NS.Me() then
        if not Demo.joined[sender] then
            Demo.joined[sender] = true
            NS.Print("%s joined the group demo.", NS.ColorName(sender))
        end
        -- Urgent once per player per 5 min (Net.SendSnapshot): a join sent
        -- again and again can't keep the raid resending.
        NS.Net.SendSnapshot(true, sender)
    elseif what == "off" and Demo.invite == sender then
        Demo.invite = nil -- a Yes on the box still open now says it ended
    elseif what == "off" and Demo.group == sender then
        leave(NS.Short(sender) .. " ended the group demo. Your real raid data is back.")
    end
end
