-- Map module, BOAT TIMER: a countdown to the next boat or zeppelin at each of its docks, for every player from the moment the
-- add-on is installed, with no ride or sighting needed. On the dock icons of the world map (Icons.lua), in their hover, on the minimap
-- at the dock's own spot while the player stands near it, and on demand for every route with /pboats.
--   * The game has no timetable an add-on can ask for. A boat or zeppelin goes round the same loop all day on the server's clock: its
--     place on the loop = (server time in ms since the last wrap of a 32-bit millisecond count) - fit, modulo the loop's length.
--     Data/TransportSchedule.lua (made by tools/build_routedata.py) holds each route's loop length, where each dock is on the loop and
--     how long it waits there, and the route's fit once we have measured it.
--   * Every time is "about". A route whose fit is not measured yet, or whose loop length is our own estimate, says "estimated".
--     A route with no row in the timetable says "not measured yet" and shows no time.
--   * An earlier build learned arrivals by watching the player ride in, kept in PanoplySuiteBoatTimerDB.realms. That is gone: nothing reads or
--     writes those old entries now (they stay in the file, untouched). The only new field, PanoplySuiteBoatTimerDB.dev, is written by
--     the developer's measuring command (below) and nothing else.
--   * Extras (the old ride-in countdown stays gone, a ride only MEASURES):
--       - the player's own ride: while riding a boat or zeppelin (moving fast along its own path), the moment it stands still at one
--         of its docks is an arrival. It sets that route's fit for this server (PanoplySuiteBoatTimerDB.anchors), and two arrivals at
--         the same dock measure the loop's length. Each arrival is kept as a reading (PanoplySuiteBoatTimerDB.readings), keyed by the
--         server's clock (the server number in the player's GUID: WoW Forever names no realm) and the route. Only rides are kept,
--         never an estimate.
--       - the shared times: PanoplySuite_Plans/Boats.lua (PanoplySuiteBoats, written outside the game from readings riders shared)
--         holds a confirmed fit and loop length per server clock and route, or says a route is still "learning". Read at login and
--         /reload; a confirmed entry is used unless the player's own ride is newer.
--       - the boats themselves, moving: placed on the world map and the minimap from the same clock, along the route's own path
--         (Data/TransportSchedule.lua PATHS, from the client's path table).
--       - a departure notice: standing at or near a dock while its boat is in and leaves within half a minute.
--   * The Deeprun Tram and the portals have no countdown (the tram's cars come every minute or so inside the tunnel; a portal does not
--     run on a timetable).
--   * One switch, mapBoatTimer (Map page > Connections), on as shipped. Off: no countdown on the map or the minimap.
-- Information only: nothing is boarded, targeted or used for you.
local ADDON, Panoply = ...
local C, Skin, M = Panoply.Compat, Panoply.Skin, Panoply.Map
local R = C.Readable
local floor, max, min, sqrt, abs = math.floor, math.max, math.min, math.sqrt, math.abs

local BT = {}
M.BoatTimer = BT

BT.KINDS = { ship = true, zeppelin = true }   -- what has a countdown (skycutters are drawn and switched as zeppelins)
BT.TICK = 1               -- s between two updates of the countdowns
BT.WRAP = 4294967296      -- ms: the server's 32-bit millisecond count starts again from 0 after this many
BT.NEAR_YD = 120          -- the minimap shows the countdown of the docks this close
BT.MM_MAX = 4             -- at most this many labels on the minimap
BT.MM_PT = 10             -- their words, in points
BT.MM_MOVE = 0.2          -- s between two placings of the labels as the player walks or turns (their words change once a second)
BT.TAG_PT = 10            -- the countdown line under a dock's words, in points at Size 100%
BT.UNKNOWN = "Not measured yet"
-- Extras
BT.RIDE_SAMPLES = 8       -- s of riding (one place a second) before a ride counts
BT.RIDE_SPEED = 15        -- yd/s: at least this fast on average (running, swimming and riding a mount are slower; boats ~24 yd/s)
BT.RIDE_FAST = 80         -- yd/s: faster than this is no boat (a loading screen, a flight)
BT.PATH_NEAR = 60         -- yd: every place of the ride this close to the route's path
BT.DOCK_YD = 50           -- yd: standing still this close to a dock's spot is an arrival there
BT.STILL = 2              -- yd/s: slower than this is standing still
BT.LOOPS_MAX = 12         -- two arrivals at one dock more loops apart than this measure no loop length
BT.KEEP_READINGS = 20     -- readings kept per server clock and route (the newest)
BT.SAME_DOCK_S = 6 * 3600 -- s: an earlier arrival at the same dock older than this measures no loop
BT.WARN_YD = 60           -- yd: the departure notice shows this close to a dock
BT.WARN_S = 30            -- s: ...when the boat there leaves within this
BT.BOAT_PX = 13           -- a moving boat's mark on the world map, in screen pixels at Size 100%
BT.MM_BOAT_PX = 10        -- and on the minimap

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

-- this game's shipped timetable row of transport t, or nil (not measured yet)
function BT:RawSchedule(t)
  local all = Panoply.TransportSchedule
  local rows = all and all[C.Flavor()]
  local sc = rows and t and rows[t[1]]
  if type(sc) ~= "table" or not tonumber(sc.period) or sc.period <= 0 or type(sc.stops) ~= "table" then return nil end
  return sc
end

-- transport t's own path from the timetable (PATHS): { { at s, cont, x, y, wait s }, ... }, or nil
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

-- the loop's seconds counted with another loop length: the waits stay as they are, the sailing between them stretches
local function scaler(sc, path, period)
  local waits, wsum = {}, 0
  for _, q in ipairs(path or {}) do if q[5] > 0 then waits[#waits + 1] = q wsum = wsum + q[5] end end
  local k = (period - wsum * 1000) / (sc.period - wsum * 1000)
  if not path or k <= 0 then k = period / sc.period waits, wsum = {}, 0 end
  return function(a)
    local before = 0
    for _, q in ipairs(waits) do if q[1] < a - 0.05 then before = before + q[5] end end
    return (a - before) * k + before
  end
end

-- The timetable row as it is counted now: the shipped row with this server's own measurements on top, the newer of
--   a confirmed shared entry (Boats.lua) and the player's own last ride (anchors); else the shipped fit.
-- fitFrom: "shared" | "ride" | "shipped" | nil (nil: not measured); periodFrom: the shipped "table" / "speed", or "ride" /
-- "shared" for a measured loop length; learning: riders' times for this route do not agree with the timetable yet.
function BT:Schedule(t)
  local sc = self:RawSchedule(t)
  if not sc then return nil end
  local fit, fitFrom, period, pFrom = sc.fit, sc.fit ~= nil and "shipped" or nil, sc.period, sc.periodFrom
  local sh = self:SharedFor(t[1], sc)
  local an = self:AnchorFor(t[1], sc)
  local useShared = sh and sh.fit and not (an and an.fit and (tonumber(an.at) or 0) > (tonumber(sh.at) or 0))
  if useShared then
    fit, fitFrom = sh.fit, "shared"
    if sh.period then period, pFrom = sh.period, sh.loop and "shared" or sc.periodFrom end
  elseif an then
    if an.period then period, pFrom = an.period, "ride" end
    if an.fit then fit, fitFrom = an.fit, "ride" end
  end
  local out = { period = period, periodFrom = pFrom, fit = fit, fitFrom = fitFrom, learning = sh and sh.learning or nil, stops = sc.stops }
  local path = self:Path(t)
  if period ~= sc.period then
    local scale = scaler(sc, path, period)
    out.stops = {}
    for i, st in ipairs(sc.stops) do out.stops[i] = { at = scale(tonumber(st.at) or 0), wait = st.wait } end
    if path then
      out.path = {}
      for i, q in ipairs(path) do out.path[i] = { scale(q[1]), q[2], q[3], q[4], q[5] } end
    end
  else
    out.path = path
  end
  return out
end

-- where transport t's loop stands at server time `now` (s): ms into its loop
function BT:LoopMs(sc, now)
  local ms = now * 1000
  local since = ms - floor(ms / self.WRAP) * self.WRAP
  return (since - (tonumber(sc.fit) or 0)) % sc.period
end

-- Where the countdown of transport t at stop si stands now:
--   { state = "unknown" }                                             not measured yet: no time
--   { state = "count", left, ago, docked, leaves, period, estimated } left: s to the next arrival; ago: s since the last one;
--     docked: it is at this dock now, and leaves: s until it leaves (when docked, else after the next arrival)
function BT:State(t, si, now)
  if not (t and BT.KINDS[t[3]] and t[6] and t[6][si]) then return nil end
  local sc = self:Schedule(t)
  local stop = sc and sc.stops[si]
  if not (stop and tonumber(stop.at)) then return { state = "unknown" } end
  local P = sc.period
  local T = self:LoopMs(sc, now or self:Now())
  local A, W = stop.at * 1000, (tonumber(stop.wait) or 0) * 1000
  local since = (T - A) % P
  local st = { state = "count", period = P / 1000, ago = since / 1000, estimated = sc.fit == nil or sc.periodFrom == "speed", measured = sc.fit ~= nil,
    fitFrom = sc.fitFrom, learning = sc.learning }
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

-- the words that follow a dock's own words on the map ("Boat to Theramore" + " in about 2:08"); `who` names the ride when one badge
-- stands for several ("2 boats" + " Theramore in about 2:08")
function BT:Words(st, who)
  local pre = who and (who .. " ") or ""
  if st.state ~= "count" then return "not measured yet" end
  if st.docked then return pre .. "here, leaves in " .. clock(st.leaves) end
  return pre .. "in about " .. clock(st.left)
end

-- the hover's lines for one ride of a dock: { text, colour }
function BT:Explain(st, t)
  local soft = Skin.colors.qpTipDim
  local out = {}
  if st.state ~= "count" then
    out[1] = { self.UNKNOWN .. ": no time is known for this one yet.", Skin.colors.text }
    return out
  end
  local est = st.estimated and ", estimated" or ""
  if st.docked then
    out[#out + 1] = { ("At this dock now: leaves in about %s%s."):format(clock(st.leaves), est), Skin.colors.qpTipReady }
    out[#out + 1] = { ("The next one arrives in about %s."):format(clock(st.left)), Skin.colors.text }
  else
    out[#out + 1] = { ("Next arrival here in about %s%s."):format(clock(st.left), est), Skin.colors.qpTipReady }
    out[#out + 1] = { ("It leaves again in about %s."):format(clock(st.leaves)), Skin.colors.text }
  end
  out[#out + 1] = { ("It comes round about every %s."):format(clock(st.period)), soft }
  if st.estimated and not st.measured then
    out[#out + 1] = { "Estimated from the route's own timing, not yet checked in the game: it may be off.", soft }
  elseif st.estimated then
    out[#out + 1] = { "Estimated: the time between boats is not measured yet, so it may drift a little.", soft }
  end
  if st.fitFrom == "ride" then
    out[#out + 1] = { "Set from your own ride on this route.", soft }
  elseif st.fitFrom == "shared" then
    out[#out + 1] = { "Timed from players' rides on this server.", soft }
  end
  if st.learning then
    out[#out + 1] = { "Players' rides do not match this time yet, so it is still being learned.", soft }
  end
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

-- the minimap's few words: the time to the next arrival, how long until it leaves while it is here, or that no time is known
function BT:Short(st)
  if st.state ~= "count" then return "Not measured" end
  if st.docked then return "Leaves " .. clock(st.leaves) end
  return "~" .. clock(st.left)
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
-- This server's clock, and what is saved (new fields of PanoplySuiteBoatTimerDB only; .realms and .dev are never touched here)
-------------------------------------------------------------------------------
-- The key the readings of this server are kept under: the game and the server number of the player's GUID ("Player-6925-002A07DB" ->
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

-- the player's own last measurement of route id on this server: { fit, at, stop, period, loops }, or nil
function BT:AnchorFor(id, sc)
  local db = _G.PanoplySuiteBoatTimerDB
  local all = type(db) == "table" and type(db.anchors) == "table" and db.anchors or nil
  if not all then return nil end
  local clock = self:ClockKey()
  local a = clock and type(all[clock]) == "table" and all[clock][id]
  if type(a) ~= "table" then return nil end
  local P = tonumber(a.period)
  if P and not (sc and P > 0 and abs(P - sc.period) <= sc.period * 0.2) then P = nil end
  local fit = tonumber(a.fit)
  if fit and not (fit >= 0 and fit < (P or (sc and sc.period) or 0)) then fit = nil end
  if not (fit or P) then return nil end
  return { fit = fit, period = P, at = tonumber(a.at), stop = a.stop, loops = a.loops }
end

-- Keep one REAL reading: an arrival seen on the player's own ride (r.src == "ride"). Anything else (an estimate, a time worked out
-- from the timetable) is refused and nothing is saved. readings.clocks[clock] = { realm = "", routes = { [route id] = { r, ... } } }.
function BT:SaveReading(clock, realm, id, r)
  if type(r) ~= "table" or r.src ~= "ride" or r.estimated then return false end
  if not (type(clock) == "string" and type(id) == "number" and tonumber(r.at) and tonumber(r.fit) and tonumber(r.stop)) then return false end
  local db = self:DB()
  if type(db.readings) ~= "table" then db.readings = { v = 1, clocks = {} } end
  local rd = db.readings
  if type(rd.clocks) ~= "table" then rd.clocks = {} end
  local c = rd.clocks[clock]
  if type(c) ~= "table" then c = { realm = realm or "", routes = {} } rd.clocks[clock] = c end
  if type(c.routes) ~= "table" then c.routes = {} end
  local list = c.routes[id]
  if type(list) ~= "table" then list = {} c.routes[id] = list end
  list[#list + 1] = { at = r.at, stop = r.stop, fit = r.fit, period = r.period, loops = r.loops, src = "ride", game = C.Flavor(), realm = realm or "" }
  while #list > self.KEEP_READINGS do table.remove(list, 1) end
  return true
end

-- the newest reading of route id at stop si on this server, not older than SAME_DOCK_S before `now`
function BT:LastReading(clock, id, si, now)
  local db = _G.PanoplySuiteBoatTimerDB
  local c = type(db) == "table" and type(db.readings) == "table" and type(db.readings.clocks) == "table" and db.readings.clocks[clock]
  local list = type(c) == "table" and type(c.routes) == "table" and c.routes[id]
  if type(list) ~= "table" then return nil end
  for i = #list, 1, -1 do
    local r = list[i]
    if type(r) == "table" and r.stop == si and tonumber(r.at) and r.at < now and now - r.at <= self.SAME_DOCK_S then return r end
  end
  return nil
end

-- An arrival of transport t at stop si at server time `at`, seen on the player's own ride: re-anchors the route for this server, measures
-- the loop when the same dock had an arrival before, and keeps the reading. Returns the reading, or nil.
function BT:Arrival(t, si, at)
  local clock, realm = self:ClockKey()
  local sc0 = t and self:RawSchedule(t)
  if not (clock and sc0 and t[6][si]) then return nil end
  local id = t[1]
  local db = self:DB()
  if type(db.anchors) ~= "table" then db.anchors = {} end
  if type(db.anchors[clock]) ~= "table" then db.anchors[clock] = {} end
  local an = type(db.anchors[clock][id]) == "table" and db.anchors[clock][id] or {}
  db.anchors[clock][id] = an
  -- the loop's length: from the last arrival at this same dock, a whole number of loops ago
  local prev = self:LastReading(clock, id, si, at)
  local loops, period
  if prev then
    local dt = (at - prev.at) * 1000
    local n = floor(dt / sc0.period + 0.5)
    if n >= 1 and n <= self.LOOPS_MAX then
      local p = dt / n
      if abs(p - sc0.period) <= sc0.period * min(0.2, 0.4 / n) then loops, period = n, floor(p + 0.5) end
    end
  end
  if period then an.period, an.loops = period, loops end
  an.fit, an.at = 0, at                      -- (for a moment: this ride is the newest measurement, so its loop length is the one counted)
  local fit, sc = self:FitFor(t, si, at)     -- counted with the loop length now in use (the fit itself does not enter it)
  if not fit then return nil end
  an.fit, an.stop = fit, si
  local r = { at = at, stop = si, fit = fit, period = sc.period, loops = loops, src = "ride" }
  self:SaveReading(clock, realm, id, r)
  self.lastArrival = { id = id, stop = si, at = at, fit = fit, period = period }
  return r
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
  tr[#tr + 1] = { t = now, c = cont, x = wx, y = wy }
  while #tr > 30 do table.remove(tr, 1) end
  if not self.ride then
    self.ride = self:RidingOn(tr)
    if self.ride then self.ride.since = now end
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
          self:Arrival(t, si, a.t)
          return
        end
      end
    end
  end
  -- off the route's path for a while (walked off, a loading screen): no ride
  if self:PathDist(t, cont, wx, wy) > self.PATH_NEAR * 2 then self.ride = nil end
end

-------------------------------------------------------------------------------
-- The shared times, PanoplySuite_Plans/Boats.lua (PanoplySuiteBoats). The game only reads it, at login and /reload.
--   PanoplySuiteBoats = { format = 1, stamp = "...", clocks = { ["forever:6925"] = { [811616] = { state = "confirmed", fit = ms,
--     period = ms, loop = true|nil, riders = n, at = s }, [176231] = { state = "learning" } } } }
-------------------------------------------------------------------------------
-- The boat server that gathers riders' readings and writes this file is not running yet: until it is, the file is not read and
-- no time is shown as timed from players' rides or as still being learned (the code stays; flip to true when the server runs).
BT.SHARED_LIVE = false
function BT:Shared()
  if not BT.SHARED_LIVE then return nil end
  if self.shared == nil then self.shared = self:ReadShared(_G.PanoplySuiteBoats) or false end
  return self.shared or nil
end

function BT:ReadShared(f)
  if type(f) ~= "table" or f.format ~= 1 or type(f.clocks) ~= "table" then return nil end
  local out, n = {}, 0
  for clock, routes in pairs(f.clocks) do
    if type(clock) == "string" and #clock <= 64 and type(routes) == "table" then
      local mine = {}
      for id, e in pairs(routes) do
        if type(id) == "number" and type(e) == "table" then
          if e.state == "learning" then
            mine[id] = { learning = true } n = n + 1
          elseif e.state == "confirmed" and tonumber(e.fit) and tonumber(e.period) then
            mine[id] = { fit = tonumber(e.fit), period = tonumber(e.period), loop = e.loop == true, riders = tonumber(e.riders), at = tonumber(e.at) }
            n = n + 1
          end
        end
      end
      out[clock] = mine
    end
  end
  return n > 0 and out or nil
end

-- this server's shared entry for route id, checked against the shipped row: { fit, period, loop, at } or { learning = true }, or nil
function BT:SharedFor(id, sc)
  local S = self:Shared()
  local clock = S and self:ClockKey()
  local e = clock and S[clock] and S[clock][id]
  if not (e and sc) then return nil end
  if e.learning then return e end
  if not (e.period > 0 and abs(e.period - sc.period) <= sc.period * 0.2 and e.fit >= 0 and e.fit < e.period) then return nil end
  return e
end

do
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("PLAYER_LOGIN")
  ev:SetScript("OnEvent", function() BT.shared = nil end)   -- read the file afresh (it only changes before a login or /reload)
end

-------------------------------------------------------------------------------
-- The boats and zeppelins on their way, on the world map and the minimap, from the same clock along their own path
-------------------------------------------------------------------------------
-- where transport t is at server time `now`: cont, x, y (world yd), or nil (between continents, or no path)
function BT:BoatAt(t, now)
  local sc = self:Schedule(t)
  local path = sc and sc.path
  if not path then return nil end
  local T = self:LoopMs(sc, now or self:Now()) / 1000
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
  if not st then return end
  GT:SetOwner(f, "ANCHOR_RIGHT")
  GT:SetText(kindLabel(b.t[3]) .. " to " .. plain(b.t[6][b.next][1]), 0.95, 0.84, 0.55, 1, true)
  local soft = Skin.colors.qpTipDim
  local function add(text, c) if GT.AddLine then GT:AddLine(text, c[1], c[2], c[3], true) end end
  add(("On its way: arrives in about %s%s."):format(clock(st.left), st.estimated and ", estimated" or ""), Skin.colors.qpTipReady)
  add(b.t[2] .. ".", Skin.colors.text)
  if st.estimated and not st.measured then add("Where it is comes from the route's own timing, not yet checked in the game: it may be off.", soft) end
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

-- the words of the notice for one dock: "Boat to Theramore leaves in about 0:25"
function BT:WarningWords(n, st)
  return ("%s leaves in about %s%s"):format(n.who, clock(st.leaves), st.estimated and " (estimated)" or "")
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
  out[1] = "Boats and zeppelins (every time is about):"
  local tram
  for _, t in ipairs(RD.transports) do
    if BT.KINDS[t[3]] then
      local parts, est, unknown = {}, false, false
      for si, e in ipairs(t[6] or {}) do
        local st = self:State(t, si, now)
        local name = plain(e[1])
        if not st or st.state ~= "count" then
          unknown = true
        elseif st.docked then
          parts[#parts + 1] = ("%s: at the dock, leaves in %s"):format(name, clock(st.leaves))
          est = est or st.estimated
        else
          parts[#parts + 1] = ("%s in %s"):format(name, clock(st.left))
          est = est or st.estimated
        end
      end
      local what = kindLabel(t[3])
      if unknown then
        out[#out + 1] = ("%s (%s): not measured yet, no time known."):format(t[2], what)
      else
        out[#out + 1] = ("%s (%s%s): %s."):format(t[2], what, est and ", estimated" or "", table.concat(parts, "; "))
      end
    elseif t[3] == "tram" then
      tram = t
    end
  end
  if tram then out[#out + 1] = tram[2] .. ": no countdown. Its cars run inside the tunnel and come every minute or so." end
  return out
end

-------------------------------------------------------------------------------
-- For the developer only (not shown to players): measure a route once in the game. Standing at a dock, type the moment the boat
-- stops there "/pboats dev arrive <id> <stop>" and the moment it moves off "/pboats dev leave <id> <stop>" (ids and stop numbers:
-- "/pboats dev list"; switch it on once with "/pboats dev on"). An arrival prints the fit line for TRANSPORT_FITS in
-- tools/build_routedata.py; two arrivals at one dock also print the loop length they measure. Kept in PanoplySuiteBoatTimerDB.dev.
-------------------------------------------------------------------------------
function BT:DevDB()
  local db = _G.PanoplySuiteBoatTimerDB
  if type(db) ~= "table" then db = { version = 1 } _G.PanoplySuiteBoatTimerDB = db end
  if type(db.dev) ~= "table" then db.dev = { log = {}, lines = {} } end
  db.dev.log, db.dev.lines = db.dev.log or {}, db.dev.lines or {}
  return db.dev
end

-- the fit (ms) that puts an arrival of transport t at stop si at server time `now`
function BT:FitFor(t, si, now)
  local sc = self:Schedule(t)
  local stop = sc and sc.stops[si]
  if not stop then return nil end
  local ms = now * 1000
  return floor(((ms - floor(ms / self.WRAP) * self.WRAP) - stop.at * 1000) % sc.period + 0.5), sc
end

function BT:Dev(args, now)
  local say = function(s) Panoply:Print(s) end
  local dbv = _G.PanoplySuiteBoatTimerDB
  local on = type(dbv) == "table" and type(dbv.dev) == "table" and dbv.dev.on
  if args[2] == "on" or args[2] == "off" then self:DevDB().on = args[2] == "on" say("Boat measuring " .. args[2] .. ".") return end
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
  local id, si = tonumber(args[3]), tonumber(args[4])
  local t = id and self:Transport(id)
  if not ((args[2] == "arrive" or args[2] == "leave") and t and BT.KINDS[t[3]] and si and t[6][si]) then
    say("Usage: /pboats dev list | arrive <id> <stop> | leave <id> <stop>")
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
  if args[2] == "leave" then
    say(prev and ("%s at %s: waited %d s (server time %d)."):format(t[2], stopName, now - prev.at, now)
      or ("%s left %s at server time %d (no arrival logged there)."):format(t[2], stopName, now))
    return true
  end
  local fit, sc = self:FitFor(t, si, now)
  if not fit then say(t[2] .. ": no row in the timetable, so no fit. Arrival logged at server time " .. now .. ".") return true end
  local line = ('TRANSPORT_FITS["%s"][%d] = %d  # %s, arrival at %s, server time %d'):format(C.Flavor(), id, fit, t[2], stopName, now)
  dev.lines[#dev.lines + 1] = line
  say(line)
  if prev and now > prev.at then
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
