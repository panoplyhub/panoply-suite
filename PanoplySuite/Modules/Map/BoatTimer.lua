-- Map module, BOAT TIMER: a countdown to the next boat or zeppelin at its docks, on the dock icons of the world map (Icons.lua), in their
-- hover, and on the minimap at the dock's own spot while the player stands near it.
--   * The game has no timetable an add-on can ask for. A boat or zeppelin goes round the same loop all day, so one arrival seen at a dock
--     and the length of the loop are enough to count on: the next arrival there is the last one plus whole loops.
--   * An arrival is seen by riding in. Every second the player's place in the world is read (C_Map.GetPlayerMapPosition and
--     C_Map.GetWorldPosFromMapPos, or the plain UnitPosition where the map gives none). The player is being carried when the place moves
--     faster than the player's own legs do (GetUnitSpeed), not falling, not on a flight. Carried for a few seconds is a ride; a ride
--     that stops still within a few yards of a stop, having left from near another stop of the same boat, arrived there.
--   * The length of the loop: the route data's own estimate (tools/build_routedata.py, from the client's own transport tables; the
--     "departure interval" the planner already uses) starts the countdown after ONE arrival. A second arrival at the same stop measures
--     it and the measured length is used from then on. Without an estimate, two arrivals are needed. Nothing else is assumed: before
--     the first arrival at a dock the countdown says it is waiting for one.
--   * Kept per account, shared by every character: a saved variable of its own, PanoplySuiteBoatTimerDB =
--     { version = 1, realms = { ["<game>/<realm>"] = { ["<transport id>"] = { name, period, weight, stops = { [stop name] = { at, n } } } } } }
--     (at: server time of the last arrival seen at that stop; period: the measured loop in seconds; weight: how many loops measured it).
--     Nothing is written until an arrival is seen.
--   * The Deeprun Tram and the portals have no countdown: the tram runs inside its tunnel, where the game gives an add-on no position, and
--     a portal does not run on a timetable.
--   * One switch, mapBoatTimer (Map page > Connections), on as shipped. Off: no countdown anywhere, and nothing is learned.
-- Information only: nothing is boarded, targeted or used for you.
local ADDON, Panoply = ...
local C, Skin, M = Panoply.Compat, Panoply.Skin, Panoply.Map
local R = C.Readable
local floor, max, min, sqrt, abs = math.floor, math.max, math.min, math.sqrt, math.abs

local BT = {}
M.BoatTimer = BT

BT.KINDS = { ship = true, zeppelin = true }   -- what has a countdown (skycutters are drawn and switched as zeppelins)
BT.TICK = 1               -- s between two looks at the player's place and two updates of the countdowns
BT.CARRY_EXCESS = 4       -- yd/s faster than the player's own legs: carried
BT.TELEPORT = 150         -- yd/s or more between two looks: a loading screen, a hearthstone or a portal, not a ride
BT.CARRY_SECS = 4         -- looks in a row carried before it is a ride
BT.STILL_SECS = 3         -- looks in a row not carried that end a ride
BT.RIDE_MIN_YD = 100      -- a ride shorter than this is a lift or a push, not a boat
BT.DOCK_YD = 80           -- a ride that ends this close to a stop arrived at that stop
BT.FROM_YD = 200          -- and it came from the other stop when it began this close to it
BT.AMBIG_YD = 15          -- two stops of different boats this close to the same spot: not sure which, nothing is saved
BT.GAP_MAX = 300          -- s without a place during a ride (a loading screen at sea) before the ride is given up
BT.NEAR_YD = 120          -- the minimap shows the countdown of the docks this close
BT.MM_MAX = 4             -- at most this many labels on the minimap
BT.MM_PT = 10             -- their words, in points
BT.MM_MOVE = 0.2          -- s between two placings of the labels as the player walks or turns (their words change once a second)
BT.MIN_PERIOD, BT.MAX_PERIOD = 60, 1800   -- a loop length outside this is not one
BT.MEASURE_MAX = 6 * 3600 -- two arrivals further apart than this do not measure the loop (the realm may have restarted between them)
BT.SAME = 30              -- two arrivals at one stop closer than this are the same arrival
BT.JUST = 60              -- s after an arrival the countdown says how long ago it came in
BT.TAG_PT = 10            -- the countdown line under a dock's words, in points at Size 100%
BT.WAITING = "Waiting for first arrival"

local function plain(name) return M.Icons and M.Icons.Plain and M.Icons.Plain(name) or tostring(name or "") end
local function kindLabel(kind) local k = M.Icons and M.Icons.KINDS[kind] return k and k.label or "Boat" end

