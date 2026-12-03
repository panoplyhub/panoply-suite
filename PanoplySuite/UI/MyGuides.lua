-- The My guides list and the Build a guide page. Own code.
-- Both are views of the one window that are not in its left list: they open
-- from the Guide menu (UI/GuideParts.lua, "My guides..." and "Build a guide...") and from each other. Everything they change is
-- Engine/MyGuides.lua's; this file only draws and passes clicks on.
--
-- No frame is made in combat: the pages are built the first time they open, and a first open in a fight waits for it to end. Every
-- card, row and line is made when the page is built (pools), so a refresh in a fight makes nothing. Save and Follow wait for the
-- fight to end and say so (Engine/MyGuides.lua, Engine/UserRoute.lua).
local ADDON, Panoply = ...
local Menu, Skin, C, Cat = Panoply.Menu, Panoply.Skin, Panoply.Compat, Panoply.Catalog
local SP, TH = Skin.SP, Skin.TextHeight
local MG, UR = Panoply.MyGuides, Panoply.UserRoute
local Page = {}
Panoply.MyGuidesPage = Page

Page.LIST, Page.BUILD = "myguides", "buildguide"
Page.LIST_BODY, Page.BUILD_BODY = "MyGuides", "BuildGuide"
Page.LIST_PAGE = 8          -- guides shown at once on My guides (Earlier / Later for more)
Page.STEP_PAGE = 8          -- steps shown at once on Build a guide
Page.CHECK_LINES = 6        -- route check problems listed (then "and N more")
-- Byo-guide fix pass: a hand-in has the quest scroll, as in the guide window's goal rows (UI/MainFrame.lua UI.GOAL_ICON):
-- the turn-in pictures are question marks. Quest pictures are the game's icons in both icon styles (opts.item).
Page.ICON = { accept = "Accept", ["do"] = "Kill", turnin = "Leveling", ["goto"] = "Travel" }
Page.COMBAT_OPEN = "The %s page opens when combat ends."

-- the two views (Catalog.lua Cat.VIEWS: pages with a view of their own that are not in the left list)
Cat.VIEWS[Page.LIST] = { key = Page.LIST, label = "My guides", body = Page.LIST_BODY, icon = "Leveling", parent = "guide",
  text = "Your own guides: follow one, edit it, copy it or delete it. Any character on this account can follow them." }
Cat.VIEWS[Page.BUILD] = { key = Page.BUILD, label = "Build a guide", body = Page.BUILD_BODY, icon = "Leveling", parent = "guide",
  text = "Make a guide of your own from your quests, from nothing, or by recording as you play. Then name it and save it." }

local function refresh(key) if Menu.frame and Menu.frame:IsShown() and Menu.current == key and not Menu.batching then Menu:RefreshCurrent() end end
local function say(ok, why) if not ok and why then Panoply:Print(why) end return ok end

-- a first open in a fight waits (its frames are made when it opens)
local function open(key, body, label)
  if C.InCombat() and not Menu.pages[body] then
    Panoply.Kit.Defer("myguides/open/" .. key, function() Menu:Open(key) end)
    Panoply:Print(Page.COMBAT_OPEN:format(label))
    return false
  end
  Menu:Open(key)
  return true
end
function Page:OpenList() return open(Page.LIST, Page.LIST_BODY, "My guides") end
function Page:OpenBuilder(gid)
  local d = MG:Draft()
  if gid and d and d.dirty and #d.steps > 0 and d.id ~= gid then
    -- (steps being built and not saved: asked first, on the page, before they are replaced)
    Page.askStart = "edit:" .. gid
    return open(Page.BUILD, Page.BUILD_BODY, "Build a guide")
  end
  if gid then
    if not say(MG:EditDraft(gid)) then return false end
  elseif not MG:Draft() then
    MG:NewDraft("quests")   -- Start from my quests is the one chosen to begin with
  end
  Page.asking, Page.checked, Page.saved, Page.stepFrom, Page.askStart = nil, nil, nil, 1, nil
  return open(Page.BUILD, Page.BUILD_BODY, "Build a guide")
