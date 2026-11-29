-- Craft value helper, the item tooltip lines (0.9.9.7). On an item a known recipe makes, per item:
--   If crafted (Tailoring)
--   Materials (scan)                              1s 94c
--   Best: Sell at auction, after 5% cut   profit 7s 56c
--   Sell to a vendor                        loss 1s 14c
-- With several recipes for the item, the cheapest whose materials all have a price (Core.lua, CV.ForItem). A material without
-- a price: "at least", the names, and no profit or best. Nothing on an item no known recipe makes.
-- The numbers are Modules/CraftValue/Core.lua's. The item tooltip is the game's own, so the lines show wherever the game shows
-- an item: bags, bank, the auction house, vendors, loot, chat links. Its own hook (C.HookItemTooltip), as Prices and the
-- disenchant helper have theirs. Skin v3: plain text lines, the best one in the suite's green, nothing else.
-- Settings: one switch, showCraftValue (on by default), "Craft cost and sale value", under Professions > Profession window.
-- Off: no lines here and none in the profession window. profAuctionCost keeps its old meaning (off = only your typed prices).
local ADDON, Panoply = ...
local C = Panoply.Compat
local CV = Panoply.CraftValue

local GREY, GREEN, WARN = "|cff8f99a6", "|cff74c98f", "|cffe8a04a"   -- the price lines' grey; Skin.colors.done; the price lines' orange
local LABEL = { 0.85, 0.80, 0.62 }                                    -- the price lines' label colour (Prices.lua)
local HEAD = { 0.914, 0.812, 0.576 }                                  -- Skin.colors.heading

CV.TIP = {
  heading = "If crafted (%s)",
  mats = "Materials (%s)", matsEach = "Materials per item (%s)",
  atLeast = "at least %s",
  auction = "Sell at auction, after %d%% cut", vendor = "Sell to a vendor",
  best = "Best: ",
  profit = "profit %s", loss = "loss %s",
  unknown = "price unknown", noVendor = "no vendor price", notLoaded = "price not loaded yet",
  noPrice = "No price: %s.",
  withheld = {
    mats = "No profit or best sale shown: a material has no price.",
    auction = "No best sale named: the auction price is missing.",
    vendor = "No best sale named: the vendor price is not loaded yet.",
  },
}

local function money(c)
  local P = Panoply.Prices
  return (P and P.Money) and P.Money(c) or C.FormatMoney(c)
end
local function double(tt, left, right)
  if tt.AddDoubleLine then tt:AddDoubleLine(left, right, LABEL[1], LABEL[2], LABEL[3], 1, 1, 1) else tt:AddLine(left .. "  " .. right) end
end

-- One sale's right-hand words: the profit or loss when it is known, else the sale's own value.
local function sale(o)
  local T = CV.TIP
  if o.profit then
    if o.profit >= 0 then return GREEN .. T.profit:format(money(o.profit)) .. "|r" end
    return WARN .. T.loss:format(money(-o.profit)) .. "|r"
  end
  return money(o.value)
end

-- The lines for an item, as { { left, right } | { text, note = true | head = true } }; nil when there is nothing to say
-- (the switch off, no known recipe makes the item, or no price is known for its materials).
function CV.TipLines(id)
  if not CV.Enabled() or not id then return nil end
  local ev, e = CV.ForItem(id)
  if not (ev and ev.useful and not ev.service) then return nil end
  local T = CV.TIP
  local out = { { T.heading:format(e.prof), head = true } }
  local m = money(ev.cost)
  out[#out + 1] = { (ev.numMade > 1 and T.matsEach or T.mats):format(CV.Sources(ev)), ev.complete and m or T.atLeast:format(m) }
  if not ev.complete then out[#out + 1] = { WARN .. T.noPrice:format(CV.Names(ev.missing)) .. "|r", note = true } end
  local a, v = ev.auction, ev.vendor
  local function label(key, text) return ev.best == key and (GREEN .. T.best .. text .. "|r") or text end
  if a.state == "ok" then out[#out + 1] = { label("auction", T.auction:format(CV.CutPercent(ev))), sale(a), best = ev.best == "auction" or nil }
  elseif a.state == "unknown" then out[#out + 1] = { T.auction:format(CV.CutPercent(ev)), GREY .. T.unknown .. "|r" } end
  if v.state == "ok" then out[#out + 1] = { label("vendor", T.vendor), sale(v), best = ev.best == "vendor" or nil }
  elseif v.state == "none" then out[#out + 1] = { T.vendor, GREY .. T.noVendor .. "|r" }
  else out[#out + 1] = { T.vendor, GREY .. T.notLoaded .. "|r" } end
  if ev.withheld then out[#out + 1] = { T.withheld[ev.withheld], note = true } end
  return out, ev, e
end

-- Writes the lines into a tooltip. Returns how many were added (0 with the switch off, or on any other item).
function CV:AddLines(tt, id)
  if not (tt and tt.AddLine) then return 0 end
  local lines = CV.TipLines(id)
  if not lines then return 0 end
  for _, l in ipairs(lines) do
    if l.head then tt:AddLine(l[1], HEAD[1], HEAD[2], HEAD[3])
    elseif l.note then tt:AddLine(GREY .. l[1] .. "|r", 1, 1, 1, true)
    else double(tt, l[1], l[2]) end
  end
  if tt.Show then tt:Show() end   -- the game resizes a tooltip when it is shown
  return #lines
end

function CV:Hook()
  if self.hooked ~= nil then return end
  self.hooked = C.HookItemTooltip(function(tt, id) CV:AddLines(tt, id) end) or false
end
Panoply:On("PLAYER_LOGIN", function() CV:Hook() end)

-------------------------------------------------------------------------------
-- Settings: one row in Professions > Profession window, and a profile holds the switch.
-------------------------------------------------------------------------------
-- The row goes into the settings every gear can show (UI/Settings.lua SUI.items: key, label, tip), as the disenchant helper's
-- does, so the catalogue's registry, the search and Reset know it; the catalogue only says where it lives.
CV.ROW = { "showCraftValue", "Craft cost and sale value",
  "In the profession window and item tooltips: what the materials cost, what the item sells for at auction and to a vendor, and the profit or loss. For an enchant, what its materials cost." }
-- the one plain line the gear and the left list show (the tip above is longer than the catalogue's help line allows)
CV.HELP = "What a recipe's materials cost and what the item sells for, as a profit or a loss."
local SUI, Cat = Panoply.SettingsUI, Panoply.Catalog
if SUI and SUI.items then
  local have = false
  for _, it in ipairs(SUI.items) do if it[1] == CV.ROW[1] then have = true end end
  if not have then SUI.items[#SUI.items + 1] = CV.ROW end
end
if Cat and Cat.professions and Cat.professions.sections then
  for _, s in ipairs(Cat.professions.sections) do
    if s.key == "window" and type(s.rows) == "table" then
      local have, at = false, #s.rows + 1
      for i, r in ipairs(s.rows) do
        local key = type(r) == "table" and (r.key or r[1]) or r
        if key == CV.ROW[1] then have = true end
        if key == "profWindowLocked" then at = i + 1 end
      end
      if not have then table.insert(s.rows, at, { CV.ROW[1], CV.ROW[2], help = CV.HELP }) end
    end
  end
  Cat.reg = nil
end
if Panoply.Profiles and Panoply.Profiles.AddKeys then Panoply.Profiles:AddKeys({ "showCraftValue" }) end
