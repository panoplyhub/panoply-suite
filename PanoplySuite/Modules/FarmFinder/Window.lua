
-- Farm Finder: the Farm page's body, item-first: the three panes ARE the menu's Farm page, there is no window of its own.
-- Three panes, plain frames only (nothing secure), every pane made from the one item table (Items.lua):
--   LEFT    the categories with their counts after the filters; WoW Forever's own ones carry the small "Forever" tag. Below WIDE_MIN of
--           page width the categories are the kit's dropdown above the item list instead (the menu's standard 900x616 window is narrow)
--   MIDDLE  a search box over ALL categories, the two filters ("Only what I can farm", "Hide vendor-buyable"), the grouped item list with
--           "N in bags", greyed rows for items out of level or skill, and "Hidden by your filters · N" while searching
--   RIGHT   no item picked: Your goals and Recent farm sessions. An item: its header with IN BAGS and IN BANK* (*as of the last bank visit),
--           the vendor note or the scarce note, "How it works" for writs and factions, "Where to get it" (skinning areas grouped by their
--           level band, "Beasts level 21–25 · 6 areas"), the selected loop with its map (stops numbered in the order the guide's arrow takes
--           them from where you stand), "Flag this loop"; one "Farm this" with an optional target. Farm this opens the farm guide in the
--           guide window and closes the menu.
-- Frames: the panes, the search box, the filters, the dropdown and the scroll areas are made once; rows, chips, badges, text and the map's
-- dots come from per-pane pools and are reused at every drawing.
-- Text sizes are the suite's own (Skin.Ink); every line is measured (Skin.TextHeight) or fitted, so nothing is cut off at 1.3x text and on a
-- 1024x668 screen (the layout checker's scenes: tests/farmmerge_scenes.lua).
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local FF = Panoply.FarmFinder
local FI = FF.Items
local SP, TH = Skin.SP, Skin.TextHeight
local Win = { PAGE = "farm" }
FF.Window = Win

local function hx(s) return { Skin.hex(s) } end
Win.CHIP = {
  green = { fill = hx("#16301b"), line = hx("#3f7a43"), text = hx("#7fdc7f") },
  yellow = { fill = hx("#2e2810"), line = hx("#806b25"), text = hx("#f2d35b") },
  red = { fill = hx("#32170f"), line = hx("#874036"), text = hx("#ff7b6b") },
  grey = { fill = hx("#1e2329"), line = hx("#4a5058"), text = hx("#a3a9b0") },
  blue = { fill = hx("#122236"), line = hx("#3a5f86"), text = hx("#8cc8ff") },
  amber = { fill = hx("#2f1f0c"), line = hx("#8a5a22"), text = hx("#ffb35c") },
}
Win.BADGE = {
  node = { hx("#23361f"), hx("#9fe08f") }, vein = { hx("#23361f"), hx("#9fe08f") }, herb = { hx("#23361f"), hx("#9fe08f") },
  mob = { hx("#3a2020"), hx("#ff9c8c") }, boss = { hx("#3a2a10"), hx("#ffc56b") }, dungeon = { hx("#3a2a10"), hx("#ffc56b") },
  vendor = { hx("#1d2a3d"), hx("#8cc8ff") }, auction = { hx("#1d2a3d"), hx("#8cc8ff") }, skin = { hx("#2f2516"), hx("#e7c18b") },
  fishing = { hx("#173036"), hx("#7fe0e8") }, drop = { hx("#2b2238"), hx("#c9a4ff") }, writ = { hx("#2b2238"), hx("#c9a4ff") },
  chest = { hx("#2b2238"), hx("#c9a4ff") },
}
Win.QUALITY = { [0] = hx("#9d9d9d"), [1] = hx("#ffffff"), [2] = hx("#1eff00"), [3] = hx("#3b9bff"), [4] = hx("#a335ee") }
Win.GOLD, Win.GOLD_SOFT = hx("#e8c467"), hx("#c9a55b")
Win.CALLOUT = { fill = hx("#2a1c0c"), line = hx("#8a5a22"), text = hx("#ffd9a8"), head = hx("#ffb35c") }
Win.INFO = { fill = hx("#122033"), line = hx("#3a5f86"), text = hx("#cfe5ff"), head = hx("#ffffff") }
Win.MAP = { fill = hx("#2e2a1e"), path = hx("#e8c467"), stop = hx("#151d27"), cap = hx("#0d1218") }
Win.LINK = hx("#8cc8ff")
Win.FLAGGED = hx("#ffb35c")
-- one wording for the Farm page, the guide window and the farm bar
Win.WORDS = {
  search = "Search every category…", enter = "Enter", allCats = "all categories",
  canFarm = "Only what I can farm", hideVendor = "Hide vendor-buyable",
  counts = "Counts: items in each list with the filters on.",
  where = "Where to get it", how = "How it works", selected = "SELECTED",
  -- The loop map's caption and its stand-in note
  farmPick = "%s · %d beasts", farmPickShort = "%s · %d", farmPickGrow = "%s · %d places",
  mapCap = "%s yd round", mapCapNoLen = "Loop length not known", mapOwn = "your nodes", mapOld = "Classic data",
  mapCapOpen = "%s yd end to end", mapCapSpots = "%d marked spots", mapCapSpot = "1 marked spot", mapCapSpawns = "%d spawn points",
  mapCapPieces = "%s yd in %d pieces",
  mapSource = "Stops from %s; the path joins them in straight lines.",
  mapStandIn = "Map art not available here: the loop is drawn to fit, not to scale.",
  flag = "Flag this loop", unflag = "Unflag", flagged = "You flagged this loop",
  noGuide = "Nothing to walk for this source.",
  target = "Target", optional = "(optional)", farm = "Farm this",
  farmNote = "Farms until you press Stop farming.",
  goldNote = "Counts your coin and loot and measures your own gold an hour, until you press Stop farming.",
  writNote = "Counts writs looted while you play anywhere at your level, until you press Stop farming.",
  -- (the IN BANK* box's footnote, added to the note only while the header shows that box)
  bankFoot = "*Bank as of your last visit.",
  vendorHead = "A vendor sells this.",
  inBags = "IN BAGS", inBank = "IN BANK*", noneInBank = "None", bagsCount = "%d in bags",
  noMatch = "No item by that name. Type part of its name.",
  hiddenTitle = "Hidden by your filters · %d",
  greyed = "%d shown greyed: above your level or skill.",
  hides = "Hides not listed yet: not in our data.",
  searching = "Searching every category for \"%s\".",
  gold = "Raw gold: kill and loot anything, sell what you get. Farming measures your own gold an hour; no guessed numbers.",
  goldStart = "Start farming", goldNone = "No farm sessions kept yet.",
  showAll = "Show all %d", showFewer = "Show fewer",
  standing = "Your standing: %s",
  goals = "Your goals", noGoals = "No goals yet. Type a target beside Farm this and it is kept here.",
  goal = "%s · %d in bags now · Target %d", open = "Open", remove = "Remove",
  recent = "Recent farm sessions", noRecent = "No farm sessions kept yet. Pick an item on the left and press Farm this.",
  sharing = "Sharing", on = "On", off = "Off",
  session = "%s: %d this session · %s · %s",
  pick = "Pick an item to see where it comes from.",
  areas = "%d areas", skinAreas = "%d skinning areas", auctionNote = "auction house",
  band = "Beasts level %s", loop = "%s loop · %d stops", campLoop = "%s · Classic camp · %d stops", classicCamp = "Classic camp", beastsHere = "%s beasts in this area", spotsHere = "%s known spots in this area",
  buy = "BUY", auction = "Auction house", lastScan = "prices from your last scan",
}
Win.WIDE_MIN = 760   -- page width at which the categories are a list of their own; below it they are the dropdown above the items
Win.ROW_GAP = 4
Win.LEFT_MIN, Win.LEFT_MAX = 190, 260   -- the category list's width
Win.RIGHT_MIN = 294  -- the right pane is never made narrower than at the narrowest wide page (760) to widen the category list
Win.COMPACT_GAP = 2  -- the gap between category rows when the list is drawn compact (a short page)

-------------------------------------------------------------------------------
-- Pools: every drawn piece is reused (one pool a pane)
-------------------------------------------------------------------------------
local function newPool() return { free = {}, used = {} } end
local function take(P, kind, parent, make)
  local list = P.free[kind]
  local o = list and table.remove(list)
  if not o then o = make() o.panoplyKind = kind end
  if o.SetParent then o:SetParent(parent) end
  if o.ClearAllPoints then o:ClearAllPoints() end
  o:Show()
  P.used[#P.used + 1] = o
  return o
end
local function releaseAll(P)
  for _, o in ipairs(P.used) do
    o:Hide()
    if o.panoplyHover then o.panoplyHover:Hide() end   -- (a picture's own hover area goes with it: Panoply.Icons:Attach)
    local k = o.panoplyKind
    P.free[k] = P.free[k] or {}
    table.insert(P.free[k], o)
  end
  P.used = {}
end
Win.Take, Win.Release = take, releaseAll

local function colorKey(c) return c and (tostring(c[1]) .. "," .. tostring(c[2]) .. "," .. tostring(c[3])) or "ink" end
local function ink(P, parent, size, color)
  color = color or Skin.colors.ink
  local fs = take(P, "ink:" .. size .. ":" .. colorKey(color), parent, function() return Skin.Ink(parent, size, color) end)
  if fs.SetWordWrap then fs:SetWordWrap(true) end
  if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
  fs.panoplyFullText = nil
  return fs
end
-- a text line at x, y (from parent's top left) w wide -> its height
local function put(fs, parent, x, y, w, text)
  fs:SetText(text or "")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  fs:SetWidth(w)
  return TH(fs, w)
end
-- the natural width of a one-line text
local function natural(fs, text)
  fs:SetWidth(0)
  fs:SetText(text or "")
  return Skin.TextWidth(fs)
end
-- A line of parts joined by " · " ("Medium Leather · 6 in bags now · Target 20") too long for width w breaks between its
-- parts, never inside one ("Target" and "20" stay together): the parts that fit go on a line, the next part starts the next line
local function dotLines(fs, text, w)
  text = text or ""
  if natural(fs, text) <= w then return text end
  local lines, cur = {}, nil
  for part in (text .. " · "):gmatch("(.-) · ") do
    local try = cur and (cur .. " · " .. part) or part
    if cur and natural(fs, try) > w then lines[#lines + 1] = cur cur = part else cur = try end
  end
  if cur then lines[#lines + 1] = cur end
  return table.concat(lines, "\n")
end
Win.DotLines = dotLines
-- A list of names ("Wetlands, Ashenvale, Hillsbrad Foothills, Stonetalon Mountains, ...") that does not fit width w on one
-- line: the names that fit, then "+N more" (the guide's own Up next says "+1 more" the same way). Never cut with "…". The part after the
-- list (" · a note") is kept whole after it. Text that fits, or is not a list, comes back as it is.
Win.MORE = " +%d more"
function Win.CountRest(fs, text, w)
  text = text or ""
  if natural(fs, text) <= w then return text end
  local list, tail = text:match("^(.-)( · .+)$")
  list, tail = list or text, tail or ""
  local names = {}
  for n in (list .. ", "):gmatch("(.-), ") do names[#names + 1] = n end
  if #names < 2 then return text end
  for k = #names - 1, 1, -1 do
    local try = table.concat(names, ", ", 1, k) .. Win.MORE:format(#names - k) .. tail
    if natural(fs, try) <= w then return try end
  end
  return text
end

-- a rounded box frame (chip, badge, card, callout): fill and line colours
local function boxFrame(P, kind, parent, fill, line, size)
  local f = take(P, kind, parent, function()
    local b = CreateFrame("Frame", nil, parent)
    b.fill, b.line = Skin.Box(b, size or "S", { fill = fill, fillA = 1, line = line or fill })
    b.panoplyBox = true
    return b
  end)
  f.fill:SetVertexColor(fill[1], fill[2], fill[3], 1)
  if f.line then local l = line or fill f.line:SetVertexColor(l[1], l[2], l[3], 1) end
  return f
end

-- a pill with text: -> frame, width
local function chip(P, parent, text, style, h)
  local st = Win.CHIP[style] or Win.CHIP.grey
  h = h or 22
  local f = boxFrame(P, "chip", parent, st.fill, st.line)
  local fs = ink(P, f, 10, st.text)
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  local w = math.ceil(natural(fs, text)) + 16
  f:SetSize(w, h)
  fs:SetPoint("CENTER", f, "CENTER", 0, 0)
  fs:SetWidth(w - 10)
  if fs.SetJustifyH then fs:SetJustifyH("CENTER") end
  return f, w
end

-- a small text button ("Flag this loop", "Show all", "Open")
local function linkButton(P, parent, text, color, onClick)
  local b = take(P, "link", parent, function()
    local x = CreateFrame("Button", nil, parent)
    x.label = Skin.Ink(x, 10, Win.LINK)
    x.label:SetPoint("LEFT", x, "LEFT", 0, 0)
    if x.label.SetWordWrap then x.label:SetWordWrap(false) end
    return x
  end)
  local c = color or Win.LINK
  b.label:SetTextColor(c[1], c[2], c[3], 1)
  local w = math.ceil(natural(b.label, text)) + 2
  b.label:SetWidth(w)
  b:SetSize(w, math.ceil(TH(b.label) + 2))
  b:SetScript("OnClick", onClick)
  return b, w
end

-------------------------------------------------------------------------------
-- The page body (made once, inside the menu's Farm page)
-------------------------------------------------------------------------------
local function toggle(parent, label, onClick)
  local b = CreateFrame("Button", nil, parent)
  b.panoplyBox = true
  b.bg, b.rim = Skin.Box(b, "S", { fill = Skin.colors.card, fillA = 1, line = Skin.colors.slotLine })
  b.track = b:CreateTexture(nil, "ARTWORK")
  Skin.Round(b.track, 7, Skin.TEX.RFill)
  b.track:SetSize(26, 14)
  b.knob = b:CreateTexture(nil, "OVERLAY")
  Skin.Round(b.knob, 5, Skin.TEX.RFill)
  b.knob:SetSize(10, 10)
  b.label = Skin.Ink(b, 10, Skin.colors.ink)
  if b.label.SetWordWrap then b.label:SetWordWrap(true) end
  b.text = label
  b:SetScript("OnClick", onClick)
  Skin.Tooltip(b, label, nil)
  return b
end

local function paintToggle(b, on)
  b.on = on
  local line = on and Win.GOLD_SOFT or Skin.colors.slotLine
  b.rim:SetVertexColor(line[1], line[2], line[3], 1)
  local tc = on and hx("#8a6d2f") or hx("#3a4655")
  b.track:SetVertexColor(tc[1], tc[2], tc[3], 1)
  local kc = on and hx("#f4e3b5") or hx("#9aa6b2")
  b.knob:SetVertexColor(kc[1], kc[2], kc[3], 1)
  b.knob:ClearAllPoints()
  b.knob:SetPoint("LEFT", b.track, "LEFT", on and 14 or 2, 0)
  local c = on and hx("#f4e3b5") or Skin.colors.ink
  b.label:SetTextColor(c[1], c[2], c[3], 1)
end

Win.MakeToggle, Win.PaintToggle, Win.Ink, Win.Put, Win.Natural, Win.Chip = toggle, paintToggle, ink, put, natural, chip

Win.DEFAULT_CAT = "herbs"
local function validCat(k) return k and FI.CAT[k] and not FI.CAT[k].hidden and (not FI.CAT[k].forever or C.IsForever()) and true or false end
-- the category the page opens on: the one last picked (the kit's remembered tab of the page; PanoplySuiteDB.farmWindow.cat, kept and still
-- written, for an account that picked one before), else Herbs
local function savedCat()
  local kept = Panoply.Kit and Panoply.Kit.GetTab(Win.PAGE, validCat)
  if kept then return kept end
  local saved = Panoply.db and type(Panoply.db.farmWindow) == "table" and Panoply.db.farmWindow.cat
  if validCat(saved) then return saved end
  return Win.DEFAULT_CAT
end
-- the menu's Reset view: the page goes back as it first opens (Herbs, no item, no search)
if Panoply.Kit and Panoply.Kit.OnReset then
  Panoply.Kit.OnReset(Win.PAGE, function()
    Win.cat, Win.query, Win.key, Win.srcRef, Win.showAll = Win.DEFAULT_CAT, nil, nil, nil, nil
    if Panoply.db and type(Panoply.db.farmWindow) == "table" then Panoply.db.farmWindow.cat = nil end
    if Win.frame and Win.frame.box then Win.frame.box:SetText("") end
  end)
end

-- host: the menu's Farm page frame (Page.lua); the panes are made in it once
function Win:Create(host)
  if self.frame then return self.frame end
  host = host or (Panoply.Menu and Panoply.Menu.Page and Panoply.Menu:Page("FarmFinder"))
  local f = CreateFrame("Frame", nil, host)
  f.panoplyGapOK = true
  f:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
  self.frame, self.host = f, host
  f.left = CreateFrame("Frame", nil, f)
  f.mid = CreateFrame("Frame", nil, f)
  f.right = CreateFrame("Frame", nil, f)
  for _, k in ipairs({ "left", "mid", "right" }) do f[k].panoplyGapOK = true end
  f.div1 = f:CreateTexture(nil, "ARTWORK")
  f.div2 = f:CreateTexture(nil, "ARTWORK")
  for _, t in ipairs({ f.div1, f.div2 }) do Skin.Solid(t, Skin.colors.hairline, 1) end
  self.pools = { left = newPool(), mid = newPool(), right = newPool(), act = newPool() }
  -- the categories as the kit's dropdown (a narrow page)
  f.catDD = Panoply.Kit.Dropdown(f.mid, { page = Win.PAGE, width = 200, height = 30, tip = "Category", tipBody = "Which items the list shows.",
    items = function()
      local out = {}
      for _, c in ipairs(FI.Categories()) do out[#out + 1] = { text = c.label, value = c.key } end
      return out
    end,
    get = function() return Win.cat end,
    set = function(k) Win:SelectCat(k) end })
  -- the search box and the two filters (made once)
  local box = Skin.Input(f.mid, 300, 30, Win.WORDS.search)
  if box.SetFont then pcall(box.SetFont, box, Skin.BODY, 13, "") end
  box:SetScript("OnTextChanged", function(b, user)
    local t = b:GetText() or ""
    if b.placeholder then if t == "" then b.placeholder:Show() else b.placeholder:Hide() end end
    if user ~= false then Win:SetQuery(t) end
  end)
  box:SetScript("OnEnterPressed", function(b)
    local first = Win.results and Win.results[1]
    if first then Win:SelectItem(first.key) end
    b:ClearFocus()
  end)
  box:SetScript("OnEscapePressed", function(b) b:ClearFocus() end)
  f.box = box
  f.hint = Skin.Ink(box, 10, Skin.colors.dim)
  if f.hint.SetWordWrap then f.hint:SetWordWrap(false) end
  f.t1 = toggle(f.mid, Win.WORDS.canFarm, function() FI.SetFilter("canFarm", not FI.Filters().canFarm) end)
  f.t2 = toggle(f.mid, Win.WORDS.hideVendor, function() FI.SetFilter("hideVendor", not FI.Filters().hideVendor) end)
  f.list = Skin.ScrollArea(f.mid)
  f.detail = Skin.ScrollArea(f.right)
  f.act = CreateFrame("Frame", nil, f.right)
  f.act.panoplyGapOK = true
  f.actLine = f.act:CreateTexture(nil, "ARTWORK")
  Skin.Solid(f.actLine, Skin.colors.hairline, 1)
  -- the target box (a number, optional: farming never stops at it)
  local q = CreateFrame("Frame", nil, f.act)
  q.panoplyBox = true
  q.bg, q.rim = Skin.Box(q, "S", { fill = Skin.colors.card, fillA = 1, line = Skin.colors.slotLine })
  q.label = Skin.Ink(q, 12, Skin.colors.ink)
  q.opt = Skin.Ink(q, 10, Skin.colors.inkSoft)
  local tb = CreateFrame("EditBox", nil, q)
  if tb.SetAutoFocus then tb:SetAutoFocus(false) end
  if tb.SetNumeric then tb:SetNumeric(true) end
  if tb.SetMaxLetters then tb:SetMaxLetters(4) end
  if tb.SetFont then pcall(tb.SetFont, tb, Skin.BODY, 14, "") end
  if tb.SetJustifyH then tb:SetJustifyH("CENTER") end
  tb:SetSize(46, 26)
  tb:SetScript("OnEscapePressed", function(b) b:ClearFocus() end)
  tb:SetScript("OnEnterPressed", function(b) b:ClearFocus() end)
  tb.bg = Skin.Box(tb, "S", { fill = Skin.colors.bgDeep, fillA = 1, line = false })
  q.box = tb
  f.qty = q
  f.farm = Skin.Button(f.act, Win.WORDS.farm, 132, 36, function() Win:FarmThis() end, "Farm this",
    "Starts farming: the arrow walks the loop's stops and the farm bar counts what you collect, until you press Stop farming. Your guide stays where it is.")
  f.farm:SetSelected(true)
  f.note = Skin.Ink(f.act, 10, Skin.colors.inkSoft)
  return f
end

local function menuShowsPage()
  local M = Panoply.Menu
  return M and M.frame and M.frame:IsShown() and M.current == Win.PAGE or false
end

function Win:Close()
  if menuShowsPage() then Panoply.Menu:Hide() end
end
function Win:IsOpen() return self.frame ~= nil and self.frame:IsVisible() and menuShowsPage() end

-- Open the Farm page, on an item when one is given (an item number or a table key)
function Win:Open(key)
  if not self.cat then self.cat = savedCat() end
  if key then
    local e = FI.Get(key) or FI.ForID(key)
    if e then
      self.key, self.srcRef, self.showAll = e.key, nil, nil
      local cat = FI.CAT[e.cat or ""]
      if cat and not cat.hidden and (not cat.forever or C.IsForever()) then self.cat = e.cat end
      self.query = nil
      if self.frame and self.frame.box then self.frame.box:SetText("") end
    end
  end
  local M = Panoply.Menu
  if M and M.Open then M:Open(Win.PAGE) end
  self:Redraw()
  return self.frame
end
function Win:Toggle() if self:IsOpen() then self:Close() else self:Open() end end

function Win:SelectCat(cat)
  self.cat, self.query, self.key, self.srcRef, self.showAll = cat, nil, nil, nil, nil
  if self.frame and self.frame.box then self.frame.box:SetText("") end
  local d = Panoply.db
  if d then
    if type(d.farmWindow) ~= "table" then d.farmWindow = {} end
    d.farmWindow.cat = cat
  end
  if Panoply.Kit then Panoply.Kit.SetTab(Win.PAGE, cat) end   -- what the page remembers (the menu's Reset view forgets it)
  -- on the open page, the menu draws it again (its header's Reset view lights up too)
  if menuShowsPage() then Panoply.Kit.Redraw(Win.PAGE) else self:Redraw() end
end

function Win:SetQuery(text)
  text = tostring(text or "")
  if text:gsub("%s", "") == "" then text = nil end
  self.query = text
  if text then self.key, self.srcRef, self.showAll = nil, nil, nil end
  self:Redraw()
end

function Win:SelectItem(key)
  self.key, self.srcRef, self.showAll = key, nil, nil
  self:Redraw()
end

-- back to no item: Your goals and Recent farm sessions
function Win:ClearItem()
  self.key, self.srcRef, self.showAll = nil, nil, nil
  self:Redraw()
end

function Win:SelectSource(ref)
  self.srcRef = ref
  self:Redraw()
end

-- draw again at the size the page had last
function Win:Redraw()
  if self.W and self.H then self:Render(self.W, self.H) end
end

-------------------------------------------------------------------------------
-- Drawing
-------------------------------------------------------------------------------
-- (wide, but too short for the category list even drawn compact: the list ran past the page's bottom, over its footnote; the page
-- then takes the narrow layout, the categories as the dropdown)
function Win:Wide() return (self.W or 0) >= Win.WIDE_MIN and not self.tooShort end
-- Best routes (Ranking.lua): the middle and right panes give their room to the ranking (the category dropdown stays on a narrow page)
function Win:RoutesMode() return self.cat == "routes" and not self.query and FF.Ranking ~= nil end

function Win:Layout()
  local f = self.frame
  local W, H = self.W, self.H
  f:SetSize(W, H)
  local paneH = H - 4
  local wide = self:Wide()
  local MW = wide and math.max(260, math.min(380, math.floor(W * 0.3))) or math.max(220, math.min(300, math.floor(W * 0.35)))
  local gap = wide and 8 or 0
  -- the category list: a fifth of the page; wider when a category's name and its tag need it on one line (self.leftWant, measured by
  -- Win:DrawLeft), as long as the right pane keeps Win.RIGHT_MIN
  local LW = 0
  if wide then
    LW = math.max(Win.LEFT_MIN, math.min(Win.LEFT_MAX, math.floor(W * 0.2)))
    local room = W - gap - MW - 8 - Win.RIGHT_MIN
    if self.leftWant and self.leftWant > LW then LW = math.max(LW, math.min(Win.LEFT_MAX, self.leftWant, room)) end
  end
  local RW = W - LW - gap - MW - 8
  f.left:ClearAllPoints() f.left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0) f.left:SetSize(math.max(1, LW), paneH)
  f.mid:ClearAllPoints() f.mid:SetPoint("TOPLEFT", f, "TOPLEFT", LW + gap, 0) f.mid:SetSize(MW, paneH)
  f.right:ClearAllPoints() f.right:SetPoint("TOPLEFT", f, "TOPLEFT", LW + gap + MW + 8, 0) f.right:SetSize(RW, paneH)
  if wide then
    f.left:Show()
    f.div1:ClearAllPoints() f.div1:SetPoint("TOPLEFT", f, "TOPLEFT", LW + 3, 0) f.div1:SetSize(1, paneH) f.div1:Show()
  else
    f.left:Hide() f.div1:Hide()
  end
  f.div2:ClearAllPoints() f.div2:SetPoint("TOPLEFT", f, "TOPLEFT", LW + gap + MW + 3, 0) f.div2:SetSize(1, paneH)
  self.LW, self.MW, self.RW, self.paneH = LW, MW, RW, paneH
end

-- W, H: the page's room (the menu's page area)
function Win:Render(W, H)
  self.W, self.H = W or self.W or 680, H or self.H or 480
  local f = self.frame
  if not f then return end
  if not self.cat then self.cat = savedCat() end
  FI.Build()
  self.tooShort, self.leftWant, self.compact = nil, nil, nil
  self:Layout()
  self.filters = FI.Filters()
  if self:Wide() then
    self:DrawLeft()
    -- a category's name and tag that would take two lines: the list a little wider, so every row is one line
    if (self.leftNeed or 0) > self.LW then
      self.leftWant = self.leftNeed
      self:Layout()
      self:DrawLeft()
    end
    -- still taller than the page: the rows drawn compact (less height, less gap); only when even that does not fit, the dropdown
    if (self.leftH or 0) > self.paneH then
      self.compact = true
      self:DrawLeft()
    end
    if (self.leftH or 0) > self.paneH then
      self.tooShort, self.compact, self.leftWant = true, nil, nil
      releaseAll(self.pools.left)
      self:Layout()
    end
  else releaseAll(self.pools.left) end
  self:DrawMid()
  self:DrawRight()
end

-- LEFT: the categories (a wide page). Sets self.leftH (the list's height with its note) and self.leftNeed (the width that puts every
-- category's name and tag on one line). self.compact: rows only as tall as their text needs, with Win.COMPACT_GAP between them.
function Win:DrawLeft()
  local f, P = self.frame, self.pools.left
  releaseAll(P)
  local w = self.LW
  local y = 0
  local need = 0
  local rowGap = self.compact and Win.COMPACT_GAP or Win.ROW_GAP
  local searching = self.query ~= nil
  for _, c in ipairs(FI.Categories()) do
    local on = (not searching) and self.cat == c.key
    local row = take(P, "cat", f.left, function()
      local b = CreateFrame("Button", nil, f.left)
      b.panoplyBox = true
      b.bg, b.rim = Skin.Box(b, "S", { fill = Skin.colors.card, fillA = 1, line = Skin.colors.hairline })
      b.bar = b:CreateTexture(nil, "OVERLAY")
      Skin.Solid(b.bar, Win.GOLD, 1)
      b.icon = b:CreateTexture(nil, "ARTWORK")
      b.icon:SetSize(18, 18)
      return b
    end)
    local fill = on and Skin.colors.bgHigh or Skin.colors.card
    row.bg:SetVertexColor(fill[1], fill[2], fill[3], 1)
    local line = on and Win.GOLD_SOFT or Skin.colors.hairline
    row.rim:SetVertexColor(line[1], line[2], line[3], 1)
    if on then row.bar:Show() else row.bar:Hide() end
    local icon = c.item and C.ItemInfo(c.item) and C.ItemInfo(c.item).icon or nil
    row.icon:SetTexture((icon and not (Panoply.Icons and Panoply.Icons.IsUnknown(icon))) and icon or c.icon)
    local n = FI.CountOf(c.key, self.filters)
    local count = ink(P, row, 10, Skin.colors.inkSoft)
    if count.SetWordWrap then count:SetWordWrap(false) end
    local cw = math.ceil(natural(count, n and tostring(n) or "—"))
    local label = ink(P, row, 12, on and hx("#f4e3b5") or Skin.colors.ink)
    if label.SetWordWrap then label:SetWordWrap(false) end
    local lw = math.ceil(natural(label, c.label))
    local tagW = 0
    local tag, tagFs
    if c.tag then
      tag = boxFrame(P, "tag", row, Win.CHIP.blue.fill, Win.CHIP.blue.line)
      tagFs = ink(P, tag, 9, Win.CHIP.blue.text)
      if tagFs.SetWordWrap then tagFs:SetWordWrap(false) end
      tagW = math.ceil(natural(tagFs, "Forever")) + 12
    end
    local room = w - 36 - 10 - cw - 8
    need = math.max(need, 36 + lw + (tag and (6 + tagW) or 0) + 10 + cw + 8)
    local twoLines = tag and (lw + 6 + tagW > room)
    local lh0 = TH(label)
    local one = self.compact and math.max(26, math.ceil(lh0) + 8) or 34
    -- (two lines: the name, then the tag under it, with room for both at any text size)
    local h = twoLines and math.max(50, math.ceil(7 + lh0 + 3 + (tagFs and TH(tagFs) or 0) + 4 + 7)) or one
    row:SetSize(w, h)
    row:SetPoint("TOPLEFT", f.left, "TOPLEFT", 0, -y)
    row.bar:ClearAllPoints() row.bar:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -4) row.bar:SetSize(3, h - 8)
    row.icon:ClearAllPoints() row.icon:SetPoint("LEFT", row, "LEFT", 10, 0)
    local lh = TH(label)
    -- (2 px over the measured width where the row has them, like the count: a name set to exactly its measured width can be cut to
    -- "Reputati...")
    label:SetWidth(math.min(lw + 2, room))
    if twoLines then
      label:SetPoint("TOPLEFT", row, "TOPLEFT", 36, -7)
      tag:SetPoint("TOPLEFT", row, "TOPLEFT", 36, -7 - lh - 3)
    else
      label:SetPoint("LEFT", row, "LEFT", 36, 0)
      if tag then tag:SetPoint("LEFT", row, "LEFT", 36 + lw + 6, 0) end
    end
    if tag then
      tag:SetSize(tagW, math.ceil(TH(tagFs)) + 4)
      tagFs:SetPoint("CENTER", tag, "CENTER", 0, 0) tagFs:SetWidth(tagW - 8)
      if tagFs.SetJustifyH then tagFs:SetJustifyH("CENTER") end
    end
    count:SetWidth(cw + 2)
    count:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    local key = c.key
    row:SetScript("OnClick", function() Win:SelectCat(key) end)
    y = y + h + rowGap
  end
  local note = ink(P, f.left, 10, Skin.colors.inkSoft)
  note:SetText(Win.WORDS.counts)
  -- (measured at its own width: a pooled text keeps the width of its last use, and measured at that it read 200 px tall)
  note:SetWidth(w - 4)
  local nh = TH(note, w - 4)
  note:SetPoint("BOTTOMLEFT", f.left, "BOTTOMLEFT", 2, 2)
  self.leftH = y + nh
  self.leftNeed = need
end

-- MIDDLE: (the category dropdown,) search, filters, the list
local function itemIcon(tex, e, catIcon)
  local Icons = Panoply.Icons
  local id = FI.LearnedID(e)
  if id and Icons and Icons.Apply then Icons:Apply(tex, id, nil, catIcon) return end
  if Icons and Icons.Release then Icons:Release(tex) end
  tex:SetTexture(catIcon or Skin.UNKNOWN_ITEM)
end
Win.ItemIcon = itemIcon

-- the hover of an item's picture on the Farm page (0.9.9.8.1): the game's own tooltip of the item, by the id this page knows
-- it by; an entry with no item id shows its name
function Win.ItemTip(owner, e)
  if not (owner and e) then return false end
  return Panoply.Icons:ShowItemTip(owner, FI.LearnedID(e), { name = e.name })
end

local function catIcon(e)
  local c = FI.CAT[(e and e.cat) or ""] or (e and e.alsoIn and FI.CAT[e.alsoIn])
  if e and e.forever and e.cat == "scarce" then c = FI.CAT.scarce end
  return c and c.icon or nil
end
Win.CatIcon = catIcon

-- the item list's count: "6 in bags" (the bank is in the item's header, "14 IN BANK*")
function Win:CountText(e)
  if e.rep then return FI.Standing(e.name) or "" end
  return Win.WORDS.bagsCount:format(FI.Bags(e))
end

function Win:DrawMid()
  local f, P = self.frame, self.pools.mid
  releaseAll(P)
  local w = self.MW
  local pad = self:Wide() and 10 or 4
  local y = 2
  local dd = f.catDD
  local routes = self:RoutesMode()
  for _, o in ipairs({ f.box, f.t1, f.t2, f.list }) do if routes then o:Hide() else o:Show() end end
  if routes then f.hint:Hide() end
  if self:Wide() then
    dd:Hide()
  else
    dd:ClearAllPoints() dd:SetPoint("TOPLEFT", f.mid, "TOPLEFT", pad, -y)
    dd:SetWidth((routes and math.min(300, self.W - 2 * pad)) or (w - 2 * pad)) dd:SetHeight(30) dd:Refresh() dd:Show()
    y = y + 30 + 8
  end
  self.routesTop = routes and y or nil
  if routes then return end
  local box = f.box
  box:ClearAllPoints() box:SetPoint("TOPLEFT", f.mid, "TOPLEFT", pad, -y) box:SetSize(w - 2 * pad, 32)
  -- the hint at the box's right ("Enter", "all categories") only on a wide page: on a narrow one the box's own words need the room
  local hw = 0
  if self:Wide() then
    local hint = self.query and Win.WORDS.allCats or Win.WORDS.enter
    hw = math.ceil(natural(f.hint, hint))
    -- The box's own words come first: where they would be cut with the hint beside them (a wide page that is still narrow for
    -- large text: the window at its widest on a 1024-wide screen) the hint is left out.
    local ph = box.placeholder
    local words = 0
    if ph and ph.IsShown and ph:IsShown() then
      ph:SetWidth(0)   -- (its natural width; its real width is set just below)
      words = math.ceil(Skin.TextWidth(ph) or 0)
    end
    if words > 0 and (w - 2 * pad - 24 - hw - 22) < words then
      hw = 0
      f.hint:SetText("") f.hint:Hide()
    else
      f.hint:SetWidth(hw + 2)
      f.hint:ClearAllPoints() f.hint:SetPoint("RIGHT", box, "RIGHT", -10, 0)
      f.hint:Show()
    end
  else
    f.hint:SetText("") f.hint:Hide()
  end
  if box.SetTextInsets then box:SetTextInsets(24, hw + 16, 0, 0) end
  if box.placeholder then box.placeholder:SetWidth(math.max(40, w - 2 * pad - 24 - hw - (hw > 0 and 22 or 8))) if box.placeholder.SetWordWrap then box.placeholder:SetWordWrap(false) end end
  y = y + 32 + 8
  -- the two filters: side by side when both fit, else one under the other
  local fl = self.filters
  local t1, t2 = f.t1, f.t2
  local function tw(t) return math.ceil(natural(t.label, t.text)) + 26 + 26 end
  local side = tw(t1) + tw(t2) + 8 <= w - 2 * pad
  local th = 26
  for i, t in ipairs({ t1, t2 }) do
    paintToggle(t, i == 1 and fl.canFarm or (i == 2 and fl.hideVendor))
    local bw = side and math.floor((w - 2 * pad - 8) / 2) or (w - 2 * pad)
    local lw = bw - 26 - 26
    t.label:SetWidth(lw)
    t.label:SetText(t.text)
    local need = math.max(th, math.ceil(TH(t.label, lw)) + 10)
    t:SetSize(bw, need)
    t:ClearAllPoints()
    if side then t:SetPoint("TOPLEFT", f.mid, "TOPLEFT", pad + (i - 1) * (bw + 8), -y)
    else t:SetPoint("TOPLEFT", f.mid, "TOPLEFT", pad, -y - (i == 2 and (t1.panoplyH + 6) or 0)) end
    t.track:ClearAllPoints() t.track:SetPoint("LEFT", t, "LEFT", 10, 0)
    t.label:ClearAllPoints() t.label:SetPoint("LEFT", t, "LEFT", 44, 0)
    t.panoplyH = need
  end
  y = y + (side and math.max(t1.panoplyH, t2.panoplyH) or (t1.panoplyH + 6 + t2.panoplyH)) + 10
  local list = f.list
  list:ClearAllPoints() list:SetPoint("TOPLEFT", f.mid, "TOPLEFT", 0, -y) list:SetSize(w, math.max(40, self.paneH - y))
  local c = list.content
  local cw = w - 14
  local cy = 0
  local groups, notes
  if self.query then
    local results, g, hidden = FI.Search(self.query, fl)
    self.results = results
    groups = g
    if #hidden > 0 then groups[#groups + 1] = { title = Win.WORDS.hiddenTitle:format(#hidden), rows = hidden, hidden = true } end
    notes = { #results + #hidden == 0 and Win.WORDS.noMatch or Win.WORDS.searching:format(self.query) }
  elseif FI.CAT[self.cat] and FI.CAT[self.cat].noItems then
    groups, notes = {}, {}
    self.results = {}
    cy = self:DrawGoldList(P, c, cw, cy)
  else
    local g, _, _ = FI.List(self.cat, fl)
    groups, notes = g, {}
    local greyed = 0
    self.results = {}
    for _, gr in ipairs(g) do for _, e in ipairs(gr.rows) do self.results[#self.results + 1] = e if not FI.CanFarm(e) and not e.rep then greyed = greyed + 1 end end end
    if greyed > 0 then notes[#notes + 1] = Win.WORDS.greyed:format(greyed) end
    if self.cat == "leather" then notes[#notes + 1] = Win.WORDS.hides end
  end
  for _, g in ipairs(groups) do
    local head = ink(P, c, 11, Skin.colors.inkTitle)
    cy = cy + 6 + put(head, c, 6, cy + 6, cw - 12, tostring(g.title):upper()) + 4
    -- The kit's group of rows (0.9.9.8.1, UI/KitParts.lua): a group's rows sit on one card, a thin line between them. The card and
    -- the lines are textures of the list's own content, under the rows.
    local Kit = Panoply.Kit
    local top, drawn = cy, 0
    for i, e in ipairs(g.rows) do
      if g.hidden and i > 8 then
        local more = ink(P, c, 10, Skin.colors.inkSoft)
        cy = cy + put(more, c, 8, cy, cw - 16, ("and %d more"):format(#g.rows - 8)) + 4
        break
      end
      if drawn > 0 then
        local ln = take(P, "listLine", c, function()
          local t = c:CreateTexture(nil, "BORDER")
          Skin.Solid(t, Skin.colors.hairline, 1)
          t:SetHeight(1)
          t.panoplyLayoutSkip, t.panoplyKit = true, "ListLine"
          return t
        end)
        ln:ClearAllPoints(); ln:SetPoint("TOPLEFT", c, "TOPLEFT", Kit.LIST.pad, -(cy - 2)); ln:SetWidth(math.max(1, cw - 2 * Kit.LIST.pad))
        ln:Show()
      end
      cy = self:DrawItemRow(P, c, cw, cy, e, g.hidden) + 3
      drawn = drawn + 1
    end
    if drawn > 0 then
      local back = take(P, "listBack", c, function()
        local t = c:CreateTexture(nil, "BACKGROUND", nil, -8)
        Skin.Round(t, Skin.RADIUS.card, Skin.TEX.RFill)
        t.panoplyLayoutSkip, t.panoplyKit = true, "ListBack"
        return t
      end)
      local col = Kit.Color("surface.1")
      back:SetVertexColor(col[1], col[2], col[3], 1)
      back:ClearAllPoints(); back:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -top); back:SetSize(cw, math.max(1, cy - top - 1))
      back:Show()
      cy = cy + Kit.LIST.gap - 3
    end
  end
  for _, n in ipairs(notes) do
    local fs = ink(P, c, 10, Skin.colors.inkSoft)
    cy = cy + 6 + put(fs, c, 6, cy + 6, cw - 12, n)
  end
  c:SetWidth(cw)
  list:SetContentHeight(cy + 8)
end

Win.NAME_LINES = 2   -- (an item name in the list takes two lines at most)
function Win:DrawItemRow(P, c, cw, cy, e, hidden)
  local on = self.key == e.key and not hidden
  local row = take(P, "item", c, function()
    local b = CreateFrame("Button", nil, c)
    b.panoplyBox = true
    b.bg, b.rim = Skin.Box(b, "S", { fill = Skin.colors.bgHigh, fillA = 1, line = Win.GOLD_SOFT })
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(28, 28)
    -- 0.9.9.8.1, the hover rule: the row shows the GAME's own tooltip of its item (its name alone for an entry the game gives no
    -- item for, such as a reputation)
    b:SetScript("OnEnter", function(self) Win.ItemTip(self, self.panoplyEntry) end)
    b:SetScript("OnLeave", function() Panoply.Icons:HideTip() end)
    return b
  end)
  row.panoplyEntry = e
  if on then row.bg:Show() row.rim:Show() else row.bg:Hide() row.rim:Hide() end
  itemIcon(row.icon, e, catIcon(e))
  local qc = Win.QUALITY[e.quality or 1] or Win.QUALITY[1]
  local count = ink(P, row, 10, Skin.colors.inkSoft)
  if count.SetWordWrap then count:SetWordWrap(false) end
  local ct = self:CountText(e)
  local ctw = math.ceil(natural(count, ct))
  local tx = 8 + 28 + 10
  local tw = cw - tx - 10 - ctw - 8
  local name = ink(P, row, 12, qc)
  -- Beside its count ("40 in bags") a name that
  -- would take more than Win.NAME_LINES lines ("Ruined / Leather / Scraps") has the row's whole width, and the count goes on the line
  -- under it, in the same words (the count gives up its column, the name is not wrapped further)
  local under = false
  if ct ~= "" then
    local n = Skin.WrapMeasure(name, tw, e.name)
    if n and n > Win.NAME_LINES then under, tw = true, cw - tx - 10 end
  end
  local nh = put(name, row, tx, 7, tw, Skin.BreakLines(name, e.name, tw))   -- (the lines drawn are the lines counted)
  local ch = 0
  if under then
    if count.SetWordWrap then count:SetWordWrap(true) end
    ch = 1 + put(count, row, tx, 7 + nh + 1, tw, ct)
  end
  local sub = ink(P, row, 10, Skin.colors.inkSoft)
  -- a scarce material under Herbs, Ore or Leather says it is a bonus find; under Scarce materials, its profession and tier. The list shows
  -- no line under a row of its own category (the item's levels are in its header on the right)
  local subText = hidden and FI.HiddenWhy(e) or (((e.cat ~= self.cat or self.query) and (e.listNote or e.sub)) or "")
  local sh = 0
  if subText ~= "" then
    -- (the lines drawn are the lines counted, and the row is as tall as those lines: Skin.TextHeight's estimate of a wrapped line is
    -- taller than the font draws, which left an empty band under a two-line note)
    local lines = Skin.BreakLines(sub, subText, tw)
    sh = put(sub, row, tx, 7 + nh + ch + 1, tw, lines)
    local n, lh = Skin.WrapMeasure(sub, tw, lines)
    if n and lh and lh > 0 then sh = math.min(sh, n * lh) end
  end
  if subText == "" then sub:Hide() end
  local h = math.max(36, math.ceil(7 + nh + ch + (sh > 0 and (1 + sh) or 0) + 7))
  row:SetSize(cw, h)
  row:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -cy)
  row.icon:ClearAllPoints() row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
  if not under then
    count:SetWidth(ctw + 2)
    count:SetPoint("RIGHT", row, "RIGHT", -8, 0)
  end
  local dim = hidden or (not on and not e.rep and not FI.CanFarm(e))
  row:SetAlpha(dim and 0.45 or 1)
  local key = e.key
  row:SetScript("OnClick", function() Win:SelectItem(key) end)
  return cy + h
end

-- Raw gold (no items): farm with no item, and the sessions you kept (your own gold an hour)
function Win:DrawGoldList(P, c, cw, cy)
  local fs = ink(P, c, 11, Skin.colors.ink)
  cy = cy + 6 + put(fs, c, 6, cy + 6, cw - 12, Win.WORDS.gold) + 8
  local H = FF.History
  local list = H and H.List() or {}
  local shown = 0
  for i = #list, 1, -1 do
    local s = list[i]
    if type(s) == "table" and tonumber(s.seconds) and s.seconds > 0 and shown < 5 then
      shown = shown + 1
      local total = (tonumber(s.value) or 0) + (tonumber(s.coin) or 0)
      local what = s.item and FF.ItemName(s.item) or "Farming"
      local line = ink(P, c, 10, Skin.colors.inkSoft)
      cy = cy + put(line, c, 8, cy, cw - 16, ("%s%s: %s, %s an hour"):format(what, s.where and (", " .. s.where) or "",
        FF.Session.Stopwatch(s.seconds), FF.Money(math.floor(total / (s.seconds / 3600))) or "?")) + 4
    end
  end
  if shown == 0 then
    local none = ink(P, c, 10, Skin.colors.inkSoft)
    cy = cy + put(none, c, 8, cy, cw - 16, Win.WORDS.goldNone) + 4
  end
  return cy
end

-------------------------------------------------------------------------------
-- RIGHT: the item, or (no item) your goals and recent farm sessions
-------------------------------------------------------------------------------
local function srcRef(s, i)
  if s.bandRow then return "band#" .. tostring(s.minLevel) .. "-" .. tostring(s.maxLevel) end
  return (s.routeID or s.title or s.zone or "?") .. "#" .. tostring(s.type) .. "#" .. tostring(i)
end
Win.SrcRef = srcRef

-- the rows "Where to get it" lists: the skinning areas grouped into one row a level band (its areas inside it), every other source a
-- row of its own, in the table's order (FI.Sources)
function Win:Rows(e, sources)
  local rows, bands = {}, {}
  for _, s in ipairs(sources) do
    if s.type == "skin" and s.band and s.minLevel and not s.title then
      local key = tostring(s.minLevel) .. "-" .. tostring(s.maxLevel)
      local b = bands[key]
      if not b then
        b = { bandRow = true, type = "skin", minLevel = s.minLevel, maxLevel = s.maxLevel, skill = s.skill, areas = {}, confidence = s.confidence,
          origin = s.origin, primary = s.primary }
        bands[key] = b
        rows[#rows + 1] = b
      end
      b.areas[#b.areas + 1] = s
    else
      rows[#rows + 1] = s
    end
  end
  -- the bands in the order of their level chip for this character: green, yellow, grey, red (the band you can farm best first)
  local rank = { green = 1, yellow = 2, grey = 3, red = 4 }
  local firstBand
  for i, r in ipairs(rows) do if r.bandRow then firstBand = firstBand or i end end
  if firstBand then
    local list = {}
    for _, r in ipairs(rows) do if r.bandRow then list[#list + 1] = r end end
    table.sort(list, function(a, b)
      local ra, rb = rank[FI.LevelColor(a.minLevel, a.maxLevel)] or 9, rank[FI.LevelColor(b.minLevel, b.maxLevel)] or 9
      if ra ~= rb then return ra < rb end
      return (a.minLevel or 0) > (b.minLevel or 0)
    end)
    local out, k = {}, 1
    for _, r in ipairs(rows) do
      if r.bandRow then out[#out + 1] = list[k] k = k + 1 else out[#out + 1] = r end
    end
    rows = out
  end
  return rows
end

-- a band's area to farm: the one on the map you stand on, else its first (the table's ranking)
function Win:BandArea(b)
  local m = C.GetPlayerPos()
  for _, s in ipairs(b.areas) do if m and s.map == m and s.route then return s end end
  for _, s in ipairs(b.areas) do if s.route then return s end end
  return b.areas[1]
end

-- the selected row, and the source Farm this farms (a band's area)
function Win:Selected(e, rows)
  local sel, si = rows[1], 1
  for i, r in ipairs(rows) do if srcRef(r, i) == self.srcRef then sel, si = r, i end end
  local src = sel
  if sel and sel.bandRow then src = self:BandArea(sel) end
  return src, si, sel
end

function Win:DrawRight()
  local f, P = self.frame, self.pools.right
  releaseAll(P)
  releaseAll(self.pools.act)
  local RK = FF.Ranking
  if self:RoutesMode() then
    f.detail:Hide() f.act:Hide() f.div2:Hide()
    RK:Draw(self)
    return
  end
  if RK then RK:Hide(self) end
  f.detail:Show() f.div2:Show()
  local RW, H = self.RW, self.paneH
  local e = self.key and FI.Get(self.key)
  local gold = not self.query and not e and FI.CAT[self.cat] and FI.CAT[self.cat].noItems
  local actH = 0
  if e or gold then
    actH = self:DrawAction(e, gold)
    f.act:Show()
  else
    f.act:Hide()
  end
  local d = f.detail
  local viewH = math.max(40, H - actH - (actH > 0 and 6 or 0))
  self.viewH = viewH   -- (the loop map fills what is left of it, Win:DrawSelected)
  d:ClearAllPoints() d:SetPoint("TOPLEFT", f.right, "TOPLEFT", 0, 0) d:SetSize(RW, viewH)
  local c = d.content
  local cw = RW - 16
  local y = 4
  self.breaks = {}   -- (the bottoms of the blocks drawn: the header, the selected loop, each source row)
  if gold then
    y = self:DrawGoldDetail(P, c, cw, y)
  elseif not e then
    y = self:DrawHome(P, c, cw, y)
  else
    y = self:DrawItem(P, c, cw, y, e)
  end
  -- A list taller than its room ends at a whole row above the target and Farm this, not half a row cut under them (it
  -- scrolls for the rest)
  if y + 8 > viewH then
    local best = 0
    for _, b in ipairs(self.breaks) do if b + Win.BREAK_PAD <= viewH and b > best then best = b end end
    if best >= viewH * 0.5 then d:SetSize(RW, best + Win.BREAK_PAD) end
  end
  self.breaks = nil
  c:SetWidth(cw)
  d:SetContentHeight(y + 8)
end
Win.BREAK_PAD = 0   -- (the list ends exactly where the next row begins; 4 px showed a sliver of a taller row)

function Win:DrawGoldDetail(P, c, cw, y)
  local head = ink(P, c, 16, Skin.colors.ink)
  y = y + put(head, c, 4, y, cw - 8, "Raw gold") + 6
  local fs = ink(P, c, 11, Skin.colors.inkSoft)
  y = y + put(fs, c, 4, y, cw - 8, "Any camp you can kill quickly pays in coin and vendor items. Farming counts your coin and every item you loot, "
    .. "valued by one price rule, and shows your own gold an hour once it has 5 minutes of data.") + 8
  return y
end

-- no item picked: Your goals ("have N of item", farmGoals) and Recent farm sessions (the farm history, newest first)
function Win:DrawHome(P, c, cw, y)
  y = self:Heading(P, c, cw, y, Win.WORDS.goals)
  local goals = FF.Goals()
  if #goals == 0 then
    local fs = ink(P, c, 11, Skin.colors.inkSoft)
    y = y + put(fs, c, 4, y, cw - 8, Win.WORDS.noGoals) + 10
  end
  for _, g in ipairs(goals) do
    local st = FF.GoalState(g)
    local ob, ow = linkButton(P, c, Win.WORDS.open, nil, function() Win:Open(g.item) end)
    local rb, rw = linkButton(P, c, Win.WORDS.remove, nil, function() FF.SetGoal(g.item, 0) end)
    local fs = ink(P, c, 11, Skin.colors.ink)
    local tw = cw - 8 - ow - rw - 24
    local h = put(fs, c, 4, y, tw, dotLines(fs, Win.WORDS.goal:format(st.name, st.have, st.n or 0), tw))
    ob:SetPoint("TOPLEFT", c, "TOPLEFT", 4 + tw + 10, -y)
    rb:SetPoint("TOPLEFT", c, "TOPLEFT", 4 + tw + 10 + ow + 12, -y)
    y = y + math.max(h, ob:GetHeight()) + 6
  end
  y = y + 8
  y = self:Heading(P, c, cw, y, Win.WORDS.recent)
  local lines = FF.Session and FF.Session.RecentLines and FF.Session.RecentLines(5) or {}
  if #lines == 0 then
    local fs = ink(P, c, 11, Skin.colors.inkSoft)
    y = y + put(fs, c, 4, y, cw - 8, Win.WORDS.noRecent) + 6
  end
  for _, l in ipairs(lines) do
    local fs = ink(P, c, 11, Skin.colors.ink)
    y = y + put(fs, c, 4, y, cw - 8, dotLines(fs, l, cw - 8)) + 6
  end
  -- Sharing: "Share the paths I walk while farming", its own switch, OFF by default, with its exact words
  -- (PathRecord.lua PR.TITLE / PR.TEXT); beside it "Share anonymous farm counts" when that one is shown (History.lua H.SHARE_SHOWN)
  local PR, H = FF.PathRecord, FF.History
  if PR then
    y = y + 8
    y = self:Heading(P, c, cw, y, Win.WORDS.sharing)
    y = self:DrawShare(P, c, cw, y, PR.TITLE, PR.TEXT, PR.On(), function() PR.SetOn(not PR.On()) Win:Redraw() end, PR.OFF_NOTE)
    if H and H.ShareShown() then
      y = self:DrawShare(P, c, cw, y + 4, H.SHARE_TITLE, H.SHARE_TEXT, H.ShareOn(), function() H.SetShare(not H.ShareOn()) Win:Redraw() end)
    end
  end
  return y
end

-- one sharing switch: the switch, its title, Off / On, its words, and a note under them -> the new y
function Win:DrawShare(P, c, cw, y, title, text, on, onClick, note)
  local b = take(P, "shareSwitch", c, function()
    local x = CreateFrame("Button", nil, c)
    x.track = x:CreateTexture(nil, "ARTWORK")
    Skin.Round(x.track, 9, Skin.TEX.RFill)
    x.track:SetAllPoints(x)
    x.knob = x:CreateTexture(nil, "OVERLAY")
    Skin.Round(x.knob, 7, Skin.TEX.RFill)
    x.knob:SetSize(14, 14)
    return x
  end)
  b:SetSize(36, 20)
  b:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -(y + 1))
  local tc = on and hx("#8a6d2f") or hx("#3a4655")
  b.track:SetVertexColor(tc[1], tc[2], tc[3], 1)
  local kc = on and hx("#f4e3b5") or hx("#9aa6b2")
  b.knob:SetVertexColor(kc[1], kc[2], kc[3], 1)
  b.knob:ClearAllPoints() b.knob:SetPoint("LEFT", b, "LEFT", on and 19 or 3, 0)
  b:SetScript("OnClick", onClick)
  b.tip, b.tipBody = title, text
  Skin.Tooltip(b, title, text)
  local x = 4 + 36 + 12
  local w = cw - x - 4
  -- (size 13: a size-12 text in this colour shares the pool with the headings, whose type face is the heading face)
  local t = ink(P, c, 13, Skin.colors.heading)
  local yy = y + put(t, c, x, y, w, title) + 2
  local st = ink(P, c, 10, Skin.colors.inkSoft)
  yy = yy + put(st, c, x, yy, w, on and Win.WORDS.on or Win.WORDS.off) + 4
  local body = ink(P, c, 11, Skin.colors.ink)
  -- (a long paragraph: its height measured a little narrower, so a line the font draws wider than measured never runs into the note)
  yy = yy + math.max(put(body, c, x, yy, w, text), TH(body, math.floor(w * 0.8))) + 4
  if note then
    local n = ink(P, c, 10, Skin.colors.inkSoft)
    yy = yy + put(n, c, x, yy, w, note) + 4
  end
  return yy + 6
end

-- the header: icon, name, the item's line, IN BAGS and IN BANK*
function Win:DrawHeader(P, c, cw, y, e)
  local icon = take(P, "hicon", c, function() local t = c:CreateTexture(nil, "ARTWORK") return t end)
  icon:SetSize(40, 40)
  icon:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -y)
  itemIcon(icon, e, catIcon(e))
  -- (the picked item's big picture: its own tooltip under the mouse, as on its row in the list)
  Panoply.Icons:Attach(icon, FI.LearnedID(e), { name = e.name })   -- (no item id: no hover area)
  local boxW, gap = 66, 8
  local bank, t = 0, nil
  if not e.rep then bank, t = FI.Bank(e) end
  local haveW = e.rep and 0 or t and (2 * boxW + gap) or boxW
  local tx = 4 + 40 + 12
  local tw = cw - tx - haveW - 12
  local qc = Win.QUALITY[e.quality or 1] or Win.QUALITY[1]
  local name = ink(P, c, 16, qc)
  local nh = put(name, c, tx, y + 2, tw, e.name)
  -- (0.9.9.9 integration: a pane this narrow (the wide page at 820 px with large text) left the name 73 px beside the two boxes, one
  -- word to a line, four lines. A name that would take more than two lines beside the boxes has the whole width and the boxes
  -- go on a line of their own under it, in the pane's own order.)
  local stacked = false
  if not e.rep and tw > 0 then
    local oneLine = put(name, c, tx, y + 2, 9999, e.name)
    if oneLine > 0 and nh > oneLine * 2 + 1 then
      stacked = true
      tw = cw - tx - 12
    end
    nh = put(name, c, tx, y + 2, tw, e.name)
  end
  local sub = ink(P, c, 10, Skin.colors.inkSoft)
  local sh = put(sub, c, tx, y + 2 + nh + 2, tw, e.header or "")
  local h = math.max(40, nh + sh + 6)
  local boxTop = y
  if stacked then boxTop = y + h + 6 end
  if not e.rep then
    local boxH = 44
    -- A bank never opened gets no IN BANK* box (we have not seen it); a bank
    -- seen with none of the item says "None", never the digit 0; a count above 0 is the number. IN BAGS is unchanged (0 included).
    local boxes = { { FI.Bags(e), Win.WORDS.inBags } }
    if t then boxes[2] = { bank > 0 and bank or Win.WORDS.noneInBank, Win.WORDS.inBank } end
    for i, v in ipairs(boxes) do
      local b = boxFrame(P, "have", c, Skin.colors.card, hx("#2c3847"))
      if stacked then b:SetPoint("TOPLEFT", c, "TOPLEFT", tx + (i - 1) * (boxW + gap), -boxTop)
      else b:SetPoint("TOPRIGHT", c, "TOPRIGHT", -4 - (#boxes - i) * (boxW + gap), -y) end
      b.panoplyHave = v[2]
      local n = ink(P, b, 14, Skin.colors.ink)
      if n.SetWordWrap then n:SetWordWrap(false) end
      n:SetText(tostring(v[1]))
      n:SetWidth(boxW - 6) if n.SetJustifyH then n:SetJustifyH("CENTER") end
      n:SetPoint("TOP", b, "TOP", 0, -4)
      local l = ink(P, b, 8, Skin.colors.inkSoft)
      if l.SetWordWrap then l:SetWordWrap(false) end
      l:SetText(v[2]) l:SetWidth(boxW - 6) if l.SetJustifyH then l:SetJustifyH("CENTER") end
      boxH = math.max(boxH, math.ceil(4 + TH(n) + 1 + TH(l) + 4))
      l:SetPoint("TOP", b, "TOP", 0, -(4 + math.ceil(TH(n)) + 1))
      b.panoplyBoxH = true
      if i == 2 then Skin.Tooltip(b, "In bank", "As of your last bank visit.") end
    end
    for _, o in ipairs(P.used) do if o.panoplyBoxH then o:SetSize(boxW, boxH) o.panoplyBoxH = nil end end
    if stacked then h = h + 6 + boxH else h = math.max(h, boxH) end
  end
  return y + h + 10
end

-- a coloured note box (the vendor note, the scarce note): -> new y
function Win:DrawNote(P, c, cw, y, style, head, text)
  local st = style == "vendor" and Win.CALLOUT or Win.INFO
  local b = boxFrame(P, "note:" .. style, c, st.fill, st.line, "M")
  local fs = ink(P, b, 11, st.text)
  local line = (Skin.Code(st.head) .. head .. "|r ") .. text
  local h = put(fs, b, 12, 9, cw - 8 - 24, line)
  b:SetSize(cw - 8, math.ceil(h + 18))
  b:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -y)
  return y + h + 18 + 10
end

function Win:Heading(P, c, cw, y, text, note)
  local fs = ink(P, c, 12, Skin.colors.inkTitle)
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  local w = math.ceil(natural(fs, text))
  -- (no note beside it: the heading has the line's whole width; the heading face's small capitals can draw wider than measured)
  fs:SetWidth((note and note ~= "") and (w + 2) or math.max(w + 2, cw - 8))
  fs:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -y)
  local h = TH(fs)
  if note and note ~= "" then
    local n = ink(P, c, 9, Skin.colors.inkSoft)
    local nh = put(n, c, 4 + w + 12, y + 3, cw - 8 - w - 12, note)
    h = math.max(h, nh + 3)
  end
  return y + h + 8
end

-- "How it works": cards two to a row
function Win:DrawHow(P, c, cw, y, how)
  y = self:Heading(P, c, cw, y, Win.WORDS.how)
  local colW = math.floor((cw - 8 - 8) / 2)
  local i = 1
  while how[i] do
    local rowH = 0
    local cards = {}
    for k = 0, 1 do
      local it = how[i + k]
      if it then
        local b = boxFrame(P, "how", c, Skin.colors.bgMid, hx("#2c3847"))
        local t = ink(P, b, 12, Skin.colors.ink)
        local th = put(t, b, 10, 7, colW - 20, it[1])
        local s = ink(P, b, 10, Skin.colors.inkSoft)
        local sh = put(s, b, 10, 7 + th + 2, colW - 20, it[2])
        rowH = math.max(rowH, th + sh + 16)
        cards[#cards + 1] = { b, k }
      end
    end
    for _, cd in ipairs(cards) do
      cd[1]:SetSize(colW, math.ceil(rowH))
      cd[1]:SetPoint("TOPLEFT", c, "TOPLEFT", 4 + cd[2] * (colW + 8), -y)
    end
    y = y + math.ceil(rowH) + 8
    i = i + 2
  end
  return y + 2
end

-- the chips of a source: level, skill, chance, confidence -> { { text, style } }. One short form each: "Level 21–25", "Skinning 125".
function Win:Chips(s, e)
  local out = {}
  if s.type == "skin" or s.type == "mob" or (s.type == "node" and s.minLevel) then
    if s.minLevel then out[#out + 1] = { "Level " .. FI.Span(s.minLevel, s.maxLevel), FI.LevelColor(s.minLevel, s.maxLevel) } end
  elseif s.level == "here" then
    local L = (Panoply.State and Panoply.State.level) or 1
    out[#out + 1] = { "Level " .. L, "green" }
  elseif s.type == "dungeon" then
    out[#out + 1] = { "Any level", "grey" }
  end
  if s.skill and s.skill[1] and s.skillReported then
    out[#out + 1] = { ("%s %d (reported)"):format(s.skill[1], s.skill[2] or 1), "amber" }
  elseif s.skill and s.skill[1] and s.type ~= "vendor" and s.type ~= "auction" then
    local have = FI.Skill(s.skill[1])
    local need = math.max(1, s.skill[2] or 1)
    out[#out + 1] = { s.skill[1] .. " " .. need, (have and have >= need) and "green" or "red" }
  end
  if s.type == "mob" and s.chance and s.chance > 0 then out[#out + 1] = { "~" .. FF.PctText(s.chance) .. "% a kill", "blue" } end
  if s.type == "vendor" then out[#out + 1] = { s.caps and s.vendorCopper and ("Caps value at " .. FF.Money(s.vendorCopper)) or "Buy", s.caps and "amber" or "blue" } end
  if FI.Flagged(s.routeID) then out[#out + 1] = { "Flagged", "amber" } end
  if s.winding then out[#out + 1] = { "Winding path", "grey" } end   -- (the route check: a leg walks 2x to 3x its straight line)
  if not s.bandRow and s.type ~= "auction" then
    local cw = FI.ConfWord(s)
    local sub = self:SourceSub(s, e)
    if cw and not sub:find(cw, 1, true) then out[#out + 1] = { cw, cw == FI.WORDS.reported and "amber" or "grey" } end
  end
  return out
end

-- a source's first line and second line in words
function Win:SourceTitle(s)
  if s.bandRow then return Win.WORDS.band:format(FI.Span(s.minLevel, s.maxLevel) or "?") end
  if s.type == "auction" then return Win.WORDS.auction end
  if s.title then return s.title end
  if s.type == "node" then return ("%s · %s"):format(s.node or "?", s.zone or "?") end
  return s.zone or "?"
end
-- a mob camp of our old Classic data (World.lua, the quest data's droppers) shown as it is: no guide's route or spots
function Win.ClassicCamp(s) return s ~= nil and s.type == "mob" and s.old == true and not s.routeKind end
function Win:SourceSub(s, e)
  if s.bandRow then
    local z = {}
    for _, a in ipairs(s.areas) do z[#z + 1] = a.zone or "?" end
    return table.concat(z, ", ")
  end
  if s.type == "auction" then return Win.WORDS.lastScan end
  if s.sub then return s.sub end
  if s.type == "skin" then
    local u = table.concat(s.units or {}, ", ")
    return u .. ((s.count and s.count > 0) and (" · " .. s.count .. " beasts") or "")
  elseif s.type == "node" then
    return ((s.count and s.count > 0) and (s.count .. " known spots") or "Known spots") .. ((s.origin == "public") and (" · " .. (FI.ConfWord(s) or "")) or "")
  elseif s.type == "mob" or s.type == "boss" then
    local u = table.concat(s.units or {}, ", ")
    if s.elite then u = u .. " · elite" end
    -- a camp of our old Classic data with no guide's route: the row says so where a guide's row names its site
    if Win.ClassicCamp(s) then return Win.WORDS.classicCamp .. (u ~= "" and (" · " .. u) or "") end
    return u
  end
  return ""
end

-- one source row (a button that selects it) -> new y
function Win:DrawSource(P, c, cw, y, s, ref, on, e)
  local row = take(P, "src", c, function()
    local b = CreateFrame("Button", nil, c)
    b.panoplyBox = true
    b.bg, b.rim = Skin.Box(b, "S", { fill = Skin.colors.bgMid, fillA = 1, line = hx("#2c3847") })
    return b
  end)
  local fill = on and hx("#1b2430") or Skin.colors.bgMid
  row.bg:SetVertexColor(fill[1], fill[2], fill[3], 1)
  local line = on and Win.GOLD_SOFT or hx("#2c3847")
  row.rim:SetVertexColor(line[1], line[2], line[3], 1)
  local rw = cw - 8
  -- the badge
  local bc = Win.BADGE[s.kind or s.type] or Win.BADGE.drop
  local badge = boxFrame(P, "badge", row, bc[1], bc[1])
  local bfs = ink(P, badge, 9, bc[2])
  if bfs.SetWordWrap then bfs:SetWordWrap(false) end
  local word = s.type == "auction" and Win.WORDS.buy or FI.TYPE_WORDS[s.kind or s.type] or string.upper(s.type)
  local bw = math.max(44, math.ceil(natural(bfs, word)) + 12)
  badge:SetSize(bw, 20)
  bfs:SetWidth(bw - 6) if bfs.SetJustifyH then bfs:SetJustifyH("CENTER") end
  bfs:SetPoint("CENTER", badge, "CENTER", 0, 0)
  -- the chips
  local chips, chipsW = {}, 0
  for _, ch in ipairs(self:Chips(s, e)) do
    local f, w = chip(P, row, ch[1], ch[2], 20)
    chips[#chips + 1] = { f, w }
    chipsW = chipsW + w + 6
  end
  local tx = 8 + bw + 8
  local title = self:SourceTitle(s)
  local note = s.bandRow and Win.WORDS.areas:format(#s.areas) or nil
  local avail = s.bandRow or FI.Available(s, e)
  local t = ink(P, row, 12, avail and Skin.colors.ink or Skin.colors.dim)
  if t.SetWordWrap then t:SetWordWrap(true) end
  local titleW = math.ceil(natural(t, title))
  local noteFs, noteW
  if note then
    noteFs = ink(P, row, 9, Skin.colors.inkSoft)
    if noteFs.SetWordWrap then noteFs:SetWordWrap(false) end
    noteW = math.ceil(natural(noteFs, note)) + 2
  end
  local headW = titleW + (note and (8 + noteW) or 0)
  local below = chipsW > 0 and (rw - tx - chipsW - 8) < math.min(headW, 200)
  local tw = below and (rw - tx - 8) or (rw - tx - chipsW - 8)
  local titleBox = math.min(tw - (note and (noteW + 8) or 0), titleW + 2)
  local th = put(t, row, tx, 6, titleBox, title)
  -- (0.9.9.9 integration: the row is as tall as the lines the font draws. Skin.TextHeight counts a wrapped line taller than it is and
  -- sometimes one line too many, which left an empty band of 15 to 30 px between a two-line place name and the line under it)
  do
    local n, lh = Skin.WrapMeasure(t, titleBox, title)
    if n and lh and lh > 0 then th = math.min(th, n * lh) end
  end
  if noteFs then
    noteFs:SetWidth(noteW)
    noteFs:SetPoint("BOTTOMLEFT", t, "BOTTOMRIGHT", 8, 1)
  end
  local sub = ink(P, row, 10, Skin.colors.inkSoft)
  local subText = self:SourceSub(s, e)
  if s.notes then subText = subText ~= "" and (subText .. " · " .. s.notes) or s.notes end
  local sh = 0
  if subText ~= "" then
    -- (a list of places too long for the line names as many as fit and counts the
    -- rest, "Wetlands, Ashenvale, Hillsbrad Foothills +3 more"; anything else wraps onto more lines)
    if sub.SetWordWrap then sub:SetWordWrap(true) end
    sub.panoplyFullText, sub.panoplyCut = nil, nil
    subText = Win.CountRest(sub, subText, tw)
    sub:SetWidth(tw)
    sub:SetText(subText)
    sub:SetPoint("TOPLEFT", row, "TOPLEFT", tx, -(6 + th + 1))
    sh = TH(sub, tw)
    local n, lh = Skin.WrapMeasure(sub, tw, subText)
    if n and lh and lh > 0 then sh = math.min(sh, n * lh) end
  else sub:Hide() end
  local textH = 6 + th + (sh > 0 and (1 + sh) or 0) + 6
  local h
  if below then
    local cx = tx
    local cy = textH
    local rowH = 0
    for _, ch in ipairs(chips) do
      if cx > tx and cx + ch[2] > rw - 8 then cx, cy = tx, cy + 24 end
      ch[1]:SetPoint("TOPLEFT", row, "TOPLEFT", cx, -cy)
      cx = cx + ch[2] + 6
      rowH = cy + 20
    end
    h = math.max(36, math.ceil(rowH + 6))
  else
    h = math.max(36, math.ceil(textH))
    local cx = rw - 8
    for k = #chips, 1, -1 do
      local ch = chips[k]
      ch[1]:SetPoint("RIGHT", row, "TOPLEFT", cx, -math.min(h / 2, 6 + 10))
      cx = cx - ch[2] - 6
    end
  end
  badge:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -math.max(6, math.min(h / 2 - 10, 8)))
  row:SetSize(rw, h)
  row:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -y)
  row:SetScript("OnClick", function() Win:SelectSource(ref) end)
  if self.breaks then self.breaks[#self.breaks + 1] = y + h end
  return y + h + 5
end

-- the loop map: the zone's REAL map (PanoplyGuide UI/ZoneArt.lua: the
-- client's own map art, C_Map.GetMapArtLayers / GetMapArtLayerTextures) with the loop at its real place: the path joined in the stored
-- order and closed, the areas (each stop's Loop.CLUSTER_YARDS circle), and the numbered stops as marks. Stops are never pushed apart, so
-- the distances on it are true. Without the client's map art (an unknown map, a client without the API) the night band stands in, the
-- loop is drawn to fit it, and Win:DrawSelected says so. -> frame, stops, painted
Win.AREA_ALPHA = 0.55      -- the areas' fill (0.16 could not be seen at their true size)

Win.AREA_LINE_ALPHA = 0.95 -- each area's outline (Skin.TEX.GatherRing, the hollow ring, in the path's colour)
Win.MAP_FIT = 0.7          -- the loop's span takes at most this share of the map's width or height
Win.MAP_WHOLE = 0.92       -- a public route's or its spots' span never takes more than this share of the map's width or height (the marks fit too)
Win.MAP_ZOOM_MAX = 6       -- past "the whole zone fits"
-- the map spans the pane's width and fills the pane's height under the headings (never taller than the whole art at that
-- width: a zone's art layer is 1002 x 668); the words about the loop go under it. The art always covers the map (ZoneArt frames it
-- inside the layer, so no letterbox) and the dark top shade ZoneArt keeps for chips is off here (there are none on this map).

Win.MAP_ASPECT = 1002 / 668
Win.MAP_MIN_H = 150
-- opts (nil: a loop of our data, as before): { kind = "route" | "area" | "spawns", closed, pieceEnds = { [i] = true },
--   radii = { r } (areas: 0..1 of the map's width), marks = { i } (a route's numbered stops) }
function Win:DrawMap(P, parent, w, h, pts, caption, map, opts)
  local m = boxFrame(P, "map", parent, Win.MAP.fill, hx("#4a4330"), "M")
  m:SetSize(w, h)
  m.panoplyGapOK = true   -- (the pane's width like the source rows, but a picture: its marks sit where the stops are)
  local capH = 20
  local hh = h - capH
  local aw, ah = w - 2, hh - 1
  local xs, ys = {}, {}
  for _, p in ipairs(pts) do xs[#xs + 1] = p[1] ys[#ys + 1] = p[2] end
  local minX, maxX = math.min(unpack(xs)), math.max(unpack(xs))
  local minY, maxY = math.min(unpack(ys)), math.max(unpack(ys))
  local cx, cy = (maxX + minX) / 2, (maxY + minY) / 2
  -- the zone's own map art, made once for this map box (the box is pooled, the art stays on it)
  local pg = FF.PG()
  local ZA = pg and pg.UI and pg.UI.ZoneArt
  local art, cv = m.panoplyArt, nil
  local aw2, ah2, bx, by = aw, ah, 0, 0   -- (the painting's own size and its place in the box: smaller than the box only to show a tall route whole)
  if ZA and map then
    if not art then
      art = ZA.Create(m, aw, ah, nil, 0.01)
      m.panoplyArt = art
    end
    art:SetSize(aw, ah) art.psW, art.psH = aw, ah
    art.psFocusY = ah / 2                     -- (the loop in the middle: no chips, so no top shade to keep clear)
    if art.Top then art.Top:Hide() end
    if art.Fade then art.Fade:Hide() end
    art:ClearAllPoints() art:SetPoint("TOPLEFT", m, "TOPLEFT", 1, -1)
    art:Show()
    art.psZoom = 1
    if ZA.Paint(art, map, cx * 100, cy * 100) and art.psCanvas then
      -- The painter enlarges the art (up to 1.5 times) to put a place near the zone's edge in the middle. Where that makes a public route too
      -- big for the box, it is painted around the nearest place that needs no enlarging: the route is off the middle, but whole
      local fx, fy = cx, cy
      local shape = art.psCanvas[3] / art.psCanvas[4]
      local function focus(w0, h0, zoom)
        local bw = math.max(w0, h0 * shape) * zoom
        local ex, ey = (w0 / 2) / bw, (h0 / 2) / (bw / shape)
        return math.min(1 - ex, math.max(ex, cx)), math.min(1 - ey, math.max(ey, cy))
      end
      local tight = false
      if opts and opts.kind and ((maxX - minX) * art.psCanvas[3] > Win.MAP_WHOLE * aw or (maxY - minY) * art.psCanvas[4] > Win.MAP_WHOLE * ah) then
        tight = true
        fx, fy = focus(aw, ah, 1)
        ZA.Paint(art, map, fx * 100, fy * 100)
      end
      -- A public route or its spots that do not fit the box at "the art covers it" (a tall zone, Un'Goro or Azshara, in a short pane): the
      -- art is drawn smaller, whole-zone at the smallest, in the middle of the box, so the route shows from end to end
      if opts and opts.kind then
        local c1 = art.psCanvas
        local pad = 0
        for _, r in ipairs(opts.radii or {}) do pad = math.max(pad, r) end
        local sx = ((maxX - minX) + 2 * pad) * c1[3]
        local sy = (maxY - minY) * c1[4] + 2 * pad * c1[3]
        local k = math.min(sx > 0 and Win.MAP_WHOLE * aw / sx or 1, sy > 0 and Win.MAP_WHOLE * ah / sy or 1)
        k = math.max(k, math.min(aw / c1[3], ah / c1[4]))   -- (never smaller than the whole zone)
        if k < 1 then
          aw2, ah2 = math.min(aw, c1[3] * k), math.min(ah, c1[4] * k)
          art:SetSize(aw2, ah2) art.psW, art.psH = aw2, ah2
          art.psFocusY = ah2 / 2
          bx, by = (aw - aw2) / 2, (ah - ah2) / 2
          art:ClearAllPoints() art:SetPoint("TOPLEFT", m, "TOPLEFT", 1 + bx, -1 - by)
          if tight then fx, fy = focus(aw2, ah2, 1) end
          ZA.Paint(art, map, fx * 100, fy * 100)
        end
      end
      -- zoom so the loop fills Win.MAP_FIT of the map (measured on the first paint: the layer's size at zoom 1)
      local c1 = art.psCanvas
      local zx = (maxX - minX) > 0 and (Win.MAP_FIT * aw2) / ((maxX - minX) * c1[3]) or Win.MAP_ZOOM_MAX
      local zy = (maxY - minY) > 0 and (Win.MAP_FIT * ah2) / ((maxY - minY) * c1[4]) or Win.MAP_ZOOM_MAX
      art.psZoom = math.max(1, math.min(Win.MAP_ZOOM_MAX, zx, zy))
      if tight then fx, fy = focus(aw2, ah2, art.psZoom) end
      if ZA.Paint(art, map, fx * 100, fy * 100) then cv = art.psCanvas end
    end
  elseif art then
    art:Hide()
  end
  -- where a stop lands: on the painting (true places), else fitted to the box
  local S = {}
  if cv then
    for i, p in ipairs(pts) do S[i] = { 1 + bx + cv[1] + p[1] * cv[3], 1 + by + cv[2] + p[2] * cv[4] } end
  else
    local spanV = math.max(maxX - minX, maxY - minY, 0.18) * 1.25
    for i, p in ipairs(pts) do S[i] = { ((p[1] - cx) / spanV + 0.5) * w, ((p[2] - cy) / spanV + 0.5) * hh } end
  end
  local layer = art and art:IsShown() and art.Over or m
  local R = 9
  local kind = opts and opts.kind or nil
  local spanV = math.max(maxX - minX, maxY - minY, 0.18) * 1.25
  local pxPerMapW = cv and cv[3] or (w / spanV)   -- (pixels for the map's whole width: the painting's, else the fitted scale)
  local function areaRing(x, y, rpx)
    local a = take(P, "area", layer, function() local t = layer:CreateTexture(nil, "ARTWORK") return t end)
    if a.SetParent then a:SetParent(layer) end
    a:SetTexture(Skin.TEX.CircleMask)
    a:SetVertexColor(Win.MAP.path[1], Win.MAP.path[2], Win.MAP.path[3], Win.AREA_ALPHA)
    a:SetSize(2 * rpx, 2 * rpx)
    a:SetPoint("CENTER", m, "TOPLEFT", x, -y)
    local o = take(P, "areaLine", layer, function() local t = layer:CreateTexture(nil, "ARTWORK", nil, 1) return t end)
    if o.SetParent then o:SetParent(layer) end
    o:SetTexture(Skin.TEX.GatherRing)
    o:SetVertexColor(Win.MAP.path[1], Win.MAP.path[2], Win.MAP.path[3], Win.AREA_LINE_ALPHA)
    o:SetSize(2 * rpx, 2 * rpx)
    o:SetPoint("CENTER", m, "TOPLEFT", x, -y)
  end
  local function pathDot(px, py, size)
    if px > 2 and px < w - 2 and py > 2 and py < hh - 2 then
      -- a dark edge under each dot: the gold path can be seen on yellow ground (Westfall, the Barrens, Tanaris)
      local edge = take(P, "dotEdge", layer, function() local x = layer:CreateTexture(nil, "ARTWORK", nil, -1) return x end)
      if edge.SetParent then edge:SetParent(layer) end
      Skin.Solid(edge, Win.MAP.stop, 0.85)
      edge:SetSize(size + 3, size + 3)
      edge:SetPoint("CENTER", m, "TOPLEFT", px, -py)
      local dot = take(P, "dot", layer, function() local x = layer:CreateTexture(nil, "ARTWORK") return x end)
      if dot.SetParent then dot:SetParent(layer) end
      Skin.Solid(dot, Win.MAP.path, 1)
      dot:SetSize(size, size)
      dot:SetPoint("CENTER", m, "TOPLEFT", px, -py)
      return 1
    end
    return 0
  end
  local mw = map and C.MapSize and C.MapSize(map)
  local areaPx
  local dots = 0
  if kind == "area" then
    -- a public area: each marked spot at its own size
    for i, sp in ipairs(S) do
      local rpx = math.max(3, ((opts.radii and opts.radii[i]) or 0.02) * pxPerMapW)
      areaRing(sp[1], sp[2], rpx)
      areaPx = math.max(areaPx or 0, 2 * rpx)
    end
  elseif kind == "spawns" then
    -- a spawn map: our spawn points, a dot each (no path, no numbers)
    for _, sp in ipairs(S) do dots = dots + pathDot(sp[1], sp[2], 4) end
  elseif kind == "route" then
    -- a public route: dots every 7 px along it, piece by piece (a gap between pieces is not drawn), closed only when the guide's is
    local legs = opts.closed and #S or (#S - 1)
    local carry = 0
    for i = 1, legs do
      local a, b = S[i], S[(i % #S) + 1]
      if opts.pieceEnds and opts.pieceEnds[i] then
        carry = 0
      else
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local len = math.sqrt(dx * dx + dy * dy)
        local t = 7 - carry
        while t <= len do
          dots = dots + pathDot(a[1] + dx * t / len, a[2] + dy * t / len, 4)
          t = t + 7
        end
        carry = len - (t - 7)
      end
    end
  elseif cv and mw and mw > 0 and FF.Loop then
    -- the areas: each stop's cluster circle (Loop.CLUSTER_YARDS), on the painting only (true size needs the map's yards)
    local rpx = FF.Loop.CLUSTER_YARDS / mw * cv[3]
    areaPx = 2 * rpx
    for _, sp in ipairs(S) do areaRing(sp[1], sp[2], rpx) end
  end
  -- the path: dots along every leg in the stored order, and the closing leg back to stop 1 (with the areas
  -- drawn, the dots stop at an area's edge; the number marks stand beside the stops, so the true place and its area stay in sight)
  local clear = areaPx and (areaPx / 2 + 1) or (R + 2)
  for i = 1, (kind and 0 or #S) do
    local a, b = S[i], S[(i % #S) + 1]
    if #S > 1 then
      local dx, dy = b[1] - a[1], b[2] - a[2]
      local len = math.sqrt(dx * dx + dy * dy)
      local n = math.floor(len / 7)
      for k = 1, n - 1 do
        local t = k / n
        local px, py = a[1] + dx * t, a[2] + dy * t
        local da, db = math.sqrt((px - a[1]) ^ 2 + (py - a[2]) ^ 2), math.sqrt((px - b[1]) ^ 2 + (py - b[2]) ^ 2)
        if da > clear and db > clear and px > 2 and px < w - 2 and py > 2 and py < hh - 2 then
          local dot = take(P, "dot", layer, function() local x = layer:CreateTexture(nil, "ARTWORK") return x end)
          if dot.SetParent then dot:SetParent(layer) end
          Skin.Solid(dot, Win.MAP.path, 1)
          dot:SetSize(3, 3)
          dot:SetPoint("CENTER", m, "TOPLEFT", px, -py)
        end
      end
    end
  end
  -- the numbered stops: marks, not an order to visit them in. Two stops closer than a mark is wide would print their numbers over each
  -- other: the MARKS are nudged apart (and kept inside the map); the path and the areas stay at the true places
  local M = {}
  -- (at the Farm page's scale a 60 yd area is about 8 px across, smaller than a
  -- mark, so with the areas drawn each mark starts just above its stop instead of on it)
  local lift = (areaPx and kind ~= "area") and (R + areaPx / 2 + 2) or 0
  local markAt = {}
  if kind == "route" then markAt = opts.marks or { 1 }
  elseif kind ~= "spawns" then for i = 1, #S do markAt[i] = i end end
  for i, k in ipairs(markAt) do M[i] = { S[k][1], S[k][2] - lift } end
  local apart = 2 * R + 2
  for _ = 1, 30 do   -- (a road walked out and back has two marks on one place)
    local clear = true
    for i = 2, #M do
      for j = 1, i - 1 do
        -- (the marks are squares: two of them touch at a corner while their middles are further apart than a mark is wide)
        local dx, dy = M[i][1] - M[j][1], M[i][2] - M[j][2]
        if math.abs(dx) < apart and math.abs(dy) < apart then
          clear = false
          if math.abs(dx) >= math.abs(dy) then
            local push = (apart - math.abs(dx)) / 2 + 0.5
            if dx < 0 then push = -push end
            M[i][1], M[j][1] = M[i][1] + push, M[j][1] - push
          else
            local push = (apart - math.abs(dy)) / 2 + 0.5
            if dy < 0 then push = -push end
            M[i][2], M[j][2] = M[i][2] + push, M[j][2] - push
          end
        end
      end
    end
    for _, s in ipairs(M) do
      s[1] = math.max(R + 3, math.min(w - R - 3, s[1]))
      s[2] = math.max(R + 3, math.min(hh - R - 3, s[2]))
    end
    if clear then break end
  end
  for i, s in ipairs(M) do
    local first = i == 1
    local st = boxFrame(P, "stop", layer, first and Win.MAP.path or Win.MAP.stop, Win.MAP.path)
    st:SetSize(2 * R, 2 * R)
    st:SetPoint("CENTER", m, "TOPLEFT", s[1], -s[2])
    local n = ink(P, st, 8, first and Win.MAP.stop or Win.MAP.path)
    if n.SetWordWrap then n:SetWordWrap(false) end
    n:SetText(tostring(i)) n:SetWidth(2 * R) if n.SetJustifyH then n:SetJustifyH("CENTER") end
    n:SetPoint("CENTER", st, "CENTER", 0, 0)
  end
  local cap = boxFrame(P, "mapcap", m, Win.MAP.cap, Win.MAP.cap)
  cap:SetSize(w - 2, capH)
  cap:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", 1, 1)
  local ct = ink(P, cap, 9, hx("#d8cfae"))
  if ct.SetWordWrap then ct:SetWordWrap(false) end
  ct:SetWidth(w - 14)
  Skin.Ellipsize(ct, caption, w - 14)
  if ct.panoplyCut then ct:SetText(("%d %s"):format(#S, kind == "spawns" and "spawn points" or (kind == "area" and "spots" or "stops"))) end
  ct:SetPoint("LEFT", cap, "LEFT", 7, 0)
  -- (what was drawn, for the tests: painted on the zone's art or fitted, the canvas, each stop's place, an area's width in pixels)
  self.mapDrawn = { painted = cv ~= nil, canvas = cv, artW = aw2, artH = ah2, artX = bx, artY = by, stops = S, areaPx = areaPx, w = w, h = hh, map = map, kind = kind, marks = #M,
    dots = dots, closed = opts and opts.closed or nil }
  return m, #M, cv ~= nil
end

-- the stops of a source in their stored order (the same order Farm this gives the guide and the trail)
function Win:StopsOf(s)
  return FI.StoredOrder(s.route)
end

-- the selected loop: the map, then what it is ("Wetlands loop · 6 stops"), the beasts or the node, the count, "Flag this loop" -> new y
function Win:DrawSelected(P, c, cw, y, s, e)
  -- (the map is the main part: the pane's width, down to the pane's bottom; the words under it)
  local mw = cw - 8
  local mh = math.floor((mw - 2) / Win.MAP_ASPECT) + 20
  -- (the pane's last pixels fade while it scrolls: the map of a public route ends above them, so its credit line is not dimmed)
  local fadeH = (s.routeKind and Skin.SCROLL_FADE) or 0
  if s.farms and FF.Public then FF.Public.PickFarm(s) end
  -- a zone's several farms: a button each under the map (the one shown is gold)
  local pickH = s.farms and 30 or 0
  -- what the route passes that can kill you, under the map
  local warnText, warnH, warn = FF.Public and s.route and FF.Public.EliteLine(s) or nil, 0, nil
  if warnText then
    warn = ink(P, c, 10, Win.FLAGGED)
    if warn.SetWordWrap then warn:SetWordWrap(true) end
    warn:SetWidth(cw - 8)
    warn:SetText(warnText)
    warnH = TH(warn, cw - 8) + 6
    fadeH = s.route and Skin.SCROLL_FADE or fadeH
  end
  if self.viewH then mh = math.min(mh, self.viewH - y - 8 - fadeH - pickH - warnH) end
  mh = math.max(Win.MAP_MIN_H, mh)
  local pts = self:StopsOf(s)
  local stops = #pts
  -- The caption says what the loop is, checkably: its length in yards (Loop.Length, closed), the stops, where the stops come
  -- from ("your nodes" when any is the player's own, else the shipped Classic data)
  local len = (#pts >= 2 and s.map and FF.Loop) and FF.Loop.Length(s.map, (function()
    local out = {} for _, p in ipairs(pts) do out[#out + 1] = { x = p[1], y = p[2] } end return out end)()) or nil
  local src = s.own and Win.WORDS.mapOwn or Win.WORDS.mapOld
  -- (the stop count is in the heading beside the map: the caption says what the heading does not)
  local caption = len and len > 0 and Win.WORDS.mapCap:format(FF.Planner.Commas(len)) or Win.WORDS.mapCapNoLen
  local opts
  if s.routeKind then
    local PL = FF.Planner
    local ends = PL.PieceEnds(s.pieceN)
    opts = { kind = s.routeKind, closed = s.closed == true, pieceEnds = ends, radii = s.radii }
    if s.routeKind == "route" then
      opts.marks = PL.StopMarks(pts, s.map, ends)
      stops = #opts.marks
      local W, H = C.MapSize(s.map)
      local L = 0
      if W and H then
        for i = 1, (opts.closed and #pts or #pts - 1) do
          if not (ends and ends[i]) then
            local a, b = pts[i], pts[(i % #pts) + 1]
            L = L + math.sqrt(((b[1] - a[1]) * W) ^ 2 + ((b[2] - a[2]) * H) ^ 2)
          end
        end
      end
      local npieces = s.pieceN and #s.pieceN or 1
      caption = L <= 0 and Win.WORDS.mapCapNoLen or (npieces > 1 and Win.WORDS.mapCapPieces:format(PL.Commas(L), npieces))
        or (opts.closed and Win.WORDS.mapCap or Win.WORDS.mapCapOpen):format(PL.Commas(L))
    elseif s.routeKind == "area" then
      caption = #pts == 1 and Win.WORDS.mapCapSpot or Win.WORDS.mapCapSpots:format(#pts)
    else
      caption = Win.WORDS.mapCapSpawns:format(#pts)
    end
    -- the credit is on the map itself, in sight with it: "Route from wow-professions.com · 11,484 yd end to end", "Spawn map · 109 spawn points"
    if FF.Public then caption = ("%s · %s"):format(FF.Public.Label(s) or "", caption) end
  end
  local pickY = 0
  local m, _, painted = self:DrawMap(P, c, mw, mh, pts, caption, s.map, opts)
  m:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -y)
  if self.breaks then self.breaks[#self.breaks + 1] = y + mh + warnH + pickH + fadeH end   -- (the pane can end under the map; the words scroll)
  if s.farms then
    -- the words of the buttons: with "beasts" when they all fit on one line, else the number alone
    local words, total = {}, 0
    for pass = 1, 2 do
      total = 0
      for k, f in ipairs(s.farms) do
        local nm = (f.name or tostring(k)):gsub("^%l", string.upper)
        words[k] = f.beasts == 0 and nm or (pass == 1 and (s.grows and Win.WORDS.farmPickGrow or Win.WORDS.farmPick) or Win.WORDS.farmPickShort):format(nm, f.beasts)
        local probe = ink(P, c, 10, Skin.colors.inkSoft)
        if probe.SetWordWrap then probe:SetWordWrap(false) end
        total = total + math.ceil(natural(probe, words[k])) + 18 + 6
        probe:Hide()
      end
      if total - 6 <= cw - 8 then break end
    end
    local x = 4
    for k, f in ipairs(s.farms) do
      local word = words[k]
      local b = take(P, "farmPick", c, function()
        local btn = CreateFrame("Button", nil, c)
        btn.panoplyBox = true
        btn.bg, btn.rim = Skin.Box(btn, "S", { fill = Skin.colors.bgMid, fillA = 1, line = hx("#2c3847") })
        return btn
      end)
      local on = k == s.farmK
      local fill, line = on and hx("#1b2430") or Skin.colors.bgMid, on and Win.GOLD_SOFT or hx("#2c3847")
      b.bg:SetVertexColor(fill[1], fill[2], fill[3], 1)
      b.rim:SetVertexColor(line[1], line[2], line[3], 1)
      local fs = ink(P, b, 10, on and Skin.colors.ink or Skin.colors.inkSoft)
      if fs.SetWordWrap then fs:SetWordWrap(false) end
      local bw = math.ceil(natural(fs, word)) + 18
      if x > 4 and x + bw > cw - 4 then x = 4 pickY = pickY + 30 end
      b:SetSize(bw, 24)
      fs:SetWidth(bw - 8) if fs.SetJustifyH then fs:SetJustifyH("CENTER") end
      fs:SetPoint("CENTER", b, "CENTER", 0, 0)
      b:SetPoint("TOPLEFT", c, "TOPLEFT", x, -(y + mh + warnH + 6 + pickY))
      b:SetScript("OnClick", function() FF.Public.PickFarm(s, k) Win:DrawRight() end)
      x = x + bw + 6
    end
    pickH = pickH + pickY
  end
  if warn then warn:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -(y + mh + 6)) end
  local tx, ty, tw = 4, y + mh + warnH + pickH + 8, cw - 8
  local yy = ty
  local function line(size, color, text)
    local fs = ink(P, c, size, color)
    yy = yy + put(fs, c, tx, yy, tw, text) + 3
  end
  line(9, Skin.colors.inkSoft, Win.WORDS.selected)
  if s.routeKind and FF.Public then
    line(13, Skin.colors.ink, ("%s · %s"):format(s.zone or "?", FF.Public.Label(s)))
  else
    line(13, Skin.colors.ink, (Win.ClassicCamp(s) and Win.WORDS.campLoop or Win.WORDS.loop):format(s.zone or "?", stops))
  end
  if s.units and #s.units > 0 then line(10, Skin.colors.ink, table.concat(s.units, ", "))
  elseif s.node then line(10, Skin.colors.ink, s.node) end
  if s.type == "skin" and s.count then line(10, Skin.colors.inkSoft, Win.WORDS.beastsHere:format(s.count))
  elseif s.type == "node" and s.count then line(10, Skin.colors.inkSoft, Win.WORDS.spotsHere:format(s.count)) end
  if s.viaOurs then line(10, Skin.colors.inkSoft, ("%s per %s: not known yet"):format(e.name, s.type == "skin" and "beast" or (s.kind == "vein" and "vein" or "herb"))) end
  line(10, Skin.colors.inkSoft, (s.routeKind and FF.Public and FF.Public.SourceLine(s)) or Win.WORDS.mapSource:format(src))
  if not painted then line(10, Skin.colors.inkSoft, Win.WORDS.mapStandIn) end
  -- the flag link
  local flagged = FI.Flagged(s.routeID)
  local lb, lw = linkButton(P, c, flagged and Win.WORDS.unflag or Win.WORDS.flag, nil, function() FI.Flag(s.routeID) end)
  Skin.Tooltip(lb, flagged and "Unflag this loop" or "Flag this loop", "Tell yourself this loop is wrong or poor: it is marked and moved down the list. Saved for you only.")
  lb:SetPoint("TOPLEFT", c, "TOPLEFT", tx, -yy)
  yy = yy + lb:GetHeight() + 2
  if flagged then line(10, Win.FLAGGED, Win.WORDS.flagged) end
  return yy + 8
end

-- why: the plain words of Planner.lua PL.Why
function Win:DrawNoRoute(P, c, cw, y, why)
  local b = boxFrame(P, "noroute", c, hx("#10161d"), hx("#5d6b7a"), "M")
  local fs = ink(P, b, 11, Skin.colors.inkSoft)
  local text = Skin.Code(Skin.colors.ink) .. Win.WORDS.noGuide .. "|r " .. why
  local h = put(fs, b, 14, 10, cw - 8 - 28, text)
  b:SetSize(cw - 8, math.ceil(h + 20))
  b:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -y)
  return y + h + 20 + 10
end

function Win:DrawItem(P, c, cw, y, e)
  y = self:DrawHeader(P, c, cw, y, e)
  local sources = FI.Sources(e)
  local vend
  for _, s in ipairs(sources) do if s.type == "vendor" and s.vendorCopper and s.vendorCopper > 0 then vend = vend or s end end
  if e.info then
    y = self:DrawNote(P, c, cw, y, "info", e.info.head, e.info.text)
  elseif vend and not e.forever then
    local who = vend.graphed and (FF.ItemsForever.GRAPHED.name .. " in " .. "Powderfuse Port (Riverglades)") or "A vendor"
    local price = FF.Money(vend.vendorCopper)
    local text = vend.graphed and (("%s sells %s for %s each with no stock limit (reported by several players and sites). Nobody will pay much more "
      .. "than that, so farming it is worth at most %s each, and often far less on the auction house."):format(who, e.name, price, price))
      or (("A vendor sells %s for %s each. Nobody will pay much more than that, so farming it is worth at most that."):format(e.name, price))
    y = self:DrawNote(P, c, cw, y, "vendor", Win.WORDS.vendorHead, text)
  end
  if e.how then y = self:DrawHow(P, c, cw, y, e.how) end
  if e.rep then
    local st = FI.Standing(e.name)
    if st then
      local fs = ink(P, c, 11, Skin.colors.ink)
      y = y + put(fs, c, 4, y, cw - 8, Win.WORDS.standing:format(st)) + 8
    end
  end
  local rows = self:Rows(e, sources)
  local whereNote = e.whereNote
  if not whereNote then
    local nSkin, nMob, nNode, auction, guide = 0, 0, 0, false, false
    for _, s in ipairs(sources) do
      if s.type == "mob" and (s.routeKind == "route" or s.routeKind == "area") and not s.otherGame then guide = true end
      if s.type == "skin" and not s.title then nSkin = nSkin + 1 elseif s.type == "mob" and not s.extra then nMob = nMob + 1 elseif s.type == "node" then nNode = nNode + 1 end
      if s.type == "auction" then auction = true end
    end
    if nSkin > 0 then whereNote = Win.WORDS.skinAreas:format(nSkin) .. (auction and (" · " .. Win.WORDS.auctionNote) or "")
    elseif nMob > 0 and nNode == 0 and not guide and not e.forever then whereNote = "mob camps, our data" end
  end
  y = self:Heading(P, c, cw, y, Win.WORDS.where, whereNote)
  if #rows == 0 then
    local fs = ink(P, c, 11, Skin.colors.inkSoft)
    return y + put(fs, c, 4, y, cw - 8, e.crafted and "Crafted, not farmed: no farm spot for it." or "Our data names no source for this item yet.") + 8
  end
  if self.breaks then self.breaks[#self.breaks + 1] = y end
  local src, si = self:Selected(e, rows)
  if src and src.route then y = self:DrawSelected(P, c, cw, y, src, e) end
  if self.breaks then self.breaks[#self.breaks + 1] = y end
  -- the first FI.SHOWN rows, and every way to buy it (a vendor is always listed: it caps what farming is worth)
  local more = 0
  for i, s in ipairs(rows) do
    if i <= FI.SHOWN or self.showAll or s.type == "vendor" or s.type == "auction" then
      y = self:DrawSource(P, c, cw, y, s, srcRef(s, i), i == si, e)
    else
      more = more + 1
    end
  end
  if more > 0 or self.showAll then
    local lb = linkButton(P, c, self.showAll and Win.WORDS.showFewer or Win.WORDS.showAll:format(#rows), nil, function()
      Win.showAll = not Win.showAll
      Win:Redraw()
    end)
    lb:SetPoint("TOPLEFT", c, "TOPLEFT", 6, -y)
    y = y + lb:GetHeight() + 8
  end
  -- a source the farm guide cannot be made for says why, in plain words (Planner.lua PL.Why); one it can (a loop, a camp, a run, the
  -- auction house) says nothing more
  local why = src and FF.Planner and FF.Planner.Why and FF.Planner.Why(e, src)
  if why then y = self:DrawNoRoute(P, c, cw, y, why) end
  self.sel = src
  return y
end

-- the bottom bar: the target box, Farm this and the note -> its height
function Win:DrawAction(e, gold)
  local f = self.frame
  local act, q, btn, note = f.act, f.qty, f.farm, f.note
  local RW = self.RW
  local writ = e and e.tracks == "writs"
  local can = (e and not e.rep and not (e.crafted and #e.sources == 0)) or gold
  q.label:SetText(Win.WORDS.target)
  q.opt:SetText(Win.WORDS.optional)
  local lw = math.ceil(natural(q.label, Win.WORDS.target))
  local ow = math.ceil(natural(q.opt, Win.WORDS.optional))
  local qw = 10 + lw + 6 + ow + 6 + 46 + 8
  q:SetSize(qw, 38)
  q.label:SetWidth(lw + 2) q.opt:SetWidth(ow + 2)
  q.label:ClearAllPoints() q.label:SetPoint("LEFT", q, "LEFT", 10, 0)
  q.opt:ClearAllPoints() q.opt:SetPoint("LEFT", q, "LEFT", 10 + lw + 6, 0)
  q.box:ClearAllPoints() q.box:SetPoint("LEFT", q, "LEFT", 10 + lw + 6 + ow + 6, 0)
  btn.label:SetText(gold and Win.WORDS.goldStart or Win.WORDS.farm)
  local bw = Skin.FitButton(btn, 110, 220)
  btn:SetHeight(36)
  -- (0.9.9.9 integration: on the Wide page at 820 px the detail pane is 297 px; the target box and Farm this then ran to the pane's
  -- very edge, touching the window's corner bracket. The number box gives up the few pixels it takes to leave the pane's edge clear.)
  local boxW = 46
  if not gold then
    local over = (qw + 10 + bw) - (RW - 10)
    if over > 0 then boxW = math.max(34, 46 - over) qw = qw - (46 - boxW) q:SetSize(qw, 38) end
  end
  q.box:SetSize(boxW, 26)
  if can then btn:SetEnabledLook(true) btn:SetSelected(true) else btn:SetEnabledLook(false) end
  -- the target starts blank on every item: it is a note, never a cap
  if e and self.lastKey ~= e.key then
    self.lastKey = e.key
    q.box:SetText("")
  end
  local text = writ and Win.WORDS.writNote or (gold and Win.WORDS.goldNote) or Win.WORDS.farmNote
  -- the "*" footnote only under a header that shows IN BANK* (a bank seen at least once: Win:DrawHeader)
  if not gold and e and not e.rep and select(2, FI.Bank(e)) then text = text .. " " .. Win.WORDS.bankFoot end
  if gold then q:Hide() else q:Show() end
  local noteX = (gold and 0 or (qw + 10)) + bw + 14
  local noteW = RW - noteX - 4
  local h
  act:ClearAllPoints()
  -- beside Farm this only when the note reads as ONE line there (in a wide window it was squeezed into three lines beside
  -- the button, the bank footnote jammed in the corner); else it has its own line above the target and Farm this
  if noteW >= 150 and math.ceil(natural(note, text)) <= noteW then
    local nh = Skin.FitText(note, noteW, text)
    h = math.max(38, nh) + 16
    act:SetSize(RW, h)
    act:SetPoint("BOTTOMLEFT", f.right, "BOTTOMLEFT", 0, 0)
    note:ClearAllPoints() note:SetPoint("LEFT", act, "LEFT", noteX, -4)
    note:SetWidth(noteW)
    q:ClearAllPoints() q:SetPoint("LEFT", act, "LEFT", 0, -4)
    btn:ClearAllPoints() btn:SetPoint("LEFT", act, "LEFT", (gold and 0 or (qw + 10)), -4)
  else
    local nh = Skin.FitText(note, RW - 8, text)
    h = 12 + nh + 8 + 38 + 6
    act:SetSize(RW, h)
    act:SetPoint("BOTTOMLEFT", f.right, "BOTTOMLEFT", 0, 0)
    note:ClearAllPoints() note:SetPoint("TOPLEFT", act, "TOPLEFT", 4, -12)
    q:ClearAllPoints() q:SetPoint("BOTTOMLEFT", act, "BOTTOMLEFT", 0, 4)
    btn:ClearAllPoints() btn:SetPoint("BOTTOMLEFT", act, "BOTTOMLEFT", (gold and 0 or (qw + 10)), 5)
  end
  f.actLine:ClearAllPoints() f.actLine:SetPoint("TOPLEFT", act, "TOPLEFT", 0, 0) f.actLine:SetSize(RW, 1)
  return h
end

-- Farm this: the farm guide for the selected source (Items.lua FI.FarmThis), then the menu closes so the guide window shows. Best routes
-- has no Farm this (its rows have no action of their own): nothing starts there.
function Win:FarmThis()
  if self:RoutesMode() then return nil end
  local e = self.key and FI.Get(self.key)
  local gold = not self.query and not e and FI.CAT[self.cat] and FI.CAT[self.cat].noItems
  if gold then
    if FF.Session then FF.Session:Start(nil, nil, nil, nil) end
    self:Close()
    return true
  end
  if not e then return nil end
  local rows = self:Rows(e, FI.Sources(e))
  local s = self:Selected(e, rows)
  local target = self.frame and self.frame.qty.box:GetText()
  local ok, why = FI.FarmThis(e, s, target)
  if why then Panoply:Print(why) end   -- (no guide for this source: what is counted, and why there is no guide)
  if ok then self:Close() end
  return ok, why
end

local function redraw() if Win.frame and menuShowsPage() then Win:Redraw() end end
Panoply:Listen("FARM_ITEMS_CHANGED", redraw)
Panoply:Listen("FARM_GOALS_CHANGED", redraw)
Panoply:Listen("FARM_SESSION_CHANGED", redraw)
-- (at the bank the bank cache's own FARM_ITEMS_CHANGED redraws: one drawing, not two)
Panoply:On("BAG_UPDATE_DELAYED", function() if Win.frame and menuShowsPage() and not FI.atBank then Win:Redraw() end end)
