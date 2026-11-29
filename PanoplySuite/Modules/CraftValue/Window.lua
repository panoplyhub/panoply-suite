-- Craft value helper, the profession window's words (0.9.9.7). The numbers are Modules/CraftValue/Core.lua's.
-- The detail card (Modules/ProfWindow/ProfWindow.lua sets this text under the materials):
--   Materials: 1s 94c (scan; vendor: Coarse Thread)
--   Auction: 9s 50c after 5% cut. Profit 7s 56c. Best sale.
--   Vendor: 80c. Loss 1s 14c.
-- (When both sales lose money the better one is "Smaller loss." instead.)
-- An enchant, which makes no item:
--   Materials: 2s 40c (scan)
--   Your cost to cast it: set your price from this.
-- A material without a price (one line says both what is missing and that no profit is shown, to keep the card short):
--   Materials: at least 1s 90c (scan)
--   No price: Silk Thread, so no profit is shown.
--   Auction: 9s 50c after 5% cut.
--   Vendor: 80c.
-- The recipe list gets one short column: "+7s 56c" (the best sale's profit, in the suite's green), "-1s 14c" (a loss, in
-- the loss colour), "2s 40c" in grey with no sign (the materials' cost: an enchant, or a recipe whose best sale cannot be
-- named) or "price?" (a material has no price). Colour is never the only cue: the sign and the words say the same. The
-- column is kept short so long enchant names keep as much of their name as they can.
-- Skin v3: plain text, no glow. The switch is showCraftValue (Tooltip.lua); off, both functions here give nothing.
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local CV = Panoply.CraftValue

CV.TEXT = {
  mats = "Materials: %s (%s)",
  matsPartial = "Materials: at least %s (%s)",
  makes = " Makes %d.",
  noPrice = "No price: %s.", noPriceNoProfit = "No price: %s, so no profit is shown.",
  enchant = "Your cost to cast it: set your price from this.",
  noItem = "This recipe makes nothing to sell: the materials are your cost.",
  auction = "Auction: %s after %d%% cut.",
  auctionUnknown = "Auction: no price yet.",
  auctionBound = "Auction: cannot be listed, it binds when picked up.",
  vendor = "Vendor: %s.",
  vendorNone = "Vendor: no vendor price.",
  vendorUnknown = "Vendor: price not loaded yet.",
  profit = "Profit %s.", loss = "Loss %s.",
  best = "Best sale.", smallerLoss = "Smaller loss.",
  withheld = {
    auction = "No best sale named: the auction price is missing.",
    vendor = "No best sale named: the vendor price is not loaded yet.",
  },
  listMats = "%s", listMissing = "price?",
}

local function code(name) return Skin.Code(Skin.colors[name]) end
local function tint(name, s) return code(name) .. s .. "|r" end

-- Is this row an enchant (a spell put on an item), not a recipe that makes something?
function CV.IsEnchant(row)
  return row and (row.craft or row.noRepeat or (type(row.name) == "string" and row.name:find("^Enchant ") ~= nil)) and true or false
end

local function result(profit)
  if profit >= 0 then return tint("done", CV.TEXT.profit:format(C.FormatMoney(profit))) end
  return tint("loss", CV.TEXT.loss:format(C.FormatMoney(-profit)))
end

