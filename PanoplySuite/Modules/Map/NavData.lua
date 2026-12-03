-- Map module, NAV DATA: the one door between the map's search (the Places menu's search box, Bar.lua, and the lists it opens in the
-- Go to window, Navigate.lua) and the data about places and vendors.
--   * Every kind of place that can be searched ("Cooking trainer", "Innkeeper", "Mailbox"...) and the places of a kind.
--   * Items a vendor sells, by name, and who sells one: with the price and whether the stock is limited.
--   * The order of a list by real travel: yards on your own continent, the route engine's time for the closest few (roads, flights,
--     boats, zeppelins), and a plain estimate where the route engine does not plan.
-- Where the data comes from: Panoply.QuestData. The vendor and place-kind functions are looked up by name each time (ND.API), so
-- this file works with or without them. Without them the kinds of place are the ones the Places menu already has (Map.lua
-- M.PLACE_TYPES, from Places.lua's index, with each profession's trainers told apart by their title) and no item is found: every
-- list is then empty, never an error. This is the ONLY file that names those functions; a change of their names is made here.
-- Information only: this file lists and orders; nothing is targeted, cast, used or walked for the player.
local ADDON, Panoply = ...
local C, M = Panoply.Compat, Panoply.Map
local Nav = Panoply.Nav
local floor, min = math.floor, math.min

local ND = {}
M.NavData = ND
ND.ITEM_MIN = 2                 -- an item is searched from this many letters on
ND.SAME_CAP = 4                 -- the closest few on your continent are timed by the route engine
ND.FAR_CAP = 4                  -- and this many on other continents (one for each zone first)
ND.REFINE = 2                   -- the best of the rest over there are timed too

-- The names each function of the data may go by (the first one found is used).
ND.API = {
  items = { "VendorSearchItems", "SearchVendorItems", "VendorItemSearch" },
  sellers = { "VendorSellers", "VendorSellersOf", "ItemSellers" },
  kinds = { "PlaceKinds", "PlaceKindList" },
  places = { "PlacesOfKind", "PlacesByKind" },
  -- The names Go to finds sold items and training ranks by, and where a training rank is learned
  names = { "VendorItemNames" },
  givers = { "TrainingRankGivers" },
  leads = { "VendorSearchLead" },
}

local function source() return Panoply.QuestData end

local function apiFn(what)
  local QD = source()
  if type(QD) ~= "table" then return nil end
  for _, name in ipairs(ND.API[what] or {}) do
    if type(QD[name]) == "function" then return QD[name], QD, name end
  end
  return nil
end
function ND.Has(what) return apiFn(what) ~= nil end

-- the function's answer when it is a list, else nil (absent, or it failed: said in the debug log, never an error for the player)
local function call(what, ...)
  local fn, QD, name = apiFn(what)
  if not fn then return nil end
  local ok, res = pcall(fn, QD, ...)
  if not ok then Panoply:Debug("navdata", name, res) return nil end
  return type(res) == "table" and res or nil
end

local function num(v)
  v = tonumber(v)
  return (v and v == v) and v or nil
end

-------------------------------------------------------------------------------
-- Positions, sides and "not checked"
-------------------------------------------------------------------------------
-- WoW Forever: a spot the data marks as not checked there, or in a zone it re-drew (QuestData's own marks, the ones the place pins
-- and the quest pins read), and every vendor's spot; never a spot the player has stood at or the data's corrections name
function ND.Unverified(s, vendor)
  if not (C.IsForever and C.IsForever()) or s.checked then return nil end
  if s.unverified then return true end
  local QD = source()
  if QD and type(QD.RedrawnZone) == "function" and QD:RedrawnZone(s.map) then return true end
  if vendor then return true end
  return nil
end

