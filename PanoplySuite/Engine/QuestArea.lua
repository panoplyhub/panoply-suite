-- Panoply Suite: the quest's area (WoW Forever only). Own code, written from Blizzard's API names and Panoply Suite's own code.
--
-- Nov 28 2026 ("have it done now"): on WoW Forever the game's map shades an AREA for each quest in the log. The guide engine
-- (PanoplyGuide, Engine/PanoplyGuideEngine.lua) still decides which step comes next and leads the way there, but it aims at one exact
-- point, which often sits oddly next to the game's shaded area. Close to a quest's objectives this file points the arrow at the game's
-- own area instead, says "You're in the area" once the player stands in it, and shades that area on the world map with a quest-area
-- frame of our own. Nothing of PanoplyGuide is copied, changed or re-tuned: it only reads which quest the guide is on (its public
-- Nav.API.Target, else Engine.GetWaypoint), so it keeps working whatever a new PanoplyGuide release changes in its routes.
--
-- Off (everything exactly as before) when any of these is not so: WoW Forever; the guide engine adapter is running; the setting
-- "Point at the quest's area" (questArea) is on; the parts of PanoplyGuide in NEEDS and the game functions it reads are there. Every
-- game call is in pcall and every answer goes through Compat.Readable: an error, a secret value or no answer means "no area".
-- It never casts, targets, interacts, moves or super-tracks, never re-targets PanoplyGuide (no Nav.API.Navigate here), and never hooks,
-- wraps or changes the game's map pins or frames: the area on the map is a QuestPOIFrame this file makes and owns.
local ADDON, Panoply = ...
local C = Panoply.Compat
local G = C.G
local R = C.Readable
local QA = {}
Panoply.QuestArea = QA

-- What this file needs from PanoplyGuide (the engine update tool in tools/ reads this list too, so a release that drops one is flagged).
-- A part missing: the quest area stays off and one debug line says which part.
local NEEDS = {
  { "Nav", "API", "Target" }, { "Engine", "GetWaypoint" }, { "Engine", "GetStepView" }, { "On" },
}
QA.NEEDS = NEEDS

-- The game functions it reads. The first two are needed; without IsInsideQuestBlob "in the area" is judged by distance alone.
QA.API_ON_MAP = "C_QuestLog.GetQuestsOnMap"
QA.API_ON_QUEST = "C_QuestLog.IsOnQuest"
QA.API_INSIDE = "C_Minimap.IsInsideQuestBlob"

-- The goals a quest area is for: the quest's objectives. A pick-up, a hand-in, a "Go to", a flight and every other goal keep
-- PanoplyGuide's own point.
QA.KINDS = { complete = true, kill = true, collect = true, interact = true, use = true }

-- The switch distance: the game's quest areas in the zones checked run about 60 to 250 yards across, with PanoplyGuide's point inside
-- or at the edge. Farther than this from the area's centre PanoplyGuide's walking route leads as before (it goes round water, cliffs
-- and towns); within it the walk left is short enough to go straight at the area's centre.
QA.AIM_YARDS = 120
-- Within this of the centre, while PanoplyGuide says arrived or search, the player is in the area even where the game gives no answer.
QA.HERE_YARDS = 25
QA.POLL_SECONDS = 1             -- how often "inside the area" is asked, only while an area is active
-- the game's standard quest-area textures (the game's own art)
QA.FILL_TEXTURE = "Interface\\WorldMap\\UI-QuestBlob-Inside"
QA.BORDER_TEXTURE = "Interface\\WorldMap\\UI-QuestBlob-Outside"
QA.FILL_ALPHA, QA.BORDER_ALPHA, QA.BORDER_SCALAR = 128, 192, 1.0

QA.rows = {}                    -- [quest .. ":" .. map] = { x, y } or false: the game's answer, kept until the quest log or the area changes

-- the guide engine's table, through the adapter (Engine/PanoplyGuideEngine.lua PS.P), so no text of ours names it
local function P() local PE = Panoply.PanoplyGuideEngine return PE and PE.P and PE.P() or nil end

-- pcall that returns the results, or nil when it raised
local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if not ok then return nil end
  return a, b, c, d
end
QA.Try = try

