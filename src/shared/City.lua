--!strict
--[[
	City — règles et plan du centre-ville commerçant (partagé client / serveur).

	Le centre-ville est à l'EST du quartier des clubs, au bout de la route
	centrale : grands boulevards à 4 voies, rond-point monumental avec un ballon
	géant, deux carrefours avec feux tricolores et passages piétons,
	concessionnaire auto, hôtel du club, banque, cafés, restaurants et tours
	couvertes de publicités.

	Ce module ne contient que des valeurs non sensibles : prix, vitesses, plan.
	Le serveur (CityService) vérifie tout ; le client ne fait qu'afficher.

	Repère du centre-ville : origine = centre du rond-point (City.ORIGIN),
	X vers l'est, Z vers le sud. On arrive du quartier par l'ouest (x négatif).
	Quand on roule vers l'est, la gauche est côté -Z (concessionnaire, hôtel)
	et la droite côté +Z (banque, cafés, tours d'affaires).
]]

local City = {}

--------------------------------------------------------------------------------
-- Plan
--------------------------------------------------------------------------------

-- Le quartier des clubs fait 900 studs de large (WorldConfig.DISTRICT_SIZE.X) :
-- son bord est est en x = 450. Le centre-ville commence juste après.
City.SIZE = Vector2.new(650, 600)
City.ORIGIN = Vector3.new(450 + City.SIZE.X / 2, 0, 0) -- (775, 0, 0)
City.NAME = "City"

-- Boulevards : 4 voies de 9 studs, terre-plein central de 4 studs, trottoirs de 10.
City.LANE = 9
City.MEDIAN = 4
City.BOULEVARD = 2 * City.LANE * 2 + City.MEDIAN -- 40 studs de chaussée
City.SIDEWALK = 10
-- Rond-point : anneau de chaussée entre ISLAND et RING (rayons).
City.ISLAND = 24
City.RING = 44
-- Rues transversales (2 voies) avec feux tricolores, en x = ±CROSS_X.
City.CROSS_X = 180
City.CROSS_WIDTH = 22

-- Voies de circulation (z local) : on roule à droite.
City.LANE_EAST = City.MEDIAN / 2 + City.LANE * 1.5 -- 15,5 : voie extérieure vers l'est
City.LANE_WEST = -City.LANE_EAST

-- Point d'arrivée en ville (bouton « Ville ») : trottoir à l'entrée ouest.
City.ARRIVAL = Vector3.new(-290, 3, City.BOULEVARD / 2 + City.SIDEWALK / 2)

-- Bâtiments principaux (centre au sol, en local) : la façade donne sur le boulevard.
City.PLACES = {
	Dealer = { x = -250, z = -78, size = Vector2.new(96, 56) }, -- concessionnaire (gauche)
	Hotel = { x = -250, z = -200, size = Vector2.new(56, 44) }, -- hôtel du club (derrière)
	Bank = { x = -250, z = 82, size = Vector2.new(60, 44) }, -- banque (droite)
}

-- Distance maximale (studs) entre le joueur et un guichet pour l'utiliser.
City.COUNTER_RANGE = 40

function City.ToWorld(localPos: Vector3): Vector3
	return City.ORIGIN + localPos
end

function City.ToLocal(worldPos: Vector3): Vector3
	return worldPos - City.ORIGIN
end

-- Le point est-il dans le centre-ville (avec une marge) ?
function City.IsInside(worldPos: Vector3, margin: number?): boolean
	local p = City.ToLocal(worldPos)
	local m = margin or 0
	return math.abs(p.X) <= City.SIZE.X / 2 + m and math.abs(p.Z) <= City.SIZE.Y / 2 + m
end

--------------------------------------------------------------------------------
-- Feux tricolores (même cycle chez tous les joueurs : heure du serveur)
--------------------------------------------------------------------------------

City.LIGHT_CYCLE = 26 -- secondes
City.LIGHT_MAIN_GREEN = 12 -- boulevard vert de 0 à 12 s, orange jusqu'à 15 s
City.LIGHT_YELLOW = 3

-- Couleur du feu ("green", "yellow" ou "red") pour le boulevard ("main")
-- ou la rue transversale ("cross") à l'instant t (secondes du serveur).
function City.LightState(axis: string, t: number): string
	local phase = t % City.LIGHT_CYCLE
	local mainGreen, yellow = City.LIGHT_MAIN_GREEN, City.LIGHT_YELLOW
	local crossStart = mainGreen + yellow
	local crossGreen = City.LIGHT_CYCLE - crossStart - yellow
	if axis == "main" then
		if phase < mainGreen then
			return "green"
		elseif phase < crossStart then
			return "yellow"
		end
		return "red"
	end
	if phase >= crossStart and phase < crossStart + crossGreen then
		return "green"
	elseif phase >= crossStart + crossGreen then
		return "yellow"
	end
	return "red"
end

--------------------------------------------------------------------------------
-- Circulation (voitures des PNJ, côté client uniquement)
--------------------------------------------------------------------------------

-- Même logique que les PNJ : peu de voitures sur téléphone, moins encore si
-- « Détails du décor » est coupé, et rien quand la caméra est loin de la ville.
City.TRAFFIC_DESKTOP = 12
City.TRAFFIC_MOBILE = 5
City.TRAFFIC_LOW_DETAIL = 0.4 -- part gardée si « Détails du décor » est coupé
City.TRAFFIC_RANGE = 700 -- distance caméra -> centre-ville au-delà de laquelle tout s'arrête
City.TRAFFIC_SPEED = 26 -- studs / s
City.TRAFFIC_GAP = 16 -- distance minimale avec la voiture de devant

-- Nombre de voitures de circulation pour un appareil donné.
function City.TrafficBudget(mobile: boolean, details: boolean): number
	local n = if mobile then City.TRAFFIC_MOBILE else City.TRAFFIC_DESKTOP
	if not details then
		n = math.max(1, math.floor(n * City.TRAFFIC_LOW_DETAIL + 0.5))
	end
	return n
end

-- Boucle de circulation (points en local, sens de marche) : voie est du
-- boulevard, demi-tour du rond-point côté sud, bout est, voie ouest, demi-tour
-- nord du rond-point, bout ouest. Les demi-cercles sont approchés par des segments.
function City.TrafficLoop(): { Vector3 }
	local points = {}
	local east, west = City.LANE_EAST, City.LANE_WEST
	local r = (City.ISLAND + City.RING) / 2 + 4 -- rayon de passage dans l'anneau
	local endX = City.SIZE.X / 2 - 14
	local function add(x: number, z: number)
		table.insert(points, Vector3.new(x, 0, z))
	end
	add(-endX, east)
	add(-City.RING - 2, east)
	-- Anneau par le sud (+Z), d'ouest en est : on garde l'îlot à gauche.
	for i = 1, 7 do
		local a = math.pi - i * math.pi / 8
		add(r * math.cos(a), r * math.sin(a))
	end
	add(City.RING + 2, east)
	add(endX, east)
	add(endX + 8, 0)
	add(endX, west)
	add(City.RING + 2, west)
	-- Anneau par le nord (-Z), d'est en ouest.
	for i = 1, 7 do
		local a = -i * math.pi / 8
		add(r * math.cos(a), r * math.sin(a))
	end
	add(-City.RING - 2, west)
	add(-endX, west)
	add(-endX - 8, 0)
	return points
end

-- Lignes d'arrêt des feux sur la boucle : { x, sens (1 = vers l'est) }.
City.STOP_LINES = {
	{ x = -City.CROSS_X - City.CROSS_WIDTH / 2 - 4, dir = 1 },
	{ x = City.CROSS_X - City.CROSS_WIDTH / 2 - 4, dir = 1 },
	{ x = City.CROSS_X + City.CROSS_WIDTH / 2 + 4, dir = -1 },
	{ x = -City.CROSS_X + City.CROSS_WIDTH / 2 + 4, dir = -1 },
}

