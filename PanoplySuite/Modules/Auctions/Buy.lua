-- Auctions: the Buy tab's Search view (a view of the Buy tab of the one docked window, Host.lua).
-- A search box, one search per click, and the answer listed cheapest first by price per item: seller, time left, price
-- each, total buyout, how far from the usual (30-day) price, and a button that names what it buys ("Buy 20").
--   The row's
--     button reads "Buy <count>": Forever commodities the Quantity box, a Forever single item 1, an Era auction its stack. Era's
--     Stack column is gone: the button carries that number (one fact once on the screen). Confirm buy / Asking... stay.
--   Era: the game returns pages of 50; the list shows the page Panoply Suite has loaded now, sorted by price each, with
--     "Page 1 of 3" and Next page (one more search). A purchase goes by the row's position on that page, so only the page
--     the game holds can be bought; a new search or another page puts the old rows away.
--   Buying is two clicks. Buy selects the row (Forever: asks the game for a quote). Confirm buy re-checks the auction and
--     sends ONE purchase (Trade.lua T:BuyClick / T:ConfirmBuy). A moved, sold or re-priced auction sends nothing.
--   Forever: the rows are the game's browse rows (one per item: the lowest price each and how many are for sale). 
--     So the list shows For sale (how many of the item, all its auctions together), not a stack; no Time left (a
--     browse row has none) and no Total buyout (the lowest price times everything for sale is a price nobody can buy at).
--     UNVERIFIED in a live client: if the game's own window lists separate auctions with their time left, this needs a follow-up.
--     Commodities (stackable goods) are bought by quantity. Weapons, armor and other single items: Buy asks the game for
--     that item's auctions and shows the cheapest one's price, Confirm buy re-checks that auction and buys it
--     (Trade.lua "Buying one item auction"; UNVERIFIED shapes).
--   Upgrades (a view of the Buy tab, Results / Shopping lists / Upgrades): the list becomes "Upgrades for <character>": the weapons and armor of the
--     last saved scan that beat what is worn, ranked by the gear engine for the character's plan (the same answer as the
--     Auctions page's Upgrades tab), with the scan's price, the scan's age and the gain per gold. A saved scan row is
--     never bought: its Search button runs one live search for that item (exact name), and the live auctions are then
--     bought like any other, at the live price. "Also what I can wear soon" adds the pieces of the next few levels; those
--     say "At level N" and have no Search button.
-- Nothing here sends a request without a click (Auc:Request).
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local P = Panoply.Prices
local Auc = Panoply.Auctions
local T, V, Host = Auc.Trade, Auc.Verdict, Auc.Host
local B = { exact = true, qty = 1, mode = "search", sort = "gain", soon = false }
Auc.Buy = B
B.ROW_H = 30
B.SOON_LEVELS = 5        -- "Also what I can wear soon": pieces wearable within this many levels
B.LEFT = { [1] = "Short", [2] = "Medium", [3] = "Long", [4] = "Very long" }
B.USUAL_PCT = 3          -- a price this many percent under / over the 30-day average is called out
B.WHY = {
  stale = "That auction has changed. Search again.", yours = "That is your own auction.", ["not armed"] = "Click Buy first.",
  busy = "A request is still on its way.", refused = "That click could not send the purchase.",
  ["not available"] = "This client cannot buy that here.", ["server busy"] = "The auction house says wait a moment, then click again.",
  ["bad quantity"] = "Type a whole number for the quantity.", ["no auction house API"] = "This client has no auction house to buy from.",
}
B.WORDS = {
  hint = "Buy, then Confirm buy: two clicks, one purchase. Only buyout prices are listed.",
  upHint = "Search lists the live auctions of one item. Nothing is scanned or bought by itself.",
  noScan = "No scan of this auction house yet. Click Scan first: upgrades are picked from the last scan. Nothing is scanned or bought by itself.",
  otherScan = "The saved scan is of another auction house (another faction or realm). Click Scan here first: upgrades come from this auction house's own scan.",
  noClass = "Panoply cannot read your class's stat weights yet. Open this tab again in a moment.",
  none = "Nothing in the last scan beats what you wear.",
  noneAfford = "Nothing you can afford in the last scan beats what you wear. Untick Only what I can afford to see the rest.",
  affordTip = "Leaves out the upgrades that cost more than the gold of your characters on this realm and faction (Muster's count).",
  soon = "Also what I can wear soon",
  soonTip = "Adds the pieces you can wear within the next 5 levels. Each says from which level. They cannot be searched or bought here until you can wear them.",
  sortGain = "Sort: biggest gain", sortPer = "Sort: gain per gold",
  sortTip = "Biggest gain: the pieces that add the most to your plan's score first. Gain per gold: the score gained for each gold of the last scan's price, the most first; a dash means the scan has no price for it.",
  searchTip = "Asks the auction house for this item now: one search per click. The live auctions are then listed with a Buy button, at the live price.",
  noLive = "No auction of it with a buyout right now. The last scan's price may be out of date.",
  itemAsk = "Asking the game for this item's auctions...",
  noQuote = "The game has no auction of that to buy right now. Search again.",
  timeout = "The game did not answer. Click Buy again.",
}
local SLOT_ORDER = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet", "finger", "trinket", "mainhand", "offhand", "ranged" }
local function money(c) return T.MoneyText(math.floor((c or 0) + 0.5)) end
local function tint(fs, name) local c = Skin.colors[name] or Skin.colors.text fs:SetTextColor(c[1], c[2], c[3], 1) end

function B.Say(text, bad)
  local ui = B.ui
  if not ui then return end
  if (text or "") == "" then text = B.mode == "upgrades" and B.WORDS.upHint or B.WORDS.hint bad = false end
  Skin.Ellipsize(ui.note, text, ui.note.cellW)       -- (a very long item name: cut with "..." rather than run under the button)
  tint(ui.note, bad and "warn" or "inkSoft")
end

