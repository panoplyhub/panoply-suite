-- Panoply Suite 0.9.9.9: the Professions page's three tabs (Plan, Recipes, Profit), as data. UI/ProfDesk.lua draws it.
-- Pure data: every number here comes from the plan (Engine/Professions.lua), the prices
-- engine (Engine/ProfMarket.lua) and what this character holds (PR:Stock); nothing is made up and a missing price is "no price".
--   The Next step card (PUI:DeskCard), the route (PUI:RouteRows), the thin shopping list (PUI:ThinShopping, UI/Professions.lua) for
--   this rank or the whole plan (PUI:ShopPlan), the recipe list and one opened recipe (PUI:DeskRecipes, PUI:DeskRecipe), where to
--   get an item that is not made here (PUI:DeskWhere), the Profit table (PUI:DeskProfit) and the WoW Forever line of More detail
--   (PUI:ForeverLine).
-- The plan is the published one (wow-professions.com, Engine/Professions.lua PR:PublishedPlan): a step says the guide's own stretch
-- and count, its other ways are "or" rows under it, and the line under the plan menu says where the plan is from and how its COST is
-- priced (PUI.PlanCostWords); nothing says which route is cheapest and no time is claimed.
local ADDON, Panoply = ...
local PUI = Panoply.ProfUI
local C, PD, U = Panoply.Compat, Panoply.ProfData, Panoply.Util
local floor, ceil, max, min, sqrt = math.floor, math.ceil, math.max, math.min, math.sqrt
local function PR() return Panoply.Professions end
local function PM() return Panoply.ProfMarket end
local function money(c) return U.FormatMoney(c or 0) end

-- Page state (this session; More detail and the batch setting are saved)
PUI.shopScope = PUI.shopScope or "rank"      -- the shopping list: "rank" (the rest of this rank) | "all" (the whole plan)
PUI.planHalf = PUI.planHalf or "steps"       -- a narrow Plan: "steps" | "shop"
PUI.recipeShow = PUI.recipeShow or "all"     -- Recipes: "can" (can make now) | "skill" (gives skill) | "all"
PUI.backStack = PUI.backStack or {}
if Panoply.defaults and Panoply.defaults.account then
  if Panoply.defaults.account.profMoreDetail == nil then Panoply.defaults.account.profMoreDetail = false end
end
function PUI:More() return (Panoply.db and Panoply.db.profMoreDetail) == true end
function PUI:SetMore(on) Panoply:SetOption("profMoreDetail", on and true or false) end
-- switched from the page's gear (UI/Catalog.lua): the page shows it at once
for _, key in ipairs({ "profMoreDetail" }) do
  if Panoply.optionHooks and Panoply.optionHooks[key] == nil then
    Panoply.optionHooks[key] = function()
      local M = Panoply.Menu
      if M and M.current == "professions" and M.frame and M.frame:IsShown() then M:RefreshCurrent() end
    end
  end
end

-------------------------------------------------------------------------------
-- Odds: "about N crafts, up to M if unlucky"
-------------------------------------------------------------------------------
-- Each skill point at chance p takes a geometric number of crafts (mean 1/p, variance (1-p)/p^2). About = the mean, rounded up;
-- up to = 9 times in 10 it takes no more (mean + 1.2816 standard deviations), never below about. nil when the recipe greys first.
function PUI.CraftOdds(profName, r, a, b)
  local l, y, g, gr = PR():Thresholds(profName, r)
  local mean, var = 0, 0
  for s = a, b - 1 do
    local p = PR().Chance(s, l, y, g, gr)
    if p <= 0 then return nil end
    mean = mean + 1 / p
    var = var + (1 - p) / (p * p)
  end
  local about = ceil(mean - 1e-9)
  return about, max(about, ceil(mean + 1.2816 * sqrt(var) - 1e-9))
end

-- the colour of a recipe at a skill, in the game's words and colours (always / often / rarely / never)
PUI.ODDS = {
  always = { word = "always", colour = { 1, 0.5, 0.25 }, game = "orange" },
  often = { word = "often", colour = { 1, 1, 0 }, game = "yellow" },
  rarely = { word = "rarely", colour = { 0.25, 0.75, 0.25 }, game = "green" },
  never = { word = "never", colour = { 0.5, 0.5, 0.5 }, game = "grey" },
}
PUI.ODDS_ORDER = { always = 1, often = 2, rarely = 3, never = 4 }
function PUI.Odds(profName, r, skill)
  local l, y, g, gr = PR():Thresholds(profName, r)
  skill = skill or 0
  if skill < l then return "never", "not yet" end
  if skill >= gr then return "never" end
  if skill < y then return "always" end
  if skill < g then return "often" end
  return "rarely"
end

-- How many crafts you can make NOW: what your bags hold (what Craft and Make all use; the game's own count). (One stock
-- rule: "have" for planning and shopping is bags + bank + mail, PR:StockAll.) PUI.CanMakeAll: with the bank and the mail too.
function PUI.CanMake(r)
  local n
  for id, need in pairs(r and r.reagents or {}) do
    local k = floor((PR():HaveInBags(id) or 0) / max(1, need))
    n = n and min(n, k) or k
  end
  return n or 0
end
function PUI.CanMakeAll(r)
  local n
  for id, need in pairs(r and r.reagents or {}) do
    local k = floor((PR():StockAll(id) or 0) / max(1, need))
    n = n and min(n, k) or k
  end
  return n or 0
end
-- "make 3 now; 24 more with what is in your bank and mail" (nil when the bank and the mail add nothing)
function PUI.MoreWords(now, all)
  local more = (all or 0) - (now or 0)
  if more <= 0 then return nil end
  return ("%d more with what is in your bank and mail"):format(more)
end

local function itemQuality(id, fallback)
  local info = id and C.ItemInfo and C.ItemInfo(id)
  return info and info.quality or fallback
end
function PUI.QualityHex(q)
  local c = q and C.QualityColor and C.QualityColor(q)
  if not c then return nil end
  return ("ff%02x%02x%02x"):format(floor(c[1] * 255 + 0.5), floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5))
end
-- an item's name in its quality colour (plain while the game has not sent the item)
function PUI.Coloured(id, name, q)
  local hex = PUI.QualityHex(q or itemQuality(id))
  name = name or (id and PD.ItemName(id)) or "?"
  return hex and ("|c%s%s|r"):format(hex, name) or name
end

-- the stretch of the plan you are on (the first one not done). Lines a published step makes one after another over the same stretch
-- (`with`): the one the guide is on (Engine/ProfGuide.lua G:PublishedLine: a line counts as done when its crafts are made).
function PUI.CurrentSegment(plan, rank)
  for i, sg in ipairs(plan and plan.segments or {}) do
    if sg.to > (rank or 0) then
      local G = Panoply.ProfGuide
      if plan.published and G and G.PublishedLine and plan.prof then
        local line = G:PublishedLine(plan, i, rank or 0)
        for k = i, #plan.segments do if plan.segments[k] == line then return line, k end end
      end
      return sg, i
    end
  end
  return nil
end

-------------------------------------------------------------------------------
-- The published plan's own words (the guide decides what the plan says)
-------------------------------------------------------------------------------
-- What a published line makes: its item's name (ours, or the one only the published plans know), else its recipe's name
function PUI.LineName(sg)
  local o = sg and sg.option or {}
  local id = sg and (sg.makes or o.makes)
  return (id and (PD.ItemName(id) or (PR().PublishedItemName and PR().PublishedItemName(id)))) or (sg and sg.name) or o.name or "?"
end
-- "Craft 58 x", "Craft about 8 x", "Craft" (the guide gives no count): the guide's own count, never ours
function PUI.GuideCraft(sg)
  if not (sg and sg.count) then return "Craft" end
  return ("Craft %s%d x"):format(sg.about and "about " or "", sg.count)
end
-- The guide's count in words: "The guide says 58 crafts.", "... about 8 crafts ...", "The guide gives no count for this step."
-- part = you are part-way through the step (it is shown whole, as the guide has it)
function PUI.GuideCountWords(sg, part)
  if not (sg and sg.count) then return "The guide gives no count for this step." end
  return ("The guide says %s%d craft%s%s."):format(sg.about and "about " or "", sg.count, sg.count == 1 and "" or "s", part and " for the whole step" or "")
