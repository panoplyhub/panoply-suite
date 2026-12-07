-- Farm Finder: the walked path of a farm session, for the player's opt-in sharing (the add-on side only: the
-- add-on never sends anything, an add-on cannot go online. Panoply Hub on the player's computer reads the saved file and, only with
-- this switch on, may send it; the Hub shows what would be sent first and lets the player delete it).
-- The switch is its OWN, separate from "Share anonymous farm counts" (History.lua), which promises "never where in the zone you were"
-- (a path is exactly that). OFF unless the player turns it on; off, NOTHING is recorded, and turning it off deletes what was kept.
-- Saved data, NEW keys only (nothing renamed, moved or cleared), per character:
--   PanoplySuiteCharDB.farmPathShare = true          the player's own choice (absent = off; no default sets it)
--   PanoplySuiteCharDB.farmPaths = { v = 1, seq = n, list = { path, ... } }   the newest PR.MAX_PATHS finished paths, oldest first
--     path = { n (its number, counting up; NOT a time), item (item id or nil), route (the farm's route id, a string such as
--              "skin:21-25:1437", or nil), map (the zone's map id), zone (the zone's name), yards (the length walked, whole yards),
--              pieces = { { x1, y1, x2, y2, ... }, ... } }
--     x, y: whole numbers 0..10000 on the zone's map (map fraction x 10000); a piece ends where the path jumps (a flight, a loading
--     screen, a ride over PR.JUMP_YD in one tick) or leaves the map; points are thinned: one each PR.STEP_YD walked at least.
--     Limits: PR.MAX_POINTS points in one path (beyond it every second point is dropped and the step doubles), PR.MAX_PATHS paths kept,
--     a path with fewer than PR.MIN_POINTS points or shorter than PR.MIN_YARDS is not kept. Never kept: name, realm, character, guild,
--     the time of day or any clock time.
--   The session being recorded: PanoplySuiteCharDB.farmSession.path (the same shape, while the farm runs; a /reload keeps it).
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local PR = {}
FF.PathRecord = PR

