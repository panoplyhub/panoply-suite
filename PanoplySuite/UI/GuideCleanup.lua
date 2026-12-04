-- The guide window's Clean up section (UI/MainFrame.lua docks it under Trip, Up next and Profession, with
-- the same folding header). One row a leftover quest or quest item, each with a checkbox, then the Clean Up button. An item is
-- asked about in the section itself: the button row becomes Destroy / Cancel. Nothing is worked out here: what is listed and what
-- a click does are Engine/GuideCleanup.lua's (GC:List, :CleanUp, :Confirm, :Cancel), one entry a click.
-- The question the guide asks by itself is shown here too (CS:Ask): one of the game's own boxes, Yes / No; what is asked and what an
-- answer does are Engine/GuideCleanup.lua's as well (GC:AskNext, :Answer).
local ADDON, Panoply = ...
local Skin = Panoply.Skin
local GC = Panoply.GuideCleanup
local CS = { rows = {} }
Panoply.GuideCleanupUI = CS

CS.BUTTON = "Clean Up"
CS.BUTTON_TIP = "Cleans the first ticked entry: a quest is abandoned; an item is asked about first. One entry a click."
CS.DESTROY, CS.CANCEL = "Destroy", "Cancel"
CS.DESTROY_TIP = "Destroys this one item. It cannot be brought back."
CS.CANCEL_TIP = "Keeps the item in your bags and unticks it."
CS.ROW_TIP = "Ticked: Clean Up takes this entry. Untick it to keep it."

local function redraw()
  local UI = Panoply.UI
  if UI and UI.frame then UI:Refresh() end
end

-- The section's own frame and its fixed parts, made with the guide window (its rows are made as the list needs them).
function CS:Create(parent)
  if self.box then return self.box end
  local box = CreateFrame("Frame", nil, parent)
  box:SetSize(10, 10)
  self.box = box
  self.note = Skin.Ink(box, 11, Skin.colors.warn)
  if self.note.SetJustifyH then self.note:SetJustifyH("LEFT") end
  self.clean = Skin.Button(box, CS.BUTTON, 90, 22, function() GC:CleanUp() end, CS.BUTTON, CS.BUTTON_TIP)
  self.destroy = Skin.Button(box, CS.DESTROY, 80, 22, function() GC:Confirm() end, CS.DESTROY, CS.DESTROY_TIP)
  -- skin v3: a dark red fill with a warm line (Skin.BUTTON_STATE.danger_*), as the Replan clean-up's Confirm
  self.destroy.panoplyDanger = true
  if self.destroy.Paint then self.destroy:Paint("up") end
  self.destroy.label:SetTextColor(1, 0.86, 0.8, 1)
  self.cancel = Skin.Button(box, CS.CANCEL, 70, 22, function() GC:Cancel() end, CS.CANCEL, CS.CANCEL_TIP)
  self.buttons = { self.clean, self.destroy, self.cancel }
  box:Hide()
  return box
end

local function row(i)
  local r = CS.rows[i]
  if r then return r end
  local p = CS.box
  r = {}
  r.check = Skin.Check(p, "", { get = function() return r.entry ~= nil and GC:Checked(r.entry) end,
                                  set = function(v) if r.entry then GC:SetChecked(r.entry, v) end end },
    function() GC.note = nil redraw() end, CS.ROW_TIP)
  r.icon = p:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(16, 16)
  r.why = Skin.Ink(p, 11, Skin.colors.inkSoft)
  if r.why.SetJustifyH then r.why:SetJustifyH("LEFT") end
  CS.rows[i] = r
  return r
end

function CS:Hide()
  if self.box then self.box:Hide() end
end

