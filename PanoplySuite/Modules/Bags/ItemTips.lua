-- Item tips (0.9.9.8.1): the game's own tooltip lines of the items this account holds, saved as text so the companion app's
-- Muster page can show an item's details when its icon is pointed at. The app has no item data of its own, and nothing is made
-- up here: only what the game's tooltip says is saved, line by line. A line the game hides from add-ons is left out, never guessed.
--
-- Saved in the account file (a NEW key; nothing else is renamed or moved):
--   PanoplySuiteDB.itemTips = { v = 1, items = { [itemID] = { d = day, more = true, "line", { "left", "right" }, ... } } }
--     d     the day the lines were read (days since 1970); they are read again when the item is still held 30 days later
--     more  present when the game shows more than is saved here (a line was hidden from add-ons, or the caps below cut it)
--     line  the line's text. A line with words at its right edge too ("Main Hand" ... "Sword") is { left, right }.
--           A line the game draws in a colour other than white starts with the game's own colour code, |cffRRGGBB, and ends |r.
--   The lines are those of the plain item ("item:<id>"): one entry an item, however many slots or characters hold it. A random
--   enchantment, or what one copy was enchanted with, is not in them.
--
-- Caps (enforced below, tested in tests/itemtips_tests.lua):
--   MAX_LINES 24 lines an item, MAX_LEFT 120 bytes a line (MAX_RIGHT 40 for the words at its right edge),
--   MAX_ITEMS 1,000 items an account, and MAX_BYTES 300,000 bytes for the whole table, counted the way the game writes its saved
--   file (Tips.Cost): about 300 KB at the very most. When either of the last two is reached, the items the character being played
--   does not hold go first, the oldest first; if every saved item is held by it, nothing more is added.
--
-- When: after the bags, the bank or the character's record were saved, a few items at a time on a timer, never in combat, and
-- never waiting for the game: an item the game has not sent yet is left without lines until the game says it has it
-- (GET_ITEM_INFO_RECEIVED) or the bags are touched again. Nothing is asked of the server. Reads tooltips only.
local ADDON, Panoply = ...
local C = Panoply.Compat
local Tips = { pending = false, waiting = false, notReady = {}, noRoom = {}, bytes = nil }
Panoply.ItemTips = Tips

Tips.VERSION = 1
Tips.MAX_ITEMS = 1000
Tips.MAX_LINES = 24
Tips.MAX_LEFT = 120
Tips.MAX_RIGHT = 40
Tips.MAX_BYTES = 300000
Tips.KEEP_DAYS = 30
Tips.BATCH = 8        -- items read in one pass
Tips.DELAY = 1.0      -- seconds after a save before the first pass
Tips.PAUSE = 0.25     -- seconds between passes
Tips.SCAN_NAME = "PanoplySuiteItemTipScan"

local function day() return math.floor(((time and time()) or 0) / 86400) end

function Tips:Enabled()
  local S = Panoply.Inventory
  return Panoply.db ~= nil and S ~= nil and S.Enabled ~= nil and S:Enabled() or false
end

-- The saved table; made when create is true. A table a NEWER version wrote (v above ours) is never written to.
function Tips:Data(create)
  local db = Panoply.db
  if not db then return nil end
  local t = db.itemTips
  if type(t) ~= "table" then
    if not create then return nil end
    t = { v = Tips.VERSION, items = {} }
    db.itemTips = t
  end
  if type(t.v) == "number" and t.v > Tips.VERSION then return nil end
  if type(t.items) ~= "table" then t.items = {} end
  t.v = Tips.VERSION
  return t
end

