# Agent entry point

Raid Loot Controller: a no-DKP raid loot addon for **WoW: Forever**
(interface 16001). Forever is the Mainline 12.1.x client wearing a Classic
version number: use the `C_*` API surface, never Classic globals.

**Status: v0.13.0, still mostly unmeasured in game.** Most of what sits below the
rules layer is unmeasured on the live client. Treat the in-game checklist at
the end as open until someone ticks it off in a real group.

## Code map

| File | Owns |
|---|---|
| `RLC_Kit.lua` | Serv's shared kit, byte-identical to WoWClearance's `WoWClearance_Kit.lua`: palette, chat printer, `CanRead`, Help `Highlight`, glow, resize grip, copy window, minimap button and tooltip. Edit it here only, then `tools/sync-kit.sh` copies it across (`--check` compares). Loads first. |
| `RLC_Rules.lua` | The loot rules and session model. Pure Lua, no WoW API. `Apply` (primitive ops), `Intent` (requests -> ops, host only), `Snapshot`, wire codec, roll-line parser, and a saved raid in and out (`HistoryText` for Discord, `HistoryCSV`, `ImportCSV` with `discordRows` for raid posts pasted from Discord, `ImportName`, `NameIndex`). `Rules.Cut` is the one way to shorten text (never splits a UTF-8 letter). Wishlists: `S.wishes` (name -> item IDs, up to `Rules.MAX_WISH`), `Rules.WishList`, `Rules.Digest` (the host's `BEAT` check), and `ASKWISH`, the officer's ask (spaced by `Rules.WISH_ASK_GAP`). |
| `RLC_Core.lua` | Saved data, names, roster, `NS.ApplyOps` / `NS.HandleRequest` / `NS.Act`, events, slash commands. Also who has the addon (`NS.versions`, the `CV` ping: `NS.AskVersions`, `NS.OnVersion`), the shared wins index (`NS.Wins`, from `Rules.Wins`), the per-character wishlist (`NS.Wish`), the raid's list for us (`NS.SyncWishes`, from `Catalog.RaidWishes`), `NS.FullView` (which tabs a player sees) and `NS.IsOnline`. |
| `RLC_Net.lua` | Addon-message queue (prefix `RLC2`, `RLC1` before v0.13.0; `RLCD` in a group demo), throttle, chat lockdown wait, trust checks on receive. A snapshot goes packed (`C_EncodingUtil` zlib, `Rules.Pieces` / `Rules.AddPiece`: about 5x fewer messages), plain ops without the client's compression. |
| `RLC_Loot.lua` | Roll lines from `CHAT_MSG_SYSTEM`, loot window, master loot, trade delivery, tooltip class line, the "RaidLoot:" tooltip lines and the green marks on owed items in bags. |
| `AGENTS.md` | Licence notes for AI coding tools, shipped in the release zip so a tool reading an installed copy sees them. Must stay in step with `LICENSE`. |
| `Bindings.xml` | The open/close key binding (labels and `RaidLootController_Toggle` in `RLC_Core.lua`). Shipped in the release zip. |
| `RLC_Catalog.lua` | Loot catalogue by instance and boss. Pure data functions on top (`Record`, `CountKill`, `Digest`, `InstanceOps`, `ApplyOp`, `InstanceOf`: a raid name in a sheet to its instance), `Catalog.LIST` (the loot of The Barrow Deeps, Hyjal Summit and Upper Blackrock Spire by encounter ID, read 2026-12-20 from Wowhead's Forever pages and checked against the client's hotfix cache `Cache/ADB/enUS/DBCache.bin`) with `Seed` (files it as `n = 0` records at login and after Forget heard: never sent, never claimed in an ask digest), event glue and guild/group sync (prefix `RLCC`) below. |
| `RLC_Specs.lua` | Which specs an item suits (armor, weapon and stat-group rules; pure `SuitedSpecs`, tested) and the player's own spec from talents (`C_Traits`, tab with the most points) or picked by hand. Own rules, not stat weights: weights cannot tell a hunter from a rogue. `Specs.Explain` puts the same per-spec check (`judge`) in words for the Why can't I? window (`UI.WhyText` in `RLC_UI.lua`, the fifth click in a row). |
| `RLC_Help.lua` | The Help tab: Q&A entries in collapsible sections with search (the WoWClearance help pattern). A page like the others (`NS.UI.page`, `UI.refresh.help`). Update it with any player-facing change. |
| `RLC_Demo.lua` | `/rlc demo`: swaps `NS.DB` for an in-memory fake raid, history and catalogue; `RLC_Net` sends nothing while it is on. `/rlc groupdemo` (leader or assistant): the same raid for the group. `Demo.group` names its host; joiners swap in the fake history and catalogue and get the raid as a snapshot, all on prefix `RLCD`. No master loot or trade fill in any demo. `tests/test_demo.lua` builds it; `tests/test_load.lua` runs a group demo from both sides. |
| `RLC_Daylight.lua` | DaylightUI look, through its public API only (`DaylightUI/API.md` in the game's AddOns folder; `API.major == 1`). Loads last and returns at once without DaylightUI. Skins the window, flyout, copy window and Yes/No box, and Import raids and the Ask for wishlists popup through `UI.dressWindow`, which their builders call (`Kit.Window`, `Kit.Auto` after each `NS.Refresh`), leaves `UI.nextBox` its own border, and adds `/rlc daylight` to `NS.Commands` (`RaidLootControllerDB.daylightLook`, on unless false). |
| `RLC_UI.lua` | The window (resizable, size saved in `RaidLootControllerDB.window`), the shared widgets (`NS.UI`: `Text`, `Button`, `List`, `InputBox`, `ItemTooltip`, `page`, `itemKey`), the redraw dispatch (`UI.refresh[tab](S)`, for every tab including Loot, Raid and Help), the Loot page, the next-step glow that ties Loot and Raid together (`UI.STEP_BUTTON`; the Raid page adds its buttons), the copy window (`NS.ShowCopy`), the spec menus, the minimap button and the tab views (`NS.FullView`; More / Less saves `showAll`). |
| `RLC_UI_Raid.lua`, `RLC_UI_History.lua`, `RLC_UI_Stats.lua`, `RLC_UI_Catalog.lua`, `RLC_UI_Versions.lua`, `RLC_UI_Commands.lua` | One page each, loaded after `RLC_UI.lua`. Each builds its page from `NS.UI` and sets `UI.refresh[page key]` to its redraw. A new tab is a new file like these (plus its line in the `.toc` and in `TABS`). Versions and Commands have no tab: `PARENT_TAB` in `RLC_UI.lua` lights Raid / Help for them, and buttons on those pages open them. The Commands page renders `NS.Commands` (in `RLC_Core.lua`, the single list behind `/rlc`, `/rlc help` and the Run buttons; `when(S)` filters by role). Add a slash command there, never as a new `if` in the handler. `RLC_UI_Raid.lua` also holds the wishlist box, Pick... and the Ask for wishlists popup (`NS.OnWishAsk`); `RLC_UI_Catalog.lua` search uses `Catalog.FindItems` (name or ID). |
| `RLC_UI_Card.lua` | The roll card: a small movable window that pops up when an item goes up (window closed too) and stays 8 s after the win. Item, a timer bar for `Rules.INTEREST_MIN` / `ROLL_MIN` (from `UI.upFor`), a summary line, the players best roll first with roll bars, the winner lit, I want this and Roll. `RLC_UI.lua`'s `refreshNow` calls `UI.card(S)` before its hidden-window return. `/rlc card` (`DB.rollCard`) turns it off. |
| `tools/install/` | One-click installers, release assets: `Install-RaidLootController.bat` (cmd stub; the release build appends `Install-RaidLootController.ps1` below a `#RLCPAYLOAD#` marker, CRLF) and `install-raidlootcontroller.command` (Mac/Linux bash). Both find the Forever folder (`.flavor.info` = `wowf`, else `_forever_`, else `_classic_beta_`), download the latest zip, replace `Interface/AddOns/RaidLootController`, never touch `WTF`. Built and attached by `release.yml`. |

Data flow: a button calls `NS.Act(req)`. On the host that runs
`Rules.Intent`, applies the ops, and queues them to the group. On anyone
else it queues `?REQ` to the group, and the host runs it. Clients apply ops
only from the session host (and `NEW` only from a leader or assistant).

## Rules for working here

- Before adding a feature or a UI element, read `docs/DESIGN.md`: the one
  sentence, what the addon refuses to do, the UI and performance rules, and
  the hard code rules (no writes to Blizzard frames, `IsForbidden()` first).
  An idea that only an AI suggested is not a reason to build it.
- Lazy senior dev: reuse what is here, then Lua 5.1 stdlib, then the client
  API. No libraries are embedded and none should be added.
- **New rule behaviour lands with a fixture in `tests/test_rules.lua`.**
  Mutate the source to prove a new check can fail.
- For WoW API, event, widget or template questions, audits and new features,
  use the `wow-addon-architect` agent (`.claude/agents/`). It checks Context7
  first (`/alejandrotrevi/warcraft-wiki-md`, `/gethe/wow-ui-source`).
- WoW tooling this project expects (see "Dev tooling" at the end). At the start
  of WoW work, check it is in place and offer to set up whatever is missing.
- Check every new API call, event name and template against Forever before
  using it (`wow` MCP, `flavor: "forever"`; the captured surface is
  `~/Projects/forever-addon-kit/data/forever_api.json`). luacheck cannot see
  event names, widget methods or template names, and on this client a bad
  event name throws and aborts the rest of the file.
- Read the porting lessons in WoWClearance's `docs/PORT_STATUS.md` (sister Forever
  addon, private repo `powerfulqa/WoWClearance`; `gh api` reads it) before
  assuming anything about this client. Its UI patterns (Help panel, Commands
  Run buttons) are the house style here.
- **Forever has character surnames.** The game spells a player as "Serv"
  (UnitName, with the surname as its SECOND return where retail puts the
  realm) and as "Serv Aszune" (roll lines, likely other chat). Never
  compare raw names: run every name read from the game through
  `NS.Canon`, and name units with `NS.UnitIdentity`. Measured 2026-10-09.
- **A player is "First Surname", with no realm** (since v0.13.0; `NS.Full`).
  The game has given no realm name since 2026-11-20, and copies that each
  stamped players with their own saved realm (or none, "Name-") refused one
  another's raids (a tester's "bad NEW", 2026-12-20). `NS.DropRealms` migrates
  a save once (`DB.noRealms`). Never build a name with a realm again.
