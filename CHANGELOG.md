# Raid Loot Controller - Changelog

Per-release notes. For what the addon does, see the [README](README.md).

---

### v0.13.3

No change to the addon. Works with v0.13.2.

- Fixes the game version label on CurseForge. v0.13.0 to v0.13.2 were marked for 1.60.2 only, so addon updaters warned that the update needs a newer game.

### v0.13.2

Works with v0.13.1. Fixes from a read-through of the whole addon.

- If the raid host leaves for the night, the group leader now has **New raid** on the Raid tab to start over. It used to be hidden while a raid was live, so nobody could end it.
- A reload or Refresh raid mid-raid no longer loses the bench and the roll timer on your copy.
- If you were in a loading screen when the leader clicked New raid, your copy now asks for the raid by itself. It used to show last week's ended raid until you reloaded.
- `/rlc demo` doesn't open while a raid is live. For the host it silenced the whole raid, and rolls made meanwhile were lost.
- After **Undo win**, **Give to player** waits for you to pick a player again. One click used to give the item straight back to the same player.
- **Add from loot** comes back if the host never got your ask, and no longer offers drops that are already on the list after a reload.
- **End raid** with an item still up takes the roll card down.
- Undoing a win no longer removes a lock an officer put on that player by hand.
- Starting a fourth raid within half an hour no longer mixes its items and wishlists into the third on other players' copies. They keep the third until the new one comes through.
- "Left off your wishlist" now arrives when three or more items were left off. It names the ones that fit and counts the rest.
- Catalogue: loot handed out after the next boss died is no longer counted as a second drop.
- Import raids: one team's two raids on the same day in different instances come in as two raids, not one.

### v0.13.1

Works with v0.13.0, so the raid doesn't all have to update at once. This one is mostly about the window looking and reading the same on every page.

- A raid named "Hyjal" or "Barrow Deeps" now finds its instance, so stars reach wishlists as soon as the raid is made. The full names already worked.
- With no raid running, the window says so. The title drops the old raid's name, the Loot tab shows none of its items and points to History, the Raid tab hides the old regulars, bench and player list, and Options... becomes a Versions button.
- The "put items on your wishlist" reminder shows on the Raid tab only. It used to fill the hint line on every tab and light up the Raid tab from each.
- Catalogue: a folded section that holds the boss you're looking at is lit, so the list never seems to belong to the boss below it. In a search, the second column says which boss drops each item. My spec and Wishlist only are tick boxes now.
- Catalogue: Forget... opens a menu with the picked boss and loot shared by others, and the boss one names the instance before it asks. Drop counts other players' addons sent say "heard".
- Delete raid on your latest raid keeps it gone after a reload. It's greyed out while that raid is still running.
- Menus stay inside the window: Forget... opens upward and Options... lines up with its button. A button's tooltip no longer covers its open menu. Options' Resync is now called Refresh raid.
- Buttons sit in the same spot on Catalogue, History and Versions, and each page has one hint, in the line at the top. History and Stats say why they're empty.
- With DaylightUI, Import raids, Ask for wishlists and the Yes/No box match the main window. The spec menu and the Yes/No box are no longer see-through.
- Plainer words: the roll card says "Waiting for rolls to be called", and Why can't I? says who rolls first ("Regulars roll first on this one").
- Help and Commands hide their scroll bar when everything fits. The Versions page no longer runs its help text into the Opacity bar.
- `/rlc demo` puts Barrow Deeps and Hyjal Summit in the same size sections as the real Catalogue (10 and 20).

### v0.13.0

**Everyone in the raid needs this version.**

- Raids now sync for everyone. Since the game stopped giving realm names (November), copies could name the same player two ways, and a raider's copy then ignored the raid leader's raid. Players are now named "First Surname" on every copy, as the game itself names them. Your saved raids, specs and wishlist are updated once when you log in.
- A player who reloads or joins late gets the raid about five times faster: a 40-player raid in about 8 seconds, not a minute, and rolls no longer wait that long behind it.
- Catalogue My spec no longer stalls the game for a moment on a big catalogue: it checks items over a few frames.
- Copies older than this one no longer hear a raid run by this one, and the other way round. Options... > Versions shows who needs the update, and Whisper link sends it.
- `/rlc demo` no longer stops with an error when the game can't read your name yet; it says so instead.
- Sending is steadier: when the game says to slow down, the addon waits longer each time and sends the same message again; a message that fails three times is dropped instead of holding up every later one; nothing is sent in the first seconds after a loading screen. `/rlc report` names the last send the game refused.
- Your guild's Versions list fills in by itself: 30 seconds after you log in, the addon asks the guild which version each copy runs (and the Catalogue already asked the guild for new loot at the same moment).
- The raid host's copy checks in once a minute. A raider's copy that missed an update (a loading screen, a dropped message) notices and fetches the raid again, up to three times a raid.
- A group demo asks again every 30 seconds for 5 minutes while someone in the group has not joined, so an invite lost to a loading screen still reaches them. Someone who said No is not asked again.

