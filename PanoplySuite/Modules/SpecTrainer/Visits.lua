-- The spell plan by trainer visit.
-- From the plan you follow, work out which spells and ranks to buy at each trainer visit, what each visit costs, and what the whole plan
-- costs. A trainer visit is a level where the class trainer has something new; everything you could already learn is one visit, "Now".
-- Nothing here buys anything: buying is ST:Learn (TrainerPanel.lua), one click for one spell.
--
-- Which ranks of a spell are skipped: every rank is bought except what the FOLLOWED plan's own optional and
-- skip lists in Specs.lua (and the class's lists under them) say: a spell they name is Optional or Skipped at every rank, with their words.
-- That is the default, ST.RANK_RULE = "plan-only": no other rule skips a rank.
-- The other reading stays in the code behind the same switch, ST.RANK_RULE = "catchup", and is not the default: after the
-- lists, never skip a spell's first rank (Rank 1, or a spell that has no ranks), and skip a rank when the next rank arrives within
-- SKIP_WITHIN levels of the level you would buy it at (the level of the visit: the level the rank arrives at, or your own level when you
-- are behind). A skipped rank says why. The switch is read in ST:RankSkip and nowhere else; the page, the trainer panel, Home and the
-- level-up message all go through ST:RankSkip.
-- Spells whose rank you already have a stronger one of are left out (nothing to buy), under either setting.
--
-- 0.9.9.8.1: the rows are WoW Forever's own trainer list (Core.lua ST:ForeverList), and the optional and skip lists are hidden
-- (Modules/ClassPages/Core.lua CP.HIDDEN.spellAdvice; ST:Verdict then calls every spell "rec"), so every spell the trainer has is a
-- plain row to buy. The Classic table and the lists are kept behind their switches.
--
-- Talent spells: a spell a talent teaches is counted only when the character has the talent now, or, for a later visit, when the plan
-- that is FOLLOWED (not the one the trainer helper falls back to) will have taken it by then.
local ADDON, Panoply = ...
local ST = Panoply.SpecTrainer
local C = Panoply.Compat

ST.SKIP_WITHIN = 2
ST.RANK_RULE = "plan-only"    -- "plan-only" (the default: the plan's lists only) | "catchup" (see above)

-- "Rank 3" -> 3, whatever the wording ("Rang 3", "(Rank 3)", "Rank III"); no rank text (Blink, Slow Fall, "Passive") -> nil
local ROMAN = { I = 1, II = 2, III = 3, IV = 4, V = 5, VI = 6, VII = 7, VIII = 8, IX = 9, X = 10, XI = 11, XII = 12, XIII = 13, XIV = 14, XV = 15 }
function ST.RankNumber(rank)
  if type(rank) ~= "string" then return nil end
  local digits = rank:match("(%d+)")
  if digits then return tonumber(digits) end
  for word in rank:gmatch("%a+") do if ROMAN[word] then return ROMAN[word] end end
  return nil
end

-- The row of the class's trainer table (in list, one spell's rows) that a service of the game's trainer window is: by rank number, else by
-- the exact rank text, else by the level the service asks for when only one rank has it. nil when none (then no rank rule applies).
function ST.MatchRow(list, rank, level)
  if not list then return nil end
  local n = ST.RankNumber(rank)
  if n then for _, o in ipairs(list) do if o.n == n then return o end end end
  for _, o in ipairs(list) do if o.rank == (rank or "") then return o end end
  if level then
    local found
    for _, o in ipairs(list) do
      if o.level == level then
        if found then return nil end
        found = o
      end
    end
    return found
  end
  return nil
end

-- The class's trainer rows grouped by spell name, lowest rank first (the rows ST:ClassSpells gives; each gets .n, its rank number).
function ST:RankIndex(rows)
  local by = {}
  for _, r in ipairs(rows) do
    r.n = ST.RankNumber(r.rank)
    local list = by[r.name]
    if not list then list = {} by[r.name] = list end
    list[#list + 1] = r
  end
  for _, list in pairs(by) do table.sort(list, function(a, b) return (a.n or 0) < (b.n or 0) end) end
  return by
end

-- The next rank of the same spell, or nil
function ST.NextRank(list, r)
  if not (list and r.n) then return nil end
  for _, o in ipairs(list) do if o.n and o.n > r.n then return o end end
  return nil
end

-- A stronger rank of the same spell that you know already (then the lower ranks are nothing to buy), or nil
function ST.RankCovered(list, r, level, known)
  if not (list and r.n) then return nil end
  for _, o in ipairs(list) do
    if o.n and o.n > r.n and o.level <= level and known(o.spell, o.name, o.n) == true then return o end
  end
  return nil
end

-- The character's spellbook (the player's own, not the pet's) as { [spell name] = the highest rank number in it, 0 for a spell with no
-- rank }, or nil when the game cannot list it. Read only; every value through C.Readable.
local function bookRanks()
  local G = C.G
  local num, lineInfo, itemInfo = G("C_SpellBook.GetNumSpellBookSkillLines"), G("C_SpellBook.GetSpellBookSkillLineInfo"), G("C_SpellBook.GetSpellBookItemInfo")
  if type(num) ~= "function" or type(lineInfo) ~= "function" or type(itemInfo) ~= "function" then return nil end
  local E = _G.Enum
  local bank = (E and E.SpellBookSpellBank and E.SpellBookSpellBank.Player) or 0
  local spellType = (E and E.SpellBookItemType and E.SpellBookItemType.Spell) or 1
  local subtext = G("C_Spell.GetSpellSubtext") or _G.GetSpellSubtext
  local ok, n = pcall(num)
  n = ok and tonumber(C.Readable(n)) or nil
  if not n then return nil end
  local out = {}
  for i = 1, n do
    local okL, line = pcall(lineInfo, i)
    if okL and type(line) == "table" then
      local off = tonumber(C.Readable(line.itemIndexOffset)) or 0
      for k = off + 1, off + (tonumber(C.Readable(line.numSpellBookItems)) or 0) do
        local okI, info = pcall(itemInfo, k, bank)
        if okI and type(info) == "table" and C.Readable(info.itemType) == spellType then
          local id = tonumber(C.Readable(info.spellID))
          local name = C.Readable(info.name)
          if type(name) ~= "string" and id then name = C.SpellName(id) end
          if type(name) == "string" and name ~= "" then
            local sub = C.Readable(info.subName)
            if (type(sub) ~= "string" or sub == "") and id and type(subtext) == "function" then
              local okS, v = pcall(subtext, id)
              sub = okS and C.Readable(v) or nil
            end
            local rk = ST.RankNumber(sub) or 0
            if (out[name] or -1) < rk then out[name] = rk end
          end
        end
      end
    end
  end
  return out
end

-- Does the character have a trainer row's spell? (0.9.9.9: the spells answer said "something to learn" at every level for classes
-- whose trainer teaches a weapon or armour skill.) Returns a function(id, name, rank) -> true / false / nil, for one look (the spellbook is read once, when first
-- needed). True when ANY of the game's own answers says so:
--   1. its spellbook check by the row's spell id (C.KnowsSpell);
--   2. IsPlayerSpell by the id: on WoW Forever the spellbook check says no for the weapon and armour skills a trainer teaches (Parry, Dual
--      Wield, Mail, Plate Mail) that the character has, and IsPlayerSpell answers (the bundled guide engine reads both, the same way:
--      GuideEngine/PanoplyGuide/QoL/Spells.lua known(), Core/Compat.lua Compat.IsPlayerSpell);
--   3. the spellbook by name and rank: a trainer row whose id is the trainer's teaching spell, not the spell the character gets (the
--      Paladin's Judgement: the list's row is 10321, the Paladin's spell is 20271 in WoW Forever's SkillLineAbility table), is known when
--      the spellbook holds a spell of that name at that rank or higher (a row with no rank: a spell of that name).
-- Otherwise false only when the game really said no (the spellbook check or IsPlayerSpell answered false); nil when it could not tell
-- (no call, a failed call, a hidden answer), and a row the game could not tell about is never listed as "to learn". A spellbook without
-- the name is not a "no" by itself (a client in another language names spells otherwise).
function ST:Knower()
  local book, read = nil, false
  return function(id, name, rank)
    local k = C.KnowsSpell(id)
    if k == true then return true end
    local f = _G.IsPlayerSpell
    if type(f) == "function" and id then
      local ok, v = pcall(f, id)
      v = ok and C.Readable(v)
      if v == true then return true end
      if ok and v == false then k = false end
    end
    if type(name) == "string" then
      if not read then read, book = true, bookRanks() end
      local have = book and book[name]
      if have and have >= (tonumber(rank) or 0) then return true end
    end
    return k
  end
