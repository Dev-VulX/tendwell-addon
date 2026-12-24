-- Tendwell 2.10.0: thank strangers who help you.
--
-- When a player who is NOT in your party or raid buffs you or heals you, your character does /thank at them.
--
-- What the game allows (WoW Forever 1.60.1):
--   * Emotes can be done by an add-on without a key press. (Say and custom emotes can't.)
--   * Out of a fight, each buff says who cast it, as long as the game has that person "in view": your
--     target, focus, mouse, or a nameplate. If it doesn't yet, Tendwell keeps looking for 30 seconds.
--   * In a fight the game hides who cast what. Buffs and heals over time still on you when the fight
--     ends are thanked then. A plain heal in the middle of a fight leaves no name, so it can't be.
--   * A plain heal outside a fight is caught while it's being cast (incoming heals). Tendwell waits until
--     it lands. Instant heals that leave nothing on you can't be traced.
-- It never guesses: no name, no thanks.
--
-- Debugging: every decision goes to TendwellDB.thanksLog (last 40, saved), the "Thanks log" button on the
-- Alerts page shows it, the Debug report includes it, and "Test all" has a step for it.

local H = {}
_G.TendwellThanks = H

local COOLDOWN = 300        -- the same person at most once every 5 minutes
local LOOK_FOR = 30         -- keep looking for the caster this long
local HEAL_WAIT = 12        -- a heal being cast has to land within this long

local isSecret = issecretvalue or function() return false end
local function safe(v) if isSecret(v) then return nil end return v end
local function db() return TendwellDB end
local function On() local d = db(); return d and d.thankStrangers end

function H.Log(text)
    local d = db()
    if not d then return end
    d.thanksLog = d.thanksLog or {}
    local l = d.thanksLog
    l[#l + 1] = date("%m-%d %H:%M:%S") .. "  " .. text
    while #l > 40 do table.remove(l, 1) end
    if d.debug then DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Tendwell|r thanks: " .. text) end
end

local function try(fn, ...)
    local ok, err = pcall(fn, ...)
    if ok then return end
    if TendwellLogError then pcall(TendwellLogError, "caught", "thanks: " .. tostring(err)) end
    local R = _G.DevVulxErrors
    if R and R.Caught then pcall(R.Caught, "Tendwell", "thanks: " .. tostring(err)) end
end

---------------------------------------------------------------------------
-- Who is it?
---------------------------------------------------------------------------
-- "stranger", "no" (you, your group, a pet, an NPC, an enemy) or nil when the game won't say
local function Kind(unit)
    local exists = UnitExists(unit)
    if isSecret(exists) then return nil end
    if not exists then return nil end
    for _, r in ipairs({ { UnitIsUnit, unit, "player" }, { UnitInParty, unit }, { UnitInRaid, unit } }) do
        local v = r[1](r[2], r[3])
        if isSecret(v) then return nil end
        if v then return "no" end
    end
    local isPlayer, friend = UnitIsPlayer(unit), UnitIsFriend("player", unit)
    if isSecret(isPlayer) or isSecret(friend) then return nil end
    return (isPlayer and friend) and "stranger" or "no"
end

---------------------------------------------------------------------------
-- Saying thanks
---------------------------------------------------------------------------
local queue, thanked, lastSend = {}, {}, -10

local function Want(unit, why, heal)
    local name, guid = safe(UnitName(unit)), safe(UnitGUID(unit))
    if not name or name == "" or name == UNKNOWNOBJECT then return false end
    local key, now = guid or name, GetTime()
    if queue[key] then return true end
    if thanked[key] and now - thanked[key] < COOLDOWN then
        if not heal then H.Log(name .. ": " .. why .. ", already thanked a moment ago") end
        return true
    end
    -- a short, uneven pause, so it looks like a person noticed
    queue[key] = { name = name, why = why, asked = now, at = now + 1.5 + math.random() * 1.5, heal = heal }
    return true
end

local function Emote(name)
    if C_ChatInfo and C_ChatInfo.PerformEmote then return pcall(C_ChatInfo.PerformEmote, "THANK", name) end
    if DoEmote then return pcall(DoEmote, "THANK", name) end
    return false, "the game has no emote function"
end

local lastHeal = -10 -- last time any heal landed on you

local function SendDue()
    local now = GetTime()
    if now - lastSend < 1.5 or safe(UnitIsDeadOrGhost("player")) then return end
    for key, q in pairs(queue) do
        if q.heal and lastHeal < q.asked then
            if now - q.asked > HEAL_WAIT then
                queue[key] = nil
                H.Log(q.name .. ": started a heal but it never landed, no thanks")
                return
            end
        elseif now >= q.at then
            queue[key] = nil
            thanked[key], lastSend = now, now
            local ok, err = Emote(q.name)
            H.Log(ok and ("thanked " .. q.name .. " for " .. q.why) or ("couldn't thank " .. q.name .. ": " .. tostring(err)))
            H.echo = now + 2 -- write down what the game says we did
            return
        end
    end
end

---------------------------------------------------------------------------
-- Buffs and heals over time
---------------------------------------------------------------------------
local seen = {}         -- aura id -> { exp = when it ends, done = dealt with, tries until = giveUp }
local settleUntil = 0   -- buffs you already had at login or after a loading screen don't count

local function IDs()
    if not (C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs) then return nil end
    local ok, ids = pcall(C_UnitAuras.GetUnitAuraInstanceIDs, "player", "HELPFUL")
    return ok and type(ids) == "table" and not isSecret(ids) and ids or nil
end

local function Look(id, s, now)
    local ok, a = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, "player", id)
    if not ok or not a or isSecret(a) then return end
    local name, exp, dur = a.name, a.expirationTime, a.duration
    if isSecret(name) or isSecret(exp) or isSecret(dur) or isSecret(a.sourceUnit) then
        s.hidden = true -- a fight: look again when it's over
        return
    end
    if s.hidden then s.hidden = nil; s.giveUp = nil end
    if s.done then
        -- cast on you again: it now ends later than it did
        if not (exp and s.exp and exp > s.exp + 2) then return end
        s.done, s.giveUp = nil, nil
    end
    s.exp = exp
    if now < settleUntil or not dur or dur == 0 then s.done = true return end
    local src = a.sourceUnit
    local kind = src and Kind(src)
    if kind == "no" then s.done = true return end
    if kind == "stranger" and Want(src, tostring(name)) then s.done = true return end
    s.giveUp = s.giveUp or now + LOOK_FOR
    if now > s.giveUp then
        s.done = true
        H.Log(tostring(name) .. ": the game never showed who cast it, no thanks")
    end
end

local function Scan()
    local ids = IDs()
    if not ids then return end
    local now, here = GetTime(), {}
    for _, id in ipairs(ids) do
        if not isSecret(id) then
            here[id] = true
            local s = seen[id]
            if not s then s = {}; seen[id] = s end
            Look(id, s, now)
        end
    end
    for id in pairs(seen) do if not here[id] then seen[id] = nil end end
end

---------------------------------------------------------------------------
-- Plain heals: whoever the game says is healing you right now
---------------------------------------------------------------------------
local NEAR = { "target", "focus", "mouseover" }
for i = 1, 40 do NEAR[#NEAR + 1] = "nameplate" .. i end

local function IncomingHeals()
    if not UnitGetIncomingHeals then return end
    for _, u in ipairs(NEAR) do
        if Kind(u) == "stranger" then
            local ok, n = pcall(UnitGetIncomingHeals, "player", u)
            if ok then
                if isSecret(n) then H.healsHidden = true
                elseif n and n > 0 then H.healsRead = true; Want(u, "a heal", true) end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "CHAT_MSG_TEXT_EMOTE" }) do
    pcall(ev.RegisterEvent, ev, e)
