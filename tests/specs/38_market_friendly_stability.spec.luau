-- Stabilité après le marché des transferts (#47) et les matchs amicaux (#48) :
-- annonce dont la création a peut-être abouti (jamais de footballeur en
-- double), achat en cours remboursé de façon sûre (une réservation en retard
-- est refusée), vitrine triée des plus récentes aux plus anciennes, code
-- admin sans défi avec mise, amicaux qui ne comptent pas comme défis gagnés,
-- blocages gardés après un départ, carte du marché en mode illimité.
local S = H.boot(MODULES)
local TM = mock.run(MODULES.TransferMarket)
local MarketService = mock.run(MODULES.MarketService)
local Friends = mock.run(MODULES.Friends)
local records = H.getStore(TM.RECORD_STORE)
local C = S.Config.Challenge
local Challenge = S.ChallengeService

local function footballer(data, rating)
	local f = {
		id = data.nextPlayerId, name = "Joueur" .. data.nextPlayerId, age = 24, position = "MID",
		rating = rating, potential = rating + 4, energy = 100, value = rating * 30, salary = rating * 2,
		xp = 0, trainedAt = 0, injuredUntil = 0, suspended = 0, yellows = 0,
	}
	data.nextPlayerId += 1
	table.insert(data.squad, f)
	return f
end

local function setup(userId, name)
	local p = H.join(userId, name)
	H.advance(1)
	local data = S.PlayerDataService.GetData(p)
	data.club.division = "D5"
	data.missions.list = {}
	data.coins = 100000
	return p, data
end

local alice, da = setup(1, "Alice")
local bruno, db = setup(2, "Bruno")
for _ = 1, 3 do
	footballer(da, 60)
end

local function countById(squad, name)
	local n = 0
	for _, f in squad do
		if f.name == name then
			n += 1
		end
	end
	return n
end

-- Marché ----------------------------------------------------------------------

H.test("vitrine : les annonces les plus récentes passent en tête", function()
	local early = TM.IndexKey("9-1", 1000)
	local late = TM.IndexKey("1-1", 5000)
	H.ok(late < early, "fin plus lointaine = clé plus petite (lue en premier)")
	H.eq(#TM.IndexKey("1-1", 5000), 10 + 1 + 3, "longueur fixe")
end)

H.test("annonce « en route » sans clé : fermée pour de bon avant de rendre le joueur", function()
	local f = footballer(da, 62)
	local id = alice.UserId .. "-" .. da.market.nextId
	da.market.nextId += 1
	-- Serveur arrêté juste après la sauvegarde du profil : le joueur est en
	-- vitrine dans le profil, l'annonce n'est pas (encore) dans le DataStore.
	table.remove(da.squad, table.find(da.squad, f))
	table.insert(da.market.listings, {
		id = id, f = f, price = 2000, createdAt = os.time(), expiresAt = os.time() + 3600, state = "new",
	})
	MarketService.Check(alice)
	H.eq(#da.market.listings, 0, "annonce réglée")
	H.eq(countById(da.squad, f.name), 1, "joueur rendu une fois")
	H.eq(records.data[id] and records.data[id].status, "cancelled", "clé fermée (« cancelled »)")
	-- La création en retard arrive enfin : elle ne peut plus rien publier.
	local store = game:GetService("DataStoreService"):GetDataStore(TM.RECORD_STORE)
	local created = false
	store:UpdateAsync(id, function(current)
		if current ~= nil then
			return nil
		end
		created = true
		return { id = id, status = "open" }
	end)
	H.eq(created, false, "création refusée")
	local coins = db.coins
	H.fire(bruno, "RequestMarket", "buy", id)
	H.eq(db.coins, coins, "rien à acheter")
	H.eq(countById(db.squad, f.name), 0, "pas de copie chez Bruno")
end)

H.test("réponse perdue à la mise en vente : jamais de joueur en double", function()
	local f = da.squad[#da.squad]
	local before = #da.squad
	records.failNext = 2 -- création et fermeture sans réponse
	H.fire(alice, "RequestMarket", "list", f.id, TM.SuggestedPrice(f.rating, f.potential))
	H.ok(H.lastNotify(alice):find("ne répond pas", 1, true), "message : " .. H.lastNotify(alice))
	H.eq(#da.market.listings, 1, "en attente de la vérification")
	H.eq(#da.squad, before - 1, "pas encore rendu")
	H.advance(TM.CHECK_SECONDS + 1)
	H.eq(#da.market.listings, 0, "réglé")
	H.eq(#da.squad, before, "joueur rendu")
	H.eq(countById(da.squad, f.name), 1, "une seule fois")
end)

H.test("achat en cours remboursé : la réservation en retard est refusée", function()
	local f = da.squad[#da.squad]
	local p = TM.SuggestedPrice(f.rating, f.potential)
	H.fire(alice, "RequestMarket", "list", f.id, p)
	local id = da.market.listings[1].id
	H.eq(records.data[id].status, "open", "en vente")
	-- Le serveur de Bruno a payé et sauvegardé, la réservation est encore en route.
	local at = os.time()
	local coins = db.coins
	db.coins -= p
	table.insert(db.market.buying, { id = id, price = p, at = at })
	MarketService.Check(bruno)
	H.eq(db.coins, coins, "remboursé")
	H.eq(#db.market.buying, 0, "plus d'achat en cours")
	H.eq(records.data[id].voided[bruno.UserId .. ":" .. tostring(at)], true, "jeton annulé dans l'annonce")
	H.eq(records.data[id].status, "open", "toujours en vente pour les autres")
	-- Chloé peut l'acheter normalement.
	local chloe, dc = setup(3, "Chloé")
	local squad = #dc.squad
	H.fire(chloe, "RequestMarket", "buy", id)
	H.eq(#dc.squad, squad + 1, "Chloé l'a acheté")
	H.eq(records.data[id].buyer, 3, "vendu à Chloé")
	H.leave(chloe)
end)

H.test("code admin : carte du marché fermée côté téléphone", function()
	da.admin.unlimited = true
	local gui = H.startClient(MODULES, alice)
	local UI = mock.run(MODULES.Client_UIController)
	S.PlayerDataService.MarkChanged(alice)
	H.flush()
	UI.SetMenuOpen(true)
	UI.OpenTab("Squad")
	H.flush()
	H.ok(H.findText(gui, "Le marché est fermé"), "explication affichée")
	H.ok(not H.findText(gui, "Vendre ("), "pas de bouton Vendre")
	da.admin.unlimited = false
end)

-- Défis et amicaux ------------------------------------------------------------

local function settle()
	H.advance(
		math.max(C.SEND_COOLDOWN_SECONDS, C.PAIR_COOLDOWN_SECONDS, C.EXPIRE_SECONDS, Friends.FRIENDLY_PAIR_COOLDOWN_SECONDS)
			+ 1
	)
end

local function incomingId(p)
	local list = H.received(p, "ChallengeUpdated")
	local state = list[#list] and list[#list][1]
	return state and state.incoming[1] and state.incoming[1].id
end

H.test("code admin : pas de défi avec mise (argent créé), amical toujours possible", function()
	settle()
	local stake = C.STAKES[#C.STAKES]
	da.admin.unlimited = true
	H.fire(alice, "RequestChallenge", "player:2", stake)
	H.eq(Challenge.PendingCount(), 0, "défi de l'admin refusé")
	H.ok(H.lastNotify(alice):find("code admin", 1, true), "message : " .. H.lastNotify(alice))
	H.fire(bruno, "RequestChallenge", "player:1", stake)
	H.eq(Challenge.PendingCount(), 0, "défi contre l'admin refusé")
	H.fire(bruno, "RequestChallenge", "player:1", 0)
	H.eq(Challenge.PendingCount(), 1, "amical accepté")
	H.fire(alice, "RequestChallengeResponse", incomingId(alice), true)
	H.eq(Challenge.PendingCount(), 0, "amical joué")
	-- Code admin activé après l'envoi d'un défi avec mise.
	da.admin.unlimited = false
	settle()
	db.coins = 100000
	H.fire(bruno, "RequestChallenge", "player:1", stake)
	local id = incomingId(alice)
	H.ok(id ~= nil, "défi reçu")
	da.admin.unlimited = true
	H.fire(alice, "RequestChallengeResponse", id, true)
	H.eq(db.coins, 100000, "rien gagné ni perdu par Bruno")
	H.eq(Challenge.PendingCount(), 0, "défi annulé")
	da.admin.unlimited = false
end)

H.test("amicaux : jamais comptés comme défis gagnés", function()
	local before = da.club.stats.challengesWon + db.club.stats.challengesWon
	for _ = 1, 8 do
		settle()
		H.fire(alice, "RequestChallenge", "player:2", 0)
		H.fire(bruno, "RequestChallengeResponse", incomingId(bruno), true)
	end
	H.eq(da.club.stats.challengesWon + db.club.stats.challengesWon, before, "défis gagnés inchangés")
end)

H.test("refus récent et attente entre amicaux gardés après un départ", function()
	settle()
	H.fire(alice, "RequestChallenge", "player:2", 0)
	H.fire(bruno, "RequestChallengeResponse", incomingId(bruno), true)
	H.leave(bruno)
	local again = H.join(2, "Bruno")
	H.advance(2)
	H.fire(again, "RequestChallenge", "player:1", 0)
	H.eq(Challenge.PendingCount(), 0, "même paire toujours en attente")
	H.ok(H.lastNotify(again):find("min", 1, true), "message : " .. H.lastNotify(again))
	settle()
	H.fire(again, "RequestChallenge", "player:1", 0)
	H.eq(Challenge.PendingCount(), 1, "possible une fois l'attente passée")
end)

H.finish()
