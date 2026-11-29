-- Disenchant helper, data (0.9.9.7): what an item breaks down into, by quality, item level and table.
-- Read by Modules/Disenchant/Core.lua only.
--
-- SOURCE: the VMaNGOS world database (GPL-2.0-or-later, Classic 1.12.1 build 5875): disenchant_loot_template (the
-- results, chances and counts) and item_template.disenchant_id / quality / class / inventory_type / item_level (which
-- items use which row). The same database is the source of PanoplySuite_QuestData/Professions/World.lua, key
-- `disenchant` (written by tools/build_profdata.py), which holds the green (uncommon) rows only and labels them by item
-- class alone. Where that file and this one differ, this one follows the database:
--   * World.lua lists most green "armor" ranges twice, the second time with the dust and essence chances the other way
--     round. Those second rows are the WEAPON table, used by shields and held-in-off-hand items (item class Armor, but
--     every one of the 176 green shields and 103 green off-hand items in the database uses the weapon rows).
--   * World.lua's first armor row is 5-15 and its second 10-15: the same thing (10-15 is the shield / off-hand copy).
--   * World.lua has no blue (rare) or purple (epic) rows; they are here.
-- A chance the database leaves at 0 inside a group is "the rest of the group" (100 minus the stated chances), as the
-- database's own loot rules read it; World.lua works the shards out the same way (5%, 10%, 3%).
-- Ranges are the standard five-level bands; the database's items sit in them with a handful of single exceptions
-- (two level 15 greens on the 16-20 row, four level 26 greens on the 31-35 row, one level 57 green weapon on the armor
-- row, two level 60 epics that give 1-2 crystals). A level outside every band has no row, and the helper then says nothing.
-- Counts are rolled evenly between min and max, so the expected count is (min + max) / 2.
-- Epics of level 56 and up gave a Large Brilliant Shard before Nexus Crystals existed (patch 1.9 and older); the rows
-- here are the final 1.12 state, which is what Classic 1.15 runs.
-- UNVERIFIED: these rows could not be compared with a second published table or with the live Classic 1.15 game from
-- where they were written (no web access in that session). The database is a rebuild of the 1.12 game, not Blizzard's
-- own data.
--
-- WoW Forever: no Forever disenchant table is in this repository (tools/cache has no ItemDisenchantLoot export), so no
-- Forever rows are written here and none are made up. D.FOREVER = nil makes Core.lua use the Classic rows on WoW
-- Forever and say so in the tooltip. When Forever's own rows are known, put them in D.FOREVER in the same shape.
--
-- Row: { quality (2 green, 3 blue, 4 purple), table ("armor" | "weapon"), min item level, max item level,
--        { { itemID, name, chance in percent, min count, max count }, ... most likely first } }
local ADDON, Panoply = ...
local D = {}
Panoply.DisenchantData = D

local DUST_STRANGE, DUST_SOUL, DUST_VISION, DUST_DREAM, DUST_ILLUSION = 10940, 11083, 11137, 11176, 16204
local MAGIC_L, MAGIC_G, ASTRAL_L, ASTRAL_G, MYSTIC_L, MYSTIC_G = 10938, 10939, 10998, 11082, 11134, 11135
local NETHER_L, NETHER_G, ETERNAL_L, ETERNAL_G = 11174, 11175, 16202, 16203
local GLIM_S, GLIM_L, GLOW_S, GLOW_L, RAD_S, RAD_L, BRIL_S, BRIL_L, NEXUS = 10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 20725

-- English names, used only while the game has not told us the item's own name yet
D.NAMES = {
  [10940] = "Strange Dust", [11083] = "Soul Dust", [11137] = "Vision Dust", [11176] = "Dream Dust", [16204] = "Illusion Dust",
  [10938] = "Lesser Magic Essence", [10939] = "Greater Magic Essence", [10998] = "Lesser Astral Essence", [11082] = "Greater Astral Essence",
  [11134] = "Lesser Mystic Essence", [11135] = "Greater Mystic Essence", [11174] = "Lesser Nether Essence", [11175] = "Greater Nether Essence",
  [16202] = "Lesser Eternal Essence", [16203] = "Greater Eternal Essence",
  [10978] = "Small Glimmering Shard", [11084] = "Large Glimmering Shard", [11138] = "Small Glowing Shard", [11139] = "Large Glowing Shard",
  [11177] = "Small Radiant Shard", [11178] = "Large Radiant Shard", [14343] = "Small Brilliant Shard", [14344] = "Large Brilliant Shard",
  [20725] = "Nexus Crystal",
}

