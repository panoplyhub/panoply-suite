-- Auctions: the verdict rule of the Sell tab.
-- Pure functions: no frames, no game calls, no requests. The sell list, the item card and "Post all worthwhile" all ask
-- Verdict.Compute with the same numbers, so a row and its card can never disagree.
--   price   copper each the item would be posted at (nil = unknown: "Scan first")
--   stack   items in one auction
--   vendor  copper each a vendor pays (0 when the item cannot be vendored)
--   cost    copper each of what posting gives up: the cost to make (crafted) or the vendor price (anything else)
--   cut     the auction house's share of a sale (0.05, or 0.15 at the neutral houses)
--   worth   the profit per post that is worth posting (setting "Worth posting from", default 5 silver)
-- The player's saved rule for the item (Sell.lua S.Rule), all optional:
--   vendorIfWorse  "vendor it if the AH price after deposit and cut is below the vendor price"
--   deposit        copper the game quotes for this one post (nil = the game could not say: the rule then decides nothing)
--   belowFloor     the price it would be posted at is under the player's floor (floor, suggest = that price, lowest = the
--                  lowest listed: copper each, for the sentence)
-- First line that is true wins: Scan first / Vendor it / Vendor it (your rule) / Keep it (under your floor) / Post it / Keep it.
local ADDON, Panoply = ...
local C = Panoply.Compat
local Auc = Panoply.Auctions
local T = Auc.Trade
local V = {}
Auc.Verdict = V

V.POST, V.KEEP, V.VENDOR, V.SCAN = "post", "keep", "vendor", "scan"
V.NAME = { post = "Post it", keep = "Keep it", vendor = "Vendor it", scan = "Scan first" }
V.DEFAULT_WORTH = 500   -- 5 silver
-- Skin colour of each verdict. "loss" is the one colour token this feature adds (UI/Skin.lua).
V.COLOR = { post = "done", keep = "highlight", vendor = "loss", scan = "inkSoft" }

-- The profit per post that makes "Post it", in copper (the setting is a money text such as "5s").
function V.Worth()
  local c = T.ParseMoney(Panoply.db and Panoply.db.auctionWorth or "5s")
  return (c and c > 0) and c or V.DEFAULT_WORTH
end

local function round(x) return math.floor(x + 0.5) end

-- "+10s 79c each" x 20 was 2g 15s 80c next to a stack of +2g 15s 87c: one method. The
-- stack is the post (the house cut is worked out on the whole sale, as the game takes it) and an each figure is the stack figure
-- divided by the quantity ONLY when that is a whole number of copper, so each x quantity = the stack, always. When it is not
-- whole, there is no each figure (nil) and no screen shows one.
local function exactEach(total, n)
  if total == nil or not n or n < 1 then return nil end
  if total % n ~= 0 then return nil end
  return total / n
end
V.ExactEach = exactEach

-- The numbers of one post and its verdict. Returns { verdict, price, stack, sale, cutAmount, net, costEach, cost, profit,
-- vendorStack, overVendor, profitEach, each }; with no price only { verdict = "scan" }.
--   net         "You get": the sale after the house cut (the cut is on the whole sale)
--   overVendor  "more than a vendor": net minus what a vendor pays for the stack (nil when no vendor buys it)
--   profit      net minus the cost (the cost to make, else the vendor price): the sort key and the verdict's figure. For an item
--               a vendor buys and nobody makes, it IS overVendor, so no screen calls it "profit".
--   each        { ask, cut, net, overVendor, cost, profit }: each one exact (x stack = the stack figure) or nil
--   profitEach  each.profit (exact or nil)
function V.Compute(inp)
  local price, stack = inp.price, math.max(1, math.floor(tonumber(inp.stack) or 1))
  if not price or price <= 0 then return { verdict = V.SCAN, stack = stack } end
  local cutRate = inp.cut or 0.05
  local vendor = inp.vendor or 0
  local costEach = inp.cost or vendor
  local r = { price = price, stack = stack, cutRate = cutRate, costEach = costEach, vendor = vendor }
  r.sale = price * stack
  r.net = round(r.sale * (1 - cutRate))
  r.cutAmount = r.sale - r.net
  r.cost = round(costEach * stack)
  r.profit = r.net - r.cost
  r.vendorStack = vendor * stack
  if vendor > 0 then r.overVendor = r.net - r.vendorStack end
  r.each = { ask = exactEach(r.sale, stack), cut = exactEach(r.cutAmount, stack), net = exactEach(r.net, stack),
    overVendor = exactEach(r.overVendor, stack), cost = exactEach(r.cost, stack), profit = exactEach(r.profit, stack) }
  r.profitEach = r.each.profit
  r.worth = inp.worth or V.DEFAULT_WORTH
  if vendor > 0 and r.net <= r.vendorStack then r.verdict = V.VENDOR
  elseif inp.vendorIfWorse and vendor > 0 and inp.deposit and r.net - inp.deposit < r.vendorStack then
    r.verdict, r.ruleVendor, r.deposit = V.VENDOR, true, inp.deposit
  elseif inp.belowFloor then
    r.verdict, r.belowFloor, r.floor, r.suggest, r.lowest = V.KEEP, true, inp.floor, inp.suggest, inp.lowest
  elseif r.profit >= r.worth then r.verdict = V.POST
  else r.verdict = V.KEEP end
  return r
