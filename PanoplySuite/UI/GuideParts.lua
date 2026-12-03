-- The Follows control, the one control
-- the Guide page's header and the guide window's header both use for what the guide follows. It replaces the Leveling / Professions /
-- Both / <profession> switch there; it only sets what already exists:
--   "Leveling only"            -> Panoply.ProfGuide:SetActive("leveling")
--   "Leveling + Cooking"       -> Panoply.ProfGuide:SetActive("both", "Cooking")
--   "Cooking only"             -> Panoply.ProfGuide:SetActive("professions", "Cooking")
-- No new saved setting: activeGuide and profTrack are the settings these always were.
local ADDON, Panoply = ...
local GP = {}
local C = Panoply.Compat
Panoply.GuideParts = GP

GP.LEVELING = "leveling"

-- the profession a choice names ("both:Cooking" -> "both", "Cooking")
function GP.Split(value)
  if type(value) ~= "string" then return nil end
  local mode, prof = value:match("^(%a+):(.+)$")
  if mode then return mode, prof end
  return value, nil
end

-- What the guide follows now, as a choice value
function GP.Current()
  local G = Panoply.ProfGuide
  if not G then return GP.LEVELING end
  local a = G:Active()
  local prof = G:Tracked()
  if a == "leveling" or not prof then return GP.LEVELING end
  if a == "both" then return "both:" .. prof end
  return "only:" .. prof
end

