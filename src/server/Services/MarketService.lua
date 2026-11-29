--[[
	MarketService
	Marché des transferts entre vrais joueurs, sur tous les serveurs du jeu
	(règles et montants : shared/TransferMarket.lua).

	Source de vérité : un DataStore, une clé par annonce (« <UserId>-<n> ») :
	  { id, seller, club, f = fiche du footballeur, price, createdAt, expiresAt,
	    status = "open" | "sold" | "cancelled", buyer, soldAt }
	Le passage « open » -> « sold » (achat) ou « open » -> « cancelled »
	(retrait, expiration) se fait dans un seul UpdateAsync : une annonce ne
	peut être vendue qu'une fois, et jamais après avoir été retirée.

	Vitrine : une SortedMap MemoryStore (copie de lecture, peut être en retard :
	l'achat relit toujours l'annonce). Un serveur la lit au plus toutes les
	15 s, pour tous ses joueurs.

	Profil (data.market) :
	  listings = { { id, f = footballeur complet, price, createdAt, expiresAt,
	                 state = "new" | "open" } } -- joueurs en vitrine
	  buying   = { { id, price, at } } -- achats payés, en cours de validation
	  nextId, sold, bought

	Pas de duplication ni d'argent créé, même si un serveur s'arrête en plein
	échange :
	- Vente : le footballeur sort de l'effectif et le profil est sauvegardé
	  AVANT la création de l'annonce. Une annonce « new » sans clé dans le
	  DataStore est rendue au vendeur.
	- Achat : le prix est débité et le profil sauvegardé (achat « en cours »)
	  AVANT de réserver l'annonce. Un achat en cours est ensuite livré si
	  l'annonce est notée vendue à ce joueur, sinon remboursé.
	- Le vendeur est payé quand son serveur voit l'annonce vendue : l'entrée
	  de son profil disparaît dans la même opération que le versement (le
	  profil n'est ouvert que sur un serveur à la fois : verrou de session).
	- Code admin (mode illimité) : ni achat ni vente ; un footballeur recruté
	  ou entraîné avec l'argent illimité (adminMade) n'est jamais vendable.
	  Un paiement reçu pendant ce mode est ajouté au vrai solde mis de côté.

	Profils temporaires (Studio sans accès aux API) : marché en mémoire, limité
	au serveur.
]]

local DataStoreService = game:GetService("DataStoreService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Divisions = require(Shared.Divisions)
local Injuries = require(Shared.Injuries)
local Locale = require(Shared.Locale)
local Net = require(Shared.Net)
local PlayerConfig = require(Shared.PlayerConfig)
local Training = require(Shared.Training)
local TransferMarket = require(Shared.TransferMarket)

local PlayerDataService = require(script.Parent.PlayerDataService)
local EconomyService = require(script.Parent.EconomyService)
local ClubService = require(script.Parent.ClubService)
local DailyService = require(script.Parent.DailyService)
local SquadService = require(script.Parent.SquadService)

local MarketService = {}

local busy = {} -- [Player] = true pendant une opération qui attend le réseau
local localIndex = {} -- [id] = offre publiée depuis ce serveur (secours sans MemoryStore)
local cache = { at = -math.huge, offers = {}, loading = false }

-- Stockage ------------------------------------------------------------------

-- Annonces des profils temporaires : en mémoire, comme un DataStore.
local memoryRecords = {}
local memoryStore = {
	GetAsync = function(_, key)
		local v = memoryRecords[key]
		return if v then table.clone(v) else nil
	end,
	UpdateAsync = function(_, key, transform)
		local cur = memoryRecords[key]
		local result = transform(if cur then table.clone(cur) else nil)
		if result ~= nil then
			memoryRecords[key] = table.clone(result)
		end
		return result
	end,
}

local dataStore = nil
local function recordsFor(player: Player)
	local profile = PlayerDataService.Get(player)
	if not profile or profile.temporary then
		return memoryStore
	end
	if dataStore == nil then
		local ok, store = pcall(function()
			return DataStoreService:GetDataStore(TransferMarket.RECORD_STORE)
		end)
		dataStore = if ok then store else false
	end
	return dataStore or memoryStore
end

local function indexMap()
	return MemoryStoreService:GetSortedMap(TransferMarket.INDEX_MAP)
end

local function isTemporary(player: Player): boolean
	local profile = PlayerDataService.Get(player)
	return profile == nil or profile.temporary == true
end

-- Assez de requêtes DataStore pour la vérification régulière ?
local function hasBudget(): boolean
	local ok, budget = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.GetAsync)
	end)
	return not ok or budget >= 10
