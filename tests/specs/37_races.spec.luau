-- Courses de voitures entre joueurs : circuits sur les vraies routes, portique
-- de départ, salle d'attente et invitation, compte à rebours, points de passage,
-- résultats, gains plafonnés, anti-triche, abandon, entraînement seul, client.
local S = H.boot(MODULES)
local City = mock.run(MODULES.City)
local Race = mock.run(MODULES.Race)
local RaceService = mock.run(MODULES.RaceService)
local CityService = mock.run(MODULES.CityService)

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
	root.Parent = character
	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.Parent = character
	character.PivotTo = function(self, cf)
		root.CFrame = cf
	end
	character.Parent = workspace
	player.Character = character
	return humanoid
end

-- Sort la voiture du joueur et l'assoit au volant. Renvoie l'entrée de CityService.
local function drive(player, pos)
	local humanoid = giveCharacter(player, pos)
	H.advance(City.CAR_SPAWN_COOLDOWN + 1)
	H.fire(player, "RequestCity", "spawnCar")
	local entry = CityService.GetCarEntry(player)
	assert(entry, "voiture sortie")
	entry.seat.Occupant = humanoid
	entry.seat:GetPropertyChangedSignal("Occupant"):Fire()
	H.flush()
	return entry, humanoid
end

-- Fait passer la voiture par les points de passage, à une vitesse réaliste :
-- elle avance un peu à chaque vérification du serveur (pas de saut).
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

-- Pièces du décor qui bloqueraient une voiture à la position `p` (monde).
-- Slope / Plateau : la colline sous la rampe et le plateau, recouverts par la route
-- (les glissières de sécurité, elles, restent vérifiées).
local IGNORED = { Road = true, Ground = true, Sidewalk = true, Roundabout = true, Counter = true, Slope = true, Plateau = true }
local function blockers(p: Vector3)
	local found = {}
	for _, root in { workspace:FindFirstChild("City"), workspace:FindFirstChild("CityHills"), workspace:FindFirstChild("CityCoast") } do
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") and d.CanCollide and not IGNORED[d.Name] and d.Transparency < 1 then
				local cf = d.CFrame
				local rel = p - cf.Position
				local R = cf.R
				-- Coordonnées locales de la pièce (transposée de la rotation).
				local lx = R[1][1] * rel.X + R[2][1] * rel.Y + R[3][1] * rel.Z
				local ly = R[1][2] * rel.X + R[2][2] * rel.Y + R[3][2] * rel.Z
				local lz = R[1][3] * rel.X + R[2][3] * rel.Y + R[3][3] * rel.Z
				local s = d.Size
				if math.abs(lx) <= s.X / 2 + 3 and math.abs(ly) <= s.Y / 2 and math.abs(lz) <= s.Z / 2 + 3 then
					table.insert(found, d.Name)
				end
			end
		end
	end
	return found
end

