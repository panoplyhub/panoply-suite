-- The buff button: Panoply's OWN button on the screen, a button of the game's secure template (Modules/ClassPages/OwnButton.lua),
-- movable, with a key the player can bind. Each click (or key press) is ONE cast by the game: the button holds one spell and one unit;
-- Panoply Suite only picks which buff and on whom, out of a fight. It never casts anything itself. It takes no space in the game's
-- macro list.
--
-- Out of a fight: the engine reads who is missing which of the class's buffs (Data/Buffs.lua): the character first, then the party (or
-- raid) members in order. The button is set to cast the first one missing on that unit. When everything is up, it tops the buffs up one
-- at a time in turn (after each cast of it the next one in turn). Its picture is the missing buff's own icon; when every buff is up it
-- shows Panoply's shield (Media/Shield.tga).
-- In a fight the game does not let an add-on change a secure button (and refuses buff reads to add-ons on WoW Forever): the button is
-- FROZEN. It keeps the spell and unit it had when the fight began, its picture is greyed, and B:State() says so (frozen = true, and a
-- plain line for the page). It goes back to picking when the fight ends.
--
-- Who is skipped, never guessed at: a unit that is not there, is dead or a ghost, offline, out of sight, out of range of the spell
-- (only when the game answers plainly "too far"; no answer is not taken as too far), or whose buffs the game will not show (an error or
-- a hidden value: that unit is "unreadable", listed, and not cast on).
--
-- Saved for the character: PanoplySuiteCharDB.classBuffs = { choice = { armor = "<spell>", blessing = "<spell>" }, skip = { [spell] =
-- true }, turn = n }; the button's spot and whether it is shown: PanoplySuiteCharDB.classOwnButtons.PanoplySuiteBuffButton.
-- How often it looks: events (a buff changes on anyone in the group, the group changes, a fight ends, ...) ask for one look a moment
-- later (B.DELAY); many events together are one look, and after a look the next waits at least B.MIN_GAP seconds. The page reads the
-- same plan (B:PageState): a plan younger than B.MIN_GAP seconds is used again, so in a raid out of a fight, where buffs change all the
-- time, the group is read at most once every B.MIN_GAP seconds by the button and once by the page.
local ADDON, Panoply = ...
local C = Panoply.Compat
local CP = Panoply.ClassPages

local B = {}
Panoply.ClassBuffs = B
local soonLater

B.BUTTON = "PanoplySuiteBuffButton"   -- the name Bindings.xml binds a key to (its display name: OwnButton.lua)
B.MAX_AURAS = 1000   -- a guard only: the engine reads a unit's buffs until the game returns none
B.DELAY = 0.3        -- seconds from an event to the look
B.MIN_GAP = 2        -- seconds between two looks, at least
B.MSG = {
  frozen = "In a fight the game does not let Panoply Suite change the buff button. It keeps casting %s until the fight ends.",
  frozenNone = "In a fight the game does not let Panoply Suite change the buff button. It stays as it was until the fight ends.",
  none = "Your class has no buffs the button keeps up.",
  allUp = "Every buff is up. Each press tops one up, in turn.",
  missing = "Next: %s on %s.",
  noBuffs = "Nothing to cast yet: you know none of the buffs.",
  frozenPage = "In a fight the game freezes this button. Add-ons can't change a button or see buffs during a fight. The button keeps casting the buff it was set to when the fight began, even if that player already has it. It goes back to picking when the fight ends.",
  unreadable = "The game didn't let Panoply see your group's buffs, so the button only covers you.",
  noButton = "Show the buff button on your screen first.",
}

local function data(classFile) return CP.classBuffs and CP.classBuffs[classFile or ""] end
-- the saved table; made only when something is written (a read never adds a key to the saved data)
local function cdb(create)
  local c = Panoply.cdb
  if not c then return nil end
  if type(c.classBuffs) ~= "table" then
    if not create then return nil end
    c.classBuffs = {}
  end
  return c.classBuffs