-- The rows to show: this search's rows with a buyout, cheapest price each first, bought ones gone.
function B.Rows()
  local res = T.results
  if not res or res.purpose ~= "buy" then return nil end
  local rows = {}
  for _, r in ipairs(res.rows or {}) do
    if not r.bought and r.unit then rows[#rows + 1] = r end
  end
  table.sort(rows, function(a, b)
    if a.unit ~= b.unit then return a.unit < b.unit end
    return (a.count or 0) > (b.count or 0)
  end)
  return rows, res
end

-- "-12%" green, "+12%" red, "about usual", "-" when there is no 30-day average. Returns text, colour name.
function B.VsUsual(row)
  local rec = P.FromScan(row.key or row.id)
  local avg = rec and rec.avg
  if not avg or avg <= 0 or not row.unit then return "-", "inkSoft" end
  local pct = math.floor((row.unit - avg) / avg * 100 + (row.unit >= avg and 0.5 or -0.5))
  if pct <= -B.USUAL_PCT then return ("%d%%"):format(pct), "done" end
  if pct >= B.USUAL_PCT then return ("+%d%%"):format(pct), "loss" end
  return "about usual", "inkSoft"
end

-- The colour of a price shown beside its "vs usual" words. Green only when those words say it is below usual ("-12%"); otherwise the plain text colour.
-- Before, the cheapest row's price was always green, so Linen Cloth's 22c was green beside "about usual". Every price beside
-- a usual phrase takes its colour from here: the Results rows and the header card's CHEAPEST EACH (beside USUAL (30 DAYS)).
function B.PriceColor(row)
  local _, color = B.VsUsual(row)
  return color == "done" and "done" or "text"
end

function B.Search()
  local ui = B.ui
  local term = ui.search:GetText() or ""
  if term:gsub("%s", "") == "" then B.Say("Type an item name first.", true) return end
  local ok, why = T.Click(function() return T:Search(term, B.exact, "buy") end)
  if ok then B.from = nil end                        -- a search typed by hand is not an upgrade's search
  if ok then B.Say("Asking the auction house for " .. term .. "...") else B.Say(Auc.Shopping.WHY[why] or tostring(why), true) end
  B.Refresh()
end
function B.Next()
  local ok, why = T.Click(function() return T:SearchMore(true) end)
  if ok then B.Say("Asking for the next page...") else B.Say(Auc.Shopping.WHY[why] or tostring(why), true) end
  B.Refresh()
end

-- The quantity box (Forever): a whole number, at least 1.
function B.Qty()
  local n = tonumber(B.ui and B.ui.qty:GetText() or "")
  return (n and n >= 1 and n == math.floor(n)) and n or nil
end

-- The Buy / Confirm buy click of one row.
function B.RowClick(row)
  if not row then return end
  if row.mine then B.Say(B.WHY.yours, true) return end
  local modern = T.Kind() == "modern"
  local cur = T.buy
  local confirming = cur and cur.row == row and (cur.state == "armed" or cur.state == "quoted")
  -- Forever: a weapon, a piece of armor or any other single item is not a commodity: it is bought as one auction
  local item = modern and not confirming and T.IsItemRow(row) == true
  if modern and not confirming then row.isItem = item or nil end
  local ok, why
  if confirming then
    local wasItem = cur.item
    ok, why = T.Click(function() return T:ConfirmBuy(row) end)
    if ok and wasItem then
      B.Say(("Sent the purchase of %s for %s."):format(row.name or "the item", money(row.paid)))
    elseif ok then
      local q = (cur and cur.qty) or row.count
      B.Say(("Bought %s x %s."):format(tostring(q), row.name or "item"))
    else B.Say(B.WHY[why] or tostring(why), true) end
  elseif item then
    -- one auction: no quantity, and no limit from the list: the price the game answers with is shown before Confirm buy,
    -- and Confirm buy buys that auction at that price or nothing
    row.limitFor = nil
    ok, why = T.Click(function() return T:BuyClick(row) end)
    if ok then B.Say(B.WORDS.itemAsk) else B.Say(B.WHY[why] or Auc.Shopping.WHY[why] or tostring(why), true) end
  else
    local qty = modern and B.Qty() or nil
    if modern and not qty then B.Say(B.WHY["bad quantity"], true) return end
    if modern then
      local q = qty
      row.limitFor = function() return math.floor(row.unit * q) end   -- never more than the price shown, per item
    end
    ok, why = T.Click(function() return T:BuyClick(row, qty) end)
    if ok then
      B.Say(modern and "Asking the game for a price..." or "Check the total, then click Confirm buy.")
    else B.Say(B.WHY[why] or Auc.Shopping.WHY[why] or tostring(why), true) end
  end
  B.Refresh()
end

-------------------------------------------------------------------------------
-- Upgrades for this character: the saved scan's weapons and armor that beat what is worn. The ranking is the gear
-- engine's (Panoply.Gear:BestPerSlot with the auction source, the Auctions page's own answer); nothing is scored here.
-------------------------------------------------------------------------------
-- "12", "3.4", "<0.1"; "-" with no price. The unit: score gained for each gold of the last scan's price.
function B.PerGoldText(v)
  if not v then return "-" end
  if v >= 100 then return ("%d"):format(math.floor(v + 0.5)) end
  if v >= 0.1 then return ("%.1f"):format(v) end
  return "<0.1"
