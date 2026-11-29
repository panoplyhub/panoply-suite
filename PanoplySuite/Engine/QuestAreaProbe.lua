-- Panoply Suite: /panoply probe questarea [questID] (WoW Forever). Own code. What the game answers about one quest's area, one short
-- line each, so a play session can settle what Engine/QuestArea.lua cannot know offline: whether the game answers for a quest that is
-- not in the log, whether "inside the area" works while no area is drawn, and whether a quest-area frame of our own can be hit-tested.
-- It only asks and prints: every call is in pcall, every answer goes through Compat.Readable ("unreadable" for a secret or an error),
-- nothing is kept, and the hit-test below is information only: nothing aims by it.
local ADDON, Panoply = ...
local C = Panoply.Compat
local G = C.G
local QA = Panoply.QuestArea

QA.PROBE_GRID = 24              -- the hit-test grid: 24 by 24 points over the map
QA.PROBE_ROWS_PER_FRAME = 4     -- grid rows asked per frame (the 576 points are spread over six frames)

local function present(path) return type(G(path)) == "function" and "present" or "missing" end

-- a value as plain text: "unreadable" for a secret, the value otherwise (tables one level deep, keys sorted)
local function text(v)
  if v ~= nil and C.Readable(v) == nil then return "unreadable" end
  local t = type(v)
  if t == "nil" then return "none" end
  if t == "number" then return (v == math.floor(v)) and tostring(v) or ("%.3f"):format(v) end
  if t == "boolean" or t == "string" then return tostring(v) end
  if t == "table" then
    local keys = {}
    for k in pairs(v) do if type(k) == "string" or type(k) == "number" then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do
      local x = v[k]
      out[#out + 1] = tostring(k) .. "=" .. (type(x) == "table" and "{...}" or text(x))
    end
    return "{" .. table.concat(out, ", ") .. "}"
  end
  return t
end
QA.ProbeText = text

-- call a game function by name: the readable answers as text, "missing" or "unreadable" (it raised)
local function ask(path, ...)
  local f = G(path)
  if type(f) ~= "function" then return "missing" end
  local res = { pcall(f, ...) }
  if not res[1] then return "unreadable" end
  local out = {}
  for i = 2, math.max(2, table.maxn(res)) do out[#out + 1] = text(res[i]) end
  return table.concat(out, ", ")
end

local function say(s) Panoply:Print(s) end

-- -> the lines printed (also returned for the tests); `done` is called with the hit-test line when that has finished
function QA:Probe(arg, done)
  local lines = {}
  local function line(s) lines[#lines + 1] = s say(s) end
  local quest = tonumber(tostring(arg or ""):match("(%d+)"))
  local from = "given"
  if not quest then
    local ok, q = pcall(self.GuideQuest, self)
    quest = ok and q or nil
    from = "the guide's"
  end
  if not quest then
    line("Quest area probe: no quest. Type /panoply probe questarea <quest number>, or stand on a guide step with a quest.")
    return lines
  end
  local pm = C.GetPlayerPos()
  line(("Quest area probe, quest %d (%s), your map %s:"):format(quest, from, text(pm)))
  for _, path in ipairs({ "C_QuestLog.GetQuestsOnMap", "C_QuestLog.GetNextWaypoint", "C_QuestLog.GetNextWaypointForMap", "C_Minimap.IsInsideQuestBlob" }) do
    line(path .. ": " .. present(path))
  end
  -- one hidden frame of ours for every probe of the session (a frame cannot be thrown away)
  local okF, frame = true, self.probeFrame
  if frame == nil then
    okF, frame = pcall(CreateFrame, "QuestPOIFrame", nil, UIParent)
    self.probeFrame = (okF and type(frame) == "table") and frame or false
  end
  local hasFrame = okF and type(frame) == "table"
  if hasFrame and frame.Hide then pcall(frame.Hide, frame) end
  local canDraw = hasFrame and type(frame.DrawBlob) == "function"
  local canHit = hasFrame and type(frame.UpdateMouseOverTooltip) == "function"
  line("QuestPOIFrame: " .. (hasFrame and "present" or "missing") .. ", DrawBlob " .. (canDraw and "present" or "missing")
    .. ", UpdateMouseOverTooltip " .. (canHit and "present" or "missing"))
  line("In your quest log (IsOnQuest): " .. ask("C_QuestLog.IsOnQuest", quest))
  -- the game's row for the quest on the player's map, every field
  local row = "none"
  if pm then
    local okL, list = pcall(function() return G("C_QuestLog.GetQuestsOnMap")(pm) end)
    if not okL or (list ~= nil and C.Readable(list) == nil) then row = "unreadable"
    elseif type(list) == "table" then
      local okR, found = pcall(function()
        for _, r in ipairs(list) do
          if C.Readable(r) == nil then return "unreadable" end
          if type(r) == "table" and C.Readable(r.questID) == quest then return text(r) end
        end
        return "none"
      end)
      row = okR and found or "unreadable"
    end
  end
  line("GetQuestsOnMap row on your map: " .. row)
  line("GetNextWaypoint: " .. ask("C_QuestLog.GetNextWaypoint", quest))
  line("GetNextWaypointForMap(your map): " .. (pm and ask("C_QuestLog.GetNextWaypointForMap", quest, pm) or "none"))
  line("IsInsideQuestBlob: " .. ask("C_Minimap.IsInsideQuestBlob", quest))
  -- DrawBlob on our own hidden frame (no area needs to show; only whether it raises)
  local drawn = false
  if canDraw then
    if frame.SetSize then pcall(frame.SetSize, frame, 1002, 668) end
    if frame.SetAlpha then pcall(frame.SetAlpha, frame, 0) end
    local okM = not pm or type(frame.SetMapID) ~= "function" or pcall(frame.SetMapID, frame, pm)
    local okD, err = pcall(frame.DrawBlob, frame, quest, true)
    drawn = okM and okD
    line("DrawBlob on a hidden frame of ours: " .. (drawn and "no error" or ("error: " .. text(tostring(err)):sub(1, 80))))
  else
    line("DrawBlob on a hidden frame of ours: not possible (no QuestPOIFrame with DrawBlob)")
  end
  if not (canHit and drawn) then
    local s = "Hit-test (information only, never used for aiming): not possible"
    line(s)
    if canDraw then pcall(frame.DrawBlob, frame, quest, false) end
    if done then done(s) end
    return lines
  end
  -- the hit-test: a 24 by 24 grid, four rows a frame; how many points hit this quest, their box and centre in map 0..1 terms
  local n, hits, minX, maxX, minY, maxY, sx, sy = self.PROBE_GRID, 0, nil, nil, nil, nil, 0, 0
  local rowAt, errors = 0, 0
  local function step()
    for _ = 1, self.PROBE_ROWS_PER_FRAME do
      if rowAt >= n then break end
      local y = (rowAt + 0.5) / n
      for i = 0, n - 1 do
        local x = (i + 0.5) / n
        local ok, q = pcall(frame.UpdateMouseOverTooltip, frame, x, y)
        q = ok and C.Readable(q) or nil
        if not ok then errors = errors + 1 end
        if q == quest then
          hits = hits + 1
          sx, sy = sx + x, sy + y
          minX, maxX = math.min(minX or x, x), math.max(maxX or x, x)
          minY, maxY = math.min(minY or y, y), math.max(maxY or y, y)
        end
      end
      rowAt = rowAt + 1
    end
    if rowAt < n then C.After(0, step) return end
    pcall(frame.DrawBlob, frame, quest, false)
    if frame.DrawNone then pcall(frame.DrawNone, frame) end
    local s
    if hits > 0 then
      s = ("Hit-test (information only, never used for aiming): %d of %d points hit; box x %.2f-%.2f, y %.2f-%.2f; centre %.2f, %.2f")
        :format(hits, n * n, minX, maxX, minY, maxY, sx / hits, sy / hits)
    else
      s = ("Hit-test (information only, never used for aiming): no point of %d hit%s"):format(n * n, errors > 0 and (" (" .. errors .. " unreadable)") or "")
    end
    say(s)
    lines[#lines + 1] = s
    if done then done(s) end
  end
  step()
  return lines
end
