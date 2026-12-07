-- Farm Finder: the farm log. What the player's own play shows, counted on this client only, in the NEW per-character field
-- PanoplySuiteCharDB.farmLog (Core.lua FF.Log). Nothing is renamed, moved or cleared; PanoplySuiteCharDB.gatherLog (Engine/ProfCamp.lua)
-- keeps counting as it did, and this file never writes it.
--   mobs[npcID]    = { k = kills (one a corpse), d = { [itemID] = n } (drops looted), c = coin, skin = { [itemID] = n } (a second loot
--                    window on a corpse already emptied: skinning and the like, never a drop of the mob), name, map, x, y }
--   loose          = { n = loot windows, d = { [itemID] = n }, c = coin }   loot the client did not say the source of (see below)
--   pace[npcID]    = { n, s }   kills and the seconds they took, from one kill to the next of the same mob within PACE_GAP
--   nodes[name]    = { v = visits, d = { [itemID] = n }, s = { [itemID] = n } (scarce bonus drops), kind, map, x, y, secs, g }
--                    secs over g: the seconds between one gathered node and the next of ANY kind within PACE_GAP * 2 (g gaps)
--   areas[key]     = { v, r = { seconds between two picks of one spot, the last RETURNS }, picks = { { x, y, t } }, map }
--   dungeons[name] = { t, ... }   when the player entered it (the last ENTRIES)
--   corpses[guid]  = { t, npc, left, looted }   (new) the corpses of the last CORPSE_KEEP seconds, so one corpse
--                    is one kill however many loot windows it opens and across a /reload
-- Honest counting:
--   * only loot actually taken counts: a slot counts when the game says it was cleared (LOOT_SLOT_CLEARED), never because it was in the
--     window (items left behind, lost rolls and full bags are not counted)
--   * one kill a corpse: the corpse's GUID is kept; a second window on it is no second kill. A corpse already emptied that opens again
--     is a profession's loot (skinning): it counts as loot, never as a kill or a drop of the mob
--   * empty and coin-only corpses are kills: the player's (or pet's) killing blow in the combat log (PARTY_KILL) counts a kill, and a
--     coin slot names its corpse like an item slot. On WoW Forever whether the combat log's GUIDs are readable is UNVERIFIED until a
--     probe in the real client; an unreadable one counts nothing (looted corpses still count)
--   * every time saved is the wall clock (time()), never GetTime() (computer uptime: wrong after a restart). Times saved by an older
--     version (below WALL_MIN, plainly uptime) are ignored where they are read.
-- Loot source: GetLootSourceInfo names the creature of each loot slot by its GUID ("Creature-0-...-<npcID>-<spawn>"). On WoW Forever
-- parts of creature GUIDs are hidden from add-ons; whether the creature's id is still readable there is UNVERIFIED until a probe in the
-- real client. Every read goes through Compat.Readable; a slot whose source cannot be read (secret, missing, another shape) is counted
-- as loot only (`loose`), never given to a mob, and never counted as a kill.
-- Coin: what the player's money grows by while a loot window is open. Nodes: the gathering cast names its target (UNIT_SPELLCAST_SENT);
-- the loot window right after it is that node's. No spawn ids are kept, nodes are told apart by where they stand (MERGE_YARDS), and no
-- layer is detected.
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local Log = {}
FF.Recorder = Log

