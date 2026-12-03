-- The guide's clean-up list. The quests in the log that the guide you follow has moved past, skips or does
-- not use, and the quest items that only those quests use, each with a checkbox, in the guide window (UI/GuideCleanup.lua draws it,
-- UI/MainFrame.lua docks it as a section). This file decides what is on the list and does the cleaning.
-- What is on the list:
--  * a quest is listed only when the route itself has it: a step of it that is behind you, that you skipped, or that the guide does
--    not use for this character. A quest the route never names is listed when it is gray for your level, of a zone the guide has
--    left, or, while the guide still has steps to come, simply not in your guide (GC:OwnReason); a class, profession,
--    dungeon or holiday quest (GC:CategoryQuest) is never listed as not in your guide. A quest any step still to come needs,
--    a quest a later guide hands in, a quest listed "along the way" or pinned, a quest another open guide still has, and a quest put
--    off by the difficulty guard are never listed;
--  * an item is listed only when it is a quest item of a listed quest (the rules of Engine/DropQuests.lua: the game names the quest,
--    or it is the quest's objective / start / provided item and the game says it is a quest item). Never gear, never a non-quest
--    item, never an item a quest that stays also uses, never an item a step still to come needs;
--  * while you are partnered, a quest your partner still has or still needs is never listed, and when their route is not known
--    nothing is listed at all.
-- Cleaning: the game lets an add-on abandon a quest or destroy an item only from a real click, so ONE click cleans ONE entry: the
-- first ticked one. A quest is abandoned (Compat.AbandonQuest). An item is asked about first; the click on Destroy destroys that one
-- item (Compat.DeleteSlot). The log and the bags are read again inside every click, and an entry that changed since the list was
-- drawn is left alone. Nothing happens in combat.
-- Asking by itself (the setting cleanupPopups, on unless turned off): while the list has entries the guide asks about them itself, one
-- at a time, in one of the game's own boxes: "Are you sure you want to drop <quest>?" / "Are you sure you want to destroy <item>?",
-- Yes / No (UI/GuideCleanup.lua shows the box). The click on Yes is the real click that cleans that ONE entry, after the log and the
-- bags are read again. No keeps the entry and is remembered with the character (NEW key cleanupDeclined), so it is never asked about
-- again; it stays in the list, unticked. Never in combat, never on a loading screen, never while another of the game's boxes is up.
local ADDON, Panoply = ...
local C = Panoply.Compat
local GC = { entries = {}, unticked = {}, ticked = {}, cleaned = {}, skipped = {}, dirty = true, loading = true }
Panoply.GuideCleanup = GC

GC.MIN_GAP = 0.5      -- seconds between two readings of the log and the bags (the game sends many changes in a row)
GC.WHY = {
  skipped = "You skipped this in your guide",
  passed = "Your guide has moved past this quest",
  unused = "Your guide does not use this quest for this character",
  low = "Too low for your level now",           -- A gray quest the route does not name
  zoneLeft = "Your guide has left this zone",    -- A quest the route does not name, of a zone no step still to come is in
  notInGuide = "Not in your guide",              -- A quest the route does not name, of no category, any zone
}
GC.READY = ". Ready to hand in"
GC.ITEM_WHY = "Quest item, only for %s"
GC.NOTE_COMBAT = "You are in combat. Clean up when the fight is over."
GC.NOTE_CHANGED = "Your quest log or bags changed, so the list was read again. Nothing was cleaned up."
GC.NOTE_NONE = "Tick what you want to clean up first."
GC.NOTE_CONFIRM = "Destroy %s? A destroyed item cannot be brought back."
GC.NOTE_KEPT = "Kept %s."
GC.NOTE_QUEST_FAILED = "The game did not let Panoply Suite abandon %s. Abandon it from the quest log."
GC.NOTE_ITEM_FAILED = "The game did not let Panoply Suite destroy %s. Delete it by hand."
GC.SAID_QUEST = "Abandoned %s."
GC.SAID_ITEM = "Destroyed %s."
-- the questions the guide asks by itself
GC.ASK_GAP = 1.0      -- seconds from one question's answer to the next question
GC.ASK_QUEST = "Are you sure you want to drop %s?"
GC.ASK_ITEM = "Are you sure you want to destroy %s?"
GC.YES, GC.NO = "Yes", "No"
GC.POPUP = "PANOPLYSUITE_CLEANUP"

-- what this file asks of the guide engine; a release without one of them is not read (nothing is listed then)
GC.ENGINE_NEEDS = { "GetGuide", "GetStepIndex", "GetLiveStep", "GetStepView", "IsQuestSkipped", "KeptItems", "CarriedQuests", "GetBehind",
                    "IsPinned", "GetAlong", "TabLiveSteps", "WantsQuest", "GuideEnded" }

local function DQ() return Panoply.DropQuests end
local function quoted(title) return "'" .. tostring(title) .. "'" end
local function itemWords(e) return (e.count or 1) > 1 and ("%s x%d"):format(e.name, e.count) or tostring(e.name) end
GC.ItemWords = itemWords

-------------------------------------------------------------------------------
-- The route: which quests of the log it has left behind, and which items it still needs
-------------------------------------------------------------------------------
-- A route answer is { left = { [questID] = "skipped" | "passed" | "unused" | a DropQuests.WHY key }, needsItem = function(itemID) },
-- or nil and why when the route cannot be read (nothing is listed then).

-- One goal of a guide step that names the quest: "need" (the route still wants the quest), "left" and why, or nil (says nothing).
-- view / gv: the engine's own view of the step and the goal; step / goal: the guide's own tables; from: the first step not yet passed.
local function judge(view, gv, step, goal, s, from, groupSkipped)
  if type(view) ~= "table" or type(gv) ~= "table" then return "need" end
  local st = view.status
  if st == "na" then
    if s < from or step.when == nil then return "left", "unused" end
    -- a step still to come that a condition leaves out (a level, a quest done) may come back: the quest is kept. Only a group
    -- quest the player said to skip is left for good.
    if groupSkipped(step, goal.quest) then return "left", "skipped" end
    return "need"
  end
  if view.skipped or st == "skipped" then return "left", "skipped" end
  local gs = gv.status
  if gs == "na" then
    if s >= from and goal.only == nil then return "need" end
    return "left", "unused"
  end
  -- the quest is in the log, so a goal of it reads skipped only when the player skipped it
  if gs == "skipped" then return "left", "skipped" end
  if gs == "done" then
    if goal.t == "accept" then return nil end   -- the pick-up is done: the quest's other goals decide
    if s < from then return "left", "passed" end
    return "need"
  end
  return "need"   -- open: still to do, here or along the way
end

-- The guide engine's route (WoW Forever).
function GC:EngineRoute(logSet)
  local PE = Panoply.PanoplyGuideEngine
  local p = PE.P()
  local E = type(p) == "table" and p.Engine or nil
  if type(E) ~= "table" then return nil, "no guide engine" end
  for _, name in ipairs(self.ENGINE_NEEDS) do
    if type(E[name]) ~= "function" then return nil, "the guide engine has no " .. name end
  end
  local failed
  local function ask(name, ...)
    local ok, v = pcall(E[name], ...)
    if not ok then failed = failed or name Panoply:Debug("clean-up", name, v) return nil end
    return v
  end
  local guide = ask("GetGuide")
  if type(guide) ~= "table" or type(guide.steps) ~= "table" or guide.id == nil then return nil, "no guide" end
  local steps = guide.steps
  local live, index = ask("GetLiveStep"), ask("GetStepIndex")
  local from
  if live == nil then
    -- no step left: only when the engine itself says the guide ended (never while it has not worked the place out yet)
    if ask("GuideEnded", guide.id) ~= true then return nil, "the guide has no place yet" end
    from = #steps + 1
  elseif index ~= live then
    return nil, "looking at another step"     -- the engine's step states are about the step looked at, not the place
  else
    from = live
  end
  -- every goal that names a quest of the log
  local refs, turnin, carried = {}, {}, {}
  for s, step in ipairs(steps) do
    for g, goal in ipairs(type(step.goals) == "table" and step.goals or {}) do
      local q = goal.quest
      if type(q) == "number" and logSet[q] then
        refs[q] = refs[q] or {}
        refs[q][#refs[q] + 1] = { s, g }
        if goal.t == "turnin" then turnin[q] = true end
        if goal.carriedTo ~= nil then carried[q] = true end
      end
    end
  end
  -- quests the engine itself still has work for outside the steps ahead
  local held = {}
  for _, e in ipairs(ask("CarriedQuests", guide.id) or {}) do if type(e) == "table" and e.quest then held[e.quest] = true end end
  for _, e in ipairs(ask("GetBehind") or {}) do if type(e) == "table" and e.quest then held[e.quest] = true end end
  for _, e in ipairs(ask("GetAlong") or {}) do
    if type(e) == "table" then
      if e.pin then held[e.pin] = true end
      for _, gv in ipairs(type(e.goals) == "table" and e.goals or {}) do if type(gv) == "table" and gv.quest then held[gv.quest] = true end end
    end
  end
  -- the other guides that are open: every quest and item from their own place on
  local tabs = ask("TabLiveSteps")
  if type(tabs) ~= "table" then return nil, "the open guides could not be read" end
  local others = {}
  for _, t in ipairs(tabs) do
    local g = type(t) == "table" and t.guide or nil
    if type(g) == "table" and g ~= guide and t.live and type(g.steps) == "table" then others[#others + 1] = { steps = g.steps, from = t.live } end
  end
  for _, o in ipairs(others) do
    for s = o.from, #o.steps do
      for _, goal in ipairs(type(o.steps[s].goals) == "table" and o.steps[s].goals or {}) do
        if type(goal.quest) == "number" then held[goal.quest] = true end
      end
    end
  end
  if failed then return nil, "the guide engine did not answer " .. failed end
  -- a step left out because the player answered "skip" for its group quest (the step's own `when group` condition)
  local function groupSkipped(step, q)
    if type(E.GroupAnswer) ~= "function" or type(step.when) ~= "table" then return false end
    for _, pr in ipairs(step.when) do
      if type(pr) == "table" and pr.k == "group" and pr.q == q and not pr.neg then
        local ok, answer = pcall(E.GroupAnswer, q)
        return ok and answer == "skip"
      end
    end
    return false
  end
  -- judge each quest of the log that the guide names
  local left, views = {}, {}
  for q, list in pairs(refs) do
    local skipped = ask("IsQuestSkipped", q) == true
    local why
    if not held[q] and not carried[q] and (turnin[q] or skipped) and ask("IsPinned", q) ~= true then
      local need, any = false, {}
      for _, r in ipairs(list) do
        local s, g = r[1], r[2]
        local view = views[s]
        if view == nil then view = ask("GetStepView", s) or false views[s] = view end
        local verdict, reason = judge(view, view and view.goals and view.goals[g], steps[s], steps[s].goals[g], s, from, groupSkipped)
        if verdict == "need" then need = true break end
        if verdict == "left" then any[reason] = true end
      end
      if skipped then
        why = "skipped"
      elseif not need then
        why = (any.skipped and "skipped") or (any.passed and "passed") or (any.unused and "unused") or nil
      end
      -- the engine's own word last: a hand-in it would do now (a "while you are here" line) keeps the quest
      if why and ask("WantsQuest", "turnin", q) == true then why = nil end
    end
    left[q] = why
  end
  if failed then return nil, "the guide engine did not answer " .. failed end
  local kept = ask("KeptItems")
  if type(kept) ~= "table" then return nil, "the items the guide keeps could not be read" end
  -- Items the route still needs: what a goal from here on names (of this guide and the other open ones), unless the goal is of a
  -- quest that is being left; and what the engine keeps for a quest already collected for, unless that quest is being left.
  local ahead
  local function goalItems(goal, into, gone)
    if type(goal.quest) == "number" and gone[goal.quest] then return end
    if type(goal.item) == "number" then into[goal.item] = true end
    for _, r in ipairs(type(goal.reagents) == "table" and goal.reagents or {}) do
      if type(r) == "table" and type(r.item) == "number" then into[r.item] = true end
    end
  end
  local function needsItem(itemID, gone)
    if not ahead then
      ahead = { items = {}, quests = {} }
      local function scan(list, a)
        for s = a, #list do
          for _, goal in ipairs(type(list[s].goals) == "table" and list[s].goals or {}) do
            goalItems(goal, ahead.items, gone)
            if type(goal.quest) == "number" and not gone[goal.quest] then ahead.quests[goal.quest] = true end
          end
        end
      end
      scan(steps, from)
      for _, o in ipairs(others) do scan(o.steps, o.from) end
      -- the quest items of every quest still to come, as the quest data links them
      for q in pairs(ahead.quests) do for it in pairs(DQ().LinkedItems(q)) do ahead.items[it] = true end end
    end
    if ahead.items[itemID] then return true end
    local s = kept[itemID]
    if s == nil then return false end
    if type(s) ~= "number" or s >= from or not steps[s] then return true end
    -- kept for a step behind: by a quest collected for and handed in later. Needed unless every such quest is being left.
    local found = false
    for _, goal in ipairs(type(steps[s].goals) == "table" and steps[s].goals or {}) do
      if goal.item == itemID then
        found = true
        if not (type(goal.quest) == "number" and gone[goal.quest]) then return true end
      end
    end
    return not found
  end
  -- What the route names or holds anywhere (a quest it names is judged above, never by the own-quest reasons), and the
  -- quests named on a step still to come (of this guide and the other open ones), whose zones are the zones still to come
  local named, aheadQ = {}, {}
  for q in pairs(refs) do named[q] = true end
  for q in pairs(held) do named[q] = true end
  for s = from, #steps do
    for _, goal in ipairs(type(steps[s].goals) == "table" and steps[s].goals or {}) do
      if type(goal.quest) == "number" then aheadQ[goal.quest] = true end
    end
  end
  for _, o in ipairs(others) do
    for s = o.from, #o.steps do
      for _, goal in ipairs(type(o.steps[s].goals) == "table" and o.steps[s].goals or {}) do
        if type(goal.quest) == "number" then aheadQ[goal.quest] = true end
      end
    end
  end
  -- pinned, or a hand-in the engine would do now: kept (an engine that does not answer keeps it too)
  local function keeps(q)
    local okP, pinned = pcall(E.IsPinned, q)
    local okW, wants = pcall(E.WantsQuest, "turnin", q)
    return not okP or not okW or pinned == true or wants == true
  end
  return { left = left, needsItem = needsItem, source = "engine", named = named, aheadQuests = aheadQ, keeps = keeps }
end

-- Panoply Suite's own step list (Engine/Steps.lua): the steps before the one you are on are passed, the rest are still to come.
function GC:StepsRoute(logSet)
  local E, P = Panoply.Engine, Panoply.Planner
  local steps = E and E.steps
  if type(steps) ~= "table" or #steps == 0 then return nil, "no route" end
  local index = math.max(1, tonumber(E.index) or 1)
  local need, passed, turnin = {}, {}, {}
  for i, step in ipairs(steps) do
    if step.logOnly then return nil, "following the quest log" end   -- steps made from the log itself are no route
    for _, g in ipairs(type(step.goals) == "table" and step.goals or {}) do
      local q = g.questID
      if type(q) == "number" then
        if i >= index then need[q] = true else passed[q] = true end
        if g.type == "turnin" then turnin[q] = true end
      end
    end
  end
  local left = {}
  for q in pairs(passed) do if logSet[q] and not need[q] and turnin[q] then left[q] = "passed" end end
  -- quests the planner left out of the route (dungeon, raid, elite, lead-in), in its own words (Engine/DropQuests.lua WHY)
  for _, s in ipairs(P and P.skippedLog or {}) do
    local q = s.questID
    if type(q) == "number" and logSet[q] and not need[q] and not (P.planSet and P.planSet[q]) then left[q] = DQ().WHY[s.why or ""] and s.why or "skipped" end
  end
  local ahead
  local function needsItem(itemID, gone)
    if not ahead then
      ahead = {}
      for i = index, #steps do
        for _, g in ipairs(type(steps[i].goals) == "table" and steps[i].goals or {}) do
          if not (g.questID and gone[g.questID]) then
            if type(g.itemID) == "number" then ahead[g.itemID] = true end
            if type(g.questID) == "number" then for it in pairs(DQ().LinkedItems(g.questID)) do ahead[it] = true end end
          end
        end
      end
      for q in pairs(P and P.planSet or {}) do if not gone[q] and not passed[q] then for it in pairs(DQ().LinkedItems(q)) do ahead[it] = true end end end
    end
    return ahead[itemID] == true
  end
  -- What the route names anywhere or plans, and the quests still to come (see GC:OwnReason)
  local named, aheadQ = {}, {}
  for q in pairs(need) do named[q] = true aheadQ[q] = true end
  for q in pairs(passed) do named[q] = true end
  for q in pairs(P and P.planSet or {}) do named[q] = true if not passed[q] then aheadQ[q] = true end end
  for _, s in ipairs(P and P.skippedLog or {}) do if type(s.questID) == "number" then named[s.questID] = true end end
  return { left = left, needsItem = needsItem, source = "steps", named = named, aheadQuests = aheadQ }
end

function GC:Route(logSet)
  if Panoply:PlayAlong() then return nil, "playing along" end
  local PE = Panoply.PanoplyGuideEngine
  if PE and PE:Active() then return self:EngineRoute(logSet) end
  return self:StepsRoute(logSet)
end

-------------------------------------------------------------------------------
-- The partner
-------------------------------------------------------------------------------
-- The quests a partner still has or needs: a set (empty with no partner), or nil and why while partnered with their route not known.
function GC:PartnerNeeds()
  local set = {}
  local old = DQ():PartnerNeeds()
  if old == nil then return nil, "partner route unknown" end
  if old ~= true then for q in pairs(old) do set[q] = true end end
  local PP = Panoply.PanoplyGuideParty
  if PP and PP.Enabled and PP:Enabled() and PP:InParty() then
    -- a party member whose add-on cannot share its guide step: their route is not known
    if #PP:Others() > 0 then return nil, "partner route unknown" end
    for _, row in ipairs(PP:Partners()) do
      -- on your step or ahead of you, on your guide: what you left behind is behind them too. Anything else (another guide, behind
      -- you, not heard yet): what you left may still be on their way.
      if row.relation ~= "same" and row.relation ~= "ahead" then return nil, "partner route unknown" end
    end
    for _, m in ipairs(PP:Members()) do
      for q in pairs(type(m.quests) == "table" and m.quests or {}) do set[q] = true end
    end
  end
  return set
end

-------------------------------------------------------------------------------
-- The list
-------------------------------------------------------------------------------
local function questKey(id) return "q:" .. id end
local function itemKey(it) return ("i:%d:%d:%d"):format(it.itemID, it.bag, it.slot) end

-- The entries the player answered No about, kept with the character: a quest by its id, an item by its id.
local function declinedKey(e) return e.kind == "quest" and ("q:" .. tostring(e.questID)) or ("i:" .. tostring(e.itemID)) end
function GC:Declined(e)
  local d = Panoply.cdb and Panoply.cdb.cleanupDeclined
  return type(d) == "table" and d[declinedKey(e)] == true
end

function GC:Checked(e)
  if self.unticked[e.key] then return false end
  if self.ticked[e.key] then return true end
  return e.auto ~= false and not self:Declined(e)   -- an entry the player answered No about starts unticked
end
function GC:SetChecked(e, on)
  self.unticked[e.key], self.ticked[e.key] = (not on) or nil, on and true or nil
  if not on and self.pending and self.pending.key == e.key then self.pending = nil end
end

-- Read the log, the route, the partner and the bags now. Returns the entries (quests by name, then items by name) and, when
-- nothing can be listed, why.
function GC:Scan()
  local D = DQ()
  local logSet, byID = {}, {}
  for _, q in ipairs(C.IterQuestLog()) do logSet[q.questID] = true byID[q.questID] = q end
  for q in pairs(self.cleaned) do if logSet[q] then self.cleaned[q] = nil end end   -- taken again: judged like any other quest
  local route, why = self:Route(logSet)
  if not route then return {}, why end
  local partner, pwhy = self:PartnerNeeds()
  if not partner then return {}, pwhy end
  local P, E, PP = Panoply.Planner, Panoply.Engine, Panoply.PanoplyGuideParty
  local entries, left = {}, {}
  for q, reason in pairs(route.left) do
    local deferred = (P and P.deferredSet and P.deferredSet[q]) or (E and E.deferred and E.deferred[q])
    local waits = PP and PP.Waiting and PP:Waiting(q)
    if logSet[q] and not deferred and not partner[q] and not waits then
      local rec = byID[q]
      left[q] = true
      entries[#entries + 1] = { kind = "quest", key = questKey(q), questID = q, title = rec.title or ("Quest " .. q), ready = rec.isComplete and true or false,
        reason = reason, why = (self.WHY[reason] or D.WHY[reason] or self.WHY.passed) .. (rec.isComplete and self.READY or ""),
        auto = not rec.isComplete }    -- a quest ready to hand in starts unticked
    end
  end
  -- The quests the route does not name at all: gray for your level, of a zone the guide has left, or not in your guide
  for q, rec in pairs(byID) do
    local reason = not route.left[q] and self:OwnReason(q, rec, route)
    local deferred = (P and P.deferredSet and P.deferredSet[q]) or (E and E.deferred and E.deferred[q])
    local waits = PP and PP.Waiting and PP:Waiting(q)
    if reason and not deferred and not partner[q] and not waits then
      left[q] = true
      entries[#entries + 1] = { kind = "quest", key = questKey(q), questID = q, title = rec.title or ("Quest " .. q), ready = rec.isComplete and true or false,
        reason = reason, why = self.WHY[reason] .. (rec.isComplete and self.READY or ""), auto = not rec.isComplete }
    end
  end
  table.sort(entries, function(a, b) if a.title ~= b.title then return tostring(a.title) < tostring(b.title) end return a.questID < b.questID end)
  -- items: of the listed quests, and of the quests abandoned from this list since login (the game may leave their items behind)
  local gone, all = {}, {}
  for q in pairs(left) do gone[q] = true end
  for q in pairs(self.cleaned) do if not partner[q] then gone[q] = true end end
  for q in pairs(logSet) do all[q] = true end
  for q in pairs(gone) do all[q] = true end
  local items = {}
  if next(gone) then
    local byQuest, users = D.QuestItems(all)
    local seen = {}
    for q in pairs(gone) do
      for _, it in ipairs(byQuest[q] or {}) do
        local key = itemKey(it)
        if not seen[key] then
          seen[key] = true
          local shared = false
          for user in pairs(users[it.itemID] or {}) do if not gone[user] then shared = true end end
          if not shared and not route.needsItem(it.itemID, gone) then
            local title = byID[q] and byID[q].title or self.cleaned[q]
            items[#items + 1] = { kind = "item", key = key, questID = q, itemID = it.itemID, bag = it.bag, slot = it.slot, count = it.count,
              name = it.name, icon = it.icon, link = it.link,
              why = self.ITEM_WHY:format(type(title) == "string" and quoted(title) or "a quest you abandoned") }
          end
        end
      end
    end
    table.sort(items, function(a, b)
      if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
      if a.bag ~= b.bag then return a.bag < b.bag end
      return a.slot < b.slot
    end)
  end
  for _, e in ipairs(items) do entries[#entries + 1] = e end
  return entries
end

-- A level 12 quest stayed in a level 21 character's log: why a quest of the log that the route does not name may go,
-- or nil. "low": the game says it is gray for you (GC:Gray). "zoneLeft": its zone (GC:QuestZones) is none of the zones of the quests
-- of the steps still to come. "notInGuide" (auto-accept had filled the log with quests the guide never takes, in the
-- zone the guide is still in): any other quest the route does not name, of any zone or of none known, but never a class, profession,
-- dungeon or holiday quest (GC:CategoryQuest). Never a quest the route names, holds, plans, pins or would hand in now, and never by
-- zone or as not in your guide while no step still to come names a quest (the guide's place unknown, or the guide over).
function GC:OwnReason(q, rec, route)
  if type(route.named) ~= "table" or route.named[q] or route.aheadQuests[q] then return nil end
  if route.keeps and route.keeps(q) then return nil end
  if self:Gray(q, rec) == true then return "low" end
  if not next(route.aheadQuests) then return nil end
  if self:CategoryQuest(q) then return nil end
  local QD = Panoply.QuestData
  local mine = QD and QD.Available and QD:Available() and self:QuestZones(q, true)
  if mine then
    if not route.zonesAhead then
      route.zonesAhead = {}
      for a in pairs(route.aheadQuests) do for k in pairs(self:QuestZones(a, false) or {}) do route.zonesAhead[k] = true end end
    end
    local ahead = not next(route.zonesAhead)
    for k in pairs(mine) do if route.zonesAhead[k] then ahead = true break end end
    if not ahead then return "zoneLeft" end
  end
  return "notInGuide"
end

-- One game answer through pcall and Compat.Readable: the value, or nil when the call is missing, fails or is hidden.
local function ask(path, ...)
  local f = C.G(path)
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, ...)
  if not ok then return nil end
  return C.Readable(v)
end
local function level(v) v = tonumber(v) return v and v > 0 and v or nil end

-- Whether a quest is gray for you: true, false, or nil when the game cannot say (then it is not listed as gray, and nothing is ever
-- dropped by itself). The game's own answers first, in this order: the difficulty the quest title is coloured by
-- (C_PlayerInfo.GetContentDifficultyQuestForPlayer, gray = Enum.RelativeContentDifficulty.Trivial, 0), then
-- C_QuestLog.IsQuestTrivial; else the game's sum: your level (UnitEffectiveLevel) less the quest's difficulty level is more than the
-- green range (UnitQuestTrivialLevelRange, else C_QuestLog.GetTrivialRange, else GetQuestGreenRange). Exactly the green range below
-- you is still green (the game's own test is "more than"), so it is not listed: a quest still worth its XP is never offered.
function GC:Gray(q, rec)
  local d = ask("C_PlayerInfo.GetContentDifficultyQuestForPlayer", q)
  if type(d) == "number" then
    local E = _G.Enum and _G.Enum.RelativeContentDifficulty
    local trivial = type(E) == "table" and C.Readable(E.Trivial)
    return d == (type(trivial) == "number" and trivial or 0)
  end
  local t = ask("C_QuestLog.IsQuestTrivial", q)
  if type(t) == "boolean" then return t end
  local me = level(ask("UnitEffectiveLevel", "player")) or level((C.XPKnown()))
  local ql = level(ask("C_QuestLog.GetQuestDifficultyLevel", q)) or level(rec and rec.difficultyLevel) or level(rec and rec.level)
  local range = ask("UnitQuestTrivialLevelRange", "player")
  if type(range) ~= "number" then range = ask("C_QuestLog.GetTrivialRange") end
  if type(range) ~= "number" then range = ask("GetQuestGreenRange") end
  if not (me and ql and type(range) == "number" and range >= 0) then return nil end
  return me - ql > range
end

-- Whether a quest of your log is a category quest (a class, a profession, a dungeon, a holiday): our quest data's "zone" is
-- below 0, or the log header it sits under names none of the maps given (maps; when not given: the game's map for the quest, its
-- map in our quest data and the map you are on). No header and no category in our data: not a category (an unknown zone is not one).
function GC:CategoryQuest(q, maps)
  local QD = Panoply.QuestData
  local r = QD and QD.GetQuest and QD:GetQuest(q)
  local area = type(r) == "table" and tonumber(r.zone) or nil
  if area and area < 0 then return true end
  local hi = level(ask("C_QuestLog.GetHeaderIndexForQuest", q))
  local h = hi and ask("C_QuestLog.GetInfo", hi)
  local title = type(h) == "table" and C.Readable(h.title)
  if type(title) ~= "string" or title == "" then return false end
  if not maps then
    maps = {}
    local m = level(ask("C_QuestLog.GetQuestUiMapID", q)) or level(ask("GetQuestUiMapID", q))
    if m then maps[#maps + 1] = m end
    m = area and area > 0 and QD.UiMapForArea and QD:UiMapForArea(area)
    if m then maps[#maps + 1] = m end
    m = level(ask("C_Map.GetBestMapForUnit", "player"))
    if m then maps[#maps + 1] = m end
  end
  for _, m in ipairs(maps) do
    local info = ask("C_Map.GetMapInfo", m)
    if type(info) == "table" and C.Readable(info.name) == title then return false end
  end
  return true
end

-- The zones of a quest, as keys ("m<map id>" / "a<area id>"), or nil when not known. From our quest data (its area and that area's
-- map). For a quest of your log (live) the game's map for it (GetQuestUiMapID, 0 = unknown) is added, and the log header it sits
-- under is checked (GC:CategoryQuest with those maps): a header that is not the quest's zone is a category (a class, a profession, a
-- dungeon, a holiday), and a quest under a category is never said to be of a zone you left. A quest data "zone" below 0 is such a
-- category too.
function GC:QuestZones(q, live)
  local QD, keys = Panoply.QuestData, {}
  local r = QD and QD.GetQuest and QD:GetQuest(q)
  local area = type(r) == "table" and tonumber(r.zone) or nil
  if area and area < 0 then return nil end
  local maps = {}
  if area and area > 0 then
    keys["a" .. area] = true
    local m = QD.UiMapForArea and QD:UiMapForArea(area)
    if m then keys["m" .. m] = true maps[#maps + 1] = m end
  end
  if live then
    local m = level(ask("C_QuestLog.GetQuestUiMapID", q)) or level(ask("GetQuestUiMapID", q))
    if m then keys["m" .. m] = true table.insert(maps, 1, m) end
    if self:CategoryQuest(q, maps) then return nil end
  end
  return next(keys) and keys or nil
end

local function signature(entries)
  local t = {}
  for i, e in ipairs(entries) do t[i] = e.key .. "=" .. tostring(e.count or e.why) end
  return table.concat(t, ",")
end

-- Read everything again now. Returns the entries.
function GC:Build()
  self.dirty = false
  self.lastBuild = C.GetTime() or 0
  local ok, entries, why = pcall(self.Scan, self)
  if not ok then Panoply:Debug("clean-up scan", entries) entries, why = {}, "error" end
  self.entries, self.reason = entries, why
  local p = self.pending
  if p then
    local still
    for _, e in ipairs(entries) do if e.key == p.key and e.count == p.count then still = true end end
    if not still then self.pending = nil end
  end
  local a = self.asking
  if a then
    local still
    for _, e in ipairs(entries) do if e.key == a.key and e.count == a.count then still = true end end
    -- what the question was about is no longer listed: the question goes, and the next entry is looked at a moment later
    if not still then self:StopAsking() self:AskLater() end
  end
  local sig = signature(entries)
  self.changed = sig ~= self.sig
  self.sig = sig
  return entries
end

-- The entries to draw. Read again only after a change, out of combat, and not more often than GC.MIN_GAP.
function GC:List()
  if self.dirty and not C.InCombat() and ((C.GetTime() or 0) - (self.lastBuild or -100)) >= self.MIN_GAP then self:Build() end
  return self.entries
end

-- "2 quests, 1 item"
function GC:Summary()
  local q, i = 0, 0
  for _, e in ipairs(self.entries) do if e.kind == "quest" then q = q + 1 else i = i + 1 end end
  local parts = {}
  if q > 0 then parts[#parts + 1] = ("%d quest%s"):format(q, q == 1 and "" or "s") end
  if i > 0 then parts[#parts + 1] = ("%d item%s"):format(i, i == 1 and "" or "s") end
  return table.concat(parts, ", ")
end

-- Something the list is made from changed: it is read again a moment later (once), and the guide window is told when it differs.
function GC:Touch()
  self.dirty = true
  if self.queued then return end
  self.queued = true
  C.After(self.MIN_GAP + 0.05, function()
    GC.queued = nil
    if C.InCombat() then return end   -- in combat: PLAYER_REGEN_ENABLED touches again
    local UI = Panoply.UI
    if not (UI and UI.frame and UI.frame:IsShown()) then return end   -- not shown: read when the window draws it
    if GC.dirty then
      GC:Build()
      if GC.changed then Panoply:Fire("CLEANUP_CHANGED") end
    end
    GC:AskNext()
  end)
end

-------------------------------------------------------------------------------
-- Cleaning: one entry a click
-------------------------------------------------------------------------------
local function find(entries, key)
  for _, e in ipairs(entries) do if e.key == key then return e end end
  return nil
end

function GC:Next()
  for _, e in ipairs(self.entries) do if self:Checked(e) then return e end end
  return nil
end

local function done(self, note, ...)
  self.note = note
  Panoply:Fire("CLEANUP_CHANGED", "action")   -- a click in the list: the guide window keeps its note and buttons in view
  return ...
end

-- Abandon the quest of entry e / destroy the item of entry e (e is of the list as just read). Returns true when the game did it.
local function abandon(self, e)
  if not C.AbandonQuest(e.questID) then
    self:SetChecked(e, false)     -- the next click goes on with the next entry
    self.note = self.NOTE_QUEST_FAILED:format(quoted(e.title))
    return false
  end
  self.cleaned[e.questID] = e.title
  Panoply:Print(self.SAID_QUEST:format(quoted(e.title)))
  self:Build()
  Panoply:Fire("QUEST_CLEANED", e.questID)
  self.note = nil
  return true
end
local function destroy(self, e)
  if not (C.CanDeleteItems() and C.DeleteSlot(e.bag, e.slot, e.itemID)) then
    self:SetChecked(e, false)
    self.note = self.NOTE_ITEM_FAILED:format(itemWords(e))
    return false
  end
  Panoply:Print(self.SAID_ITEM:format(itemWords(e)))
  self:Build()
  Panoply:Fire("ITEM_CLEANED", e.itemID)
  self.note = nil
  return true
end

-- The Clean Up click. Cleans ONE entry: abandons the first ticked quest, or, for an item, asks first (GC:Confirm destroys it).
-- Returns "quest", entry | "confirm", entry | nil, why ("combat", "none", "changed", "failed").
function GC:CleanUp()
  self.pending = nil
  if C.InCombat() then return done(self, self.NOTE_COMBAT, nil, "combat") end
  local want = self:Next()
  -- the log and the bags as they are now, not as they were when the list was drawn
  local e = want and find(self:Build(), want.key)
  if not want then return done(self, #self.entries > 0 and self.NOTE_NONE or nil, nil, "none") end
  if not e or not self:Checked(e) then return done(self, self.NOTE_CHANGED, nil, "changed") end
  if e.kind == "item" then
    self.pending = { key = e.key, itemID = e.itemID, bag = e.bag, slot = e.slot, count = e.count, name = e.name }
    return done(self, self.NOTE_CONFIRM:format(itemWords(e)), "confirm", e)
  end
  if not abandon(self, e) then return done(self, self.note, nil, "failed") end
  return done(self, nil, "quest", e)
end

-- The Destroy click, after Clean Up asked about an item. Destroys that ONE item. Returns "item", entry | nil, why.
function GC:Confirm()
  local p = self.pending
  if not p then return nil, "none" end
  if C.InCombat() then return done(self, self.NOTE_COMBAT, nil, "combat") end   -- the question stays; answer it after the fight
  self.pending = nil
  local e
  for _, x in ipairs(self:Build()) do if x.key == p.key and x.count == p.count then e = x end end
  if not e or not self:Checked(e) then return done(self, self.NOTE_CHANGED, nil, "changed") end
  if not destroy(self, e) then return done(self, self.note, nil, "failed") end
  return done(self, nil, "item", e)
end

-- Cancel: the item stays in the bag, and its box is unticked so the next Clean Up goes on with the next entry.
function GC:Cancel()
  local p = self.pending
  if not p then return false end
  self.pending = nil
  local e = find(self.entries, p.key)
  if e then self:SetChecked(e, false) end
  return done(self, self.NOTE_KEPT:format(itemWords(p)), true)
end


-------------------------------------------------------------------------------
-- Asking by itself: one of the game's own boxes, one entry at a time
-------------------------------------------------------------------------------
-- Is one of the game's own boxes on screen (a question of the game's, or of another part of the add-on)?
local function gameBoxUp()
  local any = _G.StaticPopup_IsAnyDialogShown
  if type(any) == "function" then
    local ok, up = pcall(any)
    if ok then return up and true or false end
    Panoply:Debug("clean-up", "StaticPopup_IsAnyDialogShown", up)
  end
  for i = 1, tonumber(_G.STATICPOPUP_NUMDIALOGS) or 4 do
    local f = _G["StaticPopup" .. i]
    if type(f) == "table" and type(f.IsShown) == "function" and f:IsShown() then return true end
  end
  return false
end

-- May the guide ask now? true, or nil and why.
function GC:CanAsk()
  if not Panoply.db or Panoply.db.cleanupPopups == false then return nil, "off" end
  if type(_G.StaticPopupDialogs) ~= "table" or type(_G.StaticPopup_Show) ~= "function" then return nil, "no box" end
  if self.asking then return nil, "asking" end
  if self.loading then return nil, "loading" end
  if C.InCombat() then return nil, "combat" end
  local UI = Panoply.UI
  if not (UI and UI.frame and UI.frame:IsShown()) or UI.mode == "ask" then return nil, "no guide window" end
  if ((C.GetTime() or 0) - (self.lastAsk or -100)) < self.ASK_GAP then return nil, "gap" end
  if gameBoxUp() then return nil, "box" end
  return true
end

-- The entry the guide would ask about next: the first ticked one the player has not answered No about and that was not already
-- asked about with no answer since login. An item is asked about only once its quest has left the log (the quest is asked about first,
-- and a quest that is kept keeps its items).
function GC:AskCandidate()
  local inLog = {}
  for _, e in ipairs(self.entries) do if e.kind == "quest" then inLog[e.questID] = true end end
  for _, e in ipairs(self.entries) do
    if self:Checked(e) and not self:Declined(e) and not self.skipped[e.key] and not (e.kind == "item" and inLog[e.questID]) then return e end
  end
  return nil
end

-- Look again a moment later (once).
function GC:AskLater()
  if self.askQueued then return end
  self.askQueued = true
  C.After(self.ASK_GAP + 0.05, function() GC.askQueued = nil GC:AskNext() end)
end

-- Ask about the next entry, when the guide may. Returns what is asked, or nil and why.
function GC:AskNext()
  local ok, why = self:CanAsk()
  if not ok then
    if why == "gap" or why == "box" then self:AskLater() end   -- waiting for a moment, or for a box of the game's to go
    return nil, why
  end
  self:List()   -- read again when something changed
  local e = self:AskCandidate()
  if not e then return nil, "none" end
  local item = e.kind == "item"
  local ask = { key = e.key, kind = e.kind, questID = e.questID, itemID = e.itemID, count = e.count, title = e.title, name = e.name,
                memory = declinedKey(e), words = item and itemWords(e) or quoted(e.title) }
  ask.text = (item and self.ASK_ITEM or self.ASK_QUEST):format(ask.words)
  self.asking = ask
  local CS = Panoply.GuideCleanupUI
  if not (CS and CS.Ask and CS:Ask(ask)) then
    -- the game showed no box (none free, or the character is dead): asked again later
    self.asking = nil
    self:AskLater()
    return nil, "not shown"
  end
  return ask
end

-- Take the question away without an answer (a fight, a loading screen, the setting turned off, its entry gone): nothing is remembered.
function GC:StopAsking()
  local a = self.asking
  if not a then return false end
  self.asking = nil
  local CS = Panoply.GuideCleanupUI
  if CS and CS.StopAsk then CS:StopAsk() end
  return true
end

-- The box closed. With no answer (the game or another add-on took it away) the entry is not asked about again until the next login.
function GC:AskClosed(ask)
  if not ask or self.asking ~= ask then return false end
  self.asking = nil
  self.lastAsk = C.GetTime() or 0
  self.skipped[ask.key] = true
  self:AskLater()
  return true
end

-- The click on Yes or No in the box (a real click). Yes cleans that ONE entry, after the log and the bags are read again; No keeps it
-- and remembers that with the character. Returns "quest" | "item" | "kept", or nil and why ("none", "combat", "changed", "failed",
-- "closed").
function GC:Answer(ask, yes, reason)
  if not ask or self.asking ~= ask then return nil, "none" end
  self.asking = nil
  self.lastAsk = C.GetTime() or 0
  if not yes then
    if reason ~= "clicked" then
      -- not the player's click on No (the game closed the box): nothing is remembered; not asked again until the next login
      self.skipped[ask.key] = true
      self:AskLater()
      return nil, "closed"
    end
    if Panoply.cdb then
      if type(Panoply.cdb.cleanupDeclined) ~= "table" then Panoply.cdb.cleanupDeclined = {} end
      Panoply.cdb.cleanupDeclined[ask.memory] = true
    end
    self:AskLater()
    return done(self, self.NOTE_KEPT:format(ask.words), "kept")
  end
  if C.InCombat() then return done(self, self.NOTE_COMBAT, nil, "combat") end   -- asked again when the fight is over
  -- the log and the bags as they are now, not as they were when the question was asked
  local e
  for _, x in ipairs(self:Build()) do if x.key == ask.key and x.count == ask.count then e = x end end
  self:AskLater()
  if not e or not self:Checked(e) or self:Declined(e) then return done(self, self.NOTE_CHANGED, nil, "changed") end
  local ok
  if e.kind == "item" then ok = destroy(self, e) else ok = abandon(self, e) end
  if not ok then
    self.skipped[e.key] = true
    return done(self, self.note, nil, "failed")
  end
  return done(self, nil, e.kind, e)
end

-------------------------------------------------------------------------------
-- When the list is read again
-------------------------------------------------------------------------------
for _, ev in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "BAG_UPDATE_DELAYED", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED" }) do
  Panoply:On(ev, function() GC:Touch() end)
end
for _, ev in ipairs({ "STEP_CHANGED", "STEPS_CHANGED", "PLAN_ADOPTED", "PLAN_FINISHED", "PARTNER_CHANGED", "QUESTS_DROPPED" }) do
  Panoply:Listen(ev, function() GC.note = nil GC:Touch() end)
end
-- the fight is over: the "in combat" line goes
Panoply:On("PLAYER_REGEN_ENABLED", function()
  if GC.note == GC.NOTE_COMBAT then GC.note = nil Panoply:Fire("CLEANUP_CHANGED") end
end)
-- a fight starts while a question is up: it goes, and is asked again when the fight is over (PLAYER_REGEN_ENABLED touches the list)
Panoply:On("PLAYER_REGEN_DISABLED", function() GC:StopAsking() end)
-- a loading screen: no question during it; the list is read again when it is over. GC.loading starts true: the add-on loads behind one.
Panoply:On("LOADING_SCREEN_ENABLED", function() GC.loading = true GC:StopAsking() end)
Panoply:On("LOADING_SCREEN_DISABLED", function() GC.loading = false GC:Touch() end)
-- the setting: turned off, the question on screen goes; turned on, the list is looked at again
Panoply:Listen("OPTION_CHANGED", function(key, value)
  if key ~= "cleanupPopups" then return end
  if value == false then GC:StopAsking() else GC:Touch() end
end)
