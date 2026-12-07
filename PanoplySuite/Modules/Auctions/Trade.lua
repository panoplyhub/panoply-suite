-- Auctions: trading layer. Searching, shopping lists, posting, cancelling, buying,
-- undercut checks.
-- Blizzard add-on policy, kept in code (not just in the docs):
--   * every request to the auction house server (a search, an own-auctions refresh, a post, a cancel, a
--     purchase) goes through Auc:Request, which refuses anything that is not inside a player click and allows
--     ONE request per click. There is no loop, no timer and no event handler that sends one.
--   * a search or a refresh waits for the client's permission first (CanSendAuctionQuery on Era,
--     C_AuctionHouse.IsThrottledMessageSystemReady on Forever).
--   * The Sell card's listings search is the click that selects the item's row (one search per selection, the one the game's own
--     Sell tab sends). It goes through Auc:Ask (searches only) and is paced by that same permission; see "The Sell card's listings". Post, confirm post, bid, cancel and starting a
--     commodity purchase still need a real click each, and Auc:Request refuses them from inside a timer or a game event.
--   * one post = one request. "Stacks" may be more than 1 on Era, exactly like the game's own Create
--     Auction button (one PostAuction call with numStacks); it is 1 unless the player types more. One cancel =
--     one auction. No "cancel all". "Post all worthwhile" is one post per click (Sell.lua).
--   * Buying is two clicks. The first only selects (Era) or asks the game for a quote (Forever,
--     StartCommoditiesPurchase); the second re-checks the auction and sends ONE purchase.
--   * Forever weapons, armor and every other item that is not a commodity: the first click asks the game for that item's
--     auctions (SendSearchQuery) and shows the cheapest one's price; the second re-checks that auction and sends ONE
--     PlaceBid for its buyout price. See "Buying one item auction" below.
-- Two API shapes, chosen at run time (feature-detected, never by version number):
--   "classic": QueryAuctionItems / GetAuctionItemInfo("list"|"owner") / PostAuction / CancelAuction
--   "modern":  C_AuctionHouse.SendBrowseQuery / GetBrowseResults / PostItem, PostCommodity /
--              QueryOwnedAuctions, GetOwnedAuctions / CancelAuction
-- UNVERIFIED in a real client: every call below was written from the public API documentation and
-- run against the offline stub; the Forever (modern) shapes and the Era sell slot have not been
-- tried in the game. See the report.
local ADDON, Panoply = ...
local C = Panoply.Compat
local P = Panoply.Prices
local Auc = Panoply.Auctions
local T = {}
Auc.Trade = T

-- The undercut is "1 copper under"; auctionWorth = the profit per post that makes the verdict
-- "Post it" (default 5 silver); auctionHideUnder = the Vendor tab hides deals whose profit is smaller.
for k, v in pairs({ auctionLists = {}, auctionRecent = {}, auctionUndercut = "1c", auctionSellHours = 24, auctionWorth = "5s", auctionHideUnder = "10c" }) do
  if Panoply.defaults.account[k] == nil then Panoply.defaults.account[k] = v end
