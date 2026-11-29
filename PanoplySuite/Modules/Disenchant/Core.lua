-- Disenchant helper (0.9.9.7; a tester asked, Nov 2026): what an item breaks down into, and which is worth more:
-- keeping the materials, selling the materials, selling the item at auction, or selling it to a vendor.
-- This file works the numbers out; Modules/Disenchant/Tooltip.lua writes them into the item tooltip.
--
-- It only reads. Prices come from Panoply.Prices (Modules/Auctions/Prices.lua: P.Market, P.AHCut), the vendor price
-- and the item's quality, level and kind from C.ItemInfo. Nothing is saved, cast, moved or sold here.
--
-- The four values, in copper:
--   use       every result's chance x its expected count x that material's market price, added up. The expected count is
--             (min + max) / 2 (Data.lua). No auction house cut: this is what the materials would cost you to buy.
--   sellMats  the same, less the auction house cut (P.AHCut: 5%, 15% at a neutral house).
--   auction   the item's own market price, less the cut. Left out for an item that binds when picked up.
--   vendor    what a vendor pays.
-- No deposit is taken off: the game gives the deposit back when an auction sells, so it only costs you when the item
-- does not sell, which no price can tell us.
--
-- The best one is the highest value. When a price is missing:
--   * a material without a price counts as 0, so the two disenchant values are "at least" values. Keeping the materials
--     is still called best when even that low value is not beaten by anything else; otherwise no best is named.
--   * an item without an auction price: the rest is compared, and the auction line says the price is unknown.
local ADDON, Panoply = ...
local C = Panoply.Compat
local D = Panoply.DisenchantData
local DE = {}
Panoply.Disenchant = DE

Panoply.defaults.account.tooltipDisenchant = true

DE.MIN_QUALITY, DE.MAX_QUALITY = 2, 4     -- green, blue, purple
DE.CLASS_WEAPON, DE.CLASS_ARMOR = 2, 4
-- armor-class items that use the weapon rows (Data.lua: every green shield and off-hand item of the database does)
DE.WEAPON_SLOTS = { INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }
-- armor-class slots with nothing to disenchant in the database (shirts and tabards)
DE.NO_SLOTS = { INVTYPE_BODY = true, INVTYPE_TABARD = true }
DE.ORDER = { "use", "sellMats", "auction", "vendor" }

-- The rows for the running game, and whether they are Classic's rows shown on WoW Forever (no Forever rows are known).
function DE.Rows()
  if C.IsForever() and D.FOREVER then return D.FOREVER, false end
  return D.CLASSIC, C.IsForever()
end

-- "weapon" | "armor" | nil for an item record of C.ItemInfo
function DE.Kind(ii)
  if type(ii) ~= "table" then return nil end
  local class, slot = ii.classID, ii.equipLoc
  if class == DE.CLASS_WEAPON then return "weapon" end
  if class == DE.CLASS_ARMOR then
    if type(slot) ~= "string" or slot == "" or DE.NO_SLOTS[slot] then return nil end
    return DE.WEAPON_SLOTS[slot] and "weapon" or "armor"
  end
  return nil
end

-- The results for a quality, an item level and a table ("armor" | "weapon"): the row's list
-- { { id, name, chance, min, max } }, and the row. nil when nothing can be disenchanted from it.
function DE.Outcomes(quality, ilvl, kind)
  quality, ilvl = tonumber(quality), tonumber(ilvl)
  if not quality or not ilvl or quality < DE.MIN_QUALITY or quality > DE.MAX_QUALITY then return nil end
  if kind ~= "armor" and kind ~= "weapon" then return nil end
  for _, r in ipairs((DE.Rows())) do
    if r.quality == quality and r.kind == kind and ilvl >= r.minIlvl and ilvl <= r.maxIlvl then return r.mats, r end
  end
  return nil
end

-- The same for an item record of C.ItemInfo.
function DE.ForInfo(ii)
  local kind = DE.Kind(ii)
  if not kind then return nil end
  return DE.Outcomes(ii.quality, ii.ilvl, kind)
end

-- A material's market price, copper each, or nil. The one place this module asks for a price.
function DE.Price(id, link)
  local P = Panoply.Prices
  if not (P and P.Market) then return nil end
  local c = P.Market(id, link)
  c = tonumber(c)
  return (c and c > 0) and c or nil
end

local function round(v) return math.floor(v + 0.5) end

-- Everything the tooltip shows for an item (an id, and its link when there is one), or nil for an item that cannot be
-- disenchanted. `ii` is the item's record when the caller already has it.
--   outcomes   { { id, name, chance, min, max, price (or nil), value (or nil) } }
--   missing    names of the materials without a price
--   options    use / sellMats / auction / vendor = { value (copper, or nil when unknown), atLeast (a material had no price) }
--   noAuction  the item binds when picked up: no auction line
--   best       "use" | "sellMats" | "auction" | "vendor" | nil
--   withheld   true when no best is named because a missing material price could change it
--   classicRows  true on WoW Forever (the chances are Classic's)
function DE.Evaluate(id, link, ii)
  ii = ii or C.ItemInfo(link or id) or (link and C.ItemInfo(id)) or nil
  local mats = DE.ForInfo(ii)
  if not mats then return nil end
  local P = Panoply.Prices
  local cut = (P and P.AHCut and P.AHCut()) or 0.05
  local res = { outcomes = {}, missing = {}, options = {}, cut = cut }
  local _, classicRows = DE.Rows()
  res.classicRows = classicRows and true or false
  local ev, priced = 0, 0
  for _, m in ipairs(mats) do
    local info = C.ItemInfo(m.id)
    local o = { id = m.id, name = (info and info.name) or m.name, chance = m.chance, min = m.min, max = m.max }
    o.price = DE.Price(m.id)
    if o.price then
      o.value = m.chance / 100 * (m.min + m.max) / 2 * o.price
      ev = ev + o.value
      priced = priced + 1
    else
      res.missing[#res.missing + 1] = o.name
    end
    res.outcomes[#res.outcomes + 1] = o
  end
  local complete = #res.missing == 0
  res.matsComplete = complete
  if priced > 0 then
    res.options.use = { value = round(ev), atLeast = not complete or nil }
    res.options.sellMats = { value = round(ev * (1 - cut)), atLeast = not complete or nil }
  else
    res.options.use, res.options.sellMats = {}, {}
  end
  res.noAuction = ii.bindType == 1
  if not res.noAuction then
    local price = DE.Price(id, link)
    res.options.auction = { value = price and round(price * (1 - cut)) or nil }
  end
  local sell = tonumber(ii.sellPrice)
  res.options.vendor = { value = (sell and sell > 0) and sell or nil }

  -- the best: the highest value; the earlier option wins a tie
  local function top(keys)
    local best, bv
    for _, k in ipairs(keys) do
      local o = res.options[k]
      if o and o.value and (not bv or o.value > bv) then best, bv = k, o.value end
    end
    return best, bv
  end
  if complete then
    res.best = top(DE.ORDER)
  else
    local _, other = top({ "auction", "vendor" })
    local low = res.options.use.value
    if low and (not other or low >= other) then res.best = "use"
    elseif other then res.withheld = true end
  end
  return res
end

-- Is this item one of the materials disenchanting gives? (They are never disenchantable themselves.)
function DE.IsMat(id) return D.NAMES[id] ~= nil end
