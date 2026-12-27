-- Tendwell 2.11.0: the bear coach (druids).
--
-- During a fight: two lights on the class bar. Lacerate shows how many stacks you've put on your target and lights up
-- until it's at 5, or when it's about to fall off. Demoralizing Roar lights up when yours has run out.
-- After a fight: how you did next to your own average and next to other bears, and the one thing to work on.
-- 2.11.4: that one thing shows as big words on the screen, with a boom, and fades by itself (it used to be a chat line). Nothing shows after a good fight.
--
-- 2.11.5: Swipe comes first when there's more than one enemy. Lacerate's light waits until you've Swiped twice since the last one
-- joined, and stays off while there are three or more. The tip and score count Swipe on two enemies as doing it right.
--
-- 2.11.7: the boom is now an ugly horn (Media\Horn.ogg). The saved setting is still called bearBoom, so on or off carries over.
--
-- What the game allows (WoW Forever 1.60.1): the combat log is closed to add-ons and debuffs are hidden in a fight, but
-- your own casts can be read. So stacks and Roar time are counted from what you press; a Lacerate that misses still counts.
-- Damage taken comes from the game's own meter after the fight, when it's readable.
--
-- Other bears (B.PEERS): "gear" is a bear in the same gear, measured from a combat log on Dec 24, 2026 (4 fights, 3.6 minutes);
-- "top" is a level 60 bear played perfectly by a simulator (sixtysim.com, Dec 24, 2026).
--
-- Debugging: TendwellDB.bearLog (last 40 lines), in the Debug report and "Test all".

local T = _G.TendwellInternals
local B = {}
_G.TendwellBear = B
if not T then return end

local LAC_TIME, LAC_MAX, ROAR_TIME = 15, 5, 30
local SHORT, KEEP, PACK, HOLDS = 12, 60, 3, 2        -- seconds a fight needs to count; fights kept; enemies that make a pack; Swipes to hold a group before Lacerate
B.PEERS = {
    gear = { lac = 5, roar = 26, rate = 19, maul = 4 },
    top = { lac = 5, rate = 40, maul = 25 },
}

local isSecret = issecretvalue or function() return false end
local function safe(v) if v == nil or isSecret(v) then return nil end return v end
local function db() return T.db() end
function B.On() local d = db(); return d and d.bearCoach and T.MyClass() == "DRUID" or false end

local function try(fn, ...)
    local ok, err = pcall(fn, ...)
    if ok then return true end
    if TendwellLogError then pcall(TendwellLogError, "caught", "bear: " .. tostring(err)) end
    local R = _G.DevVulxErrors
    if R and R.Caught then pcall(R.Caught, "Tendwell", "bear: " .. tostring(err)) end
end

function B.Log(text)
    local d = db()
    if not d then return end
    d.bearLog = d.bearLog or {}
    table.insert(d.bearLog, date("%m-%d %H:%M:%S") .. "  " .. text)
    while #d.bearLog > 40 do table.remove(d.bearLog, 1) end
end

---------------------------------------------------------------------------
-- Watching the fight
---------------------------------------------------------------------------
local BUTTONS = { ["Swipe"] = "swipe", ["Lacerate"] = "lac", ["Demoralizing Roar"] = "roar", ["Faerie Fire"] = "ff", ["Faerie Fire (Feral)"] = "ff",
    ["Growl"] = "growl", ["Bash"] = "bash", ["Primal Bite"] = "bite", ["Maul"] = "maul" }
local names = {}
local function NameOf(id)
    if names[id] == nil then
        local n
        if C_Spell and C_Spell.GetSpellName then n = safe(C_Spell.GetSpellName(id)) end
        if not n and C_Spell and C_Spell.GetSpellInfo then local i = C_Spell.GetSpellInfo(id); n = i and safe(i.name) end
        if not n then return nil end
        names[id] = n
    end
    return names[id]
end