end

local function readRecord(player: Player, id: string)
	local store = recordsFor(player)
	return pcall(function()
		return store:GetAsync(id)
	end)
end

local function publish(player: Player, offer)
	localIndex[offer.id] = offer
	if isTemporary(player) then
		return
	end
	local ttl = math.max(1, offer.expiresAt - os.time())
	pcall(function()
		indexMap():SetAsync(TransferMarket.IndexKey(offer.id, offer.expiresAt), offer, ttl)
	end)
end

-- expiresAt sert à retrouver la clé de la vitrine ; inconnu, on la cherche
-- dans les offres déjà lues (sinon la ligne disparaît seule à l'expiration,
-- et l'achat relit toujours l'annonce).
local function unpublish(id: string, expiresAt: number?)
	local known = localIndex[id]
	localIndex[id] = nil
	for i, offer in cache.offers do
		if offer.id == id then
			expiresAt = expiresAt or offer.expiresAt
			table.remove(cache.offers, i)
			break
		end
	end
	expiresAt = expiresAt or (known and known.expiresAt)
	if not expiresAt then
		return
	end
	local key = TransferMarket.IndexKey(id, expiresAt)
	task.spawn(pcall, function()
		indexMap():RemoveAsync(key)
	end)
end

-- Profil ----------------------------------------------------------------------

local function T(player: Player, key: string, params)
	return Locale.TP(player, key, params)
end

local function notify(player: Player, message: string, kind: string)
	if player.Parent then
		Net.FireClient("Notify", player, message, kind)
	end
end

local function marketOf(data)
	local m = data.market
	if type(m) ~= "table" then
		m = {}
		data.market = m
	end
	m.listings = if type(m.listings) == "table" then m.listings else {}
	m.buying = if type(m.buying) == "table" then m.buying else {}
	m.nextId = math.max(1, math.floor(tonumber(m.nextId) or 1))
	m.sold = math.max(0, math.floor(tonumber(m.sold) or 0))
	m.bought = math.max(0, math.floor(tonumber(m.bought) or 0))
	return m
end

local function isOpenFor(data): boolean
	if RunService:IsStudio() then
		return true -- test dans Studio : ouvert tout de suite, sans jouer jusqu'en D5
	end
	local division = Divisions.Get(data.club.division)
	return division ~= nil and division.transfer ~= nil
end

local function findIndex(list, id)
	for i, entry in list do
		if entry.id == id then
			return i
		end
	end
	return nil
end

local function positionText(player: Player, position: string): string
	return if PlayerConfig.Positions[position] then T(player, "position." .. position) else position
end

-- Ajoute des FC Coins au vrai solde (mis de côté si le code admin est actif).
local function creditReal(player: Player, data, amount: number, reason: string)
	if amount <= 0 then
		return
	end
	if data.admin and data.admin.unlimited then
		data.admin.savedCoins = math.min(Config.MAX_COINS, math.floor((data.admin.savedCoins or 0) + amount))
		PlayerDataService.MarkChanged(player)
		print(("[Market] +%d %s mis de côté pour %s (%s, code admin actif)"):format(amount, Config.CURRENCY_NAME, player.Name, reason))
		return
	end
	EconomyService.Add(player, amount, reason)
end

-- Le footballeur en vitrine revient dans l'effectif (annonce retirée, expirée
-- ou jamais publiée).
local function returnFootballer(player: Player, data, id: string): boolean
	local m = marketOf(data)
	local index = findIndex(m.listings, id)
	if not index then
		return false
	end
	local entry = table.remove(m.listings, index)
	if type(entry.f) == "table" then
		table.insert(data.squad, entry.f)
		data.lineup = Training.Normalize(data.squad, data.lineup)
	end
	PlayerDataService.MarkChanged(player)
	return true
