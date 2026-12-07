-- Farm Finder: the ONE item-centric table behind the item-first Farm window.
-- Every pane of the window (Window.lua) and the minimap list of recent targets is made from it.
--
--   key -> { key, id (the item's number, nil for a string key), name, cat, group, quality, forever, sub, header, info, how,
--            vendorBuyable, crafted, side, sources = { source, ... } }
--   source = { type = "node" | "skin" | "mob" | "boss" | "vendor" | "fishing" | "drop" | "chest" | "dungeon" | "auction" | "writ",
--              zone, map, route (points 0..1), routeID, routeTrusted, minLevel, maxLevel, units, count, chance, skill = { prof, rank },
--              title, sub, notes, confidence = "confirmed" | "reported" | "unconfirmed", reports (1: "one report"),
--              origin = "ours" | "public", old (old Classic data), ffKey (Core.lua's row key, for a farm guide) }
--
-- Built once, the first time anything asks (FI.Build), from data already in the repo:
--   Skinning   the level bands (Skinning.lua `nodes`): Ruined Leather Scraps, Light, Medium, Heavy, Thick and Rugged Leather, each zone with its
--              beasts, the band's levels, the skill and the zone's route
--   Mining, Herbalism   every node's zones (spawn count, zone levels, skill, route); a row the farm data check doubts is left out, as on the
--              old Farm page (Core.lua FF.DataIndex)
--   cloth and other drops   the mob camps of World.lua `farm` / `farmH` (the check's hides and strips apply)
--   fish       the fish of World.lua (FISH below: our data has no fishing catch table, so a fish's row says which waters are not known)
--   vendors    World.lua's vendor price; crafted items from every profession's recipes (`makes`), for search only
--   WoW Forever   ItemsForever.lua, hand-written from the README fact table; added on WoW Forever only
-- Old Classic data keeps its label "old Classic data, may differ here", no time and no gold an hour (U2).
--
-- No confident wrong routes: `routeID` names a route of our own data (spawn points we hold); `routeTrusted` is true only when that route AND
-- the row's link to the item are confirmed. A row with no route of ours has routeID = nil and the Farm page says why no farm guide can be made
-- for it (Planner.lua PL.Why). A row whose route is
-- ours but whose link to the item is a public report (Pyrite from Copper Veins) keeps the vein's route with routeTrusted = false, and says so.
--
-- Counts: bags live (C_Item.GetItemCount, else GetItemCount, through Compat.Readable); the bank as of the last bank visit (cached per
-- character on BANKFRAME_OPENED and while the bank is open). Every Forever-only call is looked up and pcall'd: Classic never errors.
-- Saved data, NEW keys only (nothing renamed or reshaped; farmLog, farmGoals, farmShare, gatherLog and farmSession are not touched here):
--   PanoplySuiteCharDB.farmBank       = { t, n = { [key] = count } }       the bank as of the last visit
--   PanoplySuiteCharDB.farmRecent     = { { key, name, route, routeID, count, got, t }, ... }   the last 5 farm targets, newest first
--   PanoplySuiteCharDB.farmBarRoute   = { key, name, label, map, points, routeID, matchName, recent }   the bar's target and route
--   PanoplySuiteDB.farmRouteFlags     = { [routeID] = time }                routes the player flagged
--   PanoplySuiteDB.farmItemIDs        = { [key] = itemID }                  a string-keyed item's real ID, learned from the first one looted
--   PanoplySuiteDB.farmWindow         = { canFarm, hideVendor, cat }        the window's two filters and its category
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local FI = {}
FF.Items = FI

local floor, max, min, sort = math.floor, math.max, math.min, table.sort

FI.CATS = {
  { key = "herbs", label = "Herbs", icon = "Interface\\Icons\\INV_Misc_Flower_02" },
  { key = "ore", label = "Ore & stone", icon = "Interface\\Icons\\INV_Ore_Copper_01" },
  { key = "leather", label = "Leather & hides", item = 2318, icon = "Interface\\Icons\\INV_Misc_Note_01" },
  { key = "fish", label = "Fish", icon = "Interface\\Icons\\INV_Misc_Fish_02" },
  { key = "cloth", label = "Cloth", item = 2589, icon = "Interface\\Icons\\INV_Misc_Note_02" },
  { key = "scarce", label = "Scarce materials", forever = true, tag = true, icon = "Interface\\Icons\\INV_Misc_Gem_Emerald_02" },
  { key = "writs", label = "Writs & crates", forever = true, tag = true, icon = "Interface\\Icons\\INV_Letter_15" },
  { key = "blueprints", label = "Blueprints", forever = true, tag = true, icon = "Interface\\Icons\\INV_Scroll_03" },
  { key = "gold", label = "Raw gold", noItems = true, icon = "Interface\\Icons\\INV_Misc_Coin_01" },
  -- the routes of a gathering profession ranked by gold an hour (Ranking.lua)
  { key = "routes", label = "Best routes", noItems = true, routes = true, icon = "Interface\\Icons\\INV_Misc_Map_01" },
  { key = "rep", label = "Reputation", forever = true, icon = "Interface\\Icons\\INV_Misc_Note_01" },   -- (no tag; Forever-only content)
}
FI.CAT = {}
for _, c in ipairs(FI.CATS) do FI.CAT[c.key] = c end
-- every other item of our data (a mob drop such as Large Fang, a vendor or crafted item): found by search, never a list of its own
FI.CAT.other = { key = "other", label = "Other items", hidden = true }

-- the fish of our World.lua (raw fish only), by number; one not in the data is skipped at build
FI.FISH = { 6291, 6303, 6289, 6308, 6317, 6361, 6362, 4603, 8365, 6522, 13754, 13755, 13756, 13758, 13759, 13760, 13888, 13889, 13893, 21071, 21153 }
-- the cloth of our World.lua that mob camps drop
FI.CLOTH = { 2589, 2592, 4306, 4338, 14047 }
-- every cloth the guides' cloth loops are for: the list above and Felcloth (in "Other items", not the Cloth list). An old camp of ours
-- beside a guide's loop is not listed for any of them on WoW Forever.
FI.CLOTH_LOOPS = { [2589] = true, [2592] = true, [4306] = true, [4338] = true, [14047] = true, [14256] = true }

FI.TYPE_WORDS = { node = "NODE", vein = "VEIN", herb = "HERB", skin = "SKIN", mob = "MOB", boss = "BOSS", vendor = "VENDOR", fishing = "FISH",
  drop = "WORLD DROP", chest = "CHEST", dungeon = "DUNGEON", auction = "AUCTION", writ = "WRIT" }
-- the order of kinds in "Where to get it": gathering spots first, then camps, then drops and bosses, then buying
FI.TYPE_RANK = { skin = 1, node = 1, fishing = 1, chest = 2, mob = 3, drop = 4, writ = 4, dungeon = 5, boss = 5, vendor = 6, auction = 7 }
FI.GATHER = { skin = true, node = true, fishing = true, chest = true, mob = true }   -- a raw material you can farm yourself
FI.OLD = FF.OLD_NOTE
FI.WORDS = {
  oneReport = "one report", reported = "reported", unconfirmed = "unconfirmed", public = "public reports",
  noFishWaters = "Which waters it bites in isn't in our data",
}
FI.KIND_FOR = { skin = "camp", mob = "camp", node = "nodes", fishing = "fishing", boss = "dungeon", dungeon = "dungeon", drop = "camp",
  chest = "object", vendor = "vendor", auction = "auction", writ = "other" }
FI.RECENT_MAX = 5
FI.SHOWN = 6   -- sources shown before "Show all"

local function forever() return C.IsForever() end
local function wall() return (_G.time and _G.time()) or os.time() end
local function playerLevel() return (Panoply.State and Panoply.State.level) or (_G.UnitLevel and C.Readable(UnitLevel("player"))) or 1 end
local function skillOf(prof)
  local PR = Panoply.Professions
  local ok, v = pcall(function() return PR and PR.CurrentSkill and PR:CurrentSkill(prof) or nil end)
  return ok and tonumber(v) or nil
end
FI.Skill = skillOf
local function faction()
  local f = _G.UnitFactionGroup
  if not f then return nil end
  local ok, v = pcall(f, "player")
  v = ok and C.Readable(v) or nil
  return (v == "Alliance" or v == "Horde") and v or nil
end
FI.Faction = faction

-------------------------------------------------------------------------------
-- Building the table
-------------------------------------------------------------------------------
local db

local function entry(key, name, cat)
  local e = db.items[key]
  if not e then
    e = { key = key, id = type(key) == "number" and key or nil, name = name, cat = cat, sources = {} }
    db.items[key] = e
  end
  if cat and not e.cat then e.cat = cat end
  if name and not e.name then e.name = name end
  return e
end

local function addSource(e, s)
  s.confidence = s.confidence or "confirmed"
  s.origin = s.origin or "ours"
  e.sources[#e.sources + 1] = s
  return s
end

local function routeOf(points)
  if type(points) ~= "table" or #points < 2 then return nil end
  return points
end

-- The route check (DataCheck.lua DC.ROUTES, tools/check_farm_routes.lua; "Any route that still fails is HIDDEN in game,
-- with the reason logged, never shown broken"). A route of our data is shown only as the check left it (merged, re-ordered); one the
-- check hides, or one it never checked as the data is now, is not offered at all: its row is left out of Where to get it, so Farm this,
-- the guide and the world map's farm loop never get it. The reason is kept in FI.hiddenRoutes (key -> why) and logged once (Panoply:Debug).
-- -> the route to show, or false and why (the row is left out); nil when the data has no route (the row stays, as before)
-- A route the check MOVED (every stop inside one other zone: DC.ROUTES' new map and zone name) is shown in that zone: its row's map and
-- zone are the new ones (FI.movedRoutes, key -> { map, zone }; movedPlace), its stops are on the new zone's map. Moved onto the other
-- side's home, it is left out as any route there is.
-- (v3) the check's notes on a shown route (DC.ROUTES v[5], FI.routeNotes, key -> { area, winding }): area, a direction word that tells
-- two routes of one item in one zone apart ("north"), goes after the zone's name ("The Barrens (north)"); winding (a leg walks 2x to
-- 3x its straight line) sets the row's winding, the "Winding path" chip (Window.lua Win:Chips)
FI.hiddenRoutes = {}
FI.movedRoutes = {}
FI.routeNotes = {}
local loggedHidden = {}
local function checkedRoute(where, whose, map, points, rid)
  if not routeOf(points) then return nil end
  local DC = FF.DataCheck
  local pts, why, mv, notes
  if DC and DC.RouteVerdict then pts, why, mv, notes = DC.RouteVerdict(where, whose, map, points)
  else why = "the route check is not loaded" end
  if pts and mv and FF.OtherSidesHome and FF.OtherSidesHome(mv.map) then
    pts, why = nil, ("moved to %s, the other side's home"):format(tostring(mv.zone))
  end
  if pts and mv then FI.movedRoutes[rid or (tostring(where) .. ":" .. tostring(whose) .. ":" .. tostring(map))] = mv end
  if pts and notes then FI.routeNotes[rid or (tostring(where) .. ":" .. tostring(whose) .. ":" .. tostring(map))] = notes end
  if pts then return pts end
  local k = rid or (tostring(where) .. ":" .. tostring(whose) .. ":" .. tostring(map))
  FI.hiddenRoutes[k] = why
  if not loggedHidden[k] then
    loggedHidden[k] = true
    if Panoply.Debug then pcall(Panoply.Debug, Panoply, "Farm route hidden (" .. k .. "): " .. tostring(why)) end
  end
  return false, why
end
FI.CheckedRoute = checkedRoute
-- a row's map and zone: the route check's new ones when it moved the row's route (key: the rid given to checkedRoute); the zone with
-- the check's direction word when it has one; and whether the route is a winding one
local function movedPlace(rid, map, zone)
  local mv = rid and FI.movedRoutes[rid]
  local notes = rid and FI.routeNotes[rid]
  if mv then map, zone = mv.map, mv.zone or zone end
  if notes and notes.area and zone then zone = ("%s (%s)"):format(zone, notes.area) end
  return map, zone, (notes and notes.winding) and true or nil
end
FI.MovedPlace = movedPlace
-- is a route key hidden by the route check (the bar's saved route after a /reload, Planner.lua PL.Path)
function FI.RouteHidden(rid)
  if rid == nil then return false end
  if not FI.db and FI.Build then pcall(FI.Build) end   -- (the table is filled as the item table is built)
  return FI.hiddenRoutes[rid] ~= nil
end

local function zonesOf(z1, z2)
  local out = {}
  for _, z in ipairs(z1 or {}) do out[#out + 1] = z end
  for _, z in ipairs(z2 or {}) do out[#out + 1] = z end
  return out
end

local function otherSide(map) return FF.OtherSidesHome and FF.OtherSidesHome(map) or false end

-- the Skinning bands: each zone of each band is a row for every leather the band gives
local function buildSkinning(PD)
  local prof = PD.Skinning
  for _, b in ipairs(prof and prof.nodes or {}) do
    for i, id in ipairs(b.oreIds or {}) do
      local e = entry(id, (b.ore or {})[i], "leather")
      for zi, z in ipairs(zonesOf(b.zones, b.hzones)) do
        local rid = "skin:" .. tostring(b.minLevel) .. "-" .. tostring(b.maxLevel) .. ":" .. tostring(z.map)
        local route = not otherSide(z.map) and checkedRoute("skin", tostring(b.minLevel) .. "-" .. tostring(b.maxLevel), z.map, z.route, rid)
        if not otherSide(z.map) and route ~= false then   -- (false: the route check hides this area's loop)
          local mmap, mzone, mwind = movedPlace(route and rid, z.map, z.name)
          addSource(e, { type = "skin", zone = mzone, map = mmap, winding = mwind, minLevel = b.minLevel, maxLevel = b.maxLevel, units = z.units, count = z.count,
            skill = { "Skinning", b.learn or 1 }, route = route, routeID = route and rid or nil,
            routeTrusted = route ~= nil, old = true, primary = i == 1, order = zi, band = b.name })
        end
      end
    end
  end
end

-- Mining and Herbalism nodes: a row per zone, for every item the node gives (a quest-only item the check strips is no by-product)
local function buildNodes(PD)
  local idx = FF.DataIndex and FF.DataIndex() or {}
  for _, prof in ipairs({ "Mining", "Herbalism" }) do
    local cat = prof == "Mining" and "ore" or "herbs"
    for _, n in ipairs(PD[prof] and PD[prof].nodes or {}) do
      local whole = idx["nodes|" .. tostring(n.name) .. "|"]
      db.nodes[n.name] = { prof = prof, node = n }
      for i, id in ipairs(n.oreIds or {}) do
        if not (whole and whole.noItem and whole.noItem[id]) then
          local e = entry(id, (n.ore or {})[i], cat)
          for zi, z in ipairs(zonesOf(n.zones, n.hzones)) do
            local ze = idx["nodes|" .. tostring(n.name) .. "|" .. tostring(z.map)]
            local key = "nodes:" .. n.name .. ":" .. tostring(z.map)
            local route = not (ze and ze.hide) and not otherSide(z.map) and checkedRoute("nodes", n.name, z.map, z.route, key)
            if not (ze and ze.hide) and not otherSide(z.map) and route ~= false then   -- (false: the route check hides it)
              local mmap, mzone, mwind = movedPlace(route and key, z.map, z.name)
              addSource(e, { type = "node", kind = prof == "Mining" and "vein" or "herb", node = n.name, prof = prof, zone = mzone, map = mmap,
                winding = mwind,
                minLevel = z.minLevel, maxLevel = z.maxLevel, count = z.count, skill = { prof, n.learn or 0 }, route = route,
                routeID = route and key or nil, routeTrusted = route ~= nil, ffKey = key, old = true, primary = i == 1, order = zi })
            end
          end
        end
      end
    end
  end
end

-- one mob camp of World.lua as a row (the check's doubts apply, as on the old page)
local function campSource(id, f, idx, DC, order)
  local e = idx["world|" .. tostring(id) .. "|" .. tostring(f.map)]
  if e and e.hide then return nil end
  if otherSide(f.map) then return nil end
  local units, elite = {}, f.elite == true or (e and e.elite) or false
  for _, u in ipairs(f.units or {}) do
    if not (e and e.strip and e.strip[u]) then units[#units + 1] = u end
    if DC and DC.ELITE_UNITS and DC.ELITE_UNITS[u] then elite = true end
  end
  if #units == 0 then return nil end
  local key = "pdcamp:" .. tostring(f.area or f.map) .. ":" .. tostring(f.name)
  local route = checkedRoute("camp", id, f.map, f.route, key .. ":" .. tostring(id))
  if route == false then return nil end   -- (the route check hides this camp's places)
  local mmap, mzone, mwind = movedPlace(route and (key .. ":" .. tostring(id)), f.map, f.name)
  -- (an elite whose patrol crosses the camp, such as Rexxar in Desolace: said under the map, as on a guide's route)
  local roam = route and FF.Public and FF.Public.CampRoam(key .. ":" .. tostring(id)) or nil
  return { type = "mob", zone = mzone, map = mmap, winding = mwind, minLevel = f.minLevel, maxLevel = f.maxLevel, units = units, chance = tonumber(f.perKill),
    elite = elite or nil, highRate = e and e.highRate or nil, route = route, routeID = route and key or nil, routeTrusted = route ~= nil,
    ffKey = key, old = true, order = order, roam = roam }   -- order: the data's own camp order (its score: drop rate and how many mobs stand there)
end

local function buildWorld(PD)
  local W = PD.World and PD.World() or { items = {} }
  local idx = FF.DataIndex and FF.DataIndex() or {}
  local DC = FF.DataCheck
  local cloth, fish = {}, {}
  for _, id in ipairs(FI.CLOTH) do cloth[id] = true end
  for _, id in ipairs(FI.FISH) do fish[id] = true end
  for id, it in pairs(W.items or {}) do
    if type(it) == "table" and type(id) == "number" then
      local cat = (cloth[id] and "cloth") or (fish[id] and "fish") or (db.items[id] and db.items[id].cat) or nil
      local camps = {}
      for _, f in ipairs(it.farm or {}) do camps[#camps + 1] = f end
      for _, f in ipairs(it.farmH or {}) do camps[#camps + 1] = f end
      local e
      if cat or #camps > 0 then e = entry(id, it.name, cat) end
      if e then
        for ci, f in ipairs(camps) do
          local s = campSource(id, f, idx, DC, ci)
          if s then addSource(e, s) end
        end
        if fish[id] then
          addSource(e, { type = "fishing", title = "Fish it from open water", sub = FI.WORDS.noFishWaters, skill = { "Fishing", 1 }, old = true })
        end
      end
      local p, src
      if PD.ItemPrice then p, src = PD.ItemPrice(id) end
      if p and src == "vendor" then
        e = e or entry(id, it.name, nil)
        e.vendorBuyable = true
        addSource(e, { type = "vendor", title = "A vendor", vendorCopper = p, sub = "Our data has the price, not where the vendor stands", old = true })
      end
      db.names[#db.names + 1] = { id = id, name = it.name }
    end
  end
end

-- crafted items: what any recipe makes (search only: "Crafted, not farmed")
local function buildCrafted(PD)
  for _, prof in ipairs(PD.ORDER or {}) do
    local p = PD[prof]
    for _, list in ipairs({ p and p.recipes or {}, p and p.smelting or {} }) do
      for _, r in ipairs(list) do if type(r) == "table" and tonumber(r.makes) then db.crafted[r.makes] = true end end
    end
  end
end

-- WoW Forever rows (ItemsForever.lua)
local function nodeRowsFor(e, nodeName, conf, reports)
  local n = db.nodes[nodeName]
  if not n then return end
  for zi, z in ipairs(zonesOf(n.node.zones, n.node.hzones)) do
    local key = "nodes:" .. nodeName .. ":" .. tostring(z.map)
    local route = not otherSide(z.map) and checkedRoute("nodes", nodeName, z.map, z.route, key)
    if not otherSide(z.map) and route ~= false then
      local mmap, mzone, mwind = movedPlace(route and key, z.map, z.name)
      addSource(e, { type = "node", kind = n.prof == "Mining" and "vein" or "herb", node = nodeName, prof = n.prof, zone = mzone, map = mmap,
        winding = mwind,
        minLevel = z.minLevel, maxLevel = z.maxLevel, count = z.count, skill = { n.prof, n.node.learn or 0 }, route = route,
        routeID = route and key or nil, routeTrusted = false, ffKey = key, confidence = conf, reports = reports, origin = "public",
        viaOurs = true, order = zi })
    end
  end
end

local function buildForever(PD)
  local FV = FF.ItemsForever
  if not FV then return end
  local verb = { Mining = "mine", Herbalism = "gather", Skinning = "skin" }
  local what = { Mining = "veins", Herbalism = "herbs", Skinning = "beasts" }
  for _, m in ipairs(FV.SCARCE) do
    local e = entry(m.key, m.name, "scarce")
    e.forever, e.quality, e.prof, e.tier = true, 2, m.prof, m.tier
    e.sub = ("%s · tier %d"):format(m.prof, m.tier)
    e.header = ("Scarce material · %s tier %d · new in Forever, not in our data yet"):format(m.prof, m.tier)
    e.alsoIn = m.prof == "Mining" and "ore" or (m.prof == "Herbalism" and "herbs" or "leather")
    local tierWords = m.tier == 1 and ("low-level " .. what[m.prof]) or ("higher-level " .. what[m.prof])
    e.info = { head = "Not a node of its own.", text = (m.info or ("It turns up now and then while you %s %s; sources disagree on which ones."):format(verb[m.prof], tierWords))
      .. (" The chance per %s isn't known yet, so we show no per-hour number until you've farmed it."):format(m.prof == "Skinning" and "beast" or (m.prof == "Mining" and "vein" or "herb")) }
    e.listNote = m.prof == "Skinning" and "Bonus find while skinning · public reports" or (m.prof == "Mining" and "Bonus find while mining · public reports" or "Bonus find while gathering herbs · public reports")
    e.whereNote = m.tier == 1 and (what[m.prof] .. ": our data · " .. m.name .. " link: public reports") or nil
    if m.nodes then
      for _, nd in ipairs(m.nodes) do nodeRowsFor(e, nd[1], nd[2], nd[3]) end
    elseif m.tier == 1 then
      if m.prof == "Skinning" then
        for _, b in ipairs(PD.Skinning and PD.Skinning.nodes or {}) do
          if (b.learn or 1) <= FV.TIER1_SKILL then
            for zi, z in ipairs(zonesOf(b.zones, b.hzones)) do
              local rid = "skin:" .. tostring(b.minLevel) .. "-" .. tostring(b.maxLevel) .. ":" .. tostring(z.map)
              local route = zi <= 3 and not otherSide(z.map) and checkedRoute("skin", tostring(b.minLevel) .. "-" .. tostring(b.maxLevel), z.map, z.route, rid)
              if zi <= 3 and not otherSide(z.map) and route ~= false then
                local mmap, mzone, mwind = movedPlace(route and rid, z.map, z.name)
                addSource(e, { type = "skin", zone = mzone, map = mmap, winding = mwind, minLevel = b.minLevel, maxLevel = b.maxLevel, units = z.units, count = z.count,
                  skill = { "Skinning", b.learn or 1 }, route = route, routeID = route and rid or nil,
                  routeTrusted = false, confidence = "reported", origin = "public", viaOurs = true, order = zi })
              end
            end
          end
        end
      else
        local list = {}
        for name, n in pairs(db.nodes) do if n.prof == m.prof and (n.node.learn or 0) <= FV.TIER1_SKILL then list[#list + 1] = name end end
        sort(list)
        for _, name in ipairs(list) do nodeRowsFor(e, name, "reported", nil) end
      end
    else
      addSource(e, { type = m.prof == "Skinning" and "skin" or "node", kind = m.prof == "Mining" and "vein" or (m.prof == "Herbalism" and "herb" or nil),
        title = "Higher-level " .. what[m.prof], sub = "Which ones isn't known yet", skill = { m.prof, 1 }, confidence = "unconfirmed", origin = "public" })
    end
    local v = FV.VENDOR[m.key]
    if v then
      e.vendorBuyable = true
      addSource(e, { type = "vendor", title = FV.GRAPHED.name .. " · " .. FV.GRAPHED.where, sub = v.words, zone = FV.GRAPHED.zone, vendorCopper = v.copper,
        caps = true, confidence = v.confidence, origin = "public", graphed = true })
    end
  end
  for id, v in pairs(FV.VENDOR) do
    if type(id) == "number" then
      local e = db.items[id] or entry(id, nil, nil)
      e.vendorBuyable = true
      e.graphed = v
      addSource(e, { type = "vendor", title = FV.GRAPHED.name .. " · " .. FV.GRAPHED.where, sub = v.words, zone = FV.GRAPHED.zone, vendorCopper = v.copper,
        confidence = v.confidence, origin = "public", graphed = true, forever = true })
    end
  end
  for wi, w in ipairs(FV.WRITS) do
    local e = entry(w.key, w.name, "writs")
    e.forever, e.quality, e.group, e.sub, e.header, e.how, e.standIn, e.tracks = true, w.quality, w.group, w.sub, w.header, w.how, w.standIn, w.tracks
    e.fv = wi   -- the README's order in the list
    for _, s in ipairs(w.sources) do
      local copy = {}
      for k, x in pairs(s) do copy[k] = x end
      copy.origin = "public"
      addSource(e, copy)
    end
  end
  for bi, b in ipairs(FV.BLUEPRINTS) do
    local e = entry(b.key, b.name, "blueprints")
    e.forever, e.quality, e.sub, e.header, e.needSkill, e.fv = true, b.quality, b.sub, b.header, b.skill, bi
    for _, s in ipairs(b.sources) do
      local copy = {}
      for k, x in pairs(s) do copy[k] = x end
      copy.origin = "public"
      addSource(e, copy)
    end
  end
  for _, r in ipairs(FV.REPS) do
    local e = entry(r.key, r.name, "rep")
    e.forever, e.side, e.sub, e.header, e.how, e.rep = true, r.side, r.sub, r.sub, FV.REP_HOW, true
    for _, s in ipairs(FV.REP_SOURCES) do
      local copy = {}
      for k, x in pairs(s) do copy[k] = x end
      copy.origin = "public"
      addSource(e, copy)
    end
  end
end

-- the words of an item under its name (list) and in the detail's header
local function range(sources, t, onlyPrimary)
  local lo, hi
  for _, s in ipairs(sources) do
    if s.type == t and s.minLevel and (not onlyPrimary or s.primary) then
      lo = math.min(lo or s.minLevel, s.minLevel)
      hi = math.max(hi or (s.maxLevel or s.minLevel), s.maxLevel or s.minLevel)
    end
  end
  return lo, hi
end
local function minSkill(sources, t, onlyPrimary)
  local m, prof
  for _, s in ipairs(sources) do
    if s.type == t and s.skill and (not onlyPrimary or s.primary) then
      if not m or (s.skill[2] or 0) < m then m, prof = s.skill[2] or 0, s.skill[1] end
    end
  end
  return m, prof
end
local function span(lo, hi) if not lo then return nil end if hi and hi ~= lo then return lo .. "–" .. hi end return tostring(lo) end
FI.Span = span

local function describe(e)
  if e.forever then return end
  local S = e.sources
  local old = " · " .. FI.OLD
  -- (a herb, ore, cloth or drop with a guide made for this game: its routes are not old Classic data, so the line does not say so)
  for _, s in ipairs(S) do
    if (s.type == "node" or s.type == "mob") and (s.routeKind == "route" or s.routeKind == "area") and not s.otherGame then old = "" break end
  end
  if e.cat == "leather" then
    local lo, hi = range(S, "skin")
    local sk = minSkill(S, "skin")
    if lo then
      e.sub = ("Skin beasts level %s%s"):format(span(lo, hi), (sk and sk > 1) and (" · Skinning " .. sk) or "")
      -- The wording table: no data-quality words on the item line; its rows are our own data
      e.header = ("Skin beasts level %s"):format(span(lo, hi))
    end
  elseif e.cat == "herbs" or e.cat == "ore" then
    local lo, hi = range(S, "node", true)
    if not lo then lo, hi = range(S, "node") end
    local sk, prof = minSkill(S, "node", true)
    if not sk then sk, prof = minSkill(S, "node") end
    if prof then
      e.sub = ("%s %d · zones %s"):format(prof, math.max(1, sk), span(lo, hi) or "?")
      e.header = ("%s · %s %d · zones %s%s"):format(e.cat == "herbs" and "Herb" or "Ore and stone", prof, math.max(1, sk), span(lo, hi) or "?", old)
    end
  elseif e.cat == "cloth" or e.cat == "other" or e.cat == nil then
    local lo, hi = range(S, "mob")
    if e.mobLo then lo, hi = math.min(lo or e.mobLo, e.mobLo), math.max(hi or 0, e.mobHi) end
    if not lo and old == "" then
      e.sub, e.header = "Mob camps", e.cat == "cloth" and "Cloth · dropped by mobs" or "Dropped by mobs"
    elseif lo then
      e.sub = ("Mob camps · level %s"):format(span(lo, hi))
      e.header = ("%s by mobs level %s%s"):format(e.cat == "cloth" and "Cloth · dropped" or "Dropped", span(lo, hi), old)
    end
  elseif e.cat == "fish" then
    local lo, hi = range(S, "mob")
    e.sub = "Fishing" .. (lo and (" · mob camps level " .. span(lo, hi)) or "")
    e.header = "Fish · " .. FI.WORDS.noFishWaters:gsub("^W", "w") .. old
  end
  if not e.sub then
    if db.crafted[e.key] then e.sub, e.crafted = "Crafted, not farmed", true
    elseif e.vendorBuyable then e.sub = "Vendor-buyable" end
  end
  if not e.header then e.header = e.sub and (e.sub .. old) or FI.OLD end
end


-------------------------------------------------------------------------------
-- Public routes (Public.lua: traced from public farming guides, credited). After the table is built:
--   a herb, ore or skinning row on a map where the item has a public route or area takes it (routeKind "route" | "area", the site);
--   a by-product of a vein or herb (Rough Stone) with none of its own takes the route of the ore or herb it comes with;
--   two herb or ore rows of one item on one map with the same public guide (Small and Rich Thorium Veins) keep one (a skinning row of
--   each level band keeps its own: other beasts, other levels);
--   a herb or ore row with none shows our spawn points of its node on that map (routeKind "spawns", "Spawn map");
--   a map where the item has a public guide and no row of ours (a WoW Forever-only zone, a cloth outline) gets a row of its own.
-- The generated loops (the data's node loops, Loop.lua's loop at Farm this) are no longer shown: FF.GENERATED_LOOPS brings them back.
-- Mob camps stay as they are. On WoW Forever all of this shows (nothing here looks at the game's flavor).
-------------------------------------------------------------------------------
FF.GENERATED_LOOPS = false
local function spawnsOf(map, node)
  local out = {}
  if not (FF.Loop and FF.Loop.Points and map and node) then return out end
  for _, p in ipairs(FF.Loop.Points(map, node)) do if not p.own then out[#out + 1] = { p.x, p.y } end end
  return out
end
local function subOf(s)
  local Pub = FF.Public
  local label = Pub and Pub.Label(s)
  if not label then return nil end
  if s.type == "node" and s.count and s.count > 0 then return ("%s · %d known spots"):format(label, s.count) end
  return label
end
local function setPublic(s, G)
  s.route, s.routeKind, s.site, s.page, s.closed, s.radii = G.points, G.kind, G.site, G.page, G.closed, G.radii
  s.passes, s.roam, s.onlySide = G.elite, G.roam, G.only
  s.grows, s.swim, s.town, s.ownPlaces, s.circle, s.wide = G.grows, G.swim, G.town, G.ownPlaces, G.circle, G.wide
  s.walk, s.farms, s.farmByHand = G.walk, G.farms and #G.farms > 1 and G.farms or nil, nil
  s.game, s.otherGame = G.game, G.other   -- (made for the other game: the label says so)
  s.pieceN = {}
  for i, p in ipairs(G.pieces or {}) do s.pieceN[i] = #p.pts end
  if G.kind == "area" then s.pieceN = nil end
  s.publicGroup, s.routeTrusted, s.winding = G.group, true, nil
  -- (a row of ours with no route before, such as Teldrassil's level 11-15 beasts, gets the guide's own key)
  s.routeID = s.ffKey or s.routeID or ("pub:%s:%s"):format(tostring(G.group), tostring(s.minLevel or 0))
  s.sub = subOf(s)
end
local function nodeOf(item)
  for name, n in pairs(db.nodes) do
    for _, id in ipairs(n.node and n.node.oreIds or {}) do if id == item then return name, n.prof end end
  end
  return nil
end
local function applyPublic()
  local Pub = FF.Public
  if not Pub then return end
  for key, e in pairs(db.items) do
    if type(key) == "number" then
      local done, keep = {}, {}
      for _, s in ipairs(e.sources) do
        local drop = false
        if s.map and (s.type == "node" or s.type == "skin") then
          local G = Pub.For(key, s.map)
          local thin = Pub.Thin(key, s.map)
          if (not G or G.other) and s.type == "node" then   -- a by-product (Rough Stone, Tainted Vitriol): the route of its vein's ore or its herb
            local node = db.nodes[s.node] and db.nodes[s.node].node
            local main = node and ((node.oreIds and node.oreIds[1]) or (node.herbIds and node.herbIds[1]))
            local M = main and main ~= key and Pub.For(main, s.map) or nil
            if M and (not G or not M.other) then G = M end
            -- (and it is as thin as the vein or herb it comes with)
            if main and Pub.Thin(main, s.map) then thin = true end
          end
          if thin then
            drop = true
          elseif G and done[s.map] and s.type == "node" then
            drop = true
          elseif G then
            setPublic(s, G)
            done[s.map] = true
          elseif s.type == "skin" then
            local x = Pub.OwnElite(s.routeID)   -- (our own loop: what it passes)
            if x then s.passes, s.roam = x.elite, x.roam end
          elseif s.type == "node" then
            local sp = spawnsOf(s.map, s.node)
            if #sp > 0 then
              s.route, s.routeKind, s.closed, s.pieceN, s.radii, s.winding = sp, "spawns", false, nil, nil, nil
              s.routeID, s.routeTrusted = s.ffKey or s.routeID, true
              s.sub = subOf(s)
            end
          end
        end
        -- cloth: an old camp of ours in a zone with a guide's loops (or at elites only) is not listed beside them on WoW Forever
        if s.type == "mob" and (e.cat == "cloth" or FI.CLOTH_LOOPS[key]) and s.map and not s.publicOnly and forever() and (Pub.For(key, s.map) or Pub.Thin(key, s.map)) then
          drop = true
          if s.minLevel then     -- (the item's line keeps the levels of its mobs)
            e.mobLo = math.min(e.mobLo or s.minLevel, s.minLevel)
            e.mobHi = math.max(e.mobHi or 0, s.maxLevel or s.minLevel)
          end
        end
        if not drop then keep[#keep + 1] = s end
      end
      e.sources = keep
      for map in pairs(Pub.Maps(key)) do
        if not done[map] and not otherSide(map) and not Pub.Thin(key, map) then
          local G = Pub.For(key, map)
          if G then
            local cat = e.cat
            local node, prof = nil, nil
            if cat == "ore" or cat == "herbs" then node, prof = nodeOf(key) end
            local typ = node and "node" or (cat == "leather" and "skin") or "mob"
            local s = addSource(e, { type = typ, kind = node and (prof == "Mining" and "vein" or "herb") or nil, node = node, prof = prof,
              zone = (C.MapName and C.MapName(map)) or G.zone or "?", map = map, ffKey = "pub:" .. tostring(key) .. ":" .. tostring(map),
              skill = prof and { prof, 0 } or nil, order = 99, publicOnly = true })
            s.skillReported = true   -- (the skill a public spot needs is not in our data: the row is not greyed out for it)
            setPublic(s, G)
            done[map] = true
          end
        end
      end
    end
  end
end

function FI.Build(force)
  if db and not force then return db end
  db = { items = {}, nodes = {}, crafted = {}, names = {}, built = wall() }
  FI.hiddenRoutes = {}
  FI.movedRoutes = {}
  local PD = Panoply.ProfData or {}
  buildSkinning(PD)
  buildNodes(PD)
  buildWorld(PD)
  buildCrafted(PD)
  if forever() then buildForever(PD) end
  applyPublic()
  for key, e in pairs(db.items) do
    -- Every source with a route of ours maps to a farm guide row, keyed by its route (a skinning area had none, so
    -- Farm this on it opened no guide). ffKeyAdded marks the keys given here (tests count the sources that had none before).
    for _, s in ipairs(e.sources) do
      if s.route and s.routeID and not s.ffKey then s.ffKey, s.ffKeyAdded = s.routeID, true end
    end
    if not e.name then
      local nm = PD.ItemName and type(key) == "number" and PD.ItemName(key) or nil
      e.name = (nm and nm ~= "an item") and nm or (type(key) == "number" and FF.ItemName(key)) or tostring(key)
    end
    if db.crafted[key] and #e.sources == 0 then e.crafted = true end
    if not e.cat then e.cat = "other" end
    describe(e)
  end
  FI.db = db
  return db
end
function FI.Reset()
  db, FI.db = nil, nil
  -- (the data behind them may have changed too: the leather set and the route values' spawn points are worked out again)
  if FF.Session and FF.Session.ResetLeather then FF.Session.ResetLeather() end
  if FF.RouteValue and FF.RouteValue.Reset then FF.RouteValue.Reset() end
end

function FI.Get(key)
  FI.Build()
  local e = db.items[key]
  if not e and type(key) == "string" and tonumber(key) then e = db.items[tonumber(key)] end
  return e
end

-- an item number any window can open (a crafted or vendor item of our data gets a bare entry; one we know nothing of: nil)
function FI.ForID(id)
  id = tonumber(id)
  if not id then return nil end
  FI.Build()
  local e = db.items[id]
  if e then return e end
  local PD = Panoply.ProfData
  local it = PD and PD.Item and PD.Item(id)
  local name = (it and it.name) or (C.ItemInfo(id) or {}).name
  if not name then return nil end
  e = entry(id, name, "other")
  if db.crafted[id] then e.crafted = true end
  describe(e)
  return e
end

-------------------------------------------------------------------------------
-- What the player can do
-------------------------------------------------------------------------------
-- a source can be done by this character now: true, or false and why
function FI.Available(s, e)
  local L = playerLevel()
  if s.skill and s.skill[1] and not s.skillReported and s.type ~= "vendor" and s.type ~= "auction" then
    local have = skillOf(s.skill[1])
    local need = s.skill[2] or 1
    if not have then return false, "Requires " .. s.skill[1] end
    if have < need then return false, ("Needs %s %d"):format(s.skill[1], need) end
  end
  if s.type == "skin" or s.type == "mob" then
    if s.minLevel and s.minLevel > L + 3 then return false, "Level " .. span(s.minLevel, s.maxLevel) end
  elseif s.type == "node" then
    if s.minLevel and s.minLevel > L + 5 then return false, "Zone level " .. span(s.minLevel, s.maxLevel) end
  end
  if e and e.side and faction() and e.side ~= faction() then return false, e.side .. " only" end
  return true
end

-- an item is greyed (out of level or skill) when no source but the auction house can be done
function FI.CanFarm(e)
  for _, s in ipairs(e.sources or {}) do
    if s.type ~= "auction" and FI.Available(s, e) then return true end
  end
  return false
end

-- a raw material: something you gather or loot yourself (a node, a beast, a camp, fishing), not a crafted or bought item
function FI.IsRaw(e)
  for _, s in ipairs(e.sources or {}) do if FI.GATHER[s.type] then return true end end
  return e.cat == "scarce"
end

-- the level chip's colour by the player's level (green, yellow, red, grey)
function FI.LevelColor(lo, hi)
  local L = playerLevel()
  if not lo then return "grey" end
  hi = hi or lo
  if lo > L + 2 then return "red" end
  if hi < L - 7 then return "grey" end
  if lo > L - 2 then return "yellow" end
  return "green"
end

-- the confidence words a row shows: nil (our data, or confirmed), "reported", "one report" or "unconfirmed"
function FI.ConfWord(s)
  if not s or s.confidence == "confirmed" or not s.confidence then return nil end
  if s.confidence == "reported" then return FI.WORDS.reported end
  if s.reports == 1 then return FI.WORDS.oneReport end
  return FI.WORDS.unconfirmed
end

-------------------------------------------------------------------------------
-- Route flags (PanoplySuiteDB.farmRouteFlags, a NEW key)
-------------------------------------------------------------------------------
local function flags(make)
  local d = Panoply.db
  if not d then return nil end
  if type(d.farmRouteFlags) ~= "table" then
    if not make then return nil end
    d.farmRouteFlags = {}
  end
  return d.farmRouteFlags
end
function FI.Flagged(routeID) local f = routeID and flags(false) return f and f[routeID] ~= nil or false end
function FI.Flag(routeID, on)
  if not routeID then return false end
  local f = flags(true)
  if not f then return false end
  if on == nil then on = f[routeID] == nil end
  f[routeID] = on and wall() or nil
  Panoply:Fire("FARM_ITEMS_CHANGED")
  return on
end

-------------------------------------------------------------------------------
-- Sources in order
-------------------------------------------------------------------------------
-- The engine's and Panoply's own extra rows for an item (bosses, vendors with a place, quest-data droppers, objects, the auction house),
-- from the old Farm page's FF.Sources, added once to the table the first time the item is opened. Rows the table already holds (nodes and
-- our camps) are not added twice.
local EXTRA = { dungeon = "boss", vendor = "vendor", camp = "mob", object = "chest", fishing = "fishing", auction = "auction" }
function FI.Extras(e)
  if e.extrasDone or not e.id then return end
  e.extrasDone = true
  local ok, rows = pcall(FF.Sources, e.id, 1, { load = true })
  if not ok or type(rows) ~= "table" then return end
  local have, camps = {}, false
  for _, s in ipairs(e.sources) do
    if s.ffKey then have[s.ffKey] = true end
    if s.type == "mob" then camps = true end
  end
  for _, r in ipairs(rows) do
    local t = EXTRA[r.kind]
    -- a dropper with no rate in any data adds nothing where our camps already say where and how often (the quest data's droppers)
    local noRate = r.kind == "camp" and not (r.chance and r.chance > 0) and not r.own and camps
    if t and not r.pd and not have[r.key] and not noRate and not (r.kind == "vendor" and r.key == "vendor:pd" and e.vendorBuyable) then
      -- (a dropper's spots from the quest data, or the player's own: the route check has not walked them, so no map is drawn for them;
      -- the row and its guide's places stay)
      local route = checkedRoute("extra", r.key, r.map, r.points, r.key) or nil
      local s = { type = t, title = r.kind == "auction" and "Auction house" or (r.label or "?"), zone = r.where, map = r.map, minLevel = r.level,
        chance = r.chance and r.chance > 0 and r.chance / 100 or nil, ffKey = r.key, ffRow = r, old = not r.own, extra = true,
        route = route, routeID = route and r.key or nil, routeTrusted = route ~= nil, elite = r.elite }
      if r.kind == "auction" then s.sub, s.old = "Buy it if it's listed", nil end
      if r.kind == "vendor" then s.vendorCopper = r.unitCost e.vendorBuyable = true end
      if r.own then s.sub = "Where you looted it yourself" end
      if r.kind == "camp" and r.label then s.units = { r.label } end
      addSource(e, s)
      have[r.key] = true
    end
  end
end

-- The farm guide's row (Planner.lua) for a source of this table. A row Core.lua made (an engine, boss, quest-data or own
-- row the table took in through FI.Extras) is used as it is; any other source is made into one: a node area or a skinning area is a loop
-- of stops ("nodes"), a mob camp of our data a camp, fishing, a vendor or anything else the guide kind FI.KIND_FOR names.
function FI.RowOf(e, s)
  if s.ffRow then return s.ffRow end
  local p1 = s.route and s.route[1]
  local row = { key = s.ffKey or s.routeID, src = s, where = s.zone or s.title, map = s.map, x = p1 and p1[1], y = p1 and p1[2], points = s.route,
    available = FI.Available(s, e) and true or false, guideable = s.route ~= nil, level = s.minLevel, maxLevel = s.maxLevel, units = s.units,
    routeKind = s.routeKind }
  if s.type == "node" then
    row.kind, row.label, row.node, row.prof, row.spawnCount = "nodes", s.node, s.node, s.prof, s.count
  elseif s.type == "skin" then
    row.kind, row.loop, row.label, row.spawnCount = "nodes", "skin", (s.zone or "?") .. " loop", s.count
  elseif s.type == "mob" and not s.routeKind then
    row.kind, row.label, row.chance, row.elite = "camp", (s.units and s.units[1]) or s.zone, s.chance and s.chance * 100 or nil, s.elite
  elseif s.routeKind then
    row.kind, row.label = "nodes", s.zone   -- (a public area of mob spots: walked spot to spot like a node area)
  else
    row.kind, row.label = FI.KIND_FOR[s.type] or "other", s.title or s.zone
  end
  return row
end

-- the farm guide's row for item (a number) and a source key (a source's ffKey, else its routeID), or nil when the table has no such source.
-- A camp key made unique by an item ("pdcamp:<area>:<zone>:<item>", as the Hub's catalogue writes it) finds the camp without it.
function FI.PlanRow(item, key)
  if not key then return nil end
  local e = FI.Get(item) or FI.ForID(item)
  if not e then return nil end
  local list = FI.Sources(e)
  local function find(k)
    for _, s in ipairs(list) do if s.ffKey == k or s.routeID == k then return s end end
    return nil
  end
  local s = find(key)
  if not s then
    local base = tostring(key):match("^(pdcamp:[^:]+:.+):%d+$")
    s = base and find(base)
  end
  return s and FI.RowOf(e, s) or nil
end

local function sourceLess(e)
  return function(a, b)
    local fa, fb = FI.Flagged(a.routeID), FI.Flagged(b.routeID)
    if fa ~= fb then return fb end                                   -- a flagged route goes to the end
    local ra, rb = FI.TYPE_RANK[a.type] or 9, FI.TYPE_RANK[b.type] or 9
    if ra ~= rb then return ra < rb end
    local aa, ab = FI.Available(a, e) and true or false, FI.Available(b, e) and true or false
    if aa ~= ab then return aa end
    -- a guide made for this game before the camps of our old Classic data (cloth and other drops)
    local ga = a.type == "mob" and (a.routeKind == "route" or a.routeKind == "area") and not a.otherGame or false
    local gb = b.type == "mob" and (b.routeKind == "route" or b.routeKind == "area") and not b.otherGame or false
    if ga ~= gb then return ga end
    if ga and a.routeKind ~= b.routeKind then return a.routeKind == "route" end
    if (a.confidence == "confirmed") ~= (b.confidence == "confirmed") then return a.confidence == "confirmed" end
    if (a.primary and true or false) ~= (b.primary and true or false) then return a.primary and true or false end
    if (a.route ~= nil) ~= (b.route ~= nil) then return a.route ~= nil end
    -- one zone of each vein, herb or band first, then their next zones (a scarce material reported from several kinds of node)
    if a.viaOurs and b.viaOurs and (a.order or 99) ~= (b.order or 99) then return (a.order or 99) < (b.order or 99) end
    if a.type == "mob" and b.type == "mob" and (a.order or 99) ~= (b.order or 99) then return (a.order or 99) < (b.order or 99) end
    if a.type == "mob" or a.type == "boss" then
      local ca, cb = a.chance or -1, b.chance or -1
      if ca ~= cb then return ca > cb end
    end
    local la, lb = a.skill and a.skill[2] or 0, b.skill and b.skill[2] or 0
    if a.type == "node" and la ~= lb then return la < lb end
    local ma, mb = a.minLevel or 0, b.minLevel or 0
    if ma ~= mb then return ma < mb end
    if (a.order or 99) ~= (b.order or 99) then return (a.order or 99) < (b.order or 99) end
    local na, nb = a.count or 0, b.count or 0
    if na ~= nb then return na > nb end
    return tostring(a.zone or a.title) < tostring(b.zone or b.title)
  end
end

-- the item's sources, ranked: gathering spots, then camps, then drops and bosses, then buying; a flagged route last
function FI.Sources(e, opts)
  if type(e) ~= "table" then e = FI.Get(e) end
  if not e then return {} end
  if not (opts and opts.noExtras) then FI.Extras(e) end
  local out = {}
  for _, s in ipairs(e.sources) do
    if not (s.forever and not forever()) then out[#out + 1] = s end
  end
  sort(out, sourceLess(e))
  return out
end

-------------------------------------------------------------------------------
-- Counts: bags live and the bank as of the last visit, both through Panoply.Have (Core/Inventory.lua)
-------------------------------------------------------------------------------
local function learnedID(e)
  if e.id then return e.id end
  local d = Panoply.db
  local t = d and type(d.farmItemIDs) == "table" and d.farmItemIDs
  return t and tonumber(t[e.key]) or nil
end
FI.LearnedID = learnedID

-- how many of item (an id or a name): bags, or with bank = true bags and this character's bank (and reagent bank where the client has one).
-- The shared account bank is left out: the cache is per character, and every character would count the same shared items.
local function itemCount(item, bank)
  local CI = _G.C_Item
  if CI and type(CI.GetItemCount) == "function" then
    local ok, v = pcall(CI.GetItemCount, item, bank and true or false, false, bank and true or false, false)
    v = ok and C.Readable(v) or nil
    if type(v) == "number" then return v end
  end
  local f = _G.GetItemCount
  if type(f) == "function" then
    local ok, v = pcall(f, item, bank and true or false)
    v = ok and C.Readable(v) or nil
    if type(v) == "number" then return v end
  end
  return 0
end
FI.Count = itemCount

-- in-bags and in-bank counts go through Panoply.Have (Core/Inventory.lua): live bags for "me", this character's saved bank
-- for "me+bank". They do not use Farm's own GetItemCount. Have takes an item id (or a link), not a name, so only a learned
-- or stored id is passed.
local function haveItem(e)
  return learnedID(e) or (e and e.id) or nil
end

function FI.Bags(e)
  if type(e) ~= "table" or e.rep then return 0 end
  local id = haveItem(e)
  if not id or type(Panoply.Have) ~= "function" then return 0 end
  local n = Panoply.Have(id, "me")
  return type(n) == "number" and n or 0
end

local function bankDB(make)
  local c = Panoply.cdb
  if not c then return nil end
  if type(c.farmBank) ~= "table" then
    if not make then return nil end
    c.farmBank = { n = {} }
  end
  if type(c.farmBank.n) ~= "table" then c.farmBank.n = {} end
  return c.farmBank
end

-- read the bank now (it is open): every item of the table -> how many were cached
function FI.ScanBank()
  FI.Build()
  local B = bankDB(true)
  if not B then return 0 end
  local n, got = {}, 0
  for key, e in pairs(db.items) do
    if not e.rep and (e.cat or e.id) then
      local id = learnedID(e)
      local item = id or e.name
      local all = itemCount(item, true)
      local bags = itemCount(item, false)
      if all > bags then n[key] = all - bags got = got + 1 end
    end
  end
  B.n, B.t = n, wall()
  Panoply:Fire("FARM_ITEMS_CHANGED")
  return got
end

-- the bank count of an item and when that count was saved (nil: never). Reads Panoply.Have("me+bank"), not Farm's farmBank cache.
-- A bank opened with none of the item still has its visit time (Panoply.BankSeen), so
-- 0 with a time is "none in bank" and 0 with nil is "never seen".
function FI.Bank(e)
  if type(e) ~= "table" or e.rep then return 0, nil end
  local id = haveItem(e)
  if not id or type(Panoply.Have) ~= "function" then return 0, nil end
  local _, src = Panoply.Have(id, "me+bank")
  local n, t = 0, nil
  for _, s in ipairs(type(src) == "table" and src or {}) do
    if s.where == "bank" then
      n = n + (tonumber(s.count) or 0)
      if s.t and (not t or s.t > t) then t = s.t end
    end
  end
  if not t and type(Panoply.BankSeen) == "function" then t = Panoply.BankSeen() end
  return n, t
end

FI.atBank = false
Panoply:On("BANKFRAME_OPENED", function() FI.atBank = true FI.ScanBank() end)
Panoply:On("BANKFRAME_CLOSED", function() FI.atBank = false end)
Panoply:On("PLAYERBANKSLOTS_CHANGED", function() if FI.atBank then FI.ScanBank() end end)
Panoply:On("BAG_UPDATE_DELAYED", function() if FI.atBank then FI.ScanBank() end end)

-- a reputation's standing ("Friendly"), or nil when the game does not list the faction
function FI.Standing(name)
  local CR = _G.C_Reputation
  local label = function(id) return id and (_G["FACTION_STANDING_LABEL" .. id] or nil) end
  if CR and type(CR.GetNumFactions) == "function" and type(CR.GetFactionDataByIndex) == "function" then
    local ok, n = pcall(CR.GetNumFactions)
    for i = 1, (ok and C.Readable(n) or 0) do
      local okD, d = pcall(CR.GetFactionDataByIndex, i)
      if okD and type(d) == "table" and C.Readable(d.name) == name then return label(C.Readable(d.reaction)) end
    end
  end
  if type(_G.GetNumFactions) == "function" and type(_G.GetFactionInfo) == "function" then
    local ok, n = pcall(GetNumFactions)
    for i = 1, (ok and C.Readable(n) or 0) do
      local okI, nm, _, standing = pcall(GetFactionInfo, i)
      if okI and C.Readable(nm) == name then return label(C.Readable(standing)) end
    end
  end
  return nil
end

-------------------------------------------------------------------------------
-- Lists, filters and search
-------------------------------------------------------------------------------
function FI.Filters()
  local d = Panoply.db
  local f = d and type(d.farmWindow) == "table" and d.farmWindow or {}
  return { canFarm = f.canFarm == true, hideVendor = f.hideVendor == true }
end
function FI.SetFilter(name, on)
  local d = Panoply.db
  if not d then return end
  if type(d.farmWindow) ~= "table" then d.farmWindow = {} end
  d.farmWindow[name] = on and true or nil
  Panoply:Fire("FARM_ITEMS_CHANGED")
end

-- the categories this game shows (WoW Forever's own ones are hidden on Classic)
function FI.Categories()
  local out = {}
  for _, c in ipairs(FI.CATS) do
    if not c.forever or forever() then out[#out + 1] = c end
  end
  return out
end

-- does an item pass the filters? false and why ("vendor" | "farm" | "crafted")
function FI.Passes(e, f)
  f = f or FI.Filters()
  if f.hideVendor and e.vendorBuyable then return false, "vendor" end
  if f.canFarm and not FI.CanFarm(e) then return false, "farm" end
  if (f.hideVendor or f.canFarm) and #e.sources == 0 then return false, e.crafted and "crafted" or "nodata" end
  return true
end

local GROUP_WORDS = { writs = "Craftsman's Writs", crates = "Waylaid Crates", rep = "Reputation they give" }
local function itemLess(a, b)
  if (a.order or 0) ~= (b.order or 0) then return (a.order or 0) < (b.order or 0) end
  return tostring(a.name) < tostring(b.name)
end

-- the items of a category, in display order: each item's lowest level band (or skill) first
local function sortKey(e)
  local lo
  for _, s in ipairs(e.sources) do
    local v = (s.type == "node" and s.skill and s.skill[2]) or ((s.type == "skin" or s.type == "mob") and s.primary ~= false and s.minLevel) or nil
    if s.type == "skin" and not s.primary then v = nil end
    if v and (not lo or v < lo) then lo = v end
  end
  if not lo then for _, s in ipairs(e.sources) do if s.minLevel and (not lo or s.minLevel < lo) then lo = s.minLevel end end end
  return lo or 999
end

-- -> groups { { title, rows = { e } } }, shown count, hidden count
function FI.List(cat, f)
  FI.Build()
  f = f or FI.Filters()
  local main, scarce, writs, crates, reps = {}, {}, {}, {}, {}
  local hidden = 0
  local me = faction()
  for _, e in pairs(db.items) do
    if not (e.forever and not forever()) then
      local inCat = e.cat == cat or (cat ~= "scarce" and e.alsoIn == cat)
      if cat == "writs" and e.rep and (not me or e.side == me) then inCat = true end
      if inCat then
        if FI.Passes(e, f) then
          e.order = (e.cat == "scarce" and (e.tier or 0) + ({ Skinning = 0, Mining = 10, Herbalism = 20 })[e.prof or "Skinning"]) or e.fv or sortKey(e)
          if e.alsoIn == cat then scarce[#scarce + 1] = e
          elseif e.rep and cat == "writs" then reps[#reps + 1] = e
          elseif e.group == "crates" then crates[#crates + 1] = e
          elseif e.group == "writs" then writs[#writs + 1] = e
          else main[#main + 1] = e end
        else hidden = hidden + 1 end
      end
    end
  end
  for _, l in ipairs({ main, scarce, writs, crates, reps }) do sort(l, itemLess) end
  local groups = {}
  local cl = FI.CAT[cat] and FI.CAT[cat].label or cat
  local titles = { herbs = "Herbs", ore = "Ore & stone", leather = "Leather", fish = "Fish", cloth = "Cloth",
    scarce = "Bonus finds while gathering", blueprints = "Blueprints", rep = "Trade factions" }
  if #writs > 0 then groups[#groups + 1] = { title = GROUP_WORDS.writs, rows = writs } end
  if #crates > 0 then groups[#groups + 1] = { title = GROUP_WORDS.crates, rows = crates } end
  if #main > 0 then groups[#groups + 1] = { title = titles[cat] or cl, rows = main } end
  if #scarce > 0 then groups[#groups + 1] = { title = "Scarce", rows = scarce } end
  if #reps > 0 then groups[#groups + 1] = { title = GROUP_WORDS.rep, rows = reps } end
  local n = #main + #scarce + #writs + #crates + #reps
  return groups, n, hidden
end

-- items shown in a category with the filters on (the left pane's numbers); Raw gold has none ("—")
function FI.CountOf(cat, f)
  if FI.CAT[cat] and FI.CAT[cat].noItems then return nil end
  local _, n = FI.List(cat, f)
  return n
end

-- Search every category (and every item of our data, for search only). Ranking: raw materials you farm yourself first, then an
-- exact name, then a name that starts with the letters, then shorter names; crafted items after. -> results (ordered), groups, hidden list
function FI.Search(text, f)
  FI.Build()
  f = f or FI.Filters()
  local q = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
  if #q < (FF.SUGGEST_MIN or 2) then return {}, {}, {} end
  local hits, seen = {}, {}
  local function consider(e)
    if not e or seen[e.key] or (e.forever and not forever()) then return end
    local low = tostring(e.name or ""):lower()
    local at = low:find(q, 1, true)
    if not at then return end
    seen[e.key] = true
    hits[#hits + 1] = { e = e, raw = FI.IsRaw(e) and not (e.crafted and #e.sources == 0), exact = low == q, prefix = at == 1, len = #low, low = low }
  end
  for _, e in pairs(db.items) do consider(e) end
  for _, n in ipairs(db.names) do if not seen[n.id] and n.name and n.name:lower():find(q, 1, true) then consider(FI.ForID(n.id)) end end
  sort(hits, function(a, b)
    if a.raw ~= b.raw then return a.raw end
    if a.exact ~= b.exact then return a.exact end
    if a.prefix ~= b.prefix then return a.prefix end
    if a.len ~= b.len then return a.len < b.len end
    if a.low ~= b.low then return a.low < b.low end
    return tostring(a.e.key) < tostring(b.e.key)
  end)
  local results, hidden, byCat, order = {}, {}, {}, {}
  for _, h in ipairs(hits) do
    local e = h.e
    if FI.Passes(e, f) then
      results[#results + 1] = e
      local g = (e.cat ~= "other" and e.cat) or (h.raw and "_raw" or "_other")
      if not byCat[g] then byCat[g] = {} order[#order + 1] = g end
      table.insert(byCat[g], e)
    else
      hidden[#hidden + 1] = e
    end
  end
  local rank = {}
  for i, c in ipairs(FI.CATS) do rank[c.key] = i end
  rank._raw, rank._other = 90, 91
  sort(order, function(a, b) return (rank[a] or 99) < (rank[b] or 99) end)
  local groups = {}
  for _, g in ipairs(order) do
    local label = (FI.CAT[g] and FI.CAT[g].label) or (g == "_raw" and "Other materials") or "Other items"
    groups[#groups + 1] = { title = label .. " · " .. #byCat[g], rows = byCat[g], cat = g }
  end
  return results, groups, hidden
end

-- why an item is in the "Hidden by your filters" group, in words
function FI.HiddenWhy(e)
  if e.crafted and #e.sources == 0 then return "Crafted, not farmed" end
  if e.vendorBuyable then return "Vendor-buyable" end
  if #e.sources == 0 then return "No source in our data" end
  return "Out of your level or skill"
end

-------------------------------------------------------------------------------
-- Farm this, the bar's route and the recent targets
-------------------------------------------------------------------------------
local function cdbList(name)
  local c = Panoply.cdb
  if not c then return nil end
  if type(c[name]) ~= "table" then c[name] = {} end
  return c[name]
end

-- the words for a source in the recent list (the wording table: "loop" for the stops you walk, never "route"):
-- "Wetlands loop, beasts level 21–25", "Copper Vein loop, Elwynn Forest", "Westfall camp", "World drop", "Anywhere"
function FI.RouteLabel(e, s)
  if not s then return "Anywhere" end
  if s.route and s.routeKind and FF.Public then return ("%s, %s"):format(FF.Public.Label(s), s.zone or "?") end
  if s.route then
    if s.type == "node" then return ("%s loop, %s"):format(s.node or "Node", s.zone or "?") end
    if s.type == "skin" then return ("%s loop, beasts level %s"):format(s.zone or "?", span(s.minLevel, s.maxLevel) or "") end
    return ("%s camp"):format(s.zone or "?")
  end
  if s.type == "drop" then return "World drop" end
  return s.zone or s.title or "Anywhere"
end

-- a route's stops in walking order: the first stop, then the nearest one not yet visited (the map and the bar number them alike)
function FI.Ordered(points)
  local pts, out = {}, {}
  for _, p in ipairs(points or {}) do pts[#pts + 1] = { p[1], p[2] } end
  if #pts == 0 then return out end
  out[1] = table.remove(pts, 1)
  while #pts > 0 do
    local l = out[#out]
    local bi, bd = 1, nil
    for i, p in ipairs(pts) do
      local d = (p[1] - l[1]) ^ 2 + (p[2] - l[2]) ^ 2
      if not bd or d < bd then bi, bd = i, d end
    end
    out[#out + 1] = table.remove(pts, bi)
  end
  return out
end

-- yards between two points of one map (0..1), by the map's size in yards (Compat.MapSize: the same maths as the arrow's distance); nil when
-- the map's size is not known
function FI.Yards(map, ax, ay, bx, by)
  local w, h = C.MapSize(map)
  if not (w and h and ax and ay and bx and by) then return nil end
  return math.sqrt(((bx - ax) * w) ^ 2 + ((by - ay) * h) ^ 2)
end

-- A loop's stops keep their STORED order (the data's route, or the loop the player's own nodes built). The
-- old FI.ArrowOrder, which put them in the order the guide's arrow would walk them from where the player stood at Farm this (so the
-- loop's direction could differ between two starts), is gone. -> a copy of the stops { { x, y }, ... } in their order
function FI.StoredOrder(points)
  local out = {}
  for _, p in ipairs(points or {}) do out[#out + 1] = { p[1], p[2] } end
  return out
end

function FI.BarRoute()
  local c = Panoply.cdb
  local r = c and c.farmBarRoute
  return type(r) == "table" and r or nil
end

-- the stop of the bar's route nearest the player ("stop N of M"), when the player is on the route's map
function FI.Stop(r)
  r = r or FI.BarRoute()
  if not (r and type(r.points) == "table" and #r.points > 0) then return nil end
  local m, x, y = C.GetPlayerPos()
  if not (m and x and y) or m ~= r.map then return nil, #r.points end
  local best, bi = nil, nil
  for i, p in ipairs(r.points) do
    local d = (p[1] - x) ^ 2 + (p[2] - y) ^ 2
    if not best or d < best then best, bi = d, i end
  end
  return bi, #r.points
end

-- the looted item is the bar's target matched by name (a string-keyed item): true, and the first such ID is kept (farmItemIDs). The name
-- keeps matching after that: WoW Forever may have several writ items of one name (README F7, "each distinct writ").
function FI.Learn(itemID)
  local r = FI.BarRoute()
  if not (r and r.matchName and itemID) then return false end
  if FF.ItemName(itemID) ~= r.matchName then return false end
  local d = Panoply.db
  if d then
    if type(d.farmItemIDs) ~= "table" then d.farmItemIDs = {} end
    if not d.farmItemIDs[r.key] then d.farmItemIDs[r.key] = itemID end
  end
  return true
end

local function remember(e, s, count)
  local list = cdbList("farmRecent")
  if not list then return nil end
  local rid = s and (s.routeID or (s.title and (tostring(e.key) .. ":" .. s.title))) or nil
  for i = #list, 1, -1 do
    local r = list[i]
    if r.key == e.key and r.routeID == rid then table.remove(list, i) end
  end
  local rec = { key = e.key, name = e.name, route = FI.RouteLabel(e, s), routeID = rid, count = count, got = 0, t = wall(), quality = e.quality }
  table.insert(list, 1, rec)
  while #list > FI.RECENT_MAX do table.remove(list) end
  return rec
end

-- the recent targets, newest first: copies (with `live`, the running session's count, never saved) and `saved`, the stored row
function FI.Recent()
  local S, R = FF.Session, FI.BarRoute()
  local out = {}
  for _, rec in ipairs(cdbList("farmRecent") or {}) do
    local r = { saved = rec }
    for k, v in pairs(rec) do r[k] = v end
    if S and S.on and S.st and R and R.recent == rec.t and R.key == rec.key then r.live = S.st.got or 0 end
    out[#out + 1] = r
  end
  return out
end
function FI.ClearRecent()
  local c = Panoply.cdb
  if c then c.farmRecent = {} end
  Panoply:Fire("FARM_ITEMS_CHANGED")
end

-- "today", "yesterday", "N days ago", "last week", "N weeks ago": no dates
function FI.When(t)
  t = tonumber(t)
  if not t then return "" end
  local now = wall()
  local function day(x) local d = _G.date and date("*t", x) or os.date("*t", x) return d.year * 1000 + d.yday end
  local dd = day(now) - day(t)
  if dd < 0 or dd > 400 then dd = floor((now - t) / 86400) end
  if dd <= 0 then return "today" end
  if dd == 1 then return "yesterday" end
  if dd < 7 then return dd .. " days ago" end
  if dd < 14 then return "last week" end
  return floor(dd / 7) .. " weeks ago"
end

-- the bar's session stopped: its target's gathered count is kept in the recent list, the bar's route cleared
function FI.OnStop(st)
  local R = FI.BarRoute()
  FI.lastRec = nil
  if R and st then
    for _, rec in ipairs(cdbList("farmRecent") or {}) do
      if rec.t == R.recent and rec.key == R.key then rec.got = st.got or 0 FI.lastRec = rec end   -- (the bar's Start farms it again)
    end
  end
  local c = Panoply.cdb
  if c then c.farmBarRoute = nil end
  -- Farming stopped (or another target replaces it): the arrow lets go of the loop, and the loop leaves the trail
  local PL = FF.Planner
  if PL and PL.ReleaseAim then PL.ReleaseAim() end
  if PL and PL.HideLoop then PL.HideLoop() end
  if PL then PL.path = nil end
end

-- Farm this ALWAYS starts farming (Planner.lua PL:Start: 0.9.9.9, no guide: the farm bar counts what you collect, the loop is on the
-- maps and the farm owns the arrow; the guide's tab and step are never touched) for the selected source, whether or not a target was typed. The target is
-- optional and only a note: farming runs until Stop farming. The stops keep their stored order (FI.StoredOrder, never from where
-- the player stands), kept on the bar's route so the Farm page, the guide, the trail and a /reload number them alike. A source no guide
-- can be made for (a world drop, a vendor with no place, an item with no number yet) still counts what you collect, and says why.
-- -> true, why (nil when there is a loop or a place to walk to) | nil, why (nothing started)
function FI.FarmThis(key, s, target, fromRecent)
  local e = type(key) == "table" and key or FI.Get(key)
  if not e then return nil, "Unknown item." end
  local count = tonumber(target)
  if count then count = floor(count) if count < 1 then count = nil end end
  local id = learnedID(e)
  local S = FF.Session
  if not S then return nil, "Farming is not available." end
  if S.on and S.st then FI.OnStop(S.st) end   -- the target it replaces keeps what it gathered
  local rec = remember(e, s, count)
  local c = Panoply.cdb
  local stops = s and s.route and FI.StoredOrder(s.route) or nil
  if c then
    -- the bar says "<zone> loop · stop N of M" (the wording table); the recent list keeps the longer words (FI.RouteLabel)
    local label = (s and s.route and s.routeKind and FF.Public) and ("%s · %s"):format(s.zone or "?", FF.Public.Label(s))
      or (s and s.route) and ((s.zone or "?") .. " loop") or FI.RouteLabel(e, s)
    c.farmBarRoute = { key = e.key, name = e.name, label = label, map = s and s.route and s.map or nil, routeID = s and s.routeID or nil,
      ffKey = s and s.ffKey or nil, points = stops, matchName = (not e.id) and e.name or nil, recent = rec and rec.t or nil, quality = e.quality,
      kind = s and s.routeKind or nil, closed = s and s.closed or nil, pieceN = s and s.pieceN or nil, radii = s and s.radii or nil,
      site = s and s.site or nil }
  end
  local row = s and FI.RowOf(e, s) or nil
  local PL = FF.Planner
  local gid, why
  FI.starting = true   -- (S:Start keeps this target's route: it is the one being started)
  if PL and row and row.key and id then
    local okS, g, w = pcall(PL.Start, PL, id, count, row)
    if okS then gid, why = g, w else why = PL.WORDS.noguide end
    if not gid and okS == false and Panoply.Debug then pcall(Panoply.Debug, Panoply, "Farm this: " .. tostring(g)) end
  else
    why = PL and PL.Why and PL.Why(e, s) or nil
  end
  local okStart, err = true, nil
  if not (gid and S.on) then
    okStart, err = pcall(S.Start, S, id, count, row or { key = "item:" .. tostring(e.key), where = s and (s.zone or s.title) or nil }, nil)
  end
  FI.starting = nil
  if not okStart then error(err, 0) end
  if rec and c and c.farmBarRoute then c.farmBarRoute.recent = rec.t end
  Panoply:Fire("FARM_ITEMS_CHANGED")
  if FF.Window and FF.Window.Close and not fromRecent then FF.Window:Close() end
  if S.Show then S:Show() end
  return true, why
end

-- a recent target again: the same item, route and goal
function FI.FarmAgain(rec)
  if type(rec) ~= "table" then return nil end
  local e = FI.Get(rec.key)
  if not e then return nil, "That item is no longer in the list." end
  local pick
  for _, s in ipairs(FI.Sources(e, { noExtras = true })) do
    local rid = s.routeID or (s.title and (tostring(e.key) .. ":" .. s.title))
    if rid == rec.routeID then pick = s break end
  end
  return FI.FarmThis(e, pick, rec.count, true)
end
