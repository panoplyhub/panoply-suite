-- Panoply Suite 0.9.9.9: the Professions page, redesigned: the same three tabs for every profession;
-- the shopping list is the thin list with More detail on or off, and More detail adds only the WoW Forever line.
-- Top to bottom: one header row (a pill per profession: icon, name, skill, a thin bar; the selected one in the kit's selected look;
-- More detail), the Next step card (the full card on Plan, one line on Recipes and Profit: a click opens it), the tabs Plan / Recipes /
-- Profit (the same three for every profession), and the tab's content, the only part that scrolls.
-- The look is the shared kit's (UI/KitParts.lua): cards with no border, a thin line between rows, gold section headings, a line under
-- the tab bar, WoW's own icons. Every item shows its icon and its name in its quality colour; hovering it shows the game's own tooltip
-- with Panoply's lines under it; clicking it opens it (its recipe in Recipes with a Back link, else Where to get it); Shift-click links
-- it in chat. While the profession is open here, Craft makes the number in the box beside it and Make all as many as your bags allow
-- (one click = one crafting order to the game; nothing crafts by itself).
-- The data is UI/ProfDeskModel.lua's. The starter guide (nothing learned yet), the trade camp and Mage Research keep their 0.9.9.8.1
-- drawing (UI/ProfPage.lua), under the new header.
local ADDON, Panoply = ...
local PUI = Panoply.ProfUI
local Page = PUI.PageFrame
local Skin, Kit, C, PD = Panoply.Skin, Panoply.Kit, Panoply.Compat, Panoply.ProfData
local SP, TH, TW = Skin.SP, Skin.TextHeight, Skin.TextWidth
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local function PR() return Panoply.Professions end
local function PM() return Panoply.ProfMarket end
local function money(c) return Panoply.Util.FormatMoney(c or 0) end
local function inCombat() return C.InCombat() end
local function plainText(t) return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

Page.DESK = { PLAN_ROOM = 250, PILL_H = 30, TWO_COL = 700, NARROW = 640, ROW_H = 26, GAP = 12, CARD_PAD = 10, TABS_MIN = 280 }
local D = Page.DESK

local TONES = { good = "state.good", bad = "state.bad", warn = "state.warn", idle = "text.muted", muted = "text.muted", primary = "text.primary" }
local function toneColor(t) return Kit.Color(TONES[t or ""] or "text.primary") end
local function setTone(fs, t) local c = toneColor(t) fs:SetTextColor(c[1], c[2], c[3], 1) end