end
-- { state = "noscan" | "otherscan" | "noclass" | "ok", who, head, weighedFor, t (the scan's time), gold, working, progress,
--   rows = { { c (the engine's candidate), id, key, name, slot, delta, price, perGold, locked, lockReason } } }
function B.UpgradeData()
  local View, R, G = Auc.View, Auc.Record, Panoply.Gear
  local d = { rows = {}, who = C.pc(_G.UnitName, "player") or "this character" }
  d.head = ("Upgrades for %s"):format(d.who)
  if not (View and R) then d.state = "noscan" return d end
  -- only the scan of the auction house the character stands at (its own realm and faction) can be bought from here
  local snap = R.Snap(P.Key())
  if not snap then
    d.state = R.Snap(R.LatestKey()) and "otherscan" or "noscan"
    return d
  end
  d.t = tonumber(snap.t) or 0
  local ctx = G and G.GetContext and G:GetContext()
  if not (ctx and ctx.stats) then d.state, d.off = "noclass", ctx and ctx.weightsOff or nil return d end   -- 0.9.9.8.1: d.off = the gear engine's words for why
  d.source = ctx.weightsLine   -- 0.9.9.8.1: where the numbers come from
  local me = C.PlayerInfo and C.PlayerInfo() or {}
  local plan = (ctx.planName or ""):gsub("%s*%(default%)$", "")
  local cls = me.class or (ctx.class and ctx.class:sub(1, 1) .. ctx.class:sub(2):lower()) or "character"
  local level = ctx.level or 1
  d.level = level
  d.head = ("Upgrades for %s: %s, level %d"):format(d.who, plan ~= "" and (plan .. " " .. cls) or cls, level)
  d.weighedFor = ctx.weighedFor
  -- usable now: the same question the Auctions page asks (one answer worked out, shown in both places)
  local filter = { sources = { auction = true }, maxLevel = level }
  if B.soon then filter.maxLevel, filter.includeLocked, filter.limitPerSlot = level + B.SOON_LEVELS, true, 10 end
  if View:AffordOnly() then
    d.gold = View.AccountGold()
    filter.maxPrice = d.gold
  end
  local best = G:BestPerSlot(ctx, filter)
  if not best then d.state = "noclass" return d end
  d.working, d.progress = best.working and true or false, best.progress or 0
  local AL = Panoply.AtLevel
  local seen = {}
  for _, key in ipairs((AL and AL.PAPER) or SLOT_ORDER) do
    local b = best[key]
    local slot = G.SLOTS and G.SLOTS[key]
    local label = (type(b) == "table" and b.label) or (slot and slot.label) or key
    for _, c in ipairs(type(b) == "table" and b.candidates or {}) do
      local id = (c.source and c.source.key) or c.itemID
      if c.upgrade and c.itemID and id and not seen[id] and (B.soon or not c.locked) then
        seen[id] = true
        local price = (c.price and c.price > 0) and c.price or nil
        local delta = c.delta or 0
        d.rows[#d.rows + 1] = { c = c, id = c.itemID, key = id, name = c.name, slot = label, delta = delta, price = price,
          perGold = price and delta / (price / 10000) or nil, locked = c.locked and true or false, lockReason = c.lockReason }
      end
    end
  end
  -- what can be worn now first; then the biggest gain, or the most gain per gold (no price: last)
  local per = B.sort == "pergold"
  table.sort(d.rows, function(a, b)
    if a.locked ~= b.locked then return not a.locked end
    if per and a.perGold ~= b.perGold then
      if a.perGold == nil then return false end
      if b.perGold == nil then return true end
      return a.perGold > b.perGold
    end
    if a.delta ~= b.delta then return a.delta > b.delta end
    local x, y = a.price or math.huge, b.price or math.huge
    if x ~= y then return x < y end
    return tostring(a.key) < tostring(b.key)
  end)
  d.state = "ok"
  return d
end

-- the view on screen sets the mode (Host: "buy" = Results, "upgrades" = Upgrades; they share this tab's room)
function B.ShowMode(mode)
  mode = mode == "upgrades" and "upgrades" or "search"
  if B.mode ~= mode then
    B.mode = mode
    if T.buy then T:CancelBuy() end                -- a purchase waiting for its second click is put away with its list
    B.Say("")
  end
  B.Refresh()
end
function B.SetMode(mode)
  local view = mode == "upgrades" and "upgrades" or "buy"
  if Host.shell and Host.shell:IsShown() and Host.current ~= view and Host.panels[view] then Host:Select(view)
  else B.ShowMode(mode) end
end

-- One live search for one item, by its exact name: the click of an upgrade's Search button here, or of "Search in Buy"
-- on the Auctions page (View.lua). Must run inside the player's click; it is the click's ONE request. from: { id, price }
-- of the saved scan row the click came from (shown beside the live price; never bought).
function B.SearchFor(name, from)
  local ui = B.ui
  if not ui or type(name) ~= "string" or name == "" then return false end
  local ok, why = T.Click(function() return T:Search(name, true, "buy") end)
  if not ok then
    B.Say(Auc.Shopping.WHY[why] or tostring(why), true)
    B.Refresh()
    return false, why
  end
  B.from = { term = T.pending and T.pending.term or name, name = name, id = from and from.id, price = from and from.price }
  B.exact = true
  if Host.current == "upgrades" then Host:Select("buy") end      -- an upgrade's Search shows its results
  B.mode = "search"
  Auc.Panel.SetBox(ui.search, name)
  if ui.exact.Refresh then ui.exact:Refresh() end
  B.Say("Asking the auction house for " .. name .. "...")
  B.Refresh()
  return true
end
-- the Search button of one upgrade row. A piece that cannot be worn yet is never searched from here.
function B.UpgradeClick(row)
  if not row or row.locked or not row.name then return end
  B.SearchFor(row.name, { id = row.id, price = row.price })
end

-- The live answer of an upgrade's search against the scan's price: the words under the list. Returns text, bad.
function B.LiveNote(res, from)
  local low
  for _, r in ipairs(res.rows or {}) do
    if r.unit and not r.mine and not r.bought and (not from.id or r.id == from.id) and (not low or r.unit < low) then low = r.unit end
  end
  if not low then return B.WORDS.noLive, true end
  if not from.price then return ("Live: %s each. You pay the live price."):format(money(low)), false end
  if math.floor(low + 0.5) == math.floor(from.price + 0.5) then return ("Live: %s each, the same as the last scan."):format(money(low)), false end
  return ("Live: %s each. Last scan: %s. You pay the live price."):format(money(low), money(from.price)), false
end


-------------------------------------------------------------------------------
-- The screen
-------------------------------------------------------------------------------
-- columns are laid out from the right edge: x and width of each, for a row IW - 12 wide (the first column takes what is left)
-- B.COL_GAP between two columns (it was 4). WoW Forever (modern): Item, Price each, For sale, Vs usual, Buy. Classic Era: one row per auction, with its
-- seller, Time left, Stack and Total buyout too (a narrower gap there: its seven columns share the same width).
B.COL_GAP, B.COL_GAP_ERA = 22, 10
local function columns(rowW, modern)
  local c, x = {}, rowW - 2
  local g = modern and B.COL_GAP or B.COL_GAP_ERA
  -- Vs usual 84 (Buy keeps its 100: "Confirm buy" needs it); the money columns wide enough for "2,599g 99s 99c"
  -- Buy 110 wide ("Confirm buy" with room on both sides: tests/uirender.lua "buttons touch")
  x = x - 110; c.buy = { x, 110 }
  x = x - math.max(g, 14) - 84; c.vs = { x, 84 }   -- (14 at least: "+13%" against "Confirm buy")
  if modern then
    x = x - g - 76; c.stack = { x, 76 }            -- For sale: how many, all its auctions together ("2,270")
    x = x - g - 114; c.each = { x, 114 }
  else
    -- No Stack column (the row's button says it: "Buy 20"); its room goes to the seller
    x = x - g - 120; c.total = { x, 120 }
    x = x - g - 114; c.each = { x, 114 }
    x = x - g - 70; c.left = { x, 70 }
  end
  c.who = { 34, x - g - 34 }
  return c
end
-- the Upgrades list's columns, laid out the same way
local function upColumns(rowW)
  local c, x = {}, rowW - 2
  x = x - 100; c.act = { x, 100 }
  x = x - 4 - 120; c.per = { x, 120 }
  x = x - 4 - 104; c.price = { x, 104 }
  x = x - 12 - 64; c.gain = { x, 64 }              -- 12 (not 4) before the scan price, the checker's column gap
  x = x - 4 - 96; c.slot = { x, 96 }
  c.name = { 34, x - 4 - 34 }
  return c
end
local COL, UCOL
local function build(body, W, H)
  local ui = {}
  B.ui = ui
  local U = Host
  local PAD = 10
  local card = Skin.Card(body)
  card:SetSize(W - 2 * PAD, H - 2 * PAD); card:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -PAD)
  ui.card = card
  local IW = W - 2 * PAD - 20
  local modernAH = T.Kind() == "modern"
  B.modernCols = modernAH
  COL = columns(IW - 12, modernAH)
  -- search row
  ui.search = Auc.Panel.Box(card, 280, 28, "Item name")
  ui.search:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
  ui.go = Skin.Button(card, "Search", 84, 28, function() B.Search() end, "Search", "Asks the auction house for this item. One search per click.")
  ui.go:SetPoint("LEFT", ui.search, "RIGHT", 6, 0)
  ui.go:SetPrimary(true)                           -- the screen's one main action
  ui.exact = Skin.Check(card, "Exact name", { get = function() return B.exact end, set = function(v) B.exact = v and true or false end }, nil,
    "On: only items named exactly like this. Off: every item whose name contains it.")
  ui.exact:SetPoint("LEFT", ui.go, "RIGHT", 12, 0)
  ui.qtyL = U.Text(card, 0, 0, 70, 11, "inkSoft", nil, "RIGHT")
  ui.qtyL:ClearAllPoints(); ui.qtyL:SetPoint("TOPLEFT", card, "TOPLEFT", 560, -17)
  ui.qtyL:SetText("Quantity")
  -- The rows' "Buy 5" follows the box as it is typed in (a redraw; nothing is sent)
  ui.qty = Auc.Panel.PlainBox(card, 52, 28, "1", function() if B.ui and B.ui.list then B.Refresh() end end)
  ui.qty:SetPoint("LEFT", ui.qtyL, "RIGHT", 6, 0)
  Auc.Panel.SetBox(ui.qty, "1")
  ui.next = Skin.Button(card, "Next page", 96, 28, function() B.Next() end, "Next page", "Asks for the next page of this search. One search per click.")
  ui.next:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -10)
  ui.page = U.Text(card, 0, 0, 110, 11, "inkSoft", nil, "RIGHT")
  ui.page:ClearAllPoints(); ui.page:SetPoint("RIGHT", ui.next, "LEFT", -8, 0)
  -- the item found
  local fy = -46
  ui.found = CreateFrame("Frame", nil, card)
  ui.found:SetPoint("TOPLEFT", card, "TOPLEFT", 10, fy); ui.found:SetSize(IW, 54)
  ui.found.bg, ui.found.rim = Skin.Box(ui.found, "S", { fill = Skin.colors.panel, fillA = 0.9, line = Skin.colors.hairline })
  ui.found.slot = U.ItemSlot(ui.found, 40)
  ui.found.slot:SetPoint("TOPLEFT", ui.found, "TOPLEFT", 8, -7)
  ui.found.name = Skin.Heading(ui.found, 14)
  local figX = IW - 6 - 3 * 116              -- the three figures sit at the right edge
  ui.found.name:SetPoint("TOPLEFT", ui.found, "TOPLEFT", 56, -4); ui.found.name:SetWidth(figX - 64)
  if ui.found.name.SetWordWrap then ui.found.name:SetWordWrap(false) end
  ui.found.name.cellW = figX - 64
  ui.found.sub = U.Text(ui.found, 56, -29, figX - 64, 10, "inkSoft")
  ui.found.fl, ui.found.fv = {}, {}
  for i, label in ipairs({ "CHEAPEST EACH", "USUAL (30 DAYS)", "VENDOR PAYS" }) do
    local x = figX + (i - 1) * 116
    ui.found.fl[i] = U.Text(ui.found, x, -6, 112, 10, "inkSoft", "label")
    ui.found.fl[i]:SetText(label)
    ui.found.fv[i] = U.Text(ui.found, x, -24, 112, 13, "text", "semi")
    ui.found.fv[i].cellW = 112
  end
  -- column headers
  local hy = fy - 54 - 6
  ui.heads = {}
  local heads = { who = "SELLER", left = "TIME LEFT", each = "PRICE EACH v", stack = modernAH and "FOR SALE" or nil, total = "TOTAL BUYOUT", vs = "VS USUAL" }
  for k, text in pairs(heads) do
    local c = COL[k]
    if c then
    local fs = U.Text(card, 10 + c[1], hy, c[2], 10, k == "each" and "highlight" or "inkSoft", "label", k == "who" and "LEFT" or "RIGHT")
    fs:SetText(text)
    ui.heads[k] = fs
    end
  end
  -- list
  local ly = hy - 20
  local listH = H - 2 * PAD - (-ly) - 30
  ui.list = Auc.Panel.List(card, IW, listH, B.ROW_H, function(parent)
    local r = Auc.Panel.Row(parent)
    r.slot = U.ItemSlot(r, 26)
    r.slot:SetPoint("LEFT", r, "LEFT", 4, 0)
    r.seller = U.Text(r, COL.who[1], -4, COL.who[2], 12, "text", "semi")
    if COL.left then r.left = U.Text(r, COL.left[1], -5, COL.left[2], 11, "inkSoft", nil, "RIGHT") end
    r.each = U.Text(r, COL.each[1], -4, COL.each[2], 12, "text", "semi", "RIGHT")
    if COL.stack then r.stack = U.Text(r, COL.stack[1], -4, COL.stack[2], 12, "text", nil, "RIGHT") end
    if COL.total then r.total = U.Text(r, COL.total[1], -4, COL.total[2], 12, "text", nil, "RIGHT") end
    r.vs = U.Text(r, COL.vs[1], -5, COL.vs[2], 11, "inkSoft", nil, "RIGHT")
    r.buy = Skin.Button(r, "Buy 1", COL.buy[2], 24, function(self) B.RowClick(self:GetParent().item) end, "Buy",
      "Buy: select this auction (the button says how many). Confirm buy: re-check it and buy it. Two clicks, one purchase.")
    r.buy:SetPoint("LEFT", r, "LEFT", COL.buy[1], 0)
    return r
  end)
  ui.list.sf:SetPoint("TOPLEFT", card, "TOPLEFT", 10, ly)
  ui.empty = U.Text(card, 20, ly - 20, IW - 20, 12, "inkSoft")
  if ui.empty.SetWordWrap then ui.empty:SetWordWrap(true) end
  ui.empty:SetHeight(56)
  ui.note = U.Text(card, 10, 0, IW, 10, "inkSoft")
  ui.note:ClearAllPoints(); ui.note:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 8)
  ui.IW = IW
  ui.note:SetWidth(IW - 4); ui.note.cellW = IW - 4    -- the whole band (Upgrades is a view of the tab now, not a button here)
  -- Upgrades for this character --------------------------------------------------------------------
  local Kit = Panoply.Kit
  local up = {}
  ui.up = up
  UCOL = upColumns(IW - 12)
  up.head = Skin.Heading(card, 14)
  up.head:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
  if up.head.SetWordWrap then up.head:SetWordWrap(false) end
  up.chip = Kit.StatusChip(card, "state.idle", "No scan yet")
  up.chip:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
  up.weighed = U.Text(card, 10, -32, math.floor(IW * 0.5), 11, "inkSoft")
  up.gold = U.Text(card, 0, 0, math.floor(IW * 0.5) - 10, 11, "inkSoft", nil, "RIGHT")
  up.gold:ClearAllPoints(); up.gold:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -32)
  -- 0.9.9.8.1: where the numbers come from (the gear engine's source line), in the same place while the gold line is not shown
  up.source = U.Text(card, 0, 0, math.floor(IW * 0.5) - 10, 11, "inkSoft", nil, "RIGHT")
  up.source:ClearAllPoints(); up.source:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -32)
  -- while the gear engine still works: a bar and a percentage, where the gold line is
  up.barText = U.Text(card, 0, 0, 44, 11, "inkSoft", nil, "RIGHT")
  up.barText:ClearAllPoints(); up.barText:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -32)
  up.bar = Kit.ProgressBar(card, { h = 7, accent = "auctions" })
  up.bar:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10 - 44 - 8, -36)
  up.bar:SetBarWidth(160)
  local function again() B.Refresh() end
  up.afford = Skin.Check(card, "Only what I can afford", {
    get = function() return Auc.View ~= nil and Auc.View:AffordOnly() end,
    set = function(v) Panoply:SetOption("auctionUpgradesAfford", v and true or false) end,
  }, function() again() if Auc.View and Auc.View:Visible() then Auc.View:RefreshAll() end end, B.WORDS.affordTip)
  up.afford:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -52)
  up.soon = Skin.Check(card, B.WORDS.soon, { get = function() return B.soon end, set = function(v) B.soon = v and true or false end }, again, B.WORDS.soonTip)
  local aw = up.afford:FitLabel()
  up.soon:SetPoint("TOPLEFT", card, "TOPLEFT", 10 + math.ceil(aw) + 18, -52)
  up.sort = Skin.Button(card, B.WORDS.sortGain, 150, 22, function() B.sort = B.sort == "pergold" and "gain" or "pergold" B.Refresh() end, "Sort", B.WORDS.sortTip)
  up.sort:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -50)
  local uy = -78
  up.heads = {}
  for k, text in pairs({ name = "ITEM", slot = "SLOT", gain = "GAIN", price = "SCAN PRICE", per = "GAIN PER GOLD" }) do
    local c = UCOL[k]
    local fs = U.Text(card, 10 + c[1], uy, c[2], 10, "inkSoft", "label", (k == "name" or k == "slot") and "LEFT" or "RIGHT")
    fs:SetText(text)
    up.heads[k] = fs
  end
  local uly = uy - 18
  up.list = Auc.Panel.List(card, IW, H - 2 * PAD - (-uly) - 30, B.ROW_H, function(parent)
    local r = Auc.Panel.Row(parent)
    r.slot = U.ItemSlot(r, 26)
    r.slot:SetPoint("LEFT", r, "LEFT", 4, 0)
    r.name = U.Text(r, UCOL.name[1], -4, UCOL.name[2], 12, "text", "semi")
    r.where = U.Text(r, UCOL.slot[1], -5, UCOL.slot[2], 11, "inkSoft")
    r.gain = U.Text(r, UCOL.gain[1], -4, UCOL.gain[2], 12, "done", "semi", "RIGHT")
    r.price = U.Text(r, UCOL.price[1], -4, UCOL.price[2], 12, "text", nil, "RIGHT")
    r.per = U.Text(r, UCOL.per[1], -4, UCOL.per[2], 12, "text", nil, "RIGHT")
    r.lock = U.Text(r, UCOL.act[1], -5, UCOL.act[2], 11, "inkSoft", nil, "RIGHT")
    r.act = Skin.Button(r, "Search", UCOL.act[2], 24, function(self) B.UpgradeClick(self:GetParent().item) end, "Search", B.WORDS.searchTip)
    r.act:SetPoint("LEFT", r, "LEFT", UCOL.act[1], 0)
    r:HookScript("OnEnter", function(row) if Auc.View and Auc.View.Tip then Auc.View.Tip(row) end end)
    r:HookScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
    return r
  end)
  up.list.sf:SetPoint("TOPLEFT", card, "TOPLEFT", 10, uly)
  B.Say("")
