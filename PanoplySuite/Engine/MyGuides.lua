-- My guides. The guides the player builds, edits, records and follows, kept in
-- PanoplySuiteDB.myGuides (the one store, Engine/UserRoute.lua UserRoute:Store). Own code; it makes no frame (the
-- pages are UI/MyGuides.lua).
--
-- What is here:
--   the list (MG:List), Follow (UserRoute:FollowMine), Duplicate, Delete;
--   the builder's draft (MG.draft): start from my quests, start empty, record while I play; move up / down, remove, hand in here, a
--     note; add a quest from the log, a quest by name, my position; the route check (MG.RouteCheck) and Save;
--   the recorder (record while I play): accept, complete, hand-in and position steps appended as the player quests, with a pause. It
--     listens to the same game events Engine/QuestRecorder.lua listens to and writes ONLY into the draft: never into questRecords or
--     any other store of the data pipeline;
--   a My guide sent from the companion app (Engine/Plans.lua, a leveling plan with myGuide = { id, rev, title, base }): MG:MergeIncoming.
--
-- Saved data (NEW keys and NEW optional fields only; nothing existing is renamed or read differently):
--   PanoplySuiteDB.myGuides: a step may now also carry note = "<text>" (at most MG.MAX_NOTE characters), and a place
--     step its name. rev goes up by one at every save in the game. NEW optional fields: appRev, the rev of the companion app's
--     version when the record's steps ARE that version (set on new and updated, never on a kept-both copy's original); appSeen,
--     the highest rev received from the app for this id (a send already merged is not merged again).
--   PanoplySuiteCharDB.myGuide = "<gid>"      the My guide this character follows (guide mode "mine")
--   PanoplySuiteCharDB.guideDraft = { v = 1, id = gid | nil, title, steps = { ... same step shape ... }, recording = bool,
--     paused = bool }   the builder's draft, so a guide being recorded survives a reload. Capped like a guide (UR.MAX_STEPS steps).
local ADDON, Panoply = ...
local C = Panoply.Compat
local R = C.Readable
local UR = Panoply.UserRoute
local MG = {}
Panoply.MyGuides = MG

MG.MAX_NOTE = 120
MG.MAX_PLACE_NAME = 64
MG.SEARCH_MAX = 8
MG.APP_SUFFIX = " (from the companion app)"
MG.COMBAT_SAVE = "You are in combat. Your guide is saved when the fight ends."
MG.COMBAT_FOLLOW = "You are in combat. Your guide is followed when the fight ends."
MG.FULL = "This guide has %d steps, the most a guide can have."
MG.VERB = { accept = "Pick up", complete = "Work on", turnin = "Hand in" }
MG.KIND = { accept = "accept", complete = "do", turnin = "turnin" }   -- a step's action -> the icon it gets

local function db() return Panoply.db end
local function cdb() return Panoply.cdb end
local function wall() return (_G.time and _G.time()) or os.time() end

local function cut(s, max)
  s = tostring(s or ""):gsub("|", "/"):gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", "")
  if #s > max then
    local n = max
    while n > 0 and s:byte(n + 1) and s:byte(n + 1) >= 128 and s:byte(n + 1) < 192 do n = n - 1 end
    s = s:sub(1, n)
  end
  return s
end
MG.Cut = cut

local function copyStep(s)
  local t = s.target
  local out = { target = { kind = t.kind } }
  if t.kind == "quest" then
    out.target.id, out.target.action = t.id, t.action
    out.title = s.title
  else
    out.target.map, out.target.x, out.target.y, out.target.name = t.map, t.x, t.y, t.name
  end
  if type(s.note) == "string" and s.note ~= "" then out.note = s.note end
  return out
end
MG.CopyStep = copyStep

local function copySteps(list)
  local out = {}
  for i, s in ipairs(list or {}) do out[i] = copyStep(s) end
  return out
end

-------------------------------------------------------------------------------
-- The list
-------------------------------------------------------------------------------
function MG:Get(gid)
  local s = UR:Store(false)
  local rec = s and type(gid) == "string" and s.list[gid]
  if rec and UR.ValidRecord(rec) then return rec end
  return nil
end

-- "Edited just now" / "Edited today" / "Edited yesterday" / "Edited 4 days ago" (no dates in player text)
function MG.EditedText(t, now)
  now = now or wall()
  if type(t) ~= "number" then return "Edited some time ago" end
  local d = now - t
  if d < 120 then return "Edited just now" end
  local day = math.floor(d / 86400)
  if day <= 0 then return "Edited today" end
  if day == 1 then return "Edited yesterday" end
  if day < 60 then return ("Edited %d days ago"):format(day) end
  return "Edited a while ago"