**Wishlists instead of one reserve.**

- Pick up to 5 items per raid instance, not one. Your Catalogue stars are your wishlist: when a raid runs in that instance, the stars go to it by themselves. Stars refuse gear your loot spec can't use.
- Players who wished for an item roll first on it. If only one of them can take it, it's theirs when it's called, with no roll: the raid is told why, and the master looter's addon hands it over.
- If you already won an item, other wishers without one roll first. If you are the only wisher, it goes up like any item. If every wisher has won one, you all roll.
- Changed your mind? Not interested on an item you wished for takes it off your wishlist, and you are told so. Unwish in the Catalogue once wishlists are closed says to do that instead.
- Raid tab: your wishlist, with a box for a link, item ID or name, Pick... and Clear. The player list shows each player's wishes as icons.
- The host, officers, and the group leader or assistants can click Ask for wishlists, and get a line saying it went out. Raiders with no list get a window of the raid's drops to star.
- Name the raid after its instance (MC, BWL), as the raid name box suggests, and stars reach wishlists before anyone zones in. The Wishlist window says when the raid's instance isn't known yet.
- With a wishlist, your loot spec stays until the list is used up, and asking to change it says so.
- When an item on your raid wishlist drops, the chat line says you are in for it already.
- Close roll lights for a wished item when none of its wishers roll. After the roll timer every wisher may roll, and if none did, the item goes back to the raid as usual.
- Undo win says to click Start to put the item up again. A wished item goes back on its winner's wishlist, so Start gives it to them again; to give it to someone else, use Give to player.
- Whisper `!rlc wish` and `!rlc clear` to the host. `!rlc reserve` still works.
- A wishlist win goes out by master loot like a won roll, and Undo win no longer leaves a trade to the old winner.
- Joining a raid that has already started no longer sends wishers a "Wishlists are closed" line they did nothing for.
- If the raid host can't take one item on your list (their copy doesn't know it, or it doesn't suit your loot spec), the rest still counts and you are told which item was left off.
- A raid saved by an older version keeps its reserves, as one-item wishlists.
- Catalogue search takes an item ID as well as a name. Reserve this is gone: Wish does the job.
- The Raid tab's wishlist box takes any item's exact name the game knows (you have seen its link or tooltip), not only names in your Catalogue. Clicking into the box loads every Catalogue item's name, so part of a name finds it a moment later.
- The Catalogue now comes with the loot of The Barrow Deeps, Hyjal Summit and Upper Blackrock Spire, boss by boss, so you can star items before anyone has seen them drop. They read "not seen yet" until one drops. Real drops still count as before, and an item that drops but isn't on the list is kept.

**A simpler view for raiders.**

- Raiders see Raid, Catalogue and Help. More, beside the tabs, shows Loot, History and Stats, and Less hides them again. Leaders, assistants, officers and the host see every tab.
- When an item goes up, a raider gets the roll card. The window no longer opens by itself for them. Closed the card with the X? Opening the window brings it back.
- The roll card now shows on top of every other window, so it is never hidden behind bags, the map or the addon's own window.
- Click Why can't I? five times in a row for a window that explains it in full: who the item suits and why (armor, weapon type and stats, rule by rule for each of your specs), the loot rules, and links to the files the rules live in.
- A guild officer sees every tab soon after login, without opening the guild window first.
- Why can't I? on another class's item now says it isn't for your class, instead of asking you to pick a loot spec.
- Roll greys out during a boss fight, where the game hides rolls, and says rolls count after it. A /roll typed before rolls are called is told to wait.
- New raid is gone from a raider's Raid tab, so nobody starts a raid alone by mistake. More shows it.
- Once tonight's wishlists are closed, the Catalogue says stars count from the next raid.
- A wish refused for a player with no loot spec on record (no addon) says to ask an officer to set it.
- Loot tab: a tick marks items to come that are best for your loot spec, and the line under an item you can't take part in gives the same reason as Why can't I?.

**Learn it together: a group demo.**