-- Lay the open section out at (x, y) under f's top left, `inner` wide. Returns the height it takes.
function CS:Layout(f, x, top, inner)
  local box, SP, TH = self.box, Skin.SP, Skin.TextHeight
  local list = GC.entries
  local y = 0
  for i, e in ipairs(list) do
    local r = row(i)
    r.entry = e
    local item = e.kind == "item"
    local fs = r.check.label
    -- a row is used again for another entry: its label starts as one line beside the box
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    fs:SetWidth(0) fs.hasW = nil
    if fs.SetHeight then fs:SetHeight(0) end
    fs.hasH = nil
    fs:ClearAllPoints(); fs:SetPoint("LEFT", r.check, "RIGHT", 9, 0)
    fs:SetText(item and GC.ItemWords(e) or e.title)
    r.check.tip = item and e.name or e.title
    r.check:ClearAllPoints(); r.check:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -y)
    -- Skin.Check:FitLabel uses Skin.TextHeight, which can reserve a line the wrap does not use.
    -- Measure the real wrap (Skin.WrapMeasure) so a two-line title sits tight above its reason.
    local avail = inner - 27 - (item and 20 or 0) - 2
    local lh
    local lines, lineH = Skin.WrapMeasure(fs, avail)
    if lines and lineH and lines > 1 then
      if fs.SetWordWrap then fs:SetWordWrap(true) end
      fs:SetWidth(avail)
      lh = math.max(18, lines * lineH)
      if fs.SetHeight then fs:SetHeight(lh) end
      fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", r.check, "TOPRIGHT", 9, 0)
      if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
      if r.check.SetHitRectInsets then r.check:SetHitRectInsets(0, -(avail + 9), 0, 0) end
    elseif lines == 1 or lines == 0 then
      local tw = Skin.TextWidth(fs)
      if r.check.SetHitRectInsets then r.check:SetHitRectInsets(0, -(math.min(tw, avail) + 9), 0, 0) end
      lh = 18
    else
      local _, h = r.check:FitLabel(avail)
      lh = h
    end
    r.check:Refresh()
    r.check:Show(); fs:Show()
    if item then
      -- the item picture is always the game's own icon (as the Replan clean-up draws it)
      Panoply.Icons:Apply(r.icon, e.link or e.itemID, e.icon)
      r.icon:ClearAllPoints(); r.icon:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, -y - 1)
      r.icon:Show()
      -- (0.9.9.8.1, the hover rule: the item's own game tooltip on its picture)
      Panoply.Icons:Attach(r.icon, e.link or e.itemID, { name = e.name })
    else
      Panoply.Icons:Release(r.icon)
      r.icon:Hide()
      Panoply.Icons:Attach(r.icon, nil)
    end
    y = y + math.max(18, lh) + 2
    local ww = inner - 27 - 2
    r.why:SetText(e.why); r.why:SetWidth(ww)
    r.why:ClearAllPoints(); r.why:SetPoint("TOPLEFT", box, "TOPLEFT", 27, -y)
    r.why:Show()
    y = y + TH(r.why, ww) + SP.s
  end
  for i = #list + 1, #self.rows do
    local r = self.rows[i]
    r.entry = nil
    r.check:Hide(); r.check.label:Hide(); r.icon:Hide(); r.why:Hide()
    Panoply.Icons:Attach(r.icon, nil)
  end
  local note = GC.note
  if note and note ~= "" then
    self.note:SetText(note); self.note:SetWidth(inner - 2)
    self.note:ClearAllPoints(); self.note:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -y)
    self.note:Show()
    y = y + TH(self.note, inner - 2) + SP.s
  else
    self.note:SetText(""); self.note:Hide()
  end
  -- Clean Up, or the question about one item: Destroy / Cancel
  local asking = GC.pending ~= nil
  local flow = {}
  for b, on in pairs({ [self.clean] = not asking, [self.destroy] = asking, [self.cancel] = asking }) do
    b.panoplyFlowSkip = not on or nil
    if on then b:Show() else b:Hide() end
  end
  for _, b in ipairs(self.buttons) do if not b.panoplyFlowSkip then flow[#flow + 1] = b end end
  y = y + Skin.FlowButtons(box, flow, 0, -y, inner, 6, 60)
  box:ClearAllPoints(); box:SetPoint("TOPLEFT", f, "TOPLEFT", x, top)
  box:SetSize(inner, y)
  box:Show()
  return y
end

-------------------------------------------------------------------------------
-- The question the guide asks by itself: one of the game's own boxes
-------------------------------------------------------------------------------
-- Show the box for `ask` (GC:AskNext made it; ask.text is the question). Returns true when the game put it on screen.
-- Escape does not close it: only the click on Yes or No answers, so a No is always the player's own.
function CS:Ask(ask)
  local dialogs, show = _G.StaticPopupDialogs, _G.StaticPopup_Show
  if type(dialogs) ~= "table" or type(show) ~= "function" then return false end
  if not dialogs[GC.POPUP] then
    dialogs[GC.POPUP] = {
      text = "%s",
      button1 = GC.YES,
      button2 = GC.NO,
      OnAccept = function(_, data) GC:Answer(data, true) end,
      OnCancel = function(_, data, reason) GC:Answer(data, false, reason) end,
      OnHide = function(_, data) GC:AskClosed(data) end,
      timeout = 0,
      whileDead = false,
      hideOnEscape = false,
      preferredIndex = 3,
    }
  end
  local ok, dialog = pcall(show, GC.POPUP, ask.text, nil, ask)
  if not ok then Panoply:Debug("clean-up question", dialog) return false end
  return dialog ~= nil and dialog ~= false
end

-- Take the box away (GC:StopAsking: a fight, a loading screen, the setting turned off, its entry gone).
function CS:StopAsk()
  local hide = _G.StaticPopup_Hide
  if type(hide) ~= "function" then return false end
  local ok, err = pcall(hide, GC.POPUP)
  if not ok then Panoply:Debug("clean-up question", err) end
  return ok
end
