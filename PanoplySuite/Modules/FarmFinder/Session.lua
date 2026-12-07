-- Farm Finder: the live farm tracker (rebuilt as the centre of farming). The farm panel (the frame of the old farm
-- bar) counts, for one farm session:
--   the goal           "4 of 20 Iron Ore", bags, and the bank too when the goal says so (FF.Have); a session may have no goal item
--   time               the session's ACTIVE time: paused time, AFK time and idle time are not in it
--   loot               every item actually looted (Log.lua counts only cleared slots), valued by the one price rule (Value.lua): vendor
--                      value, auction value after the cut, coin, and a vendor-only floor total; an item can be taken out (an outlier)
--   gold an hour       the haul over the active time, shown only after SETTLE_SECONDS of active time and SETTLE_LOOTS loots
--                      ("settling" before that: one early drop never shows as a huge rate)
--   time left          the goal's items looted over the active time, after the same settling
--   kills, nodes       corpses (one a corpse) and nodes gathered (Log.lua)
--   dungeon entries    the rolling hour and the limit (FF.HOURLY_CAP, data), with "next entry in N min" from the real entry times
-- Pause, the active time, the saved session (PanoplySuiteCharDB.farmSession) and the /reload carry-on: Engine/Session.lua Session.Farm.
-- Loot taken during a pause by hand is not counted. The bar's frames are made once and only their text changes (no frames piling up).
-- Saved data of this file, a NEW key: PanoplySuite.farmBar = { point, x, y }   where the player dragged the bar (account-wide)
-- The session's state (start, stop, pause, the active time, the tick, the numbers, the /reload carry-on) is the one
-- session recorder's, Engine/Session.lua Session.Farm; FF.Session is that same table. This file adds only the farm bar's display and the
-- counting hooks (Loot, Coin, Kill, Node, Entered, Skip) that Log.lua calls.
local ADDON, Panoply = ...
local C = Panoply.Compat
local Skin = Panoply.Skin
local FF = Panoply.FarmFinder
local S = Panoply.Session.Farm
FF.Session = S

S.W = 360
S.LIST_MAX = 8             -- loot rows the breakdown shows

S.WORDS = {
  title = "Farming", settling = "Gold an hour: shows at 5 min (and 5 loots)",
  paused = { manual = "Paused. Press Resume to go on.", afk = "Paused while you are away.", idle = "Paused: nothing happened for a few minutes." },
  stopped = "Session stopped.", listed = "Auction values are listed prices, not sales, after the auction house's cut.",
}

-------------------------------------------------------------------------------
-- What "Collected this session" counts (0.9.9.9, the Redridge leather bug: a farm picked for Medium Leather on a level 16-20 beast
-- loop counted none of the Light Leather those beasts gave, so the card stayed at 0 while the bags filled).
--   a leather farm   (a skinning loop, or the item is a leather or hide) counts EVERY leather and hide looted: the Skinning bands'
--                    leathers in our data, the hides below, the Forever bonus finds of skinning, and any item the game itself files
--                    as Trade Goods > Leather (C_Item class 7, subclass 6) - unless the player chose to count only the picked item
--                    (st.exact = true, PanoplySuiteCharDB.farmSession.exact, a NEW key: absent = the whole family)
--   any other farm   counts the picked item (and, for an item known by name only, every item of that name), as before
-- The card says which it counts (S.CountWords). st.own (NEW key): how many of the picked item itself were looted this session.
-------------------------------------------------------------------------------
S.HIDES = { [783] = "Light Hide", [4232] = "Medium Hide", [4235] = "Heavy Hide", [8169] = "Thick Hide", [8171] = "Rugged Hide",
  [2934] = "Ruined Leather Scraps" }
S.LEATHER_CLASS, S.LEATHER_SUBCLASS = 7, 6
S.COUNT_WORDS = { family = "Counts all leather and hides.", only = "Counts only %s.", item = "Counts %s." }
local leatherSet
-- (the set is kept only once the profession data's Skinning bands are in it; without them it is worked out again next
-- time, and S.ResetLeather, called when the item table is rebuilt (Items.lua FI.Reset), forgets it)
function S.LeatherSet()
  if leatherSet then return leatherSet end
  local set = {}
  for id in pairs(S.HIDES) do set[id] = true end
  local PD = Panoply.ProfData
  local bands = PD and PD.Skinning and PD.Skinning.nodes
  for _, b in ipairs(bands or {}) do
    for _, id in ipairs(b.oreIds or {}) do if tonumber(id) then set[tonumber(id)] = true end end
  end
  local FV = FF.ItemsForever
  for _, m in ipairs(FV and FV.SCARCE or {}) do if m.prof == "Skinning" and tonumber(m.key) then set[tonumber(m.key)] = true end end
  if type(bands) == "table" and #bands > 0 then leatherSet = set end
  return set
end
function S.ResetLeather() leatherSet = nil end

-- A session saved by 0.9.9.8.1 (no st.rule) counted "Collected" for the picked item only. Resumed now, its count is worked out again
-- from what it looted (st.items holds every item of the session), so the card never adds the new rule's counts on top of the old
-- number. NEW key: st.rule = S.RULE once a session counts by this rule.
S.RULE = 2
function S.Migrate(st)
  if type(st) ~= "table" or st.rule == S.RULE then return false end
  st.rule = S.RULE
  if not S.LeatherFarm(st) then return false end
  local got = 0
  for id, n in pairs(st.items or {}) do if S.Counts(st, id) then got = got + (tonumber(n) or 0) end end
  st.got = got
  if st.item and st.own == nil then st.own = tonumber((st.items or {})[st.item]) or 0 end
  if S.st == st then S.got = got end
  return true
end
function S.IsLeather(item)
  item = tonumber(item)
  if not item then return false end
  if S.LeatherSet()[item] then return true end
  local ii = C.ItemInfo(item)
  return ii ~= nil and tonumber(ii.classID) == S.LEATHER_CLASS and tonumber(ii.subclassID) == S.LEATHER_SUBCLASS
end
-- is this session a leather farm (whatever the player picked on a skinning loop, or a leather or hide)
function S.LeatherFarm(st)
  if type(st) ~= "table" then return false end
  if type(st.key) == "string" and st.key:find("^skin:") then return true end
  return st.item ~= nil and S.IsLeather(st.item)
end
-- does one looted item count towards "Collected this session"
function S.Counts(st, item)
  if type(st) ~= "table" then return false end
  if st.item and item == st.item then return true end
  return not st.exact and S.LeatherFarm(st) and S.IsLeather(item)
end
-- what the card says it counts: "Counts all leather and hides." / "Counts only Medium Leather." / "Counts Wool Cloth."
function S.CountWords(st)
  if type(st) ~= "table" or not st.item then return nil end
  local name = FF.ItemName(st.item)
  if S.LeatherFarm(st) then return st.exact and S.COUNT_WORDS.only:format(name) or S.COUNT_WORDS.family end
  return S.COUNT_WORDS.item:format(name)
end
-- the player's switch: count only the picked item (true) or the whole family (false); "Collected" is counted again from what the
-- session looted, so nothing is lost either way
function S:SetExact(on)
  local st = self.on and self.st
  if not st then return false end
  st.exact = on and true or nil
  local got = 0
  for id, n in pairs(st.items or {}) do if S.Counts(st, id) then got = got + (tonumber(n) or 0) end end
  st.got, self.got = got, got
  S.NoteReached(st)
  self:Changed(true)
  return true
