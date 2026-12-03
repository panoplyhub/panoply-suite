-- Farm Finder: the WoW Forever rows of the item-first Farm table.
-- Hand-written, from the Forever fact table ONLY (each row names its
-- line there, F1..F19). Items.lua builds the table at its first use and adds these rows on WoW Forever only; Classic never sees them.
--
-- Keys: no WoW Forever item ID is known for any of these (the README gives none, and Items.lua's "Craftsman's Writ" IDs 22600+ are the
-- old Classic items, not these), so each is keyed by a stable string, never a guessed number:
--   scarce:<name>     the nine scarce materials           writ:<name>    Craftsman's Writs        crate:<name>   Waylaid Crates
--   blueprint:<name>  Blueprints                          rep:<name>     the two trade factions
-- Rows that sit on a Classic item (Mister Graphed's vendor rows) use that item's number from our own data (13468 Black Lotus, 12363 Arcane
-- Crystal). In the game an item keyed by a string is matched by its name (Items.lua FI.Learn: the first one looted gives its real ID).
--
-- Every source carries confidence = "confirmed" | "reported" | "unconfirmed" (reports = 1: a single source, said "one report") and
-- origin = "public" (a public report, not our data). No row here has a route: none of these places is in our data (routeID = nil, the
-- window shows "No route"). Scarce materials name veins, herbs and beasts of our own data by `nodes` / `bands`; Items.lua makes those rows
-- from the real profession data and keeps this file's confidence on them.
local ADDON, Panoply = ...
local FF = Panoply.FarmFinder
local FV = {}
FF.ItemsForever = FV

FV.GRAPHED = { name = "Mister Graphed", where = "Powderfuse Port, Riverglades", zone = "Riverglades", npc = 263384 }   -- F16

-- The nine scarce materials (F1: nine; F2: bonus finds from normal gathering, not nodes of their own; F3: which nodes give which is partly
-- unconfirmed). tier 1 is matched to our own low-level nodes (Apprentice range, skill 75 and under: the README's Copper/Tin/Silver for
-- Pyrite are exactly that range); higher tiers name no node (not known).
FV.SCARCE = {
  { key = "scarce:pristine-leather", name = "Pristine Leather", prof = "Skinning", tier = 1 },
  { key = "scarce:pristine-hide", name = "Pristine Hide", prof = "Skinning", tier = 2 },
  { key = "scarce:pristine-scale", name = "Pristine Scale", prof = "Skinning", tier = 3 },
  { key = "scarce:pyrite", name = "Pyrite", prof = "Mining", tier = 1,
    -- F3 names Copper, Tin and Silver only ("one report says up to Iron" is not in the fact table, so it is left out)
    nodes = { { "Copper Vein", "reported" }, { "Tin Vein", "reported" }, { "Silver Vein", "reported" } },
    info = "It turns up now and then while you mine low-level veins: public reports name Copper, Tin and Silver, and sources disagree on the exact tiers." },
  { key = "scarce:bauxite", name = "Bauxite", prof = "Mining", tier = 2 },
  { key = "scarce:pitchblende", name = "Pitchblende", prof = "Mining", tier = 3 },
  { key = "scarce:frilled-lichen", name = "Frilled Lichen", prof = "Herbalism", tier = 1 },
  { key = "scarce:rosecap", name = "Rosecap", prof = "Herbalism", tier = 2 },
  { key = "scarce:stranglevine", name = "Stranglevine", prof = "Herbalism", tier = 3 },
}
FV.TIER1_SKILL = 75   -- Apprentice range: the low-level veins, herbs and beasts a tier 1 scarce material is reported from

-- Mister Graphed's prices (F17 confirmed for beta, reported for live: shown as reported; F18 partly unconfirmed, sources conflict).
-- copper = nil where the sources disagree (the words say so instead of a number).
FV.VENDOR = {
  [13468] = { copper = 500000, confidence = "reported", words = "50g each, no stock limit (reported)" },             -- Black Lotus, F17
  [12363] = { copper = 500000, confidence = "reported", words = "50g each, no stock limit (reported)" },             -- Arcane Crystal, F17
  ["scarce:pyrite"] = { copper = 50000, confidence = "reported", words = "5g each, no stock limit (reported)" },      -- F18
  ["scarce:stranglevine"] = { copper = nil, confidence = "unconfirmed", words = "5g or 50g: sources disagree (unconfirmed)" },   -- F18
}

-- Writs and crates (F5-F13). Waylaid Crate names are stand-ins (F13: exact names unconfirmed) and say so.
FV.WRITS = {
  { key = "writ:craftsman", name = "Craftsman's Writ", quality = 3, group = "writs", sub = "Rare world drop · starts a quest",
    header = "Rare · starts a delivery quest for one crafted item", tracks = "writs",
    how = {
      { "Drops from mobs in the open world", "The writ's level follows the zone you're in", "confirmed" },          -- F5, F6
      { "Also drops in dungeons", "Alongside Waylaid Crates", "confirmed" },                                           -- F8
      { "One turn-in a day for each writ", "Different writs don't share the limit", "confirmed" },                      -- F7
      { "Pays trade reputation", "Azeroth Commerce Authority (Alliance) · Durotar Supply and Logistics (Horde)", "confirmed" },   -- F9
    },
    sources = {
      { type = "drop", title = "Any mob in a zone at your level", sub = "Treasure chests may give a better chance (one report)", level = "here",
        confidence = "confirmed" },                                                                                       -- F5, F6, F11
      { type = "dungeon", title = "Mobs and bosses in dungeons", sub = "Drop chance not known yet", confidence = "confirmed" },   -- F8
      { type = "auction", title = "Auction house, if listed", sub = "Whether writs can be traded isn't confirmed", confidence = "unconfirmed" },   -- F12
    } },
  { key = "writ:sealed-journeyman", name = "Sealed Journeyman's Writ", quality = 3, group = "writs", sub = "Opens into one writ (one report)",
    header = "Opens into one writ (one report)",
    sources = { { type = "drop", title = "Drops in the open world", sub = "Sealed writs: one report only", confidence = "unconfirmed", reports = 1 } } },   -- F10
  { key = "writ:sealed-expert", name = "Sealed Expert's Writ", quality = 3, group = "writs", sub = "Opens into one writ (one report)",
    header = "Opens into one writ (one report)",
    sources = { { type = "drop", title = "Drops in the open world", sub = "Sealed writs: one report only", confidence = "unconfirmed", reports = 1 } } },   -- F10
  { key = "crate:apprentice-herbs", name = "Waylaid Crate: Apprentice Herbs", quality = 2, group = "crates", standIn = true,
    sub = "Name stand-in · fill with herbs · Merchant's Favor", header = "Name stand-in (unconfirmed) · turned in for Merchant's Favor (reported)",
    sources = {
      { type = "dungeon", title = "Mobs and bosses in dungeons", sub = "Drop chance not known yet", confidence = "confirmed" },   -- F8
      { type = "drop", title = "Mobs in the open world", sub = "Turn in at Three Corners, Redridge (Alliance) or outside the Crossroads (Horde) (reported)",
        confidence = "reported" },                                                                                         -- F13
    } },
  { key = "crate:journeyman", name = "Waylaid Crate: Journeyman", quality = 2, group = "crates", standIn = true,
    sub = "Name stand-in · fill with materials", header = "Name stand-in (unconfirmed) · turned in for Merchant's Favor (reported)",
    sources = {
      { type = "dungeon", title = "Mobs and bosses in dungeons", sub = "Drop chance not known yet", confidence = "confirmed" },   -- F8
      { type = "drop", title = "Mobs in the open world", sub = "Turn in at Three Corners, Redridge (Alliance) or outside the Crossroads (Horde) (reported)",
        confidence = "reported" },                                                                                         -- F13
    } },
}

-- Blueprints (F14, F15)
FV.BLUEPRINTS = {
  { key = "blueprint:rock-garden", name = "Blueprint: Rock Garden", quality = 3, sub = "Relic Guardian · Mining 140 (reported)",
    header = "Blueprint · drops from the Relic Guardian · Mining 140 (reported)", skill = { "Mining", 140 },
    -- the drop is confirmed; Mining 140 is only reported (skillReported: shown with that word, never a requirement or a filter)
    sources = { { type = "mob", title = "Relic Guardian · Excavation Site: Wetlands", sub = "About 7% a kill", zone = "Wetlands",
      skill = { "Mining", 140 }, skillReported = true, confidence = "confirmed" } } },                                    -- F14
  { key = "blueprint:fishing-rack", name = "Blueprint: Fishing Rack", quality = 3, sub = "Gelihast · Blackfathom Deeps · Fishing 140",
    header = "Blueprint · drops from Gelihast in Blackfathom Deeps · Fishing 140", skill = { "Fishing", 140 },
    sources = {
      { type = "boss", title = "Gelihast · Blackfathom Deeps", sub = "About 1.1–1.3% a kill", zone = "Blackfathom Deeps", confidence = "confirmed" },   -- F15
      { type = "fishing", title = "Fishing pools", sub = "Also fished from pools; which pools isn't in our data", skill = { "Fishing", 140 },
        confidence = "confirmed" },                                                                                        -- F15
    } },
}

-- The trade factions (F9, F19). Amounts: 75 Journeyman and 125 Expert (two sources: reported), 200 Artisan (one source).
FV.REPS = {
  { key = "rep:azeroth-commerce-authority", name = "Azeroth Commerce Authority", side = "Alliance", sub = "Alliance trade faction" },
  { key = "rep:durotar-supply-and-logistics", name = "Durotar Supply and Logistics", side = "Horde", sub = "Horde trade faction" },
}
FV.REP_HOW = {
  { "Craftsman's Writs pay it", "75 for Journeyman and 125 for Expert writs; 200 for Artisan (one report)", "confirmed" },
  { "One turn-in a day for each writ", "Different writs don't share the limit", "confirmed" },
}
FV.REP_SOURCES = {
  { type = "writ", title = "Turn in Craftsman's Writs", sub = "A rare world drop that starts a delivery quest", confidence = "confirmed", item = "writ:craftsman" },
}
