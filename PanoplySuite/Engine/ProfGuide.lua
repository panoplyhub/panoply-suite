-- Panoply Suite ProfGuide: turns a profession plan into LIVE guide steps with the arrow.
-- It looks at your skill, cap, known recipes, bags/bank/mail and position every time something
-- changes, and produces the queue of what to do right now:
--   learn the profession -> train the next rank -> get tools -> learn the recipe ->
--   fetch / buy / mine / smelt / farm missing materials -> craft N x item (skill A->B).
-- Because the queue is rebuilt from live state, steps auto-advance on skill-ups, item counts and
-- training, and missing materials re-insert gather or buy steps on their own.
-- Modes: "interleave" (profession steps take over the guide when they are close by),
--        "only" (professions only) and "off" (floating tracker only).
local ADDON, Panoply = ...
local G = { queue = {}, snoozed = {}, plans = {} }
Panoply.ProfGuide = G
local PD, C, U = Panoply.ProfData, Panoply.Compat, Panoply.Util

G.NEAR_SECONDS = 90          -- interleave: take over when the step is this close (travel time)
G.ROUTE_RADIUS = 40          -- yards: hotspot reached, point the arrow at the next one
G.SNOOZE_SECONDS = 900
G.MODES = { "interleave", "only", "off" }
G.MODE_LABELS = { interleave = "Mixed with levelling", only = "Professions only", off = "Tracker only" }

local function PR() return Panoply.Professions end
local function now() return (_G.GetTime and GetTime()) or 0 end
local function money(c) return U.FormatMoney(c or 0) end
-- (0.9.9.9) a price as words, or nil when nothing is known: PD.Price answers 0 for "unknown", which must never read as "0c"
local function knownMoney(id)
  local p = PD.ItemPrice(id)
  if not (p and p > 0) then p = PD.Price(id) end
  if p and p > 0 then return money(p) end
  return nil
end
G.KnownMoney = knownMoney
local function mapName(m) return (m and C.MapName(m)) or "the world" end
local function plural(n, word) return n == 1 and word or (word:gsub("y$", "ie") .. "s") end

-------------------------------------------------------------------------------
-- Which profession are we guiding?
-------------------------------------------------------------------------------
-- Which guide is active, per character: "leveling", "professions" or "both" (profession steps
-- woven into the route when close by). Each guide keeps its own place: the levelling route keeps
-- its step index, and the profession guide is rebuilt from your skill, bags and trainers, so
-- switching back resumes exactly where you were.
G.GUIDES = { "leveling", "professions", "both" }
G.GUIDE_LABELS = { leveling = "Leveling", professions = "Professions", both = "Both" }
G.GUIDE_TO_MODE = { leveling = "off", professions = "only", both = "interleave" }
G.MODE_TO_GUIDE = { off = "leveling", only = "professions", interleave = "both" }

function G:Active()
  local a = Panoply.cdb and Panoply.cdb.activeGuide
  if G.GUIDE_TO_MODE[a] then return a end
  return G.MODE_TO_GUIDE[(Panoply.db and Panoply.db.profGuide) or "interleave"] or "both"
end
function G:Mode() return G.GUIDE_TO_MODE[self:Active()] end

-- Switch the active guide (and optionally the profession it follows).
function G:SetActive(guide, prof)
  if not G.GUIDE_TO_MODE[guide] or not Panoply.cdb then return false end
  local before = self:Active()
  Panoply.cdb.activeGuide = guide
  if Panoply.db then Panoply.db.profGuide = G.GUIDE_TO_MODE[guide] end   -- default for characters without a choice yet
  if prof then Panoply.cdb.profTrack = prof; self.forced = nil end
  if guide == "leveling" then self.forced = nil end
  self:Refresh("switch")
  -- back on the route: catch up with anything already done, then carry on from the saved step
  if guide ~= "professions" and Panoply.Engine then Panoply.Engine:Check() end
  if Panoply.Arrow and Panoply.Arrow.Refresh then pcall(Panoply.Arrow.Refresh, Panoply.Arrow) end
  Panoply:Fire("GUIDE_SWITCHED", guide, before)
  Panoply:Fire("OPTION_CHANGED", "activeGuide")
  return true
end

-- Flip between the levelling and the profession guide ("Both" flips to Leveling).
function G:Switch()
  local a = self:Active()
  local nxt = a == "leveling" and "professions" or "leveling"
  self:SetActive(nxt)
  return nxt
end

