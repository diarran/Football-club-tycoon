-- Matchs amicaux entre joueurs du serveur : invitation à n'importe quel club,
-- style choisi par chacun, bonus limité, bilan face à face, score annoncé,
-- même paire bloquée quelques minutes, aucune triche possible côté client.
local S = H.boot(MODULES)
local Friends = mock.run(MODULES.Friends)
local FriendService = mock.run(MODULES.FriendService)
local C = S.Config.Challenge
local Challenge = S.ChallengeService

-- Personne n'est ami Roblox ici : l'amical doit marcher quand même.
FriendService.IsFriendsWith = function()
	return false
end

local a = H.join(1, "Alice")
local b = H.join(2, "Bruno")
local c = H.join(3, "Chloé")
H.advance(2)
local da = S.PlayerDataService.GetData(a)
local db = S.PlayerDataService.GetData(b)
local dc = S.PlayerDataService.GetData(c)

local function lastResult(p)
	local list = H.received(p, "MatchResult")
	return list[#list] and list[#list][1]
end

local function incoming(p)
	local list = H.received(p, "ChallengeUpdated")
	local state = list[#list] and list[#list][1]
	return state and state.incoming[1]
end

local function settle()
	H.advance(
		math.max(C.SEND_COOLDOWN_SECONDS, C.PAIR_COOLDOWN_SECONDS, C.EXPIRE_SECONDS, Friends.FRIENDLY_PAIR_COOLDOWN_SECONDS)
			+ 1
	)
end

local function play(from, to, fromTactic, toTactic)
	H.fire(from, "RequestChallenge", "player:" .. to.UserId, 0, fromTactic)
	local entry = incoming(to)
	assert(entry, "invitation reçue")
	H.fire(to, "RequestChallengeResponse", entry.id, true, toTactic)
	return lastResult(from), lastResult(to)
end

H.test("amical avec un club qui n'est pas ami Roblox : invitation, acceptation, résultat", function()
	da.coins, db.coins = 2000, 2000
	H.fire(a, "RequestChallenge", "player:2", 0, "Offensive")
	local entry = incoming(b)
	H.ok(entry and entry.friendly, "Bruno voit un match amical")
	H.eq(entry.friend, false, "pas d'étiquette Ami")
	H.ok(H.lastNotify(b):find("match amical"), "Bruno est prévenu")
	H.fire(b, "RequestChallengeResponse", entry.id, true, "Counter")
	local ra, rb = lastResult(a), lastResult(b)
	H.ok(ra and rb, "les deux clubs voient le résultat")
	H.eq(ra.mode, "challenge", "popup de défi")
	H.eq(ra.friendly, true, "résultat amical")
	H.eq(ra.homeGoals, rb.awayGoals, "même score des deux côtés")
	H.eq(ra.awayGoals, rb.homeGoals, "même score des deux côtés (2)")
	H.eq(ra.myTactic, "Offensive", "style choisi par Alice à l'envoi")
	H.eq(ra.theirTactic, "Counter", "style choisi par Bruno à l'acceptation")
	H.eq(rb.myTactic, "Counter", "Bruno voit son style")
	H.eq(rb.theirTactic, "Offensive", "Bruno voit le style d'Alice")
end)

H.test("bonus : chacun en reçoit un, le gagnant un peu plus", function()
	local ra, rb = lastResult(a), lastResult(b)
	for _, r in { ra, rb } do
		local want = Friends.FRIENDLY_BONUS + (if r.outcome == "Win" then Friends.FRIENDLY_WIN_BONUS else 0)
		H.eq(r.friendlyBonus, want, "bonus " .. r.outcome)
	end
	H.eq(da.coins, 2000 + ra.friendlyBonus, "solde d'Alice")
	H.eq(db.coins, 2000 + rb.friendlyBonus, "solde de Bruno")
end)

H.test("bilan face à face enregistré pour chaque club", function()
	local ra, rb = lastResult(a), lastResult(b)
	H.eq(ra.record.wins + ra.record.draws + ra.record.losses, 1, "un amical au bilan d'Alice")
	H.eq(ra.record.wins, rb.record.losses, "victoires d'Alice = défaites de Bruno")
	H.eq(ra.record.draws, rb.record.draws, "nuls identiques")
	H.eq(da.friends.friendliesPlayed, 1, "compteur d'amicaux d'Alice")
	H.eq(S.PlayerDataService.BuildSnapshot(a).friends.friendliesPlayed, 1, "compteur dans l'instantané")
end)

H.test("score de l'amical annoncé aux autres joueurs du serveur", function()
	local note = H.lastNotify(c)
	H.ok(note and note:find("Match amical"), "Chloé voit l'annonce")
	H.ok(note:find(da.club.name, 1, true) and note:find(db.club.name, 1, true), "noms des deux clubs")
end)

H.test("anti-abus : même paire bloquée quelques minutes, dans les deux sens", function()
	H.advance(C.SEND_COOLDOWN_SECONDS + 1)
	local before = Challenge.PendingCount()
	H.fire(a, "RequestChallenge", "player:2", 0)
	H.eq(Challenge.PendingCount(), before, "Alice ne peut pas relancer Bruno tout de suite")
	H.ok(H.lastNotify(a):find("Rejouez dans"), "message d'attente")
	H.fire(b, "RequestChallenge", "player:1", 0)
	H.eq(Challenge.PendingCount(), before, "Bruno non plus")
	-- Un autre adversaire reste possible.
	H.fire(a, "RequestChallenge", "player:3", 0)
	H.eq(Challenge.PendingCount(), before + 1, "Alice peut inviter Chloé")
	H.fire(c, "RequestChallengeResponse", incoming(c).id, false)
	settle()
	H.fire(a, "RequestChallenge", "player:2", 0)
	H.eq(Challenge.PendingCount(), 1, "après le délai, nouvel amical possible")
	H.fire(b, "RequestChallengeResponse", incoming(b).id, false)
end)

H.test("invitations croisées : un seul amical joué", function()
	settle()
	H.fire(a, "RequestChallenge", "player:2", 0)
	H.fire(b, "RequestChallenge", "player:1", 0)
	H.eq(Challenge.PendingCount(), 2, "deux invitations croisées")
	local played = da.friends.friendliesPlayed
	H.fire(b, "RequestChallengeResponse", incoming(b).id, true)
	H.fire(a, "RequestChallengeResponse", incoming(a).id, true)
	H.eq(da.friends.friendliesPlayed, played + 1, "un seul amical compté")
	H.eq(Challenge.PendingCount(), 0, "l'autre invitation est annulée")
end)

H.test("bonus plafonné par jour, aucune monnaie créée au-delà", function()
	for _ = 1, Friends.FRIENDLY_BONUS_PER_DAY do
		settle()
		play(a, c)
	end
	H.eq(S.PlayerDataService.BuildSnapshot(a).friends.friendlyLeft, 0, "plus de bonus aujourd'hui")
	settle()
	local before = da.coins + dc.coins
	local ra = play(a, c)
	H.eq(ra.friendlyBonus, 0, "amical sans bonus")
	H.eq(da.coins + dc.coins, before, "aucune monnaie créée")
end)

H.test("valeurs envoyées par un client tricheur : ignorées sans erreur", function()
	settle()
	da.tactic = "Defensive"
	local ra = play(a, b, "SuperTactique", { 1 })
	H.eq(ra.myTactic, "Defensive", "style inconnu : dernier style du club")
	settle()
	H.fire(a, "RequestChallenge", "player:2", 0, string.rep("x", 5000))
	local entry = incoming(b)
	H.fire(b, "RequestChallengeResponse", entry.id, true, 42)
	H.ok(lastResult(b).myTactic ~= nil, "match joué quand même")
end)

H.test("bilan abîmé ou trop d'adversaires : réparé et limité", function()
	settle()
	da.friends.records = { ["2"] = { w = "x", d = 0 / 0, l = -5 }, bad = 7 }
	local ra = play(a, b)
	H.eq(ra.record.wins + ra.record.draws + ra.record.losses, 1, "bilan repart proprement")
	for i = 1, Friends.FRIENDLY_RECORD_MAX + 10 do
		da.friends.records[tostring(1000 + i)] = { w = 1, d = 0, l = 0, at = i }
	end
	settle()
	play(a, b)
	local size = 0
	for _ in da.friends.records do
		size += 1
	end
	H.eq(size, Friends.FRIENDLY_RECORD_MAX, "les plus anciens sont oubliés")
	H.ok(da.friends.records["1001"] == nil, "adversaire le plus ancien retiré")
	H.ok(da.friends.records["2"] ~= nil, "adversaire récent gardé")
end)

H.test("client : bouton Match amical dans Matchs, style et bilan dans le résultat", function()
	settle()
	local gui = H.startClient(MODULES, a)
	local UI = mock.run(MODULES.Client_UIController)
	UI.SetMenuOpen(true)
	UI.OpenTab("Matches")
	H.flush()
	H.ok(H.findText(gui, "Match amical avec n'importe quel club"), "explication du bonus")
	H.click(gui, "🤝 Match amical")
	local entry = incoming(b)
	H.ok(entry and entry.friendly, "invitation envoyée depuis l'onglet Matchs")
	H.fire(b, "RequestChallengeResponse", entry.id, true)
	H.flush()
	H.ok(H.findText(gui, "Ton style :"), "styles affichés")
	H.ok(H.findText(gui, "Bilan face à"), "bilan affiché")
	-- Invitation reçue : le style qui sera joué est rappelé.
	settle()
	H.fire(b, "RequestChallenge", "player:1", 0)
	H.flush()
	UI.OpenTab("Matches")
	H.flush()
	H.ok(H.findText(gui, "Ton style pour ce match"), "style rappelé sur l'invitation")
end)

H.finish()