- Wire input is untrusted: validate in `Rules.Apply` / `Rules.Intent`, never
  in the UI.
- Player-facing text is short and plain. No em dashes (U+2014) anywhere.
- Before committing: every `tests/test_*.lua` (`for t in tests/test_*.lua; do lua5.1 $t; done`; CI does the same; plain `lua` may be 5.5, which refuses the raid sim),
  including `tests/test_raid_sim.lua` (a raid night with chaotic players, plus 8 weeks of fairness numbers),
  `luacheck *.lua tests/*.lua` (0 warnings), `stylua --check *.lua tests/*.lua`.
  Also `for f in RLC_*.lua; do luac5.1 -p $f; done`: `tests/test_load.lua` loads every file the `.toc` lists
  with the game stubbed and draws every tab, but only the compiler sees the 200-locals-per-chunk limit (`RLC_UI.lua` holds
  137 after the Raid page moved to `RLC_UI_Raid.lua` on 2026-12-06; luac5.1 -p is the check).
- Three addon-message prefixes: `RLC2` (live session; `RLC1` until names lost their realm), `RLCC` (catalogue),
  so a catalogue upload never takes the send budget live rolls need, and
  `RLCD` (group demo), so a demo never reaches a real raid or a copy older
  than it. The client gives each prefix its own allowance (10 at once, then
  1 per second, read 2026-12-19 from warcraft.wiki.gg via Context7).

## Not measured yet (in-game checklist)

1. Addon messages reach the raid on `RAID` / `PARTY` / `INSTANCE_CHAT`, and
   `SendAddonMessage` result codes behave as handled in `RLC_Net.lua`.
2. `CHAT_MSG_SYSTEM` roll lines are readable (not secret) in a raid
   instance, and `RANDOM_ROLL_RESULT` parses on this client.
   *Measured 2026-10-09 (Mechanic probe, solo):* `RANDOM_ROLL_RESULT` is
   `%s rolls %d (%d-%d)`. Readability inside a raid instance is still open.
   *Since 2026-12-06:* the host's `/rlc report` lists the last 30 roll-like
   system lines (read / outside group / no match / secret xN, with "(fight)"),
   saved in `RaidLootControllerDB.rollLog`. One raid night's report answers
   this item and item 13.
   *Seen 2026-12-21 in the host's `/rlc report`:* three roll lines on
   2026-12-10 19:51 logged "(fight) secret x3": roll lines are secret
   during a boss fight, as the fight-aware Roll (item 47) assumes. Outside a
   fight in a raid instance is still open.
3. Master loot is offered by the server: `GetMasterLootCandidate` /
   `GiveMasterLoot` work. If not, the trade path is the only delivery.
   *Read 2026-12-09 (players on the Forever forum, 2026-12-01, no Blizzard
   reply: us.forums.blizzard.com/en/wow/t/2434268):* Master Looter is in use
   and gives by hand. Forever's loot window also has a release-to-roll
   option that gives the item to the highest need/greed roll by itself,
   reportedly buggy (roll timer). It bypasses our rules: the master looter
   must not use it on an item the addon runs. `/loot` shows loot history.
   *Read from source 2026-12-09 (build 1.60.1.71346, unchanged since 70291):*
   the master loot menu (`GroupLootFrame.lua`) has Assign Loot (ends in
   `GiveMasterLoot`, which our hook sees) and Request Roll
   (`DoMasterLootRoll(slot)`, the need/greed roll above). The server decides
   which methods are offered: `C_PartyInfo.IsLootMethodAvailable(2)` /
   `GetAvailableLootMethods()` answer item 3 before anyone sets the method.
4. Trade auto-fill: `UnitFullName("npc")` names the trade partner, and
   `ClickTradeButton` after `PickupContainerItem` places the item.
5. `ChatFrameUtil.InsertLink` fires on shift-click while the reserve box has
   focus.
   *Read from source 2026-10-26:* a bag shift-click runs
   `ContainerFrameItemButtonMixin:OnModifiedClick` -> `HandleModifiedItemClick`
   -> `ChatFrameUtil.InsertLink`, looked up at call time, so the hook sees it.
   `ChatEdit_InsertLink` is a separate copy, so hooking both is right. In game
   still open.
6. `C_TooltipInfo.GetHyperlink` lines carry the "Classes:" line as
   `leftText`.
   *Measured 2026-10-09:* tooltip lines come back as `leftText`, and
   `ITEM_CLASSES_ALLOWED` is `Classes: %s`. No class-restricted item was cached
   (T1/T2 ids "exist" but the server sent no data), so the line itself is still open.
7. Saved data survives a cold restart (it did for WoWClearance on build
   1.60.1.70245).
   **Measured 2026-10-09:** a session saved at 00:52 was intact after a game
   restart the next evening.
8. `ENCOUNTER_END` name and `GetInstanceInfo()` instanceID (8th return) are
   readable after a kill, and boss loot is attributed within the 5-minute
   window. `ENCOUNTER_LOOT_RECEIVED` fires (or not) under master loot.
   *Read from source 2026-10-26:* `ENCOUNTER_END` success is a number (not a
   bool), `ENCOUNTER_LOOT_RECEIVED` carries itemLink 3rd, and instanceID is
   `GetInstanceInfo()`'s 8th return. Readability after a kill is still open.
   *Since 2026-12-09:* `BOSS_KILL` (encounterID, encounterName) also counts
   a catalogue kill; the same boss within 60 s is one kill. Measure which of
   the two fires on Forever.
9. `GUILD` addon messages reach guildmates who were not in the raid, and the
   catalogue answer election keeps it to one responder per instance.
