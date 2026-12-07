-- The Class page's Play tab. It takes the place of the Overview (the tab key stays "overview", so every door that opened the Overview
-- opens Play). Under the Now list (Page.lua), top to bottom:
--   * the buff button (Modules/ClassPages/BuffButton.lua): who is missing what, the next click, show it on the screen or take it off,
--     frozen in a fight. Its card is drawn once for what it holds (the buffs, the columns, the fight); a buff change only rewrites its
--     words and pictures in place, so no frame is made for it;
--   * one closing line: nothing on the page casts by itself.
-- Nothing here casts, targets or changes the game by itself: the buff card's switch calls the buff button's engine on the player's
-- click, and the engine refuses in a fight. Nothing here makes, changes or reads a macro.
local ADDON, Panoply = ...
local CP = Panoply.ClassPages
local Menu, Skin, Kit, C = Panoply.Menu, Panoply.Skin, Panoply.Kit, Panoply.Compat
local SP, TH = Skin.SP, Skin.TextHeight
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

-- CELL_MAX: the widest a column of the buff table gets, so a wide page keeps the table together under its names
local Play = { BUFF_ICON = 18, CELL_MAX = 120 }
CP.Play = Play
local function U() return CP.UI end
local function B() return Panoply.ClassBuffs end

Play.MSG = {
  never = "Nothing on this page casts by itself: the buff button and the Feed button cast only when you press them, once per press.",
  readingOther = "You're reading %s. The buff button shows on your own class's page.",
}

local function refresh() if Menu.current == "class" then Menu:RefreshCurrent() end end

-------------------------------------------------------------------------------
-- Small drawn pieces
-------------------------------------------------------------------------------
-- a card: a surface at (x, y), w wide; fill(card, innerW) draws on it from c.y and returns nothing; returns the card and its height
local PAD = 12
local function card(parent, x, y, w, accent, fill)
  local f = Kit.Surface(parent, 1)
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  f:SetWidth(w)
  if accent then f:SetAccent(accent) end
  f.y = -PAD
  fill(f, w - 2 * PAD)
  local h = ceil(-f.y + PAD - SP.s)
  f:SetHeight(h)
  return f, h
end
-- wrapped words on a card at its current y
local function words(f, text, size, token, name, x, w)
  local h, fs = U().Text(f, x or PAD, f.y, w, size or 12, token or "text.muted", text, true, name)
  f.y = f.y - h - SP.xs
  return fs, h
end
-- a row of buttons on a card (wraps when they do not fit)
local function buttons(f, list, w)
  if #list == 0 then return end
  for _, b in ipairs(list) do Skin.FitButton(b, 80, max(80, w)) end
  local bh = Skin.FlowButtons(f, list, PAD, f.y - SP.xs, w, SP.s, 80)
  f.y = f.y - bh - SP.s - SP.xs
end
local function button(f, label, onClick, tip, body, primary, enabled)
  local b = Skin.Button(f, label, 100, 24, onClick, tip or label, body)
  if primary then b:SetPrimary(true) end
  if enabled == false then b:SetEnabledLook(false) end
  return b
end
local function spellIcon(parent, x, y, size, spell, id, extra)
  return U().SpellIcon(parent, x, y, size, spell, id, nil, extra)
end

-------------------------------------------------------------------------------
-- The buff button card
-------------------------------------------------------------------------------
Play.CELL_WORDS = { up = "up", missing = "missing", ["only you"] = "only you", unreadable = "can't read", range = "too far",
  dead = "dead", offline = "offline", unseen = "not seen", absent = "-" }
