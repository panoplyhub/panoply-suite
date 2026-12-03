-- Auctions: Buy's "Flip to vendor" filter (a filter of the Buy tab, Host.lua).
-- After a scan: every live auction whose BUYOUT is below what a vendor pays for the same items, so the player can buy it
-- and sell it to a vendor at a profit. Profit = vendor price x count - buyout (a vendor sale has no auction house cut).
-- Auctions with only a bid are never listed (a bid can be outbid); items the game gives no vendor price for are never listed.
-- The list is what the last scan kept (Auctions.lua, Auc.deals: replaced by every scan, capped).
-- The last scan's deals are saved (Auctions.lua, Auc.SavedDeals), so after a reload or on another character the tab
-- still lists them, marked as the last scan's. A saved deal has no position in the game's list, so it is never bought: Buy
-- (the button reads "Scan to buy") refuses and asks for a new scan; nothing is sent. The empty states say which of these it is:
-- no scan yet, a scan with no auction below the vendor price, deals that are all under the "Hide deals under" amount, deals
-- that are all bought, or a scan that could not be compared with vendor prices.
-- Nothing here scans or buys by itself: the game window's own Scan button fills the list. Buying is two clicks, one purchase
-- per click: Buy selects the row, Confirm buy re-checks that the auction at that position is still the same item, count and
-- buyout, and only then sends ONE purchase (Trade.lua T:BuyClick / T:ConfirmBuy). A bought row leaves the list; the list is
-- never refilled without a scan.
-- "Hide deals under" (default 10 copper, setting auctionHideUnder) keeps tiny profits out of the list and the total.
-- UNVERIFIED in a real client: that a position in the game's list stays valid between the scan and the purchase (the re-check
-- refuses when it does not), the Forever commodity quote flow, and that the scan can read every auction's owner and buyout.
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local P = Panoply.Prices
local Auc = Panoply.Auctions
local T, V, Host = Auc.Trade, Auc.Verdict, Auc.Host
local D = {}
Auc.Vendor = D
D.ROW_H = 30
D.MAIL = "Bought items arrive by mail: buy, then the mailbox, then any vendor."
D.IDLE = "One click, one auction: Buy, then Confirm buy."
D.IDLE_SAVED = "This list is from your last scan. Scan again to buy."
D.RESCAN = "Scan again before buying: this list is from your last scan."
D.WHY = {
  stale = "That auction has changed. Scan again.", yours = "That is your own auction.", ["not armed"] = "Click Buy first.",
  busy = "A request is still on its way.", refused = "That click could not send the purchase.",
  ["not available"] = "This client cannot buy that here.", ["server busy"] = "The auction house says wait a moment, then click again.",
  ["no auction house API"] = "This client has no auction house to buy from.",
}
local function money(c) return T.MoneyText(math.floor((c or 0) + 0.5)) end
local function tint(fs, name) local c = Skin.colors[name] or Skin.colors.text fs:SetTextColor(c[1], c[2], c[3], 1) end

-- Deals under this profit (copper) are hidden.
function D.HideUnder()
  local c = T.ParseMoney(Panoply.db and Panoply.db.auctionHideUnder or "10c")
  return c or 10
end

-- The deals to show: this session's scan, else the ones saved from the last scan of this realm + faction.
function D.Deals()
  return Auc.deals or (Auc.SavedDeals and Auc.SavedDeals()) or nil
