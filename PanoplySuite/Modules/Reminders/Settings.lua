-- Reminders (0.9.9.9): the settings. One "Reminders" section in Home's gear: where the small ! sits, how long "Not now" hides a line,
-- and one switch for each of the nine reminders.
--
-- The switches are SHARED WITH ALERTS: talent points, spells to buy, bags nearly full and auctions are alerts of the
-- shared registry (Core/Alerts.lua), each with its switch in its own page's Alerts section; the switch here IS that switch (the same
-- saved key, Panoply.Reminders:SetOn writes it), so nothing is told twice and nothing is switched in two places that disagree. Those
-- four are drawn here as custom rows (the catalogue gives every key exactly one home: the Alerts sections). The other five
-- (tracking, gear upgrade, repair, pet, profession behind) have switches of their own, real rows here.
-- Two reminders are NOT here and not built: class supplies low, new recipes at the trainer (Panoply cannot know them for certain).
local ADDON, Panoply = ...
local C = Panoply.Compat
local Skin = Panoply.Skin
local SUI, Cat = Panoply.SettingsUI, Panoply.Catalog
local R, D = Panoply.Reminders, Panoply.RemindersData

local ST = {}
Panoply.ReminderSettings = ST

-- the switches in the design's order: { kind, the words on the row, the plain line when the mouse rests on it }
ST.SWITCHES = {
  { "talentPoints", "Talent points not spent", "Tell me when I have talent points to spend." },
  { "tracking", "Gathering tracking not on", "Tell me when Find Herbs or Find Minerals is off, with a button that turns it on." },
  { "spellsToBuy", "Spells not bought yet for my build", "Tell me when the trainer has spells for my chosen build." },
  { "gearUpgrade", "A gear upgrade sitting in my bags", "Tell me when something in my bags beats what I wear." },
  { "professionBehind", "A profession falling behind my level", "Tell me when a profession is more than 25 points below 5 times my level." },
  { "bagsFull", "Bags nearly full", "Tell me when I have fewer than 3 free bag slots." },
  { "repair", "Gear needs repair", "Tell me when a worn piece is at 25 percent durability or less." },
  { "petUnhappy", "Hunter pet unhappy", "Tell me when my pet is unhappy." },
  { "auctions", "Auctions sold, undercut or expired", "Tell me about auctions that sold, were undercut or ran out." },
}

ST.INTRO = "A small yellow ! shows when something needs you. It hides in a fight, and it never does anything for you: every button waits for your click."
ST.NOT_NOW_TIP = "How long a line stays away after you press Not now."

-- the saved keys of the choices and of the switches that are not alerts
ST.KEYS = { "reminderPlace", "reminderSnoozeFor", "reminderTracking", "reminderGearUpgrade", "reminderRepair", "reminderPetUnhappy",
  "reminderProfessionBehind" }

-------------------------------------------------------------------------------
-- The choices (the catalogue turns each into a row of buttons)
-------------------------------------------------------------------------------
SUI.choices.reminderPlace = { label = "Where the ! sits", values = { "portrait", "minimap" },
  names = { portrait = "On my portrait", minimap = "On the minimap" },
  tip = "On the edge of your player portrait (default), or by Panoply's minimap button.",
  get = function() return (Panoply.db and Panoply.db.reminderPlace == "minimap") and "minimap" or "portrait" end,
  set = function(v) R:SetPlace(v) end }
SUI.choices.reminderSnoozeFor = { label = "\"Not now\" hides a line for", values = D.SNOOZE_ORDER,
  names = { hour = D.SNOOZE.hour.label, day = D.SNOOZE.day.label, session = D.SNOOZE.session.label },
  tip = ST.NOT_NOW_TIP,
  get = function() return R:SnoozeFor() end,
  set = function(v) if D.SNOOZE[v] then Panoply:SetOption("reminderSnoozeFor", v) end end }
Cat.CHOICE_DEFAULTS.reminderPlace = D.PLACE_DEFAULT
Cat.CHOICE_DEFAULTS.reminderSnoozeFor = D.SNOOZE_DEFAULT

