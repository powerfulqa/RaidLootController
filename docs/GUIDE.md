# Raid Loot Controller: the full guide

The detail behind the [README](../README.md): every rule, who can roll, how specs are matched, the loot catalogue and all commands. New to the addon? Start with [How to use it](HOW_TO_USE.md). In game, the **Help** tab answers the same questions with a search box.

## How a raid runs

1. The raid leader sets loot to **Master Looter**, opens `/rlc`, goes to **Raid** and clicks **New raid**. Name the raid after its instance (MC, BWL) in the box beside it, so stars reach wishlists before anyone zones in; otherwise the raid learns its instance once you are inside.
2. Raiders make their wishlist on the **Raid** tab, up to 5 items. They star items in the Catalogue (**Wish**), or shift-click a link into the box, type an item ID or a name, or pick a star with **Pick...**. A name works when the Catalogue has it or the game knows the item (you have seen its link or tooltip); otherwise use the item ID. The stars for a raid's instance go to the raid by themselves. The Raid tab lists who has no wishlist yet. The raid's officers, the host, and the group's leader or assistants can click **Ask for wishlists** (once a minute; the asker gets a line saying it went out): raiders with no list get a window of the raid's drops to star.
3. The leader clicks **Start raid**, or the first boss pull starts it. Wishlists are now closed.
4. A boss dies. The master looter opens the loot window and clicks **Add from loot** (or drops an item from their bags on the window). The items appear on the **Loot** tab for everyone.
5. An officer picks an item and clicks **Start**. Raiders who can use it click **I want this**, on the Loot tab or on the [roll card](#the-roll-card) that pops up.
6. The officer clicks **Call roll** (not during a boss fight). The addon works out who rolls: see [Who can roll](#who-can-roll).
7. Raiders click **Roll (1-100)**. Rolls show up live, on the Loot tab and the roll card.
8. The officer clicks **Close roll**, after the roll timer (15 seconds, or up to 60 if an officer set it in **Options...** on the Raid tab). The highest roll wins. A tie makes only the tied players roll again.
9. The master looter's addon gives the winner the item straight from the loot window. If the window is closed, the item goes on the giver's "still to trade" list, glows green in their bags, and is put in the trade window the next time they trade the winner. History then marks it delivered.

Notes:

- If loot is not on Master Looter and an added item is not in the adder's bags, the addon warns that whoever looted it must trade it.
- If a boss is pulled during a roll, the rolls are wiped after the fight and everyone rolls again.
- The addon gives items by master loot only when the raid host leads the group or is the master looter.
- Once the raid ends, the Loot tab empties. The night's loot and wins are in **History**.
- When two groups join into one raid, each keeps its own raid until the group leader clicks **New raid**. Until then the host and the leader get a warning in chat. Wins and wishlists from before the merge do not carry over.
- If the raid host leaves or disconnects for the night, the group leader clicks **New raid** on the Raid tab. It asks first: the raid running ends for everyone and goes to History, and a new one opens for wishlists.

## The rules

**One item each.** Winning an item locks you for the rest of the raid. An officer can **Unlock** a player on the Raid tab.

**Free rolls don't count.** If nobody without an item wants an item, it opens to everyone. Winning it does not lock you, if you already had an item or it was off-spec for you. If you could have asked for it normally, it counts: staying quiet on **I want this** does not buy a free first item. In the open roll such a player comes first, whatever the others rolled.

**Regulars and attendance**

- A regular was at 75% of the last 8 raids in this instance (3 of every 4).
- When regulars want an item that suits them, only they roll first. If none do, everyone rolls.
- The raid host's addon checks the group every minute. You count as at a raid if you were in the group and online for 75% of the time it was live.
- The clock stops while fewer than half of the raid's recent players are online, so a raid left running after most have gone costs nobody.
- A raid ended and started again tonight does not count toward tonight's regulars.
- Officers can mark a player **Bench**, which counts as present.
- A night counts only if 10 or more players were there in person (bench not counted). Raids within 12 hours of the night's first start, in the same instance, count as one night, and presence is judged on the whole night: a short second session does not count as the night, and two small parties do not add up to a raid.
- Regulars come from the instance the raid is in. A raid started outside picks them once the host is inside.
- A wishlist alone is not attendance.

**Wishlists**

- Up to 5 items each, per raid instance: your Catalogue stars. Each star is checked against your class and loot spec when you make it, and again when the item comes up.
- Wishlists close at the raid start, when the first item is added, or when the first boss is pulled, whichever comes first.
- If you alone wished for an item and it is your first win, it is yours when the officer calls it, with no roll, and the raid is told why. If several players wished for it, only they roll: those without an item first, then regulars before others. If only one of those can take it, it is theirs with no roll.
- A wish only pays out to someone still in the group.
- Winning a wished item takes it off your list. If you already won an item, other wishers without one roll first. If you are the only wisher, it goes up like any item. If every wisher has won one, you all roll.
- Changed your mind? **Not interested** on a wished item takes it off your wishlist, and the host leaves you out of it. Unstarring it in the Catalogue once wishlists are closed does not change tonight's list.

**Officers.** The raid leader (or an assistant) hosts the session and can make other players officers. Officers put items up, call and close rolls, open an item to everyone, change who may roll, give an item by hand, remove an item, undo a win, unlock players and mark bench. Only the raid host ends the raid. Officers can't:

- open an item while someone without an item wants it, has rolled on it or is in a tie for it, or give items to players outside the group;
- open a wished item while one of its wishers is here, or before **Call roll** has let others ask for it;
- lock a player, or change their spec, once they asked for the item that is up;
- call a roll the moment one regular asks for an item (the other regulars get the interest wait to ask too);
- change the roll timer while a roll is open;
- unlock, change a spec or change **Who can roll** while a roll is open;
- close a roll before the roll timer runs out, 15 seconds or more (a tie reroll or regulars-first pass may close once every player in it rolled);
- give an item by hand, or undo a win, while a roll is open;
- call or close a roll during a boss fight;
- change the spec of a player holding a wish once wishlists close.

**The officer log** on the History tab keeps the evidence: every item given by hand, win taken back, removed item, lock, unlock, bench, spec change, closed or wiped roll, delivery, master loot given to someone other than the winner (each player once, up to three per item), and the raid's start and end. Gives, take-backs, closes, removals and unlocks are never pushed out by a flood of other entries, and a resync from the host never shortens your log. A spec or **Who can roll** change that changes nothing writes no line, and the bench keeps one line per player (benched and unbenched again leaves none), so repeats can't push older lines out.

### Who can roll

| Item is | Who can want it and roll |
|---|---|
| For players without an item (default) | Everyone who has not won an item yet |
| Open to everyone | Everyone, including players who already won |
| Wished (on wishlists) | Only the players who wished for it and are still in the group: those without an item first, regulars among them first. If every wisher has won an item, they all roll; a lone wisher who has won one gets no head start |
| Wanted by a regular | First pass: only the regulars who want it |
| Limited to specs | The above, limited to the specs it suits |

- Any eligible player's `/roll 1-100` counts while rolls are open, even without clicking **I want this**, so players without the addon can take part.
- Rolls from players who left the group don't count.
- A tie wipes all rolls and only the tied players roll again. In a tie or a first pass, a player who already has an item can't win a second.
- A roll limited to some players (regulars first, wishers first, a tie) that none of them rolled in widens after the roll timer: to every wisher the item suits, else to everyone who may roll. Nobody can hold an item up by not rolling.

## Specs: who an item is for

When an item is added, the addon works out which specs it suits:

- **Armor:** only the heaviest type a class wears. Hunters and shamans take mail and warriors and paladins take plate (from level 40 items). Cloaks, rings, necks, trinkets and off-hands have no armor rule.
- **Weapons:** only specs that use that weapon type. Daggers, for example, are not a hunter weapon.
- **Stats:** the spec must want the item's stats. A caster staff never goes to a hunter, and agility mail never goes to an elemental shaman. Healing gear goes to healers and spell damage gear to casters ("damage and healing" suits both). Ranged attack power is for hunters, feral attack power for cat and bear. Defense and block make tank gear; dodge or parry alone does not. `Equip:` and `Use:` lines are read, hit and crit included.

Every rule, with full tables and worked examples: [How the addon decides who an item is for](SPECS.md).

The Loot tab shows the result as "Best for". Only those specs can click **I want this** and roll. If none of them wants the item, it opens to everyone. Gear no spec takes (strength plate under level 40, say) shows "Best for: nobody" and opens to everyone. In that open roll, players without an item it suits come first, whatever anyone else rolled.

**Your loot spec** is the spec you want gear for, not the one you play tonight (an off-tank in dps spec still loots as a tank).

- The addon guesses it from your talents (the tree with the most points). **Confirm** it once on the Raid tab, or pick another with **Change loot spec**. Feral druids pick cat or bear. It is saved per character.
- You need a loot spec before you can say **I want this** on an item limited to some specs.
- You can change it until wishlists close. After that only an officer can (not while a roll is open, and not for a player holding a wish).
- A spec first picked after the raid started counts between items, not while an item is up. It, and no spec at all, is judged by class only on items open to everyone: a win your class could have asked for counts as your item.
- Players without the addon have no loot spec, so they can roll only on items that suit every spec of their class. An officer can set their spec with **Set spec**.

Officers can:

- change who may roll with **Who can roll** (Suggested, Any spec, or tick specs by hand);
- set a player's spec with **Set spec**;
- take a mistaken win back with **Undo win**. The item waits for **Start** again, the winner is unlocked (unless they hold a free win they could have asked for normally, or hold a free win and have left the group, or an officer locked them by hand), and a wish it used goes back on their list (if it has room), so Start gives it to them again: to give it to someone else, use **Give to player**. History keeps the old winner and rolls.

## Tools

- **Always a next step.** The button you need next glows, and the **Next:** line says it in words.
- **Delivery tracking.** Items still to trade are listed on the Raid tab, with the trade time left on bound items, and glow green in the giver's bags. A master loot give that fails (full bags, unique item, out of range) goes on that list too.
- **Upgrade info.** Hold Shift on an item to compare it with your own gear. When you click **I want this**, the addon sends what you wear in that slot, so officers can hover your name to see your item level and the stat change. No scores: officers judge.
- **Raid history.** Every raid is saved: who got what and how (roll, open roll, wishlist, given), every roll, who wanted it, removed items and wins taken back. **Discord** gives a raid's loot and who was there (present, bench, part of the raid) to paste into Discord; a long raid comes in parts under 2000 characters, one per click. **CSV** gives the same for a spreadsheet, one row per player and per item won (Shift-click: every raid). **Import raids...** adds raids played before the addon. Paste your raid posts from Discord as they are ("10-man Team, Molten Core attendance, Thu 12/17/26", class lines, then "Thu 12/17, Molten Core" and one line per item): loot goes to the raid of the same date and place, loot marked like -Disenchanted- or -sold- is nobody's win, and an item the addon has never seen keeps its name without a link. A sheet works too: Date, Raid and Player columns are enough; Kind (present, bench, part, won), Item ID or Item, How (roll, free roll, wishlist or given) and Roll add the rest. It shows what it will add before saving and leaves out a day History already has a raid. Imported raids named as the game names the raid (or MC, BWL, Naxx) count toward regulars; import on the host's copy, since regulars come from the host's History. The Help tab has an example post. A raid not hosted by the group leader is marked (unverified).
- **Stats.** Every player from your saved raids: attendance, items won, free rolls and their last win.
- **Versions** (`/rlc versions`, or the top right of the Raid tab for leaders, assistants and officers: **Versions** with no raid running, **Options...** > **Versions** during one). Every player known to have the addon, with their version and whether they are in your group. **Check again** asks your group and your guild, and every copy from this version on answers. **Copy list** gives the group's as text, to take attendance. **Whisper link** (leader and assistants) whispers the download link to group members without the addon, five per click, each player once a day.
- **Roll card.** A small card for the item up for rolls, with a countdown and the live list of rolls: see [The roll card](#the-roll-card).
- **Loot catalogue.** Every notable drop the addon has seen, by instance and boss.
- **Item tooltips** show who wished for an item, who you owe it to, which boss drops it and when you last won one.
- **Update notice.** When a guild or group member has a newer version, or the raid host's addon sends something yours does not know, you get one chat line with a link to the download. The Raid tab flags old versions.

## The roll card

When an item goes up for interest or rolls, a small card pops up, with the main window closed too. It shows on top of every other window.

- **The border** takes the item's quality colour.
- **The item:** hover the icon for its tooltip, shift-click it to link it.
- **The bar** counts down the wait before rolls can be called, then before the roll can close (the roll timer, 15 seconds unless an officer set it longer). It is the shortest wait, not a deadline: after it, the officer decides.
- **The line under it** says where things stand: how many want the item, how many of those expected have rolled and who is still to roll, or who won and with what.
- **The list:** everyone who wants the item, rolled or is named to roll, best roll first, with a bar for each roll and a tag for wants and wishes. Past eight players it shows how many more. Players still to roll are dimmed. "won N" shows how many items a player already won this raid. The winner is lit in gold.
- **I want this** and **Roll** work as on the Loot tab, and typing `/roll` works too.
- **Why can't I?** shows when you can't take part, and names the rule. Click it five times in a row for a window that explains it in full: who the item suits and why, the loot rules, and links to the files they live in.
- The card fades in, and fades out a few seconds after the win. Drag it to move it (the place is saved); dragged to the lower half of the screen, it grows upward. The X hides it for that item until rolls are called or you open the window. `/rlc card` turns it off and on.

## The loot catalogue

The **Catalogue** tab is a loot browser built from real drops, with the loot of The Barrow Deeps, Hyjal Summit and Upper Blackrock Spire built in. Search it by name or item ID, shift-click to link an item, or star it for your wishlist. Names load as you browse, so an item you have not seen yet may only show once its boss is open. When the boss you picked is in a folded section, that section's heading is lit. In a search, the second column names each item's boss.

- The built-in raid loot reads "not seen yet" until it drops; from then on it counts like any drop. Bosses with a built-in list show in fight order.
- Only items at or above rare quality are recorded, with how many kills each dropped in. An item that drops but isn't on a built-in list is kept too.
- Drops are filed under the boss when the loot window opens within 5 minutes of the kill, otherwise under Trash.
- Whoever opens a corpse shares its drops with the group, so the whole raid records them. A drop report only counts for the instance you are in.
- On login the addon asks your guild (and your group) for anything it is missing. One player who knows more answers; everyone listening merges it.
- Items heard from others show in grey and say "heard": another player's addon saw the drop, yours did not. Drop chances use only your own kills.
- Instances are grouped by size: 5-man, 10-man, 20-man, 40-man (and 25-man when there is one). The size is what the game says while you are inside, else a built-in list of Forever's dungeons and raids. A new one not on the list is placed once you, or a player whose addon shares with yours, has been inside; until then it sits under "Size not known". Click a size heading to fold its section away; it stays folded until you click it again.
- Tick **My spec** to see only items that suit your spec. **Wish** stars the picked item (up to 5 per raid instance, and only gear that suits your loot spec); tick **Wishlist only** to see the starred ones from every boss, a starred item dropping gives a chat line and a sound, and its tooltip says "On your wishlist". Each character has its own list.
- Hover an item for who saw it drop and who won it in your saved raids.
- **Seen by** names the players whose addon saw the item drop (you, and those who told you). Past three it shows a count; hover the item for the list. **Forget...** deletes the picked boss, or (**Loot shared by others**) everything other players' addons sent you; what you saw yourself stays.

## Slash commands

| Command | What it does |
|---|---|
| `/rlc` | Open or close the window |
| `/rlc add <item>` | Put an item up for rolls (officers) |
| `/rlc wish <item or ID>` | Put an item on your wishlist before the raid starts (`/rlc reserve` works too) |
| `!rlc wish <item or ID>` | The same, whispered to the raid host, for players without the addon |
| `!rlc clear` | Empty your wishlist, whispered to the raid host |
| `/rlc sync` | Fetch the session from the raid host (a full refresh at most every 2 minutes) |
| `/rlc announce` | Turn raid chat announcements on or off (host) |
| `/rlc owed` | Clear the list of items still to trade (host) |
| `/rlc tooltip` | Show or hide the RaidLoot lines on item tooltips (on by default) |
| `/rlc wishsound` | Sound when an item on your wishlist drops, on or off |
| `/rlc card` | Show or hide the roll card that pops up when an item goes up (on by default) |
| `/rlc minimap` | Hide or show the minimap button |
| `/rlc daylight` | DaylightUI look on or off (only with DaylightUI installed; off takes a /reload) |
| `/rlc opacity <20-100>` | How see-through the window background is |
| `/rlc bench <First Surname>` | Officers: put a player who is not in the group on the bench |
| `/rlc timer <15-60>` | Officers: seconds to say I want this, and then to roll |
| `/rlc versions` | See who in your group and guild has the addon |
| `/rlc demo` | Fill the window with a made-up raid to look around (nothing is sent or saved; not while a raid is live) |
| `/rlc groupdemo` | Group leader: the same made-up raid for everyone in your group, to learn it together |
| `/rlc report` | Make a bug report to copy and paste |
| `/rlc debug` | Debug output in chat on or off |

`/rlc help` prints the commands you can use right now.

## The window

- **Commands** (on the Help tab): the commands you can use right now, each with a **Run** button (commands that need an item have a **How** button that says what to type). It follows your role: raiders, officers and the raid host each see their own set.
- **Raid** tab: top to bottom in the order of a raid night. The host's setup checklist (Master Looter, who has the addon, when to start), then **1. Your loot spec**, then **2. Your wishlist** (up to 5, with **Clear** to empty it). **Options...** (top right) holds Refresh raid, Versions, Bench, the raid chat toggle and the roll timer. With no raid running it is a **Versions** button. The "still to trade" **Clear list** button is at the bottom.
- **Raider view.** Raiders see **Raid**, **Catalogue** and **Help**. **More**, beside the tabs, shows **Loot**, **History** and **Stats** too, and **Less** hides them again (saved). Raid leaders, assistants, guild officers, the raid's officers and the host see every tab. A raider's window stays shut when an item goes up: the roll card does that job.
- **Loot** tab: the next step for the item (Start, Call roll, Close roll, Undo win) is one button in the same place, and only the buttons that fit the item show.
- **Help** tab: answers to the common questions, with a search box.
- Click any column name to sort a list by it; click again to reverse.
- Drag the bottom right corner to resize the window. The size and place are saved.
- Bind a key to open it under Keybindings, AddOns.
- The minimap button opens the window (left-click) or the loot catalogue (right-click). Drag it to move it around the minimap.
