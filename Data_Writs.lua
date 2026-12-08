-- Turn-in places of Craftsman's Writs known in advance, read by Crates.Spot (what the addon learns
-- at a quest accept / turn-in, ns.db.writSpots, wins over this table).
-- [writ itemID] = { cont = "K" Kalimdor / "O" Östliche Königreiche, zone (German), npc (English,
--   as the guides name it), x, y (map %, where a guide gives them) }
-- The 30 writs with the best reputation per gold by the AH data of Dec 2026, from the WoW Forever
-- guides (Dec 2026): Wowhead "Craftsman's Writs: Recipes, Rewards & Routes" (Journeyman tables
-- with coordinates) and ConquestCapped "Craftsman's Writs" (Expert / Artisan customers). Not
-- found there: Lebensechte mechanische Kröte, Dunkeleisenbombe, Grüne Linse, Elixier der
-- Ogerstärke, Gefertigtes schweres Geschoss; Hurtige Stiefel names an unknown zone
-- ("Riverglades"). Unverified in game.
local ADDON, ns = ...
ns.WritSpots = {
  [264032] = { cont = "O", zone = "Dämmerwald", npc = "Kzixx", x = 81.8, y = 19.8 },              -- Schwacher Rekombobulator
  [264092] = { cont = "O", zone = "Ödland", npc = "Garek" },                                       -- Bequemer Lederhut
  [264082] = { cont = "K", zone = "Düstermarschen", npc = "The Ravenous" },                        -- Handwerkermonokel
  [264067] = { cont = "K", zone = "Krater von Un'Goro", npc = "Spark Nilminer" },                  -- Wildrankentrank
  [264030] = { cont = "O", zone = "Arathihochland", npc = "Alyce", x = 34.0, y = 23.2 },           -- Explodierendes Schaf
  [264026] = { cont = "O", zone = "Schlingendorntal", npc = "\"Sea Wolf\" MacKinley" },            -- Grüne Eisenstulpen
  [264063] = { cont = "O", zone = "Sengende Schlucht", npc = "Durganon" },                         -- Feuerschutztrank
  [264093] = { cont = "K", zone = "Desolace", npc = "Azore Aldamort" },                            -- Wächterumhang
  [264038] = { cont = "O", zone = "Alteracgebirge", npc = "Sos'mol", x = 38.4, y = 61.2 },         -- Schwerer Lederball
  [264064] = { cont = "O", zone = "Sümpfe des Elends", npc = "Mukomonji" },                        -- Schattenöl
  [264081] = { cont = "K", zone = "Desolace", npc = "Bibbly F'utzbuckle" },                        -- Hochentwickelte Zielattrappe
  [264090] = { cont = "O", zone = "Hinterland", npc = "Rhapsody Shindigger" },                     -- Mechanisches Reparierset
  [264070] = { cont = "K", zone = "Düstermarschen", npc = "Ugbert" },                              -- Stahlwaffenkette
  [264112] = { cont = "O", zone = "Sümpfe des Elends", npc = "Bullets Bigblast" },                 -- Oranges Kampfhemd
  [264055] = { cont = "O", zone = "Sumpfland", npc = "Kixxle", x = 50.2, y = 37.8 },               -- Spinnenseidenslipper
  [264088] = { cont = "O", zone = "Sümpfe des Elends", npc = "Bullets Bigblast" },                 -- Mithrilschrapnellbombe
  [264015] = { cont = "O", zone = "Vorgebirge von Hillsbrad", npc = "Webbed Mudsnout Gnoll", x = 62.2, y = 69.2 }, -- Trank der freien Aktion
  [264068] = { cont = "O", zone = "Ödland", npc = "Furious Shadowforge Digger" },                  -- Stahlplattenhelm
  [264040] = { cont = "K", zone = "Eschental", npc = "Murache" },                                  -- Kräuterkundigenhandschuhe
  [264059] = { cont = "K", zone = "Teufelswald", npc = "Greta Mosshoof" },                         -- Naturschutztrank
  [264158] = { cont = "K", zone = "Silithus", npc = "Hermit Ortell" },                             -- Schattenzwirnmaske
  [264075] = { cont = "O", zone = "Sengende Schlucht", npc = "Master Smith Burninate" },           -- Robuster Wetzstein
  [264058] = { cont = "K", zone = "Düstermarschen", npc = "Mudcrush Durtfeet" },                   -- Geringer Steinschildtrank
  [264111] = { cont = "O", zone = "Sengende Schlucht", npc = "Lookout Captain Lolo Longstriker" }, -- Rote Magiestoffhose
}
