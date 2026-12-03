-- Bag categories.
-- What each bag, bank bag and guild bank tab is for, the color
-- that goes with it, and the mover that puts items into the bag set for their kind.
--   Settings (account)   PanoplySuiteDB.bagSettings: outlines, slotColors, autoPlace, bankWindow, guildBankWindow, gameFrames,
--                        layout ("blocks" | "combined"), preset ("standard" | "contrast"), colors (only the ones the player changed), custom (the player's categories)
--   Assignments (char)   PanoplySuiteCharDB.bagCategories: bags / bank / guild = { [container or tab] = category key }
-- The game's own rules come first: a quiver or an ammo pouch, a soul bag, a herb, enchanting, engineering, mining, gem or
-- leatherworking bag only takes its own items, so such a bag is only offered the categories it can hold, and nothing is ever
-- sent to a bag the game would refuse (the item's family, as the game reports it, must fit the bag's).
-- Every move is the game's own bag pick-up (C.PickupSlot: PickupContainerItem), two per item (pick up, put down in a free slot).
-- Never in combat, never while a spell waits for its target, never with something on the cursor. This file reads the inventory
-- store (Modules/Bags/Store.lua) and never changes it.
local ADDON, Panoply = ...
local C = Panoply.Compat
local Store = Panoply.Inventory
local Cats = {}
Panoply.BagCats = Cats

Cats.MAX_CUSTOM = 12
Cats.NAME_MAX = 24
Cats.POLL = 0.05      -- s between looks at the bags while the server answers
Cats.WAIT = 4         -- s: give up when the server holds a slot this long
Cats.ROUNDS = 40      -- rounds at most, then it stops
Cats.BATCH = 30       -- moves sent in one round at most
Cats.STUCK = 3        -- rounds in a row that changed nothing: then stop

-- the built-in categories, in the order every list shows them
Cats.BUILTIN = {
  { key = "any", name = "Any", tip = "Anything goes in this bag." },
  { key = "prof", name = "Profession goods", tip = "Cloth, ore, herbs, leather, recipes and other things you craft with." },
  { key = "gear", name = "Armor and weapons", tip = "Things you wear or wield." },
  { key = "consumable", name = "Consumables", tip = "Food, drink, potions, bandages, scrolls and the like." },
  { key = "ammo", name = "Ammo", tip = "Arrows and bullets." },
  { key = "quest", name = "Quest items", tip = "Items a quest needs." },
  { key = "junk", name = "Junk", tip = "Grey items a vendor buys." },
}

-- Colors. Standard: easy to tell apart on the dark window. High contrast: a set chosen to stay apart for players who do not
-- see red and green well (it leans on blue, orange, yellow and light against dark, not on red against green).
Cats.PRESETS = {
  standard = {
    any = { 0.50, 0.57, 0.68 }, prof = { 0.36, 0.80, 0.44 }, gear = { 0.36, 0.62, 1.00 }, consumable = { 0.93, 0.44, 0.74 },
    ammo = { 0.96, 0.56, 0.20 }, quest = { 0.99, 0.88, 0.30 }, junk = { 0.58, 0.48, 0.38 },
  },
  contrast = {
    any = { 0.94, 0.94, 0.94 }, prof = { 0.00, 0.62, 0.45 }, gear = { 0.34, 0.71, 0.91 }, consumable = { 0.80, 0.47, 0.65 },
    ammo = { 0.90, 0.62, 0.00 }, quest = { 0.94, 0.89, 0.26 }, junk = { 0.45, 0.45, 0.45 },
  },
}
Cats.PRESET_ORDER = { "standard", "contrast" }
Cats.PRESET_NAME = { standard = "Standard colors", contrast = "High contrast" }
-- the colors the player's own categories start with, in the order they were added
Cats.CUSTOM_COLORS = {
  standard = { { 0.30, 0.82, 0.86 }, { 0.72, 0.52, 0.98 }, { 0.92, 0.36, 0.36 }, { 0.70, 0.86, 0.30 }, { 0.86, 0.70, 0.52 }, { 0.52, 0.72, 0.60 } },
  contrast = { { 0.00, 0.45, 0.70 }, { 0.84, 0.37, 0.00 }, { 0.60, 0.80, 1.00 }, { 1.00, 0.80, 0.60 }, { 0.70, 0.55, 0.85 }, { 0.20, 0.80, 0.80 } },
}
-- the colors offered beside every category on the Bags page (the game's color picker offers the rest)
Cats.PALETTE = {
  { "Red", { 0.92, 0.36, 0.36 } }, { "Orange", { 0.96, 0.56, 0.20 } }, { "Yellow", { 0.99, 0.88, 0.30 } }, { "Green", { 0.36, 0.80, 0.44 } },
  { "Teal", { 0.30, 0.82, 0.86 } }, { "Blue", { 0.36, 0.62, 1.00 } }, { "Purple", { 0.72, 0.52, 0.98 } }, { "Pink", { 0.93, 0.44, 0.74 } },
  { "Brown", { 0.72, 0.52, 0.36 } }, { "Grey", { 0.62, 0.60, 0.58 } }, { "White", { 0.94, 0.94, 0.94 } },
}

-- How the bag and bank windows draw the bags (bagSettings.layout, one setting for both windows; the guild bank has none)
Cats.LAYOUTS = { blocks = true, combined = true }

-------------------------------------------------------------------------------
-- Saved data
-------------------------------------------------------------------------------
local function defaults() return (Panoply.defaults and Panoply.defaults.account and Panoply.defaults.account.bagSettings) or {} end
Cats.Defaults = defaults

-- the account's bag settings, every key present (a table an older save or a profile left short is filled in, never replaced)
function Cats.Settings()
  local db = Panoply.db
  if not db then
    local t = {}
    for k, v in pairs(defaults()) do if type(v) ~= "table" then t[k] = v end end
    t.colors, t.custom = {}, {}
    return t
  end
  if type(db.bagSettings) ~= "table" then db.bagSettings = {} end
  local s = db.bagSettings
  for k, v in pairs(defaults()) do if s[k] == nil and type(v) ~= "table" then s[k] = v end end
  if type(s.colors) ~= "table" then s.colors = {} end
  if type(s.custom) ~= "table" then s.custom = {} end
  if not Cats.PRESETS[s.preset] then s.preset = "standard" end
  if not Cats.LAYOUTS[s.layout] then s.layout = "blocks" end
  return s
end

-- this character's assignments
function Cats.CharData()
  local c = Panoply.cdb
  if not c then return { bags = {}, bank = {}, guild = {}, guildNames = {} } end
  if type(c.bagCategories) ~= "table" then c.bagCategories = {} end
  local d = c.bagCategories
  for _, k in ipairs({ "bags", "bank", "guild", "guildNames" }) do if type(d[k]) ~= "table" then d[k] = {} end end
  return d
end

function Cats.Get(key) return Cats.Settings()[key] end
-- the game's own bag, bank and guild bank windows are wanted (the one switch back on the Bags page)
function Cats.GameFrames() return Cats.Settings().gameFrames and true or false end
function Cats.Outlines() return Cats.Settings().outlines and true or false end
function Cats.SlotColors() return Cats.Settings().slotColors and true or false end
function Cats.BankWindow() local s = Cats.Settings() return s.bankWindow and not s.gameFrames and true or false end
function Cats.GuildBankWindow() local s = Cats.Settings() return s.guildBankWindow and not s.gameFrames and true or false end

local function changed(what, ...)
  Panoply:Fire("BAG_SETTINGS_CHANGED", what, ...)
  local B = Panoply.Bags
  if B and B.active and B.Refresh then B:Refresh() end
  local G = Panoply.GuildBank
  if G and G.Refresh then G:Refresh() end
end
Cats.Changed = changed

-- one of the on / off settings (outlines, slotColors, autoPlace, bankWindow, guildBankWindow, gameFrames)
function Cats.Set(key, value)
  local d = defaults()
  if type(d[key]) ~= "boolean" then return false end
  local s = Cats.Settings()
  value = value and true or false
  if s[key] == value then return true end
  s[key] = value
  local B = Panoply.Bags
  if B and B.ApplyFrames and (key == "gameFrames" or key == "bankWindow") then B:ApplyFrames() end
  local G = Panoply.GuildBank
  if G and G.ApplyFrames and (key == "gameFrames" or key == "guildBankWindow") then G:ApplyFrames() end
  changed(key, value)
  return true
end

-- A toggle between the blocks and one big bag where each bag's slots are highlighted: "blocks" (each bag as its own
-- block, the first view) or "combined" (one grid). A string, so it is never sent through Cats.Set, which only writes on / off.
-- outlines keeps its meaning: the captioned boxes of the block view.
function Cats.Layout() return Cats.Settings().layout == "combined" and "combined" or "blocks" end
function Cats.SetLayout(value)
  if not Cats.LAYOUTS[value] then return false end
  local s = Cats.Settings()
  if s.layout == value then return true end
  s.layout = value
  changed("layout", value)
  return true
end

-------------------------------------------------------------------------------
-- Categories: the built-in ones and the player's own
-------------------------------------------------------------------------------
local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
Cats.Trim = trim

-- every category: { key, name, tip, custom, words }
function Cats:List()
  local out = {}
  for _, c in ipairs(Cats.BUILTIN) do out[#out + 1] = c end
  for _, c in ipairs(Cats.Settings().custom) do
    if type(c) == "table" and type(c.key) == "string" and type(c.name) == "string" then
      out[#out + 1] = { key = c.key, name = c.name, words = c.words or "", custom = true,
        tip = (c.words or "") ~= "" and ("Items whose name or kind has one of these words: " .. c.words) or "No words yet: nothing is sent here by itself." }
    end
  end
  return out
end
function Cats:ByKey(key)
  for _, c in ipairs(self:List()) do if c.key == key then return c end end
  return nil
end
function Cats:Name(key) local c = self:ByKey(key) return c and c.name or "Any" end

local function nameTaken(name, except)
  local low = name:lower()
  for _, c in ipairs(Cats:List()) do if c.key ~= except and c.name:lower() == low then return true end end
  return false
end

-- the words of a custom category, tidied: lower case, no empty words, joined with ", "
function Cats.Words(text)
  local out, seen = {}, {}
  for w in tostring(text or ""):gmatch("[^,;]+") do
    w = trim(w):lower()
    if w ~= "" and not seen[w] then seen[w] = true out[#out + 1] = w end
  end
  return out
end

-- A new category of the player's own. Returns its key, or nil and what to tell the player.
function Cats:AddCustom(name, words)
  name = trim(name)
  if name == "" then return nil, "Give the category a name first." end
  if #name > Cats.NAME_MAX then return nil, ("Keep the name to %d letters or fewer."):format(Cats.NAME_MAX) end
  if name:find("|", 1, true) then return nil, "The name cannot have the | sign in it." end
  if nameTaken(name) then return nil, "There is already a category with that name." end
  local s = Cats.Settings()
  if #s.custom >= Cats.MAX_CUSTOM then return nil, ("You can add up to %d categories of your own."):format(Cats.MAX_CUSTOM) end
  s.customSeq = (tonumber(s.customSeq) or 0) + 1
  local key = "c" .. s.customSeq
  s.custom[#s.custom + 1] = { key = key, name = name, words = table.concat(Cats.Words(words), ", ") }
  changed("custom", key)
  return key
end

function Cats:EditCustom(key, name, words)
  local s = Cats.Settings()
  for _, c in ipairs(s.custom) do
    if c.key == key then
      if name ~= nil then
        name = trim(name)
        if name == "" then return false, "Give the category a name first." end
        if #name > Cats.NAME_MAX then return false, ("Keep the name to %d letters or fewer."):format(Cats.NAME_MAX) end
        if name:find("|", 1, true) then return false, "The name cannot have the | sign in it." end
        if nameTaken(name, key) then return false, "There is already a category with that name." end
        c.name = name
      end
      if words ~= nil then c.words = table.concat(Cats.Words(words), ", ") end
      changed("custom", key)
      return true
    end
  end
  return false, "That category is gone."
end

-- Takes one of the player's categories away. A bag that had it goes back to what it would be without a choice.
function Cats:RemoveCustom(key)
  local s = Cats.Settings()
  for i, c in ipairs(s.custom) do
    if c.key == key then
      table.remove(s.custom, i)
      s.colors[key] = nil
      local d = Cats.CharData()
      for _, kind in ipairs({ "bags", "bank", "guild" }) do
        for bag, k in pairs(d[kind]) do if k == key then d[kind][bag] = nil end end
      end
      changed("custom", key)
      return true
    end
  end
  return false
end

-------------------------------------------------------------------------------
-- Colors
-------------------------------------------------------------------------------
local function rgb(c)
  if type(c) ~= "table" then return nil end
  local r, g, b = tonumber(c[1]), tonumber(c[2]), tonumber(c[3])
  if not (r and g and b) then return nil end
  local function cl(v) return math.max(0, math.min(1, v)) end
  return { cl(r), cl(g), cl(b) }
end

-- the color a category has without the player's own choice, in the preset in use
function Cats:DefaultColor(key, preset)
  local s = Cats.Settings()
  preset = Cats.PRESETS[preset or s.preset] and (preset or s.preset) or "standard"
  local p = Cats.PRESETS[preset]
  if p[key] then return p[key] end
  local list = Cats.CUSTOM_COLORS[preset]
  for i, c in ipairs(s.custom) do if c.key == key then return list[(i - 1) % #list + 1] end end
  return p.any
end
function Cats:Color(key)
  local mine = rgb(Cats.Settings().colors[key])
  return mine or self:DefaultColor(key)
end
function Cats:SetColor(key, r, g, b)
  if not self:ByKey(key) then return false end
  local c = rgb({ r, g, b })
  if not c then return false end
  Cats.Settings().colors[key] = c
  changed("color", key)
  return true
end
function Cats:ResetColor(key)
  Cats.Settings().colors[key] = nil
  changed("color", key)
end
-- a whole set of colors at once: the player's own choices are dropped, so every category wears the set's color
function Cats:SetPreset(name)
  if not Cats.PRESETS[name] then return false end
  local s = Cats.Settings()
  s.preset = name
  s.colors = {}
  changed("preset", name)
  return true
end
-- has the player changed this category's color from the set in use?
function Cats:ColorChanged(key) return rgb(Cats.Settings().colors[key]) ~= nil end

-- Everything back as it first was: the settings, the colors, the player's categories and this character's choices per bag.
function Cats:ResetAll()
  local db = Panoply.db
  if db then
    db.bagSettings = {}
    Cats.Settings()
  end
  if Panoply.cdb then Panoply.cdb.bagCategories = nil end
  Cats.CharData()
  local B = Panoply.Bags
  if B and B.ApplyFrames then B:ApplyFrames() end
  local G = Panoply.GuildBank
  if G and G.ApplyFrames then G:ApplyFrames() end
  changed("reset")
  return true
end

-------------------------------------------------------------------------------
-- Bags: what each one is and what it may hold
-------------------------------------------------------------------------------
-- the category a specialty bag's family goes with (nil: only its own items, no category of ours)
Cats.FAMILY_CAT = { [1] = "ammo", [2] = "ammo", [8] = "prof", [32] = "prof", [64] = "prof", [128] = "prof", [512] = "prof", [1024] = "prof" }
local function hasBit(v, b) return v and b and (v % (b * 2)) >= b end
local function shareBit(a, b)
  if type(a) ~= "number" or type(b) ~= "number" or a <= 0 or b <= 0 then return false end
  local bit = 1
  for _ = 1, 24 do
    if hasBit(a, bit) and hasBit(b, bit) then return true end
    bit = bit * 2
  end
  return false
end
Cats.ShareBit = shareBit
function Cats.FamilyCategory(family)
  if type(family) ~= "number" or family == 0 then return nil end
  for bit, cat in pairs(Cats.FAMILY_CAT) do if hasBit(family, bit) then return cat end end
  return nil
end

function Cats.IDs(kind) return kind == "bank" and C.BankIDs() or C.BagIDs() end
-- the reagent bag's slot, where the game has one: it only takes crafting reagents
function Cats.IsReagentBag(bag)
  return (_G.NUM_REAGENTBAG_SLOTS or 0) > 0 and bag == (_G.NUM_BAG_SLOTS or 4) + 1
end
local function isLive(kind) return kind == "bags" or (kind == "bank" and Store.atBank) and true or false end
Cats.IsLive = isLive

-- size and family of a container: live where the game can be asked (your bags; the bank at a banker), else the saved copy
function Cats:Info(kind, bag)
  if kind == "guild" then return 98, 0 end
  if isLive(kind) then return C.NumSlots(bag) or 0, C.BagFamily(bag) or 0 end
  local saved = Store:Char()[kind == "bank" and "bank" or "bags"]
  local t = saved and saved[bag]
  return t and t.size or 0, t and t.family or 0
end

-- the bag's name as the windows and the Bags page say it
function Cats:BagName(kind, bag)
  if kind == "guild" then
    local n = Cats.CharData().guildNames[bag]
    return (type(n) == "string" and n ~= "") and n or ("Tab " .. tostring(bag))
  end
  if kind == "bank" then
    if bag == (_G.BANK_CONTAINER or -1) then return "Bank" end
    local idx = C.BankBagIndex(bag)
    if idx then return "Bank bag " .. idx end
    for i, id in ipairs(C.BankIDs()) do if id == bag then return "Bank tab " .. (i - 1) end end
    return "Bank bag"
  end
  if bag == 0 then return "Backpack" end
  if Cats.IsReagentBag(bag) then return "Reagent bag" end
  return "Bag " .. tostring(bag)
end

-- The categories this bag may be given. An ordinary bag: all of them. A specialty bag: Any (whatever the game lets in), and the
-- one category its kind goes with (Ammo for a quiver or an ammo pouch, Profession goods for a herb, enchanting, engineering,
-- mining, gem or leatherworking bag). The reagent bag: Any and Profession goods.
function Cats:Allowed(kind, bag, family)
  if family == nil then local _, f = self:Info(kind, bag) family = f end
  local out = {}
  if kind ~= "guild" and Cats.IsReagentBag(bag) then return { "any", "prof" } end
  if (family or 0) ~= 0 then
    out[1] = "any"
    local cat = Cats.FamilyCategory(family)
    if cat then out[2] = cat end
    return out
  end
  for _, c in ipairs(self:List()) do out[#out + 1] = c.key end
  return out
end
function Cats:IsAllowed(kind, bag, key, family)
  for _, k in ipairs(self:Allowed(kind, bag, family)) do if k == key then return true end end
  return false
end

-- what a bag is without the player's choice: a specialty bag is for its own kind, every other bag is Any
function Cats:DefaultFor(kind, bag, family)
  if family == nil then local _, f = self:Info(kind, bag) family = f end
  if kind ~= "guild" and Cats.IsReagentBag(bag) then return "prof" end
  return Cats.FamilyCategory(family) or "any"
end

-- the bag's category: the player's choice while the bag can still hold it, else what it is by itself
function Cats:Of(kind, bag, family)
  if family == nil then local _, f = self:Info(kind, bag) family = f end
  local k = Cats.CharData()[kind] and Cats.CharData()[kind][bag]
  if k and self:IsAllowed(kind, bag, k, family) then return k end
  return self:DefaultFor(kind, bag, family)
end

-- The player's choice for a bag. Returns true, or false and why (a category this bag cannot hold is never saved).
function Cats:Assign(kind, bag, key)
  if not (kind == "bags" or kind == "bank" or kind == "guild") or bag == nil then return false, "There is no such bag." end
  if not self:ByKey(key) then return false, "There is no such category." end
  local _, family = self:Info(kind, bag)
  if not self:IsAllowed(kind, bag, key, family) then
    return false, ("%s cannot hold %s: the game only lets its own kind of item in."):format(self:BagName(kind, bag), self:Name(key))
  end
  local d = Cats.CharData()[kind]
  d[bag] = (key ~= self:DefaultFor(kind, bag, family)) and key or nil
  changed("assign", kind, bag)
  return true
end

-- Has the player set a bag of this window for something? Then Sort and auto-place follow the categories. A specialty bag that
-- is only what it is by itself (a quiver is Ammo, a herb bag Profession goods) does not count: with no choice made, Sort is the
-- sort it always was.
function Cats:InUse(kind)
  local mine = Cats.CharData()[kind] or {}
  for _, bag in ipairs(Cats.IDs(kind)) do
    if mine[bag] ~= nil then
      local size, family = self:Info(kind, bag)
      if size > 0 and self:Of(kind, bag, family) == mine[bag] then return true end
    end
  end
  return false
end

-- the rows of the Bags page: every bag that exists now, with its name, its category and what it may be given
function Cats:Rows(kind)
  local out = {}
  if kind == "guild" then
    local d = Cats.CharData()
    local n = 0
    for tab in pairs(d.guildNames) do if type(tab) == "number" and tab > n then n = tab end end
    for tab = 1, n do
      if d.guildNames[tab] then
        out[#out + 1] = { kind = kind, bag = tab, name = self:BagName(kind, tab), family = 0, cat = self:Of(kind, tab, 0), allowed = self:Allowed(kind, tab, 0) }
      end
    end
    return out
  end
  for _, bag in ipairs(Cats.IDs(kind)) do
    local size, family = self:Info(kind, bag)
    if size > 0 then
      local fam = Panoply.Bags and Panoply.Bags.Family and Panoply.Bags.Family(family) or nil
      out[#out + 1] = { kind = kind, bag = bag, size = size, family = family, familyName = fam and fam.name or nil,
        name = self:BagName(kind, bag), cat = self:Of(kind, bag, family), allowed = self:Allowed(kind, bag, family) }
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- Items: which category an item is
-------------------------------------------------------------------------------
-- the game's item classes (the numbers GetItemInfo gives): 0 consumable, 2 weapon, 4 armor, 5 reagent, 6 projectile, 7 trade
-- goods, 9 recipe, 12 quest
local CLASS_CAT = { [0] = "consumable", [2] = "gear", [4] = "gear", [5] = "prof", [6] = "ammo", [7] = "prof", [9] = "prof", [12] = "quest" }

-- e: { itemID, link, quality, quest (the game's own quest mark for the slot) }. Returns a category key, or nil for an item
-- that belongs to none (it lives in an Any bag) or that the game has not loaded yet (it is left where it is).
function Cats:Classify(e)
  if not (e and e.itemID) then return nil end
  local ii = e.ii or C.ItemInfo(e.link or e.itemID)
  if not ii then return nil end
  -- the player's own categories first, in the order they were added: a word found in the item's name or its kind
  local custom = Cats.Settings().custom
  if #custom > 0 then
    local hay = { (ii.name or ""):lower(), tostring(ii.type or ""):lower(), tostring(ii.subtype or ""):lower() }
    for _, c in ipairs(custom) do
      for _, w in ipairs(Cats.Words(c.words)) do
        for _, h in ipairs(hay) do if h ~= "" and h:find(w, 1, true) then return c.key end end
      end
    end
  end
  if e.quest or ii.classID == 12 then return "quest" end
  local q = e.quality or ii.quality
  if q == 0 then return "junk" end
  return CLASS_CAT[ii.classID or -1]
end

-- the item's bag family, as the game reports it (which specialty bags take it); nil when the game cannot say
function Cats.ItemFamily(item)
  local f = (_G.C_Item and _G.C_Item.GetItemFamily) or _G.GetItemFamily
  if not (f and item) then return nil end
  local ok, v = pcall(f, item)
  if ok and type(v) == "number" then return v end
  return nil
end
-- is the item a crafting reagent, as the game reports it (what the reagent bag takes)?
function Cats.IsReagent(item)
  local f = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
  if not (f and item) then return false end
  local r = { pcall(f, item) }
  return r[1] and r[18] == true or false   -- GetItemInfo's 17th value (r[1] is pcall's ok): isCraftingReagent
end

-- May this item be sent to this bag? An ordinary bag takes anything. A specialty bag only when the game says the item is of
-- its family; the reagent bag only a crafting reagent. When the game cannot say, the answer is no: nothing is tried.
function Cats:CanHold(bag, family, item)
  if Cats.IsReagentBag(bag) then return Cats.IsReagent(item) end
  if (family or 0) == 0 then return true end
  return shareBit(Cats.ItemFamily(item), family)
end

-------------------------------------------------------------------------------
-- The plan: which items go where
-------------------------------------------------------------------------------
-- Returns moves ({ from = { bag, slot }, to = { bag, slot }, itemID, cat }) and whether an item that should move is still held by
-- the server (locked). Rules, in plain words:
--   * an item in a bag set for another kind leaves it: to a bag set for its own kind, else to an Any bag;
--   * an item in an Any bag goes to a bag set for its kind when there is one with room;
--   * items in a specialty bag stay (the game put them there); a specialty bag only receives what the game lets in;
--   * only free slots are used (nothing is swapped), each one once a round;
--   * while the server still holds any slot of these bags (an item being moved shows as locked) nothing is planned: the round waits.
function Cats:Plan(kind)
  local moves, held = {}, false
  if not isLive(kind) then return moves, held end
  local cons, hasCat = {}, {}
  for _, bag in ipairs(Cats.IDs(kind)) do
    local size = C.NumSlots(bag) or 0
    if size > 0 then
      local family = C.BagFamily(bag) or 0
      local con = { bag = bag, family = family, restricted = family ~= 0 or Cats.IsReagentBag(bag), cat = self:Of(kind, bag, family), free = {}, items = {} }
      for slot = 1, size do
        local i = C.SlotInfo(bag, slot)
        if i and i.itemID then
          con.items[#con.items + 1] = { slot = slot, info = i }
          if i.locked then held = true end
        else con.free[#con.free + 1] = slot end
      end
      cons[#cons + 1] = con
      if con.cat ~= "any" then hasCat[con.cat] = true end
    end
  end
  if held then return moves, held end
  local function dest(item, want, from, evict)
    if want then
      for _, c in ipairs(cons) do
        if c ~= from and c.cat == want and #c.free > 0 and self:CanHold(c.bag, c.family, item) then return c end
      end
    end
    if evict then
      for _, c in ipairs(cons) do if c ~= from and c.cat == "any" and not c.restricted and #c.free > 0 then return c end end
    end
    return nil
  end
  for _, con in ipairs(cons) do
    if not con.restricted then
      for _, it in ipairs(con.items) do
        if #moves >= Cats.BATCH then return moves, held end
        local i = it.info
        local want = self:Classify({ itemID = i.itemID, link = i.link, quality = i.quality, quest = (C.SlotQuest(con.bag, it.slot)) })
        local stay
        if con.cat == "any" then stay = not (want and hasCat[want]) else stay = (want == con.cat) end
        -- an item the game has not loaded yet (no category known) is never moved out of a bag
        if not stay and want == nil and not C.ItemInfo(i.link or i.itemID) then stay = true end
        if not stay then
          local d = dest(i.link or i.itemID, want, con, con.cat ~= "any")
          if d then moves[#moves + 1] = { from = { con.bag, it.slot }, to = { d.bag, table.remove(d.free, 1) }, itemID = i.itemID, cat = want } end
        end
      end
    end
  end
  return moves, held
end

local function planSig(moves)
  local t = {}
  for i, m in ipairs(moves) do t[i] = m.from[1] .. ":" .. m.from[2] .. ">" .. m.to[1] .. ":" .. m.to[2] end
  return table.concat(t, ",")
end

-- Is a tidy (Cats:Arrange) or a sort by category (Cats:Tidy) at work right now? A run that has not taken a step for a while
-- (its timer was lost) no longer counts, so one lost timer never locks Sort for the rest of the session.
Cats.STALE = 30
local function now() return (C.Now and C.Now()) or (_G.GetTime and GetTime()) or 0 end
local function fresh(s) return type(s) == "table" and (now() - (s.t or 0)) <= Cats.STALE end
function Cats:Working() return fresh(self.arranging) or fresh(self.tidying) end

-- May items be moved right now? Returns true, or false and what to tell the player.
function Cats:CanMove(kind)
  if C.InCombat() then return false, "Items cannot be moved in combat. Try again after the fight." end
  if kind == "bank" and not Store.atBank then return false, "Visit a banker to tidy your bank." end
  if C.SpellTargeting() then return false, "A spell is waiting for its target. Finish or cancel it first." end
  if C.CursorHasItem() then return false, "You are holding an item. Put it down first." end
  return true
end

-- Puts every item into the bag set for its kind. opts.quiet: say nothing when it went well; opts.done(ok, moved, why): told at
-- the end. Returns true when it started (or there was nothing to do), false and why when it may not run now.
function Cats:Arrange(kind, opts)
  kind, opts = kind or "bags", opts or {}
  local ok, why = self:CanMove(kind)
  if not ok then
    if not opts.silent then Panoply:Print(why) end
    if opts.done then opts.done(false, 0, why) end
    return false, why
  end
  -- one at a time: not while another tidy or the sorter is still at work (a second press of Sort changes nothing)
  local busyB = Panoply.Bags
  if self:Working() or (busyB and busyB.sorting) then
    if opts.done then opts.done(false, 0, "busy") end
    return false, "busy"
  end
  local s = { kind = kind, moved = 0, rounds = 0, waited = 0, stuck = 0, t = now() }
  self.arranging = s
  local function stop(good, reason)
    if Cats.arranging ~= s then return end
    Cats.arranging = nil
    local B = Panoply.Bags
    if B and B.Refresh then B:Refresh(kind) end
    if good then
      if not opts.quiet then
        Panoply:Print(s.moved == 0 and "Everything is already in its bag."
          or (s.moved == 1 and "Moved 1 item to its bag." or ("Moved %d items to their bags."):format(s.moved)))
      end
      Panoply:Fire("BAGS_ARRANGED", kind, s.moved)
    elseif reason and not opts.silent then
      Panoply:Print("Tidying stopped: " .. reason)
    end
    s.reason = reason
    if opts.done then opts.done(good and true or false, s.moved, reason) end
  end
  local function round()
    if Cats.arranging ~= s then return end
    s.t = now()
    if C.InCombat() then return stop(false, "you are in combat. Nothing more is moved; try again after the fight.") end
    if C.SpellTargeting() then return stop(false, "a spell is waiting for its target.") end
    if C.CursorHasItem() then return stop(false, "you picked up an item.") end
    if kind == "bank" and not Store.atBank then return stop(false, "the bank closed.") end
    if s.rounds >= Cats.ROUNDS then return stop(false, "it took too many steps. Try again to finish.") end
    local moves, held = Cats:Plan(kind)
    if #moves == 0 then
      if not held then return stop(true) end
      s.waited = s.waited + Cats.POLL
      if s.waited > Cats.WAIT then return stop(false, "an item stayed locked (in a trade or mail?). Try again later.") end
      C.After(Cats.POLL, round)
      return
    end
    -- the same moves as last round and nothing changed: the game is not letting them through
    local sig = planSig(moves)
    if sig == s.lastSig then
      s.stuck = s.stuck + 1
      if s.stuck >= Cats.STUCK then return stop(false, "the game did not let an item be moved. Try again in a moment.") end
      C.After(Cats.POLL, round)
      return
    end
    s.lastSig, s.stuck, s.waited = sig, 0, 0
    s.rounds = s.rounds + 1
    for _, m in ipairs(moves) do
      C.PickupSlot(m.from[1], m.from[2])
      if not C.CursorHasItem() then break end           -- the game did not pick it up (busy): the next round looks again
      C.PickupSlot(m.to[1], m.to[2])
      if C.CursorHasItem() then
        -- the game refused the slot: the item goes back where it was and the tidying stops
        if _G.ClearCursor then pcall(ClearCursor) end
        return stop(false, "the game did not let an item into that bag.")
      end
      s.moved = s.moved + 1
    end
    C.After(Cats.POLL, round)
  end
  round()
  return true
end

-- The containers of a window that are tidied together: ordinary bags with the same category, in the order of the window.
function Cats:SortGroups(kind)
  local groups, by = {}, {}
  for _, bag in ipairs(Cats.IDs(kind)) do
    local size = C.NumSlots(bag) or 0
    local family = C.BagFamily(bag) or 0
    if size > 0 and family == 0 and not Cats.IsReagentBag(bag) then
      local cat = self:Of(kind, bag, family)
      local g = by[cat]
      if not g then g = { cat = cat, bags = {} } by[cat] = g groups[#groups + 1] = g end
      g.bags[bag] = true
    end
  end
  return groups
end

-- Sort with categories: first every item to the bag set for its kind, then each group of bags is put in order by itself
-- (same kinds together, best first), so the sort never carries an item out of its bag. Used by Bags:Sort when a bag is set
-- for something; the game's own sort is not used then (it knows nothing of the player's categories).
function Cats:Tidy(kind)
  kind = kind or "bags"
  local B = Panoply.Bags
  if self:Working() or B.sorting then return false, "busy" end
  return self:Arrange(kind, { quiet = true, done = function(ok, moved)
    if not ok then return end
    local groups = Cats:SortGroups(kind)
    local i, full = 0, nil
    local run = { kind = kind, t = now() }
    Cats.tidying = run
    local function finish(good, why)
      B.sortBags, Cats.tidying = nil, nil
      B:Refresh(kind)
      if good then
        -- a group that was full kept a few stacks of one item in their order: said once, the rest is sorted
        if full then Panoply:Print("Sorted. " .. full) end
        Panoply:Fire("BAGS_SORTED", kind)
      elseif why then Panoply:Print("Sorting stopped: " .. why) end
    end
    local function nextGroup(sorted, why, code)
      if i > 0 and not sorted then
        -- a full group cannot be finished (the game merges stacks of one item): the other groups are still sorted
        if code ~= "full" then return finish(false, why) end
        full = "One bag is full, so a few stacks of the same item stay in their order. Free a slot and sort again."
      end
      i = i + 1
      run.t = now()
      local g = groups[i]
      if not g then return finish(true) end
      B.sortBags = g.bags
      if not B:StartSorter(kind, nextGroup) then finish(false) end
    end
    nextGroup(true)
  end })
end

-------------------------------------------------------------------------------
-- Auto-place: off until the player turns it on. After the bags change (out of combat, nothing on the cursor, no vendor, mail,
-- trade or auction window open) new items go to the bag set for their kind. A run the game stopped is not tried again until
-- the bags look different.
-------------------------------------------------------------------------------
Cats.AUTO_DELAY = 0.6
local BUSY_FRAMES = { "MerchantFrame", "MailFrame", "TradeFrame", "AuctionFrame", "AuctionHouseFrame" }
function Cats.Busy()
  for _, n in ipairs(BUSY_FRAMES) do
    local f = _G[n]
    if type(f) == "table" and f.IsShown then
      local ok, shown = pcall(f.IsShown, f)
      if ok and shown then return true end
    end
  end
  return false
end
function Cats:AutoPlace()
  local B = Panoply.Bags
  if not (B and B.active and Cats.Settings().autoPlace) then return false end
  if self:Working() or B.sorting or B.dragging or Cats.Busy() then return false end
  if not self:CanMove("bags") or not self:InUse("bags") then return false end
  local moves = self:Plan("bags")
  if #moves == 0 then self.autoStuck = nil return false end
  local sig = planSig(moves)
  if self.autoStuck == sig then return false end
  return self:Arrange("bags", { quiet = true, silent = true, done = function(ok) Cats.autoStuck = (not ok) and sig or nil end })
end
Panoply:On("BAG_UPDATE_DELAYED", function()
  if Cats.autoPending or not (Panoply.db and Cats.Settings().autoPlace) then return end
  Cats.autoPending = true
  C.After(Cats.AUTO_DELAY, function() Cats.autoPending = nil Cats:AutoPlace() end)
end)

-------------------------------------------------------------------------------
-- The Bags page (Modules/Bags/Page.lua): the gear on the bag, bank and guild bank windows opens it
-------------------------------------------------------------------------------
Cats.PAGE = "bags"
function Cats:OpenPage()
  local M = Panoply.Menu
  if not (M and M.Open) then return false end
  M:Open(Cats.PAGE)
  return M.current == Cats.PAGE
end
