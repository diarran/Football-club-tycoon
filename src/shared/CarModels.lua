--!strict
--[[
	CarModels — silhouettes 3D des voitures (partagé : le serveur s'en sert pour
	les voitures des joueurs et la vitrine du concessionnaire, le client pour la
	circulation des PNJ).

	CarModels.Build(shape, color, cframe) renvoie un Model ANCRÉ :
	  - « Chassis » = PrimaryPart invisible (boîte de la caisse), au ras des roues ;
	  - caisse peinte, habitacle vitré, toit, 4 roues, phares, feux arrière,
	    aileron pour les sportives. 9 à 12 Parts seulement (budget téléphone).
	L'avant de la voiture est côté -Z (comme LookVector). `cframe` = centre au sol.

	Modèles Blender (GUIDE_MODELES_3D.md) : si « Car_<forme> » est chargé
	(ReplicatedStorage.BlenderModels), CarModels.ApplyMesh remplace la caisse,
	les vitres, les roues, les jantes et les feux par les MeshParts détaillées,
	avec les mêmes noms (Body, Cabin, Wheel, Rim…) : peinture, jantes, néons et
	plaques continuent de marcher. Sinon on garde la version en Parts.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MeshKit = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MeshKit"))

local CarModels = {}

local GLASS = Color3.fromRGB(28, 34, 42)
local TIRE = Color3.fromRGB(22, 22, 24)
local RIM = Color3.fromRGB(190, 192, 198)
local HEAD = Color3.fromRGB(255, 244, 214)
local TAIL = Color3.fromRGB(200, 20, 24)
local GOLD = Color3.fromRGB(212, 175, 55)

-- length (Z), width (X), body = hauteur de caisse, cabin = { longueur, hauteur, décalage avant/arrière }
CarModels.SHAPES = {
	hatch = { length = 9, width = 4.6, body = 1.6, cabin = { 4.8, 1.5, 0.8 } },
	sedan = { length = 11, width = 4.8, body = 1.5, cabin = { 5.2, 1.4, 0.4 } },
	coupe = { length = 10.5, width = 4.8, body = 1.4, cabin = { 4.2, 1.2, 0.6 } },
	suv = { length = 11.5, width = 5.2, body = 2.1, cabin = { 6.4, 1.8, 0.8 } },
	sport = { length = 11, width = 5, body = 1.2, cabin = { 3.8, 1.05, 0.6 }, spoiler = true },
	super = { length = 11.5, width = 5.2, body = 1.1, cabin = { 3.4, 0.95, 0.4 }, spoiler = true, stripe = true },
}

CarModels.WHEEL = 2 -- diamètre des roues

local function part(model: Model, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, opts: { [string]: any }?): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if opts then
		for key, value in opts do
			(p :: any)[key] = value
		end
	end
	p.Parent = model
	return p
end

function CarModels.Dimensions(shape: string)
	return CarModels.SHAPES[shape] or CarModels.SHAPES.sedan
end

-- Construit la voiture (Model ancré, sans collision) centrée au sol en `cframe`.
-- styled = true (voitures des joueurs) : ajoute les néons et les plaques (CarModels.ApplyStyle).
function CarModels.Build(shape: string, color: Color3, cframe: CFrame, name: string?, styled: boolean?): Model
	local s = CarModels.Dimensions(shape)
	local model = Instance.new("Model")
	model.Name = name or "Car"
	model:SetAttribute("Shape", shape)
	local wheelR = CarModels.WHEEL / 2
	local bodyBottom = wheelR + 0.1
	local bodyY = bodyBottom + s.body / 2

	local chassis = part(model, "Chassis", Vector3.new(s.width, s.body, s.length), cframe * CFrame.new(0, bodyY, 0), color, Enum.Material.SmoothPlastic, {
		Transparency = 1,
		CastShadow = false,
	})
	model.PrimaryPart = chassis

	part(model, "Body", Vector3.new(s.width, s.body, s.length), cframe * CFrame.new(0, bodyY, 0), color, Enum.Material.SmoothPlastic, {
		Reflectance = 0.08,
	})
	local cabinLen, cabinH, cabinShift = s.cabin[1], s.cabin[2], s.cabin[3]
	local cabinY = bodyBottom + s.body + cabinH / 2
	part(model, "Cabin", Vector3.new(s.width - 0.5, cabinH, cabinLen), cframe * CFrame.new(0, cabinY, cabinShift), GLASS, Enum.Material.Glass, {
		Transparency = 0.15,
		Reflectance = 0.25,
		CastShadow = false,
	})
	part(model, "Roof", Vector3.new(s.width - 0.7, 0.2, cabinLen - 0.8), cframe * CFrame.new(0, cabinY + cabinH / 2 + 0.1, cabinShift), color, Enum.Material.SmoothPlastic)

	local axle = s.length / 2 - 1.8
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local wheel = part(
				model,
				"Wheel",
				Vector3.new(0.8, CarModels.WHEEL, CarModels.WHEEL),
				cframe * CFrame.new(sx * (s.width / 2 - 0.3), wheelR, sz * axle),
				TIRE,
				Enum.Material.Rubber,
				{ Shape = Enum.PartType.Cylinder }
			)
			wheel:SetAttribute("Detail", true)
			wheel.CastShadow = false
		end
	end
	local front = -s.length / 2 - 0.05
	part(model, "Headlights", Vector3.new(s.width - 1, 0.35, 0.1), cframe * CFrame.new(0, bodyY + s.body * 0.15, front), HEAD, Enum.Material.Neon, { CastShadow = false })
	part(model, "Taillights", Vector3.new(s.width - 1, 0.3, 0.1), cframe * CFrame.new(0, bodyY + s.body * 0.15, -front), TAIL, Enum.Material.Neon, { CastShadow = false })
	if s.spoiler then
		local spoiler = part(model, "Spoiler", Vector3.new(s.width - 0.6, 0.15, 1.1), cframe * CFrame.new(0, bodyBottom + s.body + 0.6, s.length / 2 - 0.7), TIRE, Enum.Material.Metal)
		spoiler:SetAttribute("Detail", true)
	end
	if s.stripe then
		local stripe = part(model, "Stripe", Vector3.new(0.8, 0.05, s.length - 0.4), cframe * CFrame.new(0, bodyBottom + s.body + 0.02, 0), GOLD, Enum.Material.Metal)
		stripe:SetAttribute("Detail", true)
	end
	-- Jantes sur les 4 roues (couleur choisie au garage tuning ; petites pièces = détail).
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local rim = part(model, "Rim", Vector3.new(0.1, 1.2, 1.2), cframe * CFrame.new(sx * (s.width / 2 + 0.12), wheelR, sz * axle), RIM, Enum.Material.Metal, {
				Shape = Enum.PartType.Cylinder,
				CastShadow = false,
			})
			rim:SetAttribute("Detail", true)
		end
	end
	if styled then
		-- Néons sous la caisse : une seule Part, invisible tant qu'aucun néon n'est choisi.
		part(model, "Underglow", Vector3.new(s.width - 0.6, 0.12, s.length - 1.6), cframe * CFrame.new(0, bodyBottom - 0.08, 0), TIRE, Enum.Material.Neon, {
			Transparency = 1,
			CastShadow = false,
		})
		-- Plaques avant et arrière, avec le nom du club (petites pièces = détail).
		for _, side in { { "PlateFront", front - 0.02, Enum.NormalId.Front }, { "PlateBack", -front + 0.02, Enum.NormalId.Back } } do
			local plate = part(model, side[1], Vector3.new(2.4, 0.6, 0.08), cframe * CFrame.new(0, bodyBottom + 0.45, side[2]), Color3.fromRGB(240, 240, 236), Enum.Material.SmoothPlastic, {
				CastShadow = false,
			})
			plate:SetAttribute("Detail", true)
			local gui = Instance.new("SurfaceGui")
			gui.Name = "PlateGui"
			gui.Face = side[3]
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 40
			gui.Parent = plate
			local text = Instance.new("TextLabel")
			text.Name = "Text"
			text.Size = UDim2.fromScale(1, 1)
			text.BackgroundTransparency = 1
			text.Font = Enum.Font.GothamBold
			text.TextScaled = true
			text.TextColor3 = Color3.fromRGB(25, 25, 30)
			text.Text = ""
			text.Parent = gui
		end
	end
	CarModels.ApplyMesh(model)
	return model
end

-- Apparence des pièces Blender (nom de l'objet Blender → couleur, matière).
local MESH_LOOK = {
	Cabin = { color = GLASS, material = Enum.Material.Glass, transparency = 0.2, reflectance = 0.3 },
	Wheel = { color = TIRE, material = Enum.Material.Rubber },
	Rim = { color = RIM, material = Enum.Material.Metal },
	Headlights = { color = HEAD, material = Enum.Material.Neon },
	Taillights = { color = TAIL, material = Enum.Material.Neon },
	Trim = { color = Color3.fromRGB(26, 26, 29), material = Enum.Material.SmoothPlastic },
	Chrome = { color = Color3.fromRGB(205, 208, 214), material = Enum.Material.Metal, reflectance = 0.35, detail = true },
	Interior = { color = Color3.fromRGB(34, 31, 31), material = Enum.Material.Fabric, detail = true },
	Accent = { color = GOLD, material = Enum.Material.Metal, detail = true },
}
-- Pièces en Parts remplacées par le modèle Blender (le reste est gardé :
-- châssis invisible, néons, plaques).
local REPLACED = { Body = true, Cabin = true, Roof = true, Wheel = true, Rim = true, Headlights = true, Taillights = true, Spoiler = true, Stripe = true }

-- Remplace la silhouette en Parts par le modèle Blender « Car_<forme> » s'il est
-- chargé. Sans effet sinon, ou si c'est déjà fait. Renvoie true si appliqué.
function CarModels.ApplyMesh(model: Model): boolean
	if model:GetAttribute("Mesh") then
		return false
	end
	local shape = model:GetAttribute("Shape")
	local template = MeshKit.Template("Car_" .. tostring(shape))
	local chassis = model.PrimaryPart
	if not template or not chassis then
		return false
	end
	local s = CarModels.Dimensions(shape)
	local body = model:FindFirstChild("Body")
	local color = if body and body:IsA("BasePart") then body.Color else Color3.new(1, 1, 1)
	-- Origin du modèle = centre au sol, sous le châssis.
	local ground = chassis.CFrame * CFrame.new(0, -(CarModels.WHEEL / 2 + 0.1 + s.body / 2), 0)
	local placed = MeshKit.Fit(template, model, ground)
	if not placed or #placed == 0 then
		return false
	end
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") and REPLACED[p.Name] and not p:GetAttribute("Mesh") then
			p:Destroy()
		end
	end
	for _, p in placed do
		local look = MESH_LOOK[p.Name]
		if p.Name == "Body" then
			p.Color = color
			p.Material = Enum.Material.SmoothPlastic
			p.Reflectance = 0.08
		elseif look then
			p.Color = look.color
			p.Material = look.material
			p.Reflectance = look.reflectance or 0
			p.Transparency = look.transparency or 0
			if look.detail then
				p:SetAttribute("Detail", true)
			end
		end
		p.CastShadow = p.Name == "Body"
	end
	model:SetAttribute("Mesh", true)
	return true
end

-- Applique le style d'une voiture de joueur (peinture, jantes, néons, plaques).
-- look = { color, material?, reflectance?, rims?, neon? (Color3 ou nil),
--          plateBack?, plateText?, plateLabel? }. Ne crée ni ne détruit de Part :
-- on peut l'appeler sur une voiture déjà sortie (pièces soudées au châssis).
function CarModels.ApplyStyle(model: Model, look)
	local material = look.material and (Enum.Material :: any)[look.material] or Enum.Material.SmoothPlastic
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") then
			if p.Name == "Body" or p.Name == "Roof" then
				p.Color = look.color
				p.Material = material
				p.Reflectance = look.reflectance or (if p.Name == "Body" then 0.08 else 0)
			elseif p.Name == "Rim" and look.rims then
				p.Color = look.rims
			elseif p.Name == "Underglow" then
				if look.neon then
					p.Color = look.neon
					p.Transparency = 0
				else
					p.Transparency = 1
				end
			elseif p.Name == "PlateFront" or p.Name == "PlateBack" then
				p.Color = look.plateBack or Color3.fromRGB(240, 240, 236)
				local gui = p:FindFirstChild("PlateGui")
				local text = gui and gui:FindFirstChild("Text")
				if text then
					text.Text = look.plateLabel or ""
					text.TextColor3 = look.plateText or Color3.fromRGB(25, 25, 30)
				end
			end
		end
	end
end

return CarModels
