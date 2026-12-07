-- Panoply Suite profession prices (0.9.9.9).
-- What one unit costs to BUY for a plan, what a crafted item SELLS for, a recipe's PROFIT, and the use level of what a recipe makes.
-- The numbers come from the one price service (Modules/Auctions/Prices.lua: your typed prices, Panoply's scans, Panoply Hub's
-- Blizzard prices, the companion file); this file only decides which number a plan may use and says how sure it is:
--   * A missing price is "no price", never 0. It is left out of every total, and the total says so.
--   * The auction price is the smoothed recent price: the middle of the listings, or the
--     trimmed average of the daily lows (P.MarketOf), never the single lowest listing.
--   * Every auction price carries its age. Over PM.OLD (24 hours) it is "old" (shown amber); over PM.STALE (7 days) it counts as
--     missing. A price dated more than PM.AHEAD (a day) in the future (a clock that was set back) counts as missing too: its age
--     cannot be known.
--   * Selling: the auction house's cut (5% at your faction's house, P.AHCut) comes off; the floor is the vendor's sell price (what a
--     vendor pays for it), the least the item is worth. Disenchant value is not part of the floor yet (no disenchant odds data).
--   * The cheapest route (Engine/Professions.lua) ranks with these buy prices; a material with no price is ranked at the data's own
--     estimate (or PM.NO_PRICE_RANK when there is none, so it is avoided where anything priced covers the stretch) and the plan
--     lists it: the page then never calls the route cheapest without saying which prices are missing.
local ADDON, Panoply = ...
local PM = {}
Panoply.ProfMarket = PM
local C = Panoply.Compat

PM.OLD = 24 * 3600           -- an auction price older than this is old (amber)
PM.STALE = 7 * 86400         -- older than this it counts as missing
PM.AHEAD = 86400             -- dated further ahead of now than this: no usable date (missing)
PM.NO_PRICE_RANK = 10000     -- copper a unit with no number at all weighs in the route search only (1 gold): never shown, never totalled
PM.BARELY = 1.25             -- an auction sale under 1.25 x the vendor's price only "barely beats vendor"

local function P() return Panoply.Prices end
local function PD() return Panoply.ProfData end
local function pos(v) v = tonumber(v) return (v and v > 0) and v or nil end