- `/rlc groupdemo`: the group leader runs the made-up raid for the whole group. Everyone with this version gets a Join box. It opens with wishlists: the leader clicks Ask for wishlists and joiners star items in the Catalogue. Then the leader clicks Start raid, the boss loot appears (something for every spec, plus each joiner's wishes), and you all say I want this, roll and win in the same raid. Your real raids and saved data are left alone, and no item is traded or given.
- `/rlc groupdemo` again asks anyone who missed it, and after the leader reloads it brings everyone back. `/rlc demo` leaves; from the leader it ends the demo for everyone. It can't start, and nobody is asked to join, while a raid is running.
- An invite that arrives mid-fight waits: you are asked once the fight ends.
- `/rlc report` keeps the group demo's /rolls, marked "(group demo)", so a short demo checks that rolls can be read.

**Raid results out, old raids in.**

- History: **Discord** (was Copy as text) now lists who was present, on the bench or there for part of the raid, after the loot. A long raid comes in parts Discord takes, one per click.
- History: **CSV** gives a raid's attendance and loot for a spreadsheet. Shift-click for every raid.
- History: **Import raids...** adds raids played before the addon. Paste your raid posts from Discord as they are, attendance and loot, or rows from a sheet. You see what will be added before it is saved, and a day History already has a raid is left out. Raids named as the game names them (or MC, BWL, Naxx) count toward regulars. They show as (imported).

**Fixes.**

- Master loot now hands over an open-roll win the rules gave to a player without an item, even when someone with an item rolled higher. It used to ask the master looter to give it by hand.
- Undo win with two copies of an item on the boss no longer forgets the other copy's handover.
- After a reload or late join, a win taken back earlier no longer removes an item still owed to its new winner.
- Import raids no longer stops with an error on a date with month 0, or freezes on a very long line.
- The bug report no longer lists events as refused when they work, names the message prefixes' results, and adds how much time and memory the addon uses.

### v0.12.0

**Easier to set up and run a raid.**

- The addon no longer pops open when you loot alone, for example in a dungeon after your last raid ended.
- The Raid tab reads top to bottom in the order of a raid night: the raid leader's setup checklist, then 1. your loot spec, then 2. your reserve.
- After New raid, the raid leader sees a checklist: raid open, loot on Master Looter, how many have the addon, and when to click Start raid.
- Resync, Versions, Bench, the raid chat toggle and the roll timer moved into one Options... button at the top right.
- Loot tab: Start, Call roll, Close roll and Undo win are one button in the same place, and it glows when it is your turn. Only the buttons that fit the item show.
- Fewer hint lines on screen. The line under the tabs says what to do next.
- Slim lines separate the parts of the Raid, Loot, History and Catalogue tabs.
- The Catalogue's hint lines moved into the item tooltip.

### v0.11.1

- The Catalogue reads boss kills from a second game event too, so drops are filed under the right boss more reliably. A kill reported by both counts once.

### v0.11.0

**Clearer rolls, a calmer Raid tab, and a new icon.**

- The addon list and the minimap button use the Raid Loot Controller logo in place of the bag icon.
- While an item is up and nothing waits on you, the line under the tabs says so, in place of "When a boss dies...".
- Once rolls are called, the Loot tab and the roll card show only Roll. I want this is for before the roll; you never needed it to roll. The card now says "You can roll too" when you can roll but weren't one of the players it counts.
- While a raid is running, the Raid tab no longer shows the raid name box and New raid. End raid takes their place and asks first.
- Remove item and Undo win ask before they act.
- The tab to go to next has a pulsing gold outline, not a faint glow.
- Raid tab: "Regulars roll first tonight" gives a count; the list marks each regular. Status shows only what sets a player apart (has an item, regular, bench, host, officer); the Role column is gone. Versions moved to the bottom right.
- Catalogue: opens on a boss (the instance you are in, else the latest one) instead of an empty pane. Forget heard moved down beside Forget boss; Ask guild for updates is now Ask guild.
- The roll card's buttons, X and timer bar take the DaylightUI look, and its X is smaller.
- Dates read the same everywhere (09 Dec 26).
- Stats: Per raid shows two decimals (0.25, not 0.2), and hovering a heading says what it counts.
- History: Delete raid moved to the end of the row.

### v0.10.1

**Two groups, one raid.** A small release ahead of the next raid night.

- When two groups join into one raid, each kept running its own raid without a word. The host and the group leader now get a line in chat, and the leader is told to click New raid so everyone is in one. Help explains what carries over (nothing: wins and reserves start fresh).
- `/rlc report` now lists the last roll lines the host saw, and whether each could be read. Paste it after a raid night if rolls went missing.

### v0.10.0

**Less to look at, fewer surprises.** Two tabs folded away, clearer screens when there is nothing to show, and safer behind the scenes.

- **Six tabs instead of eight.** Versions now opens from a button on the Raid tab (or `/rlc versions`), and Commands from a button on the Help tab.
- A reserve or an added item with an ID that is not a real item is refused ("No item has that ID.").
- An ended raid no longer looks like it is still running: the Raid tab says it ended, shows your reserve as last raid's, and hides the officer buttons.
- Catalogue: clicking a boss turns Wishlist off, so its drops show, and an empty list now says why (empty wishlist, no match, nothing for your spec, no drops yet).
- The roll card's countdown does less work while it runs.
- Bag marks, tooltip lines and the Yes/No boxes no longer touch Blizzard's own frames in ways that could cause errors. The Yes/No and Bench by name boxes now sit in the middle of the window and close with it.

### v0.9.9

**A 28-player exploit test.** One raider per class and spec tried to cheat the loot rules. These gaps are closed.

- In a roll open to everyone, players without an item it suits come first, whatever anyone else rolled. A locked player can no longer out-roll someone with nothing who has no addon or was slow to click.
- Only the raid host can end the raid. An officer with assist could end it and start a new one, which wiped every lock.
- A raid your game ended for age is no longer replaced by its old host's copy once an item was won in it.
- Attendance: the clock stops while fewer than half of the raid's recent players are online, and a raid ended and started again tonight does not count toward tonight's regulars.
- Best for: an item with defense is a tank item whatever else is on it (defense and hit necks suited nobody). Paladin plate with strength and healing goes to plate wearers instead of the whole raid.
- Undo win keeps a free winner locked when they have left the group.
- A reserve roll that widens after the timer checks class and spec again.
- A roll with a long name list and a long spec list reached nobody. It is now split across messages.
- No Close roll during a boss fight. No Lock or Set spec for a player who asked for the item that is up.
- Open to all is refused during a tie, and on a reserved item whose reserver left until Call roll has let others ask.
- A master loot give the game refused no longer hides the real one: each player is reported once, up to three per item.

---

### v0.9.8

**Fairer reserves, fewer loopholes.** Regulars come first among shared reserves, and a round of exploit testing closed gaps in specs, rolls and the officer log.

- When several players reserved the same item, regulars among them roll first (players without an item still go before players with one).
- A reserved item that goes to its reserver with no roll now says so on the Loot tab and the roll card.
- Why can't I? tells a reserver when regulars who reserved the item roll first.

Closed after a ten-player exploit test:

- A player with no loot spec on record is judged by class on free rolls, so leaving the spec blank no longer buys a free main-spec item. A made-up spec is refused, and a first spec can't be picked while an item is up.
- Gear no spec takes shows "Best for: nobody" and is a free roll, instead of open to every spec at full priority.
- Call roll waits for other regulars to ask, even when one regular asked straight away.
- Open to all is refused while a player without an item has rolled.
- A regulars-first, reserve or tie roll that nobody in it rolled in widens after the roll timer, so nobody can hold an item up.
- Officer log: a spec or Who can roll change that changes nothing writes no line, the bench keeps one line per player, and the roll timer can't change mid-roll.
- Regulars: presence is judged on the whole night, so a short second session doesn't count as a night and two small parties don't make a raid. A raid started outside the instance picks its regulars once the host is inside.

---

### v0.9.7

**Clearer and easier.** Messages in the window, a roll timer officers can set, easier reserves and benching, and a Why can't I? button.

New:

- **Roll timer.** Officers set how long the raid gets to say I want this and then to roll: the Timer button on the Raid tab (15 to 60 seconds, 15 by default), or `/rlc timer`. Everyone's timer bar follows it.
- **Easier reserves.** A Pick... button next to the reserve box reserves an item from your wishlist in one click, or opens the Catalogue to find one. While reserves are open, the Raid tab lists who has not reserved yet.
- **Bench anyone.** Bench... has an Add by name... entry, and `/rlc bench First Surname` does the same, so officers can bench a player who never raided with you (up to 40 on the bench). A guild member's name fills in as you type, and they show in their class colour.
- **Window opacity.** A slider at the bottom left of the window (or `/rlc opacity 20-100`) makes the background see-through. Text stays solid.
- **Trade-time warning.** An owed item with 20 minutes of trade time left gets one warning, with a sound.
- **Raid tab.** Bench and regulars each get their own line, and long lists wrap with the window.
- **DaylightUI look is back, as a toggle.** With DaylightUI installed, the window, spec menu and copy window take its look. `/rlc daylight` (or its Run button on the Commands tab) turns it off; that takes a /reload.
- **Bug reports** count addon messages that were dropped, and why.
- **Catalogue: My spec** with no boss picked lists every item that suits your spec, from every boss, to help build a wishlist. It stays on between sessions.
- **Why can't I?** When you can't ask for or roll on an item, a Why can't I? button takes the place of I want this on the Loot tab and the roll card, and names the one rule stopping you, in a line.
- **Asking again and again?** Click Why can't I? three times in a row on the same item and it starts answering with a joke instead (the real reason stays in the button's tooltip).
- **Messages in the window.** While the window is open, "you can't do that" lines and the results of your clicks show in the Next box (orange for a warning) for a few seconds, instead of in chat. With the window closed they still go to chat.
- **The Next line** under the tabs is bigger, names the tab when your next step is on another one, and when nothing waits on you it gives a short tip for the tab you are on.
- **Catalogue: remove an item.** Hold Alt and right-click an item, or a boss, to remove it from your Catalogue.

