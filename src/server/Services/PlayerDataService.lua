--[[
	PlayerDataService
	Chargement, sauvegarde, versionnement et récupération des profils.

	- Un profil par joueur, stocké dans un DataStore Roblox (jamais dans GitHub).
	- Verrou de session : un profil n'est ouvert que par un seul serveur à la fois,
	  pour éviter qu'un départ rapide puis un retour sur un autre serveur
	  n'écrase la progression.
	- Version de schéma + migrations pour faire évoluer les profils.
	- Sauvegarde automatique, à la déconnexion et à la fermeture du serveur.
	- Dans Studio sans accès aux API, le jeu fonctionne avec un profil
	  temporaire (non sauvegardé) et l'indique dans la sortie.
]]

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Daily = require(Shared.Daily)
local Events = require(Shared.Events)
local Buildings = require(Shared.Buildings)
local Campus = require(Shared.Campus)
local Divisions = require(Shared.Divisions)
local Locale = require(Shared.Locale)
local Museum = require(Shared.Museum)
local Rivalry = require(Shared.Rivalry)
local Net = require(Shared.Net)
local Sponsors = require(Shared.Sponsors)
local Staff = require(Shared.Staff)
local Training = require(Shared.Training)
local Trophies = require(Shared.Trophies)
local AdminAccess = require(script.Parent.Parent.Admin.AdminAccess)

local PlayerDataService = {}

local LOCK_TIMEOUT_SECONDS = Config.AUTOSAVE_INTERVAL_SECONDS * 3
local LOAD_ATTEMPTS = 5
local LOAD_RETRY_DELAY = 4

local store = nil -- DataStore, ou nil si indisponible (Studio sans accès API)
local profiles = {} -- [Player] = { data, temporary, loadedAt }
local pendingSnapshot = {} -- [Player] = true quand un envoi est prévu
local releasing = {} -- [UserId] = nombre de sauvegardes de départ en cours
local RELEASE_WAIT_SECONDS = 60
local snapshotFields = {} -- { name, fn(player, data) } ajoutés à l'instantané
local changeListeners = {} -- fonctions appelées avant chaque envoi d'instantané
local jobId = game.JobId ~= "" and game.JobId or ("studio-" .. HttpService:GenerateGUID(false))

-- Profil par défaut -----------------------------------------------------