-- A call that failed is reported once (Report a Problem's "caught" errors), never swallowed: a broken price service would otherwise
-- show "no price yet" on every material with no trace of why.
local noted = {}
local function note(where, err)
  local key = where .. "\0" .. tostring(err)
  if noted[key] then return end
  noted[key] = true
  local R = Panoply.Reports
  if R and R.NoteError then R:NoteError("caught", ("%s failed: %s"):format(where, tostring(err)), "", "profession prices") end
end

-- the auction record of an item: copper each (smoothed), its age in seconds (nil = unknown), its basis, the record itself
function PM.Auction(id)
  local Pr = P()
  if not (Pr and Pr.Lookup and id) then return nil end
  local ok, rec = pcall(Pr.Lookup, id)
  if not ok then note("Price lookup", rec) return nil end
  if type(rec) ~= "table" then return nil end
  local each, basis, age = Pr.MarketOf(rec)
  each = pos(each)
  if not each then return nil end
  return { each = each, age = age, basis = basis, rec = rec, label = rec.label }
end

-- How old an age is, as a state: "fresh" | "old" | "stale" | "unknown". An auction price whose age is unknown is treated like a
-- stale one (missing) wherever a number is used: every auction price on the page shows its age, and one with none cannot. A date
-- more than PM.AHEAD in the future is "unknown" as well (PM.Future tells it apart); a little ahead (clock drift) is "fresh".
function PM.Future(age) return age ~= nil and age < -PM.AHEAD end
function PM.AgeState(age)
  if age == nil or PM.Future(age) then return "unknown" end
  if age > PM.STALE then return "stale" end
  if age > PM.OLD then return "old" end
  return "fresh"
end

-- The price a plan pays for ONE unit of item `id`:
--   { each = copper | nil, source = "you" | "vendor" | "auction" | "none", age, ageState, old, basis,
--     estimate = copper | nil (the data's own guess or the other side's vendor price: for ranking a route only),
--     staleAuction = copper | nil (an auction price too old to use, or with no usable date), staleAge = its age (nil when it has no
--     usable date), future = true when that date lies ahead of now }
-- your typed price first; then the cheaper of your side's vendor (unlimited stock) and the auction house; else "none".
-- `memo` (optional, a table the caller keeps for one plan): each item is priced once per plan. The answer is shared, never changed.
-- The auction house is asked even when a vendor sells it: the auction can be the cheaper.
function PM.Buy(id, memo)
  if memo and id and memo[id] then return memo[id] end
  local out = PM.BuyNow(id)
  if memo and id then memo[id] = out end
  return out
end
function PM.BuyNow(id)
  local out = { source = "none" }
  if not id then return out end
  local pd, Pr = PD(), P()
  local name = pd and pd.ItemName and pd.ItemName(id) or nil
  local y = Pr and Pr.Yours and Pr.Yours(id, name)
  if pos(y) then out.each, out.source = y, "you" return out end
  local vend, vsrc
  if pd and pd.ItemPrice then vend, vsrc = pd.ItemPrice(id) end
  local vendor = (vsrc == "vendor" and pos(vend) and not (pd.VendorLimited and pd.VendorLimited(id))) and vend or nil
  local auc = PM.Auction(id)
  local state = auc and PM.AgeState(auc.age)
  if auc and (state == "stale" or state == "unknown") then
    out.staleAuction, out.ageUnknown, out.future = auc.each, state == "unknown" or nil, PM.Future(auc.age) or nil
    out.staleAge = state == "stale" and auc.age or nil
    auc = nil
  end
  if auc and (not vendor or auc.each < vendor) then
    out.each, out.source, out.age, out.basis, out.label = auc.each, "auction", auc.age, auc.basis, auc.label
    out.ageState = PM.AgeState(auc.age)
    out.old = out.ageState ~= "fresh"
    return out
  end
  if vendor then out.each, out.source = vendor, "vendor" return out end
  -- no price: what the data guesses (or the other side's vendor) is kept apart, for ranking a route, never as a price
  if pos(vend) then out.estimate = vend end
  return out
end

-- The copper a route search weighs one unit at, and whether that is a real price.
function PM.RankEach(id, memo)
  local b = PM.Buy(id, memo)
  if b.each then return b.each, true, b end
  return b.estimate or PM.NO_PRICE_RANK, false, b
end

-- What a vendor pays for one (the floor): copper or nil while the game has not sent the item (or it has no vendor price)
function PM.Floor(id)
  local info = id and C.ItemInfo and C.ItemInfo(id)
  return info and pos(info.sellPrice) or nil
end

-- What `count` (default 1) of the item sell for at the auction house, after the house's cut:
--   { net, gross, cut, age, ageState, old, floor, value = the higher of net and floor, vendorBetter, barely } or
--   { none = true, floor, why = "no auction price" | "auction price too old" | "auction price has no date" | "auction price dated in the future" }
-- The cut comes off the whole sale and is rounded once, as the price service's P.Profit does (the profession window's Profit line):
-- floor(each x count x (1 - cut) + 0.5). floor = what a vendor pays for all of them.
function PM.Sell(id, count)
  count = (tonumber(count) and count > 0) and count or 1
  local floor1 = PM.Floor(id)
  local floor = floor1 and floor1 * count or nil
  local auc = PM.Auction(id)
  local Pr = P()
  if not auc then return { none = true, floor = floor, why = "no auction price" } end
  local state = PM.AgeState(auc.age)
  if state == "stale" then return { none = true, floor = floor, why = "auction price too old", age = auc.age } end
  if state == "unknown" then return { none = true, floor = floor, why = PM.Future(auc.age) and "auction price dated in the future" or "auction price has no date" } end
  local cut = (Pr and Pr.AHCut and Pr.AHCut(auc.rec)) or 0.05
  local gross = auc.each * count
  local net = math.floor(gross * (1 - cut) + 0.5)
  local out = { net = net, gross = gross, each = auc.each, count = count, cut = cut, age = auc.age, ageState = state, old = state ~= "fresh", floor = floor, basis = auc.basis }
  -- how many are listed (the scan's listings, or Blizzard's quantity): nil when the source does not say
  out.listed = tonumber(auc.rec.listings) or tonumber(auc.rec.scanQty) or tonumber(auc.rec.qty)
  out.value = (floor and floor > net) and floor or net
  out.vendorBetter = floor ~= nil and floor >= net
  out.barely = floor ~= nil and net > floor and net < floor * PM.BARELY
  return out
end

-- The materials of a recipe (r.reagents = { [itemID] = count }), each priced with PM.Buy:
--   { total = copper of the priced ones, known = all priced, missing = { id, ... } (sorted), oldest = age, lines = { {id, n, buy} },
--     empty = true when the recipe lists no materials (a gap in the data: known = false, never a free craft) }
function PM.Cost(reagents, memo)
  local out = { total = 0, known = true, missing = {}, lines = {} }
  local ids = {}
  for id in pairs(reagents or {}) do ids[#ids + 1] = id end
  table.sort(ids)
  if #ids == 0 then out.known, out.empty = false, true return out end
  for _, id in ipairs(ids) do
    local n = reagents[id]
    local b = PM.Buy(id, memo)
    out.lines[#out.lines + 1] = { id = id, n = n, buy = b }
    if b.each then
      out.total = out.total + b.each * n
      if b.source == "auction" and (out.oldest == nil or (b.age or math.huge) > out.oldest) then out.oldest = b.age or math.huge end
    else
      out.known = false
      out.missing[#out.missing + 1] = id
    end
  end
  return out
end

-- A recipe's profit for one craft (r.makes, r.count, r.reagents):
--   { verdict = "profit" | "loss" | "cant", each = profit per craft (copper, may be negative), sell = PM.Sell, cost = PM.Cost,
--     tag = nil | "barely beats vendor" | "vendor it" | "buy, don't make" | "craft for skill only", why = words when "cant" }
-- Never a profit when a price is missing: "cant", with the reason ("material missing a price: Heavy Leather").
-- A recipe whose item has no auction price (or one too old) is "cant" even when a vendor buys it ("no auction
-- price for the gloves"): the why names the vendor price, and floorEach = what selling to a vendor would make (may be negative), so
-- the page can show it without ranking it among the auction profits.
function PM.Profit(r, memo)
  local out = {}
  if not (r and r.makes) then out.verdict, out.why = "cant", "makes nothing to sell" return out end
  local count = (r.count and r.count > 0) and r.count or 1
  local cost = PM.Cost(r.reagents, memo)
  local sell = PM.Sell(r.makes, count)
  out.cost, out.sell, out.count = cost, sell, count
  local pd = PD()
  if cost.empty then out.verdict, out.why = "cant", "recipe has no materials listed" return out end
  if not cost.known then
    local names = {}
    for _, id in ipairs(cost.missing) do names[#names + 1] = pd and pd.ItemName and pd.ItemName(id) or ("item " .. id) end
    out.verdict, out.why = "cant", "material missing a price: " .. table.concat(names, ", ")
    return out
  end
  if sell.none then
    out.verdict = "cant"
    local nm = pd and pd.ItemName and pd.ItemName(r.makes) or "it"
    if sell.why == "auction price too old" then out.why = ("auction price for %s is over 7 days old"):format(nm)
    elseif sell.why == "auction price has no date" then out.why = ("the auction price for %s has no date"):format(nm)
    elseif sell.why == "auction price dated in the future" then out.why = ("the auction price for %s is dated in the future"):format(nm)
    else out.why = ("no auction price for %s yet"):format(nm) end
    if sell.floor then
      out.floorEach = sell.floor - cost.total
      out.why = out.why .. ("; a vendor pays %s"):format(C.FormatMoney(sell.floor))
    end
    return out
  end
  out.each = sell.value - cost.total
  out.verdict = out.each >= 0 and "profit" or "loss"
  local buyIt = PM.Buy(r.makes, memo)
  if out.verdict == "loss" then
    if buyIt.each and buyIt.each * count < cost.total then out.tag = "buy, don't make" else out.tag = "craft for skill only" end
  elseif sell.vendorBetter then out.tag = "vendor it"
  elseif sell.barely then out.tag = "barely beats vendor" end
  return out
end

-- The use level of what a recipe makes: the level the crafted item needs to be used (the item's required level, not its item
-- level). Read from the game's own item record (GetItemInfo's minimum level):
--   number >= 1 : needs that level;  0 : any level (trade goods, most consumables);  nil : not known yet (the game has not sent
--   the item: asked for, filled in when it arrives) or the recipe makes no item (an enchant).
function PM.UseLevel(r)
  local id = r and r.makes
  if not id then return nil, "no item" end
  local info = C.ItemInfo and C.ItemInfo(id)
  if not info then
    if Panoply.Icons and Panoply.Icons.Ask then
      local ok, err = pcall(Panoply.Icons.Ask, Panoply.Icons, id)
      if not ok then note("Asking the game for an item", err) end
    end
    return nil, "not known yet"
  end
  local lv = tonumber(info.minLevel)
  if not lv or lv < 1 then return 0 end
  return lv
end

-- Does a recipe fit a use-level range? lo / hi may be nil (open). A recipe whose item has no level (0), or that makes no item (an
-- enchant), fits only when the range starts at 1 or lower; one whose level is not known yet fits no range (the caller says how many
-- are waiting).
function PM.FitsLevel(r, lo, hi)
  if lo == nil and hi == nil then return true end
  local lv, why = PM.UseLevel(r)
  if lv == nil and why == "no item" then lv = 0 end
  if lv == nil then return false, "unknown" end
  if lv == 0 then return (lo or 0) <= 1 and true or false end
  if lo and lv < lo then return false end
  if hi and lv > hi then return false end
  return true
end

-- The use level in words, for a recipe's hover and its opened card. `me` = the character's level. Only the level is checked (not the
-- class or anything else the item needs), so the words say only that the level is high enough. lv as PM.UseLevel gives it: a number, 0 (no use level) or nil (not known yet; `why` = "no item" for an enchant).
function PM.UseWords(lv, me, why)
  if lv == nil then
    if why == "no item" then return "No use level: it makes no item" end
    return "Use level: not known yet (the game has not sent this item; it fills in when it arrives)"
  end
  if lv == 0 then return "No use level: any level can use it" end
  if me and me >= lv then return ("Use level %d: your level %d is high enough"):format(lv, me) end
  if me then return ("Use level %d: you can use it at level %d (you are %d)"):format(lv, lv, me) end
  return ("Use level %d"):format(lv)
end

-- Words for an age: "2 h old", "26 h old", "3 days old", "7 days 5 h old", "age unknown", "dated in the future". From two days on the
-- hours past the whole days are said too, so an age just over 7 days never reads as "7 days old" beside "over 7 days".
function PM.AgeWords(age)
  if age == nil then return "age unknown" end
  if PM.Future(age) then return "dated in the future" end
  if age < 3600 then return ("%d min old"):format(math.max(1, math.floor(age / 60))) end
  if age < 2 * 86400 then return ("%d h old"):format(math.floor(age / 3600)) end
  local d = math.floor(age / 86400)
  local rest = age - d * 86400
  if rest >= 3600 then return ("%d days %d h old"):format(d, math.floor(rest / 3600)) end
  if rest >= 60 then return ("%d days %d min old"):format(d, math.floor(rest / 60)) end
  if rest > 0 then return ("just over %d days old"):format(d) end
  return ("%d days old"):format(d)
end
