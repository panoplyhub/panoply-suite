-- Farm Finder: the farm data check. One set of rules, run in three places:
--   * the build: tools/check_farm_data.lua (called by tools/build_release.py and tools/build_farm_library.lua) FAILS on any problem
--     that is not in its KNOWN list (tools/farm_data_known.lua)
--   * the tests: tests/farmoverhaul_tests.lua "farmdata:" runs it on the shipped data files
--   * the game: Core.lua hides (or warns on) every row a problem names, so no row the check doubts reaches the player
-- The rules (error codes):
--   level    a camp whose lowest mob level is outside its zone's level range (LEVEL_SLACK levels either side; elites may be higher)
--   far      the same mob in camps of two far-apart zones (two continents, or zone level ranges more than FAR_LEVELS apart)
--   perkill  a camp with more than MAX_PER_KILL a kill and no override note (OVERRIDE_PER_KILL)
--   quest    a quest-only item listed as a drop or a node's by-product (QUEST_ITEMS)
--   dupkey   two camps of one item (or two camps of the Hub catalogue) with the same key
--   oneside  no camp or node zone in the other faction's home zones (the data is one-sided)
--   elite    a camp of an elite mob (ELITE_UNITS, or an elite flag) with no elite warning in the data
--   fact     a mob or node in a zone a public database does not list it in (MOB_ZONES, NODE_ZONES; the sources are in
--            tools/check_farm_data.lua, internal only)
-- KNOWN (tools/farm_data_known.lua, not shipped): the problems of the data as shipped now, each with its error number from the
-- farming overhaul audit. The tools that fix them are changed (tools/build_profdata.py, tools/build_farm_library.lua); until the data
-- is made again with them, these rows are hidden in the game (or carry the elite or high-rate note). A known problem the data no
-- longer has is reported as fixed, not as a failure. The game hides every problem it finds, known or not.
-- The perkill rule warns (a 1.12 loot chance over 50% is shown with a note that it may count only corpses that had loot).
-- Pure Lua 5.1, no game calls: the same file loads in the game, the tests and the tools (FF may be nil there).
local ADDON, Panoply = ...
local DC = {}
if type(Panoply) == "table" and Panoply.FarmFinder then Panoply.FarmFinder.DataCheck = DC end

DC.LEVEL_SLACK = 3
DC.FAR_LEVELS = 15
DC.MAX_PER_KILL = 0.5

-- zone map -> { lowest level, highest level, side ("A" Alliance home, "H" Horde home, "C" contested), continent ("K" Kalimdor,
-- "E" Eastern Kingdoms) }: the same zone table as tools/build_profdata.py ZONES (game facts)
DC.ZONES = {
  [1426] = { 1, 10, "A", "E" }, [1429] = { 1, 10, "A", "E" }, [1438] = { 1, 10, "A", "K" }, [1453] = { 1, 60, "A", "E" },
  [1455] = { 1, 60, "A", "E" }, [1457] = { 1, 60, "A", "K" }, [1432] = { 10, 20, "A", "E" }, [1436] = { 10, 20, "A", "E" },
  [1439] = { 10, 20, "A", "K" }, [1433] = { 15, 25, "A", "E" }, [1431] = { 18, 30, "C", "E" }, [1437] = { 20, 30, "C", "E" },
  [1440] = { 18, 30, "C", "K" }, [1442] = { 15, 27, "C", "K" }, [1424] = { 20, 30, "C", "E" }, [1417] = { 30, 40, "C", "E" },
  [1434] = { 30, 45, "C", "E" }, [1418] = { 35, 45, "C", "E" }, [1427] = { 43, 50, "C", "E" }, [1428] = { 50, 58, "C", "E" },
  [1435] = { 35, 45, "C", "E" }, [1425] = { 40, 50, "C", "E" }, [1419] = { 45, 55, "C", "E" }, [1441] = { 25, 35, "C", "K" },
  [1443] = { 30, 40, "C", "K" }, [1444] = { 40, 50, "C", "K" }, [1445] = { 35, 45, "C", "K" }, [1446] = { 40, 50, "C", "K" },
  [1449] = { 48, 55, "C", "K" }, [1448] = { 48, 55, "C", "K" }, [1447] = { 45, 55, "C", "K" }, [1452] = { 55, 60, "C", "K" },
  [1451] = { 55, 60, "C", "K" }, [1422] = { 51, 58, "C", "E" }, [1423] = { 53, 60, "C", "E" }, [1430] = { 55, 60, "C", "E" },
  [1416] = { 30, 40, "C", "E" }, [1413] = { 10, 25, "H", "K" }, [1421] = { 10, 20, "H", "E" }, [1450] = { 55, 60, "C", "K" },
  [1420] = { 1, 10, "H", "E" }, [1411] = { 1, 10, "H", "K" }, [1412] = { 1, 10, "H", "K" }, [1454] = { 1, 60, "H", "K" },
  [1456] = { 1, 60, "H", "K" }, [1458] = { 1, 60, "H", "E" },
}

