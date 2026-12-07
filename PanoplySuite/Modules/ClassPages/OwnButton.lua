-- Panoply's own buttons on the screen: the buff button (Modules/ClassPages/BuffButton.lua) and the Hunter's Feed button
-- (Modules/HunterPet/Feed.lua). Each is a button of the game's own secure template (SecureActionButtonTemplate): one click, or one press
-- of the key the player binds to it in the game's Key Bindings, is ONE cast by the game's own secure code. Panoply Suite only sets WHICH
-- spell, on whom or with which item, and only out of a fight.
--
-- The rules every piece here keeps (the game's rules for add-ons):
--   * a button is made, shown, hidden, moved or changed only out of a fight (C.InCombat() is checked in the same function); a change
--     asked for in a fight waits for the fight's end (PLAYER_REGEN_ENABLED), or is refused with a plain line;
--   * it is shown or hidden only on the player's click on the page (and put back as the player left it at login);
--   * it lives on its own spot on the screen (parent UIParent), never inside the Panoply window: a secure button inside a window would
--     lock that window in a fight (it could not be closed);
--   * the left button (or the bound key) casts; the right button drags it to another spot, out of a fight only. No modifier key.
--   * a drag never ends in a protected call during a fight: the game sends PLAYER_REGEN_DISABLED just before it locks secure frames, so a
--     drag still in progress then is ended and its spot saved right there; if the lock is already on when the drag ends, nothing is
--     called and the drag is ended and saved as soon as the fight is over.
-- Both buttons are made at login (out of a fight; after a reload in a fight, when it ends), hidden, under the names Bindings.xml binds:
-- a key the player bound works from then on, whether the button is on the screen or not.
-- Saved for the character: PanoplySuiteCharDB.classOwnButtons[<button name>] = { shown = true, point, rel, x, y }.
local ADDON, Panoply = ...
local C = Panoply.Compat
local CP = Panoply.ClassPages

local O = { SIZE = 40, buttons = {} }
CP.OwnButton = O
O.SHIELD = "Interface\\AddOns\\PanoplySuite\\Media\\Shield"
O.MSG = {
  combat = "You are in a fight. The game does not let add-ons show, hide or move a button until the fight ends.",
  shown = "The button is on your screen. Right-drag it to move it; set a key for it in the game's Key Bindings, under Panoply Suite.",
  hidden = "The button is off your screen. Show it again here.",
}

-- The names the game's Key Bindings window shows for the two buttons (Bindings.xml declares the bindings under PANOPLYCLASS)
O.BUFF, O.FEED = "PanoplySuiteBuffButton", "PanoplySuitePetFeedButton"
_G.BINDING_HEADER_PANOPLYCLASS = "Panoply Suite: class buttons"
_G["BINDING_NAME_CLICK " .. O.BUFF .. ":LeftButton"] = "Buff button (one buff per press)"
_G["BINDING_NAME_CLICK " .. O.FEED .. ":LeftButton"] = "Feed your pet (one food per press)"

local function saved(name, create)
  local c = Panoply.cdb
  if not c then return nil end
  if type(c.classOwnButtons) ~= "table" then if not create then return nil end c.classOwnButtons = {} end
  local t = c.classOwnButtons[name]
  if type(t) ~= "table" then if not create then return nil end t = {} c.classOwnButtons[name] = t end
  return t
end

-- is the button meant to be on the screen (the player's last choice)?
function O.Wanted(name) local t = saved(name) return t ~= nil and t.shown == true end

-- Dresses a secure button made by the buff or Feed file: picture, rim, count, right-drag to move, the saved spot. Out of a fight only (it is
-- made there). opts: { tip = function(b) return title, body end }
function O.Dress(b, opts)
  opts = opts or {}
  b:SetSize(O.SIZE, O.SIZE)
  b:SetFrameStrata("MEDIUM")
  if b.SetMovable then b:SetMovable(true) end
  if b.SetClampedToScreen then b:SetClampedToScreen(true) end
  if b.RegisterForDrag then b:RegisterForDrag("RightButton") end
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2); icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
  if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  b.icon = icon
  local rim = b:CreateTexture(nil, "OVERLAY")
  rim:SetAllPoints(b)
  if Panoply.Skin and Panoply.Skin.Round then Panoply.Skin.Round(rim, 6, "Interface\\AddOns\\PanoplySuite\\Media\\V3\\PanelSLine") end
  local trim = Panoply.Kit and Panoply.Kit.Color and Panoply.Kit.Color("gold.title") or { 0.9, 0.8, 0.55 }
  rim:SetVertexColor(trim[1], trim[2], trim[3], 1)
  b.rim = rim
  local count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
  b.count = count
  b:SetScript("OnDragStart", function(self)
    if C.InCombat() then return end
    self:StartMoving()
    self.panoplyMoving = true
  end)
  b:SetScript("OnDragStop", function(self)
    -- ended already at the fight's start (O.EndMoves), or never started: nothing to do
    if not self.panoplyMoving then return end
    -- the lock is on: no protected call now; the drag is ended and saved when the fight is over
    if C.InCombat() then return end
    O.EndMove(self)
  end)
  b:SetScript("OnEnter", function(self)
    local GT = _G.GameTooltip
    if not (GT and opts.tip) then return end
    local title, body = opts.tip(self)
    GT:SetOwner(self, "ANCHOR_LEFT")
    GT:SetText(title or "", 1, 0.82, 0.3)
    if body and body ~= "" then GT:AddLine(body, 0.85, 0.85, 0.85, true) end
    GT:AddLine("Right-drag to move it.", 0.36, 0.74, 0.82)
    GT:Show()
  end)
  b:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
  local t = saved(b:GetName() or "")
  b:ClearAllPoints()
  if t and t.point then b:SetPoint(t.point, _G.UIParent, t.rel or t.point, t.x or 0, t.y or 0)
  else b:SetPoint("CENTER", _G.UIParent, "CENTER", opts.x or 0, opts.y or -160) end
  O.buttons[b:GetName() or ""] = b
  return b
end

-- ends a drag and saves the spot (point, the screen's point it is placed against, offsets). Out of a fight only.
function O.EndMove(b)
  if not (b and b.panoplyMoving) or C.InCombat() then return false end
  b:StopMovingOrSizing()
  b.panoplyMoving = nil
  local point, _, rel, x, y = b:GetPoint(1)
  local t = saved(b:GetName() or "", true)
  if t then
    t.point, t.rel = point or "CENTER", rel or point or "CENTER"
    t.x, t.y = math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5)
  end
  O.ends = (O.ends or 0) + 1
  return true
end
-- every drag still in progress, ended and saved (at the fight's start, before the lock; or when the fight is over)
function O.EndMoves()
  for _, b in pairs(O.buttons) do if b.panoplyMoving then O.EndMove(b) end end
end
Panoply:On("PLAYER_REGEN_DISABLED", O.EndMoves)
Panoply:On("PLAYER_REGEN_ENABLED", O.EndMoves)

-- the player's click on the page: on the screen (true) or off it (false). Out of a fight only. Returns ok and the plain line.
function O.SetShown(b, name, on)
  if C.InCombat() then return false, O.MSG.combat end
  local t = saved(name, true)
  if t then t.shown = on == true or nil end
  if not b then return true, on and O.MSG.shown or O.MSG.hidden end
  if on then b:Show() else b:Hide() end
  return true, on and O.MSG.shown or O.MSG.hidden
end

-- the picture: a game icon (file id or path); desaturated when the button cannot act (frozen in a fight, or nothing to do)
function O.Paint(b, tex, dim)
  if not (b and b.icon) then return end
  b.icon:SetTexture(tex or 134400)
  if b.icon.SetDesaturated then b.icon:SetDesaturated(dim and true or false) end
  b.panoplyTexture, b.panoplyDim = tex, dim and true or nil
end