Log.WINDOW = 4          -- seconds between a gathering cast and its loot window (as Engine/ProfCamp.lua)
Log.PACE_GAP = 120      -- seconds: a longer pause between two kills of one mob is a break, not pace
Log.RETURNS = 10
Log.PICKS = 30
Log.ENTRIES = 30
Log.AREA_YARDS = 120    -- a node area: a square this wide
Log.MERGE_YARDS = 15    -- one spot: as the Gathering module merges nodes (Modules/Gathering, Gat.MERGE_YARDS)
Log.CORPSE_KEEP = 1800  -- seconds a corpse's GUID is kept (a corpse is gone long before)
Log.LATE = 1            -- seconds after a loot window closes in which its slot and money events still count (auto-loot order: UNVERIFIED)
Log.WALL_MIN = 1000000000   -- a saved time below this is computer uptime from an older version, not the wall clock
-- Group loot: a slot the game shows LOCKED (GetLootSlotInfo's 6th answer: an item being rolled for, or one another
-- player is to get) can clear from the window when ANOTHER player wins it. Its drop still counts for the mob's drop rate, but the
-- farm's haul only counts it when the game's own loot line says it reached YOUR bags ("You receive loot: ..." / "You receive item:
-- ..." in CHAT_MSG_LOOT, the game's LOOT_ITEM_SELF* texts) within Log.ROLL_WAIT seconds. What cannot be told: a locked slot the
-- game does NOT mark locked (UNVERIFIED on WoW Forever until a group test), and which roll a "You receive" line belongs to when the
-- same item is rolled twice at once (the oldest waiting one is taken).
Log.ROLL_WAIT = 180
Log.SELF_LOOT = { "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF" }   -- (several first)
Log.SELF_LOOT_EN = { LOOT_ITEM_SELF = "You receive loot: %s.", LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d.",
  LOOT_ITEM_PUSHED_SELF = "You receive item: %s.", LOOT_ITEM_PUSHED_SELF_MULTIPLE = "You receive item: %sx%d." }

local R = C.Readable
local function num(v) v = R(v) return type(v) == "number" and v or nil end
local function str(v) v = R(v) return type(v) == "string" and v or nil end
local function wall() return (_G.time and _G.time()) or os.time() end
Log.Wall = wall
local function uptime() return C.GetTime() or 0 end
local function ask(fn, ...)
  if type(fn) ~= "function" then return false end
  return pcall(fn, ...)
end
-- a saved wall-clock time, or nil (missing, or uptime saved by an older version)
local function stamp(v) v = tonumber(v) return (v and v >= Log.WALL_MIN) and v or nil end
Log.Stamp = stamp

-- the npc id of a creature GUID, or nil (secret, unreadable or another kind of unit)
function Log.NpcOfGuid(guid)
  guid = str(guid)
  if not guid then return nil end
  local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)%-")
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  return tonumber(id)
end