end

-- A typed target is reached by each counting rule at its own time: "all" (the whole family) and "only" (the picked item), kept as
-- st.reached = { all = active seconds | false, only = ... } (a NEW key of PanoplySuiteCharDB.farmSession; false: reached before this
-- was kept, time not known). st.reachedAt is the time of the rule the switch shows, or nil: never a time left from the other rule.
local function gotBy(st, exact)
  local was = st.exact
  st.exact = exact or nil
  local n = 0
  for id, c in pairs(st.items or {}) do if S.Counts(st, id) then n = n + (tonumber(c) or 0) end end
  st.exact = was
  return n
end
function S.NoteReached(st)
  if type(st) ~= "table" or (tonumber(st.count) or 0) <= 0 then return end
  local cur = st.exact and "only" or "all"
  local other = cur == "all" and "only" or "all"
  local leather = S.LeatherFarm(st)
  if type(st.reached) ~= "table" then
    -- a session from before: the time it has is the shown rule's; the other rule's, if already reached, is not known
    st.reached = { [cur] = st.reachedAt or nil }
    if leather and st.reached[cur] and gotBy(st, other == "only") >= st.count then st.reached[other] = false end
  end
  local now = math.floor(st.active or 0)
  if st.reached[cur] == nil and (st.got or 0) >= st.count then st.reached[cur] = now end
  if leather and st.reached[other] == nil and gotBy(st, other == "only") >= st.count then st.reached[other] = now end
  st.reachedAt = st.reached[cur] or nil
end

-- Looting always wakes a paused farm and is never lost: an automatic pause (idle, away) ends as before, and a pause by hand or a
-- loot taken while the game still says you are away is woken too (it was dropped before: Engine/Session.lua FR:Activity said no).
function S:Wake()
  if self:Activity() then return true end
  local st = self.st
  if st and st.paused then self:Resume() end
  return self:Activity()
end

function S:Loot(item, qty)
  if not self.on then return end
  self:Wake()
  local st = self.st
  if not st then return end
  S.Migrate(st)
  st.items = st.items or {}
  st.items[item] = (st.items[item] or 0) + qty
  st.loots = (st.loots or 0) + 1
  -- A target known by name only (a WoW Forever writ or scarce material) takes its real ID from the first one looted
  -- (every item of that name counts: there may be more than one writ item of the same name)
  local named = FF.Items and FF.Items.Learn and FF.Items.Learn(item)
  if not st.item and named then st.item, self.item = item, item end
  if item == st.item then st.own = (st.own or 0) + qty end
  if named or S.Counts(st, item) then st.got = (st.got or 0) + qty end
  self.got = st.got
  -- A typed target is a note, never a stop: the active time it was reached at is kept ("Target 20: reached at 38:40")
  S.NoteReached(st)
  self:Changed()
end