10. Spec detection: `C_SpecializationInfo.GetCombatConfigIDForSpecGroup` ->
    `C_Traits` group currency gives points per talent tab, and the tab order
    matches `Specs.LIST` `tree` indexes for every class.
    *Measured 2026-10-09, rogue only:* the chain works. `GetGroupCurrencyInfo`
    lists only tabs with points spent (empty with 0 spent); 1 point in Combat
    came back on the 2nd display group, matching `tree = 2`. The trait data is
    not ready at addon load; read it later. Other classes still open.
11. `C_Item.GetItemStats` key names (`ITEM_MOD_*_SHORT`) and the English
    "Equip:" phrases cover spell damage, healing and defense on Forever's
    Classic-era items.
    *Measured 2026-10-09:* keys are `ITEM_MOD_STRENGTH/AGILITY/STAMINA/SPIRIT_SHORT`,
    `ITEM_MOD_DAMAGE_PER_SECOND_SHORT`, armor as `RESISTANCE0_NAME`. Spell
    damage, healing and defense are still open.
12. ~~Master loot API present~~ **Measured 2026-10-09:** `/dump GetMasterLootCandidate,
    GiveMasterLoot, C_PartyInfo.GetLootMethod` returned three functions. Item 3
    (the server actually offering master loot in a raid) is still open.
13. A /roll by a player outside the group, standing near the host, does or
    does not reach the host's `CHAT_MSG_SYSTEM` (the host ignores it either way).
14. The glow (`AddGlow` in `RLC_UI.lua`) shows and pulses on the I want this,
    Roll and minimap buttons, and stops after the click.
15. Upgrade info: `Loot.WornFor` finds the worn item for each slot (ranged,
    wand, relic assume slot 18), `C_Item.GetItemStatDelta` returns readable
    deltas for Classic-era items, and Shift on a Loot tab item shows the
    game's compare tooltip.
    *Read from source 2026-10-26:* `INVSLOT_RANGED` is 18. The rest is open.
16. Commands tab: Run buttons fire, How prints what to type (opening chat
    from addon code would taint it), and the list changes as you become an
    officer or host. Announce toggle and owed Clear work on the Raid tab.
17. New in this round: the window resize grip and saved size; tooltip lines
    via `TooltipDataProcessor` (GameTooltip and ItemRefTooltip); bag marks via
    each container frame's `UpdateItems` and `GetSlotAndBagID`; the key binding
    shows under Keybindings > AddOns; versions arrive on `CQE`.
    *Read from source 2026-10-26:* `GetSlotAndBagID` returns the slot first,
    and Camelot's `ContainerFrame` overrides only the portrait and the jump
    hint, so the Mainline item buttons apply. In game still open.
