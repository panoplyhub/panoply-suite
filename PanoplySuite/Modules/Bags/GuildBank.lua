-- Guild bank window (0.9.9.7, "i want a custom screen for guild bank ... same bag color differences there too"). Panoply
-- Suite's own window over the guild bank: the tabs as a strip, one tab's 98 slots with the same outline and category colors as
-- the bags, search, the guild's gold, and a gear that opens the Bags page.
--
-- What it does and does not do:
--   * Every item move is the player's own click on a slot: left-click picks an item up or puts the held one down
--     (PickupGuildBankItem), right-click takes it to your bags (AutoStoreGuildBankItem), the split modifier splits a stack
--     (SplitGuildBankItem). Nothing is moved from an event or a timer, and nothing in the guild bank is sorted or auto-placed.
--   * The game's own rules are asked first: a tab your rank may not look into shows a note and no slots; a tab you may not
--     deposit into refuses a put-down; a tab with no withdrawals left today refuses a pick-up, and the count left is shown.
--     The server has the last word on all of them.
--   * Gold goes through the game's own deposit and withdraw boxes when this client has them; without them the buttons are hidden.
--   * The game's own guild bank frame is never changed, hidden or closed by its own functions from here: while ours is in use it
--     is made see-through and moved off the screen (as the bank window does with the game's bank frame), and put back after.
--   * A client without the guild bank calls (GB.NEED), or one that says the guild bank is off, keeps the game's own window: this
--     file then does nothing at a guild bank, and the Bags page says so in place of the switch.
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local Cats, Bags = Panoply.BagCats, Panoply.Bags
local GB = { SLOTS = 98, COLS = 14, HEAD = 58, TOOL = 34 }
Panoply.GuildBank = GB

-- the game calls this window needs; one missing and the game's own guild bank stays
GB.NEED = { "GetNumGuildBankTabs", "GetGuildBankTabInfo", "GetGuildBankItemInfo", "GetGuildBankItemLink", "GetCurrentGuildBankTab",
  "SetCurrentGuildBankTab", "QueryGuildBankTab", "PickupGuildBankItem", "AutoStoreGuildBankItem" }
function GB.Missing()
  local out = {}
  for _, n in ipairs(GB.NEED) do if type(_G[n]) ~= "function" then out[#out + 1] = n end end
  return out
end
function GB.Supported()
  if #GB.Missing() > 0 then return false end
  local G = _G.C_GuildBank
  if type(G) == "table" and type(G.IsGuildBankEnabled) == "function" then
    local ok, v = pcall(G.IsGuildBankEnabled)
    if ok and v == false then return false end
  end
  return true
end
-- Panoply Suite's guild bank window is used: the bag module is on, the client can, and the Bags page says so
function GB:Wanted() return Bags.active and GB.Supported() and Cats.GuildBankWindow() and true or false end

-------------------------------------------------------------------------------
-- What the game says
-------------------------------------------------------------------------------
local function call(name, ...)
  local f = _G[name]
  if type(f) ~= "function" then return nil end
  local r = { pcall(f, ...) }
  if not r[1] then return nil end
  return unpack(r, 2, 8)
end
GB.Call = call

function GB.NumTabs() local n = call("GetNumGuildBankTabs") return type(n) == "number" and n or 0 end
function GB.Current() local t = call("GetCurrentGuildBankTab") return type(t) == "number" and t or 1 end
-- { name, icon, viewable, canDeposit, perDay (withdrawals a day), left (left today; a negative number is no limit) }
function GB.TabInfo(tab)
  local name, icon, viewable, canDeposit, perDay, left = call("GetGuildBankTabInfo", tab)
  if name == nil and icon == nil and viewable == nil then return nil end
  return { name = type(name) == "string" and name or ("Tab " .. tostring(tab)), icon = icon, viewable = viewable and true or false,
    canDeposit = canDeposit and true or false, perDay = type(perDay) == "number" and perDay or nil, left = type(left) == "number" and left or nil }
end
-- { icon, count, locked, quality, link, itemID } or nil for an empty slot
function GB.Item(tab, slot)
  local icon, count, locked, _, quality = call("GetGuildBankItemInfo", tab, slot)
  local link = call("GetGuildBankItemLink", tab, slot)
  if not (icon or link) then return nil end
  return { icon = icon, count = type(count) == "number" and count or 1, locked = locked and true or false,
    quality = type(quality) == "number" and quality >= 0 and quality or nil, link = type(link) == "string" and link or nil,
    itemID = C.ItemIDFromLink(link) }
end
function GB.Money() local m = call("GetGuildBankMoney") return type(m) == "number" and m or nil end
-- what you may take today, in copper; a negative number is no limit; nil when the game does not say
function GB.MoneyLeft() local m = call("GetGuildBankWithdrawMoney") return type(m) == "number" and m or nil end
function GB.CanWithdrawMoney() return call("CanWithdrawGuildBankMoney") and true or false end

-- no withdrawals left from this tab today (0 exactly; a negative number means no limit)
local function noneLeft(info) return info and info.left == 0 end

-------------------------------------------------------------------------------
-- The player's clicks
-------------------------------------------------------------------------------
-- Right-click: the item goes to your bags. Refused here when the tab has no withdrawals left today.
function GB:Withdraw(tab, slot)
  local info = GB.TabInfo(tab)
  if not (info and info.viewable) then return false, "view" end
  local it = GB.Item(tab, slot)
  if not it or it.locked then return false, "empty" end
  if noneLeft(info) then
    Panoply:Print("You have no withdrawals left from this tab today.")
    return false, "limit"
  end
  call("AutoStoreGuildBankItem", tab, slot)
  return true
end

-- Left-click with an item on the cursor: put it down in this slot. Refused here when your rank may not deposit into the tab,
-- unless the held item was picked up from this same tab through this window (then it is put back or moved inside the tab: the
-- game decides, and the item is never left stuck on the cursor).
function GB:Place(tab, slot)
  local info = GB.TabInfo(tab)
  if not (info and info.viewable) then return false, "view" end
  local own = self.held and self.held.tab == tab
  if not info.canDeposit and not own then
    Panoply:Print("Your guild rank cannot put items into this tab.")
    return false, "deposit"
  end
  call("PickupGuildBankItem", tab, slot)
  if not C.CursorHasItem() then self.held = nil end
  return true
end

-- Left-click on an item: pick it up. Refused here when the tab has no withdrawals left today.
function GB:Pickup(tab, slot)
  local info = GB.TabInfo(tab)
  if not (info and info.viewable) then return false, "view" end
  local it = GB.Item(tab, slot)
  if not it or it.locked then return false, "empty" end
  if noneLeft(info) then
    Panoply:Print("You have no withdrawals left from this tab today, so its items stay where they are.")
    return false, "limit"
  end
  call("PickupGuildBankItem", tab, slot)
  self.held = C.CursorHasItem() and { tab = tab, slot = slot } or nil
  return true
end

-- the split modifier on a stack: the game's own split box, and the split is the game's SplitGuildBankItem
function GB:OpenSplit(b, tab, slot, count)
  if type(_G.SplitGuildBankItem) ~= "function" then return false end
  b.SplitStack = function(_, n) if n and n > 0 then call("SplitGuildBankItem", tab, slot, n) end end
  local SSF = _G.StackSplitFrame
  if SSF and SSF.OpenStackSplitFrame then return (pcall(SSF.OpenStackSplitFrame, SSF, count, b, "BOTTOMRIGHT", "TOPRIGHT")) end
  if _G.OpenStackSplitFrame then return (pcall(_G.OpenStackSplitFrame, count, b, "BOTTOMRIGHT", "TOPRIGHT")) end
  return false
end

function GB:Click(b, button)
  local tab, slot = GB.Current(), b.panoplySlot
  if not slot then return false end
  if not C.CursorHasItem() then self.held = nil end
  if button == "RightButton" then return self:Withdraw(tab, slot) end
  if C.CursorHasItem() then return self:Place(tab, slot) end
  local it = GB.Item(tab, slot)
  if not it then return false end
  if C.SplitModifier() and (it.count or 1) > 1 and not it.locked and not noneLeft(GB.TabInfo(tab)) and self:OpenSplit(b, tab, slot, it.count) then return true end
  return self:Pickup(tab, slot)
end

function GB:SelectTab(tab)
  if not tab or tab < 1 or tab > GB.NumTabs() then return false end
  call("SetCurrentGuildBankTab", tab)
  call("QueryGuildBankTab", tab)
  self:Refresh()
  return true
end

-- Gold: the game's own boxes ask for the amount; their Accept is the player's click
function GB.MoneyDialog(which)
  local D = _G.StaticPopupDialogs
  return type(D) == "table" and D[which] ~= nil and type(_G.StaticPopup_Show) == "function"
end
function GB:DepositMoney()
  if not GB.MoneyDialog("GUILDBANK_DEPOSIT") then return false end
  _G.StaticPopup_Show("GUILDBANK_DEPOSIT")
  return true
end
function GB:WithdrawMoney()
  if not GB.MoneyDialog("GUILDBANK_WITHDRAW") then return false end
  if not GB.CanWithdrawMoney() then Panoply:Print("Your guild rank cannot take gold from the guild bank.") return false end
  _G.StaticPopup_Show("GUILDBANK_WITHDRAW")
  return true
end

-------------------------------------------------------------------------------
-- The game's own frame: out of sight while ours is in use, never hidden or closed from here
-------------------------------------------------------------------------------
local parkedDefault, parking
local hookedDefault = setmetatable({}, { __mode = "k" })
local function park(f)
  parking = true
  if f.ClearAllPoints then f:ClearAllPoints(); f:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", -2000, -2000) end
  parking = nil
end
function GB.HideDefault()
  local f = _G.GuildBankFrame
  if not (f and GB.open) then return false end
  parkedDefault = true
  if f.SetAlpha then f:SetAlpha(0) end
  if f.EnableMouse then f:EnableMouse(false) end
  park(f)
  -- the game lays its panels out again when another one opens: a post-hook (hooksecurefunc, which runs after the game's own
  -- call and replaces nothing) moves the frame away again while ours is in use, so it never sits unseen under the mouse
  if not hookedDefault[f] and type(f.SetPoint) == "function" then
    hookedDefault[f] = C.Hook(f, "SetPoint", function() if parkedDefault and GB.open and not parking then park(f) end end) and true or false
  end
  return true
end
function GB.RestoreDefault()
  local f = _G.GuildBankFrame
  if not (f and parkedDefault) then parkedDefault = nil return false end
  parkedDefault = nil
  if f.SetAlpha then f:SetAlpha(1) end
  if f.EnableMouse then f:EnableMouse(true) end
  if f.ClearAllPoints then f:ClearAllPoints(); f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116) end
  return true
end
function GB.DefaultParked() return parkedDefault and true or false end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local function slotButton(w, slot)
  local b = Bags:NewButton(w.grid, false, nil, slot)
  b.panoplySlot, b.panoplyGuild = slot, true
  if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  if b.RegisterForDrag then b:RegisterForDrag("LeftButton") end
  b:SetScript("OnClick", function(self, button) GB:Click(self, button) end)
  b:SetScript("OnDragStart", function(self) if not C.CursorHasItem() then GB:Pickup(GB.Current(), self.panoplySlot) end end)
  b:SetScript("OnReceiveDrag", function(self) if C.CursorHasItem() then GB:Place(GB.Current(), self.panoplySlot) end end)
  b:SetScript("OnEnter", function(self)
    local e, GT = self.entry, _G.GameTooltip
    if not (e and e.itemID and GT) then return end
    GT:SetOwner(self, "ANCHOR_RIGHT")
    if GT.SetGuildBankItem then pcall(GT.SetGuildBankItem, GT, GB.Current(), self.panoplySlot)
    elseif e.link and GT.SetHyperlink then GT:SetHyperlink(e.link) end
    GT:Show()
  end)
  b:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
  return b
end

function GB:Create()
  if self.window then return self.window end
  local w = Skin.Window("PanoplySuiteGuildBank", 640, 460, "Guild bank", "", "MEDIUM", "GuildBank")
  if w.SetToplevel then w:SetToplevel(true) end
  if w.SetFrameLevel then w:SetFrameLevel(30) end
  Panoply.Windows:OwnPlace(w)
  w:ClearAllPoints(); w:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 60, -110)
  local P = Bags.PAD
  -- toolbar: search, and the gear that opens the Bags page
  w.gearBtn = Skin.IconButton(w, "Settings", 24, function() Bags:OpenSettings() end, "Bag settings",
    "Opens the Bags page: what each tab is for, the colors, the outlines and which windows are used.")
  w.gearBtn:SetPoint("TOPRIGHT", w, "TOPRIGHT", -P, -GB.HEAD)
  local box = CreateFrame("EditBox", "PanoplySuiteGuildBankSearch", w)
  box:SetHeight(24); box:SetAutoFocus(false)
  if box.SetFontObject and _G.ChatFontNormal then box:SetFontObject(ChatFontNormal) end
  if box.SetTextInsets then box:SetTextInsets(26, 8, 0, 0) end
  Skin.Box(box, "S", { fill = Skin.colors.card, fillA = 1, line = Skin.colors.hairline })
  local mag = box:CreateTexture(nil, "ARTWORK"); Skin.SetGlyph(mag, "Search"); mag:SetSize(14, 14); mag:SetPoint("LEFT", box, "LEFT", 7, 0)
  local hint = Skin.Text(box, 12, Skin.colors.dim); hint:SetPoint("LEFT", box, "LEFT", 26, 0); hint:SetText("Search")
  box:SetScript("OnTextChanged", function(self) local t = self:GetText() or "" if t == "" then hint:Show() else hint:Hide() end w.search = t; GB:Refresh() end)
  box:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  box:SetPoint("TOPLEFT", w, "TOPLEFT", P, -GB.HEAD)
  box:SetPoint("RIGHT", w.gearBtn, "LEFT", -8, 0)
  w.searchBox = box
  -- the tabs
  w.tabBar = CreateFrame("Frame", nil, w); w.tabBar:SetHeight(1)
  w.tabButtons = {}
  -- what the game says about this tab for you (rank, withdrawals left)
  w.note = Skin.Text(w, 12, Panoply.Kit.Color("text.muted"))
  if w.note.SetJustifyH then w.note:SetJustifyH("LEFT") end
  -- the slots, in one outlined block
  w.grid = CreateFrame("Frame", nil, w)
  w.outline = CreateFrame("Frame", nil, w.grid)
  w.outline.fill, w.outline.line = Skin.Box(w.outline, "M", { fill = { 1, 1, 1 }, fillA = 1, line = { 1, 1, 1 }, lineA = 1 })
  w.outline.caption = Skin.Text(w.outline, 11, Skin.colors.text)
  w.outline.caption:SetPoint("TOPLEFT", w.outline, "TOPLEFT", Bags.OUTLINE + 3, -3)
  if w.outline.caption.SetWordWrap then w.outline.caption:SetWordWrap(false) end
  w.slots = {}
  -- footer: the guild's gold, what you may take, and the game's own deposit and withdraw boxes
  w.money = Skin.Text(w, 12, Panoply.Kit.Color("text.primary"))
  if w.money.SetJustifyH then w.money:SetJustifyH("LEFT") end
  w.withdrawBtn = Skin.Button(w, "Withdraw", 90, 26, function() GB:WithdrawMoney() end, "Withdraw gold",
    "Opens the game's own box that asks how much to take from the guild bank.")
  w.depositBtn = Skin.Button(w, "Deposit", 90, 26, function() GB:DepositMoney() end, "Deposit gold",
    "Opens the game's own box that asks how much to put into the guild bank.")
  -- closing our window ends the visit, as closing the game's own guild bank window does
  w:SetScript("OnHide", function()
    if GB.open and not GB.keepOpen then
      GB.open = false
      GB.RestoreDefault()
      call("CloseGuildBankFrame")
    end
  end)
  self.window = w
  return w