end
for _, e in ipairs({ "UNIT_AURA", "UNIT_HEAL_PREDICTION", "UNIT_COMBAT" }) do
    pcall(ev.RegisterUnitEvent, ev, e, "player")
end
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "PLAYER_LOGIN" then
        C_Timer.NewTicker(0.5, function()
            if On() then try(Scan); try(SendDue) end
        end)
    elseif event == "PLAYER_ENTERING_WORLD" then
        settleUntil = GetTime() + 4
        seen = {}
    elseif not On() then
        return
    elseif event == "UNIT_AURA" or event == "PLAYER_REGEN_ENABLED" then
        try(Scan)
    elseif event == "UNIT_HEAL_PREDICTION" then
        try(IncomingHeals)
    elseif event == "UNIT_COMBAT" then
        -- arg2 = what happened. If the game hides it, take it as a heal rather than drop a real thanks.
        if isSecret(arg2) or arg2 == "HEAL" then lastHeal = GetTime() end
    elseif event == "CHAT_MSG_TEXT_EMOTE" then
        if H.echo and GetTime() < H.echo and not isSecret(arg1) and not isSecret(arg2) and arg2 == UnitName("player") then
            H.echo = nil
            H.Log("the game said: " .. tostring(arg1))
        end
    end
end)

-- Turning it on: buffs you already have don't count
function H.Changed()
    seen, queue = {}, {}
    settleUntil = GetTime() + 1
    H.Log(On() and "turned on" or "turned off")
end

function H.Show()
    local l = db() and db().thanksLog or {}
    local out = DEFAULT_CHAT_FRAME
    out:AddMessage("|cff33ff99Tendwell|r thanks log" .. (#l == 0 and ": nothing yet" or ":"))
    for i = math.max(1, #l - 9), #l do out:AddMessage("  " .. l[i]) end
end

-- For "Test all": looks, never emotes
function H.Report()
    local ids = IDs()
    if not ids then return nil, "the game won't list your buffs" end
    local named, hidden, unknown = 0, 0, 0
    for _, id in ipairs(ids) do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, "player", id)
        if ok and a and not isSecret(a) then
            if isSecret(a.sourceUnit) then hidden = hidden + 1
            elseif a.sourceUnit then named = named + 1 else unknown = unknown + 1 end
        end
    end
    local near = 0
    for _, u in ipairs(NEAR) do if Kind(u) == "stranger" then near = near + 1 end end
    return (On() and "on" or "off") .. ", buffs on you: " .. named .. " with a caster, " .. unknown .. " without, " .. hidden .. " hidden"
        .. "; strangers in view: " .. near
        .. "; heals " .. (H.healsRead and "readable" or H.healsHidden and "hidden" or "not seen yet")
        .. "; emote " .. ((C_ChatInfo and C_ChatInfo.PerformEmote and "PerformEmote") or (DoEmote and "DoEmote") or "MISSING")
end