-- The detail card's text for a recipe row: "" with the switch off, for a row without materials, and when no price is known.
function CV.DetailText(row)
  if not CV.Enabled() then return "" end
  local ev = CV.Evaluate(row)
  if not (ev and ev.useful) then return "" end
  local T = CV.TEXT
  local out = {}
  local head = (ev.complete and T.mats or T.matsPartial):format(C.FormatMoney(ev.cost), CV.Sources(ev))
  if ev.numMade > 1 then head = head .. T.makes:format(ev.numMade) end
  out[#out + 1] = head
  if not ev.complete then
    out[#out + 1] = tint("warn", (ev.withheld == "mats" and T.noPriceNoProfit or T.noPrice):format(CV.Names(ev.missing)))
  end
  if ev.service then
    if ev.complete then out[#out + 1] = tint("inkSoft", CV.IsEnchant(row) and T.enchant or T.noItem) end
    return table.concat(out, "\n")
  end
  local a, v = ev.auction, ev.vendor
  local function bestWord(o) return tint("done", (o.profit and o.profit < 0) and T.smallerLoss or T.best) end
  if a.state == "ok" then
    local l = T.auction:format(C.FormatMoney(a.value), CV.CutPercent(ev))
    if a.profit then l = l .. " " .. result(a.profit) end
    if ev.best == "auction" then l = l .. " " .. bestWord(a) end
    out[#out + 1] = l
  elseif a.state == "bound" then out[#out + 1] = tint("inkSoft", T.auctionBound)
  else out[#out + 1] = tint("warn", T.auctionUnknown) end
  if v.state == "ok" then
    local l = T.vendor:format(C.FormatMoney(v.value))
    if v.profit then l = l .. " " .. result(v.profit) end
    if ev.best == "vendor" then l = l .. " " .. bestWord(v) end
    out[#out + 1] = l
  elseif v.state == "none" then out[#out + 1] = tint("inkSoft", T.vendorNone)
  else out[#out + 1] = tint("warn", T.vendorUnknown) end
  if ev.withheld and T.withheld[ev.withheld] then out[#out + 1] = tint("warn", T.withheld[ev.withheld]) end
  return table.concat(out, "\n")
end

-- A short amount for the list column: "3g 20s", "7s 56c", "45c" (copper is left off from 1 gold up; a zero part is left out).
function CV.ShortMoney(c)
  c = math.floor(math.abs(c or 0) + 0.5)
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return s > 0 and ("%dg %ds"):format(g, s) or ("%dg"):format(g) end
  if s > 0 then return k > 0 and ("%ds %dc"):format(s, k) or ("%ds"):format(s) end
  return ("%dc"):format(k)
end

-- The list column's words for a row and the name of their skin colour; nil when there is nothing to say.
function CV.ListText(row)
  if not CV.Enabled() then return nil end
  local ev = CV.Evaluate(row)
  if not (ev and ev.useful) then return nil end
  if not ev.complete then return CV.TEXT.listMissing, "warn", ev end
  local o = ev.best and ev[ev.best]
  if o and o.profit then
    if o.profit >= 0 then return "+" .. CV.ShortMoney(o.profit), "done", ev end
    return "-" .. CV.ShortMoney(o.profit), "loss", ev
  end
  return CV.TEXT.listMats:format(CV.ShortMoney(ev.cost)), "inkSoft", ev
end

-- The recipe list's column (called by the profession window's Refresh, once its own notes are placed): writes each shown
-- row's words `taken` px in from the row's right edge (the width of "Can make N" and the notes beside it), so the column
-- lines up. Returns the width the recipe names must leave free for it (0 with nothing to show).
CV.LIST_GAP = 8
function CV:ListColumn(list, taken)
  taken = taken or 0
  local gap = taken > 0 and CV.LIST_GAP or 0
  local w = 0
  for _, r in ipairs(list or {}) do
    local text, colour
    if r.row and r:IsShown() then text, colour = CV.ListText(r.row) end
    local fs = r.craftValue
    if text then
      if not fs then
        fs = Skin.Text(r, 10, Skin.colors.inkSoft)
        if fs.SetJustifyH then fs:SetJustifyH("RIGHT") end
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        r.craftValue = fs
      end
      local c = Skin.colors[colour] or Skin.colors.inkSoft
      fs:SetText(text); fs:SetTextColor(c[1], c[2], c[3], 1)
      fs:ClearAllPoints(); fs:SetPoint("RIGHT", r, "RIGHT", -(6 + taken + gap), 0)
      fs:Show()
      w = math.max(w, Skin.TextWidth(fs))
    elseif fs then
      fs:SetText(""); fs:Hide()
    end
  end
  return w > 0 and math.ceil(w + gap) or 0
end
