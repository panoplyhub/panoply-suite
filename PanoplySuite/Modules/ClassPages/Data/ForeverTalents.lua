-- The talents WoW Forever added to the class trees, as the class pages' own WoW Forever notes name them
-- ("New in the trees: ..." in Data/Hunter.lua, Mage.lua, Priest.lua and Warlock.lua, from Blizzard's class articles as read on 8 Nov
-- 2026). The Talents tab badges these "New in Forever", with the note in the tooltip;
-- the notes moved here from the How to play text.
-- WoW Forever's trees now come from Blizzard's own tables (Modules/SpecTrainer/Data/ForeverTalentData.lua), which
-- names these talents itself, so the badge matches by our own name too (and still by the game's own name, ST:LiveTalent).
-- true = no note of its own; a string = the note.
local ADDON, Panoply = ...
local CP = Panoply.ClassPages
CP.FOREVER_TALENTS = {
  HUNTER = { ["Summon Hawk"] = "a short-lived helper, not another pet.", ["Focused Fire"] = true, ["Lone Wolf"] = true, ["Sniper Shot"] = true,
    ["Strider Kick"] = true, ["Expose Prey"] = true, ["Lacerating Strikes"] = true },
  MAGE = { ["Arcane Blast"] = true, ["Missile Barrage"] = true, ["Heating Up"] = true,
    ["Ice Lance"] = "it shares an 8-second cooldown with Fire Blast, so you get one or the other.", ["Fingers of Frost"] = true },
  PRIEST = { ["Soul Warding"] = true, ["Penance"] = true, ["Divine Aegis"] = true, ["Prayer of Mending"] = true, ["Litany of Light"] = true,
    ["Devouring Contagion"] = true },
  WARLOCK = { ["Wrack"] = true, ["Pandemic"] = true, ["Demonic Brand"] = true, ["Demonic Knowledge"] = true, ["Demonic Pact"] = true,
    ["Bane of Havoc"] = true, ["Incinerate"] = true },
}
