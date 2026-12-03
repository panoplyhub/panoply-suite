-- Farm Finder: the live farm tracker (rebuilt as the centre of farming). A small movable bar
-- with Start / Pause / Stop that counts, for one farm session:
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

function S:Loot(item, qty)
  if not (self.on and self:Activity()) then return end
  local st = self.st
  st.items[item] = (st.items[item] or 0) + qty
  st.loots = (st.loots or 0) + 1
  -- A target known by name only (a WoW Forever writ or scarce material) takes its real ID from the first one looted
  -- (every item of that name counts: there may be more than one writ item of the same name)
  local named = FF.Items and FF.Items.Learn and FF.Items.Learn(item)
  if not st.item and named then st.item, self.item = item, item end
  if item == st.item or named then st.got = (st.got or 0) + qty end
  self.got = st.got
  -- A typed target is a note, never a stop: the active time it was reached at is kept ("Target 20: reached at 38:40")
  if (st.count or 0) > 0 and not st.reachedAt and (st.got or 0) >= st.count then st.reachedAt = math.floor(st.active or 0) end
  self:Changed()
end
function S:Coin(c)
  if not (self.on and self:Activity()) then return end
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
  self:Changed()
end

function S:Changed()
  self:Refresh()
  Panoply:Fire("FARM_SESSION_TICK")
  local UI = Panoply.UI
  if UI and UI.mode == "farm" and UI.frame and UI.frame:IsShown() then UI:Refresh() end   -- the guide window's four numbers
end

-- every second of farming (the recorder's tick): the farm guide's stop and laps (Planner.lua PL.Track), then the guide window's numbers
function S:OnTick()
  if FF.Planner and FF.Planner.Track then FF.Planner.Track() end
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

-- The farm bar is the guide window's stand-in while farming. It is hidden
-- while the guide window is shown, and shows in the guide window's place when the guide window is closed, with the same words and numbers:
--   Farming Medium Leather                           Stop farming
--   5 this session · 11 in bags · 9:40 · 31 an hour            (Pace: shows at 5 min before there is enough data)
--   Wetlands loop · On the loop · 140 yd to stop 4. · open the guide window for the steps   (no "stop N of M")
-- Stop farming is the guide window's own (Planner.lua PL:StopFarming: back to the kept leveling step). Right-click: the loot breakdown.
S.BAR_W = 430
S.BAR_WORDS = { name = "Farming %s", line = "%s this session · %s in bags · %s · %s", paceWait = "Pace: %s", paused = "paused",
  route = "%s · open the guide window for the steps", loop = "%s · %s", noLoop = "Open the guide window for the steps",
  stop = "Stop farming", tip = "Right-click: the loot breakdown. Drag to move.", farming = "Farming" }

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
  -- (no pause control: the wording has Stop farming only. Away and idle time still pause on their own.)
  f.stop = Skin.Button(f, S.BAR_WORDS.stop, 110, 24, function()
    local PL = FF.Planner
    if PL and PL.StopFarming then PL:StopFarming() else S:Stop() end
  end, S.BAR_WORDS.stop, "Farming stops, it is kept under Recent farm sessions on the Farm page, and the guide goes back to the leveling step you left.")
  -- the three lines: the name, the numbers, the loop
  f.lines[1] = Skin.Ink(f, 12, Skin.colors.heading)
  f.lines[2] = Skin.Ink(f, 11, Skin.colors.ink)
  f.lines[3] = Skin.Ink(f, 9, Skin.colors.inkSoft)
  f.lines[4] = Skin.Ink(f, 9, Skin.colors.inkSoft)   -- (the loop line's hint, when the loop line is too long for one line)
  f.lines[4]:Hide()
  for _, fs in ipairs(f.lines) do if fs.SetJustifyH then fs:SetJustifyH("LEFT") end end
  f:Hide()
  self.frame = f
  return f
end

-- where the bar goes: the guide window's place (its top right corner) when the guide window was ever shown, else where the player dragged
-- it, else the top right of the screen
function S:Place()
  local f = self.frame
  if not f then return end
  local UI = Panoply.UI
  local g = UI and UI.frame
  f:ClearAllPoints()
  if g then
    -- the guide window's own top right corner (a hidden frame keeps its place, so the bar sits exactly where the window was)
    f:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, 0)
  else
    local pos = Panoply.db and Panoply.db.farmBar
    if type(pos) == "table" and pos.point then f:SetPoint(pos.point, UIParent, pos.point, tonumber(pos.x) or 0, tonumber(pos.y) or 0)
    else f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -90, -120) end
  end
end

-- the guide window is shown: no bar; closed while farming: the bar in its place
function S:GuideShown()
  local UI = Panoply.UI
  return UI and UI.frame and UI.frame:IsShown() and true or false
end
function S:Show()
  local f = self:Create()
  if not self.on or self:GuideShown() then f:Hide() return end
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
    w.loop = S.BAR_WORDS.loop:format(R.label, PL.WhereWords(status, R.label))
    w.route = S.BAR_WORDS.route:format(w.loop)
  elseif R and R.label and R.points then
    w.stops = #R.points
    w.loop = R.label
    w.route = S.BAR_WORDS.route:format(w.loop)
  else
    w.route = S.BAR_WORDS.noLoop
  end
  return w, n
