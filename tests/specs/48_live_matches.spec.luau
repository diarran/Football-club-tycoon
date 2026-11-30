-- Matchs en direct au stade : le match d'un club se rejoue en temps réel dans
-- son stade, les autres joueurs du serveur peuvent venir le regarder (bouton
-- « Regarder » ou en passant près du stade), le public réagit aux buts.
local S = H.boot(MODULES)
local LiveMatch = mock.run(MODULES.LiveMatch)
local LiveMatchService = mock.run(MODULES.LiveMatchService)
local R = mock.run(MODULES.MatchReplay)
local WorldConfig = mock.run(MODULES.WorldConfig)

local host = H.join(1, "Hote")
local visitor = H.join(2, "Visiteur")
local hostSlot = S.ClubService.GetSlot(host)

-- Personnage du visiteur, loin des stades au départ.
local character = Instance.new("Model")
character.Name = "Character"
local rootPart = Instance.new("Part")
rootPart.Name = "HumanoidRootPart"
rootPart.Parent = character
character.PrimaryPart = rootPart
local function standAt(position: Vector3)
	rootPart.CFrame = CFrame.new(position)
	rootPart.Position = position
end
local FAR = Vector3.new(5000, 3, 5000)
standAt(FAR)
visitor.Character = character

local gui = H.startClient(MODULES, visitor)
local Replay = mock.run(MODULES.Client_MatchReplayController)
local Live = mock.run(MODULES.Client_LiveMatchController)

local function play()
	H.advance(S.Config.MATCH_COOLDOWN_SECONDS + 1)
	local before = #H.received(host, "MatchResult")
	H.fire(host, "RequestMatch", "ai", "Balanced")
	local results = H.received(host, "MatchResult")
	return if #results > before then results[#results][1] else nil
end

