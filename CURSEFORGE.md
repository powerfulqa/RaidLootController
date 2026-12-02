<!-- CurseForge project page. Summary (one line, for the project card):
Fair raid loot for WoW: Forever without DKP. One item each before anyone gets two, regulars roll first, and every roll is the game's own /roll.
-->

Raid Loot Controller shares out raid loot in WoW: Forever without points to save up. Everyone gets one item before anyone gets a second, the players who turn up week after week roll first, and every roll is the game's own `/roll`, so nobody can fake a number.

## Getting started

Type `/rlc` or click the minimap button. The line at the top of the window always says what to do next, and the button to click glows. Try `/rlc demo` to look around a made-up raid without a group.

Everyone in the raid should have it, but it still works for players who don't: they roll with `/roll` like always.

## How a raid night goes

Before the raid, each raider checks their loot spec and can reserve one item on the Raid tab. If only you reserved it, it's yours when it drops. If three of you did, only those three roll, regulars first.

After a kill, the master looter opens the loot window and clicks Add from loot. Each item shows who it suits ("Best for: Rogue, Druid (Feral)"), raiders click I want this, the officer calls the roll, and the highest `/roll` wins. The master looter's addon hands it over. If it can't (bags full, window closed), the item goes on a still-to-trade list and glows in their bags until the trade is done.

You don't need the window open. When an item goes up, a small roll card pops up with a countdown, the rolls so far and the two buttons you need.

## The rules

- One item each before anyone gets two. After a win you can still roll, but only if nobody without an item wants it.
- Regulars roll first. Come to 6 of the last 8 raids and you roll before newcomers on anything you want.
- One soft reserve each, made before the raid starts.
- Gear goes to specs that can use it. A hunter can't roll on a rogue's leather, and a mage can't roll on a healing robe.
- Ties roll again, and only the tied players roll.
- Officers follow the same rules, and everything they do by hand goes in an officer log.

If a raider can't roll on something, a Why can't I? button tells them which rule is in the way, in one line.

## For the raid leader

Set loot to Master Looter, click New raid on the Raid tab, then Start raid (or just pull the first boss). For each item: Start, Call roll, Close roll. The Next line at the top of the window always says what to click next, and the button to click glows.

Officers can set how long the raid gets to roll (15 to 60 seconds), bench players who sit out so they keep their regular status, and undo a win given by mistake. History keeps every raid, with Copy as text for Discord, and Stats shows attendance and items won per player.

## Also in it

The Catalogue lists every drop the addon has seen, boss by boss, filled in by everyone's addon as bosses die. Turn on My spec to see what's in it for you, star items for a wishlist, and you'll get a line and a sound when one drops.

Raiders without the addon can still take part: they roll with `/roll` and reserve by whispering the host `!rlc reserve` with the item.

With DaylightUI installed, the window takes its look (`/rlc daylight` turns that off). The window resizes, its background opacity can be turned down, and `/rlc demo` fills it with a made-up raid so you can look around without a group.

## Commands

| Command | What it does |
|---|---|
| `/rlc` | Open the window |
| `/rlc demo` | Look around a made-up raid (nothing is sent or saved) |
| `/rlc reserve <item>` | Reserve an item before the raid starts |
| `/rlc timer <15-60>` | Officers: seconds to say I want this, then to roll |
| `/rlc bench <First Surname>` | Officers: bench a player who sits out |
| `/rlc report` | Copy a summary of your setup and the raid, for troubleshooting |

The Commands tab in the window lists them all with a Run button, and the Help tab answers the usual questions, with a search box.

## As is

I built Raid Loot Controller for my own guild, and that's who it's for. You're welcome to use it, but it comes as is: I don't offer support, and new features and updates follow what my guild needs.
