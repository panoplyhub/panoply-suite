-- Auctions: My auctions (a view of the Sell tab of the one docked window, Host.lua).
-- Your own auctions, and which of them somebody undercut.
--   * "Refresh" asks the game for your auctions (one request per click).
--   * "Check next" searches the auction house for the NEXT unchecked auction's item (one search per
--     click) and marks every auction of that item: lowest, undercut (by how much), or alone.
--   * "Only undercut" shows just the undercut ones: the cancel-undercut list.
--   * "Cancel" cancels that ONE auction (one click, one cancel). There is no "cancel all".
-- Cancelling gives up the deposit, so the button says so in its tooltip.
-- the undercut check.
--   * When the game sends your auctions while the auction house is open, Panoply Suite compares each one with the latest saved
--     scan (no search, nothing sent) and says once per visit "N of your M auctions are undercut (scan as of 2 h)" in chat; the
--     same line heads this tab. A "Check next" answer (a live search) wins over the scan for that auction.
--   * Nothing is asked for when the auction house opens: the list is the one the game sends by itself, or the one Refresh my
--     auctions asks for (one click). UNVERIFIED in a real client: whether the game sends the list on opening without a click.
--   * Repost on an undercut row is TWO clicks, one request each: the first cancels that ONE auction (the price to post again is
--     worked out then: the item's undercut rule under the lowest price, never under its floor); the second, "Post again", posts
--     it from your bags. A cancelled auction comes back by MAIL, so "Post again" waits until the item is in your bags.
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local P = Panoply.Prices
local Auc = Panoply.Auctions
local T = Auc.Trade
local Panel = Auc.Panel
local Cn = { onlyUndercut = false, reposts = {} }
Auc.Cancelling = Cn
Cn.W = 612                    -- set from the room the docked window gives (build)
Cn.LIST_H, Cn.LIST_Y, Cn.WAIT_H = 244, -74, 20   -- the list's height and top; the room the summary's second line takes
Cn.HEAD_Y = -56               -- the column headings, between the summary and the list
Cn.BTN_GAP = 10               -- room between the two buttons
-- The columns, x and width in the row (the row is Cn.W - 12 wide); the headings
-- above the list use the same numbers. Repost and Cancel sit at the right (ACTIONS).
Cn.COLS = { name = { 6, 160 }, qty = { 180, 50 }, each = { 248, 126 }, state = { 394 } }
Cn.HEADS = { { "name", "ITEM", "LEFT" }, { "qty", "COUNT", "RIGHT" }, { "each", "YOUR PRICE", "RIGHT" }, { "state", "STATUS", "LEFT" },
  { "act", "ACTIONS", "RIGHT" } }
Cn.ROW_H = 26
local function say(text, bad) Panel:Say(text, bad) end
local function money(c) return T.MoneyText(math.floor(c + 0.5)) end
-- a name short enough for a one-line message
local function short(name) name = tostring(name or "") if #name > 22 then return name:sub(1, 19) .. "..." end return name end
Cn.WHY = {
  stale = "The list changed since you refreshed it. Click Refresh my auctions first.", busy = "A request is still on its way.",
  refused = "That click could not send the request.", ["cannot cancel"] = "The game says this auction cannot be cancelled now.",
  ["all checked"] = "Every auction has been checked.", ["not available"] = "This client cannot list your auctions.",
  load = "The auction house would not take that item.", ["nothing loaded"] = "Pick the item again.",
  ["bad price or stack"] = "That price or quantity cannot be posted.", ["the sell slot is empty"] = "The sell slot is empty.",
}
if Panoply.defaults.account.auctionUndercutNotice == nil then Panoply.defaults.account.auctionUndercutNotice = true end
Auc.options[#Auc.options + 1] = { type = "check", key = "auctionUndercutNotice", label = "Tell me which of my auctions are undercut",
  tip = "When the game sends your auctions, Panoply Suite compares them with your latest scan and says how many are undercut. It never searches by itself." }

-- The undercut verdict of one of my auctions from the latest saved scan (no request). rows: all my auctions (one of my own
-- auctions of the same item may be the lowest the scan saw). nil when the scan cannot say (no price, or not in the latest scan).
function Cn.ScanJudge(row, rows)
  if not row or not row.unit or row.cancelled then return nil end
  local key = row.key or P.ItemKey(row.id, row.link)
  local rec = P.FromScan(key)
  if not rec and key ~= row.id then rec = P.FromScan(row.id) end
  if not rec or not rec.listed or not rec.price then return nil end
  local low, at = rec.price, rec.stamp or rec.at      -- "scan as of" is the one scan stamp (Prices.lua P.ScanStamp)
  if low >= row.unit then return { state = "lowest", lowest = low, t = at, scan = true } end
  for _, o in ipairs(rows or {}) do
    if o ~= row and not o.cancelled and o.id == row.id and o.unit and math.floor(o.unit + 0.5) == math.floor(low + 0.5) then
      return { state = "own", lowest = low, t = at, scan = true }        -- your own other auction is the lowest
    end
  end
  return { state = "undercut", lowest = low, by = row.unit - low, t = at, scan = true }
end
-- the verdict to show: a live check (Check next) first, else the saved scan's
function Cn.Judge(row)
  if row.check then return row.check end
  return Cn.ScanJudge(row, T.owned and T.owned.rows)
end
-- { n = active auctions, under = undercut, unknown = not in the scan and not checked, age = the oldest scan age used,
--   waiting = cancelled by Repost and waiting for Post again (their rows are listed too, so the sentence counts them),
--   cancelled = cancelled with Cancel and still listed as "Cancelled" until the game's list comes again }
function Cn.Summary()
  local s = { n = 0, under = 0, unknown = 0, waiting = #Cn.reposts, cancelled = 0, floor = 0 }
  for _, r in ipairs(T.owned and T.owned.rows or {}) do
    if r.cancelled and not r.reposted then s.cancelled = s.cancelled + 1 end
    if not r.cancelled then
      s.n = s.n + 1
      local j = Cn.Judge(r)
      if not j then s.unknown = s.unknown + 1
      else
        -- An undercut auction the floor keeps from a lower price is "at your floor", not counted as undercut (the
      -- row says the same, so the line and the rows agree)
      if j.state == "undercut" then
        local _, why = Cn.RepostPrice(r, j)
        if why == "floor" then s.floor = s.floor + 1 else s.under = s.under + 1 end
      end
        if j.scan and j.t then local a = P.Now() - j.t if not s.age or a > s.age then s.age = a end end
      end
    end
  end
  return s
end
function Cn.SummaryText(s)
  s = s or Cn.Summary()
  if s.n == 0 then return nil end
  local text = ("%d of your %d auctions %s undercut"):format(s.under, s.n, s.under == 1 and "is" or "are")
  if (s.floor or 0) > 0 then text = text .. ("; %d %s at your floor"):format(s.floor, s.floor == 1 and "is" or "are") end
  local extra = {}
  if s.age then extra[#extra + 1] = "scan " .. P.AsOf(s.age) end
  if s.unknown > 0 then extra[#extra + 1] = ("%d not in the scan"):format(s.unknown) end
  if #extra > 0 then text = text .. " (" .. table.concat(extra, "; ") .. ")" end
  return text .. "."
end
-- The second line of the summary, for the rows that are not active auctions any more (nil when there are none). With the
-- first line it adds up to the rows listed: active auctions + cancelled ones waiting for Post again + ones just cancelled.
function Cn.WaitingText(s)
  s = s or Cn.Summary()
  local parts = {}
  if s.waiting > 0 then
    parts[#parts + 1] = (s.waiting == 1 and "1 cancelled auction is" or (s.waiting .. " cancelled auctions are")) .. " waiting to be posted again"
  end
  if s.cancelled > 0 then parts[#parts + 1] = (s.cancelled == 1 and "1 more was cancelled" or (s.cancelled .. " more were cancelled")) end
  if #parts == 0 then return nil end
  local text = (table.concat(parts, "; ") .. "."):gsub("^%l", string.upper)
  return text
end

function Cn.Status(row)
  if row.repost then
    -- The price to post again is in the Your price column
    -- and the button says Post again / In the mail, so the status says only what happened to the auction
    if Cn.BagItem(row.repost) then return "Back in your bags", "warn" end
    return "Cancelled", "warn"
  end
  if row.cancelled then return "Cancelled", "done" end
  local c = Cn.Judge(row)
  if not c then return row.unit and "Not checked" or "Bid only", "dim" end
  -- a verdict from the scan: its age is on the line above the list (Cn.SummaryText); the row stays short enough for its cell
  if c.state == "undercut" then
    -- The verdict and the number can't contradict: when the floor keeps it from a lower price the row
    -- says "At your floor" and offers Cancel only (a repost at the same price would only cost a deposit)
    local price, why = Cn.RepostPrice(row, c)
    if not price and why == "floor" then return "At your floor", "highlight" end
    return ("Undercut by %s"):format(money(c.by)), "warn"
  end
  if c.state == "lowest" then return "Lowest price", "done" end
  if c.state == "own" then return "Yours is lower", "dim" end      -- your own other auction of the item is the lowest
  if c.state == "alone" then return "Only one listed", "done" end
  return "Bid only", "dim"
end
-- undercut, and a repost would list it lower (an auction at your floor is not, and gets no Repost)
local function undercut(r) local j = Cn.Judge(r) return j ~= nil and j.state == "undercut" and Cn.RepostPrice(r, j) ~= nil end
-- the rows to show: the auctions waiting for "Post again" first, then all (or only the undercut ones)
function Cn.Rows()
  local out = {}
  for _, e in ipairs(Cn.reposts) do out[#out + 1] = { repost = e, name = e.name, count = e.count, unit = e.price, id = e.id } end
  for _, r in ipairs(T.owned and T.owned.rows or {}) do
    if not r.reposted and (not Cn.onlyUndercut or (undercut(r) and not r.cancelled)) then out[#out + 1] = r end
  end
  return out
end
function Cn.Counts()
  local n, u, c = 0, 0, 0
  for _, r in ipairs(T.owned and T.owned.rows or {}) do
    if not r.cancelled then n = n + 1 if r.check then c = c + 1 end if r.check and r.check.state == "undercut" then u = u + 1 end end
  end
  return n, c, u
end

function Cn.Refresh()
  local ok, why = T.Click(function() return T:RefreshOwned() end)
  if ok then say("Asking the game for your auctions...") else say(Cn.WHY[why] or Auc.Shopping.WHY[why] or tostring(why), true) end
  Panel:Refresh()
end
function Cn.CheckNext()
  local ok, why = T.Click(function() return T:CheckNext() end)
  if ok then say("Searching for the next auction's item...") else say(Cn.WHY[why] or Auc.Shopping.WHY[why] or tostring(why), true) end
  Panel:Refresh()
end
function Cn.Cancel(row)
  local ok, why = T.Click(function() return T:Cancel(row) end)
  if ok then say(("Cancelled %d x %s."):format(row.count, row.name)) else say(Cn.WHY[why] or tostring(why), true) end
  Panel:Refresh()
end

-- The price an undercut auction is posted again at: the item's undercut (its Sell rule, else the setting) under the lowest price,
-- never under the item's floor. Returns the price, or nil, why (and for "floor": the floor and the price it would have been).
function Cn.RepostPrice(row, j)
  j = j or Cn.Judge(row)
  if not j or j.state ~= "undercut" or not j.lowest then return nil, "not undercut" end
  local S = Auc.Sell
  local price = (S and S.UndercutFor) and S.UndercutFor(row.id, j.lowest) or T.Undercut(j.lowest)
  local rule = S and S.Rule and S.Rule(row.id)
  local floor = rule and tonumber(rule.floor)
  if not price or price < 1 then return nil, "no price" end
  if floor and price < floor then return nil, "floor", floor, price end
  -- Never relist at the same price or higher: that only costs a deposit
  if row.unit and math.floor(price) >= math.floor(row.unit + 0.5) then return nil, "not lower" end
  return math.floor(price)
end
-- The line under the list while auctions wait for Post again, worked out from the same state as their rows ("In the mail"
-- until the item is in the bags, then "Post again"), so the line and the rows always tell the same story. nil when none wait.
function Cn.RepostFooter()
  local ready, mail = {}, {}
  for _, e in ipairs(Cn.reposts) do
    if Cn.BagItem(e) then ready[#ready + 1] = e else mail[#mail + 1] = e end
  end
  local function who(list) return #list == 1 and short(list[1].name) or (#list .. " auctions") end
  if #ready == 0 and #mail == 0 then return nil end
  if #ready == 0 then
    if #mail == 1 then
      local e = mail[1]
      return ("Cancelled %d x %s. Post again at %s once it is back from the mail."):format(e.count, short(e.name), money(e.price))
    end
    return ("%d cancelled auctions are in the mail. Click Post again on each once it is back."):format(#mail)
  end
  if #mail == 0 then
    if #ready == 1 then
      local e = ready[1]
      return ("%s is back in your bags: click Post again (%d at %s each)."):format(short(e.name), e.count, money(e.price))
    end
    return ("%d cancelled auctions are back in your bags: click Post again on each."):format(#ready)
  end
  return ("%s %s back: click Post again. %s %s still in the mail."):format(who(ready), #ready == 1 and "is" or "are",
    who(mail), #mail == 1 and "is" or "are")
end
local function sayRepost()
  Cn.footer = Cn.RepostFooter()
  if Cn.footer then say(Cn.footer) end
end
-- the line under the list is redrawn with the rows while it is still the Repost line (a message of another click is left alone)
local function keepFooter()
  if not Cn.footer then return end
  local cur = Panel:StatusText("cancelling")
  if cur ~= Cn.footer then Cn.footer = nil return end
  local now = Cn.RepostFooter()
  if now ~= Cn.footer then
    Cn.footer = now
    say(now or "")
  end
end
-- Repost, click 1: cancel this ONE auction (one request). The price to post again is fixed now and shown on the row.
function Cn.Repost(row)
  if not row or row.cancelled then return false end
  local price, why, floor, want = Cn.RepostPrice(row)
  if not price then
    if why == "floor" then
      say(("Kept: posting again would be %s, under your floor of %s."):format(money(want), money(floor)), true)
    else say("Nothing to repost: this auction is not undercut.", true) end
    Panel:Refresh()
    return false
  end
  local ok, err = T.Click(function() return T:Cancel(row) end)
  if not ok then say(Cn.WHY[err] or tostring(err), true) Panel:Refresh() return false end
  local S = Auc.Sell
  Cn.reposts[#Cn.reposts + 1] = { id = row.id, link = row.link, name = row.name, count = row.count, price = price,
    hours = (S and S.HoursFor) and S.HoursFor(row.id) or 24, t = P.Now() }
  row.reposted = Cn.reposts[#Cn.reposts]   -- listed once, as its Post again row, until the game's list comes again
  sayRepost()
  Panel:Refresh()
  return true
end
-- the bag item to post again (nil while it is still in the mail); no new bag scan: the Sell tab's own bag list (T.BagItems)
function Cn.BagItem(e)
  for _, it in ipairs(T.BagItems()) do if it.id == e.id then return it end end
  return nil
end
-- Repost, click 2: post the cancelled auction again from the bags (one request), never under the item's floor.
function Cn.PostAgain(e)
  if not e then return false end
  local it = Cn.BagItem(e)
  if not it then
    Cn.footer = nil
    say(("%s comes back by mail first. Collect it, then click Post again."):format(short(e.name)), true)
    Panel:Refresh()
    return false
  end
  local S = Auc.Sell
  local rule = S and S.Rule and S.Rule(e.id)
  local floor = rule and tonumber(rule.floor)
  if floor and e.price < floor then
    say(("Not posted: %s is under your floor of %s."):format(money(e.price), money(floor)), true)
    Panel:Refresh()
    return false
  end
  local most = T.Kind() == "modern" and it.total or math.min(it.total, math.max(1, it.stack or 1))
  local stack = math.min(e.count, most)
  local ok, why = T.Click(function()
    if not T:Load(it) then return false, "load" end
    return T:Post(stack, e.price, e.hours)
  end)
  if not ok then say(Cn.WHY[why] or tostring(why), true) Panel:Refresh() return false end
  T.sale = nil
  if S and S.Remember then S.Remember(e.id, stack, e.hours) end
  for i, x in ipairs(Cn.reposts) do if x == e then table.remove(Cn.reposts, i) break end end
  Cn.footer = nil
  say(("Posted %d x %s at %s each."):format(stack, short(e.name), money(e.price)))
  Panel:Refresh()
  return true
end
-- the row's second button: Repost (click 1) on an undercut auction, Post again (click 2) on a cancelled one
function Cn.RepostClick(row)
  if row and row.repost then return Cn.PostAgain(row.repost) end
  return Cn.Repost(row)
end

-- Once per auction house visit, when the game's list of your auctions arrives: the summary in chat (nothing is sent).
function Cn.Announce()
  if Cn.announced or not Auc.open or not T.owned then return end
  if Panoply.db and Panoply.db.auctionUndercutNotice == false then return end
  local s = Cn.Summary()
  local text = Cn.SummaryText(s)
  if not text then return end
  Cn.announced = true
  Panoply:Print(text .. (s.under > 0 and " Auction window, Sell tab, My auctions: Repost (two clicks: cancel, then post again)." or ""))
end
Panoply:Listen("AUCTION_TRADE_OWNED", function() Cn.Announce() end)
Panoply:On("AUCTION_HOUSE_CLOSED", function() Cn.announced, Cn.reposts, Cn.footer = nil, {}, nil end)
-- the mail brought a cancelled auction back: its row turns from "In the mail" to "Post again" (a redraw; nothing is sent)
Panoply:On("BAG_UPDATE_DELAYED", function() if #Cn.reposts > 0 and Cn.ui then Panel:Refresh() end end)

local COLOR = { warn = "warn", done = "done", dim = "dim" }
local function build(body, W, H)
  local ui = {}
  Cn.ui = ui
  Cn.W = W or Cn.W
  if H then Cn.LIST_H = H + Cn.LIST_Y end
  ui.refresh = Skin.Button(body, "Refresh my auctions", 150, 24, function() Cn.Refresh() end, "Refresh my auctions", "Asks the game for your active auctions (one request per click).")
  ui.refresh:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
  Skin.FitButton(ui.refresh, 150)                -- as wide as its words need (at 1.3x text they filled it edge to edge)
  ui.check = Skin.Button(body, "Check next", 100, 24, function() Cn.CheckNext() end, "Check the next auction",
    "Searches the auction house for the next unchecked auction's item and marks whether somebody undercut you. One search per click.")
  Skin.FitButton(ui.check, 100)
  ui.check:SetPoint("LEFT", ui.refresh, "RIGHT", Cn.BTN_GAP, 0)
  ui.only = Skin.Check(body, "Only undercut", { get = function() return Cn.onlyUndercut end, set = function(v) Cn.onlyUndercut = v and true or false end },
    function() Panel:Refresh() end, "Shows only the auctions somebody undercut: your cancel list.")
  ui.only:SetPoint("LEFT", ui.check, "RIGHT", 14, 0)
  ui.info = Panel.Note(body, Cn.W, 11)
  ui.info:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -32)
  if ui.info.SetWordWrap then ui.info:SetWordWrap(false) end
  -- The summary's second line (Cn.WaitingText), shown only while cancelled auctions are listed; the list moves down for it
  ui.wait = Panel.Note(body, Cn.W, 11)
  ui.wait:SetPoint("TOPLEFT", ui.info, "BOTTOMLEFT", 0, -2)
  if ui.wait.SetWordWrap then ui.wait:SetWordWrap(false) end
  -- The columns of the docked window's width (the row is Cn.W - 12): name, quantity, price each, what the check says,
  -- then Repost and Cancel at the right. A price shows whole ("2,599g 99s 99c"), never squeezed or cut.
  local RW = Cn.W - 12
  local bx = RW - 4 - 72 - Cn.BTN_GAP - 104      -- the left edge of Repost (Cn.BTN_GAP between Repost and Cancel)
  local K = Cn.COLS
  K.state[2] = bx - 10 - K.state[1]
  K.act = { bx, RW - 4 - bx }
  -- The column headings, in the look of the Buy tab's (small capitals, soft ink)
  ui.heads = CreateFrame("Frame", nil, body)
  ui.heads:SetSize(RW, 16)
  ui.heads:SetPoint("TOPLEFT", body, "TOPLEFT", 0, Cn.HEAD_Y)
  ui.head = {}
  for _, h in ipairs(Cn.HEADS) do
    local c = K[h[1]]
    local fs = Auc.Host.Text(ui.heads, c[1], -2, c[2], 10, "inkSoft", "label", h[3])
    fs:SetText(h[2])
    ui.head[h[1]] = fs
  end
  ui.list = Panel.List(body, Cn.W, Cn.LIST_H, Cn.ROW_H, function(parent)
    local r = Panel.Row(parent)
    r.name = Panel.Cell(r, K.name[1], K.name[2])
    r.qty = Panel.Cell(r, K.qty[1], K.qty[2], "RIGHT")
    r.each = Panel.Cell(r, K.each[1], K.each[2], "RIGHT")
    r.state = Panel.Cell(r, K.state[1], K.state[2])   -- 20 px after the price (the checker's column gap is 16)
    r.cancel = Skin.Button(r, "Cancel", 72, 22, function(self) Cn.Cancel(self:GetParent().item) end, "Cancel this auction",
      "Cancels ONE auction. You lose its deposit.")
    r.cancel:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    -- task 4: Repost (click 1 cancels ONE auction) / Post again (click 2 posts it from your bags)
    r.repost = Skin.Button(r, "Repost", 104, 22, function(self) Cn.RepostClick(self:GetParent().item) end, "Repost this auction",
      "Two clicks, one request each: this click cancels the auction (you lose its deposit); the next, Post again, posts it at the price shown, under the lowest price and never under the item's floor. A cancelled auction comes back by mail first.")
    r.repost:SetPoint("RIGHT", r.cancel, "LEFT", -Cn.BTN_GAP, 0)
    return r
  end)
  ui.list.sf:SetPoint("TOPLEFT", body, "TOPLEFT", 0, Cn.LIST_Y)
end

local function refresh(body)
  local ui = Cn.ui
  if not ui then return end
  local busy = T:Busy()
  local rows = Cn.Rows()
  local n, checked, under = Cn.Counts()
  ui.only:Refresh()
  ui.refresh:SetEnabledLook(not busy)
  ui.check:SetEnabledLook(not busy and T:NextToCheck() ~= nil)
  if not T.owned then
    ui.info:SetText(#Cn.reposts > 0 and "Click Post again on a cancelled auction." or "Click Refresh my auctions to load them (one request).")
  elseif n == 0 then ui.info:SetText(#Cn.reposts > 0 and "No active auctions. Click Post again on a cancelled one." or "You have no active auctions.")
  else ui.info:SetText(Cn.SummaryText()) end
  -- The second line names the listed rows that are not active auctions, so the two lines add up to the rows
  local waiting = Cn.WaitingText()
  ui.wait:SetText(waiting or "")
  if waiting then ui.wait:Show() else ui.wait:Hide() end
  local drop = waiting and Cn.WAIT_H or 0
  ui.heads:ClearAllPoints()
  ui.heads:SetPoint("TOPLEFT", body, "TOPLEFT", 0, Cn.HEAD_Y - drop)
  ui.list.sf:ClearAllPoints()
  ui.list.sf:SetPoint("TOPLEFT", body, "TOPLEFT", 0, Cn.LIST_Y - drop)
  ui.list.sf:SetHeight(math.max(Cn.ROW_H, math.floor((Cn.LIST_H - drop) / Cn.ROW_H) * Cn.ROW_H))   -- whole rows
  keepFooter()
  ui.list:Set(rows, function(r, it)
    Panel.Put(r.name, it.name)
    Panel.Put(r.qty, tostring(it.count))
    -- A gold amount is never cut with "..." (Panel.PutMoney: the whole amount, tighter or smaller when it must)
    Panel.PutMoney(r.each, it.unit and money(it.unit) or "bid only")
    local text, tone = Cn.Status(it)
    Panel.PutMoney(r.state, text)
    local col = Skin.colors[tone] or Skin.colors.dim
    r.state:SetTextColor(col[1], col[2], col[3], 1)
    if it.repost then
      r.cancel:Hide()
      r.repost:Show()
      local inBags = Cn.BagItem(it.repost) ~= nil
      r.repost.label:SetText(inBags and "Post again" or "In the mail")
      r.repost:SetEnabledLook(inBags and not busy)
    else
      r.cancel:Show()
      r.cancel:SetEnabledLook(not it.cancelled and not busy)
      if undercut(it) and not it.cancelled then
        r.repost:Show()
        r.repost.label:SetText("Repost")
        r.repost:SetEnabledLook(not busy)
      else r.repost:Hide() end
    end
  end)
end

Panel:AddTab("cancelling", "My auctions", "Your auctions, and which ones were undercut.", build, refresh)
