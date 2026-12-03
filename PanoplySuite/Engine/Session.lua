-- Panoply Suite session summary: what this play session has brought so far. Own code.
--   * Experience gained and experience per hour of the session (rested bonus included: it is what the player really got).
--   * Gold: what the character has now against what it had when the session started (can be less).
--   * Dungeon runs: each time the character walks into a dungeon or raid alive (a corpse run back in is the same run).
--   * Deaths this session (the full list is Engine/DeathLog.lua).
-- A /reload is the same session: the numbers are kept in PanoplySuiteCharDB.session at logout and picked up again when the
-- character is back within RESUME_S seconds. Reads only: nothing here moves, targets or casts.
-- Shown by UI/Misc.lua: one line on Home, one strip on the Guide page, and the XP horizon mark (Engine/Pace.lua).
-- The experience gained over the session, one point a minute at most (Session:Curve), for Field Kit's chart. A
-- /reload keeps it in a NEW per-character key, PanoplySuiteCharDB.sessionCurve, read and cleared at the next login like the session.
local ADDON, Panoply = ...
local C = Panoply.Compat
local Session = {}
Panoply.Session = Session
local floor, max = math.floor, math.max

Session.RESUME_S = 5 * 60     -- a logout shorter than this (a /reload, a quick relog) carries the session on
Session.MIN_RATE_S = 60       -- no "per hour" before a minute has gone by
Session.CURVE_STEP_S = 60     -- the chart keeps one point per minute (a later gain in the same minute moves that point)
Session.CURVE_MAX = 240       -- points kept (older ones are thinned to every other one)

Panoply.defaults.account.sessionStrip = true   -- the strip on the Guide page
Panoply.defaults.account.homeSession = true    -- the line on Home

local function wall() return (_G.time and _G.time()) or os.time() end

local function fresh()
  local lvl, xp, mx = C.XP()
  return { start = wall(), xp = 0, levels = 0, money0 = C.Money(), runs = 0, deaths = 0, last = { lvl = lvl, xp = xp, mx = mx }, curve = {} }
end

-- The session being counted (made on first use, so a test or a late caller never finds none).
function Session:Data()
  if not self.data then self.data = fresh() end
  return self.data
end