local function defaultData()
	return {
		schemaVersion = Config.DATA_SCHEMA_VERSION,
		coins = Config.STARTING_COINS,
		club = {
			name = nil, -- généré par ClubService au premier chargement
			division = Divisions.STARTING_DIVISION,
			divisionPoints = 0,
			stats = {
				played = 0,
				wins = 0,
				draws = 0,
				losses = 0,
				goalsFor = 0,
				goalsAgainst = 0,
				challengesWon = 0, -- défis gagnés (ChallengeService)
				tournamentsWon = 0, -- tournois du serveur gagnés (TournamentService)
				seasonsWon = 0, -- saisons terminées à la 1re place (DailyService)
				cupsWon = 0, -- Coupes nationales gagnées (CupService)
				cupGiantKills = 0, -- victoires de coupe contre un club d'une division plus haute
				leaguesWon = 0, -- saisons de ligue privée gagnées (PrivateLeagueService)
			},
		},
		buildings = Buildings.DefaultLevels(),
		-- Mode Création : parcelles débloquées et bâtiments placés (Campus.lua, CampusService).
		campus = Campus.Default(),
		squad = {}, -- rempli par SquadService au premier chargement
		-- Composition (titulaires, identifiants) et vieillissement (SquadService, Training.lua).
		lineup = {},
		training = { ageSeason = Daily.SeasonId(os.time()) },
		nextPlayerId = 1,
		-- Centre de formation : jeunes repérés en attente de signature (SquadService).
		academy = { prospects = {}, lastScoutAt = 0 },
		tactic = Config.DEFAULT_TACTIC,
		-- Staff du club (StaffService) : niveau de chaque poste, 0 = vacant.
		staff = Staff.DefaultLevels(),
		-- Sponsors (StaffService) : offres du moment, contrats signés,
		-- heure du prochain renouvellement des offres, prochain numéro.
		sponsors = { offers = {}, contracts = {}, refreshAt = 0, nextId = 1 },
		-- Personnalisation achetée (CosmeticService) : owned = { [id] = true },
		-- equipped = { [catégorie] = id } pour les catégories à objet unique.
		cosmetics = { owned = {}, equipped = {} },
		-- Identité du club (shared/ClubIdentity.lua, CosmeticService) : couleurs
		-- ("" = celles de l'emplacement), motif du maillot, écusson (0 = celui
		-- de l'emplacement), motifs achetés en FC Coins.
		identity = { primary = "", secondary = "", pattern = "plain", crest = 0, patterns = {} },
		-- Salle des trophées : titres de champion de D1, trophées déjà annoncés.
		trophies = { titles = 0, seen = 0 },
		-- Achats Robux (MonetizationService) : receipts = { [PurchaseId] = os.time() }
		-- pour n'accorder chaque reçu qu'une fois ; boost de revenus temporaire.
		purchases = { receipts = {}, count = 0 },
		boost = { expiresAt = 0, multiplier = 1 },
		-- Code admin (AdminService) : argent illimité, solde d'avant à rendre.
		admin = { unlimited = false, savedCoins = 0 },
		-- Groupe Roblox (CommunityService) : bonus unique déjà reçu ?
		community = { groupRewardClaimed = false },
		-- Amis (FriendService) : bonus de bienvenue reçu, amis déjà comptés
		-- pour la prime d'invitation ({ ["UserId"] = true }), matchs amicaux du jour,
		-- bilan face à face des amicaux ({ ["UserId"] = { w, d, l, at } }), amicaux joués.
		friends = {
			welcomeClaimed = false,
			referred = {},
			rewardsGiven = 0,
			friendlyDay = -1,
			friendlyCount = 0,
			records = {},
			friendliesPlayed = 0,
		},
		-- Marché des transferts entre joueurs (MarketService, shared/TransferMarket.lua) :
		-- joueurs en vitrine, achats payés en cours de validation.
		market = { listings = {}, buying = {}, nextId = 1, sold = 0, bought = 0 },
		-- Ligue privée entre amis (PrivateLeagueService, shared/PrivateLeague.lua) :
		-- code de la ligue ("" = aucune), journées déjà payées par saison, plafond de la semaine.
		league = { code = "", paid = {}, week = -1, weekCoins = 0 },
		-- Musée du club (shared/Museum.lua) : meilleurs buteurs de l'histoire et
		-- plus large victoire, affichés sur le tableau du palmarès.
		museum = { scorers = {}, bestWin = { gf = 0, ga = 0 } },
		rivalries = { clubs = {}, derbies = 0, derbyWins = 0 }, -- bilans face aux autres clubs (Rivalry.lua)
		tutorial = { step = 1, completed = false },
		-- Objectifs de départ après le tutoriel (OnboardingService, shared/Onboarding.lua).
		onboarding = { goal = 1, done = false },
		-- « Nouveautés » (DiscoveryService, shared/Discovery.lua) : cartes vues,
		-- découvertes notées par le serveur, primes récupérées, cartes coupées.
		discovery = { seen = {}, marks = {}, claimed = {}, quiet = false },
		-- Succès (AchievementService, shared/Achievements.lua) : date de déblocage,
		-- primes récupérées, badges Roblox donnés ({ [id] = … }).
		achievements = { unlocked = {}, claimed = {}, badges = {} },
		-- Objectifs quotidiens et saisons (DailyService, shared/Daily.lua).
		-- Le jour de la création, le solde de départ tient lieu de cadeau du jour 1.
		daily = { lastClaimDay = Daily.Day(os.time()), streak = 1 }, -- jour UTC de la dernière récompense
		missions = { day = -1, list = {} }, -- missions du jour (renouvelées à minuit UTC)
		season = { id = Daily.SeasonId(os.time()), points = 0, division = Divisions.STARTING_DIVISION },
		-- Événement de la semaine (EventService, shared/Events.lua) : semaine,
		-- points d'événement, paliers déjà versés.
		events = { week = Events.Week(os.time()), points = 0, claimed = 0 },
		-- Coupe nationale (CupService, shared/NationalCup.lua) : édition = saison,
		-- tour à jouer, statut, heure du dernier tour, adversaire tiré, tours joués.
		-- edition = -1 : tirage fait par CupService au premier affichage.
		cup = { edition = -1, round = 1, status = "playing", lastPlayedAt = 0, opponent = { division = "", rival = 0 }, history = {} },
		-- Réputation et conférences de presse (ReputationService, shared/Reputation.lua).
		-- score = -1 : calculée au chargement (nouveau club ou ancienne sauvegarde).
		reputation = {
			score = -1,
			pending = { id = 0, topic = "", at = 0 },
			buzz = { kind = "", matches = 0 },
			sincePress = 4,
			streak = 0,
			nextId = 1,
			answered = 0,
			provocative = false,
		},
		-- Fans du club et maillots vendus (FanService, shared/Fans.lua). count = -1 : calculé au chargement.
		fans = { count = -1, trend = 0, sold = 0 },
		lastSeenAt = os.time(), -- dernière sauvegarde : base des revenus hors ligne
		lastMatchAt = 0,
		lastEnergyUpdate = os.time(),
		createdAt = os.time(),
	}
end

-- Complète un profil existant avec les champs manquants (ajoutés plus tard).
-- Une valeur du mauvais type (profil abîmé, ancien format) ou un nombre
-- invalide (NaN, infini) est remplacé par la valeur par défaut, pour qu'un
-- seul champ corrompu ne casse pas tout le jeu au chargement.
local function badNumber(v): boolean
	return type(v) == "number" and (v ~= v or v == math.huge or v == -math.huge)
end

local function reconcile(data, template)
	for key, value in template do
		local current = data[key]
		local wrongType = current ~= nil and type(value) ~= "nil" and type(current) ~= type(value)
		if current == nil or wrongType or badNumber(current) then
			if current ~= nil then
				warn(("[PlayerData] Champ « %s » invalide (%s), valeur par défaut utilisée"):format(
					tostring(key),
					tostring(current)
				))
			end
			data[key] = if type(value) == "table" then table.clone(value) else value
		elseif type(value) == "table" and type(data[key]) == "table" and next(value) ~= nil then
			reconcile(data[key], value)
		end
	end
end

-- Migrations : MIGRATIONS[n] transforme un profil version n en version n + 1.
local MIGRATIONS = {
	-- [1] = function(data) ... data.schemaVersion = 2 end,
}

local function migrate(data)
	local version = data.schemaVersion or 1
	while version < Config.DATA_SCHEMA_VERSION do
		local step = MIGRATIONS[version]
		if not step then
			warn(("[PlayerData] Migration %d -> %d manquante"):format(version, version + 1))
			break
		end
		step(data)
		version += 1
		data.schemaVersion = version
	end
	local hadOnboarding = type(data.onboarding) == "table"
	reconcile(data, defaultData())
	-- Profil d'avant les objectifs de départ : un club déjà installé (monté
	-- de division ou 15 matchs joués) ne les reçoit pas, pour ne pas lui
	-- verser des récompenses de débutant d'un coup.
	if not hadOnboarding then
		local club = data.club
		if club.division ~= Divisions.STARTING_DIVISION or (club.stats.played or 0) >= 15 then
			data.onboarding.done = true
		end
	end
	-- Solde : entier, jamais négatif ni au-dessus du plafond (profil abîmé ou
	-- ancien bug), pour que l'économie et les charges partent d'un solde sain.
	data.coins = math.clamp(math.floor(data.coins), 0, Config.MAX_COINS)
	-- Nouvelles installations ajoutées après la création du profil.
	for id in Buildings.Definitions do
		local level = data.buildings[id]
		if type(level) ~= "number" or badNumber(level) or level < 1 then
			data.buildings[id] = 1
		end
	end
	-- Mode Création : parcelles et bâtiments valides seulement (anciens profils, valeurs abîmées).
	data.campus = Campus.Sanitize(data.campus)
	data.museum = Museum.Sanitize(data.museum)
	data.rivalries = Rivalry.Sanitize(data.rivalries)
	-- Postes du staff : niveau entier entre 0 (vacant) et le maximum.
	for id in Staff.Definitions do
		local level = data.staff[id]
		if type(level) ~= "number" or badNumber(level) or level < 0 then
			data.staff[id] = 0
		else
			data.staff[id] = math.min(math.floor(level), Staff.MaxLevel(id))
		end
	end
	return data
