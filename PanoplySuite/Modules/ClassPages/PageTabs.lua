-- The Class page's Talents, Spells and Gear tabs.
-- The frame and the other tabs are Page.lua; Pet is Modules/HunterPet/PetTab.lua.
--
--   Talents   the talent planner (Modules/SpecTrainer/Planner.lua), drawn inside the tab: Next point, the three trees (left-click adds the
--             plan's next rank, right-click takes the last one back), the goal of each tree, Level by level. Edits are kept at once.
--             (the rows are WoW Forever's own trainer list; the advice on them shows unless the player switches it off)
--   Spells    a timeline instead of 20+ closed rows: Now and Next visit open, each later trainer level one compact row with its spells'
--             icons ("Level 18 · 60s"), a click opens its names and costs. Skipped ranks are greyed and struck through, with the reason
--             in the tooltip. "Level 15 to 60: 94g 30s" in the header; the nearest class trainer (and pet trainer) at the top.
--   Gear      the slot grid (UI/SlotGrid.lua) on the left, the ranked next upgrades across every slot on the right; a click on a slot
--             lists only that slot. "Weighed for Beast Mastery leveling" (the plan's name opens Talents). One gear engine for the suite
--             (Panoply.Gear): this tab's slice is everything up to five levels ahead.
-- Nothing here buys, equips, spends or casts: buttons change what the page shows or add a waypoint through Go to.
local ADDON, Panoply = ...
local CP = Panoply.ClassPages
local Menu, Skin, Kit, C = Panoply.Menu, Panoply.Skin, Panoply.Kit, Panoply.Compat
local SP, TH, TW = Skin.SP, Skin.TextHeight, Skin.TextWidth
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local U = CP.UI

local function ST() return Panoply.SpecTrainer end
local function plural(n, one, many) return n == 1 and one or (many or (one .. "s")) end
local function stOn() return ST() ~= nil and Panoply.Modules:IsOn("spectrainer") end
local OFF = "Talents & spells is switched off, so this tab is empty. Turn it on with the switch at the top right. Your plan is kept."

-- icon slots of the page; every fallback is the game's own file, drawn only when the game says it has it
local I = "Interface\\Icons\\"
Kit.RegisterIcon("icon.badge.new", { glyph = "Star" })
Kit.RegisterIcon("icon.ui.copy", { game = { I .. "INV_Misc_Note_01", I .. "INV_Scroll_03" } })
Kit.RegisterIcon("icon.trainer", { icon = "Train" })
Kit.RegisterIcon("icon.stable", { game = { I .. "Ability_Hunter_BeastTaming", I .. "Ability_Hunter_BeastCall" } })

local function offMessage(holder, w)
  if not holder.offText then holder.offText = select(2, U.Text(holder, 0, 0, w, 13, "text.muted", OFF, true)) end
  holder.offText:SetWidth(w)
  local h = ceil(TH(holder.offText, w))
  holder.offText:SetHeight(h)
  holder.offText:Show()
  return h + SP.s
end

-------------------------------------------------------------------------------
-- The tab row's tooltips
-------------------------------------------------------------------------------
-- A tab's tooltip opens under the tab row: over it, it covered the header and the plan strip. Set when the page is first drawn (the
-- tabs are made with the page, in Page.lua).
function CP.TabTipBelow(GT, owner) GT:SetOwner(owner, "ANCHOR_BOTTOM", 0, -SP.xs) end
local renderPage = CP.Page.Render
function CP.Page:Render(p)
  if p and p.topicTabs and not p.tabTipsBelow then
    p.tabTipsBelow = true
    for _, b in pairs(p.topicTabs) do b.tipAnchor = CP.TabTipBelow end
  end
  return renderPage(self, p)
end

-------------------------------------------------------------------------------
-- Talents
-------------------------------------------------------------------------------
CP.TALENTS_MIN_H = 440      -- the Wide band's least height (a smaller window scrolls the tab)
CP.TABS.talents = {
  Sig = function(v) return stOn() and "on" or "off" end,
  Draw = function(p, holder, w, viewH, v)
    local s = ST()
    if not stOn() then
      if s and s.planner then s.planner:Hide() end
      return offMessage(holder, w)
    end
    if holder.offText then holder.offText:Hide() end
    -- (neither the game's tree nor a static one for this class: one plain line)
    if not s:Trees() then
      if s.planner then s.planner:Hide() end
      if not holder.noTree then holder.noTree = select(2, U.Text(holder, 0, 0, w, 13, "text.muted", s.NO_TREE_LINE, true)) end
      holder.noTree:SetWidth(w)
      local th = ceil(TH(holder.noTree, w))
      holder.noTree:SetHeight(th)
      holder.noTree:Show()
      return th + SP.s
    end
    if holder.noTree then holder.noTree:Hide() end
    local host = s:PlannerHost(holder)
    host:ClearAllPoints(); host:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    s.plannerBand = v.band
    local wide = v.band == "wide"
    local h = wide and max(viewH, CP.TALENTS_MIN_H) or 2400
    host:SetSize(w, h)
    host:Show()
    -- (the real talents are read when the tab is first drawn and when the game says they changed, never on a plain refresh)
    if not holder.readLive then holder.readLive = true s.plannerLive = nil end
    local used = s:LayoutPlanner() or h
    if not wide then h = used host:SetHeight(h) end
    -- fills the view in the Wide band (the Level by level list scrolls inside); the tab scrolls only when the window is too short
    return h, wide and h <= viewH
  end,
}

-------------------------------------------------------------------------------
-- Builds
-------------------------------------------------------------------------------
-- Every suggested build of the class by spec, on the shared build card (Modules/SpecTrainer/BuildCard.lua): Follow this build, Show on
-- tree, In use on the one followed. Filter chips: the spec, and the kind (a level by level order, or a level-60 layout only). A spec no
-- build fits says "No suggested build for this spec yet". Plan by hand at the end. CP.buildFilter is kept for the play session.
CP.buildFilter = {}
Kit.OnReset("class", function() CP.buildFilter = {} end)
CP.BUILDS_HELP = "Talent builds from public guides. A build shows only when every talent it names is in your talent tree and it keeps the game's rules. A level-60 layout has no level by level order."
-- Where the builds come from, as NOTICE.md credits them: "Builds as published by TimeSaver (timesaver.gg), which credits Maxroll,
-- Wowhead, Method and Icy Veins. Read on 22 November 2026." The site and the day are the data file's own
-- (Modules/SpecTrainer/Data/ForeverBuilds.lua `source`); without them only the plain first words are said.
-- (the tab says where the builds come from. This line is the ONE place a player reads the sites' names; a
-- build's own card still says "From a public guide", Modules/SpecTrainer/BuildCard.lua.)
CP.MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }
function CP:BuildsSourceLine()
  local FB = Panoply.ForeverBuilds
  local src = type(FB) == "table" and type(FB.source) == "table" and FB.source or nil
  if not (src and type(src.name) == "string") then return "Builds from public guides." end
  local site = type(src.url) == "string" and src.url:match("^https?://([^/]+)") or nil
  local words = ("Builds as published by %s%s, which credits Maxroll, Wowhead, Method and Icy Veins."):format(src.name, site and (" (" .. site .. ")") or "")
  local y, m, d = tostring(src.read or ""):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
  if y and CP.MONTHS[tonumber(m)] then words = words .. (" Read on %d %s %s."):format(tonumber(d), CP.MONTHS[tonumber(m)], y) end
  return words
end
CP.BUILDS_KINDS = { { nil, "Any kind" }, { "order", "Leveling order" }, { "layout", "Level-60 layout" } }
function CP:SetBuildFilter(key, value)
  self.buildFilter[key] = value
  Menu:RefreshCurrent()
end
CP.TABS.builds = {
  Sig = function(v, w)
    if not stOn() then return "off" end
    local s = ST()
    local f = CP.buildFilter
    return table.concat({ tostring(f.spec), tostring(f.kind), tostring(s:PlanValue()), tostring(s.previewKey),
      tostring(s.trees and s.trees[v.class]), #s:ReadyMade(v.class), v.band }, "|")
  end,
  Draw = function(p, holder, w, viewH, v)
    if holder.drawn then return holder.panoplyH end
    holder.drawn = true
    if not stOn() then holder.panoplyH = offMessage(holder, w) return holder.panoplyH end
    local s = ST()
    local f = CP.buildFilter
    local y = 0
    local hdr = Kit.SectionHeader(holder, { title = "Talent builds", help = CP.BUILDS_HELP })
    y = y - hdr:Layout(0, y, w) - SP.s
    -- where the builds come from, under the title
    local srcH, srcFs = U.Text(holder, 0, y, w, 11, "text.muted", CP:BuildsSourceLine(), true)
    p.buildsSource = srcFs
    y = y - srcH - SP.s
    -- the chips: the spec, then the kind
    local all = s:BuildsBySpec(v.class)
    p.buildChips = {}
    local specChips = {}
    local function chip(label, active, fn, tip)
      local b = Skin.Tab(holder, label, 90, fn, label, tip)
      b.panoplyPicker = true
      b:SetActive(active)
      p.buildChips[#p.buildChips + 1] = b
      return b
    end
    specChips[1] = chip("All specs", f.spec == nil, function() CP:SetBuildFilter("spec", nil) end, "Builds for every spec.")
    for _, g in ipairs(all) do
      local b = chip(("%s %d"):format(g.name, #g.builds), f.spec == g.spec, function() CP:SetBuildFilter("spec", g.spec) end, "Only " .. g.name .. " builds.")
      b.panoplySpec = g.spec
      specChips[#specChips + 1] = b
    end
    y = y - Skin.FlowButtons(holder, specChips, 0, y, w, SP.s, 70) - SP.s
    local kindChips = {}
    for _, k in ipairs(CP.BUILDS_KINDS) do
      local b = chip(k[2], f.kind == k[1], function() CP:SetBuildFilter("kind", k[1]) end,
        k[1] == "layout" and "Builds the guide gives only as their level-60 layout: no level by level order." or
        k[1] == "order" and "Builds with a level by level order from level 10." or "Both kinds.")
      b.panoplyKind = k[1] or "any"
      kindChips[#kindChips + 1] = b
    end
    y = y - Skin.FlowButtons(holder, kindChips, 0, y, w, SP.s, 70) - SP.m
    -- (no tree for this class at all: one plain line, then Plan by hand)
    if not s:Trees(v.class) then
      y = y - U.Text(holder, 0, y, w, 12, "text.muted", s.NO_TREE_LINE, true) - SP.m
    end
    -- the cards, by spec
    local groups, total = s:BuildsBySpec(v.class, f)
    local cols = (v.band == "wide" and w >= 2 * s.CARD.minW + SP.m) and 2 or 1
    local cw = floor((w - (cols - 1) * SP.m) / cols)
    p.buildCards, p.buildGroups = {}, {}
    local function follow(facts) s:FollowBuild(facts.key) Menu:RefreshCurrent() end
    local function show(facts) s:ShowOnTree(facts.key) end
    for _, g in ipairs(groups) do
      local th = U.Text(holder, 0, y, w, 13, "gold.title", #g.builds > 0 and ("%s \194\183 %d %s"):format(g.name, #g.builds, plural(#g.builds, "build")) or g.name, false, true)
      y = y - th - SP.s
      p.buildGroups[#p.buildGroups + 1] = g
      if #g.builds == 0 then
        local c = s:BuildCard(holder, { mode = "line" })
        local filtered = f.kind ~= nil and #((all[g.spec] or {}).builds or {}) > 0
        c:Set(filtered and { none = true, specName = g.name, title = "No build of this kind for " .. g.name,
          sub = "Pick Any kind to see its other builds." } or { none = true, specName = g.name })
        local h = c:Fit(w)
        c:ClearAllPoints(); c:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
        y = y - h - SP.m
      else
        local i = 1
        while i <= #g.builds do
          local rowH, row = 0, {}
          for k = 0, cols - 1 do
            local facts = g.builds[i + k]
            if facts then
              local c = s:BuildCard(holder, { mode = "full", onFollow = follow, onShow = show })
              c:Set(facts)
              rowH = max(rowH, c:Fit(cw))
              row[#row + 1] = c
              p.buildCards[#p.buildCards + 1] = c
            end
          end
          for k, c in ipairs(row) do
            c:SetHeight(rowH)
            c:ClearAllPoints(); c:SetPoint("TOPLEFT", holder, "TOPLEFT", (k - 1) * (cw + SP.m), y)
          end
          y = y - rowH - SP.m
          i = i + cols
        end
      end
    end
    -- Plan by hand
    local own = s:BuildCard(holder, { mode = "line", actions = { "byhand" }, onByHand = function() s:NewEmptyPlan() CP:GoTab("talents") end })
    own:Set({ byHand = true })
    local oh = own:Fit(w)
    own:ClearAllPoints(); own:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
    p.buildByHand = own
    y = y - oh - SP.m
    -- where they come from, and how many the tree in use leaves out
    local dropped = s.droppedBuilds and s.droppedBuilds[v.class] or {}
    if #dropped > 0 then
      local words = ("%d %s from the guides %s not fit your talent tree and %s left out."):format(#dropped, plural(#dropped, "build"),
        #dropped == 1 and "does" or "do", #dropped == 1 and "is" or "are")
      y = y - U.Text(holder, 0, y, w, 11, "text.muted", words, true) - SP.s
    end
    p.buildsTotal = total
    holder.panoplyH = -y
    return holder.panoplyH
  end,
}

-------------------------------------------------------------------------------
-- Spells
-------------------------------------------------------------------------------
CP.SPELL_ICON = 18
CP.spellFilter = ""

-- the words of a row: "Serpent Sting Rank 2" and what it costs
local function rowName(r) return r.name .. ((r.rank and r.rank ~= "") and (" " .. r.rank) or "") end
-- All / Buy / Skip (CP.spellKind); a row "you can skip" is an optional or skipped one while the advice shows
CP.spellKind = "all"
local function skippable(r) return r.kind == "skip" or r.kind == "opt" end
local function matches(r)
  local f = (CP.spellFilter or ""):lower()
  if f ~= "" and not rowName(r):lower():find(f, 1, true) then return false end
  if CP.spellKind == "buy" then return not skippable(r) end
  if CP.spellKind == "skip" then return skippable(r) end
  return true
end
CP.SKIP_TAG = "you can skip this"
CP.SPELLS_FOOTER = "Spells, levels and prices: WoW Forever's trainer list, inside Panoply. Not yet compared with a real trainer window; when you open your trainer, Panoply uses the game's own list instead. 'You can skip this' is Panoply's advice for %s, with the reason on each line. Blue tags are plain facts from the list. Every spell stays listed; buying is up to you."
-- the next rank of each spell in the plan (a fact from the list): name -> { { n, level } }, by rank
function CP:RankFacts(sp)
  local by = {}
  for _, v in ipairs(sp and sp.visits or {}) do
    for _, r in ipairs(v.rows) do
      if r.n then by[r.name] = by[r.name] or {} table.insert(by[r.name], { n = r.n, level = r.level }) end
    end
  end
  for _, l in pairs(by) do table.sort(l, function(a, b) return a.n < b.n end) end
  self.rankFacts = by
  return by
end
-- "rank 3 at level 28" when the next rank of this row's spell comes 2 levels or fewer after it, else nil
function CP:RankFact(r)
  local l = r.n and self.rankFacts and self.rankFacts[r.name]
  for _, o in ipairs(l or {}) do
    if o.n > r.n then
      if o.level - r.level <= 2 then return ("rank %d at level %d"):format(o.n, o.level) end
      return nil
    end
  end
  return nil
end

-- The tab's data: { sp, total, head, trainers = { class = text, pet = text|nil, words = { blocks } } }
function CP:SpellsData()
  local s = ST()
  local sp = s:SpellPlan()
  local d = { sp = sp }
  d.head = ("Level %d to %d: %s"):format(sp.from, sp.to, s.Money(sp.buy.cost))
  d.words = self:TrainerBlocks(self:PlayerClass(), self:Experience(), C.IsForever())
  -- (the nearest trainer is found with the travel router: asked again at most every 30 seconds, not at every redraw)
  local now = C.GetTime and C.GetTime() or 0
  local tc = self.trainerCache
  if not tc or now - tc.at > 30 or now < tc.at then
    local ok, t = pcall(s.NearestTrainer, s)
    tc = { at = now, t = ok and t or nil }
    self.trainerCache = tc
  end
  d.trainer = tc.t
  local pets = self:PlayerClass() == "HUNTER" and Panoply.HunterPet or nil
  d.pet = pets and pets.KnowsPetTrainers and pets:KnowsPetTrainers() or false
  -- (the nearest pet trainer by name, as the class trainer is: asked with it, at most every 30 seconds)
  if d.pet and tc.pet == nil then
    local ok, t = pcall(function() return pets.NearestPetTrainer and pets:NearestPetTrainer() end)
    tc.pet = ok and type(t) == "table" and t or false
  end
  d.petTrainer = d.pet and tc.pet or nil
  return d
end

-- one spell, open: icon (the game's spell tooltip under the mouse), name and rank, cost; with the advice on, a row you can skip says so
-- with a gold tag and the reason on the row itself (never struck through, never hidden); a blue tag is a fact from the list
local function spellRow(holder, x, y, w, r, list)
  local ic = U.SpellIcon(holder, x, y, CP.SPELL_ICON, r.name, r.spell, nil, nil, r.icon)
  local _cw, _ch, cost = U.Word(holder, 0, y - 1, 12, "text.primary", ST().Money(r.cost), 120)
  cost:ClearAllPoints(); cost:SetPoint("TOPRIGHT", holder, "TOPLEFT", x + w, y - 1)
  if cost.SetJustifyH then cost:SetJustifyH("RIGHT") end
  local nx = x + CP.SPELL_ICON + SP.s
  local room = w - (nx - x) - 80
  local nw, nh, fs = U.Word(holder, nx, y - 1, 12, "text.primary", rowName(r), room)
  local tx, lineH = nx + nw + SP.s, max(CP.SPELL_ICON, nh)
  local tag, fact
  local skip = skippable(r) and not ST().AdviceHidden()
  local function chip(token, words)
    local c = Kit.StatusChip(holder, token, words)
    local cw, ch = c:Set(token, words)
    if tx + cw > nx + room then tx = nx lineH = lineH + ch + 2 end
    c:SetPoint("TOPLEFT", holder, "TOPLEFT", tx, y - (lineH > max(CP.SPELL_ICON, nh) and (lineH - ch) or 0))
    tx = tx + cw + SP.s
    return c
  end
  if skip then tag = chip("state.warn", CP.SKIP_TAG) tag.panoplyTag = CP.SKIP_TAG end
  local f = CP:RankFact(r)
  if f then fact = chip("accent.secondary", f) fact.panoplyFact = f end
  local rh = lineH
  local why
  if skip and r.why and r.why ~= "" then
    local wh
    wh, why = U.Text(holder, nx, y - lineH - 2, room, 11, "text.muted", r.why, true)
    rh = lineH + 2 + wh
  end
  list[#list + 1] = { row = r, icon = ic, name = fs, cost = cost, tag = tag, fact = fact, why = why }
  return rh + SP.xs
end

-- the words at the right of a visit's title: what the plan buys there (the number the Overview's "spells to buy now" gives), then
-- how many rows of the list are optional, so the count and the rows under it agree: "5 spells, 82s · 2 optional"
function CP:VisitSummary(v)
  local s = ST()
  local n = v.buy.n + (v.opt and v.opt.n or 0) + (v.skip and v.skip.n or 0)
  local cost = v.buy.cost + (v.opt and v.opt.cost or 0) + (v.skip and v.skip.cost or 0)
  if n == 0 then return "nothing to buy" end
  local words = ("%d %s, %s"):format(n, plural(n, "spell"), s.Money(cost))
  if n > v.buy.n and not s.AdviceHidden() then
    words = words .. (v.buy.n > 0 and (" \194\183 following the advice: %d %s, %s"):format(v.buy.n, plural(v.buy.n, "spell"), s.Money(v.buy.cost))
      or " \194\183 following the advice: nothing to buy")
  end
  return words
end

-- an open visit (Now, Next visit, or a later level that was clicked open)
local function openVisit(holder, x, y, w, title, v, list, extra)
  local y0 = y
  local tw, th = U.Word(holder, x, y, 13, "gold.title", title, w, true)
  local summary = CP:VisitSummary(v)
  local sw, sh, sfs = U.Word(holder, 0, y, 12, "text.muted", summary, w)
  sfs:ClearAllPoints()
  if tw + SP.m + sw <= w then
    sfs:SetPoint("TOPRIGHT", holder, "TOPLEFT", x + w, y)
  else
    -- (no room beside the title: under it, whole)
    sfs:SetPoint("TOPLEFT", holder, "TOPLEFT", x, y - th - 2)
    th = th + 2 + sh
  end
  local sums = holder.page.visitSummaries
  sums[#sums + 1] = { visit = v, text = summary, fs = sfs }
  y = y - th - SP.s
  -- the visit's spells sit on one card, a thin line between them (the kit's group of rows: UI/KitParts.lua)
  local L = Kit.LIST
  local cardTop = y
  local cx, cw = x + L.pad, w - 2 * L.pad
  y = y - L.padY
  local shown = 0
  for _, r in ipairs(v.rows) do
    if matches(r) then
      if shown > 0 then Kit.ListLine(holder, cx, y, cw) y = y - 1 end
      y = y - spellRow(holder, cx, y, cw, r, list)
      shown = shown + 1
    end
  end
  if shown == 0 then y = y - U.Text(holder, cx, y, cw, 12, "text.muted", #v.rows == 0 and "Nothing here." or "No spell here matches the search.", true) - SP.xs end
  Kit.ListBack(holder, x, cardTop, w, (cardTop - y) + L.padY)
  y = y - L.padY
  if extra then y = y - SP.s y = y - extra(y) end
  return y0 - y + SP.m
end

CP.TABS.spells = {
  Sig = function(v, w)
    if not stOn() then return "off" end
    local d = CP:SpellsData()
    v.spells = d
    local t = { d.head, tostring(d.trainer and d.trainer.name), tostring(d.pet), tostring(d.petTrainer and d.petTrainer.name), CP.spellFilter or "", tostring(d.sp.level),
      CP.spellKind or "all", tostring(ST().AdviceHidden()) }   -- not the gold: the tab never shows it, and a new copy was built on every coin
    for _, vis in ipairs(d.sp.visits) do
      t[#t + 1] = (vis.now and "N" or "V") .. vis.level .. (Kit.GetOpen("class", "spells/level" .. vis.level, false) and "o" or "c")
      for _, r in ipairs(vis.rows) do t[#t + 1] = r.kind .. r.name .. (r.rank or "") .. r.cost end
    end
    return table.concat(t, "|")
  end,
  Draw = function(p, holder, w, viewH, v)
    if not stOn() then return offMessage(holder, w) end
    if holder.drawn then return holder.panoplyH end
    holder.drawn = true
    local s = ST()
    local d = v.spells or CP:SpellsData()
    local sp = d.sp
    local list = {}
    p.spellRows, p.laterRows, p.visitSummaries = list, {}, {}
    local y = 0
    -- the header: the running total, and what the list follows
    CP:RankFacts(sp)
    local hdr = Kit.SectionHeader(holder, { title = d.head, help = s:PlanIntro(sp) .. "\n\n" .. s:PriceLine() .. (s.AdviceHidden() and "" or " The total follows the advice; every spell stays listed.") })
    y = y - hdr:Layout(0, y, w) - SP.s
    p.spellsHead = hdr
    if not sp.table then
      local h = U.Text(holder, 0, y, w, 12, "text.muted", s:NoListLine(), true)
      holder.panoplyH = -y + h + SP.s
      return holder.panoplyH
    end
    -- the trainers: the nearest class trainer, and the pet trainer for a Hunter, with buttons that point the way
    do
      local x = 0
      local name = d.trainer and d.trainer.name and ("Class trainer: %s"):format(d.trainer.name) or "Class trainer: the nearest one your map knows"
      local go = U.IconButton(holder, "Arrow", nil, 20, function() s:PointToTrainer() end, "Point me to my trainer",
        "Adds the nearest class trainer to your waypoints; the arrow follows it.")
      go:SetPoint("TOPLEFT", holder, "TOPLEFT", x, y)
      p.trainerGo = go
      x = x + 20 + SP.s
      local tipWords = {}
      for _, b in ipairs(d.words) do tipWords[#tipWords + 1] = (b.tag and (b.tag .. ": ") or "") .. b.text end
      local _link, lw = U.Link(holder, x, y - 2, name, max(60, floor(w * 0.55)), function() s:PointToTrainer() end, "Trainers",
        #tipWords > 0 and table.concat(tipWords, "\n\n") or "Any trainer of your class teaches the same spells.")
      x = x + lw + SP.l
      if d.pet then
        local pg = U.IconButton(holder, "Arrow", nil, 20, function() Panoply.HunterPet:GoToPetTrainer() end, "Point me to a pet trainer",
          "Adds the nearest pet trainer your map knows to your waypoints.")
        pg:SetPoint("TOPLEFT", holder, "TOPLEFT", x, y)
        local petName = d.petTrainer and d.petTrainer.name and ("Pet trainer: %s"):format(d.petTrainer.name) or "Pet trainer: the nearest one your map knows"
        p.petTrainerLink = U.Link(holder, x + 20 + SP.s, y - 2, petName, max(60, w - x - 20 - SP.s), function() Panoply.HunterPet:GoToPetTrainer() end, "Pet trainer",
          "Pet trainers teach your pet Growl, resistances and more.")
        p.petTrainerGo = pg
      end
      y = y - 22 - SP.s
    end
    -- the search
    local box = Skin.Input(holder, min(260, w), 24, "Search spells")
    box:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
    box:SetText(CP.spellFilter or "")
    if box.placeholder then if (CP.spellFilter or "") ~= "" then box.placeholder:Hide() else box.placeholder:Show() end end
    box:SetScript("OnEnterPressed", function(b) CP.spellFilter = b:GetText() or "" if b.ClearFocus then b:ClearFocus() end Menu:RefreshCurrent() end)
    box:SetScript("OnEscapePressed", function(b) CP.spellFilter = "" b:SetText("") if b.ClearFocus then b:ClearFocus() end Menu:RefreshCurrent() end)
    p.spellSearch = box
    -- All / Buy / Skip, with counts, and the advice switch
    do
      local all, skipN = 0, 0
      for _, vis in ipairs(sp.visits) do for _, r in ipairs(vis.rows) do all = all + 1 if skippable(r) then skipN = skipN + 1 end end end
      local adviceOn = not s.AdviceHidden()
      local kinds = { { "all", ("All %d"):format(all) } }
      if adviceOn then kinds[2] = { "buy", ("Buy %d"):format(all - skipN) } kinds[3] = { "skip", ("Skip %d"):format(skipN) } end
      if not adviceOn and CP.spellKind ~= "all" then CP.spellKind = "all" end
      local chips = {}
      for _, k in ipairs(kinds) do
        local tb = Skin.Tab(holder, k[2], 60, function() CP.spellKind = k[1] Menu:RefreshCurrent() end, k[2],
          k[1] == "all" and "Every spell the trainer has for you." or k[1] == "buy" and "The spells Panoply's advice says to buy." or "The spells Panoply's advice says you can skip, each with its reason.")
        tb:SetActive((CP.spellKind or "all") == k[1])
        tb.panoplyPicker, tb.panoplyKind = true, k[1]
        Skin.FitButton(tb, 50, 120)
        chips[#chips + 1] = tb
      end
      local bx = min(260, w) + SP.m
      local fits = bx + 3 * 90 + 200 <= w
      local cy = fits and y or (y - 24 - SP.s)
      local cbh = Skin.FlowButtons(holder, chips, fits and bx or 0, cy, w - (fits and bx or 0) - 190, SP.s, 50)
      local cb = Skin.Check(holder, "Show Panoply's advice", { get = function() return not s.AdviceHidden() end,
        set = function(v) s:SetAdviceShown(v) end }, function() Menu:RefreshCurrent() end,
        "On: a spell you can skip says so, with the reason on its row. Off: the plain list. Every spell stays listed either way.")
      local cw = cb:FitLabel(170)
      cb:SetPoint("TOPLEFT", holder, "TOPLEFT", w - cw, cy - 3)
      p.spellKinds, p.adviceCheck = chips, cb
      y = (fits and y or cy) - max(24, cbh) - SP.m
    end
    -- Now
    local nowV = sp.now
    local function pointMe(yy)
      local b = Skin.Button(holder, "Point me to my trainer", 160, 24, function() s:PointToTrainer() end, "Point me to my trainer",
        "Adds the nearest class trainer to your waypoints; the arrow follows it.")
      Skin.FitButton(b, 140, 220)
      b:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, yy)
      p.pointMe = b
      return b:GetHeight() + SP.xs
    end
    if nowV and nowV.buy.n > 0 then
      y = y - openVisit(holder, 0, y, w, "Now", nowV, list, pointMe)
    else
      local h = U.Text(holder, 0, y, w, 13, "gold.title", "Now", false, true)
      y = y - h - SP.xs
      y = y - U.Text(holder, 0, y, w, 12, "text.muted", "Nothing to buy now.", true) - SP.m
    end
    -- Next visit
    if sp.next then
      y = y - openVisit(holder, 0, y, w, ("Next visit: level %d"):format(sp.next.level), sp.next, list)
    end
    -- Later levels: one compact row each, with the spell icons inline; a click opens it
    local later = {}
    for _, vis in ipairs(sp.visits) do if not vis.now and vis ~= sp.next then later[#later + 1] = vis end end
    if #later > 0 then
      local h = U.Text(holder, 0, y, w, 13, "gold.title", "Later levels", false, true)
      y = y - h - SP.s
      -- the later levels are one card, a thin line between them (the kit's group of rows)
      local L = Kit.LIST
      local laterTop, laterRows = y, 0
      local w0 = w
      local w = w0 - 2 * L.pad
      y = y - L.padY
      for _, vis in ipairs(later) do
        local id = "spells/level" .. vis.level
        -- (a search opens every level that has a spell it found, so the names show)
        local open = Kit.GetOpen("class", id, false) or (CP.spellFilter or "") ~= ""
        local any = false
        for _, r in ipairs(vis.rows) do if matches(r) then any = true break end end
        if any or (CP.spellFilter or "") == "" then
          if laterRows > 0 then Kit.ListLine(holder, L.pad, y, w) y = y - 3 end
          laterRows = laterRows + 1
          local rowB = CreateFrame("Button", nil, holder)
          rowB.panoplyGapOK = true
          rowB:SetPoint("TOPLEFT", holder, "TOPLEFT", L.pad, y)
          local label = ("Level %d \194\183 %s"):format(vis.level, CP:VisitSummary(vis))
          local lw, lh = U.Word(rowB, 0, -2, 12, "text.primary", label, floor(w * 0.5), true)
          local ix = max(110, lw + SP.m)
          local icons = {}
          local perRow = max(1, floor((w - ix) / (CP.SPELL_ICON + 3)))
          local n = 0
          for _, r in ipairs(vis.rows) do
            if matches(r) then
              local col, line = n % perRow, floor(n / perRow)
              -- each icon: the spell's own picture and the game's tooltip for that spell under the mouse
              local t = U.SpellIcon(rowB, ix + col * (CP.SPELL_ICON + 3), -line * (CP.SPELL_ICON + 3), CP.SPELL_ICON, r.name, r.spell, nil, nil, r.icon)
              t.panoplySkip = (skippable(r) and not s.AdviceHidden()) or nil
              icons[#icons + 1] = t
              n = n + 1
            end
          end
          local lines = max(1, ceil(n / perRow))
          local rh = max(lh + 4, lines * (CP.SPELL_ICON + 3))
          rowB:SetSize(w, rh)
          local names = {}
          for _, r in ipairs(vis.rows) do names[#names + 1] = rowName(r) .. ((skippable(r) and not s.AdviceHidden()) and (" (" .. CP.SKIP_TAG .. ")") or "") end
          Skin.Tooltip(rowB, ("Level %d"):format(vis.level), table.concat(names, "\n") .. "\n\nClick to " .. (open and "close" or "show names and costs") .. ".")
          rowB:SetScript("OnEnter", function(self) if self.panoplyShowTip then self.panoplyShowTip() end end)
          rowB:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
          rowB:SetScript("OnClick", function() Kit.SetOpen("class", id, not open) Menu:RefreshCurrent() end)
          p.laterRows[#p.laterRows + 1] = { visit = vis, button = rowB, icons = icons, open = open }
          y = y - rh - SP.xs
          if open then
            for _, r in ipairs(vis.rows) do
              if matches(r) then y = y - spellRow(holder, L.pad + 22, y, w - 22, r, list) end
            end
            y = y - SP.s
          end
        end
      end
      if laterRows > 0 then
        Kit.ListBack(holder, 0, laterTop, w0, (laterTop - y) + L.padY)
        y = y - L.padY
      end
    end
    -- where the list and the advice come from
    do
      local specName
      local okA, spec = pcall(s.AdviceSpec, s, sp.plan)
      local names = CP:SpecNames(CP:PlayerClass())
      specName = okA and spec and names[spec] or "your class"
      y = y - SP.s
      local fh, ffs = U.Text(holder, 0, y, w, 11, "text.muted", CP.SPELLS_FOOTER:format(specName), true)
      p.spellsFooter = ffs
      y = y - fh - SP.s
    end
    holder.panoplyH = -y + SP.s
    return holder.panoplyH
  end,
}

-------------------------------------------------------------------------------
-- Gear
-------------------------------------------------------------------------------
CP.GEAR_ROWS = 12           -- the ranked list's rows across every slot (a selected slot lists all of its own)
CP.GEAR_LIST_MIN_W = 340    -- the least width of that list beside the slot grid (Wide band) before the grid takes a third column
CP.gearSlot = nil

-- the grid of the Gear tab: the gear engine's best per slot for this character, up to five levels ahead (At Your Level's model, the
-- Class page's slice: Panoply.ClassGear:Filter)
function CP:GearGrid()
  local AL = Panoply.AtLevel
  if not (AL and AL.Grid and Panoply.Gear) then return nil end
  local ctx = Panoply.Gear:GetContext()
  local CG = Panoply.ClassGear
  local filter = CG and CG.Filter and CG:Filter(ctx) or { maxLevel = (ctx and ctx.level or 1) + 5, includeLocked = true }
  return AL:Grid(nil, nil, { filter = filter })
end

-- the ranked next upgrades: every slot's candidates that beat what is worn, best first (one slot when key is given)
function CP:GearList(g, key)
  local out = {}
  for _, c in ipairs(g and g.cells or {}) do
    if not key or c.key == key then
      for _, cand in ipairs(c.list) do out[#out + 1] = { cell = c, cand = cand } end
    end
  end
  table.sort(out, function(a, b)
    if (a.cand.locked and true or false) ~= (b.cand.locked and true or false) then return not a.cand.locked end
    if (a.cand.delta or 0) ~= (b.cand.delta or 0) then return (a.cand.delta or 0) > (b.cand.delta or 0) end
    return (a.cand.name or "") < (b.cand.name or "")
  end)
  if not key then while #out > CP.GEAR_ROWS do table.remove(out) end end
  return out
end

-- the second line of a row of the list: "Ranged · Wailing Caverns: Lord Serpentis (25%) · Level 19". The level is left out when
-- the item has none or the game has not said it yet (a quest reward's source already gives the quest's level): never "Level 0"
function CP:GearRowLine(cell, cand)
  local line = ("%s \194\183 %s"):format(cell.label or cell.key, Panoply.Gear.SourceText(cand.source))
  local req = tonumber(cand.requiredLevel) or 0
  if req > 0 then line = line .. (" \194\183 Level %d"):format(req) end
  return line
end

function CP:SelectGearSlot(key)
  if CP.gearSlot == key then CP.gearSlot = nil else CP.gearSlot = key end
  if Panoply.History then Panoply.History:Note("slot") end
  Menu:RefreshCurrent()
end
Kit.OnReset("class", function() CP.gearSlot = nil end)

CP.GEAR_HELP = "What you wear, scored with the leveling stat weights of your plan's talent tree at your level, and the best upgrade for each slot from quests, dungeons, vendors, the auction house and crafting, up to five levels ahead. The line under the heading says where the weights come from. The same gear engine ranks At your level, Muster and the auction house. Scores are a guide: items with an effect are scored on their plain stats."

CP.TABS.gear = {
  Sig = function(v, w)
    local g = CP:GearGrid()
    v.grid = g
    if not g then return "none" end
    local t = { tostring(CP.gearSlot), tostring(g.weighedFor), tostring(g.noWeights), tostring(g.working), v.band,
      tostring(g.best and (g.best.weightsLine or g.best.weightsOff)) }
    for _, c in ipairs(g.cells) do
      local up = c.now or c.soon
      t[#t + 1] = table.concat({ c.key, tostring(c.state), tostring(c.worn and (c.worn.link or c.worn.id)), up and tostring(up.itemID) or "", up and tostring(up.delta) or "", #c.list }, ":")
    end
    return table.concat(t, "|")
  end,
  Draw = function(p, holder, w, viewH, v)
    if holder.drawn then return holder.panoplyH end
    holder.drawn = true
    local g = v.grid
    local y = 0
    local hdr = Kit.SectionHeader(holder, { title = "Gear", help = CP.GEAR_HELP })
    y = y - hdr:Layout(0, y, w) - SP.s
    if not g then
      local h = U.Text(holder, 0, y, w, 12, "text.muted", "The gear engine is not in this build.", true)
      holder.panoplyH = -y + h + SP.s
      return holder.panoplyH
    end
    -- "Weighed for Beast Mastery leveling": the plan's name opens Talents
    if g.weighedFor then
      local link = U.Link(holder, 0, y, g.weighedFor, w, function() CP:GoTab("talents") end, g.weighedFor, "Opens the Talents tab: the plan these weights come from.")
      p.weighedLink = link
      y = y - (link:GetHeight() or 14) - SP.s
    end
    -- where the numbers come from, said where the scores show ("Weights: ... level band 40-49"; the gear engine's line)
    p.weightsLine = nil
    local src = g.best and g.best.weightsLine
    if src and not g.noWeights then
      local sh, sfs = U.Text(holder, 0, y, w, 11, "text.muted", src .. ".", true)
      p.weightsLine = sfs
      y = y - sh - SP.s
    end
    -- The build the weights come from, on the shared build card
    p.gearBuildCard = nil
    local build = stOn() and ST():FollowedBuild() or nil
    if build and build.source == "public" then
      local card = ST():BuildCard(holder, { mode = "line", actions = { "change" } })
      card:Set(ST():BuildFacts(build))
      local ch = card:Fit(min(w, 640))
      card:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, y)
      p.gearBuildCard = card
      y = y - ch - SP.m
    end
    if g.noWeights or not g.best then
      -- no weights, no number: the gear engine's own words for why (the leveling weights did not load, or have none for this class)
      local h = U.Text(holder, 0, y, w, 12, "text.muted", (g.best and g.best.weightsOff) or "There are no stat weights for this class and plan yet, so nothing is ranked.", true)
      holder.panoplyH = -y + h + SP.s
      return holder.panoplyH
    end
    local wide = v.band == "wide"
    local gap = SP.l + SP.s
    local gw = wide and floor((w - gap) * 0.45) or w
    -- (three tiles across when the list beside them keeps its room: with two, the last slot, Ranged, sat under the window's edge)
    if wide then
      local three = 3 * Kit.SLOT_TILE.minW + 2 * Kit.SLOT_TILE.gap
      if gw < three and w - gap - three >= CP.GEAR_LIST_MIN_W then gw = three end
    end
    local lx = wide and (gw + gap) or 0
    local lw = wide and (w - gap - gw) or w
    -- the grid
    local cells = {}
    for _, c in ipairs(g.cells) do cells[#cells + 1] = Panoply.AtLevel.CellView(c, g.mine) end
    local grid = Kit.SlotGrid(holder, { onSelect = function(key) CP:SelectGearSlot(key) end, accent = Kit.ClassColor(v.class) })
    grid:Set(cells)
    grid:Select(CP.gearSlot)
    local cols = v.band == "narrow" and 2 or (wide and Kit.SlotGridColumns(gw, 3) or Kit.SlotGridColumns(gw, 4))
    local gh = grid:Layout(0, y, gw, cols)
    p.gearGrid, p.gearCells = grid, cells
    local ly = wide and y or (y - gh - SP.l)
    -- the ranked list
    local key = CP.gearSlot
    local rows = CP:GearList(g, key)
    local title = key and ("%s: %d %s"):format(((g.best and g.best[key] and g.best[key].label) or key), #rows, plural(#rows, "upgrade")) or "Next upgrades"
    local th = U.Text(holder, lx, ly, lw - (key and 26 or 0), 13, "gold.title", title, false, true)
    if key then
      local close = Skin.IconButton(holder, "Close", 18, function() CP:SelectGearSlot(key) end, "Every slot", "Lists the upgrades for every slot again.")
      close:SetPoint("TOPLEFT", holder, "TOPLEFT", lx + lw - 18, ly)
      p.gearClose = close
    end
    ly = ly - th - SP.s
    p.gearRows = {}
    if #rows == 0 then
      ly = ly - U.Text(holder, lx, ly, lw, 12, "text.muted", key and "Nothing up to five levels ahead beats what you wear here." or "Nothing up to five levels ahead beats what you wear.", true) - SP.s
    end
    for _, it in ipairs(rows) do
      local c = it.cand
      local ic = U.ItemIcon(holder, lx, ly, 20, c.link or c.itemID, c.locked)
      local chip = Kit.StatusChip(holder, c.locked and "soon" or "now", c.locked and (c.lockReason or "Later") or Panoply.Gear.DeltaText(c.delta))
      local nx = lx + 20 + SP.s
      local room = max(40, lx + lw - nx - chip:GetWidth() - SP.s)
      local nw, nh, nfs = U.Word(holder, nx, ly - 2, 12, "text.primary", Panoply.AtLevel.ItemName(c), room, true)
      chip:SetPoint("TOPLEFT", holder, "TOPLEFT", nx + nw + SP.s, ly - 2)
      local line = CP:GearRowLine(it.cell, c)
      local sh = U.Text(holder, nx, ly - max(20, nh + 4), max(40, lx + lw - nx), 11, "text.muted", line, true)
      p.gearRows[#p.gearRows + 1] = { cand = c, cell = it.cell, icon = ic, name = nfs, chip = chip }
      ly = ly - max(20, nh + 4) - sh - SP.s
    end
    local bottom = min(y - gh, ly)
    holder.panoplyH = -bottom + SP.s
    return holder.panoplyH
  end,
}

-- the gear engine finished a long list, or the game named items: the Gear tab (and the Overview's gear row) follow it
Panoply:Listen("GEAR_CHANGED", function(ctxKey, what)
  if (what == "done" or (what == "changed" and (ctxKey == nil or ctxKey == "player"))) and Menu.current == "class" and Menu.frame and Menu.frame:IsShown()
    and (CP.topic == "gear" or CP.topic == "overview") and not C.InCombat() then
    Menu:RefreshCurrent()
  end
end)
