-- The Spells tab's "what to skip" advice for WoW Forever. Panoply Suite's own advice, rebuilt on WoW Forever's
-- own class trainer list (the bundled guide engine's GuideEngine/PanoplyGuide/QoL/ClassSpells.lua), per class and per talent spec
-- (WoW Forever's three trees, in the order of Data/ForeverTalentData.lua). ADVICE ONLY: every spell stays listed; an "optional" or
-- "skip" spell is shown with its reason and the player buys what they like.
--   optional = { [spell] = "short reason" }   worth it only sometimes
--   skip     = { [spell] = "one sentence why" } this spec has no use for it
-- class-wide lists first; a spec's own lists win over them for that spec. Every spell named here is in that class's WoW Forever trainer
-- list and is not a talent (a talent's spells are never offered without the talent): tests/lane0999_class_advice.lua checks it.
-- Read by Modules/SpecTrainer/Core.lua ST:Verdict while the shipped list is WoW Forever's. Shown only once CP.HIDDEN.spellAdvice is off
-- (Modules/ClassPages/Core.lua); until then every spell is plainly "to buy".
local ADDON, Panoply = ...

Panoply.ForeverAdvice = {
  WARRIOR = {
    optional = { ["Mocking Blow"] = "rarely needed", ["Challenging Shout"] = "for tanks", ["Intimidating Shout"] = "for escapes",
      ["Retaliation"] = "emergency only", ["Disarm"] = "against hard hitters", ["Shield Wall"] = "emergency only" },
    specs = {
      { skip = { ["Shield Block"] = "Needs a shield; Arms fights with a two-handed weapon.", ["Shield Bash"] = "Needs a shield; Arms fights with a two-handed weapon.",
          ["Revenge"] = "A tank's attack." } },
      { skip = { ["Shield Block"] = "Needs a shield; Fury fights with two weapons.", ["Shield Bash"] = "Needs a shield; Fury fights with two weapons.",
          ["Revenge"] = "A tank's attack." } },
      { optional = { ["Dual Wield"] = "not for tanks", ["Whirlwind"] = "a damage spell" } },
    },
  },
  PALADIN = {
    optional = { ["Turn Undead"] = "for undead areas", ["Seal of Justice"] = "against runners", ["Shadow Resistance Aura"] = "for some fights",
      ["Frost Resistance Aura"] = "for some fights", ["Fire Resistance Aura"] = "for some fights", ["Blessing of Sacrifice"] = "for groups" },
    specs = {
      { optional = { ["Righteous Fury"] = "for tanks" } },
      {},
      { optional = { ["Righteous Fury"] = "for tanks" } },
    },
  },
  HUNTER = {
    optional = { ["Track Undead"] = "for undead areas", ["Track Elementals"] = "rarely needed", ["Track Demons"] = "rarely needed",
      ["Track Giants"] = "rarely needed", ["Track Dragonkin"] = "rarely needed", ["Eyes of the Beast"] = "nice to have", ["Scare Beast"] = "rarely needed" },
    specs = {
      { skip = { ["Dual Wield"] = "Beast Mastery fights with a bow or gun; a melee off-hand adds little." } },
      { skip = { ["Dual Wield"] = "Marksmanship fights with a bow or gun; a melee off-hand adds little." } },
      { optional = { ["Dual Wield"] = "for melee Survival" } },
    },
  },
  ROGUE = {
    optional = { ["Pick Pocket"] = "a little extra money", ["Distract"] = "for sneaking", ["Detect Traps"] = "for dungeons", ["Disarm Trap"] = "for dungeons",
      ["Safe Fall"] = "nice to have" },
    specs = { {}, {}, {} },
  },
  PRIEST = {
    optional = { ["Mind Soothe"] = "for sneaking", ["Mind Vision"] = "nice to have", ["Levitate"] = "nice to have", ["Shackle Undead"] = "for groups",
      ["Mind Control"] = "for some fights" },
    specs = {
      {},
      {},
      { optional = { ["Prayer of Healing"] = "a healer's spell", ["Greater Heal"] = "a healer's spell" } },
    },
  },
  SHAMAN = {
    optional = { ["Far Sight"] = "nice to have", ["Water Breathing"] = "nice to have", ["Water Walking"] = "nice to have",
      ["Frost Resistance Totem"] = "for some fights", ["Fire Resistance Totem"] = "for some fights", ["Nature Resistance Totem"] = "for some fights",
      ["Sentry Totem"] = "rarely needed", ["Windwall Totem"] = "for some fights" },
    specs = {
      { optional = { ["Windfury Weapon"] = "for melee" } },
      { optional = { ["Chain Heal"] = "a healer's spell" } },
      { optional = { ["Windfury Weapon"] = "for melee" } },
    },
  },
  MAGE = {
    optional = { ["Slow Fall"] = "nice to have", ["Dampen Magic"] = "for groups", ["Amplify Magic"] = "for groups", ["Fire Ward"] = "for some fights",
      ["Frost Ward"] = "for some fights" },
    specs = { {}, {}, {} },
  },
  WARLOCK = {
    optional = { ["Sense Demons"] = "rarely needed", ["Detect Invisibility"] = "rarely needed", ["Unending Breath"] = "nice to have",
      ["Eye of Kilrogg"] = "nice to have", ["Subjugate Demon"] = "rarely needed" },
    specs = { {}, {}, {} },
  },
  DRUID = {
    optional = { ["Soothe Animal"] = "rarely needed", ["Hibernate"] = "for beasts", ["Track Humanoids"] = "nice to have", ["Challenging Roar"] = "for tanks" },
    specs = {
      { optional = { ["Shred"] = "for cat form", ["Ravage"] = "for cat form", ["Pounce"] = "for cat form", ["Maul"] = "for bear form" } },
      { optional = { ["Starfire"] = "a caster's spell", ["Hurricane"] = "a caster's spell" } },
      { optional = { ["Shred"] = "for cat form", ["Ravage"] = "for cat form", ["Pounce"] = "for cat form", ["Maul"] = "for bear form" } },
    },
  },
}
