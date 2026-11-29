-- Passe de stabilité des courses en ville (#49) et du musée (#51) :
-- double compte immobile sur la grille (pas de course payée), téléportation
-- en plein parcours, mode illimité (code admin), voitures des autres joueurs
-- traversées pendant la course, temps écoulé annoncé, bannière lisible sur
-- téléphone, nouveaux trophées exposés au musée sans attendre une reconstruction.
local S = H.boot(MODULES)
local City = mock.run(MODULES.City)
local Race = mock.run(MODULES.Race)
local RaceService = mock.run(MODULES.RaceService)
local CityService = mock.run(MODULES.CityService)
local Campus = mock.run(MODULES.Campus)
local Locale = mock.run(MODULES.Locale)
local Museum = mock.run(MODULES.Museum)
local WorldBuilder = mock.run(MODULES.WorldBuilder)

local a = H.join(1, "Alice")
local b = H.join(2, "Bruno")
local dataA = S.PlayerDataService.GetData(a)
local dataB = S.PlayerDataService.GetData(b)

local function request(player, remote, ...)
	H.fire(player, remote, ...)
	local message, kind = H.lastNotify(player)
	return kind == "success", message
end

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
		root.Position = cf.Position
	end
	character.Parent = workspace
	player.Character = character
	return humanoid
end

local function drive(player, pos)
	local humanoid = giveCharacter(player, pos)
	H.advance(City.CAR_SPAWN_COOLDOWN + 1)
	H.fire(player, "RequestCity", "spawnCar")
	local entry = CityService.GetCarEntry(player)
	assert(entry, "voiture sortie")
	entry.seat.Occupant = humanoid
	entry.seat:GetPropertyChangedSignal("Occupant"):Fire()
	H.flush()
	return entry
end

local function runCircuit(entry, circuit, fromIndex, toIndex, speed)
	local prev = entry.chassis.CFrame.Position
	for i = fromIndex or 1, toIndex or #circuit.checkpoints do
		local target = Race.CheckpointWorld(circuit.checkpoints[i]) + Vector3.new(0, 2, 0)
		local distance = (Vector3.new(target.X, 0, target.Z) - Vector3.new(prev.X, 0, prev.Z)).Magnitude
		local steps = math.max(1, math.ceil(distance / (speed or 40) / Race.TICK))
		for k = 1, steps do
			H.advance(Race.TICK)
			entry.chassis.CFrame = CFrame.new(prev + (target - prev) * (k / steps))
		end
		H.advance(Race.TICK * 2)
		prev = target
	end
end

local function lastState(player)
	local list = H.received(player, "RaceUpdated")
	local last = list[#list]
	return last and last[1]
end

local function racer(state, player)
	for _, r in state.racers do
		if r.userId == player.UserId then
			return r
		end
	end
	return nil
end

-- Course à deux sur le Grand Boulevard, voitures posées sur la grille.
local function startRace(entryA, entryB)
	H.advance(Race.CREATE_COOLDOWN + 1)
	H.ok(request(a, "RequestRace", "create", "boulevard"), "organisée")
	H.ok(request(b, "RequestRace", "join"), "rejointe")
	H.ok(request(a, "RequestRace", "start"), "départ")
	entryA.chassis.CFrame = CFrame.new(Race.GridCFrame(1).Position)
	entryB.chassis.CFrame = CFrame.new(Race.GridCFrame(2).Position)
	H.advance(Race.COUNTDOWN + 0.5)
	H.eq(lastState(a).phase, "racing", "c'est parti")
end

local entryA, entryB

H.test("double compte immobile sur la grille : la course n'est pas payée", function()
	dataA.club.division = "D1"
	entryA = drive(a, City.ToWorld(Vector3.new(-280, 3, 30)))
	entryB = drive(b, City.ToWorld(Vector3.new(-280, 3, -30)))
	local before = dataA.coins
	startRace(entryA, entryB)
	runCircuit(entryA, Race.GetCircuit("boulevard"), 1, nil, 50)
	-- Bruno n'a pas bougé : il abandonne (ou attend la fin du temps).
	H.ok(request(b, "RequestRace", "leave"), "Bruno abandonne")
	local state = lastState(a)
	H.eq(state.phase, "done", "terminée")
	H.eq(state.paid, false, "un seul pilote a vraiment couru : entraînement")
	H.eq(dataA.coins, before, "pas de 3 250 FC pour un faux adversaire")
	H.eq(dataA.race.rewarded, 0, "le plafond du jour n'est pas entamé")
	H.eq(dataA.race.wins, 0, "pas de victoire comptée")
end)

H.test("téléportation en plein parcours (loin d'un point de passage) : éliminé", function()
	startRace(entryA, entryB)
	local circuit = Race.GetCircuit("boulevard")
	runCircuit(entryA, circuit, 1, 1, 50)
	-- Alice saute de 150 studs d'un coup, au milieu d'une ligne droite.
	entryA.chassis.CFrame = entryA.chassis.CFrame + Vector3.new(150, 0, 0)
	H.advance(Race.TICK * 2)
	H.eq(racer(lastState(b), a).out, "cheat", "saut impossible détecté")
	-- Bruno roule normalement : jamais pris pour un tricheur.
	runCircuit(entryB, circuit, 1, 3, 55)
	H.eq(racer(lastState(b), b).out, nil, "Bruno toujours en course")
	H.eq(racer(lastState(b), b).cp, 3, "ses passages comptent")
	H.ok(request(b, "RequestRace", "leave"), "fin")
	H.eq(lastState(a).phase, "done", "terminée")
end)

H.test("plein de super pris pendant la course : la nouvelle vitesse est prise en compte", function()
	startRace(entryA, entryB)
	local circuit = Race.GetCircuit("boulevard")
	local base = entryA.model:GetAttribute("MaxSpeed")
	entryA.model:SetAttribute("MaxSpeed", base * 2)
	runCircuit(entryA, circuit, 1, 2, base * 2)
	H.eq(racer(lastState(b), a).out, nil, "rouler plus vite avec le super n'est pas de la triche")
	H.ok(request(a, "RequestRace", "leave"), "Alice abandonne")
	H.ok(request(b, "RequestRace", "leave"), "Bruno abandonne")
	entryA.model:SetAttribute("MaxSpeed", base)
end)

H.test("pendant la course, les voitures des pilotes traversent celles des autres joueurs", function()
	H.eq(entryA.model:GetAttribute("CarGroup"), CityService.CAR_GROUP, "voiture normale hors course")
	H.eq(entryA.chassis.CollisionGroup, CityService.CAR_GROUP, "pièces dans le groupe des voitures")
	startRace(entryA, entryB)
	H.eq(entryA.model:GetAttribute("CarGroup"), CityService.RACE_GROUP, "voiture de course")
	for _, d in entryB.model:GetDescendants() do
		if d:IsA("BasePart") then
			H.eq(d.CollisionGroup, CityService.RACE_GROUP, "pièce de course : " .. d.Name)
		end
	end
	H.ok(request(a, "RequestRace", "leave"), "Alice abandonne")
	H.eq(entryA.model:GetAttribute("CarGroup"), CityService.CAR_GROUP, "abandon : voiture normale tout de suite")
	H.ok(request(b, "RequestRace", "leave"), "Bruno abandonne")
	H.eq(entryB.model:GetAttribute("CarGroup"), CityService.CAR_GROUP, "fin de course : voiture normale")
end)

H.test("temps écoulé : le pilote est prévenu dans sa langue", function()
	startRace(entryA, entryB)
	runCircuit(entryA, Race.GetCircuit("boulevard"), 1, nil, 50)
	H.clearSent()
	H.advance(Race.AFTER_WINNER + 1)
	H.eq(lastState(a).phase, "done", "terminée")
	H.eq(racer(lastState(a), b).out, "time", "Bruno hors délai")
	local found = false
	for _, entry in H.received(b, "Notify") do
		if entry[1] == Locale.TP(b, "race.out.time") then
			found = true
		end
	end
	local got = {}
	for _, entry in H.received(b, "Notify") do
		table.insert(got, tostring(entry[1]))
	end
	H.ok(found, "message « temps écoulé » reçu : " .. table.concat(got, " / "))
end)

H.test("mode illimité (code admin) : il court sans gain et ne rend pas la course payante", function()
	dataB.admin = dataB.admin or {}
	dataB.admin.unlimited = true
	local before = dataA.coins
	startRace(entryA, entryB)
	local circuit = Race.GetCircuit("boulevard")
	runCircuit(entryB, circuit, 1, 6, 55)
	runCircuit(entryA, circuit, 1, nil, 50)
	runCircuit(entryB, circuit, 7, nil, 55)
	local state = lastState(a)
	H.eq(state.phase, "done", "terminée")
	H.eq(state.paid, false, "admin + un joueur : pas une course payée")
	H.eq(dataA.coins, before, "pas de gain pour Alice")
	H.eq(racer(state, b).reward, nil, "pas de gain pour l'admin")
	dataB.admin.unlimited = false
	-- Deux vrais pilotes qui roulent : payée normalement.
	before = dataA.coins
	startRace(entryA, entryB)
	runCircuit(entryB, circuit, 1, 6, 55)
	runCircuit(entryA, circuit, 1, nil, 50)
	runCircuit(entryB, circuit, 7, nil, 55)
	H.eq(lastState(a).paid, true, "course payée")
	H.ok(dataA.coins > before, "gain versé")
end)

H.test("textes ajoutés dans les 4 langues, avec les mêmes variables", function()
	for _, lang in Locale.SUPPORTED do
		for _, key in { "race.out.time", "race.adminDone", "race.result.practice" } do
			local text = Locale.Strings[lang][key]
			H.ok(type(text) == "string" and text ~= "", lang .. " : " .. key)
			H.eq(string.find(Locale.T(lang, key, { position = 1, time = "1:00.0", min = 2 }), "{", 1, true), nil, lang .. " : variables de " .. key)
		end
	end
end)

H.test("téléphone : la bannière des courses ne cache pas le cadre du club", function()
	local gui = H.startClient(MODULES, b)
	local _ = gui
	local camera = workspace.CurrentCamera
	camera.ViewportSize = Vector2.new(667, 375)
	camera:GetPropertyChangedSignal("ViewportSize"):Fire()
	local playerGui = b.PlayerGui
	local banner, hud
	for _, d in playerGui:GetDescendants() do
		if d.Name == "RaceBanner" then
			banner = d
		elseif d.Name == "HUD" then
			hud = d
		end
	end
	H.ok(banner and hud, "bannière et cadre du club")
	H.eq(banner.AnchorPoint.X, 0, "bannière ancrée à gauche")
	H.ok(banner.Position.X.Offset >= hud.Position.X.Offset + hud.Size.X.Offset, "bannière à droite du cadre du club")
	H.eq(banner.Position.X.Scale, 0, "position fixe")
	-- Sur un téléphone (interface à 70 %), il reste de la place pour le texte et 2 boutons.
	local virtualWidth = 667 / 0.7
	local size = banner.Size -- UDim2.new(1, -x, 0, h)
	local width = virtualWidth + (if size.X then size.X.Offset else size[2])
	H.ok(width - 250 >= 280, "texte de la bannière assez large : " .. math.floor(width - 250))
end)

H.test("musée : un nouveau trophée gagné apparaît dans les vitrines tout de suite", function()
	local p = H.join(3, "Conservateur")
	local data = S.PlayerDataService.GetData(p)
	data.missions.list = {}
	data.onboarding.done = true
	data.club.division = "D3"
	data.coins = 10000000
	H.advance(Campus.MOVE_COOLDOWN + 1)
	H.fire(p, "RequestCampus", "unlock", 1)
	H.advance(Campus.MOVE_COOLDOWN + 1)
	H.fire(p, "RequestCampus", "build", "Museum", 1, 0)
	local function museum()
		local plot = WorldBuilder.getPlot(S.ClubService.GetSlot(p))
		for _, d in plot.Campus:GetDescendants() do
			if d.Name == "Museum" and d:IsA("Model") then
				return d
			end
		end
		return nil
	end
	H.ok(museum(), "musée construit")
	H.eq(museum():GetAttribute("Exhibits"), 4, "4 montées exposées (vitrines pleines)")
	-- Rien de neuf : pas de reconstruction.
	local plot = WorldBuilder.getPlot(S.ClubService.GetSlot(p))
	H.eq(S.ClubService.RefreshMuseumBoard(p), false, "rien à refaire")
	H.eq(WorldBuilder.getPlot(S.ClubService.GetSlot(p)), plot, "même terrain")
	-- Musée niveau 2 (8 vitrines), puis coupe nationale gagnée.
	H.advance(Campus.MOVE_COOLDOWN + 1)
	H.fire(p, "RequestCampus", "upgrade", "Museum")
	H.eq(museum():GetAttribute("Exhibits"), 4, "4 trophées sur 8 vitrines")
	data.club.stats.cupsWon = 1
	H.eq(S.ClubService.RefreshMuseumBoard(p), true, "nouveau trophée : décor mis à jour")
	H.eq(museum():GetAttribute("Exhibits"), 5, "la coupe est dans sa vitrine")
	-- Montée gagnée en championnat : exposée juste après le match.
	data.club.division = "D4"
	data.club.divisionPoints = 1000000
	H.advance(S.Config.MATCH_COOLDOWN_SECONDS + 1)
	H.fire(p, "RequestMatch", "ai", "Balanced")
	H.eq(data.club.division, "D3", "montée en D3")
	H.eq(museum():GetAttribute("Exhibits"), Museum.Displayed(2, Museum.TrophyCount(data)), "montée exposée après le match")
	H.leave(p)
end)

H.finish()