-- what this session looted, the farm's own item first, then the most looted: { { item, n, own } } (at most `max`, and how many more)
function S.LootList(st, max)
  st = st or (S.on and S.st) or S.last
  local out = {}
  if type(st) ~= "table" then return out, 0 end
  for id, n in pairs(st.items or {}) do
    n = tonumber(n) or 0
    if n > 0 then out[#out + 1] = { item = id, n = n, own = id == st.item, counted = S.Counts(st, id) } end
  end
  table.sort(out, function(a, b)
    if a.own ~= b.own then return a.own end
    if a.counted ~= b.counted then return a.counted end
    if a.n ~= b.n then return a.n > b.n end
    return a.item < b.item
  end)
  local more = 0
  if max and #out > max then more = #out - max for i = #out, max + 1, -1 do out[i] = nil end end
  return out, more
end

function S:Coin(c)
  if not self.on then return end
  self:Wake()
  if not self.st then return end
  local st = self.st
  st.coin, st.loots = (st.coin or 0) + c, (st.loots or 0) + 1
  self.coin = st.coin
  self:Changed()
end
function S:Kill()
  if not (self.on and self:Activity()) then return end
  self.st.kills = (self.st.kills or 0) + 1
  self.kills = self.st.kills
  self:Changed()
end
function S:Node()
  if not (self.on and self:Activity()) then return end
  self.st.nodes = (self.st.nodes or 0) + 1
  self.nodes = self.st.nodes
  self:Changed()
end
function S:Entered()
  if not self.on then return end
  self.st.entries = (self.st.entries or 0) + 1
  self:Changed()
end

-- take an item out of the totals (a lucky outlier), or put it back
function S:Skip(item, out)
  local st = self.st or self.last
  if not st then return end
  st.skip = st.skip or {}
  st.skip[item] = out ~= false and true or nil
  self:Changed(true)
end

-- A change to the session lays the panel out at most once a frame: the first change of a frame asks for one layout at the next frame
-- (C.After 0), and every other change of that frame (an area loot of ten items) rides on it. A click (the counting switch, Take out)
-- passes now = true: laid out at once, and the layout waiting for the next frame is dropped.
function S:Changed(now)
  if now then
    self.dirty = nil
    return self:Flush()
  end
  if self.dirty then return end
  self.dirty = true
  C.After(0, function() if S.dirty then S.dirty = nil S:Flush() end end)
end
function S:Flush()
  self:Refresh()
  Panoply:Fire("FARM_SESSION_TICK")
  local UI = Panoply.UI
  if UI and UI.mode == "farm" and UI.frame and UI.frame:IsShown() then UI:Refresh() end   -- the guide window's four numbers
end

-- every second of farming (the recorder's tick): the farm guide's stop and laps (Planner.lua PL.Track), then the guide window's numbers
function S:OnTick()
  if self.st then S.Migrate(self.st) end
  if FF.Planner and FF.Planner.Track then FF.Planner.Track() end
  if FF.PathRecord and self.st then FF.PathRecord.Tick(self.st) end   -- the walked path, only with the player's opt-in (PathRecord.lua)
  local UI = Panoply.UI
  if UI and UI.mode == "farm" and UI.frame and UI.frame:IsShown() then UI:Refresh() end
end

local function clock(sec)
  sec = math.floor(sec or 0)
  local h, m = math.floor(sec / 3600), math.floor(sec % 3600 / 60)
  if h > 0 then return ("%d h %d min"):format(h, m) end
  return ("%d min"):format(m)
end
S.Clock = clock

-- the bar's lines, in words: the head line, the rate line, then the detail lines -> lines, numbers
function S:Lines(st)
  local n = self:Numbers(st)
  if not n then return nil end
  local out = {}
  if n.item then
    out[#out + 1] = ("%d of %d %s%s"):format(math.min(n.have, n.goal), n.goal, n.name, n.bank and " (bags and bank)" or "")
  else
    out[#out + 1] = S.WORDS.title
  end
  local rate
  if n.paused then rate = S.WORDS.paused[n.paused] or S.WORDS.paused.manual
  elseif n.settling then rate = S.WORDS.settling
  else rate = ("Gold an hour: %s (vendor floor %s)"):format(FF.Money(n.perHour), FF.Money(n.floorPerHour)) end
  out[#out + 1] = ("%s active. %s"):format(clock(n.elapsed), rate)
  if n.item then
    if n.left == 0 then out[#out + 1] = "Goal reached."
    elseif n.secondsLeft then out[#out + 1] = ("Time left at your pace: %s"):format(FF.Minutes(n.secondsLeft))
    else out[#out + 1] = "Time left: after the session has settled" end
  end
  out[#out + 1] = ("Kills: %d   Nodes: %d   Loots: %d"):format(n.kills, n.nodes, n.loots)
  if n.entries then
    local e = ("Dungeon entries this hour: %d of %d"):format(n.entries, n.cap or 0)
    if n.wait then e = e .. (". Next entry in %d min"):format(math.ceil(n.wait / 60)) end
    out[#out + 1] = e
  end
  return out, n
end

-- the loot breakdown: totals, then the items (each with its channel), most valuable first
function S:LootLines(st)
  local n = self:Numbers(st)
  if not n then return nil end
  local out = {
    ("Vendor value: %s"):format(FF.Money(n.vendor)),
    ("Auction value after the cut: %s%s"):format(FF.Money(n.auction), n.haul.old and " (some prices are old)" or ""),
    ("Coin: %s"):format(FF.Money(n.coin)),
    ("Total: %s"):format(FF.Money(n.total)),
    ("Vendor-only floor: %s"):format(FF.Money(n.floor)),
  }
  local rows = {}
  for i, r in ipairs(n.haul.list) do
    if i > S.LIST_MAX then break end
    rows[#rows + 1] = { item = r.item, text = ("%d x %s: %s (%s)"):format(r.qty, FF.ItemName(r.item), FF.Money(r.value),
      r.channel == "auction" and "auction" or (r.channel == "vendor" and "vendor" or "no price")) }
  end
  local stt = st or self.st or self.last
  for id in pairs(stt and stt.skip or {}) do
    rows[#rows + 1] = { item = id, skipped = true, text = ("%d x %s: taken out"):format((stt.items or {})[id] or 0, FF.ItemName(id)) }
  end
  return out, rows, n
end

-------------------------------------------------------------------------------
-- The bar (made once; a refresh only sets text and places)
-------------------------------------------------------------------------------
local function savePos(f)
  local db = Panoply.db
  if not (db and f.GetPoint) then return end
  local point, _, _, x, y = f:GetPoint(1)
  if point then db.farmBar = { point = point, x = math.floor((x or 0) + 0.5), y = math.floor((y or 0) + 0.5) } end
end

-- The farm PANEL: farming is separate from the guide, so the panel is THE
-- farm window, shown the whole time a farm runs, guide window open or not (the frame is the old farm bar's, PanoplySuiteFarmBar):
--   [icon] Farming                                      Stop farming
--          MEDIUM LEATHER
--   Wetlands loop · On the loop · 1758 yd to stop 4.                      (the loop line; "stop N of M" never)
--   Skin beasts level 21-25 here: ...                                     (what to do at the stops, Planner.lua PL.StopWords)
--   First lap · the loop is 4,370 yd round, 6 stops.                      (Planner.lua PL.LapWords)
--   [ Counts all leather and hides        (Only Medium Leather) ]         (a leather farm: the switch; counting ALL is the default)
--   [ 18 Collected this session ] [ 11 Medium Leather in bags ]
--   [ 9:40 Time farming         ] [ 111 an hour Pace          ]           (the measured pace in the done green; "shows at 5 min" grey)
--   THIS SESSION: icon + quality-coloured name (+ "your farm") + count, each icon with the game's own tooltip on hover
--   Hover an icon: the game's own tooltip. Right-click the panel: values and Take out.
--   The guide is off. Stop farming closes this panel; nothing else opens.  (or, guide on: the guide stays at its step)
-- FOLDED when the whole panel does not fit on the screen below its top (a 1024x668 screen with the guide window and the quest tracker
-- open: the panel sits under the tracker): the name, Stop farming, "18 collected · 11 in bags · 9:40 · 111 an hour", the loop line and
-- "Show more (the loot, what to do, what it counts)". Show more unfolds it (it stays on the screen: clamped), Show less folds it again.
-- Stop farming: Planner.lua PL:StopFarming (the guide is never touched). Right-click: the loot breakdown (values and Take out).
S.BAR_W = 400
S.BAR_WORDS = { name = "Farming %s", line = "%s this session · %s in bags · %s · %s", paceWait = "Pace: %s", paused = "paused",
  route = "%s", loop = "%s · %s", noLoop = "Farm this still counts what you collect.",
  stop = "Stop farming", tip = "Right-click: the loot breakdown. Drag to move.", farming = "Farming",
  -- the panel
  kicker = "Farming", short = "%s collected · %s in bags · %s · %s", shortGold = "%s · %s · %s",
  showMore = "Show more", showMoreWhat = "(the loot, what to do, what it counts)", showLess = "Show less",
  inBags = "%s in bags", coinLoot = "Coin and loot", lootHead = "This session", own = "your farm", noLoot = "Nothing looted yet.",
  hover = "Hover an icon: the game's own tooltip. Right-click the panel: values and Take out.",
  guideOff = "The guide is off. Stop farming closes this panel; nothing else opens.",
  guideOn = "The guide stays at its step. Stop farming gives the arrow back to it.",
  countsAll = "Counts all leather and hides", countsOnly = "Counts only %s", onlyBtn = "Only %s", allBtn = "All leather and hides",
  switchTip = "What Collected counts",
  switchBody = "Count every leather and hide your skinning gives, or only the item you picked. Nothing is lost either way: the count is worked out again from what you looted.",
}

local function panelInk(f, size, color)
  local fs = Skin.Ink(f, size, color)
  if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
  if fs.SetWordWrap then fs:SetWordWrap(true) end
  return fs
end

function S:Create()
  if self.frame then return self.frame end
  local f = CreateFrame("Frame", "PanoplySuiteFarmBar", UIParent, _G.BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(S.BAR_W, 76)
  f:SetFrameStrata("MEDIUM")
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function() f:StartMoving() end)
  f:SetScript("OnDragStop", function() f:StopMovingOrSizing() savePos(f) f.panoplyMoved = true end)
  f:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then S.showLoot = not S.showLoot S:Refresh() end end)
  Skin.Panel(f)
  Skin.Tooltip(f, S.BAR_WORDS.farming, S.BAR_WORDS.tip)
  f.lines, f.loot, f.rows, f.drop = {}, {}, {}, {}
  -- everything the panel shows lies in its own scroll area (f.body): on a small screen, unfolded by Show more, the panel keeps its place
  -- and its size and its content scrolls (it never covers the quest tracker, the guide window or the arrow)
  f.scroll = Skin.ScrollArea(f)
  f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  f.body = f.scroll.content
  f.body.panoplyGapOK = true
  -- (no pause control: the wording has Stop farming only. Away and idle time still pause on their own.)
  f.stop = Skin.Button(f.body, S.BAR_WORDS.stop, 110, 24, function()
    local PL = FF.Planner
    if PL and PL.StopFarming then PL:StopFarming() else S:Stop() end
  end, S.BAR_WORDS.stop, "Farming stops and is kept under Recent farm sessions on the Farm page. Your guide stays where it was.")
  -- the farm's item: its icon (the game's own tooltip on hover), "Farming", the name
  local ic = CreateFrame("Button", nil, f.body)
  ic:SetSize(S.HEAD_ICON, S.HEAD_ICON)
  ic.icon = ic:CreateTexture(nil, "ARTWORK")
  ic.icon:SetAllPoints(ic)
  ic:SetScript("OnEnter", function(self) if self.farmItem then Panoply.Icons:ShowItemTip(self, self.farmItem, { name = FF.ItemName(self.farmItem) }) end end)
  ic:SetScript("OnLeave", function() Panoply.Icons:HideTip() end)
  f.icon = ic
  f.kicker = panelInk(f.body, 10, Skin.colors.inkSoft)
  f.kicker:SetText(S.BAR_WORDS.kicker)
  -- the lines: 1 the name, 2 the folded numbers line, 3 the loop line, 4 what to do, 5 the lap line, 6 the straight-line note
  f.lines[1] = Skin.Heading(f.body, 15)
  if f.lines[1].SetJustifyH then f.lines[1]:SetJustifyH("LEFT") end
  if f.lines[1].SetWordWrap then f.lines[1]:SetWordWrap(true) end
  f.lines[2] = panelInk(f.body, 11, Skin.colors.ink)
  f.lines[3] = panelInk(f.body, 10, Skin.colors.ink)
  f.lines[4] = panelInk(f.body, 10, Skin.colors.inkSoft)
  f.lines[5] = panelInk(f.body, 10, Skin.colors.inkSoft)
  f.lines[6] = panelInk(f.body, 10, Skin.colors.warn)
  for i = 2, 6 do f.lines[i]:Hide() end
  -- the counting switch (a leather farm): a box with what it counts and the button for the other way
  local sw = CreateFrame("Frame", nil, f.body)
  sw.panoplyBox = true
  sw.bg, sw.rim = Skin.Box(sw, "S", { fill = Skin.colors.card, fillA = 1, line = Skin.colors.slotLine })
  f.switch = sw
  f.countLine = panelInk(sw, 10, Skin.colors.ink)
  f.exact = Skin.Button(sw, S.BAR_WORDS.allBtn, 120, 24, function()
    local st = S.on and S.st
    if st then S:SetExact(not st.exact) end
  end, S.BAR_WORDS.switchTip, S.BAR_WORDS.switchBody)
  -- the four numbers, each a tile: the number over its name
  f.tiles = {}
  for i = 1, 4 do
    local t = CreateFrame("Frame", nil, f.body)
    t.panoplyBox = true
    t.bg = Skin.Box(t, "S", { fill = Skin.colors.bgHigh, fillA = 1, line = false })
    t.value = panelInk(t, 14, Skin.colors.ink)
    t.label = panelInk(t, 9, Skin.colors.inkSoft)
    f.tiles[i] = t
  end
  f.target = panelInk(f.body, 10, Skin.colors.inkSoft)
  -- THIS SESSION: the heading and its line
  f.lootHead = Skin.Label(f.body, 10, Skin.colors.gold)
  f.lootRule = f.body:CreateTexture(nil, "ARTWORK")
  Skin.Solid(f.lootRule, Skin.colors.hairline, 1)
  f.noLoot = panelInk(f.body, 10, Skin.colors.inkSoft)
  f.hoverNote = panelInk(f.body, 9, Skin.colors.inkSoft)
  f.guideLine = panelInk(f.body, 10, Skin.colors.done)
  -- Show more / Show less (folded on a small screen)
  local m = CreateFrame("Button", nil, f.body)
  m.label = panelInk(m, 10, Skin.colors.accent)
  m.label:SetPoint("TOPLEFT", m, "TOPLEFT", 0, 0)
  m:SetScript("OnClick", function() S:SetFolded(not S.isFolded) end)
  f.moreLink = m
  f:Hide()
  self.frame = f
  return f
end

-- where the bar goes: where the player dragged it; else beside the guide window when that is open (to its left, clear of it, top edges
-- level); else the guide window's own place (its top right corner: a hidden frame keeps its place); else the top right of the screen
S.BESIDE_GAP = 12
function S:Place()
  local f = self.frame
  if not f then return end
  local UI = Panoply.UI
  local g = UI and UI.frame
  f:ClearAllPoints()
  local pos = Panoply.db and Panoply.db.farmBar
  if type(pos) == "table" and pos.point then
    f:SetPoint(pos.point, UIParent, pos.point, tonumber(pos.x) or 0, tonumber(pos.y) or 0)
  elseif g and g:IsShown() then
    -- beside the guide window, and below the arrow when the arrow stands there (top centre of the screen by default)
    local dy = 0
    local A = Panoply.Arrow and Panoply.Arrow.frame
    local gt = g.GetTop and g:GetTop()
    local ab = A and A:IsShown() and A.GetBottom and A:GetBottom()
    local gl, ar = g.GetLeft and g:GetLeft(), A and A.GetRight and A:GetRight()
    if gt and ab and gl and ar and ar > gl - S.BAR_W - S.BESIDE_GAP and ab < gt then dy = -(gt - ab) - S.BESIDE_GAP end
    local room = self:BesideRoom()
    local qt = Panoply.QuestTracker and Panoply.QuestTracker.frame
    if room and room < S.BAR_MIN_W and qt and qt:IsShown() then
      -- a small screen: no room between the quest tracker and the guide window, so the bar goes under the tracker
      f:SetPoint("TOPLEFT", qt, "BOTTOMLEFT", 0, -S.BESIDE_GAP)
    else
      f:SetPoint("TOPRIGHT", g, "TOPLEFT", -S.BESIDE_GAP, dy)
    end
  elseif g then
    f:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, 0)
  else
    f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -90, -120)
  end
end

-- the width free beside the open guide window, left of it and right of the quest tracker (when the tracker stands at that height), or
-- nil when the bar is not beside the guide window
S.BAR_MIN_W = 240
function S:BesideRoom()
  local pos = Panoply.db and Panoply.db.farmBar
  if type(pos) == "table" and pos.point then return nil end
  local g = Panoply.UI and Panoply.UI.frame
  if not (g and g:IsShown() and g.GetLeft) then return nil end
  local gl = g:GetLeft()
  if not gl then return nil end
  local left = 0
  local qt = Panoply.QuestTracker and Panoply.QuestTracker.frame
  if qt and qt:IsShown() and qt.GetRight and qt:GetRight() then left = qt:GetRight() end
  return math.floor(gl - S.BESIDE_GAP - left - S.BESIDE_GAP)
end

-- is the guide window open (the bar then sits beside it; it no longer hides for it)
function S:GuideShown()
  local UI = Panoply.UI
  return UI and UI.frame and UI.frame:IsShown() and true or false
end
function S:Show()
  local f = self:Create()
  if not self.on then f:Hide() return end
  self:Place()
  f:Show()
  self:Refresh()
end

-- The "Farming stopped" summary, a small card beside the guide window (left of it, clear of it), for
-- STOPPED_SECONDS or until clicked: "Farming stopped" / "Medium Leather: 21 this session" / "27 in bags · 41:10 · 31 an hour. Saved under ..."
S.STOPPED_W, S.STOPPED_SECONDS, S.STOPPED_GAP = 360, 12, 12
function S:ShowStopped(head, title, body)
  local f = self.stoppedFrame
  if not f then
    f = CreateFrame("Frame", "PanoplySuiteFarmStopped", UIParent)
    f:SetFrameStrata("HIGH")
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    f:EnableMouse(true)
    f:SetScript("OnMouseUp", function() f:Hide() end)
    Skin.Panel(f, 1, nil, "M")
    Skin.Tooltip(f, head, "Click to dismiss.")
    f.head = Skin.Ink(f, 10, Skin.colors.inkSoft)
    f.title = Skin.Ink(f, 13, Skin.colors.heading)
    f.body = Skin.Ink(f, 11, Skin.colors.ink)
    for _, fs in ipairs({ f.head, f.title, f.body }) do if fs.SetJustifyH then fs:SetJustifyH("LEFT") end end
    self.stoppedFrame = f
  end
  local W, pad = S.STOPPED_W, 14
  local inner = W - 2 * pad
  local y = 12
  for _, p in ipairs({ { f.head, head }, { f.title, title }, { f.body, body } }) do
    p[1]:SetText(p[2] or "") p[1]:SetWidth(inner)
    p[1]:ClearAllPoints() p[1]:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
    y = y + Skin.TextHeight(p[1], inner) + 3
  end
  f:SetSize(W, y + 10)
  f:ClearAllPoints()
  local g = Panoply.UI and Panoply.UI.frame
  local left, top = g and g:IsShown() and g.GetLeft and g:GetLeft(), g and g.GetTop and g:GetTop()
  -- (under the quest tracker when it is shown, clear of it: placed by the guide window's top it lay on the tracker)
  local qt = Panoply.QuestTracker and Panoply.QuestTracker.frame
  if qt and qt:IsShown() then f:SetPoint("TOPRIGHT", qt, "BOTTOMRIGHT", 0, -S.STOPPED_GAP)
  elseif left and top then f:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", left - 16, top - 220)
  else f:SetPoint("TOP", UIParent, "TOP", 0, -160) end
  f:Show()
  local token = {}
  self.stoppedToken = token
  C.After(S.STOPPED_SECONDS, function() if S.stoppedToken == token and f:IsShown() then f:Hide() end end)
  return f
end

local function line(f, list, i, size, color)
  local fs = list[i]
  if not fs then fs = Skin.Ink(f, size, color) list[i] = fs end
  return fs
end

-- an active time as the bar shows it: "24:10", "1:02:05"
local function stopwatch(sec)
  sec = math.max(0, math.floor(sec or 0))
  local h, m, s = math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60
  if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
  return ("%d:%02d"):format(m, s)
end
S.Stopwatch = stopwatch

-- The kept farm sessions, newest first, as the Farm page lists them under Recent farm sessions:
-- "Medium Leather: 21 this session · 41:10 · 31 an hour · today" (an item-less session counts its coin and loot instead)
function S.RecentLines(n)
  local H, FI = FF.History, FF.Items
  local list = H and H.List() or {}
  local out = {}
  for i = #list, 1, -1 do
    local s = list[i]
    if #out >= (n or 5) then break end
    if type(s) == "table" and tonumber(s.seconds) and s.seconds > 0 then
      local when = FI and FI.When and FI.When(s.t) or ""
      if s.item then
        local pace = math.floor((tonumber(s.got) or 0) / (s.seconds / 3600))
        out[#out + 1] = ("%s: %d this session · %s · %d an hour%s"):format(FF.ItemName(s.item), tonumber(s.got) or 0, stopwatch(s.seconds), pace,
          when ~= "" and (" · " .. when) or "")
      else
        local total = (tonumber(s.value) or 0) + (tonumber(s.coin) or 0)
        out[#out + 1] = ("Farming: %s · %s · %s an hour%s"):format(FF.Money(total) or "0", stopwatch(s.seconds),
          FF.Money(math.floor(total / (s.seconds / 3600))) or "0", when ~= "" and (" · " .. when) or "")
      end
    end
  end
  return out
end

-- the bar's words, the guide window's own (Planner.lua PL.Numbers and PL.Card): { name, numbers, route, got, bags, time, pace, paceGood,
-- stop, stops, item } (the tests read these)
function S:BarWords(st)
  st = st or (self.on and self.st) or self.last
  if not st then return nil end
  local n = self:Numbers(st)
  local FI, PL = FF.Items, FF.Planner
  local R = FI and FI.BarRoute and FI.BarRoute()
  local nums = PL and PL.Numbers(st) or { got = st.got or 0, bags = 0, time = stopwatch(n.elapsed), pace = "" }
  local w = { item = st.item, got = nums.got, bags = nums.bags, time = nums.time, paceGood = nums.paceGood }
  w.name = S.BAR_WORDS.name:format(n.name or (R and R.name) or S.WORDS.title)
  if n.paused then w.pace = S.BAR_WORDS.paused
  elseif nums.paceGood then w.pace = nums.pace
  else w.pace = S.BAR_WORDS.paceWait:format(nums.pace) end
  if not st.item and not (R and R.name) then
    -- farming with no item (Raw gold): the coin and loot instead of the item's counts
    w.numbers = ("%s · %s · %s"):format(FF.Money(n.total or 0) or "0", nums.time, nums.paceGood and ((FF.Money(n.perHour or 0) or "?") .. " an hour") or w.pace)
  else
    w.numbers = S.BAR_WORDS.line:format(nums.got, nums.bags, nums.time, w.pace)
  end
  -- Where you are against the loop ("On the loop · 140 yd to stop 4."), never "stop N of M"
  local status = PL and PL.Status and PL.Status()
  if R and R.label and R.points and status then
    w.stop, w.stops, w.on = status.stop, status.stops, status.on
    -- (the arrow on the screen says the yards: the bar does not say them twice)
    local A = Panoply.Arrow
    local arrowShown = A and A.frame and A.frame:IsShown() and A.last and A.last.target and true or false
    w.loop = S.BAR_WORDS.loop:format(R.label, PL.WhereWords(status, R.label, arrowShown))
    w.route = S.BAR_WORDS.route:format(w.loop)
  elseif R and R.label and R.points then
    w.stops = #R.points
    w.loop = R.label
    w.route = S.BAR_WORDS.route:format(w.loop)
  else
    w.route = S.BAR_WORDS.noLoop
  end
  w.what = st.what
  return w, n
end

-- THIS SESSION: what the session looted so far, the farm's own item on top: icon + quality-coloured name (+ "your farm") + count, at most
-- S.BAR_LOOT rows ("and 2 more (right-click)"). Each icon shows the game's own tooltip. -> the new y (down from the panel's top)
S.BAR_LOOT, S.LOOT_ICON, S.HEAD_ICON = 4, 16, 30
S.BAR_WORDS.more = "and %d more (right-click)"
function S:LayoutLoot(f, st, pad, inner, y)
  f.lootRows = f.lootRows or {}
  local list, more = S.LootList(st, S.BAR_LOOT)
  f.lootHead:SetText(S.BAR_WORDS.lootHead:upper()) f.lootHead:ClearAllPoints() f.lootHead:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -y)
  f.lootHead:Show()
  y = y + Skin.TextHeight(f.lootHead) + 3
  f.lootRule:ClearAllPoints() f.lootRule:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -y) f.lootRule:SetSize(inner, 1) f.lootRule:Show()
  y = y + 5
  local shown = 0
  for i, r in ipairs(list) do
    local row = f.lootRows[i]
    if not row then
      row = CreateFrame("Button", nil, f.body)
      row:SetSize(S.LOOT_ICON, S.LOOT_ICON)
      row.icon = row:CreateTexture(nil, "ARTWORK")
      row.icon:SetAllPoints(row)
      row.name = Skin.Ink(f.body, 11, Skin.colors.ink)
      row.tag = Skin.Ink(f.body, 9, Skin.colors.gold)
      row.count = Skin.Ink(f.body, 11, Skin.colors.ink)
      if row.name.SetJustifyH then row.name:SetJustifyH("LEFT") end
      if row.tag.SetJustifyH then row.tag:SetJustifyH("LEFT") end
      if row.count.SetJustifyH then row.count:SetJustifyH("RIGHT") end
      if row.name.SetWordWrap then row.name:SetWordWrap(true) end
      if row.tag.SetWordWrap then row.tag:SetWordWrap(false) end
      row:SetScript("OnEnter", function(self) if self.farmItem then Panoply.Icons:ShowItemTip(self, self.farmItem, { name = FF.ItemName(self.farmItem) }) end end)
      row:SetScript("OnLeave", function() Panoply.Icons:HideTip() end)
      f.lootRows[i] = row
    end
    row.farmItem = r.item
    Panoply.Icons:Apply(row.icon, r.item)
    row:ClearAllPoints() row:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -y) row:Show()
    local cw = 40
    row.count:SetText(tostring(r.n)) row.count:SetWidth(cw)
    row.count:ClearAllPoints() row.count:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", -pad, -y - 1) row.count:Show()
    local nx = pad + S.LOOT_ICON + 8
    local room = inner - S.LOOT_ICON - 8 - cw - 4
    local text = C.ItemNameText(r.item)
    -- "your farm" beside the name when both fit on the line; else the name has the line and the tag goes under it
    local tagW = 0
    if r.own then
      row.tag:SetText(S.BAR_WORDS.own) row.tag:SetWidth(0)
      tagW = math.ceil(Skin.TextWidth(row.tag)) + 2
    end
    row.name:SetWidth(0) row.name:SetText(text)
    local natural = math.ceil(Skin.TextWidth(row.name)) + 6
    local tagBeside = r.own and natural + 8 + tagW <= room
    local nw = tagBeside and natural or room
    row.name:SetWidth(nw)
    row.name:ClearAllPoints() row.name:SetPoint("TOPLEFT", f.body, "TOPLEFT", nx, -y - 1) row.name:Show()
    local nh = Skin.TextHeight(row.name, nw)
    local h = math.max(S.LOOT_ICON, nh)
    if r.own then
      row.tag:SetWidth(tagW) row.tag:ClearAllPoints()
      if tagBeside then
        row.tag:SetPoint("TOPLEFT", f.body, "TOPLEFT", nx + nw + 8, -y - 3)
      else
        row.tag:SetPoint("TOPLEFT", f.body, "TOPLEFT", nx, -y - 1 - nh - 1)
        h = math.max(h, nh + 1 + Skin.TextHeight(row.tag))
      end
      row.tag:Show()
    else
      row.tag:Hide()
    end
    y = y + h + 3
    shown = i
  end
  for i = shown + 1, #f.lootRows do local row = f.lootRows[i] row:Hide() row.name:Hide() row.count:Hide() row.tag:Hide() end
  if shown == 0 then
    f.noLoot:SetText(S.BAR_WORDS.noLoot) f.noLoot:SetWidth(inner)
    f.noLoot:ClearAllPoints() f.noLoot:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -y) f.noLoot:Show()
    y = y + Skin.TextHeight(f.noLoot, inner) + 4
  else
    f.noLoot:Hide()
  end
  f.lootMore = f.lootMore or panelInk(f.body, 10, Skin.colors.inkSoft)
  if more > 0 then
    f.lootMore:SetText(S.BAR_WORDS.more:format(more)) f.lootMore:ClearAllPoints() f.lootMore:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -y)
    f.lootMore:SetWidth(inner) f.lootMore:Show()
    y = y + Skin.TextHeight(f.lootMore, inner) + 3
  else
    f.lootMore:Hide()
  end
  return y + 2
end

-- the tiles' words: { { value, name, color } } (four for an item farm; three for a farm with no item: its coin and loot, time, pace)
function S:Tiles(st, w)
  local n = self:Numbers(st) or {}
  local wait = not w.paceGood
  local paceValue = w.paceGood and w.pace or (n.paused and S.BAR_WORDS.paused) or (FF.Planner and FF.Planner.CARD_WORDS.paceWait) or w.pace
  local paceColor = w.paceGood and Skin.colors.done or Skin.colors.inkSoft
  local NW = FF.Planner and FF.Planner.NUM_WORDS or { got = "Collected this session", time = "Time farming", pace = "Pace" }
  if not st.item and not w.loop then
    local money = FF.Money(n.total or 0) or "0"
    local pace = (not wait and n.perHour) and ((FF.Money(n.perHour) or "?") .. " an hour") or paceValue
    return { { money, S.BAR_WORDS.coinLoot, Skin.colors.ink }, { w.time, NW.time, Skin.colors.ink }, { pace, NW.pace, wait and Skin.colors.inkSoft or Skin.colors.done } }
  end
  local name = st.item and FF.ItemName(st.item) or nil
  return { { tostring(w.got), NW.got, Skin.colors.ink }, { tostring(w.bags), name and S.BAR_WORDS.inBags:format(name) or NW.bags, Skin.colors.ink },
    { w.time, NW.time, Skin.colors.ink }, { paceValue, NW.pace, paceColor } }
end

-- the folded panel's one numbers line: "18 collected · 11 in bags · 9:40 · 111 an hour"
function S:ShortLine(st, w)
  local t = self:Tiles(st, w)
  if #t == 3 then return S.BAR_WORDS.shortGold:format(t[1][1], t[2][1], t[3][1]) end
  return S.BAR_WORDS.short:format(t[1][1], t[2][1], t[3][1], t[4][1])
end

-- the lap line ("First lap · the loop is 4,370 yd round, 6 stops."), or nil (no loop: spots, a camp, no route)
function S:LapLine(st)
  local PL = FF.Planner
  local status = PL and PL.Status and PL.Status()
  if not (status and status.len and status.len > 0 and status.stops and not status.spots) then return nil end
  return PL.LapWords(st.lap or 1, status)
end

-- what the panel says it counts, and the switch's button (a leather farm only) -> label, button label | nil
function S:SwitchWords(st)
  local words = S.CountWords(st)
  if not words then return nil end
  if not S.LeatherFarm(st) then return words, nil end
  local name = FF.ItemName(st.item)
  if st.exact then return S.BAR_WORDS.countsOnly:format(name), S.BAR_WORDS.allBtn end
  return S.BAR_WORDS.countsAll, S.BAR_WORDS.onlyBtn:format(name)
end

-- the guide line: the guide off, or on and kept at its step
function S:GuideWords()
  if Panoply.GuideOff and Panoply:GuideOff() then return S.BAR_WORDS.guideOff end
  return S.BAR_WORDS.guideOn
end

-- a line of parts joined by " · " breaks between its parts, never inside one (the Farm page's rule, Window.lua Win.DotLines)
local function dots(fs, text, w)
  local Win = FF.Window
  if Win and Win.DotLines and text then return Win.DotLines(fs, text, w) end
  return text
end
local function place(fs, f, x, y, w, text)
  fs:SetText(text or "") fs:SetWidth(w)
  fs:ClearAllPoints() fs:SetPoint("TOPLEFT", f.body, "TOPLEFT", x, -y) fs:Show()
  return Skin.TextHeight(fs, w)
end

-- the header: icon, "Farming", the name, Stop farming -> y under it. folded: no "Farming" line (the name beside the icon)
function S:LayoutHead(f, st, w, pad, inner, folded)
  local name = (st.item and FF.ItemName(st.item)) or (w.name and w.name:gsub("^Farming ", "")) or S.WORDS.title
  local ic = f.icon
  if st.item then
    ic.farmItem = st.item
    Panoply.Icons:Apply(ic.icon, st.item)
  else
    ic.farmItem = nil
    if Panoply.Icons.Release then Panoply.Icons:Release(ic.icon) end
    ic.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
  end
  local isz = folded and 24 or S.HEAD_ICON
  ic:SetSize(isz, isz)
  ic:ClearAllPoints() ic:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -12) ic:Show()
  Skin.FitButton(f.stop, 90, 160)
  f.stop:ClearAllPoints() f.stop:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", -pad, -10) f.stop:Show()
  local tx = pad + isz + 10
  local nw = inner - (isz + 10) - (f.stop:GetWidth() + 10)
  local L1 = f.lines[1]
  L1:SetText(name:upper()) L1:SetWidth(0)
  -- (the heading face's capitals: a margin, so a name that only just fits is not broken in two)
  local fits = Skin.TextWidth(L1) * 1.1 <= nw
  local y
  if folded then
    f.kicker:Hide()
    if fits then
      y = 12 + math.max(place(L1, f, tx, 14, nw, name:upper()) + 2, isz, 24) + 8
    else
      -- the name under the button's row, the whole width (never broken mid-title beside the button)
      y = 12 + math.max(isz, 24) + 6
      y = y + place(L1, f, pad, y, inner, name:upper()) + 8
    end
    return y
  end
  local kh = place(f.kicker, f, tx, 12, nw, S.BAR_WORDS.kicker)
  local besideIcon = inner - (isz + 10)
  if fits then
    local nh = place(L1, f, tx, 12 + kh + 1, nw, name:upper())
    y = 12 + math.max(kh + 1 + nh, isz, 24) + 6
  elseif Skin.TextWidth(L1) * 1.1 <= besideIcon then
    -- (too wide beside Stop farming: under the button's row, still beside the icon)
    local ny = 10 + f.stop:GetHeight() + 2
    local nh = place(L1, f, tx, ny, besideIcon, name:upper())
    y = math.max(ny + nh, 12 + isz) + 6
  else
    -- (too wide beside the icon too: on a row of its own under it, the panel's whole width)
    y = 12 + math.max(kh, isz, 24) + 6
    y = y + place(L1, f, pad, y, inner, name:upper()) + 6
  end
  return y
end

-- the whole panel -> its height
function S:LayoutFull(f, st, w, pad, inner)
  local y = self:LayoutHead(f, st, w, pad, inner, false)
  local L = f.lines
  L[2]:Hide()
  y = y + place(L[3], f, pad, y, inner, dots(L[3], w.route, inner)) + 2
  if w.what and w.what ~= "" then y = y + place(L[4], f, pad, y, inner, w.what) + 2 else L[4]:Hide() end
  local lap = self:LapLine(st)
  if lap then y = y + place(L[5], f, pad, y, inner, dots(L[5], lap, inner)) + 2 else L[5]:Hide() end
  local note = FF.Planner and FF.Planner.AimNote and FF.Planner.AimNote()
  if note then y = y + place(L[6], f, pad, y, inner, note) + 2 else L[6]:Hide() end
  y = y + 6
  -- the counting switch (a leather farm), or what it counts in one line (any other item farm)
  local label, btn = self:SwitchWords(st)
  local sw = f.switch
  if label and btn then
    if f.countLine.GetParent and f.countLine:GetParent() ~= sw then f.countLine:SetParent(sw) end
    f.exact.label:SetText(btn)
    Skin.FitButton(f.exact, 80, math.floor(inner * 0.6))
    local bw = f.exact:GetWidth()
    local lw = inner - 20 - bw - 10
    f.countLine:SetText(label) f.countLine:SetWidth(lw)
    local lh = Skin.TextHeight(f.countLine, lw)
    local h = math.max(lh, f.exact:GetHeight()) + 6
    sw:ClearAllPoints() sw:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -y) sw:SetSize(inner, h) sw:Show()
    f.countLine:ClearAllPoints() f.countLine:SetPoint("LEFT", sw, "LEFT", 10, 0) f.countLine:Show()
    f.exact:ClearAllPoints() f.exact:SetPoint("RIGHT", sw, "RIGHT", -6, 0) f.exact:Show()
    y = y + h + 8
  elseif label then
    sw:Hide()
    f.countLine:SetParent(f)
    y = y + place(f.countLine, f, pad, y, inner, label) + 8
  else
    sw:Hide() f.countLine:Hide()
  end
  -- the tiles, two a row
  local tiles = self:Tiles(st, w)
  local gap = 6
  local tw = math.floor((inner - gap) / 2)
  local rowY = y
  local rowH = 0
  for i, t in ipairs(f.tiles) do
    local d = tiles[i]
    if d then
      local col = (i - 1) % 2
      if col == 0 and i > 1 then rowY = rowY + rowH + gap rowH = 0 end
      t.value:SetTextColor(d[3][1], d[3][2], d[3][3], 1)
      local vh = place(t.value, t, 8, 4, tw - 14, d[1])
      local lh = place(t.label, t, 8, 4 + vh + 1, tw - 14, d[2])
      local h = math.ceil(4 + vh + 1 + lh + 4)
      if h > rowH then rowH = h end
      t:ClearAllPoints() t:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad + col * (tw + gap), -rowY) t:Show()
      t.panoplyH = h
    else
      t:Hide()
    end
  end
  -- (the tiles of one row are as tall as the tallest)
  for i, t in ipairs(f.tiles) do
    if tiles[i] then
      local partner = f.tiles[i % 2 == 1 and i + 1 or i - 1]
      local h = t.panoplyH
      if partner and tiles[i % 2 == 1 and i + 1 or i - 1] then h = math.max(h, partner.panoplyH) end
      t:SetSize(tw, h)
    end
  end
  y = rowY + rowH + 6
  local nums = FF.Planner and FF.Planner.Numbers(st)
  if nums and nums.target then y = y + place(f.target, f, pad, y, inner, nums.target) + 6 else f.target:Hide() end
  y = self:LayoutLoot(f, st, pad, inner, y)
  y = y + 2 + place(f.hoverNote, f, pad, y + 2, inner, S.BAR_WORDS.hover) + 3
  y = y + place(f.guideLine, f, pad, y, inner, self:GuideWords()) + 4
  if self.unfolded and self.wouldFold then
    local m = f.moreLink
    m.label:SetText(S.BAR_WORDS.showLess) m.label:SetWidth(0)
    local mw = math.ceil(Skin.TextWidth(m.label)) + 2
    m.label:SetWidth(mw)
    m:SetSize(mw, math.ceil(Skin.TextHeight(m.label)) + 2)
    m:ClearAllPoints() m:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -y) m:Show()
    y = y + m:GetHeight() + 6
  else
    f.moreLink:Hide()
  end
  return y + 3
end

-- the folded panel -> its height (everything else of the panel hidden)
function S:LayoutFolded(f, st, w, pad, inner)
  for i = 4, 6 do f.lines[i]:Hide() end
  for _, t in ipairs(f.tiles) do t:Hide() end
  for _, o in ipairs({ f.switch, f.countLine, f.target, f.lootHead, f.lootRule, f.noLoot, f.hoverNote, f.guideLine, f.lootMore }) do if o then o:Hide() end end
  for _, row in ipairs(f.lootRows or {}) do row:Hide() row.name:Hide() row.count:Hide() row.tag:Hide() end
  local y = self:LayoutHead(f, st, w, pad, inner, true)
  y = y + place(f.lines[2], f, pad, y, inner, dots(f.lines[2], self:ShortLine(st, w), inner)) + 2
  y = y + place(f.lines[3], f, pad, y, inner, dots(f.lines[3], w.route, inner)) + 6
  local m = f.moreLink
  m.label:SetText(S.BAR_WORDS.showMore .. "  " .. S.BAR_WORDS.showMoreWhat)
  m.label:SetWidth(inner)
  local mh = Skin.TextHeight(m.label, inner)
  m:SetSize(inner, math.ceil(mh) + 2)
  m:ClearAllPoints() m:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -y) m:Show()
  return y + mh + 12
end

-- Show more (false) / Show less (true): the player's own fold; nil goes back to the screen's choice
function S:SetFolded(fold)
  self.unfolded = (fold == false) or nil
  self:Refresh()
end

-- the room on the screen below the panel's top (its own units), or nil when its place is not known
S.SCREEN_MARGIN = 8
S.SCROLL_INSET = 10   -- (the scrolled area's distance from the panel's edges, clear of its corner caps)
function S:Room()
  local f = self.frame
  local top = f and f.GetTop and f:GetTop()
  if not top then return nil end
  -- (the screen's bottom is 0 in the panel's own units: it is a child of UIParent, at UIParent's scale)
  return math.floor(top - S.SCREEN_MARGIN)
end

-- The loot breakdown (right-click): the totals, the note, each item with Take out / Put back -> the y under it. y nil: hidden.
function S:LayoutBreakdown(f, st, pad, inner, y)
  local shownLoot, shownRows = 0, 0
  if y and self.showLoot then
    y = y + 2
    local tot, rows = self:LootLines(st)
    for i, t in ipairs(tot) do
      local fs = line(f.body, f.loot, i, 11, i == 4 and Skin.colors.ink or Skin.colors.inkSoft)
      fs:SetText(t) fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -y); fs:SetWidth(inner) fs:Show()
      y = y + Skin.TextHeight(fs, inner) + 2
      shownLoot = i
    end
    local note = line(f.body, f.loot, #tot + 1, 10, Skin.colors.inkSoft)
    note:SetText(S.WORDS.listed) note:ClearAllPoints(); note:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -y); note:SetWidth(inner) note:Show()
    y = y + Skin.TextHeight(note, inner) + 4
    shownLoot = #tot + 1
    for i, r in ipairs(rows) do
      local fs = line(f.body, f.rows, i, 11, r.skipped and Skin.colors.dim or Skin.colors.ink)
      local bw2 = 64
      fs:SetText(r.text) fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", f.body, "TOPLEFT", pad, -(y + 4)); fs:SetWidth(inner - bw2 - 6) fs:Show()
      local b = f.drop[i]
      if not b then
        b = Skin.Button(f.body, "Take out", bw2, 22, function(btn) if btn.farmItem then S:Skip(btn.farmItem, not btn.farmSkipped) end end,
          "Take out or put back", "An unusual drop can be left out of the totals, or put back.")
        f.drop[i] = b
      end
      b.farmItem, b.farmSkipped = r.item, r.skipped
      if b.label then b.label:SetText(r.skipped and "Put back" or "Take out") end
      b:ClearAllPoints(); b:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", -pad, -y) b:Show()
      y = y + math.max(22, Skin.TextHeight(fs, inner - bw2 - 6) + 6) + 2
      shownRows = i
    end
    y = y + 6
  end
  for i = shownLoot + 1, #f.loot do f.loot[i]:Hide() end
  for i = shownRows + 1, #f.rows do f.rows[i]:Hide() end
  for i = shownRows + 1, #f.drop do f.drop[i]:Hide() end
  return y
end

function S:Refresh()
  local f = self.frame
  if not f then return end
  if not self.on then f:Hide() return end
  if not f:IsShown() then return end
  local st = self.st
  if not st then f:Hide() return end
  local w = self:BarWords(st)
  -- never wider than the guide window (in its place, or beside it): wider, it would reach the arrow at the top of the screen
  local gw = Panoply.UI and Panoply.UI.frame and Panoply.UI.frame.GetWidth and Panoply.UI.frame:GetWidth()
  local W, pad = (gw and gw > 200) and math.floor(math.min(S.BAR_W, gw)) or S.BAR_W, 14
  -- beside the open guide window: no wider than the room between the quest tracker and the guide window (never over either)
  local room = self:BesideRoom()
  if room and room >= S.BAR_MIN_W then W = math.min(W, room)
  elseif room then
    -- under the quest tracker: as wide as the room left of the guide window allows
    local g = Panoply.UI.frame
    local qt = Panoply.QuestTracker and Panoply.QuestTracker.frame
    local ql = qt and qt.GetLeft and qt:GetLeft() or 0
    local gl = g.GetLeft and g:GetLeft()
    if gl then W = math.max(S.BAR_MIN_W, math.min(W, math.floor(gl - S.BESIDE_GAP - ql))) end
  end
  local inner = W - 2 * pad
  f:SetWidth(W)
  -- the whole panel, then (right-click) the loot breakdown under it -> the height of both, and of the panel alone
  local function content(inr)
    local full = self:LayoutFull(f, st, w, pad, inr)
    return self:LayoutBreakdown(f, st, pad, inr, full), full
  end
  local total, full = content(inner)
  local fits = self:Room()
  -- folded when the whole panel does not fit below its top (the screen decides; Show more / Show less: the player)
  self.wouldFold = fits ~= nil and full > fits
  self.isFolded = self.wouldFold and not self.unfolded
  local bodyW, y = W, total
  if self.isFolded then
    self:LayoutBreakdown(f, st, pad, inner, nil)
    y = self:LayoutFolded(f, st, w, pad, inner)
  elseif fits and fits > 80 and total > fits then
    -- unfolded on a small screen, or the breakdown open: the content scrolls, laid out narrower so the scroll bar stands clear of it
    bodyW = W - S.SCROLL_INSET - 10
    inner = bodyW - 2 * pad
    y = content(inner)
  end
  -- the panel as tall as what it shows; when that does not fit below its top, as tall as the room, and its content scrolls
  local ch = math.ceil(y)
  local h = ch
  if not self.isFolded and fits and fits > 80 and ch > fits then h = fits end
  f.body:SetSize(bodyW, ch)
  f.scroll:ClearAllPoints()
  if h < ch then
    -- scrolling: the area stands clear of the panel's corner caps (top, bottom and the scroll bar's side)
    f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -S.SCROLL_INSET)
    f.scroll:SetSize(W - S.SCROLL_INSET, h - 2 * S.SCROLL_INSET)
  else
    f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    f.scroll:SetSize(W, h)
  end
  f.scroll:SetContentHeight(ch)
  f:SetSize(W, h)
end

Panoply:On("BAG_UPDATE_DELAYED", function() if S.on then S:Refresh() end end)

-- a session that starts, or one a /reload or login brings back, counts by this rule (S.Migrate)
Panoply:Listen("FARM_SESSION_CHANGED", function() if S.on and S.st then S.Migrate(S.st) end end)
