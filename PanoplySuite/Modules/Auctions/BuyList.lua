-- Auctions: the buy list ("grocery list"), 0.9.9.9. The engine under the Shopping lists view: what a list item is (the item, how many
-- you want), what you already have, the lowest price Panoply Suite last saw with its age, and what you have bought.
--   * It is the existing Shopping list made richer, not a second list. A list is still { name, terms = { "Item name", ... } } in
--     Panoply.db.auctionLists (account wide, as the shopping lists always were: Trade.lua), and the new facts sit beside it in
--     list.items["item name"] = { id, want, bought, seen, ticked, price, priceAt }. A list saved before 0.9.9.9 has no items table:
--     every name in it counts as "want 1", so nothing a player saved is lost or changed.
--   * It sends nothing to the auction house and buys nothing. A search is still Shopping.lua's one search per click (Trade.lua,
--     Auc:Request); the purchase is still Buy.lua's two clicks. This file only reads the game's own item counts and Panoply's saved
--     prices, and keeps the list's numbers.
--   * Have: the game's own count of the item in the bags, and in the bank as far as the game knows it (the bank's contents as of
--     the last time the player opened it). Mail is not counted by the game, so a purchase waits in "bought" until the item shows up in
--     the bags: each rise of the count takes that much off "bought" (collecting the mail is that rise).
--   * Price: the lower of Panoply's saved price for the item (a scan, or a search of the Buy and Sell tabs: Prices.lua P.FromScan, its own
--     time) and the lowest price a Shopping search of this item returned (kept in the item's entry), with that price's own time.
--     Never zero: no price is nil.
local ADDON, Panoply = ...
local C = Panoply.Compat
local P = Panoply.Prices
local Auc = Panoply.Auctions
local T = Auc.Trade
local BL = {}
Auc.BuyList = BL
BL.MAX_WANT = 9999        -- the most one item can be wanted (the count box and the + button stop here)
BL.DEFAULT_WANT = 1

local function key(term) return tostring(term or ""):lower() end
local function now() return P.Now() end
local function clampWant(n)
  n = math.floor(tonumber(n) or BL.DEFAULT_WANT)
  if n < 1 then n = 1 end
  if n > BL.MAX_WANT then n = BL.MAX_WANT end
  return n
end

-------------------------------------------------------------------------------
-- What the player typed, shift-clicked or pasted: an item link, "[Name]" or a plain name
-------------------------------------------------------------------------------
-- Returns name, itemID (either may be nil). "|cff...|Hitem:2589::::|h[Linen Cloth]|h|r" -> "Linen Cloth", 2589; "[Linen Cloth]" and
-- "Linen Cloth" -> "Linen Cloth", nil. An "item:2589" with no name takes the name from the game (nil when it does not know the item).
-- No "|" code survives into the name (T.StripCodes: colours, pictures, links, new lines). A link's item id wins over its words: when the
-- game knows the item, the name is the item's own name (a link that says "Mithril Bar" for another item's id stores that item's name).
function BL.Parse(text)
  if type(text) ~= "string" then return nil end
  text = text:sub(1, T.MAX_RAW)
  local id, name = text:match("|Hitem:(%d+)[^|]*|h%[([^|]-)%]|h")
  if id then
    id = tonumber(id)
    local ii = C.ItemInfo(id)
    if ii and ii.name and ii.name ~= "" then return T.CleanTerm(ii.name), id end
    name = T.CleanTerm(name)
    if name == "" then return nil, id end
    return name, id
  end
  local bare = text:match("^%s*%[(.-)%]%s*$")
  if bare then text = bare end
  local only = text:match("^%s*item:(%d+)[:%d%-]*%s*$")
  if only then
    local ii = C.ItemInfo(tonumber(only))
    return ii and ii.name or nil, tonumber(only)
  end
  text = T.StripCodes(text):gsub("[%c^]", " "):gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return nil end
  return text, nil
end

-- the item id of a name the game already knows (an item in the bags or seen before); nil when it does not know it yet
local function idOfName(name)
  local ii = C.ItemInfo(name)
  return ii and ii.link and C.ItemIDFromLink(ii.link) or nil
end

-------------------------------------------------------------------------------
-- The saved data
-------------------------------------------------------------------------------
local function itemsOf(list)
  if type(list.items) ~= "table" then list.items = {} end
  return list.items
end
-- the entry of a term (made when it is not there yet: a list saved before 0.9.9.9 has none); nil when the term is not in the list
function BL.Entry(list, term)
  if type(list) ~= "table" or type(list.terms) ~= "table" then return nil end
  local k = key(term)
  local on
  for _, t in ipairs(list.terms) do if key(t) == k then on = true break end end
  if not on then return nil end
  local items = itemsOf(list)
  local e = items[k]
  if type(e) ~= "table" then
    e = { want = BL.DEFAULT_WANT, bought = 0 }
    items[k] = e
  end
  e.want = clampWant(e.want)
  e.bought = math.max(0, math.floor(tonumber(e.bought) or 0))
  return e
end
-- entries whose term left the list by another road (T.RemoveTerm, an import over the list) are dropped
function BL.Prune(list)
  if type(list) ~= "table" or type(list.items) ~= "table" then return 0 end
  local live, n = {}, 0
  for _, t in ipairs(list.terms or {}) do live[key(t)] = true end
  for k in pairs(list.items) do if not live[k] then list.items[k] = nil n = n + 1 end end
  return n
end

local function changed() Panoply:Fire("AUCTION_BUYLIST_CHANGED") end

-- Add an item: text is what the player typed or shift-clicked (a link, "[Name]" or a name); count is how many (1 when empty).
-- Returns true, entry; or false and a reason: "empty", "unknown item", "no list", "already on the list", "list full".
function BL.Add(list, text, count)
  if type(list) ~= "table" or list.recent or type(list.terms) ~= "table" then return false, "no list" end
  local name, id = BL.Parse(text)
  if not name or name == "" then return false, (type(text) == "string" and text:match("item:%d")) and "unknown item" or "empty" end
  name = T.CleanTerm(name)                      -- exactly the text T.AddTerm will store (trimmed, cut to MAX_TERM, no control characters)
  if name == "" then return false, "empty" end
  local k = key(name)
  for _, t in ipairs(list.terms) do if key(t) == k then return false, "already on the list" end end
  if #list.terms >= T.MAX_TERMS then return false, "list full" end
  if not T.AddTerm(list, name) then return false, "not saved" end
  local e = BL.Entry(list, name)
  if not e then   -- (cannot happen while CleanTerm and AddTerm agree; said, never an error, if they ever do not)
    list.terms[#list.terms] = nil
    return false, "not saved"
  end
  e.want = clampWant(count)
  e.id = id or idOfName(name)
  changed()
  return true, e
end

-- Take an item off the list.
function BL.Remove(list, term)
  if type(list) ~= "table" then return false end
  local k = key(term)
  for i, t in ipairs(list.terms or {}) do
    if key(t) == k then
      table.remove(list.terms, i)
      if type(list.items) == "table" then list.items[k] = nil end
      changed()
      return true
    end
  end
  return false
end

-- Set how many are wanted; returns the count kept (1 to MAX_WANT), or nil when the item is not in the list.
function BL.SetCount(list, term, n)
  local e = BL.Entry(list, term)
  if not e then return nil end
  e.want = clampWant(n)
  e.ticked = nil           -- a new count is a new question: the tick (if any) no longer says it is answered
  changed()
  return e.want
end
-- one more / one fewer (the - and + buttons: delta 1, or 10 with Shift); never below 1
function BL.Step(list, term, delta)
  local e = BL.Entry(list, term)
  if not e then return nil end
  return BL.SetCount(list, term, e.want + (tonumber(delta) or 0))
end

-- The item's id: the one saved, else the one the game knows the name by (kept once found), else nil.
function BL.ItemID(list, term)
  local e = BL.Entry(list, term)
  if not e then return nil end
  if not e.id then e.id = idOfName(term) end
  return e.id
end

-- Is the item on the list named listName (any case): by its saved id, or by its name. Makes nothing and changes nothing (the
-- Professions page asks it for its "Add to shopping list" click, so a saved list is the only truth, also after a reload).
function BL.OnList(listName, id, name)
  local k, want = key(T.CleanTerm(listName or "")), key(name and T.CleanTerm(name))
  for _, l in ipairs(Panoply.db and Panoply.db.auctionLists or {}) do
    if type(l) == "table" and type(l.name) == "string" and key(l.name) == k and type(l.terms) == "table" then
      for _, t in ipairs(l.terms) do
        if key(t) == want then return true end
        local e = type(l.items) == "table" and l.items[key(t)]
        if id and type(e) == "table" and e.id == id then return true end
      end
    end
  end
  return false
end

-------------------------------------------------------------------------------
-- What the player has
-------------------------------------------------------------------------------
-- { bags, bank, total }: the game's own counts. The bank is what the game knows of it (its contents at the last visit).
function BL.Have(id)
  if not id then return { bags = 0, bank = 0, total = 0 } end
  local bags = C.ItemCount(id, false) or 0
  local total = C.ItemCount(id, true) or 0
  if total < bags then total = bags end
  return { bags = bags, bank = total - bags, total = total }
end

-------------------------------------------------------------------------------
-- The price
-------------------------------------------------------------------------------
-- { unit, at, age, src } for an item (copper each, when it was seen, seconds ago, "scan" or "search"), or nil: no price, never zero.
-- The price is the LOWEST of the prices known (the saved scan price, the last Shopping search's price), with that price's own time:
-- a tie takes the newer. (0.9.9.9 round 2: it took the newer of the two, which could show a dearer price than one known.)
function BL.Price(entry, id)
  local best
  local function take(unit, at, src)
    unit, at = tonumber(unit), tonumber(at)
    if not unit or unit <= 0 or not at then return end
    unit = math.floor(unit + 0.5)
    if not best or unit < best.unit or (unit == best.unit and at > best.at) then best = { unit = unit, at = at, src = src } end
  end
  if id then
    local ok, rec = pcall(P.FromScan, P.ItemKey(id))
    if not ok then Panoply:Debug("auctions: buy list price", rec) end       -- reported; the row still shows "no price"
    if ok and rec then take(rec.price, rec.at, "scan") end
  end
  if entry then take(entry.price, entry.priceAt, "search") end
  if best then best.age = math.max(0, now() - best.at) end
  return best
end

-------------------------------------------------------------------------------
-- What the player bought (the game said so: Record.lua CommitBuy) and the rest
-------------------------------------------------------------------------------
-- A purchase waits in "bought" until the item appears in the bags: each rise of the count above the highest count seen while it waited
-- takes that much off. The highest count is kept (not the latest): items put in the mail or the bank and taken back are not "mail
-- collected". With nothing waiting, `seen` simply follows the count. A purchase still waiting after BOUGHT_KEEP (the game keeps mail
-- 30 days, then returns it) is dropped, so a purchase that never arrived cannot hold a row back for ever. Returns true when "bought" changed.
BL.BOUGHT_KEEP = 31 * 86400
local function sync(e, have)
  local before = e.bought or 0
  if before > 0 then
    if e.boughtAt and now() - e.boughtAt > BL.BOUGHT_KEEP then
      e.bought = 0
    elseif e.seen and have > e.seen then
      e.bought = math.max(0, before - (have - e.seen))
    end
    if e.bought > 0 then e.seen = math.max(e.seen or 0, have) else e.seen = have end
  else
    e.bought = 0
    e.seen = have
  end
  if e.bought == 0 then e.boughtAt = nil end
  return e.bought ~= before
end
function BL.Sync(list)
  local any
  for _, t in ipairs(list.terms or {}) do
    local e = list.items and list.items[key(t)]
    if type(e) == "table" and (e.bought or 0) > 0 and e.id then
      if sync(e, BL.Have(e.id).total) then any = true end
    end
  end
  return any
end
-- every list; the change notice goes out only when something shown could have changed
function BL.SyncAll()
  local any
  for _, l in ipairs(T.Lists()) do if BL.Sync(l) then any = true end end
  if any then changed() end
  return any and true or false
end

-- The player bought `count` of item `id` (one Buy and Confirm buy). Every list that has the item notes it. Returns how many lists did.
function BL.NoteBought(id, count)
  id = tonumber(id)
  count = math.floor(tonumber(count) or 0)
  if not id or count <= 0 then return 0 end
  local ii = C.ItemInfo(id)
  local nm = ii and ii.name and key(ii.name)
  local n = 0
  for _, l in ipairs(T.Lists()) do
    for _, t in ipairs(l.terms or {}) do
      local e = BL.Entry(l, t)
      if e and (e.id == id or (not e.id and nm and key(t) == nm)) then
        e.id = e.id or id
        local have = BL.Have(id).total
        sync(e, have)
        e.bought = math.min(BL.MAX_WANT, e.bought + count)
        e.boughtAt = now()
        e.seen = have
        e.ticked = nil
        n = n + 1
      end
    end
  end
  if n > 0 then changed() end
  return n
end

-- The player ticks a row by hand ("I have this"), or takes the tick off. Returns the new state.
function BL.Tick(list, term, on)
  local e = BL.Entry(list, term)
  if not e then return nil end
  if on == nil then on = not e.ticked end
  e.ticked = on and true or nil
  changed()
  return e.ticked and true or false
end

-- A Shopping search came back: its rows give the items their ids and (for an exact name) the lowest price seen now. Browse rows only
-- (WoW Forever: one row per item with its lowest price each); a row that holds the player's own auction says nothing of the lowest
-- price of OTHER sellers, so it binds the id but sets no price.
-- Read of the search (Trade.lua T:Search): WoW Forever sends SendBrowseQuery { searchString = term, sorts = {}, filters = {} }: no filter, a
-- substring match, and one browse row per item key whose minPrice is that item's lowest buyout in the whole house. A row whose name is
-- exactly a list item's name therefore IS that item's lowest price whatever the search term was (a broad "leather" search included), and
-- a rows-per-name index is built once per answer. The Classic page rows (no `browse` flag: one page of 50, not the lowest overall) set nothing.
function BL.OnResults(res)
  if type(res) ~= "table" or type(res.rows) ~= "table" then return 0 end
  local t = tonumber(res.t) or now()
  local byName = {}
  for _, row in ipairs(res.rows) do
    if row.id and row.name then
      local k = key(row.name)
      local g = byName[k]
      if not g then g = {} byName[k] = g end
      g[#g + 1] = row
    end
  end
  local n = 0
  for _, l in ipairs(T.Lists()) do
    for _, term in ipairs(l.terms or {}) do
      local g = byName[key(term)]
      if g then
        local e = BL.Entry(l, term)
        e.id = e.id or g[1].id
        -- the lowest of the rows that hold nobody's-own auction (variants of one name: the cheapest)
        local low
        for _, row in ipairs(g) do
          local u = tonumber(row.unit)
          if row.browse and not row.mine and u and u > 0 and (not low or u < low) then low = u end
        end
        if low then e.price, e.priceAt = math.floor(low + 0.5), t end
        n = n + 1
      end
    end
  end
  if n > 0 then changed() end
  return n
end

-------------------------------------------------------------------------------
-- The rows the view draws
-------------------------------------------------------------------------------
-- One row: { term, name, id, link, icon, quality, known, want, bags, bank, have, bought, remaining, state, price, priceAge, priceSrc }
--   state: "done" (ticked, or the player has all that is wanted), "waiting" (nothing left to buy: the rest is bought and in the mail),
--          "need" (still to buy: remaining is how many).
function BL.Row(list, term)
  local e = BL.Entry(list, term)
  if not e then return nil end
  local id = BL.ItemID(list, term)
  local ii = id and C.ItemInfo(id) or C.ItemInfo(term)
  local h = BL.Have(id)
  sync(e, h.total)
  -- (the name drawn is plain text: a name saved before 0.9.9.9's round 2 that carries a "|" code is drawn without it; the saved term is not touched)
  local r = { term = term, name = T.CleanTerm((ii and ii.name) or term), id = id, link = ii and ii.link, icon = ii and ii.icon, quality = ii and ii.quality,
    known = ii ~= nil, want = e.want, bags = h.bags, bank = h.bank, have = h.total, bought = e.bought, ticked = e.ticked and true or false }
  -- what is still to buy: the wanted count less what you have and less what you bought that is still in the mail
  r.remaining = math.max(0, e.want - h.total - e.bought)
  if e.ticked or h.total >= e.want then r.state = "done"
  elseif r.remaining == 0 and e.bought > 0 then r.state = "waiting"
  else r.state = "need" end
  local p = BL.Price(e, id)
  if p then r.price, r.priceAge, r.priceSrc = p.unit, p.age, p.src end   -- (no price: these three stay nil, never 0)
  return r
end

-- Every row of the list, the items still needed first (in the order the player made the list), the done ones last.
function BL.Rows(list)
  if type(list) ~= "table" or list.recent then return {} end
  BL.Prune(list)
  local open, done = {}, {}
  for _, term in ipairs(list.terms or {}) do
    local r = BL.Row(list, term)
    if r then if r.state == "done" then done[#done + 1] = r else open[#open + 1] = r end end
  end
  for _, r in ipairs(done) do open[#open + 1] = r end
  return open
end

-- Take every done row off the list. Returns how many.
function BL.ClearDone(list)
  local gone = {}
  for _, r in ipairs(BL.Rows(list)) do if r.state == "done" then gone[#gone + 1] = r.term end end
  for _, term in ipairs(gone) do BL.Remove(list, term) end
  return #gone
end

-- what is still to buy, in one line for a list: "3 items to buy, 1 waiting in the mail, 1 done"
function BL.Summary(list)
  local need, wait, done = 0, 0, 0
  for _, r in ipairs(BL.Rows(list)) do
    if r.state == "need" then need = need + 1 elseif r.state == "waiting" then wait = wait + 1 else done = done + 1 end
  end
  return need, wait, done
end

-------------------------------------------------------------------------------
-- Share a list as text, with the counts
-------------------------------------------------------------------------------
-- "Panoply Suite list^Name^Linen Cloth=20^Copper Ore": the same text Trade.lua's Export makes (Trade.lua T.Export, names only), and
-- "=N" after a name that is wanted more than once. A list whose items are all "want 1" gives exactly the old text, and the old text (names
-- only, from 0.9.9.8.1 and older) is read here as want 1 for each name. "=" followed by digits at the very end of a name is the count.
function BL.Export(list)
  if type(list) ~= "table" or type(list.terms) ~= "table" then return "" end
  local parts = { "Panoply Suite list", T.CleanTerm(list.name) }
  for _, term in ipairs(list.terms) do
    local e = (not list.recent) and BL.Entry(list, term)
    term = T.CleanTerm(term)
    -- "=N" after a name that is wanted more than once; a typed name that itself ends in "=digits" always carries its count, so it is
    -- never read back as one
    if e and (e.want ~= BL.DEFAULT_WANT or term:match("=%d+$")) then parts[#parts + 1] = term .. "=" .. e.want else parts[#parts + 1] = term end
  end
  return table.concat(parts, "^")
end
-- Read exported text into a list of that name (made when it is not there; an existing list keeps what it has, and takes the names it
-- lacked).
BL.IMPORT_MAX_TEXT, BL.IMPORT_MAX_PARTS, BL.IMPORT_MAX_PART = 30000, 300, 200   -- the most text, items and letters of one item read
-- Returns list, how many items were added, and whether part of the text was left out (it was too long, or the list was full); or nil and
-- a reason in plain words. No list is made when no line can be read as an item.
function BL.Import(text)
  if type(text) ~= "string" then return nil, "nothing to read" end
  local left = #text > BL.IMPORT_MAX_TEXT
  local parts = {}
  for p in (text:sub(1, BL.IMPORT_MAX_TEXT):gsub("[\r\n]+", "")):gmatch("[^^]+") do
    if #parts >= BL.IMPORT_MAX_PARTS + 2 then left = true break end
    parts[#parts + 1] = p:sub(1, BL.IMPORT_MAX_PART)
  end
  if parts[1] ~= "Panoply Suite list" or not parts[2] then return nil, "this is not a Panoply Suite list" end
  -- the items first (an "=N" count is read only here, in the export's own format); a line with no name in it is no item
  local items = {}
  for i = 3, #parts do
    local name, count = parts[i]:match("^(.-)=(%d+)$")
    if not name or name:gsub("%s", "") == "" then name, count = parts[i], nil end
    if (BL.Parse(name)) then items[#items + 1] = { name, count } end
  end
  if #items == 0 then return nil, "nothing could be read from that text" end
  local l = T.NewList(parts[2])
  if not l then return nil, "too many lists (" .. T.MAX_LISTS .. ")" end
  local n = 0
  for _, it in ipairs(items) do
    local ok, why = BL.Add(l, it[1], it[2])
    if ok then n = n + 1 elseif why == "list full" then left = true end
  end
  return l, n, left
end

-------------------------------------------------------------------------------
-- Listening (answers only: nothing here sends anything)
-------------------------------------------------------------------------------
Panoply:Listen("AUCTION_TRADE_SEARCH", function(res) BL.OnResults(res) end)
Panoply:On("BAG_UPDATE_DELAYED", function() BL.SyncAll() end)
