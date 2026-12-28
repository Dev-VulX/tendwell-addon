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
-- 2.11.8: what you pull with counts. The game only says a fight has started after the pull lands, so an opening Faerie Fire used to be
-- missed. Casts from the last few seconds before the fight are now added to it. And Demoralizing Roar never counts against you;
-- its light also comes on when somebody new joins the fight. Enemies are counted by who has you on their threat list: the game kept saying
-- nobody was in combat, so groups went unnoticed.
-- 2.11.11: one exception: a Roar on the same lone enemy while yours still has more than 5 seconds left is mentioned after the fight.
-- With adds, a new target, or when the game hides how many enemies there are, it's never mentioned. The score doesn't change either way.
-- 2.11.16: that warning never came, for two reasons: enemies were only counted from nameplates (his were off, so the count was always
-- hidden and hidden meant quiet), and fights under 12 seconds were skipped. Now only enemies your group is fighting are counted, from
-- nameplates or else from who you and your group have targeted; it comes after a fight of any length, and before any other tip.
-- With two or more enemies it still never comes. A Roar that missed can't be told from one that landed. Every repeat is in the log with the reason.
-- Threat watch (groups only): a small list during the fight of who has a mob that should be yours and who's close to pulling one,
-- and afterwards how much you held, who pulled off you and how fast you got it back.
--
-- 2.13.1: groups are pulled his way: Swipe once (it hits three), Tab and Lacerate each enemy once, then Swipe. So with two or more, Lacerate's
-- light comes on after one Swipe, for any enemy that hasn't had one, and its number is how many have ("2/4"). The score and tips for a pack go by
-- that: Lacerates count along with Swipes, and up to 4 enemies are expected to get one. When the game hides which enemy is which, a Lacerate after
-- changing target counts as a new one. A lone enemy is still 5 stacks.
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
local PULL = 6                                       -- seconds before a fight starts that still count as the pull
local SHORT, KEEP, PACK, HOLDS = 12, 60, 3, 1        -- seconds a fight needs to count; fights kept; enemies that make a pack; Swipes to hold a group before Lacerate
local SPREAD = 4                                     -- the most enemies in a pack that are expected to get a Lacerate each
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
local opening = {}                          -- casts before the fight has started: { key, when }

local sameMob = false                       -- your last Roar was in this fight, and you haven't changed target since
local function New()
    return { start = GetTime(), n = {}, best = 0, roarOn = 0, bear = 0, ticks = 0, foes = 0, near = 0, held = 0, tags = {}, spread = 0, ours = 0 }
end

-- Lacerate, one on each enemy: which ones have had it this fight.
local tagged = false                        -- your target has had one since you picked it (for when the game hides which enemy it is)
local function Tag()
    if targetKey then
        if not fight.tags[targetKey] then fight.tags[targetKey] = true; if not tagged then fight.spread = fight.spread + 1 end end
    elseif not tagged then fight.spread = fight.spread + 1 end
    tagged = true
end
local function Tagged() return tagged or (fight and targetKey and fight.tags[targetKey]) or false end

function B.OnTarget()
    if targetKey then kept[targetKey] = { stacks, stackAt } end
    targetKey = safe(UnitGUID("target"))
    sameMob, tagged = false, false
    local k = targetKey and kept[targetKey]
    stacks, stackAt = k and k[1] or 0, k and k[2] or -99
end

function B.Stacks()
    local left = LAC_TIME - (GetTime() - stackAt)
    if left <= 0 then return 0, 0 end
    return stacks, left
end
function B.RoarLeft() return math.max(0, ROAR_TIME - (GetTime() - roarAt)) end

local function Count(key)
    fight.n[key] = (fight.n[key] or 0) + 1
    if key == "swipe" then fight.held = fight.held + 1 end