Fixed:

- A sender spelled "First-Surname" (with a hyphen) is now matched to the right player.

### v0.9.6

**Easier to follow.** Step-by-step help, tabs in the order you use them, and a smarter roll card.

New:

- **Help tab: step-by-step guides.** The Help tab now opens with two numbered guides, one for raiders and one for the raid leader, each with an example. Most steps have a button that opens the right tab.
- **Tabs in raid-night order.** The tabs now run Raid, Loot, History, Stats, then the extras, and the window opens on Raid. When an item goes up, it still jumps to Loot.
- **Roll card.** The border takes the item's quality colour, players still to roll are dimmed, "won N" shows a player's wins this raid, and the card fades in and out. Dragged to the lower half of the screen, it grows upward.
- **New guides on GitHub.** [How to use it](docs/HOW_TO_USE.md) is the simple version with examples. [Who an item is for](docs/SPECS.md) lists every rule behind Best for, for when someone asks why a class or spec can or can't roll.

### v0.9.5

**Updated guide.** No change to how the addon plays.

- The README and the [full guide](docs/GUIDE.md) now cover the roll card, the foldable Catalogue sections, the wishlist and the Versions tab.

### v0.9.4

**The roll card.** A small card pops up for each item up for rolls.

New:

- **Roll card.** When an item goes up, a card opens, with the main window closed too. It shows the item, a bar counting down the wait before rolls can be called or closed, how many have rolled, and everyone in the roll with the best roll first. The winner is lit in gold, and the card closes a few seconds later. I want this and Roll work on the card. Drag it to move it; the X hides it for that item until rolls are called. `/rlc card` turns it off.
- **Catalogue: fold the size sections.** Click a heading (5-man, 10-man, 20-man, 40-man) to fold that section away, and again to open it. It stays folded after a reload.

