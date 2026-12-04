

-- Auctions: the ONE auction window, docked to the game's auction house, with three tabs: Sell (includes My auctions: undercut check,
-- Repost, Cancel), Buy (shopping lists) and History. Vendor is a 'Flip to vendor' filter of Buy.
-- How it docks:
--   Classic Era (AuctionFrame, big enough): our three tabs follow the game's own (Browse, Bids, Auctions), which are not touched or
--     reordered. Clicking ours hides the game's panels (Hide on plain frames, nothing protected) and shows ours in the same inside
--     area; clicking one of the game's tabs hides ours. The view switch sits just above the inside area, at its right.
--   WoW Forever (AuctionHouseFrame, whose own tabs are Buy / Sell / Auctions: ours would repeat their names), or an Era window too
--     small: ONE window docked to the right edge of the game's window when the screen has room, else (a 1024 wide screen) over the
--     game's window, opened with the auction house (setting "Open with the auctioneer") and closed with it, with the three tabs inside it and the view switch at the right of the tab row. Nothing is added to
--     the game's own tab row. Its close button hides it for this visit; the "Auction window" tab above the game's window
--     (Auctions.lua) shows it again.
-- A view registers itself with Host:AddPanel(key, label, tip, build, refresh) (Sell.lua, Buy.lua, Vendor.lua) or Panel:AddTab
-- (Shopping.lua, Cancelling.lua, History.lua: those get a message line under them). Nothing is sent to the auction house by a
-- tab, a switch or the filter.
-- UNVERIFIED in a real client: the Era window's inside size (the design assumes about 800 x 350 inside a window of about
-- 832 x 447; the numbers are from memory, not measured), that AuctionFrameTab<n> / AuctionFrameBrowse / AuctionFrameBid /
-- AuctionFrameAuctions are the names the 1.15.x window uses, that the Era header leaves room for the switch, and everything about
-- AuctionHouseFrame (nothing of it is touched).
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local Auc = Panoply.Auctions
local Host = { panels = {}, order = {}, tabs = {}, lastView = {} }
Auc.Host = Host
Host.MIN_W, Host.MIN_H = 760, 330      -- the smallest inside area the views are drawn for (Era)
Host.MAX_W, Host.MAX_H = 800, 350
Host.WIN_H = 390                       -- the docked window's inside height (room for My auctions and History)
Host.INSET = { l = 16, t = 70, r = 16, b = 38 }   -- inside the Era window: left, top, right, bottom (UNVERIFIED)
Host.GAME_PANELS = { "AuctionFrameBrowse", "AuctionFrameBid", "AuctionFrameAuctions" }
-- the three tabs and their views. A tab with two views has a small switch at the right of the tab row; Buy's "Flip to vendor" is
-- a filter: ticked, the Buy tab lists the auctions below the vendor price (Vendor.lua) instead of the search.
Host.TABS = {
  { key = "sell", label = "Sell", views = { "sell", "cancelling" },
    tip = "Post items from your bags, and your own auctions: the undercut check, Repost and Cancel." },
  -- Upgrades has its place here, a view of the Buy tab (it was a stray button under the list)
  { key = "buy", label = "Buy", views = { "buy", "shopping", "upgrades" }, filter = "vendor",
    tip = "Search the auction house, your shopping lists and the upgrades for this character. Flip to vendor lists auctions below the vendor price." },
  { key = "history", label = "History", views = { "history" }, tip = "The price history of the items you scanned." },
}
-- The Buy view is "Results": one control named Search on the screen (the search button), not two
Host.VIEW_LABEL = { sell = "Sell list", cancelling = "My auctions", buy = "Results", shopping = "Shopping lists", upgrades = "Upgrades" }
-- a view drawn in another view's room (Buy.lua draws its search results and the upgrades in one body)
Host.SAME_BODY = { upgrades = "buy" }
Host.VIEW_TIP = {
  sell = "Every item in your bags that can be posted, the best to post first. Click one to open its card.",
  cancelling = "Your auctions: which are undercut, Repost (cancel, then post again) and Cancel. One request per click.",
  buy = "Search the auction house: the results, cheapest first. One search per click.",
  upgrades = "Weapons and armor in the last scan that beat what this character wears, for its plan. Each has a Search button.",
  shopping = "Your shopping lists: one click searches one item.",
}
Host.SWITCH_GAP = 8                    -- room between two view buttons (tests/uirender.lua "buttons touch")
Host.FILTER_LABEL = "Flip to vendor"
Host.FILTER_TIP = "Shows the auctions listed for less than a vendor pays: buy one, then sell it to any vendor. Untick to search again."
Host.TAB_OF = {}
for _, t in ipairs(Host.TABS) do
  for _, v in ipairs(t.views) do Host.TAB_OF[v] = t.key end
  if t.filter then Host.TAB_OF[t.filter] = t.key end
