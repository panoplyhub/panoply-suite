-- Auctions: the shared pieces of the auction screens (once the "Auction window", a second window with Shopping, Cancelling and
-- History tabs). That
-- second window is gone. Shopping, Cancelling (now "My auctions" on the Sell tab) and History are views of the ONE docked window
-- (Host.lua). This file keeps the list, row, cell, money cell and box helpers every view uses, and Panel:AddTab / Say / Refresh /
-- Select / Show, which now hand everything to Host (so callers that still name the Panel, such as Engine/Plans.lua, keep working).
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local P = Panoply.Prices
local Auc = Panoply.Auctions
local Panel = { tabs = {}, order = {}, queue = {} }
Auc.Panel = Panel
Panel.STATUS_H = 22          -- the message line at the bottom of a view registered here

-- A view of the docked window (Host.lua): build(body, W, H) gets the room above the view's message line; refresh(body).
-- Host.lua loads after Shopping.lua, so views registered before it wait in Panel.queue (Host takes them when it loads).
function Panel:AddTab(key, label, tip, build, refresh)
  local t = { key = key, label = label, tip = tip, build = build, refresh = refresh }
  self.tabs[key] = t
  self.order[#self.order + 1] = key
  if Auc.Host and Auc.Host.AddLegacy then Auc.Host:AddLegacy(t) else self.queue[#self.queue + 1] = t end
end

-- A message on the message line of the view on screen (status of the last click, server busy ...).
function Panel:Say(text, bad) if Auc.Host then Auc.Host:Say(text, bad) end end
-- the text on a view's message line (Cancelling keeps its Repost line there)
function Panel:StatusText(key)
  local p = Auc.Host and Auc.Host.panels[key]
  return p and p.status and p.status:GetText() or nil
end

-- A scrolling list with a pool of rows. makeRow(parent) builds one row once; fill(row, item, i) shows an item.
function Panel.List(parent, w, h, rowH, makeRow)
  local L = { rows = {}, rowH = rowH, w = w, maxH = h }
  local sf = Skin.ScrollArea(parent)
  -- A list shows whole rows only. Its height is cut down to a whole
  -- number of rows, so the last row is never half drawn at the list's edge; the rest scroll. The layout checker holds every list
  -- marked panoplyWholeRows to that (tests/uirender.lua: "cut by its list").
  h = math.max(rowH, math.floor(h / rowH) * rowH)
  sf:SetSize(w, h)
  sf.panoplyWholeRows = rowH
  L.sf = sf
  L.h = h
  function L:Set(items, fill)
    for i, it in ipairs(items) do
      local r = self.rows[i]
      if not r then r = makeRow(sf.content) self.rows[i] = r end
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", sf.content, "TOPLEFT", 0, -(i - 1) * self.rowH)
      r:SetSize(w - 12, self.rowH)
      r.item = it
      fill(r, it, i)
      r:Show()
    end
    for i = #items + 1, #self.rows do self.rows[i]:Hide() end
    -- The kit's group of rows (0.9.9.8.1, UI/KitParts.lua): the rows sit on one card, a thin line between them. The card is a
    -- texture of the list's own content, under the rows; each row carries the line that parts it from the next.
    local Kit = Panoply.Kit
    if Kit and Kit.ListBack then
      if #items > 0 then
        if not self.back then self.back = Kit.ListBack(sf.content, 0, 0, 10, 10) end
        self.back:ClearAllPoints(); self.back:SetPoint("TOPLEFT", sf.content, "TOPLEFT", 0, 0)
        self.back:SetSize(math.max(1, w - 12), #items * self.rowH)
        self.back:Show()
      elseif self.back then self.back:Hide() end
      for i, r in ipairs(self.rows) do
        if not r.panoplyLine then
          r.panoplyLine = r:CreateTexture(nil, "BORDER")
          Skin.Solid(r.panoplyLine, Skin.colors.hairline, 1)
          r.panoplyLine:SetHeight(1)
          r.panoplyLine.panoplyLayoutSkip, r.panoplyLine.panoplyKit = true, "ListLine"
          r.panoplyLine:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", Kit.LIST.pad, 0)
          r.panoplyLine:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -Kit.LIST.pad, 0)
        end
        if i < #items then r.panoplyLine:Show() else r.panoplyLine:Hide() end
      end
    end
    sf:SetContentHeight(#items * self.rowH)
    self.count = #items
  end
  -- Taller (or back to normal) rows, in the same room: still whole rows only (Shopping: a long name on two lines)
  function L:SetRowHeight(hh)
    if hh == self.rowH then return end
    self.rowH = hh
    sf:SetHeight(math.max(hh, math.floor(self.maxH / hh) * hh))
    sf.panoplyWholeRows = hh
  end
  return L
end
-- one text cell in a row: fixed width, one line, cut with "..." when longer
function Panel.Cell(row, x, w, justify, size)
  local fs = Skin.Text(row, size or 12)
  fs:SetPoint("LEFT", row, "LEFT", x, 0)
  fs:SetWidth(w)
  if fs.SetJustifyH then fs:SetJustifyH(justify or "LEFT") end
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  fs.cellW = w
  return fs
end
-- Cut with "..." to 96% of the cell, so a font drawn a little wider than measured (whole-pixel sizes, another
-- renderer) still ends inside the cell (tests/uirender.lua R.FONT_SLACK)
Panel.PUT_FIT = 0.96
function Panel.Put(fs, text) Skin.Ellipsize(fs, text or "", fs.cellW and math.floor(fs.cellW * Panel.PUT_FIT) or nil) end
-- A cell with a gold amount in it. The amount is never cut with "...": the text is written whole; when it is wider
-- than the cell it is drawn a little smaller, step by step down to MONEY_MIN of the cell's own size, until the whole amount fits.
-- Never squeezed by taking the spaces out ("2599g99s99c"); the amount always reads like
-- every other one ("2,599g 99s 99c", Prices.lua P.MoneyText). The cell's own size comes back for a text that fits.
Panel.MONEY_MIN = 0.6
-- the share of the cell the amount must fit in: a few per cent of air, so a font that draws a little wider than it was measured
-- (another renderer; a game font at another size) still never reaches the cell's edge, where the game cuts with "..."
Panel.MONEY_FIT = 0.92
function Panel.PutMoney(fs, text)
  text = tostring(text or "")
  local path, size, flags
  if fs.GetFont then path, size, flags = fs:GetFont() end
  -- the cell's own size: what it had before this function first made it smaller (or a size the skin set since)
  if size and (not fs.moneySize or size ~= fs.moneyShrunk) then fs.moneyBase = { path, size, flags } end
  local base = fs.moneyBase
  if base and fs.SetFont and size ~= base[2] then fs:SetFont(base[1], base[2], base[3]) end
  fs.moneyShrunk, fs.moneySize = nil, base and base[2]
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  fs.panoplyFullText, fs.panoplyCut = text, nil
  fs:SetText(text)
  local w = fs.cellW and fs.cellW * Panel.MONEY_FIT
  if not w or w <= 0 or Skin.TextWidth(fs) <= w or not (base and base[2] and fs.SetFont) then return end
  local s = base[2]
  while s - 0.5 >= base[2] * Panel.MONEY_MIN do
    s = s - 0.5
    fs:SetFont(base[1], s, base[3])
    fs.moneyShrunk = s
    if Skin.TextWidth(fs) <= w then return end
  end
end
-- a row that highlights under the mouse
function Panel.Row(parent)
  local r = CreateFrame("Button", nil, parent)
  r.hl = r:CreateTexture(nil, "BACKGROUND"); r.hl:SetAllPoints(r)
  Skin.Round(r.hl, Skin.RADIUS.row, Skin.TEX.RFill)
  r.hl:SetVertexColor(Skin.colors.accent[1], Skin.colors.accent[2], Skin.colors.accent[3], Skin.ALPHA.rowHighlight); r.hl:Hide()
  r:SetScript("OnEnter", function(self) self.hl:Show() end)
  r:SetScript("OnLeave", function(self) if not self.selected then self.hl:Hide() end end)
  function r:SetSelected(on) self.selected = on if on then self.hl:Show() else self.hl:Hide() end end
  return r
end
-- An input box whose placeholder hides while there is text (also after SetText from code). onChange(box, byUser).
function Panel.Box(parent, w, h, placeholder, onChange)
  local box = Skin.Input(parent, w, h, placeholder)
  box:SetScript("OnTextChanged", function(self, user)
    if self.placeholder then if (self:GetText() or "") == "" then self.placeholder:Show() else self.placeholder:Hide() end end
    if onChange then onChange(self, user) end
  end)
  return box
end
-- A box for a price, a quantity or a name that
-- is not a search. Skin.Input draws the search magnifier, so a price box looked like a search box; this one hides it and starts
-- its text and placeholder at the box's edge (as Profiles.lua's name box does). Search boxes keep Panel.Box and the magnifier.
function Panel.PlainBox(parent, w, h, placeholder, onChange)
  local box = Panel.Box(parent, w, h, placeholder, onChange)
  if box.icon then box.icon:Hide() end
  if box.SetTextInsets then box:SetTextInsets(8, 6, 0, 0) end
  if box.placeholder then box.placeholder:ClearAllPoints(); box.placeholder:SetPoint("LEFT", box, "LEFT", 8, 0) end
  box.panoplyPlain = true          -- (Skin.Input's focus scripts only change the hidden icon's alpha: it stays hidden)
  return box
end
function Panel.SetBox(box, text)
  box:SetText(text or "")
  if box.placeholder then if (text or "") == "" then box.placeholder:Show() else box.placeholder:Hide() end end
end
function Panel.Note(parent, w, size)
  local fs = Skin.Text(parent, size or 11, Skin.colors.inkSoft)
  fs:SetWidth(w)
  if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
  return fs
end


-- the docked window (Host.lua) does what the old window did
function Panel:Refresh() if Auc.Host then Auc.Host:Refresh() end end
function Panel:Select(key) if Auc.Host then Auc.Host:Select(key) end end
function Panel:Show() if Auc.Host then Auc.Host:Open(self.current) end end
function Panel:Hide() if Auc.Host then Auc.Host:Close() end end
function Panel:Toggle() if Auc.Host then Auc.Host:Toggle() end end
