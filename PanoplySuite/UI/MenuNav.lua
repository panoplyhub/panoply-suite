-- Panoply Suite one-window menu: the left list of pages (open a page, Edit pages: drag, hide, reset),
-- and "All settings", the one search box that finds any setting and jumps to it.
local ADDON, Panoply = ...
local Menu = Panoply.Menu
local Skin, Cat = Panoply.Skin, Panoply.Catalog
local SP = Skin.SP

local ROW_W, ROW_H, ROW_GAP = 188, 34, 4
-- The list grew (Class Guide, At your level, Miscellaneous, Forever Legacy) past what the window holds at the full row height.
-- When the rows would run under the buttons at the bottom, they get shorter (never under MIN_ROW_H) and closer; the window stays its size.
-- 25, so 15 rows (in a group, or with a plan waiting) fit the standard window at 1.3x text
local MIN_ROW_H, MIN_ROW_GAP = 25, 2

-------------------------------------------------------------------------------
-- The left list
-------------------------------------------------------------------------------
local function makeRow(list, page)
  local row = Skin.Tab(list, page.label, ROW_W, function() Menu:RowClick(page.key) end, page.label, page.help or page.text, page.icon, true)
  row:SetHeight(ROW_H)
  row.page = page
  row.tipBody0 = page.help or page.text
  -- the full menu keeps the tip above its row as before; the thin rail and auto's open list put it beside the row (the page's side)
  row.tipAnchor = function(GT, owner) GT:SetOwner(owner, Menu:EffectiveMode() == "full" and "ANCHOR_TOP" or "ANCHOR_RIGHT") end
  row.label:ClearAllPoints(); row.label:SetPoint("LEFT", row, "LEFT", 36, 0)
  if row.label.SetJustifyH then row.label:SetJustifyH("LEFT") end
  if row.icon then row.icon:ClearAllPoints(); row.icon:SetPoint("LEFT", row, "LEFT", 10, 0) end
  row.tag = Skin.Text(row, 10, Skin.colors.dim)
  row.tag:SetPoint("RIGHT", row, "RIGHT", -10, 0)
  if row.tag.SetJustifyH then row.tag:SetJustifyH("RIGHT") end
  if row.tag.SetWordWrap then row.tag:SetWordWrap(false) end
  -- A small dot while the page has something that needs you (an "act" alert of the shared
  -- registry, Core/Alerts.lua). It used to mark the pages that come and go; those are simply in the list while they are useful.
  row.dot = row:CreateTexture(nil, "OVERLAY")
  row.dot:SetTexture(Skin.TEX.CircleMask); row.dot:SetSize(8, 8)
  row.dot:SetVertexColor(Skin.colors.warn[1], Skin.colors.warn[2], Skin.colors.warn[3], 1)
  row.dot:SetPoint("RIGHT", row, "RIGHT", -14, 0)
  row.dot:Hide()
  row.grip = Skin.Grip(row)
  row.grip:SetPoint("LEFT", row, "LEFT", 6, 0)
  row.eye = Skin.IconButton(row, "Eye", 22, function() Menu:SetHidden(page.key, not Menu:IsHidden(page.key)) end,
    "Hide or show this page", "A hidden page waits under Hidden. Search and /panoply still reach it.")
  row.eye:SetPoint("RIGHT", row, "RIGHT", -6, 0)
  -- the row is a drag handle only while Edit pages is open (BeginEdit / EndEdit): the open auto list lies over the page's buttons
  row:SetScript("OnDragStart", function() if Menu.editing then Menu:StartDrag(page.key) end end)
  row:SetScript("OnDragStop", function() Menu:StopDrag() end)
  return row
end

function Menu:BuildList(list)
  self.rows = {}
  -- The rows and the section labels sit in a scroll area above the buttons. They get shorter first (down to
  -- MIN_ROW_H); when even that does not fit (the smallest window, many pages, large text) the list scrolls, like a page does.
  local sc = Skin.ScrollArea(list)
  sc:SetPoint("TOPLEFT", list, "TOPLEFT", 0, 0)
  sc:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, 28 + SP.s)
  self.listScroll = sc
  local holder = sc.content
  holder:SetWidth(ROW_W)
  self.listHolder = holder
  for _, page in ipairs(Cat.PAGES) do self.rows[page.key] = makeRow(holder, page) end
  local edge = list:CreateTexture(nil, "ARTWORK")
  Skin.Solid(edge, Skin.colors.hairline, 1)
  edge:SetWidth(1)
  edge:SetPoint("TOPRIGHT", list, "TOPRIGHT", 5, 0); edge:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 5, 0)
  self.listEdge = edge
  self.hiddenLabel = Skin.Label(holder, 9, Skin.colors.inkSoft); self.hiddenLabel:SetText("HIDDEN")
  -- The section labels, in the same muted small capitals as HIDDEN
  self.secLabels = {}
  for _, sec in ipairs(Cat.NAV_SECTIONS) do
    local l = Skin.Label(holder, 9, Skin.colors.inkSoft)
    l:SetText(sec.label:upper())
    self.secLabels[sec.key] = l
  end
  self.dropLine = holder:CreateTexture(nil, "OVERLAY")
  Skin.Solid(self.dropLine, Skin.colors.accent, 1)
  self.dropLine:SetHeight(3); self.dropLine:SetWidth(ROW_W - 12); self.dropLine:Hide()
  self.editBtn = Skin.Button(list, "Edit pages", ROW_W, 28, function() Menu:BeginEdit() end, "Edit pages", Cat.UI_HELP.editPages)
  self.resetBtn = Skin.Button(list, "Reset order", ROW_W, 28, function() Menu:ResetOrder() end, "Reset order",
    "Back to the order Panoply Suite ships the pages in, with none hidden.")
  self.doneBtn = Skin.Button(list, "Done", ROW_W, 28, function() Menu:EndEdit() end, "Done", "Leave Edit pages.")
  self.doneBtn.panoplyAccent = true
  self.listButtons = { self.editBtn, self.resetBtn, self.doneBtn }
  -- r095: the buttons sit above the list's rows (scroll area, its content, the row: three levels down), so a row scrolled
  -- under them (the smallest window) never takes their click
  if list.GetFrameLevel then
    for _, b in ipairs(self.listButtons) do if b.SetFrameLevel then b:SetFrameLevel(list:GetFrameLevel() + 8) end end
  end
  self:BuildModeControls(list)
end

-- the small word at the right of a row: Soon, or Off while the page's feature is off
function Menu:Tag(page)
  if page.soon then return "Soon" end
  local on = self:SwitchState(page)
  if on == false then return "Off" end
  return ""
end

-- the height of a row and the gap under it for this many rows: the full size when they fit above the buttons, else as tall as fits
-- (extra = what the HIDDEN label takes in Edit pages; buttonsH = the buttons at the bottom of the list)
function Menu:ListPitch(nRows, extra, buttonsH)
  local avail = (self.H - (self.hb or 50) - 18) - 2 - (extra or 0) - (buttonsH or 0) - SP.s
  if nRows < 1 or nRows * (ROW_H + ROW_GAP) - ROW_GAP <= avail then return ROW_H, ROW_GAP end
  local h = math.floor((avail + MIN_ROW_GAP) / nRows) - MIN_ROW_GAP
  return math.max(MIN_ROW_H, math.min(ROW_H, h)), MIN_ROW_GAP
end