end

-- DataStore -------------------------------------------------------------

local function keyFor(player: Player): string
	return "player_" .. player.UserId
end

local function withRetries(label: string, fn)
	local lastErr
	for attempt = 1, Config.DATASTORE_RETRIES do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		lastErr = result
		warn(("[PlayerData] %s : tentative %d échouée (%s)"):format(label, attempt, tostring(result)))
		task.wait(2 ^ attempt)
	end
	return false, lastErr
end

-- Ouvre le profil et pose le verrou de session. Renvoie (data, raison).
local function openProfile(player: Player)
	local key = keyFor(player)
	for _ = 1, LOAD_ATTEMPTS do
		local lockedElsewhere = false
		local ok, record = withRetries("Chargement " .. key, function()
			return store:UpdateAsync(key, function(current)
				current = current or { data = nil, lock = nil }
				local lock = current.lock
				-- Dans Studio, on ignore les verrous pour pouvoir relancer un test immédiatement.
				local foreign = lock and lock.jobId ~= jobId and not RunService:IsStudio()
				if foreign and os.time() - (lock.time or 0) < LOCK_TIMEOUT_SECONDS then
					lockedElsewhere = true
					return nil -- n'écrit rien
				end
				current.lock = { jobId = jobId, time = os.time() }
				return current
			end)
		end)
		if not ok then
			return nil, "datastore"
		end
		if not lockedElsewhere and record then
			local stored = record.data
			if type(stored) ~= "table" then
				stored = defaultData()
			end
			return migrate(stored), nil
		end
		task.wait(LOAD_RETRY_DELAY)
		if not player.Parent then
			return nil, "left"
		end
	end
	return nil, "locked"
