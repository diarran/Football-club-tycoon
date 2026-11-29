--[[
	CityService
	Centre-ville : concessionnaire (acheter, choisir, peindre sa voiture),
	voiture à conduire, banque (prêt et placement), hôtel du club (mise au vert),
	déplacement rapide entre la ville et son club.

	Le client envoie seulement : RequestCity(action, ...) avec
	  "buyCar", carId        acheter une voiture (prix et division lus dans City.lua)
	  "selectCar", carId     choisir la voiture à sortir (déjà achetée)
	  "paint", paintId       peinture de la voiture
	  "spawnCar"             sortir sa voiture à côté de soi ("despawnCar" pour la ranger)
	  "loan" / "repay"       emprunter le maximum de sa division / rembourser ce qu'on peut
	  "invest" / "withdraw"  placer un quart du plafond / tout retirer (intérêts après 4 h)
	  "hotel"                mise au vert : toute l'équipe retrouve son énergie
	  "goto", "city"|"club"|"villa"  aller en ville / revenir à son club / à sa villa
	Quartiers :
	  "villa"                acheter la villa du président, puis l'agrandir (3 niveaux)
	  "yacht"                acheter le yacht du club (marina)
	  "rims", rimsId         jantes de toutes ses voitures (achetées une fois)
	  "turbo"                turbo niveau suivant (+8 % de vitesse max par niveau)
	  "fuel"                 plein de super : +10 % de vitesse pendant 10 minutes
	Style (purement visuel, City.STYLE / City.VILLA_DECOR) :
	  "style", "cat:id"      néons, klaxon, plaque, coque du yacht, déco de la villa,
	                         peintures spéciales (achetés une fois en FC Coins)
	  "horn"                 coup de klaxon (au volant de sa voiture)
	Le serveur vérifie tout et débite une seule fois.

	Voiture : un Model par joueur dans Workspace.PlayerCars, physique simple et
	robuste (LinearVelocity dans le plan + AlignOrientation). Le conducteur reçoit
	la propriété réseau : c'est son client (CarController) qui pilote, comme
	dans tous les jeux de voiture Roblox. Seul le propriétaire peut conduire.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Campus = require(Shared.Campus)
local CarModels = require(Shared.CarModels)
local City = require(Shared.City)
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local Net = require(Shared.Net)
local PlayerConfig = require(Shared.PlayerConfig)
local ClubIdentity = require(Shared.ClubIdentity)

local PlayerDataService = require(script.Parent.PlayerDataService)
local EconomyService = require(script.Parent.EconomyService)
local ClubService = require(script.Parent.ClubService)

-- Constructeur des villas et yachts (dossier World), chargé dans Init comme WorldBuilder.
local CityProperties = nil

local CityService = {}

local cars = {} -- [Player] = { model, seat, chassis, idleSince }
local lastSpawn = setmetatable({}, { __mode = "k" }) -- [Player] = os.clock()
local lookKeys = setmetatable({}, { __mode = "k" }) -- [Player] = couleurs + nom + niveaux de la villa et du yacht construits

local function T(player, key, params)
	return Locale.TP(player, key, params)
end

local function cityOf(player: Player)
	local data = PlayerDataService.GetData(player)
	if not data then
		return nil, nil
	end
	data.city = City.Sanitize(data.city)
	return data, data.city
end

-- « 12 000 FC » : montants lisibles dans les messages.
local function fc(amount: number): string
	local text = string.format("%.0f", math.floor(amount))
	return (text:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")) .. " FC"
end

local function carLabel(player: Player, id: string): string
	return T(player, "city.car." .. id)
end

local function notEnough(player: Player)
	return false, T(player, "error.notEnoughCoins", { currency = Config.CURRENCY_NAME })
end

-- Couleur principale du club (identité choisie, palette achetée ou couleurs de l'emplacement).
local function clubColor(player: Player, data): Color3
	return ClubIdentity.Resolve(data, ClubService.GetSlot(player) or 1).primary
end

-- Couleur de peinture : « club » = couleur principale du club.
local function paintColor(player: Player, data): Color3
	local paint = City.GetPaint(data.city.paint)
	if paint and paint.color then
		return paint.color
	end
	return clubColor(player, data)
end

-- Couleur des jantes : « club » = couleur secondaire du club.
local function rimsColor(player: Player, data): Color3
	local rims = City.GetRims(data.city.rims) or City.GetRims(City.DEFAULT_RIMS)
	if rims and rims.color then
		return rims.color
	end
	return ClubIdentity.Resolve(data, ClubService.GetSlot(player) or 1).secondary
end

local function fueled(city): boolean
	return city.fuelUntil > os.time()
end

-- Texte des plaques : nom du club (déjà filtré par Roblox ou tiré de la liste), en majuscules.
local function plateLabel(data): string
	local name = tostring(data.club and data.club.name or "FC")
	name = string.upper(name)
	if #name > 12 then
		name = string.sub(name, 1, 12)
	end
	return name
end

-- Apparence complète de la voiture du joueur (CarModels.ApplyStyle).
local function carLook(player: Player, data)
	local city = data.city
	local style = city.style
	local identity = ClubIdentity.Resolve(data, ClubService.GetSlot(player) or 1)
	local paint = City.GetPaint(city.paint)
	local neon = City.GetStyle("neon", style.neon)
	local plate = City.GetStyle("plate", style.plate) or City.STYLE.plate[1]
	return {
		color = if paint and paint.color then paint.color else identity.primary,
		material = paint and paint.material,
		reflectance = paint and paint.reflectance,
		rims = rimsColor(player, data),
		neon = if neon and neon.club then identity.primary elseif neon then neon.color else nil,
		plateBack = if plate.club then identity.primary else plate.back,
		plateText = if plate.club then identity.secondary else plate.text,
		plateLabel = plateLabel(data),
	}
end

--------------------------------------------------------------------------------
-- Voiture à conduire
--------------------------------------------------------------------------------

local function carsFolder(): Instance
	local folder = Workspace:FindFirstChild("PlayerCars")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "PlayerCars"
		folder.Parent = Workspace
	end
	return folder
end

function CityService.DespawnCar(player: Player)
	local entry = cars[player]
	cars[player] = nil
	if entry and entry.model then
		entry.model:Destroy()
	end
end

function CityService.GetCar(player: Player)
	local entry = cars[player]
	return entry and entry.model or nil
end

-- Voiture sortie du joueur : { model, seat, chassis, velocity, align } (RaceService).
function CityService.GetCarEntry(player: Player)
	return cars[player]
end

local function weld(chassis: BasePart, part: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = chassis
	w.Part1 = part
	w.Parent = chassis
end

-- Groupes de collision des voitures des joueurs. Pendant une course, les voitures
-- des pilotes (RACE_GROUP) traversent celles des autres joueurs (CAR_GROUP) :
-- une voiture garée sur la grille ou au milieu du circuit ne bloque personne.
-- Les pilotes se touchent entre eux et touchent toujours la route et le décor.
CityService.CAR_GROUP = "PlayerCars"
CityService.RACE_GROUP = "RaceCars"

local function setCarGroup(model: Instance, group: string)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			pcall(function()
				d.CollisionGroup = group
			end)
		end
	end
	model:SetAttribute("CarGroup", group)
end

local function registerCarGroups()
	pcall(function()
		local PhysicsService = game:GetService("PhysicsService")
		for _, group in { CityService.CAR_GROUP, CityService.RACE_GROUP } do
			if not PhysicsService:IsCollisionGroupRegistered(group) then
				PhysicsService:RegisterCollisionGroup(group)
			end
		end
		PhysicsService:CollisionGroupSetCollidable(CityService.CAR_GROUP, CityService.RACE_GROUP, false)
	end)
end

local function setOwner(part: BasePart, owner: Player?)
	pcall(function()
		part:SetNetworkOwner(owner)
	end)
end

-- Rend le modèle conduisible : roues porteuses invisibles, siège, contraintes.
local function makeDrivable(player: Player, model: Model, def)
	local chassis = model.PrimaryPart :: BasePart
	local dims = CarModels.Dimensions(def.shape)
	local base = chassis.CFrame * CFrame.new(0, -(CarModels.WHEEL / 2 + 0.1 + dims.body / 2), 0)
	local axle = dims.length / 2 - 1.8
	-- Deux essieux ronds et invisibles : ils roulent sur les trottoirs sans accrocher.
	for _, sz in { -1, 1 } do
		local a = Instance.new("Part")
		a.Name = "Axle"
		a.Shape = Enum.PartType.Cylinder
		a.Size = Vector3.new(dims.width - 0.4, CarModels.WHEEL, CarModels.WHEEL)
		a.CFrame = base * CFrame.new(0, CarModels.WHEEL / 2, sz * axle)
		a.Transparency = 1
		a.CanCollide = true
		a.Anchored = true
		if PhysicalProperties then
			a.CustomPhysicalProperties = PhysicalProperties.new(0.8, 0.05, 0, 100, 1)
		end
		a.Parent = model
	end
	local seat = Instance.new("VehicleSeat")
	seat.Name = "DriverSeat"
	seat.Size = Vector3.new(2, 0.6, 2)
	seat.CFrame = base * CFrame.new(-dims.width / 4, CarModels.WHEEL / 2 + 0.4 + dims.body * 0.6, dims.cabin[3])
	seat.Transparency = 1
	seat.CanCollide = false
	seat.Anchored = true
	seat.MaxSpeed = 0
	seat.Torque = 0
	seat.HeadsUpDisplay = false
	seat.Parent = model

	local attachment = Instance.new("Attachment")
	attachment.Name = "Drive"
	attachment.Parent = chassis
	local velocity = Instance.new("LinearVelocity")
	velocity.Name = "DriveVelocity"
	velocity.Attachment0 = attachment
	velocity.RelativeTo = Enum.ActuatorRelativeTo.World
	velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	velocity.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	velocity.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	velocity.PlaneVelocity = Vector2.new(0, 0)
	velocity.MaxForce = 80000
	velocity.Parent = chassis
	local align = Instance.new("AlignOrientation")
	align.Name = "DriveAlign"
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.MaxTorque = 1e7
	align.Responsiveness = 30
	local look = chassis.CFrame.LookVector
	align.CFrame = CFrame.lookAt(Vector3.zero, Vector3.new(look.X, 0, look.Z).Unit)
	align.Parent = chassis

	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d ~= chassis then
				weld(chassis, d)
				d.Massless = d.Name ~= "Axle"
			end
			d.Anchored = false
			-- Téléphone : pas de contacts à calculer (sauf le siège, qui en a besoin
			-- pour s'asseoir) et pas d'ombre pour les petites pièces.
			if not d:IsA("VehicleSeat") then
				d.CanTouch = false
			end
			if math.max(d.Size.X, d.Size.Y, d.Size.Z) < 1.5 then
				d.CastShadow = false
			end
		end
	end
	chassis.CanCollide = false
	-- Chargement progressif du décor : la voiture arrive ou part d'un bloc, jamais à moitié.
	pcall(function()
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)

	model:SetAttribute("OwnerId", player.UserId)
	model:SetAttribute("CarId", def.id)
	model:SetAttribute("MaxSpeed", def.speed)
	model:SetAttribute("Accel", def.accel)
	model:SetAttribute("Turn", def.turn)
	setCarGroup(model, CityService.CAR_GROUP)
	return seat, chassis, velocity, align
end

-- Courses (RaceService) : voiture posée sur la grille et bloquée pendant le
-- compte à rebours. Le serveur reprend la main sur la physique le temps du
-- placement (pas de faux départ possible), puis la rend au pilote au départ.
function CityService.RaceHold(player: Player, cf: CFrame)
	local entry = cars[player]
	if not entry then
		return
	end
	entry.model:SetAttribute("RaceFrozen", true)
	setCarGroup(entry.model, CityService.RACE_GROUP)
	setOwner(entry.chassis, nil)
	entry.velocity.PlaneVelocity = Vector2.new(0, 0)
	local look = cf.LookVector
	entry.align.CFrame = CFrame.lookAt(Vector3.zero, Vector3.new(look.X, 0, look.Z).Unit)
	-- `cf` = centre de la voiture au sol ; le pivot du modèle est le châssis.
	local dims = CarModels.Dimensions(entry.model:GetAttribute("Shape") or "sedan")
	entry.model:PivotTo(cf * CFrame.new(0, CarModels.WHEEL / 2 + 0.1 + dims.body / 2, 0))
	pcall(function()
		player:RequestStreamAroundAsync(cf.Position, 5)
	end)
end

function CityService.RaceRelease(player: Player)
	local entry = cars[player]
	if not entry then
		return
	end
	entry.model:SetAttribute("RaceFrozen", nil)
	local character = player.Character
	local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
	if humanoid and entry.seat.Occupant == humanoid then
		setOwner(entry.chassis, player)
	end
end

-- Fin de course pour ce pilote (arrivée, abandon, course finie) : sa voiture
-- redevient une voiture normale (collisions avec les autres joueurs).
function CityService.RaceEnd(player: Player)
	local entry = cars[player]
	if entry and entry.model then
		setCarGroup(entry.model, CityService.CAR_GROUP)
	end
	CityService.RaceRelease(player)
end

-- Pendant une course, pas d'autre voiture ni de téléportation (branché par RaceService).
local busyCheck = nil
function CityService.SetBusyCheck(fn)
	busyCheck = fn
end
-- Action réussie (« Nouveautés » : aller en ville, sortir sa voiture…).
local actionListeners = {}
function CityService.OnAction(fn)
	table.insert(actionListeners, fn)
end
local BUSY_ACTIONS = { spawnCar = true, despawnCar = true, ["goto"] = true, selectCar = true }

local function onOccupantChanged(player: Player, entry)
	local seat, chassis = entry.seat, entry.chassis
	local humanoid = seat.Occupant
	if humanoid then
		local character = humanoid.Parent
		if character ~= player.Character then
			-- Seul le propriétaire conduit sa voiture.
			humanoid.Sit = false
			humanoid.Jump = true
			return
		end
		entry.idleSince = nil
		setOwner(chassis, player)
	else
		entry.idleSince = os.clock()
		setOwner(chassis, nil)
		-- Voiture garée : on la freine et on garde son cap actuel.
		entry.velocity.PlaneVelocity = Vector2.new(0, 0)
		local look = chassis.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude > 0.01 then
			entry.align.CFrame = CFrame.lookAt(Vector3.zero, flat.Unit)
		end
	end
end

function CityService.TrySpawnCar(player: Player): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local now = os.clock()
	if lastSpawn[player] and now - lastSpawn[player] < City.CAR_SPAWN_COOLDOWN then
		return false, T(player, "city.error.tooFast")
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then
		return false, T(player, "city.error.noCharacter")
	end
	local def = City.GetCar(city.car) or City.GetCar(City.DEFAULT_CAR)
	lastSpawn[player] = now
	CityService.DespawnCar(player)

	-- À droite du joueur, posée au sol, dans le même sens que lui.
	local rootCF: CFrame = root.CFrame
	local look = rootCF.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 then
		flat = Vector3.new(0, 0, -1)
	end
	flat = flat.Unit
	local right = Vector3.new(-flat.Z, 0, flat.X)
	local groundY = math.max(0.2, rootCF.Position.Y - 3)
	local pos = Vector3.new(rootCF.Position.X, groundY + 0.3, rootCF.Position.Z) + right * 9
	local cf = CFrame.lookAt(pos, pos + flat)

	local model = CarModels.Build(def.shape, paintColor(player, data), cf, "Car_" .. player.UserId, true)
	CarModels.ApplyStyle(model, carLook(player, data))
	local seat, chassis, velocity, align = makeDrivable(player, model, def)
	model:SetAttribute("MaxSpeed", City.CarSpeed(def, city.turbo, fueled(city)))
	model.Parent = carsFolder()
	setOwner(chassis, nil)
	local entry = { model = model, seat = seat, chassis = chassis, velocity = velocity, align = align, idleSince = os.clock() }
	cars[player] = entry
	local signal = seat:GetPropertyChangedSignal("Occupant")
	if signal then
		signal:Connect(function()
			if cars[player] == entry then
				onOccupantChanged(player, entry)
			end
		end)
	end
	return true, T(player, "city.carSpawned", { car = carLabel(player, def.id) })
end

-- Repeint la voiture déjà sortie (sans la reconstruire) et met à jour sa vitesse max.
local function repaint(player: Player, data)
	local model = CityService.GetCar(player)
	if not model then
		return
	end
	CarModels.ApplyStyle(model, carLook(player, data))
	-- Néons, plaques… ajoutés : même groupe de collision que le reste de la voiture.
	setCarGroup(model, model:GetAttribute("CarGroup") or CityService.CAR_GROUP)
	local def = City.GetCar(model:GetAttribute("CarId"))
	if def then
		model:SetAttribute("MaxSpeed", City.CarSpeed(def, data.city.turbo, fueled(data.city)))
	end
end

--------------------------------------------------------------------------------
-- Concessionnaire
--------------------------------------------------------------------------------

function CityService.TryBuyCar(player: Player, id): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local def = City.GetCar(id)
	if not def then
		return false, T(player, "city.error.unknownCar")
	end
	if city.cars[def.id] then
		return false, T(player, "city.error.alreadyOwned")
	end
	if not Campus.DivisionAllows(data.club.division, def.division) then
		return false, T(player, "city.error.division", { division = def.division })
	end
	if not EconomyService.TrySpend(player, def.price, "city:car:" .. def.id) then
		return notEnough(player)
	end
	city.cars[def.id] = true
	city.car = def.id
	return true, T(player, "city.carBought", { car = carLabel(player, def.id) })
end

function CityService.TrySelectCar(player: Player, id): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local def = City.GetCar(id)
	if not def or not city.cars[def.id] then
		return false, T(player, "city.error.notOwned")
	end
	city.car = def.id
	return true, T(player, "city.carSelected", { car = carLabel(player, def.id) })
end

function CityService.TryPaint(player: Player, id): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local paint = City.GetPaint(id)
	if not paint then
		return false, T(player, "city.error.unknownPaint")
	end
	local key = City.StyleKey("paint", paint.id)
	if (paint.price or paint.robux) and not city.style.owned[key] then
		if paint.robux then
			-- Exclusif Robux : seulement par MonetizationService (reçu Roblox).
			return false, T(player, "city.error.robuxOnly")
		end
		if paint.division and not Campus.DivisionAllows(data.club.division, paint.division) then
			return false, T(player, "city.error.division", { division = paint.division })
		end
		if not EconomyService.TrySpend(player, paint.price, "city:paint:" .. paint.id) then
			return notEnough(player)
		end
		city.style.owned[key] = true
	end
	city.paint = id
	repaint(player, data)
	return true, T(player, "city.painted", { paint = T(player, "city.paint." .. id) })
end

--------------------------------------------------------------------------------
-- Banque
--------------------------------------------------------------------------------

-- Code admin (mode illimité) : rien n'est débité et le vrai solde revient à la
-- fin. Un prêt, un remboursement ou un placement fait pendant ce mode créerait
-- ou effacerait de l'argent réel : la banque est fermée.
local function adminBlocked(player: Player, data): (boolean, string?)
	if data.admin and data.admin.unlimited then
		return true, T(player, "city.error.adminBank")
	end
	return false, nil
end

function CityService.TryLoan(player: Player): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local blocked, why = adminBlocked(player, data)
	if blocked then
		return false, why :: string
	end
	if city.bank.loan > 0 then
		return false, T(player, "city.error.loanOpen")
	end
	local amount = City.LoanMax(data.club.division)
	local due = City.LoanDue(amount)
	city.bank.loan = due
	EconomyService.Add(player, amount, "city:loan")
	return true, T(player, "city.loanTaken", { amount = fc(amount), due = fc(due) })
end

function CityService.TryRepay(player: Player): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local blocked, why = adminBlocked(player, data)
	if blocked then
		return false, why :: string
	end
	local loan = city.bank.loan
	if loan <= 0 then
		return false, T(player, "city.error.noLoan")
	end
	local amount = math.min(loan, math.floor(data.coins))
	if amount <= 0 or not EconomyService.TrySpend(player, amount, "city:repay") then
		return notEnough(player)
	end
	city.bank.loan = loan - amount
	if city.bank.loan <= 0 then
		return true, T(player, "city.loanCleared")
	end
	return true, T(player, "city.loanRepaid", { amount = fc(amount), left = fc(city.bank.loan) })
end

-- Après un match : une part du gain rembourse le prêt en cours. Renvoie la somme prélevée.
function CityService.RepayFromMatch(player: Player, data, reward: number): number
	if type(data) ~= "table" then
		return 0
	end
	data.city = City.Sanitize(data.city)
	local loan = data.city.bank.loan
	if loan <= 0 or type(reward) ~= "number" or reward <= 0 or (data.admin and data.admin.unlimited) then
		return 0
	end
	local cut = math.min(loan, math.floor(reward * City.LOAN_REPAY_SHARE))
	if cut <= 0 or not EconomyService.TrySpend(player, cut, "city:repay:match") then
		return 0
	end
	data.city.bank.loan = loan - cut
	if data.city.bank.loan <= 0 then
		Net.FireClient("Notify", player, T(player, "city.loanCleared"), "success")
	end
	return cut
end

function CityService.TryInvest(player: Player): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local blocked, why = adminBlocked(player, data)
	if blocked then
		return false, why :: string
	end
	local cap = City.InvestMax(data.club.division)
	local room = cap - city.bank.invest
	if room <= 0 then
		return false, T(player, "city.error.investFull", { max = fc(cap) })
	end
	local amount = math.min(room, math.ceil(cap / City.INVEST_STEPS))
	if not EconomyService.TrySpend(player, amount, "city:invest") then
		return notEnough(player)
	end
	city.bank.invest += amount
	city.bank.investAt = os.time()
	return true, T(player, "city.invested", { amount = fc(amount), total = fc(city.bank.invest) })
end

function CityService.TryWithdraw(player: Player): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local blocked, why = adminBlocked(player, data)
	if blocked then
		return false, why :: string
	end
	if city.bank.invest <= 0 then
		return false, T(player, "city.error.noInvest")
	end
	local value = City.InvestValue(city.bank, os.time())
	local interest = value - city.bank.invest
	city.bank.invest = 0
	city.bank.investAt = 0
	EconomyService.Add(player, value, "city:withdraw")
	if interest > 0 then
		return true, T(player, "city.withdrawnInterest", { amount = fc(value), interest = fc(interest) })
	end
	return true, T(player, "city.withdrawn", { amount = fc(value) })
end

--------------------------------------------------------------------------------
-- Hôtel du club
--------------------------------------------------------------------------------

function CityService.TryHotel(player: Player): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local now = os.time()
	local wait = City.HOTEL_COOLDOWN - (now - city.hotelAt)
	if city.hotelAt > 0 and wait > 0 then
		return false, T(player, "city.error.hotelCooldown", { minutes = math.ceil(wait / 60) })
	end
	local tired = false
	for _, footballer in data.squad or {} do
		if (footballer.energy or 0) < PlayerConfig.MAX_ENERGY then
			tired = true
		end
	end
	if not tired then
		return false, T(player, "city.error.hotelRested")
	end
	local price = City.HotelPrice(data.club.division)
	if not EconomyService.TrySpend(player, price, "city:hotel") then
		return notEnough(player)
	end
	for _, footballer in data.squad do
		footballer.energy = PlayerConfig.MAX_ENERGY
	end
	city.hotelAt = now
	return true, T(player, "city.hotelDone")
end

--------------------------------------------------------------------------------
-- Déplacements rapides
--------------------------------------------------------------------------------

function CityService.TryGoto(player: Player, target): (boolean, string)
	local character = player.Character
	if not character or not character:FindFirstChild("HumanoidRootPart") then
		return false, T(player, "city.error.noCharacter")
	end
	local humanoid = character:FindFirstChildWhichIsA("Humanoid")
	if humanoid and humanoid.SeatPart then
		return false, T(player, "city.error.driving")
	end
	if target == "city" then
		local arrival = City.ToWorld(City.ARRIVAL)
		-- Chargement progressif : le centre-ville arrive avant le joueur.
		pcall(function()
			player:RequestStreamAroundAsync(arrival, 5)
		end)
		character:PivotTo(CFrame.new(arrival) * CFrame.Angles(0, math.rad(-90), 0))
		return true, T(player, "city.arrived")
	elseif target == "club" then
		ClubService.TeleportToPlot(player)
		return true, T(player, "city.backHome")
	elseif target == "villa" then
		local data = PlayerDataService.GetData(player)
		local slot = ClubService.GetSlot(player)
		local lot = slot and City.VILLA_LOTS[slot]
		if not data or not lot or City.Sanitize(data.city).villa < 1 then
			return false, T(player, "city.error.noVilla")
		end
		-- Devant la maison, dans l'allée.
		local pos = City.ToWorld(Vector3.new(lot.x + lot.size / 2 - 10, City.HILL.height + 3, lot.z + lot.size / 2 - 4))
		-- Chargement progressif : le décor autour de la villa arrive avant le joueur.
		pcall(function()
			player:RequestStreamAroundAsync(pos, 5)
		end)
		character:PivotTo(CFrame.lookAt(pos, pos - Vector3.new(0, 0, 1)))
		return true, T(player, "city.villa.welcome")
	end
	return false, T(player, "city.error.unknownAction")
end

--------------------------------------------------------------------------------
-- Quartiers : villa, yacht, garage tuning, station-service
--------------------------------------------------------------------------------

local function removeProperty(name: string)
	local existing = Workspace:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end
end

local function colorKey(c: Color3): string
	return string.format("%d,%d,%d", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end

-- Décorations de la villa affichées, dans l'ordre du catalogue.
function CityService.VillaDecorList(city): { string }
	local list = {}
	for _, decor in City.VILLA_DECOR do
		if city.style.villa[decor.id] then
			table.insert(list, decor.id)
		end
	end
	return list
end

-- Ce qui se voit sur la villa et le yacht : emplacement, couleurs, nom, niveaux.
local function lookKey(slot: number, data, city): string
	local identity = ClubIdentity.Resolve(data, slot)
	return table.concat({
		tostring(slot),
		colorKey(identity.primary),
		colorKey(identity.secondary),
		tostring(data.club and data.club.name),
		tostring(city.villa),
		tostring(city.yacht),
		tostring(city.style.yacht),
		table.concat(CityService.VillaDecorList(city), ","),
	}, "|")
end

-- (Re)construit la villa et le yacht du club du joueur à son emplacement.
function CityService.RefreshProperties(player: Player)
	local slot = ClubService.GetSlot(player)
	local data = PlayerDataService.GetData(player)
	if not slot or not data or not CityProperties then
		return
	end
	local city = City.Sanitize(data.city)
	local identity = ClubIdentity.Resolve(data, slot)
	local name = data.club and data.club.name
	lookKeys[player] = lookKey(slot, data, city)
	removeProperty(CityProperties.VillaName(slot))
	removeProperty(CityProperties.YachtName(slot))
	if city.villa > 0 then
		CityProperties.BuildVilla(Workspace, slot, city.villa, identity.primary, identity.secondary, name, CityService.VillaDecorList(city))
	end
	if city.yacht then
		CityProperties.BuildYacht(Workspace, slot, identity.primary, identity.secondary, name, City.GetStyle("yacht", city.style.yacht))
	end
end

-- Terrain reconstruit (couleurs, motif, nom du club…) : la voiture sortie est
-- repeinte, et la villa et le yacht ne sont reconstruits que si leurs couleurs
-- ou le nom du club ont vraiment changé (pas à chaque amélioration du stade).
function CityService.OnPlotRefreshed(player: Player)
	local data = PlayerDataService.GetData(player)
	local slot = ClubService.GetSlot(player)
	if not data or not slot then
		return
	end
	data.city = City.Sanitize(data.city)
	repaint(player, data)
	if not CityProperties or (data.city.villa < 1 and not data.city.yacht) then
		return
	end
	if lookKeys[player] ~= lookKey(slot, data, data.city) then
		CityService.RefreshProperties(player)
	end
end

function CityService.OnPlayerReady(player: Player)
	CityService.RefreshProperties(player)
end

function CityService.TryVilla(player: Player): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local nextLevel = city.villa + 1
	local def = City.VILLA_LEVELS[nextLevel]
	if not def then
		return false, T(player, "city.error.villaMax")
	end
	if not Campus.DivisionAllows(data.club.division, def.division) then
		return false, T(player, "city.error.division", { division = def.division })
	end
	if not EconomyService.TrySpend(player, def.price, "city:villa:" .. nextLevel) then
		return notEnough(player)
	end
	city.villa = nextLevel
	CityService.RefreshProperties(player)
	return true, T(player, if nextLevel == 1 then "city.villaBought" else "city.villaUpgraded", { level = nextLevel })
end

function CityService.TryYacht(player: Player): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	if city.yacht then
		return false, T(player, "city.error.alreadyOwned")
	end
	if not Campus.DivisionAllows(data.club.division, City.YACHT_DIVISION) then
		return false, T(player, "city.error.division", { division = City.YACHT_DIVISION })
	end
	if not EconomyService.TrySpend(player, City.YACHT_PRICE, "city:yacht") then
		return notEnough(player)
	end
	city.yacht = true
	CityService.RefreshProperties(player)
	return true, T(player, "city.yachtBought")
end

function CityService.TryRims(player: Player, id): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local rims = City.GetRims(id)
	if not rims then
		return false, T(player, "city.error.unknownRims")
	end
	if not city.rimsOwned[rims.id] then
		if not EconomyService.TrySpend(player, rims.price, "city:rims:" .. rims.id) then
			return notEnough(player)
		end
		city.rimsOwned[rims.id] = true
	end
	city.rims = rims.id
	repaint(player, data)
	return true, T(player, "city.rimsDone", { rims = T(player, "city.rims." .. rims.id) })
end

function CityService.TryTurbo(player: Player): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local nextLevel = city.turbo + 1
	local def = City.TURBO[nextLevel]
	if not def then
		return false, T(player, "city.error.turboMax")
	end
	if not EconomyService.TrySpend(player, def.price, "city:turbo:" .. nextLevel) then
		return notEnough(player)
	end
	city.turbo = nextLevel
	repaint(player, data)
	return true, T(player, "city.turboDone", { level = nextLevel, percent = math.floor(City.TURBO_BONUS * 100 * nextLevel + 0.5) })
end

function CityService.TryFuel(player: Player): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	if fueled(city) then
		return false, T(player, "city.error.fuelFull", { minutes = math.ceil((city.fuelUntil - os.time()) / 60) })
	end
	if not EconomyService.TrySpend(player, City.FUEL_PRICE, "city:fuel") then
		return notEnough(player)
	end
	city.fuelUntil = os.time() + City.FUEL_SECONDS
	repaint(player, data)
	return true, T(player, "city.fuelDone", { minutes = City.FUEL_SECONDS // 60 })
end

--------------------------------------------------------------------------------
-- Style : néons, klaxon, plaques, coque du yacht, décorations de la villa
-- (purement visuel : rien ne change la vitesse, ni en ville ni en course)
--------------------------------------------------------------------------------

local lastHorn = setmetatable({}, { __mode = "k" }) -- [Player] = os.clock()

local function styleName(player: Player, category: string, id: string): string
	return T(player, "city.style." .. category .. "." .. id)
end

-- arg = « catégorie:id » (« neon:blue », « villa:helipad », « paint:pearl »).
-- Achète une fois (FC Coins), puis porte le choix ; pour la villa, un objet déjà
-- acheté est masqué / remontré gratuitement.
function CityService.TryStyle(player: Player, arg): (boolean, string)
	local data, city = cityOf(player)
	if not data then
		return false, T(player, "error.profileNotLoaded")
	end
	local category, id
	if type(arg) == "string" then
		category, id = string.match(arg, "^(%a+):(%a+)$")
	end
	if category == "paint" then
		return CityService.TryPaint(player, id)
	end
	local style = city.style
	if category == "villa" then
		local decor = City.GetDecor(id)
		if not decor then
			return false, T(player, "city.error.unknownStyle")
		end
		local key = City.StyleKey("villa", decor.id)
		if style.owned[key] then
			style.villa[decor.id] = if style.villa[decor.id] then nil else true
			CityService.RefreshProperties(player)
			return true, T(player, if style.villa[decor.id] then "city.style.shown" else "city.style.hidden", { name = styleName(player, "villa", decor.id) })
		end
		if city.villa < decor.villa then
			return false, T(player, "city.error.needVilla", { level = decor.villa })
		end
		if not EconomyService.TrySpend(player, decor.price, "city:style:" .. key) then
			return notEnough(player)
		end
		style.owned[key] = true
		style.villa[decor.id] = true
		CityService.RefreshProperties(player)
		return true, T(player, "city.style.bought", { name = styleName(player, "villa", decor.id) })
	end
	local item = City.GetStyle(category, id)
	if not item then
		return false, T(player, "city.error.unknownStyle")
	end
	local key = City.StyleKey(category, item.id)
	local free = item.price <= 0
	if not free and not style.owned[key] then
		if category == "yacht" and not city.yacht then
			return false, T(player, "city.error.needYacht")
		end
		if item.division and not Campus.DivisionAllows(data.club.division, item.division) then
			return false, T(player, "city.error.division", { division = item.division })
		end
		if not EconomyService.TrySpend(player, item.price, "city:style:" .. key) then
			return notEnough(player)
		end
		style.owned[key] = true
	end
	style[category] = item.id
	if category == "yacht" then
		CityService.RefreshProperties(player)
	else
		repaint(player, data)
	end
	return true, T(player, "city.style.equipped", { name = styleName(player, category, item.id) })
end

-- Objet exclusif payé en Robux (« paint:aurora ») : ajouté et porté, sans débit.
-- Appelé seulement par MonetizationService après un reçu Roblox. Aucun yield.
function CityService.GrantStyle(player: Player, key: string): boolean
	local data, city = cityOf(player)
	if not data or type(key) ~= "string" then
		return false
	end
	local category, id = string.match(key, "^(%a+):(%a+)$")
	if category ~= "paint" then
		return false
	end
	local paint = City.GetPaint(id)
	if not paint or not paint.robux then
		return false
	end
	city.style.owned[key] = true
	city.paint = paint.id
	repaint(player, data)
	PlayerDataService.MarkChanged(player)
	return true
end

-- Le joueur possède-t-il déjà cet objet de style ? (MonetizationService)
function CityService.OwnsStyle(player: Player, key: string): boolean
	local data, city = cityOf(player)
	return data ~= nil and city.style.owned[key] == true
end

-- Coup de klaxon : seulement au volant de SA voiture, avec un petit délai.
-- Tous les clients proches jouent le son (CarController).
function CityService.TryHorn(player: Player): (boolean, string?)
	local data, city = cityOf(player)
	local entry = cars[player]
	if not data or not entry then
		return false, nil
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
	if not humanoid or entry.seat.Occupant ~= humanoid then
		return false, nil
	end
	local now = os.clock()
	if lastHorn[player] and now - lastHorn[player] < City.HORN_COOLDOWN then
		return false, nil
	end
	lastHorn[player] = now
	Net.FireAllClients("CarHorn", entry.model, city.style.horn)
	return true, nil
end

--------------------------------------------------------------------------------
-- Point d'entrée, instantané, boucle d'entretien
--------------------------------------------------------------------------------

local ACTIONS = {
	buyCar = CityService.TryBuyCar,
	selectCar = CityService.TrySelectCar,
	paint = CityService.TryPaint,
	spawnCar = CityService.TrySpawnCar,
	despawnCar = function(player)
		if not cars[player] then
			return false, T(player, "city.error.noCar")
		end
		CityService.DespawnCar(player)
		return true, T(player, "city.carParked")
	end,
	loan = CityService.TryLoan,
	repay = CityService.TryRepay,
	invest = CityService.TryInvest,
	withdraw = CityService.TryWithdraw,
	hotel = CityService.TryHotel,
	["goto"] = CityService.TryGoto,
	villa = CityService.TryVilla,
	yacht = CityService.TryYacht,
	rims = CityService.TryRims,
	turbo = CityService.TryTurbo,
	fuel = CityService.TryFuel,
	style = CityService.TryStyle,
}

function CityService.Handle(player: Player, action, ...): (boolean, string)
	local fn = type(action) == "string" and ACTIONS[action]
	if not fn then
		return false, T(player, "city.error.unknownAction")
	end
	if BUSY_ACTIONS[action] and busyCheck and busyCheck(player) then
		return false, T(player, "race.error.busy")
	end
	local ok, message = fn(player, ...)
	if ok then
		for _, listener in actionListeners do
			pcall(listener, player, action, ...)
		end
	end
	return ok, message
end

function CityService.Snapshot(player: Player, data)
	local city = City.Sanitize(data.city)
	local now = os.time()
	local division = data.club and data.club.division
	local hotelWait = if city.hotelAt > 0 then math.max(0, City.HOTEL_COOLDOWN - (now - city.hotelAt)) else 0
	local investWait = if city.bank.invest > 0 then math.max(0, City.INVEST_SECONDS - (now - city.bank.investAt)) else 0
	local club = clubColor(player, data)
	return {
		clubColor = { club.R, club.G, club.B }, -- pastille « couleur du club » du concessionnaire
		cars = table.clone(city.cars),
		car = city.car,
		paint = city.paint,
		loan = city.bank.loan,
		loanMax = City.LoanMax(division),
		invest = city.bank.invest,
		investValue = City.InvestValue(city.bank, now),
		investMax = City.InvestMax(division),
		investReadyIn = investWait,
		hotelPrice = City.HotelPrice(division),
		hotelReadyIn = hotelWait,
		carOut = cars[player] ~= nil,
		rims = city.rims,
		rimsOwned = table.clone(city.rimsOwned),
		turbo = city.turbo,
		fuelLeft = math.max(0, city.fuelUntil - now),
		villa = city.villa,
		yacht = city.yacht,
		style = {
			owned = table.clone(city.style.owned),
			neon = city.style.neon,
			horn = city.style.horn,
			plate = city.style.plate,
			yacht = city.style.yacht,
			villa = table.clone(city.style.villa),
		},
	}
end

function CityService.OnPlayerLeaving(player: Player)
	CityService.DespawnCar(player)
	lastSpawn[player] = nil
	lastHorn[player] = nil
	lookKeys[player] = nil
	local slot = ClubService.GetSlot(player)
	if slot and CityProperties then
		removeProperty(CityProperties.VillaName(slot))
		removeProperty(CityProperties.YachtName(slot))
	end
end

-- Voitures abandonnées (trop longtemps sans conducteur) ou tombées : rangées.
function CityService.Cleanup()
	local now = os.clock()
	for player, entry in cars do
		local model = entry.model
		local fell = entry.chassis and entry.chassis.Parent and entry.chassis.CFrame.Position.Y < -40
		local idle = entry.idleSince and now - entry.idleSince > City.CAR_IDLE_DESPAWN
		if not model.Parent or fell or idle or player.Parent ~= Players then
			CityService.DespawnCar(player)
			if player.Parent == Players then
				PlayerDataService.MarkChanged(player)
			end
		else
			-- Plein de super terminé : la vitesse max redescend.
			local data = PlayerDataService.GetData(player)
			local def = City.GetCar(model:GetAttribute("CarId"))
			if data and def then
				local city = City.Sanitize(data.city)
				model:SetAttribute("MaxSpeed", City.CarSpeed(def, city.turbo, fueled(city)))
			end
		end
	end
end

function CityService.Init()
	registerCarGroups()
	local world = script.Parent.Parent:FindFirstChild("World")
	local module = world and world:FindFirstChild("CityProperties")
	if module then
		local ok, result = pcall(require, module)
		if ok then
			CityProperties = result
		else
			warn("[City] Impossible de charger CityProperties : " .. tostring(result))
		end
	end
	PlayerDataService.AddSnapshotField("city", CityService.Snapshot)
	ClubService.OnPlotRefreshed(CityService.OnPlotRefreshed)
	Net.Handle("RequestCity", function(player, action, a)
		if action == "horn" then
			-- Pas de notification ni d'instantané : le klaxon est un simple effet.
			CityService.TryHorn(player)
			return
		end
		local ok, message = CityService.Handle(player, action, a)
		Net.FireClient("Notify", player, message, if ok then "success" else "error")
		if ok then
			-- Même sortir sa voiture change l'instantané (carOut) : on le renvoie.
			PlayerDataService.MarkChanged(player)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(10)
			local ok, err = pcall(CityService.Cleanup)
			if not ok then
				warn("[City] " .. tostring(err))
			end
		end
	end)
end

return CityService
