# PanoplySuite_QuestData - NOTICE

PanoplySuite_QuestData is distributed under the GNU General Public License, version 3 only, like the
rest of Panoply Suite. It includes the third-party components listed below.

| Component | Copyright holder | Licence | Licence file |
| --- | --- | --- | --- |
| PanoplySuite_QuestData: its own code, record formats and hand-written data | Copyright (C) 2026 Ostrowski Holdings LLC | GPL-3.0-only | `LICENSE` |
| VMaNGOS world database, content patch 1.12 (https://github.com/vmangos/core). The files under `Data/`, `Professions/`, `Gathering/`, `Trainers/`, `Maps/`, `Loot/` and `Gear/` are derived from it: filtered, converted to map coordinates and re-encoded as compact records | Copyright (c) the VMaNGOS contributors | GNU GPL version 2 or any later version; used here under version 3 | `LICENSE` |
| World of Warcraft client tables (map, area, race, lock and spell facts), as CSV exports from https://wago.tools | Blizzard Entertainment | Game facts; World of Warcraft (c) Blizzard Entertainment | None |
| Farming routes and farming spots (`Gathering/PublicRoutes.lua`), from public farming guides by almarsguides.com, bytetavern.com, classic.goldgoblin.net, method.gg, rankedboost.com, thegamer.com, warcrafttavern.com, wow-professions.com, wowfdb.com and wowhead.com; the pages are listed under "Farming routes" below, and each route names its site in the game | The named publishers | Facts used with credit | None |
| Profession leveling plans (`Professions/Published.lua`): the published WoW Forever leveling guides of wow-professions.com, one per profession; the pages are listed under "Profession plans" below, and the Professions page names the site in the game with the plan. Taken from each page: each step's skill range, the recipe, how many to make and its materials, each alternative (one the page gives in a sentence too), and for gathering and fishing the zones and what to gather; who the page says teaches each rank and who it says sells what, with the level and price it gives for a rank; and the page's other tables as they are (their headings, column names and cells in the page's own words; not their price columns), whose "Sold by" and "Drops from" cells the Professions page shows beside a recipe to buy. None of the pages' other wording, and none of their pictures | wow-professions.com | Facts and tables used with credit | None |
| Who teaches and sells what for the professions (`Professions/People.lua`): who teaches each profession rank, who teaches each recipe, who sells each item, and where each of them stands. Read from the profession guides of Polestar, by the Polestar authors (https://github.com/fitzforge/polestar; credited in full in `PanoplySuite/NOTICE.md`), which Panoply Suite bundles (`PanoplySuite/GuideEngine/PanoplyGuide_Guides/`): ids, names, maps and map positions only, none of the guides' wording. The Professions page uses it wherever the published guide above says nothing, and for where a person stands | Copyright (c) 2026 The Polestar authors, and the data sources its guide data names | GPL-3.0-only; the guide data's own notices | `LICENSE-DATA.txt` in `PanoplySuite/GuideEngine/PanoplyGuide_Guides/` (shipped with Panoply Suite) |

All game facts belong to Blizzard Entertainment.

## Profession plans

Profession guides courtesy of wow-professions.com (https://www.wow-professions.com/forever). The plan the Professions page
shows for a profession is that site's published WoW Forever leveling guide for it:

- From public guides by wow-professions.com:
  - https://www.wow-professions.com/forever/alchemy-leveling-guide
  - https://www.wow-professions.com/forever/blacksmithing-leveling-guide
  - https://www.wow-professions.com/forever/cooking-leveling-guide
  - https://www.wow-professions.com/forever/enchanting-leveling-guide
  - https://www.wow-professions.com/forever/engineering-leveling-guide
  - https://www.wow-professions.com/forever/first-aid-leveling-guide
  - https://www.wow-professions.com/forever/fishing-leveling-guide
  - https://www.wow-professions.com/forever/herbalism-leveling-guide
  - https://www.wow-professions.com/forever/leatherworking-leveling-guide
  - https://www.wow-professions.com/forever/mining-leveling-guide
  - https://www.wow-professions.com/forever/skinning-leveling-guide
  - https://www.wow-professions.com/forever/tailoring-leveling-guide

## Farming routes

The farming routes and farming spots in `Gathering/PublicRoutes.lua` come from public guides: the route pictures on these
pages, each matched to the game's zone map and its line or marked spots turned into map points, and the stops that
wowfdb.com (WoW Forever DB) publishes as text. The routes are the guide authors' work, credited here and named in the
game ("Route from <site>"). Where a guide marks only beast places (rankedboost.com), the places are theirs and the order and the
walked line are ours; the game says so ("Spots from <site>, our order"). The same for a herb or ore whose guide gives growing
places (wowfdb.com's growth areas) or marked spots and no line. Where a guide marks a circle of mobs or beasts, the stops inside it are our
own spawn places. The loops said to be "Classic places, our order" are no guide's: they are our own data.

- From public guides by almarsguides.com:
  - https://almarsguides.com/wow/farming/classic/clothlocations/mageweave/hinterlandselitetrolls/
  - https://almarsguides.com/wow/farming/classic/clothlocations/runecloth/azsharasatyrs/
  - https://almarsguides.com/wow/farming/classic/clothlocations/runecloth/burningsteppesblackrockorcs/
  - https://almarsguides.com/wow/farming/classic/clothlocations/runecloth/easternplaguelandstyrshand/
  - https://almarsguides.com/wow/farming/classic/clothlocations/runecloth/felwoodsatyrs/
  - https://almarsguides.com/wow/farming/classic/clothlocations/runecloth/wplfelstonefield/
  - https://almarsguides.com/wow/farming/classic/otherlocations/azsharagoldenpearls/
  - https://almarsguides.com/wow/farming/classic/otherlocations/elementalfire/
  - https://almarsguides.com/wow/farming/classic/otherlocations/essenceofair/
  - https://almarsguides.com/wow/farming/classic/otherlocations/essenceofearth/
  - https://almarsguides.com/wow/farming/classic/otherlocations/essenceofwater/
  - https://almarsguides.com/wow/farming/classic/otherlocations/ungorostoneguardian/
  - https://almarsguides.com/wow/farming/classic/skinninglocations/heavyleather/feralasspritedarteregg/
  - https://almarsguides.com/wow/farming/classic/skinninglocations/mediumleather/crimsonwhelpling/
  - https://almarsguides.com/wow/farming/classic/skinninglocations/thickleather/hinterlandsturtles/
- From public guides by bytetavern.com:
  - https://bytetavern.com/arcane-crystal-farming-classic/
  - https://bytetavern.com/best-rugged-leather-farm-spots/
  - https://bytetavern.com/best-thick-leather-farm-spots/
  - https://bytetavern.com/black-lotus-farming-guide/
  - https://bytetavern.com/classic-medium-leather-farming/
  - https://bytetavern.com/dark-iron-ore-farming-guide/
  - https://bytetavern.com/farming-mageweave-cloth-in-vanilla/
  - https://bytetavern.com/farming-runecloth-in-silithus/
  - https://bytetavern.com/felcloth-farming/
  - https://bytetavern.com/mithril-farming-routes-classic/
  - https://bytetavern.com/mountain-silversage-farming-guide/
  - https://bytetavern.com/silk-cloth-farming/
  - https://bytetavern.com/thorium-farm-routes-classic/
  - https://bytetavern.com/vanilla-heavy-leather-farming/
  - https://bytetavern.com/wow-forever-briarthorn-farming/
  - https://bytetavern.com/wow-forever-bruiseweed-farming/
  - https://bytetavern.com/wow-forever-herb-farming/
  - https://bytetavern.com/wow-forever-herbalism-leveling-guide/
  - https://bytetavern.com/wow-forever-light-leather-farming/
  - https://bytetavern.com/wow-forever-linen-cloth-farming/
  - https://bytetavern.com/wow-forever-mageroyal-farming/
  - https://bytetavern.com/wow-forever-mining-leveling-guide/
  - https://bytetavern.com/wow-forever-ore-farming/
  - https://bytetavern.com/wow-forever-skinning-leveling-guide/
  - https://bytetavern.com/wow-forever-wool-cloth-farming/
- From public guides by classic.goldgoblin.net:
  - https://classic.goldgoblin.net/en/farmguides/farming-blindweed
  - https://classic.goldgoblin.net/en/farmguides/farming-briarthorn/
  - https://classic.goldgoblin.net/en/farmguides/farming-dark-iron-ore/
  - https://classic.goldgoblin.net/en/farmguides/farming-dreamfoil
  - https://classic.goldgoblin.net/en/farmguides/farming-fadeleaf/
  - https://classic.goldgoblin.net/en/farmguides/farming-ghost-mushroom
  - https://classic.goldgoblin.net/en/farmguides/farming-golden-sansam
  - https://classic.goldgoblin.net/en/farmguides/farming-gravemoss/
  - https://classic.goldgoblin.net/en/farmguides/farming-gromsblood
  - https://classic.goldgoblin.net/en/farmguides/farming-icecap
  - https://classic.goldgoblin.net/en/farmguides/farming-iron-ore/
  - https://classic.goldgoblin.net/en/farmguides/farming-liferoot/
  - https://classic.goldgoblin.net/en/farmguides/farming-mithril-ore/
  - https://classic.goldgoblin.net/en/farmguides/farming-plaguebloom
  - https://classic.goldgoblin.net/en/farmguides/farming-stranglekelp/
  - https://classic.goldgoblin.net/en/farmguides/farming-tin-ore/
  - https://classic.goldgoblin.net/en/farmguides/farming-wild-steelbloom/
- From public guides by method.gg:
  - https://www.method.gg/wow-classic/black-lotus-farming-guide-for-wow-classic
  - https://www.method.gg/wow-forever/herbalism-in-wow-forever-leveling-guide-herbalism-items-enchants-trainers
- From public guides by rankedboost.com:
  - https://rankedboost.com/world-of-warcraft/forever/professions/mining-leveling/
  - https://rankedboost.com/world-of-warcraft/forever/professions/skinning-leveling/
- From public guides by thegamer.com:
  - https://www.thegamer.com/world-of-warcraft-classic-best-level-60-herbing-routes/
- From public guides by warcrafttavern.com:
  - https://www.warcrafttavern.com/wow-classic/guides/cloth-farming/
  - https://www.warcrafttavern.com/wow-classic/guides/gold/
  - https://www.warcrafttavern.com/wow-classic/guides/mining-1-300/
- From public guides by wow-professions.com:
  - https://www.wow-professions.com/classic/tin-ore-farming
  - https://www.wow-professions.com/forever/heavy-leather-farming
  - https://www.wow-professions.com/forever/herbalism-leveling-guide
  - https://www.wow-professions.com/forever/light-leather-farming
  - https://www.wow-professions.com/forever/medium-leather-farming
  - https://www.wow-professions.com/forever/mining-leveling-guide
  - https://www.wow-professions.com/forever/rugged-leather-farming
  - https://www.wow-professions.com/forever/thick-leather-farming
  - https://www.wow-professions.com/forever/wool-cloth-farming
- From public guides by wowfdb.com:
  - https://wowfdb.com/professions/herbalism/route/
  - https://wowfdb.com/professions/mining/route/
- From public guides by wowhead.com:
  - https://www.wowhead.com/classic/guide/classic-herbalism-best-farming-basics-early-herbs
  - https://www.wowhead.com/classic/guide/classic-herbalism-best-farming-high-end-herbs
  - https://www.wowhead.com/classic/guide/classic-mining-best-farming-basics-early-ores
