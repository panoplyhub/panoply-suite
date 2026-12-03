-- Farm Finder: the farm atlas: drop rates and node yields other players measured and chose to share.
-- The companion app writes it, when the player has asked for it, as one plain data table in the plans add-on:
--   PanoplySuite_Plans/Atlas.lua   PanoplySuiteFarmAtlas = { format = 1, game = "era" | "forever", stamp = "...",
--     mobs  = { { npc = <creature type id>, item = <item id>, kills = <n>, drops = <n>, k = <players> }, ... },
--     nodes = { { node = "<node name>", item = <item id>, visits = <n>, items = <n>, k = <players> }, ... },
--     checksum = "16 hex digits" }   (the same check as the plans file: Engine/Plans.lua Plans.Checksum)
-- THE FILE IS UNTRUSTED DATA, read the way Engine/Plans.lua reads the plans file: nothing in it is run, called or used as a pattern;
-- the read is under pcall; a file over the size limits, of another game, of another format or whose check does not match is not used
-- at all; a row is used only when it is plain whole numbers in range and holds at least MIN_KILLS kills (MIN_VISITS visits) from at
-- least MIN_PLAYERS players. (The server publishes only above its own, higher thresholds; these are the game's own floor.)
-- What it changes: an item's sources (Core.lua) use a mob's shared drop rate when the player has not measured that mob themselves, and a
-- node's shared yield likewise; the number is then an "estimate" with the note FA.NOTE. The player's own numbers always come first.
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local FA = {}
FF.Atlas = FA

FA.GLOBAL = "PanoplySuiteFarmAtlas"
FA.FORMAT = 1
FA.MIN_KILLS, FA.MIN_VISITS, FA.MIN_PLAYERS = 200, 100, 5
FA.MAX_ROWS = 8000       -- rows of both lists together (6 values a row stays under the plans check's Plans.MAX_NODES)
FA.MAX_INT = 2147483647
FA.MAX_PER = 20          -- drops of one item per kill (or items per visit) above this is not a real count
FA.NOTE = "From other players' shared counts."

local function whole(v, lo, hi) return type(v) == "number" and v == math.floor(v) and v >= lo and v <= hi end

-- -> mobs index, nodes index | nil, why
function FA.Index(t)
  if type(t) ~= "table" then return nil, "none" end
  if rawget(t, "format") ~= FA.FORMAT then return nil, "format" end
  if rawget(t, "game") ~= C.Flavor() then return nil, "game" end
  local P = Panoply.Plans
  if not (P and P.Checksum) then return nil, "check" end
  local want = P.Checksum(t)
  local sum = rawget(t, "checksum")
  if not want or type(sum) ~= "string" or want ~= sum:lower() then return nil, "checksum" end
  local mobs, nodes, n = {}, {}, 0
  local ml, nl = rawget(t, "mobs"), rawget(t, "nodes")
  for i = 1, FA.MAX_ROWS do
    local r = type(ml) == "table" and rawget(ml, i)
    if r == nil then break end
    n = n + 1
    if type(r) == "table" then
      local npc, item, kills, drops, k = rawget(r, "npc"), rawget(r, "item"), rawget(r, "kills"), rawget(r, "drops"), rawget(r, "k")
      if whole(npc, 1, FA.MAX_INT) and whole(item, 1, FA.MAX_INT) and whole(kills, FA.MIN_KILLS, FA.MAX_INT) and whole(k, FA.MIN_PLAYERS, FA.MAX_INT)
        and whole(drops, 0, math.min(FA.MAX_INT, kills * FA.MAX_PER)) then
        mobs[npc] = mobs[npc] or {}
        mobs[npc][item] = { per = drops / kills, kills = kills, k = k }
      end
    end
  end
  for i = 1, FA.MAX_ROWS - n do
    local r = type(nl) == "table" and rawget(nl, i)
    if r == nil then break end
    if type(r) == "table" then
      local node, item, visits, items, k = rawget(r, "node"), rawget(r, "item"), rawget(r, "visits"), rawget(r, "items"), rawget(r, "k")
      if type(node) == "string" and #node >= 1 and #node <= 64 and not node:find("[%c|]") and whole(item, 1, FA.MAX_INT)
        and whole(visits, FA.MIN_VISITS, FA.MAX_INT) and whole(k, FA.MIN_PLAYERS, FA.MAX_INT) and whole(items, 0, math.min(FA.MAX_INT, visits * FA.MAX_PER)) then
        nodes[node] = nodes[node] or {}
        nodes[node][item] = { per = items / visits, visits = visits, k = k }
      end
    end
  end
  return mobs, nodes
end

function FA.Load()
  FA.mobs, FA.nodes, FA.why = nil, nil, nil
  local ok, a, b = pcall(FA.Index, rawget(_G, FA.GLOBAL))
  if ok and a then FA.mobs, FA.nodes = a, b else FA.why = ok and b or "error" end
  FA.loaded = true
  return FA.mobs ~= nil
end

local function ready() if not FA.loaded then FA.Load() end return FA.mobs ~= nil end

-- a mob's shared drop chance for an item, in percent | nil
function FA.Mob(npc, item)
  if not (npc and item and ready()) then return nil end
  local r = FA.mobs[npc] and FA.mobs[npc][item]
  return r and r.per * 100 or nil
end
-- a node kind's shared items per visit | nil
function FA.Node(node, item)
  if not (node and item and ready()) then return nil end
  local r = FA.nodes[node] and FA.nodes[node][item]
  return r and r.per > 0 and r.per or nil
end

Panoply:On("PLAYER_LOGIN", function() FA.Load() end)
