-- Farm Finder: the loop builder for node areas. A loop through the places a herb or ore of one kind can stand on one map,
-- made from what Panoply already knows: the player's own recorded nodes (Modules/Gathering, kept per map, own and partner) and the
-- starter spawn points shipped in PanoplySuite_QuestData (Classic 1.12 data: on WoW Forever its points are labelled "Classic's old
-- data", and a point the player has recorded themselves counts as theirs).
--   1. same place, one point: points within MERGE_YARDS (15, as the Gathering module merges) are one; never by spawn id
--   2. clusters: points within CLUSTER_YARDS of a stop join it; the stop sits at their middle and counts them
--   3. the loop: nearest neighbour from the stop nearest the player, then 2-opt (reverse a stretch when that makes the loop shorter)
--   4. the route check's safe fixes (DataCheck.lua DC.FixRoute): stops closer than 80 yd made one, the loop re-ordered
--      when it crosses itself or a clearly shorter one exists. job.raw keeps the loop as built (the route check's verdicts are keyed by it)
-- The work runs in slices of at most SLICE steps, one slice a frame (C_Timer.After(0)), so no frame stutters; Loop.Job(...):Step(n) is
-- the slice. A spot picked lately is skipped for the time the player's own returns say it takes to come back (Log.lua
-- FF.LearnedInterval), else the Gathering module's own REVISIT_SECONDS. Layers are never detected or chosen.
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local Loop = {}
FF.Loop = Loop

Loop.MERGE_YARDS = 15
Loop.CLUSTER_YARDS = 60
Loop.SLICE = 400          -- steps a frame: a distance or a 2-opt comparison is one step
Loop.MAX_STOPS = 60       -- a loop longer than this keeps the stops with the most points

local sqrt, floor = math.sqrt, math.floor

local function sizeOf(map)
  -- (`C.MapSize and C.MapSize(map)` kept only the width, so every map fell back to 1000 x 1000 and the
  -- loop's yards, its 15 yd merge and 60 yd clusters were thousandths of the map, not yards)
  local w, h
  if C.MapSize then w, h = C.MapSize(map) end
  if w and h and w > 0 and h > 0 then return w, h end
  return 1000, 1000   -- a map whose size the client does not tell: distances in thousandths of it (the order still holds)
end

-- The points of one node kind on a map: { { x, y, own = true | nil } } (0..1). kind: a node name ("Copper Vein") or a type ("ore").
function Loop.Points(map, kind)
  local out = {}
  local G = Panoply.Gathering
  if G and G.MapNodes and Panoply.db and Panoply.db.gatherNodes then
    for _, n in ipairs(G:MapNodes(map)) do
      if n[2] == kind or n[1] == kind then out[#out + 1] = { x = n[3], y = n[4], own = true } end
    end
  end
  -- the starter data, on either game (the Gathering module draws it on Classic only; here it is a loop's starting point and says so)
  local D = Panoply.GatherData
  local packed = D and D.maps and D.maps[map] and D.maps[map][kind]
  -- WoW Forever redrew some zone maps (Mulgore, Redridge, Eastern Plaguelands): the same world point has another place on them
  local DB = rawget(_G, "PanoplySuiteQuestData")
  local rects = C.IsForever and C.IsForever() and type(DB) == "table" and DB.Reproject and DB.foreverRects
  if not (rects and rects[map]) then rects = nil end
  if type(packed) == "string" then
    for i = 1, #packed - 5, 6 do
      local x = tonumber(packed:sub(i, i + 2), 16)
      local y = tonumber(packed:sub(i + 3, i + 5), 16)
      if x and y then
        x, y = x / 4095, y / 4095
        if rects then x, y = DB.Reproject(map, x, y, rects) end   -- (nil: the point lies outside the zone's Forever map)
        if x and y then out[#out + 1] = { x = x, y = y } end
      end
    end
  end
  return out
end

local function d(w, h, a, b) return sqrt(((a.x - b.x) * w) ^ 2 + ((a.y - b.y) * h) ^ 2) end

-- A job: Loop.Job(map, points, start) -> job; job:Step(budget) -> true when the loop is done; job.stops (in loop order) and job.length
-- (yards) once done. start: { x, y } the player's place on that map, or nil.
function Loop.Job(map, points, start)
  local w, h = sizeOf(map)
  local job = { map = map, phase = "merge", i = 1, steps = 0, slices = 0, pts = points or {}, uniq = {}, stops = {}, w = w, h = h, start = start }

  function job:Done() return self.phase == "done" end

  local function spend(budget) job.steps = job.steps + 1 return job.steps < budget end

  function job:Step(budget)
    budget = budget or Loop.SLICE
    self.steps = 0
    self.slices = self.slices + 1
    while self.phase ~= "done" do
      if self.phase == "merge" then
        while self.i <= #self.pts do
          local p = self.pts[self.i]
          local same
          local j = self.j or 1
          while j <= #self.uniq do
            local u = self.uniq[j]
            j = j + 1
            if d(w, h, u, p) <= Loop.MERGE_YARDS then same = u break end
            if not spend(budget) then self.j = j return false end
          end
          self.j = nil
          if same then same.own = same.own or p.own
          else self.uniq[#self.uniq + 1] = { x = p.x, y = p.y, own = p.own } end
          self.i = self.i + 1
        end
        self.phase, self.i = "cluster", 1
      elseif self.phase == "cluster" then
        while self.i <= #self.uniq do
          local p = self.uniq[self.i]
          local best, bd = self.best, self.bd
          local j = self.j or 1
          while j <= #self.stops do
            local s = self.stops[j]
            j = j + 1
            local dd = d(w, h, s, p)
            if dd <= Loop.CLUSTER_YARDS and (not bd or dd < bd) then best, bd = s, dd end
            if not spend(budget) then self.j, self.best, self.bd = j, best, bd return false end
          end
          self.j, self.best, self.bd = nil, nil, nil
          if best then
            best.sx, best.sy, best.n = best.sx + p.x, best.sy + p.y, best.n + 1
            best.x, best.y = best.sx / best.n, best.sy / best.n
            best.own = best.own or p.own
          else
            self.stops[#self.stops + 1] = { x = p.x, y = p.y, sx = p.x, sy = p.y, n = 1, own = p.own }
          end
          self.i = self.i + 1
        end
        if #self.stops > Loop.MAX_STOPS then
          table.sort(self.stops, function(a, b) return a.n > b.n end)
          for k = #self.stops, Loop.MAX_STOPS + 1, -1 do self.stops[k] = nil end
        end
        self.phase, self.i = "nearest", 1
        self.tour, self.left = {}, {}
        for k, s in ipairs(self.stops) do self.left[k] = s end
      elseif self.phase == "nearest" then
        if #self.left == 0 then
          self.phase, self.a, self.b, self.improved = "twoopt", 1, 3, false
        else
          local from = self.tour[#self.tour] or self.start
          local pick, bd = self.pick or 1, self.bd
          if from then
            local k = self.j or 1
            while k <= #self.left do
              local dd = d(w, h, from, self.left[k])
              if not bd or dd < bd then pick, bd = k, dd end
              k = k + 1
              if not spend(budget) then self.j, self.pick, self.bd = k, pick, bd return false end
            end
          end
          self.j, self.pick, self.bd = nil, nil, nil
          self.tour[#self.tour + 1] = table.remove(self.left, pick)
        end
      elseif self.phase == "twoopt" then
        local t, n = self.tour, #self.tour
        if n < 4 then self.phase = "finish"
        else
          while self.a <= n - 2 do
            while self.b <= n do
              local a, b = self.a, self.b
              local an, bn = a + 1, (b % n) + 1
              if bn ~= a then
                local delta = d(w, h, t[a], t[b]) + d(w, h, t[an], t[bn]) - d(w, h, t[a], t[an]) - d(w, h, t[b], t[bn])
                if delta < -0.01 then
                  local i, j = an, b
                  while i < j do t[i], t[j] = t[j], t[i] i, j = i + 1, j - 1 end
                  self.improved = true
                end
              end
              self.b = self.b + 1
              if not spend(budget) then return false end
            end
            self.a = self.a + 1
            self.b = self.a + 2
          end
          if self.improved and (self.passes or 0) < 20 then
            self.passes = (self.passes or 0) + 1
            self.a, self.b, self.improved = 1, 3, false
          else
            self.phase = "finish"
          end
        end
      elseif self.phase == "finish" then
        -- the loop as built is kept (job.raw: the route check's verdict for it is keyed by it, DataCheck.lua DC.RouteVerdict "loop"),
        -- then the route check's safe fixes (DC.FixRoute): stops closer than DC.ROUTE.MERGE_YARDS made one, and the loop re-ordered when
        -- it crosses itself or a clearly shorter one exists. job.stops are the fixed stops; job.merges and job.reordered say what changed.
        self.raw = self.tour
        local DC = FF.DataCheck
        if DC and DC.FixRoute and #self.tour >= 2 then
          local pts = {}
          for k, s in ipairs(self.tour) do pts[k] = { s.x, s.y, s.n or 1, own = s.own } end
          local fixed, info = DC.FixRoute(w, h, pts)
          local out = {}
          for k, p in ipairs(fixed) do out[k] = { x = p[1], y = p[2], n = p[3], own = p.own } end
          self.stops, self.merges, self.reordered = out, info.merges, info.reordered
        else
          self.stops = self.tour
        end
        local len = 0
        for k = 1, #self.stops do len = len + d(w, h, self.stops[k], self.stops[(k % #self.stops) + 1]) end
        self.length = #self.stops > 1 and len or 0
        self.phase = "done"
      end
    end
    return true
  end
  return job
end

-- Runs a job one slice a frame until it is done, then calls done(job). Returns the job.
function Loop.Run(job, done)
  local function slice()
    if job:Step(Loop.SLICE) then
      if done then done(job) end
    else
      C.After(0, slice)
    end
  end
  C.After(0, slice)
  return job
end

-- The loop length in yards, for the tests and the step's note
function Loop.Length(map, stops)
  local w, h = sizeOf(map)
  local len = 0
  for k = 1, #stops do len = len + d(w, h, stops[k], stops[(k % #stops) + 1]) end
  return len
end

-- Is this stop to be skipped now (picked lately, by the player's own returns or the Gathering module's revisit time)? t and the
-- picks are the wall clock (time()). Not wired into the guide (M5): no player text promises it.
function Loop.Skip(map, stop, t)
  local last = FF.LastPicked and FF.LastPicked(map, stop.x, stop.y)
  if not last then return false end
  local G = Panoply.Gathering
  local wait = (FF.LearnedInterval and FF.LearnedInterval(map, stop.x, stop.y)) or (G and G.REVISIT_SECONDS) or 300
  return (t or (_G.time and _G.time()) or os.time()) - last < wait
end

-- Whether a loop has any point of the player's own (its label: "measured by you" when it has, else "Classic's old data" on Forever)
function Loop.Own(stops)
  for _, s in ipairs(stops or {}) do if s.own then return true end end
  return false
end
