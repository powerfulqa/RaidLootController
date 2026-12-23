-- RLC_Help.lua
-- The Help tab: plain-language questions and answers in collapsible
-- sections, with a search box. Same shape as the WoWClearance help panel:
-- an ordered list of section markers and entries, where an entry may carry
-- a `tab` that gets an "Open ... tab" button.
--
-- Keep answers short and new-player friendly: lead with what to do, no code
-- words, no em dashes.
local _, NS = ...

local GREEN = NS.Kit.COLOR.good
local R = "|r"

local ENTRIES = {
    { section = "raiders", title = "Raiders: how to use it, step by step" },
    {
        q = "1. Open the window",
        a = "Type /rlc, click the minimap button, or set a key in Key Bindings, AddOns.\n\n"
            .. 'Lost? Read the "Next:" line at the top and click the glowing button. '
            .. "It is always the next thing for you to do.",
    },
    {
        q = "2. The tabs, left to right",
        a = "Raiders see Raid, Catalogue and Help. More, beside them, shows the rest. "
            .. "Raid leaders, assistants, guild officers and the raid's officers see every tab.\n\n"
            .. "They are in the order a raid night uses them:\n"
            .. "- Raid: check your spec and make your wishlist, before the raid. Options..., top right, has Refresh raid "
            .. "(and Versions, for leaders, assistants and officers).\n"
            .. "- Loot: the boss loot. Say you want an item and roll.\n"
            .. "- History: who won what, every roll.\n"
            .. "- Stats: raids attended and items won per player.\n"
            .. "- Catalogue: the raids' loot, boss by boss. Star items for your wishlist.\n"
            .. "- Help: this page. Commands, beside the search box, lists every command with a Run button.",
    },
    {
        q = "3. Check your loot spec (Raid tab)",
        a = "Click Confirm, or Change loot spec to pick another. Pick the spec you want gear for, "
            .. "not the one you play tonight: an off-tank in dps spec still picks tank.\n\n"
            .. "Do it before the raid starts. After that only an officer can change it.",
        tab = "raid",
    },
    {
        q = "4. Make your wishlist (Raid tab, optional)",
        a = "Star items in the Catalogue with Wish: up to 5 per raid instance. When that raid runs, your stars "
            .. "go to it by themselves. On the Raid tab you can also shift-click an item link into the box, type "
            .. "an item ID or a name, or click Pick... for one of your stars. A name works if your Catalogue has it or you "
            .. "have seen the item (a link, a tooltip). Click an item in the list to take it off.\n\n"
            .. "Make it before the raid starts. If only you wished for an item, it is yours when the officer calls it, "
            .. "if it is your first win. If several players did, only they roll, regulars first.",
        tab = "raid",
    },
    {
        q = "5. Say you want an item (roll card)",
        a = "After a boss dies, a small roll card pops up for each item put up. Click "
            .. GREEN
            .. "I want this"
            .. R
            .. " if you can use it. On an item from your wishlist you are in already: Not interested takes it off your list.\n\n"
            .. "The Loot tab (under More) lists all of the boss's loot, with Best for (the specs it is for) "
            .. "and a tick on items to come that are best for your loot spec.",
        tab = "loot",
    },
    {
        q = "6. Roll",
        a = "When the officer calls rolls, click Roll (1-100), on the Loot tab or the roll card. "
            .. "Typing /roll works too. The highest roll wins. A tie rolls again.",
        tab = "loot",
    },
    {
        q = "7. Get your item",
        a = "The master looter's addon gives it to you, or it comes by trade.\n\n"
            .. "You now have your one item. You only get another when nobody without an item wants one.",
    },
    {
        q = "Example night",
        a = "Ann is a rogue. On the Raid tab she confirms Combat and wishes for a dagger.\n\n"
            .. "The first boss drops an agility leather chest, Best for Rogue and Feral druid. "
            .. "Ann clicks I want this, then Roll. She rolls 82, the druid 45. Ann wins.\n\n"
            .. "The last boss drops her dagger. Nobody else wished for it and Ann has won an item, "
            .. "so it goes up like any item: players without an item who want it come first. "
            .. "If none of them do, it opens to everyone it suits and Ann may roll. A win would be her second item.",
    },

    { section = "leaders", title = "Raid leader: how to run a raid, step by step" },
    {
        q = "1. Before the raid",
        a = "Set loot to Master Looter, with yourself or an officer who has the addon as master looter.\n\n"
            .. "After New raid, the Raid tab shows a checklist: Master Looter, who has the addon, and when to start. "
            .. "Options... > Versions lists who has the addon.\n\n"
            .. "First time? Group a few raiders and type /rlc groupdemo to walk through a made-up raid together.",
        tab = "versions",
    },
    {
        q = "2. Click New raid (Raid tab)",
        a = "Name it after the instance (MC, BWL), so stars reach wishlists before you zone in. "
            .. "Raiders can now confirm their specs and make their wishlists. "
            .. "To make officers, click a player, then Make officer.",
        tab = "raid",
    },
    {
        q = "3. Ask for wishlists (Raid tab, optional)",
        a = "While wishlists are open, Ask for wishlists sends the whole raid a nudge, once a minute at most. "
            .. "Raiders with no wishlist get a small window listing the raid's drops by boss, for their spec: "
            .. "click the items they want, up to 5, then Done. Raiders who already have one get one chat line "
            .. "with their items. In a fight the window waits until the fight ends. You get a line saying it went out.\n\n"
            .. "You can ask if you are the raid host, an officer, or the group leader or an assistant.",
        tab = "raid",
    },
    {
        q = "4. Click Start raid (Raid tab)",
        a = "Or just pull the first boss. Wishlists and specs close.",
        tab = "raid",
    },
    {
        q = "5. Add the loot (Loot tab)",
        a = "After a kill, open the loot window and click Add from loot. " .. "The items show on everyone's Loot tab.",
        tab = "loot",
    },
    {
        q = "6. For each item: Start, Call roll, Close roll",
        a = "The button for the next step is always in the same place, bottom left, and glows.\n"
            .. "- Pick the item and click Start. Players click I want this.\n"
            .. "- Click Call roll (not during a boss fight). The addon works out who may roll.\n"
            .. "- Wait for the roll timer (15 seconds unless changed) and click Close roll. "
            .. "The highest roll wins.\n\n"
            .. "Officers set the roll timer in Options... on the Raid tab (15 to 60 seconds). "
            .. "It is how long the raid gets to say I want this, and then to roll.\n\n"
            .. "If nobody the item suits wants it, Call roll opens it to everyone. On a wished item only its "
            .. "wishers roll; if just one of them can take it, Call roll gives it to them with no roll and tells the raid why.",
        tab = "loot",
    },
    {
        q = "7. Hand the item over",
        a = "With Master Looter, the addon gives it to the winner from the loot window. "
            .. "If it can't (window closed, full bags), the item goes on the Raid tab's still-to-trade "
            .. "list and glows green in your bags. Trade the winner and it is put in the trade window.",
        tab = "raid",
    },
    {
        q = "8. Fix a mistake",
        a = "- Undo win: take back a wrong win, then click Start to put the item up again. A wished item goes back on "
            .. "its winner's wishlist, so Start gives it to them again. To give it to someone else, use Give to player.\n"
            .. "- Who can roll: change the specs an item is for.\n"
            .. "- Give to player: give it by hand.\n"
            .. "- Unlock or Set spec: on the Raid tab, click the player first.\n\n"
            .. "Everything done by hand is kept in the officer log on the History tab.",
        tab = "loot",
    },
    {
        q = "9. After the raid",
        a = "The raid host clicks End raid on the Raid tab. On the History tab, Discord gives the loot and "
            .. "who was there to paste into Discord, and CSV the same for a spreadsheet.",
        tab = "history",
    },
    {
        q = "Example",
        a = "A boss drops a plate helm with strength. You click Add from loot, pick the helm and click "
            .. "Start. Two warriors and a paladin want it. One warrior already won an item tonight, "
            .. "so only the other two can ask: they click I want this. You click Call roll, they "
            .. "roll, you click Close roll, and the higher roll gets the helm.",
    },

    { section = "start", title = "About, install and update" },
    {
        q = "What does this addon do?",
        a = "It shares out raid loot fairly, without DKP. Everyone gets one item before anyone gets two, "
            .. "and players who come most weeks roll first. "
            .. "You can make a wishlist of items before the raid, rolls use the game's own /roll so nobody can fake one, "
            .. "and every raid is saved in History. The Catalogue lists the raids' loot, boss by boss.",
    },
    {
        q = "Does everyone need the addon?",
        a = "It works best if they do. Players without it can still type /roll and their rolls count, "
            .. "and they can make a wishlist by whispering the raid host: !rlc wish, then shift-click the item "
            .. "(or type its item ID). !rlc clear empties it. They can't click I want this or report their spec.\n\n"
            .. "With no spec on record, they only roll on items that suit every spec of their class. An officer "
            .. "can set their loot spec on the Raid tab.",
    },
    {
        q = "How do I install it?",
        a = "Easiest: find Raid Loot Controller in the CurseForge app (WoW: Forever), which also keeps it "
            .. "up to date.\n\n"
            .. "Or download the installer from the addon's GitHub releases page: Install-RaidLootController.bat "
            .. "on Windows, install-raidlootcontroller.command on Mac or Linux. Run it. "
            .. "It finds WoW: Forever and puts the addon in place.\n\n"
            .. 'If Windows asks "Are you sure you want to run this software?", click Run. '
            .. "If it needs permission for the game folder, press Enter, then Yes. "
            .. "If it can't find the game, it asks for the game folder.\n\n"
            .. "You can also unzip RaidLootController.zip into Interface\\AddOns by hand.",
    },
    {
        q = "How do I update it?",
        a = "With CurseForge, update it there. Otherwise run the same installer again. It replaces the old version and keeps your settings and "
            .. "loot history. If the game is open, type /reload afterwards.\n\n"
            .. "The addon tells you in chat when someone in your guild or group has a newer version.",
    },
    {
        q = "What is demo mode?",
        a = "Type /rlc demo to fill the window with a made-up raid, history and catalogue, to see how "
            .. "everything looks. Nothing is sent or saved. Type /rlc demo again to leave it. "
            .. "It does not open while a raid is live: you would miss the raid's loot.",
    },
    {
        q = "How do I show the addon to a few people at once?",
        a = "Form a group with them, then the group leader types /rlc groupdemo. Everyone in the group with "
            .. "the newest version gets a Join box. Yes puts them in the same made-up raid, with wishlists open: "
            .. "the leader clicks Ask for wishlists and joiners star items in the Catalogue. Then the leader clicks "
            .. "Start raid and the boss loot appears: something for every spec, and each joiner's wishes. Joiners say "
            .. "I want this, /roll and win items, while the leader runs the loot with the glowing buttons. "
            .. "Joiners see the tabs they would in a real raid: raiders get Raid, Catalogue, Help and the roll card, "
            .. "and an assistant or guild officer sees every tab. "
            .. "Your real raids and saved data are left alone, and no item is ever traded or given.\n\n"
            .. "/rlc groupdemo again asks anyone who missed it, or brings everyone back after the leader "
            .. "reloads. /rlc demo leaves; from the leader it ends the demo for everyone. End it before the "
            .. "real raid. It can't start while a raid is running.",
    },

    { section = "rolling", title = "Rolling for loot" },
    {
        q = "How do I roll for an item? Where is the Roll button?",
        a = "On the roll card that pops up (or the Loot tab, under More), click "
            .. GREEN
            .. "I want this"
            .. R
            .. ". The "
            .. GREEN
            .. "Roll (1-100)"
            .. R
            .. " button appears next to it once an officer clicks Call roll, and you can click it if you are "
            .. "allowed to roll for that item. Your roll shows up for everyone. Only your first roll counts.",
        tab = "loot",
    },
    {
        q = "What is the small card that pops up?",
        a = "The roll card. It opens when an item goes up, with the window closed too, and closes a few "
            .. "seconds after someone wins it. It shows the item, a bar counting down the wait before rolls "
            .. "can be called or closed, how many have rolled, and everyone in the roll with the best roll "
            .. "first. The winner is lit in gold.\n\n"
            .. "I want this and Roll work there too, and typing /roll works too. Drag it to move it. The X hides it "
            .. "for that item until rolls are called or you open the window. /rlc card turns it off for good.",
        tab = "loot",
    },
    {
        q = 'Why is a button glowing? What is the "Next:" line?',
        a = "A glowing button is the next thing you can click: New raid, Start raid, Add from loot, "
            .. "Start, Call roll, Close roll, whatever comes next. "
            .. "For raiders, I want this and Roll are on the roll card.\n\n"
            .. 'The "Next:" line at the top of the window says the same in words. '
            .. "The minimap button glows too, in case you closed the window.",
        tab = "loot",
    },
    {
        q = "Why can't I roll on this item?",
        a = "Click Why can't I? on the roll card or the Loot tab (where I want this would be): it names the one rule "
            .. "in your way. Click it five times in a row for a window with the whole story: who the item suits and "
            .. "why, the loot rules, and links to the files they live in. The usual reasons:\n"
            .. "- Rolls have not been called yet.\n"
            .. "- You already won an item this raid. You can roll again if nobody without an item wants it.\n"
            .. "- The item is not for your spec (see Best for: Loot tab, under More).\n"
            .. "- Someone wished for it, so only the players who wished for it roll.\n"
            .. "- You wished for it too, but players without an item who wished for it roll first.\n"
            .. "- You already won an item, and another wisher has not, so that wisher rolls first.\n"
            .. "- Regulars roll first, and you are not one yet.\n"
            .. "- It was a tie, so only the tied players roll again.",
        tab = "loot",
    },
    {
        q = 'What does "Open to everyone" mean?',
        a = "Nobody it was meant for wants it, so anyone who can use it may roll, "
            .. "including players who already won an item. Officers can open an item by hand, "
            .. "but not while someone without an item still wants it.\n\n"
            .. "For players who already won something, or for whom it is off-spec, this is a free roll: "
            .. "winning it does not count as your item.\n\n"
            .. "If it was an item you could have asked for normally, winning it counts as your item. "
            .. "Staying quiet on I want this does not get you a free first item. "
            .. "Such a player also comes first in the open roll, whatever the others rolled.",
    },
    {
        q = "Can I see if an item is an upgrade?",
        a = "Hold Shift while you hover an item on the Loot tab to compare it with what you wear.\n\n"
            .. "When you click I want this, the addon also sends what you wear in that slot. "
            .. "Hover a name in the list to see their gear and the stat change the item would give them. "
            .. "It shows raw stats, not a score: officers judge how big the upgrade is.",
        tab = "loot",
    },
    {
        q = "Does typing /roll in chat count?",
        a = "Yes, while rolls are open and only for 1-100. The Roll button does the same thing. "
            .. "A second roll from the same player is ignored.",
    },
    {
        q = "What happens on a tie?",
        a = "Only the tied players roll again. Everyone else's rolls are cleared, so a lower roll can't sneak in. "
            .. "A tied player who already has an item can't win a second one this way.",
    },
    {
        q = "A boss was pulled while we were rolling.",
        a = "The game can hide rolls during a boss fight. So Roll greys out until the fight ends, and a roll "
            .. "open at the pull is wiped after it: roll again then. Officers can't call or close a roll during "
            .. "a boss fight.",
    },

    { section = "regulars", title = "Regulars and attendance" },
    {
        q = "Who are the regulars? Why do they roll first?",
        a = "A regular came to at least 3 of every 4 of the guild's recent raids: "
            .. "75% of the last 8 raids in this instance. When a regular wants an item that suits them, "
            .. "only the regulars who want it roll first. If none of them want it, everyone rolls as usual.\n\n"
            .. "It rewards turning up, not points. Winning loot never stops you being a regular.\n\n"
            .. "Only nights with 10 or more players in the group count (bench does not make up the 10). "
            .. "Raids within 12 hours of the night's first raid in the same instance count as one night, "
            .. "and you need 75% of that whole night. "
            .. "The Raid tab counts tonight's regulars and marks them in the player list.",
        tab = "raid",
    },
    {
        q = "How does the addon know I was there?",
        a = "The raid host's addon checks the group every minute while the raid is on. "
            .. "You count as at a raid if you were in the group and online for 75% of that time "
            .. "(of the whole night, if the raid was ended and started again). "
            .. "Dropping in for 10 minutes does not count. A wishlist alone does not count either. "
            .. "The clock stops while fewer than half of the raid's recent players are online, "
            .. "so a raid left running after most have gone costs nobody.\n\n"
            .. "Your attendance is on the Stats tab.",
        tab = "stats",
    },
    {
        q = "What is Bench?",
        a = "A player an officer marks as bench (standby) for the night counts as present, "
            .. "so sitting out to make room does not cost you your regular status. "
            .. "Officers mark it on the Raid tab: click Options..., then Bench..., and tick the players from recent raids who are "
            .. "not in the group. For anyone else, click Add by name... at the top of that list and type their "
            .. "full name (First Surname): a guild member's name fills in as you type, and their name then shows "
            .. "in class colour. Or use /rlc bench First Surname. It is in the officer log. Bench does not count toward the 10 players "
            .. "a raid needs to count.",
        tab = "raid",
    },

    { section = "reserves", title = "Wishlists" },
    {
        q = "How do wishlists work?",
        a = "Each raid instance takes up to 5 items from you. Your wishlist is your Catalogue stars: "
            .. "when a raid runs in that instance, your stars go to the raid by themselves, and the Raid tab lists them. "
            .. "You can also add items on the Raid tab: shift-click an item into the box, type its item ID or a name, "
            .. "or click Pick... for a star. Only gear your class and loot spec can use is allowed. "
            .. "It is checked again when the item comes up. You must be in the group when it drops.\n\n"
            .. "If nobody else wished for an item and it is your first win, it's yours when the officer calls it, with no roll. "
            .. "If several players wished for it, only they roll: those without an item yet first, then regulars before others.\n\n"
            .. "Changed your mind? Click Not interested when the item comes up: it leaves your wishlist, and the host "
            .. "leaves you out of it.\n\n"
            .. "No addon? Whisper the raid host: !rlc wish, then shift-click the item (or type its ID). "
            .. "!rlc clear empties your list. The host's addon whispers back.",
        tab = "raid",
    },
    {
        q = "When do wishlists close?",
        a = "At Start raid, when the first item is added, or when the first boss is pulled, "
            .. "whichever comes first. So nobody can wish for an item after seeing it drop.",
        tab = "raid",
    },
    {
        q = "I won an item first. Do I keep my other wishes?",
        a = "Yes. Your other wishes stay on your list, but winning an item takes that item off it.\n\n"
            .. "If you already won an item, other wishers without one roll first. If you are the only wisher, it goes "
            .. "up like any item. If every wisher has won one, you all roll.",
    },
    {
        q = "The raid host left an item off my wishlist.",
        a = "Their copy didn't know the item, or it doesn't suit your loot spec. The rest of your list still counts, "
            .. "and the host's addon tells you which item it left off.",
        tab = "raid",
    },
    {
        q = "A Wishlist window popped up. What is it?",
        a = "Someone running the raid asked everyone for wishlists. The window lists the raid's drops by boss, "
            .. "for your spec. Click an item to star it, up to 5, then Done (Escape closes it too). "
            .. "The window shuts when wishlists close. "
            .. "If you already have a wishlist, you get one chat line with your items instead. "
            .. "In a fight it waits until the fight ends.\n\n"
            .. "If it says the raid's instance isn't known yet, star items in the Catalogue: they reach your "
            .. "wishlist once you are inside.",
        tab = "raid",
    },
    {
        q = "Where do I find items to wish for?",
        a = "The Catalogue tab lists the raids' loot, boss by boss, and how often each item dropped. "
            .. "Pick one and click Wish. Search by name or item ID; names load as you browse, so an item you have "
            .. "not seen yet may need its boss opened first. Tick My spec to see only gear that suits you. "
            .. "The Raid tab's Pick... button adds any of your stars that are not on the list yet.",
        tab = "catalog",
    },

    { section = "specs", title = "Specs" },
    {
        q = "What is my loot spec? I have dual spec.",
        a = "Your loot spec is the spec you want gear for, not the one you play tonight. "
            .. "An off-tank in dps spec still loots as a tank.\n\n"
            .. "The addon guesses it from your talents. Check it once on the Raid tab: click "
            .. GREEN
            .. "Confirm"
            .. R
            .. ", or pick another with "
            .. GREEN
            .. "Change loot spec"
            .. R
            .. ". It is saved for this character. You can change it until wishlists close. "
            .. "After that only an officer can, and not while a roll is open or while you hold a wish.\n\n"
            .. "You must pick a loot spec before you can click I want this on an item "
            .. "limited to some specs.",
        tab = "raid",
    },
    {
        q = "I picked my spec after the raid started.",
        a = "That works between items: not while an item is up, and not for an item you already asked for. "
            .. "The addon sends it for you once the item is done.\n\n"
            .. "Until you have a spec, and after a late one, items open to everyone judge you by class only. "
            .. "If your class could have asked for the item normally, winning it counts as your item.",
    },
    {
        q = "I don't have the addon. What can I roll on?",
        a = "Without the addon you have no loot spec, so you can roll only on items that suit every spec "
            .. "of your class, and on items open to everyone. A win on an open item that any spec of your "
            .. "class could use counts as your item. Ask an officer to set your spec (Set spec), "
            .. "or install the addon.",
    },
    {
        q = 'What does "Best for" on an item mean?',
        a = "The specs the item suits. The addon looks at the armor type (hunters and shamans wear mail, "
            .. "warriors and paladins plate, from level 40), the weapon type, and the stats.\n\n"
            .. "Healing gear goes to healers and spell damage gear to casters. Ranged attack power is for "
            .. "hunters, feral attack power for cat and bear. Defense and block mean tank gear; "
            .. "dodge or parry alone does not. Use: and Equip: lines, hit and crit all count.\n\n"
            .. "Only those specs can roll, unless none of them wants it. Officers can change the list.\n\n"
            .. "Gear no spec takes (strength plate under level 40, strength cloth) shows Best for: nobody. "
            .. "It opens to everyone as a free roll.\n\n"
            .. "Every rule, with examples: docs/SPECS.md on the addon's GitHub page.",
    },

    { section = "officers", title = "More for the raid leader and officers" },
    {
        q = "How do I run the loot?",
        a = "Follow the glowing button. Pick an item on the Loot tab. Only the buttons that fit the item show:\n"
            .. "- Start: put it up so players can say they want it.\n"
            .. "- Call roll: open the rolls. If nobody it suits wants it, it opens to everyone instead.\n"
            .. "- Close roll: the highest roll wins.\n"
            .. "- Open to all: let anyone roll right away.\n"
            .. "- Who can roll: change the specs it is for.\n"
            .. "- Give to player: give it to the player you clicked in the list.\n"
            .. "- Remove item: take it off the list. It still shows in History.\n"
            .. "- Undo win: take back a win given by mistake. The winner is unlocked and the item waits for Start again "
            .. "(a lock an officer set by hand stays). "
            .. "A wished item goes back on its winner's wishlist: to give it to someone else, use Give to player.",
        tab = "loot",
    },
    {
        q = "What can't officers do?",
        a = "The rules hold for officers too:\n"
            .. "- No Unlock, Set spec or Who can roll while a roll is open.\n"
            .. "- No Give to player or Undo win on another item while a roll is open.\n"
            .. "- No Close roll before the roll timer runs out (15 seconds or more), unless only some players may roll "
            .. "(wishers, regulars, a tie) and all of them have rolled.\n"
            .. "- No Call roll or Close roll during a boss fight.\n"
            .. "- No Call roll the moment one regular asks: the other regulars get the wait to ask too.\n"
            .. "- No roll timer change while a roll is open.\n"
            .. "- No spec change for a player holding a wish, once wishlists close.\n"
            .. "- No Open to all while someone without an item wants it, has rolled or is in a tie.\n"
            .. "- No Lock or Set spec for a player who asked for the item that is up.\n"
            .. "- Only the raid host can end the raid.\n"
            .. "- No giving items to players outside the group.\n\n"
            .. "Gives, undos, closes, removals and unlocks always stay in the officer log.",
    },
    {
        q = "How do items get into the addon?",
        a = "Open the boss's loot window and click Add from loot. Or drop an item from your bags on the "
            .. "window, or type /rlc add and shift-click the item.\n\n"
            .. "If loot is not on Master Looter and the item is not in your bags, the addon warns you: "
            .. "whoever looted it must trade it to the winner.",
        tab = "loot",
    },
    {
        q = "How does the winner get the item?",
        a = "Set loot to Master Looter, with the host or an officer as master looter. The master "
            .. "looter's addon gives the item straight from the loot window, but only when the raid "
            .. "host leads the group or is the master looter. If the window is closed, "
            .. "it's put in the trade window the next time they trade the winner. "
            .. "If the give fails (full bags, a unique item, out of range), it goes on that list too.\n\n"
            .. "The Raid tab lists what is still to trade, with the trade time left on bound items, "
            .. "and those items glow green in your bags (with BetterBags, they sit in a "
            .. "RaidLoot: Owed category instead). "
            .. "Trade the winner and the item comes off the list, even if you put it in the window "
            .. "yourself. /rlc owed clears that list. When an owed item has 20 minutes of trade time "
            .. "left, the addon warns you once, with a sound.\n\n"
            .. "If the master looter gives a raid item to someone other than its winner, "
            .. "that shows in everyone's officer log.",
    },
    {
        q = "How do I make someone an officer, or unlock a player?",
        a = "On the Raid tab, click the player, then Make officer (raid host only), Unlock or Set spec. "
            .. "Options... > Bench... marks players who are not in the group.",
        tab = "raid",
    },
    {
        q = "Do we need Master Looter?",
        a = "Yes, it's the way the addon is meant to run. Without it, the game's own Need and Greed "
            .. "rolls come first: the addon only gets an item if everyone passes, and then the host "
            .. "has to loot it and trade it on. Raid drops are bind on pickup, so that also needs the "
            .. "game to allow trading bound loot to the people at the kill.",
    },
    {
        q = "The raid host left or disconnected. What now?",
        a = "If they are coming back, wait: the raid carries on when they do. If not, the group leader "
            .. "clicks New raid on the Raid tab. It asks first: the raid running ends for everyone and goes "
            .. "to History, and a new raid opens for wishlists. Wins from the old raid do not lock anyone in the new one.",
        tab = "raid",
    },
    {
        q = "Two groups joined into one raid. What now?",
        a = "Each group keeps its own raid until the group leader clicks New raid on the Raid tab. "
            .. "Until then loot is split between two raids, and the host and the leader see a warning "
            .. "in chat. Wins and wishlists from the earlier raids don't carry over: everyone makes "
            .. "their wishlist again, and a win before the merge does not lock you in the new raid.",
        tab = "raid",
    },

    { section = "catalog", title = "Catalogue, history and stats" },
    {
        q = "Where are the Loot, History and Stats tabs?",
        a = "Click More, beside the tabs. Raiders see only Raid, Catalogue and Help. The roll card "
            .. "pops up when an item goes up, and that is all a raid night needs, so the window stays shut for them. "
            .. "More stays on until you click Less.\n\n"
            .. "Raid leaders, assistants, guild officers, the raid's officers and the host always see every tab. "
            .. "With the roll card off (/rlc card), the Loot tab stays.",
    },
    {
        q = "What is the Catalogue?",
        a = "A loot list, boss by boss. The loot of The Barrow Deeps, Hyjal Summit and Upper Blackrock Spire "
            .. "is built in and reads not seen yet until it drops. Every rare or better item the addon sees dropping "
            .. "is added too, with how many kills it dropped in. Search it by name or item ID, shift-click to link, "
            .. "or star items for your wishlist.\n\n"
            .. "Items you heard about from others show in grey and say heard: another player's addon saw the drop, "
            .. "yours did not. Seen by names who saw it; hover the item for the full list. "
            .. "Drop chances use only your own kills. "
            .. "Forget... > Loot shared by others clears what others sent. A drop only counts for the instance you are in.\n\n"
            .. "To remove one wrong item or a whole boss, hold Alt and right-click it. Another player's "
            .. "addon can send it back later.",
        tab = "catalog",
    },
    {
        q = "How does the Catalogue know a 5-man from a 40-man?",
        a = "Inside an instance the game says how many players it is for, and the addon keeps that. "
            .. "For places you have not been, it has a list of Forever's dungeons and raids. "
            .. "A new instance not on the list is placed once you, or a player whose addon shares "
            .. "with yours, has been inside. Until then it sits under Size not known.\n\n"
            .. "Click a size heading to fold that section away, and again to open it.",
        tab = "catalog",
    },
    {
        q = "How do I keep a wishlist?",
        a = "On the Catalogue tab, pick an item and click Wish. It gets a star, and the star is your wishlist. "
            .. "Up to 5 stars per raid instance; a full instance says so, so take one off first. "
            .. "Only gear that suits your loot spec can be starred. Click Unwish to take the star off. "
            .. "Once tonight's wishlists close, that doesn't change tonight's list: click Not interested when the "
            .. "item comes up.\n\n"
            .. "Tick Wishlist only to see your starred items from every boss. When one drops you get a chat line "
            .. "and a sound (/rlc wishsound turns the sound off). Item tooltips say On your wishlist. "
            .. "Each character has its own list.\n\n"
            .. "Tick My spec to see only the items that suit your spec. With no boss picked, it lists "
            .. "them from every boss: the quickest way to find things to wish for. It stays on until "
            .. "you turn it off. "
            .. "Hover an item to see who saw it drop and who won it in your saved raids.",
        tab = "catalog",
    },
    {
        q = "I missed a raid. Do I get its drops in my Catalogue?",
        a = "Yes. When you log in, the addon asks your guild for anything you're missing, "
            .. "and someone who was there sends it. You can also click Ask guild.",
        tab = "catalog",
    },
    {
        q = "What is in History?",
        a = "Every raid: who won what, how (roll, open roll, wishlist or given), and everyone's rolls. "
            .. "Hover an item to see the rolls. Removed items show too, and a win that was taken back "
            .. "keeps its old winner and rolls.\n\n"
            .. "Officer log: every item given by hand, win taken back, removed item, lock, unlock, bench "
            .. "(the latest per player) "
            .. "and spec change, each roll an officer closed or wiped, each item marked delivered, "
            .. "master loot given to someone else, and when the raid started and ended, "
            .. "with the officer who did it. Click Officer log to see it all, or hover an item.\n\n"
            .. "Your own History is your record: a resync from the host never shortens your log. "
            .. "A raid not hosted by the group leader shows (unverified).",
        tab = "history",
    },
    {
        q = "Can I post a raid's loot and attendance in Discord?",
        a = "Yes. On the History tab, pick the raid and click Discord: who won what, then who was present, "
            .. "on the bench or there for part of the raid. Click the text, press Ctrl+C, then paste it. A long "
            .. "raid comes in parts Discord takes: paste one, then click Discord again for the next.\n\n"
            .. "CSV gives the same raid for a spreadsheet, one row per player and per item won. Shift-click CSV "
            .. "for every raid at once. Pasted into a sheet, it lands in one column: use Split text to columns "
            .. "(Google Sheets) or Text to Columns (Excel).",
        tab = "history",
    },
    {
        q = "Can I add raids from before the addon?",
        a = "Yes. Copy your raid posts out of Discord, attendance and loot, as many as you like. On the "
            .. "History tab click Import raids..., paste them (Ctrl+V) and click Import. Do it on the copy of "
            .. "whoever hosts your raids: regulars come from the host's History. A post like this works:\n\n"
            .. "10-man Team, Molten Core attendance, Thu 12/17/26 (2 players)\n"
            .. "Paladin (1): TarinAshvale\n"
            .. "Mage (1): MiraHolt\n"
            .. "Thu 12/17, Molten Core\n"
            .. "- MiraHolt [Felheart Robes] · MS 49\n\n"
            .. "- Loot goes to the raid of the same date and place.\n"
            .. "- Loot marked like -Disenchanted- or -sold- is nobody's win.\n"
            .. "- An item the addon has never seen keeps its name, without a link.\n"
            .. "- Name the raid's place as the game does (Molten Core, or MC, BWL, Naxx). Only then does it "
            .. "count toward regulars, for that raid.\n\n"
            .. "A sheet works too: a first row naming Date, Raid and Player, then Kind (present, bench, part, "
            .. "won), Item ID or Item, How (roll, free roll, wishlist or given) and Roll if you have them, one row per player per raid. Dates read "
            .. "like 2026-12-12. Click CSV on any raid to see the layout.\n\n"
            .. "You see what will be added before anything is saved, and lines that can't be read are named in "
            .. "chat. A day History already has a raid is left out, so a night never counts twice. Importing "
            .. "the same raid again replaces it. Delete raid takes one out (not a raid still running).",
        tab = "history",
    },
    {
        q = "What is the Stats tab?",
        a = "Every player from your saved raids: attendance, how many items they won, and when they "
            .. "last won one. Free rolls are counted apart. Use it to check that loot is spread fairly "
            .. "and who turns up. Hover a player to see what they won.",
        tab = "stats",
    },
    {
        q = "Who in the raid or guild has the addon?",
        a = "Versions lists every player known to have the addon, with their version and "
            .. "whether they are in your group. Players without it are not listed. "
            .. "Open it with /rlc versions, or from the top right of the Raid tab (leaders, assistants and officers): "
            .. "the Versions button, or Options... > Versions while a raid runs. "
            .. "Copy list gives the ones in your group as text, to take attendance.\n\n"
            .. "Players answer when you join the group. Check again asks your group and your guild, "
            .. "and so does Ask guild on the Catalogue tab. "
            .. "A v0.8.0 or older copy in the guild shows only after it sends something.\n\n"
            .. "Whisper link (leader and assistants) whispers the download link to group members "
            .. "without the addon: five per click, each player once a day.\n\n"
            .. "Guild answers are spread out, so the list can take up to a minute to fill.",
        tab = "versions",
    },
    {
        q = "What are the RaidLoot lines on item tooltips?",
        a = "What the addon knows about that item: who wished for it tonight, who you still need to "
            .. "trade it to, which boss it drops from (from the Catalogue), and when you last won one. "
            .. "They are on by default; /rlc tooltip (or its Run button under Commands on this tab) turns them off or on.",
        tab = "commands",
    },

    { section = "more", title = "Commands and problems" },
    {
        q = "Can I sort the lists?",
        a = "Yes. Click a column name to sort by it, and click it again to reverse. An arrow shows the "
            .. "column you sorted by.",
    },
    {
        q = "Can I bind a key to open the window?",
        a = "Yes. Open the game's Keybindings, then AddOns, and set Raid Loot Controller.",
    },
    {
        q = "How do I report a bug?",
        a = "Type /rlc report (or its Run button under Commands on this tab). It opens a short report about your "
            .. "addon, game and raid. Copy it and give it to your raid leader with what happened. "
            .. "The addon comes as is, with no support outside the guild it was made for.",
        tab = "commands",
    },
    {
        q = "Will I know when there is a new version?",
        a = "Yes. When someone in your guild or group has a newer version, you get one line in chat. "
            .. "Click the green Click here in it: it shows the download link, ready to copy into your browser. "
            .. "Or run the installer again. "
            .. "You also get it if the raid host's addon sends something yours does not know. "
            .. "On the Raid tab, hover a player to see their version; old ones show as old addon.",
    },
    {
        q = "Does it work with DaylightUI?",
        a = "Yes. With DaylightUI installed (and its Skins module on), the window, its menus and pop-ups "
            .. "(the copy window, the Yes/No box, Import raids, Ask for wishlists) take DaylightUI's look. /rlc daylight (or its Run button under Commands on this tab) "
            .. "turns that off or on; switching it off takes a /reload. Without DaylightUI nothing changes.",
    },
    {
        q = "Can I make the window bigger?",
        a = "Yes. Drag the bottom right corner. Lists and text grow to fill it, and the addon remembers "
            .. "the size and where you put the window. The Opacity slider at the bottom left makes the "
            .. "background see-through (or /rlc opacity 20-100).",
    },
    {
        q = "Slash commands",
        a = "Click Commands at the top of this tab: it lists the /rlc commands you can use right now, each with a "
            .. "Run button. The list follows your role: officers and the raid host see more.\n\n"
            .. "Type /rlc help in chat for the same list. /rlc on its own opens or closes the window.",
        tab = "commands",
    },
    {
        q = "My window shows an old raid or no items.",
        a = "Click Options... > Refresh raid on the Raid tab, or type /rlc sync. The raid host's addon sends you the raid. "
            .. "It also happens by itself when you join the group or reload. "
            .. "The host sends a full refresh at most once every 2 minutes, so wait a little between tries.",
        tab = "raid",
    },
    {
        q = "How do the addons talk to each other?",
        a = "Through hidden addon messages in raid chat. The raid host's addon is in charge: your clicks go "
            .. "to it, it checks the rules, and it tells everyone what changed, within about a second. "
            .. "During a boss fight the game holds addon messages back, so they go out right after the fight.",
    },
    {
        q = "Can the party leader take over my raid?",
        a = "Not from a small party. While you host a raid and are not in a raid group, "
            .. "a new raid can't replace yours. In a raid group, the group leader can still take over.",
    },
    {
        q = "I didn't see the raid chat announcement.",
        a = "The game can block chat messages sent by addons, so the addon also shows "
            .. "its announcements in its own lines in your chat window.",
    },
}