Play.CELL_TOKEN = { up = "state.good", missing = "state.warn" }
-- the columns of the table: a column per person in a party, "you" and "group" in a raid
local function buffCols(units)
  units = units or {}
  local cols = {}
  if #units > 6 then cols = { { unit = "player", name = "you" }, { group = true, name = "group" } }
  else for _, u in ipairs(units) do cols[#cols + 1] = u end end
  if #cols == 0 then cols = { { unit = "player", name = "you" } } end
  return cols
end
-- what a cell says: the word for a unit, or for the raid's "group" column how many miss the buff
local function cellWord(cells, col)
  local v
  if col.group then
    local n = 0
    for u, c in pairs(cells or {}) do if u ~= "player" and c == "missing" then n = n + 1 end end
    return n > 0 and (n .. " missing") or "all up", n > 0 and "missing" or "up"
  end
  v = (cells or {})[col.unit]
  return Play.CELL_WORDS[v or ""] or v or "-", v
end
-- the head line and the picture of the card for a state
local function buffHead(Bx, st)
  local head = st.frozen and st.line or (st.next and (st.allUp and Bx.MSG.allUp or ("Next click: %s on %s."):format(st.next.spell, st.next.name)) or st.line)
  local pic = st.next and not st.allUp and (Bx.SpellIcon(st.next.spell) or CP.OwnButton.SHIELD) or CP.OwnButton.SHIELD
  return head or "", pic
end
-- how tall the head line is at this width (the same font as the card's head); one hidden font string, made once
local probeFS
local function headHeight(w, text)
  if not probeFS then
    probeFS = Skin.Name(_G.UIParent, 13, Kit.Color("text.primary"))
    if probeFS.SetWordWrap then probeFS:SetWordWrap(true) end
    probeFS:Hide()
  end
  w = max(10, w)
  probeFS:SetWidth(w) probeFS:SetText(text or "")
  local h = ceil(TH(probeFS, w))
  probeFS:SetText("")   -- (no words left on a font string of the screen itself)
  return h
end
-- the width of the card's head line when the Play part is w wide (the buff card is as wide as the part)
local function headWidth(w)
  return w - 2 * PAD - 32 - SP.s
end
-- What the card's frames are made for (a change here draws the card again): the buffs and their switches, the columns, the fight,
-- the button on the screen, the answer to the last click, a group whose buffs can't be read, how many lines the head takes. The words
-- in the cells, the head and the picture are not in it: a buff change rewrites them in place (out.update).
function Play:BuffSig(cls, spec, w)
  local Bx = B()
  if not Bx then return "" end
  local okA, all = pcall(Bx.Buffs, Bx, cls, spec, CP:KnownSpells())
  local st = Bx:PageState(cls, spec)
  local head = buffHead(Bx, st)
  local t = { tostring(st.frozen), tostring(Bx:IsShown()), tostring(self.buffMsg), tostring(st.unreadable and #st.unreadable > 0),
    tostring(headHeight(headWidth(w or 0), head)) }
  for _, b in ipairs(okA and all or {}) do t[#t + 1] = b.spell .. (Bx:IsSkipped(b.spell) and "-" or "+") end
  for _, c in ipairs(buffCols(st.units)) do t[#t + 1] = c.group and "group" or (c.unit .. "=" .. tostring(c.name)) end
  return table.concat(t, ",")
end
local function buffCard(p, parent, x, y, w, cls, spec, fight)
  local Bx = B()
  local out = {}
  p.buff = out
  local known = CP:KnownSpells()
  local all, none = Bx:Buffs(cls, spec, known)
  local st = Bx:PageState(cls, spec)
  out.state = st
  local _, h = card(parent, x, y, w, nil, function(f, iw)
    words(f, "Buff button", 14, "gold.title", true, PAD, iw)
    if #all == 0 then
      words(f, none or Bx.MSG.none, 12, "text.muted", false, PAD, iw)
      out.none = none or Bx.MSG.none
      return
    end
    -- what the next click does
    local head, pic = buffHead(Bx, st)
    local t = U().Icon(f, PAD, f.y, 32, pic, st.frozen)
    out.picture, out.pictureTex = pic, t
    local hh, hfs = U().Text(f, PAD + 32 + SP.s, f.y - 2, iw - 32 - SP.s, 13, "text.primary", head, true, true)
    -- the head keeps the height it was drawn with; a head that needs another height draws the card again (its height is in the sig)
    out.head, out.headFS, out.headW, out.headH = head, hfs, iw - 32 - SP.s, hh
    f.y = f.y - max(32, hh) - SP.s
    words(f, "Panoply's own button on your screen: one click casts one buff. When everyone has everything it shows the shield, and each click renews the buff that runs out soonest.", 11, "text.muted", false, PAD, iw)
    -- the table: a row per buff, a column per person
    local cols = buffCols(st.units)
    local nameW = min(190, floor(iw * 0.42))
    local cellW = min(Play.CELL_MAX, max(48, floor((iw - nameW) / #cols)))
    if nameW + cellW * #cols > iw then cellW = floor((iw - nameW) / #cols) end
    local alpha = st.frozen and 0.5 or 1
    -- a cell is as tall as the tallest word it can show, so a change of word never needs more room
    local probe = Skin.Ink(f, 11, Kit.Color("text.muted"))
    local cellH = 0
    local longest = { "40 missing", "all up" }
    for _, wd in pairs(Play.CELL_WORDS) do longest[#longest + 1] = wd end
    for _, wd in ipairs(longest) do probe:SetText(wd) cellH = max(cellH, ceil(TH(probe, cellW - 4))) end
    probe:SetText("") probe:Hide()
    -- the header row: who (a long name wraps in its column, never cut)
    local headH = 0
    for i, col in ipairs(cols) do
      local hh2, fs = U().Text(f, PAD + nameW + (i - 1) * cellW, f.y, cellW - 4, 10, "text.muted", col.name or "", true)
      fs:SetAlpha(alpha)
      headH = max(headH, hh2)
    end
    f.y = f.y - headH - SP.xs
    out.rows = {}
    for _, bf in ipairs(all) do
      local skipped = Bx:IsSkipped(bf.spell)
      local cb = Skin.Check(f, "", { get = function() return not Bx:IsSkipped(bf.spell) end, set = function(v) Bx:SetSkipped(bf.spell, not v) end },
        function() refresh() end, skipped and ("Turn on: " .. bf.spell .. " goes back in the button.") or ("Turn off: the button leaves " .. bf.spell .. " out."))
      cb:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, f.y - 1)
      local tex, hot = spellIcon(f, PAD + 24, f.y, Play.BUFF_ICON, bf.spell, nil, bf.who == "group" and "On you and your group." or "On you only.")
      local nh, nfs = U().Text(f, PAD + 24 + Play.BUFF_ICON + SP.xs, f.y - 2, nameW - 24 - Play.BUFF_ICON - SP.s, 12, skipped and "text.muted" or "text.primary", bf.spell, true)
      nfs:SetAlpha(alpha)
      local rowH = max(22, nh + 4)
      local row = { spell = bf.spell, check = cb, icon = hot, iconTex = tex, cells = {}, fs = {} }
      if skipped then
        local oh = U().Text(f, PAD + nameW, f.y - 2, iw - nameW, 11, "text.muted", "off: not in the button", true)
        rowH = max(rowH, oh + 4)
        row.off = true
      else
        local cells = st.cells and st.cells[bf.spell] or {}
        for i, col in ipairs(cols) do
          local word, v = cellWord(cells, col)
          local _, cf = U().Text(f, PAD + nameW + (i - 1) * cellW, f.y - 2, cellW - 4, 11, Play.CELL_TOKEN[v or ""] or "text.muted", word, true)
          cf:SetHeight(cellH)
          cf:SetAlpha(alpha)
          rowH = max(rowH, cellH + 4)
          row.cells[col.unit or "group"] = word
          row.fs[#row.fs + 1] = { fs = cf, col = col }
        end
      end
      out.rows[#out.rows + 1] = row
      f.y = f.y - rowH
    end
    f.y = f.y - SP.xs
    if st.unreadable and #st.unreadable > 0 then words(f, Bx.MSG.unreadable, 11, "state.warn", false, PAD, iw) out.unreadable = true end
    -- in a fight: frozen
    if st.frozen then
      local nf, nh = card(f, PAD, f.y, iw, Kit.Color("state.warn"), function(nf, niw) words(nf, Bx.MSG.frozenPage, 12, "text.primary", false, PAD, niw) end)
      f.y = f.y - nh - SP.s
      out.frozen = Bx.MSG.frozenPage
    end
    -- on the screen or not
    local shown = Bx:IsShown()
    local label = shown and "Take it off my screen" or "Show it on my screen"
    local tb = button(f, label, function() local ok, m = Bx:Show(not Bx:IsShown()) Play.buffMsg = m refresh() end, label,
      shown and "Hides Panoply's buff button." or "Puts Panoply's buff button on your screen. Right-drag it to move it; set a key for it in the game's Key Bindings, under Panoply Suite.",
      not shown, not fight)
    out.toggle = tb
    buttons(f, { tb }, iw)
    words(f, shown and "On your screen. Right-drag it to move it; set a key for it in the game's Key Bindings." or "Not on your screen.", 11, "text.muted", false, PAD, iw)
    if Play.buffMsg then words(f, Play.buffMsg, 11, "text.muted", false, PAD, iw) end
  end)
  -- a buff change: the head, the picture and the cells rewritten in place (no frame made). Returns false when the head needs another
  -- height (the page then draws the card again for it).
  out.update = function()
    if not out.rows then return true end
    local now = Bx:PageState(cls, spec)
    out.state = now
    local head, pic = buffHead(Bx, now)
    if head ~= out.head then
      if headHeight(out.headW, head) ~= out.headH then return false end
      out.headFS:SetText(head)
      out.head = head
    end
    if pic ~= out.picture then out.pictureTex:SetTexture(pic) out.picture = pic end
    for _, row in ipairs(out.rows) do
      local cells = now.cells and now.cells[row.spell] or {}
      for _, e in ipairs(row.fs) do
        local word, v = cellWord(cells, e.col)
        if row.cells[e.col.unit or "group"] ~= word then
          e.fs:SetText(word)
          local c = Kit.Color(Play.CELL_TOKEN[v or ""] or "text.muted")
          e.fs:SetTextColor(c[1], c[2], c[3], 1)
          row.cells[e.col.unit or "group"] = word
        end
      end
    end
    Play.updates = (Play.updates or 0) + 1
    return true
  end
  return h
end

-------------------------------------------------------------------------------
-- The whole Play part (under the NOW card)
-------------------------------------------------------------------------------
-- what the part shows, for the page's signature (a change redraws it)
function Play:Sig(v, w)
  if not v.own then return "other" end
  local t = { tostring(C.InCombat() and true or false) }
  if B() then t[#t + 1] = self:BuffSig(v.class, CP:SpecInUse(v.class), w) end
  return table.concat(t, "|")
end

-- draws the Play part on parent at the top, w wide; returns its height
function Play:Fill(p, parent, w, v)
  p.buff = nil
  local y = 0
  if not v.own then
    local cn = CP.CLASS_NAME[v.class] or v.class
    y = y - U().Text(parent, 0, y, w, 12, "text.muted", Play.MSG.readingOther:format(cn), true) - SP.m
    return -y
  end
  local cls = v.class
  local fight = C.InCombat() and true or false
  -- the buff button, as wide as the part (its table keeps its columns together: Play.CELL_MAX)
  if B() then y = y - buffCard(p, parent, 0, y, w, cls, CP:SpecInUse(cls), fight) - SP.m end
  y = y - U().Text(parent, 0, y, w, 11, "text.muted", Play.MSG.never, true) - SP.m
  return -y
end

-------------------------------------------------------------------------------
-- The page follows the game (out of a fight, a moment after; in a fight only the fight's start and end). Many events together are one
-- redraw. A buff change waits until the buff button's plan is B.MIN_GAP seconds old (B:PageState reads the group at most that often),
-- so a raid's stream of buff changes redraws the page at most once per B.MIN_GAP, and only the buff card's words change.
local pending = false
local function soon(wait)
  if pending then return end
  pending = true
  C.After(wait or 0.5, function()
    pending = false
    if Menu.current == "class" and CP.topic == "overview" and Menu.frame and Menu.frame:IsShown() then
      Play.redraws = (Play.redraws or 0) + 1
      Menu:RefreshCurrent()
    end
  end)
end
Play.Soon = soon
for _, ev in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE", "SPELLS_CHANGED" }) do
  Panoply:On(ev, function() if ev == "PLAYER_REGEN_DISABLED" or ev == "PLAYER_REGEN_ENABLED" or not C.InCombat() then soon() end end)
end
Panoply:On("UNIT_AURA", function(_, unit)
  if C.InCombat() then return end
  if not (type(unit) == "string" and (unit == "player" or unit:find("^party"))) then return end
  local Bx = B()
  local c = Bx and Bx.pageCache
  local gap = Bx and Bx.MIN_GAP or 2
  soon(c and math.max(0.5, c.at + gap - C.GetTime() + 0.05) or 0.5)
end)
