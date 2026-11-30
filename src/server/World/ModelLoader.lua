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

-- Délais entre deux essais de chargement (réseau Roblox parfois lent au démarrage).
ModelLoader.RETRY_DELAYS = { 3, 10 }

local MARKS = { MarkO = true, MarkF = true, MarkR = true }

-- Vérifie qu'un modèle simple est utilisable : au moins une pièce visible, et pas
-- un « lot » collé par erreur à la place d'un bâtiment (pièces « Pièce@Clé »).
local function usable(key: string, model: Instance): boolean
	local parts = 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if string.find(d.Name, "@", 1, true) then
				warn(("[ModelLoader] %s : ce numéro est celui des voitures ou du centre-ville, pas de ce bâtiment. Version en blocs gardée."):format(key))
				return false
			end
			if not MARKS[d.Name] then
				parts += 1
			end
		end
	end
	if parts == 0 then
		warn(("[ModelLoader] %s : ce numéro n'est pas un modèle 3D (aucune pièce). Version en blocs gardée."):format(key))
		return false
	end
	return true
end

local function fetch(key: string, id: number): Instance?
	local delays = ModelLoader.RETRY_DELAYS
	for attempt = 1, #delays + 1 do
		local ok, result = pcall(function()
			return game:GetService("InsertService"):LoadAsset(id)
		end)
		if ok and typeof(result) == "Instance" then
			return result
		end
		if attempt > #delays then
			warn(("[ModelLoader] Modèle %s (%d) introuvable : version en blocs gardée (%s)"):format(key, id, tostring(result)))
			return nil
		end
		task.wait(delays[attempt])
	end
	return nil
end

local function load(key: string, onReady: ((string) -> ())?)
	local id = Models.Id(key)
	if not id then
		return
	end
	local result = fetch(key, id)
	if not result then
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
	if not model:IsA("Model") or not usable(key, model) then
		result:Destroy()
		return
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	model.Parent = nil
	cache[key] = model
	if onReady then
		onReady(key)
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
	-- Bus du club (tools/blender/bus_du_club.py) : caisse = couleur principale, livrée = secondaire.
	Carrosserie = { material = Enum.Material.Metal },
	Livree = { material = Enum.Material.Metal, color = Color3.fromRGB(212, 168, 76) },
	Vitres = { material = Enum.Material.Glass, color = Color3.fromRGB(28, 34, 42), transparency = 0.2, reflectance = 0.2, shadow = false },
	Pneus = { material = Enum.Material.Rubber, color = Color3.fromRGB(24, 24, 26) },
	Jantes = { material = Enum.Material.Metal, color = Color3.fromRGB(200, 202, 208) },
	Feux = { material = Enum.Material.Neon, color = Color3.fromRGB(255, 236, 200), shadow = false },
	FeuxArriere = { material = Enum.Material.Neon, color = Color3.fromRGB(220, 30, 30), shadow = false },
}

-- Pièces aux couleurs du club.
local PRIMARY = { Accent = true, Siege = true, Carrosserie = true }
local SECONDARY = { Siege2 = true, Livree = true }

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
				if PRIMARY[key] then
					color = palette.primary
				elseif SECONDARY[key] then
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

-- Taille dans le repère du jeu d'une boîte tournée de `rotY` degrés.
local function turned(size: Vector3, rotY: number): Vector3
	local v = CFrame.Angles(0, math.rad(rotY), 0) * size
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

-- Repères MarkO/MarkF/MarkR où qu'ils soient dans le modèle.
local function marks(model: Model): (BasePart?, BasePart?, BasePart?)
	local found: { [string]: BasePart } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and MARKS[d.Name] and not found[d.Name] then
			found[d.Name] = d
		end
	end
	return found.MarkO, found.MarkF, found.MarkR
end

-- Déplace le modèle pour que `frame` devienne l'origine (pivot remis à zéro).
local function toOrigin(model: Model, frame: CFrame)
	model.PrimaryPart = nil
	model:PivotTo(frame:Inverse() * model:GetPivot())
	model.WorldPivot = CFrame.new()
end