-- quest-only items (a quest drop, never an open-world one): item -> name
DC.QUEST_ITEMS = { [11514] = "Fel Creep", [5056] = "Root Sample" }
-- elite mobs our camps list (a camp of one must carry the data's elite flag, in game, library and Hub): name -> true
DC.ELITE_UNITS = { ["Coast Strider"] = true, ["Stone Guardian"] = true }
-- the only zones a public database lists these in: name -> { map, ... }
DC.MOB_ZONES = {
  ["Desert Rumbler"] = { 1451 }, ["Coyote"] = { 1436 }, ["Harvest Reaper"] = { 1436 }, ["Murloc Forager"] = { 1429 },
  ["Young Goretusk"] = { 1436 }, ["Great Goretusk"] = { 1433 }, ["Cursed Darkhound"] = { 1420 }, ["Vampiric Duskbat"] = { 1420 },
  ["Giant Foreststrider"] = { 1439 }, ["Emeraldon Oracle"] = { 1440 }, ["Snapjaw"] = { 1424 }, ["Deep Sea Threshadon"] = { 1439 },
}
DC.NODE_ZONES = { ["Icecap"] = { 1452 } }
-- a chance over MAX_PER_KILL that is kept, with why: "<item>:<map>" -> note (none yet: such a camp is hidden until its rate is counted
-- in the game, empty corpses included)
DC.OVERRIDE_PER_KILL = {}

local function has(list, v) for _, x in ipairs(list or {}) do if x == v then return true end end return false end

-- one problem: { code, key, item, map, unit, node, msg, action ("hide" | "strip" | "warn"), where ("world" | "nodes" | "library" | "hub") }
local function add(out, p)
  p.key = table.concat({ p.code, p.where or "world", tostring(p.item or ""), tostring(p.map or ""), tostring(p.unit or p.node or "") }, "|")
  out[#out + 1] = p
end

local function zoneOf(map) return DC.ZONES[tonumber(map) or -1] end

local function checkCamp(out, where, item, f, seen, units)
  local z = zoneOf(f.map)
  local lvl = tonumber(f.minLevel)
  local elite = f.elite == true
  for _, u in ipairs(f.units or {}) do if DC.ELITE_UNITS[u] then elite = true end end
  if z and lvl then
    if lvl < z[1] - DC.LEVEL_SLACK or (lvl > z[2] + DC.LEVEL_SLACK and not elite) then
      add(out, { code = "level", where = where, item = item, map = f.map, msg = ("level %d in a %d-%d zone"):format(lvl, z[1], z[2]), action = "hide" })
    end
  end
  local pk = tonumber(f.perKill) or 0
  if pk > DC.MAX_PER_KILL and not DC.OVERRIDE_PER_KILL[tostring(item) .. ":" .. tostring(f.map)] then
    add(out, { code = "perkill", where = where, item = item, map = f.map, msg = ("%.1f%% a kill, no override note"):format(pk * 100), action = "warn" })
  end
  if DC.QUEST_ITEMS[item] then
    add(out, { code = "quest", where = where, item = item, map = f.map, msg = DC.QUEST_ITEMS[item] .. " is a quest-only item", action = "hide" })
  end
  local key = f.key or ("pdcamp:%s:%s"):format(tostring(f.area or f.map), tostring(f.name))
  if seen then
    if seen[key] then add(out, { code = "dupkey", where = where, item = item, map = f.map, unit = key, msg = "two camps share the key " .. key, action = "warn" }) end
    seen[key] = true
  end
  for _, u in ipairs(f.units or {}) do
    local allowed = DC.MOB_ZONES[u]
    if allowed and not has(allowed, tonumber(f.map)) then
      add(out, { code = "fact", where = where, item = item, map = f.map, unit = u, msg = u .. " is not in this zone (public database)", action = "strip" })
    end
    if DC.ELITE_UNITS[u] and f.elite ~= true then
      add(out, { code = "elite", where = where, item = item, map = f.map, unit = u, msg = u .. " is elite: no warning in the data", action = "warn" })
    end
    if units then
      units[u] = units[u] or {}
      units[u][#units[u] + 1] = { map = tonumber(f.map), item = item }
    end
  end
end

local function farApart(a, b)
  local za, zb = zoneOf(a), zoneOf(b)
  if not (za and zb) then return false end
  if za[4] ~= zb[4] then return true end
  return za[1] - zb[2] > DC.FAR_LEVELS or zb[1] - za[2] > DC.FAR_LEVELS
end

-- data = { items = PD.WORLD.items, nodes = { Mining = nodes, Herbalism = nodes }, library = FarmLibrary, hub = PanoplyHubFarms }
-- -> problems (every rule above), sorted by key
function DC.Run(data)
  local out = {}
  data = data or {}
  local units = {}
  local sides = { A = 0, H = 0, C = 0 }
  local ids = {}
  for id in pairs(data.items or {}) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local it = data.items[id]
    local seen = {}
    for _, f in ipairs(type(it) == "table" and it.farm or {}) do
      checkCamp(out, "world", id, f, seen, units)
      local z = zoneOf(f.map)
      if z then sides[z[3]] = sides[z[3]] + 1 end
    end
    -- the Horde's home zones (farmH, written since the farm overhaul's tool fix): checked the same way
    local seenH = {}
    for _, f in ipairs(type(it) == "table" and it.farmH or {}) do
      checkCamp(out, "world", id, f, seenH, units)
      local z = zoneOf(f.map)
      if z then sides[z[3]] = sides[z[3]] + 1 end
    end
  end
  for u, list in pairs(units) do
    local flagged = {}
    for i = 1, #list do for j = i + 1, #list do
      if list[i].map ~= list[j].map and farApart(list[i].map, list[j].map) then flagged[list[i].map] = true flagged[list[j].map] = true end
    end end
    local maps = {}
    for m in pairs(flagged) do maps[#maps + 1] = m end
    table.sort(maps)
    for _, m in ipairs(maps) do add(out, { code = "far", where = "world", map = m, unit = u, msg = u .. " is in far-apart zones", action = "warn" }) end
  end
  for prof, nodes in pairs(data.nodes or {}) do
    for _, n in ipairs(nodes or {}) do
      for _, o in ipairs(n.oreIds or {}) do
        if DC.QUEST_ITEMS[o] then add(out, { code = "quest", where = "nodes", item = o, node = n.name, msg = DC.QUEST_ITEMS[o] .. " listed on " .. tostring(n.name), action = "strip" }) end
      end
      local allowed = DC.NODE_ZONES[n.name]
      local all = {}
      for _, z in ipairs(n.zones or {}) do all[#all + 1] = z end
      for _, z in ipairs(n.hzones or {}) do all[#all + 1] = z end   -- the Horde's home zones (since the farm overhaul's tool fix)
      for _, z in ipairs(all) do
        local zz = zoneOf(z.map)
        if zz then sides[zz[3]] = sides[zz[3]] + 1 end
        if allowed and not has(allowed, tonumber(z.map)) then
          add(out, { code = "fact", where = "nodes", map = z.map, node = n.name, msg = n.name .. " is not in this zone (public database)", action = "hide" })
        end
      end
    end
  end
  if sides.A > 0 and sides.H == 0 then add(out, { code = "oneside", where = "world", msg = "no camp or node zone in the Horde's home zones", action = "warn" }) end
  if sides.H > 0 and sides.A == 0 then add(out, { code = "oneside", where = "world", msg = "no camp or node zone in the Alliance's home zones", action = "warn" }) end
  -- the Route Library and the Hub catalogue (both hidden from players today)
  local lib = data.library
  for _, g in ipairs(lib and lib.guides or {}) do
    if g.kind == "camp" then checkCamp(out, "library", g.item, g, nil, nil) end
    for _, o in ipairs(g.items or {}) do
      if DC.QUEST_ITEMS[o] then add(out, { code = "quest", where = "library", item = o, map = g.map, node = g.id, msg = DC.QUEST_ITEMS[o] .. " on " .. tostring(g.id), action = "hide" }) end
    end
    local allowed = g.kind == "loop" and DC.NODE_ZONES[g.node]
    if allowed and not has(allowed, tonumber(g.map)) then add(out, { code = "fact", where = "library", map = g.map, node = g.id, msg = tostring(g.node) .. " loop in the wrong zone", action = "hide" }) end
  end
  local hub = data.hub
  local hubSeen = {}
  for _, c in ipairs(hub and hub.camps or {}) do
    for _, d in ipairs(c.drops or {}) do
      checkCamp(out, "hub", d.item, { map = c.map, minLevel = c.minLevel, perKill = d.perKill, units = c.units, key = c.key, area = c.area, name = c.zone,
        elite = c.elite }, nil, nil)
    end
    if hubSeen[c.key] then add(out, { code = "dupkey", where = "hub", unit = c.key, msg = "two Hub camps share the key " .. tostring(c.key), action = "warn" }) end
    hubSeen[c.key] = true
  end
  -- one problem once (a Hub camp with two drops can repeat a level problem)
  table.sort(out, function(a, b) return a.key < b.key end)
  local uniq, last = {}, nil
  for _, p in ipairs(out) do if p.key ~= last then uniq[#uniq + 1] = p last = p.key end end
  return uniq
end

-- known = the KNOWN list (tools/farm_data_known.lua) -> the problems not in it (these fail the build) and the known ones the data no
-- longer has (fixed: take their lines out)
function DC.Judge(problems, known)
  known = known or {}
  local new, seen, fixed = {}, {}, {}
  for _, p in ipairs(problems) do
    seen[p.key] = true
    if not known[p.key] then new[#new + 1] = p end
  end
  for k in pairs(known) do if not seen[k] then fixed[#fixed + 1] = k end end
  table.sort(fixed)
  return new, fixed
end

-- what the game does with a row: "hide", "strip" (these unit names are left out), "warn" (an elite warning), or nil
function DC.Index(problems)
  local idx = {}
  for _, p in ipairs(problems or {}) do
    local k = (p.where or "world") .. "|" .. tostring(p.item or "") .. "|" .. tostring(p.map or "")
    local e = idx[k] or { strip = {} }
    if p.action == "hide" then e.hide = true
    elseif p.action == "strip" and p.unit then e.strip[p.unit] = true
    elseif p.code == "elite" then e.elite = true
    elseif p.code == "perkill" then e.highRate = true end
    idx[k] = e
    if p.where == "nodes" and p.node then
      local nk = "nodes|" .. p.node .. "|" .. tostring(p.map or "")
      local ne = idx[nk] or { strip = {} }
      if p.code == "quest" then ne.noItem = ne.noItem or {} ne.noItem[p.item] = true end
      if p.code == "fact" then ne.hide = true end
      idx[nk] = ne
    end
  end
  return idx
end

-- ROUTES ("Don't hand-check maps"). Every farm route and node area is checked by these rules, in the test suite and by
-- tools/check_farm_routes.lua; what is safe is fixed (merge, re-order), and a route that still breaks a rule is HIDDEN in the game with
-- its reason logged (Items.lua FI.RouteVerdict, Planner.lua), never drawn. The rules (codes):
--   merged    stops closer than MERGE_YARDS are one stop (fixed: their middle, weighted by how many points each held)
--   offmap    a stop or a stretch of the drawn path outside its zone: a point off the map (outside 0..1), or where the walking maps'
--             zone field (PanoplyGuide_Nav, Path.ZoneAt) names another zone or none, sampled every ZONE_STEP yards along each leg.
--             MOVED first (Dec 1 2026): when every stop of a route sits inside one other zone on the same continent (the data
--             filed it under the wrong zone: Durotar's Tin at Barrens places, Undercity camps of Silverpine mobs), the route is moved
--             there (map and zone name; its stops converted to that zone's map through the world yards, DC.MoveStops) and checked
--             again under every rule there. Only a route still broken after the move hides; a route split across zones is not moved.
--   walk      a leg the walking router (PanoplyGuide_Nav, Path.FindSync) finds no path for, or whose walk is more than WALK_RATIO (3)
--             times the straight line (cliffs, water, mountains). Every leg of every route, long legs included: a long leg fails only
--             here (no size rule for long legs or long loops). Over WIND_RATIO (2) up to 3: shown, noted "Winding path".
--   borders   (v3) a stop or a leg in a zone ADJACENT to the route's (DC.ROUTE.ADJ_*, from the walking maps' zone field) is fine
--   dup       (v3) two shown routes of the same item and source in one zone: labelled north/south/east/west when their middles are
--             over DUP_LABEL_YARDS apart, else the better one (fewer yards a stop) kept and the other hidden (DC.ResolveDuplicates)
--   crossed   the closed loop crosses itself (fixed: re-ordered)
--   order     a clearly shorter loop of the same stops exists: shorter by REORDER_SHARE of its length AND by REORDER_YARDS (fixed:
--             re-ordered; a loop that crosses itself is always re-ordered, as uncrossing it always makes it shorter)
--   size      under MIN_STOPS stops, or a loop under MIN_LOOP yards (checked after the merge). No upper limit on a leg or a loop.
--   levels    the route's mob or node level band entirely outside its zone's levels (ZONES, LEVEL_SLACK either side; elites may be
--             higher)
--   skill     a node on the route needs more skill than the route says
-- Pure Lua 5.1: the zone and walk rules need the walking maps, so they run in the tool and the tests (env.zoneAt, env.walk); the game
-- reads their verdicts from DC.ROUTES below (made by the tool; a route the tool has not checked as it is now is hidden).
-- v3: WALK_RATIO 3 hides; WIND_RATIO 2 to 3 shows with "Winding path"; ADJ_MIN_CONTACTS: two zones are
-- adjacent when the walking maps' zone field has them side by side at that many points of a 40 yd grid (about 800 yd of border);
-- DUP_LABEL_YARDS: two shown routes of the same item and source in one zone further apart than this are labelled by direction, else
-- the better one (fewer yards a stop) is kept
DC.ROUTE = { MERGE_YARDS = 80, MIN_STOPS = 3, MIN_LOOP = 300, WALK_RATIO = 3, WIND_RATIO = 2, REORDER_SHARE = 0.10, REORDER_YARDS = 50,
  ZONE_STEP = 15, EXACT_STOPS = 8, ADJ_STEP = 40, ADJ_MIN_CONTACTS = 20, DUP_LABEL_YARDS = 500 }

local sqrt, floor = math.sqrt, math.floor
local function yd(w, h, a, b) return sqrt(((a[1] - b[1]) * w) ^ 2 + ((a[2] - b[2]) * h) ^ 2) end
DC.Yards = yd

-- the closed loop's length in yards (pts { { x, y }, ... }, 0..1; w, h the map's size in yards)
function DC.LoopYards(w, h, pts)
  local n, len = #pts, 0
  if n < 2 then return 0 end
  for i = 1, n do len = len + yd(w, h, pts[i], pts[i % n + 1]) end
  return len
end

-- stops closer than MERGE_YARDS made one, the closest pair first, until none is: -> new stops { { x, y, n } }, merges
function DC.MergeStops(w, h, pts)
  local out = {}
  for i, p in ipairs(pts) do out[i] = { p[1], p[2], p[3] or 1, own = p.own } end
  local merges = 0
  while #out > 1 do
    local bi, bj, bd
    for i = 1, #out - 1 do
      for j = i + 1, #out do
        local d = yd(w, h, out[i], out[j])
        if d < DC.ROUTE.MERGE_YARDS and (not bd or d < bd) then bi, bj, bd = i, j, d end
      end
    end
    if not bi then break end
    local a, b = out[bi], out[bj]
    local n = a[3] + b[3]
    out[bi] = { (a[1] * a[3] + b[1] * b[3]) / n, (a[2] * a[3] + b[2] * b[3]) / n, n, own = a.own or b.own }
    table.remove(out, bj)
    merges = merges + 1
  end
  return out, merges
end

-- do segments p1-p2 and p3-p4 cross (properly: touching at an end is not a crossing)
local function orient(a, b, c) return (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1]) end
local function crossing(p1, p2, p3, p4)
  local d1, d2 = orient(p3, p4, p1), orient(p3, p4, p2)
  local d3, d4 = orient(p1, p2, p3), orient(p1, p2, p4)
  local e = 1e-9
  return ((d1 > e and d2 < -e) or (d1 < -e and d2 > e)) and ((d3 > e and d4 < -e) or (d3 < -e and d4 > e))
end
-- the closed loop's first pair of crossing legs (i, j: leg i runs from stop i to the next), else nil. In yards (w, h), so a wide map
-- is not squeezed.
function DC.LoopCrosses(w, h, pts)
  local n = #pts
  if n < 4 then return nil end
  local s = {}
  for i, p in ipairs(pts) do s[i] = { p[1] * w, p[2] * h } end
  for i = 1, n do
    for j = i + 2, n do
      if not (i == 1 and j == n) then
        if crossing(s[i], s[i % n + 1], s[j], s[j % n + 1]) then return i, j end
      end
    end
  end
  return nil
end

-- the shortest closed loop of the same stops this finds: exact for up to EXACT_STOPS stops (every order), else 2-opt and moving one
-- stop elsewhere, from the stored order and from nearest neighbour, until neither helps. Stop 1 stays stop 1. -> stops, yards
local function permute(w, h, pts)
  local n = #pts
  local best, bestLen
  local idx, used = { 1 }, { true }
  local function rec(k, len)
    if bestLen and len >= bestLen then return end
    if k > n then
      local total = len + yd(w, h, pts[idx[n]], pts[1])
      if not bestLen or total < bestLen - 1e-9 then
        bestLen = total
        best = {}
        for i = 1, n do best[i] = idx[i] end
      end
      return
    end
    for c = 2, n do
      if not used[c] then
        used[c], idx[k] = true, c
        rec(k + 1, len + yd(w, h, pts[idx[k - 1]], pts[c]))
        used[c] = nil
      end
    end
  end
  rec(2, 0)
  local out = {}
  for i = 1, n do out[i] = pts[best[i]] end
  return out, bestLen
end
local function improve(w, h, t)
  local n = #t
  local moved = true
  local passes = 0
  while moved and passes < 200 do
    moved, passes = false, passes + 1
    -- 2-opt: reverse t[i+1..j]
    for i = 1, n - 2 do
      for j = i + 2, n do
        local a, b, c, d = t[i], t[i + 1], t[j], t[j % n + 1]
        if j % n + 1 ~= i then
          local delta = yd(w, h, a, c) + yd(w, h, b, d) - yd(w, h, a, b) - yd(w, h, c, d)
          if delta < -1e-6 then
            local x, y = i + 1, j
            while x < y do t[x], t[y] = t[y], t[x] x, y = x + 1, y - 1 end
            moved = true
          end
        end
      end
    end
    -- move one stop (never stop 1) between two others
    for i = 2, n do
      local p = t[i]
      local prev, nxt = t[i - 1], t[i % n + 1]
      local gain = yd(w, h, prev, p) + yd(w, h, p, nxt) - yd(w, h, prev, nxt)
      local bestJ, bestCost
      for j = 1, n do
        local a, b = t[j], t[j % n + 1]
        if a ~= p and b ~= p then
          local cost = yd(w, h, a, p) + yd(w, h, p, b) - yd(w, h, a, b)
          if cost < gain - 1e-6 and (not bestCost or cost < bestCost) then bestJ, bestCost = j, cost end
        end
      end
      if bestJ then
        local after = t[bestJ]
        table.remove(t, i)
        for k = 1, #t do if t[k] == after then table.insert(t, k + 1, p) break end end
        moved = true
        break
      end
    end
  end
  return t
end
function DC.ShortestLoop(w, h, pts)
  local n = #pts
  if n < 4 then
    local out = {}
    for i, p in ipairs(pts) do out[i] = p end
    return out, DC.LoopYards(w, h, out)
  end
  if n <= DC.ROUTE.EXACT_STOPS then return permute(w, h, pts) end
  local a = {}
  for i, p in ipairs(pts) do a[i] = p end
  a = improve(w, h, a)
  local left, b = {}, { pts[1] }
  for i = 2, n do left[#left + 1] = pts[i] end
  while #left > 0 do
    local l, bi, bd = b[#b], 1, nil
    for i, p in ipairs(left) do local d = yd(w, h, l, p) if not bd or d < bd then bi, bd = i, d end end
    b[#b + 1] = table.remove(left, bi)
  end
  b = improve(w, h, b)
  local la, lb = DC.LoopYards(w, h, a), DC.LoopYards(w, h, b)
  if lb < la then return b, lb end
  return a, la
end

-- The safe fixes, in order: merge, then re-order when the loop crosses itself or a clearly shorter loop exists. pts { { x, y } } in
-- the stored order -> fixed stops { { x, y } }, info { merges, reordered ("crossed" | "shorter" | nil), before, after (yards) }
function DC.FixRoute(w, h, pts)
  local merged, merges = DC.MergeStops(w, h, pts)
  local before = DC.LoopYards(w, h, merged)
  local info = { merges = merges, before = before, after = before }
  local out = merged
  if #merged >= 4 then
    local best, bestLen = DC.ShortestLoop(w, h, merged)
    local crossed = DC.LoopCrosses(w, h, merged) ~= nil
    local clearly = before - bestLen >= DC.ROUTE.REORDER_YARDS and bestLen <= before * (1 - DC.ROUTE.REORDER_SHARE)
    if (crossed and bestLen < before - 1e-6) or clearly then
      out, info.after, info.reordered = best, bestLen, crossed and "crossed" or "shorter"
    end
  end
  local fixed = {}
  for i, p in ipairs(out) do fixed[i] = { p[1], p[2], p[3], own = p.own } end
  return fixed, info
end

-- MOVED (the offmap rule's fix): the one other zone every stop sits in, or nil. zoneAt(x, y) -> uiMapID|nil on the route's map; map
-- the route's own. A stop in no zone, or stops in two zones (or some in its own), give nil: the route keeps the offmap rule.
function DC.MoveTarget(map, pts, zoneAt)
  local to
  map = tonumber(map)
  if #(pts or {}) == 0 then return nil end
  for _, p in ipairs(pts) do
    local z = zoneAt(p[1], p[2])
    if not z or z == map then return nil end
    if to and z ~= to then return nil end
    to = z
  end
  return to
end
-- stops of one zone's map converted to another's through the world yards: rects { continent, minX, minY, maxX, maxY } (the zone
-- rectangles, PanoplySuite_RouteData); nil when the two are on different continents
function DC.MoveStops(from, to, pts)
  if not (from and to) or from[1] ~= to[1] then return nil end
  local out = {}
  for i, p in ipairs(pts) do
    local wx = from[4] - p[2] * (from[4] - from[2])
    local wy = from[5] - p[1] * (from[5] - from[3])
    out[i] = { (to[5] - wy) / (to[5] - to[3]), (to[4] - wx) / (to[4] - to[2]), p[3], own = p.own }
  end
  return out
end

-- The rules on a route as it will be shown (fixed). r = { map, pts, w, h, minLevel, maxLevel, elite, skill (the route's stated skill),
-- needSkill (the most a node on it needs) }; env (optional) = { zoneAt = function(map, x, y) -> uiMapID|nil, walk = function(map, a, b)
-- -> yards|nil, why }. -> problems { { code, msg } } (empty: the route passes), facts { legs, length, walks = { yards|false } }
function DC.RouteProblems(r, env)
  local out, R = {}, DC.ROUTE
  local function add(code, msg) out[#out + 1] = { code = code, msg = msg } end
  local w, h, pts = r.w, r.h, r.pts or {}
  local n = #pts
  local facts = { length = DC.LoopYards(w, h, pts), legs = {}, walks = {} }
  -- off the map
  for i, p in ipairs(pts) do
    if not (p[1] >= 0 and p[1] <= 1 and p[2] >= 0 and p[2] <= 1) then add("offmap", ("stop %d is off the zone's map"):format(i)) end
  end
  -- sizes (after the merge)
  if n < R.MIN_STOPS then add("size", ("%d stops (fewer than %d)"):format(n, R.MIN_STOPS)) end
  if n >= 2 then
    if facts.length < R.MIN_LOOP then add("size", ("loop %d yd (under %d)"):format(floor(facts.length + 0.5), R.MIN_LOOP)) end
    for i = 1, n do facts.legs[i] = yd(w, h, pts[i], pts[i % n + 1]) end
  end
  -- the loop's shape
  local ci, cj = DC.LoopCrosses(w, h, pts)
  if ci then add("crossed", ("legs %d and %d cross"):format(ci, cj)) end
  if n >= 4 then
    local _, bestLen = DC.ShortestLoop(w, h, pts)
    if facts.length - bestLen >= R.REORDER_YARDS and bestLen <= facts.length * (1 - R.REORDER_SHARE) then
      add("order", ("a loop of the same stops is %d yd shorter"):format(floor(facts.length - bestLen + 0.5)))
    end
  end
  -- levels and skill
  local z = DC.ZONES[tonumber(r.map) or -1]
  local lo, hi = tonumber(r.minLevel), tonumber(r.maxLevel or r.minLevel)
  if z and lo and hi then
    if hi < z[1] - DC.LEVEL_SLACK or (lo > z[2] + DC.LEVEL_SLACK and not r.elite) then
      add("levels", ("level %d-%d in a %d-%d zone"):format(lo, hi, z[1], z[2]))
    end
  end
  if r.skill and r.needSkill and r.needSkill > r.skill then
    add("skill", ("a node needs skill %d, the route says %d"):format(r.needSkill, r.skill))
  end
  -- the zone and the walk (the tool and the tests: env from the walking maps)
  -- (v3, a stop or a stretch of a leg in a zone ADJACENT to the route's own is fine, env.adjacent(a, b); facts.borders
  -- lists those zones. A non-adjacent zone, or no zone, still hides; the walk rule then has to walk every leg)
  if env and env.zoneAt then
    local own = tonumber(r.map)
    local function near(zz) return zz and env.adjacent and env.adjacent(own, zz) end
    local borders = {}
    for i, p in ipairs(pts) do
      local zz = env.zoneAt(r.map, p[1], p[2])
      if zz ~= own then
        if near(zz) then borders[zz] = true
        else add("offmap", ("stop %d is in %s"):format(i, zz and ("zone " .. zz .. (env.adjacent and ", not next to this one" or "")) or "no zone")) end
      end
    end
    for i = 1, (n >= 2 and n or 0) do
      local a, b = pts[i], pts[i % n + 1]
      local d = yd(w, h, a, b)
      local steps = math.max(1, floor(d / R.ZONE_STEP))
      for k = 1, steps - 1 do
        local t = k / steps
        local zz = env.zoneAt(r.map, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)
        if zz ~= own then
          if near(zz) then borders[zz] = true
          else
            add("offmap", ("leg %d-%d runs through %s"):format(i, i % n + 1, zz and ("zone " .. zz .. (env.adjacent and ", not next to this one" or "")) or "no zone"))
            break
          end
        end
      end
    end
    for zz in pairs(borders) do facts.borders = facts.borders or {} facts.borders[#facts.borders + 1] = zz end
    if facts.borders then table.sort(facts.borders) end
  end
  -- the walk last, and only for a route no other rule hides (each leg is a search of the walking maps)
  if env and env.walk and n >= 2 and #out == 0 then
    for i = 1, n do
      local a, b = pts[i], pts[i % n + 1]
      local straight = yd(w, h, a, b)
      local walked, why = env.walk(r.map, a, b)
      facts.walks[i] = walked or false
      if not walked then add("walk", ("leg %d-%d: no walking path (%s)"):format(i, i % n + 1, tostring(why or "none")))
      elseif straight > 0 and walked > R.WALK_RATIO * straight then
        add("walk", ("leg %d-%d: a %d yd walk for %d yd straight"):format(i, i % n + 1, floor(walked + 0.5), floor(straight + 0.5)))
      elseif straight > 0 and walked > R.WIND_RATIO * straight then
        -- (v3: over WIND_RATIO and up to WALK_RATIO the route is shown with the note "Winding path")
        facts.winding = facts.winding or {}
        facts.winding[#facts.winding + 1] = ("leg %d-%d: %d yd walk for %d yd straight"):format(i, i % n + 1, floor(walked + 0.5), floor(straight + 0.5))
      end
      if #out > 0 then facts.walkStopped = i break end   -- (one bad leg hides the route: the rest are not searched)
    end
  end
  return out, facts
end

-- a route's signature: its points as the data has them (4 decimals), hashed. Six hex digits.
function DC.RouteSig(pts)
  local s = {}
  for i, p in ipairs(pts or {}) do s[i] = ("%.4f,%.4f"):format(p[1], p[2]) end
  s = table.concat(s, ";")
  local hsh = 7
  for i = 1, #s do hsh = (hsh * 31 + s:byte(i)) % 16777213 end
  return ("%06x"):format(hsh)
end
-- stops packed as Nodes.lua packs them: 3 hex digits x, 3 hex digits y (0..4095)
function DC.PackStops(pts)
  local s = {}
  for i, p in ipairs(pts) do
    local x = math.max(0, math.min(4095, floor(p[1] * 4095 + 0.5)))
    local y = math.max(0, math.min(4095, floor(p[2] * 4095 + 0.5)))
    s[i] = ("%03x%03x"):format(x, y)
  end
  return table.concat(s)
end
function DC.UnpackStops(s)
  local out = {}
  for i = 1, #(s or "") - 5, 6 do
    out[#out + 1] = { tonumber(s:sub(i, i + 2), 16) / 4095, tonumber(s:sub(i + 3, i + 5), 16) / 4095 }
  end
  return out
end
-- a route's key in DC.ROUTES: where ("nodes" | "skin" | "camp" | "loop" | "library"), whose (node name, band, item), map, signature
function DC.RouteKey(where, whose, map, sig) return table.concat({ where, tostring(whose), tostring(map), sig }, "|") end
-- what the game does with a route: -> stops to show (the fixed ones), or nil and why it is hidden. A moved route (the offmap rule's
-- move: v[3] its new map, v[4] its zone name) -> its stops on the new map, nil, { map = new map, zone = new zone's name }. v[5] (v3):
-- { area = "north" | ... (the duplicate rule's label), winding = true (a leg walks 2x to 3x its straight line) } -> the fourth return
function DC.RouteVerdict(where, whose, map, pts)
  local v = DC.ROUTES and DC.ROUTES[DC.RouteKey(where, whose, map, DC.RouteSig(pts))]
  if v == nil then return nil, "not checked by tools/check_farm_routes.lua as the data is now" end
  if v[2] then return nil, v[2] end
  local mv = v[3] and { map = v[3], zone = v[4] } or nil
  if v[1] then return DC.UnpackStops(v[1]), nil, mv, v[5] end
  local out = {}
  for i, p in ipairs(pts) do out[i] = { p[1], p[2] } end
  return out, nil, mv, v[5]
end

-- the zones the walking maps' zone field puts side by side: zoneAt(continent, worldX, worldY) -> uiMapID|nil; rects { [map] = { cont,
-- minX, minY, maxX, maxY } } (the zone rectangles). A 40 yd grid over every rectangle; two zones are adjacent when ADJ_MIN_CONTACTS
-- grid points of one have a neighbour in the other. -> adj { ["a-b"] = contacts (a < b) }, counts (every touching pair)
function DC.ZoneAdjacency(zoneAt, rects)
  local S, cache, counts = DC.ROUTE.ADJ_STEP, {}, {}
  local function z(c, x, y)
    local k = c .. ":" .. x .. ":" .. y
    local v = cache[k]
    if v == nil then v = zoneAt(c, x, y) or false cache[k] = v end
    return v
  end
  local maps = {}
  for m in pairs(rects) do maps[#maps + 1] = m end
  table.sort(maps)
  for _, m in ipairs(maps) do
    local r = rects[m]
    local c = r[1]
    for x = floor(r[2] / S) * S, r[4], S do
      for y = floor(r[3] / S) * S, r[5], S do
        local a = z(c, x, y)
        if a then
          for _, o in ipairs({ { S, 0 }, { 0, S } }) do
            local b = z(c, x + o[1], y + o[2])
            if b and b ~= a then
              local k = a < b and (a .. "-" .. b) or (b .. "-" .. a)
              counts[k] = (counts[k] or 0) + 1
            end
          end
        end
      end
    end
  end
  local adj = {}
  for k, v in pairs(counts) do if v >= DC.ROUTE.ADJ_MIN_CONTACTS then adj[k] = v end end
  return adj, counts
end
function DC.Adjacent(adj, a, b)
  a, b = tonumber(a), tonumber(b)
  if not (a and b) then return false end
  return adj[a < b and (a .. "-" .. b) or (b .. "-" .. a)] ~= nil
end

-- DUPLICATES (v3). list { { key, group (item, source and zone), where, map, pts, w, h, length, row (a "loop": its node row's key) } }
-- of SHOWN routes -> { [key] = { hide = why } | { area = "north" | ... } }.
--   rows (every kind but "loop"): in a group, by fewer yards a stop (length / stops; ties: the key), each other route is labelled when
--   its middle and the best one's are over DUP_LABEL_YARDS apart and their direction words differ (north/south/east/west from the
--   zone's centre; north-east... when those are the same), else hidden as a duplicate of the best one.
--   a built node loop ("loop") is the same row in the game as its node's data route (e.row): it is hidden when that route is shown and
--   is as good or better a stop; when the loop is better both stay (the built loop replaces the route at Farm this already).
local function middle(e)
  local x, y = 0, 0
  for _, p in ipairs(e.pts) do x, y = x + p[1], y + p[2] end
  return x / #e.pts, y / #e.pts
end
local function dir(e, eight)
  local x, y = middle(e)
  local dx, dy = (x - 0.5) * e.w, (y - 0.5) * e.h
  if eight then
    local ns = dy < 0 and "north" or "south"
    local ew = dx < 0 and "west" or "east"
    if math.abs(dx) < math.abs(dy) * 0.414 then return ns end
    if math.abs(dy) < math.abs(dx) * 0.414 then return ew end
    return ns .. "-" .. ew
  end
  if math.abs(dx) > math.abs(dy) then return dx < 0 and "west" or "east" end
  return dy < 0 and "north" or "south"
end
DC.DupDirection = dir
function DC.ResolveDuplicates(list)
  local groups, out, byKey = {}, {}, {}
  for _, e in ipairs(list) do
    e.per = e.length / math.max(1, #e.pts)
    byKey[e.key] = e
    if e.where ~= "loop" then
      groups[e.group] = groups[e.group] or {}
      table.insert(groups[e.group], e)
    end
  end
  local gk = {}
  for k in pairs(groups) do gk[#gk + 1] = k end
  table.sort(gk)
  for _, k in ipairs(gk) do
    local g = groups[k]
    if #g > 1 then
      table.sort(g, function(a, b) if math.abs(a.per - b.per) > 1e-6 then return a.per < b.per end return a.key < b.key end)
      local best = g[1]
      local taken = {}
      for i = 2, #g do
        local e = g[i]
        local bx, by = middle(best)
        local ex, ey = middle(e)
        local apart = sqrt(((bx - ex) * e.w) ^ 2 + ((by - ey) * e.h) ^ 2)
        local why = ("duplicate of %s (same item and zone, middles %d yd apart, %d yd a stop against %d)"):format(best.key,
          floor(apart + 0.5), floor(e.per + 0.5), floor(best.per + 0.5))
        if apart > DC.ROUTE.DUP_LABEL_YARDS then
          local a, b = (out[best.key] and out[best.key].area) or dir(best), dir(e)
          if a == b and not out[best.key] then a, b = dir(best, true), dir(e, true) elseif a == b then b = dir(e, true) end
          if a ~= b and not taken[b] then
            out[best.key] = out[best.key] or { area = a }
            taken[a] = true
            out[e.key] = { area = b }
            taken[b] = true
          else
            out[e.key] = { hide = why .. "; no direction word tells them apart" }
          end
        else
          out[e.key] = { hide = why }
        end
      end
    end
  end
  for _, e in ipairs(list) do
    if e.where == "loop" then
      local r = e.row and byKey[e.row]
      if r and not (out[r.key] and out[r.key].hide) and r.per <= e.per + 1e-6 then
        out[e.key] = { hide = ("duplicate of its node row's own route %s (%d yd a stop against %d)"):format(r.key, floor(e.per + 0.5), floor(r.per + 0.5)) }
      end
    end
  end
  return out
end

-- BEGIN GENERATED ROUTE VERDICTS (tools/check_farm_routes.lua --write; do not edit by hand)
-- 1054 routes and node areas checked with the walking maps 30278-59fcd3
DC.ROUTES = {
  ["camp|1015|1431|26a113"] = { false, false },
  ["camp|1015|1440|327269"] = { "922b1e91ec0343985537977c50682d", false },
  ["camp|10285|1422|1e239e"] = { false, false },
  ["camp|10285|1445|9e431e"] = { false, false },
  ["camp|10285|1451|d142a7"] = { false, false },
  ["camp|10286|1422|502408"] = { "9eb58d9fb600a9d6a8", false, nil, nil, { winding = true } },
  ["camp|10286|1448|70c199"] = { "94b3438f52c0820354789425814449", false, nil, nil, { winding = true } },
  ["camp|10286|1449|51522c"] = { "72f32b7f7368ae953ba18527831441", false },
  ["camp|1080|1433|5ba350"] = { "916c18a08c398f56e5737560", false },
  ["camp|1081|1417|1516c2"] = { false, false },
  ["camp|1081|1424|017b3e"] = { false, false },
  ["camp|1081|1440|dc8968"] = { "34391634c7ef64d6624fe82d456845", false },
  ["camp|11754|1427|5db081"] = { "477deb506e43416c76", false },
  ["camp|118|1411|b80ae6"] = { "9802569c63be9c26316318a36d063d", false },
  ["camp|12037|1443|63990b"] = { false, false },
  ["camp|12037|1446|0b293e"] = { false, false },
  ["camp|12037|1451|c1aca4"] = { "656af5550bef449cf1618dda649d01", false },
  ["camp|1210|1436|464d48"] = { false, "2 stops (fewer than 3)" },
  ["camp|1210|1439|a4ca21"] = { "5993cf6e11f493b0b844ecc845285e", false },
  ["camp|12184|1417|5ffafa"] = { false, false },
  ["camp|12184|1445|cfd230"] = { false, false },
  ["camp|12184|1449|29be1e"] = { false, false },
  ["camp|12202|1418|4f91a1"] = { "5297b671e645a316293479ef", false },
  ["camp|12202|1434|8d02f5"] = { false, false },
  ["camp|12202|1452|abeeb6"] = { false, false },
  ["camp|12203|1423|442bc2"] = { "83565653765e28bcaf45eb128149f3", "leg 1-2: no walking path (unreachable)" },
  ["camp|12203|1444|866991"] = { "46676093b726b436fede26419f7506", false, nil, nil, { winding = true } },
  ["camp|12203|1446|9eb65f"] = { "71282083590a81083172b45a71e65e", false },
  ["camp|12204|1443|b046a4"] = { "82d93784d9c2ba996c8d919a774266", false, nil, nil, { winding = true } },
  ["camp|12205|1422|1e239e"] = { false, false },
  ["camp|12205|1445|9e431e"] = { false, false },
  ["camp|12205|1451|d142a7"] = { false, false },
  ["camp|12206|1434|7f3052"] = { "47bdca4b0d2a506d22568c3d52fdde", false },
  ["camp|12206|1435|386a0c"] = { "ce0160c200c0debcf9f1a716ee452f", false },
  ["camp|12207|1446|7ce84f"] = { false, false },
  ["camp|12207|1448|c23907"] = { false, "leg 5-1 runs through no zone" },
  ["camp|12207|1452|5c9e80"] = { false, false },
  ["camp|12208|1423|442bc2"] = { "83565653765e28bcaf45eb128149f3", "leg 1-2: no walking path (unreachable)" },
  ["camp|12208|1444|866991"] = { "46676093b726b436fede26419f7506", false, nil, nil, { winding = true } },
  ["camp|12208|1446|9eb65f"] = { "71282083590a81083172b45a71e65e", false },
  ["camp|12223|1420|ac93e8"] = { false, false },
  ["camp|12662|1419|424295"] = { false, false },
  ["camp|12662|1447|2f11d4"] = { "9db40caa52cd841316", false },
  ["camp|12662|1448|7f2462"] = { "5fcae555caab67f3436ed2776e1dfb", false },
  ["camp|12804|1423|e7d87f"] = { "b4b262b881e7bad266b12327a5539d", "leg 4-5: no walking path (unreachable)" },
  ["camp|12804|1434|c1fa57"] = { "8412d7", "1 stops (fewer than 3)" },
  ["camp|12809|1449|82a3c7"] = { false, false },
  ["camp|1288|1424|017b3e"] = { false, false },
  ["camp|1288|1440|dc8968"] = { "34391634c7ef64d6624fe82d456845", false },
  ["camp|1288|1443|67bfc2"] = { false, false },
  ["camp|13444|1440|d66ca0"] = { false, "2 stops (fewer than 3)" },
  ["camp|13446|1419|8b6b61"] = { false, false },
  ["camp|13446|1428|e603c0"] = { "5c098982d599a764b0b4f50e", false },
  ["camp|13446|1444|d53566"] = { false, false },
  ["camp|14047|1422|4ee28e"] = { false, false },
  ["camp|14047|1423|7c93d8"] = { "d09cf5d05da56148fd65282dc3d824", "leg 1-2: a 589 yd walk for 123 yd straight" },
  ["camp|14047|1451|06165e"] = { "64972f43d55840061432bdbea1081c", false },
  ["camp|14227|1422|1e239e"] = { false, false },
  ["camp|14227|1427|0f81d9"] = { "45ec3d818b82947d4394f441", false },
  ["camp|14227|1451|d142a7"] = { false, false },
  ["camp|14256|1419|424295"] = { false, false },
  ["camp|14256|1447|2f11d4"] = { "9db40caa52cd841316", false },
  ["camp|14256|1448|7f2462"] = { "5fcae555caab67f3436ed2776e1dfb", false },
  ["camp|1468|1433|6b46be"] = { "7ebb3b93f9d69168666747aa", "leg 1-2: no walking path (unreachable)" },
  ["camp|1468|1436|ea04a8"] = { "5702a8716175449bd244992a429808", false },
  ["camp|1468|1437|a519b0"] = { "24e63925e55444e28b34363d18db16", false },
  ["camp|1475|1411|8b1c4b"] = { false, false },
  ["camp|1475|1420|f5cdc1"] = { false, false },
  ["camp|1475|1421|5b509f"] = { false, "2 stops (fewer than 3); loop 162 yd (under 300)" },
  ["camp|1475|1431|58c3c8"] = { "26aaf91b691a185733acc2f4", false },
  ["camp|1475|1432|02bab7"] = { "c2860049733b54751e55465e7e7bb1", false },
  ["camp|1475|1442|bde3fa"] = { "c0772fc3d8458fdbf787ebe79e79fb", "leg 2-3: no walking path (unreachable)" },
  ["camp|15420|1447|7fe5cc"] = { false, false },
  ["camp|15420|1448|778ad8"] = { false, false },
  ["camp|15420|1452|5c9e80"] = { false, false },
  ["camp|1710|1417|acc9fb"] = { false, "2 stops (fewer than 3)" },
  ["camp|1710|1440|1261fc"] = { false, false },
  ["camp|1710|1441|1ec4ec"] = { "72265668361c66a5897c86be", false },
  ["camp|18512|1423|4eb3f7"] = { false, "leg 3-4: no walking path (unreachable)" },
  ["camp|19441|1428|f960c2"] = { "46e90e4359d23beb145378dd", false },
  ["camp|19441|1451|d14288"] = { false, false },
  ["camp|21024|1444|164594"] = { false, false },
  ["camp|2251|1417|1516c2"] = { false, false },
  ["camp|2251|1424|017b3e"] = { false, false },
  ["camp|2251|1440|dc8968"] = { "34391634c7ef64d6624fe82d456845", false },
  ["camp|2447|1421|76963d"] = { "c20375b9f5beb375fcb4b57d", false },
  ["camp|2447|1436|c389d1"] = { "4d18164dd9434aca6a51eb12", false },
  ["camp|2449|1421|960662"] = { "b375fcb9f5beb4b57d", false },
  ["camp|2449|1436|c389d1"] = { "4d18164dd9434aca6a51eb12", false },
  ["camp|2449|1437|060760"] = { false, false },
  ["camp|2450|1421|960662"] = { "b375fcb9f5beb4b57d", false },
  ["camp|2450|1436|c389d1"] = { "4d18164dd9434aca6a51eb12", false },
  ["camp|2452|1437|060760"] = { false, false },
  ["camp|2453|1421|5210fc"] = { false, false },
  ["camp|2453|1440|1261fc"] = { false, false },
  ["camp|2455|1440|1261fc"] = { false, false },
  ["camp|2455|1441|1ec4ec"] = { "72265668361c66a5897c86be", false },
  ["camp|2589|1412|78686e"] = { "a1464da1070e845ba952f9d29ce364", "leg 3-4: no walking path (unreachable)" },
  ["camp|2589|1413|9efb21"] = { "91642190615064d2736f1d16a1474b", false },
  ["camp|2589|1420|48cec7"] = { "85a91285a83d84d46673f543839acc", false },
  ["camp|2589|1432|9b0980"] = { false, false },
  ["camp|2589|1436|398108"] = { false, false },
  ["camp|2589|1438|b298fc"] = { false, false, nil, nil, { winding = true } },
  ["camp|2592|1413|7a4c85"] = { "63526672b84569fcd06f1d1683d8f5", false },
  ["camp|2592|1420|a0a12e"] = { "d3b537d364b0d975c8d3f5e3", false },
  ["camp|2592|1421|f16d56"] = { "a893fcad455894fb4f", false },
  ["camp|2592|1433|cda663"] = { false, "leg 2-3: no walking path (unreachable)" },
  ["camp|2592|1440|19930c"] = { "cf97f76495478459e38d4a0ccbcd09", false },
  ["camp|2592|1442|0290e6"] = { "53ba0c477b1654baf9bda94fad4820", false },
  ["camp|2672|1412|1fbc69"] = { false, false, nil, nil, { area = "west" } },
  ["camp|2672|1413|225b2e"] = { "9a9b028f3ae780e4f37df3d19cba08", false, 1412, "Mulgore", { area = "east" } },
  ["camp|2672|1420|faf2e6"] = { "66271a722747af5550e0374782da20", false },
  ["camp|2672|1426|a5763a"] = { "73774b81073b83980c5746ba", false },
  ["camp|2672|1429|856fb8"] = { "b16a249e7a24497bcabf7656cd4cf5", false },
  ["camp|2673|1436|93c7ec"] = { false, false },
  ["camp|2674|1436|ec058a"] = { false, false },
  ["camp|2674|1439|c8c2b2"] = { false, false },
  ["camp|2674|1440|cea0f3"] = { false, false },
  ["camp|2675|1436|ec058a"] = { false, false },
  ["camp|2675|1439|c8c2b2"] = { false, false },
  ["camp|2675|1440|cea0f3"] = { false, false },
  ["camp|2677|1432|e6d144"] = { false, false },
  ["camp|2677|1433|11ae26"] = { "73728b28382d468c4952fb37", false },
  ["camp|2677|1436|ef206b"] = { false, false },
  ["camp|2770|1412|d90dcb"] = { false, "leg 3-4: a 2455 yd walk for 236 yd straight" },
  ["camp|2770|1429|00580c"] = { false, false },
  ["camp|2770|1436|cc5806"] = { "6e1c1067ac726e1cab", "loop 286 yd (under 300)" },
  ["camp|2770|1440|1261fc"] = { false, false },
  ["camp|2771|1436|cc5806"] = { "6e1c1067ac726e1cab", "loop 286 yd (under 300)" },
  ["camp|2772|1441|2242c7"] = { false, false },
  ["camp|2835|1412|d90dcb"] = { false, "leg 3-4: a 2455 yd walk for 236 yd straight" },
  ["camp|2835|1429|00580c"] = { false, false },
  ["camp|2835|1437|060760"] = { false, false },
  ["camp|2836|1436|cc5806"] = { "6e1c1067ac726e1cab", "loop 286 yd (under 300)" },
  ["camp|2836|1439|1d7177"] = { "5bcdab", "1 stops (fewer than 3)" },
  ["camp|2838|1413|72f42a"] = { "1862711d232d", "2 stops (fewer than 3)", 1441, "Thousand Needles" },
  ["camp|2838|1440|88fbe7"] = { false, "leg 4-5: a 2736 yd walk for 144 yd straight" },
  ["camp|2838|1441|f6a38d"] = { "a6a7f3a499c69ad97822143520c235", false },
  ["camp|2886|1426|70d289"] = { false, false },
  ["camp|2924|1411|6bbeb6"] = { false, false },
  ["camp|2924|1432|1b0993"] = { "90a6318fd57d8936458f78ca", false },
  ["camp|2924|1434|52db8b"] = { "46e3543812b826619a391306564522", false },
  ["camp|2924|1437|e3b3a1"] = { "61848364d52b72f55432b92256446a", false },
  ["camp|2996|1440|1261fc"] = { false, false },
  ["camp|2996|1441|1ec4ec"] = { "72265668361c66a5897c86be", false },
  ["camp|2997|1440|1261fc"] = { false, false },
  ["camp|3164|1420|18bbd1"] = { false, false },
  ["camp|3164|1421|564ed2"] = { false, false, nil, nil, { area = "north" } },
  ["camp|3164|1458|493030"] = { "aff0f5a700e4a271c3", false, 1421, "Silverpine Forest", { area = "north-east" } },
  ["camp|3172|1432|e6d144"] = { false, false },
  ["camp|3172|1433|11ae26"] = { "73728b28382d468c4952fb37", false },
  ["camp|3172|1436|ef206b"] = { false, false },
  ["camp|3173|1421|93cd94"] = { false, false },
  ["camp|3173|1432|4623e5"] = { false, false },
  ["camp|3173|1439|994c86"] = { "73b44974353b63db1a645cf57fb547", false },
  ["camp|3173|1440|b3bd62"] = { "a189ffab89ffbba791b37810a4d92a", "leg 1-2: a 718 yd walk for 225 yd straight" },
  ["camp|3174|1420|7ebae2"] = { "5ad1815b523a", "2 stops (fewer than 3); loop 254 yd (under 300)", 1421, "Silverpine Forest" },
  ["camp|3174|1421|5b509f"] = { false, "2 stops (fewer than 3); loop 162 yd (under 300)" },
  ["camp|3174|1431|dc973b"] = { "af136091a35c50e804262afd5478f5", false },
  ["camp|3174|1440|dc8968"] = { "34391634c7ef64d6624fe82d456845", false },
  ["camp|3174|1442|bde3fa"] = { "c0772fc3d8458fdbf787ebe79e79fb", "leg 2-3: no walking path (unreachable)" },
  ["camp|3182|1417|1516c2"] = { false, false },
  ["camp|3182|1424|017b3e"] = { false, false },
  ["camp|3182|1440|dc8968"] = { "34391634c7ef64d6624fe82d456845", false },
  ["camp|3355|1441|adc9e6"] = { "6d05523853f33123912cd364", false },
  ["camp|3356|1434|f26810"] = { false, "2 stops (fewer than 3); loop 207 yd (under 300)" },
  ["camp|3357|1434|f26810"] = { false, "2 stops (fewer than 3); loop 207 yd (under 300)" },
  ["camp|3358|1434|f26810"] = { false, "2 stops (fewer than 3); loop 207 yd (under 300)" },
  ["camp|3404|1417|b53459"] = { false, false },
  ["camp|3404|1443|5afe8d"] = { false, false },
  ["camp|3404|1446|7ce84f"] = { false, false },
  ["camp|3667|1435|35415d"] = { "c1824ecc03798f58008e163d9ef50a", false },
  ["camp|3667|1437|8017f7"] = { "84555872f554618483641533a39bca", false },
  ["camp|3667|1445|aa5331"] = { "63172b64993372b9eb72682464d449", false },
  ["camp|3685|1417|5ffafa"] = { false, false },
  ["camp|3685|1434|e11c62"] = { false, false },
  ["camp|3685|1437|8ddcad"] = { false, false, nil, nil, { winding = true } },
  ["camp|3712|1425|a5b7d3"] = { false, false },
  ["camp|3712|1445|c46426"] = { false, false },
  ["camp|3712|1446|78f563"] = { false, false },
  ["camp|3730|1424|1497e6"] = { false, false },
  ["camp|3730|1440|8d08d7"] = { "71ea10652b01a189ffb3781082d866", false, nil, nil, { winding = true } },
  ["camp|3731|1416|bb0836"] = { "cb8818c2c83d8874f16e9cbcd3f957", false },
  ["camp|3731|1424|9f0f17"] = { false, false },
  ["camp|3818|1434|f26810"] = { false, "2 stops (fewer than 3); loop 207 yd (under 300)" },
  ["camp|3827|1440|1261fc"] = { false, false },
  ["camp|3827|1441|f8c348"] = { "72265668361c31239167a57d6f5558", false, nil, nil, { winding = true } },
  ["camp|3858|1443|d2738a"] = { "aafcd0b3fc28bbebc2b68b70", false },
  ["camp|3928|1423|75aaa8"] = { false, "leg 1-2: no walking path (unreachable)" },
  ["camp|3928|1437|bd58e9"] = { "da5820d2a7ac", "2 stops (fewer than 3); loop 293 yd (under 300)" },
  ["camp|3928|1444|583863"] = { false, false },
  ["camp|4096|1434|69edd8"] = { false, false },
  ["camp|4096|1444|99635a"] = { "93b90a9ca9fb9579ad74343d716381", false, nil, nil, { winding = true } },
  ["camp|4096|1449|5f4a8c"] = { "add27ba202cd", "2 stops (fewer than 3)" },
  ["camp|4306|1413|4f4cd4"] = { false, "2 stops (fewer than 3)" },
  ["camp|4306|1420|a0a12e"] = { "d3b537d364b0d975c8d3f5e3", false },
  ["camp|4306|1434|22c0dd"] = { "41c1913991a273b6f574366273f179", false },
  ["camp|4306|1441|84ae87"] = { "72265667f62457461464d5746f5558", "leg 2-3: a 1345 yd walk for 287 yd straight" },
  ["camp|4306|1443|cea323"] = { "bff36cbef27b645f01b0abf3bba73b", false },
  ["camp|4337|1422|1e239e"] = { false, false },
  ["camp|4337|1445|9e431e"] = { false, false },
  ["camp|4337|1451|d142a7"] = { false, false },
  ["camp|4338|1444|5f9acb"] = { "bf78f5b2a8e19d6af9641245b01639", false, nil, nil, { winding = true } },
  ["camp|4338|1446|9693b2"] = { false, false },
  ["camp|4338|1448|459a90"] = { false, "leg 2-3: a 1008 yd walk for 324 yd straight" },
  ["camp|4359|1436|7321f2"] = { false, false },
  ["camp|4361|1436|7321f2"] = { false, false },
  ["camp|4377|1434|57b134"] = { "6d03024931376b06a86b071c", false },
  ["camp|4402|1418|0cd23b"] = { false, false },
  ["camp|4402|1444|ff1686"] = { "ad4778ae97c2a627b66fe395", false },
  ["camp|4402|1445|cdd27f"] = { "666beb726d05722c07814b05743add", false },
  ["camp|4461|1417|7e8d5f"] = { false, false },
  ["camp|4461|1434|f2f74c"] = { false, false },
  ["camp|4461|1445|cfd230"] = { false, false },
  ["camp|4589|1425|59d602"] = { "5169474d39ad49393f", false },
  ["camp|4589|1447|16a501"] = { "3278ed2fe84d29b8352c992f2faa51", false },
  ["camp|4603|1444|c1fddb"] = { false, false },
  ["camp|4603|1446|a0db21"] = { false, false },
  ["camp|4603|1447|ad1d6b"] = { "64d82063190655091644e91e550841", false },
  ["camp|5051|1413|b203d0"] = { false, "level 1-1 in a 10-25 zone" },
  ["camp|5082|1412|00a5c5"] = { "7aa60e9334fa70288365aa9f", false },
  ["camp|5082|1413|5ad723"] = { "78da9f5dfa146f966a86e712764828", false },
  ["camp|5116|1417|b53459"] = { false, false },
  ["camp|5116|1442|142174"] = { "53ba0c50e964477b1654baf95dfaf9", false },
  ["camp|5116|1443|5afe8d"] = { false, false },
  ["camp|5465|1420|f5cdc1"] = { false, false },
  ["camp|5465|1421|5b509f"] = { false, "2 stops (fewer than 3); loop 162 yd (under 300)" },
  ["camp|5465|1429|bf6659"] = { false, false },
  ["camp|5465|1432|02bab7"] = { "c2860049733b54751e55465e7e7bb1", false },
  ["camp|5465|1438|1dfa7e"] = { false, false },
  ["camp|5466|1411|e6fd0c"] = { "93b71e62d64d61c818839bd68f1b2a", false },
  ["camp|5466|1454|b85b86"] = { "89e1e38ef1ef", "2 stops (fewer than 3); loop 210 yd (under 300)", 1411, "Durotar" },
  ["camp|5467|1412|00a5c5"] = { "7aa60e9334fa70288365aa9f", false },
  ["camp|5467|1413|5ad723"] = { "78da9f5dfa146f966a86e712764828", false },
  ["camp|5468|1421|a9f1b7"] = { false, false },
  ["camp|5468|1439|2bd9b4"] = { "53ba28543beb550b1265a36463d400", false },
  ["camp|5468|1458|e53290"] = { "6d9f5f7a5dbe9c2e9b", "stop 1 is in zone 1421, not next to this one; stop 2 is in zone 1421, not next to this one; stop 3 is in zone 1421, not next to this one; leg 1-2 runs through zone 1421, not next to this one; leg 2-3 runs through zone 1421, not next to this one; leg 3-1 runs through zone 1421, not next to this one" },
  ["camp|5469|1411|a64db5"] = { "7d933e7923467bd2d57e42dea2f4c5", "duplicate of camp|5469|1413|8b0e10 (same item and zone, middles 553 yd apart, 753 yd a stop against 639); no direction word tells them apart", 1413, "The Barrens" },
  ["camp|5469|1413|8b0e10"] = { false, false },
  ["camp|5469|1439|dd3e6b"] = { false, false },
  ["camp|5470|1413|3e863e"] = { "7fb92672b77074b80073fa0374fc0c", false },
  ["camp|5470|1442|7c8edf"] = { false, false },
  ["camp|5471|1440|e6ef4a"] = { false, false },
  ["camp|5471|1442|4ac6ce"] = { "66616c62926e78950e75844573b391", false },
  ["camp|5471|1447|24d2d0"] = { "820cf1922cd88244353648fd62db33", false },
  ["camp|5503|1436|ef69d2"] = { "41ea844d3ced5bae10", false },
  ["camp|5503|1439|564201"] = { false, false },
  ["camp|5503|1440|844516"] = { "18126e22d35822d47f18d5371a245a", false },
  ["camp|5504|1439|5fece9"] = { false, false },
  ["camp|5635|1413|5335fb"] = { false, false },
  ["camp|5635|1421|cf9991"] = { false, false },
  ["camp|5635|1437|1d1cb8"] = { "af952f9ff6415647f347773b631379", false, nil, nil, { winding = true } },
  ["camp|5635|1440|19d109"] = { false, false },
  ["camp|5635|1441|e1bd1e"] = { false, false, nil, nil, { winding = true } },
  ["camp|5636|1425|4c0e41"] = { false, false },
  ["camp|5636|1443|5afe8d"] = { false, false },
  ["camp|5636|1452|e7bc6c"] = { false, false },
  ["camp|5637|1418|bc206a"] = { false, false },
  ["camp|5637|1434|9e7c56"] = { false, false },
  ["camp|5637|1445|5670cb"] = { false, false },
  ["camp|5784|1421|6fd42e"] = { "bd22acb12337c4d52fca750acd8493", false },
  ["camp|5784|1436|c644cf"] = { "44992a42980848f564589d9d449bd2", false },
  ["camp|5784|1437|4ae505"] = { "24e6391cf54326e37525e55434363d", false },
  ["camp|5784|1439|ac1614"] = { "4fedda522d2e70a3478d01fc5dbc3d", false },
  ["camp|5785|1424|ff00d6"] = { false, false },
  ["camp|5785|1434|176739"] = { "5953be4023d53be408", false },
  ["camp|5785|1445|b11116"] = { "922283922364a3946ea08302960195", false },
  ["camp|6149|1423|75aaa8"] = { false, "leg 1-2: no walking path (unreachable)" },
  ["camp|6149|1448|73af47"] = { false, false, nil, nil, { winding = true } },
  ["camp|6289|1413|8fbaba"] = { false, false },
  ["camp|6289|1421|cb6439"] = { false, false },
  ["camp|6289|1433|6b46be"] = { "7ebb3b93f9d69168666747aa", "leg 1-2: no walking path (unreachable)" },
  ["camp|6289|1436|ea04a8"] = { "5702a8716175449bd244992a429808", false },
  ["camp|6289|1439|be77bf"] = { "64948795736c9c63588e95894fedda", false },
  ["camp|6289|1458|cdaa55"] = { "a5d204", "1 stops (fewer than 3)", 1421, "Silverpine Forest" },
  ["camp|6303|1411|feee54"] = { "a358189ef716a248f9a03be7b22c24", false },
  ["camp|6303|1413|294d60"] = { "95dd2f9a4e90", "2 stops (fewer than 3)", 1411, "Durotar" },
  ["camp|6303|1420|eb89cb"] = { false, false },
  ["camp|6303|1429|7c448d"] = { false, false },
  ["camp|6308|1424|1520c2"] = { "726ae5631b16466bd6527bc2933b05", false },
  ["camp|6308|1437|8ac70a"] = { "24e63925e55425e36034363d18db16", false },
  ["camp|6308|1440|6a28aa"] = { "13325625226e34c6f12294721a6452", false },
  ["camp|6317|1432|e60ba5"] = { "82828f8a726a71e2b07143cf", false },
  ["camp|6361|1411|aa0ed6"] = { "a5512ba76283a72410af19caa41608", false },
  ["camp|6361|1413|c63245"] = { "7786567ba5588e56c6aed7ca", false },
  ["camp|6361|1421|a9f1b7"] = { false, false },
  ["camp|6361|1432|a63af6"] = { "82828f71e2b07143cf83d785", false },
  ["camp|6361|1436|464d48"] = { false, "2 stops (fewer than 3)" },
  ["camp|6361|1439|82c7cf"] = { "56462956856c537a1c527beb54394f", false },
  ["camp|6362|1441|628448"] = { "d3f8d9cc487ad2aaddd01ddedc29f3", false },
  ["camp|6362|1443|815082"] = { false, false },
  ["camp|6362|1445|caabdf"] = { false, false },
  ["camp|6470|1413|b3aa17"] = { false, "2 stops (fewer than 3)" },
  ["camp|6889|1412|5ac4a4"] = { "83565282d71a635af164d93370e808", false, nil, nil, { area = "west" } },
  ["camp|6889|1413|597952"] = { "8294ec7e63a181c6298faab89ed9ed", false, 1412, "Mulgore", { area = "north" } },
  ["camp|6889|1436|8fbf83"] = { "656ad894f9ef80c43562d431649639", false },
  ["camp|6889|1438|f78288"] = { false, false },
  ["camp|6889|1439|6ca168"] = { false, false },
  ["camp|6889|1456|ff4d08"] = { "7186c475e6c2", "2 stops (fewer than 3); loop 210 yd (under 300)", 1412, "Mulgore" },
  ["camp|7067|1413|72f42a"] = { "1862711d232d", "2 stops (fewer than 3)", 1441, "Thousand Needles" },
  ["camp|7067|1417|1ff7ad"] = { "5c8971", "1 stops (fewer than 3)" },
  ["camp|7067|1418|2bd939"] = { "36074725e5db266dce629c1c", false },
  ["camp|7067|1451|9cf2de"] = { false, false },
  ["camp|7068|1427|4b4d18"] = { "92673b81c83164d66266292293bc39", false, nil, nil, { winding = true } },
  ["camp|7068|1448|f0ced1"] = { false, false },
  ["camp|7068|1449|6f42e0"] = { "83173b78174376c8418418d481880c", "leg 4-5: a 460 yd walk for 126 yd straight" },
  ["camp|7069|1441|fb34b3"] = { "d26a08c0c872b6492ab80a93b74e76", false },
  ["camp|7069|1443|9369a7"] = { false, false },
  ["camp|7069|1451|e8bb93"] = { "35445e2c042d33f36452f25a497333", false },
  ["camp|7070|1423|2f7f29"] = { false, "leg 2-3: no walking path (unreachable)" },
  ["camp|7070|1434|9e50a9"] = { "3583cd", "1 stops (fewer than 3)" },
  ["camp|7070|1444|366481"] = { false, false },
  ["camp|7072|1417|353c2f"] = { "364da13f8df7408e97358e7a", false },
  ["camp|7072|1424|10d3c0"] = { "933b058f5a419f3c3da1cce0943bef", false },
  ["camp|7072|1443|e642ae"] = { "48f17951e16862436454b38953b28b", false },
  ["camp|7075|1428|17144e"] = { "995943b2a995ce5818cdc578c41620", false },
  ["camp|7075|1446|cb4fdf"] = { false, false },
  ["camp|7075|1451|9cf2de"] = { false, false },
  ["camp|7076|1428|d4f344"] = { "4a89f75b69c68c49ff9e751670e6f9", false },
  ["camp|7076|1449|82a3c7"] = { false, false },
  ["camp|7076|1451|2d15fb"] = { false, false },
  ["camp|7077|1427|4b4d18"] = { "92673b81c83164d66266292293bc39", false, nil, nil, { winding = true } },
  ["camp|7077|1448|f0ced1"] = { false, false },
  ["camp|7077|1449|6f42e0"] = { "83173b78174376c8418418d481880c", "leg 4-5: a 460 yd walk for 126 yd straight" },
  ["camp|7078|1448|f0ced1"] = { false, false },
  ["camp|7078|1449|6f42e0"] = { "83173b78174376c8418418d481880c", "leg 4-5: a 460 yd walk for 126 yd straight" },
  ["camp|7079|1423|2f7f29"] = { false, "leg 2-3: no walking path (unreachable)" },
  ["camp|7079|1427|a97b3b"] = { "26e5d72d56d0", "2 stops (fewer than 3); loop 213 yd (under 300)" },
  ["camp|7079|1444|366481"] = { false, false },
  ["camp|7080|1423|2f7f29"] = { false, "leg 2-3: no walking path (unreachable)" },
  ["camp|7080|1448|6c6c04"] = { false, "2 stops (fewer than 3); loop 220 yd (under 300)" },
  ["camp|7081|1446|26fb18"] = { false, false },
  ["camp|7081|1451|e8bb93"] = { "35445e2c042d33f36452f25a497333", false },
  ["camp|7082|1451|e8bb93"] = { "35445e2c042d33f36452f25a497333", false },
  ["camp|723|1433|11ae26"] = { "73728b28382d468c4952fb37", false },
  ["camp|723|1436|ef206b"] = { false, false },
  ["camp|729|1431|c584c5"] = { "a46947a04bdf", "2 stops (fewer than 3)", 1436, "Westfall" },
  ["camp|729|1436|4a63b0"] = { false, false },
  ["camp|729|1441|00d6e1"] = { false, false },
  ["camp|730|1420|33036f"] = { "9d6223", "1 stops (fewer than 3)", 1421, "Silverpine Forest" },
  ["camp|730|1421|cb6439"] = { false, false },
  ["camp|730|1436|ea04a8"] = { "5702a8716175449bd244992a429808", false },
  ["camp|730|1437|a519b0"] = { "24e63925e55444e28b34363d18db16", false },
  ["camp|730|1439|b8169c"] = { false, false },
  ["camp|730|1458|cdaa55"] = { "a5d204", "1 stops (fewer than 3)", 1421, "Silverpine Forest" },
  ["camp|731|1436|ef206b"] = { false, false },
  ["camp|765|1421|960662"] = { "b375fcb9f5beb4b57d", false },
  ["camp|765|1436|c389d1"] = { "4d18164dd9434aca6a51eb12", false },
  ["camp|765|1437|060760"] = { false, false },
  ["camp|765|1440|696b17"] = { false, "2 stops (fewer than 3); loop 163 yd (under 300)" },
  ["camp|769|1411|e80dd6"] = { false, "duplicate of camp|769|1454|036ab1 (same item and zone, middles 775 yd apart, 566 yd a stop against 136); no direction word tells them apart" },
  ["camp|769|1426|70d289"] = { false, false },
  ["camp|769|1429|180eb1"] = { "92abfb9f7cb8666e0b54bdef747ce0", false },
  ["camp|769|1436|ef206b"] = { false, false },
  ["camp|769|1454|036ab1"] = { "8d21b589f17c8491e5", false, 1411, "Durotar" },
  ["camp|774|1411|b567de"] = { false, "2 stops (fewer than 3)" },
  ["camp|774|1429|f0e464"] = { false, "2 stops (fewer than 3)" },
  ["camp|785|1421|960662"] = { "b375fcb9f5beb4b57d", false },
  ["camp|785|1436|c389d1"] = { "4d18164dd9434aca6a51eb12", false },
  ["camp|7909|1419|ab00e1"] = { false, false },
  ["camp|7910|1419|701587"] = { "70ebeb666b0e591a0c6d99f395392f", false },
  ["camp|7910|1446|39c4a9"] = { false, false },
  ["camp|7912|1418|2bd939"] = { "36074725e5db266dce629c1c", false },
  ["camp|7912|1443|e4348c"] = { false, false },
  ["camp|7912|1447|8dc86f"] = { "90ed0e912dff81ccfdbe325ac0c337", false },
  ["camp|7972|1422|646f0f"] = { false, false },
  ["camp|7972|1423|c98159"] = { false, "leg 1-2: a 9792 yd walk for 1605 yd straight" },
  ["camp|7972|1452|337897"] = { false, false },
  ["camp|8146|1423|414f72"] = { "83565653765e337ad0456b1a8149ef", "leg 1-2: no walking path (unreachable)" },
  ["camp|8146|1446|ce45df"] = { false, false },
  ["camp|8146|1452|f7515e"] = { "a4d36c90a26282026aa4d9ebb2666a", false },
  ["camp|814|1436|6e3908"] = { false, false },
  ["camp|814|1437|5b6a11"] = { false, false },
  ["camp|814|1440|d1a8e4"] = { "9d30b198f089", "2 stops (fewer than 3)", 1413, "The Barrens" },
  ["camp|8150|1418|2bd939"] = { "36074725e5db266dce629c1c", false },
  ["camp|8150|1427|b75a5b"] = { "d16c07da9c24db5b37760662a18a14", false, nil, nil, { winding = true } },
  ["camp|8150|1447|8dc86f"] = { "90ed0e912dff81ccfdbe325ac0c337", false },
  ["camp|8151|1425|b20c8b"] = { false, false },
  ["camp|8151|1434|c6f62d"] = { false, false },
  ["camp|8151|1446|4b8a5c"] = { false, false },
  ["camp|8152|1425|7d57c2"] = { "a1cb1aad0b16ac4c07a2cd01a24bd6", "leg 1-2: no walking path (unreachable)" },
  ["camp|8152|1434|030fe3"] = { false, "2 stops (fewer than 3)" },
  ["camp|8152|1435|ec5fdc"] = { "cd873fc76674c107be", false },
  ["camp|8153|1425|1e180d"] = { false, "leg 1-2: no walking path (unreachable)" },
  ["camp|8153|1434|e55e37"] = { "74765e72f5547c265e7586e565e94f", false, nil, nil, { winding = true } },
  ["camp|8167|1425|a5b7d3"] = { false, false },
  ["camp|8167|1446|78f563"] = { false, false },
  ["camp|8167|1447|ac6f9d"] = { "def462dd6506c03c078ddb0add224e", false },
  ["camp|8168|1419|7d3396"] = { false, false },
  ["camp|818|1413|920e09"] = { false, "2 stops (fewer than 3); loop 272 yd (under 300)" },
  ["camp|818|1432|182aa7"] = { "5b93cf", "1 stops (fewer than 3)" },
  ["camp|858|1440|1261fc"] = { false, false },
  ["camp|9260|1434|75f85a"] = { false, false },
  ["camp|9260|1446|ea7269"] = { false, false, nil, nil, { winding = true } },
  ["camp|929|1424|89610c"] = { "275d4327bc62", "2 stops (fewer than 3); loop 235 yd (under 300)" },
  ["library|cloth-14047-139|1423|ada1da"] = { "d09cf5d05da56148fd65282dc3d824", "leg 1-2: a 589 yd walk for 123 yd straight" },
  ["library|cloth-14047-28|1422|6aa4ab"] = { false, false },
  ["library|cloth-14256-16|1447|83c43c"] = { "9db40caa52cd841316", false },
  ["library|cloth-14256-361|1448|0acfb9"] = { "5fcae555caab67f3436ed2776e1dfb", false },
  ["library|cloth-2589-38|1432|c87e3d"] = { false, false },
  ["library|cloth-2589-40|1436|9a4edd"] = { false, false },
  ["library|cloth-2592-331|1440|2783a2"] = { "cf97f76495478459e38d4a0ccbcd09", false },
  ["library|cloth-2592-406|1442|161ea3"] = { "53ba0c477b1654baf9bda94fad4820", false },
  ["library|cloth-4306-33|1434|1c555e"] = { "41c1913991a273b6f574366273f179", false },
  ["library|cloth-4306-405|1443|362338"] = { "bff36cbef27b645f01b0abf3bba73b", false },
  ["library|cloth-4338-357|1444|628a30"] = { "bf78f5b2a8e19d6af9641245b01639", false, nil, nil, { winding = true } },
  ["library|cloth-4338-440|1446|2a5393"] = { false, false },
  ["library|elemental-10286-361|1448|427f52"] = { "94b3438f52c0820354789425814449", false, nil, nil, { winding = true } },
  ["library|elemental-10286-490|1449|df2f10"] = { "72f32b7f7368ae953ba18527831441", false },
  ["library|elemental-7067-3|1418|68f2b6"] = { "36074725e5db266dce629c1c", false },
  ["library|elemental-7067-45|1417|d60f16"] = { "5c8971", "1 stops (fewer than 3)" },
  ["library|elemental-7068-361|1448|44af5a"] = { false, false },
  ["library|elemental-7068-490|1449|cc1c0a"] = { "83173b78174376c8418418d481880c", "leg 4-5: a 460 yd walk for 126 yd straight" },
  ["library|elemental-7069-1377|1451|e76513"] = { "35445e2c042d33f36452f25a497333", false },
  ["library|elemental-7069-405|1443|5190c6"] = { false, false },
  ["library|elemental-7070-139|1423|945267"] = { false, "leg 2-3: no walking path (unreachable)" },
  ["library|elemental-7070-357|1444|8299a5"] = { false, false },
  ["library|elemental-7075-1377|1451|cacee7"] = { false, false },
  ["library|elemental-7075-46|1428|8fd7cb"] = { "995943b2a995ce5818cdc578c41620", false },
  ["library|elemental-7076-46|1428|443322"] = { "4a89f75b69c68c49ff9e751670e6f9", false },
  ["library|elemental-7076-490|1449|73e832"] = { false, false },
  ["library|elemental-7077-361|1448|44af5a"] = { false, false },
  ["library|elemental-7077-490|1449|cc1c0a"] = { "83173b78174376c8418418d481880c", "leg 4-5: a 460 yd walk for 126 yd straight" },
  ["library|elemental-7078-361|1448|44af5a"] = { false, false },
  ["library|elemental-7078-490|1449|cc1c0a"] = { "83173b78174376c8418418d481880c", "leg 4-5: a 460 yd walk for 126 yd straight" },
  ["library|elemental-7079-139|1423|945267"] = { false, "leg 2-3: no walking path (unreachable)" },
  ["library|elemental-7079-357|1444|8299a5"] = { false, false },
  ["library|elemental-7080-139|1423|945267"] = { false, "leg 2-3: no walking path (unreachable)" },
  ["library|elemental-7080-361|1448|10e9fd"] = { false, "2 stops (fewer than 3); loop 220 yd (under 300)" },
  ["library|elemental-7081-1377|1451|e76513"] = { "35445e2c042d33f36452f25a497333", false },
  ["library|elemental-7081-440|1446|4cca60"] = { false, false },
  ["library|elemental-7082-1377|1451|e76513"] = { "35445e2c042d33f36452f25a497333", false },
  ["library|elemental-7972-139|1423|c460db"] = { false, "leg 1-2: a 9791 yd walk for 1605 yd straight" },
  ["library|elemental-7972-28|1422|dbb307"] = { false, false },
  ["library|herb-arthas-tears-1422|1422|a05fa1"] = { "75e20c89a3b68da5278857158287a377b97a821a1f84db12878caf7d5cc9729bb2765aba7aea2d66da0668cab064eb1e615a84541a174d79ae4ef9075b38ad6b187370f8107727937686bc72c5c67f05457412ba6c82ab", false },
  ["library|herb-arthas-tears-1423|1423|7f65db"] = { false, "leg 9-10: a 873 yd walk for 259 yd straight" },
  ["library|herb-blindweed-1435|1435|8c3d27"] = { "1b45ce28a5fa40d66e4b960a56e5635aa6445ff58969d5de73269e7db58f8e05639cb585ada33fd666b6d39999ccbac991c86b56d7cf4c47e043683d3238ca25da6625d92c", false },
  ["library|herb-briarthorn-1431|1431|4c8d54"] = { "0495bd0c97960ad93719fc091f4ce1300c202dfad23c6a6840cafd536aa75c2be8609af3aa78b39ae7475624643ee4c035b4e125346a2eb6e84af6644c65205705c65666bb5c584159d8fe4fb8e14bb8102618f51fc7d5", false },
  ["library|herb-briarthorn-1436|1436|f17856"] = { "5894345c750e52a64e4fc6d74c17e050a87d4058cc4d18fa56d8ef58ca0651ab3950dcb64eddc55f6d9765ccb25f5c2c637af56dbb5d6b3a5b6d28dc6e57705f67605a562f5e85a565a4e5", false },
  ["library|herb-bruiseweed-1440|1440|ed1f18"] = { false, false, nil, nil, { winding = true } },
  ["library|herb-bruiseweed-1442|1442|fb5f7b"] = { "5100dc57b1215e213a5fd2946582fd7d65307dc5b281162eaab860bc996062ea995dda75594aa6503a6b482b8146fafc4939fc4e996153e9d25af9f35dd8276666fc74d7807146cf5e135659c2c14c12665281f9", false },
  ["library|herb-dreamfoil-1447|1447|fde432"] = { false, false },
  ["library|herb-dreamfoil-1449|1449|148d8d"] = { false, false },
  ["library|herb-earthroot-1426|1426|cb3b49"] = { "5ad9335769975ea9d964fa007889e97dfa378e39a2972a14ac4967b45985b258d8adb80aa888c7a5687ca379029ee9339c888596d8e894594c7dd9197e98907a198672b9776728ea", false },
  ["library|herb-earthroot-1438|1438|8b6653"] = { "60245c66a43e6554bd69e4e671a5057155c172764967f5b562f65067c6b07177c77378bc71bbab686cca620cb5670c286b4bee6a6b1d65ab5f62fb095f1a8e675a2165d9816929006d08a166a7ae5cf6c559f65f5965d8", false, nil, nil, { winding = true } },
  ["library|herb-fadeleaf-1434|1434|3bb145"] = { "39f1e23c02264eb3eb5bf924569a7556ead467b85967b80a5dc4525854285e73b47182fb76534874d2f07882397921967341756a31df62b27a6032d85c03185852ac5001f04482433f41eb", false },
  ["library|herb-fadeleaf-1445|1445|edd641"] = { "5ef2f26c53077a428d84e4eb6db6b26e27576c986070c8847758437648f77729e97d19e8824abc7c4ad47fbb69775b69721c35647b50555b875c8b356c2a226bf9a36759035d783d70c45c6fa3d364137e5943c0", false },
  ["library|herb-firebloom-1427|1427|18de7b"] = { false, "leg 9-10: a 370 yd walk for 121 yd straight" },
  ["library|herb-firebloom-1446|1446|a74af2"] = { false, false },
  ["library|herb-ghost-mushroom-1425|1425|ee1fa6"] = { "93365f98e6bd934d0d926d8d8c3d838e9ae09106e3", "leg 2-3: no walking path (unreachable)" },
  ["library|herb-golden-sansam-1447|1447|ec38b2"] = { false, false, nil, nil, { winding = true } },
  ["library|herb-golden-sansam-1449|1449|84607a"] = { false, false },
  ["library|herb-goldthorn-1434|1434|89fbfe"] = { "3421f13c019f4021a24a91484b02854c632e51a2a67b640a78858377264a7906d66d46656246165db71d62f955524b0646cd154b9a944b095140e87e45f84b4ec8b851f89d58b84f5287154c66d74976924e460b", "leg 26-27: a 322 yd walk for 102 yd straight" },
  ["library|herb-goldthorn-1444|1444|171a3c"] = { "6501606b614e6be2496d130f6cf3b57224227d350380459fc309fb9e2983924973791a2275dabf3b8a9e3f0a5a75d7ff76f75475c69e7425ba6c05b86e341e68e3fc62f3fb5ff41060834764038b67233e66f2a760b279", "leg 20-21: a 1820 yd walk for 468 yd straight" },
  ["library|herb-grave-moss-1443|1443|2f279a"] = { "69e69d65c7a870b89880493e8619128b496d8bea0c8759d862ec2795ce339d2e85a58e80a71ddea52d32a2aaf2ba2993b8f7cf9aa5c98ce5dd76067d", false },
  ["library|herb-gromsblood-1419|1419|696f49"] = { "7de28073332e6574c066559d6b66567185007525ff7876ba7b48058a08ea9119379888f6a0d8ec9d385996880991084f9fc6dca3751f9795b988e5f89084ee99343c90e3988244a5", false, nil, nil, { winding = true } },
  ["library|herb-gromsblood-1448|1448|f66e77"] = { false, "leg 6-7: a 882 yd walk for 288 yd straight" },
  ["library|herb-icecap-1452|1452|46398b"] = { false, "leg 5-6 runs through no zone" },
  ["library|herb-khadgar-s-whisker-1434|1434|f9df7b"] = { "37416d3cc2884e25f44a66484f565f4e46cb4887164527dc4b48803f98913c78b6449984436a183e9a29437abe4bdb574d69454f187752a6cf7784b14f13ca4e63404d32ec5091f14c91834731df4742693f722e", false, nil, nil, { winding = true } },
  ["library|herb-khadgar-s-whisker-1444|1444|7ba5ae"] = { false, "leg 10-11: a 340 yd walk for 93 yd straight" },
  ["library|herb-kingsblood-1434|1434|32cbce"] = { "4a01934d51b156e1d07a01fc5d460b68b69267c8025bf934554a5f526b9850dac74369a03e487f51797452a84d4836d24c57055106fe53368d5373e151739b4e336a51531e5563034fe29e42d29948c250", false },
  ["library|herb-kingsblood-1437|1437|988888"] = { "31443833b4d12f554226855722d5f72ed5d73c17c84ef6ec5095cb5ca51b68e56e70d705aa685aa856fd9ee64999a54c7285836d24b06913e762b3b158637d5fc4795444784814dc4505983f249b39a46f", false },
  ["library|herb-liferoot-1434|1434|d8fcc3"] = { "3041d23612753b38333ba89a3e78eb41196c3e1a24467ade4b4ac947a95b47b8f341081a4577a146073f45d6e54af6065b23bc6681e958d3715743c154c3804d241b4b03833f8166", "leg 8-9: a 636 yd walk for 122 yd straight" },
  ["library|herb-liferoot-1445|1445|5d5503"] = { false, false },
  ["library|herb-mageroyal-1436|1436|ee4252"] = { false, false },
  ["library|herb-mageroyal-1439|1439|a056be"] = { "6e93db67c55c62f56861a5d868e62a68367a6157ef64383062c8dc60f9286069c3649a0e60dab45f9b4b5edbda61fc615ceccb588d145a1d8e583e325d2dcb631de66b8ba36bcac5707a456c79096b88166ea633899358", false, nil, nil, { winding = true } },
  ["library|herb-mountain-silversage-1449|1449|471b96"] = { "50130e44a4be4015383e962033c6343c47523397c63a680638e9e8451b2e49fc9750bd01659d8a728e07813df093ce0e9ced8989588c79c89277977f8527ad86a7288c476cb1a3189ee25792620581c19b645268", "leg 22-23: a 274 yd walk for 91 yd straight" },
  ["library|herb-mountain-silversage-1452|1452|be8951"] = { "7a614c3f379449478053573a8254208d141b91745394053390455794d6d38a773984677c8f38be97b93094c9b794eabe917b259d6c10a64bc0a31a579e587d9b773fa2c5259ed4b4a2c3f7a1032e88b2ca8203677da2b9", "leg 1-2 runs through no zone; leg 4-5 runs through no zone" },
  ["library|herb-peacebloom-1426|1426|1845fc"] = { "46a5ea47c6c04a87154246c042d7734897c24c58454828a357e93d59a99b5e39bd6549be6898ee6dc8f16f3a809fe8f8a8b81c71a9506ec7866045d25865b355c53d50363a4af63f", false },
  ["library|herb-peacebloom-1438|1438|9480cf"] = { "6184815df5175c259d64a60f5f867161870f6117ad6947c06a68816698df67c9a662eabb669b106b9b83698ca56e5bd771bb36843a909c2a889b78bb7027596ae72470e6ed71264d6fb58f77754e7124b46ab493690557", false },
  ["library|herb-plaguebloom-1422|1422|92288e"] = { "6f759274964d78e71676a82474588e6148d15d79327a988b888a95b06c6498e9a89f1967a38916a677779a288c9088678a37f181583d7e971d7755b379c4f4", false },
  ["library|herb-plaguebloom-1423|1423|15da1c"] = { "3e83d539c4363ed50436a5cc2a1523233a3e2b8a5634fb1942ba20517aef49fb16457bcf36ecbe2bfc87394da245fd78528d58572bbb5b1968852c7f9cfbf8b5c26f5a84725a65e94fb67b43562a4cb54e46c41c", "leg 4-5: a 729 yd walk for 242 yd straight" },
  ["library|herb-purple-lotus-1425|1425|6e7a07"] = { "3bb9574f6ab5510bc05cbbb966ea777a3b33816acc89aa9e92fa3596dad9937b9a97fcb49ecc63a3fc0ca7ab5cad5c9dae3bd3affb28a80ab29396e17986b67436ab7fa88651f950", "leg 7-8: no walking path (unreachable)" },
  ["library|herb-purple-lotus-1444|1444|d0cbd2"] = { "68b1716401b56811e865a22260620962626a44982a41683a4588ce4158d63d2a2d429a31924b1d920b9a9b5b08987ab39a3a5f9d28be8fe72182233988c29a84629d81529d7e927a", false, nil, nil, { winding = true } },
  ["library|herb-silverleaf-1426|1426|cf2f21"] = { "48c5f84cb65548169c43f73249b71b4ee6f048979f4d08164f686d4af8a951b8cc52093a5ff9a466396c72c93980d9a0a3797eb6184bb1982479c70776a6a070d52a6d74e3604591", false },
  ["library|herb-silverleaf-1438|1438|590381"] = { false, false },
  ["library|herb-stranglekelp-1434|1434|7e868b"] = { "14a1cb23a21f2ba27833830436f34f48544b4a75345755c143fb154c2e4e39bd1936ac963a7b0036daec36ba473a9a203749a93a497c38790b37488738383639c7d538d7504406e93604023003a0", false, nil, nil, { winding = true } },
  ["library|herb-stranglekelp-1437|1437|13ed5d"] = { "28c37b3942e840d2bf2f597029d9702459fc1d3a6d18cae2101ae10c9a680c29a912a9b50f08b707c89807d7d80fd7eb1807771116df1ab6401da58b1b94db217496219406272420", false },
  ["library|herb-sungrass-1425|1425|2b44e9"] = { "2e88292f18b03808f944a9d84bea79503a255859d55e59686f2ab381ba897eda0d82e93586380189c78e8a369583e6cb7f078e7688297868c574d9327178ac68a7fc60a8b96048345e575b57f77f4b68964318d6386868", false },
  ["library|herb-sungrass-1444|1444|4a4942"] = { "71b1ab7202208353bbb4d633b9f6189a19ac91da6e8ddb3a8ebbdd8b0b728a4b208a7aab9249c29578e999f82d91a7928d87ec8577be88376f8095578084e680447077a3df6fa3836bc3f360b3b761d3496aa2946d01fd", false, nil, nil, { winding = true } },
  ["library|herb-wild-steelbloom-1434|1434|69b947"] = { "2fa19f3511953c92473db2a04192c04642d84bf2424512294471714ba1204f91775292c35613de8293275359e5530a3c55fad054ab2e47aa4a41fa274499d84809ed4b199f5168d14d485c4508c7", "leg 22-23: a 521 yd walk for 111 yd straight" },
  ["library|herb-wild-steelbloom-1442|1442|bfd4ed"] = { false, "leg 26-27: a 399 yd walk for 107 yd straight" },
  ["library|herb-wintersbite-1416|1416|ce71f8"] = { "5e362452079e5a57ed5318615dc917644995694a2570aa1f7c28ad89a6b97bc69f7355c170682e", false, nil, nil, { winding = true } },
  ["library|ore-copper-vein-1426|1426|d2cbef"] = { "3e37563cb8353778663ba89c60b896807a1aa8c910ac899bb0e91db53917b67869bb78a3b917ec6d780c67c7d16d475f6aa5fa6495f86156dc68775b63a7a4", false, nil, nil, { winding = true } },
  ["library|ore-copper-vein-1429|1429|84482a"] = { "4f08d74a599741c97b47ea97518b4f490b59414add35fb2e351c333dfd8036bf2a4ace18631d17687ca48facd9989c7ddaecd6a9ab669a4a519d78779cf7bb6d87f0", false },
  ["library|ore-iron-deposit-1417|1417|fecf0a"] = { "4542f74eb2eb58036c5c440bd84533ac9bebb29cd9a9dd0e907c3e889c348accba48ae1a3f4ed7386e39311eec2eee4f313d6d368d3c3d4dab575ac35949e53f25d931155b4344da4eb53751a3a7", false, nil, nil, { winding = true } },
  ["library|ore-iron-deposit-1434|1434|f5d4c4"] = { "45d14549e1205f302476d10c7e20f47d31558204616a46c16cd76a6e97c06169235c595e5a1a44513a774b399d4d086c3f28d940a8684996894342e241e27546b2e14b12734c51ee46422c45219f", "leg 8-9: a 729 yd walk for 187 yd straight" },
  ["library|ore-mithril-deposit-1425|1425|f9bc67"] = { "5016cd55d69765f7036ce6a574f62e782559a4529598b6ea9356be8e2724af4c259c2e5f759b0a69597967fa8d5efacc5afbf855bc294eabf04d6b21564a6550099d460b09416a503bb9904d18cb", "leg 10-11: no walking path (unreachable)" },
  ["library|ore-mithril-deposit-1446|1446|2082a2"] = { false, false },
  ["library|ore-rich-thorium-vein-1423|1423|e9aa9d"] = { "0a88a309d9635d18fb6a98d98b1a63931a8b919b128d3b69bd6abdb94a1fbcd9b5bfd800b6a745aff684aa6628a5351e9e24caaf243cbbc497b36331bb92e4b2e201a7439f9e240f8c74616ef82a66f78d5e9823", "leg 9-10: no walking path (unreachable); leg 6-7: a 884 yd walk for 98 yd straight (on the Classic map)" },
  ["library|ore-rich-thorium-vein-1447|1447|9505ce"] = { false, "leg 3-4: a 710 yd walk for 208 yd straight" },
  ["library|ore-small-thorium-vein-1451|1451|1b571b"] = { false, "leg 12-13: a 486 yd walk for 128 yd straight" },
  ["library|ore-small-thorium-vein-1452|1452|d3f0d4"] = { false, "leg 8-9: a 475 yd walk for 96 yd straight" },
  ["library|ore-tin-vein-1433|1433|6e0d6b"] = { "36c2772ea3303294492fc55536064149a5f747246654735e5c13f55e54d465359a66c6ad877c71d486cf8927817021a363e22855d1204ba1d74872fa3bf3f2", "leg 2-3: no walking path (unreachable); leg 21-1: a 545 yd walk for 141 yd straight (on the Classic map)" },
  ["library|ore-tin-vein-1440|1440|2b72c6"] = { "0e225914a2521a520d1893cc1da4542a24f52d45b02ca6613f257a49c57456247965854d6805d56bf5ee67168b788752bdd850c9ba0fceaa06d84bbed85c2bcb2bacb49952a5fb0939269f2e378d26572516083d", "leg 12-13: a 652 yd walk for 140 yd straight" },
  ["loop|Arthas' Tears|1422|a4960b"] = { "4d79ae4ef9075b38ad6b187370f8107727937686bc72c5c66c82ab7412ba75e20c89a3b68da5277f05458857158287a392889f9c2881a107e0a829259a89d090aa3084db12878caf7d5cc9729bb2765aba7aea2d821a1f77b97a66da06688aad64eb1e615a84541a17", false },
  ["loop|Arthas' Tears|1423|797215"] = { false, "leg 1-2: no walking path (unreachable)" },
  ["loop|Arthas' Tears|1448|dc82c6"] = { false, false, nil, nil, { winding = true } },
  ["loop|Black Lotus|1423|4ecd9a"] = { false, "leg 6-7: no walking path (unreachable); leg 5-6: a 750 yd walk for 230 yd straight (on the Classic map)" },
  ["loop|Black Lotus|1428|c52890"] = { "2694d932f7a150b9df82c8b48229e49399dbc3c793d4961baa366fa195e78be5d76dd5c15b07d3", false },
  ["loop|Black Lotus|1451|380a1b"] = { false, false },
  ["loop|Black Lotus|1452|09ada2"] = { false, false, nil, nil, { winding = true } },
  ["loop|Blindweed|1435|1a5317"] = { "1b45ce2795fc40d66e4df67956e5635ff58969d5de7f45978ef56e9dd534a30417ada33fbd126bd6c3e5d92577d666b6cc0600bea4d9b1e533a196198f96d0916821c9687ccb7759daf866e0395ad39999ccbac9d7eb6bc96ccec0bbc1aefa7b8e48ff80b6807276cc6737765aa6445727b14d386843683d3238ca25da6625d92c", false },
  ["loop|Blindweed|1449|d1409d"] = { false, false },
  ["loop|Briarthorn|1411|6b5f74"] = { "8df1f0916278a0b4dea0645f9f71fe9f21509ee0e19d607699c1219a91a19c71cf9ae220", false, 1413, "The Barrens" },
  ["loop|Briarthorn|1413|4be84f"] = { "66a3126742827d21919160ef95a14d91718f8db15a89b19789a2348ed3c593540d9c53e699a4d4a43556a1c6fba26768a0a7e79f3834a038a29d38b19328768d380193380e96b7f497783f9b88129d07979e37299d268c9806209725e997a5618843e78aa44a8cb4e590856e8f65f98c367c8ff6ba8bb7198916e685c79287582a84387980b81380b87e7f68c67e99237e59b37e6a0b7c2d107cddea7a4c6e7babd07a5a217a68837a77d67db75c5f944a", false },
  ["loop|Briarthorn|1421|53e089"] = { "71a8288548fd8519b4878a4981eafd80fc0e7bec25760c96772d2d817ccd8a0c58916c8a990cafa19caba7cc479cfc2d8ccb928e4aa28f19cb8f48c287e8708487d688f77285071489c6cb8a953983d5927d952f77e55a7f05c38176527b367c", false },
  ["loop|Briarthorn|1424|0df919"] = { false, false, nil, nil, { winding = true } },
  ["loop|Briarthorn|1431|e73ba8"] = { "0495bd0c97960ad9372dfad219fc091f4ce1300c203c6a6840cafd536aa75c2be8609af3785b93946c589abafa9ca920a3082eadf764aa78b3b40a64c13a43bb4b24c3cb94caaa6fd4c8cdd02681cc15d5d65549cbd513c3f4c6c005f6a8f507ae047da6141d9654f39aa5f49ae7478c591f61b97959d8fe5c58414fb8e14bb8104af6645666bb5705c65624644c65203ee4c035b4e125346a2eb6e82618f51fc7d5", false },
  ["loop|Briarthorn|1436|1c7a6b"] = { "4058cc4d18fa50a87d56d8ef58ca0651ab3950dcb64eddc55f6d9765ccb25f5c2c637af56dbb5d82cc6b8f5be99e1b98a6fbafa08a5b950a598d5a158acad9827b3675eac96b3a5b6d28dc6e5770857833a0b8f69b37f29f05fda1139d8985db77e52974d32a65a4e55894345c750e5ca5d95f676052a64e4fc6d74c17e0", false },
  ["loop|Briarthorn|1437|670e13"] = { "2cb6022fa4fe3bd3f05a632861534867f48c6fb40c76b46b73b5517f575585b7288a16e28ff5dd8e855789b5a784051687642c93049797f3e69ef411a1748a9c25c4a545f2ac15dcab36d7b02748a7779ca196e999e7bfa05875afd837a6e9039fa989a6bb619f3ba59c7c7c884a517e780075677673f6c06f559264457457f47857054e4815e04a174443f7d13cc8713a290337e830", false, nil, nil, { winding = true } },
  ["loop|Briarthorn|1440|5338b1"] = { false, "leg 7-8: a 2208 yd walk for 583 yd straight" },
  ["loop|Briarthorn|1442|fa2334"] = { false, "leg 16-17: a 570 yd walk for 163 yd straight" },
  ["loop|Bruiseweed|1411|4575c1"] = { "7732da78731b79a3567e933395525f9751f49d70d69e909b9be0989581d694921a92420192223c7c02d77ab313", false, 1413, "The Barrens", { winding = true } },
  ["loop|Bruiseweed|1413|cf17d7"] = { "2f24076132406201e66561bb75a54e7745857885527aa5397dd53a7cf59a7445b46ec7006927606b479a6a880394c7a698076d9c076e9ee7489d48859ed8c09fb9129288b78b486786f93a84f94b8199657a59607a1b167e9b147bfb6e735b47741b09712afe6dab086acaf5707b3f6c2b7e6faba57d7d907d4dc376fdc4746dce743d4572ad106add2c678ce15a1ed5589dd9", "stop 1 is in zone 1443, not next to this one; leg 1-2 runs through zone 1443, not next to this one; leg 49-1 runs through zone 1444, not next to this one" },
  ["loop|Bruiseweed|1421|1af596"] = { "769af57a0b64ac3d8c97baad9efa19a3c9d6c5370ba3c9219719e97d27787828397818bf7fc908", false, nil, nil, { winding = true } },
  ["loop|Bruiseweed|1424|248f29"] = { "2947b02d68794648c75d989d60e9e5675ac4732a2d6b298e7177a27c182093a86295a936a5c8a7aa5b22b35a47b4d8e2cb874ec6167ebbb509b5f49cd094e7c7e47bbc2368a7e21271a57268765f4d269954345b3fd3953252a14474fd3e8566384685", false, nil, nil, { winding = true } },
  ["loop|Bruiseweed|1433|84555b"] = { "3c6a41476c30526b6b5f3b5c62acea71eb55952bb19d8ca3a65d24b18caebcbbebc71bbed8299ad0190fcee7e2d82765cfd5cac5d751c108f9c1e9eab3fb5ba15b22991a39afa9b5aa58db9e07d083971a7e25e77e83b47982c166529c57216c63f69f", "leg 12-13: a 3439 yd walk for 242 yd straight; leg 19-20: a 563 yd walk for 86 yd straight (on the Classic map)" },
  ["loop|Bruiseweed|1436|ca7b73"] = { "4e8c67561bd76139276f38dd69279959a87350c72d5f473a6a268270e4056842c86f02b37b94017d533190b31796d26f9c22f39913969e44058e04a79716e792e7b590f8668b28c49b0966a12b2aa88c5d9e6c306f3b7a6c2aa8745d13645d63", false },
  ["loop|Bruiseweed|1437|7815e0"] = { "1ceace218a7b29ea313909c63e08ec57b79e5a672179471781384788fa02892aac7afbe5892c2e8bdcac97abb6a7dbd9ab5ac8ab1a3aab5995b696ebb0c590a8e4d8a344f18a34b07942ac6c037066d34858b28f44a42d5284bc53d6934e073548072245679821993a", "leg 11-12: a 988 yd walk for 311 yd straight" },
  ["loop|Bruiseweed|1440|10c623"] = { "21f45126c50d3995023026aa3ec7da42181a4da72a5006335878a35349976579ef7879d77ff97d8a09ba8da9dd905a298b6a3d8e6b58882b8691cc879d4ca19b2bbf978b64941a4495392b9f39c7ab9905aa68a4cbe9c8c6baf6b24bd0b8abd4c17befd15cc6d42c64d9ac6ae13ce6e24c4eec5989eca843e6a749d1582dcf57ccc72719c736bf61759251350e2962842744072373fd", "leg 26-27: a 1714 yd walk for 333 yd straight" },
  ["loop|Bruiseweed|1442|55c36d"] = { "46fafc482b81503a6b594aa65dda755af9f35dd8276666fc7146cf74d78082a6f789173e9e87a7a767c8aab86099d98ca24a1b958bb8975d209bed92a3cdcab18e84bd9e5ec49e59c2cf1fcb0f07d03e84d54d6fc9dd9bbc9960bde870c8c84ac4b716bd0710bd0780b8e794b3369f89256b81162e7dc5b27d65306582fd5e135659c2c15fd2945e213a57b1215100dc5281f94c12664e996153e9d24939fc", "leg 12-13: a 1464 yd walk for 417 yd straight" },
  ["loop|Copper Vein|1411|7f9e81"] = { "8744668e83d29832d89022928db3698523b08413178092bb7f13364821e50e568b04b73d5c472a7448017fa8b683a8de86997c86da04814a19845b7785ec19801c80ad4e1eae5bc490bb6e8c3b3b8ebab298e9d29c799c9ad90581b8277b87df7f67b48887579037cf96b7879796949276b490164f8ff5c78775da87354483c4cc8115467ec5bd7f86946c460f6844e962e4da65a47c63c40267b3d66c54536f73e67ff42c", "leg 1-2: a 977 yd walk for 197 yd straight" },
  ["loop|Copper Vein|1412|685420"] = { "a0a6259c366c9966dd9386e0981757a1171fa737109d58299d788b545c2f572ba354fb3655da8f547a02505a2b4de9ce51a9a555e94f54f8a857283d55978a4fd6d056159355d5314db49147a42a9662df9be3039fb2c3a0e3379cf392a143caa154239ab4bc97f5059be5329df4eca0652f9c05ce97e5649435a99775eca1a5aba6362aabb638a7c698a4f6c9a0b6a8", "leg 1-2: a 2152 yd walk for 128 yd straight; leg 3-4: a 583 yd walk for 141 yd straight (on the Classic map)" },
  ["loop|Copper Vein|1413|810e92"] = { "76e64f7e772d6de8c26b5c8c696ca66b1d267b6dc77ec9fd8279ba84897d83393b8958b799f8a699e7dd90c8428c58868948838688628647878d27038e66d78e868287b69d83b6ce82469a84c6547d85867e55508f35009614fe96c4659823fc93741b8ec41d8d945c8db49f8b340f80f3dd82437489021686d19a8142d680e3287c239f78d3a27323a572a3697063996e73b452a4ed34d60955659068773a", "leg 51-52 runs through zone 1456, not next to this one" },
  ["loop|Copper Vein|1420|6e044b"] = { "3c1cd53c5d4c6b4b24796b067f3b457c377781772887f874af88aeb3dabebbab93c14bf1bc1aedbd5931bea88fc4d92cc828b7cf5929cf69a8da4911cfd86acfc7c9d19681df36a1e095eddb059bdbc60ad60626d43504d4b486ca048fc4a439c014e3c70537c1a5ccc6a5b3ca65f4c85680c6c73ec417bfc1270cbd46a5b106f0a8a7379cb76a8c07108f45999374c299c4e7a2945891c42181558b86c690682645619880", "leg 25-26: a 527 yd walk for 115 yd straight" },
  ["loop|Copper Vein|1421|3caeb9"] = { "54a3476b250a7485767b26047fc69980775c7c57b87357c67d195b844a567b0af26c4b7a6a1cd271ac3e790c3a7c6dc6888d9485ec818f6cd7a22d3299db738f68c992b75592269787c5de84c52b7674dd8274558b54ec8da563935547ac64c7b4f5d3bbc4ada503849104578a13be8542b48db1458681cb7e32237a12b072128a6eb39c71543f6a64616583ad67a31e61e2c05b631c552277", false, nil, nil, { winding = true } },
  ["loop|Copper Vein|1426|0761a6"] = { "b5b85ab8a7d1ba385cc1c876c6d794cc268ccd0561d2f64bd13785d0d834cf2939c83941c19979c68a3fbcaa1ab64a03b51982b9494fb5e8fbb0e91da8c910ac799ba819c4a2c9769e59e89cc93196690b91d9d2807a1a60b8963748883d283d6156dc6495f86ab5cc6d074668775b63a7a467c7d16d17ba6de82b8649529078fe8e38a688c8018956de9436b7a00788a62838ab9808", "leg 16-17: a 629 yd walk for 106 yd straight" },
  ["loop|Copper Vein|1429|f0f16a"] = { "681cca61dd194ace1836bf2a351c3335fb2e414add4b1b84518b4f57db98521a1a4a59974f08d76d87f092a9179d78779ca7bba7690ba6978ba5d63fb265f6bf05e4ca85f2cee6d1bb6703b3679fbdf7adc3c846c937ebd378cbde79a0e4c9ebd86cdecdaccec96c12c38d9fc2fce2bd5c65bc2a41c25992bba960bed8d4b9b866b4f8ddadd8b8b0cb03a9ab669cea3d989c7d916cb5", false },
  ["loop|Copper Vein|1432|29e42c"] = { "5d4e27505d2a491cd04f4c5d588b56509b0d5689e359e92343890942e7db4116f53ca5df4265013b33eb52733259a40c5cf2e45d719f80c3b585122393f244a463d2ab4476b642f2bdb38dc7a53fc6f61ab5a585bca7baad9895bbb925c848cec409b9c7dc73c0dc05b45af7ac2c57a36bf19faabb94eb73961c8c89bb8c8edaed979ab290098691375e7ed5b38077168488007ac8ca7539d56b5a90590c905c3d6d", "leg 39-40: a 620 yd walk for 142 yd straight" },
  ["loop|Copper Vein|1433|106bac"] = { "1f5aea28b90a26d35b2dc27c3802a347615350d13550724043d2673403c53a153a55947d5f65326ae4be70e2eb82e5478f35fd9e26be9fd87e9a7990b80917bfd877b40788b1e642be9636c815a5d265baca0745da07d9d73990c4daf2bebc27c26dc6abebc19fbcd8926bbc7fbcb2890b388898d466b6ea6bb941622b3c669cd753fd5f3ebce0355bed455b963eca702fea0e", "leg 4-5: a 732 yd walk for 88 yd straight" },
  ["loop|Copper Vein|1436|8d1226"] = { "4e17464b77fb4a18c64959aa3c992d432a5044bb924c9c26550d154bedb6511e4b5efe08646d9e69bd28651cc863ec376d1bfe6efcbe734c177a1b53839ca2897ce18f8cbb922c028adbbc966b199fcc9baabc4e9f8b089d78c29357507ff99276397a7a275273765b7f26457c65bf7734368b03839c542d9be38d99b1f995b1649062607ea25774b3217253b868938c5cf35a5e24ba54342c4914514de58650b63558c6dd", "leg 22-23: a 757 yd walk for 86 yd straight" },
  ["loop|Copper Vein|1439|8b44fb"] = { "72adb7732e5662ce385cce8053be54574dc05e0cbe642d07651bc3610ba66539c65ae8e360e7e77188116f075363754b71245774539e7f046684e54e86d4d484c48a8763b17d035184625f8652fc89a3018e931092c25c9452039852249eb2879b12aa9b53299b241197845793e3de8fc40f90b46a8dc4908bf4f98e05868b65548845938265f37e557c72f5b97646377b867278274376f80876388c716b5371bb9f713c9871acf8", false, nil, nil, { winding = true } },
  ["loop|Dark Iron Deposit|1427|89cac8"] = { "2106dc360c533fdc235dfc7c606b5b4d7a8843da973c98854c57e56127586a964e64589d62ea1c6fca807ebc26923d0ea45d2ebb6bac933af0a3f9d8adc52b9b24228f64e69196969c66d889180e7cc84679b7078055947a83f37033766c54c86424055244545786be50163d3bc6fc3c65ee3994f43993e92ce5c9", "leg 13-14: a 406 yd walk for 118 yd straight" },
  ["loop|Dark Iron Deposit|1428|fd8e06"] = { "c796eacf2760d7a798d2d67cdc15f1cd25aacaa40bdf5427ea646eede5e7ecd700ede852ea49cfdebb1bdbf9c8c34a1db51a319ef9ee91097c8e9ad06d799f6709075fda46591aac4e3b50413b2e453a43386a152b494b29b81a2654cb3526d340e76343c8c64db9615d194e58b8a36b0729614690637481a323d7a8c36da6c4f6b993e5b944c0b8a610b235ca9c062ba577089f28c8a64942bff8f5c47794", "leg 4-5: a 657 yd walk for 125 yd straight" },
  ["loop|Dreamfoil|1422|20f1b0"] = { false, false },
  ["loop|Dreamfoil|1423|41f22f"] = { "289a8a323c714aca72556a826acabe665b76596bdc528b5f4bfb9451ad555ead9f7f1c908aac1693bd15a2bc1bab4b91b22be9b7aba3b8ed2addfd1cc6cb1dcaa9e7b6bb1babaa9ab1e967c5a8c3bf98bcb2f805ab06d5a5890492f91b842a2a8618f87ee6428dc4bb8663bd8264517045f44ce63532641b", "leg 9-10: a 1840 yd walk for 329 yd straight" },
  ["loop|Dreamfoil|1428|9b6768"] = { false, false },
  ["loop|Dreamfoil|1447|3a2c10"] = { false, false },
  ["loop|Dreamfoil|1448|8163eb"] = { false, false, nil, nil, { winding = true } },
  ["loop|Dreamfoil|1449|ac9917"] = { "35f7ff4208945af8b064196856fa0b4fcab6485a79542c735e3c76624b96720a3b701b1f733c8b812e348a1c4b92daec900a139bbbb4a99acfad9bdbb9eae4adf92fa727e99da95787796069177b6b26619245f5c0673bc9d69bbe162ab29516a0757b9bc47091b14983833e7b143264a32b5a64ba5d657551f73344072c", false },
  ["loop|Earthroot|1411|6615c6"] = { false, "leg 46-47: a 676 yd walk for 125 yd straight" },
  ["loop|Earthroot|1412|247a9a"] = { "48e41d5705a553b67f55678b5327c657283e5938bb5849295a79bb58ca96592b25761b817a3bc2850b73873bdb8a8be38ecbf19c08559ec81a9a87769837209366f19116899445349a04b59b23649e932e9172cd5d01f7", "leg 1-2: no walking path (unreachable); leg 15-16: a 1887 yd walk for 80 yd straight (on the Classic map)" },
  ["loop|Earthroot|1413|d51568"] = { "3e65404045174164dd61b45a6453ec67b42e6e73b967837063e2d56132c065724665f1fb6b32bb6c93177293547502e07862907fe2c67ae3ae80b37c9c9441a44571a12705a6070ea6477ba1d788a4c7e59f77f87ccd457dae047bdda6752d2b710d206eac8264aa3966fa0e6df9dc6a89ae6809b76068fa68093c6ce8f774081e6d86c96d56906a95dd68d5436974bf6544986424ea5635cd56157755454353551b5004fd439502", "leg 38-39: a 365 yd walk for 100 yd straight" },
  ["loop|Earthroot|1420|0e07a8"] = { "4fe7325a1765690a4c700a847b8ac97d37b47c471583a7209927449fd800aa8973b72a87bc7bafcf49f3d1791ebfa90ac0f783bd767bc9e69ccc9636e966eee2a640ddc5fdd7d5c3d3250ecd23e9c694b1c9b50cc2a588c26519bed4d5a1948499f4f692e4b18d94f48f75968c166c8796b183f5d38215577fb44c7974656c854b6f663769963b63d5e75f1678", "leg 7-8: a 652 yd walk for 130 yd straight" },
  ["loop|Earthroot|1421|b2c490"] = { "75e5067924548394cc8ac4708ee6f28b278ea6d77ba56886a258f69f59aba4ace99b7cfd959cce887d957c5dc78377f37ff70a", false, nil, nil, { winding = true } },
  ["loop|Earthroot|1426|bac016"] = { "5769975ad9336728ea7e98907dd91994594c96d8e89c88859ee933a37902a888c7a5687cadb80ab48803bbf7bfc2d7a5bec857ba988db9e90bb5e928b45985b218e6ad195a972a148e39a27dfa377889e97a198672b97764fa005ea9d9", "leg 19-20: a 459 yd walk for 80 yd straight" },
  ["loop|Earthroot|1429|e96d71"] = { "408ab5483a58819bd782ed3c8e9d1894cc9aa82b6dacdb11cb3c07d7ccb4e289efd9c962d8e870d2c80fd218acbc58bfc137e7c8662cc3c5cab90574ae9592a705cda3f73fa967a2a108329629008d791b86593681e8c97b080d6707ab4ec8e94a1951", false, nil, nil, { winding = true } },
  ["loop|Earthroot|1433|8f2412"] = { "2558862769743ffa4334ebf0451b7b547d93676ca47c1cfe875b729bacbca65d5ec1ecd5c9caccdca9eedaf824c9b839c4b6cbd1f5d4be65eeb0981db6d96ea3bbce9297da8255457b62426aa2515c81b872c4a160653049f35a3ef52a323587", "leg 5-6: no walking path (unreachable); leg 1-2: a 351 yd walk for 86 yd straight (on the Classic map)" },
  ["loop|Earthroot|1436|b2c032"] = { false, false },
  ["loop|Earthroot|1438|eee972"] = { "5965d859f65f5cf6c566a7ae6d08a169290065d981675a215f1a8e62fb0965ab5f6a6b1d6b4bee670c28620cb5686cca72dc0a71bbab80cb4d828bbe89cb7a968be49c1b84a0ab3582dabb859a298139ae7d6a077c196c7aa9077378bc7217a07b073978669d7276497675f47a45597744fd71a5057155c167c6b062f65067f5b569e4e66554bd66a43e60245c", false, nil, nil, { winding = true } },
  ["loop|Earthroot|1439|dd1563"] = { false, false },
  ["loop|Fadeleaf|1416|861be3"] = { "3c895567f35f70a3317cd3168ce3c08f750695b6a6a075dcc636eccb9849b0b77ea1f6ba9ff76b91d90584fa52", "leg 4-5: no walking path (unreachable)" },
  ["loop|Fadeleaf|1417|fd405a"] = { "36d5c14875724b537f5493915e0440aff534aaa587a9f613a8f6cc9b168483d7b38af9489aaa2d95fa858fdab3872a81683b3f63fab35c4aad5f29da5299f559e8c0", false },
  ["loop|Fadeleaf|1418|e9d459"] = { false, false },
  ["loop|Fadeleaf|1434|bd83ed"] = { "39f1e23c02264eb3eb5bf924569a7556ead467b85967b80a5dc4525854285e73b47182fb76534874d2f07882397921967341756a41ea62b27a6032d85c03185852ac5001f04482433f41eb", false },
  ["loop|Fadeleaf|1435|b73614"] = { "1efa5b27296535189e2ca6563536c463f6026e05af7a95807066ab62076451584b42b9993729b1", false },
  ["loop|Fadeleaf|1445|b9f838"] = { "555b875c8b356bf9a36759035d783d6c986070c8847648f77758436e27576db6b270c45c6fa3d364137e5943c05ef2f26c53077a428d84e4eb97443a9a55848868568708ee85c9868e0aff7fbb69721c35775b697c4ad4824abc7d19e87729e96c2a22647b50", false },
  ["loop|Firebloom|1418|3eac44"] = { false, false },
  ["loop|Firebloom|1419|5bd89b"] = { "71349d7ac37f7b629493f476919560a264e2a0b6069c26bf9fd78599978c9566da8af6b18e77f18c098082488d7667927156607b95b9", false },
  ["loop|Firebloom|1427|21b861"] = { "8229da772a0e7b29017657c567c75661955b4cb53f4533ce38f4b941955b3b56964756a65216c84787c34178af3fbb5e343bed3e5ca5463d1c4e6bda4afaf0547a8d4a59cb4fb87660d8226afa54707c517babaa8c6bda8ebd1597fb76a13b959a7d29aa0d19bb3cc1b377ffade67cbad554c1d440bce1d6aae55b9bb4b88f643890354690b69a8545aa7936f08157688e981195691a9d284f97c76c9e6626a5e79da0ba50958a53891ab4", "leg 2-3: a 832 yd walk for 104 yd straight" },
  ["loop|Firebloom|1446|6304b2"] = { false, "leg 27-28: a 428 yd walk for 117 yd straight" },
  ["loop|Ghost Mushroom|1425|5084e8"] = { "8c3d83926d8d931d0498e6bd93d67f9076e58e9ae0", "leg 2-3: a 381 yd walk for 86 yd straight" },
  ["loop|Ghost Mushroom|1443|76613d"] = { "48490f4d99ec59398f585a38550afd525a1e4c7a7d47da20", false, nil, nil, { winding = true } },
  ["loop|Gold Vein|1413|ffe741"] = { "2aa39a2cb3842cb3bf840a68865a828c59a99149b9a209dfaa4954aed934ae0a2aaa3a7ea4ea3f9aeadb5bfe00", "stop 1 is in zone 1443, not next to this one; stop 2 is in zone 1443, not next to this one; stop 3 is in zone 1443, not next to this one; leg 1-2 runs through zone 1443, not next to this one; leg 2-3 runs through zone 1443, not next to this one; leg 3-4 runs through zone 1443, not next to this one; leg 15-1 runs through no zone" },
  ["loop|Gold Vein|1417|e7d7ec"] = { "b06cfda9dd0eaa9bfda21bd29acbd592ab628c2a57895b678dfbba907c3e891c458aece146ce13408eaa38ae8c3f7da740fb5a389bfc2adb6627fad13f25d94344da4542f74eb2eb8795469327829dc70aa4c5999d9506a8a432b1346bb554eac44535c5849bdb2501d58579ca45d0c936edbd779eb65833b3b934bba970bcca32b9cab5b2aacea74a81ac6ae0b41b9ab37c87", "leg 12-13: no walking path (unreachable)" },
  ["loop|Gold Vein|1425|f6924e"] = { "9346bca455dc9b658096046f96f3b4943322a4d38ba45295ac2254b221f8ae932bb2e458afe587add61bce76c9c987afb8e861ade8e2aba9f4a22a54a86b1cb17a49bc1aa2c07923c5c986cc0a2bcb9bd7befbecb07b92af4c25bd4df7a6cd54a09e819b1e499bfd4d9f7b9767fa8d5efacc5afbf855bc294eabf04d6b21564a6550099d3699625016cd55d6975b16c465f70363e7f984499a9b7943a0c97ba6985da246fb9926cd", "leg 14-15: a 1559 yd walk for 503 yd straight" },
  ["loop|Gold Vein|1434|38095c"] = { "6d07ae70c7c66e87696a26d16b35ea72663a6ed6cd73f74577373a7776e67f35b58295d982b5027fc4dc8194728544688284017a849272342978439c78e3417632bd7f834f8192647d01557d80fe8060a777611e6f02346a124a6d919b5f30244e013645d14545219f46422c46b2e14342e24996895566c14d086c40a8684119c443da0446f9cd46ba2c45cd11513a775a1a445c595e6169236107ec", "leg 2-3: a 1545 yd walk for 112 yd straight" },
  ["loop|Gold Vein|1441|3b3a74"] = { "6cc5425954804734953d13bf28830620440c27d4f925957f21a5bd1d05331995b61b467e1d260b2576672c26a82e15c436055a35160c37d6963cc72943b78544789749c7d84d1756549832807921b2febdc34efccbde71d6fdfedd9d80c58deeaf2c78b29b13c74a13cca9f9d55879c0c827ad8852a8884aab29b4a3796f98294f9747eb9ea7a79fe51c8db82e89776a7ba66e72a6136c965571e544", "leg 8-9: no walking path (unreachable)" },
  ["loop|Gold Vein|1443|6d1f60"] = { "4bb9574f885158c84b4c11486412aa8020f285316380c3ca80b54e87b3e098b356bfc2eac7031cc82444c4e52cca05ccc575dac02781c12887be891ebe49a1bffad2c33b47becc39a58dfe9afe27976e809bdd23926d198a4e0382fe6981edb7802d368c3cbb8dbbcb93dbd595ab1a96aa80a5ab0ea899b69fd9a4a468d4a478309be82c9f67a3a326fc96b51c98873f9247008bb73f8107705da9975329e351697650ca7d3f5d304a59f5", false, nil, nil, { winding = true } },
  ["loop|Gold Vein|1446|a6c8b4"] = { "927b1493fb8194cc028d5c51891c4f81bcb47d0b5d6a4935517cae519aac48488d51a7c05597ad55a75f51675a5457195526be5a26d955660357b4499757b3aa46c99f56809985b792862b8fc5f888b5908ce43c8ae3ea92f4379534cd96f5339e3540a725bcacb519b166f8b45745b6c78db22871ac18d7a7e96299289b9ff92aa16971a309ff9e7a1d99aa1f97aada941a058d09cb85ba357ecab2892b9e8ebb4e", "leg 25-26: a 288 yd walk for 94 yd straight" },
  ["loop|Golden Sansam|1423|7e510d"] = { "2e853839f55678455fa2e3d2b19281b904e5c6a84ddb1d38e01df7d6bdbeadc7d5a1b8789ceb41677c40637ee6483dca43cc19", "leg 1-2: a 800 yd walk for 193 yd straight" },
  ["loop|Golden Sansam|1425|cfb061"] = { false, false },
  ["loop|Golden Sansam|1428|65842e"] = { false, false },
  ["loop|Golden Sansam|1447|7b5999"] = { false, "leg 44-45: a 871 yd walk for 287 yd straight" },
  ["loop|Golden Sansam|1449|a34e48"] = { false, false },
  ["loop|Golden Sansam|1451|1a8380"] = { false, false },
  ["loop|Goldthorn|1413|d5b678"] = { "5833165ca20287a2669162879581bea0f109a192cfa3b43f9a73f28ef2ec7be47b", "level 10-25 in a 35-45 zone", 1445, "Dustwallow Marsh" },
  ["loop|Goldthorn|1416|ab2498"] = { "4597d44dc72956a6285af55c60f49c64a2e37343687a62568803387f44bb7684de6da45c6c35116706306ec68c74471675b7da8977818ed61899c668a1c67687e86b9059ed7e597c7578f864895a5bb7a057389146e967", "leg 5-6: a 1554 yd walk for 205 yd straight" },
  ["loop|Goldthorn|1417|7512d2"] = { "255af8300b7958c9e76bca65761b0a7dfb6d803c2e780c3c6c5c0776cce8809ce0882b76901b968c7a5288c81393778a9db6fcbc37d3c59714ca25cdc49538c1447cb10463a664679bb50d8285ea7c960076d5d66c169e68770d6717c56246e36964f861a57354b42251c3a345430e48e53043b5763ee5d53d14bc30f54d34f63e31393d2cba14", false },
  ["loop|Goldthorn|1434|61dc1b"] = { "79b6df77472971a74369f7e864696458b84f51f89d4ec8b8524b064b9a944b095140e87e4c66d74996af4e460b4c632e4b02853421f13c019f4021a24a914851a2a66533166b125f7341db7a33257ce35e7903847c84167c74667f14be7a14a97234276e73c065a3b864759c6246165db71d64e7166b15b36a65296f846f7184db7514b775f5157885837ec5917ca5f979b67777264a72d5f870a63d6d865e7176c6", "leg 3-4: a 1122 yd walk for 257 yd straight" },
  ["loop|Goldthorn|1435|d99edc"] = { "1a4a301ea8fc1c475f2687011d767429c5203686143f04974d75105b948c6af48e88443e92f3b09bc315a6d211b52159ba5e3cb8af3faf0fa7af4d6cab8c52a20b4c9b0ac48c3a2c46aa4538fa2437690d2a7a5b", "leg 17-18: a 470 yd walk for 98 yd straight" },
  ["loop|Goldthorn|1444|dd41b3"] = { "6b614e6501606be24966f2a760b27960834764038b5ff41062f3fb68e3fc67233e6d130f6cf3b56fa41b7d350381f4e280459f7425ba6c05b83f0a5a3b8a9e9078089ad7c69ae8579d28de9e29839aa93396795e91a91a9249738feb21913c07977be89bdc17a0daf09cda8bac9984b52a5ec309fbc3195ec67904c448a5c208edae5840aa1830a5f857aac75bade758b076b3b0c60cb6f58dc055a3ce577cccb59dc7b5acc4d55fc584d48b91c8", "leg 17-18: a 1078 yd walk for 331 yd straight" },
  ["loop|Goldthorn|1445|d4c125"] = { "56541773a4b96e956e73a60e7576af7817077ce76080d79f72ba9563ba5a570a02605aed765d808ced71794b0d8faab188ba788619df8ac98a8c992f8e78a88a58168bd5c587759e84150799b4ef8e84267d929f", false },
  ["loop|Grave Moss|1431|bd73d4"] = { "2897743777763a86b1cb7b6b3c05cf2aa62e", false },
  ["loop|Grave Moss|1443|6061d4"] = { "62ec2780493e8619128b496d8759d88bea0c95ce339d2e85a58e80a71ddea52d32a2aaf2ba2993b8f7cf9aa5c98ce5dd76067d69e69d65c7a870b898", false },
  ["loop|Gromsblood|1419|faf719"] = { "6574c066559d6b66567525ff7876ba7b48058a08ea91193797e8eb91084f9688099d3859a0d8ec9fc6dca3751f99343c90e3989084ee9795b988e5f88244a57de28073332e718500", "leg 24-1: a 530 yd walk for 162 yd straight" },
  ["loop|Gromsblood|1440|f51b8a"] = { false, false, nil, nil, { winding = true } },
  ["loop|Gromsblood|1443|9c605b"] = { "793d4c805d0683adb286bd4f898cd18d8c7291bbee8acbdb828b6480abca7c8c5f", false },
  ["loop|Gromsblood|1448|390db6"] = { false, "leg 30-1: a 873 yd walk for 288 yd straight" },
  ["loop|Icecap|1452|337bd7"] = { "a4db02a26ad79c1a9f9b0a479989c39a99589c28f299d8c79ad7fca1878ca3782eaa48a0aac748ab16eea6e671a38656a5e609adf5b7aef530a884e8ac1347a8136ba7d41fa5c4a0a054f79f74829993ea9dd3c89fb3649ce21586e28388d2fe7f633182d3788663e08d24cc8a55f35307074d37678d171a8c978c8b97ce9117fe9368799038ea98ba7998eb6c9e8baea6eb8eab9abca7b9a2a57a17a4fa6e", "leg 1-2: no walking path (unreachable)" },
  ["loop|Incendicite Mineral Vein|1437|1da617"] = { "78ea0a8279d37fe9587b698c", false, nil, nil, { winding = true } },
  ["loop|Iron Deposit|1413|29e29c"] = { "5bfe0083fa6b865a828c59a99149b9a209dfaa4954aed934ae0a2aaa3a7ea4ea3f9aeadb", false },
  ["loop|Iron Deposit|1416|bcf4a8"] = { "45482d46f9025389ce6089c1603a8b71bd78751e43a8aa1ac3c8a3da590be1c82ec4c6f3aa06a3a5059b9b648a9653db8b73328122f078e29271a26e68c2656b33f666f4e965261454266154f78b7366357aa54874548f8174539174c6a2b7e1abe84ca248d29a790a8519518627ba80b7046db7206cf83f53d8b4", "leg 2-3: a 655 yd walk for 166 yd straight" },
  ["loop|Iron Deposit|1417|d535b1"] = { "8aece1891c45907c3e8dfbba92ab629acbd5a21bd2aa9bfdac5cd9b2ccc5b41b9aac7b1ca74a81b2aaceb9cab5bcca32bba970b3b934b65833bd779ec936edca45d0d46584db04eac5849bc44535b554eab1346ba8a4329d9506a4c5999dc70a93278258036c51a3a74eb2eb4542f74344da31155b3f25d94eb537575ac33d4dab368d3c313d6d2eee4f311eec386e393f4ed748ae1a", "leg 22-23: no walking path (unreachable)" },
  ["loop|Iron Deposit|1434|e4a351"] = { "82c45c8284017f834f8192647dd2197d21527e81047a40de77611e7b71ad7632bd6f02346a124a6d919b5f30244e013649e1204c51ee5022344cd2d54b127346422c41e2754342e246b2e149968940a8683f28d94d086c4b399d4c5b05513a775a1a445c595e6169236ff7e36ea78666174d6737036a26d16b35ea73362a79e61f7f35b58295d982b5027fc4dc7a849272342978439c78e341", "leg 37-38: a 1205 yd walk for 222 yd straight" },
  ["loop|Iron Deposit|1440|991652"] = { "88277f8d46619534fd9be617a146d2a57790b5b85cb92829bc8757c11870c5785dea07e9e81a2de8aaf2e70c37e38caada9be3d9db6dde4b10d28a5cca9a22c7ea5abf392eb98920b06957b5499ab69a6cc09b19cc5b45cf9bb8d90c41d99ca1d3dcd2d4dc5cd08c72cdbcf4c8ccd3c17c3cbcfcdab73d91b43d09a92d54a23dcf9c7cdca54bc6a5fc35aa2c85b26bcead2af6acba96a08a5ba089a6a75a1ba86997a4e8e4a528409f47c094a6e9", "leg 1-2: a 1732 yd walk for 292 yd straight" },
  ["loop|Iron Deposit|1441|04002e"] = { "44789743b7853cc72937d69635160c36055a2e15c427d4f925957f28c67f1ab6971c760a21a5bd1f154a1a55172883063d13bf4734955954806df55b72a6137ba66e89776a9747eb9ea7a7a8884aad8852c0c827c74a13cca9f9d55879e3a9fadd9d80d6fdfecbde71c58deec34efcb2febdaf2c78b29b13ab29b4a3796f98294f8db82e8079217089a36c965557f88a4d175649c7d8", "leg 12-13: no walking path (unreachable)" },
  ["loop|Iron Deposit|1443|4efd35"] = { "58c84b6877c366c6fd6396678bb73f92470096b51c6342b461e1fe4ad14e5f312385316398b356be4335c7031cc4e52cca05ccc575dabd95e8ba3697b63749aa26baa9b785a4971698873f9f67a39be82ca47830a468d49fd9a496aa8095ab1a94fbeea5ab0ea899b6b0ba1bb4a94dc02781c12887be891ebe49a1c33b47ad9c62aa1d4da58dfea8ae69976e809afe279bdd23926d198a4e036c3bea630aea6708e15aa90b4dd9a94c490e", false, nil, nil, { winding = true } },
  ["loop|Khadgar's Whisker|1416|81b895"] = { "5e144968542281b4b16f8d3b8f09b7a348b7c27895c177459827e693d6d79c356696745289132a82f2c578a27e", false },
  ["loop|Khadgar's Whisker|1417|3b13fd"] = { "36877c5de7456d34ef7c35c486b5d18dd5668d57f1a3e807985615a1a4e8ae0685c074aac1c671b3888db65979b70a07b99a87b0bb9fa88b57aa9a04a31a659f8b5d8f8aeb87ec086bc9c8", false },
  ["loop|Khadgar's Whisker|1434|85cd14"] = { "52a6cf5df5b05a752360c47d4742693f722e3cc28837416d4731df4c91835d01ec5ee24d63e2236182cf63c3096443697073247862a375327d6f127b7092256c01c56b414f7061a77361427c22427bb3d97784b17374e779e4ff7c959a7a46007b76bb70f5e16ac63762c5ce65868c64675c651834628906695d86659dc25f3d905f6cfa4bdb57437abe3e9a29436a184499843c78b63f98914d69454b48804527dc4887164a6648", "leg 39-40: a 918 yd walk for 227 yd straight" },
  ["loop|Khadgar's Whisker|1435|81cae0"] = { "33774e45872253d6d060664790d73f8f8898b76af4bf1c75cc9c5ecfbb24dfbaddda0984d1286bd0a710c7f7a7bc664aae95f0d18582dbc621d954c1d5231fa573709d369588a61384d51777348a6064cb54656d", false },
  ["loop|Khadgar's Whisker|1444|45275c"] = { false, "leg 2-3: a 2684 yd walk for 354 yd straight" },
  ["loop|Khadgar's Whisker|1445|aab9bd"] = { "57a7655f177263484b69b83b69d78f6576d96c762c71561b7637556ab96762b8ec5a29925c2a5a5eeabc588b9566fbd36b5b467b3b927bac2f77acf1855d73917c17839b227f6a297a5a2d7249867d38b784d8fe8528447e27f39455dd97040d8d535f86c3cd78a2886f93216a72ed62d3055b25e3", false },
  ["loop|Kingsblood|1413|8abc0f"] = { "6c2cc26f0d1873ad8d77cd187a8d00772c77794bea78bb947aeb398c99e691c9899efa6998486c9418379037c187c8837d85587bf52879d52876652b7965587a85847318c98049027f49657c39757cc9ee73aa3d749ab66fab1c6cab566f7b69724b86726c0872acb3705cb4", false, nil, nil, { winding = true } },
  ["loop|Kingsblood|1424|01c441"] = { "3963f641346d4eb4d143d6544437234118633c08e44bb8a24e496a4bfa985669f55c39b465e98263887e7458ff9ad9ccaab8f6b1782cb9d84fc3c92cb899b1aa0a91af0b20a47b64adcbe7b66bd6bf6ab8cfabbaf5eca5f13ae5cfb859d0d56bc4b536bc2467b765eaa145a995349e7f35337715d76f164761f6ea5f953c6ee49c6e33e664e3735c338d59529556f06f51e19e51329d4c035c4392e5", false, nil, nil, { winding = true } },
  ["loop|Kingsblood|1434|8f6ff7"] = { "56e1d04d51b14a019342d29948c2504fc29e4e336a51739b51531e5563036052a46e036f7113a36b043b69248065c54d61d57a5d460b5106fe4c57054836d23e487f4369a050dac7526b9860dd5b642cc8687cc7554a5f51797452582a67c80268b6926906416e055174c58f74860679c5fc7af5a67be52674851578448577541c74240f76538f79c3077452b97012b673c24579e1f87c81846dc1e6", false },
  ["loop|Kingsblood|1437|c9c0b2"] = { "22d5f72685572ed5d72f554233b4d131443839a46f3f249b4505984814dc5444785ca51b5fc47958637d62b3b16913e768e56e7285836d24b077140c83f4a590543590b4dc9aa4b899a54c94159a97c60d9567059a269da02690a0a575a856fdb5463fad37eca31804aa685aa4d8d49b78daa659d19b6aaa9d6bf694bb7c8d3a629057c17f37c170d7055095cb4ef6ec3c17c8", false },
  ["loop|Kingsblood|1440|f43988"] = { "2ab4d030b56e3a35893a649d49f4ea4e05084eb3cc51e4ad53e65857b65f5f85ba63b6556e579379488280f8008688bc8c18ce960902a358c392569294c5639be6549d86e8a38797abf80fb0d81dbb678ed567d2e5274dd1b9dee26af0d30b38d05a9ec54acab9dbb08a2b5a8339cf82d8b27569d676aa5378bac570eb116d6a33686a97653a2759097c4b08f4466a352f97ec36762c2e4638", false, nil, nil, { winding = true } },
  ["loop|Kingsblood|1441|18d01d"] = { "20b2422b95ec46c7a94f676c55d8855d87fa69f87779f8b3b4ea7cb71b5fb45ca4b74e6fc6ad8cd4accdddec0cc38b37cc8aced5faaee04aa2d809b6d448d3c6689fbb492da3279c8f37f38b77677cd69d75567c6775c25a047c43847c", false },
  ["loop|Kingsblood|1442|b741fb"] = { "4a3a934bbb41512b5f534ada5a6b6259cacc56aa4c5849bf7bf7a185d8b48659ef99ec11ae7e0eb6ade0cccf32cffe78a8f91cb6a8e5beb80aba17c9b70710a577539ac8a084375a80a5d878b57f73939c6fa27f6691c964d12659017d54d2435632d15da2af71367060c6f65db7c75e18455239a24d79f4", false, nil, nil, { winding = true } },
  ["loop|Liferoot|1413|1e1525"] = { false, "stop 1 is in zone 1444, not next to this one; leg 1-2 runs through zone 1444, not next to this one; leg 4-1 runs through zone 2652, not next to this one" },
  ["loop|Liferoot|1434|b9c1dd"] = { "3041d23612754b038354f36258d3715ae3c35743c14d241b4af60645d6e546073f4577a141081a3b38333ba89a3e78eb47b8f347a95b41196c3e1a24467ade4b4ac950bca1535bf3596b8f5e5a6753d5cb5ca54f60553664c5076514b563845f65f4186543886713216903866db35a6d42ca6a326d65b28f6652426681e95de19a56d181501133403165", "leg 21-22: a 636 yd walk for 122 yd straight" },
  ["loop|Liferoot|1435|f4caf1"] = { "22e5cf3f46f14285c050d63d57e4fb6fc4fd89d5128fd603a084f6bc8436b8332dc3c30fcb84c9cfb604e1f681cec809e189cdd80befcc7b6ecc6a73c17a6dc31d51b8fc0cab1abc9667bf8587817f56be7ca5f06886305c96f351f76d5478674a48122a08e823b9e7", false },
  ["loop|Liferoot|1437|3e14b6"] = { "28b5942c645d3103c834e4813874113a236f42538048936352430750039c55c40161343065e49f7244ae78f54c82e57e82c5068995008c35f08e774d9aa7fe9e48909b3931a27a2ba36b26a29bc271c57c67554361e55150e56b5084594a54714b75154105cd38558a", false },
  ["loop|Liferoot|1440|c6e567"] = { "999cb19bcc18a10bc1a40ad9a82a86acba21b2f9cab37904ba3898beb82abf376ec968a0ca0988c99a11d0ca45eca998e99a47d90afdcbbab1ca2b4ccdfb75c9cbd3ab8d4da7ccda", false },
  ["loop|Liferoot|1443|9f92f4"] = { "68fce86eac8982fc64884c7f892beb978aad980b499d6b45b7eb36c08b5dbefbfeb91c60b44c94aa1c7896ecfc925ce9875d0f7e8cdd744d006f7d2a", false, nil, nil, { winding = true } },
  ["loop|Liferoot|1445|e933e7"] = { "5686ab5b559b6885386984476aa3eb67d3836014115e92997122d273e33c7b537889c39e91638b9624e28874a98a355f82b8677e492d8289e790fb59872b5f80abd77e5ca8783cac749bdf6ebbb5658b775eab4769ba1a72c9e777997b6f99196c58af63f9615aa94c61c8ca64d8626738026be7c37127f37608a47557e471371e72d6756e664266273b6077f659b7835cf6fe", false },
  ["loop|Mageroyal|1411|3ca88a"] = { false, "leg 10-11: a 1163 yd walk for 289 yd straight" },
  ["loop|Mageroyal|1413|387691"] = { "7acbdb7aeb697a6aac7a3a577c6a2980b9c482098a83192f7d98ae81189786d8ab8958358cc8348ff8148bb7d88897bd88b76a8cc74290267791a5838af5d28b164d8a468c8a670887a6da8396f480e76884277983a7f97e17ca7c078d7db68c7ca5d77dd5597af51c7b04177e43c292b1958f40ed7e10817eb2a463c28a78d5397955787845c77886e179f70779773d7a48327828a77c09397b19b3779a62782af677cb98796d16", "leg 39-40 runs through no zone" },
  ["loop|Mageroyal|1421|9147ba"] = { "5572a05b228f6b92bb7eb2f18f833591b2aa9ac22e98e2ab90e3df8f34e089f4af88a5bd8e55bf94c58dae55fd8f1b7a892bf7841c987fbd0b78ec7e73ccd26d6b4c880b0c825a6a8a98b879a56b7f14a77874bc73f4eb74544b", false },
  ["loop|Mageroyal|1432|97db6d"] = { "44c78d4e983d60173c6866c58d659f88567e8ae8b1a3c736adc7e2a928fca8b9b2a189119519af8b1aaf870be7a89b98b65c2ec7d939c6575cc346abc605cea9b5439fc40c9643be9892fe8f430f8c144a8174a979d46579a3906af24b5ed2b6690555", false, nil, nil, { winding = true } },
  ["loop|Mageroyal|1433|bd8dad"] = { "175c1920fd5f3e9c4c601c0e764c5d8dfc40b92bcac4da4ec6c8a5bff7deaa16c088c7d18ee6748725b26f761b7075356861de56f3f04803f13a94413b961c5a6a2d40094f2e38ea26d8572a0a5a", "leg 13-14: a 295 yd walk for 95 yd straight; leg 8-9: a 464 yd walk for 151 yd straight (on the Classic map)" },
  ["loop|Mageroyal|1436|baf968"] = { "3be6b448c62f4a152b5334165da43c5cd3926232c36e91c47272a07f420d91817094f4069ce41497b4e38fe5087fe5006e14be6425275dd4fe6125b263267d6d66947dd7298697b58b86b09e27929878e89d4af9874a4b80196578c8eb7b4a82771b83581d544ddc955cac7d615aee5f1a695a2b4d543b6e488b1a45f9a05998f351a70e459805", false },
  ["loop|Mageroyal|1437|311d21"] = { "2f867a3f655f3ad4753fc3d452927c4c13484993f24c74c962d4d672358474e4f88575c187c55389544b8dc4ba96a4e19c0407a4d5cca96692b2d6f7aa0935a93a449f8a9faccb7a9e2c4d8d7c198d8aae8efa1297d8859e58269c47a58d96c956f70e5c77b459c84553a7d93e382d", false, nil, nil, { winding = true } },
  ["loop|Mageroyal|1439|45595c"] = { "583e325d0dc8631de670ce5e6b8ba370eb416bcac5707a457189c06c79097498608ba48692f4309ec3929d52e798c2ee9562299262ba8993588803ba7da3ac6e93db62f56861a5d867c55c6ea63368e62a68367a7297d76b88166438306157ef62c8dc60f9286069c3649a0e60dab45f9b4b5edbda61fc615ceccb588d145a0d8b", false, nil, nil, { winding = true } },
  ["loop|Mageroyal|1440|37d572"] = { "2944532f642a4343029f19fbb15a2ed4d7fae8c737ec08f0e89a42c4cb67beec62b60c3c97eba47e999575398e679b90512a694d188e49b77c3bc77f33972139d6763935582b65eb2c7503", "leg 20-21: a 996 yd walk for 204 yd straight" },
  ["loop|Mithril Deposit|1413|e0a3c3"] = { "2aa39a2cb384842a692cb3bf", "stop 1 is in zone 1443, not next to this one; stop 2 is in zone 1443, not next to this one; stop 4 is in zone 1443, not next to this one; leg 1-2 runs through zone 1443, not next to this one; leg 2-3 runs through zone 1443, not next to this one; leg 3-4 runs through zone 1456, not next to this one; leg 4-1 runs through zone 1443, not next to this one" },
  ["loop|Mithril Deposit|1425|cc1334"] = { "9346bc9926cda246fba455dcadd61bafe587b2e458ae932bb221f8ac2254a45295a4d38b96f3b47356506ce6a565f70355d6975016cd4d18cb3bb990416a50460b094dcb554eabf055bc295afbf8564a6550099d5efacc67fa8d6959799f7b97a6cd549bfd4d9c2e5fa22e96bd4df7d3cd09cb9bd7cc0a2bc987afce76c9a6985dade8e2b8e861c07923c5c986bc1aa2befbecaf4c25b07b92a86b1cb17a49aba9f4a22a549b7943", "leg 22-23: a 699 yd walk for 126 yd straight" },
  ["loop|Mithril Deposit|1443|4c9a5e"] = { "4b695345794d47b8a852286d6317755b95f45b251552135c52827a4de1735721505b20fc5df17f5822845e128a64d2a06982a0bfc2eac82444bffad2becc39b6dc32aded80a66cbe8c3cbb92bbbc8dbbcb7ebbdf7abc7180bd2a81edb77c0d7a766d2e64fda8623e905cbec95c5dd859bce652ed214becd33f5d30458c96478bdb4e1bd850ca7d56caa055e9f75b09a74f99ea4a59f5516976", "leg 3-4: a 1095 yd walk for 188 yd straight" },
  ["loop|Mithril Deposit|1444|1a9923"] = { "40fbb046fb41434ae1479ae35e841d6323fa6093475e422d6bd2997124188542a08403fa81e4e480e5b18a951e8d755093178388e7a180695684a9868759b696e8eea62855b198f7b7f879c208ebbaa908b109f29b1a83982bdc8a6bae8e3d4483cd4a", "leg 1-2: no walking path (unreachable)" },
  ["loop|Mithril Deposit|1446|af34c0"] = { "55a75f51675a51a7c04bf79f48488d4849f14f2a26519aac4bfb0049bb50484b90484bea49fc564d3c9b517cae683ca0698c2c702c6d7a7c8e808ca9891c4f8d5c51892b9e8ebb4e94cc0293fb81927b1497aada99aa1f9e7a1da309ffa169719ff92aa7e962ac18d7b2287199289b7858fc7458d06a49355597adacb51992f4378ae3ea7c63cd78b3cc7774c17064246655635785355566035856725a26d95526be545719", false, nil, nil, { winding = true } },
  ["loop|Mithril Deposit|1447|77afa3"] = { "243be427bb68277ae831b9bc3749e14f074a53a6ab5806545de5d26bd6796f487d738a107e79918b87da73974484c3419214f5991494a2e31ca5224fb8f13abce204c9e180d2127dd8f23eddc321d67388c903b4c53335b402ffb46391c18512cab505dfb433e1b520b44c32adbc95ae7e57a4cde19c6e449d2eab9fdfc7843fcc7daea2880e7f8ace278ddd3b9b2c8ca06beb8c5c26704bfa6b3d8460ddba632c8a5c4bc3", "leg 20-21: a 1933 yd walk for 454 yd straight" },
  ["loop|Mithril Deposit|1448|2eaf2b"] = { "5d9a0861d9d35e38f561f8c45f28596127be5e265d6e65e47505796f42e88652fa8e5131b8f129c10163cd711fd6d15ade50cbe2a1a0e6b10dee1138ee72a5e9c2f8e4d2eadb82ced702f5cc21d8c582eabab1d598c35f94532a9353848774de7696e86dc70f7117c473aaa6785b96810cc37ede8a7adf2a799ec47b4e6772edad65ccf466abda", "leg 5-6: a 559 yd walk for 152 yd straight" },
  ["loop|Mountain Silversage|1423|3c31a9"] = { false, "leg 11-12: no walking path (unreachable); leg 15-16: a 785 yd walk for 179 yd straight (on the Classic map)" },
  ["loop|Mountain Silversage|1428|80d491"] = { false, false, nil, nil, { winding = true } },
  ["loop|Mountain Silversage|1447|054040"] = { false, "leg 24-25: a 584 yd walk for 156 yd straight" },
  ["loop|Mountain Silversage|1448|29e4fe"] = { false, "leg 13-14: a 540 yd walk for 136 yd straight" },
  ["loop|Mountain Silversage|1449|4b8f30"] = { "3397c633c63440153844a4be50130e64526881c19b9262059ee257b1a313c1554fc59673c16ab1bdcb39b1dce19ced8993ce0e813df0728e07659d8a50bd0149fc97451b2e38e9e879c89289588c8c476c86a7288527ad77877f3e96203c47523a6806", "leg 27-28: a 276 yd walk for 91 yd straight" },
  ["loop|Mountain Silversage|1452|547294"] = { "3f379449478053573a84677c8a77398f38be94d6d39b773f9e587d97b93094c9b794eabe917b259d6c10a64bc0a99b27a31a57a94994a878feb0682dadb64ab055f1b1856eaf14d5aca390a1032ea2c3f79ed4b4a2c525a655d59405339045579174538d141b82542082036788b2ca7da2b97a614c", "leg 39-1 runs through no zone" },
  ["loop|Ooze Covered Gold Vein|1441|dba7bf"] = { "a61db2b16d3fb13dbc", "duplicate of its node row's own route nodes|Ooze Covered Gold Vein|1441|455262 (164 yd a stop against 158)" },
  ["loop|Ooze Covered Gold Vein|1444|00384a"] = { false, "stop 5 is in no zone; leg 4-5 runs through no zone; leg 5-6 runs through no zone" },
  ["loop|Ooze Covered Mithril Deposit|1441|dba7bf"] = { "a61db2b16d3fb13dbc", "duplicate of its node row's own route nodes|Ooze Covered Mithril Deposit|1441|455262 (164 yd a stop against 158)" },
  ["loop|Ooze Covered Mithril Deposit|1444|00384a"] = { false, "stop 5 is in no zone; leg 4-5 runs through no zone; leg 5-6 runs through no zone" },
  ["loop|Ooze Covered Rich Thorium Vein|1451|89d436"] = { "2bfae83aeb5c45eb2e49cab9502ae0560a225d09a45bea6b887d91876e4180ceee881f15979fe39fcfc09d3f2da99d8fa97cf09d0ce5a0ec4aa98c15a4bbb782b46d7f63e97913967272467521aa6d81e865b25c6d32f17ab46974c4ec6be4d36e544a67445d49a8e836381b31c8d43d790d3b5a60336a62", "leg 12-13: a 726 yd walk for 241 yd straight" },
  ["loop|Ooze Covered Silver Vein|1441|dba7bf"] = { "a61db2b16d3fb13dbc", "duplicate of its node row's own route nodes|Ooze Covered Silver Vein|1441|455262 (164 yd a stop against 158)" },
  ["loop|Ooze Covered Thorium Vein|1449|e3524b"] = { false, "duplicate of its node row's own route nodes|Ooze Covered Thorium Vein|1449|f06cec (137 yd a stop against 131)" },
  ["loop|Ooze Covered Truesilver Deposit|1444|79291e"] = { "b8ca41bdca60c43aacc68a7bcaba77c97a10c56a05bd19ed", "stop 5 is in no zone; leg 4-5 runs through no zone; leg 5-6 runs through no zone" },
  ["loop|Ooze Covered Truesilver Deposit|1449|c2de2f"] = { false, "leg 1-2: a 4553 yd walk for 1513 yd straight" },
  ["loop|Ooze Covered Truesilver Deposit|1451|89d436"] = { "2bfae83aeb5c45eb2e49cab9502ae0560a225d09a45bea6b887d91876e4180ceee881f15979fe39fcfc09d3f2da99d8fa97cf09d0ce5a0ec4aa98c15a4bbb782b46d7f63e97913967272467521aa6d81e865b25c6d32f17ab46974c4ec6be4d36e544a67445d49a8e836381b31c8d43d790d3b5a60336a62", "leg 12-13: a 726 yd walk for 241 yd straight" },
  ["loop|Peacebloom|1411|f57e09"] = { "34871246466f5d160661e6585d379351b8995829f25d28ff5d38925ea8046317b976b7a683e7ae8c07d68ce8478fd8c68ef9568bc8df8558df868977859a268a8a438b9ada89eb81832b82867cc78a2c7f941b72ab6d9ca44be096484793a7b39747599556ef8dd6208cc5868bb4d89374899223e591b3728f92ea92623a8c627587a21381a2997c52f981743f81e5977d56237535b263758b5e35165b548a5ed4405ee3c362f2cb44a3253dd4b5", false, nil, nil, { winding = true } },
  ["loop|Peacebloom|1412|c7d536"] = { false, "leg 27-28: no walking path (unreachable)" },
  ["loop|Peacebloom|1413|c1d3f1"] = { false, false, nil, nil, { winding = true } },
  ["loop|Peacebloom|1420|34c974"] = { "a7981aa0f7539bf6a688276384081f8057c971b69e7447d675d8c18489ba89999d92194a92f8ab9b19229379bb8d7a17873b657ffa8c73f9d06e394365188a6247d45c879353d8164f57a44ab73f6086f266b73165768071051f77e59a89d49f91a633a0b56ca7c580a586b9aa8619add5a7b414e9b99590c3c4aac5b613d846d1da4810c3076db9f77eb7c7e8bca98ccb89e6c49bb0bcfacfb85a5cb1da51b11981b118b3a7c8cf", false },
  ["loop|Peacebloom|1421|3ebfe4"] = { "60c40d6464a28928f08359688489f57efb9d6f6ca674dd547e8d7785cc0d8e2bf79cfcb8a04be88c9aee8d4a1a96da43aa17ad95c26d9971919501d28e02139112f790c38a85033d79533778c4016be36e", false },
  ["loop|Peacebloom|1426|b5568d"] = { "59a99b57e93d4828a34c58454897c242d7734246c04a871547c6c046a5ea4af63f50363a5865b355c53d7426af70a7817438007bd7ff7ee7a582474d8e87a7a8b81cb4a864bcf832c8996fc249c8c12912bc38c9a9689c9fe8f89f79639709a098892e95382991286b92a8e48c190c80b8627b18e27cf9608189847ee9d67afa0575ea3076a98071a9506dc8f16549be5e39bd", false, nil, nil, { winding = true } },
  ["loop|Peacebloom|1429|357746"] = { "3a1c1842bd4a41de3a5b2e02635e00661c3e68ab20700b5b77dbf0786cf6763dc87d7d508dcce09accf6a11c6fa87c81af5d06b77d3bbd1d68c53c37c9bcd8d72d9fe26cffe27c56dedb5cdc3a72dbf9c2c9b952bed89cb4b9dcaa3a1a9fe94ca17a2c99cc0b7ea98973aa2a6d99c07288d668c8995a094d5f09bf5b3b18477bd1", false },
  ["loop|Peacebloom|1432|5bd996"] = { "353c55558bfe702a0877aab280fb40956c3d9e5a419c6994a2d8ceadc7efa56770ade6c59b44756543bb49624b3ea25b41134444b4da5c152d5ec60b47b5e64ad7606668226cf8cc", false },
  ["loop|Peacebloom|1436|769145"] = { false, false },
  ["loop|Peacebloom|1438|851317"] = { "9c2a8897fa49933a608d8aae85daa57f1ae6869bcf7f4c4a785b5d698ca56b9b83669b1062eabb67c9a66698df6117ad61870f5f86715c259d5df5176184816ab4937a141777754e69055764a60f6ae7246947c06a68817e58db8299fd8c4a2e87f9fb83c9858828c393d8c79b78bba4e8c5a7b848ade848ae58aaac69b7a409f99c394c99e9ce9e29cea1ab749bac02937c2587ec488c4bfc8f6b83942b6e997b8d", false },
  ["loop|Peacebloom|1439|1bd737"] = { false, false },
  ["loop|Plaguebloom|1422|e803b8"] = { "5d79326148d16f759279c4f47755b374964d78e7167e971d8a37f19088679a288ca67777ab26bbae0741aa68d2a389169f196798e9a8b28be9b01c7587da8d81583d7a988b76a82474588e", false },
  ["loop|Plaguebloom|1423|d9b8fb"] = { "b5c26fb912c1a9b477bad4f4d286abd7461bd9d6a6d6a72ccb99abc3fad5bb6b66bdec3cb01be9b43cf0ad0cf6a0edc58e7cbd852c7f7c6b389cfbf8a5eb0da599e0b1ca70b8f8fbb43754b176b3b4c61dacf56da925ffa2e5129f3615a5b6b69e58169907d391375e88a6e589982894489a9859628eda2c8ba9757e28c045fd78457bcf49fb1642ba20233a3e44d65646c41c7dc70885f63d8b55588464e68d03e292332d9dc3d3a3a3b7a8237eb0f330", "leg 2-3: no walking path (unreachable)" },
  ["loop|Plaguebloom|1448|0d30f5"] = { "61b90266ea726b4aee66eb27623b04637ba4672b9f68ac82649d676bddd470cd2f779e847c5dd6892e768f1e1d911d62880d457f4cde770c3872ab30707a796bd96071e72d7206987aa63182153786045891443e9123d39152fa99f12c8d51c68cd3438512fe89b2498401e56c02956f33737903a17b148d68161d6a16a66ec6db6be7f9", "leg 26-27: a 955 yd walk for 227 yd straight" },
  ["loop|Purple Lotus|1425|eb15d7"] = { "3bb95751f9507436ab7986b67fa8869396e19a5a3a9cfaeca08a89a7ca95aeeaf0a6cb4aa5ebf4ae3bd3ab1c8ca32d56a00c8f978caa9cfbd7937b9a96dad992fa3589aa9e816acc7a3b3366ea775cbbb9510bc04f6ab5", "leg 6-7: no walking path (unreachable)" },
  ["loop|Purple Lotus|1434|843dd2"] = { "3b81723d2200474a1c65094b7136b675e6ea79e6f67b56787776427216597685296c15b06064e45923bd56628343e1f4", false, nil, nil, { winding = true } },
  ["loop|Purple Lotus|1440|531325"] = { false, false },
  ["loop|Purple Lotus|1444|dd7a19"] = { "3d2a2d429a31920b9a967bc99d6ba7984b37924b1d94eaed9b5b089e8abe99dab89a3a5f99c9f59899309c291a9d28bea0073699978595477b8fe7219ca5709b6507a4f522a52458a0a4299bb47082233988c29a84629d81529d7e927a68b1716401b56811e765a22260620962626a44982a41683a4588ce4158d6", "leg 26-27: a 3319 yd walk for 778 yd straight" },
  ["loop|Purple Lotus|1446|cc067d"] = { "5ecd08612cd26a6bd8682b71725a89745a4f799a6178fab1898797878731a03843a29874a6b858a2c7e49ac3b5639352660bc0", false },
  ["loop|Purple Lotus|1447|6c8743"] = { "240bbb2c3b1b2d1aa5310a1c3249a535c9e43d497c42d9c64299044248414627f34b487b51e8465877e25a385e63a80f5d07cc5ed74e63871866b7596c474e6d966383030690f4759e5414acc327cef591c305c998b4ff6ae83a61e8c969791f6dca4f63fa636669c464d9655c195b5ad8fb4f98e051b93f4c69b75519965a49d75c6b9f6c7d91642dac55ac7f50fcec439ca9", "leg 18-19: a 330 yd walk for 103 yd straight" },
  ["loop|Rich Thorium Vein|1422|430362"] = { false, "duplicate of its node row's own route nodes|Rich Thorium Vein|1422|83221f (415 yd a stop against 415)" },
  ["loop|Rich Thorium Vein|1423|587c08"] = { "09d9630a88a35e982366f78d6ef82a8c74619e240fa7439fb2e201bb92e4b36331bbc497d625cce0b705d8178aced736d0269bc385a3af243c9e24caa5351eaa6628aff684b6a745bfd800c3794bc579d0c43a4ad88be7df5cc9d6fddec9ac81bd6abdbcd9b5b94a1f931a8b919b128d3b698b1a636a98d95d18fb", "leg 8-9: no walking path (unreachable); leg 15-16: no walking path (unreachable) (on the Classic map)" },
  ["loop|Rich Thorium Vein|1428|a21ffd"] = { false, false },
  ["loop|Rich Thorium Vein|1447|b6e533"] = { false, "leg 7-8: no walking path (unreachable)" },
  ["loop|Rich Thorium Vein|1449|4b94ee"] = { false, "leg 4-5: a 408 yd walk for 103 yd straight" },
  ["loop|Rich Thorium Vein|1452|b1a99a"] = { "7b61698301438c51ae8f1255aa4601ad362dae25b1b015f6b2262bb575fdb5465ab2c6bba83969aa49bba579bba1ead5a5cae3a53b44a79cb8a29c7a9cfcbd984c6b911ced878d558b3cbc90dc69a0bb609ceb06981ad789892b8618cd8ae8dd8c58768867199146fc8a263d80e2ae7e224a", "leg 15-16: a 1022 yd walk for 341 yd straight" },
  ["loop|Silver Vein|1411|00f224"] = { "7a828c8b02c38df2c49402fc94029597a16599a099", false, 1413, "The Barrens" },
  ["loop|Silver Vein|1413|7d863e"] = { "82193d7d3a4083fa6b865a827dfb026c6c74687c9f6efd6a790d70792db27cce127dfddb7badc87acd937cbd3e9aeadba7da53aa3a7ead3a21aa4954a4ea3fa209df9f28d0a447eaa1a8229f28279c78398467b78e26cd8dc46f9534589823e689b30e8bf1258251da8031e87d92886231f339a3e23323f37333af70645376964e68973a7268337c57ec7f37c884183783c86886885b8918ba8c59a98a19c484794c83a8c2", "stop 40 is in zone 1443, not next to this one; leg 39-40 runs through zone 1443, not next to this one; leg 40-41 runs through zone 1443, not next to this one" },
  ["loop|Silver Vein|1417|66ddcc"] = { "8aece1907c3e9acbd59efaada74a81ac7b1ca19b96aa9bfdac5cd9b2ccc5b41b9ab72ab9bcca32ba7984b3b934b65833bd779ec936edca45d0d46584db04eac5849bc44535b554eab1346ba8a432a4c5999d950695d57b87954657d3934542f73d34ba4344da3f25d92c086f3d4dab3f4ed758eaa28837378b47d19327829dc70a8c2a57895b6792ab628dfbba891c45828c6c", "leg 19-20: no walking path (unreachable)" },
  ["loop|Silver Vein|1421|528670"] = { "65853468e28b7cc3cb9dc360a672939cf5f3a326bd9ac67d94d7188d575a8f38118c997e93e9b39979c3a1496fa458eaa72748ad676bb83689c1f5dabb2afaa9ac56a0bcc49bacee943ca897ec13992b7ea36b8f9e1b569bdacf92eb5290cc0f669b116bb85375a91479684b7af55e", "leg 7-8: a 951 yd walk for 144 yd straight" },
  ["loop|Silver Vein|1424|68881c"] = { "47890b4fc8bb47d82a36644c1eb35e32333858032553939853a4515cb48b60c41368e50070752c70945f6132e95b926f58b12a6a513aa73236cc5151c243adcb64b4d4c522e304f7ddb5ace56628d9f6bde06731fafbd5f4dc1dc999eab3b6a9b12613b6d543b324ada8f4f7a687a4b63921ad29ecb16a8bbd6ba5cc7c96b58d6cb1ccdfab2d4da44c45aa7b339c6bb052ea802fccf7", "leg 12-13: a 402 yd walk for 97 yd straight" },
  ["loop|Silver Vein|1434|499113"] = { "82c45c8284017f834f78e3417632bd73b2148192647dd2197b71ad7d21527e81047a40de77611e5f60286c81576e61b86f02346a124a63423a5f72235022345031874e01364c51ee4b12734cd2d54d086c3f28d94b399d4c5b05513a775a1a445c595e6169236859236ff7e36ea78666174d6a26d16b35ea73362a79e61f7f35b58295d982b5027fc4dc7a849272342978439c", "leg 35-36: a 1354 yd walk for 383 yd straight" },
  ["loop|Silver Vein|1440|faedfa"] = { "6745e56bf5eea57790bc8757bdd850e9b808ceaa06cc3b4ecb2baccedbc3d41c55d42ccfd83ca0d99c4ad96bd1d9db6dda4b06ddeafce27b1ce8aaf2e38caad2edd9c17c3cbcfcdab73d91b43d09a92d54a23dcfaa2c85a5fc35a54bc6a5fb09ad2af6b26bcec09b19c9ba0fb92829b52863b98920b4f975b06957b6da84b14aa8ac7a78a75a1ba86997a4e8e4a5284067168b39269f0e22593f257a49c57465854d", "leg 1-2: a 773 yd walk for 106 yd straight" },
  ["loop|Silver Vein|1441|481ad9"] = { "4478975ba81d61b83c6038c47a796380792193492e98294fa23994b29b13cd6e70d6fdfedd9d80e2ece8e2bb9be3a9fadc6905d55879cc0809cca9f9c7a9e7ab89e8a1288aa7a80da037bfa0e74d99d78396381b8e97d88a074581876a84d6d77f86c77ba66e72061668a6a36c55b36cc53d6375515e14e35884464734953d13bf36c42e1f154a1a55171c760a1ab697", "leg 37-38: a 366 yd walk for 85 yd straight" },
  ["loop|Silver Vein|1443|077877"] = { "63064258c84b760a019be82c9f67a3a47830a8a887a468d49fd9a4a899b6a5ab0e9d3b1396aa8095ab1a94fbee9dbc4592acef8c3d6c9bdd239afe27976e80a45ea0a8ae69a58dfeaa1d4dc33b47b87a1db0ba1bb8c920be49a1be891ec12887c02781b63749ba3697bd95e8c575dac4e52cc0151fc5e49fc0f399c7031cbe4335a3325398b3569f83eea4862caa26baa9b785a4971698873f8ce75c92470096b51c8b85148b53518ff14a4ad14e", false, nil, nil, { winding = true } },
  ["loop|Silverleaf|1411|957668"] = { "9136258f668a93f69f9127ad9ac89d9c09209ae9ba9649398e698a8cda228cba8a8fdaf9931b3aa41c00ab3dda8c7cdf840c687fbbef8a0bc2833a9382ba1284e95d8c58c08169178008b480a8288097aa7a179770f8066687bf7246dd66967542f73039a71732661545d6294b95b65275d760a4be63f33965c2606bd25071336d6fb49a75e44e7644af85e4c38942b091c2c495529c9303698ee4589354f48e853c8f25b2", false, nil, nil, { winding = true } },
  ["loop|Silverleaf|1412|484ba3"] = { false, "leg 10-11 runs through no zone" },
  ["loop|Silverleaf|1413|f27364"] = { "3aeb063c8ab650c6c154160f54e5ac5025d13e05364e252351450867a2bb65627063620a74421a7eb20b83a1fd7fb28c82835c80a3c78384287eb45e7ae3e274b45976f4f47a84938114d586952180356d7b05cb76c60774f6257556687676947866a978a67378563c7c063d7bb67c88e6eb8496438785d28a75b68c03838883418982cf990393c4867792e6a18e26978ca6d88fa6f68b778a62892263799b65f9ff618a3c5cd9ea", false, nil, nil, { winding = true } },
  ["loop|Silverleaf|1420|7c5688"] = { "754a988819d58c095d99496aab9970b599a9c0ca9ec32b81cd79f0c5495ec038b7d548aad3c788cb1669c1153db945ecbc26babfd7f5a51862a9e7dbb046e0b2f519aa7548a5e618a2d6879c27149a378e9197a98ff8148977fc8888678b28d87ff8c185b7b38a475b8866ee8d369f90e7099546ad9976369e65f2a2a5ad9d354094662e8f363594656d9614d48744bf85b42a6f44c76e46c36a97704c57806c085e6dc9c469ba326aeac6", false },
  ["loop|Silverleaf|1421|c3a5c1"] = { "5cb32f63735b6743dd6b14cd77ac17a04d1099fbdaa08b0e8df669bbd5a5c7544d9cc16a9781659281818591e88c12588c53228ad39c8c34188522d082834a7ef4687c650c7194fb72a4606f83ce7ab34472c2d76c73186512b9", false },
  ["loop|Silverleaf|1426|5df688"] = { "43f73249b71b48069c48c5f84cb6554ee6f058c5e658d5645fc5425fd5ad6d74e370d52a7095da76968a7937067319388ce9329239419498bc9e88d9a2a8ffb19824b6184bb8a7d6bf5813c35920c9d91cc849b2c1d9a1bd78e4a3797e9009d07f19b57cfa31783a1166396c6459ea5ff9a45ad95155892b4ff93451b8cc4f686d4af8a94d081648979f", false },
  ["loop|Silverleaf|1429|78a2b1"] = { "69c9065e694a5c29e857094a53e8b74e59394eeaac4b4b71459aee367bc83bac6e447dca3fdec84eee4e578e17598ccd59cbe959bb51595ab3901ab29c4ab6937c159e0ca0aa3cf1c3cd6ccdad0fd36d71db9d45dffc91df8babdf9a63d2bc3fca1c72c0ac21b04c30a7dab8ad0a6cb0bae5b50a1dbbbac7c8db0cc57a18d0aa0ed73910ce18b4ce677ec41694b646b6aa56dbae5821a0d89eac599ba52a059b49be93a9a08ae9a4", false, nil, nil, { winding = true } },
  ["loop|Silverleaf|1432|b33344"] = { "303c2143f9444a66cb43d5614a64a44ea5bf5145104a43bb3dc4973fd3ce37b2a645930a4d12d74e31cc5ca22164924767437363f42a5ea4db6115b158656657e66f5bc8515528e852eb055a0b59663bd14e5cd54cebc9", false },
  ["loop|Silverleaf|1436|e6357a"] = { "4af9d4562a274ceaf055ac725ecc9d6a9cf171bca57b6c59881cb89b2c2291eb6c6df6057a563981a6648fb5a79364ff9a446b96f3f69c433897f23b95915a90424384824e7e02d973e22969a2c66c935275941868a44964d5315e15405a36375297a5", false },
  ["loop|Silverleaf|1438|aeb0f3"] = { "5bc5185af48e67545777c4137bf3fe67c4ce65c52a6845e377565877e77582286687a8839088c0994896a98826aa9896b0182fb268adad0949aff9dba909eca3d994a00a3fa3fa66a0aadaa4ab459f1bae951c38905bdc8f5c50890c5f8c9b9e952a8e9c89f7972a0b86d9a87d69557e09dc86ca66852b12880bd5818c207e6baf76bc04640cdd62ca646569e76299836839336878a66037476086ca5d16815dc5f76415ca", false },
  ["loop|Silverleaf|1439|449796"] = { false, false },
  ["loop|Small Thorium Vein|1423|89af84"] = { false, "leg 6-7: no walking path (unreachable)" },
  ["loop|Small Thorium Vein|1428|303da7"] = { "2b494b453a43503b585fda4678f9819f28c8a64942b82a42debb1bea49cfecd700ea646eb993e5a323d7a534abba75d8c786cdd29692ceb777bff8f5a577089326117d76fc6cd5fc67090758b8a33526d3", false, nil, nil, { winding = true } },
  ["loop|Small Thorium Vein|1448|5ce987"] = { "56c83062877265f3937652299870f99d0118a1a13ea181a29372c497831ca1c3f29623a48055086f06986e97797039f0792c2a8f7d3771dead6d9d746bdc8b622b4c610ae3600a865cab0457faaa57898a5cf8dc6258b65c185b", "leg 11-12: a 1058 yd walk for 271 yd straight" },
  ["loop|Small Thorium Vein|1449|243b88"] = { "60b5a764027880422290e1e1a37298a952d5ad7268b28311c1554cc0a656ca4640c4b7e9c3b9dcbc4b42a19aa2982a788dea5f9e0d948e2ed08b5de481de627d7de5816c2a7ccaa3747a5fa1655a8df5a285b51d7435a1", "leg 7-8: a 552 yd walk for 125 yd straight" },
  ["loop|Small Thorium Vein|1451|810fd2"] = { false, "leg 27-28: a 469 yd walk for 128 yd straight" },
  ["loop|Small Thorium Vein|1452|c4614f"] = { "7e833c8183c88d035790141a92b5419587738f67d78df81a8a88108f689c91c80f9b78a893e9c699e9fb94eabe919ac492db98972c04a69cf1a2fbf9a92b7ca96b13a7b8dab0a6b0b47676b0f660ad46a5a57587a574c1aaa481a2c41aa962f79b128a8f0287", "leg 8-9: a 475 yd walk for 96 yd straight" },
  ["loop|Stranglekelp|1413|f06f34"] = { "a2484ea44816a6b7dba71791a77753a556dba656a7a57667a346a5a20675a1f63ca2960da615e0a5b61ca7863fa8567ba9a63aac064aabe685a906c9a89723a8e7b9ac77cbae77a4b1f790b267c9ae1807ae2973af8a58b13acbae3adbacfa17a4c9f9a319d1a829bca6b992a438d3a2988e", false, nil, nil, { winding = true } },
  ["loop|Stranglekelp|1421|e8f5fa"] = { "4f326d5733de59c47b5b55c85b168959074d5957e05e8a34614cd8680c0c669b79a565efaba67fb6b67ebfc61ccf42bfab42809ad3f9", "leg 13-14: no walking path (unreachable)" },
  ["loop|Stranglekelp|1424|e2a7ad"] = { "26db902dfad0353b5c3d7beb45dbd051bbdc598b58624b916f2b49760ae37e8b7086db9b8b8c3e8e7b1b938bcd98dc66a12d24a2ee60a9ae5ea77f268e3eb08e9de087fdfa83dd2a7a5cbc7ffc2075dbbd67cbee4dfcb03e3cbd35fd24351c7a2c5be2", false },
  ["loop|Stranglekelp|1434|38457e"] = { "4ae52d4804eb4bb4b548544b4643a536f34f3373042ba27823a21f14a1cb3003a03604024635964466544406e843976838d75039c7d538383637488738790b3a497c3749a936ba4736daec46b926450afd39bd1947fd6c4b6d9f486dd64c2e4e4f1deb537dcd572de755ed8d516d56548cd859dd0f5acc5e588c235b6bf15f0b4760aa96626a2967f9e05755c15115ce4f05594fd505", false, nil, nil, { winding = true } },
  ["loop|Stranglekelp|1436|accdb2"] = { "3466833d28d840699a3eea4b40bb5643abd7472d0e494ddc521e80612e7d55cdfb40a8113fc76342362b43452448c4894b43fd5073814c031b53a3005812955d721888810f74c0b866a17a5c31774551f945e2b93be34d3ed475", false },
  ["loop|Stranglekelp|1437|e598b4"] = { "07c8980f08b70c29a90c9a68101ae112a9b5166a4d183af91c4a7c2459fc29d9703169623128e82b18e92b384e2678901f473e1ef6941cc6271da58b21749621940627242028c37b2e534d3942e83fa2bb44d2ab49524641a2293aa25a3502662fb2bf2802ce2153751c53d91aa44d1ca4e618f54417f6c51116df18077710f7d307d7d8", false },
  ["loop|Stranglekelp|1439|6bc336"] = { "3c6f144dfebf511ea753fe05528d91564d3d531ccc59bc605a2bdb579b655aeb3d5cdac15b8a425d69c558496a5b692c5cd8d58203478bd28f84428275f2df69e36069346564241662547b5ad44b5d84945ed5185cd5bd5675914f056350060555a6305b764b5786bf51d6d75447a35957725b780f5488955098bd4c78a155ea2f4d2ab4531b4c565c5251cc244c9c834fdcf14e7d8d4e8e0c", "leg 1-2: a 1807 yd walk for 459 yd straight" },
  ["loop|Stranglekelp|1440|9a5335"] = { "0a623f0f92b016d3221fa3da1b342818a4b412c4c81634fa16c5951ac5171c547a21f46a33e6d1763b4a7aeb7f7eab607f0b05829b87a7ba80af8a10b3a920cafb27ccaba0d80a76d19a3aca9a76cc29f0c849dcc9f947c8e865c4b7e522a35821f2bc1d32c815a23014128f", false },
  ["loop|Sungrass|1422|b063c0"] = { false, false },
  ["loop|Sungrass|1423|d61956"] = { "2ed4a13275954f4b7a69bb0e747c1a7c1d8d7e0b44772a0687a930914c1d952a869e49f79ec78ca8a677a35617a9f50e9a54137dd4397866533db5ce", "leg 2-3: no walking path (unreachable)" },
  ["loop|Sungrass|1425|43957c"] = { "2e88292f18b03808f944a9d84bea79503a255859d55e596860a8b960483468a7fc7178ac74d9327868c57688297f078e89c78e88582782e9357eda0d6f2ab381ba89af29e2b84a56b679aabb0939c8482fc1782dba9806b648a2af993aa92940a8789eaef827b2c7b7ab5773a547f39fc7319e37ce9c68c694b85a96a7d69007538a369583e6cb5e575b57f77f4b68964318d6386868", false },
  ["loop|Sungrass|1444|1d12cb"] = { "91a79299f82d9917c29b2747adc7abb3871ab2c6a6b6d6d5b72666b4d633b9e616c43666c9a616ccb643d215b2d2c718cc6736b41783c0389ebf191bbfb966be29b8ba6942b8f8edb538c5b3491eaf991eb0a99cb859a6b7ea17b3e9e29f9b2f997bc08ebbe58a4b208a7aab91da6e9249c29a19ac9558ee8d57e98577be6bc3f360b3b761d3496aa2946d01fd71b1ab7202206fa38377a3df8353bb8044708084e680955788376f", "leg 31-32: a 2081 yd walk for 668 yd straight" },
  ["loop|Sungrass|1447|cba0cd"] = { false, false },
  ["loop|Sungrass|1449|315b4e"] = { "35d6714685ed5435ea63c55c78b46f8f94e192f2e8adc509bbd5c6ce16719c48c597399d991c04943d10908e6f866d577b2b2c7dba246b08b7645741668849685a316d5b7b76cbfd7b7d7170ce8e693cae600c0553fb8b58ba82491a3e", false },
  ["loop|Tin Vein|1411|00f224"] = { "7a828c8b02c38df2c49402fc94029597a16599a099", false, 1413, "The Barrens" },
  ["loop|Tin Vein|1413|60dc86"] = { "82193d84794c83a8c283c86884183786885b8918ba8a19c49239669f28d0a1a8229f28279c78399236fa8e26cd8467b77f37c87c47d676964e7064537333af7c525f7d928889b30e8dc46f8fb45191e4169534589823e69320f78bf1258251da8031e876b20d6231f339a3e23323f368973a7268336c6c74687c9f6efd6a790d70792db27cce127dfddb7badc87acd937cbd3e7c2b717dfb02797afb7adaac7d3a40", "stop 37 is in zone 1443, not next to this one; leg 36-37 runs through zone 1443, not next to this one; leg 37-38 runs through zone 1443, not next to this one" },
  ["loop|Tin Vein|1421|528670"] = { "65853468e28b7cc3cb9dc360a672939cf5f3a326bd9ac67d94d7188d575a8f38118c997e93e9b39979c3a1496fa458eaa72748ad676bb83689c1f5dabb2afaa9ac56a0bcc49bacee943ca897ec13992b7ea36b8f9e1b569bdacf92eb5290cc0f669b116bb85375a91479684b7af55e", "leg 7-8: a 951 yd walk for 144 yd straight" },
  ["loop|Tin Vein|1424|c86b68"] = { "1eb35e25318e2a31fa58a13d9842259f61eca73236c243adc9e47ab6d543b324ada50420a8f4f7b12613b3b6a9a687a4b63921c999eaf3fbf5cc7c96ba5b68aa7b339c6bb09e8b1eadfa35a3f88e9509219249d07349f3663a3a52ea804fc8bb47890b47d82a70e57666c5015cb48b6153fa6132e95b926f58032553939853a45136644c3173dd323338", "leg 10-11: a 354 yd walk for 91 yd straight" },
  ["loop|Tin Vein|1432|acda00"] = { "3a050b4117994659764afb96454db24c3e01580dca5bdee892ab20a21b6fb3ec4abaabcacb6bdbc66b10badaffb4ca3ac1aa63b87843b0b774b7b71dc9d77ecce65ac80462c8028ac1231bbfb407b8847dadb50aafe332a763169b925759c266", "leg 14-15: a 615 yd walk for 125 yd straight" },
  ["loop|Tin Vein|1433|ea9000"] = { "2bc30f36c2774a523c57f11b63e2287021a39085ecac97afb8c82fc78758c27597d486cfcf4848e04834dca9e4cc0ac6c4ba27c2bc33bf3d6db52bcba47baea5fc9c877c7197db679fca96aa0a18a708fe99478389278166c6ad65359a5e54d45c13f554735e47246649a5f73606412fc5553603e0", "leg 2-3: no walking path (unreachable); leg 2-3: a 1743 yd walk for 167 yd straight (on the Classic map)" },
  ["loop|Tin Vein|1437|52d136"] = { "53571553679455782c5d87c85bf74760a6ec7437a77b26fd84576f84b80a8898e98cd95a8929fb8039fe80c9597c499976a9c6752a5c88cab58c2c56932c1a999be39d7ccea26c85a64c1cac4bf6adbb23aa6aa1aa69ebad3902b2d843b61744b006e8a8d64dadd603b1057ab2d50ba7f5806fb39d62d2e45d129b57626d5e03e2", "leg 11-12: no walking path (unreachable)" },
  ["loop|Tin Vein|1440|bc3254"] = { "6745e56bf5ee81e71897c55ea57790a52840b5688dbdd850c1b7b1c8b9adc9ba0fceaa06e7e9bfe27b1cdbeaf7d84bbed97c46e2dd93d2edd9c94d2ed05cd5d4bcabd35c4dcc9bbdcc1b56cccabac0bb20b70a9bb14aa8a9ad4fa5fb09ac3a59b49950b0b958a069ae8b088c8bb9038cb9d48cfaf4858b44856bb684ec467dcb6e7c3a077f18707847da67168b39269f0e22593f257a49c57465854d", "leg 1-2: a 773 yd walk for 106 yd straight" },
  ["loop|Tin Vein|1442|06f93e"] = { "478afd4c6a5d5399f4591a6f5ba85661987f71d75871559662135f5b335153b3134d81ed5871ca58824a59d2c266e2d869422f6831717142707292fb7813667444087e34ec84054a8765bb80f62f7ce5d278566484570c8c87148ac6b7897645a3b62aad6656b394ccc3d71fc2a7c8b90846aa798cbab9c4cd4d85c0bf09bdfe58b99df8b58db89b9e9a9dbef8586db5", "leg 24-25: a 606 yd walk for 111 yd straight" },
  ["loop|Truesilver Deposit|1413|e0a3c3"] = { "2aa39a2cb384842a692cb3bf", "stop 1 is in zone 1443, not next to this one; stop 2 is in zone 1443, not next to this one; stop 4 is in zone 1443, not next to this one; leg 1-2 runs through zone 1443, not next to this one; leg 2-3 runs through zone 1443, not next to this one; leg 3-4 runs through zone 1456, not next to this one; leg 4-1 runs through zone 1443, not next to this one" },
  ["loop|Truesilver Deposit|1425|225216"] = { "9346bc9926cda246fba79698add61bafe587a455dc9b658096046fa4d38ba45295ac2254b221f8ae932bb2e458ce76c9c987afc70879c5c986cc0a2bbc1aa2befbeccb9bd7bd4df7a22e969c2e5f940d769bfd4da6cd54af4c25b07b92a86b1c9f7b97a29a42aba9f4b17a49b9b9e6c07923b8e861ade8e2a8d8608c9ac385ca7b759b0a69597967fa8d5efacc5afbf8564a6550099d3bb99055d69765f7036ce6a574f62e", "leg 15-16: a 1859 yd walk for 570 yd straight" },
  ["loop|Truesilver Deposit|1428|20b3bf"] = { "c796eacf2760d7a798d2d67ccd25aadc15f1df5427ea646eede5e7ecd700ede852ea49cfdebb1bdbf9c8c34a1db51a31a649425fda46591aac4e3b50413b2e453a43386a152b494b29b81a2654cb3526d340e76343c8c64db96158b8a35d194e6709076b0729614690637481a6c4f6a323d7aae385b26378b142cec06275bee329caa40bb993e5b944c0b8a610b235caa57708bff8f5c47794", "leg 4-5: a 472 yd walk for 119 yd straight" },
  ["loop|Truesilver Deposit|1446|c47709"] = { "932b0c97aada99aa1f9e7a1da309ffa169719ff92a99289ba7e962ac18d7a7a85da3d887a087c2a4f78aacb51992f4378ae3ea7c63cd78b3cc7774c170642453f5925566035a26d95526be53470e4f170850a75655a75f51a7c04bf79f3d073544ba804b4a5c4f9a3d519aac4bfaef45cb3649bb504d3c9b517cae6a49357858fc7a7c8e808ca9891c4f8d5c5194cc0293fb818f4bb2892b9e8ebb4e", "leg 10-11: a 977 yd walk for 182 yd straight" },
  ["loop|Truesilver Deposit|1447|371a58"] = { false, "leg 1-2: a 1829 yd walk for 130 yd straight" },
  ["loop|Truesilver Deposit|1448|0f21a1"] = { "61d9d35d9a0857faaa5cab04600a86610ae3622b4c66abda6bdc8b65ccf47adf2a7ede8a7b4e67810cc38f7d37c582ead702f5db82cee4d2eae9c2f8f262ecf602c8ee72a5ee1138e6b10de2a1a0de50cbd6d15acd711fcc21d8c10163bab1d5b8f129a1a13e9d01189870f98e51318652fa9372c4a181a2a1c3f294b39498233e94532a8774de80550865f3935e265d61c74f6237a956c8305f18526238ba5d98e957898a", "leg 15-16 runs through no zone" },
  ["loop|Truesilver Deposit|1452|4a812e"] = { "8df81a8f67d78867194bc7895357398a263d8935d485f3ef7e833c80e2ae7e224a7b61698301438f126e9b128aa962f7a2c41aaaa481a574c1a57587aa4601ae25b1b015f6b575fdb4666fb18646ad362dad46a5b266bccb2b6fd91c6fb9eccda71cd59cfcbd878d55984c6ba29c7aa2fbf9a0bb609ceb06a53b44a92b7ca96b13a5cae3a1ead5a579bbaa49bba83969a7b8da9b78a88ae8dd89892b8618cd8a8810", "leg 6-7: a 374 yd walk for 124 yd straight" },
  ["loop|Wild Steelbloom|1413|0f10a2"] = { false, "stop 1 is in zone 1443, not next to this one; leg 1-2 runs through zone 1443, not next to this one; leg 21-1 runs through zone 1456, not next to this one" },
  ["loop|Wild Steelbloom|1417|f375e2"] = { "28da4c292aff2d2b6b373bf9408b624dbb37573afa5f2b3c6aec5784ecaa96ec15965b4da2fc03aa3bf2b18c27bcead1bc8943d1d618cbe544b4e41babe42c9f74958ce50c7d75567634fc6ef4ad67043060638059b38853b3295a773b", false, nil, nil, { winding = true } },
  ["loop|Wild Steelbloom|1424|f853cd"] = { "2c6d3a3cf54a6694e2a6f223c0232de1c3f7e234d5dcf584e305ecff3baaf83bebe99c64c3a4a0b6c4dca8550fb18623b3f6b4a2d884b60907b1da9db4ed91ad3d82a24be09a4b3b", false, nil, nil, { winding = true } },
  ["loop|Wild Steelbloom|1434|d43377"] = { "2fa19f3511954471714512294bf2424f91774ba1205620ef6761197600ea7a20e87e916b81322c8293277ca3678283ec7fc43d8214b483e57c7e76537f66f97bf6ea76b7357556346d171261f9c75929db5b4a4255fad054ab2e530a3c5359e54b199f4809ed47aa4a41fa2744b9e34508c74d485c5168d158890361c7d86a26ba6175af75d28976020e5a43f75613de5722ac5292c34642d84192c03db2a03c9247", "leg 33-34: a 525 yd walk for 111 yd straight" },
  ["loop|Wild Steelbloom|1437|9a6319"] = { "4e579b5407225ee2b666b2f97c32f396234b9e5395aa6573aa7623b14558bd35b7c58674cf46d1be572ebcb7f3aed8e3787bf97e18528818aa8697a681874b71e68660369360e75668d78064a7e65d285a552850", "leg 1-2: a 393 yd walk for 123 yd straight" },
  ["loop|Wild Steelbloom|1441|69d017"] = { false, "leg 28-29: a 857 yd walk for 262 yd straight" },
  ["loop|Wild Steelbloom|1442|e2cbc4"] = { false, "leg 27-28: a 1435 yd walk for 461 yd straight" },
  ["loop|Wintersbite|1416|d33b78"] = { "52079e5a57ed5e36247355c17bc69f89a6b970682e7c28ad70aa1f694a256449955dc917531861", "leg 3-4: a 859 yd walk for 235 yd straight" },
  ["nodes|Arthas' Tears|1422|652f66"] = { "72227b76c726676ad4824cbc7e7a2485575c", false },
  ["nodes|Arthas' Tears|1423|a89aa2"] = { false, "leg 5-6: a 2626 yd walk for 544 yd straight" },
  ["nodes|Arthas' Tears|1448|34c0bb"] = { "72626a8e93a2897d7c7baed46acdda600b9d", "leg 2-3 runs through no zone" },
  ["nodes|Black Lotus|1423|cea06c"] = { false, "leg 1-2: no walking path (unreachable)" },
  ["nodes|Black Lotus|1428|4835a4"] = { false, false },
  ["nodes|Black Lotus|1451|df0b2c"] = { false, false },
  ["nodes|Black Lotus|1452|a23368"] = { "add63da6aa49a3dbce97499d9377eb7e7181", false },
  ["nodes|Blindweed|1435|924140"] = { "54380853364162d58d90653f81064973f66e", false },
  ["nodes|Blindweed|1449|23d3c2"] = { "7f734374b2836dd2fa83949b99d4d591e3eb", false },
  ["nodes|Briarthorn|1411|fc5abe"] = { "9e01e69a91a29f315099c121917277a0745e", false, 1413, "The Barrens", { area = "north" } },
  ["nodes|Briarthorn|1413|e91df7"] = { false, false, nil, nil, { area = "south" } },
  ["nodes|Briarthorn|1421|4fde13"] = { false, false },
  ["nodes|Briarthorn|1424|fef588"] = { "6f966e497937466a2455ca395f3947b3f629", false },
  ["nodes|Briarthorn|1431|01b42e"] = { false, false },
  ["nodes|Briarthorn|1436|2911c9"] = { "5e159759162458da08662b22a28ba5", false },
  ["nodes|Briarthorn|1437|7da43c"] = { "96442187642d72256885171ea2095ca0c5db", false },
  ["nodes|Briarthorn|1440|8fb856"] = { false, false },
  ["nodes|Briarthorn|1442|3c4f18"] = { false, false },
  ["nodes|Bruiseweed|1411|a6e867"] = { "9da0aa9661e492420092223b94f23b79932d", false, 1413, "The Barrens", { area = "north" } },
  ["nodes|Bruiseweed|1413|22a5bc"] = { "77056484994f7c6b437d7da970ed2e712b22", false, nil, nil, { area = "south" } },
  ["nodes|Bruiseweed|1421|2756bd"] = { "77cb1a97caaba08a03c5170a7fb90a7818c0", false, nil, nil, { winding = true } },
  ["nodes|Bruiseweed|1424|8121ac"] = { "68765e3fc395418533676ac4b37a49b4b8e1", false },
  ["nodes|Bruiseweed|1433|71e213"] = { "c03bdaa20ce5953bc666629baf9922ad4a03", "leg 1-2: no walking path (unreachable); leg 3-4: no walking path (unreachable) (on the Classic map)" },
  ["nodes|Bruiseweed|1436|30b970"] = { "93f3509c22c49b637da39c4960492a8f14e5", false },
  ["nodes|Bruiseweed|1437|bd6436"] = { "56076444942d73732b77c2bc82dbff273a49", "leg 3-4: a 783 yd walk for 102 yd straight" },
  ["nodes|Bruiseweed|1440|791828"] = { "8f5a2092fb60dcecb8de7c49ab48e524141c", "leg 3-4: no walking path (unreachable)" },
  ["nodes|Bruiseweed|1442|8336d9"] = { false, false },
  ["nodes|Copper Vein|1411|5b841c"] = { "64544e6e141884535885e4497df7ef716624", "leg 3-4: a 1643 yd walk for 210 yd straight" },
  ["nodes|Copper Vein|1412|360e4c"] = { false, "leg 2-3: a 1977 yd walk for 465 yd straight; leg 3-4: a 1617 yd walk for 175 yd straight (on the Classic map)" },
  ["nodes|Copper Vein|1413|f90645"] = { "92f44992f50a9ff73f92672253f54771637d", false, nil, nil, { winding = true } },
  ["nodes|Copper Vein|1420|abfba0"] = { "3bed1672fb01c0392fced6528e57337fb743", false },
  ["nodes|Copper Vein|1421|bd05d3"] = { false, "leg 4-5: a 738 yd walk for 190 yd straight" },
  ["nodes|Copper Vein|1426|fec720"] = { false, false, nil, nil, { winding = true } },
  ["nodes|Copper Vein|1429|1a0bf0"] = { false, false },
  ["nodes|Copper Vein|1432|17f13e"] = { "5a1e074295025954295993546123c8", false, nil, nil, { winding = true } },
  ["nodes|Copper Vein|1433|99c970"] = { false, "leg 4-5: no walking path (unreachable)" },
  ["nodes|Copper Vein|1436|7654c4"] = { "73f3544fa7474ac800676c28683d0e6f1bff", false },
  ["nodes|Copper Vein|1439|d8e5e0"] = { false, false },
  ["nodes|Copper Vein|1454|445b98"] = { "8621868d218f", "2 stops (fewer than 3); loop 290 yd (under 300)", 1411, "Durotar" },
  ["nodes|Dark Iron Deposit|1427|87dde9"] = { "77075881081873f4452c95eb3a65db697676", false, nil, nil, { winding = true } },
  ["nodes|Dark Iron Deposit|1428|8d1cf5"] = { "cf1722c5171ab53a3146ab3bb47608d01676", "leg 1-2: a 432 yd walk for 115 yd straight" },
  ["nodes|Dreamfoil|1422|77bb90"] = { "91e8419379e7591a5570e26275c56c78975c", false },
  ["nodes|Dreamfoil|1423|58d6d3"] = { "b1abb6b12ad8c288c08dd4bc8628f9687b1a", "leg 2-3: no walking path (unreachable)" },
  ["nodes|Dreamfoil|1428|659060"] = { "3cfb1e558b12bc67d7e0b77495770672b620", false },
  ["nodes|Dreamfoil|1447|8f5a30"] = { false, false },
  ["nodes|Dreamfoil|1448|b2a735"] = { "82424a82837d69757d65e91a77cdca9472e5", "leg 5-6 runs through no zone" },
  ["nodes|Dreamfoil|1449|9a71c0"] = { "901a1492faed604c075ae8b083933f9db95c", false },
  ["nodes|Earthroot|1411|e43b00"] = { "61442976c32b72641c7475336458005fc610", false },
  ["nodes|Earthroot|1412|e3d64c"] = { false, "leg 2-3: a 4808 yd walk for 1031 yd straight" },
  ["nodes|Earthroot|1413|9c754b"] = { false, "leg 1-2: a 3061 yd walk for 808 yd straight" },
  ["nodes|Earthroot|1420|6c30f5"] = { "62d6456c854b901527c10533dd660081471a", false, nil, nil, { winding = true } },
  ["nodes|Earthroot|1421|f3d731"] = { "8394cd76050680070a828dad9ffcf18d9726", false },
  ["nodes|Earthroot|1426|a191c3"] = { "b0e91aa2090a95791aa1087eb01808bc6835", false },
  ["nodes|Earthroot|1429|3bd28a"] = { false, false },
  ["nodes|Earthroot|1433|7df639"] = { false, false },
  ["nodes|Earthroot|1436|2cca88"] = { false, false },
  ["nodes|Earthroot|1438|2edf53"] = { "75454768b57070a855666b2e8149f375c649", false },
  ["nodes|Earthroot|1439|e21293"] = { false, false },
  ["nodes|Fadeleaf|1416|21a209"] = { "a1071295c6a87ce3163c695384da51c626ed", false },
  ["nodes|Fadeleaf|1417|6acb50"] = { false, false },
  ["nodes|Fadeleaf|1418|5970bc"] = { "5b681c5b2629a5e70aa31a87a51b4b8a7991", false },
  ["nodes|Fadeleaf|1434|15f53e"] = { "64127754324e44924153740867a831743312", false },
  ["nodes|Fadeleaf|1435|bda1ce"] = { "7435996416043759fb51684d5fc7be7066ac", false },
  ["nodes|Fadeleaf|1445|1cd0e0"] = { "6fe9e767690160c31f6e136c71a8627f7afd", false },
  ["nodes|Firebloom|1418|101b10"] = { false, false },
  ["nodes|Firebloom|1419|fece22"] = { "a0c6049e77029787338b06b07b6293a244e1", false },
  ["nodes|Firebloom|1427|9dceea"] = { false, "leg 4-5: a 632 yd walk for 96 yd straight" },
  ["nodes|Firebloom|1446|37b320"] = { false, false },
  ["nodes|Ghost Mushroom|1425|2ef97e"] = { "922d1e906da18e9ae19376c09a96d5", "leg 3-4: no walking path (unreachable)" },
  ["nodes|Ghost Mushroom|1443|bacbc5"] = { false, false, nil, nil, { winding = true } },
  ["nodes|Gold Vein|1413|0b0b9a"] = { false, "stop 6 is in zone 1443, not next to this one; leg 5-6 runs through zone 1443, not next to this one; leg 6-1 runs through zone 1443, not next to this one" },
  ["nodes|Gold Vein|1417|816cc6"] = { false, false },
  ["nodes|Gold Vein|1425|bee812"] = { false, "leg 5-6: no walking path (unreachable)" },
  ["nodes|Gold Vein|1434|91c807"] = { "8394667d213f4569e76298206f17ce702758", false },
  ["nodes|Gold Vein|1441|df944e"] = { false, false },
  ["nodes|Gold Vein|1443|e9c6ec"] = { "52fa1049f93353b85e55015c63d28790a72f", false },
  ["nodes|Gold Vein|1446|571470"] = { "558737522cb3893bda906c30926b2ab2a73b", false },
  ["nodes|Golden Sansam|1423|660303"] = { false, "leg 1-2: no walking path (unreachable)" },
  ["nodes|Golden Sansam|1425|002651"] = { false, false },
  ["nodes|Golden Sansam|1428|261f4b"] = { "84589379988b5b67b238177c7ef960ed08c0", false },
  ["nodes|Golden Sansam|1447|4cb3fc"] = { false, false, nil, nil, { winding = true } },
  ["nodes|Golden Sansam|1449|0a060c"] = { "56443178d4cd8e12b487257d9b6b263586a8", false },
  ["nodes|Golden Sansam|1451|fc08a1"] = { false, false },
  ["nodes|Goldthorn|1413|42e607"] = { "8d429b95a1bea182ca9f141658631a5cd205", "level 10-25 in a 35-45 zone", 1445, "Dustwallow Marsh" },
  ["nodes|Goldthorn|1416|3544d9"] = { false, "leg 2-3: a 904 yd walk for 289 yd straight" },
  ["nodes|Goldthorn|1417|59daee"] = { "831b70722c2046655465a5377f75f3c1c47b", false },
  ["nodes|Goldthorn|1434|6c9c34"] = { false, false },
  ["nodes|Goldthorn|1435|1c4eb3"] = { "1a6a31391a2046aa459e7b0a4c8506266702", false },
  ["nodes|Goldthorn|1444|f3202d"] = { "7f753b8144219e7828c418fd9ce947933957", false },
  ["nodes|Goldthorn|1445|464da8"] = { "754ac8716a767686e585e5547e37748c8922", false },
  ["nodes|Grave Moss|1431|656be8"] = { "cabb4738974739d6722a862d287774", false },
  ["nodes|Grave Moss|1437|2bd3d3"] = { "7163f8", "1 stops (fewer than 3)" },
  ["nodes|Grave Moss|1443|0839cc"] = { false, false },
  ["nodes|Gromsblood|1419|4e1c44"] = { "92283193f90668b61c66e51a84563193f554", false },
  ["nodes|Gromsblood|1440|80e0b7"] = { "cd8cd8df9c5bd74b53d36b0ecfda87", "leg 1-2: no walking path (unreachable)" },
  ["nodes|Gromsblood|1443|0fd089"] = { "8f5c0c828b647ebc14791d4b839db185ad0e", false },
  ["nodes|Gromsblood|1448|a870a5"] = { false, "leg 6-1 runs through no zone" },
  ["nodes|Icecap|1452|585ff7"] = { false, "leg 5-6: a 882 yd walk for 218 yd straight" },
  ["nodes|Incendicite Mineral Vein|1437|232601"] = { false, false },
  ["nodes|Iron Deposit|1413|4a9ce5"] = { "84da6e8ed9b2ac8943acca45a39a105bedff", false },
  ["nodes|Iron Deposit|1416|86e74f"] = { "84179b7376357b055475427f", false },
  ["nodes|Iron Deposit|1417|d14c34"] = { false, false, nil, nil, { winding = true } },
  ["nodes|Iron Deposit|1434|6848e6"] = { false, "leg 2-3: no walking path (unreachable)" },
  ["nodes|Iron Deposit|1440|f40720"] = { false, "leg 1-2: no walking path (unreachable)" },
  ["nodes|Iron Deposit|1441|d05d00"] = { false, "leg 3-4: no walking path (unreachable)" },
  ["nodes|Iron Deposit|1443|13e2d4"] = { "90a72fa2c743ae172f74b2775548415129eb", false },
  ["nodes|Khadgar's Whisker|1416|e54a55"] = { false, false },
  ["nodes|Khadgar's Whisker|1417|a56716"] = { false, false },
  ["nodes|Khadgar's Whisker|1434|a88987"] = { false, false },
  ["nodes|Khadgar's Whisker|1435|1e6dcf"] = { false, false },
  ["nodes|Khadgar's Whisker|1444|1b704b"] = { "93b9479c6a3dd0570ed16635c28614af172b", false },
  ["nodes|Khadgar's Whisker|1445|b9b53d"] = { "63575466684166a92a839b2e76475466a2fa", false },
  ["nodes|Kingsblood|1413|0ad407"] = { "722ced754beb7e79477ca53f79154b722b2a", false },
  ["nodes|Kingsblood|1424|ddb5d2"] = { false, false },
  ["nodes|Kingsblood|1434|aed8a0"] = { false, false },
  ["nodes|Kingsblood|1437|f5af38"] = { "9eb6729d655c94353f36c45ea1c8d4a4d820", false },
  ["nodes|Kingsblood|1440|4d0ac1"] = { "d12ad0af581833f57433b631733a2074baed", false },
  ["nodes|Kingsblood|1441|581d90"] = { "63d839b74e6eb57c72c39b37d12abc20c241", false },
  ["nodes|Kingsblood|1442|1aca50"] = { "558b265479ff5df80855c2a4b0a8f9ce5ed4", false },
  ["nodes|Lesser Bloodstone Deposit|1417|c8bc58"] = { "d88527", "1 stops (fewer than 3)" },
  ["nodes|Liferoot|1413|531b9b"] = { false, "stop 4 is in zone 1444, not next to this one; leg 3-4 runs through zone 2652, not next to this one; leg 4-1 runs through zone 1444, not next to this one" },
  ["nodes|Liferoot|1434|50eb8c"] = { "58139167224e6524665f753749bad0449933", false, nil, nil, { winding = true } },
  ["nodes|Liferoot|1435|c40ccd"] = { "cd0aa9d80befcf960482871e50e63d", false },
  ["nodes|Liferoot|1437|1127bd"] = { false, false },
  ["nodes|Liferoot|1440|eb2f89"] = { "cc0a24cc0b26a0ccc49e7bebafd9f7bc6862", false },
  ["nodes|Liferoot|1443|0ff7f4"] = { "83dcbc94bcf1bc2c3097caf986ac18702cd0", false },
  ["nodes|Liferoot|1445|fd5ce4"] = { false, false },
  ["nodes|Mageroyal|1411|c3ff22"] = { false, false },
  ["nodes|Mageroyal|1413|71f207"] = { "73fa207268e171e80c71261c743564839808", false },
  ["nodes|Mageroyal|1421|5cc591"] = { false, false, nil, nil, { winding = true } },
  ["nodes|Mageroyal|1432|ced91b"] = { "8f943194732f64d2834e983d62d71668f550", false },
  ["nodes|Mageroyal|1433|4d594b"] = { false, false },
  ["nodes|Mageroyal|1436|77386c"] = { "62952f62962d8356f193b4f594f408800502", false },
  ["nodes|Mageroyal|1437|63d22f"] = { false, false },
  ["nodes|Mageroyal|1439|7418d9"] = { false, false },
  ["nodes|Mageroyal|1440|422533"] = { false, "leg 5-6 runs through no zone" },
  ["nodes|Mithril Deposit|1413|a0bc26"] = { false, "2 stops (fewer than 3); stop 2 is in zone 1443, not next to this one; leg 1-2 runs through zone 1456, not next to this one; leg 2-1 runs through zone 1443, not next to this one" },
  ["nodes|Mithril Deposit|1425|2be075"] = { "9266fe72265653fa2c550c07820a2caf9bf3", "leg 5-6: no walking path (unreachable)" },
  ["nodes|Mithril Deposit|1443|dfee03"] = { "537a1c4a49f349b93754314c56428352286e", false, nil, nil, { winding = true } },
  ["nodes|Mithril Deposit|1444|def193"] = { false, false, nil, nil, { winding = true } },
  ["nodes|Mithril Deposit|1446|c0927c"] = { false, false },
  ["nodes|Mithril Deposit|1447|8d2ec5"] = { false, "leg 1-2: no walking path (unreachable)" },
  ["nodes|Mithril Deposit|1448|f86e82"] = { false, false, nil, nil, { winding = true } },
  ["nodes|Mountain Silversage|1423|942ddf"] = { "d0e933c93824cd87439be4b08e9c66d26a72", "leg 3-4: no walking path (unreachable)" },
  ["nodes|Mountain Silversage|1428|d09bfc"] = { false, false },
  ["nodes|Mountain Silversage|1447|54e4d3"] = { false, false },
  ["nodes|Mountain Silversage|1448|407aeb"] = { "5655be6225a078f5a77926f66df75c60e73f", false, 1452, "Winterspring", { area = "west", winding = true } },
  ["nodes|Mountain Silversage|1449|a812a9"] = { false, false },
  ["nodes|Mountain Silversage|1452|200506"] = { false, false, nil, nil, { area = "east", winding = true } },
  ["nodes|Ooze Covered Gold Vein|1441|455262"] = { false, false },
  ["nodes|Ooze Covered Gold Vein|1444|7e7282"] = { false, "stop 3 is in no zone" },
  ["nodes|Ooze Covered Mithril Deposit|1441|455262"] = { false, false },
  ["nodes|Ooze Covered Mithril Deposit|1444|7e7282"] = { false, "stop 3 is in no zone" },
  ["nodes|Ooze Covered Rich Thorium Vein|1451|dfa5e4"] = { "65e24e71a27b72f47284df0d56ca3d375a62", false },
  ["nodes|Ooze Covered Silver Vein|1441|455262"] = { false, false },
  ["nodes|Ooze Covered Thorium Vein|1449|f06cec"] = { "7dfd0979fdab733d2e", false },
  ["nodes|Ooze Covered Truesilver Deposit|1444|8ab948"] = { false, "stop 3 is in no zone" },
  ["nodes|Ooze Covered Truesilver Deposit|1449|d6548e"] = { "7dfd0979fdab093f26733d2e", false, nil, nil, { winding = true } },
  ["nodes|Ooze Covered Truesilver Deposit|1451|dfa5e4"] = { "65e24e71a27b72f47284df0d56ca3d375a62", false },
  ["nodes|Peacebloom|1411|f29411"] = { false, false },
  ["nodes|Peacebloom|1412|f20475"] = { "5ef6456397f7645a9f72b73b80863570a2c4", false },
  ["nodes|Peacebloom|1413|979c35"] = { "7379fb758c246249ef53b62081460872f768", false, nil, nil, { winding = true } },
  ["nodes|Peacebloom|1420|da26ff"] = { false, false },
  ["nodes|Peacebloom|1421|a83b37"] = { "93324e9741b262945686292a839be793ba35", false },
  ["nodes|Peacebloom|1426|473b1d"] = { false, false },
  ["nodes|Peacebloom|1429|3cd1a6"] = { "a24a39af59fbdc2a18b37d22421de270a9f3", false },
  ["nodes|Peacebloom|1432|be6b97"] = { "4412526563ba9fb933957c3d810b3f4ac760", false },
  ["nodes|Peacebloom|1436|645eda"] = { false, false },
  ["nodes|Peacebloom|1438|cbfe72"] = { false, false },
  ["nodes|Peacebloom|1439|e3802c"] = { false, false },
  ["nodes|Peacebloom|1456|a798d8"] = { "6b82f63817221856dd2fa9efd57c2cd3b872", false },
  ["nodes|Plaguebloom|1422|f55c16"] = { "5f78ed768855866a62b16c07a0c93b758568", false },
  ["nodes|Plaguebloom|1423|cfa40a"] = { false, "leg 1-2: no walking path (unreachable); leg 1-2: a 1614 yd walk for 453 yd straight (on the Classic map)" },
  ["nodes|Plaguebloom|1448|a4dced"] = { "68b64970670666eb0a839d128fd35c743389", "leg 4-5 runs through no zone" },
  ["nodes|Purple Lotus|1425|370ece"] = { "a49afdaddb1eae5bfba41d01a10c109ffa55", "leg 1-2: no walking path (unreachable)" },
  ["nodes|Purple Lotus|1434|e8e8de"] = { false, false },
  ["nodes|Purple Lotus|1440|6102c0"] = { false, false },
  ["nodes|Purple Lotus|1444|95f1fb"] = { false, false },
  ["nodes|Purple Lotus|1446|461653"] = { "778a6266ebc66393509ad3b6a3183d876747", false },
  ["nodes|Purple Lotus|1447|071d6b"] = { "55093763992a63d80863173f57d83933f9e3", false },
  ["nodes|Rich Thorium Vein|1422|83221f"] = { "7471ae7ba2299ff5899d66086b834768b24a", false, nil, nil, { winding = true } },
  ["nodes|Rich Thorium Vein|1423|c129c8"] = { "bff9fb90eb128f9a4dad4656d32635dc6747", "leg 1-2: no walking path (unreachable); leg 2-3: a 833 yd walk for 140 yd straight (on the Classic map)" },
  ["nodes|Rich Thorium Vein|1428|be8f34"] = { "4c0b47591aab7cea038b099d6d999d385a14", false },
  ["nodes|Rich Thorium Vein|1447|48f798"] = { false, "leg 2-3: no walking path (unreachable)" },
  ["nodes|Rich Thorium Vein|1449|e8ace0"] = { "86a8008a377437d9be4faced574b16641b3b", false, nil, nil, { winding = true } },
  ["nodes|Rich Thorium Vein|1452|93a9cf"] = { "b1a629a20b12a24ca78e1cd48728ed7f3158", "leg 2-3: a 1762 yd walk for 468 yd straight" },
  ["nodes|Silver Vein|1411|a36232"] = { "99a09997a1649402c88e02c48b12c47a828d", false, 1413, "The Barrens", { area = "north" } },
  ["nodes|Silver Vein|1413|cbd00a"] = { false, false, nil, nil, { area = "west" } },
  ["nodes|Silver Vein|1417|a5adb5"] = { "ae9ce9ae5bf7b2aafdda951653f36c8bccd4", false, nil, nil, { winding = true } },
  ["nodes|Silver Vein|1421|ef0652"] = { "943b4f964bc29dbb709ca64193f72b", "leg 1-2: no walking path (unreachable)" },
  ["nodes|Silver Vein|1424|992fef"] = { "4839064fe8fdbcabd6fa5c0771645a716527", false, nil, nil, { winding = true } },
  ["nodes|Silver Vein|1434|0e3b75"] = { "82845e7d214c72f1585f3025564a356e1781", "leg 5-6: no walking path (unreachable)" },
  ["nodes|Silver Vein|1440|1445c7"] = { false, false, nil, nil, { winding = true } },
  ["nodes|Silver Vein|1441|512614"] = { false, false },
  ["nodes|Silver Vein|1443|9b3a90"] = { false, false },
  ["nodes|Silverleaf|1411|b19157"] = { "91a67f90156893b2b473f48773b7f7835c03", false },
  ["nodes|Silverleaf|1412|c69e13"] = { false, false, nil, nil, { area = "west" } },
  ["nodes|Silverleaf|1413|78edeb"] = { false, false },
  ["nodes|Silverleaf|1420|08f185"] = { false, false },
  ["nodes|Silverleaf|1421|13e101"] = { "80c3436fe45267f43564935473733793717d", false },
  ["nodes|Silverleaf|1426|4f11ba"] = { "53b91648375448b6626f550e8f991e72b92f", false },
  ["nodes|Silverleaf|1429|108afd"] = { "66e90a533912543ad8e03cdcaf5a0c9e7a14", false },
  ["nodes|Silverleaf|1432|06a795"] = { "452385452533497620533b4753b560608235", false },
  ["nodes|Silverleaf|1436|3f2f68"] = { "95723d814293618537649cc874362091a554", false },
  ["nodes|Silverleaf|1438|dc3a81"] = { "906bfb845bff75472273b452ad0862a18a20", false },
  ["nodes|Silverleaf|1439|fa0147"] = { false, false },
  ["nodes|Silverleaf|1456|71fc8b"] = { "56f4845ac55871467b7686a277a60978358d", false, 1412, "Mulgore", { area = "north" } },
  ["nodes|Small Thorium Vein|1423|0dfadc"] = { false, "leg 2-3: a 689 yd walk for 222 yd straight" },
  ["nodes|Small Thorium Vein|1428|c5371e"] = { "cf76d0a41441502b57a2c906debb1a", false },
  ["nodes|Small Thorium Vein|1448|06a8b8"] = { "9ff15496c360600b126048d4595845629774", "leg 4-5: a 875 yd walk for 205 yd straight" },
  ["nodes|Small Thorium Vein|1449|057570"] = { false, "leg 1-2: a 472 yd walk for 115 yd straight" },
  ["nodes|Small Thorium Vein|1451|fb7ed0"] = { false, false },
  ["nodes|Small Thorium Vein|1452|936c63"] = { false, false },
  ["nodes|Stranglekelp|1413|91083a"] = { false, "leg 3-4: no walking path (offmesh)" },
  ["nodes|Stranglekelp|1421|c1ec82"] = { false, false },
  ["nodes|Stranglekelp|1424|b841b6"] = { "845bda75cbbe652bde81cd09a5eee0937c30", false },
  ["nodes|Stranglekelp|1434|6a4d9f"] = { "47753743971e52bdc2429aed37d851354354", false },
  ["nodes|Stranglekelp|1436|275405"] = { false, false },
  ["nodes|Stranglekelp|1437|594329"] = { false, false },
  ["nodes|Stranglekelp|1439|232006"] = { false, false },
  ["nodes|Stranglekelp|1440|0a56b1"] = { false, false },
  ["nodes|Sungrass|1422|722497"] = { false, false },
  ["nodes|Sungrass|1423|4dc3dc"] = { false, "leg 4-5: no walking path (unreachable)" },
  ["nodes|Sungrass|1425|e2a7f6"] = { "a41820b2a82dac493b74f8e184574b91e828", false },
  ["nodes|Sungrass|1444|d98743"] = { "9339f7b3b72bb4f65e93f80c92a9068bcafd", false },
  ["nodes|Sungrass|1447|67c343"] = { "3339f32b8b22283cdc533d3bafde7663db2e", false },
  ["nodes|Sungrass|1449|df45de"] = { false, false },
  ["nodes|Tin Vein|1411|a36232"] = { "99a09997a1649402c88e02c48b12c47a828d", false, 1413, "The Barrens", { area = "north" } },
  ["nodes|Tin Vein|1413|9da461"] = { "84d90682081072622161425674365677cd9d", false, nil, nil, { area = "north-west" } },
  ["nodes|Tin Vein|1421|ef0652"] = { "943b4f964bc29dbb709ca64193f72b", "leg 1-2: no walking path (unreachable)" },
  ["nodes|Tin Vein|1424|0e07f0"] = { "4839065028b634c42955c360b22639", false },
  ["nodes|Tin Vein|1432|bb87a7"] = { "b43a39c28b0abefa66bde425c3d287afd323", "leg 1-2: a 549 yd walk for 181 yd straight" },
  ["nodes|Tin Vein|1433|2cb9b4"] = { "47b1f250e16435425e3393c2", "leg 1-2: no walking path (unreachable); leg 2-3: a 1654 yd walk for 250 yd straight (on the Classic map)" },
  ["nodes|Tin Vein|1437|d7483a"] = { "80c9ef764a0881c94f8c0957b1a547a1cc24", "leg 3-4: no walking path (unreachable)" },
  ["nodes|Tin Vein|1440|36d166"] = { "67f62044555c66e543cb89f7d8cc0cd1accc", false, nil, nil, { winding = true } },
  ["nodes|Tin Vein|1442|4a3780"] = { "ba59cebbee289c2ebb554252820568820620", false, nil, nil, { winding = true } },
  ["nodes|Truesilver Deposit|1413|a0bc26"] = { false, "2 stops (fewer than 3); stop 2 is in zone 1443, not next to this one; leg 1-2 runs through zone 1456, not next to this one; leg 2-1 runs through zone 1443, not next to this one" },
  ["nodes|Truesilver Deposit|1425|c61056"] = { false, "leg 4-5: no walking path (unreachable)" },
  ["nodes|Truesilver Deposit|1428|a2c98d"] = { "cf1722c5171ad01676b1030446ab3b", "leg 1-2: a 432 yd walk for 115 yd straight" },
  ["nodes|Truesilver Deposit|1446|e6ccba"] = { false, false },
  ["nodes|Truesilver Deposit|1447|915659"] = { false, "leg 2-3: no walking path (unreachable)" },
  ["nodes|Truesilver Deposit|1448|4ed66e"] = { false, "leg 1-2: no walking path (unreachable)" },
  ["nodes|Truesilver Deposit|1452|79e200"] = { false, "leg 4-5: a 1635 yd walk for 481 yd straight" },
  ["nodes|Wild Steelbloom|1413|b21d9c"] = { "6e9c10676cb85aadff7badfb7d7a5e73baf5", false, nil, nil, { winding = true } },
  ["nodes|Wild Steelbloom|1417|09537a"] = { false, false },
  ["nodes|Wild Steelbloom|1424|68be23"] = { false, "leg 6-1: no walking path (unreachable)" },
  ["nodes|Wild Steelbloom|1434|3bffae"] = { "45e9fb56ca1070671e81844946e15843d28b", false },
  ["nodes|Wild Steelbloom|1437|b9e0c9"] = { false, "leg 3-4: a 1111 yd walk for 136 yd straight" },
  ["nodes|Wild Steelbloom|1441|7ed731"] = { "22d60433355c5954bc5c651281076047271e", false, nil, nil, { winding = true } },
  ["nodes|Wild Steelbloom|1442|23b0fb"] = { "624368916851cede07c14eedbdae20421b12", false, nil, nil, { winding = true } },
  ["nodes|Wintersbite|1416|05c8ad"] = { "5588515607a17a16e1828683693a24610957", false },
  ["skin|1-10|1426|d9b855"] = { "72674f65a75c6459e771a92a74ba2892f91e", false },
  ["skin|1-10|1429|08454c"] = { false, false },
  ["skin|1-10|1433|b224bf"] = { false, "level 1-10 in a 15-25 zone" },
  ["skin|1-10|1438|8d7091"] = { false, false },
  ["skin|1-10|1439|de1e37"] = { "71a6836727606d9bfb73381881861075c435", false },
  ["skin|1-10|1450|7400b6"] = { "a41afdaf9855a437ae65671e56c92f", "level 1-10 in a 55-60 zone" },
  ["skin|11-15|1432|1fb57f"] = { "57852f60c56482828fa2073fa2c94f466624", false },
  ["skin|11-15|1436|f5e3b6"] = { "64944964954353761c92f6e996024e82d375", false },
  ["skin|11-15|1439|cf9f6f"] = { "72f44573753f6f1af565ab01649a3565e631", false },
  ["skin|16-20|1431|4f4b66"] = { "53b41470231263d32f58537937d441462445", false },
  ["skin|16-20|1432|45f51e"] = { false, false },
  ["skin|16-20|1433|ed7214"] = { "54bb7a578a28462c53839c34", false },
  ["skin|16-20|1439|800bcd"] = { "641d09629e8a6f5d0e80053f81c46a53ba28", false },
  ["skin|16-20|1440|1c2da9"] = { "37556c34761c48345a45a29735819e375497", false },
  ["skin|16-20|1442|87e41e"] = { false, false },
  ["skin|21-25|1416|172870"] = { "a2e133b011868e042b89c4c88cf2598fd162", "duplicate of skin|21-25|1424|d95bcb (same item and zone, middles 575 yd apart, 254 yd a stop against 216); no direction word tells them apart", 1424, "Hillsbrad Foothills" },
  ["skin|21-25|1424|d95bcb"] = { false, false },
  ["skin|21-25|1431|83642f"] = { false, false },
  ["skin|21-25|1437|932a8e"] = { "46e73735883937d922a418208f145a62d452", false },
  ["skin|21-25|1440|b33806"] = { "722a0c64da08649b0591ec03922b1e824849", false },
  ["skin|21-25|1442|6f1bb8"] = { false, false },
  ["skin|26-30|1424|788c7b"] = { false, false },
  ["skin|26-30|1431|32fcc5"] = { "a1cbefa4dae5a1c8399ff72b9fb662ad4b26", false },
  ["skin|26-30|1437|27267c"] = { "af952fb0e49b60c3685747545647f3b01618", false, nil, nil, { winding = true } },
  ["skin|26-30|1440|b5d0b9"] = { "91655c91e65ebef8f1aeda3dae5b0182462d", false },
  ["skin|26-30|1441|c72776"] = { false, false, nil, nil, { winding = true } },
  ["skin|26-30|1442|6e161b"] = { "533b9d560b2a472a4d5c2a6a5f3bc2", false },
  ["skin|31-35|1416|a1967b"] = { false, false, nil, nil, { area = "west" } },
  ["skin|31-35|1417|b526ca"] = { "64d63da0c70e63daed629a5165e814354631", false },
  ["skin|31-35|1424|2c37b9"] = { "671e7d67fb17595b20559d315dce16663f34", false, 1416, "Alterac Mountains", { area = "south" } },
  ["skin|31-35|1434|d35e73"] = { "64526654b25e43928b54b17563d18173b256", false },
  ["skin|31-35|1441|658b8e"] = { "d1a8e5beb92fb5bc03c39e07cc8dffcf1af1", false },
  ["skin|31-35|1443|3e4a1c"] = { false, false },
  ["skin|36-40|1417|125e6c"] = { false, false },
  ["skin|36-40|1418|91ac1f"] = { false, false },
  ["skin|36-40|1434|14f577"] = { "63d63d6315686624566523507df37d74b46a", false },
  ["skin|36-40|1435|c89df6"] = { "63563955454743d64122995c53385584d666", false },
  ["skin|36-40|1443|e39c30"] = { "9167896fe8186f191e81c94791ebff9e7bef", false },
  ["skin|36-40|1445|912b4e"] = { "64172f63d8246499267269e7722820649441", false },
  ["skin|41-45|1418|50e8bb"] = { "d1e537da1493beba453479efb3f547c1855c", "leg 5-6: no walking path (unreachable)" },
  ["skin|41-45|1434|3a4653"] = { false, "leg 3-4: a 1437 yd walk for 263 yd straight" },
  ["skin|41-45|1435|c2f9d8"] = { "c28b01e18a28de7754cc03799f569d", false },
  ["skin|41-45|1444|9c8fb4"] = { false, false },
  ["skin|41-45|1445|0683f8"] = { "62daf9662be3737c07733cf581cbeb722af1", false },
  ["skin|41-45|1446|dfb1d0"] = { "81862d8fd54781c55c74345a726550733645", false },
  ["skin|46-50|1425|fc16c7"] = { false, false },
  ["skin|46-50|1444|5aa52e"] = { false, false },
  ["skin|46-50|1446|71778f"] = { "828ed8912ee471a82055490e564a0855cb01", false, nil, nil, { winding = true } },
  ["skin|46-50|1447|e7be15"] = { false, false },
  ["skin|46-50|1448|a2ecea"] = { false, false },
  ["skin|46-50|1449|208562"] = { "9fbbef9ebcd8add9efb0a839a51a039f7aed", false },
  ["skin|51-55|1419|075ff3"] = { false, false },
  ["skin|51-55|1423|2fc197"] = { "45eb1233bad028bcaf33bcc4912cfdb3bd09", "leg 4-5: a 5761 yd walk for 1571 yd straight" },
  ["skin|51-55|1447|cb0654"] = { false, false },
  ["skin|51-55|1448|872a98"] = { "ed432bfc21a2e071608412359013688d942d", false },
  ["skin|51-55|1449|591333"] = { "add27ba492978359f7835b05a31810b0a839", false },
  ["skin|51-55|1451|424018"] = { "a2444593b35859135055045e943441b1a568", false },
  ["skin|56-60|1422|fcecff"] = { "a03828ab4774a4176890683d9269339069eb", false },
  ["skin|56-60|1423|937845"] = { "8356569fb54bafda1890192f8149f353765e", "leg 5-6: no walking path (unreachable)" },
  ["skin|56-60|1428|dc54fe"] = { "4729164359d23b697c3c2b125378dd", false },
  ["skin|56-60|1451|ff3106"] = { false, false },
  ["skin|56-60|1452|3cc600"] = { "b2666a91a81482026a81c17d916262937370", false },
}
-- END GENERATED ROUTE VERDICTS

return DC
