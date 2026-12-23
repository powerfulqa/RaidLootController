#!/usr/bin/env lua
-- Runtime suite for RLC_Rules.lua. Run from the repo root:
--   lua tests/test_rules.lua
-- Loads the real file under stock Lua (5.1 or later) with a bare namespace
-- table, so it exercises exactly the code the client runs.

local NS = {}
assert(loadfile("RLC_Kit.lua"))("RaidLootController", NS)
local chunk = assert(loadfile("RLC_Rules.lua"))
chunk("RaidLootController", NS)
local R = NS.Rules

local passed, failed = 0, 0
local function check(cond, label)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        print("FAIL: " .. label)
    end
end

-- Fixture raid: classIDs 1 warrior, 2 paladin, 8 mage.
local HOST, A, B, C = "Host-Realm", "Ann-Realm", "Bob-Realm", "Cat-Other"
local CLASS = { [HOST] = 1, [A] = 1, [B] = 2, [C] = 8 }
local ctx = {
    classOf = function(n)
        return CLASS[n]
    end,
    now = 1000,
}

-- Run an intent on the host copy and replay its ops on a client copy
-- through the wire codec, the way the addon does.
local host, client
local function act(who, req)
    local ops, note, off = R.Intent(host, who, req, ctx)
    if not ops then
        return nil, note
    end
    local enc = {}
    for _, op in ipairs(ops) do
        host = assert(R.Apply(host, op))
        enc[#enc + 1] = R.EncodeOp(op)
    end
    for _, msg in ipairs(R.Pack(enc, 250)) do
        for _, op in ipairs(R.Decode(msg)) do
            client = assert(R.Apply(client, op))
        end
    end
    return ops, note, off
end

local function fresh()
    local new = { "NEW", "Host-Realm-1", HOST, "Test^\tRaid", 1 }
    host = R.Apply(nil, new)
    client = R.Apply(nil, R.Decode(R.EncodeOp(new))[1])
end

-- ---- codec ---------------------------------------------------------------
do
    fresh()
    check(client.title == "TestRaid", "codec strips separators from the title")
    local op = R.Decode(R.EncodeOp({ "ITEM", "1", "interest", "normal", 0, "" }))[1]
    check(#op == 6 and op[6] == "", "codec keeps a trailing empty field")
    local msgs = R.Pack({ string.rep("a", 100), string.rep("b", 100), string.rep("c", 100) }, 250)
    check(#msgs == 2, "pack fits two ops per 250-byte message")
    local first = R.Pack({ string.rep("a", 100), string.rep("b", 100), string.rep("c", 100) }, 250, 1)
    check(#first == 1 and first[1] == msgs[1], "pack with maxMsgs returns just the first message")
    check(#R.Pack({ string.rep("x", 300) }, 250) == 0, "pack drops an oversize op")
    -- A range and where the next message starts (RLC_Net.lua serve): an
    -- oversize op skipped inside the message counts as used, the op that did
    -- not fit does not.
    local q = { "x", string.rep("a", 100), string.rep("o", 300), string.rep("b", 100), string.rep("c", 100) }
    local one, nextAt = R.Pack(q, 250, 1, 2, 5)
    check(one[1] == q[2] .. "^" .. q[4] and nextAt == 5, "pack range: skips oversize, stops at the op that did not fit")
    local rest, after = R.Pack(q, 250, 1, nextAt, 5)
    check(rest[1] == q[5] and after == 6, "pack range: the last op ends past the range")
    local none, past = R.Pack(q, 250, 1, 3, 3)
    check(#none == 0 and past == 4, "pack range: only oversize ops are all used")
end

-- ---- roll lines ----------------------------------------------------------
do
    local pat = R.FormatPattern("%s rolls %d (%d-%d)")
    local n, roll, lo, hi = R.ParseRoll("Ann rolls 57 (1-100)", pat)
    local sn = R.ParseRoll("Serv Aszune rolls 2 (1-100)", pat)
    check(sn == "Serv Aszune", "roll line keeps the surname (Forever)")
    check(n == "Ann" and roll == 57 and lo == 1 and hi == 100, "parses an English roll line")
    check(R.ParseRoll("Ann says hi", pat) == nil, "ignores other system lines")
    local de = R.FormatPattern("%1$s w\195\188rfelt. Ergebnis: %2$d (%3$d-%4$d)")
    n, roll = R.ParseRoll("Ann w\195\188rfelt. Ergebnis: 12 (1-100)", de)
    check(n == "Ann" and roll == 12, "parses a positional (deDE) roll line")
end

-- ---- validation at the trust boundary ------------------------------------
do
    fresh()
    check(R.Apply(host, { "LOCK", "NoRealm", 1 }) == nil, "rejects a name without realm")
    check(R.ValidName("Serv Aszune-ClassicBetaPvE"), "accepts a Forever name with a surname")
    -- Since v0.13.0 a Forever name carries no realm: the game stopped giving
    -- one (2026-11-20), and each copy guessing its own split one raid in two.
    check(R.ValidName("Serv Aszune") and not R.ValidName("Serv Aszune-"), "N1: First Surname alone is a name")
    check(not R.ValidName("A B C-Realm") and not R.ValidName(" Serv-Realm"), "rejects odd spacing")
    check(R.Apply(host, { "ADD", "1", "|cff|Hitem:1|h[x]|h|r" }) == nil, "rejects a raw link on the wire")
    check(R.Apply(host, { "ROLL", "1", A, 50 }) == nil, "rejects an op on an unknown item")
    check(R.Intent(host, A, { "ADD", "item:19019" }, ctx) == nil, "non-officer cannot add items")
    check(R.Intent(host, A, { "OFF", A, 1 }, ctx) == nil, "non-host cannot make officers")
end

-- ---- reserves ------------------------------------------------------------
do
    fresh()
    check(act(A, { "RES", 19019 }), "reserve accepted before start")
    act(B, { "RES", 19019 })
    act(HOST, { "PHASE", "live" })
    check(act(C, { "RES", 17076 }) == nil, "reserve refused after start")
    act(HOST, { "ADD", "item:19019::::::::60" })
    local _, note = act(HOST, { "START", "1" })
    local it = client.items["1"]
    check(
        it.mode == "reserve" and it.restrict[A] and it.restrict[B] and not it.restrict[C],
        "two reservers: only they may roll"
    )
    check(note:find("several"), "two reservers announced")
    check(it.wants[A] and it.wants[B], "reservers are marked as wanting it")
    act(HOST, { "CALL", "1" })
    check(act(HOST, { "ROLLSEEN", C, 99, 1, 100 }) == nil, "non-reserver roll ignored")
    act(HOST, { "ROLLSEEN", A, 40, 1, 100 })
    act(HOST, { "ROLLSEEN", B, 80, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == B and client.items["1"].how == "reserve", "highest reserver wins")
    check(client.locks[B], "a reserve win locks the winner")

    act(HOST, { "ADD", "item:17076" })
    client.wishes[C], host.wishes[C] = { [17076] = true }, { [17076] = true } -- as if wished before start
    local _, one = act(HOST, { "START", "2" })
    check(one == "On a wishlist.", "single wisher announced")
    act(HOST, { "CALL", "2" })
    local it2 = client.items["2"]
    check(it2.winner == C and it2.how == "reserve" and client.locks[C], "single reserver gets it on call, no roll")
end

-- ---- a win elsewhere keeps the wishlist; winning a wished item uses it ----
do
    fresh()
    act(A, { "RES", "500,501" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 20, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(
        client.locks[A] and R.Wished(client, A, 500) and R.Wished(client, A, 501),
        "a normal win locks but keeps the wishlist"
    )
    -- A lone wisher who already won has no priority: normal interest.
    act(HOST, { "ADD", "item:500" })
    local _, note = act(HOST, { "START", "2" })
    check(client.items["2"].mode == "normal" and note == nil, "a lone locked wisher gets the normal flow")
    act(HOST, { "CANCEL", "2" })
end
do
    fresh()
    act(A, { "RES", "500,501" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" })
    local it = client.items["1"]
    check(it.winner == A and it.how == "reserve", "a lone unlocked wisher gets it outright")
    check(not R.Wished(client, A, 500) and R.Wished(client, A, 501), "winning a wished item uses only that one")
    act(HOST, { "UNDO", "1" })
    check(R.Wished(client, A, 500) and R.Wished(client, A, 501) and not client.locks[A], "undo puts the item back")
end

-- ---- asking everyone to check their wishlist ------------------------------
do
    fresh()
    check(act(A, { "ASKWISH" }) == nil, "W1: a raider cannot ask for wishlists")
    local ops = act(HOST, { "ASKWISH" })
    check(ops and ops[1][1] == "ASKWISH" and ops[1][3] == HOST, "W1: the host can, named in the op")
    check(client.wishAsk == ctx.now, "W1: the ask reaches the client")
    local _, why = act(HOST, { "ASKWISH" })
    check(why and why:find("less than a minute", 1, true), "W1: once a minute at most")
    ctx.now = ctx.now + R.WISH_ASK_GAP
    ctx.leadOrAssist = function(n)
        return n == B
    end
    check(act(B, { "ASKWISH" }), "W1: a group assistant can, a minute later")
    ctx.now, ctx.leadOrAssist = 1000, nil
    check(R.Apply(host, { "ASKWISH", "soon", HOST }) == nil, "W1: a bad time is refused on the wire")
    check(R.Apply(host, { "ASKWISH", 5, "nobody" }) == nil, "W1: so is a bad name")
    act(HOST, { "OFF", A, 1 })
    host.wishAsk = nil
    act(HOST, { "ADD", "item:19019" })
    local _, closed = act(A, { "ASKWISH" })
    check(closed and closed:find("closed", 1, true), "W1: not once wishlists are closed")
    local n = 0
    for _, op in ipairs(R.Snapshot(host)) do
        n = n + (op[1] == "ASKWISH" and 1 or 0)
    end
    check(n == 0, "W1: an ask is news, never part of a snapshot")
end

-- ---- shared reserves: regulars roll first, unlocked before regulars -------
do
    fresh()
    host.dry, client.dry = { [A] = true, [C] = true }, { [A] = true, [C] = true } -- A, C regulars
    act(A, { "RES", 19019 })
    act(B, { "RES", 19019 })
    act(C, { "RES", 19019 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:19019" })
    act(HOST, { "START", "1" })
    local _, note = act(HOST, { "CALL", "1" })
    local it = client.items["1"]
    check(it.restrict[A] and it.restrict[C] and not it.restrict[B], "regular reservers roll first")
    check(note == "Regulars who wished for it roll first.", "regulars-first wishlist announced")
    check(
        R.WhyNot(client, it, B, CLASS[B])
            == "You wished for it, but wishers without an item roll first (regulars before others).",
        "a newcomer reserver is told why"
    )
    check(R.WhyNot(client, it, HOST, CLASS[HOST]):find("It was on wishlists"), "a non-reserver keeps the old line")
    check(act(HOST, { "ROLLSEEN", B, 99, 1, 100 }) == nil, "newcomer reserver roll ignored")

    -- One regular and one newcomer: the regular gets it with no roll.
    fresh()
    host.dry, client.dry = { [A] = true }, { [A] = true }
    act(A, { "RES", 500 })
    act(B, { "RES", 500 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" })
    check(client.items["1"].winner == A and client.items["1"].how == "reserve", "lone regular reserver wins")

    -- A locked regular does not jump an unlocked newcomer.
    fresh()
    host.dry, client.dry = { [A] = true }, { [A] = true }
    act(A, { "RES", 500 })
    act(B, { "RES", 500 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 20, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "2" })
    act(HOST, { "CALL", "2" })
    check(client.items["2"].winner == B, "an unlocked newcomer reserver beats a locked regular")
end

-- ---- a free roll (open item) does not lock an off-spec winner -------------
do
    fresh()
    act(A, { "RES", 500 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "SPECS", "1", "MAGE.FIRE,MAGE.FROST" }) -- a mage item; A is a warrior
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" }) -- no mage wants it: opens to everyone
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 20, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].how == "open", "off-spec free roll recorded as open")
    check(not client.locks[A], "an off-spec free-roll win does not lock")
    check(R.Wished(client, A, 500), "a free-roll win keeps the wishlist")
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "2" })
    check(act(A, { "WANT", "2", 1 }), "after a free roll the player can still want a normal item")
end

-- ---- staying quiet on I want this does not buy a free first item ---------
do
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" }) -- B could want it but stays quiet: it opens
    check(client.items["1"].mode == "open", "nobody asked: open to everyone")
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", B, 70, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].how == "roll" and client.locks[B], "a quiet eligible player's open win counts and locks")
end

-- ---- officer limits and the officer log ----------------------------------
do
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    check(act(HOST, { "OPEN", "1" }) == nil, "cannot open an item an unlocked player wants")
    check(act(HOST, { "AWARD", "1", "Gone-Realm" }) == nil, "cannot give an item to someone not in the group")
    check(act(HOST, { "AWARD", "1", B }), "can give an item by hand to a group member")
    local e = client.log[#client.log]
    check(e and e.by == HOST and e.what == "award" and e.name == B and e.key == "1", "manual award is logged")
    act(HOST, { "LOCK", B, 0 })
    check(client.log[#client.log].what == "unlock", "unlock is logged")
end

-- ---- reserves close at the first item; absent players never win -----------
do
    fresh()
    act(A, { "RES", 500 })
    act(HOST, { "ADD", "item:7" })
    act(HOST, { "START", "1" }) -- first item up, still in the reserve phase
    check(act(B, { "RES", 500 }) == nil, "reserves close once the first item is up")
    check(act(A, { "RES", 0 }) == nil, "a reserve cannot be dropped once items are up")
    act(HOST, { "CANCEL", "1" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:500" })
    local saved = CLASS[A]
    CLASS[A] = nil -- A left the group
    act(HOST, { "START", "2" })
    check(client.items["2"].mode == "normal", "a reserver who left does not get reserve mode")
    act(HOST, { "CANCEL", "2" })
    CLASS[A] = saved
    act(HOST, { "ADD", "item:3" })
    act(HOST, { "START", "3" })
    act(A, { "WANT", "3", 1 })
    act(B, { "WANT", "3", 1 })
    act(HOST, { "CALL", "3" })
    act(HOST, { "ROLLSEEN", A, 99, 1, 100 })
    act(HOST, { "ROLLSEEN", B, 10, 1, 100 })
    CLASS[A] = nil -- A leaves mid-roll
    act(HOST, { "CLOSE", "3" })
    check(client.items["3"].winner == B, "a roller who left does not win")
    CLASS[A] = saved
    check(act(HOST, { "ROLLSEEN", B, -1, 1, 100 }) == nil, "a roll outside 1-100 is never recorded")
end

-- ---- players dry last raid roll first ------------------------------------
do
    fresh()
    ctx.dry = function()
        return { B }
    end
    act(HOST, { "PHASE", "live" })
    ctx.dry = nil
    check(client.dry[B], "dry list reaches clients at raid start")
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(B, { "WANT", "1", 1 })
    local _, note = act(HOST, { "CALL", "1" })
    check(note == "Regulars roll first.", "regulars first pass announced")
    check(act(HOST, { "ROLLSEEN", A, 99, 1, 100 }) == nil, "a non-dry player waits for the dry first pass")
    act(HOST, { "ROLLSEEN", B, 5, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == B and client.locks[B], "the dry player wins and is locked as normal")
end

-- ---- dry list from history; a loot slot is added once -------------------
do
    local history = {
        old = { started = 1, created = 1, specs = { [A] = "WARRIOR.ARMS" }, items = {} },
        last = {
            started = 2,
            created = 2,
            specs = { [A] = "WARRIOR.ARMS", [B] = "PALADIN.HOLY" },
            reserves = { [C] = 5 },
            items = {
                ["1"] = { state = "done", winner = A, how = "roll", wants = { [A] = true }, rolls = {} },
                ["2"] = { state = "done", winner = B, how = "open", wants = {}, rolls = { [B] = 3 } },
            },
        },
        now = { started = 3, created = 3, specs = {}, items = {} },
    }
    local function ten(t) -- pad a legacy raid to MIN_ATTEND wanters
        for i = 1, R.MIN_ATTEND do
            t.items["p" .. i] = { wants = { ["P" .. i .. "-Realm"] = true }, rolls = {} }
        end
        return t
    end
    ten(history.last)
    local dry = table.concat(R.RegularsFrom(history, "now"), ",")
    local function has(n)
        return dry:find(n, 1, true) ~= nil
    end
    check(not has(C) and has(A) and has(B), "legacy raid: present = wanted or rolled, winners too")
    check(#R.RegularsFrom({}, nil) == 0, "no history: nobody is a regular")
    fresh()
    act(HOST, { "PHASE", "live" })
    check(act(HOST, { "ADD", "item:1", "Creature-0-1-2-3-4-5:1" }), "a loot slot is added")
    check(act(HOST, { "ADD", "item:1", "Creature-0-1-2-3-4-5:1" }) == nil, "the same loot slot is not added twice")
    check(act(HOST, { "ADD", "item:1" }), "a hand-added copy still works")
end

-- ---- long lists split so every op fits one addon message -----------------
do
    fresh()
    local names = {}
    for i = 1, 9 do
        local n = "Reservername" .. string.char(64 + i) .. " Longsurnameabcd-Realmname"
        names[#names + 1] = n
        CLASS[n] = 1
        act(n, { "RES", 19019 })
    end
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:19019" })
    local ops = R.Intent(host, HOST, { "START", "1" }, ctx)
    local fits = true
    for _, op in ipairs(ops) do
        fits = fits and #R.EncodeOp(op) <= 250
    end
    check(fits and #ops > 10, "a long reserver list is split into ops that fit")
    act(HOST, { "START", "1" })
    local all = true
    for _, n in ipairs(names) do
        all = all and client.items["1"].restrict[n] == true
        CLASS[n] = nil
    end
    check(all, "every reserver reaches the client")
    check(not R.ValidName("A^B-Realm"), "a name with the op separator is refused")
end

-- ---- undo of a reserved item won by hand gives the reserve back ----------
do
    fresh()
    act(A, { "RES", 777 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:777" })
    act(HOST, { "AWARD", "1", A }) -- given by hand, not via reserve mode
    check(not R.Wished(client, A, 777), "winning the wished item uses it")
    act(HOST, { "UNDO", "1" })
    check(R.Wished(client, A, 777), "undo gives the wish back whatever way it was won")
    act(HOST, { "PHASE", "ended" })
    act(HOST, { "PHASE", "live" })
    check(client.ended == nil, "a reopened raid is not marked ended")
end

-- ---- worn gear rides along with a want -----------------------------------
do
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1, "item:900,item:901" })
    check(client.items["1"].worn[A] == "item:900,item:901", "worn gear reaches clients")
    act(B, { "WANT", "1", 1, "item:1|Hbad,item:2" })
    check(client.items["1"].wants[B] and not client.items["1"].worn[B], "bad worn value dropped, want kept")
    act(A, { "WANT", "1", 0 })
    check(not client.items["1"].worn[A], "taking a want back clears the worn gear")
    check(not R.ValidWorn("item:1,item:2,item:3"), "at most two worn items")
    check(not R.ValidWorn(string.rep("item:1", 30)), "worn value is length capped")
    -- Worn gear is advice for a live roll: a finished item drops it, on
    -- every copy, so saved history and snapshots never carry it.
    act(A, { "WANT", "1", 1, "item:900" })
    act(HOST, { "AWARD", "1", A })
    check(host.items["1"].worn == nil and client.items["1"].worn == nil, "a won item drops the worn gear")
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "2" })
    act(B, { "WANT", "2", 1, "item:902" })
    act(HOST, { "CANCEL", "2" })
    check(client.items["2"].worn == nil, "a removed item drops the worn gear")
    check(client.items["2"].wants[B], "removing an item keeps who wanted it")
end

-- ---- comma lists -----------------------------------------------------------
do
    local set = R.CSVToSet("Ann-Realm,junk,Bob-Realm")
    check(set["Ann-Realm"] and set["Bob-Realm"] and not set.junk, "name list drops junk")
    local specs = R.CSVToSpecs("ROGUE.COMBAT,Ann-Realm")
    check(specs["ROGUE.COMBAT"] and not specs["Ann-Realm"], "spec list checks specs, not names")
    check(R.CSVToSet("junk") == nil and R.CSVToSpecs("") == nil, "nothing valid: nil")
    check(R.CLASS_ID.ROGUE == 4 and R.CLASS_ID.DRUID == 11, "class token -> classID")
end

-- ---- lockout, open-to-all, unlock -----------------------------------------
do
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    check(client.items["1"].state == "rolling", "call with a want starts rolling")
    check(act(HOST, { "ROLLSEEN", A, 30, 1, 50 }) == nil, "a /roll 50 does not count")
    act(HOST, { "ROLLSEEN", A, 30, 1, 100 })
    check(act(HOST, { "ROLLSEEN", A, 90, 1, 100 }) == nil, "second roll from the same player ignored")
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == A and client.locks[A], "winner locked")

    act(HOST, { "START", "2" })
    check(act(A, { "WANT", "2", 1 }) == nil, "locked player cannot want a normal item")
    local _, note = act(HOST, { "CALL", "2" })
    local it = client.items["2"]
    check(it.state == "interest" and it.mode == "open", "no unlocked wants: item opens to all")
    check(note:find("open to everyone"), "opening is announced")
    check(act(A, { "WANT", "2", 1 }), "locked player can want an open item")
    act(HOST, { "CALL", "2" })
    act(HOST, { "ROLLSEEN", A, 10, 1, 100 })
    act(HOST, { "CLOSE", "2" })
    check(client.items["2"].how == "open", "open win recorded as open")

    act(HOST, { "LOCK", A, 0 })
    check(not client.locks[A], "officer unlock clears the lock")
    act(HOST, { "OFF", B, 1 })
    check(act(B, { "ADD", "item:3" }), "officer can add items")
end

-- ---- class restriction and ties --------------------------------------------
do
    fresh()
    -- The item's "Classes:" line, read by the host on ADD.
    ctx.describe = function()
        return R.ClassBit(8), ""
    end
    act(HOST, { "ADD", "item:5" })
    ctx.describe = nil
    act(HOST, { "START", "1" })
    check(client.items["1"].classMask == R.ClassBit(8), "class mask survives START")
    check(act(A, { "WANT", "1", 1 }) == nil, "wrong class cannot want")
    check(act(C, { "WANT", "1", 1 }), "right class can want")
    act(HOST, { "CALL", "1" })
    check(act(HOST, { "ROLLSEEN", B, 70, 1, 100 }) == nil, "wrong class roll ignored")
    act(HOST, { "OPEN", "1" })
    act(HOST, { "ROLLSEEN", C, 70, 1, 100 })
    check(act(HOST, { "ROLLSEEN", B, 70, 1, 100 }) == nil, "open keeps the class restriction")
    CLASS[A] = 8
    act(HOST, { "ROLLSEEN", A, 70, 1, 100 })
    local _, note = act(HOST, { "CLOSE", "1" })
    local it = client.items["1"]
    check(it.state == "rolling" and it.restrict[A] and it.restrict[C] and not it.rolls[A], "tie: tied players reroll")
    check(note:find("Tie"), "tie announced")
    act(HOST, { "ROLLSEEN", A, 5, 1, 100 })
    act(HOST, { "ROLLSEEN", C, 6, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == C, "reroll decides the tie")
    CLASS[A] = 1
end

-- ---- a lower roll never wins a tie re-roll ---------------------------------
do
    fresh()
    act(HOST, { "ADD", "item:5" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 90, 1, 100 })
    act(HOST, { "ROLLSEEN", B, 90, 1, 100 })
    act(HOST, { "ROLLSEEN", C, 50, 1, 100 })
    act(HOST, { "CLOSE", "1" }) -- tie A/B
    check(act(HOST, { "CLOSE", "1" }) == nil, "closing straight after a tie awards nobody")
    act(HOST, { "ROLLSEEN", A, 20, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == A, "tied player beats the earlier lower roll")
end

-- ---- specs: only suited specs roll, locked at raid start, undo a win ------
do
    fresh()
    local H, R2 = "Hunt-Realm", "Rog-Realm"
    CLASS[H], CLASS[R2] = 3, 4
    check(act(H, { "SPEC", "HUNTER.MM" }), "spec reported before start")
    act(R2, { "SPEC", "ROGUE.COMBAT" })
    act(HOST, { "PHASE", "live" })
    check(act(H, { "SPEC", "HUNTER.SV" }) == nil, "spec locked once the raid starts")
    check(act(HOST, { "SETSPEC", H, "HUNTER.SV" }), "officer can change a locked spec")
    check(client.specs[H] == "HUNTER.SV", "officer change reaches clients")
    -- A rogue leather item: the host's describe() says rogues and cats.
    ctx.describe = function()
        return 0, "DRUID.CAT,ROGUE.COMBAT,ROGUE.SUB"
    end
    act(HOST, { "ADD", "item:7000" })
    ctx.describe = nil
    check(client.items["1"].specs["ROGUE.COMBAT"], "suited specs travel with ADD")
    act(HOST, { "START", "1" })
    check(client.items["1"].specs and client.items["1"].specs["DRUID.CAT"], "specs survive START")
    check(act(H, { "WANT", "1", 1 }) == nil, "hunter cannot want a rogue item")
    check(act(R2, { "WANT", "1", 1 }), "rogue can")
    local NoAddon = "Plain-Realm"
    CLASS[NoAddon] = 4
    act(HOST, { "CALL", "1" })
    check(act(HOST, { "ROLLSEEN", H, 99, 1, 100 }) == nil, "hunter roll ignored")
    check(act(HOST, { "ROLLSEEN", NoAddon, 10, 1, 100 }), "rogue without the addon: class check only")
    act(HOST, { "ROLLSEEN", R2, 50, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == R2, "suited spec wins")
    -- Given by mistake: take it back.
    local _, note = act(HOST, { "UNDO", "1" })
    local it = client.items["1"]
    check(it.state == "pending" and not it.winner and not client.locks[R2], "undo: item waits again, winner unlocked")
    check(note:find("taken back"), "undo announced")
    check(it.specs and it.specs["ROGUE.COMBAT"], "undo keeps the suited specs")
    -- Nobody suited wants it: it opens to everyone, hunter included.
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" })
    check(client.items["1"].mode == "open", "no suited wants: open to everyone")
    check(act(H, { "WANT", "1", 1 }), "hunter can want it once open")
    -- Officer clears the spec limit on another item.
    act(HOST, { "ADD", "item:7001" })
    act(HOST, { "SPECS", "2", "ROGUE.COMBAT" })
    check(client.items["2"].specs["ROGUE.COMBAT"] and not client.items["2"].specs["DRUID.CAT"], "officer sets specs")
    act(HOST, { "SPECS", "2", "" })
    check(client.items["2"].specs == nil, "officer clears specs")
    check(act(H, { "UNDO", "2" }) == nil, "only officers undo")
end

-- ---- one active item at a time ---------------------------------------------
do
    fresh()
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "1" })
    check(act(HOST, { "START", "2" }) == nil, "cannot start a second item while one is open")
    act(HOST, { "CANCEL", "1" })
    check(client.active == nil, "cancel clears the active item")
    check(act(HOST, { "START", "2" }), "next item starts after cancel")
end

-- ---- snapshot replay rebuilds the same state ------------------------------
do
    local function same(a, b, path)
        if type(a) ~= type(b) then
            return false, path
        end
        if type(a) ~= "table" then
            return a == b, path
        end
        for k, v in pairs(a) do
            local ok, p = same(v, b[k], path .. "." .. tostring(k))
            if not ok then
                return false, p
            end
        end
        for k in pairs(b) do
            if a[k] == nil then
                return false, path .. "." .. tostring(k)
            end
        end
        return true
    end

    fresh()
    act(A, { "RES", 9 })
    act(A, { "SPEC", "WARRIOR.ARMS" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "OFF", B, 1 })
    for i = 1, 4 do
        act(HOST, { "ADD", "item:" .. i })
    end
    act(HOST, { "SPECS", "3", "WARRIOR.ARMS,ROGUE.COMBAT" })
    act(HOST, { "START", "4" }) -- active item sits BEFORE finished ones in replay order? No: after.
    act(C, { "WANT", "4", 1 })
    act(HOST, { "CALL", "4" })
    act(HOST, { "ROLLSEEN", C, 33, 1, 100 })
    act(HOST, { "CLOSE", "4" })
    act(HOST, { "DELIV", "4" }) -- the snapshot must carry delivered too
    act(HOST, { "START", "1" })
    act(B, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", B, 50, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    act(HOST, { "LOCK", B, 0 }) -- unlocked after winning
    act(HOST, { "START", "3" })
    act(HOST, { "CANCEL", "3" })
    -- Item 2 goes live last but sits before finished items 3 and 4 in
    -- replay order, so their AWARD/CANCEL would clear `active` without
    -- the re-assert at the end of Snapshot.
    act(HOST, { "START", "2" })
    act(A, { "WANT", "2", 1 })
    act(HOST, { "CALL", "2" })
    act(HOST, { "ROLLSEEN", A, 12, 1, 100 })

    local rebuilt
    local enc = {}
    for _, op in ipairs(R.Snapshot(host)) do
        enc[#enc + 1] = R.EncodeOp(op)
    end
    for _, msg in ipairs(R.Pack(enc, 250)) do
        for _, op in ipairs(R.Decode(msg)) do
            rebuilt = assert(R.Apply(rebuilt, op))
        end
    end
    local ok, where = same(host, rebuilt, "S")
    check(ok, "snapshot replay matches the host (differs at " .. tostring(where) .. ")")
    check(not rebuilt.locks[B], "snapshot keeps an unlock made after a win")
    check(rebuilt.active == "2", "snapshot keeps the active item")
    ok, where = same(host, client, "S")
    check(ok, "client copy matches the host after live ops (differs at " .. tostring(where) .. ")")
end

-- ---- hostile wire input --------------------------------------------------
do
    fresh()
    -- A spec key must be the sender's own class.
    check(act(C, { "SPEC", "WARRIOR.PROT" }) == nil, "mage cannot report a warrior spec")
    check(act(C, { "SPEC", "MAGE.FIRE" }), "mage can report a mage spec")
    check(act(HOST, { "SETSPEC", C, "WARRIOR.PROT" }) == nil, "officer cannot set a spec of another class")
    -- Numbers: no inf, NaN, fractions or out-of-range ids.
    check(act(A, { "RES", "1e999" }) == nil, "reserve id inf refused")
    check(act(A, { "RES", "1.5" }) == nil, "reserve id fraction refused")
    check(act(A, { "RES", 19019 }), "reserve id accepted")
    local S = R.Apply(nil, { "NEW", "Host-Realm-2", HOST, "Raid", 1 })
    check(R.Apply(S, { "ADD", "1e999", "item:19019" }) == nil, "ADD key inf refused")
    check(R.Apply(S, { "ADD", "07", "item:19019" }) == nil, "ADD key must be canonical")
    check(R.Apply(S, { "ADD", "77", "item:19019" }), "ADD key accepted")
    check(R.Apply(S, { "ROLL", "77", A, "0/0" }) == nil, "roll NaN refused")
    check(R.Apply(S, { "ROLL", "77", A, "50.5" }) == nil, "roll fraction refused")
    check(R.Apply(S, { "ITEM", "77", "done", "normal", "0", "", "" }) == nil, "ITEM done without winner refused")
    check(R.Apply(S, { "ITEM", "77", "rolling", "normal", "1e999", "", "" }) == nil, "class mask inf refused")
    -- A /roll from someone outside the group never counts, even on an open item.
    act(HOST, { "ADD", "item:19999" })
    local key = host.order[#host.order]
    act(HOST, { "START", key })
    act(HOST, { "OPEN", key })
    act(HOST, { "CALL", key })
    check(host.items[key].state == "rolling", "outsider fixture: item is rolling")
    check(act(HOST, { "ROLLSEEN", "Stranger-Realm", 99, 1, 100 }) == nil, "outsider roll refused")
    check(act(HOST, { "ROLLSEEN", A, 50, 1, 100 }), "group member roll counts")
    -- Names: no UI escapes or CSV commas.
    check(not R.ValidName("|Hx|h-Realm"), "name with | refused")
    check(not R.ValidName("A,B-Realm"), "name with , refused")
    check(R.ValidName("Serv Aszune-Realm"), "surname name still valid")
end

-- Versions, player stats and the history text.
do
    check(R.VersionNewer("v0.4.0", "v0.3.9"), "minor beats patch")
    check(R.VersionNewer("v1.0.0", "v0.9.9"), "major beats minor")
    check(R.VersionNewer("v0.3.10", "v0.3.9"), "versions compare as numbers, not text")
    check(not R.VersionNewer("v0.3.0", "v0.3.0"), "same version is not newer")
    check(not R.VersionNewer("dev", "v0.3.0"), "a dev copy is never newer")
    check(not R.VersionNewer("v9.9.9|r", "v0.3.0"), "junk version is never newer")
    check(R.ValidVersion("v0.3.0") and not R.ValidVersion(("1."):rep(20)), "version validation")
    check(R.VersionState(nil, "0.7.0") == nil, "never heard from: no state")
    check(R.VersionState("?", "0.7.0") == "unknown", "heard without a version: has the addon")
    check(R.VersionState("0.7.0", "dev") == "unknown", "our own dev copy compares with nothing")
    check(R.VersionState("0.6.1", "0.7.0") == "older", "older version")
    check(R.VersionState("0.7.1", "0.7.0") == "newer", "newer version")
    check(R.VersionState("v0.7.0", "0.7.0") == "same", "same version")

    local function raid(created, started, items, specs)
        local order = {}
        for k in pairs(items) do
            order[#order + 1] = k
        end
        table.sort(order)
        return { created = created, started = started, items = items, order = order, specs = specs or {}, title = "MC" }
    end
    local history = {
        r1 = raid(100, 101, {
            a = {
                itemString = "item:1",
                state = "done",
                winner = A,
                how = "roll",
                rolls = { [A] = 87, [B] = 12 },
                delivered = 150,
            },
            b = { itemString = "item:2", state = "done", winner = B, how = "open", rolls = { [B] = 50 } },
            c = { itemString = "item:3", state = "cancelled", winner = B },
        }, { [C] = "MAGE.FIRE" }),
        r2 = raid(200, 201, {
            a = { itemString = "item:4", state = "done", winner = A, how = "manual" },
        }),
        r3 = raid(300, nil, { a = { itemString = "item:5", state = "done", winner = C, how = "roll" } }),
    }
    local st = R.PlayerStats(history)
    check(st[A].raids == 2 and st[A].won == 2 and st[A].last == 200, "stats: wins and raids for a winner")
    check(st[B].won == 0 and st[B].free == 1, "stats: free roll counted apart")
    check(st[C].raids == 1 and st[C].won == 0, "stats: a raid that never started does not count")

    local text = R.HistoryText(history.r1, "9 Oct", function(s)
        return "Item " .. s:match("%d+")
    end, function(n)
        return (n:gsub("%-.*", ""))
    end)
    check(text:find("^%*%*MC%*%* %- 9 Oct\n"), "history text: title (bold in Discord) and date first")
    check(text:find("%[Item 1%] %- Ann %(roll 87%)\n"), "history text: roll winner with roll, delivery left out")
    check(text:find("%[Item 2%] %- Bob %(free roll 50%)"), "history text: free roll")
    check(not text:find("Item 3"), "history text: removed items left out")
    check(R.HistoryText(raid(1, 1, {}), "x", tostring, tostring):find("No items given"), "history text: empty raid")
end

-- Delivered: a won item reached its winner.
do
    fresh()
    act(HOST, { "OFF", B, 1 })
    act(HOST, { "ADD", "item:19019" })
    local key = host.order[#host.order]
    check(act(HOST, { "DELIV", key }) == nil, "an item nobody won can't be delivered")
    act(HOST, { "AWARD", key, A })
    check(host.items[key].state == "done", "delivered fixture: item won")
    check(act(A, { "DELIV", key }) == nil, "a raider can't mark delivered")
    check(act(B, { "DELIV", key }), "an officer marks a won item delivered")
    check(host.items[key].delivered == ctx.now and client.items[key].delivered == ctx.now, "delivered reaches clients")
    check(act(HOST, { "DELIV", key }) == nil, "delivered only once")
    check(R.Apply(host, { "DELIV", key, "x" }) == nil, "DELIV with a bad time refused")
    act(HOST, { "UNDO", key })
    check(host.items[key].delivered == nil, "undo clears delivered")
    check(R.Apply(host, { "DELIV", key, 5 }) == nil, "a DELIV op for an item not won is refused")
end

-- Who may start a session on our copy (Rules.AcceptNew).
do
    local LEAD, ASSIST = "Lead-Realm", "Asst-Realm"
    local nctx = {
        now = 100000,
        isLead = function(n)
            return n == LEAD
        end,
        isLeadOrAssist = function(n)
            return n == LEAD or n == ASSIST
        end,
        recent = {},
    }
    local function new(who, t)
        return { "NEW", who .. "-" .. t, who, "x", tostring(t) }
    end
    check(R.AcceptNew(nil, new(ASSIST, 100000), ASSIST, nctx), "an assistant may start a session")
    check(not R.AcceptNew(nil, new(B, 100000), B, nctx), "a plain raider may not")
    check(not R.AcceptNew(nil, new(ASSIST, 100000), LEAD, nctx), "only in your own name")
    check(not R.AcceptNew(nil, new(LEAD, 4000000000), LEAD, nctx), "a start time from the future is refused")
    nctx.now = 1000000
    check(R.AcceptNew(nil, new(LEAD, nctx.now - R.NEW_PAST + 60), LEAD, nctx), "a reserve session days old still syncs")
    check(not R.AcceptNew(nil, new(LEAD, nctx.now - R.NEW_PAST - 60), LEAD, nctx), "older than that is refused")
    nctx.now = 100000
    check(not R.AcceptNew(nil, new(LEAD, "1e9"), LEAD, nctx), "a non-integer time is refused")
    local running = R.Apply(nil, new(ASSIST, 99000))
    check(running.created == 99000, "NEW keeps its start time")
    check(not R.AcceptNew(running, new(B, 100000), B, nctx), "a raider cannot take over")
    check(R.AcceptNew(running, new(ASSIST, 99000), ASSIST, nctx), "the host may resend its session")
    running.phase = "ended"
    check(not R.AcceptNew(running, new(ASSIST, 99000), ASSIST, nctx), "an ended raid cannot be resent and wiped")
    local burst = { now = 100000, isLead = nctx.isLead, isLeadOrAssist = nctx.isLeadOrAssist, recent = {} }
    local ok = 0
    for i = 1, 10 do
        if R.AcceptNew(nil, new(LEAD, 100000 - i), LEAD, burst) then
            ok = ok + 1
        end
    end
    check(ok == R.NEW_BURST, "a flood of new sessions is cut off")
    burst.now = burst.now + R.NEW_WINDOW + 1
    check(R.AcceptNew(nil, new(LEAD, burst.now), LEAD, burst), "and allowed again later")
    check(R.Apply(nil, { "NEW", "X-R-9", "X-R", "", "1e999" }).created == 0, "NEW never stores an absurd time")
    nctx.known = function(id)
        return id == ASSIST .. "-99000"
    end
    check(not R.AcceptNew(nil, new(ASSIST, 99000), ASSIST, nctx), "an old raid's id cannot replace its history")
    running.phase = "live"
    check(R.AcceptNew(running, new(ASSIST, 99000), ASSIST, nctx), "the running raid's own resend still passes")
    nctx.known = nil
end

do -- item ids stay in range
    check(R.ValidItemString("item:19019"), "a real item id passes")
    check(not R.ValidItemString("item:99999999999999999999"), "a huge item id is refused")
    fresh()
    check(act(HOST, { "ADD", "item:99999999999999999999" }) == nil, "ADD refuses a huge item id")
end

do -- audit: the log shows phases, closes and deliveries (not to old copies)
    fresh()
    act(HOST, { "OFF", A, 1 })
    act(HOST, { "PHASE", "live" })
    check(client.log[#client.log].what == "live", "starting the raid is logged")
    act(HOST, { "ADD", "item:1" })
    act(A, { "START", "1" })
    act(B, { "WANT", "1", 1 })
    act(A, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", B, 50, 1, 100 })
    act(A, { "CLOSE", "1" })
    local e = client.log[#client.log]
    check(e.what == "close" and e.by == A and e.name == B, "an officer closing a roll is logged")
    act(A, { "DELIV", "1" })
    check(client.log[#client.log].what == "deliv", "marking a win delivered is logged")
    act(HOST, { "PHASE", "ended" })
    check(client.log[#client.log].what == "ended", "ending the raid is logged")
    -- v0.6.1 refuses these kinds as "bad LOG" and would resync for ever, so
    -- they travel as LOG2, an op it does not know (no resync).
    local kinds = {}
    for _, op in ipairs(R.Snapshot(host)) do
        if op[1] == "LOG" or op[1] == "LOG2" then
            kinds[op[4]] = op[1]
        end
    end
    check(kinds.close == "LOG2" and kinds.live == "LOG2" and kinds.officer == "LOG", "new log kinds go as LOG2")
    check(R.Apply(host, { "LOG", 1000, HOST, "close", "", "" }) == nil, "and only as LOG2")
    local _, why = R.Apply(host, { "LOG", 1000, HOST, "someday", "", "" })
    check(why == "unknown op", "an unknown log kind reads as a newer host, not a missed op")
    _, why = R.Apply(host, { "SOMEDAY", "Ann-R", 1 })
    check(why == "unknown op", "an unknown op kind reads as a newer host, not a missed op")
    _, why = R.Apply(host, { "WANT", "999", "Ann-R", 1 })
    check(why == "no item", "a known item op for a missing item still asks for a resync")
end

do -- name sets are capped
    fresh()
    for i = 1, R.MAX_NAMES do
        host = assert(R.Apply(host, { "SPEC", "P" .. i .. "-Realm", "WARRIOR.ARMS" }))
    end
    check(R.Apply(host, { "SPEC", "Extra-Realm", "WARRIOR.ARMS" }) == nil, "no new name past the cap")
    check(R.Apply(host, { "SPEC", "P1-Realm", "WARRIOR.FURY" }) ~= nil, "an existing name can still change")
end

do -- an item called the moment it goes up cannot jump to "open to everyone"
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    local upAt = ctx.now
    ctx.since = function()
        return upAt
    end
    check(act(HOST, { "CALL", "1" }) == nil, "no open before raiders could ask")
    ctx.now = ctx.now + R.INTEREST_MIN
    check(act(HOST, { "CALL", "1" }) and client.items["1"].mode == "open", "after a few seconds it opens")
    check(client.log[#client.log].what == "open", "and the opening is logged")
    act(HOST, { "CANCEL", "1" })
    act(HOST, { "ADD", "item:2" })
    upAt = ctx.now
    check(act(HOST, { "START", "2" }) and client.items["2"].state == "interest", "the next item goes up")
    check(act(HOST, { "OPEN", "2" }) == nil, "an officer's Open waits the same few seconds")
    ctx.since, ctx.now = nil, 1000
end

do -- specs lock once items are up
    local M1 = "Mag-Realm"
    CLASS[M1] = 8
    fresh()
    act(M1, { "SPEC", "MAGE.FROST" })
    act(HOST, { "ADD", "item:1" })
    check(act(M1, { "SPEC", "MAGE.FIRE" }) == nil, "no spec swap once drops are up, even before Start raid")
end

do -- an officer cannot open a reserved item while its reserver is here
    fresh()
    act(B, { "RES", 19019 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:19019" })
    act(HOST, { "START", "1" })
    check(client.items["1"].mode == "reserve", "reserve fixture: item is reserved")
    check(act(HOST, { "OPEN", "1" }) == nil, "no Open while the reserver is here")
    local upAt = ctx.now
    ctx.since = function()
        return upAt
    end
    local saved = CLASS[B]
    CLASS[B] = nil -- the reserver left
    check(act(HOST, { "OPEN", "1" }) == nil, "and none in the first seconds once they left")
    CLASS[B], ctx.since = saved, nil
end

-- ---- audit fixes (2026-10-26) ----------------------------------------------
do -- reserves close once a drop is on the list, unchanged reserves send nothing
    fresh()
    check(#act(A, { "RES", 19019 }) == 1 and #act(A, { "RES", 19019 }) == 0, "an unchanged reserve sends nothing")
    act(HOST, { "ADD", "item:18814" })
    check(act(B, { "RES", 18814 }) == nil, "no reserve after a drop is added")
end

do -- an item ID the game does not know is refused, for a reserve and an add
    fresh()
    ctx.itemKnown = function(id)
        return id ~= 295132
    end
    local ok, why = act(A, { "RES", 295132 })
    check(ok == nil and why == "No item has that ID.", "no reserve on a made-up item ID")
    check(act(A, { "RES", 19019 }), "a real one is fine")
    check(act(A, { "RES", 0 }), "and clearing needs no item")
    check(act(HOST, { "ADD", "item:295132" }) == nil, "no add of a made-up item ID")
    ctx.itemKnown = nil
end

do -- a reserve must suit the class and loot spec when the host knows the item
    fresh()
    ctx.describe = function(s)
        return s == "item:5" and R.ClassBit(8) or 0, s == "item:6" and "WARRIOR.PROTECTION" or ""
    end
    check(act(A, { "RES", 5 }) == nil, "warrior cannot reserve mage-only gear")
    check(act(C, { "RES", 5 }), "mage can")
    act(A, { "SPEC", "WARRIOR.FURY" })
    check(act(A, { "RES", 6 }) == nil, "fury warrior cannot reserve a tank-only item")
    check(act(B, { "RES", 7 }), "an unknown item fits anyone")
    ctx.describe = nil
end

do -- a late first spec counts only before asking for anything
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    check(act(A, { "SPEC", "WARRIOR.ARMS" }) == nil, "no first spec after a want")
    local _, why = act(B, { "SPEC", "PALADIN.HOLY" })
    check(why == "Wait until this item is done.", "no first spec while an item is up (picked to fit it)")
    act(HOST, { "CANCEL", "1" })
    check(act(B, { "SPEC", "PALADIN.HOLY" }), "first spec between items counts")
end

do -- roll-first players who never roll do not hold the item up; ties still wait
    fresh()
    host.dry, client.dry = { [A] = true }, { [A] = true }
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(B, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    check(client.items["1"].restrict[A] and not client.items["1"].restrict[B], "roll-first only")
    check(act(HOST, { "CLOSE", "1" }) and client.items["1"].restrict == nil, "silent roll-first opens to all")
    act(HOST, { "ROLLSEEN", B, 50, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == B, "then the others' rolls count")
end

do -- officers: closing a roll you won is logged; delivered wins need the host to undo
    fresh()
    act(HOST, { "OFF", A, 1 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(A, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(A, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 3, 1, 100 })
    local n = #client.log
    act(A, { "CLOSE", "1" })
    check(#client.log == n + 1 and client.log[#client.log].name == A, "self-won close is logged")
    act(HOST, { "DELIV", "1" })
    check(act(A, { "UNDO", "1" }) == nil, "officer cannot undo a delivered win")
    check(act(HOST, { "UNDO", "1" }), "the host can")
end

do -- the log keeps the newest entries; absurd times are refused
    fresh()
    for i = 1, R.MAX_LOG + 5 do
        R.Apply(host, { "LOG", i, HOST, "lock", A, "" })
    end
    check(#host.log == R.MAX_LOG and host.log[#host.log].t == R.MAX_LOG + 5, "log drops the oldest")
    R.Apply(host, { "PHASE", "live", "1e999" })
    check(host.started == 0, "PHASE never stores an absurd time")
end

do -- an age-ended session is still taken from its host; stale needs idle time
    local S = R.NewSession("H-R-1", "H-R", "", 1)
    S.phase, S.autoEnded = "ended", true
    local nctx = {
        now = 100,
        recent = {},
        isLead = function()
            return false
        end,
        isLeadOrAssist = function()
            return false
        end,
    }
    local resend = { "NEW", "H-R-1", "H-R", "", "1" }
    check(not R.AcceptNew(S, resend, "H-R", nctx), "auto-ended: not from a former host with no rank")
    nctx.isLeadOrAssist = function()
        return true
    end
    check(R.AcceptNew(S, resend, "H-R", nctx), "auto-ended: host snapshot taken")
    S.items["1"] = { state = "done", winner = "A-R" }
    check(not R.AcceptNew(S, resend, "H-R", nctx), "auto-ended: a raid with a win is never replaced")
    S.items["1"] = nil
    S.autoEnded = nil
    check(not R.AcceptNew(S, { "NEW", "H-R-1", "H-R", "", "1" }, "H-R", nctx), "really ended: refused")
    local live = R.NewSession("H-R-2", "H-R", "", 0)
    check(not R.IsStale(live, 24 * 3600), "a day-old reserve session is not stale")
    live.phase, live.started = "live", 0
    live.log = { { t = R.STALE_LIVE } }
    check(not R.IsStale(live, R.STALE_LIVE + 10), "recent officer action keeps it open")
    check(R.IsStale(live, 2 * R.STALE_LIVE + 10), "idle long enough: stale")
end

do -- untrusted raids never decide who rolls first
    local H = {
        real = {
            started = 1,
            created = 1,
            items = { ["1"] = { wants = { [A] = true }, rolls = {} } },
            specs = { [C] = "x" },
        },
        fake = {
            started = 1,
            created = 9,
            untrusted = true,
            items = { ["1"] = { wants = { [B] = true }, rolls = {} } },
        },
    }
    for i = 1, R.MIN_ATTEND do
        H.real.items["p" .. i] = { wants = { ["P" .. i .. "-Realm"] = true }, rolls = {} }
        H.fake.items["p" .. i] = { wants = { ["F" .. i .. "-Realm"] = true }, rolls = {} }
    end
    local dry = "," .. table.concat(R.RegularsFrom(H), ",") .. ","
    local function has(n)
        return dry:find("," .. n .. ",", 1, true) ~= nil
    end
    check(has(A) and not has(B) and not has(C), "regulars skip an untrusted raid and spec-only names")
end

do -- a reserve pays out only if the item still suits the reserver's loot spec
    fresh()
    act(A, { "RES", 9 })
    act(A, { "SPEC", "WARRIOR.FURY" })
    act(HOST, { "ADD", "item:9" })
    act(HOST, { "SPECS", "1", "WARRIOR.PROTECTION" })
    act(HOST, { "START", "1" })
    check(client.items["1"].mode == "normal", "respecced reserver does not win outright")
end

do -- roll-first from attendance (rec.att, local only); small parties never count
    local att = {}
    for i = 1, R.MIN_ATTEND - 1 do
        att["P" .. i .. "-Realm"] = true
    end
    att[A] = true
    local H = {
        real = {
            started = 1,
            created = 1,
            att = att,
            reserves = { [C] = 5 }, -- reserved, then left before the raid: not in att
            items = { ["1"] = { state = "done", winner = A, how = "roll", wants = { [B] = true }, rolls = {} } },
        },
    }
    local dry = R.RegularsFrom(H)
    check(#dry == R.MIN_ATTEND and dry[1] == A, "att: everyone seen in the group, winners too")
    local inAtt = {}
    for _, n in ipairs(dry) do
        inAtt[n] = true
    end
    check(not inAtt[B] and not inAtt[C], "att: a want or reserve from someone not in the group counts for nothing")
    H.party = { started = R.NIGHT + 9, created = R.NIGHT + 9, att = { [B] = true, [C] = true }, items = {} }
    check(#R.RegularsFrom(H) == R.MIN_ATTEND, "att: a newer raid under MIN_ATTEND players is skipped")
    local S = R.Apply(nil, { "NEW", "Host-Realm-5", HOST, "x", 5 })
    S.att = att
    local found = false
    for _, op in ipairs(R.Snapshot(S)) do
        for _, v in ipairs(op) do
            found = found or v == A
        end
    end
    check(not found, "att is never sent in a snapshot")
end

do -- out of a raid group, a NEW from someone else never replaces a running raid we host
    local LEAD = "Lead-Realm"
    local mine = R.Apply(nil, { "NEW", HOST .. "-1", HOST, "x", 1 })
    local nctx = {
        now = 100,
        me = HOST,
        isLead = function(n)
            return n == LEAD
        end,
        isLeadOrAssist = function(n)
            return n == LEAD
        end,
        recent = {},
    }
    local op = { "NEW", LEAD .. "-100", LEAD, "x", "100" }
    check(not R.AcceptNew(mine, op, LEAD, nctx), "our running raid is not taken over from a party")
    nctx.inRaid = true
    check(R.AcceptNew(mine, op, LEAD, nctx), "in a raid group the leader takes over, as everyone else accepts it")
    nctx.inRaid = nil
    nctx.me = "Other-Realm"
    check(R.AcceptNew(mine, op, LEAD, nctx), "a leader may take over someone else's raid")
    nctx.me = HOST
    mine.phase = "ended"
    check(R.AcceptNew(mine, op, LEAD, nctx), "once ours ended, a new raid may start")
end

do -- no loot spec on record: no asking for spec gear
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "SPECS", "1", "WARRIOR.FURY" })
    act(HOST, { "START", "1" })
    local ok, why = act(A, { "WANT", "1", 1 })
    check(not ok and why == "Pick your loot spec first.", "want refused without a spec")
    check(act(A, { "SPEC", "WARRIOR.FURY" }) == nil, "no first spec while the item is up")
    act(HOST, { "SETSPEC", A, "WARRIOR.FURY" }) -- an officer can
    check(act(A, { "WANT", "1", 1 }), "want allowed once the spec is set")
    local last = client.log and client.log[#client.log]
    check(last and last.what == "spec", "SETSPEC is logged")
    check(#act(HOST, { "SETSPEC", A, "WARRIOR.FURY" }) == 0, "an unchanged SETSPEC sends nothing")
    check(#act(HOST, { "SPECS", "1", "WARRIOR.FURY" }) == 0, "an unchanged SPECS sends nothing")
    check(act(HOST, { "SPECS", "1", "WARRIOR.ARMS" }) and client.log[#client.log].what == "specs", "SPECS is logged")
    check(act(HOST, { "OFF", B, 1 }) and client.log[#client.log].what == "officer", "host OFF is logged")
end

do -- the log keeps awards and take-backs when trimmed, and stays bounded
    fresh()
    R.Apply(host, { "LOG", 1, HOST, "award", A, "1" })
    for i = 2, R.MAX_LOG + 5 do
        R.Apply(host, { "LOG", i, HOST, "lock", A, "" })
    end
    check(#host.log == R.MAX_LOG and host.log[1].what == "award", "log trim keeps the oldest award")
    fresh()
    R.Apply(host, { "LOG2", 1, HOST, "close", A, "1" })
    R.Apply(host, { "LOG", 2, HOST, "open", nil, "1" })
    for i = 3, R.MAX_LOG + 50 do
        R.Apply(host, { "LOG", i, HOST, i % 2 == 0 and "lock" or "unlock", A, "" })
    end
    check(host.log[1].what == "close" and host.log[2].what == "open", "a lock flood cannot push out opens and closes")
    for i = 1, R.MAX_LOG + 5 do
        R.Apply(host, { "LOG", 1000 + i, HOST, "undo", A, "1" })
    end
    check(#host.log == R.MAX_LOG and host.log[#host.log].t == 1000 + R.MAX_LOG + 5, "all awards: oldest goes")
end

do -- stats skip untrusted raids
    local st = R.PlayerStats({
        x = { started = 1, untrusted = true, items = { a = { state = "done", winner = A, how = "roll" } } },
    })
    check(st[A] == nil, "an untrusted raid counts for no stats")
end

do -- wire edge cases
    fresh()
    check(R.Apply(host, { "ADD", "01", "item:1" }) == nil, "ADD key must be canonical")
    local cap = R.MAX_ITEMS
    R.MAX_ITEMS = 1
    check(R.Apply(host, { "ADD", "1", "item:1" }), "ADD under the cap")
    check(R.Apply(host, { "ADD", "2", "item:2" }) == nil, "ADD over MAX_ITEMS refused")
    R.MAX_ITEMS = cap
    check(R.Apply(host, { "ITEM", "1", "done", "normal", 0, "", "" }) == nil, "ITEM cannot set done")
    check(R.Apply(host, { "ITEMADD", "1", "r", A }) == nil, "ITEMADD on a list not marked + refused")
    R.Apply(host, { "ITEM", "1", "interest", "normal", 0, "+", "" })
    check(R.Apply(host, { "ITEMADD", "1", "r", A }) and host.items["1"].restrict[A], "ITEMADD on a + list")
    R.Apply(host, { "AWARD", "1", A, "manual", 5 })
    check(R.Apply(host, { "CANCEL", "1" }) == nil, "CANCEL of a won item refused in Apply")
    local ok, why = R.Intent(host, HOST, { "CANCEL", "1" }, ctx)
    check(not ok and why == "That item is finished.", "CANCEL of a won item refused in Intent")
end

do -- reserve item, every reserver gone: CALL falls back to normal interest
    fresh()
    act(A, { "RES", 7 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:7" })
    act(HOST, { "START", "1" })
    check(host.items["1"].mode == "reserve", "a reserved item starts in reserve mode")
    CLASS[A] = nil
    act(HOST, { "CALL", "1" })
    CLASS[A] = 1
    check(client.items["1"].mode == "normal" and client.items["1"].state == "interest", "no reserver here: normal")
end

-- ---- fairness fixes (2026-10-28, docs/FAIRNESS_AUDIT.md) --------------------
-- Host copy rebuilt from its snapshot, compared field by field.
local function snapshotMatches()
    local function same(a, b)
        if type(a) ~= type(b) or type(a) ~= "table" then
            return a == b
        end
        for k, v in pairs(a) do
            if not same(v, b[k]) then
                return false
            end
        end
        for k in pairs(b) do
            if a[k] == nil then
                return false
            end
        end
        return true
    end
    local rebuilt
    for _, op in ipairs(R.Snapshot(host)) do
        rebuilt = assert(R.Apply(rebuilt, R.Decode(R.EncodeOp(op))[1]))
    end
    return same(host, rebuilt) and same(host, client)
end
local function wins(name)
    local n = 0
    for _, it in pairs(host.items) do
        n = n + ((it.state == "done" and it.winner == name and it.how ~= "open") and 1 or 0)
    end
    return n
end

do -- F1: a tie reroll does not let a player locked mid-roll win a second item
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(B, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 77, 1, 100 })
    act(HOST, { "ROLLSEEN", B, 77, 1, 100 })
    act(HOST, { "CLOSE", "1" }) -- tie: A and B reroll
    check(act(HOST, { "AWARD", "2", A }) == nil, "F1: no hand award of another item mid-roll")
    for _, op in ipairs({ { "LOCK", A, 1 } }) do -- as an older host could still send
        host, client = assert(R.Apply(host, op)), assert(R.Apply(client, op))
    end
    check(act(HOST, { "ROLLSEEN", A, 90, 1, 100 }) == nil, "F1: a locked player cannot roll in a tie reroll")
    act(HOST, { "ROLLSEEN", B, 10, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == B and wins(A) == 0, "F1: the unlocked tied player wins")
end

do -- F1: co-wishers without an item come first
    fresh()
    act(A, { "RES", 500 })
    act(B, { "RES", 500 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 50, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "2" })
    check(client.items["2"].restrict[B] and not client.items["2"].restrict[A], "F1: only the unlocked wisher is listed")
    act(HOST, { "CALL", "2" })
    check(client.items["2"].winner == B and client.items["2"].how == "reserve", "F1: the unlocked wisher gets it")
    check(R.Wished(client, A, 500), "F1: the locked player keeps the wish")
end

do -- F2: a win elsewhere leaves the wishlist alone
    fresh()
    act(A, { "RES", 500 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 20, 1, 100 })
    local ops = act(HOST, { "CLOSE", "1" })
    check(ops[1][1] == "AWARD" and R.Wished(client, A, 500), "F2: another win keeps the wish")
    check(snapshotMatches(), "F2: snapshot carries the wishlist")
    act(HOST, { "UNDO", "1" })
    check(R.Wished(client, A, 500) and not client.locks[A], "F2: undo of that win leaves the wish")
    act(HOST, { "AWARD", "1", A })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "2" })
    check(client.items["2"].mode == "normal", "F2: a lone locked wisher gets no priority")
end

do -- F3: a reserved item keeps its class limit
    fresh()
    act(C, { "RES", 5 })
    act(HOST, { "PHASE", "live" })
    ctx.describe = function()
        return R.ClassBit(8), ""
    end
    act(HOST, { "ADD", "item:5" })
    ctx.describe = nil
    act(HOST, { "START", "1" })
    check(client.items["1"].mode == "reserve" and client.items["1"].classMask == R.ClassBit(8), "F3: mask kept")
end

do -- regulars: 75% of the last 8 raids, 75% of each raid, one night per 12 h
    local function rec(created, inst, present, span)
        local att = {}
        for i = 1, R.MIN_ATTEND do
            att["Fill" .. i .. "-Realm"] = 3600
        end
        for n, t in pairs(present) do
            att[n] = t
        end
        return { started = created, created = created, inst = inst, att = att, attSpan = span or 3600, items = {} }
    end
    local H, day = {}, 86400
    for w = 1, 8 do
        -- A: every week. B: 6 of 8. C: 5 of 8. D: every week, 10 minutes.
        local p = { [A] = 3600, ["D-Realm"] = 600 }
        p[B] = w > 2 and 3600 or nil
        p[C] = w > 3 and 3600 or nil
        H["w" .. w] = rec(w * 7 * day, 409, p)
    end
    local function list(inst)
        return "," .. table.concat(R.RegularsFrom(H, "now", inst), ",") .. ","
    end
    local l = list(409)
    check(l:find("," .. A .. ",", 1, true) and l:find("," .. B .. ",", 1, true), "regulars: 8 and 6 of 8 count")
    check(not l:find("," .. C .. ",", 1, true), "regulars: 5 of 8 does not")
    check(not l:find("D-Realm", 1, true), "regulars: ten minutes a night is not attendance")
    H.alt = rec(8 * 7 * day + 3600, 309, { [C] = 3600 }) -- an alt run elsewhere, an hour later
    check(list(409) == l, "regulars: another instance does not count")
    H.split = rec(8 * 7 * day + 1800, 409, { [A] = 3600, [B] = 3600, [C] = 3600 }) -- End raid + New raid
    check(list(409) == l, "regulars: a second session the same night is one night")
    -- Judged on the whole night: 10 minutes in a short second session is
    -- 10 minutes of the night, not all of it.
    H.split = rec(8 * 7 * day + 4 * 3600, 409, { ["E-Realm"] = 600 }, 600)
    for w = 1, 7 do
        H["s" .. w] = rec(w * 7 * day + 4 * 3600, 409, { ["E-Realm"] = 600 }, 600)
    end
    check(not list(409):find("E-Realm", 1, true), "regulars: a short second session is not the night")
    for w = 1, 7 do
        H["s" .. w] = nil
    end
    H.split = nil
    H.alt.inst = nil -- no instance and attSpan: never in a raid instance
    check(list(409) == l, "regulars: a session outside any raid instance does not count")
    H.w8.bench = { [C] = true }
    H.w3.bench = { [C] = true }
    check(list(409):find("," .. C .. ",", 1, true), "regulars: bench counts as present")
    check(R.Present({ att = { [A] = 2700 }, attSpan = 3600 }, A), "present: 75% of the raid")
    check(not R.Present({ att = { [A] = 2699 }, attSpan = 3600 }, A), "present: under 75% is not")
end

do -- F6: a first spec set after the start cannot make a main-spec win free
    fresh()
    act(B, { "SPEC", "PALADIN.RET" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "SPECS", "1", "WARRIOR.ARMS,WARRIOR.FURY" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" }) -- nobody asked: open
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 90, 1, 100 }) -- no spec on record
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].how == "roll" and client.locks[A], "F6: no spec: judged by class, the win locks")
    check(act(A, { "SPEC", "WARRIOR.PROT" }), "F6: first spec after the start is taken between items")
    check(client.lateSpec[A] and not client.lateSpec[B], "F6: only the late spec is marked")
    check(snapshotMatches(), "F6: snapshot keeps the late mark")
end

do -- F7: undo keeps the lock when a free win was really their item
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 60, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    act(HOST, { "START", "2" })
    act(HOST, { "CALL", "2" }) -- B stays quiet: open
    act(A, { "WANT", "2", 1 })
    act(HOST, { "CALL", "2" })
    act(HOST, { "ROLLSEEN", A, 80, 1, 100 })
    act(HOST, { "CLOSE", "2" })
    check(client.items["2"].how == "open", "F7 fixture: the second win was free")
    act(HOST, { "UNDO", "1" })
    check(client.locks[A], "F7: undo of the locking win keeps the free winner locked")
end

do -- O1: no repeated phase changes; the log keeps the evidence
    fresh()
    act(HOST, { "PHASE", "live" })
    local ok, why = act(HOST, { "PHASE", "live" })
    check(not ok and why == "The raid has already started.", "O1: PHASE live twice refused")
    act(HOST, { "PHASE", "ended" })
    check(act(HOST, { "PHASE", "ended" }) == nil, "O1: PHASE ended twice refused")
    fresh()
    R.Apply(host, { "LOG", 1, HOST, "unlock", A, "" })
    R.Apply(host, { "LOG", 2, HOST, "cancel", nil, "1" })
    R.Apply(host, { "LOG2", 3, HOST, "void", nil, "1" })
    for i = 4, R.MAX_LOG + 50 do
        R.Apply(host, { "LOG2", i, HOST, i % 2 == 0 and "live" or "ended", "", "" })
    end
    local w = host.log
    check(w[1].what == "unlock" and w[2].what == "cancel" and w[3].what == "void", "O1: a phase flood keeps the rest")
    for i = 1, R.MAX_LOG do
        R.Apply(host, { "LOG", 1000 + i, HOST, "award", A, "1" })
    end
    check(
        #host.log == R.MAX_LOG and host.log[1].what == "unlock" and host.log[4].t == 1004,
        "O1: all kept kinds: the oldest of the flood's own kind goes, still bounded"
    )
end

do -- O2: eligibility is frozen during a roll; suggested specs are kept
    fresh()
    act(A, { "SPEC", "WARRIOR.FURY" })
    act(C, { "RES", 9 })
    act(HOST, { "PHASE", "live" })
    ctx.describe = function()
        return 0, "WARRIOR.ARMS,WARRIOR.FURY"
    end
    act(HOST, { "ADD", "item:1" })
    ctx.describe = nil
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    local _, why = act(HOST, { "LOCK", A, 1 })
    check(why == "Wait until the roll is closed.", "O2: no lock during a roll")
    check(act(HOST, { "SETSPEC", A, "WARRIOR.PROT" }) == nil, "O2: no spec change during a roll")
    check(act(HOST, { "SPECS", "1", "MAGE.FIRE" }) == nil, "O2: no Who can roll change during a roll")
    act(HOST, { "CANCEL", "1" })
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "SPECS", "2", "WARRIOR.ARMS,WARRIOR.FURY" }) -- the first list stays suggested
    act(HOST, { "START", "2" })
    act(A, { "WANT", "2", 1 })
    act(HOST, { "SPECS", "2", "MAGE.FIRE" }) -- emptied for A's spec while nobody rolls
    check(act(HOST, { "OPEN", "2" }) == nil, "O2: Open still sees the suggested specs")
    act(HOST, { "CALL", "2" }) -- nobody eligible now: it opens
    act(HOST, { "CALL", "2" })
    act(HOST, { "ROLLSEEN", A, 50, 1, 100 })
    act(HOST, { "CLOSE", "2" })
    check(client.items["2"].how == "roll" and client.locks[A], "O2: a main-spec win stays a locking win")
    check(snapshotMatches(), "O2: snapshot keeps the suggested specs")
    check(act(HOST, { "SETSPEC", C, "MAGE.FROST" }) == nil, "O2: a reserver's spec stays after the start")
    check(act(HOST, { "LOCK", B, 0 }) and #act(HOST, { "LOCK", B, 0 }) == 0, "O1: an unchanged lock logs nothing")
end

do -- O3: undo keeps the result; cancel names the item
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 40, 1, 100 })
    act(HOST, { "ROLLSEEN", B, 30, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    act(HOST, { "UNDO", "1" })
    local u = client.items["1"].undone
    check(u and u.winner == A and u.how == "roll" and u.rolls[B] == 30, "O3: the undone result stays on the item")
    check(snapshotMatches(), "O3: snapshot keeps the undone result")
    act(HOST, { "CANCEL", "1" })
    check(client.log[#client.log].what == "cancel" and client.log[#client.log].key == "1", "O3: cancel names the item")
end

do -- O4: a roll stays open a few seconds; only a named-players roll closes early
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(B, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    local at = ctx.now
    ctx.rollingSince = function()
        return at
    end
    act(HOST, { "ROLLSEEN", A, 40, 1, 100 })
    local _, why = act(HOST, { "CLOSE", "1" })
    check(why == "Give everyone a few seconds to roll.", "O4: no close the second a friend rolls")
    act(HOST, { "ROLLSEEN", B, 30, 1, 100 })
    -- Anyone in the group may roll on an open-to-wanters roll: it waits.
    check(act(HOST, { "CLOSE", "1" }) == nil, "O4: every wanter rolled: an unrestricted roll still waits")
    ctx.now = at + R.ROLL_MIN
    check(act(HOST, { "CLOSE", "1" }) and client.items["1"].winner == A, "O4: closes after ROLL_MIN")
    ctx.now = 1000
    ctx.rollingSince = nil
end

do -- F9, VOID, MLGAVE, BENCH
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    ctx.inEncounter = function()
        return true
    end
    local _, why = act(HOST, { "CALL", "1" })
    check(why == "Wait for the fight to end.", "F9: no call during a boss fight")
    ctx.inEncounter = nil
    host.dry, client.dry = { [A] = true }, { [A] = true }
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 3, 1, 100 })
    check(act(A, { "VOID", "1" }) == nil, "VOID: officers only")
    act(HOST, { "VOID", "1" })
    local it = client.items["1"]
    check(not next(it.rolls) and it.state == "rolling" and it.restrict[A] and not it.restrict[B], "VOID: rolls wiped")
    check(client.log[#client.log].what == "void", "VOID: logged")
    check(act(HOST, { "ROLLSEEN", A, 70, 1, 100 }), "VOID: the roll can be made again")
    check(act(B, { "MLGAVE", "1", C }) == nil, "MLGAVE: a raider cannot report")
    ctx.isMasterLooter = function(n)
        return n == B
    end
    check(act(B, { "MLGAVE", "1", C }) and client.log[#client.log].what == "mlgive", "MLGAVE: the master looter can")
    check(#act(B, { "MLGAVE", "1", C }) == 0, "MLGAVE: logged once")
    ctx.isMasterLooter = nil
    check(act(A, { "BENCH", C, 1 }) == nil, "BENCH: officers only")
    act(HOST, { "BENCH", C, 1 })
    check(client.bench[C] and client.log[#client.log].what == "bench", "BENCH: marked and logged")
    local kinds = {}
    for _, op in ipairs(R.Snapshot(host)) do
        kinds[op[1] .. (op[4] or "")] = true
    end
    check(kinds.LOG2void and kinds.LOG2mlgive and kinds.LOG2bench, "new log kinds go as LOG2")
    check(snapshotMatches(), "BENCH: snapshot keeps the bench")
    check(R.Present(host, C) and R.Present({ bench = { [C] = true }, att = {} }, C), "BENCH: counts as present")
end

do -- the lock log names the item being rolled
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(HOST, { "LOCK", A, 1 })
    check(client.log[#client.log].what == "lock" and client.log[#client.log].key == "1", "lock log names the item")
end

-- Help search highlight.
do
    local Y = "<"
    check(NS.Kit.Highlight("Roll for loot", "roll", Y) == "<Roll|r for loot", "highlight keeps the text's own case")
    check(NS.Kit.Highlight("a roll, a reroll", "roll", Y) == "a <roll|r, a re<roll|r", "highlight marks every match")
    check(NS.Kit.Highlight("|cffb6ffb6Keep|r it", "ff", Y) == "|cffb6ffb6Keep|r it", "never inside a colour code")
    check(
        NS.Kit.Highlight("|cffb6ffb6Keep|r it", "keep", Y) == "|cffb6ffb6<Keep|r|r it",
        "inside coloured text still marks"
    )
    check(NS.Kit.Highlight("a|nb", "|n", Y) == "a|nb", "escape codes themselves never match")
    check(NS.Kit.Highlight("text", "", Y) == "text", "empty search changes nothing")
end

-- ---- review round (2026-10-28) ----------------------------------------------
local function closeOne(key, winner) -- a finished roll on item `key`
    act(HOST, { "START", key })
    act(winner, { "WANT", key, 1 })
    act(HOST, { "CALL", key })
    act(HOST, { "ROLLSEEN", winner, 50, 1, 100 })
    act(HOST, { "CLOSE", key })
end
local function inLog(what)
    for _, e in ipairs(client.log or {}) do
        if e.what == what then
            return true
        end
    end
    return false
end

do -- V1: a flood of unlocks or master loot reports only pushes out itself
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    closeOne("1", A)
    act(HOST, { "OFF", B, 1 })
    check(inLog("close"), "V1 fixture: the win is logged")
    for i = 1, 2 * R.MAX_LOG do
        act(B, { "LOCK", C, i % 2 })
    end
    check(#client.log == R.MAX_LOG and inLog("close"), "V1: lock/unlock toggles keep the win in the log")
    check(snapshotMatches(), "V1: snapshot after the flood")
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    closeOne("1", A)
    ctx.isMasterLooter = function(n)
        return n == C
    end
    local _, why = act(C, { "MLGAVE", "1", "Fake-R" })
    check(why == "That player is not in the group.", "V1: MLGAVE names a group member")
    check(#act(C, { "MLGAVE", "1", A }) == 0, "V1: MLGAVE to the winner is no report")
    check(act(C, { "MLGAVE", "1", B }) and client.log[#client.log].what == "mlgive", "V1: MLGAVE to another")
    -- The game can refuse a give (full bags): the next name is reported too.
    check(#act(C, { "MLGAVE", "1", B }) == 0, "V1: one MLGAVE per item and player")
    check(#act(C, { "MLGAVE", "1", HOST }) == 1, "V1: a second player on the same item is reported")
    CLASS["Dan-Realm"] = 1
    check(#act(C, { "MLGAVE", "1", C }) == 1 and #act(C, { "MLGAVE", "1", "Dan-Realm" }) == 0, "V1: three per item")
    CLASS["Dan-Realm"] = nil
    ctx.isMasterLooter = nil
end

do -- V2: no hand award or undo of another item while a roll is open
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "ADD", "item:3" })
    closeOne("3", B)
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    local _, why = act(HOST, { "AWARD", "2", A })
    check(why == "Wait until the roll is closed.", "V2: no AWARD of another item mid-roll")
    _, why = act(HOST, { "UNDO", "3" })
    check(why == "Wait until the roll is closed.", "V2: no UNDO mid-roll")
    check(act(HOST, { "AWARD", "1", A }), "V2: the rolled item itself can still be given")
end

do -- V3: the bench rides in LOG2 (v0.6.1 resyncs on an unknown op kind)
    local OLD_KINDS = {}
    for k in
        ("NEW PHASE SPEC DRY LOG LOG2 OFF LOCK RES ADD ITEM WANT ROLL REROLL AWARD UNDO CANCEL ITEMADD DELIV"):gmatch(
            "%u+%d?"
        )
    do
        OLD_KINDS[k] = true
    end
    fresh()
    act(HOST, { "PHASE", "live" })
    local ops = act(HOST, { "BENCH", C, 1 })
    check(#ops == 1 and ops[1][1] == "LOG2" and client.bench[C], "V3: BENCH is one LOG2 op and sets the bench")
    act(HOST, { "BENCH", C, 0 })
    act(HOST, { "BENCH", C, 1 })
    act(HOST, { "BENCH", B, 1 })
    act(HOST, { "BENCH", B, 0 })
    check(client.bench[C] and not client.bench[B], "V3: unbench clears it")
    local old = true
    for _, op in ipairs(R.Snapshot(host)) do
        old = old and OLD_KINDS[op[1]] == true
    end
    check(old, "V3: a snapshot has only op kinds v0.6.1 knows")
    check(R.Apply(host, { "BENCH", A, 1 }) == nil, "V3: no BENCH op any more")
    check(snapshotMatches(), "V3: a late joiner gets the same bench")
    for i = 1, R.MAX_LOG do -- kept kinds push the bench entries out of the log
        local op = { "LOG", 2000 + i, HOST, "award", A, "1" }
        host, client = assert(R.Apply(host, op)), assert(R.Apply(client, op))
    end
    check(not inLog("bench") and client.bench[C], "V3 fixture: bench entry gone, bench kept")
    check(snapshotMatches(), "V3: snapshot still carries a bench the log dropped")
    check(R.Apply(host, { "LOG2", 1, HOST, "bench", "", "" }) == nil, "V3: a bench entry needs a name")
end

do -- V4: a wisher who won meanwhile no longer comes first
    fresh()
    act(A, { "RES", 7 })
    act(B, { "RES", 9 })
    act(C, { "RES", 9 })
    act(HOST, { "ADD", "item:7" })
    act(HOST, { "ADD", "item:8" })
    act(HOST, { "ADD", "item:9" })
    act(HOST, { "START", "1" })
    local lock = { "LOCK", A, 1 } -- A won elsewhere while item 1 waits
    host, client = assert(R.Apply(host, lock)), assert(R.Apply(client, lock))
    check(client.locks[A], "V4 fixture: A is locked")
    act(HOST, { "CALL", "1" })
    check(
        client.items["1"].state == "interest" and client.items["1"].mode == "normal",
        "V4: CALL skips a lone locked wisher"
    )
    act(HOST, { "CANCEL", "1" })
    act(HOST, { "START", "3" })
    act(HOST, { "CALL", "3" })
    act(HOST, { "ROLLSEEN", B, 90, 1, 100 })
    act(HOST, { "ROLLSEEN", C, 10, 1, 100 })
    local op = { "RES", B, "" } -- B's wish gone mid-roll
    host, client = assert(R.Apply(host, op)), assert(R.Apply(client, op))
    act(HOST, { "CLOSE", "3" })
    check(client.items["3"].winner == C, "V4: CLOSE skips a roll on a dropped wish")
end

do -- V5: only a named-players roll closes before ROLL_MIN, once all rolled
    fresh()
    act(A, { "RES", 7 })
    act(B, { "RES", 7 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:7" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" })
    local at = ctx.now
    ctx.rollingSince = function()
        return at
    end
    act(HOST, { "ROLLSEEN", A, 40, 1, 100 })
    check(act(HOST, { "CLOSE", "1" }) == nil, "V5: a reserver has not rolled: wait")
    act(HOST, { "ROLLSEEN", B, 30, 1, 100 })
    check(act(HOST, { "CLOSE", "1" }) and client.items["1"].winner == A, "V5: every reserver rolled: close at once")
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "2" })
    act(B, { "WANT", "2", 1 })
    act(HOST, { "CALL", "2" })
    act(HOST, { "ROLLSEEN", B, 40, 1, 100 })
    check(client.items["2"].state == "rolling", "V5 fixture: a normal roll")
    check(act(HOST, { "CLOSE", "2" }) == nil, "V5: the only wanter rolled, but anyone may: wait")
    ctx.rollingSince = nil
end

do -- T2: trade time left, in minutes, from the game's wording
    check(R.TradeMinutes("1 hour 47 min") == 107, "T2: hours and minutes")
    check(R.TradeMinutes("2 hours") == 120 and R.TradeMinutes("12 min") == 12, "T2: hours or minutes alone")
    check(R.TradeMinutes("30 sec") == 0, "T2: seconds only is under a minute")
    check(R.TradeMinutes("soon") == nil and R.TradeMinutes(nil) == nil, "T2: no time, no answer")
end

do -- N1: a typed name for the bench
    check(R.TypedName("  ann   stub ") == "Ann Stub", "N1: spaces and case")
    check(R.TypedName("Ann-Stub") == "Ann Stub", "N1: First-Surname")
    check(
        R.TypedName("Ann") == nil and R.TypedName("") == nil and R.TypedName(nil) == nil,
        "N1: a first name alone is refused"
    )
    check(R.TypedName("ann mcDonald") == "Ann McDonald", "N1: capitals inside a name are kept")
    check(R.TypedName("Ann Stub Third") == nil and R.TypedName("Ann |cffStub") == nil, "N1: junk refused")
end

do -- N2: guild names fill in from what was typed
    local g = { ["Ann Stub"] = true, ["Anna Oak"] = true, ["Bob Pine"] = true }
    check(R.GuildMatch(g, "bo") == "Bob Pine", "N2: one match, any case")
    check(R.GuildMatch(g, "an") == nil, "N2: two matches: no guess")
    check(R.GuildMatch(g, "Ann ") == "Ann Stub", "N2: the space tells them apart")
    check(R.GuildMatch(g, "zz") == nil and R.GuildMatch(g, "") == nil, "N2: no match, nothing typed")
end

do -- B1: the bench has a cap (names can be typed in)
    fresh()
    for i = 1, R.MAX_BENCH do
        act(HOST, { "BENCH", "P" .. i .. " Junk-Realm", 1 })
    end
    check(act(HOST, { "BENCH", "Late Real-Realm", 1 }) == nil, "B1: a full bench refuses one more")
    check(act(HOST, { "BENCH", "P1 Junk-Realm", 0 }) ~= nil, "B1: taking one off still works")
    check(act(HOST, { "BENCH", "Late Real-Realm", 1 }) ~= nil, "B1: and then there is room")
    act(HOST, { "PHASE", "live" })
    act(HOST, { "PHASE", "ended" })
    check(act(HOST, { "TIMER", 20 }) == nil, "B1: no timer change after the raid ends")
end

do -- W1: Why can't I? names the one rule in the way
    local function S0()
        return { specs = { [A] = "WARRIOR.ARMS" }, locks = {}, dry = {}, reserves = {} }
    end
    local function it(t)
        t.state = t.state or "interest"
        t.mode = t.mode or "normal"
        t.wants, t.rolls = t.wants or {}, t.rolls or {}
        t.classMask = t.classMask or 0
        return t
    end
    local S = S0()
    check(R.WhyNot(S, it({}), A, 1) == nil, "W1: can ask: no reason")
    check(R.WhyNot(S, it({ state = "pending" }), A, 1) == nil, "W1: not up yet: no button")
    check(R.WhyNot(S, it({ state = "rolling", rolls = { [A] = 5 } }), A, 1) == nil, "W1: rolled already: no button")
    check(R.WhyNot(S, it({ classMask = R.ClassBit(8) }), A, 1):find("class"), "W1: class")
    R.CLASS_SPECS.WARRIOR = { "WARRIOR.ARMS", "WARRIOR.FURY", "WARRIOR.PROT" } -- RLC_Specs.lua fills it in game
    check(R.WhyNot(S, it({ specs = { ["WARRIOR.PROT"] = true } }), A, 1):find("loot spec"), "W1: spec")
    check(R.WhyNot(S, it({ specs = { ["WARRIOR.PROT"] = true } }), B, 1):find("Pick your loot spec"), "W1: no spec")
    R.CLASS_SPECS.WARRIOR = nil
    -- Another class's item: picking a spec would not help, so say why.
    local rogueItem = it({ specs = { ["ROGUE.COMBAT"] = true } })
    check(R.WhyNot(S, rogueItem, A, 1):find("isn't for your class"), "W1: another class's item")
    check(R.WhyNot(S, rogueItem, B, 1):find("isn't for your class"), "W1: and before a spec is picked")
    S.locks[A] = true
    check(R.WhyNot(S, it({}), A, 1):find("already won"), "W1: locked")
    check(R.WhyNot(S, it({ mode = "open" }), A, 1) == nil, "W1: open: a lock does not matter")
    S = S0()
    check(R.WhyNot(S, it({ mode = "reserve", restrict = { [B] = true } }), A, 1):find("wishlists"), "W1: wishlisted")
    S.dry[B] = true
    check(R.WhyNot(S, it({ restrict = { [B] = true } }), A, 1):find("Regulars roll first"), "W1: regulars first")
    check(R.WhyNot(S, it({ restrict = { [C] = true } }), A, 1):find("tied"), "W1: a tie")
end

do -- T1: officers set the roll timer; it holds for both waits and survives a resync
    fresh()
    act(HOST, { "PHASE", "live" })
    check(R.RollWait(client) == R.ROLL_MIN, "T1: default timer")
    check(act(A, { "TIMER", 30 }) == nil, "T1: a raider can't set the timer")
    check(act(HOST, { "TIMER", 14 }) == nil and act(HOST, { "TIMER", 61 }) == nil, "T1: out of range refused")
    act(HOST, { "TIMER", 30 })
    check(client.wait == 30 and R.InterestWait(client) == 30, "T1: client sees 30 s")
    check(act(HOST, { "TIMER", 30 }) == nil, "T1: the same value is refused, with a note")
    act(HOST, { "TIMER", 45 })
    act(HOST, { "TIMER", 30 })
    local timers = 0
    for _, e in ipairs(client.log) do
        timers = timers + (e.what == "timer" and 1 or 0)
    end
    check(timers == 1, "T1: only the latest timer line stays in the log")
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    local at = ctx.now
    ctx.since = function()
        return at
    end
    ctx.now = at + 20
    act(HOST, { "CALL", "1" })
    check(client.items["1"].state == "rolling", "T1 fixture: a normal roll (someone wanted it)")
    ctx.rollingSince = function()
        return at
    end
    act(HOST, { "ROLLSEEN", A, 40, 1, 100 })
    check(act(HOST, { "CLOSE", "1" }) == nil, "T1: 20 s is under the 30 s timer: wait")
    ctx.now = at + 30
    check(act(HOST, { "CLOSE", "1" }) ~= nil, "T1: closes after 30 s")
    ctx.since, ctx.rollingSince = nil, nil
    -- A log that lost its timer entry still tells a new client the timer.
    for i = #host.log, 1, -1 do
        if host.log[i].what == "timer" then
            table.remove(host.log, i)
        end
    end
    local S2
    for _, op in ipairs(R.Snapshot(host)) do
        S2 = assert(R.Apply(S2, R.Decode(R.EncodeOp(op))[1]))
    end
    check(S2.wait == 30, "T1: a snapshot carries the timer")
    check(R.Apply(S2, { "LOG2", 1, HOST, "timer", "", "999" }) == nil, "T1: a wire timer out of range is refused")
end

do -- V6, V8: who makes a raid count, and what is one night
    local function raid(day, present, bench, start)
        local att, b = {}, {}
        for _, n in ipairs(present) do
            att[n] = 3600
        end
        for _, n in ipairs(bench or {}) do
            b[n] = true
        end
        local t = start or day * 86400
        return { created = t, started = t + 60, inst = 409, att = att, attSpan = 3600, bench = b, items = {} }
    end
    local ten, a, b = {}, {}, {}
    for i = 1, R.MIN_ATTEND do
        ten[i] = "T" .. i .. "-R"
    end
    for i = 1, 6 do
        a[i], b[i] = "A" .. i .. "-R", "B" .. i .. "-R"
    end
    local H = {}
    for d = 1, 4 do
        H["r" .. d] = raid(d, { A, B, C }, ten)
    end
    check(#R.RegularsFrom(H, nil, 409) == 0, "V6: a bench list does not make a small party count")
    for d = 1, 4 do
        H["r" .. d] = raid(d, ten, { C })
    end
    local l = "," .. table.concat(R.RegularsFrom(H, nil, 409), ",") .. ","
    check(l:find("," .. C .. ",", 1, true) ~= nil, "V6: the bench still counts as present")
    H = {}
    for d = 1, 3 do
        H["x" .. d] = raid(d, a)
        H["y" .. d] = raid(d, b, nil, d * 86400 + 3600)
    end
    -- Judged on the whole night: two parties of 6 an hour apart are not one
    -- raid of 12 (each was there half the night). The same 12 in both is.
    check(#R.RegularsFrom(H, nil, 409) == 0, "V8: two small parties in one night are not a raid")
    for d = 1, 3 do
        local all = {}
        for i = 1, 6 do
            all[#all + 1], all[#all + 2] = a[i], b[i]
        end
        H["x" .. d] = raid(d, all)
        H["y" .. d] = raid(d, all, nil, d * 86400 + 3600)
    end
    check(#R.RegularsFrom(H, nil, 409) == 12, "V8: one raid split in two sessions is one counting night")
    H = {}
    for i = 1, 9 do -- 11 h apart: no chain of nights
        H["c" .. i] = raid(0, i == 1 and ten or { A, unpack(ten, 2) }, nil, i * 11 * 3600)
    end
    l = "," .. table.concat(R.RegularsFrom(H, nil, 409), ",") .. ","
    check(
        not l:find(",T1-R,", 1, true) and l:find("," .. A .. ",", 1, true),
        "V8: a night is 12 h from its first start"
    )
end

do -- V7: no spec on record: a first spec between items, never a dead end
    fresh()
    ctx.describe = function(s)
        return 0, s == "item:9" and "WARRIOR.PROT" or ""
    end
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "WANT", "1", 1 }) -- wants, never rolls: no item
    act(HOST, { "CALL", "1" })
    local _, why = act(B, { "SPEC", "PALADIN.HOLY" })
    check(why == "Wait until this item is done.", "V7: no first spec mid-roll")
    act(HOST, { "ROLLSEEN", A, 50, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    act(HOST, { "ADD", "item:9" })
    act(HOST, { "START", "2" })
    _, why = act(HOST, { "WANT", "2", 1 })
    check(why == "Pick your loot spec first.", "V7 fixture: the spec item asks for a spec")
    _, why = act(HOST, { "SPEC", "WARRIOR.PROT" })
    check(why == "Wait until this item is done.", "V7: no first spec picked to fit the item up")
    act(HOST, { "CANCEL", "2" })
    check(
        act(HOST, { "SPEC", "WARRIOR.PROT" }) and client.lateSpec[HOST],
        "V7: a first spec after an earlier want, marked late"
    )
    act(HOST, { "ADD", "item:9" })
    act(HOST, { "START", "3" })
    check(act(HOST, { "WANT", "3", 1 }), "V7: then the spec item can be asked for")
    check(act(HOST, { "SPEC", "WARRIOR.ARMS" }) == nil, "V7: and the spec is locked")
    ctx.describe = nil
end

-- No spec on record (no addon): the item must suit every spec of the class,
-- so skipping the addon never widens what you can roll on.
do
    local W = R.CLASS_ID.WARRIOR
    local S = { specs = { ["Tank-R"] = "WARRIOR.PROT" }, locks = {} }
    local tank = { mode = "normal", classMask = 0, specs = { ["WARRIOR.PROT"] = true } }
    local any = {
        mode = "normal",
        classMask = 0,
        specs = { ["WARRIOR.ARMS"] = true, ["WARRIOR.FURY"] = true, ["WARRIOR.PROT"] = true },
    }
    R.CLASS_SPECS.WARRIOR = { "WARRIOR.ARMS", "WARRIOR.FURY", "WARRIOR.PROT" }
    check(R.Suits(S, tank, "Tank-R", W), "a prot warrior suits tank plate")
    check(not R.Suits(S, tank, "Nox-R", W), "no addon: tank plate does not suit a warrior of unknown spec")
    check(R.Suits(S, any, "Nox-R", W), "no addon: an item for every warrior spec suits")
    check(R.Suits(S, { mode = "open", classMask = 0, specs = tank.specs }, "Nox-R", W), "and open items still do")
    R.CLASS_SPECS.WARRIOR = nil
end

do -- wins: one index for the tooltips; untrusted raids and unfinished items are left out
    local w = R.Wins({
        a = { created = 100, items = { x = { itemString = "item:1", state = "done", winner = "A-R", how = "roll" } } },
        b = {
            created = 300,
            items = {
                x = { itemString = "item:1", state = "done", winner = "B-R", how = "open" },
                y = { itemString = "item:2", state = "cancelled", winner = "B-R" },
                z = { state = "done", winner = "B-R" }, -- old data with no item
            },
        },
        c = {
            created = 200,
            untrusted = true,
            items = { x = { itemString = "item:1", state = "done", winner = "C-R" } },
        },
    })
    check(#w.byItem[1] == 2 and w.byItem[1][1].winner == "B-R" and w.byItem[1][2].t == 100, "by item, newest first")
    check(#w.byPlayer["B-R"] == 1 and w.byPlayer["B-R"][1].how == "open", "by player: only items that were won")
    check(w.byPlayer["C-R"] == nil and w.byItem[2] == nil, "unverified raids and removed items are left out")
    check(next(R.Wins(nil).byItem) == nil, "no history, no wins")
end

-- ---- exploit round 2026-12-02 (ten-player raid sim) -----------------------
do -- E1: specs: a real tree only, none on record is judged by class
    local saved = R.CLASS_SPECS.WARRIOR
    R.CLASS_SPECS.WARRIOR = { "WARRIOR.ARMS", "WARRIOR.FURY", "WARRIOR.PROT" }
    fresh()
    check(act(A, { "SPEC", "WARRIOR.ZZZ" }) == nil, "E1: a made-up spec key is refused")
    check(act(HOST, { "SETSPEC", A, "WARRIOR.ZZZ" }) == nil, "E1: by an officer too")
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "SPECS", "1", "WARRIOR.PROT" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" }) -- nobody can ask: open
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 50, 1, 100 }) -- A: no spec on record
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].how == "roll" and client.locks[A], "E1: no spec on record: an open win locks")
    R.CLASS_SPECS.WARRIOR = saved
end

do -- E1: armor no spec takes is for nobody, not any spec
    fresh()
    ctx.describe = function()
        return 0, R.NO_SPEC
    end
    act(A, { "SPEC", "WARRIOR.FURY" })
    act(C, { "SPEC", "MAGE.FROST" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    check(act(C, { "WANT", "1", 1 }) == nil and act(A, { "WANT", "1", 1 }) == nil, "E1: nobody asks for it")
    act(HOST, { "CALL", "1" })
    check(client.items["1"].mode == "open", "E1: it opens to everyone")
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", C, 50, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].how == "open" and not client.locks[C], "E1: and the win is free")
    ctx.describe = nil
end

do -- E2: a regulars-first call waits for the other regulars to ask
    fresh()
    host.dry, client.dry = { [A] = true, [C] = true }, { [A] = true, [C] = true }
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    ctx.since = function()
        return ctx.now
    end
    check(act(HOST, { "CALL", "1" }) == nil, "E2: no regulars-first call the second one regular asks")
    ctx.since = function()
        return ctx.now - R.InterestWait(host) - 1
    end
    act(C, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    local it = client.items["1"]
    check(it.restrict[A] and it.restrict[C], "E2: after the wait both regulars roll")
    ctx.since = nil
end

do -- E3: Open is refused over a roll from a player without an item
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "1" })
    act(C, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", C, 10, 1, 100 })
    act(HOST, { "CLOSE", "1" }) -- C locked
    act(HOST, { "START", "2" })
    act(B, { "WANT", "2", 1 })
    act(HOST, { "CALL", "2" })
    act(HOST, { "ROLLSEEN", A, 70, 1, 100 }) -- A rolled without asking
    act(B, { "WANT", "2", 0 })
    check(act(HOST, { "OPEN", "2" }) == nil, "E3: no Open over an unlocked player's roll")
end

do -- E4: a limited roll nobody rolled in widens after the wait
    fresh()
    host.dry, client.dry = { [A] = true, [C] = true }, { [A] = true, [C] = true }
    for _, n in ipairs({ A, B, C }) do
        act(n, { "RES", 500 })
    end
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" })
    check(not client.items["1"].restrict[B], "E4 fixture: regular reservers first")
    ctx.rollingSince = function()
        return ctx.now - R.RollWait(host) - 1
    end
    local _, note = act(HOST, { "CLOSE", "1" })
    check(client.items["1"].restrict[B] and note:find("Every wisher"), "E4: no regular rolled: every wisher can")
    act(HOST, { "ROLLSEEN", B, 30, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == B, "E4: and the newcomer's roll wins")

    fresh() -- a tie where neither rolls again
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 90, 1, 100 })
    act(HOST, { "ROLLSEEN", B, 90, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].restrict == nil, "E4: an abandoned tie opens to everyone who may roll")
    ctx.rollingSince = nil
end

do -- E5: no log floods: unchanged specs, bench toggles, timer mid-roll
    fresh()
    act(HOST, { "PHASE", "live" })
    for i = 1, 50 do
        act(HOST, { "BENCH", "Junk" .. string.char(64 + i % 26 + 1) .. "-R", 1 })
        act(HOST, { "BENCH", "Junk" .. string.char(64 + i % 26 + 1) .. "-R", 0 })
    end
    local n = 0
    for _, e in ipairs(client.log) do
        n = n + ((e.what == "bench" or e.what == "unbench") and 1 or 0)
    end
    check(n == 0, "E5: bench then unbench leaves no line")
    act(HOST, { "BENCH", B, 1 })
    act(HOST, { "BENCH", B, 0 })
    act(HOST, { "BENCH", B, 1 })
    n = 0
    for _, e in ipairs(client.log) do
        n = n + ((e.what == "bench" or e.what == "unbench") and 1 or 0)
    end
    check(n == 1 and client.bench[B], "E5: one line per benched player")
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    check(act(HOST, { "TIMER", 60 }) == nil, "E5: no timer change mid-roll")
end

-- ---- the 28-spec exploit raid (2026-12-04) -----------------------------------
do -- X1: undo while the winner is out of the group keeps the free winner locked
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    ctx.describe = function()
        return R.ClassBit(1), "" -- warriors only
    end
    act(HOST, { "ADD", "item:2" })
    ctx.describe = nil
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 60, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    act(HOST, { "START", "2" })
    act(HOST, { "CALL", "2" }) -- nobody asks: open
    act(A, { "WANT", "2", 1 })
    act(HOST, { "CALL", "2" })
    act(HOST, { "ROLLSEEN", A, 80, 1, 100 })
    act(HOST, { "CLOSE", "2" })
    check(client.items["2"].how == "open", "X1 fixture: the class-limited win was free")
    CLASS[A] = nil -- A leaves the group, then asks for the undo
    act(HOST, { "UNDO", "1" })
    CLASS[A] = 1
    check(client.locks[A], "X1: undo with the winner out of the group keeps them locked")
end

do -- X2: the reserve widening checks class and spec, as START does
    fresh()
    for _, n in ipairs({ A, B, C }) do
        act(n, { "RES", 9 })
    end
    act(HOST, { "PHASE", "live" })
    ctx.describe = function()
        return R.ClassBit(1) + R.ClassBit(2), "" -- not mages (C)
    end
    act(HOST, { "ADD", "item:9" })
    ctx.describe = nil
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" })
    check(client.items["1"].restrict[A] and not client.items["1"].restrict[C], "X2 fixture: C is not in the roll")
    ctx.rollingSince = function()
        return ctx.now - 100
    end
    act(HOST, { "CLOSE", "1" }) -- nobody rolled: it widens or falls back
    ctx.rollingSince = nil
    local it = client.items["1"]
    check(not (it.restrict and it.restrict[C]), "X2: a wrong-class reserver is not let in by the widening")
    check(it.mode == "normal" and it.classMask == 3, "X2: it falls back to normal interest, class limit kept")
end

do -- X3: a name list and a spec list that each fit one message but not together
    fresh()
    local names = {}
    for i = 1, 7 do
        names[i] = "Longreservername" .. string.char(96 + i) .. "-Realmx"
        CLASS[names[i]] = 1
        act(names[i], { "SPEC", "WARRIOR.FURY" })
        act(names[i], { "RES", 9 })
    end
    act(HOST, { "PHASE", "live" })
    ctx.describe = function()
        return 0,
            "DRUID.BEAR,DRUID.CAT,HUNTER.BM,HUNTER.MM,HUNTER.SV,PALADIN.PROT,PALADIN.RET,"
                .. "ROGUE.ASSA,ROGUE.COMBAT,ROGUE.SUB,SHAMAN.ENH,WARRIOR.ARMS,WARRIOR.FURY,WARRIOR.PROT"
    end
    act(HOST, { "ADD", "item:9" })
    ctx.describe = nil
    act(HOST, { "START", "1" })
    local n = 0
    for _ in pairs(client.items["1"].restrict or {}) do
        n = n + 1
    end
    check(host.items["1"].state == "interest", "X3 fixture: the host started the reserved item")
    check(client.items["1"].state == "interest" and n == 7, "X3: the client got the ITEM op (not dropped as too long)")
    check(snapshotMatches(), "X3: snapshot of two medium lists")
    for _, name in ipairs(names) do
        CLASS[name] = nil
    end
end

do -- X4: no close during a boss fight; X5: an asker's spec and lock are frozen
    fresh()
    act(A, { "SPEC", "WARRIOR.FURY" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    local _, why = act(HOST, { "SETSPEC", A, "WARRIOR.PROT" })
    check(why == "That player asked for this item. Wait until it is done.", "X5: no spec change for an asker")
    check(act(HOST, { "LOCK", A, 1 }) == nil, "X5: no lock for an asker")
    check(act(HOST, { "LOCK", B, 1 }) and act(HOST, { "LOCK", B, 0 }), "X5: others can still be locked")
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 60, 1, 100 })
    ctx.inEncounter = function()
        return true
    end
    _, why = act(HOST, { "CLOSE", "1" })
    ctx.inEncounter = nil
    check(why == "Wait for the fight to end." and client.items["1"].state == "rolling", "X4: no close in a fight")
    check(act(HOST, { "CLOSE", "1" }) and client.items["1"].winner == A, "X4: it closes after the fight")
end

do -- X6: Open on a reserved item whose reserver left goes through Call
    fresh()
    act(C, { "RES", 9 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:9" })
    act(HOST, { "START", "1" })
    CLASS[C] = nil
    check(act(HOST, { "OPEN", "1" }) == nil and client.items["1"].mode == "reserve", "X6: no Open past the normal tier")
    act(HOST, { "CALL", "1" })
    CLASS[C] = 8
    check(client.items["1"].mode == "normal" and client.items["1"].state == "interest", "X6: Call lets others ask")
    -- Already rolling when the reservers left (and the host reloaded, so
    -- Close can't widen it): Open is the way out.
    fresh()
    act(B, { "RES", 9 })
    act(C, { "RES", 9 })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:9" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" })
    CLASS[B], CLASS[C] = nil, nil
    check(
        client.items["1"].state == "rolling" and act(HOST, { "OPEN", "1" }),
        "X6: a stuck reserve roll can still open"
    )
    CLASS[B], CLASS[C] = 2, 8
end

do -- X7: Open during a tie roll-off still sees the tied players
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(HOST, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 90, 1, 100 }) -- A and B never clicked I want this
    act(HOST, { "ROLLSEEN", B, 90, 1, 100 })
    act(HOST, { "ROLLSEEN", HOST, 7, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].restrict[A] and client.items["1"].restrict[B], "X7 fixture: A and B tied")
    act(HOST, { "WANT", "1", 0 })
    check(act(HOST, { "OPEN", "1" }) == nil and client.items["1"].mode == "normal", "X7: no Open over a tie")
end

do -- Y1: in an open roll, players without an item come before locked ones
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "LOCK", HOST, 1 })
    act(HOST, { "LOCK", B, 1 })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" }) -- nobody clicked I want this: open
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", HOST, 97, 1, 100 })
    act(HOST, { "ROLLSEEN", A, 40, 1, 100 }) -- no addon: the /roll is how A asks
    local _, note = act(HOST, { "CLOSE", "1" })
    local it = client.items["1"]
    check(it.winner == A and it.how == "roll" and client.locks[A], "Y1: the player without an item wins, and it locks")
    check(note == "Players without an item came first on this roll.", "Y1: the raid is told why")
    check(it.rolls[HOST] == 97, "Y1: the higher roll stays on record")
    act(HOST, { "START", "2" })
    act(HOST, { "CALL", "2" })
    act(HOST, { "CALL", "2" })
    act(HOST, { "ROLLSEEN", HOST, 97, 1, 100 })
    act(HOST, { "ROLLSEEN", B, 40, 1, 100 })
    _, note = act(HOST, { "CLOSE", "2" })
    check(
        client.items["2"].winner == HOST and client.items["2"].how == "open",
        "Y1: only locked rollers: top roll, free"
    )
    check(note == nil, "Y1: no note when nobody was passed over")
end

do -- Y4: only the host ends the raid
    fresh()
    act(HOST, { "OFF", A, 1 })
    act(HOST, { "PHASE", "live" })
    local _, why = act(A, { "PHASE", "ended" })
    check(
        why == "Only the raid host can end the raid." and client.phase == "live",
        "Y4: an officer cannot end the raid"
    )
    check(act(HOST, { "PHASE", "ended" }) and client.phase == "ended", "Y4: the host can")
end

do -- Y6: tonight never counts toward tonight; the clock stops when most have left
    local att = {}
    for i = 1, 10 do
        att["P" .. i .. "-R"] = 300
    end
    local H = { first = { started = 1000, created = 1000, inst = 409, att = att, attSpan = 300 } }
    check(#R.RegularsFrom(H, "now", 409) == 10, "Y6 fixture: a 5-minute raid makes ten regulars")
    check(#R.RegularsFrom(H, "now", 409, 1600) == 0, "Y6: not when it was the first minutes of tonight")
    check(#R.RegularsFrom(H, "now", 409, 1000 + R.NIGHT + 1) == 10, "Y6: an earlier night still counts")
    local function names(n)
        local set = {}
        for i = 1, n do
            set["P" .. i .. "-R"] = true
        end
        return set
    end
    local S = { att = { ["P1-R"] = true } } -- P1: a legacy whole-night mark
    for _ = 1, 180 do -- three hours, 40 online
        R.Attend(S, names(40), 60)
    end
    check(S.attSpan == 10800 and S.att["P40-R"] == 10800 and S.att["P1-R"] == true, "Y6: a full raid counts")
    check(R.Attend(S, names(20), 60), "Y6: half the raid is still a raid")
    local counted = 0
    for _ = 1, 70 do -- 10 stay on for 70 minutes after the raid
        counted = counted + (R.Attend(S, names(10), 60) and 1 or 0)
    end
    check(S.att["P40-R"] >= 0.75 * S.attSpan, "Y6: staying on after the raid costs the leavers nothing")
    check(counted > 0 and counted < 45, "Y6: the clock stops, then starts again for a smaller raid")
end

do -- E1: export a raid (Discord text, CSV) and import raids from a sheet
    -- Names as Forever spells them, surname and realm.
    local AN, BO, CA, D = "Ann Stub-Realm", "Bob Stub-Realm", "Cat Stub-Other", "Dan Stub-Realm"
    local rec = R.NewSession("Host-Realm-100", HOST, "=MC", 100)
    rec.phase, rec.started, rec.ended, rec.inst = "ended", 100, 3700, 409
    rec.att, rec.attSpan, rec.bench = { [AN] = 3600, [BO] = 600, [D] = 3000 }, 3600, { [CA] = true }
    rec.items = {
        ["1"] = { itemString = "item:16800", state = "done", winner = AN, how = "open", rolls = { [AN] = 77 } },
        ["2"] = { itemString = "item:16801", state = "done", winner = D, how = "manual", rolls = {} },
        ["3"] = { itemString = "item:16802", state = "cancelled" },
    }
    rec.order = { "1", "2", "3" }
    local p = R.RaidPeople(rec)
    check(table.concat(p.present, ",") == AN .. "," .. D, "E1: present, sorted")
    check(p.bench[1] == CA and p.part[1] == BO and p.minutes[BO] == 10, "E1: bench, and part with minutes")
    check(R.SeenIn(rec)[D] and R.SeenIn(rec)[CA], "E1: attendance and bench keep their saved classes")
    local short = function(n)
        return (n:gsub("%-.*", ""))
    end
    local names = { ["item:16800"] = "Robes, Felheart", ["item:16801"] = "Belt" }
    local function itemName(s)
        return names[s]
    end
    local text = R.HistoryText(rec, "9 Oct", itemName, short)
    check(text:find("**Present (2):** Ann Stub, Dan Stub", 1, true), "E1: Discord text lists who was there")
    check(
        text:find("**Bench (1):** Cat Stub", 1, true) and text:find("Bob Stub (10 min)", 1, true),
        "E1: bench and part"
    )
    check(not text:find(R.NEXT_MESSAGE, 1, true), "E1: a short raid is one message")
    local big = R.NewSession("big", HOST, "Big", 1)
    for i = 1, 80 do
        big.items[tostring(i)] = { itemString = "item:" .. i, state = "done", winner = AN, how = "roll", rolls = {} }
        big.order[i] = tostring(i)
    end
    local long = R.HistoryText(big, "x", function()
        return "A long item name for the test"
    end, short)
    local parts, ok = 0, true
    for part in
        (long .. "\n\n" .. R.NEXT_MESSAGE .. "\n\n"):gmatch("(.-)\n\n" .. R.NEXT_MESSAGE:gsub("%-", "%%-") .. "\n\n")
    do
        parts = parts + 1
        ok = ok and #part <= R.DISCORD_MAX and part ~= ""
    end
    check(parts > 1 and ok, "E1: a long raid splits into messages Discord takes")

    local classes = { [AN] = "ROGUE", [D] = "WARRIOR" }
    local csv = R.HistoryCSV(rec, "2026-10-09 20:00", itemName, function(n)
        return classes[n]
    end)
    local lines = {}
    for line in csv:gmatch("[^\n]+") do
        lines[#lines + 1] = line
    end
    check(lines[1] == R.CSV_HEADER and #lines == 7, "E1: CSV header, 4 players and 2 wins")
    check(lines[2] == "2026-10-09 20:00,'=MC,409,present,Ann Stub-Realm,ROGUE,60,,,,", "E1: a title is never a formula")
    check(csv:find('won,Ann Stub-Realm,ROGUE,,16800,"Robes, Felheart",free roll,77', 1, true), "E1: a win, quoted name")

    local function importCtx(history)
        return {
            by = HOST,
            now = os.time({ year = 2026, month = 12, day = 19, hour = 12 }),
            time = function(y, m, d, hh, mm)
                return os.time({ year = y, month = m, day = d, hour = hh, min = mm })
            end,
            day = function(t)
                return os.date("%Y-%m-%d", t)
            end,
            canon = function(s)
                return R.ImportName(s, "Realm")
            end,
            itemKnown = function(id)
                return id ~= 99999
            end,
            history = history or {},
        }
    end
    -- Round trip: our own CSV back in gives the same raid.
    local got = assert(R.ImportCSV(csv, importCtx()))
    local back = got.raids[1]
    check(#got.raids == 1 and #got.problems == 0, "E1: our CSV imports cleanly")
    check(back.title == "=MC" and back.inst == 409 and back.imported and back.phase == "ended", "E1: the raid")
    local q = R.RaidPeople(back)
    check(table.concat(q.present, ",") == AN .. "," .. D and q.bench[1] == CA and q.part[1] == BO, "E1: who was there")
    local w = back.items[back.order[1]]
    check(w.winner == AN and w.itemID == 16800 and w.how == "open" and w.rolls[AN] == 77, "E1: the win, with its roll")
    check(back.items[back.order[2]].how == "manual" and #back.order == 2, "E1: given; removed items stay out")
    check(got.classes[AN] == "ROGUE" and got.classes[BO] == nil, "E1: classes come along")

    -- A sheet made by hand: the least it needs, tab-separated as a
    -- spreadsheet copies cells, spelling names its own way.
    local sheet = "date\traid\tplayer\titem id\n\n2026-11-02\tMolten Core\tann stub\t\n"
        .. "2026-11-02\tMolten Core\tBob-Stub\t16800\n2026-11-02\tMolten Core\tCat Stub-Other\t\n"
    got = assert(R.ImportCSV(sheet, importCtx()))
    back = got.raids[1]
    check(#got.raids == 1 and #got.problems == 0, "E1: a hand-made sheet imports")
    check(back.att["Ann Stub-Realm"] == true and back.att["Cat Stub-Other"] == true, "E1: names made whole")
    check(back.items["1"].winner == "Bob Stub-Realm" and back.att["Bob Stub-Realm"], "E1: a winner was there")
    check(os.date("%H:%M", back.started) == "20:00" and back.inst == nil, "E1: 20:00 without a time; no instance")

    -- Untrusted text: a bad line is skipped and named, never imported.
    local bad = "Date,Raid,Kind,Player,Item ID\n"
        .. "12/11/2026,MC,,Ann Stub,\n" -- line 2: not ISO
        .. "2026-02-31,MC,,Ann Stub,\n" -- 3: no such day
        .. "2027-06-01,MC,,Ann Stub,\n" -- 4: in the future
        .. "2026-11-02,,,Ann Stub,\n" -- 5: no raid
        .. "2026-11-02,MC,maybe,Ann Stub,\n" -- 6: unknown kind
        .. "2026-11-02,MC,,Ann,\n" -- 7: not a full name
        .. "2026-11-02,MC,won,Ann Stub,\n" -- 8: a win without an item
        .. "2026-11-02,MC,won,Ann Stub,99999\n" -- 9: no such item
        .. "2026-11-02,MC,absent,Bob Stub,\n" -- skipped quietly
        .. '"2026-11-02","MC",,"Cat Stub",\n' -- 11: fine, quoted
    got = assert(R.ImportCSV(bad, importCtx()))
    local lineNums = {}
    for _, why in ipairs(got.problems) do
        lineNums[#lineNums + 1] = why:match("^line (%d+)")
    end
    check(table.concat(lineNums, ",") == "2,3,4,5,6,7,8,9", "E1: each bad line named: " .. table.concat(lineNums, ","))
    check(
        #got.raids == 1 and got.raids[1].att["Cat Stub-Realm"] and not got.raids[1].att["Bob Stub-Realm"],
        "E1: the rest"
    )
    check(R.ImportCSV("Raid,Player\nMC,Ann Stub", importCtx()) == nil, "E1: no Date column: nothing")
    check(R.ImportCSV("", importCtx()) == nil, "E1: nothing pasted")
    check(R.ImportCSV(("x"):rep(R.IMPORT_MAX_TEXT + 1), importCtx()) == nil, "E1: too much at once")

    -- A raid the addon ran is never added twice; an import again replaces.
    local ran =
        R.NewSession("Host-Realm-200", HOST, "Molten Core", os.time({ year = 2026, month = 11, day = 2, hour = 19 }))
    ran.started = ran.created
    got = assert(R.ImportCSV(sheet, importCtx({ ["Host-Realm-200"] = ran })))
    check(
        #got.raids == 0 and got.dups[1]:find("History has Molten Core that day", 1, true),
        "E1: the addon's raid wins"
    )
    got = assert(
        R.ImportCSV(
            sheet:gsub("item id", "item id\tclass"):gsub("\t\n", "\t\tMAGE\n"),
            importCtx({ ["Host-Realm-200"] = ran })
        )
    )
    check(#got.raids == 0 and next(got.classes) == nil, "E1: no classes from a raid left out")
    got = assert(R.ImportCSV(sheet, importCtx({ ["import:2026-11-02:molten core"] = {} })))
    check(#got.raids == 1 and got.replaced == 1, "E1: importing again replaces")

    -- Imported raids count toward regulars like the addon's own.
    local rows = { "Date,Raid,Instance,Player" }
    for week = 1, 8 do
        for i = 1, 10 do
            rows[#rows + 1] = string.format("2026-10-%02d,MC,409,P%d Stub", week * 3, i)
        end
    end
    got = assert(R.ImportCSV(table.concat(rows, "\n"), importCtx()))
    local history = {}
    for _, r in ipairs(got.raids) do
        history[r.id] = r
    end
    local regs = R.RegularsFrom(history, nil, 409)
    check(#got.raids == 8 and #regs == 10 and regs[1] == "P1 Stub-Realm", "E1: imported raids make regulars")
    check(#R.RegularsFrom(history, nil, 469) == 0, "E1: only in their own instance")

    -- Without an instance, an imported raid shows in History and Stats but
    -- never picks regulars: it could be any raid.
    rows[1] = "Date,Raid,Player"
    for i = 2, #rows do
        rows[i] = rows[i]:gsub(",409,", ",")
    end
    got = assert(R.ImportCSV(table.concat(rows, "\n"), importCtx()))
    history = {}
    for _, r in ipairs(got.raids) do
        history[r.id] = r
    end
    check(got.raids[1].inst == nil and #R.RegularsFrom(history, nil, 409) == 0, "E1: no instance, no regulars")
    check(R.ImportName(" ann  stub ", "Realm") == "Ann Stub-Realm", "E1: a typed name gets our realm")
    check(R.ImportName("Ann-Stub-Other", "Realm") == "Ann Stub-Other", "E1: First-Surname-Realm")
    check(R.ImportName("Ann-Realm", "Realm") == "Ann-Realm", "E1: a name without a surname, our realm")
    check(R.ImportName("Ann, Stub", "Realm") == nil and R.ImportName("Ann", "Realm") == nil, "E1: junk is no name")
end

do -- E2: what sheets really look like (review round, 2026-12-19)
    local now = os.time({ year = 2026, month = 12, day = 19, hour = 12 })
    local index = R.NameIndex({ "Serv Aszune-Other", "Ann Stub-Realm", "Kim Lee-Realm", "Kim Park-Realm" })
    local names = { ["felheart robes"] = 16800 }
    local function e2ctx(history)
        return {
            by = HOST,
            now = now,
            time = function(y, m, d, hh, mm)
                return os.time({ year = y, month = m, day = d, hour = hh, min = mm })
            end,
            day = function(t)
                return os.date("%Y-%m-%d", t)
            end,
            canon = function(s)
                return R.ImportName(s, "Realm", index)
            end,
            itemByName = function(n)
                return names[n:lower()]
            end,
            instanceOf = function(title)
                return title:lower():find("^naxx") and 533 or title:lower():find("^molten core") and 409 or nil
            end,
            history = history or {},
        }
    end
    local function import(text, history)
        return R.ImportCSV(text, e2ctx(history))
    end
    -- Names: a first name or a known player fills in, realm and all.
    check(index.serv == "Serv Aszune-Other" and index.kim == false, "E2: name index, shared first names refused")
    check(R.ImportName("serv", "Realm", index) == "Serv Aszune-Other", "E2: a first name a known player has")
    check(R.ImportName("Serv Aszune", "Realm", index) == "Serv Aszune-Other", "E2: a known player keeps their realm")
    check(R.ImportName("Kim", "Realm", index) == nil, "E2: a first name two players share")
    check(R.ImportName("=cmd Smith", "Realm") == nil and R.TypedName("+a b") == nil, "E2: a name starts with a letter")
    check(R.ImportName("Zoë Grün", "Realm") == "Zoë Grün-Realm", "E2: accented names")
    -- No realm (realm nil): names come out as "First Surname", a sheet's realm dropped.
    local plain = R.NameIndex({ "Serv Aszune", "Kim Lee", "Kim Park" })
    check(R.ImportName("BoneBulwark") == "Bone Bulwark", "N1: a run-together name without a realm")
    check(R.ImportName("Ann Stub-CAMWOWEU5Realm1PvE") == "Ann Stub", "N1: a sheet's realm is dropped")
    check(R.ImportName("serv", nil, plain) == "Serv Aszune", "N1: a first name a known player has")
    check(R.ImportName("Serv Aszune-Old", nil, plain) == "Serv Aszune", "N1: a known player, realm dropped")
    check(R.ImportName("Ann Stub-2026") == nil, "N1: a number is no realm")
    check(R.Cut("Caf\195\169", 4) == "Caf" and R.Cut("Café", 5) == "Café", "E2: a cut never splits a letter")
    -- Excel's BOM, CRLF, other column names, absent rows, a second table.
    local got = assert(
        import(
            "\239\187\191Raid Date,Raid Name,Player Name,Attendance\r\n"
                .. "2026-11-02,Naxx,Serv,Present\r\n2026-11-02,Naxx,Ann Stub,Absent\r\n"
                .. "2026-11-02,naxx,Kim Lee,Yes\r\n\r\n"
                .. "Date,Raid,Player,Item\r\n2026-11-02,Naxx,Ann Stub,Felheart Robes\r\n"
                .. "2026-11-02,Naxx,Kim Lee,Robes of Nothing\r\n"
        )
    )
    local raid = got.raids[1]
    check(#got.raids == 1 and raid.id == "import:2026-11-02:naxx:533", "E2: BOM, CRLF, any case of a title: one raid")
    check(raid.att["Serv Aszune-Other"] == true and raid.inst == 533, "E2: other column names; instance by name")
    check(raid.items["1"] and raid.items["1"].winner == "Ann Stub-Realm", "E2: loot under its own header, by item name")
    check(
        #got.problems == 0 and raid.items["2"].name == "Robes of Nothing" and raid.items["2"].itemString == nil,
        "E2: an item the addon cannot find is kept by name"
    )
    -- What is wrong is said in the sheet's own words.
    local _, why = import("Day,Player\n2026-11-02,Ann Stub")
    check(why and why:find("Missing: Raid.", 1, true), "E2: the missing column is named")
    got = assert(
        import(
            "Date,Raid,Player,Status,Item ID,How\n2026-11-02,MC,Ann Stub,maybe,,\n"
                .. "2026-11-02,MC,Ann Stub,won,16800,bribe\n2026-11-02,MC,Serv,won,,\n"
        )
    )
    check(got.problems[1]:find('Status says "maybe"', 1, true), "E2: Kind names the sheet's column")
    check(got.problems[2]:find("How must be", 1, true) and got.problems[3]:find("Wowhead", 1, true), "E2: How, ID")
    check(#got.raids == 0, "E2: nothing read, nothing to add")
    _, why = import('Date,Raid,Player\n2026-11-02,"MC,Ann Stub\n2026-11-03,MC,Serv\n')
    check(why and why:find("Line 2 opens a quote", 1, true), "E2: a quote that never closes stops the import")
    -- A night the addon has is left out, whatever the sheet calls it.
    local ranNaxx = R.NewSession("h-1", HOST, "Naxx 12/12", os.time({ year = 2026, month = 11, day = 2, hour = 19 }))
    ranNaxx.started, ranNaxx.inst = ranNaxx.created, 533
    local sheet = "Date,Raid,Player\n2026-11-02,Naxxramas,Serv\n2026-11-02,Molten Core,Serv\n2026-11-02,Other,Serv"
    got = assert(import(sheet, { ["h-1"] = ranNaxx }))
    check(#got.dups == 2 and got.raids[1].title == "Molten Core", "E2: same night left out; another raid comes in")
    -- Discord: a huge list still fits messages.
    local big = R.NewSession("b", HOST, "Big", 1)
    big.att = {}
    for i = 1, 150 do
        big.att[("Player%03d Longsurname-Realm"):format(i)] = true
    end
    local _, parts = R.HistoryText(big, "x", tostring, function(n)
        return (n:gsub("%-.*", ""))
    end)
    local fits = #parts > 1
    for _, part in ipairs(parts) do
        fits = fits and #part <= R.DISCORD_MAX
    end
    check(fits, "E2: 150 players split into messages Discord takes")
end

do -- D1: raid posts pasted from Discord as they are (2026-12-19)
    local now = os.time({ year = 2026, month = 12, day = 19, hour = 12 })
    local index = R.NameIndex({ "Tarin Ashvale-Other" })
    local function d1ctx(history)
        return {
            by = HOST,
            now = now,
            time = function(y, m, d, hh, mm)
                return os.time({ year = y, month = m, day = d, hour = hh, min = mm })
            end,
            day = function(t)
                return os.date("%Y-%m-%d", t)
            end,
            canon = function(s)
                return R.ImportName(s, "Realm", index)
            end,
            itemByName = function(n)
                return n:lower() == "felheart robes" and 16800 or nil
            end,
            instanceOf = function(n)
                n = n:lower()
                return n == "the barrow deeps" and 3052 or n == "molten core" and 409 or nil
            end,
            history = history or {},
        }
    end
    local post = table.concat({
        "10-man Team Mira, The Barrow Deeps attendance, Thu 12/17/26 (4 players)",
        "Taken by MiraHolt at 9:03 PM",
        "",
        "Paladin (1): TarinAshvale",
        "Mage (2): MiraHolt, \195\129sta\195\137lan",
        "Owl statues (1): NopeNope",
        "",
        "Thu 12/17, The Barrow Deeps",
        "\226\128\162 MiraHolt [Felheart Robes] \194\183 MS 49",
        "\226\128\162 OrrenVale** [Gloves of Nothing]",
        "\226\128\162 MiraHolt [Shiny Ring] -Disenchanted-",
        "\226\128\162 TarinAshvale [Cloak] \194\183 OS 12",
        "",
        "Owl statues",
        "Trix",
        "",
        "Team Mira loot, all time (2 items)",
        "Thu 12/17, The Barrow Deeps",
        "\226\128\162 MiraHolt [Felheart Robes] \194\183 MS 49",
        "Mon 12/7, Molten Core",
        "- TarinAshvale [Cloak]",
        "",
        "Team Sing, Hyjal Summit attendance, Thu 10/12/26 (1 players)",
        "Warrior (1): BramKell",
        "Notes 1/2, Ragnaros",
        "\226\128\162 BramKell [Bad Gloves]",
    }, "\r\n")
    local got = assert(R.ImportCSV(post, d1ctx()))
    local by = {}
    for _, r in ipairs(got.raids) do
        by[r.id] = r
    end
    local r17 = by["import:2026-12-17:10-man team mira:3052"]
    check(#got.raids == 3 and r17 and r17.inst == 3052, "D1: one raid per post, instance by its name")
    check(r17.title == "10-man Team Mira" and r17.att["Tarin Ashvale-Other"], "D1: team as the title, known player")
    check(r17.att["Mira Holt-Realm"] and r17.att["\195\129sta \195\137lan-Realm"], "D1: names run together are split")
    check(not r17.att["Nope Nope-Realm"] and not r17.att["Trix-Realm"], "D1: other lines are skipped")
    check(r17.att["Orren Vale-Realm"] and got.classes["Mira Holt-Realm"] == "MAGE", "D1: winners there, classes kept")
    local i1, i2, i3 = r17.items["1"], r17.items["2"], r17.items["3"]
    check(#r17.order == 3 and i1.itemString == "item:16800" and i1.rolls[i1.winner] == 49, "D1: roll and item")
    check(i2.itemString == nil and i2.name == "Gloves of Nothing" and i2.how == "manual", "D1: unknown item by name")
    check(i3.how == "open" and i3.rolls[i3.winner] == 12, "D1: an OS roll is a free roll")
    check(
        #got.problems == 1 and got.problems[1]:find('^line 11: %[Shiny Ring%] is marked "Disenchanted"'),
        "D1: a marked item is nobody's win"
    )
    check(
        by["import:2026-12-07:molten core:409"] and by["import:2026-12-07:molten core:409"].inst == 409,
        "D1: loot alone"
    )
    check(by["import:2026-12-10:team sing"] ~= nil, "D1: the weekday says the day comes first")
    -- A win known by name goes everywhere a win goes.
    local history = { [r17.id] = r17 }
    local d1wins = R.Wins(history)
    check(d1wins.byPlayer["Orren Vale-Realm"][1].name == "Gloves of Nothing", "D1: wins list a name-only win")
    check(R.PlayerStats(history)["Orren Vale-Realm"].won == 1, "D1: stats count it")
    local text = R.HistoryText(r17, "x", function(s)
        return assert(s) and "Felheart Robes"
    end, tostring)
    check(text:find("[Gloves of Nothing] - Orren Vale-Realm (given)", 1, true), "D1: Discord text")
    local csv = R.HistoryCSV(r17, "2026-12-17 20:00", function()
        return "Felheart Robes"
    end, function() end)
    local again = assert(R.ImportCSV(csv, d1ctx()))
    check(again.raids[1].items["2"].name == "Gloves of Nothing", "D1: CSV round trip of a name-only win")
    local _, why = R.ImportCSV("hello there", d1ctx())
    check(why and why:find("not a raid post from Discord", 1, true), "D1: neither a post nor a sheet")
    -- A month 0 or a line of brackets: no error, no freeze (security review, 2026-12-21).
    local ok =
        pcall(R.ImportCSV, "Team, Molten Core attendance, Thu 0/5/26 (1 players)\nThu 5/0, Molten Core\n", d1ctx())
    check(ok, "D1: a month or day of 0 is refused, not an error")
    local t0 = os.clock()
    pcall(R.ImportCSV, "Thu 12/17, Molten Core\nAnn " .. string.rep("[", 40000), d1ctx())
    check(os.clock() - t0 < 1, "D1: a 40000-letter line imports in under a second")
    -- One team, two instances, one day: two raids (review round, 2026-12-23).
    local two = table.concat({
        "Team Mira, The Barrow Deeps attendance, Thu 12/17/26 (2 players)",
        "Mage (2): MiraHolt, TarinAshvale",
        "Thu 12/17, The Barrow Deeps",
        "\226\128\162 MiraHolt [Robe A] \194\183 MS 49",
        "",
        "Team Mira, Molten Core attendance, Thu 12/17/26 (1 players)",
        "Mage (1): MiraHolt",
        "Thu 12/17, Molten Core",
        "\226\128\162 MiraHolt [Staff B] \194\183 MS 80",
    }, "\n")
    local split = assert(R.ImportCSV(two, d1ctx()))
    local bd, mc = split.raids[1], split.raids[2]
    check(#split.raids == 2 and bd.inst == 3052 and mc.inst == 409, "R12: two instances on one day are two raids")
    check(
        #bd.order == 1 and #mc.order == 1 and not mc.att["Tarin Ashvale-Other"],
        "R12: each with its own loot and players"
    )
    check(bd.id == "import:2026-12-17:team mira:3052" and mc.id ~= bd.id, "R12: the instance is in the raid's id")
    -- A raid imported before the instance was in the id is still replaced.
    local before = { ["import:2026-12-17:team mira"] = { imported = true, inst = 3052 } }
    split = assert(R.ImportCSV(two, d1ctx(before)))
    check(
        split.replaced == 1 and split.raids[1].id == "import:2026-12-17:team mira" and split.raids[2].inst == 409,
        "R12: an earlier import keeps its id and is replaced"
    )
    -- A sheet with the instance typed on one row only is still one raid,
    -- whichever row has it.
    for _, rows in ipairs({
        "2026-11-02,Team,Ann Stub,Molten Core\n2026-11-02,Team,Bob Cobb,\n",
        "2026-11-02,Team,Ann Stub,\n2026-11-02,Team,Bob Cobb,Molten Core\n",
    }) do
        local one = assert(R.ImportCSV("Date,Raid,Player,Instance\n" .. rows, d1ctx()))
        local r = one.raids[1]
        check(
            #one.raids == 1 and r.inst == 409 and r.id == "import:2026-11-02:team:409",
            "R12: a blank Instance cell belongs to the day's raid"
        )
        local n = 0
        for _ in pairs(r.att) do
            n = n + 1
        end
        check(n == 2, "R12: with both players in it")
    end
end

-- ---- wishlists (up to MAX_WISH items per player per raid) -------------------
local function lockA(who) -- a win elsewhere, without a roll
    local op = { "LOCK", who, 1 }
    host, client = assert(R.Apply(host, op)), assert(R.Apply(client, op))
end

do -- WL1: the cap, duplicates and bad entries refuse the whole list
    fresh()
    check(R.MAX_WISH == 5, "WL1: five items")
    check(act(A, { "RES", "1,2,3,4,5" }) and #R.WishList(client, A) == 5, "WL1: five items are fine")
    check(act(A, { "RES", "1,2,3,4,5,6" }) == nil, "WL1: six are refused")
    check(#R.WishList(client, A) == 5, "WL1: a refused list changes nothing")
    local _, why = act(B, { "RES", "7,7" })
    check(why and why:find("only once"), "WL1: a duplicate is refused")
    check(act(B, { "RES", "7,,8" }) == nil and act(B, { "RES", "7,x" }) == nil, "WL1: empty and junk entries")
    check(act(B, { "RES", "7,0" }) == nil and act(B, { "RES", "7,-3" }) == nil, "WL1: ids below 1")
    check(act(B, { "RES", "7,1.5" }) == nil and act(B, { "RES", "99999999999" }) == nil, "WL1: fractions and huge ids")
    check(act(B, { "RES", "7," }) == nil, "WL1: a trailing comma")
    check(next(client.wishes[B] or {}) == nil, "WL1: nothing was kept for B")
    -- Apply is the second gate: the wire is untrusted.
    check(R.Apply(client, { "RES", B, "1,2,3,4,5,6" }) == nil, "WL1: Apply refuses six too")
    check(R.Apply(client, { "RES", B, "4,4" }) == nil, "WL1: Apply refuses a duplicate")
    check(R.Apply(client, { "RES", B, "1e3" }) == nil, "WL1: Apply refuses 1e3")
end

do -- WL2: replace the whole list, same list sends nothing, empty clears
    fresh()
    act(A, { "RES", "9,3" })
    check(table.concat(R.WishList(client, A), ",") == "3,9", "WL2: stored sorted")
    check(#act(A, { "RES", "3,9" }) == 0 and #act(A, { "RES", "9,3" }) == 0, "WL2: unchanged sends nothing")
    act(A, { "RES", "4" })
    check(table.concat(R.WishList(client, A), ",") == "4", "WL2: a new list replaces the old")
    act(A, { "RES", "" })
    check(client.wishes[A] == nil, "WL2: empty clears")
    act(A, { "RES", "4" })
    act(A, { "RES", 0 })
    check(client.wishes[A] == nil, "WL2: 0 clears too")
end

do -- WL3: the list locks when the first item goes up, and with the raid
    fresh()
    act(A, { "RES", "5,6" })
    act(HOST, { "ADD", "item:7" })
    check(act(A, { "RES", "5" }) == nil and act(B, { "RES", "5" }) == nil, "WL3: closed once an item is added")
    check(act(A, { "RES", "" }) == nil, "WL3: clearing is closed too")
    fresh()
    act(HOST, { "PHASE", "live" })
    check(act(A, { "RES", "5" }) == nil, "WL3: closed in a live raid")
    fresh()
    act(A, { "RES", "5" })
    act(A, { "SPEC", "WARRIOR.ARMS" })
    act(HOST, { "PHASE", "live" })
    check(act(A, { "SPEC", "WARRIOR.PROT" }) == nil, "WL3: spec is frozen with the list")
    check(act(HOST, { "SETSPEC", A, "WARRIOR.PROT" }) == nil, "WL3: an officer cannot change a wisher's spec")
end

do -- WL4: each wished item passes the checks a reserve passed; one that
    -- fails is left off and the rest still counts (a stale cache or spec on
    -- the host must not cost a player their whole list)
    fresh()
    ctx.itemKnown = function(id)
        return id ~= 404
    end
    local ops, _, off = act(A, { "RES", "5,404" })
    check(
        ops and R.Wished(client, A, 5) and not R.Wished(client, A, 404),
        "WL4: an unknown item is left off, the rest counts"
    )
    check(off and off.ids[1] == 404 and off.why == "No item has that ID.", "WL4: and the asker is told which")
    local again, why = act(A, { "RES", "5,404" })
    check(again == nil and why == "No item has that ID.", "WL4: only the unknown item new: refused, with why")
    ctx.itemKnown = nil
    ctx.describe = function(link)
        return link == "item:5" and R.ClassBit(8) or 0, ""
    end
    fresh()
    ops, _, off = act(A, { "RES", "6,5" })
    check(
        ops and R.WishList(client, A)[1] == 6 and #R.WishList(client, A) == 1 and off.ids[1] == 5,
        "WL4: an item the class cannot use is left off"
    )
    ops, _, off = act(A, { "RES", "5" })
    check(ops and #R.WishList(client, A) == 0 and off.ids[1] == 5, "WL4: a removal in the same list still counts")
    check(act(A, { "RES", "5" }) == nil, "WL4: alone, it is refused")
    check(act(C, { "RES", "6,5" }), "WL4: a mage can")
    ctx.describe = nil
end

do -- WL5: a lone unlocked wisher gets it outright; others stay out
    fresh()
    act(A, { "RES", "500,2" })
    act(B, { "RES", "3" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:500" })
    local _, note = act(HOST, { "START", "1" })
    check(note == "On a wishlist.", "WL5: announced")
    act(HOST, { "CALL", "1" })
    check(client.items["1"].winner == A and client.items["1"].how == "reserve", "WL5: outright, how = reserve")
    check(not R.Wished(client, A, 500) and R.Wished(client, A, 2), "WL5: the item leaves the list, the rest stay")
    check(snapshotMatches(), "WL5: snapshot round trip after a win")
end

do -- WL6: unlocked wishers roll, a locked one steps aside
    fresh()
    for _, n in ipairs({ A, B, C }) do
        act(n, { "RES", "500,501" })
    end
    act(HOST, { "PHASE", "live" })
    lockA(A)
    act(HOST, { "ADD", "item:500" })
    local _, note = act(HOST, { "START", "1" })
    local it = client.items["1"]
    check(it.restrict[B] and it.restrict[C] and not it.restrict[A], "WL6: only the unlocked wishers")
    check(note:find("several"), "WL6: announced")
    act(HOST, { "CALL", "1" })
    check(act(HOST, { "ROLLSEEN", A, 99, 1, 100 }) == nil, "WL6: the locked wisher cannot roll")
    act(HOST, { "ROLLSEEN", B, 20, 1, 100 })
    act(HOST, { "ROLLSEEN", C, 60, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == C and R.Wished(client, C, 501) and not R.Wished(client, C, 500), "WL6: C wins")
    check(R.Wished(client, A, 500), "WL6: A keeps the wish")
    check(snapshotMatches(), "WL6: snapshot round trip")
end

do -- WL7: every wisher already won: they roll among themselves
    fresh()
    for _, n in ipairs({ A, B }) do
        act(n, { "RES", "500" })
    end
    act(C, { "RES", "3" })
    act(HOST, { "PHASE", "live" })
    lockA(A)
    lockA(B)
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    local it = client.items["1"]
    check(it.mode == "reserve" and it.restrict[A] and it.restrict[B] and not it.restrict[C], "WL7: all locked wishers")
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 30, 1, 100 })
    act(HOST, { "ROLLSEEN", B, 70, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].winner == B and client.items["1"].how == "reserve", "WL7: highest locked wisher wins")
end

do -- WL8: one locked wisher alone: the normal flow, an unreserved item
    fresh()
    act(A, { "RES", "500" })
    act(HOST, { "PHASE", "live" })
    lockA(A)
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    check(client.items["1"].mode == "normal" and client.items["1"].state == "interest", "WL8: normal interest")
    check(not R.CanWant(client, client.items["1"], A, CLASS[A]), "WL8: the locked wisher has no way in")
    check(R.CanWant(client, client.items["1"], B, CLASS[B]), "WL8: others ask as usual")
end

do -- WL9: regulars roll first inside the priority group; locked regulars do not
    fresh()
    host.dry, client.dry = { [A] = true, [C] = true }, { [A] = true, [C] = true }
    for _, n in ipairs({ A, B, C }) do
        act(n, { "RES", "500" })
    end
    act(HOST, { "PHASE", "live" })
    lockA(C) -- a locked regular is not in the group at all
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    check(
        client.items["1"].restrict[A] and client.items["1"].restrict[B] and not client.items["1"].restrict[C],
        "WL9: group"
    )
    local _, note = act(HOST, { "CALL", "1" })
    check(client.items["1"].winner == A and client.items["1"].how == "reserve", "WL9: the lone unlocked regular wins")
    check(note and note:find("Only one regular", 1, true), "WL9: no roll needed, and the raid is told why")
    check(
        client.items["1"].restrict[A] and not client.items["1"].restrict[B],
        "WL9: narrowed to the winner, so the master looter's copy hands it over"
    )
end

do -- WL10: nobody in the group rolls: widens after the timer, then opens up
    fresh()
    host.dry, client.dry = { [A] = true, [C] = true }, { [A] = true, [C] = true }
    for _, n in ipairs({ A, B, C }) do
        act(n, { "RES", "500" })
    end
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" })
    ctx.rollingSince = function()
        return ctx.now - R.RollWait(host) - 1
    end
    local _, note = act(HOST, { "CLOSE", "1" })
    check(client.items["1"].restrict[B] and note:find("Every wisher"), "WL10: every wisher can roll after the wait")
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].state == "interest" and client.items["1"].mode == "normal", "WL10: then anyone it suits")
    ctx.rollingSince = nil
end

do -- WL11: undo puts the item back, even with the list refilled to the cap
    fresh()
    act(A, { "RES", "1,2,3,4,500" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" })
    check(#R.WishList(client, A) == 4 and client.locks[A], "WL11: used, locked")
    check(snapshotMatches(), "WL11: snapshot of a used wish")
    act(HOST, { "UNDO", "1" })
    check(table.concat(R.WishList(client, A), ",") == "1,2,3,4,500" and not client.locks[A], "WL11: back on the list")
    check(snapshotMatches(), "WL11: snapshot after the undo")
end

do -- WL12: old history (rec.reserves) and new (rec.wishes) both read
    local old = { started = 1, created = 1, specs = {}, reserves = { [C] = 5 }, items = {} }
    local new = { started = 2, created = 2, specs = {}, wishes = { [B] = { [5] = true } }, items = {} }
    check(R.SeenIn(old)[C] and R.SeenIn(new)[B], "WL12: SeenIn reads both")
    local text = R.HistoryText(
        {
            title = "T",
            order = { "1" },
            items = { ["1"] = { state = "done", winner = A, how = "reserve", itemString = "item:5", rolls = {} } },
        },
        "d",
        function()
            return "Thing"
        end,
        tostring
    )
    check(text:find("(wishlist)", 1, true) and not text:find("reserve"), "WL12: Discord text says wishlist")
    local csv = "date\traid\tplayer\titem id\thow\n2026-11-02\tMolten Core\tann stub\t16800\twishlist\n"
        .. "2026-11-02\tMolten Core\tBob-Stub\t16801\treserve\n"
    local got = assert(R.ImportCSV(csv, {
        by = HOST,
        now = os.time({ year = 2026, month = 12, day = 19, hour = 12 }),
        time = function(y, m, d, hh, mm)
            return os.time({ year = y, month = m, day = d, hour = hh, min = mm })
        end,
        day = function(t)
            return os.date("%Y-%m-%d", t)
        end,
        canon = function(n)
            return R.ImportName(n, "Realm")
        end,
        history = {},
    }))
    local raid = got.raids[1]
    check(
        #got.problems == 0 and raid.items[raid.order[1]].how == "reserve" and raid.items[raid.order[2]].how == "reserve",
        "WL12: CSV How accepts wishlist and reserve"
    )
    local out = R.HistoryCSV(raid, "2026-11-02 20:00", function()
        return "X"
    end, function() end)
    check(out:find(",wishlist", 1, true), "WL12: CSV export says wishlist")
end

do -- WL13: a session saved before wishlists does not crash
    local S = R.NewSession("old", HOST, "t", 1)
    S.wishes = nil
    check(R.Wished(S, A, 5) == false and #R.WishList(S, A) == 0 and select(2, R.Wishers(S, 5)) == 0, "WL13: reads")
    check(R.Apply(S, { "RES", A, "5" }) and R.Wished(S, A, 5), "WL13: a RES makes the table")
end

do -- DG1: the host's fingerprint (BEAT) tells a copy that missed an op
    fresh()
    act(A, { "RES", "500,501" })
    act(B, { "SPEC", "PALADIN.HOLY" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    check(R.Digest(host) == R.Digest(client), "DG1: same session, same fingerprint")
    local function missed(op)
        local before = R.Digest(client)
        assert(R.Apply(host, op))
        local differs = R.Digest(host) ~= before
        assert(R.Apply(client, op)) -- caught up again
        return differs
    end
    check(missed({ "WANT", "1", B, 1 }), "DG1: a missed want shows")
    act(HOST, { "CALL", "1" })
    check(missed({ "ROLL", "1", A, 40 }), "DG1: a missed roll shows")
    check(missed({ "SPEC", C, "MAGE.FIRE" }), "DG1: a missed spec shows")
    check(missed({ "ADD", "2", "item:2" }), "DG1: a missed item shows")
    act(HOST, { "CLOSE", "1" })
    check(R.Digest(host) == R.Digest(client), "DG1: still the same after a win")
    local wl = R.Apply(nil, { "NEW", "x-1", HOST, "x", 1 })
    local before = R.Digest(wl)
    R.Apply(wl, { "RES", A, "5" })
    check(R.Digest(wl) ~= before, "DG1: a wishlist shows")
    R.Apply(wl, { "RES", A, "" })
    check(R.Digest(wl) == before, "DG1: an emptied wishlist is no wishlist")
end

do -- WL14: Not interested on a wished item takes it off the wishlist
    fresh()
    act(A, { "RES", "500,501" })
    act(B, { "RES", "500" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    local ops, _, off = act(A, { "WANT", "1", 0 })
    check(
        ops and not R.Wished(client, A, 500) and R.Wished(client, A, 501),
        "WL14: the item leaves A's list, the rest stays"
    )
    check(off and off.ids[1] == 500, "WL14: and A is told")
    local _, note = act(HOST, { "CALL", "1" })
    check(client.items["1"].winner == B, "WL14: the other wisher gets it")
    check(note and note:find("Only one player who wished", 1, true), "WL14: with a line saying why there is no roll")
    fresh()
    act(A, { "RES", "500" })
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 0 })
    _, note = act(HOST, { "CALL", "1" })
    check(
        client.items["1"].state == "interest" and client.items["1"].mode == "normal",
        "WL14: no wisher left: as usual"
    )
    check(note and note:find("No wisher can take it now", 1, true), "WL14: and the raid is told")
end

do -- WL15: what a wisher is told when the spec is locked, and after Undo win
    fresh()
    act(A, { "SPEC", "WARRIOR.ARMS" })
    act(B, { "SPEC", "PALADIN.HOLY" })
    act(A, { "RES", "500" })
    act(HOST, { "PHASE", "live" })
    local _, why = act(A, { "SPEC", "WARRIOR.PROT" })
    check(why and why:find("With a wishlist", 1, true), "WL15: a wisher is told the spec stays with the list")
    _, why = act(B, { "SPEC", "PALADIN.PROT" })
    check(why and why:find("Ask an officer", 1, true), "WL15: others are sent to an officer")
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" })
    _, why = act(HOST, { "UNDO", "1" })
    check(why and why:find("Click Start", 1, true), "WL15: Undo win says the item waits for Start")
end

do -- R1: a /roll before rolls are called is answered
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:500" })
    act(HOST, { "START", "1" })
    local ops, why = act(HOST, { "ROLLSEEN", A, 50, 1, 100 })
    check(ops == nil and why and why:find("aren't open yet", 1, true), "R1: an early roll is told to wait")
    ops, why = act(HOST, { "ROLLSEEN", A, 5, 1, 10 })
    check(ops == nil and why == nil, "R1: a /roll 10 for something else is not")
    ops, why = act(HOST, { "ROLLSEEN", "Stranger-Realm", 50, 1, 100 })
    check(ops == nil and why == nil, "R1: nor a bystander's")
end

do -- R2: a wish refused for spec says what to do with no spec on record
    fresh()
    ctx.describe = function()
        return 0, "WARRIOR.PROT"
    end
    R.CLASS_SPECS.WARRIOR = { "WARRIOR.ARMS", "WARRIOR.FURY", "WARRIOR.PROT" } -- as RLC_Specs.lua fills it
    local _, why = act(A, { "RES", "500" })
    check(why and why:find("Ask an officer to set your loot spec", 1, true), "R2: no spec: ask an officer")
    act(A, { "SPEC", "WARRIOR.FURY" })
    _, why = act(A, { "RES", "500" })
    check(why and why:find("your class or loot spec", 1, true), "R2: with a spec: the usual reason")
    ctx.describe, R.CLASS_SPECS.WARRIOR = nil, nil
end

-- Packed snapshots: pieces that each fill a message, any byte but 0 on the
-- wire, whole only once every piece is in (RLC_Net.lua, 2026-12-21).
do
    local all = {}
    for b = 0, 255 do
        all[#all + 1] = string.char(b)
    end
    local function same(x)
        return x
    end
    local enc = { R.EncodeOp({ "NEW", "Host-Realm-1", HOST, "Raid", 1 }), table.concat(all) .. "\t" .. "x" }
    local pieces = R.Pieces(enc, same, "12", 60)
    local wire = table.concat(pieces)
    check(#pieces > 4 and not wire:find("%z"), "Pieces: no byte 0 on the wire")
    local fits = true
    for _, p in ipairs(pieces) do
        fits = fits and #p <= 60 and p:byte(1) == 2
    end
    check(fits, "Pieces: each fits its message and starts with byte 2")
    local buf, ops, text = {}, nil, nil
    local function grab(x)
        text = x
        return x
    end
    for i = #pieces, 1, -1 do
        check(ops == nil, "AddPiece: nothing before the last piece")
        ops = R.AddPiece(buf, pieces[i], grab)
        R.AddPiece(buf, pieces[i], grab) -- a piece heard twice changes nothing
    end
    check(ops and ops[1][1] == "NEW" and text == table.concat(enc, "^"), "AddPiece: every byte back")
    local _, bad = R.AddPiece({}, "\2" .. "1,3/2:x", same)
    check(bad, "AddPiece: a piece past the count is refused")
    _, bad = R.AddPiece({}, "\2" .. "1,1/" .. (R.MAX_PIECES + 1) .. ":x", same)
    check(bad, "AddPiece: more pieces than any raid needs are refused")
    buf = {}
    R.AddPiece(buf, R.Pieces(enc, same, "1", 60)[1], same)
    local again = R.Pieces(enc, same, "2", 60)
    for i = 2, #again do
        ops = R.AddPiece(buf, again[i], same)
    end
    check(ops == nil, "AddPiece: a newer resend from the sender starts over")
    ops, bad = R.AddPiece(buf, again[1], function() end)
    check(ops == nil and bad, "AddPiece: a whole that will not unpack is refused")
    check(R.Pieces(enc, function() end, "3", 60) == nil, "Pieces: nothing when the client can't pack")
end

-- ByRules: master loot gives only a win the rules decided. An open roll
-- puts a player without an item ahead of a higher roll from one with an
-- item: still the rules' pick, not a by-hand give (code review, 2026-12-21).
do
    fresh()
    local function go(who, req)
        assert(act(who, req))
    end
    go(HOST, { "ADD", "item:100" })
    go(HOST, { "START", "1" })
    go(A, { "WANT", "1", 1 })
    go(HOST, { "CALL", "1" })
    go(HOST, { "ROLLSEEN", A, 50, 1, 100 })
    go(HOST, { "CLOSE", "1" })
    go(HOST, { "ADD", "item:101" })
    go(HOST, { "START", "2" })
    go(HOST, { "CALL", "2" })
    go(HOST, { "CALL", "2" })
    go(HOST, { "ROLLSEEN", A, 90, 1, 100 })
    go(HOST, { "ROLLSEEN", B, 10, 1, 100 })
    go(HOST, { "CLOSE", "2" })
    local it = host.items["2"]
    check(it.winner == B and R.Top(it) == A, "ByRules: open roll, the lower roll without an item wins")
    check(R.ByRules(it, B, ctx.classOf), "ByRules: and that is the rules' pick")
    check(not R.ByRules({ how = "manual", rolls = { [B] = 99 } }, B, ctx.classOf), "ByRules: by hand is not")
    check(
        not R.ByRules({ how = "open", rolls = { [A] = 90, [B] = 10 } }, B, ctx.classOf),
        "ByRules: open to a lower roll"
    )
    check(R.ByRules({ how = "open", rolls = { Gone = 90, [B] = 10 } }, B, ctx.classOf), "ByRules: who left drops out")
    check(R.ByRules({ how = "reserve", rolls = {}, restrict = { [B] = true } }, B, ctx.classOf), "ByRules: one wisher")
end

do -- R8: undo of a free win keeps a lock an officer set by hand
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "LOCK", A, 1 }) -- Ann got loot outside the addon
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "START", "1" })
    act(HOST, { "CALL", "1" }) -- nobody wants it: open
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 77, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    check(client.items["1"].how == "open" and client.locks[A], "R8 fixture: a locked player won a free roll")
    act(HOST, { "UNDO", "1" })
    check(host.locks[A] and client.locks[A], "R8: the undo leaves the officer's lock")
    -- Unlocked by hand since: the undo must not lock them again.
    act(HOST, { "LOCK", A, 0 })
    act(HOST, { "AWARD", "1", A })
    act(HOST, { "UNDO", "1" })
    check(not host.locks[A] and not client.locks[A], "R8: a lock taken off by hand stays off")
    -- A lock that stood for a free win (F7) goes with that win.
    fresh()
    act(HOST, { "PHASE", "live" })
    act(HOST, { "ADD", "item:1" })
    act(HOST, { "ADD", "item:2" })
    act(HOST, { "START", "1" })
    act(A, { "WANT", "1", 1 })
    act(HOST, { "CALL", "1" })
    act(HOST, { "ROLLSEEN", A, 60, 1, 100 })
    act(HOST, { "CLOSE", "1" })
    act(HOST, { "START", "2" })
    act(HOST, { "CALL", "2" })
    act(A, { "WANT", "2", 1 })
    act(HOST, { "CALL", "2" })
    act(HOST, { "ROLLSEEN", A, 80, 1, 100 })
    act(HOST, { "CLOSE", "2" })
    act(HOST, { "UNDO", "1" })
    act(HOST, { "UNDO", "2" })
    check(not host.locks[A] and not client.locks[A], "R8: with no win and no hand lock left, the player is unlocked")
end

print(string.format("test_rules: %d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
