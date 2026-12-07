-- Reminders (0.9.9.9): the kinds, each one a function that answers "is this waiting, and what are its facts" or returns nil.
-- nil means "not waiting" OR "the game did not tell us": a reminder is never shown on a guess.
--
-- How sure each is:
--   from data the add-on already holds, certain once the data is there:
--     bagsFull        the alerts registry's bags alert for this character (fewer than A.BAGS_FREE_MIN free slots)
--     auctions        the registry's auction mail alert (as of the last mailbox visit) and, only when this session's scan knows it, undercut
--     spellsToBuy     the registry's alert (the trainer list of the chosen build, Modules/SpecTrainer)
--     gearUpgrade     the gear engine's own upgrade test over the bags, the same one the upgrade arrows use (Modules/ClassGear)
--   Shown only when the game answered (a game call whose answer has not been seen on WoW Forever; nothing is shown without an answer):
--     talentPoints    the game's own unspent-points count (the registry's alert may rest on a level formula; this kind needs the game's number)
--     tracking        the tracking list must hold an entry for the known Find spell with an explicit active = false (anything else is unknown)
--     petUnhappy      the pet's happiness
--     repair          worn pieces' durability
--   a rule of two named numbers (Data.lua), ON unless switched off:
--     professionBehind
-- NOT built, because Panoply Suite cannot know them for certain today: class supplies low, new recipes at the trainer.
local ADDON, Panoply = ...
local C = Panoply.Compat
local R, D = Panoply.Reminders, Panoply.RemindersData

local function plural(n, one, many) return n == 1 and one or (many or (one .. "s")) end

-- the alert the shared registry holds for THIS character (never another character's, never an account-wide one)
local function mine(kind)
  local A = Panoply.Alerts
  if not (A and A.List and A.MyKey) then return nil end
  local me = A:MyKey()
  if not me then return nil end
  for _, a in ipairs(A:List({ kind = kind, characterKey = me })) do return a end
  return nil
end

-- the character's level as the game says it now; nothing when the game gives none (the guide's saved level can be stale: not used)
local function level()
  local l = C.XP and tonumber((C.XP()))
  if not l or l < 1 then return nil end
  return l
end

-------------------------------------------------------------------------------
-- 1. Talent points not spent (shown only when the game answered)
-------------------------------------------------------------------------------
R:Kind({ key = "talentPoints", alertKind = "talentPoints", label = "Talent points", unproven = true,
  watch = { "ALERTS_CHANGED", "CHARACTER_POINTS_CHANGED", "TRAIT_CONFIG_UPDATED", "SPEC_TRAINER_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD" },
  tip = "Tell me when I have a talent point to spend.",
  eval = function()
    local a = mine("talentPoints")
    if not a then return nil end
    local n
    if C.IsForever and C.IsForever() then
      -- Panoply's own count falls back to a level formula when the game does not answer; a reminder needs the game's number
      local ST = Panoply.SpecTrainer
      local T = ST and ST.Trees and ST:Trees()
      local config = C.TalentConfig and C.TalentConfig()
      n = config and T and T.tree and C.TalentUnspent and C.TalentUnspent(config, T.tree)
      if type(n) ~= "number" or n < 1 then return nil end
    end
    local title = n and (n == 1 and "A talent point is waiting" or ("%d talent points are waiting"):format(n)) or a.text
    -- the registry's detail names a talent worked out from ITS count: it is shown only when its count is the game's
    local line = (title == a.text and a.detail) or "Open the Talents tab to see your next talent."
    return { icon = a.icon, fix = { label = "Open Talents", target = a.target }, line = line, title = title,
      facts = { points = n, source = n and "the game's talent count" or "the Class page's count" } }
  end })

-------------------------------------------------------------------------------
-- 2. Gathering tracking not on (shown only when the game answered)
-------------------------------------------------------------------------------
-- { herb = { spell, name, known }, ore = { ... } }: known is true / false, or nil when the game gave no answer
function R:TrackingSpells()
  local out = {}
  for _, t in ipairs(D.TRACKING) do
    out[t.kind] = { kind = t.kind, spell = t.spell, name = t.name, known = C.KnowsSpell and C.KnowsSpell(t.spell) }
  end
  return out
end