-------------------------------------------------------------------------------
-- The game: time, place, speed (each read at call time; a value the game keeps secret is no value)
-------------------------------------------------------------------------------
function BT:Now()
  local f = _G.GetServerTime
  local v = f and R(f())
  if type(v) == "number" then return v end
  return _G.time and time() or os.time()
end

-- continent, world x, world y (the route data's axes: x north, y west)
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

local function ownSpeed()
  local f = _G.GetUnitSpeed
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, "player")
  v = ok and R(v) or nil
  return type(v) == "number" and v or nil
end

local function falling()
  local f = _G.IsFalling
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f)
  return ok and R(v) and true or false
end

-------------------------------------------------------------------------------
-- The route data and what is saved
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

-- the saved table of this game and realm (create: make it when there is none yet)
function BT:Realm(create)
  local db = _G.PanoplySuiteBoatTimerDB
  if type(db) ~= "table" then
    if not create then return nil end
    db = { version = 1 }
    _G.PanoplySuiteBoatTimerDB = db
  end
  if type(db.realms) ~= "table" then
    if not create then return nil end
    db.realms = {}
  end
  local key = tostring(C.Flavor()) .. "/" .. tostring(C.PlayerInfo().realm or "?")
  local r = db.realms[key]
  if type(r) ~= "table" then
    if not create then return nil end
    r = {}
    db.realms[key] = r
  end
  return r
end

function BT:Rec(t, create)
  local realm = self:Realm(create)
  if not realm then return nil end
  local key = tostring(t[1])
  local rec = realm[key]
  if type(rec) ~= "table" or type(rec.stops) ~= "table" then
    if not create then return nil end
    rec = { name = t[2], stops = {} }
    realm[key] = rec
  end
  return rec
end

-- the length of the loop: measured, else the route data's estimate, else nil
function BT:Period(t, rec)
  if rec and tonumber(rec.period) then return rec.period, "seen" end
  local est = tonumber(t[5])
  if est and est >= self.MIN_PERIOD and est <= self.MAX_PERIOD then return est, "data" end
  return nil
end

-- An arrival of transport t at its stop si, at server time `when`. Returns what it did: "same", "first", "measured", "moved" or "kept".
function BT:Record(t, si, when)
  local stop = t[6] and t[6][si]
  if not (stop and BT.KINDS[t[3]]) then return nil end
  local rec = self:Rec(t, true)
  local name = plain(stop[1])
  local s = rec.stops[name]
  local what = "first"
  if type(s) == "table" and tonumber(s.at) then
    local gap = when - s.at
    if abs(gap) < self.SAME then return "same" end
    what = "kept"
    if gap > 0 then
      local P, from = self:Period(t, rec)
      local measured
      if P then
        local k = floor(gap / P + 0.5)
        if from == "data" then
          -- the route data's length is an estimate: a gap of one to four loops within 12% of it measures the true one
          if k >= 1 and k <= 4 and abs(gap / k - P) <= 0.12 * P then measured = { gap / k, k } end
        elseif k >= 1 and gap <= self.MEASURE_MAX and abs(gap - k * P) <= max(20, 0.06 * P) then
          measured = { gap / k, k }
        end
        -- a loop measured from two arrivals that had another between them is a whole number of times the true one
        if not measured and rec.period and gap >= self.MIN_PERIOD and gap < P then
          local m = floor(P / gap + 0.5)
          if m >= 2 and abs(P - m * gap) <= max(20, 0.06 * gap) then rec.period, rec.weight = nil, nil measured = { gap, 1 } end
        end
      elseif gap >= self.MIN_PERIOD and gap <= self.MAX_PERIOD then
        measured = { gap, 1 }
      end
      if measured then
        local w = tonumber(rec.weight) or 0
        rec.period = rec.period and ((rec.period * w + measured[1] * measured[2]) / (w + measured[2])) or measured[1]
        rec.weight = w + measured[2]
        what = "measured"
      elseif P then
        what = "moved"            -- not where the loop said: the realm restarted, or the loop moved; counted from this one now
      end
    end
  else
    s = {}
    rec.stops[name] = s
  end
  s.at, s.n = when, (tonumber(s.n) or 0) + 1
  rec.name = t[2]
  return what
end

-- Where the countdown of transport t at stop si stands now:
--   { state = "waiting", seen = n }                    no arrival seen there yet (or one, with no loop length to count on)
--   { state = "count", left, ago, age, period, from }  left: s to the next arrival; ago: s since the last one; age: s since one was seen
function BT:State(t, si, now)
  if not (t and BT.KINDS[t[3]] and t[6] and t[6][si]) then return nil end
  local rec = self:Rec(t)
  local s = rec and rec.stops[plain(t[6][si][1])]
  local P, from = self:Period(t, rec)
  if not (type(s) == "table" and tonumber(s.at)) then return { state = "waiting" } end
  if not P then return { state = "waiting", seen = s.n } end
  local d = max(0, (now or self:Now()) - s.at)
  local r = d % P
  return { state = "count", left = (r == 0) and 0 or (P - r), ago = r, age = d, period = P, from = from }