end

-- Vente conclue : l'entrée disparaît et le vendeur est payé, en une fois.
local function payOut(player: Player, data, id: string, price: number): boolean
	local m = marketOf(data)
	local index = findIndex(m.listings, id)
	if not index then
		return false
	end
	local entry = table.remove(m.listings, index)
	local share = TransferMarket.SellerShare(price)
	m.sold += 1
	creditReal(player, data, share, "market:sale")
	PlayerDataService.MarkChanged(player)
	local name = if type(entry.f) == "table" then entry.f.name else "?"
	notify(player, T(player, "market.soldNotify", { name = name, coins = share }), "success")
	return true
end

-- Achat livré : le footballeur rejoint le club (nouvel identifiant).
local function deliver(player: Player, data, id: string, fiche): boolean
	local m = marketOf(data)
	local index = findIndex(m.buying, id)
	if not index then
		return false
	end
	table.remove(m.buying, index)
	local f = TransferMarket.SanitizeFootballer(fiche)
	if not f then
		return false
	end
	table.insert(data.squad, {
		id = data.nextPlayerId,
		name = f.name,
		age = f.age,
		position = f.position,
		rating = f.rating,
		potential = f.potential,
		energy = PlayerConfig.MAX_ENERGY,
		value = f.rating * 30,
		salary = f.rating * 2,
		xp = 0,
		trainedAt = 0,
		injuredUntil = 0,
		suspended = 0,
		yellows = 0,
	})
	data.nextPlayerId += 1
	data.lineup = Training.Normalize(data.squad, data.lineup)
	m.bought += 1
	PlayerDataService.MarkChanged(player)
	DailyService.Track(player, "recruit") -- mission du jour
	return true
end

local function refund(player: Player, data, id: string): boolean
	local m = marketOf(data)
	local index = findIndex(m.buying, id)
	if not index then
		return false
	end
	local entry = table.remove(m.buying, index)
	creditReal(player, data, math.max(0, math.floor(tonumber(entry.price) or 0)), "market:refund")
	PlayerDataService.MarkChanged(player)
	return true
end

-- Règle une annonce du vendeur d'après l'état lu dans le DataStore.
local function settleListing(player: Player, data, entry, record): string
	if type(record) ~= "table" then
		returnFootballer(player, data, entry.id) -- jamais publiée
		return "returned"
	end
	if record.status == "sold" then
		payOut(player, data, entry.id, math.floor(tonumber(record.price) or entry.price))
		unpublish(entry.id, tonumber(record.expiresAt) or tonumber(entry.expiresAt))
		return "sold"
	end
	if record.status ~= "open" then
		returnFootballer(player, data, entry.id)
		unpublish(entry.id, tonumber(record.expiresAt) or tonumber(entry.expiresAt))
		return "returned"
	end
	if entry.state ~= "open" then
		-- Annonce créée juste avant un arrêt du serveur : on la remet en vitrine.
		entry.state = "open"
		PlayerDataService.MarkChanged(player)
		local offer = TransferMarket.SanitizeOffer(record)
		if offer then
			publish(player, offer)
		end
	end
	return "open"
end