### v0.9.3

**Lighter on the game.** No new features: the addon does less work during rolls, roster changes and redraws.

- Rolls, snapshots and messages to the raid take less work to build and send.
- Items loading in your bags, the auction house or other addons no longer redraw the Loot tab.
- The Catalogue tab updates at once when you click or type. Drops and names heard in the background now show within a second, not instantly.
- The Help tab and the My spec filter do less work each time the window redraws.

### v0.9.2

**Licence version 3, and the DaylightUI look is removed.**

- The licence now forbids using the addon to train, fine-tune or evaluate AI models, adding it to AI datasets or indexes, and having AI agents copy or port its code into other software, without the author's written permission. AI help with using or debugging your own copy, or with a pull request, is still fine.
- Copies obtained under licence version 2 stay under version 2.

Removed:

- The built-in DaylightUI look and `/rlc daylight`. To dress the window, the spec menu and the copy window, use a UI skin addon.

Fixed:

- Since 2026-11-20 the game no longer gives addons the realm name, so Raid Loot Controller saw you as "Name-" with no realm and could no longer match you to your saved spec and wishlist or to your name in the group. It now remembers the last realm it saw, and on a save from before the change it finds the realm in your own saved spec and wishlist keys. Nothing saved is lost.

### v0.9.1

**New licence.** No change to the addon itself.

- Raid Loot Controller now ships under licence version 2 (see `LICENSE`). You may still use it freely, pass on untouched copies, include it in addon packs and change your own copy for your own use. Sharing a changed copy, publishing a fork, or copying its code into another addon now needs the author's written permission. Fixes and ideas are welcome as pull requests.
- Releases up to and including v0.9.0 stay under the earlier licence.

### v0.9.0

**Know your Catalogue.** Who saw each drop, a wishlist, sections by raid size, and who in the guild has the addon.

New:

- **Catalogue: Seen by.** Each item shows who saw it drop: you, and the players whose addon told yours. Past three names it shows a count; hover the item for the list. Names fill in from now on, as drops and guild answers arrive.
- **Catalogue: sections by size.** Instances are listed under 5-man, 10-man, 20-man and 40-man (and 25-man when there is one). The size is what the game says while you are inside, else a built-in list of every dungeon and raid in the Forever client. A new instance not on the list is placed once you or a guildmate with the addon has been inside.
- **Catalogue: wishlist.** Pick an item and click Wish to star it. Wishlist shows your starred items from every boss, you get a chat line and a sound when one drops (`/rlc wishsound` turns the sound off), and item tooltips say "On your wishlist". Each character has its own list.
- **Catalogue: My spec.** Shows only the items that suit your spec.
- **Catalogue: Won by.** Hover an item to see who won it in your saved raids.
- **Who has the addon in the guild.** Check again on the Versions tab now asks your guild as well as your group, and so does Ask guild for updates. Every copy from this version on answers, spread out over up to a minute; older copies in the guild still show only once they send something. Guildmates on this version are shown in their class colour.
- **Versions: Whisper link.** The leader and assistants can whisper the download link to group members who do not have the addon. Five per click, and nobody is whispered twice in a day.
- **Button tooltips.** Hover any button to see what it does, greyed-out ones included.
- The open tab now has a gold bar under it.
- `/rlc report` lists more: your spec, the instance and its size, which tabs loaded, and catalogue counts. Guildmates' names are counted, not listed.

Changed:

- Raids hosted by someone who was not the group leader are left out of the "You won this" and Stats tooltips, as they already were from the Stats numbers.
- The kills column reads "2 of 5 kills", without the "in".

### v0.8.0

**Who has the addon.** A Versions tab, the DaylightUI look, and fixes for fast-loot and bag addons.

New:

