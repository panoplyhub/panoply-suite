-- Farm Finder: the Farm page's "Best routes". The routes of one gathering
-- profession ranked by gold an hour FOR THE PLAYER, or (with "+ a second profession") two professions worked on one loop. Every number
-- comes from RouteValue.lua (the engine): this file only draws it.
--   BEST ROUTES FOR YOU RIGHT NOW
--   [Mining] [Herbalism] [Skinning]   [Only what I can gather (Mining 150)] [Zones for my level (26)] [+ a second profession]
--   Gold an hour is an UPPER estimate: ... (the travel speeds and the time at a stop said in words; the prices' age)
--   1  Westfall · Tin Ore                                        up to 18g 18s an hour
--      Level 10-20 zone · needs Mining 65 · loop 2,505 yd · ...   estimate · an upper figure
--      This route gives:  [icon] Tin Ore  up to 213 an hour   [icon] Silverleaf  2 spots on the way · not known yet ...
-- A row the player's own kept sessions measured shows "N an hour" and "your pace (your own farming here)". A figure that counts skinned
-- leather rests on 1 leather a skin (RouteValue.lua RV.LEATHER_PER_SKIN, not measured), so it reads "about N an hour" and says so, never
-- "an upper figure". An item with no price says "no price" (never a zero), in the "and N more" line too, and is left out of the total. Two routes in one zone never read the same: each title adds what sets it
-- apart, from the route data only (the item it was made for, then where in the zone it runs, then its length). Routes with no figure
-- ("can't estimate": no walked line, no stop you work) are counted under the list, not ranked. Every item icon shows the game's own
-- tooltip on hover. Nothing here is saved: the page's choices last until /reload.
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local FF = Panoply.FarmFinder
local RK = {}
FF.Ranking = RK

RK.PROFS = { "Mining", "Herbalism", "Skinning" }
RK.SHOW = 6         -- rows shown before "Show all N"
RK.ITEMS = 4        -- items one row lists (the route's own first, then by value); the rest are counted ("and 3 more on the way")
RK.ITEM_COL = 260   -- the narrowest column of the items grid
RK.COMPASS = 0.12   -- a route's centre further than this from the map's middle (0..1) is in the north / south / east / west of it
RK.WORDS = {
  head = "Best routes for you right now", headCombo = "Two professions on one loop",
  canGather = "Only what I can gather (%s %d)", canGatherNew = "Only what I can gather (%s not learned)",
  canGatherTwo = "Only what I can gather (%s %s, %s %s)", notLearned = "not learned",
  level = "Zones for my level (%d)", second = "+ a second profession",
  explain = "Gold an hour is an UPPER estimate: one lap of the route at its real length, %s, %s, if every stop has its %s when you get there, "
    .. "x the auction price after the cut. Your real pace will be lower.",
  explainCombo = "Both kinds on one loop: an UPPER estimate, %s, %s. The second kind is counted an hour only once your own farming has "
    .. "measured it; until then it shows its spots on the way and \"not known yet\", never a guess and never \"adds 0\".",
  explainSkin = "Gold an hour is an estimate: one lap of the route at its real length, %s, %s, if every beast is there when you get there, "
    .. "counting %d leather a skin (our data has no figures for how many a skin gives), x the auction price after the cut.",
  explainComboSkin = "Both kinds on one loop: an estimate, %s, %s, counting %d leather a skin. The second kind is counted an hour only once "
    .. "your own farming has measured it; until then it shows its spots on the way and \"not known yet\", never a guess and never \"adds 0\".",
  explain2 = "Once you have farmed a route, your own pace replaces it. No price: shown, left out of the total. %s.",
  foot = "on foot %.1f yd a second (mounted %.1f once you ride)", mount = "mounted %.1f yd a second",
  atNode = "%d s at each node", atBeast = "the kill and the skinning at each beast", atBoth = "%d s at each node, the kill and the skinning at each beast",
  node = "node", beast = "beast", nodeOrBeast = "node or beast",
  zone = "Level %d-%d zone", beasts = "Beasts level %d-%d", needs = "needs %s %d", any = "any %s skill",
  loop = "loop %s yd", path = "path %s yd, there and back", stops = "%d stops", stop1 = "1 stop", lap = "a lap about %d min",
  gives = "This route gives:", upTo = "up to %s an hour", spots = "%d spots on the way · not known yet", spot1 = "1 spot on the way · not known yet",
  noPrice = "no price", estimate = "estimate · an upper figure", skinNote = "estimate · counts %d leather a skin", about = "about %s an hour", yourPace = "your pace (your own farming here)", paceFig = "%s an hour",
  upFig = "up to %s an hour", nothingPriced = "no price yet", secondUnknown = "the second profession: not known yet (shows once you have farmed it)",
  secondAdds = "%s adds %s", noGain = "%s adds nothing here: its stops slow the lap (%s alone: %s)", partial = "some items left out (no price, or not known yet)",
  cant = "%d more routes can't be estimated: no walked line to time, or no stop on them you can work.",
  cant1 = "1 more route can't be estimated: no walked line to time, or no stop on it you can work.",
  none = "No route passes your filters. Turn a filter off to see more.", noneCombo = "No loop passes stops of both. Turn a filter off to see more.",
  noProf = "You have not learned %s, so you can gather none of it. Turn off \"Only what I can gather\" to see its routes.",
  noProfOff = "You have not learned %s: the figures are for when you have the skill each route needs.",
  showAll = "Show all %d", showFewer = "Show fewer", moreItems = "and %d more on the way: %s", moreNoPrice = "%s (no price)",
  moreNoPriceN = "%d of them with no price", moreNoPrice1 = "1 of them with no price",
  north = "north", south = "south", east = "east", west = "west", middle = "middle", made = "beasts level %d-%d",
  doubles = "doubles back on itself",
}

-- the page's choices (until /reload)
RK.state = { prof = nil, canGather = true, level = true, second = false, combo = 1, all = false }
local function learned(prof) return FF.RouteValue.Skill(prof) ~= nil end
function RK.Prof()
  local s = RK.state
  if s.prof then return s.prof end
  for _, p in ipairs(RK.PROFS) do if learned(p) then return p end end
  return RK.PROFS[1]
end
-- Win:SetRoutes(opts): { prof, second, combo, canGather, level } (the scenes and the tests)
function RK.Set(opts)
  for k, v in pairs(opts or {}) do RK.state[k] = v end
  RK.cache = nil
end
function RK.Forget() RK.cache = nil end

-- gold an hour as the page writes it: whole silver from 1 gold up ("14g 32s"), rounded down (an "up to" figure never rounds up)
local function money(c)
  if not c then return nil end
  if c >= 10000 then c = math.floor(c / 100) * 100 end
  return FF.Money(c)
end
RK.Money = money
local function level() return (Panoply.State and Panoply.State.level) or (_G.UnitLevel and C.Readable(UnitLevel("player"))) or 1 end

-- Everything the figures depend on, as one key: the page's choices, the level, the prices' scan, the skill of every gathering
-- profession, how the player travels, the farm log's measured nodes and the kept sessions (the last one may be replaced by its own later
-- copy, so the list's length alone is not enough)
function RK.Key(prof)
  local RV, s = FF.RouteValue, RK.state
  local P = Panoply.Prices
  local stamp = P and P.Realm and (P.Realm() or {}).lastScan or 0
  local parts = { tostring(prof), tostring(s.canGather), tostring(s.level), tostring(s.second), tostring(s.combo), tostring(level()),
    tostring(stamp), (RV.Travel()) }
  for _, p in ipairs(RK.PROFS) do parts[#parts + 1] = tostring(RV.Skill(p)) end
  local L = FF.Log and FF.Log(false)
  local visits, kinds = 0, 0
  for _, n in pairs(L and type(L.nodes) == "table" and L.nodes or {}) do
    if type(n) == "table" then kinds, visits = kinds + 1, visits + (tonumber(n.v) or 0) end
  end
  parts[#parts + 1] = kinds .. ":" .. visits
  local H = FF.History and FF.History.List() or {}
  local last = H[#H]
  parts[#parts + 1] = #H .. ":" .. tostring(type(last) == "table" and last.id) .. ":" .. tostring(type(last) == "table" and last.seconds)
  return table.concat(parts, "|")
end

-- the ranked list for the page's choices (worked out again whenever anything in RK.Key changes): { rows, cant, noProfession (true, or the
-- pair's professions not learned), combo = { a, b } | nil, travel, speed }
function RK.List()
  local RV = FF.RouteValue
  local s = RK.state
  local lvl = level()
  local prof = RK.Prof()
  local key = RK.Key(prof)
  if RK.cache and RK.cache.key == key then return RK.cache end
  -- the rows and the sentence above them use the same travel
  local kind, speed = RV.Travel()
  local out = { key = key, travel = kind, speed = speed }
  local mounted = kind == "mount"
  if s.second then
    local pair = RV.COMBOS[s.combo] or RV.COMBOS[1]
    out.rows = RV.Combos(pair[1], pair[2], { anySkill = not s.canGather, level = lvl, levelFilter = s.level, mounted = mounted })
    out.cant = {}
    out.combo = pair
    local missing = {}
    for _, p in ipairs(pair) do if RV.Skill(p) == nil then missing[#missing + 1] = p end end
    if #missing > 0 then out.noProfession = missing end
  else
    local list = RV.Rank(prof, { skillFilter = s.canGather, levelFilter = s.level, level = lvl, mounted = mounted })
    out.rows, out.cant, out.noProfession = list, list.cant or {}, list.noProfession
  end
  RK.Titles(out.rows)
  RK.cache = out
  return out
end

-- where in its zone a route runs: "north-west", "south", "middle" (from the centre of its points, map y downwards)
function RK.Compass(src)
  local pts = src and src.route
  if type(pts) ~= "table" or #pts == 0 then return nil end
  local sx, sy = 0, 0
  for _, p in ipairs(pts) do sx, sy = sx + p[1], sy + p[2] end
  local cx, cy = sx / #pts - 0.5, sy / #pts - 0.5
  local W = RK.WORDS
  local ns = (cy < -RK.COMPASS and W.north) or (cy > RK.COMPASS and W.south) or nil
  local ew = (cx < -RK.COMPASS and W.west) or (cx > RK.COMPASS and W.east) or nil
  if ns and ew then return ns .. "-" .. ew end
  return ns or ew or W.middle
end

local function zoneName(src)
  if src.zone and src.zone ~= "" then return src.zone end
  return (C.MapName and C.MapName(src.map)) or ("Map " .. tostring(src.map))
end
RK.ZoneName = zoneName

-- what a route was made for, from its own data: its node kind ("Mageroyal"), or its beasts' level band ("beasts level 21-25")
function RK.MadeFor(r)
  local s = r.src
  if s.node then return s.node end
  if s.type == "skin" and s.minLevel then return RK.WORDS.made:format(s.minLevel, s.maxLevel or s.minLevel) end
  return nil
end

-- One title a row, and no two the same: the zone; then, for rows sharing it, the item each route was made for; then where in the zone it
-- runs; then its length. Every part is from the route's own data. Sets row.title.
function RK.Titles(rows)
  local parts = {}
  for i, r in ipairs(rows) do
    local yards = r.value and r.value.lapYards
    parts[i] = { zoneName(r.src), RK.MadeFor(r), RK.Compass(r.src),
      yards and (RK.WORDS.loop:format(FF.Planner.Commas(r.src.closed == false and yards / 2 or yards))) or nil }
  end
  local level = {}
  for i = 1, #rows do level[i] = 1 end
  local function text(i, n)
    local t = {}
    for k = 1, n do if parts[i][k] then t[#t + 1] = parts[i][k] end end
    return table.concat(t, " · ")
  end
  for depth = 1, 4 do
    local seen, dup = {}, {}
    for i = 1, #rows do
      local t = text(i, level[i])
      if seen[t] then dup[t] = true end
      seen[t] = true
    end
    local any = false
    for i = 1, #rows do
      if dup[text(i, level[i])] and level[i] < 4 then level[i] = level[i] + 1 any = true end
    end
    if not any then break end
  end
  for i, r in ipairs(rows) do r.title, r.titleLoop = text(i, level[i]), (level[i] >= 4 and parts[i][4] ~= nil) or nil end
  return rows
end

-- the row's line under its title: "Level 10-20 zone · needs Mining 65 · loop 2,505 yd · 15 stops · a lap about 8 min"
function RK.SubLine(r, prof)
  local RV, W = FF.RouteValue, RK.WORDS
  local v, s = r.value, r.src
  local parts = {}
  local lo, hi = RV.Levels(s)
  if lo then parts[#parts + 1] = (s.type == "skin" and W.beasts or W.zone):format(lo, hi or lo) end
  if not RK.state.second then
    local need = RV.SkillNeeded(s, r.entry)
    parts[#parts + 1] = need > 1 and W.needs:format(prof, need) or W.any:format(prof)
  end
  if v.lapYards and not r.titleLoop then
    local open = s.routeKind == "route" and not s.closed
    parts[#parts + 1] = open and W.path:format(FF.Planner.Commas(v.lapYards / 2)) or W.loop:format(FF.Planner.Commas(v.lapYards))
  end
  local stops = 0
  for _, st in ipairs(v.stops or {}) do if st.works and st.canGather and st.rated then stops = stops + st.n end end
  if stops > 0 and not RK.state.second then parts[#parts + 1] = stops == 1 and W.stop1 or W.stops:format(stops) end
  if v.lapSeconds then parts[#parts + 1] = W.lap:format(math.max(1, math.floor(v.lapSeconds / 60 + 0.5))) end
  if RK.Check(r).doubling then parts[#parts + 1] = W.doubles end
  return table.concat(parts, " · ")
end

-- an estimate in words: "up to N an hour", or "about N an hour" when it counts skinned leather (1 a skin, not measured); "no price yet"
-- when nothing is priced. `copper` defaults to the value's upper figure.
function RK.FigWords(v, copper)
  local W = RK.WORDS
  copper = copper or (v and v.upper)
  if not copper then return W.nothingPriced end
  return ((v and v.skinDefault) and W.about or W.upFig):format(money(copper))
end

-- the figure and the line under it -> figure, note, note colour
function RK.Figure(r)
  local v, W = r.value, RK.WORDS
  if RK.state.second then
    local fig = RK.FigWords(v)
    if r.noGain then return fig, W.noGain:format(r.second, r.prof, RK.FigWords(r.single)), Skin.colors.warn end
    if r.secondUnknown or not r.extra then return fig, W.secondUnknown, Skin.colors.warn end
    return fig, W.secondAdds:format(r.second, RK.FigWords(v, r.extra)), Skin.colors.inkSoft
  end
  if v.basis == "measured" then return W.paceFig:format(money(v.gph)), W.yourPace, Skin.colors.done end
  if v.basis == "upper" and v.skinDefault then
    return RK.FigWords(v, v.gph), W.skinNote:format(FF.RouteValue.LEATHER_PER_SKIN), Skin.colors.warn
  end
  if v.basis == "upper" then return W.upFig:format(money(v.gph)), W.estimate, Skin.colors.warn end
  return W.nothingPriced, W.partial, Skin.colors.inkSoft
end

-- an item of a row: name, the line under it, and whether that line is the warning colour
function RK.ItemWords(row)
  local W = RK.WORDS
  local sub, warn
  if row.perHour then
    sub = (row.skinDefault and W.about or W.upTo):format(FF.Planner.Commas(row.perHour))
  else
    sub = row.spots == 1 and W.spot1 or W.spots:format(row.spots or 0)
  end
  if row.noPrice then sub, warn = sub .. " · " .. W.noPrice, true end
  return FF.ItemName(row.item), sub, warn
end

-- the explanation under the switches
function RK.Explain(list)
  local RV, W = FF.RouteValue, RK.WORDS
  local kind, speed = list.travel, list.speed
  if not kind then kind, speed = RV.Travel() end
  local travel = kind == "mount" and W.mount:format(speed) or W.foot:format(RV.SPEED.foot, RV.SPEED.mount)
  local profs = {}
  if RK.state.second then local pair = list.combo or {} for _, p in ipairs(pair) do profs[p] = true end else profs[RK.Prof()] = true end
  local skin, gather = profs.Skinning, profs.Mining or profs.Herbalism
  local at = (skin and gather and W.atBoth:format(RV.STOP_SEC_NODE)) or (skin and W.atBeast) or W.atNode:format(RV.STOP_SEC_NODE)
  local what = (skin and gather and W.nodeOrBeast) or (skin and W.beast) or W.node
  local first
  if RK.state.second then
    first = skin and W.explainComboSkin:format(travel, at, RV.LEATHER_PER_SKIN) or W.explainCombo:format(travel, at)
  else
    first = skin and W.explainSkin:format(travel, at, RV.LEATHER_PER_SKIN) or W.explain:format(travel, at, what)
  end
  -- the prices' age over the rows listed (the oldest auction price used)
  local agg = {}
  local any, allVendor = false, true
  for _, r in ipairs(list.rows or {}) do
    local v = r.value
    if v.age and (not agg.age or v.age > agg.age) then agg.age = v.age end
    if v.ageUnknown then agg.ageUnknown = true end
    if v.old then agg.old = true end
    if v.stale then agg.stale = true end
    if v.upper then any = true if not v.vendorOnly then allVendor = false end end
  end
  if any and allVendor then agg.vendorOnly = true end
  local age = RV.AgeWords(agg)
  return first, W.explain2:format(age:sub(1, 1):upper() .. age:sub(2))
end

-- The checks on what the ranking shows (the line under a title says "doubles back on itself" where the check finds it): for one ranked
-- row -> { inside (every
-- point on its map), zoneOK (the zone named is the map's), tiny (a lap under RK.TINY_YD), stops, legs, sharp (turns sharper than
-- RK.SHARP_DEG), doubling (more than RK.DOUBLING of its turns are U-turns), elite (it passes elite mobs), mapName }
RK.TINY_YD, RK.SHARP_DEG, RK.DOUBLING = 300, 150, 0.34
function RK.Check(r)
  local s, v = r.src, r.value or {}
  local out = { inside = true, legs = 0, sharp = 0, stops = 0, elite = (s.elite or s.passes) and true or false }
  out.mapName = C.MapName and C.MapName(s.map) or nil
  -- (a route in one part of a zone is named "<zone> (<part>)", e.g. "Alterac Mountains (west)": the zone is still the map's)
  out.zoneOK = not (s.zone and out.mapName) or s.zone == out.mapName or s.zone:sub(1, #out.mapName + 2) == out.mapName .. " ("
  local pts = s.route or {}
  for _, p in ipairs(pts) do if p[1] < 0 or p[1] > 1 or p[2] < 0 or p[2] > 1 then out.inside = false end end
  local w, h = C.MapSize(s.map)
  w, h = w or 1, h or 1
  local n = #pts
  local closed = s.routeKind ~= "route" or s.closed == true
  local last = closed and n or n - 1
  for k = 2, last do
    local a, b, c2 = pts[k - 1], pts[k], pts[k % n + 1]
    if not (closed or k < n) then break end
    local ux, uy = (b[1] - a[1]) * w, (b[2] - a[2]) * h
    local vx, vy = (c2[1] - b[1]) * w, (c2[2] - b[2]) * h
    local lu, lv = math.sqrt(ux * ux + uy * uy), math.sqrt(vx * vx + vy * vy)
    if lu > 0 and lv > 0 then
      out.legs = out.legs + 1
      local cosT = (ux * vx + uy * vy) / (lu * lv)
      local turn = math.deg(math.acos(math.max(-1, math.min(1, cosT))))
      if turn > RK.SHARP_DEG then out.sharp = out.sharp + 1 end
    end
  end
  for _, st in ipairs(v.stops or {}) do if st.works and st.canGather and st.rated then out.stops = out.stops + st.n end end
  out.tiny = v.lapYards ~= nil and v.lapYards < RK.TINY_YD
  out.doubling = out.legs >= 4 and out.sharp / out.legs > RK.DOUBLING
  return out
end

-------------------------------------------------------------------------------
-- Drawing (on the Farm page: the room of its middle and right panes)
-------------------------------------------------------------------------------
local function hx(s) return { Skin.hex(s) } end
RK.CARD = hx("#18212c")

function RK:Hide(win)
  local f = win.frame
  if f and f.routes then f.routes:Hide() end
  if self.pool then win.Release(self.pool) end
end

local function ink(win, parent, size, color) return win.Ink(RK.pool, parent, size, color) end

-- a switch of the page's own look (Window.lua's filters): -> button, height
local function switch(win, parent, x, y, w, label, on, onClick)
  local b = win.Take(RK.pool, "rkToggle", parent, function()
    return win.MakeToggle(parent, label, onClick)
  end)
  b.text, b.tip = label, label
  b:SetScript("OnClick", onClick)
  win.PaintToggle(b, on)
  local lw = w - 26 - 26
  b.label:SetWidth(lw) b.label:SetText(label)
  local h = math.max(26, math.ceil(Skin.TextHeight(b.label, lw)) + 10)
  b:SetSize(w, h)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  b.track:ClearAllPoints() b.track:SetPoint("LEFT", b, "LEFT", 10, 0)
  b.label:ClearAllPoints() b.label:SetPoint("LEFT", b, "LEFT", 44, 0)
  return b, h
end

-- a row of switches that wraps -> the new y
local function switchRow(win, c, cw, y, list)
  local x, rowH = 4, 0
  for _, sdef in ipairs(list) do
    local probe = win.Ink(RK.pool, c, 10, Skin.colors.ink)
    local w = math.min(cw - 8, math.ceil(win.Natural(probe, sdef[1])) + 26 + 30)
    probe:SetText("") probe:Hide()
    if x > 4 and x + w > cw - 4 then x, y, rowH = 4, y + rowH + 6, 0 end
    local _, h = switch(win, c, x, y, w, sdef[1], sdef[2], sdef[3])
    if h > rowH then rowH = h end
    x = x + w + 8
  end
  return y + rowH + 10
end

function RK:Draw(win)
  local f = win.frame
  self.pool = self.pool or { free = {}, used = {} }
  win.Release(self.pool)
  if not f.routes then f.routes = Skin.ScrollArea(f) end
  local area = f.routes
  local wide = win:Wide()
  local x = wide and (win.LW + 8) or 0
  local top = win.routesTop or 0
  local W = win.W - x
  area:ClearAllPoints() area:SetPoint("TOPLEFT", f, "TOPLEFT", x, -top) area:SetSize(W, math.max(40, win.paneH - top))
  area:Show()
  local c = area.content
  local cw = W - 16
  local y = 4
  local s, RV, Wd = self.state, FF.RouteValue, self.WORDS
  local list = self.List()
  local prof = self.Prof()
  local hd = ink(win, c, 12, Skin.colors.inkTitle)
  y = y + win.Put(hd, c, 4, y, cw - 8, s.second and Wd.headCombo or Wd.head) + 8
  -- the profession (or the pair) to rank
  local picks = {}
  if s.second then
    for i, pair in ipairs(RV.COMBOS) do
      picks[#picks + 1] = { pair[1] .. " + " .. pair[2], s.combo == i, function() RK.Set({ combo = i }) win:Redraw() end }
    end
  else
    for _, p in ipairs(self.PROFS) do
      picks[#picks + 1] = { p, p == prof, function() RK.Set({ prof = p }) win:Redraw() end }
    end
  end
  y = switchRow(win, c, cw, y, picks)
  local gatherWords
  if s.second then
    local a, b = list.combo[1], list.combo[2]
    gatherWords = Wd.canGatherTwo:format(a, RV.Skill(a) or Wd.notLearned, b, RV.Skill(b) or Wd.notLearned)
  else
    local sk = RV.Skill(prof)
    gatherWords = sk and Wd.canGather:format(prof, sk) or Wd.canGatherNew:format(prof)
  end
  y = switchRow(win, c, cw, y - 4, {
    { gatherWords, s.canGather, function() RK.Set({ canGather = not s.canGather }) win:Redraw() end },
    { Wd.level:format(level()), s.level, function() RK.Set({ level = not s.level }) win:Redraw() end },
    { Wd.second, s.second, function() RK.Set({ second = not s.second }) win:Redraw() end },
  })
  local e1, e2 = self.Explain(list)
  local fs = ink(win, c, 10, Skin.colors.inkSoft)
  y = y + win.Put(fs, c, 4, y, cw - 8, e1) + 2
  local fs2 = ink(win, c, 10, Skin.colors.inkSoft)
  y = y + win.Put(fs2, c, 4, y, cw - 8, e2) + 10
  -- a profession not learned: with the switch on it gathers nothing (said, instead of "no route passes your filters")
  local missing = list.noProfession
  if missing == true then missing = { prof } end
  for _, p in ipairs(missing or {}) do
    local n = ink(win, c, 11, Skin.colors.warn)
    y = y + win.Put(n, c, 4, y, cw - 8, (s.canGather and Wd.noProf or Wd.noProfOff):format(p)) + 8
  end
  local rows = list.rows or {}
  local shown = s.all and #rows or math.min(#rows, self.SHOW)
  for i = 1, shown do y = self:DrawRow(win, c, cw, y, i, rows[i], prof) + 8 end
  if #rows == 0 and not (missing and s.canGather) then
    local n = ink(win, c, 11, Skin.colors.inkSoft)
    y = y + win.Put(n, c, 4, y, cw - 8, s.second and Wd.noneCombo or Wd.none) + 8
  end
  if #rows > self.SHOW then
    local b = win.Take(self.pool, "rkLink", c, function()
      local x2 = CreateFrame("Button", nil, c)
      x2.label = Skin.Ink(x2, 10, Skin.colors.accent)
      x2.label:SetPoint("LEFT", x2, "LEFT", 0, 0)
      if x2.label.SetWordWrap then x2.label:SetWordWrap(false) end
      return x2
    end)
    local t = s.all and Wd.showFewer or Wd.showAll:format(#rows)
    local lw = math.ceil(win.Natural(b.label, t)) + 2
    b.label:SetWidth(lw)
    b:SetSize(lw, math.ceil(Skin.TextHeight(b.label)) + 4)
    b:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -y)
    b:SetScript("OnClick", function() RK.state.all = not RK.state.all win:Redraw() end)
    y = y + b:GetHeight() + 8
  end
  local cant = #(list.cant or {})
  if cant > 0 then
    local n = ink(win, c, 10, Skin.colors.inkSoft)
    y = y + win.Put(n, c, 4, y, cw - 8, cant == 1 and Wd.cant1 or Wd.cant:format(cant)) + 8
  end
  c:SetWidth(cw)
  area:SetContentHeight(y + 8)
  self.drawn = { rows = rows, shown = shown, list = list }
  return y
end

-- the line under a row's items: "and 3 more on the way: Rough Stone (no price), Silverleaf, Mageroyal". The items with no price come first,
-- each marked; the names that do not fit the width are counted ("+N more"), and when that leaves out one with no price the line still
-- says how many have none, so a missing price is always said.
function RK.MoreLine(win, fs, items, show, w)
  local Wd = RK.WORDS
  local rest, noPrice = {}, 0
  for k = show + 1, #items do
    if items[k].noPrice then
      noPrice = noPrice + 1
      table.insert(rest, noPrice, Wd.moreNoPrice:format(FF.ItemName(items[k].item)))
    else
      rest[#rest + 1] = FF.ItemName(items[k].item)
    end
  end
  local text = Wd.moreItems:format(#rest, table.concat(rest, ", "))
  if win.CountRest then text = win.CountRest(fs, text, w) end   -- (the names that fit on the line, then "+N more")
  local said = 0
  local mark = (Wd.moreNoPrice:format(""):gsub("[%(%)]", "%%%0"))
  for _ in text:gmatch(mark) do said = said + 1 end
  if said < noPrice then text = text .. " · " .. (noPrice == 1 and Wd.moreNoPrice1 or Wd.moreNoPriceN:format(noPrice)) end
  return text
end

-- one ranked route: its card -> the y under it. The card is a row of its own (a frame holding its texts), and each item in it a cell of
-- its own, so two rows saying the same thing are a list, not one fact said twice (the layout checker's rule)
local function rowFrame(win, pool, kind, parent)
  return win.Take(pool, kind, parent, function()
    local f = CreateFrame("Button", nil, parent)
    if f.EnableMouse then f:EnableMouse(false) end
    f.panoplyGapOK = true
    return f
  end)
end
function RK:DrawRow(win, c, cw, y, i, r, prof)
  local Wd = self.WORDS
  local row = rowFrame(win, self.pool, "rkRow", c)
  if not row.card then
    row.card = row:CreateTexture(nil, "BACKGROUND", nil, -8)
    Skin.Round(row.card, Skin.RADIUS.card, Skin.TEX.RFill)
    row.card:SetAllPoints(row)
    row.card.panoplyLayoutSkip = true
  end
  row.card:SetVertexColor(self.CARD[1], self.CARD[2], self.CARD[3], 1)
  local top = y
  local pad = 12
  local rank = ink(win, row, 15, Skin.colors.gold)
  if rank.SetWordWrap then rank:SetWordWrap(false) end
  local rw = 26
  win.Put(rank, c, pad, y + 10, rw, tostring(i))
  local x = pad + rw + 6
  local inner = cw - x - pad
  -- the figure on the right; on a narrow card it goes under the line
  local fig, note, noteColor = self.Figure(r)
  local figFs = ink(win, row, 14, Skin.colors.ink)
  if figFs.SetJustifyH then figFs:SetJustifyH("RIGHT") end
  if figFs.SetWordWrap then figFs:SetWordWrap(false) end
  local noteFs = ink(win, row, 10, noteColor)
  if noteFs.SetJustifyH then noteFs:SetJustifyH("RIGHT") end
  local fw = math.ceil(win.Natural(figFs, fig) * 1.08) + 8
  local nw = math.ceil(win.Natural(noteFs, note) * 1.08) + 8
  local rightW = math.max(fw, nw)
  local beside = rightW <= inner * 0.45
  local title = ink(win, row, 13, Skin.colors.heading)
  local sub = ink(win, row, 10, Skin.colors.inkSoft)
  local tw = beside and (inner - rightW - 16) or inner
  local ty = y + 10
  local th = win.Put(title, c, x, ty, tw, r.title)
  local subText = self.SubLine(r, prof)
  if win.DotLines then subText = win.DotLines(sub, subText, tw) end   -- (breaks between its parts only)
  local sh = win.Put(sub, c, x, ty + th + 2, tw, subText)
  local yy = ty + th + 2 + sh
  if beside then
    win.Put(figFs, c, cw - pad - rightW, ty, rightW, fig)
    local nh = win.Put(noteFs, c, cw - pad - rightW, ty + Skin.TextHeight(figFs) + 2, rightW, note)
    yy = math.max(yy, ty + Skin.TextHeight(figFs) + 2 + nh)
  else
    if figFs.SetJustifyH then figFs:SetJustifyH("LEFT") end
    if noteFs.SetJustifyH then noteFs:SetJustifyH("LEFT") end
    if noteFs.SetWordWrap then noteFs:SetWordWrap(true) end
    yy = yy + 4 + win.Put(figFs, c, x, yy + 4, inner, fig)
    yy = yy + 2 + win.Put(noteFs, c, x, yy + 2, inner, note)
  end
  -- This route gives: icon + quality-coloured name, and the line under it
  yy = yy + 8
  local gh = ink(win, row, 10, Skin.colors.inkSoft)
  yy = yy + win.Put(gh, c, x, yy, inner, Wd.gives) + 6
  local items = r.value.items or {}
  -- one row of items (as many as fit, RK.ITEMS at most); the rest are named on the line under it
  local cols = math.max(1, math.min(self.ITEMS, math.floor(inner / self.ITEM_COL)))
  local colW = math.floor(inner / cols)
  local show = math.min(#items, math.max(2, cols))
  local rowH, col = 0, 0
  for k, it in ipairs(items) do
    if k > show then break end
    local cx = x + col * colW
    local cell = rowFrame(win, self.pool, "rkCell", row)
    local icon = win.Take(self.pool, "rkIcon", cell, function() local t = cell:CreateTexture(nil, "ARTWORK") return t end)
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", c, "TOPLEFT", cx, -yy)
    Panoply.Icons:Apply(icon, it.item)
    Panoply.Icons:Attach(icon, it.item, { name = FF.ItemName(it.item) })
    local _, line, warn = self.ItemWords(it)
    local nfs = ink(win, cell, 11, Skin.colors.ink)
    local lw = colW - 28 - 8
    local h1 = win.Put(nfs, c, cx + 28, yy, lw, C.ItemNameText(it.item))
    local lfs = ink(win, cell, 10, warn and Skin.colors.warn or Skin.colors.inkSoft)
    local h2 = win.Put(lfs, c, cx + 28, yy + h1 + 1, lw, line)
    local h = math.max(22, h1 + 1 + h2)
    cell:SetPoint("TOPLEFT", c, "TOPLEFT", cx, -yy) cell:SetSize(colW - 4, h)
    if h > rowH then rowH = h end
    col = col + 1
    if col >= cols then col, yy, rowH = 0, yy + rowH + 8, 0 end
  end
  if col > 0 then yy = yy + rowH + 8 end
  if #items > show then
    local mf = ink(win, row, 10, Skin.colors.inkSoft)
    yy = yy + win.Put(mf, c, x, yy - 2, inner, self.MoreLine(win, mf, items, show, inner)) + 4
  end
  local bottom = yy + 4
  row:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -top) row:SetSize(cw, math.max(1, bottom - top))
  return bottom
end

-- the Farm page's state for the scenes and the tests
local Win = FF.Window
if Win then
  function Win:SetRoutes(opts) RK.Set(opts) self:Redraw() end
end
-- the list follows a new farm session, kept sessions and prices
Panoply:Listen("FARM_SESSION_CHANGED", function() RK.Forget() end)