18. Delivery without the host as master looter: with loot on Master
    Looter and an officer as master looter, `Loot.IAmGiver` picks them (from
    `C_PartyInfo.GetLootMethod`'s party/raid ID) and their addon gives the
    item. Also: whether Forever lets a player trade bound (BoP) raid loot to
    others at the kill, which the non-Master-Looter path depends on.
19. New in v0.5.0, all unmeasured:
    - `canaccessvalue(nil)`: `NS.CanRead` skips nils, so it does not matter
      unless a nil is ever secret.
    - Master loot confirmation: `LOOT_SLOT_CLEARED` fires after a
      successful `GiveMasterLoot` (if not, every give lands on the owed list
      at `LOOT_CLOSED`), and a failed give raises `UI_ERROR_MESSAGE` with
      `ERR_LOOT_MASTER_INV_FULL` / `_UNIQUE_ITEM` / `_OTHER`.
    - `ERR_TRADE_COMPLETE` arrives through `UI_INFO_MESSAGE` (if not, owed
      items never clear after a trade).
    - `BIND_TRADE_TIME_REMAINING` exists and its line is on
      `C_TooltipInfo.GetBagItem` for a fresh BoP drop (also answers 18).
    - Staggered trade fill (`C_Timer` per item) still places items.
    - Whisper reserve: `CHAT_MSG_WHISPER` sender canonicalises to a roster
      name, and a `WHISPER` reply to that raw sender spelling arrives.
    - Catalogue lanes pause during encounters
      (`C_InstanceEncounter.IsEncounterInProgress`).

20. New in v0.6.0, all unmeasured:
    - The minimap button background `UI-Minimap-Background` (the zoom-button
      one is not in the Forever file index) and the shared kit's frames.
    - `GET_ITEM_INFO_RECEIVED` passes `success` (Forever doc: `itemID, success`);
      a failed load no longer redraws.
      *Read from source 2026-10-26:* payload is `itemID` and a `success` bool.
    - `BAG_UPDATE_DELAYED` clears the trade-time cache.
    - Name collisions: whether two group members can share a spelling (if
      so, `NS.Canon` now refuses it).
    - `C_Item.GetItemInfoInstant` knows every real raid item uncached
      (catalogue merges drop items it does not know, and since 2026-12-05
      the host refuses a reserve or ADD of an unknown id, `ctx.itemKnown`):
      `/dump C_Item.GetItemInfoInstant(16800)` on a fresh login. If a real
      Forever item (new content, high ids) comes back nil, real reserves are
      refused: drop `itemKnown` from `intentCtx`.
      *Seen in game 2026-12-05 (solo):* a made-up id (295132) is refused
      with "No item has that ID.", a real one is accepted.

21. New after the 2026-10-26 audit, all unmeasured:
    - The home-made spec flyout (`showFlyout` in `RLC_UI.lua`, replacing
      `MenuUtil`, which crashes Forever) opens, ticks stick for a non-host
      officer, it opens upward near the screen bottom, and an outside click
      closes it (`IsMouseButtonDown()` with no argument means any button).
    - `CHAT_MSG_WHISPER` fills `guid` (12th arg) and it equals
      `UnitGUID(unit)` of the raider, or `!rlc reserve` stops working.
    - Master loot gives only on `Enum.LootMethod.Masterlooter`, and only
      for a session hosted by the leader or the master looter itself.
    - The "rolls can't be read" line shows once per fight when roll lines
      are secret.
    - Catalogue: addon messages arrive in send order (a CE before its CB is
      refused), and `Net.CatalogBacklog` returns to 0 so answers resume.
    - Name collisions on the addon sender ("First-Realm" shared by two
      group members) silence both; measure how Forever spells the sender.
      *Read 2026-10-26 (wow-forever-api skill, measured 2026-10-05):*
      `CHAT_MSG_ADDON` sender is "First Surname" with no realm. Full names
      are unique, so the "First-Realm" collision does not arise.

22. After the 2026-10-26 second audit, all unmeasured. Probes to paste:
    [docs/probes.md](docs/probes.md).
    - (a) Cross-realm identity: Forever groups span hidden underlying realms.
      The canonical name is "First Surname-Realm", with the local realm when
      `UnitFullName` gives none, so host and raider may spell one player
      differently. Measure `UnitFullName("raidN")` for a groupmate from
      another realm; if realms differ, consider dropping the realm when
      `RegionalUniqueNamesEnabled()`.
    - (b) `SendChatMessage` on `RAID` / `PARTY` / `WHISPER` from an event
      handler (not a click) is or is not blocked (`ADDON_ACTION_BLOCKED`).
    - (c) `GiveMasterLoot` from a `C_Timer` callback is or is not protected.
    - (d) `RAID` addon messages reach groupmates on another underlying realm.
    - (e) The roster is kept through encounters where unit names are secret.

23. After the 2026-10-27 exploit loop, all unmeasured:
    - `hooksecurefunc("GiveMasterLoot", ...)` fires when the master looter
      gives from Blizzard's own loot menu, with (slot, candidate index), so a
      win given by hand is confirmed only when it reaches its winner.
    - A v0.6.1 client handed a `LOG2` op: **corrected 2026-10-28 from v0.6.1
      source.** It does resync: `Rules.Apply` reaches `"no item"` (the op's
      key is no item) before `"unknown op"`, and a rejected op asks for the
      raid again. From v0.7.0 an op kind a copy does not know reads as
      `"unknown op"` (a newer host): one "newer version" line, no resync.
      v0.6.1 clients in a v0.7.0 raid still resync on each `LOG2`.
    - Roster entries carried through an encounter are marked `stale` and
      skipped for trade, whisper and attendance until names read again.

24. New in v0.7.0 (fairness round, 2026-10-28), all unmeasured. Probes:
    [docs/probes.md](docs/probes.md).
    - (a) `UnitIsConnected("raidN")` is readable (not secret) for raid units,
      in and out of encounters, and false for an offline member.
    - (b) The 60 s attendance ticker (`markAttendance` in `RLC_Core.lua`)
      runs while live and `S.attSpan` grows by about 60 per minute; a
      loading screen or logout (gap over 90 s) adds nothing. `S.inst` gets the
      raid instance ID.
    - (c) `ENCOUNTER_START` fires on Forever raid bosses: a raid still in
      reserves goes live on the first pull (inside a raid instance), and a
      roll open at the pull is voided at `ENCOUNTER_END` (`VOID`).
    - (d) `GetLootSourceInfo(slot)` and `GetLootSlotLink(slot)` still return
      the slot's source and link inside the `GiveMasterLoot` post-hook, so a
      give to a non-winner sends `MLGAVE`.
    - (e) Same-instance attendance is not checked: `UnitPosition` gives
      nothing for other players inside instances, so a member online
      elsewhere counts as present. Measure whether any readable API
      (`UnitInRange`, `C_Map.GetBestMapForUnit`, `UnitIsVisible`) tells.
    - (f) The installers on macOS (Gatekeeper on a downloaded `.command`, run
      with `bash`) and against a real Battle.net WoW install.
      *Measured 2026-10-28 on a Windows 11 VM (Windows PowerShell 5.1, UK
      keyboard), fake Forever folder plus registry `InstallPath`:* the
      single-file `.bat` with a downloaded-file mark shows "Open File -
      Security Warning" (Run), not SmartScreen; Defender did not flag it;
      it found `_forever_` from the registry, downloaded the real release,
      replaced the folder (stale file gone, SavedVariables kept, no temp
      left). With the game folder not writable it offers to retry as
      administrator; the relaunch first runs `Unblock-File` (without it the
      security warning reopens behind the window and the install looks
      hung), then UAC, then installs into the folder found before.
    - (g) The `Use:`, hit and crit phrase reading in `Specs.ItemKinds` on
      real Forever tooltips (English phrases, `ITEM_MOD_*_RATING_SHORT` keys).
    - (h) Breadcrumbs (`myStep` in `RLC_UI.lua`): exactly one thing glows per
      player (button, else its tab, else the item's queue row); the "Next:"
      line fits under the tabs at the minimum window size; Call roll greys
      during a pull and returns after `ENCOUNTER_END`; a client's Close roll
      lights after about 16 s and the host accepts it; New raid glows for the
      leader only (`IsInRaid`, `UnitIsGroupLeader`); the half-alpha reserve
      glow is visible but soft.
    - (i) The Bench... flyout ticks stick for a non-host officer.
    - Forever's flavor folder is now `_forever_` (product `wowf` in
      `.flavor.info`), not `_classic_beta_`. The installers try both.

25. Versions tab (2026-11-14), all unmeasured:
    - A `CV ?` on `RLCC` goes out 10 s after joining a group and from Check
      again; every v0.8.0+ client answers with a plain `CV` within about 5 s
      (10 s apart at most), and the tab fills in.
    - v0.7.0 clients ignore `CV` and show only once they send anything.
    - ~~Eight tabs (84 px) fit~~ Six tabs since 2026-12-05 (item 40).
    - "offline" shows for a disconnected raid member (`UnitIsConnected`).
    - The list holds only players heard from (group or guild); Copy list
      gives the ones in the group as text.

26. Built-in DaylightUI look (`RLC_Daylight.lua`): added 2026-11-14,
    removed after v0.9.1, back 2026-12-02 as a toggle (`/rlc daylight`) on
    request. Unmeasured with DaylightUI 2.5.6: the window, tabs, lists,
    flyout and copy window are dressed; the Next box keeps its gold / orange
    border; the opacity slider fades the shell; it and a UI skin addon's
    auto skinner on together do not double-dress (both use `Kit.Window`'s
    once guard); without DaylightUI nothing changes.

27. Catalogue "Seen by" (2026-11-15), unmeasured: the fourth column fits at
    the minimum window size (the kills label lost its "in "), names past
    three collapse to "N players", the item tooltip lists them under "Seen
    dropping by:", and `/rlc demo` shows all three cases. Names come from
    the sender of each `CD` / `CE`, so items heard before this version show
    nobody until someone sends them again.
28. Guild version ping (2026-11-15), unmeasured: Check again and Ask guild
    for updates send `CV ?` on `GUILD`; every copy with this change answers
    with a plain `CV` on `GUILD` (spread over 10 s, at most one answer per
    60 s in the guild and per 10 s in the group), and guildmates outside the
    group fill the Versions tab. v0.8.0 answers only in the group. Check
    again is enabled in a guild without a group. The ping lives in
    `RLC_Core.lua` and rides the `RLCC` lane.
29. Split and Catalogue round (2026-11-15), all unmeasured in game
    (`tests/test_load.lua` covers loading, drawing and the message paths):
    - Every tab draws after the move to `RLC_UI_*.lua`, in a raid and in
      `/rlc demo`, and the Commands tab re-lays its rows when the window is
      resized (its own `OnSizeChanged` now, which must fire while shown).
    - Catalogue: **My spec** hides items `Specs.SuitsMe` rules out (items
      not loaded yet stay), **Wish** stars an item for this character
      (`NS.Wish`), **Wishlist** lists the starred ones across all bosses, a
      starred item dropping prints one line with the `RAID_WARNING` sound
      (`/rlc wishsound` turns the sound off), and item tooltips say "On your
      wishlist". The three buttons fit beside the search box at the minimum
      width. The tooltip lists "Won by:" (trusted raids only).
    - Versions: **Whisper link** (leader or assistant) whispers the download
      link to online group members never heard from, 5 per click, once a
      day each (`DB.whispered`), to `NS.Short(name)` ("First Surname"), from
      the Yes click of the confirm box. Measure: a burst of 5 whispers all
      arrive, and one reaches a groupmate on another underlying realm.
    - The "Seen dropping by:" and "Won by:" tooltip lines survive an item
      loading while the tooltip is up (if not, they return on the next hover).
    - ~~Section headings do not click~~ Changed 2026-11-22: a size heading
      click folds its section (`DB.catSizesClosed`), shown as "+ "/"- ".
30. Catalogue sections by size (2026-11-15), unmeasured. Probe:
    `/dump GetInstanceInfo()` inside a dungeon and a raid.
    - `GetInstanceInfo()`'s 5th return (maxPlayers) is 5 / 10 / 20 / 25 / 40
      in Forever's dungeons and raids, the new ones included; it is saved as
      `inst.size` after a kill or a loot window and wins over everything.
    - `KNOWN_SIZE` in `RLC_Catalog.lua`: sizes by map ID from the client
      tables of build 1.60.1.70888, via wowforevertalents.com/dungeons (read
      2026-11-15; its map IDs 2999 and 3039 match this machine's saved
      catalogue). Blackrock Spire (229) is 10 there. The Barrow Deeps (3052,
      10) and Hyjal Summit (2981, 20) added 2026-12-20 from the client's
      `DungeonEncounter` table (build 1.60.1.71542, via wago.tools).
    - An instance not in the table is placed by `inst.hs`, the size another
      player's addon saw inside, sent as the 4th field of `CI` (older
      versions send and read three fields). It is a last resort and is
      cleared by Forget heard.
    - *Seen in game 2026-11-15:* `GetLFGDungeonInfo` gave nothing for the
      new dungeons, so that lookup was removed.
31. Bug report (`/rlc report`, 2026-11-15), unmeasured: the new lines
    print without error in and out of an instance, with and without a
    session, and in `/rlc demo` (spec, instance id and max players, roster,
    settings, tabs loaded, catalogue and wishlist counts, versions in the
    group by name and a count for the rest).
32. Button tooltips and the open-tab bar (2026-11-15), unmeasured:
    hovering any action button shows its label and one line on what it does
    (`Tip` in `RLC_UI.lua`), greyed-out buttons included
    (`SetMotionScriptsWhileDisabled`, read from `UIButtonTemplate.lua`); the
    Officer log button keeps its own tooltip. The open tab has a gold bar
    along its bottom edge, visible with and without a UI skin addon.
