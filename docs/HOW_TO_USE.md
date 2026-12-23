# How to use Raid Loot Controller

The simple version. For every rule in detail, see the [full guide](GUIDE.md).

## What it does

It shares out raid loot fairly, with no points to save up.

- **Everyone gets one item before anyone gets a second.**
- **Players who come most weeks roll first.**
- **You only roll on gear your class and spec can use.**

## Open it

Type `/rlc` or click the minimap button.

At the top of the window there is a **Next:** line, and one button **glows**. If you are ever lost, read the Next: line and click the glowing button. When an item is up, the roll card holds your buttons.

## The tabs, left to right

The tabs are in the order you use them on a raid night. Raiders see **Raid**, **Catalogue** and **Help**: **More**, beside them, shows Loot, History and Stats too. Raid leaders, assistants and officers see all six.

| | Tab | What you do there |
|---|---|---|
| 1 | **Raid** | Before the raid: check your spec, make your wishlist. The leader starts the raid here, and **Versions** (in **Options...** during a raid) shows who has the addon. |
| 2 | **Loot** | During the raid: items from each boss show here, with who each is for. Raiders say they want one and roll on the roll card. |
| 3 | **History** | After the raid: who won what, every roll. |
| 4 | **Stats** | Who came to how many raids and how many items each player won. |
| 5 | **Catalogue** | Every item seen dropping, boss by boss. Star items for your wishlist. |
| 6 | **Help** | Questions and answers, with a search box. **Commands** lists every command with a Run button. |

## For raiders: 4 steps

**1. Raid tab: check your spec.** Click **Confirm**, or **Change loot spec** to pick another. Pick the spec you want gear for, not the one you play tonight. A warrior who tanks sometimes but plays Fury tonight can still pick Protection.

**2. Raid tab: make your wishlist (optional, up to 5 items).** In the Catalogue, pick an item and click **Wish**: its star is your wishlist. Your stars for a raid's instance go to the raid by themselves. On the Raid tab you can also shift-click an item link into the box, or click **Pick...** for one of your stars. Do this before the raid starts. The Raid tab lists who has no wishlist yet.

**3. Roll card: say you want an item.** After a boss dies, a small card pops up for each item. Click **I want this**. On an item from your wishlist you are in already: **Not interested** takes it off your list.

**4. Click Roll.** When the officer calls rolls, click **Roll (1-100)** on the card, or type `/roll`. Highest roll wins.

The card pops up with the window closed too. Closed it with the X? Open the window and it comes back.

### Example night

Ann is a rogue. Before the raid she picks **Combat** as her spec and wishes for a dagger.

The first boss drops a leather chest with agility, **Best for: Rogue, Druid (Feral)** (the Loot tab, under **More**, shows who an item is for). Ann clicks **I want this**, then **Roll**, and rolls 82. A druid rolls 45. Ann wins the chest.

She now has her one item. For the rest of the night, she only gets more if nobody without an item wants it.

The last boss drops her dagger. Nobody else wished for it, and Ann has already won an item, so it goes up like any item: players without an item who want it come first. If none of them do, it opens to everyone it suits, and Ann may roll. A win would be her second item.

## For the raid leader: 6 steps

**1.** Set loot to **Master Looter** (yourself or an officer with the addon).

**2. Raid tab: click New raid.** Name it after the instance (MC, BWL), so stars reach wishlists before you zone in. Raiders now pick specs and make their wishlists. Click **Ask for wishlists** to nudge everyone (once a minute): raiders with no list get a window of the raid's drops to star.

**3. Raid tab: click Start raid**, or just pull the first boss. Wishlists close.

**4. After a kill:** open the loot window and click **Add from loot**. The items appear on everyone's Loot tab.

**5. Loot tab, for each item:** click **Start**, wait for people to click I want this, click **Call roll**, wait for the roll timer (15 seconds unless an officer set it longer on the Raid tab), click **Close roll**.

**6.** The addon hands the item to the winner. If it can't (loot window closed, bags full), the item goes on a "still to trade" list and glows green in your bags.

### Example

A boss drops a plate helm with strength. The leader clicks **Add from loot**, picks the helm, clicks **Start**.

Two warriors and a paladin want it. One warrior already won an item tonight, so only the other two can ask: they click **I want this**. The leader clicks **Call roll**, they roll, the leader clicks **Close roll**, and the higher roll gets the helm.

## The rules, with examples

**One item each.** Ben wins a ring. He can't roll on the next item while someone without an item wants it.

**If nobody without an item wants it, it is a free roll.** Nobody else wants a cloak, so it opens to everyone. Ben wins it. A free roll does not count as his item.

**Regulars roll first.** A regular came to at least 6 of the last 8 raids in this instance. Cal is a regular and Dee is new. Both want a sword. Only Cal rolls. If no regular wants it, everyone rolls, Dee included.

**Wishlists.** If only you wished for an item and it is your first win, it is yours when the officer calls it, no roll. If three players wished for it, only those three roll, and regulars among them roll first. If you already won an item, other wishers without one roll first. If you are the only wisher, it goes up like any item. If every wisher has won one, you all roll. Changed your mind? Click **Not interested** when the item comes up and it leaves your list.

**Gear goes to specs that use it.** A hunter can't roll on a rogue's leather (hunters wear mail), and a mage can't roll on a healing robe. The item shows who it is for as **Best for**. How that list is worked out: [Who an item is for](SPECS.md).

**Ties roll again.** If two players both roll 90, only those two roll again.

**Rolls are real.** The addon reads the game's own `/roll`, so nobody can fake a number.

## Common questions

**I don't have the addon. Can I still roll?**
Yes. Type `/roll` when rolls are called. To make a wishlist, whisper the raid host (who posted "New raid started" in raid chat) `!rlc wish` and shift-click the item. `!rlc clear` empties it.

**Why can't I click I want this?**
The item is not for your class or spec, you already have an item, someone wished for it (then only the players who wished for it roll), or you have not picked a spec yet (Raid tab). Click **Why can't I?** on the roll card or the Loot tab: it names the rule. Click it five times in a row for a window that explains it in full: who the item suits and why, the loot rules, and links to the files they live in.

**Someone won by mistake.**
An officer selects the item and clicks **Undo win**, then **Start** to put it up again. A wished item goes back on its winner's wishlist, so Start gives it to them again: to give it to someone else, use **Give to player**.

**Where do I see what happened last week?**
The **History** tab. **Discord** gives you the results to paste into Discord.

**Something looks wrong.**
Type `/rlc report` and give the text to your raid leader or an officer, with what happened. The addon comes as is, with no support outside the guild it was made for.
