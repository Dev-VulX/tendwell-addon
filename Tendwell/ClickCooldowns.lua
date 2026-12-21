-- Tendwell 2.9.0: click the game's cooldown rows.
--
-- The game's Cooldown Manager draws two rows of spell icons near your character (the big
-- "Essential" row and the small "Utility" row). The game made them look-only. Tendwell lays an
-- invisible spell button over each icon, so clicking the icon casts that spell, in combat too.
--
-- How it stays safe in a fight:
--   * the buttons are Tendwell's own, parented to UIParent and placed by screen position. They are
--     never anchored to the game's icons, so the game can still move or redraw its rows in combat
--     without anything being blocked.
--   * buttons are placed and pointed at their spells out of combat only. If the game reshuffles a
--     row mid-fight, Tendwell catches up the moment the fight ends.
--   * the rows' own show/hide setting (Always / In combat / Hidden) is copied with a state driver,
--     so "In combat only" rows still click in a fight.
--   * while Edit Mode is open the buttons step aside, so you can still drag the rows around.
--
-- Debugging: every change (how many buttons each row got, and which spells) goes to Tendwell's
-- recent activity, problems go to its errors list, and the "Test all" checkup has a step for it.

local ADDON = ...
local K = {}
_G.TendwellClickCD = K

local VIEWERS = {
    { key = "clickUtility",   global = "UtilityCooldownViewer",   short = "Util", label = "small cooldown row" },
    { key = "clickEssential", global = "EssentialCooldownViewer", short = "Ess",  label = "big cooldown row" },
}

local isSecret = issecretvalue or function() return false end
local function safe(v) if v == nil or isSecret(v) then return nil end return v end
local function db() return TendwellDB end

local function Note(text)
    local R = _G.DevVulxErrors
    if R and R.Note then pcall(R.Note, "Tendwell", "cooldown rows: " .. text) end
    local d = db()
    if d and d.debug then DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Tendwell|r cooldown rows: " .. text) end
end

local function Fail(err)
    if TendwellLogError then pcall(TendwellLogError, "caught", "cooldown rows: " .. tostring(err)) end
    local R = _G.DevVulxErrors
    if R and R.Caught then pcall(R.Caught, "Tendwell", "cooldown rows: " .. tostring(err)) end
    local d = db()
    if d and d.debug then DEFAULT_CHAT_FRAME:AddMessage("|cffff5555Tendwell error|r cooldown rows: " .. tostring(err)) end
end

