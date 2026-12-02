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
- **One soft reserve each**, made before the raid starts.
- **Rolls are the game's own `/roll`**, so nobody can fake a number.
- **Items go to specs that can use them.** A hunter can't roll on a rogue's leather. [How that is decided](docs/SPECS.md).
- **Officers follow the same rules**, and everything they do by hand is logged.

## For raiders

1. Type `/rlc`, click the minimap button, or set a key under Key Bindings, AddOns.
2. Read the **Next:** line at the top and click the glowing button.

That is all. The tabs run left to right in the order a raid night uses them: **Raid**, **Loot**, **History**, then the extras. Before the raid you can reserve one item on the **Raid** tab. When an item you can use comes up, click **I want this**, then **Roll**.

You don't even need the window open: when an item goes up, a small **roll card** pops up with the item, a countdown bar, everyone in the roll (best roll first, players still to roll dimmed) and the same two buttons. It closes a few seconds after the win. `/rlc card` turns it off.

No addon? You can still roll with `/roll`, and reserve by whispering the host `!rlc reserve <item or ID>`.

## For the raid leader

1. Set loot to **Master Looter** (yourself or an officer, with the addon).
2. `/rlc`, **Raid** tab, **New raid**. Raiders make their reserves.
3. **Start raid**, or pull the first boss.
4. After a kill, open the loot window and click **Add from loot**.
5. Pick an item: **Start**, then **Call roll**, then **Close roll**. The addon works out who may roll and who won.
6. The master looter's addon hands the item to the winner. Anything it can't hand over goes on a "still to trade" list.

The **Versions** tab shows who has the addon; **Copy list** gives that as text to take attendance.

> Without Master Looter the game's own Need/Greed rolls come first, and the addon only gets an item if everyone passes.

## Also in the box

- **History** of every raid, with an officer log, and **Copy as text** for Discord.
- **Stats:** attendance and items won per player, to check loot is spread fairly.
- **Roll card:** pops up for each item up for rolls, with a countdown and the live list of rolls.
- **Catalogue:** every drop the addon has seen, by instance and boss, in foldable 5-man to 40-man sections. Star items for a **wishlist** and get told when one drops.
- **Item tooltips:** who reserved an item, which boss drops it, whether it is on your wishlist, when you last won one.
- **Versions:** who in your group or guild has the addon, and which version.
- **Help** tab with search, and a **Commands** tab with a Run button for each command.
- Takes the **DaylightUI** look when DaylightUI is installed (`/rlc daylight` turns it off).

## Try it

Type `/rlc demo` to fill the window with a made-up raid and click around without one. `/rlc demo` again turns it off.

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
