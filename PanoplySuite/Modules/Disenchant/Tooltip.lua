-- Disenchant helper, the tooltip lines (0.9.9.7). On green, blue and purple armor and weapons only:
--   If disenchanted
--   Strange Dust x1-2                      80%
--   Lesser Magic Essence x1-2              20%
--   Best: Keep the materials            3s 20c
--   Sell the materials, after 5% cut     3s 4c
--   Sell this item at auction, after 5% cut   2s 85c
--   Sell to a vendor                    1s 20c
-- The numbers are Modules/Disenchant/Core.lua's. The item tooltip is the game's own, so the lines show wherever the
-- game shows an item: bags, bank, the auction house, vendors, loot, chat links. Its own hook (C.HookItemTooltip), as
-- Prices and Upgrade Hints have theirs. Skin v3: plain text lines, the best one in the suite's green, nothing else.
-- Settings: one switch, "Disenchant value in tooltips" (tooltipDisenchant, on by default), under Auctions > Prices.
local ADDON, Panoply = ...
local C = Panoply.Compat
local DE = Panoply.Disenchant

local GREY, GREEN = "|cff8f99a6", "|cff74c98f"            -- the price lines' grey; Skin.colors.done
local LABEL = { 0.85, 0.80, 0.62 }                         -- the price lines' label colour (Prices.lua)
local HEAD = { 0.914, 0.812, 0.576 }                       -- Skin.colors.heading

DE.HEADING = "If disenchanted"
DE.LABELS = { use = "Keep the materials", sellMats = "Sell the materials", auction = "Sell this item at auction", vendor = "Sell to a vendor" }
DE.BEST = "Best: "
DE.NO_PRICE = "no price"
DE.UNKNOWN = "price unknown"
DE.NO_VENDOR = "no vendor price"
DE.WITHHELD = "No best pick: a material has no price."
DE.FOREVER_NOTE = "Classic chances, not confirmed for WoW Forever."

local function money(c)
  local P = Panoply.Prices
  return (P and P.Money) and P.Money(c) or C.FormatMoney(c)
end
local function pct(v) return (v == math.floor(v)) and ("%d%%"):format(v) or ("%.1f%%"):format(v) end
local function count(o) return o.min == o.max and ("x%d"):format(o.min) or ("x%d-%d"):format(o.min, o.max) end
local function double(tt, left, right)
  if tt.AddDoubleLine then tt:AddDoubleLine(left, right, LABEL[1], LABEL[2], LABEL[3], 1, 1, 1) else tt:AddLine(left .. "  " .. right) end
end

-- The lines for an item, as { { left, right } | { text, note = true | head = true } }; nil when there is nothing to say.
function DE.Lines(id, link, ii)
  local r = DE.Evaluate(id, link, ii)
  if not r then return nil end
  local out = { { DE.HEADING, head = true } }
  for _, o in ipairs(r.outcomes) do
    out[#out + 1] = { o.name .. " " .. GREY .. count(o) .. (o.price and "" or (", " .. DE.NO_PRICE)) .. "|r", pct(o.chance) }
  end
  local cutNote = GREY .. (", after %d%% cut"):format(math.floor(r.cut * 100 + 0.5)) .. "|r"
  for _, k in ipairs(DE.ORDER) do
    local o = r.options[k]
    if o then
      local label = DE.LABELS[k]
      if r.best == k then label = GREEN .. DE.BEST .. label .. "|r" end
      if k == "sellMats" or k == "auction" then label = label .. cutNote end
      local right
      if o.value then right = money(o.value) .. (o.atLeast and "+" or "")
      elseif k == "auction" then right = GREY .. DE.UNKNOWN .. "|r"
      elseif k == "vendor" then right = GREY .. DE.NO_VENDOR .. "|r"
      else right = GREY .. DE.NO_PRICE .. "|r" end
      out[#out + 1] = { label, right, best = r.best == k or nil, key = k }
    end
  end
  if r.withheld then out[#out + 1] = { DE.WITHHELD, note = true } end
  if r.classicRows then out[#out + 1] = { DE.FOREVER_NOTE, note = true } end
  return out, r
end

-- Writes the lines into a tooltip. Returns how many were added (0 with the setting off, or on any other item).
function DE:AddLines(tt, id, link, ii)
  if not (Panoply.db and Panoply.db.tooltipDisenchant ~= false) then return 0 end
  if not (tt and tt.AddLine) then return 0 end
  local lines = DE.Lines(id, link, ii)
  if not lines then return 0 end
  for _, l in ipairs(lines) do
    if l.head then tt:AddLine(l[1], HEAD[1], HEAD[2], HEAD[3])
    elseif l.note then tt:AddLine(GREY .. l[1] .. "|r", 1, 1, 1, true)
    else double(tt, l[1], l[2]) end
  end
  if tt.Show then tt:Show() end   -- the game resizes a tooltip when it is shown
  return #lines
end

function DE:Hook()
  if self.hooked ~= nil then return end
  self.hooked = C.HookItemTooltip(function(tt, id)
    local link
    if tt.GetItem then local _, l = C.pc(tt.GetItem, tt) link = C.Readable and C.Readable(l) or l end
    DE:AddLines(tt, id, type(link) == "string" and link or nil)
  end) or false
end
Panoply:On("PLAYER_LOGIN", function() DE:Hook() end)

-------------------------------------------------------------------------------
-- Settings: one row beside the other tooltip prices (Auctions > Prices), and a profile holds the switch.
-------------------------------------------------------------------------------
-- The row goes into the settings every gear can show (UI/Settings.lua SUI.items: key, label, tip), as UI/Misc.lua's rows do,
-- so the catalogue's registry, the search and Reset know it; the catalogue only says where it lives.
DE.ROW = { "tooltipDisenchant", "Disenchant value in tooltips",
  "On green or better armor and weapons: what it disenchants into, and whether to keep, auction or vendor it." }
local SUI, Cat = Panoply.SettingsUI, Panoply.Catalog
if SUI and SUI.items then
  local have = false
  for _, it in ipairs(SUI.items) do if it[1] == DE.ROW[1] then have = true end end
  if not have then SUI.items[#SUI.items + 1] = DE.ROW end
end
if Cat and Cat.auctions and Cat.auctions.sections then
  for _, s in ipairs(Cat.auctions.sections) do
    if s.key == "prices" and type(s.rows) == "table" then
      local have, at = false, #s.rows + 1
      for i, r in ipairs(s.rows) do
        local key = type(r) == "table" and (r.key or r[1]) or r
        if key == DE.ROW[1] then have = true end
        if key == "tooltipAuction" then at = i + 1 end
      end
      if not have then table.insert(s.rows, at, { DE.ROW[1], DE.ROW[2] }) end
    end
  end
  Cat.reg = nil
end
if Panoply.Profiles and Panoply.Profiles.AddKeys then Panoply.Profiles:AddKeys({ "tooltipDisenchant" }) end