end
T.TIMEOUT = 10             -- seconds before a request with no answer is forgotten (nothing is re-sent)
T.MAX_LISTS, T.MAX_TERMS, T.MAX_RECENT, T.MAX_TERM = 20, 100, 10, 60
T.HOURS = { 12, 24, 48 }    -- the three length TIERS as saved (auctionSellHours): short / medium / long; both clients take them as 1 / 2 / 3
-- 12 / 24 / 48 is only the code of a tier, never the hours on WoW Forever. The game's real hours per client:
--   classic: the hours the Era client's own button words name (AUCTION_DURATION_ONE / TWO / THREE), else 12 / 24 / 48 (the old guess)
--   forever: 2 / 8 / 24, CHECKED in the game on Dec 2 2026 (in-game check 1: the WoW Forever auction window offers 2, 8 and 24 hours).
--            The setting (auctionForeverLengths) stays, default "2-8-24", with "12-24-48" (Classic's) should the game ever change.
T.LENGTHS = { classic = { 12, 24, 48 }, ["2-8-24"] = { 2, 8, 24 }, ["12-24-48"] = { 12, 24, 48 } }
T.LENGTHS_CHECKED = { forever = true }    -- in-game check 1 done Dec 2 2026: 2 / 8 / 24 (Classic reads the game's own words)
if Panoply.defaults.account.auctionForeverLengths == nil then Panoply.defaults.account.auctionForeverLengths = "2-8-24" end
Auc.options[#Auc.options + 1] = { type = "choice", key = "auctionForeverLengths", label = "Listing lengths (WoW Forever)",
  values = { { "2-8-24", "2, 8 or 24 hours" }, { "12-24-48", "12, 24 or 48 hours" } },
  tip = "How long the game's three listing lengths are on WoW Forever: 2, 8 and 24 hours, as the auction window shows. Pick 12, 24 or 48 hours only if your auction window shows those." }
-- the deposit of a stackable good (a commodity) on WoW Forever is asked with the commodity call,
-- C_AuctionHouse.CalculateCommodityDeposit(itemID, duration, quantity) (warcraft.wiki.gg API:C_AuctionHouse.CalculateCommodityDeposit;
-- in tests/clientapi/api_forever.txt), every other item with CalculateItemDeposit(item, duration, quantity) as before. Whether
-- Forever's two answers differ is NOT CHECKED in the game (in-game check 3): the setting auctionCommodityDeposit = "commodity"
-- (default: the commodity call for commodities) or "item" (the single-item call for everything, as before Phase 1).
-- a WoW Forever single-item post sends the bid equal to the buyout (PostItem(loc, duration, 1, bid, buyout)).
-- Whether the game takes that is NOT CHECKED in the game: the setting auctionForeverItemBid = "buyout" (default, the behaviour so far)
-- or "none" (no bid: buyout only).
T.DEPOSIT_CHECKED, T.ITEM_BID_CHECKED = { forever = false }, { forever = false }
for k, v in pairs({ auctionCommodityDeposit = "commodity", auctionForeverItemBid = "buyout" }) do
  if Panoply.defaults.account[k] == nil then Panoply.defaults.account[k] = v end
end
local function foreverOnly() return C.IsForever() end
Auc.options[#Auc.options + 1] = { type = "choice", key = "auctionCommodityDeposit", label = "Deposit of stackable goods (WoW Forever)",
  values = { { "commodity", "Commodity deposit" }, { "item", "Single-item deposit" } }, only = foreverOnly,
  tip = "Which of the game's two deposit questions the Sell tab asks for stackable goods. Not checked in the game yet: if the deposit shown differs from the auction window's, pick the other one." }
Auc.options[#Auc.options + 1] = { type = "choice", key = "auctionForeverItemBid", label = "Starting bid of one item (WoW Forever)",
  values = { { "buyout", "Same as the buyout" }, { "none", "No bid: buyout only" } }, only = foreverOnly,
  tip = "What the Sell tab sends as the starting bid when it posts a weapon, armor or other single item. Not checked in the game yet: pick \"No bid\" if the game refuses such posts." }
-- 1c: ask a commodity's deposit with the commodity call?
function T.CommodityDeposit() return not (Panoply.db and Panoply.db.auctionCommodityDeposit == "item") end
-- 1g: the bid sent with a single-item post of `total` copper (nil = none: buyout only)
function T.ItemBid(total)
  if Panoply.db and Panoply.db.auctionForeverItemBid == "none" then return nil end
  return total
end
-- the three real lengths in hours for this client (short, medium, long)
function T.Lengths()
  if not C.IsForever() then
    -- Classic: the hours in the Era client's own three button words when all three name a number, else the table
    local a, b, c = T.WordHours("AUCTION_DURATION_ONE"), T.WordHours("AUCTION_DURATION_TWO"), T.WordHours("AUCTION_DURATION_THREE")
    if a and b and c then return { a, b, c } end
    return T.LENGTHS.classic
  end
  local pick = Panoply.db and Panoply.db.auctionForeverLengths
  return T.LENGTHS[pick] or T.LENGTHS["2-8-24"]
end
-- a tier (12 / 24 / 48) or the game's own duration index (1 / 2 / 3) -> the real hours on this client; anything else: medium
function T.RealHours(tier)
  local i = (tier == 1 or tier == 2 or tier == 3) and tier or T.DUR[tier] or 2
  return T.Lengths()[i]
end
-- When this save began recording real hours (PanoplySuiteAuctionDB.lengthsReal = { v = 1, t }: a new key). A row saved before it
-- carries a tier code (12 / 24 / 48) and is read through T.RealHours; a row saved from then on carries the real hours. Rows are never
-- rewritten.
function T.MarkRealHours()
  local db = P.DB()
  if type(db.lengthsReal) ~= "table" or not tonumber(db.lengthsReal.t) then db.lengthsReal = { v = 1, t = P.Now() } end
  return db.lengthsReal.t
end
function T.RowHours(row)
  if type(row) ~= "table" then return T.RealHours(24) end
  local h = tonumber(row.hours)
  local cut = P.DB().lengthsReal
  local since = type(cut) == "table" and tonumber(cut.t)
  if h and since and (tonumber(row.t) or 0) >= since then return h end
  if h and not T.DUR[h] then return h end   -- not a tier code (12 / 24 / 48): it can only be real hours
  return T.RealHours(h or 24)
end
-- "this addon has been disabled" popup on Era: the game's own Era auction window posts with
-- PostAuction(startPrice, buyoutPrice, duration 1-3, stackSize, numStacks) and prices the deposit with
-- GetAuctionDeposit(duration, startPrice, buyoutPrice, stackSize, numStacks) (Blizzard_AuctionUI, classic_era,
-- 1.15.9). An earlier build called StartAuction / CalculateAuctionDeposit with minutes (720 / 1440 / 2880), never checked.
T.DUR = { [12] = 1, [24] = 2, [48] = 3 }
T.DUR_TEXT = { [12] = "AUCTION_DURATION_ONE", [24] = "AUCTION_DURATION_TWO", [48] = "AUCTION_DURATION_THREE" }
T.DUR_PLAIN = { [12] = "Short", [24] = "Medium", [48] = "Long" }
-- the hours named in one of the game's three length words ("8 Hours" -> 8), or nil
local function wordHours(k)
  local s = _G[k]
  return type(s) == "string" and tonumber(s:match("%d+")) or nil, s
end
T.WordHours = wordHours
-- A length in real hours as a label: the game's own words when one of its three length words names exactly those hours
-- ("8 Hours"), else "8h"
function T.HoursLabel(h)
  h = tonumber(h) or T.RealHours(24)
  for _, k in ipairs({ "AUCTION_DURATION_ONE", "AUCTION_DURATION_TWO", "AUCTION_DURATION_THREE" }) do
    local n, s = wordHours(k)
    if n == h then return s end
  end
  return tostring(h) .. "h"
end
-- The name of a tier as the player's game says it: the Era game's own labels (its auction window's three
-- buttons), else the real hours ("2h" / "8h" / "24h" on WoW Forever with the default lengths). On the modern
-- auction house the game's string for the tier is used only when the number in it is the real hours (UNVERIFIED that the Forever
-- client has these strings at all, or what they say; a string naming other hours is never shown).
function T.DurLabel(hours)
  hours = T.DUR[hours] and hours or 24
  local s = _G[T.DUR_TEXT[hours]]
  if T.Kind() == "classic" and not C.IsForever() then
    return (type(s) == "string" and s ~= "") and s or T.DUR_PLAIN[hours]
  end
  local real = T.RealHours(hours)
  if type(s) == "string" and tonumber(s:match("%d+")) == real then return s end
  return T.HoursLabel(real)
end
T.UNDERCUTS = { { "1c", "1 copper" }, { "10c", "10 copper" }, { "1s", "1 silver" }, { "1%", "1 percent" }, { "2%", "2 percent" }, { "5%", "5 percent" } }
Auc.options[#Auc.options + 1] = { type = "choice", key = "auctionUndercut", label = "Undercut by", values = T.UNDERCUTS,
  tip = "When you sell, Panoply Suite suggests this much under the lowest price somebody else asks, and a click on one of the item's listings puts this much under that listing in the price box. 1 copper unless you change it. You can type any price before you post." }
T.WORTHS = { { "1s", "1 silver" }, { "5s", "5 silver" }, { "10s", "10 silver" }, { "50s", "50 silver" }, { "1g", "1 gold" } }
Auc.options[#Auc.options + 1] = { type = "choice", key = "auctionWorth", label = "Worth posting from", values = T.WORTHS,
  tip = "On the Sell tab an item says \"Post it\" when posting it earns at least this much more than a vendor pays (crafted items too). Under it, the item says \"Keep it\"." }
T.HIDES = { { "1c", "1 copper" }, { "10c", "10 copper" }, { "50c", "50 copper" }, { "1s", "1 silver" }, { "10s", "10 silver" } }
Auc.options[#Auc.options + 1] = { type = "choice", key = "auctionHideUnder", label = "Vendor tab: hide deals under", values = T.HIDES,
  tip = "The Vendor tab lists auctions that cost less than a vendor pays. Deals whose profit is smaller than this are left out of the list and the total. You can also type any amount on the tab itself." }
-- The old default was "1%", saved in every account that ever opened the auction house. The two cannot be told
-- apart from a choice made on purpose, so the saved "1%" moves to the new default (1 copper) once; any other value
-- stays. UNVERIFIED how many accounts chose "1%" deliberately (the setting came later).
function T.Migrate()
  if not Panoply.db or Panoply.db.auctionUndercutV2 then return end
  Panoply.db.auctionUndercutV2 = true
  if Panoply.db.auctionUndercut == "1%" then Panoply.db.auctionUndercut = "1c" end
end
Panoply:On("PLAYER_LOGIN", function() T.Migrate() end)

local function now() return P.Now() end

-- Which API shape this client has: "classic", "modern" or nil.
function T.Kind()
  local CAH = _G.C_AuctionHouse
  if _G.QueryAuctionItems and _G.GetAuctionItemInfo then return "classic" end
  if type(CAH) == "table" and CAH.SendBrowseQuery and CAH.GetBrowseResults then return "modern" end
  return nil
end
function T.Open() local f = Auc.Frame() return f ~= nil and (not f.IsShown or f:IsShown()) end

-------------------------------------------------------------------------------
-- Money text: "1g 20s 5c", "12g", "5s", "7c". A bare number is refused on purpose (is it gold or copper?).
-------------------------------------------------------------------------------
function T.ParseMoney(text)
  if type(text) ~= "string" then return nil end
  local s = text:lower():gsub("%s+", ""):gsub("(%d),(%d%d%d)", "%1%2"):gsub("(%d),(%d%d%d)", "%1%2")   -- "2,599g" reads back
  if s == "" then return nil end
  local total, used = 0, 0
  local rest = s
  for num, unit in s:gmatch("(%d*%.?%d+)([gsc])") do
    local v = tonumber(num)
    if not v then return nil end
    if unit ~= "g" and num:find("%.") then return nil end
    total = total + v * (unit == "g" and 10000 or unit == "s" and 100 or 1)
    used = used + #num + 1
  end
  if used == 0 or used ~= #rest then return nil end
  return math.floor(total + 0.5)
end
-- "1g 20s 5c": only the parts that are not zero ("50s", never "50s 0c"); the parser reads it back.
-- "2,599g 99s 99c" (Prices.lua P.MoneyText, the one money text of every auction screen).
function T.MoneyText(c) return P.MoneyText(c) end

-------------------------------------------------------------------------------
-- Suggested price: undercut the lowest price someone else asks.
-------------------------------------------------------------------------------
function T.ParseUndercut(v)
  v = tostring(v or "1c")
  local n, u = v:match("^(%d+)([cs%%])$")
  n = tonumber(n)
  if not n then return "percent", 1 end
  if u == "%" then return "percent", n end
  return "fixed", n * (u == "s" and 100 or 1)
end
-- lowest other-seller unit price -> the price to ask (at least 1 copper, never above the lowest)
function T.Undercut(lowest, setting)
  if not lowest or lowest <= 0 then return nil end
  local mode, v = T.ParseUndercut(setting or (Panoply.db and Panoply.db.auctionUndercut))
  local cut = mode == "percent" and math.max(1, math.floor(lowest * v / 100)) or v
  return math.max(1, lowest - cut)
end
-- rows: search results (each { unit, mine }). Returns price, basis ("competition" | "scan" | "history"), the
-- reference price, and a label. With no competition the price service's market price is asked as it is.
function T.Suggest(id, rows)
  local lowest
  for _, r in ipairs(rows or {}) do
    if r.unit and r.unit > 0 and not r.mine and (not lowest or r.unit < lowest) then lowest = r.unit end
  end
  if lowest then return T.Undercut(lowest), "competition", lowest end
  local m, rec = P.Market(id)
  if m then return m, "scan", m, rec.label end
  return nil
end
-- "Protection against posting too low": below the vendor price, or below half the usual price.
function T.TooLow(id, unit)
  local ii = id and C.ItemInfo(id)
  local vendor = ii and ii.sellPrice or 0
  if vendor > 0 and unit < vendor then return ("below the vendor price (%s)"):format(T.MoneyText(vendor)), "vendor" end
  local h = id and P.History(id)
  if h and h.hist and #h.hist > 0 then
    -- the usual price is the trimmed average of the daily lows (P.Trimmed), never the plain mean
    local lows = {}
    for _, d in ipairs(h.hist) do lows[#lows + 1] = d[2] end
    local avg = P.Trimmed(lows) or 0
    if avg > 0 and unit < avg * 0.5 then return ("less than half the usual price (%s)"):format(T.MoneyText(math.floor(avg + 0.5))), "usual" end
  end
  return nil
end

-------------------------------------------------------------------------------
-- Shopping lists (account wide, Panoply.db.auctionLists) and recent searches
-------------------------------------------------------------------------------
-- (trimmed again after the cut, so cleaning a cleaned name changes nothing: a name cut at a space does not end in one)
-- No "|" ever survives into a name: the game reads "|c" (a colour), "|T" (a picture), "|H" (a link) and "|n" (a new line) in any text it draws, so
-- a pasted or typed name must not carry them. The codes are taken out whole (a "|TInterface\Icons\X:16|t" leaves nothing, "|cffff0000FREE|r" leaves
-- "FREE"), then any "|" left over (a cut or unfinished code) goes too. The text read is cut first so a huge hostile text costs little.
T.MAX_RAW = 1000
function T.StripCodes(s)
  s = tostring(s or ""):sub(1, T.MAX_RAW)
  if not s:find("|", 1, true) then return s end
  s = s:gsub("|T[^|]*|t", ""):gsub("|A[^|]*|a", ""):gsub("|H[^|]*|h", ""):gsub("|h", "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", " ")
  return (s:gsub("|", ""))
end
local function clean(s) return (T.StripCodes(s):gsub("[%c^]", " "):gsub("^%s+", ""):gsub("%s+$", ""):sub(1, T.MAX_TERM):gsub("%s+$", "")) end
T.CleanTerm = clean         -- the text a list stores for a name (BuyList.lua adds items by it)
function T.Lists() Panoply.db.auctionLists = Panoply.db.auctionLists or {} return Panoply.db.auctionLists end
function T.NewList(name)
  local L = T.Lists()
  name = clean(name)
  if name == "" then return nil end
  for _, l in ipairs(L) do if l.name:lower() == name:lower() then return l end end
  if #L >= T.MAX_LISTS then return nil end
  local l = { name = name, terms = {} }
  L[#L + 1] = l
  return l
end
function T.DeleteList(l)
  local L = T.Lists()
  for i, x in ipairs(L) do if x == l then table.remove(L, i) return true end end
  return false
end
function T.AddTerm(l, term)
  term = clean(term)
  if not l or term == "" or #l.terms >= T.MAX_TERMS then return false end
  for _, t in ipairs(l.terms) do if t:lower() == term:lower() then return false end end
  l.terms[#l.terms + 1] = term
  return true
end
function T.RemoveTerm(l, i) if l and l.terms[i] then table.remove(l.terms, i) return true end return false end
function T.Recent() Panoply.db.auctionRecent = Panoply.db.auctionRecent or {} return Panoply.db.auctionRecent end
function T.AddRecent(term)
  term = clean(term)
  if term == "" then return end
  local R = T.Recent()
  for i = #R, 1, -1 do if R[i]:lower() == term:lower() then table.remove(R, i) end end
  table.insert(R, 1, term)
  while #R > T.MAX_RECENT do table.remove(R) end
end
-- Our own text format: "Panoply Suite list^Name^term^term".
function T.Export(l)
  if not l then return "" end
  return "Panoply Suite list^" .. l.name .. "^" .. table.concat(l.terms, "^")
end
function T.Import(text)
  if type(text) ~= "string" then return nil, "nothing to read" end
  local parts = {}
  for p in (text:gsub("[\r\n]+", "")):gmatch("[^^]+") do parts[#parts + 1] = p end
  if parts[1] ~= "Panoply Suite list" or not parts[2] then return nil, "this is not a Panoply Suite list" end
  local l = T.NewList(parts[2])
  if not l then return nil, "too many lists (" .. T.MAX_LISTS .. ")" end
  local n = 0
  for i = 3, #parts do if T.AddTerm(l, parts[i]) then n = n + 1 end end
  return l, n
end

-------------------------------------------------------------------------------
-- Clicks: run fn as the player's click. Auc:Request allows one server request inside it.
-------------------------------------------------------------------------------
function T.Click(fn, ...)
  local prev = Auc.click
  Auc.click = { used = false }
  local ok, a, b = pcall(fn, ...)
  Auc.click = prev
  if not ok then Panoply:Debug("auctions: click", a) return false, "error" end
  return a, b
end

-- May the client take another query now?
function T.CanSend()
  local k = T.Kind()
  if k == "classic" then return Auc:CanQuery() end
  local CAH = _G.C_AuctionHouse
  if k == "modern" and CAH and CAH.IsThrottledMessageSystemReady then
    local ok, ready = pcall(CAH.IsThrottledMessageSystemReady)
    return not ok or ready ~= false
  end
  return k ~= nil
end

function T:Busy() return self.pending ~= nil end
local function startPending(kind, extra)
  T.token = (T.token or 0) + 1
  local p = extra or {}
  p.kind, p.t, p.token = kind, now(), T.token
  T.pending = p
  local token = T.token
  -- forgetting a request that never got an answer is the only thing a timer does; it sends nothing
  C.After(T.TIMEOUT, function()
    if T.pending and T.pending.token == token then
      T.pending = nil
      Panoply:Fire("AUCTION_TRADE_STATE", "timeout", kind)
    end
  end)
  Panoply:Fire("AUCTION_TRADE_STATE", "asking", kind)
end
local function done(kind)
  if T.pending and T.pending.kind == kind then T.pending = nil end
  Panoply:Fire("AUCTION_TRADE_STATE", "done", kind)
end

-------------------------------------------------------------------------------
-- Search (shopping lists, selling's competition, undercut checks): one request per call
-------------------------------------------------------------------------------
-- term: item name; exact: the whole name must match. Must be called inside T.Click.
function T:Search(term, exact, purpose)
  term = clean(term)
  if term == "" then return false, "empty" end
  -- Only the game's own gate applies. Classic's search and its page scan share the game's ONE
  -- auction list (a search would overwrite the pages being read), so there a running scan still waits; Forever's full scan
  -- (ReplicateItems) has its own list.
  if Auc.scan and T.Kind() == "classic" then return false, "a scan is running" end
  if self.pending then return false, "busy" end
  local k = T.Kind()
  if not k then return false, "no auction house API" end
  if not T.CanSend() then return false, "server busy" end
  local sent
  if k == "classic" then
    sent = Auc:Request("search", _G.QueryAuctionItems, term, nil, nil, 0, false, nil, false, exact and true or false, nil)
  else
    sent = Auc:Request("search", _G.C_AuctionHouse.SendBrowseQuery, { searchString = term, sorts = {}, filters = {} })
  end
  if not sent then return false, "refused" end
  self.buy = nil                                   -- a new search puts away a purchase that was waiting for its second click
  startPending("search", { term = term, exact = exact, purpose = purpose or "shop", page = 0 })
  T.AddRecent(term)
  return true
end
-- the next page of the same search (classic only). replace = true (the Buy tab): the page replaces the list, so
-- every row shown is on the page the game holds now (a purchase goes by the row's position on that page).
function T:SearchMore(replace)
  local r = self.results
  if not r or r.kind ~= "classic" or not r.more or self.pending or Auc.scan then return false, "no more" end
  if not T.CanSend() then return false, "server busy" end
  local sent = Auc:Request("search", _G.QueryAuctionItems, r.term, nil, nil, r.page + 1, false, nil, false, r.exact and true or false, nil)
  if not sent then return false, "refused" end
  self.buy = nil
  startPending("search", { term = r.term, exact = r.exact, purpose = r.purpose, page = r.page + 1, append = not replace })
  return true
end

local function playerName() return C.pc(_G.UnitName, "player") end
local function itemName(id, link, name)
  if name and name ~= "" then return name end
  local ii = (link and C.ItemInfo(link)) or (id and C.ItemInfo(id))
  return ii and ii.name or (id and ("item " .. id)) or "?"
end

-- classic: read the "list" page that just arrived
local function readClassicList()
  local n, total = C.pc(_G.GetNumAuctionItems, "list")
  n, total = n or 0, total or 0
  local me, rows = playerName(), {}
  for i = 1, n do
    local r = { C.pc(_G.GetAuctionItemInfo, "list", i) }
    local id = r[17]
    if id then
      local count = (r[3] and r[3] > 0) and r[3] or 1
      local buyout = r[10] or 0
      local link = C.pc(_G.GetAuctionItemLink, "list", i)
      if buyout > 0 then
        rows[#rows + 1] = { id = id, link = link, key = P.ItemKey(id, link), name = itemName(id, link, r[1]), icon = r[2], quality = r[4],
          count = count, buyout = buyout, unit = buyout / count, owner = r[14], mine = (r[14] ~= nil and r[14] == me),
          left = _G.GetAuctionItemTimeLeft and C.pc(_G.GetAuctionItemTimeLeft, "list", i) or nil, index = i, page = T.pending and T.pending.page or 0 }
      end
    end
  end
  return rows, n, total
end
-- modern: the browse results (one row per item: lowest price and how many are for sale)
local function readBrowse()
  local CAH = _G.C_AuctionHouse
  local list = CAH and CAH.GetBrowseResults and C.pc(CAH.GetBrowseResults) or {}
  local rows = {}
  for _, b in ipairs(list) do
    local k = b.itemKey
    if k and k.itemID and b.minPrice and b.minPrice > 0 then
      local key = (k.itemSuffix and k.itemSuffix ~= 0) and (k.itemID .. ":" .. k.itemSuffix) or k.itemID
      rows[#rows + 1] = { id = k.itemID, key = key, name = itemName(k.itemID), count = b.totalQuantity or 1, buyout = b.minPrice, unit = b.minPrice,
        mine = b.containsOwnerItem and true or false, browse = true, itemKey = k }
    end
  end
  return rows, #list, #list
end

local function finishSearch(rows, n, total)
  local p = T.pending
  if not p or p.kind ~= "search" then return end
  table.sort(rows, function(a, b) if a.unit ~= b.unit then return a.unit < b.unit end return (a.count or 0) > (b.count or 0) end)
  local res = { kind = T.Kind(), term = p.term, exact = p.exact, purpose = p.purpose, page = p.page or 0, rows = rows, total = total, t = now(), gen = Auc.listGen }
  if p.append and T.results and T.results.term == p.term then
    local all = {}
    for _, r in ipairs(T.results.rows) do all[#all + 1] = r end
    for _, r in ipairs(rows) do all[#all + 1] = r end
    table.sort(all, function(a, b) return a.unit < b.unit end)
    res.rows = all
  end
  for _, r in ipairs(res.rows) do if r.gen == nil then r.gen = res.gen end end    -- A purchase is only valid within this list
  res.more = res.kind == "classic" and ((res.page + 1) * Auc.PAGE < (total or 0))
  local low
  for _, r in ipairs(res.rows) do if not r.mine and (not low or r.unit < low) then low = r.unit end end
  res.lowest = low
  T.results = res
  done("search")
  Panoply:Fire("AUCTION_TRADE_SEARCH", res)
end
function T:OnList()
  if T.Kind() == "classic" and not self.pending then return self:OnSellList() end   -- the Sell card's own search (below)
  if not self.pending or self.pending.kind ~= "search" or T.Kind() ~= "classic" then return end
  local rows, n, total = readClassicList()
  finishSearch(rows, n, total)
end
function T:OnBrowse()
  if not self.pending or self.pending.kind ~= "search" or T.Kind() ~= "modern" then return end
  local rows, n, total = readBrowse()
  finishSearch(rows, n, total)
end

-------------------------------------------------------------------------------
-- My auctions (cancelling tab): refresh = one request; the list is also read whenever the game sends it
-------------------------------------------------------------------------------
function T:RefreshOwned()
  if self.pending then return false, "busy" end
  -- No wait for the full scan (your own auctions are their own list on both clients)
  local k = T.Kind()
  local sent
  if k == "classic" then
    if not _G.GetOwnerAuctionItems then return false, "not available" end
    sent = Auc:Request("owned", _G.GetOwnerAuctionItems)
  elseif k == "modern" and _G.C_AuctionHouse.QueryOwnedAuctions then
    if not T.CanSend() then return false, "server busy" end
    sent = Auc:Request("owned", _G.C_AuctionHouse.QueryOwnedAuctions, {})
  else return false, "not available" end
  if not sent then return false, "refused" end
  startPending("owned")
  return true
end
local function readOwnedClassic()
  local n = C.pc(_G.GetNumAuctionItems, "owner") or 0
  local rows = {}
  for i = 1, n do
    local r = { C.pc(_G.GetAuctionItemInfo, "owner", i) }
    local id = r[17]
    if id and r[16] ~= 1 then                          -- 1 = already sold
      local count = (r[3] and r[3] > 0) and r[3] or 1
      local link = C.pc(_G.GetAuctionItemLink, "owner", i)
      local buyout = r[10] or 0
      rows[#rows + 1] = { index = i, id = id, link = link, key = P.ItemKey(id, link), name = itemName(id, link, r[1]), icon = r[2], quality = r[4],
        count = count, buyout = buyout, bid = r[11] or 0, unit = buyout > 0 and buyout / count or nil,
        left = _G.GetAuctionItemTimeLeft and C.pc(_G.GetAuctionItemTimeLeft, "owner", i) or nil }
    end
  end
  return rows
end
local function readOwnedModern()
  local CAH = _G.C_AuctionHouse
  local list = CAH and CAH.GetOwnedAuctions and C.pc(CAH.GetOwnedAuctions) or {}
  local rows = {}
  for _, a in ipairs(list) do
    local k = a.itemKey
    local id = k and k.itemID
    if id and a.auctionID and (a.status == nil or a.status == 0) then   -- 0 = active (Enum.AuctionStatus.Active)
      local qty = a.quantity or 1
      local buyout = a.buyoutAmount or 0
      -- a commodity auction reports its UNIT price, an item auction the whole price (UNVERIFIED)
      local info = CAH.GetItemKeyInfo and C.pc(CAH.GetItemKeyInfo, k)
      local unit = buyout > 0 and ((info and info.isCommodity) and buyout or buyout / qty) or nil
      rows[#rows + 1] = { auctionID = a.auctionID, id = id, link = a.itemLink, key = id, name = itemName(id, a.itemLink), count = qty,
        buyout = unit and unit * qty or 0, unit = unit, left = a.timeLeftSeconds or a.timeLeft }
    end
  end
  return rows
end
function T:OnOwned()
  local k = T.Kind()
  if not k then return end
  local old = self.owned
  local rows = k == "classic" and readOwnedClassic() or readOwnedModern()
  -- keep what was already learned about each auction (undercut checks) when the same one is still there
  for _, r in ipairs(rows) do
    for _, o in ipairs(old and old.rows or {}) do
      if o.check and o.id == r.id and o.buyout == r.buyout and o.count == r.count then r.check = o.check break end
    end
  end
  self.owned = { rows = rows, t = now() }
  done("owned")
  Panoply:Fire("AUCTION_TRADE_OWNED", self.owned)
end

-- The undercut check of one of my auctions, from a search result for its item: the lowest unit price
-- somebody else asks. state: "lowest" (mine is the cheapest), "undercut" (someone is cheaper), "alone".
function T.Judge(row, results)
  local low
  for _, r in ipairs(results.rows or {}) do
    if not r.mine and r.id == row.id and (not low or r.unit < low) then low = r.unit end
  end
  if not row.unit then return { state = "bid", t = now() } end
  if not low then return { state = "alone", t = now() } end
  if low < row.unit then return { state = "undercut", lowest = low, by = row.unit - low, t = now() } end
  return { state = "lowest", lowest = low, t = now() }
end
-- the next of my auctions that has no check yet (the "Check next" button searches this one)
function T:NextToCheck()
  for _, r in ipairs(self.owned and self.owned.rows or {}) do
    if not r.check and r.unit then return r end
  end
  return nil
end
-- Must be inside T.Click. One search for the next unchecked auction's item (exact name).
function T:CheckNext()
  local r = self:NextToCheck()
  if not r then return false, "all checked" end
  local ok, why = self:Search(r.name, true, "check")
  if ok then self.pending.checkFor = r end
  return ok, why
end
-- a "check" search finished: judge every unchecked auction of that item at once (same data)
local function applyChecks(res)
  if res.purpose ~= "check" or not T.owned then return end
  for _, r in ipairs(T.owned.rows) do
    if not r.check and r.unit and (r.name == res.term or itemName(r.id) == res.term) then r.check = T.Judge(r, res) end
  end
  Panoply:Fire("AUCTION_TRADE_OWNED", T.owned)
end

-- Cancel ONE auction. Must be inside T.Click. The row is checked against the game's list first: when
-- the list moved (another auction sold or expired) nothing is cancelled and the list must be refreshed.
function T:Cancel(row)
  if not row then return false, "no auction" end
  local k = T.Kind()
  if k == "classic" then
    local r = { C.pc(_G.GetAuctionItemInfo, "owner", row.index or 0) }
    if r[17] ~= row.id or (r[10] or 0) ~= row.buyout then return false, "stale" end
    if not Auc:Request("cancel", _G.CancelAuction, row.index) then return false, "refused" end
  elseif k == "modern" then
    local CAH = _G.C_AuctionHouse
    if CAH.CanCancelAuction and C.pc(CAH.CanCancelAuction, row.auctionID) == false then return false, "cannot cancel" end
    if not Auc:Request("cancel", CAH.CancelAuction, row.auctionID) then return false, "refused" end
  else return false, "no auction house API" end
  row.cancelled = true
  Panoply:Fire("AUCTION_TRADE_CANCELLED", row)           -- the record writes it to "did not sell"
  Panoply:Fire("AUCTION_TRADE_OWNED", self.owned)
  return true
end

-------------------------------------------------------------------------------
-- Posting (selling tab)
-------------------------------------------------------------------------------
-- Bag items worth listing: not soulbound, not locked, with a game-known name. { bag, slot, id, link, name, count, icon, quality }
function T.BagItems()
  local out, seen = {}, {}
  for _, bag in ipairs(C.BagIDs()) do
    for slot = 1, C.NumSlots(bag) do
      local s = C.SlotInfo(bag, slot)
      if s and s.itemID and not s.bound and not s.locked then
        local ii = C.ItemInfo(s.itemID)
        local key = s.itemID
        if ii and ii.name then
          local e = seen[key]
          if e then e.total = e.total + s.count
          else
            e = { bag = bag, slot = slot, id = s.itemID, link = s.link, name = ii.name, count = s.count, total = s.count, icon = s.icon or ii.icon,
                  quality = s.quality or ii.quality, stack = ii.stack or 1 }
            seen[key] = e
            out[#out + 1] = e
          end
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Put the item in the sell slot (classic) / remember its bag position (modern). No server request.
function T:Load(item)
  local k = T.Kind()
  if not k or not item then return false end
  if k == "classic" then
    if not (_G.ClickAuctionSellItemButton and _G.GetAuctionSellItemInfo) then return false end
    if _G.ClearCursor then C.pc(_G.ClearCursor) end
    if C.pc(_G.GetAuctionSellItemInfo) then          -- something is in the slot: take it back first
      C.pc(_G.ClickAuctionSellItemButton)
      if _G.ClearCursor then C.pc(_G.ClearCursor) end
    end
    C.PickupSlot(item.bag, item.slot)
    C.pc(_G.ClickAuctionSellItemButton)
    local name = C.pc(_G.GetAuctionSellItemInfo)
    if not name then
      if _G.ClearCursor then C.pc(_G.ClearCursor) end
      return false
    end
  end
  self.sale = { item = item, bag = item.bag, slot = item.slot }
  return true
end
function T:Unload()
  if T.Kind() == "classic" and self.sale and _G.GetAuctionSellItemInfo and C.pc(_G.GetAuctionSellItemInfo) then
    C.pc(_G.ClickAuctionSellItemButton)
    if _G.ClearCursor then C.pc(_G.ClearCursor) end
  end
  self.sale = nil
end
-- deposit for the post of the loaded item: `stacks` auctions (default 1) of `stack` items at `unit` copper each
-- (nil when the client cannot say)
function T:Deposit(hours, stack, unit, stacks)
  local k, s = T.Kind(), self.sale
  if not s then return nil end
  local dur = T.DUR[hours] or 2
  if k == "classic" and _G.GetAuctionDeposit then
    stack, unit = math.floor(tonumber(stack) or 0), math.floor(tonumber(unit) or 0)
    if stack < 1 or unit < 1 then return nil end
    stacks = math.max(1, math.floor(tonumber(stacks) or 1))
    local d = C.pc(_G.GetAuctionDeposit, dur, unit * stack, unit * stack, stack, stacks)
    return type(d) == "number" and d or nil
  elseif k == "modern" then
    local CAH = _G.C_AuctionHouse
    local loc = s.loc or (_G.ItemLocation and ItemLocation:CreateFromBagAndSlot(s.bag, s.slot))
    local d
    -- 1c: a commodity's deposit with the commodity call (setting auctionCommodityDeposit; in-game check 3)
    local id = s.item and s.item.id
    if id and CAH.CalculateCommodityDeposit and T.CommodityDeposit() and loc and CAH.GetItemCommodityStatus
        and C.pc(CAH.GetItemCommodityStatus, loc) == 2 then
      d = C.pc(CAH.CalculateCommodityDeposit, id, dur, stack or 1)
    else
      d = CAH.CalculateItemDeposit and loc and C.pc(CAH.CalculateItemDeposit, loc, dur, stack or 1)
    end
    return type(d) == "number" and d or nil
  end
  return nil
end
-- the deposit the game quotes for one post of a bag item that is NOT in the sell slot (the Sell tab's
-- "vendor if worse" rule, for every row of the list). Modern: the same deposit call as T:Deposit for the item's bag slot (a local
-- question, no request, the sell slot untouched). Era: the game quotes only the item in its sell slot, so only that item (else nil:
-- the rule then decides nothing).
function T:DepositFor(item, hours, stack, unit)
  if not item then return nil end
  if self.sale and self.sale.item and self.sale.item.id == item.id then return self:Deposit(hours, stack, unit, 1) end
  if T.Kind() ~= "modern" or not (item.bag and item.slot) or not _G.ItemLocation then return nil end
  local keep = self.sale
  self.sale = { item = item, bag = item.bag, slot = item.slot }
  local d = self:Deposit(hours, stack, unit, 1)
  self.sale = keep
  return d
end

-- Post the loaded item: `stacks` auctions (default 1; Era only, one request like the game's own Create Auction
-- button) of `stack` items at `unit` copper each. Must be inside T.Click.
-- Era: when the game holds the post back for the player to confirm (PostAuction answers false and fires
-- AUCTION_HOUSE_POST_WARNING), nothing is posted and the answer is "confirm"; the next Post click sends the
-- same auction again with confirm = true, as the game's own window does.
function T:Post(stack, unit, hours, confirm, stacks)
  local s, k = self.sale, T.Kind()
  if not s or not k then return false, "nothing loaded" end
  if self.pending then return false, "busy" end
  stack = math.floor(tonumber(stack) or 0)
  unit = math.floor(tonumber(unit) or 0)
  stacks = math.floor(tonumber(stacks) or 1)
  if stack < 1 or unit < 1 or stacks < 1 then return false, "bad price or stack" end
  if k ~= "classic" then stacks = 1 end              -- the modern auction house posts one quantity (UNVERIFIED shape)
  hours = T.DUR[hours] and hours or 24
  local total = unit * stack
  local dur = T.DUR[hours]
  local sent
  if k == "classic" then
    if not _G.PostAuction then return false, "not available" end
    if not C.pc(_G.GetAuctionSellItemInfo) then return false, "the sell slot is empty" end
    local posted
    sent, posted = Auc:Request("post", _G.PostAuction, total, total, dur, stack, stacks, confirm and true or false)
    if sent and not posted then return false, "confirm" end
  else
    local CAH = _G.C_AuctionHouse
    local loc = s.loc or (_G.ItemLocation and ItemLocation:CreateFromBagAndSlot(s.bag, s.slot))
    if not loc then return false, "not available" end
    local status = CAH.GetItemCommodityStatus and C.pc(CAH.GetItemCommodityStatus, loc)
    if status == 2 and CAH.PostCommodity then sent = Auc:Request("post", CAH.PostCommodity, loc, dur, stack, unit)
    elseif CAH.PostItem then sent = Auc:Request("post", CAH.PostItem, loc, dur, 1, T.ItemBid(total), total)   -- 1g: the bid by setting
    else return false, "not available" end
  end
  if not sent then return false, "refused" end
  T.MarkRealHours()   -- your posts save the real hours (T.RowHours reads older ones)
  P.RecordPost({ id = s.item.id, link = s.item.link, name = s.item.name, count = stack * stacks, unit = unit, hours = T.RealHours(hours) })
  Panoply:Fire("AUCTION_TRADE_POSTED", s.item, stack, unit, hours, stacks)
  return true
end

-------------------------------------------------------------------------------
-- Buying (the Buy tab and the Vendor tab). Two clicks, one purchase.
--   Era:     click 1 (BuyClick) sends nothing: it selects the row. Click 2 (ConfirmBuy) re-checks that the auction
--            at that position in the game's list is still the same item, count and buyout, and only then sends
--            ONE PlaceAuctionBid("list", index, buyout). A row that moved, sold or changed price sends nothing.
--   Forever: click 1 sends ONE quote request (StartCommoditiesPurchase); the game answers with COMMODITY_PRICE_UPDATED;
--            click 2 checks the quote against the limit the tab set and sends ONE ConfirmCommoditiesPurchase.
-- A row is { id, count, buyout, unit, index (Era), gen (Era: Auc.listGen when it was read), limitFor = fn(qty) -> the most
-- the whole purchase may cost (Forever) }.
-- UNVERIFIED in a real client: PlaceAuctionBid from our own button without the game's buyout dialog (Era), every
-- Forever call and event named here.
-------------------------------------------------------------------------------
-- The one purchase waiting for its second click: { row, state = "armed" | "asking" | "quoted", qty, quote = { unit, total }, token }
function T:BuyClick(row, qty)
  local k = T.Kind()
  if not k or not row then return false, "no auction house API" end
  if self.pending or Auc.scan then return false, "busy" end
  if k == "classic" then
    if not row.index or not _G.PlaceAuctionBid then return false, "not available" end
    self.buy = { row = row, state = "armed", t = now() }
    Panoply:Fire("AUCTION_TRADE_BUY", "armed", row)
    return true, "armed"
  end
  if row.isItem then return self:ItemBuyClick(row) end          -- not a commodity: its own piece, below
  local CAH = _G.C_AuctionHouse
  if not (CAH and CAH.StartCommoditiesPurchase and CAH.ConfirmCommoditiesPurchase) then return false, "not available" end
  qty = math.floor(tonumber(qty) or row.count or 1)
  if qty < 1 then return false, "bad quantity" end
  if not T.CanSend() then return false, "server busy" end
  local sent = Auc:Request("quote", CAH.StartCommoditiesPurchase, row.id, qty)
  if not sent then return false, "refused" end
  T.buyToken = (T.buyToken or 0) + 1
  local token = T.buyToken
  self.buy = { row = row, state = "asking", qty = qty, t = now(), token = token }
  C.After(T.TIMEOUT, function()
    if T.buy and T.buy.token == token and T.buy.state == "asking" then
      T.buy = nil
      Panoply:Fire("AUCTION_TRADE_BUY", "timeout", row)
    end
  end)
  Panoply:Fire("AUCTION_TRADE_BUY", "asking", row)
  return true, "asking"
end
-- Era: is the auction at the row's position still the same one? Returns true, or false and why.
function T.Recheck(row)
  if row.gen and row.gen ~= Auc.listGen then return false, "stale" end
  local r = { C.pc(_G.GetAuctionItemInfo, "list", row.index or 0) }
  local count = (r[3] and r[3] > 0) and r[3] or 1
  if r[17] ~= row.id or count ~= row.count or (r[10] or 0) ~= row.buyout then return false, "stale" end
  if r[14] ~= nil and r[14] == playerName() then return false, "yours" end
  return true
end
-- Must be inside T.Click.
function T:ConfirmBuy(row)
  local b, k = self.buy, T.Kind()
  if not b or b.row ~= row or not k then return false, "not armed" end
  if self.pending or Auc.scan then return false, "busy" end
  if k == "classic" then
    local ok, why = T.Recheck(row)
    if not ok then self.buy = nil Panoply:Fire("AUCTION_TRADE_BUY", "stale", row) return false, why end
    if not Auc:Request("buy", _G.PlaceAuctionBid, "list", row.index, row.buyout) then return false, "refused" end
  elseif b.item then
    local ok, why = self:ItemConfirm(row, b)
    if not ok then return false, why end
  else
    local CAH = _G.C_AuctionHouse
    if b.state ~= "quoted" then return false, b.state == "asking" and "busy" or "not armed" end
    local limit = row.limitFor and row.limitFor(b.qty) or nil
    if limit and b.quote.total > limit then self.buy = nil Panoply:Fire("AUCTION_TRADE_BUY", "stale", row) return false, "stale" end
    if not Auc:Request("buy", CAH.ConfirmCommoditiesPurchase, row.id, b.qty) then return false, "refused" end
  end
  -- What was paid, for the record (Forever: the quote the player confirmed)
  if k ~= "classic" and b.quote then row.paid, row.paidQty = b.quote.total, b.qty end
  if b.item then
    row.owner = b.quote.owner or row.owner
    self.lastItemBuy = { row = row, auctionID = b.quote.auctionID }
  end
  self.buy = nil
  row.bought = true
  Panoply:Fire("AUCTION_TRADE_BUY", "bought", row)
  return true
end
function T:CancelBuy() if self.buy then self.buy = nil Panoply:Fire("AUCTION_TRADE_BUY", "cancelled") end end
-- the game's answer to a quote request (Forever)
Auc:On("COMMODITY_PRICE_UPDATED", function(_, unit, total)
  local b = T.buy
  if not b or b.state ~= "asking" then return end
  b.state, b.quote = "quoted", { unit = tonumber(unit) or 0, total = tonumber(total) or 0 }
  Panoply:Fire("AUCTION_TRADE_BUY", "quoted", b.row)
end)
Auc:On("COMMODITY_PRICE_UNAVAILABLE", function()
  local b = T.buy
  if not b or b.state ~= "asking" then return end
  T.buy = nil
  Panoply:Fire("AUCTION_TRADE_BUY", "unavailable", b.row)
end)

-------------------------------------------------------------------------------
-- Buying one item auction on the modern auction house (Forever): weapons, armor and everything else that is not a
-- commodity. A separate piece from the commodity purchase above: it shares only T.buy (one purchase waits at a time),
-- the two clicks and the one-request-per-click rule. It is used only for a row the tab marked row.isItem (T.IsItemRow).
--   click 1 (T:BuyClick -> T:ItemBuyClick): ONE request, C_AuctionHouse.SendSearchQuery(itemKey, sorts, false). The game
--            answers with ITEM_SEARCH_RESULTS_UPDATED and that item's auctions. The cheapest one with a buyout that is not
--            the player's own is chosen and its price is shown: T.buy.state = "quoted", quote = { unit, total, auctionID }.
--            Nothing is bought. No auction to buy: nothing waits ("unavailable", or "yours" when only the player's own are there).
--   click 2 (T:ConfirmBuy -> T:ItemConfirm): the chosen auction is read again from what the game holds (no request): it
--            must still be there, the same item, the same buyout, not the player's own, and not above the limit the tab
--            set (row.limitFor, when it set one). Only then ONE C_AuctionHouse.PlaceBid(auctionID, buyout): a bid of the
--            buyout price buys the auction. Anything else sends nothing ("stale").
-- Nothing is asked again by itself: no retry, no loop, no timer that sends. A new list from the game while a price is
-- shown is only read; when the chosen auction is gone from it or re-priced, the purchase is put away.
-- UNVERIFIED in a real client: every call, field and event named here (SendSearchQuery, GetNumItemSearchResults,
-- GetItemSearchResultInfo and its fields, GetAuctionInfoByID, PlaceBid from our own button, ITEM_SEARCH_RESULTS_UPDATED,
-- AUCTION_HOUSE_PURCHASE_COMPLETED) is written from the public API documentation and run against the offline stub only.
-- The re-check reads the client's own list: an auction another player bought a moment ago can still be in it, and then
-- the game itself refuses the bid.
-------------------------------------------------------------------------------
-- Is this row an item auction (true) or a commodity (false)? nil when this client cannot say.
function T.IsItemRow(row)
  if T.Kind() ~= "modern" or not row then return nil end
  local CAH = _G.C_AuctionHouse
  local info = CAH.GetItemKeyInfo and row.itemKey and C.pc(CAH.GetItemKeyInfo, row.itemKey)
  if type(info) == "table" and info.isCommodity ~= nil then return info.isCommodity == false end
  local ii = row.id and C.ItemInfo(row.id)
  if ii and ii.stack then return ii.stack <= 1 end       -- what does not stack is never a commodity
  return nil
end
-- the order asked for: cheapest buyout first, when this client names that order (else the game's own)
local function buyoutFirst()
  local E = _G.Enum and _G.Enum.AuctionHouseSortOrder
  if type(E) == "table" and E.Buyout ~= nil then return { { sortOrder = E.Buyout, reverseSort = false } } end
  return {}
end
-- The auctions of the row's item the game holds now: the cheapest with a buyout that is not the player's own (nil with
-- none), and whether any of them is the player's own.
local function cheapestItemAuction(row)
  local CAH = _G.C_AuctionHouse
  local n = C.pc(CAH.GetNumItemSearchResults, row.itemKey) or 0
  local best, own
  for i = 1, n do
    local a = C.pc(CAH.GetItemSearchResultInfo, row.itemKey, i)
    if type(a) == "table" and a.auctionID and (a.buyoutAmount or 0) > 0 then
      if a.containsOwnerItem or a.containsAccountItem then own = true
      elseif not best or a.buyoutAmount < best.buyoutAmount then best = a end
    end
  end
  return best, own or false
end
-- one auction by its id, as the game holds it now (nil when it is gone)
local function itemAuctionNow(row, auctionID)
  local CAH = _G.C_AuctionHouse
  if CAH.GetAuctionInfoByID then
    local a = C.pc(CAH.GetAuctionInfoByID, auctionID)
    return type(a) == "table" and a or nil
  end
  local n = C.pc(CAH.GetNumItemSearchResults, row.itemKey) or 0
  for i = 1, n do
    local a = C.pc(CAH.GetItemSearchResultInfo, row.itemKey, i)
    if type(a) == "table" and a.auctionID == auctionID then return a end
  end
  return nil
end
-- Is the quoted auction still the same one? Returns true, or false and why. Reads only; sends nothing.
function T.RecheckItem(row, quote)
  local a = quote and itemAuctionNow(row, quote.auctionID)
  if not a or a.auctionID ~= quote.auctionID then return false, "stale" end
  if a.itemKey and a.itemKey.itemID and a.itemKey.itemID ~= row.id then return false, "stale" end
  if (a.buyoutAmount or 0) ~= quote.total then return false, "stale" end
  if a.containsOwnerItem or a.containsAccountItem then return false, "yours" end
  local limit = row.limitFor and row.limitFor(quote.qty) or nil
  if limit and quote.total > limit then return false, "stale" end
  return true
end
-- Click 1. Must be inside T.Click (T:BuyClick checked the scan, the pending request and the row).
function T:ItemBuyClick(row)
  local CAH = _G.C_AuctionHouse
  if not (CAH and CAH.SendSearchQuery and CAH.GetNumItemSearchResults and CAH.GetItemSearchResultInfo and CAH.PlaceBid) or not row.itemKey then
    return false, "not available"
  end
  if self.buy and self.buy.item and self.buy.state == "asking" then return false, "busy" end   -- one question at a time
  if not T.CanSend() then return false, "server busy" end
  local sent = Auc:Request("quote", CAH.SendSearchQuery, row.itemKey, buyoutFirst(), false)
  if not sent then return false, "refused" end
  T.buyToken = (T.buyToken or 0) + 1
  local token = T.buyToken
  self.buy = { row = row, state = "asking", qty = 1, item = true, t = now(), token = token }
  C.After(T.TIMEOUT, function()
    if T.buy and T.buy.token == token and T.buy.state == "asking" then
      T.buy = nil
      Panoply:Fire("AUCTION_TRADE_BUY", "timeout", row)
    end
  end)
  Panoply:Fire("AUCTION_TRADE_BUY", "asking", row)
  return true, "asking"
end
-- The game's answer (an event: it reads, it never asks). itemKey: the item the list is for, when the game says.
function T:OnItemResults(itemKey)
  local b = self.buy
  if not b or not b.item then return end
  local row = b.row
  if type(itemKey) == "table" and itemKey.itemID and itemKey.itemID ~= row.id then return end
  if b.state == "quoted" then
    -- a newer list while the price is shown: the chosen auction must still be in it, unchanged
    local ok = T.RecheckItem(row, b.quote)
    if not ok then self.buy = nil Panoply:Fire("AUCTION_TRADE_BUY", "stale", row) end
    return
  end
  if b.state ~= "asking" then return end
  local a, own = cheapestItemAuction(row)
  if not a then
    self.buy = nil
    Panoply:Fire("AUCTION_TRADE_BUY", own and "yours" or "unavailable", row)
    return
  end
  local qty = (a.quantity and a.quantity > 0) and a.quantity or 1
  local quote = { unit = a.buyoutAmount / qty, total = a.buyoutAmount, auctionID = a.auctionID, qty = qty,
    owner = type(a.owners) == "table" and a.owners[1] or nil, link = a.itemLink }
  local limit = row.limitFor and row.limitFor(qty) or nil
  if limit and quote.total > limit then
    self.buy = nil
    Panoply:Fire("AUCTION_TRADE_BUY", "stale", row)
    return
  end
  b.state, b.quote, b.qty = "quoted", quote, qty
  Panoply:Fire("AUCTION_TRADE_BUY", "quoted", row)
end
-- Click 2. Must be inside T.Click (T:ConfirmBuy checked that this row is the one waiting). Returns true when the ONE
-- purchase was sent; false and why when nothing was.
function T:ItemConfirm(row, b)
  local CAH = _G.C_AuctionHouse
  if b.state ~= "quoted" then return false, b.state == "asking" and "busy" or "not armed" end
  if not (CAH and CAH.PlaceBid) then return false, "not available" end
  local ok, why = T.RecheckItem(row, b.quote)
  if not ok then
    self.buy = nil
    Panoply:Fire("AUCTION_TRADE_BUY", "stale", row)
    return false, why
  end
  if not Auc:Request("buy", CAH.PlaceBid, b.quote.auctionID, b.quote.total) then return false, "refused" end
  return true
end
Auc:On("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey) T:OnItemResults(itemKey) end)
-- the game says a purchase went through (UNVERIFIED): told on, so the tab can say so. Nothing is sent.
Auc:On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(_, auctionID)
  local l = T.lastItemBuy
  if not l or l.auctionID ~= auctionID then return end
  T.lastItemBuy = nil
  Panoply:Fire("AUCTION_TRADE_BUY", "completed", l.row)
end)

-------------------------------------------------------------------------------
-- The Sell card's listings (0.9.9.8 Sell search: "Selecting an item in the Sell list IS the click: it runs the
-- game Sell tab's own search"). Selecting a row on the Sell list starts AT MOST ONE search, the one the game's own Sell tab sends when
-- that item is put in its sell slot. Nothing else starts one: no search from showing the tab, from a timer, from a scan finishing or
-- from a post. The search goes through Auc:Ask ("sellsearch"; the extra pages "sellmore"). Posting, bidding, cancelling and buying
-- stay in Auc:Request: a real click each.
-- How the game's Sell tab asks (Blizzard Forever 1.60.1 UI source, Blizzard_AuctionHouseUI/Shared):
--   * AuctionHouseFrameMixin:SetPostItem (Blizzard_AuctionHouseFrame.lua 608-632): C_AuctionHouse.GetItemCommodityStatus(itemLocation);
--     Unknown (0) = "No item data, bail out": NOTHING is sent. Commodity (2): the commodities sell frame. Item (1): the item sell frame.
--   * Commodity: AuctionHouseCommoditiesSellFrameMixin:SetItem (Blizzard_AuctionHouseCommoditiesSellFrame.lua 153-167):
--     key = GetItemKeyFromItem(itemLocation); QueryItem(SellCommodities, key) with no byItemID.
--   * Item: AuctionHouseItemSellFrameMixin:SetItem (Blizzard_AuctionHouseItemSellFrame.lua 346-392): key = GetItemKeyFromItem, then
--     AuctionHouseUtil.ConvertItemSellItemKey (Blizzard_AuctionHouseUtil.lua 484-497: itemLevel and itemSuffix set to 0 only when
--     GetItemKeyInfo(key).isEquipment); QueryItem(SellItems, key, itemKeyInfo and itemKeyInfo.isEquipment).
--   * AuctionHouseFrameMixin:QueryItem (Blizzard_AuctionHouseFrame.lua 737-757): byItemID (gear) -> SendSellSearchQuery(key, sorts,
--     separateOwnerItems); else SendSearchQuery(key, sorts, separateOwnerItems). separateOwnerItems is true only for the My Auctions
--     contexts (line 747), so the Sell tab sends false. sorts = the context's saved sorts: SellItems is an "item context" (line 183-188)
--     and starts as { Buyout, Bid } (line 201-202); SellCommodities is in no list, so its sorts are {} (line 194-207, 237-239).
--   * More rows: only when the list scrolls near its end (30 rows: Blizzard_AuctionHouseCommoditiesList.lua 2, 99-107;
--     Blizzard_AuctionHouseItemSellFrame.lua 2, 372-381). Here: T:SellMore, from the card's list scrolling (Sell.lua), never from an answer.
--   Commodity answers: COMMODITY_SEARCH_RESULTS_UPDATED / _ADDED (itemID) and _RECEIVED (no payload); GetNumCommoditySearchResults /
--   GetCommoditySearchResultInfo(itemID). Item answers: ITEM_SEARCH_RESULTS_UPDATED / _ADDED (itemKey); GetNumItemSearchResults /
--   GetItemSearchResultInfo(key) with the key that was SENT (the converted one for gear).
-- If the game is not ready at the click (T.CanSend), that one search waits and goes once the game says ready (its own event, or a look
-- every T.SELL_POLL), at most T.SELL_WAIT seconds; it is still the click's own search. Selecting another item replaces it.
-- A completed answer: its lowest price each, quantity and time go into the price data the way a scan's do (Prices.lua P.Record), and its
-- single auctions are kept for 7 days (Record.lua R.SaveSearched: only items you searched).
--   Classic (retired client; kept): QueryAuctionItems(name, ..., page, exact), the next page only when the list scrolls.
-- Timing marks only (the search's speed is not changed): when the item was picked, the first answer. The last T.SELL_KEEP are saved
-- (PanoplySuiteAuctionDB.sellSearchTimes).
-- UNVERIFIED in a real client: every call, field and event named here (written from the Blizzard UI source and the API documentation,
-- run against the offline stub only); GetItemKeyInfo may answer nil until the item key's info is loaded (the game's own Sell tab then
-- treats the item as not gear, and so does this); GetTimeLeftBandInfo's answer.
-------------------------------------------------------------------------------
T.SELL_POLL = 0.5          -- seconds between two looks at the game's ready check while the selected item's search waits (a look sends nothing)
T.SELL_WAIT = 30           -- seconds that search waits for the game to be ready before it gives up (nothing is sent after that)
T.SELL_PAGES = 50          -- the most pages one item's listings are read in
T.SELL_KEEP = 10           -- sell search timings saved
T.SELL_MORE_AT = 30        -- the next page is asked for when fewer rows than this are left under the list's bottom (the game's own 30)
-- precise seconds, for the timing marks (Auctions.lua)
function T.Precise() return Auc.Precise() end
local function sellReaders(how)
  local CAH = _G.C_AuctionHouse
  if type(CAH) ~= "table" then return false end
  if how == "commodity" then return CAH.SendSearchQuery ~= nil and CAH.GetNumCommoditySearchResults ~= nil and CAH.GetCommoditySearchResultInfo ~= nil end
  local send = how == "gear" and CAH.SendSellSearchQuery or CAH.SendSearchQuery
  return send ~= nil and CAH.GetNumItemSearchResults ~= nil and CAH.GetItemSearchResultInfo ~= nil
end
-- the item sell context's sorts as the game starts them: Buyout, then Bid (Blizzard_AuctionHouseFrame.lua 201-202)
function T.ItemSellSorts()
  local E = _G.Enum and _G.Enum.AuctionHouseSortOrder
  if type(E) ~= "table" or E.Buyout == nil or E.Bid == nil then return {} end
  return { { sortOrder = E.Buyout, reverseSort = false }, { sortOrder = E.Bid, reverseSort = false } }
end
-- How the game's Sell tab would ask for this bag item: { how = "commodity" | "item" | "gear", key, id, sorts }, or nil and why
-- ("unknown": the game has no item data yet, or no answer: nothing is sent, as the game's own SetPostItem bails out).
function T.SellQuery(item)
  local CAH = _G.C_AuctionHouse
  if type(CAH) ~= "table" or not CAH.GetItemCommodityStatus or not CAH.GetItemKeyFromItem then return nil, "unavailable" end
  local IL = _G.ItemLocation
  local loc = item and item.bag and item.slot and type(IL) == "table" and IL.CreateFromBagAndSlot and C.pc(IL.CreateFromBagAndSlot, IL, item.bag, item.slot)
  if not loc then return nil, "unknown" end
  local E = _G.Enum and _G.Enum.ItemCommodityStatus
  local COMMODITY, ITEM = (E and E.Commodity) or 2, (E and E.Item) or 1
  local st = C.pc(CAH.GetItemCommodityStatus, loc)
  if st ~= COMMODITY and st ~= ITEM then return nil, "unknown" end
  local key = C.pc(CAH.GetItemKeyFromItem, loc)
  if type(key) ~= "table" then return nil, "unknown" end
  local id = tonumber(key.itemID) or item.id
  if st == COMMODITY then return { how = "commodity", key = key, id = id, sorts = {} } end
  local info = CAH.GetItemKeyInfo and C.pc(CAH.GetItemKeyInfo, key)
  local gear = type(info) == "table" and info.isEquipment == true
  if gear then
    -- AuctionHouseUtil.ConvertItemSellItemKey: the game's own when it is loaded, else the same two lines
    local U = _G.AuctionHouseUtil
    local conv = type(U) == "table" and U.ConvertItemSellItemKey and C.pc(U.ConvertItemSellItemKey, key)
    if type(conv) == "table" then key = conv else key.itemLevel, key.itemSuffix = 0, 0 end
  end
  return { how = gear and "gear" or "item", key = key, id = id, sorts = T.ItemSellSorts() }
end
local function sellFire(s) Panoply:Fire("AUCTION_TRADE_SELL", s) end

-- Start the listings search of one bag item: called ONLY from selecting its row on the Sell list (Sell.lua S.Pick). Returns true when
-- the search is on its way or waits for the game's ready check; false and why when nothing is sent ("unknown": the game has not
-- loaded the item; "not available": this client cannot list it).
function T:SellSearch(item)
  if not item or not item.id then return false, "no item" end
  local k = T.Kind()
  if not k then return false, "no auction house API" end
  T.sellToken = (T.sellToken or 0) + 1
  local s = { token = T.sellToken, id = item.id, name = item.name, item = item, kind = k, rows = {}, state = "waiting", page = 0,
    pages = 0, since = now(), t0 = T.Precise() }
  self.sell = s
  if k == "modern" then
    local q, why = T.SellQuery(item)
    if not q then
      s.state, s.why = why == "unavailable" and "unavailable" or "unknown", why
      sellFire(s)
      return false, why
    end
    if not sellReaders(q.how) then
      s.state, s.why = "unavailable", "not available"
      sellFire(s)
      return false, "not available"
    end
    s.q, s.key, s.commodity = q, q.key, q.how == "commodity"
  end
  sellFire(s)
  T.SellTry()
  return true
end
function T:SellForget() self.sell = nil end

local function sellWait(s)
  if s.timer then return end
  s.timer = true
  C.After(T.SELL_POLL, function() s.timer = nil if T.sell == s then T.SellTry() end end)
end
-- the "no answer" timer of one request: it only forgets (it sends nothing)
local function forget(s, n, back)
  C.After(T.TIMEOUT, function()
    if T.sell == s and s.asked == n and (s.state == "asking" or s.state == "more") then
      if s.state == "more" then s.state, s.why = back, "no answer to the next page"
      else s.state, s.why = "timeout", "no answer" end
      sellFire(s)
    end
  end)
end
-- Send the selected item's ONE search once the game is ready. A look at the ready check sends nothing; the game saying yes sends
-- exactly one request. Only a search in state "waiting" (selected, not sent yet) is ever sent from here.
function T.SellTry()
  local s = T.sell
  if not s or s.state ~= "waiting" then return false end
  if now() - s.since > T.SELL_WAIT then
    s.state, s.why = "timeout", "the game was not ready"
    sellFire(s)
    return false
  end
  local classic = s.kind == "classic"
  -- Classic: the game has one auction list; a Buy tab search or a scan using it now goes first
  if classic and (T.pending or (Auc.scan and (Auc.scan.kind == "full" or Auc.scan.kind == "paged"))) then sellWait(s) return false end
  if not T.CanSend() then sellWait(s) return false end
  local CAH = _G.C_AuctionHouse
  s.state, s.asked = "asking", (s.asked or 0) + 1      -- before the call: an answer the game gives inside it is taken
  local n = s.asked
  local sent
  if classic then
    sent = Auc:Ask("sellsearch", _G.QueryAuctionItems, s.name, nil, nil, s.page, false, nil, false, true, nil)
  else
    local q = s.q
    s.sent = q.how
    sent = Auc:Ask("sellsearch", q.how == "gear" and CAH.SendSellSearchQuery or CAH.SendSearchQuery, q.key, q.sorts, false)
  end
  if not sent then
    s.state, s.why = "unavailable", "refused"
    sellFire(s)
    return false
  end
  if s.state == "asking" then forget(s, n) end
  sellFire(s)
  return true
end

-- The next page of the selected item's listings: only when the card's list scrolls near its end (Sell.lua), like the game's own list.
-- Sends nothing while the game is not ready (the next scroll asks again) and nothing once the list is full.
function T:SellMore(id)
  local s = self.sell
  if not s or s.id ~= id or s.state ~= "ready" or s.full then return false end
  if (s.pages or 0) >= T.SELL_PAGES then return false end
  if s.kind == "classic" and (T.pending or (Auc.scan and (Auc.scan.kind == "full" or Auc.scan.kind == "paged"))) then return false end
  if not T.CanSend() then return false end
  local CAH = _G.C_AuctionHouse
  s.state, s.asked = "more", (s.asked or 0) + 1
  local n = s.asked
  local sent
  if s.kind == "classic" then
    s.page = s.page + 1
    sent = Auc:Ask("sellmore", _G.QueryAuctionItems, s.name, nil, nil, s.page, false, nil, false, true, nil)
  elseif s.commodity then sent = Auc:Ask("sellmore", CAH.RequestMoreCommoditySearchResults, s.q.id)
  else sent = Auc:Ask("sellmore", CAH.RequestMoreItemSearchResults, s.key) end
  if not sent then s.state = "ready" return false end
  if s.state == "more" then forget(s, n, "ready") end
  sellFire(s)
  return true
end

-- Time left as the game gave it: the seconds ("3 h 20 min", "45 min"), else the band's range the game names
-- (GetTimeLeftBandInfo), else the game's own word for the band; "not given" when the game said nothing.
local function shortSpan(sec)
  sec = math.floor(sec)
  if sec < 3600 then return ("%d min"):format(math.max(1, math.floor(sec / 60))) end
  local h = math.floor(sec / 3600)
  if h < 10 then
    local m = math.floor((sec - h * 3600) / 60)
    return m > 0 and ("%d h %d min"):format(h, m) or ("%d h"):format(h)
  end
  if h < 48 then return ("%d h"):format(h) end
  return ("%d days"):format(math.floor(h / 24))
end
T.BAND_WORDS = { "Short", "Medium", "Long", "Very long" }
function T.LeftText(r)
  local sec = r and tonumber(r.leftSec)
  if sec and sec > 0 then return shortSpan(sec) end
  local band = r and tonumber(r.band)
  if not band then return "not given" end
  local CAH = _G.C_AuctionHouse
  if r.kind ~= "classic" and type(CAH) == "table" and CAH.GetTimeLeftBandInfo then
    local ok, a, b = pcall(CAH.GetTimeLeftBandInfo, band)
    local lo, hi
    if ok and type(a) == "table" then lo, hi = tonumber(a.timeLeftMinSeconds), tonumber(a.timeLeftMaxSeconds)
    elseif ok then lo, hi = tonumber(a), tonumber(b) end
    if lo and hi and hi > 0 then return (lo > 0 and (shortSpan(lo) .. " to ") or "under ") .. shortSpan(hi) end
  end
  -- the game's words for its bands: Classic counts them 1-4, the modern auction house 0-3
  local n = r.kind == "classic" and band or band + 1
  local s = _G["AUCTION_TIME_LEFT" .. n]
  if type(s) == "string" and s ~= "" then return s end
  return T.BAND_WORDS[n] or "not given"
end

local function readSellCommodity(s)
  local CAH = _G.C_AuctionHouse
  local id = s.q.id
  local n = C.pc(CAH.GetNumCommoditySearchResults, id) or 0
  local rows = {}
  for i = 1, n do
    local a = C.pc(CAH.GetCommoditySearchResultInfo, id, i)
    if type(a) == "table" and (tonumber(a.unitPrice) or 0) > 0 then
      local own = (tonumber(a.numOwnerItems) or 0) > 0 or a.containsOwnerItem
      rows[#rows + 1] = { unit = a.unitPrice, count = tonumber(a.quantity) or 0, leftSec = a.timeLeftSeconds, mine = own and true or false,
        auctionID = a.auctionID, kind = "modern" }
    end
  end
  local full = not CAH.HasFullCommoditySearchResults or C.pc(CAH.HasFullCommoditySearchResults, id) ~= false
  local total = CAH.GetCommoditySearchResultsQuantity and C.pc(CAH.GetCommoditySearchResultsQuantity, id) or nil
  return rows, full, total
end
local function readSellItems(s)
  local CAH = _G.C_AuctionHouse
  local n = C.pc(CAH.GetNumItemSearchResults, s.key) or 0
  local rows, bidOnly = {}, 0
  for i = 1, n do
    local a = C.pc(CAH.GetItemSearchResultInfo, s.key, i)
    if type(a) == "table" then
      local qty = (tonumber(a.quantity) or 0) > 0 and a.quantity or 1
      local buy = tonumber(a.buyoutAmount) or 0
      if buy > 0 then
        rows[#rows + 1] = { unit = buy / qty, count = qty, leftSec = a.timeLeftSeconds, band = a.timeLeft, auctionID = a.auctionID,
          mine = (a.containsOwnerItem or a.containsAccountItem) and true or false, kind = "modern" }
      else bidOnly = bidOnly + 1 end
    end
  end
  s.bidOnly = bidOnly
  local full = not CAH.HasFullItemSearchResults or C.pc(CAH.HasFullItemSearchResults, s.key) ~= false
  local total = CAH.GetItemSearchResultsQuantity and C.pc(CAH.GetItemSearchResultsQuantity, s.key) or nil
  return rows, full, total
end
local function saveSellTime(s)
  local db = P.DB()
  if type(db.sellSearchTimes) ~= "table" then db.sellSearchTimes = {} end
  local L = db.sellSearchTimes
  local function ms(t) return t and math.floor((t - s.t0) * 1000 + 0.5) or nil end
  table.insert(L, 1, { t = now(), id = s.id, first = ms(s.firstAt), full = ms(s.fullAt), pages = s.pages, rows = #s.rows,
    firstRows = s.firstRows, total = tonumber(s.total) or nil, complete = s.full, how = s.sent })
  while #L > T.SELL_KEEP do table.remove(L) end
end
-- The price data key of a searched item: a gear search was sent with no item level or suffix (it answers every variant), so it is
-- saved under the plain item ID; anything else under the item's own key, the way a scan saves it (Prices.lua P.ItemKey).
function T.SellPriceKey(s)
  if s.sent == "gear" then return s.id end
  return P.ItemKey(s.id, s.item and s.item.link)
end
-- A completed answer into the saved data: the lowest price each and the quantity (every auction with a buyout, yours too, exactly
-- what a scan counts: Auctions.lua readOne), at this time (Prices.lua P.Record); and the single auctions (Record.lua R.SaveSearched,
-- kept 7 days). The scan's rows of the item are replaced (R.DropBagRows). Never raises.
local function saveLive(s)
  local ok, err = pcall(function()
    local key = T.SellPriceKey(s)
    local low, qty = nil, 0
    local out = {}
    local Rec = Auc.Record
    for _, r in ipairs(s.rows) do
      local c = math.max(1, tonumber(r.count) or 1)
      qty = qty + c
      if r.unit and (not low or r.unit < low) then low = r.unit end
      local band = 0
      if Rec and Rec.Band then
        if r.leftSec and tonumber(r.leftSec) and tonumber(r.leftSec) > 4 then band = Rec.Band(r.leftSec)
        elseif r.band ~= nil then band = Rec.Band(r.band, r.kind ~= "classic") end
      end
      out[#out + 1] = { stack = c, buyout = math.floor(r.unit * c + 0.5), band = band, mine = r.mine }
    end
    if s.commodity and s.full and tonumber(s.total) and tonumber(s.total) > qty then qty = tonumber(s.total) end
    local t = now()
    if low then P.Record(key, low, qty, t) end
    s.recorded = low ~= nil
    if Rec and Rec.SaveSearched then Rec.SaveSearched(key, out, t) end
    if Rec and Rec.DropBagRows then Rec.DropBagRows(s.id) end
  end)
  if not ok then Panoply:Debug("auctions: saving the sell search", err) end
end
-- one answer of the game: the rows so far. Extra pages are asked for only by the card's list (T:SellMore), never from here.
local function sellAnswer(s, rows, full, total)
  table.sort(rows, function(a, b)
    if a.unit ~= b.unit then return a.unit < b.unit end
    if a.mine ~= b.mine then return not a.mine end
    return (a.count or 0) > (b.count or 0)
  end)
  s.rows, s.t, s.total, s.pages = rows, now(), total, (s.pages or 0) + 1
  local t = T.Precise()
  if not s.firstAt then s.firstAt, s.firstRows, s.firstTotal = t, #rows, total end
  s.state, s.full = "ready", full and true or false
  if full and not s.fullAt then s.fullAt = t end
  if not s.timed then s.timed = true saveSellTime(s) end
  saveLive(s)
  sellFire(s)
end
-- Forever: the game's answer to the query that was SENT (s.sent): a commodity's events for a commodity search, the item events for an
-- item or gear search, matched on the item ID (COMMODITY_SEARCH_RESULTS_RECEIVED names none). Taken in any state but before the send
-- ("waiting": nothing of ours is out) and after a give-up.
function T:OnSellResults(commodity, which)
  local s = self.sell
  if not s or s.kind ~= "modern" or not s.q or not s.sent then return end
  if s.state ~= "asking" and s.state ~= "ready" and s.state ~= "more" and s.state ~= "timeout" then return end
  if (s.sent == "commodity") ~= commodity then return end
  if commodity then
    if which ~= nil and tonumber(which) ~= s.q.id then return end
  elseif type(which) == "table" and which.itemID and which.itemID ~= s.q.id then return end
  local rows, full, total = (commodity and readSellCommodity or readSellItems)(s)
  sellAnswer(s, rows, full, total)
end
-- Classic: a page of the game's one list arrived while no Buy tab search waits for it
function T:OnSellList()
  local s = self.sell
  if not s or s.kind ~= "classic" or (s.state ~= "asking" and s.state ~= "more") then return end
  local rows, _, total = readClassicList()
  local all = {}
  if s.page > 0 then for _, r in ipairs(s.rows) do all[#all + 1] = r end end
  for _, r in ipairs(rows) do
    if r.id == s.id then all[#all + 1] = { unit = r.unit, count = r.count, band = r.left, mine = r.mine, kind = "classic" } end
  end
  local full = (s.page + 1) * Auc.PAGE >= (tonumber(total) or 0)
  sellAnswer(s, all, full, total)
end
Auc:On("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, id) T:OnSellResults(true, id) end)
Auc:On("COMMODITY_SEARCH_RESULTS_ADDED", function(_, id) T:OnSellResults(true, id) end)
Auc:On("COMMODITY_SEARCH_RESULTS_RECEIVED", function() T:OnSellResults(true, nil) end)
Auc:On("ITEM_SEARCH_RESULTS_UPDATED", function(_, key) T:OnSellResults(false, key) end)
Auc:On("ITEM_SEARCH_RESULTS_ADDED", function(_, key) T:OnSellResults(false, key) end)
-- the game is ready for the next request: the selected item's waiting search goes now (it was waiting for exactly this)
Auc:On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() T.SellTry() end)

-------------------------------------------------------------------------------
-- Events (answers only: nothing here sends a request; the Sell card's waiting search above is the one exception, and it is a
-- search, paced by the game's own ready check)
-------------------------------------------------------------------------------
Auc:On("AUCTION_ITEM_LIST_UPDATE", function() T:OnList() end)
Auc:On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() T:OnBrowse() end)
Auc:On("AUCTION_OWNED_LIST_UPDATE", function() T:OnOwned() end)
Auc:On("OWNED_AUCTIONS_UPDATED", function() T:OnOwned() end)
Panoply:Listen("AUCTION_TRADE_SEARCH", function(res) applyChecks(res) end)
Auc:On("AUCTION_HOUSE_CLOSED", function() T.pending, T.results, T.owned, T.sale, T.buy, T.lastItemBuy, T.sell = nil, nil, nil, nil, nil, nil, nil end)
