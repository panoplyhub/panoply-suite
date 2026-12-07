-- Panoply Suite: plans sent from the companion app. Own code.
--
-- The companion app on the player's computer writes plans into a small data add-on, PanoplySuite_Plans, as one plain data
-- table, PanoplySuitePlans (Plans.lua). The game only ever READS that file (at login and at /reload), so it may be written
-- while the game is open; nothing here writes it, and no plan travels through the game's own saved files. This file reads the
-- table, checks it, takes on the plans it has not seen yet and keeps what happened to them in PanoplySuiteCharDB.hub (the key
-- it has had since Nov 2026; no saved key is renamed). The page that shows them is UI/Plans.lua.
--
-- THE FILE IS UNTRUSTED DATA (as Core/Reports.lua treats PanoplySuiteTickets). Nothing in it is ever run: no text of it is
-- compiled, no value of it is called, and no text of it is used as a pattern or a format. The whole read runs under
-- pcall, so a broken file can never stop the add-on. Before the check is worked out the table is measured (Plans.MAX_NODES
-- values, Plans.MAX_BYTES bytes of text, 12 levels deep), and a file over that is refused as a whole. A file whose check does
-- not match is refused as a whole. Of a plan that is read, only the fields this file knows are kept, each checked for its
-- type and cut to its size (Plans.Clean); text that is shown loses the game's escape codes first (Plans.Text). No global is
-- made or changed.
--
-- The plan file (format 1):
--   PanoplySuitePlans = { format = 1, stamp = "2026-11-10_18-30-00", plans = { plan, ... }, checksum = "16 hex digits" }
--   plan = { id =, type = "leveling" | "hunt" | "spec" | "auction" | "places" | "profession", title =, character =,
--            realm = ("" = any realm), flavor = "era" | "forever", mode = "side-trip" | "replan", keep = "saved" | "once",
--            home = (optional, Plans.HOMES),
--            steps = { { target = { kind = "quest" | "place" | "item" | "talent" | "recipe" | "stop", ... }, when = { ... } }, ... } }
--   A quest target: { kind = "quest", id = <quest id>, action = "accept" | "complete" | "turnin" }. A talent target: { kind =
--   "talent", id = <talent id> }. Conditions (when): minLevel, maxLevel, questDone, questNotDone (a quest id), haveItem,
--   lackItem ({ id =, count = }). Every number in the file is a whole number, and the checksum is over everything but itself
--   (Plans.Canonical, Plans.Sum), so a file that was cut short or edited by hand is refused as a whole.
--   A leveling plan may name a written guide: guide = "<the guide's id>". Its steps are then not read.
--   A leveling plan may carry a guide of the player's own: myGuide = { id = "<gid>", rev = <n>,
--   title = "<text>", base = <the rev the companion app started from> }. Its steps are that guide's, in the step shape above, and
--   may also carry title = "<quest name>" and note = "<text>"; a place target is { kind = "place", map = <uiMap>, x = <0..10000>,
--   y = <0..10000>, name = "<text>" }. It is merged into PanoplySuiteDB.myGuides (Engine/MyGuides.lua MyGuides:MergeIncoming) and
--   followed on the guide engine (UserRoute:FollowMine). A leveling plan of quest steps without myGuide is still not followed.
--   A profession plan is compact: profession = "<name>", strategy = "cheapest" | "fastest", from = "current" |
--   "scratch", goal = <skill 1..300>; its steps may be empty or left out.
--   A farm plan is compact too: item = <item id>, count = <1..1000>, source = "<a Farm page source key>" (optional);
--   home "farm". Taking it on saves the goal and opens the farm guide (Modules/FarmFinder/PlanFarm.lua).
--
-- What taking a plan on means:
--   leveling  with myGuide: the guide is merged into the player's own guides and followed (or waits for Follow).
--             with a guide named: that written guide becomes the character's guide, through the guide picker's own call
--             (Engine/GuidePicker.lua GuidePicker:Pick; the guide engine keeps each guide's place, so nothing is lost).
--             With quest steps and no guide: only where the older route planner runs (the suite's tests of it); the guide
--             engine follows written guides, so such a plan is listed with the reason and not taken on.
--   spec      its talents become one of the character's own plans on the Class page (SpecTrainer:SavePlan) and are
--             tracked there. No talent point is ever spent from here.
--   profession  that profession's plan on the Professions page is set to the strategy and starting point sent
--             (Engine/ProfPlans.lua ProfPlans:SetChoice) and the goal is kept with it (ProfPlans:SetGoal). Nothing is crafted.
--   others    listed on the Plans page with a short reason; this version does not follow them yet.
-- A plan for another game or another character, or one this version cannot follow, stays on the list and is never taken on.
--
-- PanoplySuiteCharDB.hub = { v = 1,
--   imported = { [id] = time },      every plan id ever read, so the same plan is never taken on twice
--   plans = { [id] = rec }, order = { id, ... } (newest first)      the list on the Plans page
--   active = id                      the plan that is the route now (or a paused side trip)
--   place = { plan =, stepIndex =, hub =, title =, step =, steps =, at = }   the leveling place a side trip saved
--   removed = { { id =, title =, type =, at = }, ... }               plans the player took off the list
--   cleared = { { id =, title =, type =, why =, at =, result = }, ... }   one-time plans cleared when finished or replaced
--   file = { stamp =, at =, plans =, new = }                          the last read }
-- rec = { id, type, title, character, realm, flavor, mode, keep, home, received, stamp, status, reason, step, steps, started,
--         ended, result = { how =, at =, step =, steps = }, route = { actions =, step = } (a held side trip), plan = (a cleaned copy) }
-- status: "active", "paused" (a side trip on hold), "held" (the leveling route under a side trip), "waiting" (not taken on yet),
--         "listed" (cannot be followed here), "taken" (taken on where it belongs: the guide, the Class page, the Professions
--         page), "done", "replaced".
local ADDON, Panoply = ...
local C = Panoply.Compat
local Plans = {}
Panoply.Plans = Plans
Panoply.Hub = Plans   -- the name Core/Bootstrap.lua, Engine/NoGuide.lua and Engine/Sync.lua ask for

Plans.FORMAT = 1
Plans.GLOBAL = "PanoplySuitePlans"
Plans.TYPES = { leveling = true, hunt = true, spec = true, auction = true, places = true, profession = true, farm = true }
Plans.ROUTE = { leveling = true }               -- the kinds that can become the route of the older route planner
Plans.MODES = { ["side-trip"] = true, replan = true }
Plans.KEEPS = { saved = true, once = true }
Plans.TARGETS = { quest = true, place = true, item = true, talent = true, recipe = true, stop = true }
Plans.QUEST_ACTIONS = { accept = "a", complete = "d", turnin = "t" }
Plans.GOAL_OF = { accept = "accept", complete = "complete", turnin = "turnin" }
Plans.HOMES = { guide = true, classspec = true, professions = true, ["goto"] = true, auctions = true, pet = true, farm = true }
Plans.HOME_OF = { leveling = "guide", hunt = "guide", spec = "classspec", auction = "auctions", places = "goto", profession = "professions", farm = "farm" }
Plans.CONDITIONS = { minLevel = "number", maxLevel = "number", questDone = "number", questNotDone = "number", haveItem = "table", lackItem = "table" }
Plans.STRATEGIES = { cheapest = "Cheapest", fastest = "Fastest" }
Plans.FROMS = { current = "from your skill", scratch = "from scratch" }
Plans.MAX_INT = 2147483647  -- every number in a plan file is a whole number no bigger than this
Plans.MAX_PLANS = 40        -- plans read from one file
Plans.MAX_STEPS = 400       -- steps of one plan
Plans.MAX_LISTED = 24       -- plans kept on the list (the oldest finished or replaced ones go first)
Plans.MAX_LOG = 50          -- removals and cleared one-time plans remembered
Plans.MAX_GOAL = 300        -- the highest skill a profession plan may name
Plans.MAX_NODES = 60000     -- values in one plan file (40 plans of 400 steps with conditions stay well under it)
Plans.MAX_BYTES = 1048576   -- bytes of text the check is worked out over
Plans.MAX_ID, Plans.MAX_TITLE, Plans.MAX_NAME, Plans.MAX_GUIDE, Plans.MAX_STAMP = 64, 120, 64, 120, 32
Plans.MAX_NOTE = 120        -- A step's note in a guide of the player's own

Plans.LINE_EMPTY = "Plans you send from the companion app appear here after you log in or press Reload."
Plans.LINE_COMBAT = "You are in combat. Reload works when the fight is over."
Plans.LINE_NO_ADDON = "No plan has been sent to this game yet."
Plans.LINE_NOT_YET = "This add-on version does not yet follow this kind of plan."
Plans.LINE_ALONG = "Panoply Suite's route is off, so this plan waits until the guide is back on; then press Switch."
Plans.LINE_PARTNER = "You are levelling together and share one route with your partner. This plan waits until you play alone; then press Switch."
Plans.LINE_HELD = "New plans wait here until you press Switch (the Plans page's gear: Take on new plans by themselves)."
Plans.LINE_BEHIND = "Another plan from the same send was taken on first. Press Switch to follow this one instead."
Plans.LINE_READY = "Press Switch to follow this plan."
Plans.LINE_BROKEN = "The plan file is broken, so no plan was taken from it. Send the plans again."
Plans.LINE_TOO_BIG = "The plan file is too big to read, so no plan was taken from it. Send the plans again."
Plans.LINE_CHANGED = "The plan file was changed or cut short (its check does not match), so no plan was taken from it. Send the plans again."
Plans.LINE_NEWER = "The plan file was written for a newer Panoply Suite. Update Panoply Suite to read it."
Plans.LINE_VERSION = "The plan file has a version this Panoply Suite does not read, so no plan was taken from it."
Plans.LINE_NO_GUIDE = "The leveling guide is not available right now, so this plan waits. When the guide is back, press Switch."
Plans.LINE_QUEST_STEPS = "This leveling plan is a list of quest steps. The guide follows written guides, so it is not followed here. Send a guide instead."
Plans.LINE_FOLLOWING = "You follow %s's guide. Press Switch to follow this plan's guide instead; that ends following."
Plans.LINE_GUIDE_COMBAT = "You are in combat. The guide opens when the fight is over."
Plans.LINE_MINE_READY = "This guide is on your My guides list. Press Follow to follow it."
Plans.LINE_MINE_COMBAT = "You are in combat. Your guide is followed when the fight is over."

Panoply.defaults.account.hubTakeOn = true

local floor, byte = math.floor, string.byte
local function wall() return (_G.time and _G.time()) or os.time() end

-------------------------------------------------------------------------------
-- The check: one text for a table (the same rule the companion app uses), and two sums over it
-------------------------------------------------------------------------------
-- A string is s<bytes>:<text>, a whole number n<digits>;, true and false are t and f, a list is [ ... ] and a table with
-- names is { name value ... } with the names in byte order. Anything else (a fraction, a mixed table, a function) is an error.
-- names are put in byte order by hand: the game's own string compare follows the computer's language settings
local function byteLess(a, b)
  for i = 1, math.min(#a, #b) do
    local x, y = byte(a, i), byte(b, i)
    if x ~= y then return x < y end
  end
  return #a < #b
end

-- `room` counts what is left of Plans.MAX_NODES values and Plans.MAX_BYTES bytes: a file made to be slow or huge stops here,
-- before any text is joined or summed. Values are read with rawget / next, so nothing of the table itself is ever called.
local TOO_BIG = "the table is too big"
local function canon(v, out, depth, room)
  if depth > 12 then error("the table is nested too deep") end
  room.nodes = room.nodes - 1
  if room.nodes < 0 then error(TOO_BIG) end
  local t = type(v)
  if t == "string" then
    room.bytes = room.bytes - #v - 8
    if room.bytes < 0 then error(TOO_BIG) end
    out[#out + 1] = "s" .. #v .. ":" .. v
  elseif t == "number" then
    if v ~= floor(v) or v > Plans.MAX_INT or v < -Plans.MAX_INT then error("a number is not a whole number in range") end
    room.bytes = room.bytes - 12
    out[#out + 1] = ("n%d;"):format(v)
  elseif t == "boolean" then
    out[#out + 1] = v and "t" or "f"
  elseif t == "table" then
    local count, names = 0, {}
    for k in next, v do
      count = count + 1
      if count > Plans.MAX_NODES then error(TOO_BIG) end
      if type(k) == "string" then
        -- (charged here, before the names are sorted: sorting compares them byte by byte)
        room.bytes = room.bytes - #k - 8
        if room.bytes < 0 then error(TOO_BIG) end
        names[#names + 1] = k
      elseif type(k) ~= "number" then error("a table key is not a name or a place in a list") end
    end
    if #names == 0 then
      out[#out + 1] = "["
      for i = 1, count do
        local x = rawget(v, i)
        if x == nil then error("a list has a gap") end
        canon(x, out, depth + 1, room)
      end
      out[#out + 1] = "]"
    elseif #names == count then
      table.sort(names, byteLess)
      out[#out + 1] = "{"
      for _, k in ipairs(names) do
        out[#out + 1] = "s" .. #k .. ":" .. k
        canon(rawget(v, k), out, depth + 1, room)
      end
      out[#out + 1] = "}"
    else
      error("a table mixes a list with names")
    end
  else
    error("a value is not text, a whole number, true or false, or a table")
  end
end

-- Returns the text, or nil and why.
function Plans.Canonical(v)
  local out = {}
  local ok, err = pcall(canon, v, out, 0, { nodes = Plans.MAX_NODES, bytes = Plans.MAX_BYTES })
  if not ok then return nil, (tostring(err):gsub("^.-:%d+: ", "")) end
  return table.concat(out)
end

-- Adler-32 and a times-33 sum over the same bytes, as 16 hex digits (four 16-bit groups, so no format needs more than 16 bits)
function Plans.Sum(s)
  local a, b, h = 1, 0, 5381
  for i = 1, #s do
    local c = byte(s, i)
    a = (a + c) % 65521
    b = (b + a) % 65521
    h = (h * 33 + c) % 4294967296
  end
  return ("%04x%04x%04x%04x"):format(b, a, floor(h / 65536), h % 65536)
end

-- The checksum a plan file should carry: over everything in it except the checksum itself. Returns nil and why when the
-- table cannot be written as that one text (a fraction, a function, a table that is too big or too deep).
function Plans.Checksum(file)
  if type(file) ~= "table" then return nil, "not a table" end
  local body = {}
  for k, v in next, file do if k ~= "checksum" then body[k] = v end end
  local text, err = Plans.Canonical(body)
  if not text then return nil, err end
  return Plans.Sum(text)
end

-- Is this plan file one to read? Returns true, or false, a plain sentence and the kind of trouble.
function Plans.Check(file)
  if file == nil then return false, Plans.LINE_NO_ADDON, "none" end
  if type(file) ~= "table" then return false, Plans.LINE_BROKEN, "broken" end
  local format, sum, plans = rawget(file, "format"), rawget(file, "checksum"), rawget(file, "plans")
  if type(format) ~= "number" then return false, Plans.LINE_BROKEN, "broken" end
  if format > Plans.FORMAT then return false, Plans.LINE_NEWER, "version" end
  if format ~= Plans.FORMAT then return false, Plans.LINE_VERSION, "version" end
  local want, why = Plans.Checksum(file)
  if want == nil and why == TOO_BIG then return false, Plans.LINE_TOO_BIG, "size" end
  if type(sum) ~= "string" or #sum ~= 16 or want == nil or want ~= sum:lower() then return false, Plans.LINE_CHANGED, "checksum" end
  if type(plans) ~= "table" then return false, Plans.LINE_BROKEN, "broken" end
  return true
end

-------------------------------------------------------------------------------
-- A plan as this file keeps it: only what is known, each field of its type and size
-------------------------------------------------------------------------------
-- Text that is shown or saved: the game's escape codes are taken out (textures, colours, links and every "|" left over, so it
-- can colour, draw or link nothing), control characters go, it is cut to `max` bytes (never inside a UTF-8 character) and the
-- ends are trimmed. Not text, or longer than four times `max` to begin with: nil.
function Plans.Text(s, max)
  if type(s) ~= "string" or #s > max * 4 then return nil end
  s = s:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|K.-|k", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]-:", "")
  -- The closing codes go whole (a colour's "|r", a link's last "|h"), never their letter alone ("|cffffd100Title|r" was "Titler")
  s = s:gsub("|H.-|h", ""):gsub("|[nN]", " "):gsub("|[hrRtak]", ""):gsub("|", ""):gsub("%c", " ")
  if #s > max then
    local cut = max
    while cut > 0 and byte(s, cut + 1) and byte(s, cut + 1) >= 128 and byte(s, cut + 1) < 192 do cut = cut - 1 end
    s = s:sub(1, cut)
  end
  s = s:gsub("^%s+", ""):gsub("%s+$", "")
  return s
end

local function whole(v, lo, hi)
  return type(v) == "number" and v == floor(v) and v >= lo and v <= hi
end

local function word(v, set) return type(v) == "string" and set[v] ~= nil and v or nil end

local function cleanWhen(when)
  if when == nil then return nil end
  if type(when) ~= "table" then return { ["?"] = true } end      -- kept as a condition this version does not know
  local out = {}
  for k, v in next, when do
    if type(k) ~= "string" or #k > 32 then return { ["?"] = true } end
    local want = Plans.CONDITIONS[k]
    if want == "number" and whole(v, 1, Plans.MAX_INT) then out[k] = v
    elseif want == "table" and type(v) == "table" and whole(rawget(v, "id"), 1, Plans.MAX_INT) then
      local n = rawget(v, "count")
      out[k] = { id = rawget(v, "id"), count = whole(n, 1, Plans.MAX_INT) and n or nil }
    else
      out[k:gsub("[^%w_]", "")] = true                             -- an unknown or broken condition: the plan says so (UnknownCondition)
    end
  end
  return out
end

local function cleanSteps(steps, mine)
  local out = {}
  if type(steps) ~= "table" then return out end
  for i = 1, Plans.MAX_STEPS + 1 do
    local st = rawget(steps, i)
    if st == nil then break end
    local tg = type(st) == "table" and rawget(st, "target")
    local step = {}
    if type(tg) == "table" then
      local kind = word(rawget(tg, "kind"), Plans.TARGETS)
      local id = rawget(tg, "id")
      step.target = { kind = kind, id = whole(id, 1, Plans.MAX_INT) and id or nil, action = word(rawget(tg, "action"), Plans.QUEST_ACTIONS) }
      step.when = cleanWhen(rawget(st, "when"))
      -- A guide of the player's own (only a plan with myGuide): a quest step's name, a step's note, a place's spot and name
      if mine and kind == "place" then
        local m, x, y = rawget(tg, "map"), rawget(tg, "x"), rawget(tg, "y")
        step.target.map = whole(m, 1, Plans.MAX_INT) and m or nil
        step.target.x = whole(x, 0, 10000) and x or nil
        step.target.y = whole(y, 0, 10000) and y or nil
        step.target.name = Plans.Text(rawget(tg, "name"), Plans.MAX_NAME)
        if step.target.name == "" then step.target.name = nil end
      end
      local title, note = mine and Plans.Text(rawget(st, "title"), Plans.MAX_TITLE), mine and Plans.Text(rawget(st, "note"), Plans.MAX_NOTE)
      if title and title ~= "" then step.title = title end
      if note and note ~= "" then step.note = note end
    end
    out[i] = step
  end
  return out
end

-- The least a plan needs to be put on the list at all: a usable id and the header as text of a sane size. A profession plan
-- may leave its steps out; every other kind brings a table of them.
function Plans.Listable(plan)
  if type(plan) ~= "table" then return false end
  local id = rawget(plan, "id")
  if type(id) ~= "string" or #id == 0 or #id > Plans.MAX_ID or not id:match("^[%w][%w%._%-]*$") then return false end
  for _, k in ipairs({ "type", "title", "character", "realm", "flavor", "mode", "keep" }) do
    local v = rawget(plan, k)
    if type(v) ~= "string" or #v > 4 * Plans.MAX_TITLE then return false end
  end
  local steps = rawget(plan, "steps")
  if rawget(plan, "type") == "profession" or rawget(plan, "type") == "farm" then return steps == nil or type(steps) == "table" end
  return type(steps) == "table"
end

-- A copy of a listable plan with nothing in it but what this file reads: the header (text cleaned and cut), the steps (their
-- known fields, numbers checked), and the fields of a guide or profession plan. Everything else in the file is dropped, so
-- nothing unknown is ever saved with the character or shown.
function Plans.Clean(plan)
  if not Plans.Listable(plan) then return nil end
  local function text(k, max) return Plans.Text(rawget(plan, k), max) or "" end
  local out = {
    id = rawget(plan, "id"), type = text("type", 16), title = text("title", Plans.MAX_TITLE), character = text("character", Plans.MAX_NAME),
    realm = text("realm", Plans.MAX_NAME), flavor = text("flavor", 16), mode = text("mode", 16), keep = text("keep", 16),
    home = word(rawget(plan, "home"), Plans.HOMES),
  }
  if out.title == "" then out.title = "Plan" end
  out.steps = cleanSteps(rawget(plan, "steps"), out.type == "leveling" and rawget(plan, "myGuide") ~= nil)
  local class = rawget(plan, "class")
  if type(class) == "string" and #class <= 32 and class:match("^%a+$") then out.class = class end
  local guide = rawget(plan, "guide")
  if out.type == "leveling" and type(guide) == "string" and #guide >= 1 and #guide <= Plans.MAX_GUIDE and guide:match("^[%w][%w%._/%-]*$") then
    out.guide = guide
  end
  -- A guide of the player's own (myGuide = { id, rev, title, base }); a broken one is kept as broken (Judge says so)
  local mg = rawget(plan, "myGuide")
  if out.type == "leveling" and mg ~= nil then
    local m = type(mg) == "table" and mg or {}
    local gid, rev, base = rawget(m, "id"), rawget(m, "rev"), rawget(m, "base")
    local ok = type(gid) == "string" and #gid >= 1 and #gid <= Plans.MAX_ID and gid:match("^[%w][%w%._%-]*$") and whole(rev, 1, Plans.MAX_INT)
    out.myGuide = ok and { id = gid, rev = rev, title = Plans.Text(rawget(m, "title"), Plans.MAX_TITLE) or "",
                           base = whole(base, 0, Plans.MAX_INT) and base or nil } or { broken = true }
  end
  if out.type == "profession" then
    out.profession = Plans.Text(rawget(plan, "profession"), Plans.MAX_NAME)
    out.strategy = word(rawget(plan, "strategy"), Plans.STRATEGIES)
    out.from = word(rawget(plan, "from"), Plans.FROMS)
    local goal = rawget(plan, "goal")
    out.goal = whole(goal, 1, Plans.MAX_GOAL) and goal or nil
  end
  local FP = Panoply.FarmFinder and Panoply.FarmFinder.PlanFarm   -- A farm plan's item, count and source
  if out.type == "farm" and FP then FP.Clean(plan, out) end
  return out
end

-------------------------------------------------------------------------------
-- Saved data
-------------------------------------------------------------------------------
local function store(create)
  local cdb = Panoply.cdb
  if not cdb then return nil end
  if type(cdb.hub) ~= "table" then
    if not create then return nil end
    cdb.hub = { v = 1 }
  end
  local s = cdb.hub
  for _, k in ipairs({ "imported", "plans", "order", "removed", "cleared" }) do
    if type(s[k]) ~= "table" then s[k] = {} end
  end
  return s
end
Plans.Store = store

local function log(list, entry)
  list[#list + 1] = entry
  while #list > Plans.MAX_LOG do table.remove(list, 1) end
end

local function unlist(db, id)
  db.plans[id] = nil
  for i = #db.order, 1, -1 do if db.order[i] == id then table.remove(db.order, i) end end
end

function Plans:Rec(id)
  local db = store(false)
  return db and id and db.plans[id] or nil
end

-- The plan that is the route now (or a paused side trip), or nil.
function Plans:ActiveRec()
  local db = store(false)
  local rec = db and db.active and db.plans[db.active]
  if rec and (rec.status == "active" or rec.status == "paused") then return rec end
  return nil
end

-- Does a sent plan own the route now? The planner's own re-plans, the automatic next stretch and the "no guide
-- for this area" rule all ask this and stand back while it does (Core/Bootstrap.lua, Engine/NoGuide.lua).
function Plans:Holds()
  local rec = self:ActiveRec()
  -- (only the older route planner can be held: where the guide engine runs, written guides are the route and nothing holds it)
  return rec ~= nil and Plans.ROUTE[rec.type] == true and Panoply:OldRouteForTests()
end

function Plans:TakesOn() return not (Panoply.db and Panoply.db.hubTakeOn == false) end

-- The Plans page is in the left list only while a plan of this character waits for Switch,
-- runs, is paused (a side trip on hold) or held (the leveling route under a side trip). Taken, listed, done and replaced plans do not
-- keep it there; search and /panoply plans still reach the page.
Plans.IN_LIST = { waiting = true, active = true, paused = true, held = true }

-- the saved plans, read only: never makes PanoplySuiteCharDB.hub or any table in it (store() would)
local function readPlans()
  local cdb = Panoply.cdb
  local s = cdb and cdb.hub
  if type(s) ~= "table" or type(s.plans) ~= "table" then return nil end
  return s
end

function Plans:InList()
  local s = readPlans()
  if not s then return false end
  for _, rec in pairs(s.plans) do
    if type(rec) == "table" and Plans.IN_LIST[rec.status] then return true end
  end
  return false
end

-- The plans that wait for Switch (status "waiting"), in the page's order (newest first): the "plan waiting" alert (UI/AlertSources.lua).
-- Read only.
function Plans:Waiting()
  local out, seen = {}, {}
  local s = readPlans()
  if not s then return out end
  for _, id in ipairs(type(s.order) == "table" and s.order or {}) do
    local rec = s.plans[id]
    if type(rec) == "table" and rec.status == "waiting" and not seen[id] then out[#out + 1] = rec; seen[id] = true end
  end
  for id, rec in pairs(s.plans) do
    if type(rec) == "table" and rec.status == "waiting" and not seen[id] then out[#out + 1] = rec; seen[id] = true end
  end
  return out
end

-------------------------------------------------------------------------------
-- Who and what a plan is for
-------------------------------------------------------------------------------
local function norm(s) return (tostring(s or ""):lower():gsub("[%s%-']", "")) end

local function myName()
  local me = C.PlayerInfo() or {}
  return type(me.name) == "string" and me.name or "", type(me.realm) == "string" and me.realm or ""
end

-- The spellings of this character's name, without spaces, dashes or apostrophes. On WoW Forever a name carries a surname
-- ("Durgrim Greybeard"), and the game's UnitName hands it over as one value or as two (the first name, then the surname). The
-- companion app has sent plans under the whole name and under the first name alone, so a plan may name the character either
-- way: the name as the game gives it first, the first name and the surname together, and the first name alone. (0.9.9.8 knew
-- only the first: a plan sent for "Durgrim Greybeard" was "for another character" on Durgrim and showed nowhere.)
local function myNames()
  local name = myName()
  local list = { norm(name) }
  local surname
  if type(_G.UnitName) == "function" then
    local ok, _, second = pcall(_G.UnitName, "player")
    if ok then surname = C.Readable(second) end
  end
  if type(surname) == "string" and surname ~= "" then list[#list + 1] = norm(name .. surname) end
  local first = name:match("^(%S+)%s+%S")
  if first then list[#list + 1] = norm(first) end
  return list
end

function Plans.ForMe(plan)
  local _, realm = myName()
  local who, mine = norm(plan.character), false
  if who == "" then return false end
  for _, n in ipairs(myNames()) do
    if n ~= "" and n == who then mine = true break end
  end
  if not mine then return false end
  local want = norm(plan.realm)
  if want == "" or want == norm(realm) then return true end
  local f = _G.GetNormalizedRealmName
  local n = type(f) == "function" and C.pc and C.pc(f) or nil
  return type(n) == "string" and norm(n) == want
end

Plans.FLAVOR_NAME = { era = "Classic", forever = "WoW Forever" }
Plans.TYPE_NAME = { leveling = "Leveling plan", hunt = "Hunt", spec = "Talent plan", auction = "Auction list", places = "Place tour", profession = "Profession plan",
  farm = "Farm plan" }
Plans.MODE_NAME = { ["side-trip"] = "Side trip", replan = "Replan" }
Plans.KEEP_NAME = { saved = "Saved", once = "One-time" }
Plans.STATUS_NAME = { active = "Active", paused = "Paused side trip", held = "Waiting behind a side trip", waiting = "Waiting",
  listed = "Not followed", taken = "Taken on", done = "Done", replaced = "Replaced" }
-- where a plan that was taken on lives now, by kind (the status line of its card)
Plans.TAKEN_NAME = { spec = "On the Class page", profession = "On the Professions page", leveling = "Your guide", farm = "On the Farm page" }
Plans.KIND_NAME = { quest = "quest", place = "place", item = "item", talent = "talent", recipe = "recipe", stop = "stop" }

function Plans.Who(rec)
  local who = tostring(rec.character or "")
  if rec.realm and rec.realm ~= "" then who = who .. " (" .. rec.realm .. ")" end
  return who
end

-------------------------------------------------------------------------------
-- Conditions
-------------------------------------------------------------------------------
-- nil = every condition is one this version knows; else the name of the first it does not
function Plans.UnknownCondition(when)
  if when == nil then return nil end
  if type(when) ~= "table" then return "?" end
  for k, v in pairs(when) do
    if Plans.CONDITIONS[k] ~= type(v) then return tostring(k) end
    if type(v) == "table" and type(v.id) ~= "number" then return tostring(k) end
  end
  return nil
end

-- Does a step's condition hold now? `s` is the engine's state (Panoply.State).
function Plans.When(when, s)
  if type(when) ~= "table" then return true end
  local level = s.level or 1
  if when.minLevel and level < when.minLevel then return false end
  if when.maxLevel and level > when.maxLevel then return false end
  if when.questDone and not s.completed[when.questDone] then return false end
  if when.questNotDone and s.completed[when.questNotDone] then return false end
  if when.haveItem and C.ItemCount(when.haveItem.id) < (when.haveItem.count or 1) then return false end
  if when.lackItem and C.ItemCount(when.lackItem.id) >= (when.lackItem.count or 1) then return false end
  return true
end

-------------------------------------------------------------------------------
-- A leveling plan as the planner's action list
-------------------------------------------------------------------------------
local function compile(plan)
  local QD, P = Panoply.QuestData, Panoply.Planner
  if not (QD and QD.Available and QD:Available()) then
    return nil, "Panoply Suite's quest data is not loaded, so this plan cannot be followed yet.", "wait"
  end
  if #plan.steps == 0 then return nil, "This plan has no steps." end
  if #plan.steps > Plans.MAX_STEPS then return nil, ("This plan has more than %d steps."):format(Plans.MAX_STEPS) end
  local S = Panoply.State
  local pos = S and S.pos
  local actions = {}
  for i, st in ipairs(plan.steps) do
    local tg = type(st) == "table" and st.target
    if type(tg) ~= "table" or not Plans.TARGETS[tg.kind or ""] then return nil, ("Step %d of this plan cannot be read."):format(i) end
    if tg.kind ~= "quest" then
      return nil, ("Step %d is a %s step. This add-on version does not yet follow that kind of step in a leveling plan."):format(i, Plans.KIND_NAME[tg.kind])
    end
    local t = Plans.QUEST_ACTIONS[tg.action or ""]
    if not t or type(tg.id) ~= "number" then return nil, ("Step %d of this plan cannot be read."):format(i) end
    local bad = Plans.UnknownCondition(st.when)
    if bad then return nil, ("Step %d has a condition (%s) this add-on version does not know."):format(i, bad) end
    local q = QD:GetQuest(tg.id)
    if not q then return nil, ("Step %d names a quest (%d) that is not in Panoply Suite's quest data."):format(i, tg.id) end
    local a = { t = t, q = tg.id }
    local spot
    if t == "a" then
      spot = P.Nearest(QD:GiverSpots(q), pos)
      if spot then a.n, a.o, a.i = spot.npc, spot.obj, spot.item end
    elseif t == "t" then
      local ends = {}
      for _, f in ipairs(QD:FinisherSpots(q)) do
        if not (f.npc and QD:NpcFriendly(f.npc) == false) then ends[#ends + 1] = f end
      end
      spot = P.Nearest(ends, pos)
      if spot then a.n, a.o = spot.npc, spot.obj end
    else
      local area = QD:ObjectiveAreas(q)[1]
      spot = area and P.Hotspot(area.spots, pos) or nil
    end
    if spot then a.m, a.x, a.y = spot.map, spot.x, spot.y pos = { map = spot.map, x = spot.x, y = spot.y } end
    actions[#actions + 1] = a
  end
  return actions
end

-- Returns the action list, or nil, why and "wait" when trying again later can help.
function Plans.Compile(plan)
  local ok, actions, why, kind = pcall(compile, plan)
  if not ok then
    Panoply:Debug("plans compile", actions)
    return nil, "This plan could not be turned into steps (a quest record could not be read)."
  end
  return actions, why, kind
end

-- the conditions of a plan by goal ("accept:783"), for the steps the engine built
local function conditions(plan)
  local by, any = {}, false
  for _, st in ipairs(plan.steps or {}) do
    local tg = type(st) == "table" and st.target
    if type(tg) == "table" and tg.kind == "quest" and type(st.when) == "table" and next(st.when) ~= nil then
      by[(Plans.GOAL_OF[tg.action or ""] or "?") .. ":" .. tostring(tg.id)] = st.when
      any = true
    end
  end
  return any and by or nil
end

-- A goal whose condition does not hold is hidden (the engine passes it); the pointer beside it goes with it.
local function attachConditions(plan)
  local by = conditions(plan)
  if not by then return end
  for _, step in ipairs(Panoply.Engine.steps) do
    local real = {}
    for _, g in ipairs(step.goals or {}) do
      if g.questID and Plans.GOAL_OF[g.type or ""] then
        real[#real + 1] = g
        local when = by[g.type .. ":" .. g.questID]
        if when then g.onlyIf = function(s) return Plans.When(when, s) end end
      end
    end
    for _, g in ipairs(step.goals or {}) do
      if g.type == "goto" and g.hint and #real > 0 then
        g.onlyIf = function(s)
          for _, r in ipairs(real) do if not r.onlyIf or r.onlyIf(s) then return true end end
          return false
        end
      end
    end
  end
  Panoply.Engine:FastForward()
end

-------------------------------------------------------------------------------
-- Can this plan be taken on here and now?
-------------------------------------------------------------------------------
-- Returns true (and what Activate needs: a route's actions, a talent plan's points, a guide's id, a profession's choice); or
-- false, why, and "wait" (it can be later) or "no" (never here).
function Plans:Judge(rec)
  local plan = rec.plan
  if type(plan) ~= "table" then return false, "This plan's steps are no longer saved. Send it again.", "no" end
  if not Plans.FLAVOR_NAME[rec.flavor or ""] then return false, "This plan does not say which game it is for.", "no" end
  if rec.flavor ~= C.Flavor() then
    return false, ("This plan is for %s; this game is %s."):format(Plans.FLAVOR_NAME[rec.flavor], Plans.FLAVOR_NAME[C.Flavor()] or "another game"), "no"
  end
  if not Plans.ForMe(rec) then
    if norm(rec.character) == "" then return false, "This plan does not say which character it is for.", "no" end
    return false, ("This plan is for %s."):format(Plans.Who(rec)), "no"
  end
  if not Plans.TYPES[rec.type or ""] then return false, Plans.LINE_NOT_YET, "no" end
  if not (Plans.MODES[rec.mode or ""] and Plans.KEEPS[rec.keep or ""]) then return false, "This plan's header cannot be read.", "no" end
  if rec.type == "spec" then return self:JudgeSpec(rec) end
  if rec.type == "profession" then return self:JudgeProfession(rec) end
  if rec.type == "farm" then
    local FP = Panoply.FarmFinder and Panoply.FarmFinder.PlanFarm
    if not FP then return false, Plans.LINE_NOT_YET, "no" end
    return FP.Judge(rec)
  end
  if not Plans.ROUTE[rec.type] then return false, Plans.LINE_NOT_YET, "no" end
  if plan.myGuide then return self:JudgeMyGuide(rec) end
  if plan.guide then return self:JudgeGuide(rec) end
  -- quest steps: only the older route planner can follow them (Engine/Planner.lua; in the add-on as shipped it builds no route)
  if not Panoply:OldRouteForTests() then
    if Panoply:GuideUnavailable() then return false, Plans.LINE_NO_GUIDE, "wait" end
    return false, Plans.LINE_QUEST_STEPS, "no"
  end
  if Panoply:PlayAlong() then return false, Plans.LINE_ALONG, "wait" end
  local Sy = Panoply.Sync
  if Sy and ((Sy.IsFollower and Sy:IsFollower()) or (Sy.ActivePartner and Sy:ActivePartner() and Sy.Shares and Sy:Shares())) then
    return false, Plans.LINE_PARTNER, "wait"
  end
  if rec.route and rec.route.actions then return true, rec.route.actions end
  local actions, why, kind = Plans.Compile(plan)
  if not actions then return false, why, kind or "no" end
  return true, actions
end

-- A leveling plan that names a written guide: is it one this character can follow? The guide picker's own list answers
-- (Engine/GuidePicker.lua: the guide engine's own fit check). Returns true, the guide's id; or false, why, kind.
function Plans:JudgeGuide(rec)
  local GP = Panoply.GuidePicker
  if not (GP and GP.Available and GP.List and GP.Pick) then return false, Plans.LINE_NOT_YET, "no" end
  if not GP:Available() then return false, Plans.LINE_NO_GUIDE, "wait" end
  local id = rec.plan.guide
  for _, g in ipairs(GP:List()) do
    if g.id == id then return true, id end
  end
  return false, "This plan's guide is not one this character can follow (it is for another race, faction or game version).", "no"
end

-- A guide of the player's own. It is merged into the My guides list when it is read (Plans:MergeMine); following it
-- needs the guide engine. Returns true, the guide's id; or false, why, kind.
function Plans:MergeMine(rec)
  local MG = Panoply.MyGuides
  local plan = rec.plan
  if rec.mineId then return rec.mineId end
  if not (MG and MG.MergeIncoming) then return nil, Plans.LINE_NOT_YET end
  if plan.myGuide.broken then return nil, "This guide of your own cannot be read. Send it again." end
  local ok, gid, how = pcall(MG.MergeIncoming, MG, plan)
  if not ok then Panoply:Debug("plans merge", gid) return nil, "This guide of your own cannot be read. Send it again." end
  if not gid then return nil, how end
  rec.mineId, rec.merged = gid, how
  return gid
end

function Plans:JudgeMyGuide(rec)
  local gid, why = self:MergeMine(rec)
  if not gid then return false, why or Plans.LINE_NOT_YET, "no" end
  local MG = Panoply.MyGuides
  if not MG:Get(gid) then return false, "This guide is no longer on your My guides list.", "no" end
  local PE = Panoply.PanoplyGuideEngine
  if not (PE and PE.Active and PE:Active()) then return false, Plans.LINE_NO_GUIDE, "wait" end
  return true, gid
end

-- A talent plan: its points, checked by the Class page's own rules. Returns true, points; or false, why, kind.
function Plans:JudgeSpec(rec)
  local ST = Panoply.SpecTrainer
  if not (ST and ST.Check and ST.SavePlan and ST.Track and ST.ClassFile) then return false, Plans.LINE_NOT_YET, "no" end
  if Panoply.Modules and Panoply.Modules.IsOn and not Panoply.Modules:IsOn("spectrainer") then
    return false, "The Class page's talent planner is switched off, so this talent plan waits. Switch it on, then press Switch here.", "wait"
  end
  local cls = ST:ClassFile()
  if type(rec.plan.class) == "string" and rec.plan.class ~= "" and rec.plan.class:upper() ~= cls then
    return false, "This talent plan is for another class.", "no"
  end
  local points = {}
  for i, st in ipairs(rec.plan.steps) do
    local tg = type(st) == "table" and st.target
    if type(tg) ~= "table" or tg.kind ~= "talent" or type(tg.id) ~= "number" then
      return false, ("Step %d of this talent plan is not a talent."):format(i), "no"
    end
    points[#points + 1] = tg.id
  end
  if #points == 0 then return false, "This talent plan has no points.", "no" end
  if ST.DataMatchesGame and not ST:DataMatchesGame(cls) then
    return false, "Your game's talents differ from Panoply Suite's talent data, so this plan cannot be checked.", "no"
  end
  local ok, err, at = ST:Check(cls, points)   -- (the reason is the Class page's own sentence, never one from the file)
  if not ok then return false, ("Point %d: %s"):format(at or 0, tostring(err)), "no" end
  return true, points
end

-- A profession plan: the profession must be one Panoply Suite plans, and the choice one of the Professions page's own.
-- Returns true, { name, value, goal }; or false, why, kind.
-- (each profession has one plan now, the published one: the page's choice is only where it starts. A sent plan still carries a
-- strategy, "cheapest" or "fastest"; it is read and checked as before, and nothing follows it.)
function Plans.ChoiceValue(strategy, from)
  return from
end
function Plans:JudgeProfession(rec)
  local PP, PD, plan = Panoply.ProfPlans, Panoply.ProfData, rec.plan
  if not (PP and PP.SetChoice and PP.Get and type(PD) == "table" and type(PD.ORDER) == "table") then return false, Plans.LINE_NOT_YET, "no" end
  if not (type(plan.profession) == "string" and plan.strategy and plan.from and plan.goal) then
    return false, "This profession plan cannot be read (it needs a profession, a strategy, a starting point and a goal).", "no"
  end
  local name
  local want = plan.profession:lower()
  for _, n in ipairs(PD.ORDER) do if type(n) == "string" and n:lower() == want then name = n end end
  if not name then return false, "This plan names a profession Panoply Suite does not plan.", "no" end
  local value = Plans.ChoiceValue(plan.strategy, plan.from)
  local known = false
  for _, c in ipairs(PP.CHOICES or {}) do if c.value == value then known = true end end
  if not known then return false, Plans.LINE_NOT_YET, "no" end
  return true, { name = name, value = value, goal = plan.goal }
end

-------------------------------------------------------------------------------
-- Putting a route in the engine
-------------------------------------------------------------------------------
-- The step the route is at: the engine's when the route is in the engine, else the saved one (at login the plans are read
-- before the route is put back).
local function routeStep()
  local E, saved = Panoply.Engine, Panoply.cdb and Panoply.cdb.plan
  if saved and saved.actions and Panoply.Planner.actions == saved.actions and #E.steps > 0 then return E.index end
  return Panoply.cdb and Panoply.cdb.stepIndex or 1
end

-- The plan's actions through Planner:Adopt (which saves them as PanoplySuiteCharDB.plan, as for every route), marked as this
-- plan's. Returns whether the planner took them.
local function adopt(self, rec, actions, keepIndex, index)
  local P = Panoply.Planner
  if P.job then P.job = nil if P.driver then P.driver:Hide() end end   -- a plan still being built must not land on top of this one
  if keepIndex then Panoply.Engine.index = index or 1 end
  self.adopting = true
  local ok, err = pcall(P.Adopt, P, actions, rec.title, "hub", keepIndex)
  self.adopting = nil
  if not ok then Panoply:Debug("plans adopt", err) return false end
  local saved = Panoply.cdb and Panoply.cdb.plan
  if not (saved and saved.source == "hub" and saved.actions == actions) then return false end
  saved.hub = rec.id
  attachConditions(rec.plan)
  Panoply.cdb.stepIndex = Panoply.Engine.index
  rec.step, rec.steps = Panoply.Engine.index, #Panoply.Engine.steps
  return true
end

local function finish(self, db, rec, how)
  local now = wall()
  rec.result = { how = how, at = now, step = rec.step, steps = rec.steps }
  rec.status = how == "replaced" and "replaced" or "done"
  rec.ended, rec.route, rec.reason = now, nil, nil
  if db.active == rec.id then db.active = nil end
  if rec.keep == "once" then
    -- a one-time plan leaves the list once it is finished or replaced; what happened to it stays saved for the companion app to read
    log(db.cleared, { id = rec.id, title = rec.title, type = rec.type, mode = rec.mode, why = how, at = now, result = rec.result })
    unlist(db, rec.id)
  end
  Panoply:Fire("PLANS_CHANGED")
end

-- The route as it was before the side trip. The saved place goes back into PanoplySuiteCharDB.plan and the ordinary login
-- path puts it in the engine (a planner route at its step, a written guide from the character's own progress, a fresh plan
-- when there was none), so a place that cannot come back here (playing along, no guide for this area) stays saved.
local function restorePlace(self, db)
  local place = db.place
  db.place = nil
  local back = place and place.hub and db.plans[place.hub]
  if back and back.status == "held" then
    back.status, db.active = "active", back.id
  else
    back = nil
  end
  if Panoply.cdb then
    Panoply.cdb.plan = place and place.plan or nil
    Panoply.cdb.stepIndex = place and place.stepIndex or 1
  end
  if not back then
    local P = Panoply.Planner
    P.actions, P.hash, P.planSet = {}, nil, {}
  end
  self.restoring = true
  local ok, err = pcall(Panoply.RestoreOrPlan)
  self.restoring = nil
  if not ok then Panoply:Debug("plans restore", err) end
  if not back and Panoply.CheckReplan then Panoply:CheckReplan("moved") end   -- the planner's own check that the old route still fits
  Panoply:Fire("PLANS_CHANGED")
end

-- Make plan `id` the route. opts.confirmed: the player said yes to a replan. Returns true; or false and why; or "ask" when a
-- replan would drop a route in progress and the player has not said yes.
function Plans:Activate(id, opts)
  opts = opts or {}
  local db = store(true)
  local rec = db and db.plans[id]
  if not rec then return false, "That plan is not on the list." end
  local cur = self:ActiveRec()
  if cur and cur.id == id and cur.status == "active" then return true end
  local ok, got, kind = self:Judge(rec)
  if not ok then
    if rec.status ~= "paused" and rec.status ~= "held" then rec.status = (kind == "wait") and "waiting" or "listed" end
    rec.reason = got
    Panoply:Fire("PLANS_CHANGED")
    return false, got
  end
  if rec.type == "spec" then
    -- the talents become a plan of the character's own on the Class page, followed there. Saving and following a plan never
    -- spends a point: the player presses the talents themselves.
    local ST = Panoply.SpecTrainer
    local key = "hub-" .. rec.id
    ST:SavePlan({ key = key, name = rec.title, class = ST:ClassFile(), points = got })
    ST:Track(key)
    rec.status, rec.reason, rec.started = "taken", nil, wall()
    Panoply:Fire("PLANS_CHANGED")
    return true
  end
  if rec.type == "farm" then   -- the goal is saved and the farm guide opens (Modules/FarmFinder/PlanFarm.lua)
    Panoply.FarmFinder.PlanFarm.Activate(rec, got)
    rec.started = wall()
    Panoply:Fire("PLANS_CHANGED")
    return true
  end
  if rec.type == "profession" then
    -- the Professions page's own plan for that profession is set, as its dropdown would set it; nothing is crafted or bought
    local PP = Panoply.ProfPlans
    PP:SetChoice(got.name, got.value)
    if PP.SetGoal then PP:SetGoal(got.name, got.goal) end
    if PP.SetPinFromPlan then PP:SetPinFromPlan(got.name, rec.plan) end   -- A trainer or vendor picked on the plan's list
    rec.status, rec.started = "taken", wall()
    rec.reason = (not Plans.HasProfession(got.name))
      and ("This character does not have %s yet. The plan is kept for when it does."):format(got.name) or nil
    Panoply:Fire("PLANS_CHANGED")
    return true
  end
  if rec.plan.myGuide then
    -- A guide of the player's own, followed on the guide engine (in combat it waits for the fight to end)
    local UR = Panoply.UserRoute
    local followed, why = UR:FollowMine(got)
    if followed ~= true then
      rec.status, rec.reason = "waiting", why or "That guide could not be opened."
      Panoply:Fire("PLANS_CHANGED")
      return false, rec.reason
    end
    rec.status, rec.started = "taken", wall()
    rec.reason = why == "after_combat" and Plans.LINE_MINE_COMBAT or nil
    Panoply:Fire("PLANS_CHANGED")
    return true
  end
  if rec.plan.guide then
    -- the written guide becomes the character's guide, through the guide picker (in combat it waits for the fight to end)
    local GP = Panoply.GuidePicker
    local picked, why = GP:Pick(got)
    if picked ~= true then
      rec.status, rec.reason = "waiting", why or "That guide could not be opened."
      Panoply:Fire("PLANS_CHANGED")
      return false, rec.reason
    end
    rec.status, rec.started = "taken", wall()
    rec.reason = why == "after_combat" and Plans.LINE_GUIDE_COMBAT or nil
    Panoply:Fire("PLANS_CHANGED")
    return true
  end
  if rec.mode == "replan" and not opts.confirmed and self:HasProgress() then return "ask" end
  local now = wall()
  local E = Panoply.Engine
  local resume = rec.route                                   -- a held side trip goes on at its own step
  if db.place and db.place.hub == id then                    -- the leveling route under a side trip comes back at its step
    resume = { actions = db.place.plan and db.place.plan.actions, step = db.place.stepIndex }
  end
  if rec.mode == "side-trip" then
    if cur and cur.mode == "side-trip" then
      -- one side trip gives way to another: it is held with its step, and the place already saved stays the place
      if cur.status == "active" then
        cur.route = { actions = Panoply.cdb.plan and Panoply.cdb.plan.actions, step = routeStep() }
        cur.step = cur.route.step
        cur.status = "paused"
      end
    elseif cur then
      -- a sent plan is the leveling route: it is the place to come back to
      db.place = { hub = cur.id, plan = Panoply.cdb.plan, stepIndex = routeStep(), title = cur.title, step = routeStep(), steps = cur.steps, at = now }
      cur.status = "held"
    elseif not db.place then
      local saved = Panoply.cdb.plan
      db.place = { plan = saved, stepIndex = routeStep(), title = saved and saved.title or nil,
        step = (saved and #E.steps > 0) and E.index or nil, steps = (saved and #E.steps > 0) and #E.steps or nil, at = now }
    end
  else
    -- a replan: what was the route goes, with its progress and with any place a side trip had saved
    if cur then finish(self, db, cur, "replaced") end
    if db.place then
      local under = db.place.hub and db.place.hub ~= id and db.plans[db.place.hub]
      if under then finish(self, db, under, "replaced") end
      db.place = nil
    end
  end
  db.active = id
  rec.status, rec.reason, rec.started, rec.ended, rec.result = "active", nil, now, nil, nil
  local taken
  if resume and resume.actions then taken = adopt(self, rec, resume.actions, true, resume.step)
  else taken = adopt(self, rec, got, false) end
  rec.route = nil
  if not taken then
    -- the planner did not take it (it never should refuse here): nothing is half done
    db.active = nil
    rec.status, rec.reason = "waiting", "Panoply Suite could not put this plan in the guide just now. Press Switch to try again."
    if rec.mode == "side-trip" then restorePlace(self, db) end
    Panoply:Fire("PLANS_CHANGED")
    return false, rec.reason
  end
  Panoply:Fire("PLANS_CHANGED")
  return true
end

-- Is there a route in progress that a replan would drop?
function Plans:HasProgress()
  if self:ActiveRec() then return true end
  local db = store(false)
  if db and db.place then return true end
  local saved = Panoply.cdb and Panoply.cdb.plan
  return saved ~= nil and #Panoply.Engine.steps > 0
end

-------------------------------------------------------------------------------
-- The controls of the Plans page
-------------------------------------------------------------------------------
-- Switch: take a listed plan on. Returns true, false + why, or "ask" (a replan of a route: UI/Plans.lua asks first).
function Plans:Switch(id, confirmed)
  return self:Activate(id, { confirmed = confirmed })
end

-- Pause: hold the active side trip where it is. The guide shows nothing until Continue or Resume; the leveling place stays saved.
function Plans:Pause()
  local rec = self:ActiveRec()
  if not (rec and rec.status == "active" and rec.mode == "side-trip") then return false end
  local E, P = Panoply.Engine, Panoply.Planner
  rec.route = { actions = Panoply.cdb.plan and Panoply.cdb.plan.actions, step = E.index }
  rec.step, rec.steps = E.index, #E.steps
  rec.status = "paused"
  Panoply.cdb.plan, Panoply.cdb.stepIndex = nil, 1
  P.actions, P.hash, P.planSet = {}, nil, {}
  E.detour, E.travel = nil, nil
  E:SetSteps({}, "Side trip paused")
  Panoply:Fire("PLANS_CHANGED")
  return true
end

-- Continue: the paused side trip goes on at its step.
function Plans:Continue()
  local rec = self:ActiveRec()
  if not (rec and rec.status == "paused" and rec.route and rec.route.actions) then return false end
  local ok, why = self:Judge(rec)
  if not ok then rec.reason = why Panoply:Fire("PLANS_CHANGED") return false, why end
  rec.status, rec.reason = "active", nil
  local taken = adopt(self, rec, rec.route.actions, true, rec.route.step)
  if not taken then rec.status = "paused" return false end
  rec.route = nil
  Panoply:Fire("PLANS_CHANGED")
  return true
end

-- Resume: back to the saved leveling place. A side trip that is not finished stays on the list as a paused side trip, with
-- its step; one that is finished is done (Plans:OnPlanFinished does that by itself).
function Plans:Resume()
  local db = store(false)
  local rec = self:ActiveRec()
  if not (db and rec and rec.mode == "side-trip") then return false end
  if rec.status == "active" then
    rec.route = { actions = Panoply.cdb.plan and Panoply.cdb.plan.actions, step = Panoply.Engine.index }
    rec.step, rec.steps = Panoply.Engine.index, #Panoply.Engine.steps
  end
  rec.status = "paused"
  rec.result = { how = "resumed", at = wall(), step = rec.step, steps = rec.steps }
  db.active = nil
  restorePlace(self, db)
  return true
end

-- Save this plan: a one-time plan becomes a saved one.
function Plans:Save(id)
  local rec = self:Rec(id)
  if not rec then return false end
  rec.keep, rec.keptAt = "saved", wall()
  Panoply:Fire("PLANS_CHANGED")
  return true
end

-- Remove: take a plan off the list. The route it was goes with it: a side trip gives the leveling place back, a replan makes
-- room for an ordinary fresh route.
function Plans:Remove(id)
  local db = store(false)
  local rec = db and db.plans[id]
  if not rec then return false end
  local wasActive = db.active == id and (rec.status == "active" or rec.status == "paused")
  local under = db.place and db.place.hub == id
  log(db.removed, { id = rec.id, title = rec.title, type = rec.type, mode = rec.mode, status = rec.status, at = wall() })
  unlist(db, id)
  if under then db.place.hub, db.place.plan, db.place.stepIndex, db.place.step, db.place.steps, db.place.title = nil, nil, 1, nil, nil, nil end
  if wasActive then
    db.active = nil
    if rec.mode ~= "side-trip" then Panoply.cdb.plan, Panoply.cdb.stepIndex, db.place = nil, 1, nil end
    restorePlace(self, db)
  end
  Panoply:Fire("PLANS_CHANGED")
  return true
end

-- Where a plan runs: the page (and window) it belongs to. Returns the home that was opened.
function Plans:OpenHome(id)
  local rec = type(id) == "table" and id or self:Rec(id)
  local home = rec and ((Plans.HOMES[rec.home or ""] and rec.home) or Plans.HOME_OF[rec.type or ""]) or "guide"
  local M, CP = Panoply.Menu, Panoply.ClassPages
  if home == "classspec" then
    -- the Class page, on its Talents tab (Modules/ClassPages)
    if CP and CP.Open then CP:Open(nil, "talents") else M:Open("class") end
  elseif home == "professions" then M:Open("professions")
  elseif home == "farm" then
    local FP = Panoply.FarmFinder and Panoply.FarmFinder.PlanFarm
    if FP then FP.OpenHome(rec) else M:Open("farm") end
  elseif home == "auctions" then
    M:Open("auctions")
    local Pn = Panoply.Auctions and Panoply.Auctions.Panel
    if Pn and Pn.tabs and Pn.tabs.shopping then
      Pn.current = "shopping"
      if Pn.frame and Pn.frame:IsShown() then Pn:Select("shopping") end
    end
  elseif home == "pet" then
    -- the hunter's pet is the Pet tab of the Class page (a class without a pet gets the page's first tab)
    if CP and CP.Open then CP:Open(nil, "pet") else M:Open("class") end
  elseif home == "goto" then
    local N = Panoply.Map and Panoply.Map.Navigate
    if N and N.Create and N.Toggle and Panoply.Modules and Panoply.Modules:IsOn("map") then
      local f = N:Create()
      if not f:IsShown() then N:Toggle() end
    else M:Open("map") end
  else
    home = "guide"
    M:Open("guide")
    if Panoply.UI and Panoply.UI.Show and not Panoply:PlayAlong() then Panoply.UI:Show() end
  end
  return home
end
Plans.HOME_LABEL = { guide = "Open the Guide", classspec = "Open the Class page", professions = "Open Professions", ["goto"] = "Open Go to",
  auctions = "Open Auctions", pet = "Open the Pet tab", farm = "Open Farm" }
function Plans.HomeOf(rec) return (Plans.HOMES[rec.home or ""] and rec.home) or Plans.HOME_OF[rec.type or ""] or "guide" end

-- Reload: the game's own reload, which is what reads the plans add-on again. Never in combat.
function Plans:CanReload() return not C.InCombat() end
function Plans:Reload()
  if C.InCombat() then return false, Plans.LINE_COMBAT end
  local f = _G.ReloadUI
  if type(f) ~= "function" then f = _G.C_UI and _G.C_UI.Reload end
  if type(f) ~= "function" then return false, "Type /reload to read the plans again." end
  f()
  return true
end

-------------------------------------------------------------------------------
-- Reading the plans add-on (at login and after a reload)
-------------------------------------------------------------------------------
local function trim(db)
  -- the list stays short (Plans.MAX_LISTED): the oldest plans that need nothing more go first: finished, replaced, not followed
  -- here, or taken on where they belong (the guide, the Class page, the Professions page keep what was taken on); then, if
  -- the list is still too long, the oldest that still wait. A route that is active, paused or held is never dropped. Their
  -- ids stay in `imported`, so none of them is taken on again.
  for _, drop in ipairs({ { done = true, replaced = true, listed = true, taken = true }, { waiting = true } }) do
    for i = #db.order, 1, -1 do
      if #db.order <= Plans.MAX_LISTED then return end
      local rec = db.plans[db.order[i]]
      if not rec or drop[rec.status or ""] then
        if rec then log(db.cleared, { id = rec.id, title = rec.title, type = rec.type, mode = rec.mode, why = "old", at = wall() }) end
        unlist(db, db.order[i])
      end
    end
  end
end

-- Does this character have the profession (learned, or chosen in setup)? Asked through the Professions engine's own calls.
function Plans.HasProfession(name)
  local P, G = Panoply.Professions, Panoply.ProfGuide
  if P and P.CurrentSkill then
    local ok, rank = pcall(P.CurrentSkill, P, name)
    if ok and type(rank) == "number" and rank > 0 then return true end
  end
  if G and G.Chosen then
    local ok, list = pcall(G.Chosen, G)
    for _, n in ipairs(ok and type(list) == "table" and list or {}) do if n == name then return true end end
  end
  return false
end

-- one line of chat for a plan that was just taken on (the words are ours; the title was cleaned when it was read)
local function tookLine(rec)
  if rec.type == "spec" then
    return ("Talent plan taken on: %s. It is your plan on the Class page now; no talent point was spent."):format(rec.title)
  elseif rec.type == "farm" and Panoply.FarmFinder and Panoply.FarmFinder.PlanFarm then
    return Panoply.FarmFinder.PlanFarm.TookLine(rec)
  elseif rec.type == "profession" then
    local p = rec.plan
    -- (the plan's "cheapest" or "fastest" is not said: each profession has one plan now, the published one)
    return ("Profession plan taken on: %s. %s is set to %s on the Professions page. Its goal, %d, is kept with it."):format(rec.title,
      tostring(p.profession), Plans.FROMS[p.from] or "", p.goal or 0)
  elseif rec.plan and rec.plan.myGuide then
    local MG = Panoply.MyGuides
    local g = MG and rec.mineId and MG:Get(rec.mineId)
    local name = g and g.title or rec.title
    if rec.reason == Plans.LINE_MINE_COMBAT then
      return ("Your guide from the companion app is on your My guides list: %s. It is followed when the fight is over."):format(name)
    end
    return ("Your guide from the companion app is on your My guides list and followed now: %s."):format(name)
  elseif rec.plan and rec.plan.guide then
    local GP = Panoply.GuidePicker
    local name = GP and GP.Title and GP:Title(rec.plan.guide)
    if rec.reason == Plans.LINE_GUIDE_COMBAT then
      return ("Leveling plan taken on: %s. Your guide becomes %s when the fight is over."):format(rec.title, name or "the one it names")
    end
    return ("Leveling plan taken on: %s. Your guide is now %s."):format(rec.title, name or "the one it names")
  end
  return ("Plan taken on: %s (%s). /panoply plans shows it."):format(rec.title, rec.mode == "side-trip"
    and "a side trip; your leveling place is saved" or "it replaces your route")
end

-- The read itself (Plans:Read runs it under pcall). Lists every plan not seen before and takes on what it can: the first new
-- guide or route, every new talent plan and every new profession plan. Returns the number of new plans.
local function read(self, db, file)
  local now = wall()
  local ok, why, kind = Plans.Check(file)
  if not ok then
    self.fileState = { ok = false, why = why, kind = kind }
    if kind ~= "none" then Panoply:Print(why) end
    return 0
  end
  local list = rawget(file, "plans")
  local stamp = Plans.Text(rawget(file, "stamp"), Plans.MAX_STAMP)
  if stamp == "" then stamp = nil end
  local fresh = {}
  local seen = 0
  for i = 1, Plans.MAX_PLANS do
    local plan = Plans.Clean(rawget(list, i))
    if rawget(list, i) == nil then break end
    if plan then
      seen = seen + 1
      if not db.imported[plan.id] then
        db.imported[plan.id] = now
        local rec = { id = plan.id, type = plan.type, title = plan.title, character = plan.character, realm = plan.realm, flavor = plan.flavor,
          mode = plan.mode, keep = Plans.KEEPS[plan.keep] and plan.keep or "once", home = plan.home,
          received = now, stamp = stamp, status = "waiting", plan = plan }
        db.plans[rec.id] = rec
        fresh[#fresh + 1] = rec
        table.insert(db.order, #fresh, rec.id)   -- the newest send first, and inside one send the order it was sent in
      end
    end
  end
  db.file = { stamp = stamp, at = now, plans = seen, new = #fresh }
  self.fileState = { ok = true, plans = seen, new = #fresh, stamp = stamp }
  -- top priority: the first new guide or route in the file is taken on; the others of the same send wait for Switch
  local routed = false
  for _, rec in ipairs(fresh) do
    local can, got, k = self:Judge(rec)
    local leads = rec.type == "leveling"          -- a guide or a route: one at a time
    local GP = Panoply.GuidePicker
    local partner = leads and rec.plan.guide and GP and GP.Following and GP:Following() or nil
    if not can then
      rec.status, rec.reason = (k == "wait") and "waiting" or "listed", got
      -- (a plan for another character or the other game is only listed: this character's chat says nothing about it)
      if rec.flavor == C.Flavor() and Plans.ForMe(rec) then
        Panoply:Print(("A new plan is on the Plans page and was not taken on: %s. %s"):format(rec.title, got))
      end
    elseif not self:TakesOn() then
      rec.reason = Plans.LINE_HELD
      if rec.plan.myGuide then
        -- A guide of the player's own is on the My guides list already; following it is the player's call
        rec.reason = Plans.LINE_MINE_READY
        local MG = Panoply.MyGuides
        local g = MG and rec.mineId and MG:Get(rec.mineId)
        Panoply:Print(("A guide of your own came from the companion app: %s. It is on your My guides list; press Follow to follow it."):format(g and g.title or rec.title))
      end
    elseif leads and routed then
      rec.reason = Plans.LINE_BEHIND
    elseif partner then
      -- taking this guide on would end following a partner: that is the player's call, not a file's
      rec.reason = Plans.LINE_FOLLOWING:format(partner)
      Panoply:Print(("A new plan is waiting on the Plans page: %s. %s"):format(rec.title, rec.reason))
    else
      local res, err = self:Activate(rec.id, { confirmed = true })
      if res == true then
        if leads then routed = true end
        Panoply:Print(tookLine(rec))
      else
        Panoply:Print(("A new plan is waiting on the Plans page: %s. %s"):format(rec.title, tostring(err or "")))
      end
    end
  end
  trim(db)
  if #fresh > 0 then Panoply:Fire("PLANS_CHANGED") end
  return #fresh
end

-- Reads PanoplySuitePlans (see `read` above). The file is untrusted data: the whole read runs under pcall, so whatever is in
-- it, the add-on goes on; a read that failed says so once and takes nothing. `file` is for the tests; the game reads the global.
function Plans:Read(file)
  local db = store(true)
  if not db then return 0 end
  if file == nil then file = rawget(_G, Plans.GLOBAL) end
  self.readDone = true
  local ok, n = pcall(read, self, db, file)
  if not ok then
    Panoply:Debug("plans read", n)
    self.fileState = { ok = false, why = Plans.LINE_BROKEN, kind = "broken" }
    Panoply:Print(Plans.LINE_BROKEN)
    return 0
  end
  return n
end

-- Plans that were not taken on are looked at again: one that can be followed now waits for Switch, one that cannot says why.
-- quick: only the reasons that change while you play (playing along, a partner's shared route), without building any steps.
function Plans:Rejudge(quick)
  local db = store(false)
  if not db then return end
  for _, id in ipairs(db.order) do
    local rec = db.plans[id]
    if rec and (rec.status == "waiting" or rec.status == "listed") then
      local passing = rec.reason == Plans.LINE_ALONG or rec.reason == Plans.LINE_PARTNER
      if not quick or passing then
        local ok, why, kind = self:Judge(rec)
        if ok then
          rec.status = "waiting"
          if rec.reason ~= Plans.LINE_BEHIND and rec.reason ~= Plans.LINE_HELD then rec.reason = rec.plan and rec.plan.myGuide and Plans.LINE_MINE_READY or Plans.LINE_READY end
        else
          rec.status, rec.reason = (kind == "wait") and "waiting" or "listed", why
        end
      end
    end
  end
end

-- Called by the route restore (Core/Bootstrap.lua restoreOrPlan) before anything else decides the route: the plans add-on
-- is read once per login, and a sent plan that is the route comes back as it was. Returns true when one holds the route.
function Plans:AtRestore()
  if not Panoply.cdb then return false end
  if not self.readDone then
    self:Rejudge()   -- plans left from earlier sessions: what could not be followed then may be followable now, and the other way round
    self:Read()
  end
  local db = store(false)
  local rec = self:ActiveRec()
  if not (db and rec and Plans.ROUTE[rec.type]) then return false end
  if Panoply:PlayAlong() then return false end   -- the guide is off: the plan and its place stay saved for switching back
  local E, P = Panoply.Engine, Panoply.Planner
  if not Panoply:OldRouteForTests() then
    -- a route of quest steps that an older version left as the route: the guide engine follows written guides, so it no
    -- longer holds anything. It stays on the list as Replaced; the saved route under it goes back where it was saved.
    finish(self, db, rec, "replaced")
    if db.place then
      Panoply.cdb.plan, Panoply.cdb.stepIndex = db.place.plan, db.place.stepIndex or 1
      db.place = nil
    end
    return false
  end
  if rec.status == "paused" then
    P.actions, P.hash, P.planSet = {}, nil, {}
    E.detour, E.travel = nil, nil
    E:SetSteps({}, "Side trip paused")
    return true
  end
  local saved = Panoply.cdb.plan
  if saved and saved.source == "hub" and saved.hub == rec.id and type(saved.actions) == "table" and #saved.actions > 0 then
    if #E.steps > 0 and P.actions == saved.actions then return true end   -- it is in the engine already (taken on in this read)
    if adopt(self, rec, saved.actions, true, Panoply.cdb.stepIndex) then return true end
  end
  -- its saved route is gone (/panoply reset, or another route was saved over it): it no longer holds the route
  finish(self, db, rec, "replaced")
  if db.place then
    Panoply.cdb.plan, Panoply.cdb.stepIndex = db.place.plan, db.place.stepIndex or 1
    db.place = nil
  end
  return false
end

-------------------------------------------------------------------------------
-- Following the route
-------------------------------------------------------------------------------
local function note()
  local rec = Plans:ActiveRec()
  if not (rec and rec.status == "active" and Plans.ROUTE[rec.type]) or Panoply:PlayAlong() then return end
  local saved = Panoply.cdb and Panoply.cdb.plan
  if not (saved and saved.source == "hub" and saved.hub == rec.id) then return end
  rec.step, rec.steps = Panoply.Engine.index, #Panoply.Engine.steps
  Panoply:Fire("PLANS_CHANGED")
end
Panoply:Listen("STEP_CHANGED", note)

-- Another route was taken on (Replan now, a new levelling style, a partner's route): the sent plan is replaced, and a
-- place a side trip had saved is dropped with it.
Panoply:Listen("PLAN_ADOPTED", function(source)
  if source == "hub" or Plans.adopting or Plans.restoring then return end
  local db = store(false)
  local rec = Plans:ActiveRec()
  if not (db and rec and Plans.ROUTE[rec.type]) then return end
  finish(Plans, db, rec, "replaced")
  if db.place then
    local under = db.place.hub and db.plans[db.place.hub]
    if under then finish(Plans, db, under, "replaced") end
    db.place = nil
  end
end)

-- The route ran out. Called by Core/Bootstrap.lua's PLAN_FINISHED listener before it plans the next stretch. A finished side
-- trip puts the leveling place back (returns true: nothing more to plan); a finished replan is done and the ordinary next
-- stretch follows (returns false).
function Plans:OnPlanFinished()
  local db = store(false)
  local rec = self:ActiveRec()
  if not (db and rec and rec.status == "active" and Plans.ROUTE[rec.type]) or Panoply:PlayAlong() then return false end
  local saved = Panoply.cdb and Panoply.cdb.plan
  if not (saved and saved.source == "hub" and saved.hub == rec.id) then return false end
  rec.step, rec.steps = #Panoply.Engine.steps, #Panoply.Engine.steps
  local trip = rec.mode == "side-trip"
  local title = rec.title
  finish(self, db, rec, "finished")
  if trip then
    Panoply:Print(("Side trip finished: %s. Back to your leveling place."):format(title))
    restorePlace(self, db)
    return true
  end
  Panoply:Print(("Plan finished: %s."):format(title))
  return false
end

-------------------------------------------------------------------------------
-- What the Plans page shows (plain data: also read by the tests)
-------------------------------------------------------------------------------
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
function Plans.DateText(t)
  local d = type(t) == "number" and _G.date and _G.date("*t", t)
  if type(d) ~= "table" then return "" end
  return ("%d %s, %02d:%02d"):format(d.day, MONTHS[d.month] or "", d.hour, d.min)
end

function Plans:RecView(rec)
  local active = self:ActiveRec()
  local v = { id = rec.id, rec = rec, title = rec.title, type = Plans.TYPE_NAME[rec.type] or "Plan", who = Plans.Who(rec),
    mode = Plans.MODE_NAME[rec.mode] or "", keep = Plans.KEEP_NAME[rec.keep] or "", received = Plans.DateText(rec.received),
    status = Plans.STATUS_NAME[rec.status] or "", reason = rec.reason, home = Plans.HomeOf(rec),
    isActive = active ~= nil and active.id == rec.id }
  v.homeLabel = Plans.HOME_LABEL[v.home]
  if rec.steps and rec.steps > 0 and Plans.ROUTE[rec.type] and rec.status ~= "waiting" and rec.status ~= "listed" then
    local at = math.min(rec.step or 1, rec.steps)
    if rec.status == "done" then v.progress, v.fraction = ("All %d steps done"):format(rec.steps), 1
    else v.progress, v.fraction = ("Step %d of %d"):format(at, rec.steps), (at - 1) / rec.steps end
  end
  -- side trip / replan is a word about routes only; a guide, a talent plan and a profession plan have no such thing
  local plan = type(rec.plan) == "table" and rec.plan or {}
  local guide = rec.type == "leveling" and plan.guide or nil
  local mine = rec.type == "leveling" and plan.myGuide or nil       -- A guide of the player's own
  local routeKind = Plans.ROUTE[rec.type] and not guide and not mine
  local kind = routeKind and v.mode ~= "" and (v.mode .. ". ") or ""
  v.line = ("%s for %s. %s%s. Received %s."):format(v.type, v.who, kind, v.keep, v.received)
  -- what the plan asks for, in our own words
  if rec.type == "profession" and plan.profession and plan.strategy and plan.from and plan.goal then
    v.detail = ("%s: %s, goal %d."):format(plan.profession, Plans.FROMS[plan.from] or "", plan.goal)
  elseif guide then
    local GP = Panoply.GuidePicker
    local name = GP and GP.Title and GP:Title(guide)
    if name then v.detail = ("Guide: %s."):format(name) end
    v.guideCurrent = GP and GP.Current and GP:Current() == guide or false
  elseif rec.type == "farm" and Panoply.FarmFinder and Panoply.FarmFinder.PlanFarm then
    v.detail = Panoply.FarmFinder.PlanFarm.Detail(plan)
  elseif mine then
    local n = #(plan.steps or {})
    v.detail = (n == 1 and "A guide of your own: 1 step." or ("A guide of your own: %d steps."):format(n)) .. " It is on your My guides list."
    local MG = Panoply.MyGuides
    v.mineCurrent = MG and rec.mineId ~= nil and MG:FollowedId() == rec.mineId or false
  elseif rec.type == "spec" and #(plan.steps or {}) > 0 then
    v.detail = #plan.steps == 1 and "1 talent point." or ("%d talent points."):format(#plan.steps)
  end
  if rec.status == "taken" then
    v.status = Plans.TAKEN_NAME[rec.type] or v.status
    if guide and not v.guideCurrent then v.status = "Taken on; you follow another guide now" end
    if mine and not v.mineCurrent then v.status = "On your My guides list" end
  end
  v.statusLine = "Status: " .. v.status .. (v.progress and (". " .. v.progress) or "") .. "."
  -- what the buttons may do
  v.canSave = rec.keep == "once"
  v.canPause = v.isActive and rec.status == "active" and rec.mode == "side-trip"
  v.canContinue = v.isActive and rec.status == "paused"
  v.canSwitch = not v.isActive and rec.status ~= "held" and rec.status ~= "taken" and rec.status ~= "listed"
  v.switchLabel = (rec.status == "done" or rec.status == "replaced") and "Start again" or (rec.status == "paused" and "Continue" or "Switch")
  if guide and rec.status == "taken" and not v.guideCurrent then v.canSwitch, v.switchLabel = true, "Follow again" end
  if mine then
    if v.switchLabel == "Switch" then v.switchLabel = "Follow" end
    if rec.status == "taken" and not v.mineCurrent then v.canSwitch, v.switchLabel = true, "Follow again" end
  end
  return v
end

function Plans:FileLine()
  local st = self.fileState
  local db = store(false)
  if st and not st.ok then return st.why end
  local f = (st and st.ok and st) or (db and db.file)
  if not f then return Plans.LINE_NO_ADDON end
  local n = f.plans or 0
  local line = n == 1 and "1 plan in the plan file" or ("%d plans in the plan file"):format(n)
  if f.stamp then
    local d, t = f.stamp:match("^(%d+%-%d+%-%d+)_(%d+%-%d+)")
    if d then line = line .. (", written %s at %s"):format(d, (t:gsub("%-", ":"))) end
  end
  return line .. "."
end

-- A sent plan whose saved route is gone (/panoply reset) no longer holds the route.
function Plans:Reconcile()
  local db = store(false)
  local rec = self:ActiveRec()
  if not (db and rec and rec.status == "active" and Plans.ROUTE[rec.type]) or Panoply:PlayAlong() or self.adopting or self.restoring then return end
  local saved = Panoply.cdb and Panoply.cdb.plan
  if saved and saved.source == "hub" and saved.hub == rec.id then return end
  finish(self, db, rec, "replaced")
  local under = db.place and db.place.hub and db.plans[db.place.hub]
  if under then finish(self, db, under, "replaced") end
  db.place = nil
end

function Plans:View()
  self:Reconcile()
  self:Rejudge(true)
  local db = store(false)
  local out = { combat = C.InCombat(), file = self:FileLine(), others = {}, empty = true }
  out.reloadLine = out.combat and Plans.LINE_COMBAT or "Reads the plans sent since you logged in. Your screen reloads once."
  if not db then return out end
  local active = self:ActiveRec()
  if active then out.active = self:RecView(active) end
  if db.place and active and active.mode == "side-trip" then
    local pl = db.place
    local p = { title = pl.title or (pl.plan and pl.plan.title) or nil, at = Plans.DateText(pl.at) }
    if not pl.plan then p.big, p.line = "No route was running", "Resume builds your leveling route from where you are."
    else
      p.big = p.title or "Your leveling route"
      p.line = (pl.step and pl.steps) and ("Saved at step %d of %d, %s."):format(pl.step, pl.steps, p.at) or ("Saved %s."):format(p.at)
    end
    out.place = p
  end
  for _, id in ipairs(db.order) do
    local rec = db.plans[id]
    if rec then
      out.empty = false
      if not (active and active.id == id) then out.others[#out.others + 1] = self:RecView(rec) end
    end
  end
  return out
end

-- /panoply plans list: the same in chat (the page is the main door)
function Plans:Lines()
  local v = self:View()
  local out = { v.file }
  if v.empty then out[#out + 1] = Plans.LINE_EMPTY return out end
  if v.active then out[#out + 1] = ("Active: %s. %s %s"):format(v.active.title, v.active.line, v.active.statusLine) end
  for _, o in ipairs(v.others) do out[#out + 1] = ("%s. %s %s%s"):format(o.title, o.line, o.detail and (o.detail .. " ") or "", o.statusLine) end
  return out
end
