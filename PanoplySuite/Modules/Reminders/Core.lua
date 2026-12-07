-- Reminders (0.9.9.9): the ENGINE. For each kind of reminder, a truthful answer to "is this waiting, and what
-- are its facts", through ONE call the list draws from:
--
--   Panoply.Reminders:List()        the reminders waiting now for this character: [ { key, title, line, icon, fix, item, facts, unproven } ]
--     key      the kind ("talentPoints", "gearUpgrade", ...); also the key of its on / off setting and of "Not now"
--     title    one plain line ("2 talent points are waiting")
--     line     one more plain line (the detail, with "as of the last mailbox visit" where that is all it knows)
--     fix      the ONE thing it points to: { label = "Open Talents", target = { page, tab, state } }; Reminders:Open(entry) goes there.
--              The tracking reminder has { label, button = { type = "spell", spell, name } } instead: the data for a one-click secure
--              button the list will build (no button is built here).
--     item     { id, link, quality } when the reminder names an item (the list shows icon + quality-coloured name + the game's tooltip)
--     facts    the numbers behind the line (for the list's tooltip and for tests)
--     unproven true when its game call has not been seen answering on WoW Forever (it is shown only when the game answered)
--   Panoply.Reminders:Hidden()      "combat" while in a fight (List() is empty then), else nil. The mark and the list hide themselves on
--                                   PLAYER_REGEN_DISABLED; this engine does no work on that event.
--   Panoply.Reminders:Snooze(key, how) / :SnoozedUntil(key) / :Unsnooze(key)   "Not now": how = "hour" | "day" | "session"
--   Panoply.Reminders:IsOn(key) / :SetOn(key, on)                              the kind's own switch (alerts' key where the kind is one)
--   Panoply.Reminders:Place()       { setting, effective, replaced, why }: where the "!" sits ("portrait" | "minimap"), and why not the portrait
--   Panoply.Reminders:Open(entry)   opens the fix's page (one step of Back / Forward, through the alerts registry's opener)
-- and the message REMINDERS_CHANGED (list) when what is waiting changed.
--
-- One more VIEW over the shared alerts registry (Core/Alerts.lua): a kind that already is an alert there (talent points, spells to buy,
-- bags nearly full, auctions in the mail) reads that alert and uses its on / off setting, so nothing is told twice and nothing is worked
-- out a second way. The kinds that are not alerts (gear upgrade in the bags, tracking, repair, pet, profession behind) are worked out in
-- Kinds.lua from the same engines the pages use, and are NOT published to the registry (Home's "Needs you" is unchanged).
--
-- A reminder is shown only when the add-on KNOWS it: a missing, hidden or unreadable game answer is "not waiting", never a guess.
-- Advice only: nothing here acts, casts, equips, buys or moves anything.
--
-- WHEN IT WORKS: each kind names the game events and Panoply messages that can change it (spec.watch). An event only marks those kinds
-- "look again" (a bag event marks the gear kind, a durability event the repair kind, UNIT_PET / UNIT_HAPPINESS only for the player's own
-- pet); the look itself runs D.SOON seconds after the LAST event (each event restarts the wait) and never later than D.SOON_MAX seconds
-- after the first, and re-runs only the marked kinds. One coarse timer, every D.TICK seconds, starts with the first listener of
-- REMINDERS_CHANGED, ends when none is left, and re-runs only the kinds marked poll (what changes with no event) and the "Not now" expiry.
-- In a fight an event only marks; nothing is worked out. No OnUpdate, nothing every frame. With no listener nothing is worked out on events.
--
-- Saved (nil-safe; an account saved by 0.9.9.8.1 has none of these):
--   account  reminderPlace = "portrait" | "minimap"        (nothing saved = portrait)
--            reminderSnoozeFor = "hour" | "day" | "session" (nothing saved = hour)
--            reminderTracking / reminderGearUpgrade / reminderRepair / reminderPetUnhappy = false switches the kind off (nothing = on)
--            (Core/Init.lua carries all seven standard values since 0.9.9.9; the engine still reads nothing as these values)
--            reminderProfessionBehind = false switches it off (nothing = on)
--   character  reminderSnooze = { [kind] = unix time the "Not now" ends }   (at most one per kind; expired ones are dropped)
--              reminderSession = { [kind] = unix time "Until I log out" was chosen } (kept across /reload; ended at the next login)
local ADDON, Panoply = ...
local C = Panoply.Compat
local D = Panoply.RemindersData

local R = { kinds = {}, order = {}, dirty = true, dirtyKeys = {}, cacheBy = {}, gen = 0 }
Panoply.Reminders = R
R.DATA = D

local function now() return (_G.time and _G.time()) or 0 end
local function cap(s) return s:sub(1, 1):upper() .. s:sub(2) end

-------------------------------------------------------------------------------
-- Kinds
-------------------------------------------------------------------------------
-- spec = { key, label (settings words), tip, eval = function(R) -> entry | nil, alertKind (the shared registry's kind, when it is one),
--          defaultOff (the kind is off until switched on), unproven, watch = { events and messages that can change it } (none: looked at
--          on every look), poll = true (looked at on the minute's timer too) }
function R:Kind(spec)
  assert(type(spec) == "table" and type(spec.key) == "string" and spec.key ~= "" and type(spec.eval) == "function"
    and type(spec.label) == "string", "Panoply.Reminders:Kind needs a key, a label and an eval")
  local A = Panoply.Alerts
  if spec.alertKind then
    assert(A and A.SettingKey, "Panoply.Reminders:Kind: the alerts registry is not loaded")
    spec.setting = A.SettingKey(spec.alertKind)
  else
    spec.setting = "reminder" .. cap(spec.key)
  end
  if not self.kinds[spec.key] then self.order[#self.order + 1] = spec.key end
  self.kinds[spec.key] = spec
  return spec
end

function R:KindList()
  local out = {}
  for _, k in ipairs(self.order) do out[#out + 1] = self.kinds[k] end
  return out
end

-- on = the player's switch. An unsaved switch is on, except for a kind that starts off.
function R:IsOn(key)
  local k = self.kinds[key]
  if not k then return false end
  local v = Panoply.db and Panoply.db[k.setting]
  if k.defaultOff then return v == true end
  return v ~= false
end

function R:SetOn(key, on)
  local k = self.kinds[key]
  if not k then return false end
  Panoply:SetOption(k.setting, on and true or false)
  self.dirty = true
  self:Soon()
  return true
end

-------------------------------------------------------------------------------
-- The place of the "!", and the player frame another add-on replaced
-------------------------------------------------------------------------------
local function ask(obj, method)
  local f = obj and obj[method]
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, obj)
  if not ok then return nil end
  return C.Readable(v)
end

local function loaded(name)
  local f = C.G("C_AddOns.IsAddOnLoaded") or _G.IsAddOnLoaded
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f, name)
  return ok and C.Readable(v) and true or false
end

-- Is the game's player frame there to carry the "!"? Returns ok, why, by (the add-on named, when one is known and loaded).
-- The hidden frame is the proof (a unit-frame add-on hides the game's frame or parents it to a hidden one); the add-on's name only names it.
function R:PlayerFrameState()
  local f = _G.PlayerFrame
  local who
  local function hidden(why)
    for _, r in ipairs(D.FRAME_REPLACERS) do if loaded(r[1]) then who = r[2] break end end
    return false, who and ("Your player frame is hidden (" .. who .. " replaced it), so the mark goes on the minimap.") or why, who
  end
  if type(f) ~= "table" then
    return false, "The game's player frame is not there, so the mark goes on the minimap."
  end
  local visible, shown = ask(f, "IsVisible"), ask(f, "IsShown")
  if visible == nil and shown == nil then
    return false, "Panoply Suite cannot tell whether the game's player frame is in use, so the mark goes on the minimap."
  end
  if visible == false or (visible == nil and shown == false) then
    return hidden("Your player frame is hidden or replaced by another add-on, so the mark goes on the minimap.")
  end
  local alpha = ask(f, "GetAlpha")
  if type(alpha) == "number" and alpha < 0.05 then
    return hidden("Your player frame is hidden or replaced by another add-on, so the mark goes on the minimap.")
  end
  return true
end

-- { setting = what the player chose, effective = where the mark goes, replaced = true when the player frame is not the game's,
--   why = the plain line for the settings, by = the add-on named }
function R:Place()
  local v = Panoply.db and Panoply.db.reminderPlace
  local want = (v == "minimap") and "minimap" or D.PLACE_DEFAULT
  local out = { setting = want, effective = want }
  if want == "portrait" then
    local ok, why, by = self:PlayerFrameState()
    if not ok then out.effective, out.replaced, out.why, out.by = "minimap", true, why, by end
  end
  return out
end

function R:SetPlace(place)
  if place ~= "portrait" and place ~= "minimap" then return false end
  Panoply:SetOption("reminderPlace", place)
  return true
end

-------------------------------------------------------------------------------
-- "Not now"
-------------------------------------------------------------------------------
local function store(create)
  local cdb = Panoply.cdb
  if type(cdb) ~= "table" then return nil end
  if type(cdb.reminderSnooze) ~= "table" then
    if not create then return nil end
    cdb.reminderSnooze = {}
  end
  return cdb.reminderSnooze
end

-- the player's length for "Not now" (their saved choice; nothing saved = D.SNOOZE_DEFAULT)
function R:SnoozeFor()
  local v = Panoply.db and Panoply.db.reminderSnoozeFor
  if type(v) == "string" and D.SNOOZE[v] then return v end
  return D.SNOOZE_DEFAULT
end

local function longestSnooze()
  local longest = 0
  for _, d in pairs(D.SNOOZE) do if d.seconds and d.seconds > longest then longest = d.seconds end end
  return longest
end

local function sessionStore(create)
  local cdb = Panoply.cdb
  if type(cdb) ~= "table" then return nil end
  if type(cdb.reminderSession) ~= "table" then
    if not create then return nil end
    cdb.reminderSession = {}
  end
  return cdb.reminderSession
end

-- a time-based value that cannot be right: not a number, past, or further ahead than the longest choice (the clock was set back)
local function badUntil(u, t) return type(u) ~= "number" or u <= t or u > t + longestSnooze() + 60 end
-- "until I log out" chosen at a time that cannot be right: not a number, in the future (clock set back), or older than a week
local function badSession(at, t) return type(at) ~= "number" or at > t + 60 or t - at > D.SESSION_MAX end

-- drops what ran out, what is not a kind, a time that cannot be right (the clock was moved) and anything over one per kind
function R:Prune()
  local t = now()
  local s = store(false)
  if s then
    for k, u in pairs(s) do
      if not self.kinds[k] or badUntil(u, t) then s[k] = nil end
    end
  end
  local ss = sessionStore(false)
  if ss then
    for k, at in pairs(ss) do
      if not self.kinds[k] or badSession(at, t) then ss[k] = nil end
    end
  end
end

-- when the line comes back: a unix time, "session" (until log out), or nil when it is not snoozed. A stored value that cannot be right
-- is dropped here, not only when something is snoozed.
function R:SnoozedUntil(key)
  local t = now()
  local ss = sessionStore(false)
  local at = ss and ss[key]
  if at ~= nil then
    if badSession(at, t) then ss[key] = nil else return "session" end
  end
  local s = store(false)
  local u = s and s[key]
  if u == nil then return nil end
  if badUntil(u, t) then s[key] = nil return nil end
  return u
end

function R:Snooze(key, how)
  if not self.kinds[key] then return false, "no such reminder" end
  how = how or self:SnoozeFor()
  local def = D.SNOOZE[how]
  if not def then return false, "no such length" end
  self:Prune()
  local s, ss = store(def.seconds ~= nil), sessionStore(def.seconds == nil)
  if def.seconds then
    if not s then return false, "nothing to save to" end
    s[key] = now() + def.seconds
    if ss then ss[key] = nil end
  else
    if not ss then return false, "nothing to save to" end
    ss[key] = now()
    if s then s[key] = nil end
  end
  self:Soon()
  return true
end

function R:Unsnooze(key)
  local ss = sessionStore(false)
  if ss then ss[key] = nil end
  local s = store(false)
  if s then s[key] = nil end
  self:Soon()
  return true
end

-------------------------------------------------------------------------------
-- The list
-------------------------------------------------------------------------------
function R:Hidden()
  if C.InCombat() then return "combat" end
  return nil
end

-- the switched-on kinds worked out, each again only when an event marked it (or everything is marked: R.dirty); the rest keep their last
-- answer. The snoozed ones are still in it.
function R:Build()
  local all = self.dirty or not self.cache
  local out = {}
  for _, key in ipairs(self.order) do
    local spec = self.kinds[key]
    if not self:IsOn(key) then
      self.cacheBy[key] = nil
    else
      local e = self.cacheBy[key]
      if all or e == nil or self.dirtyKeys[key] or not spec.watch then
        local ok, got = pcall(spec.eval, self)
        e = false
        if not ok then
          Panoply:Debug("reminder " .. key, got)
        elseif type(got) == "table" and type(got.title) == "string" and got.title ~= "" then
          got.key, got.label, got.unproven = key, spec.label, spec.unproven and true or false
          e = got
        end
        self.cacheBy[key] = e
      end
      if e then out[#out + 1] = e end
    end
  end
  self.cache, self.dirty, self.dirtyKeys = out, false, {}
  return out
end

-- what is waiting now: nothing in a fight, nothing for a switched-off or snoozed kind
function R:List()
  if C.InCombat() then return {} end
  if self.dirty or not self.cache or next(self.dirtyKeys) then self:Build() end
  local out = {}
  for _, e in ipairs(self.cache) do
    if self:IsOn(e.key) and not self:SnoozedUntil(e.key) then out[#out + 1] = e end
  end
  return out
end

function R:Count() return #self:List() end

function R:Entry(key)
  for _, e in ipairs(self:List()) do if e.key == key then return e end end
  return nil
end

-- the fix's page, as one step of Back / Forward. The tracking reminder has a button and no page.
function R:Open(e)
  if type(e) == "string" then e = self:Entry(e) end
  local t = type(e) == "table" and type(e.fix) == "table" and e.fix.target
  if type(t) ~= "table" then return false end
  local A = Panoply.Alerts
  if not (A and A.Open) then return false end
  return A:Open({ id = "reminder:" .. tostring(e.key), page = t.page, target = t })
end

-------------------------------------------------------------------------------
-- When to look again
-------------------------------------------------------------------------------
local function signature(list)
  local p = {}
  for _, e in ipairs(list) do p[#p + 1] = e.key .. "=" .. e.title .. "|" .. tostring(e.line) .. "|" .. tostring(e.item and (e.item.link or e.item.id)) .. "|" .. tostring(e.fix and e.fix.label) end
  return table.concat(p, "\n")
end

local function listeners()
  local subs = Panoply.callbacks and Panoply.callbacks.REMINDERS_CHANGED
  return subs and #subs or 0
end

-- tells the list when what is waiting differs from what it was last told (only when something listens for REMINDERS_CHANGED)
function R:Changed()
  -- nobody is listening (no list, no mark built yet): nothing is worked out; List() works it out when somebody asks
  if listeners() == 0 then return false end
  self:StartTimer()
  local list = self:List()
  local sig = signature(list)
  if sig == self.lastSig then return false end
  self.lastSig = sig
  Panoply:Fire("REMINDERS_CHANGED", list)
  return true
end

-- the way to listen: starts the minute's timer (a raw Panoply:Listen works too; the timer then starts at the next look). Returns the way out.
function R:Subscribe(fn)
  assert(type(fn) == "function", "Panoply.Reminders:Subscribe needs a function")
  Panoply:Listen("REMINDERS_CHANGED", fn)
  self:StartTimer()
  return function()
    local subs = Panoply.callbacks and Panoply.callbacks.REMINDERS_CHANGED
    for i, f in ipairs(subs or {}) do if f == fn then table.remove(subs, i) return true end end
    return false
  end
end

-- soon, once: every event restarts the wait (a generation counter: C_Timer.After cannot be cancelled), but never past D.SOON_MAX
-- after the first event of the burst; in a fight it waits for the fight to end
function R:Soon()
  if not C.G("C_Timer.After") then return self:Changed() end   -- no timers on this client: look now rather than never
  local t = C.GetTime()
  self.waitSince = self.waitSince or t
  self.gen = self.gen + 1
  local gen = self.gen
  local delay = math.max(0, math.min(D.SOON, D.SOON_MAX - (t - self.waitSince)))
  C.After(delay, function()
    if R.gen ~= gen then return end            -- a later event restarted the wait
    R.waitSince = nil
    if C.InCombat() then R.later = true return end
    R:Changed()
  end)
end

-- an event marks the kinds it can change (all of them when keys is nil). In a fight nothing is worked out.
local function mark(keys)
  if keys == nil then R.dirty = true
  else for _, k in ipairs(keys) do R.dirtyKeys[k] = true end end
  if C.InCombat() then R.later = true return end
  R:Soon()
end
R.Mark = mark

-- events and messages that mean "look at everything again" (a setting, a profile, a plan changed)
R.ALL_EVENTS = { "OPTION_CHANGED", "PROFILES_CHANGED", "PLAN_ADOPTED" }
-- the unit a UNIT_ event must be about to count: our own pet is "pet" (happiness) and UNIT_PET is sent for "player" when it changes
R.UNIT_ONLY = { UNIT_PET = "player", UNIT_HAPPINESS = "pet" }

-- the minute's timer: a self-renewing C_Timer.After (never started on a client without timers: it would run at once, forever). It
-- ends when nothing listens any more.
function R:Tick()
  self.ticking = false
  if listeners() == 0 then return end
  self:StartTimer()
  if C.InCombat() then self.later = true return end
  for _, k in ipairs(self.order) do if self.kinds[k].poll then self.dirtyKeys[k] = true end end
  self:Changed()
end
function R:StartTimer()
  if self.ticking or listeners() == 0 or not C.G("C_Timer.After") then return false end
  self.ticking = true
  C.After(D.TICK, function() R:Tick() end)
  return true
end

-- Called once by Kinds.lua after the kinds are registered: what each kind watches decides which events are listened to.
function R:Wire()
  if self.wired then return end
  self.wired = true
  local byEvent = {}
  for _, key in ipairs(self.order) do
    for _, ev in ipairs(self.kinds[key].watch or {}) do
      byEvent[ev] = byEvent[ev] or {}
      byEvent[ev][#byEvent[ev] + 1] = key
    end
  end
  local function handler(ev)
    local keys = byEvent[ev]
    local only = R.UNIT_ONLY[ev]
    return function(_, unit)
      if only and unit ~= only then return end    -- a group member's pet, or no unit at all: not ours
      mark(keys)
    end
  end
  local function listen(ev) Panoply:Listen(ev, function() mark(byEvent[ev]) end) end
  for ev in pairs(byEvent) do
    if ev == "ALERTS_CHANGED" or ev == "SPEC_TRAINER_CHANGED" or ev == "HUNTERPET_CHANGED" or ev == "PROF_UPDATED" or ev == "LEVEL_CHANGED"
      or ev == "INVENTORY_CHANGED" or ev == "AUCTION_SCAN_DONE" or ev == "AUCTION_TRADE_OWNED" then
      listen(ev)                                   -- Panoply's own messages
    elseif Panoply.On then
      Panoply:On(ev, handler(ev))                  -- the game's events
    end
  end
  for _, ev in ipairs(self.ALL_EVENTS) do Panoply:Listen(ev, function() mark(nil) end) end
  if Panoply.On then
    -- entering the world: look at everything; after a real login (not a /reload) "Until I log out" ends; stale values are dropped
    Panoply:On("PLAYER_ENTERING_WORLD", function(_, isInitialLogin, isReloadingUi)
      local ss = sessionStore(false)
      if ss and C.Readable(isInitialLogin) == true and C.Readable(isReloadingUi) ~= true then for k in pairs(ss) do ss[k] = nil end end
      R:Prune()
      mark(nil)
    end)
    Panoply:On("PLAYER_REGEN_ENABLED", function()
      if R.later then R.later = false R:Soon() end
    end)
  end
  -- the gear engine tells when a score it was waiting for arrived (an item the game had not named yet)
  if Panoply.Gear and Panoply.Gear.Subscribe then
    Panoply.Gear:Subscribe(function(_, what) if what ~= "progress" then mark({ "gearUpgrade" }) end end)
  end
end
