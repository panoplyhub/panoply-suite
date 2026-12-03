-- Craft value helper: what a recipe's materials cost
-- against what the made item sells for, at auction and to a vendor, and the profit or loss of each. For an enchant, which
-- makes no item, only the cost of its materials, so the enchant can be priced.
-- This file works the numbers out; Window.lua writes them into the profession window and Tooltip.lua into the item tooltip.
--
-- It only reads, and it holds no price formula of its own. Everything is asked of the one price service and of the
-- profession data, the same calls the disenchant helper and the profession plans make:
--   a price you typed, and the market price   Panoply.Prices: P.Unit (your price first, then scan / Blizzard / companion file)
--   a vendor-sold material                    Panoply.ProfData: PD.ItemPrice ("vendor" = a vendor of your side sells it)
--   the auction house cut and the sale        P.Profit with a cost of 0 (P.AHCut inside: 5%, 15% at a neutral house)
--   what a vendor pays for the item           C.ItemInfo(id).sellPrice
-- No deposit is taken off, as in Modules/Disenchant/Core.lua: the game gives the deposit back when an auction sells.
--
-- A material's price, in this order: the price you typed, the vendor's price when a vendor of your side sells it without a
-- stock limit, the market price. The other side's vendor price is never used (you cannot buy there), and a material with
-- no price stays without one: nothing is guessed and nothing counts as 0.
-- "Use auction prices" off (profAuctionCost, the profession window's old setting): only the prices you typed, as before.
--
-- The best sale is the higher of the two. None is named when a number that could change it is missing:
--   * a material without a price: the total is an "at least" total, no profit or loss is worked out, no best is named
--   * the item has no auction price: the vendor sale is still compared with the cost, and no best is named
--   * the item's vendor price is not loaded yet: the same, the other way round
-- An item that binds when picked up has no auction sale; an item no vendor buys has no vendor sale. Neither is a gap.
local ADDON, Panoply = ...
local C = Panoply.Compat
local CV = {}
Panoply.CraftValue = CV

Panoply.defaults.account.showCraftValue = true

function CV.Enabled() return Panoply.db ~= nil and Panoply.db.showCraftValue ~= false end
-- the profession window's old setting: off = only the prices you typed with /panoply price
function CV.UseMarket() return not (Panoply.db and Panoply.db.profAuctionCost == false) end

-------------------------------------------------------------------------------
-- Prices (the adapter: every number comes from Panoply.Prices or Panoply.ProfData)
-------------------------------------------------------------------------------
-- What a vendor of the player's own side charges for one, or nil. Never the other side's price ("guess"), and never a
-- vendor with limited stock (it cannot be counted on for a craft).
function CV.VendorBuy(id)
  local PD = Panoply.ProfData
  if not (id and PD and PD.ItemPrice) then return nil end
  local p, src = PD.ItemPrice(id)
  p = tonumber(p)
  if not (p and p > 0 and src == "vendor") then return nil end
  if PD.VendorLimited and PD.VendorLimited(id) then return nil end
  return p
end

-- One material: copper each, "you" | "vendor" | "auction", and the source's name for the line. nil without a price.
function CV.ReagentPrice(id, link, name, market)
  local P = Panoply.Prices
  if not (P and P.Unit) then return nil end
  local c = tonumber((P.Unit(id, link, name, false)))
  if c and c > 0 then return c, "you", "your prices" end
  if market == false then return nil end
  local v = CV.VendorBuy(id)
  if v then return v, "vendor", "vendor" end
  local a, _, label = P.Unit(id, link, name)
  a = tonumber(a)
  if a and a > 0 then return a, "auction", label or "auction" end
  return nil
end

-------------------------------------------------------------------------------
-- The recipe data (Panoply.ProfData, read only): which recipes make an item, and how many one craft makes
-------------------------------------------------------------------------------
-- byItem[itemID] = { { prof, recipe, row } }, byName[recipe name] = the same entry. row is shaped like the profession
-- window's rows: { name, itemID, numMade, reagents = { { itemID, need } } }.
function CV.Index()
  if CV.index then return CV.index end
  local idx = { byItem = {}, byName = {} }
  local PD = Panoply.ProfData
  for _, prof in ipairs(PD and PD.ORDER or {}) do
    local def = PD[prof]
    for _, list in ipairs(type(def) == "table" and { def.recipes or {}, def.smelting or {} } or {}) do
      for _, r in ipairs(list) do
        if type(r) == "table" and r.makes and type(r.reagents) == "table" then
          local rg = {}
          for id, need in pairs(r.reagents) do rg[#rg + 1] = { itemID = id, need = need } end
          table.sort(rg, function(a, b) return a.itemID < b.itemID end)
          if #rg > 0 then
            local e = { prof = prof, recipe = r,
              row = { name = r.name, itemID = r.makes, numMade = (tonumber(r.count) and r.count > 0) and r.count or 1, reagents = rg } }
            idx.byItem[r.makes] = idx.byItem[r.makes] or {}
            table.insert(idx.byItem[r.makes], e)
            if r.name and not idx.byName[r.name] then idx.byName[r.name] = e end
          end
        end
      end
    end
  end
  CV.index = idx
  return idx
end
function CV.ResetIndex() CV.index = nil end

-- The item a profession window row makes, or nil (an enchant). Classic's enchanting window (the Craft window) names no item for
-- its rods, oils and wands either: those are found by the recipe's name. WoW Forever lists Enchanting in the one profession
-- window, with the made item for rods and wands and none for an enchant. An "Enchant ..." recipe the recipe data says makes
-- nothing stays an enchant whatever item the game names (UNVERIFIED in the live client: what it names for an enchant).
function CV.MadeItem(row)
  if type(row) ~= "table" then return nil end
  if type(row.name) == "string" and row.name:find("^Enchant ") and not CV.Index().byName[row.name] then return nil end
  if row.itemID then return row.itemID end
  local id = C.ItemIDFromLink(row.itemLink) or (type(row.link) == "string" and tonumber(row.link:match("item:(%d+)"))) or nil
  if id then return id end
  local e = row.name and CV.Index().byName[row.name]
  return e and e.row.itemID or nil
end

-- How many one craft makes: the row's own number, else the recipe data's for that item, else 1.
function CV.NumMade(row, item)
  local n = tonumber(row and row.numMade)
  if n and n > 0 then return n end
  local list = item and CV.Index().byItem[item]
  if list then
    for _, e in ipairs(list) do if e.row.name == row.name then return e.row.numMade end end
    return list[1].row.numMade
  end
  return 1
end

local function round(v) return math.floor(v + 0.5) end

-------------------------------------------------------------------------------
-- Everything the window and the tooltip show for one recipe row, or nil for a row without materials.
--   opts.market   false = only typed prices (default: the profAuctionCost setting)
--   opts.each     true = per made item (the tooltip); default per craft (the window)
-- The result:
--   reagents   { { id, name, need, price, source, label, total } }   price nil = no price
--   missing    names of the materials without a price;  vendorMats  names of those priced at a vendor
--   labels     the sources' names, in the order met ("scan", "your prices", ...; never "vendor", see vendorMats)
--   cost       the total in copper (of the priced materials; per item with opts.each), complete = every material priced
--   useful     false when there is nothing worth showing: a material is missing and no price came from you or the market
--   numMade, itemID, service (true = no item is made: an enchant)
--   auction    { state = "ok" | "unknown" | "bound", value (after the cut), gross, profit }
--   vendor     { state = "ok" | "none" | "unknown", value, profit }
--   cut        the auction house cut (0.05 or 0.15)
--   best       "auction" | "vendor" | nil;  withheld  "mats" | "auction" | "vendor" | nil (why no best is named)
-------------------------------------------------------------------------------
function CV.Evaluate(row, opts)
  opts = opts or {}
  local P = Panoply.Prices
  if not P or type(row) ~= "table" or type(row.reagents) ~= "table" or #row.reagents == 0 then return nil end
  local market = opts.market
  if market == nil then market = CV.UseMarket() end
  local PD = Panoply.ProfData
  local res = { reagents = {}, missing = {}, vendorMats = {}, labels = {}, market = market }
  local total, own, seen = 0, 0, {}
  for _, rg in ipairs(row.reagents) do
    local id = rg.itemID or (rg.name and PD and PD.ItemID and PD.ItemID(rg.name)) or nil
    local ii = id and C.ItemInfo(id)
    local name = rg.name or (ii and ii.name) or (id and PD and PD.Item and PD.Item(id) and PD.ItemName(id)) or (id and ("item " .. id)) or "a material"
    local need = math.max(1, tonumber(rg.need) or 1)
    local price, source, label = CV.ReagentPrice(id, rg.link, rg.name, market)
    local o = { id = id, name = name, need = need, price = price, source = source, label = label }
    if price then
      o.total = price * need
      total = total + o.total
      if source == "vendor" then res.vendorMats[#res.vendorMats + 1] = { id = id, name = name }
      else
        own = own + 1
        if not seen[label] then seen[label] = true res.labels[#res.labels + 1] = label end
      end
    else
      res.missing[#res.missing + 1] = { id = id, name = name }
    end
    res.reagents[#res.reagents + 1] = o
  end
  res.complete = #res.missing == 0
  res.known = #res.reagents - #res.missing
  res.useful = res.known > 0 and (res.complete or own > 0)
  local item = CV.MadeItem(row)
  res.itemID, res.service = item, item == nil
  res.numMade = CV.NumMade(row, item)
  local n = opts.each and 1 or res.numMade
  res.count = n
  res.costExact = opts.each and total / res.numMade or total
  res.cost = round(res.costExact)
  res.cut = (P.AHCut and P.AHCut()) or 0.05
  if res.service then return res end

  local link = row.itemLink or (not row.craft and row.link) or nil
  if type(link) ~= "string" then link = nil end
  local ii = C.ItemInfo(link or item) or (link and C.ItemInfo(item)) or nil
  if ii and ii.bindType == 1 then
    res.auction = { state = "bound" }
  else
    local net, gross, cut
    if market ~= false or P.Yours(item, ii and ii.name) then net, gross, cut = P.Profit(item, link, n, 0) end
    if cut then res.cut = cut end   -- the cut of the house the price came from
    res.auction = net and { state = "ok", value = net, gross = gross } or { state = "unknown" }
  end
  local sell = ii and tonumber(ii.sellPrice)
  if not ii then res.vendor = { state = "unknown" }
  elseif sell and sell > 0 then res.vendor = { state = "ok", value = sell * n }
  else res.vendor = { state = "none" } end

  local a, v = res.auction, res.vendor
  if res.complete then
    if a.state == "ok" then a.profit = a.value - res.cost end
    if v.state == "ok" then v.profit = v.value - res.cost end
  end
  if not res.complete then
    if a.state == "ok" or v.state == "ok" then res.withheld = "mats" end
  elseif a.state == "unknown" then res.withheld = "auction"
  elseif v.state == "unknown" then res.withheld = "vendor"
  elseif a.state == "ok" and (v.state ~= "ok" or a.value >= v.value) then res.best = "auction"   -- a tie: the auction is named
  elseif v.state == "ok" then res.best = "vendor" end
  return res
end

-------------------------------------------------------------------------------
-- An item, for the tooltip: the recipe that makes it. With several, the cheapest whose materials all have a price; with
-- none complete, the one with the fewest materials missing. Returns the result (per item), the entry, or nil when no
-- known recipe makes the item. On WoW Forever a recipe that game's own table does not list is left out.
-------------------------------------------------------------------------------
function CV.ForItem(id)
  local list = id and CV.Index().byItem[id]
  if not list then return nil end
  local forever = C.IsForever()
  local best, bestE
  for _, e in ipairs(list) do
    if not (forever and e.recipe.foreverMissing) then
      local ev = CV.Evaluate(e.row, { each = true })
      if ev then
        local better
        if not best then better = true
        elseif ev.complete ~= best.complete then better = ev.complete
        elseif ev.complete then better = ev.costExact < best.costExact
        elseif #ev.missing ~= #best.missing then better = #ev.missing < #best.missing
        else better = ev.costExact < best.costExact end
        if better then best, bestE = ev, e end
      end
    end
  end
  return best, bestE
end

-- Names for a line: icon + quality-coloured link, at most three and then "and 2 more".
function CV.Names(list)
  local n = #list
  local function one(v)
    if type(v) == "table" then return C.ItemListText({ { id = v.id, name = v.name } }) end
    return v
  end
  if n <= 3 then
    local parts = {}
    for i = 1, n do parts[i] = one(list[i]) end
    return table.concat(parts, ", ")
  end
  local parts = {}
  for i = 1, 3 do parts[i] = one(list[i]) end
  return table.concat(parts, ", ") .. (" and %d more"):format(n - 3)
end
-- The sources of a materials total, for the brackets: "scan", "scan, your prices", "scan; vendor: Coarse Thread".
function CV.Sources(ev)
  local s = table.concat(ev.labels, ", ")
  if #ev.vendorMats > 0 then s = (s ~= "" and (s .. "; ") or "") .. "vendor: " .. CV.Names(ev.vendorMats) end
  return s
end
function CV.CutPercent(ev) return math.floor((ev.cut or 0.05) * 100 + 0.5) end