end
-- A material of a published line, named as the guide has it ("Essence of Water or Essence of Air")
local function lineMatName(ln, id)
  local nm = PD.ItemName(id) or (PR().PublishedItemName and PR().PublishedItemName(id)) or "?"
  if ln and ln.matOr and ln.matOr[id] then nm = nm .. " or " .. (PD.ItemName(ln.matOr[id]) or "?") end
  return nm
end
PUI.LineMatName = lineMatName
-- The "or" rows of a published step (the guide's other ways through the same points): one row per line, "or" for the first line of a
-- way, "then" for the next; what it makes, what the guide says it needs, and its materials at the guide's totals.
-- { { word = "or" | "then", from, to, text, item, spell, quality, name, needs, recipe (ours, or nil), mats = { {id, name, need, have} } } }
function PUI:AltRows(name, sg)
  local out = {}
  for _, alt in ipairs(sg and sg.alts or {}) do
    local prevNeeds
    for j, ln in ipairs(alt.lines or {}) do
      local o = ln.option or {}
      local nm = PUI.LineName(ln)
      local mats = {}
      for id, q in pairs(o.reagents or {}) do
        mats[#mats + 1] = { id = id, name = lineMatName(ln, id), need = q * (ln.count or 1), have = PR():StockAll(id) or 0, quality = itemQuality(id) }
      end
      table.sort(mats, function(a, b) return a.name < b.name end)
      local word = j == 1 and PR().OR_WORD or "then"
      local q = o.quality or itemQuality(o.makes)
      -- (a "then" line that needs what the line before it needs does not say it again)
      local needs = PR().NeedsText(ln)
      local shownNeeds = (needs ~= prevNeeds) and needs or nil
      prevNeeds = needs
      out[#out + 1] = { word = word, from = ln.from, to = ln.to, item = o.makes, spell = (not o.makes) and o.id or nil, quality = q, name = nm,
        needs = needs, shownNeeds = shownNeeds, recipe = o.name and self:FindRecipe(name, o.name) or nil, mats = mats, count = ln.count, about = ln.about,
        text = ("%s: %d-%d   %s %s"):format(word, ln.from, ln.to, PUI.GuideCraft(ln), PUI.Coloured(o.makes, nm, q)) }
    end
  end
  return out
end

-- The plan menu's hover (the choices are where the plan starts: Engine/ProfPlans.lua PP.CHOICES)
PUI.PLAN_MENU_TIP = "This profession's plan"
-- the Next step card when there is no published plan and no rank to train
PUI.NO_STEP = "Nothing to do from a plan yet"
PUI.PLAN_MENU_TIP_BODY = "Where this profession's plan starts: from your skill, or from skill 1 to see the whole plan. Each profession has its own."

-- The line under the plan menu: where the plan is from, then how its COST is priced, in four states (said about the cost, not the
-- route):
--   all priced:   "Priced with your auction prices, 2 h old." / "Priced with trainer and vendor prices."
--   some missing: the same, then "Heavy Leather has no price yet and is not in the total."   (amber)
--   none priced:  "No material to buy has a price yet (A, B and C): scan at the auction house, or set a price with /panoply price."   (amber)
--   old prices:   "Priced with your auction prices, 26 h old: scan again for today's."   (amber; over 7 days a price counts as missing)
-- Returns words (without the source), tone ("muted" | "warn"), sure (every price known), old (an auction price in use is over 24 h old).
local function anyMaterialPriced(plan)
  for _, s in pairs(plan.shopping or {}) do
    if s.price and (s.buy or 0) > 0 and s.how ~= "mine" then return true end
  end
  return false
end
local function unpricedNames(plan)
  local names = {}
  for i, u in ipairs(plan.unpriced or {}) do if i <= 3 then names[#names + 1] = u.name end end
  local more = #(plan.unpriced or {}) - #names
  if more > 0 then return table.concat(names, ", ") .. (" and %d more"):format(more) end
  if #names <= 1 then return names[1] or "" end
  return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end
function PUI.PlanCostWords(plan)
  if not plan or plan.kind ~= "crafting" or plan.noPlan then return nil end
  local PMm = PM()
  local age = plan.usesAuction and plan.priceAge ~= math.huge and plan.priceAge or nil
  local old = plan.usesAuction and (age == nil or age > PMm.OLD) or false
  if plan.costPartial and not plan.usesAuction and not anyMaterialPriced(plan) then
    return ("No material to buy has a price yet (%s): scan at the auction house, or set a price with /panoply price."):format(unpricedNames(plan)), "warn", false, old
  end
  local w
  if plan.usesAuction then
    w = ("Priced with your auction prices, %s%s"):format(PMm.AgeWords(age), old and ": scan again for today's." or ".")
  else
    w = "Priced with trainer and vendor prices."
  end
  if plan.costPartial then w = w .. " " .. PR():UnpricedWords(plan) end
  return w, (plan.costPartial or old) and "warn" or "muted", not plan.costPartial, old
end
-- the whole line: "Plan from wow-professions.com. Priced with your auction prices, 2 h old."
function PUI.PlanLine(plan)
  if not plan or plan.noPlan then return nil end
  local src = plan.source and PUI.PLAN_FROM:format(plan.source) or nil
  local w, tone = PUI.PlanCostWords(plan)
  if not (src or w) then return nil end
  return (src and w) and (src .. " " .. w) or (src or w), tone or "muted"
end

-------------------------------------------------------------------------------
-- The Next step card (the full card on Plan; one line on Recipes and Profit)
-------------------------------------------------------------------------------
-- { label, kind, big = words (count/item for a craft), crafts, item, itemName, quality, recipe, skillLine, mats = { {id,name,have,need} },
--   now = crafts you can make now, short = words, coming = words | nil, line = words (other kinds), spot, compact = one line,
--   buttons = { "open" | "shop" | "map" } }
function PUI:DeskCard(name, v)
  local n = v.next or { kind = "none", title = "", line = "" }
  local out = { kind = n.kind, spot = n.spot, buttons = {} }
  local rank, mx = v.rank, v.max
  out.label = rank and ("NEXT STEP \194\183 %s %d / %d"):format(name:upper(), rank, mx or 0) or ("NEXT STEP \194\183 %s"):format(name:upper())
  local plan = v.plan
  -- the guide's next step is to learn a recipe or to buy a tool: the card says that step, in the guide's words
  local gst = n.step
  if gst and PUI.GUIDE_CARD_KINDS[gst.kind] then return self:DeskCardGuideStep(name, v, n, gst, out) end
  local sg = plan and plan.kind == "crafting" and n.kind == "craft" and PUI.CurrentSegment(plan, rank) or nil
  -- a step of the published plan: the guide's own stretch and count, shown whole even when you are part-way through it (never "about
  -- N crafts, up to M if unlucky": that is ours, not the guide's)
  if sg and sg.option and sg.published then
    local r = sg.option
    local part = (rank or 0) > sg.from
    out.kind, out.recipe, out.item, out.crafts, out.guide = "craft", r, r.makes, sg.count, true
    out.itemName = PUI.LineName(sg)
    out.quality = r.quality or itemQuality(r.makes)
    out.pre = PUI.GuideCraft(sg)
    out.big = out.pre .. " " .. out.itemName
    out.skillLine = ("Skill %d to %d%s. %s"):format(sg.from, sg.to, part and (" (you are at %d)"):format(rank) or "", PUI.GuideCountWords(sg, part))
    local needs = PR().NeedsText(sg)
    if needs then out.skillLine = out.skillLine .. (" The guide says it %s."):format(needs) end
    out.mats = {}
    local short = {}
    local ids = {}
    for id in pairs(r.reagents or {}) do ids[#ids + 1] = id end
    table.sort(ids, function(x, y) return lineMatName(sg, x) < lineMatName(sg, y) end)
    for _, id in ipairs(ids) do
      local need = r.reagents[id] * (sg.count or 1)
      local have = PR():StockAll(id) or 0
      local nm = lineMatName(sg, id)
      out.mats[#out.mats + 1] = { id = id, name = nm, have = min(have, need), need = need, quality = itemQuality(id) }
      if have < need then short[#short + 1] = ("%d %s"):format(need - have, nm) end
    end
    out.now = PUI.CanMake(r)
    out.more = max(0, PUI.CanMakeAll(r) - out.now)
    out.short = #short > 0 and ("Short: %s."):format(table.concat(short, ", ")) or "You have everything for this step."
    for _, t in ipairs(plan.training or {}) do
      if t.at > (rank or 0) and t.at <= sg.to + 25 then
        local lv = Panoply.State and Panoply.State.level or 1
        local need = (t.minLevel or 0) > 1 and ((lv >= t.minLevel) and (" (needs level %d: you're level %d, ready)"):format(t.minLevel, lv)
          or (" (needs level %d: you're level %d)"):format(t.minLevel, lv)) or ""
        out.coming = ("Coming up: at %d, train %s %s%s."):format(t.at, t.rank, name, need)
        break
      end
    end
    -- (a recipe new in WoW Forever that our tables lack has no recipe to open)
    out.buttons = self:FindRecipe(name, r.name) and { "open", "shop" } or { "shop" }
    out.compact = ("Next step: %s \194\183 skill %d to %d \194\183 make %d now"):format(out.big, sg.from, sg.to, out.now)
    out.compactParts = { out.big, ("make %d now"):format(out.now), ("skill %d to %d"):format(sg.from, sg.to) }
    return out
  end
  if sg and sg.option then
    local r = sg.option
    local a = max(rank or sg.from, sg.from)
    local about, upTo = PUI.CraftOdds(name, r, a, sg.to)
    about = about or sg.count
    -- Use what you have: as many as what you hold makes (the plan's count), not the odds' count
    if sg.useStock then about, upTo = sg.count, sg.count end
    upTo = upTo or about
    out.kind, out.recipe, out.item, out.crafts = "craft", r, r.makes, about
    out.itemName = r.makes and PD.ItemName(r.makes) or r.name
    out.quality = r.quality or itemQuality(r.makes)
    out.big = ("Craft %d x %s"):format(about, out.itemName)
    out.skillLine = ("Skill %d to %d. About %d craft%s, up to %d if unlucky."):format(a, sg.to, about, about == 1 and "" or "s", upTo)
    -- Use what you have (0.9.6): this stretch is made from what you already hold, before anything is bought
    if sg.useStock then out.skillLine = PUI.USE_HEAD .. " first. " .. out.skillLine end
    out.mats = {}
    local short = {}
    local ids = {}
    for id in pairs(r.reagents or {}) do ids[#ids + 1] = id end
    table.sort(ids, function(x, y) return (PD.ItemName(x) or "") < (PD.ItemName(y) or "") end)
    for _, id in ipairs(ids) do
      local need = r.reagents[id] * about
      local have = PR():StockAll(id) or 0
      out.mats[#out.mats + 1] = { id = id, name = PD.ItemName(id), have = min(have, need), need = need, quality = itemQuality(id) }
      if have < need then short[#short + 1] = ("%d %s"):format(need - have, PD.ItemName(id)) end
    end
    out.now = PUI.CanMake(r)
    out.more = max(0, PUI.CanMakeAll(r) - out.now)
    out.short = #short > 0 and ("Short: %s."):format(table.concat(short, ", ")) or "You have everything for this step."
    -- Coming up: the next training of the plan, when it is due within this stretch or the next 25 points
    for _, t in ipairs(plan.training or {}) do
      if t.at > (rank or 0) and t.at <= sg.to + 25 then
        local lv = Panoply.State and Panoply.State.level or 1
        local need = (t.minLevel or 0) > 1 and ((lv >= t.minLevel) and (" (needs level %d: you're level %d, ready)"):format(t.minLevel, lv)
          or (" (needs level %d: you're level %d)"):format(t.minLevel, lv)) or ""
        out.coming = ("Coming up: at %d, train %s %s%s."):format(t.at, t.rank, name, need)
        break
      end
    end
    out.buttons = { "open", "shop" }
    out.compact = ("Next step: %s \194\183 skill %d to %d \194\183 make %d now"):format(out.big, a, sg.to, out.now)
    out.compactParts = { out.big, ("make %d now"):format(out.now), ("skill %d to %d"):format(a, sg.to) }
    return out
  end
  out.big = n.title or ""
  out.line = n.line or ""
  -- no published plan and nothing to train: the Plan tab says "No plan yet for ..." (said once on the page); the card says there is
  -- no next step to follow
  if plan and plan.noPlan and n.title == plan.noPlan then
    out.big, out.noPlan = PUI.NO_STEP, true
    n = setmetatable({ title = PUI.NO_STEP }, { __index = n })
  end
  -- a requirement of the step that is not met (a rank that needs a higher level): said in words, in amber, under the line
  local unmet = false
  for _, f in ipairs(n.facts or {}) do if f.ok == false then unmet = true end end
  if unmet and (n.blocker or "") ~= "" then out.need = n.blocker end
  if n.spot and n.spot.map then out.buttons = { "map" } end
  out.compact = "Next step: " .. (n.title or "") .. (((n.line or "") ~= "") and (" \194\183 " .. n.line) or "") .. (out.need and (" \194\183 " .. out.need) or "")
  out.compactParts = { n.title or "" }
  if out.need then out.compactParts[#out.compactParts + 1] = out.need end
  out.compactParts[#out.compactParts + 1] = n.line
  return out
end

-- The card for a guide step that learns a recipe ("Buy Pattern: ... from <seller> in <place> (<price>)", "Learn ... from <trainer> in
-- <place> (<fee>)", "Right-click ... in your bags to learn it", "Find the recipe for ..."), buys a tool ("Buy a Blacksmith Hammer from
-- <seller> in <place>") or buys a material ("Buy 16 x Dense Stone at the Auction House", "Buy 20 x Coarse Thread from <seller> in
-- <place>"): its words are the step's own (who and where are the guide's first, as the guide engine picks them). The thing learned or
-- bought is drawn as an item (its picture, quality colour and the game's own tooltip): the big line is split around its name into
-- pre / itemName / post. A recipe you know, a tool in your bags or a material you hold enough of is never such a step (the guide
-- builds these steps only while the recipe is not known, the tool is not in your bags or the material is short, and drops a step
-- whose goal is met).
-- A rank to train keeps its own card (PUI:NextCard's train, before any guide step).
PUI.GUIDE_CARD_KINDS = { profrecipe = "recipe", proftool = "tool", profbuy = "buy", profah = "buy" }
PUI.AFTER_THAT = "After that, the plan's step: %s %s (skill %d to %d)."
function PUI:DeskCardGuideStep(name, v, n, gst, out)
  local ST = Panoply.StepText
  local rank, plan = v.rank, v.plan
  local goal = gst.goals and gst.goals[1] or {}
  local key = gst.key or ""
  local r = gst.kind == "profrecipe" and goal.recipe or nil
  local id = (not r) and (goal.itemID or tonumber(key:match("tool:(%d+)"))) or nil
  out.kind = PUI.GUIDE_CARD_KINDS[gst.kind]
  out.guideStep = true
  out.big = ST.Headline(gst)
  out.line = ST.Why(gst)
  -- the name in the words, and the picture that goes with it: a recipe bought, used from the bags or found is its own item (the
  -- pattern, plans, formula or schematic) when our tables know it; a recipe a trainer teaches (or one only the guide knows) is what it
  -- makes, or its spell when it makes no item (an enchant); a tool or a material is its item
  local cands = {}
  if r then
    local own = (key:find("buyrecipe:", 1, true) or key:find("userecipe:", 1, true) or key:find("droprecipe:", 1, true)) and r.recipeItem or nil
    local thing = own or r.makes
    local spell = (not thing) and r.id or nil
    if r.recipeName then cands[#cands + 1] = { r.recipeName, thing, spell, own ~= nil } end
    cands[#cands + 1] = { r.name, thing, spell, own ~= nil }
  elseif id then
    if goal.label then cands[#cands + 1] = { goal.label, id } end
    cands[#cands + 1] = { PD.ItemName(id), id }
  end
  for _, c in ipairs(cands) do
    local s0, s1
    if c[1] and c[1] ~= "" then s0, s1 = out.big:find(c[1], 1, true) end
    if s0 and s0 > 1 and (c[2] or c[3]) then
      out.pre = (out.big:sub(1, s0 - 1):gsub("%s+$", ""))
      out.itemName = c[1]
      out.post = (out.big:sub(s1 + 1):gsub("^%s+", ""))
      out.item, out.spell = c[2], c[3]
      -- (the item is the recipe's own pattern, plans, formula or schematic: it is not made or used here, so a click on it opens the
      -- recipe it teaches when our tables have it, and nothing else)
      out.recipeItem = c[4] or nil
      out.quality = c[2] and itemQuality(c[2]) or nil
      break
    end
  end
  -- what comes after it, when the plan says so: the plan's current step makes this recipe, needs this tool or uses this material
  local sg = plan and plan.kind == "crafting" and PUI.CurrentSegment(plan, rank) or nil
  if sg and sg.option and sg.published then
    local o = sg.option
    local uses = (r and o.name == r.name) or false
    if id and gst.kind == "proftool" then for _, t in ipairs(o.tools or {}) do if t == id then uses = true end end end
    if id and out.kind == "buy" and (o.reagents or {})[id] then uses = true end
    if uses then out.after = PUI.AFTER_THAT:format(PUI.GuideCraft(sg), PUI.LineName(sg), sg.from, sg.to) end
  end
  out.buttons = {}
  if n.spot and n.spot.map then out.buttons[#out.buttons + 1] = "map" end
  -- "Open recipe" only when our tables have the recipe this step teaches; "Shopping list" where the thing is a row of it (a tool or a
  -- material to buy)
  local own = r and self:FindRecipe(name, r.name)
  if own then out.openRecipe = own out.buttons[#out.buttons + 1] = "open" end
  if out.kind == "tool" or out.kind == "buy" then out.buttons[#out.buttons + 1] = "shop" end
  -- a recipe taught by a recipe item you have not got: "Add to shopping list" (PUI:AddToShoppingList); a recipe our tables do not have
  -- says where the guide's own table gets it, not that we cannot tell
  local tb = r and self:RecipeToBuy(name, r)
  if tb then
    out.buyRecipe = { id = tb.id, name = tb.name }
    out.buttons[#out.buttons + 1] = "list"
    if key:find("newrecipe:", 1, true) then out.line = tb.from end
  end
  out.compact = "Next step: " .. out.big .. ((out.line or "") ~= "" and (" \194\183 " .. out.line) or "")
  -- the one-line card: what to learn or buy first, then who and where when there is room (the whole step is in its hover)
  out.compactParts = out.pre and { out.pre .. " " .. out.itemName, out.post } or { out.big }
  return out
end

-------------------------------------------------------------------------------
-- The shopping list: a recipe the guide says to buy goes onto the Auctions buy list named for the profession (Modules/Auctions/
-- BuyList.lua, Panoply.db.auctionLists), one click, one of it. The saved list is the only truth, also after a reload. Nothing is bought,
-- searched or opened.
-------------------------------------------------------------------------------
PUI.ADD_TO_LIST = "Add to shopping list"
PUI.ON_LIST = "On your shopping list"
PUI.ADD_TO_LIST_TIP = "Adds %s to your %s shopping list (the auction house window's Shopping lists). Nothing is bought or searched."
PUI.ON_LIST_TIP = "%s is on your %s shopping list (the auction house window's Shopping lists)."
function PUI:OnShoppingList(name, id, itemName)
  return Panoply.Auctions.BuyList.OnList(name, id, itemName)
end
-- the list's names, for the page's redraw (a change on the Auctions side shows here too)
function PUI:ShoppingListDigest(name)
  for _, l in ipairs(Panoply.db and Panoply.db.auctionLists or {}) do
    if type(l) == "table" and type(l.name) == "string" and l.name:lower() == tostring(name or ""):lower() and type(l.terms) == "table" then
      return table.concat(l.terms, "^")
    end
  end
  return ""
end
-- Adds the item (count 1) to the list named for the profession; a list of that name the player made keeps all it holds. Returns true,
-- or false and a reason ("already on the list", "no list", "list full", ...); a reason the player can act on is said in chat.
function PUI:AddToShoppingList(name, id, itemName)
  if self:OnShoppingList(name, id, itemName) then return false, "already on the list" end
  local T, BL = Panoply.Auctions.Trade, Panoply.Auctions.BuyList
  local list = T.NewList(name)
  if not list then
    Panoply:Print(("Your shopping lists are full (%d lists): delete one in the auction house window's Shopping lists to make room."):format(T.MAX_LISTS))
    return false, "no list"
  end
  local ok, e = BL.Add(list, itemName, 1)
  if not ok then
    Panoply:Print(("%s could not be added to your %s shopping list%s."):format(itemName, name,
      e == "list full" and (" (it is full: %d items)"):format(T.MAX_TERMS) or ""))
    return false, e
  end
  e.id = id
  return true
end
-- The guide's own row for a recipe item, in a table of its page that says where to get it (its "Patterns to Buy", "Recipes to Buy", ...:
-- the "Sold by" column; a table of plans that drop: "Drops from"): the row, the column's name, its cell, and the item's name. A recipe our
-- tables have is found by its item; one only the guide knows (new in WoW Forever) by the item's name, "<Pattern|Plans|...>: <recipe>".
PUI.RECIPE_ITEM_WORDS = { "Pattern: ", "Plans: ", "Formula: ", "Schematic: ", "Recipe: ", "Manual: " }
function PUI:GuideRecipeRow(name, r)
  local P = PR():PublishedData()
  local pl = P and P.plans and P.plans[name]
  for _, t in ipairs(pl and pl.tables or {}) do
    local col
    for i, c in ipairs(t.cols or {}) do if c == "Sold by" or c == "Drops from" then col = i end end
    for _, row in ipairs(col and t.rows or {}) do
      local first = tostring(row[1] or "")
      if row.item and r.recipeItem then
        if row.item == r.recipeItem then return row, t.cols[col], row[col] or "", r.recipeName end
      elseif row.item and r.name then
        for _, w in ipairs(PUI.RECIPE_ITEM_WORDS) do
          local nm = w .. r.name
          if first:sub(1, #nm) == nm and not first:sub(#nm + 1, #nm + 1):find("[%w']") then return row, t.cols[col], row[col] or "", nm end
        end
      end
    end
  end
end
-- A recipe of the plan that is taught by a recipe ITEM (a pattern, plans, formula, schematic, recipe or manual), while you neither know it
-- nor hold it (a trainer's recipe has nothing to buy): { id, name, quality, from = where to get it }. Where to get it, in this order:
--   1. the guide engine's "Buy <it> from <seller of your side> in <place> (<price>)" (Engine/ProfGuide.lua G:RecipeSteps, "buyrecipe:"),
--      whose seller is the published guide's own list when it has one for your side: "Buy it from <who> in <place> (<price>)";
--   2. else the guide's own words, its "Sold by" / "Drops from" cell as the page has it: "Sold by: Mount Hyjal: Pexmit; ...";
--   3. else the line the Recipes tab shows for it (PUI:RecipeSource: "Drop", "Vendor: ...", "Source unknown").
-- Nothing is made up: no seller, place or price the data does not hold.
function PUI:RecipeToBuy(name, r)
  if not r or r.source == "trainer" or r.source == "auto" or PR():KnowsRecipe(name, r) then return nil end
  local row, col, cell, rowName = self:GuideRecipeRow(name, r)
  local id = r.recipeItem or (row and row.item)
  local rn = r.recipeName or rowName
  if not (id and rn) or PR():Have(id) > 0 then return nil end
  local G = Panoply.ProfGuide
  local st = G:RecipeSteps(name, r, Panoply.State and Panoply.State.pos)[1]
  local from
  if st and tostring(st.key):find(":buyrecipe:", 1, true) then
    local words = Panoply.StepText.Headline(st)
    local _, s1 = words:find(rn, 1, true)
    from = "Buy it " .. (s1 and (words:sub(s1 + 1):gsub("^%s+", "")) or words)
  elseif row and cell ~= "" then
    from = col .. ": " .. cell
  else
    from = self:RecipeSource(name, r)
  end
  -- (a price is never split over two lines: "1g 20s" keeps a no-break space)
  for _ = 1, 2 do from = from:gsub("(%d+[gsc]) (%d+[gsc])", "%1\194\160%2") end
  return { id = id, name = rn, quality = itemQuality(id), from = from }
end

-------------------------------------------------------------------------------
-- The route ("Your route"): done steps folded, the current one lit, the next four, the rest folded under "Later"
-------------------------------------------------------------------------------
PUI.ROUTE_AHEAD = 4
-- { done = { n, from, to } | nil, rows = { {kind = "craft"|"train", ...} }, later = { n, from, to } | nil, cheapest = words, sure }
function PUI:RouteRows(name, plan, rank)
  local out = { rows = {} }
  if not plan then return out end
  local events = {}
  for _, t in ipairs(plan.training or {}) do events[#events + 1] = { at = t.at, train = t } end
  for _, sg in ipairs(plan.segments or {}) do events[#events + 1] = { at = sg.from + 0.5, seg = sg } end
  -- the specialization at 200 (Blacksmithing: Armorsmith or Weaponsmith, optional), and where the plan stops for a level
  local spec = PR().SpecNote and PR():SpecNote(name, rank)
  if spec and (plan.to or 300) >= 200 then events[#events + 1] = { at = 200.25, note = { kind = "note", at = 200, spec = true, done = (rank or 0) >= 200,
    text = "at 200   Armorsmith or Weaponsmith (optional)", right = "specialization", tip = "Specialization", tipBody = spec } } end
  if plan.levelGate then
    local g = plan.levelGate
    events[#events + 1] = { at = g.at + 0.75, note = { kind = "note", at = g.at, text = ("Stops at %d until level %d (%s)"):format(g.at, g.minLevel, g.rank),
      right = "keep levelling", tip = "Level needed", tipBody = ("%s needs level %d. The plan goes on from %d when you reach it."):format(g.rank, g.minLevel, g.at) } }
  end
  table.sort(events, function(a, b) return a.at < b.at end)
  local PF = Panoply.ProfForever
  local cur = rank or 0
  -- the line of a published step the guide is on (lines made one after another over one stretch: the earlier ones are made)
  local curSeg, curIdx = nil, nil
  if plan.published then curSeg, curIdx = PUI.CurrentSegment(plan, cur) end
  local segIdx = {}
  for i, sg in ipairs(plan.segments or {}) do segIdx[sg] = i end
  local done, ahead, later = {}, {}, {}
  local current = false
  local buySeen = {}
  for _, e in ipairs(events) do
    local row
    if e.note then row = e.note
    elseif e.train then
      local t = e.train
      local rk
      for _, x in ipairs(PD[name] and PR():Ranks(PD[name]) or {}) do if x.name == t.rank then rk = x end end
      local tr = rk and self:Trainer(rk, name) or nil
      row = { kind = "train", at = t.at, rank = t.rank, fee = t.fee or 0, where = tr and tr.text, spot = tr and tr.spot,
        done = (select(2, PR():CurrentSkill(name)) or 0) >= t.max, text = ("at %d   Train %s %s"):format(t.at, t.rank, name),
        right = money(t.fee or 0) .. ((tr and tr.text) and (" \194\183 " .. tr.text) or "") }
    elseif e.seg.published and plan.kind == "crafting" then
      -- a step of the published plan: the guide's own stretch and count (whole, as the guide has it), what it says the step needs,
      -- and its other ways as "or" rows under it
      local sg = e.seg
      local r = sg.option or {}
      local i = segIdx[sg]
      local isDone = cur >= sg.to or (curIdx ~= nil and i ~= nil and i < curIdx and sg.from == curSeg.from and sg.to == curSeg.to)
      local st = PF and PF.RECIPE_STATIONS and PF.RECIPE_STATIONS[name] and PF.RECIPE_STATIONS[name][r.name]
      local nm = PUI.LineName(sg)
      local q = r.quality or itemQuality(r.makes)
      row = { kind = "craft", guide = true, from = sg.from, to = sg.to, count = sg.count, about = sg.about, item = r.makes, spell = (not r.makes) and r.id or nil,
        quality = q, recipe = r, open = self:FindRecipe(name, r.name), name = nm, now = PUI.CanMake(r), done = isDone, station = st,
        needs = PR().NeedsText(sg), seg = sg, isCurrent = (sg == curSeg) or nil }
      row.text = ("%d-%d   %s %s"):format(sg.from, sg.to, PUI.GuideCraft(sg), PUI.Coloured(r.makes, nm, q))
      if st then row.text = row.text .. ("  \194\183 needs your %s"):format(st) end
      row.alts = self:AltRows(name, sg)
      -- the recipes this step makes (its own and its "or" lines') that are taught by a recipe item you have not got: a row each, under the
      -- first step that makes it (UI/ProfDesk.lua routeEntries)
      if not isDone then
        local opts = { sg.option }
        for _, alt in ipairs(sg.alts or {}) do for _, ln in ipairs(alt.lines or {}) do opts[#opts + 1] = ln.option end end
        for _, o in ipairs(opts) do
          local b = self:RecipeToBuy(name, o)
          if b and not buySeen[b.id] then buySeen[b.id] = true row.buys = row.buys or {} row.buys[#row.buys + 1] = b end
        end
      end
      row.right = isDone and "done" or ((row.now > 0 and (curSeg == nil or sg == curSeg)) and ("make %d now"):format(row.now) or ("make %d"):format(row.now))
    else
      local sg = e.seg
      local r = sg.option or {}
      local isDone = cur >= sg.to
      local about, upTo = nil, nil
      if plan.kind == "crafting" then about, upTo = PUI.CraftOdds(name, r, max(cur, sg.from), sg.to) end
      if sg.useStock then about, upTo = sg.count, nil end
      local count = (not isDone and about) or sg.count
      local st = PF and PF.RECIPE_STATIONS and PF.RECIPE_STATIONS[name] and PF.RECIPE_STATIONS[name][r.name]
      row = { kind = "craft", from = sg.from, to = sg.to, count = count, upTo = upTo, item = r.makes, spell = (not r.makes) and r.id or nil,
        quality = r.quality or itemQuality(r.makes), recipe = r, name = r.makes and PD.ItemName(r.makes) or sg.name or r.name,
        now = plan.kind == "crafting" and PUI.CanMake(r) or nil, done = isDone, station = st }
      row.text = ("%d-%d   Craft %d x %s%s"):format(sg.from, sg.to, count, PUI.Coloured(r.makes, row.name, row.quality),
        (upTo and upTo > count) and ("  up to %d"):format(upTo) or "")
      if st then row.text = row.text .. ("  \194\183 needs your %s"):format(st) end
      -- Use what you have (0.9.6): a stretch made from what you already hold, before anything is bought; its materials and where they are
      if sg.useStock then
        row.useStock = true
        row.text = PUI.USE_HEAD .. ": " .. row.text
        -- each material is an item of its own on the page (icon, quality colour, the game's tooltip)
        local mats = {}
        for _, m in ipairs(PR():StockMats(sg)) do
          local b0, k0, m0 = PR():Owned(m.id)
          local where = { b0 .. " in bags" }
          if k0 > 0 then where[#where + 1] = k0 .. " in bank" end
          if m0 > 0 then where[#where + 1] = m0 .. " in mail" end
          mats[#mats + 1] = { id = m.id, name = m.name or PD.ItemName(m.id), quality = itemQuality(m.id), need = m.need or 0,
            have = math.min(b0 + k0 + m0, m.need or 0), where = table.concat(where, ", ") }
        end
        row.mats = mats
      end
      row.right = isDone and "done" or (row.now and ((row.now > 0 and not current) and ("make %d now"):format(row.now) or ("make %d"):format(row.now)) or "")
    end
    if row.done then done[#done + 1] = row
    elseif not current and row.kind == "craft" then current = true row.current = true ahead[#ahead + 1] = row
    elseif #ahead <= PUI.ROUTE_AHEAD then ahead[#ahead + 1] = row
    else later[#later + 1] = row end
  end
  local function span(list)
    local a, b = math.huge, 0
    for _, r in ipairs(list) do a = min(a, r.from or r.at) b = max(b, r.to or r.at) end
    return a, b
  end
  if #done > 0 then local a, b = span(done) out.done = { n = #done, from = a, to = b, rows = done } end
  if #later > 0 then
    local a, b = span(later)
    local trains = {}
    for _, r in ipairs(later) do if r.kind == "train" then trains[#trains + 1] = ("%s at %d"):format(r.rank, r.at) end end
    out.later = { n = #later, from = a, to = b, rows = later, trains = #trains > 0 and table.concat(trains, ", ") or nil }
  end
  out.rows = ahead
  -- the line the page shows under the plan menu: where the plan is from, then how its cost is priced (PUI.PlanCostWords: every price
  -- known; a price missing; none priced; prices over 24 h old), amber when not every price is known or one is old. Nothing here says the
  -- route is the cheapest, and no time is claimed.
  if plan.kind == "crafting" and not plan.noPlan then
    local _, _, sure, old = PUI.PlanCostWords(plan)
    out.sure, out.old = sure, old
    out.priceLine, out.priceTone = PUI.PlanLine(plan)
  end
  return out
end

-- The words under the shopping list: what is still to buy (only what has a price), the training still to pay, and
--   a price missing: ", without Heavy Leather." (never counted as 0)
--   no price at all: no total (a sum of nothing priced is not a total): "Still to buy: no total yet, because none of A, B and C has a
--     price yet." and the training still to pay on its own
--   a price over 24 h old (or one over 7 days that no longer counts): how old prices show
-- nothing left to buy at all: no line (nil), or only the training still to pay.
-- list = PUI:ThinShopping's answer; fees = copper of the training still to pay. (There is one plan, the published one: nothing here
-- says it is the cheapest route, or names another.)
function PUI.ShopFoot(list, fees)
  local names = list.unpricedNames or {}
  local priced = (list.total or 0) > 0
  for _, r in ipairs(list.rows or {}) do if r.price then priced = true break end end
  local nm
  if #names > 0 then
    local shown = {}
    for i = 1, min(3, #names) do shown[i] = names[i] end
    local more = #names - #shown
    nm = (#shown == 1 and shown[1] or (table.concat(shown, ", ", 1, #shown - 1) .. (more > 0 and ", " or " and ") .. shown[#shown]))
      .. (more > 0 and (" and %d more"):format(more) or "")
  end
  local w
  if #(list.rows or {}) == 0 and #names == 0 then
    -- nothing is left to buy: a total of nothing is not shown (the list above says so); only training still to pay is
    if (fees or 0) > 0 then return ("Training still to pay: %s."):format(money(fees)) end
    return nil
  end
  if nm and not priced then
    w = "Still to buy: no total yet, because " .. (#names == 1 and (nm .. " has no price yet.") or ("none of " .. nm .. " has a price yet."))
    if (fees or 0) > 0 then w = w .. (" Training still to pay: %s."):format(money(fees)) end
  elseif nm then
    w = ("Still to buy: about %s%s"):format(money(list.total or 0), (fees or 0) > 0 and (" + %s training"):format(money(fees)) or "")
    w = w .. ", without " .. nm .. "."
  else
    w = ("Still to buy: about %s%s."):format(money(list.total or 0), (fees or 0) > 0 and (" + %s training"):format(money(fees)) or "")
  end
  if list.old or list.staleSeen then w = w .. " Over 24 h old: the price and its age turn amber. Over 7 days: the price counts as missing." end
  return w
end

-- The plan the shopping list is for: "all" = the page's plan (to the goal); "rank" = the same plan stopped at this rank's cap. The
-- rank plan is made once per page plan (kept while the page's plan is the same table: the guide makes a new one when anything changes).
function PUI:ShopPlan(name, v)
  local plan = v.plan
  if not plan or plan.kind ~= "crafting" then return plan, false end
  local cap = v.max or 0
  if self.shopScope ~= "rank" or cap <= (v.rank or 0) or cap >= (plan.to or 300) then return plan, false end
  local c = self.rankPlanCache
  if c and c.plan == plan and c.name == name and c.cap == cap then return c.out, true end
  local rp = PR():PlanForPlayer(name, "current", cap, {})
  self.rankPlanCache = { plan = plan, name = name, cap = cap, out = rp or plan }
  return rp or plan, rp ~= nil
end

-------------------------------------------------------------------------------
-- Recipes
-------------------------------------------------------------------------------
local function matches(r, q)
  if q == "" then return true end
  if (r.name or ""):lower():find(q, 1, true) then return true end
  if r.makes and (PD.ItemName(r.makes) or ""):lower():find(q, 1, true) then return true end
  for id in pairs(r.reagents or {}) do if (PD.ItemName(id) or ""):lower():find(q, 1, true) then return true end end
  return false
end
-- The profit tag of a recipe row: { text, tone = "good" | "bad" | "warn" | "idle" }
function PUI.ProfitTag(p)
  if not p or p.verdict == "cant" then return { text = "no price", tone = "idle" } end
  local each = p.each or 0
  local t = (each >= 0 and "+" or "-") .. money(math.abs(each))
  if p.tag == "barely beats vendor" then return { text = t, tone = "warn" } end
  return { text = t, tone = each >= 0 and "good" or "bad" }
end
-------------------------------------------------------------------------------
-- The use-level filter: "Use level [lo] to [hi]" and "Up to my level". The level is the
-- one needed to USE what a recipe makes (the item's own "Requires Level", PM.UseLevel), not its item level.
--   PUI.recipeLevel = { lo, hi } (either may be nil = open), nil = no filter.
-------------------------------------------------------------------------------
PUI.LEVEL_MAX = 60       -- the highest level a character reaches (WoW Forever and Classic Era: 60); a box takes 1 to this
-- Sets the range from what the player typed: words that are not a number count as empty; each number is held to 1..LEVEL_MAX; a
-- "from" above the "to" swaps them; both empty = no filter. Returns the range kept (or nil).
function PUI:SetRecipeLevel(lo, hi)
  local function num(v)
    v = tonumber(v)
    if not v then return nil end
    v = floor(v)
    return max(1, min(PUI.LEVEL_MAX, v))
  end
  lo, hi = num(lo), num(hi)
  if lo and hi and lo > hi then lo, hi = hi, lo end
  if not lo and not hi then self.recipeLevel = nil else self.recipeLevel = { lo, hi } end
  return self.recipeLevel
end
-- "Up to my level": the "to" box becomes the character's level; the "from" box stays (held at or under that level), or 1 when empty
function PUI:UpToMyLevel()
  local me = select(1, C.XP()) or 1
  local lo = self.recipeLevel and self.recipeLevel[1] or 1
  return self:SetRecipeLevel(min(lo, me), me)
end
-- the range in words: "from level 10 to 24", "up to level 24", "from level 10"
function PUI.LevelRangeWords(lo, hi)
  if lo and hi then return lo == hi and ("at level %d"):format(lo) or ("from level %d to %d"):format(lo, hi) end
  if hi then return ("up to level %d"):format(hi) end
  if lo then return ("from level %d"):format(lo) end
  return "at any level"
end

-- { rows = { {recipe, name, item, quality, odds, now, profit, tag, useLevel, useState} }, counts = { can, skill, all }, notLearned = { r... },
--   query, show, total, level = nil | { lo, hi, shown, of, hidden = { rows }, noLevel, noLevelNames, unknown } }
-- useState: "level" (useLevel >= 1), "none" (no use level: kits, leather, bags), "unknown" (the game has not sent the item yet),
-- "noitem" (the recipe makes no item: an enchant)
function PUI:DeskRecipes(name, rank, memo)
  local prof = PD[name]
  local out = { rows = {}, counts = { can = 0, skill = 0, all = 0 }, notLearned = {}, show = self.recipeShow or "all" }
  local range = self.recipeLevel
  if range then out.level = { lo = range[1], hi = range[2], hidden = {}, noLevel = 0, noLevelNames = {}, unknown = 0, shown = 0, of = 0 } end
  if not (prof and prof.recipes) then return out end
  local q = (self.recipeQuery or ""):lower()
  out.query = q
  local list = {}
  for _, r in ipairs(prof.recipes) do
    if PR():KnowsRecipe(name, r) then list[#list + 1] = r else out.notLearned[#out.notLearned + 1] = r end
  end
  for _, r in ipairs(list) do
    local odds = PUI.Odds(name, r, rank)
    local now = PUI.CanMake(r)
    local e = { recipe = r, name = r.name, item = r.makes, spell = (not r.makes) and r.id or nil, quality = r.quality or itemQuality(r.makes),
      odds = odds, now = now }
    local lv, why = PM().UseLevel(r)
    e.useLevel = lv
    e.useState = (lv and lv >= 1 and "level") or (lv == 0 and "none") or (why == "no item" and "noitem") or "unknown"
    if now > 0 then out.counts.can = out.counts.can + 1 end
    if odds ~= "never" then out.counts.skill = out.counts.skill + 1 end
    out.counts.all = out.counts.all + 1
    -- search (names and materials) and the three filters first; then the use level, so the page can say how many the level hid
    local keep = matches(r, q)
    if keep and out.show == "can" then keep = now > 0 end
    if keep and out.show == "skill" then keep = odds ~= "never" end
    if keep and range then
      out.level.of = out.level.of + 1
      if not PM().FitsLevel(r, range[1], range[2]) then
        keep = false
        local L = out.level
        L.hidden[#L.hidden + 1] = e
        if e.useState == "none" or e.useState == "noitem" then
          L.noLevel = L.noLevel + 1
          L.noLevelNames[#L.noLevelNames + 1] = r.makes and PD.ItemName(r.makes) or r.name
        elseif e.useState == "unknown" then L.unknown = L.unknown + 1 end
      end
    end
    if keep then
      e.profit = r.makes and PM().Profit(r, memo) or nil
      e.tag = r.makes and PUI.ProfitTag(e.profit) or nil
      out.rows[#out.rows + 1] = e
    end
  end
  if out.level then
    out.level.shown = #out.rows
    table.sort(out.level.noLevelNames)
    table.sort(out.level.hidden, function(a, b)
      local x, y = a.useLevel or -1, b.useLevel or -1
      if x ~= y then return x < y end
      return (a.name or "") < (b.name or "")
    end)
  end
  table.sort(out.rows, function(a, b)
    local x, y = PUI.ODDS_ORDER[a.odds], PUI.ODDS_ORDER[b.odds]
    if x ~= y then return x < y end
    return (a.name or "") < (b.name or "")
  end)
  table.sort(out.notLearned, function(a, b) if (a.learn or 0) ~= (b.learn or 0) then return (a.learn or 0) < (b.learn or 0) end return (a.name or "") < (b.name or "") end)
  return out
end

function PUI:FindRecipe(name, recipeName)
  for _, r in ipairs(PD[name] and PD[name].recipes or {}) do if r.name == recipeName then return r end end
  return nil
end

-- One opened recipe: { recipe, name, item, quality, makes, odds, oddsWord, now, mats = { {id,name,n,have,ok,short,open} }, worth = {...},
--   usedIn = words | nil, learned, source }
function PUI:DeskRecipe(name, r, plan, rank, memo)
  local out = { recipe = r, name = r.name, item = r.makes, spell = (not r.makes) and r.id or nil, quality = r.quality or itemQuality(r.makes),
    makes = r.count or 1 }
  local odds, notYet = PUI.Odds(name, r, rank)
  out.odds = odds
  out.oddsWord = notYet and ("not yet (learn at %d)"):format(math.max(r.learn or 1, 1)) or ("%s (%s)"):format(PUI.ODDS[odds].word, PUI.ODDS[odds].game)
  out.learned = PR():KnowsRecipe(name, r)
  if not out.learned then out.source = self:RecipeSource(name, r) end
  out.now = PUI.CanMake(r)
  out.more = max(0, PUI.CanMakeAll(r) - out.now)
  out.nowWords = ("You can make %d now"):format(out.now) .. (out.more > 0 and ("; " .. PUI.MoreWords(out.now, out.now + out.more)) or "") .. "."
  out.mats = {}
  local prof = PD[name]
  local ids = {}
  for id in pairs(r.reagents or {}) do ids[#ids + 1] = id end
  table.sort(ids, function(x, y) return (PD.ItemName(x) or "") < (PD.ItemName(y) or "") end)
  for _, id in ipairs(ids) do
    local n = r.reagents[id]
    local have = PR():StockAll(id) or 0
    out.mats[#out.mats + 1] = { id = id, name = PD.ItemName(id), n = n, have = have, ok = have >= n, short = max(0, n - have),
      quality = itemQuality(id), open = prof and PR():Maker(prof, id) or nil }
  end
  -- Worth it?: make one (the materials at the plan's prices), buy one (the auction house), and which is cheaper now
  local w = {}
  local pf = r.makes and PM().Profit(r, memo) or nil
  local cost = pf and pf.cost or PM().Cost(r.reagents, memo)
  local per = out.makes
  if cost.known then w.make = floor(cost.total / per + 0.5) w.makeWords = ("about %s"):format(money(w.make))
  elseif cost.empty then w.makeWords = "can't tell: the recipe has no materials listed"
  else
    local names = {}
    for _, id in ipairs(cost.missing) do names[#names + 1] = PD.ItemName(id) end
    w.makeWords = "can't tell yet: " .. table.concat(names, ", ") .. " has no price"
  end
  if r.makes then
    local b = PM().Buy(r.makes, memo)
    if b.each and b.source == "auction" then
      w.buy = b.each
      w.buyWords = ("about %s on the auction house \194\183 %s"):format(money(b.each), PM().AgeWords(b.age))
      w.old = b.old or nil
    elseif b.each then
      w.buy = b.each
      w.buyWords = ("about %s (%s)"):format(money(b.each), b.source == "vendor" and "trade supplier" or "your price")
    else
      w.buyWords = "no price yet"
    end
    if w.make and w.buy then
      if w.buy < w.make then w.verdict, w.tone = "Buying is cheaper right now.", "warn"
      elseif w.buy > w.make then w.verdict, w.tone = "Making is cheaper right now.", "good"
      else w.verdict = "Making and buying cost the same right now." end
    end
    if pf and pf.verdict ~= "cant" then
      w.sellWords = ("Sells for about %s after the %d%% auction cut"):format(money(pf.sell.value), floor((pf.sell.cut or 0.05) * 100 + 0.5))
        .. (pf.tag and (" (" .. pf.tag .. ")") or "")
    elseif pf then w.sellWords = "Can't tell yet: " .. (pf.why or "a price is missing") end
  end
  out.worth = w
  -- Used in the plan: the stretches whose recipe needs this item, with how many
  if r.makes and plan then
    local used = {}
    for _, sg in ipairs(plan.segments or {}) do
      local n = sg.option and sg.option.reagents and sg.option.reagents[r.makes]
      if n and sg.to > (rank or 0) then
        local nm = sg.makes and PD.ItemName(sg.makes) or sg.name
        used[#used + 1] = sg.count and ("%s (%d)"):format(nm, n * sg.count) or nm
      end
    end
    if #used > 0 then out.usedIn = table.concat(used, ", ") end
  end
  return out
end

-- Where to get an item that is not made in this profession (a small "Where to get it" panel)
function PUI:DeskWhere(name, id, plan, memo)
  local out = { id = id, name = PD.ItemName(id), quality = itemQuality(id), lines = {} }
  local it = PD.Item(id) or {}
  local b = PM().Buy(id, memo)
  if b.source == "vendor" then
    out.lines[#out.lines + 1] = ("Trade supplier: %s each (a trade goods vendor; ask a city guard)"):format(money(b.each))
  elseif it.vendors then
    out.lines[#out.lines + 1] = "Trade suppliers sell it (not on your side, or limited stock)."
  end
  if b.source == "auction" then
    out.lines[#out.lines + 1] = ("Auction house: about %s each \194\183 %s"):format(money(b.each), PM().AgeWords(b.age))
  elseif b.source ~= "vendor" then
    out.lines[#out.lines + 1] = b.staleAuction and "Auction house: the last price is over 7 days old (or has no date): scan again."
      or "Auction house: no price yet. Scan at the auction house, or set one with /panoply price."
  end
  if b.source == "you" then out.lines[#out.lines + 1] = ("Your price: %s each (/panoply price)"):format(money(b.each)) end
  if it.farm and it.farm[1] then
    local zs = {}
    for i, f in ipairs(it.farm) do if i <= 3 then zs[#zs + 1] = f.name or (f.map and C.MapName(f.map)) or "?" end end
    out.lines[#out.lines + 1] = "Drops in: " .. table.concat(zs, ", ")
  end
  if PD.IsDisenchantMat and PD.IsDisenchantMat(id) then out.lines[#out.lines + 1] = "Disenchanting green items gives it." end
  local have, bags, bank, mail = PR():StockAll(id)
  out.lines[#out.lines + 1] = ("You have %d (bags %d \194\183 bank %d%s)."):format(have or 0, bags or 0, bank or 0, (mail or 0) > 0 and (" \194\183 mail " .. mail) or "")
  return out
end

-------------------------------------------------------------------------------
-- Profit
-------------------------------------------------------------------------------
-- { rows = { {recipe, item, name, quality, sells, mats, each, floor, age, old, listed, tag} } (most profit each first),
--   cant = { {recipe, item, name, quality, why} }, newest = age of the newest auction price used, none = no auction price at all }
function PUI:DeskProfit(name, learnable, memo)
  local prof = PD[name]
  local out = { rows = {}, cant = {} }
  for _, r in ipairs(prof and prof.recipes or {}) do
    if r.makes and (learnable or PR():KnowsRecipe(name, r)) then
      local p = PM().Profit(r, memo)
      local e = { recipe = r, item = r.makes, name = PD.ItemName(r.makes) or r.name, quality = r.quality or itemQuality(r.makes) }
      if p.verdict == "cant" then
        e.why = p.why
        out.cant[#out.cant + 1] = e
      else
        e.sells, e.mats, e.each, e.tag = p.sell.value, p.cost.total, p.each, p.tag
        e.floor, e.age, e.old, e.listed = p.sell.floor, p.sell.age, p.sell.old, p.sell.listed
        if e.age and (out.newest == nil or e.age < out.newest) then out.newest = e.age end
        out.rows[#out.rows + 1] = e
      end
    end
  end
  table.sort(out.rows, function(a, b) if a.each ~= b.each then return a.each > b.each end return a.name < b.name end)
  table.sort(out.cant, function(a, b) return a.name < b.name end)
  out.none = #out.rows == 0 and out.newest == nil
  return out
end

-- A gathering profession's Profit (what is worth selling raw): what you gathered with it on this character
-- (Panoply's gather log, Engine/ProfCamp.lua), each item's auction price after the cut (the same rules as the crafted items: PM.Sell,
-- smoothed price, age, the vendor floor); an item with no usable price goes under "Can't tell yet" with the reason. Nothing is guessed:
-- the add-on has no data of what a node gives, so only what the log counted is listed.
-- { rows = { {id, name, quality, n, sells, floor, age, old, listed, tag} } (most each first), cant = { {id, name, quality, n, why} },
--   newest, logged = items counted in all }
function PUI:DeskGatherProfit(name)
  local PC = Panoply.ProfCamp
  local log = PC and PC:Log(false)
  local out = { rows = {}, cant = {}, logged = PC and PC:Logged(name) or 0 }
  for nm, e in pairs(log and log[name] or {}) do
    if type(e) == "table" and e.id then
      local q = e.q or itemQuality(e.id)
      local sell = PM().Sell(e.id, 1)
      local x = { id = e.id, name = PD.ItemName(e.id) or nm, quality = q, n = e.n or 0 }
      if sell.none then
        x.why = (sell.why or "no auction price") .. (sell.floor and ("; a vendor pays " .. money(sell.floor)) or "")
        out.cant[#out.cant + 1] = x
      else
        x.sells, x.floor, x.age, x.old, x.listed = sell.value, sell.floor, sell.age, sell.old, sell.listed
        x.tag = sell.vendorBetter and "vendor it" or (sell.barely and "barely beats vendor") or nil
        if x.age and (out.newest == nil or x.age < out.newest) then out.newest = x.age end
        out.rows[#out.rows + 1] = x
      end
    end
  end
  table.sort(out.rows, function(a, b) if a.sells ~= b.sells then return a.sells > b.sells end return a.name < b.name end)
  table.sort(out.cant, function(a, b) return a.name < b.name end)
  return out
end

-------------------------------------------------------------------------------
-- More detail: the WoW Forever line (the only thing More detail adds)
-------------------------------------------------------------------------------
-- { parts = { words }, tip = words } or nil off WoW Forever
function PUI:ForeverLine(name, v, snap)
  if not C.IsForever() then return nil end
  local parts, tips = {}, {}
  local rows = self.CampRows and self:CampRows(name, v.rank, snap) or {}
  local known, total = 0, 0
  for _, e in ipairs(rows) do
    if e.camp then
      total = total + 1
      if e.camp.state == "known" then known = known + 1 end
    end
  end
  if total > 0 then parts[#parts + 1] = ("Campsite: %d of %d objects known"):format(known, total) end
  if snap and (snap.favor or snap.rep) then
    parts[#parts + 1] = ("Trade camp: %s%s"):format(snap.favor and ("Favor %d"):format(snap.favor) or "Favor not known yet",
      (snap.rep and snap.rep.standing) and (" \194\183 " .. snap.rep.standing) or "")
  end
  if v.rank and v.kind == "crafting" then
    for _, at in ipairs({ 150, 225, 300 }) do
      if v.rank < at then parts[#parts + 1] = ("Next Legacy mark: %d"):format(at) break end
    end
  end
  local spec = PR().SpecNote and PR():SpecNote(name, v.rank)
  if spec and spec ~= "" then parts[#parts + 1] = "Specialization: hover" tips[#tips + 1] = spec end
  local n = v.next
  if n and n.perkNote then tips[#tips + 1] = n.perkNote end
  if #parts == 0 then parts[1] = "Nothing extra for this profession." end
  return { parts = parts, text = "WoW Forever: " .. table.concat(parts, " \194\183 "), tip = #tips > 0 and table.concat(tips, "\n") or nil }
end

-------------------------------------------------------------------------------
-- Opening an item from anywhere, and Back: "can make N Medium Leather" opens Medium Leather
-------------------------------------------------------------------------------
-- An item of this profession opens its recipe in Recipes; anything else opens "Where to get it". `from` = the words of the Back link.
-- The Back list holds the places of the profession shown (entries of another profession are dropped when a new one is added, and
-- Back skips them), at most PUI.BACK_MAX: the oldest go first.
PUI.BACK_MAX = 20
function PUI:PushBack(from)
  local name = self.selected
  local keep = {}
  for _, b in ipairs(self.backStack) do if b.prof == name then keep[#keep + 1] = b end end
  keep[#keep + 1] = { page = self.page, open = self.deskOpen, from = from or "where you were", prof = name }
  while #keep > PUI.BACK_MAX do table.remove(keep, 1) end
  self.backStack = keep
end
function PUI:OpenItem(id, from)
  local name = self.selected
  local prof = name and PD[name]
  local r = (prof and id) and PR():Maker(prof, id) or nil
  local target = r and { kind = "recipe", name = r.name } or { kind = "item", id = id }
  self:PushBack(from)
  self.deskOpen = target
  self.page = "Recipes"
  if Panoply.Menu then Panoply.Menu:RefreshCurrent() end
  return target
end
function PUI:OpenRecipeNamed(recipeName, from)
  self:PushBack(from)
  self.deskOpen = { kind = "recipe", name = recipeName }
  self.page = "Recipes"
  if Panoply.Menu then Panoply.Menu:RefreshCurrent() end
end
-- the newest Back place of the profession shown: its index, or nil
local function backTop(self)
  for i = #self.backStack, 1, -1 do if self.backStack[i].prof == self.selected then return i end end
  return nil
end
-- the Back link's words, or nil
function PUI:BackWords()
  local i = backTop(self)
  return i and ("Back to " .. self.backStack[i].from) or nil
end
function PUI:Back()
  local i = backTop(self)
  if not i then return false end
  local b = self.backStack[i]
  -- (the place, and anything newer, which can only be another profession's)
  for k = #self.backStack, i, -1 do table.remove(self.backStack, k) end
  self.page, self.deskOpen = b.page, b.open
  if Panoply.Menu then Panoply.Menu:RefreshCurrent() end
  return true
end
-- picking a recipe in the list itself (no Back: it is the same list)
function PUI:PickRecipe(recipeName)
  self.deskOpen = { kind = "recipe", name = recipeName }
  if Panoply.Menu then Panoply.Menu:RefreshCurrent() end
end
