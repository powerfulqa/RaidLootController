# In-game probes (checklist items 22, 24 and 39)

Paste each line into chat (or queue it through Mechanic's `lua-queue`, minus
the `/run`). All names are checked against Forever's API docs
(`Blizzard_APIDocumentationGenerated`, build 1.60.1). Write the result and the
date into the CLAUDE.md item it belongs to (22, 24 or 39).

## (a) Cross-realm identity

In a raid with someone from another underlying realm:

```
/run for i=1,GetNumGroupMembers() do local u="raid"..i print(u, UnitName(u), UnitFullName(u), UnitIsSameServer(u)) end print("me", UnitFullName("player"), GetNormalizedRealmName(), RegionalUniqueNamesEnabled())
```

- Every `UnitFullName` realm is nil or equals yours: one spelling, nothing to do.
- Some realms differ (or `UnitIsSameServer` is false): host and raider can
  spell that player differently. If `RegionalUniqueNamesEnabled()` is true,
  drop the realm from `NS.Canon`.

`GetRealmName()` may be a server label, not a realm, and a sender can
arrive as "First-Surname" (`NS.Canon` maps that spelling from the release
after v0.9.6). Check the label against what groupmates' `UnitFullName`
returns:

```
/run print("label", GetRealmName(), GetNormalizedRealmName(), "me", UnitFullName("player"))
```

- If the label never matches anyone's `UnitFullName` realm and every full
  name is unique, drop the realm from the canonical name.

## (b) SendChatMessage outside a click

In a party or raid, from a timer (no hardware event):

```
/run local f=CreateFrame("Frame") f:RegisterEvent("ADDON_ACTION_BLOCKED") f:RegisterEvent("ADDON_ACTION_FORBIDDEN") f:SetScript("OnEvent",function(_,e,...) print(e,...) end) C_Timer.After(1,function() C_ChatInfo.SendChatMessage("rlc probe", IsInRaid() and "RAID" or "PARTY") C_ChatInfo.SendChatMessage("rlc probe","WHISPER",nil,UnitName("player")) end)
```

- Both lines show in chat, no event printed: announces and `!rlc` replies work.
- An `ADDON_ACTION_BLOCKED` / `_FORBIDDEN` line (or nothing in chat): the
  channel needs a click. Announces must stay in the addon's own chat lines.

## (c) GiveMasterLoot from a timer

As master looter, with a boss loot window open (slot 1 holds an item):

```
/run C_Timer.After(1,function() local ok,err=pcall(GiveMasterLoot,1,1) print("give",ok,err,GetMasterLootCandidate(1,1)) end)
```

- `give true` and the item goes to candidate 1: timed gives are fine.
- `give false` or `ADDON_ACTION_BLOCKED` (run the (b) frame first): the give
  must come from a click.

## (d) Addon messages across realms

Both players register and listen; then one sends:

```
/run C_ChatInfo.RegisterAddonMessagePrefix("RLCP") local f=CreateFrame("Frame") f:RegisterEvent("CHAT_MSG_ADDON") f:SetScript("OnEvent",function(_,_,p,m,c,s) if p=="RLCP" then print(p,m,c,s) end end)
/run print(C_ChatInfo.SendAddonMessage("RLCP","hello",IsInRaid() and "RAID" or "PARTY"))
```

- The other-realm player prints `RLCP hello RAID <sender>`: messages cross.
  Note how `<sender>` is spelled (with or without a realm); it answers (a) too.
- The sender prints `0` (Success) but nothing arrives: RAID does not cross
  realms; the session cannot reach that player.

## 24 (a) UnitIsConnected for raid units

In a raid with one member logged out (and, if you can, during a boss fight):

```
/run for i=1,GetNumGroupMembers() do local u="raid"..i local c=UnitIsConnected(u) print(u, UnitName(u), canaccessvalue(c) and tostring(c) or "SECRET") end
```

- `true` for online members, `false` for the offline one: attendance works.
- `SECRET` (in or out of a fight): nobody earns attendance while it is
  secret. `markAttendance` must fall back to roster presence.