end

-------------------------------------------------------------------------------
-- Words
-------------------------------------------------------------------------------
function BT.Clock(s)
  s = max(0, floor(s + 0.5))
  return ("%d:%02d"):format(floor(s / 60), s % 60)
end
local clock = BT.Clock

local function ago(s)
  if s < 3600 then local n = max(1, floor(s / 60 + 0.5)) return n == 1 and "a minute" or (n .. " minutes") end
  if s < 2 * 86400 then local n = max(1, floor(s / 3600 + 0.5)) return n == 1 and "an hour" or (n .. " hours") end
  return floor(s / 86400 + 0.5) .. " days"
end

-- the words that follow a dock's own words on the map ("Boat to Theramore" + " in 2:08"); `who` names the ride when one badge stands
-- for several ("2 boats" + " Theramore in 2:08")
function BT:Words(st, who)
  local pre = who and (who .. " ") or ""
  if st.state ~= "count" then return st.seen and "waiting for the next arrival" or "waiting for first arrival" end
  if st.ago < self.JUST then return pre .. "arrived " .. clock(st.ago) .. " ago" end
  return pre .. "in " .. clock(st.left)
end

-- the hover's lines for one ride of a dock: { text, colour }
function BT:Explain(st, t)
  local soft = Skin.colors.qpTipDim
  local what = t[3] == "zeppelin" and "zeppelin" or "boat"
  local out = {}
  if st.state ~= "count" then
    if st.seen then
      out[1] = { "Seen arriving here once. The countdown starts at the next arrival.", soft }
    else
      out[1] = { self.WAITING .. ".", Skin.colors.text }
      out[2] = { ("Ride the %s in to this dock once and Panoply Suite counts down to the next one from then on."):format(what), soft }
    end
    return out
  end
  out[#out + 1] = { ("Next arrival here in about %s."):format(clock(st.left)), Skin.colors.qpTipReady }
  if st.ago < self.JUST then out[#out + 1] = { ("The last one came in about %s ago."):format(clock(st.ago)), Skin.colors.text } end
  out[#out + 1] = { ("Counted on from an arrival seen here %s ago."):format(ago(st.age)), soft }
  if st.age > 86400 then out[#out + 1] = { "If it is off, the next arrival you ride in on puts it right.", soft } end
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
        local key = (st.ago < self.JUST) and -1 or st.left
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
-- which form of the words a countdown is in: waiting, just arrived, counting (the badge is drawn again when it changes)
local function form(st) return st.state ~= "count" and st.state or (st.ago < BT.JUST and "just" or "count") end

-- After I:StylePin has drawn a dock's words: the countdown (or the waiting words) follows them on the same line, a little smaller and in
-- its own colour, and the chip grows to the right to hold it (its height stays, so it covers no more of the marks above and below).
-- Nothing for a mark that is not a dock with a countdown, or with the switch off. A continent map, with every dock of it at once, shows
-- only the countdowns that run; the waiting words are on the zone maps and in every dock's hover.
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
      if not st or form(st) ~= p.timer.state then I:Refresh("boattimer") return end   -- (a continent's waiting docks have no p.timer)
      p.tag.time:SetText(self:Words(st, who))
    end
  end
  local GT = _G.GameTooltip
  local owner = GT and GT.GetOwner and GT:GetOwner()
  if owner and owner.hover and owner.inUse and owner.pin and BT.KINDS[owner.pin.kind] and GT.IsShown and GT:IsShown() then I:ShowTip(owner) end
end

-------------------------------------------------------------------------------
-- Seeing an arrival: the ride, from the player's place in the world once a second
-------------------------------------------------------------------------------
local function dist(ax, ay, bx, by) local dx, dy = ax - bx, ay - by return sqrt(dx * dx + dy * dy) end

-- Which stop a ride that ended at (cont, wx, wy) arrived at: { t, si } or nil when it is not a dock or not sure which
function BT:MatchArrival(ride, cont, wx, wy)
  local RD = routeData()
  if not (RD and RD.transports) then return nil end
  local strong, weak = {}, {}
  for _, t in ipairs(RD.transports) do
    if BT.KINDS[t[3]] then
      local stops = t[6] or {}
      for si, e in ipairs(stops) do
        if e[2] == cont then
          local d = dist(e[3], e[4], wx, wy)
          if d <= self.DOCK_YD then
            local fromOther = false
            for sj, o in ipairs(stops) do
              if sj ~= si and ride and o[2] == ride.cont and dist(o[3], o[4], ride.wx, ride.wy) <= self.FROM_YD then fromOther = true end
            end
            local c = { t = t, si = si, d = d }
            if fromOther then strong[#strong + 1] = c else weak[#weak + 1] = c end
          end
        end
      end
    end
  end
  local list = #strong > 0 and strong or weak
  table.sort(list, function(a, b) return a.d < b.d end)
  local first, second = list[1], list[2]
  if not first then return nil end
  if second and second.t ~= first.t and second.d - first.d < self.AMBIG_YD then return nil end
  -- with no stop near where the ride began (it began at sea, or before a loading screen) only one boat may stop here
  if #strong == 0 then
    for i = 2, #list do if list[i].t ~= first.t then return nil end end
  end
  return first
end

function BT:EndRide(ride, stop)
  self.ride, self.still = nil, nil
  if not ride or (ride.dist or 0) < self.RIDE_MIN_YD then return nil end
  local hit = self:MatchArrival(ride, stop.cont, stop.wx, stop.wy)
  if not hit then self.lastArrival = { none = true } return nil end
  local when = self:Now() - max(0, C.GetTime() - stop.t)
  local what = self:Record(hit.t, hit.si, floor(when + 0.5))
  self.lastArrival = { tid = hit.t[1], stop = hit.si, what = what, at = when }
  if M.Icons and M.Icons.Refresh then M.Icons:Refresh("boattimer") end
  return hit, what
end

function BT:Sample()
  local t = C.GetTime()
  if C.OnTaxi() then self.prev, self.carry, self.ride, self.still = nil, nil, nil, nil return end
  local cont, wx, wy = self:WorldPos()
  if not cont then
    -- no place (a loading screen, an instance): a ride goes on for a while, anything else starts over
    if self.ride and t - (self.ride.last or self.ride.t) > self.GAP_MAX then self.ride, self.still = nil, nil end
    self.prev, self.carry = nil, nil
    return
  end
  local cur = { t = t, cont = cont, wx = wx, wy = wy }
  local prev = self.prev
  self.prev = cur
  if not prev or t - prev.t <= 0 then return end
  if prev.cont ~= cont then self.carry, self.still = nil, nil return end   -- a boat to the other continent: the ride goes on there
  if falling() then return end                                            -- a jump or a fall says nothing about the deck
  local dt = t - prev.t
  local d = dist(prev.wx, prev.wy, wx, wy)
  local rate = d / dt
  if rate >= self.TELEPORT then self.carry, self.ride, self.still = nil, nil, nil return end
  local speed = ownSpeed()
  if speed == nil then return end                                        -- the game does not say how fast the player walks: no guess
  if rate - speed >= self.CARRY_EXCESS then
    self.still = nil
    if self.ride then
      self.ride.dist, self.ride.last = self.ride.dist + d, t
    else
      local c = self.carry or { t = prev.t, cont = prev.cont, wx = prev.wx, wy = prev.wy, dist = 0, n = 0 }
      c.n, c.dist = c.n + 1, c.dist + d
      self.carry = c
      if c.n >= self.CARRY_SECS then self.ride, self.carry = { t = c.t, cont = c.cont, wx = c.wx, wy = c.wy, dist = c.dist, last = t }, nil end
    end
  else
    self.carry = nil
    if self.ride then
      -- the deck stopped: it stopped where the last look before this one was (the arrival), and a few still looks make it sure
      local s = self.still or { t = prev.t, cont = cont, wx = prev.wx, wy = prev.wy, n = 0 }
      s.n = s.n + 1
      self.still = s
      if s.n >= self.STILL_SECS then self:EndRide(self.ride, s) end
    end
  end
end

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

-- the minimap's few words: the time to the next arrival, how long ago one came in, or that it waits for one
function BT:Short(st)
  if st.state ~= "count" then return "Waiting" end
  if st.ago < self.JUST then return clock(st.ago) .. " ago" end
  return clock(st.left)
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
  return used
end

-------------------------------------------------------------------------------
-- The once-a-second beat
-------------------------------------------------------------------------------
function BT:Tick()
  if self:On() then
    self:Sample()
  else
    self.prev, self.carry, self.ride, self.still = nil, nil, nil, nil
  end
  self:UpdateMap()
  self:UpdateMinimap(true)
end

do
  local d = CreateFrame("Frame", nil, _G.UIParent)
  d.elapsed, d.moved = 0, 0
  d:SetScript("OnUpdate", function(frame, dt)
    frame.elapsed, frame.moved = frame.elapsed + (dt or 0), frame.moved + (dt or 0)
    if frame.elapsed >= BT.TICK then
      frame.elapsed, frame.moved = 0, 0
      BT:Tick()
    elseif frame.moved >= BT.MM_MOVE and (BT.mmShown or 0) > 0 then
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