PR.STEP_YD = 20        -- a point is kept when the player is this far from the last kept one
PR.JUMP_YD = 120       -- further than this in one tick: a jump (not walked); a new piece starts
PR.MAX_POINTS = 600
PR.MAX_PIECES = 300    -- at most this many pieces; the oldest goes first (the Hub's reader refuses more than 300)
PR.MAX_PATHS = 20
PR.MIN_POINTS = 5
PR.MIN_YARDS = 100
PR.SCALE = 10000
PR.TITLE = "Share the paths I walk while farming"
PR.TEXT = "Off unless you turn it on. When it is on, Panoply keeps the path you walk while a farm runs: a line of points on the zone's "
  .. "map, the zone and the farm. Panoply Hub on your computer may send it to us. Never your name, realm, character, guild or the time "
  .. "of day. We use the paths to make the farm routes, and the way to them, better for everyone. Panoply Hub shows you exactly what "
  .. "would be sent before anything goes, and you can delete it there. This is separate from Share anonymous farm counts."
PR.ON, PR.OFF = "Path sharing is on for this character.", "Path sharing is off. Nothing is kept."
PR.OFF_NOTE = "Turning it off deletes every path kept so far."   -- (under the switch on the Farm page)

function PR.On()
  local c = Panoply.cdb
  return c ~= nil and c.farmPathShare == true
end
-- the switch: on keeps paths from the next tick; off keeps nothing more and deletes what was kept (sent or not: the Hub has its copy)
function PR.SetOn(on)
  local c = Panoply.cdb
  if not c then return false end
  c.farmPathShare = on and true or nil
  if not on then
    c.farmPaths = nil
    local st = c.farmSession
    if type(st) == "table" then st.path = nil end
  end
  Panoply:Fire("FARM_SESSION_CHANGED")
  return true
end

function PR.Store(make)
  local c = Panoply.cdb
  if not c then return nil end
  if type(c.farmPaths) ~= "table" then
    if not make then return nil end
    c.farmPaths = { v = 1, seq = 0, list = {} }
  end
  local s = c.farmPaths
  if type(s.list) ~= "table" then s.list = {} end
  s.seq = tonumber(s.seq) or #s.list
  return s
end
function PR.List() local s = PR.Store(false) return s and s.list or {} end
-- delete one kept path (its number) or all of them (nil)
function PR.Delete(n)
  local s = PR.Store(false)
  if not s then return 0 end
  if n == nil then local k = #s.list s.list = {} return k end
  for i = #s.list, 1, -1 do if s.list[i].n == n then table.remove(s.list, i) return 1 end end
  return 0
end

local function yardsBetween(map, ax, ay, bx, by)
  local w, h = C.MapSize(map)
  if not (w and h and w > 0 and h > 0) then return nil end
  return math.sqrt(((bx - ax) / PR.SCALE * w) ^ 2 + ((by - ay) / PR.SCALE * h) ^ 2)
end

-- the oldest piece goes (its points and the yards walked in it with it); never the piece being walked
local function dropOldest(path)
  if #path.pieces <= 1 then return false end
  local piece = table.remove(path.pieces, 1)
  local yd = type(path.py) == "table" and table.remove(path.py, 1) or 0
  path.points = (path.points or 0) - #piece / 2
  path.yards = math.max(0, (path.yards or 0) - (yd or 0))
  return true
end
-- every second point of each piece dropped (the ends kept), so a long session stays within MAX_POINTS. A piece of 2 points or fewer
-- cannot shrink (so a path of many tiny pieces is not halved on every point with its step doubled each time while staying above
-- the limit): the step doubles only when halving freed points, and while it is still over the limit the oldest pieces go.
local function halve(path)
  local total, freed = 0, false
  for _, piece in ipairs(path.pieces) do
    local n = #piece / 2
    if n > 2 then
      local keep = {}
      for i = 1, n do
        if i % 2 == 1 or i == n then keep[#keep + 1] = piece[2 * i - 1] keep[#keep + 1] = piece[2 * i] end
      end
      for i = #piece, 1, -1 do piece[i] = nil end
      for i, v in ipairs(keep) do piece[i] = v end
      freed = true
    end
    total = total + #piece / 2
  end
  path.points = total
  if freed then path.step = (path.step or PR.STEP_YD) * 2 end
  while path.points > PR.MAX_POINTS and dropOldest(path) do end
end
-- a new piece (after a cut or a jump): a last piece of fewer than 2 points is no line, so it is used again instead
local function newPiece(p)
  if type(p.py) ~= "table" then p.py = {} end
  local last = p.pieces[#p.pieces]
  if last and #last < 4 then
    p.points = (p.points or 0) - #last / 2
    for i = #last, 1, -1 do last[i] = nil end
    p.py[#p.pieces] = 0
    return last
  end
  local piece = {}
  p.pieces[#p.pieces + 1] = piece
  p.py[#p.pieces] = 0
  while #p.pieces > PR.MAX_PIECES and dropOldest(p) do end
  return piece
end

-- One tick of a running farm (Session.lua S:OnTick): the player's place, thinned, into the session's path. Nothing while the switch is
-- off, while paused (away or idle), on a flight, or with no place (an instance). -> true when a point was kept
function PR.Tick(st)
  if not (PR.On() and type(st) == "table" and st.on) then return false end
  if st.paused then return false end
  if C.OnTaxi and C.OnTaxi() then if st.path then st.path.cut = true end return false end
  local m, x, y = C.GetPlayerPos()
  if not (m and x and y) then if st.path then st.path.cut = true end return false end
  local X, Y = math.floor(x * PR.SCALE + 0.5), math.floor(y * PR.SCALE + 0.5)
  local p = st.path
  if type(p) ~= "table" or p.map ~= m then
    -- a path is one zone: a farm that moves to another zone starts again there (the first zone's path is kept if long enough)
    if type(p) == "table" then PR.Keep(st) end
    p = { map = m, pieces = {}, py = {}, points = 0, yards = 0, step = PR.STEP_YD }
    st.path = p
  end
  if type(p.py) ~= "table" then p.py = {} end   -- (a path saved before the yards were kept per piece)
  local piece = p.pieces[#p.pieces]
  if not piece or p.cut then
    piece = newPiece(p)
    p.cut = nil
  end
  local n = #piece
  if n >= 2 then
    local d = yardsBetween(m, piece[n - 1], piece[n], X, Y)
    if not d then return false end
    if d > PR.JUMP_YD then
      piece = newPiece(p)
    elseif d < (p.step or PR.STEP_YD) then
      return false
    else
      p.yards = (p.yards or 0) + d
      p.py[#p.pieces] = (p.py[#p.pieces] or 0) + d
    end
  end
  piece[#piece + 1] = X
  piece[#piece + 1] = Y
  p.points = (p.points or 0) + 1
  if p.points > PR.MAX_POINTS then halve(p) end
  return true
end

-- The session's path into the kept list (at Stop farming, a new farm, or a zone change), when the switch is on and it is long enough.
-- -> the kept path | nil
function PR.Keep(st)
  local p = type(st) == "table" and st.path or nil
  if type(st) == "table" then st.path = nil end
  if not (PR.On() and type(p) == "table") then return nil end
  local pieces = {}
  local points, yards = 0, 0
  local perPiece = type(p.py) == "table" and #p.py == #(p.pieces or {})
  for i, piece in ipairs(p.pieces or {}) do
    if #piece >= 4 then
      pieces[#pieces + 1] = piece
      points = points + #piece / 2
      if perPiece then yards = yards + (tonumber(p.py[i]) or 0) end
    end
  end
  if not perPiece then yards = p.yards or 0 end   -- (a path saved before the yards were kept per piece)
  while #pieces > PR.MAX_PIECES do points = points - #table.remove(pieces, 1) / 2 end
  if points < PR.MIN_POINTS or yards < PR.MIN_YARDS then return nil end
  local s = PR.Store(true)
  s.seq = s.seq + 1
  local rec = { n = s.seq, item = tonumber(st.item), route = type(st.key) == "string" and st.key:sub(1, 80) or nil, map = p.map,
    zone = C.MapName and C.MapName(p.map) or nil, yards = math.floor(yards + 0.5), pieces = pieces }
  s.list[#s.list + 1] = rec
  while #s.list > PR.MAX_PATHS do table.remove(s.list, 1) end
  return rec
end

-- "What would be sent": the kept paths in plain words, one line each (the Farm page's view; the Hub shows its own)
function PR.Lines()
  local out = {}
  for _, r in ipairs(PR.List()) do
    local pts = 0
    for _, piece in ipairs(r.pieces or {}) do pts = pts + #piece / 2 end
    out[#out + 1] = ("%s · %s · %d yd walked, %d points"):format(r.zone or ("map " .. tostring(r.map)),
      r.item and FF.ItemName(r.item) or "farming", r.yards or 0, pts)
  end
  return out
end

-- a farm that stops keeps its path (the session's state is still bound when FARM_SESSION_CHANGED fires after Stop)
Panoply:Listen("FARM_SESSION_CHANGED", function()
  local S = FF.Session
  local st = S and S.last
  if S and not S.on and type(st) == "table" and st.path then PR.Keep(st) end
end)
