
-- Auctions: the Sell tab's Sell list (a view of the Sell tab of the one docked window).
-- The player decides, the add-on advises.
--   left   the sell list: every sellable bag item (not soulbound), best profit per post first (no verdict comes first any more),
--          items with no price last. Each row: a tick box, the item, and under its name the verdict (a hint only), the price each it
--          would be posted at and what one post leaves more than a vendor, under the headings ITEM, PRICE and VENDOR
--          (that number is "More than a vendor" on the card, the summary and the hint). A click on the row opens its card.
--          "Post next" posts the next TICKED row, one auction per click, at the price the row shows (the first click runs no search).
--   right  the item card of the picked item: its live listings (Trade.lua T:SellSearch: every price each, the quantity, the time
--          left, cheapest first, yours marked). Selecting the row IS the click: it runs the game Sell tab's own search, once (paced by
--          the game's ready check); the next page only when the listings list scrolls near its end. Until the live answer comes (or
--          when it never comes) the card shows the item's single auctions from the last full scan ("From the scan, N min ago",
--          Record.lua R.BagRows) or from your own search of it in the last 7 days (R.Searched), whichever is newer. A click on a listing puts (that price minus the "Undercut by" setting, 1 copper by default) in the price box; any
--          price can be typed. Then the verdict hint, the numbers of one post (price, the house's cut, cost, profit, deposit), the
--          price / stacks / quantity / length boxes and Post. With nothing picked: a summary of the verdicts.
-- Removed (each was our own restriction): the 5s "worth posting" lockout (only Post it rows could be posted by
-- Post next, and only a Post it card had the main button), the forced floor (a price under the floor was refused), the second
-- "Post anyway" click (a Vendor it row, a price under the vendor price or under half the usual), and waiting on the full scan.
-- A floor (off unless set) now only sets the suggested price and shows a hint; a typed price under it posts. Risky prices are a
-- red line on the card; one click posts.
-- Blizzard policy (Auc:Request, Trade.lua): picking, typing, ticking and re-sorting post nothing. Post sends ONE post per real
-- click (Stacks above 1 is still one PostAuction call on Era, like the game's own Create Auction button; default 1). After a post
-- the next one waits until the game has updated the bags (BAG_UPDATE_DELAYED, or a few seconds).
-- A post the game holds back for confirmation (Era, AUCTION_HOUSE_POST_WARNING) is not sent or recorded; the button then reads
-- "Confirm post" and the next click sends the same post confirmed.
-- a saved rule per item (Panoply.db.auctionItemRules[itemID], account wide): undercut by N copper (instead
-- of the "Undercut by" setting) for the automatic suggestion, a floor price, and "vendor it if the auction house leaves less than a
-- vendor after the deposit (as the game quotes it) and the cut (1e)". The same entry remembers the last stack size and length
-- posted for the item (the length as its tier code 12 / 24 / 48, like auctionSellHours; 1a turns it into real hours).
-- UNVERIFIED in a real client: filling the sell slot from a row click and quoting the deposit in the same click (Era),
-- the Forever shapes (one Quantity, PostCommodity / PostItem), which bag items the recipe data knows as crafted.
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local P = Panoply.Prices
local Auc = Panoply.Auctions
local T, V, Host = Auc.Trade, Auc.Verdict, Auc.Host
local S = { hours = 24, entries = {}, ticked = {} }
Auc.Sell = S
S.LIST_W = 306              -- 10 wider (a tick box on each row, and the price each and the profit both on its second line)
S.ROW_H = 42
-- The Sell list's column headings: the list sits under its title and a line of headings
S.LIST_X = 4                  -- the list's left inside its card
S.TICK_X = 2                  -- the row's tick box (Post next posts the ticked rows)
S.SLOT_X = 22                 -- the item's icon, right of the tick box
S.SLOT = 28
S.NAME_X = 56                 -- a row's name and verdict (right of the item's icon)
S.HEAD_Y = 27                 -- the headings' top, under the title
S.FIG_HEAD = "VENDOR"         -- the figure column's heading: "VS VENDOR" (79 px boxed at 1.3x) is wider than the 63 px column
S.FIG_TIP = "More than a vendor pays, after the house cut."
S.LIST_Y = 46                 -- the list's top, under the headings (was 28 with no headings)
S.BTN_GAP = 8                 -- the least room between two buttons on the card (tests/uirender.lua "buttons touch")
S.WAIT = 6                    -- seconds before a post stops waiting for the bags (nothing is sent by this)
S.LROW_H = 18                 -- one listing on the card
S.MIN_LROWS = 10              -- the card shows at least 10 listings without scrolling
S.CARD_SLOT = 24              -- the card's item picture (one header line: the picture, the name, what the bags hold, Rule)
S.HAVE_W = 116                -- "40 in your bags", at the right of the name
S.CAPTION_Y = 30              -- the listings' caption, under the card's one header line
S.MONEY_H = 17                -- one line of the money of one post, in 10 px text (16 px tall at 1.3x)
S.MONEY_LEFT = 176            -- the left label / amount pair of a money line (You ask, You get, Deposit)
S.MONEY_LABEL = 62            -- its label
S.MONEY_VAL = 100             -- the right pair's amount (House cut, Vendor pays, More than a vendor)
S.WHY = {
  busy = "A request is still on its way.", refused = "That click could not send the post.", stale = "The sell slot changed.",
  load = "The auction house would not take that item (soulbound, or not allowed here).",
  ["bad price or stack"] = "Check the price, the stack size and the stacks.",
  ["the sell slot is empty"] = "The sell slot is empty. Pick the item again.", ["not available"] = "This client cannot post that item here.",
  ["nothing loaded"] = "Pick the item again.",
}
local function money(c) return T.MoneyText(math.floor((c or 0) + 0.5)) end
-- the most one post can hold: one stack on Era (the game's own rule), any quantity you have on Forever (commodities)
local function maxStack(it)
  if T.Kind() == "modern" then return it.total end
  return math.min(it.total, math.max(1, it.stack))
end
-- a name short enough for a one-line message
local function short(name, n) name = tostring(name or "") if #name > (n or 22) then return name:sub(1, (n or 22) - 3) .. "..." end return name end
local function say(text, bad) if S.ui then S.Say(text, bad) end end

-------------------------------------------------------------------------------
-- The saved rule and memory of one item. Panoply.db.auctionItemRules[itemID] =
--   { undercut = copper|nil, floor = copper|nil, vendorIfWorse = true|nil, stack = n|nil, hours = 12|24|48|nil, t = when last changed }
-------------------------------------------------------------------------------
S.MAX_RULES = 500             -- items remembered; past it the one changed longest ago is forgotten
function S.Rules()
  if not Panoply.db then return {} end
  if type(Panoply.db.auctionItemRules) ~= "table" then Panoply.db.auctionItemRules = {} end
  return Panoply.db.auctionItemRules
end
function S.Rule(id)
  local r = id and S.Rules()[id]
  return type(r) == "table" and r or nil
end
-- does the entry carry a rule (not only the remembered stack and length)?
function S.HasRule(r) return r ~= nil and (r.undercut ~= nil or r.floor ~= nil or r.vendorIfWorse == true) end
local function ruleEntry(id)
  local all = S.Rules()
  local r = all[id]
  if type(r) ~= "table" then
    local n, oldK, oldT = 0, nil, nil
    for k, v in pairs(all) do
      n = n + 1
      local t = type(v) == "table" and tonumber(v.t) or 0
      if not oldT or t < oldT then oldK, oldT = k, t end
    end
    if n >= S.MAX_RULES and oldK ~= nil then all[oldK] = nil end
    r = {}
    all[id] = r
  end
  r.t = P.Now()
  return r
end
-- save the rule part (undercut, floor: copper or nil; vendorIfWorse: true or nil); all nil clears the rule
function S.SetRule(id, undercut, floor, vendorIfWorse)
  if not id then return end
  local r = ruleEntry(id)
  r.undercut, r.floor, r.vendorIfWorse = undercut, floor, vendorIfWorse and true or nil
  if not S.HasRule(r) and not r.stack and not r.hours then S.Rules()[id] = nil end
end
-- remember the stack size and length of a post
function S.Remember(id, stack, hours)
  if not id then return end
  local r = ruleEntry(id)
  r.stack = (tonumber(stack) and stack >= 1) and math.floor(stack) or nil
  r.hours = T.DUR[hours] and hours or nil
end
-- the length an item posts with: the picked item's buttons, else its remembered length, else the last length used (auctionSellHours)
function S.HoursFor(id)
  if id ~= nil and id == S.sel then return S.hours end
  local r = S.Rule(id)
  if r and T.DUR[r.hours] then return r.hours end
  return (Panoply.db and T.DUR[Panoply.db.auctionSellHours] and Panoply.db.auctionSellHours) or 24
end
-- the suggested price under `lowest`: the item's own undercut, else the setting
local function undercutFor(id, lowest)
  local r = S.Rule(id)
  if r and tonumber(r.undercut) then return T.Undercut(lowest, ("%dc"):format(r.undercut)) end
  return T.Undercut(lowest)
end
S.UndercutFor = undercutFor
local function setBox(box, text) Auc.Panel.SetBox(box, text) end
local function tint(fs, name)
  local c = Skin.colors[name] or Skin.colors.text
  fs:SetTextColor(c[1], c[2], c[3], 1)
end
-- A button that looks quiet but still takes the click (a post with no price yet): its click explains.
-- (Skin's SetDimmed draws a slash across an icon: that is for toggles, not for this.)
local function quiet(b, on)
  if b.disabled then return end
  tint(b.label, on and "dim" or (b.panoplyPrimary and "panel" or "text"))     -- the primary button keeps its dark label
  b.bg:SetAlpha(on and 0.7 or 1)
end

-------------------------------------------------------------------------------
-- What is known about one bag item (no frames, no requests)
-------------------------------------------------------------------------------
-- The live listings of the item, when the card's search for it has been answered (Trade.lua T.sell), else nil.
function S.Live(id)
  local s = T.sell
  if s and s.id == id and s.t and s.rows then return s end
  return nil
end
-- The price facts: lowest price each, how many are for sale, when it was seen, the price to suggest.
function S.Info(it)
  local info = { id = it.id }
  local live = S.Live(it.id)
  if live then                                    -- the card's live listings: the freshest word there is
    local low, n = nil, 0
    for _, r in ipairs(live.rows) do
      if not r.mine then
        n = n + (r.count or 1)
        if r.unit and (not low or r.unit < low) then low = r.unit end
      end
    end
    info.lowest, info.forSale, info.seenAt, info.age, info.checked, info.live = low, n, live.t, math.max(0, P.Now() - (live.t or P.Now())), true, true
    if low then info.suggest = undercutFor(it.id, low) end
  end
  local _, rec = P.Market(it.id, it.link)
  info.rec = rec
  if rec then
    info.source = rec.source
    if not info.checked then
      -- A scan price's age is the one scan stamp every screen shows (Prices.lua P.ScanStamp)
      info.age = rec.stampAge or rec.age
      if rec.source == "scan" and not rec.listed then      -- nobody had it for sale at the last full scan
        info.seenAt, info.lastSeen = rec.lastSeenAt, rec.lastSeen
        info.suggest = rec.lastSeen
      else
        info.lowest, info.forSale, info.seenAt = rec.price, rec.qty, rec.stamp or rec.at
        info.suggest = undercutFor(it.id, rec.price)
      end
    elseif not info.suggest then
      info.suggest = rec.lastSeen or rec.price        -- nobody else sells it now: the last price seen, as it is
    end
  end
  return info
end

-- One sell-list entry. over = { price, stack, stacks } to use the numbers typed in the boxes.
function S.Entry(it, over)
  over = over or {}
  local info = S.Info(it)
  local ce = P.CostEach(it.id)
  local rule = S.Rule(it.id)
  local stack = over.stack or (rule and tonumber(rule.stack) and math.min(rule.stack, maxStack(it)))
    or math.min(it.stack > 0 and it.stack or 1, it.total)
  local hours = S.HoursFor(it.id)
  local price = over.price or info.suggest
  -- the floor: a suggestion and a hint, never a block. With the market under it the suggested price is the floor;
  -- any typed price, under the floor too, is the price
  local floor = rule and tonumber(rule.floor)
  local belowFloor = floor and info.suggest and info.suggest < floor or false
  if belowFloor and not over.price then price = floor end
  local e = { item = it, id = it.id, name = it.name, icon = it.icon, quality = it.quality, have = it.total, info = info, ce = ce,
    stack = stack, stacks = over.stacks or 1, price = price, hours = hours, rule = rule, floor = floor }
  -- "vendor if worse": the deposit as the game quotes it for this one post (asked only when the rule is on; nil = it cannot say)
  local deposit
  if rule and rule.vendorIfWorse and price and price > 0 then deposit = T:DepositFor(it, hours, stack, price) end
  e.deposit = deposit
  -- The row and the hint the same comparison, one name, "More than a vendor": every item,
  -- crafted too, is weighed against what a vendor pays, so the verdict hint, the sort and the row's figure are one number. The cost
  -- to make (ce.cost) is no longer a figure of this tab.
  e.v = V.Compute({ price = price, stack = stack, vendor = ce.vendor, cost = ce.vendor, cut = P.AHCut(), worth = V.Worth(),
    vendorIfWorse = rule and rule.vendorIfWorse, deposit = deposit, belowFloor = belowFloor, floor = floor, suggest = info.suggest,
    lowest = info.lowest })
  e.crafted = ce.kind == "crafted"
  return e
end

-- What the number boxes say right now (nil for a box that is empty or not a number).
function S.Typed()
  local ui = S.ui
  if not ui then return {} end
  local function num(box)
    local n = tonumber(box:GetText() or "")
    return (n and n >= 1 and n == math.floor(n)) and n or nil
  end
  local text = ui.price:GetText() or ""
  return { price = T.ParseMoney(text), priceText = text, stack = num(ui.stack), stacks = num(ui.stacks) }
end

function S.Items() return T.BagItems() end

-- Rebuild the entries from the bags. keepOrder: leave the rows where they are (while a number is being typed).
function S.Build(keepOrder)
  local items = S.Items()
  local typed = S.Typed()
  local list = {}
  for _, it in ipairs(items) do
    local over
    if S.sel == it.id then over = { price = typed.price, stack = typed.stack, stacks = typed.stacks } end
    list[#list + 1] = S.Entry(it, over)
  end
  if keepOrder and #S.entries == #list then
    local pos = {}
    for i, e in ipairs(S.entries) do pos[e.id] = i end
    table.sort(list, function(a, b) return (pos[a.id] or 1e9) < (pos[b.id] or 1e9) end)
  else
    table.sort(list, V.ByProfit)            -- profit per post, best first; the verdict no longer sorts
  end
  S.entries = list
  return list
end
function S.Selected() for _, e in ipairs(S.entries) do if e.id == S.sel then return e end end end

-- The ticked rows (the ones Post next posts), in list order. skipDone: leave out the ones posted in this round.
function S.Ticked(skipDone)
  local out = {}
  for _, e in ipairs(S.entries) do
    if S.ticked[e.id] and not (skipDone and S.round and S.round[e.id]) then out[#out + 1] = e end
  end
  return out
end
function S.SetTick(id, on)
  S.ticked[id] = on and true or nil
  if not on and S.round then S.round[id] = nil end
  S.Refresh(true)
end

-------------------------------------------------------------------------------
-- Picking an item, its listings, posting
-------------------------------------------------------------------------------
-- Put the item in the game's sell slot (a local action, no request) so the game can quote the deposit.
function S.EnsureLoaded(it)
  if not it then return false end
  if T.sale and T.sale.item and T.sale.item.id == it.id then return true end
  return T:Load(it)
end

-- The picked item's listings: the ONE search of a selection (S.Pick only; Trade.lua T:SellSearch, paced by the game's ready check)
function S.Search(e)
  if not e then return false end
  local s = T.sell
  if s and s.id == e.id and (s.state == "waiting" or s.state == "asking" or s.state == "more") then return true end   -- already on its way
  return T:SellSearch(e.item)
end

function S.Pick(e)
  if not e then return end
  if S.sel == e.id then S.Search(e) S.Refresh(true) return end      -- the picked row again: its listings are asked for again
  if not T:Load(e.item) then
    say(S.WHY.load, true)
    return
  end
  S.sel, S.held, S.priceTouched = e.id, nil, false
  local r = S.Rule(e.id)
  S.hours = (r and T.DUR[r.hours]) and r.hours or S.HoursFor(nil)   -- the length this item was last posted with, else the last used
  local ui = S.ui
  local ne = S.Entry(e.item)
  setBox(ui.stack, tostring(ne.stack))
  setBox(ui.stacks, "1")
  setBox(ui.price, ne.price and T.MoneyText(ne.price) or "")
  S.FillRuleBox()
  S.Search(e)
  say("")
  S.Refresh(true)
end


-- A click on one of the card's listings: the price box gets that price minus the "Undercut by" setting (1 copper by
-- default; Trade.lua T.Undercut). Nothing is posted; any price can still be typed.
-- A click on a listing that is yours puts its own price in the box, with no undercut. (The automatic suggestion already skips your own listings.)
function S.UseListing(row)
  if not row or not row.unit or not S.ui then return end
  local p
  if row.mine then p = row.unit else p = T.Undercut(row.unit) end
  if not p then return end
  S.priceTouched = true
  setBox(S.ui.price, T.MoneyText(math.floor(p)))
  -- (fix pass: the note names no figure: the price is in the box, the listing in its row)
  if row.mine then say("Matched your own listing: never undercut.")
  else say(("Price set %s under the listing you clicked."):format(S.UndercutWords())) end
  S.Refresh(true)
end
-- the tooltip of a listing row: what its click puts in the price box
function S.ListingTip(mine)
  if mine then return "Puts this price in the price box: it is your own listing, so it is matched, never undercut. Nothing is posted by this click." end
  return "Puts this price minus your \"Undercut by\" setting in the price box. Nothing is posted by this click."
end
-- the "Undercut by" setting in words: "1c", "1%"
function S.UndercutWords() return tostring(Panoply.db and Panoply.db.auctionUndercut or "1c") end

local function sigOf(e) return ("%s:%d:%d:%d:%d"):format(tostring(e.id), e.price or 0, e.stack, e.stacks, e.hours) end

-- What may be wrong with a price, as one line (red on the card; it never stops the post). nil when nothing is.
function S.Risk(e)
  if not e or not e.price or e.price < 1 then return nil end
  if e.floor and e.price < e.floor then return ("Under your floor (%s)."):format(money(e.floor)) end
  local why, kind = T.TooLow(e.id, e.price)
  -- (the vendor price is in the card's table already: the line names no figure the card shows twice; half the usual price is shown
  -- nowhere else, so it keeps its figure)
  if kind == "vendor" then return "Below the vendor price." end
  if why then return (why:gsub("^%l", string.upper)) .. "." end
  if e.v and e.v.verdict == V.VENDOR and not e.v.ruleVendor then return "A vendor pays at least as much." end
  return nil
end

-- Post what an entry says: ONE real click, ONE request. how = "card" | "all".
-- Returns true when the post went out.
function S.Post(e, how)
  if not e then return false end
  local it = e.item
  if how == "card" then
    local t = S.Typed()
    if not t.price or t.price < 1 then say("Type the price like 1g 20s 5c (g, s and c, not a bare number).", true) return false end
    if not t.stack or t.stack > maxStack(it) then
      say(("%s must be a whole number from 1 to %d."):format(T.Kind() == "modern" and "Quantity" or "Stack size", maxStack(it)), true)
      return false
    end
    if not t.stacks or t.stacks * t.stack > it.total or (T.Kind() == "modern" and t.stacks > 1) then
      local most = T.Kind() == "modern" and 1 or math.floor(it.total / t.stack)
      say(("You have %d: at most %d stack%s of %d."):format(it.total, most, most == 1 and "" or "s", t.stack), true)
      return false
    end
  end
  if not e.price or e.price < 1 then say("No price yet. Pick it and type a price.", true) return false end
  local sig = sigOf(e)
  local confirm = S.held == sig
  local ok, why = T.Click(function()
    if not S.EnsureLoaded(it) then return false, "load" end
    return T:Post(e.stack, e.price, e.hours, confirm, e.stacks)
  end)
  if not ok then
    if why == "confirm" then
      S.held = sig
      say("The game wants you to confirm this post. Click Confirm post.", true)
    else
      S.held = nil
      say(S.WHY[why] or tostring(why), true)
    end
    S.Refresh(true)
    return false
  end
  S.held = nil
  local risk = S.Risk(e)
  say(("Posted %d x %s at %s each (%s)%s.%s"):format(e.stack * e.stacks, short(e.name, 22), money(e.price), T.DurLabel(e.hours),
    e.stacks > 1 and (", %d stacks"):format(e.stacks) or "", risk and (" " .. risk) or ""), risk ~= nil)
  Panoply:SetOption("auctionSellHours", e.hours)
  S.Remember(e.id, e.stack, e.hours)                -- task 3: this item's stack size and length next time
  -- the game empties the sell slot and changes the bags a moment later; the next post waits for that
  T.sale = nil
  S.waiting = (S.waiting or 0) + 1
  local token = S.waiting
  C.After(S.WAIT, function() if S.waiting == token then S.waiting = nil S.Refresh(true) end end)
  S.Refresh(true)
  return true
end

-- "Post next": the next TICKED row not yet posted in this round, at the price its row shows. ONE auction per click;
-- the click runs no search first.
function S.PostNext()
  local list = S.Ticked(true)
  if #list == 0 then S.round = nil list = S.Ticked(false) end
  local e = list[1]
  if not e then say("Tick the items Post next should post (the box at the left of each row).", true) return false end
  S.round = S.round or {}
  local ok = S.Post(e, "all")
  if ok then S.round[e.id] = true S.Refresh(true) end
  return ok
end

-------------------------------------------------------------------------------
-- The screen
-------------------------------------------------------------------------------
-- The note under Post next when nothing else is said: what the next click posts, else how to choose what it posts.
function S.NextLine()
  local e = S.Ticked(true)[1] or (not S.round and S.Ticked(false)[1])
  if e and e.price then
    return ("Next: %s, %d at %s each. One click posts one."):format(short(e.name, 18), e.stack * (e.stacks or 1), money(e.price))
  elseif e then
    return ("Next: %s has no price yet. Open it and type one."):format(short(e.name, 18))
  end
  return "Tick the items to post, then Post next posts one per click."
end
function S.Say(text, bad)
  local ui = S.ui
  if not ui then return end
  S.noteDefault = (text or "") == ""
  if S.noteDefault then
    text, bad = S.NextLine(), false
  end
  ui.note:SetText(text)
  tint(ui.note, bad and "warn" or "inkSoft")
end

local function build(body, W, H)
  local ui = {}
  S.ui = ui
  local PAD, TOP, LW = 10, 6, S.LIST_W
  local CW = W - 2 * PAD - LW - 10
  local HC = H - 2 * TOP                     -- the height of both cards
  ui.W, ui.H, ui.CW, ui.HC = W, H, CW, HC
  local U = Host
  -- left: the sell list
  local left = Skin.Card(body)
  left:SetSize(LW, HC); left:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -TOP)
  ui.left = left
  -- The title line is "SELL LIST" alone. The figure's heading is VENDOR, on the line of ITEM and PRICE over its own column: "VS VENDOR"
  -- is 75 px of words (79 in its box) at 1.3x and the column is 63, so VENDOR (55 of words, 59 in its box) is the heading that fits.
  -- The card, the summary and the hint keep the full name, "More than a vendor". The item count is no longer here: the summary counts the items, once.
  ui.listHead = U.Text(left, 10, -8, 90, 10, "inkSoft", "label")
  ui.listHead:SetText("SELL LIST")
  -- ITEM over the name (and the verdict hint under it), PRICE over the price the row posts at (Post next uses
  -- it), VENDOR over what one post leaves more than a vendor. Each heading stands over the same x as its cells (S.Columns
  -- lays both out from the words' widths).
  ui.heads = {
    item = U.Text(left, S.LIST_X + S.NAME_X, -S.HEAD_Y, 80, 10, "inkSoft", "label"),
    price = U.Text(left, 0, -S.HEAD_Y, 80, 10, "inkSoft", "label", "RIGHT"),
    figure = U.Text(left, 0, -S.HEAD_Y, 80, 10, "inkSoft", "label", "RIGHT"),
  }
  ui.heads.item:SetText("ITEM"); ui.heads.price:SetText("PRICE"); ui.heads.figure:SetText(S.FIG_HEAD)
  -- The figure heading is a FontString (Host.Text) and cannot take the mouse, so an invisible frame over it
  -- shows its tooltip (Skin.Tooltip plus EnableMouse and OnEnter/OnLeave, as other static labels do). ITEM and PRICE have none.
  local figHit = CreateFrame("Frame", nil, left)
  figHit:SetAllPoints(ui.heads.figure)
  figHit.panoplyLayoutSkip = true
  if figHit.EnableMouse then figHit:EnableMouse(true) end
  Skin.Tooltip(figHit, S.FIG_TIP)
  figHit:SetScript("OnEnter", function(f) if f.panoplyShowTip then f.panoplyShowTip() end end)
  figHit:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
  ui.heads.figureHit = figHit
  -- (hidden texts in the row's fonts, to measure the verdict names and the prices)
  ui.mVerdict = U.Text(left, 0, 0, 200, 10, "text", "label"); ui.mVerdict:Hide()
  ui.mPrice = U.Text(left, 0, 0, 200, 10, "text"); ui.mPrice:Hide()
  local listH = HC - S.LIST_Y - 28 - 4 - 34 - 6
  ui.list = Auc.Panel.List(left, LW - 12, listH, S.ROW_H, function(parent)
    local r = Auc.Panel.Row(parent)
    -- The tick box (Post next posts the ticked rows). Ticking posts nothing.
    r.tick = Skin.Check(r, "", { get = function() return r.entry ~= nil and S.ticked[r.entry.id] == true end,
      set = function(v) if r.entry then S.ticked[r.entry.id] = v and true or nil end end },
      function(v) if r.entry then S.SetTick(r.entry.id, v) end end)
    r.tick:ClearAllPoints(); r.tick:SetPoint("LEFT", r, "LEFT", S.TICK_X, 0)
    Skin.Tooltip(r.tick, "Post next", "Ticked: Post next posts this item, one auction per click, at the price this row shows. Ticking posts nothing.")
    r.slot = U.ItemSlot(r, S.SLOT)
    r.slot:SetPoint("LEFT", r, "LEFT", S.SLOT_X, 0)
    local RW = LW - 12 - 12
    r.name = U.Text(r, S.NAME_X, -3, RW - S.NAME_X - 6, 12, "text", "semi")
    r.verdict = U.Text(r, S.NAME_X, -22, 70, 10, "text", "label")
    r.price = U.Text(r, 120, -22, 70, 10, "text", nil, "RIGHT")
    r.profit = U.Text(r, 200, -22, RW - 200 - 6, 10, "text", "semi", "RIGHT")
    r.textR = RW - 6
    r:SetScript("OnClick", function(self) S.Pick(self.entry) end)
    Skin.Tooltip(r, "Open its card", "Its live listings, the verdict hint, the numbers of one post and Post. Nothing is posted by this click.")
    return r
  end)
  ui.list.sf:SetPoint("TOPLEFT", left, "TOPLEFT", S.LIST_X, -S.LIST_Y)
  ui.textR = LW - 12 - 12 - 6
  ui.postAll = Skin.Button(left, "Post next", LW - 20, 28, function() S.PostNext() end, "Post next",
    "Posts the next ticked item, one auction per click, at the price its row shows, with its own stack size and length. Nothing is searched first and nothing is posted by itself.")
  ui.postAll:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 10, 42)
  ui.note = U.Text(left, 10, 0, LW - 20, 10, "inkSoft")
  if ui.note.SetWordWrap then ui.note:SetWordWrap(true) end
  ui.note:SetHeight(34)
  ui.note:ClearAllPoints(); ui.note:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 10, 6)

  -- right: the card (picked item) and the summary (nothing picked)
  local x0 = PAD + LW + 10
  local right = Skin.Card(body)
  right:SetSize(CW, HC); right:SetPoint("TOPLEFT", body, "TOPLEFT", x0, -TOP)
  ui.right = right
  local function R(x, y, w, size, color, role, justify) return U.Text(right, x, y, w, size, color, role, justify) end

  -- summary (nothing picked)
  local sm = {}
  ui.summary = sm
  sm.head = Skin.Heading(right, 15, "Pick an item on the left")
  sm.head:SetPoint("TOPLEFT", right, "TOPLEFT", 12, -10); sm.head:SetWidth(CW - 24)
  if sm.head.SetWordWrap then sm.head:SetWordWrap(false) end
  sm.sub = R(12, -36, CW - 24, 11, "inkSoft")
  sm.rows = {}
  for i, v in ipairs({ V.POST, V.KEEP, V.VENDOR, V.SCAN }) do
    local row = { v = v }
    row.bg = right:CreateTexture(nil, "BACKGROUND")
    Skin.Round(row.bg, Skin.RADIUS.row, Skin.TEX.RFill)
    row.bg:SetVertexColor(Skin.colors.panel[1], Skin.colors.panel[2], Skin.colors.panel[3], 0.9)
    row.word = R(18, 0, 90, 12, V.COLOR[v], "semi")
    row.word:SetText(V.NAME[v])
    row.n = R(110, 0, 66, 12, "text", nil, "RIGHT")
    row.text = R(186, 0, CW - 186 - 16, 11, "inkSoft")
    sm.rows[i] = row
  end
  -- the k-th row shown (rows of verdicts no item has are hidden, so the shown ones move up)
  function sm.PlaceRow(row, k)
    local y = -60 - (k - 1) * 28
    row.bg:ClearAllPoints()
    row.bg:SetPoint("TOPLEFT", right, "TOPLEFT", 10, y); row.bg:SetPoint("BOTTOMRIGHT", right, "TOPRIGHT", -10, y - 24)
    for _, fs in ipairs({ row.word, row.n, row.text }) do
      local x = fs == row.word and 18 or fs == row.n and 110 or 186
      fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", right, "TOPLEFT", x, y - 3)
    end
  end
  for i, row in ipairs(sm.rows) do sm.PlaceRow(row, i) end
  sm.how = R(12, 0, CW - 24, 10, "inkSoft", "label")
  sm.how:SetText("HOW THE HINT IS WORKED OUT")
  sm.rules = {}
  for i = 1, 4 do sm.rules[i] = R(12, 0, CW - 24, 11, "inkSoft") end
  -- the hint's rules, under the last of the k rows shown
  function sm.PlaceRules(k)
    local hy = -60 - k * 28 - 4
    sm.how:ClearAllPoints(); sm.how:SetPoint("TOPLEFT", right, "TOPLEFT", 12, hy)
    for i, fs in ipairs(sm.rules) do fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", right, "TOPLEFT", 12, hy - 18 - (i - 1) * 20) end
  end
  sm.PlaceRules(4)

  -- the card (picked item). Every y is measured at 1.3x text (the layout checker), top to bottom. The listings get the most room
  -- (at least S.MIN_LROWS rows with no scrolling): a short header, the item's live
  -- listings (every row the card has room for; the rest scroll), then compact under them the verdict hint, the money of one post
  -- in three lines, and two lines of boxes with Post on the first.
  local cd = {}
  ui.card = cd
  cd.slot = U.ItemSlot(right, S.CARD_SLOT)
  cd.slot:SetPoint("TOPLEFT", right, "TOPLEFT", 10, -4)
  ui.ruleBtn = Skin.Button(right, "Rule", 64, 24, function() S.ToggleRule() end, "Rule for this item",
    "Your own rule for this item, saved for every character: undercut by, a floor price, and vendor it when a vendor pays more.")
  Skin.FitButton(ui.ruleBtn, 64)
  ui.ruleBtn:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, -4)
  local NX = 10 + S.CARD_SLOT + 8
  local textW = CW - NX - 10 - (ui.ruleBtn:GetWidth() or 64) - S.BTN_GAP
  local nameW = textW - S.HAVE_W - S.BTN_GAP
  cd.name = Skin.Heading(right, 14)
  cd.name:SetPoint("TOPLEFT", right, "TOPLEFT", NX, -3); cd.name:SetWidth(nameW)
  if cd.name.SetWordWrap then cd.name:SetWordWrap(false) end
  cd.name.cellW = nameW
  cd.stackLine = R(NX + nameW + S.BTN_GAP, -6, S.HAVE_W, 11, "text", nil, "RIGHT"); cd.stackLine.cellW = S.HAVE_W
  -- the listings: a caption (searched when, what a click does), the headings, the rows
  local LY = S.CAPTION_Y
  cd.caption = R(10, -LY, CW - 20, 10, "inkSoft"); cd.caption.cellW = CW - 20
  local LWW = CW - 20                          -- the listings' width (the list's scroll bar takes 12 of it)
  local cols = S.ListingCols(LWW - 12)
  cd.lcols = cols
  cd.lh = {
    price = R(10 + cols.priceR - cols.priceW, -(LY + 15), cols.priceW, 10, "inkSoft", "label", "RIGHT"),
    qty = R(10 + cols.qtyR - cols.qtyW, -(LY + 15), cols.qtyW, 10, "inkSoft", "label", "RIGHT"),
    left = R(10 + cols.leftX, -(LY + 15), cols.leftW, 10, "inkSoft", "label"),
    mine = R(10 + cols.mineX, -(LY + 15), cols.mineW, 10, "inkSoft", "label"),
  }
  cd.lh.price:SetText("PRICE EACH"); cd.lh.qty:SetText("QUANTITY"); cd.lh.left:SetText("TIME LEFT"); cd.lh.mine:SetText("YOURS")
  -- the fixed part under the listings: air, the hint (22), air, the money (3 lines), air, the price line with Post (26), the
  -- quantity line (22), air (at 1.3x text on a 1024x668 screen this leaves exactly S.MIN_LROWS rows: tests/sellfarm_sell_tests.lua)
  local below = 4 + 22 + 3 + 3 * S.MONEY_H + 4 + 26 + 22 + 4
  local rowsTop = LY + 31
  local nRows = math.max(1, math.floor((HC - rowsTop - below) / S.LROW_H))
  cd.nRows = nRows
  cd.listings = Auc.Panel.List(right, LWW, nRows * S.LROW_H, S.LROW_H, function(parent)
    local r = Auc.Panel.Row(parent)
    r.price = Auc.Panel.Cell(r, cols.priceR - cols.priceW, cols.priceW, "RIGHT", 11)
    r.qty = Auc.Panel.Cell(r, cols.qtyR - cols.qtyW, cols.qtyW, "RIGHT", 11)
    r.left = Auc.Panel.Cell(r, cols.leftX, cols.leftW, "LEFT", 11)
    r.mine = Auc.Panel.Cell(r, cols.mineX, cols.mineW, "LEFT", 11)
    r:SetScript("OnClick", function(self) S.UseListing(self.listing) end)
    Skin.Tooltip(r, "Use this price", S.ListingTip(false))
    return r
  end)
  cd.listings.sf:SetPoint("TOPLEFT", right, "TOPLEFT", 10, -rowsTop)
  cd.listings.sf.panoplyOnScroll = function(_, v) S.MaybeMore(v) end      -- the next page only when the list needs it
  -- what the listings area says while it has no rows (asking, nobody lists it, not available here; and the last scan)
  cd.empty = R(14, -(rowsTop + 1), LWW - 8, 10, "inkSoft"); cd.empty.cellW = LWW - 8
  if cd.empty.SetWordWrap then cd.empty:SetWordWrap(true) end
  cd.empty:SetHeight(cd.listings.h - 2)
  local y = rowsTop + cd.listings.h + 4
  -- the verdict hint: a flat tinted strip, the verdict word and one line why (or, in red, what may be wrong with the price)
  cd.strip = CreateFrame("Frame", nil, right)
  cd.strip:SetPoint("TOPLEFT", right, "TOPLEFT", 10, -y); cd.strip:SetSize(CW - 20, 22)
  cd.stripBg, cd.stripLine = Skin.Box(cd.strip, "S", { fill = Skin.colors.inkSoft, fillA = 0.14, line = Skin.colors.inkSoft, lineA = 0.55 })
  cd.verdict = U.Text(cd.strip, 8, -1, 84, 12, "done", "semi"); cd.verdict.cellW = 84
  cd.sentence = U.Text(cd.strip, 98, -2, CW - 20 - 98 - 8, 11, "text"); cd.sentence.cellW = CW - 20 - 98 - 8
  y = y + 22 + 3
  -- the money of one post ("You get X" after the house cut and "Y more than a vendor"; the vendor
  -- difference is never called profit): three lines of two label / amount pairs, every amount for the whole post
  --   You ask   3g 74s 60c   House cut (5%)        -18s 73c
  --   You get   3g 55s 87c   Vendor pays           1g 40s       (crafted the same, small pass)
  --   Deposit   1s 50c       More than a vendor    +2g 15s 87c
  ui.numbersY = y
  local LP = S.MONEY_LEFT                  -- the left pair's width
  local x2 = 10 + LP + 14                  -- the right pair's left
  local RP = CW - 10 - x2                  -- the right pair's width
  cd.mLab, cd.mVal = {}, {}
  for i = 1, 3 do
    local yy = -(y + (i - 1) * S.MONEY_H)
    cd.mLab[i] = { R(10, yy, S.MONEY_LABEL, 10, "inkSoft"), R(x2, yy, RP - S.MONEY_VAL - 6, 10, "inkSoft") }
    cd.mVal[i] = { R(10 + S.MONEY_LABEL, yy, LP - S.MONEY_LABEL, 10, "text", nil, "RIGHT"), R(CW - 10 - S.MONEY_VAL, yy, S.MONEY_VAL, 10, "text", nil, "RIGHT") }
    for j = 1, 2 do cd.mLab[i][j].cellW = cd.mLab[i][j]:GetWidth() cd.mVal[i][j].cellW = cd.mVal[i][j]:GetWidth() end
  end
  y = y + 3 * S.MONEY_H + 4
  -- inputs: the price (and Post at the right), then the quantity and the length
  local iy = -y
  cd.priceL = R(10, iy - 3, 80, 11, "inkSoft"); cd.priceL:SetText("Price each")
  ui.price = Auc.Panel.PlainBox(right, 112, 22, "1g 20s 5c", function(self, user)
    -- (a typed price: the note that named the last listing's price would no longer be true)
    if user then S.priceTouched = true S.Say("") S.Refresh(true) end
  end)
  ui.price:SetPoint("TOPLEFT", right, "TOPLEFT", 92, iy)
  cd.suggest = Skin.Button(right, "Suggested", 84, 22, function() S.Suggested() end, "Suggested price",
    "Puts the suggested price back in the box: your \"Undercut by\" under the lowest price somebody else asks.")
  -- Every button as wide as its words need, S.BTN_GAP between
  -- two buttons (the layout checker's rule "buttons touch", tests/uirender.lua)
  Skin.FitButton(cd.suggest, 84)
  cd.suggest:SetPoint("LEFT", ui.price, "RIGHT", S.BTN_GAP, 0)
  -- the action: Post (the card's one main action, the same on every card), at the right of the price line
  local postX = 92 + 112 + S.BTN_GAP + (cd.suggest:GetWidth() or 84) + 2 * S.BTN_GAP
  ui.post = Skin.Button(right, "Post", CW - 10 - postX, 24, function() S.Post(S.Selected(), "card") end, "Post",
    "Posts the stacks above at this price. One click sends one post. Nothing is posted by itself. The deposit is held by the auction house and comes back when the item sells.")
  ui.post:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, iy + 1)
  local iy2 = iy - 26
  cd.stackL = R(10, iy2 - 3, 80, 11, "inkSoft"); cd.stackL:SetText("Stack size")
  ui.stack = Auc.Panel.PlainBox(right, 52, 22, "1", function(self, user) if user then S.Refresh(true) end end)
  ui.stack:SetPoint("TOPLEFT", right, "TOPLEFT", 92, iy2)
  cd.max = Skin.Button(right, "Max", 44, 22, function() S.Max() end, "Biggest stack", "The most one auction can hold (the stack size of this item, or what your bags have).")
  cd.max:SetPoint("LEFT", ui.stack, "RIGHT", S.BTN_GAP, 0)
  -- the lengths, right-aligned, each as wide as its words; then (Classic auction house only) the number of stacks left of them
  ui.dur = {}
  local leftmost
  for i = #T.HOURS, 1, -1 do
    local h = T.HOURS[i]
    local label = T.DurLabel(h)
    local b = Skin.Button(right, label, 40, 22, function() S.hours = h Panoply:SetOption("auctionSellHours", h) S.Refresh(true) end, label,
      "How long the auction runs. A longer auction costs a bigger deposit.")
    Skin.FitButton(b, 40)
    if leftmost then b:SetPoint("RIGHT", leftmost, "LEFT", -S.BTN_GAP, 0) else b:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, iy2) end
    leftmost = b
    ui.dur[h] = b
  end
  ui.stacks = Auc.Panel.PlainBox(right, 40, 22, "1", function(self, user) if user then S.Refresh(true) end end)
  ui.stacks:SetPoint("RIGHT", leftmost, "LEFT", -S.BTN_GAP, 0)
  cd.stacksL = R(0, 0, 50, 11, "inkSoft", nil, "RIGHT")
  cd.stacksL:ClearAllPoints(); cd.stacksL:SetPoint("RIGHT", ui.stacks, "LEFT", -6, 0)
  cd.stacksL:SetText("Stacks")
  -- task 3: the item's rule. The Rule button swaps the listings, the hint and the money of one post for the rule box.
  local RW = CW - 20
  local rb = CreateFrame("Frame", nil, right)
  rb:SetPoint("TOPLEFT", right, "TOPLEFT", 10, -LY); rb:SetSize(RW, ui.numbersY + 3 * S.MONEY_H - LY - 2)
  rb.bg, rb.line = Skin.Box(rb, "S", { fill = Skin.colors.panel, fillA = 0.9, line = Skin.colors.hairline, lineA = 1 })
  ui.ruleBox = rb
  local function RT(x, yy, w, size, color, role, justify) return U.Text(rb, x, yy, w, size, color, role, justify) end
  rb.head = RT(8, -6, 170, 10, "inkSoft", "label"); rb.head:SetText("RULE FOR THIS ITEM")
  rb.state = RT(184, -6, RW - 184 - 8, 10, "inkSoft", nil, "RIGHT"); rb.state.cellW = RW - 184 - 8
  -- "Undercut by" 8 wider (it ran into its box at 1.3x text), the boxes after it 8 further right
  rb.underL = RT(8, -27, 92, 11, "inkSoft"); rb.underL:SetText("Undercut by")
  rb.under = Auc.Panel.PlainBox(rb, 64, 22, "1c", function(self, user) if user then S.RuleTyped() end end)
  rb.under:SetPoint("TOPLEFT", rb, "TOPLEFT", 102, -24)
  rb.floorL = RT(174, -27, 48, 11, "inkSoft", nil, "RIGHT"); rb.floorL:SetText("Floor")
  rb.floor = Auc.Panel.PlainBox(rb, 130, 22, "none", function(self, user) if user then S.RuleTyped() end end)
  rb.floor:SetPoint("TOPLEFT", rb, "TOPLEFT", 228, -24)
  S.ruleVendor = false
  rb.vendor = Skin.Check(rb, "Vendor it when a vendor pays more", { get = function() return S.ruleVendor end,
    set = function(v) S.ruleVendor = v and true or false end }, function() S.RuleTyped() end,
    "Vendor it if the auction house price, after the deposit the game quotes and the house's cut, is below what a vendor pays.")
  rb.vendor:SetPoint("TOPLEFT", rb, "TOPLEFT", 8, -51)
  rb.vendor:FitLabel(RW - 16 - 27)
  rb.save = Skin.Button(rb, "Save rule", 90, 22, function() S.SaveRule() end, "Save rule", "Saves this rule for the item, for every character. Nothing is posted.")
  rb.save:SetPoint("TOPLEFT", rb, "TOPLEFT", 8, -78)
  rb.clear = Skin.Button(rb, "Clear", 64, 22, function() S.ClearRule() end, "Clear rule", "Forgets this item's rule (its last stack size and length stay).")
  rb.clear:SetPoint("LEFT", rb.save, "RIGHT", S.BTN_GAP, 0)
  local hx = 8 + 90 + S.BTN_GAP + 64 + 8
  rb.hint = RT(hx, -82, RW - hx - 8, 10, "inkSoft"); rb.hint.cellW = RW - hx - 8
  rb:Hide()
  S.Say("")
end

-- The columns of a listing row (row coordinates): the price each and the quantity right-aligned, the time left and
-- "yours" left-aligned. w: the row's width.
function S.ListingCols(w)
  local priceW, qtyW, leftW = 104, 70, 110
  local priceR = priceW
  local qtyR = priceR + 18 + qtyW
  local leftX = qtyR + 18
  local mineX = leftX + leftW + 10
  return { priceW = priceW, priceR = priceR, qtyW = qtyW, qtyR = qtyR, leftX = leftX, leftW = leftW, mineX = mineX, mineW = math.max(40, w - mineX - 4) }
end

-------------------------------------------------------------------------------
-- The rule box (task 3). Typing sends nothing; Save rule writes Panoply.db.auctionItemRules; nothing is ever posted from here.
-------------------------------------------------------------------------------
-- a copper amount typed in a rule box: "1g 20s", "15c", or (bare = true) a bare number of copper; "" = none.
-- Returns the copper (or nil) and whether the text was readable.
function S.RuleMoney(text, bare)
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return nil, true end
  local n = bare and tonumber(text)
  if n then
    if n >= 0 and n == math.floor(n) then return n, true end
    return nil, false
  end
  local c = T.ParseMoney(text)
  return c, c ~= nil
end
function S.FillRuleBox()
  local rb = S.ui and S.ui.ruleBox
  if not rb then return end
  local r = S.Rule(S.sel)
  setBox(rb.under, r and tonumber(r.undercut) and T.MoneyText(r.undercut) or "")
  setBox(rb.floor, r and tonumber(r.floor) and T.MoneyText(r.floor) or "")
  if rb.under.placeholder then rb.under.placeholder:SetText(S.UndercutWords()) end
  S.ruleVendor = r ~= nil and r.vendorIfWorse == true
  rb.vendor:Refresh()
  S.ruleDirty = false
end
function S.RuleTyped() S.ruleDirty = true S.Refresh(true) end
function S.ToggleRule()
  if not S.Selected() then return end
  S.ruleOpen = not S.ruleOpen
  if S.ruleOpen then S.FillRuleBox() end
  S.Refresh(true)
end
-- after a rule changes, the price box follows it unless a price was typed by hand
local function followPrice(e)
  if S.priceTouched then return end
  local ne = S.Entry(e.item)
  setBox(S.ui.price, ne.price and T.MoneyText(ne.price) or "")
end
S.FollowPrice = followPrice
function S.SaveRule()
  local e = S.Selected()
  local rb = S.ui and S.ui.ruleBox
  if not e or not rb then return end
  local under, okU = S.RuleMoney(rb.under:GetText(), true)
  local floor, okF = S.RuleMoney(rb.floor:GetText(), false)
  if not okU then say("Undercut by: a number of copper, or like 1s 5c.", true) return end
  if not okF or (floor and floor < 1) then say("Floor: type it like 1g 20s 5c, or leave it empty.", true) return end
  S.SetRule(e.id, under, floor, S.ruleVendor)
  S.ruleDirty = false
  followPrice(e)
  say(("Rule saved for %s."):format(short(e.name, 22)))
  S.Refresh(true)
end
function S.ClearRule()
  local e = S.Selected()
  if not e then return end
  S.SetRule(e.id, nil, nil, nil)
  S.FillRuleBox()
  followPrice(e)
  say(("Rule cleared for %s."):format(short(e.name, 22)))
  S.Refresh(true)
end
-- the box's top line (saved / not saved yet / no rule) and the remembered stack and length
function S.RefreshRuleBox(e)
  local rb = S.ui.ruleBox
  local r = e.rule
  local text, color
  if S.ruleDirty then text, color = "not saved yet", "warn"
  elseif S.HasRule(r) then text, color = "saved", "done"
  else text, color = "no rule: the settings apply", "inkSoft" end
  Host.Fit(rb.state, text, rb.state.cellW, 10, color)
  local mem = {}
  if r and tonumber(r.stack) then mem[#mem + 1] = ("stack %d"):format(r.stack) end
  if r and T.DUR[r.hours] then mem[#mem + 1] = T.DurLabel(r.hours) end
  Host.Fit(rb.hint, #mem > 0 and ("Last post: " .. table.concat(mem, ", ")) or "Keeps the stack and length you post.", rb.hint.cellW, 10, "inkSoft")
end


function S.Suggested()
  local e = S.Selected()
  if not e then return end
  S.priceTouched = false
  local ne = S.Entry(e.item)
  setBox(S.ui.price, ne.price and T.MoneyText(ne.price) or "")
  S.Refresh(true)
end
function S.Max()
  local e = S.Selected()
  if not e then return end
  setBox(S.ui.stack, tostring(maxStack(e.item)))
  S.Refresh(true)
end

-------------------------------------------------------------------------------
-- Drawing (reads the entries; sends nothing)
-------------------------------------------------------------------------------
local function paintStrip(cd, v)
  local name = V.COLOR[v] or "inkSoft"
  local c = Skin.colors[name]
  cd.stripBg:SetVertexColor(c[1], c[2], c[3], 0.14)
  cd.stripLine:SetVertexColor(c[1], c[2], c[3], 0.55)
  tint(cd.verdict, name)
end

-- What one post leaves more than a vendor pays for the stack (the row's figure is the card's "More than
-- a vendor", for every item; an item no vendor buys: all of You get). nil with no price. Small pass: a crafted item's verdict, hint
-- and card weigh the same vendor difference (S.Entry).
function S.OverVendor(v)
  if v.net == nil then return nil end
  return v.overVendor or v.net
end
-- The figure of one post on a row, and its colour: more than a vendor, signed (green only on Post it, red under a vendor), "no price yet".
function S.RowFigure(v)
  local f = S.OverVendor(v)
  if f == nil then return "no price yet", "inkSoft" end
  if f < 0 then return V.Signed(f), "loss" end
  return V.Signed(f), v.verdict == V.POST and "done" or "text"
end
S.ROW_GAP = 8                 -- the least air between the parts of a row's second line
S.FIG_GAP = 18                -- before a right-aligned column, a column gap (the layout checker's 16, with the font's rounding)
-- The columns of a row's second line, the same for every row so the headings can stand over them: the
-- verdict (as wide as the widest verdict name), the price each (right-aligned, as wide as the widest price or its heading), the
-- profit (right-aligned) in what is left. Measured from the words, so it holds at any text size.
-- Returns { verdictW, priceX, priceW, figX, figW, itemW, priceHeadW, figHeadW } in row coordinates.
function S.Columns(entries)
  local ui = S.ui
  local vw = 0
  for _, k in ipairs({ V.POST, V.KEEP, V.VENDOR, V.SCAN }) do
    ui.mVerdict:SetText(V.NAME[k]); vw = math.max(vw, Skin.TextWidth(ui.mVerdict))
  end
  vw = math.ceil(vw) + 1
  -- (a heading's box holds its words with the font's rounding, as Panel.Put: to 96% of the box)
  local function boxW(fs) return math.ceil(Skin.TextWidth(fs) / Auc.Panel.PUT_FIT) + 1 end
  local itemW, priceHeadW, figHeadW = boxW(ui.heads.item), boxW(ui.heads.price), boxW(ui.heads.figure)
  local pw = priceHeadW
  for _, e in ipairs(entries or {}) do
    ui.mPrice:SetText(e.price and money(e.price) or "-")
    pw = math.max(pw, math.ceil(Skin.TextWidth(ui.mPrice) / Auc.Panel.MONEY_FIT) + 1)
  end
  local px = math.max(S.NAME_X + vw, S.NAME_X + itemW) + S.ROW_GAP
  -- (the price column never takes more than its share: a very long price is drawn smaller by Panel.PutMoney)
  pw = math.min(pw, math.floor((ui.textR - px - S.FIG_GAP) * 0.55))
  local fx = px + pw + S.FIG_GAP
  return { verdictW = vw, priceX = px, priceW = pw, figX = fx, figW = ui.textR - fx, itemW = itemW, priceHeadW = priceHeadW, figHeadW = figHeadW }
end
local function placeHeads(ui, col)
  local h = ui.heads
  h.item:SetWidth(col.itemW); h.item.cellW = col.itemW
  local pr = S.LIST_X + col.priceX + col.priceW
  h.price:ClearAllPoints(); h.price:SetPoint("TOPLEFT", ui.left, "TOPLEFT", pr - col.priceHeadW, -S.HEAD_Y)
  h.price:SetWidth(col.priceHeadW); h.price.cellW = col.priceHeadW
  h.figure:ClearAllPoints(); h.figure:SetPoint("TOPLEFT", ui.left, "TOPLEFT", S.LIST_X + ui.textR - col.figHeadW, -S.HEAD_Y)
  h.figure:SetWidth(col.figHeadW); h.figure.cellW = col.figHeadW
end
local function fillRow(r, e)
  r.entry = e
  r.tick:Refresh()
  r.slot:Set(e.icon, e.quality, (e.item and e.item.link) or e.id)
  Auc.Panel.Put(r.name, e.name)
  local v = e.v
  local col = S.cols or S.Columns({ e })
  r.verdict:SetText(V.NAME[v.verdict]); tint(r.verdict, V.COLOR[v.verdict])
  r.verdict:SetWidth(col.verdictW); r.verdict.cellW = col.verdictW
  r.price:ClearAllPoints(); r.price:SetPoint("TOPLEFT", r, "TOPLEFT", col.priceX, -22)
  r.price:SetWidth(col.priceW); r.price.cellW = col.priceW
  Auc.Panel.PutMoney(r.price, e.price and money(e.price) or "-")
  tint(r.price, e.price and "text" or "inkSoft")
  local text, color = S.RowFigure(v)
  r.profit:ClearAllPoints(); r.profit:SetPoint("TOPLEFT", r, "TOPLEFT", col.figX, -22)
  r.profit:SetWidth(col.figW); r.profit.cellW = col.figW
  -- (money is never cut: a long amount is drawn a little smaller, Panel.PutMoney)
  if S.OverVendor(v) then Auc.Panel.PutMoney(r.profit, text) else Host.Fit(r.profit, text, math.floor(col.figW * Auc.Panel.PUT_FIT), 10, color, "semi") end
  tint(r.profit, color)
  r:SetSelected(S.sel == e.id)
end

local function refreshSummary(sm, entries)
  local n, sum = {}, {}
  for _, e in ipairs(entries) do
    local k = e.v.verdict
    n[k] = (n[k] or 0) + 1
    if k == V.POST then sum[k] = (sum[k] or 0) + (S.OverVendor(e.v) or 0)
    elseif k == V.VENDOR then sum[k] = (sum[k] or 0) + e.v.vendorStack end
  end
  local text = {
    post = ("%s more than a vendor"):format(V.Signed(sum.post or 0)),
    keep = "a hint to wait for a better price",
    vendor = ("%s from a vendor"):format(money(sum.vendor or 0)),
    scan = "open one to see its listings",
  }
  -- A verdict no item has gets no row; the rows that are
  -- left move up, and the hint's rules follow under the last one
  local shown = 0
  for _, row in ipairs(sm.rows) do
    local c = n[row.v] or 0
    local on = c > 0 and sm.on
    for _, part in ipairs({ row.bg, row.word, row.n, row.text }) do if on then part:Show() else part:Hide() end end
    if on then
      shown = shown + 1
      sm.PlaceRow(row, shown)
      row.n:SetText(("%d item%s"):format(c, c == 1 and "" or "s"))
      row.text:SetText(text[row.v])
    end
    row.shown = on
  end
  sm.PlaceRules(shown)
  local worth = money(V.Worth())
  sm.rules[1]:SetText(("Post it: after the cut, at least %s more than a vendor."):format(worth))
  sm.rules[2]:SetText(("Keep it: less than %s more than a vendor."):format(worth))
  sm.rules[3]:SetText("Vendor it: a vendor pays as much as the cut leaves you.")
  -- (small pass: no crafted rule; a crafted item is weighed against a vendor like any other, S.Entry)
  sm.rules[4]:SetText("Only hints: anything posts at any price, one click.")
end

-- The listings area of the card: the caption, the rows (or what it says while there are none)
-- The item's single auctions while no live answer is here: the last full scan's (Record.lua R.BagRows, memory only) or your own search
-- of it (R.Searched, kept 7 days), the newer of the two, as listing rows. nil when there are none.
function S.Fallback(e)
  local Rec = Auc.Record
  if not (e and Rec and Rec.BagRows and Rec.Searched) then return nil end
  local key = P.ItemKey(e.id, e.item and e.item.link)
  local bag = Rec.BagRows(e.id)
  local srch = Rec.Searched(key) or (key ~= e.id and Rec.Searched(e.id)) or nil
  local pick, src
  if bag and #bag.rows > 0 and (not srch or #srch.rows == 0 or (bag.t or 0) >= (srch.t or 0)) then pick, src = bag, "scan"
  elseif srch and #srch.rows > 0 then pick, src = srch, "search" end
  if not pick then return nil end
  local modern = T.Kind() ~= "classic"
  local rows = {}
  for _, x in ipairs(pick.rows) do
    local b = tonumber(x.band) or 0
    rows[#rows + 1] = { unit = x.unit, count = x.stack, band = b > 0 and (modern and b - 1 or b) or nil, kind = modern and "modern" or "classic",
      mine = x.mine and true or false, from = src }
  end
  return { rows = rows, t = pick.t, src = src, bidOnly = pick.bidOnly }
end
-- what the selected item's live search is doing, in a few words (after "From the scan, N min ago.")
local function liveWords(mine, short)
  local st = mine and mine.state
  if st == "waiting" then return short and "Waiting for the auction house..." or "Waiting for the auction house to be ready..." end
  if st == "asking" or st == "more" then return short and "Asking for live listings..." or "Asking the auction house for every listing..." end
  if st == "unavailable" then return short and "No live listings on this client." or "Live listings are not available on this client." end
  if st == "unknown" then return short and "Item not loaded yet: click again." or "The game has not loaded this item yet. Click it again in a moment." end
  if st == "timeout" then return short and "Live search: no answer. Click again." or "No answer from the auction house. Click the item again to ask." end
  return short and "Click the item for live listings." or "Click the item to ask the auction house for its listings."
end
S.LiveWords = liveWords
-- the next page of the live listings, when the list is scrolled to within T.SELL_MORE_AT rows of its end (like the game's own list)
function S.MaybeMore(v)
  local ui = S.ui
  local s = S.sel and S.Live(S.sel)
  if not ui or not s or s.full then return end
  local L = ui.card.listings
  local below = (L.count or 0) - math.floor(((v or 0) + L.h) / S.LROW_H)
  if below < T.SELL_MORE_AT then T:SellMore(S.sel) end
end
local function refreshListings(cd, e)
  local s = S.Live(e.id)
  local cur = T.sell
  local mine = cur and cur.id == e.id and cur or nil
  local fb = (not s) and S.Fallback(e) or nil
  local rows = s and s.rows or (fb and fb.rows) or {}
  cd.listings:Set(rows, function(r, l)
    r.listing = l
    r.tip, r.tipBody = l.mine and "Match your price" or "Use this price", S.ListingTip(l.mine)
    Auc.Panel.PutMoney(r.price, money(l.unit))
    tint(r.price, l.mine and "inkSoft" or "text")
    Auc.Panel.Put(r.qty, Auc.Commas(l.count or 0))
    Auc.Panel.Put(r.left, T.LeftText(l))
    Auc.Panel.Put(r.mine, l.mine and "yes" or "")
    tint(r.mine, "highlight")
  end)
  local under = S.UndercutWords()
  local cap
  if s and #rows > 0 then
    local more = (mine and (mine.state == "more" or mine.state == "asking")) and ", asking for more" or ""
    local bid = (s.bidOnly or 0) > 0 and (", %d bid only"):format(s.bidOnly) or ""
    cap = ("Searched %s%s%s. Click a listing to ask %s under it (yours: matched)."):format(V.Ago(math.max(0, P.Now() - (s.t or P.Now()))), more, bid, under)
  elseif s then
    cap = ("Searched %s: nobody else lists it now."):format(V.Ago(math.max(0, P.Now() - (s.t or P.Now()))))
  elseif fb then
    -- the scan's (or your saved search's) rows stay on the card whatever the live search does, a give-up too
    local age = V.Ago(math.max(0, P.Now() - (fb.t or P.Now())), true)
    cap = ("%s, %s. %s"):format(fb.src == "scan" and "From the scan" or "From your search", age, liveWords(mine, true))
  else
    cap = liveWords(mine, false)
  end
  -- (9: the caption sits 15 px over the headings; at 1.3x text a 10 px line is taller than that. The live caption was already drawn
  -- at 9 there, being longer: every caption now has that one size)
  Host.Fit(cd.caption, cap, math.floor(cd.caption.cellW * Auc.Panel.PUT_FIT), 9, "inkSoft")
  local open = not S.ruleOpen                     -- (the rule box stands in the listings' place while it is open)
  for _, h in pairs(cd.lh) do if #rows > 0 and open then h:Show() else h:Hide() end end
  if #rows > 0 or not open then cd.empty:SetText("") cd.empty:Hide() if #rows > 0 then return end end
  -- no rows: the last scan's word, when there is one
  local info = e.info
  local text
  if info.rec and not info.live then
    local age = info.age and V.Ago(info.age) or "age unknown"
    if info.lowest then
      text = ("Last scan, %s: lowest %s each, %s for sale."):format(age, money(info.lowest), Auc.Commas(info.forSale or 0))
    elseif info.lastSeen then
      text = ("Last scan, %s: none listed. Last seen at %s."):format(age, money(info.lastSeen))
    end
  elseif not info.rec and not info.live then
    text = "No price on file for this item."
  end
  if not open then return end
  cd.empty:Show()
  Host.FitPara(cd.empty, text or "", cd.listings.h - 2, 10, "inkSoft")
end

local function refreshCard(cd, e)
  local ui = S.ui
  local it, v, ce = e.item, e.v, e.ce
  cd.slot:Set(e.icon, e.quality, (e.item and e.item.link) or e.id)
  Host.FitName(cd.name, e.name, cd.name.cellW, 14)
  local modern = T.Kind() == "modern"

  -- How many one post sells is in the box below and on the Post button ("Post 20"); this line says only what the bags hold
  Host.Fit(cd.stackLine, ("%s in your bags"):format(Auc.Commas(it.total)), cd.stackLine.cellW, 11, "text")
  refreshListings(cd, e)
  -- the verdict hint, or in red what may be wrong with the price (it never stops the post)
  cd.verdict:SetText(V.NAME[v.verdict])
  paintStrip(cd, v.verdict)
  -- the deposit, as the game quotes it for the typed numbers (a local quote: the item sits in the sell slot; no request)
  local dep
  if not S.waiting and not (T.sale and T.sale.item and T.sale.item.id == it.id) then S.EnsureLoaded(it) end   -- local: no request
  if T.sale and T.sale.item and T.sale.item.id == it.id then
    local t = S.Typed()
    if t.price and t.stack then dep = T:Deposit(e.hours, t.stack, t.price, t.stacks or 1) end
  end
  -- what posting gains over a vendor (crafted too: small pass); nil when no vendor buys it or there is no price
  local gain = v.price and v.overVendor or nil
  local depOver = dep and gain and gain > 0 and dep > gain
  local risk = S.Risk(e)
  if risk then Host.Fit(cd.sentence, risk, math.floor(cd.sentence.cellW * Auc.Panel.PUT_FIT), 11, "loss")
  elseif depOver and not v.ruleVendor then Host.Fit(cd.sentence, "The deposit is more than you gain by posting.", math.floor(cd.sentence.cellW * Auc.Panel.PUT_FIT), 11, "warn")
  else Host.Fit(cd.sentence, V.Hint(v), math.floor(cd.sentence.cellW * Auc.Panel.PUT_FIT), 11, "text") end
  cd.risk = risk
  -- the money of one post: every amount is for the whole post, the house cut worked out on the whole sale
  -- (Verdict.lua V.Compute). No each figure is shown: an each amount x the quantity is not always the stack amount in copper.
  local cutPct = math.floor(P.AHCut() * 100 + 0.5)
  local function put(i, j, label, value, tone, role)
    Host.Fit(cd.mLab[i][j], label or "", cd.mLab[i][j].cellW, 10, "inkSoft")
    Host.Fit(cd.mVal[i][j], value or "", cd.mVal[i][j].cellW, 10, tone or "text", role)
  end
  local has = v.price ~= nil
  local function m(c) return has and money(c) or "-" end
  put(1, 1, "You ask", m(v.sale))
  put(1, 2, ("House cut (%d%%)"):format(cutPct), has and ("-" .. money(v.cutAmount)) or "-")
  -- Green only when the verdict is Post it (a Keep it card's small gain is plain text: the hint says why)
  local tone = not has and "inkSoft" or (gain and gain < 0 and "loss") or (v.verdict == V.POST and "done") or "text"
  cd.gainTone = tone
  put(2, 1, "You get", m(v.net), "text", "semi")
  put(3, 1, "Deposit", dep and money(dep) or "-", depOver and "warn" or "text")
  -- (small pass: a crafted item's card is the same as any other's, Vendor pays and More / Less than a vendor; no cost to make)
  if (ce.vendor or 0) > 0 then
    put(2, 2, "Vendor pays", has and money(v.vendorStack) or "-")
    put(3, 2, (gain and gain < 0) and "Less than a vendor" or "More than a vendor", gain and V.Signed(gain) or "-", tone, "semi")
  else
    put(2, 2, "No vendor buys it", "")
    put(3, 2, "", "")
  end
  -- boxes and buttons
  cd.stackL:SetText(modern and "Quantity" or "Stack size")
  if modern then cd.stacksL:Hide() ui.stacks:Hide() else cd.stacksL:Show() ui.stacks:Show() end
  for h, b in pairs(ui.dur) do b:SetSelected(h == S.hours) end
  local busy = T:Busy() or S.waiting
  -- Post is the card's main action on every card (the verdict is a hint, never a reason to look different)
  ui.post:SetPrimary(true)
  ui.post:SetEnabledLook(not busy)
  local sig = sigOf(e)
  local label
  if S.held == sig then label = "Confirm post"
  elseif not S.Typed().price then label = "Type a price first"
  elseif modern then label = ("Post %d"):format(e.stack)
  elseif e.stacks > 1 then label = ("Post %d stacks of %d"):format(e.stacks, e.stack)
  else label = ("Post 1 stack of %d"):format(e.stack) end
  ui.post.label:SetText(label)
  if not busy then quiet(ui.post, label == "Type a price first") end
end

function S.Refresh(keepOrder)
  local ui = S.ui
  if not ui then return end
  local entries = S.Build(keepOrder)
  local sel = S.Selected()
  if S.sel and not sel then                       -- the item left the bags (all posted or moved)
    S.sel, S.held = nil, nil
    T:Unload()
  end
  -- (short fix pass: no item count over the list; the summary counts the items, once)
  S.cols = S.Columns(entries)                     -- one set of columns for the rows and their headings
  placeHeads(ui, S.cols)
  for _, h in pairs(ui.heads) do if #entries > 0 then h:Show() else h:Hide() end end   -- (no headings over an empty list)
  ui.list:Set(entries, fillRow)
  -- Post next: the ticked rows
  local all = S.Ticked(false)
  local left = #S.Ticked(true)
  if S.round and left == 0 then S.round = nil left = #all end
  local busy = T:Busy() or S.waiting
  local top = S.Ticked(true)[1]
  local label
  if top and S.held == sigOf(top) then label = "Confirm post"
  elseif S.round and next(S.round) then label = ("Post next (%d left)"):format(left)
  elseif #all == 0 then label = "Post next"         -- fix pass: no "(0)"; the note under it says to tick items
  else label = ("Post next (%d)"):format(#all) end
  ui.postAll.label:SetText(label)
  -- One main action per screen: Post next while no card is open, the card's Post once one is
  ui.postAll:SetPrimary(sel == nil)
  if not sel then ui.post:SetPrimary(false) end
  ui.postAll:SetEnabledLook(not busy and #all > 0)
  if S.noteDefault then S.Say("") end
  -- right side
  if sel then
    ui.summary.head:Hide(); ui.summary.sub:Hide(); ui.summary.how:Hide()
    ui.summary.on = false
    for _, r in ipairs(ui.summary.rows) do r.bg:Hide(); r.word:Hide(); r.n:Hide(); r.text:Hide() end
    for _, r in ipairs(ui.summary.rules) do r:Hide() end
    S.ShowCard(true)
    refreshCard(ui.card, sel)
    if S.ruleOpen then S.RefreshRuleBox(sel) end
    tint(ui.ruleBtn.label, S.HasRule(sel.rule) and "highlight" or "text")
  else
    S.ruleOpen = false
    S.ShowCard(false)
    local sm = ui.summary
    sm.head:Show(); sm.sub:Show(); sm.how:Show()
    sm.head:SetText(#entries > 0 and "Pick an item on the left" or "Nothing to sell in your bags")
    sm.sub:SetText(#entries > 0 and "Or tick items and use Post next, one click per post." or "Soulbound items are not listed.")
    sm.on = true                                -- (refreshSummary shows the rows of the verdicts some item has)
    for _, r in ipairs(sm.rules) do r:Show() end
    refreshSummary(sm, entries)
    ui.post:SetEnabledLook(false)
  end
end

-- show / hide every control of the card (the boxes, buttons and texts that belong to a picked item)
function S.ShowCard(on)
  local ui = S.ui
  local cd = ui.card
  local frames = { ui.price, ui.stacks, ui.stack, ui.post, ui.ruleBtn, cd.suggest, cd.max, cd.slot }
  for _, b in pairs(ui.dur) do frames[#frames + 1] = b end
  for _, f in ipairs(frames) do if on then f:Show() else f:Hide() end end
  local texts = { cd.name, cd.stackLine, cd.priceL, cd.stacksL, cd.stackL }
  for _, t in ipairs(texts) do if on then t:Show() else t:Hide() end end
  -- the listings, the hint and the money of one post, or (task 3) the rule box in their place
  local rule = on and S.ruleOpen
  local nums = { cd.listings.sf, cd.caption, cd.empty, cd.strip }
  for _, h in pairs(cd.lh) do nums[#nums + 1] = h end
  for i = 1, 3 do for j = 1, 2 do nums[#nums + 1] = cd.mLab[i][j] nums[#nums + 1] = cd.mVal[i][j] end end
  for _, t in ipairs(nums) do if on and not rule then t:Show() else t:Hide() end end
  if rule then ui.ruleBox:Show() else ui.ruleBox:Hide() end
end

local function refresh() S.Refresh(false) end
Host:AddPanel("sell", "Sell list", "Post items from your bags: their live listings, a price, a hint and how much more than a vendor.", build, refresh)
Host.panels.sell.say = function(text, bad) S.Say(text, bad) end

local function shown() return Host.shell and Host.shell:IsShown() and Host.current == "sell" end
-- the game updated the bags: the waiting post is over; the list is worked out again. No search: only selecting a row searches (0.9.9.8,
-- "No automatic search"); a click on the item shows your new auction among its listings.
Panoply:On("BAG_UPDATE_DELAYED", function()
  S.waiting = nil
  if not shown() then return end
  S.Refresh(false)
  local now = S.Selected()
  if now then S.EnsureLoaded(now.item) end
end)
-- the card's listings changed (asked, answered, more pages): the card and the row are drawn again; an untouched price box
-- follows the new suggestion
Panoply:Listen("AUCTION_TRADE_SELL", function(s)
  if not S.ui or not s or s.id ~= S.sel then return end
  local e = S.Selected()
  if e and not S.priceTouched and s.state ~= "waiting" then followPrice(e) end
  if shown() then S.Refresh(true) end
end)
Panoply:On("AUCTION_HOUSE_CLOSED", function() S.sel, S.held, S.round, S.waiting, S.ruleOpen = nil, nil, nil, nil, nil S.ticked = {} end)
Panoply:Listen("AUCTION_SCAN_DONE", function() S.round = nil end)
