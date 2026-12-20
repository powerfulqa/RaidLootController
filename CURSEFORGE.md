<!-- CurseForge project page. Summary (one line, for the project card):
Fair raid loot for WoW: Forever without DKP. One item each before anyone gets two, regulars roll first, and every roll is the game's own /roll.
-->

Raid Loot Controller shares out raid loot in WoW: Forever without points to save up. Everyone gets one item before anyone gets a second, the players who turn up week after week roll first, and every roll is the game's own `/roll`, so nobody can fake a number.

## Getting started

Type `/rlc` or click the minimap button. The line at the top of the window always says what to do next, and the button to click glows. Try `/rlc demo` to look around a made-up raid without a group.

Everyone in the raid should have it, but it still works for players who don't: they roll with `/roll` like always.

## How a raid night goes

Before the raid, each raider checks their loot spec and makes a wishlist of up to 5 items. Star items in the Catalogue and they go to the raid by themselves. If only you wished for an item and it's your first win, it's yours when it's called. If three of you did, only those three roll, regulars first.

After a kill, the master looter opens the loot window and clicks Add from loot. Each item shows who it suits ("Best for: Rogue, Druid (Feral)"), raiders click I want this, the officer calls the roll, and the highest `/roll` wins. The master looter's addon hands it over. If it can't (bags full, window closed), the item goes on a still-to-trade list and glows in their bags until the trade is done.

You don't need the window open. When an item goes up, a small roll card pops up with a countdown, the rolls so far and the two buttons you need. Raiders see the Raid, Catalogue and Help tabs; More shows the rest.

## The rules

- One item each before anyone gets two. After a win you can still roll, but only if nobody without an item wants it.
- Regulars roll first. Come to 6 of the last 8 raids and you roll before newcomers on anything you want.
- A wishlist of up to 5 items per raid instance, made before the raid starts. Players who already won an item step aside for the others who wished for it.
- Gear goes to specs that can use it. A hunter can't roll on a rogue's leather, and a mage can't roll on a healing robe.
- Ties roll again, and only the tied players roll.
- Officers follow the same rules, and everything they do by hand goes in an officer log.

If a raider can't roll on something, a Why can't I? button tells them which rule is in the way, in one line.

## For the raid leader

Set loot to Master Looter, click New raid on the Raid tab, then Start raid (or just pull the first boss). For each item: Start, Call roll, Close roll. The Next line at the top of the window always says what to click next, and the button to click glows.

Officers can set how long the raid gets to roll (15 to 60 seconds), bench players who sit out so they keep their regular status, and undo a win given by mistake. History keeps every raid and gives its loot and attendance as a Discord message or CSV. It also imports raids from before the addon: paste your raid posts from Discord. Stats shows attendance and items won per player.

## Also in it

The Catalogue lists every drop the addon has seen, boss by boss, filled in by everyone's addon as bosses die. Turn on My spec to see what's in it for you, star items for a wishlist, and you'll get a line and a sound when one drops.

Raiders without the addon can still take part: they roll with `/roll` and make a wishlist by whispering the host `!rlc wish` with the item.

With DaylightUI installed, the window takes its look (`/rlc daylight` turns that off). The window resizes, its background opacity can be turned down, and `/rlc demo` fills it with a made-up raid so you can look around without a group.

## Commands

| Command | What it does |
|---|---|
| `/rlc` | Open the window |
| `/rlc demo` | Look around a made-up raid (nothing is sent or saved) |
| `/rlc groupdemo` | Group leader: run the made-up raid for your whole group, to learn it together |
| `/rlc wish <item>` | Put an item on your wishlist before the raid starts |
| `/rlc versions` | See who in your group and guild has the addon |
| `/rlc timer <15-60>` | Officers: seconds to say I want this, then to roll |
| `/rlc bench <First Surname>` | Officers: bench a player who sits out |
| `/rlc report` | Copy a summary of your setup and the raid, for troubleshooting |

The Help tab answers the usual questions, with a search box, and its Commands button lists every command with a Run button.

## FAQ

**I won an item. Why can't I roll on the next one?**
One item each before anyone gets two. You can roll again only when nobody without an item wants it. Then it opens to everyone, and that free roll doesn't count as your item (unless you could have asked for it normally and stayed quiet). Players like that also come first in the open roll, whatever the others rolled.

**My /roll didn't count.**
Only a plain `/roll` (1-100) counts, only after the officer clicks Call roll, and only your first roll on that item. Rolled 1-1000 by mistake? Roll again.

**Two of us rolled the same number.**
Only the tied players roll again. If they don't, the roll opens up after the timer, so nobody can hold an item up.

**A boss was pulled while we were rolling.**
Rolls can't be called or closed during a fight, and a roll open at the pull is wiped afterwards. Everyone rolls again.

**How do I become a regular?**
Be at 6 of the last 8 raids in that instance, in the group and online for 75% of the night. Bench counts. Only nights with 10 or more players there count, and two sessions the same night count as one night. If most of the raid goes home, the clock stops, so staying late never costs you.

**I'm a regular, but the addon says I'm not.**
Regulars come from the raid host's saved history. Have your usual raid leader host the raid.

**My wish didn't pay out.**
You have to be in the group, and the item has to suit your loot spec. If you already won an item, other wishers without one roll first. If you are the only wisher, it goes up like any item. If every wisher has won one, you all roll.

**My wish was refused: "No item has that ID."**
The number you typed isn't a real item. Shift-click the item into the box, pick it from your wishlist with Pick..., or find it in the Catalogue and click Wish.

**Three of us wished for the same item.**
Only you three roll. Players without an item go first, then regulars. If that leaves one of you, it's theirs with no roll, and the Loot tab says so.

**The addon picked the wrong spec for me.**
Your loot spec is the spec you want gear for, not the one you play tonight. Fix it on the Raid tab before wishlists close. After that only an officer can change it.

**Why can warriors and rogues roll on my bow?**
An agility bow suits all three classes. A bow with ranged attack power on it is for hunters alone. The item's Best for line shows who.

**A win was undone. Does the second-highest roll get it?**
No. The item goes back up and everyone rolls again.

## For the raid leader: things to know

- Use Master Looter. On group loot the game's own Need/Greed rolls come first.
- The master looter needs the addon, and should be the host or an officer.
- Options... > Versions on the Raid tab shows who in the group has the addon. Whisper link sends the download to the ones who don't.
- Bound items can be traded only for a short time after the drop. Anything not handed over goes on a still-to-trade list that glows in the giver's bags, with a warning when 20 minutes are left.
- Players without the addon have no loot spec. Set theirs with Set spec on the Raid tab.
- Only the raid host can end the raid. End raid then New raid wipes every lock and reopens wishlists, so only do it for a new night.
- Start the raid inside the instance if you can, so the right regulars are picked straight away.
- Undo win takes a win back, and Start puts the item up again. A wished item goes back on its winner's wishlist, so to give it to someone else, use Give to player. Everything officers do by hand is in the officer log on the History tab.

## As is

I built Raid Loot Controller for my own guild, and that's who it's for. You're welcome to use it, but it comes as is: I don't offer support, and new features and updates follow what my guild needs.
