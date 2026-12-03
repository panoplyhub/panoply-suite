-- Prices: THE price service. Tooltips, the profession window and the profession
-- planner all ask this file; there is no other price lookup in Panoply Suite.
-- Sources, all optional and feature-detected:
--   yours       prices you typed with /panoply price (Panoply.db.prices); they win for crafting costs
--   scan        Panoply Suite's own auction scans (PanoplySuiteAuctionDB, per realm + faction)
--   companion   the companion add-on PanoplySuite_Data (PanoplySuitePrices, made outside the game)
--   Blizzard    WoW Forever: free auction prices from Blizzard's game data API that Panoply Hub writes into
--               PanoplySuite_Plans/Prices.lua (PanoplySuiteHubPrices). Read only, never copied into saved data, and
--               nothing older than 30 days is used (Blizzard's terms).
-- Auto picks the newest of scan / Blizzard / companion file (realm + faction), then the region average
-- ("US avg"), then just the vendor price.
-- P.Unit(id) = one item's price; P.CraftCost / P.CraftLine = a recipe's materials and profit;
-- P.History(key) = the 30 days kept per item; P.Mine() = your own recent postings (capped).
-- Saved data (PanoplySuiteAuctionDB, per "Realm-Faction"): items[key] = "cur,t,q;day,min,qty;..." with at
-- most P.HISTORY_DAYS (30) days per item, at most P.MAX_ITEMS (8000) items per realm, and
-- mine = at most P.MAX_MINE (200) postings.
local ADDON, Panoply = ...
local C = Panoply.Compat
local P = {}
Panoply.Prices = P
P.OLD = 3 * 86400          -- data older than this is marked "old"
P.HISTORY_DAYS = 30
P.MAX_ITEMS = 8000         -- items kept per realm + faction (the least recently seen go first)
P.MAX_MINE = 200           -- your own postings kept per realm + faction
P.DAY = 86400

for k, v in pairs({ tooltipVendor = true, tooltipAuction = true, priceSource = "auto" }) do Panoply.defaults.account[k] = v end

local function now() return (_G.time and time()) or 0 end
P.Now = now
-- A whole number as saved text, the same digits "%d" writes. The game's "%d" stops with an error above 2,147,483,647 (one
-- auction of 214,749 gold or more stopped the work after a scan); "%.0f" writes every whole number of a price, however large.
-- Cut toward zero like "%d"; no number (nil, not a number, endless) is 0.
function P.Dec(v)
  v = tonumber(v) or 0
  if v ~= v or v == math.huge or v == -math.huge then return "0" end
  v = v < 0 and math.ceil(v) or math.floor(v)
  return ("%.0f"):format(v + 0)
end

-------------------------------------------------------------------------------
-- Realm + faction key. Characters on the same realm (or connected realms) and faction share data.
-------------------------------------------------------------------------------
local function norm(s) return s and (tostring(s):gsub("[%s%-']", "")) or nil end
P.Norm = norm
-- WoW Forever's client stopped naming the realm to add-ons in its 1.60.1 hotfix: GetRealmName and
-- GetNormalizedRealmName read "". The key is then realm-less ("-Alliance"), the key that client's saves already use, so nothing
-- saved under it is left behind. A name the game gave earlier in this session is kept and used instead, so an empty read never
-- files anything under the realm-less key while a better one is known.
-- The realm as the game names it, for words and for Panoply Hub's label only ("" when the game named none this session).
function P.RealmLabel()
  local n = C.pc(_G.GetRealmName)
  if type(n) == "string" and n ~= "" then P.knownRealmLabel = n return n end
  return P.knownRealmLabel or ""
end
function P.RealmName()
  local n = C.pc(_G.GetNormalizedRealmName)
  if not n or n == "" then n = norm(C.pc(_G.GetRealmName)) end
  if n and n ~= "" then P.knownRealm = n P.RealmLabel() return n end
  if P.knownRealm then return P.knownRealm end
  return n or "Unknown"
end
-- Connected realms: all share one key, the alphabetically first normalised name of the group.
-- What was saved realm-less is never left behind. WoW Forever (1.60.1) names no realm, so everything since is saved
-- under the realm-less keys ("-Alliance"; the character records under ""). If a later client names the realm again, the key would
-- change to "Name-Alliance" and all of that would be out of reach. So the first realm name the game gives while realm-less data
-- is saved is written down (PanoplySuiteAuctionDB.realmless = { v = 1, name, t }: a new key) and that realm keeps using the
-- realm-less keys from then on. No key is renamed, copied or removed; what an older client saved under a realm's own name stays
-- where it is. Another realm named later has its own keys, as before. WoW Forever only: Classic names its realms and is untouched.
local REALMLESS_KEY = "^%-[^%-]*$"
local function hasRealmless(db)
  for k, r in pairs(type(db.realms) == "table" and db.realms or {}) do
    if type(k) == "string" and k:find(REALMLESS_KEY) and type(r) == "table" then
      if (type(r.items) == "table" and next(r.items) ~= nil) or (tonumber(r.lastScan) or 0) > 0 or (type(r.mine) == "table" and #r.mine > 0) then return true end
    end
  end
  for _, name in ipairs({ "agg", "snaps", "house", "vendorDeals" }) do
    for k, v in pairs(type(db[name]) == "table" and db[name] or {}) do
      if type(k) == "string" and k:find(REALMLESS_KEY) and type(v) == "table" then return true end
    end
  end
  local chars = type(db.rec) == "table" and db.rec[""]
  return type(chars) == "table" and next(chars) ~= nil
end
-- Does this realm (a normalised name the game gave) use the realm-less keys?
function P.KeepsRealmless(name)
  if type(name) ~= "string" or name == "" or name == "Unknown" or not C.IsForever() then return false end
  local db = _G.PanoplySuiteAuctionDB
  if type(db) ~= "table" then return false end
  local rl = db.realmless
  if type(rl) == "table" and type(rl.name) == "string" and rl.name ~= "" then return rl.name == name end
  -- looked at once for each saved table and name: with a name known nothing is filed realm-less any more this session
  local seen = P.realmlessSeen
  if seen and seen.db == db and seen.name == name then return false end
  if hasRealmless(db) then
    db.realmless = { v = 1, name = name, t = now() }
    return true
  end
  P.realmlessSeen = { db = db, name = name }
  return false
end
function P.RealmGroup()
  local me = P.RealmName()
  local list = _G.GetAutoCompleteRealms and { C.pc(_G.GetAutoCompleteRealms) } or {}
  if type(list[1]) == "table" then list = list[1] end
  local best = me
  for _, r in ipairs(list) do
    local n = norm(r)
    if n and n ~= "" and n < best then best = n end
  end
  if best ~= "" and P.KeepsRealmless(best) then return "" end
  return best
end
function P.Faction()
  if P.ahFaction then return P.ahFaction end   -- a neutral auction house while it is open
  local f = C.pc(_G.UnitFactionGroup, "player")
  return f or "Neutral"
end
-- the WoW Forever ruleset in the key. "<group>-<faction>" stays the key of a Normal realm, of a client that
-- names no ruleset, of the setting "off" and of Classic Era; a ruleset the game names adds "@<ruleset>" ("-Alliance@pvp"). That is a
-- NEW key beside the old one: nothing is renamed or copied, and reads that find nothing under the new key read the old ones
-- (P.ReadKeys, P.ReadRealm, Record.lua R.Snap). Panoply Hub has the same functions in C++ (PanoplyHub/core/include/hp/house_key.hpp); the
-- shared test tests/fixtures/house_keys.txt fails if the two disagree (HP_ONLY="housekey1:", core/tests/test_house_key.cpp).
-- C.Ruleset gives a fixed token (normal / pvp / rp / rppvp / hc / unknown, Core/Compat.lua) and the
-- key part is that token: "@pvp", "@rp", "@rppvp", "@hc" (normal and unknown add none). Keys written before are still READ, never
-- renamed: the old plain key, "@hardcore" (the word for hardcore before "hc") and Blizzard's member names ("@PvPRuleset",
-- "@PvPRuleset,RPRuleset", "@HardcoreRuleset", ...). Classic Era keeps its old keys (the realm name already tells its type apart).
-- The RP-PvP reading (both rules on) is NOT CHECKED in the game; the account setting rulesetOverride corrects it. auctionRulesetSource =
-- "game" (default) or "off" (old keys only). Whether two rulesets share one auction house is not checked either (in-game check 7).
P.RULESET_SEP = "@"
if Panoply.defaults.account.auctionRulesetSource == nil then Panoply.defaults.account.auctionRulesetSource = "game" end
local TOKENS = { normal = true, pvp = true, rp = true, rppvp = true, hc = true, unknown = true }
local KEY_TAGS = { pvp = true, rp = true, rppvp = true, hc = true }
-- Any ruleset text -> one of the tokens (see hp/house_key.hpp ruleset_token: the same rule). The tokens stay as they are; the old
-- words read as: "hardcore" -> hc, "era" -> unknown; a list of Blizzard's member names: HardcoreRuleset -> hc, RPPvPRuleset or RP and
-- PvP both -> rppvp, RPRuleset -> rp, PvPRuleset -> pvp, other members only -> unknown. Nothing, or anything else -> unknown.
function P.RulesetToken(raw)
  if type(raw) ~= "string" then return "unknown" end
  local t = raw:gsub("%s", "")
  if TOKENS[t] then return t end
  if t == "hardcore" then return "hc" end
  if t == "" or not t:find("Ruleset") then return "unknown" end
  local on = {}
  for part in t:gmatch("[^,]+") do on[part] = true end
  if on.HardcoreRuleset then return "hc" end
  if on.RPPvPRuleset or (on.RPRuleset and on.PvPRuleset) then return "rppvp" end
  if on.RPRuleset then return "rp" end
  if on.PvPRuleset then return "pvp" end
  return "unknown"