local fight                                 -- the fight going on
local stacks, stackAt, targetKey = 0, -99, nil   -- Lacerate on the current target
local kept = {}                             -- target id -> { stacks, when }, when the game lets us tell targets apart
local roarAt = -99

local function New()
    return { start = GetTime(), n = {}, best = 0, roarOn = 0, early = 0, bear = 0, ticks = 0, foes = 0, near = 0, held = 0 }
end

function B.OnTarget()
    if targetKey then kept[targetKey] = { stacks, stackAt } end
    targetKey = safe(UnitGUID("target"))
    local k = targetKey and kept[targetKey]
    stacks, stackAt = k and k[1] or 0, k and k[2] or -99
end

function B.Stacks()
    local left = LAC_TIME - (GetTime() - stackAt)
    if left <= 0 then return 0, 0 end
    return stacks, left
end
function B.RoarLeft() return math.max(0, ROAR_TIME - (GetTime() - roarAt)) end

function B.OnCast(id)
    id = safe(id)
    local key = id and BUTTONS[NameOf(id) or ""]
    if not key then return end
    local now = GetTime()
    if key == "lac" then
        stacks = math.min(LAC_MAX, (B.Stacks()) + 1)
        stackAt = now
        if fight then fight.best = math.max(fight.best, stacks) end
    elseif key == "roar" then
        -- too soon only if nobody new has joined since the last one
        if fight and B.RoarLeft() > 10 and fight.foes <= (fight.roarFoes or 0) then fight.early = fight.early + 1 end
        roarAt = now
        if fight then fight.roarFoes = fight.foes end
    end
    if fight then
        fight.n[key] = (fight.n[key] or 0) + 1
        if key == "swipe" then fight.held = fight.held + 1 end
    end
end

-- Enemies fighting nearby, from nameplates. nil when the game won't say.
local function Foes()
    local n, read = 0, false
    for i = 1, 40 do
        local u = "nameplate" .. i
        local there = safe(UnitExists(u))
        if there then
            local foe, busy = safe(UnitCanAttack("player", u)), safe(UnitAffectingCombat(u))
            if foe ~= nil and busy ~= nil then
                read = true
                if foe and busy then n = n + 1 end
            end
        end
    end
    return read and n or nil
end

local lastTick
function B.Tick()
    local now = GetTime()
    local gap = lastTick and math.min(2, now - lastTick) or 0
    lastTick = now
    if not fight then return end
    fight.ticks = fight.ticks + gap
    if T.InBear() then
        fight.bear = fight.bear + gap
        if B.RoarLeft() > 0 then fight.roarOn = fight.roarOn + gap end
    end
    local f = Foes()
    if f then
        fight.sawFoes = true
        fight.foes = math.max(fight.foes, f)
        if f > fight.near then fight.held = 0 end                   -- somebody new to hold
        fight.near = f
    end
end
-- Swipe before Lacerate right now? Yes for a pack, and for two until you've Swiped enough to hold them both.
function B.SwipeFirst()
    if not (fight and fight.sawFoes) then return false end
    return fight.near >= PACK or (fight.near == 2 and fight.held < HOLDS)
end

---------------------------------------------------------------------------
-- After the fight
---------------------------------------------------------------------------
local function Grade(r)
    -- Out of 100: Lacerate 40 (Swipe on a pack), Roar 30, keeping busy 30.
    -- On two, either one is right: Swipe to hold them both, or Lacerate once you have them.
    local main = r.pack and math.min(1, r.swipe / 14) or r.two and math.min(1, math.max(r.lac / LAC_MAX, r.swipe / 14)) or (r.lac / LAC_MAX)
    return math.floor(main * 40 + math.min(1, r.roar / 80) * 30 + math.min(1, r.rate / B.PEERS.gear.rate) * 30 + 0.5)
end

