-- Farm Finder: start from an item, see every place it comes from ranked by
-- time and gold, pick one, and a farm guide opens in the guide window with a goal counter and a session panel. Free, no lock.
-- This file holds the numbers: the sources of an item, the one farm-time estimate, the confidence of each number, the goals and the
-- farm log's saved tables. Log.lua records, Loop.lua builds node loops, Planner.lua makes the farm guide, Session.lua is the session
-- panel, Page.lua the Farm page and Tooltip.lua the tooltip line.
--
-- Where every number comes from (nothing is guessed or copied from anywhere else):
--   sources           the guide engine's ranking (PanoplyGuide.Lookup.Sources: vendors, drops, objects, crafts, quests), and Panoply's own
--                     profession data (Panoply.ProfData: an item's mob camps `farm`, the Mining and Herbalism nodes and their zones),
--                     both built from the open Classic 1.12 database already in the repo (GPL, NOTICE.md), and the player's own farm log
--   drop chance       that data ("Classic's old data"), replaced by the player's own drops per kill once MEASURE_KILLS kills are logged
--   time per kill     the engine's kill pace by mob level (Lookup.KillSeconds: the same numbers its farm spots use), replaced by the
--                     player's own pace once MEASURE_KILLS kills are logged
--   nodes             Professions' SECONDS_PER_NODE and UNITS_PER_NODE below, replaced by the player's own once MEASURE_NODES visits
--   prices            Panoply.Prices only (your price, own scan, the price file, a loaded auction add-on, vendor); nothing else
-- The one farm-time estimate (FF.Estimate) is also what the profession planner's "Cheapest" weighting reads for its own mining time
-- (Engine/Professions.lua, FF.SecondsPerUnit) and what the auction-buy check's rule is held against: a farm of LONG_FARM kills or loots
-- or more (the guide engine's AuctionBuys.LONG_FARM, the same count by the same formula) is worth a trip to the auction house.
-- Confidence words, exactly these three: "measured by you", "old Classic data", "estimate".
-- Farming covers WoW Forever only:
--   * a number the player sees is the player's own (their farm log, their kept sessions) or the old Classic data's "where it drops
--     and about how often", labelled "old Classic data, may differ here". No time and no gold an hour is ever shown from a guess:
--     gold an hour and time come only from the player's own measured sessions (History.lua H.Rate). The estimate below stays for
--     the profession planner's Cheapest weighting and the auction-buy check, which never show it as a time.
--   * a rate the player measured is "x of n kills (p%, roughly lo-hi%)", the range a Wilson 95% interval (FF.RateWords)
--   * value is the one price rule (Value.lua), the same as Panoply Hub's
--   * (the old Farm page that grouped these rows by kind is retired; the rows feed the item table, Items.lua FI.Extras)
-- Saved data, NEW per-character fields only (nothing renamed, moved or cleared; gatherLog is read, never written here):
--   PanoplySuiteCharDB.farmLog   = { v = 1, mobs, loose, nodes, areas, dungeons, pace }   (Log.lua writes it)
--   PanoplySuiteCharDB.farmGoals = { { item, n, bank, t }, ... }                           "have N of item", one or many
-- Per character, so it never depends on the realm's name (WoW Forever names none to add-ons).
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = {}
Panoply.FarmFinder = FF

local floor, ceil, max, min, sort = math.floor, math.ceil, math.max, math.min, table.sort

FF.CONF = { measured = "measured by you", classic = "old Classic data", estimate = "estimate" }
FF.OLD_NOTE = "old Classic data, may differ here"
FF.HIGH_RATE_NOTE = "A high rate in the old data: it may count only corpses that had loot."
FF.SUGGEST_MIN = 2           -- letters typed before the Farm page's search lists anything (Items.lua FI.Search)
FF.Z = 1.96                  -- the Wilson interval's z: 95%
FF.MEASURE_KILLS = 20        -- kills of one mob before its drop rate and pace are the player's own
FF.MEASURE_NODES = 10        -- visits of one node kind before its yield is the player's own
FF.UNITS_PER_NODE = 2        -- items one node gives (Engine/Professions.lua counts SECONDS_PER_NODE / 2 per ore: the same)
FF.DEFAULT_SECONDS_PER_NODE = 50   -- used only when the profession planner is not loaded (its SECONDS_PER_NODE)
FF.DEFAULT_LONG_FARM = 20    -- used only when the guide engine is not loaded (its AuctionBuys.LONG_FARM)
FF.DEFAULT_STACK = 20
-- Dungeon entries an hour, as data (a hotfix is a change here only). WoW Forever: 5 an hour since the November 2026 hotfix (launched
-- at 10). Internal source: Wowhead news "Maximum dungeons per hour reduced in WoW Forever hotfix" (sad-farming-overhaul.md F12).
FF.HOURLY_CAP = 5

Panoply.defaults.account.showFarmTip = true

function FF.Enabled() return true end
function FF.TipOn() return Panoply.db ~= nil and Panoply.db.showFarmTip ~= false end

-------------------------------------------------------------------------------
-- The guide engine (PanoplyGuide), when it runs: its Lookup, Codex and AuctionBuys. Nil otherwise (tests without it, a failed load).
-------------------------------------------------------------------------------
function FF.PG()
  local p = rawget(_G, "PanoplyGuide")
  return type(p) == "table" and p or nil
end
function FF.Lookup()
  local p = FF.PG()
  return p and type(p.Lookup) == "table" and p.Lookup or nil
end
-- the engine's Codex, loaded (load = true lets this call load it, as Lookup.Guide does; never from a tooltip or in a fight)
function FF.Codex(load)
  local p = FF.PG()
  local X = p and p.Codex
  if type(X) ~= "table" then return nil end
  if X.IsLoaded and X.IsLoaded() then return X end
  if load and X.Load and not C.InCombat() then
    local ok, done = pcall(X.Load)
    if ok and done then return X end
  end
  return nil
end

-------------------------------------------------------------------------------
-- Saved tables (new fields under PanoplySuiteCharDB)
-------------------------------------------------------------------------------
function FF.Log(make)
  local c = Panoply.cdb
  if not c then return nil end
  if type(c.farmLog) ~= "table" then
    if not make then return nil end
    c.farmLog = { v = 1 }
  end
  local L = c.farmLog
  if make then
    for _, k in ipairs({ "mobs", "loose", "nodes", "areas", "dungeons", "pace" }) do if type(L[k]) ~= "table" then L[k] = {} end end
  end
  return L
end

function FF.Goals()
  local c = Panoply.cdb
  if not c then return {} end
  if type(c.farmGoals) ~= "table" then c.farmGoals = {} end
  return c.farmGoals
end

function FF.Goal(item)
  for i, g in ipairs(FF.Goals()) do if g.item == item then return g, i end end
  return nil
end

-- "have N of item": set, change or (n <= 0) remove. bank: the bank counts too.
function FF.SetGoal(item, n, bank)
  item, n = tonumber(item), tonumber(n)
  if not item then return nil end
  local list = FF.Goals()
  local g, i = FF.Goal(item)
  if not n or n <= 0 then
    if i then table.remove(list, i) end
    Panoply:Fire("FARM_GOALS_CHANGED")
    return nil
  end
  if not g then
    g = { item = item, t = (_G.time and time()) or 0 }
    list[#list + 1] = g
  end
  g.n = floor(n)
  if bank ~= nil then g.bank = bank and true or nil end
  Panoply:Fire("FARM_GOALS_CHANGED")
  return g
end

-- how many the player has, through the shared counter (Core/Inventory.lua, Panoply.Have): bags, and with bank = true bags plus
-- this character's saved bank. It does not use a Farm-only GetItemCount.
function FF.Have(item, bank)
  if type(Panoply.Have) ~= "function" or item == nil then return 0 end
  local n = Panoply.Have(item, bank and "me+bank" or "me")
  return type(n) == "number" and n or 0
end

-- { item, n, have, left, done, name }
function FF.GoalState(g)
  local have = FF.Have(g.item, g.bank)
  return { item = g.item, n = g.n, have = have, left = max(0, (g.n or 0) - have), done = have >= (g.n or 0), name = FF.ItemName(g.item), bank = g.bank }
end

-------------------------------------------------------------------------------
-- Items
-------------------------------------------------------------------------------
function FF.ItemName(id)
  local ii = C.ItemInfo(id)
  if ii and ii.name then return ii.name end
  local PD = Panoply.ProfData
  local it = PD and PD.Item and PD.Item(id)
  if it and it.name then return it.name end
  local X = FF.Codex(false)
  local n = X and X.Name and X.Name("item", id)
  return n or ("Item " .. tostring(id))
end

function FF.StackSize(id)
  local ii = C.ItemInfo(id)
  local s = ii and tonumber(ii.stack)
  return (s and s > 1) and s or FF.DEFAULT_STACK
end

-- an item a player picks: a number, an item link, or a name the profession data or the game knows
function FF.ParseItem(text)
  if type(text) == "number" then return text end
  if type(text) ~= "string" then return nil end
  local id = C.ItemIDFromLink(text)
  if id then return id end
  local s = text:gsub("^%s+", ""):gsub("%s+$", "")
  if s == "" then return nil end
  local PD = Panoply.ProfData
  id = PD and PD.ItemID and PD.ItemID(s)
  if type(id) == "number" then return id end
  local ii = C.ItemInfo(s)
  return ii and ii.link and C.ItemIDFromLink(ii.link) or nil
end

-- copper each by the one price rule (Value.lua: auction value after the cut, held to the vendor floor; greys and bound items at the
-- vendor's), its channel ("auction" | "vendor") and the price's label; nil when nothing is known
function FF.UnitValue(id)
  local V = FF.Value
  if not V then return nil end
  local r = V.Each(id)
  if r.each and r.each > 0 then return r.each, r.channel, r.label or r.channel end
  return nil
end

-- A Wilson 95% interval for x of n -> lo, hi (0..1), or nil with n = 0
function FF.Wilson(x, n)
  x, n = tonumber(x) or 0, tonumber(n) or 0
  if n <= 0 then return nil end
  local z = FF.Z
  local p = x / n
  local d = 1 + z * z / n
  local mid = p + z * z / (2 * n)
  local half = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n))
  return math.max(0, (mid - half) / d), math.min(1, (mid + half) / d)
end

local function pctText(v)
  v = (v or 0) * 100
  if v > 0 and v < 1 then return ("%.1f"):format(v) end
  return tostring(floor(v + 0.5))
end
FF.PctText = pctText

-- "3 of 41 kills (7%, roughly 3-20%)": a measured rate with its sample and its range
function FF.RateWords(x, n, unit)
  x, n = tonumber(x) or 0, tonumber(n) or 0
  local lo, hi = FF.Wilson(x, n)
  if not lo then return nil end
  return ("%d of %d %s (%s%%, roughly %s-%s%%)"):format(x, n, unit or "kills", pctText(x / n), pctText(lo), pctText(hi))
end

-- the auction price alone (never a vendor price), for the "buy at the auction house" row
function FF.AuctionPrice(id)
  local P = Panoply.Prices
  if not (P and P.Unit) then return nil end
  local c, src, label = P.Unit(id)
  c = tonumber(c)
  if c and c > 0 then return c, label end
  return nil
end

-------------------------------------------------------------------------------
-- The one farm-time estimate
-------------------------------------------------------------------------------
-- seconds per kill by mob level against the player's: the engine's own (Lookup.KillSeconds, its farm spots' pace)
function FF.KillSeconds(npcLevel, elite)
  local level = (Panoply.State and Panoply.State.level) or (_G.UnitLevel and UnitLevel("player")) or 1
  local Lk = FF.Lookup()
  if Lk and Lk.KillSeconds then return Lk.KillSeconds(npcLevel, level, elite) end
  -- the engine is not loaded: the same table its farm spots use (kills a minute by level gap)
  local diff = (npcLevel or level) - level
  local kpm = (diff >= 1 and 1.0) or (diff >= -4 and 1.5) or (diff >= -9 and 2.0) or 2.5
  return 60 / kpm * (elite and 3 or 1)
end

function FF.LongFarm()
  local p = FF.PG()
  local AB = p and p.AuctionBuys
  return (AB and tonumber(AB.LONG_FARM)) or FF.DEFAULT_LONG_FARM
end

-- kills (or loots) on average for `count` at `chance` percent: the auction-buy check's own formula (count / (chance / 100))
function FF.Kills(count, chance)
  chance = tonumber(chance)
  if not chance or chance <= 0 then return nil end
  return count / (min(chance, 100) / 100)
end

-- the farm is long enough that the auction house is the quicker way, by the auction-buy check's rule
function FF.WorthBuying(kills) return kills ~= nil and kills >= FF.LongFarm() end

function FF.SecondsPerNode()
  local PR = Panoply.Professions
  return (PR and tonumber(PR.SECONDS_PER_NODE)) or FF.DEFAULT_SECONDS_PER_NODE
end

-- The player's own numbers for a mob: drops of item per kill and seconds per kill, when MEASURE_KILLS kills are logged; else nil.
function FF.MeasuredMob(npc, item)
  local L = FF.Log(false)
  local m = L and L.mobs and L.mobs[npc]
  if not (m and (m.k or 0) >= FF.MEASURE_KILLS) then return nil end
  local drops = (m.d and m.d[item]) or 0
  local per = m.k > 0 and drops / m.k or 0
  local pace = L.pace and L.pace[npc]
  -- pace: the gaps between kills (one fewer than the kills)
  local sec = pace and (pace.n or 0) >= FF.MEASURE_KILLS - 1 and (pace.s or 0) > 0 and pace.s / pace.n or nil
  return { chance = per * 100, kills = m.k, sec = sec }
end

-- The player's own yield for a node kind: items per visit, when MEASURE_NODES visits are logged; else nil.
function FF.MeasuredNode(nodeName, item)
  local L = FF.Log(false)
  local n = L and L.nodes and L.nodes[nodeName]
  if not (n and (n.v or 0) >= FF.MEASURE_NODES) then return nil end
  return { per = ((n.d and n.d[item]) or 0) / n.v, visits = n.v, sec = (n.secs and n.secs > 0) and n.secs / n.v or nil }
end

-- items one node gives, the player's own when measured (any node kind that gave this item), else UNITS_PER_NODE; and the confidence
function FF.UnitsPerNode(item, nodeName)
  if nodeName then
    local m = FF.MeasuredNode(nodeName, item)
    if m and m.per > 0 then return m.per, "measured", m end
  end
  local L = FF.Log(false)
  local bestPer, bestM
  for name, n in pairs(L and L.nodes or {}) do
    if (n.v or 0) >= FF.MEASURE_NODES and n.d and (n.d[item] or 0) > 0 then
      local per = n.d[item] / n.v
      if not bestPer or per > bestPer then bestPer, bestM = per, FF.MeasuredNode(name, item) end
    end
  end
  if bestPer then return bestPer, "measured", bestM end
  local shared = nodeName and FF.Atlas and FF.Atlas.Node(nodeName, item)   -- other players' shared yield (Atlas.lua)
  if shared then return shared, "estimate", nil, true end
  return FF.UNITS_PER_NODE, "estimate"
end

-- Seconds of gathering for one unit of item (the profession planner's "Cheapest" weighting reads this for its own mining time):
-- seconds per node / items per node. With nothing measured this is SECONDS_PER_NODE / UNITS_PER_NODE, the planner's old number.
function FF.SecondsPerUnit(item, nodeName)
  local per, conf, m = FF.UnitsPerNode(item, nodeName)
  local sec = (m and m.sec) or FF.SecondsPerNode()
  return sec / max(per, 0.01), conf
end

-- The one estimate. src: { kind = "camp" | "dungeon" | "nodes" | "fishing" | "object", chance (percent), npc, level, elite, node,
-- effort (seconds for one, from the engine's ranking), runs }. -> { seconds, kills, conf, worthBuying } | nil (nothing to count from)
function FF.Estimate(item, count, src)
  count = max(1, tonumber(count) or 1)
  if type(src) ~= "table" then return nil end
  local kind = src.kind
  if kind == "camp" or kind == "dungeon" or kind == "object" then
    local chance, conf = tonumber(src.chance), src.chanceConf or "classic"
    local sec = src.kind == "camp" and FF.KillSeconds(src.level, src.elite) or nil
    local m = src.npc and FF.MeasuredMob(src.npc, item)
    local shared
    if m then
      chance, conf = m.chance, "measured"
      if m.sec and kind == "camp" then sec = m.sec end
    elseif src.npc and FF.Atlas then   -- other players' shared drop rate (Atlas.lua), when the player has none
      local a = FF.Atlas.Mob(src.npc, item)
      if a then chance, conf, shared = a, "estimate", true end
    end
    if not chance or chance <= 0 then
      if m then return { seconds = nil, kills = nil, conf = "measured", none = true } end
      return nil
    end
    local kills = FF.Kills(count, chance)
    local seconds
    if kind == "camp" then seconds = kills * sec + (src.extraPerKill or 0) * kills
    elseif kind == "dungeon" then seconds = kills * (tonumber(src.runSeconds) or 0)
    else seconds = kills * (tonumber(src.perLoot) or 0) end
    return { seconds = seconds, kills = kills, conf = conf, worthBuying = FF.WorthBuying(kills), shared = shared }
  elseif kind == "nodes" then
    local sec, conf = FF.SecondsPerUnit(item, src.node)
    local per, _, _, shared = FF.UnitsPerNode(item, src.node)
    return { seconds = sec * count, nodes = count / max(0.01, per), conf = conf == "measured" and "measured" or "estimate", shared = shared }
  end
  return nil
end

-------------------------------------------------------------------------------
-- Sources of an item, ranked by time and gold
-------------------------------------------------------------------------------
-- A row: { key, kind, label, where, detail, seconds, travel, copper, money ("cost" | "value"), conf, available, why, guideable, gap,
--          map, x, y (0..1), points = { { x, y } } (0..1), npc, level, chance, node, instance, engineRow, buyHint }
FF.KIND_WORDS = { camp = "Mob camp", nodes = "Node area", fishing = "Fishing", vendor = "Vendor", craft = "Crafting", auction = "Auction house",
  dungeon = "Dungeon run", object = "Object", quest = "Quest", other = "Other" }
FF.GAP = { nospot = "No spot in our data for this source.", nodata = "No drop rate in our data yet.", noprice = "No auction price yet: scan the auction house." }

local function itemValueCopper(item, count)
  local v = FF.UnitValue(item)
  return v and v * count or nil
end

-- The farm data check (DataCheck.lua) over Panoply's own profession data, once a session: what the game does with each row it
-- doubts (hide it, leave a mob out, warn of an elite). Every problem is hidden here whether or not the build knew it.
local dataIndex
function FF.DataIndex()
  if dataIndex then return dataIndex end
  local DC, PD = FF.DataCheck, Panoply.ProfData
  if not (DC and PD and PD.World) then return {} end
  local ok, problems = pcall(DC.Run, { items = PD.World().items, nodes = { Mining = PD.Mining and PD.Mining.nodes, Herbalism = PD.Herbalism and PD.Herbalism.nodes } })
  dataIndex = ok and DC.Index(problems) or {}
  return dataIndex
end
function FF.ResetDataIndex() dataIndex = nil end

-- the player's faction ("Alliance" | "Horde" | nil) and whether a zone is the other faction's home (neither side is sent into
-- the other's home zones; contested zones are for both)
local function playerFaction()
  local f = _G.UnitFactionGroup
  if not f then return nil end
  local ok, v = pcall(f, "player")
  v = ok and C.Readable(v) or nil
  return (v == "Alliance" or v == "Horde") and v or nil
end
FF.PlayerFaction = playerFaction
function FF.OtherSidesHome(map)
  local DC = FF.DataCheck
  local z = DC and DC.ZONES[tonumber(map) or -1]
  local side = z and z[3]
  local f = playerFaction()
  return (f == "Alliance" and side == "H") or (f == "Horde" and side == "A") or false
end

-- is item an ore or herb a node gives, by the profession data: { { prof, node, zones } }. A quest-only item the data lists on a node
-- (E14, E15: the check strips it) is no by-product.
function FF.NodeKinds(item)
  local out = {}
  local PD = Panoply.ProfData
  local idx = FF.DataIndex()
  for _, prof in ipairs({ "Mining", "Herbalism" }) do
    for _, n in ipairs(PD and PD[prof] and PD[prof].nodes or {}) do
      local e = idx["nodes|" .. tostring(n.name) .. "|"]
      for _, o in ipairs(n.oreIds or {}) do
        if o == item and not (e and e.noItem and e.noItem[item]) then out[#out + 1] = { prof = prof, node = n } end
      end
    end
  end
  return out
end

local function playerLevel() return (Panoply.State and Panoply.State.level) or (_G.UnitLevel and UnitLevel("player")) or 1 end

local function skillOf(prof)
  local PR = Panoply.Professions
  return PR and PR.CurrentSkill and PR:CurrentSkill(prof) or nil
end

-- The engine's rows for the item (Lookup.Sources), mapped to ours. Its coordinates are map percent; ours 0..1.
local ENGINE_KIND = { vendor = "vendor", craft = "craft", quest = "quest", gift = "other", rep = "other", pvp = "other", container = "other", world = "other" }
local function engineRows(item, out, opts, skipObjects)
  local Lk = FF.Lookup()
  if not (Lk and Lk.Sources) then return false end
  if not FF.Codex(opts.load) then return false end
  local ok, list = pcall(Lk.Sources, "item", item, opts.direct)
  if not ok or type(list) ~= "table" then return false end
  local X = FF.Codex(false)
  for i, r in ipairs(list) do
    local row = { engineRow = r, engineIndex = i, available = r.available ~= false, why = r.whyText, label = r.label or "?", where = r.zone,
      travel = r.travel, chance = r.chance, guideable = r.guideable and true or false }
    if r.map and r.x and r.y then row.map, row.x, row.y = r.map, r.x / 100, r.y / 100 end
    local npc = r.src and r.src.npc and X and X.Npc and X.Npc(r.src.npc) or nil
    if r.type == "drop" then
      row.npc = r.src and r.src.npc
      row.level, row.elite = npc and npc.level, npc and npc.elite
      if r.instance then
        row.kind, row.instance = "dungeon", r.instance
        local inst = X and X.Instance and X.Instance(r.instance)
        row.where = inst and inst.name or row.where
        row.runSeconds = (tonumber(r.effort) or 0) / max(1, 100 / max(0.0001, tonumber(r.chance) or 10))
        row.key = "dungeon:" .. tostring(row.npc)
      else
        row.kind = "camp"
        row.key = "camp:" .. tostring(row.npc)
        row.rare = npc and npc.rare
      end
    elseif r.type == "object" then
      local obj = r.src and r.src.object and X and X.Object and X.Object(r.src.object)
      local G = Panoply.Gathering
      local t = obj and G and G.TypeOf and G:TypeOf(obj.name)
      if (t == "ore" or t == "herb") and skipObjects[obj.name] then row = nil
      else
        row.kind = (t == "fish") and "fishing" or "object"
        row.object = r.src and r.src.object
        row.perLoot = 120 -- the engine's own search time for the next spawn (Lookup/Sources.lua OBJECT_SEARCH)
        row.key = row.kind .. ":" .. tostring(row.object)
      end
    else
      row.kind = ENGINE_KIND[r.type] or "other"
      row.key = row.kind .. ":" .. tostring(r.src and (r.src.npc or r.src.spell or r.src.quest or r.src.faction) or i)
      if r.type == "vendor" and r.price then row.unitCost = tonumber(r.price) end
      row.effort = tonumber(r.effort)
    end
    if row then out[#out + 1] = row end
  end
  return true
end

-- The profession data's mob camps for the item (Panoply.ProfData item.farm): zone, mobs, chance per kill, a walking route.
-- The data check's doubts apply (a camp it doubts is not offered; a mob it places in the wrong zone is left out;
-- an elite camp says so), and a camp in the other faction's home zones is not offered (E16, E17).
local function campRows(item, out)
  local PD = Panoply.ProfData
  local it = PD and PD.Item and PD.Item(item)
  local idx = FF.DataIndex()
  local DC = FF.DataCheck
  local camps = {}
  for _, f in ipairs(it and it.farm or {}) do camps[#camps + 1] = f end
  for _, f in ipairs(it and it.farmH or {}) do camps[#camps + 1] = f end   -- the Horde's home zones (data made since the tool fix)
  for _, f in ipairs(camps) do
    local e = idx["world|" .. tostring(item) .. "|" .. tostring(f.map)]
    local units = {}
    local elite = f.elite == true or (e and e.elite) or false
    for _, u in ipairs(f.units or {}) do
      if not (e and e.strip[u]) then units[#units + 1] = u end
      if DC and DC.ELITE_UNITS[u] then elite = true end
    end
    if not (e and e.hide) and #units > 0 and not FF.OtherSidesHome(f.map) then
      local p1 = f.route and f.route[1]
      local row = { kind = "camp", key = "pdcamp:" .. tostring(f.area or f.map) .. ":" .. tostring(f.name), label = units[1],
        where = f.name, map = f.map, x = p1 and p1[1], y = p1 and p1[2], points = f.route, chance = (tonumber(f.perKill) or 0) * 100,
        level = f.minLevel, elite = elite or nil, highRate = e and e.highRate or nil, available = true, guideable = p1 ~= nil, units = units, pd = f }
      if (f.minLevel or 1) > playerLevel() + 3 then row.available, row.why = false, "Requires level " .. tostring(f.minLevel) end
      out[#out + 1] = row
    end
  end
end

-- The profession data's node zones for an ore or herb: one row per zone (count of known spawn points, a route).
local function nodeRows(item, out)
  local names = {}
  for _, k in ipairs(FF.NodeKinds(item)) do
    local n = k.node
    names[n.name] = true
    local skill = skillOf(k.prof)
    local idx = FF.DataIndex()
    local zones = {}
    for _, z in ipairs(n.zones or {}) do zones[#zones + 1] = z end
    for _, z in ipairs(n.hzones or {}) do zones[#zones + 1] = z end   -- the Horde's home zones (data made since the tool fix)
    for _, z in ipairs(zones) do
     local e = idx["nodes|" .. tostring(n.name) .. "|" .. tostring(z.map)]
     if not (e and e.hide) and not FF.OtherSidesHome(z.map) then   -- (A node the check doubts in this zone; the other side's home)
      local p1 = z.route and z.route[1]
      local row = { kind = "nodes", key = "nodes:" .. n.name .. ":" .. tostring(z.map), label = n.name, where = z.name, map = z.map,
        x = p1 and p1[1], y = p1 and p1[2], points = z.route, node = n.name, prof = k.prof, spawnCount = z.count, needSkill = n.learn or 0,
        available = true, guideable = p1 ~= nil, pd = z }
      if not skill then row.available, row.why = false, "Requires " .. k.prof
      elseif skill < (n.learn or 0) then row.available, row.why = false, ("Needs %s %d, you have %d"):format(k.prof, n.learn or 0, skill) end
      if (z.minLevel or 1) > playerLevel() + 5 then row.available, row.why = false, row.why or ("Zone level " .. tostring(z.minLevel)) end
      out[#out + 1] = row
     end
    end
  end
  return names
end

-- Panoply's own boss loot (PanoplySuiteQuestData.BossLoot through the dungeon map's Instances.Drops): a dungeon boss that drops the
-- item, at the chance the 1.12 data gives, entered by the dungeon's first door (Instances' own door list). Index built once a session.
FF.DUNGEON_RUN, FF.RAID_RUN = 2400, 7200   -- seconds a run takes: the guide engine's own estimate (Lookup/Sources.lua DUNGEON_RUN, RAID_RUN)
local bossIndex
function FF.BossIndex()
  if bossIndex then return bossIndex end
  local M = Panoply.Map
  local Ins = M and M.Instances
  if not (Ins and Ins.All and Ins.Drops and Ins.LootData and Ins:LootData()) then return {} end
  local idx = {}
  for _, inst in ipairs(Ins:All()) do
    for n in ipairs(inst.bosses or {}) do
      local ok, d = pcall(Ins.Drops, Ins, inst, n)
      for _, it in ipairs(ok and d and d.items or {}) do
        if it.chance and it.chance > 0 and not it.random then
          idx[it.id] = idx[it.id] or {}
          table.insert(idx[it.id], { inst = inst, n = n, chance = it.chance, entry = d.entry })
        end
      end
    end
  end
  bossIndex = idx
  return idx
end
function FF.ResetBossIndex() bossIndex = nil end

local function bossRows(item, out, have)
  for _, b in ipairs(FF.BossIndex()[item] or {}) do
    local inst, boss = b.inst, b.inst.bosses[b.n]
    local key = "boss:" .. tostring(inst.id) .. ":" .. b.n
    if not have[key] and not (b.entry and b.entry > 0 and have["dungeon:" .. b.entry]) then
      local d = inst.doors and inst.doors[1]
      local row = { kind = "dungeon", key = key, label = (type(boss) == "table" and boss[1]) or "Boss", where = inst.name, chance = b.chance,
        npc = (b.entry and b.entry > 0) and b.entry or nil, runSeconds = inst.kind == "raid" and FF.RAID_RUN or FF.DUNGEON_RUN, available = true,
        guideable = true, level = inst.enter }
      if d and (d[7] or 0) == 0 and d[4] and d[5] and d[6] then row.door = { map = d[4], x = d[5], y = d[6] } end
      if inst.enter and inst.enter > playerLevel() then row.available, row.why = false, "Enter from level " .. inst.enter end
      out[#out + 1] = row
      have[key] = true
    end
  end
end

-- Panoply's own quest data (Panoply.QuestData): the creatures that drop the item and where they stand; the chance only where its fixes
-- list one (quest objective items). A creature only found inside dungeons is left to the boss rows.
-- The fixes' chance is the drop chance while the player is on the quest (it may drop only then), so it
-- times a farm only when the page was opened for a quest or attunement step; any other farm of the item gets no rate from it.
FF.QD_DROPPERS = 8
local function questDataRows(item, out, have, onQuest)
  local QD = Panoply.QuestData
  if not (QD and QD.Available and QD:Available() and QD.ItemDroppers) then return end
  local npcs = QD:ItemDroppers(item)
  local fixes = onQuest and QD.Fixes and QD:Fixes()
  local chance = fixes and fixes.drop and tonumber(fixes.drop[item]) or nil
  for i, npc in ipairs(npcs or {}) do
    if i > FF.QD_DROPPERS then break end
    local key = "camp:" .. tostring(npc)
    if not have[key] and not (QD.NpcOnlyInInstance and QD:NpcOnlyInInstance(npc)) then
      local spots = QD:NpcSpots(npc) or {}
      local s1 = spots[1]
      local lo = QD.NpcLevel and QD:NpcLevel(npc)
      local row = { kind = "camp", key = key, npc = npc, label = QD:NpcName(npc) or ("Creature " .. tostring(npc)), level = lo,
        elite = QD.NpcElite and QD:NpcElite(npc) or nil, chance = chance, available = true, guideable = s1 ~= nil }
      if s1 then
        row.map, row.x, row.y = s1.map, s1.x, s1.y
        row.where = C.MapName and C.MapName(s1.map) or nil
        row.points = {}
        for k, s in ipairs(spots) do
          if k > 8 then break end
          if s.map == s1.map then row.points[#row.points + 1] = { s.x, s.y } end
        end
      end
      if lo and lo > playerLevel() + 5 then row.available, row.why = false, "Level " .. lo end
      out[#out + 1] = row
      have[key] = true
    end
  end
end

-- The player's own log: a mob they looted the item from, or a node kind that gave it, with no row from the data yet.
local function ownRows(item, out, have)
  local L = FF.Log(false)
  for npc, m in pairs(L and L.mobs or {}) do
    if m.d and (m.d[item] or 0) > 0 and not have["camp:" .. tostring(npc)] and not have["dungeon:" .. tostring(npc)] then
      local row = { kind = "camp", key = "camp:" .. tostring(npc), npc = npc, label = m.name or ("Creature " .. tostring(npc)), available = true,
        own = true }
      if m.map and m.x and m.y then row.map, row.x, row.y, row.where = m.map, m.x, m.y, C.MapName and C.MapName(m.map) or nil end
      row.guideable = row.map ~= nil
      out[#out + 1] = row
    end
  end
  for name, n in pairs(L and L.nodes or {}) do
    if n.d and (n.d[item] or 0) > 0 and not have["nodesown:" .. name] then
      local fish = n.kind == "fish"
      local row = { kind = fish and "fishing" or "nodes", key = (fish and "fishing:" or "nodesown:") .. name, label = name, node = name,
        available = true, own = true }
      if n.map and n.x and n.y then row.map, row.x, row.y, row.where = n.map, n.x, n.y, C.MapName and C.MapName(n.map) or nil end
      row.guideable = row.map ~= nil
      out[#out + 1] = row
    end
  end
end

local function vendorRow(item, out, have)
  if have.vendorAny then return end
  local PD = Panoply.ProfData
  local p, src = PD and PD.ItemPrice and PD.ItemPrice(item)
  if p and src == "vendor" then
    out[#out + 1] = { kind = "vendor", key = "vendor:pd", label = "A vendor", unitCost = p, available = true, guideable = false,
      gap = "Our data has the vendor's price, not where the vendor stands." }
  end
end

local function bindsOnPickup(item)
  local ii = C.ItemInfo(item)
  return ii and (ii.bindType == 1 or ii.bindType == 4)
end

-- Fill in money, confidence and the player's own numbers for each row. The estimate (FF.Estimate) stays on the row as estSeconds and
-- kills for the auction-buy rule only; what the player reads is the old data's chance, the player's own rate, and gold an hour and
-- time only from the player's own kept sessions of this source (History.lua H.Rate).
local function measure(item, count, row, forever)
  local kind = row.kind
  if kind == "camp" or kind == "dungeon" or kind == "object" or kind == "fishing" then
    local est = FF.Estimate(item, count, { kind = kind == "fishing" and "object" or kind, chance = row.chance, npc = row.npc, level = row.level,
      elite = row.elite, runSeconds = row.runSeconds, perLoot = row.perLoot })
    if est and est.seconds then row.estSeconds, row.kills, row.worthBuying, row.shared = est.seconds, est.kills, est.worthBuying, est.shared end
    if not (row.chance and row.chance > 0) and not row.own then row.gap = row.gap or FF.GAP.nodata end
    row.money, row.copper = "value", itemValueCopper(item, count)
  elseif kind == "nodes" then
    local est = FF.Estimate(item, count, { kind = "nodes", node = row.node })
    row.estSeconds, row.nodeVisits, row.shared = est.seconds, est.nodes, est.shared
    row.money, row.copper = "value", itemValueCopper(item, count)
  elseif kind == "vendor" then
    row.money, row.copper = "cost", row.unitCost and row.unitCost * count or nil
  elseif kind == "auction" then
    local c, label = FF.AuctionPrice(item)
    row.money, row.copper, row.priceLabel = "cost", c and c * count or nil, label
    if not c then row.gap = FF.GAP.noprice end
  elseif kind == "craft" then
    local CV = Panoply.CraftValue
    local ev = CV and CV.ForItem and CV.ForItem(item)
    if ev and ev.cost then row.money, row.copper = "cost", ev.cost * count end
  end
  -- the player's own: a mob's kills and drops, a node kind's visits and yield (the farm log), and kept sessions of this source
  local L = FF.Log(false)
  local m = row.npc and L and L.mobs and L.mobs[row.npc]
  if m and (m.k or 0) > 0 and (kind == "camp" or kind == "dungeon") then
    row.mine = { x = (m.d and m.d[item]) or 0, n = m.k, unit = "kills" }
  end
  local nd = row.node and L and L.nodes and L.nodes[row.node]
  if nd and (nd.v or 0) > 0 and (kind == "nodes" or kind == "fishing") then
    row.mine = { x = (nd.d and nd.d[item]) or 0, n = nd.v, unit = kind == "fishing" and "casts" or "nodes", yield = true }
  end
  local H = FF.History
  local rate = H and H.Rate and row.key and H.Rate(row.key, item) or nil
  if rate then
    row.rate, row.goldPerHour = rate, rate.perHour
    if rate.gotPerHour and rate.gotPerHour > 0 then row.total = count / rate.gotPerHour * 3600 end
  end
  if row.mine or row.rate then row.conf = "measured"
  elseif row.shared then row.conf = "estimate"
  elseif (row.chance and row.chance > 0) or row.pd then row.conf, row.old = "classic", true
  else row.conf = "estimate" end
  if not row.map and row.guideable == nil then row.guideable = false end
  if row.guideable == false and not row.gap and kind ~= "auction" and kind ~= "craft" and kind ~= "quest" and kind ~= "other" then
    row.gap = FF.GAP.nospot
  end
end

-- Rank: rows that can be done first, then rows a guide can be made for (or the auction house), then the player's own: kept sessions
-- by gold an hour, then a measured rate; then the old data's chance (highest first); then the kind; then the cheaper; then the key.
FF.KIND_ORDER = { "camp", "nodes", "dungeon", "fishing", "object", "vendor", "craft", "quest", "auction", "other" }
local kindRank = {}
for i, k in ipairs(FF.KIND_ORDER) do kindRank[k] = i end
local function measuredRate(r) return r.mine and r.mine.n > 0 and r.mine.x / r.mine.n or nil end
function FF.Rank(rows)
  sort(rows, function(a, b)
    if a.available ~= b.available then return a.available end
    local ga0, gb0 = a.guideable or a.kind == "auction", b.guideable or b.kind == "auction"
    if ga0 ~= gb0 then return ga0 end
    local ga, gb = a.goldPerHour, b.goldPerHour
    if (ga ~= nil) ~= (gb ~= nil) then return ga ~= nil end
    if ga and gb and ga ~= gb then return ga > gb end
    local ma, mb = measuredRate(a), measuredRate(b)
    if (ma ~= nil) ~= (mb ~= nil) then return ma ~= nil end
    if ma and mb and ma ~= mb then return ma > mb end
    local ca, cb = tonumber(a.chance) or -1, tonumber(b.chance) or -1
    if ca ~= cb then return ca > cb end
    local ka, kb = kindRank[a.kind] or 99, kindRank[b.kind] or 99
    if ka ~= kb then return ka < kb end
    local pa, pb = a.copper or math.huge, b.copper or math.huge
    if pa ~= pb then return pa < pb end
    return tostring(a.key) < tostring(b.key)
  end)
  return rows
end

-- Every source of `item` for `count` of it: rows ranked (FF.Rank). opts: { load = true (may load the Codex), direct = true (straight-line
-- travel only: tooltips), by = "time" | "gold", quest = true | false (for a quest or attunement step; unset: the page's own item
-- opened from one) }
function FF.Sources(item, count, opts)
  item = tonumber(item)
  if not item then return {} end
  opts = opts or {}
  count = max(1, tonumber(count) or 1)
  local out = {}
  local nodeNames = nodeRows(item, out)
  local engine = engineRows(item, out, opts, nodeNames)
  campRows(item, out)
  local have = {}
  for _, r in ipairs(out) do have[r.key] = true if r.kind == "vendor" then have.vendorAny = true end end
  -- the data's camp of a mob the engine already lists is one camp: the engine's row (it knows where that mob stands nearest you)
  if engine then
    local keep = {}
    for _, r in ipairs(out) do
      local dup = false
      if r.pd and r.kind == "camp" then
        for _, e in ipairs(out) do if e.engineRow and e.kind == "camp" and r.units then
          for _, u in ipairs(r.units) do if u == e.label then dup = true end end
        end end
      end
      if not dup then keep[#keep + 1] = r end
    end
    out = keep
  end
  if not opts.direct then bossRows(item, out, have) end   -- (a tooltip never builds the boss index)
  local onQuest = opts.quest
  if onQuest == nil then onQuest = FF.item == item and (FF.from == "quest" or FF.from == "attune") end
  questDataRows(item, out, have, onQuest)
  ownRows(item, out, have)
  vendorRow(item, out, have)
  if not bindsOnPickup(item) then out[#out + 1] = { kind = "auction", key = "auction", label = "Buy at the auction house", available = true } end
  local forever = C.Flavor() == "forever"
  for _, r in ipairs(out) do measure(item, count, r, forever) end
  -- the auction row says when the farm is long enough that buying is quicker, by the auction-buy check's rule: its best source (the
  -- fewest kills or loots) still takes LONG_FARM or more
  local fewest
  for _, f in ipairs(out) do if f.available and f.kills and (not fewest or f.kills < fewest) then fewest = f.kills end end
  for _, r in ipairs(out) do
    if r.kind == "auction" and fewest and FF.WorthBuying(fewest) then r.quicker = true end
  end
  return FF.Rank(out)
end

-- A camp key made unique by an item ("pdcamp:<area>:<zone>:<item>", as the fixed Hub catalogue writes
-- it) finds the item's own camp of that zone, as the key without it does (tabs, goals and plans saved before keep working). The
-- keys this file makes are unchanged.
function FF.Row(item, count, key, opts)
  local rows = FF.Sources(item, count, opts)
  for _, r in ipairs(rows) do if r.key == key then return r end end
  local base = tostring(key):match("^(pdcamp:[^:]+:.+):%d+$")
  if base then
    for _, r in ipairs(rows) do if r.key == base then return r end end
  end
  return nil
end

-------------------------------------------------------------------------------
-- Words
-------------------------------------------------------------------------------
function FF.Minutes(sec)
  if not sec then return nil end
  local m = sec / 60
  if m < 1 then return "under 1 min" end
  if m < 90 then return ("about %d min"):format(floor(m + 0.5)) end
  return ("about %.1f hours"):format(m / 60)
end

function FF.Money(c)
  local P = Panoply.Prices
  if not c then return nil end
  return (P and P.Money) and P.Money(c) or C.FormatMoney(c)
end

function FF.ConfWord(conf) return FF.CONF[conf or "estimate"] or FF.CONF.estimate end

-------------------------------------------------------------------------------
-- Opening the Farm page for an item (the hooks call this)
-------------------------------------------------------------------------------
-- from: "prof" | "attune" | "gear" | "quest" | "rep" | "auction" | "search" | "tooltip" | "click" | "goal" | "plan" (kept for the quest-data
-- rule in FF.Sources: an item opened for a quest or attunement step)
-- The menu's Farm page opens on the item (Window.lua, the page's body). There is no pop-up window.
function FF:Open(item, count, from)
  item = tonumber(item)
  if not item then return false end
  self.item, self.count, self.from = item, max(1, tonumber(count) or ((FF.Goal(item) or {}).n) or FF.StackSize(item)), from
  Panoply:Fire("FARM_ITEM_CHANGED", item)
  local Win = FF.Window
  if Win and Win.Open then
    Win:Open(item)
    return true
  end
  local M = Panoply.Menu
  if M and M.Open then M:Open("farm") end
  return true
end

-- a guide step's item, for the "Farm it" button: the first item a collect, buy or auction goal names
function FF.StepItem(step)
  if type(step) ~= "table" then return nil end
  if step.farmItem then return step.farmItem, step.farmCount, "prof" end
  for _, g in ipairs(step.goals or {}) do
    if g.itemID and g.type == "item" and g.status ~= "done" and g.status ~= "hidden" then
      local _, need = tostring(g.text or ""):match("(%d+)%s*/%s*(%d+)")
      return g.itemID, tonumber(need), step.attune and "attune" or "quest"
    end
  end
  return nil
end