-- nil when PanoplyGuide has every part in NEEDS, else the name of the first one missing ("engine.Nav.API.Target")
function QA:Missing()
  local p = P()
  if type(p) ~= "table" then return "the guide engine is not loaded" end
  for _, path in ipairs(NEEDS) do
    local v = p
    for _, k in ipairs(path) do v = type(v) == "table" and v[k] or nil end
    if type(v) ~= "function" then return "engine." .. table.concat(path, ".") end
  end
  return nil
end

-- true when the overlay may run; else false and why (for the probe and the debug line)
function QA:Usable()
  if C.Flavor() ~= "forever" then return false, "not WoW Forever" end
  if not (Panoply.db and Panoply.db.questArea ~= false) then return false, "the setting is off" end
  local PE = Panoply.PanoplyGuideEngine
  if not (PE and PE:Active()) then return false, "the guide engine is not running" end
  local miss = self:Missing()
  if miss then
    if self.saidMissing ~= miss then self.saidMissing = miss Panoply:Debug("quest area off:", miss, "is missing") end
    return false, miss .. " is missing"
  end
  if type(G(self.API_ON_MAP)) ~= "function" then return false, self.API_ON_MAP .. " is missing" end
  if type(G(self.API_ON_QUEST)) ~= "function" then return false, self.API_ON_QUEST .. " is missing" end
  return true
end

function QA:Active() return self.area ~= nil end

-------------------------------------------------------------------------------
-- Which quest the guide is on
-------------------------------------------------------------------------------
-- quest, kind, map, x, y (0..1) of the guide's target, or nil. PanoplyGuide's public Target first; its waypoint only when that call is
-- not there or fails. A spot picked by hand has no quest in Target, so it never gets an area.
function QA:GuideQuest()
  local p = P()
  if type(p) ~= "table" then return nil end
  local api = type(p.Nav) == "table" and p.Nav.API or nil
  local okT, t = false, nil
  if type(api) == "table" and type(api.Target) == "function" then okT, t = pcall(api.Target) end
  local quest, kind, map, x, y
  if okT then
    if type(t) ~= "table" then return nil end
    quest, kind, map, x, y = t.quest, t.kind, t.map, t.x, t.y
  else
    local wp = type(p.Engine) == "table" and try(p.Engine.GetWaypoint) or nil
    if type(wp) ~= "table" then return nil end
    quest, kind = wp.quest, wp.kind
    local PE = Panoply.PanoplyGuideEngine
    if PE and PE.LivePoint then map, x, y = PE.LivePoint(wp) end
  end
  if type(quest) ~= "number" or quest <= 0 then return nil end
  return quest, type(kind) == "string" and kind or nil, type(map) == "number" and map or nil, x, y
end

local function inLog(quest)
  local v = try(G(QA.API_ON_QUEST), quest)
  return R(v) == true
end

local function parentOf(map)
  local info = try(G("C_Map.GetMapInfo"), map)
  info = R(info)
  local parent = type(info) == "table" and R(info.parentMapID) or nil
  return type(parent) == "number" and parent > 0 and parent or nil
end

-- the game's row for this quest on this map: x, y (0..1), or nil. A quest's pick-up row (isQuestStart) is not its area.
function QA:Row(quest, map)
  local key = quest .. ":" .. map
  local kept = self.rows[key]
  if kept ~= nil then if kept then return kept[1], kept[2] end return nil end
  local x, y
  local ok = pcall(function()
    local list = R(G(QA.API_ON_MAP)(map))
    if type(list) ~= "table" then return end
    for _, row in ipairs(list) do
      row = R(row)
      if type(row) == "table" and R(row.questID) == quest and R(row.isQuestStart) ~= true then
        local rx, ry = R(row.x), R(row.y)
        if type(rx) == "number" and type(ry) == "number" and rx > 0 and rx <= 1 and ry > 0 and ry <= 1 then x, y = rx, ry end
        break
      end
    end
  end)
  if not ok then x, y = nil, nil end
  self.rows[key] = (x and { x, y }) or false
  return x, y
end

