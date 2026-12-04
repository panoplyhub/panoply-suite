-- Farm Finder: "Farm again · last 5". A small list that opens from the suite's
-- minimap button (Alt-click; UI/Minimap.lua) and from the game's add-on compartment where the client has one (guarded: a client without
-- AddonCompartmentFrame simply has no entry). Each row: the item, its route or source, what it gathered of its goal and when ("today",
-- "yesterday", "3 days ago", "last week": no dates). A click starts the farm bar again with that goal and route (Items.lua FI.FarmAgain).
-- Open Farm opens the menu's Farm page; Clear list empties it. Plain frames only. The list is PanoplySuiteCharDB.farmRecent (Items.lua).
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local FF = Panoply.FarmFinder
local FI = FF.Items
local RC = { NAME = "PanoplySuiteFarmRecent", W = 400, ROW = 46 }
FF.Recent = RC

RC.WORDS = { title = "Farm again · last 5", open = "Open Farm", clear = "Clear list", none = "Nothing farmed yet. Pick an item on the Farm page and press Farm this.",
  compartment = "Panoply Suite: farm again", compartmentTip = "Your last five farm targets. Click one to start its farm bar again." }

function RC:Create()
  if self.frame then return self.frame end
  local f = CreateFrame("Frame", RC.NAME, UIParent)
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  f:EnableMouse(true)
  Skin.Panel(f, nil, nil, "M", true)
  Skin.Opaque(f)
  f.title = Skin.Ink(f, 13, Skin.colors.inkTitle)
  f.rows = {}
  f.open = Skin.Button(f, RC.WORDS.open, 110, 28, function() f:Hide() if FF.Window then FF.Window:Open() end end, RC.WORDS.open,
    "The Farm page: every item, where it comes from and Farm this.")
  f.open:SetSelected(true)
  f.clear = Skin.Button(f, RC.WORDS.clear, 100, 28, function() FI.ClearRecent() RC:Refresh() end, RC.WORDS.clear,
    "Empties this list. Your farm history and goals stay as they are.")
  f.none = Skin.Ink(f, 11, Skin.colors.inkSoft)
  f.line = f:CreateTexture(nil, "ARTWORK")
  Skin.Solid(f.line, Skin.colors.hairline, 1)
  f:Hide()
  if Skin.Popups and Skin.Popups.Adopt then Skin.Popups:Adopt(f, { owner = function() return RC.owner end }) end
  self.frame = f
  return f
end