-- The Open button's label for each page an entry points to.
local OPEN_LABEL = {
    loot = "Open Loot tab",
    raid = "Open Raid tab",
    history = "Open History tab",
    stats = "Open Stats tab",
    catalog = "Open Catalogue tab",
    versions = "Open Versions",
    commands = "Open Commands",
}

-- ---- page ---------------------------------------------------------------------

local p = NS.UI.page("help")
local K = NS.Kit
-- Open or closed per section, saved (NS.DB.helpCollapsed: section ->
-- true/false). A section never touched starts closed, except the two step-by-step guides.
local function isCollapsed(section)
    local saved = NS.DB.helpCollapsed and NS.DB.helpCollapsed[section]
    if saved == nil then
        return section ~= "raiders" and section ~= "leaders"
    end
    return saved
end

local refreshHelp
local search = NS.UI.InputBox(p, 230, "Search help", function()
    refreshHelp()
end)
search:SetPoint("TOPLEFT", 8, -2)
-- The Commands page has no tab: it opens from here.
local cmdBtn = NS.UI.Button(p, "Commands", 90, function()
    NS.ShowPage("commands")
end)
cmdBtn:SetPoint("LEFT", search, "RIGHT", 10, 0)
NS.UI.Tip(cmdBtn, "Every /rlc command you can use right now, each with a Run button.")