-------------------------------------------------------------------------------
-- One line of text, cleaned and cut
-------------------------------------------------------------------------------
-- A readable string without control characters, without the game's picture codes, cut to n bytes on a whole letter.
-- nil for anything that is not readable text, or that is empty.
local function clean(v, n)
  v = C.Readable(v)
  if type(v) ~= "string" then return nil end
  local s = v:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|n", " "):gsub("%c", " ")
  s = s:gsub("^%s+", ""):gsub("%s+$", "")
  if s == "" then return nil end
  local cutShort = false
  if #s > n then
    local i = n
    while i > 0 do
      local b = s:byte(i + 1)
      if b and b >= 0x80 and b < 0xC0 then i = i - 1 else break end
    end
    s = s:sub(1, i)
    -- never end inside one of the game's codes: half a colour code ("|cff12"), or a lone "|"
    s = s:gsub("|c%x*$", function(code) return #code < 10 and "" or code end)
    s = s:gsub("|+$", function(bars) return #bars % 2 == 0 and bars or bars:sub(2) end)
    cutShort = true
  end
  if s == "" then return nil end
  return s, cutShort
end
Tips.Clean = clean

-- r, g, b (0..1) as the game's colour code; nil for white, or for numbers the game hides
local function colourCode(r, g, b)
  r, g, b = C.Readable(r), C.Readable(g), C.Readable(b)
  if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return nil end
  local function byte(x) x = math.floor(x * 255 + 0.5) if x < 0 then x = 0 elseif x > 255 then x = 255 end return x end
  local R, G, B = byte(r), byte(g), byte(b)
  if R >= 250 and G >= 250 and B >= 250 then return nil end
  return ("|cff%02x%02x%02x"):format(R, G, B)
end

-- { left =, right =, r =, g =, b = } rows as the game gave them -> the entry to save, or nil when there is nothing to save
function Tips.Entry(rows, hidden)
  local e = { d = day() }
  local more = hidden and true or false
  for _, row in ipairs(rows) do
    if #e >= Tips.MAX_LINES then more = true break end
    local left, cutL = clean(row.left, Tips.MAX_LEFT)
    local right, cutR = clean(row.right, Tips.MAX_RIGHT)
    if cutL or cutR then more = true end
    if left then
      -- the line's own colour, unless its text starts with a colour code of its own
      if left:sub(1, 2) ~= "|c" then
        local code = colourCode(row.r, row.g, row.b)
        if code then left = code .. left .. "|r" end
      end
      e[#e + 1] = right and { left, right } or left
    elseif right then
      e[#e + 1] = { "", right }
    elseif row.left ~= nil and C.Readable(row.left) == nil then
      more = true   -- the game hid this line from add-ons: it is left out and the entry says there is more, never a guess
    end
  end
  if #e == 0 then return nil end
  if more then e.more = true end
  return e
end

-------------------------------------------------------------------------------
-- Asking the game
-------------------------------------------------------------------------------
-- The game's "still loading" line: such a tooltip is not the item's yet
local function loading(text)
  local wait = _G.RETRIEVING_ITEM_INFO
  return type(text) == "string" and type(wait) == "string" and wait ~= "" and text == wait
end

-- WoW Forever (and Classic 1.15): C_TooltipInfo hands the lines over as data. rows, hidden; nil when the game gave nothing.
local function fromTooltipInfo(itemID)
  local T = _G.C_TooltipInfo
  if type(T) ~= "table" or type(T.GetItemByID) ~= "function" then return nil end
  local ok, data = pcall(T.GetItemByID, itemID)
  if not ok or type(data) ~= "table" then return nil end
  local U = _G.TooltipUtil
  if type(U) == "table" and type(U.SurfaceArgs) == "function" then pcall(U.SurfaceArgs, data) end
  if type(data.lines) ~= "table" then return nil end
  local rows, hidden = {}, false
  for i = 1, #data.lines do
    local line = data.lines[i]
    if type(line) == "table" then
      if U and type(U.SurfaceArgs) == "function" then pcall(U.SurfaceArgs, line) end
      local row = { left = line.leftText, right = line.rightText }
      local col = line.leftColor
      if type(col) == "table" then row.r, row.g, row.b = col.r, col.g, col.b end
      if row.left ~= nil and C.Readable(row.left) == nil then hidden = true end
      rows[#rows + 1] = row
    end
  end
  return rows, hidden
end

-- Any client: a tooltip of our own that is never shown, asked for the plain item. rows, hidden; nil when it could not be asked.
function Tips.ScanTooltip()
  if Tips.scan ~= nil then return Tips.scan or nil end
  local ok, tip = pcall(CreateFrame, "GameTooltip", Tips.SCAN_NAME, nil, "GameTooltipTemplate")
  if ok and type(tip) == "table" and type(tip.SetHyperlink) == "function" and type(tip.NumLines) == "function" then Tips.scan = tip else Tips.scan = false end
  return Tips.scan or nil
end
local function fromScan(itemID)
  local tip = Tips.ScanTooltip()
  if not tip then return nil end
  if type(tip.SetOwner) == "function" then pcall(tip.SetOwner, tip, _G.WorldFrame or _G.UIParent, "ANCHOR_NONE") end
  if type(tip.ClearLines) == "function" then pcall(tip.ClearLines, tip) end
  if not pcall(tip.SetHyperlink, tip, "item:" .. itemID) then return nil end
  local okN, n = pcall(tip.NumLines, tip)
  n = okN and tonumber(C.Readable(n)) or 0
  local rows, hidden = {}, false
  for i = 1, n do
    local L, Rt = _G[Tips.SCAN_NAME .. "TextLeft" .. i], _G[Tips.SCAN_NAME .. "TextRight" .. i]
    local row = {}
    if type(L) == "table" and type(L.GetText) == "function" then
      local ok, text = pcall(L.GetText, L)
      if ok then row.left = text end
      if type(L.GetTextColor) == "function" then
        local okC, r, g, b = pcall(L.GetTextColor, L)
        if okC then row.r, row.g, row.b = r, g, b end
      end
    end
    if type(Rt) == "table" and type(Rt.GetText) == "function" and (type(Rt.IsShown) ~= "function" or Rt:IsShown()) then
      local ok, text = pcall(Rt.GetText, Rt)
      if ok then row.right = text end
    end
    if row.left ~= nil and C.Readable(row.left) == nil then hidden = true end
    rows[#rows + 1] = row
  end
  if type(tip.Hide) == "function" then pcall(tip.Hide, tip) end
  return rows, hidden
end

-- The entry to save for one item, or nil: the game has not sent the item yet, or gave no line that can be read.
function Tips.Read(itemID)
  if type(itemID) ~= "number" or itemID <= 0 then return nil end
  local cached = _G.C_Item and _G.C_Item.IsItemDataCachedByID
  if type(cached) == "function" then
    local ok, yes = pcall(cached, itemID)
    if ok and C.Readable(yes) == false then return nil end   -- not sent yet: nothing is asked of the server here
  end
  local rows, hidden = fromTooltipInfo(itemID)
  if not rows or #rows == 0 then rows, hidden = fromScan(itemID) end
  if not rows or #rows == 0 then return nil end
  local first = C.Readable(rows[1].left)
  if loading(first) then return nil end
  return Tips.Entry(rows, hidden)
end

-------------------------------------------------------------------------------
-- How big an entry is in the saved file, and the caps
-------------------------------------------------------------------------------
-- Counted the way the game writes a saved file: each line on a row of its own ("text", -- [n]), a quote or backslash in the
-- text written with a backslash before it, the entry's own rows ([id] = {, ["d"] = n, }, and ["more"] = true, when set).
local function textCost(s)
  local _, escapes = s:gsub('["\\]', "")
  return #s + escapes
end
function Tips.Cost(e)
  local n = 50
  if e.more then n = n + 18 end
  for i = 1, #e do
    local line = e[i]
    if type(line) == "table" then n = n + textCost(tostring(line[1] or "")) + textCost(tostring(line[2] or "")) + 40
    else n = n + textCost(tostring(line)) + 14 end
  end
  return n
end

function Tips:Count()
  local data = self:Data()
  local n = 0
  for _ in pairs(data and data.items or {}) do n = n + 1 end
  return n
end

function Tips:Bytes()
  if self.bytes and self.bytesOf == (Panoply.db and Panoply.db.itemTips) then return self.bytes end
  local data = self:Data()
  local n = 0
  for _, e in pairs(data and data.items or {}) do if type(e) == "table" then n = n + Tips.Cost(e) end end
  self.bytes, self.bytesOf = n, Panoply.db and Panoply.db.itemTips
  return n
end

-- Every item this character holds or wears now, as the saved bags, bank, gear and mail say: { [itemID] = true }
function Tips:Held()
  local held = {}
  local S = Panoply.Inventory
  if S and S.Char then
    local ok, c = pcall(S.Char, S)
    if ok and type(c) == "table" then
      for _, where in ipairs({ "bags", "bank" }) do
        for _, bag in pairs(type(c[where]) == "table" and c[where] or {}) do
          if type(bag) == "table" then
            for slot, it in pairs(bag) do
              if type(slot) == "number" and type(it) == "table" and type(it[1]) == "number" then held[it[1]] = true end
            end
          end
        end
      end
    end
  end
  local A = Panoply.Alts
  if A and A.MineRec then
    local ok, rec = pcall(A.MineRec, A)
    if ok and type(rec) == "table" then
      for _, link in pairs(type(rec.gear) == "table" and rec.gear or {}) do
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then held[id] = true end
      end
      for id in pairs(type(rec.mail) == "table" and type(rec.mail.items) == "table" and rec.mail.items or {}) do
        id = tonumber(id)
        if id then held[id] = true end
      end
    end
  end
  return held
end

-- Makes room for an entry of `cost` bytes: saved items nobody of this session holds go first, the oldest first. false: no room.
function Tips:MakeRoom(data, cost, held)
  local count, bytes = self:Count(), self:Bytes()
  if count < Tips.MAX_ITEMS and bytes + cost <= Tips.MAX_BYTES then return true end
  local spare = {}
  for id, e in pairs(data.items) do
    if not held[id] and not self.seen[id] then spare[#spare + 1] = { id = id, d = type(e) == "table" and tonumber(e.d) or 0 } end
  end
  table.sort(spare, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.id < b.id end)
  for _, s in ipairs(spare) do
    if count < Tips.MAX_ITEMS and bytes + cost <= Tips.MAX_BYTES then break end
    local e = data.items[s.id]
    bytes = bytes - (type(e) == "table" and Tips.Cost(e) or 0)
    count = count - 1
    data.items[s.id] = nil
  end
  self.bytes = bytes
  return count < Tips.MAX_ITEMS and bytes + cost <= Tips.MAX_BYTES
end

-------------------------------------------------------------------------------
-- The passes
-------------------------------------------------------------------------------
Tips.seen = {}   -- every item a character of this session held: never dropped to make room

-- again: the bags or the bank changed, so an item the game had not sent yet is asked for once more
function Tips:Touch(again)
  if again then self.notReady = {} end
  if self.pending or not self:Enabled() then return end
  self.pending = true
  C.After(Tips.DELAY, function() Tips.pending = false Tips:Pass() end)
end

-- Reads up to BATCH items that have no lines yet (or lines older than KEEP_DAYS). Returns how many were saved.
function Tips:Pass()
  if not self:Enabled() then return 0 end
  if C.InCombat() then self.waiting = true return 0 end   -- never in a fight: PLAYER_REGEN_ENABLED starts it again
  self.waiting = false
  local saved = Panoply.db.itemTips
  if type(saved) == "table" and type(saved.v) == "number" and saved.v > Tips.VERSION then return 0 end   -- a newer version's: never written
  local data = self:Data()   -- made only when there is a first line to save
  local held, today = self:Held(), day()
  local todo = {}
  for id in pairs(held) do
    self.seen[id] = true
    local e = data and data.items[id]
    local stale = type(e) ~= "table" or (today - (tonumber(e.d) or 0)) >= Tips.KEEP_DAYS
    if stale and not self.notReady[id] and not self.noRoom[id] then todo[#todo + 1] = id end
  end
  table.sort(todo)
  local saved, done = 0, 0
  for _, id in ipairs(todo) do
    if done >= Tips.BATCH then break end
    done = done + 1
    local ok, e = pcall(Tips.Read, id)
    if ok and type(e) == "table" then
      data = data or self:Data(true)
      if not data then break end
      local old = data.items[id]
      if type(old) == "table" then self.bytes = self:Bytes() - Tips.Cost(old) data.items[id] = nil end
      local cost = Tips.Cost(e)
      if self:MakeRoom(data, cost, held) then
        data.items[id] = e
        self.bytes = self:Bytes() + cost
        saved = saved + 1
      else
        if type(old) == "table" then data.items[id] = old self.bytes = self:Bytes() + Tips.Cost(old) end   -- no room: the older lines stay
        self.noRoom[id] = true   -- the caps are reached and every saved item is still held: not tried again this session
        self.full = true
      end
    else
      self.notReady[id] = true   -- not sent yet, or nothing readable: tried again after a later save
    end
  end
  if #todo > done and not self.pending then
    self.pending = true
    C.After(Tips.PAUSE, function() Tips.pending = false Tips:Pass() end)
  end
  return saved
end

Panoply:Listen("INVENTORY_CHANGED", function(what) if what ~= "money" then Tips:Touch(true) end end)
Panoply:Listen("ALTS_CHANGED", function() Tips:Touch() end)
Panoply:On("PLAYER_REGEN_ENABLED", function() if Tips.waiting then Tips.waiting = false Tips:Touch() end end)
-- an item the game had not sent yet: asked for again when the game says it has it now, or when the bags are next touched
Panoply:On("GET_ITEM_INFO_RECEIVED", function(_, id)
  if type(id) == "number" and Tips.notReady[id] then Tips.notReady[id] = nil Tips:Touch() end
end)
Panoply:On("BAG_UPDATE_DELAYED", function() if next(Tips.notReady) then Tips:Touch(true) end end)
