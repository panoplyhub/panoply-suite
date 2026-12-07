-- The Hunter's Feed button, engine side. One click on it = the game's Feed Pet on one food: the secure button
-- casts Feed Pet and the game's own secure code puts that food in the spell's target (SecureActionButtonTemplate, type "spell" with a
-- "target-item"). Panoply Suite only picks WHICH food; it never feeds by itself. The Hunter's page shows the button.
--
-- Which food: the player's pick (F:SetFood), from the food in the bags (F:Foods: items the game files as Food & Drink). Panoply Suite
-- does not guess which of them the pet eats: the game has no call that says a food's kind (meat, fish, ...), so the page shows the
-- family's diet from the pet data (HunterPet/Data.lua) beside the list. A food the game refuses for the pet ("Your pet doesn't like
-- that food", its error text SPELL_FAILED_WRONG_PET_FOOD) right after a click of this button is remembered for that family and not
-- offered again (F:Refused). A food the game calls too low for the pet (SPELL_FAILED_FOOD_LOWLEVEL) is remembered with the pet's level
-- then: it is marked too low (F:Foods .low, F:State .low) for any pet at that level or higher (a pet that levels up does not start
-- eating food that was already too low), and not for a lower-level pet. Which item a refusal is about is the item the BUTTON held
-- when it was clicked (F.appliedItem), not the pick, which may have changed in a fight.
-- When the button may feed (F:State): a Hunter who knows Feed Pet, a pet out and alive, the picked food in the bags, and NOT in a
-- fight: the game does not let an add-on change a secure button in a fight, so the button keeps the food it had (frozen) and says so.
-- Whether WoW Forever lets a pet eat in a fight at all is the game's rule, not checked here.
-- The button is Panoply's own button on the screen (Modules/ClassPages/OwnButton.lua): the player shows it from the Pet tab with one click,
-- moves it with a right-drag, and can bind a key to it in the game's Key Bindings (it is made, hidden, at a Hunter's login, so a bound
-- key works whether it is on the screen or not). It is never inside the Panoply window (a secure
-- button there would lock the window in a fight). Its picture is the picked food; its number is how many of it are in the bags.
--
-- Saved for the character: PanoplySuiteCharDB.petFeed = { item = <item id>, refused = { [family] = { [item id] = true } },
-- low = { [item id] = <pet level when refused> } }
local ADDON, Panoply = ...
local C = Panoply.Compat

local F = {}
Panoply.PetFeed = F