-- the yards of one map, for the area squares and the spot merge (the client's, else the fallback table, else none)
local function yards(map)
  local w, h = C.MapSize and C.MapSize(map)
  if w and h and w > 0 and h > 0 then return w, h end
  return nil
end

function Log.AreaKey(map, x, y)
  local w, h = yards(map)
  if w then return ("%d:%d:%d"):format(map, math.floor(x * w / Log.AREA_YARDS), math.floor(y * h / Log.AREA_YARDS)) end
  return ("%d:%d:%d"):format(map, math.floor(x * 50), math.floor(y * 50))
end

local function dist(map, ax, ay, bx, by)
  local w, h = yards(map)
  if w then return math.sqrt(((ax - bx) * w) ^ 2 + ((ay - by) * h) ^ 2) end
  return (math.abs(ax - bx) + math.abs(ay - by)) * 1000
end
Log.Distance = dist

-------------------------------------------------------------------------------
-- Gathering casts
-------------------------------------------------------------------------------
function Log:OnSent(unit, target, _, spellID)
  if unit ~= "player" then return end
  local G = Panoply.Gathering
  local t = G and G.SpellType and G:SpellType(num(spellID))
  if not t then self.cast = nil return end
  self.cast = { t = t, name = str(target), at = uptime() }
end

function Log:OnSucceeded(unit, _, spellID)
  if unit ~= "player" then return end
  local c = self.cast
  if not c then return end
  local G = Panoply.Gathering
  if not (G and G.SpellType and G:SpellType(num(spellID)) == c.t) then return end
  c.done = uptime()
  if c.t ~= "fish" then self:Visit(c) end
end

-- One node picked: its kind's visit, its area's visit, and the time since this spot was last picked (a return).
function Log:Visit(c)
  local L = FF.Log(true)
  if not L then return end
  local name = c.name or (c.t == "fish" and "Fishing") or c.t
  local m, x, y = C.GetPlayerPos()
  local n = L.nodes[name] or { v = 0, d = {}, s = {} }
  n.v, n.kind = (n.v or 0) + 1, c.t
  local t = wall()
  -- The gap from the last node of any kind, counted once, so seconds a node is secs / g (not / visits)
  local last = stamp(L.nodeAt)
  if last and t - last < Log.PACE_GAP * 2 then n.secs, n.g = (n.secs or 0) + (t - last), (n.g or 0) + 1 end
  L.nodeAt = t
  n.lastAt = t
  if m then n.map, n.x, n.y = m, x, y end
  L.nodes[name] = n
  if FF.Session then FF.Session:Node(name) end
  if not m then return end
  local key = Log.AreaKey(m, x, y)
  local a = L.areas[key] or { v = 0, r = {}, picks = {}, map = m }
  a.v = (a.v or 0) + 1
  for i = #a.picks, 1, -1 do
    local p = a.picks[i]
    if dist(m, p[1], p[2], x, y) <= Log.MERGE_YARDS then
      local was = stamp(p[3])
      if was then
        a.r[#a.r + 1] = math.floor(t - was + 0.5)
        while #a.r > Log.RETURNS do table.remove(a.r, 1) end
      end
      table.remove(a.picks, i)
      break
    end
  end
  a.picks[#a.picks + 1] = { x, y, t }
  while #a.picks > Log.PICKS do table.remove(a.picks, 1) end
  L.areas[key] = a
end

-- How long a spot in this area takes to come back, from the player's own returns: the middle value after dropping the ones more than
-- three times off it (a layer change or a node taken by someone else looks like a very short or very long return). Nil with fewer
-- than three returns: not learned yet.
function FF.LearnedInterval(map, x, y)
  local L = FF.Log(false)
  local a = L and L.areas and L.areas[Log.AreaKey(map, x, y)]
  if not (a and a.r and #a.r >= 3) then return nil end
  local s = {}
  for i, v in ipairs(a.r) do if tonumber(v) and v > 0 then s[#s + 1] = v end end
  if #s < 3 then return nil end
  table.sort(s)
  local mid = s[math.floor((#s + 1) / 2)]
  local keep = {}
  for _, v in ipairs(s) do if mid > 0 and v <= mid * 3 and v >= mid / 3 then keep[#keep + 1] = v end end
  if #keep < 3 then return nil end
  return keep[math.floor((#keep + 1) / 2)]
end

-- when this spot was last picked (the wall clock, time()), or nil
function FF.LastPicked(map, x, y)
  local L = FF.Log(false)
  local a = L and L.areas and L.areas[Log.AreaKey(map, x, y)]
  for i = #(a and a.picks or {}), 1, -1 do
    local p = a.picks[i]
    if dist(map, p[1], p[2], x, y) <= Log.MERGE_YARDS then return stamp(p[3]) end
  end
  return nil
end

-------------------------------------------------------------------------------
-- Corpses (one kill each)
-------------------------------------------------------------------------------
local function corpses(L)
  if type(L.corpses) ~= "table" then L.corpses = {} end
  return L.corpses
end
local function prune(L, t)
  for g, c in pairs(corpses(L)) do
    if type(c) ~= "table" or not stamp(c.t) or t - c.t > Log.CORPSE_KEEP then L.corpses[g] = nil end
  end
end

-- one kill of npc (its corpse guid): counted once, ever -> true when it was counted now
function Log:Kill(L, npc, guid, t)
  local cs = corpses(L)
  if guid and cs[guid] then return false end
  prune(L, t)
  if guid then cs[guid] = { t = t, npc = npc } end
  local mob = L.mobs[npc] or { k = 0, d = {}, c = 0 }
  mob.k = (mob.k or 0) + 1
  local pace = L.pace[npc] or { n = 0, s = 0 }
  local last = stamp(mob.lastAt)
  if last and t - last <= Log.PACE_GAP then pace.n, pace.s = pace.n + 1, pace.s + (t - last) end
  L.pace[npc] = pace
  mob.lastAt = t
  L.mobs[npc] = mob
  if FF.Session then FF.Session:Kill(npc) end
  return true
end

-- the combat log: the player's (or pet's) killing blow on a creature is a kill, looted or not
function Log:OnCombatLog()
  local info = _G.CombatLogGetCurrentEventInfo
  if type(info) ~= "function" then return end
  local ok, _, sub, _, srcGUID, _, _, _, destGUID = pcall(info)
  if not ok or str(sub) ~= "PARTY_KILL" then return end
  self:OnKillBlow(srcGUID, destGUID)
end

-- Combat-log fix: the one check of a killing blow, from the combat log (Classic Era) or WoW Forever's PARTY_KILL
-- event (attacker GUID, target GUID). A GUID the client keeps secret or that names no creature counts nothing (Log.NpcOfGuid: nil);
-- the corpse still counts as a kill when it is looted (the loot window's own rule).
function Log:OnKillBlow(srcGUID, destGUID)
  local src = str(srcGUID)
  if not src then return end
  local okP, me = ask(_G.UnitGUID, "player")
  local okT, pet = ask(_G.UnitGUID, "pet")
  me, pet = okP and str(me) or nil, okT and str(pet) or nil
  if src ~= me and (not pet or src ~= pet) then return end
  local dest = str(destGUID)
  local npc = Log.NpcOfGuid(dest)
  if not npc then return end
  local L = FF.Log(true)
  if not L then return end
  self:Kill(L, npc, dest, wall())
end

-------------------------------------------------------------------------------
-- Loot windows
-------------------------------------------------------------------------------
local function scarce(name, quality)
  local PF = Panoply.ProfForever
  for _, n in ipairs(PF and PF.SCARCE or {}) do if n == name then return true end end
  return (quality or 0) >= 2
end

-- the sources of one slot: { { npc, qty, guid } } | nil (none readable; one unreadable source makes the whole slot unreadable)
local function slotSources(i, qty)
  if type(_G.GetLootSourceInfo) ~= "function" then return nil end
  local res = { pcall(_G.GetLootSourceInfo, i) }
  if not res[1] then return nil end
  local src = {}
  for k = 2, #res, 2 do
    local npc = Log.NpcOfGuid(res[k])
    local q = num(res[k + 1])
    if npc then src[#src + 1] = { npc = npc, qty = q or qty, guid = str(res[k]) } else return nil end
  end
  return #src > 0 and src or nil
end

-- the loot slots: { [i] = { item, qty, name, quality, coin, sources = { { npc, qty, guid } } | nil } } (by slot number) and the count
function Log.ReadLoot()
  local okN, n = ask(_G.GetNumLootItems)
  n = okN and num(n) or 0
  local out = {}
  for i = 1, math.min(n, 30) do
    local ok, _, name, qty, _, quality, locked = ask(_G.GetLootSlotInfo, i)
    local okL, link = ask(_G.GetLootSlotLink, i)
    local item = okL and str(link) and tonumber(str(link):match("item:(%d+)")) or nil
    qty = ok and num(qty) or nil
    local okT, kind = ask(_G.GetLootSlotType, i)
    kind = okT and num(kind) or nil
    if item and qty and qty > 0 then
      out[i] = { item = item, qty = qty, name = ok and str(name) or nil, quality = ok and num(quality) or nil, sources = slotSources(i, qty),
        locked = ok and R(locked) == true or nil }
    elseif kind == 2 then   -- LOOT_SLOT_MONEY: the coin comes through PLAYER_MONEY; the slot still names its corpse
      out[i] = { coin = true, sources = slotSources(i, 0) }
    end
  end
  return out, n
end

function Log:OnLootOpened()
  self.lootOpen = true
  self.moneyAtOpen = C.MoneyKnown and C.MoneyKnown() or nil
  local slots = Log.ReadLoot()
  local L = FF.Log(true)
  if not L then return end
  local c = self.cast
  local gather = c and c.done and uptime() - c.done <= Log.WINDOW
  local fishing = _G.IsFishingLoot and select(2, ask(_G.IsFishingLoot))
  self.cast = nil
  local w = { slots = slots, mobs = {}, corpses = {} }
  self.window = w
  if gather or fishing then
    local name = (gather and (c.name or c.t)) or "Fishing"
    if fishing and not gather then self:Visit({ t = "fish", name = "Fishing" }) end
    local node = L.nodes[name] or { v = 0, d = {}, s = {}, kind = fishing and "fish" or (c and c.t) }
    node.d, node.s = node.d or {}, node.s or {}
    L.nodes[name] = node
    w.node = name
    return
  end
  local t = wall()
  local m, x, y = C.GetPlayerPos()
  local cs = corpses(L)
  for _, s in pairs(slots) do
    if s.sources then
      for _, src in ipairs(s.sources) do
        local guid = src.guid
        if guid and not w.corpses[guid] then
          local known = cs[guid]
          -- a corpse already emptied that opens again: a profession's window on it (skinning), not the mob's loot
          w.corpses[guid] = { npc = src.npc, second = known and known.looted and (known.left or 0) == 0 or false }
          if not known then self:Kill(L, src.npc, guid, t) end
        end
        local mob = L.mobs[src.npc] or { k = 0, d = {}, c = 0 }
        if m then mob.map, mob.x, mob.y = m, x, y end
        L.mobs[src.npc] = mob
        w.mobs[src.npc] = true
      end
    elseif not s.coin then
      w.loose = true
    end
  end
  if w.loose then L.loose.n = (L.loose.n or 0) + 1 end
end

-- one slot taken: what it held counts now (the game cleared it, so it is in the bags)
function Log:OnSlotCleared(i)
  local w = self.window
  local late = false
  if not w and self.lastWindow and uptime() - (self.lastWindow.closedAt or 0) <= Log.LATE then w, late = self.lastWindow, true end
  i = num(i)
  local s = w and i and w.slots[i]
  if not s or s.done then return end
  s.done = true
  if late then   -- a slot cleared just after the window closed (auto-loot can send it so): its corpse has one slot fewer left
    local L0 = FF.Log(false)
    for _, src in ipairs(s.sources or {}) do
      local rec = L0 and L0.corpses and src.guid and L0.corpses[src.guid]
      if rec and (rec.left or 0) > 0 then rec.left = rec.left - 1 end
    end
  end
  if s.coin then return end   -- coin is counted from the money (OnMoney)
  local L = FF.Log(true)
  if not L then return end
  if w.node then
    local node = L.nodes[w.node]
    node.d[s.item] = (node.d[s.item] or 0) + s.qty
    if scarce(s.name, s.quality) then node.s[s.item] = (node.s[s.item] or 0) + s.qty end
    if FF.Session then FF.Session:Loot(s.item, s.qty) end
    return
  end
  if s.sources then
    for _, src in ipairs(s.sources) do
      local mob = L.mobs[src.npc] or { k = 0, d = {}, c = 0 }
      local corpse = src.guid and w.corpses[src.guid]
      if corpse and corpse.second then
        mob.skin = mob.skin or {}
        mob.skin[s.item] = (mob.skin[s.item] or 0) + (src.qty or s.qty)
      else
        mob.d = mob.d or {}
        mob.d[s.item] = (mob.d[s.item] or 0) + (src.qty or s.qty)
      end
      L.mobs[src.npc] = mob
    end
  else
    L.loose.d = L.loose.d or {}
    L.loose.d[s.item] = (L.loose.d[s.item] or 0) + s.qty
  end
  if s.locked then   -- (rolled for, or another player's: the haul waits for the game's "You receive" line, Log:OnChatLoot)
    self.pending = self.pending or {}
    self.pending[#self.pending + 1] = { item = s.item, qty = s.qty, t = uptime() }
    return
  end
  if FF.Session then FF.Session:Loot(s.item, s.qty) end
end

-- the game's own "You receive loot: [item]" line (the player's, in the client's language) -> item id, quantity | nil
local selfPatterns
local function toPattern(f)
  local p = f:gsub("%%%d?%$?s", "\001"):gsub("%%%d?%$?d", "\002")
  p = p:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  return "^" .. p:gsub("\001", "(.+)"):gsub("\002", "(%%d+)") .. "$"
end
function Log.SelfLoot(msg)
  msg = str(msg)
  if not msg then return nil end
  if not selfPatterns then
    selfPatterns = {}
    for _, key in ipairs(Log.SELF_LOOT) do
      local f = rawget(_G, key)
      if type(f) ~= "string" then f = Log.SELF_LOOT_EN[key] end
      selfPatterns[#selfPatterns + 1] = toPattern(f)
    end
  end
  for _, pat in ipairs(selfPatterns) do
    local link, n = msg:match(pat)
    local id = link and tonumber(link:match("item:(%d+)"))
    if id then return id, tonumber(n) or 1 end
  end
  return nil
end
-- a waiting rolled item that reached the player's bags: counted for the farm now; the ones nobody claimed in ROLL_WAIT are dropped
function Log:OnChatLoot(msg)
  local list = self.pending
  if not (list and #list > 0) then return end
  local now = uptime()
  for i = #list, 1, -1 do if now - (list[i].t or 0) > Log.ROLL_WAIT then table.remove(list, i) end end
  local id, n = Log.SelfLoot(msg)
  if not id then return end
  for i, p in ipairs(list) do
    if p.item == id then
      table.remove(list, i)
      if FF.Session then FF.Session:Loot(id, n or p.qty) end
      return true
    end
  end
end

-- coin: what the money grew by while the window was open goes to the window's one mob, else to `loose`
function Log:OnMoney()
  local lw = self.lastWindow
  if not self.lootOpen and not (lw and uptime() - (lw.closedAt or 0) <= Log.LATE) then return end
  local m = C.MoneyKnown and C.MoneyKnown() or nil
  local before = self.moneyAtOpen
  if not (m and before) then return end
  local gain = m - before
  self.moneyAtOpen = m
  if gain <= 0 then return end
  local L = FF.Log(true)
  if not L then return end
  local w = self.window or self.lastWindow or { mobs = {} }
  local only
  for npc in pairs(w.mobs) do if only == nil then only = npc else only = false end end
  if only then L.mobs[only].c = (L.mobs[only].c or 0) + gain
  else L.loose.c = (L.loose.c or 0) + gain end
  if FF.Session then FF.Session:Coin(gain) end
end

-- the window closes: each corpse keeps how many of its slots were left in it (none left: emptied)
function Log:OnLootClosed()
  local w = self.window
  self.lootOpen, self.window = false, nil
  if w then w.closedAt = uptime() end
  self.lastWindow = w   -- slot and money events that arrive just after the close (Log.LATE) still count, once
  if not (w and w.corpses) then return end
  local L = FF.Log(false)
  local cs = L and corpses(L)
  if not cs then return end
  for guid in pairs(w.corpses) do
    local left = 0
    for _, s in pairs(w.slots) do
      if not s.done then
        for _, src in ipairs(s.sources or {}) do if src.guid == guid then left = left + 1 end end
      end
    end
    local rec = cs[guid] or { t = wall(), npc = w.corpses[guid].npc }
    rec.looted, rec.left = true, left
    cs[guid] = rec
  end
end

-------------------------------------------------------------------------------
-- Dungeon entries
-------------------------------------------------------------------------------
function Log:OnWorld()
  local okI, inside, kind = ask(_G.IsInInstance)
  inside, kind = okI and R(inside), okI and str(kind)
  if not (inside and (kind == "party" or kind == "raid")) then self.inside = nil return end
  local okN, name = ask(_G.GetInstanceInfo)
  name = okN and str(name) or nil
  if not name or self.inside == name then return end
  self.inside = name
  local L = FF.Log(true)
  if not L then return end
  local list = L.dungeons[name] or {}
  list[#list + 1] = wall()
  while #list > Log.ENTRIES do table.remove(list, 1) end
  L.dungeons[name] = list
  if FF.Session then FF.Session:Entered(name) end
end

-- the entry times of the last hour, every dungeon (or one), oldest first
function FF.EntryTimes(name)
  local L = FF.Log(false)
  local t = wall()
  local out = {}
  for dn, list in pairs(L and L.dungeons or {}) do
    if not name or dn == name then
      for _, at in ipairs(list) do if tonumber(at) and t - at < 3600 and t - at >= 0 then out[#out + 1] = at end end
    end
  end
  table.sort(out)
  return out
end

-- entries into a dungeon (or every dungeon) in the last hour
function FF.EntriesThisHour(name) return #FF.EntryTimes(name) end

-- the hourly entry limit as data (Core.lua FF.HOURLY_CAP): entries in the rolling hour, the limit, and when the limit is reached the
-- seconds until the oldest entry of the hour drops out (from the real entry times, never a guess)
function FF.EntryLimit()
  local times = FF.EntryTimes(nil)
  local cap = FF.HOURLY_CAP
  local out = { n = #times, cap = cap }
  if cap and #times >= cap then
    local oldest = times[#times - cap + 1]
    out.wait = math.max(0, 3600 - (wall() - oldest))
  end
  return out
end

Panoply:On("UNIT_SPELLCAST_SENT", function(_, ...) Log:OnSent(...) end)
Panoply:On("UNIT_SPELLCAST_SUCCEEDED", function(_, ...) Log:OnSucceeded(...) end)
Panoply:On("LOOT_OPENED", function() Log:OnLootOpened() end)
Panoply:On("LOOT_SLOT_CLEARED", function(_, slot) Log:OnSlotCleared(slot) end)
Panoply:On("LOOT_CLOSED", function() Log:OnLootClosed() end)
Panoply:On("CHAT_MSG_LOOT", function(_, msg) Log:OnChatLoot(msg) end)
Panoply:On("PLAYER_MONEY", function() Log:OnMoney() end)
Panoply:On("PLAYER_ENTERING_WORLD", function() Log:OnWorld() end)
Panoply:On("ZONE_CHANGED_NEW_AREA", function() Log:OnWorld() end)
-- Combat-log fix: the combat log only where the game lets an add-on read it (Compat.OnCombatLog: never on WoW
-- Forever, where registering it raised the "blocked from an action" pop-up). On WoW Forever the killing blow comes from PARTY_KILL (attacker
-- GUID, target GUID), into the same check. UNIT_DIED carries no attacker, so it cannot say whose kill it was: the death watch
-- (Compat.WatchDeaths) uses it, this log does not.
if not C.OnCombatLog(function() Log:OnCombatLog() end) then
  Panoply:On("PARTY_KILL", function(_, attacker, target) Log:OnKillBlow(attacker, target) end)
end
