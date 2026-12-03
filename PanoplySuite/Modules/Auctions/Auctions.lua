-- Auctions module: Panoply Suite's own auction house scanner.
-- A rounded "Scan" button with a progress bar sits on the auction house window.
-- Blizzard add-on policy: every request to the auction house server comes from one
-- click by the player, one request per click. Nothing is ever asked for from a timer or an event.
--   Classic Era: "Scan" asks for everything at once (QueryAuctionItems getAll) when the server
--   allows it (about once per 15 minutes; a countdown shows otherwise). Otherwise the scan goes
--   page by page: "Scan" asks for page 1, then "Next page" asks for the next one, one page per
--   click, with "Page 3 of 12" above the bar.
--   Forever (modern API): "Scan" asks for C_AuctionHouse.ReplicateItems when allowed. During the
--   15-minute wait there is no slow fallback any more (it was a browse plus up to 200 "Load more" clicks, about 15
--   minutes of clicking); the countdown and the age of the last scan show. The Scan tab rests during
--   the wait (it no longer turns into a "Shopping" tab: the docked window's Buy tab has the shopping lists, each item one quick
--   search). A client with browse queries only still scans by browse, one batch per click.
-- Reading the answers (local data, no server request) runs on a time budget per frame (Auc.FRAME_MS), so the game
-- does not freeze. Auctions whose item the game has not loaded yet are read again as the game's item events
-- arrive (no fixed three retries), prices are saved first and the saved scan and vendor deals are worked out after
-- them, an empty or much shorter answer than the last full scan is "server busy" (not saved, the wait does not
-- restart), and the bar counts auctions read out of the total and ends with the time taken.
-- The X stops a scan and keeps what was already read. Normal browsing
-- records prices too. Data goes to PanoplySuiteAuctionDB per realm + faction (Panoply.Prices).
-- "Auction window" (once called "Trade") opens the Panoply Suite auctions window (Panel.lua; tabs in Shopping.lua, Cancelling.lua, History.lua;
-- the requests in Trade.lua). Sell, Buy and Vendor are three tabs of the game's own window (Host.lua). The same rule holds there: one click, one
-- request. Setting "Slower scan" makes every scan page by page.
-- The scan also keeps, for the Vendor tab, the auctions whose buyout is below what a vendor pays for the same
-- items (Auc.deals; at most Auc.MAX_DEALS, the biggest profits, replaced by every scan). The saved price data is unchanged.
-- The last scan's deals are saved too (PanoplySuiteAuctionDB.vendorDeals, a new key; Auc.SaveDeals / Auc.SavedDeals
-- below), so the Vendor tab still lists them after a reload or on another character. What is saved is the item, the count, the
-- buyout and the vendor price, never an auction's position in the game's list (meaningless after a reload): a saved deal is
-- shown, not bought (Vendor.lua refuses and asks for a new scan). Every scan also counts what it found (scan.stats: auctions
-- below the vendor price, with no vendor price, with no buyout, your own, and auctions that could not be read), and one auction
-- that cannot be read or worked out no longer stops the rest of the scan: it is counted and passed over.
local ADDON, Panoply = ...
local C = Panoply.Compat
local Skin = Panoply.Skin
local P = Panoply.Prices
local Auc = Panoply.Modules:Register({
  key = "auctions", label = "Auctions", icon = "Auctions",
  desc = "Scans the auction house so item tooltips can show what things sell for on your realm.",
  defaults = { auctionAutoScan = false, auctionPassive = true, auctionSlowScan = false },
})
Panoply.Auctions = Auc
Auc.FRAME_MS = 10          -- milliseconds of reading per frame (was a fixed 400 auctions per frame)
Auc.CLOCK_EVERY = 25       -- auctions read between two looks at the clock
Auc.ROWS_NOCLOCK = 400     -- auctions per frame on a client without debugprofilestop
Auc.GETALL_COOLDOWN = 15 * 60
Auc.PAGE = 50              -- NUM_AUCTION_ITEMS_PER_PAGE on Classic
Auc.LOAD_POLL = 1          -- seconds: auctions still waiting for their item are looked at again this often, events or not
Auc.LOAD_IDLE = 6          -- seconds with no waiting auction becoming readable: the rest are given up
Auc.LOAD_MAX = 60          -- seconds of waiting for items in all
Auc.ANSWER_WAIT = 120      -- seconds a full scan waits for the server's answer before it says the server is busy
Auc.BUSY_SHARE = 0.5       -- a full scan under half of the last full scan's auctions is a busy server's answer...
Auc.BUSY_MIN = 1000        -- ...when the last full scan had at least this many
Auc.POST_SYNC = 5000       -- auctions: a scan this small has its saved scan and deals worked out at once
Auc.MAX_DEALS = 100        -- below-vendor auctions kept from one scan (the Vendor tab)
Auc.DEALS_KEEP = 6         -- realm-factions whose last deals are saved (the one scanned longest ago goes)
Auc.listGen = 0            -- counts the requests that replace the game's auction list (a purchase by position is only valid within one)

Auc.options = {
  -- the saved key stays auctionAutoScan; it only reminds, it never scans
  { type = "check", key = "auctionAutoScan", label = "Tell me when a full scan is ready", tip = "When you open the auction house and a full scan is allowed (about once every 15 minutes), Panoply Suite says so. It never scans by itself: every request is one click on Scan or Next page." },
  { type = "check", key = "auctionPassive", label = "Remember prices while I browse", tip = "Pages you look at in the auction house update the prices too." },
  -- WoW Forever only: WoW Forever always scans in one go (Auc:Start), so the row is not drawn there; the saved key stays
  { type = "check", key = "auctionSlowScan", label = "Slower scan: one page per click", tip = "Scan page by page even when a full scan is allowed. Slower, but gentler on a connection that drops.",
    only = function() return not C.IsForever() end },
  { type = "button", label = "Forget old prices", tip = "Removes prices older than 30 days now (this also happens by itself).", func = function() local n = P.Prune() Panoply:Print(("Removed %d old prices."):format(n)) end },
}

local function now() return P.Now() end

-- Which API this client has.
function Auc.API()
  local CAH = _G.C_AuctionHouse
  if _G.QueryAuctionItems and _G.GetAuctionItemInfo then return "classic" end
  if type(CAH) == "table" and CAH.ReplicateItems and CAH.GetNumReplicateItems then return "replicate" end
  if type(CAH) == "table" and CAH.SendBrowseQuery then return "browse" end
  return nil
end
function Auc.Frame() return _G.AuctionFrame or _G.AuctionHouseFrame end

-- WoW Forever's full-scan wait is one wait for the whole account (warcraft.wiki.gg,
-- API:C_AuctionHouse.ReplicateItems: "15 min account-wide throttle between each successful call"). The client names no function
-- that says whether the wait is over (tests/clientapi/api_forever.txt), so the game's own readiness cannot be shown. Every full
-- scan request also writes ONE account-wide time (PanoplySuiteAuctionDB.fullScanAccount = { t, who, key }, a new key; the old
-- per-realm lastGetAll is still written and read, never renamed). A newer time from another character counts too, and the strip
-- then says the game "may still be waiting" (we only know the scans this add-on saw). NOT CHECKED in the game (in-game check 6):
-- the setting auctionScanWaitScope ("account" by default, "key" = only this realm + faction + ruleset, as before Phase 1).
Auc.SCAN_WAIT_CHECKED = { forever = false }
if Panoply.defaults.account.auctionScanWaitScope == nil then Panoply.defaults.account.auctionScanWaitScope = "account" end
Auc.options[#Auc.options + 1] = { type = "choice", key = "auctionScanWaitScope", label = "Full scan wait (WoW Forever)",
  values = { { "account", "One wait for the account" }, { "key", "One wait per character's house" } }, only = function() return C.IsForever() end,
  tip = "Whether a full scan by one character makes your other characters wait too. Not checked in the game yet." }
-- 1e: the auction house cut on WoW Forever (Prices.lua P.Cuts; in-game checks 4 and 5)
Auc.options[#Auc.options + 1] = { type = "choice", key = "auctionForeverCuts", label = "Auction house cut (WoW Forever)",
  values = { { "5-15", "5%, 15% at a neutral house" }, { "5-5", "5% everywhere" } }, only = function() return C.IsForever() end,
  tip = "The share of a sale the auction house keeps, used for profits in tooltips and the profession window. Not checked in the game yet." }

-- New key auctionOpenWithAH (account-wide): on (the default, as before), the docked window opens when you talk to an
-- auctioneer; off, it waits for the "Auction window" tab above the game's window or /panoply ah. Classic Era with the tabs in the
-- game's own row is not affected (nothing opens by itself there).
if Panoply.defaults.account.auctionOpenWithAH == nil then Panoply.defaults.account.auctionOpenWithAH = true end
Auc.options[#Auc.options + 1] = { type = "check", key = "auctionOpenWithAH", label = "Open the auction window with the auctioneer",
  tip = "On: Panoply's auction window (Sell, Buy, History) opens when you talk to an auctioneer. Off: open it with the Auction window tab above the game's auction house, or /panoply ah." }
function Auc.OpenWithAH() return not (Panoply.db and Panoply.db.auctionOpenWithAH == false) end
-- /panoply ah: the same docked window, at the auction house only (nothing can be bought or sold anywhere else). Returns ok, why.
function Auc:OpenWindow()
  if not self.active then return false, "off" end
  local f = Auc.Frame()
  if not (self.open and f and f.IsShown and f:IsShown()) then return false, "closed" end
  if not (self.Host and self.Host:Setup()) then return false, "closed" end
  self.Host:Open()
  self:UpdateButton()
  return true
end
-- "Name-Realm" of this character (nil when the game cannot say)
function Auc.Me()
  local n = _G.UnitName and C.pc(_G.UnitName, "player")
  if type(n) ~= "string" or n == "" then return nil end
  return n .. "-" .. tostring(P.RealmName() or "")