F.SPELL_ID = 6991          -- Feed Pet (WoW Forever's SpellName and SkillLineAbility tables, Hunter)
F.SPELL = "Feed Pet"
F.BUTTON = "PanoplySuitePetFeedButton"   -- the name Bindings.xml binds a key to (its display name: ClassPages/OwnButton.lua)
F.FOOD_CLASS, F.FOOD_SUBCLASS = 0, 5   -- the game's item class Consumable, subclass Food & Drink
F.REFUSE_WINDOW = 2         -- seconds after a click in which the game's refusal is taken as about this food
F.MSG = {
  notHunter = "Only a Hunter feeds a pet.",
  noSpell = "You have not learned Feed Pet yet.",
  noPet = "Your pet is not out.",
  dead = "Your pet is dead. Revive it first.",
  noPick = "Pick a food first.",
  noFood = "You have none of that food in your bags.",
  frozen = "In a fight the game does not let Panoply Suite change the Feed button. It keeps the food it had until the fight ends.",
  ready = "One click feeds %s to your pet.",
  low = "Your pet would not eat this food at its level last time. Pick a better food.",
  happy = "Your pet is happy. Feeding it now is not needed.",
}

-- the saved table; made only when something is written (a read never adds a key to the saved data)
local function cdb(create)
  local c = Panoply.cdb
  if not c then return nil end
  if type(c.petFeed) ~= "table" then
    if not create then return nil end
    c.petFeed = {}
  end
  return c.petFeed
end
local function ask(path, ...)
  local f = C.G(path)
  if type(f) ~= "function" then return nil end
  local ok, a = pcall(f, ...)
  if not ok then return nil end
  return C.Readable(a)
end

-- the pet out now: { family, level } (family nil when not known), or nil when no pet is out
function F:Pet()
  if ask("UnitExists", "pet") ~= true then return nil end
  local P = Panoply.HunterPet
  local p = P and P.pet
  return { family = p and p.family or ask("UnitCreatureFamily", "pet"), level = (p and p.level) or ask("UnitLevel", "pet"),
    dead = ask("UnitIsDead", "pet") == true }
end

-- is this item a food? true / false / nil (nil: the game did not say)
function F.IsFood(itemID)
  local f = C.G("C_Item.GetItemInfoInstant")
  if type(f) ~= "function" then return nil end
  local ok, _, _, _, _, _, classID, subclassID = pcall(f, itemID)
  if not ok then return nil end
  classID, subclassID = C.Readable(classID), C.Readable(subclassID)
  if type(classID) ~= "number" then return nil end
  return classID == F.FOOD_CLASS and subclassID == F.FOOD_SUBCLASS
end

-- is this food too low for the pet out now (the game said so before, for a pet of this level or lower)?
function F:TooLow(item, pet)
  local c = cdb()
  local at = c and type(c.low) == "table" and c.low[item]
  if not at then return false end
  pet = pet or self:Pet()
  if not pet then return false end
  if type(at) ~= "number" or type(pet.level) ~= "number" then return true end
  return pet.level >= at
end

-- the foods in the bags: { { item, count, link, icon, refused, low } } (refused: the game refused it for this pet's family before;
-- low: too low for this pet's level)
function F:Foods()
  local num, info = C.G("C_Container.GetContainerNumSlots"), C.G("C_Container.GetContainerItemInfo")
  if type(num) ~= "function" or type(info) ~= "function" then return {} end
  local pet = self:Pet()
  local by, out = {}, {}
  for bag = 0, 4 do
    local okN, n = pcall(num, bag)
    n = okN and C.Readable(n) or 0
    for slot = 1, type(n) == "number" and n or 0 do
      local ok, it = pcall(info, bag, slot)
      local id = ok and type(it) == "table" and C.Readable(it.itemID) or nil
      if type(id) == "number" and F.IsFood(id) then
        local e = by[id]
        if not e then
          e = { item = id, count = 0, link = C.Readable(it.hyperlink), icon = C.Readable(it.iconFileID),
            refused = pet and pet.family and self:Refused(pet.family, id) or nil, low = pet and self:TooLow(id, pet) or nil }
          by[id] = e
          out[#out + 1] = e
        end
        e.count = e.count + (tonumber(C.Readable(it.stackCount)) or 1)
      end
    end
  end
  table.sort(out, function(a, b) return a.item < b.item end)
  return out
end

function F:Refused(family, item)
  local c = cdb()
  return c and type(c.refused) == "table" and type(c.refused[family]) == "table" and c.refused[family][item] == true or false
end

function F:Food() local c = cdb() return c and tonumber(c.item) or nil end
-- itemID, or nil to clear. Saved for the character. Then the button is set (out of a fight).
-- Returns saved (true when the pick is kept) and applied (true when the button holds it now; false in a fight or before the button
-- exists: it is set when the fight ends, or when the button is made).
function F:SetFood(itemID)
  local c = cdb(true)
  if not c then return false, false end
  c.item = tonumber(itemID)
  return true, self:Apply()
end

-- What the page shows: { ok, line, frozen, item, count, happy }
function F:State()
  local frozen = C.InCombat()
  local st = { frozen = frozen, item = self:Food() }
  local p = C.PlayerInfo and C.PlayerInfo() or {}
  if p.classFile ~= "HUNTER" then st.line = F.MSG.notHunter return st end
  if C.KnowsSpell(F.SPELL_ID) ~= true then st.line = F.MSG.noSpell return st end
  local pet = self:Pet()
  if not pet then st.line = F.MSG.noPet return st end
  if pet.dead then st.line = F.MSG.dead return st end
  if not st.item then st.line = F.MSG.noPick return st end
  st.count = C.ItemCount and C.ItemCount(st.item) or 0
  if (tonumber(st.count) or 0) <= 0 then st.line = F.MSG.noFood return st end
  local happy
  for _, path in ipairs({ "GetPetHappiness", "C_PetInfo.GetPetHappiness" }) do
    local h = ask(path)
    if type(h) == "number" then happy = h break end
  end
  st.happy = happy
  st.low = self:TooLow(st.item, pet) or nil
  if frozen then st.line = F.MSG.frozen st.ok = true return st end
  st.ok = true
  st.line = st.low and F.MSG.low or (happy == 3) and F.MSG.happy or F.MSG.ready:format("this food")
  return st
end

-------------------------------------------------------------------------------
-- The secure button (made and changed out of a fight only)
-------------------------------------------------------------------------------
-- the button, made the first time it is asked for out of a fight; nil in a fight before it exists
function F:Button()
  if self.button then return self.button end
  if C.InCombat() then return nil end
  local b = CreateFrame("Button", F.BUTTON, _G.UIParent, "SecureActionButtonTemplate")
  b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")   -- the left button (or the bound key) feeds; the right button moves it
  b:SetAttribute("useOnKeyDown", false)   -- the release acts, once, whatever the key-down setting
  b:SetAttribute("type", "spell")
  b:SetAttribute("spell", F.SPELL)
  local CP = Panoply.ClassPages
  if CP and CP.OwnButton then
    CP.OwnButton.Dress(b, { y = -170, tip = function()
      local st = F:State()
      return "Feed button", st.line
    end })
  end
  b:HookScript("PreClick", function() F.clickedAt, F.clickedItem = C.GetTime(), F.appliedItem end)
  b:Hide()
  self.button = b
  self:Apply()
  return b
end

-- sets the button's food from the pick; out of a fight only. Returns true when the button now holds the pick.
function F:Apply()
  local b = self.button
  if not b or C.InCombat() then return false end
  local item = self:Food()
  b:SetAttribute("target-item", item and ("item:" .. item) or nil)
  self.appliedItem = item
  self:Paint()
  return true
end

-- the button's picture and count (plain textures: fine at any time)
function F:Paint()
  local b = self.button
  local CP = Panoply.ClassPages
  if not (b and CP and CP.OwnButton) then return end
  local item = self.appliedItem
  local icon = item and C.ItemIcon and C.ItemIcon(item) or nil
  local n = item and C.ItemCount and C.ItemCount(item) or 0
  CP.OwnButton.Paint(b, icon or 134400, (not item) or (tonumber(n) or 0) <= 0 or C.InCombat())
  if b.count then b.count:SetText((tonumber(n) or 0) > 1 and tostring(n) or "") end
end

-- the player's click on the Pet tab: the Feed button on the screen, or off it. Out of a fight only.
function F:Show(on)
  local CP = Panoply.ClassPages
  if not (CP and CP.OwnButton) then return false end
  if C.InCombat() then return false, CP.OwnButton.MSG.combat end
  local b = on and self:Button() or self.button
  local ok, msg = CP.OwnButton.SetShown(b, F.BUTTON, on)
  if ok and on then self:Apply() end
  return ok, msg
end
function F:IsShown() return self.button ~= nil and self.button:IsShown() or false end

-- the game's refusal right after a click of the button
function F:OnError(message)
  message = C.Readable(message)   -- a hidden (secret) text is never compared
  if type(message) ~= "string" or not F.clickedAt or not F.clickedItem then return end
  if C.GetTime() - F.clickedAt > F.REFUSE_WINDOW then return end
  local c, pet = cdb(true), self:Pet()
  if not (c and pet) then return end
  if _G.SPELL_FAILED_WRONG_PET_FOOD and message == _G.SPELL_FAILED_WRONG_PET_FOOD and pet.family then
    c.refused = type(c.refused) == "table" and c.refused or {}
    c.refused[pet.family] = c.refused[pet.family] or {}
    c.refused[pet.family][F.clickedItem] = true
  elseif _G.SPELL_FAILED_FOOD_LOWLEVEL and message == _G.SPELL_FAILED_FOOD_LOWLEVEL then
    c.low = type(c.low) == "table" and c.low or {}
    local was = c.low[F.clickedItem]
    if type(pet.level) == "number" then
      c.low[F.clickedItem] = (type(was) == "number" and was < pet.level) and was or pet.level
    else
      c.low[F.clickedItem] = was or true
    end
  else
    return
  end
  F.clickedAt = nil
end

Panoply:On("UI_ERROR_MESSAGE", function(_, _, message) F:OnError(message) end)
Panoply:On("PLAYER_REGEN_ENABLED", function()
  if F.button and F.appliedItem ~= F:Food() then F:Apply() else F:Paint() end
  if F.restoreLater then F.restoreLater = nil F:Restore() end
end)
Panoply:On("PLAYER_REGEN_DISABLED", function() if F.button and F.button.icon and F.button.icon.SetDesaturated then F.button.icon:SetDesaturated(true) end end)
Panoply:On("BAG_UPDATE", function() F:Paint() end)
-- at a Hunter's login: the button made (hidden), so a key bound to it works; back on the screen when the player left it there (out of a
-- fight; after a reload in a fight, when it ends)
function F:Restore()
  local CP = Panoply.ClassPages
  local p = C.PlayerInfo and C.PlayerInfo() or {}
  if p.classFile ~= "HUNTER" then return end
  if C.InCombat() then F.restoreLater = true return end
  F:Button()
  if not (CP and CP.OwnButton and CP.OwnButton.Wanted(F.BUTTON)) or F:IsShown() then return end
  F:Show(true)
end
Panoply:On("PLAYER_LOGIN", function() F:Restore() end)