local function row(f, i)
  local b = f.rows[i]
  if b then return b end
  b = CreateFrame("Button", nil, f)
  b.panoplyBox = true
  b.bg = Skin.Box(b, "S", { fill = Skin.colors.bgHigh, fillA = 1, line = false })
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(30, 30)
  b.name = Skin.Ink(b, 12, Skin.colors.ink)
  b.route = Skin.Ink(b, 10, Skin.colors.inkSoft)
  b.got = Skin.Ink(b, 10, Skin.colors.ink)
  b.when = Skin.Ink(b, 9, Skin.colors.inkSoft)
  for _, fs in ipairs({ b.got, b.when }) do
    if fs.SetJustifyH then fs:SetJustifyH("RIGHT") end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
  end
  -- (0.9.9.8.1, the hover rule: the row also shows the game's own tooltip of the item it farms)
  b:SetScript("OnEnter", function(self)
    self.bg:Show()
    local e = self.rec and FI.Get(self.rec.key)
    if e and FF.Window and FF.Window.ItemTip then FF.Window.ItemTip(self, e) end
  end)
  b:SetScript("OnLeave", function(self) if not self.first then self.bg:Hide() end Panoply.Icons:HideTip() end)
  b:SetScript("OnClick", function(self)
    local rec = self.rec
    f:Hide()
    if rec then
      local ok, why = FI.FarmAgain(rec)
      if not ok and why then Panoply:Print(why) end
    end
  end)
  f.rows[i] = b
  return b
end

-- the words of one row's right side (the wording table: a target is a note, never a cap): "11 collected",
-- "21 collected · target 20"
function RC.GotText(rec)
  local got = rec.live or rec.got or 0
  if rec.count and rec.count > 0 then return ("%d collected · target %d"):format(got, rec.count) end
  return ("%d collected"):format(got)
end

function RC:Refresh()
  local f = self.frame
  if not f then return end
  local W, pad = RC.W, 12
  local inner = W - 2 * pad
  f.title:SetText(RC.WORDS.title) f.title:ClearAllPoints() f.title:SetPoint("TOPLEFT", f, "TOPLEFT", pad + 4, -12) f.title:SetWidth(inner - 8)
  local y = 12 + Skin.TextHeight(f.title, inner - 8) + 8
  local list = FI.Recent()
  for i = 1, math.max(#list, #f.rows) do
    local rec = list[i]
    if rec and i <= FI.RECENT_MAX then
      local b = row(f, i)
      b.rec, b.first = rec, i == 1
      if i == 1 then b.bg:Show() else b.bg:Hide() end
      local e = FI.Get(rec.key)
      local qc = FF.Window and FF.Window.QUALITY[rec.quality or (e and e.quality) or 1] or Skin.colors.ink
      b.name:SetTextColor(qc[1], qc[2], qc[3], 1)
      if FF.Window and FF.Window.ItemIcon and e then
        local c = FI.CAT[e.cat or ""] or (e.alsoIn and FI.CAT[e.alsoIn])
        FF.Window.ItemIcon(b.icon, e, c and c.icon or nil)
      else b.icon:SetTexture(Skin.UNKNOWN_ITEM) end
      b.got:SetWidth(0) b.got:SetText(RC.GotText(rec))
      b.when:SetWidth(0) b.when:SetText(FI.When(rec.t))
      local rw = math.ceil(math.max(Skin.TextWidth(b.got), Skin.TextWidth(b.when))) + 2
      local tx = 8 + 30 + 10
      local tw = inner - tx - 8 - rw - 8
      b.name:SetText(rec.name or "?") b.name:SetWidth(tw)
      b.route:SetText(rec.route or "") b.route:SetWidth(tw)
      local nh, rh = Skin.TextHeight(b.name, tw), Skin.TextHeight(b.route, tw)
      local h = math.max(RC.ROW, math.ceil(nh + rh + 12))
      b:SetSize(inner, h)
      b:ClearAllPoints() b:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
      b.icon:ClearAllPoints() b.icon:SetPoint("LEFT", b, "LEFT", 8, 0)
      b.name:ClearAllPoints() b.name:SetPoint("TOPLEFT", b, "TOPLEFT", tx, -6)
      b.route:ClearAllPoints() b.route:SetPoint("TOPLEFT", b, "TOPLEFT", tx, -6 - nh)
      b.got:SetWidth(rw) b.got:ClearAllPoints() b.got:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -6)
      b.when:SetWidth(rw) b.when:ClearAllPoints() b.when:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -6 - Skin.TextHeight(b.got, rw))
      b:Show()
      y = y + h + 2
    elseif f.rows[i] then
      f.rows[i]:Hide()
    end
  end
  if #list == 0 then
    f.none:SetText(RC.WORDS.none) f.none:ClearAllPoints() f.none:SetPoint("TOPLEFT", f, "TOPLEFT", pad + 4, -y) f.none:SetWidth(inner - 8)
    f.none:Show()
    y = y + Skin.TextHeight(f.none, inner - 8) + 8
  else
    f.none:Hide()
  end
  y = y + 4
  f.line:ClearAllPoints() f.line:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y) f.line:SetSize(inner, 1)
  y = y + 8
  f.open:ClearAllPoints() f.open:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  f.clear:ClearAllPoints() f.clear:SetPoint("TOPLEFT", f.open, "TOPRIGHT", 8, 0)
  if #list == 0 then f.clear:SetEnabledLook(false) else f.clear:SetEnabledLook(true) end
  y = y + 28 + 12
  f:SetSize(W, y)
end

-- open the list under the frame it was opened from (the minimap button), or toggle it shut
function RC:Toggle(owner)
  local f = self:Create()
  if f:IsShown() then f:Hide() return nil end
  self.owner = owner
  self:Refresh()
  f:ClearAllPoints()
  if owner and owner.GetCenter then
    f:SetPoint("TOPRIGHT", owner, "BOTTOMLEFT", 8, -4)
  else
    f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -240, -170)
  end
  f:Show()
  if f.Raise then f:Raise() end
  return f
end

-- the game's add-on compartment (newer clients only): one entry that opens this list. Combat-log fix: the
-- entry is the TOC's own (## AddonCompartmentFunc / FuncOnEnter / FuncOnLeave in every PanoplySuite TOC, beside its ## IconTexture), with
-- these three global functions; nothing calls AddonCompartmentFrame:RegisterAddon at login any more. Their names are Panoply Suite's own:
-- the bundled guide engine's are PanoplyGuide_OnAddonCompartment* (Engine/PanoplyGuideVoice.lua), so the two never clash.
RC.COMPARTMENT_FUNCS = { "PanoplySuite_OnAddonCompartmentClick", "PanoplySuite_OnAddonCompartmentEnter", "PanoplySuite_OnAddonCompartmentLeave" }
_G.PanoplySuite_OnAddonCompartmentClick = function() RC:Toggle(Panoply.Minimap and Panoply.Minimap.button or nil) end
_G.PanoplySuite_OnAddonCompartmentEnter = function(_, button)
  local GT = _G.GameTooltip
  if not (GT and button) then return end
  GT:SetOwner(button, "ANCHOR_LEFT")
  GT:SetText(RC.WORDS.compartment, 0.95, 0.84, 0.55, 1, true)
  GT:AddLine(RC.WORDS.compartmentTip, 0.9, 0.9, 0.88, true)
  GT:Show()
end
_G.PanoplySuite_OnAddonCompartmentLeave = function() if _G.GameTooltip then GameTooltip:Hide() end end

Panoply:Listen("FARM_ITEMS_CHANGED", function() if RC.frame and RC.frame:IsShown() then RC:Refresh() end end)
Panoply:Listen("FARM_SESSION_CHANGED", function() if RC.frame and RC.frame:IsShown() then RC:Refresh() end end)
