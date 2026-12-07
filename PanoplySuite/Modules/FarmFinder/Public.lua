-- Farm Finder: public farming routes and farming spots (PanoplySuiteQuestData.PublicRoutes, Gathering/PublicRoutes.lua, written by
-- tools/build_public_routes.py). Each was traced from the route picture of a public farming guide, matched to the game's zone map and
-- checked by eye, or is a guide's own list of stops (wowfdb.com); all are places on the WoW Forever zone maps. The site is credited in
-- NOTICE.md and named on the screen ("Route from <site>").
--   kind "route"  a line to walk: one or more pieces (a guide drawn in pieces stays in pieces: never joined), each a loop or an open path
--   kind "area"   marked spots: a centre and a radius each
-- Each guide says the game it was made for (game = "forever" | "classic"). The guides made for the game being played come first; a guide
-- made for the other game shows only where there is none, and says so ("Classic route from <site>").
-- Pub.For(itemID, map) -> the one public guide for that item on that map, or nil:
--   { kind, site, page, group, game, other = true when made for the other game, pieces = { { pts = { {x, y} } (0..1), loop = bool } }, points = { {x, y} } (every piece, in order),
--     radii = { r } (areas: 0..1 of the map's width, one per point), closed = bool (one looping piece) }
-- A route beats an area; among routes the longest drawing wins; the spots of every area for the item on the map are kept together.
-- Pub.Maps(itemID) -> { [map] = true } the maps an item has a public guide on (a WoW Forever-only zone has no row of our data, so
-- Items.lua makes one from this).
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local Pub = {}
FF.Public = Pub

Pub.WORDS = { route = "Route from %s", area = "Spots from %s", spawns = "Spawn map",
  walk = "Spots from %s, our order", walkArea = "Area from %s, our Classic stops", walkAreaWide = "Near an area from %s, our Classic stops", walkSource = "Beast places from a public guide by %s. The order and the path are ours, walked on our walking maps.",
  walkGrow = "Places from a public guide by %s. The order and the path are ours, walked on our walking maps.",
  walkOther = "Classic area from %s, our Classic stops", walkOtherSpots = "Classic spots from %s, our order", walkOwn = "Classic places, our order",
  walkOwnSource = "Our own Classic places; no guide for this zone yet. The order and the path are ours, walked on our walking maps.",
  walkCircle = "Place marked by a public guide by %s. The order and the path are ours, through our Classic spawn places there.",
  walkWide = "Place marked by a public guide by %s. The order and the path are ours, through our Classic beast places there and near it.",
  side = "%d elites here attack your side only: %s.", side1 = "%d elite here attacks your side only: %s.",
  town = "Goes past %s, a town of the %s.",
  walkSwim = "Places from a public guide by %s. The order and the path are ours, walked and swum on our walking maps.",
  elites = "Passes %d elites: %s.", elite1 = "Passes 1 elite: %s.", elitesAt = "%d elites here: %s.", elite1At = "1 elite here: %s.",
  eliteMore = "%s and %d more kinds, level %s", eliteLevel = "%s, level %s", roam = "Elites roam here: %s.", roam1 = "An elite roams here: %s.",
  classicRoute = "Classic route from %s", classicArea = "Classic spots from %s", otherRoute = "Forever route from %s", otherArea = "Forever spots from %s",
  source = "From a public guide by %s.", sourceArea = "Spots marked by a public guide by %s.",
  spawnSource = "Our spawn points; no public route for this zone yet." }

local function unhex(s, i, n) return tonumber(s:sub(i, i + n - 1), 16) end
local function decode(s)
  local out = {}
  if type(s) ~= "string" then return out end
  for i = 1, #s - 5, 6 do
    local x, y = unhex(s, i, 3), unhex(s, i + 3, 3)
    if x and y then out[#out + 1] = { x / 4095, y / 4095 } end
  end
  return out
end
local function radii(s)
  local out = {}
  if type(s) ~= "string" then return out end
  for i = 1, #s - 2, 3 do local r = unhex(s, i, 3) if r then out[#out + 1] = r / 4095 end end
  return out
end

function Pub.Data()
  local DB = rawget(_G, "PanoplySuiteQuestData")
  local D = type(DB) == "table" and DB.PublicRoutes or nil
  if type(D) ~= "table" or type(D.routes) ~= "table" then return nil end
  return D
end

-- itemID -> map -> group -> { kind, site, page, pieces, radii }   (built once per data table)
local function index()
  local D = Pub.Data()
  if not D then return nil end
  if Pub.idx and Pub.idxOf == D then return Pub.idx end
  local idx = {}
  for _, r in ipairs(D.routes) do
    if type(r) == "table" and r.map and type(r.items) == "table" then
      local pts = decode(r.points)
      if #pts >= 1 then
        for _, id in ipairs(r.items) do
          local byMap = idx[id] or {}
          idx[id] = byMap
          local groups = byMap[r.map] or {}
          byMap[r.map] = groups
          local g = groups[r.group]
          if not g then
            g = { kind = r.kind, site = r.site, page = r.page_url, group = r.group, game = r.game or "forever",
              walk = r.walk == true, camp = r.camp == true, farm = r.farm, beasts = r.beasts or r.places, grows = r.places ~= nil,
              swim = r.swim == true, own = r.own == true, circle = r.circle == true, wide = r.wide == true, top = r.top == true, town = r.town, pieces = {}, radii = {}, order = #groups + 1 }
            groups[r.group] = g
            groups[#groups + 1] = g
          end
          if r.elite then g.elite = r.elite end
          if r.roam then g.roam = r.roam end
          if r.eliteA or r.eliteH then g.only = { A = r.eliteA, H = r.eliteH } end
          g.pieces[#g.pieces + 1] = { pts = pts, loop = r.loop == true, part = r.part }
          if r.kind == "area" then
            local rr = radii(r.radii)
            for i = 1, #pts do g.radii[#g.radii + 1] = rr[i] or 0.02 end
          end
        end
      end
    end
  end
  Pub.idx, Pub.idxOf, Pub.cache = idx, D, {}
  return idx
end

local function drawn(g)
  local n = 0
  for _, p in ipairs(g.pieces) do n = n + #p.pts end
  return n
end

-- the guides of one game for an item on a map -> the one to show, or nil
local function pick(groups, game)
  local best
  for _, g in ipairs(groups) do
    if g.game == game and g.kind == "route" and not g.walk and not g.camp and (not best or drawn(g) > drawn(best)) then best = g end
  end
  local out
  if not best then
    -- (camp: a cloth guide's loops, each a camp of its own, in the same way)
    -- walks through a guide's beast places, or the growing places of a herb or ore: the zone's farms, most beasts first, each a loop of its own (the player picks one)
    local farms = {}
    for _, g in ipairs(groups) do
      if g.game == game and (g.walk or g.camp) then
        farms[#farms + 1] = { points = g.pieces[1].pts, pieces = g.pieces, name = g.farm, beasts = g.beasts or 0, swim = g.swim, town = g.town, group = g.group, order = g.order,
          elite = g.elite, roam = g.roam, only = g.only, top = g.top }
      end
    end
    if #farms > 0 then
      table.sort(farms, function(a, b) if a.top ~= b.top then return a.top end if a.beasts ~= b.beasts then return a.beasts > b.beasts end return a.order < b.order end)
      local f, g = farms[1], groups[farms[1].order]
      return { kind = "route", site = g.site, page = g.page, group = f.group, pieces = f.pieces, points = f.points, closed = true, game = game,
        walk = g.walk or nil, grows = g.grows or nil, swim = f.swim or nil, town = f.town, ownPlaces = g.own or nil, circle = g.circle or nil, wide = g.wide or nil, farms = farms, elite = f.elite, roam = f.roam, only = f.only }
    end
  end
  if best then
    table.sort(best.pieces, function(a, b) return (a.part or 0) < (b.part or 0) end)
    out = { kind = "route", site = best.site, page = best.page, group = best.group, pieces = best.pieces, points = {}, elite = best.elite, roam = best.roam, only = best.only,
      closed = #best.pieces == 1 and best.pieces[1].loop == true }
    for _, p in ipairs(best.pieces) do for _, q in ipairs(p.pts) do out.points[#out.points + 1] = q end end
  else
    -- areas: every marked spot of the item on this map, credited to each site that marked one
    out = { kind = "area", pieces = {}, points = {}, radii = {}, closed = false }
    local sites, seen = {}, {}
    for _, g in ipairs(groups) do
      if g.game == game and g.kind == "area" then
        out.group = out.group or g.group
        out.page = out.page or g.page
        if g.elite and (not out.elite or g.elite.n > out.elite.n) then out.elite = g.elite end
        out.roam = out.roam or g.roam
        out.only = out.only or g.only
        if not seen[g.site] then seen[g.site] = true sites[#sites + 1] = g.site end
        local i = 0
        for _, p in ipairs(g.pieces) do
          for _, q in ipairs(p.pts) do
            i = i + 1
            out.points[#out.points + 1] = q
            out.radii[#out.radii + 1] = g.radii[i] or 0.02
          end
        end
      end
    end
    out.site = table.concat(sites, ", ")
    if #out.points == 0 then out = nil end
  end
  if out then out.game = game end
  return out
end

function Pub.For(item, map)
  local idx = index()
  local groups = idx and item and map and idx[item] and idx[item][map]
  if not groups or #groups == 0 then return nil end
  local mine = (C.Flavor and C.Flavor() == "era") and "classic" or "forever"
  local key = mine .. ":" .. tostring(item) .. ":" .. tostring(map)
  if Pub.cache[key] ~= nil then return Pub.cache[key] or nil end
  local out = pick(groups, mine)
  if not out then
    out = pick(groups, mine == "forever" and "classic" or "forever")
    if out then out.other = true end
  end
  Pub.cache[key] = out or false
  return out
end

-- Which of a zone's farms a source shows: FI row s with s.farms. k: the one picked by hand; nil: the one nearest the player when he stands in
-- the zone, else the one with the most beasts. A farm picked by hand stays picked.
function Pub.PickFarm(s, k)
  local farms = s and s.farms
  if not farms then return nil end
  if k then s.farmByHand = true
  elseif s.farmByHand then return s.farmK
  else
    k = 1
    local m, x, y = C.GetPlayerPos()
    local w, h = C.MapSize(s.map)
    if m == s.map and x and y and w and h then
      local bd
      for i, f in ipairs(farms) do
        for _, p in ipairs(f.points) do
          local d = ((p[1] - x) * w) ^ 2 + ((p[2] - y) * h) ^ 2
          if not bd or d < bd then bd, k = d, i end
        end
      end
    end
  end
  local f = farms[k]
  if not f then return s.farmK end
  s.farmK, s.route, s.pieceN, s.publicGroup, s.passes, s.roam, s.swim, s.town = k, f.points, { #f.points }, f.group, f.elite, f.roam, f.swim, f.town
  s.onlySide = f.only
  return k
end

-- a herb or ore row not listed on WoW Forever: hardly any grow there, other zones have fuller routes (PublicRoutes.thin)
function Pub.Thin(item, map)
  if C.Flavor and C.Flavor() == "era" then return false end
  local D = Pub.Data()
  for _, id in ipairs(D and type(D.thin) == "table" and D.thin[map] or {}) do if id == item then return true end end
  return false
end

function Pub.Maps(item)
  local idx = index()
  local out = {}
  for map in pairs(idx and item and idx[item] or {}) do out[map] = true end
  return out
end

-- the words on the screen for a source's route kind: "Route from wow-professions.com", "Spots from ...", "Spawn map"
function Pub.Label(s)
  if not s then return nil end
  local W = Pub.WORDS
  if s.routeKind == "route" and s.walk then
    if s.ownPlaces then return W.walkOwn end
    -- (a walk in a guide's circle: the area is the guide's, the stops in it are our Classic places; elsewhere the stops are the guide's)
    local word
    if s.otherGame and s.game == "classic" then word = s.circle and W.walkOther or W.walkOtherSpots
    elseif s.circle then word = s.wide and W.walkAreaWide or W.walkArea
    else word = W.walk end
    return word:format(s.site or "?")
  end
  if s.routeKind == "route" then
    return ((s.otherGame and (s.game == "classic" and W.classicRoute or W.otherRoute)) or W.route):format(s.site or "?")
  end
  if s.routeKind == "area" then
    return ((s.otherGame and (s.game == "classic" and W.classicArea or W.otherArea)) or W.area):format(s.site or "?")
  end
  if s.routeKind == "spawns" then return W.spawns end
  return nil
end
function Pub.SourceLine(s)
  if not s then return nil end
  if s.routeKind == "route" and s.walk then
    if s.ownPlaces then return Pub.WORDS.walkOwnSource end
    if s.circle then return (s.wide and Pub.WORDS.walkWide or Pub.WORDS.walkCircle):format(s.site or "?") end
    return ((s.swim and Pub.WORDS.walkSwim) or (s.grows and Pub.WORDS.walkGrow) or Pub.WORDS.walkSource):format(s.site or "?")
  end
  if s.routeKind == "route" then return Pub.WORDS.source:format(s.site or "?") end
  if s.routeKind == "area" then return Pub.WORDS.sourceArea:format(s.site or "?") end
  if s.routeKind == "spawns" then return Pub.WORDS.spawnSource end
  return nil
end

-- The elites along a route, or in its spots, in words: "Passes 34 elites: Crushridge Warmonger, Crushridge Mauler and 3 more kinds, level 36–43."
-- and "An elite roams here: Deepstrider Giant, 38–39."; nil with none. (Classic spawns: tools/farm_elites.py. A patrol of the other side's, such as
-- Rexxar, is named to the side it attacks.)
local function levels(lo, hi) return hi and hi ~= lo and (lo .. "–" .. hi) or tostring(lo) end
function Pub.EliteLine(s)
  if not s then return nil end
  local W, out = Pub.WORDS, {}
  local e = s.passes   -- (not s.elite: a mob camp's own "its mobs are elite" flag)
  if e and (e.n or 0) > 0 then
    local names = table.concat(e.names or {}, ", ")
    local what = (e.more or 0) > 0 and W.eliteMore:format(names, e.more, levels(e.lo, e.hi)) or W.eliteLevel:format(names, levels(e.lo, e.hi))
    local at = s.routeKind == "area"
    out[1] = e.n == 1 and (at and W.elite1At or W.elite1):format(what) or (at and W.elitesAt or W.elites):format(e.n, what)
  end
  local mine = FF.PlayerFaction and FF.PlayerFaction()
  -- what attacks only this side (the other side's guards)
  local o = s.onlySide and ((mine == "Alliance" and s.onlySide.A) or (mine == "Horde" and s.onlySide.H)) or nil
  if o and (o.n or 0) > 0 then
    local names = table.concat(o.names or {}, ", ")
    local what = (o.more or 0) > 0 and W.eliteMore:format(names, o.more, levels(o.lo, o.hi)) or W.eliteLevel:format(names, levels(o.lo, o.hi))
    out[#out + 1] = (o.n == 1 and W.side1 or W.side):format(o.n, what)
  end
  local L = {}
  for _, r in ipairs(s.roam or {}) do
    if r[4] == "AH" or (r[4] == "A" and mine == "Alliance") or (r[4] == "H" and mine == "Horde") then L[#L + 1] = r[1] .. ", " .. levels(r[2], r[3]) end
  end
  if s.town and mine and s.town[2] ~= mine then out[#out + 1] = W.town:format(s.town[1], s.town[2]) end
  if #L > 0 then out[#out + 1] = (#L == 1 and W.roam1 or W.roam):format(table.concat(L, "; ")) end
  return #out > 0 and table.concat(out, " ") or nil
end
-- the elites whose patrol crosses one of our old Classic mob camps, by the camp row's key ("pdcamp:<area>:<name>:<itemID>") -> roam or nil
function Pub.CampRoam(key)
  local D = Pub.Data()
  local x = key and D and type(D.campRoam) == "table" and D.campRoam[key] or nil
  return x and x.roam or nil
end
-- the elites along one of our own skinning loops, by its route id -> { elite, roam } or nil
function Pub.OwnElite(rid)
  local D = Pub.Data()
  return rid and D and type(D.ownElite) == "table" and D.ownElite[rid] or nil
end
