-- RLC_Core.lua
-- Raid Loot Controller by Serv - https://github.com/powerfulqa/RaidLootController
-- Source-available, see LICENSE.
--
-- Namespace, saved data, player names, the group roster, and the glue that
-- turns ops and requests into state changes. Loads after RLC_Rules.lua.
--
-- Who owns what:
--   * The HOST (the officer who started the raid session) holds the real
--     state. It runs every request through Rules.Intent, applies the
--     resulting ops, and broadcasts them.
--   * Everyone else applies the host's ops and sends requests ("?OP") to
--     the group. Only the host acts on a request.
local ADDON, NS = ...
local Rules = NS.Rules

NS.VERSION = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"

local HISTORY_MAX = 100

-- ---- chat output -----------------------------------------------------------

NS.Print = NS.Kit.Printer("RaidLoot", "ff8800")
-- A line for this player about something they just did (a refusal, a
-- click's result). RLC_UI.lua shows it in the window's Next box while the
-- window is open; until then, and with the window shut, it goes to chat.
-- info: true for a plain result rather than a warning, "joke" for a
-- Why can't I? joke (red, no sound).
function NS.Notice(text, info) -- luacheck: ignore 212
    NS.Print(text)
end

-- Whether every value given can be read (secret values): see RLC_Kit.lua.
NS.CanRead = NS.Kit.CanRead

-- ---- versions --------------------------------------------------------------
-- Other players' addon versions, heard on the catalogue "done asking"
-- message every client sends its guild at login and its group on joining.
-- One chat line per session when someone has a newer one.

NS.versions = {} -- name -> version ("?" = has the addon, version not heard), this session only
local toldNewer = false
local newerBy -- the first player who reported a newer version

-- The chat line carries a green [Click here] link that opens the download
-- address ready to copy (the game cannot open a browser). Registered with
-- LinkUtil, never by replacing SetItemRef: replacing it taints, measured by
-- the WoWClearance and BarWarden ports on Forever.
local DOWNLOAD_URL = "https://github.com/powerfulqa/RaidLootController/releases/latest/download/RaidLootController.zip"
NS.DOWNLOAD_URL = DOWNLOAD_URL
local UPDATE_LINK = "|cff33ff33|Hrlcupdate:latest|h[Click here]|h|r"
if LinkUtil and LinkUtil.RegisterLinkHandler then
    -- Registering twice asserts. A /reload resets Lua state, so this only
    -- guards against another copy of this file registering it first.
    if not (LinkUtil.IsLinkHandlerRegistered and LinkUtil.IsLinkHandlerRegistered("rlcupdate")) then
        LinkUtil.RegisterLinkHandler("rlcupdate", function()
            NS.ShowCopy("Download the latest version", DOWNLOAD_URL, 600, 130)
            return LinkProcessorResponse and LinkProcessorResponse.Handled or nil
        end)
    end
end

-- Any addon message from a player shows they run the addon, whatever it
-- says (RLC_Net.lua calls this for every sender).
function NS.NoteAddon(name)
    if not NS.versions[name] then
        NS.versions[name] = "?"
        if NS.Refresh then
            NS.Refresh()
        end
    end
end

function NS.NoteVersion(name, v)
    if not Rules.ValidVersion(v) then
        return
    end
    if NS.versions[name] ~= v then
        NS.versions[name] = v
        if NS.Refresh then
            NS.Refresh()
        end
    end
    if not toldNewer and Rules.VersionNewer(v, NS.VERSION) then
        -- Two players must say so: one could make up any version.
        if not newerBy or newerBy.name == name then
            newerBy = { name = name, v = v }
            return
        end
        toldNewer = true
        v = Rules.VersionNewer(v, newerBy.v) and newerBy.v or v
        NS.Print("|cffffff00A newer version (%s) is out|r; you have %s. %s to get it.", v, NS.VERSION, UPDATE_LINK)
    end
end

-- Asking who has the addon (the Versions page). "CV", version[, "?"] goes to
-- the group, or to the guild on a click; with the "?" everyone who hears it
-- answers there with a plain CV. It rides the catalogue's message lane
-- (RLC_Net.lua) so it never takes the send budget live rolls need. v0.7.0
-- and older ignore CV (they show once they send anything else); v0.8.0
-- answers only in the group.
local TELL_GAP = 10 -- seconds between our answers in the group, and between our questions
local GUILD_TELL_GAP = 60 -- in the guild: any guildmate can ask, and every copy answers
local lastTell, lastAskV, tellPending = {}, -TELL_GAP, {}
local function tellVersion(dest)
    if tellPending[dest] then
        return -- the answer on its way reaches every asker
    end
    tellPending[dest] = true
    -- Spread out, so a whole raid or guild does not answer in the same second.
    local guild = dest == "GUILD"
    local gap = guild and GUILD_TELL_GAP or TELL_GAP
    local wait = math.max(1 + math.random() * (guild and 9 or 4), (lastTell[dest] or -gap) + gap - GetTime())
    C_Timer.After(wait, function()
        tellPending[dest], lastTell[dest] = nil, GetTime()
        NS.Net.QueueCatalog({ "CV", NS.VERSION, "", NS.MyClass() }, dest)
    end)
end

-- Ask the group, and with `guild` (a click, or once at login: every
-- guildmate's addon answers, at most once a minute each) the guild too.
-- Returns false when there is nobody to ask or we asked a moment ago.
function NS.AskVersions(guild)
    local group = IsInGroup()
    guild = guild and IsInGuild()
    if not (group or guild) or GetTime() - lastAskV < TELL_GAP then
        return false
    end
    lastAskV = GetTime()
    if group then
        NS.Net.QueueCatalog({ "CV", NS.VERSION, "?", NS.MyClass() }, "GROUP")
    end
    if guild then
        NS.Net.QueueCatalog({ "CV", NS.VERSION, "?", NS.MyClass() }, "GUILD")
    end
    return true
end

-- The class a player's addon says they are, this session only: it colours
-- names of players outside the group (guildmates on the Versions page),
-- whose class the game does not tell us. Only ever a colour: the roster's
-- class is used for anything that matters.
NS.classHeard = {} -- name -> class token
function NS.NoteClass(name, token)
    if Rules.CLASS_ID[token] and NS.classHeard[name] ~= token then
        NS.classHeard[name] = token
        if NS.Refresh then
            NS.Refresh()
        end
    end
end
-- Our own class token, sent with our version.
function NS.MyClass()
    return select(2, UnitClass("player")) or ""
end

-- A CV arrived from `sender` on dest ("GROUP" or "GUILD"): CV version
-- ["?"] [class]. A question is answered for anyone in the guild, and in the
-- group only for its members.
function NS.OnVersion(sender, op, dest)
    NS.NoteVersion(sender, op[2])
    NS.NoteClass(sender, op[4])
    if op[3] == "?" and (dest == "GUILD" or NS.roster[sender]) then
        tellVersion(dest)
    end
end

-- The host sent something this version does not know: say so once, since
-- this copy of the raid is now missing it.
function NS.TellOutdated()
    if not toldNewer then
        toldNewer = true
        NS.Print("|cffffff00The raid host has a newer version|r; you have %s. %s to get it.", NS.VERSION, UPDATE_LINK)
    end
end

-- What a bug report needs: version, client, where you are, the session,
-- the message queues and what each newer feature leans on. Names of group
-- members stay in (it is your own raid); guildmates are only counted.
function NS.BugReport()
    local lines = {}
    local function add(fmt, ...)
        lines[#lines + 1] = select("#", ...) > 0 and fmt:format(...) or fmt
    end
    local build, buildNum = GetBuildInfo()
    local S = NS.S()
    add("Raid Loot Controller bug report")
    -- X-Build: the commit a copy was installed from by hand (git describe),
    -- since such a copy keeps the last release's version.
    local dev = C_AddOns.GetAddOnMetadata(ADDON, "X-Build")
    add(
        "Version %s%s, client %s (%s), %s, %s",
        NS.VERSION,
        dev and (" (build " .. dev .. ")") or "",
        build,
        buildNum,
        GetLocale(),
        date("%Y-%m-%d %H:%M")
    )
    add("Me: %s, %s, role: %s", tostring(NS.Me()), select(2, UnitClass("player")) or "?", NS.RoleName())
    local spec, picked = NS.Specs.Mine()
    add("Spec: %s (%s)", tostring(spec), picked and "picked by hand" or "from talents")
    local inInst, instType = IsInInstance()
    local method = C_PartyInfo.GetLootMethod and C_PartyInfo.GetLootMethod()
    for name, v in pairs(Enum.LootMethod or {}) do
        if v == method then
            method = name .. " (" .. v .. ")" -- the game's own name, e.g. Group (3)
        end
    end
    add(
        "Group: %s, %d players, instance: %s, loot method: %s",
        IsInRaid() and "raid" or IsInGroup() and "party" or "none",
        GetNumGroupMembers(),
        inInst and instType or "no",
        tostring(method)
    )
    if inInst then
        -- What the Catalogue files drops under, and its size section.
        local instName, _, _, _, maxPlayers, _, _, instID = GetInstanceInfo()
        add(
            "Instance: %s, id %s, max players %s, fight in progress: %s",
            tostring(instName),
            tostring(instID),
            tostring(maxPlayers),
            tostring(C_InstanceEncounter.IsEncounterInProgress())
        )
    end
    local known, stale = 0, 0
    for _, r in pairs(NS.roster) do
        known, stale = known + 1, stale + (r.stale and 1 or 0)
    end
    add("Roster: %d known, %d not readable right now", known, stale)
    -- Names must read the same on every copy (v0.13.0 dropped the realm).
    local names = {}
    for name in pairs(NS.roster) do
        names[#names + 1] = name
    end
    table.sort(names)
    add(
        "Names: me %s; realm from the game %q, saved %q; group: %s",
        tostring(NS.Me()),
        tostring(GetNormalizedRealmName()),
        tostring(RaidLootControllerDB.realm),
        #names > 0 and table.concat(names, ", ") or "none"
    )
    local demo = NS.Demo or {}
    add(
        "Demo: %s, debug: %s",
        demo.group and ("group, host " .. demo.group) or tostring(demo.active or false),
        tostring(NS.debug or false)
    )
    add(
        "Settings: min quality %s, announce %s, tooltip lines %s, DaylightUI %s, look %s, opacity %s",
        tostring(NS.DB.minQuality),
        tostring(NS.DB.announce),
        tostring(NS.DB.tooltip ~= false),
        C_AddOns.IsAddOnLoaded("DaylightUI") and "loaded" or "not loaded",
        tostring(RaidLootControllerDB.daylightLook ~= false),
        tostring(RaidLootControllerDB.opacity or 100)
    )
    -- A tab missing here is a file that failed to load.
    local tabs = {}
    for key in pairs(NS.UI and NS.UI.refresh or {}) do
        tabs[#tabs + 1] = key
    end
    table.sort(tabs)
    add("Tabs loaded: %s", table.concat(tabs, ", "))
    add("Net: %s", NS.Net.Status())
    add("Dropped messages: %s", NS.Net.Dropped())
    add("Heard: %s", NS.Net.Heard())
    add(
        "Events refused: %s; trial account: %s",
        #NS.badEvents > 0 and table.concat(NS.badEvents, ", ") or "none",
        tostring(IsTrialAccount and (IsTrialAccount() or (IsVeteranTrialAccount and IsVeteranTrialAccount())))
    )
    add("Chat lockdown: %s", tostring(C_ChatInfo.InChatMessagingLockdown()))
    -- Checklist item 39 in every report: this addon's time per frame (fight:
    -- the last boss fight) and its memory.
    local P, M = C_AddOnProfiler, Enum.AddOnProfilerMetric
    local perf = "profiler not available"
    if P and P.GetAddOnMetric and M then
        local function get(k)
            return P.GetAddOnMetric(ADDON, M[k]) or 0
        end
        perf = ("recent %.3f ms, fight %.3f ms, peak %.1f ms, frames over 5 ms %d"):format(
            get("RecentAverageTime"),
            get("EncounterAverageTime"),
            get("PeakTime"),
            get("CountTimeOver5Ms")
        )
    end
    UpdateAddOnMemoryUsage()
    add("Performance: %s; memory %.0f KB", perf, GetAddOnMemoryUsage(ADDON))
    if S then
        local n, officers = 0, 0
        for _ in pairs(S.items) do
            n = n + 1
        end
        for _ in pairs(S.officers) do
            officers = officers + 1
        end
        add(
            "Session: %s, host %s, %s, %d items, active %s, %d officers, seq %d, instance %s, %d s live",
            S.id,
            S.host,
            S.phase,
            n,
            tostring(S.active),
            officers,
            S.seq,
            tostring(S.inst),
            S.attSpan or 0
        )
    else
        add("Session: none")
    end
    local owed, hist = 0, 0
    for _, list in pairs(NS.DB.owed) do
        owed = owed + #list
    end
    for _ in pairs(NS.DB.history) do
        hist = hist + 1
    end
    add("Owed items: %d, raids in history: %d", owed, hist)
    local insts, items, wished = 0, 0, 0
    for _, inst in pairs(NS.DB.catalog) do
        insts = insts + 1
        for _, boss in pairs(inst.b) do
            for _ in pairs(boss.i) do
                items = items + 1
            end
        end
    end
    for _ in pairs(NS.Wish()) do
        wished = wished + 1
    end
    add("Catalogue: %d instances, %d items, %d wished", insts, items, wished)
    -- Group members by name; the guild ping can bring in hundreds more.
    local seen, others = {}, 0
    for name, v in pairs(NS.versions) do
        if NS.roster[name] then
            seen[#seen + 1] = NS.Short(name) .. " " .. v
        else
            others = others + 1
        end
    end
    table.sort(seen)
    add("Versions heard in the group: %s", #seen > 0 and table.concat(seen, ", ") or "none")
    add("Versions heard outside the group: %d players", others)
    -- Roll lines seen as host: read, outside group, no match, or secret.
    local rolls = RaidLootControllerDB.rollLog or {}
    add("Roll lines seen as host (last %d): %s", NS.Loot.ROLL_LOG_MAX, #rolls > 0 and "" or "none")
    for _, e in ipairs(rolls) do
        add(
            "  %s%s%s %s%s",
            date("%m-%d %H:%M:%S", e.t or 0),
            e.fight and " (fight)" or "",
            e.demo and " (group demo)" or "",
            e.what == "secret" and ("secret x" .. (e.n or 1)) or tostring(e.what),
            e.text and (": " .. e.text) or ""
        )
    end
    add("")
    add("What happened, and what did you expect?")
    return table.concat(lines, "\n")
end

-- ---- names -----------------------------------------------------------------
-- Everything inside the addon names a player one way: "First Surname", as
-- the game itself sends it in addon messages and roll lines. Forever names
-- are unique in the region, so no realm (v0.13.0). Before, names were
-- "First Surname-Realm", and since 2026-11-20 the game gives no realm name:
-- each copy stamped every player with the realm it had saved, or none, and
-- a raider's copy then refused the host's raid as someone else's (seen in a
-- group demo 2026-12-20). A realm is still added to a name without a
-- surname (a client without them), as before.
--
-- Forever has character surnames, and the game does not spell a name the
-- same way everywhere: roll lines say "Serv Aszune", while UnitName returns
-- "Serv" plus the surname as its SECOND value (where retail returns the
-- realm). So every name read from the game goes through NS.Canon, which
-- maps any spelling of a group member (first name, first + surname, with
-- or without realm) to their one canonical name. Measured 2026-10-09: a
-- roll line "Serv Aszune rolls 2 (1-100)" did not match "Serv-Realm".

-- Since 2026-11-20 the client returns an empty realm name (a Blizzard change
-- that may be permanent). So the last realm seen is kept in the saved data
-- (DB.realm) and used when the game gives none; see savedRealm below.
local myRealm, savedRealm
local function realm()
    if not myRealm then
        local r = (GetNormalizedRealmName() or ""):gsub("[%s%-]", "")
        if r ~= "" then
            if type(RaidLootControllerDB) == "table" then
                RaidLootControllerDB.realm = r
            end
        else
            r = savedRealm() or ""
        end
        myRealm = r ~= "" and r or nil -- empty before login: ask again later
    end
    return myRealm or ""
end

NS.Realm = realm -- ours, as names carry it ("" until the game says)

-- The canonical name for any full spelling: "First Surname" (a realm after
-- it dropped), or "Name-Realm" for a name without a surname.
function NS.Full(name)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    local base = name:match("^(.-)%-[^%-]*$")
    if base and base:find(" ", 1, true) then
        return base
    end
    if base or name:find(" ", 1, true) then
        return name
    end
    return realm() ~= "" and (name .. "-" .. realm()) or nil
end

local SEP = Constants
        and Constants.CharacterNameSeparatorConsts
        and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
    or " "

-- Canonical name and first name of a unit, or nil.
local FIRST_NAME = "^([^" .. SEP:gsub("%p", "%%%0") .. "]+)"

-- A unit's name as the group sees it ("First Surname"), or nil.
local function unitDisplay(unit)
    local first, second = UnitName(unit)
    -- Unit names can be secret on this client: comparing one throws.
    if not NS.CanRead(first, second) then
        return nil
    end
    if type(first) ~= "string" or first == "" then
        return nil
    end
    -- The second return is the surname whenever there is one, as the game's
    -- own name display reads it (NameUtil.lua, Camelot): no flag decides.
    if type(second) == "string" and second ~= "" and not first:find(SEP, 1, true) then
        return first .. SEP .. second, second
    end
    return first, second
end

-- The realm from before the game stopped giving it: DB.realm, or, in a save
-- older than that field, the realm in this character's own keys ("First
-- Surname-Realm" in mySpec and wish). Nil when unknown or when this name has
-- keys on two realms (no guessing).
savedRealm = function()
    local db = RaidLootControllerDB
    if type(db) ~= "table" then
        return nil
    end
    if type(db.realm) == "string" and db.realm ~= "" then
        return db.realm
    end
    local display = unitDisplay("player")
    if not display then
        return nil
    end
    local prefix = (display .. "-"):lower()
    local found
    for _, t in ipairs({ db.mySpec, db.wish }) do
        for key in pairs(type(t) == "table" and t or {}) do
            if type(key) == "string" and #key > #prefix and key:sub(1, #prefix):lower() == prefix then
                local r = key:sub(#prefix + 1)
                if found and found ~= r then
                    return nil
                end
                found = r
            end
        end
    end
    db.realm = found
    return found
end

local function unitIdentity(unit)
    local display, second = unitDisplay(unit)
    if not display then
        return nil
    end
    if display:find(" ", 1, true) then
        return display, (display:match(FIRST_NAME) or display)
    end
    -- No surname: "Name-Realm", as names were before v0.13.0.
    local _, unitRealm = UnitFullName(unit)
    if not NS.CanRead(unitRealm) then
        unitRealm = nil
    end
    unitRealm = (type(unitRealm) == "string" and unitRealm ~= "" and unitRealm ~= second) and unitRealm or realm()
    unitRealm = unitRealm:gsub("[%s%-]", "")
    return display .. "-" .. unitRealm, (display:match(FIRST_NAME) or display)
end
NS.UnitIdentity = unitIdentity

-- lower-case spelling -> canonical name, for everyone in the group. A bare
-- first name maps only when no one else in the group shares it.
local aliases = {}
-- The same for full spellings only ("First Surname" and the canonical
-- name, never a bare first name): what NS.Canon(name, true) reads.
local fullAliases = {}
-- name -> { unit, classID, classFile, lead, assist }: see "roster" below.
local roster = {}
NS.roster = roster

local function addAlias(t, k, canon)
    if t[k] == nil or t[k] == canon then
        t[k] = canon
    else
        t[k] = false -- two players share this spelling
    end
end
local function addAliases(canon, first)
    local display = canon:match("^(.+)%-[^%-]+$") or canon
    local r = canon:match("%-([^%-]+)$") or ""
    -- "First-Surname": some clients put a hyphen where the space is.
    for _, k in ipairs({ canon:lower(), display:lower(), (display:gsub(" ", "-")):lower() }) do
        addAlias(aliases, k, canon)
        addAlias(fullAliases, k, canon)
    end
    addAlias(aliases, first:lower(), canon)
    if r ~= "" then
        addAlias(aliases, (first .. "-" .. r):lower(), canon)
    end
end

-- Any spelling of a player's name -> the canonical name. `strict` (roll
-- lines): never a bare first name, only "First Surname" or the full name.
function NS.Canon(name, strict)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    if roster[name] then
        return name -- already canonical, even if a shorter spelling is shared
    end
    local t = strict and fullAliases or aliases
    local hit = t[name:lower()]
    local base, r = name:match("^(.-)%-(.+)$")
    if hit == nil and base then
        -- "First Surname-Realm": the player "First Surname", whatever the
        -- realm says. A name that carries a realm (no surname) only when it
        -- is that player's realm.
        hit = t[base:lower()]
        local hr = hit and hit:match("%-([^%-]+)$")
        if hr and hr:lower() ~= r:gsub("[%s%-]", ""):lower() then
            hit = nil
        end
    end
    if hit == false then
        -- Two group members share this spelling. Guessing would credit
        -- one player's rolls and messages to the other (or to the host).
        return nil
    end
    return hit or NS.Full(name)
end

local myName
function NS.Me()
    -- Not cached while the name is unreadable or has no surname yet: read
    -- too early, it would spell us differently from every other copy.
    if not myName then
        local me = unitIdentity("player")
        myName = me and Rules.ValidName(me) and me:find(" ", 1, true) and me or nil
        return myName or me
    end
    return myName
end

-- Whether wins in session S may be handed over by this client without
-- asking: we host it, or its host leads the group. Any assistant can start
-- a session, so a master looter must not give loot on theirs alone.
function NS.TrustedHost(S)
    local r = S and roster[S.host]
    return S ~= nil and (S.host == NS.Me() or (r ~= nil and r.lead == true and not r.stale))
end

function NS.Short(name)
    return name and (name:gsub("%-.*", "")) or "?"
end

-- ---- roster ------------------------------------------------------------------
-- name -> { unit, classID, classFile, lead, assist }. Rebuilt on
-- GROUP_ROSTER_UPDATE. Class files are also remembered in saved data so
-- history can colour names of players who have left.

-- Attendance, kept on the session (never sent): S.att[name] = seconds this
-- client saw `name` in the group, connected and named, while the raid was
-- live; S.attSpan = seconds it saw the raid live at all. Rules.Present and
-- Rules.RegularsFrom read them. Each call credits the time since the last
-- one to whoever is here now (a ticker below calls it every minute), so a
-- 10-minute drop-in counts as 10 minutes, not a whole night. A gap longer
-- than a tick (logged out, loading screen) counts as not seen.
-- ponytail: "in the host's instance" is not checked: UnitPosition gives
-- nothing for other players inside instances on Mainline clients.
local TICK, TICK_MAX = 60, 90
local lastTick -- { id = session id, at = server time }
local lastOn = {} -- name -> true when counted at the last tick

-- The raid instance we are in (GetInstanceInfo's 8th return), or nil.
local function raidInstance()
    local _, kind, _, _, _, _, _, id = GetInstanceInfo()
    return kind == "raid" and NS.CanRead(id) and id or nil
end

local function markAttendance(ending)
    local S = NS.S()
    if not S or not (S.phase == "live" or ending) then
        lastTick = nil
        return
    end
    local now = GetServerTime()
    local dt = lastTick and lastTick.id == S.id and now - lastTick.at or 0
    dt = (dt > 0 and dt <= TICK_MAX) and dt or 0
    lastTick = not ending and { id = S.id, at = now } or nil
    local knew = S.inst
    S.inst = S.inst or (not ending and raidInstance()) or nil
    if not knew and S.inst and NS.IsHost() then
        -- Started outside: the regulars of this instance, now it is known.
        -- A moment later, so the start's own DRY ops have applied first.
        local id = S.id
        C_Timer.After(1, function()
            local cur = NS.S()
            if not cur or cur.id ~= id or cur.phase ~= "live" or not NS.IsHost() then
                return
            end
            local ops = {}
            for _, name in ipairs(NS.DryLastRaid()) do
                if not (cur.dry and cur.dry[name]) then
                    ops[#ops + 1] = { "DRY", name }
                end
            end
            if #ops > 0 then
                NS.ApplyOps(ops, true)
            end
        end)
    end
    S.att = S.att or {}
    S.attSpan = S.attSpan or 0
    if dt == 0 then
        return
    end
    -- During a boss fight names (and maybe UnitIsConnected) are secret and
    -- roster entries go stale: whoever counted at the last readable tick
    -- keeps counting, so a long fight does not cost the whole raid time.
    local wasOn = lastOn
    lastOn = {}
    for name in pairs(roster) do
        local on = NS.IsOnline(name)
        if on == nil then
            on = wasOn[name] == true
        end
        lastOn[name] = on or nil
    end
    Rules.Attend(S, lastOn, dt)
end
C_Timer.NewTicker(TICK, function()
    markAttendance()
end)

local toldDup = {} -- canonical name -> true once told it is shared
local interestAt = {} -- session id .. "\t" .. item key -> when it went up (host only)
local rollingAt = {} -- session id .. "\t" .. item key -> when its roll last opened

function NS.RefreshRoster()
    -- A unit whose name cannot be read now (secret during an encounter)
    -- keeps its last entry instead of dropping out of the group.
    local prevByUnit = {}
    for name, r in pairs(roster) do
        if r.unit then
            prevByUnit[r.unit] = { name = name, r = r }
        end
    end
    wipe(roster)
    wipe(aliases)
    wipe(fullAliases)
    myName = nil
    local dup = {}
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            units[#units + 1] = "raid" .. i
        end
    else
        units[1] = "player"
        for i = 1, GetNumSubgroupMembers() do
            units[#units + 1] = "party" .. i
        end
    end
    local unread = {}
    for _, unit in ipairs(units) do
        local full, first = unitIdentity(unit)
        local entry
        if not full then
            unread[#unread + 1] = unit
        else
            local _, classFile, classID = UnitClass(unit)
            local lead, assist = UnitIsGroupLeader(unit), UnitIsGroupAssistant(unit)
            -- These can be secret while the name is not: a secret must
            -- never reach saved data or a trust check. Keep the last values.
            if not NS.CanRead(classFile, classID, lead, assist) then
                local prev = prevByUnit[unit]
                local p = prev and prev.name == full and prev.r or {}
                classFile, classID, lead, assist = p.classFile, p.classID, p.lead, p.assist
            end
            entry = {
                unit = unit,
                first = first,
                classID = classID,
                classFile = classFile,
                lead = lead,
                assist = assist,
            }
            if classFile and NS.DB then
                NS.DB.classes[full] = classFile
            end
        end
        if full and (dup[full] or roster[full]) then
            -- Two units read as one name: either could be credited with the
            -- other's rolls and messages, so neither counts.
            if roster[full] and not toldDup[full] then
                toldDup[full] = true
                NS.Print(
                    "Two group members both read as %s (%s and %s). Their rolls and messages are ignored; hand their loot out by hand.",
                    full,
                    roster[full].unit,
                    unit
                )
            end
            dup[full], roster[full] = true, nil
        elseif full then
            addAliases(full, first)
            roster[full] = entry
        end
    end
    for full in pairs(dup) do
        aliases[full:lower()], fullAliases[full:lower()] = false, false
    end
    -- Unreadable units keep their last name, after the readable ones: unit
    -- tokens shift when someone leaves, so a kept name already read live
    -- belongs to that unit and is skipped, never counted as a duplicate.
    for _, unit in ipairs(unread) do
        local prev = prevByUnit[unit]
        if prev and not roster[prev.name] and not dup[prev.name] then
            -- Unit tokens shift when someone leaves: this may now be another
            -- player. Kept for rolls and messages by name, never used to
            -- tell who a unit is (trade, whisper, attendance).
            prev.r.unit, prev.r.stale = unit, true
            addAliases(prev.name, prev.r.first or prev.name)
            roster[prev.name] = prev.r
        end
    end
    if NS.Demo and NS.Demo.active then
        NS.Demo.AddRoster(roster) -- fake raiders stay listed in demo mode
    end
    markAttendance()
end

function NS.ClassOf(name)
    local r = roster[name]
    return r and r.classID
end

-- Coloured short name.
-- Coloured short name; `first`: the first name only, for narrow columns.
function NS.ColorName(name, first)
    local file = (roster[name] and roster[name].classFile) or (NS.DB and NS.DB.classes[name]) or NS.classHeard[name]
    local color = file and C_ClassColor.GetClassColor(file)
    local short = NS.Short(name)
    if first then
        short = short:match(FIRST_NAME) or short
    end
    return color and color:WrapTextInColorCode(short) or short
end

-- Whether a group member is connected: true, false, or nil when it cannot
-- be told right now (names unreadable in a fight, a secret value, no unit).
function NS.IsOnline(name)
    local r = roster[name]
    if not r or r.stale or not r.unit then
        return nil
    end
    local on = UnitIsConnected(r.unit) -- can be secret
    if not NS.CanRead(on) then
        return nil
    end
    return on == true
end

function NS.IsLeadOrAssist(name)
    local r = roster[name]
    return r and not r.stale and (r.lead or r.assist) or false
end

-- ---- items -----------------------------------------------------------------

-- A secret link (a loot slot read in a fight, say) reads as none: string
-- methods on a secret throw.
function NS.ItemStringOf(link)
    return type(link) == "string" and NS.CanRead(link) and link:match("|H(item:[%d:%-]+)|h") or nil
end

-- An item ID from typed text: a bare number or a pasted item link.
function NS.ItemIDFrom(text)
    return tonumber(text) or Rules.ItemIDOf(NS.ItemStringOf(text) or "")
end

-- A display link for an itemString, or a placeholder while the client
-- fetches the item; GET_ITEM_INFO_RECEIVED refreshes the window.
local requested = {} -- itemID -> true once asked for
function NS.LinkOf(itemString)
    local _, link = C_Item.GetItemInfo(itemString)
    if link then
        return link
    end
    local id = Rules.ItemIDOf(itemString)
    if id and not requested[id] then
        requested[id] = true -- once: a redraw asks for every link it shows
        C_Item.RequestLoadItemDataByID(id)
    end
    return "[item " .. tostring(id) .. "]"
end

function NS.IconOf(itemString)
    local id = Rules.ItemIDOf(itemString) -- nil for an import known by name
    return id and C_Item.GetItemIconByID(id) or 134400
end

-- ---- state -------------------------------------------------------------------

function NS.S()
    return NS.DB and NS.DB.session
end

function NS.IsHost()
    local S = NS.S()
    return S ~= nil and S.host == NS.Me() and S.phase ~= "ended"
end

-- A group member other than our host sends raid updates: they host a raid
-- of their own (two groups merged, or two players clicked New raid). Ops
-- count only from our host, so both raids run side by side until the
-- leader starts one for everyone. Told once per raid and sender, to our
-- host and the group leader only: they are the ones who can fix it.
local toldOtherHost = {} -- our session id .. " " .. sender -> true
function NS.OtherHost(sender)
    local S, me = NS.S(), NS.Me()
    local mine = roster[me]
    if not S or S.phase == "ended" or sender == S.host or not roster[sender] then
        return
    end
    if not NS.IsHost() and not (mine and mine.lead) then
        return
    end
    local key = S.id .. " " .. sender
    if toldOtherHost[key] then
        return
    end
    toldOtherHost[key] = true
    NS.Print(
        "%s is running a second raid in this group, so loot is split between two raids. %s",
        NS.ColorName(sender),
        (mine and mine.lead) and "Click New raid on the Raid tab so everyone is in one."
            or "Ask the group leader to click New raid so everyone is in one."
    )
end

-- An ended raid stays saved for its history, but nobody runs it any more.
function NS.IsOfficer()
    local S = NS.S()
    return S ~= nil and S.phase ~= "ended" and Rules.IsOfficer(S, NS.Me())
end

-- Bumped whenever saved history changes, so views built from it (Stats,
-- the tooltip's "You won this") rebuild only then.
NS.historyGen = 0
NS.opGen = 0

-- This character's wishlist, itemID -> true. Per character, like the spec
-- it goes with (DB.mySpec): a mage's wishes mean nothing to a warrior.
function NS.Wish()
    local me = NS.Me() or "?"
    NS.DB.wish[me] = NS.DB.wish[me] or {}
    return NS.DB.wish[me]
end

-- ---- the raid wishlist -------------------------------------------------------
-- One list: the Catalogue stars. While a raid takes wishlists, the host's
-- list for us is kept equal to our stars for the raid's instance, plus items
-- added by hand (box, /rlc wish, Pick...), which are starred too. Taking an
-- item off unstars it. Sent only when it differs, never once wishlists lock.

NS.wishGen = 0 -- bumped on every star change (the Catalogue's cached scans)

-- Whether the raid still takes wishlists: before the start and the first item.
function NS.WishesOpen(S)
    return S ~= nil and S.phase == "reserve" and next(S.items) == nil
end

-- The raid's instance: where it ran, else what its name says ("MC week 3"),
-- else the raid instance we are standing in.
function NS.RaidInstance(S)
    return S.inst or NS.Catalog.InstanceOf(NS.DB.catalog, S.title) or raidInstance()
end

local function suitsMe(id)
    return NS.Specs.SuitsMe("item:" .. id)
end

-- What we last asked the host for: its list until the answer is in.
local wishSent -- { id = session id, list = item IDs, at = GetTime() }
local function wishBase(S)
    if wishSent and wishSent.id == S.id and GetTime() - wishSent.at < 10 then
        return wishSent.list
    end
    return Rules.WishList(S, NS.Me())
end

-- Items taken off by hand since login: never starred again from the host's list.
local unstarred = {}

-- The list this raid should have for us (sorted item IDs). `add`: one more
-- item, starred already.
function NS.RaidWishes(S, add)
    -- An item the host holds for us with no star here (a list made by
    -- whisper, a reserve from an older version, a reinstall) gets one, so
    -- a sync never drops it without the player asking.
    local wish = NS.Wish()
    for _, id in ipairs(Rules.WishList(S, NS.Me())) do
        if not wish[id] and not unstarred[id] then
            wish[id] = true
            NS.wishGen = NS.wishGen + 1
        end
    end
    local cur = { unpack(wishBase(S)) }
    cur[#cur + 1] = add
    return NS.Catalog.RaidWishes(NS.DB.catalog, NS.Wish(), NS.RaidInstance(S), cur, Rules.MAX_WISH, suitsMe)
end

-- onBeat: the host's check-in (RLC_Net.lua BEAT). A request it never
-- answered (dropped as too many, or lost) goes again; one it refused
-- (an ERR since) waits for a change.
function NS.SyncWishes(add, onBeat)
    local S, me = NS.S(), NS.Me()
    if not me or not NS.WishesOpen(S) then
        return
    elseif onBeat and wishSent and wishSent.id == S.id and (NS.lastErrAt or -1) >= wishSent.at then
        return
    end
    local want = NS.RaidWishes(S, add)
    local csv = table.concat(want, ",")
    if csv == table.concat(wishBase(S), ",") then
        return
    end
    wishSent = { id = S.id, list = want, at = GetTime() }
    NS.Act("RES", csv)
end

-- Ops for us arrive in bursts (a snapshot): one sync after them. Not while
-- a snapshot is still arriving: its NEW reads as open wishlists until its
-- PHASE comes, a message later. The timer after a NEW syncs then.
local syncPending, replayUntil = false, -1
local function syncSoon()
    if not syncPending then
        syncPending = true
        C_Timer.After(0, function()
            syncPending = false
            if GetTime() >= replayUntil then
                NS.SyncWishes()
            end
        end)
    end
end

-- Star an item: on the wishlist of every raid where it drops. True, or nil
-- and why not.
local function star(id)
    local wish = NS.Wish()
    if wish[id] then
        return true
    end
    local ok, where = NS.Catalog.CanWish(NS.DB.catalog, wish, id, Rules.MAX_WISH)
    if not ok then
        return nil, ("You have %d wishes for %s. Take one off first."):format(Rules.MAX_WISH, where)
    elseif not C_Item.GetItemInfoInstant(id) then
        return nil, "No item has that ID."
    elseif suitsMe(id) == false then
        return nil, "That item doesn't suit your loot spec."
    end
    wish[id], unstarred[id] = true, nil
    NS.wishGen = NS.wishGen + 1
    return true
end

function NS.Star(id)
    local ok, why = star(id)
    if ok then
        NS.SyncWishes()
    end
    NS.Refresh()
    return ok, why
end

-- Unstar items (a list of IDs): off every raid wishlist. Also drops an
-- item left on the host's list that is not starred.
function NS.Unstar(ids)
    for _, id in ipairs(ids) do
        NS.Wish()[id], unstarred[id] = nil, true
    end
    NS.wishGen = NS.wishGen + 1
    NS.SyncWishes()
    NS.Refresh()
end

-- Put one item on our raid wishlist by hand, whatever instance it drops
-- in: starred, and sent. Says why when it can't.
function NS.AddWish(id)
    id = Rules.Int(id, 1, Rules.MAX_ID)
    if not id then
        NS.Notice("Not an item. Shift-click one, or type its item ID.")
        return
    end
    local S, me = NS.S(), NS.Me()
    local open = NS.WishesOpen(S)
    local link = NS.LinkOf("item:" .. id)
    if open and Rules.Wished(S, me, id) then
        NS.Notice(link .. " is already on your wishlist.", true)
        return
    elseif open and #wishBase(S) >= Rules.MAX_WISH then
        NS.Notice(("Your wishlist is full (%d items). Take one off first."):format(Rules.MAX_WISH))
        return
    end
    local ok, why = star(id)
    if not ok then
        NS.Notice(why)
    elseif open then
        NS.SyncWishes(id)
    else
        NS.Notice("Starred " .. link .. ". It goes on your wishlist in the next raid where it drops.", true)
    end
    NS.Refresh()
end

-- Who won what in saved raids (Rules.Wins), for every tooltip that says so.
local wins, winsGen
function NS.Wins()
    if winsGen ~= NS.historyGen then
        wins, winsGen = Rules.Wins(NS.DB.history), NS.historyGen
    end
    return wins
end

-- History holds the live session table itself, not a copy: NEW always
-- makes a fresh table, so an old raid's entry never changes again.
local function saveHistory(S)
    local H = NS.DB.history
    local isNew = H[S.id] == nil
    H[S.id] = S
    if not isNew then
        return
    end
    local ids = {}
    for id, rec in pairs(H) do
        if id ~= S.id then -- never the raid just saved
            ids[#ids + 1] = { id = id, t = rec.created or 0, u = rec.untrusted == true }
        end
    end
    if #ids >= HISTORY_MAX then
        -- Untrusted raids go first, so a flood of made-up ones never pushes
        -- real raids out; then the oldest.
        table.sort(ids, function(a, b)
            if a.u ~= b.u then
                return a.u
            end
            return a.t < b.t
        end)
        for i = 1, #ids - HISTORY_MAX + 1 do
            H[ids[i].id] = nil
        end
    end
end

-- Officer log entries our copy had before a resend of the same session:
-- the host's copy must never make ours shorter (it may have dropped or
-- never had them). They stay marked `kept` until the resend brings the
-- same entry, which then matches the kept one instead of adding a second.
local function keptEntry(S, op)
    if not (S and S.log and (op[1] == "LOG" or op[1] == "LOG2")) then
        return
    end
    local t = Rules.Int(op[2], 0, Rules.MAX_ID * 2)
    for _, e in ipairs(S.log) do
        if
            e.kept
            and e.t == t
            and e.by == op[3]
            and e.what == op[4]
            and (e.name or "") == (op[5] or "")
            and tostring(e.key or "") == tostring(op[6] or "")
        then
            return e
        end
    end
end

-- Oldest first, entries with the same time kept in their order.
local function sortLog(log)
    for i, e in ipairs(log) do
        e.i = i
    end
    table.sort(log, function(a, b)
        if a.t ~= b.t then
            return (a.t or 0) < (b.t or 0)
        end
        return a.i < b.i
    end)
    for _, e in ipairs(log) do
        e.i = nil
    end
end

-- Apply ops to our copy. The host also broadcasts them. Returns how many
-- ops did not fit our copy (a sign we missed some).
local seenWin = {} -- session id .. item key -> true: that win was news once
function NS.ApplyOps(ops, broadcast)
    local S = NS.S()
    local changedHistory, gotNew, logMoved, winsChanged = false, false, false, false
    local rejected = 0
    for _, op in ipairs(ops) do
        -- An UNDO takes the win back, so the old winner is no longer owed it.
        -- Not a snapshot's replay of a win taken back earlier (its AWARD has
        -- no time): that winner may be owed this item again since.
        local undone = op[1] == "UNDO" and S and S.items[op[2]]
        undone = undone
            and undone.winner
            and (undone.awardedAt or 0) > 0
            and { who = undone.winner, s = undone.itemString }
        -- A resent NEW of our own session keeps who attended (local only)
        -- and every officer log entry we saw.
        local prev = op[1] == "NEW" and S and S.id == op[2] and S
        local kept = keptEntry(S, op)
        local newS, why
        if kept then
            kept.kept, newS = nil, S -- the resend has it too
        else
            newS, why = Rules.Apply(S, op)
        end
        if newS and prev then
            newS.att, newS.attSpan, newS.inst =
                newS.att or prev.att, newS.attSpan or prev.attSpan, newS.inst or prev.inst
            newS.attPeak = newS.attPeak or prev.attPeak
            newS.log = newS.log or {}
            for i = math.max(1, #(prev.log or {}) - Rules.MAX_LOG + 1), #(prev.log or {}) do
                local e = prev.log[i]
                -- The bench and the roll timer live in their log lines
                -- (Rules.Apply sets S.bench and S.wait): the resend's own
                -- lines must be applied, never matched against a kept copy.
                if e.what ~= "bench" and e.what ~= "unbench" and e.what ~= "timer" then
                    newS.log[#newS.log + 1] =
                        { t = e.t, by = e.by, what = e.what, name = e.name, key = e.key, kept = true }
                end
            end
            logMoved = true
        elseif newS and (op[1] == "LOG" or op[1] == "LOG2") then
            -- Entries arrive in time order: sort only when one does not.
            local log, n = newS.log, newS.log and #newS.log or 0
            logMoved = logMoved or (n > 1 and (log[n].t or 0) < (log[n - 1].t or 0))
        end
        if undone and newS then
            NS.Loot.Forget(undone.who, undone.s)
        end
        local owedList = undone and newS and NS.DB.owed[undone.who]
        if owedList then
            for i, s in ipairs(owedList) do
                if s == undone.s then
                    table.remove(owedList, i)
                    NS.Loot.OwedChanged()
                    break
                end
            end
        end
        if why == "unknown op" then
            NS.TellOutdated() -- not a missed op: asking for a resync would not help
        elseif not newS then
            rejected = rejected + 1
        else
            S = newS
            NS.DB.session = S
            if broadcast then
                NS.Net.Queue(op)
            end
            local k = op[1]
            gotNew = gotNew or k == "NEW"
            if (k == "RES" or k == "SPEC") and op[2] == NS.Me() then
                syncSoon() -- our spec is on record now, or the host's list moved
            elseif k == "ASKWISH" and op[3] ~= NS.Me() and NS.OnWishAsk then
                local by = op[3]
                C_Timer.After(0, function() -- after the rest of this batch
                    NS.OnWishAsk(by)
                end)
            elseif k == "ASKWISH" then
                NS.Print("Asked everyone to check their wishlist.")
            elseif k == "PHASE" and op[2] == "live" and NS.Demo and NS.Demo.group then
                C_Timer.After(0, NS.Demo.OnLive) -- the group demo's boss loot
            end
            S.untrusted = S.untrusted or (k == "NEW" and op.untrusted) or nil
            if k == "NEW" or k == "PHASE" or k == "AWARD" or k == "CANCEL" or k == "ADD" or k == "UNDO" then
                changedHistory = true
                -- Wins and Stats read only raids, phases and done items.
                winsChanged = winsChanged or (k ~= "CANCEL" and k ~= "ADD")
            end
            if k == "PHASE" then
                markAttendance(op[2] == "ended")
            elseif k == "REROLL" or k == "VOID" then
                rollingAt[S.id .. "\t" .. tostring(op[2])] = GetServerTime()
            end
            if k == "ITEM" or k == "UNDO" or k == "CANCEL" or k == "AWARD" then
                -- When each item went up for interest (Rules.Intent CALL and
                -- OPEN). Kept while it is up; a take-back starts it again.
                -- A new mode (reserve dropping to normal) starts it again:
                -- nobody could ask for it in the old one.
                local ik = S.id .. "\t" .. tostring(op[2])
                local up = k == "ITEM" and (op[3] == "interest" or op[3] == "rolling")
                local was = interestAt[ik]
                interestAt[ik] = up and (was and was.mode == op[4] and was or { at = GetServerTime(), mode = op[4] })
                    or nil
                -- Every opening of the roll starts the minimum roll time again.
                rollingAt[ik] = (k == "ITEM" and op[3] == "rolling") and GetServerTime() or rollingAt[ik]
            end
            local winKey = (k == "UNDO" or k == "AWARD") and S.id .. "\t" .. tostring(op[2])
            if k == "UNDO" then
                seenWin[winKey] = nil -- a later win of this item is news again
            elseif k == "AWARD" and not seenWin[winKey] then
                seenWin[winKey] = true
                local item = S.items[op[2]]
                -- Only fresh wins are news; a snapshot replays old ones,
                -- and one we already saw stays quiet.
                if (item.awardedAt or 0) >= GetServerTime() - 120 then
                    NS.Print("%s won %s.", NS.ColorName(op[3]), NS.LinkOf(item.itemString))
                    -- The master looter's addon hands the item over (the
                    -- host's when loot is not on Master Looter). Next frame:
                    -- an error there must not cut this batch of ops short.
                    if NS.Loot and NS.Loot.IAmGiver() and not item.delivered then
                        if NS.TrustedHost(S) then
                            local id, key, winner = S.id, op[2], item.winner
                            C_Timer.After(0, function()
                                -- The live item: a snapshot this frame may have
                                -- replaced the session tables.
                                local now = NS.S()
                                local live = now and now.id == id and now.items[key]
                                if live and live.state == "done" and live.winner == winner and not live.delivered then
                                    NS.Loot.Deliver(live)
                                end
                            end)
                        else
                            NS.Print(
                                "The raid host %s does not lead the group, so the item was not handed over. Give it by hand if the win is right.",
                                NS.ColorName(S.host)
                            )
                        end
                    end
                end
            end
        end
    end
    if logMoved and S and S.log then
        sortLog(S.log)
    end
    if changedHistory and S then
        saveHistory(S)
        if winsChanged then
            NS.historyGen = NS.historyGen + 1 -- who won what, or which raids exist
        end
    end
    -- History holds the live session, so any op (a want, a roll) changes
    -- it a little. Views that show those (Stats) also watch this.
    NS.opGen = NS.opGen + 1
    if NS.Refresh then
        NS.Refresh()
    end
    -- A new or replayed session may not have our spec yet. Asked once the
    -- rest of a snapshot (with the specs) has had time to arrive.
    if gotNew and NS.Specs and not broadcast then
        replayUntil = GetTime() + 5
        C_Timer.After(5, function()
            NS.Specs.Report()
            NS.SyncWishes() -- after the spec: the host checks each item against it
        end)
    end
    return rejected
end

-- Ask the host for the whole session. Throttled, and retried a few times
-- while we still have nothing, since the first ask can land in a loading
-- screen or before the host's roster knows us.
-- `tries` > 0 only for the retries below; every first ask (a missed op,
-- joining, /rlc sync) is throttled. Returns true when it asked.
local lastSyncAsk = -600
function NS.RequestSync(tries)
    if not IsInGroup() or NS.IsHost() then
        return
    end
    local now = GetTime()
    if (tries or 0) == 0 and now - lastSyncAsk < 30 then
        return
    end
    lastSyncAsk = now
    -- "1": we have nothing, so the host answers sooner (Net.SendSnapshot).
    local S = NS.S()
    NS.Net.Queue({ "?SYNC", (not S or S.phase == "ended") and 1 or nil })
    tries = (tries or 0) + 1
    if tries < 3 then
        C_Timer.After(15, function()
            -- No session yet, or only an ended one: the ask may have been lost.
            local now2 = NS.S()
            if not now2 or now2.phase == "ended" then
                NS.RequestSync(tries)
            end
        end)
    end
    return true
end

-- Whether we asked for a snapshot recently enough that one arriving now
-- answers us. Longer than the host's 120 s snapshot gap (RLC_Net.lua), or
-- the answer we waited for would be ignored as unasked.
function NS.SyncAskedRecently()
    return GetTime() - lastSyncAsk < 150
end

-- Show a line to the whole raid: always as a NOTE op that addon users
-- print, and also in raid chat when the host has announcing on (so players
-- without the addon see it too). The chat send can be blocked from an event
-- handler on this client and says nothing when it is, so the NOTE always
-- goes too, even if addon users then read the line twice.
function NS.Announce(text, itemString)
    local line = itemString and (NS.LinkOf(itemString) .. " - " .. text) or text
    local demo = NS.Demo and NS.Demo.active
    if NS.DB.announce and not demo and IsInGroup() and not C_ChatInfo.InChatMessagingLockdown() then
        C_ChatInfo.SendChatMessage(line, IsInRaid() and "RAID" or "PARTY")
    end
    NS.Print(line)
    NS.Net.Queue({ "NOTE", line })
end

-- Players to roll first tonight: the regulars of this raid instance (see
-- Rules.RegularsFrom), from saved history. Before the instance is known
-- (started outside) nobody yet: every instance mixed would pick the wrong
-- players. markAttendance sends them once the host is inside.
function NS.DryLastRaid()
    local S = NS.S()
    local inst = S and (S.inst or raidInstance())
    return inst and Rules.RegularsFrom(NS.DB.history, S.id, inst, S.started or GetServerTime()) or {}
end

local lastSyncFrom, lastErrTo = {}, {}

-- The host runs a request. `who` is the requester's full name. Returns
-- true when it went through, else nil and the reason (if any). `quiet`:
-- the caller tells the player itself (they have no addon to hear it).
-- Rules.Intent's view of the game, built once (a request comes per roll).
local intentCtx = {
    classOf = NS.ClassOf,
    describe = function(itemString) -- RLC_Specs.lua loads after this file
        return NS.Specs.DescribeItem(itemString)
    end,
    -- The client's item table, cached or not (RLC_Catalog.lua drops
    -- unknown ids the same way).
    itemKnown = function(id)
        return id ~= nil and C_Item.GetItemInfoInstant(id) ~= nil
    end,
    dry = NS.DryLastRaid,
    since = function(key)
        local up = interestAt[NS.S().id .. "\t" .. key]
        return up and up.at
    end,
    rollingSince = function(key)
        return rollingAt[NS.S().id .. "\t" .. key]
    end,
    inEncounter = function()
        return C_InstanceEncounter.IsEncounterInProgress() == true
    end,
    isMasterLooter = function(name)
        return NS.Loot.IsMasterLooter(name)
    end,
    leadOrAssist = function(name)
        return NS.IsLeadOrAssist(name)
    end,
}

function NS.HandleRequest(who, req, quiet)
    local S = NS.S()
    if not NS.IsHost() then
        return
    end
    if req[1] == "SYNC" then
        -- One resend per player per 60 s: a spammed sync would keep the
        -- host resending the whole raid ahead of live traffic.
        local now = GetTime()
        if who ~= NS.Me() and now - (lastSyncFrom[who] or -60) < 60 then
            return
        end
        lastSyncFrom[who] = now
        NS.Net.SendSnapshot(req[2] == "1", who) -- "1": the asker has no session
        return
    end
    intentCtx.now = GetServerTime()
    local ops, note, off = Rules.Intent(S, who, req, intentCtx)
    -- A line for one player only: a refusal, or what was left off a wishlist.
    local function tell(to, text)
        if to == NS.Me() then
            NS.Notice(text)
        elseif GetTime() - (lastErrTo[to] or -60) >= 5 then
            -- At most one error line per player per 5 s: a spammed
            -- /roll must not flood the raid's addon channel.
            lastErrTo[to] = GetTime()
            NS.Net.Queue({ "ERR", to, text })
        end
    end
    if not ops then
        -- A refused roll is told to the player who rolled, not the host. Only
        -- the host's own ROLLSEEN names someone else; from anyone else the
        -- reply goes back to the sender, so nobody can aim error spam.
        local to = (req[1] == "ROLLSEEN" and who == S.host) and req[2] or who
        if NS.debug and req[1] == "ROLLSEEN" then
            NS.Print("debug: roll from %s refused: %s", tostring(req[2]), tostring(note))
        end
        if note and to and not quiet then
            tell(to, note)
        end
        return nil, note
    end
    NS.ApplyOps(ops, true)
    if off and not quiet then
        -- As many links as one addon message holds (a link is about 65
        -- bytes), the rest as a count: an op over the limit is never sent.
        local links, text = {}, ("Left off your wishlist: %d item(s). %s"):format(#off.ids, off.why)
        for i, id in ipairs(off.ids) do
            links[i] = NS.LinkOf("item:" .. id)
            local more = #off.ids - i
            local try = ("Left off your wishlist: %s%s. %s"):format(
                table.concat(links, ", "),
                more > 0 and (" and %d more"):format(more) or "",
                off.why
            )
            if #Rules.EncodeOp({ "ERR", who, try }) > Rules.OP_LIMIT then
                break
            end
            text = try
        end
        tell(who, text)
    end
    if note then
        local item = req[2] and S.items[req[2]]
        NS.Announce(note, item and item.itemString)
    end
    return true
end

-- Every button and slash command goes through here.
function NS.Act(...)
    local req = { ... }
    if not NS.S() then
        NS.Notice("No raid running. The raid leader or an assistant starts one from the Raid tab.")
        return
    end
    if NS.IsHost() then
        NS.HandleRequest(NS.Me(), req)
    else
        req[1] = "?" .. req[1]
        NS.Net.Queue(req)
    end
end

-- Guild members, "First Surname" -> class token, read at most every 30 s
-- (`fresh` reads now). How Forever spells a guild roster name is not
-- measured: "First Surname", "First Surname-Realm" and "First-Surname" are
-- all taken.
local guildClasses, guildAt = {}, -100
function NS.GuildClasses(fresh)
    if fresh or GetTime() - guildAt > 30 then
        guildAt = GetTime()
        wipe(guildClasses)
        for i = 1, IsInGuild() and (GetNumGuildMembers() or 0) or 0 do
            local name, _, _, _, _, _, _, _, _, _, token = GetGuildRosterInfo(i)
            if NS.CanRead(name, token) and type(name) == "string" then
                local display = name:find(" ", 1, true) and name:gsub("%-.*$", "") or name
                local n = Rules.TypedName(display)
                if n and Rules.CLASS_ID[token] then
                    guildClasses[n] = token
                end
            end
        end
        if not next(guildClasses) then
            guildAt = -100 -- the server may not have answered yet: read again next time
        end
    end
    return guildClasses
end

-- Officers: bench a player by typed name, in the group's raid or not
-- (Bench... lists only players from recent raids). A guild member's class
-- is kept, so their name shows in class colour.
function NS.BenchByName(text)
    local name = Rules.TypedName(text)
    if not name then
        NS.Notice("Type the player's full name: First Surname.")
        return
    end
    -- A guild member's own spelling, whatever case was typed.
    local guild = NS.GuildClasses()
    for g in pairs(guild) do
        if g:lower() == name:lower() then
            name = g
            break
        end
    end
    local canon = NS.Canon(name, true) or NS.Full(name)
    if not canon then
        NS.Notice("Your realm is not known yet. Try again in a moment.")
        return
    elseif NS.roster[canon] then
        NS.Notice(name .. " is in the group, so they already count as there.")
        return
    end
    local token = guild[name]
    if token then
        NS.DB.classes[canon] = token
        NS.NoteClass(canon, token)
    end
    -- Said first: a refusal (a full bench) then takes the box over.
    NS.Notice("Benched " .. name .. "." .. (token and "" or " Not in your guild list: check the spelling."), true)
    NS.Act("BENCH", canon, 1)
end

-- Start a new raid session with us as host.
function NS.NewSession(title)
    if IsInGroup() and not UnitIsGroupLeader("player") and not UnitIsGroupAssistant("player") then
        NS.Notice("Only the raid leader or an assistant can start a raid.")
        return
    end
    local me = NS.Me()
    local t = GetServerTime()
    NS.ApplyOps({ { "NEW", me .. "-" .. t, me, title ~= "" and title or (GetInstanceInfo() or "Raid"), t } }, true)
    NS.Announce(
        "New raid started. Open /rlc to make your wishlist (up to 5 items) before the raid starts. No addon? Whisper me: !rlc wish <item>"
    )
    NS.Specs.Report(true)
    NS.SyncWishes()
end

-- ---- events ------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {}

-- An event name this client does not know throws in RegisterEvent and
-- would stop the rest of the file loading: note it for /rlc report instead.
-- Registered once, with the first handler: RegisterEvent returns false for
-- an event the frame already has, which read as refused (seen in a
-- report, 2026-12-21: every event with two handlers or more was listed).
NS.badEvents = {}
function NS.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        local ok, registered = pcall(frame.RegisterEvent, frame, event)
        if not ok or registered == false then
            NS.badEvents[#NS.badEvents + 1] = event
        end
    end
    table.insert(handlers[event], fn)
end

-- One handler failing (a secret value, an unmeasured API) must not stop
-- the others for the same event; its error still reaches the error frame.
frame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event]) do
        local ok, err = pcall(fn, ...)
        if not ok then
            geterrorhandler()(err)
        end
    end
end)

-- v0.13.0: names lose their realm ("First Surname-Realm" -> "First
-- Surname", see NS.Full), in keys and values alike, and a raid id
-- "Host-Realm-time" becomes "Host-time" (a host's resend is checked against
-- it). Only realms seen where a name sits (a raid's host, attendance and
-- specs, class, spec and wishlist keys, DB.realm), or none at all ("Name-", saved by a copy that
-- never knew its realm), so a raid title is never cut. Once per save.
function NS.DropRealms(DB)
    local realms = { [""] = true }
    local function learn(name)
        local r = type(name) == "string" and name:match("^[^%s%-]+ [^%s%-]+%-([^%s%-]+)$")
        if r then
            realms[r] = true
        end
    end
    learn("a b-" .. tostring(DB.realm or ""))
    for _, t in ipairs({ DB.classes or {}, DB.mySpec or {}, DB.wish or {} }) do
        for k in pairs(t) do
            learn(k)
        end
    end
    for _, rec in pairs(DB.history or {}) do
        if type(rec) == "table" then
            learn(rec.host)
            for _, set in ipairs({ rec.att or {}, rec.specs or {} }) do
                for k in pairs(set) do
                    learn(k)
                end
            end
        end
    end
    learn(type(DB.session) == "table" and DB.session.host)
    local function fix(v)
        if type(v) ~= "string" then
            return v
        end
        local base, r = v:match("^([^%s%-]+ [^%s%-]+)%-([^%s%-]*)$")
        if base and realms[r] then
            return base
        end
        local host, r2, t = v:match("^([^%s%-]+ [^%s%-]+)%-([^%s%-]*)%-(%d+)$")
        return host and realms[r2] and (host .. "-" .. t) or v
    end
    -- Typed text is never a player: a raid title "Night Run-Aszune" stays.
    local TEXT = { title = true, inst = true }
    local seen = {}
    local function walk(t)
        if seen[t] then
            return
        end
        seen[t] = true
        local moves = {}
        for k, v in pairs(t) do
            if type(v) == "table" then
                walk(v)
            elseif not TEXT[k] and fix(v) ~= v then
                t[k] = fix(v) -- an existing key: allowed while iterating
            end
            if fix(k) ~= k then
                moves[#moves + 1] = k
            end
        end
        for _, k in ipairs(moves) do
            local nk = fix(k)
            if t[nk] == nil then
                t[nk] = t[k]
            elseif type(t[nk]) == "number" and type(t[k]) == "number" then
                t[nk] = math.max(t[nk], t[k]) -- attendance seen both ways: the longer
            end -- else a name saved both ways keeps the newer entry
            t[k] = nil
        end
    end
    walk(DB)
end

NS.On("ADDON_LOADED", function(name)
    if name ~= ADDON then
        return
    end
    RaidLootControllerDB = type(RaidLootControllerDB) == "table" and RaidLootControllerDB or {}
    local DB = RaidLootControllerDB
    DB.history = type(DB.history) == "table" and DB.history or {}
    DB.classes = type(DB.classes) == "table" and DB.classes or {}
    DB.owed = type(DB.owed) == "table" and DB.owed or {}
    DB.catalog = type(DB.catalog) == "table" and DB.catalog or {}
    DB.rollLog = type(DB.rollLog) == "table" and DB.rollLog or {} -- roll lines the host saw (RLC_Loot.lua)
    DB.mySpec = type(DB.mySpec) == "table" and DB.mySpec or {} -- "First Surname" -> spec picked by hand
    -- "First Surname" -> itemID -> true: each character's Catalogue wishlist (NS.Wish).
    DB.wish = type(DB.wish) == "table" and DB.wish or {}
    for key, list in pairs(DB.wish) do
        if type(list) ~= "table" then
            DB.wish[key] = nil -- the first builds kept one list for the whole account
        end
    end
    if DB.announce == nil then
        DB.announce = true
    end
    DB.minQuality = tonumber(DB.minQuality) or 3
    -- "First Surname" -> when we whispered them the download link (Versions
    -- tab), kept a day so a /reload does not whisper them again.
    DB.whispered = type(DB.whispered) == "table" and DB.whispered or {}
    for who, at in pairs(DB.whispered) do
        if type(at) ~= "number" or GetServerTime() - at > 86400 then
            DB.whispered[who] = nil
        end
    end
    if not DB.noRealms then
        NS.DropRealms(DB)
        DB.noRealms = true
    end
    if type(DB.session) ~= "table" or DB.session.v ~= 1 then
        DB.session = nil
    else
        local saved = DB.session
        if type(saved.specs) ~= "table" then
            saved.specs = {} -- saved before specs existed
        end
        -- Saved before wishlists: each reserve becomes a one-item wishlist.
        if type(saved.wishes) ~= "table" then
            saved.wishes = {}
            for who, id in pairs(type(saved.reserves) == "table" and saved.reserves or {}) do
                if type(id) == "number" then
                    saved.wishes[who] = { [id] = true }
                end
            end
            saved.reserves = nil
        end
    end
    NS.DB = DB
    -- A raid left open (the host logged off, or a test session) ends on its
    -- own once it is idle long enough (Rules.IsStale), so the next day never
    -- opens "in progress". It stays in History like any ended raid.
    local S = DB.session
    if S and S.phase ~= "ended" and Rules.IsStale(S, GetServerTime()) then
        -- autoEnded: if the host is in fact still running it, their next
        -- snapshot is taken (Rules.AcceptNew).
        S.phase, S.ended, S.active, S.autoEnded = "ended", GetServerTime(), nil, true
    end
    if S then
        saveHistory(S) -- history and session are one table again after a reload
    end
    -- Saved data only keeps what is still used. Worn gear on finished items
    -- (saved before v0.5.0), catalogue kill ids older than a day, empty owed
    -- lists, and class colours of players in no saved raid.
    local keep = {}
    for _, rec in pairs(DB.history) do
        rec.seen = nil -- attendance before v0.7.0, now rec.att
        for _, it in pairs(rec.items or {}) do
            if it.state == "done" or it.state == "cancelled" then
                it.worn = nil
            end
        end
        for who in pairs(Rules.SeenIn(rec)) do
            keep[who] = true
        end
        keep[rec.host or ""] = true
        for _, e in ipairs(rec.log or {}) do
            keep[e.by], keep[e.name or ""] = true, true
        end
    end
    NS.Catalog.TrimKills(DB.catalog, GetServerTime() - 86400)
    for who, list in pairs(DB.owed) do
        if #list == 0 then
            DB.owed[who] = nil
        end
        keep[who] = true
    end
    for who in pairs(DB.classes) do
        if not keep[who] then
            DB.classes[who] = nil
        end
    end
end)

local wasInGroup = false
local function onRoster()
    NS.RefreshRoster()
    local inGroup = IsInGroup()
    -- Joined a group (or logged in inside one): ask whoever hosts to send
    -- the session. The host answers; nobody else does.
    if inGroup and not wasInGroup and not NS.IsHost() then
        C_Timer.After(3, function()
            NS.RequestSync(0)
        end)
    end
    wasInGroup = inGroup
    if NS.Refresh then
        NS.Refresh()
    end
end
NS.On("PLAYER_ENTERING_WORLD", onRoster)
-- Into a raid instance: a raid named otherwise now knows where it is, and
-- the stars for there go on the wishlist.
NS.On("PLAYER_ENTERING_WORLD", syncSoon)
-- Names hidden during a fight read again after it.
NS.On("ENCOUNTER_END", onRoster)

-- A boss pull, on the host. Reserves close before the first drop can be
-- seen, even when nobody clicked Start raid. Rolls made during the fight
-- may be unreadable (secret chat), so a roll open at the pull is voided
-- after it and everyone rolls again.
local rollingAtPull = {} -- item key -> session id, for rolls open at the pull
NS.On("ENCOUNTER_START", function()
    wipe(rollingAtPull)
    local S = NS.S()
    if not NS.IsHost() or (NS.Demo and NS.Demo.active) then
        return
    end
    for key, item in pairs(S.items) do
        if item.state == "rolling" then
            rollingAtPull[key] = S.id
        end
    end
    if S.phase == "reserve" and raidInstance() then
        NS.Print("A boss was pulled, so the raid has started. Wishlists are closed.")
        NS.Act("PHASE", "live")
    end
end)
NS.On("ENCOUNTER_END", function()
    local S = NS.S()
    for key, id in pairs(rollingAtPull) do
        local item = S and S.id == id and NS.IsHost() and S.items[key]
        if item and item.state == "rolling" then
            NS.Print(
                next(item.rolls) and "A boss was pulled during the roll. It starts over: roll again."
                    or "The fight is over. Rolls count again."
            )
            NS.Act("VOID", key)
        end
    end
    wipe(rollingAtPull)
end)
NS.On("PLAYER_REGEN_ENABLED", onRoster)
-- The roster event fires in bursts while a raid forms or zones in:
-- rebuild once per frame, not once per event.
local rosterPending = false
-- A message from a player who just joined can land before that frame:
-- the receive path calls this first so the roster knows them.
function NS.FlushRoster()
    if rosterPending then
        rosterPending = false
        onRoster()
    end
end
NS.On("GROUP_ROSTER_UPDATE", function()
    if not rosterPending then
        rosterPending = true
        C_Timer.After(0, NS.FlushRoster)
    end
end)
-- Item data arrives in bursts (a catalogue search asks for many items at
-- once): redraw once per burst, not once per item.
local itemInfoPending = false
NS.On("GET_ITEM_INFO_RECEIVED", function(itemID, success)
    if success == false then
        if itemID then
            requested[itemID] = nil -- let the next redraw ask once more
        end
        return -- a failed load brings no new name: redrawing would only ask again
    end
    -- Every item load in the game lands here: redraw only for ones we show.
    local cared = NS.ItemInfoArrived and itemID and NS.ItemInfoArrived(itemID, requested[itemID])
    if (cared or (itemID and requested[itemID])) and not itemInfoPending then
        itemInfoPending = true
        C_Timer.After(0.25, function()
            itemInfoPending = false
            NS.Refresh()
        end)
    end
end)

-- A wishlist by whisper, for raiders without the addon: "!rlc wish <item
-- link or ID>" to the host adds one item ("!rlc reserve" too, as before
-- wishlists), "!rlc clear" empties it. It runs as their own RES request, so
-- the rules are the same; the answer goes back by whisper, at most one per
-- player per 5 s.
local lastWhisperTo = {}
NS.On("CHAT_MSG_WHISPER", function(text, sender, _, _, _, _, _, _, _, _, _, guid)
    if NS.Demo and NS.Demo.active then
        return -- the fake raid: never tell a real player it took their wish
    end
    if not NS.IsHost() or not NS.CanRead(text, sender, guid) or type(text) ~= "string" then
        return
    end
    local cmd, arg = text:match("^!rlc%s*(%a*)%s*(.-)%s*$")
    local who = cmd and NS.Canon(sender)
    -- The GUID, not the name: first names are not unique here, and a
    -- stranger sharing one would otherwise wish as that raider.
    local r = who and NS.roster[who]
    r = r and not r.stale and r or nil
    local unitGUID = r and r.unit and UnitGUID(r.unit)
    if not guid or not NS.CanRead(unitGUID) or unitGUID ~= guid or GetTime() - (lastWhisperTo[who] or -60) < 5 then
        return -- not a command, or not from someone in the group
    end
    lastWhisperTo[who] = GetTime()
    local reply
    local id = NS.ItemIDFrom(arg)
    cmd = cmd:lower()
    local S = NS.S()
    local list = Rules.WishList(S, who)
    if (cmd == "wish" or cmd == "reserve") and id and Rules.Wished(S, who, id) then
        reply = NS.LinkOf("item:" .. id) .. " is already on your wishlist."
    elseif (cmd == "wish" or cmd == "reserve") and id then
        list[#list + 1] = id
        local ok, note = NS.HandleRequest(who, { "RES", table.concat(list, ",") }, true)
        reply = ok and ("Added %s to your wishlist (%d of %d)."):format(NS.LinkOf("item:" .. id), #list, Rules.MAX_WISH)
            or note
    elseif cmd == "clear" then
        local ok, note = NS.HandleRequest(who, { "RES", "" }, true)
        reply = ok and "Your wishlist is empty now." or note
    end
    reply = reply
        or ("Wishlist: !rlc wish <shift-click the item, or its item ID>, up to %d items. !rlc clear empties it."):format(
            Rules.MAX_WISH
        )
    if not C_ChatInfo.InChatMessagingLockdown() then
        C_ChatInfo.SendChatMessage(reply, "WHISPER", nil, sender)
    end
    -- The whisper can be blocked without a word; the host sees the answer
    -- here either way and can pass it on.
    NS.Print("Answer to %s: %s", NS.ColorName(who), reply)
end)

-- ---- slash -------------------------------------------------------------------

SLASH_RAIDLOOTCONTROLLER1 = "/rlc"
SLASH_RAIDLOOTCONTROLLER2 = "/raidloot"
-- Your role in the current raid, for the Commands page and /rlc help.
function NS.RoleName()
    if NS.IsHost() then
        return "Raid host"
    elseif NS.IsOfficer() then
        return "Officer"
    end
    return "Raider"
end

-- Every /rlc command, in the order the Commands page lists them. One table
-- drives the slash handler, /rlc help and the tab's Run buttons.
--   args: the command needs more typed (the tab's How prints what to type)
--   alias: an older name that still works when typed
--   state(): true/false for a toggle, shown as on/off
--   when(S): shown only when it can do something for you right now. The
--   host still re-checks every request, so this only tidies the list.
NS.Commands = {
    {
        section = "Everyone",
        cmd = "wish",
        alias = "reserve",
        args = "<item or ID>",
        text = "Put an item on your wishlist (up to 5) before the raid starts",
        when = function(S)
            return NS.WishesOpen(S)
        end,
        fn = function(rest)
            local id = NS.ItemIDFrom(rest)
            if id then
                NS.AddWish(id)
            else
                NS.Print("Usage: /rlc wish <shift-click an item, or its item ID>")
            end
        end,
    },
    {
        section = "Everyone",
        cmd = "sync",
        text = "Fetch the raid from the raid host",
        when = function()
            return IsInGroup() and not NS.IsHost()
        end,
        fn = function()
            if NS.RequestSync() then
                NS.Print("Asked the raid host to send the raid again.")
            else
                NS.Print("Already asked the raid host in the last 30 seconds.")
            end
        end,
    },
    {
        section = "Everyone",
        cmd = "tooltip",
        text = "Show or hide the RaidLoot lines on item tooltips",
        state = function()
            return NS.DB.tooltip ~= false
        end,
        fn = function()
            NS.DB.tooltip = NS.DB.tooltip == false
            NS.Print("RaidLoot lines on item tooltips %s.", NS.DB.tooltip and "on" or "off")
        end,
    },
    {
        section = "Everyone",
        cmd = "wishsound",
        text = "Sound when an item on your wishlist drops",
        state = function()
            return NS.DB.wishSound ~= false
        end,
        fn = function()
            NS.DB.wishSound = NS.DB.wishSound == false
            NS.Print("Wishlist sound %s.", NS.DB.wishSound and "on" or "off")
        end,
    },
    {
        section = "Everyone",
        cmd = "card",
        text = "Show or hide the roll card that pops up when an item goes up",
        state = function()
            return NS.DB.rollCard ~= false
        end,
        fn = function()
            NS.DB.rollCard = NS.DB.rollCard == false
            NS.Print("Roll card %s.", NS.DB.rollCard and "on" or "off")
            NS.Refresh()
        end,
    },
    {
        section = "Everyone",
        cmd = "opacity",
        args = "<20-100>",
        text = "How see-through the window background is (also the slider at its bottom)",
        fn = function(rest)
            local v = tonumber(rest)
            if v and v >= 20 and v <= 100 then
                NS.SetOpacity(math.floor(v))
                NS.Print("Window opacity %d%%.", math.floor(v))
            else
                NS.Print("Usage: /rlc opacity <20-100>")
            end
        end,
    },
    {
        section = "Everyone",
        cmd = "minimap",
        text = "Hide or show the minimap button",
        state = function()
            return NS.DB.minimapButton ~= false
        end,
        fn = function()
            NS.SetMinimapButton(NS.DB.minimapButton == false)
            NS.Print("Minimap button %s.", NS.DB.minimapButton == false and "hidden" or "shown")
        end,
    },
    {
        section = "Everyone",
        cmd = "versions",
        text = "See who in your group and guild has the addon",
        fn = function()
            NS.ShowPage("versions")
        end,
    },
    {
        section = "Everyone",
        cmd = "demo",
        text = "Look around a made-up raid (nothing is sent or saved)",
        state = function()
            return NS.Demo ~= nil and NS.Demo.active == true
        end,
        fn = function()
            NS.Demo.Toggle()
        end,
    },
    {
        section = "Everyone",
        cmd = "groupdemo",
        text = "Run the made-up raid for your whole group, to learn it together (group leader)",
        when = function()
            return IsInGroup() and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player"))
        end,
        fn = function()
            NS.Demo.StartGroup()
        end,
    },
    {
        section = "Officers",
        cmd = "add",
        args = "<item>",
        text = "Put an item up for rolls",
        when = function(S)
            return S ~= nil and S.phase ~= "ended" and NS.IsOfficer()
        end,
        fn = function(rest)
            local s = NS.ItemStringOf(rest)
            if s then
                NS.Loot.WarnAdd(s)
                NS.Act("ADD", s)
            else
                NS.Print("Usage: /rlc add <shift-click an item>")
            end
        end,
    },
    {
        section = "Officers",
        cmd = "bench",
        args = "<First Surname>",
        text = "Put a player who is not in the group on the bench (counts as there)",
        when = function(S)
            return S ~= nil and S.phase ~= "ended" and NS.IsOfficer()
        end,
        fn = function(rest)
            NS.BenchByName(rest)
        end,
    },
    {
        section = "Officers",
        cmd = "timer",
        args = "<seconds>",
        text = "Seconds to say I want this, and then to roll (15 to 60)",
        when = function(S)
            return S ~= nil and S.phase ~= "ended" and NS.IsOfficer()
        end,
        fn = function(rest)
            local secs = tonumber(rest)
            if secs then
                NS.Act("TIMER", secs)
            else
                NS.Print("Roll timer: %d seconds. Usage: /rlc timer <15-60>", NS.Rules.RollWait(NS.S()))
            end
        end,
    },
    {
        section = "Raid host",
        cmd = "announce",
        text = "Raid chat announcements on or off",
        state = function()
            return NS.DB.announce == true
        end,
        when = function()
            return NS.IsHost()
        end,
        fn = function()
            NS.DB.announce = not NS.DB.announce
            NS.Print("Raid chat announcements %s.", NS.DB.announce and "on" or "off")
            NS.Refresh()
        end,
    },
    {
        section = "Raid host",
        cmd = "owed",
        text = "Clear the list of items still to trade",
        when = function()
            return next(NS.DB.owed) ~= nil
        end,
        fn = function()
            wipe(NS.DB.owed)
            NS.Print("Cleared the list of items still to trade.")
            NS.Loot.OwedChanged()
        end,
    },
    {
        section = "Troubleshooting",
        cmd = "report",
        text = "Make a bug report to copy and paste",
        fn = function()
            NS.ShowCopy("Bug report", NS.BugReport())
        end,
    },
    {
        section = "Troubleshooting",
        cmd = "debug",
        text = "Debug output in chat on or off",
        state = function()
            return NS.debug == true
        end,
        fn = function()
            NS.debug = not NS.debug or nil
            NS.Print("Debug output %s.", NS.debug and "on" or "off")
        end,
    },
}

function NS.CommandAvailable(c)
    return c.when == nil or c.when(NS.S()) == true
end

SlashCmdList.RAIDLOOTCONTROLLER = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "" then
        NS.Toggle()
        return
    end
    -- Typed commands always run: the host decides what a request may do.
    for _, c in ipairs(NS.Commands) do
        if c.cmd == cmd or c.alias == cmd then
            c.fn(rest)
            return
        end
    end
    NS.Print("/rlc - open the window (you are: %s)", NS.RoleName())
    for _, c in ipairs(NS.Commands) do
        if NS.CommandAvailable(c) then
            NS.Print("/rlc %s%s - %s", c.cmd, c.args and (" " .. c.args) or "", c.text)
        end
    end
    NS.Print("Commands, on the Help tab, has a Run button for each.")
end

function RaidLootController_OnAddonCompartmentClick()
    NS.Toggle()
end

-- Key binding (Bindings.xml): Options > Keybindings > AddOns.
BINDING_HEADER_RAIDLOOTCONTROLLER = "Raid Loot Controller"
BINDING_NAME_RAIDLOOTCONTROLLER_TOGGLE = "Open or close the window"
function RaidLootController_Toggle()
    NS.Toggle()
end
