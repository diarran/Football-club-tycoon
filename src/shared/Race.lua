--!strict
--[[
	Race — courses de voitures entre joueurs dans la ville (partagé client / serveur).

	Une seule ligne de départ, sous le portique « Départ des courses » à
	l'entrée ouest du boulevard. Trois circuits :
	  - boulevard : le Grand Boulevard, rond-point au ballon géant et demi-tours aux deux bouts ;
	  - coast : la Route de la Côte, descente vers la mer et retour ;
	  - hills : la Montée des Villas, rampe des collines et rue des villas.

	Les points de passage sont en coordonnées LOCALES du centre-ville (repère de
	City.lua : origine = centre du rond-point, X vers l'est, Z vers le sud).
	Il faut les franchir dans l'ordre ; le dernier est la ligne d'arrivée (le portique).

	Ce module ne contient que des valeurs non sensibles. Le serveur (RaceService)
	détecte les passages, vérifie les temps et paie : le client affiche.
]]

local City = require(script.Parent.City)

local Race = {}

--------------------------------------------------------------------------------
-- Règles
--------------------------------------------------------------------------------

Race.MAX_RACERS = 6 -- autant que de places sur la grille (et que de clubs par serveur)
Race.LOBBY_SECONDS = 30 -- délai pour rejoindre avant le départ automatique
Race.COUNTDOWN = 3 -- 3, 2, 1, partez !
Race.MAX_SECONDS = 300 -- une course ne dure jamais plus de 5 minutes
Race.AFTER_WINNER = 45 -- après l'arrivée du premier, les autres ont 45 s pour finir
Race.LEFT_CAR_GRACE = 3 -- secondes hors de sa voiture avant l'abandon
Race.CREATE_COOLDOWN = 20 -- entre deux courses organisées par le même joueur
Race.TICK = 0.2 -- fréquence de vérification des passages (serveur), en secondes
Race.CHECKPOINT_RADIUS = 22 -- rayon par défaut d'un point de passage (studs, au sol)

-- Gains (FC Coins) selon la place, multipliés par l'échelle de la division
-- (comme les missions du jour). Une course ne rapporte que s'il y avait au
-- moins 2 pilotes au départ, et seulement 8 courses payées par jour et par joueur.
Race.REWARDS = { 500, 300, 200 }
Race.FINISH_REWARD = 100 -- 4e place et au-delà, s'il a fini la course
Race.MIN_RACERS_REWARD = 2
Race.DAILY_REWARDS = 8
-- Anti-triche : on refuse un passage atteint plus vite que la vitesse maximale
-- de sa voiture ne le permet (avec une bonne marge pour les bosses et le réseau).
Race.SPEED_TOLERANCE = 1.5
-- Saut maximal toléré entre deux vérifications (secousses du réseau, bosses).
Race.JUMP_MARGIN = 30
-- Une course n'est payée que si au moins MIN_RACERS_REWARD pilotes ont vraiment
-- couru : arrivés, ou au moins cette part des points de passage franchie.
Race.ACTIVE_SHARE = 0.5

local SCALE = { D7 = 1, D6 = 1.3, D5 = 1.6, D4 = 2.5, D3 = 3.5, D2 = 5, D1 = 6.5 }

function Race.Reward(position: number, divisionId: any): number
	local base = Race.REWARDS[position] or Race.FINISH_REWARD
	return math.floor(base * (SCALE[divisionId] or 1) + 0.5)
end

--------------------------------------------------------------------------------
-- Ligne de départ et circuits
--------------------------------------------------------------------------------

-- Portique de départ / arrivée (local) : il enjambe le boulevard à x = START_X.
Race.START_X = -240
-- Grille : 3 rangées de 2 voitures, voies vers l'est (z > 0), derrière le portique.
Race.GRID = {}
for row = 0, 2 do
	for col = 0, 1 do
		table.insert(Race.GRID, Vector3.new(Race.START_X - 18 - row * 16, 0, 6.5 + col * 9))
	end
end
-- Guichet « Départ des courses » : sur le trottoir sud, à côté du portique.
Race.COUNTER = Vector3.new(Race.START_X + 8, 0, City.BOULEVARD / 2 + City.SIDEWALK / 2)

local H = City.HILL.height
local COAST = City.COAST.road
local STREET = City.VILLA_LOTS[1].z + City.VILLA_LOTS[1].size / 2 + 12 -- rue des villas sur le plateau
local FINISH = { x = Race.START_X, z = 0, r = 24 }

local function cp(x: number, z: number, y: number?, r: number?)
	return { x = x, z = z, y = y or 0, r = r or Race.CHECKPOINT_RADIUS }
end

Race.CIRCUITS = {
	{
		id = "boulevard",
		checkpoints = {
			cp(-120, 15),
			cp(0, 34), -- rond-point, côté sud
			cp(150, 15),
			cp(300, 0), -- demi-tour au bout est
			cp(150, -15),
			cp(0, -34), -- rond-point, côté nord
			cp(-150, -15),
			cp(-305, 0), -- demi-tour au bout ouest
			cp(FINISH.x, FINISH.z, 0, FINISH.r),
		},
	},
	{
		id = "coast",
		checkpoints = {
			cp(-120, 15),
			cp(0, 34),
			cp(12, 150), -- boulevard nord-sud, vers la mer
			cp(12, 285),
			cp(0, COAST, 0, 20), -- route côtière
			cp(180, COAST, 0, 20),
			cp(300, COAST, 0, 20), -- demi-tour au bout de la côte
			cp(0, COAST, 0, 20),
			cp(-12, 200), -- remontée vers le centre
			cp(-56, -15), -- sortie ouest du rond-point
			cp(FINISH.x, FINISH.z, 0, FINISH.r),
		},
	},
	{
		id = "hills",
		checkpoints = {
			cp(-120, 15),
			cp(12, -120), -- boulevard nord-sud, vers les collines
			cp(0, City.HILL.z1 + 10), -- pied de la rampe
			cp(0, City.HILL.plateau - 15, H), -- haut de la rampe
			cp(0, STREET, H, 18), -- rue des villas
			cp(270, STREET, H, 18), -- demi-tour à l'est
			cp(-270, STREET, H, 18), -- demi-tour à l'ouest
			cp(0, STREET, H, 18),
			cp(0, City.HILL.z1 + 10), -- redescente
			cp(-12, -120),
			cp(-56, -15),
			cp(FINISH.x, FINISH.z, 0, FINISH.r),
		},
	},
}

local circuitById = {}
for i, circuit in Race.CIRCUITS do
	circuit.order = i
	circuitById[circuit.id] = circuit
	-- Longueur approximative (studs) : grille -> points de passage, en ligne droite.
	local length = 0
	local prev = Race.GRID[1]
	for _, point in circuit.checkpoints do
		local here = Vector3.new(point.x, point.y, point.z)
		length += (Vector3.new(here.X, 0, here.Z) - Vector3.new(prev.X, 0, prev.Z)).Magnitude
		prev = here
	end
	circuit.length = math.floor(length + 0.5)
end

function Race.GetCircuit(id: any)
	return if type(id) == "string" then circuitById[id] else nil
end

-- Position monde d'un point de passage.
function Race.CheckpointWorld(point): Vector3
	return City.ToWorld(Vector3.new(point.x, point.y, point.z))
end

-- Repère monde d'une place de la grille (voiture tournée vers l'est).
function Race.GridCFrame(index: number): CFrame
	local p = City.ToWorld(Race.GRID[index] or Race.GRID[1])
	local pos = p + Vector3.new(0, 0.5, 0)
	return CFrame.lookAt(pos, pos + Vector3.new(1, 0, 0))
