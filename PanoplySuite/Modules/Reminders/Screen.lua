-- Reminders (0.9.9.9): the screens. A small dark round "!" with a thin gold ring on the edge of the player portrait (or by
-- Panoply's minimap button), and the list a click on it opens: "Waiting for you". Everything it shows comes from
-- Panoply.Reminders:List() (Modules/Reminders/Core.lua, Kinds.lua); this file only draws it.
--
--   The mark   never glows, never pulses, no animation, no OnUpdate. Hidden in a fight (PLAYER_REGEN_DISABLED, at once) and shown again
--              after it. Shown only while something waits. Its place is R:Place().effective: the portrait, or the minimap button (the
--              choice, or the fall-back when another add-on replaced the game's player frame).
--   The list   each line: icon, title, one plain line, ONE button that goes to the fix, and "Not now" (hides the line for the length the
--              player chose in the settings). An item is shown as icon + quality-coloured name, and its icon shows the game's own
--              tooltip. The tracking line's button is a secure button (type "spell"): one click = one cast of the Find spell, made
--              outside a fight only. Nothing here clicks, casts, equips, buys or moves anything for the player.
--   Whole rows only; the rest scroll. A line with no answer from the game is simply not there (the engine never lists a guess).
local ADDON, Panoply = ...
local C = Panoply.Compat
local Skin = Panoply.Skin
local R, D = Panoply.Reminders, Panoply.RemindersData

local S = { rows = {} }
Panoply.ReminderScreen = S

S.BANG = 16              -- the mark's size
S.LIST_W = 480           -- the list's width
S.BTN_MIN, S.BTN_MAX = 140, 200
S.PAD = 10

local function inCombat() return C.InCombat() end

-- an icon given as one of the add-on's own names ("Train", "Bags") or as a game texture path
local function iconPath(name)
  if type(name) ~= "string" or name == "" then return Skin.ICON("Modules") end
  if name:find("\\", 1, true) or name:find("/", 1, true) then return name end
  return Skin.ICON(name)
end

-------------------------------------------------------------------------------
-- The "!"
-------------------------------------------------------------------------------
-- A 16 px dark round plate with a thin ring and a "!" in the kit's warm gold. Flat: no glow, no pulse. It differs from the game's own quest
-- "!" (a big plain yellow mark over a quest giver, in the world, no plate, no ring) by being a tiny ringed badge that lives only on a
-- frame's edge and has a tooltip.
function S:MakeMark()
  if self.mark then return self.mark end
  local b = CreateFrame("Button", "PanoplySuiteReminderMark", UIParent)
  b:SetSize(S.BANG, S.BANG)
  b:SetFrameStrata("HIGH")
  local gold = Skin.colors.highlight
  Skin.RoundBox(b, S.BANG / 2, Skin.TEX.RFill, { 0.06, 0.08, 0.11 }, 1, Skin.TEX.RLine8, gold, 1)
  local t = Skin.Text(b, 10, gold, nil, "semi")
  t:SetPoint("CENTER", b, "CENTER", 0, 0)
  if t.SetWordWrap then t:SetWordWrap(false) end
  if t.SetJustifyH then t:SetJustifyH("CENTER") end
  t:SetText("!")
  b.glyph = t
  if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp") end
  Skin.Tooltip(b, "Waiting for you", "Click to see what is waiting.")
  b:SetScript("OnEnter", function(self) if self.panoplyShowTip then self.panoplyShowTip() end end)
  b:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
  b:SetScript("OnClick", function() S:Toggle() end)
  b:Hide()
  self.mark = b
  return b
end

-- the region of the game's player frame that holds the portrait (the game's own name for it first)
local function portraitRegion()
  local pf = _G.PlayerFrame
  if type(pf) ~= "table" then return nil end
  local por = _G.PlayerFramePortrait or pf.portrait or pf.Portrait
  if type(por) == "table" and por.GetObjectType then return por, pf end
  return nil, pf
end

-- what the mark hangs on, and where: nil when there is nothing to hang it on (then it is not shown at all)
function S:Place()
  local place = R:Place()
  if place.effective == "portrait" then
    local por, pf = portraitRegion()
    if por then return { to = por, point = "CENTER", rel = "BOTTOMRIGHT", x = -5, y = 8, effective = "portrait", frame = pf } end
    if pf and pf.GetObjectType then return { to = pf, point = "CENTER", rel = "LEFT", x = 46, y = -14, effective = "portrait", frame = pf } end
  end
  local btn = Panoply.Minimap and Panoply.Minimap.button
  if btn and btn.IsShown and btn:IsShown() then
    return { to = btn, point = "CENTER", rel = "TOPRIGHT", x = -3, y = -3, effective = "minimap", frame = _G.Minimap or btn }
  end
  local mm = _G.Minimap
  if type(mm) == "table" and mm.GetObjectType then
    return { to = mm, point = "CENTER", rel = "BOTTOMLEFT", x = 14, y = 14, effective = "minimap", frame = mm }
  end
  return nil
end

-------------------------------------------------------------------------------
-- The list
-------------------------------------------------------------------------------
local function fitBox(fs, w) fs:SetWidth(w) return math.ceil(Skin.TextHeight(fs, w)) end

local function itemName(it)
  local info = C.ItemInfo and C.ItemInfo(it.link or it.id) or nil
  local name = info and info.name
  if not name and type(it.link) == "string" then name = it.link:match("%[(.-)%]") end
  name = name or (it.id and ("Item " .. it.id)) or "Item"
  local q = it.quality
  if q == nil and info then q = info.quality end
  return name, C.QualityColor(q)
end

-- one pooled row: made once, filled again for each entry
local function makeRow(content)
  local r = { frame = CreateFrame("Frame", nil, content) }
  local f = r.frame
  r.icon = CreateFrame("Button", nil, f)
  r.icon:SetSize(24, 24)
  r.iconTex = r.icon:CreateTexture(nil, "ARTWORK")
  r.iconTex:SetAllPoints(r.icon)
  r.title = Skin.Name(f, 13, Skin.colors.text)
  r.detail = Skin.Text(f, 11, Skin.colors.inkSoft)
  -- the item as icon + quality-coloured name (the icon shows the game's tooltip)
  r.chip = CreateFrame("Button", nil, f)
  r.chip:SetSize(16, 16)
  r.chipTex = r.chip:CreateTexture(nil, "ARTWORK")
  r.chipTex:SetAllPoints(r.chip)
  if r.chipTex.SetTexCoord then r.chipTex:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  r.chipName = Skin.Text(f, 11, Skin.colors.text)
  if r.chipName.SetWordWrap then r.chipName:SetWordWrap(true) end
  r.go = Skin.Button(f, "", S.BTN_MIN, 24, function() S:Go(r.entry) end, "", "")
  if r.go.SetPrimary then r.go:SetPrimary(true) end
  r.later = Skin.Button(f, "Not now", S.BTN_MIN, 22, function() S:NotNow(r.entry) end, "Not now", "")
  r.rule = f:CreateTexture(nil, "ARTWORK")
  Skin.Solid(r.rule, Skin.colors.hairline, 1)
  r.rule:SetHeight(1)
  return r
end

-- the one-click button of the tracking line: a secure button laid over the visible one. It is NOT a child of the list (a window that
-- holds a secure button cannot be hidden in a fight): it hangs on UIParent and is only anchored over the visible button. It is made
-- and changed OUT of a fight only (a protected frame cannot be); one click = one cast of the Find spell. In a fight the game's own
-- secure state driver hides it ("[combat]hide;show"); when the fight ends the driver shows it again and its OnShow puts it away at once
-- unless the list is open and wants it. Returns it, or nil when it cannot be made now.
function S:SecureOver(r, spellName)
  if inCombat() then return nil end
  local s = self.secure
  if not s then
    local ok, made = pcall(CreateFrame, "Button", "PanoplySuiteReminderTrack", UIParent, "SecureActionButtonTemplate")
    if not ok or not made then return nil end
    s = made
    s.panoplyLayoutSkip = true      -- an invisible click area exactly over the face; the face itself is what the layout checker reads
    s:SetFrameStrata("DIALOG")
    if s.RegisterForClicks then s:RegisterForClicks("AnyUp") end
    -- acts on the release whatever the game's key-down setting says (as the Turn off button and the profession rows do)
    s:SetAttribute("useOnKeyDown", false)
    -- the face under it still answers the mouse (hover, press, tooltip)
    for _, k in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
      s:SetScript(k, function() local face = s.panoplyFace local h = face and face:GetScript(k) if h then h(face) end end)
    end
    -- shown by the state driver after a fight: put away at once unless a line is waiting for it (the list's hiding clears that)
    s:SetScript("OnShow", function(self)
      if not S.secureWanted and not inCombat() then self:Hide() end
    end)
    if type(_G.RegisterStateDriver) == "function" then
      s.panoplyDriver = pcall(_G.RegisterStateDriver, s, "visibility", "[combat]hide;show")
    end
    self.secure = s
  end
  s:ClearAllPoints()
  s:SetAllPoints(r.go)
  s:SetFrameLevel((r.go:GetFrameLevel() or 1) + 20)
  s.panoplyFace = r.go
  s:SetAttribute("type", "spell")
  s:SetAttribute("spell", spellName)
  self.secureWanted = true
  s:Show()
  return s
end
function S:ReleaseSecure()
  self.secureWanted = nil
  local s = self.secure
  if not s or inCombat() then return end
  s:SetAttribute("type", nil)
  s:SetAttribute("spell", nil)
  s:ClearAllPoints()
  s:Hide()
  s.panoplyFace = nil
end

-- fills a row with one entry at y (negative, from the content's top); returns the row's height
function S:FillRow(r, e, y, w, buttonW)
  local PAD = S.PAD
  r.entry = e
  local f = r.frame
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", r.parent, "TOPLEFT", 0, y)
  f:SetWidth(w)
  -- icon: the item's own icon for an item, else the add-on's icon for the kind
  r.icon:ClearAllPoints()
  r.icon:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -9)
  local Icons = Panoply.Icons
  if e.item and Icons then
    Icons:Apply(r.iconTex, e.item.link or e.item.id)
    if r.iconTex.SetTexCoord then r.iconTex:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
    Icons:Attach(r.iconTex, e.item.link or e.item.id, { name = (itemName(e.item)) })
  else
    if Icons then Icons:Release(r.iconTex) Icons:Attach(r.iconTex, nil) end
    r.iconTex:SetTexture(iconPath(e.icon))
    if r.iconTex.SetTexCoord then r.iconTex:SetTexCoord(0, 1, 0, 1) end
  end
  -- the buttons first: the text column is what is left beside them
  local fix = e.fix or {}
  r.go.label:SetText(fix.label or "Open")
  -- the button is as wide as the caller says (one column of buttons), else as wide as its words; set once
  local gw = math.max(buttonW or 0, self:ButtonWidth(fix.label or "Open"))
  if gw > S.BTN_MAX then gw = Skin.FitButton(r.go, S.BTN_MAX, S.BTN_MAX) elseif r.go:GetWidth() ~= gw then r.go:SetWidth(gw) end
  r.go:ClearAllPoints()
  r.go:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -8)
  r.go.tip, r.go.tipBody = fix.label or "Open",
    fix.button and "One click turns it on for you. It is your click, not ours." or "Takes you to the fix."
  if r.later:GetWidth() ~= gw then r.later:SetWidth(gw) end
  r.later:ClearAllPoints()
  r.later:SetPoint("TOPRIGHT", r.go, "BOTTOMRIGHT", 0, -4)
  r.later.tip, r.later.tipBody = "Not now", S:NotNowTip()
  local goH = r.go:GetHeight() or 24
  local textX = PAD + 24 + 10
  local textW = w - textX - 12 - gw - PAD
  r.title:ClearAllPoints()
  r.title:SetPoint("TOPLEFT", f, "TOPLEFT", textX, -8)
  r.title:SetText(e.title)
  local th = fitBox(r.title, textW)
  local used = th
  r.detail:ClearAllPoints()
  r.detail:SetPoint("TOPLEFT", f, "TOPLEFT", textX, -(8 + th + 2))
  r.detail:SetText(e.line or "")
  local dh = (e.line and e.line ~= "") and fitBox(r.detail, textW) or 0
  if dh > 0 then r.detail:Show() else r.detail:Hide() end
  used = used + 2 + dh
  if e.item then
    local name, color = itemName(e.item)
    r.chip:ClearAllPoints()
    r.chip:SetPoint("TOPLEFT", f, "TOPLEFT", textX, -(8 + used + 5))
    if Icons then Icons:Apply(r.chipTex, e.item.link or e.item.id) end
    if r.chipTex.SetTexCoord then r.chipTex:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
    if Icons then Icons:Attach(r.chipTex, e.item.link or e.item.id, { name = name }) end
    r.chipName:SetTextColor(color[1], color[2], color[3], 1)
    r.chipName:SetText(name)
    -- a long name wraps onto more lines instead of being cut; the row grows with it
    local nameW = math.min(textW - 21, math.ceil(Skin.TextWidth(r.chipName)) + 2)
    r.chipName:SetWidth(nameW)
    local nameH = math.ceil(Skin.TextHeight(r.chipName, nameW))
    r.chipName:ClearAllPoints()
    r.chipName:SetPoint("TOPLEFT", r.chip, "TOPRIGHT", 5, nameH < 16 and -math.floor((16 - nameH) / 2) or 0)
    r.chip:Show() r.chipName:Show()
    used = used + 5 + math.max(16, nameH)
  else
    if Icons then Icons:Attach(r.chipTex, nil) end
    r.chip:Hide() r.chipName:Hide()
  end
  -- the tracking line's secure button, over "Turn on Find Herbs"
  if fix.button and fix.button.type == "spell" then
    self:SecureOver(r, fix.button.name or fix.button.spell)
  end
  local h = math.max(used + 16, 8 + goH + 4 + (r.later:GetHeight() or 22) + 8)
  r.rule:ClearAllPoints()
  r.rule:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -h)
  r.rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -h)
  f:SetHeight(h + 1)
  f:Show()
  return h
