-- Panoply Suite profession planner (own algorithm).
-- Dynamic programme over skill points using recipe colour thresholds from the generated open data
-- (VMaNGOS, via PanoplySuite_QuestData), corrected by what the live profession window shows.
-- Two strategies: "cheapest" (gold first, time as tie-breaker) and "fastest" (time first).
local ADDON, Panoply = ...
local PR = {}
Panoply.Professions = PR
local PD, C, U = Panoply.ProfData, Panoply.Compat, Panoply.Util

PR.MAX_SEGMENT = 60
PR.SECONDS_PER_NODE = 50        -- find + mine one node, including riding between them (estimate)
PR.SECONDS_PER_CRAFT = 3        -- cast time + clicking
PR.SECONDS_PER_CATCH = 12       -- cast, wait, loot
PR.COPPER_PER_SECOND = 2        -- how "cheapest" values your time (tie-breaker only)
PR.OWN_GATHER_WEIGHT = 0.15     -- "cheapest": your own mining time counts this much (it is free gold)
PR.RELIABILITY = 1.25           -- price multiplier for things you can't just buy from a vendor
-- Rare nodes spawn in place of common ones; they are a bonus, never a plan.
PR.RARE_NODES = { ["Silver Vein"] = true, ["Gold Vein"] = true, ["Truesilver Deposit"] = true, ["Incendicite Mineral Vein"] = true,
  ["Lesser Bloodstone Deposit"] = true, ["Dark Iron Deposit"] = true }
-- Words for the gathering professions that are not Mining (Mining keeps its own wording).
PR.GATHER_TEXT = {
  Herbalism = { verb = "Pick", where = "the fields", tip = "turn on Find Herbs so herbs show on your minimap." },
  Skinning = { verb = "Skin", where = "the wilds", tip = "kill and loot the beast first, then skin it." },
}

-------------------------------------------------------------------------------
-- Colour thresholds (data, corrected by live observations)
-------------------------------------------------------------------------------
function PR:Thresholds(profName, r)
  local obs = Panoply.db and Panoply.db.tradeObservations and Panoply.db.tradeObservations[profName]
  local o = obs and obs[r.name]
  local learn = math.max(r.learn or 1, 1)
  if not o then return learn, r.yellow, r.green, r.grey end
  return o.learn or learn, o.yellow or r.yellow, o.green or r.green, o.grey or r.grey
end

-- Chance that one craft/gather at `skill` gives a point.
function PR.Chance(skill, learn, yellow, green, grey)
  if skill < learn or skill >= grey then return 0 end
  if skill < yellow then return 1 end
  return (grey - skill) / (grey - yellow)
end

-- Expected crafts to go from skill a to b with one recipe (nil when it greys out first).
function PR:ExpectedCrafts(profName, r, a, b)
  local l, y, g, gr = self:Thresholds(profName, r)
  local n = 0
  for s = a, b - 1 do
    local p = PR.Chance(s, l, y, g, gr)
    if p <= 0 then return nil end
    n = n + 1 / p
  end
  return n
end

-- Record what the live trade-skill window shows, tightening thresholds; remembers known recipes.
-- difficulty: "optimal"(orange) "medium"(yellow) "easy"(green) "trivial"(grey)
function PR:Observe(profName, recipeName, difficulty, skill)
  if not (Panoply.db and profName and recipeName and skill) then return end
  if Panoply.cdb then
    Panoply.cdb.knownRecipes = Panoply.cdb.knownRecipes or {}
    Panoply.cdb.knownRecipes[profName] = Panoply.cdb.knownRecipes[profName] or {}
    Panoply.cdb.knownRecipes[profName][recipeName] = true
  end
  local prof = PD[profName]
  if not prof then return end
  local r
  for _, x in ipairs(prof.recipes or {}) do if x.name == recipeName then r = x end end
  for _, x in ipairs(prof.smelting or {}) do if x.name == recipeName then r = x end end
  if not r then return end
  Panoply.db.tradeObservations[profName] = Panoply.db.tradeObservations[profName] or {}
  local o = Panoply.db.tradeObservations[profName][recipeName] or {}
  local l, y, g, gr = self:Thresholds(profName, r)
  if difficulty == "optimal" and y <= skill then o.yellow = skill + 1 end
  if difficulty == "medium" and (y > skill) then o.yellow = skill end
  if difficulty == "medium" and g <= skill then o.green = skill + 1 end
  if difficulty == "easy" and g > skill then o.green = skill end
  if difficulty == "easy" and gr <= skill then o.grey = skill + 1 end
  if difficulty == "trivial" and gr > skill then o.grey = skill end
  Panoply.db.tradeObservations[profName][recipeName] = o
end

function PR:ObserveOpenWindow()
  local res = C.ReadOpenTradeSkill()
  if not res or not res.name or not res.rank then return 0 end
  local n = 0
  for _, r in ipairs(res.recipes) do self:Observe(res.name, r.name, r.difficulty, res.rank); n = n + 1 end
  Panoply:Fire("PROF_KNOWLEDGE", res.name)
  return n
end

function PR:KnowsRecipe(profName, r)
  if not r then return false end
  if r.source == "auto" then return true end
  local k = Panoply.cdb and Panoply.cdb.knownRecipes and Panoply.cdb.knownRecipes[profName]
  if k and k[r.name] then return true end
  if r.id and C.KnowsSpell(r.id) then return true end
  return false
end

function PR:MarkRecipeKnown(profName, name)
  if not (Panoply.cdb and profName and name) then return end
  Panoply.cdb.knownRecipes = Panoply.cdb.knownRecipes or {}
  Panoply.cdb.knownRecipes[profName] = Panoply.cdb.knownRecipes[profName] or {}
  Panoply.cdb.knownRecipes[profName][name] = true
end

-- "You have learned how to create a new item: Rough Bronze Boots." -> find the profession.
function PR:LearnedFromText(msg)
  msg = C.Readable(msg)   -- a line the game hides (a "secret" string) is never read
  if type(msg) ~= "string" then return nil end
  local name = msg:match("learned how to create a new item: (.-)%.?$") or msg:match("You have learned a new spell: (.-)%.?$")
    or msg:match("learned how to create (.-)%.?$")
  if not name then return nil end
  for _, pn in ipairs(PD.ORDER) do
    local prof = PD[pn]
    for _, r in ipairs(prof and prof.recipes or {}) do
      if r.name == name or (r.makes and PD.ItemName(r.makes) == name) then self:MarkRecipeKnown(pn, r.name) return pn, r.name end
    end
  end
  return nil
end

-------------------------------------------------------------------------------
-- Items you have: bags + bank (+ mail seen at the mailbox); and what of it counts as stock (Include bank)
-------------------------------------------------------------------------------
function PR:Have(id)
  local n = C.ItemCount(id, true) or 0
  local mail = Panoply.cdb and Panoply.cdb.mailItems and Panoply.cdb.mailItems[id] or 0
  return n + mail, n, mail
end

function PR:HaveInBags(id) return C.ItemCount(id, false) or 0 end

-- (0.9.9.9, one stock rule: the bank is always counted) What you HAVE, for
-- planning and shopping, is your bags + bank + mail everywhere: the Professions page, the plan's stock key and the guide's steps
-- (Engine/ProfGuide.lua G:StockSig, the "have" goals) and the profession window's stock. What you CAN MAKE NOW is what your bags make
-- (what Craft, Make and Make all use); where the bank or the mail would allow more, the words say so. The account switch
-- PanoplySuiteDB.profIncludeBank (0.9.6 to 0.9.9.8.1) stays readable so an older account loads, and changes nothing; its buttons are gone.
function PR:IncludeBank() return true end
function PR:SetIncludeBank(on) Panoply:SetOption("profIncludeBank", on and true or false) end
PR.BANK_LABEL = "Include bank"
PR.BANK_TIP = "When on, Can make counts, Have mats, reserved favourites and the shopping list also count materials in your bank. Make and Make All still use only what is in your bags."