local function lastReplay()
	local got = H.received(visitor, "MatchReplay")
	return got[#got]
end

local function stopAll()
	if Replay.IsPlaying() then
		Replay.Skip()
	end
	H.frames(1)
end

H.test("direct : le match joué passe en direct, les autres le reçoivent au coup d'envoi", function()
	local before = #H.received(visitor, "MatchReplay")
	local result = play()
	H.ok(result and result.replay, "match joué avec replay")
	local list = LiveMatchService.List()
	H.eq(#list, 1, "un match en direct")
	H.eq(list[1].slotIndex, hostSlot, "dans le stade du club hôte")
	H.eq(list[1].kind, "league", "championnat")
	H.eq(list[1].host, host.UserId, "club hôte")
	H.eq(list[1].homeName, result.homeName, "nom du club")
	local got = H.received(visitor, "MatchReplay")
	H.eq(#got, before + 1, "replay envoyé au visiteur")
	local args = got[#got]
	H.eq(args[1].slotIndex, hostSlot, "même terrain")
	H.ok(type(args[1].liveId) == "number", "numéro du direct")
	H.eq(args[2], 0, "coup d'envoi")
	H.eq(args[3], false, "pas de « Regarder » demandé")
	H.eq(#H.received(host, "MatchReplay"), 0, "l'hôte a son propre replay")
	local lists = H.received(visitor, "LiveMatchesUpdated")
	H.ok(#lists >= 1 and #lists[#lists][1] == 1, "liste des directs envoyée")
	-- Loin du stade : rien ne se joue, mais l'annonce « Regarder » s'affiche.
	H.ok(not Replay.IsPlaying(), "visiteur loin : pas de replay automatique")
	H.ok(Live.IsAnnouncing(), "annonce en direct")
	H.ok(H.findText(gui, "En direct :"), "texte de l'annonce")
	H.ok(H.findText(gui, "Regarder", "TextButton"), "bouton Regarder de l'annonce")
	-- Le replay ne change rien au résultat : le score du direct est celui du match.
	local h, a = R.ScoreAt(args[1].timeline, args[1].timeline.duration)
	H.ok(h == result.homeGoals and a == result.awayGoals, "score final du direct = score du serveur")
	H.frames(math.ceil(LiveMatch.ANNOUNCE_SECONDS * 30) + 60)
	H.ok(not Live.IsAnnouncing(), "l'annonce disparaît seule")
end)

H.test("regarder : le serveur place le visiteur au bord du terrain, au bon moment du match", function()
	H.advance(8)
	H.clearSent()
	H.fire(visitor, "RequestWatchMatch", hostSlot)
	local args = lastReplay()
	H.ok(args, "replay renvoyé")
	H.ok(math.abs(args[2] - 8) < 0.01, "temps écoulé transmis : " .. tostring(args and args[2]))
	H.eq(args[3], true, "mode Regarder")
	local spot = LiveMatch.WatchSpot(hostSlot)
	H.ok((rootPart.CFrame.Position - spot.Position).Magnitude < 0.1, "visiteur au bord du terrain")
	local pitch = WorldConfig.getPlotCFrame(hostSlot) * Vector3.new(WorldConfig.LAYOUT.Pitch.x, 0, WorldConfig.LAYOUT.Pitch.z)
	H.ok((spot.Position - pitch).Magnitude < 60, "place proche du rond central")
	-- Le client rejoue à partir de 8 s, en vue TV, avec le bandeau du direct.
	H.ok(Replay.IsPlaying(), "match affiché")
	local d = Replay.Debug()
	H.ok(d.spectator and d.tv, "spectateur en vue TV")
	H.ok(math.abs(d.t - 8) < 0.2, "au bon moment du match")
	H.eq(d.liveId, args[1].liveId, "bon direct")
	H.ok(H.findText(gui, "EN DIRECT"), "bandeau EN DIRECT")
	H.ok(H.findText(gui, "Quitter", "TextButton"), "bouton Quitter")
	H.ok(not H.findText(gui, "Avance rapide"), "pas d'avance rapide pour un spectateur")
	-- Le club hôte est prévenu une fois.
	local message = H.lastNotify(host)
	H.ok(message and message:find("Visiteur", 1, true), "l'hôte voit qui regarde : " .. tostring(message))
	-- Vue libre / vue TV.
	H.click(gui, "Vue libre")
	H.ok(not Replay.Debug().tv, "vue libre")
	H.eq(workspace.CurrentCamera.CameraType, Enum.CameraType.Custom, "caméra rendue au joueur")
	H.click(gui, "Vue TV")
	H.ok(Replay.Debug().tv, "vue TV")
	-- Trop vite : refusé. Plus tard : accepté, sans re-prévenir l'hôte.
	local n = #H.received(visitor, "MatchReplay")
	H.fire(visitor, "RequestWatchMatch", hostSlot)
	H.eq(#H.received(visitor, "MatchReplay"), n, "demande trop rapide refusée")
	H.advance(LiveMatch.WATCH_COOLDOWN + 0.5)
	local hostNotes = #H.received(host, "Notify")
	H.fire(visitor, "RequestWatchMatch", hostSlot)
	H.eq(#H.received(visitor, "MatchReplay"), n + 1, "nouvelle demande acceptée")
	H.eq(#H.received(host, "Notify"), hostNotes, "hôte prévenu une seule fois par spectateur")
	H.eq(LiveMatchService.List()[1].watchers, 1, "un spectateur compté")
	stopAll()
end)

H.test("refus : son propre match, terrain sans match, valeurs bizarres, match terminé", function()
	H.advance(LiveMatch.WATCH_COOLDOWN + 1)
	H.fire(host, "RequestWatchMatch", hostSlot)
	H.eq(#H.received(host, "MatchReplay"), 0, "pas pour son propre match")
	local before = #H.received(visitor, "MatchReplay")
	for _, bad in { "1", 0, 99, -1, 1.5, math.huge, 0 / 0 } do
		H.advance(LiveMatch.WATCH_COOLDOWN + 1)
		H.fire(visitor, "RequestWatchMatch", bad)
	end
	H.advance(LiveMatch.WATCH_COOLDOWN + 1)
	H.fire(visitor, "RequestWatchMatch")
	H.eq(#H.received(visitor, "MatchReplay"), before, "aucune valeur bizarre acceptée")
	H.eq(#H.errors, 0, "aucune erreur serveur")
	-- Fin du match : il n'est plus en direct.
	H.advance(R.MAX_SECONDS + 1)
	H.eq(#LiveMatchService.List(), 0, "match terminé retiré")
	H.fire(visitor, "RequestWatchMatch", hostSlot)
	H.eq(#H.received(visitor, "MatchReplay"), before, "match terminé : refusé")
	local message = H.lastNotify(visitor)
	H.ok(message and message:find("terminé", 1, true), "message clair : " .. tostring(message))
end)

-- Replay fabriqué : buts à la 10e (domicile) et à la 60e (extérieur).
local function craftedReplay(liveId)
	local events = { { minute = 10, side = "home", scorer = "A" }, { minute = 60, side = "away", scorer = "B" } }
	return {
		slotIndex = hostSlot,
		liveId = liveId,
		timeline = R.Build(events, 1234),
		homeName = "Domicile",
		awayName = "Exterieur",
		homeColor = { 200, 30, 30 },
		awayColor = { 30, 30, 200 },
		crowdLevel = 3,
		homeGoals = 1,
		awayGoals = 1,
	}
end

local function goalEnd(timeline, n)
	local count = 0
	for _, action in timeline.actions do
		if action.kind == "goal" then
			count += 1
			if count == n then
				return action.t + R.ActionSeconds(timeline)
			end
		end
	end
	return nil
end

H.test("client : arriver en cours de match montre le bon score sans refêter les buts passés", function()
	local replay = craftedReplay(9001)
	local afterFirst = goalEnd(replay.timeline, 1) + 3
	local secondAt = goalEnd(replay.timeline, 2)
	H.ok(afterFirst < secondAt, "deux buts séparés")
	H.ok(Replay.Play(replay, { spectator = true, watch = true, startAt = afterFirst }), "rejoint en cours")
	local d = Replay.Debug()
	H.eq(d.home, 1, "1-0 affiché d'emblée")
	H.eq(d.away, 0, "0 à l'extérieur")
	H.eq(d.goals, 0, "le but passé n'est pas refêté")
	H.ok(H.findText(gui, "Domicile  1 - 0  Exterieur"), "tableau d'affichage au bon score")
	-- Match presque fini : on ne le rejoint plus.
	stopAll()
	H.eq(Replay.Play(replay, { spectator = true, watch = true, startAt = replay.timeline.duration - 0.5 }), false, "trop tard")
	H.eq(Replay.Play(replay, { spectator = true, watch = true, startAt = 0 / 0 }), false, "temps invalide")
	H.ok(not Replay.IsPlaying(), "rien en cours")
end)

H.test("public : les supporters de l'équipe qui marque sautent, les autres restent assis ; « Ooh » sur les arrêts", function()
	local replay = craftedReplay(9002)
	H.ok(Replay.Play(replay, { spectator = true, watch = true, startAt = 0 }), "lancé")
	local fans = Replay.Debug().fans
	H.ok(fans > 0, "public présent")
	-- Juste après le but à domicile.
	local goalAt = goalEnd(replay.timeline, 1)
	while Replay.Debug().t < goalAt + 0.4 do
		Replay.Step(0.05)
	end
	local d = Replay.Debug()
	H.eq(d.goals, 1, "but fêté")
	H.ok(d.standing > 0, "des supporters debout : " .. d.standing)
	H.ok(d.standing < fans, "les supporters adverses restent assis : " .. d.standing .. "/" .. fans)
	-- Arrêt ou tir à côté : tout le stade se lève un instant.
	local shot = nil
	for _, action in replay.timeline.actions do
		if action.kind ~= "goal" and action.t > goalAt + 3 then
			shot = action
			break
		end
	end
	if shot then
		local at = shot.t + R.ActionSeconds(replay.timeline) * 0.8 + 0.4
		while Replay.Debug() and Replay.Debug().t < at do
			Replay.Step(0.05)
		end
		local o = Replay.Debug()
		if o and o.t < goalEnd(replay.timeline, 2) - R.ActionSeconds(replay.timeline) then
			H.ok(o.ooh >= 1, "« Ooh » du public")
			H.eq(o.standing, fans, "tout le stade debout")
		end
	end
	stopAll()
end)

H.test("client : en passant près d'un stade en direct, on voit le match ; « Quitter » ne le relance pas", function()
	standAt(FAR)
	local result = play()
	H.ok(result, "nouveau match")
	H.ok(not Replay.IsPlaying(), "loin : rien")
	-- Le visiteur arrive à pied près du stade.
	standAt(LiveMatch.WatchSpot(hostSlot).Position)
	H.frames(60)
	H.ok(Replay.IsPlaying(), "match vu en arrivant")
	local d = Replay.Debug()
	H.ok(d.spectator and not d.tv, "spectateur, caméra libre")
	H.ok(d.t > 1 and d.t < 3, "au bon moment : " .. d.t)
	local skip = gui:FindFirstChild("MatchReplayGui") and gui.MatchReplayGui:FindFirstChild("Skip")
	H.ok(skip and skip.Text == "Quitter", "bouton Quitter du spectateur")
	skip.Activated:Fire()
	H.flush()
	H.ok(not Replay.IsPlaying(), "quitté")
	H.frames(90)
	H.ok(not Replay.IsPlaying(), "pas relancé tout seul")
	-- Onglet Matchs : carte des directs et bouton Regarder.
	local UI = mock.run(MODULES.Client_UIController)
	UI.SetMenuOpen(true)
	UI.OpenTab("Matches")
	H.ok(H.findText(gui, "Matchs en direct au stade"), "carte des matchs en direct")
	H.ok(H.findText(gui, "Championnat"), "type de match")
	H.advance(LiveMatch.WATCH_COOLDOWN + 1)
	H.click(gui, "📺 Regarder")
	H.ok(Replay.IsPlaying() and Replay.Debug().tv, "regardé de nouveau, en vue TV")
end)

H.test("le club hôte quitte le serveur : le direct s'arrête pour les spectateurs", function()
	H.ok(Replay.IsPlaying(), "toujours en train de regarder")
	H.leave(host)
	H.eq(#LiveMatchService.List(), 0, "plus de direct")
	H.ok(not Replay.IsPlaying(), "le spectateur le quitte")
	H.eq(#H.errors, 0, "aucune erreur")
end)

H.test("coupes : Coupe nationale et Coupe d'Europe passent aussi en direct", function()
	local cupHost = H.join(3, "Coupe")
	local replay = craftedReplay(nil)
	replay.slotIndex = S.ClubService.GetSlot(cupHost)
	local id = LiveMatchService.Start(cupHost, replay, "cup")
	H.ok(id, "direct lancé")
	local entry = LiveMatchService.List()[1]
	H.eq(entry.kind, "cup", "Coupe nationale")
	H.eq(LiveMatchService.Start(cupHost, { slotIndex = 99 }, "cup"), nil, "replay invalide refusé")
	H.ok(LiveMatch.KINDS.euro, "Coupe d'Europe connue")
	-- Les deux services branchent bien le direct.
	H.advance(S.Config.MATCH_COOLDOWN_SECONDS + 1)
	H.fire(cupHost, "RequestCupMatch", "Balanced")
	local results = H.received(cupHost, "MatchResult")
	H.ok(#results > 0 and results[#results][1].replay, "match de coupe joué avec replay")
	if #results > 0 and results[#results][1].replay then
		H.eq(LiveMatchService.List()[1].kind, "cup", "match de coupe en direct")
	end
	H.eq(#H.errors, 0, "aucune erreur")
end)

H.finish()
