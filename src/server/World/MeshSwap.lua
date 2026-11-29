--!strict
--[[
	MeshSwap — remplace l'architecture en Parts du centre-ville par les modèles
	Blender quand ils sont chargés (Models.ASSET_IDS.CityBuildings / CityCars).

	Un bâtiment construit en Parts porte les attributs MeshKey (clé du modèle,
	ex. « CityBank »), MeshFrame (repère au sol, façade vers -Z) et parfois
	MeshStretch (étirement, pour les tours). Quand le modèle est prêt :
	  - le modèle Blender est posé dans un sous-modèle « Mesh » ;
	  - les Parts d'architecture qui servent de murs restent, mais invisibles
	    (collisions inchangées : on entre toujours par la porte) ;
	  - les petites Parts décoratives sans collision sont supprimées ;
	  - tout ce qui sert au jeu reste visible : guichets, enseignes et
	    publicités (textes traduits), voitures, mobilier, terrasses, stores.
	Sans modèle chargé, rien ne change.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local MeshKit = require(Shared:WaitForChild("MeshKit"))
local CarModels = require(Shared:WaitForChild("CarModels"))

local MeshSwap = {}

-- Pièces gardées visibles (le modèle Blender ne les contient pas).
MeshSwap.KEEP = {
	Counter = true,
	ShowroomFloor = true,
	Lot = true,
	Bollard = true,
	Desk = true,
	DeskTop = true,
	Turntable = true,
	TurntableTrim = true,
	DropOff = true,
	RedCarpet = true,
	Reception = true,
	ReceptionTop = true,
	Teller = true,
	Vault = true,
	Awning = true,
	TableTop = true,
	TableLeg = true,
	ParasolPole = true,
	Parasol = true,
	MatchScreen = true,
	AdBoard = true,
	AdGlow = true,
	Box = true,
	Planter = true,
	Shrub = true,
	Island = true,
	IslandCurb = true,
	Uplight = true,
}

-- Apparence des pièces Blender des bâtiments (nom de l'objet Blender).
local GOLD = Color3.fromRGB(212, 175, 55)
MeshSwap.LOOK = {
	Glass = { Color3.fromRGB(46, 62, 76), Enum.Material.Glass, 0.25, 0.1 },
	Frame = { Color3.fromRGB(30, 30, 34), Enum.Material.Metal, 0.05 },
	Gold = { GOLD, Enum.Material.Metal, 0.15 },
	Stone = { Color3.fromRGB(222, 216, 204), Enum.Material.Limestone, 0 },
	Marble = { Color3.fromRGB(236, 232, 222), Enum.Material.Marble, 0 },
	Concrete = { Color3.fromRGB(58, 60, 66), Enum.Material.Concrete, 0 },
	Granite = { Color3.fromRGB(34, 35, 39), Enum.Material.Granite, 0 },
	Light = { Color3.fromRGB(255, 226, 170), Enum.Material.Neon, 0 },
	White = { Color3.fromRGB(244, 244, 240), Enum.Material.SmoothPlastic, 0 },
	Black = { Color3.fromRGB(24, 24, 26), Enum.Material.SmoothPlastic, 0 },
	Wood = { Color3.fromRGB(96, 64, 42), Enum.Material.Wood, 0 },
	Green = { Color3.fromRGB(70, 110, 52), Enum.Material.Grass, 0 },
}

local function keep(p: BasePart): boolean
	return MeshSwap.KEEP[p.Name] == true
		or p:FindFirstChildWhichIsA("SurfaceGui") ~= nil
		or p:FindFirstChildWhichIsA("ProximityPrompt") ~= nil
end

-- Applique le modèle Blender à un bâtiment (attributs MeshKey/MeshFrame). true si fait.
function MeshSwap.Building(model: Instance): boolean
	if model:GetAttribute("Mesh") then
		return false
	end
	local key = model:GetAttribute("MeshKey")
	local frame = model:GetAttribute("MeshFrame")
	if type(key) ~= "string" or typeof(frame) ~= "CFrame" then
		return false
	end
	local template = MeshKit.Template(key)
	if not template then
		return false
	end
	local stretch = model:GetAttribute("MeshStretch")
	local holder = Instance.new("Model")
	holder.Name = "Mesh"
	local placed = MeshKit.Fit(template, holder, frame, if typeof(stretch) == "Vector3" then stretch else nil)
	if not placed or #placed == 0 then
		holder:Destroy()
		return false
	end
	for _, p in placed do
		local look = MeshSwap.LOOK[p.Name]
		if look then
			p.Color = look[1]
			p.Material = look[2]
			p.Reflectance = look[3]
			p.Transparency = look[4] or 0
		end
		p.CastShadow = p.Material ~= Enum.Material.Glass and p.Material ~= Enum.Material.Neon
	end
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") and not keep(p) then
			if p.CanCollide then
				-- Mur invisible : on garde la collision (portes comprises).
				p.Transparency = 1
				p.CastShadow = false
				p:SetAttribute("Detail", nil)
				for _, d in p:GetChildren() do
					if d:IsA("Decal") or d:IsA("Texture") then
						d:Destroy()
					end
				end
			else
				-- Les lumières suivent le modèle : on les garde sur une ancre invisible.
				local light = p:FindFirstChildWhichIsA("Light")
				if light then
					p.Transparency = 1
					p.CastShadow = false
					p:SetAttribute("Detail", nil)
				else
					p:Destroy()
				end
			end
		end
	end
	holder.Parent = model
	model:SetAttribute("Mesh", true)
	return true
end

-- Parcourt `root` : bâtiments (MeshKey) et voitures garées (Shape, ancrées).
-- Renvoie le nombre de bâtiments et de voitures transformés.
function MeshSwap.ApplyAll(root: Instance?): (number, number)
	local buildings, cars = 0, 0
	if not root then
		return 0, 0
	end
	for _, d in root:GetDescendants() do
		if d:IsA("Model") then
			if d:GetAttribute("MeshKey") ~= nil then
				if MeshSwap.Building(d) then
					buildings += 1
				end
			elseif d:GetAttribute("Shape") ~= nil and d.PrimaryPart and d.PrimaryPart.Anchored then
				if CarModels.ApplyMesh(d) then
					cars += 1
				end
			end
		end
	end
	return buildings, cars
end

return MeshSwap