--------------------------------------------------------------------------------
-- Concessionnaire : voitures à acheter avec l'argent du club
--------------------------------------------------------------------------------

-- speed = vitesse maximale (studs / s ; un joueur à pied fait 16),
-- accel = studs / s², turn = vitesse de rotation (degrés / s à pleine vitesse).
-- shape : silhouette du modèle 3D (CarModels).
City.CARS = {
	{ id = "Citadine", price = 0, division = "D7", speed = 48, accel = 22, turn = 95, shape = "hatch" },
	{ id = "Berline", price = 12000, division = "D6", speed = 62, accel = 26, turn = 90, shape = "sedan" },
	{ id = "Coupe", price = 45000, division = "D5", speed = 76, accel = 32, turn = 92, shape = "coupe" },
	{ id = "Suv", price = 90000, division = "D4", speed = 70, accel = 28, turn = 80, shape = "suv" },
	{ id = "Sport", price = 220000, division = "D3", speed = 92, accel = 40, turn = 95, shape = "sport" },
	{ id = "Super", price = 800000, division = "D2", speed = 112, accel = 48, turn = 100, shape = "super" },
}
City.DEFAULT_CAR = "Citadine"

-- Peintures (gratuites) : couleur du club ou teintes « premium ».
City.PAINTS = {
	{ id = "club" }, -- couleur principale du club
	{ id = "black", color = Color3.fromRGB(22, 22, 26) },
	{ id = "gold", color = Color3.fromRGB(212, 175, 55) },
	{ id = "white", color = Color3.fromRGB(236, 236, 236) },
	{ id = "red", color = Color3.fromRGB(190, 30, 40) },
	{ id = "blue", color = Color3.fromRGB(30, 70, 170) },
	{ id = "silver", color = Color3.fromRGB(170, 174, 182) },
	-- Peintures spéciales du garage tuning (achetées une fois en FC Coins).
	-- material / reflectance : rendu de la caisse. Purement visuel.
	{ id = "pearl", price = 20000, color = Color3.fromRGB(244, 240, 230), material = "SmoothPlastic", reflectance = 0.3 },
	{ id = "matte", price = 35000, color = Color3.fromRGB(34, 34, 38), material = "Slate", reflectance = 0 },
	{ id = "candy", price = 60000, division = "D4", color = Color3.fromRGB(200, 16, 60), material = "Glass", reflectance = 0.2 },
	{ id = "carbon", price = 90000, division = "D3", color = Color3.fromRGB(40, 42, 46), material = "DiamondPlate", reflectance = 0.05 },
	{ id = "chrome", price = 150000, division = "D2", color = Color3.fromRGB(205, 210, 218), material = "Foil", reflectance = 0.45 },
	-- Exclusif Robux (Monetization.lua, produit « car_vip_aurora ») : jamais en FC Coins.
	{ id = "aurora", robux = true, color = Color3.fromRGB(120, 70, 255), material = "Glass", reflectance = 0.35 },
}
City.DEFAULT_PAINT = "club"