local function axisBox(model: Model): (Vector3, Vector3)
	local box, extents = model:GetBoundingBox()
	return box.Position, extents
end

ModelLoader.SIZE_TOLERANCE = 0.35 -- écart toléré entre la taille lue et Models.FIT

-- Taille lue proche de la taille attendue sur les 3 axes ? Sinon c'est un autre
-- fichier (ou un modèle couché / tourné) : mieux vaut garder les blocs.
local function sizeOk(key: string, got: Vector3, want: Vector3): boolean
	for _, axis in { "X", "Y", "Z" } do
		local ratio = (got :: any)[axis] / math.max((want :: any)[axis], 0.01)
		if ratio < 1 - ModelLoader.SIZE_TOLERANCE or ratio > 1 + ModelLoader.SIZE_TOLERANCE then
			warn(("[ModelLoader] %s : taille inattendue (%.1f × %.1f × %.1f studs au lieu de %.1f × %.1f × %.1f). Mauvais fichier ? Version en blocs gardée."):format(
				key, got.X, got.Y, got.Z, want.X, want.Y, want.Z))
			return false
		end
	end
	return true
end

--[[
	Pose une copie du modèle `key` dans `parent`, origine du bâtiment en `cframe`
	(au sol, façade vers -Z). nil si le modèle n'est pas prêt ou n'a pas la bonne
	taille : l'appelant construit alors sa version en blocs.

	Avec les repères MarkO/MarkF/MarkR (fichiers exportés par tools/blender) :
	échelle et sens viennent des repères, quels que soient les réglages
	d'unités et d'axes de l'Importateur 3D. Sans repères (ancien fichier) : le
	modèle est mis à la taille de Models.FIT (rotation rotY et décalage compris).
]]
function ModelLoader.Place(key: string, parent: Instance, cframe: CFrame, size: Vector3?, palette: Palette?): Model?
	local source = cache[key]
	if not source then
		return nil
	end
	local fit = Models.FIT[key]
	local rotY = if fit and fit.rotY then fit.rotY else 0
	local target = size or (fit and fit.size)
	if not target then
		return nil
	end
	local copy = source:Clone()
	local o, f, r = marks(copy)
	local frame, markScale = MeshKit.FrameFromMarks(o, f, r)
	for _, m in { o, f, r } do
		if m then
			m:Destroy()
		end
	end
	if frame and markScale then
		toOrigin(copy, frame)
		local _, raw = axisBox(copy)
		if not sizeOk(key, raw * markScale, target) then
			copy:Destroy()
			return nil
		end
		if math.abs(markScale - 1) > 1e-3 then
			copy:ScaleTo(copy:GetScale() * markScale)
		end
		-- Réglage manuel éventuel (Models.FIT.rotY) puis pose : origine au sol en `cframe`.
		copy:PivotTo(cframe * CFrame.Angles(0, math.rad(rotY), 0))
	else
		-- Ancien fichier sans repères : boîte englobante mise à la taille voulue.
		local box = copy:GetBoundingBox()
		toOrigin(copy, box * CFrame.Angles(0, -math.rad(rotY), 0))
		local _, extents = axisBox(copy)
		local want = if size then size else turned(target, rotY)
		local scale = math.min(want.X / math.max(extents.X, 1e-3), want.Y / math.max(extents.Y, 1e-3), want.Z / math.max(extents.Z, 1e-3))
		if not sizeOk(key, extents * scale, want) then
			copy:Destroy()
			return nil
		end
		copy:ScaleTo(copy:GetScale() * scale)
		local center, newExtents = axisBox(copy)
		local offset = if fit and fit.offset and not size then CFrame.Angles(0, math.rad(rotY), 0) * fit.offset else Vector3.zero
		-- Bas du modèle posé sur `cframe`, centré (décalage de Models.FIT compris).
		local lift = CFrame.new(offset + Vector3.new(0, newExtents.Y / 2, 0) - center)
		copy:PivotTo(cframe * lift)
	end
	copy.Name = key
	ModelLoader.Dress(copy, palette, fit and fit.solid)
	copy.Parent = parent
	return copy
end

return ModelLoader