- **Versions tab.** Every player known to have the addon, with their version and whether they are in your group. Players answer when you join the group; Check again asks once more. **Copy list** gives the group's as text, to take attendance. Copies on v0.7.0 or older show only after they send something, so it works best once everyone has updated.
- **DaylightUI look.** With DaylightUI installed, the window, the spec menu and the copy window take its look. `/rlc daylight` turns it off.
- With BetterBags, items you still owe go in a "RaidLoot: Owed" category in place of the green bag marks.
- A full guide: [docs/GUIDE.md](docs/GUIDE.md). The README is now a short overview.

Fixed:

- Fast-loot addons emptying the loot window early no longer hide drops from the raid or the catalogue.
- Minimap button collectors no longer replace the button's tooltip with a "custom button" notice.

### v0.7.0

**Turning up counts.** A fairness review: regulars roll first, real attendance, tighter rules for officers, and a one-click installer.

New:

- **Regulars roll first.** Players who came to at least 3 of every 4 recent raids (75% of the last 8 in that instance) roll first on items they want. This replaces "no loot last raid rolls first".
- Attendance is real time in the raid: you count as there if you were in the group and online for 75% of it. Nights under 10 players in the group don't count (bench does not make up the 10), and raids within 12 hours of the night's first raid count as one night.
- Officers can mark a player **Bench** for the night. Bench counts as present. Players on v0.6.1 no longer reload the whole raid each time someone is benched.
- A one-click installer for Windows (Install-RaidLootController.bat) and Mac or Linux (install-raidlootcontroller.command). It finds WoW: Forever, installs or updates, and keeps your settings. Run it again to update. If the game folder needs permission, it offers to try again as administrator. A linked addon folder (a dev checkout) loses only the link, never the files.
- A glowing next-step button for every role, and a "Next:" line at the top of the window.
- History shows removed items and wins taken back. Stats shows attendance. The Raid tab lists tonight's regulars.
- Adding an item when loot is not on Master Looter, and it is not in your bags, warns that whoever looted it must trade it.

Fairer:

- A reserve pays out as a second item only for regulars. For anyone else, a normal win uses it up.
- Several players on one reserve: those without an item roll first.
- Reserves close when the first boss is pulled, even if nobody clicked Start raid.
- In a tie or a roll-first pass, a player who already has an item can no longer win a second.
- A spec first picked after the raid started is judged by class only on items open to everyone. It can be picked between items (not mid-roll, not for an item you already asked for), so a player without a spec is never stuck.
- A reserve used up by another win no longer pays out when its item comes up.
- Without the addon (no loot spec), you can roll only on items that suit every spec of your class. Skipping the addon no longer lets a fury warrior roll on tank plate. An officer can set your spec with Set spec.
- Undo win keeps the player locked if they hold a free win they could have asked for normally.
- A reserved item that falls back to normal rolls keeps its class limit.
- Best for: healing gear goes to healers and spell damage gear to casters. Ranged attack power is for hunters only, feral attack power for cat and bear. Use: lines, hit and crit now count. Dodge and parry no longer make an item tank-only. Protection paladins no longer roll on spell damage gear, and cat and bear are told apart.

Officers held to the rules:

- No unlock, spec change or Who can roll change while a roll is open, and no Give to player or Undo win on another item.
- No Close roll in the first 15 seconds, unless only some players may roll (reservers, regulars, a tie) and all of them rolled. The Close roll glow follows the same rule.
- No Call roll during a boss fight. A boss pull during a roll wipes it after the fight, and everyone rolls again.
- No spec change for a player holding a reserve once reserves close.
- The officer log never drops gives, take-backs, closes, removals or unlocks to make room: a flood of one kind only pushes out its own kind. Starting a raid twice is refused.
- Undo win keeps the old winner and rolls on the item, for History.
- A master looter giving a raid item to someone other than its winner is logged for everyone, once per item, and only for a player in the group.
- A resync from the raid host never shortens your officer log.

**Fairer and steadier.** A second security review, fixes for a crash and for raids that could lock players out.

Fixed:

- Clicking Who can roll, Change loot spec or Set spec could crash the game. Those lists are now the addon's own.
- A raid opened the day before for reserves no longer shuts players out the next evening.
- When rolls can't be read (usually during a boss fight), the raid host is now told so.
- The addon no longer breaks when the game hides a raider's class or leader status during a fight, and the trade window still fills.
- New raid, Delete raid, Clear list, Forget boss and Forget heard now ask before they act.
- A long "still to trade" list no longer covers the officer buttons.
- Clicking Officer log shows the whole log, ready to copy.
- The "not for your spec" line no longer gets cut off.

Safer:

