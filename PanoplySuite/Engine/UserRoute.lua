-- What the guide follows, and the guide made from the player's own quest log.
-- Own code; it calls the guide engine's public calls (RegisterPack, RegisterGuide, API.ReplaceSteps, Engine.OpenTab / GetTabs /

-- CloseTab / GetGuide), it does not copy them.
--
-- The guide mode (PanoplySuiteCharDB.guideMode, a NEW key, per character; Core/Init.lua Panoply:GuideMode reads it):
--   "leveling"  the written leveling guide (the default; what every version before this one did)
--   "quests"    From my quests: the quests in the log, ordered by the zone rule, run by the same guide engine (one
--               engine: the old planner stays off, Engine/Planner.lua P.levelingOff). Registered as the engine guide UR.LIVE_ID of
--               the pack UR.LIVE_PACK, replaced in place on every change (API.ReplaceSteps: the place and skips are kept).
--   "off"       Off: quests on the map. No guide step, no guide arrow, no guide trail; quest icons, bags, professions, auctions,
--               travel, trainers and spots set by hand work as before; nothing is accepted or handed in for the player.
--   "mine"      a My guide: one of the saved guides (PanoplySuiteDB.myGuides), followed on the same guide engine as the
--               engine guide "panoply/<gid>" (the Added guide pack); PanoplySuiteCharDB.myGuide names it (a NEW key). Engine/MyGuides.lua
--               builds, edits and lists them; UI/MyGuides.lua is the My guides list and the Build a guide page.
-- Switching back to "leveling" opens the written guide where it was left (the engine keeps each guide's place).
--
-- The zone rule, kept exactly: stay in a zone doing green and yellow quests (at
-- least 3-6 per visit) until only orange are left, then hop to a nearby zone of similar level and alternate between paired zones as
-- quests turn yellow; no back-and-forth single-quest trips. Orange waits until it turns yellow. Red is never planned. Grey is planned
-- only when Low-level quests is on (the quest icons' qpLowLevel). The tuned values are the old planner's (P.MIN_BATCH, P.BATCH_CAP,
-- P.ZONE_HOP_SECONDS, P.SMALL_BATCH_FACTOR, P.ZONE_GROUP), read as numbers; no second leveling engine.
--
-- Saved data (NEW keys only; nothing existing is renamed or read differently):
--   PanoplySuiteCharDB.guideMode = "leveling" | "quests" | "off"
--   PanoplySuiteCharDB.userRoute = { v = 1, first = questID | nil, skip = { [questID] = true }, notZone = { [uiMapID] = true }, nearby = bool }
--   PanoplySuiteDB.myGuides = { v = 1, order = { gid, ... }, list = { [gid] = { id, title, flavor, faction, rev, edited, from = "game" | "app",
--                                steps = { { target = { kind = "quest", id, action = "accept" | "complete" | "turnin" }, title }
--                                        | { target = { kind = "place", map, x, y, name } } } } } }
--     (the Plans file's step shape, Engine/Plans.lua; a place's x and y are whole numbers 0..10000, ten-thousandths of the map, so
--      every number is whole as in the Plans file). Caps: UR.MAX_GUIDES guides, UR.MAX_STEPS steps each, UR.MAX_TITLE characters.
--     A saved guide is registered with the engine as "panoply/<gid>" (the pack PS.ADDED_PACK), so the Added guide source can follow it.
local ADDON, Panoply = ...
local C = Panoply.Compat
local R = C.Readable
local UR = {}
Panoply.UserRoute = UR

UR.MODES = { leveling = true, quests = true, mine = true, off = true }
UR.ORDER = { "leveling", "quests", "mine", "off" }
UR.MODE_NAMES = { leveling = "Leveling guide", quests = "From my quests", mine = "My guide", off = "Off: quests on the map" }
UR.MODE_TIPS = {
  leveling = "Follow the written leveling guide. You come back to the step you left.",
  quests = "Order the quests you have now, one zone at a time: green and yellow first, orange when they turn yellow.",
  off = "No guide step, arrow or trail. Quest icons stay on your maps; bags, professions, travel and your own spots keep working.",
  mine = "Follow a guide you built. Any character on this account can follow it.",
}
UR.NO_GUIDE_SAVED = "That guide is no longer saved. Your guide is the leveling guide again."
UR.COMBAT_FOLLOW = "You are in combat. Your guide is followed when the fight ends."
UR.LIVE_PACK = "panoply-live"
UR.LIVE_ID = "panoply-live/my-quests"
UR.SAVED_PACK = "panoply"            -- Engine/PanoplyGuideEngine.lua PS.ADDED_PACK: the Added guide source
UR.LIVE_TITLE = "From my quests"
UR.MAX_STEPS = 60                    -- the engine's own cap for a guide that comes from outside (its import: 60 steps)
UR.MAX_GUIDES = 50
UR.MAX_TITLE = 120
UR.MAX_NOTE = 120                    -- A step's own note
UR.MAX_PLACE_NAME = 64
UR.MAX_SKIPS = 50
UR.MAX_NOT_ZONES = 20
UR.NEARBY_PER_ZONE = 6
UR.REPLAN_S = 1.5                    -- a change waits this long, so a burst of quest log events plans once
UR.NO_SPOT = "No map spot: the quest log will show it."
UR.UNNAMED = "A quest in your log"
UR.NEEDS_GUIDE = "From my quests needs the guide, which is not available right now."
UR.COMBAT = "Your guide choice '%s' is made when combat ends."

local function db() return Panoply.db end
local function cdb() return Panoply.cdb end
local function PE() return Panoply.PanoplyGuideEngine end
local function P() local pe = PE() return pe and pe.P and pe.P() or nil end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if not ok then Panoply:Debug("user route call", a) return nil end
  return a, b, c
end

-------------------------------------------------------------------------------
-- The mode
-------------------------------------------------------------------------------
function UR:Mode() return Panoply:GuideMode() end
function UR:Name(mode)
  mode = mode or self:Mode()
  if mode == "mine" then
    local rec = self:Followed()
    if rec then return "My guide: " .. rec.title end
  end
  return self.MODE_NAMES[mode] or self.MODE_NAMES.leveling
end

-- the saved record of the My guide this character follows (mode "mine"), or nil
function UR:Followed()
  local c = cdb()
  local gid = c and c.myGuide
  local s = self:Store(false)
  local rec = type(gid) == "string" and s and s.list[gid]
  if rec and UR.ValidRecord(rec) then return rec, gid end
  return nil
end
function UR:Pending() return self.pending end

-- this character's controls (PanoplySuiteCharDB.userRoute), made on first use
function UR:State()
  local c = cdb()
  if not c then return { skip = {}, notZone = {} } end
  local s = c.userRoute
  if type(s) ~= "table" or s.v ~= 1 then s = { v = 1, skip = {}, notZone = {}, nearby = false } c.userRoute = s end
  if type(s.skip) ~= "table" then s.skip = {} end
  if type(s.notZone) ~= "table" then s.notZone = {} end
  if type(s.first) ~= "number" or s.first <= 0 then s.first = nil end
  s.nearby = s.nearby == true
  return s
end

local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

-- the engine runs, with the parts this file calls
local function engine()
  local pe, p = PE(), P()
  if not (pe and pe.Active and pe:Active() and type(p) == "table") then return nil end
  local E = p.Engine
  if not (type(E) == "table" and type(E.OpenTab) == "function" and type(E.GetTabs) == "function" and type(E.CloseTab) == "function"
    and type(E.GetGuide) == "function" and type(p.RegisterGuide) == "function" and type(p.RegisterPack) == "function") then return nil end
  return p, E
end
function UR:CanPlan() return engine() ~= nil end

-------------------------------------------------------------------------------
-- The engine packs: the live From my quests guide, and the saved My guides (Added guide)
-------------------------------------------------------------------------------
UR.PACKS = {
  { id = UR.LIVE_PACK, addon = "PanoplySuite", format = 11, title = "From my quests", author = "Panoply Suite", version = "1",
    license = "Panoply Suite", notes = "The quests in your log, in an order Panoply Suite works out." },
  { id = UR.SAVED_PACK, addon = "PanoplySuite", format = 11, title = "My guides", author = "Panoply Suite", version = "1",
    license = "Panoply Suite", notes = "Guides saved from your own quests." },
}
function UR:RegisterPacks()
  local p = P()
  if type(p) ~= "table" or type(p.RegisterPack) ~= "function" then return false end
  self.packsFor = self.packsFor or {}
  if self.packsFor[p] then return true end
  for _, meta in ipairs(self.PACKS) do
    local copy = {}
    for k, v in pairs(meta) do copy[k] = v end
    call(p.RegisterPack, copy)
  end
  self.packsFor[p] = true
  return true
end

-------------------------------------------------------------------------------
-- Reading the quest log
-------------------------------------------------------------------------------
-- A quest's name: the live log's, then the client's cache, then our title overlay and quest data, then "A quest in your log".
function UR.QuestName(id, logTitle)
  local t = R(logTitle)
  if type(t) == "string" and t:find("%S") then return t end
  t = C.QuestTitle and C.QuestTitle(id) or nil
  if type(t) == "string" and t:find("%S") then return t end
  local QD = Panoply.QuestData
  local ov = QD and QD.overlay and QD.overlay.questTitles and QD.overlay.questTitles[id]
  if type(ov) == "string" and ov:find("%S") then return ov end
  local q = QD and QD.GetQuest and QD:Available() and QD:GetQuest(id)
  if q and type(q.name) == "string" and q.name:find("%S") then return q.name end
  return UR.UNNAMED
end

local function playerLevel()
  local S = Panoply.State
  local l = S and tonumber(S.level)
  if l then return l end
  if _G.UnitLevel then l = tonumber(R(UnitLevel("player"))) end
  return l
end

-- the place of the player, or nil
local function here()
  local m, x, y = C.GetPlayerPos()
  if not m then return nil end
  return { map = m, x = x, y = y }
end

local function zoneOf(map)
  if type(map) ~= "number" then return nil end
  local PL = Panoply.Planner
  local g = PL and PL.ZONE_GROUP and PL.ZONE_GROUP[map]
  return g or map
end
UR.ZoneOf = zoneOf

local function travel(a, b)
  local N = Panoply.Nav
  if not (a and b and N and N.TravelSeconds) then return (N and N.CROSS_ZONE_SECONDS) or 300 end
  local ok, t = pcall(N.TravelSeconds, a, b)
  return (ok and type(t) == "number" and t == t) and t or ((N and N.CROSS_ZONE_SECONDS) or 300)
end

-- the spot of `list` nearest to `from` ({ map, x, y } in 0..1), or the first one
local function nearest(list, from)
  local best, bestT
  for _, s in ipairs(list or {}) do
    if type(s) == "table" and type(s.map) == "number" and type(s.x) == "number" and type(s.y) == "number"
      and s.x >= 0 and s.x <= 1 and s.y >= 0 and s.y <= 1 and not (s.x == 0 and s.y == 0) then
      local t = from and travel(from, s) or 0
      if not bestT or t < bestT then best, bestT = s, t end
    end
  end
  return best and { map = best.map, x = best.x, y = best.y } or nil
end

-- where a quest's work is, and where it is handed in (each { map, x, y } in 0..1, or nil): our quest data first, then the game's
-- own waypoint for the quest. A quest with neither has no map spot.
function UR.Spots(id, ready, from)
  local QD = Panoply.QuestData
  local q = QD and QD.Available and QD:Available() and QD:GetQuest(id) or nil
  local work, finish
  if q and not ready then
    local all = {}
    local okA, areas = pcall(QD.ObjectiveAreas, QD, q)
    for _, a in ipairs(okA and areas or {}) do for _, s in ipairs(a.spots or {}) do all[#all + 1] = s end end
    work = nearest(all, from)
  end
  if q then
    local okF, fins = pcall(QD.FinisherSpots, QD, q)
    finish = nearest(okF and fins or {}, work or from)
  end
  local wm, wx, wy = C.QuestWaypoint(id)
  if wm then
    if ready and not finish then finish = { map = wm, x = wx, y = wy } end
    if not ready and not work then work = { map = wm, x = wx, y = wy } end
  end
  return work, finish
end

-- Group, elite, dungeon and raid quests: left out by the same rules as the quest-log steps always were (Engine/Planner.lua LogDrivenSteps)
local function leftOutAsGroup(q)
  local D, PL = Panoply.Difficulty, Panoply.Planner
  local rules = D.Rules()
  local tag = C.QuestTag(q.questID)
  local excl = PL and PL.LOG_TAG_EXCLUDE or {}
  local why = ((tag and excl[tag]) and (tag == "group" and "elite" or tag) or ((q.suggestedGroup or 0) > 1 and "elite")) or nil
  if why == "elite" and rules.elite then why = nil end
  if rules.dungeons and why ~= "raid" then why = nil end
  return why
end

-- The things to plan, from the quest log: { items = { { id, name, level, color, kind = "do" | "turnin" | "accept", spot, zone } },
-- waiting = { orange = n }, out = { red = n, grey = n, group = n, skipped = n, zone = n }, total = quests read }
function UR:Collect()
  local st = self:State()
  local D = Panoply.Difficulty
  local lvl = playerLevel()
  local pos = here()
  local lowOn = db() and db().qpLowLevel == true
  local out = { items = {}, waiting = { orange = 0 }, out = { red = 0, grey = 0, group = 0, skipped = 0, zone = 0 }, total = 0, inLog = {} }
  local function add(it)
    if it.spot then it.zone = zoneOf(it.spot.map) end
    if it.zone and st.notZone[it.zone] then out.out.zone = out.out.zone + 1 return end
    out.items[#out.items + 1] = it
  end
  for _, q in ipairs(C.IterQuestLog()) do
    local id = tonumber(R(q.questID))
    if id and id > 0 then
      out.total = out.total + 1
      out.inLog[id] = true
      local name = UR.QuestName(id, q.title)
      local qlevel = tonumber(R(q.level))
      if not qlevel or qlevel <= 0 then qlevel = D.QuestLevel and D.QuestLevel(id) or nil end
      local key = (qlevel and lvl) and D.Key(qlevel, lvl) or nil
      local ready = R(q.isComplete) == true
      if st.skip[id] then
        out.out.skipped = out.out.skipped + 1
      elseif ready then
        local _, fin = UR.Spots(id, true, pos)
        add({ id = id, name = name, level = qlevel, color = key, kind = "turnin", spot = fin })
      elseif leftOutAsGroup(q) then
        out.out.group = out.out.group + 1
      elseif key == "impossible" then
        out.out.red = out.out.red + 1
      elseif key == "verydifficult" then
        out.waiting.orange = out.waiting.orange + 1
      elseif key == "trivial" and not lowOn then
        out.out.grey = out.out.grey + 1
      else
        local work, fin = UR.Spots(id, false, pos)
        add({ id = id, name = name, level = qlevel, color = key, kind = "do", spot = work })
        add({ id = id, name = name, level = qlevel, color = key, kind = "turnin", spot = fin })
      end
    end
  end
  return out, pos
end

-- "Pick up nearby quests" (off unless turned on): quests this character can take at givers in the zones the plan visits, green or
-- yellow, from the quest icons' own eligibility (Modules/QuestPins). Nothing is added while that index is not built yet.
function UR:Nearby(zones, inLog)
  local QP = Panoply.QuestPins
  local idx = QP and QP.index
  local QD = Panoply.QuestData
  local out = {}
  if not (idx and idx.giverSpots and QD and QD.Available and QD:Available() and QP.GiverState) then return out, false end
  local D, lvl = Panoply.Difficulty, playerLevel()
  local seen = {}
  for zone in pairs(zones) do
    local n = 0
    for map, list in pairs(idx.giverSpots) do
      if zoneOf(map) == zone then
        for _, g in ipairs(list) do
          local quests = (idx.give[g[1]] or {})[g[2]] or {}
          for _, qid in ipairs(quests) do
            if n >= self.NEARBY_PER_ZONE then break end
            if not seen[qid] and not inLog[qid] and qid > 0 then
              local okS, state = pcall(QP.GiverState, QP, qid)
              local q = QD:GetQuest(qid)
              local qlevel = q and ((q.level and q.level > 0) and q.level or q.reqLevel) or nil
              local key = (qlevel and lvl) and D.Key(qlevel, lvl) or nil
              if okS and state == "give" and (key == "standard" or key == "difficult") then
                seen[qid] = true
                n = n + 1
                out[#out + 1] = { id = qid, name = UR.QuestName(qid, nil), level = qlevel, color = key, kind = "accept",
                                  spot = { map = map, x = g[3], y = g[4] }, zone = zone, nearby = true }
              end
            end
          end
        end
      end
    end
  end
  table.sort(out, function(a, b) if a.zone ~= b.zone then return a.zone < b.zone end return a.id < b.id end)
  return out, true
end

-------------------------------------------------------------------------------
-- The order: the zone rule. Pure: items and a start place in, the ordered list (each with its "why" line) out.
-------------------------------------------------------------------------------
local function zname(zone)
  local n = zone and C.MapName(zone)
  return (type(n) == "string" and n ~= "") and n or "this zone"
end
UR.ZoneName = zname

-- nearest-first walk through `list` from `pos`; spotless entries keep their order at the end
local function walk(list, pos)
  local placed, loose = {}, {}
  for _, it in ipairs(list) do if it.spot then placed[#placed + 1] = it else loose[#loose + 1] = it end end
  local out = {}
  while #placed > 0 do
    local bi, bt
    for i, it in ipairs(placed) do
      local t = pos and travel(pos, it.spot) or 0
      if not bt or t < bt or (t == bt and it.id < placed[bi].id) then bi, bt = i, t end
    end
    local it = table.remove(placed, bi)
    out[#out + 1] = it
    pos = it.spot
  end
  for _, it in ipairs(loose) do out[#out + 1] = it end
  return out, pos
end

function UR.Order(items, pos, first)
  local PL = Panoply.Planner or {}
  local MIN, CAP = PL.MIN_BATCH or 3, PL.BATCH_CAP or 6
  local HOP, SMALL = PL.ZONE_HOP_SECONDS or 600, PL.SMALL_BATCH_FACTOR or 3
  local ordered = {}
  local rest = {}
  -- Put first: that quest's steps lead, in the order do, then hand in
  if first then
    local mine = {}
    for _, it in ipairs(items) do if it.id == first then mine[#mine + 1] = it else rest[#rest + 1] = it end end
    table.sort(mine, function(a, b) return (a.kind == "turnin" and 1 or 0) < (b.kind == "turnin" and 1 or 0) end)
    for _, it in ipairs(mine) do
      it.why = "You put this first." .. (it.spot and "" or (" " .. UR.NO_SPOT))
      ordered[#ordered + 1] = it
      if it.spot then pos = it.spot end
    end
  else
    for _, it in ipairs(items) do rest[#rest + 1] = it end
  end
  -- by zone
  local byZone, spotless = {}, {}
  for _, it in ipairs(rest) do
    local z = it.zone
    if z then byZone[z] = byZone[z] or {} table.insert(byZone[z], it) else spotless[#spotless + 1] = it end
  end
  local startZone = pos and zoneOf(pos.map) or nil
  local visit = 0
  while next(byZone) do
    local zone
    local curZone = pos and zoneOf(pos.map) or nil
    if curZone and byZone[curZone] then
      zone = curZone
    else
      local best, bestZ
      for z, list in pairs(byZone) do
        local near
        for _, it in ipairs(list) do
          if it.spot then local t = pos and travel(pos, it.spot) or 0 if not near or t < near then near = t end end
        end
        local cost = (near or 0) + HOP
        if #list < MIN then cost = cost * SMALL end
        local score = math.min(#list, CAP) / cost
        if not best or score > best or (score == best and z < bestZ) then best, bestZ = score, z end
      end
      zone = bestZ
    end
    local list = byZone[zone]
    byZone[zone] = nil
    visit = visit + 1
    -- the zone's quests and pick-ups first, nearest first; its hand-ins when its work is done
    local work, hand = {}, {}
    for _, it in ipairs(list) do if it.kind == "turnin" then hand[#hand + 1] = it else work[#work + 1] = it end end
    local w, after = walk(work, pos)
    local h, last = walk(hand, after)
    local all = {}
    for _, it in ipairs(w) do all[#all + 1] = it end
    for _, it in ipairs(h) do all[#all + 1] = it end
    local zn = zname(zone)
    for i, it in ipairs(all) do
      local left = #all - i
      local more = left > 0 and ((", %d more here."):format(left)) or ". The last one here."
      if i == 1 and visit == 1 and zone == startZone then
        it.why = "Closest in " .. zn .. more
      elseif i == 1 then
        it.why = ("%s next: %d to do there."):format(zn, #all)
      elseif it.kind == "turnin" and i == #w + 1 and #w > 0 then
        it.why = ("Your work in %s is done: hand in%s"):format(zn, left > 0 and ((", %d more here."):format(left)) or ".")
      elseif it.kind == "accept" then
        it.why = "Pick it up on the way" .. more
      else
        it.why = "Next closest in " .. zn .. more
      end
      if not it.spot then it.why = it.why .. " " .. UR.NO_SPOT end
      ordered[#ordered + 1] = it
    end
    if last then pos = last end
  end
  for _, it in ipairs(spotless) do
    it.why = UR.NO_SPOT
    ordered[#ordered + 1] = it
  end
  return ordered
end

-------------------------------------------------------------------------------
-- The plan, as engine steps
-------------------------------------------------------------------------------
local VERB = { ["do"] = "Work on", turnin = "Hand in", accept = "Pick up" }
local GOAL = { ["do"] = "complete", turnin = "turnin", accept = "accept" }
UR.ACTIONS = { accept = "accept", complete = "do", turnin = "turnin" }   -- a saved step's action -> the kind of entry it is

local function goalAt(goal, spot)
  if spot then
    local x, y = spot.x * 100, spot.y * 100
    if x >= 0 and x <= 100 and y >= 0 and y <= 100 then goal.map, goal.x, goal.y = spot.map, x, y end
  end
  return goal
end

function UR.EngineStep(it)
  local quoted = Panoply.Planner and Panoply.Planner.Quoted and Panoply.Planner.Quoted(it.name) or ('"' .. it.name .. '"')
  local goal = goalAt({ t = GOAL[it.kind], quest = it.id, title = it.name }, it.spot)
  return { title = VERB[it.kind] .. " " .. quoted, note = it.why, goals = { goal } }
end

-- The plan made now: { entries = ordered list, steps = engine steps, summary = one line, info = Collect's counts }
function UR:Plan()
  local info, pos = self:Collect()
  local st = self:State()
  local items = info.items
  local nearbyOn = st.nearby
  if nearbyOn then
    local zones = {}
    for _, it in ipairs(items) do if it.zone then zones[it.zone] = true end end
    if pos and zoneOf(pos.map) then zones[zoneOf(pos.map)] = true end
    local extra = self:Nearby(zones, info.inLog)
    for _, it in ipairs(extra) do items[#items + 1] = it end
  end
  local first = st.first
  if first and not info.inLog[first] then st.first, first = nil, nil end
  local ordered = UR.Order(items, pos, first)
  while #ordered > self.MAX_STEPS do table.remove(ordered) end
  local steps = {}
  for _, it in ipairs(ordered) do steps[#steps + 1] = UR.EngineStep(it) end
  if #steps == 0 then
    steps[1] = { title = "No quest to order right now", note = self:EmptyWhy(info),
                 goals = { { t = "note", text = "Pick up quests, and they are ordered here one zone at a time." } } }
  end
  local plan = { entries = ordered, steps = steps, info = info, summary = self:Summary(info, ordered, pos) }
  self.plan = plan
  return plan
end

function UR:EmptyWhy(info)
  if info.total == 0 then return "Your quest log is empty." end
  return "Every quest in your log is waiting or left out right now."
end

-- "Ordering your 14 quests. Westfall first: 6 to do here. 2 orange quests wait until they turn yellow. 1 group quest left out."
function UR:Summary(info, ordered, pos)
  local parts = {}
  local n = info.total
  parts[1] = n == 1 and "Ordering your 1 quest." or ("Ordering your %d quests."):format(n)
  local firstZone, inFirst = nil, 0
  for _, it in ipairs(ordered) do
    if it.zone and not firstZone then firstZone = it.zone end
    if firstZone and it.zone == firstZone then inFirst = inFirst + 1 end
  end
  if firstZone then
    local where = (pos and zoneOf(pos.map) == firstZone) and "here" or "there"
    parts[#parts + 1] = ("%s first: %d to do %s."):format(zname(firstZone), inFirst, where)
  end
  local o = info.waiting.orange
  if o > 0 then parts[#parts + 1] = o == 1 and "1 orange quest waits until it turns yellow." or ("%d orange quests wait until they turn yellow."):format(o) end
  local function left(k, one, many) local v = info.out[k] if v > 0 then parts[#parts + 1] = v == 1 and one or many:format(v) end end
  left("red", "1 red quest is left out for now.", "%d red quests are left out for now.")
  left("grey", "1 grey quest is left out (Low-level quests is off).", "%d grey quests are left out (Low-level quests is off).")
  left("group", "1 group quest left out.", "%d group quests left out.")
  left("skipped", "1 quest you skipped.", "%d quests you skipped.")
  left("zone", "1 step left out in zones you turned off.", "%d steps left out in zones you turned off.")
  return table.concat(parts, " ")
end

-------------------------------------------------------------------------------
-- Following it: register, open, replace in place
-------------------------------------------------------------------------------
local function liveDef(steps)
  return { id = UR.LIVE_ID, pack = UR.LIVE_PACK, title = UR.LIVE_TITLE, category = "Leveling", author = "Panoply Suite", version = 1, steps = steps }
end

local function tabIndex(E, id)
  local tabs = call(E.GetTabs) or {}
  for i, t in ipairs(tabs) do if t.guideId == id then return i end end
  return nil
end

local function currentId(E)
  local g = call(E.GetGuide)
  return type(g) == "table" and g.id or nil
end

-- The written guide the engine was on before: kept for switching back (the guide source switch's own key)
local function keepLeveling(E)
  local id = currentId(E)
  local c = cdb()
  if c and type(id) == "string" and id ~= UR.LIVE_ID and id:sub(1, #UR.SAVED_PACK + 1) ~= UR.SAVED_PACK .. "/" then c.psLevelingGuide = id end
end

-- Start following From my quests (never in combat; SetMode is the only caller)
function UR:Enter()
  local p, E = engine()
  if not p then return false, self.NEEDS_GUIDE end
  self:RegisterPacks()
  keepLeveling(E)
  local plan = self:Plan()
  local okR, err = call(p.RegisterGuide, liveDef(plan.steps))
  if not okR then Panoply:Debug("user route register", err) return false, "Your quests could not be ordered right now." end
  self.sig = self:Signature()
  if not call(E.OpenTab, UR.LIVE_ID, true) and currentId(E) ~= UR.LIVE_ID then return false, "Your quests could not be ordered right now." end
  return true
end

-- Leave From my quests: the written guide where it was left, and the From my quests tab closed (its quests are not the route then)
function UR:Leave()
  local p, E = engine()
  if not p then return false end
  local pe = PE()
  if currentId(E) == UR.LIVE_ID and pe.SetSource then pe:SetSource("leveling") end
  local i = tabIndex(E, UR.LIVE_ID)
  if i then call(E.CloseTab, i, true) end
  self.plan, self.sig = nil, nil
  return true
end

-- What the plan depends on: the log (each quest and whether it is ready), the level, the zone and the controls
function UR:Signature()
  local parts = { tostring(playerLevel()) }
  local pos = here()
  parts[#parts + 1] = tostring(pos and zoneOf(pos.map))
  for _, q in ipairs(C.IterQuestLog()) do parts[#parts + 1] = tostring(R(q.questID)) .. (R(q.isComplete) and "r" or "") end
  local st = self:State()
  parts[#parts + 1] = "f" .. tostring(st.first) .. (st.nearby and "n" or "")
  local sk = {}
  for id in pairs(st.skip) do sk[#sk + 1] = id end
  table.sort(sk)
  parts[#parts + 1] = "s" .. table.concat(sk, ",")
  local nz = {}
  for id in pairs(st.notZone) do nz[#nz + 1] = id end
  table.sort(nz)
  parts[#parts + 1] = "z" .. table.concat(nz, ",")
  parts[#parts + 1] = "g" .. tostring(db() and db().qpLowLevel) .. tostring(db() and db().groupQuests)
  return table.concat(parts, "|")
end

-- Plan again and put the steps in place (API.ReplaceSteps: same guide, same tab, the player's place, done steps and skips kept).
-- Never in combat: a change in a fight is planned when it ends. force: plan even if nothing it depends on changed.
function UR:Replan(why, force)
  if self:Mode() ~= "quests" then return false end
  if C.InCombat() then self.replanAfterFight = true return false, "combat" end
  local p, E = engine()
  if not p then return false end
  local sig = self:Signature()
  if not force and sig == self.sig and tabIndex(E, UR.LIVE_ID) then return true, "same" end
  local plan = self:Plan()
  local api = p.API
  local ok, err
  if tabIndex(E, UR.LIVE_ID) and api and api.ReplaceSteps then
    ok, err = call(api.ReplaceSteps, UR.LIVE_ID, plan.steps)
  else
    ok, err = self:Enter()
  end
  if ok then self.sig = sig end
  if not ok and err ~= "busy" then Panoply:Debug("user route replan", why, err) end
  if not ok and err == "busy" then self:Queue(why) end
  local pe = PE()
  if pe then pe.stale = true pe:Sync("user route") end
  Panoply:Fire("USER_ROUTE_CHANGED", why)
  return ok and true or false, err
end

-- a change: planned once, a moment later (a burst of quest log events plans once)
function UR:Queue(why)
  if self:Mode() ~= "quests" or self.queued then return end
  self.queued = true
  C.After(self.REPLAN_S, function()
    UR.queued = nil
    UR:Replan(why)
  end)
end

-------------------------------------------------------------------------------
-- Switching the mode
-------------------------------------------------------------------------------
-- -> true | true, "after_combat" | false, why (plain words). mode "mine" follows the My guide `gid` (else the one followed last).
function UR:SetMode(mode, gid)
  if not self.MODES[mode] then return false, "That is not one of the guide choices." end
  if mode == "mine" then
    local c = cdb()
    return self:FollowMine(gid or self.pendingGuide or (c and c.myGuide))
  end
  local cur = self:Mode()
  if C.InCombat() then
    self.pendingGuide = nil
    if mode == cur then self.pending = nil return true end
    if self.pending ~= mode then
      self.pending = mode
      Panoply:Print(self.COMBAT:format(self:Name(mode)))
    end
    return true, "after_combat"
  end
  self.pending, self.pendingGuide = nil, nil
  if mode == cur then return true end
  if mode == "quests" and not self:CanPlan() then return false, self.NEEDS_GUIDE end
  self.switching = true
  local okS, a, b = pcall(self.Switch, self, mode, cur)
  self.switching = nil
  if not okS then Panoply:Debug("user route switch", a) return false, "That guide choice could not be made." end
  return a, b
end

function UR:Switch(mode, cur)
  if cur == "quests" then self:Leave() end
  if cur == "mine" then self:LeaveMine() end
  local c = cdb()
  if mode == "quests" then
    if c then c.guideMode = "quests" end
    local ok, why = self:Enter()
    if not ok then
      if c then c.guideMode = cur ~= "quests" and cur or "leveling" end
      return false, why
    end
  else
    if c then c.guideMode = mode end
    -- back on (or off) the written guide: the engine on the guide the player left, where it was left
    local _, E = engine()
    local pe = PE()
    if E and pe and pe.SetSource and currentId(E) ~= nil and (currentId(E) == UR.LIVE_ID) then pe:SetSource("leveling") end
  end
  self:Apply()
  Panoply:Fire("OPTION_CHANGED", "guideMode", mode)
  return true
end

-- Leave a My guide: the written guide where it was left (the My guide keeps its own place, as every engine guide does)
function UR:LeaveMine()
  local _, E = engine()
  local pe = PE()
  local id = E and currentId(E)
  if pe and pe.SetSource and type(id) == "string" and id:sub(1, #UR.SAVED_PACK + 1) == UR.SAVED_PACK .. "/" then pe:SetSource("leveling") end
end

-- the engine tab of a My guide, closed (a deleted guide)
function UR:CloseTabOf(gid)
  local _, E = engine()
  local i = E and tabIndex(E, UR.SAVED_PACK .. "/" .. tostring(gid))
  if i then call(E.CloseTab, i, true) end
end

-- Follow a My guide (guide mode "mine"). Never in combat: it is followed when the fight ends.
-- -> true | true, "after_combat" | false, why
function UR:FollowMine(gid)
  local s = self:Store(false)
  local rec = type(gid) == "string" and s and s.list[gid]
  if not (rec and UR.ValidRecord(rec)) then return false, "That guide is no longer saved." end
  if C.InCombat() then
    if not (self.pending == "mine" and self.pendingGuide == gid) then Panoply:Print(self.COMBAT_FOLLOW) end
    self.pending, self.pendingGuide = "mine", gid
    return true, "after_combat"
  end
  self.pending, self.pendingGuide = nil, nil
  local c = cdb()
  if self:Mode() == "mine" and c and c.myGuide == gid then
    local _, E0 = engine()
    if E0 and currentId(E0) == UR.SAVED_PACK .. "/" .. gid then return true end
  end
  local p, E = engine()
  if not p then return false, "Your guide needs the guide, which is not available right now." end
  self:RegisterPacks()
  if self.deleted then self.deleted[gid] = nil end
  self:RegisterSaved(gid)
  local cur = self:Mode()
  local id = UR.SAVED_PACK .. "/" .. gid
  self.switching = true
  local okS, a, b = pcall(function()
    if cur == "quests" then self:Leave() end
    keepLeveling(E)
    if not call(E.OpenTab, id, true) and currentId(E) ~= id then return false, "That guide could not be opened." end
    if c then c.guideMode, c.myGuide, c.psAddedGuide = "mine", gid, id end
    return true
  end)
  self.switching = nil
  if not okS then Panoply:Debug("user route follow", a) return false, "That guide could not be opened." end
  if not a then return false, b end
  self:Apply()
  Panoply:Fire("OPTION_CHANGED", "guideMode", "mine")
  Panoply:Fire("MY_GUIDES_CHANGED", gid)
  return true
end

-- every window follows the mode now
function UR:Apply()
  local pe = PE()
  if pe and pe.Active and pe:Active() then
    pe.stale = true
    pe.routeSig = nil
    pe:Sync("guide mode")
    pe:SyncRoute("replan")
  end
  if Panoply.Arrow and Panoply.Arrow.Retarget then pcall(Panoply.Arrow.Retarget, Panoply.Arrow) end
  if Panoply.UI and Panoply.UI.Refresh then pcall(Panoply.UI.Refresh, Panoply.UI) end
end

-------------------------------------------------------------------------------
-- The player's controls
-------------------------------------------------------------------------------
-- the quest the guide is on now (From my quests), or nil
function UR:CurrentQuest()
  local step = Panoply.Engine and Panoply.Engine:LevelStep()
  for _, g in ipairs(step and step.goals or {}) do if g.questID then return g.questID end end
  return nil
end

-- the zone of the step the guide is on now, or nil
function UR:CurrentZone()
  local id = self:CurrentQuest()
  for _, it in ipairs(self.plan and self.plan.entries or {}) do if it.id == id and it.zone then return it.zone end end
  return nil
end

-- the quests of the plan, in order, once each (for Put first): { { id, name, zone } }
function UR:Quests()
  local out, seen = {}, {}
  for _, it in ipairs(self.plan and self.plan.entries or {}) do
    if it.kind ~= "accept" and not seen[it.id] then seen[it.id] = true out[#out + 1] = { id = it.id, name = it.name, zone = it.zone } end
  end
  return out
end

local function after(self, what)
  if C.InCombat() then Panoply:Print("You are in combat. Your quests are ordered again when the fight ends.") self.replanAfterFight = true return true end
  return self:Replan(what, true)
end

function UR:PutFirst(id)
  id = tonumber(id)
  if not id or id <= 0 then return false end
  local st = self:State()
  st.first = id
  st.skip[id] = nil
  return after(self, "put first")
end

function UR:Skip(id)
  id = tonumber(id or self:CurrentQuest())
  if not id or id <= 0 then return false end
  local st = self:State()
  if not st.skip[id] and count(st.skip) >= self.MAX_SKIPS then return false, "You have skipped as many quests as can be kept. Clear the skips first." end
  st.skip[id] = true
  if st.first == id then st.first = nil end
  return after(self, "skip")
end

function UR:NotThisZone(zone)
  zone = tonumber(zone or self:CurrentZone())
  if not zone then return false, "This step has no zone to leave out." end
  local st = self:State()
  if not st.notZone[zone] and count(st.notZone) >= self.MAX_NOT_ZONES then return false, "Too many zones are left out. Clear them first." end
  st.notZone[zone] = true
  return after(self, "not this zone")
end

function UR:ClearMarks()
  local st = self:State()
  st.skip, st.notZone, st.first = {}, {}, nil
  return after(self, "clear")
end

function UR:Nearby_On() return self:State().nearby == true end
function UR:SetNearby(on)
  self:State().nearby = on and true or false
  return after(self, "nearby")
end

-------------------------------------------------------------------------------
-- Save as my guide (PanoplySuiteDB.myGuides): account-wide; each character's place in it is the engine's own
-------------------------------------------------------------------------------
function UR:Store(create)
  -- (as the engine starts, the game has read the saved file in but Panoply.db is not set yet: the saved table itself, read only)
  local d = db() or (not create and type(rawget(_G, "PanoplySuiteDB")) == "table" and _G.PanoplySuiteDB) or nil
  if not d then return nil end
  local s = d.myGuides
  if type(s) ~= "table" then
    if not create then return nil end
    s = { v = 1, order = {}, list = {} }
    d.myGuides = s
  end
  if type(s.order) ~= "table" then s.order = {} end
  if type(s.list) ~= "table" then s.list = {} end
  if s.v == nil then s.v = 1 end
  return s
end

local function wall() return (_G.time and _G.time()) or os.time() end

local function cut(s, max)
  s = tostring(s or ""):gsub("|", "/"):gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", "")
  if #s > max then s = s:sub(1, max) end
  return s
end

-- A saved guide's step from a planned entry (the Plans file's step shape)
function UR.SavedStep(it)
  return { target = { kind = "quest", id = it.id, action = GOAL[it.kind] }, title = cut(it.name, UR.MAX_TITLE) }
end

-- A record is the schema's, with every field checked (Store and Compile read only records this passes)
function UR.ValidRecord(rec)
  if type(rec) ~= "table" or type(rec.id) ~= "string" or not rec.id:match("^[%w][%w%._%-]*$") or #rec.id > 64 then return false end
  if type(rec.title) ~= "string" or rec.title == "" or #rec.title > UR.MAX_TITLE then return false end
  if rec.from ~= "game" and rec.from ~= "app" then return false end
  if type(rec.rev) ~= "number" or rec.rev < 1 or type(rec.edited) ~= "number" then return false end
  if type(rec.steps) ~= "table" or #rec.steps == 0 or #rec.steps > UR.MAX_STEPS then return false end
  for _, s in ipairs(rec.steps) do
    local t = type(s) == "table" and s.target
    if type(t) ~= "table" then return false end
    -- (a step may carry a note; a place its name)
    if s.note ~= nil and (type(s.note) ~= "string" or #s.note > UR.MAX_NOTE) then return false end
    if t.kind == "quest" then
      if type(t.id) ~= "number" or t.id <= 0 or t.id % 1 ~= 0 or not UR.ACTIONS[t.action] then return false end
      if s.title ~= nil and (type(s.title) ~= "string" or #s.title > UR.MAX_TITLE) then return false end
    elseif t.kind == "place" then
      if type(t.map) ~= "number" or t.map <= 0 or t.map % 1 ~= 0 or type(t.x) ~= "number" or type(t.y) ~= "number" or t.x < 0 or t.x > 10000
        or t.y < 0 or t.y > 10000 or t.x % 1 ~= 0 or t.y % 1 ~= 0 then return false end
      if t.name ~= nil and (type(t.name) ~= "string" or #t.name > UR.MAX_PLACE_NAME) then return false end
    else
      return false
    end
  end
  return true
end

-- -> true, gid, title | true, "after_combat" | false, why
function UR:SaveAsGuide(title)
  if self:Mode() ~= "quests" then return false, "Choose Guide: From my quests first, then save it as your guide." end
  if C.InCombat() then
    if not self.saveAfterFight then Panoply:Print("You are in combat. Your guide is saved when the fight ends.") end
    self.saveAfterFight = { title = title }
    return true, "after_combat"
  end
  local plan = self.plan or self:Plan()
  local steps = {}
  for _, it in ipairs(plan.entries) do
    if #steps >= self.MAX_STEPS then break end
    steps[#steps + 1] = UR.SavedStep(it)
  end
  if #steps == 0 then return false, "There is no quest in the order to save yet." end
  local s = self:Store(true)
  if #s.order >= self.MAX_GUIDES then return false, ("You have %d saved guides, the most that can be kept."):format(self.MAX_GUIDES) end
  local now = wall()
  local gid = ("g%d"):format(now)
  local n = 1
  while s.list[gid] do n = n + 1 gid = ("g%d-%d"):format(now, n) end
  local firstZone
  for _, it in ipairs(plan.entries) do if it.zone then firstZone = it.zone break end end
  local base = cut(title, self.MAX_TITLE)
  if base == "" then base = firstZone and ("My quests in " .. zname(firstZone)) or "My quests" end
  local name, k = base, 1
  local taken = {}
  for _, g in pairs(s.list) do if type(g) == "table" and g.title then taken[g.title] = true end end
  -- (the number always fits: base is cut to leave room for it, and the count is bounded)
  while taken[name] and k < 999 do k = k + 1 name = cut(cut(base, self.MAX_TITLE - 4) .. " " .. k, self.MAX_TITLE) end
  local info = C.PlayerInfo()
  local rec = { id = gid, title = name, flavor = C.Flavor(), faction = info.faction, rev = 1, edited = now, from = "game", steps = steps }
  if not UR.ValidRecord(rec) then return false, "That guide could not be saved." end
  s.list[gid] = rec
  table.insert(s.order, 1, gid)
  self:RegisterSaved(gid)
  Panoply:Print(("Saved as your guide: %s (%d steps). Any character on this account can follow it."):format(name, #steps))
  Panoply:Fire("MY_GUIDES_CHANGED", gid)
  return true, gid, name
end

-- A saved guide as an engine guide (pack "panoply", id "panoply/<gid>"): quest steps placed from our quest data now, a place a go-to
function UR.Compile(rec)
  local steps = {}
  local pos = here()
  for _, s in ipairs(rec.steps) do
    local t = s.target
    if t.kind == "quest" then
      local kind = UR.ACTIONS[t.action]
      local name = (type(s.title) == "string" and s.title ~= "") and s.title or UR.QuestName(t.id, nil)
      local work, fin = UR.Spots(t.id, kind == "turnin", pos)
      local spot = kind == "turnin" and fin or work
      if kind == "accept" then
        local QD = Panoply.QuestData
        local q = QD and QD.Available and QD:Available() and QD:GetQuest(t.id)
        local okG, givers = false, nil
        if q then okG, givers = pcall(QD.GiverSpots, QD, q) end
        spot = nearest(okG and givers or {}, pos)
      end
      local note = (type(s.note) == "string" and s.note ~= "") and s.note or nil
      local why = note
      if not spot then why = note and (note .. " " .. UR.NO_SPOT) or UR.NO_SPOT end
      local it = { id = t.id, name = name, kind = kind, spot = spot, why = why }
      steps[#steps + 1] = UR.EngineStep(it)
      if spot then pos = spot end
    else
      local nm = type(t.name) == "string" and t.name ~= "" and t.name or "Your spot"
      local note = (type(s.note) == "string" and s.note ~= "") and s.note or nil
      steps[#steps + 1] = { title = "Go to " .. nm, note = note, goals = { { t = "goto", map = t.map, x = t.x / 100, y = t.y / 100, text = nm } } }
    end
  end
  return { id = UR.SAVED_PACK .. "/" .. rec.id, pack = UR.SAVED_PACK, title = rec.title, category = "Leveling", author = "Panoply Suite",
           version = rec.rev, steps = steps }
end

-- Register one saved guide (or every one) with the engine, so the Added guide source lists and follows it
function UR:RegisterSaved(gid)
  local p = P()
  if type(p) ~= "table" or type(p.RegisterGuide) ~= "function" then return 0 end
  self:RegisterPacks()
  local s = self:Store(false)
  if not s then return 0 end
  local n = 0
  for _, id in ipairs(s.order) do
    local rec = s.list[id]
    if (gid == nil or id == gid) and UR.ValidRecord(rec) then
      local def = UR.Compile(rec)
      local G = p.Guides
      local api = p.API
      -- a guide already registered (a login after the engine's start) takes the places found now, in place
      if G and G.Get and call(G.Get, def.id) and api and api.ReplaceSteps then
        if call(api.ReplaceSteps, def.id, def.steps) then n = n + 1 end
      elseif call(p.RegisterGuide, def) then
        n = n + 1
      end
    end
  end
  return n
end

function UR:SavedList()
  local s = self:Store(false)
  local out = {}
  for _, id in ipairs(s and s.order or {}) do
    local rec = s.list[id]
    if UR.ValidRecord(rec) then out[#out + 1] = { id = id, title = rec.title, steps = #rec.steps, from = rec.from } end
  end
  return out
end

-------------------------------------------------------------------------------
-- Automatic accept and hand-in (Engine/Automation.lua asks here first)
-------------------------------------------------------------------------------
-- nil: the written guide decides (mode "leveling"). Else true or false for quest `id` and action "accept" | "turnin":
--   "off"     nothing is accepted and nothing is handed in for the player;
--   "quests"  a hand-in of a quest in the log, and an accept of a "Pick up nearby quests" step of the order; nothing else.
--   "mine" an accept of a quest the followed My guide picks up; a hand-in of a quest it works on or hands in.
function UR:WantsQuest(action, id)
  local mode = self:Mode()
  if mode == "leveling" then return nil end
  id = tonumber(R(id))
  if not id or id <= 0 then return false end
  if mode == "off" then return false end
  -- A My guide accepts the quests it picks up and hands in the quests it works on or hands in
  if mode == "mine" then
    local rec = self:Followed()
    for _, s in ipairs(rec and rec.steps or {}) do
      local t = s.target
      if t.kind == "quest" and t.id == id then
        if action == "accept" and t.action == "accept" then return true end
        if action == "turnin" and (t.action == "turnin" or t.action == "complete") then return true end
      end
    end
    return false
  end
  local entries = self.plan and self.plan.entries or {}
  for _, it in ipairs(entries) do
    if it.id == id then
      if action == "turnin" and it.kind == "turnin" then return true end
      if action == "accept" and it.kind == "accept" then return true end
    end
  end
  return false
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
for _, ev in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA" }) do
  Panoply:On(ev, function() if UR:Mode() == "quests" then UR:Queue(ev) end end)
end

Panoply:On("PLAYER_REGEN_ENABLED", function()
  if C.InCombat() then return end
  local m = UR.pending
  if m then
    UR.pending = nil
    local ok, why = UR:SetMode(m, m == "mine" and UR.pendingGuide or nil)
    if ok then Panoply:Print(("Your guide is now: %s."):format(UR:Name(m))) else Panoply:Print(why or "That guide choice could not be made.") end
  end
  local save = UR.saveAfterFight
  if save then
    UR.saveAfterFight = nil
    local ok, why = UR:SaveAsGuide(save.title)
    if not ok then Panoply:Print(why) end
  end
  if UR.replanAfterFight then
    UR.replanAfterFight = nil
    UR:Replan("after combat", true)
  end
end)

Panoply:Listen("OPTION_CHANGED", function(key)
  if (key == "qpLowLevel" or key == "groupQuests") and UR:Mode() == "quests" then UR:Queue(key) end
end)

-- The packs and the saved guides reach the engine as it starts (before it opens the saved tabs at login), so a saved guide
-- followed before a /reload is open again after it. At login the saved guides are placed again with our quest data, and a
-- character on From my quests gets its order back.
local B = rawget(_G, "PanoplySuiteBundle")
if B and B.OnStart then
  B.OnStart(function()
    UR:RegisterPacks()
    UR:RegisterSaved()
  end)
end

-- called by Engine/PanoplyGuideEngine.lua at the end of PS:OnLogin
function UR:OnEngineLogin()
  self:RegisterPacks()
  self:RegisterSaved()
  -- A character on a My guide is on it again; a guide deleted on another character brings the leveling guide back
  if self:Mode() == "mine" then
    local _, E = engine()
    if not E then return end
    local rec, gid = self:Followed()
    if not rec then
      local c, pe = cdb(), PE()
      if c then c.guideMode = "leveling" end
      self.switching = true
      if pe and pe.SetSource then pcall(pe.SetSource, pe, "leveling") end
      self.switching = nil
      Panoply:Print(self.NO_GUIDE_SAVED)
      self:Apply()
      return
    end
    local id = UR.SAVED_PACK .. "/" .. gid
    if currentId(E) ~= id then
      -- (a login in a fight: the guide is opened when it ends)
      if C.InCombat() then self.pending, self.pendingGuide = "mine", gid return end
      call(E.OpenTab, id, true)
    end
    return
  end
  if self:Mode() == "quests" then
    if not self:CanPlan() then return end
    local _, E = engine()
    if tabIndex(E, UR.LIVE_ID) then self:Replan("login", true) else self:Enter() end
  end
end