end
-- The rows to show, best profit first, the hidden count, the total profit of the rows shown, and the scan record.
function D.Rows()
  local deals = D.Deals()
  if not deals then return nil, 0, 0, nil end
  local hide, rows, hidden, total = D.HideUnder(), {}, 0, 0
  for _, d in ipairs(deals.rows) do
    if not d.bought then
      if d.profit >= hide then rows[#rows + 1] = d total = total + d.profit else hidden = hidden + 1 end
    end
  end
  table.sort(rows, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end return (a.index or 0) < (b.index or 0) end)
  return rows, hidden, total, deals
end

function D.Say(text, bad)
  local ui = D.ui
  if not ui then return end
  if (text or "") == "" then
    local deals = D.Deals()
    text, bad = (deals and deals.saved and #deals.rows > 0) and D.IDLE_SAVED or D.IDLE, false
  end
  ui.note:SetText(text)
  tint(ui.note, bad and "warn" or "inkSoft")
end

-- 1b: the game's item key for a deal row (nil when this client has no MakeItemKey). A random-suffix item's key keeps its suffix
-- (Prices.ItemKey "id:suffix"); item level 0 = the item's own (UNVERIFIED in the game).
function D.MakeKey(d)
  local CAH = _G.C_AuctionHouse
  if not (type(CAH) == "table" and CAH.MakeItemKey and d and d.id) then return nil end
  local suffix = type(d.key) == "string" and tonumber(d.key:match("^%d+:(%-?%d+)$")) or nil
  local ok, k
  if suffix then ok, k = pcall(CAH.MakeItemKey, d.id, 0, suffix) else ok, k = pcall(CAH.MakeItemKey, d.id) end
  return (ok and type(k) == "table") and k or nil
end

function D.RowClick(d)
  if not d then return end
  -- A deal saved from the last scan has no position in the game's list any more: nothing is sent, the player scans again
  if d.saved then D.Say(D.RESCAN, true) D.Refresh() return end
  local modern = T.Kind() == "modern"
  local cur = T.buy
  local confirming = cur and cur.row == d and (cur.state == "armed" or cur.state == "quoted")
  local ok, why
  if confirming then
    ok, why = T.Click(function() return T:ConfirmBuy(d) end)
    if ok then
      local qty = (cur and cur.qty) or d.count
      local paid = (cur and cur.quote and cur.quote.total) or d.buyout
      D.Say(("Bought %d x %s for %s. Collect it from the mailbox, then sell it to any vendor for %s."):format(qty, d.name or "item", money(paid), money(d.vendor * qty)))
      -- the saved list loses the bought auction too, so it is not shown again after a reload
      if Auc.SaveDeals and Auc.deals then pcall(Auc.SaveDeals, Auc.deals) end
    else
      D.Say(D.WHY[why] or tostring(why), true)
      if why == "stale" then d.stale = true end
    end
  else
    if modern then
      d.limitFor = function(qty) return d.vendor * qty - 1 end         -- the game's price must still be under the vendor value
      -- A weapon, a piece of armor or any other item that is not a commodity is bought as ONE auction, as on
      -- the Buy tab (T:ItemBuyClick: click 1 sends one search for the item, click 2 one PlaceBid). A full scan's rows carry no item
      -- key (C_AuctionHouse.GetReplicateItemInfo names none), so the key is made from the item: MakeItemKey(itemID[, 0, suffix])
      -- (tests/clientapi/api_forever.txt). UNVERIFIED in the game: that such a key finds the item's auctions (a random-suffix item
      -- "of the Bear" carries its suffix from the link), and that the cheapest one the game answers is still under the vendor price
      -- (limitFor stops it when not).
      if not d.itemKey then d.itemKey = D.MakeKey(d) end
      d.isItem = T.IsItemRow(d) == true or nil
    end
    ok, why = T.Click(function() return T:BuyClick(d, modern and d.count or nil) end)
    if ok then D.Say(modern and "Asking the game for a price..." or "Check the profit, then click Confirm buy.")
    else D.Say(D.WHY[why] or Auc.Shopping.WHY[why] or tostring(why), true) end
  end
  D.Refresh()
end

-------------------------------------------------------------------------------
-- The screen
-------------------------------------------------------------------------------
-- columns are laid out from the right edge: x and width of each, for a row IW - 12 wide (the item name takes what is left)
local function columns(rowW)
  local c, x = {}, rowW - 2
  -- The gaps before the money columns and the button widened (4 to 8 or 12), so two figures are never closer than the
  -- layout checker's column gap (16 px); the item name gives the room
  x = x - 110; c.buy = { x, 110 }   -- "Confirm buy" / "Scan to buy" with room on both sides (tests/uirender.lua)
  -- The profit column is 8 wider (the item name 8 narrower), so a profit in gold, silver and copper is not cut at 1.3x text
  -- The profit column 10 wider (from the item name), so "+26g 91s 20c" fits with the font's rounding to spare
  x = x - 12 - 114; c.profit = { x, 114 }
  -- No price-age column (every deal is from the one scan whose age heads the list: "Last scan 10 minutes ago"); its room
  -- goes to the item name, so "Heavy Grinding Stone" shows whole
  x = x - 8 - 100; c.vendor = { x, 100 }
  x = x - 12 - 96; c.buyout = { x, 96 }
  -- The row button names its count, "Buy 5": no Count column, the button says it; its room goes to the item name
  c.name = { 34, x - 12 - 34 }
  return c
end
local COL
local function build(body, W, H)
  local ui = {}
  D.ui = ui
  local U = Host
  local PAD = 10
  local card = Skin.Card(body)
  card:SetSize(W - 2 * PAD, H - 2 * PAD); card:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -PAD)
  ui.card = card
  local IW = W - 2 * PAD - 20
  COL = columns(IW - 12)
  ui.title = Skin.Heading(card, 15, "Auctions below the vendor price")
  ui.title:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10); ui.title:SetWidth(IW - 220)
  if ui.title.SetWordWrap then ui.title:SetWordWrap(false) end
  ui.lastL = U.Text(card, 0, 0, 80, 11, "inkSoft", nil, "RIGHT")
  ui.lastL:ClearAllPoints(); ui.lastL:SetPoint("TOPRIGHT", card, "TOPRIGHT", -150, -13)
  ui.lastL:SetText("Last scan")
  ui.last = U.Text(card, 0, 0, 140, 11, "done", "semi", "RIGHT")
  ui.last:ClearAllPoints(); ui.last:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -13)
  ui.sum = U.Text(card, 12, -36, IW - 4, 11, "inkSoft")
  -- the mail notice: always shown, not only the first time
  ui.mail = CreateFrame("Frame", nil, card)
  ui.mail:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -58); ui.mail:SetSize(IW, 26)
  ui.mail.bg, ui.mail.rim = Skin.Box(ui.mail, "S", { fill = Skin.colors.accent, fillA = 0.14, line = Skin.colors.accent, lineA = 0.55 })
  ui.mail.text = U.Text(ui.mail, 10, -4, IW - 20, 11, "text")
  ui.mail.text:SetText(D.MAIL)
  -- headers
  local hy = -92
  local heads = { name = "ITEM", buyout = "BUYOUT", vendor = "VENDOR PAYS", profit = "PROFIT v" }
  for k, text in pairs(heads) do
    local c = COL[k]
    local fs = U.Text(card, 10 + c[1], hy, c[2], 10, k == "profit" and "highlight" or "inkSoft", "label", k == "name" and "LEFT" or "RIGHT")
    fs:SetText(text)
  end
  local ly = hy - 20
  -- The list stops above the note in the footer (two lines, 16 to 48 from the bottom): a full list ran under it
  local listH = H - 2 * PAD - (-ly) - 52
  ui.list = Auc.Panel.List(card, IW, listH, D.ROW_H, function(parent)
    local r = Auc.Panel.Row(parent)
    r.slot = U.ItemSlot(r, 24)
    r.slot:SetPoint("LEFT", r, "LEFT", 4, 0)
    r.name = U.Text(r, COL.name[1], -5, COL.name[2], 12, "text", "semi")
    r.buyout = U.Text(r, COL.buyout[1], -5, COL.buyout[2], 12, "text", nil, "RIGHT")
    r.vendor = U.Text(r, COL.vendor[1], -5, COL.vendor[2], 12, "text", nil, "RIGHT")
    r.profit = U.Text(r, COL.profit[1], -5, COL.profit[2], 12, "done", "semi", "RIGHT")
    r.buy = Skin.Button(r, "Buy 1", COL.buy[2], 24, function(self) D.RowClick(self:GetParent().item) end, "Buy",
      "Buy: select this auction (the button says how many it holds). Confirm buy: re-check it and buy it. Two clicks, one purchase.")
    r.buy:SetPoint("LEFT", r, "LEFT", COL.buy[1], 0)
    return r
  end)
  ui.list.sf:SetPoint("TOPLEFT", card, "TOPLEFT", 10, ly)
  -- empty states
  ui.emptyHead = Skin.Heading(card, 14, "")
  ui.emptyHead:SetPoint("TOPLEFT", card, "TOPLEFT", 20, ly - 14); ui.emptyHead:SetWidth(IW - 20)
  if ui.emptyHead.SetWordWrap then ui.emptyHead:SetWordWrap(false) end
  ui.emptyText = U.Text(card, 20, ly - 44, IW - 40, 12, "inkSoft")
  if ui.emptyText.SetWordWrap then ui.emptyText:SetWordWrap(true) end
  ui.emptyText:SetHeight(60)
  -- the footer: Hide deals under
  ui.hideL = U.Text(card, 0, 0, 128, 11, "inkSoft")   -- 8 wider (the font's rounding: tests/uirender.lua no room)
  ui.hideL:ClearAllPoints(); ui.hideL:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 14)
  ui.hideL:SetText("Hide deals under")
  ui.hide = Auc.Panel.PlainBox(card, 84, 26, "10c", function(self, user) if user then D.SetHide(self:GetText()) end end)
  ui.hide:SetPoint("LEFT", ui.hideL, "RIGHT", 8, 0)
  Auc.Panel.SetBox(ui.hide, T.MoneyText(D.HideUnder()))
  ui.hidden = U.Text(card, 0, 0, 190, 11, "inkSoft")
  ui.hidden:ClearAllPoints(); ui.hidden:SetPoint("LEFT", ui.hide, "RIGHT", 10, 0)
  ui.note = U.Text(card, 0, 0, 262, 10, "inkSoft", nil, "RIGHT")
  ui.note:ClearAllPoints(); ui.note:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 16)
  if ui.note.SetWordWrap then ui.note:SetWordWrap(true) end
  ui.note:SetHeight(32)
  D.Say("")