-- Une voiture sortie disparaît après ce délai sans conducteur.
City.CAR_IDLE_DESPAWN = 300
City.CAR_SPAWN_COOLDOWN = 5

local carById = {}
for i, car in City.CARS do
	car.order = i
	carById[car.id] = car
end
local paintById = {}
for _, paint in City.PAINTS do
	paintById[paint.id] = paint
end

function City.GetCar(id: any)
	return if type(id) == "string" then carById[id] else nil
end

function City.GetPaint(id: any)
	return if type(id) == "string" then paintById[id] else nil
end

--------------------------------------------------------------------------------
-- Banque : prêt et placement
--------------------------------------------------------------------------------

-- Montant maximal d'un prêt et d'un placement, selon la division.
City.LOAN_MAX = { D7 = 3000, D6 = 8000, D5 = 20000, D4 = 50000, D3 = 120000, D2 = 250000, D1 = 500000 }
City.LOAN_FEE = 0.1 -- 10 % de frais : on rend 110 % de la somme empruntée
City.LOAN_REPAY_SHARE = 0.25 -- part de chaque gain de match prélevée tant que le prêt n'est pas soldé
City.INVEST_MAX = { D7 = 5000, D6 = 15000, D5 = 40000, D4 = 90000, D3 = 180000, D2 = 300000, D1 = 450000 }
City.INVEST_RATE = 0.05 -- +5 % ...
City.INVEST_SECONDS = 4 * 3600 -- ... après 4 heures (le compteur repart à chaque dépôt)
City.INVEST_STEPS = 4 -- un dépôt = un quart du plafond (ou ce qu'il reste)

function City.LoanMax(division: any): number
	return City.LOAN_MAX[division] or City.LOAN_MAX.D7
end

function City.InvestMax(division: any): number
	return City.INVEST_MAX[division] or City.INVEST_MAX.D7
end

-- Somme à rendre pour un emprunt de `amount`.
function City.LoanDue(amount: number): number
	return math.floor(amount * (1 + City.LOAN_FEE) + 0.5)
end

-- Valeur du placement à l'instant `now` (intérêts seulement après INVEST_SECONDS).
function City.InvestValue(bank, now: number): number
	local amount = bank.invest or 0
	if amount <= 0 then
		return 0
	end
	if now - (bank.investAt or now) >= City.INVEST_SECONDS then
		return math.floor(amount * (1 + City.INVEST_RATE) + 0.5)
	end
	return amount
end

--------------------------------------------------------------------------------
-- Hôtel du club : « mise au vert » avant les matchs
--------------------------------------------------------------------------------

-- Toute l'équipe récupère son énergie au maximum. Prix selon la division.
City.HOTEL_PRICE = { D7 = 400, D6 = 900, D5 = 2000, D4 = 4000, D3 = 7000, D2 = 11000, D1 = 16000 }
City.HOTEL_COOLDOWN = 45 * 60

function City.HotelPrice(division: any): number
	return City.HOTEL_PRICE[division] or City.HOTEL_PRICE.D7
end

--------------------------------------------------------------------------------
-- Quartiers autour du centre-ville
--------------------------------------------------------------------------------

-- Collines des villas au nord (z négatif) : plateau surélevé, rampe dans le
-- prolongement du boulevard nord-sud, un terrain de villa par club (emplacement 1 à 6).
City.HILL = {
	z1 = -300, -- pied de la rampe (bord nord du centre-ville)
	plateau = -420, -- début du plateau
	z2 = -650, -- fond du plateau
	height = 18, -- hauteur du plateau
	road = 40, -- largeur de la route qui monte (comme le boulevard)
}
City.VILLA_LOTS = {}
for i, x in { -80, -180, -280, 80, 180, 280 } do
	City.VILLA_LOTS[i] = { x = x, z = -530, size = 84 }
end
-- Agence immobilière (en haut de la montée, côté est de la route).
City.PLACES.Realty = { x = 58, z = -445, size = Vector2.new(30, 22) }

-- Bord de mer au sud (z positif) : route côtière, zone tuning à l'ouest, plage et marina.
City.COAST = {
	road = 330, -- axe de la route côtière
	roadWidth = 24,
	lot = 345, -- début des terrains au sud de la route
	sea = 455, -- début de la mer
	z2 = 700, -- fin de la mer
	tuningEnd = -50, -- la zone tuning va de l'ouest jusqu'à x = -50
}
City.PLACES.Tuning = { x = -230, z = 395, size = Vector2.new(60, 40) }
City.PLACES.Station = { x = -110, z = 395, size = Vector2.new(44, 30) }
City.PLACES.MarinaOffice = { x = 60, z = 400, size = Vector2.new(28, 20) }
-- Pontons et anneaux : un yacht par club (emplacement 1 à 6).
City.PIERS = { 150, 260 } -- x des deux pontons
City.MOORINGS = {}
for i = 1, 6 do
	local pier = City.PIERS[(i - 1) // 3 + 1]
	local side = if i % 2 == 0 then 1 else -1
	City.MOORINGS[i] = { x = pier + side * 13, z = City.COAST.sea + 30 + ((i - 1) % 3) * 45, side = side }
end

-- Villa du président : 3 niveaux (plus grande, piscine, garage double).
City.VILLA_LEVELS = {
	{ price = 60000, division = "D5" },
	{ price = 250000, division = "D3" },
	{ price = 1200000, division = "D1" },
}
-- Yacht du club, amarré à la marina.
City.YACHT_PRICE = 350000
City.YACHT_DIVISION = "D3"

-- Garage tuning : jantes et turbo de toutes ses voitures.
City.RIMS = {
	{ id = "chrome", price = 0, color = Color3.fromRGB(196, 198, 204) },
	{ id = "black", price = 3000, color = Color3.fromRGB(26, 26, 28) },
	{ id = "gold", price = 15000, color = Color3.fromRGB(212, 175, 55) },
	{ id = "club", price = 8000 }, -- couleur secondaire du club
}
City.DEFAULT_RIMS = "chrome"
City.TURBO = { { price = 10000 }, { price = 40000 }, { price = 120000 } }
City.TURBO_BONUS = 0.08 -- +8 % de vitesse maximale par niveau
-- Station-service : plein de super = +10 % de vitesse pendant 10 minutes.
City.FUEL_PRICE = 300
City.FUEL_BONUS = 0.1
City.FUEL_SECONDS = 600

local rimsById = {}
for _, rims in City.RIMS do
	rimsById[rims.id] = rims
end
function City.GetRims(id: any)
	return if type(id) == "string" then rimsById[id] else nil
end

--------------------------------------------------------------------------------
-- Style (cosmétiques purement visuels : aucun effet sur la vitesse ni les courses)
--------------------------------------------------------------------------------

-- Une catégorie « simple » = un seul choix porté à la fois (le 1er est gratuit).
-- price en FC Coins (acheté une fois), division = division minimale.
City.STYLE = {
	-- Néons sous la voiture (garage tuning). club = couleur principale du club.
	neon = {
		{ id = "none", price = 0 },
		{ id = "club", price = 15000, club = true },
		{ id = "blue", price = 25000, color = Color3.fromRGB(40, 140, 255) },
		{ id = "pink", price = 25000, color = Color3.fromRGB(255, 60, 190) },
		{ id = "green", price = 25000, color = Color3.fromRGB(60, 255, 120) },
		{ id = "gold", price = 60000, division = "D3", color = Color3.fromRGB(255, 200, 70) },
	},
	-- Klaxons : speed = hauteur du son, beeps = nombre de coups.
	horn = {
		{ id = "classic", price = 0, speed = 1, beeps = 1 },
		{ id = "sport", price = 5000, speed = 1.35, beeps = 2 },
		{ id = "truck", price = 8000, speed = 0.6, beeps = 1 },
		{ id = "melody", price = 20000, division = "D5", speed = 1.15, beeps = 3, notes = { 1, 1.26, 1.5 } },
	},
	-- Plaques d'immatriculation (avant et arrière) avec le nom du club.
	plate = {
		{ id = "classic", price = 0, back = Color3.fromRGB(240, 240, 236), text = Color3.fromRGB(25, 25, 30) },
		{ id = "black", price = 4000, back = Color3.fromRGB(20, 20, 24), text = Color3.fromRGB(240, 240, 240) },
		{ id = "club", price = 10000, club = true },
		{ id = "gold", price = 30000, division = "D4", back = Color3.fromRGB(20, 20, 24), text = Color3.fromRGB(212, 175, 55) },
	},
	-- Coques du yacht (capitainerie, il faut avoir le yacht).
	yacht = {
		{ id = "classic", price = 0, hull = Color3.fromRGB(240, 238, 232) },
		{ id = "club", price = 40000, club = true },
		{ id = "midnight", price = 60000, hull = Color3.fromRGB(22, 24, 30), stripe = Color3.fromRGB(212, 175, 55) },
		{ id = "gold", price = 200000, division = "D2", hull = Color3.fromRGB(212, 175, 55), stripe = Color3.fromRGB(20, 20, 24) },
	},
}
-- Décorations de la villa (agence immobilière) : toutes affichées une fois achetées,
-- on peut les masquer / remontrer gratuitement. villa = niveau de villa minimal.
City.VILLA_DECOR = {
	{ id = "lights", price = 20000, villa = 1 },
	{ id = "jacuzzi", price = 50000, villa = 1 },
	{ id = "statue", price = 80000, villa = 1 },
	{ id = "helipad", price = 250000, villa = 2 },
}
City.HORN_COOLDOWN = 1.2 -- secondes entre deux coups de klaxon
City.HORN_RANGE = 220 -- distance d'écoute du klaxon

local styleById = {}
for category, list in City.STYLE do
	styleById[category] = {}
	for i, item in list do
		item.order = i
		styleById[category][item.id] = item
	end
end
local decorById = {}
for i, item in City.VILLA_DECOR do
	item.order = i
	decorById[item.id] = item
end

function City.GetStyle(category: any, id: any)
	local list = type(category) == "string" and styleById[category]
	return if list and type(id) == "string" then list[id] else nil
end

function City.GetDecor(id: any)
	return if type(id) == "string" then decorById[id] else nil
end

-- Clé de possession dans data.city.style.owned (« neon:blue », « paint:pearl »…).
function City.StyleKey(category: string, id: string): string
	return category .. ":" .. id
end

function City.DefaultStyle()
	local style = { owned = {}, villa = {} }
	for category, list in City.STYLE do
		style[category] = list[1].id
	end
	return style
end

-- Vitesse maximale d'une voiture avec turbo et plein de super.
function City.CarSpeed(car, turbo: number, fueled: boolean): number
	local mult = 1 + City.TURBO_BONUS * math.clamp(turbo or 0, 0, #City.TURBO)
	if fueled then
		mult += City.FUEL_BONUS
	end
	return math.floor(car.speed * mult + 0.5)
end

--------------------------------------------------------------------------------
-- Données du joueur (data.city)
--------------------------------------------------------------------------------

function City.Default()
	return {
		cars = { [City.DEFAULT_CAR] = true }, -- clés texte : sans risque pour le DataStore
		car = City.DEFAULT_CAR,
		paint = City.DEFAULT_PAINT,
		bank = { loan = 0, invest = 0, investAt = 0 },
		hotelAt = 0,
		rims = City.DEFAULT_RIMS,
		rimsOwned = { [City.DEFAULT_RIMS] = true }, -- jantes achetées (on peut revenir dessus gratuitement)
		turbo = 0,
		fuelUntil = 0,
		villa = 0, -- niveau de la villa (0 = pas de villa)
		yacht = false,
		style = City.DefaultStyle(), -- néons, klaxon, plaque, coque du yacht, déco de la villa, peintures spéciales
	}
end

local function goodNumber(v: any): boolean
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local function nonNegative(v: any): number
	return if goodNumber(v) and v > 0 then math.floor(v) else 0
end

-- Répare / complète data.city (anciens profils, valeurs abîmées). Renvoie la table propre.
function City.Sanitize(city)
	local clean = City.Default()
	if type(city) ~= "table" then
		return clean
	end
	if type(city.cars) == "table" then
		for id, owned in city.cars do
			if owned == true and carById[id] then
				clean.cars[id] = true
			end
		end
	end
	if type(city.car) == "string" and clean.cars[city.car] then
		clean.car = city.car
	end
	local style = type(city.style) == "table" and city.style or {}
	if type(style.owned) == "table" then
		for key, owned in style.owned do
			if owned == true and type(key) == "string" then
				local category, id = string.match(key, "^(%a+):(%a+)$")
				local valid = if category == "paint" then City.GetPaint(id) ~= nil
					elseif category == "villa" then City.GetDecor(id) ~= nil
					else City.GetStyle(category, id) ~= nil
				if valid then
					clean.style.owned[key] = true
				end
			end
		end
	end
	for category, list in City.STYLE do
		local item = City.GetStyle(category, style[category])
		if item and (item.id == list[1].id or clean.style.owned[City.StyleKey(category, item.id)]) then
			clean.style[category] = item.id
		end
	end
	if type(style.villa) == "table" then
		for id, shown in style.villa do
			if shown == true and clean.style.owned[City.StyleKey("villa", id)] then
				clean.style.villa[id] = true
			end
		end
	end
	local paint = City.GetPaint(city.paint)
	if paint and (not (paint.price or paint.robux) or clean.style.owned[City.StyleKey("paint", paint.id)]) then
		clean.paint = city.paint
	end
	local bank = type(city.bank) == "table" and city.bank or {}
	clean.bank.loan = nonNegative(bank.loan)
	clean.bank.invest = nonNegative(bank.invest)
	clean.bank.investAt = nonNegative(bank.investAt)
	clean.hotelAt = nonNegative(city.hotelAt)
	if type(city.rimsOwned) == "table" then
		for id, owned in city.rimsOwned do
			if owned == true and City.GetRims(id) then
				clean.rimsOwned[id] = true
			end
		end
	end
	if City.GetRims(city.rims) and clean.rimsOwned[city.rims] then
		clean.rims = city.rims
	end
	clean.turbo = math.min(nonNegative(city.turbo), #City.TURBO)
	clean.fuelUntil = nonNegative(city.fuelUntil)
	clean.villa = math.min(nonNegative(city.villa), #City.VILLA_LEVELS)
	clean.yacht = city.yacht == true
	return clean
end

return City
