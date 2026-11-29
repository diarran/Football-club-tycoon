-- Marché des transferts entre joueurs : mise en vente, achat, paiement du
-- vendeur, retrait, expiration, ventes faites sur un autre serveur, panne
-- réseau, code admin, écran du téléphone.
local S = H.boot(MODULES)
local TM = mock.run(MODULES.TransferMarket)
local MarketService = mock.run(MODULES.MarketService)
local records = H.getStore(TM.RECORD_STORE)
local index = H.getMemoryStore(TM.INDEX_MAP)
local MAX = S.Config.MAX_SQUAD_SIZE

local function footballer(data, rating, extra)
	local f = {
		id = data.nextPlayerId, name = "Joueur" .. data.nextPlayerId, age = 24, position = "MID",
		rating = rating, potential = rating + 4, energy = 100, value = rating * 30, salary = rating * 2,
		xp = 0, trainedAt = 0, injuredUntil = 0, suspended = 0, yellows = 0,
	}
	data.nextPlayerId += 1
	for k, v in extra or {} do
		f[k] = v
	end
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
for _ = 1, 2 do
	footballer(da, 60)
end
local star = footballer(da, 70)

local function count(t)
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- Dernier message du marché (d'autres annonces, trophées… peuvent suivre).
local function said(p, text)
	local list = H.received(p, "Notify")
	for i = #list, math.max(1, #list - 4), -1 do
		if tostring(list[i][1]):find(text, 1, true) then
			return list[i][1]
		end
	end
	return nil
end

local function lastOffers(p)
	local list = H.received(p, "MarketUpdated")
	return list[#list] and list[#list][1].offers
end

H.test("prix : conseillé d'après la note, bornes et taxe", function()
	H.eq(TM.SuggestedPrice(56, 56), 6000, "note 56 = 6 000 FC")
	H.ok(TM.SuggestedPrice(76, 76) > 40000, "note 76 au-dessus de 40 000 FC")
	H.ok(TM.MinPrice(45) >= TM.MIN_PRICE, "prix minimum")
	H.ok(not TM.ValidPrice(TM.MaxPrice(60) + 50, 60), "au-dessus du maximum refusé")
	H.ok(not TM.ValidPrice(0 / 0, 60), "NaN refusé")
	H.ok(not TM.ValidPrice("1000", 60), "texte refusé")
	H.eq(TM.SellerShare(1000), 900, "le marché garde 10 %")
	for _, price in TM.Presets(70, 74) do
		H.ok(TM.ValidPrice(price, 70, 74), "bouton de prix valide : " .. price)
	end
end)

H.test("marché fermé avant la Division 5 et pendant le code admin", function()
	da.club.division = "D6"
	H.fire(alice, "RequestMarket", "list", star.id, TM.SuggestedPrice(70, 74))
	H.ok(said(alice, "Division 5"), "fermé en D6 : " .. H.lastNotify(alice))
	H.studio = true
	H.eq(S.PlayerDataService.BuildSnapshot(alice).market.open, true, "Studio : ouvert tout de suite pour tester")
	H.studio = false
	da.club.division = "D5"
	da.admin.unlimited = true
	H.fire(alice, "RequestMarket", "list", star.id, TM.SuggestedPrice(70, 74))
	H.ok(said(alice, "code admin"), "fermé en mode illimité")
	da.admin.unlimited = false
	H.ok(table.find(da.squad, star) ~= nil, "le joueur n'a pas bougé")
	H.eq(count(records.data), 0, "aucune annonce créée")
end)

local price = TM.Presets(70, 74)[2]
local listingId

H.test("mise en vente : le joueur passe en vitrine, profil sauvegardé, annonce publiée", function()
	local squadBefore = #da.squad
	local writesBefore = H.getStore(S.Config.DATASTORE_NAME).writes
	H.fire(alice, "RequestMarket", "list", star.id, price)
	H.ok(said(alice, "en vente"), "message : " .. H.lastNotify(alice))
	H.eq(#da.squad, squadBefore - 1, "sorti de l'effectif")
	H.eq(#da.market.listings, 1, "une annonce")
	local entry = da.market.listings[1]
	listingId = entry.id
	H.eq(entry.state, "open", "annonce ouverte")
	H.ok(H.getStore(S.Config.DATASTORE_NAME).writes > writesBefore, "profil sauvegardé avant l'annonce")
	H.eq(records.data[listingId].status, "open", "annonce dans le DataStore")
	H.eq(records.data[listingId].f.rating, 70, "fiche publiée")
	H.ok(index.data[TM.IndexKey(listingId, entry.expiresAt)] ~= nil, "vitrine MemoryStore")
	for _, id in da.lineup do
		H.ok(id ~= star.id, "plus dans la composition")
	end
	local snap = S.PlayerDataService.BuildSnapshot(alice).market
	H.eq(#snap.listings, 1, "annonce dans l'instantané")
	H.eq(snap.listings[1].share, TM.SellerShare(price), "somme reçue affichée")
end)

H.test("refus : mauvais prix, joueur inconnu, blessé, effectif minimum, admin", function()
	local f = da.squad[#da.squad]
	H.fire(alice, "RequestMarket", "list", f.id, 1)
	H.ok(said(alice, "Prix refusé"), "prix trop bas")
	H.fire(alice, "RequestMarket", "list", 9999, 1000)
	H.ok(said(alice, "introuvable") or said(alice, "inconnu"), "inconnu : " .. H.lastNotify(alice))
	f.injuredUntil = os.time() + 3600
	H.fire(alice, "RequestMarket", "list", f.id, TM.SuggestedPrice(f.rating, f.potential))
	H.ok(said(alice, "blessé"), "blessé")
	f.injuredUntil = 0
	f.adminMade = true
	H.fire(alice, "RequestMarket", "list", f.id, TM.SuggestedPrice(f.rating, f.potential))
	H.ok(said(alice, "code admin"), "joueur obtenu avec le code admin")
	f.adminMade = nil
	H.eq(#da.market.listings, 1, "toujours une seule annonce")
end)

H.test("code admin : recrue et joueur entraîné marqués non vendables", function()
	db.admin.unlimited = true
	local before = #db.squad
	H.fire(bruno, "RequestRecruit")
	H.eq(#db.squad, before + 1, "recrue")
	H.eq(db.squad[#db.squad].adminMade, true, "recrue marquée")
	H.fire(bruno, "RequestRelease", db.squad[#db.squad].id)
	db.admin.unlimited = false
	db.coins = 100000
end)

H.test("vitrine : Bruno voit l'offre d'Alice, Alice la voit comme la sienne", function()
	H.advance(TM.BROWSE_CACHE_SECONDS + 1)
	H.fire(bruno, "RequestMarket", "browse")
	local offers = lastOffers(bruno)
	H.eq(#offers, 1, "une offre")
	H.eq(offers[1].id, listingId, "la bonne")
	H.eq(offers[1].price, price, "prix")
	H.eq(offers[1].mine, false, "pas à Bruno")
	H.fire(alice, "RequestMarket", "browse")
	H.eq(lastOffers(alice)[1].mine, true, "à Alice")
	H.fire(alice, "RequestMarket", "buy", listingId)
	H.ok(said(alice, "propre joueur"), "on n'achète pas son propre joueur")
end)

H.test("achat : Bruno paie, reçoit le joueur ; Alice est payée moins la taxe", function()
	local coinsA, coinsB = da.coins, db.coins
	local squadB = #db.squad
	H.fire(bruno, "RequestMarket", "buy", listingId)
	H.flush()
	H.ok(said(bruno, "rejoint ton club"), "Bruno : " .. H.lastNotify(bruno))
	H.eq(db.coins, coinsB - price, "Bruno a payé le prix")
	H.eq(#db.squad, squadB + 1, "joueur reçu")
	local got = db.squad[#db.squad]
	H.eq(got.rating, 70, "note conservée")
	H.ok(got.id ~= star.id or got.id < db.nextPlayerId, "nouvel identifiant chez Bruno")
	H.eq(#db.market.buying, 0, "plus d'achat en cours")
	H.eq(records.data[listingId].status, "sold", "annonce vendue")
	H.eq(records.data[listingId].buyer, 2, "à Bruno")
	H.eq(da.coins, coinsA + TM.SellerShare(price), "Alice payée (90 %)")
	H.eq(#da.market.listings, 0, "annonce d'Alice réglée")
	H.ok(index.data[TM.IndexKey(listingId, records.data[listingId].expiresAt)] == nil, "retirée de la vitrine")
	H.eq(db.coins + da.coins, coinsA + coinsB - (price - TM.SellerShare(price)), "aucun argent créé : seule la taxe disparaît")
	-- Deuxième achat de la même annonce : refusé, rien débité.
	local again = db.coins
	H.fire(bruno, "RequestMarket", "buy", listingId)
	H.ok(said(bruno, "plus en vente"), "déjà vendu")
	H.eq(db.coins, again, "rien débité")
	-- La vérification régulière ne paie pas deux fois.
	local paid = da.coins
	MarketService.Check(alice)
	H.eq(da.coins, paid, "pas de double paiement")
end)

H.test("retrait : le joueur revient, l'annonce ne peut plus être achetée", function()
	local f = da.squad[#da.squad]
	H.fire(alice, "RequestMarket", "list", f.id, TM.SuggestedPrice(f.rating, f.potential))
	local id = da.market.listings[1].id
	H.fire(alice, "RequestMarket", "cancel", id)
	H.ok(said(alice, "retiré"), "message : " .. H.lastNotify(alice))
	H.eq(#da.market.listings, 0, "plus d'annonce")
	H.ok(table.find(da.squad, f) ~= nil, "joueur revenu tel quel")
	H.eq(records.data[id].status, "cancelled", "annonce fermée")
	local coins = db.coins
	H.fire(bruno, "RequestMarket", "buy", id)
	H.eq(db.coins, coins, "achat refusé sans débit")
end)

H.test("vente faite sur un autre serveur : payée à la vérification suivante", function()
	local f = da.squad[#da.squad]
	local p = TM.SuggestedPrice(f.rating, f.potential)
	H.fire(alice, "RequestMarket", "list", f.id, p)
	local id = da.market.listings[1].id
	-- Un acheteur d'un autre serveur réserve l'annonce.
	records.data[id].status = "sold"
	records.data[id].buyer = 777
	local coins = da.coins
	H.advance(TM.CHECK_SECONDS + 1)
	H.eq(da.coins, coins + TM.SellerShare(p), "Alice payée")
	H.eq(#da.market.listings, 0, "annonce réglée")
	H.ok(said(alice, "Vendu"), "Alice prévenue")
end)

H.test("expiration : le joueur revient après 48 h sans acheteur", function()
	local f = da.squad[#da.squad]
	H.fire(alice, "RequestMarket", "list", f.id, TM.SuggestedPrice(f.rating, f.potential))
	local id = da.market.listings[1].id
	H.advance(TM.DURATION_SECONDS + TM.CHECK_SECONDS + 1)
	H.eq(#da.market.listings, 0, "annonce terminée")
	H.ok(table.find(da.squad, f) ~= nil, "joueur revenu")
	H.eq(records.data[id].status, "cancelled", "annonce fermée")
end)

H.test("achat d'une annonce d'un autre serveur ; vendeur absent payé à son retour", function()
	-- Annonce publiée par Chloé (autre serveur), absente d'ici.
	local id = "3-1"
	local now = os.time()
	records.data[id] = {
		id = id, seller = 3, club = "FC Chloé", price = 2000, createdAt = now, expiresAt = now + 3600, status = "open",
		f = { name = "Zed", age = 22, position = "ATT", rating = 58, potential = 70, energy = 0, adminMade = true },
	}
	local coins, squad = db.coins, #db.squad
	H.fire(bruno, "RequestMarket", "buy", id)
	H.eq(db.coins, coins - 2000, "payé")
	H.eq(#db.squad, squad + 1, "reçu")
	local got = db.squad[#db.squad]
	H.eq(got.name, "Zed", "nom")
	H.eq(got.energy, S.PlayerConfig.MAX_ENERGY, "en forme")
	H.eq(got.adminMade, nil, "champs inconnus ignorés")
	-- Chloé arrive avec son annonce dans son profil (sauvegardé sur l'autre serveur).
	local profileStore = H.getStore(S.Config.DATASTORE_NAME)
	local chloe = H.join(3, "Chloé")
	H.advance(1)
	local dc = S.PlayerDataService.GetData(chloe)
	dc.coins = 500
	table.insert(dc.market.listings, {
		id = id, f = { id = 99, name = "Zed", age = 22, position = "ATT", rating = 58, potential = 70, energy = 100 },
		price = 2000, createdAt = now, expiresAt = now + 3600, state = "open",
	})
	MarketService.Check(chloe)
	H.eq(dc.coins, 500 + TM.SellerShare(2000), "Chloé payée")
	H.eq(#dc.market.listings, 0, "réglé")
	H.ok(profileStore ~= nil, "store")
	H.leave(chloe)
end)

H.test("panne réseau pendant la vente : rien ne disparaît ni ne se duplique", function()
	local f = da.squad[#da.squad]
	local before = #da.squad
	records.failNext = 10
	H.fire(alice, "RequestMarket", "list", f.id, TM.SuggestedPrice(f.rating, f.potential))
	H.ok(said(alice, "ne répond pas"), "message : " .. tostring(H.lastNotify(alice)))
	H.advance(120)
	records.failNext = 0
	-- Le DataStore répond de nouveau : la vérification régulière ferme
	-- l'annonce pour de bon, puis rend le joueur.
	H.advance(TM.CHECK_SECONDS + 1)
	H.eq(#da.squad, before, "joueur rendu")
	H.eq(#da.market.listings, 0, "pas d'annonce")
end)

H.test("panne pendant l'achat : remboursé, jamais payé deux fois", function()
	local f = da.squad[#da.squad]
	local p = TM.SuggestedPrice(f.rating, f.potential)
	H.fire(alice, "RequestMarket", "list", f.id, p)
	local id = da.market.listings[1].id
	-- Le serveur de Bruno s'arrête après avoir payé et sauvegardé, avant de réserver.
	local coins = db.coins
	db.coins -= p
	table.insert(db.market.buying, { id = id, price = p, at = os.time() })
	MarketService.Check(bruno)
	H.eq(db.coins, coins, "remboursé (annonce encore en vente)")
	H.eq(#db.market.buying, 0, "plus d'achat en cours")
	MarketService.Check(bruno)
	H.eq(db.coins, coins, "pas remboursé deux fois")
	-- Même cas, mais la réservation avait réussi : le joueur est livré.
	records.data[id].status = "sold"
	records.data[id].buyer = 2
	db.coins -= p
	table.insert(db.market.buying, { id = id, price = p, at = os.time() })
	local squad = #db.squad
	MarketService.Check(bruno)
	H.eq(#db.squad, squad + 1, "livré")
	H.eq(db.coins, coins - p, "payé une seule fois")
	MarketService.Check(alice)
	H.eq(#da.market.listings, 0, "Alice payée")
end)

H.test("pas assez d'argent ou effectif plein : refus sans débit", function()
	while #da.squad < 5 do
		footballer(da, 62)
	end
	local f = da.squad[#da.squad]
	local p = TM.SuggestedPrice(f.rating, f.potential)
	H.fire(alice, "RequestMarket", "list", f.id, p)
	local id = da.market.listings[1].id
	db.coins = p - 1
	H.fire(bruno, "RequestMarket", "buy", id)
	H.ok(said(bruno, "manque"), "pas assez")
	H.eq(db.coins, p - 1, "rien débité")
	H.eq(records.data[id].status, "open", "toujours en vente")
	db.coins = 100000
	while #db.squad < MAX do
		footballer(db, 50)
	end
	H.fire(bruno, "RequestMarket", "buy", id)
	H.ok(said(bruno, "complet"), "effectif plein : " .. H.lastNotify(bruno))
	-- Les joueurs en vente gardent leur place : Alice ne peut pas dépasser l'effectif.
	H.eq(S.SquadService.SlotsUsed(da), #da.squad + 1, "place réservée")
	H.fire(alice, "RequestMarket", "cancel", id)
end)

H.test("écran du téléphone : acheter et vendre depuis l'onglet Effectif", function()
	while #da.squad < 5 do
		footballer(da, 62)
	end
	local p = da.squad[#da.squad]
	local gui = H.startClient(MODULES, bruno)
	local UI = mock.run(MODULES.Client_UIController)
	-- Place libre pour acheter.
	while #db.squad > MAX - 1 do
		table.remove(db.squad)
	end
	H.fire(alice, "RequestMarket", "list", p.id, TM.SuggestedPrice(p.rating, p.potential))
	H.advance(TM.BROWSE_CACHE_SECONDS + 1)
	S.PlayerDataService.MarkChanged(bruno)
	H.flush()
	UI.SetMenuOpen(true)
	UI.OpenTab("Squad")
	H.flush()
	H.ok(H.findText(gui, "Marché des transferts entre joueurs"), "carte du marché")
	H.click(gui, "Acheter")
	H.ok(H.findText(gui, p.name), "offre d'Alice affichée")
	local squad = #db.squad
	H.click(gui, "Acheter ·")
	H.eq(#db.squad, squad + 1, "achat depuis l'écran")
	H.click(gui, "Vendre")
	H.ok(H.findText(gui, "Tes joueurs en vente"), "écran de vente")
	H.click(gui, "Retour à l'effectif")
	H.ok(H.findText(gui, "Marché des transferts entre joueurs"), "retour à l'effectif")
end)

H.finish()