local sf = CreateFrame("ScrollFrame", nil, p, "UIPanelScrollFrameTemplate")
sf:SetPoint("TOPLEFT", 4, -30)
sf:SetPoint("BOTTOMRIGHT", -26, 4)
local child = CreateFrame("Frame", nil, sf)
child:SetSize(660, 1)
sf:SetScrollChild(child)

local WIDTH = 640

-- Text wraps to the page: a resized window re-wraps and re-lays the entries.
sf:SetScript("OnSizeChanged", function(_, width)
    child:SetWidth(width)
    WIDTH = width - 20
    for _, e in ipairs(ENTRIES) do
        if e.header then
            e.header:SetWidth(WIDTH)
        elseif e.qText then
            e.qText:SetWidth(WIDTH)
            e.aText:SetWidth(WIDTH - 12)
        end
    end
    if p:IsShown() then
        refreshHelp()
    end
end)

-- Shown when a search matches nothing.
local noResults = child:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
noResults:SetPoint("TOPLEFT", 10, -4)
noResults:SetText("No help entries match your search.")
noResults:Hide()

-- Widgets per entry, made once.
local built = false
local function build()
    built = true
    for _, e in ipairs(ENTRIES) do
        if e.section then
            local b = CreateFrame("Button", nil, child)
            b:SetSize(WIDTH, 20)
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            b.text:SetPoint("LEFT", 2, 0)
            -- Gold header that turns white under the mouse (as WoWClearance).
            b:SetScript("OnEnter", function()
                b.text:SetTextColor(1, 1, 1)
            end)
            b:SetScript("OnLeave", function()
                b.text:SetTextColor(1, 0.845, 0.44)
            end)
            b:SetScript("OnClick", function()
                NS.DB.helpCollapsed = NS.DB.helpCollapsed or {}
                NS.DB.helpCollapsed[e.section] = not isCollapsed(e.section)
                refreshHelp()
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            end)
            e.header = b
        else
            e.qText = child:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            e.qText:SetWidth(WIDTH)
            e.qText:SetJustifyH("LEFT")
            e.qText:SetText(K.COLOR.question .. e.q .. "|r")
            e.aText = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            e.aText:SetWidth(WIDTH - 12)
            e.aText:SetJustifyH("LEFT")
            e.aText:SetSpacing(K.HELP.spacing)
            e.aText:SetText(e.a)
            e.aText:SetTextColor(0.85, 0.85, 0.85)
            e.search = (e.q .. " " .. e.a):lower()
            if e.tab then
                e.button = CreateFrame("Button", nil, child, "UIPanelButtonTemplate")
                e.button:SetSize(130, 20)
                e.button:SetText(OPEN_LABEL[e.tab])
                e.button:SetScript("OnClick", function()
                    NS.ShowPage(e.tab)
                end)
            end
        end
    end
