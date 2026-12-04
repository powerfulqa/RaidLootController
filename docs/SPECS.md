# How the addon decides who an item is for

When someone asks "why can't I roll on this?" or "why is a hunter allowed on that?", this page is the answer. It lists every rule the addon uses, in full. The code is `Specs.SuitedSpecs` in [RLC_Specs.lua](../RLC_Specs.lua), and [tests/test_specs.lua](../tests/test_specs.lua) checks it.

## The short version

- **No stat weights, no scores, no best-in-slot lists.** The addon never decides who an item is *best* for. It only rules out specs the item is clearly not for.
- Every item goes through **three yes/no checks per spec**: armor type, weapon type, stats. A spec that passes all three is on the item's **Best for** list.
- The item's own **Classes:** line (tier tokens, class sets) limits it further.
- **Officers can change the list** on any item with **Who can roll**. The addon suggests; the raid leader decides.
- If **nobody on the list wants the item**, it opens to everyone as a free roll.

### Why not stat weights?

Weights give a number per spec. A rogue and a hunter score almost the same on an agility leather chest, so a weight cannot say "this is a rogue item". Armor type can: hunters wear mail from level 40. Plain rules are also easy to check by hand, which is the point of this page.

## Step 1: what the addon reads from the item

From the game it takes the item type (armor or weapon), the armor or weapon kind, the slot, the required level, the stats, and the tooltip's `Equip:` and `Use:` lines. Each stat becomes one of these kinds:

| Kind | Comes from |
|---|---|
| Strength | Strength |
| Agility | Agility |
| Intellect | Intellect |
| Spirit | Spirit |
| Attack power | Attack power; melee hit; melee crit; `Equip:` lines with "attack power", "chance to hit" or "critical strike" |
| Ranged attack power | Ranged attack power |
| Feral attack power | Feral attack power; "attack power by N in Cat, Bear..." |
| Spell damage | Spell damage; spell hit; spell crit; "damage done by Fire spells" and the like |
| Healing | Healing; "healing done"; "healing spells"; "critical strike with Holy spells" |
| Spell damage and healing | "damage and healing" counts as both |
| Defense | Defense; block |

Stamina, armor, resistances, dodge and parry are **not** read. They do not tell specs apart (agility gear carries dodge too).

Each tooltip line is read most-specific first and the matched words are removed, so "ranged attack power" is not also counted as "attack power", and spell hit is not also melee hit.

## Step 2: the three checks

A spec must pass all three.

### Check 1: armor

| Class | Item needs level 40 or more | Below level 40 |
|---|---|---|
| Warrior, Paladin | Plate | Mail |
| Hunter, Shaman | Mail | Leather |
| Rogue, Druid | Leather | Leather |
| Priest, Mage, Warlock | Cloth | Cloth |

A class takes **only its heaviest type**. A warrior does not roll on mail at level 60, and a hunter does not roll on leather.

- **No armor rule:** cloaks, rings, necks, trinkets and held-in-off-hand items.
- **Shields:** only Protection warriors, Holy and Protection paladins, and Elemental and Restoration shamans.
- **Relics:** librams to paladins, idols to druids, totems to shamans.

### Check 2: weapons

| Spec | Weapons |
|---|---|
| Warrior: Arms | Two-handed axe, mace, sword; polearm; bow, gun, crossbow, thrown |
| Warrior: Fury | One- and two-handed axe, mace, sword; fist; polearm; bow, gun, crossbow, thrown |
| Warrior: Protection | One-handed axe, mace, sword; fist; bow, gun, crossbow, thrown |
| Paladin: Holy | One-handed mace, sword |
| Paladin: Protection | One-handed axe, mace, sword |
| Paladin: Retribution | Two-handed axe, mace, sword; polearm |
| Hunter (all) | One- and two-handed axe and sword; polearm; staff; bow, gun, crossbow, thrown. **Never daggers or fist weapons.** |
| Rogue (all) | Dagger; one-handed sword, mace; fist; bow, gun, crossbow, thrown |
| Priest (all) | One-handed mace; staff; dagger; wand |
| Shaman: Elemental, Restoration | One-handed mace, axe; staff; dagger |
| Shaman: Enhancement | One- and two-handed axe and mace; fist |
| Mage, Warlock (all) | One-handed sword; staff; dagger; wand |
| Druid: Balance, Restoration | One-handed mace; staff; dagger |
| Druid: Feral (cat), Feral (bear) | Two-handed mace; staff |

### Check 3: stats

Skipped when the item has none of the kinds in step 1 (a stamina-only item, a trinket with no stats). Otherwise **both** parts must hold:

**a) The spec wants at least one of the item's stats.**

| Spec | Wants |
|---|---|
| Warrior Arms, Fury; Paladin Retribution; Rogue; Shaman Enhancement | Strength, agility, attack power |
| Warrior Protection | Defense, strength, agility |
| Paladin Protection | Defense, strength |
| Hunter (all) | Agility, attack power, ranged attack power, intellect |
| Druid Feral (cat) | Strength, agility, attack power, feral attack power |
| Druid Feral (bear) | Defense, strength, agility, feral attack power |
| Paladin Holy; Priest Discipline, Holy; Shaman Restoration; Druid Restoration | Intellect, spirit, healing |
| Priest Shadow; Druid Balance | Intellect, spirit, spell damage |
| Shaman Elemental; Mage; Warlock | Intellect, spell damage |

