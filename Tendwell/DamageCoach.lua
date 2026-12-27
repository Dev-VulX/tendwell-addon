-- Tendwell 2.12.0: the damage coach (warrior, rogue, hunter, mage, shaman, priest, paladin, warlock, and druids in Cat Form).
--
-- During a fight: a light on the class bar for the one or two things worth keeping up. It lights when yours is gone or about to be.
-- After a fight: your damage, how much you kept those up, and how busy you were, next to your own average.
--
-- Nobody else's numbers are in here: we don't have good ones for WoW Forever, so you're only ever compared with yourself.
--
-- What the game allows: debuffs on enemies are hidden in a fight, so they're counted from your own casts (a miss still counts). Your own
-- buffs can be asked for by number. How long a debuff lasts is read from the game when it lets us (outside a fight) and remembered;
-- until then the classic time is used. Damage comes from the game's own meter after the fight.
--
-- Debugging: TendwellDB.coachLog (last 40 lines), in the Debug report and "Test all".

local T = _G.TendwellInternals
local D = {}
_G.TendwellDamage = D
if not T then return end

local SHORT, KEEP = 12, 60                 -- seconds a fight needs to count; fights kept
-- key, what the light is called, spells that count, seconds, self = it's on you (else on your target)
D.PLAN = {
    WARRIOR = { { "a", "Battle Shout", { "Battle Shout" }, 120, true } },
    ROGUE   = { { "a", "Slice and Dice", { "Slice and Dice" }, 21, true } },
    HUNTER  = { { "a", "Serpent Sting", { "Serpent Sting" }, 15 }, { "b", "Hunter's Mark", { "Hunter's Mark" }, 120 } },
    MAGE    = {},
    SHAMAN  = { { "a", "Flame Shock", { "Flame Shock" }, 12 } },
    PRIEST  = { { "a", "Shadow Word: Pain", { "Shadow Word: Pain" }, 18 } },
    PALADIN = { { "a", "Seal of Righteousness", { "Seal of Righteousness", "Seal of Command", "Seal of the Crusader", "Seal of Wisdom", "Seal of Light", "Seal of Justice" }, 30, true, "Your seal" } },
    WARLOCK = { { "a", "Corruption", { "Corruption" }, 18 }, { "b", "Curse of Agony", { "Curse of Agony", "Curse of the Elements", "Curse of Shadow", "Curse of Recklessness", "Curse of Weakness", "Curse of Tongues", "Curse of Doom" }, 24, false, "Your curse" } },
    DRUID   = { { "a", "Rake", { "Rake" }, 9 }, { "b", "Rip", { "Rip" }, 12 } },
}
-- Spells that don't last as long as the first one on their line.
local LASTS = { ["Curse of the Elements"] = 300, ["Curse of Shadow"] = 300, ["Curse of Recklessness"] = 120, ["Curse of Weakness"] = 120, ["Curse of Tongues"] = 30, ["Curse of Doom"] = 60 }
-- Things that go off by themselves or ride on a swing: not a button you had to find time for.
local FREE = { ["Auto Shot"] = true, ["Shoot"] = true, ["Auto Attack"] = true, ["Attack"] = true, ["Throw"] = true, ["Heroic Strike"] = true, ["Cleave"] = true, ["Raptor Strike"] = true, ["Maul"] = true }

local isSecret = issecretvalue or function() return false end
local function safe(v) if v == nil or isSecret(v) then return nil end return v end
local function db() return T.db() end
local function Plan() return D.PLAN[T.MyClass() or ""] end
local function Healing()
    local ok, r = pcall(UnitGroupRolesAssigned or function() end, "player")
    return ok and safe(r) == "HEALER" or T.IsHealer and T.IsHealer("player") or false
end
-- Druids: only as a cat. nil when the game won't say.
local function Playing()
    if T.MyClass() ~= "DRUID" then return true end
    local f = GetShapeshiftFormID and safe(GetShapeshiftFormID())
    return f == 1
end
function D.On() local d = db(); return d and d.damageCoach and Plan() ~= nil and not Healing() or false end

local function try(fn, ...)
    local ok, err = pcall(fn, ...)
    if ok then return true end
    if TendwellLogError then pcall(TendwellLogError, "caught", "damage coach: " .. tostring(err)) end
    local R = _G.DevVulxErrors
    if R and R.Caught then pcall(R.Caught, "Tendwell", "damage coach: " .. tostring(err)) end