local rows = {}
local function row(quality, kind, lo, hi, ...)
  local mats = {}
  for _, m in ipairs({ ... }) do mats[#mats + 1] = { id = m[1], name = D.NAMES[m[1]], chance = m[2], min = m[3], max = m[4] } end
  rows[#rows + 1] = { quality = quality, kind = kind, minIlvl = lo, maxIlvl = hi, mats = mats }
end

-- Green (uncommon) armor: mostly dust. disenchant_loot_template entries 1-11.
row(2, "armor", 5, 15, { DUST_STRANGE, 80, 1, 2 }, { MAGIC_L, 20, 1, 2 })
row(2, "armor", 16, 20, { DUST_STRANGE, 75, 2, 3 }, { MAGIC_G, 20, 1, 2 }, { GLIM_S, 5, 1, 1 })
row(2, "armor", 21, 25, { DUST_STRANGE, 75, 4, 6 }, { ASTRAL_L, 15, 1, 2 }, { GLIM_S, 10, 1, 1 })
row(2, "armor", 26, 30, { DUST_SOUL, 75, 1, 2 }, { ASTRAL_G, 20, 1, 2 }, { GLIM_L, 5, 1, 1 })
row(2, "armor", 31, 35, { DUST_SOUL, 75, 2, 5 }, { MYSTIC_L, 20, 1, 2 }, { GLOW_S, 5, 1, 1 })
row(2, "armor", 36, 40, { DUST_VISION, 75, 1, 2 }, { MYSTIC_G, 20, 1, 2 }, { GLOW_L, 5, 1, 1 })
row(2, "armor", 41, 45, { DUST_VISION, 75, 2, 5 }, { NETHER_L, 20, 1, 2 }, { RAD_S, 5, 1, 1 })
row(2, "armor", 46, 50, { DUST_DREAM, 75, 1, 2 }, { NETHER_G, 20, 1, 2 }, { RAD_L, 5, 1, 1 })
row(2, "armor", 51, 55, { DUST_DREAM, 75, 2, 5 }, { ETERNAL_L, 20, 1, 2 }, { BRIL_S, 5, 1, 1 })
row(2, "armor", 56, 60, { DUST_ILLUSION, 75, 1, 2 }, { ETERNAL_G, 20, 1, 2 }, { BRIL_L, 5, 1, 1 })
row(2, "armor", 61, 65, { DUST_ILLUSION, 75, 2, 5 }, { ETERNAL_G, 20, 2, 3 }, { BRIL_L, 5, 1, 1 })
-- Green (uncommon) weapons, shields and held-in-off-hand items: mostly essence. Entries 21-31.
row(2, "weapon", 10, 15, { MAGIC_L, 80, 1, 2 }, { DUST_STRANGE, 20, 1, 2 })
row(2, "weapon", 16, 20, { MAGIC_G, 75, 1, 2 }, { DUST_STRANGE, 20, 2, 3 }, { GLIM_S, 5, 1, 1 })
row(2, "weapon", 21, 25, { ASTRAL_L, 75, 1, 2 }, { DUST_STRANGE, 15, 4, 6 }, { GLIM_S, 10, 1, 1 })
row(2, "weapon", 26, 30, { ASTRAL_G, 75, 1, 2 }, { DUST_SOUL, 20, 1, 2 }, { GLIM_L, 5, 1, 1 })
row(2, "weapon", 31, 35, { MYSTIC_L, 75, 1, 2 }, { DUST_SOUL, 20, 2, 5 }, { GLOW_S, 5, 1, 1 })
row(2, "weapon", 36, 40, { MYSTIC_G, 75, 1, 2 }, { DUST_VISION, 20, 1, 2 }, { GLOW_L, 5, 1, 1 })
row(2, "weapon", 41, 45, { NETHER_L, 75, 1, 2 }, { DUST_VISION, 20, 2, 5 }, { RAD_S, 5, 1, 1 })
row(2, "weapon", 46, 50, { NETHER_G, 75, 1, 2 }, { DUST_DREAM, 20, 1, 2 }, { RAD_L, 5, 1, 1 })
row(2, "weapon", 51, 55, { ETERNAL_L, 75, 1, 2 }, { DUST_DREAM, 22, 2, 5 }, { BRIL_S, 3, 1, 1 })
row(2, "weapon", 56, 60, { ETERNAL_G, 75, 1, 2 }, { DUST_ILLUSION, 22, 1, 2 }, { BRIL_L, 3, 1, 1 })
row(2, "weapon", 61, 65, { ETERNAL_G, 75, 2, 3 }, { DUST_ILLUSION, 22, 2, 5 }, { BRIL_L, 3, 1, 1 })
-- Blue (rare): one shard, the same for both tables. Entries 41-49 (the database's blues start at level 20 and end at 74).
-- Epic: shards, then Nexus Crystals. Entries 61-65 (the database's epics start at level 40 and end at 92).
for _, kind in ipairs({ "armor", "weapon" }) do
  row(3, kind, 20, 25, { GLIM_S, 100, 1, 1 })
  row(3, kind, 26, 30, { GLIM_L, 100, 1, 1 })
  row(3, kind, 31, 35, { GLOW_S, 100, 1, 1 })
  row(3, kind, 36, 40, { GLOW_L, 100, 1, 1 })
  row(3, kind, 41, 45, { RAD_S, 100, 1, 1 })
  row(3, kind, 46, 50, { RAD_L, 100, 1, 1 })
  row(3, kind, 51, 55, { BRIL_S, 100, 1, 1 })
  row(3, kind, 56, 59, { BRIL_L, 100, 1, 1 })
  row(3, kind, 60, 74, { BRIL_L, 99, 1, 1 }, { NEXUS, 1, 1, 1 })
  row(4, kind, 40, 45, { RAD_S, 100, 2, 4 })
  row(4, kind, 46, 50, { RAD_L, 100, 2, 4 })
  row(4, kind, 51, 55, { BRIL_S, 100, 2, 4 })
  row(4, kind, 56, 60, { NEXUS, 100, 1, 1 })
  row(4, kind, 61, 92, { NEXUS, 100, 1, 2 })
end

D.CLASSIC = rows
D.FOREVER = nil   -- not known (see the top of this file): Core.lua uses D.CLASSIC on WoW Forever and says so