33. Class colours for players outside the group (2026-11-15),
    unmeasured: `CV` and `CQE` carry the sender's class token (`CV version
    ["?"] class`, `CQE version class`), kept for the session in
    `NS.classHeard` and used by `NS.ColorName` after the roster and saved
    classes. Guildmates on this version show class-coloured on the Versions
    tab once they answer a ping or log in; older copies stay uncoloured.

34. Roll card (2026-11-22), unmeasured: it pops up for the item up for
    interest or rolls with the main window closed, in and out of combat;
    the timer bar drains smoothly (its `OnUpdate` runs only while shown) and
    its text switches when the wait ends; the list reorders as rolls arrive
    and the winner row lights; it hides 8 s after the win; the X keeps it
    hidden until rolls are called; the dragged spot survives a reload
    (`RaidLootControllerDB.card`); I want this and Roll on the card work like
    the Loot tab's; a UI skin addon dresses it or leaves it readable.
    Since 2026-12-21 the card is `FULLSCREEN_DIALOG` (was `HIGH`): it shows
    over bags, the map, the main window and its popups, and the item
    tooltip on its icon still draws over it.
35. Roll card polish (2026-11-23), unmeasured:
    the border takes the item's quality colour (`C_Item.GetItemQualityByID`
    / `GetItemQualityColor`, grey until the item loads); the timer is a
    `StatusBar` on `Interface\TargetingFrame\UI-StatusBar`; rows show
    "won N" (wins this raid before this item) and players still to roll are
    at half alpha; the card fades in, and fades out after the 8 s linger; a
    card dragged to the lower half grows upward (saved by `BOTTOMLEFT`).

36. Officer tools round (2026-12-02), all unmeasured in game:
    - Opacity: `f.Bg`, `f.TopTileStreaks` and `f.Inset.Bg` exist on Forever's
      `ButtonFrameTemplate` and fading them leaves text and border solid; the
      `UISliderTemplate` slider in the bottom bar drags in steps of 5 and the
      value survives a reload (`RaidLootControllerDB.opacity`).
    - Raid tab: the bench / regulars / "No reserve yet" lines wrap with the
      window and the player list moves down under them.
    - Pick... flyout lists wishlist items by link, reserves on click, and
      Browse the Catalogue opens that tab.
    - The Timer button (top row, beside Announce or Resync; cycles 15, 20,
      30, 45, 60). Roll timer (`TIMER`, a `timer` LOG2 entry; only the
      latest kept in the log): a v0.9.6 client prints the
      "newer version" line once and does not resync; the card and Close
      glow follow the new wait.
    - Trade-time warning: `Rules.TradeMinutes` reads Forever's wording of
      `BIND_TRADE_TIME_REMAINING` ("1 hour 47 min"?).
    - Bench by name: `GetGuildRosterInfo` names on Forever ("First Surname",
      with "-Realm", or "First-Surname"? `NS.GuildClasses` takes all three)
      and its 11th return (class token); `C_GuildInfo.GuildRoster()` refreshes
      it; the popup's autocomplete highlights only the added part.

37. Exploit round (2026-12-02), unmeasured in game:
    - A raid started outside the instance sends its regulars (`DRY`) about a
      minute after the host is inside (`markAttendance` learns `S.inst`),
      and clients show them on the Raid tab.
    - `Specs.Report` holds a late first spec while an item is up and sends
      it 20 s later; the host takes it between items.
    - "Best for: nobody" (`Rules.NO_SPEC`) shows on the Loot tab and the
      card, and such an item opens to everyone after the wait. Older
      clients read it as a spec no class has, which behaves the same.
    - A roll nobody in it rolled in widens after the roll timer
      (`rollingAt` is set on the host); after a host `/reload` only a
      regulars-first roll widens.

38. Class-and-spec exploit round (2026-12-04), unmeasured in game:
    - End raid shows only for the host (`NS.IsHost()` in `refreshRaid`),
      and an officer's `?PHASE ended` is answered with the refusal.
    - Close roll during a fight is refused (`ctx.inEncounter`), and the
      roll open at the pull is still voided at `ENCOUNTER_END`.
    - Attendance clock (`Rules.Attend`): it stops under half the recent
      peak and starts again as the peak fades (half in 30 minutes). Watch
      `S.attSpan` and `S.attPeak` on a night where people leave early.
    - Open roll: the "Players without an item came first" note reaches the
      raid when a lower roll wins.
    - A client that auto-ended a raid with wins refuses the host's resend
      (`Rules.AcceptNew`): the host must start a new raid to carry on.
    - Best for on real items: Mark of C'Thun (tanks), Belt of the Fallen
      Emperor (paladins and warriors).

39. Performance (2026-12-05), unmeasured. Probes:
    [docs/probes.md](docs/probes.md#performance). `C_AddOnProfiler` numbers
    for this addon idle, with the roll card up, with bags open and an owed
    item, and after a raid boss (`EncounterAverageTime`); memory twice a
    minute apart. Targets in `docs/DESIGN.md`. Since 2026-12-21 every
    `/rlc report` has a "Performance:" line (recent, fight, peak, frames
    over 5 ms, memory), so a tester's report carries the numbers.
    *Measured 2026-12-21 (v0.13.0, solo, idle, a live test raid open):*
    recent 0.001 ms, peak 3.4 ms, 0 frames over 5 ms, memory 2320 KB.
    Still open: memory a minute apart, the card up, bags, a raid boss.

40. Six tabs (2026-12-05), unmeasured: the six 113 px tabs fill the row at
    the minimum width; Versions (top right of the Raid tab, for the leader,
    assistants and officers) opens its page with Raid still lit, and the
    rules line beside it wraps without hitting the reserve label; Commands
    beside Help's search box opens its page with Help lit; Help's "Open
    Versions" / "Open Commands" buttons and `/rlc versions` work. Bag marks
    (now in weak tables) still show and clear. Our own Yes/No box
    (`NS.Confirm`): shows over the page centre, Yes / No work, closing the
    window closes it; Whisper link still sends from its Yes click; Bench...
    > Add by name: the field has focus, guild names fill in while typing and
    not while deleting, Enter is OK, Escape cancels.
    *Seen in game 2026-12-05 (solo):* an ended raid's Raid tab (ended line,
    "Your reserve last raid", no officer buttons) and the Catalogue (boss
    click turns Wishlist off, empty-list reasons) look right.

41. UI review round (2026-12-09), unmeasured: the tab cue (a pulsing gold
    outline, `b.SetGlow` in the `TABS` loop) shows on a dark skinned tab and
    stops on the click; Roll alone in I want this's place once rolls are
    called, and beside Why can't I? when you can't roll; End raid at the
    Raid tab's top left with its confirm; Versions at the bottom right does
    not cover the officer buttons; the Catalogue opens on a boss; the card's
    buttons, 22 px X and timer bar under DaylightUI (`kit.Auto` with
    `controlsOnly`) keep the quality-coloured edge; Stats heading tooltips.

42. Flow round (2026-12-10), unmeasured: the Raid tab stacks setup
    checklist, "1. Your loot spec" and "2. Your reserve" without overlap at
    the minimum size (two-line spec text included); the checklist's
    `ReadyCheck-Ready` / `-Waiting` icons show inline; it ticks Master Looter
    from `Loot.MasterLooter()`; the Options... flyout (Resync, Versions,
    Bench..., Announce tick, Roll timer ticks in a second column) opens,
    Bench... opens its own list from it, and the timer tick follows the
    host's answer. Loot tab: one main button in a fixed spot (Start, Call
    roll, Close roll, Undo win), only state-fitting buttons shown, glow lands
    on it. Solo loot no longer opens the window (`IsInGroup` on
    `LOOT_OPENED`, `NS.IsOfficer` false for an ended raid).

43. Group demo (2026-12-19), unmeasured. Two or three accounts in a party:
    - `RLCD` registers (`/dump C_ChatInfo.GetRegisteredAddonMessagePrefixes()`
      lists three) and `DEMO on` from the leader opens the window with the
      Join box on every copy; an assistant's works in a raid.
    - After Yes the raid arrives within about 10 s (13 messages plain;
      fewer packed since 2026-12-21, item 50). It starts
      with nothing up, so the joiner's spec goes in at once; I want this,
      /roll (read from the party's system lines by the host), Call roll and
      Close roll work for real members. Invites are skipped, and
      `/rlc groupdemo` refused, while the real raid is live.
    - `/rlc demo` from the host ends it on every copy; a joiner's
      `/rlc demo`, leaving the party, or the host leaving ends it for them.
      After the host's `/reload`, their `/rlc groupdemo` brings the joiners
      back into the new raid without a Join box.
    - A v0.12.0 copy in the party sees nothing, and no real raid's History
      or Catalogue on any copy gains anything.
    - An invite that lands in combat prints one line and opens the Join box
      at `PLAYER_REGEN_ENABLED`. The host's `/rlc report` lists the demo's
      roll lines marked "(group demo)": a 3-account demo answers item 2
      outside an instance. Every spec has a waiting item (Help: "Best for").

44. History export and import (2026-12-19), unmeasured in game
    (`tests/test_rules.lua` E1 / E2 / D1 and `tests/test_load.lua` cover the
    logic). Probes: [docs/probes.md](docs/probes.md#44-history-export-and-import).
    - The guild's raid posts copied from the Discord app paste into the
      Import box with their bullets and middle dots intact (UTF-8), and
      import: names run together ("BoneBulwark") split, loot lands on its
      raid, -Disenchanted- / -sold- lines are named in chat. A win known
      only by name shows as [Name] in History with a plain tooltip.
      *Seen in game 2026-12-19 (four real posts):* the paste kept the
      bullets and middle dots, the posts parsed, and both marked lines
      (-BoE sold for guildbank-, -Disenchanted-) were named in chat.
      History after Yes is still open.
    - `time({year=..., month=..., day=..., hour=..., min=...})` gives a
      local timestamp on Forever (`time` is listed as a global; the table
      argument is untested) and `date("%Y-%m-%d", t)` reads it back.
    - The Import raids paste box (`SetMaxLetters(0)`) takes a few hundred
      rows pasted from Google Sheets / Excel (tab-separated) in one Ctrl+V,
      without a long freeze.
    - The Discord text pastes as intended (bold title and labels), and a
      40-player raid with many items splits under 2000 characters.
    - The CSV opens in a spreadsheet with a title starting "=" shown as
      text, and an exported CSV imported on another officer's copy is
      refused as a duplicate there only when that copy ran the raid.
    - The four History buttons and Import raids... fit at the minimum
      window size.
    - The Yes/No box shows over the Import window after Import; a click in
      the empty paste box types; one Escape closes the window.
      *Seen in game 2026-12-19:* as a child of the window (HIGH) with its
      own `FULLSCREEN_DIALOG` it still opened under the Import window
      (DIALOG): a child takes its parent's strata. Now on `UIParent`,
      anchored to the window and hidden with it. Check again.
    - A long raid's Discord text comes one part per click ("part 1 of 2").
    - Loot tab: the `ReadyCheck-Ready` tick on queue rows best for your
      spec, and the line under an item reads as Why can't I?.
45. Names without a realm (2026-12-20), unmeasured in game. A tester's copy
    named them "Nerhtal Althali-" (no realm known) and `/rlc demo` threw
    "bad NEW"; the host's copy said "-CAMWOWEU5Realm1PvE", so raids could
    not sync between copies installed before and after 2026-11-20.
    - First login with v0.13.0 migrates the save once (`NS.DropRealms`,
      `DB.noRealms`): History, classes, spec, wishlist and Catalogue
      "seen by" read "First Surname". Tried 2026-12-20 on a copy of the
      author's real save: 744 names changed, nothing else.
    - `/rlc report` shows "Names:" (me, the game's and the saved realm, the
      group's names) and "Heard:" (messages per prefix, prefix registration
      codes, last unknown sender, last raid refused). In a group test every
      copy's "Names:" line should list the same spellings.
    - `Net.Status` (in `/rlc report`) lists "refused:" per prefix (last
      `SendAddonMessage` code, messages given up after 3 errors); throttle
      codes 3 / 8 / 11 wait 1, 2, 4... 16 s; sends hold 5 s after a
      loading screen (not login or reload). The group demo host repeats
      `DEMO again` every 30 s for 5 minutes while a member has not joined;
      a copy that saw the first invite ignores it. "Events refused:" lists
      event names `RegisterEvent` threw on (`NS.On`). Fixed 2026-12-21: it
      listed every event with a second handler (`RegisterEvent` returns
      false for one the frame has); `NS.On` now registers once. A copy
      installed by hand carries `## X-Build:` (git describe) in its `.toc`,
      shown on the report's Version line.
    - The host sends `BEAT <Rules.Digest>` alone on its lane every 60 s
      while idle; a copy whose own digest differs asks `?SYNC` (at most 3
      per raid; "behind the host" in Dropped counts every mismatch). On a
      clean night that count stays 0: if it climbs, the digest and the
      clients' state disagree for some reason a resync does not fix.
    - A raid and a group demo sync between a copy installed before
      2026-11-20 and a fresh one. Raids run on `RLC2`; a v0.12 copy hears
      nothing from them (Versions still lists it, on `RLCC`).