-- The one thing to work on: the full tip for the window, then a short one for the screen.
local NICE = "Nice work. Lacerate, Roar and your pace all looked good."
function B.Tip(r)
    if not r then return "Fight something in Bear Form and your first tip shows up here." end
    if r.two then
        if r.swipe < 5 and r.lac < 4 then return "There was more than one enemy. Swipe a couple of times first to hold them all, then stack Lacerate on the one you're hitting.", "Swipe first to hold them all, then Lacerate" end
    elseif not r.pack and r.lac < 4 and r.knowsLac ~= false then
        if r.lac == 0 then return "You didn't use Lacerate. On a single enemy, stack it to 5.", "Use Lacerate: stack it to 5" end
        return "Lacerate got to " .. r.lac .. " of 5. On a single enemy, keep pressing it until it's at 5, then Swipe or Maul with what's left.",
            "Lacerate only got to " .. r.lac .. ". Stack it to 5"
    end
    if r.early >= 2 then return "You used Demoralizing Roar again too soon " .. r.early .. " times. It lasts 30 seconds, so save that rage for " .. (r.pack and "Swipe." or "Lacerate."), "Too many Roars. It lasts 30 seconds" end
    if r.roar < 60 then return "Demoralizing Roar was up " .. r.roar .. "% of the fight. Use it once at the pull, then again when its light comes on. You take less damage while it's up.", "Keep Demoralizing Roar up. It was only up " .. r.roar .. "%" end
    if r.pack and r.swipe < 10 then return "That was a pack. Swipe hits three at once, so lean on it more when there are three or more.", "Swipe more on big packs" end
    if r.ff == 0 then return "Faerie Fire is free in Bear Form and builds threat. Use it on the pull.", "Open with Faerie Fire. It's free" end
    if r.rate < 14 then return "There were long gaps between buttons. Faerie Fire costs no rage, so use it while you wait.", "Fill the gaps with Faerie Fire" end
    return NICE
end

---------------------------------------------------------------------------
-- The words on the screen: one thing to do better, with a horn. No box, and the mouse goes straight through. They fade by themselves,
-- never show in a fight, and go away when one starts. "Show me" in the settings makes them draggable until they fade.
---------------------------------------------------------------------------
local HOLD, FADE = 5, 1
local function PlacePop(f)
    local p = db().bearPopAt
    f:ClearAllPoints()
    if type(p) == "table" and p[1] and p[2] then f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", p[1], p[2]) else f:SetPoint("TOP", UIParent, "TOP", 0, -190) end
end
local function BuildPop()
    local f = CreateFrame("Frame", nil, UIParent)       -- no name on purpose, so Skin.lua doesn't dress it as a window
    f:SetSize(640, 60); f:SetFrameStrata("HIGH"); f:SetClampedToScreen(true)
    f:SetMovable(true); f:RegisterForDrag("LeftButton"); f:EnableMouse(false)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.text:SetPoint("CENTER"); f.text:SetWidth(640); f.text:SetJustifyH("CENTER")
    local face = f.text:GetFont()
    if face then f.text:SetFont(face, 26, "OUTLINE") end
    f.text:SetTextColor(1, 0.82, 0.36); f.text:SetShadowColor(0, 0, 0, 1); f.text:SetShadowOffset(2, -2)
    f:SetScript("OnUpdate", function(self, gap)
        if self.moving then self.left = math.max(self.left, FADE + 2) else self.left = self.left - gap end
        if self.left <= 0 then self:Hide() return end
        self:SetAlpha(math.min(1, self.left / FADE))
    end)
    f:SetScript("OnDragStart", function(self) self.moving = true; self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self.moving = nil; self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        if x and y then db().bearPopAt = { x, y }; PlacePop(self) end
    end)
    f:Hide()
    B.pop = f
    return f
end
-- Our own horn. A new sound file only loads after the game restarts, so until then one of the game's own warnings stands in.
function B.Horn()
    if not db().bearBoom then return "off" end
    local ok, plays = pcall(PlaySoundFile, "Interface\\AddOns\\Tendwell\\Media\\Horn.ogg", "Master")
    if ok and plays then return "horn" end
    pcall(PlaySound, 12197, "Master")
    return "stand-in (restart the game for the horn)"