end

-- how wide a button must be for these words (the kit's own sum: the words and a margin each side), within S.BTN_MIN and S.BTN_MAX
function S:ButtonWidth(words)
  local m = self.measure
  if not m then
    m = Skin.Text(UIParent, 12, nil, nil, "semi")
    if m.SetWordWrap then m:SetWordWrap(false) end
    m:Hide()
    self.measure = m
  end
  m:SetText(words)
  return math.max(S.BTN_MIN, math.min(S.BTN_MAX, math.ceil(Skin.TextWidth(m) + 2 * Skin.SP.m)))
end

-- the words under the list: how long "Not now" hides a line
function S:NotNowTip()
  local how = R:SnoozeFor()
  local len = how == "session" and "until you log out" or ("for " .. D.SNOOZE[how].label)
  return "Hides this " .. len .. ". Turn it off for good in the reminder settings."
end
function S:FootText()
  local how = R:SnoozeFor()
  local len = how == "session" and "until you log out" or ("for " .. D.SNOOZE[how].label)
  return "Not now hides a line " .. len .. ". Nothing is done for you: every button waits for your click."
end

-- the card, made once
function S:MakeCard()
  if self.card then return self.card end
  local PAD = S.PAD
  local card = Skin.Card(UIParent)
  card:SetFrameStrata("DIALOG")
  card:SetClampedToScreen(true)
  if card.EnableMouse then card:EnableMouse(true) end
  if card.panoplyBg then local c = Skin.colors.panel card.panoplyBg:SetVertexColor(c[1], c[2], c[3], 1) card.panoplyBg:SetAlpha(1) end
  card.head = Skin.Heading(card, 15, "Waiting for you")
  card.head:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -12)
  card.count = Skin.Text(card, 11, Skin.colors.inkSoft)
  card.count:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -15)
  card.rule = card:CreateTexture(nil, "ARTWORK")
  Skin.Solid(card.rule, Skin.colors.hairline, 1)
  card.rule:SetHeight(1)
  card.rule:SetPoint("TOPLEFT", card, "TOPLEFT", PAD, -38)
  card.rule:SetPoint("TOPRIGHT", card, "TOPRIGHT", -PAD, -38)
  card.scroll = Skin.ScrollArea(card)
  card.scroll:SetPoint("TOPLEFT", card, "TOPLEFT", 0, -42)
  card.settings = Skin.Button(card, "Reminder settings", 150, 24, function() S:OpenSettings() end, "Reminder settings",
    "Choose which reminders show, and where the ! sits.")
  card.foot = Skin.Text(card, 10, Skin.colors.inkSoft)
  card:Hide()
  -- however the card hides (Esc through the pop-up manager, Close, the settings opening, an empty list) the one-click button goes with
  -- it. ReleaseSecure changes nothing in a fight: the game's state driver has hidden the button there, and its OnShow puts it away after.
  card:HookScript("OnHide", function() S:ReleaseSecure() end)
  -- Esc closes it, like the game's own windows (through the pop-up manager, which owns the game's Esc list)
  _G.PanoplySuiteReminderList = card
  function card:GetName() return "PanoplySuiteReminderList" end
  if Skin.Popups and Skin.Popups.Special then Skin.Popups:Special("PanoplySuiteReminderList") end
  self.card = card
  return card