-- Is the Find spell's tracking on? true / false when the game's tracking list holds an entry for that spell id and its `active` reads as an
-- explicit boolean; nil ("cannot tell") for everything else: no list, no entry for the spell, a hidden id or `active`, an empty list
-- just after login. Panoply's own C.GatherTracking cannot be used: it turns every one of those into "not on".
function R:TrackingState(spellID)
  local num = C.G("C_Minimap.GetNumTrackingTypes") or _G.GetNumTrackingTypes
  local info = (C.G("C_Minimap.GetNumTrackingTypes") and C.G("C_Minimap.GetTrackingInfo")) or _G.GetTrackingInfo
  if type(num) ~= "function" or type(info) ~= "function" then return nil end
  local okN, n = pcall(num)
  n = okN and C.Readable(n) or nil
  if type(n) ~= "number" or n < 1 then return nil end
  for i = 1, n do
    local ok, a, tex, active, _, _, id = pcall(info, i)
    if ok then
      if type(a) == "table" then active, id = a.active, a.spellID end
      id = C.Readable(id)
      if id == spellID then
        active = C.Readable(active)
        if active == true or active == false then return active end
        return nil
      end
    end
  end
  return nil
end

R:Kind({ key = "tracking", label = "Gathering tracking", unproven = true,
  watch = { "MINIMAP_UPDATE_TRACKING", "SPELLS_CHANGED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_ENTERING_WORLD" },
  tip = "Tell me when I can track herbs or minerals and it is not turned on.",
  eval = function()
    if C.IsDead and C.IsDead() then return nil end
    local spells = R:TrackingSpells()
    local pick
    for _, t in ipairs(D.TRACKING) do
      local s = spells[t.kind]
      if s.known == true then
        local on = R:TrackingState(t.spell)
        if on ~= false then return nil end               -- on, or the game did not say: nothing to remind
        pick = pick or s
      end
    end
    if not pick then return nil end                          -- no Find spell known (or the game did not say): nothing to turn on
    return { icon = pick.kind == "herb" and "NodeHerb" or "NodeOre", title = pick.name .. " is not on",
      line = "One click turns it on. Nothing here clicks for you.",
      -- the data a secure button needs: one click = one cast of this spell (the list builds the button, out of a fight)
      fix = { label = "Turn on " .. pick.name, button = { type = "spell", spell = pick.spell, name = pick.name } },
      facts = { pick = pick.kind, spells = spells } }
  end })

-------------------------------------------------------------------------------
-- 3. Spells not bought yet for the chosen build (certain from the trainer list)
-------------------------------------------------------------------------------
R:Kind({ key = "spellsToBuy", alertKind = "spellsToBuy", label = "Spells to buy", watch = { "ALERTS_CHANGED" },
  tip = "Tell me when my class trainer has spells for me.",
  eval = function()
    local a = mine("spellsToBuy")
    if not a then return nil end
    return { icon = a.icon, title = a.text, line = a.detail, fix = { label = "See the spells", target = a.target },
      facts = { alert = a.id } }
  end })

