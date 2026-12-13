# Tendwell

HealBot-style healing help on Blizzard's own party frames, for World of Warcraft: Forever.

**Download:** grab `Tendwell.zip` from the [latest release](https://github.com/Dev-VulX/tendwell-addon/releases/latest) and unzip it straight into `World of Warcraft\_forever_\Interface\AddOns`.

**WowUp:** add `https://github.com/Dev-VulX/tendwell-addon` as an add-on from GitHub and it will pick up new versions.

See [Tendwell/README.md](Tendwell/README.md) for what it does.

## Class extras (2.6)

Ideas from the best class add-ons, rebuilt to keep working in a fight. Lights and buttons sit on a small class bar next to the potion buttons (Shift-drag to move it). Turn each one on or off on the Class settings page.

- **Druid**
  - **Mana in Bear and Cat Form:** a thin blue bar under your power bar, so you know if you can shift out and heal.
  - **Innervate button:** casts Innervate on your healer (or whoever with mana is lowest if you're the healer; you, when solo). It glows when their mana is low. It has its own key.
  - **Clearcasting light:** lit while your next spell or ability is free.
  - **Rage light and queued Maul:** in Bear Form, lit when your rage is high; a gold line means Maul is queued.
  - **Frenzied Regeneration prompt:** in Bear Form, lit when your health is low.
- **Priest**
  - **Weakened Soul on portraits:** a small icon with a countdown on anyone who can't be shielded again yet.
  - **Fear Ward button:** casts Fear Ward on the tank. It glows when your ward on them is gone, and has its own key.
  - **Fear Ward warning:** 10 seconds before it runs out in a fight, and when it's gone.
- **Paladin**
  - **Shared blessings, PallyPower style:** Tendwell paladins in a group tell each other which blessing each class gets, and move off any blessing another paladin already covers.
- **Every class**
  - **Missing self buff at the pull:** a warning when Inner Fire (or your armor, shield, aura or weapon enchant) is missing as a fight starts or when you enter a dungeon.
  - **Wand check:** priests, mages and warlocks get a warning when no wand is equipped.
