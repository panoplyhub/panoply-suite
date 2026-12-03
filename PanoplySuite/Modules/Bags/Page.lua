-- The Bags page of the main window.
-- Everything about the bag, bank and guild bank windows
-- in one place, in plain words:
--   Windows and looks        the layout (blocks or one bag), outlines, slot colors, auto-place, Panoply Suite's bank and guild bank windows, the game's own windows
--   Your bags                what each bag is for (only what the bag can hold is offered)
--   Your bank                the same for the bank and its bags, once a banker was visited
--   Guild bank tabs          the same for the guild bank's tabs, once it was opened
--   Categories and colors    a color per category (a row of colors, and the game's color picker where it has one), two sets of
--                            colors (Standard, High contrast), and categories of the player's own
--   Start over               everything back as it first was
-- Each part is a section of the shared kit (Kit.Section): its header opens and closes it, and Reset view puts them back.
-- The page registers itself in the catalogue (as the Field Kit page does); Cat.ORDER puts it next to Muster in Account. Its data and rules are in
-- Modules/Bags/Categories.lua; this file only draws them. The gear on the bag, bank and guild bank windows opens it.
local ADDON, Panoply = ...
local Menu, Skin, C, Cat, Kit = Panoply.Menu, Panoply.Skin, Panoply.Compat, Panoply.Catalog, Panoply.Kit
local Cats = Panoply.BagCats
local SP, TH = Skin.SP, Skin.TextHeight
local ceil, max, min = math.ceil, math.max, math.min
local Page = {}
Panoply.BagsPage = Page

Page.KEY = Cats.PAGE
Page.SWATCH = 18          -- a color in a category's row
Page.NAME_W = 176         -- a category's name ("Armor and weapons" at 1.3x text; 150 cut it with "...")
Page.DROP_W = 210         -- the "what is it for" choice of a bag

-------------------------------------------------------------------------------
-- The catalogue: the page (what each bag is for, the colors and the windows are on the page itself; the gear holds the bag window
-- and the item quality borders, moved here from Muster with the same saved keys)
-------------------------------------------------------------------------------
-- The page's line icon in the left list and its header. Every menu page has a line icon of its own from Media/Icons/J
-- (Skin.J_MENU). No bag drawing ships in that set yet, so the page wears the Sort drawing (tidying bags), which no other page
-- uses; a bag drawing of its own (tools/make_menu_icons.py) can take its place by changing this one line.
Page.ICON = "MenuBags"
if Skin.J_MENU[Page.ICON] == nil then Skin.J_MENU[Page.ICON] = "Sort" end
local page = { key = Page.KEY, nav = "account", label = "Bags", icon = Page.ICON, body = "BagsPage", module = "bags",
  oldNames = "bag bags bank guild bank categories category colors colours outline outlines inventory sort tidy",
  text = "What each bag is for, the colors and outlines, and the bank and guild bank windows.",
  help = "What each bag is for, the colors and outlines, and which bank and guild bank windows are used.",
  front = { common = { "bagReplaceDefault", "bagTooltipCounts", "glowStrength" } },
  sections = {
    -- the two sections Muster's gear had; rows and keys are the same ones, so every player's values carry over
    { key = "bags", title = "Bag window", module = "bags", rows = { { "bagReplaceDefault", "Open these instead of the game's bags" }, { "bagDragDrop", "Drag and drop items" },
        { "bagTooltipCounts", "Item counts in tooltips" },
        { type = "button", id = "action:openBags", label = "Open my bags", tip = "All your bags in one window (the B key does the same).",
          func = function() if Panoply.Bags then Panoply.Bags:Toggle("bags") end end } },
      advanced = { { "bagColumns", "Bag columns" }, { "bankColumns", "Bank columns" } } },
    { key = "borders", title = "Item quality borders", module = "glow", rows = {
        { "glowStrength", "Border strength" }, { "glowPoor", "Grey items too" }, { "glowDefaultFrames", "In the game's own windows too" },
        { "glowBadges", "Quest ! and junk coin badges" } } },
  }, controls = {} }
Page.page = page
-- Upgrade Hints (Modules/ClassGear/Hints.lua, loaded before this file) put its section beside the item quality borders in Muster's
-- gear. It is a bag feature: its arrow is drawn on bag and bank item buttons through the borders (Modules/Glow), and on quest
-- reward choices, with a line in the item's tooltip. So it follows the borders here, with the same section, rows and saved keys
-- (gearHints, gearHintTips); a build with no Bags page keeps it in Muster.
if Cat.hall and Cat.hall.sections then
  for i, s in ipairs(Cat.hall.sections) do
    if s.key == "gearhints" then
      table.remove(Cat.hall.sections, i)
      local at = #page.sections + 1
      for j, ps in ipairs(page.sections) do if ps.key == "borders" then at = j + 1 end end
      table.insert(page.sections, at, s)
      Cat.reg = nil
      break
    end
  end
end
-- its place (next to Muster in Account) is in Cat.ORDER; it is added once
Cat:RegisterPage(page)

-- the on / off settings, in the order the page shows them: { key, label, tip }
Page.CHECKS = {
  { "outlines", "Draw a line around each bag",
    "In the block view, each bag's slots are shown as a block of their own, with a line around it in the color of what the bag is for, and the bag's name above it. One bag has no blocks, so this changes nothing there." },
  { "slotColors", "Color the slots of a bag that is set for something",
    "The slots of a bag you set for a kind of item wear that kind's color. Bags set to Any stay plain." },
  { "autoPlace", "Put new items into their bag for me",
    "After you loot, buy or craft something, it is moved to the bag set for its kind. Never in combat, and not while a vendor, mailbox, trade or auction window is open. Off until you turn it on." },
  { "bankWindow", "Use Panoply Suite's bank window",
    "At a banker, Panoply Suite's bank window opens in place of the game's. Turn this off to get the game's own bank window back." },
  { "guildBankWindow", "Use Panoply Suite's guild bank window",
    "At a guild bank, Panoply Suite's guild bank window opens in place of the game's. Turn this off to get the game's own guild bank window back." },
  { "gameFrames", "Use the game's own bag, bank and guild bank windows",
    "Switches everything back to the windows the game comes with. Your categories and colors are kept for when you switch back." },
}
Page.NO_GUILD_BANK = "This version of the game has no guild bank that Panoply Suite can show, so the game's own guild bank window is used."
-- The switches are this page's own controls (as "Sort characters by" is Muster's): drawn on the page itself, their one home, and
-- found by the All settings box, which opens this page. Their values are in PanoplySuiteDB.bagSettings, so a control's key here
-- ("bagSettings:outlines") names the setting for the search; it is not a saved key.
Page.CONTROL = "bagSettings:"
Page.WORDS = {
  outlines = "bag bags outline outlines line border group block around each bag",
  slotColors = "bag bags slot slots color colour colors highlight tint category",
  autoPlace = "bag bags auto place put new items loot sort automatically category",
  bankWindow = "bank window custom panoply game default frame banker",
  guildBankWindow = "guild bank window custom panoply game default frame tabs",
  gameFrames = "game default own windows frames bags bank guild bank switch back original blizzard",
}
-- How the bag and bank windows show the bags (bagSettings.layout), the first thing in Windows and looks; the same choice as the
-- toggle on the windows' toolbar
Page.LAYOUTS = { { "blocks", "Each bag as its own block" }, { "combined", "One bag, each highlighted" } }
Page.LAYOUT_LABEL = "How the bag and bank windows show your bags"
Page.LAYOUT_TIP = "Each bag as its own block, or every bag's slots in one grid with a colored line around each bag's slots. Both use the same settings. The toggle on the bag and bank windows does the same."
Page.WORDS.layout = "bag bags combined one bag single layout toggle view highlight block blocks grid big bag"
page.controls[#page.controls + 1] = { key = Page.CONTROL .. "layout", label = Page.LAYOUT_LABEL, tip = Page.LAYOUT_TIP }
if Cat.WORDS[Page.CONTROL .. "layout"] == nil then Cat.WORDS[Page.CONTROL .. "layout"] = Page.WORDS.layout end
for _, def in ipairs(Page.CHECKS) do
  page.controls[#page.controls + 1] = { key = Page.CONTROL .. def[1], label = def[2], tip = def[3] }
  if Cat.WORDS[Page.CONTROL .. def[1]] == nil then Cat.WORDS[Page.CONTROL .. def[1]] = Page.WORDS[def[1]] end
end

function Page:Showing() return Menu.frame and Menu.frame:IsShown() and Menu.current == Page.KEY and true or false end
function Page:Redraw() if self:Showing() then Menu:RefreshCurrent() end end

-------------------------------------------------------------------------------
-- The game's color picker, where the client has one (the row of colors works without it)
-------------------------------------------------------------------------------
function Page.CanPick()
  local f = _G.ColorPickerFrame
  return type(f) == "table" and (type(f.SetupColorPickerAndShow) == "function" or type(f.SetColorRGB) == "function") and type(f.GetColorRGB) == "function"
end
function Page:PickColor(key)
  if not Page.CanPick() then return false end
  local f = _G.ColorPickerFrame
  local c = Cats:Color(key)
  local r, g, b = c[1], c[2], c[3]
  local was = Cats:ColorChanged(key)
  local function apply()
    local ok, nr, ng, nb = pcall(f.GetColorRGB, f)
    if ok and type(nr) == "number" then Cats:SetColor(key, nr, ng, nb) end
  end
  local function cancel()
    if was then Cats:SetColor(key, r, g, b) else Cats:ResetColor(key) end
  end
  if type(f.SetupColorPickerAndShow) == "function" then
    f:SetupColorPickerAndShow({ r = r, g = g, b = b, hasOpacity = false, swatchFunc = apply, cancelFunc = cancel })
  else
    f.func, f.cancelFunc, f.opacityFunc, f.hasOpacity = apply, cancel, nil, false
    f:SetColorRGB(r, g, b)
    if f.Hide then f:Hide() end
    if f.Show then f:Show() end
  end
  return true
end

-------------------------------------------------------------------------------
-- Parts
-------------------------------------------------------------------------------
local function text(parent, size, token)
  local fs = Skin.Text(parent, size or 12, Kit.Color(token or "text.primary"))
  if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
  return fs
end
-- a text placed at (x, -y) of p, w wide; returns its height
local function place(fs, p, x, y, w)
  fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", p, "TOPLEFT", x, -y)
  fs:SetWidth(w)
  fs:Show()
  return ceil(TH(fs, w) or 14)
end
local function chip(parent, size)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetTexture("Interface\\Buttons\\WHITE8X8")
  t:SetSize(size or 12, size or 12)
  return t
end
local function setChip(t, col) t:SetVertexColor(col[1], col[2], col[3], 1) end

-- an input without the search glass: a plain box with a hint
local function input(parent, w, hint)
  local box = Skin.Input(parent, w, 24, hint)
  if box.icon then box.icon:Hide() end
  if box.SetTextInsets then box:SetTextInsets(8, 6, 0, 0) end
  box.placeholder:ClearAllPoints(); box.placeholder:SetPoint("LEFT", box, "LEFT", 8, 0)
  box:SetScript("OnTextChanged", function(self)
    if (self:GetText() or "") == "" then self.placeholder:Show() else self.placeholder:Hide() end
  end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  return box
end

-- one bag's row: its color, its name, and the choice of what it is for
local function bagRow(p)
  local r = { frame = CreateFrame("Frame", nil, p) }
  r.frame.panoplyGapOK = true
  r.chip = chip(r.frame, 12)
  r.chip:SetPoint("LEFT", r.frame, "LEFT", 0, 0)
  r.name = text(r.frame, 12)
  r.name:SetPoint("LEFT", r.frame, "LEFT", 20, 0)
  if r.name.SetWordWrap then r.name:SetWordWrap(false) end
  r.drop = Kit.Dropdown(r.frame, { width = Page.DROP_W, page = Page.KEY, tip = "What this bag is for",
    tipBody = "Items of this kind are sent here when you sort. A special bag is only offered what the game lets it hold.",
    items = function()
      local out = {}
      for _, key in ipairs((r.row and r.row.allowed) or {}) do
        local c = Cats:ByKey(key)
        if c then out[#out + 1] = { text = c.name, value = key, tip = c.tip } end
      end
      return out
    end,
    get = function() return r.row and r.row.cat end,
    set = function(v)
      if not r.row then return end
      local ok, why = Cats:Assign(r.row.kind, r.row.bag, v)
      if not ok and why then Panoply:Print(why) end
    end })
  r.drop:SetPoint("RIGHT", r.frame, "RIGHT", 0, 0)
  return r
end

-- one category's row: its color, its name, the row of colors, the game's picker, and Remove for one of the player's own
local function catRow(p)
  local r = { frame = CreateFrame("Frame", nil, p), swatches = {} }
  r.frame.panoplyGapOK = true
  r.chip = chip(r.frame, 16)
  r.chip:SetPoint("TOPLEFT", r.frame, "TOPLEFT", 0, -4)
  r.name = text(r.frame, 12)
  r.name:SetPoint("TOPLEFT", r.frame, "TOPLEFT", 24, -5)
  if r.name.SetWordWrap then r.name:SetWordWrap(false) end
  for i, pal in ipairs(Cats.PALETTE) do
    local b = CreateFrame("Button", nil, r.frame)
    b:SetSize(Page.SWATCH, Page.SWATCH)
    b.ring = b:CreateTexture(nil, "BACKGROUND")
    b.ring:SetTexture("Interface\\Buttons\\WHITE8X8")
    b.ring:SetAllPoints(b)
    b.ring:SetVertexColor(1, 1, 1, 1)
    b.ring:Hide()
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetTexture("Interface\\Buttons\\WHITE8X8")
    b.fill:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2); b.fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    b.fill:SetVertexColor(pal[2][1], pal[2][2], pal[2][3], 1)
    b.panoplyColor, b.panoplyColorName = pal[2], pal[1]
    Skin.Tooltip(b, pal[1], "Use this color for the category.")
    b:SetScript("OnClick", function() if r.cat then Cats:SetColor(r.cat.key, pal[2][1], pal[2][2], pal[2][3]) end end)
    b:SetScript("OnEnter", function(self) if self.panoplyShowTip then self.panoplyShowTip() end end)
    b:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
    r.swatches[i] = b
  end
  r.other = Skin.Button(r.frame, "Other", 64, 24, function() if r.cat then Page:PickColor(r.cat.key) end end, "Another color",
    "Opens the game's color picker to choose any color for this category.")
  r.remove = Skin.Button(r.frame, "Remove", 70, 24, function(self)
    if not r.cat then return end
    local key, name = r.cat.key, r.cat.name
    Kit.Ask(self, ("Remove the category %s? Bags set to it go back to Any."):format(name), "Remove", function() Cats:RemoveCustom(key) end, "Keep it")
  end, "Remove this category", "Takes this category of your own away. Bags that were set to it go back to Any.")
  r.words = text(r.frame, 11, "text.muted")
  return r
end

-------------------------------------------------------------------------------
-- The page body
-------------------------------------------------------------------------------
Page.SECTIONS = {
  { "windows", "Windows and looks" }, { "bags", "Your bags" }, { "bank", "Your bank" }, { "guild", "Guild bank tabs" },
  { "cats", "Categories and colors" }, { "reset", "Start over" },
}
Menu:RegisterTab("BagsPage", function(p)
  Page.frame = p
  p.secs, p.checks, p.rows, p.cats = {}, {}, { bags = {}, bank = {}, guild = {} }, {}
  for _, def in ipairs(Page.SECTIONS) do p.secs[def[1]] = Kit.Section(p, Page.KEY, def[1], { title = def[2], open = true }) end
  local B = {}
  for id, sec in pairs(p.secs) do B[id] = sec.body end
  -- Windows and looks
  p.layout = Skin.Segmented(B.windows, { values = Page.LAYOUTS, label = Page.LAYOUT_LABEL, tip = Page.LAYOUT_TIP,
    get = function() return Cats.Layout() end, set = function(v) Cats.SetLayout(v) end })
  p.layout.panoplyKey, p.layout.panoplySetting = Page.CONTROL .. "layout", "layout"
  for i, def in ipairs(Page.CHECKS) do
    local key = def[1]
    local b = Skin.Check(B.windows, def[2], { get = function() return Cats.Get(key) and true or false end, set = function(v) Cats.Set(key, v) end },
      function() Page:Redraw() end, def[3], false)
    b.panoplyKey, b.panoplySetting = Page.CONTROL .. key, key
    p.checks[i] = b
    p.checks[key] = b
  end
  p.noGuild = text(B.windows, 12, "text.muted")
  p.noGuild:SetText(Page.NO_GUILD_BANK)
  -- Your bags
  p.bagsIntro = text(B.bags, 12, "text.muted")
  p.bagsIntro:SetText("Pick what each bag is for. The Sort button on the bag window then sends every item to the bag for its kind. A quiver, an ammo pouch, a herb bag and other special bags only take their own items, so they are only offered what they can hold.")
  p.tidy = Skin.Button(B.bags, "Sort my bags now", 150, 26, function()
    local Bg = Panoply.Bags
    if not (Bg and Bg.active) then Panoply:Print("The bag window is off. Turn it on with the switch at the top of this page.") return end
    Bg:Sort("bags")
  end, "Sort my bags now", "Sends every item to the bag set for its kind, then puts each bag in order. Not in combat.")
  -- Your bank, Guild bank tabs
  p.bankNote = text(B.bank, 12, "text.muted")
  p.guildNote = text(B.guild, 12, "text.muted")
  -- Categories and colors
  p.catsIntro = text(B.cats, 12, "text.muted")
  p.catsIntro:SetText("Click a color to give it to a category. A category of your own takes the items whose name or kind has one of your words, for example: potion, elixir.")
  p.presets = {}
  for i, name in ipairs(Cats.PRESET_ORDER) do
    p.presets[i] = Skin.Button(B.cats, Cats.PRESET_NAME[name], 130, 26, function() Cats:SetPreset(name) end, Cats.PRESET_NAME[name],
      name == "contrast" and "A set of colors chosen to be easier to tell apart, also for players who do not see red and green well. Replaces the colors you picked."
        or "The colors Panoply Suite starts with. Replaces the colors you picked.")
    p.presets[i].panoplyPreset = name
  end
  p.addLabel = text(B.cats, 12)
  p.addLabel:SetText("Add a category of your own")
  p.addName = input(B.cats, 150, "Name")
  p.addWords = input(B.cats, 230, "Words, with commas between")
  if p.addName.SetMaxLetters then p.addName:SetMaxLetters(Cats.NAME_MAX) end
  p.add = Skin.Button(B.cats, "Add", 70, 26, function()
    local key, why = Cats:AddCustom(p.addName:GetText(), p.addWords:GetText())
    if not key then Panoply:Print(why) return end
    p.addName:SetText(""); p.addWords:SetText("")
    p.addName:ClearFocus(); p.addWords:ClearFocus()
  end, "Add this category", "Adds a category with this name. Items whose name or kind has one of the words are sent to a bag set for it.")
  -- Start over
  p.resetNote = text(B.reset, 12, "text.muted")
  p.resetNote:SetText("Puts every setting on this page back as it first was: the windows, the colors, your own categories, and what this character's bags are for. Your items are not touched.")
  p.reset = Skin.Button(B.reset, "Reset bag settings", 160, 26, function(self)
    Kit.Ask(self, "Put every bag setting, color and category back as it first was?", "Reset", function()
      Cats:ResetAll()
      Panoply:Print("Bag settings are back as they first were.")
    end, "Keep them")
  end, "Reset bag settings", "Everything on this page back as it first was. Your items are not touched.")
  p.reset.panoplyDanger = true
  p.reset:Paint("up")
  function p:Layout() return Page:Layout(self) end
end, function(p)
  for _, b in ipairs(p.checks) do b:Refresh() end
  if p.layout then p.layout:Refresh() end
end, { scroll = true })

-- the rows of one kind of bag in the section body f, drawn from y down; returns the new y
local function layoutBagRows(p, f, kind, rows, x, y, w)
  local pool = p.rows[kind]
  for i, row in ipairs(rows) do
    local r = pool[i]
    if not r then r = bagRow(f) pool[i] = r end
    r.row = row
    setChip(r.chip, Cats:Color(row.cat))
    local dw = min(Page.DROP_W, max(120, w - 200))
    r.drop:SetWidth(dw)
    local label = row.name .. (row.familyName and (" (" .. row.familyName .. ")") or "") .. (row.size and (", %d slots"):format(row.size) or "")
    r.name:SetWidth(max(40, w - dw - 20 - SP.m))
    Skin.Ellipsize(r.name, label, max(40, w - dw - 20 - SP.m))
    r.panoplyLabel = label
    local h = max(26, ceil(TH(r.name) or 14) + 6)
    r.frame:ClearAllPoints(); r.frame:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    r.frame:SetSize(w, h)
    r.drop:Refresh()
    r.frame:Show()
    y = y + h + SP.xs
  end
  for i = #rows + 1, #pool do pool[i].frame:Hide() end
  return y
end

-- Each part: the section's card at the page's left edge, its content laid out in the section's body. A part's function gets the
-- body, the left pad and the inner width, and returns the content's height; a closed section draws only its header.
Page.PARTS = {}

function Page.PARTS.windows(p, f, x, W)
  local y = SP.xs
  local s = Cats.Settings()
  local G = Panoply.GuildBank
  local guildOK = G and G.Supported() or false
  p.layout:ClearAllPoints(); p.layout:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
  y = y + p.layout:Layout(W) + SP.m
  p.layout:Refresh()
  for _, b in ipairs(p.checks) do
    local key = b.panoplySetting
    if key == "guildBankWindow" and not guildOK then
      -- 0.9.9.8 approvals: the switch waits, unexplained here; the Guild bank tabs part below says why (once, not twice on one page)
      b:Hide(); b.label:Hide(); p.noGuild:Hide()
    else
      b:Show(); b.label:Show()
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
      local _, h = b:FitLabel(W - 27)
      -- with the game's own windows on, the two Panoply Suite window switches wait
      local waits = s.gameFrames and (key == "bankWindow" or key == "guildBankWindow")
      b:SetAlpha(waits and 0.45 or 1); b.label:SetAlpha(waits and 0.45 or 1)
      b:Refresh()
      y = y + max(22, h + 6)
    end
  end
  if guildOK then p.noGuild:Hide() end
  return y
end

function Page.PARTS.bags(p, f, x, W)
  local y = SP.xs
  y = y + place(p.bagsIntro, f, x, y, W) + SP.s
  y = layoutBagRows(p, f, "bags", Cats:Rows("bags"), x, y, min(W, 520))
  p.tidy:ClearAllPoints(); p.tidy:SetPoint("TOPLEFT", f, "TOPLEFT", x, -(y + SP.xs))
  Skin.FitButton(p.tidy, 120, W)
  return y + SP.xs + p.tidy:GetHeight()
end

function Page.PARTS.bank(p, f, x, W)
  local y = SP.xs
  local bank = Cats:Rows("bank")
  if #bank == 0 then
    p.bankNote:SetText("Visit a banker once and your bank and its bags show here.")
    y = y + place(p.bankNote, f, x, y, W) + SP.xs
  else
    p.bankNote:Hide()
  end
  return layoutBagRows(p, f, "bank", bank, x, y, min(W, 520))
end

function Page.PARTS.guild(p, f, x, W)
  local y = SP.xs
  local G = Panoply.GuildBank
  local guildOK = G and G.Supported() or false
  local tabs = guildOK and Cats:Rows("guild") or {}
  if not guildOK then
    p.guildNote:SetText(Page.NO_GUILD_BANK)
    y = y + place(p.guildNote, f, x, y, W) + SP.xs
  elseif #tabs == 0 then
    p.guildNote:SetText("Open your guild bank once and its tabs show here.")
    y = y + place(p.guildNote, f, x, y, W) + SP.xs
  else
    p.guildNote:Hide()
  end
  return layoutBagRows(p, f, "guild", tabs, x, y, min(W, 520))
end

function Page.PARTS.cats(p, f, x, W)
  local y = SP.xs
  local s = Cats.Settings()
  y = y + place(p.catsIntro, f, x, y, W) + SP.s
  local changedAny = next(s.colors) ~= nil
  for _, b in ipairs(p.presets) do b:SetSelected(b.panoplyPreset == s.preset and not changedAny) end
  y = y + Skin.FlowButtons(f, p.presets, x, -y, W, SP.s, 110) + SP.m
  local list = Cats:List()
  local canPick = Page.CanPick()
  local SW = Page.SWATCH
  for i, c in ipairs(list) do
    local r = p.cats[i]
    if not r then r = catRow(f) p.cats[i] = r end
    r.cat = c
    local col = Cats:Color(c.key)
    setChip(r.chip, col)
    local nameW = min(Page.NAME_W, max(80, W - 24 - (#r.swatches * (SW + 4)) - (canPick and 70 or 0) - (c.custom and 76 or 0) - SP.m))
    r.name:SetWidth(nameW)
    Skin.Ellipsize(r.name, c.name, nameW)
    local sx = 24 + nameW + SP.m
    for k, b in ipairs(r.swatches) do
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", r.frame, "TOPLEFT", sx + (k - 1) * (SW + 4), -3)
      local pc = b.panoplyColor
      local same = math.abs(pc[1] - col[1]) + math.abs(pc[2] - col[2]) + math.abs(pc[3] - col[3]) < 0.01
      b.panoplyChosen = same
      if same then b.ring:Show() else b.ring:Hide() end
    end
    local bx = sx + #r.swatches * (SW + 4) + SP.xs
    if canPick then
      r.other:ClearAllPoints(); r.other:SetPoint("TOPLEFT", r.frame, "TOPLEFT", bx, 0)
      r.other:Show()
      bx = bx + 64 + 6
    else r.other:Hide() end
    if c.custom then
      r.remove:ClearAllPoints(); r.remove:SetPoint("TOPLEFT", r.frame, "TOPLEFT", bx, 0)
      r.remove:Show()
    else r.remove:Hide() end
    local h = max(26, ceil(TH(r.name) or 14) + 10)
    if c.custom then
      r.words:SetText((c.words or "") ~= "" and ("Words: " .. c.words) or "No words yet: nothing is sent here by itself.")
      r.words:ClearAllPoints(); r.words:SetPoint("TOPLEFT", r.frame, "TOPLEFT", 24, -h)
      r.words:SetWidth(W - 24)
      r.words:Show()
      h = h + ceil(TH(r.words, W - 24) or 13) + 2
    else r.words:Hide() end
    r.frame:ClearAllPoints(); r.frame:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    r.frame:SetSize(W, h)
    r.frame:Show()
    y = y + h + SP.xs
  end
  for i = #list + 1, #p.cats do p.cats[i].frame:Hide() end
  -- a category of the player's own
  y = y + SP.s
  y = y + place(p.addLabel, f, x, y, W) + SP.xs
  local full = #s.custom >= Cats.MAX_CUSTOM
  local nameW = min(150, max(90, math.floor((W - 76 - 2 * SP.s) * 0.4)))
  local wordsW = min(260, max(100, W - 76 - 2 * SP.s - nameW))
  p.addName:ClearAllPoints(); p.addName:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y); p.addName:SetWidth(nameW)
  p.addWords:ClearAllPoints(); p.addWords:SetPoint("TOPLEFT", f, "TOPLEFT", x + nameW + SP.s, -y); p.addWords:SetWidth(wordsW)
  p.add:ClearAllPoints(); p.add:SetPoint("TOPLEFT", f, "TOPLEFT", x + nameW + SP.s + wordsW + SP.s, -y + 1)
  p.add:SetEnabledLook(not full)
  p.add.tipBody = full and ("You can add up to %d categories of your own. Remove one to add another."):format(Cats.MAX_CUSTOM)
    or "Adds a category with this name. Items whose name or kind has one of the words are sent to a bag set for it."
  return y + 26
end

function Page.PARTS.reset(p, f, x, W)
  local y = SP.xs
  y = y + place(p.resetNote, f, x, y, W) + SP.s
  p.reset:ClearAllPoints(); p.reset:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
  Skin.FitButton(p.reset, 140, W)
  return y + p.reset:GetHeight()
end

-- 0.9.9.8 release (no line half shown at the edge): where each row of the page starts, so the scroll area stops on
-- one at the top and covers a row the bottom edge would cut (Skin.ScrollArea, area.panoplyStops)
function Page.Stops(p, area)
  local objs = {}
  local function add(o) if o then objs[#objs + 1] = o end end
  for _, def in ipairs(Page.SECTIONS) do local sec = p.secs[def[1]] add(sec and sec.card) end
  add(p.layout)
  for _, b in ipairs(p.checks or {}) do add(b) end
  for _, pool in pairs(p.rows or {}) do for _, r in ipairs(pool) do add(r.frame) end end
  for _, r in ipairs(p.cats or {}) do add(r.frame) end
  for _, b in ipairs(p.presets or {}) do add(b) end
  for _, o in ipairs({ p.bagsIntro, p.tidy, p.bankNote, p.guildNote, p.catsIntro, p.addLabel, p.addName, p.resetNote, p.reset }) do add(o) end
  return Skin.ScrollStops(area, objs)
end

function Page:Layout(p)
  local area = p.panoplyArea
  if area and not area.panoplyStops then area.panoplyStops = function(a) return Page.Stops(p, a) end end
  local W = max(300, (p.width or 600) - 4 - 14)       -- clear of the scroll bar
  local pad = 12
  local y = 0
  for _, def in ipairs(Page.SECTIONS) do
    local sec = p.secs[def[1]]
    local _, open = sec:Begin(p, 2, -y, W)
    local h = 0
    if open then h = Page.PARTS[def[1]](p, sec.body, pad, W - 2 * pad) end
    y = y + sec:Done(h) + SP.m
  end
  return y
end

-- the page follows what it shows: a setting, a bag put on or taken off, the bank or the guild bank seen for the first time
for _, msg in ipairs({ "BAG_SETTINGS_CHANGED", "INVENTORY_CHANGED", "BANK_OPENED", "GUILDBANK_REFRESHED" }) do
  Panoply:Listen(msg, function() Page:Redraw() end)
end

-- names the slash commands and older code may use for the page
for _, name in ipairs({ "BagsPage", "BagSettings", "Bag settings" }) do if Menu.ALIAS[name] == nil then Menu.ALIAS[name] = Page.KEY end end
