-- Tendwell 2.11.2: the right rank of a buff for the person's level.
--
-- The game won't put a high rank on somebody much lower than you ("Target is too low level"): a rank only lands on people no more
-- than 10 levels below the level you learn it at. So the best rank they can have is picked instead. When your own best rank is fine,
-- the plain name is cast, exactly as before.
--
-- Each rank: { spell ID, level you learn it }. The game is asked for the level first; these are for when it doesn't say.
-- Debugging: TendwellBuffRanks.Status(), in "Test all", and the last 20 picks in TendwellBuffRanks.log.

local R = {}
_G.TendwellBuffRanks = R
R.BELOW = 10
R.log = {}

local RANKS = {
    ["Mark of the Wild"] = { { 1126, 1 }, { 5232, 10 }, { 6756, 20 }, { 5234, 30 }, { 8907, 40 }, { 9884, 50 }, { 9885, 60 } },
    ["Gift of the Wild"] = { { 21849, 50 }, { 21850, 60 } },
    ["Thorns"] = { { 467, 6 }, { 782, 14 }, { 1075, 24 }, { 8914, 34 }, { 9756, 44 }, { 9910, 54 } },
    ["Power Word: Fortitude"] = { { 1243, 1 }, { 1244, 12 }, { 1245, 24 }, { 2791, 36 }, { 10937, 48 }, { 10938, 60 } },
    ["Prayer of Fortitude"] = { { 21562, 48 }, { 21564, 60 } },
    ["Divine Spirit"] = { { 14752, 30 }, { 14818, 40 }, { 14819, 50 }, { 27841, 60 } },
    ["Prayer of Spirit"] = { { 27681, 60 } },
    ["Shadow Protection"] = { { 976, 30 }, { 10957, 42 }, { 10958, 56 } },
    ["Prayer of Shadow Protection"] = { { 27683, 56 } },
    ["Arcane Intellect"] = { { 1459, 1 }, { 1460, 14 }, { 1461, 28 }, { 10156, 42 }, { 10157, 56 } },
    ["Arcane Brilliance"] = { { 23028, 56 } },
    ["Amplify Magic"] = { { 1008, 18 }, { 8455, 30 }, { 10169, 42 }, { 10170, 54 } },
    ["Dampen Magic"] = { { 604, 12 }, { 8450, 24 }, { 8451, 36 }, { 10173, 48 }, { 10174, 60 } },
    ["Blessing of Might"] = { { 19740, 4 }, { 19834, 12 }, { 19835, 22 }, { 19836, 32 }, { 19837, 42 }, { 19838, 52 }, { 25291, 60 } },
    ["Blessing of Wisdom"] = { { 19742, 14 }, { 19850, 24 }, { 19852, 34 }, { 19853, 44 }, { 19854, 54 }, { 25290, 60 } },
    ["Greater Blessing of Might"] = { { 25782, 52 }, { 25916, 60 } },
    ["Greater Blessing of Wisdom"] = { { 25894, 54 }, { 25918, 60 } },
}
R.RANKS = RANKS

local function Secret(v) return issecretvalue and issecretvalue(v) end
local function Number(v) return not Secret(v) and type(v) == "number" and v > 0 and v or nil end

-- The ID of the best rank you know: what the plain name casts.
local function BestID(name)
    local id
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, name)
        id = ok and type(info) == "table" and info.spellID
    elseif GetSpellInfo then
        id = select(7, GetSpellInfo(name))
    end
    return Number(id)
end
local function LearnedAt(rank)
    if C_Spell and C_Spell.GetSpellLevelLearned then
        local ok, v = pcall(C_Spell.GetSpellLevelLearned, rank[1])
        v = ok and Number(v)
        if v then return v end
    end
    return rank[2]
end
-- "Rank 4", the way this game writes it.
local function RankText(id, n)
    if C_Spell and C_Spell.GetSpellSubtext then
        local ok, t = pcall(C_Spell.GetSpellSubtext, id)
        if ok and type(t) == "string" and not Secret(t) and t:find("%d") then return t end
    end
    return (RANK or "Rank") .. " " .. n
end
local function Note(text)
    if R.log[#R.log] == text then return end
    R.log[#R.log + 1] = text
    if #R.log > 20 then table.remove(R.log, 1) end
end

-- What to cast on somebody of this level: the plain name (your best rank, or we can't tell), "Name(Rank 3)", or false when
-- they're too low for every rank.
function R.ForLevel(name, level)
    local ranks = RANKS[name]
    level = Number(level)
    if not ranks or not level then return name end
    local id, best = BestID(name), nil
    for i, r in ipairs(ranks) do if r[1] == id then best = i end end
    if not best then return name end                  -- a rank we don't know about: leave it to the game
    for i = best, 1, -1 do
        if level + R.BELOW >= LearnedAt(ranks[i]) then
            if i == best then return name end
            local cast = name .. "(" .. RankText(ranks[i][1], i) .. ")"
            Note(cast .. " for level " .. level)
            return cast
        end
    end
    Note(name .. ": level " .. level .. " is too low for every rank")
    return false
end
function R.For(name, unit)
    if not name or not unit then return name end
    local ok, level = pcall(UnitLevel, unit)
    return R.ForLevel(name, ok and level)
end

function R.Status()
    local out = {}
    for name in pairs(RANKS) do
        if BestID(name) then
            local parts = {}
            for _, lvl in ipairs({ 5, 15, 25, 35 }) do
                local c = R.ForLevel(name, lvl)
                parts[#parts + 1] = lvl .. ": " .. (c == false and "none" or c == name and "best" or c:match("%((.-)%)") or "?")
            end
            out[#out + 1] = name .. " (" .. table.concat(parts, ", ") .. ")"
        end
    end
    table.sort(out)
    return #out > 0 and table.concat(out, "; ") or "no buffs with ranks on this class"
end