end
function D.Log(text)
    local d = db()
    if not d then return end
    d.coachLog = d.coachLog or {}
    table.insert(d.coachLog, date("%m-%d %H:%M:%S") .. "  " .. text)
    while #d.coachLog > 40 do table.remove(d.coachLog, 1) end
end

---------------------------------------------------------------------------
-- What's up, and for how long
---------------------------------------------------------------------------
local names = {}
local function NameOf(id)
    if names[id] == nil then
        local n
        if C_Spell and C_Spell.GetSpellName then n = safe(C_Spell.GetSpellName(id)) end
        if not n and C_Spell and C_Spell.GetSpellInfo then local i = C_Spell.GetSpellInfo(id); n = i and safe(i.name) end
        names[id] = n
    end
    return names[id]
end
local function Find(spell)
    for _, p in ipairs(Plan() or {}) do for _, s in ipairs(p[3]) do if s == spell then return p end end end
end
local up = {}                               -- key -> { at, id, spell }, for the current target or yourself
local kept = {}                             -- target id -> its own copy of the target ones
local targetKey

local function Lasts(p, spell)
    local seen = db().coachTimes
    return seen and spell and seen[spell] or spell and LASTS[spell] or p[4]
end
-- Read the real length off the target when the game allows it.
local function Learn(p)
    if p[5] or not (C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName) then return end
    for _, s in ipairs(p[3]) do
        local ok, a = pcall(C_UnitAuras.GetAuraDataBySpellName, "target", s, "HARMFUL|PLAYER")
        local len = ok and type(a) == "table" and not isSecret(a) and safe(a.duration)
        if type(len) == "number" and len >= 3 and len <= 600 then
            local d = db(); d.coachTimes = d.coachTimes or {}
            if d.coachTimes[s] ~= len then d.coachTimes[s] = len; D.Log(s .. " lasts " .. len .. " seconds") end
        end
    end
end
-- Seconds left (0 when it's gone).
function D.Left(p)
    local u = up[p[1]]
    if not u then return 0 end
    local left = math.max(0, Lasts(p, u.spell) - (GetTime() - u.at))
    if p[5] and u.id and GetTime() - u.at > 1 and C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, u.id)
        if ok and a == nil and u.seen then return 0 end
        if ok and type(a) == "table" then u.seen = true; return math.max(left, 0.1) end
    end
    return left
end
function D.OnTarget()
    if targetKey then kept[targetKey] = {} end
    for _, p in ipairs(Plan() or {}) do
        if not p[5] then
            if targetKey then kept[targetKey][p[1]] = up[p[1]] end
            up[p[1]] = nil
        end
    end
    targetKey = safe(UnitGUID("target"))
    for k, v in pairs(targetKey and kept[targetKey] or {}) do up[k] = v end
end

---------------------------------------------------------------------------
-- The fight
---------------------------------------------------------------------------
local fight, casting, lastTick
local function Turn() local c = T.MyClass(); return (c == "ROGUE" or c == "DRUID") and 1 or 1.5 end
function D.OnStart() casting = GetTime() end
function D.OnStop() casting = nil end
function D.OnChannelStop()
    if fight and casting then fight.busy = fight.busy + math.max(0, math.min(15, GetTime() - casting) - Turn()) end
    casting = nil
end
function D.OnCast(id)
    id = safe(id)
    local spell = id and NameOf(id)
    if not spell or FREE[spell] then return end
    local now, p = GetTime(), Find(spell)
    if p then
        local early = D.Left(p) > Lasts(p, spell) * 0.5
        up[p[1]] = { at = now, id = id, spell = spell }
        if fight and early then fight.early = fight.early + 1; fight.earlyWhat = spell end
        if C_Timer then C_Timer.After(0.4, function() try(Learn, p) end) end
    end
    if fight then
        fight.presses = fight.presses + 1
        fight.busy = fight.busy + math.max(Turn(), casting and math.min(12, now - casting) or 0)
    end
end
function D.Tick()
    local now = GetTime()
    local gap = lastTick and math.min(2, now - lastTick) or 0
    lastTick = now
    if not fight then return end
    fight.ticks = fight.ticks + gap
    if Playing() then
        fight.mine = fight.mine + gap
        for _, p in ipairs(Plan()) do if D.Left(p) > 0 then fight.up[p[1]] = (fight.up[p[1]] or 0) + gap end end
    end
end

