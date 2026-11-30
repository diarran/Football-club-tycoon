--!strict
--[[
	ModelLoader — charge une fois les modèles Blender publiés sur Roblox
	(numéros dans Shared/Models.lua) et les garde en mémoire.

	Le chargement (InsertService:LoadAsset) attend le réseau : il est lancé en
	arrière-plan au démarrage (Preload) et la construction du monde ne l'attend
	jamais. ModelLoader.Place renvoie nil tant que le modèle n'est pas prêt ou
	si le numéro est vide : l'appelant construit alors sa version en Parts.

	Les « lots » (Models.BUNDLES : toutes les voitures, tout le centre-ville)
	contiennent plusieurs modèles dont les pièces s'appellent « Pièce@Clé » :
	ils sont rangés dans ReplicatedStorage.BlenderModels.<Clé> (voir MeshKit),
	visibles aussi par les clients.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Models = require(Shared:WaitForChild("Models"))
local MeshKit = require(Shared:WaitForChild("MeshKit"))

local ModelLoader = {}

local cache: { [string]: Model } = {}

local function folder(): Folder
	local f = ReplicatedStorage:FindFirstChild(MeshKit.FOLDER)
	if not f then
		f = Instance.new("Folder")
		f.Name = MeshKit.FOLDER
		f.Parent = ReplicatedStorage
	end
	return f :: Folder
end

-- Range les pièces « Pièce@Clé » d'un lot dans BlenderModels.<Clé>. Renvoie le nombre de modèles.
function ModelLoader.Unpack(root: Instance): number
	local count = 0
	for key, parts in MeshKit.Group(root) do
		local model = Instance.new("Model")
		model.Name = key
		for _, p in parts do
			local piece = MeshKit.SplitName(p.Name)
			p.Name = piece or p.Name
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.Parent = model
		end
		if model:FindFirstChild("MarkO") then
			local old = folder():FindFirstChild(key)
			if old then
				old:Destroy()
			end
			model.Parent = folder()
			count += 1
		else
			warn(("[ModelLoader] %s : repères MarkO/MarkF/MarkR absents, modèle ignoré"):format(key))
			model:Destroy()
		end
	end
	return count
end

local function load(key: string, onReady: ((string) -> ())?)
	local id = Models.Id(key)
	if not id then
		return
	end
	local ok, result = pcall(function()
		return game:GetService("InsertService"):LoadAsset(id)
	end)
	if not ok or typeof(result) ~= "Instance" then
		warn(("[ModelLoader] Modèle %s (%d) introuvable : version en blocs gardée (%s)"):format(key, id, tostring(result)))
		return
	end
	for _, d in result:GetDescendants() do
		if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("ModuleScript") then
			d:Destroy() -- sécurité : jamais de code venu d'un modèle
		end
	end
	if Models.BUNDLES[key] then
		local count = ModelLoader.Unpack(result)
		result:Destroy()
		if count > 0 and onReady then
			onReady(key)
		end
		return
	end
	local model = result:FindFirstChildWhichIsA("Model") or result
	if model:IsA("Model") then
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
			elseif d:IsA("Script") or d:IsA("LocalScript") then
				d:Destroy() -- sécurité : jamais de code venu d'un modèle
			end
		end
		model.Parent = nil
		cache[key] = model
		if onReady then
			onReady(key)
		end
	end
end

-- Lance le chargement de tous les modèles renseignés, sans attendre.
-- `onReady(clé)` est appelé après chaque modèle chargé (pour reconstruire les terrains).
function ModelLoader.Preload(onReady: ((string) -> ())?)
	for key in Models.ASSET_IDS do
		if Models.Id(key) then
			task.spawn(load, key, onReady)
		end
	end
end

function ModelLoader.IsReady(key: string): boolean
	return cache[key] ~= nil
end

-- Habillage des modèles Blender : le nom de chaque MeshPart finit par son matériau
-- (« Siege_Verre », « Stade_Nord_Accent »…). On applique le matériau Roblox et les
-- couleurs du club (Accent / Siege = couleur principale, Siege2 = couleur secondaire).
type Finish = { material: Enum.Material, color: Color3?, transparency: number?, reflectance: number?, shadow: boolean? }
local FINISH: { [string]: Finish } = {
	Noir = { material = Enum.Material.Metal, color = Color3.fromRGB(22, 22, 25) },
	Pierre = { material = Enum.Material.Slate, color = Color3.fromRGB(42, 41, 40) },
	Or = { material = Enum.Material.Metal, color = Color3.fromRGB(212, 168, 76) },
	Accent = { material = Enum.Material.Metal },
	Verre = { material = Enum.Material.Glass, color = Color3.fromRGB(70, 88, 100), transparency = 0.35, reflectance = 0.2, shadow = false },
	Beton = { material = Enum.Material.Concrete, color = Color3.fromRGB(150, 148, 143) },
	Metal = { material = Enum.Material.DiamondPlate, color = Color3.fromRGB(165, 167, 172) },
	Toit = { material = Enum.Material.Metal, color = Color3.fromRGB(70, 73, 78) },
	Interieur = { material = Enum.Material.SmoothPlastic, color = Color3.fromRGB(205, 196, 182) },
	Lumiere = { material = Enum.Material.Neon, color = Color3.fromRGB(255, 226, 180), shadow = false },
	Siege = { material = Enum.Material.SmoothPlastic },
	Siege2 = { material = Enum.Material.SmoothPlastic },
	Bois = { material = Enum.Material.WoodPlanks, color = Color3.fromRGB(120, 72, 38) },
	Marbre = { material = Enum.Material.Marble, color = Color3.fromRGB(205, 198, 186) },
	Gazon = { material = Enum.Material.Grass, color = Color3.fromRGB(60, 120, 50) },
}

export type Palette = { primary: Color3, secondary: Color3 }

local function suffix(name: string): string
	return string.match(name, "([^_]+)$") or name
end

function ModelLoader.Dress(model: Model, palette: Palette?, solid: { [string]: boolean }?)
	for _, part in model:GetDescendants() do
		if not part:IsA("BasePart") then
			continue
		end
		local key = suffix(part.Name)
		local finish = FINISH[key]
		if finish then
			for _, child in part:GetChildren() do
				if child:IsA("SurfaceAppearance") then
					child:Destroy() -- sinon la couleur choisie ici serait ignorée
				end
			end
			part.Material = finish.material
			local color = finish.color
			if palette then
				if key == "Accent" or key == "Siege" then
					color = palette.primary
				elseif key == "Siege2" then
					color = palette.secondary
				end
			end
			if color then
				part.Color = color
			end
			part.Transparency = finish.transparency or 0
			part.Reflectance = finish.reflectance or 0
			if finish.shadow == false then
				part.CastShadow = false
			end
		end
		if solid then
			local isSolid = solid[key] == true
			part.CanCollide = isSolid
			part.CanQuery = isSolid
		end
		part.CanTouch = false
	end
end

-- Pose une copie du modèle `key` dans `parent`, mise à l'échelle pour tenir dans
-- `size` (studs) et posée au sol en `cframe`. nil si le modèle n'est pas prêt.
-- Sans `size`, on prend la taille exacte de Models.FIT (décalage et rotation compris).
function ModelLoader.Place(key: string, parent: Instance, cframe: CFrame, size: Vector3?, palette: Palette?): Model?
	local source = cache[key]
	if not source then
		return nil
	end
	local fit = Models.FIT[key]
	if not size then
		if not fit then
			return nil
		end
		size = fit.size
		if fit.rotY and fit.rotY ~= 0 then
			cframe = cframe * CFrame.Angles(0, math.rad(fit.rotY), 0)
		end
		if fit.offset then
			cframe = cframe * CFrame.new(fit.offset)
		end
	end
	assert(size)
	local copy = source:Clone()
	local _, extents = copy:GetBoundingBox()
	local scale = math.min(size.X / extents.X, size.Y / extents.Y, size.Z / extents.Z)
	if scale > 0 and scale < math.huge then
		copy:ScaleTo(copy:GetScale() * scale)
	end
	local box, newExtents = copy:GetBoundingBox()
	-- Bas du modèle posé sur `cframe`, centré.
	copy:PivotTo(cframe * CFrame.new(0, newExtents.Y / 2, 0) * (box:Inverse() * copy:GetPivot()))
	copy.Name = key
	ModelLoader.Dress(copy, palette, fit and fit.solid)
	copy.Parent = parent
	return copy
end

return ModelLoader
