-- Boutons de déblocage au sol (vrai tycoon) : carrés de couleur avec le prix
-- au-dessus, achat en marchant dessus (même demande que l'onglet Stade /
-- Création, revérifiée par le serveur), nouveaux boutons au fur et à mesure,
-- flèche guide vers la prochaine amélioration, reliée à l'aide et au tutoriel.
local S = H.boot(MODULES)
local UnlockPads = mock.run(MODULES.UnlockPads)
local WorldConfig = mock.run(MODULES.WorldConfig)
local Campus = mock.run(MODULES.Campus)
local Locale = mock.run(MODULES.Locale)

local function giveCharacter(player, pos)
	local character = Instance.new("Model")
	character.Name = player.Name
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.CFrame = CFrame.new(pos)
	root.Position = pos
	root.Parent = character
	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.Parent = character
	character.PivotTo = function(self, cf)
		root.CFrame = cf
	end
	character.Parent = workspace
	player.Character = character
	return root
end

local function profileOf(data)
	return {
		coins = data.coins,
		club = data.club,
		buildings = data.buildings,
		campus = data.campus,
	}
end

local function overlaps(spot, half, center, footprint)
	return math.abs(spot.X - center.X) < half + footprint.X / 2 and math.abs(spot.Y - center.Y) < half + footprint.Y / 2
end

H.test("emplacements : sur le terrain, jamais sous une installation, ni sur un autre bouton", function()
	local half = UnlockPads.SIZE / 2
	local plot = WorldConfig.PLOT_SIZE
	local spots = {}
	for id, spot in UnlockPads.FACILITY_SPOTS do
		H.ok(WorldConfig.LAYOUT[id] ~= nil, "installation connue : " .. id)
		H.ok(math.abs(spot.X) + half <= plot.X / 2 and math.abs(spot.Y) + half <= plot.Y / 2, "dans le terrain : " .. id)
		for key, layout in WorldConfig.LAYOUT do
			H.ok(
				not overlaps(spot, half, Vector2.new(layout.x, layout.z), layout.footprint),
				id .. " : bouton hors de " .. key .. " (niveau max)"
			)
		end
		for _, other in spots do
			H.ok(math.abs(spot.X - other.X) >= UnlockPads.SIZE + 1 or math.abs(spot.Y - other.Y) >= UnlockPads.SIZE + 1, id .. " : boutons séparés")
		end
		table.insert(spots, spot)
	end
	for index = 1, #WorldConfig.PARCELS do
		local spot = UnlockPads.CampusUpgradeSpot(index)
		local center = UnlockPads.ParcelSpot(index)
		H.ok(not overlaps(spot, half, center, WorldConfig.CAMPUS_FOOTPRINT), "parcelle " .. index .. " : bouton devant le bâtiment")
		H.ok(spot.Y - half >= plot.Y / 2, "parcelle " .. index .. " : dans la zone du mode Création")
	end
end)