-------------------------------------------------------------------------------
-- 4. A gear upgrade sitting in the bags (certain when the gear engine is: not held back, not still loading)
-------------------------------------------------------------------------------
R:Kind({ key = "gearUpgrade", label = "Gear upgrade in my bags",
  watch = { "BAG_UPDATE_DELAYED", "INVENTORY_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "LEVEL_CHANGED", "SPEC_TRAINER_CHANGED", "PLAYER_ENTERING_WORLD" },
  tip = "Tell me when gear in my bags beats what I wear, for my build.",
  eval = function()
    local G = Panoply.Gear
    if not (G and G.Score and C.BagIDs and C.NumSlots and C.SlotInfo) then return nil end
    local best, n = nil, 0
    for _, bag in ipairs(C.BagIDs()) do
      for slot = 1, C.NumSlots(bag) or 0 do
        local i = C.SlotInfo(bag, slot)
        if i and i.itemID then
          -- the test the upgrade arrows use (Modules/ClassGear/Hints.lua): an upgrade the character can wear now
          local v = G:Score(i.link or i.itemID)
          if v and v.upgrade and not v.locked and not v.pending and type(v.delta) == "number" then
            n = n + 1
            if not best or v.delta > best.delta then
              best = { id = i.itemID, link = i.link, quality = i.quality, delta = v.delta, slot = v.slot, ref = i.link or i.itemID, bag = bag, index = slot }
            end
          end
        end
      end
    end
    if not best then return nil end
    local text = G.TipLine and G:TipLine(best.ref)
    local slotName = type(best.slot) == "string" and best.slot:sub(1, 1):upper() .. best.slot:sub(2) or nil
    return { icon = "Character", item = { id = best.id, link = best.link, quality = best.quality },
      title = n == 1 and "A gear upgrade is in your bags" or ("%d gear upgrades are in your bags"):format(n),
      line = (text and (text .. (slotName and (", " .. slotName .. " slot") or "")) or "It beats what you wear") .. ". You equip it yourself.",
      fix = { label = "Open Gear", target = { page = "class", tab = "gear" } },
      facts = { count = n, best = best } }
  end })

-------------------------------------------------------------------------------
-- 5. A profession falling behind the character's level (ON unless switched off; the numbers are in Data.lua)
-------------------------------------------------------------------------------
R:Kind({ key = "professionBehind", label = "Profession behind my level", unproven = true,
  watch = { "PROF_UPDATED", "SKILL_LINES_CHANGED", "PLAYER_LEVEL_UP", "LEVEL_CHANGED", "PLAYER_ENTERING_WORLD" },
  tip = "Tell me when a profession of mine is more than 25 points below 5 times my level.",
  eval = function()
    local G, PR, PD = Panoply.ProfGuide, Panoply.Professions, Panoply.ProfData
    if not (G and G.Chosen and PR and PR.CurrentSkill and PD) then return nil end
    local lvl = level()
    if not lvl then return nil end
    local worst
    for _, name in ipairs(G:Chosen()) do
      local skill = PR:CurrentSkill(name)
      -- CurrentSkill answers 0 for a skill with no rank: only a real, positive skill counts
      if type(skill) == "number" and skill > 0 then
        local target = D.PROF_PER_LEVEL * lvl
        local ranks = PD[name] and PR.Ranks and PR:Ranks(PD[name])
        local top = ranks and ranks[#ranks] and ranks[#ranks].max
        if type(top) == "number" and target > top then target = top end   -- nothing is expected above the profession's top rank
        local behind = target - skill
        if behind > D.PROF_BEHIND_BY and (not worst or behind > worst.behind) then
          worst = { name = name, skill = skill, target = target, behind = behind, level = lvl }
        end
      end
    end
    if not worst then return nil end
    return { icon = "Professions", title = worst.name .. " is behind your level",
      line = ("%s skill is %d; %d is %d x your level."):format(worst.name, worst.skill, worst.target, D.PROF_PER_LEVEL),
      fix = { label = "Open " .. worst.name, target = { page = "professions", state = worst.name } }, facts = worst }
  end })

-------------------------------------------------------------------------------
-- 6. Bags nearly full (certain: the registry's alert)
-------------------------------------------------------------------------------
R:Kind({ key = "bagsFull", alertKind = "bagsFull", label = "Bags nearly full", watch = { "ALERTS_CHANGED" },
  tip = "Tell me when my bags are full or have fewer than 3 free slots.",
  eval = function()
    local a = mine("bagsFull")
    if not a then return nil end
    return { icon = a.icon, title = a.text, line = a.detail, fix = { label = "Open Bags", target = a.target }, facts = { alert = a.id } }
  end })

-------------------------------------------------------------------------------
-- 7. Gear needs repair (shown only when the game answered)
-------------------------------------------------------------------------------
-- the worn pieces' durability: { lowest = percent, pieces = { { slot, name, percent } } sorted lowest first }, or nil when the game
-- answered for none of them (no call, a hidden value, nothing worn that wears)
function R:Durability()
  local f = C.G("GetInventoryItemDurability")
  if type(f) ~= "function" then return nil end
  local pieces = {}
  for _, slot in ipairs(D.REPAIR_SLOTS) do
    local ok, cur, max = pcall(f, slot)
    if ok then
      cur, max = C.Readable(cur), C.Readable(max)
      if type(cur) == "number" and type(max) == "number" and max > 0 then
        pieces[#pieces + 1] = { slot = slot, name = D.SLOT_NAMES[slot] or ("Slot " .. slot), percent = math.floor(cur / max * 100 + 0.5) }
      end
    end
  end
  if #pieces == 0 then return nil end
  table.sort(pieces, function(a, b) if a.percent ~= b.percent then return a.percent < b.percent end return a.slot < b.slot end)
  return { lowest = pieces[1].percent, pieces = pieces }
end

R:Kind({ key = "repair", label = "Gear needs repair", unproven = true,
  watch = { "UPDATE_INVENTORY_DURABILITY", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_ENTERING_WORLD" },
  tip = "Tell me when a piece I wear is at 25 percent durability or less.",
  eval = function()
    local d = R:Durability()
    if not d then return nil end
    local low = {}
    for _, p in ipairs(d.pieces) do if p.percent <= D.REPAIR_BELOW then low[#low + 1] = p end end
    if #low == 0 then return nil end
    local first = low[1]
    return { icon = "Vendor",
      title = #low == 1 and "A piece of gear needs repair" or ("%d pieces of gear need repair"):format(#low),
      line = #low == 1 and ("Your %s is at %d%%."):format(first.name:lower(), first.percent)
        or ("The lowest is your %s at %d%%."):format(first.name:lower(), first.percent),
      fix = { label = "Find a repair vendor", target = { page = "map" } },
      facts = { below = D.REPAIR_BELOW, lowest = first.percent, pieces = low } }
  end })

-------------------------------------------------------------------------------
-- 8. Hunter pet unhappy (shown only when the game answered)
-------------------------------------------------------------------------------
R:Kind({ key = "petUnhappy", label = "Hunter pet unhappy", unproven = true,
  watch = { "UNIT_PET", "UNIT_HAPPINESS", "HUNTERPET_CHANGED", "PLAYER_ENTERING_WORLD" },
  tip = "Tell me when my Hunter's pet is unhappy.",
  eval = function()
    local P = Panoply.HunterPet
    if not (P and P.IsHunter and P.IsHunter() and P.Strip) then return nil end
    local st = P:Strip()
    if not (st and st.happy == D.PET_UNHAPPY) then return nil end       -- no pet, or the game did not say: not shown
    return { icon = "Character", title = ("%s is unhappy"):format(st.name or "Your pet"),
      line = "Feed it. The Pet tab shows what it eats.",
      fix = { label = "Open the Pet tab", target = { page = "class", tab = "pet" } },
      facts = { pet = st.name, family = st.family, happy = st.happy } }
  end })

-------------------------------------------------------------------------------
-- 9. Auctions sold or expired (as of the last mailbox visit), and undercut when this session's scan knows it
-------------------------------------------------------------------------------
-- { under, n, text } from the Auctions page's own check of my auctions, or nil when it has no list this session or nobody undercut me
function R:Undercut()
  local Cn = Panoply.Auctions and Panoply.Auctions.Cancelling
  if not (Cn and Cn.Summary and Cn.SummaryText) then return nil end
  local s = Cn.Summary()
  if not (type(s) == "table" and (s.under or 0) > 0 and (s.n or 0) > 0) then return nil end
  return { under = s.under, n = s.n, text = Cn.SummaryText(s) }
end

R:Kind({ key = "auctions", alertKind = "auctionMail", label = "Auctions", poll = true,
  watch = { "ALERTS_CHANGED", "AUCTION_SCAN_DONE", "AUCTION_TRADE_OWNED" },
  tip = "Tell me when auctions sold or ran out and wait in my mailbox, or are undercut.",
  eval = function()
    local a = mine("auctionMail")
    local u = R:Undercut()
    if not a and not u then return nil end
    if a then
      return { icon = a.icon, title = a.text,
        line = u and (a.detail .. " " .. u.text) or a.detail,           -- the mail's detail says "As of the last mailbox visit."
        fix = { label = "Open the mail", target = a.target }, facts = { alert = a.id, undercut = u and u.under or nil, asOf = "last mailbox visit" } }
    end
    return { icon = "Auctions", title = ("%d of your auctions %s undercut"):format(u.under, u.under == 1 and "is" or "are"),
      line = u.text, fix = { label = "Open Auctions", target = { page = "auctions" } }, facts = { undercut = u.under, of = u.n } }
  end })

-- what each kind watches decides which events the engine listens to
R:Wire()
