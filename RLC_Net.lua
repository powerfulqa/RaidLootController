-- RLC_Net.lua
-- Addon-message transport over the group channel.
--
-- Every outgoing op goes into one queue. A ticker packs as many queued ops as
-- fit into one message and sends it when:
--   * we are in a group (solo, ops only ever apply locally),
--   * chat messaging is not locked down (on this client addon messages are
--     blocked during encounters; the queue simply waits it out), and
--   * the local send budget allows it. The client throttles addon messages
--     per prefix; a refused send stays queued and is retried.
--
-- Trust: ops are accepted only from the session host (NEW only from the
-- group leader or an assistant). Requests ("?OP") are acted on only by the
-- host, which re-checks everything in Rules.Intent.
local _, NS = ...
local Rules = NS.Rules

local Net = {}
NS.Net = Net

-- Two prefixes, so a large catalogue upload never eats the send budget that
-- live rolls need (the client throttles per prefix).
-- Live session; the digit is the protocol version. 2 since v0.13.0, when
-- names lost their realm: a v0.12 copy names players differently, so it
-- hears nothing rather than half a raid.
local PREFIX = "RLC2"
local CAT_PREFIX = "RLCC" -- loot catalogue sharing
-- A group demo (/rlc groupdemo, RLC_Demo.lua) on a prefix of its own: real
-- raids never read its ops, and copies older than it never hear it.
local DEMO_PREFIX = "RLCD"
local LIMIT = 250 -- bytes per message; the client hard limit is 255
local BURST, REGEN = 6, 1 -- messages in a burst, messages per second after

