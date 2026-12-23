-- RLC_Rules.lua
-- The loot rules and the raid session model.
--
-- Pure Lua 5.1: no WoW API calls, so tests/test_rules.lua loads this file
-- under stock lua5.1 and drives it with fixtures.
--
-- Two layers:
--   * Apply(S, op)  - the primitive state changes ("ops"). The host applies
--     each op locally and broadcasts it; every other client applies the same
--     op, so all copies of the session stay identical. Ops arrive from the
--     wire as arrays of strings, so Apply converts and validates every field.
--   * Intent(S, who, req, ctx) - what a player or officer ASKED for. Only the
--     host runs this. It checks permissions and the loot rules, then returns
--     the ops that carry the request out (or nil plus a reason).
--
-- The rules this addon exists for:
--   * Everyone gets one item before anyone gets two. Winning an item LOCKS
--     the winner for the rest of the raid. A wishlist win counts too.
--   * A locked player can roll again only when the item is opened to all,
--     which happens when no unlocked eligible player wants it, or when an
--     officer opens it by hand. Officers can also unlock a player.
--   * A win on an item opened to all (a free roll, usually off-spec) does
--     not lock the winner and does not touch their wishlist.
--   * A wishlist (up to MAX_WISH items per player) is made before the raid
--     starts. The players here who wished for an item come first on it: one
--     of them wins it outright, several roll. Those without a win this raid
--     step ahead of those with one, unless every wisher has already won.
--     Winning an item takes it off the winner's wishlist.
--   * Regulars (present for most of the last 8 raids) roll first on an item
--     they want.
--   * An officer can restrict an item to some classes.
local NS = select(2, ...)

local Rules = {}
NS.Rules = Rules

local STATES = { pending = true, interest = true, rolling = true, done = true, cancelled = true }
local MODES = { normal = true, open = true, reserve = true }
local HOWS = { roll = true, open = true, reserve = true, manual = true }
-- Officer actions recorded in the session log (History shows them).
local LOGS = {
    award = true,
    undo = true,
    lock = true,
    unlock = true,
    spec = true,
    open = true,
    cancel = true,
    specs = true, -- an item's loot specs changed
    officer = true,
    unofficer = true,
    close = true, -- closed a roll
    deliv = true, -- marked a win delivered
    live = true, -- started the raid
    ended = true, -- ended the raid
    void = true, -- wiped the rolls of an item (a boss pull during the roll)
    mlgive = true, -- the master looter gave a session item to someone else
    bench = true, -- marked a player bench for the night (counts as present)
    unbench = true,
    timer = true, -- set the roll timer (its key field holds the seconds)
}
-- Kinds v0.6.1 does not know. They travel as LOG2: v0.6.1 answers a LOG2
-- of an unknown kind with "newer version" once and never resyncs. A new
-- TOP-LEVEL op kind would be worse: v0.6.1 looks for an item named by its
-- second field, refuses it, and asks for the whole raid again. So new state
-- rides inside LOG2 (bench / unbench set S.bench), never a new op kind.
Rules.NEW_LOGS = {
    close = true,
    deliv = true,
    live = true,
    ended = true,
    void = true,
    mlgive = true,
    bench = true,
    unbench = true,
    timer = true,
}
Rules.MAX_LOG = 200
-- Dropped first when the log is full: an officer can make these by the
-- hundred, and they must not push out who opened, closed or gave what.
local CHEAP_LOGS = { lock = true, spec = true, specs = true, officer = true, unofficer = true, timer = true }
-- Op kinds that act on an item: any other kind with no item is unknown.
local ITEM_KINDS = {
    ITEM = true,
    WANT = true,
    ROLL = true,
    REROLL = true,
    AWARD = true,
    UNDO = true,
    CANCEL = true,
    DELIV = true,
}
-- Never dropped while any other entry can go: the evidence of who gave,
-- took back, closed, wiped, removed or unlocked what.
local KEEP_LOGS = { award = true, undo = true, close = true, void = true, mlgive = true, cancel = true, unlock = true }
-- Players per name set (wishlists, specs, wants, rolls...): a raid has 40,
-- so a host cannot grow every client's saved data without end.
Rules.MAX_NAMES = 200
-- Defaults; officers can set a longer wait for a raid (S.wait, the "timer" log entry).
Rules.INTEREST_MIN = 15 -- seconds an item is up before a call can open it to everyone
Rules.ROLL_MIN = 15 -- seconds a roll stays open before a close, unless every wanter rolled
Rules.MAX_BENCH = 40 -- players on the bench at once (names can be typed in)
Rules.WAIT_LO, Rules.WAIT_HI = 15, 60 -- never under 15: see FAIRNESS_AUDIT O4
Rules.MAX_ITEMS = 500 -- per raid session; far above any real raid
Rules.MAX_ID = 2147483647 -- item ids and session keys: rejects "1e999" (inf) and NaN
Rules.MAX_WISH = 5 -- wishlist items per player per raid
Rules.WISH_ASK_GAP = 60 -- seconds between two "check your wishlist" asks

local function count(set)
    local n = 0
    for _ in pairs(set) do
        n = n + 1
    end
    return n
end

-- Whether name may be added to set t (Rules.MAX_NAMES). Removing and
-- changing an entry is always allowed.
local function roomFor(t, name)
    return t[name] ~= nil or count(t) < Rules.MAX_NAMES
end

-- A whole number in [lo, hi] from a wire field, or nil.
function Rules.Int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < lo or v > hi then
        return nil
    end
    return v
end

-- ---- small helpers -------------------------------------------------------

-- s cut to at most n bytes without splitting a UTF-8 character (names and
-- titles carry accents; a half character shows as junk and breaks ids).
function Rules.Cut(s, n)
    s = tostring(s or "")
    local b = s:byte(n + 1)
    s = s:sub(1, n)
    if b and b >= 128 and b < 192 then -- the cut is inside a character
        s = s:gsub("[\192-\255][\128-\191]*$", "")
    end
    return s
end

-- Seconds of the interest wait and of the roll wait in session S.
function Rules.InterestWait(S)
    return S and S.wait or Rules.INTEREST_MIN
end
function Rules.RollWait(S)
    return S and S.wait or Rules.ROLL_MIN
end

-- Class restriction mask: bit (classID - 1) set means that class may take
-- part. 0 means every class. Arithmetic rather than bit.band so this file
-- needs nothing from the client.
function Rules.HasClass(mask, classID)
    if not mask or mask == 0 then
        return true
    end
    if not classID then
        return false
    end
    return math.floor(mask / 2 ^ (classID - 1)) % 2 == 1
end

function Rules.ClassBit(classID)
    return 2 ^ (classID - 1)
end

-- Full player names only: "First Surname" (Forever: unique in the region,
-- so no realm), "Name-Realm" on a client without surnames, or "First
-- Surname-Realm" as saved before v0.13.0. Anything else from the wire is
-- junk. No "|" (UI escape codes), "," (the CSV codec) or "^" (the op
-- separator, which the encoder strips).
function Rules.ValidName(s)
    return type(s) == "string"
        and #s <= 64
        and (
            s:match("^[^%s%-|,%^]+ [^%s%-|,%^]+$") ~= nil
            or s:match("^[^%s%-|,%^]+%-[^%s%-|,%^]+$") ~= nil
            or s:match("^[^%s%-|,%^]+ [^%s%-|,%^]+%-[^%s%-|,%^]+$") ~= nil
        )
end

-- A player's name as an officer typed it ("ann stub", "Ann-Stub", extra
-- spaces) -> "Ann Stub", or nil. Only first letters are raised; matching a
-- roster or guild name is case-blind (NS.Canon, Rules.GuildMatch). Forever
-- names are "First Surname": a bare first name is refused, it could be anyone.
function Rules.TypedName(s)
    if type(s) ~= "string" then
        return nil
    end
    s = s:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    if not s:find(" ", 1, true) then
        s = s:gsub("^([^%-]+)%-([^%-]+)$", "%1 %2") -- "First-Surname"
    end
    local first, last = s:match("^([^%s%-|,%^]+) ([^%s%-|,%^]+)$")
    if not first or #s > 48 or not (first .. " " .. last):find("^[%a\128-\255][^ ]* [%a\128-\255]") then
        return nil
    end
    local function cap(w) -- the rest as typed: "McDonald" stays
        return w:sub(1, 1):upper() .. w:sub(2)
    end
    return cap(first) .. " " .. cap(last)
end

