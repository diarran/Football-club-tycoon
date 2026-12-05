-- Interview d'après-match : une question après chaque match officiel
-- (championnat, Coupe nationale, Coupe d'Europe), 3 réponses (humble,
-- confiante, critique) qui touchent la réputation, le moral des joueurs et
-- l'humeur des supporters. Réutilise la question en attente de la conférence
-- de presse (ReputationService), qui garde toujours la priorité.
local S = H.boot(MODULES)
local Reputation = mock.run(MODULES.Reputation)
local ReputationService = S.ReputationService or mock.run(MODULES.ReputationService)
local MatchService, Config, Locale = S.MatchService, S.Config, S.Locale
local realSimulate = MatchService.Simulate

local function forceScore(mine: number?, theirs: number?)
	if mine == nil then
		MatchService.Simulate = realSimulate
		return
	end
	MatchService.Simulate = function(home, away, weather)
		local score = realSimulate(home, away, weather)
		score.homeGoals, score.awayGoals = mine, theirs
		score.events = {}
		return score
	end
end

local p = H.join(1, "Testeur")
local data = S.PlayerDataService.GetData(p)
data.tutorial.completed = true

local function heal(energy: number?)
	data.club.division = "D7"
	data.club.divisionPoints = 0
	for _, footballer in data.squad do
		footballer.injuredUntil = 0
		footballer.suspended = 0
		footballer.energy = energy or 100
	end
end