end
function B.Pop(text, testing)
    B.waiting = nil
    local f = B.pop or BuildPop()
    PlacePop(f)
    f:EnableMouse(testing and true or false)
    f.text:SetText(text)
    f:SetHeight(math.max(40, math.ceil(f.text:GetStringHeight() or 30) + 8))
    f.left = (testing and 10 or HOLD) + FADE
    f:SetAlpha(1); f:Show()
    B.Log("on screen: " .. text .. " Sound: " .. B.Horn())
end
function B.HidePop() if B.pop then B.pop.moving = nil; B.pop:Hide() end end
-- After a fight that counted. A good one shows nothing.
function B.AfterFight(r)
    B.waiting = nil
    if not db().bearTips then return end
    local tip, short = B.Tip(r)
    if tip == NICE then B.Log("nothing on screen, good fight") return end
    short = short or tip
    if InCombatLockdown() then B.waiting = short; B.Log("waits, already in the next fight") return end
    B.Pop(short)
end

local function Finish(f, done, taken)
    local secs = f.ticks
    local presses = 0
    for k, n in pairs(f.n) do if k ~= "maul" then presses = presses + n end end
    local per = function(n) return math.floor((n or 0) / secs * 600 + 0.5) / 10 end
    local r = { at = time(), secs = math.floor(secs + 0.5), lac = f.best, roar = math.floor(f.roarOn / secs * 100 + 0.5), early = f.early,
        rate = per(presses), maul = per(f.n.maul), swipe = per(f.n.swipe), ff = f.n.ff or 0, pack = f.sawFoes and f.foes >= PACK or nil,
        -- two enemies, or the game hid how many there were and you Swiped like there was a group
        two = (f.sawFoes and f.foes == 2) or (not f.sawFoes and (f.n.swipe or 0) >= 2) or nil,
        foes = f.sawFoes and f.foes or nil, taken = taken, done = done, knowsLac = T.KnowsSpell("Lacerate") }
    r.score = Grade(r)
    local d = db()
    d.bearFights = d.bearFights or {}
    table.insert(d.bearFights, r)
    while #d.bearFights > KEEP do table.remove(d.bearFights, 1) end
    B.Log(r.secs .. "s, score " .. r.score .. ", lacerate " .. r.lac .. ", roar " .. r.roar .. "%, early " .. r.early .. ", rate " .. r.rate .. ", maul " .. r.maul
        .. ", swipe " .. r.swipe .. ", enemies " .. tostring(r.foes or "hidden") .. ", taken " .. tostring(taken or "hidden"))
    if B.win and B.win:IsShown() then B.Refresh() end
    B.AfterFight(r)
end

-- Your line on the game's own meter for the fight that just ended.
local function Meter(kind)
    local M, E = C_DamageMeter, Enum and Enum.DamageMeterType
    if not (M and M.GetCombatSessionFromType and E and E[kind]) then return nil end
    local which = Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current or 1
    local ok, s = pcall(M.GetCombatSessionFromType, which, E[kind])
    if not ok or type(s) ~= "table" or type(s.combatSources) ~= "table" then return nil end
    for _, x in ipairs(s.combatSources) do
        if safe(x.isLocalPlayer) or (safe(x.name) and safe(x.name) == safe(UnitName("player"))) then
            local v = safe(x.amountPerSecond)
            return v and math.floor(v + 0.5)
        end
    end
end
B.Meter = Meter

function B.Start() B.HidePop(); if B.On() then fight = New(); lastTick = GetTime() end end
function B.Stop()
    local f = fight
    fight, kept = nil, {}
    if not f then return end
    if f.ticks < SHORT or f.bear < f.ticks * 0.7 then                -- too short, or mostly not a bear
        if B.waiting and db().bearTips then B.Pop(B.waiting) end     -- the tip from the fight before this one
        return
    end
    C_Timer.After(1.5, function() try(function() Finish(f, Meter("DamageDone"), Meter("DamageTaken")) end) end)
