# Tendwell

HealBot-style healing help on Blizzard's own party frames, for World of Warcraft: Forever.

**Download:** grab `Tendwell.zip` from the [latest release](https://github.com/Dev-VulX/tendwell-addon/releases/latest) and unzip it straight into `World of Warcraft\_forever_\Interface\AddOns`.

**WowUp:** add `https://github.com/Dev-VulX/tendwell-addon` as an add-on from GitHub and it will pick up new versions.

See [Tendwell/README.md](Tendwell/README.md) for what it does.

## Class extras (2.6, damage helpers 2.7)

Ideas from the best class add-ons, rebuilt to keep working in a fight. Lights and buttons sit on a small class bar next to the potion buttons (Shift-drag to move it). Turn each one on or off on the Class settings page.

- **Druid**
  - **Mana in Bear and Cat Form:** a thin blue bar under your power bar, so you know if you can shift out and heal.
  - **Innervate button:** casts Innervate on your healer (or whoever with mana is lowest if you're the healer; you, when solo). It glows when their mana is low. It has its own key.
  - **Clearcasting light:** lit while your next spell or ability is free.
  - **Rage light and queued Maul:** in Bear Form, lit when your rage is high; a gold line means Maul is queued.
  - **Frenzied Regeneration prompt:** in Bear Form, lit when your health is low.
  - **Bear coach:** lights for Lacerate stacks and Demoralizing Roar during the fight, then a score and how you compare with your average and with other bears. With a group, it coaches one Swipe, a Lacerate on each enemy, then back to Swipe. If there was something you could have done better, it shows in big letters on your screen, with an ugly horn, and fades by itself; a good fight shows nothing.
  - **Threat watch:** in a group, a small list during the fight of who has a mob that should be yours and who's close to pulling one; afterwards, how well you held them and who pulls off you.
  - **Damage coach** (warrior, rogue, hunter, mage, shaman, priest, paladin, warlock, Cat Form): lights for what's worth keeping up, and your last fight next to your own average.
- **Priest**
  - **Weakened Soul on portraits:** a small icon with a countdown on anyone who can't be shielded again yet.
  - **Fear Ward button:** casts Fear Ward on the tank. It glows when your ward on them is gone, and has its own key.
  - **Fear Ward warning:** 10 seconds before it runs out in a fight, and when it's gone.
- **Paladin**
  - **Shared blessings, PallyPower style:** Tendwell paladins in a group tell each other which blessing each class gets, and move off any blessing another paladin already covers.
- **Warlock**
  - **Soulstone button:** uses your best soulstone on your target when it's a friendly player, otherwise on your healer (you, when you're the healer or solo), in combat too. It glows when they don't have one; with no stone in your bags it makes one. It has its own key.
  - **Healthstone button:** makes a Healthstone and glows when you have none. The number on it is your Soul Shard count. It has its own key.
  - **Life Tap light:** lit when your mana is below the level you pick.
  - **Nightfall light:** lit when your next Shadow Bolt is instant. It only appears once you have the Nightfall talent.
  - **No demon out:** a reminder between fights.
- **Every class**
  - **Racial ability buttons:** both of your race's active abilities (Escape Artist and Eureka! for gnomes, Stoneform for dwarves, Shadowmeld for night elves, and every other race's) on the class bar with their cooldowns. Only the ones your character has show, and each can have its own key.
  - **Your debuffs on your target:** a row of icons showing only the DoTs, curses and stings you put on your target, with the time left. The game draws it, so it's exact and works in combat. Turn on a second row for your focus to keep two enemies dotted. (For seconds on the icons, turn on Options > Action Bars > Show Numbers for Cooldowns.)
  - **Missing self buff at the pull:** a warning when Inner Fire (or your armor, shield, aura or weapon enchant) is missing as a fight starts or when you enter a dungeon.
  - **Wand check:** priests, mages and warlocks get a warning when no wand is equipped.

## Errors get saved

An error recorder ships in all of Dave's add-ons (Last Watch, Tendwell, Stashwise, Handiwork, See You Soon, Chat Scribe). Any error one of them hits is saved with the add-on, version, message, where it happened and how often, in that add-on's own file in `WTF\Account\<account>\SavedVariables`. The first time a new error happens, a small notice pops up with a **Show errors** button; to copy the list, click in the window and press Ctrl+A, then Ctrl+C.
