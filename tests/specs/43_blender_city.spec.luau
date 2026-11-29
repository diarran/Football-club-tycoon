-- Modèles Blender des voitures et du centre-ville : rien ne change tant qu'aucun
-- numéro n'est collé ; quand un lot est chargé (pièces « Pièce@Clé » + repères),
-- les voitures et les bâtiments prennent les MeshParts détaillées au bon endroit,
-- quels que soient l'échelle et les axes de l'Importateur 3D, sans casser la
-- peinture, les guichets, les enseignes ni les collisions.
local S = H.boot(MODULES)
local Models = mock.run(MODULES.Models)
local MeshKit = mock.run(MODULES.MeshKit)
local ModelLoader = mock.run(MODULES.ModelLoader)
local MeshSwap = mock.run(MODULES.MeshSwap)
local CarModels = mock.run(MODULES.CarModels)
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local city = workspace:FindFirstChild("City")

local function near(a, b, eps): boolean
	return math.abs(a.X - b.X) < (eps or 0.01) and math.abs(a.Y - b.Y) < (eps or 0.01) and math.abs(a.Z - b.Z) < (eps or 0.01)
end

local function find(root, name)
	for _, d in root:GetDescendants() do
		if d.Name == name then
			return d
		end
	end
	return nil
end

local function piece(parent, name: string, pos: Vector3, size: Vector3)
	local p = Instance.new("MeshPart")
	p.Name = name
	p.CFrame = CFrame.new(pos)
	p.Size = size
	p.Parent = parent
	return p
end

-- Lot « importé » : origine `o`, avant `front`, droite `right`, échelle `k` (studs Roblox par stud Blender).
local function addModel(root, key: string, o: Vector3, front: Vector3, right: Vector3, k: number, pieces)
	piece(root, "MarkO@" .. key, o, Vector3.one * 0.2)
	piece(root, "MarkF@" .. key, o + front * 10 * k, Vector3.one * 0.2)
	piece(root, "MarkR@" .. key, o + right * 10 * k, Vector3.one * 0.2)
	local up = Vector3.new(0, 1, 0)
	for _, def in pieces do
		-- def = { nom, position locale (droite, haut, arrière), taille }
		local local_ = def[2]
		local pos = o + (right * local_.X + up * local_.Y - front * local_.Z) * k
		piece(root, def[1] .. "@" .. key, pos, def[3] * k)
	end
end