end

-- one upgrade of the saved scan. Its button searches; it never buys.
local function fillUpgrade(r, e)
  r.item = e
  local c = e.c
  r.slot:Set(c.icon, c.quality, c.link or e.id)
  Auc.Panel.Put(r.name, e.name or ("item " .. tostring(e.id)))
  local q = (c.quality and c.quality >= 1) and C.QualityColor(c.quality) or Skin.colors.text
  r.name:SetTextColor(q[1], q[2], q[3], 1)
  Auc.Panel.Put(r.where, e.slot or "")
  local G = Panoply.Gear
  Host.Fit(r.gain, G and G.DeltaText and G.DeltaText(e.delta) or ("+" .. tostring(e.delta)), UCOL.gain[2], 12, e.locked and "inkSoft" or "done", "semi")
  Host.Fit(r.price, e.price and money(e.price) or "-", UCOL.price[2], 12, "text")
  r.per:SetText(B.PerGoldText(e.perGold))
  tint(r.per, B.sort == "pergold" and "text" or "inkSoft")
  r.link, r.nameText, r.tipText = c.link, e.name, nil
  if e.locked then
    r.act:Hide()
    Auc.Panel.Put(r.lock, e.lockReason or "Not yet")
    r.lock:Show()
    r.tipText = ("%s\n%s. It cannot be searched or bought here until you can wear it."):format(e.name or "This piece", e.lockReason or "You cannot wear it yet")
  else
    r.lock:Hide()
    r.act:Show()
    r.act:SetEnabledLook(not T:Busy() and e.name ~= nil)
  end