46. Wishlist and raider view (2026-12-20), unmeasured in game:
    - Wish icons show in the Raid tab player list and in the ask popup.
    - The ask popup sits above the main window, and Escape closes it.
    - Five wish buttons fit at the minimum window width.
    - Name search (`Catalog.FindItems`) finds only items whose names are cached.
    - The Raid tab's wishlist box falls back to `C_Item.GetItemInfo(name)`
      for a name the Catalogue lacks: measure that an exact name the client
      has seen (a link hovered this session) returns the link on Forever.
      Focus on the box asks the game for every Catalogue name not loaded
      (`RequestLoadItemDataByID`), so part of a name finds it a few seconds
      later. *Measured 2026-12-20:* `EJ_GetNumTiers()` is 0 on Forever and
      `EJ_SetSearch` runs without error: the loot journal has no data, so
      a name search over all raid loot is not possible. Do not suggest it again.
    - The login timer (30 s) now also sends `CV ?` on `GUILD`
      (`NS.AskVersions(true)`): guildmates' Versions lists fill in without
      a click, and answers stay spread (at most one per 60 s per copy).
    - The host takes SPEC before RES, so a fresh wishlist is not refused for spec.
    - Whisper `!rlc wish` and `!rlc clear` get their replies back.
    - The ask popup waits until after combat.
    - `PLAYER_ENTERING_WORLD` fires entering a raid instance, and `GetInstanceInfo` is readable then (the stars sync for that instance).
    - A raider's tab row (Raid, Catalogue, Help, More) and More / Less survive `/reload`; the roll card appears and the window stays shut for a raider.
    - A guild officer rank with no group sees all six tabs (`C_GuildInfo.IsGuildOfficer` is true for officer ranks only, `GUILD_ROSTER_UPDATE` after login).
    - `C_GuildInfo.GuildRoster()` at login: a guild officer sees every tab without opening the guild window.
    - Promote or demote in a raid changes the tabs without a reload.
    - The tab gold bar and glow on the narrower tabs, and More / Less, under DaylightUI.
    - A `?RES` list with one item the host can't take (`ctx.itemKnown` or
      spec) keeps the rest, and the asker gets "Left off your wishlist:"
      with a link (third return of `Rules.Intent`). A raid saved before
      wishlists loads with its reserves as one-item wishlists. A raider's
      copy shows at most one ask per `Rules.WISH_ASK_GAP`.
    - Group demo with 2 accounts: it opens with wishlists open, the leader's
      Ask for wishlists reaches the joiner, the joiner's stars in the made-up
      Catalogue reach the raid, and Start raid drops the boss loot (something
      for every spec, plus the joiner's wishes) on both copies.
    - A roll card closed with X comes back when the main window opens
      (`UI.window` `OnShow` hook in `RLC_UI_Card.lua`).
    - Escape with the wishlist popup and the main window both open closes
      both at once. Expected: that is how the game's special-frames list
      (`UISpecialFrames`) works, not a bug.

47. Raid simulation round (2026-12-20), unmeasured in game. A scripted
    10-player night (9 copies plus one without the addon) found these; the
    same script confirms the fixes:
    - A wishlist win the rules decided (Call with one wisher left) is given
      by master loot and marked delivered, not owed as "given by hand".
    - Undo win after a by-hand give leaves no trade owed to the old winner
      (`Loot.Forget`; the `GiveMasterLoot` hook drops a by-hand give made
      to someone else).
    - A late joiner's snapshot sends no wisher a "Wishlists are closed"
      line (`replayUntil` in `RLC_Core.lua` holds the wish sync 5 s).
    - Roll greys on the card and the Loot tab while
      `C_InstanceEncounter.IsEncounterInProgress()` is true, with "Rolls
      count after the fight."; the void line after the fight reads by
      whether rolls were wiped.
    - A /roll 1-100 typed while the item is up for interest is answered
      "Rolls aren't open yet." (an addon `ERR`; a player without the addon
      sees nothing).
    - New raid is hidden in the raider view (a lone raider no longer hosts
      by mistake).
    - A /reload or late join resends the whole raid on the live lane, so
      live ops wait behind it. Measured 2026-12-21: 59 messages (about 55 s)
      for 40 players and 40 items; packed since then, 13 (about 8 s). See
      item 50.
      "Best for: nobody" items still read as "not for your class".

48. Raid loot list (2026-12-20), unmeasured in game. `Catalog.LIST`
    seeds The Barrow Deeps (115 items), Hyjal Summit (223) and Upper
    Blackrock Spire (77) at login:
    - The three instances show in the Catalogue with every listed item
      grey as "not seen yet", bosses in fight order, and the item names
      load (a short `item:ID` string links on Forever).
    - Wish stars a listed item that never dropped, and it reaches the raid
      wishlist; part of its name finds it in the wishlist box once names
      have loaded.
    - A real drop of a listed item counts from 0 under the same boss; a
      drop not on the list is kept. Forget heard brings the list back.
    - Hyjal's Priestess of the Eclipse (3341) and The Restoration of
      Ala'ro (3342) were matched to their Wowhead NPCs by elimination:
      check the boss their drops land under. Destructive Bindings (Barrow Deeps) had no
      item ID and is left out.
    - Gyth's loot is filed under Warchief Rend Blackhand (3063);
      Solakar Flamewreath, Jed Runewatcher and Goraluk Anvilcrack have no
      encounter, so theirs is under Trash.

49. Why can't I? window (2026-12-21), unmeasured in game: the fifth click
    in a row on the same item (card or Loot tab) opens the copy window,
    above the roll card (`NS.ShowCopy` raises it to `FULLSCREEN_DIALOG`),
    with the rule, Best for, one line per spec of your class from
    `Specs.Explain`, the loot rules and links to `RLC_Rules.lua` /
    `RLC_Specs.lua` at this version's tag (`main` for a copy without one).
    Check the class names read (`GetClassInfo`), the lines wrap at the
    window width, and the links open after Ctrl+C.

50. Packed snapshot (2026-12-21), unmeasured in game. Probe:
    [docs/probes.md](docs/probes.md#packed-snapshot).
    - `C_EncodingUtil.CompressString(text, Enum.CompressionMethod.Zlib,
      Enum.CompressionLevel.OptimizeForSize)` and `DecompressString` work on
      Forever (in its API docs and the captured surface; never called yet).
    - Pieces (byte 2 first, bytes 2-255 raw, 0 and 1 escaped) arrive on
      `RAID`, `PARTY` and `INSTANCE_CHAT`. Two loot addons send deflate data
      the same way, one of them on Forever, but this addon never has.
    - A late joiner or `/reload` in a 40-player raid gets the raid in about
      13 messages (6 at once, then 1 a second). "snapshot unreadable" in
      `/rlc report`'s Dropped stays 0; if it climbs, pieces are being lost
      or changed on the way, and `Net` should fall back to plain ops.
    - A copy without this change hears pieces as an op it does not know:
      one "newer version" line, no resync.
    *Measured 2026-12-21 (solo, v0.13.0):* the zlib round trip works
    (960 bytes to 34), and a 255-byte message holding every byte 1-255
    came back unchanged on `WHISPER` to self and on `PARTY` (own echo).
    Still open: a second copy receiving pieces, and the group demo / late
    join counts.

51. UI alignment round (2026-12-22, from screenshots of every page),
    unmeasured in game:
    - Catalogue: a folded size section, or a folded instance, holding the
      picked boss is lit in the tree (the screenshot showed Hyjal's Trash
      under a lit Onyxia). In a search the second heading reads "Boss".
      My spec and Wishlist only are native tick boxes
      (`UICheckButtonTemplate`, label clickable via `SetHitRectInsets`).
      Forget... opens a menu (The picked boss, Loot shared by others); the
      boss confirm names the instance. Shared drop counts read "heard Nx".
    - Delete raid on the last raid clears it as the saved session too, so
      it stays gone after `/reload`; it is greyed for a raid still running.
    - With no raid running: the title reads "Raid Loot Controller" alone,
      the Raid tab has no regulars line, bench or old player list (a raider
      alone sees neither the list nor the wishlist box), the Loot tab shows
      "No raid running" and none of the last raid's items, and Options... is
      a Versions button that opens the page. Options' Resync reads Refresh raid.
    - *Seen in game 2026-12-22 (solo, 11 screenshots):* the no-raid Raid
      tab, Versions, History and Stats empty lines, the tick boxes, the
      Forget... menu, Help without a scroll bar and Commands look right.
      Fixed after them: the optional wishlist step now shows on the Raid
      tab only (it took every tab's hint box and lit the Raid tab); a menu
      opens upward when it would hang below the window, and lines up with
      the button's right edge when it would pass the window's right edge;
      the button's tooltip no longer comes back while its menu is open;
      Options' entry reads "Refresh raid". Check these again.
      *Seen in game 2026-12-22 (`/rlc demo`, 8 screenshots):* Options...
      opens inside the window on the button's right edge with no tooltip;
      the optional step no longer shows on other tabs (Roll, a required
      step, still does, as it should). The demo Catalogue had Barrow Deeps
      at 20 and Hyjal at 40; now 10 and 20 as in the game.
    - Loot, Catalogue and History put their split at x 264; list headers
      are 16 px; the spec flyout and the Yes/No box have a solid dark
      backing; the wishlist, Pick and Import hints are white, not grey.
    - Buttons on Catalogue, History and Versions sit bottom left at the same
      height, under a slim rule; Stats and the Catalogue lost their footer
      lines (hints in the top box). History and Stats say why they are empty.
    - DaylightUI dresses Import raids, the Ask for wishlists popup and the
      Yes/No box like the main window.
    - Help and Commands hide their scroll bar while the page fits; Commands
      and Versions start with the page name; a menu opening hides the
      button's tooltip.

52. Review round (2026-12-23, eight bugs found by reading; fixtures at the
    end of `tests/test_load.lua` and R8 in `tests/test_rules.lua`),
    unmeasured in game:
    - The group leader sees New raid on the Raid tab while another player's
      raid is live (host gone for the night); its confirm shows, every copy
      takes the new raid, and the old one is in History. The host of a live
      raid still has only End raid.
    - A `/reload` or Refresh raid mid-raid keeps the bench line and the roll
      timer (`ApplyOps` no longer keeps old bench / timer log lines over
      the resend's own).
    - A copy holding only an ended raid asks `?SYNC` on the first op from a
      leader or assistant (a `NEW` lost in a loading screen), at most 3
      asks 15 s apart; the host's own "ended" (both of End raid's ops)
      asks nothing. The same ask goes out when the host of the live raid
      we hold has left the group and the group leader sends raid ops (we
      missed the leader's New raid).
    - `/rlc demo` is refused while a raid is live and we are in a group,
      for host and raiders; out of a group it opens.
    - After Undo win nobody is picked: Give to player is grey until a click
      in the list.
    - Add from loot shows while a drop in the open loot window is not on
      the raid's list (`item.src`), also after a `/reload`; a corpse whose
      drops are all listed does not offer them again. This leans on loot
      slot numbers staying the same when a corpse is reopened, which is not
      measured (the old `added` table, `Loot.Deliver` and `sessionItemAt`
      lean on it too). Blizzard's `LootFrameMixin:Open` lists slots
      1..`GetNumLootItems()` with no gaps, so a reopened corpse may be
      renumbered: an item added as `GUID:2` would come back as slot 1 and
      be offered again. Probe as master looter on a corpse with coin and
      two items: `/dump GetLootSourceInfo(1), GetLootSlotLink(1),
      GetLootSlotLink(2)`, take the coin, close, reopen, dump again. If
      the numbers move, match on source GUID plus item ID, counting copies.
      A drop the host refuses (an unknown item id, a full list) stays
      offered while its loot window is open.
    - End raid with an item up: the roll card goes, and the window does not
      pop open for it after a `/reload`.
    - Undo win on a player an officer locked by hand: still "has an item".
    - A 4th raid by one host within 30 minutes (`Rules.NEW_BURST`): copies
      that refuse its `NEW` drop its ops ("op for a refused raid" in
      `/rlc report`'s Dropped) and ask `?SYNC` every 5 minutes
      (`REFUSED_ASK`) until the window passes; the raid they hold is left
      alone.
    - In a party (not a raid group) the leader's New raid over another
      player's live raid is refused by that host's own copy
      (`Rules.AcceptNew`, `ctx.inRaid`): the host keeps a raid nobody else
      follows and gets the "second raid" warning. Known, not changed.
    - "Left off your wishlist" with 3 or more items shows as many links as
      one message holds and "and N more"; a link too long for a message
      by itself reads "N item(s)". Real Forever link length (colour
      tokens, a long ruRU name) is not measured.
    - `ENCOUNTER_LOOT_RECEIVED` for a boss after the next one died uses that
      boss's own kill id (`kills` in `RLC_Catalog.lua`); with no kill seen
      since login, a drop that holds a kill id of that boss from the last
      4 hours is not counted again. Still depends on item 8 (does the
      event fire).
    - Import: the instance is part of an imported raid's id
      (`import:day:title:instID`), so one team's two instances on one day
      are two raids. A raid imported before keeps its old id when imported
      again with the same instance. A row with no Instance cell joins the
      day's raid of that name.

## Dev tooling

Declared in `.claude/settings.json` (committed). On a new machine Claude Code
asks to trust the project and install both plugins; say yes. If it does not,
run `/plugin` and install them from the marketplaces listed there.

| Tool | Where | Use it for |
|---|---|---|
| `wow-addon-dev@wow-addon-workspace` (Wafhi3n) | plugin | `wow-forever-api` skill: facts measured on the Forever client, dated. Load before trusting any API on Forever. `api-gotcha-reviewer` agent on a diff before release. `/wow-addon-dev:patch-diff` after a client update. Skip its `/check` and `init` (they expect a multi-addon workspace). |
| `wow-addon-dev@wow-addon-dev` (miyanko) | plugin | `wow-source.sh ui forever` keeps a local, daily-refreshed clone of Blizzard's Forever UI source (`~/.cache/wow-addon-dev/ui/forever`). Grep `Blizzard_APIDocumentationGenerated` for signatures and secret tags; `Camelot/` overrides `Mainline/`. Its skill also lists the CVars that force a restriction (e.g. chat/encounter) for testing. Ignore the WeakAura parts. |
| `wow-addon-lifecycle` (TheMizeGuy, vendored) | `.claude/skills/wow-addon-lifecycle/` | PowerShell: `install-addon.ps1 . -Edition forever` copies this addon into the game, `package-addon.ps1`, `validate-toc.ps1`, `read-bugsack.ps1` (in-game Lua errors). References on taint, Midnight secrets, SavedVariables. Its Ace3 advice does not apply here. |
| `wow-addon-architect` | `.claude/agents/` | API research and audits, Context7 first. |
| Mechanic (Falkicon, GPL-3) | not in repo; set up on the machine that runs the game | In-game dev hub plus `mech` CLI and MCP server. Queue a Lua probe, `/reload`, read the result: the fastest way to tick off the in-game checklist below. Supports `16001`. |

Mechanic setup, only where WoW is installed (ask before doing it):
1. Clone https://github.com/Falkicon/Mechanic outside this repo.
2. Copy its `!Mechanic/` and `Mechanic/` folders into the Forever `Interface/AddOns/`.
3. `cd desktop && python -m pip install -e ".[mcp]"`, then `mech setup`.
4. `claude mcp add mechanic --scope local -- mech mcp` (local scope: machines
   without the game would only see a failing server).

Verified 2026-10-09 against the Forever source (build 1.60.1.70291):
`GetMasterLootCandidate` / `GiveMasterLoot` are called by Blizzard's own
`GroupLootFrame.lua`, which loads on Forever; `C_SpecializationInfo.GetActiveSpecGroup`,
`GetCombatConfigIDForSpecGroup`, `C_Traits.GetGroupDisplayInfoByTreeID` and
`GetGroupCurrencyInfo`, `RandomRoll`, `RegionalUniqueNamesEnabled` and
`InChatMessagingLockdown` are documented there. Whether the server offers master
loot is still checklist item 3.

## Release process

Same flow as EbonClearance, driven by `.github/workflows/release.yml`.

1. Run the checks above (tests, luacheck 0, stylua) on a green `main`.
2. Add a `### vX.Y.Z` section to `CHANGELOG.md` (player-facing, short).
   Update the Help tab and `docs/GUIDE.md` for any player-facing change
   (`README.md` is the short overview: touch it only for headline features).
3. Commit and push, then tag: `git tag vX.Y.Z && git push origin vX.Y.Z`.
4. The workflow writes the version into the `.toc`, re-runs syntax checks
   and tests, zips `RaidLootController/` (every `RLC_*.lua`, the `.toc`,
   `LICENSE`, `AGENTS.md`, `Bindings.xml`; it fails if a file the `.toc` loads is
   missing), builds the one-file `Install-RaidLootController.bat` (stub +
   `#RLCPAYLOAD#` + `.ps1`, CRLF) and copies `install-raidlootcontroller.command`,
   commits `Update version to vX.Y.Z [skip ci]` to `main`, and publishes the
   release with that changelog section and all three files. Never bump
   `## Version:` by hand. Its last step uploads the zip to CurseForge
   (project 1846634, the live WoW: Forever game version and any newer one
   CurseForge lists, picked by `tools/cf-game-versions.py`, the changelog
   section as markdown) with the `CF_API_TOKEN` repo secret; without the
   secret it skips with a notice. Never read or print the token.
5. **Then `git pull --rebase`**: the bot commit leaves local one behind.
6. Check the release: `gh release download vX.Y.Z` (zip holds only the
   addon files, `.toc` has the version, the `.bat` has one marker and CRLF).
   Check the CurseForge label too: the run log's `CurseForge game versions:`
   line must include the live game version (v0.13.0 to v0.13.2 went out as
   1.60.2 only while the game was 1.60.1, and addon updaters warned that the
   update needs a newer game). The run fails after the upload when it could
   not match the live version: then add it by hand on the authors site
   (Files, Edit file, Game Version). An edit there takes about 20 minutes to
   reach the public listing and longer to reach updaters; a new upload is
   faster.
   When the installer changed, test it on Windows in the local VM
   (`sbx4-win`), not on GitHub runners: fake Forever folder plus registry
   `InstallPath`, download with a `Zone.Identifier`, open via Explorer as a
   normal user (see checklist 24 (f)).

CurseForge page: https://www.curseforge.com/wow/addons/raid-loot-controller
(text in `CURSEFORGE.md`, pasted into the authors site by hand; logo
`docs/logo.png`; gallery screenshots are uploaded there, not kept in the repo).
The addon is for the author's guild and comes as is: player-facing docs offer
no support and do not send players to GitHub issues.

Download link for players (always the newest):
https://github.com/powerfulqa/RaidLootController/releases/latest/download/RaidLootController.zip
`test.yml` runs syntax, luacheck and tests on every push to `main`.
`update-download-badge.yml` refreshes the README badges (JSON on the `badge-data`
branch) on every release and every 6 hours.