**b) For every stat group the item carries, the spec wants one of the item's stats from that group.**

| Group | Stats |
|---|---|
| Physical | Strength, agility, attack power |
| Spell | Spell damage, healing |
| Tank | Defense |
| Ranged | Ranged attack power |
| Feral | Feral attack power |

Two exceptions:

- **Defense makes it a tank item.** A spec that wants defense takes an item with defense whatever other groups it carries (hit or crit read as attack power). Without this, a defense and hit neck suited nobody.
- **When the groups leave nobody, they are dropped.** Paladin plate with strength and healing carries the Physical and Spell groups, and no plate spec wants both. The item then goes to every spec that passes rule 1, the weapon rule and (a): here all paladins and warriors, instead of the whole raid.

Intellect and spirit are in no group, so they never decide anything alone. This is what stops a hunter (who wants intellect) rolling on a spell damage staff: the staff carries the spell group, and hunters want nothing from it. It also stops a mage rolling on healing cloth.

## Step 3: the Classes line

If the tooltip says `Classes: Priest, Mage`, every other class is out, whatever the three checks said.

Items that are neither armor nor weapons (tokens, recipes, bags) get no spec limit. Only their Classes line applies.

## Worked examples

Each line is real output of the addon's code, level 60 items unless marked.

| Item | Best for |
|---|---|
| Leather chest, agility + stamina | Rogue, Druid (Feral cat, Feral bear) |
| Mail chest, agility + intellect | Hunter, Shaman (Enhancement) |
| Cloth helm, intellect + spell damage | Priest (Shadow), Mage, Warlock |
| Cloth helm, intellect + healing | Priest (Discipline, Holy) |
| Cloth helm, intellect + spirit | Priest, Mage, Warlock |
| Plate chest, strength + stamina | Warrior, Paladin (Protection, Retribution) |
| Plate chest, strength + defense | Warrior (Protection), Paladin (Protection) |
| Neck, stamina + defense + hit | Warrior (Protection), Paladin (Protection), Druid (Feral bear) |
| Plate belt, strength + intellect + damage and healing | Paladin, Warrior |
| Plate chest, stamina only | Warrior, Paladin |
| Mail chest, agility, level 30 | Warrior, Paladin (Retribution) |
| Leather chest, agility, level 30 | Hunter, Rogue, Shaman (Enhancement), Druid (Feral cat, Feral bear) |
| Cloak, agility | Warrior, Paladin (Retribution), Hunter, Rogue, Shaman (Enhancement), Druid (Feral cat, Feral bear) |
| Dagger, agility | Rogue |
| Staff, intellect + spell damage | Priest (Shadow), Shaman (Elemental), Mage, Warlock, Druid (Balance) |
| Staff, agility + strength | Hunter, Druid (Feral cat, Feral bear) |
| Two-handed mace, strength + feral attack power | Druid (Feral cat, Feral bear) |
| Bow, agility | Warrior, Hunter, Rogue |
| Shield, intellect + healing | Paladin (Holy), Shaman (Restoration) |
| Shield, strength + defense | Warrior (Protection), Paladin (Protection) |
| Ring, attack power | Warrior (Arms, Fury), Paladin (Retribution), Hunter, Rogue, Shaman (Enhancement), Druid (Feral cat) |
| Ring, spell damage + healing | Paladin (Holy), Priest, Shaman (Elemental, Restoration), Mage, Warlock, Druid (Balance, Restoration) |
| Trinket, no readable stats | Everyone |
| Libram | Paladin |

## How the list is used in a raid

- The Loot tab shows the list as **Best for**. Only those specs can click **I want this** and roll.
- If none of them wants the item, it opens to everyone as a free roll.
- If **no spec passes** (strength plate under level 40, strength or agility cloth), the list says **nobody** and the item opens to everyone as a free roll.
- In an open roll, players without an item it suits come first, whatever anyone else rolled. That win counts as their item.
- **Your loot spec** is the spec you want gear for, not the one you play tonight. The addon guesses it from your talents (the tree with the most points; the Feral tree guesses cat). Confirm it or change it on the Raid tab. It locks when the raid starts; after that only an officer can change it.
- **Players without the addon** have no loot spec on record, so they can roll only on items that suit **every** spec of their class. An officer can set their spec with **Set spec**.

## When it gets one wrong

The rules are deliberately simple, so some items will land oddly (an off-set piece a class does use, a stat the client spells in a way the addon does not read yet).

- **On the night:** an officer selects the item and clicks **Who can roll**: Suggested (this page's rules), Any spec, or tick specs by hand. It changes the list for that item only.
- **Afterwards:** type `/rlc report` in game and pass it to your raid leader with the item link and the specs you expected. Rule changes come with a test so they stay fixed.

Known limits:

- The `Equip:` and `Use:` phrases are read in English. On other languages the plain stats (strength, agility, intellect, spirit and so on) still work.
- An item the game has not loaded yet is judged once it loads.
