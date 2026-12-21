# What Raid Loot Controller is, and is not

The line we hold when a feature is proposed. Lessons taken from a Reddit
post on AI-built addons (2026-12-05): an addon needs a one-sentence reason
to exist, a scope it keeps, a UI a human cut down, and measured performance.

## The one sentence

**Fair raid loot without points: one item each before anyone gets two,
regulars roll first, and every roll is the game's own `/roll`.**

Against the neighbours:

- DKP / EPGP addons: nothing to save up, nothing to spend, no ledger to argue over.
- Loot council addons: nobody votes. Officers follow the same rules, and what
  they do by hand goes in an officer log.
- Soft-reserve tools: the rules are enforced in the addon, not
  read out in voice. A player who cannot roll is told which rule says so.

## The choice it puts to a guild

A differentiator turns some people away. These are the ones we turn away on
purpose, and the requests we say no to:

- Points, bids, gold (DKP, EPGP, GDKP).
- Loot council or officer picks outside the rules.
- Per-player priority lists, custom weights, "this raider deserves it".
- More than 5 wishes per raid instance, or wishes after the raid starts.
  A wisher who already won an item steps aside for the others who wished.
- Settings that switch a fairness rule off. Officers can tune the roll
  timer and bench players, nothing that changes who may roll.

A guild that wants any of these should use an addon built for it.

## Scope: what belongs here

In: running a raid's loot under those rules, delivering it, and the
information a raider needs to decide "do I want this" (who it suits, the
upgrade, the catalogue of what drops, the wishlist).

Out: anything a raider does outside loot. No auto-accept, no auto-invite, no
boss timers, no gear advice beyond "suits your spec", no quest or bag
features. A request from players can reopen this; an idea from an AI cannot.

## UI rules

1. Native look first: Blizzard templates (`ButtonFrameTemplate`,
   `UIButtonTemplate`, `UISliderTemplate`), Blizzard textures and the
   game's fonts. No custom fonts, no pill buttons, no house colour scheme.
   Check every texture and atlas against Forever (`wow` MCP) before use.
2. Cut before shipping. Each new screen or panel gets a pass that asks of
   every element: would a raider miss it? Aim to remove about one in five.
3. Fresh eyes. Before a release with UI changes, someone who has never seen
   the change opens it in game and tries to do the job without help. Where
   they hesitate, the UI is wrong, not the player.

### Review candidates (not decided)

Things that may fail rule 2. Listed so the question gets asked, not cut yet:

- ~~Eight tabs~~ Done 2026-12-05: six. Versions opens from the Raid tab
  (and `/rlc versions`), Commands from the Help tab.
- The DaylightUI look toggle (removed once already, back on request).
- The opacity slider in the bottom bar.
- Stats beside History: does anyone read both?

## Performance

"No lag seen" is not a measurement. Before each release that touches events,
tickers, tooltips or bags, run the profiler probe in
[probes.md](probes.md#performance) once out of combat and once after a raid
boss (`EncounterAverageTime`), and record the numbers in the checklist.

Always-on costs to watch, by design small:

| What | Where | Cost |
|---|---|---|
| Send-queue ticker, 4 per second, also solo | `RLC_Net.lua` | token refill and a few compares |
| Attendance ticker, 60 s | `RLC_Core.lua` | roster walk while a raid is live |
| Trade-time ticker, 60 s | `RLC_Loot.lua` | returns at once with nothing owed |
| Item tooltip post-call | `RLC_Loot.lua` `annotate` | every item tooltip, everywhere |
| Bag marks on `UpdateItems` | `RLC_Loot.lua` `paintFrame` | every bag redraw |
| Roll card `OnUpdate` | `RLC_UI_Card.lua` | per frame while shown; text rebuilt once a second |
| Spec flyout `OnUpdate` | `RLC_UI.lua` | per frame while open |

Targets: `RecentAverageTime` well under 0.1 ms idle, no frame over 5 ms
outside a loot window, memory flat a minute apart.

## Code rules (hard)

From EllesmereUI's contributing rules (a Midnight + Forever addon,
`github.com/EllesmereGaming/EllesmereUI/blob/main/.github/CONTRIBUTING.md`,
read 2026-12-05). Status is this addon on that date.