-- Next detected profession that has a plan (the cycle button on the guide window).
function G:CycleProfession()
  local list = self:Chosen()
  if #list == 0 then return nil end
  local cur = self:Tracked()
  local i = 1
  for k, n in ipairs(list) do if n == cur then i = k end end
  local nxt = list[(i % #list) + 1]
  if Panoply.cdb then Panoply.cdb.profTrack = nxt end
  self.forced = nil
  self:Refresh("track")
  Panoply:Fire("OPTION_CHANGED", "profTrack")
  return nxt
end

function G:Chosen()
  local out = {}
  local ch = Panoply.cdb and Panoply.cdb.professions or {}
  for _, k in ipairs({ "primary", "secondary" }) do
    for _, n in ipairs(ch[k] or {}) do if PD[n] and PD[n].ranks then out[#out + 1] = n end end
  end
  return out
end

-- Crafting professions first (a crafting plan pulls its gathering partner along through materials).
function G:Tracked()
  local t = Panoply.cdb and Panoply.cdb.profTrack
  local chosen = self:Chosen()
  for _, n in ipairs(chosen) do if n == t then return n end end
  for _, n in ipairs(chosen) do if PD[n].kind == "crafting" and not PD.SECONDARY[n] then return n end end
  return chosen[1]
end

function G:SetTracked(name)
  if Panoply.cdb then Panoply.cdb.profTrack = name end
  self:Refresh("track")
end

-------------------------------------------------------------------------------
-- Plans (cached; recomputed when skill, cap, strategy or level change)
-------------------------------------------------------------------------------
function G:PlanFor(profName)
  local P = PR()
  local rank, max = P:CurrentSkill(profName)
  local S = Panoply.State
  -- Each profession has its own plan (Engine/ProfPlans.lua); the old global choice is where it starts
  local strategy = (Panoply.ProfPlans and Panoply.ProfPlans:Strategy(profName)) or (Panoply.db and Panoply.db.profStrategy) or "cheapest"
  local spec = Panoply.cdb and Panoply.cdb.profSpec and Panoply.cdb.profSpec[profName] or ""
  -- The profession's goal (a plan sent from the companion app keeps one: Engine/ProfPlans.lua PP:Goal) is where the
  -- plan stops, so the guide's next step is the one that plan shows. Once the skill reaches it, the plan runs to 300 again.
  local goal = Panoply.ProfPlans and Panoply.ProfPlans.Goal and Panoply.ProfPlans:Goal(profName)
  local target = (goal and (not rank or goal > rank)) and goal or 300
  -- (and what you have: a plan from your skill starts with it, and its shopping list takes it off; G:StockSig)
  local key = table.concat({ profName, rank or 0, max or 0, strategy, spec, S.level or 1, P:CurrentSkill("Mining") and 1 or 0, self:StockSig(profName), target }, "|")
  local c = self.plans[profName]
  if c and c.key == key then return c.plan end
  local plan = P:PlanForPlayer(profName, "current", target, { strategy = strategy })
  self.plans[profName] = { key = key, plan = plan }
  return plan
end

function G:Invalidate() self.plans = {} end

-- Your stock of everything a crafting profession's recipes use, as one string (with the Include bank switch): the plan is worked
-- out again when it changes. "" for gathering and fishing (their plans use no materials).
function G:StockSig(profName)
  local prof = PD[profName]
  if not (prof and prof.kind == "crafting") then return "" end
  local ids = prof._stockIds
  if not ids then
    local seen = {}
    ids = {}
    for _, r in ipairs(prof.recipes or {}) do
      for id in pairs(r.reagents or {}) do if not seen[id] then seen[id] = true ids[#ids + 1] = id end end
      if r.makes and not seen[r.makes] then seen[r.makes] = true ids[#ids + 1] = r.makes end
    end
    table.sort(ids)
    prof._stockIds = ids
  end
  local P = PR()
  local out = { P:IncludeBank() and "B" or "b" }
  local bankOf = P:BankReader()
  for _, id in ipairs(ids) do
    local n = P:Stock(id, bankOf)
    if n > 0 then out[#out + 1] = id .. "=" .. n end
  end
  return table.concat(out, ",")
end

-------------------------------------------------------------------------------
-- Step helpers
-------------------------------------------------------------------------------
local function spotStep(step, spot)
  if spot then step.mapID, step.x, step.y = spot.map, spot.x, spot.y end
  return step
end

local function npcWhere(spot)
  if not spot then return "" end
  return (spot.name or "the trainer") .. " in " .. mapName(spot.map)
end

-------------------------------------------------------------------------------
-- Trainers of the player's own side. The profession data's `npcs` lists hold only Alliance-side
-- NPCs (tools/build_profdata.py); its `allNpcs` lists (new) hold both sides, and every NPC record carries its side ("A", "H",
-- "AH"). Every trainer step picks the nearest trainer the player's side may use, in the order of the Professions page's starter
-- picker (UI/ProfPage.lua): this zone, then the player's own capital cities, then anywhere else; none known -> "ask a guard"
-- (no coordinates). An enemy trainer is never offered, and an NPC whose side is unknown counts as not friendly.
-------------------------------------------------------------------------------
-- the capital cities of each side (the same maps as UI/ProfPage.lua's PUI.CAPITALS)
G.CAPITALS = { Alliance = { [1453] = true, [1455] = true, [1457] = true }, Horde = { [1454] = true, [1456] = true, [1458] = true } }
G.TRAINER_COPY = {
  learn = "Learn %s (%s): ask a city guard for a trainer",
  train = "Train %s %s (%s): ask a city guard for a trainer",
  recipe = "Learn %s (%s): ask a city guard for a %s trainer",
  guard = "No trainer of your side is known nearby. City guards mark the trainer on your map.",
}
local function playerFaction() return _G.UnitFactionGroup and _G.UnitFactionGroup("player") or nil end
-- may the player use this NPC? The quest data's own side first (Engine/QuestData.lua, as the starter picker asks it), else the
-- profession data's side for it (rec, or its PD.WORLD record). Unknown side, or no side for the player: not friendly.
function G.NpcFriendly(id, rec)
  local f = playerFaction()
  local me = (f == "Horde" and "H") or (f == "Alliance" and "A") or nil
  if not me then return false end
  -- a person the guide engine's profession guides place: the side those guides give them
  local es = type(id) == "number" and PD.EngineSpot and PD.EngineSpot(id)
  if es and type(es.side) == "string" and es.side ~= "" then return es.side:find(me, 1, true) ~= nil end
  local QD = Panoply.QuestData
  if type(id) == "number" and QD and QD.NpcFriendly then
    local ok, v = pcall(QD.NpcFriendly, QD, id)
    if ok and v ~= nil then return v == true end
  end
  local side = rec and rec.side
  if side == nil and type(id) == "number" then
    local w = PD.World().npcs[id]
    side = w and w.side
  end
  return type(side) == "string" and side:find(me, 1, true) ~= nil
end
-- the NPC ids a rank or recipe offers: both sides' list where the data has it, else the old list
local function npcIds(rec) return rec and (rec.allNpcs or rec.npcs) or {} end
-- WoW Forever only: profession trainers only Forever has, from a `trainers` table in the data add-on's Professions/Forever.lua.
-- No such table ships in this release, so this returns {}. A listed trainer's rank is not known: offered only to learn the profession.
function G:ForeverTrainers(profName)
  if not (C.IsForever and C.IsForever()) then return {} end
  local ext = rawget(_G, "PanoplySuiteQuestData")
  local F = type(ext) == "table" and ext.ProfDataForever
  local t = type(F) == "table" and type(F.trainers) == "table" and F.trainers[profName]
  return type(t) == "table" and t or {}
end
-- The nearest NPC of `ids` (and `extra` records { npc, name, map, x, y, side }) the player's side may use, by travel time:
-- in this zone first, then in the player's own capitals, then anywhere. Returns spot (with .t), where ("zone" | "city" |
-- "near"), or nil, "guard" when none is known.
function G:FriendlyNearest(ids, pos, extra)
  pos = pos or Panoply.State.pos
  local caps = G.CAPITALS[playerFaction() or ""] or {}
  local here = pos and pos.map
  local best = {}
  local function consider(s)
    s.t = PD.Travel(pos, s)
    local tier = (here and s.map == here and "zone") or (caps[s.map] and "city") or "near"
    if not best[tier] or s.t < best[tier].t then best[tier] = s end
  end
  for _, id in ipairs(ids or {}) do
    if G.NpcFriendly(id) then
      local s = PD.PersonSpot(id)   -- where the guide engine's guides place them, else our own place
      if s and s.map then consider(s) end
    end
  end
  for _, e in ipairs(extra or {}) do
    if type(e) == "table" and e.map and G.NpcFriendly(e.npc, e) then
      consider({ map = e.map, x = e.x, y = e.y, name = e.name, npc = e.npc, side = e.side })
    end
  end
  for _, tier in ipairs({ "zone", "city", "near" }) do
    if best[tier] then return best[tier], tier end
  end
  return nil, "guard"
end

-- Who to go to for a rank, a recipe or an item: the published guide's people first, then the guide engine's
-- profession guides, then our own list `ids` (PD.Who gives the first two). Each list is asked in turn for the nearest person
-- of your side (this zone, your capitals, anywhere); the first that has one answers. kind "rank" (key: the rank's number),
-- "learn" (key: the recipe's spell id), "item" (key: the item id). Returns spot, where, and "guide" | "engine" | "own".
function G:NearestFor(kind, profName, key, ids, pos, extra)
  for _, list in ipairs(PD.Who and PD.Who(kind, profName, key) or {}) do
    if list.from == "pool" then
      -- a tool or a material: the guide's sellers, the guide engine's and ours are one list; the nearest of your side answers
      local all, seen, mine = {}, {}, {}
      for _, i in ipairs(list.ids) do seen[i] = true; all[#all + 1] = i end
      for _, i in ipairs(ids or {}) do if not seen[i] then seen[i] = true; mine[i] = true; all[#all + 1] = i end end
      local s, where = self:FriendlyNearest(all, pos, extra)
      -- a seller the guide names who is as near as anybody (in this zone, or in one of your capitals when that is where the
      -- nearest one is): the guide's seller it is
      if s and not list.guide[s.npc] and (where == "zone" or where == "city") then
        local named = {}
        for id in pairs(list.guide) do named[#named + 1] = id end
        table.sort(named)
        local g, gw = self:FriendlyNearest(named, pos)
        if g and gw == where then s = g end
      end
      if s then s.from = (list.guide[s.npc] and "guide") or (mine[s.npc] and "own") or "engine" end
      return s, where, s and s.from or nil
    end
    local s, where = self:FriendlyNearest(list.ids, pos)
    if s then
      s.from = list.from
      return s, where, list.from
    end
  end
  local s, where = self:FriendlyNearest(ids, pos, extra)
  if s then s.from = "own" end
  return s, where, s and "own" or nil
end

-------------------------------------------------------------------------------
-- Vendors of the player's own side. Items' `vendors` and vendor recipes' `npcs` hold only
-- Alliance-side NPCs; the new `allVendors` (items) and `allNpcs` (recipes) hold both sides, with `limitedVendors` /
-- `limitedNpcs` naming the ones with limited stock. Every "Buy from a vendor" step (materials, tools, recipes) takes the nearest
-- vendor of your side by G:FriendlyNearest (this zone, your capitals, anywhere); none known -> "ask a city guard" (no spot).
-------------------------------------------------------------------------------
G.VENDOR_COPY = {
  material = "Buy %d x %s: ask a city guard for a trade goods vendor",
  tool = "Buy a %s (%s): ask a city guard for a trade goods vendor",
  recipe = "Buy %s (%s): ask a city guard for a %s supplies vendor",
  guard = "No vendor of your side is known nearby. City guards mark vendors on your map; the Auction House may have it too.",
}
-- does the chosen vendor have limited stock? The per-vendor list where the data has both sides' list, else the old flag
local function limitedAt(v, all, list, old)
  if not all then return old and true or false end
  if not v then return false end
  for _, id in ipairs(list or {}) do if id == v.npc then return true end end
  return false
end

-- the first words of a Use what you have step's explanation: the materials and where they are
G.USE_WHY = "You already have the materials: %s. This recipe still gives skill, so use them up before you buy anything."
-- on a step that gets a material while Include bank is off: what the bank and the mail hold ("5 more in bank, 4 in mail")
G.BANK_NOTE = "You have %s; turn on Include bank on the Professions page to count it."

-- where: "stock" (materials: what counts with the Include bank switch, PR:Stock), "bags", or "all" (anything you own anywhere:
-- a rank book, a recipe)
local function haveGoal(id, count, where, label)
  return { type = "have", itemID = id, count = count, where = where or "stock", label = label or PD.ItemName(id) }
end

local function profSkillGoal(profName, to, made)
  return { type = "profskill", prof = profName, skillLine = PD.SKILL_LINES[profName], skill = to, made = made }
end

function G:NewStep(profName, kind, key, title, why)
  return { kind = kind, isProf = true, prof = profName, key = profName .. ":" .. key, title = title, why = why, goals = {} }
end

-------------------------------------------------------------------------------
-- Goal types used by profession steps
-------------------------------------------------------------------------------
local Goals = Panoply.Goals
Goals.eval.have = function(g, s)
  local n
  if g.where == "bags" then n = PR():HaveInBags(g.itemID) elseif g.where == "all" then n = PR():Have(g.itemID) else n = PR():Stock(g.itemID) end
  g.current = n
  g.text = ("%s: %d/%d"):format(g.label or PD.ItemName(g.itemID), math.min(n, g.count), g.count)
  return n >= (g.count or 1) and Goals.DONE or Goals.TODO
end
Goals.eval.profskill = function(g, s)
  local r = s.skills[g.skillLine] or s.skills[g.prof] or 0
  local parts = { ("%s %d/%d"):format(g.prof, r, g.skill) }
  if g.made then
    local m = Panoply.cdb and Panoply.cdb.profMade and Panoply.cdb.profMade[g.made.key] or 0
    local base = g.made.base or 0
    local done = math.max(0, m - base)
    parts[#parts + 1] = ("%d of %d made"):format(math.min(done, g.made.total), g.made.total)
  end
  g.text = table.concat(parts, "  -  ")
  return r >= (g.skill or 1) and Goals.DONE or Goals.TODO
end
Goals.eval.skillmax = function(g, s)
  local m = s.skillMax and (s.skillMax[g.skillLine] or s.skillMax[g.prof]) or 0
  return m >= (g.max or 1) and Goals.DONE or Goals.TODO
end
Goals.eval.recipe = function(g, s)
  return (g.confirmed or PR():KnowsRecipe(g.prof, g.recipe)) and Goals.DONE or Goals.TODO
end
Goals.eval.hasprof = function(g, s)
  local r = s.skills[g.skillLine] or s.skills[g.prof]
  return (r and r > 0) and Goals.DONE or Goals.TODO
end
-- Moving hotspot: the arrow walks a loop of spawn clusters; never blocks the step.
Goals.eval.route = function(g, s)
  local pts = g.points or {}
  if #pts == 0 then return Goals.TODO end
  g.i = g.i or 1
  -- Gathering module: head for the nearest node of this kind you (or the database) know about.
  local Gat = Panoply.Gathering
  if g.node and Gat and Gat.active and s.pos and s.pos.map == g.map then
    local n, d = Gat:Nearest(g.node, s.pos)
    if n then
      g.mapID, g.x, g.y = g.map, n[3], n[4]
      g.nearest = n
      g.text = ("Nearest %s: %d yards"):format(n[2] or g.label or "node", math.floor((d or 0) + 0.5))
      return Goals.TODO
    end
  end
  g.nearest = nil
  local p = pts[g.i]
  if s.pos and p then
    local d = Panoply.Nav.Distance(s.pos.map, s.pos.x, s.pos.y, g.map, p[1], p[2])
    if d and d <= G.ROUTE_RADIUS then g.i = g.i % #pts + 1; p = pts[g.i] end
  end
  g.mapID, g.x, g.y = g.map, p[1], p[2]
  g.text = ("%s: spot %d of %d"):format(g.label or "Route", g.i, #pts)
  return Goals.TODO
end

-------------------------------------------------------------------------------
-- Materials: expand a need into buy / bank / mine / smelt / farm / craft steps
-------------------------------------------------------------------------------
local function nodeFor(oreID, miningRank)
  local best
  for _, n in ipairs(PD.Mining and PD.Mining.nodes or {}) do
    for _, o in ipairs(n.oreIds or {}) do
      if o == oreID and not PR().RARE_NODES[n.name] and not n.name:find("^Ooze") then
        if not best or (n.learn or 0) < (best.learn or 0) then best = n end
      end
    end
  end
  return best
end

local function bestZone(zones, level)
  local pos = Panoply.State.pos
  local best, bestScore
  for _, z in ipairs(zones or {}) do
    local danger = (z.minLevel or 1) > (level or 60) + 3
    local score = (danger and 1e6 or 0) + ((pos and z.map == pos.map) and 0 or 1000) - (z.count or 0)
    if not bestScore or score < bestScore then best, bestScore = z, score end
  end
  return best
end

local function routeGoal(zone, label, node)
  if not zone or not zone.route or #zone.route == 0 then return nil end
  return { type = "route", hint = true, map = zone.map, points = zone.route, label = label, node = node }
end

function G:AddMaterialSteps(out, profName, prof, need, ctx, depth)
  depth = depth or 0
  local P = PR()
  local pos = Panoply.State.pos
  local level = Panoply.State.level or 1
  local ids = U.Keys(need)
  table.sort(ids)
  local later = {}
  for _, id in ipairs(ids) do
    local n = need[id]
    -- your stock: the bags; with Include bank on, the bank and the mail too (then "Take N from your bank or mailbox")
    local have, bags, bank, mail = P:Stock(id)
    local name = PD.ItemName(id)
    local out0, later0 = #out, #later
    if have >= n then
      if bags < n then
        local st = self:NewStep(profName, "profbank", "bank:" .. id, ("Take %d x %s from your bank or mailbox"):format(n - bags, name),
          "You already own enough; it just needs to be in your bags to craft with.")
        st.goals[1] = haveGoal(id, n, "bags")
        out[#out + 1] = st
      end
    else
      local missing = n - have
      local c = P:ReagentCost(prof, id, ctx)
      local it = PD.Item(id) or {}
      -- You already hold what it is made from (cloth for bolts): make it rather than buy it.
      -- The nearest vendor of your side (both sides' list where the data has it)
      local vids = it.allVendors or it.vendors
      local v, vwhere
      if vids and #vids > 0 then v, vwhere = self:NearestFor("item", profName, id, vids, pos) end
      local mk = P:Maker(prof, id)
      if mk and c.how ~= "craft" and P:Usable(profName, prof, mk, ctx) then
        local crafts, enough = math.ceil(missing / (mk.count or 1)), true
        for rid, rn in pairs(mk.reagents or {}) do if P:Stock(rid) < rn * crafts then enough = false end end
        if enough then c = { how = "craft", recipe = mk } end
      end
      if c.how == "craft" and depth < 3 then
        local m = c.recipe
        local crafts = math.ceil(missing / (m.count or 1))
        local sub = {}
        for rid, rn in pairs(m.reagents or {}) do sub[rid] = (sub[rid] or 0) + rn * crafts end
        self:AddMaterialSteps(out, profName, prof, sub, ctx, depth + 1)
        local st = self:NewStep(profName, "profcraft", "mid:" .. id, ("Make %d x %s"):format(missing, name),
          ("You need %d %s for the next crafts; make them from the materials above."):format(n, name))
        st.goals[1] = haveGoal(id, n)
        self:AttachFocus(st, m.focus, pos)
        later[#later + 1] = st
      elseif c.how == "smelt" and depth < 3 then
        local m = c.recipe
        local crafts = math.ceil(missing / (m.count or 1))
        local sub = {}
        for rid, rn in pairs(m.reagents or {}) do sub[rid] = (sub[rid] or 0) + rn * crafts end
        self:AddMaterialSteps(out, profName, PD.Mining, sub, ctx, depth + 1)
        local st = self:NewStep(profName, "profsmelt", "smelt:" .. id, ("Smelt %d x %s at a forge"):format(missing, name),
          ("Open Mining (Smelting) at a forge. Smelting also gives Mining skill while it is not grey."))
        st.goals[1] = haveGoal(id, n)
        self:AttachFocus(st, "forge", pos)
        later[#later + 1] = st
      elseif c.how == "mine" and nodeFor(id) then
        local mr = P:CurrentSkill("Mining") or 0
        local node = nodeFor(id, mr)
        if node and mr >= math.max(node.learn or 1, 1) then
          self:ToolSteps(out, "Mining", PD.Mining, PD.Mining.tools or { 2901 }, pos)
          local z = bestZone(node.zones, level)
          local st = self:NewStep(profName, "profgather", "mine:" .. id,
            ("Mine %s in %s (%s: %d/%d)"):format(node.name:gsub("Vein$", "Veins"):gsub("Deposit$", "Deposits"), z and z.name or "the hills", name, math.min(have, n), n),
            ("Follow the arrow round the spawn spots. Every vein you mine also raises your Mining."))
          st.goals[1] = haveGoal(id, n)
          local rg = routeGoal(z, node.name .. " spots", node.name)
          if rg then st.goals[2] = rg; spotStep(st, { map = z.map, x = z.route[1][1], y = z.route[1][2] }) end
          st.gather = true
          st.zoneMap = z and z.map
          out[#out + 1] = st
        elseif mr == 0 then
          out[#out + 1] = self:LearnProfessionStep("Mining", PD.Mining, pos)
        else
          -- Mining too low for this ore: level Mining first (or buy it).
          local ah, ahWhere = PD.NearestAuctioneer(pos)   -- an auctioneer of your side or a neutral one
          local st = self:NewStep(profName, "profgather", "minelvl:" .. id,
            ("Raise Mining to %d to mine %s (now %d), or buy %d x %s"):format(math.max(node.learn or 1, 1), node.name, mr, missing, name),
            "Your Mining is behind your crafting. The Mining plan below gets you there; the Auction House is the quick alternative." .. (ah and "" or (" " .. PD.AH_COPY.guard)))
          st.goals[1] = haveGoal(id, n)
          st.goals[2] = { type = "profskill", hint = true, prof = "Mining", skillLine = PD.SKILL_LINES.Mining, skill = math.max(node.learn or 1, 1) }
          spotStep(st, ah)
          st.auction, st.auctionWhere = ah, ah and ahWhere or "guard"
          st.gather = true
          out[#out + 1] = st
        end
      elseif v and (c.how == "vendor" or not it.farm) then
        local st = self:NewStep(profName, "profbuy", "buy:" .. id, ("Buy %d x %s from %s"):format(missing, name, npcWhere(v)),
          ("%s%s."):format(knownMoney(id) and (knownMoney(id) .. " each") or "Price not known yet", limitedAt(v, it.allVendors, it.limitedVendors, it.limited) and " (limited stock: buy what they have, it restocks)" or ""))
        st.goals[1] = haveGoal(id, n)
        spotStep(st, v)
        st.vendor, st.vendorWhere = v, vwhere
        out[#out + 1] = st
      elseif vids and #vids > 0 and c.how == "vendor" then
        -- A vendor item, but no vendor of your side is known: ask a guard (no spot, never the other side's vendor)
        local st = self:NewStep(profName, "profbuy", "buy:" .. id, G.VENDOR_COPY.material:format(missing, name),
          ("%s. %s"):format(knownMoney(id) and (knownMoney(id) .. " each") or "Price not known yet", G.VENDOR_COPY.guard))
        st.goals[1] = haveGoal(id, n)
        st.vendorWhere = "guard"
        local ah, ahWhere = PD.NearestAuctioneer(pos)   -- an auctioneer of your side or a neutral one (none: no alt)
        st.alt, st.auction, st.auctionWhere = ah, ah, ah and ahWhere or "guard"
        out[#out + 1] = st
      elseif PD.IsDisenchantMat(id) then
        local src = PD.DisenchantSources(id)[1]
        local ah, ahWhere = PD.NearestAuctioneer(pos)   -- an auctioneer of your side or a neutral one
        local why = src and ("Disenchant green %s of item level %d-%d (about %d%% give %s)"):format(src.kind, src.minIlvl, src.maxIlvl, math.floor(src.chance), name) or "Disenchant green items"
        if profName == "Enchanting" and P:Chosen("Tailoring") then why = why .. ". Your own Tailoring greens are perfect for this" end
        local st = self:NewStep(profName, "profde", "de:" .. id, ("Get %d x %s: disenchant greens or buy at the Auction House"):format(missing, name),
          why .. "." .. (ah and "" or (" " .. PD.AH_COPY.guard)))
        st.goals[1] = haveGoal(id, n)
        spotStep(st, ah)
        st.alt, st.auction, st.auctionWhere = ah, ah, ah and ahWhere or "guard"
        out[#out + 1] = st
      else
        local farm = it.farm and it.farm[1]
        local ah, ahWhere = PD.NearestAuctioneer(pos)   -- an auctioneer of your side or a neutral one
        local fz
        for _, f in ipairs(it.farm or {}) do if (f.minLevel or 1) <= level + 2 then fz = fz or f end end
        local st
        if fz and ((ctx.strategy ~= "fastest") or not ah) then
          st = self:NewStep(profName, "proffarm", "farm:" .. id, ("Collect %d x %s in %s"):format(missing, name, fz.name),
            ("Enemies there drop it (about %d%% per kill). Or buy it at the Auction House."):format(math.floor((fz.perKill or 0) * 100 + 0.5)) .. (ah and "" or (" " .. PD.AH_COPY.guard)))
          local rg = routeGoal(fz, "Hunting spots")
          st.goals[1] = haveGoal(id, n)
          if rg then st.goals[2] = rg; spotStep(st, { map = fz.map, x = fz.route[1][1], y = fz.route[1][2] }) end
          st.gather = true
        else
          -- No auctioneer of your side or a neutral one known: ask a city guard for the Auction House (no spot)
          st = self:NewStep(profName, "profah", "ah:" .. id, ah and ("Buy %d x %s at the Auction House"):format(missing, name) or ("Buy %d x %s: %s"):format(missing, name, PD.AH_COPY.short),
            (fz and ("Or collect it yourself: enemies in %s drop it."):format(fz.name) or (PD.ItemPrice(id) and ("About %s each (a guess; set your own price with /panoply price)."):format(money(PD.ItemPrice(id)))
              or "No price yet: scan at the auction house, or set your own with /panoply price."))
            .. (ah and "" or (" " .. PD.AH_COPY.guard)))
          st.goals[1] = haveGoal(id, n)
          spotStep(st, ah)
        end
        st.alt, st.auction, st.auctionWhere = ah, ah, ah and ahWhere or "guard"
        st.farmItem, st.farmCount = id, missing   -- Farm Finder: the guide window's "Farm it" opens the Farm page for it
        local lib = Panoply.FarmFinder and Panoply.FarmFinder.Library; local lg = lib and lib.ForItem(id)[1]; if lg and st.why then st.why = st.why .. " Farming guide: " .. lg.title .. " (Farm page)." end   -- the Route Library's guide for it
        out[#out + 1] = st
      end
      -- notes on the steps that get this material: what your bank and mail hold while Include bank is off (not counted), and
      -- what your other characters hold (never counted)
      local notes = {}
      local elsewhere = (not P:IncludeBank()) and P.ElsewhereText(bank, mail) or nil
      if elsewhere then notes[#notes + 1] = G.BANK_NOTE:format(elsewhere) end
      for i, a in ipairs(P:AltNotes(id, name)) do if i <= 3 then notes[#notes + 1] = a.text .. "." end end
      if #notes > 0 then
        local note = table.concat(notes, " ")
        local function add(st)
          if st.goals[1] and st.goals[1].itemID == id then st.why = ((st.why and st.why ~= "") and (st.why .. " ") or "") .. note; st.stockNote = note end
        end
        for i = out0 + 1, #out do add(out[i]) end
        for i = later0 + 1, #later do add(later[i]) end
      end
    end
  end
  for _, st in ipairs(later) do out[#out + 1] = st end
end

-- Tools you must carry. Crafted tools add their materials to `need` and their craft step to `crafts`.
function G:ToolSteps(out, profName, prof, toolIds, pos, need, crafts)
  local P = PR()
  for _, tid in ipairs(toolIds or {}) do
    if P:HaveInBags(tid) == 0 then
      local maker
      for _, r in ipairs(prof.recipes or {}) do if r.makes == tid then maker = r end end
      local it = PD.Item(tid) or {}
      local tname = PD.ItemName(tid)
      if maker and need then
        if not P:KnowsRecipe(profName, maker) then for _, st in ipairs(self:RecipeSteps(profName, maker, pos)) do out[#out + 1] = st end end
        for rid, rn in pairs(maker.reagents or {}) do need[rid] = (need[rid] or 0) + rn end
        local st = self:NewStep(profName, "profcraft", "tool:" .. tid, ("Make a %s"):format(tname), "Your next recipes need it in your bags.")
        st.goals[1] = haveGoal(tid, 1, "bags")
        self:AttachFocus(st, maker.focus, pos)
        crafts[#crafts + 1] = st
      else
        -- The nearest vendor of your side; none known: ask a guard
        local vids = it.allVendors or it.vendors
        local v, vwhere
        if (vids and #vids > 0) or PD.WhoKnown("item", profName, tid) then v, vwhere = self:NearestFor("item", profName, tid, vids, pos) end
        local price = knownMoney(tid) or "price not known yet"   -- your side's vendor price (never "0c" when unknown)
        local st = self:NewStep(profName, "proftool", "tool:" .. tid,
          v and ("Buy a %s from %s"):format(tname, npcWhere(v)) or G.VENDOR_COPY.tool:format(tname, price),
          v and ("%s. Keep it in your bags while you work."):format((price:gsub("^%l", string.upper))) or ("Keep it in your bags while you work. %s"):format(G.VENDOR_COPY.guard))
        st.goals[1] = haveGoal(tid, 1, "bags")
        spotStep(st, v)
        st.vendor, st.vendorWhere = v, v and vwhere or "guard"
        out[#out + 1] = st
      end
    end
  end
end

function G:AttachFocus(st, focus, pos)
  if not focus then return end
  local f = PD.NearestFocus(focus, pos or Panoply.State.pos)
  local label = focus == "anvil" and "an anvil" or focus == "forge" and "a forge" or focus == "cooking" and "a cooking fire" or focus
  st.focusLabel = label
  if f then
    spotStep(st, f)
    st.goals[#st.goals + 1] = { type = "goto", hint = true, mapID = f.map, x = f.x, y = f.y, radius = 8, text = "Go to " .. label .. " in " .. mapName(f.map) }
  end
end

-------------------------------------------------------------------------------
-- Training / learning
-------------------------------------------------------------------------------
function G:TrainStep(profName, prof, rk, idx, pos, rank, max)
  local line = PD.SKILL_LINES[profName]
  local level = Panoply.State.level or 1
  if level < (rk.minLevel or 0) then
    local st = self:NewStep(profName, "profwait", "level:" .. rk.name,
      ("Reach level %d to train %s %s"):format(rk.minLevel, rk.name, profName),
      ("Your %s is capped at %d. Keep levelling; Panoply Suite brings you back here at level %d."):format(profName, max, rk.minLevel))
    st.goals[1] = { type = "level", level = rk.minLevel - 1 }
    st.wait = true
    return { st }
  end
  local steps = {}
  local fee = money(rk.fee)
  if rk.source == "book" and rk.book then
    local v = self:NearestFor("item", profName, rk.book, npcIds(rk), pos)   -- A vendor of your side
    local st = self:NewStep(profName, "proftrain", "book:" .. rk.name, ("Buy %s from %s (%s)"):format(rk.bookName or "the book", v and npcWhere(v) or "the vendor", fee),
      ("Reading it teaches %s %s (up to %d)."):format(rk.name, profName, rk.max))
    st.goals[1] = haveGoal(rk.book, 1, "all", rk.bookName)
    st.goals[1].onlyIf = function(s) return not ((s.skillMax[line] or s.skillMax[profName] or 0) >= rk.max) end
    st.goals[2] = { type = "skillmax", hint = true, prof = profName, skillLine = line, max = rk.max, text = ("Then read it: %s cap %d"):format(profName, rk.max) }
    spotStep(st, v)
    steps[#steps + 1] = st
    local rd = self:NewStep(profName, "proftrain", "read:" .. rk.name, ("Read the %s in your bags"):format(rk.bookName or "book"),
      ("Right-click it to learn %s %s."):format(rk.name, profName))
    rd.goals[1] = { type = "skillmax", prof = profName, skillLine = line, max = rk.max, text = ("%s cap %d"):format(profName, rk.max) }
    steps[#steps + 1] = rd
    return steps
  elseif rk.source == "quest" and rk.quest then
    -- Each side may have its own rank quest (Triage: one doctor per side); take the one with a giver of your side
    local quest, title = rk.quest, rk.questTitle
    local giver = self:FriendlyNearest(rk.npcs, pos)
    for _, q in ipairs(rk.allQuests or {}) do
      local g = self:FriendlyNearest(q.npcs, pos)
      if g and (not giver or g.t < giver.t) then giver, quest, title = g, q.quest, q.questTitle or title end
    end
    local qn = Panoply.Planner.Quoted(title or "the rank quest")
    local st = self:NewStep(profName, "proftrain", "quest:" .. rk.name, ("Get %s from %s"):format(qn, giver and npcWhere(giver) or "its quest giver"),
      ("This quest unlocks %s %s (up to %d). It needs level %d and skill %d."):format(rk.name, profName, rk.max, rk.minLevel or 0, rk.minSkill or 0))
    st.goals[1] = { type = "accept", questID = quest, text = "Accept " .. qn }
    spotStep(st, giver)
    steps[#steps + 1] = st
    local fin = self:NewStep(profName, "proftrain", "questdone:" .. rk.name, ("Finish %s and hand it in"):format(qn),
      ("Your quest log shows what it needs. Handing it in raises your %s cap to %d."):format(profName, rk.max))
    fin.goals[1] = { type = "skillmax", prof = profName, skillLine = line, max = rk.max, text = ("%s cap %d"):format(profName, rk.max) }
    spotStep(fin, giver)
    steps[#steps + 1] = fin
    return steps
  end
  -- A trainer of your side who teaches THIS rank (each rank's own list), nearest in this zone, a capital, anywhere
  local t, where = self:NearestFor("rank", profName, idx, npcIds(rk), pos)
  local title = ("Train %s %s with %s (%s)"):format(rk.name, profName, t and npcWhere(t) or "a trainer", fee)
  local why = ("Raises your %s cap from %d to %d so you can keep going."):format(profName, max or 0, rk.max)
  if not t and rk.hint then
    -- the data's own hint (Annora inside Uldaman: a neutral trainer, both sides)
    title = ("Train %s %s (%s)"):format(rk.name, profName, fee); why = rk.hint.text; t = { map = rk.hint.map, x = rk.hint.x, y = rk.hint.y }; where = "hint"
  elseif not t then
    title = G.TRAINER_COPY.train:format(rk.name, profName, fee); why = why .. " " .. G.TRAINER_COPY.guard
  end
  local st = self:NewStep(profName, "proftrain", "train:" .. rk.name, title, why)
  st.goals[1] = { type = "skillmax", prof = profName, skillLine = line, max = rk.max, text = ("%s cap %d"):format(profName, rk.max) }
  st.goals[2] = { type = "learn", hint = true, spellID = rk.spell, text = "Talk to the trainer and learn the rank" }
  spotStep(st, t)
  st.trainer = t
  st.trainerWhere = where
  steps[#steps + 1] = st
  return steps
end

function G:LearnProfessionStep(profName, prof, pos)
  local rk = prof.ranks[1]
  -- An Apprentice trainer of your side (plus, on WoW Forever, the trainers only Forever has)
  local t, where = self:NearestFor("rank", profName, 1, npcIds(rk), pos, self:ForeverTrainers(profName))
  local title = t and ("Learn %s from %s (%s)"):format(profName, npcWhere(t), money(rk.fee)) or G.TRAINER_COPY.learn:format(profName, money(rk.fee))
  local why = ("Apprentice %s lets you start (up to %d)."):format(profName, rk.max)
  if not t then why = why .. " " .. G.TRAINER_COPY.guard end
  local st = self:NewStep(profName, "proftrain", "learn", title, why)
  st.goals[1] = { type = "hasprof", prof = profName, skillLine = PD.SKILL_LINES[profName], text = "Learn Apprentice " .. profName }
  spotStep(st, t)
  st.trainer = t
  st.trainerWhere = where
  return st
end

-- Who sells a recipe, for you: the published guide's sellers of its recipe item, then the sellers the guide names for the
-- step's recipe ("The pattern is sold by ..."), then the guide engine's sellers of the item, then our own list.
-- Returns spot, where, from ("guide" | "engine" | "own").
function G:RecipeSeller(profName, r, pos)
  local guide, engine = {}, {}
  for _, l in ipairs(r.recipeItem and PD.Who and PD.Who("item", profName, r.recipeItem) or {}) do
    if l.from == "guide" then guide[#guide + 1] = l else engine[#engine + 1] = l end   -- (a pool: the engine's and passing mentions)
  end
  for _, l in ipairs(r.id and PD.Who and PD.Who("learn", profName, r.id) or {}) do
    if l.from == "guide" then guide[#guide + 1] = l end
  end
  for _, l in ipairs(guide) do
    local s, where = self:FriendlyNearest(l.ids, pos)
    if s then s.from = "guide"; return s, where, "guide" end
  end
  -- the guide gives no list of its sellers (or none for your side): every seller the guide engine's guides and our own
  -- tables know is one list, and the nearest of your side answers
  local all, seen, mine = {}, {}, {}
  for _, l in ipairs(engine) do
    for _, i in ipairs(l.ids) do if not seen[i] then seen[i] = true; all[#all + 1] = i end end
  end
  for _, i in ipairs(npcIds(r)) do if not seen[i] then seen[i] = true; mine[i] = true; all[#all + 1] = i end end
  if #all == 0 then return nil, "guard", nil end
  local s, where = self:FriendlyNearest(all, pos)
  if s then s.from = mine[s.npc] and "own" or "engine" end
  return s, where, s and s.from or nil
end

function G:RecipeSteps(profName, r, pos)
  local out = {}
  -- a recipe our own tables call a drop, or do not have at all, that the published guide (or the guide engine) says
  -- somebody of your side sells: it is bought from them
  local named
  if r.source == "drop" or r.source == "published" then
    local s, _, from = self:RecipeSeller(profName, r, pos)
    if s and from ~= "own" then named = s end
  end
  if r.source == "trainer" then
    -- A trainer of your side who teaches this recipe
    local t, where = self:NearestFor("learn", profName, r.id, npcIds(r), pos)
    local title = t and ("Learn %s from %s (%s)"):format(r.name, npcWhere(t), money(r.fee)) or G.TRAINER_COPY.recipe:format(r.name, money(r.fee), profName)
    local why = "Your trainer teaches it. Open the trainer window and pick it from the list."
    if not t then why = why .. " " .. G.TRAINER_COPY.guard end
    local st = self:NewStep(profName, "profrecipe", "recipe:" .. r.name, title, why)
    st.goals[1] = { type = "recipe", prof = profName, recipe = r, text = "Learn " .. r.name }
    spotStep(st, t)
    st.trainer = t
    st.trainerWhere = where
    out[1] = st
  elseif named and not r.recipeItem then
    -- (the guide names who sells it; our tables do not know the recipe's item, so there is no price and nothing to count)
    local rn = r.recipeName or ("the recipe for " .. r.name)
    local st = self:NewStep(profName, "profrecipe", "buyrecipe:" .. r.name, ("Buy %s from %s"):format(rn, npcWhere(named)),
      "Then right-click it in your bags to learn it.")
    st.goals[1] = { type = "recipe", prof = profName, recipe = r, text = "Learn " .. r.name }
    spotStep(st, named)
    st.vendor, st.vendorWhere = named, "near"
    out[1] = st
  elseif r.source == "vendor" or named or (r.source == "drop" and r.allNpcs and self:FriendlyNearest(r.allNpcs, pos)) then
    -- The nearest vendor of your side (a recipe only the other side's vendors sell stays a drop for you); none: a guard
    local v, vwhere = self:RecipeSeller(profName, r, pos)
    local rn = r.recipeName or ("the recipe for " .. r.name)
    local feeOf = (r.source == "drop" or r.source == "published") and r.vendorFee or r.fee
    local fee = money(feeOf)
    if r.recipeItem and PR():Have(r.recipeItem) == 0 then
      local lim = limitedAt(v, r.allNpcs, r.limitedNpcs, r.limited)
      local why = lim and "Right-click it in your bags to learn it. Limited stock: if it is sold out, it comes back after a while." or "Then right-click it in your bags to learn it."
      if not v then why = why .. " " .. G.VENDOR_COPY.guard end
      local st = self:NewStep(profName, "profrecipe", "buyrecipe:" .. r.name,
        v and (feeOf and ("Buy %s from %s (%s)"):format(rn, npcWhere(v), fee) or ("Buy %s from %s"):format(rn, npcWhere(v)))
          or G.VENDOR_COPY.recipe:format(rn, fee, profName), why)
      st.goals[1] = { type = "recipe", prof = profName, recipe = r, text = "Learn " .. r.name }
      st.goals[2] = haveGoal(r.recipeItem, 1, "all", rn)
      st.goals[2].hint = true
      spotStep(st, v)
      st.vendor, st.vendorWhere = v, v and vwhere or "guard"
      out[1] = st
    else
      local st = self:NewStep(profName, "profrecipe", "userecipe:" .. r.name, ("Right-click %s in your bags to learn it"):format(rn), "One click and it is in your profession window.")
      st.goals[1] = { type = "recipe", prof = profName, recipe = r, text = "Learn " .. r.name }
      out[1] = st
    end
  elseif r.source == "drop" then
    local ah, ahWhere = PD.NearestAuctioneer(pos)   -- an auctioneer of your side or a neutral one
    local st = self:NewStep(profName, "profrecipe", "droprecipe:" .. r.name, ("Find the recipe for %s"):format(r.name),
      "It drops from enemies; check the Auction House too." .. (ah and "" or (" " .. PD.AH_COPY.guard)))
    st.goals[1] = { type = "recipe", prof = profName, recipe = r, text = "Learn " .. r.name }
    spotStep(st, ah)
    st.auction, st.auctionWhere = ah, ah and ahWhere or "guard"
    out[1] = st
  elseif r.source == "published" then
    -- a recipe of the published plan our tables do not have (most are new in WoW Forever): we do not know where it is learned
    local st = self:NewStep(profName, "profrecipe", "newrecipe:" .. r.name, G.NEW_RECIPE_TITLE:format(r.name), G.NEW_RECIPE_WHY)
    st.goals[1] = { type = "recipe", prof = profName, recipe = r, text = "Learn " .. r.name }
    out[1] = st
  end
  return out
end
G.NEW_RECIPE_TITLE = "Learn %s"
G.NEW_RECIPE_WHY = "Panoply Suite's own tables do not have this recipe yet, so it cannot say where it is learned. Ask your trainer first, then look at the recipe vendors and the Auction House."

-- A published step whose lines are all made over the same stretch, one after the other (blasting powder, then the gizmos): the
-- line to do now is the first one you have not finished. A line is finished once you have made as many as the step asked for
-- when it first showed; that is kept (per character) so it stays finished after a reload.
function G:PublishedLine(plan, i, rank)
  local cdb = Panoply.cdb
  -- (lines of stretches you are past are forgotten)
  for key in pairs(cdb.profGroupDone or {}) do
    local to = tonumber(key:match(":(%d+)$"))
    if not to or to <= rank then cdb.profGroupDone[key] = nil end
  end
  while plan.segments[i + 1] and plan.segments[i + 1].with do
    local cur = plan.segments[i]
    local key = plan.prof .. ":seg:" .. cur.option.name .. ":" .. cur.to   -- (the craft step's own key: G:NewStep)
    local done = cdb.profGroupDone and cdb.profGroupDone[key]
    if not done then
      local seg, mk = cdb.profSegment, cur.option.makes
      if seg and seg.key == key and mk and ((cdb.profMade or {})[mk] or 0) - (seg.base or 0) >= (seg.total or math.huge) then
        cdb.profGroupDone = cdb.profGroupDone or {}
        cdb.profGroupDone[key] = true
        done = true
      end
    end
    if not done then break end
    i = i + 1
  end
  return plan.segments[i]
end

-------------------------------------------------------------------------------
-- Build the live queue for one profession
-------------------------------------------------------------------------------
function G:BuildFor(profName)
  local P = PR()
  local prof = PD[profName]
  if not (prof and prof.ranks) then return {} end
  local S = Panoply.State
  local pos = S.pos
  local out = {}
  local rank, max = P:CurrentSkill(profName)
  if not rank or (rank == 0 and (max or 0) == 0) then
    out[1] = self:LearnProfessionStep(profName, prof, pos)
    return out, nil
  end
  if rank >= 300 then return out, nil end
  local plan = self:PlanFor(profName)
  -- Training: when you can and you are near the cap, or you are capped.
  local idx, rk = P:RankFor(prof, max)
  if rk and rank >= (rk.minSkill or 0) and (rank >= max - 10 or rank >= max) then
    for _, st in ipairs(self:TrainStep(profName, prof, rk, idx, pos, rank, max)) do out[#out + 1] = st end
    if rank >= max then return out, plan end
  end
  if not plan or not plan.segments[1] then return out, plan end
  local sg
  for i, s in ipairs(plan.segments) do
    if s.to > rank then sg = plan.published and self:PublishedLine(plan, i, rank) or s break end
  end
  if not sg then return out, plan end
  local ctx = plan.ctx
  local nextTo = math.min(sg.to, max)
  -- Tools: bought ones get their own step; crafted ones (Enchanting rods) share the material run.
  local toolIds = (prof.kind == "crafting") and (sg.option.tools or {}) or (prof.tools or {})
  local need, toolCrafts = {}, {}
  self:ToolSteps(out, profName, prof, toolIds, pos, need, toolCrafts)
  if prof.kind == "gathering" then
    local node = sg.option
    local z = bestZone(sg.zones or node.zones, S.level)
    local gt = P.GATHER_TEXT[profName]   -- Herbalism and Skinning; nil for Mining
    local st
    -- (a published stretch names everything to gather there; the arrow walks the spots we know of its node)
    local what = sg.published and sg.name or node.name
    local arrow = (z and z.route and #z.route > 0) and "Follow the arrow round the spawn spots; " or ""
    if gt then
      st = self:NewStep(profName, "profgather", "seg:" .. node.name .. ":" .. sg.to,
        ("%s %s in %s (skill %d->%d)"):format(gt.verb, what, z and z.name or gt.where, rank, nextTo),
        sg.published and (arrow .. gt.tip) or ("Follow the arrow round the spawn spots; %s"):format(gt.tip))
    elseif sg.published then
      st = self:NewStep(profName, "profgather", "seg:" .. node.name .. ":" .. sg.to,
        ("Mine %s in %s (skill %d->%d)"):format(what, z and z.name or "the hills", rank, nextTo),
        arrow .. "turn on Find Minerals so veins show on your minimap.")
    else
      st = self:NewStep(profName, "profgather", "seg:" .. node.name .. ":" .. sg.to,
        ("Mine %s in %s (skill %d->%d)"):format(node.name:gsub("Vein$", "Veins"):gsub("Deposit$", "Deposits"), z and z.name or "the hills", rank, nextTo),
        ("Follow the arrow round the spawn spots; turn on Find Minerals so veins show on your minimap. %s"):format(sg.yields and sg.yields[1] and ("Keep the " .. sg.yields[1] .. "; it smelts into bars.") or ""))
    end
    st.goals[1] = profSkillGoal(profName, nextTo)
    local rg = routeGoal(z, node.name .. " spots", node.name)
    if rg then st.goals[2] = rg; spotStep(st, { map = z.map, x = z.route[1][1], y = z.route[1][2] }) end
    st.gather = true
    st.zoneMap = z and z.map
    out[#out + 1] = st
    return out, plan, sg
  elseif prof.kind == "fishing" then
    local z = sg.zone
    local st = self:NewStep(profName, "proffish", "seg:" .. (z and z.name or "water") .. ":" .. sg.to,
      ("Fish in %s (skill %d->%d)"):format(z and z.name or "any lake or river", rank, nextTo),
      z and z.route and #z.route > 0 and "The arrow points at waters where fish pools spawn." or "Any lake, river or coast there works. Equip your pole and cast.")
    st.goals[1] = profSkillGoal(profName, nextTo)
    local rg = routeGoal(z, "Fishing waters", "fish")
    if rg then st.goals[2] = rg; spotStep(st, { map = z.map, x = z.route[1][1], y = z.route[1][2] }) end
    st.gather = true
    st.zoneMap = z and z.map
    out[#out + 1] = st
    return out, plan, sg
  end
  -- Crafting
  local r = sg.option
  if not P:KnowsRecipe(profName, r) then for _, st in ipairs(self:RecipeSteps(profName, r, pos)) do out[#out + 1] = st end end
  local crafts
  if sg.published then
    -- the guide's own count for the step, as the page has it: never an estimate or a share of ours
    crafts = sg.count
  else
    crafts = math.max(1, math.ceil((P:ExpectedCrafts(profName, r, rank, nextTo) or sg.count) - 0.05))
  end
  -- a Use what you have stretch: never more crafts than your stock pays for
  local use = sg.useStock and true or false
  if use then crafts = (rank == sg.from and nextTo == sg.to and sg.count) or math.max(1, math.min(crafts, sg.count or crafts)) end
  for id, n in pairs(r.reagents or {}) do need[id] = (need[id] or 0) + n * crafts end
  self:AddMaterialSteps(out, profName, prof, need, ctx)
  for _, st in ipairs(toolCrafts) do out[#out + 1] = st end
  local made = r.makes and PD.ItemName(r.makes) or r.name
  local verb = r.target and "Cast" or "Make"
  local title = ("%s %d x %s (skill %d->%d)"):format(verb, crafts, r.target and r.name or made, rank, nextTo)
  local where = r.focus and (" at " .. (r.focus == "anvil" and "an anvil" or r.focus == "forge" and "a forge" or "a cooking fire")) or ""
  local why = ("Open your %s window%s and %s %s %d times."):format(profName, where, r.target and "cast" or "craft", r.target and r.name or made, crafts)
  if r.target then why = why .. " Enchant your own " .. r.target:lower() .. " each time (it just replaces the old enchant)." end
  if use then
    -- the section's name in the headline (the guide window, its Profession line and the tracker all show the headline), and the
    -- bag counts of each material before the usual words
    title = P.USE_TITLE .. ": " .. title
    why = G.USE_WHY:format(P:StockMatsText({ option = r, count = crafts })) .. " " .. why
  end
  local st = self:NewStep(profName, "profcraft", (use and "use:" or "seg:") .. r.name .. ":" .. sg.to, title, why)
  st.useStock = use or nil
  Panoply.cdb.profMade = Panoply.cdb.profMade or {}
  local mkKey = r.makes
  local seg = Panoply.cdb.profSegment or {}
  if seg.key ~= st.key then seg = { key = st.key, base = mkKey and Panoply.cdb.profMade[mkKey] or 0, total = crafts }; Panoply.cdb.profSegment = seg end
  st.goals[1] = profSkillGoal(profName, nextTo, mkKey and { key = mkKey, base = seg.base, total = seg.total } or nil)
  st.crafts, st.fromSkill, st.toSkill = seg.total, rank, nextTo
  self:AttachFocus(st, r.focus, pos)
  st.recipe = r
  out[#out + 1] = st
  return out, plan, sg
end

-------------------------------------------------------------------------------
-- Queue, detour and modes
-------------------------------------------------------------------------------
function G:IsNear(step)
  if not step then return false end
  if step.wait then return false end
  local S = Panoply.State
  if not step.mapID then
    -- no place: crafting in your bags (sharpening stones, enchants, bandages) when resting
    return step.kind == "profcraft" and (_G.IsResting and IsResting()) and true or false
  end
  if step.gather then return false end   -- gathering never hijacks levelling; the tracker nudges
  local t = PD.Travel(S.pos, { map = step.mapID, x = step.x, y = step.y })
  return t <= G.NEAR_SECONDS
end

function G:Snooze(step)
  if not step then return end
  self.snoozed[step.key] = now() + G.SNOOZE_SECONDS
  self:Refresh("snooze")
end

function G:Snoozed(step)
  local t = step and self.snoozed[step.key]
  return t and t > now()
end

-- The trainer or vendor the player pinned on a sent plan's list (Engine/ProfPlans.lua PP:Pin) is the first step, with
-- the arrow on it, until the player gets there. nil when there is none, or the NPC has no known place.
function G:PinStep(profName)
  local PP = Panoply.ProfPlans
  local npc = PP and PP.Pin and PP:Pin(profName)
  if not npc then return nil end
  local s = PD.NpcSpot(npc)
  if not (s and s.map) then return nil end
  local st = self:NewStep(profName, "profpin", "pin:" .. npc, ("Go to %s"):format(npcWhere(s)),
    "You marked this stop on your plan. Once you are there, the guide carries on with the next step.")
  st.goals[1] = { type = "goto", mapID = s.map, x = s.x, y = s.y, radius = 15, text = "Go to " .. (s.name or "the marked spot") }
  spotStep(st, s)
  st.trainer = s
  st.pinNpc = npc
  return st
end

function G:Build()
  local queue, plan, sg = {}, nil, nil
  local name = self:Tracked()
  if name then
    local ok, q, p, s = pcall(self.BuildFor, self, name)
    if ok then queue, plan, sg = q or {}, p, s else Panoply:Debug("profguide", q) end
    local pin = self:PinStep(name)
    if pin then table.insert(queue, 1, pin) end
  end
  self.tracked, self.plan, self.segment = name, plan, sg
  -- Evaluate goals now so the queue starts at the first unfinished step.
  local live = {}
  for _, st in ipairs(queue) do
    if not Panoply.Goals.StepComplete(st, Panoply.State) then
      live[#live + 1] = st
    elseif st.pinNpc then
      Panoply.ProfPlans:ClearPin(name, st.pinNpc)   -- reached: the pin has done its job (the queue is being built, so no refresh)
    end
  end
  self.queue = live
  return live
end

-- Live steps for any chosen profession (the Professions tab), without touching the tracked
-- profession's craft counter.
function G:Preview(name)
  if name and name == self.tracked then return self.queue or {}, self.plan end
  if not (Panoply.cdb and name) then return {}, nil end
  local saved = Panoply.cdb.profSegment
  local ok, q, p = pcall(self.BuildFor, self, name)
  Panoply.cdb.profSegment = saved
  if not ok then Panoply:Debug("profguide preview", q) return {}, nil end
  local live = {}
  for _, st in ipairs(q or {}) do if not Panoply.Goals.StepComplete(st, Panoply.State) then live[#live + 1] = st end end
  return live, p
end

function G:First()
  for _, st in ipairs(self.queue) do if not self:Snoozed(st) then return st end end
  return nil
end

-- Rebuild the queue and decide whether the guide should show a profession step.
function G:Refresh(reason)
  if not (Panoply.db and Panoply.cdb) then return end
  self.refreshing = true
  local ok, err = pcall(self.Build, self)
  if not ok then Panoply:Debug("profguide build", err) end
  self.builtAt = now()
  self:Decide(reason)
  self.refreshing = false
end

function G:Decide(reason)
  local before = self.current and self.current.key
  local first = self:First()
  self.current = first
  local mode = self:Mode()
  local E = Panoply.Engine
  local detour
  if mode == "only" then detour = first
  elseif mode == "interleave" then
    if first and (self:IsNear(first) or self.forced == first.key or #E.steps == 0) and not first.wait then detour = first end
    if first and #E.steps == 0 and first.wait then detour = nil end
  end
  if self.forced and not (first and self.forced == first.key) then self.forced = nil end
  E:SetDetour(detour)
  if before and before ~= (first and first.key) and reason ~= "snooze" and reason ~= "track" then Panoply:Fire("PROF_STEP_DONE", before) end
  -- Tick decides again every second; PROF_UPDATED then goes out only when something the
  -- tracker, the guide switch, the menu or the partner's tab shows changed. Every other reason (a switch, a skill-up, a snooze) says it.
  if reason == "tick" then
    local ok, sig = pcall(self.UpdateSig, self)
    if not ok then Panoply:Debug("profession signature", sig) sig = nil end
    Panoply:FireChanged("PROF_UPDATED", sig)
  else
    Panoply:FireChanged("PROF_UPDATED", nil)
  end
end

-- Everything PROF_UPDATED's listeners show, as one string (see Engine:UpdateSig): the guide in use, the profession followed, the step in
-- front with its goals, the next steps in the queue, the skills and the bags.
function G:UpdateSig()
  local S, E = Panoply.State, Panoply.Engine
  local out = { tostring(self:Active()), tostring(Panoply.cdb and Panoply.cdb.profTrack), tostring(self.forced), tostring(#self.queue),
                tostring(E and E.detour and E.detour.key), tostring(S.skills), tostring(Panoply.bagRev), tostring(S.level) }
  for i = 1, math.min(#self.queue, 4) do
    local st = self.queue[i]
    out[#out + 1] = "|q" .. tostring(self:Snoozed(st))
    Panoply.Flat(st, out)
    for _, g in ipairs(type(st.goals) == "table" and st.goals or {}) do out[#out + 1] = "|g" Panoply.Flat(g, out) end
  end
  return table.concat(out, ";")
end

-- The "I've done it" button on a profession step.
function G:Confirm(step)
  if not step then return end
  for _, g in ipairs(step.goals or {}) do
    if g.type == "recipe" and g.recipe then PR():MarkRecipeKnown(step.prof, g.recipe.name) end
    g.confirmed = true
  end
  if not Panoply.Goals.StepComplete(step, Panoply.State) then self.snoozed[step.key] = now() + G.SNOOZE_SECONDS end
  self:Refresh("confirm")
end

function G:Tick()
  if not (Panoply.db and Panoply.cdb) then return end
  if not self.builtAt or now() - self.builtAt >= 10 then self:Refresh("tick") else self:Decide("tick") end
end

-- "Go" on the tracker: show this profession step in the guide now.
function G:Force()
  local first = self:First()
  if first then self.forced = first.key end
  Panoply.Engine:SetDetour(first)
end

local pending = false
function G:Schedule(reason)
  if pending then return end
  pending = true
  C.After(0.4, function() pending = false; G:Refresh(reason) end)
end

-- Mail: count items attached to open inbox letters (the mailbox only tells us while it is open).
function G:ScanMail()
  if not (_G.GetInboxNumItems and _G.GetInboxItem) then return end
  local items = {}
  local n = GetInboxNumItems() or 0
  for i = 1, n do
    for a = 1, (_G.ATTACHMENTS_MAX_RECEIVE or 12) do
      local ok, name, itemID, _, count = pcall(GetInboxItem, i, a)
      if ok and name then
        local id = itemID or PD.ItemID(name)
        if type(id) == "number" then items[id] = (items[id] or 0) + (count or 1) end
      end
    end
  end
  Panoply.cdb.mailItems = items
end

-- "You create: [Rough Sharpening Stone]x5." -> counters for the craft step.
function G:OnLoot(msg)
  if type(msg) ~= "string" or not msg:find("You create") then return end
  local id = tonumber(msg:match("item:(%d+)"))
  local name = msg:match("%[(.-)%]")
  if not id and name then id = PD.ItemID(name) end
  if not id then return end
  local n = tonumber(msg:match("x(%d+)") or "1") or 1
  Panoply.cdb.profMade = Panoply.cdb.profMade or {}
  Panoply.cdb.profMade[id] = (Panoply.cdb.profMade[id] or 0) + n
end

function G:Register()
  local function sched(r) return function() if Panoply.db then G:Schedule(r) end end end
  for _, ev in ipairs({ "BAG_UPDATE", "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "BANKFRAME_OPENED", "TRAINER_UPDATE", "TRAINER_CLOSED",
    "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA", "CHAT_MSG_SKILL" }) do
    Panoply:On(ev, sched(ev))
  end
  Panoply:On("SKILL_LINES_CHANGED", function() if Panoply.db then Panoply.State:RefreshSkills(); G:Schedule("skill") end end)
  Panoply:On("MAIL_INBOX_UPDATE", function() if Panoply.db then pcall(G.ScanMail, G); G:Schedule("mail") end end)
  Panoply:On("MAIL_CLOSED", sched("mail"))
  -- a chat line the game hides in a fight (a "secret" string: no string method works on it) reads as nil and is skipped
  Panoply:On("CHAT_MSG_LOOT", function(_, msg) if Panoply.db then G:OnLoot(C.Readable(msg)); G:Schedule("loot") end end)
  Panoply:On("CHAT_MSG_SYSTEM", function(_, msg)
    if Panoply.db and PR():LearnedFromText(C.Readable(msg)) then G:Schedule("learned") end
  end)
  Panoply:Listen("PROF_KNOWLEDGE", function() G:Schedule("window") end)
  -- the bank was saved again (closed, or changed while open): with Include bank on it is stock
  Panoply:Listen("INVENTORY_CHANGED", function(what) if what == "bank" and Panoply.db and PR():IncludeBank() then G:Schedule("bank") end end)
  Panoply:Listen("PLAN_FINISHED", function() G:Schedule("plan") end)
  Panoply:Listen("STEPS_CHANGED", function() if Panoply.db and not G.refreshing then G:Schedule("steps") end end)
end

Panoply.optionHooks.profGuide = function()
  -- the Settings / slash "profession steps" choice is the same switch as the guide window's
  if Panoply.cdb then Panoply.cdb.activeGuide = G.MODE_TO_GUIDE[Panoply.db.profGuide] or "both" end
  G:Refresh("mode")
  if G:Active() ~= "professions" and Panoply.Engine then Panoply.Engine:Check() end
end
-- Include bank switched (the Professions page or the profession window): every plan, the page and the window count again
Panoply.optionHooks.profIncludeBank = function()
  G:Invalidate()
  local PUI = Panoply.ProfUI
  if PUI then PUI.scratch = nil end
  G:Refresh("bank")
  local PW = Panoply.ProfWindow
  if PW and PW.Refresh then PW:Refresh() end
end
-- The global choice set any way (settings, slash, a profile) sets every profession's own plan too
Panoply.optionHooks.profStrategy = function(v) if Panoply.ProfPlans then Panoply.ProfPlans:ApplyStrategyToAll(v) end G:Invalidate(); G:Refresh("strategy") end