- Reserves close as soon as the first drop is added, so nobody reserves an item after seeing it drop.
- You can only reserve gear your class and loot spec can use.
- A whispered reserve must really come from that raider, not someone sharing their first name.
- A master looter's addon only hands loot out by itself for a raid started by the raid leader (or by themselves). Otherwise it says who won, and you give it by hand. Raids started by an assistant also no longer decide who rolls first next week.
- A player who joins late with no spec must set it before asking for items.
- Players who roll first can no longer hold an item up by never rolling.
- An officer who closes a roll they won themselves shows in the officer log, and only the raid host can take back a delivered win. The log keeps the newest entries.
- Guild catalogue sharing ignores made-up drops and counts, and can no longer be silenced or flooded by one player.
- A party leader can no longer replace a raid you host while you are out of a raid group.
- Pick a loot spec before saying "I want this" on spec-limited items.
- /rlc sync can no longer be spammed to stall the raid, and a refresh sent for someone else no longer blanks your Loot tab.
- Item gifts and the officer log: gifts stay in the log, and spec changes and officer changes are logged too.
- Rolls must match a raider's full name.
- Catalogue data heard from others is marked "(heard)", percentages use your own kills, and Forget heard clears it. Raids not started by the raid leader show as "(unverified)" in History and are left out of Stats.
- Raiders no longer drop out of the addon's group list during boss fights.
- Raid announcements also show in the addon, in case the game blocks the chat line.
- An old raid can no longer be wiped from history by restarting it under its old name.
- A raider can no longer make the host resend the whole raid every 30 seconds.
- Items with impossible item numbers are refused.
- A master looter's addon no longer hands out items given by hand, or items typed in by ID: it says who should get them, and the master looter decides.
- The officer log also shows each roll an officer closed, each item marked delivered, and when the raid started and ended.
- Guild catalogue sharing: one kill can no longer report hundreds of items, and junk can no longer fill the catalogue for good.
- A made-up version number from one player no longer shows "a newer version is out". Two players must have it.
- A raid host can no longer grow everyone's saved data without end, or freeze their updates with a fake count.
- An officer can no longer call an item open to everyone the moment it goes up, before anyone could say they want it. Opening it that way is logged too.
- Loot specs lock as soon as the first drop is added, even before Start raid.
- If someone leaves during a boss fight, the addon no longer mixes up who is who in the trade window or for whispered reserves.
- A raider whose name has no surname is no longer silenced when someone with the same first name joins.
- Raid host messages from a host who no longer leads the group show as plain text.
- Raid names and guild catalogue names can no longer carry extra lines. Boss and raid names you saw yourself replace names heard from others.
- A heard drop no longer shows as "0%" in the item tooltip, and one guildmate can no longer keep your catalogue answer quiet by guessing your counts.
- Demo mode no longer answers real whispers or records real kills into the fake raid.
- An officer's Open to everyone also waits a few seconds after an item goes up, and an open item handed to someone who never rolled is the master looter's call, like any item given by hand.
- A flood of locks or spec changes can no longer push opens, closes and deliveries out of the officer log.
- Items given by hand count as delivered only once the master looter gives them to the right player.
- An officer can no longer open a reserved item to everyone while its reserver is in the raid.
- A master looter's addon hands an item out by itself only to the top roller, or to a lone reserver. Anything else, the master looter decides.

Lighter:

- Resizing the window, searching the catalogue and hovering Stats do far less work.
- Item data loading, catalogue searches and rolls redraw much less. History keeps the last 100 raids.

### v0.6.1

- The minimap button no longer has a black disc spilling past its gold ring.

### v0.6.0

**Harder to cheat, lighter to run, and a family look.** A security and performance review, and the shared look with WoWClearance.

Safer:

- A raid can no longer be started with a faked start time, and a flood of new raids is cut off, so saved history and the "rolls first" list cannot be pushed out or rigged.
- Once a raid ends, its old host can no longer change it.
- If two players in the group share a name spelling, their rolls and messages are refused rather than credited to the wrong one.
- One raider can no longer hold up live rolls by asking for resyncs or toggling "I want this" over and over.
- The loot catalogue only takes drops from your own group, ignores items the game does not know, and limits how much one guildmate can add.

Faster:

- The Raid tab no longer scans your bags on every redraw to show trade time left.
- A catalogue search shows the first 200 matches and stops re-reading every item; the Stats tab no longer recounts all history on every roll.
- A large catalogue share is no longer cut short at 5000 entries.

Looks:

- Help looks like WoWClearance's: gold section headers, blue questions, more space between answers, a "no matches" line, and open or closed sections are remembered.
- The minimap button uses a background that exists on this client, and starts at a different spot from WoWClearance's so the two never overlap. Its tooltip has the same layout as WoWClearance's.
- Chat lines start with "RaidLoot:".

### v0.5.0

**Tighter and lighter.** An audit against the Forever API, a performance pass.

- **No addon? Reserve by whisper.** Players without the addon whisper the raid host `!rlc reserve <item or ID>`, and the host's addon whispers back. Same rules as the Reserve button.
- **Master loot is confirmed.** An item only counts as delivered once it leaves the loot window. If the give fails (full bags, a unique item, out of range), it goes on the "still to trade" list instead of being lost.
- **Trade time left.** The "still to trade" list on the Raid tab shows how long each bound item can still be traded.
- **Safer trade window.** Won items go into the trade window one at a time, and stop if the trade closes. If the game hides who you are trading with, you are told.
- **Out of date?** If the raid host's addon sends something yours does not know, you get one line with the download link.

