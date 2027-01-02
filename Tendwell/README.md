# Tendwell

Healing help for World of Warcraft: Forever that keeps Blizzard's own party, raid and target frames exactly as they are.

## Install

Unzip `Tendwell.zip` straight into `World of Warcraft\_forever_\Interface\AddOns`. You should end up with `AddOns\Tendwell\Tendwell.toc`.

Or add this repo to WowUp: `https://github.com/Dev-VulX/tendwell-addon`

## What it does

- **Curable debuffs:** a pulsing ring on the portrait in the debuff's color (magic, curse, poison, disease). Works in combat.
- **Cure reminder:** hover a glowing portrait to see which of your clicks removes it.
- **Smart cure and rez:** out of combat, left-click a glowing portrait to cure it, or a fallen friend to rez them.
- **Two cure keys that work in combat:** Cure yourself, and Cure whoever you're pointing at (Options > Keybindings > Tendwell).
- **Click reminder:** hover any portrait to see what each of your clicks does; hold Shift, Ctrl or Alt for those sets.
- **Pets too:** cure glow, low health ring and smart cure on pet portraits.
- **Five-second rule marker** under your mana bar (druids too, in any form).
- **Rez helpers:** badges show who is already being rezzed, who has a Soulstone, and which shamans can Reincarnate, so you rez the right person first.
- **Drinking announce and reagent check:** tells the party when you sit down to drink, and warns when you're low on candles, berries, Ankhs and other reagents.
- **What Tendwell can see:** one window shows what the game lets add-ons read, right now and in your last fight.
- **Low health ring and low mana marker** on portraits, in combat too.
- **Your heal-over-time icons** with countdown sweeps.
- **What your heal over time will still heal:** a light green strip on the game's own health bars, starting where their health ends, or after the heal being cast on them, and ending where their health will end up. That end stays put while the bar fills toward it. Healing from your gear counts. Works in combat.
- **Aggro warnings:** when a mob comes off the tank onto someone else, or onto you when you're healing. In Bear Form or Defensive Stance you count as the tank, so it stays quiet.
- **Threat warnings:** "Ease off" before your healing pulls a mob off the tank, and, when you tank, a warning the moment your target turns to someone else and who it's on.
- **Who is it on:** in a group fight, the mobs your group is fighting get a health bar and a colored name over their heads, and your target's name strip gets the same colors. Everybody else keeps a plain name, and it all goes away after the fight. Press **Show me** on the Combat page to preview it.
  - **Tanking:** green is on you, orange is the next one to slip (with two or more on you, the closest one is always orange, and it moves as you pick each one up), pulsing red is on someone else. Druids, warriors and paladins get this too when nobody in the party is marked as the tank.
  - **Doing damage:** green is on someone else, orange means you're about to pull it, pulsing red is on you.
  - **Healing:** the mobs are left alone and your party is watched instead. A party member's portrait, and the name over their head, turns orange when they're close to pulling a mob off the tank and pulsing red when it's on them. In dungeons and raids the game locks the names, so there it's the portraits. Needs group roles, or names under Tank and Healer on the Home page.
  - **A soft chime** when something turns orange. When you tank, it waits until someone is really about to pull a mob off you.
- **Potion buttons:** one press uses your best mana item (mana gem, mana potion, then Demonic Rune), another your best Healthstone or healing potion. Tendwell picks from your bags; both work in combat and can have their own keys.
- **Game combat helpers, switched on for you:** cooldown numbers on your buttons, your heals as floating numbers, and your threat % on the target frame. All drawn by the game, so they work in combat.
- **Smart buffing out of combat:** one button (or one key) casts whatever is missing next: rez, then missing buffs, then ones about to run out. Every class's buffs are built in with sensible defaults per class.
- **The right rank for their level:** buffing someone much lower than you picks the best rank they can have, instead of "Target is too low level".
- **Change buffs on the fly:** right-click any portrait > Tendwell buffs, for just that person or their whole class.
- **Drag an item onto a portrait** to open a trade window.
- **Click the game's cooldown rows:** the small row of spell icons the game draws near your character (its Cooldown Manager) becomes clickable: click an icon to cast it, in combat too. The big row works the same way. Either can be turned off (Class page > Every class). Druids can also click the Maul, Lacerate, Demoralizing Roar and Frenzied Regeneration lights in Bear Form; right-click one for the bear coach.
- **Thanks strangers for you:** when a player outside your group buffs or heals you, your character does /thank at them, at most once every 5 minutes each. Works best with friendly nameplates on. In a fight the game hides who heals you, so buffs and heals over time still on you afterwards are thanked then, and a plain heal mid-fight can't be. Turn it off on the Alerts page.
- **Blizzard built-ins:** turns on the game's own spoken party health alerts and raid frame helpers, without the chatty extras.

Healing clicks come from the game's own Click Casting.

## Class extras (2.6, damage helpers 2.7)

Ideas from the best class add-ons, rebuilt to keep working in a fight. Lights and buttons sit on a small class bar next to the potion buttons (Shift-drag to move it). Turn each one on or off on the Class settings page.

- **Druid**
  - **Mana in Bear and Cat Form:** a thin blue bar under your power bar, so you know if you can shift out and heal.
  - **Innervate button:** casts Innervate on your healer (or whoever with mana is lowest if you're the healer; you, when solo). It glows when their mana is low. It has its own key.
  - **Clearcasting light:** lit while your next spell or ability is free.
  - **Rage light and queued Maul:** in Bear Form, lit when your rage is high; a gold line means Maul is queued.
  - **Frenzied Regeneration prompt:** in Bear Form, lit when your health is low.
  - **Bear coach:** lights for Lacerate stacks and Demoralizing Roar during the fight, then a score and how you compare with your average and with other bears. With a group, it coaches one Swipe, a Lacerate on each enemy, then back to Swipe. If there was something you could have done better, it shows in big letters on your screen, with an ugly horn, and fades by itself; a good fight shows nothing.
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

## Test all: the add-on checkup

Every Last Watch, Tendwell and Stashwise window has a small **Test all** button. It opens the add-on checkup
and starts right away: it tries every feature of all three add-ons, one at a time, spaced out so the game never
throttles you or drops you: anything that talks to the server waits at least 4 seconds after the last one and
until the send queues are empty. It pauses in combat, and it never posts in chat, invites, mails or moves items.
Any error is caught: a step breaking, an error an add-on records while it runs, or the game blocking an action.
When it's done, click **Save for Claude**. The game reloads and writes the report into
`WTF\Account\<account>\SavedVariables`. Send any one of `LastWatch.lua`, `Tendwell.lua` or `Stashwise.lua`:
each holds the whole report, and the last 10 runs are kept. `/checkup` opens it too.

## Settings

Click the minimap button or type `/tw`. Everything is set from the settings pages: Home, Frames, Alerts, Combat, Class, Blizzard and Buffs. Type `/tw test` to preview everything, or `/tw version` to check which version you have.

## Errors get saved

An error recorder ships in all of Dave's add-ons (Last Watch, Tendwell, Stashwise, Handiwork, See You Soon, Chat Scribe). Any error one of them hits is saved with the add-on, version, message, where it happened and how often, in that add-on's own file in `WTF\Account\<account>\SavedVariables`. The first time a new error happens, a small notice pops up with a **Show errors** button; to copy the list, click in the window and press Ctrl+A, then Ctrl+C.

**Sending them in:** off unless you switch it on, in this add-on's settings or under Options > AddOns > Add-on errors. Errors then go to the person who makes the add-on: one at a time, slowly, each different one once, with a count and your character's name. Nothing else is sent.