-- The choices, in order: Leveling only; Leveling + each profession; each profession only.
function GP.Items()
  local G = Panoply.ProfGuide
  local profs = G and G:Chosen() or {}
  local out = { { value = GP.LEVELING, text = "Leveling only", tip = "Follow your levelling route. Your profession steps wait and keep their place." } }
  for _, p in ipairs(profs) do
    out[#out + 1] = { value = "both:" .. p, text = "Leveling + " .. p, tip = ("Your route, with %s steps added when the place is close by."):format(p) }
  end
  for _, p in ipairs(profs) do
    out[#out + 1] = { value = "only:" .. p, text = p .. " only", tip = ("Follow your %s plan step by step. Your route waits on its current step."):format(p) }
  end
  return out
end

-- The words for the current choice ("Leveling + Cooking")
function GP.Label(value)
  value = value or GP.Current()
  for _, it in ipairs(GP.Items()) do if it.value == value then return it.text end end
  return "Leveling only"
end

-- Make a choice. Returns true when it was one of the choices.
function GP.Set(value)
  local mode, prof = GP.Split(value)
  local G = Panoply.ProfGuide
  local guide = (mode == GP.LEVELING and "leveling") or (mode == "both" and "both") or (mode == "only" and "professions") or nil
  if not guide then return false end
  if G then G:SetActive(guide, prof) end
  return true
end

-- The dropdown: GP.Follows(parent, { page = "guide", width = 220 }) -> a Kit.Dropdown reading "Follows: Leveling + Cooking".
-- It redraws itself when the guide or the tracked profession change anywhere.
function GP.Follows(parent, o)
  o = o or {}
  local dd = Panoply.Kit.Dropdown(parent, { page = o.page, width = o.width or 220, height = o.height, label = o.noLabel and "" or "Follows: ",
    items = GP.Items, get = GP.Current, set = GP.Set, onChange = o.onChange, menuWidth = 220,
    tip = "What the guide follows", tipBody = "Your levelling route, a profession beside it, or a profession alone." })
  dd.panoplyFollows = true
  GP.live = GP.live or setmetatable({}, { __mode = "k" })
  GP.live[dd] = true
  return dd
end

function GP.RefreshAll()
  for dd in pairs(GP.live or {}) do pcall(dd.Refresh, dd) end
end
Panoply:Listen("GUIDE_SWITCHED", GP.RefreshAll)
Panoply:Listen("OPTION_CHANGED", function(key) if key == "activeGuide" or key == "profTrack" or key == "guideMode" then GP.RefreshAll() end end)

-------------------------------------------------------------------------------
-- "Guide: ▾", beside Follows on the Guide page and the guide window: what the guide follows
-- (Engine/UserRoute.lua). The My guide followed now (while one is), "My guides..." and "Build a guide..." (UI/MyGuides.lua;
-- these two open a page, they are not a mode).
-------------------------------------------------------------------------------
GP.MODE_TIP = "Guide"
GP.MODE_BODY = "Follow the leveling guide, order the quests you have now one zone at a time, follow or build a guide of your own, or turn the guide off and keep your quests on the map."
GP.OPEN_LIST, GP.OPEN_BUILD = "@myguides", "@build"
GP.MY_GUIDES, GP.BUILD = "My guides...", "Build a guide..."
function GP.ModeItems()
  local UR = Panoply.UserRoute
  local out = {}
  if not UR then return out end
  for _, m in ipairs(UR.ORDER) do
    if m == "mine" then
      if Panoply:GuideMode() == "mine" and UR:Followed() then out[#out + 1] = { value = m, text = UR:Name("mine"), tip = UR.MODE_TIPS.mine } end
      out[#out + 1] = { value = GP.OPEN_LIST, text = GP.MY_GUIDES, tip = "Your own guides: follow one, edit it, copy it or delete it." }
      out[#out + 1] = { value = GP.OPEN_BUILD, text = GP.BUILD, tip = "Make a guide of your own: from your quests, from nothing, or by recording as you play." }
    else
      out[#out + 1] = { value = m, text = UR.MODE_NAMES[m], tip = UR.MODE_TIPS[m] }
    end
  end
  return out
end
function GP.ModeCurrent() return Panoply:GuideMode() end
function GP.ModeSet(value)
  local UR = Panoply.UserRoute
  if not UR then return false end
  local Pg = Panoply.MyGuidesPage
  if value == GP.OPEN_LIST then return Pg and Pg:OpenList() or false end
  if value == GP.OPEN_BUILD then return Pg and Pg:OpenBuilder() or false end
  local ok, why = UR:SetMode(value)
  if not ok and why then Panoply:Print(why) end
  return ok
end

-- GP.Mode(parent, { page = "guide", width, height, onChange }) -> a Kit.Dropdown reading "Guide: From my quests". A choice made in a
-- fight is made when it ends (Engine/UserRoute.lua UserRoute:SetMode says so in one line).
function GP.Mode(parent, o)
  o = o or {}
  local dd = Panoply.Kit.Dropdown(parent, { page = o.page, width = o.width or 200, height = o.height, label = "Guide: ",
    items = GP.ModeItems, get = GP.ModeCurrent, set = GP.ModeSet, onChange = o.onChange, menuWidth = 240,
    tip = GP.MODE_TIP, tipBody = GP.MODE_BODY })
  dd.panoplyGuideMode = true
  GP.live = GP.live or setmetatable({}, { __mode = "k" })
  GP.live[dd] = true
  return dd
end

-- "Your quests ▾": the controls of From my quests (shown only while it is chosen). The menu's rows are made when UI/Skin.lua loads,
-- so opening it makes nothing, in a fight or out of one; what a row changes is planned again when the fight ends.
GP.QUESTS_LABEL = "Your quests"
GP.QUESTS_BODY = "Put a quest first, skip one, leave a zone out, pick up quests nearby, or save this order as your guide."
GP.PUT_FIRST_MAX = 20
function GP.QuestsItems(owner)
  local UR = Panoply.UserRoute
  if not UR then return {} end
  local st = UR:State()
  local items = {
    { text = "Put a quest first...", tip = "Pick the quest you want to do next. The rest is ordered after it.",
      func = function() C.After(0, function() GP.PutFirstMenu(owner) end) end },
    { text = "Skip this quest", tip = "Leave the quest you are on out of the order. Your quest log keeps it.",
      func = function() local ok, why = UR:Skip() if not ok and why then Panoply:Print(why) end end },
    { text = "Not this zone", tip = "Leave this step's zone out of the order. Its quests stay in your quest log.",
      func = function() local ok, why = UR:NotThisZone() if not ok and why then Panoply:Print(why) end end },
    { text = "Pick up nearby quests", tip = "Adds quests you can take in the zones you go to, green and yellow only. Off: only the quests you have are ordered.",
      switch = function() return UR:Nearby_On() end, func = function() UR:SetNearby(not UR:Nearby_On()) end },
  }
  if next(st.skip) or next(st.notZone) or st.first then
    items[#items + 1] = { text = "Bring back skipped quests and zones", tip = "Undo Put first, Skip and Not this zone.", func = function() UR:ClearMarks() end }
  end
  items[#items + 1] = { divider = true }
  items[#items + 1] = { text = "Save as my guide", tip = "Keeps this order as a guide of your own, on your My guides list. Any character on this account can follow it.",
    func = function() local ok, why = UR:SaveAsGuide() if not ok and why then Panoply:Print(why) end end }
  return items
end

function GP.PutFirstMenu(owner)
  local UR = Panoply.UserRoute
  local items = {}
  for i, q in ipairs(UR and UR:Quests() or {}) do
    if i > GP.PUT_FIRST_MAX then break end
    local zone = q.zone and UR.ZoneName(q.zone) or nil
    items[#items + 1] = { text = q.name .. (zone and ("  \194\183 " .. zone) or ""), tip = "Do this quest next.",
      checked = UR:State().first == q.id, func = function() UR:PutFirst(q.id) end }
  end
  if #items == 0 then items[1] = { header = "NO QUEST IN THE ORDER YET" } end
  return Panoply.Skin.Menu(owner, items, { width = 260 })
end

function GP.QuestsButton(parent, o)
  o = o or {}
  local Skin = Panoply.Skin
  local b
  b = Skin.Button(parent, GP.QUESTS_LABEL, o.width or 120, o.height or 22, function() Skin.Menu(b, GP.QuestsItems(b), { width = 250 }) end,
    GP.QUESTS_LABEL, GP.QUESTS_BODY)
  b.panoplyQuestsMenu = true
  return b
end