local function play(mine: number, theirs: number)
	heal()
	forceScore(mine, theirs)
	H.advance(Config.MATCH_COOLDOWN_SECONDS + 1)
	local before = #H.received(p, "MatchResult")
	H.fire(p, "RequestMatch", "ai", "Balanced")
	forceScore()
	local results = H.received(p, "MatchResult")
	H.ok(#results > before, "match joué")
	return results[#results][1]
end

local function reset(score: number?)
	data.reputation.score = score or 20
	data.reputation.pending = { id = 0, topic = "", at = 0 }
	data.reputation.buzz = { kind = "", matches = 0 }
	data.reputation.sincePress = 0 -- pas de conférence de presse pour un gros score
	data.reputation.streak = 0
	data.reputation.provocative = false
	data.reputation.mood = 0
end

local function findNamed(root, name: string)
	for _, d in root:GetDescendants() do
		if d.Name == name then
			return d
		end
	end
	return nil
end

H.test("règles : 3 réponses, effets selon le résultat, valeurs inconnues refusées", function()
	H.eq(#Reputation.InterviewAnswers, 3, "3 réponses")
	local humble = Reputation.InterviewEffect("humble", "Win")
	H.eq(humble.reputation, 1, "humble : réputation +1")
	H.ok(humble.energy > 0 and humble.mood == 0, "humble : moral, pas d'effet supporters")
	local confident = Reputation.InterviewEffect("confident", "Win")
	H.eq(confident.reputation, 2, "confiant après une victoire : +2")
	H.eq(Reputation.InterviewEffect("confident", "Loss").reputation, 0, "confiant après une défaite : sonne creux")
	local critical = Reputation.InterviewEffect("critical", "Loss")
	H.ok(critical.energy < 0 and critical.mood > 0, "critique : joueurs vexés, supporters conquis")
	for answer in Reputation.InterviewEffects do
		for _, outcome in Reputation.InterviewOutcomes do
			local effect = Reputation.InterviewEffect(answer, outcome)
			H.ok(effect.reputation >= 0, "jamais de réputation perdue : " .. answer .. " " .. outcome)
			H.ok(effect.mood <= Reputation.MOOD_MAX, "humeur plafonnée")
		end
	end
	H.eq(Reputation.InterviewEffect("provocative", "Win"), nil, "réponse de conférence refusée")
	H.eq(Reputation.InterviewEffect("humble", "Penalty"), nil, "résultat inconnu refusé")
	H.ok(Reputation.IsPending({ topic = "interview", outcome = "Draw" }), "interview valide")
	H.ok(not Reputation.IsPending({ topic = "interview", outcome = 3 }), "interview abîmée")
	H.ok(Reputation.IsPending({ topic = "derby" }), "conférence toujours valide")
end)

H.test("après un match du championnat : interview proposée, envoyée au client", function()
	reset(20)
	local result = play(1, 1)
	H.ok(result.reputation.interview, "interview annoncée dans le résultat")
	H.ok(not result.reputation.press, "pas de conférence de presse")
	H.eq(data.reputation.pending.topic, "interview", "question en attente")
	H.eq(data.reputation.pending.outcome, "Draw", "selon le résultat")
	local pending = S.PlayerDataService.BuildSnapshot(p).reputation.pending
	H.eq(pending.topic, "interview", "dans l'instantané")
	H.eq(pending.outcome, "Draw", "résultat envoyé")
	H.ok(pending.expiresIn > 0, "durée de la question")
	-- Le match suivant remplace l'interview non répondue.
	play(0, 1)
	H.eq(data.reputation.pending.outcome, "Loss", "nouvelle interview après le match suivant")
end)

H.test("réponse humble : réputation +1, énergie des joueurs +5", function()
	reset(20)
	play(1, 0)
	for _, footballer in data.squad do
		footballer.energy = 50
	end
	local before = data.reputation.score
	H.fire(p, "RequestPressAnswer", "humble")
	H.eq(data.reputation.score, before + 1, "réputation")
	H.eq(data.squad[1].energy, 55, "moral : énergie +5")
	H.eq(data.reputation.mood, 0, "pas d'effet supporters")
	H.eq(data.reputation.buzz.kind, "", "le buzz de la presse n'est pas touché")
	H.eq(data.reputation.pending.id, 0, "question fermée")
	H.eq(data.reputation.interviews, 1, "interview comptée")
	local message, kind = H.lastNotify(p)
	H.eq(kind, "success", "message de réussite")
	H.ok(message:find("humble", 1, true), "message en français")
	H.fire(p, "RequestPressAnswer", "critical")
	H.eq(select(2, H.lastNotify(p)), "error", "une seule réponse")
	H.eq(data.squad[1].energy, 55, "rien de plus")
end)

H.test("réponse confiante : réputation +2 et billetterie +5 % au prochain match seulement", function()
	reset(20)
	play(1, 0)
	local before = data.reputation.score
	H.fire(p, "RequestPressAnswer", "confident")
	H.eq(data.reputation.score, before + 2, "réputation +2 après une victoire")
	H.eq(data.reputation.mood, 5, "supporters motivés")
	H.eq(S.PlayerDataService.BuildSnapshot(p).reputation.mood, 5, "humeur affichée")
	local result = play(1, 1)
	H.eq(result.rewards.press, math.floor(result.rewards.tickets * 5 / 100 + 0.5), "bonus de billetterie")
	H.ok(result.rewards.press > 0, "bonus positif")
	H.eq(data.reputation.mood, 0, "effet consommé")
	result = play(1, 1)
	H.eq(result.rewards.press, 0, "plus rien au match d'après")
end)

H.test("réponse critique après une défaite : supporters +10 %, joueurs vexés, jamais sous 0", function()
	reset(20)
	play(0, 2)
	for _, footballer in data.squad do
		footballer.energy = 3
	end
	local before, coins = data.reputation.score, data.coins
	H.fire(p, "RequestPressAnswer", "critical")
	H.eq(data.reputation.score, before + 1, "la franchise plaît")
	H.eq(data.reputation.mood, 10, "supporters conquis")
	H.eq(data.squad[1].energy, 0, "énergie jamais négative")
	H.eq(data.coins, coins, "aucun argent perdu")
end)

H.test("la conférence de presse passe avant l'interview et n'est jamais écrasée", function()
	reset(20)
	data.reputation.sincePress = Reputation.PRESS_GAP
	local result = play(4, 0)
	H.ok(result.reputation.press, "gros score : conférence")
	H.ok(not result.reputation.interview, "pas d'interview en plus")
	H.eq(data.reputation.pending.topic, "bigWin", "question de la presse")
	play(1, 1)
	H.eq(data.reputation.pending.topic, "bigWin", "la conférence non répondue reste")
	H.fire(p, "RequestPressAnswer", "confident")
	H.eq(data.reputation.pending.topic, "bigWin", "réponse d'interview refusée pour la presse")
	H.fire(p, "RequestPressAnswer", "skip")
	H.eq(data.reputation.pending.id, 0, "conférence passée")
end)

H.test("réponses invalides, « Ne pas répondre », expiration, tutoriel", function()
	reset(20)
	play(1, 0)
	for _, junk in { "provocative", "ambitious", "Humble", 42, {}, nil } do
		H.fire(p, "RequestPressAnswer", junk)
		H.eq(data.reputation.pending.topic, "interview", "réponse refusée : " .. tostring(junk))
	end
	H.eq(data.reputation.mood, 0, "aucun effet")
	H.fire(p, "RequestPressAnswer", "skip")
	H.eq(data.reputation.pending.id, 0, "interview passée sans conséquence")
	play(1, 0)
	H.advance(Reputation.PRESS_EXPIRES + 1)
	H.eq(S.PlayerDataService.BuildSnapshot(p).reputation.pending, nil, "interview expirée")
	H.fire(p, "RequestPressAnswer", "confident")
	H.eq(data.reputation.mood, 0, "trop tard : aucun effet")
	reset(20)
	data.tutorial.completed = false
	local result = play(1, 0)
	H.ok(not result.reputation.interview, "pas d'interview pendant le tutoriel")
	H.eq(data.reputation.pending.id, 0, "aucune question")
	data.tutorial.completed = true
end)

H.test("coupes : interview après un tour de coupe (gagné ou perdu) et en Coupe d'Europe", function()
	reset(20)
	local info = ReputationService.OnCupRound(p, data, false, false, false)
	H.ok(info.interview, "élimination : interview")
	H.eq(data.reputation.pending.outcome, "Loss", "défaite")
	reset(20)
	info = ReputationService.OnCupRound(p, data, true, false, false)
	H.ok(info.interview and data.reputation.pending.outcome == "Win", "tour gagné : interview")
	reset(20)
	info = ReputationService.OnCupRound(p, data, true, false, true)
	H.ok(info.press and not info.interview, "coupe gagnée : la conférence passe avant")
	reset(20)
	info = ReputationService.OnEuroMatch(p, data, "Draw")
	H.ok(info.interview, "Coupe d'Europe : interview")
	H.eq(data.reputation.pending.outcome, "Draw", "match nul")
	H.eq(info.delta, 0, "pas de réputation en plus pour le match lui-même")
	H.fire(p, "RequestPressAnswer", "humble")
	H.eq(data.reputation.pending.id, 0, "réponse acceptée")
end)

H.test("ancien profil ou valeurs abîmées : réparés sans rien casser", function()
	local q = H.join(2, "Ancien")
	local old = S.PlayerDataService.GetData(q)
	old.reputation.mood = "abîmé"
	old.reputation.interviews = nil
	old.reputation.pending = { id = 4, topic = "interview", outcome = "Bizarre", at = os.time() }
	ReputationService.Ensure(old)
	H.eq(old.reputation.mood, 0, "humeur réparée")
	H.eq(old.reputation.interviews, 0, "compteur réparé")
	H.eq(old.reputation.pending.id, 0, "interview abîmée retirée")
	old.reputation.mood = 999
	ReputationService.Ensure(old)
	H.eq(old.reputation.mood, Reputation.MOOD_MAX, "humeur plafonnée")
	H.leave(q)
end)

H.test("textes : questions, réponses et effets dans les 4 langues", function()
	local keys = { "interview.title", "interview.subtitle", "interview.open", "interview.coming", "reputation.mood" }
	for _, outcome in Reputation.InterviewOutcomes do
		table.insert(keys, "interview.q." .. outcome)
		for _, answer in Reputation.InterviewAnswers do
			table.insert(keys, "interview.a." .. outcome .. "." .. answer)
		end
	end
	for _, answer in Reputation.InterviewAnswers do
		table.insert(keys, "interview.style." .. answer)
		table.insert(keys, "interview.done." .. answer)
	end
	for _, key in { "reputation", "moraleUp", "moraleDown", "supporters" } do
		table.insert(keys, "interview.fx." .. key)
	end
	for _, lang in { "fr", "en", "es", "pt" } do
		for _, key in keys do
			H.ok(Locale.T(lang, key) ~= key, lang .. " " .. key)
		end
	end
	H.ok(Locale.T("en", "interview.q.Loss") ~= Locale.T("fr", "interview.q.Loss"), "anglais traduit")
end)

H.test("interface : interview après le résultat, effets affichés, réponse envoyée", function()
	reset(20)
	data.onboarding.done = true
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	H.clearSent()
	local gui = H.startClient(MODULES, p)
	local UI = mock.run(MODULES.Client_UIController)
	local welcome = findNamed(gui, "Welcome")
	if welcome and welcome.Visible then
		H.click(gui, "Super !")
	end
	play(2, 1)
	H.frames(5)
	local skip = H.findText(gui, "Passer", "TextButton")
	if skip then
		skip.Activated:Fire() -- replay 3D
		H.flush()
	end
	H.ok(H.findText(gui, "Un journaliste t'attend pour l'interview"), "annonce dans le résultat")
	H.click(gui, "Continuer")
	local popup = findNamed(gui, "PressConference")
	H.ok(popup and popup.Visible, "fenêtre de l'interview affichée")
	H.ok(H.findText(gui, "🎙️ Interview d'après-match"), "titre de l'interview")
	H.ok(H.findText(gui, "Belle victoire aujourd'hui"), "question selon le résultat")
	H.ok(H.findText(gui, "Confiant · Réputation +2 · Supporters : billetterie +5 %"), "effets affichés")
	H.ok(H.findText(gui, "Critique · Réputation 0 · Moral : énergie -5"), "effets négatifs affichés")
	H.click(gui, "« On a montré notre vraie valeur")
	H.eq(data.reputation.mood, 5, "réponse confiante envoyée au serveur")
	H.ok(not popup.Visible, "fenêtre fermée")
	-- Carte de l'accueil : humeur des supporters, et bouton pour répondre plus tard.
	data.reputation.pending = { id = 950, topic = "interview", outcome = "Loss", at = os.time() }
	S.PlayerDataService.MarkChanged(p)
	H.flush()
	UI.SetMenuOpen(true)
	UI.OpenTab("Home")
	H.ok(H.findText(gui, "📣 Supporters motivés"), "humeur affichée sur l'accueil")
	-- Bandeau doré du tableau de bord : texte de l'invitation + bouton « Répondre ».
	H.ok(H.findText(gui, "🎙️ Un journaliste t'attend"), "bandeau de la presse")
	local pressOpen
	for _, d in gui:GetDescendants() do
		if d.Name == "PressOpen" then
			pressOpen = d
		end
	end
	H.ok(pressOpen and pressOpen.Text == "Répondre", "bouton Répondre")
	pressOpen.Activated:Fire()
	H.flush()
	H.ok(H.findText(gui, "Défaite aujourd'hui"), "interview rouverte")
	H.click(gui, "Ne pas répondre")
	H.eq(data.reputation.pending.id, 0, "interview passée")
	UI.SetMenuOpen(false)
end)