end
local function ask(path, ...)
  local f = C.G(path)
  if type(f) ~= "function" then return nil end
  local ok, a = pcall(f, ...)
  if not ok then return nil end
  return C.Readable(a)
end

-------------------------------------------------------------------------------
-- The class's buffs for this character
-------------------------------------------------------------------------------
-- the player's pick of a choice, or nil
function B:Choice(key)
  local c = cdb()
  return c and type(c.choice) == "table" and c.choice[key] or nil
end
function B:SetChoice(classFile, key, spell)
  local c = cdb(true)
  if not c then return false end
  for _, b in ipairs(data(classFile) or {}) do
    if b.choice == key then
      if spell == nil then c.choice = c.choice or {} c.choice[key] = nil B.Forget() return true end
      for _, s in ipairs(b) do
        if s == spell then c.choice = c.choice or {} c.choice[key] = spell B.Forget() return true end
      end
    end
  end
  return false
end

-- a buff the player switched off (it is left out of the button): true / false
function B:IsSkipped(spell) local c = cdb() return c and type(c.skip) == "table" and c.skip[spell] == true or false end
function B:SetSkipped(spell, off)
  local c = cdb(true)
  if not c or type(spell) ~= "string" then return false end
  c.skip = type(c.skip) == "table" and c.skip or {}
  c.skip[spell] = off == true or nil
  B.Forget()
  soonLater()
  return true
end