end

local function show(b, on, label)
  b.panoplyFlowSkip = (not on) or nil
  if on then b:Show() else b:Hide() end
  if on and label then b.label:SetText(label) end
end

local function setLines(card, lines)
  for i = 1, math.max(#lines, #card.lines) do card:Line(i):SetText(lines[i] or "") end
end

local function fullCard(p, id, title, key)
  local c = Menu.NewCard(p, { page = key, id = id, title = title })
  c.full = true
  for i = 1, Page.CHECK_LINES + 5 do c:Line(i) end   -- made now, so a refresh in a fight makes no line
  return c
end

-- a text box without the search glyph (a note, a name)
local function box(parent, w, placeholder)
  local b = Skin.Input(parent, w, 26, placeholder)
  if b.icon then b.icon:Hide() end
  if b.SetTextInsets then b:SetTextInsets(8, 6, 0, 0) end
  if b.placeholder then b.placeholder:ClearAllPoints() b.placeholder:SetPoint("LEFT", b, "LEFT", 8, 0) end
  local function ph() if b.placeholder then if (b:GetText() or "") == "" and not b.panoplyFocus then b.placeholder:Show() else b.placeholder:Hide() end end end
  b.panoplyPlaceholder = ph
  local gained, lost = b:GetScript("OnEditFocusGained"), b:GetScript("OnEditFocusLost")
  b:SetScript("OnEditFocusGained", function(self, ...) self.panoplyFocus = true ph() if gained then gained(self, ...) end end)
  b:SetScript("OnEditFocusLost", function(self, ...)
    self.panoplyFocus = nil ph()
    if lost then lost(self, ...) end
    if self.panoplyCommit then self.panoplyCommit(self:GetText() or "") end
  end)
  b:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  b:SetScript("OnTextChanged", function() ph() end)
  return b
end
Page.Box = box

local function setBox(b, text)
  if b.panoplyFocus then return end
  if (b:GetText() or "") ~= (text or "") then b:SetText(text or "") end
  b.panoplyPlaceholder()
end

-------------------------------------------------------------------------------
-- My guides
-------------------------------------------------------------------------------
local function guideCard(p)
  local c = Menu.NewCard(p)
  c.label:SetText("MY GUIDE")
  c:Line(1) c:Line(2)
  c.follow = c:Button("Follow", 100, "Follow", "Follow this guide. The leveling guide keeps your place in it.", function() Page:Follow(c.gid) end)
  c.edit = c:Button("Edit", 80, "Edit", "Change this guide's steps, notes and name.", function() Page:OpenBuilder(c.gid) end)
  c.dup = c:Button("Duplicate", 110, "Duplicate", "Make a copy of this guide to change.", function()
    local ok, id, title = MG:Duplicate(c.gid)
    if ok then Panoply:Print(("Copied as %s."):format(title)) else say(ok, id) end
    refresh(Page.LIST)
  end)
  c.del = c:Button("Delete", 90, "Delete", "Takes this guide off your list. You are asked first.", function() Page.askDelete = c.gid refresh(Page.LIST) end)
  c.yes = c:Button("Yes, delete", 110, "Yes, delete", "Deletes this guide for every character on this account.", function()
    Page.askDelete = nil
    local ok, why = MG:Delete(c.gid)
    if ok then Panoply:Print(("Deleted your guide %s."):format(why)) else say(ok, why) end
    refresh(Page.LIST)
  end)
  c.yes.panoplyDanger = true; c.yes:Paint("up")
  c.no = c:Button("Keep it", 90, "Keep it", "Changes nothing.", function() Page.askDelete = nil refresh(Page.LIST) end)
  return c
end

function Page:Follow(gid)
  local ok, why = UR:FollowMine(gid)
  if ok and why ~= "after_combat" then
    local rec = MG:Get(gid)
    Panoply:Print(("Your guide is now: %s."):format(rec and rec.title or "your guide"))
  end
  say(ok, why)
  refresh(Page.LIST)
  return ok
end

function Page.ListView()
  local list = MG:List()
  return { guides = list, empty = #list == 0, following = MG:FollowedId() }
end

Menu:RegisterTab(Page.LIST_BODY, function(p)
  local top = fullCard(p, "top", "Your guides", Page.LIST)
  top.build = top:Button("Build a guide", 130, "Build a guide", "Make a new guide of your own (a guide you were building is kept there).", function() Page:OpenBuilder() end)
  top.back = top:Button("Back to the Guide", 150, "Back to the Guide", "The Guide page.", function() Menu:Open("guide") end)
  top.earlier = top:Button("Earlier guides", 130, "Earlier guides", "The guides above these on your list.", function()
    Page.listFrom = math.max(1, (Page.listFrom or 1) - Page.LIST_PAGE) refresh(Page.LIST) end)
  top.later = top:Button("More guides", 130, "More guides", "The next guides on your list.", function()
    Page.listFrom = (Page.listFrom or 1) + Page.LIST_PAGE refresh(Page.LIST) end)
  p.top = top
  p.guideCards = {}
  for i = 1, Page.LIST_PAGE do p.guideCards[i] = guideCard(p) p.guideCards[i]:Hide() end
  p.cards = { top }
  function p:Layout() return Menu.LayoutCards(self, self.cards) + SP.s end
end, function(p)
  local v = Page.ListView()
  Page.view = v
  local n = #v.guides
  local from = math.max(1, math.min(Page.listFrom or 1, math.max(1, n - Page.LIST_PAGE + 1)))
  Page.listFrom = from
  local top = p.top
  local lines
  if v.empty then
    top.big:SetText("No guide of your own yet")
    lines = { "Build one with Build a guide, or choose Guide: From my quests and use Your quests, Save as my guide.",
              "Guides you build in the companion app come here after you log in or reload." }
  else
    top.big:SetText(n == 1 and "1 guide" or ("%d guides"):format(n))
    local last = math.min(n, from + Page.LIST_PAGE - 1)
    lines = { "Any character on this account can follow them. Each character keeps its own place in each guide." }
    if n > Page.LIST_PAGE then lines[2] = ("Showing %d to %d of %d."):format(from, last, n) end
  end
  setLines(top, lines)
  show(top.earlier, from > 1)
  show(top.later, from + Page.LIST_PAGE <= n)
  local cards = { top }
  for i = 1, Page.LIST_PAGE do
    local c = p.guideCards[i]
    local g = v.guides[from + i - 1]
    if g then
      c:Show()
      c.full = true
      c.gid = g.id
      c.big:SetText(g.title .. (g.followed and "  (you follow this one)" or ""))
      local asking = Page.askDelete == g.id
      if asking then
        setLines(c, { ("Delete %s? It is deleted for every character on this account."):format(g.title), "" })
      else
        setLines(c, { MG.ListLine(g), "" })
      end
      show(c.follow, not asking and not g.followed)
      show(c.edit, not asking)
      show(c.dup, not asking)
      show(c.del, not asking)
      show(c.yes, asking)
      show(c.no, asking)
      cards[#cards + 1] = c
    else
      c:Hide()
    end
  end
  p.cards = cards
end, { scroll = true })

-------------------------------------------------------------------------------
-- Build a guide: a step card
-------------------------------------------------------------------------------
local function stepCard(p)
  local c = Skin.Card(p)
  c.panoplyGapOK = true
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.icon:SetSize(18, 18)
  c.num = Skin.Label(c, 10, Skin.colors.gold)
  c.big = Skin.Heading(c, 14)
  c.dot = c:CreateTexture(nil, "ARTWORK")
  c.dot:SetSize(8, 8)
  c.dot:SetColorTexture(1, 1, 1, 1)
  c.where = Skin.Ink(c, 12, Skin.colors.inkSoft)
  c.spot = Skin.Ink(c, 12, Skin.colors.warn)
  c.note = box(c, 200, "Add a note to this step")
  c.note.panoplyCommit = function(text) if c.index then MG:SetNote(c.index, text) end end
  c.buttons = {}
  local function btn(label, w, tip, body, fn)
    local b = Skin.Button(c, label, w, 26, fn, tip, body)
    c.buttons[#c.buttons + 1] = b
    return b
  end
  c.up = btn("Move up", 90, "Move up", "Moves this step one place earlier.", function() say(MG:Move(c.index, -1)) refresh(Page.BUILD) end)
  c.down = btn("Move down", 100, "Move down", "Moves this step one place later.", function() say(MG:Move(c.index, 1)) refresh(Page.BUILD) end)
  c.hand = btn("Hand in here", 110, "Hand in here", "Puts this quest's hand-in step right after this one (it is added when the guide has none).",
    function() say(MG:HandInHere(c.index)) refresh(Page.BUILD) end)
  c.remove = btn("Remove", 90, "Remove", "Takes this step out of the guide.", function() say(MG:Remove(c.index)) refresh(Page.BUILD) end)
  function c:Fill(i, view)
    self.index = i
    Skin.SetIcon(self.icon, Page.ICON[view.kind] or "Travel", { item = true })
    self.num:SetText(("STEP %d"):format(i))
    self.big:SetText(view.verb .. " " .. view.name)
    local parts = {}
    if view.zone then parts[#parts + 1] = view.zone end
    if view.level then parts[#parts + 1] = ("Level %d"):format(view.level) end
    self.where:SetText(table.concat(parts, " \194\183 "))
    self.spot:SetText(view.noSpot and MG.NO_SPOT_LINE or "")
    self.hasDot = view.color ~= nil
    if view.color then
      local col = Panoply.Difficulty.COLORS[view.color] or { 1, 1, 1 }
      self.dot:SetColorTexture(col[1], col[2], col[3], 1)
    end
    setBox(self.note, view.note or "")
    show(self.hand, view.kind == "accept" or view.kind == "do")
  end
  function c:Layout(w)
    self:SetWidth(w)
    local pad, inner = 12, w - 24
    local y = -10
    self.icon:ClearAllPoints(); self.icon:SetPoint("TOPLEFT", self, "TOPLEFT", pad, y)
    self.num:ClearAllPoints(); self.num:SetPoint("TOPLEFT", self, "TOPLEFT", pad + 18 + SP.s, y - 2); self.num:SetWidth(inner - 18 - SP.s)
    y = y - math.max(18, TH(self.num, inner - 18 - SP.s)) - SP.xs
    self.big:ClearAllPoints(); self.big:SetPoint("TOPLEFT", self, "TOPLEFT", pad, y); self.big:SetWidth(inner)
    y = y - TH(self.big, inner) - SP.xs
    local tx = pad
    if self.hasDot and (self.where:GetText() or "") ~= "" then
      self.dot:ClearAllPoints(); self.dot:SetPoint("TOPLEFT", self, "TOPLEFT", pad, y - 4); self.dot:Show()
      tx = pad + 8 + SP.s
    else self.dot:Hide() end
    if (self.where:GetText() or "") ~= "" then
      self.where:ClearAllPoints(); self.where:SetPoint("TOPLEFT", self, "TOPLEFT", tx, y); self.where:SetWidth(inner - (tx - pad))
      y = y - TH(self.where, inner - (tx - pad)) - SP.xs
      self.where:Show()
    else self.where:Hide() end
    if (self.spot:GetText() or "") ~= "" then
      self.spot:ClearAllPoints(); self.spot:SetPoint("TOPLEFT", self, "TOPLEFT", pad, y); self.spot:SetWidth(inner)
      y = y - TH(self.spot, inner) - SP.xs
      self.spot:Show()
    else self.spot:Hide() end
    y = y - SP.xs
    self.note:ClearAllPoints(); self.note:SetPoint("TOPLEFT", self, "TOPLEFT", pad, y); self.note:SetWidth(inner)
    y = y - 26 - SP.s
    local bh = Skin.FlowButtons(self, self.buttons, pad, y, inner, SP.s, 80)
    y = y - bh - SP.m
    self:SetHeight(-y)
    return -y
  end
  return c
end

-- the last line of the route check: the problems, then what to do
MG.NO_SPOT_LINE = "No map spot: the quest log will show it."

function Page.BuildView()
  local d = MG:Draft()
  local v = { draft = d, steps = {}, n = d and #d.steps or 0 }
  if not d then return v end
  local from
  for i, s in ipairs(d.steps) do
    local sv = MG.StepView(s, from)
    if sv.spot then from = sv.spot end
    v.steps[i] = sv
  end
  v.recording, v.paused = d.recording == true, d.paused == true
  return v
end

local function startLabel(d, start)
  local names = { quests = "Start from my quests (recommended)", empty = "Start empty", record = "Record while I play" }
  return names[start]
end

function Page:Start(start)
  local d = MG:Draft()
  local edit = type(start) == "string" and start:match("^edit:(.+)$")
  if edit then
    Page.askStart = nil
    say(MG:EditDraft(edit))
    Page.checked, Page.saved, Page.stepFrom = nil, nil, 1
    refresh(Page.BUILD)
    return true
  end
  if d and #d.steps > 0 and Page.askStart ~= start then
    Page.askStart = start
    refresh(Page.BUILD)
    return false
  end
  Page.askStart = nil
  local ok, why = MG:NewDraft(start)
  Page.checked, Page.saved, Page.stepFrom = nil, nil, 1
  say(ok, why)
  refresh(Page.BUILD)
  return ok
end

-- Save: the route check first; with problems the player sees them and may save anyway
function Page:Save(anyway)
  local d = MG:Draft()
  if not d then return false end
  if Page.titleBox then MG:SetTitle(Page.titleBox:GetText() or "") end
  if not anyway then
    local problems = MG.RouteCheck(d.steps)
    if #problems > 0 then
      Page.checked = problems
      refresh(Page.BUILD)
      return false, "check"
    end
  end
  Page.checked = nil
  local ok, gid = MG:Save()
  if ok and gid ~= "after_combat" then Page.saved = gid end
  say(ok, gid)
  refresh(Page.BUILD)
  return ok, gid
end

-- the Add menu
function Page.AddItems(owner)
  local items = {
    { text = "A quest from my log...", tip = "A quest you have now: worked on and handed in (only handed in when it is ready).",
      func = function() C.After(0, function() Page.LogMenu(owner) end) end },
    { text = "A quest by name...", tip = "Type part of a quest's name, then pick it: picked up, worked on and handed in.",
      func = function() Page.searching = true refresh(Page.BUILD) end },
    { text = "My position (go here)", tip = "A step that takes you to where you stand now.",
      func = function() say(MG:AddHere()) refresh(Page.BUILD) end },
  }
  return items
end

function Page.LogMenu(owner)
  local items = {}
  for _, q in ipairs(C.IterQuestLog()) do
    local id = tonumber(C.Readable(q.questID))
    if id and id > 0 and #items < 25 then
      local name = UR.QuestName(id, q.title)
      items[#items + 1] = { text = name, tip = "Adds this quest's steps at the end.", func = function() say(MG:AddLogQuest(id)) refresh(Page.BUILD) end }
    end
  end
  if #items == 0 then items[1] = { header = "YOUR QUEST LOG IS EMPTY" } end
  return Skin.Menu(owner, items, { width = 280 })
end

Menu:RegisterTab(Page.BUILD_BODY, function(p)
  -- how to start
  local st = fullCard(p, "start", "How to start", Page.BUILD)
  st.quests = st:Button("Start from my quests (recommended)", 260, "Start from my quests", "The quests in your log, in the From my quests order. Then change it as you like.",
    function() Page:Start("quests") end)
  st.empty = st:Button("Start empty", 120, "Start empty", "No steps: add them one by one.", function() Page:Start("empty") end)
  st.record = st:Button("Record while I play", 170, "Record while I play", "Steps are added as you pick up, finish and hand in quests, and when you enter a new zone.",
    function() Page:Start("record") end)
  st.pause = st:Button("Pause recording", 150, "Pause recording", "Nothing is added until you go on.", function() say(MG:Pause(not MG.draft.paused)) refresh(Page.BUILD) end)
  st.stop = st:Button("Stop recording", 140, "Stop recording", "Keeps the steps recorded so far.", function() say(MG:SetRecording(false)) refresh(Page.BUILD) end)
  st.yes = st:Button("Yes, start again", 140, "Yes, start again", "Replaces the steps below.", function() Page:Start(Page.askStart) end)
  st.yes.panoplyDanger = true; st.yes:Paint("up")
  st.no = st:Button("Keep my steps", 130, "Keep my steps", "Changes nothing.", function() Page.askStart = nil refresh(Page.BUILD) end)
  -- the steps
  local sc = fullCard(p, "steps", "Steps", Page.BUILD)
  sc.add = sc:Button("Add", 90, "Add a step", "A quest from your log, a quest by name, or your position.", function() Skin.Menu(sc.add, Page.AddItems(sc.add), { width = 260 }) end)
  sc.earlier = sc:Button("Earlier steps", 120, "Earlier steps", "The steps before these.", function()
    Page.stepFrom = math.max(1, (Page.stepFrom or 1) - Page.STEP_PAGE) refresh(Page.BUILD) end)
  sc.later = sc:Button("Later steps", 120, "Later steps", "The steps after these.", function()
    Page.stepFrom = (Page.stepFrom or 1) + Page.STEP_PAGE refresh(Page.BUILD) end)
  -- a quest by name: a search box and up to MG.SEARCH_MAX results
  local find = fullCard(p, "find", "A quest by name", Page.BUILD)
  find.box = Skin.Input(find.host, 260, 26, "Part of the quest's name")
  find.box:SetScript("OnTextChanged", function(self)
    if self.placeholder then if (self:GetText() or "") == "" then self.placeholder:Show() else self.placeholder:Hide() end end
    Page.findText = self:GetText() or ""
    refresh(Page.BUILD)
  end)
  find.box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  find.results = {}
  for i = 1, MG.SEARCH_MAX do
    local b = find:Button("", 200, "Add this quest", "Adds it picked up, worked on and handed in.", function()
      local hit = find.hits and find.hits[i]
      if hit then say(MG:AddQuest(hit.id, hit.name)) end
      refresh(Page.BUILD)
    end)
    find.results[i] = b
  end
  find.close = find:Button("Done", 80, "Done", "Closes the search.", function() Page.searching = nil refresh(Page.BUILD) end)
  -- name and save
  local sv = fullCard(p, "save", "Name and save", Page.BUILD)
  sv.title = box(sv.host, 260, "Name your guide")
  sv.title.panoplyCommit = function(text) if MG:Draft() then MG:SetTitle(text) end end
  Page.titleBox = sv.title
  sv.save = sv:Button("Save", 90, "Save", "Checks the route first, then saves the guide for every character on this account.", function() Page:Save(false) end)
  sv.anyway = sv:Button("Save anyway", 120, "Save anyway", "Saves the guide as it is.", function() Page:Save(true) end)
  sv.fix = sv:Button("Back to the steps", 140, "Back to the steps", "Change the steps first.", function() Page.checked = nil refresh(Page.BUILD) end)
  sv.follow = sv:Button("Follow", 90, "Follow", "Follow the guide you saved.", function() if Page.saved then Page:Follow(Page.saved) end refresh(Page.BUILD) end)
  sv.list = sv:Button("My guides", 110, "My guides", "Your list of guides.", function() Page:OpenList() end)
  -- the search box and the title box sit on blank lines the refresh keeps for them (card.boxAt), under the card's other lines
  for _, pair in ipairs({ { find, "box" }, { sv, "title" } }) do
    local card, key = pair[1], pair[2]
    local base = card.Layout
    card.Layout = function(self, w)
      local h = base(self, w)
      local b = self[key]
      if self.boxAt and (not self.sec or self.sec:IsOpen()) then
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", self:Line(self.boxAt), "TOPLEFT", 0, 0); b:SetWidth(math.min(320, w - 24)); b:Show()
      else b:Hide() end
      return h
    end
  end
  p.startCard, p.stepsCard, p.findCard, p.saveCard = st, sc, find, sv
  p.stepCards = {}
  for i = 1, Page.STEP_PAGE do p.stepCards[i] = stepCard(p) p.stepCards[i]:Hide() end
  p.cards = { st, sc }
  function p:Layout()
    local W = self.width - 4
    local y = 0
    local gap = SP.m
    for _, c in ipairs(self.cards) do
      if c:IsShown() then
        local h = c:Layout(W)
        c:ClearAllPoints(); c:SetPoint("TOPLEFT", self, "TOPLEFT", 2, -y)
        y = y + h + gap
      end
    end
    -- the search box and the title box sit in their cards' bodies, under the lines (placed after the cards are)
    return y + SP.s
  end
end, function(p)
  local v = Page.BuildView()
  local d = v.draft
  local st, sc, find, sv = p.startCard, p.stepsCard, p.findCard, p.saveCard
  -- how to start
  local asking = Page.askStart
  local editing = asking and asking:match("^edit:(.+)$")
  if editing then
    local g = MG:Get(editing)
    st.big:SetText("Edit another guide?")
    setLines(st, { ("The %d steps below are not saved. Editing %s replaces them."):format(v.n, g and g.title or "that guide") })
  elseif asking then
    st.big:SetText("Start again?")
    setLines(st, { ("This replaces the %d steps below with %s."):format(v.n, (startLabel(d, asking) or ""):lower()) })
  elseif v.recording then
    st.big:SetText(v.paused and "Recording is paused" or "Recording while you play")
    setLines(st, { v.paused and "Nothing is added until you go on." or "Steps are added as you pick up, finish and hand in quests, and when you enter a new zone.",
                   "Recorded steps stay in this guide only; nothing else is saved from them." })
  elseif d and d.id then
    st.big:SetText("Editing a guide")
    setLines(st, { "Change the steps below, then save. Or start this guide again another way." })
  else
    st.big:SetText("Build a guide")
    setLines(st, { "Start from your quests (chosen to begin with), start empty, or record while you play." })
  end
  local cur = d and d.start
  for key, b in pairs({ quests = st.quests, empty = st.empty, record = st.record }) do
    show(b, not asking)
    b.selected = (cur == key) or nil
    b:Paint(b.selected and "sel" or "up")
  end
  show(st.pause, not asking and v.recording, v.paused and "Go on recording" or "Pause recording")
  show(st.stop, not asking and v.recording)
  show(st.yes, asking ~= nil, editing and "Yes, edit it" or "Yes, start again")
  show(st.no, asking ~= nil)
  -- the steps
  local n = v.n
  local from = math.max(1, math.min(Page.stepFrom or 1, math.max(1, n - Page.STEP_PAGE + 1)))
  Page.stepFrom = from
  local last = math.min(n, from + Page.STEP_PAGE - 1)
  sc.big:SetText(n == 0 and "No steps yet" or (n == 1 and "1 step" or ("%d steps"):format(n)))
  local sl = {}
  if n == 0 then sl[1] = "Add a quest from your log, a quest by name, or your position." end
  if n > Page.STEP_PAGE then sl[#sl + 1] = ("Showing steps %d to %d."):format(from, last) end
  if n >= UR.MAX_STEPS then sl[#sl + 1] = MG.FULL:format(UR.MAX_STEPS) end
  setLines(sc, sl)
  show(sc.add, d ~= nil)
  show(sc.earlier, from > 1)
  show(sc.later, last < n)
  local cards = { st, sc }
  for i = 1, Page.STEP_PAGE do
    local c = p.stepCards[i]
    local k = from + i - 1
    local view = v.steps[k]
    if view then
      c:Show()
      c:Fill(k, view)
      show(c.up, k > 1)
      show(c.down, k < n)
      cards[#cards + 1] = c
    else c:Hide() end
  end
  -- a quest by name
  if Page.searching and d then
    find:Show()
    find.big:SetText("")
    local text = Page.findText or ""
    local hits = (#text >= 2) and MG:SearchQuests(text) or {}
    find.hits = hits
    local fl = { "Type at least two letters of the quest's name, then pick it." }
    if #text >= 2 and #hits == 0 then fl[2] = "No quest has that in its name." end
    find.boxAt = #fl + 1
    fl[#fl + 1] = " "
    fl[#fl + 1] = " "
    setLines(find, fl)
    for i, b in ipairs(find.results) do
      local h = hits[i]
      show(b, h ~= nil, h and (h.name .. (h.level and (" (" .. h.level .. ")") or "") .. (h.inLog and "  \194\183 in your log" or "")))
    end
    cards[#cards + 1] = find
  else
    find:Hide()
  end
  -- name and save
  sv:Show()
  setBox(sv.title, d and d.title or "")
  local checked = Page.checked
  local lines = {}
  if checked then
    sv.big:SetText(#checked == 1 and "The route check found 1 thing" or ("The route check found %d things"):format(#checked))
    for i, pr in ipairs(checked) do
      if i > Page.CHECK_LINES then lines[#lines + 1] = ("And %d more."):format(#checked - Page.CHECK_LINES) break end
      lines[#lines + 1] = pr.text
    end
    lines[#lines + 1] = "You can save anyway, or go back and change the steps."
  elseif Page.saved and MG:Get(Page.saved) then
    local rec = MG:Get(Page.saved)
    sv.big:SetText("Saved: " .. rec.title)
    lines[1] = "It is on your My guides list. Press Follow to follow it now."
  else
    sv.big:SetText("")
    lines[1] = "Give it a name (or leave it empty for one from its first zone). Save checks the route first."
  end
  sv.boxAt = 1
  table.insert(lines, 1, " ")
  table.insert(lines, 1, " ")
  setLines(sv, lines)
  local saved = Page.saved ~= nil and not checked
  show(sv.save, d ~= nil and not checked)
  show(sv.anyway, checked ~= nil)
  show(sv.fix, checked ~= nil)
  show(sv.follow, saved and MG:FollowedId() ~= Page.saved)
  show(sv.list, true)
  cards[#cards + 1] = sv
  p.cards = cards
end, { scroll = true })

-- the pages follow the guides, the draft, the mode and the fight while they are open
local function both() refresh(Page.LIST) refresh(Page.BUILD) end
Panoply:Listen("MY_GUIDES_CHANGED", both)
Panoply:Listen("GUIDE_DRAFT_CHANGED", function() refresh(Page.BUILD) end)
Panoply:Listen("OPTION_CHANGED", function(key) if key == "guideMode" then both() end end)
Panoply:On("PLAYER_REGEN_ENABLED", both)

Cat.WORDS = Cat.WORDS or {}
if Menu.ALIAS.MyGuides == nil then Menu.ALIAS.MyGuides = Page.LIST end
if Menu.ALIAS.BuildGuide == nil then Menu.ALIAS.BuildGuide = Page.BUILD end
