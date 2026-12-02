# How to use Raid Loot Controller

The simple version. For every rule in detail, see the [full guide](GUIDE.md).

## What it does

It shares out raid loot fairly, with no points to save up.

- **Everyone gets one item before anyone gets a second.**
- **Players who come most weeks roll first.**
- **You only roll on gear your class and spec can use.**

## Open it

Type `/rlc` or click the minimap button.

At the top of the window there is a **Next:** line, and one button **glows**. If you are ever lost, read the Next: line and click the glowing button.

## The tabs, left to right

The tabs are in the order you use them on a raid night.

| | Tab | What you do there |
|---|---|---|
| 1 | **Raid** | Before the raid: check your spec, reserve one item. The leader starts the raid here. |
| 2 | **Loot** | During the raid: items from each boss show here. Say you want one, then roll. |
| 3 | **History** | After the raid: who won what, every roll. |
| 4 | **Stats** | Who came to how many raids and how many items each player won. |
| 5 | **Catalogue** | Every item seen dropping, boss by boss. Star items for your wishlist. |
| 6 | **Versions** | Who in the group has the addon. |
| 7 | **Commands** | Every command, with a Run button. |
| 8 | **Help** | Questions and answers, with a search box. |

## For raiders: 4 steps

**1. Raid tab: check your spec.** Click **Confirm**, or **Change loot spec** to pick another. Pick the spec you want gear for, not the one you play tonight. A warrior who tanks sometimes but plays Fury tonight can still pick Protection.

**2. Raid tab: reserve one item (optional).** Click **Pick...** next to the reserve box. Pick an item from your wishlist, or click **Browse the Catalogue**, pick the item there and click **Reserve this**. You can also shift-click an item link into the box and click **Reserve**. Do this before the raid starts. The Raid tab lists who has not reserved yet.

**3. Loot tab: say you want an item.** After a boss dies, its loot shows up. Click an item you want and click **I want this**.

**4. Click Roll.** When the officer calls rolls, click **Roll (1-100)**. Highest roll wins.

You don't even need the window open. When an item goes up, a small **roll card** pops up with the same two buttons.

### Example night

Ann is a rogue. Before the raid she picks **Combat** as her spec and reserves a dagger.

The first boss drops a leather chest with agility. The Loot tab says **Best for: Rogue, Druid (Feral)**. Ann clicks **I want this**, then **Roll**, and rolls 82. A druid rolls 45. Ann wins the chest.

She now has her one item. For the rest of the night, she only gets more if nobody without an item wants it.

The last boss drops her reserved dagger. Ann is a regular, so her reserve still pays out as her second item. A player who is not a regular uses up their reserve with their first win.

## For the raid leader: 6 steps

**1.** Set loot to **Master Looter** (yourself or an officer with the addon).

**2. Raid tab: click New raid.** Raiders now pick specs and make reserves.

**3. Raid tab: click Start raid**, or just pull the first boss. Reserves close.

**4. After a kill:** open the loot window and click **Add from loot**. The items appear on everyone's Loot tab.

**5. Loot tab, for each item:** click **Start**, wait for people to click I want this, click **Call roll**, wait for the roll timer (15 seconds unless an officer set it longer on the Raid tab), click **Close roll**.

**6.** The addon hands the item to the winner. If it can't (loot window closed, bags full), the item goes on a "still to trade" list and glows green in your bags.

### Example

A boss drops a plate helm with strength. The leader clicks **Add from loot**, picks the helm, clicks **Start**.

Two warriors and a paladin click **I want this**. One warrior already won an item tonight, so the addon leaves that warrior out. The leader clicks **Call roll**, the other two roll, the leader clicks **Close roll**, and the higher roll gets the helm.

## The rules, with examples

**One item each.** Ben wins a ring. He can't roll on the next item while someone without an item wants it.

**If nobody without an item wants it, it is a free roll.** Nobody else wants a cloak, so it opens to everyone. Ben wins it. A free roll does not count as his item.

**Regulars roll first.** A regular came to at least 6 of the last 8 raids in this instance. Cal is a regular and Dee is new. Both want a sword. Only Cal rolls. If no regular wants it, everyone rolls, Dee included.

**One reserve each.** If only you reserved the item, it is yours when it drops, no roll. If three players reserved it, only those three roll, and regulars among them roll first.

**Gear goes to specs that use it.** A hunter can't roll on a rogue's leather (hunters wear mail), and a mage can't roll on a healing robe. The item shows who it is for as **Best for**. How that list is worked out: [Who an item is for](SPECS.md).

**Ties roll again.** If two players both roll 90, only those two roll again.

**Rolls are real.** The addon reads the game's own `/roll`, so nobody can fake a number.

## Common questions

**I don't have the addon. Can I still roll?**
Yes. Type `/roll` when rolls are called. To reserve, whisper the raid leader `!rlc reserve` and shift-click the item.

**Why can't I click I want this?**
The item is not for your class or spec, you already have an item, or you have not picked a spec yet (Raid tab).

**Someone won by mistake.**
An officer selects the item and clicks **Undo win**. The item goes back up.

**Where do I see what happened last week?**
The **History** tab. **Copy as text** gives you the results to paste into Discord.

**Something looks wrong.**
Type `/rlc report` and give the text to your raid leader or an officer, with what happened. The addon comes as is, with no support outside the guild it was made for.