local function try(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then Fail(err) end
    return ok
end

---------------------------------------------------------------------------
-- Reading the game's rows
---------------------------------------------------------------------------
local function ItemFrames(viewer)
    if viewer.GetItemFrames then
        local ok, list = pcall(viewer.GetItemFrames, viewer)
        if ok and type(list) == "table" then return list end
    end
    -- fallback: every shown child that knows its cooldown
    local list = {}
    for _, c in ipairs({ viewer:GetChildren() }) do
        if c.GetCooldownID then list[#list + 1] = c end
    end
    return list
end

-- The spell an icon stands for, by name (so you always get your best rank) and id (for the tooltip)
local function SpellOf(item)
    local id
    if item.GetSpellID then
        local ok, v = pcall(item.GetSpellID, item); if ok then id = safe(v) end
    end
    if not id and item.GetBaseSpellID then
        local ok, v = pcall(item.GetBaseSpellID, item); if ok then id = safe(v) end
    end
    if not id then return nil end
    local name
    if C_Spell and C_Spell.GetSpellName then
        local ok, n = pcall(C_Spell.GetSpellName, id); if ok then name = safe(n) end
    end
    if not name and GetSpellInfo then
        local ok, n = pcall(GetSpellInfo, id); if ok then name = safe(n) end
    end
    return name, id
end

local function EditModeOpen()
    return EditModeManagerFrame and EditModeManagerFrame.IsEditModeActive
        and EditModeManagerFrame:IsEditModeActive() or false
end

---------------------------------------------------------------------------
-- Tendwell's buttons
---------------------------------------------------------------------------
local holders = {}

local function Holder(v)
    local h = holders[v.global]
    if h then return h end
    h = CreateFrame("Frame", "TendwellClickCD" .. v.short, UIParent, "SecureHandlerStateTemplate")
    h:SetAllPoints(UIParent)
    h:EnableMouse(false)
    h.buttons, h.v = {}, v
    h:Hide()
    holders[v.global] = h
    return h
end

local function NewButton(h, i)
    local b = CreateFrame("Button", h:GetName() .. "Button" .. i, h, "SecureActionButtonTemplate")
    local down = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
    b:RegisterForClicks(down and "AnyDown" or "AnyUp")
    b:SetAttribute("type", "spell")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.spellID and GameTooltip.SetSpellByID then
            pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellID)
        else
            GameTooltip:AddLine(self.spellName or "?", 1, 1, 1)
        end
        GameTooltip:AddLine("Click to cast (Tendwell)", 0.4, 1, 0.5)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:Hide()
    h.buttons[i] = b
    return b
end

-- The rows' own visibility setting, copied so the buttons show exactly when the icons do
local function VisibilityRule(viewer)
    if EditModeOpen() then return "hide" end
    local setting = safe(viewer.visibleSetting)
    local E = Enum and Enum.CooldownViewerVisibleSetting
    if E and setting == E.Hidden then return "hide" end
    if E and setting == E.InCombat then return "[combat] show; hide" end
    return viewer:IsShown() and "show" or "hide"
end

local last = {}     -- what each row had last time, so activity only logs changes
K.status = {}       -- for the checkup / debug report

local function SyncRow(v)
    local d = db()
    local h = Holder(v)
    local viewer = _G[v.global]
    if not d or not d[v.key] or not viewer then
        UnregisterStateDriver(h, "visibility")
        h.rule = nil
        h:Hide()
        local why = (not viewer and "the game has no " .. v.label) or "turned off"
        K.status[v.key] = why
        if last[v.key] ~= why then last[v.key] = why; Note(v.label .. ": " .. why) end
        return
    end

    local uiScale = UIParent:GetEffectiveScale()
    local n, names = 0, {}
    for _, item in ipairs(ItemFrames(viewer)) do
        if item:IsShown() then
            local name, id = SpellOf(item)
            local l, bot, w, ht = item:GetRect()
            if name and l and w and w > 0 then
                n = n + 1
                local b = h.buttons[n] or NewButton(h, n)
                local s = item:GetEffectiveScale() / uiScale
                b:ClearAllPoints()
                b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l * s, bot * s)
                b:SetSize(w * s, ht * s)
                b:SetFrameStrata(viewer:GetFrameStrata())
                b:SetFrameLevel(item:GetFrameLevel() + 20)
                b:SetAttribute("spell", name)
                b.spellName, b.spellID = name, id
                b:Show()
                names[#names + 1] = name
            elseif not name then
                names[#names + 1] = "(icon with no spell)"
            end
        end
    end
    for i = n + 1, #h.buttons do h.buttons[i]:Hide() end

    local rule = VisibilityRule(viewer)
    if h.rule ~= rule then
        RegisterStateDriver(h, "visibility", rule)
        h.rule = rule
    end

    local summary = n .. " buttons (" .. table.concat(names, ", ") .. "), shown: " .. rule
    K.status[v.key] = summary
    if last[v.key] ~= summary then last[v.key] = summary; Note(v.label .. ": " .. summary) end
end

function K.Sync()
    if InCombatLockdown() then K.dirty = true; return end
    K.dirty = nil
    for _, v in ipairs(VIEWERS) do try(SyncRow, v) end
end

-- Many things can move a row at once; sync once, a moment later
local queued
function K.Queue()
    if queued then return end
    queued = true
    C_Timer.After(0.1, function() queued = false; K.Sync() end)
end

---------------------------------------------------------------------------
-- Following the game's rows
---------------------------------------------------------------------------
local hooked = {}
local function HookViewers()
    for _, v in ipairs(VIEWERS) do
        local viewer = _G[v.global]
        if viewer and not hooked[v.global] then
            hooked[v.global] = true
            for _, fn in ipairs({ "RefreshLayout", "Layout", "SetHideWhenInactive" }) do
                if viewer[fn] then hooksecurefunc(viewer, fn, K.Queue) end
            end
            viewer:HookScript("OnShow", K.Queue)
            viewer:HookScript("OnHide", K.Queue)
            viewer:HookScript("OnSizeChanged", K.Queue)
            Note("watching the " .. v.label)
        end
    end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED",
                     "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "ADDON_LOADED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 ~= "Blizzard_CooldownViewer" and arg1 ~= ADDON then return end
    try(HookViewers)
    if event == "PLAYER_LOGIN" then
        if EventRegistry and EventRegistry.RegisterCallback then
            for _, cb in ipairs({ "EditMode.Enter", "EditMode.Exit", "CooldownViewerSettings.OnDataChanged" }) do
                pcall(EventRegistry.RegisterCallback, EventRegistry, cb, K.Queue, K)
            end
        end
        -- Safety net: catches settings changes and rows dragged in Edit Mode (cheap: a dozen icons)
        C_Timer.NewTicker(1, function() if not InCombatLockdown() then K.Sync() end end)
    end
    K.Queue()
end)

-- For the "Test all" checkup
function K.Report()
    local out = {}
    for _, v in ipairs(VIEWERS) do out[#out + 1] = v.label .. ": " .. tostring(K.status[v.key] or "not checked yet") end
    return table.concat(out, "; ")
end