end
local function tabDef(key) for _, t in ipairs(Host.TABS) do if t.key == key then return t end end end

-------------------------------------------------------------------------------
-- Small drawing helpers shared by the views
-------------------------------------------------------------------------------
local function colorOf(c) if type(c) == "string" then return Skin.colors[c] or Skin.colors.text end return c or Skin.colors.text end
-- One line of text at (x, y) under parent's TOPLEFT, `w` wide, cut with "..." when longer (Panel.Put). colour: a Skin.colors name.
function Host.Text(parent, x, y, w, size, color, role, justify)
  local fs = Skin.Text(parent, size, colorOf(color), nil, role)
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  if w then fs:SetWidth(w) end
  if fs.SetJustifyH then fs:SetJustifyH(justify or "LEFT") end
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  fs.cellW = w
  return fs
end
-- A text whose size steps down (to 9) until it fits maxW: money must never be cut short with "...".
function Host.Fit(fs, text, maxW, size, color, role)
  fs:SetText(text or "")
  local c = colorOf(color)
  for px = size, 9, -1 do
    Skin.Font(fs, px, c, nil, role)
    if not maxW or Skin.TextWidth(fs) <= maxW then break end
  end
end
-- A wrapped text whose size steps down (to 9) until it fits maxH (the height of its box).
function Host.FitPara(fs, text, maxH, size, color, role)
  fs:SetText(text or "")
  local c = colorOf(color)
  for px = size, 9, -1 do
    Skin.Font(fs, px, c, nil, role)
    if (fs:GetStringHeight() or 0) <= maxH then break end
  end
