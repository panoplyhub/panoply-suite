-- The buffs the buff button counts, per class. Read by Modules/ClassPages/BuffButton.lua.
--
-- A buff: { "<spell the button casts>", who = "group" | "self", from = "trainer:<level>" | "talent:<spec>:<row>",
--           also = { "<other aura names that count as this buff already on>" }, spec = { [n] = true } (only these specs; nil = all) }
-- A choice: { choice = "<key>", "<spell>", "<spell>", ..., who, from = { [spell] = source } }: ONE of the spells is kept up (Mage and
--           Warlock armors, a Paladin's blessing). The engine casts the player's pick (BuffButton:SetChoice) or the first one the
--           character knows; any of them on counts as the buff being up.
-- Sources are checked by tests/lane0999_class_buffs.lua: WoW Forever's
-- class trainer list in the bundled guide engine, and the Forever talent tree. "also" names are checked to be names in the Forever
-- spell table (tools/cache/forever_SpellName.csv): they are what an ally may already wear (a group version of the same buff).
-- A class with no buff list has none the button could keep up out of a fight (`none` says why).
local ADDON, Panoply = ...
local CP = Panoply.ClassPages

CP.classBuffs = {
  PRIEST = {
    { "Power Word: Fortitude", who = "group", from = "trainer:1", also = { "Prayer of Fortitude" } },
    { "Divine Spirit", who = "group", from = "trainer:30", also = { "Prayer of Spirit" } },
    { "Shadow Protection", who = "group", from = "trainer:30", also = { "Prayer of Shadow Protection" } },
    { "Inner Fire", who = "self", from = "trainer:12" },
  },
  MAGE = {
    { "Arcane Intellect", who = "group", from = "trainer:1", also = { "Arcane Brilliance" } },
    { choice = "armor", "Mage Armor", "Ice Armor", "Frost Armor", who = "self",
      from = { ["Mage Armor"] = "trainer:34", ["Ice Armor"] = "trainer:30", ["Frost Armor"] = "trainer:10" } },
  },
  DRUID = {
    { "Mark of the Wild", who = "group", from = "trainer:20", also = { "Gift of the Wild" } },
    { "Omen of Clarity", who = "self", from = "trainer:20" },
    { "Thorns", who = "self", from = "trainer:6" },
  },
  PALADIN = {
    { choice = "blessing", "Blessing of Might", "Blessing of Wisdom", "Blessing of Kings", "Salvation", who = "group",
      from = { ["Blessing of Might"] = "trainer:12", ["Blessing of Wisdom"] = "trainer:14", ["Blessing of Kings"] = "trainer:20",
        ["Salvation"] = "trainer:26" },
      also = { ["Blessing of Might"] = { "Greater Blessing of Might" }, ["Blessing of Wisdom"] = { "Greater Blessing of Wisdom" },
        ["Blessing of Kings"] = { "Greater Blessing of Kings" }, ["Salvation"] = { "Mass Salvation" } },
      -- the first pick per spec when the player has not picked: Holy keeps Wisdom up, the others Might
      first = { "Blessing of Wisdom", "Blessing of Might", "Blessing of Might" } },
    { "Righteous Fury", who = "self", from = "trainer:16", spec = { [2] = true } },
  },
  WARLOCK = {
    { choice = "armor", "Demon Armor", "Demon Skin", who = "self", from = { ["Demon Armor"] = "trainer:20", ["Demon Skin"] = "trainer:10" } },
  },
  SHAMAN = {
    { "Lightning Shield", who = "self", from = "trainer:8", spec = { [1] = true, [2] = true } },
    { "Water Shield", who = "self", from = "talent:3:3", spec = { [3] = true } },
  },
  HUNTER = {
    { "Trueshot Aura", who = "self", from = "talent:2:4", spec = { [2] = true } },
  },
  WARRIOR = { none = "A Warrior's shouts need Rage, which a Warrior does not have between fights." },
  ROGUE = { none = "A Rogue's poisons are items put on weapons, not buffs the game lets a button keep up." },
}