-- the height a section label takes in the list, with the gap above it (none above the first)
function Menu:SectionLabelH(first)
  local l = self.secLabels and select(2, next(self.secLabels))
  local h = l and Skin.TextHeight(l) or 11
  return (first and 0 or SP.s) + h + SP.xs
end

function Menu:LayoutList()
  local list = self.list
  if not list then return end
  local frame = list
  list = self.listHolder or list
  for _, row in pairs(self.rows) do row:Hide() end
  self.hiddenLabel:Hide(); self.dropLine:Hide()
  for _, l in pairs(self.secLabels or {}) do l:Hide() end
  local editing = self.editing
  local vis = self:PageList(false)
  -- the menu modes: the list's own width and where it lies (over the page or beside it), then the thin rail is drawn on its own
  local rail = self:EffectiveMode() ~= "full"
  local names = self:NamesShown()
  self:FrameList(rail and names)
  if self.thinSeps then for _, t in ipairs(self.thinSeps) do t:Hide() end end
  if rail and not names then return self:LayoutThin(vis) end
  local hid = {}
  if editing then
    for _, p in ipairs(self:PageList(true)) do if self:IsHidden(p.key) and not p.soon then hid[#hid + 1] = p end end
  end
  -- the sections that show a label: those with a page in the list; in Edit pages all four, so a page can be dragged into an empty one
  local bySec, secs = {}, {}
  for _, p in ipairs(vis) do
    local k = self:SectionOf(p.key)
    if not bySec[k] then bySec[k] = {} end
    table.insert(bySec[k], p)
  end
  for _, sec in ipairs(Cat.NAV_SECTIONS) do
    if editing or bySec[sec.key] then secs[#secs + 1] = sec end
  end
  local labelsH = 0
  for i = 1, #secs do labelsH = labelsH + self:SectionLabelH(i == 1) end
  local labelH = #hid > 0 and (SP.xs + Skin.TextHeight(self.hiddenLabel) + SP.s) or 0
  local rowH, rowGap = self:ListPitch(#vis + #hid, labelH + labelsH, editing and (28 + SP.s + 28) or 28)
  self.rowH, self.rowGap = rowH, rowGap
  local A = Panoply.Alerts
  local y = -2
  -- where a dragged page can land: one slot per row of the list (not the hidden ones) and, in Edit pages, one per section label
  self.slots = {}
  local function place(page, hidden)
    local row = self.rows[page.key]
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, y)
    row:SetWidth(ROW_W)
    row:SetHeight(rowH)
    row.tipBody = row.tipBody0
    row.dot:ClearAllPoints(); row.dot:SetPoint("RIGHT", row, "RIGHT", -14, 0)
    row.label:Show()
    row.panoplyY = y
    row.panoplyHidden = hidden
    -- a row: icon + name, a tag at the right; in Edit pages a grip and an eye
    local tag = editing and (page.soon and "Soon" or "") or self:Tag(page)
    row.tag:SetText(tag)
    local tw = tag ~= "" and (math.ceil(Skin.TextWidth(row.tag)) + 4) or 0
    row.tag:SetWidth(math.max(1, tw))
    local left = editing and 46 or 36
    row.label:ClearAllPoints(); row.label:SetPoint("LEFT", row, "LEFT", left, 0)
    if row.icon then row.icon:ClearAllPoints(); row.icon:SetPoint("LEFT", row, "LEFT", editing and 22 or 10, 0) end
    local dot = not editing and tw == 0 and A ~= nil and A:PageHasAct(page.key)
    local right = (editing and not page.soon) and 34 or (tw > 0 and tw + 14 or (dot and 26 or 8))
    local lw = ROW_W - left - right
    row.label:SetWidth(lw)
    Skin.Ellipsize(row.label, page.label, lw)
    if editing then row.grip:Show() else row.grip:Hide() end
    if editing and not page.soon then row.eye:Show() row.eye:SetDimmed(hidden and true or false) else row.eye:Hide() end
    if tw > 0 then row.tag:Show() else row.tag:Hide() end
    if dot then row.dot:Show() else row.dot:Hide() end
    row:SetActive(not editing and Menu.current and (Menu.pageDef and (Menu.pageDef.parent or Menu.pageDef.key) == page.key) or (editing and self.picked == page.key) or false)
    row:Show()
    if not hidden then self.slots[#self.slots + 1] = { y = y, h = rowH, key = page.key, section = self:SectionOf(page.key) } end
    y = y - rowH - rowGap
  end
  for i, sec in ipairs(secs) do
    local l = self.secLabels[sec.key]
    if i > 1 then y = y - SP.s end
    l:ClearAllPoints(); l:SetPoint("TOPLEFT", list, "TOPLEFT", 6, y)
    l:Show()
    local lh = Skin.TextHeight(l)
    if editing then self.slots[#self.slots + 1] = { y = y, h = lh, section = sec.key, label = true } end
    y = y - lh - SP.xs
    for _, page in ipairs(bySec[sec.key] or {}) do place(page, false) end
  end
  if #hid > 0 then
    y = y - SP.xs
    self.hiddenLabel:ClearAllPoints(); self.hiddenLabel:SetPoint("TOPLEFT", list, "TOPLEFT", 6, y)
    self.hiddenLabel:Show()
    y = y - Skin.TextHeight(self.hiddenLabel) - SP.s
    for _, p in ipairs(hid) do place(p, true) end
  end
  self.listBottom = y
  -- buttons at the bottom, under the scroll area
  self.editBtn:Hide(); self.resetBtn:Hide(); self.doneBtn:Hide()
  local buttonsH
  if editing then
    self.doneBtn:ClearAllPoints(); self.doneBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0); self.doneBtn:Show()
    self.resetBtn:ClearAllPoints(); self.resetBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 28 + SP.s); self.resetBtn:Show()
    buttonsH = 28 + SP.s + 28
  else
    -- "Edit pages", with the mode button at its right when the modes are on
    -- In the full menu the mode button is at the right of it. In auto's open list the mode button stays where the closed rail has it
    -- (the foot's left corner) and Edit pages takes the room beside it, so the button does not move when the list opens.
    local mb = self:ModeButtonOn()
    local rail = self:EffectiveMode() ~= "full"
    local inset = (mb and rail) and (Menu.THIN_ROW + 4) or 0
    self.editBtn:SetWidth(mb and (rail and (ROW_W - inset) or (ROW_W - Menu.MODE_BTN_W - 4)) or ROW_W)
    self.editBtn:ClearAllPoints(); self.editBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, 0); self.editBtn:Show()
    buttonsH = 28
  end
  self:PlaceModeButton(editing and "hide" or (self:EffectiveMode() ~= "full" and "thin" or "full"))
  local sc = self.listScroll
  if sc then
    sc:ClearAllPoints()
    sc:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    sc:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, buttonsH + SP.s)
    -- the size as well as the two corners (as the page area does): what the list's room is, from the window's height
    sc:SetSize(frame:GetWidth() or self.FULL_W, math.max(10, (self.H - (self.hb or 50) - 18) - buttonsH - SP.s))
    sc:SetContentHeight(math.max(0, -y - rowGap))   -- the gap after the last row is not content
  end
end

function Menu:RefreshList() self:LayoutList() end

function Menu:RowClick(key)
  if self.editing then
    self.picked = key
    self:LayoutList()
    if self.frame.EnableKeyboard then self.frame:EnableKeyboard(true) end
    return
  end
  -- A click on the list is a plain move for the history (no return chip on the page it opens)
  if Panoply.History then Panoply.History:Via("nav") end
  -- picking a page closes auto's open list, and it stays closed while the mouse is still on it (Rail:Dismiss)
  if self.Rail then self.Rail:Dismiss() end
  self:Select(key)
end

-------------------------------------------------------------------------------
-- Edit pages
-------------------------------------------------------------------------------
function Menu:BuildEditCard()
  if self.editCard then return self.editCard end
  local c = Skin.Card(self.area)
  c:SetPoint("TOPLEFT", self.host, "TOPLEFT", 0, 0); c:SetPoint("TOPRIGHT", self.host, "TOPRIGHT", 0, 0)
  c.head = Skin.Heading(c, 17, "Arrange your pages")
  c.lines = {}
  for _, t in ipairs({
    "Drag a page up or down. Put the ones you use most at the top.",
    "Or click a page, then press Alt + Up or Alt + Down to move it.",
    "The eye hides a page. Hidden pages wait under Hidden, and the eye brings them back.",
    "Reset order puts the pages back the way Panoply Suite ships them.",
  }) do c.lines[#c.lines + 1] = Skin.Ink(c, 13) c.lines[#c.lines]:SetText(t) end
  c.note = Skin.Ink(c, 12, Skin.colors.inkSoft)
  c.note:SetText("Your order is remembered for every character on this account. A hidden page is not gone: the All settings box and /panoply still reach it.")
  function c:Layout()
    -- on the thin rail Edit pages opens the list over the page: the card starts clear of it
    local inset = (Menu:EffectiveMode() ~= "full") and (Menu.FULL_W - Menu:ListW()) or 0
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", Menu.host, "TOPLEFT", inset, 0); self:SetPoint("TOPRIGHT", Menu.host, "TOPRIGHT", 0, 0)
    local w = Menu.hostW - 40 - inset
    local y = -16
    self.head:ClearAllPoints(); self.head:SetPoint("TOPLEFT", self, "TOPLEFT", 20, y); self.head:SetWidth(w)
    y = y - Skin.TextHeight(self.head, w) - SP.m
    for _, l in ipairs(self.lines) do
      l:ClearAllPoints(); l:SetPoint("TOPLEFT", self, "TOPLEFT", 20, y); l:SetWidth(w)
      y = y - Skin.TextHeight(l, w) - SP.m
    end
    y = y - SP.m
    self.note:ClearAllPoints(); self.note:SetPoint("TOPLEFT", self, "TOPLEFT", 20, y); self.note:SetWidth(w)
    y = y - Skin.TextHeight(self.note, w) - SP.l
    self:SetHeight(-y)
  end
  c:Hide()
  self.editCard = c
  return c
end

function Menu:BeginEdit()
  if self.editing then return end
  self:Create()
  if self:HostLocked() then
    -- the page showing carries secure buttons and it is a fight: it cannot be put away, so Edit pages starts when the fight ends
    Panoply.Kit.Defer("menu/edit", function() Menu:BeginEdit() end)
    Panoply:Print("Edit pages starts when combat ends.")
    return
  end
  if not self.pageDef then self:Select() end
  if Panoply.PageSettings and Panoply.PageSettings.open then Panoply.PageSettings:Close(true) end
  self:CloseResults(true)
  self.editing = true
  for _, r in pairs(self.rows) do r:RegisterForDrag("LeftButton") end
  self.picked = self.picked or (self.pageDef and (self.pageDef.parent or self.pageDef.key))
  for n, p in pairs(self.pages) do p:Hide() if p.panoplyArea then p.panoplyArea:Hide() end end
  local c = self:BuildEditCard()
  c:Layout(); c:Show()
  self:LayoutList()
  if not self.keyHooked then
    self.keyHooked = true
    self.frame:SetScript("OnKeyDown", function(f, key)
      if Menu.editing and Menu.picked and (key == "UP" or key == "DOWN") and _G.IsAltKeyDown and IsAltKeyDown() then
        if f.SetPropagateKeyboardInput then f:SetPropagateKeyboardInput(false) end
        Menu:MovePage(Menu.picked, key == "UP" and -1 or 1)
      elseif f.SetPropagateKeyboardInput then f:SetPropagateKeyboardInput(true) end
    end)
  end
  if self.frame.EnableKeyboard then self.frame:EnableKeyboard(true) end
end

function Menu:EndEdit()
  if not self.editing then return end
  self.editing = false
  for _, r in pairs(self.rows) do r:RegisterForDrag() end
  self.picked = nil
  self:StopDrag()
  if self.editCard then self.editCard:Hide() end
  if self.frame.EnableKeyboard then self.frame:EnableKeyboard(false) end
  if self.pageDef then self:ShowBody(self.pageDef.body) end
  self:LayoutList()
  self:RefreshCurrent()
  self:ResumeInPage()     -- (a page whose settings are its own tab, back on that tab: its settings too)
end

-- dragging: the row follows nothing visible; a brass line shows where it will land
function Menu:StartDrag(key)
  if not (_G.GetCursorPosition and self.editing) then return end
  self.dragKey = key
  self.picked = key
  self.frame:SetScript("OnUpdate", function() Menu:DragStep() end)
end

-- The slot under the pointer (a row, or a section label in Edit pages; Menu:LayoutList records them), the nearest by its middle
function Menu:DragIndex()
  local list = self.list
  local _, cy = GetCursorPosition()
  local scale = (list.GetEffectiveScale and list:GetEffectiveScale()) or 1
  local top = list.GetTop and list:GetTop()
  if not (cy and top) or not self.slots or #self.slots == 0 then return nil end
  local sc = self.listScroll
  local off = (sc and sc.GetVerticalScroll and sc:GetVerticalScroll()) or 0
  local rel = -(top + off - cy / scale)      -- the pointer in the rows' own y (0 at their top, negative below), the scroll counted
  local best, bestD
  for i, sl in ipairs(self.slots) do
    local d = math.abs((sl.y - sl.h / 2) - rel)
    if not bestD or d < bestD then best, bestD = i, d end
  end
  return best
end

function Menu:DragStep()
  local idx = self:DragIndex()
  if not idx then return end
  self.dragTo = idx
  local sl = self.slots[idx]
  -- the line: above the row it lands on, or under the label of the section it goes to the top of
  local y = sl.label and (sl.y - sl.h - 1) or (sl.y + 2)
  self.dropLine:ClearAllPoints(); self.dropLine:SetPoint("TOPLEFT", self.listHolder or self.list, "TOPLEFT", 6, y); self.dropLine:Show()
end

function Menu:StopDrag()
  if not self.dragKey then return end
  local key, to = self.dragKey, self.dragTo
  self.dragKey, self.dragTo = nil, nil
  self.frame:SetScript("OnUpdate", nil)
  self.dropLine:Hide()
  local sl = to and self.slots and self.slots[to]
  if sl then
    if sl.label then
      -- onto a section's label: the top of that section
      self:SetSection(key, sl.section)
      local order = self:FullOrder()
      for i, k in ipairs(order) do if k == key then table.remove(order, i) break end end
      local pos
      for i, k in ipairs(order) do if not pos and self:SectionOf(k) == sl.section then pos = i end end
      if not pos then
        -- an empty section: after the pages of the sections before it
        local si = self:SectionIndex(sl.section)
        pos = 1
        for i, k in ipairs(order) do if self:SectionIndex(self:SectionOf(k)) < si then pos = i + 1 end end
      end
      table.insert(order, pos, key)
      self:Saved().order = order
    elseif sl.key ~= key then
      -- onto a page: its place, in its section
      self:SetSection(key, sl.section)
      local order = self:FullOrder()
      local at, mine
      for i, k in ipairs(order) do if k == sl.key then at = i elseif k == key then mine = i end end
      -- above the row it lands on: coming from above, the row moves up one place once the page is taken out
      if at and mine and mine < at then at = at - 1 end
      if at then self:MovePage(key, 0, at) end
    end
  end
  self:LayoutList()
end

-------------------------------------------------------------------------------
-- All settings: the search box and its results
-------------------------------------------------------------------------------
local RES_MAX, RES_ROW = 9, 44

function Menu:BuildSearch(box)
  box:SetScript("OnTextChanged", function(b)
    local t = b:GetText() or ""
    if b.placeholder then if t == "" then b.placeholder:Show() else b.placeholder:Hide() end end
    Menu:ShowResults(t)
  end)
  box:SetScript("OnEnterPressed", function(b) Menu:ActivateResult(Menu.sel or 1) end)
  box:SetScript("OnEscapePressed", function(b)
    if (b:GetText() or "") ~= "" then Menu:SetBoxText("") end
    b:ClearFocus()
    Menu:CloseResults()
  end)
  box:SetScript("OnArrowPressed", function(b, key)
    if not (Menu.shown and #Menu.shown > 0) then return end
    local n = #Menu.shown
    Menu.sel = math.max(1, math.min(n, (Menu.sel or 1) + (key == "DOWN" and 1 or -1)))
    Menu:PaintResults()
  end)
end

local function mark(label, toks)
  local low = label:lower()
  local spans = {}
  for _, t in ipairs(toks) do
    local a, b = low:find(t, 1, true)
    if a then spans[#spans + 1] = { a, b } end
  end
  table.sort(spans, function(x, y) return x[1] < y[1] end)
  local out, pos = {}, 1
  for _, s in ipairs(spans) do
    if s[1] >= pos then
      out[#out + 1] = label:sub(pos, s[1] - 1)
      out[#out + 1] = Skin.Code(Skin.colors.highlight) .. label:sub(s[1], s[2]) .. "|r"
      pos = s[2] + 1
    end
  end
  out[#out + 1] = label:sub(pos)
  return table.concat(out)
end

function Menu:BuildResults()
  if self.results then return self.results end
  local f = Skin.Card(self.area)
  Skin.Opaque(f)        -- byo-guide fix pass: the results drop over the page; at a card's 70% the page read through them
  f:SetPoint("TOPLEFT", self.area, "TOPLEFT", 0, 0)
  f:SetPoint("TOPRIGHT", self.area, "TOPRIGHT", 0, 0)
  f:SetFrameStrata("DIALOG")
  f.head = Skin.Text(f, 12, Skin.colors.text)
  f.hint = Skin.Text(f, 11, Skin.colors.inkSoft)
  f.foot = Skin.Text(f, 11, Skin.colors.inkSoft)
  f.rows = {}
  f:Hide()
  self.results = f
  return f
end

local function resultRow(f, i)
  local r = f.rows[i]
  if r then return r end
  local b = Skin.Button(f, "", 100, RES_ROW, function() Menu:ActivateResult(i) end)
  b.label:Hide()
  b.path = Skin.Label(b, 9, Skin.colors.accent)
  b.name = Skin.Text(b, 13, Skin.colors.text)
  b.state = Skin.Name(b, 12, Skin.colors.done)
  b.chev = Skin.Name(b, 14, Skin.colors.goldBright); b.chev:SetText(">")
  for _, fs in ipairs({ b.path, b.name, b.state, b.chev }) do if fs.SetWordWrap then fs:SetWordWrap(false) end end
  f.rows[i] = b
  return b
end

function Menu:ShowResults(text)
  text = tostring(text or "")
  if #text:gsub("%s", "") < 2 then self:CloseResults() return end
  if self:HostLocked() then
    -- the page showing carries secure buttons and it is a fight: the results take its place when it ends
    Panoply.Kit.Defer("menu/results", function() Menu:ShowResults(text) end)
    Panoply:Print("The search results open when combat ends.")
    return
  end
  if Panoply.PageSettings and Panoply.PageSettings.open then Panoply.PageSettings:Close(true) end
  if self.editing then self:EndEdit() end
  local f = self:BuildResults()
  local hits = Cat:Search(text, RES_MAX)
  self.shown, self.sel = hits, 1
  self.query = text
  self.toks = {}
  for w in text:lower():gmatch("%S+") do self.toks[#self.toks + 1] = w end
  local W = self.bodyW
  local pages, seen = 0, {}
  for _, h in ipairs(hits) do local k = h.entry.page and h.entry.page.key if k and not seen[k] then seen[k] = true pages = pages + 1 end end
  local y = -12
  f.panoplyCut = nil
  local head = #hits == 0 and ('Nothing found for "%s"'):format(text)
    or ('%d result%s for "%s", on %d page%s'):format(#hits, #hits == 1 and "" or "s", text, pages, pages == 1 and "" or "s")
  f.head:SetText(head)
  f.hint:SetText(#hits > 0 and "Enter opens the first one" or "")
  local hw = math.ceil(Skin.TextWidth(f.hint)) + 2
  f.hint:SetWidth(math.max(1, hw)); f.hint:ClearAllPoints(); f.hint:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, y)
  local headW = W - 28 - hw - SP.m
  f.head:SetWidth(headW); f.head:ClearAllPoints(); f.head:SetPoint("TOPLEFT", f, "TOPLEFT", 14, y)
  y = y - math.max(Skin.TextHeight(f.head, headW), Skin.TextHeight(f.hint, hw)) - SP.s
  for _, r in ipairs(f.rows) do r:Hide() end
  for i, h in ipairs(hits) do
    local e = h.entry
    local b = resultRow(f, i)
    b.entry = e
    local path
    if e.kind == "setting" then path = e.page.label:upper() .. "  >  " .. e.section.title:upper() .. (e.advanced and "  >  ADVANCED" or "")
    elseif e.kind == "control" then path = e.page.label:upper() .. "  >  THIS PAGE"
    elseif e.kind == "page" then path = "PAGE"
    else path = "ACTION" end
    local state = e.kind == "setting" and Cat:State(e.row) or (e.kind == "page" and "Open" or (e.kind == "action" and "Run" or ""))
    b.state:SetText(state)
    local sw = math.ceil(Skin.TextWidth(b.state)) + 2
    local cw = 14
    local lw = W - 28 - sw - cw - 3 * SP.m
    b.path:SetText(path); b.path:SetWidth(lw)
    Skin.Ellipsize(b.path, path, lw)
    b.name:SetWidth(lw)
    Skin.Ellipsize(b.name, mark(e.label, self.toks), lw)
    b.state:SetWidth(sw); b.chev:SetWidth(cw)
    local ph, nh = Skin.TextHeight(b.path, lw), Skin.TextHeight(b.name, lw)
    local rh = math.max(RES_ROW, 6 + ph + 2 + nh + 6)
    b:SetSize(W - 20, rh)
    b.path:ClearAllPoints(); b.path:SetPoint("TOPLEFT", b, "TOPLEFT", 10, -6)
    b.name:ClearAllPoints(); b.name:SetPoint("TOPLEFT", b.path, "BOTTOMLEFT", 0, -2)
    b.chev:ClearAllPoints(); b.chev:SetPoint("RIGHT", b, "RIGHT", -10, 0)
    b.state:ClearAllPoints(); b.state:SetPoint("RIGHT", b.chev, "LEFT", -SP.m, 0)
    b.state:SetTextColor((state == "On" and Skin.colors.done or state == "Off" and Skin.colors.dim or Skin.colors.text)[1],
      (state == "On" and Skin.colors.done or state == "Off" and Skin.colors.dim or Skin.colors.text)[2],
      (state == "On" and Skin.colors.done or state == "Off" and Skin.colors.dim or Skin.colors.text)[3], 1)
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", f, "TOPLEFT", 10, y)
    b:Show()
    y = y - rh - 2
    -- the panel stays inside the window: rows that would not fit are left for a longer word
    if -y > self.areaH - 70 then
      b:Hide()
      y = y + rh + 2
      f.panoplyCut = (f.panoplyCut or 0) + 1
      break
    end
  end
  f.foot:SetText(#hits > 0 and "Click a result: its page opens, the gear opens, and the setting is outlined."
    or 'Try a word like "arrow", "junk", "opacity" or "partner".')
  f.foot:SetWidth(W - 28); f.foot:ClearAllPoints(); f.foot:SetPoint("TOPLEFT", f, "TOPLEFT", 14, y - SP.xs)
  y = y - SP.xs - Skin.TextHeight(f.foot, W - 28) - SP.m
  f:SetHeight(-y)
  f:Show()
  self:ShowHost(false)
  self.header:Hide()
  self:PaintResults()
end

function Menu:PaintResults()
  local f = self.results
  if not f then return end
  for i, r in ipairs(f.rows) do if r:IsShown() then r:SetSelected(i == self.sel) end end
end

-- leaving = true: the page is being left or put away (another page, Edit pages, the window hidden): nothing of it comes back here
function Menu:CloseResults(leaving)
  if self.results then self.results:Hide() end
  self.shown, self.sel = nil, nil
  if self.header then self.header:Show() end
  if self.host and not (Panoply.PageSettings and Panoply.PageSettings.open) and not self.editing then
    if not self:ShowHost(true) then
      Panoply.Kit.Defer("menu/host", function() Menu:ShowHost(true) end)
      Panoply:Print("The page comes back when combat ends.")
    end
    -- the page came back on its own settings tab (the Map page's "Map settings"): its settings come back with it
    if not leaving then self:ResumeInPage() end
  end
end

function Menu:ActivateResult(i)
  local hit = self.shown and self.shown[i]
  if not hit then return end
  local e = hit.entry
  self:SetBoxText("")
  if self.box.ClearFocus then self.box:ClearFocus() end
  self:CloseResults()
  if e.kind == "setting" then
    self:OpenGear(e.page.key, e.section.key, Cat.RowId(e.row), e.advanced)
  elseif e.kind == "action" then
    if e.run then e.run() end
  else
    self:Select(e.page.key)
  end
end

-------------------------------------------------------------------------------
-- The one-time note for an account that had the old Settings, Modules and Guide menus
-------------------------------------------------------------------------------
Menu.NOTE_TEXT = "Panoply Suite has one window now. Type a word in All settings to find any setting."

function Menu:ShowNote()
  local s = self:Saved()
  if s.noted then return false end
  s.noted = true
  local f = self.note
  if not f then
    f = CreateFrame("Frame", "PanoplySuiteMenuNote", UIParent)
    f:SetSize(430, 110)
    f:SetPoint("TOP", UIParent, "TOP", 0, -190)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    Skin.Panel(f, 1, nil, "M")
    f.head = Skin.Heading(f, 15, "One window")
    f.body = Skin.Text(f, 12)
    f.body:SetText(Menu.NOTE_TEXT)
    f.show = Skin.Button(f, "Show me", 110, 26, function() f:Hide() Menu:Search("") end, "Show me", "Opens Panoply Suite with the All settings box ready.")
    f.ok = Skin.Button(f, "Got it", 90, 26, function() f:Hide() end, "Got it", "Close this note. It does not come back.")
    f.buttons = { f.show, f.ok }
    function f:Layout()
      local w = self:GetWidth() - 36
      local y = -16
      self.head:ClearAllPoints(); self.head:SetPoint("TOPLEFT", self, "TOPLEFT", 18, y); self.head:SetWidth(w)
      y = y - Skin.TextHeight(self.head, w) - SP.xs
      self.body:ClearAllPoints(); self.body:SetPoint("TOPLEFT", self, "TOPLEFT", 18, y); self.body:SetWidth(w)
      y = y - Skin.TextHeight(self.body, w) - SP.m
      local bh = Skin.FlowButtons(self, self.buttons, 18, y, w, SP.s, 80)
      y = y - bh - SP.l
      self:SetHeight(-y)
    end
    f:Hide()
    self.note = f
  end
  f:Layout()
  f:Show()
  return true
end

-- an account that already had settings (an update, not a first install) gets the note once
Panoply:On("PLAYER_LOGIN", function()
  Panoply.Compat.After(12, function()
    if Panoply.db and Panoply.existingAccount and not Panoply.Menu:Saved().noted then Panoply.Menu:ShowNote() end
  end)
end)

-------------------------------------------------------------------------------
-- Menu modes: the saved choice and the timing of auto's hover-open. While Menu.MODES_VISIBLE is false the window is drawn as the
-- plain full menu, whatever is saved: Menu:EffectiveMode() says "full".
--   thin  icons only, always          full  icons + names, always
--   auto  thin, and the names open over the page while the mouse is on the menu
-- Saved per account (PanoplySuiteDB.menu.mode); no saved value, or one that is not one of the three, reads as Menu.MODE_DEFAULT.
-------------------------------------------------------------------------------
Menu.MODES = { "thin", "full", "auto" }
Menu.MODE_DEFAULT = "auto"
Menu.MODES_VISIBLE = true      -- the modes are shown; false draws the plain full menu with no mode button
Menu.AUTO_OPEN_DELAY = 0.30     -- seconds the mouse must stay on the menu before auto opens it (a pass-by opens nothing)
Menu.AUTO_CLOSE_DELAY = 0.15    -- seconds the mouse must stay off it before auto closes it (jitter at the edge does not flicker)

local function validMode(m) return m == "thin" or m == "full" or m == "auto" end

-- the mode the player chose (nil-safe: it never writes, and works before the saved data is there)
function Menu:GetMode()
  local db = Panoply.db
  local m = type(db) == "table" and type(db.menu) == "table" and db.menu.mode or nil
  if validMode(m) then return m end
  return Menu.MODE_DEFAULT
end

-- the mode the window is drawn in: today's look (full) until the modes are switched on
function Menu:EffectiveMode()
  if not Menu.MODES_VISIBLE then return "full" end
  return self:GetMode()
end

-- true when the choice was taken; false (and nothing saved) for a value that is not a mode or when there is no saved data yet
function Menu:SetMode(mode)
  if not validMode(mode) or type(Panoply.db) ~= "table" then return false end
  local was = self:GetMode()
  self:Saved().mode = mode
  if mode ~= was then
    if Menu.MODES_VISIBLE then self.Rail:Reset() end
    Panoply:Fire("MENU_MODE_CHANGED", mode, was)
  end
  return true
end

-- Auto's hover-open as a small clock-driven machine, so a test can drive it: SetOver(now, over) says the mouse is on / off the menu,
-- Tick(now) lets time pass; both return true when the menu opened or closed. Hold(key, on) keeps it open (the mode drop-down is open,
-- a page is being dragged); Edit pages keeps it open too (its grips and eyes need the names).
local Rail = { over = false, open = false, holds = {}, wasHeld = false }
Menu.Rail = Rail

-- Closing, on every path (Tick, SetOver, Reset: a fight, a hidden window, another mode), tells MENU_RAIL_CHANGED, so what draws the
-- names never keeps them on screen while Rail.open is false. Returns true when it was open.
local function close(self)
  if not self.open then return false end
  self.open = false
  Panoply:Fire("MENU_RAIL_CHANGED", false)
  return true
end

-- Reset: the mouse, the clock and the open list are forgotten, and so is every hold. THE RULE FOR HOLD OWNERS (the visible build): a
-- reset (a fight, the window hiding, a change of mode) closes everything that was holding the list open, so an owner (the mode
-- drop-down) closes itself in its own OnHide / on those same moments, and calls Rail:Hold(key, true) again whenever it is shown. A
-- hold is never expected to outlive a reset. The holds table is emptied in place: nothing is allocated.
function Rail:Reset()
  self.over, self.enterAt, self.leaveAt, self.wasHeld, self.mustLeave = false, nil, nil, false, false
  for k in pairs(self.holds) do self.holds[k] = nil end
  return close(self)
end
-- auto is on, the window is on screen and there is no fight (in a fight the window is hidden: Menu:OnCombat)
function Rail:Enabled()
  return Menu:EffectiveMode() == "auto" and Menu.frame ~= nil and Menu.frame:IsShown()
    and not (Panoply.Kit and Panoply.Kit.InCombat()) and true or false
end
-- Edit pages is a state of the visible window: Select ends it (Menu:Open always selects), a fight keeps it (its card stays on screen)
function Rail:Held()
  if Menu.editing then return true end
  for _, on in pairs(self.holds) do if on then return true end end
  return false
end
function Rail:Hold(key, on) self.holds[key] = on and true or nil end
function Rail:IsOpen() return self.open end
-- Dismiss: a page was picked, or Esc was pressed. The list closes now, and it may open again only after the mouse has LEFT the menu once:
-- the mouse is still on the list, so a plain close would let the next look at the mouse open it again over the page just opened.
function Rail:Dismiss()
  self.mustLeave, self.enterAt, self.leaveAt = true, nil, nil
  return close(self)
end
function Rail:SetOver(now, over)
  over = over and true or false
  if not self:Enabled() then return self:Reset() end
  if over and not self.over then
    self.over, self.leaveAt = true, nil
    self.enterAt = (not self.mustLeave) and now or nil
  elseif not over and self.over then
    self.over, self.leaveAt, self.enterAt = false, now, nil
  end
  if not over then self.mustLeave = false end
  return self:Tick(now)
end
function Rail:Tick(now)
  if not self:Enabled() then return self:Reset() end
  local held = self:Held()
  -- a hold that ends with the mouse off the menu starts the close grace there and then (the menu does not snap shut the moment
  -- the drop-down closes)
  if self.wasHeld and not held and not self.over then self.leaveAt = now end
  self.wasHeld = held
  local was = self.open
  if self.over then
    if not self.open and self.enterAt and now - self.enterAt >= Menu.AUTO_OPEN_DELAY then
      self.open = true
      Panoply:Fire("MENU_RAIL_CHANGED", true)
    end
  elseif self.open and not held and self.leaveAt and now - self.leaveAt >= Menu.AUTO_CLOSE_DELAY then
    self.leaveAt = nil
    close(self)
  end
  return self.open ~= was
end

-- the names are shown: full always; thin never; auto while it is open; Edit pages always (the list lies over the page for it)
function Menu:NamesShown()
  local m = self:EffectiveMode()
  if m == "full" or self.editing then return true end
  return m == "auto" and Rail.open or false
end

-- one look at the real mouse and clock: the visible build calls this from its OnUpdate
local function mouseOn(f) return f and f:IsShown() and f.IsMouseOver and f:IsMouseOver() or false end
local function isUnder(f, root)
  local n = 0
  while f and n < 80 do
    if f == root then return true end
    f = f.GetParent and f:GetParent() or nil
    n = n + 1
  end
  return false
end
-- true when the mouse is on the menu's rectangle but another frame (another window, another add-on's frame) lies over it there.
-- The game names the frame under the mouse; a client that cannot say is read as "not covered".
function Menu:RailCovered()
  local foci = _G.GetMouseFoci and _G.GetMouseFoci() or (_G.GetMouseFocus and { _G.GetMouseFocus() }) or nil
  local top = foci and foci[1]
  if type(top) ~= "table" then return false end
  if self.frame and isUnder(top, self.frame) then return false end
  if self.modeMenu and isUnder(top, self.modeMenu) then return false end
  return true
end
function Menu:RailPoll()
  -- the mouse is on the menu when it is on the list, on the card around the open list, or on the drop-down (which lies over the page,
  -- outside the list), and no other frame lies over it there
  local over = mouseOn(self.list) or mouseOn(self.listCard) or mouseOn(self.modeMenu)
  if over and self:RailCovered() then over = false end
  return Rail:SetOver(Panoply.Compat.GetTime(), over)
end

-------------------------------------------------------------------------------
-- The visible modes
--   thin   a 48 px rail of icons; the page keeps the room the names had. The name and a line of help show when the mouse rests on an icon.
--   full   icons and names, as before.
--   auto   thin; the names open OVER the page while the mouse is on the menu (the page does not move) and close when it leaves.
-- The button at the foot of the list shows the arrow of the mode in use and opens a drop-down (Thin, Full, Auto, the one in use lit;
-- on the thin rail "Edit pages" lives in it, as the rail has no room for its button).
-------------------------------------------------------------------------------
Menu.THIN_W, Menu.THIN_ROW, Menu.THIN_SEP, Menu.MODE_BTN_W = 48, 36, 10, 28
Menu.OVER_LEVEL = 300          -- the open list lies this many frame levels above the window's own (over every page frame)
local MODE_ARROW = { thin = "icon.ui.back", full = "icon.ui.forward", auto = "icon.trend.up" }
local MODE_NAME = { thin = "Thin menu", full = "Full menu", auto = "Auto" }
local MODE_CAP = { thin = "Thin", full = "Full", auto = "Auto" }
local MODE_BODY = {
  thin = "Icons only, always. The name shows when the mouse rests on an icon.",
  full = "Icons and names, always.",
  auto = "Icons only, and the names open over the page while the mouse is on the menu.",
}
Menu.MODE_BODY = MODE_BODY

-- the width the list takes beside the page (the page area starts after it): the open list of auto lies over the page and does not count
function Menu:ListW()
  return self:EffectiveMode() == "full" and self.FULL_W or self.THIN_W
end

-- the list's own frame for what is drawn: its width, and (auto open, Edit pages) lying over the page on a card of the window's colour
function Menu:FrameList(overlay)
  local list = self.list
  local rail = self:EffectiveMode() ~= "full"
  list:SetWidth(overlay and self.FULL_W or self:ListW())
  self.listHolder:SetWidth((rail and not overlay) and self.THIN_ROW or ROW_W)
  self:Overlay(overlay)
  -- The open list lies over the page's left edge and the left words of its header on purpose. The layout checker is told which side
  -- that is, so that it reads the text INSIDE the open list; while Edit pages is open the page's own area is not skipped (the edit
  -- card starts clear of the list and is read as usual).
  local over = self.overOn and true or nil
  if self.header then self.header.panoplyLayoutSkip = over end
  if self.area then self.area.panoplyLayoutSkip = (over and not self.editing) or nil end
end

function Menu:Overlay(on)
  on = on and true or false
  local list = self.list
  if (self.overOn or false) == on then return end
  self.overOn = on
  if on then
    -- every frame of the list is kept as an offset from the list's own level, so that putting them back does not depend on the
    -- absolute numbers: the game may move the window's levels (it raises the window when it is clicked) while the list is open
    local rel, order = {}, {}
    local base = list:GetFrameLevel() or 1
    local function walk(f)
      rel[f] = (f:GetFrameLevel() or 1) - base
      order[#order + 1] = f
      for _, c in ipairs({ f:GetChildren() }) do if c ~= self.listCard then walk(c) end end
    end
    walk(list)
    local win = self.frame:GetFrameLevel() or 1
    self.overBase = base - win          -- where the closed list lies, as an offset from the window
    for _, f in ipairs(order) do f:SetFrameLevel(win + Menu.OVER_LEVEL + rel[f]) end
    self.overRel, self.overOrder = rel, order
    if not self.listCard then
      local card = Skin.Card(list)
      card:SetPoint("TOPLEFT", list, "TOPLEFT", -6, 4); card:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 10, -8)
      local c = Skin.colors.panel
      if card.panoplyBg then card.panoplyBg:SetVertexColor(c[1], c[2], c[3], 1) card.panoplyBg:SetAlpha(1) end
      card.panoplyLayoutSkip = true      -- the card is only the fill behind the rows
      card:EnableMouse(true)       -- the gaps of the open list take the mouse: a click there never reaches the page under it
      self.listCard = card
    end
    self.listCard:SetFrameLevel(list:GetFrameLevel())
    self.listCard:Show()
    if self.listEdge then self.listEdge:Hide() end
  else
    -- back under the page: from the window's level as it is now, with the same offsets between the frames
    local base = (self.frame:GetFrameLevel() or 1) + (self.overBase or 0)
    for _, f in ipairs(self.overOrder or {}) do f:SetFrameLevel(base + self.overRel[f]) end
    self.overRel, self.overOrder = nil, nil
    if self.listCard then self.listCard:Hide() end
    if self.listEdge then self.listEdge:Show() end
  end
end

-- the thin rail: icons only, centred; a short line between the sections in place of their labels (the rows get the room the labels
-- took); the alert dot on the icon's corner. The name and one line of help are each row's tooltip.
function Menu:LayoutThin(vis)
  local holder, frame = self.listHolder, self.list
  local bySec, secs = {}, {}
  for _, pg in ipairs(vis) do
    local k = self:SectionOf(pg.key)
    bySec[k] = bySec[k] or {}
    table.insert(bySec[k], pg)
  end
  for _, sec in ipairs(Cat.NAV_SECTIONS) do if bySec[sec.key] then secs[#secs + 1] = sec end end
  local rowH, rowGap = self:ListPitch(#vis, math.max(0, #secs - 1) * Menu.THIN_SEP, 28)
  self.rowH, self.rowGap = rowH, rowGap
  self.slots = {}
  self.thinSeps = self.thinSeps or {}
  local A = Panoply.Alerts
  local y = -2
  for i, sec in ipairs(secs) do
    if i > 1 then
      local t = self.thinSeps[i - 1]
      if not t then
        t = holder:CreateTexture(nil, "ARTWORK")
        Skin.Solid(t, Skin.colors.hairline, 1)
        self.thinSeps[i - 1] = t
      end
      t:ClearAllPoints(); t:SetSize(Menu.THIN_ROW - 12, 1)
      t:SetPoint("TOPLEFT", holder, "TOPLEFT", 6, y - 3)
      t:Show()
      y = y - Menu.THIN_SEP
    end
    for _, page in ipairs(bySec[sec.key]) do
      local row = self.rows[page.key]
      row:ClearAllPoints(); row:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
      row:SetWidth(Menu.THIN_ROW); row:SetHeight(rowH)
      row.panoplyY, row.panoplyHidden = y, false
      row.label:Hide(); row.tag:Hide(); row.grip:Hide(); row.eye:Hide()
      if row.icon then row.icon:ClearAllPoints(); row.icon:SetPoint("CENTER", row, "CENTER", 0, 0) end
      row.dot:ClearAllPoints(); row.dot:SetPoint("TOPRIGHT", row, "TOPRIGHT", -3, -3)
      if A ~= nil and A:PageHasAct(page.key) then row.dot:Show() else row.dot:Hide() end
      -- what the tag (Off, Soon) said beside the name is said in the tip
      local tag = page.soon and "Soon" or self:Tag(page)
      row.tag:SetText("")
      local base = row.tipBody0
      if tag == "Soon" then row.tipBody = (base and (base .. " ") or "") .. "Coming soon."
      elseif tag == "Off" then row.tipBody = (base and (base .. " ") or "") .. "This page is switched off."
      else row.tipBody = base end
      row:SetActive((Menu.current and (Menu.pageDef and (Menu.pageDef.parent or Menu.pageDef.key) == page.key)) or false)
      row:Show()
      self.slots[#self.slots + 1] = { y = y, h = rowH, key = page.key, section = self:SectionOf(page.key) }
      y = y - rowH - rowGap
    end
  end
  self.listBottom = y
  self.editBtn:Hide(); self.resetBtn:Hide(); self.doneBtn:Hide()
  self:PlaceModeButton("thin")
  local sc = self.listScroll
  if sc then
    sc:ClearAllPoints()
    sc:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    sc:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 28 + SP.s)
    sc:SetSize(frame:GetWidth() or self.THIN_W, math.max(10, (self.H - (self.hb or 50) - 18) - 28 - SP.s))
    sc:SetContentHeight(math.max(0, -y - rowGap))
  end
end

-- the mode button: a rail-wide button at the foot of the thin rail, a square beside "Edit pages" on the full list
function Menu:ModeButtonOn() return Menu.MODES_VISIBLE and self.modeBtn ~= nil end
function Menu:PlaceModeButton(kind)
  local b = self.modeBtn
  if not b then return end
  if not Menu.MODES_VISIBLE or kind == "hide" then
    b:Hide()
    if self.modeMenu then self.modeMenu:Hide() end
    return
  end
  b:ClearAllPoints()
  if kind == "thin" then
    b:SetWidth(Menu.THIN_ROW)
    b:SetPoint("BOTTOMLEFT", self.list, "BOTTOMLEFT", 0, 0)
  else
    b:SetWidth(Menu.MODE_BTN_W)
    b:SetPoint("BOTTOMLEFT", self.list, "BOTTOMLEFT", ROW_W - Menu.MODE_BTN_W, 0)
  end
  self:PaintModeButton()
  b:Show()
  self:RefreshModeMenu()
end
function Menu:PaintModeButton()
  local b = self.modeBtn
  if not b then return end
  local m = self:GetMode()
  Panoply.Kit.Icon(b.arrow, MODE_ARROW[m], { size = 12 })
  b.tipBody = ("%s is on. Click to choose how the menu shows."):format(MODE_NAME[m])
end

function Menu:BuildModeControls(list)
  local b = Skin.Button(list, "", Menu.MODE_BTN_W, 28, function() Menu:ToggleModeMenu() end, "Menu mode", "Thin, full or auto.")
  b:SetFrameLevel(list:GetFrameLevel() + 8)
  local t = b:CreateTexture(nil, "ARTWORK")
  t:SetSize(12, 12); t:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.arrow = t
  b:Hide()
  self.modeBtn = b
end

-- the drop-down: three arrows with their names (the one in use lit) and, where the list has no Edit pages button, Edit pages
function Menu:ModeMenu()
  if self.modeMenu then return self.modeMenu end
  local c = Skin.Card(UIParent)
  c:SetFrameStrata("FULLSCREEN_DIALOG")
  c:SetSize(172, 80)
  c:EnableMouse(true)
  local col = Skin.colors.panel
  if c.panoplyBg then c.panoplyBg:SetVertexColor(col[1], col[2], col[3], 1) c.panoplyBg:SetAlpha(1) end
  c.head = Skin.Label(c, 9, Skin.colors.inkSoft); c.head:SetText("MENU"); c.head:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -10)
  c.buttons, c.caps = {}, {}
  for i, m in ipairs(Menu.MODES) do
    local b = Skin.Button(c, "", 44, 30, function() c:Hide() Menu:SetMode(m) end, MODE_NAME[m], MODE_BODY[m])
    b:SetPoint("TOPLEFT", c, "TOPLEFT", 10 + (i - 1) * 54, -26)
    local a = b:CreateTexture(nil, "ARTWORK")
    a:SetSize(12, 12); a:SetPoint("CENTER", b, "CENTER", 0, 0)
    Panoply.Kit.Icon(a, MODE_ARROW[m], { size = 12 })
    b.arrow, b.mode = a, m
    local cap = Skin.Text(c, 10, Skin.colors.dim)
    cap:SetText(MODE_CAP[m]); cap:SetPoint("TOP", b, "BOTTOM", 0, -4)
    c.buttons[m], c.caps[m] = b, cap
  end
  c.rule = c:CreateTexture(nil, "ARTWORK")
  Skin.Solid(c.rule, Skin.colors.hairline, 1)
  c.rule:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -78); c.rule:SetPoint("TOPRIGHT", c, "TOPRIGHT", -10, -78); c.rule:SetHeight(1)
  c.edit = Skin.Button(c, "Edit pages", 152, 26, function() c:Hide() Menu:BeginEdit() end, "Edit pages", Cat.UI_HELP.editPages)
  c.edit:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -86)
  c:Hide()
  c:HookScript("OnShow", function() Menu.Rail:Hold("dropdown", true) Menu:SyncEsc() end)
  c:HookScript("OnHide", function() Menu.Rail:Hold("dropdown", false) Menu:SyncEsc() end)
  -- closes by a click outside it, Esc, or the window closing (the shared pop-up manager)
  Skin.Popups:Adopt(c, { owner = function() return Menu.modeBtn end })
  self.modeMenu = c
  return c
end

-- the mode in use lit; Edit pages shown only where the list has no button of its own for it
function Menu:RefreshModeMenu()
  local c = self.modeMenu
  if not c then return end
  local m = self:GetMode()
  for _, k in ipairs(Menu.MODES) do
    c.buttons[k]:SetSelected(k == m)
    local col = (k == m) and Skin.colors.heading or Skin.colors.dim
    c.caps[k]:SetTextColor(col[1], col[2], col[3], 1)
  end
  local withEdit = not (self.editBtn and self.editBtn:IsShown())
  if withEdit then c.edit:Show() c.rule:Show() else c.edit:Hide() c.rule:Hide() end
  c:SetHeight(withEdit and 118 or 80)
end

function Menu:ToggleModeMenu()
  local c = self:ModeMenu()
  if c:IsShown() then c:Hide() return end
  -- the press of this very click already closed it (it was open from this button): leave it closed
  if Skin.Popups:Reopening(c, self.modeBtn) then return end
  self:RefreshModeMenu()
  c:ClearAllPoints()
  c:SetPoint("BOTTOMLEFT", self.list, "BOTTOMLEFT", 0, 28 + 8)
  if c.SetClampedToScreen then c:SetClampedToScreen(true) end
  if c.SetScale and self.list.GetEffectiveScale and UIParent.GetEffectiveScale then
    local ls, us = self.list:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if ls and us and us > 0 then c:SetScale(ls / us) end
  end
  c:Show()
end

-- auto's watch of the mouse: a frame of its own under the window, shown only in auto (a hidden frame gets no OnUpdate)
function Menu:SyncWatch()
  local w = self.watch
  if not w then return end
  if self:EffectiveMode() == "auto" then w:Show() else w:Hide() end
end
function Menu:BuildModeWatch(f)
  local w = CreateFrame("Frame", nil, f)
  w:SetSize(1, 1)
  local acc = 0
  w:SetScript("OnUpdate", function(_, dt)
    acc = acc + (dt or 0)
    if acc < 0.05 then return end
    acc = 0
    Menu:RailPoll()
  end)
  self.watch = w
  self:SyncWatch()
  -- Esc closes auto's open list the way a picked page does. The frame holds the keyboard only while the list is open and the mode
  -- drop-down is not (the drop-down's own Esc, the shared pop-up manager, closes it first); it is never touched in a fight.
  local k = CreateFrame("Frame", nil, f)
  k:SetSize(1, 1)
  k:SetScript("OnKeyDown", function(self, key)
    if not self.SetPropagateKeyboardInput or Panoply.Kit.InCombat() then return end
    if key == "ESCAPE" and Menu:EscHolds() then
      self:SetPropagateKeyboardInput(false)       -- this key press stays ours: the game does not close the window with it
      Rail:Dismiss()
    else
      self:SetPropagateKeyboardInput(true)
    end
  end)
  self.escKey = k
  -- the open list follows the clock (opened or closed); the layout follows the chosen mode
  Panoply:Listen("MENU_RAIL_CHANGED", function(open)
    -- the keyboard is given or taken a moment later: this may be running inside the Esc key's own handler
    Panoply.Compat.After(0, function() Menu:SyncEsc() end)
    if not (Menu.frame and Menu.frame:IsShown()) then return end
    -- the tip of an icon was drawn beside the thin rail: now the names lie there, so it goes (the next row the mouse enters shows its own)
    local GT = _G.GameTooltip
    if open and GT and GT.GetOwner then
      local o = GT:GetOwner()
      if o and o.page and Menu.rows[o.page.key] == o then GT:Hide() end
    end
    Menu:LayoutList()
  end)
  Panoply:Listen("MENU_MODE_CHANGED", function() Menu:ApplyMode() end)
end

-- the open list owns Esc: auto, open, no Edit pages (it has its own keys) and the drop-down not shown
function Menu:EscHolds()
  local dd = self.modeMenu
  return Rail.open and not self.editing and not (dd and dd:IsShown()) and true or false
end
function Menu:SyncEsc()
  local k = self.escKey
  if not k or Panoply.Kit.InCombat() then return end
  local on = self:EscHolds()
  if k.SetPropagateKeyboardInput then k:SetPropagateKeyboardInput(true) end
  if k.EnableKeyboard then k:EnableKeyboard(on) end
end

-- a mode was chosen: the page area takes the room the list leaves, and the list is drawn for it
function Menu:ApplyMode()
  local f = self.frame
  if not f then return end
  if Panoply.Kit.InCombat() and Panoply.Kit.Protected(self.area) then
    Panoply.Kit.Defer("menu/mode", function() Menu:ApplyMode() end)
    return
  end
  self:SyncWatch()
  if self.modeMenu then self.modeMenu:Hide() end
  local bodyX = 10 + self:ListW() + 10
  self.area:ClearAllPoints()
  self.area:SetPoint("TOPLEFT", f, "TOPLEFT", bodyX, -((self.hb or 50) + 6))
  self.area:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, Menu.AREA_BOTTOM)
  self.list:SetWidth(self:ListW())
  self:Resized(f:GetWidth() or self.W, f:GetHeight() or self.H, true)
  self:LayoutList()
end
