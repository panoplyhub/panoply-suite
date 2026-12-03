-- Farm Finder: the "farm" plan. A farm plan comes in the plans file like every other plan (Engine/Plans.lua
-- reads and checks the file; this file is what that reader asks about a plan of type "farm"). It is compact, like a profession plan:
--   { type = "farm", item = <item id>, count = <how many, 1..FP.MAX_COUNT>, source = "<a source key of FF.Sources>" (optional),
--     home = "farm" (optional), steps = {} (or left out) }
-- The source key is the one FF.Sources gives that source ("pdcamp:<area>:<zone>" for a mob camp of our data, "nodes:<node>:<map>" for a
-- node area), so the farm guide is the same one Farm this opens. Taking the plan on saves the goal "have count of item" for this
-- character; the farm guide opens at once when the game is ready, else Open Farm opens it (the Plans page's button). A source this
-- game does not list (the data differs) opens the Farm page for the item instead, and says so. Nothing is gathered, bought or moved.
-- No text of the plan is ever run or used as a pattern; the source is only compared with the keys of the item table's sources
-- (Planner.lua PL.Row, Items.lua FI.PlanRow; the keys are the ones FF.Sources made, unchanged).
local ADDON, Panoply = ...
local FF = Panoply.FarmFinder
local FP = {}
FF.PlanFarm = FP

FP.MAX_COUNT = 1000
FP.MAX_SOURCE = 120
FP.MAX_INT = 2147483647
FP.LINE_BAD = "This farm plan cannot be read (it needs an item and how many)."
FP.LINE_OPEN = "Its goal is saved. Press Open Farm to start the farm guide."
FP.LINE_NO_SOURCE = "That source is not in this game's list, so the Farm page shows every source of the item instead."

local function whole(v, lo, hi) return type(v) == "number" and v == math.floor(v) and v >= lo and v <= hi end

-- the fields of a farm plan, checked, into out (Plans.Clean)
function FP.Clean(plan, out)
  local item, count, source = rawget(plan, "item"), rawget(plan, "count"), rawget(plan, "source")
  out.item = whole(item, 1, FP.MAX_INT) and item or nil
  out.count = whole(count, 1, FP.MAX_COUNT) and count or nil
  local P = Panoply.Plans
  out.source = (type(source) == "string" and #source <= FP.MAX_SOURCE and P and P.Text) and P.Text(source, FP.MAX_SOURCE) or nil
  if out.source == "" then out.source = nil end
  return out
end

-- Plans:Judge for a farm plan -> true, { item, count, source } | false, why, "no"
function FP.Judge(rec)
  local plan = rec.plan
  if not (plan and plan.item and plan.count) then return false, FP.LINE_BAD, "no" end
  return true, { item = plan.item, count = plan.count, source = plan.source }
end

-- the row of the plan's source, when this game lists it and a guide can be made for it
local function row(got)
  if not got.source then return nil end
  local r = FF.Planner.Row(got.item, got.source)   -- from the one item table
  if r and r.available and (r.guideable or r.kind == "auction") then return r end
  return nil
end

-- start the farm guide: true | false, why
function FP.Start(got)
  local r = row(got)
  if not r then return false, got.source and FP.LINE_NO_SOURCE or nil end
  local gid, why = FF.Planner:Start(got.item, got.count, r)
  if not gid then return false, why end
  return true
end

-- Plans:Activate for a farm plan: the goal is saved, and the guide opens when it can. Sets rec.status / rec.reason.
function FP.Activate(rec, got)
  FF.SetGoal(got.item, got.count)
  rec.status = "taken"
  local p = FF.PG()
  local ready = p and (not p.IsLoggedIn or p.IsLoggedIn())
  local ok, why = false, nil
  if ready then ok, why = FP.Start(got) end
  rec.reason = ok and nil or (why == FP.LINE_NO_SOURCE and why or FP.LINE_OPEN)
  return true
end

-- the Plans page's Open Farm: the Farm page for the item, and the farm guide when the source is listed
function FP.OpenHome(rec)
  local plan = rec and rec.plan
  if not (plan and plan.item) then
    local M = Panoply.Menu
    if M and M.Open then M:Open("farm") end
    return
  end
  FF:Open(plan.item, plan.count, "plan")
  local ok, why = FP.Start({ item = plan.item, count = plan.count or 1, source = plan.source })
  if not ok and why then rec.reason = why end
end

-- the plan in our words (the card's detail line and the chat line when it was taken on)
function FP.Detail(plan)
  if not (plan and plan.item and plan.count) then return nil end
  return ("Farm %d x %s."):format(plan.count, FF.ItemName(plan.item))
end
function FP.TookLine(rec)
  local d = FP.Detail(rec.plan) or ""
  return ("Farm plan taken on: %s. %s The goal is saved on the Farm page."):format(rec.title, d)
end