end

local function writeProfile(player: Player, data, release: boolean): boolean
	local key = keyFor(player)
	local written = false
	local ok = withRetries("Sauvegarde " .. key, function()
		written = false
		return store:UpdateAsync(key, function(current)
			current = current or {}
			local lock = current.lock
			if lock and lock.jobId ~= jobId and not RunService:IsStudio() then
				-- Un autre serveur a repris le profil : ne pas l'écraser.
				return nil
			end
			if not lock and not release then
				-- Profil déjà libéré (joueur parti) : une sauvegarde tardive ne doit
				-- pas reposer le verrou, sinon le joueur serait bloqué ailleurs.
				return nil
			end
			-- Heure du serveur : sert à calculer les revenus hors ligne au retour.
			data.lastSeenAt = os.time()
			current.data = data
			current.lock = if release then nil else { jobId = jobId, time = os.time() }
			written = true
			return current
		end)
	end)
	-- true seulement si le profil a vraiment été écrit (pas d'annulation pour verrou).
	return ok and written
end

-- API -------------------------------------------------------------------

function PlayerDataService.Init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.DATASTORE_NAME)
	end)
	if ok then
		store = result
		-- Vérifie l'accès (dans Studio, il faut activer « Enable Studio Access to API Services »).
		local probeOk, probeErr = pcall(function()
			return store:GetAsync("__probe")
		end)
		if not probeOk then
			if RunService:IsStudio() then
				-- Studio sans accès aux API : mode test, progression non sauvegardée.
				store = nil
				warn(
					"[PlayerData] DataStore indisponible, profils temporaires utilisés : " .. tostring(probeErr)
				)
			else
				-- Jeu publié : une panne passagère au démarrage ne doit pas faire jouer
				-- tout le serveur sans sauvegarde. On garde le DataStore ; chaque
				-- chargement réessaie et, en cas d'échec, le joueur est invité à revenir.
				warn("[PlayerData] Vérification du DataStore échouée, nouvel essai au chargement : " .. tostring(probeErr))
			end
		end
	else
		warn("[PlayerData] DataStore indisponible, profils temporaires utilisés : " .. tostring(result))
	end

	-- Sauvegarde automatique.
	task.spawn(function()
		while true do
			task.wait(Config.AUTOSAVE_INTERVAL_SECONDS)
			for player in profiles do
				task.spawn(PlayerDataService.Save, player, false)
			end
		end
	end)

	-- Fermeture du serveur : tout sauvegarder avant l'arrêt.
	game:BindToClose(function()
		if RunService:IsStudio() and not store then
			return
		end
		local remaining = 0
		for player in profiles do
			remaining += 1
			task.spawn(function()
				PlayerDataService.Save(player, true)
				remaining -= 1
			end)
		end
		local deadline = os.clock() + 25
		while remaining > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)

	Net.HandleFunction("GetSnapshot", function(player)
		return PlayerDataService.BuildSnapshot(player)
	end)
end

-- Charge le profil d'un joueur. Renvoie le profil, ou nil si le joueur a été expulsé/est parti.
function PlayerDataService.Load(player: Player)
	if profiles[player] then
		return profiles[player]
	end

	-- Retour rapide sur le même serveur : attendre la fin de la sauvegarde de
	-- départ, sinon on relirait une ancienne version du profil.
	local waitUntil = os.clock() + RELEASE_WAIT_SECONDS
	while releasing[player.UserId] and os.clock() < waitUntil do
		task.wait(0.2)
	end
	if not player.Parent then
		return nil
	end

	local data, reason
	local temporary = false
	if store then
		data, reason = openProfile(player)
	else
		data, temporary = defaultData(), true
	end

	if not data then
		if reason == "locked" then
			player:Kick(Locale.TP(player, "kick.sessionLocked"))
		elseif reason == "datastore" then
			player:Kick(Locale.TP(player, "kick.loadFailed"))
		end
		return nil
	end

	if not player.Parent then
		-- Parti pendant le chargement : libérer le verrou.
		if store then
			writeProfile(player, data, true)
		end
		return nil
	end

	local profile = { data = data, temporary = temporary, loadedAt = os.time() }
	profiles[player] = profile
	if temporary then
		print(("[PlayerData] Profil temporaire pour %s (non sauvegardé)."):format(player.Name))
	end
	return profile
