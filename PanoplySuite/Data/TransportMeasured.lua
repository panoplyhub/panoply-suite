-- Measured boat and zeppelin times of WoW Forever, for Modules/Map/BoatTimer.lua (0.9.9.8.1).
--
-- The numbers are DockWatch's: DockWatch 1.8.6 by Wyveryx (published on CurseForge), the `base` rows of its
-- DockWatchPaths.lua (its BUILTIN_VERSION "2026-10-13"; the Feralas ferry recorded in WoW Forever on 2026-11-20). They were measured
-- in the game: how long the whole loop takes, how long each crossing takes and how long the boat waits at each dock.
--   Copyright (c) 2026 Wyveryx. Used under the MIT License; the licence text is Licenses/DockWatch/LICENSE (see also NOTICE.md).
-- This file takes only these numbers. (BoatTimer.lua also follows DockWatch's rules and reads the game's shutdown warning the way
-- DockWatch's code does; it says so itself.) DockWatch's recorded paths, its sounds and its pictures are not in Panoply Suite.
--
-- [flavor][route id] = { loop = s, wait = { s at each stop }, trip = { s from each stop to the next one; the last is back to the first } }
--   The stops are in the route data's own order (PanoplySuite_RouteData RD.transports), and each row was matched to DockWatch's by the
--   place of its docks, not by name; `dw` names DockWatch's own route (for the next time its numbers change).
--   Where DockWatch's crossings and waits do not add up to its loop to the hundredth (at most 0.62 s), the loop is the number kept and
--   BoatTimer.lua stretches the crossings by that hair.
-- A route with no row here keeps the shipped timetable's own loop (Data/TransportSchedule.lua).
local ADDON, Panoply = ...

Panoply.TransportMeasured = {
  source = "DockWatch 1.8.6 by Wyveryx (MIT)",
  forever = {
    [20808]  = { loop = 350.82, wait = { 61.2, 61.1 },        trip = { 106.0, 122.8 },      dw = "bootybay-ratchet" },             -- Ratchet, Booty Bay
    [164871] = { loop = 356.29, wait = { 61.1, 61.0 },        trip = { 129.8, 104.2 },      dw = "tirisfal-durotar" },             -- Orgrimmar, Undercity
    [175080] = { loop = 303.35, wait = { 60.7, 61.0 },        trip = { 104.3, 77.2 },       dw = "gromgol-durotar" },              -- Grom'gol, Orgrimmar
    [176231] = { loop = 329.32, wait = { 61.1, 60.5 },        trip = { 102.9, 104.2 },      dw = "baradin-theramore" },            -- Menethil Harbor, Theramore
    [176244] = { loop = 316.18, wait = { 61.0, 60.9 },        trip = { 103.2, 90.5 },       dw = "mistsedge-rutheran" },           -- Rut'theran Village, Auberdine
    [176495] = { loop = 335.3,  wait = { 61.0, 60.9 },        trip = { 118.3, 94.9 },       dw = "gromgol-tirisfal" },             -- Grom'gol, Undercity
    [177233] = { loop = 317.04, wait = { 61.03, 61.05 },      trip = { 58.95, 136.01 },     dw = "forgottencoast-feathermoon" },   -- Feathermoon Stronghold, the Forgotten Coast
    [811167] = { loop = 486.21, wait = { 60.61, 61.1, 61.0 }, trip = { 140.8, 83.7, 79.0 }, dw = "westernstrand-baradin, westernstrand-longwash, baradin-longwash" },   -- Menethil Harbor, Southshore, Auberdine
    [811391] = { loop = 270.99, wait = { 61.1, 60.6 },        trip = { 75.7, 73.6 },        dw = "powderfuse-steamwheedle" },      -- Steamwheedle Port, Powderfuse Port
    [811398] = { loop = 358.75, wait = { 61.0, 60.9 },        trip = { 106.6, 130.0 },      dw = "dalaran-valanaar" },             -- Dalaran, Zephras Isle
    [811457] = { loop = 347.0,  wait = { 61.2, 31.0 },        trip = { 102.9, 152.1 },      dw = "valanaar-skywatcher" },          -- Mulgore, Zephras Isle
    [811616] = { loop = 246.63, wait = { 61.2, 61.0 },        trip = { 66.4, 57.8 },        dw = "stormwind-mistsedge" },          -- Auberdine, Stormwind Harbor
  },
}