-- The zone names of more than one word (Data/ZoneLevels.lua), kept whole when a row's words wrap (Skin.WrapKeep): a list of the
-- guide's zones, a table cell or a "drops in" line never breaks inside a place's name
local zoneNames
local function zoneKeep()
  if zoneNames then return zoneNames end
  local out = {}
  for _, r in pairs(Panoply.ZoneLevels and Panoply.ZoneLevels.ROWS or {}) do
    if type(r) == "table" and type(r[1]) == "string" and r[1]:find(" ", 1, true) then out[#out + 1] = r[1] end
  end
  table.sort(out, function(a, b) return #a > #b end)
  zoneNames = out
  return out
end
-- A row's words with place names kept whole; `lines`: also broken into lines here (with a little room to spare), so the lines drawn
-- are the lines counted for the row's height whatever renders them (a row's muted second line)
local function keepWords(fs, text, w, lines)
  if type(text) ~= "string" or not text:find(" ", 1, true) or not Skin.WrapKeep then return text end
  local w2 = lines and floor(w * 0.95) or w
  local t = Skin.WrapKeep(fs, text, w2, zoneKeep())
  if lines and Skin.BreakLines then t = Skin.BreakLines(fs, t, w2) end
  return t
end
D.KeepWords = keepWords

-------------------------------------------------------------------------------
-- One row: picture (item slot / spell / icon), words (a second muted line under them), columns and right-hand words; the kit's
-- row light under the mouse, the game's tooltip of the item, a click that opens the item, Shift-click links it.
-------------------------------------------------------------------------------
-- e: text, sub, right, rightTone, item (the row IS this item: its name takes the quality colour), iconItem (the row is ABOUT it), spell,
--    icon, quality, bar = {r,g,b}, done, current, onClick, spot, tip, tipBody, cols = { {text, w, tone} } (right side, before right),
--    action = { label, onClick, tip, tipBody, off } (a button under the row's words; off: it shows its words and does nothing)
local function deskRow(p, cd, e, x, y, w)
  local r = { entry = e }
  local f = Page.TakeRowButton(p, cd)
  r.tipFrame = f
  f.tip, f.tipBody = e.tip or plainText(e.text), e.tipBody
  local plain = Skin.Tooltip(f, f.tip, f.tipBody)
  local item = e.item or e.iconItem
  f.panoplyShowTip = function()
    local opts = { anchor = "ANCHOR_TOP", name = f.tip, body = f.tipBody }
    if item then return Panoply.Icons:ShowItemTip(f, item, opts) end
    if e.spell then return Panoply.Icons:ShowSpellTip(f, e.spell, opts) end
    if f.tip then return plain() end
  end
  f.panoplyTipItem, f.panoplyTipSpell = item, e.spell
  local hover = Page.RowLight(cd)
  local btnW = (e.spot and e.spot.map) and 26 or 0
  local inner = w - btnW
  local tx = (e.bar and 6 or 0) + ((item or e.spell or e.icon) and 32 or (e.done and 26 or 8))
  -- right side: the columns, then the right-hand words
  local colsW = 0
  for _, c in ipairs(e.cols or {}) do colsW = colsW + c[2] end
  r.right = Skin.Ink(cd, 11, Kit.Color("text.muted"))
  if r.right.SetJustifyH then r.right:SetJustifyH("RIGHT") end
  r.right:SetText(e.right or "")
  if e.rightTone then setTone(r.right, e.rightTone) end
  local solo = (e.right or "") == ""
  local room = inner - tx - colsW
  -- (the right-hand words get a little more than their measured width, so a renderer whose letters run a little wider keeps them on
  -- one line)
  local rtw = ceil(TW(r.right) * 1.06) + 4
  local rw = solo and 0 or min(rtw, floor(room * 0.45))
  -- right-hand words stay one line: longer ones go under the row's words instead (a trainer and city, a zone list)
  if not solo and rtw > rw and ceil(TW(r.right)) > 110 then
    e = setmetatable({ sub = ((e.sub or "") ~= "" and (e.sub .. " \194\183 ") or "") .. plainText(e.right), right = "" }, { __index = e })
    r.entry = e
    r.right:SetText("")
    solo, rw = true, 0
  end
  local tw = room - (solo and 0 or (rw + SP.s)) - 4
  r.text = Skin.Ink(cd, 12)
  r.text:SetWidth(tw)
  r.text:SetText(keepWords(r.text, e.text or "", tw))
  if e.item then
    local q = e.quality or (C.ItemInfo(e.item) or {}).quality
    local qc = q and C.QualityColor(q)
    if qc then r.text:SetTextColor(qc[1], qc[2], qc[3], 1) else setTone(r.text, nil) end
    if not q then
      local id = C.ItemIDFromLink(e.item)
      if id then p.waitRows = p.waitRows or {} p.waitRows[id] = p.waitRows[id] or {} table.insert(p.waitRows[id], r) end
    end
  elseif e.done then setTone(r.text, "muted") end
  -- a row ABOUT an item whose words carry its name (a route stretch: "Craft 10 x Medium Leather"): while the game has not sent the item,
  -- the name is plain; when it arrives, the name in the words takes its quality colour (Page.ItemArrived; colours only, safe in a fight)
  if e.iconItem and e.lateName and not e.quality then
    local id = C.ItemIDFromLink(e.iconItem)
    if id and not (C.ItemInfo(id) or {}).quality then
      local words, nm = e.text or "", e.lateName
      r.repaint = function()
        local q = (C.ItemInfo(id) or {}).quality
        if not q then return end
        local s0, s1 = words:find(nm, 1, true)
        if s0 then r.text:SetText(words:sub(1, s0 - 1) .. PUI.Coloured(id, nm, q) .. words:sub(s1 + 1)) end
      end
      p.waitRows = p.waitRows or {} p.waitRows[id] = p.waitRows[id] or {} table.insert(p.waitRows[id], r)
    end
  end
  local th = ceil(TH(r.text, tw)); r.text:SetHeight(th)
  local sh = 0
  if (e.sub or "") ~= "" then
    r.sub = Skin.Ink(cd, 11, Kit.Color("text.muted"))
    r.sub:SetWidth(tw); r.sub:SetText(keepWords(r.sub, e.sub, tw, true))
    r.sub.panoplyRowItem = e.item   -- (the line is about this row's item: two items may need the same, tests/uirender.lua "twice")
    sh = ceil(TH(r.sub, tw)); r.sub:SetHeight(sh)
  end
  local rth = solo and 0 or ceil(TH(r.right, max(1, rw)))
  r.right:SetWidth(max(1, rw)); if not solo then r.right:SetHeight(rth) else r.right:Hide() end
  local body = th + (sh > 0 and (sh + 1) or 0)
  local act = e.action
  if act then
    if act.off then
      -- done ("On your shopping list"): the kit's status chip, a word that is plainly not a button; its hover says where it is
      r.action = Kit.StatusChip(cd, "state.good", act.label)
      -- (a font drawn a few per cent wider than it was measured still ends inside the chip: the chip fits its words exactly)
      local slack = ceil(TW(r.action.label) * 0.06)
      r.action.label:SetWidth(r.action.label:GetWidth() + slack); r.action:SetWidth(r.action:GetWidth() + slack)
      if r.action.EnableMouse then r.action:EnableMouse(true) end
      Skin.Tooltip(r.action, act.tip or act.label, act.tipBody)
    else
      -- the kit's button in its raised look (lighter fill, brass line): on a card the plain button's fill is the card's own colour
      -- (Skin.colors.button = surface.1), so it read as a line of text
      r.action = Skin.Button(cd, act.label, 60, 22, act.onClick, act.tip or act.label, act.tipBody)
      Skin.FitButton(r.action, 60, max(60, tw))
      r.action:SetSelected(true)
    end
    body = body + 3 + r.action:GetHeight()
  end
  local rh = max(D.ROW_H, body + 8, rth + 8)
  local ty = floor((rh - body) / 2)
  r.text:SetPoint("TOPLEFT", cd, "TOPLEFT", x + tx, y - ty)
  if r.sub then r.sub:SetPoint("TOPLEFT", cd, "TOPLEFT", x + tx, y - ty - th - 1) end
  if r.action then r.action:SetPoint("TOPLEFT", cd, "TOPLEFT", x + tx, y - ty - th - (sh > 0 and (sh + 1) or 0) - 3) end
  if not solo then r.right:SetPoint("TOPRIGHT", cd, "TOPLEFT", x + inner - 4, y - floor((rh - rth) / 2)) end
  -- columns, right-aligned, between the words and the right-hand words
  local cx = x + inner - 4 - (solo and 0 or (rw + SP.s))
  r.cols = {}
  for i = #(e.cols or {}), 1, -1 do
    local c = e.cols[i]
    local fs = Skin.Ink(cd, 11, Kit.Color("text.primary"))
    if fs.SetJustifyH then fs:SetJustifyH("RIGHT") end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    fs:SetWidth(c[2] - SP.s)
    Skin.Ellipsize(fs, c[1] or "", c[2] - SP.s)
    local ch = ceil(TH(fs, c[2] - SP.s)); fs:SetHeight(ch)
    if c[3] then setTone(fs, c[3]) end
    fs:SetPoint("TOPRIGHT", cd, "TOPLEFT", cx, y - floor((rh - ch) / 2))
    cx = cx - c[2]
    r.cols[i] = fs
  end
  if e.bar then
    local b = cd:CreateTexture(nil, "ARTWORK")
    Skin.Solid(b, e.bar, 1)
    b:SetSize(3, rh - 8); b:SetPoint("TOPLEFT", cd, "TOPLEFT", x + 2, y - 4)
    r.bar = b
  end
  local px = x + (e.bar and 6 or 0) + 4
  if item or e.spell or e.icon then
    local slot = Page.TakeSlot(p, cd)
    slot:SetPoint("TOPLEFT", cd, "TOPLEFT", px, y - floor((rh - Page.SLOT) / 2))
    if item then Page.SlotItem(slot, item, e.quality)
    else
      slot:Set((e.spell and Panoply.Icons:Spell(e.spell)) or e.icon or PUI.IconFor(PUI.selected))
      if slot.icon.SetTexCoord then slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
    end
    r.slot, r.icon = slot, slot.icon
  end
  if e.done then
    r.check = cd:CreateTexture(nil, "OVERLAY"); r.check:SetSize(14, 14)
    Skin.SetMark(r.check, "Ready")
    if r.slot then r.check:SetPoint("BOTTOMRIGHT", r.slot, "BOTTOMRIGHT", 3, -3)
    else r.check:SetPoint("TOPLEFT", cd, "TOPLEFT", px + 2, y - floor((rh - 14) / 2)) end
  end
  if e.current then
    r.hl = cd:CreateTexture(nil, "BACKGROUND")
    Skin.Round(r.hl, Skin.RADIUS.row, Skin.TEX.RFill)
    r.hl:SetVertexColor(Skin.colors.accent[1], Skin.colors.accent[2], Skin.colors.accent[3], Skin.ALPHA.rowHighlight)
    r.hl.panoplyLayoutSkip = true
    r.hl:SetPoint("TOPLEFT", cd, "TOPLEFT", x, y); r.hl:SetSize(w, rh)
  end
  if btnW > 0 then
    r.arrow = PUI.ArrowButton(cd, function(self) PUI:PointAt(self.spot, self.label2) end)
    r.arrow.spot, r.arrow.label2 = e.spot, plainText(e.text)
    r.arrow:SetPoint("TOPLEFT", cd, "TOPLEFT", x + w - 22, y - floor((rh - 20) / 2))
  end
  f:SetPoint("TOPLEFT", cd, "TOPLEFT", x, y); f:SetSize(inner, rh)
  if r.action and r.action.SetFrameLevel and f.GetFrameLevel then r.action:SetFrameLevel(f:GetFrameLevel() + 2) end
  -- a trainer visit of a profession you know: a click opens it (a spell, so a secure button over the row's words; the arrow stays
  -- clear of it). Made and moved only out of a fight: a row drawn in a fight has none, and the page is drawn again after it.
  if e.openProf then
    PUI:SetOpen(r, cd, e.openProf)
    PUI:PlaceOpen(r, cd, x, y, inner, rh)
  end
  f:SetScript("OnEnter", function(self)
    if not e.current then
      hover:ClearAllPoints(); hover:SetPoint("TOPLEFT", cd, "TOPLEFT", x, y); hover:SetSize(w, rh); hover:Show(); hover.panoplyRow = r
    end
    if self.panoplyShowTip then self.panoplyShowTip() end
  end)
  f:SetScript("OnLeave", function()
    if hover.panoplyRow == r then hover:Hide() hover.panoplyRow = nil end
    if _G.GameTooltip then GameTooltip:Hide() end
  end)
  f:SetScript("OnClick", function()
    local id = item and C.ItemIDFromLink(item)
    if id and _G.IsShiftKeyDown and IsShiftKeyDown() and _G.ChatEdit_InsertLink then
      local info = C.ItemInfo(id)
      ChatEdit_InsertLink((info and info.link) or ("item:" .. id))
      return
    end
    if e.onClick then e.onClick() end
  end)
  r.link = e.onClick
  r.height = rh
  p.rows[#p.rows + 1] = r
  return rh
end
Page.DeskRow = deskRow

-- rows in one card, a thin line between them (the kit's list: Kit.ListBack, Kit.ListLine); returns the height used
local function deskList(p, cd, rows, x, y, w)
  if #rows == 0 then return 0 end
  local start = y
  local first = #p.rows + 1
  for i, e in ipairs(rows) do
    if i > 1 then Kit.ListLine(cd, x + 8, y, w - 16) end
    y = y - deskRow(p, cd, e, x, y, w)
  end
  local back = Kit.ListBack(cd, x, start, w, start - y, 1)
  p.rows[first].back = back
  return start - y
end
Page.DeskList = deskList

-- a gold section heading (the kit's), with muted words at its right when there is room; returns its height
local function heading(cd, title, right, x, y, w)
  local hd = Kit.SectionHeader(cd, { title = title, size = 13 })
  local rfs
  if (right or "") ~= "" then
    rfs = Skin.Ink(cd, 11, Kit.Color("text.muted"))
    if rfs.SetJustifyH then rfs:SetJustifyH("RIGHT") end
    rfs:SetText(right)
  end
  local titleW = ceil(TW(hd.title)) + 4
  if rfs and rfs.SetWordWrap then rfs:SetWordWrap(false) end
  local rw = rfs and ceil(TW(rfs)) + 8 or 0
  if rfs and titleW + rw + SP.m <= w then
    local hh = hd:Layout(x, y, w)
    hd.title:SetWidth(titleW)
    rfs:SetWidth(rw); rfs:SetHeight(ceil(TH(rfs, rw)))
    rfs:SetPoint("TOPRIGHT", cd, "TOPLEFT", x + w, y - 1)
    return hh + SP.s, hd
  end
  local hh = hd:Layout(x, y, w)
  if rfs then
    rfs:SetWidth(w); if rfs.SetJustifyH then rfs:SetJustifyH("LEFT") end
    if rfs.SetWordWrap then rfs:SetWordWrap(true) end
    local rh = ceil(TH(rfs, w)); rfs:SetHeight(rh)
    rfs:SetPoint("TOPLEFT", cd, "TOPLEFT", x, y - hh - SP.xs)
    hh = hh + SP.xs + rh
  end
  return hh + SP.s, hd
end
-- a muted (or toned) paragraph; returns its height
local function para(cd, text, x, y, w, size, tone)
  local fs = Skin.Ink(cd, size or 11, Kit.Color(tone and TONES[tone] or "text.muted"))
  fs:SetText(text or "")
  fs:SetWidth(w)
  fs:SetPoint("TOPLEFT", cd, "TOPLEFT", x, y)
  local h = ceil(TH(fs, w)); fs:SetHeight(h)
  return h, fs
end
-- a no-break space (UTF-8): keeps the two words of a button's name on one line when a note wraps (the client breaks lines at spaces)
local NBSP = "\194\160"
-- The width a note is drawn at so that it reads in one line or in two lines of about the same length (0.9.9.9 small, item 1): the whole
-- text when it fits one line with room to spare, else about 58% of its one-line width (two lines, the last never holding one word
-- alone, whichever way the client's fonts differ a little from the measure). false: it cannot be two lines in w.
-- A text with its own line break (the notes beside the buttons break at their punctuation, so the words "Make all" are never split):
-- drawn at the width of its longest line plus room to spare; false when that does not fit in w.
function D.NoteWidth(fs, w, text)
  if text:find("\n", 1, true) then
    local need = 0
    for line in (text .. "\n"):gmatch("(.-)\n") do
      local n, _, tot = Skin.WrapMeasure(fs, 100000, line)
      if not (n and tot) then return w end
      need = max(need, tot)
    end
    local nw = ceil(need * 1.06) + 2
    if nw <= w then return nw end
    return false
  end
  local n, _, total = Skin.WrapMeasure(fs, 100000, text)
  if not (n and total and total > 0) then return w end
  if total <= 0.9 * w then return w end
  local half = ceil(0.58 * total)
  if half <= w then return half end
  return false
end
-- a small button that fits its words
local function smallButton(parent, label, onClick, tip, tipBody, minW, maxW)
  local b = Skin.Button(parent, label, 60, 24, onClick, tip or label, tipBody)
  Skin.FitButton(b, minW or 40, maxW or 260)
  return b
end
-- a row of buttons, left to right, wrapping; returns the height used
local function buttonRow(parent, buttons, x, y, w)
  local cx, cy, rh = x, y, 0
  for _, b in ipairs(buttons) do
    local bw = min(b:GetWidth(), w)
    if cx > x and cx + bw > x + w then cx = x cy = cy - rh - SP.xs rh = 0 end
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", parent, "TOPLEFT", cx, cy); b:Show()
    cx = cx + bw + SP.s
    rh = max(rh, b:GetHeight())
  end
  return y - cy + rh
end

-------------------------------------------------------------------------------
-- The header row: a pill per profession, More detail
-------------------------------------------------------------------------------
-- the status of a profession, in the hover of its pill (0.9.5's chips: the word, once; the Next step card says what to do)
PUI.STATUS_WORDS = { train = "Train now", blocked = "Blocked", maxed = "Maxed", craft = "Craft", gather = "Gather" }
local function pill(parent, e, v, selected, short)
  local skill = (v and v.rank and (v.max or 0) > 0) and ("%d/%d"):format(v.rank, v.max) or "not learned"
  local label = short and skill or (e.label .. "  " .. skill)
  if e.kind == "starter" then label = e.label end
  local st = v and v.status and PUI.STATUS_WORDS[v.status]
  local body = (v and v.next and v.next.title) or (v and v.skill) or nil
  if e.kind == "notlearned" then body = "Not learned yet. " .. (body or "") end
  local b = Skin.Button(parent, label, 100, D.PILL_H, function() PUI:Select(e.id) end, e.label,
    st and (st .. ": " .. (body or "")) or body)
  b.panoplyStatus = v and v.status or nil
  local ic = b:CreateTexture(nil, "ARTWORK")
  ic:SetSize(18, 18)
  if ic.SetTexCoord then ic:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  ic:SetTexture(PUI.IconFor(e.id))
  ic:SetPoint("LEFT", b, "LEFT", 6, 0)
  b.icon = ic
  b.label:ClearAllPoints(); b.label:SetPoint("CENTER", b, "CENTER", 10, 1)
  Skin.FitButton(b, 60, 260)
  if selected then b:SetSelected(true) end
  -- the thin skill bar along the pill's foot
  if v and v.rank and (v.max or 0) > 0 then
    local w = b:GetWidth() - 16
    local bg = b:CreateTexture(nil, "ARTWORK")
    Skin.Solid(bg, Skin.colors.hairline, 1)
    bg:SetSize(w, 2); bg:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 8, 2)
    local fg = b:CreateTexture(nil, "OVERLAY")
    local c = Kit.Accent(PUI.Kind(e.id) == "gathering" and "gathering" or (PD.SECONDARY and PD.SECONDARY[e.id]) and "secondary" or "professions")
    Skin.Solid(fg, c, 1)
    fg:SetSize(max(1, floor(w * min(1, v.rank / max(1, v.max)))), 2); fg:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 8, 2)
    b.bar, b.barFill = bg, fg
  end
  b.panoplyProf = e.id
  return b
end

function Page:DeskHeader(p, fixed, entries, views, W)
  local sel = PUI.selected
  -- More detail (saved), at the right
  local more = smallButton(fixed, "More detail", function() PUI:SetMore(not PUI:More()) Panoply.Menu:RefreshCurrent() end, "More detail",
    "Adds the WoW Forever line (campsite, trade camp, Legacy, specialization), the page's own settings, your campsite list, rare finds and your other professions.", 60, 140)
  more:SetSelected(PUI:More())
  p.moreBtn = more
  local mw = more:GetWidth()
  local room = W - mw - SP.m
  local list = {}
  -- a pill per profession (and Mage Research); a profession not learned has one while it is the one shown (picked under More detail);
  -- with nothing learned, "Start here" (the starter guide)
  for _, e in ipairs(entries) do
    if e.kind == "prof" or e.kind == "research" or e.kind == "starter" or (e.kind == "notlearned" and e.id == sel) then list[#list + 1] = e end
  end
  -- wide pills first; where they do not fit one row, the ones not selected shrink to icon + skill (the name in the hover)
  -- with nothing learned there is no Plan to hold the More detail strip: the trade camp (WoW Forever) is a button in this row, and
  -- More detail (nothing to add to the starter guide) is not shown
  local starter = PUI:Starter()
  if starter then more:Hide() room = W end
  local function build(short)
    local out, total = {}, 0
    for _, e in ipairs(list) do
      local b = pill(fixed, e, views[e.id] or ((e.kind == "prof" or e.kind == "notlearned") and PUI:View(e.id, { noRows = true })) or nil, e.id == sel, short and e.id ~= sel)
      out[#out + 1] = b
      total = total + b:GetWidth() + SP.s
    end
    p.campBtn = nil
    if starter and C.IsForever() then
      local cb = smallButton(fixed, "Trade camp", function() PUI:Select("Trade camp") end, "Trade camp", "Favor, reputation, crates and writs of the trade camp.", 60, 160)
      cb:SetSelected(sel == "Trade camp")
      out[#out + 1] = cb
      total = total + cb:GetWidth() + SP.s
      p.campBtn = cb
    end
    return out, total
  end
  local pills, total = build(false)
  if total > room then
    for _, b in ipairs(pills) do b:Hide() end
    pills, total = build(true)
  end
  -- still no room beside the pills: More detail goes to the right end of the tab bar (DrawDesk), the pills get the whole row
  p.moreOnTabs = (not starter and total > room) or nil
  p.cards = {}
  local h = buttonRow(fixed, pills, 0, 0, p.moreOnTabs and W or room)
  for _, b in ipairs(pills) do if b.panoplyProf then p.cards[b.panoplyProf] = b end end
  if not p.moreOnTabs and not starter then
    more:ClearAllPoints(); more:SetPoint("TOPLEFT", fixed, "TOPLEFT", W - mw, -floor((D.PILL_H - more:GetHeight()) / 2)); more:Show()
  end
  p.pills = pills
  return max(h, D.PILL_H)
end

-------------------------------------------------------------------------------
-- The Next step card
-------------------------------------------------------------------------------
function Page:DeskCard(p, fixed, card, name, v, X, y, DW, compact)
  local s = Kit.Surface(fixed, 1)
  s:SetPoint("TOPLEFT", fixed, "TOPLEFT", X, y)
  s:SetAccent((card.kind == "blueprint" or card.kind == "favor") and Kit.Color("state.bad") or "professions")
  p.nextCard, p.deskCard = s, card
  local pad = D.CARD_PAD
  local iw = DW - 2 * pad
  if compact then
    local f = CreateFrame("Button", nil, s)
    f.panoplyLayoutSkip = true
    local lab = Skin.Label(s, 10); lab:SetText("NEXT STEP")
    lab:SetPoint("TOPLEFT", s, "TOPLEFT", pad, -9)
    local lw = ceil(TW(lab)) + 4; lab:SetWidth(lw); lab:SetHeight(ceil(TH(lab, lw)))
    local hint = Skin.Ink(s, 11, Kit.Color("text.muted")); hint:SetText("click to open the full step")
    if hint.SetJustifyH then hint:SetJustifyH("RIGHT") end
    if hint.SetWordWrap then hint:SetWordWrap(false) end
    local hw = ceil(TW(hint)) + 8
    local tw = iw - lw - SP.m
    if hw + 160 < tw then tw = tw - hw - SP.m hint:SetWidth(hw) hint:SetHeight(ceil(TH(hint, hw))) hint:SetPoint("TOPRIGHT", s, "TOPRIGHT", -pad, -9)
    else hint:Hide() end
    -- one line: cut short with "..." when it is longer; the whole step is in the hover and a click opens it
    -- the parts that fit, most important first (the step, how many now, the skill range); the hint goes first when room is short
    local t = Skin.Ink(s, 12, Kit.Color("text.primary"))
    if t.SetWordWrap then t:SetWordWrap(false) end
    local function fits(text, w) t:SetText(text) return ceil(TW(t)) + 2 <= w end
    local parts = card.compactParts or { plainText(card.compact or ""):gsub("^Next step: ", "") }
    local function build(w)
      local line = ""
      for i, part in ipairs(parts) do
        if (part or "") ~= "" then
          local try = line == "" and part or (line .. " \194\183 " .. part)
          if fits(try, w) then line = try elseif i == 1 then return nil end
        end
      end
      return line
    end
    local line = build(tw)
    if not line and hint:IsShown() then hint:Hide() tw = iw - lw - SP.m line = build(tw) end
    t:SetWidth(tw)
    if line then t:SetText(line)
    else
      -- the step alone is longer than the line: it takes a second line (never cut with "..."); a third would be too many, then it is cut
      if t.SetWordWrap then t:SetWordWrap(true) end
      t:SetText(keepWords(t, parts[1] or "", tw))
      if ceil(TH(t, tw)) > 2 * ceil(TH(lab, lw)) + 12 then
        if t.SetWordWrap then t:SetWordWrap(false) end
        Skin.Ellipsize(t, parts[1] or "", tw)
      end
    end
    local th = ceil(TH(t, tw)); t:SetHeight(th)
    t:SetPoint("TOPLEFT", s, "TOPLEFT", pad + lw + SP.m, -8)
    local h = max(th, 14) + 16
    s:SetSize(DW, h)
    f:SetAllPoints(s)
    Skin.Tooltip(f, "Next step", card.compact)
    f:SetScript("OnEnter", function(self) if self.panoplyShowTip then self.panoplyShowTip() end end)
    f:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
    f:SetScript("OnClick", function() PUI.cardOpen = true Panoply.Menu:RefreshCurrent() end)
    s.panoplyCompact, s.panoplyClick = t, f
    return h
  end
  -- buttons at the right (a column), the words beside them
  local btns = {}
  for _, k in ipairs(card.buttons or {}) do
    local rec = card.recipe or card.openRecipe   -- (the recipe crafted, or the one a guide step teaches)
    if k == "open" and rec then
      btns[#btns + 1] = smallButton(s, "Open recipe", function() PUI:OpenRecipeNamed(rec.name, (card.itemName or rec.name) .. " (next step)") end,
        "Open recipe", "Opens this recipe in the Recipes tab, with a Back link to here.", 90, 160)
      btns[#btns].panoplyPrimary = true
      btns[#btns]:SetSelected(true)
    elseif k == "shop" then
      btns[#btns + 1] = smallButton(s, "Shopping list", function() PUI.page = "Plan" PUI.planHalf = "shop" PUI.cardOpen = nil Panoply.Menu:RefreshCurrent() end,
        "Shopping list", "Shows what to buy for the rest of this rank.", 90, 160)
    elseif k == "map" and card.spot then
      btns[#btns + 1] = smallButton(s, "Show on map", function() PUI:ShowOnMap(card.spot) end, "Show on map", "Shows the place on your map.", 90, 160)
    elseif k == "list" and card.buyRecipe then
      -- a recipe to buy: onto the shopping list named for the profession; as on the route's row: the kit's button in its raised look,
      -- and once on the list the kit's status chip (a word, no click; its hover says where the list is)
      local br = card.buyRecipe
      local b
      if PUI:OnShoppingList(name, br.id, br.name) then
        b = Kit.StatusChip(s, "state.good", PUI.ON_LIST)
        local slack = ceil(TW(b.label) * 0.06)
        b.label:SetWidth(b.label:GetWidth() + slack); b:SetWidth(b:GetWidth() + slack)
        if b.EnableMouse then b:EnableMouse(true) end
        Skin.Tooltip(b, PUI.ON_LIST, PUI.ON_LIST_TIP:format(br.name, name))
        b.panoplyChip = true
      else
        b = smallButton(s, PUI.ADD_TO_LIST, function() PUI:AddToShoppingList(name, br.id, br.name) Panoply.Menu:RefreshCurrent() end,
          PUI.ADD_TO_LIST, PUI.ADD_TO_LIST_TIP:format(br.name, name), 90, 220)
        b:SetSelected(true)
      end
      btns[#btns + 1] = b
    end
  end
  local bw = 0
  for _, b in ipairs(btns) do bw = max(bw, b:GetWidth()) end
  local stack = #btns > 0 and iw - bw - SP.m >= 300
  local tw = stack and (iw - bw - SP.m) or iw
  local cy = -pad
  local lab = Skin.Label(s, 10); lab:SetText(card.label or "NEXT STEP")
  lab:SetPoint("TOPLEFT", s, "TOPLEFT", pad, cy); lab:SetWidth(tw)
  local lh = ceil(TH(lab, tw)); lab:SetHeight(lh)
  cy = cy - lh - SP.xs
  -- the big line: "Craft 11 x [icon] Medium Armor Kit" (the item's picture and name: hover = the game's tooltip, click = open it)
  if card.kind == "craft" and card.item then
    local pre = Skin.Name(s, 15)
    pre:SetText(card.pre or ("Craft %d x"):format(card.crafts or 0))
    if pre.SetWordWrap then pre:SetWordWrap(false) end
    local pw = ceil(TW(pre)) + 4
    pre:SetSize(pw, 22); pre:SetPoint("TOPLEFT", s, "TOPLEFT", pad, cy)
    local rowY = cy
    local cd = s
    local e = { item = card.item, text = card.itemName, quality = card.quality, tip = card.itemName,
      tipBody = "Click: open its recipe.", onClick = function() PUI:OpenItem(card.item, (card.itemName or "") .. " (next step)") end }
    local h = deskRow(p, cd, e, pad + pw, rowY + 2, max(120, tw - pw))
    p.cardItem = p.rows[#p.rows]
    cy = cy - max(22, h - 4) - SP.xs
  elseif card.guideStep and card.pre and (card.item or card.spell) then
    -- a guide step to learn a recipe or buy a tool: "Buy [icon] Pattern: Runecloth Shoulders", then "from <seller> in <place> (<price>)"
    -- under it (the step's own words, split around the thing it names, which has its picture and the game's tooltip)
    local pre = Skin.Name(s, 15)
    pre:SetText(card.pre)
    if pre.SetWordWrap then pre:SetWordWrap(false) end
    local pw = ceil(TW(pre)) + 4
    pre:SetSize(pw, 22); pre:SetPoint("TOPLEFT", s, "TOPLEFT", pad, cy)
    p.cardPre = pre
    -- (a pattern, plans, formula or schematic is not made or used here: its click opens the recipe it teaches, or does nothing)
    local opensItem = card.item and not card.recipeItem
    local e = { item = card.item, spell = (not card.item) and card.spell or nil, text = card.itemName, quality = card.quality, tip = card.itemName,
      tipBody = opensItem and "Click: open it." or (card.openRecipe and "Click: open its recipe." or nil),
      onClick = opensItem and function() PUI:OpenItem(card.item, (card.itemName or "") .. " (next step)") end
        or (card.openRecipe and function() PUI:OpenRecipeNamed(card.openRecipe.name, (card.itemName or "") .. " (next step)") end) or nil }
    local h = deskRow(p, s, e, pad + pw, cy + 2, max(120, tw - pw))
    p.cardItem = p.rows[#p.rows]
    cy = cy - max(22, h - 4) - SP.xs
    if (card.post or "") ~= "" then
      local big = Skin.Name(s, 15)
      local words = card.post
      big:SetText(words)
      if ceil(TW(big)) + 2 > tw then words = (words:gsub(" in ", "\nin ", 1)) end
      big:SetText(words)
      big:SetWidth(tw)
      local bh = ceil(TH(big, tw)); big:SetHeight(bh)
      big:SetPoint("TOPLEFT", s, "TOPLEFT", pad, cy)
      p.cardBig = big
      cy = cy - bh - SP.xs
    end
  else
    local big = Skin.Name(s, 15)
    -- (a guide step names a person and a place: "Buy Pattern: ... from Werg Thickblade in Western Plaguelands (1g 20s)"; when it is longer
    -- than the card it breaks before "from" and then before "in", so no name is split across two lines)
    local words = card.big or ""
    big:SetText(words)
    if ceil(TW(big)) + 2 > tw then
      for _, at in ipairs({ " from ", " in " }) do
        local over = false
        for line in (words .. "\n"):gmatch("(.-)\n") do big:SetText(line) if ceil(TW(big)) + 2 > tw then over = true end end
        if not over then break end
        words = words:gsub(at, "\n" .. at:sub(2), 1)
      end
    end
    big:SetText(words)
    big:SetWidth(tw)
    local bh = ceil(TH(big, tw)); big:SetHeight(bh)
    big:SetPoint("TOPLEFT", s, "TOPLEFT", pad, cy)
    p.cardBig = big
    cy = cy - bh - SP.xs
  end
  if card.skillLine then
    local h = para(s, card.skillLine, pad, cy, tw, 12, "muted")
    cy = cy - h - SP.xs
  elseif (card.line or "") ~= "" then
    local h = para(s, card.line, pad, cy, tw, 12, "muted")
    cy = cy - h - SP.xs
  end
  if (card.after or "") ~= "" then
    local h, fs = para(s, card.after, pad, cy, tw, 12, nil)
    p.cardAfter = fs
    cy = cy - h - SP.xs
  end
  if (card.need or "") ~= "" then
    local h, fs = para(s, card.need, pad, cy, tw, 12, "warn")
    p.cardNeed = fs
    cy = cy - h - SP.xs
  end
  -- the materials, each as icon + quality-coloured name + "have x of y" (hover = the game's tooltip; click = open it)
  if card.mats and #card.mats > 0 then
    local mx = pad
    local rowH = 0
    for _, m in ipairs(card.mats) do
      local e = { item = m.id, text = m.name, quality = m.quality, right = ("have %d of %d"):format(m.have, m.need),
        rightTone = m.have >= m.need and "good" or nil, tip = m.name,
        tipBody = ("Have %d of the %d this step needs. Click: open it."):format(m.have, m.need),
        onClick = function() PUI:OpenItem(m.id, (card.itemName or "") .. " (next step)") end }
      local probe = Skin.Ink(s, 12); probe:SetText(m.name or "")
      local probe2 = Skin.Ink(s, 11); probe2:SetText(("have %d of %d"):format(m.have, m.need))
      -- (wide enough that the row's right-hand words get their whole width: a row gives them at most 45% of its room, so a short name
      -- such as "Black Dye" beside "have 0 of 36" at 1.3x text would wrap them)
      local ew = min(tw, max(32 + ceil(TW(probe)) + ceil(TW(probe2) * 1.06) + 4 + 3 * SP.s + 12, 32 + ceil((ceil(TW(probe2) * 1.06) + 4) / 0.45) + 8))
      probe:Hide(); probe2:Hide()
      if mx > pad and mx + ew > pad + tw then mx = pad cy = cy - rowH rowH = 0 end
      local h = deskRow(p, s, e, mx, cy, ew)
      p.cardMats = p.cardMats or {}
      p.cardMats[#p.cardMats + 1] = p.rows[#p.rows]
      mx = mx + ew + SP.s
      rowH = max(rowH, h)
    end
    cy = cy - rowH - SP.xs
  end
  -- (a craft step with no stretch of the plan behind it, such as "Learn Rough Grinding Stone from Smith Argus", has no counts: no line)
  if card.kind == "craft" and card.now then
    local more = (card.more or 0) > 0 and ("; " .. PUI.MoreWords(card.now, card.now + card.more)) or ""
    local h = para(s, ("You can make |cff%s%d now|r%s. %s"):format(card.now > 0 and "6fd08c" or "d9d4c7", card.now, more, card.short or ""), pad, cy, tw, 12, nil)
    cy = cy - h - SP.xs
  end
  if card.coming then
    local h = para(s, card.coming, pad, cy, tw, 11, "muted")
    cy = cy - h - SP.xs
  end
  local textH = -cy + pad - SP.xs
  local btnH = 0
  if stack then
    local by = -pad
    for _, b in ipairs(btns) do
      if not b.panoplyChip then b:SetWidth(bw) end
      b:ClearAllPoints(); b:SetPoint("TOPRIGHT", s, "TOPRIGHT", -pad, by); b:Show()
      by = by - b:GetHeight() - SP.xs
    end
    btnH = -by + pad - SP.xs
  elseif #btns > 0 then
    local h = buttonRow(s, btns, pad, cy, iw)
    textH = textH + h + SP.xs
  end
  local h = max(textH, btnH)
  s:SetSize(DW, h)
  p.cardButtons = btns
  return h
end

-------------------------------------------------------------------------------
-- Plan
-------------------------------------------------------------------------------
local function routeEntries(name, route, learned, cardBuy)
  local rows = {}
  if route.done then
    local d = route.done
    rows[#rows + 1] = { text = ("%d step%s done (skill %d to %d)"):format(d.n, d.n == 1 and "" or "s", d.from, d.to), right = PUI.showDone and "hide" or "show",
      done = true, tip = "Steps done", tipBody = "Steps tick themselves as your skill rises. Click to show or hide them.",
      onClick = function() PUI.showDone = not PUI.showDone Panoply.Menu:RefreshCurrent() end }
    if PUI.showDone then for _, r in ipairs(d.rows) do rows[#rows + 1] = r end end
  end
  for _, r in ipairs(route.rows) do rows[#rows + 1] = r end
  if route.later then
    local l = route.later
    rows[#rows + 1] = { text = ("Later: %d to %d, %d step%s%s"):format(l.from, l.to, l.n, l.n == 1 and "" or "s", l.trains and (" (train " .. l.trains .. ")") or ""),
      right = PUI.showLater and "hide" or "show", tip = "Later steps", tipBody = "Click to show or hide the rest of the route.",
      onClick = function() PUI.showLater = not PUI.showLater Panoply.Menu:RefreshCurrent() end }
    if PUI.showLater then for _, r in ipairs(l.rows) do rows[#rows + 1] = r end end
  end
  -- the rows the model gave: their picture, tooltip and click
  local out = {}
  for _, r in ipairs(rows) do
    if r.kind == "craft" and r.guide then
      -- a step of the published plan: the guide's own stretch and count; what the guide says it needs under it; its "or" rows
      local nm = r.name
      out[#out + 1] = { text = r.text, iconItem = r.item, spell = r.spell, quality = r.quality, right = r.right, done = r.done, current = r.current,
        sub = r.needs, lateName = r.item and r.name or nil, guideStep = true,
        rightTone = (r.now or 0) > 0 and not r.done and "good" or nil, tip = nm,
        tipBody = ("Skill %d to %d. %s%s%s"):format(r.from, r.to, PUI.GuideCountWords(r), r.station and (" Needs your " .. r.station .. " (WoW Forever camp).") or "",
          r.open and " Click: open the recipe." or ""),
        onClick = r.open and function() PUI:OpenRecipeNamed(r.open.name, "your route") end or nil }
      for _, a in ipairs(r.alts or {}) do
        local lines = {}
        for _, m in ipairs(a.mats) do lines[#lines + 1] = ("%d %s (have %d)"):format(m.need, m.name, math.min(m.have, m.need)) end
        out[#out + 1] = { text = a.text, iconItem = a.item, spell = a.spell, quality = a.quality, right = a.shownNeeds or "", done = r.done, orRow = true,
          lateName = a.item and a.name or nil, tip = a.name,
          tipBody = PUI.OR_TIP .. (a.needs and (" The guide says it " .. a.needs .. ".") or "") ..
            (#lines > 0 and ("\nMaterials, the guide's totals:\n" .. table.concat(lines, "\n")) or "") .. (a.recipe and "\nClick: open the recipe." or ""),
          onClick = a.recipe and function() PUI:OpenRecipeNamed(a.recipe.name, "your route") end or nil }
      end
      -- the step's recipe, when the guide says to buy it: who sells it and where, and a click that puts it on the shopping list; after the
      -- step's "or" rows (they stay right under the step), and not when the full Next step card above says the same with its own button
      for _, b in ipairs(r.buys or {}) do
        if b.id ~= cardBuy then
          local on = PUI:OnShoppingList(name, b.id, b.name)
          local words = (on and PUI.ON_LIST_TIP or PUI.ADD_TO_LIST_TIP):format(b.name, name)
          out[#out + 1] = { item = b.id, text = b.name, quality = b.quality, sub = b.from, buyRow = true, tip = b.name, tipBody = words,
            action = { label = on and PUI.ON_LIST or PUI.ADD_TO_LIST, tipBody = words, off = on,
              onClick = function() PUI:AddToShoppingList(name, b.id, b.name) Panoply.Menu:RefreshCurrent() end } }
        end
      end
    elseif r.kind == "craft" then
      local nm = r.name
      out[#out + 1] = { text = r.text, iconItem = r.item, spell = r.spell, quality = r.quality, right = r.right, done = r.done, current = r.current,
        sub = r.sub, useStock = r.useStock, lateName = r.item and r.name or nil,
        rightTone = (r.now or 0) > 0 and not r.done and "good" or nil, tip = nm,
        tipBody = ("Skill %d to %d: about %d crafts%s.%s Click: open the recipe."):format(r.from, r.to, r.count, (r.upTo and r.upTo > r.count) and (", up to " .. r.upTo .. " if unlucky") or "",
          r.station and (" Needs your " .. r.station .. " (WoW Forever camp).") or ""),
        onClick = function() PUI:OpenRecipeNamed(r.recipe.name, "your route") end }
      -- Use what you have: the stretch's materials under it, each an item (icon, quality-coloured name, the game's tooltip, a click
      -- opens it), with how many you hold and where
      for _, m in ipairs(r.useStock and r.mats or {}) do
        out[#out + 1] = { item = m.id, text = m.name, quality = m.quality, right = ("%d / %d \194\183 %s"):format(m.have, m.need, m.where), stockMat = true,
          done = r.done, tip = m.name, tipBody = ("This stretch uses %d. You hold %s. Click: open it."):format(m.need, m.where),
          onClick = function() PUI:OpenItem(m.id, "your route") end }
      end
    elseif r.kind == "train" then
      out[#out + 1] = { text = r.text, icon = PUI.IconFor(name), right = r.right, done = r.done, spot = r.spot, tip = "Trainer visit", train = true,
        openProf = learned and name or nil,
        tipBody = ("Train %s %s at skill %d: %s."):format(r.rank, name, r.at, money(r.fee)) }
    elseif r.kind == "note" then
      out[#out + 1] = { text = r.text, icon = PUI.IconFor(name), right = r.right, done = r.done, tip = r.tip, tipBody = r.tipBody, spec = r.spec }
    else out[#out + 1] = r end
  end
  return out
end

local function shopEntries(list)
  local out = {}
  for _, r in ipairs(list.rows) do
    -- "no price yet" and a price over 24 h old are amber
    local tone = r.noPrice and "warn" or (r.old and "warn") or nil
    out[#out + 1] = { item = r.id, text = r.name, quality = r.quality, sub = r.line, right = r.priceText or "", rightTone = tone, tip = r.name, spot = r.spot,
      tipBody = table.concat(r.tip, "\n"),
      onClick = function() PUI:OpenItem(r.id, "the shopping list") end }
  end
  return out
end

function Page:DeskPlan(p, cd, name, v, cw)
  local cy = 0
  local plan = v.plan
  if not plan then return -para(cd, v.note or "No plan for this profession yet.", 4, 0, cw - 8, 12) end
  -- More detail: the WoW Forever line, the only thing it adds (with the page's own setting)
  if PUI:More() then
    local fl = PUI:ForeverLine(name, v, PUI.snap)
    local s = Kit.Surface(cd, 1)
    s:SetPoint("TOPLEFT", cd, "TOPLEFT", 0, cy)
    local h1, fs = para(s, fl and fl.text or "More detail: nothing extra here.", 10, -8, cw - 20, 11, "muted")
    if fl and fl.tip then
      local tf = CreateFrame("Frame", nil, s); tf.panoplyLayoutSkip = true
      tf:SetAllPoints(fs); Skin.Tooltip(tf, "WoW Forever", fl.tip)
      tf:SetScript("OnEnter", function(self) if self.panoplyShowTip then self.panoplyShowTip() end end)
      tf:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
    end
    local btns = {}
    Skin.FitButton(p.byHand, 80, 130)
    if p.byHand.panoplyEditW then p.byHand:SetWidth(p.byHand:GetWidth() + p.byHand.panoplyEditW) end
    p.byHand:SetParent(s)
    btns[#btns + 1] = p.byHand
    -- the trade camp is no longer a pill: its page opens from here
    if C.IsForever() then
      btns[#btns + 1] = smallButton(s, "Trade camp", function() PUI:Select("Trade camp") end, "Trade camp",
        "Favor, reputation, crates and writs of the trade camp.", 60, 160)
      p.campBtn = btns[#btns]
    end
    -- the Legacy marks of 0.9.5's skill bar (WoW Forever, crafting: 150 / 225 / 300): the next one opens the Legacy page there
    p.legacyBtn = nil
    if C.IsForever() and v.kind == "crafting" and v.rank then
      local at
      for _, m in ipairs({ 150, 225, 300 }) do if v.rank < m then at = m break end end
      if at then
        btns[#btns + 1] = smallButton(s, ("Legacy at %d"):format(at), function() PUI:OpenLegacy(name, at) end, ("Legacy: %s %d"):format(name, at),
          "A Legacy challenge counts this skill (marks at 150, 225 and 300). Click to open the Legacy page.", 60, 160)
        p.legacyBtn = btns[#btns]
        p.legacyAt = at
      end
    end
    -- the professions you have not learned (0.9.5's list showed them): look at one's plan, or open the primary slot
    local others = {}
    for _, e in ipairs(PUI:Entries()) do
      if e.kind == "notlearned" then others[#others + 1] = { text = e.label, func = function() PUI:Select(e.id) end }
      elseif e.kind == "slot" then others[#others + 1] = { text = "Open primary slot (by hand)", func = function() PUI:Select("__slot") end } end
    end
    p.othersBtn, p.othersItems = nil, others
    if #others > 0 then
      local ob
      ob = smallButton(s, "Other professions", function() Skin.Menu(ob, others, { width = 220 }) end, "Other professions",
        "Professions you have not learned: pick one to see its plan.", 60, 180)
      btns[#btns + 1] = ob
      p.othersBtn = ob
    end
    local h2 = buttonRow(s, btns, 10, -8 - h1 - SP.s, cw - 20)
    s:SetSize(cw, 8 + h1 + SP.s + h2 + 8)
    p.foreverStrip = s
    cy = cy - s:GetHeight() - SP.m
  elseif p.byHand:GetParent() ~= p then p.byHand:SetParent(p) p.byHand:Hide() end
  -- More detail, under the plan: the campsite's full list (WoW Forever: the full list is in More detail) and, for a
  -- gathering profession, what the gather log counted (0.9.5's Scarce tab: the green or better finds)
  local function moreSections(yy)
    if not PUI:More() then return yy end
    p.campRows, p.rareRows = nil, nil
    if C.IsForever() then
      local rows = PUI:CampRows(name, v.rank, PUI.snap)
      if #rows > 0 then
        p.campTop = -yy   -- where the campsite list starts in the scrolled content (a Blueprint link scrolls here)
        local hh = heading(cd, "Your campsite (WoW Forever)", "shared 1-hour cooldown", 0, yy - SP.m, cw)
        yy = yy - SP.m - hh
        local first = #p.rows + 1
        yy = Page.DrawGroups(p, cd, rows, yy, cw)
        p.campRows = { first = first, last = #p.rows }
      end
    end
    if plan.kind ~= "crafting" then
      local rows = PUI:ScarceRows(name)
      table.remove(rows, 1)   -- (its heading is drawn here)
      local hh = heading(cd, "Rare finds you gathered", "counted by the gather log", 0, yy - SP.m, cw)
      yy = yy - SP.m - hh
      local first = #p.rows + 1
      yy = Page.DrawGroups(p, cd, rows, yy, cw)
      p.rareRows = { first = first, last = #p.rows, rows = rows }
    end
    return yy
  end
  local kind = plan.kind
  -- the first line of a published plan: where it is from (its hover says what that means)
  local function sourceLine(x, y, w, text, tone)
    local h, fs = para(cd, text, x + 2, y, w - 4, 11, tone or "muted")
    local tf = CreateFrame("Frame", nil, cd); tf.panoplyLayoutSkip = true
    tf:SetAllPoints(fs); Skin.Tooltip(tf, plan.source and PUI.PLAN_FROM:format(plan.source) or "Plan", PUI.PLAN_FROM_TIP)
    tf:SetScript("OnEnter", function(self) if self.panoplyShowTip then self.panoplyShowTip() end end)
    tf:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
    p.sourceLine, p.sourceLineFS, p.sourceTip = text, fs, tf
    return h
  end
  -- no published plan (none yet, or not for your side): said in plain words, first (the hover says what is on the other tabs)
  local function noPlanRow()
    return { text = plan.noPlan, icon = PUI.IconFor(name), tip = plan.noPlan, tipBody = PUI.NO_PLAN_LINE, noPlan = true }
  end
  p.sourceLine, p.sourceLineFS, p.sourceTip, p.noPlanRow, p.smeltRows = nil, nil, nil, nil, nil
  if kind ~= "crafting" then
    -- gathering and fishing: where to gather by skill, one row per stretch of the guide with every zone it names on the row
    local hh = heading(cd, "Where to gather, by skill", nil, 0, cy, cw)
    cy = cy - hh
    if plan.noPlan then
      local first = #p.rows + 1
      cy = cy - deskList(p, cd, { noPlanRow() }, 0, cy, cw)
      p.noPlanRow = p.rows[first]
      cy = moreSections(cy)
      return -cy
    end
    if plan.source then cy = cy - sourceLine(0, cy, cw, PUI.PLAN_FROM:format(plan.source)) - SP.s end
    local rows, marked = {}, false
    for _, sg in ipairs(plan.segments or {}) do
      local done = (v.rank or 0) >= sg.to
      local current = not done and not marked
      if current then marked = true end
      local zones, spot = {}, nil
      for i, z in ipairs(sg.zones or (sg.zone and { sg.zone }) or {}) do
        -- (every zone the guide names; Panoply's own worked-out stretches kept their first three)
        if sg.published or i <= 3 then zones[#zones + 1] = (z.name or C.MapName(z.map) or "?") .. (z.dangerous and " (high level!)" or "") end
        if not spot and z.map then spot = z.route and z.route[1] and { map = z.map, x = z.route[1][1], y = z.route[1][2], name = z.name } or { map = z.map, x = 0.5, y = 0.5, name = z.name } end
      end
      local what = (kind == "fishing" and (sg.published or not sg.name)) and "Fishing" or (sg.name or name)
      rows[#rows + 1] = { text = ("%d-%d   %s"):format(sg.from, sg.to, what), icon = PUI.IconFor(name),
        sub = #zones > 0 and table.concat(zones, ", ") or "any water", done = done, current = current, spot = spot, tip = what,
        tipBody = "The arrow points at the first place; the map shows the others.", gatherRow = true, zones = zones }
    end
    cy = cy - deskList(p, cd, rows, 0, cy, cw)
    -- Mining: the guide's other way up, smelting ore you buy
    if plan.smelt and #plan.smelt > 0 then
      local sh = heading(cd, PUI.SMELT_HEAD, nil, 0, cy - SP.m, cw)
      cy = cy - SP.m - sh
      local srows = {}
      for _, sm in ipairs(plan.smelt) do
        srows[#srows + 1] = { text = ("%d-%d   %s"):format(sm.from, sm.to, sm.name), item = sm.makes, right = PUI.SMELT_RIGHT:format(sm.n),
          done = (v.rank or 0) >= sm.to, tip = sm.name, tipBody = PUI.SMELT_TIP, smelt = true,
          onClick = sm.makes and function() PUI:OpenItem(sm.makes, "your plan") end or nil }
      end
      local first = #p.rows + 1
      cy = cy - deskList(p, cd, srows, 0, cy, cw)
      p.smeltRows = { first = first, last = #p.rows }
    end
    cy = moreSections(cy)
    return -cy
  end
  local route = PUI:RouteRows(name, plan, v.rank)
  local shopPlan = PUI:ShopPlan(name, v)
  local list = PUI:ThinShopping(name, shopPlan)
  local two = cw >= D.TWO_COL and not plan.noPlan
  local function drawRoute(x, y, w)
    local yy = y
    local hh = heading(cd, "Your route", "ticks itself as your skill rises", x, yy, w)
    yy = yy - hh
    -- the plan control (from your skill / from skill 1), then where the plan is from and how its cost is priced. (No Include bank:
    -- this page always counts your bank and mail; the account switch still sets the separate profession window and the guide.)
    p.planDD.panoplyFor = name
    p.planDD:Fit(140, 200)
    p.planDD:SetParent(cd)
    p.planDD.tip, p.planDD.tipBody = PUI.PLAN_MENU_TIP, PUI.PLAN_MENU_TIP_BODY
    local bh = buttonRow(cd, { p.planDD }, x, yy, w)
    yy = yy - bh - SP.xs
    if route.priceLine then
      local h = sourceLine(x, yy, w, route.priceLine, route.priceTone)
      p.priceLine, p.priceLineFS, p.priceTone = route.priceLine, p.sourceLineFS, route.priceTone
      yy = yy - h - SP.s
    end
    local cb = (not p.cardShort) and p.deskCard and p.deskCard.buyRecipe
    local entries = routeEntries(name, route, v.rank ~= nil and (v.max or 0) > 0, cb and cb.id)
    local first = #p.rows + 1
    if plan.noPlan then table.insert(entries, 1, noPlanRow()) end
    yy = yy - deskList(p, cd, entries, x, yy, w)
    if plan.noPlan then p.noPlanRow = p.rows[first] end
    return y - yy
  end
  local function drawShop(x, y, w)
    local yy = y
    local scopeR = (v.max or 0) > (v.rank or 0) and (v.max or 0) < (plan.to or 300)
    local hh = heading(cd, "Shopping list", nil, x, yy, w)
    yy = yy - hh
    if scopeR then
      local rk = smallButton(cd, ("This rank (to %d)"):format(v.max), function() PUI.shopScope = "rank" Panoply.Menu:RefreshCurrent() end, "This rank",
        "What you still need to reach this rank's cap.", 60, 200)
      local all = smallButton(cd, ("All to %d"):format(plan.to or 300), function() PUI.shopScope = "all" Panoply.Menu:RefreshCurrent() end, "The whole plan",
        "What you still need for the whole plan.", 60, 200)
      rk:SetSelected(PUI.shopScope == "rank"); all:SetSelected(PUI.shopScope ~= "rank")
      local bh = buttonRow(cd, { rk, all }, x, yy, w)
      yy = yy - bh - SP.s
      p.scopeBtns = { rk, all }
    end
    local rows = shopEntries(list)
    if #rows == 0 then yy = yy - para(cd, "Nothing to buy: you have what this needs.", x + 2, yy, w - 4, 12) - SP.s
    else yy = yy - deskList(p, cd, rows, x, yy, w) - SP.s end
    -- one total, in words: the training still to pay, and what has no price
    local fees = 0
    for _, t in ipairs(shopPlan.training or {}) do if t.at >= (v.rank or 0) then fees = fees + (t.fee or 0) end end
    local words = PUI.ShopFoot(list, fees)
    p.shopTotal = words
    if words then yy = yy - para(cd, words, x + 2, yy, w - 4, 11, "muted") end
    return y - yy
  end
  if plan.noPlan then
    -- no plan: the ranks to train and their trainers are still the route; there is nothing to shop for
    cy = cy - drawRoute(0, cy, cw)
  elseif two then
    local lw = floor((cw - D.GAP) * 0.56)
    local rh = drawRoute(0, cy, lw)
    local sh = drawShop(lw + D.GAP, cy, cw - lw - D.GAP)
    cy = cy - max(rh, sh)
  else
    -- one column: Steps | Shopping list
    local st = smallButton(cd, "Steps", function() PUI.planHalf = "steps" Panoply.Menu:RefreshCurrent() end, "Steps", "Your route.", 50, 160)
    local sh = smallButton(cd, ("Shopping list %d"):format(#list.rows), function() PUI.planHalf = "shop" Panoply.Menu:RefreshCurrent() end, "Shopping list",
      "What to buy.", 60, 200)
    st:SetSelected(PUI.planHalf ~= "shop"); sh:SetSelected(PUI.planHalf == "shop")
    p.halfBtns = { st, sh }
    cy = cy - buttonRow(cd, { st, sh }, 0, cy, cw) - SP.s
    if PUI.planHalf == "shop" then cy = cy - drawShop(0, cy, cw) else cy = cy - drawRoute(0, cy, cw) end
  end
  -- Enchanting: the greens to disenchant for the dust and essences of the plan (0.9.5's Shopping tab)
  p.deRows = nil
  if name == "Enchanting" and not plan.noPlan and (two or PUI.planHalf == "shop") then
    local rows = PUI:DisenchantRows(shopPlan)
    local hh = heading(cd, "Disenchanting: greens to break down", nil, 0, cy - SP.m, cw)
    cy = cy - SP.m - hh
    table.remove(rows, 1)
    local first = #p.rows + 1
    cy = Page.DrawGroups(p, cd, rows, cy, cw)
    p.deRows = { first = first, last = #p.rows, rows = rows }
  end
  cy = moreSections(cy)
  p.route, p.shopList = route, list
  return -cy
end

-------------------------------------------------------------------------------
-- Recipes
-------------------------------------------------------------------------------
-- the opened recipe (or Where to get it), in its own card; returns its height
function Page:DeskOpened(p, cd, name, v, x, y, w, memo)
  local o = PUI.deskOpen
  local s = Kit.Surface(cd, 1)
  s:SetPoint("TOPLEFT", cd, "TOPLEFT", x, y)
  local pad = D.CARD_PAD
  local iw = w - 2 * pad
  local cy = -pad
  local back = PUI:BackWords()
  if back then
    local b = smallButton(s, "< " .. back, function() PUI:Back() end, "Back", "Back to exactly where you were.", 60, iw)
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", s, "TOPLEFT", pad, cy); b:Show()
    p.backBtn = b
    cy = cy - b:GetHeight() - SP.s
  else p.backBtn = nil end
  if o and o.kind == "item" then
    local wv = PUI:DeskWhere(name, o.id, v.plan, memo)
    cy = cy - deskRow(p, s, { item = o.id, text = wv.name, quality = wv.quality, tip = wv.name, tipBody = "Not made by " .. name .. "." }, pad, cy, iw) - SP.s
    local hh = heading(s, "Where to get it", nil, pad, cy, iw)
    cy = cy - hh
    for _, l in ipairs(wv.lines) do cy = cy - para(s, l, pad, cy, iw, 12, nil) - SP.xs end
    s:SetSize(w, -cy + pad)
    p.opened = { kind = "item", model = wv }
    return -cy + pad
  end
  local r = o and o.kind == "recipe" and PUI:FindRecipe(name, o.name)
  if not r then
    local h = para(s, "Pick a recipe on the left, or click any item on the page: it opens here.", pad, cy, iw, 12)
    s:SetSize(w, h + 2 * pad - cy - pad)
    p.opened = nil
    return h + 2 * pad
  end
  local m = PUI:DeskRecipe(name, r, v.plan, v.rank, memo)
  p.opened = { kind = "recipe", model = m }
  local odds = PUI.ODDS[m.odds]
  cy = cy - deskRow(p, s, { item = m.item, spell = m.spell, text = m.name, quality = m.quality, tip = m.name,
    sub = PUI.UseTagLong(r) .. ("Makes %d \194\183 skill point: %s"):format(m.makes, m.oddsWord),
    tipBody = PUI.RecipeTipLines(r, memo) .. "\nThe recipe's item. Shift-click links it in chat." }, pad, cy, iw) - SP.xs
  if not m.learned then cy = cy - para(s, "Not learned yet: " .. (m.source or "source unknown"), pad, cy, iw, 12, "warn") - SP.xs end
  -- can make NOW (what the bags make: what Craft and Make all use), and what the bank and the mail would add, in words
  p.openedNowText = m.nowWords
  local nowText = m.nowWords:gsub("^You can make (%d+) now", function(n) return ("You can make |cff%s%s now|r"):format(m.now > 0 and "6fd08c" or "d9d4c7", n) end)
  cy = cy - para(s, nowText, pad, cy, iw, 12) - SP.s
  local hh = heading(s, "Materials, each", nil, pad, cy, iw)
  cy = cy - hh
  local rows = {}
  for _, mt in ipairs(m.mats) do
    rows[#rows + 1] = { item = mt.id, text = ("%s x %d"):format(mt.name, mt.n), quality = mt.quality,
      right = mt.ok and ("have %d"):format(mt.have) or ("short %d"):format(mt.short), rightTone = mt.ok and "good" or "warn", tip = mt.name,
      tipBody = ("Have %d, need %d each craft.%s"):format(mt.have, mt.n, mt.open and " Click: open its recipe." or " Click: where to get it."),
      onClick = function() PUI:OpenItem(mt.id, m.name) end }
  end
  if #rows == 0 then cy = cy - para(s, "This recipe lists no materials.", pad, cy, iw, 12, "warn") - SP.s
  else cy = cy - deskList(p, s, rows, pad, cy, iw) - SP.s end
  if m.item then
    hh = heading(s, "Worth it?", nil, pad, cy, iw)
    cy = cy - hh
    local wt = m.worth
    cy = cy - para(s, "Make one: " .. (wt.makeWords or "?"), pad, cy, iw, 12) - SP.xs
    cy = cy - para(s, "Buy one: " .. (wt.buyWords or "?"), pad, cy, iw, 12, wt.old and "warn" or nil) - SP.xs
    if wt.verdict then cy = cy - para(s, wt.verdict, pad, cy, iw, 12, wt.tone) - SP.xs end
    if wt.sellWords then cy = cy - para(s, wt.sellWords .. ".", pad, cy, iw, 11, "muted") - SP.xs end
  end
  if m.usedIn then cy = cy - para(s, "Used in your plan: " .. m.usedIn, pad, cy, iw, 11, "muted") - SP.s end
  -- Crafting, while the game's profession is open on this page: Craft makes the number in the box beside it ([-] N [+], 1 to what the
  -- bags make now), Make all as many as the bags allow. One click = one crafting order to the game (it makes them one after another);
  -- nothing crafts by itself. Short of materials: the three rest and the note says what is short. A recipe the game makes one at a
  -- time (enchanting, a cooldown) has no box and no Make all. While the profession is not open here the button opens it (a secure click).
  cy = cy - SP.xs
  local shown = PUI:CraftShown(name)
  local btns = {}
  -- how many can be made now: the game's own live count for the recipe when it is 1 or more (the game holds an order to it, so the
  -- card never states more), else the page's count of the bags (a count the game hides, 0, never rests a button the game would take).
  -- Make all asks for exactly this number, so the card never states a number the click does not ask for.
  local rep = shown and PUI:DeskRepeat(r.name) or nil
  local gameN = rep and tonumber(rep.max) or 0
  local canN = gameN >= 1 and gameN or (m.now or 0)
  local short = shown and canN < 1
  local many = shown and not (rep and rep.canRepeat == false)
  local qtyMax = max(1, canN)
  PUI.deskQtyMax = qtyMax
  local key = name .. "\001" .. r.name
  local newRecipe = PUI.craftQtyFor ~= key
  if newRecipe then PUI.craftQtyFor, PUI.craftQty = key, 1 end
  PUI.craftQty = PUI:DeskQty()
  local craft = smallButton(s, shown and "Craft" or ("Open " .. name),
    shown and function() PUI:DeskCraft(name, r.name, many and Page.DeskQtyCommit(p) or 1) end or nil,
    shown and "Craft" or ("Open " .. name),
    shown and (many and "Makes this recipe the number of times in the box. One click: the game makes them one after another." or "Makes one.")
      or ("Opens your " .. name .. " here (the game's window stays hidden); then Craft makes the number you pick, and Make all as many as your bags allow."), 80, 200)
  craft.panoplyPrimary = true
  craft:SetSelected(true)
  btns[#btns + 1] = craft
  p.craftBtn = craft
  local q = p.deskQty
  if q then q:Hide() end
  if many then
    q = Page.DeskQtyBox(p)
    q:SetParent(s)
    -- a box the player is typing in keeps its text, except for a recipe just picked: that one starts at 1 and the box shows it
    if newRecipe or not (q.input.HasFocus and q.input:HasFocus()) then q.input:SetText(tostring(PUI.craftQty)) end
    btns[#btns + 1] = q
    local all = smallButton(s, "Make all", function() PUI:DeskCraft(name, r.name, canN) end, "Make all",
      ("Makes as many as the materials in your bags allow: %d now. One click: the game makes them one after another."):format(canN), 70, 160)
    btns[#btns + 1] = all
    p.makeAllBtn = all
    q.minus:SetEnabledLook(not short); q.plus:SetEnabledLook(not short)
    if q.input.SetEnabled then pcall(q.input.SetEnabled, q.input, not short) end
    q.input:SetAlpha(short and 0.6 or 1)
    all:SetEnabledLook(not short)
  end
  if short then craft:SetEnabledLook(false) end
  local btnTop = -cy   -- (the buttons' top, from the top of this card: the secure Open below is shown only while it is in view)
  local bh = buttonRow(s, btns, pad, cy, iw)
  local note
  if not shown then
    note = ("One click opens %s here; then pick how many and click Craft, or Make all."):format(name)
  elseif short then
    local names = {}
    for _, mt in ipairs(m.mats) do if not mt.ok then names[#names + 1] = mt.name end end
    local list = #names == 0 and "materials" or #names == 1 and names[1] or #names <= 3 and (table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names])
      or (table.concat(names, ", ", 1, 3) .. (" and %d more"):format(#names - 3))
    note = ("Your bags are short of %s for even one, so Craft and Make%sall rest until they hold enough."):format(list, NBSP)
    note = note:gsub(", so Craft", ",\nso Craft", 1)
  elseif not many then
    note = "The game makes this recipe one at a time:\neach click on Craft makes one."
  else
    note = ("Craft makes the number in the box;\nMake%sall makes all %d your bags allow."):format(NBSP, canN)
  end
  local rowW = -SP.s
  for _, b in ipairs(btns) do rowW = rowW + b:GetWidth() + SP.s end
  local nx = pad + rowW + SP.s
  local nh, nfs
  -- beside the buttons only where the note reads in at most two lines with no word alone on the last (0.9.9.9 small, item 1: at the
  -- thin menu at 1.3x text the narrow room beside the buttons made three lines, the last holding only "here."); else under them
  local tone = short and "warn" or "muted"
  -- draws the note at (x, y) in room w, at the width D.NoteWidth gives; nil when it cannot read in two lines there
  local function drawNote(x, y, w)
    local h, fs = para(s, note, x, y, w, 11, tone)
    local nw = D.NoteWidth(fs, w, note)
    if not nw then fs:Hide() return nil end
    if nw ~= w then fs:SetWidth(nw) h = ceil(TH(fs, nw)) fs:SetHeight(h) end
    return h, fs
  end
  if rowW <= iw and iw - (nx - pad) >= 160 then nh, nfs = drawNote(nx, cy - 3, iw - (nx - pad)) end
  if nfs then
    cy = cy - max(bh, nh + 3)
  else
    cy = cy - bh - SP.xs
    nh, nfs = drawNote(pad, cy, iw)
    if not nfs then nh, nfs = para(s, note, pad, cy, iw, 11, tone) end   -- more than two lines even here: the whole note, wrapped
    cy = cy - nh
  end
  p.craftNote = nfs
  -- the secure click that opens the profession (a spell): laid over the button, made and moved only out of a fight. It hangs on this
  -- card, inside the scrolled content (as the trainer rows' do), so it moves with the button and the scroll area clips it; out of a
  -- fight it is also hidden while the button is scrolled out of view (Page.DeskOverlayInView), so its hit area never lies over other
  -- controls (so it does not hang on the page unclipped)
  p.deskOverlay = nil
  if not shown then
    p.deskOpenR = p.deskOpenR or { tipFrame = craft }
    p.deskOpenR.tipFrame = craft
    PUI:SetOpen(p.deskOpenR, s, name)
    local ob = p.deskOpenR.open
    if ob and not inCombat() then
      if ob:GetParent() ~= s then ob:SetParent(s) end
      ob:ClearAllPoints(); ob:SetAllPoints(craft)
      ob:SetFrameLevel((craft:GetFrameLevel() or 1) + 2)
      if not ob.panoplyDesk then
        ob.panoplyDesk = true
        ob:SetScript("PreClick", function(self) PUI.craftWant, PUI.craftWantAt = self.panoplyProf, (_G.GetTime and GetTime()) or 0 end)
      end
      if ob:IsShown() then p.deskOverlay = { button = ob, top = -y + btnTop, bottom = -y + btnTop + craft:GetHeight() } end
    end
  elseif p.deskOpenR and p.deskOpenR.open and not inCombat() then p.deskOpenR.open:Hide() end
  s:SetSize(w, -cy + pad)
  return -cy + pad
end

-- The secure Open over the opened recipe's button is shown only while that button is wholly inside the visible part of its scroll
-- area (out of a fight; in one nothing secure changes, and the scroll area's clipping is what keeps it in)
function Page.DeskOverlayInView(p)
  local o = p.deskOverlay
  local ra = p.craftInfo
  if not (o and o.button and ra) or inCombat() then return end
  local top = (ra.GetVerticalScroll and ra:GetVerticalScroll()) or 0
  local viewH = (ra.ViewH and ra:ViewH()) or ra:GetHeight() or 0
  local inView = ra:IsShown() and o.top >= top - 0.5 and o.bottom <= top + viewH + 0.5
  if inView then o.button:Show() else o.button:Hide() end
end

-- Craft clicked: the number the box holds, made valid and shown. The box's text is what the player sees, so it is read at the click (a
-- click need not take the focus from the box): 0, nothing or text that is not a number becomes 1; more than can be made, the most.
function Page.DeskQtyCommit(p)
  local q = p.deskQty
  if not (q and q.input and q.show) then return PUI:DeskQty() end
  local n = tonumber(q.input:GetText())
  n = n and floor(n) or 1
  q.show(max(1, n))
  return PUI.craftQty
end
-- The number in the recipe card's box: 1 to what the bags make now (PUI.deskQtyMax, set when the card is drawn)
function PUI:DeskQty()
  return max(1, min(self.deskQtyMax or 1, floor(tonumber(self.craftQty) or 1)))
end
-- Can the game make this recipe several at once? (the open profession's own list; nil when the recipe is not in it)
function PUI:DeskRepeat(recipeName)
  local okR = pcall(self.CraftRows, self)
  if not okR then return nil end
  for _, row in ipairs(self.craftRowsAll or {}) do
    if row.name == recipeName then
      local ok, rep = pcall(C.RecipeRepeat, row, self.craftKind)
      return ok and rep or nil
    end
  end
  return nil
end
-- The recipe card's number box: [-] N [+], made once and moved onto the card each time it is drawn. Typing keeps the number from 1 to
-- what the bags make (more is set back at once; leaving the box or Enter puts a valid number back). Changing it never crafts.
function Page.DeskQtyBox(p)
  if p.deskQty then return p.deskQty end
  local q = CreateFrame("Frame", nil, p)
  q:SetSize(78, 24)
  local function show(n)
    PUI.craftQty = max(1, min(PUI.deskQtyMax or 1, floor(tonumber(n) or 1)))
    q.input:SetText(tostring(PUI.craftQty))
  end
  q.show = show
  q.minus = Skin.Button(q, "-", 20, 22, function() show(PUI:DeskQty() - 1) end, "Fewer", "Make one less.")
  q.minus:SetPoint("LEFT", q, "LEFT", 0, 0)
  local box = CreateFrame("EditBox", nil, q)
  box:SetSize(34, 22)
  if box.SetAutoFocus then box:SetAutoFocus(false) end
  if box.SetNumeric then box:SetNumeric(true) end
  if box.SetMaxLetters then box:SetMaxLetters(3) end
  if box.SetFont then pcall(box.SetFont, box, Skin.BODY, 13, "") end
  if box.SetJustifyH then box:SetJustifyH("CENTER") end
  box:SetText("1")
  Skin.Box(box, "S", { fill = Skin.colors.card, fillA = 1, line = Skin.colors.hairline })
  box:SetPoint("LEFT", q.minus, "RIGHT", 2, 0)
  box:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    local n = tonumber(self:GetText())
    if not n then return end
    n = floor(n)
    if n < 1 then return end
    local top = PUI.deskQtyMax or 1
    if n > top then n = top self:SetText(tostring(n)) end
    PUI.craftQty = n
  end)
  box:SetScript("OnEnterPressed", function(self) if self.ClearFocus then self:ClearFocus() end show(PUI:DeskQty()) end)
  box:SetScript("OnEscapePressed", function(self) if self.ClearFocus then self:ClearFocus() end show(PUI:DeskQty()) end)
  box:SetScript("OnEditFocusLost", function() show(PUI:DeskQty()) end)
  Skin.Tooltip(box, "How many to make", "Type a number, or use - and +. Craft makes this many; Make all makes as many as your bags allow.")
  q.input = box
  q.plus = Skin.Button(q, "+", 20, 22, function() show(PUI:DeskQty() + 1) end, "More", "Make one more.")
  q.plus:SetPoint("LEFT", box, "RIGHT", 2, 0)
  q:Hide()
  p.deskQty = q
  return q
end

-- Craft: the page's crafting rows (the game's own list, live) by name; n crafts (Craft: the box's number) or Make all (n = nil: as many
-- as the bags allow, the game's own count)
function PUI:DeskCraft(name, recipeName, n)
  if not self:CraftShown(name) then return false, "not open" end
  self.craftRowsList = self:CraftRows()
  self.craftSel = recipeName
  if not self:CraftSelected() then
    Panoply:Print(("%s is not in your %s window (not learned yet?)."):format(recipeName, name))
    return false, "not in the window"
  end
  return self:CraftMake(n)
end

-- The profession's own session (the header button: with the game's profession window closed it reads "Open Leatherworking"), at
-- the right end of the tab bar on every tab (under it when there is no room): "Open <profession>" is the page's
-- primary button with a secure spell button laid over it (one player click casts the profession's spell, Smelting for Mining; the page
-- claims the session it opens and keeps the game's window hidden); while the profession is open here it reads "Close <profession>" (a
-- plain click ends the game's session) and "Game window" hands the session to the game's own window. A profession with no window
-- (Herbalism, Skinning, Fishing) shows the button off, saying why. Secure frames are made and moved only out of a fight.
-- Page:DeskOpenPrep sets the words and returns the buttons and their width (nil when the profession is not learned);
-- Page:DeskOpenPlace puts them at x, y and lays the secure button over Open.
function Page:DeskOpenPrep(p, name, v)
  local CC = PUI.CRAFT_COPY
  local PWin = Panoply.ProfWindow
  local learned = v.rank ~= nil and (v.max or 0) > 0
  local ob = p.openWin
  if not learned then return nil, 0 end
  local spell = PWin and PWin:SpellFor(name) or nil
  local craftOn = PUI:CraftShown(name)
  p.panoplyCraftOn = craftOn
  ob.icon:SetTexture(PUI.IconFor(name)); ob.icon:Show()
  if craftOn then
    ob.label:SetText(CC.close:format(name)); ob.tip, ob.tipBody = CC.close:format(name), CC.closeTip
  else
    ob.label:SetText(CC.open:format(name)); ob.tip = CC.open:format(name)
    ob.tipBody = spell and CC.openTip:format(name) or CC.noWindow:format(name)
  end
  ob:SetEnabledLook(spell ~= nil)
  ob:SetSelected(spell ~= nil)
  ob.panoplyNoWindow = spell == nil or nil
  ob.panoplySpell = spell
  Skin.FitButton(ob, 120, 240)
  if ob:GetHeight() < 24 then ob:SetHeight(24) end
  local btns, w = { ob }, ob:GetWidth()
  if craftOn then
    Skin.FitButton(p.craftGame, 80, 160)
    btns[#btns + 1] = p.craftGame
    w = w + SP.s + p.craftGame:GetWidth()
  end
  return btns, w
end
function Page:DeskOpenPlace(p, btns, name, x, y)
  local ob = p.openWin
  local combat = inCombat()
  local CC = PUI.CRAFT_COPY
  local spell, craftOn = ob.panoplySpell, p.panoplyCraftOn
  if not (combat and Kit.Protected and Kit.Protected(ob)) then
    local cx = x
    for _, b in ipairs(btns) do
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", p, "TOPLEFT", cx, y); b:Show()
      cx = cx + b:GetWidth() + SP.s
    end
  end
  -- the secure button over "Open": the player's own click casts the spell; its PreClick says the page asked for this session
  if spell and not craftOn then
    PUI:SetOpen(p.openWinR, p, name)
    ob.tipBody = CC.openTip:format(name)
    local o = p.openWinR.open
    if o and not combat then
      o:ClearAllPoints(); o:SetAllPoints(ob)
      if not o.panoplyPage then
        o.panoplyPage = true
        o:SetScript("PreClick", function(self) PUI.craftWant, PUI.craftWantAt = self.panoplyProf, (_G.GetTime and GetTime()) or 0 end)
        for _, k in ipairs({ "OnMouseDown", "OnMouseUp" }) do
          o:SetScript(k, function() local hk = ob:GetScript(k) if hk then hk(ob) end end)
        end
      end
    end
  elseif p.openWinR.open and not combat then
    p.openWinR.open:Hide()
  end
  if p.openWinR.open and p.openWinR.open.SetFrameLevel and not combat then p.openWinR.open:SetFrameLevel((ob:GetFrameLevel() or 1) + 2) end
end

-- The use-level boxes and "Up to my level": made once and kept, so typing in a box is not lost when the list draws again.
-- Typing waits until it stops (Page.SEARCH_WAIT), Enter or leaving the box applies it at once; the boxes then show the range kept,
-- also when the range did not change (a 0 held to 1) and in the box that has the focus (a from above the to, swapped).
function Page:DeskLevelGroup(p)
  if p.levelGroup then return p.levelGroup end
  local g = CreateFrame("Frame", nil, p)
  g:SetSize(10, 24)
  g.label = Skin.Ink(g, 12, Kit.Color("text.primary")); g.label:SetText("Use level")
  g.to = Skin.Ink(g, 12, Kit.Color("text.muted")); g.to:SetText("to")
  local function box(tipTitle, tipBody)
    local b = Skin.Input(g, 40, 24, "")
    if b.icon then b.icon:Hide() end
    if b.placeholder then b.placeholder:SetText("") b.placeholder:Hide() end
    if b.SetTextInsets then b:SetTextInsets(6, 6, 0, 0) end
    if b.SetJustifyH then b:SetJustifyH("CENTER") end
    if b.SetNumeric then b:SetNumeric(true) end
    if b.SetMaxLetters then b:SetMaxLetters(2) end
    Skin.Tooltip(b, tipTitle, tipBody)
    b:SetScript("OnEnter", function(self) if self.panoplyShowTip then self.panoplyShowTip() end end)
    b:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
    return b
  end
  g.lo = box("Use level: from", "The lowest level that can use what the recipe makes (the item's own \"Requires Level\"). 1 to " .. PUI.LEVEL_MAX ..
    ". Empty both boxes to show every level.")
  g.hi = box("Use level: to", "The highest level that can use what the recipe makes. 1 to " .. PUI.LEVEL_MAX .. ". Empty both boxes to show every level.")
  local function apply()
    g.panoplyTyped = (g.panoplyTyped or 0) + 1
    local before = PUI.recipeLevel and ((PUI.recipeLevel[1] or "") .. "-" .. (PUI.recipeLevel[2] or "")) or ""
    PUI:SetRecipeLevel(g.lo:GetText(), g.hi:GetText())
    local after = PUI.recipeLevel and ((PUI.recipeLevel[1] or "") .. "-" .. (PUI.recipeLevel[2] or "")) or ""
    if before ~= after then Panoply.Menu:RefreshCurrent() end
    -- what the boxes show is always the range the list uses: both boxes, the one being typed in included
    g:Sync(true)
  end
  g.Apply = apply
  for _, b in ipairs({ g.lo, g.hi }) do
    b:SetScript("OnTextChanged", function(self)
      if g.panoplySetting then return end
      g.panoplyTyped = (g.panoplyTyped or 0) + 1
      local n = g.panoplyTyped
      C.After(Page.SEARCH_WAIT, function() if g.panoplyTyped == n then apply() end end)
    end)
    b:SetScript("OnEnterPressed", function(self) apply() self:ClearFocus() end)
    local lost = b:GetScript("OnEditFocusLost")
    b:SetScript("OnEditFocusLost", function(self, ...)
      if lost then lost(self, ...) end
      apply()
    end)
  end
  g.up = Skin.Button(g, "Up to my level", 100, 24, function()
    PUI:UpToMyLevel()
    Panoply.Menu:RefreshCurrent()
    -- a click does not take the typing focus from a box: the box being typed in shows the new range too (and keeps it when it loses
    -- the focus)
    g:Sync(true)
  end, "Up to my level", "Shows the recipes whose item your character can use now: \"to\" becomes your level; \"from\" stays.")
  Skin.FitButton(g.up, 80, 180)
  -- the boxes show the range kept: on a redraw not in the box the player is typing in (what is typed there is applied when the
  -- typing stops); after a range is applied (`force`) in both
  function g:Sync(force)
    local r = PUI.recipeLevel
    local lo, hi = r and r[1] and tostring(r[1]) or "", r and r[2] and tostring(r[2]) or ""
    self.panoplySetting = true
    if (force or not (self.lo.HasFocus and self.lo:HasFocus())) and (self.lo:GetText() or "") ~= lo then self.lo:SetText(lo) end
    if (force or not (self.hi.HasFocus and self.hi:HasFocus())) and (self.hi:GetText() or "") ~= hi then self.hi:SetText(hi) end
    self.panoplySetting = nil
  end
  function g:Layout()
    local x = 0
    local lw = ceil(TW(self.label)) + 2
    self.label:SetWidth(lw); self.label:SetHeight(ceil(TH(self.label, lw)))
    self.label:ClearAllPoints(); self.label:SetPoint("LEFT", self, "LEFT", x, 0)
    x = x + lw + SP.s
    self.lo:ClearAllPoints(); self.lo:SetPoint("TOPLEFT", self, "TOPLEFT", x, 0)
    x = x + self.lo:GetWidth() + SP.xs
    local tw = ceil(TW(self.to)) + 2
    self.to:SetWidth(tw); self.to:SetHeight(ceil(TH(self.to, tw)))
    self.to:ClearAllPoints(); self.to:SetPoint("LEFT", self, "LEFT", x, 0)
    x = x + tw + SP.xs
    self.hi:ClearAllPoints(); self.hi:SetPoint("TOPLEFT", self, "TOPLEFT", x, 0)
    x = x + self.hi:GetWidth() + SP.s
    self.up:ClearAllPoints(); self.up:SetPoint("TOPLEFT", self, "TOPLEFT", x, 0)
    x = x + self.up:GetWidth()
    self:SetSize(x, 24)
  end
  p.levelGroup = g
  g:Hide()
  return g
end

-- A recipe's use level on its row: "use 18" (a column), nothing for no use level, "level not known yet" under the name
function PUI.UseTag(e)
  if e.useState == "level" then return ("use %d"):format(e.useLevel) end
  return nil
end
-- The opened recipe's first words: "Use level 11 \194\183 " / "No use level \194\183 " / "Use level not known yet \194\183 " ("" for an enchant)
function PUI.UseTagLong(r)
  local lv, why = PM().UseLevel(r)
  if lv and lv >= 1 then return ("Use level %d \194\183 "):format(lv) end
  if lv == 0 then return "No use level \194\183 " end
  if why == "no item" then return "" end
  return "Use level not known yet \194\183 "
end
-- Panoply's lines under the game's tooltip of a recipe's item: the use level against your level, the auction price
function PUI.RecipeTipLines(r, memo)
  local lv, why = PM().UseLevel(r)
  local t = { PM().UseWords(lv, select(1, C.XP()), why) }
  if r.makes then
    local b = PM().Buy(r.makes, memo)
    if b.each and b.source == "auction" then t[#t + 1] = ("Auction: about %s each, %s"):format(money(b.each), PM().AgeWords(b.age)) end
  end
  return table.concat(t, "\n")
end
-- An item the game has not sent yet: when it arrives its use level is known, and the list is drawn once more (one drawing for many)
local function levelWait(p, e)
  local id = e.item and C.ItemIDFromLink(e.item)
  if not id or (p.levelWaiting and p.levelWaiting[id]) then return end
  p.levelWaiting = p.levelWaiting or {}
  p.levelWaiting[id] = true
  p.waitRows = p.waitRows or {}
  p.waitRows[id] = p.waitRows[id] or {}
  table.insert(p.waitRows[id], { repaint = function()
    PUI.levelArrived = (PUI.levelArrived or 0) + 1
    if PUI.levelRedraw then return end
    PUI.levelRedraw = true
    C.After(0.3, function()
      PUI.levelRedraw = nil
      local M = Panoply.Menu
      if M and M.current == "professions" and M.frame and M.frame:IsShown() then M:RefreshCurrent() end
    end)
  end })
end

function Page:DeskRecipesTab(p, fixed, area, name, v, X, y, DW, H, memo)
  local list = PUI:DeskRecipes(name, v.rank, memo)
  p.recipeModel = list
  -- every item of the list whose use level the game has not sent yet (shown or hidden by the range) draws the list again on arrival
  p.levelWaiting = {}
  for _, e in ipairs(list.rows) do if e.useState == "unknown" then levelWait(p, e) end end
  for _, e in ipairs(list.level and list.level.hidden or {}) do if e.useState == "unknown" then levelWait(p, e) end end
  -- pinned: search (names and materials), the three filters and the use level, the colour key
  local sw = min(260, DW)
  p.search:SetParent(p)
  p.search:SetSize(max(140, sw), 24)
  p.search:ClearAllPoints(); p.search:SetPoint("TOPLEFT", p, "TOPLEFT", X, y)
  if (p.search:GetText() or "") ~= (PUI.recipeQuery or "") then p.search:SetText(PUI.recipeQuery or "") end
  p.search:Show()
  y = y - 24 - SP.s
  local fb = {}
  for _, f in ipairs({ { "can", "Can make now %d", list.counts.can }, { "skill", "Gives skill %d", list.counts.skill }, { "all", "All %d", list.counts.all } }) do
    local b = smallButton(fixed, f[2]:format(f[3]), function() PUI.recipeShow = f[1] Panoply.Menu:RefreshCurrent() end, f[2]:format(f[3]):gsub(" %d+$", ""),
      ({ can = "Recipes you have the materials for.", skill = "Recipes that can still give a skill point.", all = "Every recipe you know." })[f[1]], 50, 200)
    b:SetSelected(list.show == f[1])
    fb[#fb + 1] = b
  end
  p.recipeFilters = fb
  local lg = self:DeskLevelGroup(p)
  -- (on this drawing's own frame: it goes with it whatever is drawn next)
  lg:SetParent(fixed)
  lg:Sync(); lg:Layout(); lg:Show()
  local rowItems = { fb[1], fb[2], fb[3], lg }
  y = y - buttonRow(fixed, rowItems, X, y, DW) - SP.xs
  p.levelLine = nil
  if list.level then
    local L = list.level
    p.levelLine = ("Showing %d of %d: what you make can be used %s."):format(L.shown, L.of, PUI.LevelRangeWords(L.lo, L.hi))
    y = y - para(fixed, p.levelLine, X, y, DW, 11, "primary") - SP.xs
  end
  local keyText = ("Bar colour = chance of a skill point: |cffff8040always|r \194\183 |cffffff00often|r \194\183 |cff40bf40rarely|r \194\183 |cff808080never|r")
  y = y - para(fixed, keyText, X, y, DW, 11, "muted") - SP.s
  -- the list (scrolls) and the opened recipe beside it (its own scroll area); narrow: the opened recipe replaces the list
  local two = DW >= D.TWO_COL
  local hasOpen = PUI.deskOpen ~= nil
  local lw = two and floor((DW - D.GAP) * 0.48) or DW
  local ah = max(1, H + y - Page.GRIP)
  local me = select(1, C.XP())
  local function recipeRow(e, muted)
    local tag = e.tag
    local right = ("make %d"):format(e.now) .. (tag and ("  " .. tag.text) or "")
    local o = PUI.ODDS[e.odds]
    local use = PUI.UseTag(e)
    return { item = e.item, spell = e.spell, text = e.name, quality = e.quality, bar = o.colour, right = right,
      rightTone = tag and tag.tone or nil, current = PUI.deskOpen and PUI.deskOpen.kind == "recipe" and PUI.deskOpen.name == e.name or nil,
      cols = use and { { use, 64, (e.useLevel or 0) > (me or 0) and "warn" or "muted" } } or nil,
      sub = e.useState == "unknown" and "level not known yet" or (muted and e.useState == "none" and "no use level") or nil,
      tip = e.name, tipBody = PUI.RecipeTipLines(e.recipe, memo) .. ("\nSkill point: %s. You can make %d.%s Click: open it."):format(o.word, e.now,
        (e.profit and e.profit.verdict == "cant") and (" Profit: can't tell yet (" .. (e.profit.why or "") .. ").") or ""),
      onClick = function() PUI:PickRecipe(e.name) end }
  end
  local function listInto(cd, w)
    local rows = {}
    for _, e in ipairs(list.rows) do rows[#rows + 1] = recipeRow(e) end
    p.levelHiddenRow = nil
    local cy = 0
    if #rows == 0 then
      local none = (list.query or "") ~= "" and ("No recipe matches '%s'."):format(PUI.recipeQuery) or "No recipes here."
      if list.level and #list.level.hidden > 0 then none = ("No recipe here makes something used %s."):format(PUI.LevelRangeWords(list.level.lo, list.level.hi)) end
      cy = cy - para(cd, none, 4, cy, w - 8, 12) - SP.s
    else cy = cy - deskList(p, cd, rows, 0, cy, w) - SP.s end
    -- what the level range hides, and why (no use level: kits, leather, bags; or the game has not sent the item yet); "show" lists them
    if list.level and #list.level.hidden > 0 then
      local L = list.level
      local why = {}
      if L.noLevel > 0 then
        local nm = {}
        for i = 1, min(2, #L.noLevelNames) do nm[i] = L.noLevelNames[i] end
        local more = L.noLevel - #nm
        why[#why + 1] = ("%d %s no use level: %s%s"):format(L.noLevel, L.noLevel == 1 and "has" or "have", table.concat(nm, ", "),
          more > 0 and (" and %d more"):format(more) or "")
      end
      if L.unknown > 0 then why[#why + 1] = ("%d level not known yet"):format(L.unknown) end
      local words = ("Hidden by the level range: %d%s"):format(#L.hidden, #why > 0 and (" (" .. table.concat(why, "; ") .. ")") or "")
      p.levelHiddenRow = words
      cy = cy - deskList(p, cd, { { text = words, right = PUI.showLevelHidden and "hide" or "show",
        tip = "Hidden by the level range", tipBody = "Recipes you know whose item is used outside the range, has no use level, or is not known yet. Click to list them.",
        onClick = function() PUI.showLevelHidden = not PUI.showLevelHidden Panoply.Menu:RefreshCurrent() end } }, 0, cy, w) - SP.s
      if PUI.showLevelHidden then
        local hr = {}
        for _, e in ipairs(L.hidden) do hr[#hr + 1] = recipeRow(e, true) end
        cy = cy - deskList(p, cd, hr, 0, cy, w) - SP.s
      end
    end
    if list.level then
      cy = cy - para(cd, 'Use level = the level a character needs to use what the recipe makes (the item\'s own "Requires Level"), not its item level. ' ..
        'An item the game has not sent yet says "level not known yet" until it arrives; an enchant has no use level.', 4, cy, w - 8, 11, "muted") - SP.s
    end
    if #list.notLearned > 0 then
      cy = cy - deskList(p, cd, { { text = ("Not learned yet: %d (where to get each)"):format(#list.notLearned), right = PUI.showUnlearned and "hide" or "show",
        tip = "Not learned yet", tipBody = "Recipes of this profession you do not know yet, with where each one comes from.",
        onClick = function() PUI.showUnlearned = not PUI.showUnlearned Panoply.Menu:RefreshCurrent() end } }, 0, cy, w) - SP.s
      if PUI.showUnlearned then
        local nl = {}
        for _, r in ipairs(list.notLearned) do
          nl[#nl + 1] = { item = r.makes, spell = (not r.makes) and r.id or nil, text = r.name, quality = r.quality, sub = PUI:RecipeSource(name, r),
            right = ("skill %d"):format(math.max(r.learn or 1, 1)), tip = r.name, tipBody = "Click: open it.", onClick = function() PUI:PickRecipe(r.name) end }
        end
        cy = cy - deskList(p, cd, nl, 0, cy, w)
      end
    end
    return -cy
  end
  local areaL = p.tabArea
  areaL:ClearAllPoints(); areaL:SetPoint("TOPLEFT", p, "TOPLEFT", X, y)
  local showList = two or not hasOpen
  if showList then
    areaL:SetSize(lw, ah); areaL:Show()
    local content = CreateFrame("Frame", nil, areaL.content)
    content:SetPoint("TOPLEFT", areaL.content, "TOPLEFT", 0, 0); content.panoplyGapOK = true
    p.content = content
    local h = listInto(content, lw - 14)
    content:SetSize(lw - 14, max(1, h))
    areaL:SetContentHeight(h + SP.s)
  else areaL:Hide() end
  local ra = p.craftInfo
  if two or hasOpen then
    local rx = two and (X + lw + D.GAP) or X
    local rw = two and (DW - lw - D.GAP) or DW
    ra:ClearAllPoints(); ra:SetPoint("TOPLEFT", p, "TOPLEFT", rx, y); ra:SetSize(rw, ah); ra:Show()
    local c2 = CreateFrame("Frame", nil, ra.content)
    c2:SetPoint("TOPLEFT", ra.content, "TOPLEFT", 0, 0); c2.panoplyGapOK = true
    p.craftInfoContent = c2
    local h = self:DeskOpened(p, c2, name, v, 0, 0, rw - 14, memo)
    c2:SetSize(rw - 14, max(1, h))
    ra:SetContentHeight(h + SP.s)
    ra.panoplyOnScroll = function() Page.DeskOverlayInView(p) end
    Page.DeskOverlayInView(p)
  else ra:Hide() end
end

-------------------------------------------------------------------------------
-- Profit
-------------------------------------------------------------------------------
-- the column names of a table, in the kit's small capitals, right-aligned over their columns; returns the height used
local function columnHeads(cd, heads, cw, cy)
  local hx = cw - 4
  local hrow = 0
  for i = #heads, 1, -1 do
    local fs = Skin.Label(cd, 9)
    if fs.SetJustifyH then fs:SetJustifyH("RIGHT") end
    fs:SetText(heads[i][1]); fs:SetWidth(heads[i][2] - SP.s)
    local fh = ceil(TH(fs, heads[i][2] - SP.s)); fs:SetHeight(fh)
    fs:SetPoint("TOPRIGHT", cd, "TOPLEFT", hx, cy)
    hx = hx - heads[i][2]
    hrow = max(hrow, fh)
  end
  local it = Skin.Label(cd, 9); it:SetText("ITEM"); it:SetPoint("TOPLEFT", cd, "TOPLEFT", 6, cy)
  local iw2 = ceil(TW(it)) + 2; it:SetWidth(iw2); it:SetHeight(ceil(TH(it, iw2)))
  return hrow + SP.xs
end

function Page:DeskProfitTab(p, fixed, name, v, X, y, DW, H, memo)
  local area = p.tabArea
  local prof = PD[name]
  local PM = Panoply.ProfMarket
  local gathering = not (prof and prof.recipes) or PUI.Kind(name) ~= "crafting"
  local pr, gp
  if gathering then
    -- a gathering profession: no recipes to choose, so no recipe filters; the prices line is about what was gathered
    gp = PUI:DeskGatherProfit(name)
    p.gatherProfit = gp
    local words = gp.newest and ("Prices: your newest scan %s \194\183 the auction cut already taken off \194\183 sorted by what one sells for"):format(PM.AgeWords(gp.newest))
      or (#gp.cant > 0 and "No usable auction prices for what you gathered: visit the auction house and scan, or open Panoply Hub.")
      or nil
    if words then y = y - para(fixed, words, X, y, DW, 11, gp.newest and "muted" or "warn") - SP.s end
  else
    pr = PUI:DeskProfit(name, PUI.profitLearnable, memo)
    p.profitModel = pr
    local mine = smallButton(fixed, "Recipes I know", function() PUI.profitLearnable = false Panoply.Menu:RefreshCurrent() end, "Recipes I know",
      "Only the recipes you know.", 60, 200)
    local could = smallButton(fixed, "Include ones I could learn", function() PUI.profitLearnable = true Panoply.Menu:RefreshCurrent() end,
      "Include ones I could learn", "Every recipe of this profession, learned or not.", 60, 240)
    mine:SetSelected(not PUI.profitLearnable); could:SetSelected(PUI.profitLearnable and true or false)
    p.profitFilters = { mine, could }
    y = y - buttonRow(fixed, { mine, could }, X, y, DW) - SP.xs
    local pricesWords = pr.newest and ("Prices: your newest scan %s \194\183 the auction cut already taken off \194\183 sorted by profit each"):format(PM.AgeWords(pr.newest))
      or "No auction prices yet: visit the auction house and scan, or open Panoply Hub, to see profit."
    y = y - para(fixed, pricesWords, X, y, DW, 11, pr.newest and "muted" or "warn") - SP.s
  end
  area:ClearAllPoints(); area:SetPoint("TOPLEFT", p, "TOPLEFT", X, y)
  local ah = max(1, H + y - Page.GRIP)
  area:SetSize(DW, ah); area:Show()
  local cd = CreateFrame("Frame", nil, area.content)
  cd:SetPoint("TOPLEFT", area.content, "TOPLEFT", 0, 0); cd.panoplyGapOK = true
  p.content = cd
  local cw = DW - 14
  local cy = 0
  if gathering then
    -- a gathering profession: what you gathered with it sells for (the gather log)
    local mid = cw >= 520
    local hh = heading(cd, "What your gathering sells for", ("%d gathered on this character"):format(gp.logged), 0, cy, cw)
    cy = cy - hh
    if #gp.rows > 0 then
      local heads = { { "SELLS FOR", 84 } }
      if mid then heads[#heads + 1] = { "FLOOR", 96 } heads[#heads + 1] = { "PRICE AGE", 64 } end
      cy = cy - columnHeads(cd, heads, cw, cy)
    end
    local rows = {}
    for _, e in ipairs(gp.rows) do
      local c = {}
      c[#c + 1] = { money(e.sells), 84, e.tag and "warn" or "good" }
      if mid then c[#c + 1] = { e.floor and (money(e.floor) .. " vendor") or "-", 96 } end
      if mid then c[#c + 1] = { e.age and PM.AgeWords(e.age):gsub(" old$", "") or "?", 64, e.old and "warn" or nil } end
      rows[#rows + 1] = { item = e.id, text = e.name, quality = e.quality, sub = ("gathered %d%s"):format(e.n, e.tag and (" \194\183 " .. e.tag) or ""),
        cols = c, tip = e.name, tipBody = ("Sells for %s each after the auction cut.%s You gathered %d."):format(money(e.sells),
          e.floor and (" A vendor pays " .. money(e.floor) .. ".") or "", e.n),
        onClick = function() PUI:OpenItem(e.id, "Profit") end }
    end
    if #rows > 0 then cy = cy - deskList(p, cd, rows, 0, cy, cw) - SP.m
    elseif #gp.cant == 0 then
      cy = cy - para(cd, ("Nothing gathered with %s on this character yet: the gather log counts what you gather from now on, and what it sells for shows here."):format(name), 4, cy, cw - 8, 12) - SP.s
    end
    if #gp.cant > 0 then
      hh = heading(cd, "Can't tell yet", "a price is missing", 0, cy, cw)
      cy = cy - hh
      local cr = {}
      for _, e in ipairs(gp.cant) do
        cr[#cr + 1] = { item = e.id, text = e.name, quality = e.quality, sub = ("gathered %d \194\183 %s"):format(e.n, e.why), tip = e.name,
          tipBody = e.why .. ".", onClick = function() PUI:OpenItem(e.id, "Profit") end }
      end
      cy = cy - deskList(p, cd, cr, 0, cy, cw) - SP.s
    end
    cy = cy - para(cd, "Sells for = recent typical price (the middle of the listings), after the auction cut. Prices over 24 h old are amber; over 7 days they count as missing.",
      4, cy, cw - 8, 11, "muted")
  else
    -- the columns: all at a wide page, fewer at a narrow one (the item and the profit always)
    local wide = cw >= 760
    local mid = cw >= 520
    local function colsOf(e)
      local c = {}
      if mid then c[#c + 1] = { money(e.sells), 78 } end
      if wide then c[#c + 1] = { money(e.mats), 78 } end
      c[#c + 1] = { (e.each >= 0 and "+" or "-") .. money(math.abs(e.each)), 84, e.each >= 0 and (e.tag == "barely beats vendor" and "warn" or "good") or "bad" }
      if wide then c[#c + 1] = { e.floor and (money(e.floor) .. " vendor") or "-", 96 } end
      if mid then c[#c + 1] = { e.age and PM.AgeWords(e.age):gsub(" old$", "") or "?", 64, e.old and "warn" or nil } end
      if wide then c[#c + 1] = { e.listed and tostring(e.listed) or "-", 48 } end
      return c
    end
    local hh = heading(cd, "Best to craft and sell", nil, 0, cy, cw)
    cy = cy - hh
    -- the column names, in the kit's small capitals
    local heads = {}
    if mid then heads[#heads + 1] = { "SELLS FOR", 78 } end
    if wide then heads[#heads + 1] = { "MATERIALS", 78 } end
    heads[#heads + 1] = { "PROFIT EACH", 84 }
    if wide then heads[#heads + 1] = { "FLOOR", 96 } end
    if mid then heads[#heads + 1] = { "PRICE AGE", 64 } end
    if wide then heads[#heads + 1] = { "LISTED", 48 } end
    cy = cy - columnHeads(cd, heads, cw, cy)
    local rows = {}
    for _, e in ipairs(pr.rows) do
      rows[#rows + 1] = { item = e.item, text = e.name, quality = e.quality, sub = e.tag, cols = colsOf(e), tip = e.name,
        tipBody = ("Sells for %s after the cut; materials %s; profit each %s%s.%s Click: open the recipe."):format(money(e.sells), money(e.mats),
          (e.each >= 0 and "+" or "-"), money(math.abs(e.each)), e.floor and (" A vendor pays " .. money(e.floor)) or "",
          e.old and " The auction price is over 24 hours old." or ""),
        onClick = function() PUI:OpenRecipeNamed(e.recipe.name, "Profit") end }
    end
    if #rows == 0 then cy = cy - para(cd, "No recipe has every price yet.", 4, cy, cw - 8, 12) - SP.s
    else cy = cy - deskList(p, cd, rows, 0, cy, cw) - SP.m end
    if #pr.cant > 0 then
      hh = heading(cd, "Can't tell yet", "a price is missing, so no profit is shown", 0, cy, cw)
      cy = cy - hh
      local cr = {}
      for _, e in ipairs(pr.cant) do
        cr[#cr + 1] = { item = e.item, text = e.name, quality = e.quality, sub = e.why, tip = e.name, tipBody = (e.why or "") .. ". Click: open the recipe.",
          onClick = function() PUI:OpenRecipeNamed(e.recipe.name, "Profit") end }
      end
      cy = cy - deskList(p, cd, cr, 0, cy, cw) - SP.s
    end
    cy = cy - para(cd, "Sells for = recent typical price (the middle of the listings), after the auction cut. Floor = what a vendor pays. Prices over 24 h old are amber; over 7 days they count as missing. The deposit isn't counted: you get it back when the item sells.",
      4, cy, cw - 8, 11, "muted")
  end
  cd:SetSize(cw, max(1, -cy))
  area:SetContentHeight(-cy + SP.s)
end

-------------------------------------------------------------------------------
-- The page
-------------------------------------------------------------------------------
function Page:DrawDesk(p, entries, views, v, W, H, band)
  local sel = PUI.selected
  local fixed = p.fixed
  -- the 0.9.9.8.1 pieces this page does not use (kept for the trade camp and Mage Research views)
  p.listArea:Hide()
  for _, f in ipairs({ p.craftDD, p.craftGame, p.craftArea, p.craftInfo, p.craftMake, p.craftMakeAll, p.craftQty, p.search, p.filterDD, p.tabArea,
    p.planDD, p.bankBtn, p.byHand }) do f:Hide() end
  if p.deskQty then p.deskQty:Hide() p.deskQty:SetParent(p) end
  if p.levelGroup then p.levelGroup:Hide() end
  p.planDD:SetParent(p); p.bankBtn:SetParent(p); p.byHand:SetParent(p)
  if not inCombat() then
    p.openWin:Hide()
    if p.openWinR.open then p.openWinR.open:Hide() end
    if p.deskOpenR and p.deskOpenR.open then p.deskOpenR.open:Hide() end
  end
  p.kitTabs:HideAll(); if p.kitTabs.dd then p.kitTabs.dd:Hide() end
  p.nextCard, p.deskCard, p.cardItem, p.cardButtons, p.backBtn, p.craftBtn, p.makeAllBtn, p.opened = nil, nil, nil, nil, nil, nil, nil, nil
  p.recipeModel, p.profitModel, p.gatherProfit, p.route, p.shopList, p.foreverStrip, p.halfBtns, p.scopeBtns = nil, nil, nil, nil, nil, nil, nil
  p.starter, p.profitFilters, p.campTop, p.cardMats, p.cardNeed, p.cardPre, p.cardAfter = nil, nil, nil, nil, nil, nil, nil
  p.legacyBtn, p.legacyAt, p.othersBtn, p.othersItems, p.campRows, p.rareRows, p.deRows = nil, nil, nil, nil, nil, nil, nil
  p.priceLine, p.priceLineFS, p.priceTone, p.tabsNeed = nil, nil, nil, nil
  p.shopTotal, p.sourceLine, p.sourceLineFS, p.sourceTip, p.noPlanRow, p.smeltRows = nil, nil, nil, nil, nil, nil
  local y = -self:DeskHeader(p, fixed, entries, views, W) - SP.m
  local kind
  for _, e in ipairs(entries) do if e.id == sel then kind = e.kind end end
  -- the trade camp, Mage Research and the starter guide keep their own drawing (UI/ProfPage.lua) under the header row; a profession
  -- not learned (picked under More detail) shows like one you know: its plan from skill 1
  if kind ~= "prof" and kind ~= "notlearned" then return self:DrawDetail(p, fixed, v, 0, y, W, H) end
  local name = sel
  local page = PUI:TabFor(name)
  v.page = page
  local memo = {}
  -- the Next step card: full on Plan (or when opened from the one line), one line on Recipes and Profit
  local card = PUI:DeskCard(name, v)
  local compact = page ~= "Plan" and not PUI.cardOpen
  local ch = self:DeskCard(p, fixed, card, name, v, 0, y, W, compact)
  -- a short window (1024x668 at 1.3x text): when the full card would leave the Plan too little room, it is the one line there too
  if not compact and not PUI.cardOpen and H + (y - ch) - 34 - Page.GRIP < D.PLAN_ROOM then
    p.nextCard:Hide()
    for _, b in ipairs(p.cardButtons or {}) do b:Hide() end
    ch = self:DeskCard(p, fixed, card, name, v, 0, y, W, true)
    p.cardShort = true
  else p.cardShort = nil end
  y = y - ch - SP.m
  -- the tabs: Plan (to the goal), Recipes (how many you know), Profit
  local tabs = p.kitTabs
  for _, k in ipairs(PUI.PAGES) do tabs:SetShown(k, true) end
  local known = 0
  for _, r in ipairs(PD[name] and PD[name].recipes or {}) do if PR():KnowsRecipe(name, r) then known = known + 1 end end
  -- (no plan: no "to N" on the Plan tab)
  tabs:SetLabel("Plan", (v.plan and not v.plan.noPlan) and ("Plan  to %d"):format(v.plan.to or 300) or "Plan")
  tabs:SetLabel("Recipes", ("Recipes  %d"):format(known))
  local tw = W
  local tabsNeed = self:DeskTabsNeed(tabs)
  -- the tabs at the narrowest window: when their words with the counts would not fit whole, the tabs say their names alone (never a
  -- cut word; the counts are in the tabs' hovers and on the page)
  if tabsNeed > W then
    tabs:SetLabel("Plan", "Plan")
    tabs:SetLabel("Recipes", "Recipes")
    tabsNeed = self:DeskTabsNeed(tabs)
  end
  p.tabsNeed = tabsNeed
  local moreRow = nil
  if p.moreOnTabs then
    if W - p.moreBtn:GetWidth() - SP.m >= tabsNeed then
      tw = W - p.moreBtn:GetWidth() - SP.m
      p.moreBtn:ClearAllPoints(); p.moreBtn:SetPoint("TOPLEFT", fixed, "TOPLEFT", W - p.moreBtn:GetWidth(), y); p.moreBtn:Show()
    else moreRow = true end   -- no room beside the tabs for More detail without cutting a tab: it goes on a row of its own under the bar
  end
  -- Open / Close <profession> (and Game window): at the right end of the tab bar, or on its own row under it
  local obtns, ow = self:DeskOpenPrep(p, name, v)
  local openRow = nil
  -- the buttons go at the tab bar's right end only when the tabs keep their whole words there (request 16: a fixed 280 cut "Plan to 225"
  -- and "Recipes 46" at the narrowest window); else on a row of their own under the bar
  if obtns and tw - ow - SP.m >= tabsNeed then
    tw = tw - ow - SP.m
    self:DeskOpenPlace(p, obtns, name, tw + SP.m, y)
  elseif obtns then openRow = true end
  local th = tabs:Layout(0, y, tw, nil)
  y = y - max(th, (p.moreOnTabs and not moreRow) and p.moreBtn:GetHeight() or 0, obtns and not openRow and p.openWin:GetHeight() or 0) - SP.s
  if openRow then
    self:DeskOpenPlace(p, obtns, name, 0, y)
    y = y - p.openWin:GetHeight() - SP.s
  end
  if moreRow then
    -- after the last profession pill when that row has room (no row more), else on a row of its own
    local lastp = p.pills and p.pills[#p.pills]
    local _, _, _, px, py
    if lastp and lastp.GetPoint then _, _, _, px, py = lastp:GetPoint() end
    local mw = p.moreBtn:GetWidth()
    p.moreBtn:ClearAllPoints()
    if px and py and px + lastp:GetWidth() + SP.s + mw <= W then
      p.moreBtn:SetPoint("TOPLEFT", fixed, "TOPLEFT", px + lastp:GetWidth() + SP.s, py)
    else
      p.moreBtn:SetPoint("TOPLEFT", fixed, "TOPLEFT", 0, y)
      y = y - p.moreBtn:GetHeight() - SP.s
    end
    p.moreBtn:Show()
  end
  p.panoplyOpenRow = openRow and "under" or (obtns and "tabs") or nil
  local focusCamp = PUI.campFocus == name   -- used once, by the first drawing of that profession (PUI:Show)
  if focusCamp then PUI.campFocus = nil end
  if page == "Recipes" then return self:DeskRecipesTab(p, fixed, p.tabArea, name, v, 0, y, W, H, memo) end
  if page == "Profit" then return self:DeskProfitTab(p, fixed, name, v, 0, y, W, H, memo) end
  local area = p.tabArea
  area:ClearAllPoints(); area:SetPoint("TOPLEFT", p, "TOPLEFT", 0, y)
  area:SetSize(W, max(1, H + y - Page.GRIP)); area:Show()
  local cd = CreateFrame("Frame", nil, area.content)
  cd:SetPoint("TOPLEFT", area.content, "TOPLEFT", 0, 0); cd.panoplyGapOK = true
  p.content = cd
  local h = self:DeskPlan(p, cd, name, v, W - 14)
  cd:SetSize(W - 14, max(1, h))
  area:SetContentHeight(h + SP.s)
  if Page.pendingTop then Page.pendingTop = nil if area.SetVerticalScroll then area:SetVerticalScroll(0) end area:UpdateBar() end
  -- a link to this profession's campsite (a dungeon's Blueprint, a camp alert): the Plan scrolled to the campsite list, once
  if focusCamp then
    if p.campTop and area.SetVerticalScroll then
      area:SetVerticalScroll(max(0, min(area:MaxScroll(), p.campTop)))
      area:UpdateBar()
    end
  end
end

-- the width the tab bar needs to show every tab's whole words (the same measure Skin.TabRow takes: the words, a margin each side, at
-- least the bar's minimum, a gap between)
function Page:DeskTabsNeed(tabs)
  local total, n = 0, 0
  for _, b in ipairs(tabs.buttons) do
    if not b.panoplyHidden then
      b.label:SetText(b.panoplyFullLabel or b.label:GetText())
      total = total + math.max(tabs.opts.minW or Kit.TAB.minW, ceil(TW(b.label) + 2 * SP.m))
      n = n + 1
    end
  end
  return total + math.max(0, n - 1) * Kit.TAB.gap
end

-- What the player chose on the redesigned page (UI/ProfPage.lua: a change of it draws at once, also while a craft's events settle)
function PUI:DeskUserKey()
  local o = self.deskOpen
  return table.concat({ "desk", tostring(self:More()), self.shopScope or "", self.planHalf or "", tostring(self.showDone),
    tostring(self.showLater), tostring(self.cardOpen), self.recipeShow or "", tostring(self.showUnlearned), tostring(self.profitLearnable),
    o and (o.kind .. ":" .. tostring(o.name or o.id)) or "", self:BackWords() or "", tostring(#self.backStack), tostring(self.page),
    tostring(self.recipeQuery or ""), self.recipeLevel and ((self.recipeLevel[1] or "") .. "-" .. (self.recipeLevel[2] or "")) or "",
    tostring(self.showLevelHidden), tostring(self.levelArrived or 0) }, "~")
end
-- What the drawing depends on beyond the 0.9.9.8.1 signature (UI/ProfPage.lua adds this to its own)
function PUI:DeskSignature()
  return table.concat({ self:DeskUserKey(), tostring(Panoply.ProfCamp and Panoply.ProfCamp:Logged(self.selected or "") or 0), self:StockDigest(),
    self:ShoppingListDigest(self.selected) }, "~")
end
-- what this character holds of the selected profession's materials (the counts on every row follow it: the plan's shopping list and
-- every recipe's materials and item), and the plan it is for
function PUI:StockDigest()
  local v = self.view
  local plan = v and v.plan
  if not plan then return "" end
  local t = { tostring(plan) }
  local seen, ids = {}, {}
  for id in pairs(plan.shopping or {}) do if not seen[id] then seen[id] = true ids[#ids + 1] = id end end
  local prof = PD[self.selected or ""]
  for _, r in ipairs(prof and prof.recipes or {}) do
    for id in pairs(r.reagents or {}) do if not seen[id] then seen[id] = true ids[#ids + 1] = id end end
  end
  table.sort(ids)
  -- (one bank reader for the whole loop; the bags apart too: "make N now" is the bags' count, "have" the bags', bank's and mail's)
  local PRm = Panoply.Professions
  local bankOf = PRm:BankReader()
  for _, id in ipairs(ids) do t[#t + 1] = PRm:StockAll(id, bankOf) .. "/" .. PRm:HaveInBags(id) end
  return table.concat(t, ",")
end