end
-- the time of the last full scan request to count, and whether it was another character's
function Auc.LastFullRequest()
  local r = P.Realm()
  local last = tonumber(r.lastGetAll) or 0
  -- a new ruleset key (1f) starts empty: the old key's time still counts
  local realms = P.DB().realms
  local keys = P.ReadKeys(realms, P.Key())
  for i = 2, #keys do   -- and the older keys of the same ruleset ("@hardcore", Blizzard's member names)
    local old = realms[keys[i]]
    local ot = type(old) == "table" and tonumber(old.lastGetAll) or 0
    if ot > last then last = ot end
  end
  local other = false
  if Auc.API() ~= "classic" and not (Panoply.db and Panoply.db.auctionScanWaitScope == "key") then
    local a = P.DB().fullScanAccount
    local at = type(a) == "table" and tonumber(a.t) or 0
    if at > last then
      last = at
      local me = Auc.Me()
      other = not (me and a.who == me)
    end
  end
  return last, other
end
-- a full scan request went out: the realm's time and the account's
function Auc.MarkFullRequest(t)
  P.Realm().lastGetAll = t
  P.DB().fullScanAccount = { t = t, who = Auc.Me(), key = P.Key() }
end
-- Seconds until a full scan is allowed again (0 = now), and (1d) whether that wait comes from another character's scan, so the game
-- may differ. Uses the server's answer when it has one (Classic Era).
function Auc:FullScanWait()
  local last, other = Auc.LastFullRequest()
  local left = math.max(0, Auc.GETALL_COOLDOWN - (now() - last))
  self.waitOther = left > 0 and other or false
  if Auc.API() == "classic" and _G.CanSendAuctionQuery then
    local ok, can, canAll = pcall(CanSendAuctionQuery, "list")
    if ok then
      if canAll then return 0 end
      return left > 0 and left or 60   -- the server says no but we don't know how long: say about a minute
    end
  end
  return left, self.waitOther
end
function Auc.FormatWait(s)
  s = math.max(0, math.floor(s))
  return ("%d:%02d"):format(math.floor(s / 60), s % 60)
end

-------------------------------------------------------------------------------
-- Scan state
-------------------------------------------------------------------------------
-- self.scan = { kind = "full"|"paged"|"replicate"|"browse", page, total, read, seen = { [key] = { min, qty } }, retry = {} }
function Auc:Busy() return self.scan ~= nil end

local function add(seen, key, unit, qty)
  if not key or not unit or unit <= 0 then return end
  local s = seen[key]
  if not s then seen[key] = { unit, qty or 1 } return end
  if unit < s[1] then s[1] = unit end
  s[2] = s[2] + (qty or 1)
end
Auc.Add = add

-- What a vendor pays for this item (copper each), cached for the length of one scan; nil when the game does not
-- know the item yet or the item cannot be sold to a vendor.
local function vendorPrice(scan, itemID)
  local v = scan.vendor[itemID]
  if v == nil then
    local ii = C.ItemInfo(itemID)
    v = (ii and ii.sellPrice and ii.sellPrice > 0) and ii.sellPrice or false
    scan.vendor[itemID] = v
  end
  return v or nil
end
-- A listed auction (buyout above 0) of `count` items: kept for the Vendor tab when its buyout is below the vendor value.
local function noteDeal(scan, info, link, index, count, buyout, itemID)
  local v = vendorPrice(scan, itemID)
  if not v or buyout >= v * count then return end
  local owner = info[14]
  if owner ~= nil and owner == C.pc(_G.UnitName, "player") then return end      -- your own auctions cannot be bought
  local list = scan.deals
  list[#list + 1] = { id = itemID, key = P.ItemKey(itemID, link), link = link, name = info[1], icon = info[2], quality = info[4], count = count,
    buyout = buyout, unit = buyout / count, vendor = v, profit = v * count - buyout, index = index, gen = Auc.listGen, owner = owner }
  if #list > Auc.MAX_DEALS * 4 then
    table.sort(list, function(a, b) return a.profit > b.profit end)
    for i = #list, Auc.MAX_DEALS + 1, -1 do list[i] = nil end
    scan.dealsCut = true
  end
end

-- one auction from the classic list / replicate list. Returns false when its item info is not cached.
-- scan + index (optional): also keep it for the Vendor tab when it is below the vendor price.
local function readOne(seen, info, link, scan, index)
  local count, buyout, itemID, hasAll = info[3], info[10], info[17], info[18]
  if hasAll == false or not itemID then return false end
  count = (count and count > 0) and count or 1
  -- The saved scan keeps every auction: stack, buyout, bid (the current bid, else the starting bid), seller, time left
  if scan and scan.rec then
    local bid = (type(info[11]) == "number" and info[11] > 0) and info[11] or info[8]
    scan.rec:Add(P.ItemKey(itemID, link), count, buyout, bid, info[14], Auc.Record.Band(scan.timeFn and index and scan.timeFn(index), scan.zeroBased))
  end
  if not buyout or buyout <= 0 then return true end           -- bid-only: not in the price data
  add(seen, P.ItemKey(itemID, link), buyout / count, count)
  if scan and scan.deals then noteDeal(scan, info, link, index, count, buyout, itemID) end
  return true
end
Auc.ReadOne = readOne

-- the time left of one auction of the game's list (1 Short .. 4 Very long)
local function classicTime(i) return _G.GetAuctionItemTimeLeft and C.pc(_G.GetAuctionItemTimeLeft, "list", i) or nil end

local function classicInfo(i)
  local r = { C.pc(_G.GetAuctionItemInfo, "list", i) }
  if r[1] == nil and r[17] == nil then return nil end
  return r, C.pc(_G.GetAuctionItemLink, "list", i)
end
local function replicateInfo(i)
  local CAH = _G.C_AuctionHouse
  local r = { C.pc(CAH.GetReplicateItemInfo, i) }
  if r[1] == nil and r[17] == nil then return nil end
  return r, CAH.GetReplicateItemLink and C.pc(CAH.GetReplicateItemLink, i)
end

function Auc:Progress(read, total, text)
  local ui = self.ui
  if not ui then return end
  ui.bar:Show()
  ui.bar:SetProgress(total > 0 and read / total or 0, text or ("%s of %s auctions"):format(Auc.Commas(read), Auc.Commas(total)))
end

-- 12345 -> "12,345"
function Auc.Commas(n)
  local s = tostring(math.floor(tonumber(n) or 0))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""):gsub("^%-,", "-"))
end
-- seconds -> "0:41" (minutes:seconds)
function Auc.Duration(sec) return Auc.FormatWait(math.max(0, sec or 0)) end
-- how long ago, short enough for the strip: "just now", "6 min ago", "3 h ago", "2 days ago"
function Auc.ShortAgo(sec)
  sec = math.max(0, math.floor(sec or 0))
  if sec < 60 then return "just now" end
  if sec < 3600 then return math.floor(sec / 60) .. " min ago" end
  if sec < 48 * 3600 then return math.floor(sec / 3600) .. " h ago" end
  return math.floor(sec / 86400) .. " days ago"
end

-- Milliseconds, for the reading budget. Tests may replace it.
function Auc.Clock()
  local f = _G.debugprofilestop
  if f then local ok, v = pcall(f) if ok and type(v) == "number" then return v end end
  return nil
end

-- Seconds with a fraction, for the timing marks: GetTimePreciseSec when the client has it, else the millisecond clock, else GetTime.
function Auc.Precise()
  local f = _G.GetTimePreciseSec
  if f then local ok, v = pcall(f) if ok and type(v) == "number" then return v end end
  local ms = Auc.Clock()
  if ms then return ms / 1000 end
  return C.GetTime()