| Rule | Status here |
|---|---|
| Never automate a decision the security model reserves for the player. | OK. Trade fill places items, the player clicks Trade. Master loot gives only a win the rules decided (`GiveMasterLoot` is not protected). Chat sends from event handlers (announce, `!rlc` whisper reply) check lockdown and fall back to an addon note. |
| Never write to anything Blizzard owns. | Fixed 2026-12-05: bag marks kept fields on Blizzard's bag frames and buttons; now in weak tables in `RLC_Loot.lua`. Fixed 2026-12-05: the confirm and bench-by-name prompts used `StaticPopupDialogs` / `StaticPopup_Show` (Blizzard's table and state, a known taint path) and set fields on its edit box; now our own box (`NS.Confirm`, `RLC_UI.lua`). `tests/test_load.lua` has no StaticPopup stubs, so a new use fails there. |
| Never replace a Blizzard function or method. | OK: `hooksecurefunc` only. |
| Avoid calling Blizzard Lua that stores state. | OK since 2026-12-05: `StaticPopup_Show` gone (above), `MenuUtil` dropped earlier. |
| Test under restrictions before shipping. | Open: run a raid round with the restriction CVars from the wow-addon-dev skill on (chat lockdown, encounter). Add to the in-game checklist. |
| Guard Show / Hide / SetPoint / SetSize / SetParent / SetAttribute on protected frames with `InCombatLockdown()`. | OK: the addon makes no protected frames and moves none of Blizzard's. |
| Check `IsForbidden()` before touching a tooltip or a frame you do not own. | Fixed 2026-12-05: the tooltip post-call and the bag painter check it. |
| No `COMBAT_LOG_EVENT(_UNFILTERED)`. | OK: not used. |
| Never guess an API signature or its secrecy: check the client's generated docs. | OK: rule in `CLAUDE.md` (`wow` MCP, `flavor: "forever"`). |

Also from that file:

- **Zero cost unless enabled.** A feature that is off registers no events,
  hooks or tickers. Open here: the send-queue ticker runs solo (cheap, no
  garbage), and the tooltip post-call stays registered when `/rlc tooltip`
  is off (it returns at once; the API has no unregister).
- **No per-frame allocation in hot paths.** Card text fixed 2026-12-05.
  Raid tab wish icons cached per item and the Catalogue's My spec judged
  100 items a frame (2026-12-21). Measured and left alone: `Rules.Wins`
  rebuilds in 1.8 ms at 100 saved raids; the send ticker allocates nothing.
- **ASCII only** in code and strings. Already a rule here (no em dashes).
- **Only read code you may read.** Never study, or let an AI read, another
  addon's code unless it has an open-source licence or its author said yes.
  This addon's own licence asks the same of others. Code, comments and
  docs do not name other addons as a source or comparison; a name appears
  only where our code works with that addon (BetterBags, DaylightUI).

## Learning references

For a human learning the basics. All are older than the client this addon
runs on:

- Programming in Lua, first edition (`lua.org/pil`): written for Lua 5.0;
  close to the 5.1 the game runs. Good for the language.
- WoWWiki's addon pages and wowprogramming.com: pre-2012. Good for how an
  addon is put together (`.toc`, frames, events). Their API lists are
  Classic-era globals that Forever no longer has (`GetItemInfo`,
  `GetSpecialization`); use the `C_*` forms.
- For the current API: Blizzard's generated docs (`wow` MCP, or the
  wow-ui-source clone) and warcraft.wiki.gg, the successor to WoWWiki.

## Before a public push

A working addon is not a reason to advertise it. It is for the author's
guild first. Push it wider only once the checklist at the end of `CLAUDE.md`
has been ticked in real raids.