-------------------------------------------------------------------------------
-- The switches that are not alerts: real rows (the catalogue's checks)
-------------------------------------------------------------------------------
local OWN = {}
for _, s in ipairs(ST.SWITCHES) do
  local kind = R.kinds[s[1]]
  if kind and not kind.alertKind then
    OWN[s[1]] = true
    SUI.items[#SUI.items + 1] = { kind.setting, s[2], s[3] }
  end
end

-------------------------------------------------------------------------------
-- The switches that are alerts: the Alerts' own switches, drawn here too
-------------------------------------------------------------------------------
local function mirrorRow(kindKey, label, tip)
  return { type = "custom", id = "info:reminderSwitch:" .. kindKey, label = label, tip = tip, help = tip,
    build = function(parent, x, y, width, ink)
      local w = Skin.Check(parent, label, { get = function() return R:IsOn(kindKey) end, set = function(v) R:SetOn(kindKey, v) end },
        nil, tip, ink)
      w:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, y)
      local _, ch = w:FitLabel(width - 40 - 30)
      return w, y - math.max(24, ch + 6)
    end }
end

-- what the settings say when another add-on has replaced the game's player frame (nothing when it has not); and the portrait choice
-- is dimmed then (it stays clickable: the choice is remembered, the mark simply goes by the minimap button meanwhile)
local function placeNoteRow()
  return { type = "custom", id = "info:reminderPlaceNote", label = "Where the ! sits: note",
    tip = "Shown when another add-on has replaced the game's player frame.",
    build = function(parent, x, y, width)
      local inner = width - 40
      local p = R:Place()
      local fs = Skin.Ink(parent, 11, Skin.colors.warn)
      fs:SetWidth(inner - 4)
      fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 4, y)
      local seg
      pcall(function()
        for _, ch in ipairs({ parent:GetChildren() }) do
          if type(ch) == "table" and ch.opts and ch.opts.label == SUI.choices.reminderPlace.label and ch.buttons then seg = ch end
        end
      end)
      function fs:Refresh()
        local pl = R:Place()
        fs:SetText(pl.replaced and pl.why or "")
        if pl.replaced then fs:Show() else fs:Hide() end
        if seg and seg.buttons[1] and seg.buttons[1].SetDimmed then seg.buttons[1]:SetDimmed(pl.replaced and true or false) end
      end
      fs:Refresh()
      if not p.replaced then fs:Hide() return fs, y end
      local h = math.ceil(Skin.TextHeight(fs, inner - 4))
      fs:SetHeight(h)
      return fs, y - h - Skin.SP.m
    end }
end

-------------------------------------------------------------------------------
-- The section on Home's gear
-------------------------------------------------------------------------------
function ST.Rows()
  local rows = {
    { type = "readout", id = "info:reminderIntro", text = function() return ST.INTRO end },
    "reminderPlace",
    placeNoteRow(),
    "reminderSnoozeFor",
    { type = "heading", id = "reminderShowHeading", label = "Show a reminder when" },
  }
  for _, s in ipairs(ST.SWITCHES) do
    local kind = R.kinds[s[1]]
    if kind then
      if kind.alertKind then rows[#rows + 1] = mirrorRow(s[1], s[2], s[3])
      else rows[#rows + 1] = { kind.setting, s[2], tip = s[3] } end
    end
  end
  return rows
end

function ST.AddSection()
  local page = Cat.home
  if not page then return false end
  page.sections = page.sections or {}
  for _, sec in ipairs(page.sections) do if sec.key == "reminders" then return true end end
  page.sections[#page.sections + 1] = { key = "reminders", title = "Reminders",
    text = "The small ! that shows when something needs you, and which reminders it counts.", rows = ST.Rows() }
  if Cat.WORDS then
    Cat.WORDS.reminderPlace = "reminders exclamation mark bang portrait minimap where place"
    Cat.WORDS.reminderSnoozeFor = "reminders not now snooze hide hour day log out"
    Cat.WORDS.reminderTracking = "reminders gathering tracking find herbs minerals"
    Cat.WORDS.reminderGearUpgrade = "reminders gear upgrade bags better item"
    Cat.WORDS.reminderRepair = "reminders repair durability broken gear"
    Cat.WORDS.reminderPetUnhappy = "reminders hunter pet unhappy feed happiness"
    Cat.WORDS.reminderProfessionBehind = "reminders profession behind level skill"
  end
  Cat.reg = nil
  return true
end
ST.AddSection()

-- a profile carries these settings (the four alerts' keys are carried by the Alerts' own list)
if Panoply.Profiles and Panoply.Profiles.AddKeys then Panoply.Profiles:AddKeys(ST.KEYS) end