## 24 (b) Attendance ticker

As raid host, with the raid live, read it, wait 3 minutes, read again:

```
/run local S=RaidLootControllerDB and RaidLootControllerDB.session local n=0 for _ in pairs(S and S.att or {}) do n=n+1 end print("span", S and S.attSpan, "inst", S and S.inst, "names", n)
```

The live session is `RaidLootControllerDB.session`. After
the raid, the same fields are on its `RaidLootControllerDB.history` record.

- `attSpan` grows by about 60 a minute, each present raider's `att` the same,
  and `inst` is the raid's instance ID: the ticker works.
- `attSpan` stops after a loading screen of over 90 s, then grows again:
  expected (the gap counts as not seen).

## 24 (c) ENCOUNTER_START on raid bosses

Register before the pull, read the lines after the kill or wipe:

```
/run local f=CreateFrame("Frame") f:RegisterEvent("ENCOUNTER_START") f:RegisterEvent("ENCOUNTER_END") f:SetScript("OnEvent",function(_,e,...) print(e,...) end)
```

- `ENCOUNTER_START <id> <name> <difficulty> <size>` at the pull and
  `ENCOUNTER_END ... 1` (or 0) after it: auto start and roll void work.
  Also check the addon's own lines: "A boss was pulled, so the raid has
  started" (raid still in reserves) and "Everyone rolls again" (a roll open
  at the pull).
- Nothing printed: Forever raid bosses do not fire it. Reserves then close
  only at Start raid or the first Add.

## 24 (d) Loot slot data inside the GiveMasterLoot hook

As master looter, with a boss loot window open, then give slot 1 from
Blizzard's own menu:

```
/run hooksecurefunc("GiveMasterLoot",function(s,i) print("hook",s,i,GetLootSourceInfo(s),GetLootSlotLink(s),GetMasterLootCandidate(s,i)) end)
```

- `hook <slot> <index> <source guid> <link> <name>`: the hook sees the slot
  before it empties; a give to someone other than the winner is logged.
- The source or link is nil: the slot is already cleared. `sessionItemAt`
  must remember the slot's source and link at `LOOT_OPENED`.

## 24 (e) Same instance

In a raid, with one member outside the instance (in a city) and one inside:

```
/run for i=1,GetNumGroupMembers() do local u="raid"..i local r=UnitInRange(u) print(u, UnitName(u), canaccessvalue(r) and tostring(r) or "SECRET", C_Map.GetBestMapForUnit(u), UnitIsVisible(u), UnitPosition(u)) end
```

- One of the values differs between the two and is readable: attendance can
  require the host's instance. Note which.
- All nil, equal or `SECRET`: the instance cannot be checked; keep the
  `ponytail` note in `RLC_Core.lua` and the A2 gap open.

## 24 (f) Installers

Windows (a machine that never ran it, Windows PowerShell 5.1, not 7):

1. Download `Install-RaidLootController.bat` from the latest release in Edge.
2. Note the browser warning and the "Open File - Security Warning" (Run). Measured on a VM 2026-10-28; check a real browser download too.
3. It should print the Forever folder found (from the registry or the usual
   paths), the version, and "Installed". Run it again: "Updated", and
   `WTF` is unchanged.
4. Run it with the game closed and with the game open (then `/reload`).

macOS:

1. Download `install-raidlootcontroller.command` in Safari.
2. Double-click it: note the Gatekeeper message. Then run
   `bash ~/Downloads/install-raidlootcontroller.command` in Terminal.
3. It should find `/Applications/World of Warcraft/_forever_` and print
   "Installed".

## 24 (g) Use:, hit and crit on real tooltips

Hover or link an item with an `Equip:` hit or crit line, and a `Use:`
trinket, then:

```
/run for _,l in ipairs(C_TooltipInfo.GetHyperlink(select(2,C_Item.GetItemInfo(19406)) or "item:19406").lines) do print(l.leftText) end for k in pairs(C_Item.GetItemStats("item:19406") or {}) do print(k) end
```