end
-- A heading (the item's name): one line; the size steps down to 11, and only then is it cut with "...".
function Host.FitName(fs, text, maxW, size)
  fs:SetText(text or "")
  for px = size, 11, -1 do
    Skin.Font(fs, px, Skin.colors.heading, nil, "head")
    if fs.SetShadowOffset then fs:SetShadowOffset(1, -1.5) end
    if not maxW or Skin.TextWidth(fs) <= maxW then return end
  end
  Skin.Ellipsize(fs, text or "", maxW)
end
-- The item's own game icon in a small rounded slot; the border carries the quality (uncommon and better). Never a stand-in
-- picture: an unknown item shows the game's question mark.
function Host.ItemSlot(parent, size)
  local s = CreateFrame("Frame", nil, parent)
  s:SetSize(size, size)
  s.bg, s.rim = Skin.Box(s, "S", { fill = Skin.colors.card, fillA = 1, line = Skin.colors.hairline })
  s.icon = s:CreateTexture(nil, "ARTWORK")
  s.icon:SetPoint("TOPLEFT", s, "TOPLEFT", 4, -4); s.icon:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -4, 4)
  -- item: the item's id or link. With it the picture comes from the shared helper (Core/CompatModules.lua Icons):
  -- the game's own "?" is not taken as a picture, and the slot is painted again when the game sends the item.
  function s:Set(icon, quality, item)
    self.panoplyItem = item
    if item then Panoply.Icons:Apply(self.icon, item, icon)
    else Panoply.Icons:Release(self.icon) self.icon:SetTexture(icon or 134400) end
    local c = (quality and quality >= 2) and C.QualityColor(quality) or Skin.colors.slotLine
    self.rim:SetVertexColor(c[1], c[2], c[3], 1)
  end
  -- 0.9.9.8.1, the hover rule (every item icon shows the item's own tooltip): the slot shows the GAME's tooltip of its item under
  -- the mouse, on every list that uses it (Prices, Upgrades, History, Sell, Buy, the deals). It takes the mouse's movement only:
  -- a click goes through to the row the slot sits on, and that row's own hover (its light) is kept while the mouse is on the slot.
  -- A client without that split (SetMouseClickEnabled) gets no hover on the slot: a slot that swallowed the row's click would be worse.
  if s.SetMouseClickEnabled and s.EnableMouse then
    s:EnableMouse(true)
    if s.SetMouseMotionEnabled then s:SetMouseMotionEnabled(true) end
    s:SetMouseClickEnabled(false)
    local function rowScript(self, name)
      local row = self:GetParent()
      local fn = row and row.GetScript and row:GetScript(name)
      if fn then fn(row) end
    end
    s:SetScript("OnEnter", function(self)
      rowScript(self, "OnEnter")
      if self.panoplyItem then Panoply.Icons:ShowItemTip(self, self.panoplyItem) end
    end)
    s:SetScript("OnLeave", function(self)
      rowScript(self, "OnLeave")
      Panoply.Icons:HideTip()
    end)
    s.panoplyItemHover = true
  end
  return s
end

-------------------------------------------------------------------------------
-- Views
-------------------------------------------------------------------------------
function Host:AddPanel(key, label, tip, build, refresh)
  self.panels[key] = { key = key, label = label, tip = tip, build = build, refresh = refresh }
  self.order[#self.order + 1] = key
end
-- A view registered through Panel:AddTab: a message line under it (what the last click did) and, in the docked window, a card
-- around it like the Sell and Buy cards (one look for every view).
function Host:AddLegacy(t)
  local Pn = Auc.Panel
  self:AddPanel(t.key, t.label, t.tip, function(body, W, H)
    local p = Host.panels[t.key]
    local pad = (H >= Host.WIN_H) and 10 or 0
    local box = body
    if pad > 0 then
      box = Skin.Card(body)
      box:SetSize(W - 2 * pad, H - 2 * pad); box:SetPoint("TOPLEFT", body, "TOPLEFT", pad, -pad)
    end
    local ix, iy = pad > 0 and 12 or 0, pad > 0 and 10 or 0
    local iw, ih = W - 2 * pad - 2 * ix, H - 2 * pad - 2 * iy - Pn.STATUS_H
    local st = Skin.Text(box, 11, Skin.colors.inkSoft)
    st:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", ix, iy)
    st:SetWidth(iw)
    if st.SetJustifyH then st:SetJustifyH("LEFT") end
    if st.SetWordWrap then st:SetWordWrap(false) end
    st.cellW = iw
    p.status = st
    local inner = CreateFrame("Frame", nil, box)
    inner:SetPoint("TOPLEFT", box, "TOPLEFT", ix, -iy)
    inner:SetSize(iw, ih)
    p.inner = inner
    if t.build then t.build(inner, iw, ih) end
  end, function()
    local p = Host.panels[t.key]
    if t.refresh then t.refresh(p.inner or p.body) end
  end)
  self.panels[t.key].say = function(text, bad)
    local st = Host.panels[t.key].status
    if not st then return end
    st:SetText(text or "")
    local c = bad and Skin.colors.warn or Skin.colors.inkSoft
    st:SetTextColor(c[1], c[2], c[3], 1)
  end
end
-- the views Panel.lua held until this file loaded (Shopping.lua loads before it)
for _, t in ipairs(Auc.Panel and Auc.Panel.queue or {}) do Host:AddLegacy(t) end
if Auc.Panel then Auc.Panel.queue = {} end

-- A message from the view on screen (what the last click did, why it did nothing).
function Host:Say(text, bad)
  local p = self.current and self.panels[self.current]
  if p and p.say then p.say(text or "", bad) end
end

local function gameTabs()
  local out = {}
  for i = 1, 20 do
    local t = _G["AuctionFrameTab" .. i]
    if not t then break end
    out[#out + 1] = t
  end
  return out
end

-- Decide once how the window is shown: "embedded" in the game's own Era window, or "window" (docked beside the game's).
function Host:Setup()
  if self.ready then return self.ready end
  local ah = Auc.Frame()
  if not ah then return nil end
  self.ah = ah
  local era = _G.AuctionFrame ~= nil and ah == _G.AuctionFrame
  local gt = era and gameTabs() or {}
  local w, h = ah:GetWidth() or 0, ah:GetHeight() or 0
  local I = Host.INSET
  self.gameTabs = gt
  if era and #gt > 0 and w >= Host.MIN_W + I.l + I.r and h >= Host.MIN_H + I.t + I.b then
    self.mode = "embedded"
    self.W = math.min(Host.MAX_W, w - I.l - I.r)
    self.H = math.min(Host.MAX_H, h - I.t - I.b)
    self.ready = self.mode
    self:BuildTabs(gt)
  else
    self.mode = "window"
    self.W, self.H = Host.MAX_W, Host.WIN_H
    self.why = era and (#gt == 0 and "the game's tab strip was not found" or "the auction window is too small for the tabs") or nil
    self.ready = self.mode
    self:BuildShell()               -- its three tabs are inside it
  end
  return self.ready
end

-- Era: our three tab buttons, hung after the game's own tabs, drawn in skin v3.
function Host:BuildTabs(gt)
  local ah = self.ah
  local last = gt[#gt]
  for i, t in ipairs(Host.TABS) do
    local b = Skin.Tab(ah, t.label, 96, function() Host:SelectTab(t.key) end, t.label, t.tip)
    -- a small hearthstone dot before the word (a flat brass dot: no glow)
    local dot = b:CreateTexture(nil, "OVERLAY")
    dot:SetSize(6, 6)
    Skin.Round(dot, 3, Skin.TEX.RFill)
    dot:SetVertexColor(Skin.colors.accent[1], Skin.colors.accent[2], Skin.colors.accent[3], 1)
    dot:SetPoint("LEFT", b, "LEFT", 12, 0)
    b.label:ClearAllPoints(); b.label:SetPoint("CENTER", b, "CENTER", 7, 0)
    b:SetWidth(math.max(96, b:NeedWidth() + 18))
    if i == 1 then
      if last then b:SetPoint("TOPLEFT", last, "TOPRIGHT", 10, 0) else b:SetPoint("TOPLEFT", ah, "BOTTOMLEFT", 14, 0) end
    else
      b:SetPoint("LEFT", self.tabs[Host.TABS[i - 1].key], "RIGHT", 4, 0)
    end
    self.tabs[t.key] = b
  end
  -- the game's own tab being clicked puts ours away
  for _, t in ipairs(gt) do
    if t.HookScript then t:HookScript("OnClick", function() Host:Deselect() end) end
  end
  if _G.hooksecurefunc and _G.AuctionFrameTab_OnClick and not self.hooked then
    self.hooked = true
    pcall(_G.hooksecurefunc, "AuctionFrameTab_OnClick", function() Host:Deselect() end)
  end
end

-- The view switch of each tab with more than one view: a button per view (the one on screen selected) and, on Buy, the Flip to
-- vendor filter; laid out right to left. Secondary look: the screen's one main action is the brass button inside the view.
function Host:BuildSwitch(parent)
  self.switch, self.viewButtons = {}, {}
  for _, t in ipairs(Host.TABS) do
    if #t.views > 1 or t.filter then
      local sw = CreateFrame("Frame", nil, parent)
      sw:SetSize(10, 26)
      local x = 0
      if t.filter then
        local key = t.filter
        local ck = Skin.Check(sw, Host.FILTER_LABEL, { get = function() return Host.current == key end,
          set = function(v) Host.filterWant = v and true or false end }, function() Host:SetFilter(Host.filterWant) end, Host.FILTER_TIP)
        local full = math.ceil(ck:FitLabel())        -- the box, the gap and the words (Skin.Check)
        ck:SetPoint("LEFT", sw, "RIGHT", -full, 0)
        x = full + 14
        sw.filter = ck
        self.viewButtons[key] = ck
      end
      for i = #t.views, 1, -1 do
        local v = t.views[i]
        local b = Skin.Button(sw, Host.VIEW_LABEL[v] or v, 80, 24, function() Host:Select(v) end, Host.VIEW_LABEL[v], Host.VIEW_TIP[v])
        local bw = Skin.FitButton(b, 84)
        b:SetPoint("RIGHT", sw, "RIGHT", -x, 0)
        x = x + bw + Host.SWITCH_GAP
        self.viewButtons[v] = b
      end
      sw:SetWidth(x)
      sw.tab = t.key
      sw:Hide()
      self.switch[t.key] = sw
    end
  end
end

-- The room the views live in: the inside area of the game's Era window, or the docked window.
function Host:BuildShell()
  if self.shell then return self.shell end
  local W, H = self.W, self.H
  local shell
  if self.mode == "embedded" then
    local I = Host.INSET
    shell = CreateFrame("Frame", "PanoplySuiteAuctionArea", self.ah)
    shell:SetSize(W, H)
    shell:SetPoint("TOPLEFT", self.ah, "TOPLEFT", I.l, -I.t)
    if shell.SetFrameLevel and self.ah.GetFrameLevel then shell:SetFrameLevel((C.pc(self.ah.GetFrameLevel, self.ah) or 1) + 20) end
    shell:EnableMouse(true)           -- the game's panels under it never see these clicks
    local fill = Skin.Box(shell, "L", { fill = Skin.colors.panel, fillA = 1, line = Skin.colors.trim })
    shell.panoplyBg = fill
    self.body = shell
    self:BuildSwitch(shell)
    for _, sw in pairs(self.switch) do sw:SetPoint("BOTTOMRIGHT", shell, "TOPRIGHT", 0, 6) end
  else
    local sub = self.why and ("Opened here because " .. self.why .. ".") or "Sell, buy and price history. Every post, purchase and cancel is one click."
    shell = Skin.Window("PanoplySuiteAuctionHost", W + 28, H + 112, "Auction window", sub, "HIGH", "Vendor")
    Panoply.Windows:Leave(shell)       -- it sits beside the game's auction window: Window size leaves it at its own size
    Panoply.Windows:OwnPlace(shell)    -- and it is not moved beside the main window either
    -- The layout checker holds this window to its stricter rules (tests/uirender.lua):
    -- no buttons touching, a heading over every table, no button that repeats a tab's word
    shell.panoplyStrictLayout = true
    local top = (shell.panoplyHeaderBottom or 50) + 8
    local x = 14
    shell.tabButtons = {}
    for _, t in ipairs(Host.TABS) do
      local b = Panoply.Kit.TextTab(shell, t.label, 96, function() Host:SelectTab(t.key) end, t.label, t.tip)
      b:SetWidth(math.max(96, b:NeedWidth() + 14))
      b:SetPoint("TOPLEFT", shell, "TOPLEFT", x, -top)
      x = x + b:GetWidth() + 6
      shell.tabButtons[t.key] = b
      self.tabs[t.key] = b
    end
    local body = CreateFrame("Frame", nil, shell)
    body:SetSize(W, H)
    body:SetPoint("TOPLEFT", shell, "TOPLEFT", 14, -(top + 38))
    self.body = body
    self:BuildSwitch(shell)
    for _, sw in pairs(self.switch) do sw:SetPoint("TOPRIGHT", shell, "TOPRIGHT", -14, -(top + 2)) end
  end
  shell:Hide()
  self.shell = shell
  if Auc.Panel then Auc.Panel.frame = shell end      -- callers that still ask for the old window's frame (Engine/Plans.lua)
  for _, key in ipairs(self.order) do
    local p = self.panels[key]
    local vb = CreateFrame("Frame", nil, self.body)
    vb:SetPoint("TOPLEFT", self.body, "TOPLEFT", 0, 0)
    vb:SetSize(W, H)
    vb:Hide()
    p.body = vb
    if p.build then p.build(vb, W, H, Host) end
  end
  return shell
end

-- Show one view (sell, cancelling, buy, shopping, vendor, history). Sends nothing to the auction house.
function Host:Select(key)
  local tab = Host.TAB_OF[key]
  if not tab or not self:Setup() or not self.panels[key] then return end
  local shell = self:BuildShell()
  if self.mode == "embedded" then
    for _, n in ipairs(Host.GAME_PANELS) do
      local f = _G[n]
      if f and f.Hide then pcall(f.Hide, f) end
    end
    for _, t in ipairs(self.gameTabs) do
      if _G.PanelTemplates_DeselectTab then pcall(_G.PanelTemplates_DeselectTab, t) end
    end
  end
  if self.mode == "window" and not shell:IsShown() then self:Place() end      -- beside, or over the game's window
  shell:Show()
  self.current, self.tab = key, tab
  self.lastView[tab] = key
  if Auc.Panel then Auc.Panel.current = key end     -- (Engine/Plans.lua and older callers read the Panel's current view)
  local show = Host.SAME_BODY[key] or key
  for k, p in pairs(self.panels) do
    if p.body then if k == show then p.body:Show() else p.body:Hide() end end
  end
  for k, b in pairs(self.tabs) do b:SetActive(k == tab) end
  self:PaintSwitch()
  self:Say("")
  self:Refresh()
end
-- A tab button: the tab's last view (its first the first time).
function Host:SelectTab(tab)
  local t = tabDef(tab)
  if t then self:Select(self.lastView[tab] or t.views[1]) end
end
-- Buy's Flip to vendor filter: on lists the auctions below the vendor price; off goes back to the Buy view shown before.
function Host:SetFilter(on)
  local t = tabDef("buy")
  if on then self:Select(t.filter) else self:Select(self.lastBuyView or t.views[1]) end
end
function Host:PaintSwitch()
  for tab, sw in pairs(self.switch or {}) do
    if tab == self.tab then sw:Show() else sw:Hide() end
    for _, v in ipairs(tabDef(tab).views) do
      local b = self.viewButtons[v]
      if b then b:SetSelected(self.current == v) end
    end
    if sw.filter then sw.filter:Refresh() end
  end
  if self.tab == "buy" and self.current ~= "vendor" then self.lastBuyView = self.current end
end

-- Where the docked window goes each time it opens: its left edge on the game window's right edge when the screen
-- has room for it there; else over the game's window, its top left on the game window's top left (moved left only as far as
-- keeps it on screen), drawn above it. The scan strip above the game's window stays in sight either way.
-- UNVERIFIED in a real client: the size and place of WoW Forever's auction window (so whether a given screen has room).
Host.GAP = 8
function Host:Place()
  local shell, ah, ui = self.shell, self.ah, _G.UIParent
  if not (shell and self.mode == "window" and ah and ui and ui.GetWidth) then return end
  local sw, screenW = shell:GetWidth() or 0, ui:GetWidth() or 0
  local left = ah.GetLeft and C.pc(ah.GetLeft, ah)
  local right = ah.GetRight and C.pc(ah.GetRight, ah)
  shell:ClearAllPoints()
  if right and right + Host.GAP + sw <= screenW then
    shell:SetPoint("TOPLEFT", ah, "TOPRIGHT", Host.GAP, 0)
    self.placed = "beside"
  else
    local dx = (left and left + sw > screenW) and (screenW - (left + sw)) or 0
    shell:SetPoint("TOPLEFT", ah, "TOPLEFT", dx, 0)
    self.placed = "over"
    if shell.SetFrameLevel and ah.GetFrameLevel then shell:SetFrameLevel((C.pc(ah.GetFrameLevel, ah) or 1) + 40) end
  end
  -- over the game's window the fill is solid (skin v3's panel is 97%: the game's own words showed through, faintly); beside it, as
  -- every other window
  local bg, c = shell.panoplyBg, Skin.colors.panel
  if bg and bg.SetVertexColor and c then bg:SetVertexColor(c[1], c[2], c[3], self.placed == "over" and 1 or Skin.ALPHA.panel) end
  return self.placed
end
-- The docked window: open (on a view, else the last one, else Sell), close, toggle. Nothing is sent.
function Host:Open(key)
  if not self:Setup() then return end
  self:Select((key and Host.TAB_OF[key] and key) or self.current or self.lastOpen or "sell")
end
function Host:Close()
  if not self.shell then return end
  if self.current then self.lastOpen = self.current end
  if self.mode == "embedded" then self:Deselect() else self.shell:Hide() self.current = nil end
end
function Host:Toggle()
  if self.shell and self.shell:IsShown() then self:Close() else self:Open() end
end
function Host:IsOpen() return self.shell ~= nil and self.shell:IsShown() and true or false end

-- The module was switched off (Settings > Modules): no tabs, no window. Switching it on shows the Era tabs again.
function Host:SetEnabled(on)
  if self.mode == "embedded" then for _, b in pairs(self.tabs) do if on then b:Show() else b:Hide() end end end
  if not on and self.shell then self.shell:Hide() self.current = nil end
end

-- Put our views away (the game's tab was clicked, or the auction house closed).
function Host:Deselect()
  if not self.shell then return end
  if self.mode == "embedded" then
    self.shell:Hide()
    if self.current then self.lastOpen = self.current end
    self.current = nil
    for _, b in pairs(self.tabs) do b:SetActive(false) end
  end
end

function Host:Refresh()
  local p = self.current and self.panels[self.current]
  local room = p and self.panels[Host.SAME_BODY[self.current] or self.current]
  if p and p.refresh and self.shell and self.shell:IsShown() then p.refresh(room and room.body or p.body, Host) end
end

-- The data under a view changed (an answer came back, a post went out, a scan finished, the owned list arrived ...).
for _, ev in ipairs({ "AUCTION_TRADE_SEARCH", "AUCTION_TRADE_OWNED", "AUCTION_TRADE_STATE", "AUCTION_TRADE_POSTED", "AUCTION_TRADE_BUY", "AUCTION_SCAN_DONE" }) do
  Panoply:Listen(ev, function() Host:Refresh() end)
end
Panoply:On("AUCTION_HOUSE_CLOSED", function()
  if Host.current then Host.lastOpen = Host.current end
  Host:Deselect()
  if Host.shell and Host.mode == "window" then Host.shell:Hide() end
  Host.current = nil
end)
Panoply:On("AUCTION_HOUSE_SHOW", function() if Host.mode == "embedded" then Host:Deselect() end end)