end

-- The box accepts the money form ("10c", "1s"); anything else leaves the setting as it was.
function D.SetHide(text)
  local c = T.ParseMoney(text or "")
  if not c then D.Say("Type an amount like 10c or 1s.", true) return end
  Panoply:SetOption("auctionHideUnder", T.MoneyText(c))
  D.Say("")
  D.Refresh()
end

-- Launch fix: most rows read "item 2072" with a red ? for good. A deal keeps the name
-- and icon the game had when the scan read it, and an item the game had not loaded then was never asked for again. Now a row with
-- no name or icon asks the game for the item (Classic and WoW Forever: C.ItemInfo, then C_Item.RequestLoadItemDataByID where the
-- client has it), and the list is drawn again when the game sends it (GET_ITEM_INFO_RECEIVED / ITEM_DATA_LOAD_RESULT, below).
-- "item <id>" shows only until then. Same pattern as ProfWindow.lua's PW.waiting.
D.waiting = {}
-- A picture that is the game's own "?" is not a picture (Panoply.Icons, Core/CompatModules.lua), and the
-- picture no longer waits for the item's full information: the game can give it by item id at once.
function D.Resolve(d)
  local I = Panoply.Icons
  if I.IsUnknown(d.icon) then d.icon = nil end
  if d.name and d.icon then return true end
  local ii = C.ItemInfo(d.id)
  if ii then
    d.name, d.quality = d.name or ii.name, d.quality or ii.quality
  end
  d.icon = d.icon or I:Item(d.link or d.id)
  if d.name and d.icon then return true end
  if d.id and not D.waiting[d.id] then
    D.waiting[d.id] = true
    I:Ask(d.id)          -- once per item until the game answers (the shared helper keeps count, so no screen asks twice)
  end
  return false