-- the area for this quest: map, x, y of the game's centre point, on the target's map, the player's map or the target's parent map
function QA:Find(quest, tmap)
  local seen, maps = {}, {}
  local pm = C.GetPlayerPos()
  for _, m in ipairs({ tmap or false, pm or false, (tmap and parentOf(tmap)) or false }) do
    if m and not seen[m] then seen[m] = true maps[#maps + 1] = m end
  end
  for _, m in ipairs(maps) do
    local x, y = self:Row(quest, m)
    if x then return m, x, y end
  end
  return nil
end

-------------------------------------------------------------------------------
-- Keeping the area up to date (events and PanoplyGuide's messages; never every frame)
-------------------------------------------------------------------------------
function QA:Clear()
  local had = self.area ~= nil
  self.area, self.inside = nil, nil
  self:StopTicker()
  self:SyncBlob()
  return had
end

function QA:Refresh(why)
  local ok, reason = self:Usable()
  self.off = not ok and reason or nil
  if not ok then return self:Clear() and false end
  local quest, kind, tmap = self:GuideQuest()
  local E = Panoply.Engine
  local PE = Panoply.PanoplyGuideEngine
  -- a travel step, a profession step or a spot picked by hand in front of the guide's step: PanoplyGuide's own point, as before
  if not quest or not (kind and self.KINDS[kind]) or (E and (E.travel or E.detour)) or (PE and PE.handKey) or not inLog(quest) then
    self:Clear()
    return false
  end
  local m, x, y = self:Find(quest, tmap)
  if not m then self:Clear() return false end
  local a = self.area
  if not (a and a.quest == quest and a.map == m and a.x == x and a.y == y) then
    self.area = { quest = quest, kind = kind, map = m, x = x, y = y }
    self.inside = nil
    self:Poll()
  end
  self:StartTicker()
  self:SyncBlob()
  return true
end

-- several messages in a row: one refresh, a moment later
function QA:Changed(why)
  if why == "QUEST_POI_UPDATE" or why == "QUEST_LOG_UPDATE" or why == "ZONE_CHANGED" or why == "ZONE_CHANGED_NEW_AREA" then self.rows = {} end
  if self.queued then return end
  self.queued = true
  C.After(0, function()
    QA.queued = nil
    QA:Refresh(why)
  end)
end

-- "Is the player inside the game's area for this quest?" true, false, or nil when the game cannot say
function QA:Poll()
  local a = self.area
  if not a then self.inside = nil return nil end
  local f = G(self.API_INSIDE)
  local v = type(f) == "function" and R(try(f, a.quest)) or nil
  if type(v) == "boolean" then self.inside = v else self.inside = nil end
  return self.inside
end

function QA:StartTicker()
  if self.ticker or not self.area then return end
  local nt = G("C_Timer.NewTicker")
  if type(nt) ~= "function" then return end   -- no timers: "inside" stays what the last event-driven check found
  self.ticker = try(nt, self.POLL_SECONDS, function() QA:Tick() end)
  self.tickers = (self.tickers or 0) + (self.ticker and 1 or 0)
end

function QA:StopTicker()
  local t = self.ticker
  self.ticker = nil
  if type(t) == "table" and type(t.Cancel) == "function" then pcall(t.Cancel, t) end
end

function QA:Tick()
  if not self.area then self:StopTicker() return end
  self:Refresh("tick")
  if self.area then self:Poll() end
end

-------------------------------------------------------------------------------
-- The arrow (UI/Arrow.lua asks here, in its WoW Forever branch)
-------------------------------------------------------------------------------
-- st: PanoplyGuide's own arrow state. -> nil (the arrow as before), "here" (in the area), or "aim", yards, angle (0 = straight ahead,
-- counter-clockwise, as PanoplyGuide's angle) to the area's centre.
QA.AIM_STATES = { travel = true, arrived = true, search = true }
function QA:ArrowAim(st)
  local a = self.area
  if not (a and self.AIM_STATES[st]) then return nil end
  local m, px, py = C.GetPlayerPos()
  if not m then return nil end
  if self.inside == true then return "here" end
  local Nav = Panoply.Nav
  local bearing, d = Nav.Bearing(m, px, py, a.map, a.x, a.y)
  if not (bearing and d) then return nil end
  if d <= self.HERE_YARDS and (st == "arrived" or st == "search") then return "here" end
  if d <= self.AIM_YARDS then return "aim", d, Nav.ArrowAngle(bearing, C.Facing()) end
  return nil
end

-------------------------------------------------------------------------------
-- The area on the world map: our own QuestPOIFrame on the map's canvas
-------------------------------------------------------------------------------
-- the frame, made once when there is an area and the map is up; false when this game cannot make one (never asked again)
function QA:BlobFrame()
  if self.blob ~= nil then return self.blob or nil end
  local canvas = C.WorldMapCanvas()
  if not canvas then return nil end
  local ok, f = pcall(CreateFrame, "QuestPOIFrame", nil, canvas)
  if not (ok and type(f) == "table" and type(f.DrawBlob) == "function" and type(f.SetMapID) == "function") then
    self.blob = false
    if ok and type(f) == "table" and f.Hide then pcall(f.Hide, f) end
    return nil
  end
  self.blobsMade = (self.blobsMade or 0) + 1
  pcall(f.SetAllPoints, f, canvas)
  if f.EnableMouse then pcall(f.EnableMouse, f, false) end   -- the map's own clicks and tooltips go through
  if f.SetFillTexture then pcall(f.SetFillTexture, f, self.FILL_TEXTURE) end
  if f.SetBorderTexture then pcall(f.SetBorderTexture, f, self.BORDER_TEXTURE) end
  if f.SetFillAlpha then pcall(f.SetFillAlpha, f, self.FILL_ALPHA) end
  if f.SetBorderAlpha then pcall(f.SetBorderAlpha, f, self.BORDER_ALPHA) end
  if f.SetBorderScalar then pcall(f.SetBorderScalar, f, self.BORDER_SCALAR) end
  if f.EnableMerging then pcall(f.EnableMerging, f, false) end
  pcall(f.Hide, f)
  self.blob = f
  return f
end

-- under the trail and our pins, above the map's art (the level Panoply's map icons use)
local function blobLevel()
  local M = Panoply.Map
  if M and M.IconLevel then
    local ok, v = pcall(M.IconLevel, M)
    if ok and type(v) == "number" then return math.max(1, v - 1) end
  end
  return math.max(1, C.WorldMapLevel("trail") - 4)
end

function QA:SyncBlob()
  local a = self.area
  local wm = C.WorldMap()
  local shown = wm and wm.IsShown and try(wm.IsShown, wm) and true or false
  local map = (a and shown) and C.WorldMapID() or nil
  local f = self.blob or nil
  if not (a and map) then
    if f and self.blobQuest then
      pcall(f.DrawBlob, f, self.blobQuest, false)
      if f.DrawNone then pcall(f.DrawNone, f) end
    end
    if f then pcall(f.Hide, f) end
    self.blobQuest, self.blobMap = nil, nil
    return false
  end
  f = self:BlobFrame()
  if not f then return false end
  if map ~= self.blobMap or a.quest ~= self.blobQuest then
    if self.blobQuest then pcall(f.DrawBlob, f, self.blobQuest, false) end
    if f.DrawNone then pcall(f.DrawNone, f) end
    local ok = pcall(f.SetMapID, f, map) and pcall(f.DrawBlob, f, a.quest, true)
    if not ok then pcall(f.Hide, f) self.blobQuest, self.blobMap = nil, nil return false end
    self.blobQuest, self.blobMap = a.quest, map
  end
  local lvl = blobLevel()
  if f.SetFrameLevel and not (f.GetFrameLevel and f:GetFrameLevel() == lvl) then pcall(f.SetFrameLevel, f, lvl) end
  pcall(f.Show, f)
  return true
end

-------------------------------------------------------------------------------
-- Events and messages
-------------------------------------------------------------------------------
for _, ev in ipairs({ "QUEST_POI_UPDATE", "QUEST_LOG_UPDATE", "SUPER_TRACKING_CHANGED", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA" }) do
  Panoply:On(ev, function() QA:Changed(ev) end)
end
Panoply:On("PLAYER_LOGIN", function() QA:Changed("login") end)
-- Panoply's own step messages (PanoplyGuide's WAYPOINT_CHANGED and step messages come through the adapter, PS:Changed)
for _, msg in ipairs({ "STEP_CHANGED", "STEPS_CHANGED", "STEP_UPDATED" }) do
  Panoply:Listen(msg, function() QA:Changed(msg) end)
end

Panoply.optionHooks = Panoply.optionHooks or {}
Panoply.optionHooks.questArea = function() QA:Refresh("setting") end