(19406 is Drake Fang Talisman; swap in any id.) Then add the item with
`/rlc add` and read its Best for line.

- The lines start `Equip:` / `Use:` in English and the phrases ("chance to
  hit", "critical strike", "attack power") appear: the classifier reads them.
- Other wording, or stat keys such as `ITEM_MOD_HIT_RATING_SHORT` with no
  melee or spell part: add them to `LINE_PHRASES` / `STAT_KEYS` in
  `RLC_Specs.lua`.

## 44 History export and import

Open Import raids... first (History tab). From the 2026-12-19 review.

1. Date round trip. Expect a number, `2026-12-12 20:00`, then `2026-03-03`
   (31 Feb rolls over; the import refuses it by the round trip):
   `/run local t=time({year=2026,month=12,day=12,hour=20,min=0}) print(t,date("%Y-%m-%d %H:%M",t),date("%Y-%m-%d",time({year=2026,month=2,day=31,hour=20})))`
2. Box limits. Expect `0, 0`:
   `/dump RaidLootControllerImport.box:GetMaxLetters(),RaidLootControllerImport.box:GetMaxBytes()`
3. Paste 3 rows of 4 cells from Google Sheets into the box, then run this.
   Expect `tab 9` and `LF` 2 or 3 (if tabs are lost, the import says the
   columns are missing: download the sheet as CSV instead):
   `/run local t=RaidLootControllerImport.box:GetText() print(#t,"tab",select(2,t:gsub("\t","")),"LF",select(2,t:gsub("\n","")),"CR",select(2,t:gsub("\r","")))`
4. Cost of a big text, in ms (`SetText` stands in for a paste):
   `/run local b=RaidLootControllerImport.box local s=debugprofilestop() b:SetText(("2026-12-12\tMolten Core\tAbc Def\tpresent\n"):rep(600)) print(#b:GetText(),debugprofilestop()-s)`
5. Run this, then click Import. The Yes/No box must show over the window.
   Click No:
   `/run RaidLootControllerImport.box:SetText("Date,Raid,Player\n2026-12-12,Test,"..table.concat({UnitName("player")}," "))`

## Performance

Checklist item 39. `C_AddOnProfiler` and `Enum.AddOnProfilerMetric` are in
Forever's API docs (checked 2026-12-05). Times are ms per frame.
Since 2026-12-21 `/rlc report` prints these on its "Performance:" line, so
a tester's report already holds them.

This addon's cost (`EncounterAverageTime` is the average over the last boss fight):

```
/run local M,n=Enum.AddOnProfilerMetric,"RaidLootController" for _,k in ipairs({"RecentAverageTime","SessionAverageTime","EncounterAverageTime","PeakTime","CountTimeOver5Ms"}) do print(k,C_AddOnProfiler.GetAddOnMetric(n,M[k])) end
```

All addons against the game:

```
/run local M=Enum.AddOnProfilerMetric.RecentAverageTime print("addons",C_AddOnProfiler.GetOverallMetric(M),"game",C_AddOnProfiler.GetApplicationMetric(M))
```

Memory, run twice a minute apart (KB; a number that keeps climbing is garbage made all the time):

```
/run UpdateAddOnMemoryUsage() print(format("RLC %.0f KB",GetAddOnMemoryUsage("RaidLootController")))
```

When to run: idle in a city, with the roll card counting down, with bags
open and an owed item in them, and right after a raid boss with a loot
window. Write the numbers into item 39.

## Packed snapshot

Checklist item 50. The client's zlib round trip (prints `true` and the
size packed):

```
/run local C,Z=C_EncodingUtil,Enum.CompressionMethod.Zlib local s=string.rep("NEW\tAnn Stub-1\tAnn Stub^",40) local p=C.CompressString(s,Z) print(C.DecompressString(p,Z)==s,#s,#p)
```

In a raid, after one player `/reload`s, that player's `/rlc report` Dropped
line should show neither "snapshot unreadable" nor a climbing "behind the
host" count.