end
function D.OnItemInfo(id, ok)
  id = tonumber(id)
  if not (id and D.waiting[id]) then return end
  D.waiting[id] = nil
  if ok == false then return end   -- "no such item" for now: the row keeps its placeholder, and asks again when it is drawn again
  D.Refresh()
end
Panoply:On("GET_ITEM_INFO_RECEIVED", function(_, id, ok) D.OnItemInfo(id, ok) end)
Panoply:On("ITEM_DATA_LOAD_RESULT", function(_, id, ok) D.OnItemInfo(id, ok) end)


-- The resting label is the auction's count ("Buy 5"); Scan to buy / Asking... / Confirm buy are its other states
function D.BuyLabel(d) return "Buy " .. Auc.Commas(d.count or 1) end
local function fillRow(r, d)
  r.item = d
  D.Resolve(d)
  r.slot:Set(d.icon, d.quality, d.link or d.id)
  Auc.Panel.Put(r.name, d.name or ("item " .. tostring(d.id)))
  local cur = T.buy
  local mine = cur and cur.row == d
  local paid = d.buyout
  if mine and cur.quote then paid = cur.quote.total end
  local profit = d.vendor * d.count - paid
  Auc.Panel.PutMoney(r.buyout, money((mine and cur.quote) and paid or d.buyout))     -- whole, never cut
  Auc.Panel.PutMoney(r.vendor, money(d.vendor * d.count))
  Auc.Panel.PutMoney(r.profit, V.Signed(profit)); tint(r.profit, profit > 0 and "done" or "loss")
  local armed = mine and (cur.state == "armed" or cur.state == "quoted")
  r.buy.label:SetText(d.saved and "Scan to buy" or (mine and cur.state == "asking") and "Asking..." or armed and "Confirm buy" or D.BuyLabel(d))
  r.buy:SetSelected(armed and true or false)
  r.buy:SetEnabledLook(not (T:Busy() or (mine and cur.state == "asking")))
  r:SetSelected(armed and true or false)