H.test("ordre conseillé : du moins cher au plus cher, 3 boutons, nouveaux boutons quand le club grandit", function()
	local p = H.join(1)
	local data = S.PlayerDataService.GetData(p)
	local list = UnlockPads.Candidates(profileOf(data))
	H.eq(#list, #S.Buildings.List(), "début : une proposition par installation (pas de parcelle en D7)")
	for i = 2, #list do
		H.ok(list[i - 1].cost <= list[i].cost, "trié par prix")
	end
	H.eq(list[1].key, "building:LockerRoom", "le moins cher d'abord (vestiaires)")
	H.eq(list[1].level, 2, "niveau suivant")
	local shown = UnlockPads.Visible(profileOf(data))
	H.eq(#shown, UnlockPads.VISIBLE, "3 boutons au sol")
	H.eq(UnlockPads.Next(profileOf(data)).key, list[1].key, "prochaine amélioration = premier bouton")

	-- Achat : le bouton suivant prend sa place, un nouveau apparaît au bout.
	data.coins = 100000
	S.BuildingService.TryUpgrade(p, "LockerRoom")
	local after = UnlockPads.Visible(profileOf(data))
	H.eq(after[1].key, "building:Training", "le suivant passe en tête")
	local keys = {}
	for _, pad in after do
		keys[pad.key] = pad.cost
	end
	H.eq(keys["building:LockerRoom"], nil, "les vestiaires niveau 3 (4 000) ne sont plus dans les 3 premiers")

	-- Division 6 : la parcelle 1 du mode Création apparaît ; débloquée, le
	-- premier bâtiment à construire s'y propose ; construit, son amélioration.
	data.club.division = "D6"
	local found = nil
	for _, pad in UnlockPads.Candidates(profileOf(data)) do
		if pad.kind == "parcel" then
			found = pad
		end
	end
	H.ok(found and found.parcel == 1 and found.cost == Campus.Parcels[1].cost, "parcelle 1 proposée en D6")
	local ok = S.PlayerDataService.GetData(p) and true
	H.ok(ok, "profil")
	local CampusService = mock.run(MODULES.CampusService)
	H.ok((CampusService.Handle(p, "unlock", 1)), "parcelle débloquée")
	local build, nextParcel = nil, nil
	for _, pad in UnlockPads.Candidates(profileOf(data)) do
		if pad.kind == "campusBuild" then
			build = pad
		elseif pad.kind == "parcel" then
			nextParcel = pad
		end
	end
	H.ok(build and build.id == "Esport" and build.parcel == 1, "premier bâtiment proposé sur la parcelle libre")
	H.ok(nextParcel and nextParcel.parcel == 2, "puis la parcelle 2")
	local remote, args = UnlockPads.Request(build)
	H.eq(remote, "RequestCampus", "même demande que le mode Création")
	H.ok(CampusService.Handle(p, table.unpack(args)), "construit via la demande du bouton")
	local upgrade = nil
	for _, pad in UnlockPads.Candidates(profileOf(data)) do
		if pad.kind == "campusUpgrade" then
			upgrade = pad
		end
		H.ok(pad.kind ~= "campusBuild", "plus de parcelle libre : rien à construire")
	end
	H.ok(upgrade and upgrade.id == "Esport" and upgrade.level == 2, "amélioration du bâtiment construit")

	-- Tout au maximum : plus aucun bouton, plus de flèche.
	for _, def in S.Buildings.List() do
		data.buildings[def.id] = #def.levels
	end
	data.club.division = "D7"
	data.campus.placed.Esport.level = 3
	H.eq(#UnlockPads.Candidates(profileOf(data)), 0, "tout au maximum : aucun bouton")
	H.eq(UnlockPads.Next(profileOf(data)), nil, "aucune flèche")
	H.leave(p)
end)

H.test("textes : 4 langues, aucun paramètre oublié", function()
	local keys = { "pads.level", "pads.parcel", "pads.build", "pads.missing", "pads.guideButton", "settings.guideArrow", "help.pads.title", "help.pads.text", "tutorial.FirstUpgrade" }
	for _, lang in Locale.SUPPORTED do
		for _, key in keys do
			local text = Locale.T(lang, key, { name = "N", level = 2, n = 3, tab = "T" })
			H.ok(text ~= key and text ~= "", lang .. " : " .. key)
			H.ok(not text:find("{", 1, true), lang .. " : paramètre remplacé dans " .. key)
		end
	end
end)

H.test("client : boutons au sol, achat en marchant dessus, prix manquant, flèche guide et aide", function()
	local p = H.join(2)
	local data = S.PlayerDataService.GetData(p)
	data.missions.list = {}
	data.coins = 1000 -- pas assez pour les vestiaires (1 500)
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	local slot = p:GetAttribute("ClubSlot")
	H.ok(type(slot) == "number", "terrain attribué")
	local root = giveCharacter(p, WorldConfig.getPlotCFrame(slot) * Vector3.new(0, 3, -86))
	local gui = H.startClient(MODULES, p)
	local PC = mock.run(MODULES.Client_PadController)
	local UI = mock.run(MODULES.Client_UIController)
	local DC = mock.run(MODULES.Client_DiscoveryController)
	H.frames(3, 0.1)

	local folder = workspace:FindFirstChild("UnlockPads")
	H.ok(folder ~= nil, "boutons posés (local au joueur)")
	local pads = PC.Pads()
	H.eq(#pads, 3, "3 boutons")
	H.eq(pads[1].key, "building:LockerRoom", "vestiaires en premier")
	local first = folder:FindFirstChild("Pad_building:LockerRoom")
	H.ok(first, "modèle du bouton")
	H.eq(first:GetAttribute("Affordable"), false, "rouge : pas assez de FC Coins")
	H.ok(first.Base.CanCollide == false and first.Base.CanTouch == false, "aucune physique (léger sur téléphone)")
	H.ok(H.findText(first, "Vestiaires · niv. 2"), "nom et niveau au-dessus")
	H.ok(H.findText(first, "1 500 FC"), "prix au-dessus")
	H.ok(PC.GuideVisible(), "flèche guide visible")
	H.eq(PC.GuideTarget(), "building:LockerRoom", "flèche vers la prochaine amélioration")

	-- Sur le bouton sans assez d'argent : message, aucune demande.
	local position = UnlockPads.WorldPosition(slot, pads[1])
	H.clearSent()
	root.CFrame = CFrame.new(position + Vector3.new(0, 3, 0))
	H.frames(3, 0.1)
	H.eq(data.buildings.LockerRoom, 1, "rien acheté")
	H.ok(H.findText(gui, "Il te manque 500 FC"), "il manque 500 FC")

	-- Assez d'argent : le bouton devient vert, on sort puis on revient dessus.
	data.coins = 5000
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	H.frames(1, 0.2)
	first = folder:FindFirstChild("Pad_building:LockerRoom")
	H.eq(first:GetAttribute("Affordable"), true, "vert : assez de FC Coins")
	root.CFrame = CFrame.new(position + Vector3.new(30, 3, 0))
	H.frames(3, 0.1)
	H.advance(3)
	root.CFrame = CFrame.new(position + Vector3.new(0, 3, 0))
	H.frames(3, 0.1)
	H.eq(data.buildings.LockerRoom, 2, "vestiaires achetés en marchant dessus")
	H.eq(data.coins, 3500, "prix exact débité une seule fois")
	H.frames(6, 0.1)
	H.eq(data.buildings.LockerRoom, 2, "rester dessus ne rachète pas")
	H.eq(PC.Pads()[1].key, "building:Training", "le bouton suivant prend la tête")

	-- Paramètres : la flèche se coupe ; l'aide la rallume.
	UI.SetMenuOpen(true)
	UI.OpenTab("Settings")
	H.flush()
	local guideToggle = H.findText(gui, "Flèche vers la prochaine amélioration")
	H.ok(guideToggle, "réglage de la flèche dans les Paramètres")
	UI.SetSetting("guideArrow", false)
	H.frames(2, 0.1)
	H.eq(PC.GuideVisible(), false, "flèche coupée")
	UI.SetMenuOpen(false)
	DC.OpenPanel("help")
	H.flush()
	H.ok(H.findText(gui, "🟢 Les boutons au sol"), "fiche d'aide des boutons au sol")
	H.click(gui, "🧭 Montrer la prochaine amélioration")
	H.frames(2, 0.1)
	H.ok(PC.GuideEnabled(), "l'aide rallume la flèche")
	root.CFrame = CFrame.new(UnlockPads.WorldPosition(slot, PC.Pads()[1]) + Vector3.new(40, 3, 0))
	H.frames(2, 0.1)
	H.ok(PC.GuideVisible(), "flèche visible à nouveau")
	H.eq(PC.GuideTarget(), "building:Training", "vers la nouvelle prochaine amélioration")

	-- Loin du club (ville) : pas de flèche.
	root.CFrame = CFrame.new(5000, 3, 5000)
	H.frames(2, 0.1)
	H.eq(PC.GuideVisible(), false, "loin du club : pas de flèche")
end)

H.test("tutoriel : l'étape « première amélioration » se valide avec un bouton au sol", function()
	local p = H.join(3)
	local data = S.PlayerDataService.GetData(p)
	data.tutorial.completed = false
	data.tutorial.step = 4 -- FirstUpgrade
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	local before = data.tutorial.step
	local remote, args = UnlockPads.Request(UnlockPads.Next(profileOf(data)))
	H.fire(p, remote, table.unpack(args))
	H.ok(data.buildings.LockerRoom == 2, "achat accepté par le serveur")
	H.ok(data.tutorial.step ~= before or data.tutorial.completed, "étape du tutoriel validée")
	H.ok(Locale.T("fr", "tutorial.FirstUpgrade", { tab = "Stade" }):find("bouton vert", 1, true), "le tutoriel parle du bouton vert")
end)

H.finish()
