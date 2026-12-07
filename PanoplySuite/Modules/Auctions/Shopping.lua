-- Auctions: Shopping tab. Shopping lists of item names and searches in the auction house.
-- One click = one search (Blizzard policy; see Trade.lua). "Search next" walks the list one term per
-- click instead of firing every search at once. Lists are saved account wide (Panoply.db.auctionLists;
-- at most 20 lists of 100 terms), plus the last 10 searches. Share a list as text (Export / Import).
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local P = Panoply.Prices
local Auc = Panoply.Auctions
local T = Auc.Trade
local Panel = Auc.Panel
-- the buy list engine (BuyList.lua) loads after this file: its parts are looked up when used
local BL = setmetatable({}, { __index = function(_, k) return Auc.BuyList[k] end })
local S = { best = {} }       -- (best: the last search of each name this session; kept for the callers that read it)
S.BTN_GAP = 8                 -- the least room between two buttons (tests/uirender.lua "buttons touch")
Auc.Shopping = S
S.LEFT_W, S.RIGHT_W = 232, 366
S.WHY = {
  busy = "A search is still on its way.", ["server busy"] = "The auction house says wait a moment, then click again.",
  ["a scan is running"] = "Stop the scan first (the X next to the progress bar).", refused = "That click was not allowed to send a request.",
  empty = "Type an item name first.", ["no auction house API"] = "This client has no auction house to search.",
}
local function say(text, bad) Panel:Say(T.StripCodes(text), bad) end     -- (plain text: a name carrying a "|" code is never drawn as one)
local function money(c) return T.MoneyText(c) end