H.test("3 circuits sur les vraies routes : rien ne bloque la voiture entre deux points", function()
	H.eq(#Race.CIRCUITS, 3, "trois circuits")
	H.eq(#Race.GRID, Race.MAX_RACERS, "une place de grille par pilote")
	-- Contrôle du contrôle : l'îlot du ballon géant et les piliers du portique bloquent bien.
	H.ok(#blockers(City.ToWorld(Vector3.new(0, 4, 0))) > 0, "îlot du rond-point détecté")
	H.ok(#blockers(City.ToWorld(Vector3.new(Race.START_X, 4, City.BOULEVARD / 2 + City.SIDEWALK / 2))) > 0, "pilier du portique détecté")
	for _, circuit in Race.CIRCUITS do
		local last = circuit.checkpoints[#circuit.checkpoints]
		H.eq(last.x, Race.START_X, circuit.id .. " : arrivée sous le portique")
		H.ok(circuit.length > 800, circuit.id .. " : longueur " .. circuit.length)
		-- Échantillons tous les 4 studs, à hauteur de carrosserie (1,5 stud au-dessus de la route).
		local prev = Race.GRID[1]
		local bad = {}
		for i, point in circuit.checkpoints do
			local from = Vector3.new(prev.X, prev.Y, prev.Z)
			local to = Vector3.new(point.x, point.y, point.z)
			local steps = math.max(1, math.floor((to - from).Magnitude / 4))
			for k = 0, steps do
				local local_ = from + (to - from) * (k / steps)
				local p = City.ToWorld(local_) + Vector3.new(0, 2, 0)
				local hit = blockers(p)
				if #hit > 0 then
					table.insert(bad, ("%s point %d (%.0f, %.0f) : %s"):format(circuit.id, i, local_.X, local_.Z, table.concat(hit, ",")))
					break
				end
			end
			prev = to
		end
		H.eq(#bad, 0, table.concat(bad, " | "))
	end
end)

H.test("portique « Départ des courses » : ligne à damier, guichet traduit, budget léger", function()
	local start = workspace.City:FindFirstChild("RaceStart")
	H.ok(start, "portique construit dans le centre-ville")
	local parts, prompt = 0, nil
	for _, d in start:GetDescendants() do
		if d:IsA("BasePart") then
			parts += 1
			H.ok(d.Anchored, "ancré : " .. d.Name)
		end
		if d.Name == "CityPrompt" then
			prompt = d
		end
	end
	H.ok(parts < 60, "Parts du portique : " .. parts)
	H.ok(prompt and prompt:GetAttribute("CityCounter") == "race", "guichet des courses")
	H.eq(prompt.HoldDuration, 0, "un simple appui")
end)

H.test("il faut être au volant de sa voiture pour organiser une course", function()
	local ok, msg = request(a, "RequestRace", "create", "boulevard")
	H.ok(not ok, "sans voiture : refusé (" .. tostring(msg) .. ")")
	ok = request(a, "RequestRace", "create", "inconnu")
	H.ok(not ok, "circuit inconnu refusé")
	ok = request(a, "RequestRace", "bidule")
	H.ok(not ok, "action inconnue refusée")
	H.eq(RaceService.GetCurrent(), nil, "aucune course")
end)

H.test("course à 2 : invitation, compte à rebours bloqué, arrivée, gains selon la place", function()
	dataA.club.division = "D7"
	dataB.club.division = "D5"
	local entryA = drive(a, City.ToWorld(Vector3.new(-280, 3, 30)))
	local entryB = drive(b, City.ToWorld(Vector3.new(-280, 3, -30)))
	H.clearSent()
	local ok, msg = request(a, "RequestRace", "create", "boulevard")
	H.ok(ok, "course organisée : " .. tostring(msg))
	local invite = H.lastNotify(b)
	H.ok(invite and invite:find("Alice") and invite:find("Grand Boulevard"), "Bruno est invité : " .. tostring(invite))
	H.eq(lastState(b).phase, "lobby", "tout le serveur voit la salle d'attente")
	ok = request(a, "RequestRace", "create", "coast")
	H.ok(not ok, "une seule course à la fois")
	ok = request(b, "RequestRace", "start")
	H.ok(not ok, "seul l'organisateur donne le départ")
	ok = request(b, "RequestRace", "join")
	H.ok(ok, "Bruno rejoint")
	ok = request(b, "RequestRace", "join")
	H.ok(not ok, "pas deux fois")
	H.eq(#lastState(a).racers, 2, "2 pilotes")

	local coinsA, coinsB = dataA.coins, dataB.coins
	ok = request(a, "RequestRace", "start")
	H.ok(ok, "départ donné")
	local state = lastState(a)
	H.eq(state.phase, "countdown", "compte à rebours")
	H.eq(entryA.model:GetAttribute("RaceFrozen"), true, "voiture bloquée pendant le compte à rebours")
	H.ok(entryB.model._pivot, "voiture posée sur la grille")
	ok = request(a, "RequestCity", "spawnCar")
	H.ok(not ok, "pas d'autre voiture pendant la course")
	ok = request(a, "RequestCity", "goto", "club")
	H.ok(not ok, "pas de téléportation pendant la course")
	-- Faux départ impossible : un point franchi pendant le compte à rebours ne compte pas.
	local circuit = Race.GetCircuit("boulevard")
	entryA.chassis.CFrame = CFrame.new(Race.GridCFrame(1).Position)
	entryB.chassis.CFrame = CFrame.new(Race.GridCFrame(2).Position)
	H.advance(Race.COUNTDOWN + 0.5)
	H.eq(lastState(a).phase, "racing", "c'est parti")
	H.eq(entryA.model:GetAttribute("RaceFrozen"), nil, "voiture libérée")

	-- Alice va plus vite (turbo) et gagne ; Bruno suit.
	runCircuit(entryA, circuit, 1, 4, 60)
	runCircuit(entryB, circuit, 1, 4, 40)
	state = lastState(a)
	local posA
	for _, r in state.racers do
		if r.userId == a.UserId then
			posA = r
		end
	end
	H.eq(posA.cp, 4, "Alice a passé 4 points")
	H.eq(posA.position, 1, "Alice en tête")
	runCircuit(entryA, circuit, 5, nil, 60)
	H.eq(lastState(a).phase, "racing", "la course continue tant que Bruno roule")
	-- Bruno repart du point 4.
	entryB.chassis.CFrame = CFrame.new(Race.CheckpointWorld(circuit.checkpoints[4]) + Vector3.new(0, 2, 0))
	runCircuit(entryB, circuit, 5, nil, 40)
	state = lastState(a)
	H.eq(state.phase, "done", "course terminée")
	H.eq(state.paid, true, "course payée (2 pilotes)")
	H.eq(dataA.coins - coinsA, Race.Reward(1, "D7"), "1re place : 500 FC en D7")
	H.eq(dataB.coins - coinsB, Race.Reward(2, "D5"), "2e place, multipliée par la division")
	H.eq(dataA.race.wins, 1, "victoire comptée")
	H.ok(dataA.race.best.boulevard and dataA.race.best.boulevard > 0, "record enregistré")
	H.eq(dataA.race.rewarded, 1, "1 course payée aujourd'hui")
	local snap = H.invoke(a, "GetSnapshot")
	H.eq(snap.race.rewardsLeft, Race.DAILY_REWARDS - 1, "instantané : courses payées restantes")
	H.eq(entryA.model:GetAttribute("RaceFrozen"), nil, "voitures libres")
	H.eq(RaceService.GetCurrent(), nil, "plus de course")
end)

H.test("plafond du jour : au-delà de 8 courses payées, plus de FC Coins", function()
	local entryA = CityService.GetCarEntry(a)
	local entryB = CityService.GetCarEntry(b)
	dataA.race.rewarded = Race.DAILY_REWARDS
	local before = dataA.coins
	H.advance(Race.CREATE_COOLDOWN + 1)
	H.ok(request(a, "RequestRace", "create", "boulevard"), "organisée")
	H.ok(request(b, "RequestRace", "join"), "rejointe")
	H.advance(Race.LOBBY_SECONDS + 0.5) -- départ automatique
	H.eq(lastState(a).phase, "countdown", "départ automatique après 30 s")
	H.advance(Race.COUNTDOWN + 0.5)
	local circuit = Race.GetCircuit("boulevard")
	entryA.chassis.CFrame = CFrame.new(Race.GridCFrame(1).Position)
	-- Bruno a vraiment couru (au moins la moitié du circuit) puis abandonne.
	entryB.chassis.CFrame = CFrame.new(Race.GridCFrame(2).Position)
	runCircuit(entryA, circuit, 1, 4, 50)
	runCircuit(entryB, circuit, 1, Race.ActiveCheckpoints(circuit), 60)
	runCircuit(entryA, circuit, 5, nil, 50)
	H.eq(lastState(a).phase, "racing", "Bruno roule encore")
	H.ok(request(b, "RequestRace", "leave"), "Bruno abandonne")
	H.eq(lastState(a).phase, "done", "terminée")
	H.eq(dataA.coins, before, "pas de gain au-delà du plafond")
	H.ok(H.lastNotify(a):find(tostring(Race.DAILY_REWARDS)), "message du plafond")
	-- Le lendemain, le compteur repart.
	H.advance(86400)
	H.eq(Race.RewardsLeft(dataA.race, os.time()), Race.DAILY_REWARDS, "nouveau jour : 8 courses payées")
end)

H.test("anti-triche : un point atteint trop vite pour la voiture = course annulée pour lui", function()
	local entryA = CityService.GetCarEntry(a)
	local entryB = CityService.GetCarEntry(b)
	H.advance(Race.CREATE_COOLDOWN + 1)
	H.ok(request(b, "RequestRace", "create", "coast"), "organisée")
	H.ok(request(a, "RequestRace", "join"), "rejointe")
	H.ok(request(b, "RequestRace", "start"), "départ")
	H.advance(Race.COUNTDOWN + 0.5)
	local circuit = Race.GetCircuit("coast")
	-- Alice se « téléporte » au 5e point juste après le départ.
	entryA.chassis.CFrame = CFrame.new(Race.CheckpointWorld(circuit.checkpoints[1]))
	H.advance(Race.TICK * 2)
	entryA.chassis.CFrame = CFrame.new(Race.CheckpointWorld(circuit.checkpoints[2]))
	H.advance(Race.TICK * 2)
	local outA
	for _, r in lastState(b).racers do
		if r.userId == a.UserId then
			outA = r.out
		end
	end
	H.eq(outA, "cheat", "Alice est éliminée")
	-- Bruno sort de sa voiture : abandon après 3 s.
	entryB.seat.Occupant = nil
	entryB.seat:GetPropertyChangedSignal("Occupant"):Fire()
	H.advance(Race.LEFT_CAR_GRACE + 1)
	H.eq(lastState(b).phase, "done", "plus personne en course : terminée")
	H.eq(dataB.race.races, 1, "un abandon ne compte pas comme course terminée")
end)

H.test("seul sur la ligne : entraînement chronométré, record mais pas de FC Coins", function()
	local entryA, humanoid = drive(a, City.ToWorld(Vector3.new(-280, 3, 30)))
	local _ = humanoid
	H.advance(Race.CREATE_COOLDOWN + 1)
	local before = dataA.coins
	dataA.race.best.hills = nil
	H.ok(request(a, "RequestRace", "create", "hills"), "organisée")
	H.ok(request(a, "RequestRace", "start"), "départ sans attendre")
	H.advance(Race.COUNTDOWN + 0.5)
	entryA.chassis.CFrame = CFrame.new(Race.GridCFrame(1).Position)
	runCircuit(entryA, Race.GetCircuit("hills"), 1, nil, 45)
	local state = lastState(a)
	H.eq(state.phase, "done", "terminée")
	H.eq(state.paid, false, "entraînement")
	H.eq(dataA.coins, before, "pas de gain seul")
	H.ok(dataA.race.best.hills, "record de la Montée des Villas")
	H.ok(H.lastNotify(a):find("record"), "message de record : " .. tostring(H.lastNotify(a)))
end)

H.test("temps limite : la course s'arrête 45 s après l'arrivée du premier", function()
	local entryA = CityService.GetCarEntry(a)
	local entryB, humanoidB = drive(b, City.ToWorld(Vector3.new(-280, 3, -30)))
	local _ = humanoidB
	H.advance(Race.CREATE_COOLDOWN + 1)
	H.ok(request(a, "RequestRace", "create", "boulevard"), "organisée")
	H.ok(request(b, "RequestRace", "join"), "rejointe")
	H.ok(request(a, "RequestRace", "start"), "départ")
	entryA.chassis.CFrame = CFrame.new(Race.GridCFrame(1).Position)
	entryB.chassis.CFrame = CFrame.new(Race.GridCFrame(2).Position)
	H.advance(Race.COUNTDOWN + 0.5)
	runCircuit(entryA, Race.GetCircuit("boulevard"), 1, nil, 50)
	H.eq(lastState(a).phase, "racing", "Bruno roule encore")
	H.advance(Race.AFTER_WINNER + 1)
	local state = lastState(a)
	H.eq(state.phase, "done", "terminée au temps limite")
	for _, r in state.racers do
		if r.userId == b.UserId then
			H.eq(r.out, "time", "Bruno hors délai")
		end
	end
end)

H.test("départ d'un pilote pendant la salle d'attente : l'organisation passe au suivant", function()
	H.advance(Race.CREATE_COOLDOWN + 1)
	H.ok(request(a, "RequestRace", "create", "coast"), "organisée")
	H.ok(request(b, "RequestRace", "join"), "rejointe")
	H.ok(request(a, "RequestRace", "leave"), "Alice quitte")
	H.eq(lastState(b).hostId, b.UserId, "Bruno organise")
	H.ok(request(b, "RequestRace", "leave"), "Bruno quitte")
	H.eq(RaceService.GetCurrent(), nil, "course annulée")
	H.eq(lastState(b).phase, "idle", "plus de bannière")
end)

H.test("profil abîmé : statistiques des courses réparées", function()
	local clean = Race.Sanitize({ day = "x", rewarded = 999, wins = -3, best = { boulevard = 0 / 0, coast = 75.5, faux = 10 } })
	H.eq(clean.rewarded, Race.DAILY_REWARDS, "borné")
	H.eq(clean.wins, 0, "victoires positives")
	H.eq(clean.best.boulevard, nil, "NaN supprimé")
	H.eq(clean.best.coast, 75.5, "record gardé")
	H.eq(clean.best.faux, nil, "circuit inconnu supprimé")
	H.eq(Race.FormatTime(83.44), "1:23.4", "chrono lisible")
	H.checkSerializable(Race.Sanitize(nil), "race", true)
end)

H.test("client : bannière d'invitation, bouton Rejoindre, compte à rebours, résultats", function()
	local gui = H.startClient(MODULES, b)
	local _ = gui
	local playerGui = b.PlayerGui
	local entryA = CityService.GetCarEntry(a)
	H.advance(Race.CREATE_COOLDOWN + 1)
	H.ok(request(a, "RequestRace", "create", "boulevard"), "organisée")
	H.advance(0.3)
	local banner = H.findText(playerGui, "Alice organise", "TextLabel")
	H.ok(banner, "bannière d'invitation chez Bruno")
	H.click(playerGui, "Rejoindre")
	H.flush()
	H.eq(#lastState(a).racers, 2, "Bruno a rejoint en cliquant")
	H.ok(request(a, "RequestRace", "start"), "départ")
	H.advance(0.3)
	H.ok(H.findText(playerGui, "3", "TextLabel") or H.findText(playerGui, "2", "TextLabel"), "compte à rebours affiché")
	local beacon = workspace:FindFirstChild("RaceCheckpoint")
	H.ok(beacon and not beacon.CanCollide, "repère du premier point de passage, sans collision")
	H.advance(Race.COUNTDOWN + 0.5)
	entryA.chassis.CFrame = CFrame.new(Race.GridCFrame(1).Position)
	runCircuit(entryA, Race.GetCircuit("boulevard"), 1, nil, 50)
	H.click(playerGui, "Quitter")
	H.flush()
	H.advance(0.3)
	H.ok(H.findText(playerGui, "Résultats de la course", "TextLabel"), "tableau des résultats")
	H.ok(H.findText(playerGui, "1. Alice", "TextLabel"), "Alice première")
	H.ok(not workspace:FindFirstChild("RaceCheckpoint"), "repère retiré")
end)

H.finish()
