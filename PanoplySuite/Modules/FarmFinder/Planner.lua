-- Farm Finder: farming a source of the one item table (Items.lua FI.PlanRow). 0.9.9.9: farming is SEPARATE from the guide: Farm this
-- (PL:Start) starts the farm session, the loop on the maps and the farm's hold on the arrow, and opens no guide (PL:Start, PL.Aim,
-- PL:StopFarming). The "farm" guide kind below is kept only so a farm tab an older version saved still builds once, to be closed
-- (PL.MigrateTabs), and for the Route Library's own guides (Library.lua, kind "farmlib"). The old guide kind, as it was:
-- a source becomes a guide the guide engine runs in the normal guide window, through the engine's own door for other modules' kinds:
-- PanoplyGuide.Lookup.RegisterPlanner("farm", build). The engine core is not changed; its tab, arrow and saved-tab rebuild after /reload
-- are its own. Guide id: "lookup/farm/<item>.<count>.<row key>" (Lookup.GuideId). The build reads the row again from the item table, so a
-- tab saved before a /reload comes back the same; a row that is gone (the data changed) builds nothing.
-- The steps, by the row's kind:
--   camp     go to the spot, kill the mobs there, and a collect goal "N x item" whose `candidates` are the camp's places: the engine's
--            own farm-spot goal (it picks the place, counts kills a minute by level and leaves out camps three levels too high)
--   nodes    a collect goal whose `spots` are the loop's stops in loop order (Loop.lua), walked one after the other (`spread`); the data's
--            route until the loop is built, then the loop (PanoplyGuide.API.ReplaceSteps: same tab, same place)
--   dungeon  a run, not a route: go to the entrance (the last place an add-on can see), then a step ticked by the boss's kill and the
--            loot ("add-ons get no position inside dungeons"), with the entries this hour from the farm log
--   fishing  go to the water the log or the data names, and the collect goal
--   vendor, craft, quest, other   the engine's own guide for that source (Lookup.BuildGuide with the engine's row), the count set
--   auction  go to the nearest auction house of your side (Panoply.ProfData), and the collect goal
-- A row with no place in our data builds no guide: the Farm page says so ("No spot in our data for this source.") and no place is made up.
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local PL = {}
FF.Planner = PL

PL.KIND = "farm"
PL.KINDS = {}             -- other kinds this module registers (Library.lua adds "farmlib"), rebuilt after /reload the same way
PL.CAMP_PLACES = 8        -- a camp's places handed to the engine's farm-spot pick: the mob's first spawns the data lists
PL.SPOT_RADIUS = 30       -- yards around a loop stop that count as being there
FF.loops = FF.loops or {} -- "<map>:<node>" -> stops (0..1), the loops built this session
-- Farming has no cap. The guide's collect goal counts to a number no farm reaches, so it never
-- finishes; a typed target is only a note (Session.lua "Target N: reached at mm:ss. Still farming."). The guide id keeps the typed target
-- (0: none), so a tab saved before a /reload comes back the same.
PL.NO_CAP = 1000000

local function pct(v) return v and math.floor(v * 10000 + 0.5) / 100 or nil end

function PL.Id(item, count, key) return ("%d.%d.%s"):format(item, count or 0, key) end
-- a farm guide's id ("lookup/farm/..."): true for a guide this module made (the farm kind, and the kinds it registers)
function PL.IsFarmGuide(gid)
  local kind = type(gid) == "string" and gid:match("^lookup/(%a+)/")
  return kind ~= nil and (kind == PL.KIND or PL.KINDS[kind] ~= nil)
end
function PL.Parse(id)
  if type(id) ~= "string" then return nil end
  local item, count, key = id:match("^(%d+)%.(%d+)%.(.+)$")
  if not item then return nil end
  return tonumber(item), tonumber(count), key
end

local function at(goal, map, x, y, f)
  if map and x and y then goal.map, goal.x, goal.y, goal.f = map, pct(x), pct(y), f end
  return goal
end

-- (count: the typed target, kept on the goal for its note; the goal itself counts to PL.NO_CAP and never finishes)
local function collect(item, name, count) return { t = "collect", item = item, itemName = name, count = PL.NO_CAP, target = (count or 0) > 0 and count or nil } end

-- The note says where a number comes from, and never a time or a count of kills made from old data
local function confNote(row)
  if row.mine and not row.mine.yield then return "Your rate: " .. FF.RateWords(row.mine.x, row.mine.n, row.mine.unit) .. "." end
  if row.chance and row.chance > 0 and row.conf == "classic" then
    return ("Drop chance about %s%% (%s)."):format(FF.PctText(row.chance / 100), FF.OLD_NOTE)
  end
  if row.conf == "classic" then return ("Places: %s."):format(FF.OLD_NOTE) end
  return ("Numbers: %s."):format(FF.ConfWord(row.conf))
end