Faster:

- A resync after a reload sends a third less, so live rolls wait less behind it.
- Less work on every message, bag update and tooltip: history is no longer copied on each change, bags are only repainted when the "still to trade" list changes, and your spec is read from talents once.
- The catalogue search waits until you stop typing, and only one raider shares each drop with the group. Catalogue sharing waits until a fight ends.
- Saved data is smaller: gear notes are dropped once an item is won, and old catalogue kill records are cleared.

Fixes:

- Boss names, item links and chat senders that the game hides during a fight are now checked properly before use.
- A resync no longer prints "X won Y" a second time.

### v0.4.1

**Master Looter is the way to run it.**

- **The master looter hands items over,** not only the raid host. Make the host or an officer master looter: their addon gives the winner the item straight from the loot window, and anything left goes on their "still to trade" list.
- A master looter who wins an item now gets it from the loot window too.
- The README and Help explain why Master Looter matters: without it the game's own Need/Greed rolls come first, and the addon only gets items everyone passed on.

### v0.4.0

**A bigger window, and the addon now follows the loot after the roll.** First round of fixes from running it in game.

- **Resize the window.** Drag the bottom right corner. Lists and text grow to fill it, and the size and place are saved.
- **Delivered.** Trade a winner their item and it comes off the "still to trade" list, even if you put it in the trade window yourself. History marks it delivered (trade by the host or an officer, or master loot). Items you still owe someone glow green in your bags.
- **Stats tab.** Every player from your saved raids: raids, items won, free rolls and their last win. A quick check that loot is spread fairly.
- **Copy as text.** On the History tab, copy a raid's results to paste into Discord.
- **Item tooltips** show who reserved an item, who you owe it to, which boss drops it and when you last won one. Turn them off with /rlc tooltip.
- **Update notice.** When a guild or group member has a newer version you get one chat line, with a link to the download. The Raid tab shows who is on an old version.
- **/rlc report** makes a bug report to copy and paste. A key binding opens the window (Keybindings, AddOns).
- **Help search** shows the words you searched for in yellow.

Fixes:

- A raid left open (for example a test session) ends by itself after 12 hours, so you no longer log in to "Raid in progress".
- Lists match WoWClearance's style, fill the space below them, and hide the scroll bar when everything fits.
- The Commands tab is easier to read: sections with headings, and text that wraps instead of being cut off.
- Search boxes no longer overlap the tab row.

### v0.3.0

**Fairer over few raid nights, and much harder to game.** After a full audit, a fuzz test and a simulated raid full of players trying to cheat.

- **No loot last raid? You roll first.** If you were in the last raid and won nothing there (free rolls aside), you roll first on items that suit you. If none of you want it, everyone rolls.
- **Staying quiet doesn't pay.** Skipping I want this so an item opens to everyone no longer gets you a free first item: if you could have asked for it normally, winning it counts.
- **Reserves close** at the raid start or when the first item is put up, so nobody reserves a drop after seeing it. A reserve only pays out to someone still in the group.
- **Officers are held to the rules.** They can't open an item someone without an item wants, or give items to players outside the group. The new **Officer log** on the History tab shows every item given by hand, win taken back, lock, unlock and spec change, and who did it.
- **Commands tab.** Every /rlc command you can use right now, with a Run button. It follows your role: raider, officer or raid host. The host's announce toggle and the "still to trade" Clear button are also on the Raid tab.

Fixes:

- Long reserver or "Who can roll" lists no longer get lost on the way to other players.
- A player who leaves mid-roll can't win; spammed /roll, resync and I want this clicks can't flood the raid.
- The same loot window drop can't be added twice after a reload.
- Taking back a win always returns the reserve it used; a reopened raid syncs correctly.
- Upgrade info: two-handers compare against both hands; no "stats loading" on statless items.

### v0.2.0

**First public test build.** Fair raid loot for WoW: Forever without DKP: soft reserves, server /roll, one item each before anyone gets two, and a full raid history. Not yet run through a full raid: please report anything odd.

From raider feedback:

- **Your reserve is safe.** Winning another item first no longer costs you your soft reserve. It still pays out when it drops, as your second item.
- **Free rolls don't count against you.** Winning an item opened to everyone (usually off-spec) does not lock you and does not touch your reserve.
- **Loot spec for dual spec.** The spec you want gear for, not the one you play tonight. Guessed from your talents, confirmed by you once on the Raid tab.
- **Upgrade info.** Hold Shift on an item to compare it with your gear. "I want this" also sends what you wear in that slot: officers see your item level and, on hover, the raw stat change. No scores; officers judge.
- **Glowing buttons** point at what to click when an item is up (I want this, Roll, and the minimap button).

Fixes and hardening:

- A /roll from someone outside the group never counts.
- A spec must match your class; bad numbers, names and item data from other clients are refused.
- One player spamming requests can no longer delay everyone's rolls.
- Taking a win back clears the old winner's owed trade.
- Master loot is skipped safely if unavailable; trade delivery is more careful with the cursor.
