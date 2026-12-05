-- Passe de stabilité (05/12/2026) après les interviews (#68), les derbys (#69),
-- les boutons au sol (#70) et le tableau de bord « Soir de match » (#71) :
-- pas de derby en boucle en changeant de rival à chaque match, fiches d'aide
-- « Derbys » et « Interviews » dans les 4 langues avec les vrais chiffres,
-- boutons au sol cohérents avec l'onglet Stade.
local S = H.boot(MODULES)
local Rivalry = mock.run(MODULES.Rivalry)
local Help = mock.run(MODULES.Help)
local Locale = mock.run(MODULES.Locale)
local Reputation = mock.run(MODULES.Reputation)
local UnlockPads = mock.run(MODULES.UnlockPads)
local MatchService, Config = S.MatchService, S.Config

local a = H.join(5301, "Rotation")
local dataA = S.PlayerDataService.GetData(a)
dataA.tutorial.completed = true

local function play(opponent: string)
	dataA.club.divisionPoints = 0
	for _, footballer in dataA.squad do
		footballer.injuredUntil = 0
		footballer.suspended = 0
		footballer.energy = 100
	end
	H.advance(Config.MATCH_COOLDOWN_SECONDS + 1)
	local before = #H.received(a, "MatchResult")
	H.fire(a, "RequestMatch", opponent, "Balanced")
	local results = H.received(a, "MatchResult")
	H.ok(#results > before, "match joué contre " .. opponent)
	return results[#results][1]
end

H.test("derbys : un seul toutes les 10 min, même en changeant de rival", function()
	-- Deux clubs fictifs deviennent rivaux (3 matchs chacun).
	for _ = 1, Rivalry.RIVAL_MEETINGS do
		play("ai:1")
		play("ai:2")
	end
	H.advance(Rivalry.DERBY_COOLDOWN + 1)
	local first = play("ai:1")
	H.ok(first.rivalry and first.rivalry.derby, "1er rival : derby")
	local second = play("ai:2")
	H.ok(second.rivalry and second.rivalry.rival, "2e club bien rival")
	H.ok(not second.rivalry.derby, "2e rival juste après : pas de derby")
	H.eq(second.rewards.derby, 0, "pas de bonus derby en changeant de rival")
	local snap = MatchService.RivalrySnapshot(a, dataA)
	for key, club in snap.clubs do
		if club.rival then
			H.ok(club.waitLeft > 0, "attente affichée pour " .. key)
		end
	end
	H.advance(Rivalry.DERBY_COOLDOWN + 1)
	local later = play("ai:2")
	H.ok(later.rivalry.derby, "derby de nouveau après le délai")
end)

H.test("règle : le délai compte le dernier derby contre n'importe quel rival", function()
	local data = { rivalries = Rivalry.Default() }
	for i = 1, Rivalry.RIVAL_MEETINGS do
		Rivalry.Record(data, "ai:D7:1", "A", "Win", { now = i })
		Rivalry.Record(data, "ai:D7:2", "B", "Win", { now = i })
	end
	Rivalry.Record(data, "ai:D7:1", "A", "Win", { derby = true, now = 1000 })
	H.eq(Rivalry.LastDerbyAt(data.rivalries), 1000, "dernier derby retenu")
	H.ok(not Rivalry.Check(data, "ai:D7:2", { now = 1001 }).derby, "autre rival bloqué")
	H.ok(Rivalry.Check(data, "ai:D7:2", { now = 1000 + Rivalry.DERBY_COOLDOWN }).derby, "libre après le délai")
	-- Club d'un joueur proche jamais rencontré : bloqué aussi pendant le délai.
	local human = Rivalry.Check(data, "player:9", { human = true, myDivision = "D7", theirDivision = "D7", now = 1001 })
	H.ok(human.rival and not human.derby and human.waitLeft > 0, "joueur proche : rival, derby après le délai")
	H.eq(Rivalry.LastDerbyAt(nil), 0, "profil vide")
end)

H.test("aide : fiches Derbys et Interviews, 4 langues, chiffres du jeu", function()
	H.ok(Help.Get("rivals"), "fiche derbys")
	H.ok(Help.Get("press"), "fiche interviews")
	local percent = tostring(math.floor(Rivalry.DERBY_TICKETS * 100 + 0.5))
	local minutes = tostring(math.floor(Rivalry.DERBY_COOLDOWN / 60))
	local expires = tostring(math.floor(Reputation.PRESS_EXPIRES / 60))
	for _, lang in { "fr", "en", "es", "pt" } do
		for _, id in { "rivals", "press" } do
			for _, part in { "title", "text" } do
				local key = "help." .. id .. "." .. part
				local text = Locale.T(lang, key)
				H.ok(text ~= key and text ~= "", key .. " en " .. lang)
			end
		end
		local rivals = Locale.T(lang, "help.rivals.text")
		H.ok(rivals:find(percent, 1, true) ~= nil, "billetterie +" .. percent .. " % (" .. lang .. ")")
		H.ok(rivals:find(minutes .. " min", 1, true) ~= nil, minutes .. " min (" .. lang .. ")")
		H.ok(rivals:find(tostring(Rivalry.RIVAL_MEETINGS), 1, true) ~= nil, "3 matchs (" .. lang .. ")")
		H.ok(Locale.T(lang, "help.press.text"):find(expires .. " min", 1, true) ~= nil, "15 min (" .. lang .. ")")
		local line = Locale.T(lang, "rivalry.help", { percent = percent, minutes = minutes })
		H.ok(line:find(minutes .. " min", 1, true) ~= nil and not line:find("{", 1, true), "rivalry.help complet (" .. lang .. ")")
	end
end)

H.test("boutons au sol : même prix et même demande que l'onglet Stade", function()
	local pads = UnlockPads.Candidates(dataA)
	H.ok(#pads > 0, "propositions")
	for _, pad in pads do
		if pad.kind == "building" then
			local level = dataA.buildings[pad.id] or 1
			H.eq(pad.level, level + 1, "niveau suivant " .. pad.id)
			local remote, args = UnlockPads.Request(pad)
			H.eq(remote, "RequestUpgrade", "demande " .. pad.id)
			H.eq(args[1], pad.id, "argument " .. pad.id)
		end
	end
	H.eq(#H.errors, 0, "erreurs : " .. tostring(H.errors[1]))
end)