end
-- Any ruleset text -> the key's ruleset part: "hc", "rppvp", "rp", "pvp" or "" (normal, unknown) (hp::ruleset_tag)
function P.RulesetTag(raw)
  local t = P.RulesetToken(raw)
  return KEY_TAGS[t] and t or ""
end
-- this character's ruleset part ("" off WoW Forever, with the setting "off", or for normal / unknown). C.Ruleset keeps its own
-- reading (re-read on PLAYER_LOGIN and GAME_RULES_CHANGED) and applies the player's override.
function P.Ruleset()
  if not C.IsForever() then return "" end
  if Panoply.db and Panoply.db.auctionRulesetSource == "off" then return "" end
  local ok, raw = pcall(C.Ruleset)
  return P.RulesetTag(ok and raw or nil)
end
function P.HouseKey(group, faction, tag)
  local k = tostring(group or "") .. "-" .. tostring(faction or "")
  if type(tag) == "string" and tag ~= "" then k = k .. P.RULESET_SEP .. tag end
  return k
end
-- the shared-test step: the game's realm name, faction and C.Ruleset text -> the key (hp::addon_house_key_for)
function P.HouseKeyFor(realm, faction, raw) return P.HouseKey(norm(realm or "") or "", faction, P.RulesetTag(raw)) end
-- "Greybeard-Horde@pvp" -> "Greybeard", "Horde", "pvp" (hp::parse_addon_house_key): the ruleset part as written
function P.SplitKey(key)
  key = tostring(key or "")
  local group, rest = key:match("^(.*)%-([^%-]*)$")
  if not group then return key, "", "" end
  local faction, tag = rest:match("^([^@]*)@(.*)$")
  if faction then return group, faction, tag end
  return group, rest, ""
end
-- a key's ruleset part read as today's key part: "@hardcore" and "@HardcoreRuleset" -> "hc", "@PvPRuleset,RPRuleset" -> "rppvp"
-- (hp::addon_key_ruleset)
function P.KeyRuleset(key)
  local _, _, tag = P.SplitKey(key)
  return P.RulesetTag(tag)