-- The buffs the button keeps up for this character: { { spell, who, counts = { names }, source, choice } }, and why none when none.
-- known: the spellbook's set (nil when it cannot be read: then every buff is offered and the game refuses what is not known).
function B:Buffs(classFile, spec, known)
  local d = data(classFile)
  if not d then return {}, B.MSG.none end
  if d.none then return {}, d.none end
  local out = {}
  for _, b in ipairs(d) do
    if not b.spec or (spec and b.spec[spec]) then
      if b.choice then
        local pick = self:Choice(b.choice)
        if pick and known and not known[pick] then pick = nil end
        local first = b.first and spec and b.first[spec]
        if not pick and first and (not known or known[first]) then pick = first end
        if not pick then
          for _, s in ipairs(b) do if not known or known[s] then pick = s break end end
        end
        if pick then
          local counts = {}
          for _, s in ipairs(b) do counts[#counts + 1] = s end
          for _, s in ipairs(b.also and b.also[pick] or {}) do counts[#counts + 1] = s end
          out[#out + 1] = { spell = pick, who = b.who, counts = counts, source = b.from[pick], choice = b.choice }
        end
      elseif not known or known[b[1]] then
        local counts = { b[1] }
        for _, s in ipairs(b.also or {}) do counts[#counts + 1] = s end
        out[#out + 1] = { spell = b[1], who = b.who, counts = counts, source = b.from }
      end
    end
  end
  if #out == 0 then return out, B.MSG.noBuffs end
  return out
end

-------------------------------------------------------------------------------
-- Reading the units (out of a fight)
-------------------------------------------------------------------------------
-- the units in order: the character, then the party or raid (the character's own raid slot left out)
function B:Units()
  local out = { "player" }
  local n = ask("GetNumGroupMembers") or 0
  local raid = ask("IsInRaid") == true
  if raid then
    for i = 1, math.min(n, 40) do
      local u = "raid" .. i
      if ask("UnitIsUnit", u, "player") ~= true then out[#out + 1] = u end
    end
  else
    for i = 1, 4 do out[#out + 1] = "party" .. i end
  end
  return out
end

-- the names of the buffs a unit wears (a set), or nil when the game will not show them (an error or a hidden value)
function B:Auras(unit)
  local f = C.G("C_UnitAuras.GetAuraDataByIndex")
  if type(f) ~= "function" then return nil end
  local set = {}
  for i = 1, B.MAX_AURAS do
    local ok, aura = pcall(f, unit, i, "HELPFUL")
    if not ok then return nil end
    if aura == nil then break end
    if type(aura) ~= "table" then return nil end
    local name = C.Readable(aura.name)
    if type(name) ~= "string" then return nil end
    set[name] = true
  end
  return set
end

-- can the button cast on this unit now? true, or false and the reason
function B:Reachable(unit, spell)
  if unit ~= "player" then
    if ask("UnitExists", unit) ~= true then return false, "absent" end
    if ask("UnitIsConnected", unit) == false then return false, "offline" end
    if ask("UnitIsVisible", unit) ~= true then return false, "unseen" end
  end
  if ask("UnitIsDeadOrGhost", unit) == true then return false, "dead" end
  if unit ~= "player" and B.InRange(spell, unit) == false then return false, "range" end
  return true
end

-- Is the unit in range of the spell? true, false (the game said plainly: too far), or nil (no answer: the call is missing, or the game
-- gave none). nil is never taken as too far: the button may pick that unit, and the game refuses a cast that does not reach with its
-- own message. C_Spell.IsSpellInRange answers true / false; the older global IsSpellInRange answers 1 / 0.
function B.InRange(spell, unit)
  if type(C.G("C_Spell.IsSpellInRange")) == "function" then
    local a = ask("C_Spell.IsSpellInRange", spell, unit)
    if a == true or a == 1 then return true end
    if a == false or a == 0 then return false end
    return nil
  end
  local a = ask("IsSpellInRange", spell, unit)
  if a == 1 or a == true then return true end
  if a == 0 or a == false then return false end
  return nil
end

-------------------------------------------------------------------------------
-- What the button does next
-------------------------------------------------------------------------------
-- { list = { { spell, unit, name } } every cast the button would do, missing first; missing = n; unreadable = { units };
--   next = the first; allUp = true when nothing is missing }
function B:Plan(classFile, spec)
  classFile = classFile or CP:PlayerClass()
  spec = spec or CP:SpecInUse(classFile)
  local known = CP:KnownSpells()
  local all, why = self:Buffs(classFile, spec, known)
  local buffs = {}
  for _, b in ipairs(all) do if not self:IsSkipped(b.spell) then buffs[#buffs + 1] = b end end
  local out = { missing = 0, list = {}, unreadable = {}, why = why, cells = {}, buffs = buffs, units = {} }
  if #buffs == 0 then return out end
  local up = {}
  -- cells[spell][unit] = "up" | "missing" | "only you" | "unreadable" | a reason a unit is skipped ("range", "dead", ...), for the page's table
  for _, b in ipairs(buffs) do out.cells[b.spell] = {} end
  for _, unit in ipairs(self:Units()) do
    local auras
    local here = unit == "player" or ask("UnitExists", unit) == true
    if here then out.units[#out.units + 1] = { unit = unit, name = unit == "player" and "you" or (ask("UnitName", unit) or unit) } end
    for _, b in ipairs(buffs) do
      if b.who ~= "group" and unit ~= "player" then
        if here then out.cells[b.spell][unit] = "only you" end
      else
        local ok, reason = self:Reachable(unit, b.spell)
        if ok then
          if auras == nil then auras = self:Auras(unit) or false end
          if auras == false then
            out.unreadable[#out.unreadable + 1] = unit
            for _, bb in ipairs(buffs) do out.cells[bb.spell][unit] = "unreadable" end
            break
          end
          local on = false
          for _, n in ipairs(b.counts) do if auras[n] then on = true break end end
          local entry = { spell = b.spell, unit = unit, name = unit == "player" and "you" or (ask("UnitName", unit) or unit) }
          out.cells[b.spell][unit] = on and "up" or "missing"
          if on then up[#up + 1] = entry else out.list[#out.list + 1] = entry out.missing = out.missing + 1 end
        elseif here then
          out.cells[b.spell][unit] = reason
        end
      end
    end
  end
  for _, e in ipairs(up) do out.list[#out.list + 1] = e end
  out.allUp = out.missing == 0 and #out.list > 0
  if out.allUp then
    local c = cdb()
    local turn = (c and tonumber(c.turn) or 0) % #out.list
    out.next = out.list[turn + 1]
  else
    out.next = out.list[1]
  end
  return out
end

-- the spell's icon (file id), or nil
local function spellIcon(spell)
  local f = C.G("C_Spell.GetSpellTexture") or C.G("GetSpellTexture")
  if type(f) ~= "function" or not spell then return nil end
  local ok, t = pcall(f, spell)
  t = ok and C.Readable(t) or nil
  return (type(t) == "number" or type(t) == "string") and t or nil
end
B.SpellIcon = spellIcon

-- What the page shows: { frozen, line, next, missing, allUp, unreadable, cells, buffs, units, shown (the button is on the screen) }
function B:State(classFile, spec)
  local shown = self.button ~= nil and self.button:IsShown() or false
  if C.InCombat() then
    local last = self.lastEntry
    return { frozen = true, next = last, shown = shown, cells = self.lastCells, buffs = self.lastBuffs, units = self.lastUnits,
      line = last and B.MSG.frozen:format(last.spell .. " on " .. last.name) or B.MSG.frozenNone }
  end
  local p = self:Plan(classFile, spec)
  B.reads = (B.reads or 0) + 1
  local st = { frozen = false, next = p.next, missing = p.missing, allUp = p.allUp, unreadable = p.unreadable, cells = p.cells,
    buffs = p.buffs, units = p.units, shown = shown }
  if not p.next then st.line = p.why or B.MSG.none
  elseif p.allUp then st.line = B.MSG.allUp
  else st.line = B.MSG.missing:format(p.next.spell, p.next.name) end
  self.lastCells, self.lastBuffs, self.lastUnits = p.cells, p.buffs, p.units
  return st
end

-- What the page shows: the same as B:State, but a state younger than B.MIN_GAP seconds for the same class and spec is used again (the
-- page redraws on many events; the group is read at most once per B.MIN_GAP). B.Forget() makes the next read fresh (a switch, a pick,
-- the fight's end).
function B:PageState(classFile, spec)
  if C.InCombat() then return self:State(classFile, spec) end
  local key = tostring(classFile) .. ":" .. tostring(spec)
  local c = self.pageCache
  local now = C.GetTime()
  if c and c.key == key and now - c.at < B.MIN_GAP then return c.st end
  local st = self:State(classFile, spec)
  self.pageCache = { key = key, at = now, st = st }
  return st
end
function B.Forget() B.pageCache = nil end

-------------------------------------------------------------------------------
-- The button (Panoply's own, secure; made, shown, moved and set out of a fight only)
-------------------------------------------------------------------------------
-- the button, made the first time it is asked for out of a fight; nil in a fight before it exists
function B:Button()
  if self.button then return self.button end
  if C.InCombat() then return nil end
  local O = CP.OwnButton
  local b = CreateFrame("Button", B.BUTTON, _G.UIParent, "SecureActionButtonTemplate")
  b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
  b:SetAttribute("useOnKeyDown", false)   -- the release acts, once, whatever the key-down setting
  O.Dress(b, { y = -120, tip = function()
    local e = B.lastEntry
    if C.InCombat() then return "Buff button", (e and B.MSG.frozen:format(e.spell .. " on " .. e.name) or B.MSG.frozenNone) end
    if not e then return "Buff button", B.MSG.noBuffs end
    return "Buff button", ("One click casts %s on %s."):format(e.spell, e.name)
  end })
  b:Hide()
  self.button = b
  -- (made hidden at login: it reads the group only once it is on the screen or a key is bound to it)
  if self:Wanted() then self:Apply() end
  return b
end

-- Sets the button to the next cast; out of a fight only. Returns true when the button now holds the plan's next cast.
function B:Apply()
  local b = self.button
  if not b or C.InCombat() then return false end
  local st = self:State()
  local e = st.next
  b:SetAttribute("type", e and "spell" or nil)
  b:SetAttribute("spell", e and e.spell or nil)
  b:SetAttribute("unit", e and e.unit or nil)
  self.lastEntry = e
  CP.OwnButton.Paint(b, (e and not st.allUp) and (spellIcon(e.spell) or 134400) or CP.OwnButton.SHIELD, e == nil)
  return true
end

-- the player's click on the page: the button on the screen, or off it. Out of a fight only.
function B:Show(on)
  if C.InCombat() then return false, CP.OwnButton.MSG.combat end
  local b = on and self:Button() or self.button
  local ok, msg = CP.OwnButton.SetShown(b, B.BUTTON, on)
  if ok and on then self:Apply() end
  return ok, msg
end
function B:IsShown() return self.button ~= nil and self.button:IsShown() or false end

-- after a cast of the button's own spell while everything is up: the next one in turn
function B:Cast(spell)
  local e = self.lastEntry
  if not (e and spell == e.spell) then return end
  local c = cdb(true)
  if c then c.turn = (tonumber(c.turn) or 0) + 1 end
end

-- the fight is over: picture back in colour, and a look
local function unfreeze() if B.button and CP.OwnButton then B:Apply() end end

-- events: coalesced to one look a moment later, and at least B.MIN_GAP seconds after the last one. A look only sets the button when it
-- exists and is on the screen, and never in a fight.
local pending, lastLook = false, nil
local function soon()
  if pending then return end
  pending = true
  local wait = B.DELAY
  if lastLook then wait = math.max(wait, lastLook + B.MIN_GAP - C.GetTime()) end
  C.After(wait, function()
    pending = false
    lastLook = C.GetTime()
    B.looks = (B.looks or 0) + 1
    if B.button and B:Wanted() and not C.InCombat() then B:Apply() end
  end)
end
-- does the button need to follow the group: it is on the screen, or the player bound a key to it (a bound key works when it is hidden)
function B:Wanted()
  if not self.button then return false end
  if self.button:IsShown() then return true end
  local f = C.G("GetBindingKey")
  if type(f) ~= "function" then return false end
  local ok, k = pcall(f, "CLICK " .. B.BUTTON .. ":LeftButton")
  return ok and C.Readable(k) ~= nil or false
end
B.Soon = soon
soonLater = function() soon() end
for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED" }) do Panoply:On(ev, soon) end
Panoply:On("PLAYER_REGEN_ENABLED", function() B.Forget() unfreeze() soon() end)
Panoply:On("PLAYER_REGEN_DISABLED", function()
  -- (a texture is not protected: the picture greys in a fight; the button's spell and unit are not touched)
  if B.button and B.button.icon and B.button.icon.SetDesaturated then B.button.icon:SetDesaturated(true) end
end)
Panoply:On("UNIT_AURA", function(_, unit)
  if type(unit) == "string" and (unit == "player" or unit:find("^party") or unit:find("^raid")) then soon() end
end)
Panoply:On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
  if unit ~= "player" then return end
  local name = C.SpellName and C.SpellName(spellID) or nil
  if name then B:Cast(name) soon() end
end)
-- at login: the button made (hidden), so a key bound to it works; back on the screen when the player left it there (out of a fight;
-- after a reload in a fight, when it ends)
local function restore()
  if C.InCombat() then B.restoreLater = true return end
  B:Button()
  if not (CP.OwnButton and CP.OwnButton.Wanted(B.BUTTON)) or B:IsShown() then return end
  B:Show(true)
end
Panoply:On("PLAYER_LOGIN", restore)
Panoply:On("PLAYER_REGEN_ENABLED", function() if B.restoreLater then B.restoreLater = nil restore() end end)