end

-- the most height the rows may take before they scroll
local function viewLimit()
  local h = (_G.UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 768
  return math.max(160, math.min(420, math.floor(h * 0.5)))
end

-- draws the list. The line with the one-click button (tracking) is pinned at the top, outside the scrolling part, so the secure
-- button over it is always wholly in view. The other lines are laid out first, then the view is as many WHOLE rows as fit (no half
-- row, no empty band); the rest scroll.
function S:BuildList(list)
  local card = self:MakeCard()
  local w = S.LIST_W
  local sf = card.scroll
  local content = sf.content
  local cw = w - 12
  card:SetWidth(w)
  card.count:SetText(#list == 1 and "1 reminder" or (#list .. " reminders"))
  card.head:SetWidth(w - 150)
  local pinned, rest = nil, {}
  for _, e in ipairs(list) do
    if e.fix and e.fix.button and not pinned then pinned = e else rest[#rest + 1] = e end
  end
  -- the pinned line
  local hp = 0
  card.pin = card.pin or makeRow(card)
  -- the scrolling lines' buttons are one column as wide as the widest of them (the pinned line has its own width: its words are the longest)
  local widest = 0
  for _, e in ipairs(rest) do widest = math.max(widest, self:ButtonWidth(e.fix and e.fix.label or "Open")) end
  if pinned then
    card.pin.parent = card
    hp = self:FillRow(card.pin, pinned, -42, w) + 1
  end
  for i, e in ipairs(rest) do
    if not self.rows[i] then self.rows[i] = makeRow(content) end
    self.rows[i].parent = content
  end
  if not pinned then
    card.pin.frame:Hide()
    card.pin.entry = nil
    local I = Panoply.Icons
    if I then I:Attach(card.pin.iconTex, nil) I:Attach(card.pin.chipTex, nil) end
    self:ReleaseSecure()
  end
  -- the scrolling lines
  local y, heights, stops = 0, {}, { 0 }
  for i, e in ipairs(rest) do
    local h = self:FillRow(self.rows[i], e, y, cw, widest)
    heights[i] = h + 1
    y = y - (h + 1)
    stops[#stops + 1] = -y
  end
  stops[#stops] = nil
  -- where each line starts: scrolling stops on a line, so no line is cut at the top or the bottom edge
  sf.panoplyStops = function() return stops end
  for i = #rest + 1, #self.rows do
    local r = self.rows[i]
    if r.frame:IsShown() then r.frame:Hide() end
    local I = Panoply.Icons
    if I then I:Attach(r.chipTex, nil) I:Attach(r.iconTex, nil) end
    r.entry = nil
  end
  local total = -y
  local view, acc, fit = math.max(90, viewLimit() - hp), 0, 0
  if total <= view then
    acc, fit = total, #rest
  else
    for i, h in ipairs(heights) do
      if acc + h > view then break end
      acc = acc + h
      fit = i
    end
    if fit == 0 then acc, fit = heights[1] or view, 1 end
  end
  if #rest == 0 then
    sf:Hide()
    acc = 0
  else
    sf:Show()
    sf:ClearAllPoints()
    sf:SetPoint("TOPLEFT", card, "TOPLEFT", 0, -42 - hp)
    sf:SetSize(w, acc)
    content:SetWidth(cw)
    content:SetHeight(total)
    sf:SetContentHeight(total)
  end
  card.visibleRows = fit + (pinned and 1 or 0)
  local foot = -42 - hp - acc - 8
  card.settings:ClearAllPoints()
  card.settings:SetPoint("TOPLEFT", card, "TOPLEFT", 14, foot)
  card.foot:ClearAllPoints()
  card.foot:SetPoint("TOPLEFT", card.settings, "BOTTOMLEFT", 0, -8)
  card.foot:SetWidth(w - 28)
  card.foot:SetText(self:FootText())
  local fh = math.ceil(Skin.TextHeight(card.foot, w - 28))
  card:SetSize(w, 42 + hp + acc + 8 + 24 + 8 + fh + 12)
  -- the list follows the player's Window size like every window of the add-on (never bigger than the screen)
  local W = Panoply.Windows
  if W and W.ScaleFor and not inCombat() then card:SetScale(W:ScaleFor(card)) end
  self:PlaceCard()
end

function S:PlaceCard()
  local card, where = self.card, self:Place()
  if not (card and where) then return end
  card:ClearAllPoints()
  if where.effective == "portrait" and where.frame then
    card:SetPoint("TOPLEFT", where.frame, "BOTTOMLEFT", 0, -10)
  else
    card:SetPoint("TOPRIGHT", where.frame or where.to, "BOTTOMRIGHT", 0, -24)
  end
end

function S:IsOpen() return self.card ~= nil and self.card:IsShown() end

function S:Close()
  self.secureWanted = nil
  if self.card and self.card:IsShown() then self.card:Hide() end
  self:ReleaseSecure()
end

function S:Open()
  if inCombat() or self.fight then return false end
  local list = R:List()
  if #list == 0 then return false end
  self:BuildList(list)
  self.card:Show()
  return true
end

function S:Toggle()
  if self:IsOpen() then self:Close() return end
  self:Open()
end

-------------------------------------------------------------------------------
-- What the buttons do
-------------------------------------------------------------------------------
-- "the fix": opens its page as one step of Back / Forward and closes the list. (The tracking line has no page: its button is secure.)
function S:Go(e)
  if type(e) ~= "table" then return false end
  if e.fix and e.fix.button then return false end
  self:Close()
  return R:Open(e)
end

-- "Not now": hides this line for the length the player chose; the list is drawn again without it
function S:NotNow(e)
  if type(e) ~= "table" then return false end
  local ok = R:Snooze(e.key)
  self:Update()
  return ok
end

function S:OpenSettings()
  self:Close()
  if Panoply.Menu and Panoply.Menu.OpenGear then Panoply.Menu:OpenGear("home", "reminders") end
end

-------------------------------------------------------------------------------
-- Keeping the mark and the list right
-------------------------------------------------------------------------------
-- the mark and the list follow R:List(); in a fight both are hidden (the engine's list is empty then too)
function S:Update(list)
  if inCombat() or self.fight then
    if self.mark and self.mark:IsShown() then self.mark:Hide() end
    self:Close()
    return
  end
  list = list or R:List()
  if #list == 0 then
    if self.mark and self.mark:IsShown() then self.mark:Hide() end
    self:Close()
    return
  end
  local where = self:Place()
  if not where then
    if self.mark and self.mark:IsShown() then self.mark:Hide() end
    self:Close()
    return
  end
  local b = self:MakeMark()
  b:ClearAllPoints()
  b:SetPoint(where.point, where.to, where.rel, where.x, where.y)
  b.shownAt = where.effective
  b.tipBody = (#list == 1 and "1 reminder is waiting." or (#list .. " reminders are waiting.")) .. " Click to see " .. (#list == 1 and "it." or "them.")
  b:Show()
  if self:IsOpen() then self:BuildList(list) end
end

-- starts listening (once); the engine's minute timer starts with its first listener
function S:Start()
  if self.started then return end
  self.started = true
  self.unlisten = R:Subscribe(function(list) S:Update(list) end)
  Panoply:Listen("OPTION_CHANGED", function(key)
    if key == "reminderPlace" or key == "minimapButton" or key == "windowScale" then S:Update() end
  end)
  -- The game sends PLAYER_REGEN_DISABLED just BEFORE InCombatLockdown() turns true, so the fight is taken from the event itself:
  -- the mark and the list go at once (a plain frame, never blocked) and stay away until PLAYER_REGEN_ENABLED
  Panoply:On("PLAYER_REGEN_DISABLED", function() S.fight = true S:Update() end)
  Panoply:On("PLAYER_REGEN_ENABLED", function() S.fight = nil S:Update() end)
  self:Update()
end

Panoply:On("PLAYER_ENTERING_WORLD", function() S:Start() S:Update() end)