end

function PlayerDataService.Get(player: Player)
	return profiles[player]
end

function PlayerDataService.GetData(player: Player)
	local profile = profiles[player]
	return profile and profile.data
end

function PlayerDataService.Save(player: Player, release: boolean?): boolean
	local profile = profiles[player]
	if not profile or profile.temporary or not store then
		return true
	end
	if profile.releasing and not release then
		return true -- la sauvegarde de départ s'en occupe
	end
	return writeProfile(player, profile.data, release == true)
end

-- À appeler quand le joueur quitte : sauvegarde finale + libération du verrou.
function PlayerDataService.Release(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end
	profile.releasing = true
	local userId = player.UserId
	releasing[userId] = (releasing[userId] or 0) + 1
	local ok, err = pcall(PlayerDataService.Save, player, true)
	releasing[userId] -= 1
	if releasing[userId] <= 0 then
		releasing[userId] = nil
	end
	profiles[player] = nil
	pendingSnapshot[player] = nil
	if not ok then
		warn("[PlayerData] Sauvegarde de départ impossible : " .. tostring(err))
	end
end

-- Copie de l'état envoyée au client (lecture seule côté client).
function PlayerDataService.BuildSnapshot(player: Player)
	local data = PlayerDataService.GetData(player)
	if not data then
		return nil
	end
	local now = os.time()
	local snapshot = {
		coins = data.coins,
		club = table.clone(data.club),
		buildings = table.clone(data.buildings),
		squad = data.squad,
		lineup = Training.Normalize(data.squad, data.lineup),
		prospects = data.academy.prospects,
		tactic = data.tactic,
		staff = table.clone(data.staff),
		sponsors = {
			offers = data.sponsors.offers,
			contracts = data.sponsors.contracts,
			refreshIn = math.max(0, (data.sponsors.refreshAt or 0) - now),
			maxActive = Sponsors.MaxActive((Divisions.Get(data.club.division) or Divisions.List[1]).tier),
		},
		tutorial = table.clone(data.tutorial),
		cosmetics = { owned = table.clone(data.cosmetics.owned), equipped = table.clone(data.cosmetics.equipped) },
		boostSeconds = math.max(0, (data.boost.expiresAt or 0) - now),
		trophies = Trophies.Earned(data.club.division, data.club.stats, data.trophies.titles),
		titles = data.trophies.titles,
		matchCooldown = math.max(0, Config.MATCH_COOLDOWN_SECONDS - (now - data.lastMatchAt)),
		temporary = profiles[player].temporary,
		-- Le champ du code admin n'est montré qu'à l'administrateur.
		isAdmin = AdminAccess.IsAdmin(player),
		adminUnlimited = data.admin.unlimited,
		community = table.clone(data.community),
	}
	for _, field in snapshotFields do
		local ok, value = pcall(field.fn, player, data)
		if ok then
			snapshot[field.name] = value
		else
			warn(("[PlayerData] Champ d'instantané « %s » : %s"):format(field.name, tostring(value)))
		end
	end
	return snapshot
end

-- Ajoute un champ calculé à l'instantané client (ex. DailyService : « daily »).
function PlayerDataService.AddSnapshotField(name: string, fn)
	table.insert(snapshotFields, { name = name, fn = fn })
end

-- Signale un changement : un instantané est envoyé au client (regroupé par image).
function PlayerDataService.MarkChanged(player: Player)
	if pendingSnapshot[player] then
		return
	end
	pendingSnapshot[player] = true
	task.defer(function()
		pendingSnapshot[player] = nil
		if player.Parent and profiles[player] then
			for _, listener in changeListeners do
				local ok, err = pcall(listener, player, profiles[player].data)
				if not ok then
					warn("[PlayerData] Erreur dans un suivi de changement : " .. tostring(err))
				end
			end
		end
		if player.Parent and profiles[player] then
			Net.FireClient("ProfileUpdated", player, PlayerDataService.BuildSnapshot(player))
		end
	end)
end

-- Branche une fonction(player, data) appelée après chaque changement du profil
-- (regroupé par image), juste avant l'envoi de l'instantané au client.
function PlayerDataService.OnChanged(listener)
	table.insert(changeListeners, listener)
end

function PlayerDataService.GetLoadedPlayers()
	local list = {}
	for player in profiles do
		if player.Parent == Players then
			table.insert(list, player)
		end
	end
	return list
end

return PlayerDataService