end

-- The words of the empty list: the heading, the text and which state it is. `deals` is the scan record (nil: no scan
-- yet), `hidden` the deals the "Hide deals under" amount hides. The scan's own counts (deals.stats, Auctions.lua) tell an auction
-- house with nothing below the vendor price from deals that are hidden or bought, and from a scan that could not be checked.
function D.Empty(deals, hidden)
  if not deals then
    return "Scan first", "Panoply Suite needs a scan to know what is for sale. Click the Scan button on the auction window. Nothing is scanned or bought by itself.", "none"
  end
  local st = deals.stats
  if hidden > 0 then
    return "Only small deals in the last scan",
      ("%d auction%s under the vendor price %s hidden: the profit is under %s. Lower \"Hide deals under\" to see %s."):format(hidden, hidden == 1 and "" or "s",
        hidden == 1 and "is" or "are", money(D.HideUnder()), hidden == 1 and "it" or "them"), "small"
  end
  if (st and st.below > 0) or (not st and #deals.rows > 0) then
    return "No deals left", "The deals of the last scan are bought. Scan again later: prices change all day.", "bought"
  end
  if st then
    -- every auction with a buyout had no vendor price or could not be read: nothing was compared, so "no deals" would be a guess
    local listed = st.read - st.bidOnly
    if (listed > 0 and st.noVendor + st.errors >= listed) or (st.read == 0 and st.errors > 0) then
      return "The last scan could not be checked",
        "Panoply Suite could not compare the last scan with vendor prices, so it cannot say there are no deals. Scan again later.", "unchecked"
    end
  end
  local read = (st and st.read > 0) and ("The last scan read %s auction%s: none"):format(Auc.Commas(st.read), st.read == 1 and "" or "s") or "In the last scan no auction"
  return "No deals in the last scan",
    read .. " is listed for less than a vendor pays. This auction house is priced at or above the vendor price. Deals go fast: scan again later.", "priced"
end

function D.Refresh()
  local ui = D.ui
  if not ui then return end
  local rows, hidden, total, deals = D.Rows()
  local list = rows or {}
  ui.list:Set(list, fillRow)
  -- the resting note follows the list (a saved list says so), and "scan again" goes once a scan has replaced the saved list
  local note = ui.note:GetText()
  if note == D.IDLE or note == D.IDLE_SAVED or (note == D.RESCAN and not (deals and deals.saved)) then D.Say("") end
  -- last scan
  if deals then
    local age = math.max(0, P.Now() - deals.t)
    ui.last:SetText(V.Ago(age) .. (age > P.OLD and " (old)" or ""))
    tint(ui.last, age > P.OLD and "warn" or (age < P.DAY and "done" or "text"))
  else
    ui.last:SetText("never"); tint(ui.last, "warn")
  end
  -- the line above the list
  if #list > 0 then
    if deals.saved then
      ui.sum:SetText(("From your last scan: %d auction%s under the vendor price, %s profit. Scan again to buy."):format(#list, #list == 1 and "" or "s", V.Signed(total)))
    else
      ui.sum:SetText(("%d auction%s you can buy and sell to a vendor. Profit if you buy them all: %s"):format(#list, #list == 1 and "" or "s", V.Signed(total)))
    end
    ui.emptyHead:Hide(); ui.emptyText:Hide()
  else
    ui.sum:SetText("")
    ui.emptyHead:Show(); ui.emptyText:Show()
    local head, text = D.Empty(deals, hidden)
    ui.emptyHead:SetText(head)
    ui.emptyText:SetText(text)
  end
  ui.hidden:SetText(hidden > 0 and ("%d smaller deal%s %s hidden"):format(hidden, hidden == 1 and "" or "s", hidden == 1 and "is" or "are") or "")
  local typed = ui.hide:GetText() or ""
  local focused = ui.hide.HasFocus and ui.hide:HasFocus()
  if T.ParseMoney(typed) ~= D.HideUnder() and not focused then Auc.Panel.SetBox(ui.hide, T.MoneyText(D.HideUnder())) end
end

Host:AddPanel("vendor", "Flip to vendor", "Auctions listed for less than a vendor pays: buy them and sell them to a vendor for a profit.", build, function() D.Refresh() end)
Host.panels.vendor.say = function(text, bad) D.Say(text, bad) end

-- 1b: what the game answered to the Buy click of a single-item deal (WoW Forever; T:OnItemResults). Only words: nothing is sent.
D.ITEM_WORDS = { unavailable = "The game has no auction of that under the vendor price right now. Scan again.",
  timeout = "The game did not answer. Click Buy again." }
Panoply:Listen("AUCTION_TRADE_BUY", function(what, row)
  if not (D.ui and Host.current == "vendor" and row and row.isItem) then return end
  local b = T.buy
  if what == "quoted" and b and b.item and b.row == row and b.quote then
    D.Say(("Cheapest now: %s (a vendor pays %s). Click Confirm buy to buy it."):format(money(b.quote.total), money(row.vendor * (b.quote.qty or 1))))
  elseif what == "stale" then D.Say(D.WHY.stale, true)
  elseif what == "yours" then D.Say(D.WHY.yours, true)
  elseif D.ITEM_WORDS[what] then D.Say(D.ITEM_WORDS[what], true) end
end)