end

-- Sort key of the sell list: Post it first, then Keep it, Vendor it and Scan first (a Keep it item held at its
-- floor no longer heads a list headed "best profit first" with a profit it will not make); in each, profit per post, best first;
-- items with no price last, then by name.
V.RANK = { post = 1, keep = 2, vendor = 3, scan = 4 }
function V.Before(a, b)
  local ar, br = V.RANK[a.v.verdict] or 5, V.RANK[b.v.verdict] or 5
  if ar ~= br then return ar < br end
  local ap, bp = a.v.profit, b.v.profit
  if (ap == nil) ~= (bp == nil) then return ap ~= nil end
  if ap ~= bp and ap ~= nil then return ap > bp end
  return (a.name or "") < (b.name or "")
end

-- The sell list sorts by profit per post only (the verdict is a hint and no longer sorts): best profit
-- first, items with no price last, then by name.
function V.ByProfit(a, b)
  local ap, bp = a.v.profit, b.v.profit
  if (ap == nil) ~= (bp == nil) then return ap ~= nil end
  if ap ~= bp and ap ~= nil then return ap > bp end
  return (a.name or "") < (b.name or "")
end

-- The one line beside the verdict word on the card. It names the rule behind the hint and no figure the card already
-- shows (the table has the price, the cut, the cost and the profit); the one figure is the "worth posting" minimum, shown nowhere
-- else on the card.
function V.Hint(r, crafted)
  local m = T.MoneyText
  if r.verdict == V.SCAN then return "No price yet: type one, or click a listing." end
  if r.ruleVendor then return "Your rule: after deposit and cut a vendor pays more." end
  if r.belowFloor then return "The market is under your floor: suggested at the floor." end
  if r.verdict == V.VENDOR then return "A vendor pays at least what the cut leaves you." end
  local worth = m(r.worth or V.DEFAULT_WORTH)
  if r.verdict == V.POST then return ("Earns at least your %s worth-posting minimum."):format(worth) end
  if r.profit < 0 then return crafted and "Loses money against the materials." or "Loses money against a vendor." end
  if r.profit == 0 then return "Earns nothing at this price." end
  return ("Earns under your %s worth-posting minimum."):format(worth)
end

-- "+8g 74s 68c" / "-2s 10c": the sign is always shown, so colour is never the only cue.
function V.Signed(c)
  c = round(c or 0)
  if c < 0 then return "-" .. T.MoneyText(-c) end
  return "+" .. T.MoneyText(c)
end

-- How long ago, in plain words ("12 minutes ago"); short = the Vendor tab's form ("12 min ago", "2 h ago").
function V.Ago(sec, short)
  if not sec then return "never" end
  sec = math.max(0, sec)
  if sec < 60 then return "just now" end
  if sec < 3600 then
    local m = math.floor(sec / 60)
    return short and ("%d min ago"):format(m) or ("%d minute%s ago"):format(m, m == 1 and "" or "s")
  end
  if sec < 86400 then
    local h = math.floor(sec / 3600)
    return short and ("%d h ago"):format(h) or ("%d hour%s ago"):format(h, h == 1 and "" or "s")
  end
  local d = math.floor(sec / 86400)
  return d == 1 and "1 day ago" or ("%d days ago"):format(d)
end

-- The one or two sentences under the verdict word. `crafted`: the cost is the materials (else the vendor price).
-- The sentence says WHY in words and
-- names no figure the card already shows. The table under it has the price, the cut, the cost and the profit; the header has the
-- lowest price and the vendor price; the price box has the floor; the item's row has the "worth posting" minimum. The one figure
-- left is the undercut price under a floor, which nothing else on the card shows. `worth` is no longer read (callers still pass it).
function V.Sentence(r, crafted, worth)
  local m = T.MoneyText
  if r.verdict == V.SCAN then
    return "No price on file for this item. Scan the auction house, or open its card for its live listings."
  end
  if r.ruleVendor then
    return "Your rule: after the deposit and the cut, the house leaves you less than a vendor pays."
  end
  if r.belowFloor then
    -- The figure is the price the item would be posted at (the undercut), never called "Market"
    local s, low = r.suggest or 0, r.lowest
    if low and low > s then
      return ("Undercutting the lowest gives %s, under your floor. Keep it, or post at the floor."):format(m(s))
    elseif low and low == s then
      return "The lowest price is already under your floor. Keep it, or post at the floor."
    end
    return ("You would post at %s, under your floor. Keep it, or post at the floor."):format(m(s))
  end
  if r.verdict == V.VENDOR then
    return "A vendor pays at least what the house leaves you after its cut. One click still posts it."
  end
  if r.verdict == V.POST then
    if crafted then
      return "After the house cut, posting earns more than the materials cost, by at least the minimum worth posting."
    elseif r.cost == 0 then
      return "No vendor buys it. After the house cut, posting earns at least the minimum worth posting."
    end
    return "After the house cut, posting earns more than a vendor pays, by at least the minimum worth posting."
  end
  if r.profit < 0 then
    return "At this price posting loses money. Keep it until the price rises."
  elseif r.profit == 0 then
    return "At this price posting earns nothing. Keep it until the price rises."
  end
  return "Posting earns less than the minimum worth posting. Keep it for a better price."
end
