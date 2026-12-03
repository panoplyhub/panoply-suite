-- Farm Finder: the Route Library. Ready-made farming guides,
-- free, with no lock, grouped by what they are for:
--   herb   herb loops by skill band          ore        ore loops by skill band
--   cloth  cloth camps                       elemental  elemental camps
--   prep   raid night: the herbs for a few potions or flasks
-- The guides are data (PanoplySuiteQuestData.FarmLibrary, written by tools/build_farm_library.lua from the open Classic 1.12 world
-- database only: spawn points, the items' mob camps, the Alchemy recipes). Nothing is copied from anywhere else and no place is made up.
-- They are Classic guides. On WoW Forever (where the guide engine runs) Classic's places are NOT used (Lib.CLASSIC_ON_FOREVER is false:
-- the brief allows WoW Forever guides only from our own recordings, and the repository has none). There the library offers only the
-- herb and ore loops the player can make from nodes they gathered themselves (at least Lib.MIN_OWN on that map, built by Loop.lua,
-- "measured by you"); the camps and raid night prep stay Classic only, and with no own loop the page says why (Lib.FOREVER_GAP).
-- A guide opens in the guide window as the guide kind "farmlib" (PanoplyGuide.Lookup.RegisterPlanner, the same door as the "farm" kind,
-- Planner.lua): the arrow, the goal counter "N x item", and for a single-item guide the session panel.
--   loop   one collect goal whose spots are the loop's stops in order (the engine walks them one after another: `spread`)
--   camp   go to the camp, kill its mobs, and a collect goal whose candidates are the camp's places (the engine's farm-spot goal)
--   prep   one loop step for each herb of the recipe, for Lib's crafts; what else the recipe needs is in the first step's note
-- Lib.ForItem(item) names the library guides that collect an item: the Farm page and the profession plan's farm steps show them.
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local PL = FF.Planner
local Lib = {}
FF.Library = Lib

Lib.KIND = "farmlib"
PL.KINDS[Lib.KIND] = true
Lib.BUCKETS = {
  { key = "herb", title = "Herb loops" }, { key = "ore", title = "Ore loops" }, { key = "cloth", title = "Cloth camps" },
  { key = "elemental", title = "Elemental camps" }, { key = "prep", title = "Raid night prep" },
}
-- Hide the ready-made farm guides until their data checks out: the library is not shown on the
-- Farm page, in the guide picker or in the profession plan. Its code and data stay, and its own calls below still work; true shows it.
Lib.SHOWN = false
function Lib.Visible() return Lib.SHOWN == true end
Lib.CLASSIC_ON_FOREVER = false   -- true would show the Classic guides on WoW Forever too, labelled "Classic's old data"
Lib.MIN_OWN = 8                  -- own nodes of a kind on a map before an own loop is offered on WoW Forever
Lib.FOREVER_GAP = "Ready-made farming guides on WoW Forever are made only from places recorded on WoW Forever, and we have none yet. "
  .. "Gather herbs or ore: once you know " .. Lib.MIN_OWN .. " nodes of one kind in a zone, a loop through them shows up here."
Lib.NO_DATA = "The farming guides are not loaded (Panoply Suite's quest data is off)."
Lib.RUN_SPEED = 7.0   -- yards a second on foot (Engine/Nav.lua Nav.RUN_SPEED); a lap's time is shown on foot only

local floor, ceil = math.floor, math.ceil

function Lib.Data()
  local DB = rawget(_G, "PanoplySuiteQuestData")
  local D = type(DB) == "table" and DB.FarmLibrary or nil
  if type(D) ~= "table" or type(D.guides) ~= "table" then return nil, Lib.NO_DATA end
  return D
end

-- "classic": the library's own places; "own": WoW Forever, only loops from the player's own nodes
function Lib.Mode()
  if C.Flavor() == "forever" and not Lib.CLASSIC_ON_FOREVER then return "own" end
  return "classic"
end

