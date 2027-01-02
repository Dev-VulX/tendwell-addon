-- Tendwell: its debug log and its part of the add-on checkup (Checkup.lua runs it).
-- Tendwell used to show errors only in debug mode. Now every error is kept (with where it happened
-- and how often), saved in Tendwell.lua with the checkup report, and shown by the Debug buttons.
-- The checkup tries every part of Tendwell one at a time, out of combat. Nothing here speaks in chat;
-- the one step that sends an add-on message (paladin blessing sharing) only runs in a group.

local CU = _G.DevVulxCheckup
local T = _G.TendwellInternals

---------------------------------------------------------------------------
-- Errors
---------------------------------------------------------------------------
local serial, recent = 0, {}
local function Store()
  local db = T and T.db and T.db()
  if not db then return nil end
  db.debugErrors = db.debugErrors or {}
  return db
end

-- Called from Tendwell's own safety wrapper (try), from game errors in Tendwell's files, and blocked actions.
function TendwellLogError(where, err)
  local text = tostring(err)
  serial = serial + 1
  recent[#recent + 1] = { n = serial, text = "[" .. tostring(where) .. "] " .. text }
  if #recent > 40 then table.remove(recent, 1) end
  local db = Store()
  if not db then return end
  local list = db.debugErrors
  for _, e in ipairs(list) do
    if e.text == text then e.count = (e.count or 1) + 1; e.last = date("%m-%d %H:%M:%S"); return end
  end
  list[#list + 1] = { where = tostring(where), text = text, first = date("%m-%d %H:%M:%S"), last = date("%m-%d %H:%M:%S"), count = 1 }
  if #list > 40 then table.remove(list, 1) end
end

if not (CU and T) then return end

local function Version()
  return (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("Tendwell", "Version")) or "?"
end

local function Count(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end; return n end

local function Report()
  local db = Store()
  local out = {}
  out[#out + 1] = "Tendwell " .. Version() .. "  ·  class " .. tostring(T.MyClass()) .. "  ·  in group " .. tostring(T.InGroup())
  local errs = db and db.debugErrors or {}
  out[#out + 1] = "ERRORS (" .. #errs .. ")"
  if #errs == 0 then out[#out + 1] = "  none" end
  for _, e in ipairs(errs) do out[#out + 1] = "  " .. e.last .. "  x" .. e.count .. "  [" .. e.where .. "] " .. e.text end
  local p = db and db.probeCombat
  if p then
    local parts = {}
    for k, v in pairs(p) do if k ~= "when" then parts[#parts + 1] = k .. "=" .. tostring(v) end end
    table.sort(parts)
    out[#out + 1] = "What Tendwell could read in the last fight (" .. tostring(p.when) .. "): " .. table.concat(parts, ", ")
  end
  local th = db and db.thanksLog or {}
  out[#out + 1] = "Thanks log (" .. #th .. ")"
  for _, l in ipairs(th) do out[#out + 1] = "  " .. l end
  if db and db.plateLog then out[#out + 1] = "Nameplate colors, last fight: " .. db.plateLog end
  local bl = db and db.bearLog or {}
  out[#out + 1] = "Bear coach (" .. #bl .. ")"
  for _, l in ipairs(bl) do out[#out + 1] = "  " .. l end
  local cl = db and db.coachLog or {}
  out[#out + 1] = "Damage coach (" .. #cl .. ")"
  for _, l in ipairs(cl) do out[#out + 1] = "  " .. l end
  local keys = {}
  for k, v in pairs(db or {}) do if type(v) ~= "table" and type(v) ~= "function" then keys[#keys + 1] = k .. "=" .. tostring(v) end end
  table.sort(keys)
  out[#out + 1] = "Settings: " .. table.concat(keys, ", ")
  return table.concat(out, "\n")
end

local function Steps()
  local S = {}
  local function Add(name, fn, opts)
    local st = { name = name, fn = fn }
    for k, v in pairs(opts or {}) do st[k] = v end
    S[#S + 1] = st
  end
  local UI, CH = T.UI, T.CH
  local db = T.db()

  Add("Saved settings loaded", function()
    if not db then return false, "TendwellDB isn't loaded" end
    return #(db.buffs or {}) .. " extra buffs watched, minimap button " .. tostring(db.minimap)
  end)
  Add("Find Blizzard's party and raid frames", function()
    T.CollectFrames()
    T.HookFrames()
    return Count(T.hooked) .. " frames watched"
  end)
  Add("Your group", function()
    local units = T.GroupUnits()
    return #units .. " people (in a group: " .. tostring(T.InGroup()) .. "), tank " .. tostring(T.KnownTank() or "none known")
  end)
  Add("Refresh every frame", function() T.RefreshAll() end, { wait = 0.3 })
  Add("Health and mana warnings", function() T.UpdateVitals() end)
  Add("Range fading", function() T.UpdateRange() end)
  Add("Deaths and rez badges", function() T.CheckDeaths() end)
  Add("Missing buffs", function()
    T.CheckBuffs()
    local need = T.NeedsFor("player") or {}
    return #need .. " buffs missing on you"
  end)
  Add("Buff ranks by level", function() return TendwellBuffRanks.Status() end)
  Add("Fast checks (every half second)", function() T.FastTick() end)
  Add("Low mana report", function() T.ReportMana() end)
  Add("Threat warnings", function() if UI.CheckThreat then UI.CheckThreat() end end)
  Add("Nameplate colors", function()
    if not (UI.Plates and UI.Plates.Report) then return false, "the nameplate colors didn't load" end
    local text, ok = UI.Plates.Report()
    if not ok then return false, text end
    return text
  end)
  Add("Heal over time strip", function()
    if not (UI.Hots and UI.Hots.Report) then return false, "the heal over time strip didn't load" end
    local text, ok = UI.Hots.Report()
    if not ok then return false, text end
    return text
  end)
  Add("Aggro ring", function()
    local parts, rings, bars = {}, 0, 0
    for _, ov in pairs(T.hooked) do
      if ov.aggro then rings = rings + 1; if ov.aggro.hiddenBar then bars = bars + 1 end end
    end
    for who, what in pairs(UI.aggroSeen or {}) do parts[#parts + 1] = who .. ": " .. what end
    table.sort(parts)
    if bars < rings then return false, bars .. " of " .. rings .. " rings can show hidden threat" end
    local lit = {}
    for _, ov in pairs(T.hooked) do
      for _, k in ipairs({ "aggro", "lowhp", "glow" }) do
        if ov[k] and ov[k]:IsShown() then lit[#lit + 1] = k .. " on " .. tostring(ov.frame:GetName() or ov.nativeUnit or "a frame") end
      end
    end
    return rings .. " rings; lit now: " .. (#lit > 0 and table.concat(lit, ", ") or "none") .. "; last seen in a fight: " .. (#parts > 0 and table.concat(parts, ", ") or "nothing yet")
  end)
  Add("Reagents", function()
    local needs = T.ReagentNeeds() or {}
    UI.CheckReagents(false)
    return #needs .. " reagents your spells use"
  end)
  Add("Drinking", function() if UI.CheckDrinking then UI.CheckDrinking() end end)
  Add("Potion buttons", function()
    if UI.UpdatePotions then UI.UpdatePotions() end
    if UI.UpdatePotionCooldowns then UI.UpdatePotionCooldowns() end
    local m, h = UI.potionPick and UI.potionPick.mana, UI.potionPick and UI.potionPick.health
    return "mana: " .. tostring(m and m.name or "none") .. ", health: " .. tostring(h and h.name or "none")
  end)
  Add("Racial cooldown clocks", function() return CH.RacialReport and CH.RacialReport() or "not loaded" end)
  Add("Clickable cooldown rows", function()
    local K = _G.TendwellClickCD
    if not K then return false, "ClickCooldowns.lua didn't load" end
    if InCombatLockdown() then return "SKIP", "in a fight" end
    K.Sync()
    return K.Report()
  end)
  Add("Thank strangers", function()
    local H = _G.TendwellThanks
    if not H then return false, "Thanks.lua didn't load" end
    local text, why = H.Report()
    if not text then return false, why end
    return text
  end)
  Add("Cures you know", function()
    local list = {}
    for _, c in ipairs(T.KnownCures() or {}) do list[#list + 1] = tostring(c[1]) end
    return #list > 0 and table.concat(list, ", ") or "none"
  end)
  Add("Your Click Casting list", function()
    local list = T.ClickBindings()
    if UI.RefreshClickTip then UI.RefreshClickTip() end
    return type(list) == "table" and (Count(list) .. " bindings") or "not readable"
  end)
  Add("What Tendwell can see", function()
    local r = T.Probe()
    local parts = {}
    for k, v in pairs(r) do parts[#parts + 1] = k .. "=" .. tostring(v) end
    table.sort(parts)
    return table.concat(parts, ", ")
  end)
  Add("What Tendwell can see (window)", function()
    UI.ShowProbe()
    if _G.TendwellProbeWindow then _G.TendwellProbeWindow:Hide() end
  end, { wait = 0.3 })

  -- Class extras
  Add("Clickable bear lights", function()
    local out = {}
    for _, id in ipairs({ "maul", "fr", "lac", "roar" }) do
      local s = CH[id]
      if s then out[#out + 1] = id .. ": " .. (not s.clicker and "NO BUTTON" or (s.clickerOn and "ready" or "off") .. (s.clicker:IsShown() and ", showing" or "")) end
    end
    return #out > 0 and table.concat(out, "; ") or "not a druid"
  end)
  Add("Class bar layout", function() if CH.Layout then CH.Layout() end; if CH.AimButtons then CH.AimButtons() end end)
  Add("Class checks (slow)", function() if CH.Slow then CH.Slow() end end)
  Add("Class checks (fast)", function() if CH.Fast then CH.Fast() end end)
  Add("Wand check", function() if CH.CheckWand then CH.CheckWand(false) end; return CH.wandMsg or "fine (or not a wand class)" end)
  Add("Druid mana in forms", function()
    if T.MyClass() ~= "DRUID" then return "SKIP", "not a druid" end
    CH.UpdateDruidMana()
  end)
  Add("Bear coach", function()
    local B = _G.TendwellBear
    if not (B and B.Report) then return false, "BearCoach.lua didn't load" end
    if T.MyClass() ~= "DRUID" then return "SKIP", "not a druid" end
    B.Show(); B.win:Hide()
    B.Pop("Test: these words go away by themselves")
    return B.Report()
  end)
  Add("Damage coach", function()
    local D = _G.TendwellDamage
    if not (D and D.Report) then return false, "DamageCoach.lua didn't load" end
    if not D.PLAN[T.MyClass() or ""] then return "SKIP", "not for this class" end
    D.Show(); D.win:Hide()
    return D.Report()
  end)
  Add("Priest Fear Ward", function()
    if T.MyClass() ~= "PRIEST" then return "SKIP", "not a priest" end
    CH.ReadFearWards(); CH.CheckFearWards()
  end)
  Add("Warlock Soulstone target", function()
    if T.MyClass() ~= "WARLOCK" then return "SKIP", "not a warlock" end
    if CH.AimSoulstone then CH.AimSoulstone() end
    if CH.SlowWarlock then CH.SlowWarlock() end
  end)
  Add("Paladin blessings", function()
    if T.MyClass() ~= "PALADIN" then return "SKIP", "not a paladin" end
    CH.PruneBlessings()
  end)
  Add("Share paladin blessings with the group (one message)", function()
    if T.MyClass() ~= "PALADIN" then return "SKIP", "not a paladin" end
    if not T.InGroup() then return "SKIP", "not in a group" end
    CH.SendBlessings(false, true)
  end, { server = true, wait = 2 })
  Add("New paladin aura check", function() if UI.CheckNewPaladins then UI.CheckNewPaladins() end end)

  -- Settings and buttons
  Add("Settings screen builds", function()
    UI.BuildSettings()
    if UI.RefreshPanel then UI.RefreshPanel() end
    if not UI.category and not UI.panel then return false, "no settings screen registered" end
  end)
  Add("Minimap button", function() UI.UpdateMinimap(); return UI.minimapButton and "shown: " .. tostring(UI.minimapButton:IsShown()) or "not built" end)
  Add("Preview on your frames (the test, 6 seconds)", function() T.RunTest() end, { wait = 7 })
  return S
end

CU.Register({
  id = "Tendwell", title = "Tendwell", order = 2, addon = "Tendwell",
  version = Version,
  steps = Steps,
  store = function() local db = T.db(); if not db then return nil end db.checkup = db.checkup or {}; return db.checkup end,
  errorMark = function() return serial end,
  errorsSince = function(mark)
    local out = {}
    for _, e in ipairs(recent) do if e.n > mark then out[#out + 1] = e.text end end
    return out
  end,
  report = Report,
  onUncaught = function(msg) TendwellLogError("uncaught", msg) end,
  onBlocked = function(text) TendwellLogError("blocked", text) end,
  frames = { { "TendwellProbeWindow", -28, -1 }, { "TendwellAuraCheck", -8, -8 }, { "TendwellBearCoach", -28, -1 }, { "TendwellDamageCoach", -28, -1 } },
})