end
local function showAll(list, on) for _, o in ipairs(list) do if on then o:Show() else o:Hide() end end end

-- the Upgrades view of the tab
local function refreshUpgrades(ui)
  local up = ui.up
  local View = Auc.View
  local d = B.UpgradeData()
  B.upData = d
  local IW = ui.IW
  -- the scan's age, green under a day, amber up to three days, red after (the Auctions page's own chip)
  local tok, words = "state.idle", "No scan yet"
  if View and View.Freshness and d.t then tok, words = View.Freshness(d.t) end
  local cw = up.chip:Set(tok, words)
  -- The chip's words get the font's rounding (4%) of room, so "Scanned 4 days ago" is never drawn cut
  -- at 1.3x text (tests/uirender.lua "no room"); done here, not in the shared Kit.StatusChip the pages use
  local lw = math.ceil(Skin.TextWidth(up.chip.label) * 1.04) + 2
  local have = up.chip.label:GetWidth() or 0
  if lw > have then
    up.chip.label:SetWidth(lw)
    up.chip:SetWidth((up.chip:GetWidth() or 0) + lw - have)
    cw = (cw or 0) + lw - have
  end
  up.chip:Show()
  local hw = IW - (cw or 0) - 14
  up.head:SetWidth(hw)
  Host.FitName(up.head, d.head, hw, 14)
  up.head:Show()
  showAll({ up.weighed, up.gold, up.source, up.bar, up.barText, up.afford, up.afford.label, up.soon, up.soon.label, up.sort }, false)
  for _, h in pairs(up.heads) do h:Hide() end
  if d.state ~= "ok" then
    up.list.sf:Hide()
    ui.empty:SetText(d.state == "noscan" and B.WORDS.noScan or (d.state == "otherscan" and B.WORDS.otherScan) or d.off or B.WORDS.noClass)
    ui.empty:Show()
    return
  end
  -- 0.9.9.8.1: where the numbers come from (the gear engine's source line) is always on this row: at the right while that
  -- place is free, else at the left in place of "Weighed for ..." (the heading above already names the plan)
  local rightTaken = d.working or d.gold
  local left = (rightTaken and d.source) or d.weighedFor
  if left then Auc.Panel.Put(up.weighed, left) up.weighed:Show() end
  if d.working then
    up.bar:SetProgress(d.progress or 0)
    up.bar:Show()
    up.barText:SetText(("%d%%"):format(math.floor((d.progress or 0) * 100)))
    up.barText:Show()
  elseif d.gold then
    Auc.Panel.Put(up.gold, ("Your characters here have %s"):format(money(d.gold)))
    up.gold:Show()
  elseif d.source then
    Auc.Panel.Put(up.source, d.source)
    up.source:Show()
  end
  showAll({ up.afford, up.afford.label, up.soon, up.soon.label, up.sort }, true)
  up.afford:Refresh(); up.soon:Refresh()
  up.sort.label:SetText(B.sort == "pergold" and B.WORDS.sortPer or B.WORDS.sortGain)
  Skin.FitButton(up.sort, 150)
  for k, h in pairs(up.heads) do
    h:Show()
    tint(h, ((k == "gain" and B.sort ~= "pergold") or (k == "per" and B.sort == "pergold")) and "highlight" or "inkSoft")
  end
  up.heads.gain:SetText(B.sort == "pergold" and "GAIN" or "GAIN v")
  up.heads.per:SetText(B.sort == "pergold" and "GAIN PER GOLD v" or "GAIN PER GOLD")
  up.list.sf:Show()
  up.list:Set(d.rows, fillUpgrade)
  if #d.rows == 0 and not d.working then
    ui.empty:SetText(d.gold and B.WORDS.noneAfford or B.WORDS.none)
    ui.empty:Show()
  else
    ui.empty:Hide()
  end
end

-- The row button's resting label names what one click selects, never the bare "Buy" of the tab: a Forever commodity
-- the Quantity box ("Buy 5"; "Set quantity" while the box holds no whole number), a Forever single item "Buy 1", an Era auction
-- its stack ("Buy 20").
function B.BuyLabel(e)
  if e.browse then
    if T.IsItemRow(e) == true then return "Buy 1" end
    local q = B.Qty()
    return q and ("Buy " .. Auc.Commas(q)) or "Set quantity"
  end
  return "Buy " .. Auc.Commas(e.count or 1)
end
-- one item in the results: the seller is the first column; with several different items it is the item's name instead
local function fillRow(r, e)
  r.item = e
  r.slot:Set(e.icon, e.quality, e.link or e.id)
  local modern = e.browse
  local who = e.mine and "You" or (e.owner or (modern and "Lowest price" or "Another seller"))
  Auc.Panel.Put(r.seller, B.multi and (e.name or ("item " .. tostring(e.id))) or who)
  if r.left then r.left:SetText(e.left and B.LEFT[e.left] or "-") end
  local cur = T.buy
  local mine = cur and cur.row == e
  -- one item auction whose price the game just gave (Forever): that auction's price is the one shown
  Auc.Panel.PutMoney(r.each, money((mine and cur.item and cur.quote) and cur.quote.unit or e.unit))   -- whole, never cut
  if r.stack then r.stack:SetText(Auc.Commas(e.count or 1)) end   -- Forever: how many for sale (Era: the button says the stack)
  if r.total then
    local total = e.unit * (e.count or 1)
    if mine and cur.quote then total = cur.quote.total end
    Auc.Panel.PutMoney(r.total, money(total))
  end
  local vs, color = B.VsUsual(e)
  r.vs:SetText(vs); tint(r.vs, color)
  tint(r.each, B.PriceColor(e))          -- green only beside "below usual" words, the same rule as the words' colour
  r.buy.label:SetText((mine and cur.state == "asking") and "Asking..." or (mine and (cur.state == "armed" or cur.state == "quoted")) and "Confirm buy" or B.BuyLabel(e))
  r.buy:SetSelected(mine and (cur.state == "armed" or cur.state == "quoted") or false)
  r.buy:SetEnabledLook(not (T:Busy() or (mine and cur.state == "asking")) and not e.mine)
  r:SetSelected(mine and true or false)
end

function B.Refresh()
  local ui = B.ui
  if not ui then return end
  local modern = T.Kind() == "modern"
  local rows, res = B.Rows()
  local upgrades = B.mode == "upgrades"
  local up = ui.up
  local searchParts = { ui.search, ui.go, ui.exact, ui.exact.label, ui.list.sf }
  showAll(searchParts, not upgrades)
  for _, h in pairs(ui.heads) do if upgrades then h:Hide() else h:Show() end end
  if upgrades then
    showAll({ ui.qty, ui.qtyL, ui.next, ui.page, ui.found }, false)
    refreshUpgrades(ui)
    return
  end
  showAll({ up.head, up.chip, up.weighed, up.gold, up.source, up.bar, up.barText, up.afford, up.afford.label, up.soon, up.soon.label, up.sort, up.list.sf }, false)
  for _, h in pairs(up.heads) do h:Hide() end
  if modern then ui.qty:Show() ui.qtyL:Show() else ui.qty:Hide() ui.qtyL:Hide() end
  local list = rows or {}
  B.multi = false
  for _, r in ipairs(list) do if r.id ~= list[1].id then B.multi = true end end
  ui.heads.who:SetText(B.multi and "ITEM" or (modern and "WHO" or "SELLER"))
  -- No row's price is green for being the cheapest; fillRow colours each price by its
  -- own vs-usual words (B.PriceColor)
  ui.list:Set(list, fillRow)
  -- page and next
  if res and res.kind == "classic" then
    local pages = math.max(1, math.ceil((res.total or 0) / Auc.PAGE))
    ui.page:SetText(("Page %d of %d"):format((res.page or 0) + 1, pages))
    ui.next:Show(); ui.page:Show()
    ui.next:SetEnabledLook(res.more and not T:Busy() and true or false)
  else
    ui.next:Hide(); ui.page:Hide()
  end
  ui.go:SetEnabledLook(not T:Busy())
  -- the item found
  local f = ui.found
  -- A search that found several items is described as the search ("Cloth":
  -- how many items, how many for sale); one item is described as that item (its cheapest, usual and vendor price)
  if res and list[1] and B.multi then
    f:Show()
    f.slot:Hide()
    f.name:ClearAllPoints(); f.name:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -4)
    Host.FitName(f.name, res.term or "?", f.name.cellW, 14)
    local items, n, seen = 0, 0, {}
    for _, r in ipairs(list) do
      if not seen[r.key or r.id] then seen[r.key or r.id] = true items = items + 1 end
      n = n + (r.count or 1)
    end
    local ago = V.Ago(math.max(0, P.Now() - (res.t or P.Now())))
    f.sub:ClearAllPoints(); f.sub:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -29)
    -- How many items and auctions are the figures at the
    -- right (ITEMS, FOR SALE / AUCTIONS) and the search is the name above; the line under it says how it matched and when
    f.sub:SetText(("Every item with this in its name, searched %s"):format(ago))
    f.fl[1]:SetText("ITEMS"); Host.Fit(f.fv[1], tostring(items), 112, 13, "text", "semi")
    f.fl[2]:SetText(modern and "FOR SALE" or "AUCTIONS"); Host.Fit(f.fv[2], Auc.Commas(modern and n or #list), 112, 13, "text", "semi")
    f.fl[3]:SetText(""); f.fv[3]:SetText("")
  elseif res and list[1] then
    local e = list[1]
    f:Show()
    f.slot:Show()
    f.slot:Set(e.icon, e.quality, e.link or e.id)
    f.name:ClearAllPoints(); f.name:SetPoint("TOPLEFT", f, "TOPLEFT", 56, -4)
    f.sub:ClearAllPoints(); f.sub:SetPoint("TOPLEFT", f, "TOPLEFT", 56, -29)
    Host.FitName(f.name, e.name or "?", f.name.cellW, 14)
    f.fl[1]:SetText("CHEAPEST EACH"); f.fl[2]:SetText("USUAL (30 DAYS)")
    local low
    for _, r in ipairs(list) do if not r.mine and (not low or r.unit < low) then low = r.unit end end
    local ago = V.Ago(math.max(0, P.Now() - (res.t or P.Now())))
    if modern then
      local n = 0
      for _, r in ipairs(list) do n = n + (r.count or 1) end
      f.sub:SetText(("%s for sale, searched %s"):format(Auc.Commas(n), ago))
    else
      local n = res.total or #list
      f.sub:SetText(("%d auction%s for sale, searched %s"):format(n, n == 1 and "" or "s", ago))
    end
    local rec = P.FromScan(e.key or e.id)
    local ii = C.ItemInfo(e.id)
    -- CHEAPEST EACH sits beside USUAL (30 DAYS): green only when it is below usual (B.PriceColor)
    Host.Fit(f.fv[1], low and money(low) or "-", 112, 13, low and B.PriceColor({ unit = low, key = e.key, id = e.id }) or "text", "semi")
    Host.Fit(f.fv[2], rec and rec.avg and money(rec.avg) or "-", 112, 13, "text", "semi")
    -- an upgrade's search: the last scan's price sits beside the live one (the live price is what is paid)
    local from = B.from and B.from.term == res.term and B.from.price and B.from or nil
    f.fl[3]:SetText(from and "LAST SCAN" or "VENDOR PAYS")
    if from then Host.Fit(f.fv[3], money(from.price), 112, 13, "text", "semi")
    else Host.Fit(f.fv[3], ii and ii.sellPrice and ii.sellPrice > 0 and money(ii.sellPrice) or "-", 112, 13, "text", "semi") end
  else
    f:Hide()
  end
  -- empty states
  if not res then
    ui.empty:SetText("Type an item name and click Search. One search per click; nothing is searched or bought by itself.")
    ui.empty:Show()
  elseif #list == 0 and B.from and B.from.term == res.term then
    ui.empty:SetText(("No auctions with a buyout price for %s right now. The last scan's price may be out of date."):format(B.from.name))
    ui.empty:Show()
  elseif #list == 0 then
    ui.empty:SetText(res.exact and "No auctions with a buyout price for that exact name. Try again without Exact name." or "No auctions with a buyout price for that name.")
    ui.empty:Show()
  else
    ui.empty:Hide()
  end
end

Host:AddPanel("buy", "Results", "Search the auction house, cheapest price per item first, and buy in two clicks.", build, function() B.ShowMode("search") end)
Host.panels.buy.say = function(text, bad) B.Say(text, bad) end
-- Upgrades, the Buy tab's third view, drawn in the same room (Host.SAME_BODY)
Host:AddPanel("upgrades", "Upgrades", "Weapons and armor in the last scan that beat what this character wears.", nil, function() B.ShowMode("upgrades") end)
Host.panels.upgrades.say = function(text, bad) B.Say(text, bad) end

-------------------------------------------------------------------------------
-- When something changes (answers and redraws only: nothing here sends a request)
-------------------------------------------------------------------------------
local function showing() return B.ui ~= nil and (Host.current == "buy" or Host.current == "upgrades") end   -- (two views, one room)
-- an upgrade's live search came back: the live price against the scan's. Any other search of this tab that came back puts
-- the "Asking the auction house for ..." line back to the resting hint (it said "Asking" next to the answer)
Panoply:Listen("AUCTION_TRADE_SEARCH", function(res)
  if showing() and type(res) == "table" and res.purpose == "buy" and not (B.from and res.term == B.from.term) then
    local n = B.ui.note.panoplyFullText or B.ui.note:GetText() or ""
    if n:find("^Asking ") then B.Say("") end
  end
  local from = B.from
  if not (showing() and from and type(res) == "table" and res.purpose == "buy" and res.term == from.term) then return end
  B.Say(B.LiveNote(res, from))
end)
-- what the game answered to a Buy click
Panoply:Listen("AUCTION_TRADE_BUY", function(what, row)
  if not showing() or B.mode ~= "search" then return end
  local b = T.buy
  if what == "quoted" and b and b.item and b.row == row then
    local q = b.quote
    local who = q.owner and (" from " .. tostring(q.owner)) or ""
    if math.floor(q.unit + 0.5) ~= math.floor((row.unit or 0) + 0.5) then
      B.Say(("Cheapest now: %s (the list showed %s). Confirm buy buys it at that price."):format(money(q.total), money(row.unit)))
    else
      B.Say(("Cheapest: %s%s. Click Confirm buy to buy it."):format(money(q.total), who))
    end
  elseif what == "quoted" and b and not b.item and b.row == row and b.quote then
    -- A commodity's quote (Forever has no Total column: the game's price for the quantity asked is said here)
    B.Say(("The game asks %s for %s. Click Confirm buy to buy at that price."):format(money(b.quote.total), Auc.Commas(b.qty or 1)))
  elseif what == "unavailable" then B.Say(B.WORDS.noQuote, true)
  elseif what == "yours" then B.Say(B.WHY.yours, true)
  elseif what == "stale" then B.Say(B.WHY.stale, true)
  elseif what == "timeout" then B.Say(B.WORDS.timeout, true)
  elseif what == "completed" and row then B.Say(("Bought %s for %s."):format(row.name or "the item", money(row.paid)))
  end
end)
-- the Upgrades view follows the gear engine (its progress at most a few times a second), a new scan and the gold counted
B.PROGRESS_EVERY = 0.25
local function upgradesShowing() return showing() and B.mode == "upgrades" end
local function later()
  if B.wait then return end
  B.wait = true
  C.After(B.PROGRESS_EVERY, function()
    B.wait = nil
    if upgradesShowing() then Host:Refresh() end
  end)
end
Panoply:Listen("GEAR_CHANGED", function(_, what)
  if not upgradesShowing() then return end
  if what == "progress" then later() else Host:Refresh() end
end)
for _, ev in ipairs({ "AUCTION_RECORD_CHANGED", "AUCTION_SCAN_DONE" }) do
  Panoply:Listen(ev, function() if upgradesShowing() then later() end end)
end
Panoply:On("PLAYER_MONEY", function() if upgradesShowing() and Auc.View and Auc.View:AffordOnly() then Host:Refresh() end end)
Panoply:On("AUCTION_HOUSE_CLOSED", function() B.from = nil end)
