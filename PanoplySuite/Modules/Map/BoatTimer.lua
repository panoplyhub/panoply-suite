-- Map module, BOAT TIMER: a countdown to the next boat or zeppelin at each of its docks. On the dock icons of the world map (Icons.lua),
-- in their hover, on the minimap at the dock's own spot while the player stands near it, and on demand for every route with /pboats.
--   * The game has no timetable an add-on can ask for. A boat or zeppelin goes round the same loop all day, and where it is on that
--     loop can only be SEEN, by riding it. One real observation times the whole route (every dock of it) until the server restarts.
--   * How long the loop, each crossing and each dock wait take is measured: Data/TransportMeasured.lua holds DockWatch's numbers
--     (DockWatch by Wyveryx, MIT; NOTICE.md), laid over the route's own path from Data/TransportSchedule.lua.
--   * A time is kept per SERVER (the server number in the player's GUID: WoW Forever names no realm), not per layer: the boats run on
--     the same clock on every layer (DockWatch's finding; built DockWatch's way, 0.9.9.8.1).
--   * What the player sees at a dock:
--       - a time: the route was timed by the player's own ride, or by a guild or group member's, and confirmed in the last two days;
--       - "~" before the time: it was last confirmed more than two days ago, so it may be off;
--       - "Learning": no one has timed it on this server, or the server has restarted since (a restart resets every boat), or its
--         time is over a week old. No number is ever shown that does not come from a real ride.
--   * Learning: the player's own ride (moving fast along a route's own path). The moment the boat moves off from a dock the player
--     stood at, and the moment it stands still at one of its docks, each time the route (PanoplySuiteBoatTimerDB.times).
--   * Sharing, in the game only (nothing goes through Panoply Hub): with "Share boat times" on (Map page; on as shipped) a time is
--     sent silently, as an add-on message, to the player's guild and group, and theirs are taken in. A message holds the server
--     number, the route, when it was seen and where the boat was on its loop: nothing about the player. Off: nothing is sent and
--     nothing is taken in.
--   * A restart is known from the game's own shutdown warning in chat, the player's or one a guild or group member saw.
--   * The boats themselves, moving, on the world map and the minimap, and the departure notice at a dock: only with a real time.
--   * The Deeprun Tram and the portals have no countdown (the tram's cars come every minute or so inside the tunnel; a portal does not
--     run on a timetable).
--   * Switches: mapBoatTimer (the countdown) and mapBoatShare (sharing), both on as shipped (Map page > Info and connections).
--   * Saved fields of earlier versions: .anchors (0.9.9.8's rides) are read once and turned into .times; .readings, .realms and .dev
--     are left as they are.
-- The rules for "~", "Learning", a restart and a second witness follow DockWatch's (MIT, Copyright (c) 2026 Wyveryx;
-- Licenses/DockWatch/LICENSE), and the reading of the shutdown warning is ported from its DockWatch.lua. Own code otherwise.
-- Information only: nothing is boarded, targeted or used for you.
local ADDON, Panoply = ...
local C, Skin, M = Panoply.Compat, Panoply.Skin, Panoply.Map
local R = C.Readable
local floor, max, min, sqrt, abs = math.floor, math.max, math.min, math.sqrt, math.abs

local BT = {}
M.BoatTimer = BT