-- the camp's places: the engine's spawns of the mob (Codex), else the data's route, else the row's one point.
-- The spawns on the row's own map (else the player's map), nearest the row's point (else the player)
-- first, so the arrow goes to the camp the page names and never to another zone in the data's order.
local function campPlaces(row)
  local out = {}
  local X = FF.Codex(false)
  local npc = row.npc and X and X.Npc and X.Npc(row.npc)
  local lvl = row.level and { row.level, row.level } or nil
  local rate = row.chance and row.chance > 0 and row.chance / 100 or nil
  if npc and type(npc.spawns) == "table" then
    local pos = Panoply.State and Panoply.State.pos
    local map = row.map or (pos and pos.map)
    local ax, ay = row.x and row.x * 100, row.y and row.y * 100
    if not ax and pos and pos.map == map and pos.x and pos.y then ax, ay = pos.x * 100, pos.y * 100 end
    local list = {}
    for _, s in ipairs(npc.spawns) do
      if s.map and s.x and s.y and (not map or s.map == map) then list[#list + 1] = s end
    end
    if ax and ay then
      table.sort(list, function(a, b)
        local da, db = (a.x - ax) ^ 2 + (a.y - ay) ^ 2, (b.x - ax) ^ 2 + (b.y - ay) ^ 2
        if da ~= db then return da < db end
        return (a.x * 1000 + a.y) < (b.x * 1000 + b.y)
      end)
    end
    for i, s in ipairs(list) do
      if i > PL.CAMP_PLACES then break end
      out[#out + 1] = { map = s.map, x = s.x, y = s.y, f = s.f == "e" and "e" or nil, lvl = lvl, rate = rate }
    end
  end
  if #out == 0 and row.points then
    for i, p in ipairs(row.points) do
      if i > PL.CAMP_PLACES then break end
      out[#out + 1] = { map = row.map, x = pct(p[1]), y = pct(p[2]), lvl = lvl, rate = rate }
    end
  end
  if #out == 0 and row.map and row.x and row.y then out[1] = { map = row.map, x = pct(row.x), y = pct(row.y), lvl = lvl, rate = rate } end
  return out
end

-- the stops of a loop row (a node area or a skinning area) in their STORED loop order
-- (FI.ArrowOrder, which reordered them from where the player stood at Farm this, is
-- gone): the loop the player's own nodes built this session (Loop.lua, in its own order), else the order kept on the bar's route for this
-- row (Items.lua FI.FarmThis), else the data's order. The Farm page's map, the guide's stops, the trail and a rebuild after /reload agree.
-- -> stops { { x, y } } (0..1), built
function PL.NodeStops(row)
  local FI = FF.Items
  local built = row.map and row.node and FF.loops[row.map .. ":" .. row.node]
  local R = FI and FI.BarRoute()
  local pts
  if built and #built > 0 then
    pts = {}
    for _, b in ipairs(built) do pts[#pts + 1] = { b.x, b.y } end
  elseif R and R.points and #R.points > 0 and (R.ffKey == row.key or R.routeID == row.key) then
    pts = R.points
  elseif row.points then
    pts = row.points
  end
  local out = {}
  for _, p in ipairs(pts or {}) do out[#out + 1] = { x = p[1], y = p[2] } end
  if #out == 0 and row.x and row.y then out[1] = { x = row.x, y = row.y } end
  return out, built and #built > 0 or false
end

-- What to do at the stops, in the wording table's words, by what the row really is (a Wool Cloth loop
-- must not say "Gather the herbs here."). A line never names a kind of thing the row is not: a row whose kind is not known says "Farm <item> here."
--   a skinning area   "Skin beasts level 21–25 here: Young Wetlands Crocolisk, ..."
--   veins             "Mine Copper Veins here."
--   herbs             "Gather Peacebloom here."     (a node of ours with no profession named: "Gather <node> here.", the node's own name)
--   mobs, for cloth and other drops walked spot to spot (a public route or area)
--                     "Kill Defias Looter, Defias Pillager here (level 14–16) for Wool Cloth."   with the mobs' names in our data
--                     "Kill the humanoids along the loop for Wool Cloth."                        with none (cloth: humanoids; else "the mobs")
--   fishing           "Fish here for <item>."        a chest   "Open the chests here for <item>."
-- name: the item farmed (FF.ItemName); item: its number (to know cloth).
PL.AT_STOP = {      -- (PL.STOP_WORDS, further down, is the "Farming stopped" words)
  skin = "Skin beasts%s here%s", mine = "Mine %s here.", mineAny = "Mine the veins here.", gather = "Gather %s here.",
  killNamed = "Kill %s here%s for %s.", killAny = "Kill the %s %s for %s.", fish = "Fish here for %s.", chest = "Open the chests here for %s.",
  any = "Farm %s here.", humanoids = "humanoids", mobs = "mobs", item = "the item",
  loop = "along the loop", path = "along the path", spots = "at the marked spots",
}
function PL.StopWords(row, name, item)
  local W = PL.AT_STOP
  local FI = FF.Items
  local s = type(row.src) == "table" and row.src or nil
  local typ = s and s.type or nil
  local what = (type(name) == "string" and name ~= "" and name) or W.item
  local units = row.units and #row.units > 0 and table.concat(row.units, ", ") or nil
  local lv = FI and FI.Span(row.level, row.maxLevel)
  if row.loop == "skin" or typ == "skin" then
    return W.skin:format(lv and (" level " .. lv) or "", units and (": " .. units .. ".") or ".")
  end
  if row.node then
    if row.prof == "Mining" or (s and s.kind == "vein") then return W.mine:format(row.node .. "s") end
    return W.gather:format(row.node)
  end
  if row.prof == "Mining" then return W.mineAny end
  if typ == "mob" or typ == "drop" then
    if units then return W.killNamed:format(units, lv and (" (level " .. lv .. ")") or "", what) end
    local e = FI and item and FI.Get and FI.Get(item)
    local who = (e and e.cat == "cloth") and W.humanoids or W.mobs
    local way = (row.routeKind == "route" and ((s and s.closed) and W.loop or W.path)) or W.spots
    return W.killAny:format(who, way, what)
  end
  if typ == "fishing" or row.kind == "fishing" then return W.fish:format(what) end
  if typ == "chest" then return W.chest:format(what) end
  return W.any:format(what)
end

local function engineSteps(item, row)
  local Lk = FF.Lookup()
  if not (Lk and Lk.BuildGuide and row.engineRow) then return nil, "noguide" end
  local ok, def, err = pcall(Lk.BuildGuide, "item", item, row.engineRow)
  if not ok or type(def) ~= "table" then return nil, err or "noguide" end
  return def.steps
end

local build = {}

build.camp = function(item, name, count, row)
  local places = campPlaces(row)
  if #places == 0 then return nil, "nolocation" end
  local first = places[1]
  local goals = {
    { t = "goto", map = first.map, x = first.x, y = first.y, f = first.f, text = row.where or row.label },
    { t = "kill", target = row.label, npc = row.npc, optional = true, map = first.map, x = first.x, y = first.y, f = first.f },
  }
  local g = collect(item, name, count)
  g.candidates = places
  goals[#goals + 1] = g
  return { { title = ("%s: %s"):format(row.label, row.where or ""), goals = goals, note = confNote(row) } }
end

-- A node area AND a skinning area (row.loop == "skin") are this kind: a collect goal whose spots are the loop's stops
-- in arrow order, walked one after the other (`spread`: the nearest stop not visited lately; after the last, the one visited longest
-- ago, stop 1). The camp kind would aim at a mob's spawns (the Codex); a skinning area is a loop of the data's stops over several kinds of
-- beast, so it is walked like a node loop ("stop N of 6").
PL.MAX_SPOTS = 40          -- a public route or a spawn map: the guide's collect goal walks at most this many of its points (evenly)
build.nodes = function(item, name, count, row)
  local stops = PL.NodeStops(row)
  if #stops == 0 or not row.map then return nil, "nolocation" end
  local spots = {}
  local every = math.max(1, math.ceil(#stops / PL.MAX_SPOTS))
  for i, s in ipairs(stops) do
    if (i - 1) % every == 0 then spots[#spots + 1] = { map = row.map, x = pct(s.x), y = pct(s.y), r = PL.SPOT_RADIUS } end
  end
  local g = collect(item, name, count)
  g.spots, g.spread, g.map, g.x, g.y = spots, true, row.map, spots[1].x, spots[1].y
  local title = row.routeKind and FF.Public and ("%s: %s"):format(row.where or "Farm", FF.Public.Label(row.src or row) or "")
    or ("%s loop"):format(row.where or row.label or "Farm")
  return { { title = title, goals = { g }, note = PL.StopWords(row, name, item) } }
end

build.fishing = function(item, name, count, row)
  if not (row.map and row.x and row.y) then return nil, "nolocation" end
  return { { title = ("Fishing: %s"):format(row.where or row.label), goals = {
    at({ t = "goto", text = row.where or "Fishing" }, row.map, row.x, row.y), collect(item, name, count) }, note = confNote(row) } }
end
build.object = function(item, name, count, row)
  if not (row.map and row.x and row.y) then return nil, "nolocation" end
  return { { title = row.label, goals = { at({ t = "goto", text = row.label }, row.map, row.x, row.y),
    at({ t = "interact", object = row.object, objName = row.label, optional = true }, row.map, row.x, row.y), collect(item, name, count) },
    note = confNote(row) } }
end

build.dungeon = function(item, name, count, row)
  local steps = {}
  local where = row.where or "the dungeon"
  local e, door = row.engineRow, row.door
  if e and e.map and e.x and e.y then
    steps[#steps + 1] = { title = where, goals = { { t = "goto", map = e.map, x = e.x, y = e.y, f = e.f == "e" and "e" or nil, text = where, entrance = true } } }
  elseif door then
    steps[#steps + 1] = { title = where, goals = { at({ t = "goto", text = where, entrance = true }, door.map, door.x, door.y) } }
  end
  local note = ("Inside a dungeon the game tells add-ons nothing of where you are, so this is a run: clear to %s, loot it, leave and reset. "
    .. "The step ticks when %s dies and the item is in your bags. The farm bar counts your entries this hour against the limit."):format(row.label, row.label)
  note = note .. " " .. confNote(row)
  steps[#steps + 1] = { title = ("Run: %s"):format(where), note = note, goals = {
    { t = "kill", target = row.label, npc = row.npc }, collect(item, name, count) } }
  return steps
end

local function withCount(steps, item, count)
  for _, s in ipairs(steps or {}) do
    for _, g in ipairs(s.goals or {}) do
      if g.item == item and (g.t == "buy" or g.t == "collect" or g.t == "craft") then g.count = count end
    end
  end
  return steps
end
build.vendor = function(item, name, count, row)
  local steps, err = engineSteps(item, row)
  if not steps then return nil, err end
  return withCount(steps, item, count)
end
build.craft, build.quest, build.other = build.vendor, build.vendor, build.vendor

build.auction = function(item, name, count, row)
  local PD = Panoply.ProfData
  local ah = PD and PD.NearestAuctioneer and PD.NearestAuctioneer(Panoply.State and Panoply.State.pos)
  local goals = {}
  if ah and ah.map then goals[#goals + 1] = at({ t = "goto", text = "Auction House" }, ah.map, ah.x, ah.y) end
  goals[#goals + 1] = collect(item, name, count)
  local note = "Buy it at the auction house."
  if not ah then note = note .. " " .. (PD and PD.AH_COPY and PD.AH_COPY.guard or "") end
  return { { title = ("Buy %s"):format(name), goals = goals, note = note } }
end

-- The row of a farm guide comes from the one item table (Items.lua FI.PlanRow), never from a second list
function PL.Row(item, key) return FF.Items and FF.Items.PlanRow(item, key) or nil end

-- build(id) for Lookup.RegisterPlanner -> def | nil, reason
function PL.Build(id)
  local item, count, key = PL.Parse(id)
  if not item then return nil, "unknown" end
  local row = PL.Row(item, key)
  if not row then return nil, "nosource" end
  local fn = build[row.kind]
  if not fn then return nil, "noguide" end
  local name = FF.ItemName(item)
  local steps, err = fn(item, name, (count or 0) > 0 and count or nil, row)
  if not steps or #steps == 0 then return nil, err or "noguide" end
  -- the guide's title is the item (the wording table: "Medium Leather", never "Farm: 20 x ..."); `farm` is what the guide window shows
  local spots = steps[1] and steps[1].goals and steps[1].goals[1] and steps[1].goals[1].spots
  return { title = name, steps = steps, category = "Farm", farm = { item = item, count = count, key = key, kind = row.kind, loop = row.loop,
    zone = row.where, units = row.units, minLevel = row.level, maxLevel = row.maxLevel, stops = spots and #spots or nil, what = steps[#steps].note } }
end

function PL:Register()
  local Lk = FF.Lookup()
  if not (Lk and Lk.RegisterPlanner) then return false end
  if self.registeredWith == Lk then return true end
  Lk.RegisterPlanner(PL.KIND, PL.Build)
  self.registeredWith = Lk
  return true
end
PL:Register()   -- at load: before the engine rebuilds saved tabs (its ADDON_LOADED), so a farm tab comes back after /reload
Panoply:On("PLAYER_LOGIN", function() PL:Register() end)

-- Open a farm guide in a tab. Lookup.Guide (the engine's door) first; it asks for the engine's item database even for another
-- module's kind, and that database is not part of Panoply Suite's copy of the engine ("missing"), so then the same steps it takes
-- for a planned kind are taken through the engine's own public calls: Lookup.BuildGuide (a planned kind needs no database),
-- RegisterGuide, and the tab (Engine.GetTabs / OpenTab / CloseTab / MoveTab / SelectTab), a guide already open being reloaded in its
-- own tab. -> guideId | nil, reason
PL.TAB_REASONS = { missing = true, unavailable = true, empty = true, error = true }
-- kind: PL.KIND (the default) or another kind this module registers (Library.lua: "farmlib")
function PL.Open(id, kind)
  kind = kind or PL.KIND
  local p, Lk = FF.PG(), FF.Lookup()
  if not (p and Lk) then return nil, "missing" end
  local gid, err
  if Lk.Guide then
    local ok, a, b = pcall(Lk.Guide, kind, id)
    if ok and a then return a end
    gid, err = nil, ok and b or "error"
    if not PL.TAB_REASONS[err] then return nil, err end
  end
  local E = p.Engine
  if not (Lk.BuildGuide and p.RegisterGuide and type(E) == "table" and E.OpenTab and E.GetTabs) then return nil, err or "missing" end
  if p.IsLoggedIn and not p.IsLoggedIn() then return nil, "login" end
  local okB, def, why = pcall(Lk.BuildGuide, kind, id)
  if not okB or type(def) ~= "table" then return nil, okB and why or "noguide" end
  local okR, reg, regErr = pcall(p.RegisterGuide, def)
  if not (okR and reg) then return nil, okR and regErr or "noguide" end
  gid = def.id
  local tabs = E.GetTabs() or {}
  for i, t in ipairs(tabs) do
    if t.guideId == gid then
      E.CloseTab(i, true)
      local index = E.OpenTab(gid, true)
      if index and index ~= i and E.MoveTab then E.MoveTab(index, i) end
      if not index then return nil, "tabs" end
      return gid
    end
  end
  if E.OpenTab(gid, true) then return gid end
  return nil, "tabs"
end

-- A farm tab saved before a /reload comes back: its guide is built and registered again before the engine reopens the saved tabs
-- at login (the engine's own rebuild of lookup tabs asks for the item database too).
function PL.RestoreTabs()
  local p, Lk = FF.PG(), FF.Lookup()
  if not (p and Lk and Lk.ParseGuideId and Lk.BuildGuide and p.RegisterGuide and p.CharState) then return 0 end
  local okS, s = pcall(p.CharState)
  if not (okS and type(s) == "table") then return 0 end
  local ids = {}
  for _, gid in pairs(type(s.tabs) == "table" and s.tabs or {}) do ids[#ids + 1] = gid end
  ids[#ids + 1] = s.guide
  local n = 0
  for _, gid in ipairs(ids) do
    local kind, id = Lk.ParseGuideId(gid)
    if (kind == PL.KIND or PL.KINDS[kind]) and not (p.Guides and p.Guides.Get and p.Guides.Get(gid)) then
      local ok, def = pcall(Lk.BuildGuide, kind, id)
      if ok and type(def) == "table" and def.id == gid and pcall(p.RegisterGuide, def) then n = n + 1 end
    end
  end
  return n
end
Panoply:On("ADDON_LOADED", function(_, name) if name == ADDON then PL:Register() PL.RestoreTabs() end end)

-- Start farming a row: the guide in the guide window, the session counting. -> guideId | nil, reason (plain words)
-- The reasons are what the Farm page says on screen when a source cannot be a farm guide (PL.Why), in plain words
PL.WORDS = { nolocation = "No spot in our data for this source, so there are no stops to walk.", nosource = "That source is no longer in the list.",
  tabs = "Six guides are open: close one first.", login = "Wait until the game has loaded.", missing = "The guide is not available.",
  noguide = "No farm guide can be made for this source.", unknown = "Unknown item.",
  drop = "A world drop has no fixed spot, so there are no stops to walk. Farm this still counts what you collect.",
  vendor = "A vendor sells this; our data has no place for the vendor, so there are no stops to walk. Farm this still counts what you collect.",
  noid = "This item has no item number in our data yet. Farm this counts it by name; the guide opens once you have looted one.",
  nostops = "This source has no stops in our data. Farm this still counts what you collect." }

-- why the selected source of item e cannot be a farm guide, in plain words, or nil when it can (the Farm page shows it under the sources)
function PL.Why(e, s)
  if not (e and s) then return nil end
  local FI = FF.Items
  if not FI.LearnedID(e) then return PL.WORDS.noid end
  local row = FI.RowOf(e, s)
  if s.type == "drop" then return PL.WORDS.drop end
  if s.type == "vendor" and not (row.map and row.x) and not row.engineRow then return PL.WORDS.vendor end
  if not row.key then return PL.WORDS.nostops end
  if not build[row.kind] then return PL.WORDS.noguide end
  if (row.kind == "nodes" or row.kind == "fishing" or row.kind == "object") and not (row.map and (row.points or row.x)) then return PL.WORDS.nolocation end
  if row.kind == "camp" and not (row.map and (row.points or row.x) or row.npc) then return PL.WORDS.nolocation end
  return nil
end

-- the tabs of the guide engine and the active one, or nil
local function tabs()
  local p = FF.PG()
  local E = p and p.Engine
  if not (type(E) == "table" and E.GetTabs) then return nil end
  local ok, list, active = pcall(E.GetTabs)
  if not ok then return nil end
  return list or {}, active, E
end

-- Close every farm tab but `keep` (quiet: the engine neither keeps it among the closed tabs nor announces it), so finished or stopped farm
-- guides never pile up to the engine's six-guide limit. -> how many were closed
function PL.CloseFarmTabs(keep)
  local list, _, E = tabs()
  if not (list and E.CloseTab) then return 0 end
  local n = 0
  for i = #list, 1, -1 do
    local gid = list[i].guideId
    if PL.IsFarmGuide(gid) and gid ~= keep then
      pcall(E.CloseTab, i, true)
      n = n + 1
    end
  end
  return n
end

-- the leveling step a farm guide of an older version kept (PanoplySuiteCharDB.farmKept: { guideId, step, number, total }); read once by
-- PL.MigrateTabs, never written any more
function PL.Kept()
  local c = Panoply.cdb
  return c and type(c.farmKept) == "table" and c.farmKept or nil
end

-- 0.9.9.9: farming is separate from the guide.
-- Start farming a row: the farm session counting, the loop on the maps and the arrow; NO guide is opened, and the guide's tab and step
-- are never touched (guide on: it stays at its step under the farm; guide off: nothing opens). The farm owns the one arrow while it
-- runs (UI/Arrow.lua Arrow:FarmAim) and hands it back at Stop farming to what had it before: the guide's step, a waypoint, or nothing.
-- What the farm says to do at the stops is kept with the session (st.what, a NEW saved key) for the farm bar. -> true, note | nil, why
-- (note: plain words when there is nothing to walk, e.g. "This source has no stops in our data. Farm this still counts what you collect.")
function PL:Start(item, count, row)
  if not row then return nil, PL.WORDS.nosource end
  count = tonumber(count)
  if count and count < 1 then count = nil end
  if count then FF.SetGoal(item, count) end   -- (the one goals store; a farm with no target saves no goal)
  local S = FF.Session
  if not S then return nil, PL.WORDS.missing end
  local A = Panoply.Arrow
  -- the arrow's owner before farming: a spot picked by hand before Farm this waits under the farm; one picked while farming wins
  local suppress = A and A.HandKey and A:HandKey() or nil
  PL.ReleaseAim()
  if S.on and S.st and FF.PathRecord then FF.PathRecord.Keep(S.st) end   -- the farm it replaces keeps its walked path (opt-in only)
  local st = S:Start(item, count, row, nil)
  if not st then return nil, PL.WORDS.login end
  st.arrowSuppress = suppress
  st.what = PL.StopWords(row, FF.ItemName(item), item)
  -- a node area: build the player's own loop now, in slices; the bar's route and the trail take the built order once it is done
  if FF.GENERATED_LOOPS and row.kind == "nodes" and row.map and row.node and FF.Loop then
    local pts = FF.Loop.Points(row.map, row.node)
    if #pts > 0 then
      FF.Loop.Run(FF.Loop.Job(row.map, pts, nil), function(job)
        local stops = PL.CheckedLoop(row, job)
        if not stops then return end   -- (the route check hides it: the checked route stays)
        FF.loops[row.map .. ":" .. row.node] = stops
        local FI = FF.Items
        local R = FI and FI.BarRoute()
        if R and R.map == row.map and (R.ffKey == row.key or R.routeID == row.key) and #stops >= 2 then
          R.points = {}
          for _, b in ipairs(stops) do R.points[#R.points + 1] = { b.x, b.y } end
          PL.path = nil
          PL.ShowLoop()
        end
      end)
    end
  end
  PL.ShowLoop()
  PL.Track()
  if not PL.Path() and not PL.FixedTarget(st) then return true, PL.WORDS.nostops end
  return true
end

-- A farm with no loop to walk (a camp, a run, a vendor or fishing spot with one place): the arrow points at that one place.
-- The row is read again from the one item table (FI.PlanRow), so a /reload finds the same place. -> map, x, y (0..1), label | nil
function PL.FixedTarget(st)
  if type(st) ~= "table" or not (st.item and st.key) then return nil end
  local row = PL.Row(st.item, st.key)
  if not row then return nil end
  if row.kind == "camp" then
    local p = campPlaces(row)[1]
    if p and p.map then return p.map, p.x / 100, p.y / 100, row.where or row.label end
  end
  local e = row.engineRow
  if row.kind == "dungeon" then
    if e and e.map and e.x and e.y then return e.map, e.x / 100, e.y / 100, row.where end
    if row.door and row.door.map then return row.door.map, row.door.x, row.door.y, row.where end
  end
  if row.map and row.x and row.y then return row.map, row.x, row.y, row.where or row.label end
  return nil
end

-- The loop built at Farm this (Loop.lua, already merged and re-ordered by the route check's fixes) is used only when the route check
-- passes it: a loop of the shipped spawn points only by its verdict (DataCheck.lua DC.ROUTES "loop", walked by
-- tools/check_farm_routes.lua); a loop with nodes of the player's own (which no build has walked) by the rules the game can run itself
-- (sizes, crossing, order, levels; DC.RouteProblems with no walking maps). Otherwise the guide keeps the row's checked route and the
-- reason is logged. -> stops { { x, y } } or nil
function PL.CheckedLoop(row, job)
  local DC = FF.DataCheck
  if not (DC and DC.RouteVerdict and job and job.stops and #job.stops >= 2) then return nil end
  local raw = {}
  for i, s in ipairs(job.raw or job.stops) do raw[i] = { s.x, s.y } end
  local why
  if FF.Loop.Own(job.raw or job.stops) then
    local pts = {}
    for i, s in ipairs(job.stops) do pts[i] = { s.x, s.y } end
    local probs = DC.RouteProblems({ map = row.map, pts = pts, w = job.w, h = job.h, minLevel = row.level, maxLevel = row.maxLevel })
    if #probs == 0 then return job.stops end
    why = probs[1].msg
  else
    local pts, mv
    pts, why, mv = DC.RouteVerdict("loop", row.node, row.map, raw)
    -- (a loop the check MOVED to another zone is not this row's map: the row keeps its own checked route; a row whose own route was
    -- moved already sits on the new zone's map, and its loop is that zone's)
    if pts and mv then pts, why = nil, ("its spawn points are all in %s (moved there by the route check)"):format(tostring(mv.zone)) end
    if pts then
      local out = {}
      for i, p in ipairs(pts) do out[i] = { x = p[1], y = p[2] } end
      return out
    end
  end
  if Panoply.Debug then pcall(Panoply.Debug, Panoply, ("Farm loop hidden (%s:%s): %s"):format(tostring(row.map), tostring(row.node), tostring(why))) end
  return nil
end

-------------------------------------------------------------------------------
-- Farming in the guide window and the farm bar, one wording
-------------------------------------------------------------------------------
-- The four numbers, named the same everywhere: Collected this session, In bags now, Time farming, Pace ("N an hour", or "shows at 5 min"
-- before there is enough data). A typed target only adds the note "Target N: reached at mm:ss. Still farming."; nothing stops.
PL.NUM_WORDS = { got = "Collected this session", bags = "In bags now", time = "Time farming", pace = "Pace" }
-- No stop-by-stop wording and no Next stop button. The stops are numbered marks, not a forced order; the card
-- says where you are against the loop: "On the loop · 140 yd to stop 4" (the next stop ahead in the stored direction), "Off the loop · 85
-- yd back to it", or on another map "Go to the Wetlands loop". Laps are counted by distance along the loop, not by stop numbers.
PL.CARD_WORDS = {
  head = "Farming · %s", headNoStops = "Farming · %s", loop = "%s loop",
  onLoop = "On the loop · %d yd to stop %d.", offLoop = "Off the loop · %d yd back to it.", goLoop = "Go to the %s.",
  onRoute = "On the path · %d yd to stop %d.", offRoute = "Off the path · %d yd back to it.", nearSpot = "%d yd to the nearest spot.", nextSpot = "%d yd to the next spot.", inSpot = "In the spot · %d yd to the next one.", inOnly = "In the spot: farm here.",
  -- (the arrow on the screen says the yards back: the card does not say them twice)
  offLoopNoYd = "Off the loop · the arrow points back to it.",
  lapLine = "%s lap · the loop is %s yd round, %d stops.", lapN = "Lap %d · the loop is %s yd round, %d stops.",
  getThere = "Getting there · walk %d yd from %s to the loop", getThereFly = "Getting there · %d yd from %s to the loop",
  -- (the arrow on the screen says the yards, the card does not)
  getThereNoYd = "Getting there · walk from %s to the loop", getThereFlyNoYd = "Getting there · from %s to the loop",
  target = "Target %d: reached at %s. Still farming.",
  kept = "Stop farming takes you back to leveling, step %d of %d (kept).", keptNone = "Stop farming takes you back to leveling.",
  pace = "%d an hour", paceWait = "shows at 5 min", here = "where you are",
  stopBtn = "Stop farming", mode = "Farming", onLoopShort = "On the loop",
}
PL.LAPS = { "First", "Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh", "Eighth", "Ninth", "Tenth" }

-- the farm guide's loop goal on screen: goal (the collect goal with spots), its step index, its goal index, the guide; nil when the guide
-- on screen is not a farm guide or has no stops (a camp, a run, the auction house)
function PL.LoopGoal()
  local p = FF.PG()
  local E = p and p.Engine
  if not (type(E) == "table" and E.GetGuide and E.GetStepIndex) then return nil end
  local okG, g = pcall(E.GetGuide)
  if not (okG and type(g) == "table" and PL.IsFarmGuide(g.id)) then return nil end
  local okI, i = pcall(E.GetStepIndex)
  local step = okI and i and g.steps and g.steps[i]
  for gi, goal in ipairs(step and step.goals or {}) do
    if type(goal.spots) == "table" and #goal.spots > 0 then return goal, i, gi, g end
  end
  return nil, okI and i or nil, nil, g
end

-- the farm guide on screen (the engine's active tab is one this module made), or nil
function PL.OnScreen()
  local p = FF.PG()
  local E = p and p.Engine
  if not (type(E) == "table" and E.GetGuide) then return nil end
  local ok, g = pcall(E.GetGuide)
  return ok and type(g) == "table" and PL.IsFarmGuide(g.id) and g or nil
end

-------------------------------------------------------------------------------
-- The loop as a path. The stops in their stored order (the bar's route, Items.lua
-- FI.BarRoute: the data's order, or the loop the player's own nodes built), joined by straight lines and closed (the last back to the
-- first). Distances in yards (Compat.MapSize). Nothing here sends or protects anything: it reads the player's place and points the arrow.
-------------------------------------------------------------------------------
PL.SPAWN_DOT_YD = 8       -- a spawn map's points on the world map: a small dot this wide (yards) each
PL.ON_LOOP_YD = 30        -- within this of the path the player is on the loop; further, the arrow takes him to its nearest point
PL.AHEAD_YD = 60          -- on the loop, the arrow aims this far ahead along the stored direction (wrapping last-to-first)
PL.AIM_MOVE_YD = 12       -- the arrow's target is moved only when its aim moved this far (fewer re-plans while you gather in one spot)
-- Every move of the target is a full re-route by the guide's router (and one of our route), so along the loop it
-- moves at most once in PL.AIM_MIN_SECONDS, unless the player came within PL.AIM_NEAR_YD of it (it must stay ahead of him, well
-- outside the router's 8 yd arrival radius, so no arrival chime), the aim jumped PL.AIM_JUMP_YD or more, or the aim changed kind
-- (on the loop, back to it, its start) or map. Measured in the test stand-in, one farm minute: 30 re-routes before, see the report.
PL.AIM_MIN_SECONDS = 5
PL.AIM_NEAR_YD = 20
PL.AIM_JUMP_YD = 100
PL.AIM_NOTE = { straight = "Straight line: no road data here." }
PL.AIM_OWNER = "Panoply Suite farm loop"
-- the loop of the farm session: { key, map, pts = { {x, y} } (0..1), n (stops), X, Y (yards), cum, len } or nil (fewer than 2 stops,
-- no map size)
PL.SPOT_DONE_YD = 25      -- spots: a spot this near is reached; the arrow points at the nearest spot further away
PL.STOP_EVERY_YD = 150    -- a public route's numbered stops: at least this many yards apart (the Farm page's marks, the bar's "stop N")
PL.MAX_MARKS = 12         -- and at most this many on one route (a long route spaces them out further), so the marks stay readable
-- The stops of a route of many points: the first point, then each point a spacing further along it: PL.STOP_EVERY_YD, or the route's
-- length / PL.MAX_MARKS when that is longer (Window.lua numbers the same ones).
-- pieceEnds: { [i] = true } the last point of each piece but the last (the gap after it is not walked). -> { index, ... }
function PL.StopMarks(points, map, pieceEnds)
  local w, h = C.MapSize(map)
  local out = {}
  if not (points and #points > 0) then return out end
  out[1] = 1
  if not (w and h and w > 0 and h > 0) then return out end
  local function leg(i)
    if pieceEnds and pieceEnds[i - 1] then return 0 end
    return math.sqrt(((points[i][1] - points[i - 1][1]) * w) ^ 2 + ((points[i][2] - points[i - 1][2]) * h) ^ 2)
  end
  local total = 0
  for i = 2, #points do total = total + leg(i) end
  local every = math.max(PL.STOP_EVERY_YD, total / PL.MAX_MARKS)
  local acc = 0
  for i = 2, #points do
    acc = acc + leg(i)
    if acc >= every and #out < PL.MAX_MARKS then out[#out + 1] = i acc = 0 end
  end
  return out
end
-- the piece ends of a bar route (R.pieceN: the points in each piece) -> { [i] = true }, or nil for one piece
function PL.PieceEnds(pieceN)
  if type(pieceN) ~= "table" or #pieceN < 2 then return nil end
  local out, acc = {}, 0
  for i = 1, #pieceN - 1 do acc = acc + pieceN[i] out[acc] = true end
  return out
end
function PL.Path()
  local FI = FF.Items
  local R = FI and FI.BarRoute()
  local spots = R and (R.kind == "area" or R.kind == "spawns")
  if not (R and R.map and type(R.points) == "table" and #R.points >= (spots and 1 or 2)) then PL.path = nil return nil end
  -- (a route the route check hides now, kept on the bar from before: no loop is drawn or followed)
  if FI.RouteHidden and (FI.RouteHidden(R.routeID) or FI.RouteHidden(R.ffKey)) then PL.path = nil return nil end
  local P = PL.path
  if P and P.src == R.points and P.map == R.map and P.n == #R.points then return P end
  local w, h = C.MapSize(R.map)
  if not (w and h and w > 0 and h > 0) then PL.path = nil return nil end
  -- closed: a loop of our data (as before), or a public route the guide drew as one looping piece
  local closed = not spots and (R.kind ~= "route" or R.closed == true)
  P = { src = R.points, map = R.map, n = #R.points, pts = {}, X = {}, Y = {}, cum = { 0 }, w = w, h = h, kind = R.kind,
    spots = spots or nil, closed = closed, gap = {} }
  for i, p in ipairs(R.points) do P.pts[i] = { p[1], p[2] } P.X[i], P.Y[i] = p[1] * w, p[2] * h end
  local ends = PL.PieceEnds(R.pieceN) or {}
  if closed then P.X[P.n + 1], P.Y[P.n + 1] = P.X[1], P.Y[1] P.legs = P.n else P.legs = P.n - 1 end
  for k = 1, P.legs do
    if ends[k] then
      P.gap[k] = true                                               -- between two pieces: not walked, no length
      P.cum[k + 1] = P.cum[k]
    else
      P.cum[k + 1] = P.cum[k] + math.sqrt((P.X[k + 1] - P.X[k]) ^ 2 + (P.Y[k + 1] - P.Y[k]) ^ 2)
    end
  end
  P.len = P.cum[P.legs + 1] or 0
  P.key = tostring(R.map) .. ":" .. tostring(R.ffKey or R.routeID or R.key) .. ":" .. P.n .. ":" .. tostring(P.X[1]) .. ":" .. tostring(P.Y[1])
  if R.kind == "route" then P.marks = PL.StopMarks(P.pts, P.map, ends) end
  if R.kind == "area" and type(R.radii) == "table" then
    P.radii = {}
    for i = 1, P.n do P.radii[i] = (R.radii[i] or 0.02) * w end            -- (0..1 of the map's width -> yards)
  end
  if not spots and P.len <= 0 then PL.path = nil return nil end
  PL.path = P
  return P
end
-- the nearest point of the path to (x, y) (0..1 on its map): { d (yd), s (yd along the loop from stop 1), x, y (0..1), k (the leg) }.
-- Spots: the nearest spot further than PL.SPOT_DONE_YD (the nearest of all when every spot is that near), k = its number.
-- The spots visited this round: { [k] = true }, kept with the path they belong to and with the farm session (a /reload keeps them).
function PL.SpotsSeen(P)
  local st = FF.Session and FF.Session.on and FF.Session.st
  local box = st or PL
  local v = box.spotsSeen
  if type(v) ~= "table" or v.key ~= P.key then v = { key = P.key, seen = {} } box.spotsSeen = v end
  return v.seen
end
-- The player at (x, y): a spot whose middle he reached is visited; once every spot is, a new round starts (all but the one he stands at).
function PL.VisitSpot(P, x, y)
  if not P.spots then return end
  local seen = PL.SpotsSeen(P)
  local px, py = x * P.w, y * P.h
  local here
  for k = 1, P.n do
    if math.sqrt((px - P.X[k]) ^ 2 + (py - P.Y[k]) ^ 2) <= PL.SPOT_DONE_YD then seen[k] = true here = k end
  end
  if here then
    for k = 1, P.n do if not seen[k] then return end end
    for k = 1, P.n do seen[k] = k == here or nil end
  end
end
function PL.Locate(P, x, y)
  local px, py = x * P.w, y * P.h
  local best
  if P.spots then
    -- Spots already visited this round are passed over (PL.VisitSpot), so the arrow never bounces between two of them
    local seen = PL.SpotsSeen(P)
    local any
    for k = 1, P.n do
      local d = math.sqrt((px - P.X[k]) ^ 2 + (py - P.Y[k]) ^ 2)
      local c = { d = d, s = 0, x = P.pts[k][1], y = P.pts[k][2], k = k }
      if not any or d < any.d then any = c end
      if d > PL.SPOT_DONE_YD and not seen[k] and (not best or d < best.d) then best = c end
    end
    return best or any
  end
  for k = 1, P.legs do
    if not P.gap[k] then
      local ax, ay, bx, by = P.X[k], P.Y[k], P.X[k + 1], P.Y[k + 1]
      local dx, dy = bx - ax, by - ay
      local L = dx * dx + dy * dy
      local t = L > 0 and math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / L)) or 0
      local qx, qy = ax + t * dx, ay + t * dy
      local d = math.sqrt((px - qx) ^ 2 + (py - qy) ^ 2)
      if not best or d < best.d then best = { d = d, s = P.cum[k] + t * (P.cum[k + 1] - P.cum[k]), x = qx / P.w, y = qy / P.h, k = k } end
    end
  end
  return best
end
-- the point s yards along the loop (any s: it wraps across the last-to-first leg; an open route wraps back to its start)
function PL.Along(P, s)
  if P.len <= 0 then return P.pts[1][1], P.pts[1][2] end
  s = s % P.len
  for k = 1, P.legs do
    if not P.gap[k] and s <= P.cum[k + 1] then
      local L = P.cum[k + 1] - P.cum[k]
      local t = L > 0 and (s - P.cum[k]) / L or 0
      return (P.X[k] + (P.X[k + 1] - P.X[k]) * t) / P.w, (P.Y[k] + (P.Y[k + 1] - P.Y[k]) * t) / P.h
    end
  end
  return P.pts[1][1], P.pts[1][2]
end
-- the next stop ahead of s in the stored direction, and the yards to it along the loop (a public route: its numbered marks)
function PL.StopAhead(P, s)
  if P.len <= 0 then return 1, 0 end
  s = s % P.len
  if P.marks then
    for i, k in ipairs(P.marks) do
      if P.cum[k] > s + 0.5 then return i, P.cum[k] - s end
    end
    return 1, P.len - s
  end
  for k = 2, P.n do
    if P.cum[k] > s + 0.5 then return k, P.cum[k] - s end
  end
  return 1, P.len - s                                             -- past the last stop: stop 1, across the closing leg
end
-- where the player is against the loop: { map, onMap, on, d, s, stop, yards, stops, len, near } or nil with no loop
function PL.Status()
  local P = PL.Path()
  if not P then return nil end
  local out = { map = P.map, stops = P.marks and #P.marks or P.n, len = P.len, spots = P.spots, closed = P.closed, kind = P.kind }
  local m, x, y = C.GetPlayerPos()
  if not (m and x and y) or m ~= P.map then return out end
  local n = PL.Locate(P, x, y)
  out.onMap, out.d, out.s, out.on = true, n.d, n.s, (not P.spots) and n.d <= PL.ON_LOOP_YD
  out.stop, out.yards = PL.StopAhead(P, n.s)
  out.near = n
  if P.spots then
    PL.VisitSpot(P, x, y)
    n = PL.Locate(P, x, y)
    out.d, out.near, out.spotN = n.d, n, P.n
    for k = 1, (P.radii and P.n or 0) do
      if math.sqrt((x * P.w - P.X[k]) ^ 2 + (y * P.h - P.Y[k]) ^ 2) <= P.radii[k] then out.inSpot = k end
    end
    out.anySeen = next(PL.SpotsSeen(P)) ~= nil
  end
  return out
end

-- The trail (UI/Trail.lua, our Map trail): the loop on the world map and the minimap until Stop farming
function PL.ShowLoop()
  local T = Panoply.Trail
  local P = PL.Path()
  if not (T and T.SetLoop) then return false end
  if not P then if T.ClearLoop then T:ClearLoop() end return false end
  if P.kind then
    local R = FF.Items and FF.Items.BarRoute()
    local radii
    if P.kind == "area" and R and type(R.radii) == "table" then
      radii = {}
      for i, r in ipairs(R.radii) do radii[i] = r * P.w end            -- (0..1 of the map's width -> yards)
    end
    return T:SetLoop(P.key, P.map, P.pts, P.kind == "spawns" and PL.SPAWN_DOT_YD or nil,
      { closed = P.closed, pieceEnds = PL.PieceEnds(R and R.pieceN), radii = radii, noLine = P.spots })
  end
  -- (with each stop's area, the same circles as the Farm page, so the world map shows them too)
  return T:SetLoop(P.key, P.map, P.pts, FF.Loop and FF.Loop.CLUSTER_YARDS)
end
function PL.HideLoop()
  local T = Panoply.Trail
  if T and T.ClearLoop then T:ClearLoop() end
  if T then T.loopOnMap = nil end
end

-- The arrow on the path: off the loop, at its nearest point; on it, PL.AHEAD_YD ahead in the stored direction; on another map, the
-- loop's start (its stop 1). 0.9.9.9: the farm OWNS Panoply's one arrow while it runs (UI/Arrow.lua Arrow:FarmAim): the aim is the
-- arrow's target the way a spot picked by hand is, so the guide's router (PanoplyGuide's roads, the same as the leveling guide's) takes
-- the player to it along real roads, never in a straight line over cliffs or water (PLAN 5a). A spot picked by hand WHILE farming wins
-- until it is reached or cleared; one picked before Farm this waits under the farm (st.arrowSuppress). The target moves only when the
-- aim moved PL.AIM_MOVE_YD or more (fewer re-plans while you gather in one spot); each aim's cost is timed (PL.aimCost).
-- Setting farmLoopArrow (account-wide, on unless set to false): off, the farm lets go of the arrow and it is back with its owner.
PL.AIM_LABEL = { on = "On the loop", back = "Back to the loop", start = "The loop's start" }
function PL.ReleaseAim()
  local A = Panoply.Arrow
  if A and A.FarmRelease then A:FarmRelease() end
  PL.aimT, PL.aimAt, PL.aim = nil, nil, nil
end
function PL.AimEnabled() return not (Panoply.db and Panoply.db.farmLoopArrow == false) end
-- the line the farm panel shows under the arrow's words: "Straight line: no road data here." | nil
function PL.AimNote() return PL.aim and PL.aim.straight and PL.AIM_NOTE.straight or nil end
local function clock() local f = _G.debugprofilestop if f then local ok, v = pcall(f) if ok then return v end end return nil end
function PL.Aim(status)
  local S = FF.Session
  local A = Panoply.Arrow
  if not (S and S.on and S.st and PL.AimEnabled() and A and A.FarmAim) then PL.ReleaseAim() return nil end
  local P = PL.Path()
  local map, ax, ay, label, w, h
  if P then
    status = status or PL.Status()
    map, w, h = P.map, P.w, P.h
    if status and status.onMap then
      if status.on and not P.spots then ax, ay = PL.Along(P, status.s + PL.AHEAD_YD) label = PL.AIM_LABEL.on
      else ax, ay = status.near.x, status.near.y label = P.spots and PL.AIM_LABEL.on or PL.AIM_LABEL.back end
      PL.aim = { on = status.on, x = ax, y = ay, d = status.d }
    else
      ax, ay, label = P.pts[1][1], P.pts[1][2], PL.AIM_LABEL.start
      PL.aim = { on = false, x = ax, y = ay, start = true }
    end
  else
    map, ax, ay, label = PL.FixedTarget(S.st)
    if not map then PL.ReleaseAim() return nil end
    w, h = C.MapSize(map)
    PL.aim = { on = false, x = ax, y = ay, fixed = true }
  end
  local t0 = clock()
  local last = PL.aimAt
  local kind = PL.aim.start and "start" or PL.aim.fixed and "fixed" or PL.aim.on and "on" or "back"
  local now = (_G.GetTime and _G.GetTime()) or 0
  local go = not last or last[3] ~= map or last[5] ~= kind or not (w and h) or not A.farm
  if not go then
    local d = math.sqrt(((ax - last[1]) * w) ^ 2 + ((ay - last[2]) * h) ^ 2)
    if d >= PL.AIM_MOVE_YD then
      local pm, px, py = C.GetPlayerPos()
      local near = pm == map and px and math.sqrt(((last[1] - px) * w) ^ 2 + ((last[2] - py) * h) ^ 2) <= PL.AIM_NEAR_YD
      go = d >= PL.AIM_JUMP_YD or near or now - (last[4] or 0) >= PL.AIM_MIN_SECONDS
    end
  end
  if go then
    if A:FarmAim(map, ax, ay, label, S.st.arrowSuppress) then PL.aimAt = { ax, ay, map, now, kind } PL.aimT = true end
  end
  -- (no guide router, or it could not take the point: the arrow goes straight there, and the farm panel says so: PL.AimNote)
  PL.aim.straight = (A.farm and A.farm.routed == false) or nil
  local t1 = clock()
  if t0 and t1 then
    local c = PL.aimCost or { n = 0, ms = 0, max = 0 }
    c.n, c.ms, c.max = c.n + 1, c.ms + (t1 - t0), math.max(c.max, t1 - t0)
    PL.aimCost = c
  end
  return PL.aim
end

-- One second of farming (Session.lua's tick): the loop on the trail, the arrow's aim, and the laps, counted by distance along the loop in
-- the stored direction (a full wrap is a lap; walking back counts back). Kept in the saved session: st.loopS (where on the loop),
-- st.progress (yards walked along it), st.lap, st.stop (the next stop ahead).
PL.JUMP_YD = 120          -- a move further than this along the loop in one second is a jump (a flight, a loading screen): not walked
function PL.Track()
  local S = FF.Session
  local st = S and S.on and S.st
  if not st then return end
  if not PL.Path() then PL.Aim() return end
  PL.ShowLoop()
  local T = Panoply.Trail
  if T and T.LoopTick then T:LoopTick() end
  local status = PL.Status()
  PL.Aim(status)
  if not (status and status.onMap) then return end
  st.stop = status.stop
  if status.on then
    st.arrived = true
    local L = status.len
    if st.loopS then
      local ds = status.s - st.loopS
      if ds > L / 2 then ds = ds - L elseif ds < -L / 2 then ds = ds + L end
      if math.abs(ds) <= PL.JUMP_YD then st.progress = (st.progress or 0) + ds end
    end
    st.loopS = status.s
    st.lap = math.max(1, math.floor((st.progress or 0) / L) + 1)
  end
end

-- the four numbers, and the target note: { got, bags, time, pace, paceGood, target } in the one wording
function PL.Numbers(st)
  local S = FF.Session
  st = st or (S and S.on and S.st) or (S and S.last)
  if not st then return nil end
  local n = S:Numbers(st) or {}
  local got = st.got or 0
  local out = { got = got, bags = st.item and FF.Have(st.item, false) or 0, time = S.Stopwatch(n.elapsed or 0), seconds = n.elapsed or 0 }
  if (n.elapsed or 0) >= S.SETTLE_SECONDS then
    out.pace, out.paceGood, out.perHour = PL.CARD_WORDS.pace:format(math.floor(got / (n.elapsed / 3600))), true, math.floor(got / (n.elapsed / 3600))
  else
    out.pace = PL.CARD_WORDS.paceWait
  end
  if (st.count or 0) > 0 and st.reachedAt then out.target = PL.CARD_WORDS.target:format(st.count, S.Stopwatch(st.reachedAt)) end
  return out
end

-- "1,240"
local function commas(n)
  local s = tostring(math.floor((n or 0) + 0.5))
  return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
PL.Commas = commas
-- where the player is against the loop, in the card's words: "On the loop · 140 yd to stop 4." / "Off the loop · 85 yd back to it." /
-- "Go to the Wetlands loop." (nil with no loop)
function PL.WhereWords(status, label, noYd)
  local W = PL.CARD_WORDS
  if not status then return nil end
  if not status.onMap then return W.goLoop:format(label or "loop") end
  if status.spots then
    local d = math.floor((status.d or 0) + 0.5)
    if status.inSpot and status.spotN == 1 then return W.inOnly end
    if status.inSpot and status.near and status.near.k ~= status.inSpot then return W.inSpot:format(d) end
    return (status.anySeen and W.nextSpot or W.nearSpot):format(d)
  end
  local open = status.kind == "route" and not status.closed
  if status.on then return (open and W.onRoute or W.onLoop):format(math.floor(status.yards + 0.5), status.stop) end
  if noYd then return W.offLoopNoYd end
  return (open and W.offRoute or W.offLoop):format(math.floor(status.d + 0.5))
end
-- the lap line: "Second lap · the loop is 1,240 yd round, 6 stops."
function PL.LapWords(lap, status)
  local W = PL.CARD_WORDS
  lap = lap or 1
  if PL.LAPS[lap] then return W.lapLine:format(PL.LAPS[lap], commas(status.len), status.stops) end
  return W.lapN:format(lap, commas(status.len), status.stops)
end

-- what farming says in the guide window (and, shortened, in the farm bar), or nil when no farm guide is on screen:
-- { head, title, what, nums = { { value, name }, ... }, paceGood, getThere, nextLine, target, kept, stop, stops, loop, on, where }
function PL.Card()
  local g = PL.OnScreen()
  if not g then return nil end
  local W = PL.CARD_WORDS
  local farm = type(g.farm) == "table" and g.farm or {}
  local S = FF.Session
  local st = S and S.on and S.st or nil
  local nums = PL.Numbers(st) or { got = 0, bags = 0, time = S and S.Stopwatch(0) or "0:00", pace = W.paceWait }
  local card = { title = g.title or "", paceGood = nums.paceGood, target = nums.target, nums = {
    { tostring(nums.got), PL.NUM_WORDS.got }, { tostring(nums.bags), PL.NUM_WORDS.bags }, { nums.time, PL.NUM_WORDS.time }, { nums.pace, PL.NUM_WORDS.pace } } }
  local kept = PL.Kept()
  card.kept = (kept and kept.number and kept.total) and W.kept:format(kept.number, kept.total) or W.keptNone
  local step = g.steps and g.steps[1]
  local what = farm.what or (step and step.note) or ""
  local status = (PL.LoopGoal() ~= nil) and PL.Status() or nil
  if not status then
    card.head = W.headNoStops:format(step and step.title or (farm.zone or ""))
    card.what = what
    return card
  end
  card.loop = W.loop:format(farm.zone or (step and step.title) or "")
  card.head = W.head:format(card.loop)
  card.stops, card.stop, card.on = status.stops, status.stop, status.on
  local A0 = Panoply.Arrow
  local arrowShown = A0 and A0.frame and A0.frame:IsShown() and A0.last and A0.last.target and true or false
  card.where = PL.WhereWords(status, card.loop, arrowShown)
  card.what = card.where .. (what ~= "" and (" " .. what) or "")
  -- getting there: another map, before the loop is first reached (the arrow's distance: one distance, no trip time beside it)
  if st and not st.arrived and not status.onMap then
    local A = Panoply.Arrow and Panoply.Arrow.last
    local d = A and A.target and A.yards
    local whereNow = Panoply.State and (Panoply.State.subzone ~= "" and Panoply.State.subzone or Panoply.State.zone) or nil
    local R = Panoply.Route and Panoply.Route.current
    local walk = true
    for _, leg in ipairs(R and R.legs or {}) do if leg.kind ~= "walk" then walk = false end end
    local screenArrow = Panoply.Arrow and Panoply.Arrow.frame and Panoply.Arrow.frame:IsShown() and A and A.target
    if screenArrow or not d then card.getThere = (walk and W.getThereNoYd or W.getThereFlyNoYd):format(whereNow or W.here)
    else card.getThere = (walk and W.getThere or W.getThereFly):format(math.floor(d + 0.5), whereNow or W.here) end
  end
  card.nextLine = PL.LapWords(st and st.lap or 1, status)
  return card
end

PL.WORDS.farming = "Farming until you press Stop farming."

-- Back to the kept leveling step: its tab is selected (Engine.SelectTab, one click; never the guide-source switch PS:SetSource, which opens
-- the SUGGESTED guide, not the kept step), then every farm tab is closed quietly. A kept guide whose tab was closed meanwhile is opened
-- again (the engine brings a closed tab back at the step it was on). -> true when the kept guide is on screen
function PL.BackToLeveling()
  local list, _, E = tabs()
  if not list then return false end
  local kept = PL.Kept()
  local idx
  for i, t in ipairs(list) do if kept and t.guideId == kept.guideId then idx = i end end
  if idx and E.SelectTab then pcall(E.SelectTab, idx)
  elseif kept and E.OpenTab then pcall(E.OpenTab, kept.guideId, true) end
  PL.CloseFarmTabs()
  local PE = Panoply.PanoplyGuideEngine
  if PE and PE.Active and PE:Active() then PE.stale = true PE:Sync("farm") PE:SyncRoute("replan") end
  local ok, g = pcall(E.GetGuide)
  return ok and type(g) == "table" and kept ~= nil and g.id == kept.guideId or false
end

-- a farm guide that ran out of steps (a tab an older version saved, with a count): closed quietly, and the kept leveling step comes back
function PL.Finished(gid)
  if not PL.IsFarmGuide(gid) then return false end
  return PL.BackToLeveling()
end

-- Stop farming (the farm bar's button): one click. The session stops and is kept in the farm history (listed under Recent farm sessions on
-- the Farm page), the farm lets go of the arrow (it is back with its owner from before: the guide's step, a waypoint, or nothing), the
-- loop leaves the maps, and the "Farming stopped" summary says what the session made:
--   "Medium Leather: 21 this session · 27 in bags · 41:10 · 31 an hour. Saved under Recent farm sessions on the Farm page."
-- 0.9.9.9: the guide is never touched: on, it is still at the step it was on; off, nothing opens.
-- (a session under a minute is not kept in the history, H.MIN_SECONDS, and the summary does not say it was saved). -> head, body
PL.STOP_WORDS = { head = "Farming stopped", title = "%s: %d this session", rest = "%d in bags · %s", pace = " · %s",
  saved = " Saved under Recent farm sessions on the Farm page." }
function PL:StopFarming()
  local S, H, FI = FF.Session, FF.History, FF.Items
  local st = S and S.on and S.st or nil
  local nums = st and PL.Numbers(st)
  local R = FI and FI.BarRoute()
  local name = (st and st.item and FF.ItemName(st.item)) or (R and R.name) or "Farming"
  local before = H and #H.List() or 0
  PL.ReleaseAim()
  PL.HideLoop()
  if S and S.on then S:Stop() end
  local saved = H and #H.List() > before
  if S and S.frame then S.frame:Hide() end   -- the farm bar goes with farming (the summary says what it made)
  local title, rest
  if nums then
    title = PL.STOP_WORDS.title:format(name, nums.got)
    rest = PL.STOP_WORDS.rest:format(nums.bags, nums.time) .. (nums.paceGood and PL.STOP_WORDS.pace:format(nums.pace) or "") .. "."
      .. (saved and PL.STOP_WORDS.saved or "")
  else
    title, rest = name, ""
  end
  local body = title .. (rest ~= "" and (" · " .. rest) or "")
  PL.lastStop = { head = PL.STOP_WORDS.head, title = title, rest = rest, body = body }
  if S and S.ShowStopped then S:ShowStopped(PL.STOP_WORDS.head, title, rest) end
  Panoply:Print(PL.STOP_WORDS.head .. ". " .. body)
  return PL.STOP_WORDS.head, body
end

-- However a session ends (Stop farming, a new Farm this, a plan), the farm lets go of the arrow and the loop leaves the maps
Panoply:Listen("FARM_SESSION_CHANGED", function()
  local S = FF.Session
  if not (S and S.on) then PL.ReleaseAim() PL.HideLoop() end
end)

-- 0.9.9.9: a farm GUIDE an older version left open (0.9.9.8.x made every farm a guide tab) is closed once, quietly, and the leveling
-- step it kept (PanoplySuiteCharDB.farmKept) comes back on screen, so farming and the guide are apart from the first login on. The farm
-- session itself carries on (Engine/Session.lua FR:Restore) with the farm bar. -> how many farm tabs were closed
-- The guide may not have reopened its saved tabs yet when this first runs (they come back at its own login):
-- with no farm tab open while its saved tabs still hold one, nothing is decided and the kept step stays; it runs again when the guide's
-- tabs change. The kept step is cleared only when a farm tab was really closed.
local function savedFarmTab()
  local p = FF.PG()
  if not (p and p.CharState) then return false end
  local ok, s = pcall(p.CharState)
  if not (ok and type(s) == "table") then return false end
  for _, gid in pairs(type(s.tabs) == "table" and s.tabs or {}) do if PL.IsFarmGuide(gid) then return true end end
  return PL.IsFarmGuide(s.guide) == true
end
function PL.MigrateTabs()
  if PL.migrated then return 0 end
  local list = tabs()
  if not list then return 0 end
  local n = 0
  for _, t in ipairs(list) do if PL.IsFarmGuide(t.guideId) then n = n + 1 end end
  if n > 0 then
    PL.migrated = true   -- (first: closing the tabs fires the guide's tab messages, which call this again)
    PL.BackToLeveling()
    local c = Panoply.cdb
    if c then c.farmKept = nil end
    return n
  end
  if not savedFarmTab() then PL.migrated = true end
  return 0
end
local function migrate()
  local ok, err = pcall(PL.MigrateTabs)
  if not ok then Panoply:Debug("farm tabs:", err) end
end
local hookedOn
function PL.HookTabs()
  local p = FF.PG()
  if not (p and p.On) or hookedOn == p then return end
  hookedOn = p
  for _, msg in ipairs({ "TABS_CHANGED", "GUIDE_CHANGED", "GUIDES_REGISTERED" }) do
    p.On(msg, function() if not PL.migrated then migrate() end end)
  end
end
Panoply:On("PLAYER_ENTERING_WORLD", function() PL.HookTabs() migrate() end)