end

-- Le point (monde) est-il dans le point de passage ? Distance au sol + marge de hauteur.
function Race.Reached(point, worldPos: Vector3): boolean
	local center = Race.CheckpointWorld(point)
	local dx, dz = worldPos.X - center.X, worldPos.Z - center.Z
	return dx * dx + dz * dz <= point.r * point.r and math.abs(worldPos.Y - center.Y) <= 14
end

-- Temps minimal plausible (s) entre deux positions pour une voiture de vitesse max `speed`.
function Race.MinSegmentTime(from: Vector3, point, speed: number): number
	local center = Race.CheckpointWorld(point)
	local flat = Vector3.new(center.X - from.X, 0, center.Z - from.Z).Magnitude
	local distance = math.max(0, flat - point.r - 6)
	return distance / (math.max(speed, 1) * Race.SPEED_TOLERANCE)
end

-- La voiture a-t-elle été déplacée plus loin que sa vitesse ne le permet entre
-- deux vérifications (téléportation, voiture déplacée par un tricheur) ?
function Race.Teleported(from: Vector3, to: Vector3, dt: number, speed: number): boolean
	local flat = Vector3.new(to.X - from.X, 0, to.Z - from.Z).Magnitude
	return flat > math.max(speed, 1) * Race.SPEED_TOLERANCE * math.max(dt, 0) + Race.JUMP_MARGIN
end

-- Points de passage à franchir pour compter comme « pilote actif ».
function Race.ActiveCheckpoints(circuit): number
	return math.max(1, math.ceil(#circuit.checkpoints * Race.ACTIVE_SHARE))
end

-- « 1:23.4 » : chrono lisible.
function Race.FormatTime(seconds: number?): string
	if type(seconds) ~= "number" or seconds ~= seconds or seconds < 0 then
		return "-:--.-"
	end
	local tenths = math.floor(seconds * 10 + 0.5)
	local m = tenths // 600
	local s = (tenths % 600) / 10
	return string.format("%d:%04.1f", m, s)
end

--------------------------------------------------------------------------------
-- Données du joueur (data.race)
--------------------------------------------------------------------------------

function Race.Default()
	return {
		day = 0, -- jour (UTC, en jours depuis 1970) du compteur de courses payées
		rewarded = 0, -- courses payées ce jour-là
		races = 0, -- courses terminées (toutes)
		wins = 0, -- victoires (avec au moins 2 pilotes)
		best = {}, -- [circuitId] = meilleur temps (secondes)
	}
end

local function count(v: any): number
	return if type(v) == "number" and v == v and v > 0 and v < math.huge then math.floor(v) else 0
end

function Race.Sanitize(race)
	local clean = Race.Default()
	if type(race) ~= "table" then
		return clean
	end
	clean.day = count(race.day)
	clean.rewarded = math.min(count(race.rewarded), Race.DAILY_REWARDS)
	clean.races = count(race.races)
	clean.wins = count(race.wins)
	if type(race.best) == "table" then
		for id, t in race.best do
			if circuitById[id] and type(t) == "number" and t == t and t > 0 and t < Race.MAX_SECONDS + 1 then
				clean.best[id] = t
			end
		end
	end
	return clean
end

-- Courses encore payées aujourd'hui (jour = floor(t / 86400), comme Daily).
function Race.RewardsLeft(race, now: number): number
	local day = math.floor(now / 86400)
	if race.day ~= day then
		return Race.DAILY_REWARDS
	end
	return math.max(0, Race.DAILY_REWARDS - race.rewarded)
end

return Race