-- What this character owns of an item: bags (live), bank, mail. The bank is the Inventory store's last saved bank where that store
-- is kept (the game's own count leaves the bank out while it is closed on some clients), else the game's count.
-- (bankOf: PR:BankReader()'s function, for a caller that asks about many items at once)
function PR:Owned(id, bankOf)
  local bags = C.ItemCount(id, false) or 0
  local bank
  if bankOf == nil then bankOf = self:BankReader() end
  if bankOf then
    bank = bankOf(id)
  else
    bank = math.max(0, (C.ItemCount(id, true) or 0) - bags)
  end
  local mail = Panoply.cdb and Panoply.cdb.mailItems and Panoply.cdb.mailItems[id] or 0
  return bags, bank, mail
end
-- A function id -> how many this character's last saved bank holds (the Inventory store), or false when that store is not kept
function PR:BankReader()
  local inv = Panoply.Inventory
  if not (inv and inv.Enabled and inv:Enabled()) then return false end
  local _, me = inv:Me()
  local counts = inv:Counts()
  -- one reader while the store's counts are the same table (the store makes a new one when anything changes): a page that asks about
  -- every material of a profession builds it once, not once per item
  local m = self.bankReaderMemo
  if m and m.counts == counts and m.me == me then return m.fn end
  local fn = function(id)
    local c = counts[id]
    c = c and c[me]
    return c and c.bank or 0
  end
  self.bankReaderMemo = { counts = counts, me = me, fn = fn }
  return fn
end

-- What counts as stock for planning and shopping (the one rule above): bags + bank + mail. Returns counted, bags, bank, mail.
function PR:StockAll(id, bankOf)
  local bags, bank, mail = self:Owned(id, bankOf)
  return bags + bank + mail, bags, bank, mail
end
PR.Stock = PR.StockAll

-- "your bags" or "your bags, bank and mail": what the shopping list has taken off
function PR:StockWords() return self:IncludeBank() and "your bags, bank and mail" or "your bags" end

-- "5 more in bank", "5 more in bank, 4 in mail", "4 in mail", or nil: what you own that is not in your bags
function PR.ElsewhereText(bank, mail)
  local parts = {}
  if (bank or 0) > 0 then parts[#parts + 1] = bank .. " more in bank" end
  if (mail or 0) > 0 then parts[#parts + 1] = mail .. " in mail" end
  return #parts > 0 and table.concat(parts, ", ") or nil
end

-- Other characters of this account on this realm who hold an item (the Inventory store): pull notes such as
-- "8 Linen Cloth on Mirabel (bags)". They are never added to any count. A character known to be of the other side is left out
-- (it cannot mail to you).
function PR:AltNotes(id, name)
  local inv = Panoply.Inventory
  if not (inv and inv.Enabled and inv:Enabled() and inv.Counts) then return {} end
  local counts = inv:Counts()[id]
  if not counts then return {} end
  local _, me, p = inv:Me()
  local out = {}
  for _, who in ipairs(inv:Characters()) do
    local cn = who ~= me and counts[who]
    local c = cn and inv:Char(who)
    if cn and not (c and c.faction and p and p.faction and c.faction ~= p.faction) then
      for _, where in ipairs({ "bags", "bank" }) do
        if (cn[where] or 0) > 0 then
          out[#out + 1] = { who = who, where = where, n = cn[where], text = ("%d %s on %s (%s)"):format(cn[where], name or PD.ItemName(id), who, where) }
        end
      end
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- Live skills
-------------------------------------------------------------------------------
function PR:CurrentSkill(profName)
  local line = PD.SKILL_LINES[profName]
  for _, s in ipairs(C.GetSkills()) do
    if s.name == profName or (line and s.skillLineID == line) then return s.rank or 0, s.max or 0 end
  end
  return nil
end

function PR:Ranks(prof) return prof.ranks or PD.STANDARD_RANKS end

function PR:RankFor(prof, max)
  for i, rk in ipairs(self:Ranks(prof)) do if (max or 0) < rk.max then return i, rk end end
  return nil
end

-------------------------------------------------------------------------------
-- Cost model
-------------------------------------------------------------------------------
local function makersIndex(prof)
  if prof._makers then return prof._makers end
  local m = {}
  for _, r in ipairs(prof.recipes or {}) do if r.makes and not m[r.makes] then m[r.makes] = r end end
  prof._makers = m
  return m
end

function PR:Maker(prof, itemID) return makersIndex(prof)[itemID] end

local smeltIndex
local function smelterOf(itemID)
  if not smeltIndex then
    smeltIndex = {}
    local M = PD.Mining
    for _, r in ipairs(M and M.smelting or {}) do if r.makes then smeltIndex[r.makes] = r end end
  end
  return smeltIndex[itemID]
end
PR.SmelterOf = smelterOf

local ORE = {}
local function isOre(id)
  if ORE[id] == nil then
    ORE[id] = false
    for _, n in ipairs(PD.Mining and PD.Mining.nodes or {}) do
      for _, o in ipairs(n.oreIds or {}) do if o == id then ORE[id] = true end end
    end
  end
  return ORE[id]
end
PR.IsOre = isOre

-- Money and seconds to obtain one unit of item `id`. ctx.mining = player can mine/smelt.
-- Making it yourself (bolts, bars) wins on "cheapest" whenever it costs no more gold.
local function better(money, ws, best, ctx)
  if ctx.strategy ~= "fastest" and money <= best.money then return true end
  return PR.Score(money, ws, ctx) < PR.Score(best.money, best.ws, ctx)
end

function PR:ReagentCost(prof, id, ctx, depth)
  depth = depth or 0
  -- 0.9.9.9: the price a plan pays is Engine/ProfMarket.lua's: your price, else the cheaper of your side's vendor and the
  -- auction house's smoothed recent price (over 7 days old counts as missing). A material with no price is never 0: the route
  -- search weighs it at the data's own estimate (or PM.NO_PRICE_RANK when there is none), and Finish lists it as unpriced.
  local price, real, b = Panoply.ProfMarket.RankEach(id, ctx.priceMemo)
  local src = b.source
  local it = PD.Item(id) or {}
  local buyMoney, buySec
  if src == "vendor" then buyMoney, buySec = price, 2
  elseif src == "you" then buyMoney, buySec = price, 10
  else buyMoney, buySec = price * PR.RELIABILITY, (it.farm and it.farm[1]) and 25 or 12 end
  -- ws = seconds as the strategy weighs them (own gathering is cheap time when saving gold)
  local best = { money = buyMoney, sec = buySec, ws = buySec, how = src == "vendor" and "vendor" or "ah", unpriced = not real or nil }
  if depth < 3 then
    local m = makersIndex(prof)[id]
    -- (a material only a cooldown recipe makes is bought, never "made yourself": the plan would wait days for each one)
    if m and not m.cooldown then
      local mm, ms, mw = self:CraftCost(prof, m, ctx, depth + 1)
      local per = 1 / (m.count or 1)
      if better(mm * per, mw * per, best, ctx) then best = { money = mm * per, sec = ms * per, ws = mw * per, how = "craft", recipe = m } end
    end
    local sm = ctx.mining and smelterOf(id)
    if sm then
      local mm, ms, mw = 0, PR.SECONDS_PER_CRAFT, PR.SECONDS_PER_CRAFT
      for rid, n in pairs(sm.reagents or {}) do
        local c = self:ReagentCost(PD.Mining, rid, ctx, depth + 1)
        mm, ms, mw = mm + c.money * n, ms + c.sec * n, mw + c.ws * n
      end
      local per = 1 / (sm.count or 1)
      if better(mm * per, mw * per, best, ctx) then best = { money = mm * per, sec = ms * per, ws = mw * per, how = "smelt", recipe = sm } end
    end
    if ctx.mining and isOre(id) then
      local FFi = Panoply.FarmFinder   -- the one farm-time estimate (Modules/FarmFinder/Core.lua FF.SecondsPerUnit)
      local sec = (FFi and FFi.SecondsPerUnit and FFi.SecondsPerUnit(id)) or PR.SECONDS_PER_NODE / 2
      local mine = { money = price * 0.3, sec = sec, ws = sec * ((ctx.strategy == "fastest") and 1 or PR.OWN_GATHER_WEIGHT), how = "mine" }
      if PR.Score(mine.money, mine.ws, ctx) < PR.Score(best.money, best.ws, ctx) then best = mine end
    end
  end
  return best
end

function PR.Score(money, sec, ctx)
  if ctx and ctx.strategy == "fastest" then return sec * 100 + money * 0.02 end
  return money + sec * PR.COPPER_PER_SECOND
end

-- money, real seconds, strategy-weighted seconds
function PR:CraftCost(prof, r, ctx, depth)
  local money, sec, ws = 0, PR.SECONDS_PER_CRAFT, PR.SECONDS_PER_CRAFT
  for id, n in pairs(r.reagents or {}) do
    local c = self:ReagentCost(prof, id, ctx, depth or 0)
    money, sec, ws = money + c.money * n, sec + c.sec * n, ws + c.ws * n
  end
  return money, sec, ws
end

-------------------------------------------------------------------------------
-- Which options a plan may use
-------------------------------------------------------------------------------
-- Where YOU get a recipe, by your side. A recipe the data lists as a "drop" because no Alliance
-- vendor sells it, but which a vendor of your side (or a neutral one) sells (its `allNpcs`: the 11 Horde vendors), is a
-- vendor recipe for you at that vendor's price (`vendorFee`). A "vendor" recipe that only the other side's vendors sell is a
-- drop for you (you cannot buy it). "Your side" is the check (ProfGuide G.NpcFriendly: never an unknown side), and the
-- vendor must have a known spot, as ProfGuide:FriendlyNearest asks. Data without `allNpcs`, or no side for the player: as listed.
local function sideVendor(ids)
  local G = Panoply.ProfGuide
  if not (G and G.NpcFriendly) then return nil end
  for _, id in ipairs(ids or {}) do
    if G.NpcFriendly(id) then
      local s = PD.NpcSpot(id)
      if s and s.map then return true end
    end
  end
  return false
end
function PR:RecipeSource(r)
  if not (r and r.allNpcs and (r.source == "drop" or r.source == "vendor") and PD.PlayerSide and PD.PlayerSide()) then
    return r and r.source, r and r.fee
  end
  local mine = sideVendor(r.allNpcs)
  if mine == nil then return r.source, r.fee end
  if r.source == "drop" and mine then return "vendor", r.vendorFee or r.fee end
  if r.source == "vendor" and not mine then return "drop", r.fee end
  return r.source, r.fee
end
function PR:RecipeFee(r) return select(2, self:RecipeSource(r)) or 0 end

function PR:Usable(profName, prof, r, ctx)
  -- A recipe with a cooldown is never a levelling step, whether you know it or not: one Mooncloth every four days is no way to
  -- gain skill points. This rule comes BEFORE the "you know it" shortcut below (it used to come after it, so a Tailor who knew
  -- Mooncloth was told to make 104 of them).
  if r.cooldown then return false, "cooldown" end
  -- A recipe you already know needs none of the checks below: its pattern is found, its reputation earned, its specialisation
  -- chosen, and the game itself has shown it exists on WoW Forever.
  if self:KnowsRecipe(profName, r) then return true end
  if r.foreverMissing then return false, "forever" end   -- not in the WoW Forever recipe table
  if self:RecipeSource(r) == "drop" and not ctx.allowDrops then return false, "drop" end
  if r.rep then return false, "reputation" end
  if r.spec and r.spec ~= ctx.spec then return false, "spec" end
  if not (r.source == "trainer" or r.source == "auto" or r.source == "vendor" or r.source == "drop") then return false, "unknown" end
  return true
end

function PR:NodeUsable(node, level)
  if PR.RARE_NODES[node.name] or node.name:find("^Ooze Covered") then return false end
  for _, z in ipairs(node.zones or {}) do if (z.minLevel or 1) <= (level or 60) + 3 then return true end end
  return false
end

-------------------------------------------------------------------------------
-- Fishing model (own, UNVERIFIED): a zone is fine once skill >= zone skill + 70; catches per
-- skill point grow with skill.
-------------------------------------------------------------------------------
PR.FISH_MARGIN = 70
function PR.CatchesPerPoint(s)
  if s < 75 then return 1 elseif s < 150 then return 2 elseif s < 225 then return 3.5 else return 5 end
end

function PR:FishZones(skill, level)
  local out = {}
  for _, z in ipairs(PD.Fishing and PD.Fishing.zones or {}) do
    if (z.skill or 0) + PR.FISH_MARGIN <= math.max(skill, 1) + 70 and (z.minLevel or 1) <= (level or 60) + 2 then out[#out + 1] = z end
  end
  -- best: the highest zone skill you can handle (more fish, fewer junk casts), prefer Alliance-friendly low zones on ties
  table.sort(out, function(a, b)
    local ra, rb = (a.skill or 0) + PR.FISH_MARGIN <= skill, (b.skill or 0) + PR.FISH_MARGIN <= skill
    if ra ~= rb then return ra end
    if (a.minLevel or 1) ~= (b.minLevel or 1) then return (a.minLevel or 1) < (b.minLevel or 1) end
    return (a.skill or 0) < (b.skill or 0)
  end)
  return out
end

-------------------------------------------------------------------------------
-- Use what you have. Before the cheapest / fastest
-- plan, a "from your skill" plan starts with the recipes you ALREADY KNOW that are still orange or yellow at your skill and that
-- your stock (PR:Stock: the bags; with Include bank, the bank and the mail too) pays for. Green and grey recipes are never used
-- for this, and no recipe is learned for it. What the stock does not cover may only be plain vendor goods (thread, vials, flux).
-- The plan's own next recipe is not one of them, and what that recipe needs is held back for it: the stretches use what is spare
-- (so what you gather or buy for the plan's step is not spent on something else on the way).
-- Recipes are ranked by how much of them comes from your stock, then by the gold still to spend per skill point, then by the
-- points they give. A stretch asks for the crafts the stock pays for, with the planner's own chance (PR.Chance: a yellow craft
-- counts as less than a point), and ends where the recipe turns green or the materials run out. What a stretch uses is gone for
-- the next one; what it makes (bolts) is there for it. Fishing and the gathering professions have no such stretches.
-------------------------------------------------------------------------------
PR.USE_TITLE = "Use what you have"
PR.USE_MAX = 40           -- the most stretches one plan starts with

local function vendorMat(id)
  local _, src = PD.ItemPrice(id)
  return src == "vendor" and not PD.VendorLimited(id)
end
PR.VendorMat = vendorMat

-- what is left of your stock while the stretches are worked out (an item is read when first asked for)
local function newLedger(self)
  local bankOf = self:BankReader()
  return setmetatable({}, { __index = function(t, id) local n = self:Stock(id, bankOf) rawset(t, id, n) return n end })
end
local function copyLedger(L)
  local c = setmetatable({}, getmetatable(L))
  for k, v in pairs(L) do c[k] = v end
  return c
end
local function sortedIds(t)
  local ids = U.Keys(t or {})
  table.sort(ids)
  return ids
end

-- Take `want` of an item out of the ledger: what is there, then made from what is there with a recipe of this profession you
-- know (bolts from cloth, two levels deep). Returns how many it got.
function PR:DrawStock(L, profName, prof, id, want, depth)
  depth = depth or 0
  local have = L[id]
  local got = math.min(have, want)
  L[id] = have - got
  if got >= want or depth >= 2 then return got end
  local m = makersIndex(prof)[id]
  if not (m and not m.cooldown and m.reagents and next(m.reagents) and self:KnowsRecipe(profName, m)) then return got end
  local per = math.max(1, m.count or 1)
  while got < want do
    local T = copyLedger(L)
    local ok = true
    for _, rid in ipairs(sortedIds(m.reagents)) do
      local rn = m.reagents[rid]
      if self:DrawStock(T, profName, prof, rid, rn, depth + 1) < rn then ok = false break end
    end
    if not ok then break end
    for k, v in pairs(T) do L[k] = v end
    local take = math.min(per, want - got)
    got = got + take
    L[id] = L[id] + (per - take)   -- what the craft makes beyond what was asked for stays in stock
  end
  return got
end

-- One craft of r paid from the ledger. Returns ok, units taken from stock, units to buy, copper to buy them.
local function payCraft(self, L, profName, prof, r)
  local own, buy, cost = 0, 0, 0
  for _, id in ipairs(sortedIds(r.reagents)) do
    local n = r.reagents[id]
    local got = self:DrawStock(L, profName, prof, id, n, 0)
    own = own + got
    if got < n then
      if not vendorMat(id) then return false end
      buy = buy + (n - got)
      cost = cost + (n - got) * (PD.ItemPrice(id) or 0)
    end
  end
  if own <= 0 then return false end   -- nothing of this craft is yours: that is the plan's business
  return true, own, buy, cost
end

-- What recipe r gives from the ledger at skill s, never past `limit`: { option, k (crafts paid for), crafts (expected crafts, as the
-- planner counts them), to, own, buy, cost, ledger (the ledger after it) }, or nil when it is not orange or yellow there or the
-- stock pays for no craft.
function PR:StockRun(profName, prof, r, L, s, limit)
  local l, y, g, gr = self:Thresholds(profName, r)
  if s < l or s >= g or s >= gr then return nil end
  local top = math.min(limit, g, gr)
  if top <= s then return nil end
  local needAll = 0
  for e = s, top - 1 do
    local p = PR.Chance(e, l, y, g, gr)
    if p <= 0 then return nil end
    needAll = needAll + 1 / p
  end
  local maxCrafts = math.max(1, math.ceil(needAll - 0.05))
  local T = copyLedger(L)
  local k, own, buy, cost = 0, 0, 0, 0
  while k < maxCrafts do
    local T2 = copyLedger(T)
    local ok, o, b, c = payCraft(self, T2, profName, prof, r)
    if not ok then break end
    T, k, own, buy, cost = T2, k + 1, own + o, buy + b, cost + c
  end
  if k == 0 then return nil end
  local e, crafts = top, needAll
  if k < maxCrafts then
    -- the stock runs out first: the skill those crafts are expected to reach (at least one point: a yellow craft more likely
    -- gives its point than not)
    local left = k
    e, crafts = s, k
    while e < top do
      local need = 1 / PR.Chance(e, l, y, g, gr)
      if left + 1e-9 < need then break end
      left, e = left - need, e + 1
    end
    if e < top and left * PR.Chance(e, l, y, g, gr) >= 0.5 then e = e + 1 end
    if e == s then e = s + 1 end
  end
  if r.makes then T[r.makes] = T[r.makes] + k * math.max(1, r.count or 1) end
  return { option = r, k = k, crafts = crafts, to = e, own = own, buy = buy, cost = cost, ledger = T }
end

local function betterRun(a, b, s)
  if not b then return true end
  local ca, cb = a.own / (a.own + a.buy), b.own / (b.own + b.buy)
  if math.abs(ca - cb) > 1e-9 then return ca > cb end                 -- how much of it is yours
  local ga, gb = a.cost / (a.to - s), b.cost / (b.to - s)
  if math.abs(ga - gb) > 1e-9 then return ga < gb end                 -- the gold still to spend, per point
  if a.to ~= b.to then return a.to > b.to end                          -- the points it gives
  return (a.option.name or "") < (b.option.name or "")
end

-- What the plan's own next segment needs is not spare: that much of your stock is held back for it (and, where it needs
-- something you make yourself and do not hold, what that is made from).
local function holdBack(self, L, profName, prof, id, qty, depth)
  local have = L[id]
  local h = math.min(have, qty)
  L[id] = have - h
  local rest = qty - h
  if rest <= 0 or depth >= 2 then return end
  local m = makersIndex(prof)[id]
  if not (m and not m.cooldown and m.reagents and self:KnowsRecipe(profName, m)) then return end
  local crafts = math.ceil(rest / math.max(1, m.count or 1))
  for rid, rn in pairs(m.reagents) do holdBack(self, L, profName, prof, rid, rn * crafts, depth + 1) end
end

-- The stretches a plan from `from` starts with, and the skill they reach (`from` when there are none). `nextSeg`: the plan's
-- own next segment. Its recipe is the plan's business (the guide gathers or buys for it, then crafts), so it is no stretch, and
-- the materials it needs are held back for it: only what is spare goes to other recipes.
function PR:StockFirst(profName, prof, from, to, nextBound, nextSeg)
  local L = newLedger(self)
  local skip = nextSeg and nextSeg.option
  if skip then
    local count = math.ceil((nextSeg.crafts or 0) - 0.05)
    for id, n in pairs(skip.reagents or {}) do holdBack(self, L, profName, prof, id, n * count, 0) end
  end
  local segs, s = {}, from
  for _ = 1, PR.USE_MAX do
    if s >= to then break end
    local limit = math.min(to, nextBound(s))
    local best
    for _, r in ipairs(prof.recipes or {}) do
      if r ~= skip and not r.cooldown and r.reagents and next(r.reagents) and self:KnowsRecipe(profName, r) then
        local run = self:StockRun(profName, prof, r, L, s, limit)
        if run and betterRun(run, best, s) then best = run end
      end
    end
    if not best then break end
    local last = segs[#segs]
    if last and last.option == best.option then
      last.to, last.crafts, last.stockCrafts = best.to, last.crafts + best.crafts, last.stockCrafts + best.k
    else
      segs[#segs + 1] = { from = s, to = best.to, option = best.option, crafts = best.crafts, stockCrafts = best.k, useStock = true }
    end
    L, s = best.ledger, best.to
  end
  return segs, s
end

-- A stretch's materials, by name: { { id, name, need, bags, bank, mail, have (what counts) } }
function PR:StockMats(sg)
  local out = {}
  for id, n in pairs(sg.option and sg.option.reagents or {}) do
    local have, bags, bank, mail = self:Stock(id)
    out[#out + 1] = { id = id, name = PD.ItemName(id), need = n * (sg.count or 1), bags = bags, bank = bank, mail = mail, have = have }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end
-- "6 Linen Cloth (12 in bags)" or, with Include bank on, "6 Linen Cloth (4 in bags, 8 in bank)" for each material
function PR:StockMatsText(sg)
  local parts = {}
  for _, m in ipairs(self:StockMats(sg)) do
    local where = m.bags .. " in bags"
    if self:IncludeBank() then
      if m.bank > 0 then where = where .. ", " .. m.bank .. " in bank" end
      if m.mail > 0 then where = where .. ", " .. m.mail .. " in mail" end
    end
    parts[#parts + 1] = ("%s (%s)"):format(C.ItemListText({ { id = m.id, n = m.need, name = m.name } }), where)
  end
  return table.concat(parts, ", ")
end

-------------------------------------------------------------------------------
-- Plan
-------------------------------------------------------------------------------
-- opts: from, to, level, maxKnown (current rank cap), strategy ("cheapest"|"fastest"),
--       spec, mining (bool), allowDrops, useStock (start with the Use what you have stretches)
function PR:Context(profName, opts)
  opts = opts or {}
  local ctx = { level = opts.level or 60, strategy = opts.strategy or (Panoply.db and Panoply.db.profStrategy) or "cheapest",
    spec = opts.spec, allowDrops = opts.allowDrops,
    -- (0.9.9.9) each item is priced once per plan (Engine/ProfMarket.lua PM.Buy's memo): the route search asks for the same
    -- materials many times over (every recipe, three levels of made materials, then the shopping list)
    priceMemo = {} }
  if ctx.spec == nil and Panoply.cdb and Panoply.cdb.profSpec then ctx.spec = Panoply.cdb.profSpec[profName] end
  if opts.mining ~= nil then ctx.mining = opts.mining
  else
    local r = self:CurrentSkill("Mining")
    ctx.mining = (r and r > 0) or self:Chosen("Mining")
  end
  return ctx
end

function PR:Chosen(name)
  local ch = Panoply.cdb and Panoply.cdb.professions
  if not ch then return false end
  for _, k in ipairs({ "primary", "secondary" }) do for _, n in ipairs(ch[k] or {}) do if n == name then return true end end end
  return false
end

-- The frame every plan starts from: the range, the ranks to train on the way (with the level each needs: a plan stops where
-- your level does), and your side's trainers. `published`: no note about our own recipe colours (a published plan does not
-- rest on them). Returns plan, from, to (after the level gate), bounds (the rank caps).
function PR:PlanFrame(profName, prof, opts, ctx, published)
  local from = math.max(opts.from or 1, 1)
  local to = math.min(opts.to or 300, 300)
  local level = ctx.level
  local plan = { prof = profName, kind = prof.kind, from = from, to = to, segments = {}, training = {}, warnings = {},
                 shopping = {}, intermediates = {}, recipes = {}, tools = {}, totalCost = 0, totalSeconds = 0,
                 verified = prof.verified, strategy = ctx.strategy, spec = ctx.spec, ctx = ctx }
  if not prof.verified and not published then
    -- On WoW Forever the colours of the recipes the Forever client table lists come from that table
    -- (where the overlay also moved learn skills by our own rule, the note says they are an estimate)
    if prof.forever and prof.forever.checked > 0 and (prof.forever.learnDerived or 0) > 0 then
      plan.warnings[#plan.warnings + 1] = "Recipe colours are from the WoW Forever game files; learn skills are our estimate; the rest is Classic 1.12 (unverified)."
    elseif prof.forever and prof.forever.checked > 0 then
      plan.warnings[#plan.warnings + 1] = "Recipe colours are from the WoW Forever game files; trainers, fees and materials are Classic 1.12 values (unverified)."
    else
      plan.warnings[#plan.warnings + 1] = "Recipe colours are Classic 1.12 values (unverified for WoW Forever); they self-correct when you open the profession window."
    end
  end

  -- Rank boundaries and level gates.
  local ranks = self:Ranks(prof)
  local bounds = {}
  for _, rk in ipairs(ranks) do bounds[#bounds + 1] = rk.max end
  local cap = to
  for i, rk in ipairs(ranks) do
    local prevMax = i > 1 and ranks[i - 1].max or 0
    if to > prevMax and from < rk.max and (opts.maxKnown or 0) < rk.max then
      if level < (rk.minLevel or 0) then
        cap = math.max(from, math.min(cap, prevMax))
        plan.warnings[#plan.warnings + 1] = ("%s (up to %d) needs character level %d; plan stops at %d for now."):format(rk.name, rk.max, rk.minLevel, cap)
        plan.levelGate = { rank = rk.name, minLevel = rk.minLevel, at = cap }
        break
      end
      plan.training[#plan.training + 1] = { at = math.max(prevMax, from), rank = rk.name, max = rk.max, minLevel = rk.minLevel,
        minSkill = rk.minSkill, fee = rk.fee or 0, source = rk.source, npcs = rk.npcs, book = rk.book, bookName = rk.bookName, quest = rk.quest, questTitle = rk.questTitle, hint = rk.hint, spell = rk.spell, rankIndex = i }
    end
  end
  to = cap
  plan.to = to
  plan.trainers = self:Trainers(profName, plan.training, from)
  return plan, from, to, bounds
end

-- The plan Panoply works out itself (cheapest or fastest by our own recipe colours and prices). It is no longer the plan a
-- player is shown: that is the published plan (PR:PublishedPlan below, which PR:PlanForPlayer answers with). It stays for
-- Panoply Hub's planner, which is tested against it (tools/export_hub_professions.lua).
function PR:Plan(profName, opts)
  opts = opts or {}
  local prof = PD[profName]
  if not prof or not prof.ranks then return nil, "No data for " .. tostring(profName) .. " yet (coming in a later version)." end
  local ctx = self:Context(profName, opts)
  local level = ctx.level
  local plan, from, to, bounds = self:PlanFrame(profName, prof, opts, ctx)
  if to <= from then self:Finish(plan, prof) return plan end

  -- Options and unit cost.
  local options, unit = {}, {}
  -- Recipes left out only because their pattern is a drop. They are used for a stretch nothing else covers
  -- (WoW Forever's colours leave Tailoring with no trainer or vendor recipe above 280), never to make a plan cheaper.
  local found = {}
  if prof.kind == "gathering" then
    for _, n in ipairs(prof.nodes or {}) do
      if self:NodeUsable(n, level) then options[#options + 1] = n; unit[#options] = PR.Score(0, PR.SECONDS_PER_NODE, ctx) end
    end
  elseif prof.kind == "fishing" then
    -- one virtual option per skill: handled below
  else
    local dropCtx
    for _, r in ipairs(prof.recipes or {}) do
      local ok, why = self:Usable(profName, prof, r, ctx)
      if ok then
        local m, _, s = self:CraftCost(prof, r, ctx)
        options[#options + 1] = r
        unit[#options] = PR.Score(m, s, ctx) + 1
      elseif why == "drop" then
        dropCtx = dropCtx or setmetatable({ allowDrops = true }, { __index = ctx })
        if self:Usable(profName, prof, r, dropCtx) then found[#found + 1] = r end
      end
    end
  end

  local function nextBound(s)
    for _, b in ipairs(bounds) do if s < b then return b end end
    return 300
  end

  if prof.kind == "fishing" then
    self:PlanFishing(plan, prof, from, to, level, nextBound)
    self:Finish(plan, prof)
    return plan
  end

  local INF = math.huge
  local thr = {}
  for i, r in ipairs(options) do thr[i] = { self:Thresholds(profName, r) } end
  local foundAdded = false
  local nBase = #options   -- the recipes a plan may use; the ones you have to find come after them, for a stretch nothing else covers
  -- The cheapest (or fastest) way from `start` to `to`: its segments (the same recipe in a row is one segment), the skill it
  -- reaches, and the skill from which it had to use recipes you have to find (nil when it did not).
  local function route(start)
    local dp, prev = {}, {}
    for s = start, to do dp[s] = INF end
    dp[start] = 0
    local function fill(first, nopt)
      for s = first, to - 1 do
        if dp[s] < INF then
          local limit = math.min(to, nextBound(s), s + PR.MAX_SEGMENT)
          for i = 1, nopt do
            local r = options[i]
            local t = thr[i]
            local l, y, g, gr = t[1], t[2], t[3], t[4]
            if s >= l and s < gr then
              local fee = (prof.kind == "crafting" and not self:KnowsRecipe(profName, r)) and self:RecipeFee(r) or 0
              if ctx.strategy == "fastest" then fee = fee * 0.02 end
              local acc, crafts = fee, 0
              for e = s + 1, limit do
                local p = PR.Chance(e - 1, l, y, g, gr)
                if p <= 0 then break end
                crafts = crafts + 1 / p
                acc = acc + unit[i] / p
                local v = dp[s] + acc
                if v < dp[e] then dp[e] = v; prev[e] = { s = s, i = i, crafts = crafts } end
              end
            end
          end
        end
      end
    end
    local function highest()
      local e = to
      while e > start and dp[e] == INF do e = e - 1 end
      return e
    end

    fill(start, nBase)
    local reached = highest()
    local foundFrom
    if reached < to and #found > 0 then
      local stuck = reached
      if not foundAdded then
        foundAdded = true
        for _, r in ipairs(found) do
          local m, _, s = self:CraftCost(prof, r, ctx)
          options[#options + 1] = r
          unit[#options] = PR.Score(m, s, ctx) + 1
          thr[#options] = { self:Thresholds(profName, r) }
        end
      end
      fill(stuck, #options)
      reached = highest()
      if reached > stuck then foundFrom = stuck end
    end
    local segs = {}
    local e = reached
    while e > start and prev[e] do
      local p = prev[e]
      table.insert(segs, 1, { from = p.s, to = e, option = options[p.i], crafts = p.crafts })
      e = p.s
    end
    local merged = {}
    for _, sg in ipairs(segs) do
      local last = merged[#merged]
      if last and last.option == sg.option then last.to = sg.to; last.crafts = last.crafts + sg.crafts
      else merged[#merged + 1] = sg end
    end
    return merged, reached, foundFrom
  end

  local segs, reached, foundFrom = route(from)
  -- Use what you have first (a "from your skill" crafting plan): stretches of other recipes your spare stock pays for, then the
  -- plan from the skill they reach. What the plan's own next recipe needs is not spare (PR:StockFirst).
  if opts.useStock and prof.kind == "crafting" then
    local pre, upTo = self:StockFirst(profName, prof, from, to, nextBound, segs[1])
    if #pre > 0 then
      for _, sg in ipairs(pre) do plan.segments[#plan.segments + 1] = sg end
      plan.useFirst, plan.useTo = pre, upTo
      segs, reached, foundFrom = route(upTo)
    end
  end
  if foundFrom then
    plan.foundFrom = foundFrom
    plan.warnings[#plan.warnings + 1] = ("No trainer or vendor recipe covers %d-%d; those steps use recipes you have to find."):format(foundFrom, reached)
  end
  if reached < to then plan.warnings[#plan.warnings + 1] = ("No known recipe covers %d-%d with your options."):format(reached, to) end
  plan.to = reached
  -- (a Use what you have stretch stays its own, also when the plan goes on with the same recipe)
  for _, sg in ipairs(segs) do plan.segments[#plan.segments + 1] = sg end
  for _, sg in ipairs(plan.segments) do
    sg.count = math.ceil(sg.crafts - 0.05)
    if sg.useStock then sg.count = math.max(1, math.min(sg.count, sg.stockCrafts or sg.count)) end   -- never more than the stock pays for
    sg.name = sg.option.name
    if prof.kind == "gathering" then
      sg.zones = self:NodeZones(sg.option, level)
      sg.yields = sg.option.ore
      sg.verb = "mine"
      sg.gather = PR.GATHER_TEXT[profName]
    else
      sg.verb = sg.option.target and "enchant" or "craft"
      sg.makes = sg.option.makes
      sg.focus = sg.option.focus
      sg.tools = sg.option.tools
    end
  end
  self:Finish(plan, prof)
  return plan
end

function PR:PlanFishing(plan, prof, from, to, level, nextBound)
  local s = from
  while s < to do
    local zs = self:FishZones(s, level)
    local z = zs[1]
    local e = math.min(to, nextBound(s))
    -- next zone change: when a better zone opens up
    for _, zz in ipairs(PD.Fishing.zones or {}) do
      local open = (zz.skill or 0) + PR.FISH_MARGIN
      if open > s and open < e and (zz.minLevel or 1) <= level + 2 then e = open end
    end
    local catches = 0
    for k = s, e - 1 do catches = catches + PR.CatchesPerPoint(k) end
    plan.segments[#plan.segments + 1] = { from = s, to = e, name = z and z.name or "any water", zone = z, zones = { z }, count = math.ceil(catches),
      crafts = catches, verb = "fish", option = { name = "Fishing" } }
    s = e
  end
  local merged = {}
  for _, sg in ipairs(plan.segments) do
    local last = merged[#merged]
    if last and last.zone == sg.zone then last.to = sg.to; last.count = last.count + sg.count else merged[#merged + 1] = sg end
  end
  plan.segments = merged
end

-- Totals: shopping list, intermediates, recipes to learn, tools, cost and time.
function PR:Finish(plan, prof)
  local ctx = plan.ctx
  local profName = plan.prof
  local seconds, money = 0, 0
  plan.unpriced, plan.priceAge, plan.usesAuction = {}, nil, nil
  for _, t in ipairs(plan.training) do money = money + (t.fee or 0) end
  if prof.kind == "crafting" then
    local need, made, stockMade = {}, {}, {}
    for _, sg in ipairs(plan.segments) do
      sg.mats = {}
      for id, n in pairs(sg.option.reagents or {}) do sg.mats[id] = n * sg.count; need[id] = (need[id] or 0) + n * sg.count end
      if sg.makes then made[sg.makes] = (made[sg.makes] or 0) + sg.count * (sg.option.count or 1) end
      if sg.makes and sg.useStock then stockMade[sg.makes] = (stockMade[sg.makes] or 0) + sg.count * (sg.option.count or 1) end
      seconds = seconds + sg.count * PR.SECONDS_PER_CRAFT
    end
    -- Expand intermediates (same profession crafts, and smelting when you mine).
    plan.smelt = {}
    for _ = 1, 4 do
      local changed = false
      local ids = U.Keys(need)
      table.sort(ids)
      for _, id in ipairs(ids) do
        local n = need[id]
        local c = self:ReagentCost(prof, id, ctx)
        if c.how == "craft" or c.how == "smelt" then
          local m = c.recipe
          -- (what you already hold of it is not made again: the stock, as the shopping list below counts it)
          local extra = n - (made[id] or 0) - self:Stock(id)
          plan.intermediates[id] = { need = n, recipe = m, how = c.how }
          need[id] = nil
          if extra > 0 then
            local crafts = math.ceil(extra / (m.count or 1))
            made[id] = (made[id] or 0) + crafts * (m.count or 1)
            for ri, rn in pairs(m.reagents or {}) do need[ri] = (need[ri] or 0) + rn * crafts end
            seconds = seconds + crafts * PR.SECONDS_PER_CRAFT
          end
          changed = true
        end
      end
      if not changed then break end
    end
    for id, n in pairs(need) do
      -- your stock comes off: the bags; with Include bank on, the bank and the mail too (PR:Stock). What a Use what you have
      -- stretch makes and the plan then does not make itself (it would buy it) comes off as well.
      local have, bags, bank, mail = self:Stock(id)
      local c = self:ReagentCost(prof, id, ctx)
      -- (0.9.9.9) the price and its age from Engine/ProfMarket.lua; no price is nil ("no price"), never 0, and stays out of the total
      local b = Panoply.ProfMarket.Buy(id, ctx.priceMemo)
      local price, src = b.each, b.source
      -- (a published plan's own steps make things its later steps use, whatever our prices say of making them: that comes off too)
      local own = (stockMade[id] or 0) + (plan.published and (made[id] or 0) or 0)
      local buy = math.max(0, n - have - own)
      local it = PD.Item(id) or {}
      plan.shopping[id] = { id = id, name = PD.ItemName(id), need = n, have = have, bags = bags, bank = bank, mail = mail, made = own > 0 and own or nil, buy = buy, price = price, priceSource = src,
        priceAge = b.age, priceOld = b.old or nil, priceAgeState = b.ageState, staleAuction = b.staleAuction, staleAge = b.staleAge, staleFuture = b.future,
        how = c.how, vendors = it.vendors, limited = it.limited, farm = it.farm, disenchant = PD.IsDisenchantMat(id) or nil }
      if c.how ~= "mine" and buy > 0 then
        if price then
          money = money + buy * price
          if src == "auction" then plan.priceAge = math.max(plan.priceAge or 0, b.age or math.huge) plan.usesAuction = true end
        else
          plan.unpriced[#plan.unpriced + 1] = { id = id, name = plan.shopping[id].name, buy = buy, stale = b.staleAuction ~= nil or nil }
        end
      end
      seconds = seconds + buy * c.sec
    end
    -- Recipes to learn
    local seen = {}
    for _, sg in ipairs(plan.segments) do
      local r = sg.option
      if not seen[r] and not self:KnowsRecipe(profName, r) and r.source ~= "auto" then
        seen[r] = true
        -- The source and fee for your side (a recipe a vendor of your side sells is bought there, at its price)
        -- (a vendor recipe only the other side sells, used only where nothing else covers, keeps "vendor": the guide and the window
        -- then say to ask a city guard)
        local src, fee = self:RecipeSource(r)
        if src == "drop" and r.source == "vendor" then src = r.source end
        plan.recipes[#plan.recipes + 1] = { name = r.name, at = sg.from, source = src, fee = fee or 0, npcs = r.npcs,
          recipeItem = r.recipeItem, recipeName = r.recipeName, limited = r.limited, droppedBy = r.droppedBy, recipe = r }
        money = money + (fee or 0)
      end
    end
    -- Tools (hammer, rods)
    local tseen = {}
    for _, sg in ipairs(plan.segments) do
      for _, tid in ipairs(sg.option.tools or {}) do
        if not tseen[tid] then
          tseen[tid] = true
          local maker = makersIndex(prof)[tid]
          plan.tools[#plan.tools + 1] = { id = tid, name = PD.ItemName(tid), at = sg.from, maker = maker, have = self:Have(tid) > 0 }
        end
      end
    end
  elseif prof.kind == "gathering" then
    plan.totalNodes = 0
    for _, sg in ipairs(plan.segments) do plan.totalNodes = plan.totalNodes + (sg.count or 0) end
    seconds = plan.totalNodes * PR.SECONDS_PER_NODE
    plan.tips = {}
    -- (a published plan's tips are its own smelting steps: PR:PublishedPlan)
    for _, sm in ipairs(not plan.published and prof.smelting or {}) do
      if math.max(sm.learn or 1, 1) < plan.to and sm.grey > plan.from then
        plan.tips[#plan.tips + 1] = ("%s gives points from %d to %d (orange until %d)."):format(sm.name, math.max(sm.learn or 1, 1), sm.grey, sm.yellow)
      end
    end
    for _, tid in ipairs(prof.tools or {}) do plan.tools[#plan.tools + 1] = { id = tid, name = PD.ItemName(tid), at = plan.from, have = self:Have(tid) > 0 } end
  else
    local n = 0
    for _, sg in ipairs(plan.segments) do n = n + (sg.count or 0) end
    plan.totalCatches = n
    seconds = n * PR.SECONDS_PER_CATCH
    for _, tid in ipairs(prof.tools or {}) do plan.tools[#plan.tools + 1] = { id = tid, name = PD.ItemName(tid), at = plan.from, have = self:Have(tid) > 0 } end
  end
  for _, t in ipairs(plan.tools) do
    if not t.have and not t.maker then
      local b = Panoply.ProfMarket.Buy(t.id, ctx and ctx.priceMemo)
      if b.each then money = money + b.each
      else plan.unpriced[#plan.unpriced + 1] = { id = t.id, name = t.name, buy = 1, tool = true } end
    end
  end
  table.sort(plan.unpriced, function(a, b) return (a.name or "") < (b.name or "") end)
  plan.totalCost, plan.totalSeconds = money, seconds
  -- the total counts only what has a price: costPartial says some of it is missing (plan.unpriced names them)
  plan.costPartial = #plan.unpriced > 0 or nil
  -- A published plan says how many to make, not how long it takes: no time is claimed for it.
  if plan.published then plan.totalSeconds = nil end
end

-------------------------------------------------------------------------------
-- The published plan: the plan the Professions page, the guide and the tracker show
-------------------------------------------------------------------------------
-- The levelling plan is no longer worked out by Panoply: it is the published WoW Forever plan of the site
-- named in the data (PanoplySuite_QuestData/Professions/Published.lua, built by tools/build_published_plans.py and credited in
-- NOTICE.md). The guide is shown as it is: no step or alternative of it is withheld, left out or swapped because our own
-- game data disagrees. The plan keeps the shape everything already reads (segments, shopping, training, cost). A profession
-- with no published plan, or a stretch the saved page has for the other side only, shows "No plan yet", never the old
-- worked-out plan.
PR.NO_PLAN = "No plan yet for %s."
PR.NO_PLAN_SIDE = "No plan yet for %s on the %s side."
PR.OR_WORD = "or"
-- "needs a Loom, Cenarion Circle Friendly": what the guide says a line requires (nil when it says nothing)
function PR.NeedsText(sg)
  if not (sg and sg.needs and sg.needs[1]) then return nil end
  return "needs " .. table.concat(sg.needs, ", ")
end

function PR:PublishedData()
  local ext = rawget(_G, "PanoplySuiteQuestData")
  local P = type(ext) == "table" and ext.ProfPublished
  return (type(P) == "table" and type(P.plans) == "table") and P or nil
end
-- "wow-professions.com": the site the plans are from (shown with the plan, as the Farm page shows a route's site)
function PR:PublishedSource()
  local P = self:PublishedData()
  return P and P.source or nil
end
-- the name of an item only the published plans know (new in WoW Forever: our item table does not have it)
function PR.PublishedItemName(id)
  local P = PR:PublishedData()
  for _, pl in pairs(P and P.plans or {}) do
    if pl.items and pl.items[id] then return pl.items[id] end
  end
  return nil
end

local function recipeById(prof)
  if prof._byId then return prof._byId end
  local t = {}
  for _, r in ipairs(prof.recipes or {}) do if r.id then t[r.id] = r end end
  for _, r in ipairs(prof.smelting or {}) do if r.id and not t[r.id] then t[r.id] = r end end
  prof._byId = t
  return t
end

-- The recipe a published line makes: our own recipe table; or, where the page's materials or yield differ from ours, a recipe
-- that answers with the page's numbers and with our table for everything else; or, for a recipe our tables do not have (new in
-- WoW Forever), one made of what the page gives. nil: the data names a recipe that is neither.
local function optionFor(prof, m, a, b)
  if m._option ~= nil then return m._option or nil end
  local base = recipeById(prof)[m.id]
  local o
  if not base and not m.new then o = false
  elseif base and not (m.mats or m.count) then o = base
  else
    o = { id = m.id, published = true }
    if m.mats then o.reagents = m.mats end
    if m.count then o.count = m.count end
    if base then setmetatable(o, { __index = base })
    else
      o.name, o.makes, o.source = m.name, m.makes, "published"
      o.reagents, o.count = m.mats or {}, m.count or 1
      -- (no colours of ours: it gives points over the stretch it is published for)
      o.learn, o.yellow, o.green, o.grey = a, b, b, 301
    end
  end
  m._option = o
  return o or nil
end
PR.PublishedOption = optionFor

-- The lines of one way through a published step (its main lines, or an alternative's) that still lie ahead of the skill `at`,
-- each with the page's own stretch and count: nothing of ours is put in place of the guide's numbers (a step you are part-way
-- through is shown whole, as the page has it). A way's lines either follow one another (each has its own stretch) or are all
-- made over the same stretch, in the page's order (`with`). nil: the data names a recipe that is neither ours nor new.
local function routeSegments(prof, route, at)
  local out = {}
  for _, m in ipairs(route.make) do
    local a, b = m.from or route.from, m.to or route.to
    if b > at then
      local o = optionFor(prof, m, a, b)
      if not o then return nil end
      -- what the page says the line needs: its whole table's need (a Loom), then its own (a reputation standing)
      local needs = {}
      if route.needs then needs[#needs + 1] = route.needs end
      if m.needs then needs[#needs + 1] = m.needs end
      out[#out + 1] = { from = a, to = b, option = o, crafts = m.n, count = m.n, name = o.name, published = true,
        verb = o.target and "enchant" or "craft", makes = o.makes, focus = o.focus, tools = o.tools,
        needs = #needs > 0 and needs or nil, matOr = m.matOr, about = m.about,
        with = (#out > 0 and out[#out].from == a and out[#out].to == b) or nil }
    end
  end
  return out
end

-- One published crafting step, for a character at skill `at`: its lines go on the plan; returns the skill the step ends at
-- (nil: the data does not fit). The guide is shown as it is: the page's main line is always the step, and every alternative
-- the page gives stays under it as its "or" (sg.alts), whatever recipes you know.
function PR:PublishedCraftStep(plan, profName, prof, st, at)
  local segs = routeSegments(prof, { from = st.from, to = st.to, make = st.make }, at)
  if not segs or #segs == 0 then return nil end
  local alts = {}
  for _, alt in ipairs(st.alts or {}) do
    local w = { from = alt.from or st.from, to = alt.to or st.to, make = alt.make, needs = alt.needs }
    if w.to > at then
      local lines = routeSegments(prof, w, at)
      if not lines then return nil end
      if #lines > 0 then alts[#alts + 1] = { from = w.from, to = w.to, lines = lines } end
    end
  end
  if #alts > 0 then segs[1].alts = alts end
  for _, sg in ipairs(segs) do plan.segments[#plan.segments + 1] = sg end
  return st.to
end

local zoneMapByName
local function zoneMap(name)
  if not zoneMapByName then
    zoneMapByName = {}
    local Z = Panoply.ZoneLevels
    for map, row in pairs(Z and Z.ROWS or {}) do if type(row) == "table" and row[1] then zoneMapByName[row[1]] = map end end
  end
  return zoneMapByName[name]
end
-- a published zone as the plan's zone record: our own record of it for one of the nodes (its spots for the arrow), else the
-- zone by name (and its map when the game has one we know)
local function zoneRecord(name, nodes, level)
  for _, n in ipairs(nodes) do
    for _, z in ipairs(n.zones or {}) do
      if z.name == name then
        return { map = z.map, name = z.name, count = z.count, minLevel = z.minLevel, maxLevel = z.maxLevel, route = z.route,
          dangerous = (z.minLevel and level and z.minLevel > level + 3) or false }
      end
    end
  end
  return { name = name, map = zoneMap(name), dangerous = false }
end

-- One published gathering or fishing step, for a character at skill `at`: the page's own stretch, whole; returns the skill
-- it ends at (nil: the data does not fit).
function PR:PublishedGatherStep(plan, profName, prof, st, at, level)
  local lo, hi = st.from, st.to
  if prof.kind == "fishing" then
    local zs = {}
    for _, name in ipairs(st.zones or {}) do
      local rec
      for _, z in ipairs(prof.zones or {}) do if z.name == name then rec = z end end
      zs[#zs + 1] = rec or { name = name, map = zoneMap(name) }
    end
    if #zs == 0 then return nil end
    plan.segments[#plan.segments + 1] = { from = lo, to = hi, name = zs[1].name, zone = zs[1], zones = zs, verb = "fish",
      option = { name = "Fishing" }, published = true }
    return hi
  end
  -- What to gather: the things the page names for the stretch. The node the arrow walks: of those, the one that needs the
  -- highest skill you already have (never a rare node: those are a bonus, not a plan).
  local nodes, node, names = {}, nil, {}
  for _, y in ipairs(st.yields or {}) do
    names[#names + 1] = PD.ItemName(y)
    for _, n in ipairs(prof.nodes or {}) do
      local hit = false
      for _, id in ipairs(n.oreIds or {}) do if id == y then hit = true end end
      if hit and not PR.RARE_NODES[n.name] and not n.name:find("^Ooze Covered") then
        nodes[#nodes + 1] = n
        local l = math.max(n.learn or 1, 1)
        local best = node and math.max(node.learn or 1, 1)
        if not node or (l <= at and (best > at or l > best)) or (l > at and best > at and l < best) then node = n end
      end
    end
  end
  if st.mobs and #st.mobs > 0 then
    node = { name = table.concat(st.mobs, ", "), zones = {} }
    names = st.mobs
  end
  if not node then return nil end
  local zs = {}
  for _, name in ipairs(st.zones or {}) do zs[#zs + 1] = zoneRecord(name, nodes, level) end
  if #zs == 0 then return nil end
  plan.segments[#plan.segments + 1] = { from = lo, to = hi, option = node, name = table.concat(names, ", "), zones = zs,
    yields = node.ore, verb = "mine", gather = PR.GATHER_TEXT[profName], published = true }
  return hi
end

-- opts: from, to, level, maxKnown (as PR:Plan). Returns the plan, or nil and why in plain words ("No plan yet for ...").
function PR:PublishedPlan(profName, opts)
  opts = opts or {}
  local prof = PD[profName]
  if not prof or not prof.ranks then return nil, "No data for " .. tostring(profName) .. " yet (coming in a later version)." end
  local P = self:PublishedData()
  local pub = P and P.plans[profName]
  if not pub or type(pub.steps) ~= "table" or pub.kind ~= prof.kind then return nil, PR.NO_PLAN:format(profName) end
  local ctx = self:Context(profName, opts)
  ctx.strategy = "cheapest"   -- how the plan's cost is priced (as before); the plan itself is the published one
  local plan, from, to = self:PlanFrame(profName, prof, opts, ctx, true)
  plan.published, plan.source, plan.sourceUrl = true, P.source, P.url
  if to <= from then self:Finish(plan, prof) return plan end
  local side = PD.PlayerSide and PD.PlayerSide()
  -- The guide's steps that still lie ahead of your skill, each as the page has it. (No "Use what you have" stretches of other
  -- recipes in front of them: those were Panoply's own. Your stock still comes off the shopping list.)
  local at = from
  -- A stretch the page has a Horde and an Alliance tab for comes as one step per side (`side`), in that order, and each side
  -- takes its own and passes the other side's by. A stretch saved for the other side only leaves a gap at your skill: that is
  -- "No plan yet for <profession> on the <your> side." (A character whose side is not known takes the first one listed.)
  local otherOnly = false
  local function gap() return nil, otherOnly and PR.NO_PLAN_SIDE:format(profName, side == "A" and "Alliance" or "Horde") or PR.NO_PLAN:format(profName) end
  for _, st in ipairs(pub.steps) do
    if at >= to then break end
    if st.to > at then
      if st.side and side and st.side ~= side then
        if st.from <= at then otherOnly = true end
      else
        if st.from > at then return gap() end   -- a gap in the data, or a stretch only the other side has
        if prof.kind == "crafting" then at = self:PublishedCraftStep(plan, profName, prof, st, at)
        else at = self:PublishedGatherStep(plan, profName, prof, st, at, ctx.level) end
        if not at then return nil, PR.NO_PLAN:format(profName) end
        otherOnly = false
      end
    end
  end
  if at < to then return gap() end
  plan.to = to
  self:Finish(plan, prof)
  -- the guide's smelting steps (Mining: skill from bought ore): beside the plan, as its "or" (plan.smelt for the page, plan.tips for chat)
  if pub.smelt and plan.tips then
    plan.smelt = {}
    for _, sm in ipairs(pub.smelt) do
      local r = recipeById(prof)[sm.id]
      if r and sm.to > from and sm.from < to then
        local what = r.makes and PD.ItemName(r.makes) or r.name
        plan.smelt[#plan.smelt + 1] = { from = sm.from, to = sm.to, n = sm.n, name = what, makes = r.makes, recipe = r }
        plan.tips[#plan.tips + 1] = ("Or smelt: %d x %s (skill %d-%d)."):format(sm.n, what, sm.from, sm.to)
      end
    end
  end
  return plan
end

-- Zones for a gathering node, from the generated spawn tables (Panoply Suite Quest Data counts when present).
function PR:NodeZones(node, level)
  local out = {}
  local live = Panoply.QuestData and Panoply.QuestData.Available and Panoply.QuestData:Available() and Panoply.QuestData:NodeSpawnsByMap(node.name) or {}
  for _, z in ipairs(node.zones or {}) do
    out[#out + 1] = { map = z.map, name = z.name, count = live[z.map] or z.count, minLevel = z.minLevel, maxLevel = z.maxLevel, route = z.route }
  end
  for _, z in ipairs(out) do z.dangerous = z.minLevel and level and z.minLevel > level + 3 or false end
  local pos = Panoply.State and Panoply.State.pos
  table.sort(out, function(a, b)
    if a.dangerous ~= b.dangerous then return not a.dangerous end
    if pos and (a.map == pos.map) ~= (b.map == pos.map) then return a.map == pos.map end
    return (a.count or 0) > (b.count or 0)
  end)
  while #out > 4 do table.remove(out) end
  return out
end

-- Trainers near the player, for /panoply prof.
-- The own-side lookup (Engine/ProfGuide.lua G:FriendlyNearest). For each rank the plan
-- trains from a trainer (else the rank you hold), the nearest trainer of your side who teaches THAT rank: this zone, then your
-- capitals, then anywhere; Apprentice also counts the trainers only WoW Forever has. Never the other side's, never one whose side
-- is unknown; a neutral one is fine. A trainer teaching several of those ranks is listed once. None of your side known: an entry
-- { rank, guard = true } (the chat says to ask a city guard), or the data's own hint (Annora in Uldaman).
-- { npc, name, title, spot, t, where, ranks = { "Apprentice", ... } } or { rank, fee, guard = true } or { rank, hint }
function PR:Trainers(profName, training, from)
  local prof = PD[profName]
  local G = Panoply.ProfGuide
  if not (prof and G and G.FriendlyNearest) then return {} end
  local pos = Panoply.State and Panoply.State.pos
  local ranks = self:Ranks(prof)
  local function trainerRank(rk) return rk and (rk.source == nil or rk.source == "trainer") end
  local want, seenRank = {}, {}
  for _, t in ipairs(training or {}) do
    local i = t.rankIndex
    if not (i and ranks[i] and ranks[i].name == t.rank) then
      i = nil
      for j, rk in ipairs(ranks) do if rk.name == t.rank then i = j end end
    end
    if i and not seenRank[i] and trainerRank(ranks[i]) then seenRank[i] = true; want[#want + 1] = i end
  end
  if #want == 0 then
    -- nothing to train: the trainers of the rank you hold (they teach its recipes)
    local hold
    for i, rk in ipairs(ranks) do if not hold and (from or 1) < rk.max then hold = i end end
    hold = hold or #ranks
    if ranks[hold] and trainerRank(ranks[hold]) then want[1] = hold end
  end
  local out, byNpc = {}, {}
  for _, i in ipairs(want) do
    local rk = ranks[i]
    local extra = (i == 1 and G.ForeverTrainers) and G:ForeverTrainers(profName) or nil
    local s, where
    if G.NearestFor then s, where = G:NearestFor("rank", profName, i, rk.allNpcs or rk.npcs, pos, extra)
    else s, where = G:FriendlyNearest(rk.allNpcs or rk.npcs, pos, extra) end
    if s then
      local key = s.npc or ((s.name or "?") .. ":" .. tostring(s.map))
      local e = byNpc[key]
      if e then e.ranks[#e.ranks + 1] = rk.name
      else
        e = { npc = s.npc, name = s.name, title = s.title, spot = s, t = s.t, where = where, ranks = { rk.name } }
        byNpc[key] = e
        out[#out + 1] = e
      end
    elseif rk.hint then
      out[#out + 1] = { rank = rk.name, hint = rk.hint }
    else
      out[#out + 1] = { rank = rk.name, fee = rk.fee or 0, guard = true }
    end
  end
  return out
end

-- Plan for the player's current state ("current" mode) or from scratch.
-- what a plan for this character is asked with: its level, the goal, and (unless "from scratch") its skill and rank cap
local function playerOpts(self, profName, mode, target, opts)
  local lvl = select(1, C.XP())
  opts = opts or {}
  opts.level = opts.level or lvl
  opts.to = target or opts.to or 300
  if mode ~= "scratch" then
    local rank, max = self:CurrentSkill(profName)
    if rank then
      opts.from = math.max(rank, 1); opts.maxKnown = max
      -- a plan from your skill starts with what you have (not "from scratch": that one stays the whole plan from 1)
      if opts.useStock == nil then opts.useStock = true end
    end
  end
  return opts
end

-- The same question put to the planner that works a plan out (PR:Plan). No player is shown its answer any more; Panoply Hub's
-- planner is a port of it and is tested against these answers (tools/export_hub_professions.lua).
function PR:WorkedOutPlanForPlayer(profName, mode, target, opts)
  return self:Plan(profName, playerOpts(self, profName, mode, target, opts))
end

function PR:PlanForPlayer(profName, mode, target, opts)
  opts = playerOpts(self, profName, mode, target, opts)
  -- The plan a player is shown is the published one.
  local plan, why = self:PublishedPlan(profName, opts)
  if plan then return plan end
  -- No published plan (none yet, or not for your side): never the old worked-out plan. The ranks to train and their
  -- trainers are still yours to see, and the plan says in plain words that it has no steps (plan.noPlan).
  local prof = PD[profName]
  if not (prof and prof.ranks) then return nil, why end
  local ctx = self:Context(profName, opts)
  ctx.strategy = "cheapest"
  local empty = self:PlanFrame(profName, prof, opts, ctx, true)
  empty.published, empty.noPlan = true, why or PR.NO_PLAN:format(profName)
  empty.to = empty.from
  self:Finish(empty, prof)
  return empty
end

-------------------------------------------------------------------------------
-- Text
-------------------------------------------------------------------------------
local function money(c) return U.FormatMoney(c or 0) end
PR.Money = money

function PR:SegmentText(plan, sg)
  if sg.verb == "mine" then
    local zs = {}
    for _, z in ipairs(sg.zones or {}) do zs[#zs + 1] = z.name .. (z.dangerous and " (high level!)" or "") end
    -- (a published plan gives the zones and what to gather there, not how many)
    if not sg.count then return ("%s %s (skill %d-%d) in %s"):format(sg.gather and sg.gather.verb or "Mine", sg.name, sg.from, sg.to, table.concat(zs, ", ")) end
    return ("%s about %d x %s (skill %d-%d) in %s"):format(sg.gather and sg.gather.verb or "Mine", sg.count, sg.name, sg.from, sg.to, table.concat(zs, ", "))
  elseif sg.verb == "fish" then
    if not sg.count then
      local zs = {}
      for _, z in ipairs(sg.zones or {}) do zs[#zs + 1] = z.name end
      return ("Fish in %s (skill %d-%d)"):format(table.concat(zs, ", "), sg.from, sg.to)
    end
    return ("Fish about %d times in %s (skill %d-%d)"):format(sg.count, sg.name, sg.from, sg.to)
  end
  local made = sg.makes and PD.ItemName(sg.makes) or sg.name
  if sg.verb == "enchant" then made = sg.name end
  -- (an alternative the guide gives in a sentence can come with no count, or with "around": said as the guide has it)
  if not sg.count then return ("Make %s (skill %d-%d)"):format(made, sg.from, sg.to) end
  return ("Make %s%d x %s (skill %d-%d)"):format(sg.about and "about " or "", sg.count, made, sg.from, sg.to)
end

function PR:TrainingText(t)
  local where = ""
  if t.source == "quest" and t.quest then where = (" - quest %s"):format(Panoply.Planner.Quoted(t.questTitle or "the rank quest"))
  elseif t.source == "book" and t.book then where = (" - buy %s"):format(t.bookName or "the book")
  elseif t.hint then where = " - " .. t.hint.text end
  return ("At %d: learn %s (up to %d)%s, %s%s"):format(t.at, t.rank, t.max, t.minLevel and t.minLevel > 0 and (", needs level " .. t.minLevel) or "", money(t.fee), where)
end

-- The materials (and tools) of a plan that have no price, named: "Heavy Leather", "A, B and C", "A, B, C and 2 more"
local function unpricedList(plan)
  local names = {}
  for i, u in ipairs(plan.unpriced or {}) do if i <= 3 then names[#names + 1] = u.name end end
  local more = #(plan.unpriced or {}) - #names
  if more > 0 then return table.concat(names, ", ") .. (" and %d more"):format(more) end
  if #names <= 1 then return names[1] or "" end
  return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end
-- What has no price yet, for a total that leaves it out: "Heavy Leather has no price yet and is not in the total."
function PR:UnpricedWords(plan)
  local names = {}
  for i, u in ipairs(plan.unpriced or {}) do if i <= 3 then names[#names + 1] = u.name end end
  local more = #(plan.unpriced or {}) - #names
  local list = table.concat(names, ", ") .. (more > 0 and (" and %d more"):format(more) or "")
  local one = #(plan.unpriced or {}) == 1
  return ("%s %s no price yet and %s not in the total."):format(list, one and "has" or "have", one and "is" or "are")
end
-- A plan with no total: something it needs has no price and nothing it counts has one, so its total would be a sum of nothing.
-- A missing price is never 0, so such a plan shows no number at all (PR:NoTotalWords says why).
function PR:NoTotal(plan)
  return (plan and plan.costPartial and (plan.totalCost or 0) <= 0) and true or false
end
-- "Heavy Leather has no price yet, so there is no total." / "None of A, B and C has a price yet, so there is no total."
function PR:NoTotalWords(plan)
  if #(plan.unpriced or {}) == 1 then return ("%s has no price yet, so there is no total."):format(unpricedList(plan)) end
  return ("None of %s has a price yet, so there is no total."):format(unpricedList(plan))
end
-- Does any material the plan buys have a price? (a cheapest route can only be weighed against priced materials)
local function anyMaterialPriced(plan)
  for _, s in pairs(plan.shopping or {}) do
    if s.price and (s.buy or 0) > 0 and s.how ~= "mine" then return true end
  end
  return false
end

-- (0.9.9.9) What a plan's prices are, in words: whether "cheapest" is sure. nil for a fastest plan. Its states:
--   all priced:   "Cheapest with your prices (auction prices 2 h old)." / "Cheapest with trainer and vendor prices."
--   some missing: "Cheapest of what has a price: Heavy Leather has no price yet and is not in the total. This may not be the cheapest
--                 route: ..." (a price over 7 days old counts as missing, Engine/ProfMarket.lua)
--   none priced:  "No material to buy has a price yet (A, B and C), so Panoply cannot say which route is cheapest: ..."
--   old prices:   "Cheapest with your prices (auction prices 26 h old: scan again for today's)." (over 24 h; shown amber)
-- Returns words, sure (every price known), old (an auction price in use is over 24 h old).
function PR:CheapestWords(plan)
  if not plan or plan.strategy == "fastest" or plan.kind ~= "crafting" then return nil end
  local PM = Panoply.ProfMarket
  local age = plan.usesAuction and plan.priceAge ~= math.huge and plan.priceAge or nil
  local old = plan.usesAuction and (age == nil or age > PM.OLD) or false
  if plan.costPartial and not plan.usesAuction and not anyMaterialPriced(plan) then
    return ("No material to buy has a price yet (%s), so Panoply cannot say which route is cheapest: scan at the auction house, or set a price with /panoply price."):format(unpricedList(plan)), false, old
  end
  if plan.costPartial then
    local w = "Cheapest of what has a price: " .. self:UnpricedWords(plan) .. " This may not be the cheapest route: scan at the auction house, or set a price with /panoply price."
    if old then w = w .. (" Auction prices %s: scan again for today's."):format(PM.AgeWords(age)) end
    return w, false, old
  end
  if plan.usesAuction then
    if old then return ("Cheapest with your prices (auction prices %s: scan again for today's)."):format(PM.AgeWords(age)), true, true end
    return ("Cheapest with your prices (auction prices %s)."):format(PM.AgeWords(age)), true, false
  end
  return "Cheapest with trainer and vendor prices.", true, false
end
-- How "Cheapest" is worked out: the hover of the plan menu on the Professions page
PR.CHEAPEST_HOW = {
  "Each step's cost = what its materials cost \195\183 the chance a craft gives a point, plus training and recipes. The route with the least gold wins.",
  "A material's price: your own price (/panoply price), else the cheaper of a trade supplier and the auction house's recent price (the middle of the listings, steadier than the single lowest one). Making it yourself (Medium Leather from Light Leather) is used when that costs less.",
  "A material with no price is never counted as free: the route weighs it at Panoply's own estimate (or steers around it when there is none), and the page names it as missing.",
  "Sources: your scans at the auction house, or Panoply Hub's prices for your realm. The age is always shown.",
}

-- Text lines describing a plan (used by /panoply prof and the self-test).
function PR:Describe(plan)
  local L = {}
  local function add(s) L[#L + 1] = s end
  if plan.noPlan then add(("%s %d"):format(plan.prof, plan.from))
  elseif plan.published then add(("%s %d -> %d (plan from %s)"):format(plan.prof, plan.from, plan.to, plan.source or "a public guide"))
  else add(("%s %d -> %d (%s)"):format(plan.prof, plan.from, plan.to, plan.strategy == "fastest" and "fastest" or "cheapest")) end
  if plan.noPlan then add("  " .. plan.noPlan) end
  for _, t in ipairs(plan.training) do add("  " .. self:TrainingText(t)) end
  for _, sg in ipairs(plan.segments) do
    add("  " .. (sg.useStock and (PR.USE_TITLE .. ": ") or "") .. self:SegmentText(plan, sg) .. (sg.useStock and (" - " .. self:StockMatsText(sg)) or ""))
    for _, alt in ipairs(sg.alts or {}) do
      local parts = {}
      for _, ln in ipairs(alt.lines) do
        local needs = PR.NeedsText(ln)
        parts[#parts + 1] = self:SegmentText(plan, ln) .. (needs and (" [" .. needs .. "]") or "")
      end
      add(("    %s: %s"):format(PR.OR_WORD, table.concat(parts, ", then ")))
    end
  end
  if plan.kind == "crafting" then
    add(("  Shopping list (after %s):"):format(self:StockWords()))
    local ids = U.Keys(plan.shopping)
    table.sort(ids, function(a, b) return plan.shopping[a].name < plan.shopping[b].name end)
    for _, id in ipairs(ids) do
      local s = plan.shopping[id]
      add(("    %s: need %d, have %d, get %d (%s)"):format(s.name, s.need, s.have, s.buy,
        s.price and (("%s each, %s"):format(money(s.price), s.priceSource)) or "no price yet"))
    end
    for _, r in ipairs(plan.recipes) do add(("  Recipe at %d: %s (%s, %s)"):format(r.at, r.name, r.source, money(r.fee))) end
  elseif plan.kind == "gathering" then
    add((plan.prof == "Skinning" and "  About %d skins in total." or "  About %d nodes in total."):format(plan.totalNodes or 0))
    for _, t in ipairs(plan.tips or {}) do add("  Tip: " .. t) end
  end
  for _, t in ipairs(plan.tools) do add("  Tool: " .. t.name .. (t.have and " (you have it)" or "")) end
  -- a total of nothing priced is not a total: no number then, and why. (A published plan claims no time: totalSeconds is nil.)
  local noTotal = self:NoTotal(plan)
  add("  Estimated cost: " .. (noTotal and "no total yet" or money(plan.totalCost)) .. (plan.totalSeconds and (", about %d minutes"):format(math.floor(plan.totalSeconds / 60)) or ""))
  if plan.costPartial then add("  " .. (noTotal and self:NoTotalWords(plan) or self:UnpricedWords(plan))) end
  -- Trainers of your side only (PR:Trainers); none known: the "ask a city guard" wording
  local G = Panoply.ProfGuide
  local TC = G and G.TRAINER_COPY
  local guard = false
  for _, t in ipairs(plan.trainers or {}) do
    if t.guard then
      guard = true
      add("  " .. (TC and TC.train or "Train %s %s (%s): ask a city guard for a trainer"):format(t.rank, plan.prof, money(t.fee)))
    elseif t.hint then
      add("  Trainer for " .. t.rank .. ": " .. (t.hint.text or t.hint.short or ""))
    else
      local zone = t.spot and t.spot.map and C.MapName and C.MapName(t.spot.map)
      add("  Trainer: " .. (t.name or "?") .. " <" .. (t.title or "") .. ">" .. (zone and (", " .. zone) or "")
        .. (t.ranks and #t.ranks > 0 and (" (" .. table.concat(t.ranks, ", ") .. ")") or ""))
    end
  end
  if guard and TC and TC.guard then add("  " .. TC.guard) end
  for _, w in ipairs(plan.warnings) do add("  Note: " .. w) end
  return L
end

-- Blacksmithing specialization note (shown at 200+, never forced).
function PR:SpecNote(profName, skill)
  if profName ~= "Blacksmithing" then return nil end
  return "At skill 200 and level 40 you can choose Armorsmith or Weaponsmith (Weaponsmiths later pick Axe, Hammer or Sword) through quests from the specialization trainers. Neither is needed to reach 300; Panoply Suite leaves specialization recipes out until you choose one in Settings."
end