end

-- Lay the entries out top to bottom. While searching, only matching
-- entries show, and their sections open.
function refreshHelp()
    if not built then
        build()
    end
    local query = (search:GetText() or ""):lower()
    local searching = query ~= ""
    local hasMatch, section = {}, nil
    for _, e in ipairs(ENTRIES) do
        if e.section then
            section = e.section
        elseif not searching or e.search:find(query, 1, true) then
            e.match = true
            hasMatch[section] = true
        else
            e.match = false
        end
    end

    local y, open, any = 0, false, false
    for _, e in ipairs(ENTRIES) do
        if e.section then
            local show = not searching or hasMatch[e.section]
            any = any or show
            open = show and (searching or not isCollapsed(e.section))
            e.header:SetShown(show)
            if show then
                e.header.text:SetText(K.COLOR.section .. (open and "- " or "+ ") .. e.title .. "|r")
                e.header:SetPoint("TOPLEFT", 0, y)
                y = y - 24
            end
        else
            local show = open and e.match
            e.qText:SetShown(show)
            e.aText:SetShown(show)
            if e.button then
                e.button:SetShown(show)
            end
            if show then
                -- While searching, the matched words show in yellow.
                local q = K.COLOR.question .. e.q .. "|r"
                e.qText:SetText(searching and K.Highlight(q, query, nil, K.COLOR.question) or q)
                e.aText:SetText(searching and K.Highlight(e.a, query) or e.a)
                e.qText:SetPoint("TOPLEFT", 10, y)
                y = y - e.qText:GetStringHeight() - K.HELP.answerGap
                e.aText:SetPoint("TOPLEFT", 22, y)
                y = y - e.aText:GetStringHeight()
                if e.button then
                    e.button:SetPoint("TOPLEFT", 20, y - 6)
                    y = y - 30
                end
                y = y - K.HELP.entryGap
            end
        end
    end
    noResults:SetShown(not any)
    child:SetHeight(math.max(1, -y))
    -- As NS.UI.List: the template keeps its bar while the page fits.
    sf.ScrollBar:SetShown(-y > sf:GetHeight())
end
-- Nothing here reads the session: the window's redraws lay the page out
-- only on first show, after a resize while hidden, or when the saved data
-- (and its collapsed sections) changes, as /rlc demo does. Search, section
-- clicks and a resize while shown call refreshHelp themselves.
local drawnFor, drawnWidth
NS.UI.refresh.help = function()
    if drawnFor ~= NS.DB or drawnWidth ~= WIDTH then
        drawnFor, drawnWidth = NS.DB, WIDTH
        refreshHelp()
    end
end
