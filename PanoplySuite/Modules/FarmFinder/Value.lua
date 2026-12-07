-- Farm Finder: the one price rule. What one looted item is worth, the same rule and the same
-- constants as Panoply Hub's (PanoplyHub/app/include/hub/farm_value.hpp, hub::farm_unit_value). A test on each side feeds the same
-- fixture numbers and expects the same answers (tests/farmoverhaul_tests.lua "farmvalue:", PanoplyHub/app/tests/test_hub_farm.cpp).
--   auction value  min(current price, 7-day median) minus the auction house's cut (5%, 15% at a neutral house), rounded down;
--                  never above what a vendor SELLS the item for (where our data says a vendor does: buying it there is cheaper)
--   too old        a price older than MAX_PRICE_AGE is not used at all; older than OLD_PRICE it is used and flagged "old"
--   vendor value   what a vendor PAYS for one (the game's own sell price, C_Item.GetItemInfo)
--   the channel    greys, bound items and items with no usable auction price are worth their vendor value; any other item the
--                  larger of its auction value and its vendor value (held to the vendor floor). One channel per item, never both.
-- Prices are LISTED prices, never sales: the words say so.
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local V = {}
FF.Value = V

V.OLD_PRICE = 3 * 86400        -- seconds: older than this, the price is flagged old (Hub kFarmOldPrice)
V.MAX_PRICE_AGE = 30 * 86400   -- seconds: older than this, the price is not used (Hub kFarmMaxPriceAge; Blizzard's 30-day keep limit)
V.MEDIAN_DAYS = 7              -- the median is of the last 7 daily lows ...
V.MEDIAN_MIN = 3               -- ... when at least 3 are known (Hub median_of_last7)
V.CUT, V.CUT_NEUTRAL = 0.05, 0.15

-- The rule itself, pure (no game calls): q = { current, median7, age, cut, vendorSell, vendorBuy, quality, bound }
-- -> { each, channel = "auction" | "vendor" | "none", auction (after the cut, or nil), vendor, old, stale, median, ceiling }
function V.Rule(q)
  q = q or {}
  local vendor = math.max(0, math.floor(tonumber(q.vendorSell) or 0))
  local out = { vendor = vendor, each = 0, channel = "none" }
  local cur = tonumber(q.current)
  local age = tonumber(q.age) or 0
  if cur and cur > 0 and age > V.MAX_PRICE_AGE then out.stale = true cur = nil end
  if cur and cur > 0 then
    local p = math.floor(cur)
    local med = tonumber(q.median7)
    if med and med > 0 then
      out.median = true
      p = math.min(p, math.floor(med))
    end
    local cut = tonumber(q.cut) or V.CUT
    p = p - math.floor(p * cut + 1e-9)
    local buy = tonumber(q.vendorBuy)
    if buy and buy > 0 and p > buy then p, out.ceiling = math.floor(buy), true end
    out.auction = math.max(0, p)
    out.old = age > V.OLD_PRICE
  end
  local vendorOnly = (tonumber(q.quality) == 0) or q.bound == true
  if not vendorOnly and out.auction and out.auction > vendor then
    out.each, out.channel = out.auction, "auction"
  elseif vendor > 0 then
    out.each, out.channel = vendor, "vendor"
  end
  return out
end

-- the median of the last MEDIAN_DAYS daily lows of the player's own scan (Prices' history), or nil with fewer than MEDIAN_MIN
function V.Median7(item)
  local P = Panoply.Prices
  if not (P and P.DB and P.Key and P.Decode) then return nil end
  local r = P.DB().realms[P.Key()]
  local e = r and r.items and P.Decode(r.items[item])
  if not (e and e.hist) then return nil end
  local days = {}
  for _, h in ipairs(e.hist) do if tonumber(h[1]) and tonumber(h[2]) then days[#days + 1] = h end end
  table.sort(days, function(a, b) return a[1] < b[1] end)
  local last = {}
  for i = math.max(1, #days - V.MEDIAN_DAYS + 1), #days do if days[i][2] > 0 then last[#last + 1] = days[i][2] end end
  if #last < V.MEDIAN_MIN then return nil end
  table.sort(last)
  return last[math.floor((#last - 1) / 2) + 1]
end

-- what the game knows of one item for the rule: { current, median7, age, cut, vendorSell, vendorBuy, quality, bound, label }
function V.Quote(item)
  local q = { cut = V.CUT }
  local P = Panoply.Prices
  if P and P.AHCut then q.cut = P.AHCut() end
  local ii = C.ItemInfo(item)
  if ii then
    q.vendorSell = tonumber(ii.sellPrice)
    q.quality = tonumber(ii.quality)
    q.bound = ii.bindType == 1 or ii.bindType == 4
  end
  local PD = Panoply.ProfData
  local buy, src = nil, nil
  if PD and PD.ItemPrice then buy, src = PD.ItemPrice(item) end
  if src == "vendor" then q.vendorBuy = tonumber(buy) end
  if P then
    local yours = P.Yours and P.Yours(item)
    if yours then
      q.current, q.age, q.label = yours, 0, "your price"
    elseif P.Lookup then
      local ok, best = pcall(P.Lookup, item)
      -- (no age given: the age stays unknown, never "0 min old"; the rule still treats it as fresh, as before)
      if ok and best and tonumber(best.price) then q.current, q.age, q.label = best.price, tonumber(best.age), best.label end
    end
    q.median7 = V.Median7(item)
  end
  return q
end

-- one item, valued by the rule -> the rule's answer (see V.Rule), with the quote's label
function V.Each(item)
  local q = V.Quote(item)
  local r = V.Rule(q)
  r.label = q.label
  return r
end

-- a haul: items = { [id] = qty }, coin (copper), skip = { [id] = true } (taken out by the player)
-- -> { vendor (copper: the vendor-channel items), auction (copper: the auction-channel items, after the cut), coin, total,
--      floor (everything at what a vendor pays, plus the coin), old = true when an auction value is older than OLD_PRICE,
--      list = { { item, qty, each, channel, value, old } } most valuable first }
function V.Haul(items, coin, skip)
  local out = { vendor = 0, auction = 0, coin = math.max(0, math.floor(tonumber(coin) or 0)), floor = 0, list = {} }
  for item, qty in pairs(items or {}) do
    qty = tonumber(qty) or 0
    if qty > 0 and not (skip and skip[item]) then
      local r = V.Each(item)
      local value = r.each * qty
      if r.channel == "auction" then out.auction = out.auction + value
        if r.old then out.old = true end
      elseif r.channel == "vendor" then out.vendor = out.vendor + value end
      out.floor = out.floor + r.vendor * qty
      out.list[#out.list + 1] = { item = item, qty = qty, each = r.each, channel = r.channel, value = value, old = r.old }
    end
  end
  table.sort(out.list, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.item < b.item end)
  out.total = out.vendor + out.auction + out.coin
  out.floor = out.floor + out.coin
  return out
end
