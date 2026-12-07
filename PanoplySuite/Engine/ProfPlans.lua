-- A plan per profession. Before, one
-- plan choice applied to every profession at once: Cheapest / Fastest (PanoplySuiteDB.profStrategy, account-wide) and From my skill /
-- From scratch (PanoplySuiteCharDB.professions.mode, or the older PanoplySuiteDB.profPlanFrom). Now each profession has its own, in the
-- NEW per-character key PanoplySuiteCharDB.profPlans[profession] = { strategy = "cheapest" | "fastest", from = "current" | "scratch" }.
-- Migration: the first time a profession's plan is asked for, it starts as the old global choice. The old keys are kept and still
-- read (they are the starting point for a profession learned later), never renamed or deleted.
-- The settings panel's "Recipe plans", "/panoply prof cheapest | fastest" and anything else that sets the old global (a profile)
-- still set every profession at once (the option's hook in Engine/ProfGuide.lua), and a profession learned later starts the same.
local ADDON, Panoply = ...
local PP = {}
Panoply.ProfPlans = PP

PP.STRATEGIES = { cheapest = true, fastest = true }
PP.FROMS = { current = true, scratch = true }
-- the choices of a profession's plan dropdown, in order
-- There is one plan for a profession (the published one: Engine/Professions.lua PR:PublishedPlan), so the choice is only where
-- it starts. The old values a saved choice or a plan sent from the companion app may still carry ("cheapest", "fastest",
-- "cheapest-scratch", "fastest-scratch") are still taken: OLD_CHOICES says where each starts.
PP.CHOICES = {
  { value = "current", from = "current", text = "From your skill", tip = "The steps from the skill you have now." },
  { value = "scratch", from = "scratch", text = "From skill 1", tip = "The whole plan from skill 1, to see what all of it costs." },
}
PP.OLD_CHOICES = { cheapest = { "cheapest", "current" }, fastest = { "fastest", "current" },
  ["cheapest-scratch"] = { "cheapest", "scratch" }, ["fastest-scratch"] = { "fastest", "scratch" } }

-- the old global choice: where a profession's own plan starts
function PP:GlobalStrategy()
  local s = Panoply.db and Panoply.db.profStrategy
  return PP.STRATEGIES[s or ""] and s or "cheapest"
end
function PP:GlobalFrom()
  local m = (Panoply.cdb and Panoply.cdb.professions and Panoply.cdb.professions.mode) or (Panoply.db and Panoply.db.profPlanFrom)
  return PP.FROMS[m or ""] and m or "current"
end

-- the saved plans of this character (made on the first ask; nil before the character's saved data exists)
function PP:Store(make)
  local c = Panoply.cdb
  if not c then return nil end
  if type(c.profPlans) ~= "table" then
    if not make then return nil end
    c.profPlans = {}
  end
  return c.profPlans
end

-- a profession's plan: { strategy, from }. A profession with no plan of its own yet gets the old global choice, saved (the migration).
function PP:Get(name)
  local t = name and self:Store(true)
  if not t then return { strategy = self:GlobalStrategy(), from = self:GlobalFrom() } end
  local e = t[name]
  if type(e) ~= "table" then
    e = { strategy = self:GlobalStrategy(), from = self:GlobalFrom() }
    t[name] = e
  end
  if not PP.STRATEGIES[e.strategy or ""] then e.strategy = self:GlobalStrategy() end
  if not PP.FROMS[e.from or ""] then e.from = self:GlobalFrom() end
  return e
end
function PP:Strategy(name) return self:Get(name).strategy end
function PP:From(name) return self:Get(name).from end

-- every profession this character plans gets its plan now (run once when the page first draws, so a later change of the old global
-- choice does not move them)
function PP:Migrate(names)
  local n = 0
  local t = self:Store(true)
  if not t then return 0 end
  for _, name in ipairs(names or {}) do
    if type(t[name]) ~= "table" then self:Get(name) n = n + 1 end
  end
  return n
end

-- the dropdown's value for a profession
function PP:Choice(name)
  local e = self:Get(name)
  for _, c in ipairs(PP.CHOICES) do if c.from == e.from then return c.value end end
  return PP.CHOICES[1].value
end

local function changed()
  local G = Panoply.ProfGuide
  if G and G.Invalidate then G:Invalidate() G:Refresh("strategy") end
  local PUI = Panoply.ProfUI
  if PUI then PUI.scratch = nil end
end

-- set one profession's plan from a dropdown value
function PP:SetChoice(name, value)
  for _, c in ipairs(PP.CHOICES) do
    if c.value == value then
      local e = self:Get(name)
      if e.from == c.from then return false end
      e.from = c.from
      changed()
      return true
    end
  end
  -- an old value: its start, and its strategy kept as it was saved (nothing reads it for the plan any more)
  local old = PP.OLD_CHOICES[value or ""]
  if old then
    local e = self:Get(name)
    if e.strategy == old[1] and e.from == old[2] then return false end
    e.strategy, e.from = old[1], old[2]
    changed()
    return true
  end
  return false
end

-- The skill a profession's plan works towards (1 to 300), kept with its plan as a NEW field,
-- PanoplySuiteCharDB.profPlans[profession].goal; nil = no goal of its own. A plan sent from the companion app sets it
-- (Engine/Plans.lua). The profession guide plans to it (Engine/ProfGuide.lua G:PlanFor), so a new goal works the plan out again.
function PP:SetGoal(name, goal)
  if type(name) ~= "string" or name == "" then return false end
  if goal ~= nil and not (type(goal) == "number" and goal == math.floor(goal) and goal >= 1 and goal <= 300) then return false end
  if not self:Store(true) then return false end
  local e = self:Get(name)
  local was = e.goal
  e.goal = goal
  if was ~= goal then changed() end
  return true
end

-- A profession's goal (1 to 300), or nil when it has none. Only reads: a profession with no plan gets none made.
function PP:Goal(name)
  local t = type(name) == "string" and self:Store(false)
  local e = t and t[name]
  local g = type(e) == "table" and e.goal
  if type(g) == "number" and g == math.floor(g) and g >= 1 and g <= 300 then return g end
  return nil
end

-- One trainer or vendor the player picked on a plan sent from the companion app, for the guide to point at first. NEW
-- field PanoplySuiteCharDB.profPlans[profession].pin = { npc = id }; the guide clears it once the player gets there
-- (Engine/ProfGuide.lua G:PinStep). A plan sent with no such stop clears it too.
function PP:SetPin(name, npc)
  if type(name) ~= "string" or name == "" then return false end
  if npc ~= nil and not (type(npc) == "number" and npc == math.floor(npc) and npc >= 1 and npc <= 2147483647) then return false end
  local t = self:Store(npc ~= nil)
  if not t then return npc == nil end
  local e = t[name]
  if type(e) ~= "table" then
    if npc == nil then return true end
    e = self:Get(name)
  end
  local was = type(e.pin) == "table" and e.pin.npc or nil
  e.pin = npc and { npc = npc } or nil
  if was ~= npc then changed() end
  return true
end

-- the pin a plan carries: its first step, when that is a place naming an NPC (Engine/Plans.lua keeps a place step's id)
function PP:SetPinFromPlan(name, plan)
  local st = type(plan) == "table" and type(plan.steps) == "table" and plan.steps[1]
  local tg = type(st) == "table" and st.target
  local npc = type(tg) == "table" and tg.kind == "place" and tg.id or nil
  return self:SetPin(name, npc)
end

-- the guide reached the pinned NPC: the pin goes, quietly (the guide is building its queue when it calls this)
function PP:ClearPin(name, npc)
  local t = type(name) == "string" and self:Store(false)
  local e = t and t[name]
  if type(e) == "table" and type(e.pin) == "table" and e.pin.npc == npc then e.pin = nil return true end
  return false
end

-- the pinned NPC of a profession, or nil. Only reads.
function PP:Pin(name)
  local t = type(name) == "string" and self:Store(false)
  local e = t and t[name]
  local p = type(e) == "table" and e.pin
  local npc = type(p) == "table" and p.npc
  if type(npc) == "number" and npc >= 1 and npc == math.floor(npc) then return npc end
  return nil
end

-- every profession's strategy at once (the old global choice was set: the settings panel's "Recipe plans", /panoply prof cheapest |
-- fastest, a profile being applied; Engine/ProfGuide.lua's option hook calls this, so every way of setting it reaches every profession)
function PP:ApplyStrategyToAll(v)
  if not PP.STRATEGIES[v or ""] then return false end
  local t = self:Store(false)
  if t then for _, e in pairs(t) do if type(e) == "table" then e.strategy = v end end end
  local PUI = Panoply.ProfUI
  if PUI then PUI.scratch = nil end
  return true
end
-- the settings panel's "Recipe plans" and the slash command: every profession at once (and the old global, for later ones)
function PP:SetAllStrategy(v)
  if not PP.STRATEGIES[v or ""] then return false end
  self:ApplyStrategyToAll(v)
  if Panoply.db and Panoply.db.profStrategy ~= v then Panoply:SetOption("profStrategy", v) else changed() end
  return true
end
