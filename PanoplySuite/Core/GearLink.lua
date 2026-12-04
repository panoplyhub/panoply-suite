-- Panoply Suite: the one reader of the bundled guide engine's gear scoring (WoW Forever).
-- Own code for Panoply Suite (GPL-3.0-only). It CALLS the guide engine's own functions and reads their answers; it copies none
-- of the engine's tables and none of its code. Whose the engine is, and where its weights come from: NOTICE.md.
--
-- 0.9.9.8.1: Panoply Suite's own stat weights (Data/GearWeights.lua, "a first cut" on the 1.12 rules) are not read for any
-- score any more. Every gear score Panoply Suite shows is the guide engine's, and this file is the only way to it:
-- Modules/Gear/Score.lua asks nobody else, and every page asks Modules/Gear (Panoply.Gear).
--   Link.Engine()                          the engine's gear table, or nil and why ("engine": it is not loaded here)
--   Link.Resolve(class, level, want)       the weights of a class at a level, and where they come from (a record, below)
--   Link.Score(item, weights, offHand)     one item's score: the engine's own sum (its Gear.ScoreWith), on the engine's own
--                                          reading of the item when it knows the item, else on the stats Panoply read
--   Link.Parts(item, weights, offHand)     the parts of that score, biggest first, for a tooltip
--   Link.OnChange(fn)                      fn() when the engine says its weights changed (the player's own changes to them)
-- The engine's functions this file calls, and nothing else of the engine's:
--   Gear.WeightsFor(class, spec, level)    the spec's weights at a level and the level band they come from
--   Gear.Adjust.Count / Gear.Adjust.Apply  the player's own changes to those weights, laid over them
--   Gear.Scales.FromSetting                a scale the player imported and chose (a Pawn scale): used as it is, at every level
--   Gear.GetSpec / GetWeights / PlayerLevel / GetPlayer   the weights the engine itself uses for the character being played
--                                          (they also count a talent that turns one stat into another)
--   Gear.GetItemInfo(link)                 the engine's reading of an item: the game's own numbers, WoW Forever's ratings
--   Gear.ScoreWith(info, weights, offHand) the score
-- and it reads, never copies: Gear.CLASSES (the specs of a class and its usual levelling spec) and Gear.WEIGHT_BANDS (only
-- the levels a band covers and whether it holds a simulation).
--
-- NO SCORE WITHOUT THE ENGINE. When the engine is not loaded, or has no weights for a class or a spec, Resolve says so
-- (ok = false, text = the words a page shows) and nothing is scored: Panoply Suite never puts a number of its own in its place.
--
-- No game call in this file (tests/gear_pure_tests.lua loads it under a bare Lua 5.1): it asks only for the two globals the
-- bundle sets, through rawget.
local ADDON, Panoply = ...

local Link = {}
Panoply.GearLink = Link

local type, tonumber, tostring, pairs, ipairs, pcall, rawget = type, tonumber, tostring, pairs, ipairs, pcall, rawget

-- The words every page shows where scores show: where the weights come from, in plain words. The engine is not named on screen
-- (0.9.9.8.1: its name stands in the notice file and the credit line only); who made the weights is in NOTICE.md.
Link.CREDIT = "leveling guide"
Link.SIMS = "wowsims"
Link.WORDS = {
  engine = "Gear scores are off: the leveling weights did not load, so nothing is scored.",
  class = "Gear scores are off: there are no leveling weights for this class, so nothing is scored.",
  spec = "Gear scores are off: there are no leveling weights for this spec, so nothing is scored.",
}

-------------------------------------------------------------------------------
-- The engine
-------------------------------------------------------------------------------
-- The engine's own private table (the one its files share), as the bundle keeps it (Core/Bundle.lua) or as the engine names
-- it itself. nil when the engine is not loaded.
local function engineTable()
  local B = rawget(_G, "PanoplySuiteBundle")
  if type(B) == "table" and type(B.Folder) == "function" then
    local ok, f = pcall(B.Folder, "PanoplyGuide")
    if ok and type(f) == "table" and type(f.ns) == "table" and type(f.ns.Gear) == "table" then return f.ns end
  end
  local g = rawget(_G, "PanoplyGuide")
  if type(g) == "table" and type(g.Gear) == "table" then return g end
  return nil
end

-- What the engine read of an item can change (its item data loads on demand, the game names an item late): the engine says so,
-- and what this file kept of its readings is read again.
local readings, heard = 0, nil
local function listen(ns)
  if heard == ns then return end
  heard = ns
  if type(ns.On) == "function" then
    pcall(ns.On, "GEAR_UPDATED", function(what) if what == "items" then readings = readings + 1 end end)
  end
end

-- The engine's gear table when it has everything this file calls; else nil and "engine".
function Link.Engine()
  local ns = engineTable()
  local G = ns and ns.Gear
  if not (type(G) == "table" and type(G.WeightsFor) == "function" and type(G.ScoreWith) == "function" and type(G.CLASSES) == "table") then
    return nil, "engine"
  end
  listen(ns)
  return G, ns
end

function Link.Ready() return (Link.Engine()) ~= nil end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if not ok then
    if Panoply.Debug then Panoply:Debug("gear link:", a) end
    return nil
  end
  return a, b, c
end

-------------------------------------------------------------------------------
-- The specs of a class (the engine's own list, in talent order)
-------------------------------------------------------------------------------
-- The engine's spec at a talent tree's place: key, label, tree number. tree: a number, or nil for the class's usual levelling
-- spec. nil when the class or the tree is not the engine's.
function Link.Spec(class, tree)
  local G = Link.Engine()
  local meta = G and type(class) == "string" and G.CLASSES[class:upper()]
  if type(meta) ~= "table" or type(meta.specs) ~= "table" then return nil end
  if tree == nil then
    for i, s in ipairs(meta.specs) do
      if s.key == meta.default then return s.key, s.label, i end
    end
    return nil
  end
  local s = meta.specs[tonumber(tree) or 0]
  if type(s) ~= "table" then return nil end
  return s.key, s.label, tonumber(tree)
end

local function specByKey(G, class, key)
  local meta = G.CLASSES[class]
  for i, s in ipairs(type(meta) == "table" and meta.specs or {}) do
    if s.key == key then return s.key, s.label, i end
  end
  return nil
end

-------------------------------------------------------------------------------
-- The weights of a class at a level
-------------------------------------------------------------------------------
-- The levels the band in use covers, and whether it holds a simulation. band: the record the engine's WeightsFor gave back.
local function bandOf(G, class, key, band)
  local bands = type(G.WEIGHT_BANDS) == "table" and type(G.WEIGHT_BANDS[class]) == "table" and G.WEIGHT_BANDS[class][key]
  if type(bands) ~= "table" or type(band) ~= "table" then return nil end
  local from = 1
  for _, b in ipairs(bands) do
    if b == band then
      return { from = from, upTo = tonumber(b.upTo) or from, sims = type(b.source) == "string" and b.source:find("^wowsims") ~= nil }
    end
    from = (tonumber(b.upTo) or from) + 1
  end
  return nil
end

-- "Weights: <credit> / wowsims, level band 40-49" (a band with a simulation), "Weights: <credit>, level band 1-39" (a band
-- with none), and for a spec or level the engine has no band for, the same said plainly.
local function sourceLine(rec, level)
  if rec.custom then return ("Weights: your imported scale \"%s\" (the same at every level)"):format(tostring(rec.custom)) end
  local s = "Weights: " .. Link.CREDIT
  if rec.band then
    if rec.band.sims then s = s .. " / " .. Link.SIMS end
    s = s .. (", level band %d-%d"):format(rec.band.from, rec.band.upTo)
  else
    s = s .. (". No level band for %s at level %d: its one table for every level is used"):format(tostring(rec.label or rec.spec), level)
  end
  if (rec.adjusted or 0) > 0 then s = s .. (", with your %d change%s"):format(rec.adjusted, rec.adjusted == 1 and "" or "s") end
  return s
end

local function off(why, class, level)
  return { ok = false, why = why, text = Link.WORDS[why] or Link.WORDS.engine, class = class, level = level }
end

-- The weights for `class` at `level`.
-- want (all optional):
--   tree   the talent tree the plan or the talents name (a number); nil = the class's usual levelling spec
--   live   true for the character being played: when the engine itself weighs that character with the same spec at the same
--          level, its own weights in use are taken (they also count a talent that turns one stat into another)
-- Returns a record, never nil:
--   ok = true:  weights (the engine's own table: read-only), class, spec (the engine's key), label, tree, level,
--               band = { from, upTo, sims } or nil (the engine has no level band for this spec), custom (an imported scale's
--               name), chosen ("custom": the player chose an imported scale in the engine's own settings; "setting": a spec),
--               adjusted (how many weights the player changed), line (the source line every page shows), sig (changes when
--               the weights do)
--   ok = false: why ("engine" | "class" | "spec"), text (the words a page shows instead of scores)
function Link.Resolve(class, level, want)
  want = want or {}
  class = type(class) == "string" and class:upper() or nil
  level = tonumber(level) or 1
  local G, ns = Link.Engine()
  if not G then return off("engine", class, level) end
  if not (class and type(G.CLASSES[class]) == "table") then return off("class", class, level) end
  local rec = { ok = true, class = class, level = level, adjusted = 0 }
  -- what the player chose in the engine's own settings comes first: an imported scale, or one spec for every level
  local chosen = type(ns.Get) == "function" and call(ns.Get, "gear.spec." .. class) or nil
  local scale = (type(G.Scales) == "table" and chosen ~= nil) and call(G.Scales.FromSetting, class, chosen) or nil
  if type(scale) == "table" and type(scale.weights) == "table" then
    rec.weights, rec.custom, rec.chosen = scale.weights, tostring(scale.name or "custom"), "custom"
    rec.spec, rec.label = "custom:" .. tostring(scale.id), "your imported scale"
    rec.line = sourceLine(rec, level)
    rec.sig = rec.line .. "|" .. tostring(rec.weights)
    return rec
  end
  local key, label, tree
  if type(chosen) == "string" and chosen ~= "auto" then
    key, label, tree = specByKey(G, class, chosen)
    if key then rec.chosen = "setting" end
  end
  if not key then key, label, tree = Link.Spec(class, want.tree) end
  if not key then return off("spec", class, level) end
  local weights, band = call(G.WeightsFor, class, key, level)
  if type(weights) ~= "table" then return off("spec", class, level) end
  rec.spec, rec.label, rec.tree = key, label, tree
  rec.band = bandOf(G, class, key, band)
  local own
  if want.live and type(G.GetSpec) == "function" and type(G.GetWeights) == "function" and type(G.PlayerLevel) == "function" then
    -- the engine's own answer for the character being played, when it is for the same class, spec and level
    local p = call(G.GetPlayer)
    local k, _, src = call(G.GetSpec)
    if type(p) == "table" and p.class == class and k == key and (src == "talents" or src == "default" or src == "setting")
      and call(G.PlayerLevel) == level then
      own = call(G.GetWeights)
    end
  end
  local A = G.Adjust
  rec.adjusted = (type(A) == "table" and tonumber(call(A.Count, class, key))) or 0
  if type(own) == "table" then
    weights = own
  elseif rec.adjusted > 0 then
    local laid = call(A.Apply, weights, class, key)
    if type(laid) == "table" then weights = laid else rec.adjusted = 0 end
  end
  rec.weights = weights
  rec.line = sourceLine(rec, level)
  rec.sig = rec.line .. "|" .. key .. "|" .. tostring(weights)
  return rec
end

-------------------------------------------------------------------------------
-- One item
-------------------------------------------------------------------------------
-- Panoply's stat keys (PanoplySuite_QuestData/Gear) as the engine names the same stats. A key that is not here is the same
-- word in both, or a stat the engine does not weigh.
local AS_ENGINE = { spcrit = "spellCrit", sphit = "spellHit", spholy = "spHoly", spfire = "spFire", spnature = "spNature",
  spfrost = "spFrost", spshadow = "spShadow", sparcane = "spArcane", def = "defense" }

-- An item as the engine's ScoreWith reads one: { inv, class, subclass, stats }. The engine's own reading when it knows the
-- item (the game's own numbers with WoW Forever's ratings, and its item data); else the stats Panoply read, under the
-- engine's names. Kept on the item, so an item is read once.
function Link.Info(item)
  if type(item) ~= "table" then return nil end
  local G = Link.Engine()
  if not G then return nil end
  local kept = item.engineInfo
  if kept ~= nil and item.engineOf == G and item.engineRead == readings then return kept or nil end
  local info
  if type(G.GetItemInfo) == "function" and item.id then
    local ref = (type(item.link) == "string" and item.link) or ("item:" .. tostring(item.id))
    local got = call(G.GetItemInfo, ref)
    if type(got) == "table" and type(got.stats) == "table" and got.inv then info = got end
  end
  if not info and type(item.stats) == "table" and item.slot then
    local stats = {}
    for k, v in pairs(item.stats) do
      if type(v) == "number" then stats[AS_ENGINE[k] or k] = v end
    end
    info = { id = item.id, inv = item.slot, class = item.class, subclass = item.sub, req = item.req or 0, stats = stats, own = true }
  end
  item.engineInfo, item.engineOf, item.engineRead = info or false, G, readings
  return info
end

local function asOff(item, info, offHand)
  return (offHand or item.slot == 22 or info.inv == 22) and true or false
end

-- The item's score with these weights (the engine's Gear.ScoreWith). offHand: the weapon would sit in the off hand.
-- nil when the engine is not there or cannot read the item.
function Link.Score(item, weights, offHand)
  local G = Link.Engine()
  if not (G and type(weights) == "table") then return nil end
  local info = Link.Info(item)
  if not info then return nil end
  -- the engine reads the race of the character being played (its gear traits) the first time it is asked who is playing
  if not Link.asked then Link.asked = true call(G.GetPlayer) end
  local s = call(G.ScoreWith, info, weights, asOff(item, info, offHand))
  return type(s) == "number" and s or nil
end

-- the words of each stat (the engine's keys), and the order equal parts are listed in
Link.STATS = {
  { "str", "Strength" }, { "agi", "Agility" }, { "sta", "Stamina" }, { "int", "Intellect" }, { "spi", "Spirit" },
  { "ap", "Attack Power" }, { "rap", "Ranged Attack Power" }, { "crit", "Critical Strike" }, { "hit", "Hit" },
  { "haste", "Haste" }, { "expertise", "Expertise" }, { "armorPen", "Armor Penetration" },
  { "sp", "Spell Power" }, { "heal", "Healing" }, { "spellCrit", "Spell Critical Strike" }, { "spellHit", "Spell Hit" },
  { "spHoly", "Holy Spell Power" }, { "spFire", "Fire Spell Power" }, { "spNature", "Nature Spell Power" },
  { "spFrost", "Frost Spell Power" }, { "spShadow", "Shadow Spell Power" }, { "spArcane", "Arcane Spell Power" },
  { "mp5", "Mana per 5 Seconds" }, { "hp5", "Health per 5 Seconds" }, { "health", "Health" }, { "mana", "Mana" },
  { "defense", "Defense" }, { "dodge", "Dodge" }, { "parry", "Parry" }, { "block", "Block" }, { "blockValue", "Block Value" },
  { "armor", "Armor" }, { "dps", "Weapon Damage" }, { "ohDps", "Off-Hand Weapon Damage" }, { "rdps", "Ranged Weapon Damage" },
  { "racial", "Racial trait" },
}
Link.LABEL, Link.ORDER = {}, {}
for i, s in ipairs(Link.STATS) do Link.LABEL[s[1]], Link.ORDER[s[1]] = s[2], i end
-- the game's inventory types of a ranged weapon (bow or gun, thrown, wand) and of a weapon held in a hand
local RANGED = { [15] = true, [25] = true, [26] = true }
local MELEE = { [13] = true, [17] = true, [21] = true, [22] = true }

-- The parts of a score: { { stat, value, weight, contribution, label }, ... }, the biggest first. Each part is the engine's own
-- score of the item with that one stat alone, so nothing is worked out here. (Spell damage of several schools is capped as a
-- whole by the engine, so the parts of such an item can add up to a little more than its score.)
function Link.Parts(item, weights, offHand)
  local out = {}
  local G = Link.Engine()
  local info = G and type(weights) == "table" and Link.Info(item) or nil
  if not info then return out end
  local isOff = asOff(item, info, offHand)
  local function alone(stats)
    local s = call(G.ScoreWith, { id = info.id, inv = info.inv, class = info.class, subclass = info.subclass, stats = stats }, weights, isOff)
    return type(s) == "number" and s or 0
  end
  -- with no stat at all the engine's score is the race's weapon trait alone
  local base = alone({})
  for k, v in pairs(info.stats) do
    if type(v) == "number" and v ~= 0 then
      local part = alone({ [k] = v }) - base
      if part ~= 0 then
        local stat = k
        if k == "dps" then stat = RANGED[info.inv] and "rdps" or ((MELEE[info.inv] and isOff) and "ohDps" or "dps") end
        out[#out + 1] = { stat = stat, value = v, weight = part / v, contribution = part, label = Link.LABEL[stat] or stat }
      end
    end
  end
  if base ~= 0 then out[#out + 1] = { stat = "racial", value = 1, weight = base, contribution = base, label = Link.LABEL.racial } end
  table.sort(out, function(a, b)
    if a.contribution ~= b.contribution then return a.contribution > b.contribution end
    return (Link.ORDER[a.stat] or 99) < (Link.ORDER[b.stat] or 99)
  end)
  return out
end

-------------------------------------------------------------------------------
-- The engine's weights changed
-------------------------------------------------------------------------------
-- fn() when the engine says the weights of the character being played changed (the player changed a weight, chose a scale or
-- a spec in the engine's settings). Asked for once per function; false when the engine is not there to ask.
function Link.OnChange(fn)
  local _, ns = Link.Engine()
  if not (ns and type(ns.On) == "function" and type(fn) == "function") then return false end
  local ok = pcall(ns.On, "GEAR_UPDATED", function(what)
    if what == "spec" then pcall(fn) end
  end)
  return ok and true or false
end