H.test("sans numéro : voitures et bâtiments en Parts, aucun modèle chargé", function()
	H.eq(Models.Id("CityCars"), nil, "numéro des voitures vide")
	H.eq(Models.Id("CityBuildings"), nil, "numéro du centre-ville vide")
	H.ok(Models.BUNDLES.CityCars and Models.BUNDLES.CityBuildings, "lots déclarés")
	H.eq(ReplicatedStorage:FindFirstChild(MeshKit.FOLDER), nil, "pas de dossier BlenderModels")
	local car = CarModels.Build("sedan", Color3.new(1, 0, 0), CFrame.new(), "Test")
	H.eq(car:GetAttribute("Mesh"), nil, "voiture en Parts")
	H.ok(car:FindFirstChild("Body"):IsA("Part"), "caisse en Part")
	local bank = find(city, "Bank")
	H.ok(bank and bank:GetAttribute("MeshKey") == "CityBank", "banque prête pour son modèle")
	H.eq(bank:FindFirstChild("Mesh"), nil, "banque en Parts")
	local ball = find(city, "GiantBall")
	H.eq(ball:GetAttribute("MeshKey"), "CityBall", "ballon prêt pour son modèle")
	local towers = 0
	for _, d in city:GetDescendants() do
		if d.Name == "Tower" and d:GetAttribute("MeshKey") then
			towers += 1
			local st = d:GetAttribute("MeshStretch")
			H.ok(st and st.X > 0.8 and st.X < 1.25 and st.Y > 0.8 and st.Y < 1.25, "tour étirée de moins de 25 %")
		end
	end
	H.eq(towers, 7, "7 tours")
	H.eq(#H.errors, 0, "aucune erreur")
end)

-- Voitures : échelle 0,5 et avant tourné vers +X, comme un import aux axes différents.
local cars = Instance.new("Model")
cars.Name = "voitures"
for i, shape in { "hatch", "sedan", "coupe", "suv", "sport", "super" } do
	addModel(cars, "Car_" .. shape, Vector3.new(100, 0, i * 20), Vector3.new(1, 0, 0), Vector3.new(0, 0, 1), 0.5, {
		{ "Body", Vector3.new(0, 2, -1), Vector3.new(4, 1.5, 9) },
		{ "Cabin", Vector3.new(0, 3.5, 0), Vector3.new(3.5, 1.2, 4) },
		{ "Wheel", Vector3.new(0, 1, 0), Vector3.new(4, 2, 7) },
		{ "Rim", Vector3.new(0, 1, 0), Vector3.new(4.2, 1.4, 7) },
	})
end
-- Groupe sans repères : ignoré.
piece(cars, "Body@Car_broken", Vector3.new(0, 0, 0), Vector3.one)

H.test("lot de voitures : rangé par clé, repères obligatoires", function()
	local n = ModelLoader.Unpack(cars)
	H.eq(n, 6, "6 voitures rangées")
	local folder = ReplicatedStorage:FindFirstChild(MeshKit.FOLDER)
	H.ok(folder and folder:FindFirstChild("Car_sedan"), "Car_sedan prêt")
	H.eq(folder:FindFirstChild("Car_broken"), nil, "groupe sans repères ignoré")
	local t = MeshKit.Template("Car_sedan")
	H.ok(t:FindFirstChild("Body") and t:FindFirstChild("MarkO"), "pièces renommées sans « @clé »")
	local frame, scale = MeshKit.Frame(t)
	H.ok(frame ~= nil and math.abs(scale - 2) < 1e-6, "échelle retrouvée (x2)")
	H.eq(select(1, MeshKit.SplitName("Body@Car_sedan.001")), "Body", "suffixe de l'importateur enlevé (pièce)")
	H.eq(select(2, MeshKit.SplitName("Body@Car_sedan.001")), "Car_sedan", "suffixe de l'importateur enlevé (clé)")
end)

H.test("voiture Blender : bonne place, bonne taille, peinture et jantes réglables", function()
	local cf = CFrame.new(10, 0, 20) * CFrame.Angles(0, math.rad(90), 0)
	local car = CarModels.Build("sedan", Color3.new(0, 0, 1), cf, "Test", true)
	H.eq(car:GetAttribute("Mesh"), true, "modèle Blender appliqué")
	local body = car:FindFirstChild("Body")
	H.ok(body and body:IsA("MeshPart"), "caisse = MeshPart")
	H.ok(near(body.CFrame.Position, (cf * CFrame.new(0, 2, -1)).Position), "caisse à sa place (avant = -Z)")
	H.ok(math.abs(body.Size.X + body.Size.Y + body.Size.Z - (4 + 1.5 + 9)) < 1e-6, "taille remise à l'échelle")
	H.eq(body.Color.B, 1, "couleur d'origine gardée")
	H.ok(car:FindFirstChild("Chassis") and car.PrimaryPart == car:FindFirstChild("Chassis"), "châssis invisible gardé")
	H.ok(car:FindFirstChild("Underglow") and car:FindFirstChild("PlateBack"), "néons et plaques gardés")
	H.eq(car:FindFirstChild("Roof"), nil, "toit en Part retiré")
	local partsBodies = 0
	for _, p in car:GetChildren() do
		if p.Name == "Body" then
			partsBodies += 1
		end
	end
	H.eq(partsBodies, 1, "une seule caisse")
	for _, p in car:GetChildren() do
		if p:IsA("MeshPart") then
			H.eq(p.CanCollide, false, "pièce Blender sans collision : " .. p.Name)
		end
	end
	CarModels.ApplyStyle(car, { color = Color3.new(1, 0, 0), rims = Color3.new(0, 1, 0), neon = Color3.new(1, 1, 0) })
	H.eq(body.Color.R, 1, "peinture appliquée à la caisse Blender")
	H.eq(car:FindFirstChild("Rim").Color.G, 1, "jantes repeintes")
	H.eq(car:FindFirstChild("Underglow").Transparency, 0, "néons allumés")
	H.eq(CarModels.ApplyMesh(car), false, "pas appliqué deux fois")
	H.eq(#H.errors, 0, "aucune erreur")
end)

H.test("voiture du joueur sortie avec le modèle Blender, pilotable", function()
	local City = mock.run(MODULES.City)
	local p = H.join(1, "Pilote")
	local character = Instance.new("Model")
	character.Name = p.Name
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.CFrame = CFrame.new(0, 3, 0)
	root.Parent = character
	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.Parent = character
	character.PivotTo = function(self, cf)
		root.CFrame = cf
	end
	character.Parent = workspace
	p.Character = character
	H.advance(City.CAR_SPAWN_COOLDOWN + 1)
	H.fire(p, "RequestCity", "spawnCar")
	local car = workspace.PlayerCars:FindFirstChild("Car_" .. p.UserId)
	H.ok(car ~= nil, "voiture sortie")
	H.eq(car:GetAttribute("Mesh"), true, "modèle Blender")
	H.ok(car:FindFirstChild("DriverSeat") ~= nil, "siège conducteur")
	H.eq(car.PrimaryPart.Anchored, false, "voiture libre (physique)")
	H.eq(car:FindFirstChild("Body").Anchored, false, "caisse Blender soudée au châssis")
	H.eq(#H.errors, 0, "aucune erreur")
end)

H.test("centre-ville : modèles appliqués, guichets, enseignes et collisions gardés", function()
	local lot = Instance.new("Model")
	-- Banque importée sans rotation ni changement d'échelle, à l'écart.
	addModel(lot, "CityBank", Vector3.new(0, 0, -500), Vector3.new(0, 0, -1), Vector3.new(1, 0, 0), 1, {
		{ "Stone", Vector3.new(0, 9, 0), Vector3.new(60, 18, 44) },
		{ "Glass", Vector3.new(0, 6, -22), Vector3.new(20, 8, 0.4) },
	})
	addModel(lot, "CityBall", Vector3.new(0, 0, -800), Vector3.new(0, 0, -1), Vector3.new(1, 0, 0), 1, {
		{ "White", Vector3.new(0, 16, 0), Vector3.new(22, 22, 22) },
	})
	H.eq(ModelLoader.Unpack(lot), 2, "2 modèles rangés")
	local buildings, carsDone = MeshSwap.ApplyAll(city)
	H.ok(buildings >= 2, "banque et ballon habillés")
	H.ok(carsDone >= 1, "voitures de la vitrine habillées")
	local bank = find(city, "Bank")
	local mesh = bank:FindFirstChild("Mesh")
	H.ok(mesh and mesh:FindFirstChild("Glass"), "modèle posé dans la banque")
	local frame = bank:GetAttribute("MeshFrame")
	H.ok(near(mesh:FindFirstChild("Glass").CFrame.Position, (frame * CFrame.new(0, 6, -22)).Position), "façade au bon endroit")
	H.eq(mesh:FindFirstChild("Glass").Material, Enum.Material.Glass, "matière du verre")
	local counter = bank:FindFirstChild("Counter")
	H.ok(counter and counter:FindFirstChildWhichIsA("ProximityPrompt"), "guichet de la banque gardé")
	local wall = bank:FindFirstChild("WallBack")
	H.ok(wall and wall.Transparency == 1 and wall.CanCollide, "mur gardé comme collision invisible")
	H.ok(bank:FindFirstChild("BankName") and bank:FindFirstChild("BankName").Transparency ~= 1, "nom de la banque visible")
	local column = bank:FindFirstChild("Column")
	H.ok(column == nil or column.Transparency == 1, "colonnes en Parts remplacées")
	H.eq(MeshSwap.Building(bank), false, "pas appliqué deux fois")
	-- Les bâtiments sans modèle restent en Parts.
	local hotel = find(city, "Hotel")
	H.eq(hotel:FindFirstChild("Mesh"), nil, "hôtel inchangé sans modèle")
	H.ok(hotel:FindFirstChild("Tower").Transparency ~= 1, "tour de l'hôtel visible")
	local ball = find(city, "GiantBall")
	H.ok(ball:FindFirstChild("Mesh") and ball:FindFirstChild("Island"), "ballon habillé, îlot gardé")
	local dealer = find(city, "Dealer")
	local meshCars = 0
	for _, d in dealer:GetChildren() do
		if d.Name == "DisplayCar" and d:GetAttribute("Mesh") then
			meshCars += 1
		end
	end
	H.eq(meshCars, 6, "6 voitures de la vitrine en modèle Blender")
	H.eq(#H.errors, 0, "aucune erreur")
end)
