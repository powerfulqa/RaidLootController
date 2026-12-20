# Raid Loot Controller

[![Download Latest](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fpowerfulqa%2FRaidLootController%2Fbadge-data%2Fversion.json&style=for-the-badge&color=orange)](https://github.com/powerfulqa/RaidLootController/releases/latest/download/RaidLootController.zip)
[![Downloads (this release)](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fpowerfulqa%2FRaidLootController%2Fbadge-data%2Flatest.json&style=for-the-badge&color=blue)](https://github.com/powerfulqa/RaidLootController/releases/latest)
[![Downloads (lifetime)](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fpowerfulqa%2FRaidLootController%2Fbadge-data%2Fdownloads.json&style=for-the-badge&color=blue)](https://github.com/powerfulqa/RaidLootController/releases)
[![Licence](https://img.shields.io/badge/Licence-Source--Available-blue?style=for-the-badge)](LICENSE)

Fair raid loot for **WoW: Forever** (interface 16001), without DKP.

Loot rewards the time you give, not points you save up. Everyone gets one item before anyone gets two, and the players who turn up week after week roll first.

## Guides

| Read this | When |
|---|---|
| **[How to use it](docs/HOW_TO_USE.md)** | New to the addon. The simple version, step by step, with examples. |
| **[The full guide](docs/GUIDE.md)** | Every rule, who can roll, the catalogue and all commands. |
| **[Who an item is for](docs/SPECS.md)** | Someone asks why a class or spec can or can't roll on an item. |
| **[Why the rules are fair](docs/FAIRNESS_AUDIT.md)** | How the rules were tested against players trying to game them. |
| **[Changelog](CHANGELOG.md)** | What changed in each version. |

In game, the **Help** tab answers the same questions, with a search box.

## Install

- **CurseForge:** [Raid Loot Controller](https://www.curseforge.com/wow/addons/raid-loot-controller) in the CurseForge app, filed under WoW: Forever. It updates like your other addons.
- **Windows:** download **[Install-RaidLootController.bat](https://github.com/powerfulqa/RaidLootController/releases/latest/download/Install-RaidLootController.bat)** and double-click it. If Windows asks, click **Run**.
- **Mac or Linux:** download **[install-raidlootcontroller.command](https://github.com/powerfulqa/RaidLootController/releases/latest/download/install-raidlootcontroller.command)** and run `bash ~/Downloads/install-raidlootcontroller.command`.
- **By hand:** unzip **[RaidLootController.zip](https://github.com/powerfulqa/RaidLootController/releases/latest/download/RaidLootController.zip)** into `World of Warcraft\_forever_\Interface\AddOns`.

The installer finds WoW: Forever and keeps your settings and loot history. To update, run it again, then `/reload`. If it can't find the game, paste the game folder when it asks (Battle.net, WoW: Forever, gear menu, **Show in Explorer**).

## The rules in short

- **One item each before anyone gets two.** Winning an item locks you for the rest of the raid.
- **Regulars roll first.** Come to 3 of every 4 raids and you roll before everyone else.
- **A wishlist of up to 5 items** per raid instance, made before the raid starts.
- **Rolls are the game's own `/roll`**, so nobody can fake a number.
- **Items go to specs that can use them.** A hunter can't roll on a rogue's leather. [How that is decided](docs/SPECS.md).
- **Officers follow the same rules**, and everything they do by hand is logged.

## For raiders

1. Type `/rlc`, click the minimap button, or set a key under Key Bindings, AddOns.
2. Read the **Next:** line at the top and click the glowing button.

That is all. Raiders see **Raid**, **Catalogue** and **Help**. **More** shows Loot, History and Stats. Before the raid you can make a wishlist on the **Raid** tab. When an item you can use comes up, click **I want this** on the roll card, then **Roll**.

You don't even need the window open: when an item goes up, a small **roll card** pops up with the item, a countdown bar, everyone in the roll (best roll first, players still to roll dimmed) and the same two buttons. It closes a few seconds after the win. Closed it with the X? Open the window and it comes back. `/rlc card` turns it off.

No addon? You can still roll with `/roll`, and make a wishlist by whispering the host `!rlc wish <item or ID>`.

## For the raid leader

1. Set loot to **Master Looter** (yourself or an officer, with the addon).
2. `/rlc`, **Raid** tab, **New raid**. Raiders make their wishlists, and **Ask for wishlists** nudges them.
3. **Start raid**, or pull the first boss.
4. After a kill, open the loot window and click **Add from loot**.
5. Pick an item: **Start**, then **Call roll**, then **Close roll**. The addon works out who may roll and who won.
6. The master looter's addon hands the item to the winner. Anything it can't hand over goes on a "still to trade" list.

**Options...** > **Versions** on the Raid tab shows who has the addon; **Copy list** gives that as text to take attendance.

> Without Master Looter the game's own Need/Greed rolls come first, and the addon only gets an item if everyone passes.

## Also in the box

- **History** of every raid, with an officer log. Attendance and loot go out as a **Discord** message or **CSV**, and **Import raids** brings in raids from before the addon, from your Discord raid posts or a sheet.
- **Stats:** attendance and items won per player, to check loot is spread fairly.
- **Roll card:** pops up for each item up for rolls, with a countdown and the live list of rolls.
- **Catalogue:** every drop the addon has seen, by instance and boss, in foldable 5-man to 40-man sections. Star items for a **wishlist** and get told when one drops.
- **Item tooltips:** who wished for an item, which boss drops it, whether it is on your wishlist, when you last won one.
- **Versions:** who in your group or guild has the addon, and which version.
- **Help** tab with search, and **Commands** on it with a Run button for each command.
- Takes the **DaylightUI** look when DaylightUI is installed (`/rlc daylight` turns it off).

## Try it

Type `/rlc demo` to fill the window with a made-up raid and click around without one. `/rlc demo` again turns it off.

To show it to a few people, group up and have the leader type `/rlc groupdemo`. Everyone in the group with the newest version is asked to join the same made-up raid. The leader asks for wishlists and you star items, then the leader starts the raid, and you say I want this, roll and win together. Real raids and saved data are left alone.

## FAQ

### Rolling and winning

**I won an item. Why can't I roll on the next one?**
One item each before anyone gets two. You can roll again on an item only when nobody without an item wants it: then it opens to everyone.

**Does a free roll count as my item?**
No. Winning an item that was open to everyone doesn't lock you. The exception: if you could have asked for it normally and stayed quiet so it would open, the win counts. And in an open roll, players without an item it suits come first, whatever anyone else rolled.

**My `/roll` didn't count. Why?**
Only a plain `/roll` (1-100) counts, only after the officer clicks **Call roll**, and only your first roll on that item. Rolls from players outside the group are ignored. The addon tells you which one it was.

**Two of us rolled the same number.**
All rolls are wiped and only the tied players roll again.

**My `/roll 1-1000` didn't count. Can I roll again?**
Yes. A roll outside 1-100 is not kept, so roll again with a plain `/roll`.

**I disconnected during a roll. Does my roll count?**
Yes, if you are still in the group when the roll closes. A player who left the group drops out.

**The tied player won't roll again.**
After the roll timer, the roll opens to everyone who may roll on the item. The same goes for a regulars-first or wishlist roll nobody in it rolled in. Nobody can hold an item up by not rolling.

**A win was undone. Does the second-highest roll get it?**
No. The item goes back up from the start and everyone who may roll rolls again, the old winner included. History keeps the old rolls.

**Why can warriors and rogues roll on my bow?**
A bow with agility suits all three classes. A bow with ranged attack power on it is for hunters alone. The item's **Best for** line shows who.

**A boss was pulled while we were rolling.**
Rolls can't be called or closed during a boss fight, and a roll that was open at the pull is wiped after the fight. Everyone who could roll rolls again.

**Why did only some players get to roll?**
Regulars who want an item roll first, on wishlist items too. If none of them want it, everyone rolls. **Why can't I?** on the Loot tab or the roll card names the rule in one line.

### Regulars and attendance

**How do I become a regular?**
Be at 6 of the last 8 raids in that instance. You count as at a raid if you were in the group and online for most of it (75% of the time it was live). Bench counts as being there. A wishlist on its own doesn't.

**Which raids count?**
Only nights with 10 or more players there in person. Raids started within 12 hours of each other count as one night.

**Does a short second raid the same night count?**
Raids in the same instance within 12 hours count as one night, and you need 75% of the whole night. Ten minutes in a second session is ten minutes of the night. A raid ended and started again tonight does not count toward tonight's regulars.

**The raid was left running after most of us logged off. Does that cost me?**
No. The attendance clock stops while fewer than half of the raid's recent players are online.

**I'm a regular in my guild, but the addon says I'm not.**
Regulars are worked out from the raid host's saved history. A host who missed earlier raids, or a new install, may not know you yet. Have the usual raid leader host the raid.

### Wishlists

**When do wishlists close?**
At the raid start, when the first item is put up, or at the first boss pull, whichever comes first. You can change your wishlist until then.

**My wish didn't pay out.**
A wish only counts if you are still in the group and the item still suits your loot spec. If you already won an item, other wishers without one roll first. If you are the only wisher, it goes up like any item. If every wisher has won one, you all roll. **Not interested** on a wished item takes it off your list.

**If two copies of my wished item drop, do I get both?**
No. Winning the first takes it off your list. The second goes to the other players who wished for it, or is rolled for as usual.

**Three of us wished for the same item.**
Only you three roll for it. Players without an item go first, then regulars before others. If that leaves one of you, the item is theirs with no roll.

**A wished item went by without a roll.**
Only one player who wished for it could take it (or only one regular among them was here), so it went straight to them. The raid is told why in chat, and the Loot tab and the roll card say "no roll".

**The raid host left an item off my wishlist.**
Their copy didn't know the item, or it doesn't suit your loot spec. The rest of your list still counts, and the host's addon tells you which item it left off.

### Specs

**The addon picked the wrong spec for me.**
Your loot spec is the spec you want gear for, not the one you play tonight. Confirm or change it on the Raid tab before wishlists close. After that, only an officer can change it, and not while you have a wishlist.

**I joined late with no spec. Can I pick one now?**
Between items, yes: the addon sends it once the item that is up is done. Until you have a spec, a free roll your class could have asked for counts as your item.

**Who gets librams, idols and tier tokens?**
Librams go to paladins, idols to druids, totems to shamans, all specs. Tier tokens follow their "Classes:" line. An item no spec takes shows **Best for: nobody** and is a free roll for everyone. An item with defense on it is a tank item, whatever else is on it.

**Why can't a hunter roll on this sword, or a mage on this robe?**
Items go to the specs that use them, by armour type, weapon type and stats. The item's **Best for** line shows who. If none of them want it, it opens to everyone. The full rules are in [Who an item is for](docs/SPECS.md).

### Gotchas for the raid leader

- **Use Master Looter.** On group loot or Need/Greed the game's own rolls happen first, and the addon only gets an item if everyone passes.
- **The master looter needs the addon** to hand items out. Items are given automatically only when the raid host leads the group or is the master looter.
- **Bound items can be traded only for a short time after the drop.** Anything the addon couldn't give goes on the "still to trade" list and glows in the giver's bags, and the giver gets a warning when 20 minutes of trade time are left.
- **Players without the addon have no loot spec.** They roll only on items that suit every spec of their class. Set their spec with **Set spec** on the Raid tab.
- **Mistakes can be undone.** **Undo win** takes a win back; **Start** puts the item up again. A wish it used goes back on the winner's list, so Start gives it to them again: use **Give to player** to give it to someone else. A player who asked for the item that is up keeps their spec and lock until it is done. Everything an officer does by hand is in the officer log on the History tab.
- **A raid not hosted by the group leader** is marked (unverified) in History.
- **End raid then New raid wipes every lock.** Everyone can win again, and wishlists reopen. Only do it for a new night or when the host has to change. Only the raid host can end the raid.
- **The still-to-trade list lives on the giver's copy.** It survives a `/reload` and a disconnect, but it doesn't move to a new master looter. Use a master looter who is the host or an officer, so their gives are marked delivered.
- **Start raid inside the instance** if you can. Started outside, the regulars are picked once the host is inside.

## As is

I built Raid Loot Controller for my own guild, and that's who it's for. You're welcome to use it, but it comes as is: I don't offer support, and new features and updates follow what my guild needs.

## Development

Run the tests with Lua 5.1, as the game and CI do (Lua 5.5 refuses a loop in the raid sim):

```
lua5.1 tests/test_rules.lua       # rules suite
lua5.1 tests/test_raid_sim.lua    # a raid night with cheaters, plus 8 weeks of fairness numbers
lua5.1 tests/test_catalog.lua     # catalogue data and sync merge
lua5.1 tests/test_specs.lua       # which specs an item suits
lua5.1 tests/test_demo.lua        # demo mode builds cleanly
lua5.1 tests/test_load.lua        # every file loads with the game stubbed, every tab draws
luacheck *.lua tests/*.lua        # 0 warnings
stylua --check *.lua tests/*.lua
for f in RLC_*.lua; do luac5.1 -p $f; done   # syntax and the 200-locals limit
```

CI runs all of these on every push. Releases: see [CHANGELOG.md](CHANGELOG.md) and the release steps in CLAUDE.md. A release tag also uploads the zip to CurseForge; the project page text lives in [CURSEFORGE.md](CURSEFORGE.md).

- The installers live in [tools/install/](tools/install/); the release build joins the `.bat` and `.ps1` into one file.
- What is still unmeasured in the game, and the `/dump` probes to check it: the checklist at the end of CLAUDE.md and [docs/probes.md](docs/probes.md).

See [CLAUDE.md](CLAUDE.md) for the code map and the rules for working here.

AI coding tools: read [AGENTS.md](AGENTS.md) first.

## Licence

Raid Loot Controller is source-available under its own licence. You may use it, pass on untouched copies (addon packs included) and change your own copy for your own use. You may not share a changed copy, publish a fork or reuse its code in another addon; send fixes and features as pull requests instead. The author credit and the `LICENSE` file must stay intact. Releases up to v0.9.0 stay under the earlier attribution licence. It may not be used to train or feed AI models, or copied or ported elsewhere by AI agents. The [LICENSE](LICENSE) file has the full terms.