end

-- nil, or the plain reason a rank is skipped by the rank rule; always nil unless ST.RANK_RULE is "catchup" (the one place it is read).
-- level = the player's level.
function ST:RankSkip(list, r, level)
  if ST.RANK_RULE ~= "catchup" then return nil end
  if not r.n or r.n <= 1 then return nil end
  local visitLevel = math.max(r.level, level)
  local nx = ST.NextRank(list, r)
  if nx and nx.level <= visitLevel + ST.SKIP_WITHIN then
    if nx.level <= visitLevel then return ("Rank %d is already there: learn that one."):format(nx.n), nx end
    return ("Rank %d comes at level %d."):format(nx.n, nx.level), nx
  end
  return nil
end

-- The plan by trainer visit.
-- opts: player (default ST:Player()), plan (the plan whose optional / skip lists decide; default ST:VerdictPlan()), gate (the plan whose
-- talents open the spells a talent teaches; default the plan you follow, and none when you follow none: then only the talents you have
-- count), to (last level, default 60), known (function(spellId, name, rank number) -> true / false / nil, default ST:Knower()).
-- Returns { level, money, plan, how, visits = { visit }, now, next, buy = { n, cost }, skip = { n, cost }, opt = { n, cost }, from, to, table }
-- where a visit is { level, now = true for the one you could do today, rows, buy = { n, cost }, skip = {..}, opt = {..} } and a row is
-- { level, name, rank, cost, spell, icon, n, kind = "buy" | "opt" | "skip", why }.
function ST:SpellPlan(opts)
  opts = opts or {}
  local p = opts.player or self:Player()
  local plan, how = opts.plan, opts.how
  if not plan then plan, how = self:VerdictPlan() end
  local gate = opts.gate or self:Tracked()
  local to = opts.to or self.LAST_LEVEL
  local known = opts.known or self:Knower()
  local level = p.level or 1
  local rows = self:ClassSpells({ player = p, plan = gate })
  local index = self:RankIndex(rows)
  for i, r in ipairs(rows) do r.order = i end
  table.sort(rows, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.order < b.order end)
  local out = { level = level, money = p.money or 0, plan = plan, how = how, visits = {}, from = level, to = to,
                buy = { n = 0, cost = 0 }, skip = { n = 0, cost = 0 }, opt = { n = 0, cost = 0 }, table = self:HasSpellList(p.classFile) }
  local byLevel = {}
  for _, r in ipairs(rows) do
    if r.level <= to then
      local here = r.level <= level
      -- what you could learn today and do not know; a stronger rank you know already covers the lower ones
      local wanted = true
      if here then
        wanted = known(r.spell, r.name, r.n) == false and not ST.RankCovered(index[r.name], r, level, known)
        -- (WoW Forever's list: a rank whose rank below the trainer does not sell is to buy today only when that rank is known, as the
        -- guide engine's own level-up notice has it; for a later visit it is listed)
        -- the rank below by its id, and by the spellbook's name and rank (the list's ranks are one chain: the rank below is n - 1)
        if wanted and r.prevOut and known(r.prev, r.name, r.n and r.n - 1) ~= true then wanted = false end
      end
      if wanted then
        local visitLevel = math.max(r.level, level)      -- the visit this spell is in
        local verdict, why = self:Verdict(r.name, plan)
        local kind, reason = "buy", nil
        if verdict == "skip" then kind, reason = "skip", why
        elseif verdict == "opt" then kind, reason = "opt", why
        else
          local why2 = self:RankSkip(index[r.name], r, level)
          if why2 then kind, reason = "skip", why2 end
        end
        local v = byLevel[visitLevel]
        if not v then
          v = { level = visitLevel, now = here or nil, rows = {}, buy = { n = 0, cost = 0 }, skip = { n = 0, cost = 0 }, opt = { n = 0, cost = 0 } }
          byLevel[visitLevel] = v
          out.visits[#out.visits + 1] = v
        end
        local row = { level = r.level, name = r.name, rank = r.rank, cost = r.cost, spell = r.spell, icon = r.icon, n = r.n, kind = kind, why = reason }
        v.rows[#v.rows + 1] = row
        v[kind].n, v[kind].cost = v[kind].n + 1, v[kind].cost + r.cost
        out[kind].n, out[kind].cost = out[kind].n + 1, out[kind].cost + r.cost
      end
    end
  end
  table.sort(out.visits, function(a, b) return a.level < b.level end)
  for _, v in ipairs(out.visits) do
    if v.now then out.now = v
    elseif not out.next and v.buy.n > 0 then out.next = v end
  end
  return out
end

-- The rows of one kind in a visit, in order
function ST.VisitRows(v, kind)
  local out = {}
  for _, r in ipairs(v and v.rows or {}) do if r.kind == kind then out[#out + 1] = r end end
  return out
end