-- Passe une annonce à « cancelled » si elle est encore en vente, puis la règle.
-- Annonce absente du DataStore : une annonce « cancelled » est écrite à sa
-- place, pour qu'une création restée en route (réponse perdue, serveur
-- arrêté) ne puisse plus jamais la mettre en vente une fois le footballeur
-- rendu (sinon : footballeur en double chez le vendeur et chez l'acheteur).
local function closeListing(player: Player, data, entry): string?
	local store = recordsFor(player)
	local seen = nil
	local ok = pcall(function()
		store:UpdateAsync(entry.id, function(current)
			seen = if type(current) == "table" then table.clone(current) else nil
			if type(current) ~= "table" then
				return { id = entry.id, seller = player.UserId, status = "cancelled", closedAt = os.time() }
			end
			if current.status ~= "open" then
				return nil
			end
			current.status = "cancelled"
			return current
		end)
	end)
	if not ok then
		return nil
	end
	if seen and seen.status == "open" then
		seen.status = "cancelled"
	end
	return settleListing(player, data, entry, seen)
end

-- Jeton d'un achat en cours : la réservation de l'annonce n'est acceptée
-- que si ce jeton n'a pas été annulé.
local function buyToken(player: Player, at): string
	return player.UserId .. ":" .. tostring(at)
end

-- Achat payé dont on ne sait pas s'il a abouti. Lecture sûre (UpdateAsync,
-- jamais la copie en cache de GetAsync) : vendu à ce joueur -> livré ;
-- encore en vente -> ce jeton est annulé dans l'annonce dans la même
-- opération (une réservation encore en route sera refusée), puis remboursé ;
-- vendu à un autre, retiré ou absent -> remboursé.
local function resolveBuying(player: Player, entry): (string?, any)
	local store = recordsFor(player)
	local token = buyToken(player, entry.at)
	local seen = nil
	local ok = pcall(function()
		store:UpdateAsync(entry.id, function(current)
			seen = if type(current) == "table" then table.clone(current) else nil
			if type(current) ~= "table" or current.status ~= "open" then
				return nil
			end
			local voided = if type(current.voided) == "table" then table.clone(current.voided) else {}
			voided[token] = true
			current.voided = voided
			return current
		end)
	end)
	if not ok then
		return nil, nil -- réseau : on réessaiera à la prochaine vérification
	end
	if type(seen) == "table" and seen.status == "sold" and seen.buyer == player.UserId then
		return "deliver", seen
	end
	return "refund", seen
end

-- Vérifie les annonces et les achats en cours d'un joueur présent.
function MarketService.Check(player: Player)
	local data = PlayerDataService.GetData(player)
	if not data or busy[player] then
		return
	end
	local m = marketOf(data)
	if #m.listings == 0 and #m.buying == 0 then
		return
	end
	busy[player] = true
	local ok, err = pcall(function()
		local now = os.time()
		for _, entry in table.clone(m.listings) do
			if not player.Parent then
				break
			end
			local readOk, record = readRecord(player, entry.id)
			if readOk and type(record) ~= "table" then
				-- Jamais publiée (ou lecture en retard) : fermée pour de bon, puis rendue.
				closeListing(player, data, entry)
			elseif readOk then
				local result = settleListing(player, data, entry, record)
				if result == "open" and now >= (tonumber(entry.expiresAt) or 0) then
					if closeListing(player, data, entry) == "returned" then
						notify(player, T(player, "market.expired", { name = entry.f and entry.f.name or "?" }), "info")
					end
				end
			end
		end
		for _, entry in table.clone(m.buying) do
			if not player.Parent then
				break
			end
			local status, record = resolveBuying(player, entry)
			if status == "deliver" then
				if deliver(player, data, entry.id, record.f) then
					notify(player, T(player, "market.bought", { name = record.f and record.f.name or "?" }), "success")
				end
			elseif status == "refund" then
				if refund(player, data, entry.id) then
					notify(player, T(player, "market.refunded", { coins = entry.price }), "info")
				end
			end
		end
	end)
	busy[player] = nil
	if not ok then
		warn("[Market] Vérification impossible : " .. tostring(err))
	end
end

-- Actions -----------------------------------------------------------------------

local function common(player: Player)
	local data = PlayerDataService.GetData(player)
	if not data then
		return nil, T(player, "error.profileNotLoaded")
	end
	if data.admin and data.admin.unlimited then
		return nil, T(player, "market.error.admin")
	end
	if not isOpenFor(data) then
		return nil, T(player, "market.error.locked")
	end
	if busy[player] then
		return nil, T(player, "market.error.busy")
	end
	return data, nil
end

