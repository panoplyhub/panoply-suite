-- Target marks module.
-- Keys that put the game's raid target marks on enemies while you are in a group, one press each, in combat too.
--
--   Mark next (PanoplySuiteMarkNext): each press marks the enemy under the mouse, else your target, with the next mark of your
--     kill order (markKeysOrder, standard: skull, X, square, moon, triangle, diamond, circle, star). "~" leaves a mob that already
--     has a mark as it is. The order starts again when a fight ends, after MK.IDLE seconds without a press out of combat, and on
--     Shift+press (which marks with the first mark). Ctrl+press takes the mark off the unit under the mouse (else the target).
--   Mark the tank's target (PanoplySuiteMarkTank): a skull on whatever the tank is targeting; your own target stays. The tank is
--     the member you picked (markKeysTank, a name), else the member with the tank role, else you when your role is tank. Its
--     [@party2target] / [@raid5target] unit is written out of combat when the group changes.
--   One key per mark (PanoplySuiteMark1 .. 8) and a Clear key (PanoplySuiteMarkClear): the unit under the mouse, else the target.
--     "!" so a second press never takes the mark off; "~" in a party you don't lead while the courtesy rule (markKeysCourtesy,
--     on by default) is on.
-- None is bound to a key until the player binds one (Bindings.xml, Key Bindings > AddOns > Panoply Suite: target marks). The
-- module is off until the player turns it on (Field Kit > Target marks); off, every key does nothing.
--
-- Who may mark: the guide engine's Buttons.MarkRight (the Target button's rule): alone, a party's leader, a raid's leader or
-- assistant: "set"; another party member: "free"; a raid member without lead or assist: nil, nothing (MK.Why says so). When the
-- raid leader has made everyone an assistant, everyone may.
--
-- How, on WoW Forever (marking is a protected action there): every key is a hidden secure macro button whose /tm line the game's
-- own secure code runs on the player's press. This file never calls SetRaidTarget, RemoveRaidTargets or SetRaidTargetIcon, never
-- touches the game's unit menu, never targets, casts or uses an item, and never marks from an event or a timer: one press is at
-- most one mark. Attributes are written out of combat (the guide engine's QoL.Secure queue; in combat a change waits for the
-- fight's end). In combat only Mark next's restricted pre-click snippet (MK.SNIPPET, SecureHandlerWrapScript) changes anything:
-- its counter and its own macro text. No mob's mark is ever read: WoW Forever hides marks from add-ons, so "~" lets the game's
-- own /tm code skip a marked unit. The counter does not see marks other players put on.
local ADDON, Panoply = ...
local C = Panoply.Compat
local Skin = Panoply.Skin

local MK = Panoply.Modules:Register({
  key = "markKeys", label = "Target marks", icon = "Character", default = false,
  desc = "Keys that put skull, X and the other marks on enemies in a group, one press each, in combat too.",
  -- NEW account keys (a profile holds them); the switch is the module's own (PanoplySuiteDB.modules.markKeys, off by default)
  defaults = { markKeysOrder = "87654321", markKeysTank = "", markKeysCourtesy = true },
  options = {
    { type = "check", key = "markKeysCourtesy", label = "In a party I don't lead, only mark mobs with no mark",
      tip = "Leaves other players' marks alone in a party you don't lead. In a raid you need lead or assist to mark." },
  },
  Enable = function() Panoply.MarkKeys.Apply() end,
  Disable = function() Panoply.MarkKeys.Apply() end,
})
Panoply.MarkKeys = MK

MK.ORDER = "87654321"       -- the standard kill order: skull, X, square, moon, triangle, diamond, circle, star
MK.IDLE = 6                 -- seconds without a press, out of combat, before the order starts again
MK.HARM = "[@mouseover,harm,nodead][@target,harm,nodead]"     -- Mark next: an enemy under the mouse, else the target
MK.ANY = "[@mouseover,exists,nodead][@target,exists,nodead]"  -- the one-mark keys: any unit under the mouse, else the target
MK.CLEAR = "/tm [@mouseover,exists][@target,exists] 0"
MK.NEXT, MK.TANK, MK.CLEAR_KEY, MK.ICON_KEY = "PanoplySuiteMarkNext", "PanoplySuiteMarkTank", "PanoplySuiteMarkClear", "PanoplySuiteMark"
MK.SKULL = 8
MK.ICON_FILE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
-- the marks by the game's own names (RAID_TARGET_1 ..), these when the client has none
MK.MARK_NAMES = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }

