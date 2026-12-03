-- Farm Finder: the Farm page of the one-window menu. Free, no lock. Farming covers WoW Forever only.
-- The page's body IS the three-pane item-first page (Window.lua):
-- the categories (a dropdown on a narrow page), the item list with search and filters, and the item with where to get it and Farm this, or
-- with no item picked Your goals and Recent farm sessions. There is no Farm window of its own and no other body: the old search strip, its
-- suggestion pop-up and the old sections are retired.
local ADDON, Panoply = ...
local C, Menu, Cat = Panoply.Compat, Panoply.Menu, Panoply.Catalog
local FF = Panoply.FarmFinder
local Page = { PAGE = "farm" }
FF.Page = Page

Page.page = { key = Page.PAGE, nav = "play", label = "Farm", icon = "MenuFarm", body = "FarmFinder", minWidth = 600,
  oldNames = "farm finder farming gather goal goals gold per hour drop where does it drop session tracker leather herbs ore cloth",
  text = "Every item, where it comes from, and Farm this.",
  help = "Every item by category, where it comes from, and Farm this: it farms until you press Stop farming.",
  sections = {} }

-- The row of Planner.lua PL.AimEnabled, the
-- account-wide key farmLoopArrow (on unless set to false; on by default, as the code always was). Its cost was NOT measured in the
-- game: on is the existing default, not a measured choice. The row goes into the settings every gear can show (UI/Settings.lua
-- SUI.items: key, label, tip), as UI/Misc.lua's rows do, so the catalogue's registry, the search, Reset and profiles know it.
Page.AIM_ROW = { "farmLoopArrow", "Arrow follows the farm loop",
  "While you farm a loop, the arrow points at the loop's path, then along it. Off: the guide's own arrow." }
if Panoply.defaults and Panoply.defaults.account and Panoply.defaults.account.farmLoopArrow == nil then
  Panoply.defaults.account.farmLoopArrow = true
end
do
  local SUI = Panoply.SettingsUI
  if SUI and SUI.items then
    local have = false
    for _, it in ipairs(SUI.items) do if it[1] == Page.AIM_ROW[1] then have = true end end
    if not have then SUI.items[#SUI.items + 1] = Page.AIM_ROW end
  end
end
Page.page.sections[#Page.page.sections + 1] = { key = "farming", title = "Farming", rows = { { Page.AIM_ROW[1], Page.AIM_ROW[2] } } }
-- The Farm page has this one setting, so its gear opens on it (as the Plans page's gear opens on its one switch): without a front
-- the gear opened on nothing but a closed section holding the one switch
Page.page.front = { common = { Page.AIM_ROW[1] } }

-- the page goes after At your level (the Play section; its place is in Cat.ORDER); added once
Cat:RegisterPage(Page.page)
if Menu.ALIAS.Farm == nil then Menu.ALIAS.Farm = Page.PAGE end
if Menu.ALIAS.FarmFinder == nil then Menu.ALIAS.FarmFinder = Page.PAGE end
if Cat.WORDS then Cat.WORDS.showFarmTip = "farm farming tooltip rate stack gather" end

Menu:RegisterTab("FarmFinder", function(p)
  FF.Window:Create(p)
end, function(p)
  local Win = FF.Window
  if not Win.frame then Win:Create(p) end
  Win:Render(p.width or 680, p.height or 480)
end)

-- Shift-click an item while the search box has the cursor: the game puts the link in the chat box; the Farm page takes the item too
if C.Hook then
  C.Hook("ChatEdit_InsertLink", function(link)
    local Win = FF.Window
    local b = Win and Win.frame and Win.frame.box
    if b and b.HasFocus and b:HasFocus() and type(link) == "string" then
      local id = C.ItemIDFromLink(link)
      if id then
        b:SetText("")
        b:ClearFocus()
        FF:Open(id, nil, "search")
      end
    end
  end)
end

-- Ctrl+Alt-click on an item (a bag item, an item link in chat, a loot item: every click the guide engine's item-click hook sees) opens
-- the Farm page for it. Plain Alt-click stays the engine's own; this one never acts on a click without both keys.
function Page.OnItemClick(link, itemID)
  if not (_G.IsAltKeyDown and IsAltKeyDown() and _G.IsControlKeyDown and IsControlKeyDown()) then return end
  if _G.IsShiftKeyDown and IsShiftKeyDown() then return end
  local id = tonumber(itemID) or C.ItemIDFromLink(link)
  if id then FF:Open(id, nil, "click") end
end
function Page.HookClicks()
  local p = FF.PG()
  local H = p and p.Hooks
  if Page.clickHooked or not (H and H.ItemClick) then return end
  Page.clickHooked = pcall(H.ItemClick, "farmfinder", Page.OnItemClick) and true or false
end
Page.HookClicks()
Panoply:On("PLAYER_LOGIN", function() Page.HookClicks() end)