end

-- the zone a step is in (a uiMap zone id), or nil
function MG.StepZone(s, from)
  local t = s and s.target
  if type(t) ~= "table" then return nil end
  if t.kind == "place" then return UR.ZoneOf(t.map) end
  local spot = MG.StepSpot(s, from)
  return spot and UR.ZoneOf(spot.map) or nil
end

-- where a quest step takes the player ({ map, x, y } in 0..1), or nil: the work, the hand-in, or the giver
function MG.StepSpot(s, from)
  local t = s.target
  if t.kind == "place" then return { map = t.map, x = t.x / 10000, y = t.y / 10000 } end
  if t.action == "accept" then
    local QD = Panoply.QuestData
    local q = QD and QD.Available and QD:Available() and QD:GetQuest(t.id)
    if not q then return nil end
    local ok, givers = pcall(QD.GiverSpots, QD, q)
    local best
    for _, g in ipairs(ok and givers or {}) do
      if type(g) == "table" and type(g.map) == "number" and type(g.x) == "number" and type(g.y) == "number" and not (g.x == 0 and g.y == 0) then
        best = best or { map = g.map, x = g.x, y = g.y }
      end
    end
    return best
  end
  local work, fin = UR.Spots(t.id, t.action == "turnin", from)
  if t.action == "turnin" then return fin end
  return work
end

-- { { id, title, steps, from, zone, edited, followed } } in the store's order
function MG:List()
  local s = UR:Store(false)
  local out = {}
  local following = self:FollowedId()
  for _, id in ipairs(s and s.order or {}) do
    local rec = s.list[id]
    if UR.ValidRecord(rec) then
      local zone
      for _, st in ipairs(rec.steps) do
        zone = MG.StepZone(st)
        if zone then break end
      end
      out[#out + 1] = { id = id, title = rec.title, steps = #rec.steps, from = rec.from, zone = zone and UR.ZoneName(zone) or nil,
                        edited = MG.EditedText(rec.edited), followed = following == id, rev = rec.rev }
    end
  end
  return out
end

