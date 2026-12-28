-- Error sharing, shared by the whole family of add-ons. The same file ships in each one, right after ErrorRecorder.lua.
--
-- If somebody switches it on, the errors that add-on runs into are sent to the person who makes it, one character: HOME.
--   * Off until it's switched on. The switch is in each add-on's settings and under Options > AddOns > Add-on errors.
--     Nothing ever pops up asking for it.
--   * Only errors from the add-on that's switched on. What's sent: the error, where in the code, the versions, how many
--     times, and the character's name. No chat, nothing else.
--   * Each different error goes once, with a count. It's mentioned again only when it has happened ten times as often.
--   * Slow. One error at a time, a few seconds between pieces, about half a minute between errors, never in combat.
--   * The other side sets the pace: an error is only offered (one short message), and HOME asks for it when it has time.
--     With a few hundred people sending, the rest are told to come back later.
--   * When HOME isn't on, errors wait. They're in the saved file, so that can be days.
--
-- Messages (whispered between add-ons, prefix DVErrors):
--   1~O~key~count~kind~add-on~version    I have this one
--   1~G~key                              send it
--   1~P~key~i~n~text                     a piece of it
--   1~K~key                              got it (or had it already)
--   1~W~seconds                          busy, come back later
--
-- Whichever copy is newest sets things up.

local ADDON = ...
local VERSION = 1
local R = _G.DevVulxErrors
if type(R) ~= "table" or not R.Store then return end
if (R.shareVersion or 0) >= VERSION then return end
R.shareVersion = VERSION

local HOME = "Teren Featherbrow"
local PREFIX = "DVErrors"
local PIECE, MAX_PIECES = 200, 8            -- bytes in a piece; pieces in one error
local PIECE_GAP, NEXT_GAP = 3, 30           -- seconds between pieces, and between errors
local OFFLINE_WAIT, NO_ANSWER_WAIT, ANSWER_TIME = 1800, 900, 60
local KEEP, KEEP_PEOPLE, KEEP_SENT = 300, 40, 300
local X = R.share or { log = {}, stats = { sent = 0, got = 0, known = 0, busy = 0 } }
R.share = X

local function Seen(v) return type(v) == "string" and not (issecretvalue and issecretvalue(v)) and v or nil end
local function Short(name) name = Seen(name); return name and (name:match("^([^%-]+)") or name) end
local function Same(a, b) return a and b and a:lower() == b:lower() end
local function Now() return GetTime() end

local function Log(text)
  X.log[#X.log + 1] = date("%m-%d %H:%M:%S") .. "  " .. text
  while #X.log > 40 do table.remove(X.log, 1) end
  if R.OnShareLog then pcall(R.OnShareLog, text) end
end

-- My first and last name. In WoW Forever the second thing UnitName gives is the last name.
local function Me()
  local first, last = UnitName("player")
  first, last = Short(first), Seen(last)
  if not first or first == "" then return nil end
  if first:find(" ") or not last or last == "" then return first end
  local realm = GetNormalizedRealmName and GetNormalizedRealmName()
  if last == realm or last == (GetRealmName and GetRealmName()) then return first end
  return first .. " " .. last
end
function R.IsHome() return Same(Me(), HOME) or false end
-- An account that has HOME on it has every character's errors in its own saved files already, so nothing needs sending.
local function HomeAccount()
  for _, a in ipairs(R.order) do local t = R.Store(a); if t and t.home then return true end end
  return R.IsHome()
end

---------------------------------------------------------------------------
-- The switch
---------------------------------------------------------------------------
local function Private(addon)
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  if not get then return false end
  local ok, v = pcall(get, addon, "X-Share-Errors")
  return ok and v == "on"
end
function R.Sharing(addon)
  local t = R.Store(addon)
  if not t then return false end
  if t.share == nil and Private(addon) then t.share = true end     -- copies made for family; kept if a public one replaces it
  return t.share == true
end
function R.SetSharing(addon, on)
  local t = R.Store(addon)
  if not t then return end
  t.share = on and true or false
  Log("sending " .. R.Nice(addon) .. "'s errors switched " .. (on and "on" or "off"))
  if not on and X.job and X.job.addon == addon then X.job = nil end
end

local TIP = "If this add-on breaks, the error and where in the code it happened go to the person who makes it, with your character's name. "
  .. "Nothing else is sent. It goes slowly, in the background, and each error only once."
-- A tick box for an add-on's settings page. Place it with SetPoint; box.label is its text.
function R.ShareSwitch(parent, addon, text, font)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  local label = cb:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
  label:SetPoint("LEFT", cb, "RIGHT", 3, 0)
  label:SetText(text or ("Send " .. R.Nice(addon) .. "'s errors to its author"))
  cb.label = label
  cb:SetHitRectInsets(0, -(label:GetStringWidth() or 200) - 6, 0, 0)
  function cb.Sync() cb:SetChecked(R.Sharing(addon)) end
  cb:SetScript("OnShow", cb.Sync)
  cb:SetScript("OnClick", function(self) R.SetSharing(addon, self:GetChecked() and true or false) end)
  cb:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(label:GetText() or "", 1, 1, 1)
    GameTooltip:AddLine(TIP, nil, nil, nil, true)
    GameTooltip:Show()
  end)
  cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
  cb.Sync()
  return cb
