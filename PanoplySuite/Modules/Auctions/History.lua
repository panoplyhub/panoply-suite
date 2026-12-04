-- Auctions: History tab. The 30 days of prices Panoply Suite keeps for every scanned item (one
-- bar per day: the lowest buyout that day) and "Your history": what you posted, from this window.
-- Reads Panoply.Prices only; nothing here talks to the auction house.
local ADDON, Panoply = ...
local C, Skin = Panoply.Compat, Panoply.Skin
local P = Panoply.Prices
local Auc = Panoply.Auctions
local Panel = Auc.Panel
local H = {}
Auc.History = H
H.LIST_W, H.ROWS = 232, 60          -- at most 60 items listed at once
-- 0.9.9.8 History names (Dec 1 2026): the list's rows are the icon-then-name rows of the other auction
-- lists (View's 26 px row: Host.ItemSlot 22 at x 4, the name at x 32), and the docked list is 360 wide so no name is cut with "...".
H.ROW_H, H.SLOT, H.SLOT_X, H.NAME_X = 26, 22, 4, 32
H.DOCK_LIST_W = 360
H.CHART_W, H.CHART_H = 360, 84
H.SCALE_W = 64                      -- the price scale's labels, left of the bars
H.SCALE_MAX = 4                     -- at most this many steps on the scale
H.CHART_Y, H.MINE_Y = -88, -214     -- the chart's top and "Your history", when the line of numbers above them is one line

local function money(c) return Panoply.Auctions.Trade and Panoply.Auctions.Trade.MoneyText(c) or C.FormatMoney(c) end
-- a day of the history is a UTC day (Prices.lua: time / DAY); its name is taken at noon UTC, so a player west of Greenwich (the US:
-- midnight UTC is the evening before) sees the same day (the chart said Nov 29 for a Nov 30 scan)
local function day(d) return (_G.date and date("%b %d", d * P.DAY + P.DAY / 2)) or tostring(d) end

-- names of the items this realm has prices for, cached per realm (item info can arrive later). Only items the game has
-- answered for are kept: { name, quality, icon }.
function H.Names()
  local k = P.Key()
  if H.cacheKey ~= k then H.cacheKey, H.names = k, {} end
  return H.names
end
-- An item's name, quality and picture: { id, name, quality, icon, pending }. The price list keeps ids only, so the name comes from
-- the game (C.ItemInfo). One the game has not sent yet is "Item 1080" (capital I, its id), drawn grey with the game's "?" until
-- it arrives (never the lowercase "item 1080" of Prices.lua P.KeyName, which stayed on the rows for good: nothing here listened).
function H.Info(key)
  local names = H.Names()
  local c = names[key]
  if c then return c end
  local id = P.KeyID(key)
  local ii = id and C.ItemInfo(id)
  if ii and ii.name then
    c = { id = id, name = ii.name, quality = ii.quality, icon = ii.icon }
    names[key] = c
    return c
  end
  return { id = id, name = id and ("Item " .. id) or tostring(key), pending = true }
end
-- Items to list: the ones whose name contains `text`; with no text, the ones you posted, then the
-- most recently seen. Returns { { key, name, price, at } ... } (at most H.ROWS).
function H.Find(text)
  text = (text or ""):lower()
  local out = {}
  local r = P.ReadRealm()
  local mine = {}
  for _, m in ipairs(P.Mine()) do mine[m.id] = true end
  for _, key in ipairs(P.Known()) do
    local info = H.Info(key)
    local n = info.name
    if text == "" or n:lower():find(text, 1, true) then
      local e = P.Decode(r.items[key])
      if e and e.cur then
        out[#out + 1] = { key = key, id = info.id, name = n, quality = info.quality, icon = info.icon, pending = info.pending,
                          price = e.cur, at = e.t or 0, mine = mine[P.KeyID(key)] }
      end
    end
  end
  table.sort(out, function(a, b)
    if text == "" then
      if (a.mine and true or false) ~= (b.mine and true or false) then return a.mine and true or false end
      if a.at ~= b.at then return a.at > b.at end
    elseif a.name ~= b.name then return a.name < b.name end
    return tostring(a.key) < tostring(b.key)
  end)
  while #out > H.ROWS do table.remove(out) end
  return out
end
-- numbers behind the chart: { days = { {day, min, qty} }, low, high, avg, now, at }
function H.Stats(key)
  local e = P.History(key)
  if not e then return nil end
  local low, high, sum = nil, 0, 0
  for _, d in ipairs(e.hist) do
    low = (not low or d[2] < low) and d[2] or low
    high = math.max(high, d[2]); sum = sum + d[2]
  end
  -- Stamp = the one scan stamp every auction screen shows (Prices.lua P.ScanStamp), inScan = it is the latest scan's
  local stamp, inScan = P.ScanStamp(e, P.ReadRealm())
  return { days = e.hist, low = low, high = high, avg = #e.hist > 0 and math.floor(sum / #e.hist + 0.5) or nil, now = e.cur, at = e.t, qty = e.q,
           stamp = stamp, inScan = inScan }
end
-- The line under the item's name.
-- Its time is the scan stamp in the Sell card's words ("10 minutes ago", Verdict.Ago), never the price's own time, which a Buy
-- search moves (it said "seen 1m ago" beside a 10-minute-old scan). An item the latest scan did not have was last seen then.
function H.SeenText(st)
  local ago = Auc.Verdict.Ago(st.stamp and math.max(0, P.Now() - st.stamp) or nil)
  if st.inScan then return ("Now %s each, seen %s"):format(money(st.now), ago) end
  return ("Last seen %s each, %s"):format(money(st.now), ago)
end
-- The scale's bottom, top and step, in copper. The
-- step is a round amount (1, 2 or 5 times a power of ten copper) so the labels read "27s", "28s"...; the range is the days' low to
-- high, widened to whole steps, never from zero (which flattened the movement). One price only: a step either side of it.
function H.Scale(low, high)
  low, high = math.floor(low or 0), math.floor(high or 0)
  if high < low then low, high = high, low end
  local step = 1
  while true do
    for _, m in ipairs({ 1, 2, 5 }) do
      local st = m * step
      local bottom, top = math.floor(low / st) * st, math.ceil(high / st) * st
      if top == bottom then top = bottom + st end
      if (top - bottom) / st <= H.SCALE_MAX then return bottom, top, st end
    end
    step = step * 10
  end
end
-- your postings of one item, newest first (at most `n`)
function H.Posts(key, n)
  local id, out = P.KeyID(key), {}
  local m = P.Mine()
  for i = #m, 1, -1 do
    if m[i].id == id then out[#out + 1] = m[i] if #out >= (n or 6) then break end end
  end
  return out
end

local function build(body, W)
  local ui = {}
  H.ui = ui
  -- The History tab of the one docked window: the list a little wider, the chart takes the rest of the width
  if W then H.LIST_W = H.DOCK_LIST_W H.CHART_W = W - H.LIST_W - 14 end
  ui.search = Panel.Box(body, H.LIST_W, 24, "Find a scanned item", function(self)
    H.query = self:GetText() or ""
    Panel:Refresh()
  end)
  ui.search:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
  -- The list's two columns are named, so its price reads as
  -- what it is (the lowest of the last scan, the "Now" of the chart)
  -- (the name's cell runs from x 32, after the picture, to 12 short of the price's: column figures need 16 px of air)
  local PX, PW = H.LIST_W - 12 - 90 - 4, 90
  local NW = PX - 12 - H.NAME_X
  H.NAME_W = NW
  ui.heads = {
    name = Auc.Host.Text(body, H.NAME_X, -32, PX - 30 - 8 - H.NAME_X, 10, "inkSoft", "label", "LEFT"),
    price = Auc.Host.Text(body, PX - 30, -32, PW + 30, 10, "inkSoft", "label", "RIGHT"),   -- (right edge on the price's)
  }
  ui.heads.name:SetText("ITEM"); ui.heads.price:SetText("LOWEST NOW")
  ui.list = Panel.List(body, H.LIST_W, 274, H.ROW_H, function(parent)
    local r = Panel.Row(parent)
    r.slot = Auc.Host.ItemSlot(r, H.SLOT)
    r.slot:SetPoint("LEFT", r, "LEFT", H.SLOT_X, 0)
    r.name = Panel.Cell(r, H.NAME_X, NW)
    r.price = Panel.Cell(r, PX, PW, "RIGHT")
    r:SetScript("OnClick", function(self) H.key = self.item.key Panel:Refresh() end)
    return r
  end)
  ui.list.sf:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -50)
  local x = H.LIST_W + 14
  ui.title = Skin.Heading(body, 15, "")
  ui.title:SetPoint("TOPLEFT", body, "TOPLEFT", x, 0)
  ui.title:SetWidth(H.CHART_W)
  ui.title.cellW = H.CHART_W
  ui.now = Panel.Note(body, H.CHART_W, 12)
  ui.now:SetPoint("TOPLEFT", body, "TOPLEFT", x, -24)
  ui.stats = Panel.Note(body, H.CHART_W, 12)
  ui.stats:SetPoint("TOPLEFT", body, "TOPLEFT", x, -44)
  ui.chart = CreateFrame("Frame", nil, body)
  ui.chart:SetSize(H.CHART_W - H.SCALE_W, H.CHART_H)
  ui.chart:SetPoint("TOPLEFT", body, "TOPLEFT", x + H.SCALE_W, H.CHART_Y)
  ui.x = x
  -- The price scale: a label and a faint line at each step (made once, placed by drawChart)
  ui.ticks, ui.grid = {}, {}
  for i = 1, H.SCALE_MAX + 1 do
    local l = Panel.Note(body, H.SCALE_W - 8, 10)
    if l.SetJustifyH then l:SetJustifyH("RIGHT") end
    if l.SetWordWrap then l:SetWordWrap(false) end
    ui.ticks[i] = l
    local g = ui.chart:CreateTexture(nil, "BORDER")
    g:SetHeight(1)
    Skin.Solid(g, Skin.colors.hairline, 0.5)
    ui.grid[i] = g
  end
  ui.base = ui.chart:CreateTexture(nil, "BORDER")
  ui.base:SetPoint("BOTTOMLEFT", ui.chart, "BOTTOMLEFT", 0, 0); ui.base:SetPoint("BOTTOMRIGHT", ui.chart, "BOTTOMRIGHT", 0, 0); ui.base:SetHeight(1)
  Skin.Solid(ui.base, Skin.colors.hairline, 1)
  ui.bars = {}
  ui.first = Panel.Note(body, 150, 11); ui.first:SetPoint("TOPLEFT", ui.chart, "BOTTOMLEFT", 0, -4)
  ui.last = Panel.Note(body, 150, 11); ui.last:SetPoint("TOPRIGHT", ui.chart, "BOTTOMRIGHT", 0, -4)
  if ui.last.SetJustifyH then ui.last:SetJustifyH("RIGHT") end
  ui.mineHead = Skin.Label(body, 12)
  ui.mineHead:SetPoint("TOPLEFT", body, "TOPLEFT", x, H.MINE_Y)
  ui.mineHead:SetText("Your history")
  ui.mine = Panel.Note(body, H.CHART_W, 11)
  ui.mine:SetPoint("TOPLEFT", ui.mineHead, "BOTTOMLEFT", 0, -4)
end

local function drawChart(ui, st)
  local n = #st.days
  local cw = H.CHART_W - H.SCALE_W
  local w = math.floor(cw / 30)
  -- The bars fill the scale from its bottom (the low, rounded down) to its top (the high, rounded up)
  local bottom, top, step
  if n > 0 then bottom, top, step = H.Scale(st.low, st.high) end
  ui.scale = n > 0 and { bottom = bottom, top = top, step = step } or nil
  local ch = H.CHART_H - 4
  for i, l in ipairs(ui.ticks) do
    local v = bottom and (bottom + (i - 1) * step)
    local g = ui.grid[i]
    if v and v <= top then
      local y = 1 + math.floor(ch * (v - bottom) / (top - bottom) + 0.5)
      l:ClearAllPoints(); l:SetPoint("RIGHT", ui.chart, "BOTTOMLEFT", -8, y)
      l:SetText(money(v)); l:Show()
      g:ClearAllPoints(); g:SetPoint("BOTTOMLEFT", ui.chart, "BOTTOMLEFT", 0, y); g:SetPoint("BOTTOMRIGHT", ui.chart, "BOTTOMRIGHT", 0, y)
      if i > 1 then g:Show() else g:Hide() end            -- the bottom one is the base line
    else l:Hide() g:Hide() end
  end
  for i = 1, math.max(n, #ui.bars) do
    local b = ui.bars[i]
    if not b then
      b = ui.chart:CreateTexture(nil, "ARTWORK")
      Skin.Solid(b, Skin.colors.accent, 0.9)
      ui.bars[i] = b
    end
    local d = st.days[i]
    if d then
      local h = math.max(2, math.floor(ch * (d[2] - bottom) / math.max(1, top - bottom) + 0.5))
      b:ClearAllPoints()
      b:SetPoint("BOTTOMLEFT", ui.chart, "BOTTOMLEFT", (30 - n + i - 1) * w + 1, 1)
      b:SetSize(w - 2, h)
      b:Show()
    else b:Hide() end
  end
end

-- Items the game has not sent yet are asked for once (the shared Panoply.Icons:Ask, as Vendor.lua's D.Resolve does), and the
-- list is drawn again when the game sends one (GET_ITEM_INFO_RECEIVED / ITEM_DATA_LOAD_RESULT, below). Only the rows drawn are
-- asked for, not every item the realm has prices for.
H.waiting = {}
function H.Ask(id)
  if not id or H.waiting[id] then return end
  H.waiting[id] = true
  Panoply.Icons:Ask(id)
end
-- a burst of answers (a page of rows arriving together) is drawn once
function H.RefreshSoon()
  if H.soon then return end
  H.soon = true
  C.After(0.1, function()
    H.soon = false
    if H.ui and Auc.Host and Auc.Host.current == "history" then Panel:Refresh() end
  end)
end
function H.OnItemInfo(id, ok)
  id = tonumber(id)
  if not (id and H.waiting[id]) then return end
  H.waiting[id] = nil
  if ok == false then return end   -- "no such item" for now: the row keeps "Item N" and asks again when it is drawn again
  H.RefreshSoon()
end
Panoply:On("GET_ITEM_INFO_RECEIVED", function(_, id, ok) H.OnItemInfo(id, ok) end)
Panoply:On("ITEM_DATA_LOAD_RESULT", function(_, id, ok) H.OnItemInfo(id, ok) end)

-- a row's name: grey while the game has not sent the item, then in its quality's color (as View.lua's rows)
local function nameColor(it)
  if it.pending then return Skin.colors.inkSoft end
  return (it.quality and it.quality >= 1) and C.QualityColor(it.quality) or Skin.colors.text
end

local function refresh(body)
  local ui = H.ui
  if not ui then return end
  ui.list:Set(H.Find(H.query), function(r, it)
    -- (while it waits, the slot shows the game's "?" even when the game could already give the picture by id: the name and
    -- the picture change together, as chosen)
    if it.pending then
      H.Ask(it.id)
      r.slot:Set(Panoply.Icons.UNKNOWN)
      r.slot.panoplyItem = it.id   -- (the item is known by its id: its tooltip under the mouse as soon as the game has it)
    else r.slot:Set(it.icon, it.quality, it.id) end
    Panel.Put(r.name, it.name)
    local c = nameColor(it)
    r.name:SetTextColor(c[1], c[2], c[3], 1)
    Panel.PutMoney(r.price, money(it.price))
    r:SetSelected(it.key == H.key)
  end)
  local st = H.key and H.Stats(H.key)
  if not st then
    Panel.Put(ui.title, H.key and H.Info(H.key).name or "Price history")
    ui.now:SetText(H.key and "No prices kept for this item on this realm." or "Pick an item on the left.")
    ui.stats:SetText("Scan the auction house to fill this in. Panoply Suite keeps up to " .. P.HISTORY_DAYS .. " days per item (at least " .. Panoply.Auctions.Record.STALE_HISTORY_DAYS .. " when its saved data is over the limit).")
    ui.chart:ClearAllPoints(); ui.chart:SetPoint("TOPLEFT", body, "TOPLEFT", ui.x + H.SCALE_W, H.CHART_Y)
    ui.mineHead:ClearAllPoints(); ui.mineHead:SetPoint("TOPLEFT", body, "TOPLEFT", ui.x, H.MINE_Y)
    drawChart(ui, { days = {}, high = 1 })
    ui.first:SetText(""); ui.last:SetText(""); ui.mine:SetText("")
    return
  end
  Panel.Put(ui.title, H.Info(H.key).name)
  ui.now:SetText(H.SeenText(st))
  ui.stats:SetText(("Low %s  -  average %s  -  high %s"):format(money(st.low or 0), money(st.avg or 0), money(st.high)))
  -- With the 360 px list the chart is narrower: big amounts put the low / average / high line on two lines, and the chart and
  -- "Your history" move down by the extra line, so the scale's top label never sits on it
  local lines, lineH = Skin.WrapMeasure(ui.stats, H.CHART_W)
  local extra = (lines and lineH and lines > 1) and math.ceil((lines - 1) * lineH) or 0
  ui.chart:ClearAllPoints(); ui.chart:SetPoint("TOPLEFT", body, "TOPLEFT", ui.x + H.SCALE_W, H.CHART_Y - extra)
  ui.mineHead:ClearAllPoints(); ui.mineHead:SetPoint("TOPLEFT", body, "TOPLEFT", ui.x, H.MINE_Y - extra)
  drawChart(ui, st)
  local d1, dn = st.days[1], st.days[#st.days]
  ui.first:SetText(d1 and day(d1[1]) or "")
  ui.last:SetText(dn and day(dn[1]) or "")
  local lines = {}
  for _, m in ipairs(H.Posts(H.key, 5)) do
    lines[#lines + 1] = ("%s: %d x %s each, %s"):format((_G.date and date("%b %d", m.t)) or "?", m.count or 1, money(m.unit or 0), Auc.Trade.HoursLabel(Auc.Trade.RowHours(m)))
  end
  ui.mine:SetText(#lines > 0 and table.concat(lines, "\n") or "Nothing posted from Panoply Suite yet.")
end

Panel:AddTab("history", "History", "Up to the last " .. P.HISTORY_DAYS .. " days of prices Panoply Suite saw for an item, and what you posted.", build, refresh)
