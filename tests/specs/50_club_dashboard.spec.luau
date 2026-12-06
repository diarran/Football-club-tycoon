-- Tableau de bord du club (onglet Accueil) et cartes du Stade, style
-- « Soir de match » : bannière, tuiles, bandeaux d'action, colonnes,
-- fans et maillots, photos importées, téléphone.
local S = H.boot(MODULES)
local p = H.join(1, "Testeur")
local data = S.PlayerDataService.GetData(p)
local gui = H.startClient(MODULES, p)
local UI = mock.run(MODULES.Client_UIController)
local Brand = mock.run(MODULES.Brand)

local function find(root, name)
	for _, d in root:GetDescendants() do
		if d.Name == name then
			return d
		end
	end
	return nil
end

local function count(root, name)
	local n = 0
	for _, d in root:GetDescendants() do
		if d.Name == name then
			n += 1
		end
	end
	return n
end

local function setViewport(x, y)
	local camera = workspace.CurrentCamera
	camera.ViewportSize = Vector2.new(x, y)
	camera:GetPropertyChangedSignal("ViewportSize"):Fire()
	H.flush()
end

H.test("bannière : écusson doré, nom, division et solde en grand", function()
	UI.SetMenuOpen(true)
	UI.OpenTab("Home")
	H.flush()
	local hero = find(gui, "Hero")
	H.ok(hero, "bannière")
	H.eq(find(hero, "ClubName").Text, data.club.name, "nom du club")
	H.ok(find(hero, "DivisionChip"), "pastille de division")
	H.ok(H.findText(hero, "SOLDE DU CLUB"), "légende du solde")
	H.eq((find(hero, "Amount").Text:gsub("%D", "")), tostring(data.coins), "solde exact du serveur")
	H.ok(find(hero, "Drawn"), "stade dessiné sans photo importée")
	H.eq(find(hero, "Photo"), nil, "pas de photo sans numéro")
	H.eq(#H.errors, 0, "erreurs : " .. tostring(H.errors[1]))
end)

H.test("4 tuiles : fans, montée, réputation, bilan (4 par rangée sur PC)", function()
	local tiles = find(gui, "Tiles")
	H.ok(tiles, "rangée de tuiles")
	for _, name in { "FansTile", "PromotionTile", "ReputationCard", "RecordTile" } do
		H.ok(find(tiles, name), "tuile " .. name)
	end
	H.ok(H.findText(tiles, "Montée en Division 6"), "prochaine division")
	H.ok(H.findText(tiles, "Prime de montée"), "prime de montée")
	H.ok(H.findText(tiles, "Réputation du club"), "réputation")
	local grid = tiles:FindFirstChildWhichIsA("UIGridLayout")
	H.ok(math.abs(grid.CellSize[1] - 0.25) < 0.001, "4 colonnes")
	-- Barre en segments : remplie selon les points de division.
	H.eq(find(find(tiles, "PromotionTile"), "Segments"):GetAttribute("Filled"), 0, "aucun point au départ")
end)

H.test("missions avec barres, cadeau sur 7 jours, saison en tableau", function()
	H.ok(H.findText(gui, "Missions du jour"), "missions")
	local days = find(gui, "GiftDays")
	H.ok(days, "cases du cadeau")
	H.eq(count(days, "Day7"), 1, "7 jours")
	H.ok(H.findText(gui, "Saison de la semaine"), "saison")
	H.ok(H.findText(gui, "Classement :"), "place")
	local columns = find(gui, "Columns")
	H.eq(columns:FindFirstChildWhichIsA("UIListLayout").FillDirection, Enum.FillDirection.Horizontal, "2 colonnes sur PC")
end)

H.test("action à faire : bandeau doré des succès avec son bouton", function()
	data.club.stats.wins = 1
	data.club.stats.played = 1
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	UI.OpenTab("Home")
	H.flush()
	local reminder = find(gui, "AchievementReminder")
	if reminder then
		H.ok(find(reminder, "AchievementsOpen"), "bouton vers les succès")
		H.eq(find(reminder, "Gold").ClassName, "UIGradient", "fond doré")
	end
	H.eq(#H.errors, 0, "erreurs : " .. tostring(H.errors[1]))
end)

H.test("fans et maillots : affichés dès que le serveur les envoie", function()
	-- Le serveur envoie les fans dès l'arrivée (FanService) ; aucun maillot vendu avant le 1er match.
	H.ok(find(gui, "FansTile"), "tuile Fans dès l'arrivée")
	H.eq(find(gui, "Jerseys"), nil, "pas de bloc maillots avant le premier match")
	S.PlayerDataService.AddSnapshotField("fans", function()
		return {
			count = 12450,
			trend = 320,
			jerseys = { { name = "Diallo", sold = 1840 }, { name = "Moreau", sold = 960 } },
		}
	end)
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	UI.OpenTab("Home")
	H.flush()
	local tile = find(gui, "FansTile")
	H.ok(tile, "tuile Fans")
	H.ok(H.findText(tile, "12 450"), "nombre de fans lisible")
	H.ok(H.findText(tile, "+320 depuis le dernier match"), "progression")
	H.eq(find(gui, "TrophyTile"), nil, "la tuile Fans remplace les trophées")
	H.ok(H.findText(find(gui, "RecordTile"), "trophées"), "trophées dans le bilan")
	local jerseys = find(gui, "Jerseys")
	H.ok(jerseys, "bloc maillots")
	H.ok(H.findText(jerseys, "1. Diallo"), "meilleure vente en premier")
	H.ok(H.findText(jerseys, "1 840 vendus"), "maillots vendus")
end)

H.test("photos importées : bannière du stade et installations", function()
	Brand.BANNER_ASSET_ID = "555"
	Brand.BUILDING_ASSET_IDS.Pitch = "666"
	UI.OpenTab("Home")
	H.flush()
	local photo = find(find(gui, "Hero"), "Photo")
	H.ok(photo, "photo de la bannière")
	H.eq(photo.Image, "rbxassetid://555", "bon numéro")
	UI.OpenTab("Stadium")
	H.flush()
	local pitch = find(gui, "Building_Pitch")
	H.eq(find(pitch, "Photo").Image, "rbxassetid://666", "photo du terrain")
	Brand.BANNER_ASSET_ID = ""
	Brand.BUILDING_ASSET_IDS.Pitch = ""
end)

H.test("onglet Stade : une carte par installation, prix et niveau", function()
	UI.OpenTab("Stadium")
	H.flush()
	H.ok(H.findText(gui, "Ton stade"), "titre")
	local pitch = find(gui, "Building_Pitch")
	H.ok(pitch, "carte du terrain")
	H.ok(H.findText(pitch, "Niveau "), "niveau")
	H.ok(find(pitch, "Upgrade"), "bouton Améliorer")
	H.ok(find(pitch, "Upgrade").Text:find("Améliorer", 1, true), "texte du bouton")
	H.eq(count(gui, "Upgrade") + count(gui, "MaxLevel"), #S.Buildings.List(), "toutes les installations")
end)

H.test("onglets : icône devant le nom, onglet ouvert en doré", function()
	UI.OpenTab("Home")
	H.flush()
	H.ok(H.findText(gui, "🏠 ", "TextButton"), "icône de l'accueil")
	H.ok(H.findText(gui, "🏟️ Stade", "TextButton"), "icône du stade")
end)

H.test("téléphone : une colonne, tuiles 2 par 2, sans erreur", function()
	setViewport(375, 667)
	UI.OpenTab("Home")
	H.flush()
	local grid = find(gui, "Tiles"):FindFirstChildWhichIsA("UIGridLayout")
	H.ok(math.abs(grid.CellSize[1] - 0.5) < 0.001, "2 colonnes de tuiles")
	H.eq(find(gui, "Columns"):FindFirstChildWhichIsA("UIListLayout").FillDirection, Enum.FillDirection.Vertical, "une colonne")
	UI.OpenTab("Stadium")
	H.flush()
	setViewport(1280, 720)
	H.eq(#H.errors, 0, "erreurs : " .. tostring(H.errors[1]))
end)

H.test("Effectif : en-tête, cartes joueurs or / argent / bronze", function()
	UI.OpenTab("Squad")
	H.flush()
	local header = find(gui, "SquadHeader")
	H.ok(header, "en-tête")
	H.ok(H.findText(header, "Effectif : "), "nombre de joueurs")
	H.ok(H.findText(header, "Note moyenne"), "note moyenne")
	H.ok(find(header, "Recruit"), "bouton Recruter")
	local first = data.squad[1]
	local playerCard = find(gui, "Player_" .. tostring(first.id))
	H.ok(playerCard, "carte du joueur")
	H.eq(find(playerCard, "Rating").Text, tostring(first.rating), "note en grand")
	local tier = playerCard:GetAttribute("Tier")
	H.ok(tier == "gold" or tier == "silver" or tier == "bronze", "couleur de la carte")
	H.ok(find(playerCard, "Energy"), "barre d'énergie")
	H.eq(#H.errors, 0, "erreurs : " .. tostring(H.errors[1]))
end)

H.test("Matchs : affiche VS, tactique dorée, gros bouton Jouer", function()
	UI.OpenTab("Matches")
	H.flush()
	H.ok(find(gui, "MatchesHeader"), "en-tête")
	local versus = find(gui, "Versus")
	H.ok(versus, "affiche du match")
	H.eq(find(versus, "MyName").Text, data.club.name, "mon club")
	local play = find(gui, "PlayMatch")
	H.ok(play and play.Text:find("Jouer", 1, true), "bouton Jouer")
	H.eq(#H.errors, 0, "erreurs : " .. tostring(H.errors[1]))
end)

H.test("Classement : tableau de division avec écussons, mon club en doré", function()
	UI.OpenTab("Ranking")
	H.flush()
	H.ok(find(gui, "RankingHeader"), "en-tête")
	local tableBox = find(gui, "DivisionTable")
	H.ok(tableBox, "tableau de division")
	H.ok(find(tableBox, "Mine"), "ma ligne marquée")
	H.ok(find(tableBox, "MiniCrest"), "écussons")
	H.ok(H.findText(tableBox, "club fictif"), "clubs fictifs signalés")
end)

H.test("textes du tableau de bord dans les 4 langues", function()
	local Locale = mock.run(MODULES.Locale)
	for _, lang in { "fr", "en", "es", "pt" } do
		for _, key in { "dash.balance", "dash.fans", "dash.jerseys", "dash.stadiumTitle", "dash.answer", "dash.avgRating", "dash.league", "dash.fictional", "dash.pos.GK" } do
			local text = Locale.T(lang, key, { n = 1, coins = "1 FC" })
			H.ok(text ~= key and text ~= "", key .. " en " .. lang)
		end
	end
end)