function MarketService.TryList(player: Player, footballerId, price): (boolean, string)
	local data, why = common(player)
	if not data then
		return false, why :: string
	end
	local m = marketOf(data)
	if #m.listings >= TransferMarket.MAX_LISTINGS then
		return false, T(player, "market.error.maxListings", { max = TransferMarket.MAX_LISTINGS })
	end
	local index
	for i, footballer in data.squad do
		if type(footballerId) == "number" and footballer.id == footballerId then
			index = i
			break
		end
	end
	if not index then
		return false, T(player, "error.unknownFootballer")
	end
	local footballer = data.squad[index]
	if footballer.adminMade then
		return false, T(player, "market.error.adminMade", { name = footballer.name })
	end
	if not Injuries.IsAvailable(footballer, os.time()) then
		return false, T(player, "market.error.unavailable", { name = footballer.name })
	end
	if #data.squad <= Config.STARTING_PLAYERS then
		return false, T(player, "error.squadMinimum", { min = Config.STARTING_PLAYERS })
	end
	if not TransferMarket.ValidPrice(price, footballer.rating, footballer.potential) then
		return false,
			T(player, "market.error.price", {
				min = TransferMarket.MinPrice(footballer.rating, footballer.potential),
				max = TransferMarket.MaxPrice(footballer.rating, footballer.potential),
			})
	end
	local fiche = TransferMarket.SanitizeFootballer(footballer)
	if not fiche then
		return false, T(player, "error.unknownFootballer")
	end

	-- 1. Le footballeur passe en vitrine (aucune attente entre la vérification et le retrait).
	local now = os.time()
	local id = player.UserId .. "-" .. m.nextId
	m.nextId += 1
	table.remove(data.squad, index)
	data.lineup = Training.Normalize(data.squad, data.lineup)
	local entry = {
		id = id,
		f = footballer,
		price = price,
		createdAt = now,
		expiresAt = now + TransferMarket.DURATION_SECONDS,
		state = "new",
	}
	table.insert(m.listings, entry)
	PlayerDataService.MarkChanged(player)

	busy[player] = true
	local ok, success, message = pcall(function()
		-- 2. Profil sauvegardé avant que l'annonce existe ailleurs.
		if not isTemporary(player) and not PlayerDataService.Save(player) then
			returnFootballer(player, data, id)
			return false, T(player, "market.error.network")
		end
		-- 3. Création de l'annonce (une seule fois pour cet identifiant).
		local record = {
			id = id,
			seller = player.UserId,
			club = tostring(data.club.name or player.Name),
			f = fiche,
			price = price,
			createdAt = now,
			expiresAt = entry.expiresAt,
			status = "open",
		}
		local store = recordsFor(player)
		local created = false
		local writeOk = pcall(function()
			store:UpdateAsync(id, function(current)
				created = false
				if current ~= nil then
					return nil
				end
				created = true
				return record
			end)
		end)
		if writeOk and not created then
			-- Clé déjà prise par une autre annonce : celle-ci n'a jamais existé.
			returnFootballer(player, data, id)
			return false, T(player, "market.error.network")
		end
		if not writeOk then
			-- Réponse perdue : l'annonce a peut-être été créée. On la ferme
			-- (ou on écrit « cancelled » à sa place) avant de rendre le
			-- footballeur ; sinon la vérification régulière s'en charge.
			closeListing(player, data, entry)
			return false, T(player, "market.error.network")
		end
		entry.state = "open"
		PlayerDataService.MarkChanged(player)
		publish(player, TransferMarket.SanitizeOffer(record))
		return true,
			T(player, "market.listed", {
				name = fiche.name,
				price = price,
				share = TransferMarket.SellerShare(price),
			})
	end)
	busy[player] = nil
	if not ok then
		warn("[Market] Mise en vente : " .. tostring(success))
		-- Annonce restée « new » : la vérification régulière tranchera.
		return false, T(player, "market.error.network")
	end
	return success, message
end