-- MANDATORY on this client: without it CHAT_MSG_ADDON is never delivered
-- for a prefix, and the symptom is silence, not an error.
-- The result codes go in /rlc report by the game's name (0 is Success).
local registered = {}
for _, p in ipairs({ PREFIX, CAT_PREFIX, DEMO_PREFIX }) do
    local code = C_ChatInfo.RegisterAddonMessagePrefix(p)
    for name, v in pairs(Enum.RegisterAddonMessagePrefixResult or {}) do
        if v == code then
            code = name
        end
    end
    registered[#registered + 1] = p .. " " .. tostring(code)
end

local function groupChannel()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    elseif IsInRaid() then
        return "RAID"
    elseif IsInGroup() then
        return "PARTY"
    end
end

local function guildChannel()
    return IsInGuild() and "GUILD" or nil
end

local tokens = { [PREFIX] = BURST, [CAT_PREFIX] = BURST, [DEMO_PREFIX] = BURST }
-- Served in this order every tick, so live traffic always goes first.
local lanes = {
    { prefix = PREFIX, channel = groupChannel, queue = {} },
    { prefix = DEMO_PREFIX, channel = groupChannel, queue = {} },
    { prefix = CAT_PREFIX, channel = groupChannel, queue = {} },
    { prefix = CAT_PREFIX, channel = guildChannel, queue = {} },
}
local LIVE, DEMO, CAT_GROUP, CAT_GUILD = lanes[1], lanes[2], lanes[3], lanes[4]
-- Each lane's queue is read from `head`: sent ops stay in place (no shift,
-- and no holes that would break #queue) until the queue empties.
for _, lane in ipairs(lanes) do
    lane.head = 1
end
local function pending(lane)
    return #lane.queue - lane.head + 1
end

-- Demo mode sends nothing: its session, history and catalogue are fake.
-- A group demo's raid goes to the group, on its own lane.
local function demo()
    return NS.Demo ~= nil and NS.Demo.active == true
end
local function groupDemo()
    return demo() and NS.Demo.group ~= nil
end
-- The lane our session's ops travel on: none in a solo demo.
local function sessionLane()
    if not demo() then
        return LIVE
    end
    return groupDemo() and DEMO or nil
end

function Net.Queue(op)
    local lane = sessionLane()
    if lane then
        lane.queue[#lane.queue + 1] = Rules.EncodeOp(op)
    end
end

-- dest: "GROUP" or "GUILD".
function Net.QueueCatalog(op, dest)
    if demo() then
        return
    end
    local lane = dest == "GUILD" and CAT_GUILD or CAT_GROUP
    -- A full catalogue (records plus its instance and boss lines) fits;
    -- the cap only stops a runaway. Dropping part of an answer would leave
    -- the asker with a hole nobody fills, since others saw it answered.
    if pending(lane) < 25000 then
        lane.queue[#lane.queue + 1] = Rules.EncodeOp(op)
    end
end

local RESULT = Enum.SendAddonMessageResult or {}
local SUCCESS = RESULT.Success or 0
-- Errors a retry can never fix: drop the message instead of blocking the lane.
local PERMANENT = {
    [RESULT.InvalidPrefix or 1] = true,
    [RESULT.InvalidMessage or 2] = true,
    [RESULT.InvalidChatType or 4] = true,
    [RESULT.TargetRequired or 6] = true,
    [RESULT.InvalidChannel or 7] = true,
    -- The server disagrees with IsInGroup / IsInGuild (mid group change):
    -- retrying the same message would only stall the lane.
    [RESULT.NotInGroup or 5] = true,
    [RESULT.NotInGuild or 10] = true,
}

-- The server asks us to slow down (throttle) or holds addon messages
-- (lockdown): wait, longer each time in a row, then send the same again.
local SLOW = {
    [RESULT.AddonMessageThrottle or 3] = true,
    [RESULT.ChannelThrottle or 8] = true,
    [RESULT.AddOnMessageLockdown or 11] = true,
}
-- Per prefix: the last failed send's code and messages given up on (for
-- /rlc report), and when sending may start again (the game throttles per
-- prefix). Failures in a row are counted per lane (lane.failRun): the two
-- catalogue lanes share a prefix, and one's successes must not hide the
-- other's stuck message.
local failCode, gaveUp, holdUntil = {}, {}, {}
-- No sends for a moment after a loading screen: messages sent while the
-- client comes back are the ones that go missing (a peer addon's lesson,
-- not measured here).
local settleUntil = 0

-- Send one message from a lane if it can go now. Returns nothing.
local function serve(lane)
    local queue = lane.queue
    if pending(lane) <= 0 then
        wipe(queue)
        lane.head = 1
        return
    end
    local ch = lane.channel()
    if not ch then
        wipe(queue) -- not in a group / guild: nobody to send to
        lane.head = 1
        return
    end
    local p = lane.prefix
    if
        tokens[p] < 1
        or GetTime() < math.max(settleUntil, holdUntil[p] or 0)
        or C_ChatInfo.InChatMessagingLockdown()
    then
        return
    end
    -- Catalogue sharing can wait out a fight; live rolls cannot.
    if lane.prefix == CAT_PREFIX and (InCombatLockdown() or C_InstanceEncounter.IsEncounterInProgress()) then
        return
    end
    -- A piece of a packed snapshot is a message of its own. Pieces are
    -- queued only on an empty lane, so they come first and Pack never meets one.
    -- A window of 301 ops holds more than one message.
    local msg, nextHead
    if queue[lane.head]:byte(1) == 2 then
        msg, nextHead = queue[lane.head], lane.head + 1
    else
        local msgs
        msgs, nextHead = Rules.Pack(queue, LIMIT, 1, lane.head, math.min(#queue, lane.head + 300))
        msg = msgs[1]
    end
    if not msg then
        lane.head = nextHead -- nothing packable here: every op was oversize
        return
    end
    local result = C_ChatInfo.SendAddonMessage(p, msg, ch)
    if result ~= nil and result ~= SUCCESS and not PERMANENT[result] then
        lane.failRun = lane.failCode == result and (lane.failRun or 0) + 1 or 1
        lane.failCode, failCode[p], tokens[p] = result, result, 0
        if SLOW[result] then
            holdUntil[p] = GetTime() + math.min(16, 2 ^ (lane.failRun - 1)) -- 1, 2, 4... 16 s
            return
        elseif lane.failRun < 3 then
            return -- an error a retry may fix: again in a second
        end
        -- Three in a row (GeneralError, TargetOffline...): give this message
        -- up, or one bad message blocks every later one for good.
        gaveUp[p], lane.failRun, lane.failCode = (gaveUp[p] or 0) + 1, 0, nil
    else
        lane.failRun, lane.failCode = 0, nil
        if PERMANENT[result] then -- dropped at once: still worth a line in /rlc report
            failCode[p], gaveUp[p] = result, (gaveUp[p] or 0) + 1
        end
    end
    tokens[p] = math.max(0, tokens[p] - 1)
    lane.head = nextHead -- drop the ops that went out, and oversize ones skipped
    if lane.head > #queue then
        wipe(queue) -- empty: start over at 1
        lane.head = 1
    end
end

-- The whole session, for a player who reloaded or joined late. It goes to
-- the whole group, so every request made before it goes out (a raid logging
-- in at once, or one player spamming ?SYNC) shares one broadcast. It waits
-- for the live queue to empty, so snapshots never pile up behind each other.
-- At most one per 120 s for the whole raid; 30 s when an asker has no
-- session at all (`urgent`: joined late, or reloaded with nothing saved).
-- The asker sets that flag, so it counts once per 5 min per asker.
local snapshotWanted, snapshotUrgent, snapshotSending, lastSnapshot = false, false, false, -600
-- The host's fingerprint of the raid (Rules.Digest), every BEAT_EVERY
-- seconds while its queue is idle: a copy that missed an op without
-- noticing (no later op failed) finds out and asks for the raid again.
-- At most BEAT_SYNCS such asks per raid: a difference the fingerprint
-- shows for some reason a resync can't fix must not resend the raid to
-- everyone every minute ("behind the host" in /rlc report counts them).
local BEAT_EVERY, BEAT_SYNCS, lastBeat, beatSyncs = 60, 3, 0, {}
local lastUrgent = {} -- asker -> GetTime() of their last urgent ask
-- Packed with the client's zlib (its checksum refuses a damaged whole):
-- about 5x smaller, a 40-player raid in 13 messages rather than 59
-- (measured 2026-12-21). None while the client offers no compression.
local snapSeq = 0
local function zlib()
    local Z = C_EncodingUtil and Enum.CompressionMethod
    return Z and Z.Zlib
end
local function compress(text)
    local level = Enum.CompressionLevel and Enum.CompressionLevel.OptimizeForSize
    local ok, data = pcall(C_EncodingUtil.CompressString, text, zlib(), level)
    return ok and data or nil
end
local function decompress(data)
    if not zlib() then
        return nil
    end
    local ok, text = pcall(C_EncodingUtil.DecompressString, data, zlib())
    return ok and text or nil
end
function Net.SendSnapshot(urgent, who)
    snapshotWanted = true
    local now = GetTime()
    if urgent == true and now - (lastUrgent[who or ""] or -600) >= 300 then
        snapshotUrgent, lastUrgent[who or ""] = true, now
    end
end

-- Demo mode went on or off: a snapshot asked for, or one being skipped,
-- belongs to the session we just left.
local skipSnap
function Net.DemoSwitched()
    skipSnap, snapshotWanted, snapshotUrgent = nil, false, false
end

-- Catalogue ops still waiting to go to "GROUP" or "GUILD": an answer is
-- skipped while the last one is still on its way.
function Net.CatalogBacklog(dest)
    return pending(dest == "GUILD" and CAT_GUILD or CAT_GROUP)
end

-- For the bug report: ops waiting per lane, the send budget left, and the
-- last send the server refused per prefix.
function Net.Status()
    local fails = {}
    for prefix, code in pairs(failCode) do
        fails[#fails + 1] = ("%s code %s, %d given up"):format(prefix, tostring(code), gaveUp[prefix] or 0)
    end
    table.sort(fails)
    return string.format(
        "queued live %d, demo %d, catalogue group %d, guild %d; budget live %.1f, demo %.1f, catalogue %.1f; channel %s; refused: %s",
        pending(LIVE),
        pending(DEMO),
        pending(CAT_GROUP),
        pending(CAT_GUILD),
        tokens[PREFIX],
        tokens[DEMO_PREFIX],
        tokens[CAT_PREFIX],
        groupChannel() or "none",
        #fails > 0 and table.concat(fails, "; ") or "none"
    )
end

C_Timer.NewTicker(0.25, function()
    for prefix, n in pairs(tokens) do
        tokens[prefix] = math.min(BURST, n + REGEN * 0.25)
    end
    -- One snapshot for the whole group, at least 30 s after the last one
    -- FINISHED sending: it covers everyone who asked, and players taking
    -- turns asking cannot keep the live lane busy with snapshots.
    local own = sessionLane()
    local idle = not own or pending(own) <= 0
    if snapshotSending and idle then
        snapshotSending, lastSnapshot = false, GetTime()
    end
    -- A group demo is a few players joining one after another, each
    -- waiting on an empty window: a first join gets the raid within seconds.
    local gap = snapshotUrgent and (groupDemo() and 5 or 30) or 120
    if snapshotWanted and not snapshotSending and own and idle and GetTime() - lastSnapshot >= gap then
        snapshotWanted, snapshotUrgent, snapshotSending = false, false, true
        local S = NS.S()
        if S then
            -- The NEW carries how many ops of the snapshot will arrive (the
            -- ones that fit a message), so a client that did not ask can
            -- skip exactly those. The queue was empty, so they go out first
            -- and in one run.
            -- Encoded once: a full raid is over a thousand ops.
            local ops = Rules.Snapshot(S)
            local enc, n = {}, 0
            for i, op in ipairs(ops) do
                enc[i] = Rules.EncodeOp(op)
                if #enc[i] <= LIMIT then
                    n = n + 1
                end
            end
            -- Packed, every op travels: none is too long for a piece.
            local pieces
            if zlib() then
                ops[1][6], snapSeq = #enc, snapSeq % 999 + 1
                enc[1] = Rules.EncodeOp(ops[1])
                pieces = Rules.Pieces(enc, compress, tostring(snapSeq), LIMIT)
            end
            if not pieces then
                ops[1][6] = n
                enc[1] = Rules.EncodeOp(ops[1])
                pieces = enc
            end
            for _, s in ipairs(pieces) do
                own.queue[#own.queue + 1] = s
            end
        end
    end
    local S = NS.S()
    if own and idle and not snapshotSending and S and S.phase ~= "ended" and NS.IsHost() then
        if GetTime() - lastBeat >= BEAT_EVERY then
            lastBeat = GetTime()
            own.queue[#own.queue + 1] = Rules.EncodeOp({ "BEAT", Rules.Digest(S) })
        end
    end
    for _, lane in ipairs(lanes) do
        serve(lane)
    end
end)

local GROUP_CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true }

-- Requests per sender: REQ_BURST at once, then one per REQ_EVERY seconds.
-- Each request can make the host broadcast an op, so one spamming raider
-- would otherwise eat the send budget live rolls need.
local REQ_BURST, REQ_EVERY = 8, 2
local reqBudget = {} -- sender -> { tokens, lastTime }
local function allowRequest(sender)
    local now = GetTime()
    local b = reqBudget[sender]
    if not b then
        b = { REQ_BURST, now }
        reqBudget[sender] = b
    end
    b[1] = math.min(REQ_BURST, b[1] + (now - b[2]) / REQ_EVERY)
    b[2] = now
    if b[1] < 1 then
        return false
    end
    b[1] = b[1] - 1
    return true
end

-- Whether a NEW from `sender` may replace our session (Rules.AcceptNew).
local newCtx = {
    isLead = function(name)
        local r = NS.roster[name]
        return r ~= nil and r.lead == true
    end,
    isLeadOrAssist = function(name)
        return NS.IsLeadOrAssist(name)
    end,
    known = function(id)
        return NS.DB.history[id] ~= nil
    end,
    recent = {},
}
local refusedNew = {} -- sender -> GetTime(): we refused their last NEW (the time we last asked them since)
local REFUSED_ASK = 300 -- seconds between asks while our host's NEW stays refused
-- A host's last word on a raid: End raid's two ops.
local function lastWord(kind, op)
    return (kind == "PHASE" and op[2] == "ended") or ((kind == "LOG" or kind == "LOG2") and op[4] == "ended")
end
-- Live-session messages dropped here, by reason, for /rlc report: the
-- first thing to read when a raid says "my clicks do nothing".
local dropped = {}
local function drop(why, n)
    dropped[why] = (dropped[why] or 0) + (n or 1)
end
-- Messages read per prefix, and the last sender spelling that matched
-- nobody and the last raid refused: what a sync that "does nothing" shows.
local heard, lastUnknown, lastRefused = {}, nil, nil
local function counts(t)
    local out = {}
    for k, n in pairs(t) do
        out[#out + 1] = k .. " " .. n
    end
    table.sort(out)
    return #out > 0 and table.concat(out, ", ") or "none"
end
function Net.Dropped()
    return counts(dropped)
end
function Net.Heard()
    return ("%s; prefixes registered: %s; last unknown sender: %s; last raid refused: %s"):format(
        counts(heard),
        table.concat(registered, ", "),
        tostring(lastUnknown),
        tostring(lastRefused)
    )
end
-- Pieces of a packed snapshot, per sender, until the last is in. Only from
-- the host, or a leader or assistant whose raid we could take: a packed
-- message unpacks to far more than it weighs.
local pieces = {}
local function takePiece(sender, msg)
    local S = NS.S()
    if not (S and S.host == sender) and not NS.IsLeadOrAssist(sender) then
        drop("piece not from a host")
        return nil
    end
    pieces[sender] = pieces[sender] or {}
    local ops, bad = Rules.AddPiece(pieces[sender], msg, decompress)
    if bad then
        drop("snapshot unreadable")
    end
    return ops
end
-- A snapshot of the session we already hold that we did not ask for (sent
-- for someone else): { host, left = ops still to skip, untilT } (skipSnap,
-- declared above Net.DemoSwitched).
local function acceptNew(S, op, sender)
    if groupDemo() then
        -- Only from the host of the group demo we are in. Not counted
        -- against them: a demo started three times must not lock out the
        -- leader's real raid (Rules.NEW_BURST).
        return sender == NS.Demo.group and op[3] == sender
    end
    newCtx.now, newCtx.me, newCtx.inRaid = GetServerTime(), NS.Me(), IsInRaid()
    return Rules.AcceptNew(S, op, sender, newCtx)
end
-- A loading screen can drop part of a snapshot: stop skipping, or the
-- host's next live ops would be counted off as snapshot ops.
NS.On("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
    skipSnap = nil
    if not isLogin and not isReload then
        settleUntil = GetTime() + 5 -- a zone change, not a fresh start
    end
end)

NS.On("CHAT_MSG_ADDON", function(prefix, msg, channel, sender)
    -- Before any comparison: comparing a secret value throws. The prefix
    -- alone first: every addon's messages come here, most of them not ours.
    if not NS.CanRead(prefix) then
        return
    end
    -- Our session's own prefix (none in a solo demo). Group demo invites
    -- reach everyone; the catalogue waits until any demo is over.
    local lane = sessionLane()
    local session = lane ~= nil and prefix == lane.prefix
    if not session and prefix ~= DEMO_PREFIX and (prefix ~= CAT_PREFIX or demo()) then
        return
    end
    if not NS.CanRead(msg, channel, sender) then
        return
    end
    NS.FlushRoster()
    heard[prefix] = (heard[prefix] or 0) + 1
    -- The full spelling first: a newcomer sharing a first name must not
    -- silence a raider whose name has no surname.
    local raw = sender
    sender = NS.Canon(sender, true) or NS.Canon(sender)
    local me = NS.Me()
    if not sender then
        drop("unknown sender " .. prefix)
        lastUnknown = raw
        if NS.debug then
            NS.Print("debug: dropped a message: sender %s is not a name I know", tostring(raw))
        end
        return
    elseif sender == me then
        return -- our own broadcast, echoed back
    end
    NS.NoteAddon(sender)
    if prefix == CAT_PREFIX then
        if channel == "GUILD" or GROUP_CHANNELS[channel] then
            NS.Catalog.OnMessage(Rules.Decode(msg), channel == "GUILD" and "GUILD" or "GROUP", sender)
        end
        return
    end
    -- Live session traffic only counts from someone in our group, on a
    -- group channel. A whisper from outside could otherwise reserve items.
    if not GROUP_CHANNELS[channel] or not NS.roster[sender] then
        drop(GROUP_CHANNELS[channel] and "not in group" or "not a group channel")
        return
    end
    local ops
    if msg:byte(1) == 2 then
        ops = takePiece(sender, msg) -- the whole snapshot once its last piece is in
        if not ops then
            return
        end
    else
        ops = Rules.Decode(msg)
    end
    if prefix == DEMO_PREFIX then
        local rest = {}
        for _, op in ipairs(ops) do
            if op[1] == "DEMO" then
                NS.Demo.Heard(op, sender)
            else
                rest[#rest + 1] = op
            end
        end
        if not groupDemo() then
            return -- not in a group demo (or that message ended it)
        end
        ops = rest
    end
    local S = NS.S()
    local stateOps, wantSync, beat, beatAt = {}, false, nil, 0
    for _, op in ipairs(ops) do
        local kind = op[1] or ""
        local snapN = kind == "NEW" and Rules.Int(op[6], 1, 100000)
        if skipSnap and (skipSnap.left <= 0 or GetTime() > skipSnap.untilT) then
            skipSnap = nil
        end
        if kind == "BEAT" then
            -- Compared once this message's ops are in; never part of a snapshot.
            -- Ops packed after it (it waited on a throttle) are newer than
            -- its fingerprint: then it is not compared (beatAt below).
            beat = S and sender == S.host and S.phase ~= "ended" and op[2] or beat
            beatAt = #stateOps
        elseif skipSnap and sender == skipSnap.host and kind:sub(1, 1) ~= "?" then
            skipSnap.left = skipSnap.left - 1 -- part of a snapshot we already hold
            skipSnap.untilT = GetTime() + 30 -- a snapshot can take minutes to arrive
        elseif
            snapN
            and S
            and S.id == op[2]
            and S.host == sender
            and S.phase ~= "ended"
            and not NS.SyncAskedRecently()
        then
            -- Our own session resent for someone else: replaying it would
            -- wipe local-only state (attendance) and rejected replays would
            -- make us ask for yet another snapshot.
            -- No more than our own copy's snapshot could hold (with room for
            -- what changed since): a made-up count would freeze our updates.
            local most = 2 * #Rules.Snapshot(S) + 50
            skipSnap = { host = sender, left = math.min(snapN, most) - 1, untilT = GetTime() + 30 }
        elseif kind:sub(1, 1) == "?" then
            if allowRequest(sender) then
                op[1] = kind:sub(2)
                NS.HandleRequest(sender, op)
            else
                drop("too many requests")
            end
        elseif kind == "NOTE" or kind == "ERR" then
            if S and sender == S.host and (kind == "NOTE" or op[2] == me) then
                local text = (kind == "NOTE" and op[2] or op[3]) or ""
                -- A host who does not (or no longer) leads the group gets no
                -- links, colours or extra lines.
                if S.untrusted or not NS.TrustedHost(S) then
                    text = text:gsub("[%c|]", " ")
                end
                -- A refusal of our own request belongs in our window; a note
                -- is for the whole raid and stays in chat.
                if kind == "ERR" then
                    NS.lastErrAt = GetTime() -- NS.SyncWishes: a refused list waits
                    NS.Notice(text)
                else
                    NS.Print(text)
                end
            end
        elseif kind == "NEW" then
            -- Later ops in this message come from the new host.
            refusedNew[sender] = nil
            if not acceptNew(S, op, sender) then
                drop("new raid refused")
                lastRefused = ("from %s (read as %s), host %s"):format(raw, sender, tostring(op[3]))
                refusedNew[sender] = GetTime() -- its later ops are not a missed NEW
                if op[3] == sender then
                    NS.OtherHost(sender) -- their own raid, which we keep out
                end
            else
                S = Rules.Apply(nil, op)
                -- Not started by the group leader: never trusted for the
                -- roll-first list (Rules.RegularsFrom). ApplyOps makes its own
                -- table from the op, so the mark goes on the op.
                -- Small groups are handled by Rules.MIN_ATTEND on attendance.
                op.untrusted = not newCtx.isLead(sender) or nil
                stateOps[#stateOps + 1] = op
            end
        elseif S and sender == S.host and S.phase ~= "ended" then
            -- An ended raid is saved history: its former host may not
            -- rewrite it. A snapshot still works: its NEW comes first.
            if refusedNew[sender] then
                -- Our host started a newer raid and we refused its NEW
                -- (Rules.NEW_BURST): these ops are that raid's, not for the
                -- one we hold. Ask again now and then: a later NEW is taken.
                -- Minutes apart, as a NEW refused for good (a wrong clock)
                -- would otherwise have every copy asking all night.
                drop("op for a refused raid")
                if GetTime() - refusedNew[sender] >= REFUSED_ASK then
                    refusedNew[sender] = GetTime()
                    wantSync = true
                end
            else
                stateOps[#stateOps + 1] = op
            end
        elseif
            NS.IsLeadOrAssist(sender)
            and not refusedNew[sender]
            and (not S or S.phase == "ended" or (not NS.roster[S.host] and newCtx.isLead(sender)))
            and not lastWord(kind, op)
        then
            -- Session ops while we have no session, only an ended one, or
            -- one whose host has left the group while the leader runs
            -- another: we likely missed their NEW (a loading screen, a lost
            -- snapshot). Never for a sender whose NEW we refused, or a
            -- second host could keep the whole raid resyncing; and not for
            -- a host's last word on the raid that just ended.
            wantSync = true
        else
            drop("not from the host")
            -- A host's last word on an ended raid is not a second raid.
            if not lastWord(kind, op) then
                NS.OtherHost(sender)
            end
        end
    end
    -- An op from the host that does not fit our copy means we missed
    -- something (a loading screen, a late join): fetch the whole session.
    local bad = #stateOps > 0 and NS.ApplyOps(stateOps, false) or 0
    if bad > 0 then
        drop("op refused", bad)
    end
    S = NS.S()
    if beat and beatAt == #stateOps and not skipSnap and S and S.host == sender and Rules.Digest(S) ~= beat then
        drop("behind the host")
        if (beatSyncs[S.id] or 0) < BEAT_SYNCS and NS.RequestSync() then
            beatSyncs[S.id] = (beatSyncs[S.id] or 0) + 1
        end
    end
    if beat and S and S.host == sender then
        NS.SyncWishes(nil, true) -- a wishlist request the host never got goes again
    end
    if bad > 0 or wantSync then
        NS.RequestSync()
    end
end)