-- the list being shown: a saved list, or the recent searches (index 0)
function S.Lists() local L = T.Lists() if #L == 0 then T.NewList("Default") end return L end
function S.Current()
  local L = S.Lists()
  if S.index == 0 then return { name = "Recent searches", terms = T.Recent(), recent = true } end
  S.index = math.min(math.max(S.index or 1, 1), #L)
  return L[S.index]
end

-- One search for `term`, from the player's click.
function S.Search(term)
  local ok, why = T.Click(function() return T:Search(term, true, "shop") end)
  if ok then S.selected = tostring(term):lower() end           -- (the row lit is the one searched; a refused click lights nothing)
  if ok then say(("Asking the auction house for %s..."):format(term)) else say(S.WHY[why] or tostring(why), true) end
  Panel:Refresh()
  return ok
end
-- The next term after the one searched last (one search per click).
function S.SearchNext()
  local cur = S.Current()
  if #cur.terms == 0 then say("Add an item name to this list first.", true) return false end
  -- the items still to buy, in the order the list shows them (done ones and ones waiting in the mail are not searched for); the
  -- recent searches, and a list with nothing left to buy, walk every name
  local walk = {}
  if not cur.recent then
    for _, row in ipairs(BL.Rows(cur)) do if row.state == "need" then walk[#walk + 1] = row.term end end
  end
  if #walk == 0 then walk = cur.terms end
  local i = ((S.cursor or 0) % #walk) + 1
  S.cursor = i
  return S.Search(walk[i])
end

-- The materials of the recipe picked in the profession window, as a shopping list "Recipe: <name>" (made
-- again each time). No request: the names are searched one click at a time like any other list.
function S.FromRecipe()
  local PW = Panoply.ProfWindow
  local row = PW and PW.SelectedRow and PW:SelectedRow()
  if not row or #(row.reagents or {}) == 0 then say("Pick a recipe in the profession window first.", true) return false end
  local l = T.NewList(("Recipe: %s"):format(row.name))
  if not l then say("No more lists (the limit is " .. T.MAX_LISTS .. ").", true) return false end
  -- A list of that name that already has rows is kept as it is (what was bought, the done marks, the counts the player changed, the
  -- items the player added): only the materials it lacks are added.
  local existed = #l.terms > 0
  if not existed then l.terms, l.items = {}, {} end
  local added, had, full = 0, 0, 0
  for _, rg in ipairs(row.reagents) do
    local ii = rg.itemID and C.ItemInfo(rg.itemID)
    local n = rg.name or (ii and ii.name)
    -- each material with how many one craft needs and its item (the buy list's counts)
    if n then
      local ok, e = BL.Add(l, n, rg.need or 1)
      if ok then
        added = added + 1
        if rg.itemID then e.id = rg.itemID end
      elseif e == "list full" then full = full + 1
      else had = had + 1 end
    end
  end
  for i, x in ipairs(S.Lists()) do if x == l then S.index = i end end
  S.cursor = 0
  if not existed then
    say(("The materials of %s are in the list \"%s\". Click a name to search for it."):format(row.name, l.name))
  elseif added > 0 then
    say(("Added %d missing %s of %s to \"%s\". The rows already there were left as they are."):format(added, added == 1 and "material" or "materials", row.name, l.name))
  elseif full > 0 then
    say(("\"%s\" is full (%d items): %d %s could not be added."):format(l.name, T.MAX_TERMS, full, full == 1 and "material" or "materials"), true)
  else
    say(("All the materials of %s are in \"%s\" already. Nothing was changed."):format(row.name, l.name))
  end
  Panel:Refresh()
  return true
end

-- 0.9.9.9: THE BUY LIST. The Shopping lists view is the buy list (BuyList.lua is its engine): each row is an item with its icon, its
-- quality-coloured name, how many you want, how many you have, the lowest price Panoply Suite last saw with its age, and "bought, collect
-- from your mail". One click on a row is ONE search (S.Search); nothing is bought from here (buying is the Buy tab's two clicks).
S.ROW_H = 38                  -- a row of the list: two lines (name, then have / price)
S.TALL_H = 62                 -- a list holding a name too long for one line (a recipe's): rows with the name on two lines
S.LEFT_W = 410
local function key(t) return tostring(t or ""):lower() end
local function colorOf(c, a) c = c or Skin.colors.text return c[1], c[2], c[3], a or 1 end
local function setColor(fs, c) fs:SetTextColor(colorOf(c)) end
-- a colour partway to the card's (a done row greyed)
local function toward(c, part)
  local b = Skin.colors.card
  return { c[1] + (b[1] - c[1]) * part, c[2] + (b[2] - c[2]) * part, c[3] + (b[3] - c[3]) * part }
end

-- The rows the list shows: the buy list's rows; the recent searches are plain search words (no count, no price)
function S.Rows(cur)
  if not cur.recent then return BL.Rows(cur) end
  local out = {}
  for _, term in ipairs(cur.terms) do out[#out + 1] = { term = term, name = T.CleanTerm(term), recent = true } end
  return out
end

-- Add what is in the name box (typed, or an item Shift-clicked into it) with the count box's number (1 when empty).
S.WHY_ADD = { empty = "Type an item name, or Shift-click an item, first.", ["unknown item"] = "The game does not know that item yet: type its name.",
  ["already on the list"] = "That item is already on the list: use + and - on its row.", ["list full"] = "This list is full (" .. T.MAX_TERMS .. " items).",
  ["no list"] = "Recent searches fill themselves. Pick a list to add items.", ["not saved"] = "That name could not be added." }
function S.AddFromBox(text, count)
  local cur = S.Current()
  if cur.recent then say(S.WHY_ADD["no list"], true) return false end
  local ok, e = BL.Add(cur, text, count)
  if not ok then say(S.WHY_ADD[e] or tostring(e), true) return false end
  local name = BL.Parse(text) or text
  say(("Added %s (want %d)."):format(T.CleanTerm(name), e.want))
  return true
end
function S.AddFromBoxes()
  local ui = S.ui
  if S.AddFromBox(ui.add:GetText(), tonumber(ui.count:GetText())) then Panel.SetBox(ui.add, "") Panel.SetBox(ui.count, "") end
  Panel:Refresh()
end
-- The + beside a search result: that item, one wanted.
function S.AddResult(it)
  local cur = S.Current()
  if cur.recent then say(S.WHY_ADD["no list"], true) return false end
  local ok, e = BL.Add(cur, it.name, 1)
  if not ok then say(S.WHY_ADD[e] or tostring(e), true) return false end
  if it.id and not e.id then e.id = it.id end
  say(("Added %s (want 1). Change the count with + and - on its row."):format(it.name))
  Panel:Refresh()
  return true
end
-- Shift-click an item while the name box has the cursor: the game puts the link in the chat box; the buy list's name box takes it too.
function S.OnInsertLink(link)
  local ui = S.ui
  local b = ui and ui.add
  if b and b.HasFocus and b:HasFocus() and type(link) == "string" and link:find("|Hitem:", 1, true) then
    Panel.SetBox(b, link)
  end
end
if C.Hook then
  C.Hook("ChatEdit_InsertLink", function(link) S.OnInsertLink(link) end)
  if _G.ChatFrameUtil then C.Hook(_G.ChatFrameUtil, "InsertLink", function(link) S.OnInsertLink(link) end) end
end

-- Share a list as text, with the counts (the "..." menu): the box under the list holds it; Import reads what is pasted there.
function S.Export()
  local cur = S.Current()
  if cur.recent then say("Recent searches are not a list to share. Pick a list.", true) return false end
  local ui = S.ui
  Panel.SetBox(ui.share, BL.Export(cur))
  if ui.share.HighlightText then ui.share:HighlightText() end
  if ui.share.SetFocus then ui.share:SetFocus() end
  say("The list is in the box below: copy it (Ctrl+C) to share it. It carries the counts.")
  return true
end
function S.Import()
  local ui = S.ui
  local l, n, left = BL.Import(ui.share:GetText())
  if l then
    for i, x in ipairs(S.Lists()) do if x == l then S.index = i end end
    S.cursor = 0
    local more = left and " Part of the text was left out (it was too long, or the list is full)." or ""
    if n == 0 then say(("Nothing new: everything in the text was on \"%s\" already, or could not be read.%s"):format(l.name, more))
    else say(("Imported \"%s\": %d %s.%s"):format(l.name, n, n == 1 and "item" or "items", more)) end
  else say(S.WHY[n] or tostring(n), true) end
  Panel:Refresh()
  return l ~= nil
end
function S.ClearDone()
  local cur = S.Current()
  if cur.recent then say("Recent searches are not a list. Pick a list.", true) return 0 end
  local n = BL.ClearDone(cur)
  say(n == 0 and "Nothing is done yet." or ("%d done %s taken off the list."):format(n, n == 1 and "item was" or "items were"))
  Panel:Refresh()
  return n
end
-- Mark a row done by hand (or take the mark off): a right click on the row.
function S.TickRow(row)
  local cur = S.Current()
  if cur.recent or not row or row.recent then return end
  local on = BL.Tick(cur, row.term)
  say(on and ("%s is marked done. It moves down; Clear done (the ... menu) takes it off."):format(row.name)
    or ("%s is on the list again."):format(row.name))
  Panel:Refresh()
end
-- + and - on a row (1; with Shift 10)
function S.StepRow(row, sign)
  local cur = S.Current()
  if cur.recent or not row then return end
  local by = (_G.IsShiftKeyDown and IsShiftKeyDown()) and 10 or 1
  BL.Step(cur, row.term, sign * by)
  Panel:Refresh()
end

-- how a row's second line reads, and in what colour
function S.RowWords(row)
  if row.state == "done" then
    if row.ticked and row.have < row.want then return ("Done: marked by you (you have %d)"):format(row.have), Skin.colors.done end
    return ("Done: you have %d"):format(row.have), Skin.colors.done
  elseif row.state == "waiting" then
    return ("Bought %d: collect them from your mail"):format(row.bought), Skin.colors.accent
  end
  if row.bags > 0 or row.bank > 0 then
    if row.bank > 0 then return ("Have %d (bags %d, bank %d)"):format(row.have, row.bags, row.bank), Skin.colors.inkSoft end
  end
  return ("Have %d"):format(row.have), Skin.colors.inkSoft
end
function S.PriceWords(row)
  if not row.price then return "no price" end
  return ("%s each, %s"):format(money(math.floor(row.price)), Auc.ShortAgo(row.priceAge or 0))
end

-- the game's own tooltip for an icon whose item has no id yet (typed by name, the game has not seen it): its name and what is known
local function unknownTip(slot)
  local Icons = Panoply.Icons
  if Icons and slot.panoplyName then Icons:ShowItemTip(slot, nil, { name = slot.panoplyName, anchor = "ANCHOR_RIGHT",
    body = "The game has not shown this item to Panoply Suite yet. Search for it and its picture and details come." }) end
end
local function makeSlot(r, size)
  local slot = Auc.Host.ItemSlot(r, size)
  local inherited = slot:GetScript("OnEnter")
  slot:SetScript("OnEnter", function(self)
    if self.panoplyItem then inherited(self) else
      local rowEnter = r:GetScript("OnEnter")
      if rowEnter then rowEnter(r) end
      unknownTip(self)
    end
  end)
  return slot
end
-- an item's picture: the game's own icon of the item; a name the game does not know shows the "?" until it does
local function setSlot(slot, name, info, id, link)
  local item = link or id
  slot.panoplyName = name
  slot:Set(info and info.icon, info and info.quality, item)
  if not item then slot.panoplyItem = nil end
end

local ROWSTEP = { minus = 288, count = 312, plus = 348 }   -- the Want column inside a row: - at 288, the number 312-344, + at 348, x at 376
local function build(body, W)
  local ui = {}
  S.ui = ui
  -- A view of the Buy tab of the one docked window; the results take the width it gives
  if W then S.LEFT_W = 410 S.RIGHT_W = W - S.LEFT_W - 12 end
  local LW, RH = S.LEFT_W, S.ROW_H
  ui.pick = Skin.Button(body, "", 116, 24, function(b)
    local items = {}
    for i, l in ipairs(S.Lists()) do items[#items + 1] = { text = T.CleanTerm(l.name), checked = (S.index or 1) == i, func = function() S.index = i S.cursor = 0 Panel:Refresh() end } end
    items[#items + 1] = { text = "Recent searches", checked = S.index == 0, func = function() S.index = 0 S.cursor = 0 Panel:Refresh() end }
    Skin.Menu(b, items)
  end, "Pick a list", "Your shopping lists (kept for all your characters), and your recent searches.")
  ui.pick:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
  ui.new = Skin.Button(body, "New", 46, 24, function()
    local name = ui.add:GetText()
    if not name or name:gsub("%s", "") == "" then name = "List " .. (#S.Lists() + 1) end
    local l = T.NewList(name)
    if l then
      for i, x in ipairs(S.Lists()) do if x == l then S.index = i end end
      Panel.SetBox(ui.add, "")
      say(("List \"%s\" made. Type an item name below and click Add."):format(l.name))
    else say("No more lists (the limit is " .. T.MAX_LISTS .. ").", true) end
    Panel:Refresh()
  end, "New list", "Makes a list. Type its name in the box below first, or leave the box empty.")
  -- S.BTN_GAP between two buttons, and each button wide enough
  -- for its words with room on both sides (tests/uirender.lua "buttons touch")
  Skin.FitButton(ui.new, 46)
  ui.new:SetPoint("LEFT", ui.pick, "RIGHT", S.BTN_GAP, 0)
  local function deleteList(cur)
    if cur.recent then return end
    T.DeleteList(cur)
    S.index = 1; S.cursor = 0
    say(("List \"%s\" deleted."):format(cur.name))
    Panel:Refresh()
  end
  -- The "..." menu: Delete (asks first), Export, Import, Clear done. A heavier or rarer job lives here, not on the page.
  ui.del = Panoply.Kit.More(body, function()
    local cur = S.Current()
    local _, _, done = BL.Summary(cur)
    local items
    if cur.recent then
      items = { { text = Skin.Code(Skin.colors.dim) .. "Delete this list|r", tip = "Recent searches is not a list of yours: it cannot be deleted." } }
    else
      -- (the question is one menu heading: a long list name is cut so it stays inside the menu)
      local nm = T.CleanTerm(cur.name)
      if #nm > 18 then nm = nm:sub(1, 16):gsub("[\192-\255][\128-\191]*$", "") .. "..." end   -- (never half a letter)
      items = { { text = "Delete this list", tip = "Asks first, then deletes the list shown (not the items in your bags).",
        func = function() Panoply.Kit.Ask(ui.del, ("Delete the list \"%s\"?"):format(nm), "Yes, delete it", function() deleteList(cur) end, "Keep it") end } }
    end
    items[#items + 1] = { text = "Export this list", tip = "Puts the list, with how many of each you want, as text in the box below so you can copy and share it.",
      func = function() S.Export() end }
    items[#items + 1] = { text = "Import the list in the box", tip = "Reads a list that was exported from Panoply Suite (paste it in the box below first).",
      func = function() S.Import() end }
    items[#items + 1] = { text = done > 0 and ("Clear done (%d)"):format(done) or "Clear done",
      tip = "Takes the done items (grey, at the bottom) off the list. Nothing is taken off until you do this.", func = function() S.ClearDone() end }
    return items
  end, "More: delete the list, export, import, clear done.", 24)
  ui.del:SetPoint("LEFT", ui.new, "RIGHT", S.BTN_GAP, 0)

  -- The columns are named: the item, how many you want (the - and + on each row), the lowest price
  local ROWW = LW - 12
  ui.termHead = {}
  -- (each heading stands over its column: Item on the names' left edge, Want over the count, Price on the right edge of the prices)
  for i, c in ipairs({ { "Item", 38, 150, "LEFT" }, { "Want", ROWSTEP.count - 6, 44, "CENTER" }, { "Price", ROWW - 8 - 38, 38, "RIGHT" } }) do
    local fs = Skin.Label(body, 11)
    fs:SetPoint("TOPLEFT", body, "TOPLEFT", c[2], -28)
    fs:SetWidth(c[3]); if fs.SetJustifyH then fs:SetJustifyH(c[4]) end
    fs:SetText(c[1])
    ui.termHead[i] = fs
  end
  local NAME_W = ROWSTEP.minus - 38 - 4
  ui.terms = Panel.List(body, LW, 5 * RH, RH, function(parent)
    local r = Panel.Row(parent)
    r.slot = makeSlot(r, 28)
    r.slot:SetPoint("LEFT", r, "LEFT", 5, 0)
    r.name = Panel.Cell(r, 38, NAME_W, "LEFT", 11)
    r.name:ClearAllPoints(); r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 38, -3)
    if r.name.SetMaxLines then r.name:SetMaxLines(2) end
    r.sub = Panel.Cell(r, 38, 190, "LEFT", 10)
    r.sub:ClearAllPoints(); r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", 38, -22)
    -- the price keeps clear of the words on its left (the have text is 160 wide, the price 190)
    r.price = Panel.Cell(r, ROWW - 8 - 160, 160, "RIGHT", 10)
    r.price:ClearAllPoints(); r.price:SetPoint("TOPRIGHT", r, "TOPRIGHT", -8, -22)
    r.minus = Skin.Button(r, "-", 20, 18, function(self) S.StepRow(self:GetParent().row, -1) end, "One fewer", "Click: 1 fewer. Shift-click: 10 fewer. Never below 1.")
    r.minus:SetPoint("TOPLEFT", r, "TOPLEFT", ROWSTEP.minus, -3)
    r.count = Panel.Cell(r, ROWSTEP.count, 32, "CENTER", 11)
    r.count:ClearAllPoints(); r.count:SetPoint("TOPLEFT", r, "TOPLEFT", ROWSTEP.count, -3)
    r.plus = Skin.Button(r, "+", 20, 18, function(self) S.StepRow(self:GetParent().row, 1) end, "One more", "Click: 1 more. Shift-click: 10 more.")
    r.plus:SetPoint("TOPLEFT", r, "TOPLEFT", ROWSTEP.plus, -3)
    -- The remove button 20 wide, 2 in from the right
    r.x = Skin.Button(r, "x", 20, 18, function(self)
      local cur = S.Current()
      local row = self:GetParent().row
      if row and not cur.recent then BL.Remove(cur, row.term) end
      Panel:Refresh()
    end, "Remove", "Takes this item off the list.")
    r.x:SetPoint("TOPRIGHT", r, "TOPRIGHT", -2, -3)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, button)
      local row = self.row
      if not row then return end
      if button == "RightButton" then S.TickRow(row) else S.Search(row.term) end
    end)
    Skin.Tooltip(r, "Search", "One click asks the auction house for this item once.")
    r:SetScript("OnEnter", function(self) self.hl:Show() if self.panoplyShowTip then self.panoplyShowTip() end end)
    r:SetScript("OnLeave", function(self) if not self.selected then self.hl:Hide() end if _G.GameTooltip then GameTooltip:Hide() end end)
    return r
  end)
  ui.terms.sf:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -44)
  ui.measure = Skin.Text(body, 11)                 -- (measures the names: does one need two lines?)
  ui.measure:Hide()
  -- the empty list: a card of its own (the list draws one only with rows) and how to fill it
  ui.emptyBack = Panoply.Kit.ListBack(body, 0, -44, LW - 12, 5 * RH)
  ui.empty1 = Skin.Text(body, 12)
  ui.empty1:SetPoint("TOPLEFT", body, "TOPLEFT", 14, -62)
  ui.empty1:SetWidth(LW - 40)
  if ui.empty1.SetJustifyH then ui.empty1:SetJustifyH("LEFT") end
  ui.empty2 = Panel.Note(body, LW - 40, 11)
  ui.empty2:SetPoint("TOPLEFT", body, "TOPLEFT", 14, -86)

  local ay = 44 + 5 * RH + 8
  ui.add = Panel.PlainBox(body, 200, 24, "Item name or link")
  ui.add:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -ay)
  ui.add:SetScript("OnEnterPressed", function() S.AddFromBoxes() end)
  ui.count = Panel.PlainBox(body, 52, 24, "Count")
  ui.count:SetScript("OnEnterPressed", function() S.AddFromBoxes() end)
  ui.count:SetPoint("LEFT", ui.add, "RIGHT", 6, 0)
  if ui.count.SetNumeric then ui.count:SetNumeric(true) end
  if ui.count.SetMaxLetters then ui.count:SetMaxLetters(4) end
  ui.addBtn = Skin.Button(body, "Add", 56, 24, function() S.AddFromBoxes() end, "Add to list", "Adds the item in the name box to the list shown, as many as the count box says (1 when it is empty).")
  ui.addBtn:SetPoint("LEFT", ui.count, "RIGHT", 6, 0)
  ui.addBtn.panoplyDefault = true

  ui.next = Skin.Button(body, "Search next", 104, 24, function() S.SearchNext() end, "Search the next item",
    "Searches the next item you still need to buy, one search per click.")
  ui.next:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(ay + 30))
  Skin.FitButton(ui.next, 104)
  ui.next:SetPrimary(true)                         -- the screen's one main action (one search per click)
  ui.recipe = Skin.Button(body, "Materials of the open recipe", 176, 24, function() S.FromRecipe() end, "Materials of the open recipe",
    "Makes a list of the materials of the recipe picked in the Panoply Suite profession window, with how many the recipe needs, ready to search.")
  Skin.FitButton(ui.recipe, 176)
  ui.recipe:SetPoint("LEFT", ui.next, "RIGHT", S.BTN_GAP, 0)
  ui.share = Panel.PlainBox(body, 322, 24, "Paste a list here, then Import")
  ui.share:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(ay + 60))
  ui.import = Skin.Button(body, "Import", 64, 24, function() S.Import() end, "Import list",
    "Reads a list that was exported from Panoply Suite (paste it in the box first).")
  ui.import:SetPoint("LEFT", ui.share, "RIGHT", S.BTN_GAP, 0)

  -- the results (the right side)
  local x = LW + 12
  ui.head = Skin.Heading(body, 14, "Results")
  ui.head:SetPoint("TOPLEFT", body, "TOPLEFT", x, 0)
  ui.head:SetWidth(S.RIGHT_W)
  ui.head.cellW = S.RIGHT_W
  ui.info = Panel.Note(body, S.RIGHT_W, 11)
  ui.info:SetPoint("TOPLEFT", body, "TOPLEFT", x, -22)
  if ui.info.SetWordWrap then ui.info:SetWordWrap(false) end
  ui.info.cellW = S.RIGHT_W
  ui.colNote = Panel.Note(body, S.RIGHT_W, 11)
  ui.colNote:SetPoint("TOPLEFT", body, "TOPLEFT", x + 6, -44)
  if ui.colNote.SetWordWrap then ui.colNote:SetWordWrap(false) end
  ui.colNote:SetText("Item, how many for sale, lowest each")
  local RRW = S.RIGHT_W - 12
  local RNAME = RRW - 36 - 6 - 24 - 8
  ui.results = Panel.List(body, S.RIGHT_W, 5 * RH, RH, function(parent)
    local r = Panel.Row(parent)
    r.slot = makeSlot(r, 28)
    r.slot:SetPoint("LEFT", r, "LEFT", 4, 0)
    r.name = Panel.Cell(r, 36, RNAME, "LEFT", 11)
    r.name:ClearAllPoints(); r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 36, -3)
    r.sub = Panel.Cell(r, 36, RNAME, "LEFT", 10)
    r.sub:ClearAllPoints(); r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", 36, -22)
    r.add = Skin.Button(r, "+", 24, 18, function(self) S.AddResult(self:GetParent().item) end, "Add to the list",
      "Adds this item to the list shown, one wanted. Change the count on its row.")
    r.add:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -10)
    -- the tick: this item is on the list already
    r.have = r:CreateTexture(nil, "OVERLAY")
    r.have:SetSize(14, 14)
    r.have:SetPoint("TOPRIGHT", r, "TOPRIGHT", -11, -12)
    Panoply.Kit.Icon(r.have, "icon.state.done", { size = 14 })
    return r
  end)
  ui.results.sf:SetPoint("TOPLEFT", body, "TOPLEFT", x, -62)
  ui.more = Skin.Button(body, "More results", 110, 24, function()
    local ok, why = T.Click(function() return T:SearchMore() end)
    if ok then say("Asking for the next page...") else say(S.WHY[why] or tostring(why), true) end
    Panel:Refresh()
  end, "More results", "Asks for the next page of this search (one request per click).")
  ui.more:SetPoint("TOPLEFT", body, "TOPLEFT", x, -(62 + 5 * RH + 8))
  ui.hint = Panel.Note(body, S.RIGHT_W - 120, 11)
  ui.hint:SetPoint("LEFT", ui.more, "RIGHT", 8, 0)
  if ui.hint.SetWordWrap then ui.hint:SetWordWrap(false) end
end

local function refresh(body)
  local ui = S.ui
  if not ui then return end
  local cur = S.Current()
  local curName = T.CleanTerm(cur.name)            -- (plain text: a list name saved with a "|" code is drawn without it)
  ui.pick.label:SetText(curName)
  Skin.FitButton(ui.pick, 116, 190)
  Skin.Ellipsize(ui.pick.label, curName, ui.pick:GetWidth() - 2 * Skin.SP.m)
  ui.del:SetEnabledLook(true)   -- its menu says why Recent searches can't be deleted
  ui.addBtn:SetEnabledLook(not cur.recent)
  local busy = T:Busy()
  local last = T.results
  if last and last.purpose == "shop" then S.best[last.term:lower()] = { unit = last.lowest, t = last.t } end
  local rows = S.Rows(cur)
  -- the Want and Price headings are for a list's rows; recent searches have neither
  for i = 2, 3 do if cur.recent then ui.termHead[i]:Hide() else ui.termHead[i]:Show() end end
  ui.next:SetEnabledLook(not busy and #cur.terms > 0)
  -- the empty list says how to fill itself
  if #rows == 0 then
    ui.emptyBack:Show(); ui.empty1:Show(); ui.empty2:Show()
    if cur.recent then
      ui.empty1:SetText("No searches yet.")
      ui.empty2:SetText("Searches you make from the Buy tab or this page are kept here, newest first.")
    else
      ui.empty1:SetText("Nothing on this list yet.")
      ui.empty2:SetText("Type an item name below, or Shift-click an item (from your bags or a chat link) while the box is selected, or click + beside a search result.")
    end
  else ui.emptyBack:Hide(); ui.empty1:Hide(); ui.empty2:Hide() end
  -- a name too long for one line (a recipe's: "Pattern: Wicked Leather Gauntlets") is written whole on two lines; the list then
  -- has taller rows, as many whole ones as its room holds
  local nameFit = math.floor((ROWSTEP.minus - 38 - 4) * Panel.PUT_FIT)
  local tall = false
  for _, row in ipairs(rows) do
    if not row.recent then ui.measure:SetText(row.name or "") if Skin.TextWidth(ui.measure) > nameFit then tall = true break end end
  end
  ui.terms:SetRowHeight(tall and S.TALL_H or S.ROW_H)
  ui.terms:Set(rows, function(r, row, i)
    r.index = i
    r.row = row
    local lw = 190
    if row.recent then
      r.slot:Hide(); r.minus:Hide(); r.plus:Hide(); r.count:Hide(); r.x:Hide(); r.price:Hide()
      r.name:ClearAllPoints(); r.name:SetPoint("LEFT", r, "LEFT", 8, 0); r.name.cellW = ROWSTEP.minus + 80
      r.name:SetWidth(r.name.cellW)
      Panel.Put(r.name, row.name); setColor(r.name, Skin.colors.text)
      r.sub:SetText("")
      r.tip, r.tipBody = "Search", "One click asks the auction house for this once."
      r:SetSelected(S.selected == key(row.term))
      return
    end
    r.slot:Show(); r.minus:Show(); r.plus:Show(); r.count:Show(); r.x:Show()
    r.name.cellW = ROWSTEP.minus - 38 - 4
    r.name:SetWidth(r.name.cellW)
    setSlot(r.slot, row.name, row, row.id, row.link)
    local done = row.state == "done"
    local qc = (row.quality and row.quality >= 1) and C.QualityColor(row.quality) or Skin.colors.text
    Panel.Put(r.name, row.name)
    if tall and r.name.panoplyCut then
      r.name.panoplyCut = nil
      if r.name.SetWordWrap then r.name:SetWordWrap(true) end
      r.name:SetWidth(nameFit)                     -- (the room the one-line cut leaves: clear of the -)
      r.name:SetText(row.name)
    end
    setColor(r.name, done and toward(qc, 0.45) or qc)
    r.slot:SetAlpha(done and 0.55 or 1)
    local dim = done and toward(Skin.colors.text, 0.5) or Skin.colors.text
    r.count:SetText(tostring(row.want)); setColor(r.count, dim)
    for _, b in ipairs({ r.minus, r.plus, r.x }) do b.label:SetTextColor(colorOf(done and Skin.colors.dim or Skin.colors.text)) end
    local words, wc = S.RowWords(row)
    r.sub.cellW = (row.state == "need") and lw or 340
    r.sub:SetWidth(r.sub.cellW)
    Panel.Put(r.sub, words); setColor(r.sub, wc)
    -- where the lines sit: as always in a list of normal rows; in taller rows, the name and the line under it in the middle of the
    -- row, - count + and x level with the name's first line
    local top, subY = 3, 22
    if tall then
      local nh, sh = math.ceil(Skin.TextHeight(r.name, r.name:GetWidth())), math.ceil(Skin.TextHeight(r.sub, r.sub.cellW))
      top = math.max(3, math.floor((S.TALL_H - (nh + sh)) / 2))
      subY = top + nh
    end
    r.name:ClearAllPoints(); r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 38, -top)
    r.sub:ClearAllPoints(); r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", 38, -subY)
    r.price:ClearAllPoints(); r.price:SetPoint("TOPRIGHT", r, "TOPRIGHT", -8, -subY)
    r.minus:ClearAllPoints(); r.minus:SetPoint("TOPLEFT", r, "TOPLEFT", ROWSTEP.minus, -top)
    r.count:ClearAllPoints(); r.count:SetPoint("TOPLEFT", r, "TOPLEFT", ROWSTEP.count, -top)
    r.plus:ClearAllPoints(); r.plus:SetPoint("TOPLEFT", r, "TOPLEFT", ROWSTEP.plus, -top)
    r.x:ClearAllPoints(); r.x:SetPoint("TOPRIGHT", r, "TOPRIGHT", -2, -top)
    if row.state == "need" then
      r.price:Show()
      Panel.PutMoney(r.price, S.PriceWords(row))
      local old = row.price and (row.priceAge or 0) >= 3 * 86400
      setColor(r.price, row.price and (old and Skin.colors.warn or Skin.colors.text) or Skin.colors.dim)
    else r.price:Hide() end
    r.tip = "Search"
    r.tipBody = "One click asks the auction house for this item once. Right-click: " .. (row.ticked and "put it back on the list." or "mark it done.")
    r:SetSelected(S.selected == key(row.term))
  end)
  local res = T.results
  if res and res.purpose == "shop" then
    S.best[res.term:lower()] = { unit = res.lowest, t = res.t }
    Auc.Host.FitName(ui.head, res.term, math.floor(S.RIGHT_W * 0.92), 14)
    local rrows = res.rows
    local low = res.lowest
    local ref = P.Market(rrows[1] and rrows[1].id)
    local line = low and ("Lowest %s each of %d listed%s"):format(money(math.floor(low)), #rrows, res.more and " on this page" or "")
    local fit = math.floor(S.RIGHT_W * 0.92)
    -- (a price is never cut with "...": the line steps down in size until it fits; your last scan's price is added only when it has room)
    if line and ref then
      ui.info:SetText(line .. "  -  your last scan: " .. money(ref))
      if Skin.TextWidth(ui.info) > fit then Auc.Host.Fit(ui.info, line, fit, 11, Skin.colors.inkSoft) else setColor(ui.info, Skin.colors.inkSoft) end
    else
      Auc.Host.Fit(ui.info, line or "Nothing for sale (or only bid-only auctions).", fit, 11, Skin.colors.inkSoft)
    end
    ui.colNote:Show()
    local onList = {}
    for _, t in ipairs(cur.terms) do onList[key(t)] = true end
    ui.results:Set(rrows, function(r, it)
      local info = it.id and C.ItemInfo(it.id) or nil
      setSlot(r.slot, it.name, info, it.id, info and info.link)
      Panel.Put(r.name, it.name .. (it.mine and " (yours)" or ""))
      setColor(r.name, (info and info.quality and info.quality >= 1) and C.QualityColor(info.quality) or Skin.colors.text)
      Panel.PutMoney(r.sub, ("%d for sale, %s each"):format(it.count or 0, money(math.floor(it.unit or 0))))
      if onList[key(it.name)] then r.add:Hide() r.have:Show() else r.have:Hide() r.add:Show() end
      r.add:SetEnabledLook(not cur.recent)
    end)
    ui.more:SetEnabledLook(res.more and not busy and true or false)
    ui.hint:SetText(res.more and "More auctions exist." or "")
  else
    Auc.Host.FitName(ui.head, "Results", S.RIGHT_W, 14)
    ui.info:SetText(busy and "Waiting for the auction house..." or "Click an item on the list to search for it.")
    ui.colNote:Hide()
    ui.results:Set({}, function() end)
    ui.more:SetEnabledLook(false)
    ui.hint:SetText("")
  end
end

-- the list changed (an item added, bought, counted, a price seen): draw it again when it is on screen
Panoply:Listen("AUCTION_BUYLIST_CHANGED", function() if Auc.Host and Auc.Host.current == "shopping" then Auc.Host:Refresh() end end)
-- The game sent an item it had not shown yet (the buy list's rows took its picture through Icons:Arrived already): when it is an item of the
-- list on screen, the name takes the item's own spelling and quality colour. One redraw for any number of arrivals in the same moment, and
-- none for an item that is not on the list.
local function onArrived(_, id, ok)
  if ok == false or not S.ui or not (Auc.Host and Auc.Host.current == "shopping") then return end
  id = tonumber(id)
  if not id or S.arrivedQueued then return end
  local cur = S.Current()
  if cur.recent or type(cur.terms) ~= "table" then return end
  local items = type(cur.items) == "table" and cur.items or {}
  local hit, waitingNames
  for _, term in ipairs(cur.terms) do
    local e = items[key(term)]
    if type(e) == "table" and e.id then
      if e.id == id then hit = true break end
    else waitingNames = true end
  end
  if not hit and waitingNames then
    -- an item typed by name, whose id is not known yet: it is this one when the game's name for the id is the typed name
    local ii = C.ItemInfo(id)
    local nm = ii and ii.name and key(ii.name)
    if nm then for _, term in ipairs(cur.terms) do if key(term) == nm then hit = true break end end end
  end
  if not hit then return end
  S.arrivedQueued = true
  C.After(0, function()
    S.arrivedQueued = nil
    if Auc.Host and Auc.Host.current == "shopping" then Auc.Host:Refresh() end
  end)
end
Panoply:On("GET_ITEM_INFO_RECEIVED", onArrived)
Panoply:On("ITEM_DATA_LOAD_RESULT", onArrived)

Panel:AddTab("shopping", "Shopping", "Your shopping lists: what to buy, how many, what you have and what it costs. One click, one search.", build, refresh)