-- the spots of a record: its own map, x and y (0..1, or 0..100), a list of them, or the spots of its NPC
local function spotsOf(r)
  local out = {}
  local function add(s)
    if type(s) ~= "table" then return end
    local map = num(s.map or s.uiMap or s.uiMapID or s[1])
    local x, y = num(s.x or s[2]), num(s.y or s[3])
    if not (map and x and y) or map <= 0 then return end
    if x > 1 or y > 1 then x, y = x / 100, y / 100 end
    if x < 0 or x > 1 or y < 0 or y > 1 then return end
    out[#out + 1] = { map = map, x = x, y = y, unverified = s.unverified and true or nil, checked = (s.verified or s.learned) and true or nil }
  end
  add(r)
  for _, key in ipairs({ "spots", "positions" }) do
    if type(r[key]) == "table" then for _, s in ipairs(r[key]) do add(s) end end
  end
  if #out == 0 then
    local id = num(r.npcId or r.npc)
    local QD = source()
    if id and QD and type(QD.NpcSpots) == "function" then
      local ok, list = pcall(QD.NpcSpots, QD, id)
      for _, s in ipairs(ok and type(list) == "table" and list or {}) do add(s) end
    end
  end
  return out
end

-- is a record of the player's side? (its own "Alliance" / "Horde", and what the NPC table says of its NPC)
local function forMe(r)
  local QD = source()
  if r.usable == false then return false end
  local f = type(r.faction) == "string" and r.faction:lower() or ""
  local side = (f == "alliance" or f == "a") and "A" or ((f == "horde" or f == "h") and "H" or nil)
  local mine = QD and QD.PlayerSide and QD:PlayerSide() or "A"
  if side and side ~= mine then return false end
  local id = num(r.npcId or r.npc)
  if id and QD and type(QD.NpcFriendly) == "function" then
    local ok, v = pcall(QD.NpcFriendly, QD, id)
    if ok and v == false then return false end
  end
  return true
end

local function npcName(id)
  local QD = source()
  if id and QD and type(QD.NpcName) == "function" then
    local ok, n = pcall(QD.NpcName, QD, id)
    if ok and type(n) == "string" and n ~= "" then return n end
  end
  return nil
end

-------------------------------------------------------------------------------
-- Items a vendor sells
-------------------------------------------------------------------------------
-- { { itemId, name, quality, sellers = how many, lead } ... } for a text, at most `limit`; empty without the data. A
-- training rank taught by a quest (Artisan Fishing) is one of them too, as { rank = key, name, questName, npcName, sellers }; an
-- entry with lead = true is a training book or rank the text asks for first ("fishing book", "artisan cooking")
function ND:SearchItems(text, limit)
  local out = {}
  limit = limit or 20
  for _, r in ipairs(call("items", text, limit) or {}) do
    if #out >= limit then break end
    if type(r) == "table" then
      local id = num(r.itemId or r.id or r.item)
      local sellers = type(r.sellers) == "table" and #r.sellers or num(r.sellers)
      if type(r.name) == "string" and r.name ~= "" then
        if id then
          out[#out + 1] = { itemId = id, name = r.name, quality = num(r.quality), sellers = sellers, lead = r.lead and true or nil }
        elseif type(r.rank) == "string" then
          out[#out + 1] = { rank = r.rank, name = r.name, questName = r.questName, npcName = r.npcName, sellers = sellers, lead = r.lead and true or nil }
        end
      end
    end
  end
  return out
end

-- every place a training rank is learned (its quest giver), for the player's side, as ND:Sellers' entries with the quest's name
function ND:RankGivers(key)
  local out = {}
  for _, r in ipairs(call("givers", key) or {}) do
    if type(r) == "table" and forMe(r) then
      local id = num(r.npcId or r.npc)
      local name = (type(r.name) == "string" and r.name ~= "") and r.name or npcName(id) or "Quest giver"
      for _, s in ipairs(spotsOf(r)) do
        out[#out + 1] = { npc = id, name = name, map = s.map, x = s.x, y = s.y, questName = type(r.questName) == "string" and r.questName or nil,
          unchecked = ND.Unverified(s) }
      end
    end
  end
  return out
end

-- every name a sold item or a training rank is found by in Go to (Find.lua): { { itemId or rank, name, aliases, lead } ... }
function ND:ItemNames()
  local out = {}
  for _, r in ipairs(call("names") or {}) do
    if type(r) == "table" and type(r.name) == "string" and r.name ~= "" and (num(r.itemId) or type(r.rank) == "string") then
      out[#out + 1] = { itemId = num(r.itemId), rank = type(r.rank) == "string" and r.rank or nil, name = r.name,
        aliases = type(r.aliases) == "table" and r.aliases or {}, lead = r.lead and true or nil }
    end
  end
  return out
end

-- does a text ask for a training book or rank before the trainers? (the data's own rule; never without the data)
function ND.SearchLead(text)
  local fn, QD = apiFn("leads")
  if not fn then return false end
  local ok, v = pcall(fn, QD, text)
  return ok and v == true
end

-- every place an item is sold at, for the player's side: { { npc, name, map, x, y, price, stack, limited, count, unchecked } ... }
-- (price is for one purchase, which gives `stack` items when stack is more than 1)
function ND:Sellers(itemId)
  local out = {}
  for _, r in ipairs(call("sellers", itemId) or {}) do
    if type(r) == "table" and forMe(r) then
      local id = num(r.npcId or r.npc)
      local name = (type(r.name) == "string" and r.name ~= "") and r.name or npcName(id) or "Vendor"
      for _, s in ipairs(spotsOf(r)) do
        out[#out + 1] = { npc = id, name = name, map = s.map, x = s.x, y = s.y, price = num(r.price), stack = (num(r.stack) or 1) > 1 and num(r.stack) or nil, limited = r.limited and true or false,
          count = num(r.count), unchecked = ND.Unverified(s, true) }
      end
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- The kinds of place
-------------------------------------------------------------------------------
-- what a kind is, in the search list ("Cooking trainer        Trainer")
ND.GROUP_LABEL = { trainer = "Trainer", vendor = "Vendor", service = "Service", station = "Station", outdoors = "Outdoors" }
local LOCAL_GROUP = { trainers = "trainer", services = "service", vendors = "vendor", stations = "station", outdoors = "outdoors" }
-- Each profession's trainers, told apart by their title among the profession trainers of Places.lua's index ("Cooking Trainer",
-- "Expert Alchemist", "Fisherman"): { key, what the search calls it, more words it is found by, the parts of a title that say it }
ND.PROFS = {
  { "alchemy", "Alchemy trainer", "alchemist", { "alchem" } },
  { "blacksmithing", "Blacksmithing trainer", "blacksmith smith armorsmith weaponsmith", { "blacksmith", "armorsmith", "weaponsmith" } },
  { "cooking", "Cooking trainer", "cook chef", { "cook", "chef" } },
  { "enchanting", "Enchanting trainer", "enchanter", { "enchant" } },
  { "engineering", "Engineering trainer", "engineer", { "engineer" } },
  { "firstaid", "First Aid trainer", "physician bandage medic", { "first aid", "physician", "trauma" } },
  { "fishing", "Fishing trainer", "fisherman", { "fish" } },
  { "herbalism", "Herbalism trainer", "herbalist herbs", { "herbal" } },
  { "leatherworking", "Leatherworking trainer", "leatherworker", { "leatherwork", "leathercraft" } },
  { "mining", "Mining trainer", "miner", { "mining", "miner" } },
  { "skinning", "Skinning trainer", "skinner", { "skinn" } },
  { "tailoring", "Tailoring trainer", "tailor", { "tailor" } },
}

local function titleHas(sub, parts)
  local s = tostring(sub or ""):lower()
  for _, p in ipairs(parts) do if s:find(p, 1, true) then return true end end
  return false
end

local function aliasText(r)
  local parts = {}
  for _, key in ipairs({ "alias", "aliases", "words" }) do
    local v = r[key]
    if type(v) == "string" then parts[#parts + 1] = v
    elseif type(v) == "table" then for _, w in ipairs(v) do if type(w) == "string" then parts[#parts + 1] = w end end end
  end
  return table.concat(parts, " ")
end

-- Every kind that can be searched, in order: { { kind, label, group, alias, localKey / prof } ... }. The data's own kinds first; then
-- the kinds of the Places menu the data does not name (by what they are called), so a mailbox or an anvil is found either way.
function ND:Kinds()
  local P, N = M.Places, M.Navigate
  local idx = P and P.Index() or nil
  local fn = apiFn("kinds")
  if self.kinds and self.kindsIdx == idx and self.kindsFn == fn and self.kindsN == (idx and idx.count or 0) then return self.kinds end
  local out, seen, byKey = {}, {}, {}
  local function norm(s) return N and N.Normalise(s) or tostring(s or ""):lower() end
  local function add(k)
    local n = norm(k.label)
    if n == "" or seen[n] or byKey[k.kind] then return end
    seen[n], byKey[k.kind] = true, k
    out[#out + 1] = k
  end
  local fromData = 0
  for _, r in ipairs(call("kinds") or {}) do
    if type(r) == "table" and type(r.kind) == "string" and type(r.label) == "string" then
      add({ kind = r.kind, label = r.label, group = type(r.group) == "string" and r.group or nil, alias = aliasText(r) })
      fromData = fromData + 1
    end
  end
  if P and idx then
    -- each profession's trainers (only when the data does not list its own kinds: it tells them apart better than a title can)
    if fromData == 0 then
      for _, pr in ipairs(ND.PROFS) do
        local any = false
        for _, e in ipairs(idx.byType.placeTrainProf or {}) do if titleHas(e.sub, pr[4]) then any = true break end end
        if any then add({ kind = "local:prof:" .. pr[1], label = pr[2], group = "trainer", alias = pr[3], localKey = "placeTrainProf", prof = pr }) end
      end
    end
    for _, t in ipairs(M.PLACE_TYPES or {}) do
      if P.Count(t.key) > 0 and M.KindOK(t) then
        add({ kind = "local:" .. t.key, label = t.dest, group = LOCAL_GROUP[t.group], alias = (t.alias or "") .. " " .. (t.label or ""), localKey = t.key })
      end
    end
    if P.Count("flight") > 0 then
      add({ kind = "local:flight", label = "Flight master", group = "service", alias = N and N.FLIGHT_WORDS or "", localKey = "flight" })
    end
  end
  out.byKey = byKey
  self.kinds, self.kindsIdx, self.kindsFn, self.kindsN = out, idx, fn, idx and idx.count or 0
  return out
end

function ND:Kind(key)
  return self:Kinds().byKey[key]
end

-- the places of a kind, for the player's side: { { npc, name, sub, map, x, y, unchecked } ... }
function ND:PlacesOfKind(key)
  local k = type(key) == "table" and key or self:Kind(key)
  local out = {}
  if not k then return out end
  local vendor = k.group == "vendor"
  if k.localKey then
    local P = M.Places
    local db = Panoply.db
    for _, e in ipairs(P and P.Index().byType[k.localKey] or {}) do
      local ok = true
      if k.prof then ok = titleHas(e.sub, k.prof[4]) end
      -- "the nearest class trainer" is your own class's, unless "Show all classes" is on (as Navigate's N:Nearest)
      if k.localKey == "placeTrainClass" and not (db and db.placeClassAll) then ok = P.IsMyClass(e) end
      if ok and e.map and e.x and e.y then
        out[#out + 1] = { npc = e.id, name = e.name, sub = e.sub, map = e.map, x = e.x, y = e.y, unchecked = ND.Unverified(e, vendor) }
      end
    end
    return out
  end
  for _, r in ipairs(call("places", k.kind) or {}) do
    if type(r) == "table" and forMe(r) then
      local id = num(r.npcId or r.npc)
      local name = (type(r.name) == "string" and r.name ~= "") and r.name or npcName(id) or k.label
      for _, s in ipairs(spotsOf(r)) do
        out[#out + 1] = { npc = id, name = name, sub = type(r.sub) == "string" and r.sub or nil, map = s.map, x = s.x, y = s.y,
          unchecked = ND.Unverified(s, vendor) }
      end
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- The search of the Places menu: the kinds of place, and the items a vendor sells
-------------------------------------------------------------------------------
-- 0: the kind's name starts with the text; 1: a word of it does; 2: every word typed starts a word of its name or of its other
-- words ("cook" finds "Cooking trainer", "weapon trainer" finds "Weapon master"); 3: the text is inside the name; nil: no match
local function matchKind(k, q, tokens, norm)
  local label = norm(k.label)
  if label:sub(1, #q) == q then return 0 end
  if (" " .. label):find(" " .. q, 1, true) then return 1 end
  local words = " " .. label .. " " .. norm(k.alias or "")
  local all = #tokens > 0
  for _, t in ipairs(tokens) do
    if not words:find(" " .. t, 1, true) then all = false break end
  end
  if all then return 2 end
  if #q >= 3 and label:find(q, 1, true) then return 3 end
  return nil
end

-- { q = the text as searched, places = { kind records }, items = { item records }, itemsFirst }; both lists best first.
-- When the text asks for a training book or rank ("fishing book", "expert fishing", "artisan cooking"), those items
-- lead the items and itemsFirst = true: the book or the quest is the first match (Enter and "Nearest"), not a trainer who
-- cannot teach that rank
function ND:Search(text, nPlaces, nItems)
  local N = M.Navigate
  local norm = N and N.Normalise or function(s) return tostring(s or ""):lower() end
  local q = norm(text)
  local res = { q = q, places = {}, items = {} }
  if q == "" then return res end
  -- "nearest cooking trainer", "the closest inn": the filler words say nothing
  local tokens, all = {}, {}
  for w in q:gmatch("%S+") do
    all[#all + 1] = w
    if not (N and N.STOP and N.STOP[w]) then tokens[#tokens + 1] = w end
  end
  if #tokens == 0 then tokens = all end
  local bare = table.concat(tokens, " ")
  local hits = {}
  for i, k in ipairs(self:Kinds()) do
    local class = matchKind(k, bare, tokens, norm)
    if class then hits[#hits + 1] = { k = k, class = class, seq = i } end
  end
  table.sort(hits, function(a, b)
    if a.class ~= b.class then return a.class < b.class end
    local la, lb = #a.k.label, #b.k.label
    if la ~= lb then return la < lb end
    if a.k.label ~= b.k.label then return a.k.label < b.k.label end
    return a.seq < b.seq
  end)
  for i = 1, min(#hits, nPlaces or 5) do res.places[i] = hits[i].k end
  if #bare >= ND.ITEM_MIN then
    local raw = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local items = self:SearchItems(raw, nItems or 5)
    local lead, rest = {}, {}
    for _, it in ipairs(items) do if it.lead then lead[#lead + 1] = it else rest[#rest + 1] = it end end
    for _, it in ipairs(rest) do lead[#lead + 1] = it end
    res.items = lead
    res.itemsFirst = (lead[1] and lead[1].lead) and true or nil
  end
  return res
end

-------------------------------------------------------------------------------
-- The order by real travel
-------------------------------------------------------------------------------
-- where the travel starts: where the player stands; when the game does not say (inside a dungeon), the middle of the map the world
-- map shows; nil when neither is known
function ND:Origin()
  local pm, px, py = C.GetPlayerPos()
  if pm and px and py then return { map = pm, x = px, y = py } end
  local wm = C.WorldMapID and C.WorldMapID()
  if wm then return { map = wm, x = 0.5, y = 0.5 } end
  return nil
end

-- can the route engine time a trip now? (not while playing along with another quest add-on, not when routes are switched off, and
-- not on WoW Forever with the guide engine, where the route data is not loaded on purpose: Route:Data() is nil there)
function ND:CanRoute()
  local R = Panoply.Route
  if not (R and type(R.FindNow) == "function" and type(R.Data) == "function") then return false end
  if Panoply.PlayAlong and Panoply:PlayAlong() then return false end
  if Panoply.db and Panoply.db.routeEnabled == false then return false end
  local ok, RD = pcall(R.Data, R)
  return ok and RD ~= nil
end

-- the route engine's seconds from one spot to another (walking, roads, flights, boats, zeppelins), or nil
function ND:RouteSeconds(from, to)
  local R = Panoply.Route
  local ok, r = pcall(R.FindNow, R, { map = from.map, x = from.x, y = from.y }, { map = to.map, x = to.x, y = to.y, label = to.name })
  if not ok then Panoply:Debug("navdata route", r) return nil end
  if type(r) == "table" and type(r.total) == "number" then return r.total end
  return nil
end

-- one fixed order for spots nothing else tells apart
local function tie(a, b)
  local na, nb = tostring(a.name or ""), tostring(b.name or "")
  if na ~= nb then return na < nb end
  if (a.npc or 0) ~= (b.npc or 0) then return (a.npc or 0) < (b.npc or 0) end
  if a.map ~= b.map then return a.map < b.map end
  if a.x ~= b.x then return a.x < b.x end
  return a.y < b.y
end
ND.Tie = tie

-- A list of spots ({ npc, name, map, x, y ... }), nearest first by travel, each NPC once (at its nearest spot). Sets on each spot:
-- yards (on your continent), secs (travel seconds), exact (timed by the route engine), bound (timed through a timed spot near it),
-- far (on another continent or an unknown map). On your continent: the yards; the closest few are timed by the route engine. On
-- another continent: one spot for each zone is timed by the route engine (boats, zeppelins and flights included), the rest through
-- the nearest timed one, and the best of those are timed too. Where the route engine does not plan, your continent comes first,
-- then the rest by the plain estimate (Nav.TravelSeconds). With no start at all the order is the fixed one (by name).
function ND:Rank(list, origin)
  origin = origin or self:Origin()
  local out = {}
  if not origin then
    local seen = {}
    for _, e in ipairs(list) do out[#out + 1] = e end
    table.sort(out, tie)
    local uniq = {}
    for _, e in ipairs(out) do
      if not (e.npc and seen[e.npc]) then if e.npc then seen[e.npc] = true end uniq[#uniq + 1] = e end
    end
    return uniq
  end
  local speed = (Nav and Nav.RUN_SPEED) or 7
  local same, far = {}, {}
  for _, e in ipairs(list) do
    e.yards, e.secs, e.exact, e.bound, e.far = nil, nil, nil, nil, nil
    local d = Nav and Nav.Distance(origin.map, origin.x, origin.y, e.map, e.x, e.y)
    if d then
      e.yards, e.secs = d, d / speed
      same[#same + 1] = e
    else
      e.far = true
      local ok, s = pcall(Nav.TravelSeconds, origin, e)
      e.secs = ok and tonumber(s) or Nav.CROSS_CONTINENT_SECONDS
      far[#far + 1] = e
    end
  end
  table.sort(same, function(a, b) if a.secs ~= b.secs then return a.secs < b.secs end return tie(a, b) end)
  table.sort(far, function(a, b) if a.map ~= b.map then return a.map < b.map end return tie(a, b) end)
  -- each NPC once: its nearest spot on your continent, else its first spot elsewhere
  local seen = {}
  local function once(l)
    local keep = {}
    for _, e in ipairs(l) do
      if not (e.npc and seen[e.npc]) then if e.npc then seen[e.npc] = true end keep[#keep + 1] = e end
    end
    return keep
  end
  same, far = once(same), once(far)
  if self:CanRoute() then
    for i = 1, min(#same, ND.SAME_CAP) do
      local s = self:RouteSeconds(origin, same[i])
      if s then same[i].secs, same[i].exact = s, true end
    end
    -- other continents: a spot of each zone first, then more spots in the fixed order
    local timed, zone = {}, {}
    for _, e in ipairs(far) do
      if #timed >= ND.FAR_CAP then break end
      if not zone[e.map] then zone[e.map] = true timed[#timed + 1] = e end
    end
    for _, e in ipairs(far) do
      if #timed >= ND.FAR_CAP then break end
      local have = false
      for _, t in ipairs(timed) do if t == e then have = true break end end
      if not have then timed[#timed + 1] = e end
    end
    local function time(e)
      local s = self:RouteSeconds(origin, e)
      if s then e.secs, e.exact, e.bound = s, true, nil end
    end
    for _, e in ipairs(timed) do time(e) end
    local rest = {}
    for _, e in ipairs(far) do
      if not e.exact then
        local best
        for _, t in ipairs(timed) do
          local d = t.exact and Nav.Distance(t.map, t.x, t.y, e.map, e.x, e.y)
          if d and (not best or t.secs + d / speed < best) then best = t.secs + d / speed end
        end
        if best then e.secs, e.bound = best, true rest[#rest + 1] = e end
      end
    end
    table.sort(rest, function(a, b) if a.secs ~= b.secs then return a.secs < b.secs end return tie(a, b) end)
    for i = 1, min(#rest, ND.REFINE) do time(rest[i]) end
  end
  for _, e in ipairs(same) do out[#out + 1] = e end
  for _, e in ipairs(far) do out[#out + 1] = e end
  -- a spot with a real measure (yards or a timed trip) before one that only has the plain estimate
  local function tier(e) return (e.far and not (e.exact or e.bound)) and 1 or 0 end
  table.sort(out, function(a, b)
    local ta, tb = tier(a), tier(b)
    if ta ~= tb then return ta < tb end
    if a.secs ~= b.secs then return a.secs < b.secs end
    if (a.far or false) ~= (b.far or false) then return not a.far end
    return tie(a, b)
  end)
  return out
end

-------------------------------------------------------------------------------
-- Words
-------------------------------------------------------------------------------
-- a price in the game's coins (the add-on's own coin text, UI/KitParts.lua), or plain "1g 20s 0c" without it
function ND.Coins(copper)
  local K = Panoply.Kit
  if K and K.Coins then return K.Coins(copper) end
  return C.FormatMoney(copper)
end

-- a seller's price: "1g", or "50c for 5" when one purchase gives a stack
function ND.Price(copper, stack)
  local s = ND.Coins(copper)
  if stack and stack > 1 then s = ("%s for %d"):format(s, stack) end
  return s
end

-- "about 4 min" for a ranked spot; "on another continent" when nothing timed the crossing; nil when there is nothing to say
function ND.Eta(e)
  if not e.secs then return nil end
  if e.far and not (e.exact or e.bound) then
    return e.secs >= Nav.CROSS_CONTINENT_SECONDS and "on another continent" or nil
  end
  local s = floor(e.secs + 0.5)
  if s < 60 then return "under a minute" end
  local m = floor(s / 60 + 0.5)
  if m < 60 then return ("about %d min"):format(m) end
  return ("about %d h %d min"):format(floor(m / 60), m % 60)
end