-- At login: carry on the saved session when the character was away only a moment, else start a new one.
function Session:Start()
  local saved = Panoply.cdb and Panoply.cdb.session
  local now = wall()
  if type(saved) == "table" and type(saved.at) == "number" and now - saved.at >= 0 and now - saved.at <= self.RESUME_S
      and type(saved.start) == "number" then
    local d = fresh()
    d.start = saved.start
    d.xp, d.levels = tonumber(saved.xp) or 0, tonumber(saved.levels) or 0
    d.runs, d.deaths = tonumber(saved.runs) or 0, tonumber(saved.deaths) or 0
    d.money0 = tonumber(saved.money0) or d.money0
    d.inside = saved.inside
    local curve = Panoply.cdb and Panoply.cdb.sessionCurve
    if type(curve) == "table" then
      for _, pt in ipairs(curve) do
        if type(pt) == "table" and type(pt[1]) == "number" and type(pt[2]) == "number" then d.curve[#d.curve + 1] = { pt[1], pt[2] } end
      end
    end
    self.data = d
  else
    self.data = fresh()
  end
  if Panoply.cdb then Panoply.cdb.session, Panoply.cdb.sessionCurve = nil, nil end
  self:CheckInstance()
  Panoply:Fire("SESSION_CHANGED", "start")
  return self.data
end

-- At logout: what a /reload needs to carry on.
function Session:Save()
  local d = self.data
  if not (d and Panoply.cdb) then return end
  Panoply.cdb.session = { at = wall(), start = d.start, xp = d.xp, levels = d.levels, runs = d.runs, deaths = d.deaths,
    money0 = d.money0, inside = d.inside }
  if d.curve and #d.curve > 0 then
    local out = {}
    for i, pt in ipairs(d.curve) do out[i] = { pt[1], pt[2] } end
    Panoply.cdb.sessionCurve = out
  end
end

-- a point of the chart: experience gained so far, at seconds since the start (one point a minute)
function Session:NotePoint()
  local d = self:Data()
  d.curve = d.curve or {}
  local t = math.max(0, wall() - d.start)
  local last = d.curve[#d.curve]
  if last and t - last[1] < self.CURVE_STEP_S and #d.curve > 1 then last[2] = d.xp
  else d.curve[#d.curve + 1] = { t, d.xp } end
  if #d.curve > self.CURVE_MAX then
    local kept = {}
    for i, pt in ipairs(d.curve) do if i % 2 == 1 or i == #d.curve then kept[#kept + 1] = pt end end
    d.curve = kept
  end
end

-- The chart: { { t = seconds since the start, xp = gained by then } }, from 0 at the start, and the session's length now.
function Session:Curve()
  local d = self:Data()
  local seconds = math.max(0, wall() - d.start)
  local out = { { t = 0, xp = 0 } }
  for _, pt in ipairs(d.curve or {}) do
    if pt[1] > out[#out].t then out[#out + 1] = { t = pt[1], xp = pt[2] } else out[#out].xp = pt[2] end
  end
  return out, seconds
end

function Session:Reset()
  self.data = fresh()
  self:CheckInstance(true)
  Panoply:Fire("SESSION_CHANGED", "reset")
end

-- Experience: the difference since the last look. A new level is "the rest of the old level plus what is in the new one";
-- the bar going back to a smaller number with the same level is the same thing (the level number can lag behind the bar).
function Session:NoteXP()
  local d = self:Data()
  local lvl, xp, mx = C.XP()
  local last = d.last
  d.last = { lvl = lvl, xp = xp, mx = mx }
  if not last then return 0 end
  local gained = 0
  if lvl == last.lvl and xp >= last.xp then gained = xp - last.xp
  elseif lvl == last.lvl + 1 then
    gained = max(0, (last.mx or 0) - (last.xp or 0)) + xp
    d.levels = d.levels + 1
  elseif lvl == last.lvl and xp < last.xp then
    -- the bar rolled over and the level number has not caught up: the level-up is counted now, and the level is remembered as
    -- already gained so that the number catching up is not a second level-up
    gained = max(0, (last.mx or 0) - (last.xp or 0)) + xp
    d.levels = d.levels + 1
    d.last.lvl = lvl + 1
  elseif lvl > last.lvl + 1 then
    d.levels = d.levels + (lvl - last.lvl)
  end
  if gained > 0 then d.xp = d.xp + gained self:NotePoint() Panoply:Fire("SESSION_CHANGED", "xp") end
  return gained
end

-- Dungeon runs: walking in is a new run; coming back in after dying inside (the corpse run: the game may already have the
-- character alive again at the door), or as a ghost, is the same one.
function Session:CheckInstance(quiet)
  local d = self:Data()
  local inside, kind = C.InInstance()
  local dungeon = inside and (kind == "party" or kind == "raid")
  if dungeon and not d.inside then
    d.inside = true
    local back = d.diedInside or (C.IsDead and C.IsDead())
    d.diedInside = nil
    if not quiet and not back then d.runs = d.runs + 1 Panoply:Fire("SESSION_CHANGED", "run") end
  elseif not dungeon and d.inside then
    d.inside = nil
  end
  return d.runs
end

function Session:NoteDeath()
  local d = self:Data()
  d.deaths = d.deaths + 1
  Panoply:Fire("SESSION_CHANGED", "death")
end

-- The numbers: { seconds, xp, xph (nil in the first minute), gold (copper, may be negative), runs, deaths, levels }
function Session:Stats()
  local d = self:Data()
  local seconds = max(0, wall() - d.start)
  local out = { seconds = seconds, xp = d.xp, gold = C.Money() - (d.money0 or 0), runs = d.runs, deaths = d.deaths, levels = d.levels }
  if seconds >= self.MIN_RATE_S then out.xph = d.xp / seconds * 3600 end
  return out
end

-- "+3g 20s", "-45s 10c", "no change"
function Session.GoldText(copper)
  copper = floor((copper or 0) + 0.5)
  if copper == 0 then return "no change" end
  return (copper > 0 and "+" or "-") .. C.FormatMoney(copper)
end

-- "12 min", "1 h 05 min"
function Session.TimeText(seconds)
  local m = floor((seconds or 0) / 60)
  if m < 60 then return ("%d min"):format(m) end
  return ("%d h %02d min"):format(floor(m / 60), m % 60)
end

local function number(n) return Panoply.Pace and Panoply.Pace.Number and Panoply.Pace.Number(n) or tostring(floor((n or 0) + 0.5)) end

-- The parts of the strip, in order: experience per hour, gold, dungeon runs (deaths only when there were any).
function Session:Parts()
  local s = self:Stats()
  local parts = {}
  if s.xph then parts[#parts + 1] = ("%s XP per hour"):format(number(s.xph))
  else parts[#parts + 1] = ("%s XP so far"):format(number(s.xp)) end
  parts[#parts + 1] = "Gold: " .. Session.GoldText(s.gold)
  parts[#parts + 1] = s.runs == 1 and "1 dungeon run" or ("%d dungeon runs"):format(s.runs)
  if s.deaths > 0 then parts[#parts + 1] = s.deaths == 1 and "1 death" or ("%d deaths"):format(s.deaths) end
  return parts, s
end

-- One line: "This session (42 min): 7,400 XP per hour, Gold: +3g 20s 0c, 1 dungeon run"
function Session:Line()
  local parts, s = self:Parts()
  return ("This session (%s): %s"):format(Session.TimeText(s.seconds), table.concat(parts, ", ")), s
end

Panoply:On("PLAYER_LOGIN", function() Session:Start() end)
Panoply:On("PLAYER_LOGOUT", function() Session:Save() end)
for _, ev in ipairs({ "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP" }) do Panoply:On(ev, function() Session:NoteXP() end) end
for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do Panoply:On(ev, function() Session:CheckInstance() end) end
Panoply:On("PLAYER_MONEY", function() Panoply:Fire("SESSION_CHANGED", "gold") end)
-- a death inside a dungeon: the walk back in is part of the same run (whether or not the death log is on)
Panoply:On("PLAYER_DEAD", function() local d = Session:Data() if d.inside then d.diedInside = true end end)

-------------------------------------------------------------------------------
-- The farm session is part of this one session recorder. Session.Farm is the
-- farm session's state: start, stop, pause, resume, the active time, the tick, the numbers and the /reload carry-on. Modules/FarmFinder/
-- Session.lua (FF.Session is this same table) adds only the farm bar's display and the counting hooks (loot, coin, kills, nodes) that
-- Modules/FarmFinder/Log.lua calls. Saved data, unchanged: PanoplySuiteCharDB.farmSession = { on, paused ("manual" | "afk" | "idle"),
-- item, count, key, kind, where, instance, gid, started, active, activeAt, activeMark, tickAt, items = { [id] = n }, skip = { [id] = true },
-- coin, kills, nodes, got, loots, entries, reachedAt (NEW: the active seconds when a typed target was reached) }; times are the wall clock.
-- Pause: by hand (stays until Resume), or by itself when the player is AFK (Compat.IsAFK) or idle (no loot, kill or movement for
-- IDLE_SECONDS; the idle minutes are taken back out of the active time). Loot, a kill or moving again resumes an automatic pause.
-------------------------------------------------------------------------------
local FR = { on = false }
Session.Farm = FR
FR.TICK = 1                 -- seconds between two refreshes while a session runs (one ticker)
FR.TICK_MAX = 10            -- seconds one tick may add (a loading screen or a stall adds no more)
FR.IDLE_SECONDS = 180       -- no loot, kill or movement this long: the session pauses itself (and the idle time is taken back)
FR.SETTLE_SECONDS = 300     -- active seconds before a pace (items an hour, gold an hour) or time left is shown ...
FR.SETTLE_LOOTS = 5         -- ... and loots (items or coin taken), for gold an hour
FR.MOVE_EPS = 0.0005        -- map fraction the player must move to count as moving (a few yards)
local function FF() return Panoply.FarmFinder end
local function fire(state) Panoply:Fire(state and "FARM_SESSION_CHANGED" or "FARM_SESSION_TICK") end

-- the saved state (PanoplySuiteCharDB.farmSession), or nil
function FR.State()
  local c = Panoply.cdb
  local st = c and c.farmSession
  return type(st) == "table" and st or nil
end
FR.on = false

function FR:Start(item, count, row, gid)
  local c = Panoply.cdb
  -- A session started any other way than Farm this has no item-first target: the old one's route goes
  local FI = FF().Items
  if FI and not FI.starting then
    if self.on and self.st and FI.OnStop then FI.OnStop(self.st) elseif c then c.farmBarRoute = nil end
  end
  if self.on and FF().History then FF().History.Save(self) end   -- the session before it is kept in the farm history
  if not c then return nil end
  local t = wall()
  local st = { on = true, item = tonumber(item), count = tonumber(count), key = row and row.key, kind = row and row.kind, gid = gid,
    where = row and (row.where or row.label), instance = row and row.kind == "dungeon" and row.where or nil,
    started = t, active = 0, activeAt = t, activeMark = 0, tickAt = t, items = {}, skip = {}, coin = 0, kills = 0, nodes = 0, got = 0,
    loots = 0, entries = 0 }
  c.farmSession = st
  self:Bind(st)
  fire(true)
  if self.Show then self:Show() end
  return st
end

-- the session object reads its saved state (Start, and a /reload)
function FR:Bind(st)
  self.st = st
  self.stopRestored = nil   -- (a bound session puts its saved stop back once: Modules/FarmFinder/Planner.lua PL.Track)
  self.on = st and st.on == true or false
  if st then
    self.item, self.count, self.key, self.kind, self.gid, self.where, self.instance = st.item, st.count, st.key, st.kind, st.gid, st.where, st.instance
    self.items, self.coin, self.kills, self.nodes, self.got = st.items, st.coin, st.kills, st.nodes, st.got
  end
  if self.on then self:StartTicker() else self:StopTicker() end
end

function FR:Stop()
  if self.on and FF().History then FF().History.Save(self) end   -- kept in the farm history (History.lua)
  local st = self.st
  if self.on and FF().Items and FF().Items.OnStop then FF().Items.OnStop(st) end   -- the recent list keeps what it gathered
  self.on = false
  self:StopTicker()
  if st then st.on = false end
  local c = Panoply.cdb
  if c then c.farmSession = nil end   -- nothing of a stopped session stays saved but its history record
  self.last = st                      -- the bar shows what the stopped session made, until it is closed or started again
  fire(true)
  if self.Refresh then self:Refresh() end
end

function FR:Pause(why)
  local st = self.st
  if not (self.on and st) or st.paused then return end
  self:Accrue()
  if why == "afk" or why == "idle" then st.active = math.max(0, st.activeMark or 0) end   -- the minutes since the last activity are taken back
  st.paused = why or "manual"
  fire(true)
  if self.Refresh then self:Refresh() end
end

function FR:Resume()
  local st = self.st
  if not (self.on and st and st.paused) then return end
  local t = wall()
  st.paused, st.tickAt, st.activeAt, st.activeMark = nil, t, t, st.active
  fire(true)
  if self.Refresh then self:Refresh() end
end

-- active time up to now (ticks add their seconds; a paused session adds none)
function FR:Accrue()
  local st = self.st
  if not st then return end
  local t = wall()
  if self.on and not st.paused then
    local d = t - (st.tickAt or t)
    if d > 0 then st.active = (st.active or 0) + math.min(d, FR.TICK_MAX) end
  end
  st.tickAt = t
end

-- something happened (loot, a kill, a node, moving): an automatic pause ends; a pause by hand stays
function FR:Activity()
  local st = self.st
  if not (self.on and st) then return false end
  if st.paused == "afk" or st.paused == "idle" then
    if st.paused == "afk" and C.IsAFK and C.IsAFK() then return false end
    self:Resume()
  end
  if st.paused then return false end
  self:Accrue()
  st.activeAt, st.activeMark = wall(), st.active
  return true
end


-- One tick: the active time, AFK, idle and movement, then the bar's text.
function FR:Tick()
  local st = self.st
  if not (self.on and st) then return end
  if self.OnTick then self:OnTick() end   -- (the farm guide's stop and laps, Modules/FarmFinder/Session.lua)
  if not st.paused then
    if C.IsAFK and C.IsAFK() then self:Pause("afk") return end
    local m, x, y = C.GetPlayerPos()
    local moved = false
    if m and x and y then
      local lp = self.lastPos
      moved = lp and (lp[1] ~= m or math.abs(lp[2] - x) > FR.MOVE_EPS or math.abs(lp[3] - y) > FR.MOVE_EPS) or false
      self.lastPos = { m, x, y }
    end
    if moved or (C.InCombat and C.InCombat()) then self:Activity() else self:Accrue() end
    if wall() - (st.activeAt or wall()) >= FR.IDLE_SECONDS then self:Pause("idle") return end
  elseif st.paused == "afk" and not (C.IsAFK and C.IsAFK()) then
    self:Resume()
  else
    local m, x, y = C.GetPlayerPos()
    local lp = self.lastPos
    -- (after a /reload there is no last place yet: the first tick notes it, so moving from there ends an idle pause)
    if m and x and y and not lp then self.lastPos = { m, x, y } end
    if st.paused == "idle" and m and lp and (lp[1] ~= m or math.abs(lp[2] - x) > FR.MOVE_EPS or math.abs(lp[3] - y) > FR.MOVE_EPS) then
      self.lastPos = { m, x, y }
      self:Resume()
    end
    st.tickAt = wall()
  end
  if self.Refresh then self:Refresh() end
end

function FR:StartTicker()
  if self.ticker then return end
  self.ticker = C.NewTicker(FR.TICK, function() FR:Tick() end)
end
function FR:StopTicker()
  if self.ticker and self.ticker.Cancel then self.ticker:Cancel() end
  self.ticker = nil
end

-- The numbers, for the bar, the Farm page and the tests: { goal, have, left, elapsed, haul (Value.Haul), value, coin, total, floor,
-- perHour, floorPerHour, settling, secondsLeft, kills, nodes, loots, paused, entries, cap, wait }
function FR:Numbers(st)
  st = st or (self.on and self.st) or nil
  if not st then return nil end
  if st == self.st and self.on then self:Accrue() end
  local g = st.item and FF().Goal(st.item)
  local n = { elapsed = math.max(0, st.active or 0), kills = st.kills or 0, nodes = st.nodes or 0, loots = st.loots or 0, paused = st.paused,
    kind = st.kind, item = st.item }
  if st.item then
    n.goal = (g and g.n) or st.count or 0
    n.have = FF().Have(st.item, g and g.bank)
    n.left = math.max(0, n.goal - n.have)
    n.name, n.bank = FF().ItemName(st.item), g and g.bank
  end
  local haul = FF().Value.Haul(st.items, st.coin, st.skip)
  n.haul, n.value, n.coin, n.total, n.floor = haul, haul.vendor + haul.auction, haul.coin, haul.total, haul.floor
  n.vendor, n.auction = haul.vendor, haul.auction
  n.settling = n.elapsed < FR.SETTLE_SECONDS or n.loots < FR.SETTLE_LOOTS
  if not n.settling and n.elapsed > 0 then
    n.perHour = math.floor(n.total / (n.elapsed / 3600))
    n.floorPerHour = math.floor(n.floor / (n.elapsed / 3600))
    local got = st.got or 0
    if st.item and got > 0 then n.secondsLeft = n.left / (got / n.elapsed) end
  end
  if st.kind == "dungeon" or (st.entries or 0) > 0 or FF().EntriesThisHour() > 0 then
    local lim = FF().EntryLimit()
    n.entries, n.cap, n.wait = lim.n, lim.cap, lim.wait
  end
  return n
end


-- a /reload or a new login: the saved session carries on (paused when it was, or when the player was gone longer than IDLE_SECONDS)
function FR:Restore()
  if self.on then return end
  local st = FR.State()
  if not (st and st.on) then return end
  local t = wall()
  -- The farm bar has no pause control any more (Stop farming only), so a session an earlier version saved
  -- paused by hand comes back as an idle pause, which ends by itself when the player moves or loots
  if st.paused == "manual" then st.paused = "idle" end
  if not st.paused and t - (st.tickAt or t) > FR.IDLE_SECONDS then st.paused = "idle" st.active = math.max(0, st.activeMark or st.active or 0) end
  st.tickAt = t
  if not st.paused then st.activeAt, st.activeMark = t, st.active end
  self:Bind(st)
  if self.Show then self:Show() end
  fire(true)
end

Panoply:On("PLAYER_ENTERING_WORLD", function() FR:Restore() end)
Panoply:On("PLAYER_LOGOUT", function() if FR.on then FR:Accrue() end end)