end

local function Average(list, key, from)
    local s, n = 0, 0
    for i = math.max(1, #list - (from or 30) + 1), #list do
        local r = list[i]
        if r[key] and not (key == "lac" and r.pack) then s, n = s + r[key], n + 1 end
    end
    return n > 0 and s / n or nil
end
B.Average = Average

---------------------------------------------------------------------------
-- The lights (made in Tendwell.lua, on the class bar)
---------------------------------------------------------------------------
function B.Lights(testing)
    local CH = T.CH
    local L, R = CH.lac, CH.roar
    if not (L or R) then return end
    local bear = T.InBear()
    local fighting = InCombatLockdown()
    for _, s in ipairs({ L or false, R or false }) do
        if s then
            if not s.count then
                s.count = s:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
                s.count:SetPoint("BOTTOMRIGHT", -1, 2)
                s:HookScript("OnMouseUp", function() if not IsShiftKeyDown() then B.Show() end end)
            end
            s:SetAlpha((bear == false and not testing) and 0 or 1)
        end
    end
    if L and L:IsShown() then
        local n, left = B.Stacks()
        if testing then n, left = 3, 9 end
        local lit = testing or (fighting and bear ~= false and (n < LAC_MAX or left < 4) and not B.SwipeFirst())
        L.lit:SetVertexColor(1, 1, 1, lit and 1 or 0); L.glow:SetVertexColor(1, 1, 1, lit and left > 0 and left < 4 and 0.9 or 0)
        L.count:SetText(n > 0 and n or "")
        if n >= LAC_MAX then L.count:SetTextColor(0.3, 1, 0.4) else L.count:SetTextColor(1, 0.82, 0.36) end
    end
    if R and R:IsShown() then
        local left = testing and 0 or B.RoarLeft()
        local lit = testing or (fighting and bear ~= false and left < 2)
        R.lit:SetVertexColor(1, 1, 1, lit and 1 or 0); R.glow:SetVertexColor(1, 1, 1, lit and 0.9 or 0)
        R.count:SetText(left > 0 and math.ceil(left) or "")
    end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local GOLD, GREEN, BLUE = { 1, 0.82, 0.36 }, { 0.36, 0.86, 0.48 }, { 0.45, 0.52, 0.95 }
local ROWS = {
    { "lac", "Lacerate stacks", 5, "%.1f", "How high you stacked Lacerate on one enemy. Packs of three or more aren't counted." },
    { "roar", "Roar up", 100, "%d%%", "How much of the fight your Demoralizing Roar was running." },
    { "rate", "Buttons a minute", 40, "%.0f", "Swipe, Lacerate, Roar, Faerie Fire and the rest. Rage holds everybody back at lower levels." },
    { "maul", "Mauls a minute", 25, "%.1f", "Maul rides on your next swing, so it doesn't cost you a turn." },
}

local function Label(p, font, x, y, w, just)
    local t = p:CreateFontString(nil, "ARTWORK", font)
    t:SetPoint("TOPLEFT", x, y)
    if w then t:SetWidth(w) end
    t:SetJustifyH(just or "LEFT")
    return t
end
local function Bar(p, w, h, c)
    local b = CreateFrame("StatusBar", nil, p)
    b:SetSize(w, h)
    b:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    b:SetStatusBarColor(c[1], c[2], c[3], 0.9)
    local back = b:CreateTexture(nil, "BACKGROUND"); back:SetAllPoints(); back:SetColorTexture(1, 1, 1, 0.07)
    return b
end

local function Build()
    local w = CreateFrame("Frame", "TendwellBearCoach", UIParent, "BasicFrameTemplateWithInset")
    w:SetSize(560, 468)
    w:SetPoint("CENTER")
    w:SetFrameStrata("DIALOG")
    w:SetMovable(true); w:EnableMouse(true); w:SetClampedToScreen(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", w.StartMoving)
    w:SetScript("OnDragStop", w.StopMovingOrSizing)
    local title = type(w.TitleText) == "table" and w.TitleText
    if not title then title = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); title:SetPoint("TOP", 0, -6) end
    title:SetText("Bear coach")
    if UISpecialFrames then tinsert(UISpecialFrames, "TendwellBearCoach") end

    w.score = Label(w, "GameFontNormalHuge", 24, -44, 90)
    w.sub = Label(w, "GameFontHighlightSmall", 24, -70, 130)
    w.tipHead = Label(w, "GameFontNormal", 160, -42, 370); w.tipHead:SetText("Work on this")
    w.tip = Label(w, "GameFontHighlight", 160, -60, 370); w.tip:SetHeight(48); w.tip:SetJustifyV("TOP")

    local COLS = { { "Last fight", GOLD }, { "Your average", BLUE }, { "Bear in your gear", GREEN }, { "Best at 60", GREEN } }
    for i, c in ipairs(COLS) do
        local t = Label(w, "GameFontNormalSmall", 148 + (i - 1) * 98, -124, 92); t:SetText(c[1]); t:SetTextColor(c[2][1], c[2][2], c[2][3])
    end
    w.rows = {}
    for i, d in ipairs(ROWS) do
        local y = -146 - (i - 1) * 42
        local row = CreateFrame("Frame", nil, w)
        row:SetSize(520, 36); row:SetPoint("TOPLEFT", 20, y); row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(d[2], 1, 0.82, 0.36); GameTooltip:AddLine(d[5], 1, 1, 1, true); GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        local name = Label(row, "GameFontHighlight", 4, -8, 122); name:SetText(d[2])
        row.cells = {}
        for c = 1, 4 do
            local col = COLS[c][2]
            local cell = { text = Label(row, "GameFontHighlightLarge", 128 + (c - 1) * 98, -2, 88), bar = Bar(row, 86, 5, col) }
            cell.bar:SetPoint("TOPLEFT", 128 + (c - 1) * 98, -24)
            cell.bar:SetMinMaxValues(0, d[3])
            if c > 2 then cell.bar:SetAlpha(0.7) end
            row.cells[c] = cell
        end
        w.rows[i] = row
    end

    w.histHead = Label(w, "GameFontNormal", 24, -322, 300); w.histHead:SetText("Your last 20 bear fights")
    w.trend = Label(w, "GameFontHighlightSmall", 300, -324, 236, "RIGHT")
    w.bars = {}
    for i = 1, 20 do
        local b = CreateFrame("Frame", nil, w)
        b:SetSize(23, 74); b:SetPoint("TOPLEFT", 24 + (i - 1) * 25.6, -344); b:EnableMouse(true)
        local back = b:CreateTexture(nil, "BACKGROUND"); back:SetAllPoints(); back:SetColorTexture(1, 1, 1, 0.05)
        b.fill = b:CreateTexture(nil, "ARTWORK"); b.fill:SetPoint("BOTTOMLEFT"); b.fill:SetPoint("BOTTOMRIGHT"); b.fill:SetHeight(1)
        b:SetScript("OnEnter", function(self)
            local r = self.r
            if not r then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Score " .. r.score .. (r.pack and " (a pack)" or ""), 1, 0.82, 0.36)
            GameTooltip:AddLine(date("%b %d, %I:%M %p", r.at) .. ", " .. r.secs .. " seconds" .. (r.foes and r.foes > 0 and (", " .. r.foes .. (r.foes == 1 and " enemy" or " enemies")) or ""), 0.7, 0.7, 0.7)
            if r.taken then GameTooltip:AddLine("Took " .. r.taken .. " damage a second", 1, 1, 1) end
            if r.done then GameTooltip:AddLine("Did " .. r.done .. " damage a second", 1, 1, 1) end
            GameTooltip:AddLine((B.Tip(r)), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        w.bars[i] = b
    end
    w.foot = Label(w, "GameFontDisableSmall", 24, -430, 516)
    w.foot:SetText("Fights of 12 seconds or more. \"Bear in your gear\" is one real bear over four fights; \"Best at 60\" is a perfect simulated one.")
    B.win = w
    return w
end

function B.Refresh()
    local w = B.win
    if not w then return end
    local list = db().bearFights or {}
    local r = list[#list]
    w.score:SetText(r and r.score or "--")
    w.sub:SetText(r and ("out of 100\nlast fight, " .. r.secs .. "s") or "no fights yet")
    w.tip:SetText((B.Tip(r)))
    for i, d in ipairs(ROWS) do
        local key, vals = d[1], {}
        vals[1] = r and not (key == "lac" and r.pack) and r[key] or nil
        vals[2] = Average(list, key)
        vals[3], vals[4] = B.PEERS.gear[key], B.PEERS.top[key]
        for c = 1, 4 do
            local cell, v = w.rows[i].cells[c], vals[c]
            local whole = key == "roar" and v and math.floor(v + 0.5) or v
            cell.text:SetText(whole and d[4]:format(whole) or (c == 1 and r and r.pack and key == "lac" and "pack" or "--"))
            cell.bar:SetValue(v and math.min(d[3], v) or 0)
        end
    end
    local first = math.max(0, #list - 20)
    for i, b in ipairs(w.bars) do
        local x = list[first + i]
        b.r = x
        b.fill:SetHeight(x and math.max(2, x.score / 100 * 74) or 1)
        local c = not x and { 1, 1, 1, 0 } or x.score >= 80 and { 0.36, 0.86, 0.48, 0.95 } or x.score >= 55 and { 1, 0.82, 0.36, 0.95 } or { 0.92, 0.45, 0.40, 0.95 }
        b.fill:SetColorTexture(c[1], c[2], c[3], c[4])
    end
    -- the last 10 against the 10 before
    local text = ""
    if #list >= 20 then
        local new, old = 0, 0
        for i = 1, 10 do new = new + list[#list - i + 1].score; old = old + list[#list - i - 9].score end
        local diff = math.floor((new - old) / 10 + 0.5)
        text = diff > 2 and ("|cff5cdb7aUp " .. diff .. " points lately|r") or diff < -2 and ("|cffeb7366Down " .. -diff .. " points lately|r") or "Holding steady"
    end
    w.trend:SetText(text)
end

function B.Show()
    local w = B.win or Build()
    B.Refresh()
    w:Show()
    w:Raise()
end
function B.Toggle() if B.win and B.win:IsShown() then B.win:Hide() else B.Show() end end

function B.Report()
    local d = db()
    return (B.On() and "on" or "off") .. ", " .. #(d.bearFights or {}) .. " fights kept, enemies " .. tostring(Foes() or "not readable or none near")
        .. ", pop-up " .. (d.bearTips and "on" or "off") .. ", sound " .. (d.bearBoom and "on" or "off") .. ", meter " .. (C_DamageMeter and "there" or "MISSING") .. ", your damage taken last fight " .. tostring(Meter("DamageTaken") or "not readable")
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "PLAYER_LOGIN" }) do pcall(ev.RegisterEvent, ev, e) end
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player")
ev:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "PLAYER_LOGIN" then C_Timer.NewTicker(0.5, function() if B.On() then try(B.Tick) end end)
    elseif not B.On() then return
    elseif event == "PLAYER_REGEN_DISABLED" then try(B.Start)
    elseif event == "PLAYER_REGEN_ENABLED" then try(B.Stop)
    elseif event == "PLAYER_TARGET_CHANGED" then try(B.OnTarget)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then try(B.OnCast, spellID) end
end)