end
function P.Key(faction) return P.HouseKey(P.RealmGroup(), faction or P.Faction(), P.Ruleset()) end
-- the key as it was before the ruleset (where older saves are)
function P.BaseKey(faction) return P.HouseKey(P.RealmGroup(), faction or P.Faction(), "") end
-- The keys to READ a key's data from, in order: the key itself; then (a key with a ruleset part) the keys older add-ons wrote for
-- the same group, faction and ruleset ("@hardcore", Blizzard's member names), sorted so the order is the same every time; then
-- the plain old key. `map` is the saved table looked in (realms, snaps, ...); nothing is renamed, copied or written.
function P.ReadKeys(map, key)
  local out = { key }
  local g, f, tag = P.SplitKey(key)
  if tag == "" then return out end
  local want = P.RulesetTag(tag)
  local old = {}
  if type(map) == "table" then
    local prefix = P.HouseKey(g, f, "") .. P.RULESET_SEP
    for k in pairs(map) do
      if type(k) == "string" and k ~= key and k:sub(1, #prefix) == prefix then
        local g2, f2, t2 = P.SplitKey(k)
        if g2 == g and f2 == f and want ~= "" and P.RulesetTag(t2) == want then old[#old + 1] = k end
      end
    end
  end
  table.sort(old)
  for _, k in ipairs(old) do out[#out + 1] = k end
  out[#out + 1] = P.HouseKey(g, f, "")
  return out
end
-- the saved realm entry to READ prices from: the key's own, else (nothing saved under a new ruleset key yet) the first older key
-- with prices (P.ReadKeys), else the first older entry at all
function P.ReadRealm(key)
  local realms = P.DB().realms
  key = key or P.Key()
  local r = realms[key]
  if type(r) == "table" and type(r.items) == "table" and next(r.items) ~= nil then return r end
  local keys = P.ReadKeys(realms, key)
  local first
  for i = 2, #keys do
    local o = realms[keys[i]]
    if type(o) == "table" then
      if type(o.items) == "table" and next(o.items) ~= nil then return o end
      first = first or o
    end
  end
  return first or r
end

-------------------------------------------------------------------------------
-- Own price DB. Compact per-item string: "cur,t,q;day,min,n;day,min,n..."
--   cur = latest min buyout per unit (copper), t = when, q = quantity seen at that time,
--   history = one entry per day (min unit buyout that day, most units seen that day).
-------------------------------------------------------------------------------
function P.DB()
  local db = _G.PanoplySuiteAuctionDB
  if type(db) ~= "table" then db = { v = 1, realms = {} } _G.PanoplySuiteAuctionDB = db end
  db.realms = db.realms or {}
  db.v = db.v or 1
  return db
end
function P.Realm(key)
  local db = P.DB()
  key = key or P.Key()
  local r = db.realms[key]
  if not r then r = { items = {}, lastScan = 0, lastGetAll = 0 } db.realms[key] = r end
  r.items = r.items or {}
  return r
end
function P.Decode(s)
  if type(s) ~= "string" then return nil end
  local e = { hist = {} }
  local first = true
  for part in s:gmatch("[^;]+") do
    local a, b, c = part:match("^(%-?%d*),(%-?%d*),(%-?%d*)$")
    if first then e.cur, e.t, e.q = tonumber(a), tonumber(b), tonumber(c) first = false
    elseif a then e.hist[#e.hist + 1] = { tonumber(a), tonumber(b), tonumber(c) } end
  end
  return e
end
function P.Encode(e)
  local dec = P.Dec
  local out = { dec(e.cur) .. "," .. dec(e.t) .. "," .. dec(e.q) }
  table.sort(e.hist, function(x, y) return x[1] < y[1] end)
  for _, h in ipairs(e.hist) do out[#out + 1] = dec(h[1]) .. "," .. dec(h[2]) .. "," .. dec(h[3]) end
  return table.concat(out, ";")
end
local function prune(e, today)
  local keep = {}
  for _, h in ipairs(e.hist) do if h[1] > today - P.HISTORY_DAYS then keep[#keep + 1] = h end end
  e.hist = keep
end
-- Record one item's min unit buyout and quantity at time t (default now).
function P.Record(key, unit, qty, t, realm)
  if not key or not unit or unit <= 0 then return end
  t = t or now()
  local r = realm or P.Realm()
  local e = P.Decode(r.items[key]) or { hist = {} }
  e.cur, e.t, e.q = math.floor(unit + 0.5), t, qty or 1
  local day = math.floor(t / P.DAY)
  local h = e.hist[#e.hist]
  for _, x in ipairs(e.hist) do if x[1] == day then h = x end end
  if h and h[1] == day then
    h[2] = math.min(h[2], e.cur); h[3] = math.max(h[3] or 0, qty or 1)
  else
    e.hist[#e.hist + 1] = { day, e.cur, qty or 1 }
  end
  prune(e, day)
  r.items[key] = P.Encode(e)
end
-- Drop history older than 30 days, items not seen for that long, and (when a realm holds more than
-- P.MAX_ITEMS items) the least recently seen ones. Returns how many items were removed.
function P.Prune(t)
  local today = math.floor((t or now()) / P.DAY)
  local n = 0
  for _, r in pairs(P.DB().realms) do
    local seenAt = {}
    for k, s in pairs(r.items or {}) do
      local e = P.Decode(s)
      if e then
        prune(e, today)
        if #e.hist == 0 and (e.t or 0) < (today - P.HISTORY_DAYS) * P.DAY then r.items[k] = nil n = n + 1
        else r.items[k] = P.Encode(e) seenAt[#seenAt + 1] = { k, e.t or 0 } end
      end
    end
    if #seenAt > P.MAX_ITEMS then
      table.sort(seenAt, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return tostring(a[1]) < tostring(b[1]) end)
      for i = P.MAX_ITEMS + 1, #seenAt do r.items[seenAt[i][1]] = nil n = n + 1 end
    end
    if type(r.mine) == "table" then while #r.mine > P.MAX_MINE do table.remove(r.mine, 1) end end
  end
  return n
end
-- a trimmed average, never the plain mean. The values are sorted, a fifth of them (at least one) is
-- dropped from each end, and the rest are averaged; with one or two values (nothing to trim) it is their median. nil for none.
P.TRIM = 0.2
function P.Trimmed(values)
  local v = {}
  for _, x in ipairs(type(values) == "table" and values or {}) do x = tonumber(x) if x and x > 0 then v[#v + 1] = x end end
  local n = #v
  if n == 0 then return nil end
  table.sort(v)
  if n <= 2 then return (v[1] + v[n]) / 2 end
  local cut = math.max(1, math.floor(n * P.TRIM))
  local sum, k = 0, 0
  for i = cut + 1, n - cut do sum = sum + v[i] k = k + 1 end
  return sum / k
end


-- THE time every auction screen shows beside an item's scan price (History's "seen", the Sell card's LAST SCAN, My auctions' "scan as of", the
-- tooltip's "as of"). An item in the latest scan shows that scan's time: Record.ScanTime, the one number Home and the scan strip
-- show (the saved scan, else the last full scan). A search since then may refresh the item's price (Auctions.lua OnBrowse records
-- what a search shows), but a search is not a scan and does not move the stamp: before, History read the item's own price
-- time, so after a Buy search it said "seen 1m ago" while every other screen said the scan was 10 minutes ago. An item NOT in the
-- latest scan shows when it was last seen. Returns the time and whether it is the latest scan's; nil with no price time.
function P.ScanStamp(e, r, key)
  local t = e and tonumber(e.t)
  if not t then return nil end
  local Rec = Panoply.Auctions and Panoply.Auctions.Record
  local scanT = (Rec and Rec.ScanTime and tonumber(Rec.ScanTime(key or P.Key()))) or tonumber(r and r.lastScan) or 0
  if scanT > 0 and t >= scanT then return scanT, true end
  return t, false
end

-- Our own scan for an item: price, age, and whether it was in the latest full scan.
-- Stamp / stampAge are the scan stamp above (P.ScanStamp), what the screens show; at / age stay the price's own time, which
-- P.Lookup compares with the other sources' ages (newest wins).
function P.FromScan(key)
  local r = P.ReadRealm()
  local e = r and P.Decode(r.items[key])
  if not e or not e.cur then return nil end
  local t = now()
  local res = { source = "scan", label = "scan", price = e.cur, at = e.t, age = t - (e.t or 0), qty = e.q }
  res.listed = (e.t or 0) >= (r.lastScan or 0)
  res.stamp = P.ScanStamp(e, r)
  res.stampAge = res.stamp and math.max(0, t - res.stamp) or nil
  -- 1e:the house the scan came from (saved with the scan; an older save: a "-Neutral" key is a neutral house's)
  local _, fac = P.SplitKey(P.Key())
  res.house = (r.house == "neutral" or r.house == "faction") and r.house or (fac == "Neutral" and "neutral" or "faction")
  local hi, lows = 0, {}
  for _, h in ipairs(e.hist) do
    if h[1] > math.floor(t / P.DAY) - P.HISTORY_DAYS then hi = math.max(hi, h[2]) lows[#lows + 1] = h[2] end
  end
  res.high = hi > 0 and hi or nil
  -- the 30-day figure is a TRIMMED average of the daily lows (P.Trimmed), never the plain mean, so one
  -- odd day (a mispriced or manipulated listing) does not move it. The field keeps its name (avg) for its readers.
  local tr = P.Trimmed(lows)
  res.avg = tr and math.floor(tr + 0.5) or nil
  res.lastSeen, res.lastSeenAt = e.cur, e.t
  -- The saved scan's summary of the item: its market price and the scan's age
  local Rec = Panoply.Auctions and Panoply.Auctions.Record
  if Rec and Rec.Snap and Rec.Item then
    local ok, snap = pcall(Rec.Snap, P.Key())
    local it = ok and snap and Rec.Item(snap, key)
    if it then
      res.market, res.scanAt, res.scanAge = it.market, snap.t, t - (tonumber(snap.t) or t)
      res.listings, res.scanQty = it.listings, it.qty
    end
  end
  return res
end

-------------------------------------------------------------------------------
-- Companion file PanoplySuite_Data: PanoplySuitePrices
--   realms[realm][faction] = { updated, items = { [id] = { market, minBuyout, historical[, recent] } } }
--   region = { updated, items = { [id] = { market, historical, avgSalePrice } } }
-- Copper; minBuyout 0 = none listed; historical 0 = unknown (Era files); recent may be missing.
-------------------------------------------------------------------------------
local function pos(v) v = tonumber(v) return (v and v > 0) and v or nil end
-- PanoplySuite_Data / PanoplySuitePrices is read first. For this release the file a helper wrote under the earlier
-- name is still read when the new one is missing; it is never written.
function P.CompanionFile()
  local new = _G.PanoplySuitePrices
  if type(new) == "table" then return new end
  local old = _G.HearthpathPrices
  if type(old) == "table" then return old end
  return nil
end
function P.CompanionRealm()
  local HPP = P.CompanionFile()
  if type(HPP) ~= "table" or type(HPP.realms) ~= "table" then return nil end
  local tries = { C.pc(_G.GetRealmName), C.pc(_G.GetNormalizedRealmName) }
  for _, n in ipairs(tries) do if n and HPP.realms[n] then return HPP.realms[n] end end
  local want = {}
  for _, n in ipairs(tries) do if n then want[norm(n):lower()] = true end end
  for k, v in pairs(HPP.realms) do if want[norm(k):lower()] then return v end end
  return nil
end
function P.FromCompanion(id)
  local realm = P.CompanionRealm()
  local fac = realm and realm[P.Faction()]
  local t = fac and fac.items and fac.items[id]
  if type(t) ~= "table" then return nil end
  local market, minBuyout, hist = pos(t[1]), pos(t[2]), pos(t[3])
  local recent = pos(t[4]) or minBuyout
  local price = minBuyout or market
  if not price then return nil end
  local file = P.CompanionFile() or {}
  local at = tonumber(fac.updated or file.generated) or 0
  return { source = "companion", label = "Companion file", price = price, listed = minBuyout ~= nil, market = market,
           historical = hist, recent = recent, minBuyout = minBuyout, at = at, age = now() - at }
end
function P.FromRegion(id)
  local HPP = P.CompanionFile()
  local reg = type(HPP) == "table" and HPP.region
  local t = reg and reg.items and reg.items[id]
  if type(t) ~= "table" then return nil end
  local market, hist, sale = pos(t[1]), pos(t[2]), pos(t[3])
  local price = market or sale or hist
  if not price then return nil end
  local at = tonumber(reg.updated) or 0
  return { source = "region", label = "US avg", price = price, market = market, historical = hist, avgSale = sale,
           at = at, age = now() - at, listed = true, region = true }
end

-------------------------------------------------------------------------------
-- WoW Forever auction prices from Blizzard's game data API (PanoplySuite_Plans/Prices.lua, written by Panoply
-- Hub outside the game; PanoplyHub/SAVEDVARS-CONTRACT.md "Auction prices"). Read as untrusted data:
--   PanoplySuiteHubPrices = { format = 1, realms = { [realm] = { Alliance = id, Horde = id, Neutral = id, All = id } },
--     commodities = id?, houses = { [id] = { faction, updated, items = { [itemID] = { lowest, market, qty } } } } }
-------------------------------------------------------------------------------
P.HUB_KEEP = 30 * 86400    -- Blizzard's terms: a price older than this is never used
-- the exact credit and disclaimer of the price feed (PanoplyHub/core/include/hp/prices.hpp)
P.HUB_CREDIT = "Market data via the Blizzard Developer API."
P.HUB_DISCLAIMER = "Panoply Suite and Panoply Hub are not affiliated with or endorsed by Blizzard Entertainment. World of Warcraft and Warcraft are trademarks or registered trademarks of Blizzard Entertainment, Inc., in the U.S. and/or other countries."
-- the same, short enough for a tooltip at 1.3x text on a 1024x668 screen (and naming no Panoply Hub there)
P.HUB_TIP_CREDIT = P.HUB_CREDIT
P.HUB_TIP_DISCLAIMER = "Not affiliated with or endorsed by Blizzard Entertainment."
function P.HubFile()
  local f = _G.PanoplySuiteHubPrices
  if type(f) ~= "table" or f.format ~= 1 or type(f.houses) ~= "table" or type(f.realms) ~= "table" then return nil end
  return f
end
local function hubHouse(f, id)
  local h = type(id) == "string" and f.houses[id]
  if type(h) ~= "table" or type(h.items) ~= "table" then return nil end
  local at = tonumber(h.updated)
  if not at or now() - at > P.HUB_KEEP then return nil end
  return h, at
end
-- The houses for this character: its realm's house for its faction (the neutral house while one is open), the realm's
-- one list when it has no faction houses, then the region-wide commodities.
-- this character's realm in the file's realms map: the entry, and the name it is listed under
local function hubRealm(f)
  local tries = { C.pc(_G.GetRealmName), C.pc(_G.GetNormalizedRealmName) }
  for _, n in ipairs(tries) do if n and type(f.realms[n]) == "table" then return f.realms[n], n end end
  local want = {}
  for _, n in ipairs(tries) do if n then want[norm(n):lower()] = true end end
  for k, v in pairs(f.realms) do if type(k) == "string" and type(v) == "table" and want[norm(k):lower()] then return v, k end end
  -- The realm-less entry: the house of each faction for a realm the game does not name (WoW Forever since 1.60.1) or
  -- names otherwise than Panoply Hub knows it (Hub knows realms from the character folders)
  if type(f.realms[""]) == "table" then return f.realms[""], "" end
  return nil
end
-- the house of this character's faction ON ITS RULESET when Panoply Hub names one ("Alliance@pvp", a new key
-- of the realms map beside "Alliance"), else the faction's house as before. Returns the house id and the key it was found under.
function P.HubFactionHouse(entry, faction)
  if type(entry) ~= "table" then return nil end
  faction = faction or P.Faction()
  local tag = P.Ruleset()
  if tag ~= "" then
    -- A Hub file from before "hc" names Hardcore's house "<faction>@hardcore"
    for _, t in ipairs(tag == "hc" and { "hc", "hardcore" } or { tag }) do
      local k = faction .. P.RULESET_SEP .. t
      if type(entry[k]) == "string" then return entry[k], k end
    end
  end
  return entry[faction], faction
end
function P.HubHouses()
  local f = P.HubFile()
  if not f then return {} end
  local entry = hubRealm(f)
  local out = {}
  if entry then
    local h, at = hubHouse(f, (P.HubFactionHouse(entry)))
    if not h then h, at = hubHouse(f, entry.All) end
    if h then out[#out + 1] = { h, at } end
  end
  local c, cat = hubHouse(f, f.commodities)
  if c then out[#out + 1] = { c, cat } end
  return out
end
-- Has Panoply Hub found this character's auction house? Panoply Hub works it out from the scans saved in the game (Record.lua,
-- house[...]) and lists the house in the realms map; a house it only guessed (the busiest of the faction) is named in the file's
-- `guessed` table and does not count. Returns the line for the Auctions page and whether the house was found.
P.HOUSE_FOUND = "Your auction house: %s, %s"
P.HOUSE_FOUND_ONE = "Your auction house: %s"
-- three honest states: matched; a scan of this realm + faction is saved but Hub has not matched it yet; no scan yet
P.HOUSE_NOT_FOUND = "Open the auction house once so Panoply Hub can find your house."
P.HOUSE_NOT_FOUND_SHORT = "Open the auction house once to find your house."   -- a narrow window, where the line above would be cut off
P.HOUSE_SCANNED = "Scan saved. Panoply Hub will match your auction house."
P.HOUSE_SCANNED_SHORT = "Scan saved. Hub will match your house."
-- returns the line, whether the house was found, the shorter line for a narrow window, and the state ("matched", "scanned", "none")
function P.HubHouseLine()
  local f = P.HubFile()
  local realm, name
  if f then realm, name = hubRealm(f) end
  if realm then
    local faction = P.Faction()
    local id, under = P.HubFactionHouse(realm, faction)
    local shownFaction = faction
    if not id then id, shownFaction, under = realm.All, nil, "All" end
    local guessed = type(f.guessed) == "table" and type(f.guessed[name]) == "table" and f.guessed[name][under]
    if id and not guessed and hubHouse(f, id) then
      local shown = P.RealmLabel()
      local line
      if shown == "" then line = P.HOUSE_FOUND_ONE:format(shownFaction or P.Faction())   -- no realm name to show
      -- WoW Forever has one house per faction, not per realm, and what the game calls the realm there is a server name
      -- ("CAMWOW US1 Realm 7 PvE"): the faction alone
      elseif shownFaction and C.IsForever() then line = P.HOUSE_FOUND_ONE:format(shownFaction)
      else line = shownFaction and P.HOUSE_FOUND:format(shownFaction, shown) or P.HOUSE_FOUND_ONE:format(shown) end
      return line, true, line, "matched"
    end
  end
  local db = _G.PanoplySuiteAuctionDB
  if type(db) == "table" and type(db.house) == "table" and (type(db.house[P.Key()]) == "table" or type(db.house[P.BaseKey()]) == "table") then
    return P.HOUSE_SCANNED, false, P.HOUSE_SCANNED_SHORT, "scanned"
  end
  return P.HOUSE_NOT_FOUND, false, P.HOUSE_NOT_FOUND_SHORT, "none"
end
function P.FromHub(id)
  if type(id) ~= "number" then id = tonumber(id) end
  if not id then return nil end
  for _, hh in ipairs(P.HubHouses()) do
    local t = hh[1].items[id]
    if type(t) == "table" then
      local lowest, market, qty = pos(t[1]), pos(t[2]), pos(t[3])
      local price = lowest or market
      if price then
        local at = hh[2]
        return { source = "hub", label = "Blizzard", price = price, listed = true, market = market, qty = qty,
                 at = at, age = math.max(0, now() - at), house = P.OpenHouse() }   -- 1e: P.HubHouses reads the open house's
      end
    end
  end
  return nil
end

-------------------------------------------------------------------------------
-- Choosing a price
-------------------------------------------------------------------------------
P.SOURCES = { { "auto", "Auto (newest)" }, { "scan", "Panoply Suite scan" }, { "hub", "Blizzard prices (WoW Forever)" }, { "companion", "Companion file" } }
-- a saved source this version does not offer is set back to "auto" in the saved table (load, and Profiles:Apply)
function P.CleanSource(db)
  if type(db) ~= "table" then return end
  for _, src in ipairs(P.SOURCES) do if src[1] == db.priceSource then return end end
  db.priceSource = "auto"
end
function P.ItemKey(id, link)
  if type(link) == "string" then
    local s = link:match("item:([%-%d:]+)")
    if s then
      local f = {}
      for x in (s .. ":"):gmatch("([^:]*):") do f[#f + 1] = x end
      local suffix = tonumber(f[7] or "")
      if suffix and suffix ~= 0 then return (tonumber(f[1]) or id) .. ":" .. suffix end
    end
  end
  return id
end
-- Returns the chosen price record (or nil) and the list of all candidates.
function P.Lookup(id, link, mode)
  mode = mode or (Panoply.db and Panoply.db.priceSource) or "auto"
  local known = false
  for _, src in ipairs(P.SOURCES) do if src[1] == mode then known = true end end
  if not known then mode = "auto" end   -- a saved source this version does not offer
  local key = P.ItemKey(id, link)
  local scan = P.FromScan(key)
  if not scan and key ~= id then scan = P.FromScan(id) end
  local cands = {}
  local comp = (mode == "auto" or mode == "companion") and P.FromCompanion(id) or nil
  local hub = (mode == "auto" or mode == "hub") and P.FromHub(id) or nil
  if mode == "scan" then return scan, { scan }
  elseif mode == "hub" then return hub, { hub }
  elseif mode == "companion" then return comp or P.FromRegion(id), { comp } end
  if scan then cands[#cands + 1] = scan end
  if hub then cands[#cands + 1] = hub end
  if comp then cands[#cands + 1] = comp end
  -- newest wins; a record with unknown age loses to any dated one
  table.sort(cands, function(a, b)
    local x, y = a.age or math.huge, b.age or math.huge
    if x ~= y then return x < y end
    return (a.source == "scan") and b.source ~= "scan"
  end)
  local best = cands[1]
  -- an own record of an item that was NOT in the latest scan still wins for "last seen", but if
  -- another source has it listed and is newer, that one is shown (already handled by age)
  if not best then best = P.FromRegion(id) end
  return best, cands, scan
end


-------------------------------------------------------------------------------
-- The one price service. Everything that needs "what does this cost" asks here:
--   item tooltips (P:AddLines), the profession window (P.CraftLine), the profession planner
--   (PD.Price calls P.Yours / P.Market), the shopping, selling and cancelling tabs.
-------------------------------------------------------------------------------
-- A price you typed with /panoply price. 0 or less counts as "not set".
function P.Yours(id, name)
  local t = Panoply.db and Panoply.db.prices
  if type(t) ~= "table" then return nil end
  local v = id and pos(t[id])
  if v then return v end
  if not name and id then local ii = C.ItemInfo(id) name = ii and ii.name end
  return name and pos(t[name]) or nil
end
-- The market price (own scan, Blizzard prices, companion file, region average), copper per item, and the
-- record it came from. Never your typed prices.
function P.Market(id, link)
  local best = P.Lookup(id, link)
  if best and best.price then return best.price, best end
  return nil
end
-- One item: your price first, else the market. Returns copper, "you" | "auction", a label for the
-- source ("your prices", "scan", "Blizzard", "Companion file", "US avg"). market == false: yours only.
function P.Unit(id, link, name, market)
  local y = P.Yours(id, name)
  if y then return y, "you", "your prices" end
  if market == false then return nil end
  local c, rec = P.Market(id, link)
  if c then return c, "auction", rec.label, rec end   -- 1e: the record too (its house's cut, P.Profit)
  return nil
end

-- Material cost of a recipe row ({ reagents = { { itemID, name, need } } }): total copper, a source
-- label, and whether every reagent had a price. nil when nothing is known. market == false: only the
-- prices you typed (the "Use auction prices" setting off).
function P.CraftCost(row, market)
  local total, known, labels, n = 0, true, {}, 0
  for _, rg in ipairs(row and row.reagents or {}) do
    local c, _, label = P.Unit(rg.itemID, rg.link, rg.name, market)
    if c then
      total = total + c * (rg.need or 1)
      if not labels[label] then labels[label] = true n = n + 1 labels[#labels + 1] = label end
    else known = false end
  end
  if n == 0 then return nil end
  return total, (n == 1 and labels[1] or "mixed prices"), known
end

-- The Auction House keeps 5% of a sale (15% at the neutral houses in Booty Bay, Gadgetzan and Everlook).
-- the cut of the house a price CAME FROM. Every scan saves its house's kind beside its prices (realm
-- entry `house` = "faction" | "neutral", a new field; Auctions.lua Commit), and P.FromScan / P.FromHub hand it on as rec.house.
-- P.AHCut(rec) uses that house's cut; with no record (a price you typed, the Sell tab posting right now) it is the cut of the house
-- that is open now (a neutral one while it is open), as before. WoW Forever's cuts are NOT CHECKED in the game (in-game checks 4
-- and 5): the setting auctionForeverCuts ("5-15" by default: faction house 5%, neutral house 15%; "<faction>-<neutral>" in percent)
-- changes them. Classic Era keeps 5% and 15%.
P.CUTS_CHECKED = { forever = false }
if Panoply.defaults.account.auctionForeverCuts == nil then Panoply.defaults.account.auctionForeverCuts = "5-15" end
-- the faction house's and the neutral house's cut (fractions)
function P.Cuts()
  local f, n = 0.05, 0.15
  if C.IsForever() then
    local s = Panoply.db and Panoply.db.auctionForeverCuts
    local a, b
    if type(s) == "string" then a, b = s:match("^%s*(%d+%.?%d*)%s*%-%s*(%d+%.?%d*)%s*$") end
    a, b = tonumber(a), tonumber(b)
    if a and b and a < 100 and b < 100 then f, n = a / 100, b / 100 end
  end
  return f, n
end
-- the kind of house open now: "neutral" while a neutral auction house is open, else "faction"
function P.OpenHouse() return P.ahFaction == "Neutral" and "neutral" or "faction" end
function P.AHCut(rec)
  local f, n = P.Cuts()
  local house = type(rec) == "table" and rec.house or nil
  if house ~= "neutral" and house ~= "faction" then house = P.OpenHouse() end
  return house == "neutral" and n or f
end
-- Profit of selling `count` of the crafted item at its unit price, after the cut, minus the cost.
-- Returns profit (may be negative), the sale price and the cut used (1e: the cut of the house the price came from), or nil when
-- the crafted item has no known price.
function P.Profit(itemID, link, count, cost)
  if not itemID or not cost then return nil end
  local unit, _, _, rec = P.Unit(itemID, link)
  if not unit then return nil end
  count = (count and count > 0) and count or 1
  local sale = unit * count
  local cut = P.AHCut(rec)
  return math.floor(sale * (1 - cut) + 0.5) - cost, sale, cut
end
-- The text the profession window shows under a recipe: "Materials: ... (source)" and a Profit line.
-- (row.numMade = how many one craft makes, default 1.) nil when no price is known.
function P.CraftLine(row, market)
  local cost, src, known = P.CraftCost(row, market)
  if not cost then return nil end
  local out = ("Materials: %s%s (%s)"):format(C.FormatMoney(cost), known and "" or "+", src)
  if known and market ~= false and row.itemID then
    local profit, sale, cut = P.Profit(row.itemID, row.itemLink, row.numMade, cost)
    if profit then
      out = out .. ("\n%s: %s (sells for %s, after the %d%% auction house cut)"):format(profit >= 0 and "Profit" or "Loss",
        C.FormatMoney(math.abs(profit)), C.FormatMoney(sale), math.floor((cut or P.AHCut()) * 100 + 0.5))
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- Auctions redesign: the cost of one bag item, for the Sell tab's verdict and profit.
--   crafted item (Panoply Suite's recipe data says a recipe makes it): the cost to make = the materials priced by
--   P.CraftCost (the same numbers the profession window shows), divided by how many one craft makes; with
--   several recipes the cheapest one whose materials ALL have a price is used.
--   any other item: the vendor price (the sure money you give up by not vendoring).
--   a crafted item with a material that has no price anywhere: the vendor price, and `partial` says so.
-- UNVERIFIED: which bag items the recipe data covers (it is Classic 1.12 data).
-------------------------------------------------------------------------------
-- itemID -> { { prof = "Tailoring", row = { itemID, numMade, reagents = { { itemID, name, need } } } } }
local function craftedIndex()
  if P.crafted then return P.crafted end
  local idx = {}
  local PD = Panoply.ProfData
  if PD then
    for _, prof in ipairs(PD.ORDER or {}) do
      local def = PD[prof]
      for _, r in ipairs(type(def) == "table" and def.recipes or {}) do
        if r.makes and type(r.reagents) == "table" then
          local rg = {}
          for id, need in pairs(r.reagents) do rg[#rg + 1] = { itemID = id, name = PD.ItemName and PD.ItemName(id) or nil, need = need } end
          table.sort(rg, function(a, b) return a.itemID < b.itemID end)
          if #rg > 0 then
            idx[r.makes] = idx[r.makes] or {}
            table.insert(idx[r.makes], { prof = prof, row = { itemID = r.makes, numMade = (r.count and r.count > 0) and r.count or 1, reagents = rg } })
          end
        end
      end
    end
  end
  P.crafted = idx
  return idx
end
function P.ResetCrafted() P.crafted = nil end
-- Returns { cost = copper each (may be fractional), kind = "crafted" | "vendor", prof, vendor, partial }.
-- cost is nil only when the item has no vendor price either (it is then worth 0 to a vendor).
function P.CostEach(id)
  local ii = id and C.ItemInfo(id)
  local vendor = (ii and ii.sellPrice) or 0
  local out = { kind = "vendor", cost = vendor, vendor = vendor }
  local best
  for _, e in ipairs(craftedIndex()[id] or {}) do
    local total, _, known = P.CraftCost(e.row)
    if total and known then
      local each = total / e.row.numMade
      if not best or each < best.each then best = { each = each, prof = e.prof, src = select(2, P.CraftCost(e.row)) } end
    else
      out.partial, out.prof = true, e.prof       -- a recipe exists, but a material has no price: its cost is not used
    end
  end
  if best then out.kind, out.cost, out.prof, out.partial, out.src = "crafted", best.each, best.prof, nil, best.src end
  return out
end

-- Price history of one item key on this realm: { cur, t, q, hist = { { day, min, qty } ... } } with the
-- days oldest first, or nil. At most P.HISTORY_DAYS days are kept.
function P.History(key)
  local r = P.ReadRealm()
  local e = r and P.Decode(r.items[key])
  if not e or not e.cur then return nil end
  table.sort(e.hist, function(a, b) return a[1] < b[1] end)
  return e
end
-- Every item key this realm has a price for.
function P.Known()
  local r = P.ReadRealm()
  local out = {}
  for k in pairs(r and r.items or {}) do out[#out + 1] = k end
  return out
end
function P.KeyID(key) return tonumber((tostring(key):match("^(%d+)"))) end
function P.KeyName(key)
  local id = P.KeyID(key)
  local ii = id and C.ItemInfo(id)
  return ii and ii.name or (id and ("item " .. id) or tostring(key))
end

-- Your own recent postings on this realm + faction ("Your History"), newest last, capped.
function P.Mine()
  local r = P.Realm()
  r.mine = r.mine or {}
  return r.mine
end
function P.RecordPost(e)
  local m = P.Mine()
  e.t = e.t or now()
  m[#m + 1] = e
  while #m > P.MAX_MINE do table.remove(m, 1) end
end

-------------------------------------------------------------------------------
-- Formatting
-------------------------------------------------------------------------------
-- ONE money
-- text for every auction screen, the tooltip and every message. Gold with a thousands comma, one space between the parts, only the
-- parts that are not zero ("50s", "1g 5c"), never squeezed ("2599g99s99c") and never cut with "...". Trade.lua's T.MoneyText and
-- P.Money below are this.
-- The one money text (Core/Util.lua U.FormatMoney); it lives in Core so the whole add-on shares it
function P.GoldCommas(n) return Panoply.Util.GoldCommas(n) end
function P.MoneyText(c) return Panoply.Util.FormatMoney(c) end
function P.Money(c) return P.MoneyText(c) end
function P.Age(sec)
  if not sec then return "age unknown" end
  if sec < 3600 then return ("%dm ago"):format(math.max(1, math.floor(sec / 60))) end
  if sec < 86400 then return ("%dh ago"):format(math.floor(sec / 3600)) end
  local d = math.floor(sec / 86400)
  return d == 1 and "1 day ago" or ("%d days ago"):format(d)
end
function P.Date(t) return (_G.date and t and t > 0) and date("%b %d", t) or "?" end
-- how old a price is, for the line beside it: "12 minutes old", "5 hours old", "7 days old" (spec 7.2: every tooltip price shows its age)
function P.Old(sec)
  if not sec then return "age unknown" end
  sec = math.max(0, sec)
  if sec < 3600 then local m = math.max(1, math.floor(sec / 60)) return m == 1 and "1 minute old" or ("%d minutes old"):format(m) end
  if sec < 86400 then local h = math.floor(sec / 3600) return h == 1 and "1 hour old" or ("%d hours old"):format(h) end
  local d = math.floor(sec / 86400)
  return d == 1 and "1 day old" or ("%d days old"):format(d)
end

-- Stack count of the item under the tooltip, from its owner (bag slots, loot, merchant...).
function P.CountFor(tt)
  local o = tt and tt.GetOwner and C.pc(tt.GetOwner, tt)
  if type(o) ~= "table" then return 1 end
  local n = (o.entry and o.entry.count) or o.count or o.panoplyStack
  if not n and o.GetID and o.GetParent then
    local par = o:GetParent()
    local bag, slot = par and par.GetID and C.pc(par.GetID, par), C.pc(o.GetID, o)
    if bag and slot and C.SlotInfo then local si = C.SlotInfo(bag, slot) n = si and si.count end
  end
  n = tonumber(n)
  return (n and n > 1) and n or 1
end

local GREY, ORANGE, LIGHT = "|cff8f99a6", "|cffe8a04a", "|cffd9d2bf"
local function line(tt, left, right)
  if tt.AddDoubleLine then tt:AddDoubleLine(left, right, 0.85, 0.80, 0.62, 1, 1, 1) else tt:AddLine(left .. "  " .. right) end
end

-------------------------------------------------------------------------------
-- the tooltip's market price and its age.
-- The market price is the MIDDLE of the listings, never the plain mean, so a few odd listings cannot move it:
--   own scan    the saved scan's median of the each-prices, weighted by quantity (Record.lua R.Market, worked out at scan time
--               and saved with the scan; no raw listings are kept); a browse scan saves only lowest prices, and an item missing
--               from the saved scan has only its daily lows: then the trimmed average of the daily lows (P.Trimmed)
--   Blizzard    Panoply Hub's quantity-weighted middle of the house's listings (SAVEDVARS-CONTRACT "Auction prices": market)
--   companion / US avg   that file's own market figure (made outside the game; named by its source on the line)
-- With no market figure at all, the lowest buyout, and the basis says so.
-- The age always shows ("as of 2 h"): muted under 1 day, the ordinary colour up to 7 days, the warning colour and "old" over 7.
-------------------------------------------------------------------------------
P.AGE_FRESH = P.DAY          -- under this: muted
P.AGE_WARN = 7 * P.DAY       -- over this: warning colour and "old"
-- the market price of a price record: copper each, its basis ("median" | "trimmed" | "market" | "lowest"), the age of that figure
-- and how many listings it came from (own scan only)
function P.MarketOf(rec)
  if type(rec) ~= "table" then return nil end
  if rec.source == "scan" then
    -- The age shown is the scan stamp's (P.ScanStamp), the same as every auction screen's
    if rec.market and rec.market > 0 then return rec.market, "median", rec.scanAge or rec.stampAge or rec.age, rec.listings end
    if rec.avg and rec.avg > 0 then return rec.avg, "trimmed", rec.stampAge or rec.age end
    return rec.price, "lowest", rec.stampAge or rec.age
  end
  if rec.market and rec.market > 0 then return rec.market, rec.source == "hub" and "median" or "market", rec.age end
  return rec.price, "lowest", rec.age
end
P.BASIS = { median = "middle of the listings", trimmed = "trimmed average of daily lows", market = "the file's market price",
            lowest = "lowest buyout (no market figure)" }
-- "as of 15 min", "as of 2 h", "as of 3 days"; "age unknown"
function P.AsOf(sec)
  if not sec then return "age unknown" end
  sec = math.max(0, sec)
  if sec < 3600 then return ("as of %d min"):format(math.max(1, math.floor(sec / 60))) end
  if sec < 86400 then return ("as of %d h"):format(math.floor(sec / 3600)) end
  local d = math.floor(sec / 86400)
  return d == 1 and "as of 1 day" or ("as of %d days"):format(d)
end
-- the colour code for an age: muted under a day, ordinary up to 7 days, warning over 7 or when unknown
function P.AgeColour(sec)
  if not sec or sec > P.AGE_WARN then return ORANGE end
  return sec < P.AGE_FRESH and GREY or LIGHT
end
-- the age text in its colour: muted under a day, ordinary up to 7 days, warning (and "old") over 7 or when unknown
function P.AgeText(sec)
  if not sec then return ORANGE .. "age unknown|r" end
  if sec < P.AGE_FRESH then return GREY .. P.AsOf(sec) .. "|r" end
  if sec <= P.AGE_WARN then return LIGHT .. P.AsOf(sec) .. "|r" end
  return ORANGE .. P.AsOf(sec) .. ", old|r"
end
-- "Needed for": the profession plans that use the item, read from the profession guide's plans already worked out
-- (Engine/ProfGuide.lua G.plans; nothing is planned from a tooltip) and their shopping lists. Returns { "Tailoring (12)", ... }.
-- A Farm goal is not read: this branch has no Farm module that keeps goals.
function P.NeededFor(id)
  local out = {}
  local G = Panoply.ProfGuide
  local plans = G and type(G.plans) == "table" and G.plans
  if not plans or not id then return out end
  local names = {}
  for name in pairs(plans) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local c = plans[name]
    local s = type(c) == "table" and type(c.plan) == "table" and type(c.plan.shopping) == "table" and c.plan.shopping[id]
    local need = type(s) == "table" and tonumber(s.need)
    if need and need > 0 then out[#out + 1] = ("%s (%d)"):format(name, need) end
  end
  return out
end
for k, v in pairs({ tooltipAccount = true, tooltipNeeded = true }) do
  if Panoply.defaults.account[k] == nil then Panoply.defaults.account[k] = v end
end
-- The tooltip lines. Returns the number of lines added.
function P:AddLines(tt, id, link, count)
  if not Panoply.db then return 0 end
  count = count or 1
  local added = 0
  local shift = C.ShiftDown()
  if Panoply.db.tooltipVendor ~= false then
    local ii = C.ItemInfo(id)
    local sell = ii and ii.sellPrice
    local blizz = tt.shownMoneyFrames and tt.shownMoneyFrames > 0
    if sell and sell > 0 and not blizz then
      line(tt, count > 1 and ("Vendor (x%d)"):format(count) or "Vendor", P.Money(sell * count))
      added = added + 1
    end
  end
  if Panoply.db.tooltipAuction ~= false then
    local best, _, scan = P.Lookup(id, link)
    if best then
      if best.source == "scan" and not best.listed then
        -- (its age in the same colours as the market price's: muted under a day, warning over 7 days)
        line(tt, "Last seen " .. GREY .. P.Date(best.lastSeenAt) .. ", |r" .. P.AgeColour(best.age) .. P.Old(best.age) .. "|r", P.Money(best.lastSeen))
        added = added + 1
        if best.high then line(tt, "Highest recent " .. GREY .. "(30 days)|r", P.Money(best.high)) added = added + 1 end
      else
        -- the market price (the middle of the listings, P.MarketOf) with its age always shown
        local mkt, basis, mage = P.MarketOf(best)
        local tag = GREY .. best.label .. " · |r" .. P.AgeText(mage)
        local head = best.region and "US avg" or "Market price"
        if count > 1 and not shift then
          -- Money with the same spacing everywhere: "55c each · 11s", one separator, not "55c ea  11s"
          line(tt, head .. " " .. tag, P.Money(mkt) .. GREY .. " each · |r" .. P.Money(mkt * count))
        else
          line(tt, head .. " " .. tag, P.Money(mkt))
        end
        added = added + 1
        -- the lowest buyout now, when it is not the figure above (with its own age when that differs)
        if basis ~= "lowest" and best.price and best.price ~= mkt then
          local own = best.age ~= mage and (" " .. P.AgeText(best.age)) or ""
          line(tt, "  Lowest buyout" .. own, P.Money(best.price))
          added = added + 1
        end
      end
      if shift then
        local mkt, basis, _, listings = P.MarketOf(best)
        if count > 1 then line(tt, ("  Stack of %d"):format(count), P.Money((mkt or best.price) * count)) added = added + 1 end
        if basis then
          line(tt, "  Market from", GREY .. P.BASIS[basis] .. ((listings and listings > 0) and (", %d listings"):format(listings) or "") .. "|r")
          added = added + 1
        end
        local s = scan or (best.source == "scan" and best)
        local ageW = GREY .. ", " .. (best.age and P.Old(best.age) or "age unknown") .. "|r"
        if s and s.avg then line(tt, "  30-day average " .. GREY .. "(trimmed)|r", P.Money(s.avg)) added = added + 1 end
        if s and s.high and s.listed then line(tt, "  Highest recent " .. GREY .. "(30 days)|r", P.Money(s.high)) added = added + 1 end
        if best.historical then line(tt, "  Historical" .. ageW, P.Money(best.historical)) added = added + 1 end
      end
      -- Blizzard's prices always carry their credit and disclaimer (Blizzard's API terms)
      if best.source == "hub" and tt.AddLine then
        tt:AddLine(GREY .. P.HUB_TIP_CREDIT .. "|r", 1, 1, 1, true)
        tt:AddLine(GREY .. P.HUB_TIP_DISCLAIMER .. "|r", 1, 1, 1, true)
        added = added + 2
      end
    end
  end
  -- how many the account holds (Panoply.Have, Core/Inventory.lua; the bag store's saved counts, never a
  -- scan of its own), with the age of its oldest count
  if Panoply.db.tooltipAccount ~= false and Panoply.Have then
    local total, src = Panoply.Have(id, "account")
    if total and total > 0 then
      local age = src.oldest and math.max(0, now() - src.oldest) or nil
      line(tt, "On your account " .. P.AgeText(age), tostring(total))
      added = added + 1
    end
  end
  -- "Needed for: Tailoring (12)": the profession plans that use it (read only from the profession guide)
  if Panoply.db.tooltipNeeded ~= false then
    local need = P.NeededFor(id)
    if #need > 0 then
      local more = #need > 2 and (", +%d more"):format(#need - 2) or ""
      line(tt, "Needed for", (need[2] and (need[1] .. ", " .. need[2]) or need[1]) .. more)
      added = added + 1
    end
  end
  -- a price you typed with /panoply price: its own line, so the market line above stays honest
  if Panoply.db.tooltipAuction ~= false then
    local mine = P.Yours(id)
    if mine then
      line(tt, count > 1 and ("Your price (x%d)"):format(count) or "Your price", P.Money(mine * count))
      added = added + 1
    end
  end
  if added > 0 and tt.Show then tt:Show() end
  return added
end

function P:Hook()
  if self.hooked then return end
  self.hooked = C.HookItemTooltip(function(tt, id)
    local link
    if tt.GetItem then local _, l = C.pc(tt.GetItem, tt) link = l end
    P:AddLines(tt, id, link, P.CountFor(tt))
  end) or false
end
Panoply:On("PLAYER_LOGIN", function() P:Hook() C.After(5, function() P.Prune() end) end)

-- Settings rows: Auctions > Prices.
if Panoply.Bags and Panoply.Bags.options then
  local o = Panoply.Bags.options
  o[#o + 1] = { type = "heading", label = "Tooltips" }
  o[#o + 1] = { type = "check", key = "tooltipVendor", label = "Show vendor price", tip = "What a vendor pays for the item, times the stack you point at." }
  o[#o + 1] = { type = "check", key = "tooltipAuction", label = "Show auction price", tip = "The market price (the middle of the listings), the lowest buyout, the stack total and its age. Shift: more." }   -- one plain help line (Cat.HELP_MAX 110; HP_ONLY="ease:")
  o[#o + 1] = { type = "check", key = "tooltipAccount", label = "Show how many you have", tip = "How many your characters hold in their bags and banks, as last saved, and how old that count is." }
  o[#o + 1] = { type = "check", key = "tooltipNeeded", label = "Show \"Needed for\"", tip = "The profession plans whose shopping list uses the item, and how many each needs." }
  o[#o + 1] = { type = "choice", key = "priceSource", label = "Price source", values = P.SOURCES,
    tip = "Auto uses the newest of your own scan, Blizzard's free WoW Forever prices (fetched about once an hour by Panoply Hub, never older than 30 days), and the companion file; then the US average; then just the vendor price. A price you set with /panoply price always has its own line and is used for crafting costs." }
end
