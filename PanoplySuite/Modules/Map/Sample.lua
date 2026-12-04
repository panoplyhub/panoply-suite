-- The Map page's live sample of the maps (0.9.9.8.1): a small picture of what the maps show, which changes as each switch of the
-- page is turned on or off, so a player sees what a setting does before leaving the page.
--
-- A card at the top of "What the map shows": a piece of the player's REAL zone map (the client's own map art, laid by the same
-- ZoneArt the Farm page uses) with ONE sample mark for every switch of that section that is on, a round crop of the same real art
-- around the player beside it (an add-on cannot make a second Minimap, so this is the zone map cut round, without the herbs and
-- ore the true minimap shows), and one line saying what it is. Without the art (no guide engine, an instance, a map the client has no
-- art for) the ground is the plain earth tone and the minimap piece a round of it, as before. Every mark is made and styled by the code that draws it on
-- the real maps (Places P:NewPin / P:StylePin, Icons I:NewPin / I:StylePin, Fog F:NewChip, Spots, Favorites, Quest icons, and the Look
-- of the map's sample drawers for the route trail and the gathering spots), with the player's own sizes, opacities and colours, so
-- the card cannot disagree with the maps. The marks are SAMPLES at fixed places, not the player's zone, and the card says so.
--   * each switch has its own place on the ground: switching one changes that mark and nothing else
--   * the card stays in view: scrolled past, it rides at the top of the page until its section ends (the switches are a long list)
--   * nothing here can be clicked; nothing is saved; no setting is written
-- PV.marks (per page) names the frames of each switch's mark, for the tests: marks[key] = { frame, ... }.
local ADDON, Panoply = ...
local C, Skin, Kit = Panoply.Compat, Panoply.Skin, Panoply.Kit
local M = Panoply.Map
local MP = M.Page
local Look = Panoply.Look
local SP, TH, TW = Skin.SP, Skin.TextHeight, Skin.TextWidth
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

local PV = {}
MP.Sample = PV

PV.GROUND = { 0.36, 0.30, 0.19 }     -- the sample ground: the plain earth tone of the Look of the map's own card (UI/LookPanel.lua)
PV.MM_D = 56                         -- the round piece of minimap, true size (as the Look of the map's)
PV.MM_ZOOM = 4                       -- the round crop shows the zone this much past "the whole zone fits the circle" (about a sixth of its width)
PV.BOX_W, PV.BOX_H = 108, 64         -- the box the Look of the map's sample drawers draw in (trail, gathering)
PV.CELL = 24                         -- one place or one small mark
PV.INFO_CELL = 28                    -- one info or connection badge
PV.PAD = 8
PV.BAR_H = 18                        -- the sample of the map toolbar, along the bottom of the ground
PV.TIMES_H = 18                      -- the row of sample boat and zeppelin times
-- what a dock can say (the timer's own words, BoatTimer.lua BT:Words): timed; not confirmed for over two days; no real time now
PV.TIMES = { { state = "count", left = 128 }, { state = "count", left = 128, approx = true }, { state = "learning" } }
PV.WORDS = {
  title = "LIVE PREVIEW",
  note = "Samples, not your zone, drawn the way your maps draw them. Each switch below shows or hides its mark here.",
  noteArt = "Samples, not your zone's real places, on a real map of your zone, drawn the way your maps draw them. Each switch below shows or hides its mark here.",
  wm = "World map", mm = "Minimap",
  bar = "Zone · 45, 61 · Go to · Places · Layers · Dungeons",
  times = "Boat times",
  off = "The map tools are off: nothing is drawn.",
}
-- one sample for each switch of Info and connections (the fields Icons.lua's own samples carry; drawn by I:StylePin)
PV.INFO = {
  { key = "mapEntrances", pin = { kind = "dungeon", thing = "info", x = 0.5, y = 0.5, title = "Dungeon" } },
  { key = "mapGraves", pin = { kind = "grave", thing = "info", x = 0.5, y = 0.5, title = "Graveyard" } },
  { key = "mapExits", pin = { kind = "exit", thing = "conn", x = 0.9, y = 0.5, to = 1432, title = "Loch Modan" } },
  { key = "mapBoats", pin = { kind = "ship", thing = "conn", x = 0.5, y = 0.5, from = "Menethil Harbor", title = "Boat to Auberdine", dests = { { name = "Auberdine", secs = 96 } } } },
  { key = "mapZeppelins", pin = { kind = "zeppelin", thing = "conn", x = 0.5, y = 0.5, from = "Orgrimmar", title = "Zeppelin to Undercity", dests = { { name = "Undercity", secs = 96 } } } },
  { key = "mapTram", pin = { kind = "tram", thing = "conn", x = 0.5, y = 0.5, from = "Ironforge", title = "Deeprun Tram", dests = { { name = "Stormwind", secs = 60 } } } },
  { key = "mapPortals", pin = { kind = "portal", thing = "conn", x = 0.5, y = 0.5, title = "Portal" } },
  { key = "mapFlight", pin = { kind = "flight", thing = "conn", x = 0.5, y = 0.5, title = "Menethil Harbor", known = true } },
  { key = "mapFlightUnseen", pin = { kind = "flight", thing = "conn", x = 0.5, y = 0.5, title = "Thelsamar", known = false } },
}
PV.QUEST = { "give", "turnin", "obj" }       -- the quest icons' sample: a quest to take, one to hand in, an objective

local function db() return Panoply.db or {} end
local function mapOn() return Panoply.Modules and Panoply.Modules:IsOn("map") and true or false end
local function moduleOn(key) return not (Panoply.Modules and Panoply.Modules.byKey[key]) or Panoply.Modules:IsOn(key) end
-- the kinds of place the page lists, in its order (Map.lua M.PLACE_GROUPS / M.PLACE_TYPES, the ones this game has)
function PV.Kinds()
  local out = {}
  for _, g in ipairs(M.PLACE_GROUPS) do
    for _, t in ipairs(M.PLACE_TYPES) do if t.group == g.id and M.KindOK(t) then out[#out + 1] = t end end
  end
  return out
end
local function still(f)
  f.panoplyLayoutSkip = true
  if f.EnableMouse then f:EnableMouse(false) end
  return f
end
local function plain(parent)
  local f = CreateFrame("Frame", nil, parent)
  f.panoplyLayoutSkip = true
  return f
end

-- The client's zone art painter (PanoplyGuide UI/ZoneArt.lua), when the guide engine is loaded; nil without it.
function PV.ZoneArt()
  local pg = rawget(_G, "PanoplyGuide")
  local ZA = type(pg) == "table" and type(pg.UI) == "table" and pg.UI.ZoneArt or nil
  return type(ZA) == "table" and ZA.Create and ZA.Paint and ZA or nil
end
-- A ZoneArt band made for a sample: no top shade, no bottom fade, no hairline, no colour taken out (the real map as it is), laid over
-- the ground of its parent and under the marks (made first, so the marks, made after, draw over it).
local function newArt(ZA, parent, w, h)
  local a = ZA.Create(parent, w, h, nil, 0.01)
  local lv = (parent.GetFrameLevel and parent:GetFrameLevel() or 1) + 1
  for _, f in ipairs({ a, a.Canvas, a.Over }) do
    f.panoplyLayoutSkip = true
    if f.SetFrameLevel then f:SetFrameLevel(lv) end
    if f.EnableMouse then f:EnableMouse(false) end
  end
  for _, r in ipairs({ a.Top, a.Fade, a.Rule }) do if r and r.Hide then r:Hide() end end
  a.psDesat = 0
  a:Hide()
  return a
end
-- Every tile ZoneArt has laid takes the art's round mask (tiles are made as the art moves, so this runs after each paint).
local function maskTiles(a)
  if not a.psMask then return end
  for _, pool in ipairs({ a.Tiles, a.Shapes }) do
    for _, t in ipairs(pool) do
      if not t.panoplyMasked then t:AddMaskTexture(a.psMask) t.panoplyMasked = true end
    end
  end
end
-- Paints art with the player's own zone at (px, py) (0..1); true when the real art is on show. A repeat of the same paint is skipped.
local function paintArt(ZA, a, w, h, zoom, round, mapID, px, py)
  local key = table.concat({ tostring(mapID), tostring(px), tostring(py), w, h, zoom, tostring(round) }, ":")
  if a.panoplyKey == key and a.panoplyOK ~= nil then
    if a.panoplyOK then a:Show() else a:Hide() end
    return a.panoplyOK
  end
  a.panoplyKey = key
  a:SetSize(w, h)
  a.psW, a.psH = w, h
  a.psFocusY = h / 2
  a.psZoom = zoom
  local ok = false
  if mapID and px and py then
    if round and not a.psMask and a.Canvas.CreateMaskTexture then
      local m = a.Canvas:CreateMaskTexture()
      if m then
        m:SetTexture(Skin.TEX.CircleMask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        m:SetPoint("TOPLEFT", a, "TOPLEFT", 0, 0); m:SetPoint("BOTTOMRIGHT", a, "BOTTOMRIGHT", 0, 0)
        a.psMask = m
      end
    end
    -- a round crop needs a mask; without one the plain round stays (a square piece of map would stick out of the ring)
    if not round or a.psMask then
      ok = ZA.Paint(a, mapID, px * 100, py * 100) and true or false
      if ok and round then maskTiles(a) end
    end
  end
  a.panoplyOK = ok
  if ok then a:Show() else a:Hide() end
  return ok
end

-- the card, made once for a page
function PV:Create(p)
  -- Over the rows of the page: scrolled past, the card rides on top of them, so it is opaque (a card's own fill is see-through: under
  -- it lies a fill in the window's colour, the same rounded shape) and it takes the clicks meant for what it covers.
  local outer = CreateFrame("Frame", nil, p)
  outer.panoplyGapOK = true
  local pc = Skin.colors.panel
  Skin.Box(outer, "M", { fill = pc, fillA = 1, line = false })
  if outer.SetFrameLevel and p.GetFrameLevel then outer:SetFrameLevel((p:GetFrameLevel() or 1) + 30) end
  if outer.EnableMouse then outer:EnableMouse(true) end
  local card = Skin.Card(outer)
  card:SetAllPoints(outer)
  card.panoplyGapOK = true
  local v = { card = outer, inner = card, marks = {}, places = {}, info = {}, quest = {}, mmPlaces = {}, times = {} }
  v.title = Skin.Label(card, 10, Skin.colors.gold)
  v.title:SetText(PV.WORDS.title)
  -- the world map: a rounded piece of ground
  local wm = plain(card)
  Skin.Box(wm, "S", { fill = PV.GROUND, fillA = 1, line = Skin.colors.hairline })
  if wm.SetClipsChildren then wm:SetClipsChildren(true) end
  v.wm = wm
  -- (the real zone art lies on the ground, under every mark: made before them, so it draws under them)
  local ZA = PV.ZoneArt()
  if ZA then v.wmArt = newArt(ZA, wm, 10, 10) end
  -- the minimap: a round piece of ground in a brass ring
  local mm = plain(card)
  mm:SetSize(PV.MM_D, PV.MM_D)
  local ring = mm:CreateTexture(nil, "BACKGROUND", nil, -1)
  ring:SetTexture(Skin.TEX.CircleMask)
  ring:SetVertexColor(Skin.colors.goldDark[1], Skin.colors.goldDark[2], Skin.colors.goldDark[3], 1)
  ring:SetPoint("TOPLEFT", mm, "TOPLEFT", -2, 2); ring:SetPoint("BOTTOMRIGHT", mm, "BOTTOMRIGHT", 2, -2)
  local ground = mm:CreateTexture(nil, "BACKGROUND")
  ground:SetTexture(Skin.TEX.CircleMask)
  ground:SetVertexColor(PV.GROUND[1], PV.GROUND[2], PV.GROUND[3], 1)
  ground:SetAllPoints(mm)
  if mm.SetClipsChildren then mm:SetClipsChildren(true) end
  v.mm = mm
  if ZA then
    v.mmArt = newArt(ZA, mm, PV.MM_D, PV.MM_D)
    v.mmArt:SetPoint("TOPLEFT", mm, "TOPLEFT", 0, 0)
  end
  v.capWM = Skin.Text(card, 11, Skin.colors.inkSoft); v.capWM:SetText(PV.WORDS.wm)
  v.capMM = Skin.Text(card, 11, Skin.colors.inkSoft); v.capMM:SetText(PV.WORDS.mm)
  if v.capMM.SetJustifyH then v.capMM:SetJustifyH("CENTER") end
  v.note = Skin.Text(card, 11, Kit.Color("text.muted"))
  if v.note.SetWordWrap then v.note:SetWordWrap(true) end
  if v.note.SetJustifyH then v.note:SetJustifyH("LEFT") end
  -- the sample of the map toolbar: a dark strip along the bottom of the ground with the toolbar's parts named
  local bar = plain(wm)
  local ink = Skin.colors.trailInk or { 0.04, 0.05, 0.07 }
  bar.fill = bar:CreateTexture(nil, "ARTWORK")
  bar.fill:SetAllPoints(bar)
  Skin.Solid(bar.fill, ink, 0.9)
  bar.text = Skin.Text(bar, 10, Skin.colors.inkSoft)
  bar.text.panoplyLayoutSkip = true
  if bar.text.SetWordWrap then bar.text:SetWordWrap(false) end
  bar.text:SetPoint("LEFT", bar, "LEFT", 6, 0)
  v.bar = bar
  -- the boxes the Look of the map's own sample drawers fill
  v.trailBox, v.gatherBox = plain(wm), plain(wm)
  v.trailBox:SetSize(PV.BOX_W, PV.BOX_H); v.gatherBox:SetSize(PV.BOX_W, PV.BOX_H)
  v.trailMM = plain(mm)
  v.trailMM:SetAllPoints(mm); v.trailMM:SetSize(PV.MM_D, PV.MM_D)
  p.mapSample = v
  return v
end

-- one mark's frames are shown or hidden together, and remembered under the switch's key
local function mark(v, key, on, ...)
  local list = { ... }
  v.marks[key] = list
  for _, f in ipairs(list) do if on then f:Show() else f:Hide() end end
  return on
end

-- Draws the card at (x, y) of the page in the width w. Returns its height.
function PV:Draw(p, x, y, w)
  local v = p.mapSample or self:Create(p)
  local card, wm, mm = v.card, v.wm, v.mm
  local d = db()
  local on = mapOn()
  local Pl, I, Fog, Spots, Favs = M.Places, M.Icons, M.Fog, M.Spots, M.Favorites
  local QP = Panoply.QuestPins
  local pad = PV.PAD
  local gw = max(160, w - 2 * pad - PV.MM_D - SP.m - 4)
  -- the ground's rows, top to bottom: the places, the info and connection badges, the small marks, the sample boxes, the toolbar
  local kinds = self.Kinds()
  local cols = max(1, floor((gw - 2 * pad) / PV.CELL))
  local placeRows = max(1, ceil(#kinds / cols))
  local infoCols = max(1, floor((gw - 2 * pad) / PV.INFO_CELL))
  -- a ground wide enough has the two sample boxes at the right of the badges and the small marks (a shorter card: it rides over the
  -- page while its section scrolls, so every row of it costs a row of switches); a narrower one has them underneath
  local leftW = #PV.INFO * PV.INFO_CELL
  local side = gw >= pad + leftW + pad + 2 * PV.BOX_W + pad + pad
  if side then infoCols = #PV.INFO end
  local infoRows = max(1, ceil(#PV.INFO / infoCols))
  local yPlaces = pad
  local yInfo = yPlaces + placeRows * PV.CELL + 4
  local ySmall = yInfo + infoRows * PV.INFO_CELL + 2
  -- (the row of sample boat times runs the ground's width: beside the boxes it sits just under them)
  local yTimes = side and max(ySmall + PV.CELL + 2, yInfo + PV.BOX_H + 2) or (ySmall + PV.CELL + 2)
  local yBoxes = side and yInfo or (yTimes + PV.TIMES_H + 2)
  local xBoxes = side and (pad + leftW + pad) or pad
  local gh = (side and max(yTimes + PV.TIMES_H, yBoxes + PV.BOX_H) or (yBoxes + PV.BOX_H)) + 4 + PV.BAR_H
  local top = 6 + ceil(TH(v.title, 1000)) + 3
  v.title:ClearAllPoints(); v.title:SetPoint("TOPLEFT", card, "TOPLEFT", pad + 2, -6)
  wm:ClearAllPoints(); wm:SetPoint("TOPLEFT", card, "TOPLEFT", pad, -top)
  wm:SetSize(gw, gh)
  mm:ClearAllPoints(); mm:SetPoint("TOPLEFT", card, "TOPLEFT", pad + gw + SP.m, -top - floor((gh - PV.MM_D) / 2))
  -- the real map under the marks: the player's zone, the ground; the same zone cut round around the player, the minimap's piece
  local ZA = v.wmArt and PV.ZoneArt()
  local mapID, mx, my
  if ZA then mapID, mx, my = C.GetPlayerPos() end
  local realWM, realMM = false, false
  if ZA then
    v.wmArt:ClearAllPoints(); v.wmArt:SetPoint("TOPLEFT", wm, "TOPLEFT", 1, -1)
    realWM = paintArt(ZA, v.wmArt, gw - 2, gh - 2, 1, false, mapID, mx, my)
    realMM = v.mmArt and paintArt(ZA, v.mmArt, PV.MM_D, PV.MM_D, PV.MM_ZOOM, true, mapID, mx, my) or false
  end
  v.real = { wm = realWM, mm = realMM, map = realWM and mapID or nil }

  -- Places: one pin a kind, each in its own cell, drawn while the kind is on
  local px = (Pl and Pl.WM_PX or 18) * Look.Size("place", "wm")
  local mmShown = 0
  for i, t in ipairs(kinds) do
    local pin = v.places[i]
    if not pin and Pl then pin = Pl:NewPin(wm, true) v.places[i] = pin end
    if pin then
      local kindOn = on and d[t.key] and true or false
      Pl:StylePin(pin, { type = t.key, name = t.label, map = 0, x = 0, y = 0 }, "wm", px)
      local cx = pad + ((i - 1) % cols) * PV.CELL + PV.CELL / 2
      local cy = yPlaces + floor((i - 1) / cols) * PV.CELL + PV.CELL / 2
      pin:ClearAllPoints(); pin:SetPoint("CENTER", wm, "TOPLEFT", cx, -cy)
      mark(v, t.key, kindOn, pin)
      -- on the minimap: the first three kinds that are on, while "Places on the minimap" is on
      if kindOn and d.placeMinimap and mmShown < 3 then
        mmShown = mmShown + 1
        local mp = v.mmPlaces[mmShown]
        if not mp then mp = Pl:NewPin(mm, true) v.mmPlaces[mmShown] = mp end
        Pl:StylePin(mp, { type = t.key, name = t.label, map = 0, x = 0, y = 0 }, "mm", (Pl.MM_PX or 12) * Look.Size("place", "mm"))
        local at = ({ { 18, 30 }, { 36, 20 }, { 32, 42 } })[mmShown]
        mp:ClearAllPoints(); mp:SetPoint("CENTER", mm, "TOPLEFT", at[1], -at[2])
        mp:Show()
      end
    end
  end
  for i = #kinds + 1, #v.places do v.places[i]:Hide() end
  for i = mmShown + 1, #v.mmPlaces do v.mmPlaces[i]:Hide() end
  local mmList = {}
  for i = 1, mmShown do mmList[i] = v.mmPlaces[i] end
  v.marks.placeMinimap = mmList

  -- Info and connections: one badge a switch (names are left to the mouse here: a badge is its picture)
  for i, s in ipairs(PV.INFO) do
    local pin = v.info[i]
    if not pin and I then pin = still(I:NewPin(wm)) v.info[i] = pin end
    if pin then
      local o = I:Options(s.pin.thing, false, 1)
      o.names = "hover"
      pin.hover = nil
      I:StylePin(pin, s.pin, o)
      local cx = pad + ((i - 1) % infoCols) * PV.INFO_CELL + PV.INFO_CELL / 2
      local cy = yInfo + floor((i - 1) / infoCols) * PV.INFO_CELL + PV.INFO_CELL / 2
      pin:ClearAllPoints(); pin:SetPoint("CENTER", wm, "TOPLEFT", cx, -cy)
      mark(v, s.key, on and d[s.key] and true or false, pin)
    end
  end

  -- the small marks, one cell each: unexplored area, quest icons (three), a saved spot, a map favorite
  local sx = pad + PV.CELL / 2
  local sy = ySmall + PV.CELL / 2
  local function cell(f) f:ClearAllPoints(); f:SetPoint("CENTER", wm, "TOPLEFT", sx, -sy) sx = sx + PV.CELL + 2 end
  if Fog then
    if not v.fog then v.fog = still(Fog:NewChip(wm)) end
    cell(v.fog)
    mark(v, "mapFog", on and d.mapFog and true or false, v.fog)
  end
  if QP and QP.BuildPin then
    local frames = {}
    local qOn = on and d.qpWorldMap and moduleOn("questpins") and true or false
    for i, kind in ipairs(PV.QUEST) do
      local f = v.quest[i]
      if not f then f = still(QP:BuildPin(wm)) v.quest[i] = f end
      local q = { kind = kind }
      QP:SetPin(f, q, QP:PinSize(q, "wm", nil), "wm")
      f:SetAlpha(QP:PinAlpha(q, "wm"))
      cell(f)
      frames[i] = f
    end
    mark(v, "qpWorldMap", qOn, unpack(frames))
  end
  if Spots then
    if not v.spot then v.spot = still(Spots:NewPin(wm)) end
    Spots:StylePin(v.spot, { fav = true, name = "Sample" }, Spots.WM_PX or 16)
    cell(v.spot)
    mark(v, "mapSpots", on and d.mapSpots ~= false and true or false, v.spot)
  end
  if Favs then
    if not v.fav then v.fav = still(Favs:NewPin(wm, true)) end
    Favs:StylePin(v.fav, { name = "Sample", type = "custom" }, "wm", (Favs.WM_PX or 18) * (tonumber(d.mapFavWMSize) or 1))
    cell(v.fav)
    mark(v, "mapFavWM", on and d.mapFavWM and true or false, v.fav)
  end

  -- the boat and zeppelin countdown: a row of what a dock can say, in the timer's own words and colours, under the small marks (in a
  -- narrow ground the ones that do not fit are left out, from the right)
  local BT = M.BoatTimer
  if BT then
    local ink = Skin.colors.trailInk or { 0.04, 0.05, 0.07 }
    local frames = {}
    local tx = pad
    local limit = gw - pad
    for i = 0, #PV.TIMES do
      local f = v.times[i]
      if not f then
        f = plain(wm)
        if i > 0 then
          f.fill = f:CreateTexture(nil, "BACKGROUND")
          f.fill:SetAllPoints(f)
          Skin.Solid(f.fill, ink, 0.9)
        end
        f.text = Skin.Text(f, 10, Skin.colors.inkSoft)
        f.text.panoplyLayoutSkip = true
        if f.text.SetWordWrap then f.text:SetWordWrap(false) end
        f.text:SetPoint("CENTER", f, "CENTER", 0, 0)
        v.times[i] = f
      end
      local st = PV.TIMES[i]
      f.text:SetText(st and BT:Words(st) or PV.WORDS.times)
      local c = not st and Skin.colors.inkSoft or (st.state == "count" and Skin.colors.qpTipReady or Skin.colors.qpTipDim)
      f.text:SetTextColor(c[1], c[2], c[3], 1)
      local fw = ceil(TW(f.text)) + (st and 10 or 2)
      f:SetSize(fw, PV.TIMES_H - 2)
      f:ClearAllPoints(); f:SetPoint("TOPLEFT", wm, "TOPLEFT", tx, -yTimes)
      if tx + fw <= limit or i <= 1 then frames[#frames + 1] = f tx = tx + fw + 4 else f:Hide() end
    end
    mark(v, "mapBoatTimer", on and d.mapBoatTimer ~= false and true or false, unpack(frames))
  end

  -- the boxes the Look of the map's own drawers fill: the route trail, the gathering spots
  local twoBoxes = side or gw >= 2 * PV.BOX_W + 3 * pad
  v.trailBox:ClearAllPoints(); v.trailBox:SetPoint("TOPLEFT", wm, "TOPLEFT", xBoxes, -yBoxes)
  v.gatherBox:ClearAllPoints(); v.gatherBox:SetPoint("TOPLEFT", wm, "TOPLEFT", twoBoxes and (xBoxes + PV.BOX_W + pad) or xBoxes, -yBoxes)
  local trailOn = on and d.trailWorldMap and Look.Draw.trail and true or false
  if trailOn then Look.Draw.trail(v.trailBox, "wm") end
  mark(v, "trailWorldMap", trailOn, v.trailBox)
  -- (in a ground one box wide the gathering sample gives way to the trail's when both are on)
  local gatherOn = on and d.gatherWorldMap and Look.Draw.gather and moduleOn("gathering") and (twoBoxes or not trailOn) and true or false
  if gatherOn then Look.Draw.gather(v.gatherBox, "wm") end
  mark(v, "gatherWorldMap", gatherOn, v.gatherBox)
  local trailMM = on and d.trailMinimap and Look.Draw.trail and true or false
  if trailMM then Look.Draw.trail(v.trailMM, "mm") end
  mark(v, "trailMinimap", trailMM, v.trailMM)

  -- the map toolbar
  v.bar:ClearAllPoints()
  v.bar:SetPoint("BOTTOMLEFT", wm, "BOTTOMLEFT", 1, 1); v.bar:SetPoint("BOTTOMRIGHT", wm, "BOTTOMRIGHT", -1, 1)
  v.bar:SetHeight(PV.BAR_H)
  Skin.Ellipsize(v.bar.text, PV.WORDS.bar, gw - 14)
  mark(v, "mapBar", on and d.mapBar and true or false, v.bar)

  -- the captions and the one line of words
  local capY = top + gh + 3
  v.capWM:ClearAllPoints(); v.capWM:SetPoint("TOPLEFT", card, "TOPLEFT", pad, -capY); v.capWM:SetWidth(gw)
  v.capMM:ClearAllPoints(); v.capMM:SetPoint("TOPLEFT", card, "TOPLEFT", pad + gw + SP.m - 6, -capY); v.capMM:SetWidth(PV.MM_D + 12)
  local noteY = capY + ceil(max(TH(v.capWM, gw), TH(v.capMM, PV.MM_D + 12))) + 4
  local words = on and ((realWM or realMM) and PV.WORDS.noteArt or PV.WORDS.note) or PV.WORDS.off
  v.note:SetWidth(w - 2 * pad)
  v.note:SetText(words)
  v.note:ClearAllPoints(); v.note:SetPoint("TOPLEFT", card, "TOPLEFT", pad, -noteY)
  local h = ceil(noteY + TH(v.note, w - 2 * pad) + 8)
  card:SetSize(w, h)
  v.x, v.y, v.h, v.w = x, y, h, w
  card:Show()
  self:Stick(p)
  return h
end

-- The card's place: where the page put it, or, scrolled past, at the top of the view, never past the end of its section (v.limit, the
-- page's y where "What the map shows" ends; set by MP:DrawShows after the section is drawn).
function PV:Stick(p, scroll)
  local v = p.mapSample
  if not (v and v.y) then return end
  local area = p.panoplyArea
  if scroll == nil then scroll = (area and area.GetVerticalScroll and area:GetVerticalScroll()) or 0 end
  local y = max(v.y, scroll or 0)
  if v.limit then y = min(y, max(v.y, v.limit - v.h)) end
  v.at = y
  v.card:ClearAllPoints()
  v.card:SetPoint("TOPLEFT", p, "TOPLEFT", v.x, -y)
end

function PV:Hide(p)
  local v = p.mapSample
  if v then v.card:Hide() v.y = nil end
end
