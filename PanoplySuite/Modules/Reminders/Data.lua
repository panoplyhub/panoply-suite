-- Reminders (0.9.9.9, PLAN 6): the numbers and words the reminders use, in one place. Nothing here reads the game.
-- Every threshold is ONE named number so it can be changed (or confirmed) without touching the logic.
local ADDON, Panoply = ...

local D = {}
Panoply.RemindersData = D

-- "Not now": how long each choice hides one line. "session" has no time: it lasts until the player logs out (never saved).
D.SNOOZE = {
  hour = { seconds = 3600, label = "1 hour" },
  day = { seconds = 86400, label = "1 day" },
  session = { seconds = nil, label = "Until I log out" },
}
D.SNOOZE_ORDER = { "hour", "day", "session" }
D.SNOOZE_DEFAULT = "hour"            -- the player's choice is the saved setting reminderSnoozeFor; nothing saved = this

-- Where the "!" sits: the edge of the player portrait (default) or Panoply's minimap button.
D.PLACES = { "portrait", "minimap" }
D.PLACE_DEFAULT = "portrait"

-- Gear needs repair: the lowest worn piece, in percent of its durability (the design's number).
-- It is not a game value: it leaves time to reach a repair vendor before a piece breaks at 0.
D.REPAIR_BELOW = 25
-- The worn slots that wear out (head, shoulders, chest, waist, legs, feet, wrists, hands, main hand, off hand, ranged) and their names.
D.REPAIR_SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }
D.SLOT_NAMES = { [1] = "Head", [3] = "Shoulders", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrists",
  [10] = "Hands", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }

-- A profession falling behind the character's level (the kind is ON by default; the two numbers are the rule and can be tuned): a profession is behind when its skill is more than PROF_BEHIND_BY points below PROF_PER_LEVEL x the character's level.
D.PROF_PER_LEVEL = 5
D.PROF_BEHIND_BY = 25

-- Gathering tracking: the game's Find spells (the same ids the guide engine and Compat use). kind = Compat's "herb" | "ore".
D.TRACKING = {
  { kind = "herb", spell = 2383, name = "Find Herbs" },
  { kind = "ore", spell = 2580, name = "Find Minerals" },
}

-- The game's pet happiness answer: 1 unhappy, 2 content, 3 happy.
D.PET_UNHAPPY = 1

-- Add-ons known to replace the game's player frame, by folder name, to NAME one when the player frame is hidden (the hidden frame
-- is the proof, not the add-on's presence). This copy names none: the sentence then gives the plain reason alone.
D.FRAME_REPLACERS = {}

-- The coarse timer: seconds between looks at what no game event announces (a "Not now" running out; the kinds marked poll). It runs
-- only while something listens for REMINDERS_CHANGED.
D.TICK = 60
-- Events are counted into one look: it runs D.SOON seconds after the LAST event (every event restarts the wait), and never later than
-- D.SOON_MAX seconds after the FIRST one, so a storm that never ends (looting, a vendor) still gets a look every D.SOON_MAX seconds.
D.SOON = 0.5
D.SOON_MAX = 5
-- "Until I log out" is kept across a /reload and ended at the next login; a week is the most it can last whatever the game says.
D.SESSION_MAX = 7 * 86400