-- Mark next's pre-click snippet: the game runs it in its restricted environment before the button's own click, on the player's
-- press only, in combat too. It may read the button's attributes and the macro conditions (SecureCmdOptionParse) and set the
-- button's own attributes; it reads no mark. Returning false stops the click: the key's release, the module being off or not
-- allowed, no enemy under the mouse or targeted (the order does not move on then). Ctrl: the clear line. Shift: the order from
-- its first mark. Otherwise the next mark of the order with "~" (a unit that has a mark keeps it), and the order moves on.
MK.SNIPPET = [[
if not down then return false end
if self:GetAttribute("pm-off") then return false end
local mod = SecureCmdOptionParse("[mod:ctrl] clear; [mod:shift] restart; next")
if mod == "clear" then
  self:SetAttribute("macrotext", self:GetAttribute("pm-clear"))
  return
end
local n = self:GetAttribute("pm-n") or 0
if mod == "restart" then n = 0 end
local found = SecureCmdOptionParse("[@mouseover,harm,nodead] yes; [@target,harm,nodead] yes")
if not found then
  self:SetAttribute("pm-n", n)
  return false
end
if n >= (self:GetAttribute("pm-len") or 8) then n = 0 end
self:SetAttribute("pm-n", n + 1)
self:SetAttribute("macrotext", "/tm [@mouseover,harm,nodead][@target,harm,nodead] ~" .. self:GetAttribute("pm-" .. (n + 1)))
]]

-------------------------------------------------------------------------------
-- Settings
-------------------------------------------------------------------------------
-- The kill order as 8 marks (1-8, each once): the saved string, else the standard order.
function MK.Order(text)
  text = text or (Panoply.db and Panoply.db.markKeysOrder) or MK.ORDER
  local out, seen = {}, {}
  if type(text) == "string" and #text == 8 then
    for i = 1, 8 do
      local v = tonumber(text:sub(i, i))
      if not v or v < 1 or v > 8 or seen[v] then out = nil break end
      seen[v] = true
      out[i] = v
    end
  else
    out = nil
  end
  if not out then return MK.Order(MK.ORDER) end
  return out
end

function MK.SetOrder(list)
  local t = {}
  for i = 1, 8 do t[i] = tostring(list[i]) end
  local text = table.concat(t)
  if #MK.Order(text) ~= 8 or table.concat(MK.Order(text)) ~= text then return false end
  Panoply:SetOption("markKeysOrder", text)
  MK.Apply()
  return true
end

-- Moves the mark at place i one place earlier (by -1) or later (by 1).
function MK.Move(i, by)
  local list = MK.Order()
  local j = i + by
  if j < 1 or j > 8 then return false end
  list[i], list[j] = list[j], list[i]
  return MK.SetOrder(list)
end

function MK.MarkName(i)
  local n = _G["RAID_TARGET_" .. i]
  if type(n) == "string" and n ~= "" then return n end
  return MK.MARK_NAMES[i] or tostring(i)
end

-------------------------------------------------------------------------------
-- Who may mark, and the tank
-------------------------------------------------------------------------------
local function engine()
  local p = rawget(_G, "PanoplyGuide")
  return type(p) == "table" and p or nil
end

-- A client flag as true or false: false when the API is missing, nil when the value is secret.
local function flag(name, ...)
  local f = C.G(name)
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f, ...)
  if not ok then return false end
  if C.Readable(v) == nil and v ~= nil then return nil end
  return v and true or false
end

-- The same rule as the guide engine's Buttons.MarkRight, for a client where the engine is not running.
local function ownRight()
  local raid = flag("IsInRaid")
  local group = raid or flag("IsInGroup")
  if raid == false and group == false then return "set" end
  if flag("UnitIsGroupLeader", "player") then return "set" end
  if raid == false then return "free" end
  return flag("UnitIsGroupAssistant", "player") and "set" or nil
end