end

function S:Refresh()
  local f = self.frame
  if not f then return end
  if not self.on or self:GuideShown() then f:Hide() return end
  if not f:IsShown() then return end
  local st = self.st
  if not st then f:Hide() return end
  local w = self:BarWords(st)
  -- as wide as the guide window it stands in for (never wider: it would cover the arrow at the top of the screen), else BAR_W
  local gw = Panoply.UI and Panoply.UI.frame and Panoply.UI.frame.GetWidth and Panoply.UI.frame:GetWidth()
  local W, pad = (gw and gw > 200) and math.floor(math.min(S.BAR_W, gw)) or S.BAR_W, 12
  local inner = W - 2 * pad
  local L = f.lines
  -- row one: the name and Stop farming. A name too long for one line beside the button (a long item name, large text) goes on a row
  -- of its own under it, the whole width, never broken mid-title beside the button.
  Skin.FitButton(f.stop, 90, 160)
  f.stop:ClearAllPoints() f.stop:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -10)
  f.stop:Show()
  local nw = inner - (f.stop:GetWidth() + 10)
  L[1]:SetText(w.name) L[1]:ClearAllPoints()
  local y
  if Skin.TextWidth(L[1]) <= nw then
    L[1]:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -12) L[1]:SetWidth(nw)
    y = 12 + math.max(Skin.TextHeight(L[1], nw), 24 - 4) + 6
  else
    y = 10 + 24 + 6
    L[1]:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y) L[1]:SetWidth(inner)
    y = y + Skin.TextHeight(L[1], inner) + 6
  end
  L[2]:SetText(w.numbers) L[2]:ClearAllPoints() L[2]:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y) L[2]:SetWidth(inner)
  y = y + Skin.TextHeight(L[2], inner) + 3
  -- the loop line; too long for one line (large text), it breaks at its " · ", the hint on a line of its own, never mid-phrase
  L[3]:SetText(w.route) L[3]:ClearAllPoints() L[3]:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y) L[3]:SetWidth(inner)
  if w.loop and Skin.TextWidth(L[3]) > inner then
    L[3]:SetText(w.loop)
    y = y + Skin.TextHeight(L[3], inner) + 1
    L[4]:SetText(S.BAR_WORDS.noLoop) L[4]:ClearAllPoints() L[4]:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y) L[4]:SetWidth(inner) L[4]:Show()
    y = y + Skin.TextHeight(L[4], inner) + 10
  else
    L[4]:Hide()
    y = y + Skin.TextHeight(L[3], inner) + 10
  end
  y = -y
  -- the loot breakdown (right-click)
  local shownLoot, shownRows = 0, 0
  if self.showLoot then
    local tot, rows = self:LootLines(st)
    for i, t in ipairs(tot) do
      local fs = line(f, f.loot, i, 11, i == 4 and Skin.colors.ink or Skin.colors.inkSoft)
      fs:SetText(t) fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", f, "TOPLEFT", pad, y); fs:SetWidth(inner) fs:Show()
      y = y - Skin.TextHeight(fs, inner) - 2
      shownLoot = i
    end
    local note = line(f, f.loot, #tot + 1, 10, Skin.colors.inkSoft)
    note:SetText(S.WORDS.listed) note:ClearAllPoints(); note:SetPoint("TOPLEFT", f, "TOPLEFT", pad, y); note:SetWidth(inner) note:Show()
    y = y - Skin.TextHeight(note, inner) - 4
    shownLoot = #tot + 1
    for i, r in ipairs(rows) do
      local fs = line(f, f.rows, i, 11, r.skipped and Skin.colors.dim or Skin.colors.ink)
      local bw2 = 64
      fs:SetText(r.text) fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", f, "TOPLEFT", pad, y - 4); fs:SetWidth(inner - bw2 - 6) fs:Show()
      local b = f.drop[i]
      if not b then
        b = Skin.Button(f, "Take out", bw2, 22, function(btn) if btn.farmItem then S:Skip(btn.farmItem, not btn.farmSkipped) end end,
          "Take out or put back", "An unusual drop can be left out of the totals, or put back.")
        f.drop[i] = b
      end
      b.farmItem, b.farmSkipped = r.item, r.skipped
      if b.label then b.label:SetText(r.skipped and "Put back" or "Take out") end
      b:ClearAllPoints(); b:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, y) b:Show()
      y = y - math.max(22, Skin.TextHeight(fs, inner - bw2 - 6) + 6) - 2
      shownRows = i
    end
    y = y - 6
  end
  for i = shownLoot + 1, #f.loot do f.loot[i]:Hide() end
  for i = shownRows + 1, #f.rows do f.rows[i]:Hide() end
  for i = shownRows + 1, #f.drop do f.drop[i]:Hide() end
  f:SetSize(W, -y)
end

Panoply:On("BAG_UPDATE_DELAYED", function() if S.on then S:Refresh() end end)