-- The one name in `names` (a set of "First Surname") that starts with what
-- was typed, any case, or nil when none or several do.
function Rules.GuildMatch(names, typed)
    if type(typed) ~= "string" or typed == "" then
        return nil
    end
    typed = typed:lower()
    local hit
    for name in pairs(names) do
        if name:lower():sub(1, #typed) == typed then
            if hit then
                return nil
            end
            hit = name
        end
    end
    return hit
end

-- "item:12345:..." (the itemString inside a link). Links themselves never go
-- on the wire: an itemString is shorter and carries no colour codes.
function Rules.ValidItemString(s)
    return type(s) == "string"
        and #s <= 200
        and s:match("^item:%d+[%d:%-]*$") ~= nil
        and tonumber(s:match("^item:(%d+)")) <= Rules.MAX_ID
end

-- Worn gear sent with a want: one or two itemStrings (rings, trinkets and
-- one-hand weapons fill two slots), comma separated. Capped so the WANT op
-- always fits one addon message.
Rules.MAX_WORN = 120
function Rules.ValidWorn(s)
    if type(s) ~= "string" or s == "" or #s > Rules.MAX_WORN then
        return false
    end
    local n = 0
    for part in s:gmatch("[^,]+") do
        n = n + 1
        if n > 2 or not Rules.ValidItemString(part) then
            return false
        end
    end
    return n > 0 and not s:find(",,", 1, true) and s:sub(-1) ~= "," and s:sub(1, 1) ~= ","
end

-- nil for anything else, such as an imported win known only by name.
function Rules.ItemIDOf(itemString)
    return type(itemString) == "string" and tonumber(itemString:match("^item:(%d+)")) or nil
end

local function bool(v)
    return v == 1 or v == "1" or v == true
end

-- Where a drop came from (loot source + slot), or nil.
local function cleanSrc(s)
    return type(s) == "string" and #s <= 80 and s:match("^[%w:%-]+$") and s or nil
end

-- Sorted comma list <-> set. Sorted so two clients encode one set identically.
function Rules.SetToCSV(set)
    if not set then
        return ""
    end
    local t = {}
    for name in pairs(set) do
        t[#t + 1] = name
    end
    table.sort(t)
    return table.concat(t, ",")
end

-- `valid` checks each entry: player names by default, Rules.ValidSpec for
-- spec lists. Entries that fail are dropped; nil when none is left.
function Rules.CSVToSet(csv, valid)
    if type(csv) ~= "string" or csv == "" then
        return nil
    end
    valid = valid or Rules.ValidName
    local set, any = {}, false
    for entry in csv:gmatch("[^,]+") do
        if valid(entry) then
            set[entry] = true
            any = true
        end
    end
    return any and set or nil
end

-- ---- specs -----------------------------------------------------------------
-- A spec key is "<CLASS TOKEN>.<TREE>", e.g. "ROGUE.COMBAT". The full list
-- and the item suitability rules live in RLC_Specs.lua; here a key only has
-- to be well formed, and its class is the part before the dot.

-- classID -> class token, for the classes Forever has.
Rules.CLASS_TOKEN = {
    [1] = "WARRIOR",
    [2] = "PALADIN",
    [3] = "HUNTER",
    [4] = "ROGUE",
    [5] = "PRIEST",
    [7] = "SHAMAN",
    [8] = "MAGE",
    [9] = "WARLOCK",
    [11] = "DRUID",
}
-- Class token -> classID.
Rules.CLASS_ID = {}
for id, token in pairs(Rules.CLASS_TOKEN) do
    Rules.CLASS_ID[token] = id
end

function Rules.ValidSpec(s)
    return type(s) == "string" and #s <= 32 and s:match("^[A-Z]+%.[A-Z]+$") ~= nil
end

-- A spec key of this player's own class (classID nil = unknown = no).
function Rules.SpecFits(s, classID)
    local token = classID and Rules.CLASS_TOKEN[classID]
    return token ~= nil and Rules.ValidSpec(s) and s:sub(1, #token + 1) == token .. "."
end

-- A spec key the host knows for this class: SpecFits plus, once
-- RLC_Specs.lua filled CLASS_SPECS, a real tree. A made-up key would read
-- as "no spec fits" and turn every win on a spec-limited item free.
function Rules.KnownSpec(s, classID)
    if not Rules.SpecFits(s, classID) then
        return false
    end
    local all = Rules.CLASS_SPECS[Rules.CLASS_TOKEN[classID]]
    if not all then
        return true
    end
    for _, key in ipairs(all) do
        if key == s then
            return true
        end
    end
    return false
end

-- Best for that names nobody: an armor or weapon no spec takes. Sent as
-- this key (no class has it), since "" means any spec. Nobody can ask
-- for it, so it opens to everyone after the wait.
Rules.NO_SPEC = "NONE.NONE"

function Rules.CSVToSpecs(csv)
    return Rules.CSVToSet(csv, Rules.ValidSpec)
end

-- Every loot spec key of a class (token -> list), filled by RLC_Specs.lua.
Rules.CLASS_SPECS = {}

-- Whether the set suits this class without knowing the spec: every spec of
-- the class must be in it, so a player without the addon (no spec on
-- record) never rolls on more than one who has it. Without the class's
-- list (a bare test), any spec of the class will do.
-- any: one spec of the class is enough (a spec chosen late, see
-- suitsNormally).
local function classInSpecs(specs, classID, any)
    local token = classID and Rules.CLASS_TOKEN[classID]
    if not token then
        return false
    end
    local all = not any and Rules.CLASS_SPECS[token]
    if all then
        for _, key in ipairs(all) do
            if not specs[key] then
                return false
            end
        end
        return true
    end
    local prefix = token .. "."
    for key in pairs(specs) do
        if key:sub(1, #prefix) == prefix then
            return true
        end
    end
    return false
end

-- ---- wire codec ------------------------------------------------------------
-- An op is fields joined by TAB; one addon message carries several ops
-- joined by "^". Neither character can appear in a name, a number or an
-- itemString; the raid title is the only free text and loses both.
local FS, OS = "\t", "^"

function Rules.EncodeOp(op)
    local t = {}
    for i = 1, #op do
        t[i] = tostring(op[i]):gsub("[\t%^]", "")
    end
    return table.concat(t, FS)
end

-- Pack encoded ops into as few messages as fit `limit` bytes each. An op
-- longer than the limit is dropped rather than truncated. With maxMsgs, stop
-- once that many messages are full (the sender only needs the first one).
-- first, last: pack only encoded[first..last] (default: all of it). The
-- second return is the index after the last op the messages used; oversize
-- ops skipped on the way count as used.
function Rules.Pack(encoded, limit, maxMsgs, first, last)
    last = last or #encoded
    local msgs, cur = {}, nil
    for i = first or 1, last do
        local s = encoded[i]
        if #s <= limit then
            if cur and #cur + 1 + #s <= limit then
                cur = cur .. OS .. s
            else
                if cur then
                    msgs[#msgs + 1] = cur
                    if maxMsgs and #msgs >= maxMsgs then
                        return msgs, i
                    end
                end
                cur = s
            end
        end
    end
    if cur then
        msgs[#msgs + 1] = cur
    end
    return msgs, last + 1
end

function Rules.Decode(msg)
    local ops = {}
    for chunk in msg:gmatch("[^%^]+") do
        local op = {}
        for field in (chunk .. FS):gmatch("([^\t]*)\t") do
            op[#op + 1] = field
        end
        ops[#ops + 1] = op
    end
    return ops
end

-- A snapshot sent packed (RLC_Net.lua): the joined ops, compressed by the
-- client, cut into pieces that each fill a message. A piece starts with byte
-- 2, which no op does: "\2" sid "," i "/" n ":" data. An addon message may
-- hold any byte but 0, so 0 and 1 are escaped (\0 -> \1\2, \1 -> \1\1).
-- A raid the client cannot pack, or one over MAX_PIECES, goes as plain ops.
Rules.MAX_PIECES = 100 -- about 24 KB packed, 120 KB of ops: far past any raid
local ESCAPE, UNESCAPE = { ["\0"] = "\1\2", ["\1"] = "\1\1" }, { ["\1"] = "\1", ["\2"] = "\0" }
function Rules.Pieces(encoded, compress, sid, limit)
    local data = compress(table.concat(encoded, OS))
    if type(data) ~= "string" then
        return nil
    end
    data = data:gsub("[%z\1]", ESCAPE)
    local size = limit - #sid - 10 -- the widest header: n up to 999
    local n = math.ceil(#data / size)
    if n < 1 or n > Rules.MAX_PIECES then
        return nil
    end
    local out = {}
    for i = 1, n do
        out[i] = "\2" .. sid .. "," .. i .. "/" .. n .. ":" .. data:sub((i - 1) * size + 1, i * size)
    end
    return out
end

-- One piece into `buf` (one sender's: { sid, n, got, parts }). Returns the
-- snapshot's ops once its last piece is in, else nil; true second when the
-- whole would not unpack. A new snapshot from the sender starts over.
function Rules.AddPiece(buf, msg, decompress)
    local sid, i, n, part = msg:match("^\2(%d+),(%d+)/(%d+):(.*)$")
    i, n = tonumber(i), tonumber(n)
    if not (sid and i and n) or n > Rules.MAX_PIECES or i < 1 or i > n then
        return nil, true
    end
    if buf.sid ~= sid or buf.n ~= n then
        buf.sid, buf.n, buf.got, buf.parts = sid, n, 0, {}
    end
    if not buf.parts[i] then
        buf.parts[i], buf.got = part, buf.got + 1
    end
    if buf.got < n then
        return nil
    end
    local data = table.concat(buf.parts, "", 1, n):gsub("\1([\1\2])", UNESCAPE)
    buf.sid, buf.n, buf.got, buf.parts = nil, nil, nil, nil
    local text = decompress(data)
    if type(text) ~= "string" then
        return nil, true
    end
    return Rules.Decode(text)
end

-- Minutes in a trade-time text as the game words it ("1 hour 47 min",
-- "12 min", "30 sec"), or nil when it holds no time at all.
function Rules.TradeMinutes(text)
    if type(text) ~= "string" then
        return nil
    end
    local h, m, sec = text:match("(%d+) h"), text:match("(%d+) m"), text:match("(%d+) s")
    if not (h or m or sec) then
        return nil
    end
    return (tonumber(h) or 0) * 60 + (tonumber(m) or 0)
end

-- Turns a client format string such as RANDOM_ROLL_RESULT ("%s rolls %d
-- (%d-%d)") into a Lua pattern. Positional forms ("%1$s") used by some
-- languages are flattened; the captures still come out name, roll, low,
-- high in every shipped locale.
function Rules.FormatPattern(fmt)
    local p = fmt:gsub("%%%d+%$", "%%")
    p = p:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. "$"
end

function Rules.ParseRoll(text, pattern)
    local name, roll, low, high = text:match(pattern)
    if not name then
        return nil
    end
    return name, tonumber(roll), tonumber(low), tonumber(high)
end

-- ---- session -------------------------------------------------------------

-- How far a NEW's start time may sit from our clock: a host's server time
-- is ours, so a NEW from the future is forged. The past bound lets a
-- snapshot of a long raid through.
-- NEW_PAST matches Rules.STALE_RESERVE: a reserve session opened days
-- ahead must still reach a player who joins late.
Rules.NEW_FUTURE, Rules.NEW_PAST = 300, 72 * 3600
Rules.NEW_BURST, Rules.NEW_WINDOW = 3, 1800

-- Whether a NEW from `sender` may replace our session S. ctx: now (server
-- time), isLead(name), isLeadOrAssist(name), recent (sender -> list of
-- times they started a session we took; this function updates it).
function Rules.AcceptNew(S, op, sender, ctx)
    local t = Rules.Int(op[5], 0, Rules.MAX_ID)
    if op[3] ~= sender or not t or op[2] ~= sender .. "-" .. op[5] then
        -- A session can only be started in your own name, with the id
        -- NS.NewSession makes, so a reused id cannot overwrite saved history.
        return false
    end
    if S and S.id == op[2] and S.host == sender then
        -- The host resending its own session (a snapshot). Never once it
        -- ended: a former host could wipe the saved raid by resending. A raid
        -- this client only ended for age at login is still the host's, while
        -- they lead or assist and nothing was won in it: a resend replaces
        -- our copy, and a win in saved history is never replaced.
        if S.phase ~= "ended" then
            return true
        elseif not S.autoEnded or not ctx.isLeadOrAssist(sender) then
            return false
        end
        for _, it in pairs(S.items) do
            if it.state == "done" then
                return false
            end
        end
        return true
    end
    if ctx.known and ctx.known(op[2]) then
        return false -- an old raid's id: a blank copy would replace its saved history
    end
    if S and S.phase ~= "ended" and ctx.me and S.host == ctx.me and sender ~= ctx.me and not ctx.inRaid then
        -- Our own running raid, while we are out of a raid group: a 2-man
        -- party is enough to lead. In a raid the leader may still take over,
        -- as every other client there accepts it too.
        return false
    end
    if t > ctx.now + Rules.NEW_FUTURE or t < ctx.now - Rules.NEW_PAST then
        return false -- a forged time would sort first in history and dry lists
    end
    if S and S.phase ~= "ended" and S.host ~= sender then
        -- Taking over a running session wipes it for everyone, so only the
        -- group leader may do that, never an assistant.
        if not ctx.isLead(sender) then
            return false
        end
    elseif not ctx.isLeadOrAssist(sender) then
        return false
    end
    -- A few new sessions per sender per half hour: a flood of them would
    -- push every real raid out of saved history.
    local list, kept = ctx.recent[sender] or {}, {}
    for _, at in ipairs(list) do
        if at > ctx.now - Rules.NEW_WINDOW then
            kept[#kept + 1] = at
        end
    end
    if #kept >= Rules.NEW_BURST then
        ctx.recent[sender] = kept
        return false
    end
    kept[#kept + 1] = ctx.now
    ctx.recent[sender] = kept
    return true
end

-- When a session was last used: its start, last win or last officer
-- action, else its creation. A raid idle this long ends at login.
Rules.STALE_LIVE, Rules.STALE_RESERVE = 12 * 3600, 72 * 3600
function Rules.IsStale(S, now)
    local last = tonumber(S.started) or tonumber(S.created) or 0
    for _, it in pairs(S.items or {}) do
        last = math.max(last, tonumber(it.awardedAt) or 0)
    end
    for _, e in ipairs(S.log or {}) do
        last = math.max(last, tonumber(e.t) or 0)
    end
    -- Reserves often open the day before: give that phase longer.
    return now - last > (S.phase == "reserve" and Rules.STALE_RESERVE or Rules.STALE_LIVE)
end

function Rules.NewSession(id, host, title, t)
    return {
        v = 1,
        id = id,
        host = host,
        title = title,
        phase = "reserve", -- reserve -> live -> ended
        created = t,
        started = nil,
        ended = nil,
        officers = {},
        locks = {}, -- name -> true: has won an item this raid
        specs = {}, -- name -> spec key, locked once the raid starts
        wishes = {}, -- name -> { [itemID] = true }, up to Rules.MAX_WISH
        items = {}, -- key -> item
        order = {}, -- keys in the order they were added
        active = nil, -- key of the item being rolled for
        seq = 0,
        dry = {}, -- name -> true: a regular (Rules.RegularsFrom), rolls first
        bench = {}, -- name -> true: bench for the night, counts as present
        lateSpec = {}, -- name -> true: first spec came after the start
        log = {}, -- officer actions, for History: { t, by, what, name, key }
    }
end

-- Whether `item` suits `name`'s class and loot spec, ignoring locks.
function Rules.Suits(S, item, name, classID)
    if not Rules.HasClass(item.classMask, classID) then
        return false
    end
    if item.mode == "open" or not item.specs then
        return true -- open to everyone who can use it: specs no longer matter
    end
    local spec = S.specs[name]
    if spec then
        return item.specs[spec] == true
    end
    -- No spec on record (no addon): it must suit every spec of the class.
    return classInSpecs(item.specs, classID)
end

-- Whether `name` may take part in `item` at all, ignoring its state.
function Rules.Eligible(S, item, name, classID)
    if item.restrict then
        -- A tie or a roll-first pass: only these players. In a normal roll a
        -- lock still counts, so a win elsewhere mid-roll drops them out.
        return item.restrict[name] == true and (item.mode ~= "normal" or not S.locks[name])
    end
    return Rules.Suits(S, item, name, classID) and (item.mode == "open" or not S.locks[name])
end

function Rules.CanWant(S, item, name, classID)
    return (item.state == "interest" or item.state == "rolling") and Rules.Eligible(S, item, name, classID)
end

function Rules.CanRoll(S, item, name, classID)
    return item.state == "rolling" and item.rolls[name] == nil and Rules.Eligible(S, item, name, classID)
end

-- Why `name` can't ask for or roll on a live `item`, as one short line for
-- the player, or nil when they can (or already rolled, or it is not live).
-- The same checks as Eligible, in the order they bite.
function Rules.WhyNot(S, item, name, classID)
    if item.state ~= "interest" and item.state ~= "rolling" then
        return nil
    elseif item.rolls[name] or Rules.CanWant(S, item, name, classID) then
        return nil
    end
    if item.restrict and not item.restrict[name] then
        if item.mode == "reserve" then
            if item.itemID and Rules.Wished(S, name, item.itemID) then
                return "You wished for it, but wishers without an item roll first (regulars before others)."
            end
            return "It was on wishlists. Only the players who wished for it roll."
        end
        local dry = next(item.restrict) ~= nil
        for n in pairs(item.restrict) do
            dry = dry and S.dry ~= nil and S.dry[n] == true
        end
        if dry then
            -- A tie among regulars looks the same: word it for both.
            return "Regulars roll first on this one, or only tied players roll again."
        end
        return "Only the players who tied roll again."
    end
    if not Rules.HasClass(item.classMask, classID) then
        return "Your class can't use this item."
    end
    if item.mode ~= "open" and item.specs then
        local spec = S.specs[name]
        if not classInSpecs(item.specs, classID, true) then
            -- Before the spec: picking one would not help.
            return "It isn't for your class. You can roll if nobody it suits wants it."
        elseif not spec then
            return "Pick your loot spec on the Raid tab first."
        elseif not item.specs[spec] then
            return "It isn't for your loot spec. You can roll if nobody it suits wants it."
        end
    end
    if S.locks[name] then
        return "You already won an item. You roll again only if nobody without one wants this."
    end
    return "You can't roll for this item right now."
end

-- Wishlists: S.wishes[name] = { [itemID] = true }. Reads tolerate a session
-- saved before wishlists (no S.wishes).
function Rules.Wished(S, name, itemID)
    local w = S.wishes and S.wishes[name]
    return w ~= nil and w[itemID] == true
end

-- Set of players who wished for itemID, and how many.
function Rules.Wishers(S, itemID)
    local set, n = {}, 0
    for name, w in pairs(S.wishes or {}) do
        if w[itemID] then
            set[name] = true
            n = n + 1
        end
    end
    return set, n
end

local function hasWish(S, name)
    return S.wishes ~= nil and S.wishes[name] ~= nil and next(S.wishes[name]) ~= nil
end

-- One player's wishlist as a sorted array of item IDs.
function Rules.WishList(S, name)
    local t = {}
    for id in pairs(S.wishes and S.wishes[name] or {}) do
        t[#t + 1] = id
    end
    table.sort(t)
    return t
end

-- A wishlist set from a list of IDs on the wire ("" = none), or nil and a
-- reason. All or nothing: one bad entry refuses the whole list.
local function parseWish(csv)
    csv = csv == nil and "" or tostring(csv)
    local set, n = {}, 0
    if csv ~= "" and csv ~= "0" then
        for part in (csv .. ","):gmatch("([^,]*),") do
            local id = part:match("^%d+$") and Rules.Int(part, 1, Rules.MAX_ID)
            if not id then
                return nil, "Not an item."
            elseif set[id] then
                return nil, "An item can be on your wishlist only once."
            end
            set[id], n = true, n + 1
            if n > Rules.MAX_WISH then
                return nil, ("A wishlist holds up to %d items."):format(Rules.MAX_WISH)
            end
        end
    end
    return set, n
end

local function wishCSV(set)
    local t = {}
    for id in pairs(set or {}) do
        t[#t + 1] = id
    end
    table.sort(t)
    return table.concat(t, ",")
end

-- The players who come first on item: those here who wished for it and
-- suit it. Without a win this raid, they. Else, when two or more wishers
-- all won already, those. A lone wisher with a win has no priority.
-- Returns the set and its size (0 = the normal flow).
local function wishGroup(S, item, classOf)
    local all, unlocked, na, nu = {}, {}, 0, 0
    for name in pairs((Rules.Wishers(S, item.itemID))) do
        if classOf(name) and Rules.Suits(S, item, name, classOf(name)) then
            all[name], na = true, na + 1
            if not S.locks[name] then
                unlocked[name], nu = true, nu + 1
            end
        end
    end
    if nu > 0 then
        return unlocked, nu
    elseif na >= 2 then
        return all, na
    end
    return {}, 0
end

-- Highest roll. Returns winner, nil, roll - or nil, tiedSet, roll on a tie -
-- or nil when nobody rolled.
function Rules.Top(item)
    local best, tied = -1, {}
    for name, n in pairs(item.rolls) do
        if n > best then
            best, tied = n, { [name] = true }
        elseif n == best then
            tied[name] = true
        end
    end
    local ties, only = 0, nil
    for name in pairs(tied) do
        ties = ties + 1
        only = name
    end
    if ties == 1 then
        return only, nil, best
    elseif ties > 1 then
        return nil, tied, best
    end
    return nil
end

-- ---- primitive ops -------------------------------------------------------
--
--   NEW     id host title time      fresh session (replaces any other)
--   PHASE   phase time              reserve | live | ended
--   OFF     name 0|1                officer flag
--   LOCK    name 0|1                lockout flag
--   RES     name ids                the whole wishlist: item IDs, comma list
--                                   ("" clears it)
--   ADD     key itemString          new pending item
--   ITEM    key state mode mask csv csv = restricted names ("" = none)
--   WANT    key name 0|1
--   ROLL    key name roll
--   REROLL  key csv                 tie: only these roll again
--   AWARD   key name how time [r]  locks the winner; r = used a wishlist item
--                                   (an undo gives it back)
--   CANCEL  key
--   SPEC    name specKey            "" clears it
--   UNDO    key                     reverses an award
--   ITEMADD key r|s csv             appends names (r) or specs (s) to a
--                                   list an ITEM op marked "+" (too long
--                                   for one addon message)
--   DRY     name                    a regular: rolls first
--   LOG     time by what name key   an officer action, shown in History
--   LOG2    the same, for kinds v0.6.1 does not know. A bench / unbench
--           entry also sets S.bench (bench for the night, counts as present),
--           a timer entry sets S.wait to its key (seconds, WAIT_LO-WAIT_HI)
--   DELIV   key time                a won item reached its winner (trade,
--                                   master loot, or the host won it)
--   ASKWISH time name               `name` asks everyone to check their
--                                   wishlist (a popup for an empty one)
-- ITEM has a seventh field: the specs that may roll ("" = any).
-- ADD has an optional third field: where the drop came from, so the same
-- loot window slot is never added twice.
--
-- Returns the session (NEW returns a new table), or nil plus a reason when
-- the op is malformed. A rejected op changes nothing.
function Rules.Apply(S, op)
    local kind = op[1]
    if kind == "NEW" then
        if type(op[2]) ~= "string" or op[2] == "" or not Rules.ValidName(op[3]) then
            return nil, "bad NEW"
        end
        local title = Rules.Cut(tostring(op[4] or ""):gsub("[%c%^|]", ""), 40)
        return Rules.NewSession(op[2], op[3], title, Rules.Int(op[5], 0, Rules.MAX_ID) or 0)
    end
    if not S then
        return nil, "no session"
    end
    if kind == "PHASE" then
        local p, t = op[2], Rules.Int(op[3], 0, Rules.MAX_ID * 2) or 0
        if p == "live" then
            S.started = S.started or t
            S.ended = nil
        elseif p == "ended" then
            S.ended = t
        elseif p ~= "reserve" then
            return nil, "bad phase"
        end
        S.phase = p
        return S
    end
    if kind == "SPEC" then
        if
            not Rules.ValidName(op[2])
            or (op[3] ~= "" and not Rules.ValidSpec(op[3]))
            or not roomFor(S.specs, op[2])
        then
            return nil, "bad SPEC"
        end
        -- A first spec once the raid started (or a drop was up) is marked:
        -- an open win is then judged by class alone, so a late off-spec
        -- report cannot make a main-spec win free.
        S.lateSpec = S.lateSpec or {}
        if op[3] == "" then
            S.lateSpec[op[2]] = nil
        elseif not S.specs[op[2]] and (S.started or next(S.items)) then
            if not roomFor(S.lateSpec, op[2]) then
                return nil, "bad SPEC"
            end
            S.lateSpec[op[2]] = true
        end
        S.specs[op[2]] = op[3] ~= "" and op[3] or nil
        return S
    end
    if kind == "DRY" then
        S.dry = S.dry or {}
        if not Rules.ValidName(op[2]) or not roomFor(S.dry, op[2]) then
            return nil, "bad DRY"
        end
        S.dry[op[2]] = true
        return S
    end
    if kind == "LOG" or kind == "LOG2" then
        if (kind == "LOG2") ~= (Rules.NEW_LOGS[op[4]] == true) and LOGS[op[4]] then
            return nil, "bad LOG" -- each kind travels on its own op
        end
        local t = Rules.Int(op[2], 0, Rules.MAX_ID * 2)
        if type(op[4]) == "string" and op[4]:match("^%l+$") and not LOGS[op[4]] then
            return nil, "unknown op" -- a newer host's kind: tell, never resync
        end
        if not t or not Rules.ValidName(op[3]) or not LOGS[op[4]] then
            return nil, "bad LOG"
        end
        local name = Rules.ValidName(op[5]) and op[5] or nil
        local key = Rules.Int(op[6], 1, Rules.MAX_ID) and op[6] or nil
        if op[4] == "bench" or op[4] == "unbench" then
            -- The bench lives here, not in an op of its own: v0.6.1 asks for
            -- the whole raid again on an op kind it does not know.
            S.bench = S.bench or {}
            if not name or not roomFor(S.bench, name) then
                return nil, "bad LOG"
            end
            S.bench[name] = op[4] == "bench" or nil
            -- One line per name: the latest. Benched and then unbenched
            -- leaves none (nothing changed), so toggling names cannot push
            -- officer actions out of the log.
            local last
            for i = #(S.log or {}), 1, -1 do
                local e = S.log[i]
                if (e.what == "bench" or e.what == "unbench") and e.name == name then
                    last = last or e.what
                    table.remove(S.log, i)
                end
            end
            if op[4] == "unbench" and last == "bench" then
                return S
            end
        elseif op[4] == "timer" then
            local secs = Rules.Int(op[6], Rules.WAIT_LO, Rules.WAIT_HI)
            if not secs then
                return nil, "bad LOG"
            end
            S.wait = secs
            -- Only the latest timer line is kept: flipping it back and forth
            -- must not push officer actions out of the log.
            for i = #(S.log or {}), 1, -1 do
                if S.log[i].what == "timer" then
                    table.remove(S.log, i)
                end
            end
        end
        S.log = S.log or {}
        -- Full: the oldest entry goes, so the latest officer actions always
        -- show. Cheap kinds go first, then anything but KEEP_LOGS. When only
        -- kept kinds are left, the oldest of the incoming kind (or, for a
        -- kind that is not kept, the incoming entry itself): a flood of
        -- unlocks or master loot reports only pushes out itself, never who
        -- gave what.
        if #S.log >= Rules.MAX_LOG then
            local cheap, other, same
            for i, e in ipairs(S.log) do
                if CHEAP_LOGS[e.what] then
                    cheap = i
                    break
                end
                other = other or (not KEEP_LOGS[e.what] and i) or nil
                same = same or (e.what == op[4] and i) or nil
            end
            local drop = cheap or other or same or (KEEP_LOGS[op[4]] and 1)
            if not drop then
                return S
            end
            table.remove(S.log, drop)
        end
        S.log[#S.log + 1] = { t = t, by = op[3], what = op[4], name = name, key = key }
        return S
    end
    if kind == "ASKWISH" then
        -- Not in a snapshot: an ask is news once, not raid state. Kept on
        -- the session only to space asks out (Rules.Intent).
        local t = Rules.Int(op[2], 0, Rules.MAX_ID * 2)
        if not t or not Rules.ValidName(op[3]) then
            return nil, "bad ASKWISH"
        end
        S.wishAsk = t
        return S
    end
    if kind == "OFF" or kind == "LOCK" or kind == "RES" then
        local name = op[2]
        S.wishes = S.wishes or {}
        local set = kind == "OFF" and S.officers or kind == "LOCK" and S.locks or S.wishes
        if not Rules.ValidName(name) or not roomFor(set, name) then
            return nil, "bad name"
        end
        if kind == "OFF" then
            S.officers[name] = bool(op[3]) or nil
        elseif kind == "LOCK" then
            S.locks[name] = bool(op[3]) or nil
        else
            local wish, n = parseWish(op[3])
            if not wish then
                return nil, "bad wishlist"
            end
            S.wishes[name] = n > 0 and wish or nil
        end
        return S
    end
    local key = op[2]
    if kind == "ADD" then
        local n = Rules.Int(key, 1, Rules.MAX_ID)
        if
            not n
            or tostring(n) ~= key
            or S.items[key]
            or not Rules.ValidItemString(op[3])
            or #S.order >= Rules.MAX_ITEMS
        then
            return nil, "bad ADD"
        end
        local src = cleanSrc(op[4])
        S.items[key] = {
            key = key,
            itemString = op[3],
            itemID = Rules.ItemIDOf(op[3]),
            state = "pending",
            mode = "normal",
            classMask = 0,
            wants = {},
            rolls = {},
            worn = {}, -- name -> what they wear in that slot (WANT)
            src = src, -- loot window source + slot, when added from a corpse
        }
        S.order[#S.order + 1] = key
        if n > S.seq then
            S.seq = n
        end
        return S
    end
    local item = S.items[key]
    if not item then
        -- A kind this copy does not know is a newer host's: tell, never
        -- resync (v0.6.1 asked for the raid again on every one).
        return nil, ITEM_KINDS[kind] and "no item" or "unknown op"
    end
    if kind == "ITEM" then
        -- "done" only comes with a winner, through AWARD.
        local mask = Rules.Int(op[5] or 0, 0, 4095)
        if not STATES[op[3]] or op[3] == "done" or not MODES[op[4]] or not mask then
            return nil, "bad ITEM"
        end
        item.state, item.mode = op[3], op[4]
        item.classMask = mask
        -- "+": the list is long and follows in ITEMADD ops.
        item.restrict = op[6] == "+" and {} or Rules.CSVToSet(op[6])
        item.specs = op[7] == "+" and {} or Rules.CSVToSpecs(op[7])
        -- The first list is the host's "Best for" from ADD (false = any).
        -- Kept so emptying Who can roll cannot make a main-spec win free.
        -- The same table: a "+" list fills both.
        if item.suggested == nil then
            item.suggested = item.specs or false
        end
        if item.state == "interest" or item.state == "rolling" then
            S.active = key
        elseif S.active == key then
            S.active = nil
        end
    elseif kind == "ITEMADD" then
        local list = op[3] == "r" and item.restrict or op[3] == "s" and item.specs
        local set = list and (op[3] == "r" and Rules.CSVToSet(op[4]) or Rules.CSVToSpecs(op[4]))
        if not set then
            return nil, "bad ITEMADD"
        end
        local n = 0
        for k in pairs(list) do
            n = n + (set[k] and 0 or 1)
        end
        for _ in pairs(set) do
            n = n + 1
        end
        if n > Rules.MAX_NAMES then
            return nil, "bad ITEMADD"
        end
        for k in pairs(set) do
            list[k] = true
        end
    elseif kind == "WANT" or kind == "ROLL" then
        local name = op[3]
        if not Rules.ValidName(name) or not roomFor(kind == "WANT" and item.wants or item.rolls, name) then
            return nil, "bad name"
        end
        if kind == "WANT" then
            item.wants[name] = bool(op[4]) or nil
            -- What they wear in that slot, for officers to compare. Advice
            -- only and self-reported: a bad value is dropped, not refused.
            item.worn = item.worn or {}
            item.worn[name] = item.wants[name] and Rules.ValidWorn(op[5]) and op[5] or nil
        else
            local n = Rules.Int(op[4], 1, 100)
            if not n then
                return nil, "bad roll"
            end
            item.rolls[name] = n
        end
    elseif kind == "REROLL" then
        local set = Rules.CSVToSet(op[3])
        if not set or item.state ~= "rolling" then
            return nil, "bad REROLL" -- only a live roll can be re-rolled
        end
        -- Wipe EVERY roll, not just the tied ones: a lower roll left in
        -- place would win if the tied players rolled under it again.
        item.rolls = {}
        item.restrict = set
        item.state = "rolling"
        S.active = key
    elseif kind == "AWARD" then
        if not Rules.ValidName(op[3]) or not HOWS[op[4]] then
            return nil, "bad AWARD"
        end
        item.state, item.winner, item.how, item.awardedAt =
            "done", op[3], op[4], Rules.Int(op[5], 0, Rules.MAX_ID * 2) or 0
        -- Worn gear only helps officers judge a live roll. Dropping it here
        -- keeps it out of saved history and out of every snapshot.
        item.worn = nil
        -- A free roll (item open to all) never locks.
        if op[4] ~= "open" then
            S.locks[op[3]] = true
        end
        -- Winning a wished item takes it off the winner's list. A snapshot
        -- marks it "r" because it replays wishlists after the items.
        item.usedReserve = nil
        local wish = S.wishes and S.wishes[op[3]]
        if (wish and wish[item.itemID]) or op[6] == "r" then
            if wish and wish[item.itemID] then
                wish[item.itemID] = nil
                if not next(wish) then
                    S.wishes[op[3]] = nil
                end
            end
            item.usedReserve = true
        end
        if S.active == key then
            S.active = nil
        end
    elseif kind == "CANCEL" then
        if item.state == "done" then
            return nil, "bad CANCEL" -- a won item is taken back with UNDO
        end
        item.state, item.worn = "cancelled", nil
        if S.active == key then
            S.active = nil
        end
    elseif kind == "DELIV" then
        local t = Rules.Int(op[3], 0, 4e9)
        if item.state ~= "done" or not t then
            return nil, "bad DELIV"
        end
        item.delivered = t
    elseif kind == "UNDO" then
        -- A win given by mistake: the item goes back to waiting, and the
        -- winner is unlocked unless another locking win holds them. A taken
        -- back wishlist win puts the item back on the list.
        local winner = item.winner
        if item.state ~= "done" or not winner then
            return nil, "bad UNDO"
        end
        if item.usedReserve and item.itemID then
            S.wishes = S.wishes or {}
            local wish = S.wishes[winner] or {}
            if count(wish) < Rules.MAX_WISH then
                wish[item.itemID] = true
                S.wishes[winner] = wish
            end
        end
        -- What was taken back stays on the item, for History.
        local rolls = {}
        for name, n in pairs(item.rolls) do
            rolls[name] = n
        end
        item.undone = { winner = winner, how = item.how, rolls = rolls }
        item.state, item.winner, item.how, item.awardedAt, item.usedReserve = "pending", nil, nil, nil, nil
        item.delivered = nil
        item.mode, item.restrict, item.wants, item.rolls, item.worn = "normal", nil, {}, {}, {}
        local other = false
        for _, it in pairs(S.items) do
            if it.state == "done" and it.winner == winner and it.how ~= "open" then
                other = true
            end
        end
        if not other then
            S.locks[winner] = nil
        end
    else
        return nil, "unknown op"
    end
    return S
end

-- ---- intents (host only) -------------------------------------------------
--
-- ctx = { classOf = fn(name) -> classID|nil, now = number }, and optional
-- since(key), rollingSince(key), inEncounter(), isMasterLooter(name),
-- describe(itemString), dry(), itemKnown(itemID) (false: no such item),
-- leadOrAssist(name) (leads or assists the group).
-- Requests anyone may make:      WANT key 0|1, RES ids, SPEC specKey
-- Master looter or officer:      MLGAVE key name
-- Officer, leader or assistant:  ASKWISH
-- Officer requests:              ADD itemString, START key, CALL key, DELIV key,
--                                CLOSE key, OPEN key, SPECS key csv,
--                                UNDO key, SETSPEC name spec, VOID key,
--                                AWARD key name, CANCEL key, LOCK name 0|1,
--                                BENCH name 0|1, PHASE live|ended, TIMER secs
-- Host only:                     OFF name 0|1, ROLLSEEN name roll low high
--
-- Returns ops, note - or nil, reason. `note` is a short line worth showing
-- the raid (for example when an item is opened to everyone).

function Rules.IsOfficer(S, name)
    return name == S.host or S.officers[name] == true
end

-- Longest encoded op the rules emit; RLC_Net sends up to 250 bytes.
Rules.OP_LIMIT = 220
local CHUNK = 180

-- Append the ITEM op for this state to `ops`. A restrict or spec list too
-- long for one addon message goes as "+" and follows in ITEMADD chunks:
-- an oversize op would be dropped by Pack and the clients never told.
local function addItemOps(ops, item, state, mode, mask, restrict, specs)
    local r, sp = Rules.SetToCSV(restrict), Rules.SetToCSV(specs or item.specs)
    local op = { "ITEM", item.key, state, mode, mask or item.classMask or 0, r, sp }
    ops[#ops + 1] = op
    if #Rules.EncodeOp(op) <= Rules.OP_LIMIT then
        return ops
    end
    -- The longer list first, then the other if the op is still too long:
    -- two lists that each fit can be over the limit together.
    local lists = { { 6, "r", r }, { 7, "s", sp } }
    if #sp > #r then
        lists[1], lists[2] = lists[2], lists[1]
    end
    for _, l in ipairs(lists) do
        local field, tag, csv = l[1], l[2], l[3]
        if csv ~= "" and #Rules.EncodeOp(op) > Rules.OP_LIMIT then
            op[field] = "+"
            local chunk = ""
            for part in csv:gmatch("[^,]+") do
                if chunk ~= "" and #chunk + #part + 1 > CHUNK then
                    ops[#ops + 1] = { "ITEMADD", item.key, tag, chunk }
                    chunk = ""
                end
                chunk = chunk == "" and part or (chunk .. "," .. part)
            end
            if chunk ~= "" then
                ops[#ops + 1] = { "ITEMADD", item.key, tag, chunk }
            end
        end
    end
    return ops
end

-- Would this item suit `name` in normal mode, locks aside? Judged on the
-- specs from ADD and the current ones together, so an officer emptying Who
-- can roll cannot turn a main-spec win free. A spec first set after the
-- start, or none at all, is judged by class alone.
local function suitsNormally(S, item, name, classID)
    local specs = item.specs
    if specs and item.suggested == false then
        specs = nil -- ADD said any spec
    elseif specs and item.suggested then
        specs = {}
        for k in pairs(item.suggested) do
            specs[k] = true
        end
        for k in pairs(item.specs) do
            specs[k] = true
        end
    end
    -- A late spec, or none on record (no addon, or never reported): one
    -- spec of the class is enough, so holding the spec back cannot make a
    -- win free.
    if specs and (not S.specs[name] or (S.lateSpec and S.lateSpec[name])) and classInSpecs(specs, classID, true) then
        specs = nil
    end
    return Rules.Suits(S, { classMask = item.classMask, mode = "normal", specs = specs }, name, classID)
end

-- Would `name` take part in this item in normal mode, unlocked? A win on
-- an open item by such a player counts as their item: no free first win
-- for staying quiet on I want this.
local function normallyEligible(S, item, name, classID)
    return not S.locks[name] and suitsNormally(S, item, name, classID)
end

-- Whether a roll is open. Eligibility (locks, specs, Who can roll) is
-- frozen until it closes: nobody can be dropped from a roll once it is in.
local function rolling(S)
    local cur = S.active and S.items[S.active]
    return cur ~= nil and cur.state == "rolling"
end

-- Whether `name` asked for the item that is up. Their spec and lock stay
-- as they are until it is done: a change between the ask and the roll
-- would drop them from it as surely as one mid-roll.
local function asked(S, name)
    local cur = S.active and S.items[S.active]
    return cur ~= nil and cur.state == "interest" and cur.wants[name] == true
end

-- Whether the rules picked `winner` of a done item, not a person, so master
-- loot may give it. CLOSE alone awards "roll" (a by-hand award is "manual",
-- "reserve" or "open"); in an open roll it puts players without an item
-- first, so the top roll is not always the winner. For "reserve" and
-- "open": the top roll among players still here (`here(name)`, as CLOSE
-- drops those who left), or the one wisher here who had no need to roll.
function Rules.ByRules(item, winner, here)
    if item.how == "roll" then
        return true
    elseif item.how == "manual" then
        return false
    end
    local rolls, wishers = {}, 0
    for name, n in pairs(item.rolls or {}) do
        if here(name) then
            rolls[name] = n
        end
    end
    for name in pairs(item.restrict or {}) do
        wishers = wishers + (here(name) and 1 or 0)
    end
    return Rules.Top({ rolls = rolls }) == winner
        or (item.how == "reserve" and next(item.rolls or {}) == nil and wishers == 1 and item.restrict[winner] == true)
end

-- The AWARD op. Applying it takes the item off the winner's wishlist.
local function awardOps(_, item, name, how, now)
    return { "AWARD", item.key, name, how, now }
end

-- Whether any item is on the list: wishlists close at the first one, so
-- nobody wishes for a drop after seeing it (an added item is seen at once).
local function anyAdded(S)
    return next(S.items) ~= nil
end

local function logOp(now, by, what, name, key)
    return { Rules.NEW_LOGS[what] and "LOG2" or "LOG", now, by, what, name or "", key or "" }
end

local function audit(ops, now, by, what, name, key)
    ops[#ops + 1] = logOp(now, by, what, name, key)
    return ops
end

function Rules.Intent(S, who, req, ctx)
    if not S then
        return nil, "No raid session."
    end
    local kind = req[1]
    local classOf = ctx.classOf
    local now = ctx.now or 0

    -- Anyone, about themselves.
    if kind == "WANT" then
        local item = S.items[req[2]]
        if not item then
            return nil, "No such item."
        end
        local on = bool(req[3])
        if on and not Rules.CanWant(S, item, who, classOf(who)) then
            return nil, "You can't ask for this item."
        end
        if on and item.specs and not item.restrict and item.mode ~= "open" and not S.specs[who] then
            -- No spec on record would let you ask for every spec's gear.
            return nil, "Pick your loot spec first."
        end
        local worn = on and Rules.ValidWorn(req[4]) and req[4] or nil
        if (item.wants[who] == true) == on then
            -- Nothing changed, or only the worn item: send nothing. A worn
            -- item alone is advice, not worth a broadcast that one player
            -- could repeat to fill the host's send budget.
            return {}
        end
        local ops = { { "WANT", item.key, who, on and 1 or 0, worn } }
        if not on and item.mode == "reserve" and Rules.Wished(S, who, item.itemID) then
            -- Not interested in an item you wished for takes it off your
            -- wishlist: Call and every later copy leave you out (wishGroup).
            local rest = {}
            for _, id in ipairs(Rules.WishList(S, who)) do
                rest[#rest + 1] = id ~= item.itemID and id or nil
            end
            ops[2] = { "RES", who, table.concat(rest, ",") }
            return ops, nil, { ids = { item.itemID }, why = "You said you are not interested." }
        end
        return ops
    elseif kind == "RES" then
        if S.phase ~= "reserve" or anyAdded(S) then
            return nil, "Wishlists are closed once the raid starts or the first item is up."
        end
        local wish, n = parseWish(req[2])
        if not wish then
            return nil, (select(2, parseWish(req[2])))
        end
        -- A new item the host can't take is left off; the rest still counts
        -- (the third return names what was left off, for the asker only).
        -- An item kept from before was checked when it was added.
        local left, why = {}, nil
        for id in pairs(wish) do
            if not Rules.Wished(S, who, id) then
                local bad
                if ctx.itemKnown and not ctx.itemKnown(id) then
                    bad = "No item has that ID."
                elseif ctx.describe then
                    -- Only gear your class and loot spec can use (when the host
                    -- knows the item; an unknown one reads as fitting everyone).
                    local mask, specs = ctx.describe("item:" .. id)
                    local view = { classMask = mask or 0, mode = "normal", specs = Rules.CSVToSpecs(specs) }
                    if not Rules.Suits(S, view, who, classOf(who)) then
                        bad = S.specs[who] and "That item doesn't suit your class or loot spec."
                            or "That item doesn't suit every spec of your class. Ask an officer to set your loot spec."
                    end
                end
                if bad then
                    left[#left + 1], why = id, bad
                end
            end
        end
        for _, id in ipairs(left) do
            wish[id], n = nil, n - 1
        end
        table.sort(left)
        local same = n == #Rules.WishList(S, who)
        for id in pairs(wish) do
            same = same and Rules.Wished(S, who, id)
        end
        if same then
            if #left > 0 then
                return nil, why -- only items it can't take were new
            end
            return {} -- nothing changed: send nothing
        end
        return { { "RES", who, wishCSV(wish) } }, nil, #left > 0 and { ids = left, why = why } or nil
    elseif kind == "SPEC" then
        -- Your own spec: free to change until the raid starts, then locked
        -- (a first report from a late joiner still counts).
        local spec = req[2]
        if not Rules.KnownSpec(spec, classOf(who)) then
            return nil, "Not a spec."
        end
        if (S.phase ~= "reserve" or anyAdded(S)) and S.specs[who] ~= spec then
            -- A late first report counts between items: not mid-roll, nor on
            -- the item you already asked for or rolled on. It is marked late
            -- (S.lateSpec), so it cannot make an earlier win free.
            -- Nor while an item is up: the spec would be picked to fit it.
            local cur = S.active and S.items[S.active]
            if S.specs[who] or (cur and (cur.wants[who] or cur.rolls[who])) then
                return nil,
                    hasWish(S, who)
                            and "Specs are locked once the raid starts. With a wishlist, yours stays until it is used up."
                        or "Specs are locked once the raid starts. Ask an officer to change yours."
            elseif cur and (cur.state == "interest" or cur.state == "rolling") then
                return nil, "Wait until this item is done."
            end
        end
        if S.specs[who] == spec then
            return {}
        end
        return { { "SPEC", who, spec } }
    end

    -- Host only.
    if kind == "OFF" or kind == "ROLLSEEN" then
        if who ~= S.host then
            return nil, "Only the raid host can do that."
        end
        if kind == "OFF" then
            if not Rules.ValidName(req[2]) then
                return nil, "No such player."
            end
            local on = bool(req[3])
            return { { "OFF", req[2], on and 1 or 0 }, logOp(now, who, on and "officer" or "unofficer", req[2]) }
        end
        -- A roll seen in chat. Only 1-100 rolls count, only on the active
        -- item, and only the first roll from each player.
        local name, roll, low, high = req[2], Rules.Int(req[3], 1, 100), tonumber(req[4]), tonumber(req[5])
        local item = S.active and S.items[S.active]
        if not item or not roll or not classOf(name) then
            return nil -- nothing up, or a bystander's /roll seen nearby
        elseif item.state == "interest" and low == 1 and high == 100 then
            return nil, "Rolls aren't open yet. Click I want this first."
        elseif item.state ~= "rolling" then
            return nil -- a /roll for some other reason
        end
        -- The reasons go back to the player who rolled.
        if low ~= 1 or high ~= 100 then
            return nil, "Only a roll of 1-100 counts. Use the Roll button."
        elseif item.rolls[name] then
            return nil, "You already rolled for this item. Only your first roll counts."
        elseif not Rules.CanRoll(S, item, name, classOf(name)) then
            return nil, "Your roll didn't count: you can't roll for this item. Why can't I? on the roll card says why."
        end
        -- No spec on record is NOT refused here, unlike WANT: a raider
        -- without the addon cannot report one and rolls on class alone. A
        -- modded copy that hides its spec looks the same, so it gets no more.
        return { { "ROLL", item.key, name, roll } }
    end

    -- The master looter (or an officer) saw a session item given from the
    -- game's own loot menu to someone other than its winner. Logged once.
    if kind == "MLGAVE" then
        if not Rules.IsOfficer(S, who) and not (ctx.isMasterLooter and ctx.isMasterLooter(who)) then
            return nil, "Only the master looter can report that."
        end
        local item, name = S.items[req[2]], req[3]
        if not item then
            return nil, "No such item."
        elseif not Rules.ValidName(name) or not classOf(name) then
            return nil, "That player is not in the group."
        elseif name == item.winner then
            return {}
        end
        -- One report per item and player, three per item: the game can
        -- refuse a give (full bags), so the first name reported may not be
        -- who got it, and a flood of names must not fill the log.
        local n = 0
        for _, e in ipairs(S.log or {}) do
            if e.what == "mlgive" and e.key == item.key then
                n = n + 1
                if e.name == name or n >= 3 then
                    return {}
                end
            end
        end
        return { logOp(now, who, "mlgive", name, item.key) }
    end

    -- Ask everyone to check their wishlist while it can still change. The
    -- group's leader and assistants too: they could start a raid anyway.
    if kind == "ASKWISH" then
        if not Rules.IsOfficer(S, who) and not (ctx.leadOrAssist and ctx.leadOrAssist(who)) then
            return nil, "Only the raid host, an officer, the group leader or an assistant can ask for wishlists."
        elseif S.phase ~= "reserve" or anyAdded(S) then
            return nil, "Wishlists are closed once the raid starts or the first item is up."
        elseif S.wishAsk and now - S.wishAsk < Rules.WISH_ASK_GAP then
            -- One popup a minute at most: an ask cannot be used to spam it.
            return nil, "Wishlists were asked for less than a minute ago."
        end
        return { { "ASKWISH", now, who } }
    end

    -- Officers.
    if not Rules.IsOfficer(S, who) then
        return nil, "Only the raid host or an officer can do that."
    end
    if kind == "ADD" then
        if not Rules.ValidItemString(req[2]) then
            return nil, "Not an item."
        end
        if ctx.itemKnown and not ctx.itemKnown(Rules.ItemIDOf(req[2])) then
            return nil, "No item has that ID."
        end
        -- req[3]: where it came from (corpse + loot slot). The same slot
        -- added twice, after a reload or by a second officer, is refused.
        local src = cleanSrc(req[3])
        if src then
            for _, it in pairs(S.items) do
                if it.src == src then
                    return nil, "That drop is already on the list."
                end
            end
        end
        local key = tostring(S.seq + 1)
        local ops = { { "ADD", key, req[2], src } }
        -- The host works out which classes and specs suit it.
        -- Always sent when known, even "any spec": its first ITEM op is what
        -- the item stays suggested for (item.suggested).
        if ctx.describe then
            local mask, specs = ctx.describe(req[2])
            addItemOps(ops, { key = key }, "pending", "normal", mask or 0, nil, Rules.CSVToSpecs(specs) or {})
        end
        return ops
    elseif kind == "SETSPEC" then
        if not Rules.ValidName(req[2]) or (req[3] ~= "" and not Rules.KnownSpec(req[3], classOf(req[2]))) then
            return nil, "Bad spec."
        end
        if (S.specs[req[2]] or "") == req[3] then
            return {} -- nothing changed: no log line to flood with
        end
        if rolling(S) then
            return nil, "Wait until the roll is closed."
        elseif asked(S, req[2]) then
            return nil, "That player asked for this item. Wait until it is done."
        end
        if hasWish(S, req[2]) and (S.phase ~= "reserve" or anyAdded(S)) and S.specs[req[2]] ~= req[3] then
            -- START checks a wish against the spec: a change now would
            -- drop it without a word.
            return nil, "That player has a wishlist. Their spec stays until it is used up."
        end
        return { { "SPEC", req[2], req[3] }, logOp(now, who, "spec", req[2]) }
    elseif kind == "LOCK" then
        if not Rules.ValidName(req[2]) then
            return nil, "No such player."
        end
        if rolling(S) then
            return nil, "Wait until the roll is closed."
        elseif asked(S, req[2]) then
            return nil, "That player asked for this item. Wait until it is done."
        end
        local on = bool(req[3])
        if (S.locks[req[2]] == true) == on then
            return {} -- nothing changed: no log line to flood with
        end
        return { { "LOCK", req[2], on and 1 or 0 }, logOp(now, who, on and "lock" or "unlock", req[2], S.active) }
    elseif kind == "BENCH" then
        if not Rules.ValidName(req[2]) then
            return nil, "No such player."
        elseif S.phase == "ended" then
            return nil, "The raid has ended."
        end
        local on = bool(req[3])
        if (S.bench and S.bench[req[2]] == true) == on then
            return {}
        end
        -- Names can be typed in: cap the bench, or one officer could fill it
        -- with junk until no real bench gets in.
        if on and count(S.bench or {}) >= Rules.MAX_BENCH then
            return nil, ("The bench is full (%d players)."):format(Rules.MAX_BENCH)
        end
        return { logOp(now, who, on and "bench" or "unbench", req[2]) }
    elseif kind == "TIMER" then
        local secs = Rules.Int(req[2], Rules.WAIT_LO, Rules.WAIT_HI)
        if S.phase == "ended" then
            return nil, "The raid has ended."
        elseif rolling(S) then
            -- Only the latest timer line is kept: a change mid-roll would
            -- hide how long that roll was given.
            return nil, "Wait until the roll is closed."
        elseif not secs then
            return nil, ("The roll timer is %d to %d seconds."):format(Rules.WAIT_LO, Rules.WAIT_HI)
        elseif secs == Rules.RollWait(S) then
            return nil, ("The roll timer is already %d seconds."):format(secs)
        end
        return { logOp(now, who, "timer", nil, secs) }
    elseif kind == "PHASE" then
        if req[2] ~= "live" and req[2] ~= "ended" then
            return nil, "Bad phase."
        elseif req[2] == "ended" and who ~= S.host then
            -- Ending lets any assistant start a new raid, which wipes every
            -- lock: an officer with assist could take the raid over.
            return nil, "Only the raid host can end the raid."
        elseif req[2] == S.phase then
            -- Each start or end is a log line: repeats would flood the log.
            return nil, req[2] == "live" and "The raid has already started." or "The raid has already ended."
        end
        local ops = audit({ { "PHASE", req[2], now } }, now, who, req[2])
        -- Raid start: regulars roll first tonight (ctx.dry comes from the
        -- host's saved history, Rules.RegularsFrom).
        if req[2] == "live" and not S.started and ctx.dry then
            for _, name in ipairs(ctx.dry()) do
                if Rules.ValidName(name) then
                    ops[#ops + 1] = { "DRY", name }
                end
            end
        end
        return ops
    end

    local item = S.items[req[2]]
    if not item then
        return nil, "No such item."
    end
    local st = item.state
    if kind == "START" then
        if st ~= "pending" then
            return nil, "That item has already been started."
        end
        local cur = S.active and S.items[S.active]
        if cur and (cur.state == "interest" or cur.state == "rolling") then
            return nil, "Finish the current item first."
        end
        -- Wishers who are here (see wishGroup): not someone who left, nor
        -- someone whose loot spec changed since.
        local group, n = wishGroup(S, item, classOf)
        if n > 0 then
            local ops = addItemOps({}, item, "interest", "reserve", item.classMask, group)
            for name in pairs(group) do
                ops[#ops + 1] = { "WANT", item.key, name, 1 }
            end
            return ops, n == 1 and "On a wishlist." or "On several wishlists: those players come first."
        end
        return addItemOps({}, item, "interest", "normal", item.classMask)
    elseif kind == "CALL" then
        if st ~= "interest" then
            return nil, "Rolls can only be called on an item that is open for interest."
        end
        if ctx.inEncounter and ctx.inEncounter() then
            -- Roll lines can't be read during a boss fight.
            return nil, "Wait for the fight to end."
        end
        if item.mode == "reserve" then
            -- The wishers who come first, as they stand now (wishGroup).
            -- One: nothing to roll for, it is theirs. None (all left): the
            -- item goes to normal interest.
            local here = wishGroup(S, item, classOf)
            -- Regulars among them go first; "regulars" only when that
            -- left someone out, for the note.
            local dry, regulars = {}, false
            for name in pairs(here) do
                if S.dry and S.dry[name] then
                    dry[name] = true
                else
                    regulars = true
                end
            end
            regulars = regulars and next(dry) ~= nil
            here = regulars and dry or here
            local only, n = nil, 0
            for name in pairs(here) do
                only, n = name, n + 1
            end
            if n == 1 then
                -- Narrowed to the winner first: the master looter's copy
                -- hands over an item only its one wisher came first for.
                local ops = addItemOps({}, item, "interest", "reserve", item.classMask, { [only] = true })
                ops[#ops + 1] = { "AWARD", item.key, only, "reserve", now }
                return ops,
                    regulars and "Only one regular who wished for it is here, so it is theirs with no roll."
                        or "Only one player who wished for it can take it, so it is theirs with no roll."
            elseif n == 0 then
                return addItemOps({}, item, "interest", "normal", item.classMask),
                    "No wisher can take it now. Players without an item can ask for it."
            end
            return addItemOps({}, item, "rolling", "reserve", item.classMask, here),
                regulars and "Regulars who wished for it roll first." or "Roll now!"
        elseif item.mode == "normal" then
            local wanting, dry = false, {}
            for name in pairs(item.wants) do
                if classOf(name) and Rules.Eligible(S, item, name, classOf(name)) then
                    wanting = true
                    if S.dry and S.dry[name] then
                        dry[name] = true
                    end
                end
            end
            if not wanting then
                -- Called the moment it went up, nobody has had time to ask:
                -- that would hand it to everyone, locked players too.
                local since = ctx.since and ctx.since(item.key)
                if since and now - since < Rules.InterestWait(S) then
                    return nil, "Give the raid a few seconds to say they want it."
                end
                local ops = addItemOps({}, item, "interest", "open", item.classMask)
                ops[#ops + 1] = logOp(now, who, "open", nil, item.key)
                return ops, "Nobody without an item wants this. It is now open to everyone."
            end
            -- Time given counts: regulars roll first when they want it. Not
            -- before the interest wait: a call the second one regular asks
            -- would shut out the others.
            if next(dry) then
                local since = ctx.since and ctx.since(item.key)
                if since and now - since < Rules.InterestWait(S) then
                    return nil, "Give the raid a few seconds to say they want it."
                end
                return addItemOps({}, item, "rolling", "normal", item.classMask, dry), "Regulars roll first."
            end
        end
        return addItemOps({}, item, "rolling", item.mode, item.classMask, item.restrict), "Roll now!"
    elseif kind == "CLOSE" then
        if st ~= "rolling" then
            return nil, "Nobody is rolling for that item."
        elseif ctx.inEncounter and ctx.inEncounter() then
            -- Rolls made since the pull can't be read: closing now would
            -- settle it on the ones seen before.
            return nil, "Wait for the fight to end."
        end
        -- Give everyone time to roll: closing the second a friend rolls high
        -- would shut out the rest. Only a roll limited to named players
        -- (wishers, regulars, a tie) may close early, once all of them
        -- rolled: anyone in the group may roll on any other.
        local since = ctx.rollingSince and ctx.rollingSince(item.key)
        if since and now - since < Rules.RollWait(S) then
            local early = item.restrict ~= nil and next(item.restrict) ~= nil
            for name in pairs(item.restrict or {}) do
                if not item.rolls[name] and classOf(name) and Rules.Eligible(S, item, name, classOf(name)) then
                    early = false
                end
            end
            if not early then
                return nil, "Give everyone a few seconds to roll."
            end
        end
        -- Only rolls from players still here and still allowed count: one
        -- who left, or (in a normal roll) won another item mid-roll, drops out.
        local valid = {}
        for name, n in pairs(item.rolls) do
            if
                classOf(name)
                and Rules.Eligible(S, item, name, classOf(name))
                and (item.mode ~= "reserve" or Rules.Wished(S, name, item.itemID))
            then
                valid[name] = n
            end
        end
        -- An open roll: players who could have asked for it normally (no
        -- item yet, their spec) come before the rest, whatever was rolled.
        -- Without the addon a /roll is the only way to ask.
        local passed = false
        if item.mode == "open" then
            local first = {}
            for name, n in pairs(valid) do
                if normallyEligible(S, item, name, classOf(name)) then
                    first[name] = n
                else
                    passed = true
                end
            end
            if next(first) then
                valid = first
            else
                passed = false
            end
        end
        local winner, tied, best = Rules.Top({ rolls = valid })
        if winner then
            local how = item.mode == "normal" and "roll" or item.mode
            if how == "open" and normallyEligible(S, item, winner, classOf(winner)) then
                how = "roll" -- could have asked normally: it counts as their item
            end
            local ops = { awardOps(S, item, winner, how, now) }
            -- Who closed it, and when: an officer closing the moment a friend
            -- rolls high shows in History. Their own win shows as an award.
            return audit(ops, now, who, winner == who and "award" or "close", winner, item.key),
                passed and "Players without an item came first on this roll." or nil
        elseif tied then
            return { { "REROLL", item.key, Rules.SetToCSV(tied) } },
                "Tie on " .. best .. ". The tied players roll again."
        end
        -- A roll limited to some players (regulars first, wishers first,
        -- a tie) and none of them rolled: one of them could otherwise hold
        -- the item up by never rolling. After the wait it widens: every
        -- wisher who comes first, else everyone who may roll.
        -- Without the start time (a host reload) only a regulars-first
        -- roll widens, as it always did.
        local dryOnly = item.mode == "normal" and item.restrict ~= nil and next(item.restrict) ~= nil
        for name in pairs(item.restrict or {}) do
            dryOnly = dryOnly and S.dry ~= nil and S.dry[name] == true
        end
        if item.restrict and next(item.restrict) ~= nil and (since or dryOnly) then
            if item.mode == "reserve" then
                local all, wider = wishGroup(S, item, classOf), false
                for name in pairs(all) do
                    wider = wider or not item.restrict[name]
                end
                if wider then
                    return addItemOps({}, item, "rolling", "reserve", item.classMask, all),
                        "Nobody who rolls first has rolled. Every wisher can roll now."
                end
                return addItemOps({}, item, "interest", "normal", item.classMask),
                    "No wisher rolled. Players without an item can ask for it."
            end
            return addItemOps({}, item, "rolling", item.mode, item.classMask),
                "Nobody who rolls first has rolled. Everyone who wants it can roll now."
        end
        return nil, "Nobody has rolled yet."
    elseif kind == "OPEN" then
        if st ~= "interest" and st ~= "rolling" then
            return nil, "That item is not up for rolls."
        end
        if item.mode == "reserve" then
            -- A wisher who is here keeps it; Call opens it if all have left.
            for name in pairs(item.restrict or {}) do
                if classOf(name) then
                    return nil, "A wisher is here. Roll it for them, or give it by hand."
                end
            end
            -- Nobody else could ask while it was on wishlists: Call sends it
            -- to normal interest first.
            if st == "interest" then
                return nil, "No wisher is here. Call the roll so others can ask for it first."
            end
        end
        if item.mode == "normal" then
            -- A /roll counts as asking: players without the addon can't click
            -- I want this. So does a tie: its rolls were wiped for the reroll.
            for _, set in ipairs({ item.wants, item.rolls, item.restrict or {} }) do
                for name in pairs(set) do
                    if classOf(name) and normallyEligible(S, item, name, classOf(name)) then
                        return nil, "Someone without an item wants this. Roll it normally, or give it by hand."
                    end
                end
            end
        end
        local since = ctx.since and ctx.since(item.key)
        if since and now - since < Rules.InterestWait(S) then
            return nil, "Give the raid a few seconds to say they want it."
        end
        local ops = addItemOps({}, item, st, "open", item.classMask)
        ops[#ops + 1] = logOp(now, who, "open", nil, item.key)
        return ops, "Open to everyone."
    elseif kind == "AWARD" then
        if st == "done" or st == "cancelled" then
            return nil, "That item is finished."
        elseif rolling(S) and item.key ~= S.active then
            -- A win locks its winner: not while another roll is frozen.
            return nil, "Wait until the roll is closed."
        end
        local name = req[3]
        if not Rules.ValidName(name) or not classOf(name) then
            return nil, "That player is not in the group."
        end
        local how = (item.mode == "reserve" and item.restrict and item.restrict[name]) and "reserve" or "manual"
        if item.mode == "open" and not normallyEligible(S, item, name, classOf(name)) then
            how = "open" -- an open item given to a locked or off-spec player stays free
        end
        return audit({ awardOps(S, item, name, how, now) }, now, who, "award", name, item.key)
    elseif kind == "CANCEL" then
        if st == "done" or st == "cancelled" then
            return nil, "That item is finished."
        end
        return { { "CANCEL", item.key }, logOp(now, who, "cancel", nil, item.key) }
    elseif kind == "SPECS" then
        if st == "done" or st == "cancelled" then
            return nil, "That item is finished."
        elseif rolling(S) then
            return nil, "Wait until the roll is closed."
        end
        local specs = Rules.CSVToSpecs(req[3]) -- nil = any spec
        if Rules.SetToCSV(specs) == Rules.SetToCSV(item.specs) then
            return {} -- nothing changed: no log line to flood with
        end
        local ops = addItemOps({}, item, st, item.mode, item.classMask, item.restrict, specs or {})
        ops[#ops + 1] = logOp(now, who, "specs", nil, item.key)
        return ops
    elseif kind == "UNDO" then
        if st ~= "done" then
            return nil, "Only a won item can be taken back."
        elseif item.delivered and who ~= S.host then
            return nil, "That item was delivered. Only the raid host can take it back."
        elseif rolling(S) then
            -- An undo unlocks its winner (or locks one): not mid-roll.
            return nil, "Wait until the roll is closed."
        end
        local winner = item.winner
        local ops = { { "UNDO", item.key } }
        -- A free win they could have asked for normally becomes their item:
        -- taking back the win that locked them must not leave them with an
        -- item and no lock.
        for _, it in pairs(S.items) do
            if
                it ~= item
                and it.state == "done"
                and it.winner == winner
                and it.how == "open"
                -- Out of the group their class is unknown: locked, to be safe.
                and (not classOf(winner) or suitsNormally(S, it, winner, classOf(winner)))
            then
                ops[#ops + 1] = { "LOCK", winner, 1 }
                break
            end
        end
        -- A lock an officer set by hand (loot given outside the addon)
        -- stands: the undo clears the lock with the win, so put it back.
        if not ops[2] and S.locks[winner] then
            for i = #(S.log or {}), 1, -1 do
                local e = S.log[i]
                if e.name == winner and (e.what == "lock" or e.what == "unlock") then
                    ops[2] = e.what == "lock" and { "LOCK", winner, 1 } or nil
                    break
                end
            end
        end
        return audit(ops, now, who, "undo", winner, item.key), "Win taken back. Click Start to put it up again."
    elseif kind == "VOID" then
        -- Wipe every roll: everyone rolls again. REROLL wipes, ITEM puts Who
        -- may roll back, so older copies follow it too.
        if st ~= "rolling" then
            return nil, "Nobody is rolling for that item."
        end
        local first = next(item.rolls)
        if not first then
            return {}
        end
        local ops =
            addItemOps({ { "REROLL", item.key, first } }, item, "rolling", item.mode, item.classMask, item.restrict)
        return audit(ops, now, who, "void", nil, item.key), "Rolls wiped. Roll again if you rolled."
    elseif kind == "DELIV" then
        if st ~= "done" then
            return nil, "Only a won item can be delivered."
        elseif item.delivered then
            return nil, "Already delivered."
        end
        return audit({ { "DELIV", item.key, now } }, now, who, "deliv", item.winner, item.key)
    end
    return nil, "Unknown request."
end

-- Everyone the addon saw in a saved raid (a spec, wishlist, want, roll or
-- win), as a set of names.
function Rules.SeenIn(rec)
    local seen = {}
    for name in pairs(rec.specs or {}) do
        seen[name] = true
    end
    for _, set in ipairs({ rec.reserves or {}, rec.wishes or {}, rec.att or {}, rec.bench or {} }) do
        for name in pairs(set) do -- reserves: v0.12 and older raids
            seen[name] = true
        end
    end
    for _, it in pairs(rec.items or {}) do
        for name in pairs(it.wants or {}) do
            seen[name] = true
        end
        for name in pairs(it.rolls or {}) do
            seen[name] = true
        end
        if it.winner then
            seen[it.winner] = true
        end
    end
    return seen
end

-- Per player across saved raids: raids seen in, items won (free rolls
-- counted apart, they are leftovers), and the time of their last win.
-- Only raids that started count. Returns name -> { raids, won, free, last }.
function Rules.PlayerStats(history)
    local out = {}
    local function entry(name)
        out[name] = out[name] or { raids = 0, won = 0, free = 0, last = 0 }
        return out[name]
    end
    for _, rec in pairs(history or {}) do
        if rec.started and not rec.untrusted then
            for name in pairs(Rules.SeenIn(rec)) do
                entry(name).raids = entry(name).raids + 1
            end
            for _, it in pairs(rec.items or {}) do
                if it.state == "done" and it.winner then
                    local e = entry(it.winner)
                    if it.how == "open" then
                        e.free = e.free + 1
                    else
                        e.won = e.won + 1
                    end
                    e.last = math.max(e.last, rec.created or 0)
                end
            end
        end
    end
    return out
end

-- Every item won across saved raids, newest first, two ways:
-- byItem[itemID] and byPlayer[name] list the same entries
-- { t = raid time, winner, s = itemString, how }. An imported win known
-- only by its name has `name` and no `s`, and is in byPlayer only. Like PlayerStats it leaves
-- out raids hosted by someone who was not the leader: those are not proof
-- of who won.
function Rules.Wins(history)
    local all = {}
    for _, rec in pairs(history or {}) do
        if not rec.untrusted then
            for _, it in pairs(rec.items or {}) do
                local id = it.state == "done" and it.winner and Rules.ItemIDOf(it.itemString)
                if id or it.state == "done" and it.winner and it.name then -- an import may know only the name
                    all[#all + 1] = {
                        t = rec.created or 0,
                        winner = it.winner,
                        s = id and it.itemString,
                        name = it.name,
                        how = it.how,
                        id = id,
                    }
                end
            end
        end
    end
    table.sort(all, function(a, b)
        return a.t > b.t or a.t == b.t and (a.s or a.name) < (b.s or b.name)
    end)
    local out = { byItem = {}, byPlayer = {} }
    for _, w in ipairs(all) do
        if w.id then
            out.byItem[w.id] = out.byItem[w.id] or {}
            table.insert(out.byItem[w.id], w)
        end
        out.byPlayer[w.winner] = out.byPlayer[w.winner] or {}
        table.insert(out.byPlayer[w.winner], w)
    end
    return out
end

-- A saved raid as text for Discord: one line per item given, then who was
-- there. itemName(itemString) and short(name) come from the caller (the
-- client knows item names); when is the raid's date as text. Returns the
-- text and its parts, each one Discord message (under DISCORD_MAX).
local HOW_WORDS = { roll = "roll", open = "free roll", reserve = "wishlist", manual = "given" }
function Rules.HistoryText(rec, when, itemName, short)
    local lines = { "**" .. (rec.title and rec.title ~= "" and rec.title or "Raid") .. "** - " .. when }
    for _, key in ipairs(rec.order or {}) do
        local it = rec.items[key]
        if it and it.state == "done" and it.winner then
            local roll = it.rolls and it.rolls[it.winner]
            local how = HOW_WORDS[it.how] or "given"
            if roll and (it.how == "roll" or it.how == "open") then
                how = how .. " " .. roll
            end
            lines[#lines + 1] = string.format(
                "[%s] - %s (%s)",
                it.itemString and itemName(it.itemString) or it.name or "?",
                short(it.winner),
                how
            )
        end
    end
    if #lines == 1 then
        lines[2] = "No items given."
    end
    local p = Rules.RaidPeople(rec)
    local function names(list, label, minutes)
        if #list > 0 then
            -- A long list wraps so no line is over a message.
            local line = "**" .. label .. " (" .. #list .. "):** "
            for i, name in ipairs(list) do
                local m = minutes and p.minutes[name]
                local word = short(name) .. (m and " (" .. m .. " min)" or "") .. (i < #list and ", " or "")
                if #line + #word > Rules.DISCORD_MAX - 100 then
                    lines[#lines + 1], line = line, ""
                end
                line = line .. word
            end
            lines[#lines + 1] = line
        end
    end
    names(p.present, "Present")
    names(p.bench, "Bench")
    names(p.part, "Part of the raid", true)
    -- Discord takes DISCORD_MAX characters a message: split between lines.
    local parts, cur = {}, ""
    for _, line in ipairs(lines) do
        if cur ~= "" and #cur + 1 + #line > Rules.DISCORD_MAX then
            parts[#parts + 1], cur = cur, ""
        end
        cur = cur == "" and line or (cur .. "\n" .. line)
    end
    parts[#parts + 1] = cur
    return table.concat(parts, "\n\n" .. Rules.NEXT_MESSAGE .. "\n\n"), parts
end
Rules.DISCORD_MAX = 2000
Rules.NEXT_MESSAGE = "----- paste the rest as a new message -----"

-- Whether version a ("v1.2.3") is newer than b. Anything that is not
-- three numbers (a dev copy, junk from the wire) is never newer.
local function versionParts(v)
    local x, y, z = tostring(v or ""):match("^v?(%d+)%.(%d+)%.(%d+)$")
    return x and { tonumber(x), tonumber(y), tonumber(z) }
end
function Rules.VersionNewer(a, b)
    local pa, pb = versionParts(a), versionParts(b)
    if not pa or not pb then
        return false
    end
    for i = 1, 3 do
        if pa[i] ~= pb[i] then
            return pa[i] > pb[i]
        end
    end
    return false
end
Rules.ValidVersion = function(v)
    return type(v) == "string" and #v <= 16 and versionParts(v) ~= nil
end
-- How another player's addon compares with ours (the Versions page): nil
-- when we never heard from them, "unknown" when they have the addon but
-- one of the two versions cannot be read, else "older", "newer" or "same".
function Rules.VersionState(theirs, mine)
    if theirs == nil then
        return nil
    end
    if not Rules.ValidVersion(theirs) or not Rules.ValidVersion(mine) then
        return "unknown"
    end
    return Rules.VersionNewer(theirs, mine) and "newer" or Rules.VersionNewer(mine, theirs) and "older" or "same"
end

-- ---- attendance and regulars ----------------------------------------------
-- A saved raid's attendance is kept locally, never sent: rec.att[name] =
-- seconds this client saw name in the group while the raid was live (true
-- in older records: all of it), rec.attSpan = seconds the raid was live,
-- rec.inst = the raid instance, rec.bench = players benched that night.
Rules.MIN_ATTEND = 10 -- players present for a raid to count at all
Rules.ATTEND_SHARE = 0.75 -- share of the raid you must be there for
Rules.REGULAR_WINDOW, Rules.REGULAR_SHARE = 8, 0.75 -- in 75% of the last 8 raids
Rules.NIGHT = 12 * 3600 -- raids this close together in one instance are one night

-- Credit `dt` seconds of a live raid to the players in `online` (a set of
-- names): S.att and S.attSpan. Not while under half the recent peak are
-- online: the rest have gone home, and time after that must not count
-- against them. The peak fades (half in PEAK_HALF seconds), so a raid
-- picked from a bigger gathering starts counting again. Returns whether
-- the time counted.
Rules.PEAK_HALF = 1800
function Rules.Attend(S, online, dt)
    local n = count(online)
    S.attPeak = math.max(n, (S.attPeak or 0) * 0.5 ^ (dt / Rules.PEAK_HALF))
    if n * 2 < S.attPeak then
        return false
    end
    S.att = S.att or {}
    S.attSpan = (S.attSpan or 0) + dt
    for name in pairs(online) do
        -- A legacy `true` (whole night) stays as it is.
        if S.att[name] ~= true then
            S.att[name] = (S.att[name] or 0) + dt
        end
    end
    return true
end

-- Whether `name` was there for raid `rec`. Older raids without att fall
-- back to who wanted or rolled: a spec or a wishlist alone does not count,
-- both can be made before the raid.
function Rules.Present(rec, name)
    if rec.bench and rec.bench[name] then
        return true
    elseif not rec.att then
        for _, it in pairs(rec.items or {}) do
            if (it.wants and it.wants[name]) or (it.rolls and it.rolls[name]) then
                return true
            end
        end
        return false
    end
    local t = rec.att[name]
    return t == true or (type(t) == "number" and rec.attSpan ~= nil and t >= Rules.ATTEND_SHARE * rec.attSpan)
end

-- Who was there for `rec`, bench included, and apart from it who was there
-- in person: only they count toward MIN_ATTEND (a host could bench a list
-- of alts to make a small party count).
local function presentSet(rec)
    local real, plain = {}, { att = rec.att, attSpan = rec.attSpan, items = rec.items }
    local names = { rec.att or {} }
    for _, it in pairs(rec.att and {} or rec.items or {}) do
        names[#names + 1] = it.wants or {}
        names[#names + 1] = it.rolls or {}
    end
    for _, set in ipairs(names) do
        for name in pairs(set) do
            real[name] = real[name] or Rules.Present(plain, name) or nil
        end
    end
    local out = {}
    for _, set in ipairs({ real, rec.bench or {} }) do
        for name in pairs(set) do
            out[name] = true
        end
    end
    return out, real
end

-- Regulars: present in at least REGULAR_SHARE of the last REGULAR_WINDOW
-- raids in `history` (saved sessions by id), other than currentID. They
-- roll first tonight. With `inst`, only raids in that instance count (or
-- older ones that never recorded it). With `tonight` (when this raid
-- starts), raids started within NIGHT of it are left out: an End raid +
-- New raid must not make the first minutes of tonight count as a night.
-- Sorted names.
function Rules.RegularsFrom(history, currentID, inst, tonight)
    local raids = {}
    for id, rec in pairs(history or {}) do
        -- An untrusted raid (hosted by someone who was not the group leader,
        -- seen from another client) could be made up to put friends first.
        if
            id ~= currentID
            and rec.started
            and not (tonight and math.abs(tonight - (tonumber(rec.started) or 0)) <= Rules.NIGHT)
            and not rec.untrusted
            and (not inst or rec.inst == inst or (rec.inst == nil and rec.attSpan == nil and not rec.imported))
        then
            raids[#raids + 1] = { rec = rec }
        end
    end
    table.sort(raids, function(x, y)
        return (x.rec.created or 0) < (y.rec.created or 0)
    end)
    -- End raid + New raid in one evening is one night, not two: raids within
    -- NIGHT of the night's first start, in one instance. Presence is judged
    -- on the whole night (time online over the night's live time), so a
    -- 10-minute second session does not count as the night, and two small
    -- parties do not add up to one raid.
    local all = {}
    for _, r in ipairs(raids) do
        local rec, last = r.rec, all[#all]
        local started = tonumber(rec.started) or 0
        if not (last and rec.inst == last.inst and started - last.started <= Rules.NIGHT) then
            last = { inst = rec.inst, started = started, att = {}, bench = {}, old = {} }
            all[#all + 1] = last
        end
        if rec.att then
            for name, t in pairs(rec.att) do
                local was = last.att[name]
                last.att[name] = (t == true or was == true) or ((tonumber(was) or 0) + (tonumber(t) or 0))
            end
            last.attSpan = rec.attSpan and ((last.attSpan or 0) + rec.attSpan) or last.attSpan
        else
            last.old[#last.old + 1] = rec -- before attendance was kept
        end
        for name in pairs(rec.bench or {}) do
            last.bench[name] = true
        end
    end
    for _, night in ipairs(all) do
        local rec = { att = night.att, attSpan = night.attSpan, bench = night.bench }
        night.seen, night.real = presentSet(rec)
        for _, old in ipairs(night.old) do
            local seen, real = presentSet(old)
            for name in pairs(seen) do
                night.seen[name] = true
            end
            for name in pairs(real) do
                night.real[name] = true
            end
        end
    end
    -- A small party does not count: a night needs MIN_ATTEND players there
    -- in person. The newest REGULAR_WINDOW nights that count.
    local nights = {}
    for i = #all, 1, -1 do
        if #nights >= Rules.REGULAR_WINDOW then
            break
        elseif count(all[i].real) >= Rules.MIN_ATTEND then
            nights[#nights + 1] = all[i]
        end
    end
    local times, need = {}, math.ceil(Rules.REGULAR_SHARE * #nights)
    for _, night in ipairs(nights) do
        for name in pairs(night.seen) do
            times[name] = (times[name] or 0) + 1
        end
    end
    local out = {}
    for name, n in pairs(times) do
        if n >= need then
            out[#out + 1] = name
        end
    end
    table.sort(out)
    return out
end

-- ---- export and import ---------------------------------------------------

-- Who took part in `rec`, as sorted name lists: present (there in person),
-- bench, and part (seen, but not long enough to count), with
-- minutes[name] for whoever has a time on record.
function Rules.RaidPeople(rec)
    local all, real = presentSet(rec)
    local p = { present = {}, bench = {}, part = {}, minutes = {} }
    for name in pairs(all) do
        local list = (rec.bench and rec.bench[name]) and p.bench or real[name] and p.present
        if list then
            list[#list + 1] = name
        end
    end
    for name, t in pairs(rec.att or {}) do
        if type(t) == "number" then
            p.minutes[name] = math.floor(t / 60)
        end
        if not all[name] then
            p.part[#p.part + 1] = name
        end
    end
    for _, list in ipairs({ p.present, p.bench, p.part }) do
        table.sort(list)
    end
    return p
end

Rules.CSV_HEADER = "Date,Raid,Instance,Kind,Player,Class,Minutes,Item ID,Item,How,Roll"
-- One CSV field. A leading = + - @ would run as a formula in a spreadsheet
-- (a raid title comes from the wire): a ' in front keeps it text.
local function csvField(v)
    v = tostring(v or "")
    if v:find("^[=+%-@\t\r]") then
        v = "'" .. v
    end
    if v:find('[,"\r\n]') then
        v = '"' .. v:gsub('"', '""') .. '"'
    end
    return v
end

-- A saved raid as CSV for a spreadsheet, one row per fact: each player
-- (Kind present, bench or part) and each item given (Kind won). `when` is
-- the raid's date as "YYYY-MM-DD HH:MM"; itemName(itemString) and
-- classOf(name) come from the caller and may return nil.
function Rules.HistoryCSV(rec, when, itemName, classOf)
    local rows = { Rules.CSV_HEADER }
    local function row(kind, name, minutes, id, item, how, roll)
        local f = { when, rec.title or "", rec.inst or "", kind, name, classOf(name) or "", minutes or "" }
        for _, v in ipairs({ id or "", item or "", how or "", roll or "" }) do
            f[#f + 1] = v
        end
        for i, v in ipairs(f) do
            f[i] = csvField(v)
        end
        rows[#rows + 1] = table.concat(f, ",")
    end
    local p = Rules.RaidPeople(rec)
    for _, kind in ipairs({ "present", "bench", "part" }) do
        for _, name in ipairs(p[kind]) do
            row(kind, name, p.minutes[name])
        end
    end
    for _, key in ipairs(rec.order or {}) do
        local it = rec.items[key]
        if it and it.state == "done" and it.winner then
            local roll = it.rolls and it.rolls[it.winner]
            local name = it.itemString and itemName(it.itemString) or it.name
            row("won", it.winner, nil, Rules.ItemIDOf(it.itemString), name, HOW_WORDS[it.how], roll)
        end
    end
    return table.concat(rows, "\n")
end

-- Known players for the import, by how a sheet may shorten them: "first
-- surname" and "first" (lower case) to the full name, false when two
-- players share it. From full names ("First Surname", or with "-Realm").
function Rules.NameIndex(fullNames)
    local index = {}
    local function put(key, full)
        if index[key] == nil or index[key] == full then
            index[key] = full
        else
            index[key] = false
        end
    end
    for _, full in ipairs(fullNames) do
        local short = full:match("^(.-)%-[^%-]+$") or full
        if short:find(" ", 1, true) then
            put(short:lower(), full)
            put(short:match("^%S+"):lower(), full)
        end
    end
    return index
end

-- A player name as a sheet may spell it: "First Surname" or
-- "First-Surname", either with "-Realm", a first name alone, or
-- "FirstSurname" run together (split at its second capital: the game
-- allows a capital only at the start of each name). Without a realm, a
-- known player (index, Rules.NameIndex) is that player, realm and all;
-- else it gets ours (`realm`). "Name-Realm" with our realm is a name
-- without a surname. With `realm` nil names carry no realm (Forever since
-- v0.13.0): "First Surname", any realm in the sheet dropped. nil when it is
-- not a name, or a first name nobody (or more than one player) known has.
function Rules.ImportName(s, realm, index)
    index = index or {}
    s = tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local base, r = s:match("^(.- .-)%-([^%s%-]+)$")
    if not base then
        base, r = s:match("^([^%s%-]+%-[^%s%-]+)%-([^%s%-]+)$")
    end
    if not base and realm and s:match("^[^%s%-]+%-(.+)$") == realm then
        return Rules.ValidName(s) and s:find("^[%a\128-\255]") and s or nil
    end
    if not base and s:find("^[%a\128-\255][^%s%-]*$") then
        local known = index[s:lower()]
        -- The second capital: A-Z, or an accented one (U+00C0 to U+00DE).
        local cap = math.min(s:find("%u", 2) or #s + 1, s:find("\195[\128-\158]", 2) or #s + 1)
        if known ~= nil or cap > #s then
            return known or nil -- a first name alone
        end
        s = s:sub(1, cap - 1) .. " " .. s:sub(cap)
    end
    local typed = Rules.TypedName(base or s)
    if typed and (not r or not realm) and index[typed:lower()] then
        return index[typed:lower()]
    end
    local name = typed and (realm and typed .. "-" .. (r or realm) or typed)
    return Rules.ValidName(name) and not (r or ""):find("^[^%a\128-\255]") and name or nil
end

-- CSV (or tab-separated, as a spreadsheet copies cells, or ;) into rows of
-- fields. Quoted fields may hold the separator, "" and line breaks. Blank
-- rows are left out; row.n is the line it started on. Second return: the
-- line of a quote that never closes (the rest would be one field).
local function csvRows(text)
    local first = text:match("^[^\r\n]*")
    local sep = first:find("\t", 1, true) and "\t"
        or (first:find(";", 1, true) and not first:find(",", 1, true)) and ";"
        or ","
    local rows, row, field, i, n, quoted, line, opened = {}, { n = 1 }, {}, 1, #text, false, 1, 1
    local function endField()
        row[#row + 1] = table.concat(field)
        field = {}
    end
    local function endRow()
        endField()
        if table.concat(row):find("%S") then
            rows[#rows + 1] = row
        end
        row = { n = line }
    end
    while i <= n do
        local c = text:sub(i, i)
        if quoted then
            if c == '"' and text:sub(i + 1, i + 1) == '"' then
                field[#field + 1] = '"'
                i = i + 1
            elseif c == '"' then
                quoted = false
            else
                field[#field + 1] = c
                line = line + (c == "\n" and 1 or 0)
            end
        elseif c == '"' and #field == 0 then
            quoted, opened = true, line
        elseif c == sep then
            endField()
        elseif c == "\n" or c == "\r" then
            if c == "\r" and text:sub(i + 1, i + 1) == "\n" then
                i = i + 1
            end
            line = line + 1
            endRow()
        else
            field[#field + 1] = c
        end
        i = i + 1
    end
    endRow()
    return rows, quoted and opened
end

-- Raid posts as guilds keep them in Discord, read into the rows a sheet
-- would give:
--   10-man Team, The Barrow Deeps attendance, Thu 12/17/26 (10 players)
--   Paladin (1): BoneBulwark
--   Thu 12/17, The Barrow Deeps
--   • KitoushiStormborn [Corrupted Gloves of the Harbinger] · MS 49
-- A loot line goes to the raid of its date and instance (the team's
-- attendance post), and one with a note (-Disenchanted-, -BoE sold-) is
-- nobody's win. Dates are month first unless the weekday says the day
-- comes first. A loot line seen in an earlier list (an "all time" one) is
-- not counted again. Other lines are skipped. `today` is "YYYY-MM-DD".
-- nil when the text holds no such post; else rows and problems.
local DOW = { sun = 0, mon = 1, tue = 2, wed = 3, thu = 4, fri = 5, sat = 6 }
local function weekday(y, m, d) -- 0 is Sunday; nil for no month (0/5/26)
    local k = ({ 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 })[m]
    if not k then
        return nil -- the date check refuses the row later, with its line
    end
    if m < 3 then
        y = y - 1
    end
    return (y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + k + d) % 7
end
local function postDay(dow, a, b, y)
    a, b, y = tonumber(a), tonumber(b), tonumber(y)
    y = y < 100 and 2000 + y or y
    local want = DOW[dow:sub(1, 3):lower()]
    if a > 12 or want and b <= 12 and weekday(y, a, b) ~= want and weekday(y, b, a) == want then
        a, b = b, a
    end
    return string.format("%04d-%02d-%02d", y, a, b)
end
local function discordRows(text, today)
    local posts, loot, problems = {}, {}, {}
    local post, section, n = nil, nil, 0
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        n = n + 1
        -- A Discord message is at most 4000 letters: a longer line is no
        -- post, and the item pattern below slows with its length squared.
        line = line:sub(1, 4000):gsub("[\r*]", ""):gsub("^%s+", ""):gsub("%s+$", "")
        local head, dow, a, b, y = line:match("^(.-) attendance, (%a+) (%d%d?)/(%d%d?)/(%d+)")
        local cls, names = line:match("^(%a[%a ]-) %(%d+%): (.+)$")
        local ldow, la, lb, ly, linst = line:match("^(%a+) (%d%d?)/(%d%d?)/?(%d*), (.+)$")
        local who, item, rest = line:gsub("^\226\128\162%s*", ""):gsub("^%-%s+", ""):match("^(.-)%s*%[(.-)%](.*)$")
        if head then
            local team, inst = head:match("^(.*), (.-)$")
            post = { day = postDay(dow, a, b, y), team = team or head, inst = inst or head }
            posts[#posts + 1], section = post, nil
        elseif cls and post and not section and Rules.CLASS_ID[cls:gsub(" ", ""):upper()] then
            for name in names:gmatch("[^,]+") do
                loot[#loot + 1] = { n = n, post = post, kind = "present", who = name, class = cls:gsub(" ", "") }
            end
        elseif ldow and DOW[ldow:sub(1, 3):lower()] and not line:find("%[") then
            section = { dow = ldow, a = la, b = lb, y = ly, inst = linst, post = post }
        elseif who and section and who ~= "" then
            local note = rest:match("^%s*%-%s*(.-)%s*%-")
            local word, roll = rest:match("(%a*)%s*(%d+)%s*$")
            if note then
                problems[#problems + 1] = "line " .. n .. ": [" .. item .. '] is marked "' .. note .. '", so not a win'
            else
                loot[#loot + 1] = {
                    n = n,
                    section = section,
                    kind = "won",
                    who = who,
                    item = item,
                    how = roll and (word:upper() == "OS" and "free roll" or "roll") or "given",
                    roll = roll,
                }
            end
        end
    end
    if #posts == 0 and #loot == 0 then
        return nil
    end
    local rows, first = { { "Date", "Raid", "Instance", "Kind", "Player", "Class", "Item", "How", "Roll", n = 0 } }, {}
    for _, e in ipairs(loot) do
        local p, s = e.post, e.section
        local day, inst = p and p.day, p and p.inst
        if s then
            local y = s.y ~= "" and s.y or s.post and s.post.day:sub(1, 4) or today:sub(1, 4)
            day, inst = postDay(s.dow, s.a, s.b, y), s.inst
            if s.y == "" and not s.post and day > today then
                day = postDay(s.dow, s.a, s.b, tonumber(y) - 1) -- last December, pasted in January
            end
            -- The team's attendance post that day: the one it sits in, else any.
            p = s.post and s.post.day == day and s.post.inst:lower() == inst:lower() and s.post
            for _, q in ipairs(posts) do
                p = p or q.day == day and q.inst:lower() == inst:lower() and q
            end
        end
        local key = table.concat({ day, inst, e.who, e.item or "" }, "\0"):lower()
        if e.kind == "present" or not first[key] or first[key] == s then
            first[key] = first[key] or s
            rows[#rows + 1] = {
                day,
                p and p.team or inst,
                inst,
                e.kind,
                e.who,
                e.class or "",
                e.item or "",
                e.how or "",
                e.roll or "",
                n = e.n,
            }
        end
    end
    return rows, problems
end

-- Column names a sheet may use (lower case, letters only).
local IMPORT_COLUMNS = {
    date = "date",
    raiddate = "date",
    day = "date",
    raid = "raid",
    raidname = "raid",
    instance = "instance",
    kind = "kind",
    status = "kind",
    attendance = "kind",
    attended = "kind",
    present = "kind",
    player = "player",
    playername = "player",
    name = "player",
    character = "player",
    charactername = "player",
    class = "class",
    minutes = "minutes",
    itemid = "itemid",
    item = "item",
    itemname = "item",
    loot = "item",
    how = "how",
    roll = "roll",
}
local IMPORT_KIND = {
    [""] = "present",
    present = "present",
    yes = "present",
    y = "present",
    x = "present",
    ["1"] = "present",
    ["true"] = "present",
    attended = "present",
    bench = "bench",
    benched = "bench",
    part = "part",
    partial = "part",
    late = "part",
    won = "won",
    win = "won",
    loot = "won",
    absent = false,
    no = false,
    n = false,
    ["0"] = false,
    ["false"] = false,
}
local IMPORT_HOW =
    { [""] = "manual", given = "manual", manual = "manual", roll = "roll", reserve = "reserve", wishlist = "reserve" }
IMPORT_HOW["free roll"], IMPORT_HOW["open roll"], IMPORT_HOW.open = "open", "open", "open"
Rules.IMPORT_MAX_TEXT, Rules.IMPORT_MAX_RAIDS = 512 * 1024, 200

-- Raids played before the addon, from raid posts copied out of Discord
-- (discordRows above), or from rows of a sheet: CSV, or cells copied from
-- a spreadsheet (tabs). The columns of HistoryCSV, named in a header row;
-- Date, Raid and Player are enough. A second header row (loot pasted under
-- attendance) starts new columns. Rows with the same date and raid name are
-- one raid. A win whose item has no ID the addon can find keeps its name.
-- Pasted text is untrusted: every field is checked, and a bad line is
-- skipped and named. ctx:
--   by, now        the importer and the server time
--   time(y, m, d, hh, mm)   the local date as a timestamp
--   day(t)         a timestamp as "YYYY-MM-DD"
--   canon(text)    a typed name as a full player name, or nil
--   itemKnown(id), itemByName(name), instanceOf(name)   optional
--   history        saved raids, to find ones already there
-- Returns { raids = {rec...}, classes = {name = token}, replaced = n,
-- problems = {"line N: ..."}, dups = {"..."} }, or nil and a reason.
function Rules.ImportCSV(text, ctx)
    if type(text) ~= "string" or text:find("^%s*$") then
        return nil, "Paste the raids first."
    elseif #text > Rules.IMPORT_MAX_TEXT then
        return nil, "That is too much at once. Import a few months at a time."
    end
    local rows, notes = discordRows(text, ctx.day(ctx.now))
    local open
    if not rows then
        rows, open = csvRows(text)
    end
    if open then
        return nil, "Line " .. open .. ' opens a quote (") that never closes. Fix it, then paste again.'
    end
    -- A header row: the columns it names, and how the sheet wrote them.
    local function header(r)
        local col, names = {}, {}
        for i, h in ipairs(r) do
            local key = IMPORT_COLUMNS[h:lower():gsub("[^%a]", "")]
            if key and not col[key] then
                col[key], names[key] = i, (h:gsub("^%s+", ""):gsub("%s+$", ""))
            end
        end
        return col, names
    end
    local col, names = header(rows[1] or {})
    local missing = {}
    for _, key in ipairs({ "date", "raid", "player" }) do
        missing[#missing + 1] = not col[key] and (key:sub(1, 1):upper() .. key:sub(2)) or nil
    end
    if #missing > 0 then
        return nil,
            "That is not a raid post from Discord, and as a sheet its first line must name the columns. Missing: "
                .. table.concat(missing, ", ")
                .. ". If you pasted from a sheet, try downloading it as CSV."
    end
    local out = { raids = {}, classes = {}, replaced = 0, problems = notes or {}, dups = {} }
    local byKey, order = {}, {}
    local baseInst = {} -- "day:title" -> the first instance a row gave for it
    -- One row: nil when read or skipped (a problem is noted), else a
    -- reason that stops the whole import.
    local function read(r)
        local line = r.n
        local function get(key)
            local v = col[key] and r[col[key]] or ""
            v = v:gsub("^%s+", ""):gsub("%s+$", "")
            return (v:gsub("^'([=+%-@])", "%1")) -- csvField's guard
        end
        local function bad(why)
            out.problems[#out.problems + 1] = "line " .. line .. ": " .. why
        end
        local y, mo, d, rest = get("date"):match("^(%d%d%d%d)%-(%d%d?)%-(%d%d?)(.*)$")
        local hh, mm = (rest or ""):match("^[ T](%d%d?):(%d%d)")
        y, mo, d = Rules.Int(y, 2004, 2100), Rules.Int(mo, 1, 12), Rules.Int(d, 1, 31)
        hh, mm = Rules.Int(hh or 20, 0, 23), Rules.Int(mm or 0, 0, 59)
        local day = y and mo and d and string.format("%04d-%02d-%02d", y, mo, d)
        local t = day and hh and mm and ctx.time(y, mo, d, hh, mm)
        t = t and ctx.day(t) == day and t -- not 31 Feb
        local title = Rules.Cut(get("raid"):gsub("[%c%^|]", ""), 40)
        local kindText = get("kind")
        local kind = IMPORT_KIND[kindText:lower()]
        if kind == "present" and kindText == "" and (get("itemid") ~= "" or get("item") ~= "") then
            kind = "won"
        end
        if kind == false then
            return -- an absent row: nothing to add
        elseif not t then
            return bad("the date must read like 2026-12-12 (or 2026-12-12 20:00)")
        elseif t > ctx.now + 86400 then
            return bad("that date has not happened yet")
        elseif title == "" then
            return bad("no raid name")
        elseif kind == nil then
            return bad(
                (names.kind or "Kind")
                    .. ' says "'
                    .. Rules.Cut(kindText, 20)
                    .. '": it must be present, bench, part or won (absent and no rows are skipped)'
            )
        end
        local name = ctx.canon(get("player"))
        if not name then
            return bad(
                '"'
                    .. Rules.Cut(get("player"), 40)
                    .. '" is not a player the addon knows: write the full name, First Surname, as the game shows it'
            )
        end
        local itemID, itemName, how, roll
        if kind == "won" then
            -- An item the addon cannot find by name is kept by its name.
            local item = get("item")
            itemID = Rules.Int(get("itemid"), 1, Rules.MAX_ID)
                or (get("itemid") == "" and item ~= "" and ctx.itemByName and ctx.itemByName(item))
            itemName = not itemID and get("itemid") == "" and Rules.Cut(item:gsub("[%c|%[%]]", ""), 60)
            how, roll = IMPORT_HOW[get("how"):lower()], Rules.Int(get("roll"), 1, 1000000)
            if not itemID and (itemName or "") == "" then
                return bad("a win needs its Item or Item ID (the number in the item's Wowhead link)")
            elseif itemID and ctx.itemKnown and not ctx.itemKnown(itemID) then
                return bad("no item has ID " .. itemID)
            elseif not how then
                return bad("How must be roll, free roll, wishlist or given")
            end
        end
        local base = day .. ":" .. title:lower()
        -- Two instances by one team on one day are two raids, so the
        -- instance is part of the key. Not when History holds this raid
        -- from an import before that (2026-12-23): it keeps its id, so
        -- importing it again still replaces it. A row with no instance
        -- (a cell typed once, a merged cell) belongs to the day's raid.
        local instText = get("instance")
        local inst = Rules.Int(instText, 1, Rules.MAX_ID)
            or (ctx.instanceOf and (instText ~= "" and ctx.instanceOf(instText) or ctx.instanceOf(title)))
            or baseInst[base]
        local key, old = base, ctx.history and ctx.history["import:" .. base]
        if inst and not (old and old.imported and old.inst == inst) then
            key = base .. ":" .. inst
        end
        if inst and not baseInst[base] then
            baseInst[base] = inst
            local blank = byKey[base] -- rows above it had no instance: the same raid
            if blank and not blank.inst then
                blank.inst = inst
                if key ~= base then
                    blank.id, byKey[key], byKey[base] = "import:" .. key, blank, nil
                end
            end
        end
        local raid = byKey[key]
        if not raid then
            if #order >= Rules.IMPORT_MAX_RAIDS then
                return "That is more than " .. Rules.IMPORT_MAX_RAIDS .. " raids. Import fewer at a time."
            end
            raid = Rules.NewSession("import:" .. key, ctx.by, title, t)
            raid.phase, raid.started, raid.ended, raid.imported, raid.att = "ended", t, t, true, {}
            raid.inst, raid.day = inst, day
            byKey[key], order[#order + 1] = raid, raid
        end
        if not roomFor(kind == "bench" and raid.bench or raid.att, name) then
            return "A raid has more than " .. Rules.MAX_NAMES .. " players."
        end
        local token = get("class"):upper()
        out.classes[name] = Rules.CLASS_ID[token] and token or out.classes[name]
        if kind == "won" then
            if #raid.order >= Rules.MAX_ITEMS then
                return "A raid has more than " .. Rules.MAX_ITEMS .. " items."
            end
            local k = tostring(#raid.order + 1)
            raid.items[k] = {
                key = k,
                itemString = itemID and ("item:" .. itemID) or nil,
                itemID = itemID or nil,
                name = itemName or nil,
                state = "done",
                mode = (how == "open" or how == "reserve") and how or "normal",
                classMask = 0,
                wants = { [name] = true },
                rolls = roll and { [name] = roll } or {},
                worn = {},
                winner = name,
                how = how,
            }
            raid.order[#raid.order + 1] = k
            raid.seq = #raid.order
            raid.locks[name] = true
            raid.att[name] = raid.att[name] or true -- a winner was there
        elseif kind == "bench" then
            raid.bench[name] = true
        elseif kind == "part" then
            local m = Rules.Int(get("minutes"), 0, 24 * 60)
            raid.att[name] = raid.att[name] == true and true or (m or 0) * 60
        else
            raid.att[name] = true
        end
    end
    for idx = 2, #rows do
        local c2, n2 = header(rows[idx])
        if c2.date and c2.raid and c2.player then
            col, names = c2, n2 -- another table pasted under the first
        else
            local stop = read(rows[idx])
            if stop then
                return nil, stop
            end
        end
    end
    -- A day the addon already has a raid in this instance (or either has
    -- none known) is left out: never one night twice. An earlier import of
    -- the same raid is replaced.
    for _, raid in ipairs(order) do
        local dup
        for _, rec in pairs(ctx.history or {}) do
            if
                not rec.imported
                and ctx.day(tonumber(rec.started or rec.created) or 0) == raid.day
                and (
                    (rec.title or ""):lower() == raid.title:lower()
                    or not raid.inst
                    or not rec.inst
                    or rec.inst == raid.inst
                )
            then
                dup = rec
            end
        end
        if dup then
            out.dups[#out.dups + 1] = raid.title
                .. " on "
                .. raid.day
                .. ": History has "
                .. ((dup.title or "") ~= "" and dup.title or "a raid")
                .. " that day"
        else
            out.replaced = out.replaced + ((ctx.history or {})[raid.id] and 1 or 0)
            raid.day = nil
            out.raids[#out.raids + 1] = raid
        end
    end
    -- Classes of players in a raid that is coming in only.
    local seen = {}
    for _, raid in ipairs(out.raids) do
        for name in pairs(Rules.SeenIn(raid)) do
            seen[name] = true
        end
    end
    for name in pairs(out.classes) do
        out.classes[name] = seen[name] and out.classes[name] or nil
    end
    return out
end

-- ---- snapshot -------------------------------------------------------------

local function sameSet(a, b)
    if not a or not b then
        return not a and not b
    end
    for k in pairs(a) do
        if not b[k] then
            return false
        end
    end
    for k in pairs(b) do
        if not a[k] then
            return false
        end
    end
    return true
end

-- Ops that rebuild S from nothing. Sent to a player who reloads or joins
-- late. Locks go LAST and are sent for every past winner too, because each
-- replayed AWARD re-locks its winner and an officer may have unlocked them
-- since.
function Rules.Snapshot(S)
    local ops = { { "NEW", S.id, S.host, S.title, S.created } }
    -- Specs before the start, except those first set later (S.lateSpec):
    -- they follow the items, so the replay marks them late again.
    local late = S.lateSpec or {}
    for name, spec in pairs(S.specs) do
        if not late[name] then
            ops[#ops + 1] = { "SPEC", name, spec }
        end
    end
    if S.started then
        ops[#ops + 1] = { "PHASE", "live", S.started }
    end
    if S.phase == "ended" then
        ops[#ops + 1] = { "PHASE", "ended", S.ended or 0 }
    end
    for name in pairs(S.officers) do
        ops[#ops + 1] = { "OFF", name, 1 }
    end
    local lockNames = {}
    for name in pairs(S.locks) do
        lockNames[name] = true
    end
    for _, key in ipairs(S.order) do
        local item = S.items[key]
        ops[#ops + 1] = { "ADD", key, item.itemString, item.src }
        if item.suggested ~= nil and not sameSet(item.suggested, item.specs) then
            addItemOps(ops, item, "pending", "normal", item.classMask, nil, item.suggested or {})
        end
        local u = item.undone
        if u then -- the win taken back, replayed and taken back again
            for name, n in pairs(u.rolls) do
                ops[#ops + 1] = { "ROLL", key, name, n }
            end
            ops[#ops + 1] = { "AWARD", key, u.winner, u.how, 0 }
            ops[#ops + 1] = { "UNDO", key }
            lockNames[u.winner] = true
        end
        if
            item.state ~= "pending"
            or item.classMask ~= 0
            or item.mode ~= "normal"
            or item.specs
            or item.suggested ~= nil
        then
            -- Finished items replay as their last live state, then AWARD or
            -- CANCEL closes them, exactly as they happened.
            local st = (item.state == "done" or item.state == "cancelled") and "rolling" or item.state
            addItemOps(ops, item, st, item.mode, item.classMask, item.restrict)
        end
        for name in pairs(item.wants) do
            ops[#ops + 1] = { "WANT", key, name, 1, item.worn and item.worn[name] }
        end
        for name, n in pairs(item.rolls) do
            ops[#ops + 1] = { "ROLL", key, name, n }
        end
        if item.state == "done" then
            ops[#ops + 1] = {
                "AWARD",
                key,
                item.winner,
                item.how,
                item.awardedAt or 0,
                item.usedReserve and "r" or "",
            }
            if item.delivered then
                ops[#ops + 1] = { "DELIV", key, item.delivered }
            end
            lockNames[item.winner] = true
        elseif item.state == "cancelled" then
            ops[#ops + 1] = { "CANCEL", key }
        end
    end
    for name in pairs(late) do
        ops[#ops + 1] = { "SPEC", name, S.specs[name] }
    end
    for name in pairs(lockNames) do
        ops[#ops + 1] = { "LOCK", name, S.locks[name] and 1 or 0 }
    end
    -- Wishlists after the items: a replayed AWARD of a wished item would
    -- clear a wish the winner made again later.
    for name, set in pairs(S.wishes or {}) do
        ops[#ops + 1] = { "RES", name, wishCSV(set) }
    end
    for name in pairs(S.dry or {}) do
        ops[#ops + 1] = { "DRY", name }
    end
    -- The log replays the bench. One whose entry a full log dropped is
    -- told again after it.
    local benched, timer = {}, nil
    for _, e in ipairs(S.log or {}) do
        ops[#ops + 1] = logOp(e.t, e.by, e.what, e.name, e.key)
        if e.what == "bench" or e.what == "unbench" then
            benched[e.name] = e.what == "bench"
        elseif e.what == "timer" then
            timer = tonumber(e.key)
        end
    end
    -- The timer too, when a full log dropped its last entry.
    if S.wait and S.wait ~= timer then
        ops[#ops + 1] = logOp(S.created, S.host, "timer", nil, S.wait)
    end
    for name, on in pairs(benched) do
        if on and not (S.bench and S.bench[name]) then
            ops[#ops + 1] = logOp(S.created, S.host, "unbench", name)
        end
    end
    for name in pairs(S.bench or {}) do
        if not benched[name] then
            ops[#ops + 1] = logOp(S.created, S.host, "bench", name)
        end
    end
    -- A finished item replayed after the active one would have cleared
    -- `active` on its AWARD, so name the active item again last.
    local cur = S.active and S.items[S.active]
    if cur then
        addItemOps(ops, cur, cur.state, cur.mode, cur.classMask, cur.restrict)
    end
    return ops
end

-- A short fingerprint of what the wire carries of a session: phase, items
-- (state, winner, wants, rolls), specs and wishlists. The host sends it now
-- and then (BEAT); a copy whose own fingerprint differs missed something
-- and asks for the raid again. Same session, same string, on every copy.
function Rules.Digest(S)
    local h = 7
    local function add(s)
        s = tostring(s)
        for i = 1, #s do
            h = (h * 31 + s:byte(i)) % 2147483629
        end
        h = (h * 31 + 59) % 2147483629 -- ";" between parts
    end
    add(S.phase)
    add(S.active or "")
    add(S.seq or 0)
    for _, key in ipairs(S.order) do
        local item = S.items[key]
        local wants, rolls, sum = 0, 0, 0
        for _ in pairs(item.wants) do
            wants = wants + 1
        end
        for _, n in pairs(item.rolls) do
            rolls, sum = rolls + 1, sum + n
        end
        add(key .. item.state .. (item.winner or "") .. wants .. "." .. rolls .. "." .. sum)
    end
    local names = {}
    for name in pairs(S.specs) do
        names[#names + 1] = name
    end
    for name in pairs(S.wishes or {}) do
        if not S.specs[name] then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    for _, name in ipairs(names) do
        add(name .. "=" .. (S.specs[name] or "") .. "=" .. table.concat(Rules.WishList(S, name), ","))
    end
    return tostring(h)
end