end
function B.OnCast(id)
    id = safe(id)
    local key = id and BUTTONS[NameOf(id) or ""]
    if not key then return end
    local now = GetTime()
    if key == "lac" then
        stacks = math.min(LAC_MAX, (B.Stacks()) + 1)
        stackAt = now
        if fight then fight.best = math.max(fight.best, stacks); Tag() end
    elseif key == "roar" then
        if fight then
            local f, from = B.RoarFoes()
            local left = B.RoarLeft()
            if left > 5 then
                local why = not sameMob and "new target" or not f and "enemies hidden" or f > 1 and "more than one enemy" or (fight.roarFoes or 1) > 1 and "a pack at the last one" or nil
                if not why then fight.extra = (fight.extra or 0) + 1 end
                B.Log("Roar again with " .. math.floor(left + 0.5) .. "s left, enemies " .. tostring(f or "hidden") .. " (" .. from .. "): " .. (why and "fine, " .. why or "counted"))
            end
            fight.roarFoes = f
            sameMob = true
        end
        roarAt = now
        if fight then fight.roared = fight.near end
    end
    if fight then Count(key)
    else
        opening[#opening + 1] = { key, now }
        while #opening > 10 do table.remove(opening, 1) end
    end
end
-- The fight has started: what you pulled with is part of it.
local function AddOpening()
    local now, said = GetTime(), {}
    for _, c in ipairs(opening) do
        if now - c[2] <= PULL then
            Count(c[1]); said[#said + 1] = c[1]
            if c[1] == "roar" then sameMob = true end
            if c[1] == "lac" then fight.best = math.max(fight.best, (B.Stacks())); Tag() end
        end
    end
    wipe(opening)
    fight.pull = #said > 0 and table.concat(said, "+") or nil
end

-- Enemies fighting you or your group, from nameplates: on your threat list, or in combat. nil when the game won't say.
local function Foes()
    local n = 0
    for i = 1, 40 do
        local u = "nameplate" .. i
        if safe(UnitExists(u)) and safe(UnitCanAttack("player", u)) then
            if safe(UnitThreatSituation("player", u)) ~= nil or safe(UnitAffectingCombat(u)) then n = n + 1 end
        end
    end
    return n > 0 and n or nil                                        -- in a fight, none means we can't tell
end

B.Foes = Foes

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
        if f > fight.near and fight.near > 0 then fight.held = 0 end   -- somebody new to hold (the first look keeps the Swipe you pulled with)
        fight.near = f
        fight.roared = math.min(fight.roared or 0, f)
    end
    fight.ours = math.max(fight.ours, (B.RoarFoes()) or 0)           -- leaves out somebody else's fight nearby
end
-- More than one enemy right now?
local function Group() return fight and fight.sawFoes and fight.near >= 2 or false end
-- Swipe before Lacerate right now? With two or more, until you've Swiped once since the last one joined.
function B.SwipeFirst() return Group() and fight.held < HOLDS end
-- Should Lacerate be lit? With a group: once on each enemy, then back to Swipe. Alone, or once the last two have theirs: stack to 5.
function B.LacerateNow(n, left)
    if B.SwipeFirst() then return false end
    if Group() then
        if not Tagged() and (targetKey or fight.spread < fight.foes) then return true end
        if fight.near >= PACK or fight.spread < 2 then return false end
    end
    return n < LAC_MAX or left < 4
end

-- Somebody has joined since your last Roar, so they don't have it yet.
function B.NewToRoar() return fight and fight.sawFoes and fight.near > (fight.roared or 0) or false end

---------------------------------------------------------------------------
-- Threat watch: who has what, during the fight and after
---------------------------------------------------------------------------
local CLOSE, ROWMAX = 70, 5                 -- percent of a pull that counts as close; lines on the screen
local mates = {}                            -- { unit, name, class }: read before the fight, because names can be hidden in one
local function ReadMates()
    wipe(mates)
    local raid = IsInRaid and IsInRaid()
    for i = 1, raid and 40 or 4 do
        local u = (raid and "raid" or "party") .. i
        if safe(UnitExists(u)) and not safe(UnitIsUnit(u, "player")) then
            local name = safe(UnitName(u)) or ("Group member " .. i)
            local _, class = UnitClass(u)
            mates[#mates + 1] = { unit = u, name = name, class = safe(class) }
            local pet = (raid and "raidpet" or "partypet") .. i
            if safe(UnitExists(pet)) then mates[#mates + 1] = { unit = pet, name = name .. "'s pet", class = safe(class) } end
        end
    end
end

-- How many enemies you or your group are fighting, for Roar. Somebody else's fight nearby doesn't count. nil when the game won't say.
local function OnList(who, mob) local v = UnitThreatSituation(who, mob); return isSecret(v) or v ~= nil end
function B.RoarFoes()
    local function Ours(u)
        if not (safe(UnitExists(u)) and safe(UnitCanAttack("player", u))) or safe(UnitIsDeadOrGhost(u)) then return false end
        if OnList("player", u) then return true end              -- a hidden answer still means it's on the list
        for _, m in ipairs(mates) do if OnList(m.unit, u) then return true end end
        return false
    end
    local n = 0
    for i = 1, 40 do if Ours("nameplate" .. i) then n = n + 1 end end
    if n > 0 then return n, "nameplates" end
    if #mates == 0 then return nil, "alone, no nameplates" end                       -- nobody else's target to go by, so better quiet than wrong
    local ids = {}
    local look = { "target", "focus", "pettarget" }
    for _, m in ipairs(mates) do look[#look + 1] = m.unit .. "target" end
    for _, u in ipairs(look) do
        if Ours(u) then
            local id = safe(UnitGUID(u))
            if not id then
                if u ~= "target" and not safe(UnitIsUnit(u, "target")) then return nil, "targets, can't compare" end
                id = "target"
            end
            if not ids[id] then ids[id] = true; n = n + 1 end
        end
    end
    return n > 0 and n or nil, "targets"
end

local function NewWatch() return { mobs = {}, mine = 0, off = 0, lost = 0, back = 0, backs = 0, who = {}, secs = 0, read = false } end
local watch

local function Threat(unit, mob)            -- status 0 to 3 (2 and up: it's on them), percent of the way to pulling it
    local st = safe(UnitThreatSituation(unit, mob))
    local ok, tanking, _, pct = pcall(UnitDetailedThreatSituation, unit, mob)
    if not ok then return st end
    if st == nil and safe(tanking) then st = 3 end
    return st, safe(pct)
end

local lastWatch
function B.WatchThreat()
    if not (fight and watch) then return end
    local now = GetTime()
    local gap = lastWatch and math.min(1, now - lastWatch) or 0
    lastWatch = now
    if #mates == 0 or not T.InBear() then if B.panel and not B.panel.testing then B.panel:Hide() end return end
    watch.secs = watch.secs + gap
    local rows, held, all, seen = {}, 0, 0, {}
    local plated                                                     -- your target has a nameplate, so it's been looked at
    for i = 1, 41 do
        local u = i == 41 and "target" or "nameplate" .. i
        local there = safe(UnitExists(u))
        local isTarget = there and (i == 41 or safe(UnitIsUnit(u, "target")))
        if i < 41 and isTarget then plated = true end
        if i == 41 and (plated or (all > 0 and not safe(UnitGUID(u)))) then there = false end
        if there and safe(UnitCanAttack("player", u)) and not safe(UnitIsDeadOrGhost(u)) then
            local st = Threat("player", u)
            local id = safe(UnitGUID(u)) or u
            local top, topPct, owner
            for _, m in ipairs(mates) do
                local s2, pct = Threat(m.unit, u)
                if s2 and s2 >= 2 then owner = m end
                if not pct and s2 == 1 then pct = 99 end               -- the number is hidden, but they've passed you
                if pct and pct > (topPct or 0) then top, topPct = m, pct end
            end
            if owner and UnitGroupRolesAssigned and safe(UnitGroupRolesAssigned(owner.unit)) == "TANK" then seen[id] = true end   -- the other tank's mob
            if (st or owner) and not seen[id] then
                seen[id] = true
                watch.read = true
                all = all + 1
                local mob = watch.mobs[id]
                if not mob then mob = {}; watch.mobs[id] = mob end
                mob.name = safe(UnitName(u)) or mob.name or "a mob"
                if st and st >= 2 then
                    held = held + 1
                    watch.mine = watch.mine + gap
                    if mob.lostAt then watch.back = watch.back + (now - mob.lostAt); watch.backs = watch.backs + 1; mob.lostAt = nil end
                    mob.had = true
                    if top and topPct >= CLOSE then rows[#rows + 1] = { m = top, pct = math.min(100, topPct), mob = mob.name } end
                elseif owner then
                    watch.off = watch.off + gap
                    if mob.had and not mob.lostAt then
                        mob.lostAt = now
                        watch.lost = watch.lost + 1
                        if now - fight.start < 6 then watch.soon = (watch.soon or 0) + 1 end
                        watch.who[owner.name] = (watch.who[owner.name] or 0) + 1
                        B.Log(owner.name .. " pulled " .. mob.name .. " off you, " .. math.floor(now - fight.start + 0.5) .. "s in")
                        if not isTarget and T.UI and T.UI.TankLost then T.UI.TankLost(mob.name, owner.name) end   -- your target already has its own warning
                    end
                    rows[#rows + 1] = { m = owner, pct = 100, mob = mob.name, has = true }
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if (a.has and 1 or 0) ~= (b.has and 1 or 0) then return a.has end
        return a.pct > b.pct
    end)
    B.DrawThreat(rows, held, all)
end

-- What's kept from the fight. nil when nobody was with you or the game hid it.
local function SumUp()
    local w = watch
    watch, lastWatch = nil, nil
    if not (w and w.read and w.secs >= 4 and w.mine + w.off > 0) then return nil end
    local t = { at = time(), secs = math.floor(w.secs + 0.5), held = math.floor(w.mine / (w.mine + w.off) * 100 + 0.5), lost = w.lost, soon = w.soon,
        back = w.backs > 0 and math.floor(w.back / w.backs * 10 + 0.5) / 10 or nil, who = w.who }
    local d = db()
    d.bearThreats = d.bearThreats or {}
    table.insert(d.bearThreats, t)
    while #d.bearThreats > KEEP do table.remove(d.bearThreats, 1) end
    B.Log("threat: held " .. t.held .. "%, lost " .. t.lost .. (t.back and (", back in " .. t.back .. "s") or ""))
    return t
end

local function Worst(who)
    local name, n = nil, 0
    for k, v in pairs(who or {}) do if v > n or (v == n and name and k < name) then name, n = k, v end end
    return name, n
end

-- Your last 20 group fights together.
function B.ThreatSummary()
    local list = db().bearThreats or {}
    local n, held, lost, soon, back, backs, who = 0, 0, 0, 0, 0, 0, {}
    for i = math.max(1, #list - 19), #list do
        local t = list[i]
        n, held, lost, soon = n + 1, held + t.held, lost + t.lost, soon + (t.soon or 0)
        if t.back then back, backs = back + t.back, backs + 1 end
        for k, v in pairs(t.who or {}) do who[k] = (who[k] or 0) + v end
    end
    if n == 0 then return "Tank for a group and this shows how well you hold, and who pulls off you.", "" end
    local names = {}
    for k in pairs(who) do names[#names + 1] = k end
    table.sort(names, function(a, b) if who[a] ~= who[b] then return who[a] > who[b] end return a < b end)
    local said = {}
    for i = 1, math.min(3, #names) do said[i] = names[i] .. " " .. who[names[i]] end
    local avg = held / n
    local color = avg >= 90 and "|cff5cdb7a" or avg >= 75 and "|cffffd15c" or "|cffeb7366"
    local one = "Mobs were on you " .. color .. math.floor(avg + 0.5) .. "%|r of the time over " .. n .. (n == 1 and " fight. " or " fights. ")
        .. "Pulled off you " .. lost .. (lost == 1 and " time" or " times") .. (backs > 0 and (", back in " .. math.floor(back / backs * 10 + 0.5) / 10 .. " seconds on average.") or ".")
    local two = #said > 0 and ("Who pulls most: " .. table.concat(said, ", ") .. ".") or "Nobody has pulled off you."
    if lost >= 4 and soon >= lost / 2 then two = two .. " Mostly in the first 6 seconds, so ask them to give you a moment."
    elseif lost >= 4 then two = two .. " Mostly later in the fight, so keep Swipe and Lacerate going." end
    return one, two
end

-- The list on the screen. No clicks, so it's never in the way; "Show me" in the settings lets you drag it.
local function BuildPanel()
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(236, 30); f:SetFrameStrata("MEDIUM"); f:SetClampedToScreen(true)
    f:SetMovable(true); f:RegisterForDrag("LeftButton"); f:EnableMouse(false)
    local back = f:CreateTexture(nil, "BACKGROUND"); back:SetAllPoints(); back:SetColorTexture(0.07, 0.06, 0.16, 0.86)
    local line = f:CreateTexture(nil, "BORDER"); line:SetPoint("TOPLEFT"); line:SetPoint("TOPRIGHT"); line:SetHeight(2); line:SetColorTexture(1, 0.82, 0.36, 0.9)
    f.head = f:CreateFontString(nil, "OVERLAY", "GameFontNormal"); f.head:SetPoint("TOPLEFT", 8, -8)
    f.rows = {}
    for i = 1, ROWMAX do
        local b = CreateFrame("StatusBar", nil, f)
        b:SetSize(220, 20); b:SetPoint("TOPLEFT", 8, -28 - (i - 1) * 23)
        b:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8"); b:SetMinMaxValues(0, 100)
        local bb = b:CreateTexture(nil, "BACKGROUND"); bb:SetAllPoints(); bb:SetColorTexture(1, 1, 1, 0.07)
        b.left = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); b.left:SetPoint("LEFT", 5, 0); b.left:SetWidth(172); b.left:SetJustifyH("LEFT"); b.left:SetWordWrap(false)
        b.right = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); b.right:SetPoint("RIGHT", -5, 0)
        f.rows[i] = b
    end
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetLeft(), self:GetTop()
        if x and y then db().bearThreatAt = { x, y }; B.PlacePanel() end
    end)
    f:Hide()
    B.panel = f
    B.PlacePanel()
    return f
end
function B.PlacePanel()
    local f, p = B.panel, db().bearThreatAt
    f:ClearAllPoints()
    if type(p) == "table" and p[1] and p[2] then f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p[1], p[2]) else f:SetPoint("CENTER", UIParent, "CENTER", 330, -60) end
end
function B.DrawThreat(rows, held, all)
    if not db().bearThreat then if B.panel then B.panel:Hide() end return end
    local f = B.panel or BuildPanel()
    if f.testing and InCombatLockdown() then f.testing = nil; f:EnableMouse(false) end
    if all == 0 then f:Hide() return end
    f.head:SetText("Holding " .. held .. " of " .. all)
    if held == all then f.head:SetTextColor(0.36, 0.86, 0.48) else f.head:SetTextColor(0.95, 0.4, 0.35) end
    for i, b in ipairs(f.rows) do
        local x = rows[i]
        if x then
            local c = RAID_CLASS_COLORS and x.m.class and RAID_CLASS_COLORS[x.m.class]
            local name = c and c.colorStr and ("|c" .. c.colorStr .. x.m.name .. "|r") or x.m.name
            b.left:SetText(name .. (x.has and " has " or "  ") .. x.mob)
            b.right:SetText(x.has and "TAUNT" or math.floor(x.pct + 0.5) .. "%")
            b:SetValue(x.pct)
            if x.has then b:SetStatusBarColor(0.75, 0.12, 0.12, 0.85) elseif x.pct >= 90 then b:SetStatusBarColor(0.8, 0.4, 0.08, 0.8) else b:SetStatusBarColor(0.6, 0.5, 0.12, 0.7) end
            b:Show()
        else b:Hide() end
    end
    f:SetHeight(30 + math.min(#rows, ROWMAX) * 23 + (#rows > 0 and 4 or 0))
    f:Show()
end
function B.TestThreat()
    if InCombatLockdown() then return end
    B.DrawThreat({ { m = { name = "Pip", class = "ROGUE" }, pct = 100, mob = "Defias Pillager", has = true }, { m = { name = "Fizz", class = "MAGE" }, pct = 92, mob = "Defias Miner" },
        { m = { name = "Bram", class = "HUNTER" }, pct = 74, mob = "Defias Miner" } }, 2, 3)
    local f = B.panel
    if not f then return end
    f.testing = GetTime(); f:EnableMouse(true)
    local mark = f.testing
    C_Timer.After(12, function() if f.testing == mark then f.testing = nil; f:EnableMouse(false); f:Hide() end end)
end

---------------------------------------------------------------------------
-- After the fight
---------------------------------------------------------------------------
-- How many enemies in a pack should have had a Lacerate. nil for older fights, or before you know it.
function B.Want(r)
    if not (r.pack and r.spread) or r.knowsLac == false then return nil end
    return math.min(SPREAD, r.foes or PACK)
end
local function Grade(r)
    -- Out of 100: Lacerate 40 (Swipe on a pack), Roar 30, keeping busy 30.
    -- On two, either one is right: Swipe to hold them both, or Lacerate once you have them.
    -- On a pack: 25 for Swipe and Lacerate together, 15 for how many enemies got a Lacerate.
    local busy = math.min(1, (r.swipe + r.lacs) / 14)
    local want = B.Want(r)
    local main = r.pack and (want and busy * 0.625 + math.min(1, r.spread / want) * 0.375 or busy) or r.two and math.max(r.lac / LAC_MAX, busy) or (r.lac / LAC_MAX)
    return math.floor(main * 40 + math.min(1, r.roar / 80) * 30 + math.min(1, r.rate / B.PEERS.gear.rate) * 30 + 0.5)
end

-- The one thing to work on: the full tip for the window, then a short one for the screen.
local NICE = "Nice work. Lacerate, Roar and your pace all looked good."
function B.RoarTip(extra)
    return "You used Demoralizing Roar " .. (extra + 1) .. " times on the same enemy while it was still up. It lasts 30 seconds, so on a single target spend that rage on Lacerate or Maul.",
        "Demoralizing Roar " .. (extra + 1) .. " times on one mob. Once is enough, it lasts 30 seconds"
end
function B.Tip(r)
    if not r then return "Fight something in Bear Form and your first tip shows up here." end
    if (r.extra or 0) >= 1 then return B.RoarTip(r.extra) end
    local t = r.threat
    if t and (t.lost >= 2 or t.held < 80) then
        local name, n = Worst(t.who)
        local many = r.pack or r.two
        local fix = (t.soon or 0) * 2 >= math.max(1, t.lost) and "Most of it went in the first few seconds. " .. (many and "Swipe once, then Tab and Lacerate each one, and ask them to give you a moment." or "Open with Faerie Fire and Lacerate, and ask them to give you a moment.")
            or many and "Lacerate each one once, then keep Swiping, and Growl the one that gets away." or "Keep Lacerate at 5 and Maul with spare rage. Growl it back if it gets away."
        return "Mobs were on you " .. t.held .. "% of the fight" .. (name and (", and " .. name .. " pulled " .. n .. " off you. ") or ". ") .. fix,
            name and (name .. " pulled " .. n .. " off you. " .. (many and "Swipe, then Lacerate each one" or "Stack Lacerate faster")) or ("You only held them " .. t.held .. "%. " .. (many and "Swipe, then Lacerate each one" or "Growl it back"))
    end
    if r.two then
        if r.swipe < 5 and r.lac < 4 and (r.spread or 0) < 2 then return "There was more than one enemy. Swipe once to grab them, then Tab and Lacerate each one.", "Swipe once, then Lacerate each one" end
    elseif not r.pack and r.lac < 4 and r.knowsLac ~= false then
        if r.lac == 0 then return "You didn't use Lacerate. On a single enemy, stack it to 5.", "Use Lacerate: stack it to 5" end
        return "Lacerate got to " .. r.lac .. " of 5. On a single enemy, keep pressing it until it's at 5, then Swipe or Maul with what's left.",
            "Lacerate only got to " .. r.lac .. ". Stack it to 5"
    end
    if r.roar < 60 then return "Demoralizing Roar was up " .. r.roar .. "% of the fight. Use it once at the pull, then again when its light comes on. You take less damage while it's up.", "Keep Demoralizing Roar up. It was only up " .. r.roar .. "%" end
    local want = B.Want(r)
    if want and r.spread < want - 1 then                             -- one short is fine: some die before you get there
        return "That was a pack of " .. (r.foes or "three or more") .. ", and " .. (r.spread == 0 and "none" or r.spread) .. " of them got a Lacerate. Swipe once, then Tab and put one on each, starting with any that Swipe missed. Then keep Swiping.",
            "Tab and Lacerate each one. You got " .. r.spread .. " of " .. (r.foes or want)
    end
    if r.pack and r.swipe + (r.lacs or 0) < 10 then return "That was a pack. Once each one has a Lacerate, keep Swiping. It hits three at once.", "Swipe more on big packs" end
    if r.ff == 0 and r.pulls and not (r.pack or r.two) then return "Faerie Fire is free in Bear Form and builds threat. Use it on the pull.", "Open with Faerie Fire. It's free" end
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

local function Finish(f, done, taken, threat)
    local secs = f.ticks
    local presses = 0
    for k, n in pairs(f.n) do if k ~= "maul" then presses = presses + n end end
    local per = function(n) return math.floor((n or 0) / secs * 600 + 0.5) / 10 end
    local r = { at = time(), secs = math.floor(secs + 0.5), lac = f.best, roar = math.floor(f.roarOn / secs * 100 + 0.5), pulls = true, pull = f.pull,
        rate = per(presses), maul = per(f.n.maul), swipe = per(f.n.swipe), ff = f.n.ff or 0, pack = f.sawFoes and f.foes >= PACK or nil,
        -- two enemies, or the game hid how many there were and you Swiped like there was a group
        two = (f.sawFoes and f.foes == 2) or (not f.sawFoes and (f.n.swipe or 0) >= 2) or nil,
        foes = f.sawFoes and f.foes or nil, taken = taken, done = done, knowsLac = T.KnowsSpell("Lacerate"), threat = threat, extra = f.extra }
    r.lacs, r.spread = per(f.n.lac), f.spread
    if f.ours > 0 and r.foes and f.ours < r.foes then                -- some of those were somebody else's
        r.foes = f.ours; r.pack = f.ours >= PACK or nil; r.two = f.ours == 2 or nil
    end
    if not r.foes and f.spread >= 2 then r.two = true end             -- hidden, but you Lacerated more than one
    if r.foes then r.spread = math.min(r.spread, math.max(r.foes, SPREAD)) end
    r.score = Grade(r)
    local d = db()
    d.bearFights = d.bearFights or {}
    table.insert(d.bearFights, r)
    while #d.bearFights > KEEP do table.remove(d.bearFights, 1) end
    B.Log(r.secs .. "s, score " .. r.score .. ", lacerate " .. r.lac .. " (on " .. r.spread .. " enemies), roar " .. r.roar .. "%, extra roars " .. (r.extra or 0) .. ", pulled with " .. (r.pull or "nothing seen") .. ", faerie fire " .. r.ff .. ", rate " .. r.rate .. ", maul " .. r.maul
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

function B.Start() B.HidePop(); if B.On() then fight = New(); sameMob, tagged = false, false; lastTick = GetTime(); watch, lastWatch = NewWatch(), nil; ReadMates(); AddOpening() end end
function B.Stop()
    local f = fight
    fight, kept = nil, {}
    if B.panel and not B.panel.testing then B.panel:Hide() end
    if not f then return end
    local threat = SumUp()
    if f.ticks < SHORT or f.bear < f.ticks * 0.7 then                -- too short, or mostly not a bear
        if (f.extra or 0) >= 1 and db().bearTips then                -- a wasted Roar is worth saying after any fight
            local _, short = B.RoarTip(f.extra)
            if InCombatLockdown() then B.waiting = short else B.Pop(short) end
            return
        end
        if B.waiting and db().bearTips then B.Pop(B.waiting) end     -- the tip from the fight before this one
        return
    end
    C_Timer.After(1.5, function() try(function() Finish(f, Meter("DamageDone"), Meter("DamageTaken"), threat) end) end)
end

local function Average(list, key, from)
    local s, n = 0, 0
    for i = math.max(1, #list - (from or 30) + 1), #list do
        local r = list[i]
        if r[key] and not (key == "lac" and (r.pack or r.two and (r.spread or 0) >= 2)) then s, n = s + r[key], n + 1 end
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
        local lit = testing or (fighting and bear ~= false and B.LacerateNow(n, left))
        local group = not testing and Group()
        L.lit:SetVertexColor(1, 1, 1, lit and 1 or 0); L.glow:SetVertexColor(1, 1, 1, lit and left > 0 and left < 4 and 0.9 or 0)
        local got = group and math.min(fight.spread, fight.foes)
        L.count:SetText(group and (got .. "/" .. fight.foes) or n > 0 and n or "")
        if group and got >= fight.foes or not group and n >= LAC_MAX then L.count:SetTextColor(0.3, 1, 0.4) else L.count:SetTextColor(1, 0.82, 0.36) end
    end
    if R and R:IsShown() then
        local left = testing and 0 or B.RoarLeft()
        local lit = testing or (fighting and bear ~= false and (left < 2 or B.NewToRoar()))
        R.lit:SetVertexColor(1, 1, 1, lit and 1 or 0); R.glow:SetVertexColor(1, 1, 1, lit and 0.9 or 0)
        R.count:SetText(left > 0 and math.ceil(left) or "")
    end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local GOLD, GREEN, BLUE = { 1, 0.82, 0.36 }, { 0.36, 0.86, 0.48 }, { 0.45, 0.52, 0.95 }
local ROWS = {
    { "lac", "Lacerate stacks", 5, "%.1f", "How high you stacked Lacerate on one enemy. With a group it's how many of them got one, and that isn't in your average." },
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
    w:SetSize(560, 556)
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
    w.thHead = Label(w, "GameFontNormal", 24, -430, 300); w.thHead:SetText("Holding threat in groups")
    w.th1 = Label(w, "GameFontHighlight", 24, -449, 512)
    w.th2 = Label(w, "GameFontHighlight", 24, -479, 512)
    w.foot = Label(w, "GameFontDisableSmall", 24, -514, 516)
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
        local many = key == "lac" and r and (r.pack or r.two and (r.spread or 0) >= 2)
        vals[1] = r and not many and r[key] or nil
        vals[2] = Average(list, key)
        vals[3], vals[4] = B.PEERS.gear[key], B.PEERS.top[key]
        for c = 1, 4 do
            local cell, v = w.rows[i].cells[c], vals[c]
            local whole = key == "roar" and v and math.floor(v + 0.5) or v
            cell.text:SetText(whole and d[4]:format(whole) or (c == 1 and many and (r.spread and r.foes and math.min(r.spread, r.foes) .. " of " .. r.foes or "group") or "--"))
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
    local one, two = B.ThreatSummary()
    w.th1:SetText(one); w.th2:SetText(two)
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
        .. ", pop-up " .. (d.bearTips and "on" or "off") .. ", sound " .. (d.bearBoom and "on" or "off") .. ", threat watch " .. (d.bearThreat and "on" or "off") .. " with " .. #(d.bearThreats or {}) .. " group fights kept, your threat on your target "
        .. (not safe(UnitExists("target")) and "no target" or isSecret(UnitThreatSituation("player", "target")) and "hidden" or "readable") .. ", meter " .. (C_DamageMeter and "there" or "MISSING") .. ", your damage taken last fight " .. tostring(Meter("DamageTaken") or "not readable")
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "PLAYER_LOGIN", "NAME_PLATE_UNIT_REMOVED" }) do pcall(ev.RegisterEvent, ev, e) end
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player")
ev:SetScript("OnEvent", function(_, event, unit, _, spellID)
    if event == "PLAYER_LOGIN" then C_Timer.NewTicker(0.5, function() if B.On() then try(B.Tick) end end)
        C_Timer.NewTicker(0.3, function() if fight and B.On() then try(B.WatchThreat) end end)
    elseif not B.On() then return
    elseif event == "NAME_PLATE_UNIT_REMOVED" then if watch and unit then watch.mobs[unit] = nil end   -- the next mob to use it is somebody else
    elseif event == "PLAYER_REGEN_DISABLED" then try(B.Start)
    elseif event == "PLAYER_REGEN_ENABLED" then try(B.Stop)
    elseif event == "PLAYER_TARGET_CHANGED" then try(B.OnTarget)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then try(B.OnCast, spellID) end
end)