-- "set" (any unit), "free" (only a unit with no mark yet) or nil (may not mark now). The courtesy rule off: "free" is "set".
function MK.Right()
  local p = engine()
  local B = p and p.QoL and p.QoL.Buttons
  local r
  if B and type(B.MarkRight) == "function" then r = B.MarkRight() else r = ownRight() end
  if not r and flag("IsInRaid") and flag("IsEveryoneAssistant") then r = "set" end
  if r == "free" and Panoply.db and Panoply.db.markKeysCourtesy == false then r = "set" end
  return r
end

-- Why the keys do nothing now, in plain words; nil while they work.
function MK.Why()
  if not Panoply.Modules:IsOn("markKeys") then return "Target marks are turned off." end
  if not MK.Right() then return "In a raid, only the leader and assistants can mark." end
  return nil
end

-- The tank's unit and name: the member picked by name, else one with the tank role, else you with the tank role. nil when none.
function MK.TankUnit()
  local raid = flag("IsInRaid")
  local count = tonumber(C.Readable(C.G("GetNumGroupMembers") and C.G("GetNumGroupMembers")())) or 0
  local prefix, last = "party", math.min(count - 1, 4)
  if raid then prefix, last = "raid", math.min(count, 40) end
  local want = Panoply.db and Panoply.db.markKeysTank or ""
  local roleOf = C.G("UnitGroupRolesAssigned")
  local function role(u)
    if type(roleOf) ~= "function" then return nil end
    local ok, r = pcall(roleOf, u)
    return ok and C.Readable(r) or nil
  end
  local me = C.Readable(UnitName("player"))
  if want ~= "" and want == me then return "player", me end
  local byRole
  for i = 1, last do
    local u = prefix .. i
    if UnitExists(u) and not UnitIsUnit(u, "player") then
      local name = C.Readable(UnitName(u))
      if want ~= "" and name == want then return u, name end
      if not byRole and role(u) == "TANK" then byRole = { u, name } end
    end
  end
  if byRole then return byRole[1], byRole[2] end
  if count > 0 and role("player") == "TANK" then return "player", me end
  return nil
end

