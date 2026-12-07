-- Farm Finder: everything a route gives, and what it is worth an hour (the engine only; it has no screen of its own
-- yet). Every number here is an ESTIMATE and is labelled so; the player's own sessions (History.lua) stay the real
-- numbers.
--   What a route passes   every spawn point within RV.CORRIDOR_YD of the route's path (or of a spot, for a spots route), from the
--                         shipped spawn data: herb and ore nodes (Panoply.GatherData, the Gathering module's own database) and the beast
--                         spots of the Skinning bands for the player's level (PanoplySuite_QuestData Skinning). Fishing pools: not in this
--                         version.
--   A lap's time          the route's REAL length at a stated travel speed, plus the time
--                         at each stop. Length: the loop's yards (a closed loop once round; an open path out and back). Speed: on foot
--                         (RV.SPEED.foot) or, once the add-on has seen this character ride (Engine/Route.lua Route:GroundSpeed above
--                         running), mounted (RV.SPEED.mount); one named number each. At a stop: a node RV.STOP_SEC_NODE (stop, gather,
--                         loot; the profession planner's SECONDS_PER_NODE is NOT used here: it already holds the ride between nodes,
--                         which the length now counts), a beast FF.KillSeconds(its level) (the guide engine's kill pace).
--                         A route with no length (a spots route: no walked line) or no stop the player works gets NO figure ("can't
--                         estimate"), never a zero, and no place in the ranking.
--   An UPPER figure       what a lap gives assumes every stop has its node (or its beast) up when you get there: the data has no respawn
--                         or share-up rate. So the figure is worded "up to N an hour" with the line under it (RV.WORDS.upperNote); never
--                         a bare "N an hour". A figure that counts skinned leather rests on RV.LEATHER_PER_SKIN, a default and not a
--                         ceiling (a skin can give more), so it is worded "about N an hour" and says what it counts (value.skinDefault).
--   Your pace             as soon as the player's own kept sessions of that route exist (History.lua H.Rate on the route id), their
--                         measured gold an hour replaces the upper figure, labelled "your pace". The ranking uses the measured figure
--                         where there is one, else the upper one, and each row says which (value.basis = "measured" | "upper").
--   Which stops count     a spawn point in our data is a place a node CAN appear, not how often it does (a Silver Vein shares its
--                         points with Tin and Iron and is far rarer), so an hour's count is estimated only for the route's OWN node
--                         kinds (the nodes it was made for) and its own beasts, and for any kind the player's own farm log measured
--                         (FF.MeasuredNode). Every other kind on the way is listed with how many spots it has on the route and NO
--                         per-hour number (row.unknown, perHour nil: "not known yet"), never a guess and never a zero.
--   What a stop gives     a node: FF.UNITS_PER_NODE of its main item (the player's own measured yield first); its other items only when
--                         the player's own farm log measured them. A beast: RV.LEATHER_PER_SKIN of its band's main leather (an estimate,
--                         said so); its band's other leathers are listed, not known yet.
--   Gold an hour          expected items an hour x the one price rule (Value.lua V.Each: the auction price after the cut, or what a
--                         vendor pays). An item with no price is listed as "no price" and left OUT of the total, never valued at zero;
--                         a total that left something out says so (value.partial); with nothing priced the total is nil, not 0. The
--                         prices' age (the oldest auction price used) is returned beside the total, with "unknown age", "vendor prices
--                         only" and the old / too-old flags (RV.AgeWords).
--   Speed                 the spawn points near a route are worked out once per route and kept (they come from shipped
--                         data that does not change while playing; RV.Reset forgets them); a box around the route skips the spawn points
--                         far from it before any distance is measured; prices are read once per item per ranking. RV.RankJob does the
--                         ranking a few routes at a time (job:Step(n)), so a page can spread it over frames. RV.work counts the work.
-- Nothing here is saved, sent or shown by itself; the Farm page reads RV.Value, RV.Rank, RV.RankJob and RV.Combos.
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local RV = {}
FF.RouteValue = RV

RV.CORRIDOR_YD = 50       -- a spawn point this near the route's path is on the route
RV.LEATHER_PER_SKIN = 1   -- leather counted for one skinned beast: a default, not measured (our data has no skinning yields), so a
                          -- figure resting on it is "about", never "up to", and says it counts this many a skin
RV.LEVEL_MARGIN = 3       -- a zone whose lowest level is more than this above yours is left out by the level filter
RV.LEVEL_BELOW = 10       -- ... and one whose highest level is more than this below yours
RV.NOT_LEARNED = -1       -- opts.skills value of a profession the character has not learned: no stop of it can be gathered
-- travel speeds, yards a second: on foot Engine/Nav.lua Nav.RUN_SPEED; mounted WoW Classic's riding mount, 60% faster than running
RV.SPEED = { foot = 7.0, mount = 11.2 }
RV.STOP_SEC_NODE = 10     -- seconds at one node: stop, the gathering cast, the loot, off again (estimate; your own pace replaces it all)
RV.WORDS = { estimate = "estimate", noPrice = "no price", upTo = "up to %s an hour", yourPace = "%s an hour (your pace)",
  upperNote = "If every stop has its node or beast when you get there. Your real pace will be lower.",
  about = "about %s an hour", skinNote = "If every beast is there when you get there, counting 1 leather a skin (our data has no skinning yields).",
  cant = "can't estimate", cantWhy = { length = "this route has no walked line to time", stops = "no stop on it you can work" },
  notKnown = "not known yet", age = "prices %s old", ageNone = "no prices yet", ageUnknown = "auction prices of unknown age",
  vendorOnly = "vendor prices only", old = "some prices are over 3 days old", stale = "some prices were too old to use",
  partial = "some items left out (no price, or not known yet)", travel = { foot = "on foot, %.1f yd a second", mount = "mounted, %.1f yd a second" },
  also = "This route also gives:" }
RV.PROFS = { Mining = true, Herbalism = true, Skinning = true }
RV.COMBOS = { { "Herbalism", "Mining" }, { "Skinning", "Mining" }, { "Skinning", "Herbalism" } }
RV.work = { points = 0, dist = 0, values = 0, geo = 0 }   -- spawn points read, distances measured, values built, routes' geometry worked out

local function PD() return Panoply.ProfData end
local function level() return (Panoply.State and Panoply.State.level) or (_G.UnitLevel and C.Readable(UnitLevel("player"))) or 1 end
function RV.Skill(prof)
  local PR = Panoply.Professions
  local ok, v = pcall(function() return PR and PR.CurrentSkill and PR:CurrentSkill(prof) end)
  return ok and tonumber(v) or nil
end

-- node name -> { prof, learn, items = { primary id, others... } } from the profession data
local nodeIndex
function RV.NodeIndex()
  if nodeIndex then return nodeIndex end
  local out = {}
  local P = PD()
  for _, prof in ipairs({ "Mining", "Herbalism" }) do
    for _, n in ipairs(P and P[prof] and P[prof].nodes or {}) do
      if n.name and type(n.oreIds) == "table" and #n.oreIds > 0 then
        out[n.name] = { prof = prof, learn = tonumber(n.learn) or 0, items = n.oreIds, name = n.name }
      end
    end
  end
  nodeIndex = out
  return out
end
local geoCache = setmetatable({}, { __mode = "k" })   -- [the route's points table] = { [corridor:closed:spots:map] = geometry }
function RV.Reset() nodeIndex = nil geoCache = setmetatable({}, { __mode = "k" }) end

-- the distance in yards from (x, y) to the route's path (pts 0..1 on map; closed: the last joins the first; spots: points only)
local function distTo(pts, x, y, w, h, closed, spots)
  local best
  local n = #pts
  if n == 0 then return nil end
  RV.work.dist = RV.work.dist + 1
  local px, py = x * w, y * h
  if spots or n == 1 then
    for _, p in ipairs(pts) do
      local d = math.sqrt((p[1] * w - px) ^ 2 + (p[2] * h - py) ^ 2)
      if not best or d < best then best = d end
    end
    return best
  end
  local legs = closed and n or n - 1
  for k = 1, legs do
    local a, b = pts[k], pts[k % n + 1]
    local ax, ay, bx, by = a[1] * w, a[2] * h, b[1] * w, b[2] * h
    local dx, dy = bx - ax, by - ay
    local L = dx * dx + dy * dy
    local t = L > 0 and math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / L)) or 0
    local d = math.sqrt((px - ax - t * dx) ^ 2 + (py - ay - t * dy) ^ 2)
    if not best or d < best then best = d end
  end
  return best
end
RV.Distance = distTo

-- the box around a route's points, grown by `pad` yards: x0, y0, x1, y1 (0..1 of the map)
local function box(pts, w, h, pad)
  local x0, y0, x1, y1 = 1, 1, 0, 0
  for _, p in ipairs(pts) do
    if p[1] < x0 then x0 = p[1] end
    if p[1] > x1 then x1 = p[1] end
    if p[2] < y0 then y0 = p[2] end
    if p[2] > y1 then y1 = p[2] end
  end
  return x0 - pad / w, y0 - pad / h, x1 + pad / w, y1 + pad / h
end

-- the length of the path in yards
function RV.Length(pts, w, h, closed)
  local n, len = #pts, 0
  for k = 1, (closed and n or n - 1) do
    local a, b = pts[k], pts[k % n + 1]
    len = len + math.sqrt(((b[1] - a[1]) * w) ^ 2 + ((b[2] - a[2]) * h) ^ 2)
  end
  return len
end

-- herb and ore spawn points near a route: { [nodeName] = count }
function RV.NodesNear(map, pts, opts)
  opts = opts or {}
  local D = Panoply.GatherData
  local w, h = C.MapSize(map)
  local out = {}
  if not (D and D.maps and w and h and pts and #pts > 0) then return out end
  local idx = RV.NodeIndex()
  local corridor = opts.corridor or RV.CORRIDOR_YD
  local x0, y0, x1, y1 = box(pts, w, h, corridor)
  for name, packed in pairs(D.maps[map] or {}) do
    if idx[name] and type(packed) == "string" then
      for i = 1, #packed - 5, 6 do
        RV.work.points = RV.work.points + 1
        local x = (tonumber(packed:sub(i, i + 2), 16) or 0) / 4095
        local y = (tonumber(packed:sub(i + 3, i + 5), 16) or 0) / 4095
        if x >= x0 and x <= x1 and y >= y0 and y <= y1 then
          local d = distTo(pts, x, y, w, h, opts.closed, opts.spots)
          if d and d <= corridor then out[name] = (out[name] or 0) + 1 end
        end
      end
    end
  end
  return out
end

-- the Skinning band for a beast level band on this map: the beast spots of the band's zone near the route, the band's leathers and the
-- beasts' level -> { { band, n, items, units, minLevel, maxLevel } }
function RV.BeastsNear(map, pts, opts)
  opts = opts or {}
  local P = PD()
  local w, h = C.MapSize(map)
  local out = {}
  if not (P and P.Skinning and w and h and pts and #pts > 0) then return out end
  local corridor = opts.corridor or RV.CORRIDOR_YD
  local x0, y0, x1, y1 = box(pts, w, h, corridor)
  for _, b in ipairs(P.Skinning.nodes or {}) do
    if type(b.oreIds) == "table" and #b.oreIds > 0 and (not opts.band or opts.band == b) then
      for _, list in ipairs({ b.zones or {}, b.hzones or {} }) do
        for _, z in ipairs(list) do
          if z.map == map and type(z.route) == "table" then
            local n = 0
            for _, p in ipairs(z.route) do
              RV.work.points = RV.work.points + 1
              if p[1] >= x0 and p[1] <= x1 and p[2] >= y0 and p[2] <= y1 then
                local d = distTo(pts, p[1], p[2], w, h, opts.closed, opts.spots)
                if d and d <= corridor then n = n + 1 end
              end
            end
            if n > 0 then out[#out + 1] = { band = b, n = n, items = b.oreIds, units = z.units or b.units, minLevel = b.minLevel, maxLevel = b.maxLevel } end
          end
        end
      end
    end
  end
  return out
end

-- what lies along a route, worked out once per route (the shipped spawn data does not change while playing): nodes, beasts, length
function RV.Geometry(R)
  local key = tostring(R.corridor or RV.CORRIDOR_YD) .. ":" .. tostring(R.closed) .. ":" .. tostring(R.spots) .. ":" .. tostring(R.map)
  local per = geoCache[R.pts]
  local g = per and per[key]
  if g then return g end
  RV.work.geo = RV.work.geo + 1
  local w, h = C.MapSize(R.map)
  g = { nodes = RV.NodesNear(R.map, R.pts, R), beasts = RV.BeastsNear(R.map, R.pts, R), w = w, h = h }
  if w and h and not R.spots and #R.pts >= 2 then
    local len = RV.Length(R.pts, w, h, R.closed)
    g.yards = R.closed and len or len * 2   -- (an open path is walked out and back)
  end
  per = per or {}
  per[key] = g
  geoCache[R.pts] = per
  return g
end

-- one item's price by the one rule -> each (copper, after the cut), channel, age (seconds, auction prices only; nil when unknown), the
-- rule's answer (old, stale) | nil, nil, nil, rule when there is no price. `memo` (optional): one ranking's prices, read once an item.
function RV.Price(item, memo)
  if memo and memo[item] then local m = memo[item] return m[1], m[2], m[3], m[4] end
  local V = FF.Value
  if not V then return nil end
  local q = V.Quote(item)
  local r = V.Rule(q)
  local each, channel, age
  if r.channel ~= "none" and (r.each or 0) > 0 then
    each, channel = r.each, r.channel
    if channel == "auction" then age = tonumber(q.age) end
  end
  if memo then memo[item] = { each, channel, age, r } end
  return each, channel, age, r
end

-- the stops of a route a player works: { kind = "node"|"beast", name, n (spots on the route), sec (seconds at a stop), prof, learn,
-- items = { { item, per (items a stop) | nil, conf } } }
local function nodeStop(name, n)
  local e = RV.NodeIndex()[name]
  local items = {}
  for i, id in ipairs(e.items) do
    local per, conf = nil, nil
    local m = FF.MeasuredNode and FF.MeasuredNode(name, id)
    if m and m.per > 0 then per, conf = m.per, "measured"
    elseif i == 1 then per, conf = FF.UNITS_PER_NODE, "estimate" end
    items[#items + 1] = { item = id, per = per, conf = conf }
  end
  local measured = FF.MeasuredNode and FF.MeasuredNode(name, e.items[1])
  return { kind = "node", name = name, n = n, sec = RV.STOP_SEC_NODE, prof = e.prof, learn = e.learn, items = items,
    measured = measured ~= nil }
end
-- the node kinds a route was made for: its own node (a node row), or the nodes whose MAIN item is the route's item (a public route)
function RV.OwnKinds(src, entry)
  local own = {}
  if src.node then own[src.node] = true end
  local item = entry and (entry.id or tonumber(entry.key))
  if item then
    for name, e in pairs(RV.NodeIndex()) do if e.items[1] == item then own[name] = true end end
  end
  return own
end
local function beastStop(b)
  local lvl = math.floor(((b.minLevel or 1) + (b.maxLevel or b.minLevel or 1)) / 2)
  local items = { { item = b.items[1], per = RV.LEATHER_PER_SKIN, conf = "estimate" } }
  for i = 2, #b.items do items[#items + 1] = { item = b.items[i] } end
  return { kind = "beast", name = b.band.name, n = b.n, sec = FF.KillSeconds(lvl, false), prof = "Skinning", learn = tonumber(b.band.learn) or 1,
    items = items, units = b.units, minLevel = b.minLevel, maxLevel = b.maxLevel }
end

-- The route of a source of the item table, as points: pts (0..1), map, closed, spots -> or nil (no map, or no usable points)
function RV.Route(s)
  if type(s) ~= "table" or not (s.map and type(s.route) == "table" and #s.route > 0) then return nil end
  for _, p in ipairs(s.route) do if type(p) ~= "table" or type(p[1]) ~= "number" or type(p[2]) ~= "number" then return nil end end
  local spots = s.routeKind == "area" or s.routeKind == "spawns"
  local closed = not spots and (s.routeKind ~= "route" or s.closed == true)
  return { map = s.map, pts = s.route, closed = closed, spots = spots }
end

-- the travel speed for a lap: opts.mounted (true/false) or what the add-on knows (a mount seen: Route:GroundSpeed above running)
-- -> "mount" | "foot", yards a second
function RV.Travel(opts)
  local mounted = opts and opts.mounted
  if mounted == nil then
    local R = Panoply.Route
    local ok, g = pcall(function() return R and R.GroundSpeed and R:GroundSpeed() end)
    mounted = ok and tonumber(g) ~= nil and g > ((R and R.RUN_SPEED) or RV.SPEED.foot) + 0.05
  end
  if mounted then return "mount", RV.SPEED.mount end
  return "foot", RV.SPEED.foot
end

-- Everything a route gives and its gold an hour. src: a source of the item table (FI.Sources). opts.profs = { [prof] = true } the
-- professions the player works (default: the source's own); opts.skills = { [prof] = skill } (default: the player's); opts.mounted;
-- opts.anySkill: every stop counts whatever the skill ("Only what I can gather" off); without it a learned profession gathers only the
-- stops its skill reaches, and one given as RV.NOT_LEARNED none (a skill the add-on does not know, nil, is not judged here: the
-- ranking's filter judges it); opts.level; opts.measured = false: the upper estimate only
-- (combos); opts.memo: prices read once (a ranking) -> {
--   stops = { stop }, lapYards, lapSeconds, travelSeconds, stopSeconds, travel ("foot"|"mount"), speed (yd/s), canEstimate, why,
--   items = { { item, perHour | nil, unknown, each, channel, value (copper an hour) | nil, noPrice, conf, prof, learn, canGather, worked,
--   spots, from } }, upper (copper an hour: the upper estimate of the priced items) | nil, measured (H.Rate) | nil,
--   gph (copper an hour: measured, else upper) | nil, basis ("measured"|"upper") | nil, partial, noPrice = { item ids },
--   age (seconds, the oldest auction price used) | nil, ageUnknown, vendorOnly, old, stale, estimate = true, skinDefault (a priced item's
--   count rests on RV.LEATHER_PER_SKIN) } | nil (no route)
function RV.Value(src, opts)
  opts = opts or {}
  local R = RV.Route(src)
  if not R then return nil end
  RV.work.values = RV.work.values + 1
  local G = RV.Geometry(R)
  local profs = opts.profs
  if not profs then
    profs = {}
    local own = src.skill and src.skill[1] or (src.type == "skin" and "Skinning") or src.prof
    if own then profs[own] = true end
  end
  local stops = {}
  local own = RV.OwnKinds(src, opts.entry)
  for name, n in pairs(G.nodes) do
    local st = nodeStop(name, n)
    st.rated = own[name] == true or st.measured
    stops[#stops + 1] = st
  end
  local lvl = opts.level or level()
  for _, b in ipairs(G.beasts) do
    -- only the band of the route's own beasts (a skinning route) or, for another route, bands within reach of the player's level
    local ownBand = src.type == "skin" and b.minLevel == src.minLevel
    local reach = (b.minLevel or 1) <= lvl + RV.LEVEL_MARGIN
    if (src.type == "skin" and ownBand) or (src.type ~= "skin" and reach) then
      local st = beastStop(b)
      st.rated = ownBand or false   -- (beasts near another route: their spots, no per-hour number)
      stops[#stops + 1] = st
    end
  end
  table.sort(stops, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
  -- what the player works: his professions, at the skill each stop needs; the time a lap spends at its stops
  local skills = opts.skills or {}
  local stopSec = 0
  for _, s in ipairs(stops) do
    local sk = skills[s.prof]
    if sk == nil then sk = RV.Skill(s.prof) end
    s.works = profs[s.prof] == true
    -- (a profession not learned gathers nothing, unless the player asked for every stop whatever the skill)
    if opts.anySkill or sk == nil then s.canGather = true else s.canGather = sk >= (s.learn or 0) end
    if s.works and s.canGather and s.rated then stopSec = stopSec + s.n * s.sec end
  end
  local travel, speed = RV.Travel(opts)
  local out = { stops = stops, items = {}, noPrice = {}, estimate = true, map = R.map, lapYards = G.yards, travel = travel, speed = speed,
    stopSeconds = stopSec }
  if not G.yards or G.yards <= 0 then out.why = "length"
  elseif stopSec <= 0 then out.why = "stops"
  else
    out.travelSeconds = G.yards / speed
    out.lapSeconds = out.travelSeconds + stopSec
    out.canEstimate = true
  end
  local lap = out.lapSeconds
  local seen = {}
  for _, s in ipairs(stops) do
    for _, it in ipairs(s.items) do
      local row = seen[it.item]
      if not row then
        row = { item = it.item, prof = s.prof, learn = s.learn, canGather = s.canGather, works = s.works, conf = it.conf, from = {}, spots = 0 }
        seen[it.item] = row
        out.items[#out.items + 1] = row
      end
      row.from[#row.from + 1] = s.name
      row.spots = row.spots + s.n
      if s.works and s.canGather then row.worked = true end
      if s.works and s.canGather and s.rated and lap and it.per then
        row.perHour = (row.perHour or 0) + it.per * s.n * 3600 / lap
        if it.conf == "measured" then row.conf = "measured" end
        if s.kind == "beast" and it.conf == "estimate" then row.skinDefault = true end
      end
    end
  end
  local upper, auctionUsed, vendorUsed
  for _, row in ipairs(out.items) do
    row.unknown = row.perHour == nil or nil   -- (listed with its spots: no per-hour number, never a zero)
    local each, channel, age, rule = RV.Price(row.item, opts.memo)
    row.each, row.channel = each, channel
    if rule and rule.stale then out.stale = true end
    if not each then
      row.noPrice = true
      out.noPrice[#out.noPrice + 1] = row.item
    elseif row.perHour then
      row.value = math.floor(row.perHour * each)
      upper = (upper or 0) + row.value
      if row.skinDefault then out.skinDefault = true end
      if channel == "auction" then
        auctionUsed = true
        if rule and rule.old then out.old = true end
        if age then
          if not out.age or age > out.age then out.age = age end
        else out.ageUnknown = true end
      else vendorUsed = true end
    end
    if row.worked and (row.noPrice or row.unknown) then out.partial = true end
  end
  out.upper = upper
  out.vendorOnly = (vendorUsed and not auctionUsed) or nil
  if opts.measured ~= false then
    local H = FF.History
    local rate = H and H.Rate and src.routeID and H.Rate(src.routeID)
    if rate then out.measured = rate end
  end
  if out.measured then out.gph, out.basis = out.measured.perHour, "measured"
  elseif upper then out.gph, out.basis = upper, "upper" end
  table.sort(out.items, function(a, b)
    if (a.perHour ~= nil) ~= (b.perHour ~= nil) then return a.perHour ~= nil end
    if (a.value or 0) ~= (b.value or 0) then return (a.value or 0) > (b.value or 0) end
    return a.item < b.item
  end)
  return out
end

-- The figure in words: "up to 1g 20s an hour" / "1g 5s an hour (your pace)" / "can't estimate" / "no price", and the line under it
-- (the upper figure's note, or why there is none) | nil
function RV.Figure(v)
  local W = RV.WORDS
  if not v then return W.cant, nil end
  if v.basis == "measured" then return W.yourPace:format(FF.Money(v.gph) or "0"), nil end
  if v.basis == "upper" and v.skinDefault then return W.about:format(FF.Money(v.gph)), W.skinNote end
  if v.basis == "upper" then return W.upTo:format(FF.Money(v.gph)), W.upperNote end
  if not v.canEstimate then return W.cant, W.cantWhy[v.why or "length"] end
  return W.noPrice, nil
end
-- "mounted, 11.2 yd a second"
function RV.TravelWords(v)
  local kind = (v and v.travel) or "foot"
  return RV.WORDS.travel[kind]:format((v and v.speed) or RV.SPEED[kind])
end

-- "This route also gives": the items of a route other than `item`, each with its expected count an hour (nil: listed, not known yet)
function RV.AlsoGives(src, item, opts)
  opts = opts or {}
  opts.entry = opts.entry or (FF.Items and FF.Items.Get and FF.Items.Get(item))
  local v = RV.Value(src, opts)
  local out = {}
  for _, row in ipairs(v and v.items or {}) do if row.item ~= item then out[#out + 1] = row end end
  return out, v
end

-- the routes of the item table (one per route id): { { src, entry } }; prof = one profession's routes (nil: all three). A source with
-- no map or no usable points is left out.
function RV.Routes(prof)
  local FI = FF.Items
  local db = FI and FI.Build and FI.Build()
  local out, seen = {}, {}
  for _, e in pairs(db and db.items or {}) do
    for _, s in ipairs(e.sources or {}) do
      local p = s.skill and s.skill[1]
      if s.routeID and RV.PROFS[p] and (not prof or p == prof) and not seen[s.routeID] and RV.Route(s) then
        -- (one route once: public guides list the same path under each ore it gives)
        local sig = tostring(s.map) .. ":" .. #s.route .. ":" .. tostring(s.route[1][1]) .. ":" .. tostring(s.route[1][2]) .. ":" .. tostring(p)
        if not seen[sig] then
          seen[s.routeID], seen[sig] = true, true
          out[#out + 1] = { src = s, entry = e }
        end
      end
    end
  end
  table.sort(out, function(a, b) return tostring(a.src.routeID) < tostring(b.src.routeID) end)
  return out
end

-- a route's level band: its own, else its zone's (DataCheck.lua DC.ZONES: { min, max, side, continent })
function RV.Levels(s)
  if s.minLevel then return s.minLevel, s.maxLevel or s.minLevel end
  local DC = FF.DataCheck
  local z = DC and DC.ZONES and DC.ZONES[s.map]
  if z then return z[1], z[2] end
  return nil
end

-- the skill a route needs: its own, or the highest the nodes it was made for need (a public route names no skill of its own)
function RV.SkillNeeded(s, entry)
  local need = (s.skill and tonumber(s.skill[2])) or 0
  local idx = RV.NodeIndex()
  for name in pairs(RV.OwnKinds(s, entry)) do
    local e = idx[name]
    if e and e.learn > need then need = e.learn end
  end
  return need
end

-- the level filter: the route's zone is within reach (lowest level at most LEVEL_MARGIN above yours) and not far below you (highest
-- level at most LEVEL_BELOW below yours)
function RV.LevelOK(s, lvl)
  local lo, hi = RV.Levels(s)
  if not lo then return false end
  return lo <= lvl + RV.LEVEL_MARGIN and (hi or lo) >= lvl - RV.LEVEL_BELOW
end

local function byFigure(a, b)
  local ga, gb = a.value.gph, b.value.gph
  if (ga ~= nil) ~= (gb ~= nil) then return ga ~= nil end
  if ga and gb and ga ~= gb then return ga > gb end
  return tostring(a.src.routeID) < tostring(b.src.routeID)
end

-- The routes of a profession ranked by gold an hour FOR THE PLAYER, a few at a time. opts.skillFilter (default true): only routes
-- whose skill the player has, and only the stops that skill reaches (a profession not learned: none, and the result says noProfession);
-- false: every route and every stop on it, whatever the skill (RV.Value opts.anySkill); opts.levelFilter (default
-- true): RV.LevelOK; opts.skills, opts.level, opts.mounted. -> job: job:Step(n) works n more routes (all when n is nil) and returns
-- true when done; job.result (when done) = { { src, entry, value = RV.Value } } ranked: a figure first (measured, else the upper one)
-- by gold an hour, then the routes with nothing priced; result.cant = the routes with no figure (no length, no stop: not ranked);
-- result.noProfession = true when the player has not learned it.
function RV.RankJob(prof, opts)
  opts = opts or {}
  local job = { routes = RV.Routes(prof), i = 0, ranked = {}, cant = {}, memo = {} }
  local lvl = opts.level or level()
  local sk = (opts.skills or {})[prof] or RV.Skill(prof)
  if sk == nil then job.noProfession = true end
  local any = opts.skillFilter == false
  local skills = opts.skills or (sk and { [prof] = sk }) or nil
  function job:Step(n)
    local stop = math.min(n and (self.i + n) or #self.routes, #self.routes)
    while self.i < stop do
      self.i = self.i + 1
      local r = self.routes[self.i]
      local s = r.src
      local okSkill = any or (sk ~= nil and sk >= RV.SkillNeeded(s, r.entry))
      local okLevel = opts.levelFilter == false or RV.LevelOK(s, lvl)
      if okSkill and okLevel then
        local v = RV.Value(s, { profs = { [prof] = true }, skills = skills, anySkill = any, entry = r.entry, mounted = opts.mounted, level = lvl,
          memo = self.memo })
        if v and (v.gph or v.canEstimate) then self.ranked[#self.ranked + 1] = { src = s, entry = r.entry, value = v }
        elseif v then self.cant[#self.cant + 1] = { src = s, entry = r.entry, value = v } end
      end
    end
    if self.i >= #self.routes and not self.result then
      table.sort(self.ranked, byFigure)
      self.result = self.ranked
      self.result.cant, self.result.noProfession = self.cant, self.noProfession
    end
    return self.result ~= nil
  end
  return job
end
function RV.Rank(prof, opts)
  local job = RV.RankJob(prof, opts)
  job:Step()
  return job.result
end

-- Two gathering professions on one loop: every route of either profession that passes stops of BOTH, with the combined UPPER estimate
-- (a player's measured pace is of one profession's farm, so it is not used here). opts.skills, opts.anySkill as RV.Value: a profession
-- not learned (RV.NOT_LEARNED) gathers nothing unless opts.anySkill, so a loop needs stops of both the character can work. -> { { src, entry, value (both
-- professions worked), single (the route's own profession only), prof, second, extra | nil, noGain | nil, secondUnknown } }. extra: how
-- much more an hour the loop gives with both than with the route's own profession alone, always above 0. noGain = true when working both
-- gives no more (the second's stops slow the lap more than its items add). Both are nil while the second profession's kinds on the loop
-- are not known yet (secondUnknown = true) or nothing is priced.
function RV.Combos(profA, profB, opts)
  opts = opts or {}
  local lvl = opts.level or level()
  local out = {}
  local memo = {}
  local skills = opts.skills
  if not opts.anySkill then
    skills = {}
    for p, v in pairs(opts.skills or {}) do skills[p] = v end
    for _, p in ipairs({ profA, profB }) do
      if skills[p] == nil then skills[p] = RV.Skill(p) or RV.NOT_LEARNED end
    end
  end
  for _, prof in ipairs({ profA, profB }) do
    local second = prof == profA and profB or profA
    for _, r in ipairs(RV.Routes(prof)) do
      local s = r.src
      if opts.levelFilter == false or RV.LevelOK(s, lvl) then
        local both = RV.Value(s, { profs = { [profA] = true, [profB] = true }, skills = skills, anySkill = opts.anySkill, entry = r.entry, measured = false,
          mounted = opts.mounted, level = lvl, memo = memo })
        if both then
          local has = {}
          for _, st in ipairs(both.stops) do if st.canGather then has[st.prof] = true end end
          if has[profA] and has[profB] then
            local single = RV.Value(s, { profs = { [prof] = true }, skills = skills, anySkill = opts.anySkill, entry = r.entry, measured = false,
              mounted = opts.mounted, level = lvl, memo = memo })
            local known = false
            for _, row in ipairs(both.items) do if row.prof == second and row.value then known = true end end
            local c = { src = s, entry = r.entry, value = both, single = single, prof = prof, second = second }
            if known and both.upper then
              local more = both.upper - ((single and single.upper) or 0)
              if more > 0 then c.extra = more else c.noGain = true end
            else c.secondUnknown = (not known) or nil end
            out[#out + 1] = c
          end
        end
      end
    end
  end
  table.sort(out, byFigure)
  return out
end

local function ageText(age)
  local m = math.floor(age / 60)
  local t
  if m < 60 then t = ("%d min"):format(m)
  elseif m < 48 * 60 then t = ("%d h"):format(math.floor(m / 60))
  else t = ("%d days"):format(math.floor(m / 1440)) end
  return RV.WORDS.age:format(t)
end
-- The prices' words. A number: "prices 3 h old". A value (RV.Value): its auction prices' age, "auction prices of unknown age",
-- "vendor prices only" or "no prices yet", then the old / too-old notes ("prices 4 days old; some prices are over 3 days old").
function RV.AgeWords(v)
  local W = RV.WORDS
  if type(v) == "number" then return ageText(v) end
  if type(v) ~= "table" then return W.ageNone end
  local t
  if v.age then t = ageText(v.age)
  elseif v.ageUnknown then t = W.ageUnknown
  elseif v.vendorOnly then t = W.vendorOnly
  else t = W.ageNone end
  if v.old then t = t .. "; " .. W.old end
  if v.stale then t = t .. "; " .. W.stale end
  return t
end