end

-- the entries of the tab that shows: { slot, itemID, count, quality, link, icon, locked, name } (empty slots too)
function GB:Entries(tab)
  local out = {}
  for slot = 1, GB.SLOTS do
    local e = { bag = tab, slot = slot }
    local it = GB.Item(tab, slot)
    if it then
      e.itemID, e.count, e.quality, e.link, e.icon, e.locked = it.itemID or 0, it.count, it.quality, it.link, it.icon, it.locked
      local ii = it.link and C.ItemInfo(it.link)
      e.name = ii and ii.name
      e.quality = e.quality or (ii and ii.quality)
      e.questClass = ii and ii.classID == 12 or false
    end
    out[slot] = e
  end
  return out
end

function GB:Refresh()
  local w = self.window
  if not (w and w:IsShown()) then return end
  local S, Gp, P, O = Bags.SLOT, Bags.GAP, Bags.PAD, Bags.OUTLINE
  local cols = GB.COLS
  local gridW = cols * S + (cols - 1) * Gp + 2 * O
  local winW = gridW + 2 * P
  local n = GB.NumTabs()
  local cur = math.max(1, math.min(math.max(1, n), GB.Current()))
  local names = Cats.CharData().guildNames
  -- the tabs: a button each, with the tab's own name and the color of what it is for
  local used = {}
  for tab = 1, n do
    local info = GB.TabInfo(tab) or { name = "Tab " .. tab, viewable = false }
    names[tab] = info.name
    local b = w.tabButtons[tab]
    if not b then
      b = Skin.Button(w.tabBar, "", 70, 24, function(self) GB:SelectTab(self.panoplyTab) end)
      b.chip = b:CreateTexture(nil, "ARTWORK")
      b.chip:SetTexture("Interface\\Buttons\\WHITE8X8")
      b.chip:SetHeight(3)
      b.chip:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 5, 2); b.chip:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -5, 2)
      w.tabButtons[tab] = b
    end
    local cat = Cats:Of("guild", tab, 0)
    local col = Cats:Color(cat)
    b.panoplyTab = tab
    b.label:SetText(info.name)
    b.tip = info.name
    b.tipBody = (info.viewable and ("For: " .. Cats:Name(cat) .. ".") or "Your guild rank cannot look into this tab.")
    b.chip:SetVertexColor(col[1], col[2], col[3], 1)
    b:SetSelected(tab == cur)
    b:SetDimmed(not info.viewable)
    b:Show()
    used[#used + 1] = b
  end
  for tab = n + 1, #w.tabButtons do w.tabButtons[tab]:Hide() end
  for tab in pairs(names) do if type(tab) == "number" and tab > n then names[tab] = nil end end
  local y = GB.HEAD + GB.TOOL
  local tabsH = Skin.FlowButtons(w.tabBar, used, 0, 0, winW - 2 * P, 4, 56)
  w.tabBar:ClearAllPoints(); w.tabBar:SetPoint("TOPLEFT", w, "TOPLEFT", P, -y)
  w.tabBar:SetSize(winW - 2 * P, math.max(1, tabsH))
  if n > 0 then y = y + tabsH + 8 end
  -- the note: what your rank may do here
  local info = n > 0 and GB.TabInfo(cur) or nil
  local note
  if n == 0 then note = "Your guild bank has no tabs yet."
  elseif not (info and info.viewable) then note = "Your guild rank cannot look into this tab."
  else
    local parts = {}
    if not info.canDeposit then parts[#parts + 1] = "Your rank cannot put items into this tab." end
    if info.left == 0 then parts[#parts + 1] = "No withdrawals left today."
    elseif info.left and info.left > 0 then parts[#parts + 1] = ("Withdrawals left today: %d."):format(info.left) end
    parts[#parts + 1] = "Left-click picks an item up or puts it down. Right-click takes it to your bags."
    note = table.concat(parts, " ")
  end
  w.note:ClearAllPoints(); w.note:SetPoint("TOPLEFT", w, "TOPLEFT", P, -y)
  w.note:SetWidth(winW - 2 * P)
  w.note:SetText(note)
  y = y + math.ceil(Skin.TextHeight(w.note, winW - 2 * P) or 14) + 8
  -- the slots of the tab that shows
  local show = info and info.viewable
  local entries = show and self:Entries(cur) or {}
  local cat = Cats:Of("guild", cur, 0)
  local col = Cats:Color(cat)
  local tinted = Cats.SlotColors() and cat ~= "any"
  local grouped = Cats.Outlines()
  local cap = 0
  if grouped then cap = Bags:CaptionHeight(w) end
  local rows = math.ceil(GB.SLOTS / cols)
  local gridH = show and ((grouped and (cap + O) or 0) + rows * S + (rows - 1) * Gp) or S
  w.grid:ClearAllPoints(); w.grid:SetPoint("TOPLEFT", w, "TOPLEFT", P, -y)
  w.grid:SetSize(gridW, gridH)
  local used2, free = 0, 0
  for slot = 1, GB.SLOTS do
    local b = w.slots[slot]
    local e = entries[slot]
    if e then
      if not b then b = slotButton(w, slot) w.slots[slot] = b end
      e.cat, e.catColor = cat, tinted and col or nil
      local c, r = (slot - 1) % cols, math.floor((slot - 1) / cols)
      local x, yy = (grouped and O or 0) + c * (S + Gp), -((grouped and cap or 0) + r * (S + Gp))
      if b.panoplyX ~= x or b.panoplyY ~= yy then
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", w.grid, "TOPLEFT", x, yy)
        b.panoplyX, b.panoplyY = x, yy
      end
      Bags:Fill(b, e, w.search)
      if not b:IsShown() then b:Show() end
      if e.itemID then used2 = used2 + 1 else free = free + 1 end
    elseif b and b:IsShown() then b:Hide() end
  end
  if show and grouped then
    local o = w.outline
    o.fill:SetVertexColor(col[1], col[2], col[3], 0.07)
    o.line:SetVertexColor(col[1], col[2], col[3], 0.95)
    o.caption:SetTextColor(col[1] * 0.6 + 0.4, col[2] * 0.6 + 0.4, col[3] * 0.6 + 0.4, 1)
    local text = info.name .. ": " .. Cats:Name(cat) .. ("  (%d of %d slots free)"):format(free, free + used2)
    Skin.Ellipsize(o.caption, text, gridW - 2 * (O + 3))
    o.panoplyCat, o.panoplyColor, o.panoplyText = cat, col, text
    o:ClearAllPoints(); o:SetPoint("TOPLEFT", w.grid, "TOPLEFT", 0, 0); o:SetSize(gridW, gridH)
    o:Show()
  else
    w.outline:Hide()
  end
  y = y + gridH + 10
  -- the guild's gold on a line of its own, then the game's deposit and withdraw boxes (where this client has them)
  local money, left = GB.Money(), GB.MoneyLeft()
  local line = money and ("Guild gold: " .. Panoply.Kit.Coins(money)) or ""
  if left and left >= 0 then line = line .. (line ~= "" and "    " or "") .. "You may take today: " .. Panoply.Kit.Coins(left) end
  w.money:SetText(line)
  w.money:ClearAllPoints(); w.money:SetPoint("TOPLEFT", w, "TOPLEFT", P, -y)
  w.money:SetWidth(winW - 2 * P)
  if line ~= "" then y = y + math.ceil(Skin.TextHeight(w.money, winW - 2 * P) or 14) + 8 end
  local dep, wd = GB.MoneyDialog("GUILDBANK_DEPOSIT"), GB.MoneyDialog("GUILDBANK_WITHDRAW")
  local bx = P
  for _, b in ipairs({ w.depositBtn, w.withdrawBtn }) do
    local on = (b == w.depositBtn and dep) or (b == w.withdrawBtn and wd)
    if on then
      local bw = Skin.FitButton(b, 90, 200)
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", w, "TOPLEFT", bx, -y)
      b:Show()
      bx = bx + bw + 6
    else b:Hide() end
  end
  if wd then w.withdrawBtn:SetEnabledLook(GB.CanWithdrawMoney()) end
  if dep or wd then y = y + 26 + 6 end
  w:SetSize(winW, y + 12)
  local guild = call("GetGuildInfo", "player")
  w.panoplyTitle:SetText(type(guild) == "string" and guild ~= "" and (guild .. "'s bank") or "Guild bank")
  w.panoplySubtitle:SetText(info and info.name or "")
  w.entries, w.tab = entries, cur
  Panoply:Fire("GUILDBANK_REFRESHED", cur)
end

-- bursts of the game's guild bank events become one redraw
function GB:RefreshSoon()
  if self.soon then return end
  self.soon = true
  C.After(0.1, function() GB.soon = false GB:Refresh() end)
end

-------------------------------------------------------------------------------
-- Opening and closing with the guild bank
-------------------------------------------------------------------------------
function GB:OnOpen()
  self.atBank = true
  if not self:Wanted() then return false end
  self.open = true
  GB.HideDefault()
  -- the game's own frame may only be made a moment later (it is loaded when first needed): it is moved away then too
  C.After(0, function() if GB.open then GB.HideDefault() end end)
  C.After(0.3, function() if GB.open then GB.HideDefault() end end)
  local w = self:Create()
  w:Show()
  call("QueryGuildBankTab", GB.Current())
  self:Refresh()
  if not Cats.GameFrames() then Bags:Open("bags") end
  return true
end
function GB:OnClose()
  self.atBank = false
  local was = self.open
  self.open = false
  GB.RestoreDefault()
  if self.window and self.window:IsShown() then self.window:Hide() end
  return was and true or false
end

-- the Bags page's switches (Panoply Suite's guild bank window; the game's own windows) take effect at once, also at a guild bank
function GB:ApplyFrames()
  if not self.atBank then return end
  if self:Wanted() then
    if not self.open then self:OnOpen() end
  elseif self.open then
    -- back to the game's own window without ending the visit
    self.keepOpen = true
    self.open = false
    GB.RestoreDefault()
    if self.window and self.window:IsShown() then self.window:Hide() end
    self.keepOpen = nil
  end
end

Panoply:On("GUILDBANKFRAME_OPENED", function() GB:OnOpen() end)
Panoply:On("GUILDBANKFRAME_CLOSED", function() GB:OnClose() end)
for _, ev in ipairs({ "GUILDBANKBAGSLOTS_CHANGED", "GUILDBANK_ITEM_LOCK_CHANGED", "GUILDBANK_UPDATE_TABS", "GUILDBANK_UPDATE_MONEY",
  "GUILDBANK_UPDATE_WITHDRAWMONEY" }) do
  Panoply:On(ev, function() if GB.open then GB:RefreshSoon() end end)
end
Panoply:On("GET_ITEM_INFO_RECEIVED", function() if GB.open then GB:RefreshSoon() end end)