-- The group's members by name (for the tank picker), you first.
function MK.Members()
  local out = {}
  local count = tonumber(C.Readable(C.G("GetNumGroupMembers") and C.G("GetNumGroupMembers")())) or 0
  local raid = flag("IsInRaid")
  local prefix, last = "party", math.min(count - 1, 4)
  if raid then prefix, last = "raid", math.min(count, 40) end
  local me = C.Readable(UnitName("player"))
  if count > 0 and me then out[#out + 1] = me end
  for i = 1, last do
    local u = prefix .. i
    if UnitExists(u) and not UnitIsUnit(u, "player") then
      local n = C.Readable(UnitName(u))
      if type(n) == "string" and n ~= "" then out[#out + 1] = n end
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- The macro lines (out of combat)
-------------------------------------------------------------------------------
-- "!" (never take a mark off) or "~" (only a unit with no mark), from who may mark; nil when nobody may.
local function prefixFor(right)
  if right == "set" then return "!" end
  if right == "free" then return "~" end
  return nil
end

-- The one-mark key's line for mark i.
function MK.IconLine(i, right)
  local p = prefixFor(right)
  return p and ("/tm " .. MK.ANY .. " " .. p .. i) or nil
end

-- The tank key's line: a skull on the tank's target.
function MK.TankLine(right)
  local p = prefixFor(right)
  local unit = p and MK.TankUnit()
  if not unit then return nil end
  return "/tm [@" .. unit .. "target,harm,nodead] " .. p .. MK.SKULL
end

-------------------------------------------------------------------------------
-- The secure buttons
-------------------------------------------------------------------------------
-- Changes to the secure buttons: the guide engine's queue (QoL.Secure) when it runs, else this file's own one. Either runs fn now,
-- or once the fight ends (the last request per key wins).
MK.queued = {}
local function secure(key, fn)
  local p = engine()
  local Q = p and p.QoL
  if Q and type(Q.Secure) == "function" then return Q.Secure("markKeys:" .. key, fn) end
  if C.InCombat() then MK.queued[key] = fn return false end
  MK.queued[key] = nil
  fn()
  return true
end
MK.Secure = secure

MK.buttons = {}
local function newKey(name)
  local b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
  MK.buttons[#MK.buttons + 1] = b
  -- A binding only, never shown. The press acts (useOnKeyDown), whatever the player's key-down setting, so a key does one thing
  -- once: the release does nothing.
  secure("init:" .. name, function()
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("useOnKeyDown", true)
    b:Hide()
  end)
  return b
end

function MK.Create()
  if MK.next then return end
  MK.next = newKey(MK.NEXT)
  MK.tank = newKey(MK.TANK)
  MK.clear = newKey(MK.CLEAR_KEY)
  MK.icons = {}
  for i = 1, 8 do MK.icons[i] = newKey(MK.ICON_KEY .. i) end
  local wrap = C.G("SecureHandlerWrapScript")
  local header = CreateFrame("Frame", "PanoplySuiteMarkHeader", UIParent, "SecureHandlerBaseTemplate")
  MK.header = header
  if type(wrap) == "function" then
    wrap(MK.next, "OnClick", header, MK.SNIPPET)
    MK.wrapped = true
  end
  -- after a press out of combat: the order starts again once MK.IDLE seconds go by without another (MK.IdleCheck)
  MK.next:HookScript("PostClick", function(_, _, down)
    if down == false then return end
    MK.lastPress = C.GetTime()
    C.After(MK.IDLE + 0.05, MK.IdleCheck)
  end)
  MK.Apply()
end

-- The order back to its first mark (out of combat, or once the fight ends).
function MK.Restart()
  if not MK.next then return end
  secure("restart", function() MK.next:SetAttribute("pm-n", 0) end)
end

function MK.IdleCheck()
  if not MK.lastPress or C.InCombat() then return end
  if C.GetTime() - MK.lastPress < MK.IDLE then return end
  MK.lastPress = nil
  MK.Restart()
end

-- Every key's attributes from the settings and the group, now or once the fight ends.
function MK.ApplyNow()
  if not MK.next then return end
  local on = Panoply.Modules:IsOn("markKeys")
  local right = on and MK.Right() or nil
  local order = MK.Order()
  local nb = MK.next
  nb:SetAttribute("type", right and "macro" or nil)
  nb:SetAttribute("pm-off", (not right) and 1 or nil)
  for i = 1, 8 do nb:SetAttribute("pm-" .. i, order[i]) end
  nb:SetAttribute("pm-len", 8)
  nb:SetAttribute("pm-clear", right and MK.CLEAR or "")
  nb:SetAttribute("macrotext", "")
  local text = table.concat(order)
  if MK.orderSet ~= text then
    MK.orderSet = text
    nb:SetAttribute("pm-n", 0)
  end
  local tank = right and MK.TankLine(right) or nil
  MK.tank:SetAttribute("type", tank and "macro" or nil)
  MK.tank:SetAttribute("macrotext", tank or "")
  MK.clear:SetAttribute("type", right and "macro" or nil)
  MK.clear:SetAttribute("macrotext", right and MK.CLEAR or "")
  for i = 1, 8 do
    local line = right and MK.IconLine(i, right) or nil
    MK.icons[i]:SetAttribute("type", line and "macro" or nil)
    MK.icons[i]:SetAttribute("macrotext", line or "")
  end
  MK.state = { right = right, tank = tank }
  Panoply:Fire("MARK_KEYS_CHANGED")
end

function MK.Apply()
  if not MK.next then return end
  secure("apply", MK.ApplyNow)
end

Panoply:On("PLAYER_LOGIN", function() MK.Create() end)
-- who may mark and who the tank is follow the group
Panoply:On("GROUP_ROSTER_UPDATE", function() MK.Apply() end)
Panoply:On("PARTY_LEADER_CHANGED", function() MK.Apply() end)
Panoply:On("PLAYER_ROLES_ASSIGNED", function() MK.Apply() end)
-- a fight's end: the order starts again, and this file's own queue runs (when the guide engine's is not there)
Panoply:On("PLAYER_REGEN_ENABLED", function()
  local list = MK.queued
  MK.queued = {}
  for _, fn in pairs(list) do pcall(fn) end
  MK.lastPress = nil
  MK.Restart()
end)
Panoply:Listen("OPTION_CHANGED", function(key)
  if key == "markKeysOrder" or key == "markKeysTank" or key == "markKeysCourtesy" or key == "module:markKeys" then MK.Apply() end
end)

-------------------------------------------------------------------------------
-- Key bindings (Bindings.xml): their names in Key Bindings > AddOns
-------------------------------------------------------------------------------
_G.BINDING_HEADER_PANOPLYMARKS = "Panoply Suite: target marks"
_G["BINDING_NAME_CLICK " .. MK.NEXT .. ":LeftButton"] = "Mark next (kill order)"
_G["BINDING_NAME_CLICK " .. MK.TANK .. ":LeftButton"] = "Skull the tank's target"
for i = 8, 1, -1 do _G["BINDING_NAME_CLICK " .. MK.ICON_KEY .. i .. ":LeftButton"] = "Mark: " .. MK.MarkName(i) end
_G["BINDING_NAME_CLICK " .. MK.CLEAR_KEY .. ":LeftButton"] = "Clear mark"

-- The key bound to a button now, as the game writes it; nil when none.
function MK.KeyOf(name)
  local get = C.G("GetBindingKey")
  if type(get) ~= "function" then return nil end
  local ok, key = pcall(get, "CLICK " .. name .. ":LeftButton")
  if not ok or type(key) ~= "string" or key == "" then return nil end
  local text = C.G("GetBindingText")
  if type(text) == "function" then
    local ok2, t = pcall(text, key)
    if ok2 and type(t) == "string" and t ~= "" then return t end
  end
  return key
end

-- What the settings' read-out says: whether the keys work now, the tank, and the keys bound.
function MK.Lines()
  local lines = {}
  local why = MK.Why()
  lines[1] = why and ("Now: " .. why .. " The keys do nothing.") or "Now: the keys work."
  if Panoply.Modules:IsOn("markKeys") then
    local unit, name = MK.TankUnit()
    if unit then lines[#lines + 1] = "Tank: " .. tostring(name or unit) .. "."
    elseif C.InGroup() then lines[#lines + 1] = "Tank: nobody has the tank role. Pick one under Tank."
    else lines[#lines + 1] = "Tank: join a group first." end
  end
  local function key(name) return MK.KeyOf(name) or "not bound" end
  lines[#lines + 1] = "Mark next: " .. key(MK.NEXT) .. ". Skull the tank's target: " .. key(MK.TANK) .. "."
  return lines
end

-------------------------------------------------------------------------------
-- Field Kit > Target marks (UI/Misc.lua's page; this file loads after it)
-------------------------------------------------------------------------------
-- The kill order: the 8 marks in a row. A click moves a mark one place earlier, a right-click one place later.
function MK.OrderRow(parent, x, y, width)
  local SP = Skin.SP
  local inner = width - 40
  local label = Skin.Text(parent, 12, Skin.colors.text)
  label:SetText("Kill order")
  label:SetWidth(inner); label:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y)
  y = y - Skin.TextHeight(label, inner) - SP.xs
  local size, gap = 30, 6
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(8 * size + 7 * gap, size)
  holder:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y)
  holder.slots = {}
  for i = 1, 8 do
    local b = Skin.Button(holder, "", size, size, function(_, button) MK.Move(i, button == "RightButton" and 1 or -1) holder:Refresh() end,
      "Kill order", "Click to move this mark earlier, right-click to move it later.")
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    b:SetPoint("TOPLEFT", holder, "TOPLEFT", (i - 1) * (size + gap), 0)
    local t = b:CreateTexture(nil, "ARTWORK")
    t:SetSize(size - 8, size - 8)
    t:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.mark = t
    local n = b:CreateFontString(nil, "OVERLAY")
    Skin.Font(n, 10, Skin.colors.inkSoft)
    n:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    n:SetText(tostring(i))
    b.place = n
    holder.slots[i] = b
  end
  function holder:Refresh()
    local order = MK.Order()
    for i, b in ipairs(self.slots) do
      b.mark:SetTexture(MK.ICON_FILE .. order[i])
      b.markIndex = order[i]
      b.tipBody = MK.MarkName(order[i]) .. " is mark " .. i .. " of 8. Click to move it earlier, right-click to move it later."
    end
  end
  holder:Refresh()
  y = y - size - SP.xs
  local hint = Skin.Ink(parent, 11, Skin.colors.inkSoft)
  hint:SetWidth(inner)
  hint:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y)
  hint:SetText("Click a mark to move it earlier, right-click to move it later.")
  y = y - Skin.TextHeight(hint, inner) - SP.m
  holder.panoplyKey = "markKeysOrder"
  return holder, y
end

-- The tank: the group's tank by role, or a member picked by name (the members in the group when the settings open).
function MK.TankRow(parent, x, y, width)
  local values = { { "", "Tank role" } }
  local cur = Panoply.db and Panoply.db.markKeysTank or ""
  local have = false
  for _, n in ipairs(MK.Members()) do
    values[#values + 1] = { n, n }
    if n == cur then have = true end
  end
  if cur ~= "" and not have then values[#values + 1] = { cur, cur .. " (not in your group)" } end
  local w = Skin.Segmented(parent, { label = "Tank", tip = MK.TANK_TIP, values = values,
    get = function() return Panoply.db and Panoply.db.markKeysTank or "" end,
    set = function(v) Panoply:SetOption("markKeysTank", v) end })
  w:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y)
  local h = w:Layout(width - 46)
  if w.Refresh then w:Refresh() end
  w.panoplyKey = "markKeysTank"
  return w, y - h - Skin.SP.m
end
MK.TANK_TIP = "Whose target the tank key skulls: the member with the tank role, or one you pick here."

MK.SECTION = { key = "marks", title = "Target marks", module = "markKeys",
  text = "Bind the keys in the game's Key Bindings, under AddOns, Panoply Suite: target marks. None has a key until you pick one. "
    .. "Mark next marks the enemy under your mouse, else your target, with the next mark of your kill order. Shift+press starts "
    .. "the order again, Ctrl+press takes the mark off. Skull the tank's target leaves your own target alone. One key per mark and "
    .. "a Clear key are there too. In a party anyone can mark; in a raid only the leader and assistants.",
  rows = {
    { type = "custom", id = "markKeysOrder", label = "Kill order", tip = "The marks Mark next puts on, in order. Click one to move it earlier.",
      build = function(p, x, y, w) return MK.OrderRow(p, x, y, w) end },
    { type = "button", id = "action:markKeysOrderReset", label = "Standard kill order", tip = "Skull, X, square, moon, triangle, diamond, circle, star.",
      func = function() MK.SetOrder(MK.Order(MK.ORDER)) end },
    { type = "custom", id = "markKeysTank", label = "Tank", tip = MK.TANK_TIP,
      build = function(p, x, y, w) return MK.TankRow(p, x, y, w) end },
    { "markKeysCourtesy", "In a party I don't lead, only mark mobs with no mark" },
  } }

local Cat = Panoply.Catalog
if Cat then
  MK.SECTION.rows[#MK.SECTION.rows + 1] = Cat.Readout("info:markKeys", function() return table.concat(MK.Lines(), "\n") end)
  local page = Cat.misc or (Panoply.Misc and Panoply.Misc.page)
  if page and page.sections then
    local have = false
    for _, s in ipairs(page.sections) do if s.key == MK.SECTION.key then have = true end end
    if not have then
      -- after the threat bar, the other helper for a fight
      local at = #page.sections + 1
      for i, s in ipairs(page.sections) do if s.key == "threat" then at = i + 1 end end
      table.insert(page.sections, at, MK.SECTION)
    end
  end
  if Cat.WORDS then
    for key, words in pairs({
      markKeysOrder = "target marks raid marker raid icon skull cross x square moon triangle diamond circle star kill order mark next",
      markKeysTank = "target marks tank tank's target skull mark",
      markKeysCourtesy = "target marks party leader other players marks courtesy",
      markKeysOrderReset = "target marks kill order standard reset",
    }) do Cat.WORDS[key] = words end
  end
  Cat.reg = nil
end
if Panoply.Profiles and Panoply.Profiles.AddKeys then
  Panoply.Profiles:AddKeys({ "markKeysOrder", "markKeysTank", "markKeysCourtesy" })
end
