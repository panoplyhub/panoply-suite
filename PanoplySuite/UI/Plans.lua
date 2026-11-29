-- Panoply Suite: the Plans page. The inbox and the controls for the plans sent from the companion app (Engine/Plans.lua).
-- One entry in the left list, after Auctions. Top to bottom: Reload (out of combat only) with one status line, the active
-- plan, the saved leveling place (only during a side trip, with Resume), and the other received plans. A plan still runs
-- where it belongs (the guide window, the Class page, Professions, Go to, Auctions): each card has a button that opens that
-- home. Nothing here is a second guide.
-- Chat: /panoply plans (the page), /panoply plans list, /panoply plans reload.
local ADDON, Panoply = ...
local Menu, Skin, C, Cat = Panoply.Menu, Panoply.Skin, Panoply.Compat, Panoply.Catalog
local SP, TH = Skin.SP, Skin.TextHeight
local Plans = Panoply.Plans
local Page = {}
Panoply.PlansPage = Page

Page.PAGE = "plans"
Page.LABEL = "Plans"
Page.MAX_CARDS = 12   -- other received plans shown as cards (the list itself is kept short by Engine/Plans.lua)

-------------------------------------------------------------------------------
-- The catalogue: the page and its gear
-------------------------------------------------------------------------------
local function check(key, label, tip)
  local items = Panoply.SettingsUI.items
  local have = false
  for _, it in ipairs(items) do if it[1] == key then have = true end end
  if not have then items[#items + 1] = { key, label, tip } end
  return { key, label }
end

-- (the icon is one of the suite's own line drawings that no other page uses; a drawing of its own would need a new image file)
local page = { key = Page.PAGE, nav = "account", label = Page.LABEL, icon = "MenuTalents", body = "Plans",
  text = "Plans sent from the companion app, and what to do with them.",
  help = "The plans sent to this character from the companion app: Reload, each plan, and the page it runs on.",
  -- (the size of every window lives on Profiles only, since 0.9.5: tests/v095_foundation_tests.lua "gearpanel")
  front = { common = { "hubTakeOn" } },
  sections = {
    { key = "plans", title = "Sent plans",
      text = "The companion app on your computer sends plans to this page; the game reads them when you log in or press Reload. A leveling plan picks your guide, a talent plan becomes your plan on the Class page, and a profession plan sets that profession's plan on the Professions page. Nothing is bought, made or learned for you.",
      rows = { check("hubTakeOn", "Take on new plans by themselves", "A new plan is taken on when it is read. Off: it waits for Switch.") } },
  } }
Page.page = page

-- the page goes in after Auctions (the Account section), or before Profiles and Help when Auctions is not there; added once
do
  local at
  local have = false
  for i, p in ipairs(Cat.PAGES) do
    if p.key == page.key then have = true end
    if p.key == "auctions" then at = i + 1 end
  end
  if not at then
    at = #Cat.PAGES + 1
    for i, p in ipairs(Cat.PAGES) do if (p.key == "frames" or p.key == "profiles") and at > i then at = i end end
  end
  if not have then
    table.insert(Cat.PAGES, at, page)
    Cat[page.key] = page
    Cat.reg = nil
  end
end

Cat.WORDS.hubTakeOn = "plan plans companion app send sent guide talent profession take on switch reload"
if Panoply.Profiles and Panoply.Profiles.AddKeys then Panoply.Profiles:AddKeys({ "hubTakeOn" }) end
if Menu.ALIAS.Plans == nil then Menu.ALIAS.Plans = Page.PAGE end
if Menu.ALIAS.hub == nil then Menu.ALIAS.hub = Page.PAGE end   -- the page's key until Nov 2026 (a saved "last page" may still say it)

function Page:Open() return Menu:Open(Page.PAGE) end

-------------------------------------------------------------------------------
-- The page body: cards
-------------------------------------------------------------------------------
local function setLines(card, lines)
  for i = 1, math.max(#lines, #card.lines) do card:Line(i):SetText(lines[i] or "") end
end

local function showButton(b, on, label)
  b.panoplyFlowSkip = (not on) or nil
  if on then b:Show() else b:Hide() end
  if on and label then b.label:SetText(label) end
end

local function refreshPage() if Menu.frame and Menu.frame:IsShown() and Menu.current == Page.PAGE and not Menu.batching then Menu:RefreshCurrent() end end

-- Switch, with the question first when a replan would drop a route in progress
function Page:Switch(id, confirmed)
  local res, why = Plans:Switch(id, confirmed)
  if res == "ask" then self.askId = id
  else
    self.askId = nil
    if res ~= true and why then Panoply:Print(why) end
  end
  refreshPage()
  return res, why
end

-- the lines of one plan's card
local function planLines(v)
  local lines = { v.line }
  if v.detail then lines[#lines + 1] = v.detail end
  lines[#lines + 1] = v.statusLine
  if v.reason then lines[#lines + 1] = v.reason end
  return lines
end

-- a card for one received plan: Switch (or Start again / Continue), Save this plan, Remove, and the door to its home
local function planCard(p)
  local c = Menu.NewCard(p)
  c.label:SetText("RECEIVED PLAN")
  c.switch = c:Button("Switch", 100, "Switch", "Takes this plan on.", function() Page:Switch(c.planId) end)
  c.save = c:Button("Save this plan", 130, "Save this plan", "Keeps this one-time plan on the list so you can start it again later.", function() Plans:Save(c.planId) refreshPage() end)
  c.home = c:Button("Open the Guide", 130, "Open where this plan runs", "A plan runs on its own page; this opens it.", function() Plans:OpenHome(c.planId) end)
  c.remove = c:Button("Remove", 90, "Remove", "Takes this plan off the list.", function() Plans:Remove(c.planId) refreshPage() end)
  c.yes = c:Button("Yes, switch", 110, "Yes, switch", "Replaces your route with this plan.", function() Page:Switch(c.planId, true) end)
  c.yes.panoplyDanger = true; c.yes:Paint("up")
  c.no = c:Button("Keep things", 110, "Keep things", "Changes nothing.", function() Page.askId = nil refreshPage() end)
  return c
end

local function fillPlanCard(c, v)
  c.planId = v.id
  c.big:SetText(v.title or "")
  local asking = Page.askId == v.id
  if asking then
    setLines(c, { "This plan is a replan: it replaces your route, and the progress on the route you follow now is dropped. Switch to it?" })
  else
    setLines(c, planLines(v))
  end
  showButton(c.switch, v.canSwitch and not asking, v.switchLabel)
  showButton(c.save, v.canSave and not asking)
  showButton(c.home, not asking, v.homeLabel)
  showButton(c.remove, not asking)
  showButton(c.yes, asking)
  showButton(c.no, asking)
end

Menu:RegisterTab("Plans", function(p)
  -- the three cards at the top are sections of the page's kit (UI/Kit.lua): each folds to its header, and the page's Reset
  -- view opens them again; the received plans under them are plain cards, two side by side where there is room
  local function card(id, title)
    local c = Menu.NewCard(p, { page = Page.PAGE, id = id, title = title })
    c.full = true
    return c
  end
  local re = card("reload", "Reload")
  re.reload = re:Button("Reload", 110, "Reload", "Reads the plans sent since you logged in. Your screen reloads once. Not in combat.", function()
    local ok, why = Plans:Reload()
    if not ok and why then Panoply:Print(why) end
  end)
  local act = card("active", "Active plan")
  act.home = act:Button("Open the Guide", 130, "Open where this plan runs", "A plan runs on its own page; this opens it.", function() Plans:OpenHome(act.planId) end)
  act.pause = act:Button("Pause", 90, "Pause", "Holds this side trip where it is. Your leveling place stays saved.", function()
    local rec = Plans:ActiveRec()
    if rec and rec.status == "paused" then Plans:Continue() else Plans:Pause() end
    refreshPage()
  end)
  act.save = act:Button("Save this plan", 130, "Save this plan", "Keeps this one-time plan on the list so you can start it again later.", function() Plans:Save(act.planId) refreshPage() end)
  act.remove = act:Button("Remove", 90, "Remove", "Takes this plan off the list. A side trip gives your leveling place back.", function() Plans:Remove(act.planId) refreshPage() end)
  local place = card("place", "Saved leveling place")
  place.resume = place:Button("Resume", 100, "Resume", "Goes back to your leveling place. A side trip that is not finished stays on the list, paused.", function() Plans:Resume() refreshPage() end)
  p.reloadCard, p.activeCard, p.placeCard = re, act, place
  p.planCards = {}
  p.empty = Skin.Ink(p, 12, Skin.colors.inkSoft)
  p.cards = { re, act, place }
  function p:Layout()
    local y = Menu.LayoutCards(self, self.cards)
    local e = self.empty
    if e:IsShown() then
      local w = self.width - 4 - 2 * 12
      e:ClearAllPoints(); e:SetPoint("TOPLEFT", self, "TOPLEFT", 2 + 12, -y); e:SetWidth(w)
      local h = TH(e, w); e:SetHeight(h)
      y = y + h + SP.m
    end
    return y + SP.s
  end
end, function(p)
  local v = Plans:View()
  Page.view = v
  -- Reload
  local re = p.reloadCard
  re.big:SetText(v.combat and "Reload waits for the fight to end" or "Read new plans")
  setLines(re, { v.reloadLine, v.file })
  re.reload:SetEnabledLook(not v.combat)
  -- the active plan
  local act = p.activeCard
  local a = v.active
  if a then
    act:Show()
    act.planId = a.id
    act.big:SetText(a.title or "")
    setLines(act, planLines(a))
    act.hasBar = a.fraction ~= nil
    if act.hasBar then act.bar:SetProgress(a.fraction, a.progress) end
    showButton(act.home, true, a.homeLabel)
    showButton(act.pause, a.canPause or a.canContinue, a.canContinue and "Continue" or "Pause")
    showButton(act.save, a.canSave)
    showButton(act.remove, true)
  else act:Hide() end
  -- the saved leveling place (only during a side trip)
  local place = p.placeCard
  if v.place then
    place:Show()
    place.big:SetText(v.place.big)
    setLines(place, { v.place.line, "Resume goes back to it. It also comes back by itself when the side trip is finished." })
  else place:Hide() end
  -- the other received plans
  local cards = { re, act, place }
  local asked = false
  for i, o in ipairs(v.others) do
    if i > Page.MAX_CARDS then break end
    local c = p.planCards[i]
    if not c then c = planCard(p) p.planCards[i] = c end
    c:Show()
    if Page.askId == o.id then asked = true end
    fillPlanCard(c, o)
    cards[#cards + 1] = c
  end
  for i = math.min(#v.others, Page.MAX_CARDS) + 1, #p.planCards do p.planCards[i]:Hide() end
  if not asked then Page.askId = nil end
  p.cards = cards
  if v.empty then p.empty:SetText(Plans.LINE_EMPTY) p.empty:Show() else p.empty:SetText("") p.empty:Hide() end
end, { scroll = true })

-- the page follows the plans, the route and the fight while it is open
Panoply:Listen("PLANS_CHANGED", refreshPage)
Panoply:Listen("STEPS_CHANGED", refreshPage)
Panoply:On("PLAYER_REGEN_DISABLED", refreshPage)
Panoply:On("PLAYER_REGEN_ENABLED", refreshPage)

-------------------------------------------------------------------------------
-- Chat: /panoply plans (Core/Slash.lua hands the words after "plans" to Page:Slash)
-------------------------------------------------------------------------------
function Page:Slash(rest)
  rest = tostring(rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if rest == "list" then
    for _, l in ipairs(Plans:Lines()) do Panoply:Print(l) end
  elseif rest == "reload" then
    local ok, why = Plans:Reload()
    if not ok and why then Panoply:Print(why) end
  else
    self:Open()
  end
  return true
end

if Panoply.Help and Panoply.Help.Command then
  Panoply.Help:Command({ key = "plans", usage = "/panoply plans", group = "open", order = 190,
    desc = "Open the Plans page: the plans sent from the companion app, and Reload.",
    chat = "/panoply plans - open the Plans page: the plans sent from the companion app;  plans list - the same in chat;  plans reload - read new plans (reloads your screen, not in combat)" })
end