function MarketService.TryCancel(player: Player, id): (boolean, string)
	local data = PlayerDataService.GetData(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	if busy[player] then
		return false, T(player, "market.error.busy")
	end
	local m = marketOf(data)
	local index = type(id) == "string" and findIndex(m.listings, id)
	if not index then
		return false, T(player, "market.error.unknown")
	end
	local entry = m.listings[index]
	busy[player] = true
	local ok, result = pcall(closeListing, player, data, entry)
	busy[player] = nil
	if not ok or result == nil then
		return false, T(player, "market.error.network")
	end
	if result == "sold" then
		return true, T(player, "market.alreadySold", { name = entry.f and entry.f.name or "?" })
	end
	if result == "open" then
		return false, T(player, "market.error.network")
	end
	return true, T(player, "market.cancelled", { name = entry.f and entry.f.name or "?" })
end

function MarketService.TryBuy(player: Player, id): (boolean, string)
	local data, why = common(player)
	if not data then
		return false, why :: string
	end
	if type(id) ~= "string" or #id > 40 then
		return false, T(player, "market.error.unknown")
	end
	local m = marketOf(data)
	if #m.buying > 0 then
		return false, T(player, "market.error.busy")
	end
	if SquadService.SlotsUsed(data) >= Config.MAX_SQUAD_SIZE then
		return false, T(player, "error.squadFull", { max = Config.MAX_SQUAD_SIZE })
	end
	busy[player] = true
	local ok, success, message = pcall(function()
		-- 1. Annonce relue (la vitrine peut être en retard).
		local readOk, record = readRecord(player, id)
		if not readOk then
			return false, T(player, "market.error.network")
		end
		local offer = TransferMarket.SanitizeOffer(record)
		local now = os.time()
		if not offer or record.status ~= "open" or now >= offer.expiresAt then
			unpublish(id, offer and offer.expiresAt)
			return false, T(player, "market.error.gone")
		end
		if offer.seller == player.UserId then
			return false, T(player, "market.error.own")
		end
		local price = offer.price
		if data.admin and data.admin.unlimited then
			return false, T(player, "market.error.admin") -- code admin activé pendant la lecture
		end
		if SquadService.SlotsUsed(data) >= Config.MAX_SQUAD_SIZE then
			return false, T(player, "error.squadFull", { max = Config.MAX_SQUAD_SIZE })
		end
		-- 2. Paiement mis de côté, profil sauvegardé avant de réserver l'annonce.
		if not EconomyService.TrySpend(player, price, "market:buy") then
			return false, T(player, "market.error.coins", { currency = Config.CURRENCY_NAME })
		end
		local token = buyToken(player, now)
		table.insert(m.buying, { id = id, price = price, at = now })
		PlayerDataService.MarkChanged(player)
		if not isTemporary(player) and not PlayerDataService.Save(player) then
			refund(player, data, id)
			return false, T(player, "market.error.network")
		end
		-- 3. Réservation : l'annonce n'est vendue qu'une fois.
		local store = recordsFor(player)
		local claimed = false
		local claimOk = pcall(function()
			store:UpdateAsync(id, function(current)
				claimed = false
				if
					type(current) ~= "table"
					or current.status ~= "open"
					or current.price ~= price
					or current.seller == player.UserId
					or os.time() >= (tonumber(current.expiresAt) or 0)
					or (type(current.voided) == "table" and current.voided[token])
				then
					return nil
				end
				current.status = "sold"
				current.buyer = player.UserId
				current.soldAt = os.time()
				claimed = true
				return current
			end)
		end)
		if not claimOk then
			-- Réponse inconnue : la vérification régulière livrera ou remboursera.
			return false, T(player, "market.pending")
		end
		unpublish(id, offer.expiresAt)
		if not claimed then
			refund(player, data, id)
			return false, T(player, "market.error.gone")
		end
		deliver(player, data, id, offer.f)
		task.spawn(PlayerDataService.Save, player)
		-- Vendeur sur ce serveur : payé tout de suite.
		local seller = Players:GetPlayerByUserId(offer.seller)
		if seller and seller ~= player then
			task.spawn(MarketService.Check, seller)
		end
		return true,
			T(player, "market.bought", {
				name = offer.f.name,
			})
	end)
	busy[player] = nil
	if not ok then
		warn("[Market] Achat : " .. tostring(success))
		return false, T(player, "market.error.network")
	end
	if success then
		ClubService.BroadcastClubs()
	end
	return success, message
end

-- Vitrine -------------------------------------------------------------------------

local function refreshCache()
	if cache.loading or os.clock() - cache.at < TransferMarket.BROWSE_CACHE_SECONDS then
		return
	end
	cache.loading = true
	local seen, offers = {}, {}
	local ok, items = pcall(function()
		return indexMap():GetRangeAsync(Enum.SortDirection.Ascending, 200)
	end)
	local now = os.time()
	if ok and type(items) == "table" then
		for _, item in items do
			local offer = TransferMarket.SanitizeOffer(item.value)
			if
				offer
				and item.key == TransferMarket.IndexKey(offer.id, offer.expiresAt)
				and offer.expiresAt > now
				and not seen[offer.id]
			then
				seen[offer.id] = true
				table.insert(offers, offer)
			end
		end
	end
	for id, offer in localIndex do
		if offer.expiresAt > now and not seen[id] then
			seen[id] = true
			table.insert(offers, offer)
		end
	end
	cache.offers = offers
	cache.at = os.clock()
	cache.loading = false
end

function MarketService.Browse(player: Player)
	refreshCache()
	if not player.Parent then
		return
	end
	local temporary = isTemporary(player)
	local now = os.time()
	local list = {}
	for _, offer in cache.offers do
		-- Profil temporaire : seulement les annonces de ce serveur.
		if offer.expiresAt > now and (not temporary or localIndex[offer.id]) then
			table.insert(list, offer)
		end
	end
	table.sort(list, function(a, b)
		if a.f.rating ~= b.f.rating then
			return a.f.rating > b.f.rating
		end
		return a.id < b.id
	end)
	local shown = {}
	for i = 1, math.min(#list, TransferMarket.MAX_SHOWN) do
		local o = list[i]
		table.insert(shown, {
			id = o.id,
			club = o.club,
			name = o.f.name,
			position = o.f.position,
			age = o.f.age,
			rating = o.f.rating,
			potential = o.f.potential,
			price = o.price,
			expiresIn = math.max(0, o.expiresAt - now),
			mine = o.seller == player.UserId,
		})
	end
	Net.FireClient("MarketUpdated", player, { offers = shown, at = now })
end

function MarketService.Snapshot(_player: Player, data)
	local m = marketOf(data)
	local now = os.time()
	local listings = {}
	for _, entry in m.listings do
		local f = entry.f or {}
		table.insert(listings, {
			id = entry.id,
			name = f.name,
			position = f.position,
			rating = f.rating,
			potential = f.potential,
			age = f.age,
			price = entry.price,
			share = TransferMarket.SellerShare(entry.price or 0),
			expiresIn = math.max(0, (tonumber(entry.expiresAt) or now) - now),
			state = entry.state,
		})
	end
	return {
		open = isOpenFor(data),
		listings = listings,
		buying = #m.buying,
		sold = m.sold,
		bought = m.bought,
	}
end

function MarketService.OnPlayerReady(player: Player)
	local data = PlayerDataService.GetData(player)
	if data then
		marketOf(data)
		task.spawn(MarketService.Check, player)
	end
end

function MarketService.OnPlayerLeaving(player: Player)
	busy[player] = nil
end

function MarketService.Init()
	PlayerDataService.AddSnapshotField("market", MarketService.Snapshot)
	Net.Handle("RequestMarket", function(player, action, a, b)
		if action == "browse" then
			MarketService.Browse(player)
			return
		end
		local ok, message
		if action == "list" then
			ok, message = MarketService.TryList(player, a, b)
		elseif action == "cancel" then
			ok, message = MarketService.TryCancel(player, a)
		elseif action == "buy" then
			ok, message = MarketService.TryBuy(player, a)
		else
			return
		end
		notify(player, message, if ok then "success" else "error")
		if ok then
			ClubService.BroadcastClubs()
			MarketService.Browse(player)
		end
	end)
	-- Ventes conclues ailleurs, annonces expirées, achats à valider.
	task.spawn(function()
		while true do
			task.wait(TransferMarket.CHECK_SECONDS)
			if hasBudget() then
				for _, player in PlayerDataService.GetLoadedPlayers() do
					task.spawn(MarketService.Check, player)
				end
			end
		end
	end)
end

return MarketService
