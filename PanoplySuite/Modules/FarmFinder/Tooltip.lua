-- Farm Finder: the tooltip line on a material. On a trade good (the game's item class 7) the player has farmed (see T.Line):
--   Farmed by you                                about 24 an hour (3 sessions)
-- From the player's own kept farm sessions of the item only (no time from a guess). Nothing on any other item.
-- Settings: one switch, showFarmTip (on by default), "Farm rate in tooltips", in Auctions > Prices beside the other tooltip lines, so it
-- sits where the price lines' switches are; a profile holds it like them. Its own hook (C.HookItemTooltip), as Prices and the
-- disenchant and craft value helpers have theirs. Answers are kept CACHE seconds, so a tooltip that redraws asks once.
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local T = {}
FF.Tooltip = T

T.CACHE = 10
T.GREY = "|cff8f99a6"
local LABEL = { 0.85, 0.80, 0.62 }
local cache = {}

local function isMaterial(id)
  local ii = C.ItemInfo(id)
  return ii and ii.classID == 7
end

-- the line for an item (left, right) or nil. No time from a guess. The line shows only what the
-- player measured: "Farmed by you: about 24 an hour (3 sessions)", from the kept farm sessions of the item (History.lua H.Rate);
-- an item never farmed gets no line.
function T.Line(id)
  if not (FF.TipOn() and id and isMaterial(id)) then return nil end
  local t = C.GetTime() or 0
  local c = cache[id]
  if c and t - c.at < T.CACHE then return c.left, c.right end
  local H = FF.History
  local rate = H and H.Rate and H.Rate(nil, id)
  local left, right
  if rate and rate.gotPerHour and rate.gotPerHour > 0 then
    left = "Farmed by you"
    right = ("about %d an hour %s(%d %s)|r"):format(math.floor(rate.gotPerHour + 0.5), T.GREY, rate.sessions, rate.sessions == 1 and "session" or "sessions")
  end
  cache[id] = { at = t, left = left, right = right }
  return left, right
end

function T.Reset() cache = {} end

function T:AddLines(tt, id)
  if not (tt and tt.AddLine) then return 0 end
  local left, right = T.Line(id)
  if not left then return 0 end
  if tt.AddDoubleLine then tt:AddDoubleLine(left, right, LABEL[1], LABEL[2], LABEL[3], 1, 1, 1) else tt:AddLine(left .. "  " .. right) end
  if tt.Show then tt:Show() end
  return 1
end

function T:Hook()
  if self.hooked ~= nil then return end
  self.hooked = C.HookItemTooltip(function(tt, id) T:AddLines(tt, id) end) or false
end
Panoply:On("PLAYER_LOGIN", function() T:Hook() end)
Panoply:Listen("FARM_SESSION_CHANGED", T.Reset)

-- The switch: a row in the settings every gear can show (UI/Settings.lua SUI.items), listed in Auctions > Prices, as the craft value
-- helper adds its own row.
T.ROW = { "showFarmTip", "Farm rate in tooltips", "On a material you have farmed: how many an hour you got, from your own farm sessions." }
local SUI, Cat = Panoply.SettingsUI, Panoply.Catalog
if SUI and SUI.items then
  local have = false
  for _, it in ipairs(SUI.items) do if it[1] == T.ROW[1] then have = true end end
  if not have then SUI.items[#SUI.items + 1] = T.ROW end
end
if Cat and Cat.auctions and Cat.auctions.sections then
  for _, s in ipairs(Cat.auctions.sections) do
    if s.key == "prices" and type(s.rows) == "table" then
      local have, at = false, #s.rows + 1
      for i, r in ipairs(s.rows) do
        local key = type(r) == "table" and (r.key or r[1]) or r
        if key == T.ROW[1] then have = true end
        if key == "tooltipAuction" then at = i + 1 end
      end
      if not have then table.insert(s.rows, at, { T.ROW[1], T.ROW[2], help = "Your own farm rate of a material, in its tooltip." }) end
    end
  end
  Cat.reg = nil
end
if Panoply.Profiles and Panoply.Profiles.AddKeys then Panoply.Profiles:AddKeys({ "showFarmTip" }) end