BT.KINDS = { ship = true, zeppelin = true }   -- what has a countdown (skycutters are drawn and switched as zeppelins)
BT.TICK = 1               -- s between two updates of the countdowns
BT.NEAR_YD = 120          -- the minimap shows the countdown of the docks this close
BT.MM_MAX = 4             -- at most this many labels on the minimap
BT.MM_PT = 10             -- their words, in points
BT.MM_MOVE = 0.2          -- s between two placings of the labels as the player walks or turns (their words change once a second)
BT.TAG_PT = 10            -- the countdown line under a dock's words, in points at Size 100%
BT.UNKNOWN = "Not measured yet"
BT.LEARNING = "Learning"
-- A time's age
BT.FRESH_S = 48 * 3600    -- s: a time last confirmed longer ago than this shows "~" (DockWatch's 48 hours)
BT.KEEP_S = 7 * 86400     -- s: older than this it is not used at all (the hundredths of a loop's length add up, and a restart is likely)
BT.SLACK_S = 120          -- s: a time dated this far ahead of our clock is taken as seen now; further ahead it is dropped
-- The player's own ride
BT.RIDE_SAMPLES = 8       -- s of riding (one place a second) before a ride counts
BT.RIDE_SPEED = 15        -- yd/s: at least this fast on average (running, swimming and riding a mount are slower; boats ~24 yd/s)
BT.RIDE_FAST = 80         -- yd/s: faster than this is no boat (a loading screen, a flight)
BT.PATH_NEAR = 60         -- yd: every place of the ride this close to the route's path
BT.DOCK_YD = 50           -- yd: standing still this close to a dock's spot is at that dock
BT.STILL = 2              -- yd/s: slower than this is standing still
BT.CARRY = 0.5            -- yd/s: moved at least this fast while not moving oneself is being carried (a boat moves off slowly)
BT.TRACK = 60             -- the last places kept, one a second (a boat takes a while to come up to speed)
BT.WARN_YD = 60           -- yd: the departure notice shows this close to a dock
BT.WARN_S = 30            -- s: ...when the boat there leaves within this
BT.BOAT_PX = 13           -- a moving boat's mark on the world map, in screen pixels at Size 100%
BT.MM_BOAT_PX = 10        -- and on the minimap
-- Two times of one route
BT.AGREE_S = 10           -- s: two times this close on the loop are the same time (a place a second, whole seconds in a message)
BT.RECENT_S = 3 * 3600    -- s: a newer shared time that does not match a time of ours confirmed this lately waits for a second sender
BT.RESTART_MAX_S = 7200   -- s: a shutdown warning counts down at most this long
-- Sharing (add-on messages to the guild and the group)
BT.PREFIX = "PanoplyBoat"
BT.MSG_MAX = 240          -- bytes in one message
BT.REPLY_MIN, BT.REPLY_MAX = 2, 12   -- s: an answer to a request waits a random while (what others answered meanwhile is not sent again)
BT.REPLY_EVERY = 30       -- s: at most one answer a channel this often
BT.ASK_EVERY = 60         -- s: at most one request a channel this often
BT.LOGIN_ASK_S = 15       -- s after login: the guild and the group are asked for their times
BT.ECHO_S = 10            -- s: our own message coming back within this is ours
BT.RETRY_S, BT.RETRY_MAX = 10, 6     -- a send the game refused (a fight, too many at once) is tried again this often, this many times

local function plain(name) return M.Icons and M.Icons.Plain and M.Icons.Plain(name) or tostring(name or "") end
local function kindLabel(kind) local k = M.Icons and M.Icons.KINDS[kind] return k and k.label or "Boat" end

-------------------------------------------------------------------------------
-- The game: the server's clock and the player's place (each read at call time; a value the game keeps secret is no value)
-------------------------------------------------------------------------------
function BT:Now()
  local f = _G.GetServerTime
  local v = f and R(f())
  if type(v) == "number" then return v end
  return _G.time and time() or os.time()
end

-- continent, world x, world y (the route data's axes: x north, y west): for the minimap labels only
function BT:WorldPos()
  local m, x, y = C.GetPlayerPos()
  if m then
    local c, wx, wy = C.WorldPos(m, x, y)
    if c and wx and wy then return c, wx, wy end
  end
  local up = _G.UnitPosition
  if type(up) == "function" then
    local ok, a, b, _, inst = pcall(up, "player")
    a, b, inst = R(a), R(b), R(inst)
    if ok and type(a) == "number" and type(b) == "number" and type(inst) == "number" then return inst, a, b end
  end
  return nil
end

-------------------------------------------------------------------------------
-- The route data and the timetable
-------------------------------------------------------------------------------
local function routeData()
  local Rt = Panoply.Route
  return Rt and Rt.DisplayData and Rt:DisplayData() or nil
end

local idCache = setmetatable({}, { __mode = "k" })
function BT:Transport(id)
  local RD = routeData()
  if not (RD and RD.transports and id) then return nil end
  local byId = idCache[RD.transports]
  if not byId then
    byId = {}
    for _, t in ipairs(RD.transports) do byId[t[1]] = t end
    idCache[RD.transports] = byId
  end
  return byId[id]
end

function BT:On()
  local db = Panoply.db
  return M.active and db ~= nil and db.mapBoatTimer ~= false
end

-- transport t's own path from the shipped timetable (PATHS): { { at s, cont, x, y, wait s }, ... }, or nil. The places are the
-- client's; the seconds are the shipped ones (BT:RawSchedule lays the measured seconds over them).
local pathCache = {}
function BT:Path(t)
  local all = Panoply.TransportSchedule
  local P = all and all.PATHS and all.PATHS[C.Flavor()]
  local s = P and t and P[t[1]]
  if type(s) ~= "string" then return nil end
  local c = pathCache[s]
  if c == nil then
    c = {}
    for a, cont, x, y, w in s:gmatch("([%-%d%.]+),(%d+),([%-%d%.]+),([%-%d%.]+),(%d+)") do
      c[#c + 1] = { tonumber(a), tonumber(cont), tonumber(x), tonumber(y), tonumber(w) }
    end
    if #c < 2 then c = false end
    pathCache[s] = c
  end
  return c or nil
end

-- how far two "second 0 of the loop" moments are apart on a loop of P seconds (0 .. P / 2)
local function apart(P, a, b)
  local d = (a - b) % P
  return min(d, P - d)
end
BT.Apart = apart

-- The measured row m (Data/TransportMeasured.lua: the loop, each dock's wait, each crossing) laid over the shipped row sc and its
-- path: the same docks in the same order at the same places, with the measured seconds. The path's first point stays second 0; each
-- crossing's points keep their share of that crossing. Crossings and waits that do not add up to the measured loop to the hundredth
-- are made to: the loop is the number kept, the crossings stretch by that hair. nil when m does not fit the row.
function BT:Measured(sc, path, m)
  local n = #sc.stops
  if not (type(m) == "table" and tonumber(m.loop) and type(m.wait) == "table" and type(m.trip) == "table" and n >= 2 and #m.wait == n and #m.trip == n) then return nil end
  local at0, w0, wsum, tsum = {}, {}, 0, 0
  for i, st in ipairs(sc.stops) do
    at0[i], w0[i] = tonumber(st.at) or 0, tonumber(st.wait) or 0
    if not (tonumber(m.wait[i]) and tonumber(m.trip[i]) and m.wait[i] >= 0 and m.trip[i] > 0) then return nil end
    wsum, tsum = wsum + m.wait[i], tsum + m.trip[i]
  end
  -- The shipped path is the measure of the shipped seconds: a dock's shipped wait is its path point's, and the shipped loop ends
  -- where the path comes back to its own first point. (The Feathermoon ferry's row says 60 s where its path waits 30, and its path
  -- runs on past its start; the points after the return are left out.)
  local P0, close = sc.period / 1000, nil
  if path then
    for i = 1, n do
      for _, q in ipairs(path) do if abs(q[1] - at0[i]) < 0.05 and q[5] > 0 then w0[i] = q[5] break end end
    end
    for j = #path, 2, -1 do
      local q = path[j]
      if q[2] == path[1][2] and abs(q[3] - path[1][3]) < 1 and abs(q[4] - path[1][4]) < 1 and q[1] > at0[n] + w0[n] then close, P0 = j, q[1] break end
    end
  end
  for i = 2, n do if at0[i] <= at0[i - 1] + w0[i - 1] then return nil end end
  local wrap0 = P0 - (at0[n] + w0[n]) + at0[1]            -- the shipped seconds of the last crossing (it passes the path's first point)
  if not (m.loop > wsum and wrap0 > 0) then return nil end
  local k = (m.loop - wsum) / tsum
  local wrapK = m.trip[n] * k / wrap0
  local at = { at0[1] * wrapK }
  for i = 2, n do at[i] = at[i - 1] + m.wait[i - 1] + m.trip[i - 1] * k end
  -- a shipped second of the loop -> the measured one
  local function measured(a)
    if a <= at0[1] then return a * wrapK end
    for i = 1, n do
      local leave0 = at0[i] + w0[i]
      if a <= leave0 then return at[i] + (w0[i] > 0 and (a - at0[i]) / w0[i] * m.wait[i] or 0) end
      local next0 = at0[i + 1]
      if next0 and a <= next0 then return at[i] + m.wait[i] + (a - leave0) / (next0 - leave0) * m.trip[i] * k end
    end
    return at[n] + m.wait[n] + (a - (at0[n] + w0[n])) * wrapK
  end
  local out = { period = floor(m.loop * 1000 + 0.5), from = "measured", stops = {} }
  for i = 1, n do out.stops[i] = { at = at[i], wait = m.wait[i] } end
  if path then
    out.path = {}
    for j = 1, close or #path do
      local q = path[j]
      local w = q[5]
      if w > 0 then for i = 1, n do if abs(q[1] - at0[i]) < 0.05 then w = m.wait[i] end end end
      out.path[j] = { measured(q[1]), q[2], q[3], q[4], w }
    end
  end
  return out
end

-- The timetable row of transport t as it is counted: { period = ms, from = "measured" | the shipped "table" / "speed",
-- stops = { { at = s, wait = s }, ... }, path = { { at s, cont, x, y, wait s }, ... } | nil }, or nil (no row: not measured yet).
local built = setmetatable({}, { __mode = "k" })
function BT:RawSchedule(t)
  local all = Panoply.TransportSchedule
  local fl = C.Flavor()
  local rows = all and all[fl]
  local sc = rows and t and rows[t[1]]
  if type(sc) ~= "table" or not tonumber(sc.period) or sc.period <= 0 or type(sc.stops) ~= "table" then return nil end
  local TM = Panoply.TransportMeasured
  local m = TM and TM[fl] and TM[fl][t[1]] or nil
  local c = built[sc]
  if c and c.m == m then return c.out end
  local path = self:Path(t)
  local out = m and self:Measured(sc, path, m) or nil
  if not out then out = { period = sc.period, from = sc.periodFrom, stops = sc.stops, path = path } end
  built[sc] = { m = m, out = out }
  return out
end

-- A dock's mark (Icons.lua) carries how often the boat leaves and how long each ride takes, from the route data. Where the route has
-- measured seconds, the mark gets those, so its hover says the same numbers the countdown counts on: the loop, and for each place it
-- goes the seconds from leaving this dock to arriving there (waits at docks passed on the way included).
function BT:MeasurePin(pin, t)
  if not (pin and t and BT.KINDS[t[3]]) then return end
  local sc = self:RawSchedule(t)
  local from = sc and sc.from == "measured" and sc.stops[pin.stop]
  if not from then return end
  local P = sc.period / 1000
  pin.interval = P
  for _, d in ipairs(pin.dests or {}) do
    local to = d.stop and sc.stops[d.stop]
    if to then d.secs = (to.at - from.at - from.wait) % P end
  end
end

-- where a transport's loop stands at server time `now` (s), from its time e ({ zero = s, ... }): ms into its loop
function BT:LoopMs(sc, e, now)
  return ((now - e.zero) * 1000) % sc.period
end

-- Where the countdown of transport t at stop si stands now:
--   { state = "unknown" }                    no timetable row: no time
--   { state = "learning", why }              no real time for this server now: why = "restart" (the server restarted since),
--                                            "old" (over a week old) or nil (never timed here)
--   { state = "count", left, ago, docked, leaves, period, approx, src, age, loose }
--     left: s to the next arrival; ago: s since the last one; docked: it is at this dock now, and leaves: s until it leaves (when
--     docked, else after the next arrival); approx: last confirmed over two days ago ("~"); src: "ride" | "shared"; age: s since
--     it was last confirmed; loose: the loop's length is not a measured one
function BT:State(t, si, now)
  if not (t and BT.KINDS[t[3]] and t[6] and t[6][si]) then return nil end
  local sc = self:RawSchedule(t)
  local stop = sc and sc.stops[si]
  if not (stop and tonumber(stop.at)) then return { state = "unknown" } end
  now = now or self:Now()
  local e, why = self:TimeFor(t[1], now)
  if not e then return { state = "learning", why = why, period = sc.period / 1000 } end
  local P = sc.period
  local T = self:LoopMs(sc, e, now)
  local A, W = stop.at * 1000, (tonumber(stop.wait) or 0) * 1000
  local since = (T - A) % P
  -- (the very moment of an arrival or of a departure, to the millisecond: it has arrived, it has left)
  if P - since < 1 then since = 0 elseif abs(since - W) < 1 then since = W end
  local st = { state = "count", period = P / 1000, ago = since / 1000, src = e.src, age = max(0, now - e.at),
    approx = now - e.at > self.FRESH_S, loose = sc.from ~= "measured" }
  if since < W then
    st.docked, st.leaves, st.left = true, (W - since) / 1000, (P - since) / 1000
  else
    st.left = (P - since) / 1000
    st.leaves = st.left + W / 1000
  end
  return st
end

-------------------------------------------------------------------------------
-- Words
-------------------------------------------------------------------------------
function BT.Clock(s)
  s = max(0, floor(s + 0.5))
  return ("%d:%02d"):format(floor(s / 60), s % 60)
end
local clock = BT.Clock
-- "~" before a time that was last confirmed over two days ago
local function tilde(st) return st.approx and "~" or "" end

-- how long ago, in a few words
function BT.Ago(s)
  s = max(0, tonumber(s) or 0)
  if s < 90 then return "just now" end
  if s < 5400 then return ("%d min ago"):format(floor(s / 60 + 0.5)) end
  if s < 2 * 86400 then return ("%d h ago"):format(floor(s / 3600 + 0.5)) end
  return ("%d days ago"):format(floor(s / 86400 + 0.5))
end

-- the words that follow a dock's own words on the map ("Boat to Theramore" + " in 2:08"); `who` names the ride when one badge
-- stands for several ("2 boats" + " Theramore in 2:08")
function BT:Words(st, who)
  local pre = who and (who .. " ") or ""
  if st.state == "learning" then return self.LEARNING end
  if st.state ~= "count" then return "not measured yet" end
  if st.docked then return pre .. "here, leaves in " .. tilde(st) .. clock(st.leaves) end
  return pre .. "in " .. tilde(st) .. clock(st.left)
end

-- the hover's lines for one ride of a dock: { text, colour }
function BT:Explain(st, t)
  local soft = Skin.colors.qpTipDim
  local out = {}
  if st.state == "learning" then
    local why = st.why == "restart" and "the server restarted and it has not been timed since."
      or st.why == "old" and "its last time is over a week old."
      or "it has not been timed on this server yet."
    out[1] = { self.LEARNING .. ": " .. why, Skin.colors.text }
    out[2] = { self:Sharing() and "Ride it once and it is timed. A ride by a guild or group member with Panoply Suite times it for you too."
      or "Ride it once and it is timed.", soft }
    return out
  end
  if st.state ~= "count" then
    out[1] = { self.UNKNOWN .. ": no time is known for this one yet.", Skin.colors.text }
    return out
  end
  local ti = tilde(st)
  if st.docked then
    out[#out + 1] = { ("At this dock now: leaves in %s%s."):format(ti, clock(st.leaves)), Skin.colors.qpTipReady }
    out[#out + 1] = { ("The next one arrives in %s%s."):format(ti, clock(st.left)), Skin.colors.text }
  else
    out[#out + 1] = { ("Next arrival here in %s%s."):format(ti, clock(st.left)), Skin.colors.qpTipReady }
    out[#out + 1] = { ("It leaves again in %s%s."):format(ti, clock(st.leaves)), Skin.colors.text }
  end
  out[#out + 1] = { ("It comes round every %s."):format(clock(st.period)), soft }
  out[#out + 1] = { ("%s, last confirmed %s."):format(st.src == "ride" and "Timed from your own ride" or "Timed from a guild or group member's ride",
    BT.Ago(st.age)), soft }
  if st.approx then out[#out + 1] = { "~: not confirmed for over two days, so it may be off. A ride confirms it.", soft } end
  if st.loose then out[#out + 1] = { "The time between boats is an estimate for this one, so it may drift.", soft } end
  return out
end

-------------------------------------------------------------------------------
-- The world map: a line under a dock's words (Icons.lua I:StylePin calls Decorate) and lines in its hover (I:Describe calls TipLines)
-------------------------------------------------------------------------------
-- the countdown a badge shows: its own, or for a badge that stands for several rides the one that comes first (and which it is)
function BT:PinState(pin, now)
  if not (pin and self:On()) then return nil end
  now = now or self:Now()
  local members = pin.members or { pin }
  local best, bestWho, waiting
  for _, m in ipairs(members) do
    local t = m.tid and self:Transport(m.tid)
    local st = t and self:State(t, m.stop, now)
    if st then
      if st.state == "count" then
        local key = st.docked and -1 or st.left
        if not best or key < best.key then best, bestWho = { st = st, key = key }, m end
      elseif not waiting then
        waiting = { st = st, m = m }
      end
    end
  end
  local many = #members > 1
  if best then
    local who = many and ((bestWho.dests and bestWho.dests[1] and bestWho.dests[1].name) or kindLabel(bestWho.kind)) or nil
    return best.st, who
  end
  if waiting then return waiting.st, nil end
  return nil
end

function BT:TipLines(pin, lines)
  if not self:On() then return end
  local t = pin and pin.tid and self:Transport(pin.tid)
  local st = t and self:State(t, pin.stop)
  if not st then return end
  for _, l in ipairs(self:Explain(st, t)) do lines[#lines + 1] = l end
end

local function fontAt(fs, pt, color)
  pt = max(7, floor(pt * 2 + 0.5) / 2)
  if fs.panoplyPt ~= pt then fs.panoplyPt = pt Skin.Font(fs, pt, color) end
  if color and fs.SetTextColor then fs:SetTextColor(color[1], color[2], color[3], 1) end
end
local function textW(fs, str)
  fs:SetText(str)
  return math.ceil(Skin.TextWidth(fs) * 1.04) + 3
end

-- the widest the countdown can be in its state, so the words beside the badge keep one size while the seconds count
local function widest(line, st, who)
  return textW(line, (BT:Words(st, who):gsub("%d", "8")))
end
-- which form of the words a countdown is in: not measured, at the dock, counting (the badge is drawn again when it changes)
local function form(st) return st.state ~= "count" and st.state or (st.docked and "docked" or "count") end

-- After I:StylePin has drawn a dock's words: the countdown (or the waiting words) follows them on the same line, a little smaller and in
-- its own colour, and the chip grows to the right to hold it (its height stays, so it covers no more of the marks above and below).
-- Nothing for a mark that is not a dock with a countdown, or with the switch off. A continent map, with every dock of it at once, shows
-- only the countdowns that run; "not measured yet" is on the zone maps and in every dock's hover.
function BT:Decorate(p, pin, o)
  local tag = p.tag
  if not tag then return end
  local st, who
  if p.hasWords and pin and BT.KINDS[pin.kind] then st, who = self:PinState(pin) end
  if st and st.state ~= "count" and o and o.cont then st = nil end
  if not st then
    if tag.time then tag.time:Hide() end
    if tag.timed then
      tag.text:ClearAllPoints(); tag.text:SetPoint("CENTER", tag, "CENTER", 0, 0)
      tag.timed = nil
    end
    p.timer = nil
    return
  end
  local kk = (o and o.kk) or 1
  local line = tag.time
  if not line then
    line = Skin.Text(tag, self.TAG_PT, Skin.colors.qpTipDim)
    if line.SetWordWrap then line:SetWordWrap(false) end
    tag.time = line
  end
  fontAt(line, self.TAG_PT * kk, st.state == "count" and Skin.colors.qpTipReady or Skin.colors.qpTipDim)
  local w0 = tag:GetWidth() or 0
  local side = floor(5 * kk + 0.5)                                  -- the air I:StylePin leaves at each end of the words
  local gap = floor(4 * kk + 0.5)
  local nameW = max(0, w0 - side * 2)
  local lw = widest(line, st, who)
  line:SetText(self:Words(st, who))
  tag:SetWidth(side + nameW + gap + lw + side)
  tag.text:ClearAllPoints(); tag.text:SetPoint("LEFT", tag, "LEFT", side, 0)
  line:ClearAllPoints(); line:SetPoint("LEFT", tag, "LEFT", side + nameW + gap, 0)
  line:Show()
  tag.timed = true
  p.timer = { state = form(st), who = who }
end

-- every second while the map is open: the seconds on the badges, and the hover of the badge under the mouse
function BT:UpdateMap()
  local I = M.Icons
  if not I then return end
  local now = self:Now()
  for _, p in ipairs(I.pins or {}) do
    if p.inUse and p.timer then
      local st, who = self:PinState(p.pin, now)
      if not st or form(st) ~= p.timer.state then I:Refresh("boattimer") return end   -- (a continent's unmeasured docks have no p.timer)
      p.tag.time:SetText(self:Words(st, who))
    end
  end
  local GT = _G.GameTooltip
  local owner = GT and GT.GetOwner and GT:GetOwner()
  if owner and owner.hover and owner.inUse and owner.pin and BT.KINDS[owner.pin.kind] and GT.IsShown and GT:IsShown() then I:ShowTip(owner) end
  -- the boats on their way move on
  if (I.shown or 0) > 0 and I.layer then self:DrawBoats(I.layer, C.WorldMapID(), I.canvasW, I.canvasH, now) else self:DrawBoats(nil) end
end

local function dist(ax, ay, bx, by) local dx, dy = ax - bx, ay - by return sqrt(dx * dx + dy * dy) end

-------------------------------------------------------------------------------
-- The minimap: near a dock, a small label at the dock's own spot on the minimap with its countdown. The time only: the label's hover, and
-- the dock on the world map, say which boat it is. The label sits inside the minimap's circle, so it covers nothing around the minimap.
-------------------------------------------------------------------------------
-- the docks near (cont, wx, wy) that have a countdown and are shown on the map: { t, si, d, who } nearest first
function BT:Near(cont, wx, wy)
  local RD = routeData()
  local out = {}
  if not (RD and RD.transports and cont) then return out end
  local db = Panoply.db or {}
  local I = M.Icons
  local fac = Panoply.Route and Panoply.Route.Faction and Panoply.Route:Faction() or "A"
  for _, t in ipairs(RD.transports) do
    local key = I and I.SETTING[t[3]]
    if BT.KINDS[t[3]] and key and db[key] and (t[4] == "N" or t[4] == fac) then
      local stops = t[6] or {}
      for si, e in ipairs(stops) do
        if e[2] == cont then
          local d = dist(e[3], e[4], wx, wy)
          if d <= self.NEAR_YD and #stops >= 2 then
            local nxt = stops[si % #stops + 1]
            out[#out + 1] = { t = t, si = si, d = d, who = kindLabel(t[3]) .. " to " .. plain(nxt[1]) }
          end
        end
      end
    end
  end
  table.sort(out, function(a, b) if abs(a.d - b.d) > 0.01 then return a.d < b.d end return a.t[1] < b.t[1] end)
  for i = #out, self.MM_MAX + 1, -1 do out[i] = nil end
  return out
end

-- the minimap's few words: the time to the next arrival, how long until it leaves while it is here, or that it is being learned
function BT:Short(st)
  if st.state == "learning" then return self.LEARNING end
  if st.state ~= "count" then return "Not measured" end
  if st.docked then return "Leaves " .. tilde(st) .. clock(st.leaves) end
  return "in " .. tilde(st) .. clock(st.left)
end

function BT:NewLabel(mm)
  local f = CreateFrame("Frame", nil, mm)
  f.fill, f.line = Skin.Box(f, "S", { fill = Skin.colors.trailInk, fillA = 0.9, line = Skin.colors.hairline })
  f.dot = f:CreateTexture(nil, "ARTWORK")
  f.dot:SetTexture(Skin.TEX.CircleMask)
  f.text = Skin.Text(f, self.MM_PT, Skin.colors.text)
  if f.text.SetWordWrap then f.text:SetWordWrap(false) end
  f:EnableMouse(true)              -- for its hover; it takes no clicks of its own
  f:SetScript("OnEnter", function(s) s.hover = true BT:LabelTip(s) end)
  f:SetScript("OnLeave", function(s) s.hover = nil if _G.GameTooltip then GameTooltip:Hide() end end)
  f:Hide()
  return f
end

function BT:LabelTip(f)
  local GT = _G.GameTooltip
  local n = f.near
  if not (GT and n) then return end
  local st = self:State(n.t, n.si)
  if not st then return end
  GT:SetOwner(f, "ANCHOR_LEFT")
  GT:SetText(n.who, 0.95, 0.84, 0.55, 1, true)
  for _, l in ipairs(self:Explain(st, n.t)) do if GT.AddLine then GT:AddLine(l[1], l[2][1], l[2][2], l[2][3], true) end end
  GT:Show()
end

-- place and word the labels; words: also change their words (once a second), else only move them (as the player walks or turns)
function BT:UpdateMinimap(words)
  local mm = _G.Minimap
  self.mmLabels = self.mmLabels or {}
  local used = 0
  if self:On() and mm and mm.IsShown and mm:IsShown() then
    local cont, wx, wy = self:WorldPos()
    local near = cont and self:Near(cont, wx, wy) or {}
    if #near > 0 then
      local radius = C.MinimapRadius()
      local half = (mm:GetWidth() or 140) / 2
      local face = C.MinimapRotates() and (C.Facing() or 0) or 0
      local cf, sf = math.cos(face), math.sin(face)
      local now = self:Now()
      local taken = {}
      for _, n in ipairs(near) do
        local e = n.t[6][n.si]
        local east, north = wy - e[4], e[3] - wx                 -- world y runs west
        local sx, sy = east * cf + north * sf, -east * sf + north * cf
        if sqrt(sx * sx + sy * sy) <= radius then
          used = used + 1
          local f = self.mmLabels[used]
          if not f then f = self:NewLabel(mm) self.mmLabels[used] = f end
          local st = self:State(n.t, n.si, now)
          if words or f.near == nil or f.near.t ~= n.t or f.near.si ~= n.si then
            local k = M.Icons and M.Icons.KINDS[n.t[3]]
            local c = Skin.colors[k and k.ring or "trailShip"] or Skin.colors.text
            f.dot:SetVertexColor(c[1], c[2], c[3], 1)
            fontAt(f.text, self.MM_PT, st.state == "count" and Skin.colors.text or Skin.colors.qpTipDim)
            local tw = textW(f.text, (self:Short(st):gsub("%d", "8")))
            f.text:SetText(self:Short(st))
            local h = floor(self.MM_PT * 1.6 + 0.5)
            f.dot:SetSize(6, 6)
            f.dot:ClearAllPoints(); f.dot:SetPoint("LEFT", f, "LEFT", 5, 0)
            f.text:ClearAllPoints(); f.text:SetPoint("LEFT", f, "LEFT", 14, 0)
            f:SetSize(tw + 19, h)
          end
          f.near = n
          -- at the dock's spot; over the player's arrow it moves up, off the arrow; inside the circle; never on another label
          local w, h = f:GetWidth(), f:GetHeight()
          local ox, oy = sx / radius * (half - 6), sy / radius * (half - 6)
          if sqrt(ox * ox + oy * oy) < 12 then oy = oy + 14 end
          local room = half - max(w, h) / 2 - 2
          local r = sqrt(ox * ox + oy * oy)
          if r > room and r > 0 then ox, oy = ox * room / r, oy * room / r end
          for _ = 1, 3 do
            local hit = false
            for _, q in ipairs(taken) do
              if abs(q.x - ox) < (q.w + w) / 2 + 2 and abs(q.y - oy) < (q.h + h) / 2 + 2 then hit = true oy = q.y - (q.h + h) / 2 - 2 end
            end
            if not hit then break end
          end
          taken[#taken + 1] = { x = ox, y = oy, w = w, h = h }
          f:ClearAllPoints()
          f:SetPoint("CENTER", mm, "CENTER", ox, oy)
          if f.SetFrameLevel and mm.GetFrameLevel then f:SetFrameLevel((mm:GetFrameLevel() or 1) + 5) end
          f:Show()
          if f.hover and words then self:LabelTip(f) end
        end
      end
    end
  end
  for i = used + 1, #self.mmLabels do local f = self.mmLabels[i] f:Hide() f.near = nil end
  self.mmShown = used
  self:MinimapBoats()
  return used
end

-------------------------------------------------------------------------------
-- The once-a-second beat
-------------------------------------------------------------------------------
function BT:Tick()
  local now = self:Now()
  self:Watch(now)
  self:Beat(now)
  self:UpdateMap()
  self:UpdateMinimap(true)
  self:CheckWarning(now)
end

do
  local d = CreateFrame("Frame", nil, _G.UIParent)
  d.elapsed, d.moved = 0, 0
  d:SetScript("OnUpdate", function(frame, dt)
    frame.elapsed, frame.moved = frame.elapsed + (dt or 0), frame.moved + (dt or 0)
    if frame.elapsed >= BT.TICK then
      frame.elapsed, frame.moved = 0, 0
      BT:Tick()
    elseif frame.moved >= BT.MM_MOVE and ((BT.mmShown or 0) > 0 or (BT.mmBoatsShown or 0) > 0) then
      frame.moved = 0
      BT:UpdateMinimap(false)
    end
  end)
  BT.driver = d
end

-- the switch: everything follows at once (Map.lua's own hook redraws the map)
do
  local before = Panoply.optionHooks and Panoply.optionHooks.mapBoatTimer
  if Panoply.optionHooks then
    Panoply.optionHooks.mapBoatTimer = function(...)
      if before then before(...) end
      BT:UpdateMap()
      BT:UpdateMinimap(true)
    end
  end
end

-------------------------------------------------------------------------------
-- This server, and what is saved. PanoplySuiteBoatTimerDB:
--   .times[clock][route id] = { zero = s, at = s, src = "ride" | "shared" }   the route's time on this server: `zero` is a server
--        time at which the boat was at second 0 of its loop (the path's first point), `at` when that was last seen to hold
--   .restart[clock] = { at = s, why = "warning" | "shared", prev = { at, why } | nil }   the newest server restart known
--   .adopted[clock] = true        0.9.9.8's .anchors of this server were turned into .times
--   .anchors, .readings (0.9.9.8), .realms (0.9.9.7) and .dev (the developer command's) are left as they are
-------------------------------------------------------------------------------
-- The key the times of this server are kept under: the game and the server number of the player's GUID ("Player-6925-002A07DB" ->
-- "forever:6925"), else the realm's name (WoW Forever names none: GetRealmName() is ""). nil when neither is known. Also the realm.
function BT:ClockKey()
  local g = _G.UnitGUID and R(UnitGUID("player"))
  local sid = type(g) == "string" and g:match("^Player%-(%d+)%-") or nil
  local realm = _G.GetRealmName and R(GetRealmName()) or ""
  if type(realm) ~= "string" then realm = "" end
  local id = sid or (realm ~= "" and realm) or nil
  if not id then return nil, realm end
  return C.Flavor() .. ":" .. id, realm
end

function BT:DB()
  local db = _G.PanoplySuiteBoatTimerDB
  if type(db) ~= "table" then db = { version = 1 } _G.PanoplySuiteBoatTimerDB = db end
  return db
end

-- the newest restart of this server we know of: { at = s, why, prev }, or nil. One still to come (a shutdown counting down) drops
-- nothing until its moment.
function BT:RestartMark(clock)
  local db = _G.PanoplySuiteBoatTimerDB
  local r = clock and type(db) == "table" and type(db.restart) == "table" and db.restart[clock]
  return type(r) == "table" and tonumber(r.at) and r or nil
end

-- The server restarts (restarted) at server time `at`. A shutdown still counting down is the same shutdown said again: its moment
-- is set anew. One that has happened only ever moves later. Returns true when the mark changed.
function BT:NoteRestart(clock, at, why, now)
  if not (clock and tonumber(at)) then return false end
  now = now or self:Now()
  local cur = self:RestartMark(clock)
  local prev = cur
  if cur and cur.at > now then
    if abs(cur.at - at) <= 5 then return false end
    prev = cur.prev
  elseif cur and at <= cur.at then
    return false
  end
  local db = self:DB()
  if type(db.restart) ~= "table" then db.restart = {} end
  db.restart[clock] = { at = at, why = why, prev = type(prev) == "table" and tonumber(prev.at) and { at = prev.at, why = prev.why } or nil }
  return true
end

-- A shutdown that was called off: a restart that has not come yet is taken back. `at` names the one meant (as another player's
-- game tells it): a calling off of some other moment changes nothing. Returns the moment taken back, or false.
function BT:CancelRestart(clock, now, at)
  local cur = self:RestartMark(clock)
  if not (cur and cur.at > (now or self:Now())) then return false end
  if at and abs(cur.at - at) > 5 then return false end
  _G.PanoplySuiteBoatTimerDB.restart[clock] = cur.prev
  return cur.at
end

-- 0.9.9.8 kept a ride as .anchors[clock][route id] = { fit, at, stop }. Its arrival (when, at which stop) was really seen, so it is
-- turned into a time, once; its fit was counted on the old timetable and is not used.
function BT:Adopt(clock)
  local db = _G.PanoplySuiteBoatTimerDB
  if type(db) ~= "table" or type(db.anchors) ~= "table" or type(db.anchors[clock]) ~= "table" then return end
  if type(db.adopted) == "table" and db.adopted[clock] then return end
  if not routeData() then return end
  if type(db.adopted) ~= "table" then db.adopted = {} end
  db.adopted[clock] = true
  for id, a in pairs(db.anchors[clock]) do
    local t = type(id) == "number" and self:Transport(id)
    local sc = t and BT.KINDS[t[3]] and self:RawSchedule(t)
    local stop = sc and type(a) == "table" and sc.stops[tonumber(a.stop) or 0]
    if stop and tonumber(a.at) then
      if type(db.times) ~= "table" then db.times = {} end
      if type(db.times[clock]) ~= "table" then db.times[clock] = {} end
      if db.times[clock][id] == nil then db.times[clock][id] = { zero = a.at - stop.at, at = a.at, src = "ride" } end
    end
  end
end

-- The time of route id on this server that counts at `now`: the saved table itself ({ zero, at, src }), or nil and why
-- ("restart": older than the last restart; "old": over a week old; nil: there is none).
function BT:TimeFor(id, now)
  local clock = self:ClockKey()
  local db = _G.PanoplySuiteBoatTimerDB
  if not (clock and type(db) == "table") then return nil end
  self:Adopt(clock)
  local e = type(db.times) == "table" and type(db.times[clock]) == "table" and db.times[clock][id]
  if type(e) ~= "table" or not (tonumber(e.zero) and tonumber(e.at)) then return nil end
  now = now or self:Now()
  if e.at > now + self.SLACK_S then return nil end
  local rs = self:RestartMark(clock)
  if rs and now >= rs.at and e.at < rs.at then return nil, "restart" end
  if now - e.at > self.KEEP_S then return nil, "old" end
  return e
end

function BT:Store(clock, id, zero, at, src)
  local db = self:DB()
  if type(db.times) ~= "table" then db.times = {} end
  if type(db.times[clock]) ~= "table" then db.times[clock] = {} end
  db.times[clock][id] = { zero = zero, at = at, src = src }
  self.held[id] = nil
  return db.times[clock][id]
end

-- An own observation of transport t at stop si at server time `at`: what = "arrive" (it came to a stand there) or "leave" (it
-- moved off from there). It times the route for this server, replacing whatever was there, and is shared. Returns what was seen, or nil.
function BT:Observe(t, si, what, at)
  local clock = self:ClockKey()
  local sc = t and self:RawSchedule(t)
  local stop = sc and sc.stops[si]
  if not (clock and stop and tonumber(at)) then return nil end
  local zero = at - stop.at - (what == "leave" and (tonumber(stop.wait) or 0) or 0)
  self:Store(clock, t[1], zero, at, "ride")
  self.lastSeen = { id = t[1], stop = si, what = what, at = at, zero = zero }
  self:Share(t[1])
  return self.lastSeen
end

-------------------------------------------------------------------------------
-- The player's own ride. One place a second; riding = moving fast along one route's own path; an arrival = standing still at
-- one of that route's docks after riding. Nothing is shown for it: it only measures (above).
-------------------------------------------------------------------------------
local function segDist(px, py, ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay
  local L = dx * dx + dy * dy
  local f = L > 0 and max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / L)) or 0
  local x, y = ax + dx * f - px, ay + dy * f - py
  return sqrt(x * x + y * y)
end

-- how far (cont, x, y) is from transport t's path (math.huge on another continent)
function BT:PathDist(t, cont, x, y)
  local path = self:Path(t)
  local best = math.huge
  if not path then return best end
  local n = #path
  for i = 1, n do
    local a, b = path[i], path[i % n + 1]
    if a[2] == cont and b[2] == cont then
      local d = segDist(x, y, a[3], a[4], b[3], b[4])
      if d < best then best = d end
    elseif a[2] == cont then
      local d = sqrt((x - a[3]) ^ 2 + (y - a[4]) ^ 2)
      if d < best then best = d end
    end
  end
  return best
end

-- the route the last RIDE_SAMPLES places ride along, or nil
function BT:RidingOn(tr)
  local n = #tr
  if n < self.RIDE_SAMPLES then return nil end
  local first, last = tr[n - self.RIDE_SAMPLES + 1], tr[n]
  local run = 0
  for i = n - self.RIDE_SAMPLES + 2, n do
    local a, b = tr[i - 1], tr[i]
    if a.c ~= b.c or b.t - a.t > 2 then return nil end
    run = run + dist(a.x, a.y, b.x, b.y)
  end
  local span = last.t - first.t
  if span <= 0 then return nil end
  local v = run / span
  if v < self.RIDE_SPEED or v > self.RIDE_FAST then return nil end
  local RD = routeData()
  local best, bestD
  for _, t in ipairs(RD and RD.transports or {}) do
    if BT.KINDS[t[3]] then
      local worst = 0
      for i = n - self.RIDE_SAMPLES + 1, n do
        local d = self:PathDist(t, tr[i].c, tr[i].x, tr[i].y)
        if d > worst then worst = d end
        if worst > self.PATH_NEAR then break end
      end
      if worst <= self.PATH_NEAR and (not bestD or worst < bestD) then best, bestD = t, worst end
    end
  end
  return best and { id = best[1] } or nil
end

-- how fast the player moves themself (yd/s; 0 standing on a moving boat), or nil when the game does not say
local function ownSpeed()
  local f = _G.GetUnitSpeed
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, "player")
  v = ok and R(v) or nil
  return type(v) == "number" and v or nil
end

-- The ride has just been recognised: did it start at one of the route's docks? Back through the last places: every step since must
-- be the boat's alone (the player not moving themself: walking about the deck, or a game that does not say, is no clean start),
-- down to the last place the player stood at before it moved, when that place is within DOCK_YD of a dock. The boat moved off then.
function BT:Departure(tr, id)
  local t = self:Transport(id)
  if not t then return nil end
  for i = #tr - 1, 2, -1 do
    local a, b, c = tr[i - 1], tr[i], tr[i + 1]
    if a.c ~= b.c or b.c ~= c.c or c.t - b.t > 2 or b.t - a.t > 2 then return nil end      -- a gap: not one ride from a dock
    if c.own ~= 0 or b.own ~= 0 then return nil end                                         -- the player moved themself (or unknown)
    if dist(b.x, b.y, c.x, c.y) / max(1, c.t - b.t) < self.CARRY then return nil end       -- the boat stood again after this
    if dist(a.x, a.y, b.x, b.y) / max(1, b.t - a.t) < self.CARRY then
      for si, e in ipairs(t[6] or {}) do
        if e[2] == b.c and dist(e[3], e[4], b.x, b.y) <= self.DOCK_YD then return self:Observe(t, si, "leave", b.t) end
      end
      return nil
    end
  end
  return nil
end

function BT:Watch(now)
  local tr = self.track or {}
  self.track = tr
  local cont, wx, wy = self:WorldPos()
  local taxi = _G.UnitOnTaxi and R(UnitOnTaxi("player")) == true
  if not cont or taxi then
    for i = #tr, 1, -1 do tr[i] = nil end
    self.ride = nil
    return
  end
  local last = tr[#tr]
  if last and last.t >= now then return end
  if last and last.c ~= cont then for i = #tr, 1, -1 do tr[i] = nil end end   -- the boat was moved to the other continent: the ride goes on
  tr[#tr + 1] = { t = now, c = cont, x = wx, y = wy, own = ownSpeed() }
  while #tr > self.TRACK do table.remove(tr, 1) end
  if not self.ride then
    self.ride = self:RidingOn(tr)
    if self.ride then
      self.ride.since = now
      self:Departure(tr, self.ride.id)
    end
    return
  end
  local t = self:Transport(self.ride.id)
  local n = #tr
  if not t then self.ride = nil return end
  if n >= 3 then
    local a, b, c = tr[n - 2], tr[n - 1], tr[n]
    local still = a.c == c.c and dist(a.x, a.y, b.x, b.y) / max(1, b.t - a.t) < self.STILL and dist(b.x, b.y, c.x, c.y) / max(1, c.t - b.t) < self.STILL
    if still then
      for si, e in ipairs(t[6] or {}) do
        if e[2] == c.c and dist(e[3], e[4], c.x, c.y) <= self.DOCK_YD then
          self.ride = nil
          self:Observe(t, si, "arrive", a.t)
          -- the ride is over: its places are forgotten, so that stepping off the boat is not taken for the start of another ride
          for i = #tr - 1, 1, -1 do table.remove(tr, i) end
          return
        end
      end
    end
  end
  -- off the route's path for a while (walked off, a loading screen): no ride
  if self:PathDist(t, cont, wx, wy) > self.PATH_NEAR * 2 then self.ride = nil end
end

-------------------------------------------------------------------------------
-- Sharing, in the game only: silent add-on messages to the guild and the group (never chat, never a whisper; nothing goes outside
-- the game or through Panoply Hub). With "Share boat times" off nothing is sent and nothing is taken in.
--   "S;<clock>;<route>:<seen s>:<ms into the loop then>,..."   times
--   "Q;<clock>"                                                 asks the receivers for theirs
--   "R;<clock>;<s>"                                             the server restarts at s (a shutdown warning)
--   "R;<clock>;C<s>"                                            the restart at s was called off
-- <clock> is the sender's server (BT:ClockKey): another server's boats run on another clock, and its messages are dropped. A message
-- says nothing about the player; the game itself tells a receiver which character sent it, as with every add-on message.
-- Taking a time in (the rules are DockWatch's): one that matches ours confirms it; with none of our own it is used; one that does not
-- match a time of ours confirmed in the last hours waits for a second sender who agrees; one that does not match an older time of
-- ours takes over; one older than a restart is dropped.
-------------------------------------------------------------------------------
BT.held = {}           -- [route id] = { zero, at, from }: a shared time waiting for a second sender (this session only; no name is saved)
BT.heard = {}          -- [channel][route id] = the newest `at` heard there since the last request
BT.sentAt = {}         -- [message] = when we sent it (our own echo is not taken in)
BT.lastReply, BT.lastAsk, BT.pendingReply, BT.retry = {}, {}, {}, {}

function BT:Sharing()
  local db = Panoply.db
  return self:On() and db.mapBoatShare ~= false
end

-- a profile must never switch what is shared with other players on or off (as "Share with my party", Engine/PanoplyGuideParty.lua)
if Panoply.Profiles and type(Panoply.Profiles.NOT_COVERED) == "table" then
  Panoply.Profiles.NOT_COVERED.mapBoatShare = "what you share with other players is the account's own choice; a profile must never switch it on"
end

-- May we send on this channel? With "Share with my party" off (partyShare; its own words are "Off: nothing is sent") nothing goes
-- to the party or the raid: the guild only. (What a party member sends is still taken in.)
-- Nor in a battleground or an arena: the group there holds players of other servers.
function BT:Allowed(channel)
  if channel == "GUILD" then return true end
  if not (channel == "PARTY" or channel == "RAID") or (Panoply.db or {}).partyShare == false then return false end
  local inside, kind = false, nil
  if _G.IsInInstance then inside, kind = IsInInstance() end
  return not (inside and (kind == "pvp" or kind == "arena"))
end

-- where a message goes: the guild, and the party or raid
function BT:Channels()
  local out = {}
  if _G.IsInGuild and IsInGuild() then out[#out + 1] = "GUILD" end
  local g = C.GroupChannel()
  if g and self:Allowed(g) then out[#out + 1] = g end
  return out
end

function BT:Post(text, channel)
  if self.prefixOn == nil then self.prefixOn = C.RegisterPrefix(self.PREFIX) and true or false end
  local ok, why = C.Send(self.PREFIX, text, channel)
  local now = self:Now()
  for k, at in pairs(self.sentAt) do if now - at > self.ECHO_S then self.sentAt[k] = nil end end
  if ok then self.sentAt[text] = now end
  return ok, why
end

-- one time as it is sent: "<route>:<seen s>:<ms into the loop then>"
function BT:Encode(id, e, sc)
  return ("%d:%d:%d"):format(id, floor(e.at), floor(((e.at - e.zero) * 1000) % sc.period))
end

-- Sends our times to a channel: every route's (only = nil) or one route's; confirmed in the last two days and not older than a
-- restart. skipHeard: not the ones heard there, as new or newer, since the last request. Returns how many were sent.
function BT:SendTimes(channel, only, skipHeard)
  if not (self:Sharing() and self:Allowed(channel)) then return 0 end
  local clock = self:ClockKey()
  local RD = routeData()
  if not (clock and RD and RD.transports) then return 0 end
  local now = self:Now()
  local head = "S;" .. clock .. ";"
  local parts, len, sent = {}, #head, 0
  local function flush()
    if #parts == 0 then return end
    if self:Post(head .. table.concat(parts, ","), channel) then
      sent = sent + #parts
    else
      self.retry[channel] = { at = now, n = self.retrying or 0 }
    end
    parts, len = {}, #head
  end
  for _, t in ipairs(RD.transports) do
    if BT.KINDS[t[3]] and (not only or only == t[1]) then
      local e = self:TimeFor(t[1], now)
      local sc = e and self:RawSchedule(t)
      local h = skipHeard and self.heard[channel] and self.heard[channel][t[1]]
      if sc and now - e.at <= self.FRESH_S and not (h and h >= e.at) then
        local part = self:Encode(t[1], e, sc)
        if len + #part + 1 > self.MSG_MAX then flush() end
        parts[#parts + 1] = part
        len = len + #part + 1
      end
    end
  end
  flush()
  return sent
end

-- an own fresh observation of one route goes out at once
function BT:Share(id)
  local n = 0
  for _, ch in ipairs(self:Channels()) do n = n + self:SendTimes(ch, id, false) end
  return n
end

function BT:Ask(channel)
  if not (self:Sharing() and self:Allowed(channel)) then return false end
  local clock, now = self:ClockKey(), self:Now()
  if not clock or (self.lastAsk[channel] and now - self.lastAsk[channel] < self.ASK_EVERY) then return false end
  self.lastAsk[channel] = now
  self.heard[channel] = {}
  return (self:Post("Q;" .. clock, channel)) and true or false
end

function BT:TellRestart(clock, at, off)
  if not self:Sharing() then return end
  for _, ch in ipairs(self:Channels()) do self:Post(("R;%s;%s%d"):format(clock, off and "C" or "", at), ch) end
end

-- A time from another player: route id seen at server time `at`, `pos` ms into its loop then. Returns true when it is used.
function BT:TakeShared(clock, id, at, pos, sender, channel, now)
  local t = id and self:Transport(id)
  local sc = t and BT.KINDS[t[3]] and self:RawSchedule(t)
  if not (sc and at and pos and pos >= 0 and pos < sc.period) then return false end
  if at > now + self.SLACK_S or now - at > self.FRESH_S then return false end
  if at > now then at = now end
  local rs = self:RestartMark(clock)
  if rs and now >= rs.at and at < rs.at then return false end
  self.heard[channel] = self.heard[channel] or {}
  if (self.heard[channel][id] or 0) < at then self.heard[channel][id] = at end
  local P = sc.period / 1000
  local zero = at - pos / 1000
  local e = self:TimeFor(id, now)
  if not e then self:Store(clock, id, zero, at, "shared") return true end
  if apart(P, zero, e.zero) <= self.AGREE_S then
    if at > e.at then                                 -- confirmed again (an own ride's own measure of the moment is kept)
      e.at = at
      if e.src ~= "ride" then e.zero = zero end
    end
    self.held[id] = nil
    return true
  end
  if at <= e.at then return false end                 -- an older one that does not match: dropped
  if now - e.at > self.RECENT_S then                  -- ours is hours old: the newer one takes over
    self:Store(clock, id, zero, at, "shared")
    return true
  end
  local h = self.held[id]
  if h and h.from ~= sender and apart(P, zero, h.zero) <= self.AGREE_S then
    self:Store(clock, id, zero, max(at, h.at), "shared")   -- a second sender agrees with the one held aside
    return true
  end
  self.held[id] = { zero = zero, at = at, from = sender }
  return false
end

-- a request came in: answer after a random while with what nobody else answered meanwhile, and the newest restart we know of
function BT:Answer(channel, now)
  if not self:Allowed(channel) then return false end
  if self.pendingReply[channel] or (self.lastReply[channel] and now - self.lastReply[channel] < self.REPLY_EVERY) then return false end
  self.pendingReply[channel] = true
  self.heard[channel] = {}
  C.After(self.REPLY_MIN + math.random() * (self.REPLY_MAX - self.REPLY_MIN), function()
    BT.pendingReply[channel] = nil
    if not (BT:Sharing() and BT:Allowed(channel)) then return end
    local at = BT:Now()
    BT.lastReply[channel] = at
    BT:SendTimes(channel, nil, true)
    local clock = BT:ClockKey()
    local rs = clock and BT:RestartMark(clock)
    if rs and at - rs.at <= BT.KEEP_S then BT:Post(("R;%s;%d"):format(clock, rs.at), channel) end
  end)
  return true
end

-- an add-on message (CHAT_MSG_ADDON: prefix, text, channel, sender). Returns true when it changed or started something.
function BT:Receive(prefix, text, channel, sender)
  if R(prefix) ~= self.PREFIX or not self:Sharing() then return false end
  text, channel, sender = R(text), R(channel), R(sender)
  if type(text) ~= "string" or #text > 255 or not (channel == "GUILD" or channel == "PARTY" or channel == "RAID") then return false end
  local now = self:Now()
  local mine = self.sentAt[text]
  if mine and now - mine <= self.ECHO_S then return false end             -- our own message coming back
  local kind, clock, body = text:match("^(%u);([%w:%-]+);?(.*)$")
  local my = self:ClockKey()
  if not (kind and my and clock == my) then return false end
  if kind == "Q" then return self:Answer(channel, now) end
  if kind == "R" then
    local off = tonumber(body:match("^C(%d+)$"))
    if off then return self:CancelRestart(my, now, off) and true or false end
    local at = tonumber(body:match("^(%d+)$"))
    if at and at <= now + self.RESTART_MAX_S and at >= now - self.KEEP_S then return self:NoteRestart(my, at, "shared", now) end
    return false
  end
  if kind ~= "S" then return false end
  local took = 0
  for idText, atText, posText in body:gmatch("(%d+):(%d+):(%d+)") do
    if self:TakeShared(my, tonumber(idText), tonumber(atText), tonumber(posText), type(sender) == "string" and sender or "?", channel, now) then took = took + 1 end
  end
  return took > 0
end

-- The game's shutdown warning in chat ("... shutdown in 15:00", "Restart in 5 min"): the restart comes that long from now. A
-- warning that says it was cancelled takes a restart still to come back. (Ported from DockWatch's DockWatch.lua, MIT, Copyright (c)
-- 2026 Wyveryx.) What WoW Forever's warning really says has not been seen yet. Returns the restart's server time, "cancelled", or nil.
function BT:SystemMessage(text)
  text = R(text)
  if type(text) ~= "string" then return nil end
  local low = text:lower()
  if not (low:find("shutdown", 1, true) or low:find("restart", 1, true) or low:find("reboot", 1, true)) then return nil end
  local clock, now = self:ClockKey(), self:Now()
  if not clock then return nil end
  if low:find("cancel", 1, true) then
    local was = self:CancelRestart(clock, now)
    if not was then return nil end
    self:TellRestart(clock, was, true)
    return "cancelled"
  end
  local secs
  local h, hm, hs = low:match("(%d+):(%d%d):(%d%d)")       -- (hours too, should a warning be written that way: our own addition)
  local m, s = low:match("(%d+):(%d%d)")
  if h then
    secs = tonumber(h) * 3600 + tonumber(hm) * 60 + tonumber(hs)
  elseif m then
    secs = tonumber(m) * 60 + tonumber(s)
  else
    local mn, sc = low:match("(%d+)%s*min"), low:match("(%d+)%s*sec")
    if mn or sc then secs = (tonumber(mn) or 0) * 60 + (tonumber(sc) or 0) end
  end
  if not (secs and secs >= 0 and secs <= self.RESTART_MAX_S) then return nil end
  if self:NoteRestart(clock, now + secs, "warning", now) then self:TellRestart(clock, now + secs) end
  return now + secs
end

-- joined a group: ask it for its times, and give it ours a little later (what it answered meanwhile is not sent again)
function BT:GroupChanged()
  local g = C.GroupChannel()
  local was = self.inGroup
  self.inGroup = g
  if not g or was or not (self:Sharing() and self:Allowed(g)) then return end
  self:Ask(g)
  C.After(4 + math.random() * 6, function() if BT.inGroup == g then BT:SendTimes(g, nil, true) end end)
end

function BT:LoggedIn()
  self.prefixOn = C.RegisterPrefix(self.PREFIX) and true or false
  self.inGroup = C.GroupChannel()
  C.After(self.LOGIN_ASK_S, function() for _, ch in ipairs(BT:Channels()) do BT:Ask(ch) end end)
end

-- once a second: a send the game refused is tried again
function BT:Beat(now)
  local due
  for ch, r in pairs(self.retry) do if now - r.at >= self.RETRY_S then due = due or {} due[#due + 1] = { ch, r } end end
  for _, d in ipairs(due or {}) do
    self.retry[d[1]] = nil
    if d[2].n < self.RETRY_MAX then
      self.retrying = d[2].n + 1
      self:SendTimes(d[1], nil, false)
      self.retrying = nil
    end
  end
end

-- the game's events, through the add-on's own event frame (Core/Init.lua Panoply:On)
Panoply:On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender) BT:Receive(prefix, text, channel, sender) end)
Panoply:On("CHAT_MSG_SYSTEM", function(_, text) BT:SystemMessage(text) end)
Panoply:On("GROUP_ROSTER_UPDATE", function() BT:GroupChanged() end)
Panoply:On("PLAYER_LOGIN", function() BT:LoggedIn() end)

-------------------------------------------------------------------------------
-- The boats and zeppelins on their way, on the world map and the minimap, from the route's time along its own path
-------------------------------------------------------------------------------
-- where transport t is at server time `now`: cont, x, y (world yd), or nil (between continents, no path, or no real time)
function BT:BoatAt(t, now)
  local sc = self:RawSchedule(t)
  local path = sc and sc.path
  if not path then return nil end
  now = now or self:Now()
  local e = self:TimeFor(t[1], now)
  if not e then return nil end
  local T = self:LoopMs(sc, e, now) / 1000
  local P = sc.period / 1000
  local n = #path
  local i = n
  for k = 1, n do if path[k][1] > T then i = k - 1 break end end
  if i < 1 then i = n T = T + P end
  local a = path[i]
  local b, bAt = path[i + 1], path[i + 1] and path[i + 1][1]
  if not b then b, bAt = path[1], P + path[1][1] end
  local leave = a[1] + a[5]
  if T < leave then return a[2], a[3], a[4] end
  if a[2] ~= b[2] then return nil end
  if bAt - leave <= 0.001 then return b[2], b[3], b[4] end
  local f = min(1, (T - leave) / (bAt - leave))
  return a[2], a[3] + (b[3] - a[3]) * f, a[4] + (b[4] - a[4]) * f
end

-- the boats to draw: { t, cont, x, y, next = stop index, st = that stop's state } for each boat on its way (a boat in at a dock is
-- not drawn: its dock says "here, leaves in"), of a kind switched on and of the player's side
function BT:Moving(now)
  local RD = routeData()
  local out = {}
  if not (self:On() and RD and RD.transports) then return out end
  now = now or self:Now()
  local db = Panoply.db or {}
  local I = M.Icons
  local fac = Panoply.Route and Panoply.Route.Faction and Panoply.Route:Faction() or "A"
  for _, t in ipairs(RD.transports) do
    local key = I and I.SETTING[t[3]]
    if BT.KINDS[t[3]] and key and db[key] and (t[4] == "N" or t[4] == fac) then
      local cont, x, y = self:BoatAt(t, now)
      if cont then
        local docked, nxt, nst = false, nil, nil
        for si = 1, #(t[6] or {}) do
          local st = self:State(t, si, now)
          if st and st.state == "count" then
            if st.docked then docked = true end
            if not nst or st.left < nst.left then nxt, nst = si, st end
          end
        end
        if not docked and nxt then out[#out + 1] = { t = t, cont = cont, x = x, y = y, next = nxt, st = nst } end
      end
    end
  end
  return out
end

-- a moving boat's hover: what it is, where it is going and when it gets there
function BT:BoatTip(f)
  local GT = _G.GameTooltip
  local b = f.boat
  if not (GT and b) then return end
  local st = self:State(b.t, b.next)
  if not (st and st.state == "count") then return end
  GT:SetOwner(f, "ANCHOR_RIGHT")
  GT:SetText(kindLabel(b.t[3]) .. " to " .. plain(b.t[6][b.next][1]), 0.95, 0.84, 0.55, 1, true)
  local soft = Skin.colors.qpTipDim
  local function add(text, c) if GT.AddLine then GT:AddLine(text, c[1], c[2], c[3], true) end end
  add(("On its way: arrives in %s%s."):format(tilde(st), clock(st.left)), Skin.colors.qpTipReady)
  add(b.t[2] .. ".", Skin.colors.text)
  if st.approx then add("~: not confirmed for over two days, so where it is may be off.", soft) end
  GT:Show()
end

function BT:NewBoatMark(parent)
  local f = CreateFrame("Button", nil, parent)
  f.panoplyLayoutSkip = true          -- placed at a map position; it may touch other marks
  f.ring = f:CreateTexture(nil, "BACKGROUND"); f.ring:SetTexture(Skin.TEX.CircleMask); f.ring:SetAllPoints(f)
  f.disc = f:CreateTexture(nil, "BORDER"); f.disc:SetTexture(Skin.TEX.CircleMask); f.disc:SetPoint("CENTER", f, "CENTER", 0, 0)
  local c = Skin.colors.trailInk
  f.disc:SetVertexColor(c[1], c[2], c[3], 0.95)
  f.bits = {}
  for i = 1, 4 do local t = f:CreateTexture(nil, "ARTWORK") t:SetTexture(Skin.WHITE) f.bits[i] = t end
  f:EnableMouse(true)
  f:SetScript("OnEnter", function(s) s.hover = true BT:BoatTip(s) end)
  f:SetScript("OnLeave", function(s) s.hover = nil if _G.GameTooltip then GameTooltip:Hide() end end)
  f:Hide()
  return f
end

-- the mark: its kind's ring and glyph (the same as its docks'), a little smaller
function BT:StyleBoat(f, kind, size)
  f:SetSize(size, size)
  local k = M.Icons and M.Icons.KINDS[kind]
  local r = Skin.colors[k and k.ring or "trailShip"] or Skin.colors.text
  f.ring:SetVertexColor(r[1], r[2], r[3], 1)
  f.disc:SetSize(size - 3, size - 3)
  local g = M.Icons and M.Icons.GLYPHS and M.Icons.GLYPHS[k and k.glyph or "boat"] or {}
  local s = size / 16
  for i, bit in ipairs(f.bits) do
    local spec = g[i]
    if spec then
      bit:ClearAllPoints(); bit:SetPoint("CENTER", f, "CENTER", spec[1] * s, spec[2] * s); bit:SetSize(spec[3] * s, spec[4] * s)
      local lc = spec[6] == "dark" and Skin.colors.trailInk or Skin.colors.text
      bit:SetVertexColor(lc[1], lc[2], lc[3], 1)
      bit:Show()
    else
      bit:Hide()
    end
  end
  f.kind = kind
end

-- the world map (Icons.lua I:Refresh, and every second from UpdateMap); layer nil hides them
function BT:DrawBoats(layer, map, W, H, now)
  self.boatMarks = self.boatMarks or {}
  local used = 0
  local I = M.Icons
  if layer and map and I and I.OnMap then
    W, H = W or layer:GetWidth() or 1002, H or layer:GetHeight() or 668
    local o = I.lastOpts
    local size = max(8, floor(self.BOAT_PX * ((o and o.kk) or 1) + 0.5))
    for _, b in ipairs(self:Moving(now)) do
      local fx, fy = I.OnMap(map, b.cont, b.x, b.y)
      if fx then
        used = used + 1
        local f = self.boatMarks[used]
        if not f then f = self:NewBoatMark(layer) self.boatMarks[used] = f end
        if f:GetParent() ~= layer and f.SetParent then f:SetParent(layer) end
        if f.kind ~= b.t[3] or f.size ~= size then self:StyleBoat(f, b.t[3], size) f.size = size end
        f.boat = b
        f:ClearAllPoints()
        f:SetPoint("CENTER", layer, "TOPLEFT", fx * W, -fy * H)
        if f.SetFrameLevel and layer.GetFrameLevel then f:SetFrameLevel((layer:GetFrameLevel() or 1) + 6) end
        f:Show()
        if f.hover then self:BoatTip(f) end
      end
    end
  end
  for i = used + 1, #self.boatMarks do local f = self.boatMarks[i] f:Hide() f.boat = nil end
  self.boatsShown = used
  return used
end

-- the minimap: the boats within its circle, at their own spot (the same turn and scale as the countdown labels)
function BT:MinimapBoats(now)
  local mm = _G.Minimap
  self.mmBoats = self.mmBoats or {}
  local used = 0
  if self:On() and mm and mm.IsShown and mm:IsShown() then
    local cont, wx, wy = self:WorldPos()
    if cont then
      local radius = C.MinimapRadius()
      local half = (mm:GetWidth() or 140) / 2
      local face = C.MinimapRotates() and (C.Facing() or 0) or 0
      local cf, sf = math.cos(face), math.sin(face)
      for _, b in ipairs(self:Moving(now)) do
        if b.cont == cont then
          local east, north = wy - b.y, b.x - wx
          local sx, sy = east * cf + north * sf, -east * sf + north * cf
          local r = sqrt(sx * sx + sy * sy)
          if r <= radius then
            used = used + 1
            local f = self.mmBoats[used]
            if not f then f = self:NewBoatMark(mm) self.mmBoats[used] = f end
            if f.kind ~= b.t[3] then self:StyleBoat(f, b.t[3], self.MM_BOAT_PX) end
            f.boat = b
            local ox, oy = sx / radius * (half - 6), sy / radius * (half - 6)
            f:ClearAllPoints()
            f:SetPoint("CENTER", mm, "CENTER", ox, oy)
            if f.SetFrameLevel and mm.GetFrameLevel then f:SetFrameLevel((mm:GetFrameLevel() or 1) + 4) end
            f:Show()
          end
        end
      end
    end
  end
  for i = used + 1, #self.mmBoats do local f = self.mmBoats[i] f:Hide() f.boat = nil end
  self.mmBoatsShown = used
  return used
end

-------------------------------------------------------------------------------
-- The departure notice. At or near a dock (WARN_YD) while its boat is in and leaves within WARN_S: one short line at the top of
-- the screen, counting down, until it leaves. A click puts it away for that departure.
-------------------------------------------------------------------------------
function BT:WarningFrame()
  local f = self.warn
  if f then return f end
  f = CreateFrame("Button", "PanoplyBoatDeparture", _G.UIParent)
  f.fill, f.line = Skin.Box(f, "S", { fill = Skin.colors.trailInk, fillA = 0.92, line = Skin.colors.hairline })
  f.dot = f:CreateTexture(nil, "ARTWORK")
  f.dot:SetTexture(Skin.TEX.CircleMask)
  f.text = Skin.Text(f, 13, Skin.colors.text)
  if f.text.SetWordWrap then f.text:SetWordWrap(false) end
  f:SetPoint("TOP", _G.UIParent, "TOP", 0, -130)
  f:SetFrameStrata("HIGH")
  if f.RegisterForClicks then f:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  f:SetScript("OnClick", function(s) BT.warnPut = s.key s:Hide() end)
  f:Hide()
  self.warn = f
  return f
end

-- the words of the notice for one dock: "Boat to Theramore leaves in 0:25"
function BT:WarningWords(n, st)
  return ("%s leaves in %s%s"):format(n.who, tilde(st), clock(st.leaves))
end

function BT:CheckWarning(now)
  local best
  if self:On() then
    local cont, wx, wy = self:WorldPos()
    for _, n in ipairs(cont and self:Near(cont, wx, wy) or {}) do
      if n.d <= self.WARN_YD then
        local st = self:State(n.t, n.si, now)
        if st and st.state == "count" and st.docked and st.leaves <= self.WARN_S and (not best or st.leaves < best.st.leaves) then best = { n = n, st = st } end
      end
    end
  end
  local key = best and (best.n.t[1] .. ":" .. best.n.si .. ":" .. floor((now or 0) + best.st.leaves + 0.5))
  if not best or key == self.warnPut then
    if self.warn then self.warn:Hide() end
    self.warnShown = nil
    return nil
  end
  local f = self:WarningFrame()
  f.key = key
  local words = self:WarningWords(best.n, best.st)
  local k = M.Icons and M.Icons.KINDS[best.n.t[3]]
  local c = Skin.colors[k and k.ring or "trailShip"] or Skin.colors.text
  f.dot:SetVertexColor(c[1], c[2], c[3], 1)
  if f.text.panoplyPt ~= 13 then fontAt(f.text, 13, Skin.colors.text) end
  local tw = textW(f.text, (words:gsub("%d", "8")))
  f.text:SetText(words)
  local h = 28
  f.dot:SetSize(8, 8); f.dot:ClearAllPoints(); f.dot:SetPoint("LEFT", f, "LEFT", 10, 0)
  f.text:ClearAllPoints(); f.text:SetPoint("LEFT", f, "LEFT", 24, 0)
  f:SetSize(tw + 36, h)
  f:Show()
  self.warnShown = words
  return words
end

-------------------------------------------------------------------------------
-- On demand: /pboats lists every boat and zeppelin of this game with the time to the next arrival at each of its docks
-------------------------------------------------------------------------------
function BT:LookupLines(now)
  local RD = routeData()
  local out = {}
  if not (RD and RD.transports) then out[1] = "Boats and zeppelins: the route data is not loaded." return out end
  now = now or self:Now()
  out[1] = "Boats and zeppelins:"
  local tram, learning, approx
  for _, t in ipairs(RD.transports) do
    if BT.KINDS[t[3]] then
      local parts, unknown, learn, why = {}, false, false, nil
      for si, e in ipairs(t[6] or {}) do
        local st = self:State(t, si, now)
        local name = plain(e[1])
        if not st or st.state == "unknown" then
          unknown = true
        elseif st.state == "learning" then
          learn, why = true, st.why
        elseif st.docked then
          parts[#parts + 1] = ("%s: at the dock, leaves in %s%s"):format(name, tilde(st), clock(st.leaves))
          approx = approx or st.approx
        else
          parts[#parts + 1] = ("%s in %s%s"):format(name, tilde(st), clock(st.left))
          approx = approx or st.approx
        end
      end
      local what = kindLabel(t[3])
      if unknown then
        out[#out + 1] = ("%s (%s): not measured yet, no time known."):format(t[2], what)
      elseif learn then
        learning = true
        out[#out + 1] = ("%s (%s): learning, %s."):format(t[2], what, why == "restart" and "not timed since the server restarted"
          or why == "old" and "its last time is over a week old" or "not timed on this server yet")
      else
        out[#out + 1] = ("%s (%s): %s."):format(t[2], what, table.concat(parts, "; "))
      end
    elseif t[3] == "tram" then
      tram = t
    end
  end
  if tram then out[#out + 1] = tram[2] .. ": no countdown. Its cars run inside the tunnel and come every minute or so." end
  if learning then out[#out + 1] = "Learning: ride a boat or zeppelin once and it is timed." end
  if approx then out[#out + 1] = "~: not confirmed for over two days, so it may be off." end
  return out
end

-------------------------------------------------------------------------------
-- For the developer and for testing (not shown to players): time a route by hand, standing at a dock. Switched on once with
-- "/pboats dev on". "/pboats dev list" gives the ids and stop numbers. The moment the boat stops at the dock type
-- "/pboats dev arrive <id> <stop>", the moment it moves off "/pboats dev leave <id> <stop>": each counts as an own observation (it
-- times the route and is shared like a ride). Two arrivals at one dock also print the loop length they measure, beside the
-- timetable's. "/pboats dev restart" marks a server restart now (every older time is dropped). Kept in PanoplySuiteBoatTimerDB.dev.
-------------------------------------------------------------------------------
function BT:DevDB()
  local db = self:DB()
  if type(db.dev) ~= "table" then db.dev = { log = {} } end
  db.dev.log = db.dev.log or {}
  return db.dev
end

function BT:Dev(args, now)
  local say = function(s) Panoply:Print(s) end
  local dbv = _G.PanoplySuiteBoatTimerDB
  local on = type(dbv) == "table" and type(dbv.dev) == "table" and dbv.dev.on
  if args[2] == "on" or args[2] == "off" then self:DevDB().on = args[2] == "on" say("Boat measuring " .. args[2] .. ".") return true end
  if not on then return false end
  now = now or self:Now()
  local RD = routeData()
  if args[2] == "list" then
    for _, t in ipairs(RD and RD.transports or {}) do
      if BT.KINDS[t[3]] then
        local names = {}
        for si, e in ipairs(t[6] or {}) do names[#names + 1] = si .. " " .. plain(e[1]) end
        say(("%d %s: %s"):format(t[1], t[2], table.concat(names, ", ")))
      end
    end
    return true
  end
  if args[2] == "restart" then
    local clock = self:ClockKey()
    say(clock and self:NoteRestart(clock, now, "warning", now) and "Server restart marked now: every older boat time is dropped." or "No restart marked.")
    return true
  end
  local id, si = tonumber(args[3]), tonumber(args[4])
  local t = id and self:Transport(id)
  if not ((args[2] == "arrive" or args[2] == "leave") and t and BT.KINDS[t[3]] and si and t[6][si]) then
    say("Usage: /pboats dev list | arrive <id> <stop> | leave <id> <stop> | restart")
    return true
  end
  local dev = self:DevDB()
  local stopName = plain(t[6][si][1])
  local prev
  for i = #dev.log, 1, -1 do
    local e = dev.log[i]
    if e.id == id and e.stop == si and e.what == "arrive" and e.flavor == C.Flavor() then prev = e break end
  end
  dev.log[#dev.log + 1] = { id = id, stop = si, what = args[2], at = now, flavor = C.Flavor() }
  local seen = self:Observe(t, si, args[2], now)
  say(("%s: %s %s at server time %d, %s."):format(t[2], args[2] == "arrive" and "arrived at" or "left", stopName, now,
    seen and "timed" or "not timed (no server known, or no timetable row)"))
  local sc = self:RawSchedule(t)
  if args[2] == "arrive" and prev and sc and now > prev.at then
    local n = floor((now - prev.at) * 1000 / sc.period + 0.5)
    if n >= 1 then
      say(("Loop measured from %d loops: %d ms (the timetable has %d ms)."):format(n, floor((now - prev.at) * 1000 / n + 0.5), sc.period))
    end
  end
  return true
end

function BT:Slash(msg)
  local args = {}
  for w in tostring(msg or ""):gmatch("%S+") do args[#args + 1] = w:lower() end
  if args[1] == "dev" and self:Dev(args) then return end
  for _, l in ipairs(self:LookupLines()) do Panoply:Print(l) end
end

_G.SLASH_PANOPLYBOATS1, _G.SLASH_PANOPLYBOATS2 = "/pboats", "/panoplyboats"
if _G.SlashCmdList then _G.SlashCmdList.PANOPLYBOATS = function(msg) BT:Slash(msg) end end