-- WoW Forever: the player's own nodes of a loop's kind on its map, and the loop through them (built once per count, Loop.lua)
Lib.own = {}
function Lib.OwnPoints(g)
  local out = {}
  if not (FF.Loop and g.map and g.node) then return out end
  for _, pt in ipairs(FF.Loop.Points(g.map, g.node)) do if pt.own then out[#out + 1] = pt end end
  return out
end
function Lib.OwnLoop(g)
  local pts = Lib.OwnPoints(g)
  if #pts < Lib.MIN_OWN then return nil, #pts end
  local key = g.map .. ":" .. g.node
  local hit = Lib.own[key]
  if hit and hit.n == #pts then return hit.stops, #pts, hit.length end
  local job = FF.Loop.Job(g.map, pts, nil)
  local guard = 0
  while not job:Step(1e6) and guard < 1000 do guard = guard + 1 end
  if not job:Done() then return nil, #pts end
  Lib.own[key] = { n = #pts, stops = job.stops, length = job.length }
  return job.stops, #pts, job.length
end
-- the guides this mode offers
function Lib.Offered(g)
  if Lib.Mode() == "classic" then return true end
  return g.kind == "loop" and (Lib.OwnLoop(g)) ~= nil
end

function Lib.Guide(id)
  local D = Lib.Data()
  if not D then return nil end
  if not Lib.byId or Lib.byIdOf ~= D then
    Lib.byId, Lib.byIdOf = {}, D
    for _, g in ipairs(D.guides) do if type(g) == "table" and type(g.id) == "string" then Lib.byId[g.id] = g end end
  end
  return Lib.byId[id]
end

function Lib.Name(id)
  local D = Lib.Data()
  local n = FF.ItemName(id)
  if (not n or n == "" or n:find("^item:")) and D and D.names then n = D.names[id] or n end
  return n or ("item " .. tostring(id))
end

-- the stops of a guide (0..1): the library's own, or on WoW Forever the loop through the player's own nodes
function Lib.Stops(g)
  if Lib.Mode() == "own" then
    if g.kind ~= "loop" then return {} end
    return (Lib.OwnLoop(g)) or {}
  end
  local out = {}
  local s = type(g.stops) == "string" and g.stops or ""
  for i = 1, #s - 5, 6 do
    local x, y = tonumber(s:sub(i, i + 2), 16), tonumber(s:sub(i + 3, i + 5), 16)
    if x and y then out[#out + 1] = { x = x / 4095, y = y / 4095 } end
  end
  return out
end

local function level() return (Panoply.State and Panoply.State.level) or (_G.UnitLevel and UnitLevel("player")) or 1 end
local function skillOf(prof)
  local PR = Panoply.Professions
  return PR and PR.CurrentSkill and PR:CurrentSkill(prof) or nil
end

-- can this character do it now: true, or false and why (plain words)
function Lib.Can(g)
  if g.kind == "loop" then
    local s = skillOf(g.prof)
    if not s then return false, "Requires " .. g.prof end
    if s < (g.skill or 0) then return false, ("Needs %s %d, you have %d"):format(g.prof, g.skill or 0, s) end
    if (g.minLevel or 1) > level() + 5 then return false, "Zone level " .. tostring(g.minLevel) end
  elseif g.kind == "camp" then
    if (g.minLevel or 1) > level() + 3 then return false, "Requires level " .. tostring(g.minLevel) end
  end
  return true
end

-- one line about a guide
function Lib.Line(g)
  if g.kind == "loop" and Lib.Mode() == "own" then
    local stops, n, len = Lib.OwnLoop(g)
    return ("%s, from %d nodes you gathered here: %d stops, about %d yards around. Measured by you."):format(g.prof, n or 0, stops and #stops or 0,
      math.floor((len or 0) + 0.5))
  elseif g.kind == "loop" then
    local D = Lib.Data()
    local band = D and D.bands and D.bands[g.band]
    local stops = #Lib.Stops(g)
    return ("%s, %s. %d stops, about %d yards around (about %d min a lap on foot). Classic's old data."):format(g.prof,
      band and band[3] or ("skill " .. tostring(g.skill)), stops, g.length or 0, ceil((g.length or 0) / Lib.RUN_SPEED / 60))
  elseif g.kind == "camp" then
    local mobs = table.concat(g.units or {}, ", ")
    return ("%s. Level %d and up. About %s%% a kill (Classic's old data)."):format(mobs ~= "" and mobs or "The camp's mobs", g.minLevel or 1,
      ("%.3g"):format((g.perKill or 0) * 100))
  elseif g.kind == "prep" then
    local t = {}
    for _, p in ipairs(g.parts or {}) do t[#t + 1] = ("%d x %s"):format(p.count, Lib.Name(p.item)) end
    return ("Herbs: %s."):format(table.concat(t, ", "))
  end
  return ""
end

-- the buckets with their guides: { { key, title, guides = { { id, title, line, can, why } } } } | nil, why
function Lib.List()
  local D, why = Lib.Data()
  if not D then return nil, why end
  local out, at = {}, {}
  for _, b in ipairs(Lib.BUCKETS) do
    local e = { key = b.key, title = b.title, guides = {} }
    out[#out + 1] = e
    at[b.key] = e
  end
  for _, g in ipairs(D.guides) do
    local e = type(g) == "table" and at[g.bucket]
    if e and Lib.Offered(g) then
      local can, whyNot = Lib.Can(g)
      e.guides[#e.guides + 1] = { id = g.id, title = g.title, line = Lib.Line(g), can = can, why = whyNot, guide = g }
    end
  end
  local keep = {}
  for _, e in ipairs(out) do if #e.guides > 0 then keep[#keep + 1] = e end end
  if #keep == 0 and Lib.Mode() == "own" then return nil, Lib.FOREVER_GAP end
  return keep
end

-- the library guides that collect an item: { guide, ... } (loops of a node that gives it, camps of it). While the library is hidden
-- (Lib.SHOWN) this is empty for every caller (the profession plan's farm steps name none), unless all = true (its own tests).
function Lib.ForItem(item, all)
  item = tonumber(item)
  local D = Lib.Data()
  local out = {}
  if not (D and item) then return out end
  if not all and not Lib.Visible() then return out end
  for _, g in ipairs(D.guides) do
    if type(g) == "table" then
      local hit = g.kind == "camp" and g.item == item
      if g.kind == "loop" then for _, o in ipairs(g.items or {}) do if o == item then hit = true break end end end
      if hit and Lib.Offered(g) then out[#out + 1] = g end   -- (asked only for a guide of this item: an own loop is worked out here)
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- The guide kind "farmlib"
-------------------------------------------------------------------------------
local function pct(v) return v and floor(v * 10000 + 0.5) / 100 or nil end
local function collect(item, count) return { t = "collect", item = item, itemName = Lib.Name(item), count = count } end

function Lib.LoopStep(g, item, count, extra)
  local stops = Lib.Stops(g)
  if #stops == 0 then return nil end
  local spots = {}
  for _, s in ipairs(stops) do spots[#spots + 1] = { map = g.map, x = pct(s.x), y = pct(s.y), r = PL.SPOT_RADIUS } end
  local goal = collect(item, count)
  goal.spots, goal.spread, goal.map, goal.x, goal.y = spots, true, g.map, spots[1].x, spots[1].y
  local own = Lib.Mode() == "own"
  local ownLen = own and select(3, Lib.OwnLoop(g)) or nil
  local note = ("%s loop of %d stops in %s, about %d yards around. Nodes come back at other points of the same area, so keep walking the loop. "
    .. "Numbers: %s."):format(g.node, #spots, g.zone, math.floor((own and ownLen or g.length or 0) + 0.5), own and "measured by you" or "Classic's old data")
  if extra then note = extra .. " " .. note end
  return { title = ("%s: %s"):format(g.node, g.zone), goals = { goal }, note = note }
end

function Lib.CampStep(g, count)
  local pts = Lib.Stops(g)
  if #pts == 0 then return nil end
  local lvl = { g.minLevel or 1, g.minLevel or 1 }
  local places = {}
  for _, p in ipairs(pts) do places[#places + 1] = { map = g.map, x = pct(p.x), y = pct(p.y), lvl = lvl, rate = g.perKill } end
  local first = places[1]
  local target = g.units and g.units[1] or g.zone
  local goal = collect(g.item, count)
  goal.candidates = places
  return { title = ("%s: %s"):format(target, g.zone), note = ("Mobs here: %s. Drop chance about %s%% a kill (Classic's old data)."):format(
    table.concat(g.units or {}, ", "), ("%.3g"):format((g.perKill or 0) * 100)), goals = {
    { t = "goto", map = first.map, x = first.x, y = first.y, text = g.zone },
    { t = "kill", target = target, optional = true, map = first.map, x = first.x, y = first.y },
    goal } }
end

-- build(id) for Lookup.RegisterPlanner -> def | nil, reason
function Lib.Build(id)
  local g = Lib.Guide(id)
  if not g then return nil, "nosource" end
  if not Lib.Offered(g) then return nil, "nolocation" end
  local steps = {}
  if g.kind == "loop" then
    local item = g.items and g.items[1]
    local s = item and Lib.LoopStep(g, item, FF.StackSize(item))
    if s then steps[1] = s end
  elseif g.kind == "camp" then
    local s = Lib.CampStep(g, FF.StackSize(g.item))
    if s then steps[1] = s end
  elseif g.kind == "prep" then
    local also
    if g.other and #g.other > 0 then
      local t = {}
      for _, o in ipairs(g.other) do t[#t + 1] = ("%d x %s"):format(o.count, Lib.Name(o.item)) end
      also = ("For %d x %s you also need %s: buy or make those."):format(g.crafts or 1, g.itemName or "it", table.concat(t, ", "))
    end
    for i, p in ipairs(g.parts or {}) do
      local loop = Lib.Guide(p.loop)
      local s = loop and Lib.LoopStep(loop, p.item, p.count, i == 1 and also or nil)
      if s then steps[#steps + 1] = s end
    end
  end
  if #steps == 0 then return nil, "nolocation" end
  return { title = g.title, steps = steps, category = "Farm", farmlib = { id = id, kind = g.kind } }
end

function Lib:Register()
  local Lk = FF.Lookup()
  if not (Lk and Lk.RegisterPlanner) then return false end
  if self.registeredWith == Lk then return true end
  Lk.RegisterPlanner(Lib.KIND, Lib.Build)
  self.registeredWith = Lk
  return true
end
Lib:Register()
Panoply:On("PLAYER_LOGIN", function() Lib:Register() end)

-- Open a library guide in the guide window -> guideId | nil, why (plain words). A one-item guide also sets the goal and starts the
-- session panel, as Farm this does.
function Lib:Open(id)
  local g = Lib.Guide(id)
  if not g then return nil, select(2, Lib.Data()) or PL.WORDS.nosource end
  if not Lib.Offered(g) then return nil, Lib.FOREVER_GAP end
  if not self:Register() then return nil, PL.WORDS.missing end
  local gid, err = PL.Open(id, Lib.KIND)
  if not gid then return nil, PL.WORDS[err or "noguide"] or tostring(err) end
  local item = (g.kind == "loop" and g.items and g.items[1]) or (g.kind == "camp" and g.item) or nil
  if item and FF.Session then
    local count = FF.StackSize(item)
    FF.SetGoal(item, count)
    FF.Session:Start(item, count, { key = (g.kind == "loop" and ("nodes:%s:%d"):format(g.node, g.map)) or g.source, kind = g.kind == "loop" and "nodes" or "camp",
      where = g.zone, label = g.node or g.title }, gid)
  end
  return gid
end

-- The guide picker's entry (UI/Menu.lua Guide.PickerItems): the library opens on the Farm page
Lib.PICKER_VALUE = "panoply:farm-library"
function Lib.PickerItem()
  if not Lib.Visible() then return nil end   -- hidden (Lib.SHOWN)
  if not Lib.List() then return nil end   -- only when there is a guide to offer here (on WoW Forever: an own loop)
  return { value = Lib.PICKER_VALUE, text = "Farming guides (Route Library)",
    tip = "Ready-made herb and ore loops, cloth and elemental camps and raid night prep. Opens the Farm page; your levelling guide stays as it is." }
end
function Lib.ShowPage()
  FF.item, FF.count, FF.from = nil, nil, nil   -- the library is what the page shows with no item picked
  local M = Panoply.Menu
  if M and M.Open then pcall(M.Open, M, "farm") end
  Panoply:Fire("FARM_ITEM_CHANGED")
  return true
end
