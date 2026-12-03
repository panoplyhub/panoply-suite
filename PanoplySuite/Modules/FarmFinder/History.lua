-- Farm Finder: the farm history and the sharing switch. Free, no lock.
-- Saved data, NEW fields only (nothing renamed, moved or cleared):
--   PanoplySuiteCharDB.farmLog.sessions = { { id, t, item, count, kind, key, where, seconds, kills, nodes, got, value, coin }, ... }
--       the newest H.MAX sessions of this character, one when a farm session stops (Stop, a new session, logout). The companion app
--       reads this as text for its farm history page; the game only writes it.
--   PanoplySuiteCharDB.farmShare = true    the player's own choice to let the companion app share anonymous counts of this character's
--       farm log. OFF unless the player turns it on here: no default sets it, and nothing but the switch below writes it.
-- What sharing means is said on the switch in plain words. The game itself never sends anything (an add-on cannot go online); with the
-- switch on, the companion app may send counts only: mob or node type, zone, kills, drops, node visits. Never a name, realm, character
-- or GUID, and never a place inside a zone.
local ADDON, Panoply = ...
local C = Panoply.Compat
local FF = Panoply.FarmFinder
local H = {}
FF.History = H

H.MAX = 100
H.MIN_SECONDS = 60     -- a session shorter than this is not kept
H.SHARE_TITLE = "Share anonymous farm counts"
H.SHARE_TEXT = "Off unless you turn it on. When it is on, the companion app on your computer may send counts from your farm log: "
  .. "which kind of mob or node, which zone, how many kills, drops and node visits. Never your name, realm, character or where in the zone "
  .. "you were. The counts help everyone's drop rates and farm times. You can see exactly what would be sent in the companion app first."
H.SHARE_ON, H.SHARE_OFF = "Sharing is on for this character.", "Sharing is off."
-- Hide it until its data checks out: the switch is not shown anywhere. The code and the saved
-- key stay; true shows it on the Farm page again.
H.SHARE_SHOWN = false
function H.ShareShown() return H.SHARE_SHOWN == true end

local function wall() return (_G.time and _G.time()) or os.time() end

function H.ShareOn()
  local c = Panoply.cdb
  return c ~= nil and c.farmShare == true
end
function H.SetShare(on)
  local c = Panoply.cdb
  if not c then return false end
  c.farmShare = on and true or nil   -- off leaves no key at all: the same as never turned on
  Panoply:Fire("FARM_SESSION_CHANGED")
  return true
end

function H.List()
  local L = FF.Log(false)
  return L and type(L.sessions) == "table" and L.sessions or {}
end

-- one session as it stands now -> a record | nil (too short, or nothing to say). Seconds are the session's
-- ACTIVE time (no pauses, AFK or idle), value is the items by the one price rule (Value.lua) after any taken out, and the record
-- also keeps the vendor-only floor (floor, new) and the session's start (id: its saved start, so a /reload never makes two).
function H.Record(S)
  if not (S and S.on) then return nil end
  local st = S.st
  local n = S:Numbers()
  if not n or (n.elapsed or 0) < H.MIN_SECONDS then return nil end
  local t = wall()
  return { id = math.floor((st and st.started) or (t - n.elapsed)), t = math.floor(t), item = S.item, count = S.count, kind = S.kind,
    key = S.key and tostring(S.key):sub(1, 120) or nil, where = S.where and tostring(S.where):sub(1, 64) or nil, seconds = math.floor(n.elapsed),
    kills = n.kills or 0, nodes = n.nodes or 0, got = (st and st.got) or 0, value = math.floor(n.value or 0), coin = math.floor(n.coin or 0),
    floor = math.floor(n.floor or 0) }
end

-- The player's own measured farms: gold an hour comes only from these. For a source key (or
-- an item): { sessions, seconds, perHour (copper), got, gotPerHour } over every kept session of it, or nil when none is kept.
function H.Rate(key, item)
  local n, sec, total, got = 0, 0, 0, 0
  for _, s in ipairs(H.List()) do
    if type(s) == "table" and tonumber(s.seconds) and s.seconds > 0 and ((key and s.key == key) or (not key and item and s.item == item)) then
      n, sec = n + 1, sec + s.seconds
      total = total + (tonumber(s.value) or 0) + (tonumber(s.coin) or 0)
      if item and s.item == item then got = got + (tonumber(s.got) or 0) end
    end
  end
  if n == 0 or sec <= 0 then return nil end
  return { sessions = n, seconds = sec, perHour = math.floor(total / (sec / 3600)), got = got, gotPerHour = got / (sec / 3600) }
end

function H.Save(S)
  local rec = H.Record(S)
  if not rec then return nil end
  local L = FF.Log(true)
  if not L then return nil end
  if type(L.sessions) ~= "table" then L.sessions = {} end
  local list = L.sessions
  -- the same session saved again (a /reload while it ran) replaces its copy
  for i = #list, 1, -1 do if type(list[i]) == "table" and list[i].id == rec.id and list[i].item == rec.item then table.remove(list, i) end end
  list[#list + 1] = rec
  while #list > H.MAX do table.remove(list, 1) end
  return rec
end

Panoply:On("PLAYER_LOGOUT", function() if FF.Session and FF.Session.on then H.Save(FF.Session) end end)
