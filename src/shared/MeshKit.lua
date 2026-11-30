--!strict
--[[
	MeshKit — pose les modèles 3D faits dans Blender (voitures, bâtiments du
	centre-ville) à la place des Parts, côté serveur ET côté client.

	Un fichier Blender regroupe plusieurs objets : chaque MeshPart s'appelle
	« Pièce@Clé » (ex. « Body@Car_sedan », « Glass@CityBank »). Au chargement,
	ModelLoader (serveur) range les pièces par clé dans des Models
	ReplicatedStorage.BlenderModels.<Clé> (pièces renommées « Pièce »), visibles
	par les clients (la circulation des PNJ s'en sert).

	Chaque modèle contient 3 petits repères posés au sol (MarkO à l'origine,
	MarkF 10 studs vers l'avant, MarkR 10 studs vers la droite) : on en déduit
	l'échelle et l'orientation réelles après l'Importateur 3D de Roblox, quels que
	soient ses réglages d'unités et d'axes. Les repères ne sont jamais posés.

	Repère de jeu : origine au sol, avant = -Z (LookVector), droite = +X.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MeshKit = {}

MeshKit.FOLDER = "BlenderModels"
MeshKit.MARK_DIST = 10

local MARKS = { MarkO = true, MarkF = true, MarkR = true }

-- Sépare « Pièce@Clé ». Renvoie nil si le nom ne suit pas la convention.
function MeshKit.SplitName(name: string): (string?, string?)
	local piece, key = string.match(name, "^(.-)@(.+)$")
	if piece and key and piece ~= "" then
		-- L'importateur ajoute parfois un suffixe (« .001 », « _1 ») : on l'enlève.
		key = string.gsub(key, "[%._]%d+$", "")
		piece = string.gsub(piece, "[%.]%d+$", "")
		return piece, key
	end
	return nil, nil
end

-- Range les BaseParts « Pièce@Clé » de `root` : { [clé] = { pièces } }.
function MeshKit.Group(root: Instance): { [string]: { BasePart } }
	local groups: { [string]: { BasePart } } = {}
	local list = root:GetDescendants()
	if root:IsA("BasePart") then
		table.insert(list, root)
	end
	for _, d in list do
		if d:IsA("BasePart") then
			local _, key = MeshKit.SplitName(d.Name)
			if key then
				groups[key] = groups[key] or {}
				table.insert(groups[key], d)
			end
		end
	end
	return groups
end

-- Modèle prêt (ReplicatedStorage.BlenderModels.<key>) ou nil.
function MeshKit.Template(key: string): Model?
	local folder = ReplicatedStorage:FindFirstChild(MeshKit.FOLDER)
	local found = folder and folder:FindFirstChild(key)
	if found and found:IsA("Model") and found:FindFirstChild("MarkO") then
		return found
	end
	return nil
end

-- Repère source (position, orientation) et échelle d'un modèle, d'après ses repères.
function MeshKit.Frame(template: Model): (CFrame?, number?)
	return MeshKit.FrameFromMarks(template:FindFirstChild("MarkO"), template:FindFirstChild("MarkF"), template:FindFirstChild("MarkR"))
end

-- Même calcul à partir des 3 repères (où qu'ils soient rangés dans le modèle).
function MeshKit.FrameFromMarks(o: Instance?, f: Instance?, r: Instance?): (CFrame?, number?)
	if not (o and f and r and o:IsA("BasePart") and f:IsA("BasePart") and r:IsA("BasePart")) then
		return nil, nil
	end
	local origin = o.CFrame.Position
	local toFront = f.CFrame.Position - origin
	local toRight = r.CFrame.Position - origin
	if toFront.Magnitude < 1e-4 or toRight.Magnitude < 1e-4 then
		return nil, nil
	end
	local front = toFront.Unit
	local side = toRight - front * toRight:Dot(front)
	if side.Magnitude < 1e-4 then
		return nil, nil -- repères alignés : sens impossible à déduire
	end
	local right = side.Unit
	local up = (-front):Cross(right)
	local scale = MeshKit.MARK_DIST / toFront.Magnitude
	return CFrame.fromMatrix(origin, right, up), scale
end

local function axisStretch(axis: Vector3, stretch: Vector3): number
	return math.abs(axis.X) * stretch.X + math.abs(axis.Y) * stretch.Y + math.abs(axis.Z) * stretch.Z
end

--[[
	Pose une copie des pièces de `template` dans `parent`, origine du modèle en
	`cframe`. `stretch` (facultatif) étire le modèle sur ses axes (X largeur,
	Y hauteur, Z profondeur) — pour les tours de hauteurs différentes.
	Renvoie la liste des pièces posées (ancrées, sans collision), ou nil.
]]
function MeshKit.Fit(template: Model, parent: Instance, cframe: CFrame, stretch: Vector3?): { BasePart }?
	local source, scale = MeshKit.Frame(template)
	if not source or not scale then
		return nil
	end
	local st = stretch or Vector3.one
	local placed = {}
	for _, p in template:GetChildren() do
		if p:IsA("BasePart") and not MARKS[p.Name] then
			local rel = source:ToObjectSpace(p.CFrame)
			local copy = p:Clone()
			local sx = axisStretch(rel.RightVector, st)
			local sy = axisStretch(rel.UpVector, st)
			local sz = axisStretch(rel.LookVector, st)
			copy.Size = Vector3.new(p.Size.X * sx, p.Size.Y * sy, p.Size.Z * sz) * scale
			copy.CFrame = cframe * CFrame.new(rel.Position * st * scale) * rel.Rotation
			copy.Anchored = true
			copy.CanCollide = false
			copy.CanQuery = false
			copy.CanTouch = false
			copy:SetAttribute("Mesh", true)
			copy.Parent = parent
			table.insert(placed, copy)
		end
	end
	return placed
end

return MeshKit