end
-- Scan timing marks (nothing about the scan's speed changes). A full scan
-- marks five moments: the click, the server's answer arriving (REPLICATE_ITEM_LIST_UPDATE on Forever, the list on Classic), the
-- end of the first reading pass, the end of the wait for items the game had not loaded, and the scan saved (FinishPost). The last
-- Auc.TIMES_KEEP are saved in PanoplySuiteAuctionDB.scanTimes (a new key) and printed once the scan is saved.
Auc.TIMES_KEEP = 10
function Auc.Mark(scan, name)
  if not scan then return end
  scan.marks = scan.marks or {}
  if scan.marks[name] == nil then scan.marks[name] = Auc.Precise() end
end
-- the marks as seconds between steps: server (click to answer), reading, items (the wait for the game's items), saving, total
function Auc.MarkSpans(m)
  if type(m) ~= "table" or not m.click then return nil end
  local function d(a, b) return (m[a] and m[b]) and math.max(0, m[b] - m[a]) or nil end
  return { server = d("click", "answer"), reading = d("answer", "read"), items = d("read", "loaded"), saving = d("loaded", "saved"),
    total = d("click", "saved") }
end
function Auc.SaveMarks(scan, n)
  local spans = Auc.MarkSpans(scan and scan.marks)
  if not spans then return nil end
  local db = P.DB()
  if type(db.scanTimes) ~= "table" then db.scanTimes = {} end
  local L = db.scanTimes
  local function r(x) return x and math.floor(x * 1000 + 0.5) / 1000 or nil end
  table.insert(L, 1, { t = now(), kind = scan.kind, auctions = scan.total or 0, items = n or 0, server = r(spans.server), reading = r(spans.reading),
    loading = r(spans.items), saving = r(spans.saving), total = r(spans.total) })
  while #L > Auc.TIMES_KEEP do table.remove(L) end
  return spans
end
-- "server 41.2 s, reading 9.8 s, items 3.1 s, saving 2.0 s": only the steps that were measured
function Auc.MarkWords(spans)
  local out = {}
  for _, k in ipairs({ { "server", "server" }, { "reading", "reading" }, { "items", "waiting for items" }, { "saving", "saving" } }) do
    local v = spans[k[1]]
    if v then out[#out + 1] = ("%s %.1f s"):format(k[2], v) end
  end
  return table.concat(out, ", ")
end

-- the auction house asks the game for an item it has not loaded yet (once per item and scan; a local request, not an
-- auction house request)
local function wantItem(scan, itemID)
  if not itemID or scan.asked[itemID] then return end
  scan.asked[itemID] = true
  local f = C.G and C.G("C_Item.RequestLoadItemDataByID")
  if f then pcall(f, itemID) end
end

-- One auction of a scan. Its price goes into scan.seen at once; what the saved scan and the Vendor tab
-- need is kept in scan.rows and worked out after the prices are saved (postStep, from Commit). Returns false (and the item,
-- when the game gave it) while the game has not loaded the auction's item: it is read again later (Auc:WaitItems).
-- Everything of the auction is worked out before any of it is kept, so an auction that cannot be read leaves nothing
-- half written behind (Auc:ReadPass counts it and goes on).
function Auc:ReadRow(scan, getter, i)
  local info, link = getter(i)
  if not info then return false end
  local count, buyout, itemID, hasAll = info[3], info[10], info[17], info[18]
  if hasAll == false or not itemID then wantItem(scan, itemID) return false, itemID end
  count = (count and count > 0) and count or 1
  local key = P.ItemKey(itemID, link)
  local listed = (buyout and buyout > 0) and true or false
  -- The saved scan keeps every auction: stack, buyout, bid (the current bid, else the starting bid), seller, time left
  local bid = (type(info[11]) == "number" and info[11] > 0) and info[11] or info[8]
  local band = Auc.Record and Auc.Record.Band(scan.timeFn and scan.timeFn(i), scan.zeroBased) or 0
  local rows = scan.rows
  local n = rows.n + 1
  rows.key[n], rows.cnt[n], rows.bo[n], rows.idx[n], rows.gen[n] = key, count, buyout or 0, i, Auc.listGen
  rows.bid[n], rows.own[n], rows.band[n] = bid, info[14], band
  if listed then rows.link[n] = link end
  rows.n = n
  if listed then add(scan.seen, key, buyout / count, count) end
  return true
end

-- What one scan counted, for the Vendor tab, the chat line and the saved deals (Auc.deals.stats):
--   total     auctions the game said the house has (a full scan), read: auctions read, unread: skipped because the game had not
--             loaded their item, errors: auctions that could not be read or worked out (error: the first reason, for a report)
--   below     auctions with a buyout below the vendor price (before the cap of Auc.MAX_DEALS), own: yours among those (never listed)
--   noVendor  auctions with a buyout whose item has no vendor price (or the game did not know the item), bidOnly: no buyout
local function newStats() return { total = 0, read = 0, unread = 0, errors = 0, below = 0, own = 0, noVendor = 0, bidOnly = 0 } end
Auc.NewStats = newStats
local function countError(scan, where, err)
  local st = scan.stats
  if not st then st = newStats() scan.stats = st end
  st.errors = st.errors + 1
  if not st.error then
    st.error = (where .. ": " .. tostring(err)):sub(1, 200)
    Panoply:Debug("auctions: an auction was passed over", st.error)
  end
end

-- Read indexes first..last (or the list `only`) on the time budget, one frame after another; then done(waiting, ids), with the
-- indexes whose item the game has not loaded yet and their items (ids[j] for waiting[j], nil when the game gave none).
function Auc:ReadPass(first, last, only, getter, done, quiet)
  local scan = self.scan
  local pos, stop = only and 1 or first, only and #only or last
  local waiting, ids = {}, {}
  local function step()
    if self.scan ~= scan or scan.cancelled then return end
    local t0, k = Auc.Clock(), 0
    while pos <= stop do
      local i = only and only[pos] or pos
      pos = pos + 1
      -- One auction the game answers oddly for is counted and passed over; it no longer stops the reading for good
      local fine, ok, id = pcall(self.ReadRow, self, scan, getter, i)
      if not fine then countError(scan, "read", ok)
      elseif ok then scan.ok = scan.ok + 1 else local w = #waiting + 1 waiting[w], ids[w] = i, id end
      if not only then scan.read = scan.read + 1 end
      k = k + 1
      if t0 then
        if k % Auc.CLOCK_EVERY == 0 then local t1 = Auc.Clock() if t1 and t1 - t0 >= Auc.FRAME_MS then break end end
      elseif k >= Auc.ROWS_NOCLOCK then break end
    end
    if not quiet and not only then self:Progress(scan.read, scan.total) end
    if pos <= stop then C.After(0, step) else done(waiting, ids) end
  end
  step()
end

-- Auctions whose item is not loaded yet: when the game says an item arrived (GET_ITEM_INFO_RECEIVED, ITEM_DATA_LOAD_RESULT) the
-- auctions of that item are read again on the next frame; every Auc.LOAD_POLL seconds all that still wait are looked at again
-- (an item the game names no event for, a row with no item yet). The wait ends when none is left, nothing became readable for
-- Auc.LOAD_IDLE seconds, or after Auc.LOAD_MAX seconds; those still waiting then are counted (scan.unread).
function Auc:WaitItems(waiting, ids, getter, done, quiet)
  local scan = self.scan
  if #waiting == 0 then scan.loading = nil return done() end
  local t0 = C.GetTime()
  local L = { pending = {}, left = #waiting, byItem = {}, arrived = {}, since = t0, last = t0 }
  for j, i in ipairs(waiting) do
    L.pending[i] = true
    local id = ids and ids[j]
    if id then local b = L.byItem[id] if not b then b = {} L.byItem[id] = b end b[#b + 1] = i end
  end
  scan.loading = L
  local function words()
    if not quiet then self:Progress(scan.ok, scan.ok + L.left, ("Waiting for items: %s left"):format(Auc.Commas(L.left))) end
  end
  local again
  local function finish()
    scan.loading = nil
    scan.unread = (scan.unread or 0) + L.left
    done()
  end
  local function arm()
    if L.timer then return end
    L.timer = true
    C.After(Auc.LOAD_POLL, function() L.timer = nil L.all = true again() end)
  end
  again = function()
    if self.scan ~= scan or scan.cancelled or scan.loading ~= L or L.busy then return end
    L.kick = nil
    local list = {}
    if L.all then
      L.all, L.arrived = nil, {}
      for i in pairs(L.pending) do list[#list + 1] = i end
      table.sort(list)
    else
      for id in pairs(L.arrived) do
        for _, i in ipairs(L.byItem[id] or {}) do if L.pending[i] then list[#list + 1] = i end end
      end
      L.arrived = {}
    end
    if #list == 0 then arm() return end
    L.busy = true
    self:ReadPass(nil, nil, list, getter, function(still)
      L.busy = false
      local wait = {}
      for _, i in ipairs(still) do wait[i] = true end
      local gained = false
      for _, i in ipairs(list) do if not wait[i] and L.pending[i] then L.pending[i] = nil L.left = L.left - 1 gained = true end end
      local t = C.GetTime()
      if gained then L.last = t end
      if L.left == 0 or t - L.last >= Auc.LOAD_IDLE or t - L.since >= Auc.LOAD_MAX then return finish() end
      words()
      if next(L.arrived) and not L.kick then L.kick = true C.After(0, again) end
      arm()
    end, true)
  end
  -- an item arrived: its auctions are read on the next frame (many items arrive together)
  L.onItem = function(id)
    if id ~= nil and L.byItem[id] then L.arrived[id] = true elseif id == nil then L.all = true else return end
    if L.kick or L.busy then return end
    L.kick = true
    C.After(0, again)
  end
  words()
  arm()
end
function Auc:OnItemLoaded(id)
  local L = self.scan and self.scan.loading
  if L and L.onItem then L.onItem(tonumber(id)) end
end

-- What a vendor pays for this item (copper each), cached for the length of one scan; nil when the game does not
-- know the item or the item cannot be sold to a vendor. Asked after the prices are saved, when the items are loaded.
local function vendorAt(cache, itemID)
  local v = cache[itemID]
  if v == nil then
    local ii = C.ItemInfo(itemID)
    v = (ii and type(ii.sellPrice) == "number" and ii.sellPrice > 0) and ii.sellPrice or false
    cache[itemID] = v
  end
  return v or nil
end

-- After the prices are saved, the rest of the scan: every auction into the saved scan (Record.lua) and the
-- auctions below the vendor price into the Vendor tab's list. Small scans do it at once; big ones on the time budget.
-- One auction of that work. Counted in scan.stats; an auction that fails here is passed over (postStep), where
-- before, the first failure ended the work and the rest of the scan was neither saved nor looked at for deals.
local function postRow(job, n)
  local scan = job.scan
  local rows, st = scan.rows, scan.stats
  local key, cnt, bo = rows.key[n], rows.cnt[n], rows.bo[n]
  if scan.rec then scan.rec:Add(key, cnt, bo, rows.bid[n], rows.own[n], rows.band[n]) end
  if not scan.deals then return end
  if bo <= 0 then st.bidOnly = st.bidOnly + 1 return end
  local id = P.KeyID(key)
  local v = id and vendorAt(scan.vendor, id)
  if not v then st.noVendor = st.noVendor + 1 return end
  if bo >= v * cnt then return end
  -- a seller's name the game hides (a secret value on WoW Forever) is nobody's: it is never compared
  local owner = C.Readable(rows.own[n])
  if owner ~= nil and owner == job.me then st.own = st.own + 1 return end      -- your own auctions cannot be bought
  st.below = st.below + 1
  local ii = C.ItemInfo(id)
  local list = scan.deals
  list[#list + 1] = { id = id, key = key, link = rows.link[n], name = ii and ii.name, icon = ii and ii.icon, quality = ii and ii.quality, count = cnt,
    buyout = bo, unit = bo / cnt, vendor = v, profit = v * cnt - bo, index = rows.idx[n], gen = rows.gen[n], owner = owner }
  if #list > Auc.MAX_DEALS * 4 then
    table.sort(list, function(a, b) return a.profit > b.profit end)
    for j = #list, Auc.MAX_DEALS + 1, -1 do list[j] = nil end
    scan.dealsCut = true
  end
end
local function postStep(job, budget)
  local scan, rows = job.scan, job.scan.rows
  local t0, k = Auc.Clock(), 0
  while job.i < rows.n do
    job.i = job.i + 1
    local ok, err = pcall(postRow, job, job.i)
    if not ok then countError(scan, "after the scan", err) end
    k = k + 1
    if budget then
      if t0 then
        if k % Auc.CLOCK_EVERY == 0 then local t1 = Auc.Clock() if t1 and t1 - t0 >= Auc.FRAME_MS then return false end end
      elseif k >= Auc.ROWS_NOCLOCK then return false end
    end
  end
  return true
end

-------------------------------------------------------------------------------
-- The last scan's vendor deals, saved (a NEW key of PanoplySuiteAuctionDB; nothing that was saved before is touched):
--   vendorDeals[realm-faction] = { v = 1, t, kind, full, items, capped, rows = { "itemKey,count,buyout,vendor", ... },
--                                  total, read, unread, errors, below, own, noVendor, bidOnly, kept, error }
-- rows: best profit first, at most Auc.MAX_DEALS, the ones not bought since; the numbers are the scan's counts (newStats above).
-- No position in the game's list is saved: after a reload it means nothing, so a saved deal can be looked at, never bought.
-- At most Auc.DEALS_KEEP realm-factions; "Forget scans" forgets these too (Record.lua).
-------------------------------------------------------------------------------
local STAT_KEYS = { "total", "read", "unread", "errors", "below", "own", "noVendor", "bidOnly", "kept" }
function Auc.SaveDeals(deals, key)
  if type(deals) ~= "table" or type(deals.rows) ~= "table" or deals.saved then return false end
  key = key or deals.key or P.Key()
  deals.key = key
  local rows = {}
  -- Whole numbers by P.Dec (the game's "%d" stops above 2,147,483,647), and a row that cannot be written is passed over:
  -- the rest are saved
  local dec = P.Dec
  for _, d in ipairs(deals.rows) do
    if not d.bought and d.key ~= nil and type(d.count) == "number" and type(d.buyout) == "number" and type(d.vendor) == "number" then
      local ok, s = pcall(function() return tostring(d.key) .. "," .. dec(math.floor(d.count)) .. "," .. dec(math.floor(d.buyout)) .. "," .. dec(math.floor(d.vendor)) end)
      if ok then rows[#rows + 1] = s end
    end
  end
  local rec = { v = 1, t = deals.t, kind = deals.kind, full = deals.full and true or false, items = deals.items, capped = deals.capped and true or nil, rows = rows }
  local st = deals.stats
  if type(st) == "table" then
    for _, k in ipairs(STAT_KEYS) do if type(st[k]) == "number" then rec[k] = st[k] end end
    if type(st.error) == "string" then rec.error = st.error end
  end
  local db = P.DB()
  if type(db.vendorDeals) ~= "table" then db.vendorDeals = {} end
  local store = db.vendorDeals
  store[key] = rec
  local n, oldest, ot = 0, nil, math.huge
  for k, r in pairs(store) do
    n = n + 1
    local t = type(r) == "table" and tonumber(r.t) or 0
    if k ~= key and t < ot then oldest, ot = k, t end
  end
  if n > Auc.DEALS_KEEP and oldest then store[oldest] = nil end
  Auc.savedDeals = nil
  return true
end
-- The saved deals of a realm + faction (this character's when none is named) as the Vendor tab reads them: the same shape as
-- Auc.deals, every row and the list itself marked `saved`, no position. nil when nothing is saved. What is saved is read as
-- untrusted data: a row that is not a deal by its own numbers is passed over.
function Auc.SavedDeals(key)
  key = key or P.Key()
  local db = _G.PanoplySuiteAuctionDB
  local rec = type(db) == "table" and type(db.vendorDeals) == "table" and db.vendorDeals[key]
  if type(rec) ~= "table" or type(rec.rows) ~= "table" then return nil end
  local c = Auc.savedDeals
  if c and c.rec == rec and c.key == key then return c.deals end
  local t = tonumber(rec.t) or 0
  local rows = {}
  for _, s in ipairs(rec.rows) do
    local k, cnt, bo, v
    if type(s) == "string" then k, cnt, bo, v = s:match("^([%d:%-]+),(%d+),(%d+),(%d+)$") end
    cnt, bo, v = tonumber(cnt), tonumber(bo), tonumber(v)
    local id = k and P.KeyID(k)
    if id and cnt and bo and v and cnt > 0 and bo > 0 and bo < v * cnt and #rows < Auc.MAX_DEALS then
      rows[#rows + 1] = { id = id, key = tonumber(k) or k, count = cnt, buyout = bo, unit = bo / cnt, vendor = v, profit = v * cnt - bo, t = t, saved = true }
    end
  end
  local st
  if type(rec.below) == "number" then
    st = Auc.NewStats()
    for _, sk in ipairs(STAT_KEYS) do if type(rec[sk]) == "number" then st[sk] = rec[sk] end end
    if type(rec.error) == "string" then st.error = rec.error end
  end
  local deals = { t = t, rows = rows, kind = rec.kind, items = tonumber(rec.items), full = rec.full and true or false, capped = rec.capped and true or false,
    saved = true, key = key, stats = st }
  Auc.savedDeals = { rec = rec, key = key, deals = deals }
  return deals
end
-- What a scan found for the Vendor tab, in one line (chat, after WoW Forever's full scan): the auctions below the vendor price, how
-- many of them the "Hide deals under" amount (copper) hides, and what was not counted.
function Auc.DealWords(st, hide)
  local out
  if st.below == 0 then
    out = "Vendor tab: no auction is listed below the vendor price."
  else
    out = ("Vendor tab: %s auction%s below the vendor price"):format(Auc.Commas(st.below), st.below == 1 and "" or "s")
    local more = {}
    if st.kept and st.below > st.kept then more[#more + 1] = ("the best %s kept"):format(Auc.Commas(st.kept)) end
    if (st.hidden or 0) > 0 then
      more[#more + 1] = ("%s hidden under %s"):format(Auc.Commas(st.hidden), Auc.Trade and Auc.Trade.MoneyText(hide or 0) or ((hide or 0) .. "c"))
    end
    out = out .. (#more > 0 and (" (" .. table.concat(more, ", ") .. ")") or "") .. "."
  end
  local left = {}
  if st.noVendor > 0 then left[#left + 1] = Auc.Commas(st.noVendor) .. " with no vendor price" end
  if st.bidOnly > 0 then left[#left + 1] = Auc.Commas(st.bidOnly) .. " with no buyout" end
  if st.own > 0 then left[#left + 1] = Auc.Commas(st.own) .. " of your own" end
  if #left > 0 then out = out .. " Not counted: " .. table.concat(left, ", ") .. "." end
  if st.errors == 1 then out = out .. " 1 auction could not be read."
  elseif st.errors > 1 then out = out .. (" %s auctions could not be read."):format(Auc.Commas(st.errors)) end
  return out
end

function Auc:FinishPost(job)
  if self.post ~= job then return end
  self.post = nil
  local scan, full, t, n = job.scan, job.full, job.t, job.n
  -- The scan itself is saved too (Record.lua): a partial one never replaces a full one younger than 24 hours
  if scan.rec and Auc.Record then
    local saved, why = Auc.Record.FinishScan(scan, full, t)
    if why == "kept" then
      local old = Auc.Record.Snap()
      Panoply:Print(("Your saved scan is still the full one from %s: a partial scan never replaces a full scan younger than a day."):format(Auc.Record.Ago(t - (old and old.t or t))))
    end
  end
  -- 0.9.9.8 Sell search: a FULL scan keeps the single auctions of the items in your bags for the Sell card (Record.lua R.KeepBagRows,
  -- memory only), until a live search of the item answers. Never raises: the scan is saved already.
  if full and scan.kind ~= "browse" and scan.rec and Auc.Record and Auc.Record.KeepBagRows and Auc.Trade and Auc.Trade.BagItems then
    local kok, kerr = pcall(function()
      local ids = {}
      for _, it in ipairs(Auc.Trade.BagItems()) do ids[it.id] = true end
      Auc.Record.KeepBagRows(scan.rec, t, ids, C.Readable(C.pc(_G.UnitName, "player")))
    end)
    if not kok then Panoply:Debug("auctions: keeping the bag items' auctions", kerr) end
  end
  if scan.deals then
    table.sort(scan.deals, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end return (a.index or 0) < (b.index or 0) end)
    local cut = scan.dealsCut or #scan.deals > Auc.MAX_DEALS
    for i = #scan.deals, Auc.MAX_DEALS + 1, -1 do scan.deals[i] = nil end
    for _, d in ipairs(scan.deals) do d.t = t end
    local st = scan.stats
    st.total, st.read, st.unread = scan.total or 0, job.i, scan.unread or 0
    -- a browse has no single auctions: each item whose lowest price is under the vendor price is one deal
    if scan.kind == "browse" then st.below = math.max(st.below, #scan.deals) end
    st.kept, st.hidden = #scan.deals, 0
    local hide = Auc.Vendor and Auc.Vendor.HideUnder and Auc.Vendor.HideUnder() or 0
    for _, d in ipairs(scan.deals) do if d.profit < hide then st.hidden = st.hidden + 1 end end
    self.deals = { t = t, rows = scan.deals, kind = scan.kind, items = n, full = full and true or false, capped = cut, gen = Auc.listGen, stats = st }
    self.lastStats = st
    -- Saved, so the Vendor tab still has them after a reload (never raises: the prices and the scan are saved already)
    local sok, serr = pcall(Auc.SaveDeals, self.deals)
    if not sok then Panoply:Debug("auctions: saving the vendor deals", serr) end
    if job.chat then Panoply:Print(Auc.DealWords(st, hide)) end
  end
  scan.rows = nil
  -- timing mark 5: the scan is saved; a full scan's marks are kept (the last Auc.TIMES_KEEP) and said once
  Auc.Mark(scan, "saved")
  if full and (scan.kind == "replicate" or scan.kind == "full") then
    local mok, spans = pcall(Auc.SaveMarks, scan, n)
    if not mok then Panoply:Debug("auctions: saving the scan's timing", spans)
    elseif spans and spans.total then Panoply:Print(("Scan timing: %s (%.1f s in all)."):format(Auc.MarkWords(spans), spans.total)) end
  end
  if self.ui then
    self.ui.bar:SetProgress(1, job.label)
    C.After(4, function() if self.ui and not self.scan and not self.post then self.ui.bar:Hide() end end)
    self:UpdateButton()
  end
  Panoply:Fire("AUCTION_SCAN_DONE", n, full)
end
-- Finish the work after a scan now (a new scan is starting, or the module is switched off).
function Auc:FlushPost()
  local job = self.post
  if not job then return end
  postStep(job, false)
  self:FinishPost(job)
end

function Auc:Commit(full, label)
  local scan = self.scan
  if not scan then return 0 end
  local r = P.Realm()
  local t = now()
  local n = 0
  -- the prices first: whatever happens after this, they are saved
  -- One item whose price cannot be saved is counted and passed over; every other price is saved
  for key, s in pairs(scan.seen) do
    local ok, err = pcall(P.Record, key, s[1], s[2], t, r)
    if not ok then countError(scan, "saving a price", err) end
    n = n + 1
  end
  -- the kind of house these prices came from (a new field; Prices.lua P.AHCut uses its cut)
  r.house = P.OpenHouse and P.OpenHouse() or nil
  if full then
    r.lastScan = t
    -- How many auctions the last full scan had (a much shorter answer later is a busy server's: Auc:ServerBusy)
    if (scan.kind == "replicate" or scan.kind == "full") and (scan.total or 0) > 0 then r.lastFullCount = scan.total end
  end
  local secs = t - (scan.started or t)
  local chat = false
  if not label then
    label = ("Done: %s items in %s"):format(Auc.Commas(n), Auc.Duration(secs))
    if full and (scan.kind == "replicate" or scan.kind == "full") then
      local miss = scan.unread or 0
      Panoply:Print(("Auction scan done: %s items from %s auctions in %s."):format(Auc.Commas(n), Auc.Commas(scan.total or 0), Auc.Duration(secs))
        .. (miss == 1 and " 1 auction was skipped: the game had not loaded its item." or miss > 1 and (" %s auctions were skipped: the game had not loaded their items."):format(Auc.Commas(miss)) or ""))
      -- WoW Forever's full scan also says what it found for the Vendor tab, once the deals are worked out (FinishPost)
      chat = scan.kind == "replicate"
    end
  end
  scan.secs = secs
  self.scan = nil
  self.lastCount = n
  scan.stats = scan.stats or newStats()
  local job = { scan = scan, full = full, t = t, n = n, label = label, i = 0, me = C.Readable(C.pc(_G.UnitName, "player")), chat = chat }
  if self.post then self:FlushPost() end
  self.post = job
  scan.rows = scan.rows or { n = 0 }
  if scan.rows.n <= Auc.POST_SYNC then
    postStep(job, false)
    self:FinishPost(job)
  else
    if self.ui then self.ui.bar:SetProgress(1, ("Saving the scan: %s items"):format(Auc.Commas(n))) self:UpdateButton() end
    local function step()
      if self.post ~= job then return end
      local ok, done = pcall(postStep, job, true)
      -- an auction that fails is passed over inside postStep; a failure of the step itself is tried again from the next auction,
      -- and only a step that keeps failing ends the work early (counted, so the Vendor tab can say the scan was not checked)
      if not ok then
        countError(scan, "after the scan", done)
        job.fails = (job.fails or 0) + 1
        done = job.fails > 3
      end
      if done then self:FinishPost(job) else C.After(0, step) end
    end
    C.After(0, step)
  end
  return n
end

-- Throw the scan away (nothing read yet, or the module was switched off).
function Auc:Cancel(text)
  if not self.scan then return end
  self.scan.cancelled = true
  self.scan = nil
  if self.ui then self.ui.bar:SetProgress(0, text or "Cancelled") self:UpdateButton() end
  Panoply:Fire("AUCTION_SCAN_DONE", 0, false)
end

-- The server answered a full scan with nothing, with far fewer auctions than the last full scan, or not at
-- all. That is a busy server, not the auction house: nothing is saved and the 15-minute wait does not start (the time of
-- the last full request goes back to what it was). The same short answer twice in a row is believed (the house did shrink).
function Auc:ServerBusy(scan, n, last)
  if self.scan ~= scan then return end
  P.Realm().lastGetAll = scan.prevGetAll or 0
  if scan.kind == "replicate" then P.DB().fullScanAccount = scan.prevAccount end   -- 1d: the account's time goes back too
  self.lastShort = n
  self:Cancel("Server busy: try again shortly")
  local why = n == 0 and "no auctions" or ("%s auctions (the last full scan had %s)"):format(Auc.Commas(n), Auc.Commas(last))
  Panoply:Print(("The auction house sent %s. The server is busy: click Scan again in a minute. Nothing was saved, and the 15-minute wait did not start."):format(why))
end
local function looksBusy(self, n)
  local last = tonumber(P.Realm().lastFullCount) or 0
  if n <= 0 then return true, last end
  if last >= Auc.BUSY_MIN and n < last * Auc.BUSY_SHARE then
    local prev = self.lastShort
    if prev and math.abs(prev - n) <= n * 0.1 then return false, last end
    return true, last
  end
  return false, last
end

-- The X (and closing the auction house) stops a scan but keeps the pages already read,
-- so a page-by-page scan that stops half way still updates those prices.
function Auc:Stop()
  local scan = self.scan
  if not scan then return 0 end
  if next(scan.seen) == nil then self:Cancel() return 0 end
  scan.cancelled = true
  local n = 0
  for _ in pairs(scan.seen) do n = n + 1 end
  return self:Commit(false, ("Stopped: saved %s items"):format(Auc.Commas(n)))
end

-------------------------------------------------------------------------------
-- Requests to the server: only from the player's click, one per click
-------------------------------------------------------------------------------
-- Auc:OnButton runs inside the button's OnClick and marks that one click as unused. The first
-- request uses it up; anything else (a timer, an event, a second request in the same click)
-- is refused here, so a bug can never turn into an automatic scan.
-- Post, confirm post, bid, cancel and starting a purchase need a REAL click: never from a timer,
-- a game event or a click token minted there. Panoply:Dispatch (game events) and C.After (timers) count how deep the code is
-- inside one of them (Panoply.InCallback); a request of these kinds made there is refused even when a click token is present.
Auc.CLICK_ONLY = { post = true, cancel = true, buy = true, quote = true }
function Auc:Request(what, fn, ...)
  if not self.click or self.click.used then
    Panoply:Debug("auctions: refused a request without a click:", what)
    self.refused = (self.refused or 0) + 1
    return false
  end
  if Auc.CLICK_ONLY[what] and Panoply.InCallback and Panoply.InCallback() then
    Panoply:Debug("auctions: refused a request from a timer or an event:", what)
    self.refused = (self.refused or 0) + 1
    return false
  end
  if type(fn) ~= "function" then return false end
  self.click.used = what
  -- a request that replaces the game's auction list makes every earlier position in it meaningless
  if what == "search" or what == "getAll" or what == "replicate" or what == "browse" or what == "more" or tostring(what):find("^page ") then
    Auc.listGen = Auc.listGen + 1
  end
  -- The call's own first answer comes back too (Era PostAuction answers false when the game holds
  -- the post for the player to confirm)
  local ok, res = pcall(fn, ...)
  if not ok then Panoply:Debug("auctions: request failed", what, res) res = nil end
  self.requests = (self.requests or 0) + 1
  return ok, res
end

-- The Sell card's listings search (the one search a selection of a Sell list row starts, and the next page when its list scrolls).
-- Only the two search kinds below pass; anything
-- else (a post, a cancel, a purchase, a scan) is refused here and must go through Auc:Request. The caller has already asked the
-- game's own ready check (Trade.lua T.CanSend); that check is the only pacing.
Auc.ASK_KINDS = { sellsearch = true, sellmore = true }
function Auc:Ask(what, fn, ...)
  if not Auc.ASK_KINDS[what] then
    Panoply:Debug("auctions: Ask refused a request that is not a search:", what)
    self.refused = (self.refused or 0) + 1
    return false
  end
  if type(fn) ~= "function" then return false end
  -- Classic: a search replaces the game's one auction list, so earlier positions in it mean nothing now
  if Auc.API() == "classic" then Auc.listGen = Auc.listGen + 1 end
  local ok, res = pcall(fn, ...)
  if not ok then Panoply:Debug("auctions: search failed", what, res) end
  self.asks = (self.asks or 0) + 1
  return ok, res
end

-- Can the server take a normal (one page) query right now? Classic only; modern always yes.
function Auc:CanQuery()
  if Auc.API() ~= "classic" or not _G.CanSendAuctionQuery then return true end
  local ok, can = pcall(CanSendAuctionQuery, "list")   -- the game's own browse button asks with "list"
  return (ok and can) and true or false
end

-------------------------------------------------------------------------------
-- Starting scans (from the Scan click)
-------------------------------------------------------------------------------
function Auc:Start(force)
  if self.scan then return false, "busy" end
  local api = Auc.API()
  if not api then return false, "no auction house API" end
  if not self.click or self.click.used then return false, "needs a click" end
  if self.Trade and self.Trade.pending then return false, "busy" end      -- a search is waiting for its answer
  local wait = self:FullScanWait()
  -- Forever scans in one go or not at all. During the wait nothing is asked for (the old browse plus up to
  -- 200 "Load more" clicks took about 15 minutes); the Scan tab rests until the wait is over
  if api == "replicate" and wait > 0 then return false, "wait" end
  if Panoply.db and Panoply.db.auctionSlowScan and api == "classic" then force = force or "paged" end
  if self.post then self:FlushPost() end
  local r = P.Realm()
  self.scan = { seen = {}, rows = { n = 0, key = {}, cnt = {}, bo = {}, bid = {}, own = {}, band = {}, idx = {}, link = {}, gen = {} },
    asked = {}, read = 0, ok = 0, total = 0, page = -1, pages = nil, started = now(), state = "asking", deals = {}, vendor = {}, stats = newStats(), prevGetAll = r.lastGetAll,
    prevAccount = P.DB().fullScanAccount }
  local scan = self.scan
  Auc.Mark(scan, "click")              -- timing mark 1: the click (marks only)
  local sent
  if api == "classic" then
    if wait <= 0 and force ~= "paged" then
      scan.kind = "full"
      sent = self:Request("getAll", _G.QueryAuctionItems, "", nil, nil, 0, false, nil, true, false, nil)
      if sent then r.lastGetAll = now() end
    else
      scan.kind = "paged"
      sent = self:QueryPage(0)
    end
  elseif api == "replicate" then
    scan.kind = "replicate"
    sent = self:Request("replicate", _G.C_AuctionHouse.ReplicateItems)
    if sent then Auc.MarkFullRequest(now()) end   -- 1d: this realm's time and the account's
  else
    scan.kind = "browse"
    scan.waiting = true
    sent = self:Request("browse", _G.C_AuctionHouse.SendBrowseQuery, { searchString = "", sorts = {}, filters = {} })
  end
  if not sent then
    self.scan = nil
    self:UpdateButton()
    return false, "server busy"
  end
  if Auc.Record then scan.rec = Auc.Record.NewSnap(scan.kind) end
  self:Progress(0, 1, scan.kind == "paged" and "Page 1: asking the auction house..." or "Asking the auction house...")
  self:UpdateButton()
  -- a full scan that gets no answer at all: the server is busy (a local timer; it never asks the server for anything)
  if scan.kind == "full" or scan.kind == "replicate" then
    C.After(Auc.ANSWER_WAIT, function()
      if self.scan == scan and scan.state == "asking" then self:ServerBusy(scan, 0, tonumber(P.Realm().lastFullCount) or 0) end
    end)
  end
  return true, scan.kind
end

-- Paged scan: ask for one page (0-based). Only from a click; refused while the server is busy.
function Auc:QueryPage(page)
  local scan = self.scan
  if not scan or scan.cancelled then return false end
  if not self:CanQuery() then return false end
  local sent = self:Request("page " .. (page + 1), _G.QueryAuctionItems, "", nil, nil, page, false, nil, false, false, nil)
  if sent then scan.page, scan.waiting, scan.state = page, true, "asking" end
  return sent
end

-- The "Next page" / "Load more" click.
function Auc:Next()
  local scan = self.scan
  if not scan or scan.state ~= "ready" then return false end
  if scan.kind == "paged" then
    if not self:CanQuery() then
      if self.ui then self.ui.wait:SetText("Server busy: click again in a moment") end
      return false
    end
    local ok = self:QueryPage(scan.page + 1)
    if ok then self:Progress(scan.page, scan.pages or 1, ("Page %d of %d: asking..."):format(scan.page + 1, scan.pages or 1)) end
    self:UpdateButton()
    return ok
  elseif scan.kind == "browse" then
    local CAH = _G.C_AuctionHouse
    scan.more = (scan.more or 0) + 1
    scan.waiting, scan.state = true, "asking"
    local ok = self:Request("more", CAH and CAH.RequestMoreBrowseResults)
    if not ok then scan.waiting, scan.state = false, "ready" end
    self:UpdateButton()
    return ok
  end
  return false
end

-------------------------------------------------------------------------------
-- Answers from the server (events): read them, never ask again from here
-------------------------------------------------------------------------------
function Auc:OnListUpdate()
  local scan = self.scan
  if not scan then return self:Passive() end
  if scan.kind == "full" then
    if scan.reading then return end
    scan.reading, scan.state = true, "reading"
    Auc.Mark(scan, "answer")           -- timing mark 2: the server's answer arrived
    scan.timeFn = classicTime
    local batch = C.pc(_G.GetNumAuctionItems, "list") or 0
    local busy, last = looksBusy(self, batch)
    if busy then return self:ServerBusy(scan, batch, last) end
    self.lastShort = nil
    scan.total = batch
    self:UpdateButton()
    self:ReadPass(1, batch, nil, classicInfo, function(waiting, ids)
      Auc.Mark(scan, "read")           -- timing mark 3: the first reading pass is done
      self:WaitItems(waiting, ids, classicInfo, function() Auc.Mark(scan, "loaded") self:Commit(true) end)
    end)
  elseif scan.kind == "paged" and scan.waiting then
    scan.waiting, scan.state = false, "reading"
    scan.timeFn = classicTime
    local batch, total = C.pc(_G.GetNumAuctionItems, "list")
    batch, total = batch or 0, total or 0
    scan.pages = math.max(1, math.ceil(total / Auc.PAGE))
    scan.total = total
    self:UpdateButton()
    -- each page waits for its items before the next click, since the next page reuses indexes 1..50
    scan.read = 0
    self:ReadPass(1, batch, nil, classicInfo, function(waiting, ids)
      self:WaitItems(waiting, ids, classicInfo, function()
        scan.pagesRead = (scan.pagesRead or 0) + 1
        local label = ("Page %d of %d"):format(scan.page + 1, scan.pages)
        if scan.page + 1 < scan.pages then
          -- wait for the player's next click; nothing is asked for from here
          scan.state = "ready"
          self:Progress(scan.page + 1, scan.pages, label)
          self:UpdateButton()
        else
          self:Progress(1, 1, label)
          self:Commit(true)
        end
      end, true)
    end, true)
  end
end

function Auc:OnReplicate()
  local scan = self.scan
  if not scan or scan.kind ~= "replicate" or scan.reading then return end
  scan.reading, scan.state = true, "reading"
  Auc.Mark(scan, "answer")             -- timing mark 2: REPLICATE_ITEM_LIST_UPDATE arrived (the server's wait ends here)
  local CAH = _G.C_AuctionHouse
  -- the time left of a replicate row, when the client has it (the band is counted from 0 there: UNVERIFIED)
  if CAH.GetReplicateItemTimeLeft then scan.timeFn, scan.zeroBased = function(i) return C.pc(CAH.GetReplicateItemTimeLeft, i) end, true end
  local n = C.pc(CAH.GetNumReplicateItems) or 0
  -- An empty or much too short answer is a busy server's (not saved, the wait does not restart)
  local busy, last = looksBusy(self, n)
  if busy then return self:ServerBusy(scan, n, last) end
  self.lastShort = nil
  scan.total = n
  self:UpdateButton()
  -- replicate indexes start at 0
  self:ReadPass(0, n - 1, nil, replicateInfo, function(waiting, ids)
    Auc.Mark(scan, "read")             -- timing mark 3: the first reading pass is done (Auc.FRAME_MS a frame)
    self:WaitItems(waiting, ids, replicateInfo, function() Auc.Mark(scan, "loaded") self:Commit(true) end)   -- mark 4: items loaded
  end)
end

local function browseRecord(seen, results, scan)
  for _, r in ipairs(results or {}) do
    local k = r.itemKey
    if k and k.itemID and r.minPrice and r.minPrice > 0 then
      local key = (k.itemSuffix and k.itemSuffix ~= 0) and (k.itemID .. ":" .. k.itemSuffix) or k.itemID
      add(seen, key, r.minPrice, r.totalQuantity or 1)
      -- the saved scan of a browse: one row for each item, its lowest price and how many are listed (the game gives no list of
      -- auctions here, so the scan's summary of the item has no market price: Record.lua)
      if scan and scan.rec then
        local q = math.max(1, math.floor(tonumber(r.totalQuantity) or 1))
        scan.rec:Add(key, q, r.minPrice * q, 0, nil, 0)
      end
      -- the Vendor tab: the cheapest unit of this item is below what a vendor pays (bought by quantity: UNVERIFIED shape)
      local v = scan and scan.deals and vendorPrice(scan, k.itemID)
      if v and r.minPrice < v then
        local ii = C.ItemInfo(k.itemID)
        scan.deals[#scan.deals + 1] = { id = k.itemID, key = key, name = ii and ii.name or nil, icon = ii and ii.icon, quality = ii and ii.quality, count = 1,
          buyout = r.minPrice, unit = r.minPrice, vendor = v, profit = v - r.minPrice, browse = true, gen = Auc.listGen }
      end
    end
  end
end
Auc.BrowseRecord = browseRecord

function Auc:OnBrowse()
  local CAH = _G.C_AuctionHouse
  local scan = self.scan
  local results = CAH and CAH.GetBrowseResults and C.pc(CAH.GetBrowseResults) or {}
  if not scan or scan.kind ~= "browse" then
    if Panoply.db and Panoply.db.auctionPassive ~= false then
      local seen = {}
      browseRecord(seen, results)
      for key, s in pairs(seen) do P.Record(key, s[1], s[2]) end
    end
    return
  end
  scan.seen, scan.deals = {}, {}
  if Auc.Record then scan.rec = Auc.Record.NewSnap("browse") end      -- the list holds every batch so far: read it again whole
  browseRecord(scan.seen, results, scan)
  scan.read, scan.total = #results, #results
  scan.waiting = false
  local full = CAH.HasFullBrowseResults and C.pc(CAH.HasFullBrowseResults)
  if full or not CAH.RequestMoreBrowseResults then
    scan.partialBrowse = not full                                     -- stopped before the game said the list was complete
    self:Commit(true)
  else
    -- more results exist: the player clicks "Load more" for the next batch
    scan.state = "ready"
    self:Progress(scan.read, math.max(scan.read, 1), ("Loaded %d items"):format(scan.read))
    self:UpdateButton()
  end
end

-- Normal browsing on Classic: remember what is on the page being looked at.
function Auc:Passive()
  if not Panoply.db or Panoply.db.auctionPassive == false or Auc.API() ~= "classic" then return 0 end
  local batch = C.pc(_G.GetNumAuctionItems, "list") or 0
  if batch <= 0 or batch > Auc.PAGE * 2 then return 0 end   -- a huge list is someone else's full scan
  local seen = {}
  for i = 1, batch do local info, link = classicInfo(i) if info then readOne(seen, info, link) end end
  local n = 0
  for key, s in pairs(seen) do P.Record(key, s[1], s[2]) n = n + 1 end
  return n
end

-- Neutral auction houses (Booty Bay, Gadgetzan, Everlook): the auctioneer has no faction.
-- Unverified in the real client; only used while the auction house is open.
function Auc:DetectNeutral()
  P.ahFaction = nil
  if _G.UnitExists and C.pc(_G.UnitExists, "npc") then
    local f = C.pc(_G.UnitFactionGroup, "npc")
    if f == nil or f == "Neutral" then P.ahFaction = "Neutral" end
  end
end

-------------------------------------------------------------------------------
-- UI on the auction house window
-------------------------------------------------------------------------------
-- Scan and Auction window are real tabs hung from the TOP edge of the game's auction window, drawn like
-- Panoply's bottom tabs (Host.lua) and outside the window, so nothing of the game's (Filter, Search, the close X) sits on
-- them or over them. They were once slim buttons inside the window's header, where Forever's own header drew over them.
-- Right to left: Scan, Auction window, then a status plate with the countdown or
-- "Asking...", and while a scan runs its progress bar and stop button.
-- When the window sits so high that the tabs would leave the screen, the strip hangs down from the same edge instead, inside the
-- window's header (its right end holds only the close X, which the strip stays clear of).
-- UNVERIFIED in a real client: the game windows' exact top edge (the strip touches GetTop of AuctionFrame / AuctionHouseFrame).
Auc.BUTTON_W = 104          -- the Scan tab's smallest width
Auc.TAB_H = 30              -- the bottom tabs' height (Skin.Tab)
Auc.STRIP_RIGHT = 40        -- the strip's right end, in from the window's right edge: clear of the close X
Auc.BAR_W = 212             -- room for "160,990 of 160,990 auctions" and "Server busy: try again shortly" above it at 1.3x text
-- No "Shopping" label any more (it opened the Buy tab's shopping lists, which the docked window, open
-- with the auction house, already shows as a tab)
Auc.SCAN_LABELS = { "Scan", "Next page", "Load more" }
Auc.SCAN_TIP = "Each click asks the auction house once. A full scan is allowed about once every 15 minutes; otherwise click Scan for page 1, then Next page for each page after it."
Auc.SCAN_TIP_FOREVER = "Each click asks the auction house once. A full scan is allowed about once every 15 minutes and is read in about a minute; while you wait, the Buy tab's shopping lists search one item per click."
function Auc.ScanTip() return Auc.API() == "replicate" and Auc.SCAN_TIP_FOREVER or Auc.SCAN_TIP end

-- One tab of the strip: Skin.Tab with the bottom tabs' brass dot, plus a pressed look and a resting (disabled) look.
local function topTab(parent, label, onClick, tip, tipBody)
  local t = Skin.Tab(parent, label, 110, nil, tip, tipBody)
  local dot = t:CreateTexture(nil, "OVERLAY")
  dot:SetSize(6, 6)
  Skin.Round(dot, 3, Skin.TEX.RFill)
  dot:SetVertexColor(Skin.colors.accent[1], Skin.colors.accent[2], Skin.colors.accent[3], 1)
  dot:SetPoint("LEFT", t, "LEFT", 12, 0)
  t.dot = dot
  local function seat(dy) t.label:ClearAllPoints(); t.label:SetPoint("CENTER", t, "CENTER", 7, dy) end
  seat(0)
  local paint = t.Paint
  function t:Paint()
    paint(self)
    if self.pressed then
      local f = Skin.colors.tabFillSel
      self.bg:SetVertexColor(f[1], f[2], f[3], 1)
    end
    if self.disabled then
      local c = Skin.colors.dim
      self.label:SetTextColor(c[1], c[2], c[3], 1)
    end
    self.dot:SetAlpha(self.disabled and 0.4 or 1)
  end
  function t:SetEnabledLook(on)
    self.disabled = not on
    if self.disabled then self.pressed = nil seat(0) end
    self:Paint()
  end
  function t:NeedWidth() return math.ceil(Skin.TextWidth(self.label) + 2 * Skin.SP.l + 18) end
  -- the tooltip still shows on a resting tab (it says why); the tab itself does not light up
  t:SetScript("OnEnter", function(self) self.hover = not self.disabled self:Paint() if self.panoplyShowTip then self.panoplyShowTip() end end)
  t:SetScript("OnLeave", function(self) self.hover = false self.pressed = nil seat(0) self:Paint() if _G.GameTooltip then GameTooltip:Hide() end end)
  t:SetScript("OnMouseDown", function(self) if self.disabled then return end self.pressed = true seat(-1) self:Paint() end)
  t:SetScript("OnMouseUp", function(self) self.pressed = nil seat(0) self:Paint() end)
  t:SetScript("OnClick", function(self, button) if not self.disabled and onClick then onClick(self, button) end end)
  t:Paint()
  return t
end
Auc.TopTab = topTab

function Auc:BuildUI()
  local host = Auc.Frame()
  if not host or self.ui then return self.ui end
  local ui = CreateFrame("Frame", "PanoplySuiteAuctionScan", host)
  ui:SetSize(410, Auc.TAB_H)
  if ui.SetFrameLevel and host.GetFrameLevel then ui:SetFrameLevel((C.pc(host.GetFrameLevel, host) or 1) + 50) end
  local b = topTab(ui, "Scan", function() Auc:OnButton() end, "Scan the auction house", Auc.SCAN_TIP)
  b:SetPoint("BOTTOMRIGHT", ui, "BOTTOMRIGHT", 0, 0)
  -- The tab rests during Forever's wait, so a click first reads the wait as it is now (the one-second ticker may
  -- not have caught up), then does what the fresh look says
  local click = b:GetScript("OnClick")
  b:SetScript("OnClick", function(self, button) Auc:UpdateButton() click(self, button) end)
  -- This opens the Auction window (shopping, cancelling, history; selling moved to the Sell tab). Called
  -- "Auction window", not "Trade" (in WoW, Trade is the player-to-player window). Its tab is lit while that window is open.
  -- It shows or hides the ONE docked window (Host.lua: Sell, Buy, History). On Era, where those three tabs sit in the game's
  -- own tab row, it is not shown (the tabs are the way in).
  local tb = topTab(ui, "Auction window", function() if Auc.Host then Auc.Host:Toggle() end Auc:UpdateButton() end, "Auction window",
    "Shows or hides the auction window docked beside this one: Sell (with My auctions), Buy (with shopping lists and Flip to vendor) and History. Every search, post, cancel and purchase is one click.")
  tb:SetPoint("BOTTOMRIGHT", b, "BOTTOMLEFT", -4, 0)
  -- the status plate: the countdown or "Asking...", and while a scan runs the stop button and progress bar
  local plate = CreateFrame("Frame", nil, ui)
  plate:SetSize(140, Auc.TAB_H)
  plate.panoplyBox = true
  plate.bg, plate.rim = Skin.Box(plate, "S", { fill = Skin.colors.tabFillIdle, fillA = 1, line = Skin.colors.hairline })
  plate:SetPoint("BOTTOMRIGHT", tb, "BOTTOMLEFT", -4, 0)
  local wait = Skin.Text(plate, 10, Skin.colors.tabIdle or Skin.colors.text)
  if wait.SetWordWrap then wait:SetWordWrap(false) end
  -- A thin bar low in the plate, its label above it (never on the fill)
  local bar = Skin.Bar(plate, 6)
  bar:SetWidth(Auc.BAR_W); bar.panoplyWidth = Auc.BAR_W
  bar:Hide()
  local x = Skin.Button(plate, "", 18, 18, function() Auc:Stop() end, "Stop the scan", "Keeps the prices already read.")
  if x.SetIcon then x:SetIcon("Close", 11) end
  x:Hide()
  ui.button, ui.bar, ui.cancel, ui.wait, ui.trade, ui.plate = b, bar, x, wait, tb, plate
  -- whatever changes the plate's contents lays the strip out again (the hint is also set straight from Next)
  local set = wait.SetText
  function wait:SetText(text) set(self, text) Auc:LayoutStrip() end
  for _, f in ipairs({ bar, x }) do
    if f.HookScript then
      f:HookScript("OnShow", function() Auc:LayoutStrip() end)
      f:HookScript("OnHide", function() Auc:LayoutStrip() end)
    end
  end
  self.ui = ui
  self:PlaceUI()
  self:UpdateButton()
  return ui
end

-- Above the window's top edge when the screen has room for the tabs there, else just inside that edge.
function Auc:PlaceUI()
  local ui, host = self.ui, Auc.Frame()
  if not ui or not host then return end
  local top = host.GetTop and C.pc(host.GetTop, host)
  local par = _G.UIParent
  local room = par and par.GetTop and C.pc(par.GetTop, par)
  local hs = host.GetEffectiveScale and C.pc(host.GetEffectiveScale, host) or 1
  local ps = par and par.GetEffectiveScale and C.pc(par.GetEffectiveScale, par) or 1
  local above = not (top and room) or (top + Auc.TAB_H) * hs <= room * ps + 0.5
  ui:ClearAllPoints()
  if above then
    ui:SetPoint("BOTTOMRIGHT", host, "TOPRIGHT", -Auc.STRIP_RIGHT, 0)
  else
    ui:SetPoint("TOPRIGHT", host, "TOPRIGHT", -Auc.STRIP_RIGHT, 0)      -- hung down from the same edge, over the header's empty right end
  end
  ui.above = above
end

-- Widths from the words at the player's text size: the Scan tab fits its longest label, so it never jumps while it changes.
function Auc:LayoutStrip()
  local ui = self.ui
  if not ui or not ui.plate then return end
  local b, tb, plate, bar, x, wait = ui.button, ui.trade, ui.plate, ui.bar, ui.cancel, ui.wait
  local cur, sw = b.label:GetText(), Auc.BUTTON_W
  for _, l in ipairs(Auc.SCAN_LABELS) do b.label:SetText(l) sw = math.max(sw, b:NeedWidth()) end
  b.label:SetText(cur)
  b:SetWidth(sw)
  tb:SetWidth(math.max(124, tb:NeedWidth()))
  local tbOn = not (Auc.Host and Auc.Host.mode == "embedded")     -- Era's tabs are in the game's own row
  if tbOn then tb:Show() else tb:Hide() end
  plate:ClearAllPoints(); plate:SetPoint("BOTTOMRIGHT", tbOn and tb or b, "BOTTOMLEFT", -4, 0)
  local hasText = (wait:GetText() or "") ~= ""
  local barOn, xOn = bar:IsShown(), x:IsShown()
  local off = 10                       -- laid out right to left, from the plate's right edge
  wait:ClearAllPoints()
  if hasText then
    wait:SetPoint("RIGHT", plate, "RIGHT", -off, 0)
    off = off + math.ceil(Skin.TextWidth(wait)) + 2 + 12
  end
  bar:ClearAllPoints()
  if barOn then
    bar:SetPoint("BOTTOMRIGHT", plate, "BOTTOMRIGHT", -off, 3)      -- low, so its label above it stays inside the plate
    off = off + Auc.BAR_W + 8
  end
  x:ClearAllPoints()
  if xOn then
    x:SetPoint("RIGHT", plate, "RIGHT", -off, 0)
    off = off + 18 + 8
  end
  local w = off                        -- the last gap is the left padding
  plate:SetWidth(w)
  -- inside the window's header (no room above it) the plate shows only while a scan runs, so it covers the header's title only
  -- then; the countdown is also in the Scan tab's tooltip
  if (hasText and ui.above ~= false) or barOn or xOn then plate:Show() else plate:Hide() end
  ui:SetWidth(sw + 4 + (tbOn and (tb:GetWidth() + 4) or 0) + w)
end

-- The button's click: exactly one server request at most (Start, Next page or Load more).
function Auc:OnButton()
  self.click = { used = false }
  local ok, err = pcall(function()
    local scan = self.scan
    if not scan then
      self:Start()                     -- during Forever's wait it asks for nothing (the tab rests)
    elseif scan.state == "ready" then self:Next() end
    -- asking / reading: the button is greyed out and does nothing
  end)
  self.click = nil
  if not ok then Panoply:Debug("auctions: click", err) end
end

-- Forever's wait, in words: "Full scan in 9:00 · last 6 min ago" (the strip) and a sentence for the tooltip
function Auc:WaitWords(w)
  -- 1d: the wait comes from another character's full scan on this account: the game may still be waiting (in-game check 6)
  if self.waitOther then
    local at = Auc.LastFullRequest()
    local short = "May still be waiting: " .. Auc.FormatWait(w)
    local long = ("Another character on this account asked for a full scan %s. The game allows one full scan every 15 minutes for the whole account, so it may still be waiting for about %s (not yet checked on WoW Forever). Meanwhile the Buy tab's shopping lists search one item per click.")
      :format(Auc.Record and Auc.Record.Ago(now() - at) or Auc.ShortAgo(now() - at), Auc.FormatWait(w))
    return short, long
  end
  local last = tonumber(P.Realm().lastScan) or 0
  local ago = last > 0 and Auc.ShortAgo(now() - last) or nil
  local short = "Full scan in " .. Auc.FormatWait(w) .. (ago and (" · last " .. ago) or "")
  local long = ("A full scan is allowed again in %s. %s Meanwhile the Buy tab's shopping lists search one item per click.")
    :format(Auc.FormatWait(w), ago and ("Your last full scan was " .. (Auc.Record and Auc.Record.Ago(now() - last) or ago) .. ".") or "There is no full scan on this realm yet.")
  return short, long
end

function Auc:UpdateButton()
  local ui = self.ui
  if not ui then return end
  local b, scan = ui.button, self.scan
  local label, enabled, hint
  local waitTip
  if not scan then
    local w = self:FullScanWait()
    label, enabled = "Scan", true
    hint = w > 0 and ("Full scan in " .. Auc.FormatWait(w))
      or (Panoply.db and Panoply.db.auctionAutoScan and "Full scan ready: click Scan" or "Full scan ready")
    if w > 0 and Auc.API() == "replicate" then
      -- The tab rests (it says why in its tooltip); the shopping lists are the Buy tab's
      enabled = false
      hint, waitTip = self:WaitWords(w)
    end
    ui.cancel:Hide()
  else
    ui.cancel:Show()
    if scan.state == "ready" then
      label = scan.kind == "browse" and "Load more" or "Next page"
      enabled = scan.kind ~= "paged" or self:CanQuery()
      if scan.kind == "paged" then
        hint = enabled and ("Click for page %d"):format(scan.page + 2) or "Server busy: a moment..."
      else
        hint = "One batch per click"
      end
    else
      label = scan.kind == "paged" and "Next page" or (scan.kind == "browse" and "Load more" or "Scan")
      enabled = false
      hint = scan.state == "asking" and "Asking..." or "Reading..."
    end
  end
  b.label:SetText(label)
  if b.SetEnabledLook then b:SetEnabledLook(enabled) end
  ui.wait:SetText(hint)
  b.tipBody = waitTip and (hint .. "\n\n" .. waitTip) or ((hint and hint ~= "") and (hint .. "\n\n" .. Auc.ScanTip()) or Auc.ScanTip())
  -- the Auction window tab is lit while that window is open (its own close button included)
  local pf = Auc.Host and Auc.Host.mode == "window" and Auc.Host.shell
  if pf and not pf.panoplyAucTab and pf.HookScript then
    pf.panoplyAucTab = true
    pf:HookScript("OnShow", function() Auc:UpdateButton() end)
    pf:HookScript("OnHide", function() Auc:UpdateButton() end)
  end
  ui.trade:SetActive(pf and pf:IsShown() and true or false)
  self:LayoutStrip()
end

function Auc:OnShow()
  self:DetectNeutral()
  self:BuildUI()
  if self.ui then self:PlaceUI() self.ui:Show() self:UpdateButton() end
  if self.Host and self.Host:Setup() then
    self.Host:SetEnabled(true)                                                -- Era: the three tabs in the game's row
    -- The docked window opens with the auction house; unless "Open the auction window with the auctioneer" is off
    if self.Host.mode == "window" and Auc.OpenWithAH() then self.Host:Open() end
    self:UpdateButton()
  end
  if not self.ticker then
    -- only refreshes the button text (countdown, "server busy"); it never sends anything
    self.ticker = C.NewTicker(1, function() if Auc.ui and Auc.ui:IsShown() and (not Auc.scan or Auc.scan.state == "ready") then Auc:UpdateButton() end end)
  end
  -- The old "scan automatically" option now only points at the button
  if Panoply.db and Panoply.db.auctionAutoScan and not self.scan and self:FullScanWait() <= 0 then
    Panoply:Print("A full auction scan is ready: click Scan on the auction house window.")
  end
end

function Auc:OnClose()
  self.open = false
  if self.scan then self:Stop() end
  if self.ticker and self.ticker.Cancel then self.ticker:Cancel() end
  self.ticker = nil
  P.ahFaction = nil
end

Auc:On("AUCTION_HOUSE_SHOW", function() Auc.open = true Auc:OnShow() end)
Auc:On("AUCTION_HOUSE_CLOSED", function() Auc:OnClose() end)
Auc:On("AUCTION_ITEM_LIST_UPDATE", function() Auc:OnListUpdate() end)
Auc:On("REPLICATE_ITEM_LIST_UPDATE", function() Auc:OnReplicate() end)
Auc:On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() Auc:OnBrowse() end)
Auc:On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function() Auc:OnBrowse() end)
-- An item the game loaded: a scan waiting for it reads its auctions again (Panoply:On, so Record.lua's own
-- GET_ITEM_INFO_RECEIVED handler stays as it is)
Panoply:On("GET_ITEM_INFO_RECEIVED", function(_, id) Auc:OnItemLoaded(id) end)
Panoply:On("ITEM_DATA_LOAD_RESULT", function(_, id) Auc:OnItemLoaded(id) end)

function Auc:Enable() end
function Auc:Disable()
  if self.scan then self:Cancel() end
  if self.post then self:FlushPost() end
  if self.ui then self.ui:Hide() end
  if self.Host then self.Host:SetEnabled(false) end
  if self.Trade then self.Trade.pending = nil end
end
