-- Tendwell 1.8
-- Keeps Blizzard's own party and raid frames exactly as they are and adds:
--   * a pulsing glow around a portrait when that person has a debuff YOU can cure
--   * a red flash when someone other than the tank pulls a mob onto themselves
--   * small icons with countdown swipes for your heal-over-time spells
--   * party portraits fade when that person is out of healing range
--   * a badge when one of your buffs is missing / expiring, or when someone is dead
--   * chat lines, on-screen warnings and a different sound for each kind of alert
--   * drag an item from your bags onto a portrait to open a trade window
--   * threat warnings (before you pull, or when you lose aggro as the tank)
--   * enemy nameplates colored by who the mob is on, in a group (2.11.12)
--   * one-press mana and healing potion buttons that pick your best item
--   * class extras: druid mana in forms, Innervate and bear lights, priest
--     Weakened Soul and Fear Ward, paladin blessing sharing (2.6)
-- Healing clicks come from the game's own Click Casting, which already works on these frames.

local ADDON = ...
BINDING_HEADER_TENDWELL = "Tendwell"
_G["BINDING_NAME_CLICK TendwellBuffButton:LeftButton"] = "Cast next missing buff"
_G["BINDING_NAME_CLICK TendwellCureMeButton:LeftButton"] = "Cure yourself (works in combat)"
_G["BINDING_NAME_CLICK TendwellCureHoverButton:LeftButton"] = "Cure whoever you're pointing at (works in combat)"
_G["BINDING_NAME_CLICK TendwellManaPotionButton:LeftButton"] = "Use your best mana potion (works in combat)"
_G["BINDING_NAME_CLICK TendwellHealthPotionButton:LeftButton"] = "Use your best Healthstone or healing potion (works in combat)"
_G["BINDING_NAME_CLICK TendwellInnervateButton:LeftButton"] = "Druid: Innervate your healer (works in combat)"
_G["BINDING_NAME_CLICK TendwellFearWardButton:LeftButton"] = "Priest: Fear Ward the tank (works in combat)"
_G["BINDING_NAME_CLICK TendwellSoulstoneButton:LeftButton"] = "Warlock: Soulstone your target (or your healer)"
_G["BINDING_NAME_CLICK TendwellHealthstoneButton:LeftButton"] = "Warlock: make a Healthstone"
_G["BINDING_NAME_CLICK TendwellLifeTapButton:LeftButton"] = "Warlock: Life Tap (works in combat)"
_G["BINDING_NAME_CLICK TendwellNightfallButton:LeftButton"] = "Warlock: Shadow Bolt your target (instant when Nightfall lights up)"
for i, n in ipairs({ "Stoneform", "Escape Artist", "Eureka!", "Will to Survive", "Perception", "Elune's Light", "Shadowmeld",
    "Walk on Air", "Read Ley Line", "Blood Fury", "Shatter Curse", "War Stomp", "Cultivation", "Berserking",
    "Rapid Regeneration", "Will of the Forsaken", "Cannibalize", "Skysight" }) do
    _G["BINDING_NAME_CLICK TendwellRacial" .. i .. ":LeftButton"] = "Racial: " .. n
end
local PW = CreateFrame("Frame")
local UI = {} -- settings screen and tooltip state
local db

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
-- Every buff each class can keep up, with smart defaults for who gets what.
-- (WoW Forever: Light, Salvation and Sanctuary blessings were removed;
--  every paladin learns Kings at 20; every priest learns Divine Spirit at 30.)
--
-- kind = "unit"   cast on group members; each class can get a different pick
--        "self"   only on you
--        "weapon" a weapon enchant on your main hand (16) or off hand (17)
-- choices: what can be cast. "single" is the one-target version, "group" the
--          party/class-wide version (used when "Use group versions" is on).
-- mine = true: only counts if YOU cast it (one blessing per paladin per person)
-- block: picks that make no sense for a class (no Wisdom on a warrior)
-- defaults: per receiving class; "none" = don't buff that class
-- tank: what the tank gets ("class" = same as their class)
---------------------------------------------------------------------------
local CLASS_ORDER = { "WARRIOR", "ROGUE", "HUNTER", "SHAMAN", "PALADIN", "DRUID", "MAGE", "PRIEST", "WARLOCK" }
local MELEE   = { WARRIOR = true, ROGUE = true }
local CASTERS = { MAGE = true, PRIEST = true, WARLOCK = true }

local function PerClass(fn)
    local t = {}
    for _, c in ipairs(CLASS_ORDER) do t[c] = fn(c) end
    return t
end
local ALL_ON   = PerClass(function() return "on" end)
local ALL_OFF  = PerClass(function() return "none" end)
local MANA_ON  = PerClass(function(c) return MELEE[c] and "none" or "on" end)
-- Spirit only matters to healers and casters
local SPIRIT_ON = PerClass(function(c) return (MELEE[c] or c == "HUNTER") and "none" or "on" end)

local BUFF_SLOTS = {
    PALADIN = {
        { id = "blessing", label = "Blessing", kind = "unit", mine = true,
          help = "Warriors and rogues never get Wisdom; mages, priests and warlocks never get Might. Hunters, shamans, paladins and druids can have either.",
          choices = {
            { id = "might",  name = "Might",  single = "Blessing of Might",  group = "Greater Blessing of Might" },
            { id = "wisdom", name = "Wisdom", single = "Blessing of Wisdom", group = "Greater Blessing of Wisdom" },
            { id = "kings",  name = "Kings",  single = "Blessing of Kings",  group = "Greater Blessing of Kings" },
          },
          block = { WARRIOR = { wisdom = true }, ROGUE = { wisdom = true },
                    MAGE = { might = true }, PRIEST = { might = true }, WARLOCK = { might = true } },
          defaults = { WARRIOR = "might", ROGUE = "might", HUNTER = "might", SHAMAN = "wisdom",
                       PALADIN = "wisdom", DRUID = "wisdom", MAGE = "wisdom", PRIEST = "wisdom", WARLOCK = "wisdom" },
          tank = "class" },
        { id = "aura", label = "Aura", kind = "self", default = "devotion", mine = true, anyChoice = true,
          help = "Reminds you when no aura of yours is up. Any aura counts, but if another paladin already runs one, Tendwell picks a different one for you, since auras don't stack. Uses the next one you know if your pick isn't learned yet.",
          choices = {
            { id = "devotion",      name = "Devotion",          single = "Devotion Aura" },
            { id = "retribution",   name = "Retribution",       single = "Retribution Aura" },
            { id = "concentration", name = "Concentration",     single = "Concentration Aura" },
            { id = "sanctity",      name = "Sanctity",          single = "Sanctity Aura" },
            { id = "shadow",        name = "Shadow Resistance", single = "Shadow Resistance Aura" },
            { id = "frost",         name = "Frost Resistance",  single = "Frost Resistance Aura" },
            { id = "fire",          name = "Fire Resistance",   single = "Fire Resistance Aura" },
            { id = "crusader",      name = "Crusader",          single = "Crusader Aura" },
          } },
        { id = "rfury", label = "Righteous Fury", kind = "self", default = "none",
          help = "Turn on when you tank.",
          choices = { { id = "on", name = "Righteous Fury", single = "Righteous Fury" } } },
    },
    PRIEST = {
        { id = "fort", label = "Fortitude", kind = "unit", defaults = ALL_ON, tank = "class",
          choices = { { id = "on", name = "Fortitude", single = "Power Word: Fortitude", group = "Prayer of Fortitude" } } },
        { id = "spirit", label = "Divine Spirit", kind = "unit", defaults = SPIRIT_ON, tank = "class",
          help = "Spirit only helps mana regen, so warriors, rogues and hunters are off by default.",
          choices = { { id = "on", name = "Divine Spirit", single = "Divine Spirit", group = "Prayer of Spirit" } } },
        { id = "shadowprot", label = "Shadow Protection", kind = "unit", defaults = ALL_OFF, tank = "class",
          help = "Situational: turn on for shadow-heavy fights.",
          choices = { { id = "on", name = "Shadow Protection", single = "Shadow Protection", group = "Prayer of Shadow Protection" } } },
        { id = "fearward", label = "Fear Ward", kind = "unit", defaults = ALL_OFF, tank = "on",
          help = "On the tank by default.",
          choices = { { id = "on", name = "Fear Ward", single = "Fear Ward" } } },
        { id = "innerfire", label = "Inner Fire", kind = "self", default = "on",
          choices = { { id = "on", name = "Inner Fire", single = "Inner Fire" } } },
    },
    MAGE = {
        { id = "int", label = "Arcane Intellect", kind = "unit", defaults = MANA_ON, tank = "class",
          help = "Everyone with mana. Warriors and rogues are off by default.",
          choices = { { id = "on", name = "Arcane Intellect", single = "Arcane Intellect", group = "Arcane Brilliance" } } },
        { id = "magic", label = "Amplify / Dampen Magic", kind = "unit", mine = true, defaults = ALL_OFF, tank = "class",
          help = "Amplify = more healing taken, Dampen = less magic damage taken. Off by default.",
          choices = {
            { id = "amplify", name = "Amplify Magic", single = "Amplify Magic" },
            { id = "dampen",  name = "Dampen Magic",  single = "Dampen Magic" },
          } },
        { id = "armor", label = "Armor", kind = "self", default = "ice",
          help = "Uses the next one you know if your pick isn't learned yet.",
          choices = {
            { id = "ice",   name = "Ice Armor",   single = "Ice Armor" },
            { id = "frost", name = "Frost Armor", single = "Frost Armor" },
            { id = "mage",  name = "Mage Armor",  single = "Mage Armor" },
          } },
    },
    DRUID = {
        { id = "mark", label = "Mark of the Wild", kind = "unit", defaults = ALL_ON, tank = "class",
          choices = { { id = "on", name = "Mark of the Wild", single = "Mark of the Wild", group = "Gift of the Wild" } } },
        { id = "thorns", label = "Thorns", kind = "unit", defaults = ALL_OFF, tank = "on",
          help = "On the tank by default.",
          choices = { { id = "on", name = "Thorns", single = "Thorns" } } },
        -- Omen of Clarity is passive in WoW Forever: nothing to cast, so no reminder
    },
    WARLOCK = {
        { id = "armor", label = "Armor", kind = "self", default = "demonarmor",
          help = "Uses Demon Skin until you learn Demon Armor.",
          choices = {
            { id = "demonarmor", name = "Demon Armor", single = "Demon Armor" },
            { id = "demonskin",  name = "Demon Skin",  single = "Demon Skin" },
          } },
        { id = "soulstone", label = "Soulstone", kind = "unit", mine = true, defaults = ALL_OFF, tank = "class", healer = "on",
          help = "Uses the best Soulstone in your bags. On your friendly target, else the healer.",
          choices = { { id = "on", name = "Soulstone", item = "Soulstone", match = "suffix", aura = "Soulstone Resurrection" } } },
        { id = "breath", label = "Unending Breath", kind = "unit", defaults = ALL_OFF, tank = "class",
          help = "For underwater areas. Off by default.",
          choices = { { id = "on", name = "Unending Breath", single = "Unending Breath" } } },
    },
    WARRIOR = {
        { id = "shout", label = "Battle Shout", kind = "self", default = "on",
          help = "Needs rage, so it only lights up when you can cast it.",
          choices = { { id = "on", name = "Battle Shout", single = "Battle Shout" } } },
        { id = "cshout", label = "Commanding Shout", kind = "self", default = "none",
          help = "Extra health for the group. Off by default; turn on when you tank.",
          choices = { { id = "on", name = "Commanding Shout", single = "Commanding Shout" } } },
    },
    HUNTER = {
        { id = "trueshot", label = "Trueshot Aura", kind = "self", default = "on",
          choices = { { id = "on", name = "Trueshot Aura", single = "Trueshot Aura" } } },
        { id = "aspect", label = "Aspect", kind = "self", default = "none",
          help = "Off by default since you swap aspects a lot.",
          choices = {
            { id = "hawk",    name = "Aspect of the Hawk",    single = "Aspect of the Hawk" },
            { id = "monkey",  name = "Aspect of the Monkey",  single = "Aspect of the Monkey" },
            { id = "cheetah", name = "Aspect of the Cheetah", single = "Aspect of the Cheetah" },
            { id = "wild",    name = "Aspect of the Wild",    single = "Aspect of the Wild" },
          } },
    },
    SHAMAN = {
        { id = "lshield", label = "Shield", kind = "self", default = "lightning",
          help = "Lightning Shield for damage, Water Shield for mana (healing).",
          choices = {
            { id = "lightning", name = "Lightning Shield", single = "Lightning Shield" },
            { id = "water",     name = "Water Shield",     single = "Water Shield" },
          } },
        { id = "earthshield", label = "Earth Shield", kind = "unit", mine = true, defaults = ALL_OFF, tank = "on", healer = "class",
          help = "One target at a time. On the tank by default.",
          choices = { { id = "on", name = "Earth Shield", single = "Earth Shield" } } },
        { id = "imbue", label = "Weapon imbue", kind = "weapon", slot = 16, default = "windfury",
          help = "Uses the next one you know if your pick isn't learned yet.",
          choices = {
            { id = "windfury",    name = "Windfury Weapon",    single = "Windfury Weapon" },
            { id = "rockbiter",   name = "Rockbiter Weapon",   single = "Rockbiter Weapon" },
            { id = "flametongue", name = "Flametongue Weapon", single = "Flametongue Weapon" },
            { id = "frostbrand",  name = "Frostbrand Weapon",  single = "Frostbrand Weapon" },
          } },
    },
    ROGUE = {
        { id = "mhpoison", label = "Main hand poison", kind = "weapon", slot = 16, default = "instant",
          help = "Uses the best rank in your bags.",
          choices = {
            { id = "instant",   name = "Instant Poison",      item = "Instant Poison" },
            { id = "deadly",    name = "Deadly Poison",       item = "Deadly Poison" },
            { id = "crippling", name = "Crippling Poison",    item = "Crippling Poison" },
            { id = "mind",      name = "Mind-numbing Poison", item = "Mind-numbing Poison" },
            { id = "wound",     name = "Wound Poison",        item = "Wound Poison" },
          } },
        { id = "ohpoison", label = "Off hand poison", kind = "weapon", slot = 17, default = "deadly",
          help = "Uses the best rank in your bags.",
          choices = {
            { id = "deadly",    name = "Deadly Poison",       item = "Deadly Poison" },
            { id = "instant",   name = "Instant Poison",      item = "Instant Poison" },
            { id = "crippling", name = "Crippling Poison",    item = "Crippling Poison" },
            { id = "mind",      name = "Mind-numbing Poison", item = "Mind-numbing Poison" },
            { id = "wound",     name = "Wound Poison",        item = "Wound Poison" },
          } },
    },
}
for cls, slots in pairs(BUFF_SLOTS) do
    for _, slot in ipairs(slots) do slot.key = cls .. ":" .. slot.id; slot.caster = cls end
end

-- Old-style extra buffs (anything you type in yourself on the Buffs page)
local CLASS_DEFAULTS = {}

local REZ_SPELLS = { "Redemption", "Resurrection", "Ancestral Spirit", "Revive", "Rebirth" }

-- Cure spells and what each removes (for the hover reminder)
local CURES = {
    { "Purify",              Poison = true, Disease = true },
    { "Cleanse",             Magic = true, Poison = true, Disease = true },
    { "Remove Curse",        Curse = true },
    { "Remove Lesser Curse", Curse = true },
    { "Cure Poison",         Poison = true },
    { "Abolish Poison",      Poison = true },
    { "Dispel Magic",        Magic = true },
    { "Cure Disease",        Disease = true },
    { "Abolish Disease",     Disease = true },
    { "Purify Disease",      Disease = true },
    { "Remove Corruption",   Curse = true, Poison = true },
    { "Nature's Cure",       Magic = true, Curse = true, Poison = true },
    { "Purify Spirit",       Magic = true, Curse = true },
    { "Cleanse Spirit",      Curse = true },
    { "Detox",               Poison = true, Disease = true },
    { "Cleanse Toxins",      Poison = true, Disease = true },
}
local CURE_TYPES = { "Magic", "Curse", "Poison", "Disease" }

local DEFAULTS = {
    chat = true,          -- chat lines
    screen = true,        -- big warning text in the middle of the screen
    sound = true,         -- sounds
    debuffGlow = true,    -- glow around portraits with a debuff you can cure
    buffBadges = true,    -- badge on portraits missing your buffs
    dragTrade = true,     -- drop an item on a portrait to trade
    aggro = true,         -- red flash when a non-tank gets hit
    selfAggro = true,     -- warn when a mob turns on YOU (not the tank)
    selfAggroSolo = false, -- ...also when you're not in a group (off: solo you always have aggro)
    rangeFade = true,     -- fade party portraits that are out of range
    hotPreview = true,    -- what your heal over time has left to heal, as a light green strip on the game's health bar (2.14.0)
    hots = true,          -- your heal-over-time icons on portraits
    deaths = true,        -- dead-member reminder after combat
    cureTip = true,       -- hover a glowing portrait to see which click cures it
    smartCure = true,     -- out of combat, left-click a glowing portrait to cast the right cure
    smartRez = true,      -- out of combat, left-click a dead party member's portrait to rez them
    clickTip = true,      -- hover a portrait to see what each of your clicks does
    drinkAnnounce = true, -- tell the party when you sit down to drink
    reagentCheck = true,  -- warn when you're low on reagents for your buffs and rez
    fiveSec = true,       -- five-second rule marker under your mana bar
    petFrames = true,     -- warnings on pet portraits too
    minimap = true,       -- Tendwell button on the minimap
    lowHealth = true,     -- red ring when someone drops below lowHealthPct
    lowHealthPct = 35,
    speakPartyPct = 40,   -- Blizzard's spoken party health alert level
    lowMana = true,       -- water icon on portraits below lowManaPct
    lowManaPct = 25,
    manaChat = true,      -- after combat, list who is low on mana
    rezAnnounce = true,   -- tell the group who you're rezzing
    healer = nil,         -- healer's name if roles aren't set (for Soulstone etc.)
    groupBuffs = false,   -- cast group versions (Gift of the Wild...) when grouped
    buffButton = true,    -- on-screen "cast next missing buff" button (out of combat)
    clickBadges = true,   -- click a portrait badge to cast that buff / rez
    minimapAngle = 200,   -- where the button sits around the minimap, in degrees
    warnSeconds = 60,     -- warn this many seconds before one of your buffs runs out
    tank = nil,           -- name of the tank, if roles aren't set in the group
    aggroReport = false,  -- after each fight, say whether threat could be read
    auraCheck = true,     -- paladins: offer an aura check when another paladin joins
    threatWarn = true,    -- warn before you pull a mob off the tank (healing pulls threat too)
    threatWarnPct = 80,   -- ...at this much of the tank's threat
    lostAggro = true,     -- when you tank: warn when your target turns away from you
    healColors = true,    -- healing in a group: party names and portraits go orange, then red, as they pick up threat (2.13.0)
    orangeSound = true,   -- a soft chime when somebody or something goes orange (2.13.0)
    plateColors = true,   -- in a group: color enemy nameplates by who the mob is on (2.11.12)
    potionButtons = true, -- on-screen mana and healing potion buttons
    -- 2.6 class extras
    druidMana = true,       -- druids: your mana under the power bar in Bear and Cat Form
    innervate = true,       -- druids: Innervate button aimed at your healer
    innervateManaPct = 30,  -- ...glows when their mana is below this
    clearcast = true,       -- druids: Clearcasting light
    rageCap = true,         -- druids: rage light and queued-Maul marker in Bear Form
    rageCapPct = 80,
    frPrompt = true,        -- druids: Frenzied Regeneration prompt at low health in Bear Form
    frPct = 40,
    weakenedSoul = true,    -- priests: Weakened Soul timer on portraits
    fearWardButton = true,  -- priests: Fear Ward button aimed at the tank
    fearWardWarn = true,    -- priests: warn in combat before your Fear Ward runs out
    blessSync = true,       -- paladins: share blessing picks with other Tendwell paladins
    selfBuffWarn = true,    -- warn when a self buff (Inner Fire, armor...) is missing at the pull
    wandCheck = true,       -- priests, mages, warlocks: warn when no wand is equipped
    -- 2.7 damage helpers
    dotStrip = true,        -- every class: your debuffs on your target, drawn by the game with real time left
    dotFocus = false,       -- ...and a second strip for your focus
    soulstoneButton = true, -- warlocks: Soulstone button aimed at your healer
    healthstoneButton = true, -- warlocks: Create Healthstone button, glows when you have none, shows shards
    lifeTap = true,         -- warlocks: Life Tap light when mana is low
    lifeTapPct = 25,
    nightfall = true,       -- warlocks: Nightfall (Shadow Trance) light
    demonWarn = true,       -- warlocks: out of combat, warn when no demon is out
    racials = true,         -- every class: your race's abilities (Escape Artist, Eureka, Stoneform...) as buttons
    -- 2.9 click the game's cooldown rows (ClickCooldowns.lua)
    clickUtility = true,    -- the small row: click an icon to cast it
    clickEssential = true,  -- the big row too (on for everyone since 2.11.10)
    -- 2.10 thank strangers who help you (Thanks.lua)
    thankStrangers = true,
    -- 2.11 druids: the bear coach (BearCoach.lua)
    bearCoach = true,       -- Lacerate and Roar lights, and a score after each bear fight
    bearTips = true,        -- words on the screen after a fight with the one thing to do better (nothing after a good fight)
    bearBoom = true,        -- and a horn with them (it was a boom before 2.11.7)
    bearThreat = true,      -- in a group: who has your mobs and who's close, during the fight
    -- 2.13 damage coach for the other classes and Cat Form (DamageCoach.lua)
    damageCoach = true,     -- lights for what to keep up, and your last fight next to your own average
    damageTips = false,     -- one tip in your chat after a fight, at most every 3 minutes
}

local SOUNDS = {
    debuff = 8959,   -- raid warning horn: "cure someone"
    buff   = 12867,  -- alarm clock chime: "rebuff / rez someone"
    aggro  = 37666,  -- boss whisper sting: "someone pulled aggro"
    dead   = 12867,  -- same chime as rebuffing: an after-combat chore
    reagent = 12867, -- low on reagents: same chime
    threat = 37666,  -- close to pulling / lost aggro: same sting as aggro
}
local SOUND_GAP = { debuff = 2, buff = 2, aggro = 1.5, dead = 2, threat = 3 } -- seconds between repeats

local DISPEL_COLORS = {
    Magic   = { 0.20, 0.60, 1.00 },
    Curse   = { 0.60, 0.00, 1.00 },
    Disease = { 0.60, 0.40, 0.00 },
    Poison  = { 0.00, 0.60, 0.00 },
}
-- Same colors by the game's dispel type number, for when names are hidden in combat
local DISPEL_IDS = { [1] = "Magic", [2] = "Curse", [3] = "Disease", [4] = "Poison" }

---------------------------------------------------------------------------
-- Helpers that cope with the game hiding values from add-ons in combat
---------------------------------------------------------------------------
local isSecret = issecretvalue or function() return false end

local function safe(v)
    if v == nil or isSecret(v) then return nil end
    return v
end

local function try(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        -- 2.7.6: every caught error is kept for the Debug report (TendwellCheckup.lua), not only shown in debug mode.
        if TendwellLogError then pcall(TendwellLogError, "caught", err) end
        do local R = _G.DevVulxErrors; if R and R.Caught then pcall(R.Caught, "Tendwell", err) end end
        if db and db.debug then DEFAULT_CHAT_FRAME:AddMessage("|cffff5555Tendwell error|r: " .. tostring(err)) end
    end
    return ok
end

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Tendwell|r: " .. msg)
end

local lastSound = {}
local function Ping(kind)
    if not db.sound then return end
    local now = GetTime()
    if lastSound[kind] and now - lastSound[kind] < (SOUND_GAP[kind] or 2) then return end
    lastSound[kind] = now
    PlaySound(SOUNDS[kind] or SOUNDS.debuff, "Master")
end

local function ScreenText(msg, r, g, b)
    if not db.screen then return end
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, msg, { r = r or 1, g = g or 0.82, b = b or 0 })
    elseif UIErrorsFrame then
        UIErrorsFrame:AddMessage(msg, r or 1, g or 0.82, b or 0)
    end
end

-- Warnings that land at the same moment (an area debuff on five people)
-- are gathered into one line instead of five.
-- With the world map open, the ones that can wait (buffs, reagents) keep off the
-- screen, because the game writes them over the map. The badge, the chat line
-- and the sound still tell you. Aggro, cures and deaths always show.
local pending = {}
local function QueueWarn(kind, prefix, who, r, g, b)
    local p = pending[kind]
    if not p then
        p = { prefix = prefix, names = {}, r = r, g = g, b = b }
        pending[kind] = p
        C_Timer.After(0.3, function()
            pending[kind] = nil
            local names = p.names
            local text
            if #names <= 3 then
                text = table.concat(names, ", ")
            else
                text = names[1] .. ", " .. names[2] .. " +" .. (#names - 2) .. " more"
            end
            if not ((kind == "buff" or kind == "reagent") and WorldMapFrame and WorldMapFrame:IsShown()) then
                ScreenText(p.prefix .. text, p.r, p.g, p.b)
            end
            Ping(kind)
        end)
    end
    for _, n in ipairs(p.names) do if n == who then return end end
    p.names[#p.names + 1] = who
end

local function UnitLabel(unit)
    if UnitIsUnit(unit, "player") then return "You" end
    return safe(UnitName(unit)) or unit
end

local function KnowsSpell(name)
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, name)
        return ok and info ~= nil
    end
    return GetSpellInfo and GetSpellInfo(name) ~= nil
end

local function SpellIcon(name)
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, tex = pcall(C_Spell.GetSpellTexture, name)
        if ok and tex then return tex end
    end
    if GetSpellTexture then
        local ok, tex = pcall(GetSpellTexture, name)
        if ok and tex then return tex end
    end
    return 134400 -- question mark (2.7.15: never a blank button)
end

local function FindAuraByName(unit, name, filter)
    if C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
        local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, filter)
        if ok then return aura end
    end
end

-- List of aura IDs on a unit for a filter. The list itself is never hidden,
-- so "does this person have one?" still works in combat.
local function AuraIDs(unit, filter, max)
    if C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs then
        local ok, ids = pcall(C_UnitAuras.GetUnitAuraInstanceIDs, unit, filter, max)
        if ok and type(ids) == "table" then return ids end
    end
    -- Older clients: fall back to reading auras one by one
    local ids = {}
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, max or 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
            if not ok or not aura then break end
            ids[#ids + 1] = safe(aura.auraInstanceID) or -i
        end
    end
    return ids
end

local function AuraData(unit, id)
    if id and id > 0 and C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID then
        local ok, data = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, unit, id)
        if ok then return data end
    end
end

local dispelCurve
local function DispelColorCurve()
    if dispelCurve ~= nil then return dispelCurve end
    dispelCurve = false
    if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
        local ok = pcall(function()
            local c = C_CurveUtil.CreateColorCurve()
            if c.SetType and Enum and Enum.LuaCurveType then c:SetType(Enum.LuaCurveType.Step) end
            c:AddPoint(0, CreateColor(1, 0.1, 0.1, 1))
            for id, name in pairs(DISPEL_IDS) do
                local col = DISPEL_COLORS[name]
                c:AddPoint(id, CreateColor(col[1], col[2], col[3], 1))
            end
            c:AddPoint(5, CreateColor(1, 0.1, 0.1, 1))
            dispelCurve = c
        end)
        if not ok then dispelCurve = false end
    end
    return dispelCurve
end

---------------------------------------------------------------------------
-- Group and tank
---------------------------------------------------------------------------
local function GroupUnits()
    local units = { "player" }
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local u = "raid" .. i
            if UnitExists(u) and not UnitIsUnit(u, "player") then units[#units + 1] = u end
        end
    else
        for i = 1, 4 do
            if UnitExists("party" .. i) then units[#units + 1] = "party" .. i end
        end
    end
    return units
end

-- Group, plus anyone friendly outside the group that you have targeted or focused.
-- They get exactly the same treatment as party members.
local function IsOutsider(unit)
    return UnitExists(unit) and UnitCanAssist("player", unit)
        and not UnitIsUnit(unit, "player") and not UnitInParty(unit) and not UnitInRaid(unit)
end

local function BuffUnits()
    local units = GroupUnits()
    local pos = 2 -- right after you
    for _, u in ipairs({ "target", "focus" }) do
        if IsOutsider(u) and not (u == "focus" and UnitIsUnit("focus", "target")) then
            table.insert(units, pos, u)
            pos = pos + 1
        end
    end
    return units
end

local function InGroup()
    return IsInGroup and IsInGroup() or GetNumGroupMembers() > 0
end

local function IsTank(unit)
    local role = safe(UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit))
    if role == "TANK" then return true end
    if db.tank then
        local name = safe(UnitName(unit))
        if name and name:lower() == db.tank:lower() then return true end
    end
    return false
end

local function IsHealer(unit)
    local role = safe(UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit))
    if role == "HEALER" then return true end
    if db.healer then
        local name = safe(UnitName(unit))
        if name and name:lower() == db.healer:lower() then return true end
    end
    return false
end

-- You count as the tank when your role says so, or you're in a tanking form:
-- Bear / Dire Bear Form (form ID 5) or a warrior's Defensive Stance (18).
local TANK_FORMS = { [5] = true, [18] = true }
local function SelfTanking()
    if IsTank("player") then return true end
    local form = GetShapeshiftFormID and safe(GetShapeshiftFormID())
    return form ~= nil and TANK_FORMS[form] == true
end

local function KnownTank()
    if db.tank then return true end
    for _, u in ipairs(GroupUnits()) do
        if safe(UnitGroupRolesAssigned and UnitGroupRolesAssigned(u)) == "TANK" then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Finding Blizzard's frames
---------------------------------------------------------------------------
local hooked = {}   -- frame -> overlay
local petFrame = {} -- pet portraits (kept here, never written onto Blizzard's frames)

local function FrameUnit(frame)
    for _, key in ipairs({ "displayedUnit", "unit", "unitToken" }) do
        local u = frame[key]
        if type(u) == "string" then return u end
    end
    if frame.GetAttribute then
        local u = frame:GetAttribute("unit")
        if type(u) == "string" then return u end
    end
end

local function FindPortrait(frame)
    if frame.Portrait then return frame.Portrait end
    if frame.portrait then return frame.portrait end
    local c = frame.PlayerFrameContainer
    if c and c.PlayerPortrait then return c.PlayerPortrait end
    local name = frame:GetName()
    if name and _G[name .. "Portrait"] then return _G[name .. "Portrait"] end
end

local function CollectFrames()
    local list = {}
    if PlayerFrame then list[#list + 1] = PlayerFrame end
    if TargetFrame then list[#list + 1] = TargetFrame end
    if FocusFrame then list[#list + 1] = FocusFrame end
    if PartyFrame and PartyFrame.PartyMemberFramePool then
        for f in PartyFrame.PartyMemberFramePool:EnumerateActive() do list[#list + 1] = f end
    end
    for i = 1, 4 do
        local f = PartyFrame and PartyFrame["MemberFrame" .. i]
        if f then list[#list + 1] = f end
        f = _G["PartyMemberFrame" .. i] -- classic-style party frames
        if f then list[#list + 1] = f end
    end
    -- Pet portraits (yours and your party's), when they have a portrait to ring
    if PetFrame and FindPortrait(PetFrame) then list[#list + 1] = PetFrame; petFrame[PetFrame] = true end
    for i = 1, 4 do
        local m = PartyFrame and PartyFrame["MemberFrame" .. i]
        for _, p in ipairs({ m and m.PetFrame, _G["PartyMemberFrame" .. i .. "PetFrame"] }) do
            if p and FindPortrait(p) then list[#list + 1] = p; petFrame[p] = true end
        end
    end
    -- Raid frames and raid-style party frames
    for i = 1, 5 do
        local f = _G["CompactPartyFrameMember" .. i]
        if f then list[#list + 1] = f end
    end
    for i = 1, 80 do
        local f = _G["CompactRaidFrame" .. i]
        if f then list[#list + 1] = f end
    end
    for g = 1, 8 do
        for m = 1, 5 do
            local f = _G["CompactRaidGroup" .. g .. "Member" .. m]
            if f then list[#list + 1] = f end
        end
    end
    return list
end

---------------------------------------------------------------------------
-- Overlays we add to each Blizzard frame
---------------------------------------------------------------------------
local function Pulse(region, low, speed)
    local ag = region:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(low or 0.45)
    a:SetDuration(speed or 0.9)
    a:SetSmoothing("IN_OUT")
    return ag
end

local function OnReceiveDrag(frame)
    if not db.dragTrade or not CursorHasItem() then return end
    local unit = FrameUnit(frame)
    if not unit or UnitIsUnit(unit, "player") or not UnitIsPlayer(unit) then return end
    if C_Item and C_Item.DropItemOnUnit then
        C_Item.DropItemOnUnit(unit)
    elseif DropItemOnUnit then
        DropItemOnUnit(unit)
    end
end

-- A soft colored circle behind the portrait that peeks out around the gold ring
local function RingBehind(frame, portrait, levelDrop, grow, speed, low)
    local holder = CreateFrame("Frame", nil, frame)
    holder:SetFrameLevel(math.max(0, frame:GetFrameLevel() - levelDrop))
    holder:Hide()
    local tex = holder:CreateTexture(nil, "BACKGROUND")
    if portrait then
        tex:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
        tex:SetPoint("TOPLEFT", portrait, "TOPLEFT", -grow, grow)
        tex:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", grow, -grow)
        tex:SetBlendMode("ADD")
        holder:SetAllPoints(portrait)
    else
        -- Raid frames have no portrait: a colored edge around the frame instead
        tex:SetColorTexture(1, 1, 1, 0.7)
        tex:SetPoint("TOPLEFT", frame, "TOPLEFT", -grow / 3, grow / 3)
        tex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", grow / 3, -grow / 3)
        holder:SetAllPoints(frame)
    end
    holder.tex = tex
    holder.anim = Pulse(holder, low, speed)
    holder.owner = frame
    UI.allRings = UI.allRings or {}          -- every ring ever made, so none can be lost track of (UI.DarkenRings)
    UI.allRings[#UI.allRings + 1] = holder
    return holder
end

-- For when the game hides the threat number: a copy of the ring drawn as a status
-- bar from 1 to 2. Threat 1 (high on the list, but nobody is hitting them) leaves it
-- empty; 2 and 3 (really being attacked) fill it. The game does the comparing.
function UI.AddHiddenThreatRing(holder)
    local bar = CreateFrame("StatusBar", nil, holder)
    bar:SetFrameLevel(holder:GetFrameLevel()) -- stay behind the portrait
    bar:SetAllPoints(holder.tex)
    bar:SetStatusBarTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    local t = bar:GetStatusBarTexture()
    if t then t:SetBlendMode("ADD") end
    bar:SetStatusBarColor(1, 0, 0)
    bar:SetMinMaxValues(1, 2)
    bar:SetValue(1)
    bar:Hide()
    holder.hiddenBar = bar
end

---------------------------------------------------------------------------
-- Blizzard built-ins: game options that do part of the job natively (and work
-- in combat). The game's own settings are the source of truth; Tendwell just
-- flips them, and turns them on once with healer-friendly values.
---------------------------------------------------------------------------
local function CV(name) return GetCVar and GetCVar(name) end
local function CVNum(name) return tonumber(CV(name) or 0) or 0 end
local function SetCV(name, value)
    if InCombatLockdown() then return false end
    return pcall(SetCVar, name, tostring(value))
end

local SPEAK = { "CAAPartyHealthPercent", "CAADebuffSelfAlert", "CAASayIfTargeted" }
local function CAAOn() return CVNum("CAAEnabled") == 1 end

-- Turn the game's Combat Audio Alerts on, minus the chatty defaults
local function EnableCAA()
    if CAAOn() then return end
    SetCV("CAAEnabled", 1)
    db.weEnabledCAA = true
    for _, name in ipairs({ "CAASayCombatStart", "CAASayCombatEnd", "CAATargetName", "CAASayYourDebuffs" }) do
        SetCV(name, 0)
    end
    SetCV("CAATargetHealthPercent", 0)
end
local function MaybeDisableCAA()
    if not db.weEnabledCAA then return end
    for _, name in ipairs(SPEAK) do if CVNum(name) > 0 then return end end
    SetCV("CAAEnabled", 0)
    db.weEnabledCAA = nil
end

local function PartyPctIndex(pct) return math.max(1, math.min(10, math.floor((110 - pct) / 10 + 0.5))) end

local BUILTINS = {
    { id = "speakParty", group = "speak", label = "Say when a party member's health is low",
      desc = "The game speaks the warning, in combat too. Uses the level below.",
      get = function() return CAAOn() and CVNum("CAAPartyHealthPercent") > 0 end,
      set = function(on)
          if on then EnableCAA(); SetCV("CAAPartyHealthPercent", PartyPctIndex(db.speakPartyPct))
          else SetCV("CAAPartyHealthPercent", 0); MaybeDisableCAA() end
      end },
    { id = "speakDebuff", group = "speak", label = "Say the type of debuffs that land on you",
      desc = "\"Curse\", \"Poison\" and so on, so you know what to cure on yourself.",
      get = function() return CAAOn() and CVNum("CAADebuffSelfAlert") > 0 end,
      set = function(on)
          if on then EnableCAA(); SetCV("CAADebuffSelfAlert", 1)
          else SetCV("CAADebuffSelfAlert", 0); MaybeDisableCAA() end
      end },
    { id = "speakAggro", group = "speak", label = "Say when you pull aggro",
      desc = "Blizzard's version. It needs \"Say target name\" on to work, so it also reads mob names constantly. Tendwell's own aggro warning (Frames page) does this without the names.",
      get = function() return CAAOn() and CVNum("CAASayIfTargeted") == 1 end,
      set = function(on)
          if on then EnableCAA(); SetCV("CAASayIfTargeted", 1)
          else SetCV("CAASayIfTargeted", 0); MaybeDisableCAA() end
      end },
    { id = "healthNumbers", group = "frames", label = "Health numbers on portraits",
      desc = "Blizzard's own health text on your player and party frames. The game draws it, so it keeps working in combat.",
      get = function() local d = CV("statusTextDisplay"); return d ~= nil and d ~= "NONE" end,
      set = function(on)
          SetCV("statusTextDisplay", on and "NUMERIC" or "NONE")
          SetCV("statusText", on and 1 or 0)
      end },
    { id = "raidLost", group = "raid", label = "Health lost on raid frames",
      desc = "Each raid frame shows how much health that person is missing, like HealBot's deficit numbers. Works in combat.",
      get = function() return CV("raidFramesHealthText") == "losthealth" end,
      set = function(on) SetCV("raidFramesHealthText", on and "losthealth" or "none") end },
    { id = "raidDispel", group = "raid", label = "Highlight debuffs you can cure",
      desc = "Blizzard's own animated border on raid frames. Tendwell stops drawing its rings there.",
      get = function() return CVNum("raidFramesDispelIndicatorType") == 1 end,
      set = function(on)
          SetCV("raidFramesDispelIndicatorType", on and 1 or 0)
          if on then SetCV("raidFramesDispelIndicatorAnimatedBorder", 1) end
      end },
    { id = "raidAggro", group = "raid", label = "Aggro highlight",
      desc = "Red border on raid frames for whoever has a mob's attention.",
      get = function() return CVNum("raidFramesDisplayAggroHighlight") == 1 end,
      set = function(on) SetCV("raidFramesDisplayAggroHighlight", on and 1 or 0) end },
    { id = "raidHeals", group = "raid", label = "Incoming heals",
      desc = "Shows heals on the way, so you don't overheal.",
      get = function() return CVNum("raidFramesDisplayIncomingHeals") == 1 end,
      set = function(on) SetCV("raidFramesDisplayIncomingHeals", on and 1 or 0) end },
    { id = "raidMana", group = "raid", label = "Mana bars",
      desc = "A thin mana bar under each raid frame.",
      get = function() return CVNum("raidFramesDisplayPowerBars") == 1 end,
      set = function(on) SetCV("raidFramesDisplayPowerBars", on and 1 or 0) end },
    { id = "raidOnlyDispel", group = "raid", label = "Only show debuffs you can cure",
      desc = "Hides every other debuff icon on raid frames. Cleaner, but you may miss a boss debuff. Off by default.",
      get = function() return CVNum("raidFramesDisplayOnlyDispellableDebuffs") == 1 end,
      set = function(on) SetCV("raidFramesDisplayOnlyDispellableDebuffs", on and 1 or 0) end },
    -- Combat helpers other add-ons used to do. The game draws these itself, so they work in combat.
    { id = "cdNumbers", group = "combat", cvar = "countdownForCooldowns", label = "Cooldown numbers on your buttons",
      desc = "Seconds left, written on each action button that's cooling down (what OmniCC used to do).",
      get = function() return CVNum("countdownForCooldowns") == 1 end,
      set = function(on) SetCV("countdownForCooldowns", on and 1 or 0) end },
    { id = "healNumbers", group = "combat", cvar = "floatingCombatTextCombatHealing", label = "Your heals as floating numbers",
      desc = "Each heal you cast pops up as a green number over the person you healed.",
      get = function() return CVNum("floatingCombatTextCombatHealing") == 1 end,
      set = function(on) SetCV("floatingCombatTextCombatHealing", on and 1 or 0) end },
    { id = "selfText", group = "combat", cvar = "enableFloatingCombatText", label = "Combat text around you",
      desc = "Damage and heals you take, dodges, resists and so on, scrolling beside your character. Off by default; it gets busy.",
      get = function() return CVNum("enableFloatingCombatText") == 1 end,
      set = function(on) SetCV("enableFloatingCombatText", on and 1 or 0) end },
    { id = "threatNumbers", group = "combat", cvar = "threatShowNumeric", label = "Your threat % on the target frame",
      desc = "How close you are to pulling your target, as a percent on top of its frame. The game keeps it up to date in combat, even when Tendwell can't read it.",
      get = function() return CVNum("threatShowNumeric") == 1 end,
      set = function(on) SetCV("threatShowNumeric", on and 1 or 0) end },
    { id = "threatGlow", group = "combat", cvar = "threatWarning", label = "Threat glow on your portrait",
      desc = "Your own portrait glows yellow, then red, as a mob's attention turns to you.",
      get = function() return CVNum("threatWarning") > 0 end,
      set = function(on) SetCV("threatWarning", on and 3 or 0) end },
}
UI.BUILTINS = BUILTINS

local function RaidDispelByGame() return CVNum("raidFramesDispelIndicatorType") == 1 end

-- First run: switch on the healer-friendly set once. After that the game's
-- settings are left alone unless you change them from Tendwell.
local function ApplyBuiltinDefaults()
    if db.builtinsApplied or InCombatLockdown() then return end
    for _, b in ipairs(BUILTINS) do
        if b.id ~= "raidOnlyDispel" and b.id ~= "speakAggro" and b.group ~= "combat" then pcall(b.set, true) end
    end
    db.builtinsApplied = true
    Print("turned on Blizzard's spoken party health alerts and raid frame helpers - see Tendwell > Blizzard to change them")
end

-- 2.5: the combat helpers, switched on once (existing settings are left alone after that)
local COMBAT_DEFAULTS = { cdNumbers = true, healNumbers = true, threatNumbers = true }
local function BuiltinAvailable(b)
    if not b.cvar then return true end
    local ok, v = pcall(CV, b.cvar)
    return ok and v ~= nil
end
local function ApplyCombatDefaults()
    if db.combatBuiltinsApplied or InCombatLockdown() then return end
    local turned = {}
    for _, b in ipairs(BUILTINS) do
        if COMBAT_DEFAULTS[b.id] and BuiltinAvailable(b) and not b.get() then
            if pcall(b.set, true) and b.get() then turned[#turned + 1] = b.label:lower() end
        end
    end
    db.combatBuiltinsApplied = true
    if #turned > 0 then
        Print("turned on " .. table.concat(turned, ", ") .. " - see Tendwell > Blizzard to change them")
    end
end
UI.BuiltinAvailable = BuiltinAvailable

---------------------------------------------------------------------------
-- In-combat display. WoW Forever blocks add-ons from READING buffs and
-- debuffs in combat, but lets us hand the game a filter and have it draw the
-- matching auras itself ("native aura containers"; same method as HealBot
-- for Forever). We never see the data, so these can't make sounds.
-- Rules: build only out of combat; anchor -> SetUnit -> add slots -> enable last.
---------------------------------------------------------------------------
local nativeOK
local function NativeSupported()
    if nativeOK ~= nil then return nativeOK end
    local ok, f = pcall(CreateFrame, "AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
    nativeOK = (ok and f and type(f.AddAuraGroup) == "function") and true or false
    if ok and f then f:Hide() end
    return nativeOK
end

local function NativeContainer(parent, level)
    local c = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
    c:Hide()
    c:SetFrameLevel(math.max(0, level))
    if c.SetMouseClickEnabled then pcall(c.SetMouseClickEnabled, c, false) end
    if c.SetMouseMotionEnabled then pcall(c.SetMouseMotionEnabled, c, false) end
    return c
end

-- One slot per debuff type, each drawing a ring in that type's color
local function BuildNativeDebuffRings(ov, unit)
    local frame, portrait = ov.frame, ov.portrait
    local anchor = portrait or frame
    local c = NativeContainer(frame, frame:GetFrameLevel() - 1)
    c:SetAllPoints(anchor)
    c:SetUnit(unit)
    for _, kind in ipairs({ "Magic", "Curse", "Disease", "Poison" }) do
        local col = DISPEL_COLORS[kind]
        local init = function(btn)
            btn:ClearAllPoints()
            local grow = portrait and 7 or 2
            btn:SetPoint("TOPLEFT", anchor, "TOPLEFT", -grow, grow)
            btn:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", grow, -grow)
            if btn.SetMouseClickEnabled then btn:SetMouseClickEnabled(false) end
            if btn.SetMouseMotionEnabled then btn:SetMouseMotionEnabled(false) end
            if not btn.pwRing then
                local ring = btn:CreateTexture(nil, "BACKGROUND")
                ring:SetAllPoints(btn)
                if portrait then
                    ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
                    ring:SetBlendMode("ADD")
                else
                    ring:SetColorTexture(1, 1, 1, 0.9)
                end
                ring:SetVertexColor(col[1], col[2], col[3])
                local ag = ring:CreateAnimationGroup()
                ag:SetLooping("BOUNCE")
                local a = ag:CreateAnimation("Alpha")
                a:SetFromAlpha(1); a:SetToAlpha(0.5); a:SetDuration(0.9); a:SetSmoothing("IN_OUT")
                ag:Play()
                btn.pwRing = ring
                -- the game wants an icon to fill; keep it invisible
                local icon = btn:CreateTexture(nil, "ARTWORK")
                icon:SetSize(1, 1)
                icon:SetPoint("CENTER")
                icon:SetAlpha(0)
                if btn.SetIcon then btn:SetIcon(icon) end
            end
        end
        local opts = { candidateFilters = { includeDispelTypes = { [kind] = true } }, initializeFrame = init }
        if c.AddAuraSlot then
            c:AddAuraSlot("pw" .. kind, "HARMFUL|RAID", opts)
        else
            opts.maxFrameCount = 1
            opts.layout = { elementWidth = 1, elementHeight = 1, elementSpacing = 0, lineSpacing = 0, groupSpacing = 0 }
            c:AddAuraGroup("pw" .. kind, "HARMFUL|RAID", opts)
        end
    end
    c:SetEnabled(true)
    return c
end

-- Your heal-over-time spells, drawn by the game with their countdown sweeps
local function BuildNativeHots(ov, unit)
    local frame, portrait = ov.frame, ov.portrait
    if not portrait then return nil end
    local size = frame == PlayerFrame and 15 or 13
    local c = NativeContainer(frame, frame:GetFrameLevel() + 9)
    c:SetPoint("BOTTOMLEFT", portrait, "BOTTOMLEFT", -3, -4)
    c:SetSize(size * 3 + 2, size)
    if c.SetFlowLayoutAnchorPoint then c:SetFlowLayoutAnchorPoint("BOTTOMLEFT") end
    if c.SetFlowLayoutGrowthDirection and AnchorUtil and AnchorUtil.FlowDirection then
        pcall(c.SetFlowLayoutGrowthDirection, c, AnchorUtil.FlowDirection.Right, AnchorUtil.FlowDirection.Up)
    end
    c:SetUnit(unit)
    c:AddAuraGroup("pwhots", "HELPFUL|PLAYER|RAID_IN_COMBAT", {
        maxFrameCount = 3,
        layout = { elementWidth = size, elementHeight = size, elementSpacing = 1, lineSpacing = 1,
                   groupSpacing = 0, elementSpacingX = 1, elementSpacingY = 1, gapX = 0 },
        initializeFrame = function(btn)
            btn:SetSize(size, size)
            if btn.SetMouseClickEnabled then btn:SetMouseClickEnabled(false) end
            if btn.SetMouseMotionEnabled then btn:SetMouseMotionEnabled(false) end
            if not btn.pwIcon then
                local bg = btn:CreateTexture(nil, "BACKGROUND")
                bg:SetColorTexture(0, 0, 0, 1)
                bg:SetPoint("TOPLEFT", -1, 1)
                bg:SetPoint("BOTTOMRIGHT", 1, -1)
                local icon = btn:CreateTexture(nil, "ARTWORK")
                icon:SetAllPoints(btn)
                icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                btn.pwIcon = icon
                if btn.SetIcon then btn:SetIcon(icon) end
                if btn.SetDurationCooldown then
                    local cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
                    cd:SetAllPoints(btn)
                    cd:SetReverse(true)
                    cd:SetDrawEdge(false)
                    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
                    btn:SetDurationCooldown(cd)
                end
            end
        end,
    })
    c:SetEnabled(true)
    return c
end

local function ShowNative(c, show)
    if not c then return end
    if show then
        if not c:IsShown() then
            c:Show()
            if c.UpdateAllAuras then pcall(c.UpdateAllAuras, c) end
        end
    elseif c:IsShown() then
        c:Hide()
    end
end

-- Keep native containers pointed at whoever the frame shows (out of combat only)
local function SyncNative(ov)
    if InCombatLockdown() then return end
    local unit = FrameUnit(ov.frame)
    if not unit then return end
    if NativeSupported() then
        if not ov.nativeDebuffs then
            local ok, c = pcall(BuildNativeDebuffRings, ov, unit)
            ov.nativeDebuffs = ok and c or false
            if not ok and db.debug then Print("native debuff rings failed: " .. tostring(c)) end
        end
        if ov.portrait and ov.nativeHots == nil then
            local ok, c = pcall(BuildNativeHots, ov, unit)
            ov.nativeHots = ok and c or false
            if not ok and db.debug then Print("native HoT icons failed: " .. tostring(c)) end
        end
        if ov.nativeUnit ~= unit then
            for _, c in ipairs({ ov.nativeDebuffs, ov.nativeHots }) do
                if c then pcall(c.SetUnit, c, unit) end
            end
            ov.nativeUnit = unit
        end
    end
    if NativeSupported() and UI.CH and UI.CH.SyncNative then try(UI.CH.SyncNative, ov, unit) end
    local gameDoesIt = ov.compact and RaidDispelByGame()
    ShowNative(ov.nativeDebuffs or nil, db.debuffGlow and UnitExists(unit) and not gameDoesIt)
    ShowNative(ov.nativeHots or nil, db.hots and UnitExists(unit))
end

local function BuildOverlay(frame)
    local isCompact = type(frame.aggroHighlight) == "table" or (frame:GetName() or ""):find("^Compact") ~= nil
    local portrait = not isCompact and FindPortrait(frame) or nil
    local ov = { frame = frame, compact = isCompact, portrait = portrait, pet = petFrame[frame] }

    ov.glow = RingBehind(frame, portrait, 1, 7, 0.9, 0.5)

    -- Low health: red ring whose brightness the game sets from their health
    ov.lowhp = RingBehind(frame, portrait, 2, 10, 0.75, 0.45)
    ov.lowhp.tex:SetVertexColor(1, 0, 0, 0)
    ov.lowhp.kind = "low health"

    -- Low mana: a small water icon the game fades in when their mana is low
    if portrait then
        local m = frame:CreateTexture(nil, "OVERLAY", nil, 6)
        m:SetTexture("Interface\\Icons\\INV_Drink_07")
        m:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        m:SetSize(12, 12)
        m:SetPoint("CENTER", portrait, "BOTTOMRIGHT", -3, 4)
        m:SetVertexColor(1, 1, 1, 0)
        ov.mana = m
    end

    -- Raid frames already show aggro themselves, so only portrait frames get ours
    if not isCompact and not ov.pet then
        ov.aggro = RingBehind(frame, portrait, 1, 11, 0.5, 0.35)
        ov.aggro.tex:SetVertexColor(1, 0, 0)
        ov.aggro.kind = "aggro"
        try(UI.AddHiddenThreatRing, ov.aggro)
    end

    -- Badge: missing buff / dead
    local badge = CreateFrame("Frame", nil, frame)
    badge:SetFrameLevel(frame:GetFrameLevel() + 10)
    badge:SetSize(18, 18)
    if portrait then
        badge:SetPoint("CENTER", portrait, "TOPRIGHT", -2, -2)
    else
        badge:SetPoint("CENTER", frame, "TOPRIGHT", -4, -4)
    end
    badge:EnableMouse(false)
    badge:Hide()
    badge.ring = badge:CreateTexture(nil, "BACKGROUND")
    badge.ring:SetPoint("TOPLEFT", -1, 1)
    badge.ring:SetPoint("BOTTOMRIGHT", 1, -1)
    badge.icon = badge:CreateTexture(nil, "ARTWORK")
    badge.icon:SetAllPoints()
    badge.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    badge.timer = badge:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    badge.timer:SetPoint("TOP", badge, "BOTTOM", 0, -1)
    badge.anim = Pulse(badge, 0.35)
    ov.badge = badge

    -- 2.7.10: the game won't let a secure (clickable) button be anchored to the portrait picture,
    -- not even through another frame ("Cannot anchor protected frames to regions"). So the secure
    -- buttons are anchored to the unit frame itself, at the portrait's measured spot (PlaceSecure).
    ov.portrait = portrait

    -- Invisible secure button over the badge: click it to cast the missing buff
    -- (or rez). Only armed out of combat; switched off the moment combat starts.
    local catcher = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate")
    catcher:SetSize(22, 22)
    catcher:SetPoint("CENTER", frame, "TOPRIGHT", -4, -4)   -- moved over the portrait by PlaceSecure
    catcher:SetFrameLevel(frame:GetFrameLevel() + 12)
    -- 2.7.13: with the game's "cast on key down" setting on (the default), a secure button only casts
    -- on the press, not the release. The badge only listened for the release, so clicks did nothing.
    -- Same rule as the class bar buttons, which always worked.
    local keyDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
    catcher:RegisterForClicks(keyDown and "AnyDown" or "AnyUp")
    catcher:EnableMouse(false)
    catcher:SetScript("OnEnter", function(self)
        if not self.label then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Click: " .. self.label, 1, 1, 1)
        GameTooltip:AddLine("on " .. (self.who or "them"), 0.8, 0.8, 0.8)
        if self.note then GameTooltip:AddLine(self.note, 0.4, 1, 0.5, true) end
        GameTooltip:Show()
    end)
    catcher:SetScript("OnLeave", GameTooltip_Hide)
    catcher:SetScript("PostClick", function(self, mouse)
        if mouse == "RightButton" then UI.OpenPersonMenu(self, self.unit) end
    end)
    ov.catcher = catcher

    -- Smart cure: an invisible secure button over the portrait. Out of combat, while
    -- they have a debuff you can remove, a left-click casts the right cure on them.
    -- Every other mouse button passes straight through to Blizzard's frame and
    -- Click Casting. Switched off the moment combat starts (the game locks it).
    if portrait and catcher.SetPassThroughButtons then
        local curer = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate")
        curer:SetSize(1, 1)
        curer:SetPoint("CENTER", frame, "CENTER")   -- moved over the portrait by PlaceSecure
        curer:SetFrameLevel(frame:GetFrameLevel() + 11)
        curer:RegisterForClicks(keyDown and "LeftButtonDown" or "LeftButtonUp")
        pcall(curer.SetPassThroughButtons, curer, "RightButton", "MiddleButton", "Button4", "Button5")
        curer:EnableMouse(false)
        curer:SetScript("OnEnter", function(self)
            if not self.spell then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Left-click: " .. self.spell, 0.2, 1, 0.2)
            if self.what == "rez" then
                GameTooltip:AddLine("brings " .. (self.who or "them") .. " back", 0.8, 0.8, 0.8)
            else
                GameTooltip:AddLine("cures " .. (self.who or "them") .. " (" .. (self.kind or "debuff") .. ")", 0.8, 0.8, 0.8)
            end
            GameTooltip:Show()
        end)
        curer:SetScript("OnLeave", GameTooltip_Hide)
        ov.curer = curer
    end

    -- Heal-over-time icons along the bottom of the portrait (raid frames show buffs themselves).
    -- These are the fallback for clients without native aura containers.
    if portrait and not NativeSupported() then
        ov.hots = {}
        local size = frame == PlayerFrame and 15 or 13
        for i = 1, 3 do
            local b = CreateFrame("Frame", nil, frame)
            b:SetFrameLevel(frame:GetFrameLevel() + 9)
            b:SetSize(size, size)
            b:SetPoint("BOTTOMLEFT", portrait, "BOTTOMLEFT", (i - 1) * (size + 1) - 3, -4)
            b:EnableMouse(false)
            b:Hide()
            local bg = b:CreateTexture(nil, "BACKGROUND")
            bg:SetColorTexture(0, 0, 0, 1)
            bg:SetPoint("TOPLEFT", -1, 1)
            bg:SetPoint("BOTTOMRIGHT", 1, -1)
            b.icon = b:CreateTexture(nil, "ARTWORK")
            b.icon:SetAllPoints()
            b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
            b.cd:SetAllPoints()
            if b.cd.SetHideCountdownNumbers then b.cd:SetHideCountdownNumbers(true) end
            if b.cd.SetReverse then b.cd:SetReverse(true) end
            if b.cd.SetDrawEdge then b.cd:SetDrawEdge(false) end
            ov.hots[i] = b
        end
    end

    -- Range fading only on the portrait party frames (raid frames fade themselves)
    -- 2.7.14: never your own pet. The game can't range-check your own pet that way, so it came
    -- back "out of range" and the pet portrait sat grayed out even with the pet right beside you.
    ov.fadeRange = not isCompact and frame ~= PlayerFrame and frame ~= TargetFrame and frame ~= FocusFrame
        and frame ~= PetFrame
    if frame == PetFrame and frame.SetAlpha then frame:SetAlpha(1) end

    SyncNative(ov)
    if UI.Hots then try(UI.Hots.Build, ov) end

    if frame.HookScript then
        frame:HookScript("OnReceiveDrag", OnReceiveDrag)
        frame:HookScript("OnEnter", function(self) try(UI.AddCureTip, self); try(UI.AddClickTip, self) end)
        frame:HookScript("OnLeave", function(self)
            if UI.tipOwner == self then UI.tipOwner = nil; GameTooltip:Hide() end
        end)
    end
    return ov
end

local function HookFrames()
    if InCombatLockdown() then return end
    for _, frame in ipairs(CollectFrames()) do
        if not hooked[frame] then
            try(function() hooked[frame] = BuildOverlay(frame) end)
        end
    end
end

local function OverlaysForUnit(unit)
    local out = {}
    for frame, ov in pairs(hooked) do
        local u = FrameUnit(frame)
        if u and not (ov.pet and not db.petFrames) and frame:IsVisible() and UnitExists(u) and UnitIsUnit(u, unit) then
            out[#out + 1] = ov
        end
    end
    return out
end

local function ShowAnim(holder)
    if not holder:IsShown() then holder:Show(); holder.anim:Play() end
end
local function HideAnim(holder)
    if holder:IsShown() and not holder.testing then holder.anim:Stop(); holder:Hide() end
end

---------------------------------------------------------------------------
-- Smart cure
---------------------------------------------------------------------------
-- Best cure you know for one debuff type; cures that remove more types come first.
local function CureForType(kind)
    if not kind then return nil end
    local best, bestCount
    for _, c in ipairs(CURES) do
        if c[kind] and KnowsSpell(c[1]) then
            local n = (c.Magic and 1 or 0) + (c.Curse and 1 or 0) + (c.Poison and 1 or 0) + (c.Disease and 1 or 0)
            if not best or n > bestCount or (n == bestCount and c[1]:find("^Abolish")) then best, bestCount = c[1], n end
        end
    end
    return best
end

-- Puts the secure click spots over the portrait, measured against the unit frame (the frame is
-- allowed as an anchor; the portrait picture isn't). Out of combat only; done again whenever arming.
function UI.PlaceSecure(ov)
    local f, p = ov.frame, ov.portrait
    if not (f and p) or InCombatLockdown() then return end
    local fl, fb = f:GetLeft(), f:GetBottom()
    local pl, pb, pw, ph = p:GetLeft(), p:GetBottom(), p:GetWidth(), p:GetHeight()
    if not (fl and fb and pl and pb and pw and ph) or pw < 4 or ph < 4 then return end
    local key = string.format("%.1f:%.1f:%.1f:%.1f", pl - fl, pb - fb, pw, ph)
    if ov.placed == key then return end
    ov.placed = key
    if ov.catcher then
        ov.catcher:ClearAllPoints()
        ov.catcher:SetPoint("CENTER", f, "BOTTOMLEFT", pl - fl + pw - 2, pb - fb + ph - 2)
    end
    if ov.curer then
        ov.curer:ClearAllPoints()
        ov.curer:SetSize(math.max(1, pw - 4), math.max(1, ph - 4))
        ov.curer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", pl - fl + 2, pb - fb + 2)
    end
end

local function ArmCurer(ov, kind)
    local c = ov.curer
    if not c or InCombatLockdown() then return end
    UI.PlaceSecure(ov)
    local unit = FrameUnit(ov.frame)
    local spell, what
    if unit and UnitExists(unit) and UnitIsDeadOrGhost(unit) and not UnitIsUnit(unit, "player") then
        if db.smartRez then
            for _, r in ipairs(REZ_SPELLS) do
                if KnowsSpell(r) then spell, what = r, "rez"; break end
            end
        end
    elseif db.smartCure and unit then
        spell = CureForType(kind)
    end
    if spell then
        c:SetAttribute("type1", "spell")
        c:SetAttribute("spell1", spell)
        c:SetAttribute("unit", unit)
        c.spell, c.kind, c.who, c.what = spell, kind, UnitLabel(unit), what
        c:EnableMouse(true)
    else
        c:SetAttribute("type1", nil)
        c:SetAttribute("spell1", nil)
        c.spell, c.kind, c.who = nil, nil, nil
        c:EnableMouse(false)
    end
end

-- "Cure yourself": one key that works in combat too. The game hides debuff types
-- from add-ons in a fight, so it tries each of your cures on you in turn; a cure
-- with nothing to remove fails and the next line runs.
-- One line per cure you know. A cure with nothing to remove fails without using
-- your global cooldown, so the next line gets its turn: this works in combat.
local function CureMeMacro(cond)
    cond = cond or "[@player]"
    local order, seen, lines = { "Curse", "Poison", "Magic", "Disease" }, {}, {}
    for _, kind in ipairs(order) do
        local spell = CureForType(kind)
        if spell and not seen[spell] then
            seen[spell] = true
            lines[#lines + 1] = "/cast " .. cond .. " " .. spell
        end
    end
    return table.concat(lines, "\n"), #lines
end

function UI.BuildCureMeButton()
    if InCombatLockdown() then return end
    local b = UI.cureMe
    if not b then
        b = CreateFrame("Button", "TendwellCureMeButton", UIParent, "SecureActionButtonTemplate")
        b:RegisterForClicks("AnyUp", "AnyDown") -- AnyDown lets a key binding fire on press
        b:Hide()
        UI.cureMe = b
    end
    local text, n = CureMeMacro()
    if n > 0 then
        b:SetAttribute("type", "macro")
        b:SetAttribute("macrotext", text)
    else
        b:SetAttribute("type", nil)
        b:SetAttribute("macrotext", nil)
    end
    b.cures = n

    -- Same idea for whoever your mouse is over: party portraits, raid frames, anyone friendly
    local h = UI.cureHover
    if not h then
        h = CreateFrame("Button", "TendwellCureHoverButton", UIParent, "SecureActionButtonTemplate")
        h:RegisterForClicks("AnyUp", "AnyDown")
        h:Hide()
        UI.cureHover = h
    end
    local htext, hn = CureMeMacro("[@mouseover,help,nodead]")
    if hn > 0 then
        h:SetAttribute("type", "macro")
        h:SetAttribute("macrotext", htext)
    else
        h:SetAttribute("type", nil)
        h:SetAttribute("macrotext", nil)
    end
end

---------------------------------------------------------------------------
-- 1. Curable debuffs
---------------------------------------------------------------------------
local debuffState = {}

local function UpdateDebuff(unit)
    -- "HARMFUL|RAID" = debuffs that you personally are able to dispel
    local ids = AuraIDs(unit, "HARMFUL|RAID", 1)
    local id = ids[1]
    local has = id ~= nil and not UnitIsDeadOrGhost(unit)

    -- Color by type: read it directly if we can, otherwise let the game color it
    local r, g, b, gameColor, dn = 1, 0.1, 0.1, nil, nil
    if has then
        local data = AuraData(unit, id)
        dn = data and safe(data.dispelName)
        if dn and DISPEL_COLORS[dn] then
            local c = DISPEL_COLORS[dn]; r, g, b = c[1], c[2], c[3]
        elseif id > 0 and C_UnitAuras.GetAuraDispelTypeColor and DispelColorCurve() then
            local ok, col = pcall(C_UnitAuras.GetAuraDispelTypeColor, unit, id, DispelColorCurve())
            if ok then gameColor = col end
        end
    end

    for _, ov in ipairs(OverlaysForUnit(unit)) do
        ov.dispelType = has and dn or nil
        if ov.curer then try(ArmCurer, ov, has and dn or nil) end
        if has and db.debuffGlow and not ov.nativeDebuffs and not (ov.compact and RaidDispelByGame()) then
            local colored = false
            if gameColor then
                colored = pcall(function() ov.glow.tex:SetVertexColor(gameColor:GetRGBA()) end)
            end
            if not colored then ov.glow.tex:SetVertexColor(r, g, b) end
            ShowAnim(ov.glow)
        else
            HideAnim(ov.glow)
        end
    end

    local key = safe(UnitGUID(unit)) or unit
    -- A target who is also in your group already warns through their party/raid slot
    if (unit == "target" or unit == "focus") and not IsOutsider(unit) then return end
    if has and not debuffState[key] then
        QueueWarn("debuff", "Cure: ", UnitLabel(unit), r, g, b)
    end
    debuffState[key] = has or nil
end

---------------------------------------------------------------------------
-- 2. Your heal-over-time spells
---------------------------------------------------------------------------
local function UpdateHots(unit)
    local ids = db.hots and AuraIDs(unit, "HELPFUL|PLAYER|RAID_IN_COMBAT", 3) or {}
    for _, ov in ipairs(OverlaysForUnit(unit)) do
        if ov.hots then
            for i = 1, 3 do
                local b, id = ov.hots[i], ids[i]
                if id and id > 0 then
                    local data = AuraData(unit, id)
                    if data then b.icon:SetTexture(data.icon) end -- the game allows hidden icons here
                    local shown = try(function()
                        local d = C_UnitAuras.GetAuraDuration(unit, id)
                        b.cd:SetCooldownFromDurationObject(d)
                    end)
                    if not shown then b.cd:Clear() end
                    b:Show()
                elseif not b.testing then
                    b:Hide()
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- 3. Aggro: someone other than the tank is being hit
---------------------------------------------------------------------------
local aggroState = {}
UI.aggroSeen = {} -- last threat answer per person, for the Debug report
local threatSeen = { readable = 0, hidden = 0 }

-- Which red ring lit up, on whom, and whether anyone was fighting. Goes in the saved
-- activity log, so a ring that shouldn't be there can be traced afterwards.
UI.ringOn = {}
function UI.NoteRing(kind, unit, on)
    local key = kind .. ":" .. (safe(UnitGUID(unit)) or unit)
    if (UI.ringOn[key] or false) == on then return end
    UI.ringOn[key] = on or nil
    local R = _G.DevVulxErrors
    if not (on and R and R.Note) then return end
    local h, m = safe(UnitHealth(unit)), safe(UnitHealthMax(unit))
    pcall(R.Note, "Tendwell", "red ring (" .. kind .. ") on " .. UnitLabel(unit)
        .. ", health " .. tostring(h or "hidden") .. "/" .. tostring(m or "hidden")
        .. ", you fighting: " .. tostring(safe(UnitAffectingCombat("player")))
        .. ", them: " .. tostring(safe(UnitAffectingCombat(unit))))
end

-- 2.11.17: you're not fighting, so the red rings go dark: hidden AND see-through, so one that won't hide still can't be
-- seen. An aggro ring always; a low health ring when that person is known to be above the line, or its frame shows nobody.
-- Works from the list of every ring ever made, not from the frames in use. (2.11.9 only hid the ones on frames in use,
-- and Eclaire's still stayed lit for 40 seconds after a fight on Dec 27, 2026.)
-- Each ring puts its own color back when it's next needed (UpdateAggro, UpdateVitals, RunTest).
function UI.DarkenRing(h)
    h.anim:Stop()
    if h.kind == "aggro" then
        h.tex:SetAlpha(0)
        if h.hiddenBar then pcall(h.hiddenBar.SetValue, h.hiddenBar, 1); h.hiddenBar:Hide() end
    else
        h.tex:SetVertexColor(1, 0, 0, 0)
    end
    h:Hide()
end
function UI.ClearAggroRings()
    if UnitAffectingCombat("player") then UI.calmSince = nil return end
    local now = GetTime()
    UI.calmSince = UI.calmSince or now
    for _, h in ipairs(UI.allRings or {}) do
        if h.kind and not h.testing then
            local ov = hooked[h.owner]
            local inUse = ov and (ov.aggro == h or ov.lowhp == h) or false
            local dark = h.kind == "aggro" or not inUse
            if not dark then
                local unit = FrameUnit(h.owner)
                local hp, most = unit and safe(UnitHealth(unit)), unit and safe(UnitHealthMax(unit))
                dark = not unit or (hp and most and most > 0 and hp / most * 100 >= db.lowHealthPct) or false
            end
            if dark then
                -- still lit well after the fight: that's the bug, so write down exactly which ring it was
                if h:IsVisible() and now - UI.calmSince > 1.5 and now - (h.told or -60) >= 60 then
                    h.told = now
                    local R = _G.DevVulxErrors
                    if R and R.Note then
                        pcall(R.Note, "Tendwell", "STUCK RING put out: " .. h.kind .. ", on " .. tostring(FrameUnit(h.owner))
                            .. ", " .. math.floor(now - UI.calmSince) .. "s after the fight, in use: " .. tostring(inUse))
                    end
                end
                local ok, err = pcall(UI.DarkenRing, h)     -- one that fails can't keep the rest lit
                if not ok and TendwellLogError then pcall(TendwellLogError, "caught", "ring: " .. tostring(err)) end
            end
        end
    end
end

-- What's lit around the party portraits right now, whoever drew it. Saved on every /reload and logout, so when somebody
-- is red for no reason, a /reload right then records what the red was.
function UI.LitNow()
    local out = {}
    local function Look(f, name, deep)
        if #out >= 12 or deep > 5 or (f.IsForbidden and f:IsForbidden()) then return end
        for _, x in ipairs({ f:GetRegions() }) do
            if #out < 12 and x.GetBlendMode and safe(x:IsVisible()) and safe(x:GetBlendMode()) == "ADD" then
                local r, g, b, a = x:GetVertexColor()
                local art = x.GetAtlas and safe(x:GetAtlas()) or x.GetTexture and safe(x:GetTexture())
                r, g, b, a = safe(r), safe(g), safe(b), safe(a)
                local ea = x.GetEffectiveAlpha and safe(x:GetEffectiveAlpha())
                out[#out + 1] = name .. (f.kind and (" " .. f.kind) or "") .. " " .. tostring(art)
                    .. (r and g and b and string.format(" color %.1f/%.1f/%.1f/%.1f", r, g, b, a or 1) or " color hidden")
                    .. (ea and string.format(" alpha %.2f", ea) or "")
            end
        end
        for _, k in ipairs({ f:GetChildren() }) do pcall(Look, k, name, deep + 1) end
    end
    for _, unit in ipairs(GroupUnits()) do
        if unit ~= "player" then
            for _, ov in ipairs(OverlaysForUnit(unit)) do
                if not ov.compact then pcall(Look, ov.frame, unit, 0) end
            end
        end
    end
    return out
end
UI.lastLook = CreateFrame("Frame")
UI.lastLook:RegisterEvent("PLAYER_LOGOUT")
UI.lastLook:SetScript("OnEvent", function()
    local R = _G.DevVulxErrors
    if not (R and R.Note and IsInGroup()) then return end
    local ok, lit = pcall(UI.LitNow)
    pcall(R.Note, "Tendwell", "lit around party portraits at reload: " .. (ok and #lit or ("couldn't look, " .. tostring(lit)))
        .. ", you fighting: " .. tostring(safe(UnitAffectingCombat("player"))) .. ", low health rings put out after a fight: " .. (UI.calmedRings or 0))
    for _, line in ipairs(ok and lit or {}) do pcall(R.Note, "Tendwell", "  lit: " .. line) end
end)

local function UpdateAggro(unit)
    local active
    if UnitIsUnit(unit, "player") then
        -- You: warn when a mob turns on you (unless you're the tank)
        active = db.selfAggro and UnitAffectingCombat("player") and not SelfTanking()
            and (InGroup() or db.selfAggroSolo)
    else
        active = db.aggro and InGroup() and UnitAffectingCombat("player") and not IsTank(unit) and KnownTank()
            -- 2.11.9: somebody who isn't fighting can't have aggro (nil = the game won't say)
            and safe(UnitAffectingCombat(unit)) ~= false
    end
    local status = active and UnitThreatSituation(unit) or nil
    local hidden = active and isSecret(status)

    if active then
        if hidden then threatSeen.hidden = threatSeen.hidden + 1
        elseif status ~= nil then threatSeen.readable = threatSeen.readable + 1 end
    end

    -- 2 = tanking but could lose it, 3 = securely tanking
    local on = active and not hidden and status ~= nil and status >= 2

    for _, ov in ipairs(OverlaysForUnit(unit)) do
        if ov.aggro then
            if hidden then
                -- We can't read it, but the game can still draw it, and only for
                -- someone really being attacked (see UI.AddHiddenThreatRing).
                local bar = ov.aggro.hiddenBar
                local ok = bar and pcall(bar.SetValue, bar, status)
                if ok then
                    if not ov.aggro.testing then ov.aggro.tex:SetAlpha(0) end
                    bar:Show()
                    ShowAnim(ov.aggro)
                else
                    if bar then bar:Hide() end
                    HideAnim(ov.aggro)
                end
            elseif on then
                if ov.aggro.hiddenBar then ov.aggro.hiddenBar:Hide() end
                ov.aggro.tex:SetVertexColor(1, 0, 0)
                ov.aggro.tex:SetAlpha(1)
                ShowAnim(ov.aggro)
            elseif not (active and UI.Plates and UI.Plates.heal[unit] == "close") then
                HideAnim(ov.aggro)
            end
        end
    end

    -- 2.13.0, healing: close to pulling a mob, so the same ring in orange (worked out in UI.Plates)
    if active and not on and not hidden and UI.Plates and UI.Plates.heal[unit] == "close" then
        for _, ov in ipairs(OverlaysForUnit(unit)) do
            if ov.aggro and not ov.aggro.testing then
                if ov.aggro.hiddenBar then ov.aggro.hiddenBar:Hide() end
                ov.aggro.tex:SetVertexColor(1, 0.58, 0.05)
                ov.aggro.tex:SetAlpha(1)
                ShowAnim(ov.aggro)
            end
        end
    end

    try(UI.NoteRing, "aggro", unit, (on or hidden) and true or false)
    if active then UI.aggroSeen[UnitLabel(unit)] = hidden and "hidden by the game" or ("threat " .. tostring(status)) end

    local key = safe(UnitGUID(unit)) or unit
    if on and not aggroState[key] then
        if UnitIsUnit(unit, "player") then
            QueueWarn("aggro", "", "You have aggro!", 1, 0.2, 0.2)
        else
            QueueWarn("aggro", "Aggro on ", UnitLabel(unit), 1, 0.2, 0.2)
        end
    end
    aggroState[key] = on or nil
end

---------------------------------------------------------------------------
-- 4. Range fading
---------------------------------------------------------------------------
local function UpdateRange()
    for frame, ov in pairs(hooked) do
        if ov.fadeRange and frame:IsVisible() then
            local unit = FrameUnit(frame)
            try(function()
                if unit and UnitExists(unit) and ((UnitInOtherParty and safe(UnitInOtherParty(unit)))
                    or (UnitPhaseReason and UnitIsConnected(unit) and safe(UnitPhaseReason(unit)))) then
                    return -- Blizzard dims phased / other-group members itself
                end
                if not db.rangeFade or not unit or not UnitExists(unit) or UnitIsUnit(unit, "player") then
                    frame:SetAlpha(1)
                    return
                end
                local inRange, checked = UnitInRange(unit)
                if isSecret(inRange) then
                    frame:SetAlphaFromBoolean(inRange, 1, 0.45)
                elseif checked == false then
                    frame:SetAlpha(1)
                else
                    frame:SetAlpha(inRange and 1 or 0.45)
                end
            end)
        end
    end
end

---------------------------------------------------------------------------
-- 5. Buffs and deaths (checked out of combat)
---------------------------------------------------------------------------
local buffState, buffNames, deadState = {}, {}, {}

local function MyClass()
    local _, c = UnitClass("player")
    return c
end

local function ClassOf(unit)
    local _, c = UnitClass(unit)
    return safe(c)
end

-- Saved choices for a slot (filled with smart defaults the first time)
local function Cfg(slot)
    db.classBuffs = db.classBuffs or {}
    local t = db.classBuffs[slot.key]
    if not t then
        t = {}
        if slot.kind == "unit" then
            for _, c in ipairs(CLASS_ORDER) do t[c] = (slot.defaults and slot.defaults[c]) or "none" end
            t.TANK = slot.tank or "class"
            t.HEALER = slot.healer or "class"
        else
            t.self = slot.default or "none"
        end
        db.classBuffs[slot.key] = t
    end
    if slot.kind == "unit" and t.HEALER == nil then t.HEALER = slot.healer or "class" end
    return t
end

local function ChoiceById(slot, id)
    for _, ch in ipairs(slot.choices) do if ch.id == id then return ch end end
end

local function Blocked(slot, cls, id)
    return slot.block and cls and slot.block[cls] and slot.block[cls][id]
end

-- Best rank of a poison or soulstone in your bags -> "item:12345"
local function FindItem(base, match)
    if not (C_Container and C_Container.GetContainerNumSlots) then return nil end
    local best
    for bag = 0, 4 do
        for slotIdx = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slotIdx)
            local id = info and info.itemID
            if id then
                local name = info.itemName or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id))
                local hit = name and ((match == "suffix" and name:sub(-#base) == base) or name:sub(1, #base) == base)
                if hit and (not best or id > best) then best = id end
            end
        end
    end
    return best and ("item:" .. best) or nil
end

local function ChoiceKnown(ch)
    if ch.item then return FindItem(ch.item, ch.match) ~= nil end -- poisons, soulstones: only if in your bags
    return KnowsSpell(ch.single or "") or (ch.group and KnowsSpell(ch.group))
end

-- The pick for one person: personal pick > tank pick > class pick
local function PickFor(slot, unit)
    local cfg = Cfg(slot)
    if slot.kind ~= "unit" then return cfg.self, "you" end
    local name = safe(UnitName(unit))
    local mine = name and db.personal and db.personal[name] and db.personal[name][slot.key]
    if mine then return mine, "person" end
    if IsTank(unit) and cfg.TANK and cfg.TANK ~= "class" then return cfg.TANK, "tank" end
    if IsHealer(unit) and cfg.HEALER and cfg.HEALER ~= "class" then return cfg.HEALER, "healer" end
    local cls = ClassOf(unit)
    return cls and cfg[cls] or "none", "class"
end

-- Turn a pick into something castable now, falling back to what you know
local function Resolve(slot, pickId, cls)
    if not pickId or pickId == "none" then return nil end
    local ch = ChoiceById(slot, pickId)
    if ch and ChoiceKnown(ch) and not Blocked(slot, cls, ch.id) then return ch end
    for _, other in ipairs(slot.choices) do
        if ChoiceKnown(other) and not Blocked(slot, cls, other.id) then return other end
    end
end

local function AuraLeft(unit, names, filter)
    for _, n in ipairs(names) do
        if n then
            local aura = FindAuraByName(unit, n, filter)
            if aura then
                local exp = safe(aura.expirationTime)
                if exp and exp > 0 then return exp - GetTime(), n end
                return math.huge, n
            end
        end
    end
end

-- Seconds left on a weapon enchant, or nil if none; false if no weapon to enchant
local function WeaponEnchantLeft(invSlot)
    if not GetInventoryItemLink("player", invSlot) then return false end
    if invSlot == 17 and OffhandHasWeapon and not OffhandHasWeapon() then return false end
    if GetWeaponEnchantInfo then
        local hasMH, mhMs, _, _, hasOH, ohMs = GetWeaponEnchantInfo()
        if invSlot == 16 then return hasMH and (mhMs or 0) / 1000 or nil end
        return hasOH and (ohMs or 0) / 1000 or nil
    end
    return nil
end

-- The spell, and what to cast for it: the best rank this person's level can have (BuffRanks.lua).
-- The second is false when they're too low for any rank.
local function SpellFor(ch, unit)
    local ranks = TendwellBuffRanks
    if ch.group and db.groupBuffs and InGroup() and KnowsSpell(ch.group) then
        local cast = ranks.For(ch.group, unit)
        if cast or not (ch.single and KnowsSpell(ch.single)) then return ch.group, cast end
    end
    if ch.single and KnowsSpell(ch.single) then return ch.single, ranks.For(ch.single, unit) end
    return ch.group, ranks.For(ch.group, unit)
end

local function CanCast(spell, unit)
    if C_Spell and C_Spell.IsSpellUsable then
        local ok, usable = pcall(C_Spell.IsSpellUsable, spell)
        if ok and usable == false then return false end
    end
    if unit and C_Spell and C_Spell.IsSpellInRange and not UnitIsUnit(unit, "player") then
        local ok, inRange = pcall(C_Spell.IsSpellInRange, spell, unit)
        if ok and inRange == false then return false end
    end
    return true
end

-- What one person still needs from your class's buffs.
-- Returns a list of { status = "missing"|"low", left, label, icon, action }
-- Auras another paladin is already running on you: { [choiceId] = "Name" }.
-- Paladin auras don't stack, so these are the ones not worth running yourself.
local function AurasOthersRun(slot)
    local taken = {}
    for _, c in ipairs(slot.choices) do
        local n = c.aura or c.single
        local aura = n and FindAuraByName("player", n, "HELPFUL")
        if aura and not FindAuraByName("player", n, "HELPFUL|PLAYER") then
            local src = safe(aura.sourceUnit)
            local who = src and UnitName(src)
            taken[c.id] = (type(who) == "string" and who) or "another paladin"
        end
    end
    return taken
end

-- Like Resolve, but skips auras someone else already covers
local function ResolveFree(slot, pickId, cls, taken)
    if not pickId or pickId == "none" then return nil end
    local function ok(c) return c and ChoiceKnown(c) and not Blocked(slot, cls, c.id) and not taken[c.id] end
    local ch = ChoiceById(slot, pickId)
    if ok(ch) then return ch end
    for _, other in ipairs(slot.choices) do
        if ok(other) then return other end
    end
end

local auraNotice
local auraCheckBusy = false -- the aura check window is working; it reports itself
local function NeedsFor(unit)
    local out = {}
    local isMe = UnitIsUnit(unit, "player")
    local cls = ClassOf(unit)
    for _, slot in ipairs(BUFF_SLOTS[MyClass()] or {}) do
        if slot.kind == "unit" or isMe then
            local ch, taken
            if slot.anyChoice then
                taken = AurasOthersRun(slot)
                ch = ResolveFree(slot, (PickFor(slot, unit)), cls, taken)
                -- Tell me when another paladin starts running an aura, so I don't double up
                auraNotice = auraNotice or {}
                for _, c in ipairs(slot.choices) do
                    local who = taken[c.id]
                    if who and auraNotice[c.id] ~= who and not auraCheckBusy then
                        local msg = who .. " is running " .. c.single .. ". Pick a different aura."
                        if ch then msg = who .. " is running " .. c.single .. ". Run " .. ch.single .. " instead." end
                        Print(msg); ScreenText(msg, 1, 0.82, 0); Ping("buff")
                    end
                    auraNotice[c.id] = who
                end
            elseif slot.caster == "PALADIN" and slot.id == "blessing" and UI.CH then
                -- Skip blessings another paladin already gives them (or promised to)
                local pickId = (PickFor(slot, unit))
                local blessTaken = UI.CH.BlessingsTaken(slot, unit, cls, pickId)
                ch = ResolveFree(slot, pickId, cls, blessTaken)
                UI.CH.NoteBlessShift(cls, pickId, ch, blessTaken)
            else
                ch = Resolve(slot, (PickFor(slot, unit)), cls)
            end
            if ch then
                local status, left, action
                if slot.kind == "weapon" then
                    local l = WeaponEnchantLeft(slot.slot)
                    if l ~= false then
                        if not l then status = "missing" elseif l <= db.warnSeconds then status, left = "low", l end
                        if status then
                            if ch.item then
                                local item = FindItem(ch.item)
                                if item then action = { type = "item", item = item, slot = slot.slot, label = ch.name } end
                            elseif CanCast(ch.single) then
                                action = { type = "spell", spell = ch.single, unit = "player", label = ch.name }
                            end
                        end
                    end
                else
                    local filter = slot.mine and "HELPFUL|PLAYER" or "HELPFUL"
                    local names = ch.aura and { ch.aura } or { ch.single, ch.group }
                    if slot.anyChoice then
                        -- Any aura of yours counts, unless another paladin runs the same one
                        names = {}
                        for _, c in ipairs(slot.choices) do
                            if not taken[c.id] then names[#names + 1] = c.aura or c.single end
                        end
                    end
                    local l = AuraLeft(unit, names, filter)
                    if not l then status = "missing" elseif l <= db.warnSeconds then status, left = "low", l end
                    if status then
                        if ch.item then
                            local item = FindItem(ch.item, ch.match)
                            local id = item and tonumber(item:match("%d+"))
                            local onCD = false
                            if id and C_Container and C_Container.GetItemCooldown then
                                local start, dur = C_Container.GetItemCooldown(id)
                                onCD = (start or 0) > 0 and (dur or 0) > 1.5
                            end
                            if item and not onCD then
                                action = { type = "item", item = item, unit = unit, label = ch.name }
                            end
                        else
                            local spell, cast = SpellFor(ch, unit)
                            if spell and cast == false then
                                status = nil          -- nothing you have works on them yet, so no reminder
                            elseif spell and CanCast(spell, unit) then
                                action = { type = "spell", spell = cast, unit = unit, label = spell }
                            end
                        end
                    end
                end
                if status then
                    out[#out + 1] = { status = status, left = left, slot = slot, choice = ch, action = action,
                                      icon = ch.item and 136064 or SpellIcon(ch.single or ch.group) }
                end
            end
        end
    end
    -- Extra buffs you added yourself
    for i, g in ipairs(db.buffs or {}) do
        if not g.self or isMe then
            local known
            for _, n in ipairs(g) do if KnowsSpell(n) then known = known or n end end
            if known then
                local l = AuraLeft(unit, g, g.mine and "HELPFUL|PLAYER" or "HELPFUL")
                local status = (not l and "missing") or (l <= db.warnSeconds and "low") or nil
                if status then
                    local spell = (g.cast and KnowsSpell(g.cast) and g.cast) or known
                    local cast = TendwellBuffRanks.For(spell, unit)
                    if cast then
                        out[#out + 1] = { status = status, left = l, extra = i, icon = SpellIcon(spell),
                            action = CanCast(spell, unit) and { type = "spell", spell = cast, unit = unit, label = spell } or nil }
                    end
                end
            end
        end
    end
    return out
end

local function RezSpell()
    for _, s in ipairs(REZ_SPELLS) do
        if KnowsSpell(s) then return s end
    end
end

local function SetSecureAction(btn, action)
    if action then
        btn:SetAttribute("type1", action.type)
        btn:SetAttribute("spell", action.spell)
        btn:SetAttribute("item", action.item)
        btn:SetAttribute("unit", action.unit)
        btn:SetAttribute("target-slot", action.slot)
    else
        btn:SetAttribute("type1", nil)
        btn:SetAttribute("spell", nil)
        btn:SetAttribute("item", nil)
        btn:SetAttribute("target-slot", nil)
    end
end

local function ArmCatcher(ov, action, who)
    local c = ov.catcher
    if not c or InCombatLockdown() then return end
    UI.PlaceSecure(ov)
    local unit = FrameUnit(ov.frame)
    c.unit = unit
    if action and unit and db.clickBadges then
        local a = action
        if a.unit and a.unit ~= "player" and not a.slot then
            a = { type = a.type, spell = a.spell, item = a.item, unit = unit, label = a.label } -- the frame's own unit token
        end
        SetSecureAction(c, a)
        c.label, c.who = a.label, who
        c:EnableMouse(true)
    else
        SetSecureAction(c, nil)
        c.label, c.who = nil, nil
        c:EnableMouse(false)
    end
end

function UI.UpdateBuffButton(action)
    local b = UI.buffButton
    if not b or InCombatLockdown() then return end
    if action then
        SetSecureAction(b, action)
        b.icon:SetTexture(action.icon or SpellIcon(action.spell))
        local short = (action.label or ""):gsub("^Greater Blessing of ", "G. "):gsub("^Blessing of ", "")
        b.label:SetText(short .. " > " .. action.who)
        b.count:SetText(action.more > 0 and ("+" .. action.more) or "")
        b.action = action
        if db.buffButton then b:Show() else b:Hide() end
    else
        SetSecureAction(b, nil)
        b.action = nil
        b:Hide()
    end
end

local function DisarmForCombat()
    for _, ov in pairs(hooked) do
        if ov.curer then
            pcall(function()
                ov.curer:SetAttribute("type1", nil)
                ov.curer:SetAttribute("spell1", nil)
                ov.curer.spell = nil
                ov.curer:EnableMouse(false)
            end)
        end
        if ov.catcher then
            pcall(function()
                SetSecureAction(ov.catcher, nil)
                ov.catcher:EnableMouse(false)
                ov.catcher.label = nil
            end)
        end
    end
    if UI.buffButton then
        pcall(function()
            SetSecureAction(UI.buffButton, nil)
            UI.buffButton.action = nil
            UI.buffButton:Hide()
        end)
    end
    if UI.auraCheck and UI.auraCheck:IsShown() then
        pcall(function()
            SetSecureAction(UI.auraCheck.button, nil)
            UI.auraCheck:Hide()
        end)
        UI.auraCheckAfterCombat = true
    end
end

local function SetBadge(ov, kind, iconTex, left)
    local badge = ov.badge
    if not kind then HideAnim(badge) return end
    badge.icon:SetTexture(iconTex)
    if kind == "dead" then
        badge.ring:SetColorTexture(0.6, 0.6, 0.6, 1)
        badge.icon:SetDesaturated(false)
        badge.timer:SetText("")
    elseif kind == "selfrez" then
        badge.ring:SetColorTexture(0.3, 1, 0.4, 1)
        badge.icon:SetDesaturated(false)
        badge.timer:SetText("")
    elseif kind == "rezzing" then
        badge.ring:SetColorTexture(1, 0.82, 0, 1)
        badge.icon:SetDesaturated(false)
        badge.timer:SetText("")
    elseif kind == "missing" then
        badge.ring:SetColorTexture(1, 0.1, 0.1, 1)
        badge.icon:SetDesaturated(true)
        badge.timer:SetText("")
    else
        badge.ring:SetColorTexture(1, 0.82, 0, 1)
        badge.icon:SetDesaturated(false)
        badge.timer:SetText(math.ceil((left or 0) / 60) .. "m")
    end
    ShowAnim(badge)
end

local function CheckBuffs()
    if InCombatLockdown() then return end -- aura timers are hidden in combat
    local rez = RezSpell()
    local queue = { rez = {}, rezLast = {}, missing = {}, low = {} }

    for _, unit in ipairs(BuffUnits()) do
        local key = safe(UnitGUID(unit)) or unit
        local label = UnitLabel(unit)
        local connected = UnitIsConnected(unit)
        local dead = connected and UnitIsDeadOrGhost(unit)

        -- Deaths
        if dead and not deadState[key] and db.deaths and not UnitIsUnit(unit, "player") then
            local msg = label .. " is dead" .. (rez and (" - " .. rez .. " them") or "")
            if db.chat then Print("|cffaaaaaa" .. msg .. "|r") end
            QueueWarn("dead", "Dead: ", label, 0.8, 0.8, 0.8)
        end
        deadState[key] = dead or nil

        local needs = {}
        if connected and not dead and UnitIsVisible(unit) then needs = NeedsFor(unit) end
        if UnitIsUnit(unit, "player") then UI.myNeeds = needs end

        -- Warnings when something drops off
        local now = {}
        for _, n in ipairs(needs) do
            local nkey = key .. ":" .. (n.slot and n.slot.key or ("extra" .. n.extra))
            now[nkey] = n.status
            local prev = buffState[nkey]
            if n.status ~= prev then
                local who = UnitIsUnit(unit, "player") and "you" or label
                local name = (n.choice and n.choice.name) or (n.action and n.action.label) or "A buff"
                if n.status == "missing" and prev == "low" then
                    if db.chat then Print("|cffff5555" .. name .. " faded from " .. who .. "|r") end
                    QueueWarn("buff", "Rebuff: ", label)
                elseif n.status == "low" and db.chat then
                    Print("|cffffd100" .. name .. " on " .. who .. " runs out in " .. math.ceil((n.left or 0) / 60) .. " min|r")
                end
            end
        end
        for k in pairs(buffState) do
            if k:sub(1, #key + 1) == key .. ":" and not now[k] then buffState[k] = nil end
        end
        for k, v in pairs(now) do buffState[k] = v end

        -- Worst need decides the badge; every castable need goes in the queue
        local worst
        for _, n in ipairs(needs) do
            if not worst or (n.status == "missing" and worst.status ~= "missing") then worst = n end
            if n.action then
                local a = n.action
                a.icon = n.icon
                a.unit = a.unit or nil
                local list = n.status == "missing" and queue.missing or queue.low
                list[#list + 1] = { action = a, who = label }
            end
        end

        -- Can they get up without you? Already being rezzed, a Soulstone, or a shaman's Reincarnation
        local selfRez, note
        if dead and not UnitIsUnit(unit, "player") then
            if UnitHasIncomingResurrection and safe(UnitHasIncomingResurrection(unit)) then
                selfRez, note = "rezzing", "Someone is already rezzing them"
            elseif FindAuraByName(unit, "Soulstone Resurrection", "HELPFUL") then
                selfRez, note = "soulstone", "Has a Soulstone: they can get up on their own"
            elseif safe(select(2, UnitClass(unit))) == "SHAMAN" and (safe(UnitLevel(unit)) or 0) >= 30 then
                selfRez, note = "ankh", "Shaman: can Reincarnate if they have an Ankh and it's ready"
            end
        end

        local rezAction
        if dead and rez and not UnitIsUnit(unit, "player") then
            rezAction = { type = "spell", spell = rez, unit = unit, label = rez, icon = SpellIcon(rez) }
            if CanCast(rez, unit) and selfRez ~= "rezzing" and selfRez ~= "soulstone" then
                local list = selfRez == "ankh" and queue.rezLast or queue.rez
                list[#list + 1] = { action = rezAction, who = label }
            end
        end

        for _, ov in ipairs(OverlaysForUnit(unit)) do
            if not ov.badge.testing then
                if ov.catcher then ov.catcher.note = nil end
                if dead and db.deaths and not UnitIsUnit(unit, "player") then
                    if selfRez == "rezzing" then
                        SetBadge(ov, "rezzing", "Interface\\RaidFrame\\Raid-Icon-Rez")
                    elseif selfRez == "soulstone" then
                        SetBadge(ov, "selfrez", "Interface\\Icons\\Spell_Shadow_SoulGem")
                    elseif selfRez == "ankh" then
                        SetBadge(ov, "selfrez", "Interface\\Icons\\Spell_Nature_Reincarnation")
                    else
                        SetBadge(ov, "dead", rez and SpellIcon(rez) or "Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
                    end
                    ArmCatcher(ov, rezAction, label)
                    if ov.catcher then ov.catcher.note = note end
                elseif worst and db.buffBadges then
                    SetBadge(ov, worst.status, worst.icon, worst.left)
                    ArmCatcher(ov, worst.action, label)
                else
                    SetBadge(ov, nil)
                    ArmCatcher(ov, nil)
                end
            end
        end
    end

    -- Buff button: rez first, then missing buffs, then ones about to run out
    local all = {}
    for _, k in ipairs({ "rez", "rezLast", "missing", "low" }) do
        for _, e in ipairs(queue[k]) do all[#all + 1] = e end
    end
    local first = all[1]
    if first then
        local a = first.action
        a.who = first.who
        a.more = #all - 1
        UI.UpdateBuffButton(a)
    else
        UI.UpdateBuffButton(nil)
    end
end

---------------------------------------------------------------------------
-- On-the-fly choices: right-click a portrait (or the buff button, or a badge)
---------------------------------------------------------------------------
local function ClassName(cls)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls]) or (cls:sub(1, 1) .. cls:sub(2):lower())
end

local function PickLabel(slot, id)
    if id == "none" then return "Off" end
    if id == "class" then return "Same as class" end
    local ch = ChoiceById(slot, id)
    if not ch then return "?" end
    if #slot.choices == 1 then return "On" end
    return ch.name
end

local function AfterChange()
    wipe(buffState)
    if UI.CH and MyClass() == "PALADIN" then C_Timer.After(1, function() try(UI.CH.SendBlessings, false, true) end) end
    if UI.RefreshPanel then try(UI.RefreshPanel) end
    try(CheckBuffs)
end

function UI.FillPersonMenu(root, unit)
    local name = safe(UnitName(unit))
    local cls = ClassOf(unit)
    if not name or not cls then return false end
    local slots = {}
    for _, slot in ipairs(BUFF_SLOTS[MyClass()] or {}) do
        if slot.kind == "unit" then slots[#slots + 1] = slot end
    end
    if #slots == 0 then return false end
    db.personal = db.personal or {}

    for _, slot in ipairs(slots) do
        local cfg = Cfg(slot)
        local current, from = PickFor(slot, unit)
        local sub = root:CreateButton(slot.label .. ": " .. PickLabel(slot, current)
            .. (from == "person" and " (just them)" or from == "tank" and " (tank)" or from == "healer" and " (healer)" or ""))

        sub:CreateTitle("Just " .. name)
        local function personal() return db.personal[name] and db.personal[name][slot.key] end
        sub:CreateRadio("Use " .. ClassName(cls) .. " setting", function() return personal() == nil end, function()
            if db.personal[name] then db.personal[name][slot.key] = nil end
            if db.personal[name] and next(db.personal[name]) == nil then db.personal[name] = nil end
            AfterChange()
        end)
        for _, ch in ipairs(slot.choices) do
            if not Blocked(slot, cls, ch.id) then
                sub:CreateRadio(PickLabel(slot, ch.id), function() return personal() == ch.id end, function()
                    db.personal[name] = db.personal[name] or {}
                    db.personal[name][slot.key] = ch.id
                    AfterChange()
                end)
            end
        end
        sub:CreateRadio("Off", function() return personal() == "none" end, function()
            db.personal[name] = db.personal[name] or {}
            db.personal[name][slot.key] = "none"
            AfterChange()
        end)

        sub:CreateDivider()
        sub:CreateTitle("All " .. ClassName(cls) .. "s")
        for _, ch in ipairs(slot.choices) do
            if not Blocked(slot, cls, ch.id) then
                sub:CreateRadio(PickLabel(slot, ch.id), function() return cfg[cls] == ch.id end, function()
                    cfg[cls] = ch.id; AfterChange()
                end)
            end
        end
        sub:CreateRadio("Off", function() return cfg[cls] == "none" end, function()
            cfg[cls] = "none"; AfterChange()
        end)
    end
    return true
end

function UI.OpenPersonMenu(owner, unit)
    if not (MenuUtil and MenuUtil.CreateContextMenu) or not unit or not UnitExists(unit) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Tendwell: " .. (safe(UnitName(unit)) or "?"))
        if not UI.FillPersonMenu(root, unit) then
            root:CreateTitle("No buffs to choose for this character")
        end
    end)
end

function UI.HookUnitMenus()
    if UI.menusHooked or not (Menu and Menu.ModifyMenu) then return end
    UI.menusHooked = true
    for _, which in ipairs({ "SELF", "PARTY", "RAID_PLAYER", "PLAYER", "TARGET", "RAID", "FRIEND" }) do
        pcall(Menu.ModifyMenu, "MENU_UNIT_" .. which, function(_, root, contextData)
            local unit = contextData and contextData.unit
            if not unit or not UnitCanAssist("player", unit) then return end
            local has = false
            for _, slot in ipairs(BUFF_SLOTS[MyClass()] or {}) do if slot.kind == "unit" then has = true end end
            if not has then return end
            root:CreateDivider()
            local sub = root:CreateButton("|cff33ff99Tendwell|r buffs")
            try(UI.FillPersonMenu, sub, unit)
        end)
    end
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
local function UpdateUnit(unit)
    try(UpdateDebuff, unit)
    try(UpdateHots, unit)
end

---------------------------------------------------------------------------
-- 6. Low health and low mana (display only: the game evaluates the numbers)
---------------------------------------------------------------------------
local curves = {}
local function ThresholdCurve(kind, pct, r, g, b)
    local c = curves[kind]
    if c and c.pct == pct then return c.curve end
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
    local ok, curve = pcall(function()
        local cv = C_CurveUtil.CreateColorCurve()
        if cv.SetType and Enum and Enum.LuaCurveType then cv:SetType(Enum.LuaCurveType.Step) end
        cv:AddPoint(0, CreateColor(r, g, b, 1))          -- below the line: visible
        cv:AddPoint(pct / 100, CreateColor(r, g, b, 0))  -- at or above: hidden
        cv:AddPoint(1, CreateColor(r, g, b, 0))
        return cv
    end)
    if not ok then return nil end
    curves[kind] = { pct = pct, curve = curve }
    return curve
end

local function UpdateVitals()
    local hpCurve = db.lowHealth and UnitHealthPercent and ThresholdCurve("hp", db.lowHealthPct, 1, 0, 0)
    local mpCurve = db.lowMana and UnitPowerPercent and ThresholdCurve("mp", db.lowManaPct, 1, 1, 1)
    for frame, ov in pairs(hooked) do
        local unit = FrameUnit(frame)
        local live = unit and not (ov.pet and not db.petFrames) and frame:IsVisible() and UnitExists(unit) and UnitIsConnected(unit)
            and not UnitIsDeadOrGhost(unit) and UnitCanAssist("player", unit)
        -- low health ring
        if ov.lowhp and not ov.lowhp.testing then
            local shown = false
            -- 2.11.9: when the health is readable, go by the number itself
            local h, m = live and safe(UnitHealth(unit)), live and safe(UnitHealthMax(unit))
            local known = h and m and m > 0
            local fine = known and h / m * 100 >= db.lowHealthPct
            -- 2.13.4: this is the one that kept Eclaire red with nobody fighting. Her health stays hidden from add-ons after a fight
            -- too, so the ring was left on with only the game's hidden color to keep it dark, and that isn't dependable (the reload
            -- records of Jan 1, 2027 name this ring, twice, with her near full health). So with neither of you fighting, it only
            -- comes on for a health number Tendwell can actually read.
            local calm = not known and not safe(UnitAffectingCombat("player")) and not (unit and safe(UnitAffectingCombat(unit)))
            if live and hpCurve and not fine and not calm then
                shown = pcall(function()
                    local col = UnitHealthPercent(unit, false, hpCurve)
                    ov.lowhp.tex:SetVertexColor(col:GetRGBA())
                end)
            end
            if shown then ShowAnim(ov.lowhp)
            else
                if calm and ov.lowhp:IsShown() then UI.calmedRings = (UI.calmedRings or 0) + 1 end
                HideAnim(ov.lowhp)
                ov.lowhp.tex:SetVertexColor(1, 0, 0, 0)         -- and see-through, so nothing is left of the hidden color
            end
            if unit and known then try(UI.NoteRing, "low health", unit, shown) end
        end
        -- low mana icon
        if ov.mana and not ov.manaTesting then
            local shown = false
            if live and mpCurve then
                local ptype = safe(UnitPowerType(unit))
                if ptype == nil or ptype == 0 then
                    shown = pcall(function()
                        local col = UnitPowerPercent(unit, 0, false, mpCurve)
                        ov.mana:SetVertexColor(col:GetRGBA())
                    end)
                end
            end
            if not shown then ov.mana:SetVertexColor(1, 1, 1, 0) end
        end
    end
end

-- After combat: who is low on mana (numbers are readable again)
local function ReportMana()
    if not db.manaChat or not InGroup() then return end
    local low = {}
    for _, unit in ipairs(GroupUnits()) do
        local max = safe(UnitPowerMax(unit, 0))
        local cur = safe(UnitPower(unit, 0))
        if max and cur and max > 0 and safe(UnitPowerType(unit)) == 0 and not UnitIsDeadOrGhost(unit) then
            local pct = math.floor(cur / max * 100 + 0.5)
            if pct < db.lowManaPct then low[#low + 1] = { label = UnitLabel(unit), pct = pct } end
        end
    end
    if #low == 0 then return end
    table.sort(low, function(a, b) return a.pct < b.pct end)
    local parts = {}
    for _, e in ipairs(low) do parts[#parts + 1] = e.label .. " " .. e.pct .. "%" end
    Print("|cff4fa3ffLow mana:|r " .. table.concat(parts, ", "))
end

-- Tell the group who you're rezzing so two healers don't rez the same person
local function AnnounceRez(target, spellID)
    if not db.rezAnnounce or not InGroup() then return end
    target = safe(target)
    -- Casting on a corpse the game often reports the target as "Unknown". Work out who it is:
    -- the dead group member under your mouse or targeted, or the only one lying dead.
    local unknown = (UNKNOWNOBJECT and target == UNKNOWNOBJECT) or target == "Unknown"
    if not target or target == "" or unknown then
        target = nil
        local function deadName(u)
            if UnitExists(u) and UnitIsDead(u) and not UnitIsUnit(u, "player") then
                for _, g in ipairs(GroupUnits()) do
                    if UnitIsUnit(u, g) then return safe(UnitName(g)) end
                end
            end
        end
        target = deadName("mouseover") or deadName("target")
        if not target then
            local only
            for _, g in ipairs(GroupUnits()) do
                if not UnitIsUnit(g, "player") and UnitIsDead(g) then
                    if only then only = false break end
                    only = g
                end
            end
            if only then target = safe(UnitName(only)) end
        end
        if not target or target == "" then return end   -- can't tell who: say nothing rather than "Unknown"
    end
    local name = C_Spell and C_Spell.GetSpellName and safe(C_Spell.GetSpellName(spellID))
    local isRez = false
    for _, r in ipairs(REZ_SPELLS) do if r == name then isRez = true end end
    if not isRez then return end
    local channel = (IsInRaid() and "RAID") or "PARTY"
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then channel = "INSTANCE_CHAT" end
    local msg = "Resurrecting " .. target .. " (" .. name .. ")"
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send then pcall(send, msg, channel) end
end

local function RefreshAll()
    HookFrames()
    for _, ov in pairs(hooked) do
        try(SyncNative, ov)
        if ov.pet and not db.petFrames then HideAnim(ov.glow) end
    end
    for _, unit in ipairs(GroupUnits()) do
        UpdateUnit(unit)
        try(UpdateAggro, unit)
    end
    for _, unit in ipairs({ "pet", "partypet1", "partypet2", "partypet3", "partypet4" }) do
        if UnitExists(unit) then UpdateUnit(unit) end
    end
    try(CheckBuffs)
    try(UpdateRange)
    if not InCombatLockdown() and UI.UpdatePotions then try(UI.UpdatePotions) end
    if not InCombatLockdown() and UI.CH and UI.CH.Layout then try(UI.CH.Layout) end
    if UI.CH and UI.CH.RepointStrip then try(UI.CH.RepointStrip, "target"); try(UI.CH.RepointStrip, "focus") end
end

-- Re-arm the portrait click when someone dies or comes back (out of combat only)
local function CheckDeaths()
    if InCombatLockdown() then return end
    for frame, ov in pairs(hooked) do
        if ov.curer then
            local unit = FrameUnit(frame)
            local dead = unit and UnitExists(unit) and UnitIsDeadOrGhost(unit) or false
            if dead ~= ov.wasDead then
                ov.wasDead = dead
                ArmCurer(ov, ov.dispelType)
            end
        end
    end
end

local function FastTick()
    try(CheckDeaths)
    try(UI.ClearAggroRings)
    for _, unit in ipairs(GroupUnits()) do try(UpdateAggro, unit) end
    try(UpdateRange)
    try(UpdateVitals)
    if UI.CheckThreat then try(UI.CheckThreat) end
    if UI.CH and UI.CH.Fast then try(UI.CH.Fast) end
end

local function IsGroupUnit(unit)
    return unit == "player" or unit == "target" or unit == "focus" or unit == "pet"
        or (unit and (unit:match("^party%d$") or unit:match("^raid%d+$") or unit:match("^partypet%d$"))) ~= nil
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE",
                     "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "UNIT_AURA",
                     "UNIT_THREAT_SITUATION_UPDATE", "SPELLS_CHANGED", "PLAYER_ROLES_ASSIGNED", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UNIT_SPELLCAST_SENT",
                     "UNIT_SPELLCAST_SUCCEEDED", "MODIFIER_STATE_CHANGED", "BAG_UPDATE_DELAYED", "UNIT_PET", "CHAT_MSG_ADDON",
                     "BAG_UPDATE_COOLDOWN", "UPDATE_BINDINGS" }) do
    pcall(PW.RegisterEvent, PW, e)
end

-- 2.7.19: a few lines of activity for the shared error recorder, so an error's lead-up is saved too.
-- (kept inside UI: this file is at Lua's limit of 200 top-level locals)
do
local noteGroup
local function Note(text) local R = _G.DevVulxErrors; if R and R.Note then pcall(R.Note, "Tendwell", text) end end
UI.NoteEvent = function(event)
    if event == "PLAYER_REGEN_DISABLED" then Note("combat started")
    elseif event == "PLAYER_REGEN_ENABLED" then Note("combat ended")
    elseif event == "GROUP_ROSTER_UPDATE" then
        local n = GetNumGroupMembers and GetNumGroupMembers() or 0
        local kind = (IsInRaid and IsInRaid()) and "raid" or (n > 0 and "party" or "solo")
        local now = kind .. " " .. n
        if now ~= noteGroup then noteGroup = now; Note("group: " .. (n > 0 and (kind .. " of " .. n) or "solo")) end
    elseif event == "PLAYER_LOGIN" then Note("Tendwell " .. ((C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "?") .. " starting")
    end
end
end

PW:SetScript("OnEvent", function(self, event, arg1, ...)
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" or event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_LOGIN" then pcall(UI.NoteEvent, event) end
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        -- Lets Tendwell users in the same group take turns (drink announcements)
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, "Tendwell") end
        TendwellDB = TendwellDB or {}
        db = TendwellDB
        for k, v in pairs(DEFAULTS) do
            if db[k] == nil then db[k] = v end
        end
        -- 1.6: class buffs moved to the new buff catalog; the old list
        -- becomes "extra buffs" and starts empty
        if (db.version or 0) < 16 then
            db.buffs = {}
            db.blessByClass = nil
            db.version = 16
        end
        db.buffs = db.buffs or {}
        db.personal = db.personal or {}
        db.classBuffs = db.classBuffs or {}
        -- 2.11.10: the big cooldown row is clickable too; switched on once, then your choice sticks
        if not db.bigRowClickable then db.clickEssential = true; db.bigRowClickable = true end
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        try(UI.BuildSettings)
        try(UI.BuildMinimapButton)
        try(UI.HookUnitMenus)
        C_Timer.After(3, function() try(ApplyBuiltinDefaults); try(ApplyCombatDefaults) end)
        try(UI.BuildBuffButton)
        try(UI.BuildCureMeButton)
        try(UI.BuildFiveSec)
        try(UI.BuildPotions)
        try(UI.CH.Init)
        -- item names can arrive a moment after login: look at the bags again
        C_Timer.After(5, function() if not InCombatLockdown() then try(UI.UpdatePotions) end end)
        RefreshAll()
        C_Timer.NewTicker(1, function() try(CheckBuffs) end)
        C_Timer.NewTicker(0.25, FastTick)
    elseif event == "UNIT_AURA" then
        if IsGroupUnit(arg1) then UpdateUnit(arg1) end
        if arg1 == "player" then try(UI.CheckDrinking) end
    elseif event == "CHAT_MSG_ADDON" then
        try(UI.OnAddonMessage, arg1, ...)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if arg1 == "player" then
            local spellID = select(2, ...)
            try(UI.OnOwnCast, spellID)
            try(UI.CH.OnCast, spellID)
            try(UI.Hots.OnCast, spellID)
        end
    elseif event == "MODIFIER_STATE_CHANGED" then
        if UI.clickTipFrame then try(UI.RefreshClickTip) end
    elseif event == "BAG_UPDATE_DELAYED" then
        if not InCombatLockdown() then try(UI.CheckReagents); try(UI.UpdatePotions)
        else try(UI.UpdatePotionCooldowns) end
    elseif event == "BAG_UPDATE_COOLDOWN" then
        try(UI.UpdatePotionCooldowns)
    elseif event == "UPDATE_BINDINGS" then
        try(UI.UpdatePotions)
        try(UI.CH.AimButtons)
    elseif event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(0.2, RefreshAll)
        -- Walking into a dungeon or raid: a fresh reagent check
        local inInstance, kind = IsInInstance()
        if inInstance and (kind == "party" or kind == "raid") then
            C_Timer.After(4, function() try(UI.CheckReagents, false, true) end)
            try(UI.CH.OnEnterInstance)
        end
    elseif event == "UNIT_PET" then
        C_Timer.After(0.3, RefreshAll)
    elseif event == "UNIT_SPELLCAST_SENT" then
        local _, unit, target, _, spellID = event, arg1, select(1, ...)
        if arg1 == "player" then try(AnnounceRez, target, spellID); try(UI.CH.OnSent, target); try(UI.Hots.OnSent, target, spellID) end
    elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" then
        local u = event == "PLAYER_TARGET_CHANGED" and "target" or "focus"
        HookFrames()
        if UnitExists(u) then UpdateUnit(u) else
            for _, ov in ipairs({ hooked[TargetFrame], hooked[FocusFrame] }) do
                if ov then HideAnim(ov.glow) end
            end
        end
        try(CheckBuffs)
        try(UI.CH.RepointStrip, u)
        if u == "target" and UI.CH.SoulstoneLabel then try(UI.CH.SoulstoneLabel) end
    elseif event == "UNIT_THREAT_SITUATION_UPDATE" then
        if IsGroupUnit(arg1) then try(UpdateAggro, arg1) end
    elseif event == "PLAYER_REGEN_DISABLED" then
        try(UI.CH.OnCombatStart)
        DisarmForCombat()
        C_Timer.After(2, function() try(UI.ProbeCombat) end)
        threatSeen.readable, threatSeen.hidden = 0, 0
    elseif event == "PLAYER_REGEN_ENABLED" then
        if db.aggroReport and (threatSeen.readable + threatSeen.hidden) > 0 then
            if threatSeen.hidden > 0 and threatSeen.readable == 0 then
                Print("aggro test: threat was |cffffd100hidden|r last fight - the red ring used the game-drawn route (no sound or text, ring only).")
            elseif threatSeen.hidden == 0 then
                Print("aggro test: threat was |cff00ff00readable|r last fight - full warnings with sound work.")
            else
                Print("aggro test: threat was readable " .. threatSeen.readable .. " times and hidden " .. threatSeen.hidden .. " times last fight.")
            end
        end
        for _, unit in ipairs(GroupUnits()) do try(UpdateAggro, unit) end
        C_Timer.After(0.2, RefreshAll)
        C_Timer.After(1.5, function() try(ReportMana) end)
        if UI.auraCheckAfterCombat then
            UI.auraCheckAfterCombat = false
            C_Timer.After(1, function() try(UI.ShowAuraCheckAll) end)
        end
    elseif event == "SPELLS_CHANGED" then
        C_Timer.After(0.5, function() try(UI.BuildCureMeButton) end)
        C_Timer.After(0.2, RefreshAll)
    elseif event == "GROUP_ROSTER_UPDATE" then
        C_Timer.After(1, function() try(UI.CheckNewPaladins) end)
        C_Timer.After(2, function() try(UI.CH.PruneBlessings); try(UI.CH.SendBlessings) end)
        C_Timer.After(0.2, RefreshAll)
    else
        C_Timer.After(0.2, RefreshAll)
    end
end)

---------------------------------------------------------------------------
-- Cure reminder on hover
---------------------------------------------------------------------------
local BUTTON_NAMES = {
    LeftButton = "Left Click", Button1 = "Left Click",
    RightButton = "Right Click", Button2 = "Right Click",
    MiddleButton = "Middle Click", Button3 = "Middle Click",
    Button4 = "Mouse 4", Button5 = "Mouse 5",
}

-- spell name -> "Shift-Left Click", read from the game's Click Casting setup
local function ClickBindings()
    local out = {}
    if not (C_ClickBindings and C_ClickBindings.GetProfileInfo) then return out end
    local ok, list = pcall(C_ClickBindings.GetProfileInfo)
    if not ok or type(list) ~= "table" then return out end
    for _, b in ipairs(list) do
        if b.type == 1 and b.actionID and b.button then -- 1 = spell
            local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(b.actionID)
            if name then
                local mods = (GetStringFromModifiers and b.modifiers and GetStringFromModifiers(b.modifiers)) or ""
                local btn = BUTTON_NAMES[b.button] or b.button
                local text = (mods ~= "" and (mods .. "-") or "") .. btn
                out[name] = out[name] and (out[name] .. " or " .. text) or text
            end
        end
    end
    return out
end

local function KnownCures()
    local list = {}
    for _, c in ipairs(CURES) do
        if KnowsSpell(c[1]) then list[#list + 1] = c end
    end
    return list
end

local function CuresFor(c)
    local t = {}
    for _, kind in ipairs(CURE_TYPES) do if c[kind] then t[#t + 1] = kind end end
    return table.concat(t, ", ")
end

-- Is a line starting with this text already on the tooltip? (stops doubles on refresh)
local function TipHas(pattern)
    for i = 1, GameTooltip:NumLines() do
        local fs = _G["GameTooltipTextLeft" .. i]
        local t = fs and fs:GetText()
        -- 2.7.22: other players' tooltip lines can be secret in Forever 1.60.1; skip them
        if t and not isSecret(t) and t:find(pattern) then return true end
    end
    return false
end

function UI.AddCureTip(frame)
    if not db.cureTip then return end
    if GameTooltip:IsOwned(frame) and TipHas("^Cure with") then return end
    local ov = hooked[frame]
    if not ov or not ov.glow:IsShown() or ov.glow.testing then return end
    local cures = KnownCures()
    if #cures == 0 then return end

    if not GameTooltip:IsOwned(frame) or not GameTooltip:IsShown() then
        GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
        UI.tipOwner = frame
    end
    local binds = ClickBindings()
    local dtype = ov.dispelType
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Cure with" .. (dtype and (" (" .. dtype .. ")") or "") .. ":", 1, 0.82, 0)
    local shown = 0
    for _, c in ipairs(cures) do
        if not dtype or c[dtype] then
            local key = binds[c[1]]
            if key then
                GameTooltip:AddDoubleLine(key, c[1], 0.2, 1, 0.2, 1, 1, 1)
            else
                GameTooltip:AddDoubleLine("not bound", c[1], 1, 0.3, 0.3, 0.7, 0.7, 0.7)
            end
            if not dtype then
                GameTooltip:AddLine("   removes " .. CuresFor(c), 0.6, 0.6, 0.6)
            end
            shown = shown + 1
        end
    end
    if shown == 0 then GameTooltip:AddLine("none of your cures remove " .. dtype, 1, 0.3, 0.3) end
    GameTooltip:Show()
end

-- Click reminder: hover any portrait to see what each of your clicks does.
-- Hold Shift, Ctrl or Alt and the list switches to that set. Works in combat.
local INTERACTIONS = { [1] = "Target them", [2] = "Open their menu" }

local function NiceMods(text)
    text = (text or ""):lower():gsub("%-", " + ")
    return (text:gsub("(%a)(%a*)", function(a, b) return a:upper() .. b end))
end

function UI.AddClickTip(frame)
    if not db.clickTip or not hooked[frame] then return end
    if not (C_ClickBindings and C_ClickBindings.GetProfileInfo) then return end
    local ok, list = pcall(C_ClickBindings.GetProfileInfo)
    if not ok or type(list) ~= "table" or #list == 0 then return end
    if GameTooltip:IsOwned(frame) and TipHas("^Your .*clicks") then return end

    local mods
    if C_ClickBindings.MakeModifiers then
        local okm, m = pcall(C_ClickBindings.MakeModifiers)
        if okm then mods = m end
    end
    local modText = ""
    if mods and mods ~= 0 and GetStringFromModifiers then modText = NiceMods(GetStringFromModifiers(mods)) end

    local rows = {}
    for _, b in ipairs(list) do
        if b.button and (b.modifiers or 0) == (mods or 0) then
            local what
            if b.type == 1 and b.actionID then
                what = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(b.actionID)
            elseif b.type == 2 and b.actionID and GetMacroInfo then
                local name = GetMacroInfo(b.actionID)
                what = name and ("Macro: " .. name)
            elseif b.type == 3 then
                what = INTERACTIONS[b.actionID]
            end
            if what then rows[#rows + 1] = { BUTTON_NAMES[b.button] or b.button, what } end
        end
    end
    table.sort(rows, function(a, c) return a[1] < c[1] end)

    if not GameTooltip:IsOwned(frame) or not GameTooltip:IsShown() then
        GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
        UI.tipOwner = frame
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(modText ~= "" and ("Your " .. modText .. " clicks") or "Your clicks", 1, 0.82, 0)
    if #rows == 0 then GameTooltip:AddLine("nothing bound", 0.6, 0.6, 0.6) end
    for _, r in ipairs(rows) do GameTooltip:AddDoubleLine(r[1], r[2], 0.2, 1, 0.2, 1, 1, 1) end
    if modText == "" then GameTooltip:AddLine("Hold Shift, Ctrl or Alt to see those", 0.55, 0.55, 0.55) end
    GameTooltip:Show()
    UI.clickTipFrame = frame
end

-- Shift / Ctrl / Alt pressed while hovering: rebuild the tooltip for that set
function UI.RefreshClickTip()
    local f = UI.clickTipFrame
    if not f or not db.clickTip or not GameTooltip:IsOwned(f) or not (f.IsMouseOver and f:IsMouseOver()) then return end
    local h = f:GetScript("OnEnter")
    if h then pcall(h, f) else GameTooltip:ClearLines() end
    try(UI.AddCureTip, f)
    try(UI.AddClickTip, f)
end

---------------------------------------------------------------------------
-- Drinking: tell the party you're drinking, so the tank waits
---------------------------------------------------------------------------
local DRINKS = { "Drink", "Food & Drink", "Refreshment" }
local drinking = false
local DRINK_LINES = {
    "Drinking, one moment.",
    "Drinking, give me a sec.",
    "Quick drink, then we go.",
    "Refilling mana, one sec.",
    "Drinking, hold up a moment.",
    "Mana break, be right with you.",
    "Topping off, one moment.",
    "Drinking, almost ready.",
    "Need a drink, one sec.",
    "Grabbing some mana, hang on.",
    "Quick sip, hang on.",
    "Topping off, don't pull yet.",
    "Drinking up, almost ready.",
    "Refilling, be right with you.",
    "Low on mana, one moment.",
    "Sipping, two secs.",
    "Drinking, hold the pull.",
    "Recharging, one moment.",
    "Water break, be right there.",
    "Filling the tank, one sec.",
    "Drinking, wait for me.",
    "Mana's low, quick drink.",
    "Catching my breath, one sec.",
    "Drinking, don't go without me.",
    "Short drink, then let's go.",
    "Hang tight, drinking.",
}
local lastDrinkLine
local lastOtherDrink = -1000 -- when another Tendwell user in the group last announced
local DRINK_QUIET = 20       -- quiet only for that same drink break, then anyone can speak again

-- Another Tendwell user said they're drinking
function UI.OnAddonMessage(prefix, msg, channel, sender)
    if prefix ~= "Tendwell" then return end
    if msg ~= "DRINK" then
        if UI.CH then try(UI.CH.OnAddonMessage, msg, sender) end
        return
    end
    local who = sender and (Ambiguate and Ambiguate(sender, "short") or sender:match("^[^-]+"))
    if who and who == safe(UnitName("player")) then return end
    lastOtherDrink = GetTime()
end

local function GroupChannel()
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    return IsInRaid() and "RAID" or "PARTY"
end

local function SayToGroup(msg)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send then pcall(send, msg, GroupChannel()) end
end

function UI.CheckDrinking()
    if InCombatLockdown() then drinking = false return end
    local now = false
    for _, name in ipairs(DRINKS) do
        if FindAuraByName("player", name, "HELPFUL") then now = true break end
    end
    if now and not drinking and db.drinkAnnounce and InGroup() and not IsInRaid() then
        local max, cur = safe(UnitPowerMax("player", 0)), safe(UnitPower("player", 0))
        local pct = (max and cur and max > 0) and math.floor(cur / max * 100 + 0.5) or nil
        if safe(UnitPowerType("player")) == 0 and (not pct or pct < 90) then
            -- Another Tendwell user in the group may sit down at the same moment.
            -- Wait a random moment; whoever goes first tells the others, and only one speaks.
            local asked = GetTime()
            if asked - lastOtherDrink < DRINK_QUIET then return end
            C_Timer.After(0.2 + math.random() * 1.3, function()
                if not drinking or InCombatLockdown() or lastOtherDrink >= asked then return end
                -- A different line each time, never the same one twice in a row
                local pick
                repeat pick = math.random(#DRINK_LINES) until pick ~= lastDrinkLine or #DRINK_LINES < 2
                lastDrinkLine = pick
                if C_ChatInfo and C_ChatInfo.SendAddonMessage then
                    pcall(C_ChatInfo.SendAddonMessage, "Tendwell", "DRINK", GroupChannel())
                end
                SayToGroup(DRINK_LINES[pick])
            end)
        end
    end
    drinking = now
end

---------------------------------------------------------------------------
-- Reagents: warn before you run out of what your buffs and rez need
---------------------------------------------------------------------------
local function ReagentNeeds()
    local lvl = safe(UnitLevel("player")) or 1
    local out = {}
    local function add(id, name, low, why) out[#out + 1] = { id = id, name = name, low = low, why = why } end
    if KnowsSpell("Prayer of Fortitude") or KnowsSpell("Prayer of Spirit") or KnowsSpell("Prayer of Shadow Protection") then
        if lvl < 60 and KnowsSpell("Prayer of Fortitude") then add(17028, "Holy Candle", 10, "Prayer of Fortitude") end
        if lvl >= 56 then add(17029, "Sacred Candle", 10, "group Fortitude, Spirit and Shadow Protection") end
    end
    if KnowsSpell("Gift of the Wild") then
        if lvl >= 60 then add(17026, "Wild Thornroot", 10, "Gift of the Wild") else add(17021, "Wild Berries", 10, "Gift of the Wild") end
    end
    if KnowsSpell("Greater Blessing of Might") or KnowsSpell("Greater Blessing of Wisdom") or KnowsSpell("Greater Blessing of Kings") then
        add(21177, "Symbol of Kings", 20, "Greater Blessings")
    end
    if KnowsSpell("Arcane Brilliance") then add(17020, "Arcane Powder", 10, "Arcane Brilliance") end
    if KnowsSpell("Rebirth") then
        local seeds = { { 60, 17038, "Ironwood Seed" }, { 50, 17037, "Hornbeam Seed" }, { 40, 17036, "Ashwood Seed" },
                        { 30, 17035, "Stranglethorn Seed" }, { 20, 17034, "Maple Seed" } }
        for _, sd in ipairs(seeds) do
            if lvl >= sd[1] then add(sd[2], sd[3], 2, "Rebirth"); break end
        end
    end
    if KnowsSpell("Reincarnation") then add(17030, "Ankh", 2, "Reincarnation") end
    if KnowsSpell("Create Soulstone") or KnowsSpell("Create Soulstone (Minor)") then add(6265, "Soul Shard", 3, "Soulstones") end
    return out
end

local function ItemCount(id)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    local ok, n = pcall(fn, id)
    return (ok and safe(n)) or 0
end

local reagentWarned = {}
function UI.CheckReagents(force, fresh)
    if fresh then wipe(reagentWarned) end
    if not db.reagentCheck and not force then return end
    local any, lows = false, {}
    for _, r in ipairs(ReagentNeeds()) do
        any = true
        local n = ItemCount(r.id)
        if n < r.low then
            if force or not reagentWarned[r.id] then
                lows[#lows + 1] = "|cffffd100" .. r.name .. "|r: " .. n .. " left (for " .. r.why .. ")"
            end
            reagentWarned[r.id] = true
        else
            reagentWarned[r.id] = nil
        end
    end
    if #lows > 0 then
        Print("|cffff8844Low on reagents|r")
        for _, l in ipairs(lows) do Print("   " .. l) end
        QueueWarn("reagent", "Low on reagents", "", 1, 0.55, 0.25)
    elseif force then
        Print(any and "reagents: you're stocked up." or "reagents: none of your spells need any.")
    end
end

---------------------------------------------------------------------------
-- Five-second rule: after you spend mana, regen pauses for 5 seconds
---------------------------------------------------------------------------
local fsrLast = 0

function UI.BuildFiveSec()
    if UI.fiveSec or not PlayerFrame then return end
    local c = PlayerFrame.PlayerFrameContent
    local mb = (c and c.PlayerFrameContentMain and c.PlayerFrameContentMain.ManaBarArea
        and c.PlayerFrameContentMain.ManaBarArea.ManaBar) or _G.PlayerFrameManaBar
    local bar = CreateFrame("StatusBar", nil, PlayerFrame)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.55, 0.78, 1)
    bar:SetMinMaxValues(0, 5)
    bar:SetHeight(3)
    if mb then
        bar:SetPoint("TOPLEFT", mb, "BOTTOMLEFT", 0, -1)
        bar:SetPoint("TOPRIGHT", mb, "BOTTOMRIGHT", 0, -1)
    else
        bar:SetPoint("TOPLEFT", PlayerFrame, "BOTTOMLEFT", 100, 22)
        bar:SetWidth(120)
    end
    bar:SetFrameLevel(PlayerFrame:GetFrameLevel() + 8)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.5)
    bar:Hide()
    bar:SetScript("OnUpdate", function(self)
        local left = 5 - (GetTime() - fsrLast)
        if left <= 0 or not db.fiveSec then self:Hide() else self:SetValue(left) end
    end)
    UI.fiveSec = bar
end

local probe = {}

local function CostsMana(spellID)
    if not (C_Spell and C_Spell.GetSpellPowerCost) then return true end
    local ok, costs = pcall(C_Spell.GetSpellPowerCost, spellID)
    if not ok or type(costs) ~= "table" then return true end
    for _, c in ipairs(costs) do
        local t = safe(c.type)
        if t == nil then return true end -- hidden: assume it did
        if t == 0 and (safe(c.cost) or 1) > 0 then return true end
    end
    return false
end

function UI.OnOwnCast(spellID)
    probe.casts = spellID ~= nil and not isSecret(spellID)
    if not db.fiveSec or not UI.fiveSec then return end
    local pt = safe(UnitPowerType("player"))
    -- Druids keep their mana in Bear and Cat Form, and shifting costs mana, so they always count
    if pt ~= nil and pt ~= 0 and MyClass() ~= "DRUID" then return end
    if spellID == nil or isSecret(spellID) or CostsMana(spellID) then
        fsrLast = GetTime()
        UI.fiveSec:SetValue(5)
        UI.fiveSec:Show()
    end
end

---------------------------------------------------------------------------
-- Threat: a warning before you pull a mob off the tank (healing makes threat
-- too), and, when you tank, a warning the moment your target turns away.
-- Only when the game lets add-ons read threat; the game's own threat % on the
-- target frame (Blizzard page) keeps working either way.
---------------------------------------------------------------------------
local threatWarned, threatGUID, tankingGUID = false, nil, nil

-- A mob you had, that isn't your target, has gone to somebody (from BearCoach.lua). Same warning as for your target.
function UI.TankLost(mob, who)
    if not db.lostAggro then return end
    ScreenText("Lost aggro: " .. mob .. " is on " .. who, 1, 0.2, 0.2)
    Ping("threat")
end

function UI.CheckThreat()
    local fighting = UnitAffectingCombat("player") and UnitExists("target") and UnitCanAttack("player", "target")
        and not UnitIsDeadOrGhost("target")
    if not fighting then threatWarned, threatGUID, tankingGUID = false, nil, nil return end
    local ok, isTanking, _, scaled = pcall(UnitDetailedThreatSituation, "player", "target")
    if not ok then return end
    if scaled ~= nil then probe.threatPct = not isSecret(scaled) end
    isTanking, scaled = safe(isTanking), safe(scaled)
    local guid = safe(UnitGUID("target"))
    if guid ~= threatGUID then threatWarned, threatGUID = false, guid end
    local name = safe(UnitName("target")) or "your target"

    if SelfTanking() then
        if not db.lostAggro or not InGroup() then tankingGUID = nil return end
        if isTanking == true then
            tankingGUID = guid
        elseif isTanking == false and guid and tankingGUID == guid then
            tankingGUID = nil
            local who = safe(UnitName("targettarget"))
            local msg = "Lost aggro: " .. name .. (who and (" is on " .. who) or "")
            ScreenText(msg, 1, 0.2, 0.2)
            if db.chat then Print("|cffff4040" .. msg .. "|r") end
            Ping("threat")
        end
        return
    end

    tankingGUID = nil
    if not db.threatWarn or not InGroup() or isTanking == true or not scaled then return end
    if scaled >= db.threatWarnPct then
        if not threatWarned then
            threatWarned = true
            ScreenText("Ease off: " .. math.floor(scaled) .. "% threat on " .. name, 1, 0.55, 0)
            Ping("threat")
        end
    elseif scaled < db.threatWarnPct - 15 then
        threatWarned = false -- dropped well back: warn again next time
    end
end

---------------------------------------------------------------------------
-- Potion buttons: one always uses your best mana potion (or mana gem / rune),
-- one your best Healthstone or healing potion. They work in combat and each
-- has its own key. Out of combat Tendwell picks the item from your bags; the
-- game locks the choice during a fight.
---------------------------------------------------------------------------
local POTIONS = {
    { id = "mana", button = "TendwellManaPotionButton", label = "Mana", fallback = 134851,
      noMana = { WARRIOR = true, ROGUE = true },
      -- higher rank first: mage gems are free and on their own cooldown
      ranks = { { "Mana Ruby", 3 }, { "Mana Citrine", 3 }, { "Mana Jade", 3 }, { "Mana Agate", 3 }, { "Mana Emerald", 3 },
                { "Mana Potion", 2 }, { "Demonic Rune", 1 }, { "Dark Rune", 1 } } },
    { id = "health", button = "TendwellHealthPotionButton", label = "Healing", fallback = 134830,
      ranks = { { "Healthstone", 3 }, { "Healing Potion", 2 }, { "Healing Draught", 2 }, { "Whipper Root Tuber", 1 } } },
}
UI.potionPick = {}

local function ItemInfo(id)
    local name, level
    if C_Item and C_Item.GetItemInfo then
        local ok, n, _, _, _, minLevel = pcall(C_Item.GetItemInfo, id)
        if ok then name, level = n, minLevel end
    elseif GetItemInfo then
        local n, _, _, _, minLevel = GetItemInfo(id)
        name, level = n, minLevel
    end
    if not name and C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(id) end
    return name, level or 0
end

local function ItemCountOf(id)
    local n = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id)) or (GetItemCount and GetItemCount(id)) or 0
    return safe(n) or 0
end

-- Best item in your bags for one kind: { id, name, icon, count } or nil
local function BestPotion(kind)
    if not (C_Container and C_Container.GetContainerNumSlots) then return nil end
    local best, bestScore
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and safe(info.itemID)
            if id then
                local name, level = ItemInfo(id)
                name = safe(name)
                if name then
                    for _, r in ipairs(kind.ranks) do
                        if name:find(r[1], 1, true) and not name:find("Elixir", 1, true) then
                            local score = r[2] * 1000 + (safe(level) or 0)
                            if not best or score > bestScore then
                                best = { id = id, name = name, icon = safe(info.iconFileID) }
                                bestScore = score
                            end
                            break
                        end
                    end
                end
            end
        end
    end
    if best then best.count = ItemCountOf(best.id) end
    return best
end

local function PotionKey(kind)
    local key = GetBindingKey and GetBindingKey("CLICK " .. kind.button .. ":LeftButton")
    if not key then return nil end
    return (GetBindingText and GetBindingText(key, true)) or key
end

local function PotionCooldown(b)
    local pick = b.pick
    if not pick then b.cd:Clear() return end
    local ok = pcall(function()
        local start, duration, enabled = C_Container.GetItemCooldown(pick.id)
        enabled = safe(enabled)
        if enabled == false or enabled == 0 then b.cd:Clear() return end -- 2.10.1: on hold, not started yet
        if isSecret(start) or isSecret(duration) then probe.itemCD = false else probe.itemCD = true end
        b.cd:SetCooldown(start, duration)
    end)
    if not ok then b.cd:Clear() end
end

function UI.BuildPotions()
    if UI.potionBar or InCombatLockdown() then return end
    local bar = CreateFrame("Frame", "TendwellPotionBar", UIParent)
    bar:SetSize(70, 32)
    bar:SetMovable(true)
    bar:SetClampedToScreen(true)
    local pos = db.potionBarPos
    if pos then bar:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else bar:SetPoint("CENTER", UIParent, "CENTER", 0, -215) end
    bar.buttons = {}
    for i, kind in ipairs(POTIONS) do
        local b = CreateFrame("Button", kind.button, bar, "SecureActionButtonTemplate")
        b:SetSize(32, 32)
        -- Fire once: on key press if the game is set to cast on key down, else on release
        local down = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
        b:RegisterForClicks(down and "AnyDown" or "AnyUp")
        b:RegisterForDrag("LeftButton")
        local edge = b:CreateTexture(nil, "BACKGROUND")
        edge:SetColorTexture(0, 0, 0, 1)
        edge:SetPoint("TOPLEFT", -2, 2)
        edge:SetPoint("BOTTOMRIGHT", 2, -2)
        local gold = b:CreateTexture(nil, "BORDER")
        gold:SetColorTexture(i == 1 and 0.35 or 0.9, i == 1 and 0.6 or 0.25, i == 1 and 1 or 0.25, 1)
        gold:SetPoint("TOPLEFT", -1, 1)
        gold:SetPoint("BOTTOMRIGHT", 1, -1)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
        b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
        b.cd:SetAllPoints()
        b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        b.count:SetPoint("BOTTOMRIGHT", -1, 2)
        b.hotkey = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
        b.hotkey:SetPoint("TOPRIGHT", -1, -2)
        b.kind = kind
        b:SetScript("OnDragStart", function() if IsShiftKeyDown() and not InCombatLockdown() then bar:StartMoving() end end)
        b:SetScript("OnDragStop", function()
            bar:StopMovingOrSizing()
            local p1, _, p2, x, y = bar:GetPoint()
            db.potionBarPos = { p1, p2, x, y }
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            if self.pick then
                pcall(GameTooltip.SetItemByID, GameTooltip, self.pick.id)
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Your best " .. kind.label:lower() .. " item right now", 0.4, 1, 0.5)
            else
                GameTooltip:AddLine(kind.label .. " potion", 1, 1, 1)
                GameTooltip:AddLine("None in your bags", 1, 0.3, 0.3)
            end
            local key = PotionKey(kind)
            GameTooltip:AddLine(key and ("Click, or press " .. key) or "Click it, or give it a key: Options > Keybindings > Tendwell", 0.6, 0.6, 0.6, true)
            GameTooltip:AddLine("Shift-drag to move", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        bar.buttons[i] = b
    end
    bar:Hide()
    UI.potionBar = bar
end

-- Out of combat: pick the item for each button and lay the bar out
function UI.UpdatePotions()
    local bar = UI.potionBar
    if not bar then return end
    local cls = MyClass()
    local shownCount = 0
    for _, b in ipairs(bar.buttons) do
        local kind = b.kind
        local wanted = not (kind.noMana and kind.noMana[cls])
        local pick = wanted and BestPotion(kind) or nil
        UI.potionPick[kind.id] = pick
        if not InCombatLockdown() then
            b.pick = pick
            if pick then
                b:SetAttribute("type", "item")
                b:SetAttribute("item", pick.name)
            else
                b:SetAttribute("type", nil)
                b:SetAttribute("item", nil)
            end
            b:ClearAllPoints()
            if wanted then
                b:SetPoint("LEFT", bar, "LEFT", shownCount * 38, 0)
                shownCount = shownCount + 1
                b:Show()
            else
                b:Hide()
            end
        end
        b.icon:SetTexture((pick and pick.icon) or kind.fallback)
        b.icon:SetDesaturated(pick == nil)
        b.count:SetText(pick and pick.count > 1 and pick.count or "")
        b.hotkey:SetText(PotionKey(kind) or "")
        PotionCooldown(b)
    end
    if not InCombatLockdown() then
        bar:SetWidth(math.max(32, shownCount * 38 - 6))
        bar:SetShown(db.potionButtons and shownCount > 0)
    end
end

function UI.UpdatePotionCooldowns()
    local bar = UI.potionBar
    if not bar then return end
    for _, b in ipairs(bar.buttons) do
        PotionCooldown(b)
        if b.pick then
            local n = ItemCountOf(b.pick.id)
            b.count:SetText(n > 1 and n or "")
            b.icon:SetDesaturated(n == 0)
        end
    end
end

---------------------------------------------------------------------------
-- Class helpers (2.6): druid, priest and paladin extras, after the best
-- class add-ons (PallyPower, druid mana bars, priest suites). Rebuilt around
-- what WoW Forever lets add-ons see in a fight: numbers the game judges for
-- us (curves), timers we start ourselves, and secure buttons set up before
-- the pull.
---------------------------------------------------------------------------
local CH = { fw = {}, blessFrom = {}, blessNotice = {}, warned = {} }
UI.CH = CH

local BEAR_FORMS = { [5] = true, [8] = true } -- Bear, Dire Bear
local CAT_FORM = 1

local function SpellIDOf(name)
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, name)
        if ok and info then return safe(info.spellID) end
    end
end

local function Form() return GetShapeshiftFormID and safe(GetShapeshiftFormID()) end

-- true / false, or nil when the game won't say right now
local function InBear()
    local f = Form()
    if f ~= nil then return BEAR_FORMS[f] == true end
    local pt = safe(UnitPowerType("player"))
    if pt ~= nil then return pt == 1 end
    return nil
end

local function ShiftedOffMana()
    local pt = safe(UnitPowerType("player"))
    if pt ~= nil then return pt ~= 0 end
    local f = Form()
    if f ~= nil then return f == CAT_FORM or BEAR_FORMS[f] == true end
    return nil
end

-- A curve that shows ABOVE a level (rage cap). ThresholdCurve shows below one.
local function AboveCurve(kind, pct)
    local key = "above:" .. kind
    local c = curves[key]
    if c and c.pct == pct then return c.curve end
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
    local ok, curve = pcall(function()
        local cv = C_CurveUtil.CreateColorCurve()
        if cv.SetType and Enum and Enum.LuaCurveType then cv:SetType(Enum.LuaCurveType.Step) end
        cv:AddPoint(0, CreateColor(1, 1, 1, 0))
        cv:AddPoint(pct / 100, CreateColor(1, 1, 1, 1))
        cv:AddPoint(1, CreateColor(1, 1, 1, 1))
        return cv
    end)
    if not ok then return nil end
    curves[key] = { pct = pct, curve = curve }
    return curve
end

-- Paint a texture with the color the game picked from a curve; hide it if it can't
local function Paint(tex, fn)
    local ok = pcall(function() tex:SetVertexColor(fn():GetRGBA()) end)
    if not ok then tex:SetVertexColor(1, 1, 1, 0) end
    return ok
end

local function Warn(key, msg, r, g, b, sound, gap)
    local now = GetTime()
    if CH.warned[key] and now - CH.warned[key] < (gap or 60) then return end
    CH.warned[key] = now
    ScreenText(msg, r or 1, g or 0.6, b or 0.2)
    if db.chat then Print(msg) end
    Ping(sound or "buff")
end

---------------------------------------------------------------------------
-- Druid: your mana while in Bear or Cat Form, under Blizzard's power bar
---------------------------------------------------------------------------
function CH.BuildDruidMana()
    if CH.manaBar or MyClass() ~= "DRUID" or not PlayerFrame then return end
    local c = PlayerFrame.PlayerFrameContent
    local mb = (c and c.PlayerFrameContentMain and c.PlayerFrameContentMain.ManaBarArea
        and c.PlayerFrameContentMain.ManaBarArea.ManaBar) or _G.PlayerFrameManaBar
    local bar = CreateFrame("StatusBar", nil, PlayerFrame)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0, 0.45, 1)
    bar:SetHeight(9)
    if mb then
        bar:SetPoint("TOPLEFT", mb, "BOTTOMLEFT", 0, -5)
        bar:SetPoint("TOPRIGHT", mb, "BOTTOMRIGHT", 0, -5)
    else
        bar:SetPoint("TOPLEFT", PlayerFrame, "BOTTOMLEFT", 100, 16)
        bar:SetWidth(120)
    end
    bar:SetFrameLevel(PlayerFrame:GetFrameLevel() + 7)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0, 0, 0, 0.65)
    bg:SetPoint("TOPLEFT", -1, 1)
    bg:SetPoint("BOTTOMRIGHT", 1, -1)
    bar.text = bar:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    bar.text:SetPoint("CENTER", 0, 0)
    bar:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Your mana", 0.4, 0.7, 1)
        GameTooltip:AddLine("Shown while you're in Bear or Cat Form, so you know if you can shift out and heal.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    bar:SetScript("OnLeave", GameTooltip_Hide)
    bar:Hide()
    CH.manaBar = bar
end

function CH.UpdateDruidMana()
    local bar = CH.manaBar
    if not bar then return end
    local want = db.druidMana and ShiftedOffMana()
    if want == nil then want = bar:IsShown() end -- the game won't say right now: keep what we had
    local alt = _G.AlternatePowerBar
    if want and alt and alt.IsShown and alt:IsShown() then want = false end -- the game already shows it
    if not want then bar:Hide() return end
    pcall(function()
        bar:SetMinMaxValues(0, UnitPowerMax("player", 0))
        bar:SetValue(UnitPower("player", 0))
    end)
    local ok = pcall(function() bar.text:SetFormattedText("%d / %d", UnitPower("player", 0), UnitPowerMax("player", 0)) end)
    if not ok then pcall(function() bar.text:SetText(UnitPower("player", 0)) end) end
    bar:Show()
end

---------------------------------------------------------------------------
-- The class bar: a row of lights and buttons next to the potion buttons.
-- Lights only brighten or dim, so they keep working in combat. Buttons are
-- secure: their target is chosen before the pull and they work in combat.
---------------------------------------------------------------------------
local function Edge(f, r, g, b)
    local edge = f:CreateTexture(nil, "BACKGROUND")
    edge:SetColorTexture(0, 0, 0, 1)
    edge:SetPoint("TOPLEFT", -2, 2)
    edge:SetPoint("BOTTOMRIGHT", 2, -2)
    local rim = f:CreateTexture(nil, "BORDER")
    rim:SetColorTexture(r, g, b, 1)
    rim:SetPoint("TOPLEFT", -1, 1)
    rim:SetPoint("BOTTOMRIGHT", 1, -1)
    -- 2.7.15: dark inside the rim, so a dimmed or missing icon reads dark, not as a green block
    local fill = f:CreateTexture(nil, "BORDER", nil, 1)
    fill:SetColorTexture(0.05, 0.05, 0.05, 1)
    fill:SetAllPoints()
    return rim
end

local function Glow(f)
    local g = f:CreateTexture(nil, "OVERLAY")
    g:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    g:SetBlendMode("ADD")
    g:SetPoint("CENTER")
    g:SetSize(62, 62)
    g:SetVertexColor(1, 1, 1, 0)
    return g
end

local function StartDrag(bar)
    if IsShiftKeyDown() and not InCombatLockdown() then bar:StartMoving(); bar.twMoving = true end
end
local function StopDrag(bar)
    -- only after a real drag, and never in a fight (the game blocks that)
    if not bar.twMoving or InCombatLockdown() then return end
    bar.twMoving = nil
    bar:StopMovingOrSizing()
    local p1, _, p2, x, y = bar:GetPoint()
    db.classBarPos = { p1, p2, x, y }
end

local function AddLight(bar, id, spell, title, body, setting)
    local f = CreateFrame("Frame", nil, bar)
    f:SetSize(32, 32)
    Edge(f, 0.35, 0.35, 0.35)
    local icon = SpellIcon(spell)
    f.dim = f:CreateTexture(nil, "ARTWORK")
    f.dim:SetAllPoints()
    f.dim:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.dim:SetTexture(icon)
    f.dim:SetDesaturated(true)
    f.dim:SetAlpha(0.35)
    f.lit = f:CreateTexture(nil, "ARTWORK", nil, 2)
    f.lit:SetAllPoints()
    f.lit:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.lit:SetTexture(icon)
    f.lit:SetVertexColor(1, 1, 1, 0)
    f.glow = Glow(f)
    f.queued = f:CreateTexture(nil, "OVERLAY", nil, 3)
    f.queued:SetColorTexture(1, 0.82, 0, 0.9)
    f.queued:SetPoint("BOTTOMLEFT", 1, 1)
    f.queued:SetPoint("BOTTOMRIGHT", -1, 1)
    f.queued:SetHeight(4)
    f.queued:Hide()
    f.id, f.spell, f.setting = id, spell, setting
    f:EnableMouse(true)
    f:SetScript("OnMouseDown", function() StartDrag(bar) end)
    f:SetScript("OnMouseUp", function() StopDrag(bar) end)
    f:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 1, 1)
        GameTooltip:AddLine(body, nil, nil, nil, true)
        GameTooltip:AddLine("Shift-drag to move", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
    bar.slots[#bar.slots + 1] = f
    CH[id] = f
    return f
end

-- 2.11.10: click a bear light to use the ability. An invisible spell button lies over the
-- light. The game shows it only in Bear Form, in a fight too. Right-click opens the coach.
function CH.MakeLightClickable(bar, f, name, title, body)
    local b = CreateFrame("Button", name, bar, "SecureActionButtonTemplate")
    b:SetAllPoints(f)
    b:SetFrameLevel(f:GetFrameLevel() + 5)
    local down = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
    b:RegisterForClicks(down and "LeftButtonDown" or "LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetAttribute("type1", "spell")
    b:SetAttribute("spell1", f.spell)
    b:SetAttribute("shift-type1", "none")   -- Shift is for dragging the row
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    b:SetScript("OnDragStart", function() StartDrag(bar) end)
    b:SetScript("OnDragStop", function() StopDrag(bar) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 1, 1)
        GameTooltip:AddLine(body, nil, nil, nil, true)
        GameTooltip:AddLine("Click to use " .. f.spell, 0.4, 1, 0.5)
        GameTooltip:AddLine("Right-click for the bear coach. Shift-drag to move.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("PostClick", function(_, mouse)
        if mouse == "RightButton" and TendwellBear and TendwellBear.Show then TendwellBear.Show() end
    end)
    b:Hide()
    f.clicker = b
end

-- Follows the light: there when the light is on the bar, and only in Bear Form
function CH.SyncClicker(s, on)
    local b = s.clicker
    if not b or s.clickerOn == on then return end
    s.clickerOn = on
    if on then RegisterStateDriver(b, "visibility", "[bonusbar:3] show; [form:1] show; hide")
    else UnregisterStateDriver(b, "visibility"); b:Hide() end
end

local function AddButton(bar, id, name, spell, title, setting)
    local b = CreateFrame("Button", name, bar, "SecureActionButtonTemplate")
    b:SetSize(32, 32)
    local down = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
    b:RegisterForClicks(down and "AnyDown" or "AnyUp")
    b:RegisterForDrag("LeftButton")
    Edge(b, 0.2, 0.8, 0.45)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.icon:SetTexture(SpellIcon(spell))
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints()
    b.glow = Glow(b)
    b.hotkey = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
    b.hotkey:SetPoint("TOPRIGHT", -1, -2)
    b.who = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.who:SetPoint("TOP", b, "BOTTOM", 0, -3)
    b.id, b.spell, b.setting, b.isButton = id, spell, setting, true
    b:SetAttribute("type", "spell")
    b:SetAttribute("spell", spell)
    b:SetScript("OnDragStart", function() StartDrag(bar) end)
    b:SetScript("OnDragStop", function() StopDrag(bar) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 1, 1)
        if not self.racial then GameTooltip:AddLine("on " .. (self.whoName or "you"), 0.8, 0.8, 0.8) end
        if self.note then GameTooltip:AddLine(self.note, 0.4, 1, 0.5, true) end
        local key = GetBindingKey and GetBindingKey("CLICK " .. name .. ":LeftButton")
        GameTooltip:AddLine(key and ("Click, or press " .. ((GetBindingText and GetBindingText(key, true)) or key))
            or "Click it, or give it a key: Options > Keybindings > Tendwell", 0.6, 0.6, 0.6, true)
        GameTooltip:AddLine(self.racial and "Shift-drag to move." or "The target is picked before each fight. Shift-drag to move.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("PostClick", function(self) CH.lastButtonCast = { spell = spell, who = self.whoName, t = GetTime() } end)
    bar.slots[#bar.slots + 1] = b
    CH[id] = b
    return b
end

function CH.BuildBar()
    if CH.bar or InCombatLockdown() then return end
    local cls = MyClass()
    local bar = CreateFrame("Frame", "TendwellClassBar", UIParent)
    bar:SetSize(32, 32)
    bar:SetMovable(true)
    bar:SetClampedToScreen(true)
    local pos = db.classBarPos
    if pos then bar:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else bar:SetPoint("CENTER", UIParent, "CENTER", 0, -262) end
    bar.slots = {}
    if cls == "DRUID" then
        AddButton(bar, "innervate", "TendwellInnervateButton", "Innervate", "Innervate", "innervate")
        AddLight(bar, "cc", "Omen of Clarity", "Clearcasting",
            "Lights up while your next spell or ability is free. Spend it on something expensive.", "clearcast")
        AddLight(bar, "maul", "Maul", "Rage and Maul",
            "Lights up when your rage is high, so spend it. A gold line along the bottom means Maul is queued for your next swing. Bear Form only.", "rageCap")
        AddLight(bar, "fr", "Frenzied Regeneration", "Frenzied Regeneration",
            "Lights up when your health is low in Bear Form: time for Frenzied Regeneration.", "frPrompt")
        AddLight(bar, "lac", "Lacerate", "Lacerate",
            "The number is how many Lacerates you've put on your target. Lit until it's at 5, and glowing when it's about to fall off. With two or more enemies, Swipe once and it lights for each one you haven't Lacerated yet, and the number shows how many you've done, like 2/4. When it goes dark, Tab to the next one or keep Swiping.", "bearCoach")
        AddLight(bar, "roar", "Demoralizing Roar", "Demoralizing Roar",
            "Counts down your Demoralizing Roar and lights up when it's time to use it again.", "bearCoach")
        for _, l in ipairs({
            { "maul", "TendwellMaulClick", "Maul", "Lights up when your rage is high, so spend it. A gold line along the bottom means Maul is queued for your next swing." },
            { "fr", "TendwellFrenziedClick", "Frenzied Regeneration", "Lights up when your health is low." },
            { "lac", "TendwellLacerateClick", "Lacerate", "The number is how many you've put on your target. It glows when they're about to fall off. With a group it's how many enemies have had one, like 2/4." },
            { "roar", "TendwellRoarClick", "Demoralizing Roar", "Counts down, and lights up when it's time to use it again." },
        }) do try(CH.MakeLightClickable, bar, CH[l[1]], l[2], l[3], l[4]) end
    elseif cls == "PRIEST" then
        AddButton(bar, "fearward", "TendwellFearWardButton", "Fear Ward", "Fear Ward", "fearWardButton")
    elseif cls == "WARLOCK" then
        CH.BuildWarlock(bar)
    end
    for _, p in ipairs(TendwellDamage and TendwellDamage.PLAN and TendwellDamage.PLAN[cls] or {}) do
        local s = AddLight(bar, "dmg" .. p[1], p[2], p[6] or p[2],
            "Lights up in a fight when yours is gone or about to be. Click for the damage coach." .. (p[5] and "" or " It's counted from your own casts, so one that misses still counts."), "damageCoach")
        s.knows = function() for _, n in ipairs(p[3]) do if KnowsSpell(n) then return true end end return false end
    end
    CH.BuildRacials(bar)
    bar:Hide()
    CH.bar = bar
    CH.Layout()
end

-- Out of combat: which slots show, in order, and where the buttons point
function CH.Layout()
    local bar = CH.bar
    if not bar or InCombatLockdown() then return end
    local x = 0
    for _, s in ipairs(bar.slots) do
        local on = db[s.setting] and ((s.knows and s.knows()) or (not s.knows and KnowsSpell(s.spell)))
        if on then
            s:ClearAllPoints()
            s:SetPoint("LEFT", bar, "LEFT", x, 0)
            x = x + 38
            s:Show()
        else
            s:Hide()
        end
        try(CH.SyncClicker, s, on and true or false)
    end
    bar:SetWidth(math.max(32, x - 6))
    bar:SetShown(x > 0)
    CH.AimButtons()
end

local function ManaUser(unit)
    local pt = safe(UnitPowerType(unit))
    return pt == nil or pt == 0
end

local function ManaPct(unit)
    local max, cur = safe(UnitPowerMax(unit, 0)), safe(UnitPower(unit, 0))
    if max and cur and max > 0 then return cur / max end
end

-- Innervate: your healer; if you are the healer (or there is none), whoever
-- with mana is lowest; solo, you.
function CH.InnervateTarget()
    if not InGroup() then return "player" end
    for _, u in ipairs(GroupUnits()) do
        if not UnitIsUnit(u, "player") and IsHealer(u) and ManaUser(u) and not UnitIsDeadOrGhost(u) then return u end
    end
    local best, low = "player", ManaPct("player") or 1
    for _, u in ipairs(GroupUnits()) do
        if ManaUser(u) and not UnitIsDeadOrGhost(u) and UnitIsConnected(u) then
            local p = ManaPct(u)
            if p and p < low then best, low = u, p end
        end
    end
    return best
end

-- Fear Ward: the tank (you, if you are the tank or solo)
function CH.FearWardTarget()
    for _, u in ipairs(GroupUnits()) do
        if IsTank(u) and not UnitIsDeadOrGhost(u) then return u end
    end
    return "player"
end

local function Aim(b, unit)
    if not b or InCombatLockdown() then return end
    b:SetAttribute("unit", unit)
    b.unit = unit
    b.whoName = UnitIsUnit(unit, "player") and "you" or (safe(UnitName(unit)) or unit)
    b.who:SetText(UnitIsUnit(unit, "player") and "you" or b.whoName)
    local key = GetBindingKey and GetBindingKey("CLICK " .. b:GetName() .. ":LeftButton")
    b.hotkey:SetText(key and ((GetBindingText and GetBindingText(key, true)) or key) or "")
end

function CH.AimButtons()
    if InCombatLockdown() then return end
    if CH.innervate and CH.innervate:IsShown() then
        Aim(CH.innervate, CH.InnervateTarget())
        CH.innervate.note = "Glows when their mana drops below " .. db.innervateManaPct .. "%."
    end
    if CH.soulstone and CH.soulstone:IsShown() then CH.AimSoulstone() end
    if CH.fearward and CH.fearward:IsShown() then
        Aim(CH.fearward, CH.FearWardTarget())
        CH.fearward.note = "Glows when your Fear Ward on them is gone, and warns 10 seconds before it runs out."
    end
end

local function SpellCooldown(b)
    if not b or not b:IsShown() then return end
    local ok = pcall(function()
        local info = C_Spell.GetSpellCooldown(b.spell)
        -- 2.10.1: while Shadowmeld (or any spell like it) is still active, its cooldown is on hold
        -- and the game gives the start time as "now" on every look, so the clock restarted over and
        -- over (10, 9.5, 10...). No clock until the cooldown really starts.
        b.cdHeld = safe(info.isEnabled) == false
        if b.cdHeld then b.cd:Clear() return end
        b.cd:SetCooldown(info.startTime, info.duration)
    end)
    if not ok then b.cd:Clear() end
end

---------------------------------------------------------------------------
-- Fear Ward timers. Out of combat we read the real time left; in a fight we
-- count down from your cast. A fear that eats the ward early can't be seen
-- in combat, so the warning can come late in that case.
---------------------------------------------------------------------------
function CH.ReadFearWards()
    if InCombatLockdown() or MyClass() ~= "PRIEST" then return end
    local seen = {}
    for _, u in ipairs(GroupUnits()) do
        local name = safe(UnitName(u))
        if name then
            local aura = FindAuraByName(u, "Fear Ward", "HELPFUL|PLAYER")
            if aura then
                local exp, dur = safe(aura.expirationTime), safe(aura.duration)
                if dur and dur > 0 then CH.fwDur = dur end
                if exp and exp > 0 then CH.fw[name] = { exp = exp } seen[name] = true end
            end
        end
    end
    for name in pairs(CH.fw) do if not seen[name] then CH.fw[name] = nil end end
end

function CH.OnSent(target)
    target = safe(target)
    if target and target ~= "" then CH.sentTarget = target end
end

function CH.OnCast(spellID)
    if MyClass() ~= "PRIEST" then return end
    local fwID = CH.fwID or SpellIDOf("Fear Ward")
    CH.fwID = fwID
    local id = safe(spellID)
    local isFW = (id and fwID and id == fwID)
    local fromButton = CH.lastButtonCast and CH.lastButtonCast.spell == "Fear Ward" and GetTime() - CH.lastButtonCast.t < 1.5
    if id == nil and fromButton then isFW = true end
    if not isFW then return end
    local who = (fromButton and CH.lastButtonCast.who) or CH.sentTarget or "your target"
    if who == "you" then who = safe(UnitName("player")) or "you" end
    CH.fw[who] = { exp = GetTime() + (CH.fwDur or 180) }
end

function CH.CheckFearWards()
    if not db.fearWardWarn or MyClass() ~= "PRIEST" or not InCombatLockdown() then return end
    local now = GetTime()
    for name, w in pairs(CH.fw) do
        local left = w.exp - now
        if left <= 10 and left > 0 and not w.warned10 then
            w.warned10 = true
            Warn("fw10" .. name, "Fear Ward on " .. name .. " runs out in 10 seconds", 1, 0.82, 0.2, "buff", 5)
        elseif left <= 0 and not w.warnedGone then
            w.warnedGone = true
            Warn("fw0" .. name, "Fear Ward on " .. name .. " is gone", 1, 0.5, 0.2, "buff", 5)
        end
    end
end

local function FearWardMissing(unit)
    if not unit or not UnitExists(unit) then return false end
    if not InCombatLockdown() then
        return FindAuraByName(unit, "Fear Ward", "HELPFUL") == nil
    end
    local name = safe(UnitName(unit))
    local w = name and CH.fw[name]
    return not w or w.exp <= GetTime()
end

---------------------------------------------------------------------------
-- Priest: Weakened Soul on each portrait, drawn by the game with its
-- countdown, so you can see who can't take another Power Word: Shield yet.
-- Works in combat. (Only debuffs YOU put on friends show, which for a
-- priest is Weakened Soul.)
---------------------------------------------------------------------------
local function BuildNativeSoul(ov, unit)
    local frame, portrait = ov.frame, ov.portrait
    local size = 14
    local c = NativeContainer(frame, frame:GetFrameLevel() + 9)
    c:SetPoint("TOPLEFT", portrait, "TOPLEFT", -4, 4)
    c:SetSize(size, size)
    c:SetUnit(unit)
    c:AddAuraGroup("twsoul", "HARMFUL|PLAYER", {
        maxFrameCount = 1,
        layout = { elementWidth = size, elementHeight = size, elementSpacing = 0, lineSpacing = 0,
                   groupSpacing = 0, elementSpacingX = 0, elementSpacingY = 0, gapX = 0 },
        initializeFrame = function(btn)
            btn:SetSize(size, size)
            if btn.SetMouseClickEnabled then btn:SetMouseClickEnabled(false) end
            if btn.SetMouseMotionEnabled then btn:SetMouseMotionEnabled(false) end
            if not btn.twIcon then
                local bg = btn:CreateTexture(nil, "BACKGROUND")
                bg:SetColorTexture(0.6, 0.1, 0.1, 1)
                bg:SetPoint("TOPLEFT", -1, 1)
                bg:SetPoint("BOTTOMRIGHT", 1, -1)
                local icon = btn:CreateTexture(nil, "ARTWORK")
                icon:SetAllPoints(btn)
                icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                btn.twIcon = icon
                if btn.SetIcon then btn:SetIcon(icon) end
                if btn.SetDurationCooldown then
                    local cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
                    cd:SetAllPoints(btn)
                    cd:SetReverse(true)
                    cd:SetDrawEdge(false)
                    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
                    btn:SetDurationCooldown(cd)
                end
            end
        end,
    })
    c:SetEnabled(true)
    return c
end

function CH.SyncNative(ov, unit)
    if MyClass() ~= "PRIEST" or not ov.portrait or ov.frame == TargetFrame or ov.frame == FocusFrame then return end
    if ov.nativeSoul == nil then
        local ok, c = pcall(BuildNativeSoul, ov, unit)
        ov.nativeSoul = ok and c or false
        if not ok and db.debug then Print("Weakened Soul icons failed: " .. tostring(c)) end
    end
    local c = ov.nativeSoul
    if not c then return end
    if ov.soulUnit ~= unit then pcall(c.SetUnit, c, unit); ov.soulUnit = unit end
    ShowNative(c, db.weakenedSoul and UnitExists(unit))
end


do -- 2.7 damage helpers (own block: the file is near Lua's limit of 200 top-level names)
---------------------------------------------------------------------------
-- Your debuffs on your target (every class). The game draws only the DoTs,
-- curses and stings YOU put on your target, with the real time left, in
-- combat too (Tendwell never reads them, so these are exact, not guesses).
-- A second strip can follow your focus for keeping two mobs dotted.
---------------------------------------------------------------------------
local STRIP_SIZE = 30

local function BuildStrip(name, unit, label, defaultY, posKey)
    local LABEL_W = 44
    local f = CreateFrame("Frame", name, UIParent)
    -- The label sits INSIDE the frame now, so grabbing the word "target" works too
    f:SetSize(LABEL_W + STRIP_SIZE * 8 + 40, STRIP_SIZE)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    local pos = db[posKey]
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else f:SetPoint("CENTER", UIParent, "CENTER", 0, defaultY) end

    -- Shown only while "Move the rows" is on: a box and a name so you can see what you're dragging
    f.moveBg = f:CreateTexture(nil, "BACKGROUND")
    f.moveBg:SetAllPoints(f)
    f.moveBg:SetColorTexture(0.1, 0.45, 0.9, 0.35)
    f.moveBg:Hide()
    f.moveText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.moveText:SetPoint("LEFT", f, "LEFT", LABEL_W + 6, 0)
    f.moveText:SetText("Your debuffs on your " .. label .. " - drag me")
    f.moveText:Hide()

    local function CanMove(self)
        -- The game-drawn icons may make this row protected; those can't move in a fight
        if InCombatLockdown() and self:IsProtected() then return false, "combat" end
        if CH.stripMove or IsShiftKeyDown() then return true end
        return false, "shift"
    end
    f:SetScript("OnDragStart", function(self)
        local ok, why = CanMove(self)
        if db.debug then
            Print(("debuff row drag: shift=%s combat=%s protected=%s moveMode=%s -> %s"):format(
                tostring(IsShiftKeyDown()), tostring(InCombatLockdown()), tostring(self:IsProtected()),
                tostring(CH.stripMove and true or false), ok and "moving" or why))
        end
        if ok then
            self.moving = true
            self:StartMoving()
        elseif why == "combat" then
            Print("the debuff row can't move during a fight. Move it after, or use Move the rows on the Class extras page.")
        end
    end)
    f:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        self.moving = nil
        self:StopMovingOrSizing()
        local p1, _, p2, x, y = self:GetPoint()
        db[posKey] = { p1, p2, x, y }
    end)
    f:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Your debuffs on your " .. label, 1, 1, 1)
        GameTooltip:AddLine("Only the DoTs and curses you put on them, with the time left. Drawn by the game, so it works in combat.", nil, nil, nil, true)
        if GetCVarBool and not GetCVarBool("countdownForCooldowns") then
            GameTooltip:AddLine("Want seconds on them? Turn on Options > Action Bars > Show Numbers for Cooldowns.", 0.4, 1, 0.5, true)
        end
        GameTooltip:AddLine(CH.stripMove and "Drag to move" or "Hold Shift and drag to move (out of a fight)", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
    f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.label:SetPoint("RIGHT", f, "LEFT", LABEL_W - 4, 0)
    f.label:SetText(label)
    f.label:SetAlpha(0.7)
    local c = NativeContainer(f, f:GetFrameLevel() + 2)
    c:SetPoint("LEFT", f, "LEFT", LABEL_W, 0)
    c:SetSize(STRIP_SIZE * 8 + 28, STRIP_SIZE)
    c:SetUnit(unit)
    c:AddAuraGroup("twdots", "HARMFUL|PLAYER", {
        maxFrameCount = 8,
        layout = { elementWidth = STRIP_SIZE, elementHeight = STRIP_SIZE, elementSpacing = 4, lineSpacing = 0,
                   groupSpacing = 0, elementSpacingX = 4, elementSpacingY = 0, gapX = 4 },
        initializeFrame = function(btn)
            btn:SetSize(STRIP_SIZE, STRIP_SIZE)
            if btn.SetMouseClickEnabled then btn:SetMouseClickEnabled(false) end
            if btn.SetMouseMotionEnabled then btn:SetMouseMotionEnabled(false) end
            if not btn.twIcon then
                local bg = btn:CreateTexture(nil, "BACKGROUND")
                bg:SetColorTexture(0, 0, 0, 0.8)
                bg:SetPoint("TOPLEFT", -1, 1)
                bg:SetPoint("BOTTOMRIGHT", 1, -1)
                local icon = btn:CreateTexture(nil, "ARTWORK")
                icon:SetAllPoints(btn)
                icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                btn.twIcon = icon
                if btn.SetIcon then btn:SetIcon(icon) end
                if btn.SetDurationCooldown then
                    local cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
                    cd:SetAllPoints(btn)
                    cd:SetReverse(true)
                    cd:SetDrawEdge(false)
                    btn:SetDurationCooldown(cd)
                end
            end
        end,
    })
    c:SetEnabled(true)
    f.container, f.unit = c, unit
    f:Hide()
    return f
end

function CH.BuildDotStrips()
    if InCombatLockdown() or not NativeSupported() then return end
    if not CH.dotTarget then
        local ok, f = pcall(BuildStrip, "TendwellDotStrip", "target", "target", -222, "dotStripPos")
        CH.dotTarget = ok and f or false
        if not ok and db.debug then Print("debuff strip failed: " .. tostring(f)) end
    end
    if not CH.dotFocusStrip then
        local ok, f = pcall(BuildStrip, "TendwellDotStripFocus", "focus", "focus", -186, "dotFocusPos")
        CH.dotFocusStrip = ok and f or false
    end
    CH.RepointStrip("target"); CH.RepointStrip("focus")
end

-- Target or focus changed: point the strip at the new one (the game redraws it).
function CH.RepointStrip(unit)
    local f = (unit == "target" and CH.dotTarget) or (unit == "focus" and CH.dotFocusStrip) or nil
    if not f then return end
    if CH.stripMove then
        if not f:IsShown() then f:Show() end
        return
    end
    local want = (unit == "target" and db.dotStrip) or (unit == "focus" and db.dotFocus)
    local hostile = UnitExists(unit) and UnitCanAttack("player", unit)
    if want and hostile then
        pcall(f.container.SetUnit, f.container, unit)
        if not f:IsShown() then f:Show() end
        ShowNative(f.container, true)
        if f.container.UpdateAllAuras then pcall(f.container.UpdateAllAuras, f.container) end
    elseif f:IsShown() then
        f:Hide()
    end
end

-- "Move the rows" button: shows both rows as blue boxes you can drag with no
-- Shift and no mob targeted. Press again (or start a fight) to lock them.
function CH.SetStripMove(on)
    if on and InCombatLockdown() then
        Print("finish the fight first, then press Move the rows.")
        return false
    end
    if on then CH.BuildDotStrips() end
    CH.stripMove = on and true or nil
    for _, f in ipairs({ CH.dotTarget, CH.dotFocusStrip }) do
        if f then
            f.moveBg:SetShown(on)
            f.moveText:SetShown(on)
            if on then f:Show() end
        end
    end
    if not (CH.dotTarget or CH.dotFocusStrip) then
        Print("the debuff rows aren't available in this game version.")
        CH.stripMove = nil
        return false
    end
    if not on then CH.RepointStrip("target"); CH.RepointStrip("focus") end
    if CH.onStripMove then pcall(CH.onStripMove, CH.stripMove) end
    return CH.stripMove
end

function CH.ResetStripPos()
    db.dotStripPos, db.dotFocusPos = nil, nil
    if CH.dotTarget then CH.dotTarget:ClearAllPoints(); CH.dotTarget:SetPoint("CENTER", UIParent, "CENTER", 0, -222) end
    if CH.dotFocusStrip then CH.dotFocusStrip:ClearAllPoints(); CH.dotFocusStrip:SetPoint("CENTER", UIParent, "CENTER", 0, -186) end
end

---------------------------------------------------------------------------
-- Warlock: Soulstone and Healthstone buttons, Life Tap and Nightfall lights,
-- and a nudge when no demon is out.
---------------------------------------------------------------------------
local SOULSTONES = { "Major Soulstone", "Greater Soulstone", "Soulstone", "Lesser Soulstone", "Minor Soulstone" }
local HEALTHSTONES = { "Major Healthstone", "Greater Healthstone", "Healthstone", "Lesser Healthstone", "Minor Healthstone" }
local SHARD = 6265

local function Count(nameOrId)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not fn then return 0 end
    local ok, n = pcall(fn, nameOrId)
    return (ok and safe(n)) or 0
end

local function BestInBags(list)
    for _, name in ipairs(list) do if Count(name) > 0 then return name end end
end

local function KnowsAny(...)
    for i = 1, select("#", ...) do if KnowsSpell((select(i, ...))) then return true end end
    return false
end

-- The name this client knows a spell by, ranks and all ("Create Healthstone (Minor)" at low level).
local function KnownName(...)
    for i = 1, select("#", ...) do
        local n = select(i, ...)
        if KnowsSpell(n) then return n end
    end
end
local HS_SPELLS = { "Create Healthstone (Major)", "Create Healthstone (Greater)", "Create Healthstone",
    "Create Healthstone (Lesser)", "Create Healthstone (Minor)" }
local SS_SPELLS = { "Create Soulstone (Major)", "Create Soulstone (Greater)", "Create Soulstone",
    "Create Soulstone (Lesser)", "Create Soulstone (Minor)" }


---------------------------------------------------------------------------
-- Racial abilities as buttons on the class bar (any class): only the ones
-- your character actually has show up.
---------------------------------------------------------------------------
-- WoW Forever gave every race two active racials. Names as the game spells them,
-- with older spellings as fallbacks.
CH.RACIALS = {
    -- Alliance
    { { "Stoneform" }, "Shrug off poison, disease and bleeds, with extra armor." },
    { { "Escape Artist" }, "Breaks you free of roots and snares." },
    { { "Eureka!", "Eureka" }, "For a few seconds your direct damage spells cost less and hit harder." },
    { { "Will to Survive", "Every Man for Himself" }, "Breaks you free of effects that stop you moving or acting." },
    { { "Perception" }, "Spot stealthed enemies for a while." },
    { { "Elune's Light" }, "Night elf racial." },
    { { "Shadowmeld" }, "Slip into the shadows (out of combat, or to drop out of a fight)." },
    { { "Walk on Air" }, "Skyborne racial." },
    { { "Read Ley Line" }, "High Order Skyborne racial." },
    -- Horde
    { { "Blood Fury" }, "More attack and spell power for a short time." },
    { { "Shatter Curse" }, "Orc racial." },
    { { "War Stomp" }, "Stuns enemies around you." },
    { { "Cultivation" }, "Tauren racial." },
    { { "Berserking" }, "Faster attacks and casting for a short time." },
    { { "Rapid Regeneration" }, "Troll racial." },
    { { "Will of the Forsaken" }, "Breaks you free of fear, charm and sleep." },
    { { "Cannibalize" }, "Eat a nearby corpse to heal." },
    { { "Skysight" }, "Windshaper Skyborne racial." },
}
function CH.BuildRacials(bar)
    CH.racialButtons = {}
    for i, r in ipairs(CH.RACIALS) do
        local names, what = r[1], r[2]
        local b = AddButton(bar, "racial" .. i, "TendwellRacial" .. i, names[1], names[1], "racials")
        b.who:SetText("")
        b.racial = true
        b.note = what
        -- the button shows only if your character has this racial, under whichever name the game uses
        b.knows = function()
            for _, n in ipairs(names) do
                if KnowsSpell(n) then
                    if b.spell ~= n and not InCombatLockdown() then
                        b.spell = n
                        b:SetAttribute("spell", n)
                        b.icon:SetTexture(SpellIcon(n))
                    end
                    return true
                end
            end
            return false
        end
        CH.racialButtons[#CH.racialButtons + 1] = b
    end
end
function CH.FastRacials()
    for _, b in ipairs(CH.racialButtons or {}) do
        if b:IsShown() then SpellCooldown(b) end
    end
end

-- For the "Test all" checkup: what each racial's cooldown says right now
function CH.RacialReport()
    local out = {}
    for _, b in ipairs(CH.racialButtons or {}) do
        if b:IsShown() then
            local ok, info = pcall(C_Spell.GetSpellCooldown, b.spell)
            if not ok or type(info) ~= "table" then out[#out + 1] = b.spell .. ": no cooldown info"
            else
                local dur = safe(info.duration)
                out[#out + 1] = b.spell .. ": " .. (safe(info.isEnabled) == false and "on hold, clock hidden"
                    or (dur == nil and "hidden by the game") or (dur > 0 and ("counting, " .. dur .. " sec")) or "ready")
            end
        end
    end
    return #out > 0 and table.concat(out, "; ") or "no racial buttons showing"
end

-- The soulstone picture: from the item (all ranks share it), else the Create Soulstone spell you know.
local SOULSTONE_ITEM = 5232 -- Minor Soulstone
function CH.SoulstoneIcon()
    local tex
    if C_Item and C_Item.GetItemIconByID then
        local ok, t = pcall(C_Item.GetItemIconByID, SOULSTONE_ITEM)
        if ok and t then tex = t end
    end
    if not tex and GetItemIcon then
        local ok, t = pcall(GetItemIcon, SOULSTONE_ITEM)
        if ok and t then tex = t end
    end
    if not tex then
        local spell = KnownName(unpack(SS_SPELLS))
        if spell then tex = SpellIcon(spell) end
    end
    return tex or 134336 -- the soulstone orb picture
end

function CH.BuildWarlock(bar)
    local ss = AddButton(bar, "soulstone", "TendwellSoulstoneButton", "Create Soulstone", "Soulstone", "soulstoneButton")
    ss.icon:SetTexture(CH.SoulstoneIcon()) -- 2.7.15: the soulstone's real picture (5232 was its item number, which showed blank)
    ss.knows = function() return KnowsAny(unpack(SS_SPELLS)) end
    ss:SetAttribute("type", "item")
    ss:SetAttribute("spell", nil)
    local hs = AddButton(bar, "healthstone", "TendwellHealthstoneButton", "Create Healthstone", "Create Healthstone", "healthstoneButton")
    hs.knows = function() return KnowsAny(unpack(HS_SPELLS)) end
    hs.shards = hs:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    hs.shards:SetPoint("BOTTOMRIGHT", -2, 2)
    hs.who:SetText("")
    -- 2.7.11: Life Tap is a real button now (click it, or give it a key), and still lights up when your mana is low.
    local lt = AddButton(bar, "lifetap", "TendwellLifeTapButton", "Life Tap", "Life Tap", "lifeTap")
    lt.racial = true   -- no "on you" or target line in the tooltip: Life Tap is always on yourself
    lt.note = "Lights up when your mana is low. Tap if your health can spare it. Works in combat."
    lt.who:SetText("")
    lt.icon:SetDesaturated(true)
    lt.icon:SetAlpha(0.45)
    lt.lit = lt:CreateTexture(nil, "ARTWORK", nil, 2)
    lt.lit:SetAllPoints()
    lt.lit:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    lt.lit:SetTexture(SpellIcon("Life Tap"))
    lt.lit:SetVertexColor(1, 1, 1, 0)
    -- 2.7.12: Nightfall is a real button too: click it to Shadow Bolt your target; it lights up when the bolt is instant.
    local nf = AddButton(bar, "nightfall", "TendwellNightfallButton", "Shadow Bolt", "Nightfall: Shadow Bolt", "nightfall")
    nf.racial = true   -- casts on your current target, no picked target
    nf.note = "Lights up when Nightfall makes your next Shadow Bolt instant. Click to cast it on your target. Only shows once you have the Nightfall talent."
    nf.who:SetText("")
    nf.icon:SetDesaturated(true)
    nf.icon:SetAlpha(0.45)
    nf.lit = nf:CreateTexture(nil, "ARTWORK", nil, 2)
    nf.lit:SetAllPoints()
    nf.lit:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    nf.lit:SetTexture(SpellIcon("Shadow Bolt"))
    nf.lit:SetVertexColor(1, 1, 1, 0)
    -- only once you've taken the Nightfall talent (either rank)
    nf.knows = function()
        if IsPlayerSpell and (IsPlayerSpell(18094) or IsPlayerSpell(18095)) then return true end
        if C_SpellBook and C_SpellBook.IsSpellKnown then
            local ok, a = pcall(C_SpellBook.IsSpellKnown, 18094)
            local ok2, b = pcall(C_SpellBook.IsSpellKnown, 18095)
            if (ok and a) or (ok2 and b) then return true end
        end
        return false
    end
end

-- Soulstone: on your target when it's a friendly living player (2.7.17), else on your healer
-- (or you, when you're the healer or solo), using the best stone in your bags.
-- The target part is a macro condition, so it follows your target even in combat.
local function SoulstoneTargetOK()
    return UnitExists("target") and UnitIsPlayer("target") and not UnitIsUnit("target", "player")
        and UnitCanAssist("player", "target") and not UnitIsDeadOrGhost("target")
end

-- Just the label and the glow's unit; safe in combat (no secure attributes).
function CH.SoulstoneLabel()
    local b = CH.soulstone
    if not b or not b:IsShown() or not b.fallback then return end
    local u = (b.stone and SoulstoneTargetOK()) and "target" or b.fallback
    b.unit = u
    b.whoName = UnitIsUnit(u, "player") and "you" or (safe(UnitName(u)) or u)
    b.who:SetText(b.whoName)
    b.missing = FindAuraByName(u, "Soulstone Resurrection", "HELPFUL") == nil
end

function CH.AimSoulstone()
    local b = CH.soulstone
    if not b or InCombatLockdown() then return end
    local target = "player"
    if InGroup() then
        for _, u in ipairs(GroupUnits()) do
            if not UnitIsUnit(u, "player") and IsHealer(u) and not UnitIsDeadOrGhost(u) then target = u break end
        end
    end
    local stone = BestInBags(SOULSTONES)
    b.stone = stone
    b.fallback = target
    if stone then
        -- your friendly target first, else the healer (or you)
        b:SetAttribute("type", "macro")
        b:SetAttribute("macrotext", ("/use [@target,help,nodead] %s; [@%s] %s"):format(stone, target, stone))
        b:SetAttribute("item", nil); b:SetAttribute("spell", nil)
    else
        -- no stone yet: the button makes one
        b:SetAttribute("type", "spell")
        b:SetAttribute("macrotext", nil); b:SetAttribute("item", nil)
        b:SetAttribute("spell", KnownName(unpack(SS_SPELLS)) or "Create Soulstone")
    end
    b.icon:SetTexture(CH.SoulstoneIcon()) -- item pictures can load late, so set it again each time
    b.icon:SetDesaturated(not stone)
    Aim(b, target)
    CH.SoulstoneLabel()
    b.note = stone and ("Uses your " .. stone .. " on your target when it's a friendly player, otherwise on " ..
        (UnitIsUnit(target, "player") and "you" or (safe(UnitName(target)) or "your healer")) .. ". Glows when they don't have one on them.")
        or "You don't have a soulstone. Click to make one (uses a Soul Shard)."
end

function CH.SlowWarlock()
    if MyClass() ~= "WARLOCK" then return end
    local hs = CH.healthstone
    if hs then
        local spell = KnownName(unpack(HS_SPELLS))
        if spell and hs.spellName ~= spell then hs:SetAttribute("spell", spell); hs.spellName = spell end
        local stone = BestInBags(HEALTHSTONES)
        hs.none = stone == nil
        hs.note = stone and ("You have a " .. stone .. ". Use it from your bags or action bar.")
            or "You have no healthstone. Click to make one (uses a Soul Shard)."
    end
    local ss = CH.soulstone
    if ss and ss.unit and UnitExists(ss.unit) then
        CH.SoulstoneLabel()
    end
    -- no demon out (and you know how to summon one)
    if db.demonWarn and KnowsSpell("Summon Imp") and not UnitExists("pet") and not UnitIsDeadOrGhost("player")
        and not (IsMounted and IsMounted()) and not (UnitOnTaxi and UnitOnTaxi("player")) then
        CH.noPetSince = CH.noPetSince or GetTime()
        if GetTime() - CH.noPetSince > 15 then Warn("demon", "No demon out", 0.75, 0.5, 1, "buff", 300) end
    else
        CH.noPetSince = nil
    end
end

function CH.FastWarlock(testing)
    if MyClass() ~= "WARLOCK" then return end
    local hs = CH.healthstone
    if hs and hs:IsShown() then
        SpellCooldown(hs)
        hs.shards:SetText(Count(SHARD))
        hs.glow:SetVertexColor(1, 1, 1, (testing or hs.none) and 1 or 0)
    end
    local ss = CH.soulstone
    if ss and ss:IsShown() then
        ss.glow:SetVertexColor(1, 1, 1, (testing or (ss.stone and ss.missing)) and 1 or 0)
    end
    local lt = CH.lifetap
    if lt and lt:IsShown() then
        if testing then lt.lit:SetVertexColor(1, 1, 1, 1)
        else
            local curve = UnitPowerPercent and ThresholdCurve("lifetap", db.lifeTapPct, 1, 1, 1)
            if curve then Paint(lt.lit, function() return UnitPowerPercent("player", 0, false, curve) end)
            else lt.lit:SetVertexColor(1, 1, 1, 0) end
        end
        lt.glow:SetVertexColor(lt.lit:GetVertexColor())
    end
    local nf = CH.nightfall
    if nf and nf:IsShown() then
        local on = testing
        if not on and C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
            local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, 17941) -- Shadow Trance
            on = ok and type(aura) == "table"
        end
        nf.lit:SetVertexColor(1, 1, 1, on and 1 or 0)
        nf.glow:SetVertexColor(1, 1, 1, on and 0.9 or 0)
    end
end

end

---------------------------------------------------------------------------
-- Ticks
---------------------------------------------------------------------------
function CH.Fast()
    if CH.manaBar then CH.UpdateDruidMana() end
    local bar = CH.bar
    if bar and bar:IsShown() then
        local testing = CH.testUntil and GetTime() < CH.testUntil
        local bear = InBear()
        -- bear lights only in Bear Form
        for _, s in ipairs({ CH.maul, CH.fr }) do
            if s and s:IsShown() then s:SetAlpha((bear == false and not testing) and 0 or 1) end
        end
        if CH.fr and CH.fr:IsShown() then
            if testing then CH.fr.lit:SetVertexColor(1, 1, 1, 1)
            else
                local curve = UnitHealthPercent and ThresholdCurve("frhp", db.frPct, 1, 1, 1)
                if curve then Paint(CH.fr.lit, function() return UnitHealthPercent("player", false, curve) end)
                else CH.fr.lit:SetVertexColor(1, 1, 1, 0) end
            end
            CH.fr.glow:SetVertexColor(CH.fr.lit:GetVertexColor())
        end
        if CH.maul and CH.maul:IsShown() then
            if testing then CH.maul.lit:SetVertexColor(1, 1, 1, 1)
            else
                local curve = UnitPowerPercent and AboveCurve("rage", db.rageCapPct)
                if curve then Paint(CH.maul.lit, function() return UnitPowerPercent("player", 1, false, curve) end)
                else CH.maul.lit:SetVertexColor(1, 1, 1, 0) end
            end
            local id = CH.maulID or SpellIDOf("Maul")
            CH.maulID = id
            local queued
            if id and C_Spell and C_Spell.IsCurrentSpell then
                local ok, v = pcall(C_Spell.IsCurrentSpell, id)
                queued = ok and safe(v)
            elseif IsCurrentSpell then
                local ok, v = pcall(IsCurrentSpell, "Maul")
                queued = ok and safe(v)
            end
            CH.maul.queued:SetShown(queued == true or testing)
        end
        if TendwellBear and TendwellBear.Lights then TendwellBear.Lights(testing) end
        if TendwellDamage and TendwellDamage.Lights then TendwellDamage.Lights(testing) end
        if CH.cc and CH.cc:IsShown() then
            local on = testing
            if not on and C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
                local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, CH.ccID or 16870)
                on = ok and type(aura) == "table"
            end
            CH.cc.lit:SetVertexColor(1, 1, 1, on and 1 or 0)
            CH.cc.glow:SetVertexColor(1, 1, 1, on and 0.9 or 0)
        end
        local inn = CH.innervate
        if inn and inn:IsShown() then
            SpellCooldown(inn)
            local curve = UnitPowerPercent and ThresholdCurve("innerv", db.innervateManaPct, 1, 1, 1)
            if testing then inn.glow:SetVertexColor(1, 1, 1, 1)
            elseif curve and inn.unit and UnitExists(inn.unit) then
                Paint(inn.glow, function() return UnitPowerPercent(inn.unit, 0, false, curve) end)
            else inn.glow:SetVertexColor(1, 1, 1, 0) end
        end
        CH.FastWarlock(testing)
        CH.FastRacials()
        local fwb = CH.fearward
        if fwb and fwb:IsShown() then
            SpellCooldown(fwb)
            fwb.glow:SetVertexColor(1, 1, 1, (testing or FearWardMissing(fwb.unit)) and 1 or 0)
        end
    end
    CH.CheckFearWards()
end

-- Every two seconds out of combat: learn Clearcasting's spell, read wards, re-aim buttons
function CH.Slow()
    if InCombatLockdown() then return end
    if MyClass() == "DRUID" then
        local aura = FindAuraByName("player", "Clearcasting", "HELPFUL")
        local id = aura and safe(aura.spellId)
        if id then CH.ccID = id end
    end
    CH.ReadFearWards()
    CH.SlowWarlock()
    CH.AimButtons()
end

---------------------------------------------------------------------------
-- Self-buff check: Inner Fire (and your class's other self buffs and
-- weapon enchants) missing as a fight starts or when you enter a dungeon.
---------------------------------------------------------------------------
local function SelfMissing()
    local out = {}
    for _, n in ipairs(UI.myNeeds or {}) do
        if n.slot and (n.slot.kind == "self" or n.slot.kind == "weapon") and n.status == "missing" then
            out[#out + 1] = (n.choice and n.choice.name) or n.slot.label
        end
    end
    return out
end

function CH.OnCombatStart()
    if CH.stripMove then CH.SetStripMove(false); Print("debuff rows locked for the fight.") end
    if not db.selfBuffWarn then return end
    local miss = SelfMissing()
    if #miss > 0 then Warn("selfbuff", "Missing: " .. table.concat(miss, ", "), 1, 0.45, 0.2, "buff", 45) end
end

function CH.OnEnterInstance()
    if not db.selfBuffWarn and not db.wandCheck then return end
    C_Timer.After(6, function()
        if InCombatLockdown() then return end
        try(CheckBuffs)
        if db.selfBuffWarn then
            local miss = SelfMissing()
            if #miss > 0 then Warn("selfbuff", "Before you pull: " .. table.concat(miss, ", "), 1, 0.82, 0.2, "buff", 45) end
        end
        CH.CheckWand(true)
    end)
end

---------------------------------------------------------------------------
-- Wand check (priests, mages, warlocks)
---------------------------------------------------------------------------
local WAND_CLASSES = { PRIEST = true, MAGE = true, WARLOCK = true }
function CH.CheckWand(force)
    if not db.wandCheck or not WAND_CLASSES[MyClass()] or InCombatLockdown() then return end
    if (safe(UnitLevel("player")) or 1) < 10 then return end
    local slot = 18
    if GetInventorySlotInfo then
        local ok, id = pcall(GetInventorySlotInfo, "RangedSlot")
        if ok and type(id) == "number" then slot = id end
    end
    local link = GetInventoryItemLink("player", slot)
    local msg
    if not link then
        msg = "No wand equipped"
    else
        local getInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        local classID, subID = select(6, getInstant(link))
        if not (classID == 2 and subID == 19) then msg = "Your ranged slot has no wand in it" end
    end
    CH.wandMsg = msg
    if msg then Warn("wand", msg, 1, 0.6, 0.2, "reagent", force and 30 or 1800) end
end

---------------------------------------------------------------------------
-- Paladins: share blessing picks with other Tendwell paladins, PallyPower
-- style. Each paladin tells the others which blessing they give each class.
-- When two pick the same blessing for a class, the one whose name comes
-- first alphabetically keeps it and the other moves to their next choice.
-- Blessings already on someone from a paladin without Tendwell count too.
---------------------------------------------------------------------------
local function BlessSlot()
    for _, s in ipairs(BUFF_SLOTS.PALADIN) do if s.id == "blessing" then return s end end
end

function CH.SendBlessings(ask, force)
    if not db.blessSync or MyClass() ~= "PALADIN" or not InGroup() then return end
    if not force and not ask and CH.sentAt and GetTime() - CH.sentAt < 8 then return end
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    local cfg = Cfg(BlessSlot())
    local parts = {}
    for _, c in ipairs(CLASS_ORDER) do parts[#parts + 1] = c .. "=" .. (cfg[c] or "none") end
    pcall(C_ChatInfo.SendAddonMessage, "Tendwell", "BLS:" .. table.concat(parts, ","), GroupChannel())
    if ask then pcall(C_ChatInfo.SendAddonMessage, "Tendwell", "BLSQ", GroupChannel()) end
    CH.sentAt = GetTime()
end

function CH.OnAddonMessage(msg, sender)
    local who = sender and (Ambiguate and Ambiguate(sender, "short") or sender:match("^[^-]+"))
    if not who or who == safe(UnitName("player")) then return end
    if msg == "BLSQ" then
        if MyClass() == "PALADIN" then C_Timer.After(0.5 + math.random(), function() CH.SendBlessings(false) end) end
        return
    end
    local body = msg:match("^BLS:(.*)$")
    if not body then return end
    local picks = {}
    for cls, id in body:gmatch("(%u+)=(%a+)") do picks[cls] = id end
    local isNew = CH.blessFrom[who] == nil
    CH.blessFrom[who] = picks
    if isNew and MyClass() == "PALADIN" then
        C_Timer.After(1 + math.random(), function() CH.SendBlessings(false) end) -- so they know mine too
    end
    if UI.RefreshPanel then UI.RefreshPanel() end
end

function CH.PruneBlessings()
    local here = {}
    for _, u in ipairs(GroupUnits()) do
        local n = safe(UnitName(u))
        if n then here[n] = true end
    end
    for n in pairs(CH.blessFrom) do if not here[n] then CH.blessFrom[n] = nil end end
end

-- Blessings someone else already gives this person: { [choiceId] = "who" }
function CH.BlessingsTaken(slot, unit, cls, myPick)
    local taken = {}
    if not db.blessSync then return taken end
    -- On them already, from another paladin
    for _, c in ipairs(slot.choices) do
        for _, n in ipairs({ c.single, c.group }) do
            if n and not taken[c.id] then
                local aura = FindAuraByName(unit, n, "HELPFUL")
                if aura and not FindAuraByName(unit, n, "HELPFUL|PLAYER") then
                    local src = safe(aura.sourceUnit)
                    local who = src and safe(UnitName(src))
                    taken[c.id] = who or "another paladin"
                end
            end
        end
    end
    -- Promised by another Tendwell paladin
    local me = safe(UnitName("player")) or ""
    for who, picks in pairs(CH.blessFrom) do
        local id = cls and picks[cls]
        if id and id ~= "none" and not taken[id] then
            if id ~= myPick or who < me then taken[id] = who end
        end
    end
    return taken
end

function CH.NoteBlessShift(cls, pickId, ch, taken)
    if not cls or not ch or ch.id == pickId or not taken[pickId] then return end
    local key = cls .. ":" .. pickId .. ":" .. ch.id
    if CH.blessNotice[key] then return end
    CH.blessNotice[key] = true
    local slot = BlessSlot()
    local orig = ChoiceById(slot, pickId)
    Print(taken[pickId] .. " already covers " .. (orig and orig.name or pickId) .. " for " .. ClassName(cls):lower()
        .. "s, so you'll give them " .. ch.name .. ".")
end

---------------------------------------------------------------------------
-- Test preview
---------------------------------------------------------------------------
function CH.Test(seconds)
    CH.testUntil = GetTime() + (seconds or 6)
    if CH.manaBar and MyClass() == "DRUID" then
        CH.manaBar:Show()
        C_Timer.After(seconds or 6, function() CH.UpdateDruidMana() end)
    end
end

function CH.Init()
    try(CH.BuildDruidMana)
    try(CH.BuildBar)
    try(CH.BuildDotStrips)
    C_Timer.NewTicker(2, function() try(CH.Slow) end)
    C_Timer.After(10, function() try(CH.CheckWand) end)
    C_Timer.After(4, function() try(CH.SendBlessings, true) end)
end

---------------------------------------------------------------------------
-- What Tendwell can see: what the game lets add-ons read, now and in your last fight
---------------------------------------------------------------------------
local PROBE_ROWS = {
    { "health", "Health numbers", "the low health ring still works: the game draws it" },
    { "mana", "Your mana", "the five-second marker still works" },
    { "range", "Range to party", "fading still works: the game draws it" },
    { "threat", "Aggro", "the red ring still works, without sound or text" },
    { "auraNames", "Buff and debuff names", "glows still work: the game colors them" },
    { "casts", "Your own casts", "rez announce and the five-second marker need these" },
    { "clicks", "Your Click Casting list", "the click reminder needs this" },
    { "threatPct", "Threat % on your target", "no threat warnings, but the game's own % still shows" },
    { "itemCD", "Potion cooldowns", "potion buttons still work, without the sweep" },
}

local function Probe()
    local r = {}
    local function readable(v) if v == nil then return nil end return not isSecret(v) end
    r.health = readable(UnitHealth("player"))
    r.mana = readable(UnitPower("player", 0))
    local other = GroupUnits()[2]
    if other then r.range = readable((UnitInRange(other))) end
    r.threat = readable(UnitThreatSituation("player"))
    local ids = AuraIDs("player", "HELPFUL", 1)
    if ids[1] then
        local d = AuraData("player", ids[1])
        r.auraNames = d ~= nil and readable(d.name) or false
    end
    r.casts = probe.casts
    -- Threat and potion cooldowns: read fresh when there's something to read,
    -- otherwise what was seen last (in a fight, from the live checks)
    r.threatPct = probe.threatPct
    if UnitExists("target") and UnitCanAttack("player", "target") then
        local ok, _, _, scaled = pcall(UnitDetailedThreatSituation, "player", "target")
        if ok and scaled ~= nil then r.threatPct = not isSecret(scaled) end
    end
    r.itemCD = probe.itemCD
    local pick = UI.potionPick.mana or UI.potionPick.health
    if pick and C_Container and C_Container.GetItemCooldown then
        local ok, start = pcall(C_Container.GetItemCooldown, pick.id)
        if ok and start ~= nil then r.itemCD = not isSecret(start) end
    end
    if C_ClickBindings and C_ClickBindings.GetProfileInfo then
        local ok, list = pcall(C_ClickBindings.GetProfileInfo)
        r.clicks = ok and type(list) == "table"
    end
    return r
end

function UI.ProbeCombat()
    if not InCombatLockdown() then return end
    db.probeCombat = Probe()
    db.probeCombat.when = date("%b %d, %H:%M")
end

function UI.ShowProbe()
    local w = UI.probeWin
    if not w then
        w = CreateFrame("Frame", "TendwellProbeWindow", UIParent, "BasicFrameTemplateWithInset")
        w:SetSize(560, 120 + #PROBE_ROWS * 32)
        w:SetPoint("CENTER")
        w:SetFrameStrata("DIALOG")
        w:SetMovable(true)
        w:EnableMouse(true)
        w:RegisterForDrag("LeftButton")
        w:SetScript("OnDragStart", w.StartMoving)
        w:SetScript("OnDragStop", w.StopMovingOrSizing)
        w:SetClampedToScreen(true)
        local title = type(w.TitleText) == "table" and w.TitleText
        if not title then
            title = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            title:SetPoint("TOP", 0, -5)
        end
        title:SetText("What Tendwell can see")
        local hdr = function(text, x)
            local fs = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            fs:SetPoint("TOPLEFT", x, -36)
            fs:SetText(text)
        end
        hdr("", 20); hdr("Right now", 220); hdr("Last fight", 330)
        w.rows = {}
        for i, row in ipairs(PROBE_ROWS) do
            local y = -36 - i * 32
            local name = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            name:SetPoint("TOPLEFT", 20, y)
            name:SetText(row[2])
            local now = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            now:SetPoint("TOPLEFT", 220, y)
            local fight = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            fight:SetPoint("TOPLEFT", 330, y)
            local hint = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            hint:SetPoint("TOPLEFT", 20, y - 15)
            hint:SetText("If hidden: " .. row[3])
            w.rows[i] = { key = row[1], now = now, fight = fight }
        end
        w.foot = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        w.foot:SetPoint("BOTTOMLEFT", 20, 16)
        w.foot:SetWidth(340)
        w.foot:SetJustifyH("LEFT")
        local again = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
        again:SetSize(110, 24)
        again:SetPoint("BOTTOMRIGHT", -16, 12)
        again:SetText("Check again")
        again:SetScript("OnClick", function() UI.ShowProbe() end)
        UI.probeWin = w
    end
    local function Mark(v)
        if v == true then return "|cff33ff66Readable|r" end
        if v == false then return "|cffffd100Hidden|r" end
        return "|cff888888Not seen yet|r"
    end
    local now, fight = Probe(), db.probeCombat or {}
    for _, r in ipairs(w.rows) do
        r.now:SetText(Mark(now[r.key]))
        r.fight:SetText(Mark(fight[r.key]))
    end
    w.foot:SetText(db.probeCombat and ("Last fight checked " .. (db.probeCombat.when or "")) or
        "Fight anything once and Tendwell fills in the last column by itself.")
    w:Show()
end

---------------------------------------------------------------------------
-- Settings screen (Options > AddOns > Tendwell)
---------------------------------------------------------------------------
local AddGroup, RunTest -- defined further down

function UI.BuildSettings()
    if UI.panel then return end
    local refreshers = {}
    local cur          -- the frame the helpers below build on
    local W = 600      -- content width
    local L = 20       -- left margin
    local GOLD = { 1, 0.82, 0 }

    local function Text(font, text, ...)
        local fs = cur:CreateFontString(nil, "ARTWORK", font)
        fs:SetPoint(...)
        fs:SetText(text)
        fs:SetJustifyH("LEFT")
        return fs
    end

    local function Tip(frame, title, body)
        frame:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(title, 1, 1, 1)
            if body then GameTooltip:AddLine(body, nil, nil, nil, true) end
            GameTooltip:Show()
        end)
        frame:SetScript("OnLeave", GameTooltip_Hide)
    end

    -- Page title with a short line under it
    local function PageHeader(title, subtitle)
        Text("GameFontNormalHuge", title, "TOPLEFT", L - 4, -16)
        local st = Text("GameFontHighlight", subtitle, "TOPLEFT", L - 4, -44)
        st:SetWidth(W)
        st:SetTextColor(0.85, 0.85, 0.85)
    end

    -- Gold section title with a faint rule under it. Returns the y below it.
    local function Section(title, y)
        Text("GameFontNormalLarge", title, "TOPLEFT", L, y)
        local line = cur:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.25)
        line:SetSize(W, 1)
        line:SetPoint("TOPLEFT", L, y - 20)
        return y - 30
    end

    -- Checkbox with its explanation printed underneath. Returns the y below it.
    local function Option(key, label, desc, y, x)
        x = x or L + 4
        local cb = CreateFrame("CheckButton", nil, cur, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", x, y)
        cb:SetSize(26, 26)
        local text = cb.Text or cb.text
        if text then
            text:SetText(label)
            text:SetFontObject("GameFontNormal")
            text:SetTextColor(1, 1, 1)
        end
        cb:SetScript("OnClick", function(self)
            db[key] = self:GetChecked() and true or false
            PlaySound(self:GetChecked() and 856 or 857)
            if UI.UpdateMinimap then UI.UpdateMinimap() end
            AfterChange()
            RefreshAll()
        end)
        refreshers[#refreshers + 1] = function() cb:SetChecked(db[key] and true or false) end
        local d
        if desc then
            d = Text("GameFontHighlightSmall", desc, "TOPLEFT", x + 30, y - 24)
            d:SetWidth(W - (x - L) - 40)
            d:SetTextColor(0.82, 0.82, 0.82)
        end
        return y - (desc and math.max(46, 32 + math.ceil(d:GetStringHeight() or 0)) or 30), cb
    end

    local function Button(text, w, ...)
        local b = CreateFrame("Button", nil, cur, "UIPanelButtonTemplate")
        b:SetSize(w, 24)
        b:SetText(text)
        b:SetPoint(...)
        return b
    end

    local function Box(w, numeric)
        local e = CreateFrame("EditBox", nil, cur, "InputBoxTemplate")
        e:SetSize(w, 20)
        e:SetAutoFocus(false)
        if numeric then e:SetNumeric(true) end
        e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        return e
    end

    -- "-  35%  +" number picker placed to the right of an option
    local function Stepper(key, minV, maxV, step, fmt, ...)
        local minus = Button("-", 24, ...)
        local val = cur:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
        val:SetPoint("LEFT", minus, "RIGHT", 6, 0)
        val:SetWidth(56)
        val:SetJustifyH("CENTER")
        local plus = Button("+", 24, "LEFT", val, "RIGHT", 6, 0)
        local function Refresh() val:SetText(fmt(db[key])) end
        local function Bump(d)
            db[key] = math.max(minV, math.min(maxV, (db[key] or minV) + d))
            PlaySound(856)
            Refresh()
            AfterChange()
            if key == "speakPartyPct" and UI.reapplyPartyPct then UI.reapplyPartyPct() end
        end
        minus:SetScript("OnClick", function() Bump(IsShiftKeyDown() and -step * 4 or -step) end)
        plus:SetScript("OnClick", function() Bump(IsShiftKeyDown() and step * 4 or step) end)
        refreshers[#refreshers + 1] = Refresh
        return minus
    end

    -- A button that steps through a list: left-click forward, right-click back
    local function Cycler(w, getOptions, getValue, setValue, labelFor, ...)
        local b = Button("", w, ...)
        b:SetHeight(22)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local function Refresh()
            b:SetText(labelFor(getValue()))
            b:SetEnabled(#getOptions() > 1)
        end
        b:SetScript("OnClick", function(_, mouse)
            local opts, v, idx = getOptions(), getValue(), 1
            for k, o in ipairs(opts) do if o == v then idx = k end end
            idx = mouse == "RightButton" and ((idx - 2) % #opts + 1) or (idx % #opts + 1)
            setValue(opts[idx])
            PlaySound(856)
            AfterChange()
            Refresh()
        end)
        refreshers[#refreshers + 1] = Refresh
        return b
    end

    -- Name box with a "Me" button (tank / healer)
    local function NameField(key, label, desc, y)
        local lbl = Text("GameFontNormal", label, "TOPLEFT", L + 8, y - 4)
        lbl:SetTextColor(1, 1, 1)
        lbl:SetWidth(70)
        local box = Box(140)
        box:SetPoint("TOPLEFT", L + 84, y)
        local me = Button("Me", 44, "LEFT", box, "RIGHT", 8, 0)
        local clear = Button("Clear", 56, "LEFT", me, "RIGHT", 4, 0)
        local d = Text("GameFontHighlightSmall", desc, "TOPLEFT", L + 84, y - 24)
        d:SetWidth(W - 90)
        d:SetTextColor(0.82, 0.82, 0.82)
        local function Save(self)
            local name = strtrim(self:GetText() or "")
            db[key] = name ~= "" and name or nil
            self:ClearFocus()
            AfterChange(); RefreshAll()
        end
        box:SetScript("OnEnterPressed", Save)
        box:SetScript("OnEditFocusLost", Save)
        me:SetScript("OnClick", function() db[key] = UnitName("player"); box:SetText(db[key]); AfterChange(); RefreshAll() end)
        clear:SetScript("OnClick", function() db[key] = nil; box:SetText(""); AfterChange(); RefreshAll() end)
        refreshers[#refreshers + 1] = function() box:SetText(db[key] or "") end
        return y - 50
    end

    local function OpenCat(cat)
        if cat and Settings and Settings.OpenToCategory then
            Settings.OpenToCategory(cat.GetID and cat:GetID() or cat.ID)
        end
    end

    local function NewPage(name, parent, scrolls, bottom)
        local page = CreateFrame("Frame")
        page.name = name
        page.parent = parent
        -- 2.8.0: settings pages get the shared Dev-VulX look (the party frames stay Blizzard's)
        if _G.DevVulxSkin and _G.DevVulxSkin.Hook then pcall(_G.DevVulxSkin.Hook, page, "Tendwell") end
        cur = page
        if scrolls then
            -- Long pages scroll instead of running off the bottom
            local scroll = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
            scroll:SetPoint("TOPLEFT", 0, 0)
            scroll:SetPoint("BOTTOMRIGHT", -30, bottom or 8)   -- bottom: room kept for a fixed footer
            local content = CreateFrame("Frame", nil, scroll)
            content:SetSize(W + 40, 1200)
            scroll:SetScrollChild(content)
            page.content = content
            cur = content
        end
        return page
    end
    local function EndPage(page, y)
        if page.content then page.content:SetHeight(math.max(100, -y + 24)) end
    end

    local version = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or ""

    -----------------------------------------------------------------------
    -- Home
    -----------------------------------------------------------------------
    -- 2.7.7: the home page scrolls too, so General (Tank, Healer) never spills over the version line or off the window.
    local home = NewPage("Tendwell", nil, true, 44)
    UI.panel = home
    PageHeader("Tendwell  |cff888888" .. version .. "|r",
        "Healing help on Blizzard's own party, raid and target frames.")

    local y = Section("Getting started", -80)
    local steps = {
        { "1", "Put your heals and cures on mouse clicks", "Click Casting", function() UI.OpenClickCasting() end },
        { "2", "Pick a key for the buff button", "Key Bindings", function()
            if SettingsPanel and SettingsPanel.keybindingsCategory then OpenCat(SettingsPanel.keybindingsCategory) end
            Print("look under Tendwell > Cast next missing buff") end },
        { "3", "Check who gets which buff", "Buffs page", function() OpenCat(UI.buffCategory) end },
        { "4", "See it all in action", "Run the test", function() RunTest() end },
        { "5", "See what the game lets Tendwell read", "What it sees", function() UI.ShowProbe() end },
    }
    for _, st in ipairs(steps) do
        local num = Text("GameFontNormalLarge", st[1], "TOPLEFT", L + 8, y - 2)
        num:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        local t = Text("GameFontNormal", st[2], "TOPLEFT", L + 34, y - 4)
        t:SetTextColor(1, 1, 1)
        Button(st[3], 150, "TOPLEFT", cur, "TOPLEFT", L + W - 150, y):SetScript("OnClick", st[4])
        y = y - 32
    end

    y = Section("Good to know", y - 14)
    for _, line in ipairs({
        "|cffffd100Right-click any portrait|r  >  Tendwell buffs  to change what someone gets, just them or their whole class.",
        "|cffffd100The buff button|r (or your key) casts whatever is missing next. Out of combat only.",
        "|cffffd100Badges|r on portraits: left-click to fix that person, right-click to change their buff.",
        "|cffffd100Hover a glowing portrait|r to see which of your clicks cures it.",
        "|cffffd100Cure keys|r (Options > Keybindings > Tendwell) work in combat: cure yourself, or whoever you point at.",
        "|cffffd100Potion buttons|r always use your best mana or healing item. Give them keys too (Combat page).",
    }) do
        local t = Text("GameFontHighlight", line, "TOPLEFT", L + 8, y)
        t:SetWidth(W - 10)
        y = y - (t:GetStringHeight() > 16 and 34 or 22)
    end

    y = Section("General", y - 14)
    y = Option("minimap", "Minimap button", "Left-click opens these settings, right-click runs the test. Drag it around the minimap.", y)
    y = NameField("tank", "Tank", "Leave empty to use group roles. Used for the aggro warning, Thorns, Fear Ward and Earth Shield.", y - 4)
    y = NameField("healer", "Healer", "Leave empty to use group roles. Used for Soulstone and other healer picks.", y)
    do
        local E = _G.DevVulxErrors
        if E and E.ShareSwitch then
            local cb = E.ShareSwitch(cur, "Tendwell", nil, "GameFontNormal")
            cb:SetSize(26, 26)
            cb:SetPoint("TOPLEFT", L + 4, y - 4)
            cb.label:SetTextColor(1, 1, 1)
            refreshers[#refreshers + 1] = cb.Sync
            y = y - 36
        end
    end
    EndPage(home, y)

    -- Version footer
    local footRule = home:CreateTexture(nil, "ARTWORK")
    footRule:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.25)
    footRule:SetSize(W, 1)
    footRule:SetPoint("BOTTOMLEFT", L, 34)
    local foot = home:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    foot:SetPoint("BOTTOMLEFT", L, 14)
    foot:SetText("Tendwell version |cffffffff" .. (version ~= "" and version or "?") .. "|r")
    local footHint = home:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    footHint:SetPoint("BOTTOMRIGHT", -L, 15)
    footHint:SetText("Type /tw version any time to check")

    -----------------------------------------------------------------------
    -- Frames
    -----------------------------------------------------------------------
    local framesPage = NewPage("Frames", "Tendwell", true)
    PageHeader("Frames", "What Tendwell adds to the portraits. Everything stays Blizzard's own look.")
    y = Section("Debuffs", -80)
    y = Option("debuffGlow", "Glow on debuffs you can cure",
        "A pulsing ring around the portrait: blue magic, purple curse, green poison, brown disease. Works in combat.", y)
    y = Option("cureTip", "Cure reminder on hover",
        "Hover a glowing portrait to see which of your clicks removes it.", y)
    y = Option("smartRez", "Smart rez (out of combat)",
        "Left-click a dead party member's portrait to resurrect them. Hover to see which spell it uses.", y)
    y = Option("smartCure", "Smart cure (out of combat)",
        "Left-click a glowing portrait to cast the right cure on them. Other clicks work as usual. In combat the game locks portrait clicks, so use the two cure keys instead: Cure yourself, and Cure whoever you're pointing at (Options > Keybindings > Tendwell).", y)

    y = Section("Health and mana", y - 8)
    local hy = y
    y = Option("lowHealth", "Low health ring", "Red pulse around anyone below this much health. Works in combat.", y)
    Stepper("lowHealthPct", 10, 90, 5, function(v) return v .. "%" end, "TOPLEFT", cur, "TOPLEFT", L + W - 130, hy)
    local my = y
    y = Option("lowMana", "Low mana marker", "A small water icon on the portrait of anyone below this much mana.", y)
    Stepper("lowManaPct", 5, 80, 5, function(v) return v .. "%" end, "TOPLEFT", cur, "TOPLEFT", L + W - 130, my)
    y = Option("fiveSec", "Five-second rule marker", "A thin blue bar under your mana counts down the 5 seconds after you spend mana. When it's gone, your mana is coming back again. Works in combat.", y)

    y = Section("More on the portraits", y - 8)
    y = Option("clickTip", "Click reminder on hover", "Hover any portrait to see what each of your clicks does. Hold Shift, Ctrl or Alt to see those sets. Works in combat.", y)
    y = Option("petFrames", "Pets too", "Cure glow, low health ring and smart cure on pet portraits, yours and your party's.", y)
    y = Option("hots", "Your heal-over-time icons", "Your HoTs on each portrait with a countdown sweep.", y)
    local hpy = y
    y = Option("hotPreview", "What your heal over time will still heal", "A light green strip on the game's own health bar, starting where their health ends, or after the heal being cast on them. Where it ends is where their health will end up: it stays put while the bar fills toward it. At full health there's no room, so nothing shows. Works in combat.", y)
    Button("Show me", 100, "TOPLEFT", cur, "TOPLEFT", L + W - 110, hpy):SetScript("OnClick", function() UI.Hots.Preview() end)
    y = Option("rangeFade", "Fade out-of-range party", "Party portraits go see-through when they're too far to heal.", y)
    y = Option("aggro", "Aggro warning", "Red flash and a sting sound when someone other than the tank gets hit (party only).", y)
    local sy2 = y
    y = Option("selfAggro", "Warn when a mob turns on you", "Red flash, a sting and \"You have aggro!\" when you pull a mob and you're not the tank. When you are the tank, this stays quiet.", y)
    y = Option("selfAggroSolo", "...even when you're solo", "Off by default: solo, every mob you fight is on you.", y, L + 34)
    y = Option("dragTrade", "Drag an item to trade", "Drop an item from your bags onto a portrait to open a trade window.", y)
    EndPage(framesPage, y)

    -----------------------------------------------------------------------
    -- Alerts
    -----------------------------------------------------------------------
    local alertsPage = NewPage("Alerts", "Tendwell", true)
    PageHeader("Alerts", "How Tendwell gets your attention. In combat the game hides debuffs from add-ons, so these sounds only play out of combat. For spoken alerts in combat, see the Blizzard page.")
    y = Section("How you're told", -96)
    y = Option("sound", "Sounds", "Horn = someone needs a cure.  Chime = rebuff or rez.  Sting = aggro.", y)
    y = Option("screen", "Warnings on screen", "Big text in the middle of the screen, like a raid warning.", y)
    y = Option("chat", "Chat messages", "Buff faded, buff running out, and who died.", y)

    y = Section("What you're told about", y - 8)
    y = Option("deaths", "Deaths", "After combat: a badge on the portrait and a chat line saying who needs a rez.", y)
    y = Option("manaChat", "Low mana after combat", "A chat line listing who is below your low mana level, so you know when to drink.", y)
    y = Option("drinkAnnounce", "Announce when you drink", "Sit down to drink in a party and Tendwell lets them know with one of 26 short lines, like \"Drinking, one moment\", picked at random. With two Tendwell users in the group, only one speaks.", y)
    local ry = y
    y = Option("reagentCheck", "Reagent check", "Warns when you're low on what your group buffs and rez need, like candles, berries or Ankhs. Checks again each time you enter a dungeon or raid.", y)
    Button("Check now", 100, "TOPLEFT", cur, "TOPLEFT", L + W - 110, ry):SetScript("OnClick", function() UI.CheckReagents(true) end)
    y = Option("rezAnnounce", "Announce your rezzes", "Tells your group \"Resurrecting Teren\" so two healers don't rez the same person.", y)
    local thy, thankBox = y, nil
    y, thankBox = Option("thankStrangers", "Thank strangers who help you", "When a player outside your group buffs or heals you, your character does /thank at them, at most once every 5 minutes each. Turn on friendly nameplates so the game can tell Tendwell who it was. In a fight the game hides who heals you: buffs and heals over time still on you afterwards get their thanks then.", y)
    thankBox:HookScript("OnClick", function() if TendwellThanks then TendwellThanks.Changed() end end)
    Button("Thanks log", 100, "TOPLEFT", cur, "TOPLEFT", L + W - 110, thy):SetScript("OnClick", function() if TendwellThanks then TendwellThanks.Show() end end)
    y = Option("auraCheck", "Paladin aura check", "Paladins: when another paladin joins, one click shows their aura and one more picks a different one for you.", y)
    y = Option("aggroReport", "Aggro test report", "After each fight, says whether the game let Tendwell read aggro. Turn off once you know.", y)

    y = Section("Buff timing", y - 8)
    local wy = y
    local wl = Text("GameFontNormal", "Warn before a buff runs out", "TOPLEFT", L + 8, y - 4)
    wl:SetTextColor(1, 1, 1)
    Stepper("warnSeconds", 0, 600, 15, function(v) return v >= 60 and (math.floor(v / 60) .. "m" .. (v % 60 > 0 and (" " .. v % 60 .. "s") or "")) or (v .. "s") end,
        "TOPLEFT", cur, "TOPLEFT", L + W - 130, wy)
    EndPage(alertsPage, y - 40)

    -----------------------------------------------------------------------
    -- Combat: threat and potions
    -----------------------------------------------------------------------
    local combatPage = NewPage("Combat", "Tendwell", true)
    PageHeader("Combat", "Threat warnings and one-press potions. WoW Forever limits what add-ons can read in a fight, so each one says what it still does when the game hides something.")

    y = Section("Threat", -96)
    local ty = y
    y = Option("threatWarn", "Warn before you pull threat",
        "Healing makes threat too. When you reach this much of the tank's threat on your target, Tendwell flashes \"Ease off\" with a sting, once per mob. Groups only. Needs the game to let add-ons read threat (see \"What it sees\" on the Home page).", y)
    Stepper("threatWarnPct", 50, 100, 5, function(v) return v .. "%" end, "TOPLEFT", cur, "TOPLEFT", L + W - 130, ty)
    y = Option("lostAggro", "Lost aggro warning when you tank",
        "When you're the tank, a warning the moment your target turns to someone else, and who it's on now. You count as the tank when your group role says so, when your name is in Tank on the Home page, or in Bear Form or Defensive Stance.", y)
    local pcy = y
    y = Option("plateColors", "Show who each mob is on, over its head and on your target",
        "In a group fight, the mobs your group is fighting get a health bar and a colored name. |cffffd100Tanking:|r |cff33e64dgreen|r is on you, |cffff9911orange|r is on you but it's the next one to slip, |cffff2222pulsing red|r is on someone else. |cffffd100Doing damage:|r |cff33e64dgreen|r is on someone else, |cffff9911orange|r means ease off or switch, |cffff2222pulsing red|r is on you. Everybody else keeps a plain name, and it all goes away after the fight.", y)
    Button("Show me", 100, "TOPLEFT", cur, "TOPLEFT", L + W - 110, pcy):SetScript("OnClick", function() UI.Plates.Preview() end)
    local hcy = y
    y = Option("healColors", "Healing: watch the party instead of the mobs",
        "When you're the healer, a party member's portrait and the name over their head turn |cffff9911orange|r when they're close to pulling a mob off the tank, and |cffff2222pulsing red|r when it's on them. In dungeons and raids the game locks the names, so watch the portraits there. Tendwell has to know who's who: use the group's roles, or type the names under Tank and Healer on the Home page.", y)
    Button("Show me", 100, "TOPLEFT", cur, "TOPLEFT", L + W - 110, hcy):SetScript("OnClick", function() UI.Plates.Preview(true) end)
    local osy = y
    y = Option("orangeSound", "Soft chime when something turns orange",
        "So you hear it while you're looking somewhere else. When you tank, it waits until someone is really about to pull a mob off you. At most every 3 seconds.", y)
    Button("Hear it", 100, "TOPLEFT", cur, "TOPLEFT", L + W - 110, osy):SetScript("OnClick", function() UI.Plates.Chime(true) end)
    local tn = Text("GameFontHighlightSmall", "Tip: turn on \"Your threat % on the target frame\" on the Blizzard page. The game draws it, so it keeps working in combat even when Tendwell can't read threat.", "TOPLEFT", L + 8, y)
    tn:SetWidth(W - 10)
    tn:SetTextColor(0.6, 0.85, 1)
    y = y - math.max(20, math.ceil(tn:GetStringHeight() or 0) + 8)

    y = Section("Potions", y - 8)
    local py = y
    y = Option("potionButtons", "Potion buttons",
        "Two buttons: one uses your best mana item (mana gem, mana potion, then Demonic Rune), the other your best Healthstone or healing potion. Tendwell picks from your bags by itself. They work in combat. Shift-drag to move them.", y)
    Button("Pick keys", 100, "TOPLEFT", cur, "TOPLEFT", L + W - 110, py):SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel.keybindingsCategory then OpenCat(SettingsPanel.keybindingsCategory) end
        Print("look under Tendwell > Use your best mana potion / healing potion")
    end)
    local pickText = Text("GameFontHighlight", "", "TOPLEFT", L + 34, y)
    pickText:SetWidth(W - 44)
    refreshers[#refreshers + 1] = function()
        try(UI.UpdatePotions)
        local function Line(id, label)
            local p = UI.potionPick[id]
            if p then return label .. ": |cffffffff" .. p.name .. "|r |cff888888(" .. p.count .. " in bags)|r" end
            return label .. ": |cff888888none in bags|r"
        end
        local lines = {}
        if not (POTIONS[1].noMana[MyClass()]) then lines[#lines + 1] = Line("mana", "|cff4fa3ffMana|r") end
        lines[#lines + 1] = Line("health", "|cffff5050Healing|r")
        pickText:SetText(table.concat(lines, "\n"))
    end
    y = y - 46
    local kn = Text("GameFontHighlightSmall", "Your keys work even with the buttons turned off. The item is picked out of combat: if a stack runs out mid-fight, the next one is picked when the fight ends.", "TOPLEFT", L + 8, y)
    kn:SetWidth(W - 10)
    kn:SetTextColor(0.7, 0.7, 0.7)
    y = y - math.max(20, math.ceil(kn:GetStringHeight() or 0) + 8)

    y = Section("Already in the game", y - 8)
    for _, line in ipairs({
        "|cffffd100Swing timer and damage meter|r come with WoW Forever: Options > Advanced.",
        "|cffffd100Cooldown numbers, your heals as numbers, threat %|r: on the Blizzard page.",
        "|cffffd100Mana ticks|r don't exist in WoW Forever: mana comes back smoothly. The five-second rule marker (Frames page) is what matters.",
    }) do
        local t = Text("GameFontHighlight", line, "TOPLEFT", L + 8, y)
        t:SetWidth(W - 10)
        y = y - (t:GetStringHeight() > 16 and 36 or 22)
    end
    Button("Blizzard page", 140, "TOPLEFT", cur, "TOPLEFT", L + 8, y - 4):SetScript("OnClick", function() OpenCat(UI.blizzCategory) end)
    EndPage(combatPage, y - 40)

    -----------------------------------------------------------------------
    -- Class extras: druid, priest, paladin
    -----------------------------------------------------------------------
    local classPage = NewPage("Class", "Tendwell", true)
    PageHeader("Class extras", "Extra help for each class, from the best class add-ons: healing, tanking and damage. Lights and buttons sit on the class bar next to your potion buttons. Shift-drag to move it.")
    local pct = function(v) return v .. "%" end

    y = Section("Damage coach", -96)
    local dy = y
    y = Option("damageCoach", "Damage coach",
        "Warrior, rogue, hunter, mage, shaman, priest, paladin, warlock, and druids in Cat Form. Lights for what's worth keeping up, and after a fight your damage next to your own average. It rests while you're the group's healer.", y)
    Button("Open damage coach", 140, "TOPLEFT", cur, "TOPLEFT", L + W - 150, dy):SetScript("OnClick", function() if TendwellDamage and TendwellDamage.Toggle then TendwellDamage.Toggle() end end)
    y = Option("damageTips", "One tip after a fight",
        "The one thing to work on, in your own chat window. Nobody else sees it. At most every 3 minutes.", y)

    y = Section("Druid", y - 8)
    y = Option("druidMana", "Mana bar in Bear and Cat Form",
        "A thin blue bar under your power bar shows your mana while you're shifted, so you know if you can pop out and heal. Works in combat.", y)
    local iy = y
    y = Option("innervate", "Innervate button",
        "One press casts Innervate on your healer. If you're the healer or there isn't one, it picks whoever with mana is lowest; solo, you. The target is picked before each fight. It glows when their mana is below this level, in combat too.", y)
    Stepper("innervateManaPct", 10, 80, 5, pct, "TOPLEFT", cur, "TOPLEFT", L + W - 130, iy)
    y = Option("clearcast", "Clearcasting light",
        "Lights up while your next spell or ability is free, so you spend it on something expensive.", y)
    local ry = y
    y = Option("rageCap", "Rage light and queued Maul",
        "In Bear Form, lights up when your rage is at or above this level, so you spend it. A gold line under it means Maul is queued for your next swing. Works in combat.", y)
    Stepper("rageCapPct", 50, 100, 5, pct, "TOPLEFT", cur, "TOPLEFT", L + W - 130, ry)
    local fy = y
    y = Option("frPrompt", "Frenzied Regeneration prompt",
        "In Bear Form, lights up when your health drops below this level. Works in combat.", y)
    Stepper("frPct", 10, 80, 5, pct, "TOPLEFT", cur, "TOPLEFT", L + W - 130, fy)
    local by = y
    y = Option("bearCoach", "Bear coach",
        "Lights for Lacerate stacks and Demoralizing Roar, and a score after each bear fight, next to your average and other bears. In Bear Form, click a light to use that ability, or right-click it to open the coach.", y)
    Button("Open bear coach", 130, "TOPLEFT", cur, "TOPLEFT", L + W - 140, by):SetScript("OnClick", function() if TendwellBear and TendwellBear.Toggle then TendwellBear.Toggle() end end)
    local py2 = y
    y = Option("bearTips", "Tell me on the screen what to do better",
        "After a bear fight, one line in big letters that fades by itself. A good fight shows nothing. Press Show me, then drag the words to move them.", y)
    Button("Show me", 130, "TOPLEFT", cur, "TOPLEFT", L + W - 140, py2):SetScript("OnClick", function()
        if TendwellBear and TendwellBear.Pop then TendwellBear.Pop("Drag these words wherever you like", true) end
    end)
    y = Option("bearBoom", "Play a horn with it", nil, y)
    local ty2 = y
    y = Option("bearThreat", "Show who's pulling threat while you tank",
        "In a group, a small list during the fight: anyone who has a mob that should be yours, and anyone close to pulling one. It needs enemy nameplates on to see more than your target. Press Show me, then drag it where you like.", y)
    Button("Show me", 130, "TOPLEFT", cur, "TOPLEFT", L + W - 140, ty2):SetScript("OnClick", function()
        if TendwellBear and TendwellBear.TestThreat then TendwellBear.TestThreat() end
    end)

    y = Section("Priest", y - 8)
    y = Option("weakenedSoul", "Weakened Soul on portraits",
        "A small red-edged icon with a countdown on anyone who can't take another Power Word: Shield yet. Drawn by the game, so it works in combat.", y)
    y = Option("fearWardButton", "Fear Ward button",
        "One press casts Fear Ward on the tank (on you when you're solo or the tank). The target is picked before each fight. It glows when your ward on them is gone.", y)
    y = Option("fearWardWarn", "Fear Ward running out (in combat)",
        "A warning 10 seconds before your Fear Ward runs out, and when it's gone. In a fight Tendwell counts down from your cast, so if a fear uses the ward up early it can't tell.", y)

    y = Section("Paladin", y - 8)
    y = Option("blessSync", "Share blessings with other paladins",
        "Like PallyPower: Tendwell paladins in your group tell each other which blessing each class gets. If two pick the same one, the name that comes first alphabetically keeps it and the other moves to their next choice. Blessings another paladin (with or without Tendwell) already put on someone are skipped too.", y)
    local blessText = Text("GameFontHighlight", "", "TOPLEFT", L + 34, y)
    blessText:SetWidth(W - 44)
    refreshers[#refreshers + 1] = function()
        local lines = {}
        for who, picks in pairs(UI.CH.blessFrom) do
            local parts = {}
            for _, c in ipairs(CLASS_ORDER) do
                local id = picks[c]
                if id and id ~= "none" then parts[#parts + 1] = ClassName(c) .. " " .. id end
            end
            lines[#lines + 1] = "|cffffd100" .. who .. "|r: " .. table.concat(parts, ", ")
        end
        blessText:SetText(#lines > 0 and table.concat(lines, "\n")
            or "|cff888888No other Tendwell paladins in your group right now.|r")
    end
    y = y - 56

    y = Section("Warlock", y - 8)
    y = Option("soulstoneButton", "Soulstone button",
        "One press puts your best soulstone on your target when it's a friendly player, otherwise on your healer (on you when you're the healer or solo). It follows your target, in combat too. It glows when they don't have one. No stone in your bags? It makes one.", y)
    y = Option("healthstoneButton", "Healthstone button and shard count",
        "Makes a Healthstone, and glows when you don't have one. The number on it is your Soul Shards.", y)
    local ly = y
    y = Option("lifeTap", "Life Tap light",
        "Lights up when your mana drops below this level, so you tap (if your health can spare it). Works in combat.", y)
    Stepper("lifeTapPct", 10, 60, 5, pct, "TOPLEFT", cur, "TOPLEFT", L + W - 130, ly)
    y = Option("nightfall", "Nightfall light",
        "Lights up when Nightfall makes your next Shadow Bolt instant. It only appears once you've taken the Nightfall talent.", y)
    y = Option("demonWarn", "No demon out",
        "Out of combat, a reminder when you've had no demon summoned for a bit.", y)

    y = Section("Every class", y - 8)
    y = Option("dotStrip", "Your debuffs on your target",
        "A row of icons above the class bar showing only the DoTs, curses and stings YOU put on your target, with the time left. Drawn by the game, so it's exact and works in combat. To place it, press Move the rows (no mob needed), drag the blue boxes, then press Done.", y)
    do
        local moveBtn = Button("Move the rows", 120, "TOPLEFT", cur, "TOPLEFT", L + 30, y + 4)
        local resetBtn = Button("Reset", 70, "LEFT", moveBtn, "RIGHT", 8, 0)
        local function Label(on) moveBtn:SetText(on and "Done" or "Move the rows") end
        UI.CH.onStripMove = Label
        moveBtn:SetScript("OnClick", function() Label(UI.CH.SetStripMove(not UI.CH.stripMove)) end)
        resetBtn:SetScript("OnClick", function() UI.CH.ResetStripPos(); Print("debuff rows put back in their starting spot.") end)
        y = y - 30
    end
    y = Option("clickUtility", "Click the small cooldown row",
        "The game's own cooldown rows near your character are look-only. With this on, clicking an icon in the small row casts that spell, in combat too. Hover an icon for its tooltip. The buttons step aside while Edit Mode is open so you can still move the rows.", y)
    y = Option("clickEssential", "...and the big cooldown row",
        "The same for the big row above it.", y)
    y = Option("racials", "Racial ability buttons",
        "Your race's active abilities (both of them, like Escape Artist and Eureka! for gnomes, or Stoneform for dwarves) as buttons on the class bar with their cooldowns. Only the ones your character has show. Each can have its own key.", y)
    y = Option("dotFocus", "...and on your focus",
        "A second row for your focus, so you can keep DoTs up on two mobs. Set a focus by right-clicking a mob's portrait.", y)
    y = Option("selfBuffWarn", "Missing self buff at the pull",
        "When a fight starts, or you walk into a dungeon, Tendwell warns if Inner Fire (or your armor, shield, aura or weapon enchant) is missing.", y)
    y = Option("wandCheck", "Wand check",
        "Priests, mages and warlocks: a warning when no wand is equipped, at login and when you enter a dungeon.", y)
    local kt = Text("GameFontHighlightSmall", "The Innervate, Fear Ward, Soulstone and Healthstone buttons can have their own keys.", "TOPLEFT", L + 8, y - 4)
    kt:SetWidth(W - 130)
    kt:SetTextColor(0.6, 0.85, 1)
    Button("Pick keys", 100, "TOPLEFT", cur, "TOPLEFT", L + W - 110, y):SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel.keybindingsCategory then OpenCat(SettingsPanel.keybindingsCategory) end
        Print("look under Tendwell (Druid: Innervate your healer, Priest: Fear Ward the tank, Warlock: Soulstone / Healthstone)")
    end)
    y = y - 36
    EndPage(classPage, y - 40)

    -----------------------------------------------------------------------
    -- Blizzard built-ins
    -----------------------------------------------------------------------
    local blizzPage = NewPage("Blizzard", "Tendwell", true)
    PageHeader("Blizzard built-ins", "The game can do some of this itself, and it works in combat. These change the game's own settings.")

    local function BuiltinOption(b, y)
        local cb = CreateFrame("CheckButton", nil, cur, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", L + 4, y)
        cb:SetSize(26, 26)
        local text = cb.Text or cb.text
        if text then text:SetText(b.label); text:SetFontObject("GameFontNormal"); text:SetTextColor(1, 1, 1) end
        cb:SetScript("OnClick", function(self)
            if InCombatLockdown() then
                Print("game settings can only change out of combat")
                self:SetChecked(b.get())
                return
            end
            PlaySound(self:GetChecked() and 856 or 857)
            pcall(b.set, self:GetChecked() and true or false)
            self:SetChecked(b.get())
            RefreshAll()
        end)
        refreshers[#refreshers + 1] = function() cb:SetChecked(b.get() and true or false) end
        local d = Text("GameFontHighlightSmall", b.desc, "TOPLEFT", L + 34, y - 24)
        d:SetWidth(W - 44)
        d:SetTextColor(0.82, 0.82, 0.82)
        return y - math.max(46, 32 + math.ceil(d:GetStringHeight() or 0))
    end

    y = Section("Spoken alerts (work in combat)", -96)
    for _, b in ipairs(UI.BUILTINS) do
        if b.group == "speak" then
            local top = y
            y = BuiltinOption(b, y)
            if b.id == "speakParty" then
                local minus = Stepper("speakPartyPct", 10, 90, 10, function(v) return "< " .. v .. "%" end,
                    "TOPLEFT", cur, "TOPLEFT", L + W - 140, top)
                -- re-apply the level whenever it changes
                UI.reapplyPartyPct = function()
                    if b.get() and not InCombatLockdown() then pcall(b.set, true) end
                end
            end
        end
    end
    local vol = Text("GameFontHighlightSmall", "Voice, speed and volume: Options > Accessibility > Audio (Combat Audio Alerts).", "TOPLEFT", L + 8, y + 4)
    vol:SetTextColor(0.6, 0.6, 0.6)
    y = y - 16

    y = Section("Player and party frames", y - 8)
    for _, b in ipairs(UI.BUILTINS) do
        if b.group == "frames" then y = BuiltinOption(b, y) end
    end

    y = Section("Raid frames", y - 8)
    for _, b in ipairs(UI.BUILTINS) do
        if b.group == "raid" then y = BuiltinOption(b, y) end
    end

    y = Section("Combat helpers", y - 8)
    local anyCombat = false
    for _, b in ipairs(UI.BUILTINS) do
        if b.group == "combat" and UI.BuiltinAvailable(b) then y = BuiltinOption(b, y); anyCombat = true end
    end
    if not anyCombat then
        local t = Text("GameFontHighlightSmall", "This version of the game doesn't offer these settings.", "TOPLEFT", L + 8, y)
        t:SetTextColor(0.6, 0.6, 0.6)
        y = y - 22
    end
    EndPage(blizzPage, y)

    -----------------------------------------------------------------------
    -- Buffs (scrolls)
    -----------------------------------------------------------------------
    local buffPage = NewPage("Buffs", "Tendwell")
    PageHeader("Buffs", "Who gets which buff. Left-click a box to change it, right-click to go back.")
    local scroll = CreateFrame("ScrollFrame", nil, buffPage, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -70)
    scroll:SetPoint("BOTTOMRIGHT", -30, 8)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(W + 40, 1000)
    scroll:SetScrollChild(content)
    cur = content

    y = Section("Smart buffing", -4)
    y = Option("buffButton", "Show the buff button",
        "Shows what's missing next and casts it when clicked: rez first, then missing buffs, then ones running out. Shift-drag to move. Your key works even when it's hidden.", y)
    y = Option("clickBadges", "Click badges to cast",
        "Left-click the badge on a portrait to fix that person. Right-click it to change their buff.", y)
    y = Option("groupBuffs", "Use group versions in a group",
        "Gift of the Wild, Prayer of Fortitude, Greater Blessings and so on, when you know them. They cost reagents.", y)

    local classTop = y - 8
    local viewClass = MyClass()
    local classHdr = Text("GameFontNormalLarge", "Buffs for", "TOPLEFT", L, classTop)
    local classPicker = Cycler(240,
        function() local t = {} for _, c in ipairs(CLASS_ORDER) do if BUFF_SLOTS[c] then t[#t + 1] = c end end return t end,
        function() return viewClass end,
        function(v) viewClass = v; UI.ShowClassBuffs() end,
        function(v)
            local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[v]
            local nm = (cc and cc.WrapTextInColorCode) and cc:WrapTextInColorCode(ClassName(v)) or ClassName(v)
            return nm .. (v == MyClass() and "  (this character)" or "")
        end,
        "LEFT", classHdr, "RIGHT", 12, 0)
    Tip(classPicker, "Which class", "Each class keeps its own buff settings, so you can set up your other characters from here.")
    local rule = content:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.25)
    rule:SetSize(W, 1)
    rule:SetPoint("TOPLEFT", L, classTop - 24)

    local classFrames = {}
    local function BuildClass(cls)
        local f = CreateFrame("Frame", nil, content)
        f:SetPoint("TOPLEFT", 0, classTop - 34)
        f:SetWidth(W + 40)
        cur = f
        local yy = 0
        for _, slot in ipairs(BUFF_SLOTS[cls]) do
            local kindText = slot.kind == "unit" and "choose for each class" or slot.kind == "self" and "on you" or "on your weapon"
            local h = Text("GameFontNormal", slot.label, "TOPLEFT", L + 4, yy)
            local k = Text("GameFontDisableSmall", kindText, "LEFT", h, "RIGHT", 8, 0)
            yy = yy - 18
            if slot.help then
                local hp = Text("GameFontHighlightSmall", slot.help, "TOPLEFT", L + 8, yy)
                hp:SetWidth(W - 20)
                hp:SetTextColor(0.7, 0.7, 0.7)
                yy = yy - (hp:GetStringHeight() > 14 and 30 or 18)
            end
            local cfg = Cfg(slot)
            local function Label(v)
                local txt = PickLabel(slot, v)
                local ch = ChoiceById(slot, v)
                if ch and not ChoiceKnown(ch) then txt = "|cff888888" .. txt .. (ch.item and " (none in bags)" or " (not learned)") .. "|r" end
                if v == "none" then txt = "|cff999999Off|r" end
                if v == "class" then txt = "|cff999999Same as class|r" end
                return txt
            end
            if slot.kind == "unit" then
                local cells = {}
                for _, c in ipairs(CLASS_ORDER) do cells[#cells + 1] = c end
                cells[#cells + 1] = "TANK"
                cells[#cells + 1] = "HEALER"
                for i, c in ipairs(cells) do
                    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
                    local x, cy = L + 8 + col * 300, yy - row * 26
                    local nm
                    if c == "TANK" then nm = "|cffffd100The tank|r"
                    elseif c == "HEALER" then nm = "|cff66ff99The healer|r"
                    else
                        local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[c]
                        nm = (cc and cc.WrapTextInColorCode) and cc:WrapTextInColorCode(ClassName(c)) or ClassName(c)
                    end
                    Text("GameFontHighlight", nm, "TOPLEFT", x, cy - 4)
                    Cycler(180,
                        function()
                            local t = {}
                            if c == "TANK" or c == "HEALER" then t[1] = "class" end
                            for _, ch in ipairs(slot.choices) do
                                if c == "TANK" or c == "HEALER" or not Blocked(slot, c, ch.id) then t[#t + 1] = ch.id end
                            end
                            t[#t + 1] = "none"
                            return t
                        end,
                        function() return cfg[c] end,
                        function(v) cfg[c] = v end,
                        Label, "TOPLEFT", f, "TOPLEFT", x + 100, cy)
                end
                yy = yy - math.ceil(#cells / 2) * 26 - 16
            else
                Text("GameFontHighlight", slot.kind == "weapon" and (slot.slot == 17 and "Off hand" or "Main hand") or "You",
                    "TOPLEFT", L + 8, yy - 4)
                Cycler(220,
                    function() local t = {} for _, ch in ipairs(slot.choices) do t[#t + 1] = ch.id end t[#t + 1] = "none" return t end,
                    function() return cfg.self end,
                    function(v) cfg.self = v end,
                    Label, "TOPLEFT", f, "TOPLEFT", L + 108, yy)
                yy = yy - 40
            end
        end
        local reset = Button("Reset " .. ClassName(cls) .. " to smart defaults", 260, "TOPLEFT", f, "TOPLEFT", L + 4, yy)
        reset:SetScript("OnClick", function()
            for _, slot in ipairs(BUFF_SLOTS[cls]) do db.classBuffs[slot.key] = nil end
            classFrames[cls]:Hide(); classFrames[cls] = nil
            UI.ShowClassBuffs()
            AfterChange()
        end)
        f:SetHeight(-yy + 34)
        return f
    end

    -- People with their own pick, and extra buffs: shared by all classes
    local shared = CreateFrame("Frame", nil, content)
    shared:SetWidth(W + 40)
    cur = shared
    local sy = Section("People with their own pick", 0)
    local nobody = Text("GameFontHighlightSmall", "Nobody yet. Right-click someone's portrait > Tendwell buffs to give just them something different.", "TOPLEFT", L + 8, sy)
    nobody:SetWidth(W - 20)
    nobody:SetTextColor(0.7, 0.7, 0.7)
    local personRows = {}
    local function RefreshPeople()
        local list = {}
        for name, picks in pairs(db.personal or {}) do
            for key, v in pairs(picks) do
                local cls, id = key:match("^(%u+):(.+)$")
                for _, slot in ipairs(BUFF_SLOTS[cls] or {}) do
                    if slot.id == id then list[#list + 1] = { name = name, slot = slot, value = v, key = key } end
                end
            end
        end
        table.sort(list, function(a, b) return a.name < b.name end)
        nobody:SetShown(#list == 0)
        for i = 1, math.max(#list, #personRows) do
            local row = personRows[i]
            if not row and list[i] then
                row = CreateFrame("Frame", nil, shared)
                row:SetSize(W - 10, 22)
                row:SetPoint("TOPLEFT", L + 8, sy - (i - 1) * 24)
                row.del = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
                row.del:SetText("X"); row.del:SetSize(22, 20); row.del:SetPoint("LEFT")
                row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
                row.text:SetPoint("LEFT", row.del, "RIGHT", 8, 0)
                personRows[i] = row
            end
            local e = list[i]
            if e then
                row.text:SetText("|cffffffff" .. e.name .. "|r   " .. e.slot.label .. ": |cffffd100" .. PickLabel(e.slot, e.value)
                    .. "|r   |cff888888" .. ClassName(e.slot.caster) .. "|r")
                row.del:SetScript("OnClick", function()
                    db.personal[e.name][e.key] = nil
                    if next(db.personal[e.name]) == nil then db.personal[e.name] = nil end
                    AfterChange()
                end)
                row:Show()
            elseif row then
                row:Hide()
            end
        end
        shared.peopleHeight = 30 + math.max(#list, 1) * 24
        if UI.LayoutBuffs then UI.LayoutBuffs() end
    end
    refreshers[#refreshers + 1] = RefreshPeople

    local extras = CreateFrame("Frame", nil, shared)
    extras:SetSize(W + 40, 400)
    cur = extras
    local ey = Section("Extra buffs to watch", 0)
    local eh = Text("GameFontHighlightSmall", "Anything else you want a badge for. Type the buff name; separate names with commas if any one of them counts.", "TOPLEFT", L + 8, ey)
    eh:SetWidth(W - 20)
    eh:SetTextColor(0.7, 0.7, 0.7)
    ey = ey - 22
    local rows = {}
    local MAXROWS = 8
    for i = 1, MAXROWS do
        local row = CreateFrame("Frame", nil, extras)
        row:SetSize(W - 10, 20)
        row:SetPoint("TOPLEFT", L + 8, ey - (i - 1) * 24)
        row.del = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.del:SetText("X"); row.del:SetSize(22, 20); row.del:SetPoint("LEFT")
        row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        row.text:SetPoint("LEFT", row.del, "RIGHT", 8, 0)
        row.text:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        rows[i] = row
    end
    local addBox = Box(240)
    local function RefreshExtras()
        local n = 0
        for i = 1, MAXROWS do
            local row, g = rows[i], db.buffs[i]
            if g then
                n = n + 1
                local tags = (g.mine and "  |cff88ccff[only mine]|r" or "") .. (g.self and "  |cff88ccff[only on me]|r" or "")
                row.text:SetText(table.concat(g, " / ") .. tags)
                row.del:SetScript("OnClick", function()
                    table.remove(db.buffs, i)
                    RefreshExtras()
                    AfterChange()
                end)
                row:Show()
            else
                row:Hide()
            end
        end
        addBox:ClearAllPoints()
        addBox:SetPoint("TOPLEFT", extras, "TOPLEFT", L + 14, ey - n * 24 - 6)
    end
    refreshers[#refreshers + 1] = RefreshExtras
    local function DoAdd(flag)
        local text = strtrim(addBox:GetText() or "")
        if text == "" then return end
        if #db.buffs >= MAXROWS then Print("that's the most extra buffs - remove one first") return end
        AddGroup(text, flag)
        addBox:SetText("")
        addBox:ClearFocus()
        RefreshExtras()
    end
    addBox:SetScript("OnEnterPressed", function() DoAdd() end)
    local b1 = Button("Add", 60, "LEFT", addBox, "RIGHT", 8, 0)
    b1:SetScript("OnClick", function() DoAdd() end)
    local b2 = Button("Only mine", 90, "LEFT", b1, "RIGHT", 4, 0)
    b2:SetScript("OnClick", function() DoAdd("mine") end)
    Tip(b2, "Only mine", "Only counts if you cast it.")
    local b3 = Button("Only on me", 90, "LEFT", b2, "RIGHT", 4, 0)
    b3:SetScript("OnClick", function() DoAdd("self") end)
    Tip(b3, "Only on me", "Only checked on you, not the group.")

    function UI.LayoutBuffs()
        local f = classFrames[viewClass]
        if not f then return end
        shared:ClearAllPoints()
        shared:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -16)
        extras:ClearAllPoints()
        extras:SetPoint("TOPLEFT", shared, "TOPLEFT", 0, -(shared.peopleHeight or 54) - 16)
        content:SetHeight(-classTop + 34 + f:GetHeight() + 16 + (shared.peopleHeight or 54) + 16 + 300)
    end

    function UI.ShowClassBuffs()
        for _, fr in pairs(classFrames) do fr:Hide() end
        if not classFrames[viewClass] then classFrames[viewClass] = BuildClass(viewClass) end
        classFrames[viewClass]:Show()
        UI.LayoutBuffs()
        for _, fn in ipairs(refreshers) do try(fn) end
    end

    -----------------------------------------------------------------------
    -- Register pages
    -----------------------------------------------------------------------
    local pages = { home, framesPage, alertsPage, combatPage, classPage, blizzPage, buffPage }
    local function RefreshPanel()
        if not classFrames[viewClass] then UI.ShowClassBuffs() return end
        for _, f in ipairs(refreshers) do try(f) end
    end
    for _, p in ipairs(pages) do p:SetScript("OnShow", RefreshPanel) end
    -- A Test all button on every settings page: opens the add-on checkup and starts it (TendwellCheckup.lua).
    if DevVulxCheckup and DevVulxCheckup.AddButton then
        for _, p in ipairs(pages) do pcall(DevVulxCheckup.AddButton, p, "TOPRIGHT", -12, -10) end
    end
    UI.RefreshPanel = function()
        for _, p in ipairs(pages) do if p:IsVisible() then RefreshPanel() return end end
    end

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(home, "Tendwell")
        if Settings.RegisterCanvasLayoutSubcategory then
            Settings.RegisterCanvasLayoutSubcategory(category, framesPage, "Frames")
            Settings.RegisterCanvasLayoutSubcategory(category, alertsPage, "Alerts")
            Settings.RegisterCanvasLayoutSubcategory(category, combatPage, "Combat")
            UI.classCategory = Settings.RegisterCanvasLayoutSubcategory(category, classPage, "Class")
            UI.blizzCategory = Settings.RegisterCanvasLayoutSubcategory(category, blizzPage, "Blizzard")
            UI.buffCategory = Settings.RegisterCanvasLayoutSubcategory(category, buffPage, "Buffs")
        end
        Settings.RegisterAddOnCategory(category)
        UI.category = category
    elseif InterfaceOptions_AddCategory then
        for _, p in ipairs(pages) do InterfaceOptions_AddCategory(p) end
    end
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------
local ICON = "Interface\\Icons\\Spell_Holy_HolyBolt"

local function PlaceMinimapButton(btn)
    local angle = math.rad(db.minimapAngle or 200)
    local radius = (Minimap:GetWidth() / 2) + 10
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

function UI.BuildMinimapButton()
    if UI.minimapButton or not Minimap then return end
    local btn = CreateFrame("Button", "TendwellMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    btn.icon = icon

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    btn:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            RunTest()
        elseif IsShiftKeyDown() and DevVulxCheckup then
            DevVulxCheckup.Show()
        else
            UI.ToggleSettings()
        end
    end)
    btn:SetScript("OnMouseDown", function() icon:SetPoint("TOPLEFT", 8, -7) end)
    btn:SetScript("OnMouseUp", function() icon:SetPoint("TOPLEFT", 7, -6) end)

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function(me)
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            cx, cy = cx / scale, cy / scale
            db.minimapAngle = math.deg((math.atan2 or math.atan)(cy - my, cx - mx)) % 360
            PlaceMinimapButton(me)
        end)
        GameTooltip:Hide()
    end)
    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        icon:SetPoint("TOPLEFT", 7, -6)
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local v = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or ""
        GameTooltip:AddDoubleLine("Tendwell", v, 1, 0.82, 0, 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Left-click: settings (click again to close)", 1, 1, 1)
        GameTooltip:AddLine("Right-click: test", 1, 1, 1)
        GameTooltip:AddLine("Shift-click: debug (add-on checkup)", 1, 1, 1)
        GameTooltip:AddLine("Drag: move this button", 1, 1, 1)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", GameTooltip_Hide)

    UI.minimapButton = btn
    PlaceMinimapButton(btn)
    UI.UpdateMinimap()
end

function UI.UpdateMinimap()
    local btn = UI.minimapButton
    if not btn then return end
    if db.minimap then btn:Show() else btn:Hide() end
end

---------------------------------------------------------------------------
-- Buff button: casts the next missing buff (out of combat). Bind a key to it in
-- Options > Keybindings > Tendwell.
---------------------------------------------------------------------------
function UI.BuildBuffButton()
    if UI.buffButton or InCombatLockdown() then return end
    local b = CreateFrame("Button", "TendwellBuffButton", UIParent, "SecureActionButtonTemplate")
    b:SetSize(36, 36)
    b:SetFrameStrata("MEDIUM")
    b:SetMovable(true)
    b:SetClampedToScreen(true)
    b:RegisterForClicks("AnyUp", "AnyDown") -- AnyDown lets a key binding fire on press
    b:RegisterForDrag("LeftButton")
    local pos = db.buffButtonPos
    if pos then
        b:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        b:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
    end

    local edge = b:CreateTexture(nil, "BACKGROUND")
    edge:SetColorTexture(0, 0, 0, 1)
    edge:SetPoint("TOPLEFT", -2, 2)
    edge:SetPoint("BOTTOMRIGHT", 2, -2)
    local gold = b:CreateTexture(nil, "BORDER")
    gold:SetColorTexture(1, 0.82, 0, 1)
    gold:SetPoint("TOPLEFT", -1, 1)
    gold:SetPoint("BOTTOMRIGHT", 1, -1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.label:SetPoint("TOP", b, "BOTTOM", 0, -4)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("TOPRIGHT", 4, 4)

    b:SetScript("OnDragStart", function(self)
        if IsShiftKeyDown() and not InCombatLockdown() then self:StartMoving() end
    end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p1, _, p2, x, y = self:GetPoint()
        db.buffButtonPos = { p1, p2, x, y }
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        local a = self.action
        if a then
            GameTooltip:AddLine("Cast " .. (a.label or "?"), 1, 1, 1)
            GameTooltip:AddLine("on " .. a.who, 0.8, 0.8, 0.8)
            if a.more > 0 then GameTooltip:AddLine(a.more .. " more after this", 1, 0.82, 0) end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click, or press your Tendwell key", 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Right-click to change this person's buff", 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Shift-drag to move", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("PostClick", function(self, mouse)
        if mouse == "RightButton" and self.action and self.action.unit then
            UI.OpenPersonMenu(self, self.action.unit)
        end
    end)
    b:Hide()
    UI.buffButton = b
end

---------------------------------------------------------------------------
-- Paladin aura check: when another paladin joins, one click drops your aura
-- for a moment so theirs shows, then one click runs a different one.
-- (Auras don't stack, and the game only shows one of two matching auras.)
---------------------------------------------------------------------------
local function AuraSlot()
    if MyClass() ~= "PALADIN" then return end
    for _, sl in ipairs(BUFF_SLOTS.PALADIN) do
        if sl.id == "aura" then return sl end
    end
end

local function MyAuraChoice(slot)
    for _, c in ipairs(slot.choices) do
        if FindAuraByName("player", c.single, "HELPFUL|PLAYER") then return c end
    end
end

local function OtherPaladins()
    local list = {}
    for _, u in ipairs(GroupUnits()) do
        if not UnitIsUnit(u, "player") and ClassOf(u) == "PALADIN" then
            local guid = safe(UnitGUID(u))
            if guid then list[guid] = UnitName(u) or "?" end
        end
    end
    return list
end

local seenPaladins = {}

function UI.BuildAuraCheck()
    if UI.auraCheck or InCombatLockdown() then return end
    local f = CreateFrame("Frame", "TendwellAuraCheck", UIParent, "BackdropTemplate")
    f:SetSize(300, 112)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p1, _, p2, x, y = self:GetPoint()
        db.auraCheckPos = { p1, p2, x, y }
    end)
    local pos = db.auraCheckPos
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else f:SetPoint("CENTER", UIParent, "CENTER", 0, 120) end
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
                        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
                        tile = true, tileSize = 32, edgeSize = 24,
                        insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    end

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 16, -14)
    f.title:SetText("Aura check")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() if not InCombatLockdown() then f:Hide() end end)

    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOPLEFT", 16, -34)
    f.text:SetPoint("TOPRIGHT", -16, -34)
    f.text:SetJustifyH("LEFT")
    f.text:SetJustifyV("TOP")
    f.text:SetHeight(36)

    local b = CreateFrame("Button", "TendwellAuraCheckButton", f, "SecureActionButtonTemplate,UIPanelButtonTemplate")
    b:SetSize(200, 24)
    b:SetPoint("BOTTOM", 0, 14)
    b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")   -- 2.7.13: casts whichever way the game is set (key down or up)
    f.button = b
    b:SetScript("PostClick", function()
        if f.stage == "check" then
            f.stage = "waiting"
            b:SetText("Checking...")
            C_Timer.After(0.8, function() try(UI.AuraCheckResult) end)
        elseif f.stage == "run" then
            f.stage = "done"
            C_Timer.After(0.3, function()
                auraCheckBusy = false
                if not InCombatLockdown() then f:Hide() end
            end)
        elseif f.stage == "close" then
            auraCheckBusy = false
            if not InCombatLockdown() then f:Hide() end
        end
    end)
    f:SetScript("OnHide", function() auraCheckBusy = false end)
    f:Hide()
    UI.auraCheck = f
end

function UI.ShowAuraCheck(names)
    local slot = AuraSlot()
    if not slot or InCombatLockdown() then return end
    UI.BuildAuraCheck()
    local f = UI.auraCheck
    if not f then return end
    local who = table.concat(names, " and ")
    local mine = MyAuraChoice(slot)
    f.stage = "check"
    auraCheckBusy = true
    if mine then
        f.text:SetText(who .. (#names > 1 and " are paladins" or " is a paladin") ..
            " too. Click to drop your " .. mine.single .. " for a moment and see what they run.")
        SetSecureAction(f.button, { type = "cancelaura", spell = mine.single, unit = "player" })
    else
        f.text:SetText(who .. (#names > 1 and " are paladins" or " is a paladin") .. " too. Click to see what they run.")
        SetSecureAction(f.button, nil)
    end
    f.button:SetText("Check auras")
    f:Show()
end

function UI.AuraCheckResult()
    local f, slot = UI.auraCheck, AuraSlot()
    if not f or not slot or InCombatLockdown() then auraCheckBusy = false return end
    local taken = AurasOthersRun(slot)
    local ch = ResolveFree(slot, (PickFor(slot, "player")), "PALADIN", taken)
    local parts = {}
    for _, c in ipairs(slot.choices) do
        if taken[c.id] then parts[#parts + 1] = taken[c.id] .. " is running " .. c.single end
    end
    local msg
    if ch and #parts > 0 then
        msg = "Running " .. ch.single .. " because " .. table.concat(parts, " and ") .. "."
    elseif ch then
        msg = "No other aura found. Running " .. ch.single .. "."
    else
        msg = table.concat(parts, " and ") .. ". Every aura you know is already covered."
    end
    -- remember these so the regular reminder doesn't repeat them
    auraNotice = auraNotice or {}
    for _, c in ipairs(slot.choices) do auraNotice[c.id] = taken[c.id] end
    f.text:SetText(msg)
    Print(msg)
    ScreenText(msg, 1, 0.82, 0)
    if ch then
        f.stage = "run"
        SetSecureAction(f.button, { type = "spell", spell = ch.single, unit = "player" })
        f.button:SetText("Run " .. ch.single)
    else
        f.stage = "close"
        SetSecureAction(f.button, nil)
        f.button:SetText("OK")
    end
end

function UI.ShowAuraCheckAll()
    if not db.auraCheck then return end
    local names = {}
    for _, n in pairs(OtherPaladins()) do names[#names + 1] = n end
    if #names > 0 then UI.ShowAuraCheck(names) end
end

-- Called when the group changes: offer the check once per newly seen paladin
function UI.CheckNewPaladins()
    if not db.auraCheck or not AuraSlot() then return end
    local now, fresh = OtherPaladins(), {}
    for guid, name in pairs(now) do
        if not seenPaladins[guid] then fresh[#fresh + 1] = name end
    end
    seenPaladins = now
    if #fresh == 0 then return end
    if InCombatLockdown() then UI.auraCheckAfterCombat = true return end
    UI.ShowAuraCheck(fresh)
end

-- Also listed in the game's AddOns menu on the minimap (the little compartment button),
-- so settings can still be reached when the minimap button is turned off.
function Tendwell_OnAddonCompartmentClick(_, button)
    if button == "RightButton" then RunTest() else UI.ToggleSettings() end
end

-- Click Casting opens behind the Settings window, so close Settings first
function UI.OpenClickCasting()
    if InCombatLockdown() then Print("Click Casting opens after combat") return end
    if SettingsPanel and SettingsPanel:IsShown() then
        if SettingsPanel.Close then pcall(SettingsPanel.Close, SettingsPanel, true) end
        if SettingsPanel:IsShown() and HideUIPanel then pcall(HideUIPanel, SettingsPanel) end
        if SettingsPanel:IsShown() then SettingsPanel:Hide() end
    end
    C_Timer.After(0.1, function()
        local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
        if not ClickBindingFrame and load then pcall(load, "Blizzard_ClickBindingUI") end
        if ClickBindingFrame and ClickBindingFrame:IsShown() then return end
        if ToggleClickBindingFrame then pcall(ToggleClickBindingFrame) end
        if ClickBindingFrame and not ClickBindingFrame:IsShown() then
            if ShowUIPanel then pcall(ShowUIPanel, ClickBindingFrame) end
            if not ClickBindingFrame:IsShown() then ClickBindingFrame:Show() end
        end
        if not (ClickBindingFrame and ClickBindingFrame:IsShown()) then
            Print("couldn't open Click Casting here - find it in your Spellbook (Click Casting button) or the game menu")
        end
    end)
end

-- Minimap button and add-on button: click once to open settings, click again to close them,
-- like every other add-on's button.
function UI.ToggleSettings()
    local panel = SettingsPanel or InterfaceOptionsFrame
    if panel and panel:IsShown() then
        if HideUIPanel then HideUIPanel(panel) else panel:Hide() end
        return
    end
    UI.OpenSettings()
end

function UI.OpenSettings()
    if not UI.panel then try(UI.BuildSettings) end
    if InCombatLockdown() then Print("settings open after combat") return end
    if Settings and Settings.OpenToCategory and UI.category then
        local id = UI.category.GetID and UI.category:GetID() or UI.category.ID
        Settings.OpenToCategory(id)
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(UI.panel)
        InterfaceOptionsFrame_OpenToCategory(UI.panel)
    end
end

---------------------------------------------------------------------------
-- Slash commands: /tw
---------------------------------------------------------------------------
local function OnOff(v) return v and "|cff00ff00on|r" or "|cffff0000off|r" end

local TOGGLES = {
    chat = "chat", screen = "screen", sound = "sound", glow = "debuffGlow",
    badges = "buffBadges", trade = "dragTrade", aggro = "aggro", range = "rangeFade",
    hots = "hots", deaths = "deaths", curetip = "cureTip", minimap = "minimap",
    buffbutton = "buffButton", badgeclick = "clickBadges",
    threat = "threatWarn", lostaggro = "lostAggro", potions = "potionButtons",
}

local function ShowHelp()
    Print("commands (or type /tw for the settings screen):")
    Print("/tw list - buffs being watched")
    Print("/tw add Name, Other Name - watch a buff (any one of the names counts)")
    Print("/tw addmine Name - watch a buff that only counts if you cast it")
    Print("/tw addself Name - watch a buff that only goes on you")
    Print("/tw remove 2 - stop watching group 2 from the list")
    Print("/tw warn 60 - seconds of warning before a buff runs out")
    Print("/tw tank Name - who the tank is, if roles aren't set (/tw tank me, /tw tank clear)")
    Print("/tw aggrotest - after each fight, report whether aggro could be read")
    Print("/tw chat | screen | sound | glow | badges | trade | aggro | range | hots | deaths | curetip | minimap | buffbutton | badgeclick | threat | lostaggro | potions - toggle each")
    Print("/tw test - preview everything on your frames for 6 seconds")
    Print("/tw version - which version you have")
    Print("/tw click - open Click Casting")
    Print("/tw reset - put your class's buffs back to smart defaults")
end

function AddGroup(rest, flag)
    local group = {}
    for piece in rest:gmatch("[^,]+") do
        local name = strtrim(piece)
        if name ~= "" then group[#group + 1] = name end
    end
    if #group == 0 then Print("give a buff name, e.g. /tw add Blessing of Might") return end
    if flag then group[flag] = true end
    table.insert(db.buffs, group)
    Print("now watching: " .. table.concat(group, " / ") .. (flag and (" (" .. flag .. ")") or ""))
    wipe(buffState)
    try(CheckBuffs)
end

function RunTest()
    if InCombatLockdown() then Print("the test runs after combat") return end
    HookFrames()
    for _, ov in pairs(hooked) do
        ov.glow.tex:SetVertexColor(0.2, 0.6, 1)
        ov.glow.testing = true; ShowAnim(ov.glow)
        if ov.aggro then ov.aggro.tex:SetVertexColor(1, 0, 0); ov.aggro.tex:SetAlpha(1); ov.aggro.testing = true; ShowAnim(ov.aggro) end
        if ov.lowhp then ov.lowhp.tex:SetVertexColor(1, 0, 0, 1); ov.lowhp.testing = true; ShowAnim(ov.lowhp) end
        if ov.mana then ov.mana:SetVertexColor(1, 1, 1, 1); ov.manaTesting = true end
        ov.badge.testing = true
        SetBadge(ov, "missing", 134400)
        if ov.hots then
            for i = 1, 3 do
                local b = ov.hots[i]
                b.testing = true
                b.icon:SetTexture(SpellIcon("Rejuvenation") or 134400)
                b.cd:SetCooldown(GetTime(), 6 * i)
                b:Show()
            end
        end
    end
    ScreenText("Tendwell test: Cure: You", 0.2, 0.6, 1)
    if UI.CH and UI.CH.Test then UI.CH.Test(6) end
    Ping("debuff")
    C_Timer.After(2, function() lastSound.buff = nil; Ping("buff") end)
    C_Timer.After(4, function() lastSound.aggro = nil; Ping("aggro") end)
    C_Timer.After(6, function()
        for _, ov in pairs(hooked) do
            for _, h in ipairs({ ov.glow, ov.aggro, ov.badge, ov.lowhp }) do
                if h then h.testing = nil; h.anim:Stop(); h:Hide() end
            end
            if ov.mana then ov.manaTesting = nil; ov.mana:SetVertexColor(1, 1, 1, 0) end
            if ov.hots then
                for _, b in ipairs(ov.hots) do b.testing = nil; b:Hide() end
            end
        end
        RefreshAll()
    end)
end

SLASH_TENDWELL1 = "/tw"
SLASH_TENDWELL2 = "/tendwell"
SlashCmdList.TENDWELL = function(msg)
    local cmd, rest = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()

    if cmd == "list" then
        if #db.buffs == 0 then Print("no buffs watched. /tw add Name") return end
        for i, g in ipairs(db.buffs) do
            local tags = (g.mine and " [mine]" or "") .. (g.self and " [self]" or "")
            local known = false
            for _, n in ipairs(g) do if KnowsSpell(n) then known = true end end
            Print(i .. ". " .. table.concat(g, " / ") .. tags .. (known and "" or " |cff888888(not learned yet)|r"))
        end
    elseif cmd == "add" then AddGroup(rest)
    elseif cmd == "addmine" then AddGroup(rest, "mine")
    elseif cmd == "addself" then AddGroup(rest, "self")
    elseif cmd == "remove" then
        local n = tonumber(rest)
        if n and db.buffs[n] then
            local g = table.remove(db.buffs, n)
            Print("stopped watching: " .. table.concat(g, " / "))
            wipe(buffState)
            RefreshAll()
        else
            Print("use /tw list to see the numbers")
        end
    elseif cmd == "warn" then
        local n = tonumber(rest)
        if n and n >= 0 then db.warnSeconds = n; Print("warning " .. n .. " seconds before buffs run out") end
    elseif cmd == "tank" then
        local name = strtrim(rest or "")
        if name == "" then
            Print("tank: " .. (db.tank or "from group roles"))
        elseif name:lower() == "clear" then
            db.tank = nil; Print("tank cleared - using group roles")
        else
            if name:lower() == "me" then name = UnitName("player") end
            db.tank = name; Print("tank set to " .. name)
        end
    elseif cmd == "aggrotest" then
        db.aggroReport = not db.aggroReport
        Print("aggro report after each fight " .. OnOff(db.aggroReport))
        if db.aggroReport and not KnownTank() then
            Print("no tank known yet - set roles in the group or use /tw tank Name")
        end
    elseif cmd == "debug" then
        db.debug = not db.debug; Print("debug " .. OnOff(db.debug))
    elseif TOGGLES[cmd] then
        local key = TOGGLES[cmd]
        db[key] = not db[key]
        Print(cmd .. " " .. OnOff(db[key]))
        UI.UpdateMinimap()
        RefreshAll()
    elseif cmd == "test" then
        RunTest()
    elseif cmd == "version" or cmd == "v" then
        local v = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "?"
        Print("version " .. v)
    elseif cmd == "click" or cmd == "clickcast" then
        UI.OpenClickCasting()
    elseif cmd == "reset" then
        local _, class = UnitClass("player")
        for _, slot in ipairs(BUFF_SLOTS[class] or {}) do db.classBuffs[slot.key] = nil end
        wipe(buffState)
        Print("buffs for your class reset to smart defaults (personal picks kept)")
        RefreshAll()
    elseif cmd == "" or cmd == "config" or cmd == "options" then
        UI.OpenSettings()
    else
        ShowHelp()
        local parts = {}
        for word, key in pairs(TOGGLES) do parts[#parts + 1] = word .. " " .. OnOff(db[key]) end
        table.sort(parts)
        Print(table.concat(parts, ", "))
        Print("tank: " .. (db.tank or "from group roles"))
    end
end

---------------------------------------------------------------------------
-- For the add-on checkup (TendwellCheckup.lua): the pieces it tries one at a time.
---------------------------------------------------------------------------
TendwellInternals = {
    UI = UI, CH = CH, db = function() return db end, hooked = hooked,
    CollectFrames = CollectFrames, HookFrames = HookFrames, RefreshAll = RefreshAll, UpdateUnit = UpdateUnit,
    UpdateVitals = UpdateVitals, UpdateRange = UpdateRange, CheckBuffs = CheckBuffs, CheckDeaths = CheckDeaths,
    FastTick = FastTick, ReportMana = ReportMana, Probe = Probe, GroupUnits = GroupUnits, NeedsFor = NeedsFor,
    KnownTank = KnownTank, ClickBindings = ClickBindings, KnownCures = KnownCures, ReagentNeeds = ReagentNeeds,
    RunTest = RunTest, MyClass = MyClass, InGroup = InGroup, InBear = InBear, KnowsSpell = KnowsSpell, IsHealer = IsHealer,
}

---------------------------------------------------------------------------
-- 2.11.12: enemy nameplates colored by who the mob is on, in a group.
--   green = on you, orange = on you but someone is close to pulling it, pulsing red = on someone in your group.
-- These stay Blizzard's own nameplates: a tint is laid over the filled part of the game's health bar, and nothing
-- of the game's is changed, so names, cast bars and other nameplate add-ons are left alone.
-- When the game hides who a mob is on, the nameplate keeps its normal color.
-- 2.11.13: works in every form, unless somebody else is the group's tank. And the game's own red aggro flare is put away on
-- nameplates we color: for anyone it doesn't count as a tank, that flare goes red when the mob is on YOU, the opposite of ours.
-- 2.11.14: the target frame too. The game's glow there (and the box with your threat %) goes red when the mob is on YOU, so while
-- ours is on, theirs is see-through and the name strip, glow and box get our colors. Works with enemy nameplates turned off.
-- 2.11.15: the name over their head gets the color too, and only mobs your group is fighting wear a nameplate. The game's own
-- "only in combat" choice for nameplates doesn't work in Forever, so Tendwell turns enemy nameplates on when a group fight starts
-- and off after it (never if you had them on yourself), and during the fight everybody else's shows only the plain name.
-- The setting can't be changed once a fight has locked the interface, so it's done the moment the fight starts.
-- 2.13.0: what the colors mean follows what you're doing (P.Mode):
--   tank  as above. Also druids, warriors and paladins in a party where nobody is marked as the tank.
--   dps   turned around: green = on someone else, orange = you're close to pulling it, pulsing red = on you.
--   heal  mobs are left alone. Party members instead: orange = close to pulling a mob off the tank, pulsing red = it's on them,
--         on the names over their heads and on their portraits. The game locks friendly nameplates in dungeons and raids, so
--         there it's the portraits only. With nobody marked as the tank there's nothing to compare with, so it says so once.
-- 2.13.2, tanking in a party: the mob closest to slipping is always orange, however far off that is, as long as two or more are on you. With one,
-- or when the game hides the percents, orange still means 80%. As you pick that one up, the orange moves to the next. Another mob has to be 3 points closer to take it over, so it does not
-- flicker. The chime is only for the 80%, never for the orange moving. Raids don't have this part: too many people to ask about.
-- In the code "me" / "close" / "mate" are simply green / orange / pulsing red. A chime (Media\Chime.ogg) goes with orange.
-- Debugging: UI.Plates.Report(), in "Test all" and the Debug report. It ends with the last color changes and the form you were in.
---------------------------------------------------------------------------
(function()     -- its own function: this file is at the game's limit of 200 local names
    local P = { heal = {}, seen = { me = 0, close = 0, mate = 0, hidden = 0, nobar = 0 } }
    UI.Plates = P
    local COLOR = { me = { 0.20, 0.90, 0.30 }, close = { 1, 0.58, 0.05 }, mate = { 1, 0.08, 0.08 } }
    local CLOSE_ON, CLOSE_OFF = 80, 70      -- percent of a pull: orange comes on at the first and goes off below the second
    local LEAD = 3                          -- points another mob has to be ahead by to become the next to slip
    local hot, nextUp, nextPct = {}, nil, nil   -- tanking: units past the 80% line; the one that's next to slip, and how close it is
    local GRACE = 4                         -- seconds the colors stay after you leave Bear Form mid-fight (a potion, a heal)
    local tints = setmetatable({}, { __mode = "k" })    -- the game's health bar -> our tint
    local shown, state = {}, {}             -- nameplate unit -> tint, and what it says
    local mates, tankedAt, previewUntil = {}, nil, nil
    local otherTank = false                 -- somebody else in the group is its tank
    local recent = {}                       -- the last color changes, for the Debug report
    local flares = setmetatable({}, { __mode = "k" })   -- nameplates whose game flare we've put away
    local FLARE = { "aggroHighlightBase", "aggroHighlightAdditive", "aggroFlash" }

    -- The game's flare. It only shows or hides its pieces when the threat changes, so looking on every tick keeps it away.
    local function HideFlare(unit)
        local plate = C_NamePlate.GetNamePlateForUnit(unit)
        local uf = plate and plate.UnitFrame
        if not uf then return end
        for _, k in ipairs(FLARE) do
            local x = uf[k]
            if x and x.Hide and x:IsShown() then x:Hide(); P.seen.flare = (P.seen.flare or 0) + 1 end
        end
        flares[uf] = unit
    end
    local function GiveFlareBack(unit)
        for uf, u in pairs(flares) do
            if u == unit then
                flares[uf] = nil
                local want = uf.aggroHighlightShown
                if not isSecret(want) and want == true then
                    for i = 1, 2 do local x = uf[FLARE[i]]; if x and x.Show then x:Show() end end
                end
            end
        end
    end
    local function Note(unit, what)
        local form = GetShapeshiftFormID and safe(GetShapeshiftFormID())
        recent[#recent + 1] = date("%H:%M:%S") .. " " .. unit:gsub("nameplate", "#") .. " " .. what .. " (" .. tostring(P.mode) .. ", form " .. tostring(form or "none") .. ")"
        if #recent > 12 then table.remove(recent, 1) end
    end

    -- Orange has a sound. A new sound file only loads after the game restarts, so until then a quiet one of the game's stands in.
    local chimedAt = -99
    function P.Chime(asked)
        if not asked and (previewUntil or not db.orangeSound or not db.sound or GetTime() - chimedAt < 3) then return end
        chimedAt = GetTime()
        P.seen.chimes = (P.seen.chimes or 0) + 1
        local ok, plays = pcall(PlaySoundFile, "Interface\\AddOns\\Tendwell\\Media\\Chime.ogg", "Master")
        if ok and plays then P.seen.chime = "ours" return end
        P.seen.chime = "stand-in (restart the game for ours)"
        pcall(PlaySound, 3081, "Master")
    end
    -- Orange coming down from red is good news, so it's quiet. So is your own target when "Ease off" is about to sound anyway.
    local function MaybeChime(unit, before, what)
        if what ~= "close" or before == "mate" or P.mode ~= "dps" then return end      -- tanking has its own, in P.Who
        if P.mode == "dps" and db.threatWarn and (unit == "target" or safe(UnitIsUnit(unit, "target"))) then return end
        P.Chime()
    end

    local function HealthBar(unit)
        local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
        if not plate or (plate.IsForbidden and plate:IsForbidden()) then return end
        local uf = plate.UnitFrame
        if not uf or (uf.IsForbidden and uf:IsForbidden()) then return end
        local bar = uf.healthBar or (uf.HealthBarsContainer and uf.HealthBarsContainer.healthBar)
        if not bar or (bar.IsForbidden and bar:IsForbidden()) or not bar.GetStatusBarTexture then return end
        return bar
    end

    local function Tint(bar)
        local fill = bar:GetStatusBarTexture()
        if not fill then return end
        local t = tints[bar]
        if not t then
            t = {}
            local layer, sub = fill:GetDrawLayer()
            layer, sub = layer or "ARTWORK", math.min(6, (sub or 0) + 1)
            t.color = bar:CreateTexture(nil, layer, nil, sub)
            t.color:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
            t.flash = bar:CreateTexture(nil, layer, nil, sub + 1)       -- the pulse on red ones
            t.flash:SetColorTexture(1, 0.85, 0.6)
            t.flash:SetBlendMode("ADD")
            t.flash:SetAlpha(0)
            t.anim = t.flash:CreateAnimationGroup()
            t.anim:SetLooping("BOUNCE")
            local a = t.anim:CreateAnimation("Alpha")
            a:SetFromAlpha(0); a:SetToAlpha(0.65); a:SetDuration(0.35)
            t.color:Hide(); t.flash:Hide()
            tints[bar] = t
        end
        if t.fill ~= fill then                                          -- follows the filled part, so it shrinks with their health
            t.fill = fill
            for _, x in ipairs({ t.color, t.flash }) do x:ClearAllPoints(); x:SetAllPoints(fill) end
        end
        return t
    end

    local function Off(unit)
        local t = shown[unit]
        shown[unit], state[unit] = nil, nil
        GiveFlareBack(unit)
        if t then t.anim:Stop(); t.color:Hide(); t.flash:Hide(); t.what = nil end
    end
    function P.Clear() for unit in pairs(shown) do Off(unit) end end

    local function Paint(unit, what)
        local bar = HealthBar(unit)
        local t = bar and Tint(bar)
        if not t then P.seen.nobar = P.seen.nobar + 1; Off(unit); return end
        if shown[unit] and shown[unit] ~= t then Off(unit) end
        shown[unit], state[unit] = t, what
        HideFlare(unit)
        if t.what == what then return end
        MaybeChime(unit, t.what, what)
        t.what = what
        if not previewUntil then Note(unit, what .. (unit == nextUp and " next to slip " .. math.floor(nextPct or 0) .. "%" or "")) end
        P.seen[what] = P.seen[what] + 1
        local c = COLOR[what]
        t.color:SetVertexColor(c[1], c[2], c[3])
        t.color:Show()
        if what == "mate" then t.flash:Show(); t.anim:Play() else t.anim:Stop(); t.flash:Hide() end
    end

    -- Turning the game's enemy nameplates on for a fight and off again. db.platesByUs is saved, so a /reload mid-fight still tidies up.
    local pulled, soon = false, false       -- a fight is starting this instant; a look at new nameplates is already on its way
    local LINGER = 2                                                    -- seconds they stay after the fight, so back-to-back pulls don't flicker
    local KINDS = { { cvar = "nameplateShowEnemies", flag = "platesByUs" }, { cvar = "nameplateShowFriendlyPlayers", flag = "friendsByUs" } }
    local function PlatesFor(mobs, friends)
        local now = GetTime()
        for i, k in ipairs(KINDS) do
            local want = (i == 1 and mobs) or (i == 2 and friends) or false
            if want then k.at = now end
            if not InCombatLockdown() then
                local on = GetCVarBool(k.cvar)
                if want then
                    if on == false then
                        SetCVar(k.cvar, "1")
                        db[k.flag] = true
                        P.seen.turnedOn = (P.seen.turnedOn or 0) + 1
                        if GetCVarBool(k.cvar) == false then P.seen.refused = (P.seen.refused or 0) + 1 end
                    end
                elseif db[k.flag] and (not k.at or now - k.at > LINGER) then
                    db[k.flag] = nil
                    if on then SetCVar(k.cvar, "0") end
                end
            end
        end
    end
    P.PlatesFor = PlatesFor

    -- Somebody nobody in the group is fighting: everything but the name goes see-through, so it looks like the game's plain name.
    local PIECES = { "HealthBarsContainer", "CastBarsContainer", "AurasFrame", "ClassificationFrame", "PlayerLevelDiffFrame", "selectionHighlight" }
    local plain = {}                        -- nameplate unit -> the color a friend's name had before ours
    local bare, named = {}, {}              -- nameplate unit -> its frame: only the name showing; name colored by us
    local function PlateFrame(unit)
        local plate = C_NamePlate.GetNamePlateForUnit(unit)
        local uf = plate and not (plate.IsForbidden and plate:IsForbidden()) and plate.UnitFrame
        if uf and not (uf.IsForbidden and uf:IsForbidden()) then return uf end
    end
    local function Fade(uf, a)
        for _, k in ipairs(PIECES) do
            local x = uf[k]
            if x and x.SetAlpha then x:SetAlpha(k == "selectionHighlight" and a * 0.25 or a) end
        end
    end
    local function Strip(unit)
        local uf = PlateFrame(unit)
        if uf then bare[unit] = uf; Fade(uf, 0) end
    end
    local function Dress(unit)
        local uf = bare[unit]
        if uf then bare[unit] = nil; Fade(uf, 1) end
    end
    local function ColorName(unit, what)
        local uf = PlateFrame(unit)
        if not (uf and uf.name) then return end
        if not named[unit] and safe(UnitIsPlayer(unit)) and uf.name.GetVertexColor then
            local red, green, blue = uf.name:GetVertexColor()
            if safe(red) and safe(green) and safe(blue) then plain[unit] = { red, green, blue } end
        end
        named[unit] = uf
        local c = COLOR[what]
        if what == "mate" and math.floor(GetTime() * 2.5) % 2 == 1 then uf.name:SetVertexColor(1, 0.7, 0.55)   -- the pulse
        else uf.name:SetVertexColor(c[1], c[2], c[3]) end
    end
    local function PlainName(unit)
        local uf = named[unit]
        if not uf then return end
        named[unit] = nil
        local was = plain[unit]
        plain[unit] = nil
        if was then uf.name:SetVertexColor(was[1], was[2], was[3]) return end
        local red, green, blue = UnitSelectionColor(unit, true)
        if safe(red) and safe(green) and safe(blue) then uf.name:SetVertexColor(red, green, blue) end
    end
    -- Is anybody in the group on its list? An answer the game hides still means yes.
    local function OnList(who, mob) local v = UnitThreatSituation(who, mob); return isSecret(v) or v ~= nil end
    local function Fought(unit)
        if OnList("player", unit) then return true end
        for _, m in ipairs(mates) do if OnList(m.unit, unit) then return true end end
        return false
    end
    -- You, or somebody in the group close enough to see.
    local function Fighting()
        if pulled or safe(UnitAffectingCombat("player")) then return true end
        for _, m in ipairs(mates) do
            if safe(UnitAffectingCombat(m.unit)) and safe(UnitIsVisible(m.unit)) then return true end
        end
        return false
    end
    local function AllPlain()
        for unit in pairs(bare) do Dress(unit) end
        for unit in pairs(named) do PlainName(unit) end
    end
    P.AllPlain = AllPlain

    -- The target frame: name strip, glow and threat % box. Ours lie on top of (or under) the game's; nothing of the game's is recolored.
    local tf, tfWhat
    local function TargetParts()
        if tf then return tf end
        local F = TargetFrame
        local content, box = F and F.TargetFrameContent, F and F.TargetFrameContainer
        local main = content and content.TargetFrameContentMain
        local strip = main and main.ReputationColor
        if not strip then return end
        local t = { game = {}, ours = {} }
        local function Copy(parent, over, layer, sub, art)
            local x = parent:CreateTexture(nil, layer, nil, sub)
            x:SetAllPoints(over)
            local atlas = not art and over.GetAtlas and safe(over:GetAtlas())
            if atlas then x:SetAtlas(atlas) else x:SetTexture(art or "Interface\\TargetingFrame\\UI-StatusBar") end
            x:Hide()
            t.ours[#t.ours + 1] = x
            return x
        end
        Copy(main, strip, "BACKGROUND", 2)
        t.flash = Copy(main, strip, "BACKGROUND", 3)                    -- the pulse
        t.ours[#t.ours] = nil
        t.flash:SetBlendMode("ADD"); t.flash:SetVertexColor(1, 0.85, 0.6); t.flash:SetAlpha(0)
        t.anim = t.flash:CreateAnimationGroup()
        t.anim:SetLooping("BOUNCE")
        local a = t.anim:CreateAnimation("Alpha")
        a:SetFromAlpha(0); a:SetToAlpha(0.7); a:SetDuration(0.35)
        local glow = box and box.Flash
        if glow then t.glow = Copy(box, glow, "ARTWORK", 1); t.game[#t.game + 1] = glow end
        local num = content.TargetFrameContentContextual and content.TargetFrameContentContextual.NumericalThreat
        if num and num.bg then Copy(num, num.bg, "BACKGROUND", -1, "Interface\\TargetingFrame\\UI-StatusBar"); t.game[#t.game + 1] = num.bg end
        tf = t
        return t
    end
    local function TargetOff()
        state.target = nil
        if not tfWhat then return end
        tfWhat = nil
        tf.anim:Stop(); tf.flash:Hide()
        for _, x in ipairs(tf.ours) do x:Hide() end
        for _, x in ipairs(tf.game) do x:SetAlpha(1) end
    end
    P.TargetOff = TargetOff
    local function PaintTarget(what)
        local t = TargetParts()
        if not t then P.seen.noframe = (P.seen.noframe or 0) + 1 return end
        state.target = what
        for _, x in ipairs(t.game) do x:SetAlpha(0) end
        if t.glow and t.game[1].GetAtlas then                           -- elites and bosses have their own shape of glow
            local atlas = safe(t.game[1]:GetAtlas())
            if atlas and atlas ~= t.atlas then t.atlas = atlas; t.glow:SetAtlas(atlas) end
        end
        if tfWhat == what then return end
        if not C_NamePlate.GetNamePlateForUnit("target") then MaybeChime("target", tfWhat, what) end    -- else its nameplate did it
        tfWhat = what
        P.seen.target = (P.seen.target or 0) + 1
        if not previewUntil then Note("target", what) end
        local c = COLOR[what]
        for _, x in ipairs(t.ours) do x:SetVertexColor(c[1], c[2], c[3]); x:Show() end
        if what == "mate" then t.flash:Show(); t.anim:Play() else t.anim:Stop(); t.flash:Hide() end
    end

    local function ReadMates()
        wipe(mates)
        otherTank = false
        local raid = IsInRaid and IsInRaid()
        for i = 1, raid and 40 or 4 do
            local u, pet = (raid and "raid" or "party") .. i, (raid and "raidpet" or "partypet") .. i
            if safe(UnitExists(u)) and not safe(UnitIsUnit(u, "player")) then
                mates[#mates + 1] = { unit = u, tank = IsTank(u), person = true }
                if mates[#mates].tank then otherTank = true end
                if safe(UnitExists(pet)) then mates[#mates + 1] = { unit = pet } end
            end
        end
        if safe(UnitExists("pet")) then mates[#mates + 1] = { unit = "pet" } end
        return raid
    end

    -- Past the 80% line or not. The chime goes with passing it, unless the mob is just coming back from somebody else.
    local function Hot(unit, on)
        if on and not hot[unit] and state[unit] ~= "mate" and (unit ~= "target" or not C_NamePlate.GetNamePlateForUnit("target")) then P.Chime() end
        hot[unit] = on or nil
        return on and "close" or "me"
    end
    -- Who a mob is on: "me", "close", "mate", or nil (nobody, another tank, or the game won't say). Then how close anybody is to pulling it.
    function P.Who(unit, raid)
        local mine = UnitThreatSituation("player", unit)
        if isSecret(mine) then P.seen.hidden = P.seen.hidden + 1; return nil end
        if mine == 2 then return Hot(unit, true), 200 end               -- the game says someone has passed you already
        if mine == 3 then
            if raid then return Hot(unit, false) end                    -- 40 people times every mob is too much to ask for the percent
            local most
            for _, m in ipairs(mates) do
                local ok, _, _, pct = pcall(UnitDetailedThreatSituation, m.unit, unit)
                pct = ok and safe(pct)
                if pct and pct > (most or 0) then most = pct end
            end
            return Hot(unit, most ~= nil and most >= (hot[unit] and CLOSE_OFF or CLOSE_ON)), most
        end
        hot[unit] = nil
        for _, m in ipairs(mates) do
            local st = safe(UnitThreatSituation(m.unit, unit))
            if st and st >= 2 then return not m.tank and "mate" or nil end
        end
    end

    -- Tanking: of the mobs on you, the one closest to slipping. nil with fewer than two, or when nobody else has any threat.
    local function PickNext(whats, pcts)
        local held, best = 0, nil
        for unit, what in pairs(whats) do
            if what == "me" or what == "close" then
                held = held + 1
                if pcts[unit] and (not best or pcts[unit] > pcts[best]) then best = unit end
            end
        end
        if held < 2 or not best then nextUp, nextPct = nil, nil return end
        local still = nextUp and whats[nextUp] and whats[nextUp] ~= "mate" and pcts[nextUp]
        if not (still and pcts[best] < still + LEAD) then
            if best ~= nextUp then P.seen.next = (P.seen.next or 0) + 1 end
            nextUp = best
        end
        nextPct = pcts[nextUp]
    end
    local function IsNext(unit)
        if not nextUp then return false end
        if unit == nextUp then return true end
        local a, b = C_NamePlate.GetNamePlateForUnit(unit), C_NamePlate.GetNamePlateForUnit(nextUp)
        return a ~= nil and a == b
    end

    -- The same for somebody who isn't tanking, so turned around: on you is the bad one.
    function P.WhoDps(unit)
        local mine = UnitThreatSituation("player", unit)
        if isSecret(mine) then P.seen.hidden = P.seen.hidden + 1; return nil end
        if mine == nil then                                             -- you haven't touched it: green once somebody has it
            for _, m in ipairs(mates) do
                local st = safe(UnitThreatSituation(m.unit, unit))
                if st and st >= 2 then return "me" end
            end
            return nil
        end
        if mine >= 2 then return "mate" end
        if mine == 1 then return "close" end
        local ok, _, _, pct = pcall(UnitDetailedThreatSituation, "player", unit)
        pct = ok and safe(pct)
        local edge = db.threatWarnPct or CLOSE_ON                       -- the same line as the "Ease off" warning
        if state[unit] == "close" then edge = edge - 10 end
        return pct and pct >= edge and "close" or "me"
    end

    -- What you're doing in this group: "tank", "dps" or "heal". Call ReadMates first.
    local CAN_TANK = { DRUID = true, WARRIOR = true, PALADIN = true }
    function P.Mode(raid)
        local now = GetTime()
        local form = GetShapeshiftFormID and safe(GetShapeshiftFormID())
        local role = safe(UnitGroupRolesAssigned and UnitGroupRolesAssigned("player"))
        local tanking = (form and TANK_FORMS[form]) or role == "TANK"
        if not tanking and IsHealer("player") then tankedAt = nil; return "heal" end
        if tanking or SelfTanking() then tankedAt = now end
        if tankedAt and now - tankedAt <= GRACE then return "tank" end
        if not otherTank and not raid and CAN_TANK[MyClass() or ""] then return "tank" end     -- nobody else is, so who has it matters in any form
        return "dps"
    end

    -- Healing: how close each party member is to having a mob that should be the tank's.
    local function SetHeal(unit, what)
        local before = P.heal[unit]
        if before == what then return end
        P.heal[unit] = what
        if what then P.seen["heal" .. what] = (P.seen["heal" .. what] or 0) + 1 end
        if previewUntil then return end
        Note(unit, what == "close" and "orange" or what == "mate" and "red" or "plain")
        if what == "close" and before ~= "mate" then P.Chime() end
        try(UpdateAggro, unit)
    end
    local function ClearHeal() for unit in pairs(P.heal) do SetHeal(unit, nil) end end
    local function HealWho(m, tank)
        if m.tank or not m.person or safe(UnitIsDeadOrGhost(m.unit)) or safe(UnitAffectingCombat(m.unit)) == false then return nil end
        local st = UnitThreatSituation(m.unit)                          -- their worst, over every mob
        if isSecret(st) then P.seen.hidden = P.seen.hidden + 1; return nil end
        if st and st >= 2 then return "mate" end
        if st == 1 then return "close" end
        local edge = P.heal[m.unit] == "close" and CLOSE_OFF or CLOSE_ON
        for _, mob in ipairs({ m.unit .. "target", tank .. "target", "target" }) do
            local ok, _, _, pct = pcall(UnitDetailedThreatSituation, m.unit, mob)
            pct = ok and safe(pct)
            if pct and pct >= edge then return "close" end
        end
    end
    local function Locked()                                             -- the game keeps add-ons off friendly nameplates in here
        local _, kind = IsInInstance()
        kind = safe(kind)
        return kind == "party" or kind == "raid"
    end
    P.Locked = Locked
    local toldNoTank = false
    local function HealTick(preview)
        local tank
        for _, m in ipairs(mates) do if m.tank then tank = tank or m.unit end end
        if not tank and not preview then
            ClearHeal()
            if not toldNoTank then
                toldNoTank = true
                Print("you're healing, but I can't tell who the tank is, so nobody will turn orange or red. Set the group's roles, or type the tank's name on Tendwell's Home page.")
            end
        end
        local n = 0
        for _, m in ipairs(mates) do
            if preview then
                if m.person then n = n + 1; SetHeal(m.unit, ({ "close", "mate" })[(n + math.floor((previewUntil - GetTime()) / 2)) % 2 + 1]) end
            elseif tank then SetHeal(m.unit, HealWho(m, tank)) end
        end
        if Locked() then return n end
        for i = 1, 40 do
            local u = "nameplate" .. i
            if safe(UnitExists(u)) and safe(UnitIsPlayer(u)) and safe(UnitCanAttack("player", u)) == false then
                local what, ours
                for _, m in ipairs(mates) do
                    if m.person and safe(UnitIsUnit(u, m.unit)) then ours, what = true, P.heal[m.unit] break end
                end
                if what then Paint(u, what); ColorName(u, what)
                else
                    if shown[u] then Off(u) end
                    if named[u] then PlainName(u) end
                end
                if not ours then Strip(u) elseif bare[u] then Dress(u) end      -- strangers keep a plain name
            end
        end
        return n
    end
    -- Portraits for the Show me button; in a fight UpdateAggro does them.
    local function PreviewRings(on)
        for _, m in ipairs(mates) do
            if m.person then
                for _, ov in ipairs(OverlaysForUnit(m.unit)) do
                    local h = ov.aggro
                    if h and on then
                        local c = COLOR[P.heal[m.unit] or "close"]
                        h.testing = true
                        h.tex:SetVertexColor(c[1], c[2], c[3]); h.tex:SetAlpha(1)
                        ShowAnim(h)
                    elseif h and h.testing then
                        h.testing = nil; h.tex:SetVertexColor(1, 0, 0); HideAnim(h)
                    end
                end
            end
        end
    end

    local function AllOff()
        if next(shown) then P.Clear() end
        if next(bare) or next(named) then AllPlain() end
        if next(P.heal) then ClearHeal() end
        wipe(hot); nextUp, nextPct = nil, nil
        TargetOff()
    end
    P.AllOff = AllOff

    local previewHeal = false
    function P.Tick()
        if not db then return 0 end
        local preview = previewUntil and GetTime() < previewUntil
        if previewUntil and not preview then
            if previewHeal then PreviewRings(false) end
            AllOff(); previewUntil, previewHeal = nil, false
        end
        local group = InGroup()
        if not group then toldNoTank = false end
        local raid = (not preview or previewHeal) and group and ReadMates()
        local mode
        if preview then mode = previewHeal and "heal" or "tank"
        elseif group and Fighting() then
            mode = P.Mode(raid)
            if not (mode == "heal" and db.healColors or mode ~= "heal" and db.plateColors) then mode = nil end
        else tankedAt = nil end
        if mode ~= P.mode then AllOff(); P.mode = mode end              -- a color never stays on with its old meaning
        PlatesFor(mode ~= nil and mode ~= "heal", mode == "heal" and not Locked())
        if not mode then AllOff() return 0 end
        if mode == "heal" then
            local n = HealTick(preview)
            if preview then PreviewRings(true) end
            return n
        end
        local Who = mode == "dps" and P.WhoDps or P.Who
        local n = 0
        local whats, pcts = {}, {}
        for i = 1, 40 do
            local u, what = "nameplate" .. i, nil
            local there = safe(UnitExists(u)) and safe(UnitCanAttack("player", u))
            if there and not safe(UnitIsDeadOrGhost(u)) then
                if preview then
                    n = n + 1
                    what = ({ "me", "close", "mate" })[(n + math.floor((previewUntil - GetTime()) / 2)) % 3 + 1]
                else
                    what, pcts[u] = Who(u, raid)
                end
                whats[u] = what
            end
        end
        local at = safe(UnitExists("target")) and safe(UnitCanAttack("player", "target")) and not safe(UnitIsDeadOrGhost("target"))
        if at and not preview then
            local what, pct = Who("target", raid)
            whats.target = what
            if mode == "tank" and not raid then
                local plate = C_NamePlate.GetNamePlateForUnit("target")
                pcts.target = pct
                if plate then whats.target, pcts.target = nil, nil end  -- it's one of the nameplates, so it's counted already
                PickNext(whats, pcts)
                whats.target = what
            else nextUp, nextPct = nil, nil end
        elseif mode == "tank" and not raid and not preview then PickNext(whats, pcts)
        else nextUp, nextPct = nil, nil end
        for i = 1, 40 do
            local u = "nameplate" .. i
            local there = safe(UnitExists(u)) and safe(UnitCanAttack("player", u))
            local what = whats[u]
            if what == "me" and u == nextUp then what = "close" end
            local fought = what ~= nil or (there and not safe(UnitIsDeadOrGhost(u)) and Fought(u)) or false
            if what then Paint(u, what); ColorName(u, what)
            else
                if shown[u] then Off(u) end
                if named[u] then PlainName(u) end
            end
            if there and not fought then Strip(u) elseif bare[u] then Dress(u) end
        end
        if not preview then P.seen.most = math.max(P.seen.most or 0, C_NamePlate and C_NamePlate.GetNamePlates and #C_NamePlate.GetNamePlates() or 0) end
        local what
        if at then
            if preview then n = n + 1; what = ({ "me", "close", "mate" })[math.floor((previewUntil - GetTime()) / 2) % 3 + 1]
            else
                what = whats.target
                if what == "me" and IsNext("target") then what = "close" end
            end
        end
        if what then PaintTarget(what) else TargetOff() end
        return n
    end

    -- The Show me button: every enemy nameplate near you goes through the three colors.
    function P.Preview(healing)
        if InCombatLockdown() or safe(UnitAffectingCombat("player")) then Print("finish this fight first, then press Show me.") return end
        if healing and not InGroup() then Print("this one colors your party, so join a group and press Show me again.") return end
        if previewUntil then previewUntil = 0; P.Tick() end             -- the other one is still going: put it away first
        previewHeal = healing and true or false
        previewUntil = GetTime() + 12
        P.Tick()                                                        -- turns enemy nameplates on if they're off; they need a moment to appear
        C_Timer.After(0.6, function()
            if (P.Tick() or 0) == 0 then
                previewUntil = GetTime()
                Print("nothing to show it on. Stand near something you can attack, or target it, and press Show me again.")
            else
                Print("showing the colors for 12 seconds. Close this window to see them.")
            end
        end)
    end

    function P.Report()
        local plates, bars = 0, 0
        for i = 1, 40 do
            local u = "nameplate" .. i
            if safe(UnitExists(u)) and safe(UnitCanAttack("player", u)) then
                plates = plates + 1
                if HealthBar(u) then bars = bars + 1 end
            end
        end
        local s = P.seen
        return (db.plateColors and "on" or "off") .. ", healing " .. (db.healColors and "on" or "off") .. ", you'd be playing as: "
            .. tostring(P.Mode(IsInRaid and IsInRaid())) .. " (role " .. tostring(safe(UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")) or "none") .. ", somebody else tanks: " .. tostring(otherTank)
            .. "), names locked here: " .. tostring(Locked()) .. ", friends' nameplates setting: " .. tostring(GetCVarBool("nameplateShowFriendlyPlayers"))
            .. ", party orange " .. (s.healclose or 0) .. " red " .. (s.healmate or 0) .. ", chimes " .. (s.chimes or 0) .. " " .. (s.chime or "") .. ", you count as the tank: " .. tostring(SelfTanking()) .. ", enemy nameplates setting: "
            .. tostring(GetCVarBool and GetCVarBool("nameplateShowEnemies")) .. ", near you: " .. plates .. " (" .. bars .. " can be colored)"
            .. "; since login: green " .. s.me .. ", orange " .. s.close .. ", red " .. s.mate .. ", next to slip picked " .. (s.next or 0) .. " times, hidden by the game " .. s.hidden .. ", no bar found " .. s.nobar
            .. ", target frame colored " .. (s.target or 0) .. " times (parts missing " .. (s.noframe or 0) .. "), most nameplates the game had up " .. (s.most or 0)
            .. ", names only on others: " .. (next(bare) and "yes" or "no") .. ", nameplates turned on for a fight " .. (s.turnedOn or 0) .. " times (refused " .. (s.refused or 0) .. ")"
            .. ", game flares put away " .. (s.flare or 0) .. "; last changes: " .. (#recent > 0 and table.concat(recent, ", ") or "none"), bars == plates
    end

    local ev = CreateFrame("Frame")
    pcall(ev.RegisterEvent, ev, "PLAYER_LOGIN")
    pcall(ev.RegisterEvent, ev, "NAME_PLATE_UNIT_REMOVED")
    pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_ENABLED")
    pcall(ev.RegisterEvent, ev, "PLAYER_TARGET_CHANGED")
    pcall(ev.RegisterEvent, ev, "NAME_PLATE_UNIT_ADDED")
    pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_DISABLED")
    ev:SetScript("OnEvent", function(_, event, unit)
        if event == "PLAYER_LOGIN" then C_Timer.NewTicker(0.2, function() try(P.Tick) end)
        elseif event == "NAME_PLATE_UNIT_REMOVED" then
            unit = safe(unit)
            if unit then hot[unit] = nil; if nextUp == unit then nextUp, nextPct = nil, nil end end
            if unit and shown[unit] then try(Off, unit) end             -- the next mob to use this nameplate starts clean
            if unit then named[unit], plain[unit] = nil, nil; try(Dress, unit) end
        elseif event == "NAME_PLATE_UNIT_ADDED" or event == "PLAYER_REGEN_DISABLED" then
            -- a fight starting: this is the last moment the nameplate setting can be changed. A new nameplate: dressed right away, all in one go.
            if event == "PLAYER_REGEN_DISABLED" then pulled = true; try(P.Tick); pulled = false
            elseif not soon then soon = true; C_Timer.After(0, function() soon = false; try(P.Tick) end) end
        elseif event == "PLAYER_REGEN_ENABLED" then
            -- saved after every group fight, even when nothing was colored: that's an answer too
            if db and InGroup() then db.plateLog = date("%m-%d %H:%M") .. ": " .. P.Report() end
            try(P.Tick)                                                 -- puts everything back, unless the others are still fighting
        elseif event == "PLAYER_TARGET_CHANGED" then hot.target = nil; try(P.Tick)        -- a new target never wears the last one's color
        end
    end)
end)();

---------------------------------------------------------------------------
-- 2.14.0: how much your heal over time still has to heal, on the game's own health bars.
-- A light green strip starts where their health ends. The game hides how much health they have, so Tendwell never asks: the strip
-- is pinned to the end of the game's own bar and the game puts it in the right place. What runs over the end is cut off.
-- How much is left is the spell's own description (it has the total and the seconds) and how long ago you cast it, tick by tick.
-- 2.14.1: healing from gear counts. The description may already have it in; BASE below is what each rank heals with no gear, so if the
-- description says more than that, it's used as it is, and if not, your healing bonus is added. Checked against Dave's combat logs
-- (Dec 2026 and Jan 2027): Rejuvenation 32 a tick bare and 48 in healing gear while Regrowth went from 32 to 38.
-- 2.14.2: the strip starts where the heal you're casting will end, not under it. An unseen bar as long as all the healing on its way
-- sits at the end of their health, and the strip is pinned to that. The game does the adding, so hidden numbers are fine.
-- 2.14.3: the end of the strip is worked out once, when the heal over time lands, and stays put: health going up (ticks, crits, health
-- coming back by itself) fills the bar toward it and never pushes it along. Three unseen bars end to end mark the spot: their health at
-- that moment, all the ticks to come, and any heal being cast. The strip can't draw past it. The spot is worked out again only when it
-- really changed: another heal over time, a heal that landed, damage, or a new top health (H.Again).
-- Who it's on comes from the new buff that shows up on somebody right after your cast, or else the name the game gave for the cast.
-- Gone early (used up, dispelled, died): the strip goes too. Only your own heals over time.
-- Debugging: UI.Hots.Report(), in "Test all" and the Debug report.
---------------------------------------------------------------------------
(function()
    local H = { strips = setmetatable({}, { __mode = "k" }), on = {}, recent = {}, seen = { cast = 0, lost = 0, nobar = 0 } }
    UI.Hots = H
    local SPELLS = { ["Rejuvenation"] = 3, ["Regrowth"] = 3, ["Renew"] = 3, ["Riptide"] = 3, ["Lifebloom"] = 1 }    -- seconds between ticks
    -- What one tick of each rank heals with no gear, by spell number, and the level the rank is learned at.
    local BASE, LEARNED = {}, {}
    local function Ranks(ids, ticks, levels) for i, id in ipairs(ids) do BASE[id], LEARNED[id] = ticks[i], levels[i] end end
    Ranks({ 774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299 }, { 8, 12, 23, 32, 42, 51, 71, 94, 124, 161, 194 }, { 4, 10, 16, 22, 28, 34, 40, 46, 52, 58, 60 })
    Ranks({ 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858 }, { 13, 22, 32, 42, 52, 68, 88, 113, 142 }, { 12, 18, 24, 30, 36, 42, 48, 54, 60 })
    Ranks({ 139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315 }, { 9, 15, 25, 32, 41, 54, 74, 102, 134, 166 }, { 8, 14, 20, 26, 32, 38, 44, 50, 56, 60 })
    local SHARE = { ["Rejuvenation"] = 0.2, ["Regrowth"] = 0.5 / 7, ["Renew"] = 0.2 }       -- of your healing bonus, each tick
    local previewUntil
    local LATE = 0.2                                                    -- a tick is counted as done this long after it's due, never before it shows
    H.due, H.mark, H.again, H.hp, H.came = {}, {}, {}, {}, {}

    -- Your healing bonus. The game can hide it in a fight, so the last one it told us is kept.
    local function Bonus()
        local b = GetSpellBonusHealing and safe(GetSpellBonusHealing())
        if b then H.bonus = b end
        return H.bonus or 0
    end
    -- All of it, gear included, and how we got there.
    function H.WithGear(spell, id, total, secs)
        local bonus, base, share = Bonus(), BASE[id], SHARE[spell]
        if not (base and share) then return total, "from its description" end
        local ticks = secs / SPELLS[spell]
        if total > base * ticks + 1 then return total, "gear already in its description" end
        if bonus <= 0 then return total, "no healing on your gear" end
        -- an old rank gets less from gear: 5% less for each level past 17 above the one it's learned at, never under a tenth
        local lost = ((safe(UnitLevel("player")) or 1) - 17 - LEARNED[id]) * 0.05
        local add = bonus * share * math.max(0.1, math.min(1, 1 - lost)) * ticks
        return math.floor(total + add + 0.5), "gear added " .. math.floor(add + 0.5)
    end

    local function Note(text)
        H.recent[#H.recent + 1] = date("%H:%M:%S") .. " " .. text
        if #H.recent > 10 then table.remove(H.recent, 1) end
    end

    -- "Heals the target for 244 over 12 sec." / "... and another 259 over 21 sec." / "... 40 every 3 sec for 15 sec."
    function H.Parse(text)
        text = text:gsub(",(%d%d%d)", "%1"):lower()
        local total, secs
        for a, b in text:gmatch("(%d+)[^%d%.]- over (%d+) sec") do total, secs = a, b end
        if not total then
            local each, gap, long = text:match("(%d+)[^%d%.]- every (%d+) sec%a*[^%d]-(%d+) sec")
            if each and tonumber(gap) > 0 then total, secs = tonumber(each) * tonumber(long) / tonumber(gap), long end
        end
        total, secs = tonumber(total), tonumber(secs)
        if total and secs and total > 0 and secs > 0 then return total, secs end
    end

    local function NameOf(id)
        local n = C_Spell and C_Spell.GetSpellName and safe(C_Spell.GetSpellName(id))
        return n
    end
    local function KeyOf(unit) return safe(UnitGUID(unit)) or unit end

    -- The ids of your own buffs on somebody, or nil when the game won't say.
    local function Mine(unit)
        if not (C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs) then return nil end
        local ok, ids = pcall(C_UnitAuras.GetUnitAuraInstanceIDs, unit, "HELPFUL|PLAYER")
        if not ok or isSecret(ids) or type(ids) ~= "table" then return nil end
        local out = {}
        for _, id in ipairs(ids) do
            if isSecret(id) then return nil end
            out[id] = true
        end
        return out
    end

    local sent, before = nil, {}
    function H.OnSent(target, spellID)
        if not db.hotPreview then return end
        spellID = safe(spellID)
        if not spellID or not SPELLS[NameOf(spellID) or ""] then return end
        sent = safe(target)
        wipe(before)
        for _, u in ipairs(BuffUnits()) do before[KeyOf(u)] = Mine(u) end
    end

    local function Whose(name)
        local units = BuffUnits()
        for _, u in ipairs(units) do                                    -- a buff of yours that wasn't there before
            local had, has = before[KeyOf(u)], Mine(u)
            if had and has then for id in pairs(has) do if not had[id] then return u, id, "new buff" end end end
        end
        if name and name ~= "" then                                     -- put up again over the old one: go by the name
            for _, u in ipairs(units) do
                if name == safe(UnitName(u)) or (GetUnitName and name == safe(GetUnitName(u, true))) then return u, nil, "name" end
            end
            local first, found, several = name:match("^[^%s%-]+"), nil, false
            for _, u in ipairs(units) do
                local n = safe(UnitName(u))
                if n and n:match("^[^%s%-]+") == first then
                    if found and not UnitIsUnit(u, found) then several = true end
                    found = found or u
                end
            end
            if found and not several then return found, nil, "first name" end
        end
    end

    function H.OnCast(spellID)
        if not db.hotPreview then return end
        spellID = safe(spellID)
        local spell = spellID and NameOf(spellID)
        if spell and not SPELLS[spell] and next(H.on) then              -- an instant heal, maybe: it moves the end
            if not (C_Spell.IsSpellHelpful and safe(C_Spell.IsSpellHelpful(spellID)) == false) then for key in pairs(H.on) do H.Again(key, "your heal") end end
        end
        if not spell or not SPELLS[spell] then return end
        H.seen.cast = H.seen.cast + 1
        local at, name = GetTime(), sent
        local function Land(last)
            local text = C_Spell.GetSpellDescription and safe(C_Spell.GetSpellDescription(spellID))
            local total, secs = H.Parse(text or "")
            local unit, id, how = Whose(name)
            if how ~= "new buff" and not last then return false end     -- the buff can take a moment to show up
            if not (total and unit) then
                H.seen.lost = H.seen.lost + 1
                Note(spell .. (total and ": couldn't tell who it's on" or ": no amount in its description (" .. tostring(text and text:sub(1, 90)) .. ")"))
                return true
            end
            local gear
            total, gear = H.WithGear(spell, spellID, total, secs)
            local key = KeyOf(unit)
            H.on[key] = H.on[key] or {}
            local old = H.on[key][spell]
            H.on[key][spell] = { total = total, secs = secs, at = at, gap = SPELLS[spell], id = id or (old and old.id) }
            H.Again(key, "new", true)
            Note(spell .. " on " .. UnitLabel(unit) .. ", " .. total .. " over " .. secs .. "s (by " .. how .. ", " .. gear .. ")")
            H.Tick()
            return true
        end
        C_Timer.After(0.15, function()
            local done
            try(function() done = Land(false) end)
            if not done then C_Timer.After(0.35, function() try(Land, true) end) end
        end)
    end

    -- What one of them has left, in whole ticks.
    function H.Left(h)
        local left = h.secs - (GetTime() - h.at) + LATE
        if left <= 0 then return 0 end
        return h.total * math.min(1, math.ceil(left / h.gap) * h.gap / h.secs)
    end
    -- Work out the end again for somebody: now, or as soon as no tick is just landing (or it would be counted twice).
    function H.Again(key, why, now)
        H.again[why] = (H.again[why] or 0) + 1
        H.due[key] = now and 0 or H.due[key] or GetTime() + 0.1
    end
    local function Settle()
        for key, at in pairs(H.due) do
            local now, ready = GetTime(), true
            if at > 0 and now < at + 1.5 then
                ready = now >= at
                for _, h in pairs(H.on[key] or {}) do
                    local since = now - h.at
                    local phase = since % h.gap
                    if since > h.gap / 2 and (phase < LATE + 0.1 or phase > h.gap - 0.12) then ready = false end
                end
            end
            if ready then H.due[key] = nil; H.mark[key] = (H.mark[key] or 0) + 1 end
        end
    end
    local function Total(unit)
        local key = KeyOf(unit)
        local list = H.on[key]
        if not list then return 0 end
        if safe(UnitIsDeadOrGhost(unit)) then H.on[key] = nil return 0 end
        local sum, has = 0, Mine(unit)
        for spell, h in pairs(list) do
            local left = H.Left(h)
            if left <= 0 or (h.id and has and not has[h.id] and GetTime() - h.at > 0.8) then list[spell] = nil
            else sum = sum + left end
        end
        if not next(list) then H.on[key] = nil end
        return sum
    end

    function H.Build(ov)
        local frame = ov.frame
        local bar = frame.healthbar or frame.healthBar
        if H.strips[ov] or type(bar) ~= "table" or not bar.GetStatusBarTexture or (bar.IsForbidden and bar:IsForbidden()) then return H.strips[ov] end
        local clip = CreateFrame("Frame", nil, bar)
        clip:SetAllPoints(bar)
        clip:SetClipsChildren(true)
        clip:SetFrameLevel(bar:GetFrameLevel())
        local cap = CreateFrame("Frame", nil, clip)                     -- ends where the healing will; nothing in it shows past that
        cap:SetClipsChildren(true)
        cap:SetFrameLevel(bar:GetFrameLevel())
        local s = CreateFrame("StatusBar", nil, cap)
        s:SetFrameLevel(bar:GetFrameLevel())
        s:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        s:SetStatusBarColor(0.62, 1, 0.62, 0.65)
        local fill = s:GetStatusBarTexture()
        if fill then
            fill:SetDrawLayer("BACKGROUND", -1)                         -- under the numbers and the game's own incoming heals
            local box = bar:GetParent()
            local mask = bar.HealthBarMask or (box and box.HealthBarMask)
            if mask and fill.AddMaskTexture then pcall(fill.AddMaskTexture, fill, mask) end     -- same rounded ends as the bar
        end
        s:Hide()
        s.bar = bar
        local function Unseen(name)                                     -- only there to be measured from
            local c = CreateFrame("StatusBar", nil, clip)
            c:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
            c:SetAlpha(0)
            c:SetMinMaxValues(0, 1); c:SetValue(0)
            s[name] = c
        end
        Unseen("coming")                                                -- healing on its way; the game's own bar shows it
        Unseen("was"); Unseen("plan"); Unseen("extra")                  -- the three that mark the end
        s.cap = cap
        H.strips[ov] = s
        return s
    end

    local function Place(s, preview)
        local edge = s.bar:GetStatusBarTexture()
        if not edge then return false end
        local w = safe(s.bar:GetWidth())
        if w and w > 0 and w ~= s.w then s.w = w; for _, x in ipairs({ s, s.coming, s.was, s.plan, s.extra }) do x:SetWidth(w) end end
        local to = preview or edge
        if s.to ~= to then
            s.to = to
            s:ClearAllPoints()
            s.cap:ClearAllPoints()
            if preview then s.cap:SetAllPoints(s.bar); s:SetPoint("TOPLEFT", s.bar, "TOPLEFT", (s.w or 100) * 0.7, 0); s:SetPoint("BOTTOMLEFT", s.bar, "BOTTOMLEFT", (s.w or 100) * 0.7, 0)
            else
                s.coming:ClearAllPoints()
                s.coming:SetPoint("TOPLEFT", edge, "TOPRIGHT"); s.coming:SetPoint("BOTTOMLEFT", edge, "BOTTOMRIGHT")
                local over = s.coming:GetStatusBarTexture()
                s:SetPoint("TOPLEFT", over, "TOPRIGHT"); s:SetPoint("BOTTOMLEFT", over, "BOTTOMRIGHT")
                local from, side = s.bar, "LEFT"
                for _, x in ipairs({ s.was, s.plan, s.extra }) do
                    x:ClearAllPoints()
                    x:SetPoint("TOPLEFT", from, "TOP" .. side); x:SetPoint("BOTTOMLEFT", from, "BOTTOM" .. side)
                    from, side = x:GetStatusBarTexture(), "RIGHT"
                end
                s.cap:SetPoint("TOPLEFT", s.bar, "TOPLEFT"); s.cap:SetPoint("BOTTOMRIGHT", from, "BOTTOMRIGHT")
            end
        end
        return s.w ~= nil
    end

    -- How much healing is on its way to them, everybody's. It can be hidden: it's only ever handed back to the game.
    local function Coming(s, unit, amount)
        local v
        if UnitGetIncomingHeals then
            local ok, x = pcall(UnitGetIncomingHeals, unit)
            if ok and (isSecret(x) or type(x) == "number") then v = x end
        end
        H.stacks = v ~= nil or H.stacks or false
        local most = UnitHealthMax(unit)
        for _, x in ipairs({ s.coming, s.extra }) do
            x:SetMinMaxValues(0, most)
            if not pcall(x.SetValue, x, v == nil and 0 or v) then x:SetValue(0); H.stacks = "the game wouldn't take the number" end
        end
        -- The end: their health right now and every tick to come, kept as it is until H.Again.
        local key = KeyOf(unit)
        local mark = H.mark[key] or 0
        if s.key ~= key or s.mark ~= mark then
            s.key, s.mark = key, mark
            s.was:SetMinMaxValues(0, most); s.was:SetValue(UnitHealth(unit))
            s.plan:SetMinMaxValues(0, most); s.plan:SetValue(amount)
        end
    end
    -- Health that went down moves the end. The game doesn't always say, so it's asked two ways (here and UNIT_COMBAT).
    local function Hurt(unit)
        local key = KeyOf(unit)
        local hp, old = safe(UnitHealth(unit)), H.hp[key]
        H.hp[key] = hp
        if hp and old and hp < old and H.on[key] then H.Again(key, "damage") end
    end

    function H.Tick()
        if not db then return end
        local preview = previewUntil and GetTime() < previewUntil
        if previewUntil and not preview then previewUntil = nil end
        if not preview and not next(H.on) and not H.lit then return end
        if not db.hotPreview then wipe(H.on) end
        H.lit = false
        if not preview then
            for _, u in ipairs(BuffUnits()) do if H.on[KeyOf(u)] then Hurt(u) end end
            Settle()
        end
        for frame, ov in pairs(hooked) do
            local s = H.strips[ov]
            if s then
                local unit = FrameUnit(frame)
                local live = unit and frame:IsVisible() and UnitExists(unit) and not (ov.pet and not db.petFrames)
                local amount = live and (preview and 1 or Total(unit)) or 0
                if amount > 0 and Place(s, preview and "preview" or nil) then
                    s:SetMinMaxValues(0, preview and 5 or UnitHealthMax(unit))
                    s:SetValue(amount)
                    if not preview then Coming(s, unit, amount) end
                    s:Show()
                    H.lit = true
                else
                    s.key = nil
                    if s:IsShown() then s:Hide() end
                end
            end
        end
    end

    function H.Preview()
        previewUntil = GetTime() + 8
        H.Tick()
        Print("the light green strip is on your health bars for 8 seconds. In play it starts where their health ends.")
    end

    function H.Report()
        local n, known = 0, {}
        for _ in pairs(H.strips) do n = n + 1 end
        for spell in pairs(SPELLS) do
            local id = C_Spell and C_Spell.GetSpellIDForSpellIdentifier and KnowsSpell(spell) and safe(C_Spell.GetSpellIDForSpellIdentifier(spell))
            if id then
                local total, secs = H.Parse(C_Spell.GetSpellDescription and safe(C_Spell.GetSpellDescription(id)) or "")
                local all, gear = total, ""
                if total then all, gear = H.WithGear(spell, id, total, secs) end
                known[#known + 1] = spell .. " " .. (total and (all .. " over " .. secs .. "s (" .. gear .. ")") or "amount not readable")
            end
        end
        table.sort(known)
        return (db.hotPreview and "on" or "off") .. ", healing bonus " .. tostring(H.bonus or "not readable") .. ", health bars ready: " .. n .. ", your spells: " .. (#known > 0 and table.concat(known, ", ") or "none")
            .. ", end worked out again: " .. (function()
                local out = {}
                for why, times in pairs(H.again) do out[#out + 1] = why .. " " .. times end
                table.sort(out)
                return #out > 0 and table.concat(out, ", ") or "never"
            end)()
            .. ", after the heal being cast: " .. (H.stacks == true and "yes" or H.stacks or "no amount from the game yet") .. ", cast " .. H.seen.cast .. ", not placed " .. H.seen.lost .. "; last: " .. (#H.recent > 0 and table.concat(H.recent, ", ") or "none"), n > 0
    end
    local ev = CreateFrame("Frame")
    pcall(ev.RegisterEvent, ev, "PLAYER_LOGIN")
    pcall(ev.RegisterEvent, ev, "PLAYER_LOGOUT")
    for _, e in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "UNIT_HEAL_PREDICTION", "UNIT_COMBAT", "UNIT_MAXHEALTH" }) do pcall(ev.RegisterEvent, ev, e) end
    ev:SetScript("OnEvent", function(_, event, unit, what)
        if event == "UNIT_COMBAT" or event == "UNIT_MAXHEALTH" then
            if not next(H.on) then return end
            unit, what = safe(unit), safe(what)
            local key = unit and KeyOf(unit)
            if key and H.on[key] and (event == "UNIT_MAXHEALTH" or what == "WOUND") then H.Again(key, event == "UNIT_MAXHEALTH" and "top health" or "damage") end
            return
        end
        if event == "UNIT_HEAL_PREDICTION" then                         -- right away, so the two never overlap
            if not next(H.on) then return end
            unit = safe(unit)
            local key = unit and KeyOf(unit)
            if key and H.on[key] then
                local ok, v = pcall(UnitGetIncomingHeals, unit)
                v = ok and safe(v)
                local old = H.came[key]
                H.came[key] = v or nil
                if not (v == 0 and (old or 0) == 0) then H.Again(key, "a heal on them") end
            end
            try(H.Tick)
            return
        end
        if event ~= "PLAYER_LOGOUT" then C_Timer.After(event == "PLAYER_REGEN_DISABLED" and 0 or 0.5, function() try(Bonus) end) end
        if event == "PLAYER_LOGIN" then C_Timer.NewTicker(0.2, function() try(H.Tick) end)
        elseif event == "PLAYER_LOGOUT" and db and H.seen.cast > 0 then db.hotLog = date("%m-%d %H:%M") .. ": " .. H.Report() end    -- saved on every reload
    end)
end)()