-- the line under a guide's name on the My guides list
function MG.ListLine(v)
  local parts = {}
  parts[#parts + 1] = v.zone or "No zone yet"
  parts[#parts + 1] = v.steps == 1 and "1 step" or (("%d steps"):format(v.steps))
  parts[#parts + 1] = v.edited
  local line = table.concat(parts, " \194\183 ")
  if v.from == "app" then line = line .. " \194\183 from the companion app" end
  return line
end

function MG:FollowedId()
  local c = cdb()
  if Panoply:GuideMode() ~= "mine" or not c then return nil end
  return type(c.myGuide) == "string" and c.myGuide or nil
end

-------------------------------------------------------------------------------
-- Duplicate, delete
-------------------------------------------------------------------------------
local function newGid(s)
  local now = wall()
  local gid = ("g%d"):format(now)
  local n = 1
  while s.list[gid] do n = n + 1 gid = ("g%d-%d"):format(now, n) end
  return gid
end

local function uniqueTitle(s, base, skip)
  base = cut(base, UR.MAX_TITLE)
  if base == "" then base = "My guide" end
  local taken = {}
  for id, g in pairs(s.list) do if id ~= skip and type(g) == "table" and g.title then taken[g.title] = true end end
  local name, k = base, 1
  -- (the number always fits: base is cut to leave room for it, and the count is bounded, so this always ends)
  while taken[name] and k < 999 do k = k + 1 name = cut(cut(base, UR.MAX_TITLE - 4) .. " " .. k, UR.MAX_TITLE) end
  return name
end
MG.UniqueTitle = uniqueTitle

function MG:Duplicate(gid)
  local rec = self:Get(gid)
  if not rec then return false, "That guide is no longer saved." end
  local s = UR:Store(true)
  if #s.order >= UR.MAX_GUIDES then return false, ("You have %d saved guides, the most that can be kept."):format(UR.MAX_GUIDES) end
  local id = newGid(s)
  local copy = { id = id, title = uniqueTitle(s, rec.title .. " copy"), flavor = rec.flavor, faction = rec.faction, rev = 1, edited = wall(),
                 from = "game", steps = copySteps(rec.steps) }
  if not UR.ValidRecord(copy) then return false, "That guide could not be copied." end
  s.list[id] = copy
  local at = 1
  for i, o in ipairs(s.order) do if o == gid then at = i + 1 end end
  table.insert(s.order, at, id)
  UR:RegisterSaved(id)
  Panoply:Fire("MY_GUIDES_CHANGED", id)
  return true, id, copy.title
end

-- Delete (the page asks first). A guide this character follows is left first: back to the leveling guide.
function MG:Delete(gid)
  local s = UR:Store(false)
  if not (s and s.list[gid]) then return false, "That guide is no longer saved." end
  if self:FollowedId() == gid then
    if C.InCombat() then return false, "You are in combat. You can delete the guide you follow when the fight is over." end
    local ok, why = UR:SetMode("leveling")
    if not ok then return false, why end
  end
  local title = s.list[gid].title
  s.list[gid] = nil
  for i = #s.order, 1, -1 do if s.order[i] == gid then table.remove(s.order, i) end end
  UR.deleted = UR.deleted or {}
  UR.deleted[gid] = true
  UR:CloseTabOf(gid)
  local d = self.draft
  if d and d.id == gid then d.id, d.baseRev = nil, nil MG.KeepDraft() end
  Panoply:Fire("MY_GUIDES_CHANGED", gid)
  return true, title
end

-------------------------------------------------------------------------------
-- The builder's draft
-------------------------------------------------------------------------------
-- The draft lives in MG.draft and is mirrored into PanoplySuiteCharDB.guideDraft (so recording survives a reload).
local function keepDraft()
  local c = cdb()
  if not c then return end
  local d = MG.draft
  if not d then c.guideDraft = nil return end
  c.guideDraft = { v = 1, id = d.id, title = d.title, steps = d.steps, recording = d.recording or nil, paused = d.paused or nil, start = d.start,
                   baseRev = d.baseRev, dirty = d.dirty or nil }
end
MG.KeepDraft = keepDraft

function MG:Draft()
  if self.draft then return self.draft end
  local c = cdb()
  local saved = c and c.guideDraft
  if type(saved) == "table" and saved.v == 1 and type(saved.steps) == "table" then
    local steps = {}
    for _, s in ipairs(saved.steps) do
      if #steps >= UR.MAX_STEPS then break end
      local probe = { id = "draft", title = "Draft", from = "game", rev = 1, edited = 0, steps = { s } }
      if UR.ValidRecord(probe) and MG.ValidNote(s.note) then steps[#steps + 1] = copyStep(s) end
    end
    self.draft = { id = type(saved.id) == "string" and saved.id or nil, title = type(saved.title) == "string" and cut(saved.title, UR.MAX_TITLE) or "",
                   steps = steps, recording = saved.recording == true, paused = saved.paused == true, start = saved.start,
                   baseRev = tonumber(saved.baseRev), dirty = saved.dirty == true }
    if self.draft.id and not self:Get(self.draft.id) then self.draft.id, self.draft.baseRev = nil, nil end
    if self.draft.recording then self:SeenNow() end   -- (recording goes on after a reload; what is ready now is not a new step)
  end
  return self.draft
end

function MG.ValidNote(n) return n == nil or (type(n) == "string" and #n <= MG.MAX_NOTE) end

-- start: "quests" (from my quests: the From my quests order of the log now), "empty", or "record" (record while I play)
function MG:NewDraft(start)
  local steps = {}
  if start == "quests" then
    local ok, plan = pcall(UR.Plan, UR)
    for _, it in ipairs(ok and plan and plan.entries or {}) do
      if #steps >= UR.MAX_STEPS then break end
      steps[#steps + 1] = UR.SavedStep(it)
    end
  elseif start ~= "empty" and start ~= "record" then
    return false, "That is not one of the ways to start."
  end
  self.draft = { id = nil, title = "", steps = steps, start = start, recording = start == "record", paused = false }
  if start == "record" then self:SeenNow() end
  keepDraft()
  Panoply:Fire("GUIDE_DRAFT_CHANGED")
  return true
end

function MG:EditDraft(gid)
  local rec = self:Get(gid)
  if not rec then return false, "That guide is no longer saved." end
  self.draft = { id = gid, title = rec.title, steps = copySteps(rec.steps), start = "edit", recording = false, paused = false, baseRev = rec.rev }
  keepDraft()
  Panoply:Fire("GUIDE_DRAFT_CHANGED")
  return true
end

function MG:ClearDraft()
  self.draft = nil
  keepDraft()
  Panoply:Fire("GUIDE_DRAFT_CHANGED")
end

local function changed()
  if MG.draft then MG.draft.dirty = true end
  keepDraft()
  Panoply:Fire("GUIDE_DRAFT_CHANGED")
  return true
end

local function draftOrFail()
  local d = MG:Draft()
  if not d then return nil, "Start a guide first: from your quests, empty, or by recording." end
  return d
end

function MG:Move(i, delta)
  local d, why = draftOrFail()
  if not d then return false, why end
  local j = i + delta
  if not d.steps[i] or not d.steps[j] then return false end
  d.steps[i], d.steps[j] = d.steps[j], d.steps[i]
  return changed()
end

function MG:Remove(i)
  local d, why = draftOrFail()
  if not d then return false, why end
  if not d.steps[i] then return false end
  table.remove(d.steps, i)
  return changed()
end

function MG:SetNote(i, text)
  local d, why = draftOrFail()
  if not d then return false, why end
  local s = d.steps[i]
  if not s then return false end
  local n = cut(text, MG.MAX_NOTE)
  s.note = n ~= "" and n or nil
  return changed()
end

function MG:SetTitle(text)
  local d, why = draftOrFail()
  if not d then return false, why end
  local t = cut(text, UR.MAX_TITLE)
  if t ~= d.title then d.dirty = true end
  d.title = t
  keepDraft()
  return true
end

-- "Hand in here": the quest's hand-in step moves right after this step (one is added when the guide has none)
function MG:HandInHere(i)
  local d, why = draftOrFail()
  if not d then return false, why end
  local s = d.steps[i]
  if not (s and s.target.kind == "quest") then return false, "Only a quest step can be handed in." end
  if s.target.action == "turnin" then return false, "This step is the hand-in already." end
  local id = s.target.id
  local at
  for k, o in ipairs(d.steps) do if k ~= i and o.target.kind == "quest" and o.target.id == id and o.target.action == "turnin" then at = k break end end
  local hand
  if at then
    hand = table.remove(d.steps, at)
    if at < i then i = i - 1 end
  else
    if #d.steps >= UR.MAX_STEPS then return false, MG.FULL:format(UR.MAX_STEPS) end
    hand = { target = { kind = "quest", id = id, action = "turnin" }, title = s.title }
  end
  table.insert(d.steps, i + 1, hand)
  return changed()
end

local function add(d, step, at)
  if #d.steps >= UR.MAX_STEPS then return false, MG.FULL:format(UR.MAX_STEPS) end
  if at then table.insert(d.steps, at, step) else d.steps[#d.steps + 1] = step end
  return true
end

-- A quest of the log: worked on and handed in (only handed in when it is ready)
function MG:AddLogQuest(id)
  local d, why = draftOrFail()
  if not d then return false, why end
  id = tonumber(id)
  if not id or id <= 0 then return false end
  local entry
  for _, q in ipairs(C.IterQuestLog()) do if tonumber(R(q.questID)) == id then entry = q end end
  if not entry then return false, "That quest is no longer in your quest log." end
  local name = cut(UR.QuestName(id, entry.title), UR.MAX_TITLE)
  local ready = R(entry.isComplete) == true
  if not ready then
    local ok, err = add(d, { target = { kind = "quest", id = id, action = "complete" }, title = name })
    if not ok then return false, err end
  end
  local ok, err = add(d, { target = { kind = "quest", id = id, action = "turnin" }, title = name })
  if not ok then return false, err end
  return changed()
end

-- A quest by name, picked from MG:SearchQuests: picked up, worked on and handed in
function MG:AddQuest(id, name)
  local d, why = draftOrFail()
  if not d then return false, why end
  id = tonumber(id)
  if not id or id <= 0 then return false end
  if #d.steps + 3 > UR.MAX_STEPS then return false, MG.FULL:format(UR.MAX_STEPS) end
  local title = cut(UR.QuestName(id, name), UR.MAX_TITLE)
  for _, a in ipairs({ "accept", "complete", "turnin" }) do add(d, { target = { kind = "quest", id = id, action = a }, title = title }) end
  return changed()
end

-- My position: a go-to step named after the subzone (or the zone)
function MG:HereStep()
  local m, x, y = C.GetPlayerPos()
  if not (m and x and y) then return nil, "Your position cannot be read here." end
  x, y = math.floor(x * 10000 + 0.5), math.floor(y * 10000 + 0.5)
  if x < 0 or x > 10000 or y < 0 or y > 10000 then return nil, "Your position cannot be read here." end
  local S = Panoply.State
  local name = (S and S.subzone ~= "" and S.subzone) or (S and S.zone) or C.MapName(m) or "Your spot"
  return { target = { kind = "place", map = m, x = x, y = y, name = cut(name, MG.MAX_PLACE_NAME) } }
end

function MG:AddHere()
  local d, why = draftOrFail()
  if not d then return false, why end
  local step, err = self:HereStep()
  if not step then return false, err end
  local ok, e = add(d, step)
  if not ok then return false, e end
  return changed()
end

-- The quests whose names hold `text` (letters case-insensitive): the log's first, then Panoply Suite's quest data.
-- -> { { id, name, inLog, level } } (at most MG.SEARCH_MAX)
function MG:SearchQuests(text, limit)
  limit = limit or MG.SEARCH_MAX
  local want = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local out, seen = {}, {}
  if #want < 2 then return out end
  for _, q in ipairs(C.IterQuestLog()) do
    local id = tonumber(R(q.questID))
    if id and id > 0 then
      local name = UR.QuestName(id, q.title)
      if name:lower():find(want, 1, true) and not seen[id] and #out < limit then
        seen[id] = true
        out[#out + 1] = { id = id, name = name, inLog = true, level = tonumber(R(q.level)) }
      end
    end
  end
  local QD = Panoply.QuestData
  if #out < limit and QD and QD.Available and QD:Available() then
    local found = {}
    for id in QD:EachQuestId() do
      if not seen[id] then
        local q = QD:GetQuest(id)
        if q and type(q.name) == "string" and q.name:lower():find(want, 1, true) then found[#found + 1] = q end
      end
    end
    table.sort(found, function(a, b)
      local ea, eb = a.name:lower() == want, b.name:lower() == want
      if ea ~= eb then return ea end
      if a.level ~= b.level then return (a.level or 0) < (b.level or 0) end
      return a.id < b.id
    end)
    for _, q in ipairs(found) do
      if #out >= limit then break end
      out[#out + 1] = { id = q.id, name = q.name, inLog = false, level = q.level }
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- The route check (before saving): problems in plain words; the player may save anyway
-------------------------------------------------------------------------------
local function quoted(name) return '"' .. tostring(name) .. '"' end

local function otherSide(id)
  local QD = Panoply.QuestData
  local q = QD and QD.Available and QD:Available() and QD:GetQuest(id)
  if not (q and type(q.races) == "number" and q.races > 0) then return false end
  local info = C.PlayerInfo()
  local mask = info.raceID and QD:RaceMask(info.raceID) or 0
  if not mask or mask <= 0 then return false end
  return math.floor(q.races / mask) % 2 ~= 1
end
MG.OtherSide = otherSide

-- -> { { step = i, text = "..." } }, in step order
function MG.RouteCheck(steps)
  local out = {}
  local first = {}
  for i, s in ipairs(steps or {}) do
    local t = s.target
    if t.kind == "quest" then
      local f = first[t.id] or {}
      first[t.id] = f
      if not f[t.action] then f[t.action] = i end
    end
  end
  local from
  for i, s in ipairs(steps or {}) do
    local t = s.target
    local name = s.title or (t.kind == "quest" and UR.QuestName(t.id, nil)) or t.name or "Your spot"
    if t.kind == "quest" then
      local f = first[t.id]
      if f[t.action] == i and f.accept and f.accept > i and (t.action == "turnin" or t.action == "complete") then
        out[#out + 1] = { step = i, text = ("Step %d: you %s %s before you pick it up at step %d."):format(i,
          t.action == "turnin" and "hand in" or "work on", quoted(name), f.accept) }
      end
      if t.action == "turnin" and f.turnin == i and f.complete and f.complete > i then
        out[#out + 1] = { step = i, text = ("Step %d: you hand in %s before you work on it at step %d."):format(i, quoted(name), f.complete) }
      end
      local spot = MG.StepSpot(s, from)
      if not spot then
        out[#out + 1] = { step = i, text = ("Step %d: %s has no map spot. The quest log will show it."):format(i, quoted(name)) }
      else
        from = spot
      end
      -- (the faction line once per quest: at its first step)
      if otherSide(t.id) and i == math.min(f.accept or 999, f.complete or 999, f.turnin or 999) then
        out[#out + 1] = { step = i, text = ("Step %d: %s is for another race or faction."):format(i, quoted(name)) }
      end
    else
      from = { map = t.map, x = t.x / 10000, y = t.y / 10000 }
    end
  end
  return out
end

-- one card of the builder: { kind = "accept" | "do" | "turnin" | "goto", verb, name, zone, color, noSpot, note }
function MG.StepView(s, from)
  local t = s.target
  if t.kind == "place" then
    local zone = UR.ZoneOf(t.map)
    return { kind = "goto", verb = "Go to", name = t.name or "Your spot", zone = zone and UR.ZoneName(zone) or nil, note = s.note }
  end
  local spot = MG.StepSpot(s, from)
  local D = Panoply.Difficulty
  local lvl = Panoply.State and tonumber(Panoply.State.level)
  local qlevel = D and D.QuestLevel and D.QuestLevel(t.id) or nil
  local QD = Panoply.QuestData
  if not qlevel and QD and QD.Available and QD:Available() then
    local q = QD:GetQuest(t.id)
    qlevel = q and q.level or nil
  end
  local key = (D and D.Key and qlevel and lvl) and D.Key(qlevel, lvl) or nil
  return { kind = MG.KIND[t.action], verb = MG.VERB[t.action], name = s.title or UR.QuestName(t.id, nil),
           zone = spot and UR.ZoneName(UR.ZoneOf(spot.map)) or nil, color = key, noSpot = spot == nil, note = s.note, spot = spot, level = qlevel }
end

-------------------------------------------------------------------------------
-- Save
-------------------------------------------------------------------------------
-- -> true, gid, title | true, "after_combat" | false, why
function MG:Save()
  local d, why = draftOrFail()
  if not d then return false, why end
  if #d.steps == 0 then return false, "Add a step first." end
  if C.InCombat() then
    if not self.saveAfterFight then Panoply:Print(MG.COMBAT_SAVE) end
    self.saveAfterFight = true
    return true, "after_combat"
  end
  local s = UR:Store(true)
  local now = wall()
  local rec = d.id and s.list[d.id]
  local gid
  -- (the guide changed since this edit began: from the companion app, or on another character. Saving over it would lose that,
  -- so the edit is kept as a guide of its own, and the line says so)
  local stale = rec and d.baseRev and rec.rev ~= d.baseRev
  if stale then
    Panoply:Print(("%s changed since you began this edit, so your edit is saved as a guide of its own."):format(rec.title))
    rec = nil
  end
  if rec then
    gid = d.id
    rec.title = uniqueTitle(s, d.title ~= "" and d.title or rec.title, gid)
    rec.steps = copySteps(d.steps)
    rec.rev = (tonumber(rec.rev) or 1) + 1
    rec.edited = now
  else
    if #s.order >= UR.MAX_GUIDES then return false, ("You have %d saved guides, the most that can be kept."):format(UR.MAX_GUIDES) end
    gid = newGid(s)
    local firstZone
    for _, st in ipairs(d.steps) do firstZone = MG.StepZone(st) if firstZone then break end end
    local base = d.title ~= "" and d.title or (firstZone and ("My guide in " .. UR.ZoneName(firstZone)) or "My guide")
    local info = C.PlayerInfo()
    rec = { id = gid, title = uniqueTitle(s, base), flavor = C.Flavor(), faction = info.faction, rev = 1, edited = now, from = "game",
            steps = copySteps(d.steps) }
    if not UR.ValidRecord(rec) then return false, "That guide could not be saved." end
    s.list[gid] = rec
    table.insert(s.order, 1, gid)
  end
  if not UR.ValidRecord(rec) then return false, "That guide could not be saved." end
  d.id, d.title, d.baseRev, d.dirty = gid, rec.title, rec.rev, false
  d.recording, d.paused = false, false
  keepDraft()
  if UR.deleted then UR.deleted[gid] = nil end
  UR:RegisterSaved(gid)
  Panoply:Print(("Saved your guide: %s (%d steps). Any character on this account can follow it."):format(rec.title, #rec.steps))
  Panoply:Fire("MY_GUIDES_CHANGED", gid)
  Panoply:Fire("GUIDE_DRAFT_CHANGED")
  return true, gid, rec.title
end

-------------------------------------------------------------------------------
-- Record while I play: steps appended to the draft from the game's own quest events (never into questRecords)
-------------------------------------------------------------------------------
function MG:Recording()
  local d = self.draft or self:Draft()   -- (after a reload the saved draft is read back here, so recording goes on at once)
  return d ~= nil and d.recording == true and not d.paused
end

-- the quests ready to hand in right now (so a later QUEST_LOG_UPDATE only adds the ones that became ready)
function MG:SeenNow()
  self.ready = {}
  self.titles = self.titles or {}
  for _, q in ipairs(C.IterQuestLog()) do
    local id = tonumber(R(q.questID))
    if id and id > 0 and R(q.isComplete) == true then self.ready[id] = true end
  end
end

function MG:SetRecording(on)
  local d = self:Draft()
  if not d then
    local ok = self:NewDraft("record")
    return ok
  end
  d.recording = on and true or false
  d.paused = false
  if on then self:SeenNow() end
  return changed()
end

function MG:Pause(on)
  local d = self:Draft()
  if not (d and d.recording) then return false end
  d.paused = on and true or false
  if not on then self:SeenNow() end
  return changed()
end

-- append one recorded step (the same step twice in a row is kept once); a full draft stops recording and says so once
function MG:Record(step)
  local d = self.draft
  if not (d and d.recording and not d.paused) then return false end
  local last = d.steps[#d.steps]
  if last then
    local a, b = last.target, step.target
    if a.kind == b.kind and ((a.kind == "quest" and a.id == b.id and a.action == b.action) or (a.kind == "place" and a.map == b.map)) then return false end
  end
  if #d.steps >= UR.MAX_STEPS then
    d.recording = false
    Panoply:Print(("Recording stopped: your guide has %d steps, the most a guide can have."):format(UR.MAX_STEPS))
    return changed()
  end
  d.steps[#d.steps + 1] = step
  return changed()
end

local function questStep(id, action, title)
  return { target = { kind = "quest", id = id, action = action }, title = cut(UR.QuestName(id, title), UR.MAX_TITLE) }
end

local function logTitle(id)
  for _, q in ipairs(C.IterQuestLog()) do if tonumber(R(q.questID)) == id then return q.title end end
  return nil
end

Panoply:On("QUEST_ACCEPTED", function(_, a, b)
  if not MG:Recording() then return end
  local id = tonumber(R(b or a))
  if not id or id <= 0 then return end
  if MG.ready then MG.ready[id] = nil end
  MG:Record(questStep(id, "accept", logTitle(id)))
end)

Panoply:On("QUEST_TURNED_IN", function(_, a)
  if not MG:Recording() then return end
  local id = tonumber(R(a))
  if not id or id <= 0 then return end
  if MG.ready then MG.ready[id] = nil end
  MG:Record(questStep(id, "turnin", MG.titles and MG.titles[id]))
end)

Panoply:On("QUEST_LOG_UPDATE", function()
  if not MG:Recording() then return end
  if not MG.ready then MG:SeenNow() return end   -- (the first look only notes what is ready already)
  MG.titles = MG.titles or {}
  for _, q in ipairs(C.IterQuestLog()) do
    local id = tonumber(R(q.questID))
    if id and id > 0 then
      local t = R(q.title)
      if type(t) == "string" and t ~= "" then MG.titles[id] = t end
      if R(q.isComplete) == true and not MG.ready[id] then
        MG.ready[id] = true
        MG:Record(questStep(id, "complete", q.title))
      end
    end
  end
end)

Panoply:On("ZONE_CHANGED_NEW_AREA", function()
  if not MG:Recording() then return end
  local step = MG:HereStep()
  if step then MG:Record(step) end
end)

Panoply:On("PLAYER_REGEN_ENABLED", function()
  if C.InCombat() then return end
  if MG.saveAfterFight then
    MG.saveAfterFight = nil
    local ok, why = MG:Save()
    if not ok and why then Panoply:Print(why) end
  end
end)

-------------------------------------------------------------------------------
-- A My guide sent from the companion app (Engine/Plans.lua): merged into PanoplySuiteDB.myGuides
-------------------------------------------------------------------------------
-- plan: a cleaned leveling plan (Plans.Clean) with plan.myGuide = { id, rev, title, base } and steps in the Plans step shape.
-- The rule (keep both copies): the higher rev wins; when the guide was ALSO edited in the game since the companion
-- app read it (the game's rev is past the app's base, and the game's copy is not just the app's own last send: appRev, the rev
-- last received from the app, is kept on the record) and the app edited it too (its rev is past its base), both are kept: the
-- incoming one as a new guide titled "<title> (from the companion app)".
-- -> gid, how ("new" | "updated" | "copy" | "same" | "older") | nil, why
function MG:MergeIncoming(plan)
  local mg = type(plan) == "table" and plan.myGuide
  if type(mg) ~= "table" then return nil, "This plan is not a guide of your own." end
  local steps = {}
  for i, st in ipairs(plan.steps or {}) do
    if i > UR.MAX_STEPS then return nil, ("This guide has more than %d steps."):format(UR.MAX_STEPS) end
    local t = type(st) == "table" and st.target
    if type(t) ~= "table" then return nil, ("Step %d of this guide cannot be read."):format(i) end
    local s
    if t.kind == "quest" and type(t.id) == "number" and UR.ACTIONS[t.action or ""] then
      s = { target = { kind = "quest", id = t.id, action = t.action }, title = cut(st.title and st.title ~= "" and st.title or UR.QuestName(t.id, nil), UR.MAX_TITLE) }
    elseif t.kind == "place" and type(t.map) == "number" and type(t.x) == "number" and type(t.y) == "number" then
      s = { target = { kind = "place", map = t.map, x = t.x, y = t.y, name = (type(t.name) == "string" and t.name ~= "") and cut(t.name, MG.MAX_PLACE_NAME) or nil } }
    else
      return nil, ("Step %d is a kind of step a guide of your own cannot have."):format(i)
    end
    if type(st.note) == "string" and st.note ~= "" then s.note = cut(st.note, MG.MAX_NOTE) end
    steps[#steps + 1] = s
  end
  local s = UR:Store(true)
  local id = mg.id
  local rev = tonumber(mg.rev) or 1
  local base = tonumber(mg.base) or (rev - 1)
  local title = cut(mg.title ~= "" and mg.title or plan.title, UR.MAX_TITLE)
  local mine = s.list[id]
  local now = wall()
  local function record(gid, t, r)
    return { id = gid, title = t, flavor = plan.flavor, faction = (C.PlayerInfo().faction), rev = r, edited = now, from = "app", steps = steps }
  end
  local how, gid
  if not (mine and UR.ValidRecord(mine)) then
    if #s.order >= UR.MAX_GUIDES then return nil, ("You have %d saved guides, the most that can be kept."):format(UR.MAX_GUIDES) end
    local rec = record(id, uniqueTitle(s, title, id), math.max(1, rev))
    rec.appRev, rec.appSeen = rec.rev, rec.rev
    if not UR.ValidRecord(rec) then return nil, "This guide cannot be read." end
    s.list[id] = rec
    local listed = false
    for _, o in ipairs(s.order) do if o == id then listed = true end end
    if not listed then table.insert(s.order, 1, id) end
    how, gid = "new", id
  elseif (tonumber(mine.appSeen) or tonumber(mine.appRev) or 0) >= rev then
    return id, "same"                                  -- this send was merged already
  elseif rev <= base then
    return id, "older"                                 -- the companion app did not change it: the game's stays
  elseif mine.rev > base and mine.appRev ~= mine.rev then
    -- (the game's copy is past the app's base and is not simply the app's own last send: it was edited in the game)
    -- edited on both sides since the companion app read it: both kept
    if #s.order >= UR.MAX_GUIDES then return nil, ("You have %d saved guides, the most that can be kept."):format(UR.MAX_GUIDES) end
    local cid = cut(id, 56) .. "-app"
    local n = 1
    while s.list[cid] do n = n + 1 cid = ("%s-app%d"):format(cut(id, 54), n) end
    local rec = record(cid, uniqueTitle(s, cut(title, UR.MAX_TITLE - #MG.APP_SUFFIX) .. MG.APP_SUFFIX), 1)
    if not UR.ValidRecord(rec) then return nil, "This guide cannot be read." end
    mine.appSeen = rev                                 -- (the original stays the game's: its appRev is left as it was)
    s.list[cid] = rec
    local at = 1
    for i, o in ipairs(s.order) do if o == id then at = i + 1 end end
    table.insert(s.order, at, cid)
    how, gid = "copy", cid
  else
    mine.title = uniqueTitle(s, title, id)
    mine.steps = steps
    mine.rev = rev
    mine.appRev, mine.appSeen = rev, rev
    mine.edited = now
    mine.from = "app"
    if not UR.ValidRecord(mine) then return nil, "This guide cannot be read." end
    how, gid = "updated", id
  end
  if UR.deleted then UR.deleted[gid] = nil end
  UR:RegisterSaved(gid)
  Panoply:Fire("MY_GUIDES_CHANGED", gid)
  return gid, how
end