end

-- Options > AddOns > Add-on errors: one tick box for each of these add-ons that's here.
function R.AddSwitches(page, under)
  local head = page:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  head:SetPoint("TOPLEFT", under, "BOTTOMLEFT", 0, -28)
  head:SetText("Send errors to the person who makes the add-on")
  local list = {}
  for _, a in ipairs(R.order) do list[#list + 1] = a end
  table.sort(list, function(a, b) return R.Nice(a) < R.Nice(b) end)
  local boxes = {}
  for i, a in ipairs(list) do
    local cb = R.ShareSwitch(page, a, R.Nice(a))
    cb:SetPoint("TOPLEFT", head, "BOTTOMLEFT", ((i - 1) % 2) * 240, -8 - math.floor((i - 1) / 2) * 26)
    boxes[#boxes + 1] = cb
  end
  local rows = math.ceil(#list / 2)
  local try = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
  try:SetSize(160, 24); try:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -18 - rows * 26); try:SetText("Send a test error")
  local state = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  state:SetPoint("TOPLEFT", try, "BOTTOMLEFT", 0, -8); state:SetWidth(560); state:SetJustifyH("LEFT")
  local function Sync()
    local any = false
    for _, b in ipairs(boxes) do b.Sync(); any = any or b:GetChecked() end
    try:SetShown(any and not HomeAccount())
    state:SetText(any and R.ShareStatus() or "")
  end
  for _, b in ipairs(boxes) do b:HookScript("OnClick", Sync) end
  try:SetScript("OnClick", function() R.TestShare(); Sync() end)
  page:HookScript("OnShow", Sync)
end

---------------------------------------------------------------------------
-- What an error looks like when it travels
---------------------------------------------------------------------------
-- Plain letters only, so a piece can be cut anywhere and nothing in it can act up on the other screen.
local function Plain(v, max)
  v = tostring(v or ""):gsub("\r", ""):gsub("|", "/"):gsub("[%z\1-\9\11-\31\127-\255]", "?")
  return v:sub(1, max)
end
local function Pack(v) return (v:gsub("\\", "\\\\"):gsub("\n", "\\n"):gsub("~", "\\t")) end
local function Unpack(v) return (v:gsub("\\(.)", { ["\\"] = "\\", n = "\n", t = "~" })) end
-- The same mistake can differ in a long number (a time, an ID), so those don't count when telling two apart. Line numbers do.
local function Key(addon, version, msg)
  local s = addon .. "\n" .. version .. "\n" .. msg:gsub("(:?)(%d+)", function(c, n) if c == "" and #n > 3 then return "0" end end)
  local a, b = 5381, 52711
  for i = 1, #s do local c = s:byte(i); a = (a * 33 + c) % 4294967296; b = (b * 31 + c) % 4294967296 end
  return string.format("%08x%08x", a, b)
end
X.Key, X.Plain = Key, Plain

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local out = {}                               -- messages on their way, sent one at a time
local function Queue(text, gap, to) out[#out + 1] = { text = text, gap = gap or 1, to = to or HOME } end
local nextOut = 0
local function Pump()
  local m = out[1]
  if not m or Now() < nextOut or (InCombatLockdown and InCombatLockdown()) then return end
  table.remove(out, 1)
  nextOut = Now() + m.gap
  if m.to == HOME then X.toHome = Now() end
  local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
  local ok, res = pcall(send, PREFIX, m.text, "WHISPER", m.to)
  if not ok or res == false or (type(res) == "number" and res ~= 0) then
    m.tries = (m.tries or 0) + 1
    nextOut = Now() + 5 * m.tries
    if m.tries < 5 then table.insert(out, 1, m) else Log("the game wouldn't send a message (" .. tostring(res) .. ")") end
  end
end

-- true or false when the guild list knows, nil when there's no telling.
local function HomeOnline()
  if not (IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo) then return nil end
  for i = 1, GetNumGuildMembers() or 0 do
    local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
    if Same(Short(name), HOME) then return online and true or false end
  end
end

local function Sent(addon)
  local t = R.Store(addon)
  if not t then return {} end
  t.sent = t.sent or {}
  return t.sent
end
local function Remember(addon, key, count)
  local s, n, first, oldest = Sent(addon), 0, nil, nil
  s[key] = { c = count, t = time() }
  for k, v in pairs(s) do n = n + 1; if not oldest or v.t < oldest then first, oldest = k, v.t end end
  if n > KEEP_SENT then s[first] = nil end
end

-- What's waiting to go, oldest first.
local function Waiting()
  local list = {}
  local function Look(e)
    if e.notMine or not R.mine[e.addon] or not R.Sharing(e.addon) then return end
    local version, msg = Plain(e.version or "?", 24), Plain(e.msg, 500)
    local key, n = Key(e.addon, version, msg), e.count or 1
    local before = Sent(e.addon)[key]
    if not before or n >= before.c * 10 then
      list[#list + 1] = { key = key, addon = e.addon, version = version, msg = msg, stack = Plain(e.stack, 800), kind = Plain(e.kind, 12):gsub("%W", ""), count = n }
    end
  end
  local all = R.All()
  for i = #all, 1, -1 do Look(all[i]) end
  if X.test then Look(X.test) end
  return list
end
X.Waiting = Waiting

local function Later(sec) X.nextTry = Now() + sec * (1 + math.random() * 0.25) end
local function Step()
  if not X.ready or HomeAccount() then return end
  local job = X.job
  if job then
    if Now() - job.at < ANSWER_TIME + (job.n or 0) * PIECE_GAP then return end
    X.job = nil
    Log("no answer from " .. HOME .. ", trying again later")
    return Later(NO_ANSWER_WAIT)
  end
  if Now() < (X.nextTry or 0) or (InCombatLockdown and InCombatLockdown()) then return end
  if HomeOnline() == false then return Later(120) end
  local e = Waiting()[1]
  if not e then X.nextTry = Now() + 30; return end
  e.at = Now()
  X.job = e
  Queue(table.concat({ "1", "O", e.key, e.count, e.kind, e.addon, e.version }, "~"))
end

local function Offline()
  if X.job then Log(HOME .. " isn't on, so it waits") end
  X.job, out = nil, {}
  Later(OFFLINE_WAIT)
end

local function FromHome(kind, a)
  local job = X.job
  if kind == "W" then
    if not job then return end
    X.job = nil
    local sec = math.max(60, math.min(3600, tonumber(a) or 600))
    return Later(sec)
  end
  if not job or job.key ~= a then return end
  if kind == "G" and not job.n then
    local text = Pack(job.msg) .. "~" .. Pack(job.stack) .. "~" .. Pack(Plain(GetBuildInfo and (GetBuildInfo()) or "?", 16))
    -- The game version is last, so the place in the code is what gets cut when it's too long.
    if #text > PIECE * MAX_PIECES then
      local room = PIECE * MAX_PIECES - (#text - #Pack(job.stack))
      text = Pack(job.msg) .. "~" .. Pack(job.stack):sub(1, math.max(0, room)):gsub("\\$", "") .. "~" .. Pack(Plain(GetBuildInfo and (GetBuildInfo()) or "?", 16))
    end
    job.n, job.at = math.ceil(#text / PIECE), Now()
    for i = 1, job.n do Queue(table.concat({ "1", "P", job.key, i, job.n, text:sub((i - 1) * PIECE + 1, i * PIECE) }, "~"), PIECE_GAP) end
  elseif kind == "K" then
    Remember(job.addon, job.key, job.count)
    if X.test and job.msg == Plain(X.test.msg, 500) then X.test = nil end
    X.job = nil
    X.stats.sent = X.stats.sent + 1
    Log("sent an error from " .. R.Nice(job.addon) .. " (" .. job.count .. (job.count == 1 and " time)" or " times)"))
    Later(NEXT_GAP)
  end
end

function R.TestShare()
  local addon
  for _, a in ipairs(R.order) do if R.Sharing(a) then addon = addon or a end end
  if not addon then return false end
  X.test = { addon = addon, kind = "test", msg = "This is only a test, made " .. date("%b %d, %H:%M:%S") .. ".", stack = "", version = "test", count = 1 }
  X.nextTry = math.min(X.nextTry or 0, Now() + 2)
  Log("made a test error")
  return true
end

---------------------------------------------------------------------------
-- Receiving (HOME only)
---------------------------------------------------------------------------
-- They're kept in one add-on's saved file: Last Watch's when it's here, or else the first one that loaded.
local function Box()
  local t = R.Store("LastWatch-Guild") or R.Store(R.order[1])
  if not t then return {} end
  t.inbox = t.inbox or {}
  return t.inbox
end
local function Count(t) local n = 0; for _ in pairs(t) do n = n + 1 end return n end

local function AddPerson(e, who, count)
  if e.who[who] == nil and Count(e.who) >= KEEP_PEOPLE then return end
  e.who[who] = math.max(e.who[who] or 0, count)
  e.last = time()
end
function R.AddToInbox(e)
  local box = Box()
  if box[e.key] then return end
  if Count(box) >= KEEP then
    local old
    for k, v in pairs(box) do if not old or (v.last or 0) < (box[old].last or 0) then old = k end end
    box[old] = nil
  end
  box[e.key] = e
end

-- One quiet line in chat, and never more than one every half hour.
local function Tell()
  if (X.untold or 0) == 0 or Now() < (X.nextTell or 0) then return end
  X.nextTell = Now() + 1800
  if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage("|cffd4af37Add-on errors:|r " .. X.untold .. (X.untold == 1 and " new one" or " new ones") .. " came in from other people. They're in Options > AddOns > Add-on errors.")
  end
  X.untold = 0
end

local heard, answered = {}, {}               -- who offered when; when we answered anybody
local function Answer(to, text) Queue(text, 1, to) end
local function FromSomebody(who, f)
  local now, kind, key = Now(), f[2], f[3]
  if type(key) ~= "string" or not key:find("^%x+$") or #key ~= 16 then return end
  if kind == "O" then
    local h = heard[who] or { at = -100, new = 0 }
    if now - h.at < 5 then return end          -- the real add-on never asks this often
    h.at = now; heard[who] = h
    local count, addon = math.floor(tonumber(f[4]) or 0), f[6]
    if count < 1 or count > 1e7 or type(addon) ~= "string" or not R.mine[addon] then return end
    -- At most 20 answers a minute. Everybody past that hears nothing and tries again in a quarter of an hour.
    while answered[1] and now - answered[1] > 60 do table.remove(answered, 1) end
    if #answered >= 20 then X.stats.busy = X.stats.busy + 1; return end
    answered[#answered + 1] = now
    local e = Box()[key]
    if e then
      AddPerson(e, who, count)
      X.stats.known = X.stats.known + 1
      return Answer(who, "1~K~" .. key)
    end
    if X.taking and now - X.taking.at > 60 then X.taking = nil end
    if X.taking or now < (X.nextTake or 0) or h.new >= 40 then
      X.stats.busy = X.stats.busy + 1
      return Answer(who, "1~W~" .. (h.new >= 40 and 3600 or math.min(1800, 60 + #answered * 30)))
    end
    h.new = h.new + 1
    X.taking = { who = who, key = key, count = count, kind = Plain(f[5], 12):gsub("%W", ""), addon = addon, version = Plain(f[7], 24), at = now, parts = {}, got = 0 }
    return Answer(who, "1~G~" .. key)
  elseif kind == "P" then
    local t = X.taking
    if not t or t.who ~= who or t.key ~= key then return end
    local i, n, text = tonumber(f[4]), tonumber(f[5]), f[6]
    if not i or not n or n < 1 or n > MAX_PIECES or i < 1 or i > n or i ~= math.floor(i) or (t.n and t.n ~= n) or type(text) ~= "string" then return end
    t.n, t.at = n, now
    if not t.parts[i] then t.parts[i] = text; t.got = t.got + 1 end
    if t.got < n then return end
    X.taking, X.nextTake = nil, now + 10
    local msg, stack, game = table.concat(t.parts):match("^([^~]*)~([^~]*)~([^~]*)$")
    if not msg then return end
    msg, stack, game = Plain(Unpack(msg), 500), Plain(Unpack(stack), 800), Plain(Unpack(game), 16)
    if Key(t.addon, t.version, msg) ~= key then Log("one from " .. who .. " came through garbled, left out"); return end
    R.AddToInbox({ key = key, a = R.Nice(t.addon), v = t.version, k = t.kind, m = msg, s = stack ~= "" and stack or nil, g = game, first = time(), last = time(), who = { [who] = t.count } })
    X.stats.got = X.stats.got + 1
    X.untold = (X.untold or 0) + 1
    if X.untold == 1 then X.nextTell = math.max(X.nextTell or 0, now + 300) end     -- a few minutes, so they're counted together
    Log("got one from " .. who .. ": " .. R.Nice(t.addon) .. " " .. t.version .. ": " .. (msg:gsub("\n.*", "")):sub(1, 100))
    Answer(who, "1~K~" .. key)
    if R.window and R.window:IsShown() and R.Fill then pcall(R.Fill) end
    if R.OnInbox then pcall(R.OnInbox) end
  end
end

-- Newest first: { key, a = add-on, v = version, k = kind, m = message, s = where, g = game, first, last, who = { name = times } }
function R.Inbox()
  local list = {}
  for _, a in ipairs(R.order) do
    local t = R.Store(a)
    for _, e in pairs(t and t.inbox or {}) do list[#list + 1] = e end
  end
  table.sort(list, function(x, y) if x.last ~= y.last then return x.last > y.last end return x.key < y.key end)
  return list
end
function R.InboxPeople(e)
  local names, total = {}, 0
  for name, c in pairs(e.who) do names[#names + 1] = name; total = total + c end
  table.sort(names, function(a, b) if e.who[a] ~= e.who[b] then return e.who[a] > e.who[b] end return a < b end)
  return names, total
end
function R.ClearInbox()
  local n = #R.Inbox()
  for _, a in ipairs(R.order) do local t = R.Store(a); if t then t.inbox = nil end end
  Log("cleared " .. n .. " errors from other people")
end
function R.InboxReport(add)
  local list = R.Inbox()
  if #list > 0 then
    add("FROM OTHER PEOPLE (" .. #list .. ")")
    for _, e in ipairs(list) do
      local names, total = R.InboxPeople(e)
      add(e.a .. " " .. e.v .. "  ·  " .. #names .. (#names == 1 and " person, " or " people, ") .. total .. (total == 1 and " time" or " times")
        .. "  ·  first " .. date("%m-%d %H:%M", e.first) .. ", last " .. date("%m-%d %H:%M", e.last)
        .. "  ·  " .. table.concat(names, ", ", 1, math.min(5, #names)) .. (#names > 5 and " and more" or "") .. (e.g and ("  ·  game " .. e.g) or ""))
      add(e.m)
      if e.s then add(e.s) end
      add("")
    end
  end
  if #X.log > 0 then
    add("Error sharing: " .. R.ShareStatus())
    for i = math.max(1, #X.log - 14), #X.log do add("  " .. X.log[i]) end
    add("")
  end
end

function R.ShareStatus()
  if R.IsHome() then return "Errors come to this character. " .. #R.Inbox() .. " kept." end
  if HomeAccount() then return "This account has every character's errors already, so nothing is sent." end
  local any = false
  for _, a in ipairs(R.order) do any = any or R.Sharing(a) end
  if not any then return "Off." end
  local n = #Waiting()
  if n == 0 then return "Nothing waiting to go." end
  local on = HomeOnline()
  return n .. (n == 1 and " error" or " errors") .. " waiting to go" .. (X.job and ", sending one now." or on == false and ". They go when " .. HOME .. " is on." or ".")
end

---------------------------------------------------------------------------
-- Listening
---------------------------------------------------------------------------
-- "No player named ... is currently playing", when it's the answer to our own message, is kept out of the chat window.
local function NotOnline(msg)
  msg = Seen(msg)
  if not msg or not X.toHome or Now() - X.toHome > 8 or not X.job then return false end
  local low, first = msg:lower(), HOME:match("^%S+"):lower()
  if not low:find(first, 1, true) then return false end
  local fmt = _G.ERR_CHAT_PLAYER_NOT_FOUND_S
  if type(fmt) == "string" then
    local a, b = fmt:match("^(.-)%%s(.*)$")
    if a and #(a .. b) > 4 and msg:sub(1, #a) == a and (b == "" or msg:sub(-#b) == b) then return true end
  end
  return low:find("^no player named") ~= nil or low:find("is not online%.?$") ~= nil
end
local function Filter(_, _, msg)
  if X.hideAt and X.hideAt == Now() and Seen(msg) == X.hideMsg then return true end    -- the same line in a second chat window
  if not NotOnline(msg) then return false end
  X.hideAt, X.hideMsg = Now(), msg
  Offline()
  return true
end

function X.Receive(prefix, text, channel, sender)
  if Seen(prefix) ~= PREFIX or channel ~= "WHISPER" then return end
  text, sender = Seen(text), Short(sender)
  if not text or not sender or #text > 255 then return end
  local kind, rest = text:match("^1~(%u)~(.*)$")
  if not kind then return end
  if kind == "G" or kind == "K" or kind == "W" then
    if Same(sender, HOME) and not R.IsHome() then FromHome(kind, rest) end
    return
  end
  if not R.IsHome() or Same(sender, HOME) then return end
  local f = { "1", kind }
  if kind == "P" then f[3], f[4], f[5], f[6] = rest:match("^(%x+)~(%d+)~(%d+)~(.*)$")
  else for part in (rest .. "~"):gmatch("(.-)~") do f[#f + 1] = part end end
  FromSomebody(Plain(sender, 40), f)
end

if not R.shareFrame then
  R.shareFrame = CreateFrame("Frame")
  R.shareFrame:RegisterEvent("PLAYER_LOGIN")
  R.shareFrame:RegisterEvent("CHAT_MSG_ADDON")
  R.shareFrame:SetScript("OnEvent", function(_, event, ...)
    local S = _G.DevVulxErrors.share
    if event == "CHAT_MSG_ADDON" then pcall(S.Receive, ...) else pcall(S.Login) end
  end)
end
function X.Login()
  local reg = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
  if reg then pcall(reg, PREFIX) end
  if R.IsHome() then for _, a in ipairs(R.order) do local t = R.Store(a); if t then t.home = true end end end
  local addFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
  if addFilter then pcall(addFilter, "CHAT_MSG_SYSTEM", Filter) end
  -- Everybody starts at a different moment, a couple of minutes after logging in.
  X.nextTry = Now() + 90 + math.random() * 180
  X.nextTell = Now() + 120
  X.ready = true
  C_Timer.NewTicker(1, function() pcall(Pump); if R.IsHome() then pcall(Tell) end end)
  C_Timer.NewTicker(5, function()
    local ok, err = pcall(Step)
    if not ok and not X.broke then X.broke = true; Log("sending stopped working: " .. tostring(err)); X.ready = false end
  end)
end