local function Known(p) for _, s in ipairs(p[3]) do if T.KnowsSpell(s) then return true end end return false end
-- The one thing to work on.
function D.Tip(r)
    if not r then return "Fight something and your first tip shows up here." end
    for _, p in ipairs(Plan() or {}) do
        local v = r.up[p[1]]
        if v and v < 50 and r.secs >= 20 and not (p[1] == "b" and T.MyClass() == "DRUID") then
            local what = p[6] or p[2]
            return what .. " was up " .. v .. "% of the fight. Put it up early, and again when its light comes on."
        end
    end
    if r.early >= 2 then return "You used " .. r.earlyWhat .. " again too soon " .. r.early .. " times. Wait for its light, and use that turn for something that hits." end
    if r.busy < 60 then return "You had a free hand " .. (100 - r.busy) .. "% of the fight. Have the next button ready before this one's done." end
    return "Nice work. You kept things up and stayed busy."
end
local function Finish(f, dps)
    local secs = f.ticks
    local r = { at = time(), secs = math.floor(secs + 0.5), dps = dps, up = {}, early = f.early, earlyWhat = f.earlyWhat, level = safe(UnitLevel("player")),
        busy = math.min(100, math.floor(f.busy / secs * 100 + 0.5)), rate = math.floor(f.presses / secs * 60 + 0.5) }
    local note = {}
    for _, p in ipairs(Plan()) do
        if Known(p) then r.up[p[1]] = math.min(100, math.floor((f.up[p[1]] or 0) / secs * 100 + 0.5)); note[#note + 1] = p[2] .. " " .. r.up[p[1]] .. "%" end
    end
    local d = db()
    local me = safe(UnitName("player")) or "?"
    d.coachFights = d.coachFights or {}
    d.coachFights[me] = d.coachFights[me] or {}
    local l = d.coachFights[me]
    l[#l + 1] = r
    while #l > KEEP do table.remove(l, 1) end
    D.Log(r.secs .. "s, damage " .. tostring(dps or "hidden") .. ", busy " .. r.busy .. "%, buttons a minute " .. r.rate .. ", early " .. r.early .. (#note > 0 and ", " .. table.concat(note, ", ") or ""))
    if D.win and D.win:IsShown() then D.Refresh() end
    if d.damageTips and (not D.tipAt or GetTime() - D.tipAt > 180) then
        D.tipAt = GetTime()
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Tendwell|r damage coach: " .. D.Tip(r))
    end
end
function D.Start() if D.On() then fight = { ticks = 0, mine = 0, busy = 0, presses = 0, early = 0, up = {} }; lastTick = GetTime() end end
function D.Stop()
    local f = fight
    fight, kept = nil, {}
    if not f or f.ticks < SHORT or f.mine < f.ticks * 0.7 or f.presses < 3 then return end
    C_Timer.After(1.5, function() try(function()
        local B = _G.TendwellBear
        Finish(f, B and B.Meter and B.Meter("DamageDone"))
    end) end)
end
local function List() local d = db(); return d and d.coachFights and d.coachFights[safe(UnitName("player")) or "?"] or {} end
D.List = List

---------------------------------------------------------------------------
-- The lights (made in Tendwell.lua, on the class bar)
---------------------------------------------------------------------------
function D.Lights(testing)
    local fighting = InCombatLockdown()
    for _, p in ipairs(Plan() or {}) do
        local s = T.CH["dmg" .. p[1]]
        if s and s:IsShown() then
            if not s.count then
                s.count = s:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge"); s.count:SetPoint("BOTTOMRIGHT", -1, 2); s.count:SetTextColor(1, 0.82, 0.36)
                s:HookScript("OnMouseUp", function() if not IsShiftKeyDown() then D.Show() end end)
            end
            local here = testing or (D.On() and Playing())
            s:SetAlpha(here and 1 or 0)
            local left = testing and 0 or D.Left(p)
            local lit = testing or (fighting and here and left < math.min(3, Lasts(p) * 0.2))
            s.lit:SetVertexColor(1, 1, 1, lit and 1 or 0); s.glow:SetVertexColor(1, 1, 1, lit and 0.9 or 0)
            s.count:SetText(left > 1 and left < 100 and math.ceil(left) or "")
        end
    end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function Label(p, font, x, y, w) local t = p:CreateFontString(nil, "ARTWORK", font); t:SetPoint("TOPLEFT", x, y); if w then t:SetWidth(w) end t:SetJustifyH("LEFT"); return t end
local function Build()
    local w = CreateFrame("Frame", "TendwellDamageCoach", UIParent, "BasicFrameTemplateWithInset")
    w:SetSize(440, 300); w:SetPoint("CENTER"); w:SetFrameStrata("DIALOG")
    w:SetMovable(true); w:EnableMouse(true); w:SetClampedToScreen(true); w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", w.StartMoving); w:SetScript("OnDragStop", w.StopMovingOrSizing)
    local title = type(w.TitleText) == "table" and w.TitleText
    if not title then title = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); title:SetPoint("TOP", 0, -6) end
    title:SetText("Damage coach")
    if UISpecialFrames then tinsert(UISpecialFrames, "TendwellDamageCoach") end
    Label(w, "GameFontNormal", 24, -42):SetText("Work on this")
    w.tip = Label(w, "GameFontHighlight", 24, -60, 390); w.tip:SetHeight(36); w.tip:SetJustifyV("TOP")
    Label(w, "GameFontNormalSmall", 220, -108):SetText("Last fight"); Label(w, "GameFontNormalSmall", 320, -108):SetText("Your average")
    w.rows = {}
    for i = 1, 4 do
        local y = -128 - (i - 1) * 28
        w.rows[i] = { Label(w, "GameFontHighlight", 24, y, 190), Label(w, "GameFontHighlightLarge", 220, y, 90), Label(w, "GameFontHighlightLarge", 320, y, 90) }
    end
    w.foot = Label(w, "GameFontDisableSmall", 24, -256, 392)
    w.foot:SetText("Fights of 12 seconds or more, this character only. Your average is your last 20 fights within two levels of now.")
    D.win = w
    return w
end
local function Average(get)
    local l, s, n, lvl = List(), 0, 0, safe(UnitLevel("player")) or 1
    for i = #l, 1, -1 do
        local v = n < 20 and math.abs((l[i].level or lvl) - lvl) <= 2 and get(l[i])
        if v then s, n = s + v, n + 1 end
    end
    return n > 0 and math.floor(s / n + 0.5) or nil
end
D.Average = Average
function D.Refresh()
    local w = D.win
    if not w then return end
    local l = List(); local r = l[#l]
    w.tip:SetText(D.Tip(r))
    local rows = { { "Damage a second", function(x) return x.dps end, "" }, { "Busy", function(x) return x.busy end, "%" } }
    for _, p in ipairs(Plan() or {}) do rows[#rows + 1] = { (p[6] or p[2]) .. " up", function(x) return x.up[p[1]] end, "%" } end
    for i, row in ipairs(w.rows) do
        local d = rows[i]
        local a, b = d and r and d[2](r), d and Average(d[2])
        row[1]:SetText(d and d[1] or ""); row[2]:SetText(d and (a and a .. d[3] or "--") or ""); row[3]:SetText(d and (b and b .. d[3] or "--") or "")
    end
end
function D.Show() local w = D.win or Build(); D.Refresh(); w:Show(); w:Raise() end
function D.Toggle() if D.win and D.win:IsShown() then D.win:Hide() else D.Show() end end
function D.Report()
    local t = {}
    for k, v in pairs(db().coachTimes or {}) do t[#t + 1] = k .. "=" .. v end
    table.sort(t)
    return (D.On() and "on" or "off") .. ", " .. #List() .. " fights kept, times read from the game: " .. (#t > 0 and table.concat(t, ", ") or "none yet")
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "PLAYER_LOGIN" }) do pcall(ev.RegisterEvent, ev, e) end
for _, e in ipairs({ "SUCCEEDED", "START", "FAILED", "INTERRUPTED", "CHANNEL_START", "CHANNEL_STOP" }) do pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_" .. e, "player") end
ev:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "PLAYER_LOGIN" then C_Timer.NewTicker(0.5, function() if D.On() then try(D.Tick) end end)
    elseif event == "PLAYER_REGEN_ENABLED" then try(D.Stop)
    elseif not D.On() then return
    elseif event == "PLAYER_REGEN_DISABLED" then try(D.Start)
    elseif event == "PLAYER_TARGET_CHANGED" then try(D.OnTarget)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then try(D.OnCast, spellID); if not D.channel then D.OnStop() end
    elseif event == "UNIT_SPELLCAST_START" then D.channel = nil; D.OnStart()
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then D.channel = true; D.OnStart()
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then D.channel = nil; try(D.OnChannelStop)
    else D.channel = nil; D.OnStop() end
end)
