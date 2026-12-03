-- TEMP: a thin item-count service until the real one exists. Replace this file, not its callers.
-- Panoply.Have(item, scope) counts one item across what the bag store already saved (Modules/Bags/Store.lua, PanoplySuiteDB.inventory);
-- it never scans a bag itself and never writes anything. Panoply.Inventory is the bag store; this is Panoply.Have, a different name.
--   item:  an item id, an item link or "item:<id>" text
--   scope: "me"       this character's bags (live, read now)
--          "me+bank"  that plus this character's saved bank
--          "account"  that plus every other character's saved bags and bank, on every realm the store holds
-- Returns total, sources. Each source is { name, realm, where = "bags" | "bank", count, t, live }: t is when that count was saved (now for
-- live bags; nil for a bank never opened), so a caller can show its age. Only sources with a count above 0 are listed. The oldest t of
-- the listed sources is sources.oldest (nil when none). An unknown scope or item gives 0 and an empty list.
local ADDON, Panoply = ...
local C = Panoply.Compat

local SCOPES = { me = true, ["me+bank"] = true, account = true }

local function itemID(item)
  if type(item) == "number" then return item end
  if type(item) == "string" then return tonumber(item) or tonumber(item:match("item:(%d+)")) end
  return nil
end

local function countIn(containers, id)
  local n = 0
  for _, cont in pairs(type(containers) == "table" and containers or {}) do
    if type(cont) == "table" then
      for slot, it in pairs(cont) do
        if type(slot) == "number" and type(it) == "table" and it[1] == id then n = n + (tonumber(it[2]) or 1) end
      end
    end
  end
  return n
end

local function now() return (_G.time and time()) or 0 end

function Panoply.Have(item, scope)
  local sources = {}
  local id = itemID(item)
  local Store = Panoply.Inventory
  if not id or not SCOPES[scope] or type(Store) ~= "table" then return 0, sources end
  local myRealm, me = Store:Me()
  local total = 0
  local function add(name, realm, where, count, t, live)
    if count and count > 0 then
      total = total + count
      sources[#sources + 1] = { name = name, realm = realm, where = where, count = count, t = t, live = live or nil }
      if t and (not sources.oldest or t < sources.oldest) then sources.oldest = t end
    end
  end
  -- this character: the game's own live count for the bags (what the bag store saves on every change)
  add(me, myRealm, "bags", C.ItemCount(id, false) or 0, now(), true)
  local inv = Panoply.db and Panoply.db.inventory
  if scope ~= "me" then
    local mine = type(inv) == "table" and type(inv[myRealm]) == "table" and inv[myRealm][me]
    if type(mine) == "table" then add(me, myRealm, "bank", countIn(mine.bank, id), tonumber(mine.bankSeen), false) end
  end
  if scope == "account" and type(inv) == "table" then
    for realm, chars in pairs(inv) do
      if type(chars) == "table" then
        for name, c in pairs(chars) do
          if type(c) == "table" and not (realm == myRealm and name == me) then
            add(name, realm, "bags", countIn(c.bags, id), tonumber(c.t), false)
            add(name, realm, "bank", countIn(c.bank, id), tonumber(c.bankSeen), false)
          end
        end
      end
    end
  end
  return total, sources
end

-- When the bag store last saved this character's bank (nil: the bank was never opened), whatever the bank held.
-- A bank seen with none of an item and a bank never seen are not the same thing.
function Panoply.BankSeen()
  local Store = Panoply.Inventory
  if type(Store) ~= "table" then return nil end
  local myRealm, me = Store:Me()
  local inv = Panoply.db and Panoply.db.inventory
  local mine = type(inv) == "table" and type(inv[myRealm]) == "table" and inv[myRealm][me]
  return type(mine) == "table" and tonumber(mine.bankSeen) or nil
end
