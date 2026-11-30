-- Passe de stabilité des modèles Blender (bâtiments du club, mode Création, bus) :
-- numéro faux, réseau lent, mauvais fichier collé, sens et échelle de l'Importateur 3D,
-- couleurs du club, collisions, et une seule reconstruction quand plusieurs modèles arrivent.

local Models = mock.run(MODULES.Models)
local InsertService = game:GetService("InsertService")

local function near(a, b, eps: number?): boolean
	local e = eps or 0.02
	return math.abs(a.X - b.X) < e and math.abs(a.Y - b.Y) < e and math.abs(a.Z - b.Z) < e
end

local function find(root, name)
	for _, d in root:GetDescendants() do
		if d.Name == name then
			return d
		end
	end
	return nil
end

local function warned(text: string): boolean
	for _, w in H.warnings do
		if string.find(w, text, 1, true) then
			return true
		end
	end
	return false
end

-- Modèle « importé » : pièces décrites dans le repère du jeu (origine au sol, façade -Z),
-- puis déplacées par `importer` (rotation + position) et l'échelle `k`, comme le ferait
-- l'Importateur 3D avec d'autres réglages d'axes et d'unités.
type Piece = { name: string, pos: Vector3, size: Vector3 }
local function imported(name: string, pieces: { Piece }, importer: CFrame, k: number, withMarks: boolean)
	local model = Instance.new("Model")
	model.Name = name
	local function add(n, pos, size)
		local p = Instance.new("MeshPart")
		p.Name = n
		p.Size = size * k
		p.CFrame = importer * CFrame.new(pos * k)
		p.Parent = model
		return p
	end
	for _, piece in pieces do
		add(piece.name, piece.pos, piece.size)
	end
	if withMarks then
		add("MarkO", Vector3.zero, Vector3.one * 0.2)
		add("MarkF", Vector3.new(0, 0, -10), Vector3.one * 0.2)
		add("MarkR", Vector3.new(10, 0, 0), Vector3.one * 0.2)
	end
	return model
end

-- Boutique : boîte de la taille exacte de Models.FIT.ClubShop (36.8 × 19.5 × 19.85),
-- décalée de -1.52 vers l'avant, avec un auvent doré devant.
local shopFit = Models.FIT.ClubShop
local SHOP: { Piece } = {
	{ name = "Shop_Pierre", pos = Vector3.new(0, 19.5 / 2, -1.52), size = shopFit.size },
	{ name = "Shop_Accent", pos = Vector3.new(0, 12, -11), size = Vector3.new(10, 1, 0.5) },
	{ name = "Shop_Verre", pos = Vector3.new(0, 5, -11.2), size = Vector3.new(6, 6, 0.1) },
}

-- Bus : avant vers -Z, 16.95 de long.
local BUS: { Piece } = {
	{ name = "Bus_Carrosserie", pos = Vector3.new(0, 2.435, 0), size = Models.FIT.ClubBus.size },
	{ name = "Bus_Livree", pos = Vector3.new(0, 1.8, 0), size = Vector3.new(4.36, 0.3, 16) },
	{ name = "Bus_Vitres", pos = Vector3.new(0, 3.3, -8.4), size = Vector3.new(3.8, 2, 0.05) },
}

-- Faux Roblox : numéro → fabrique du modèle, délai réseau, échecs à simuler.
local assets: { [number]: () -> Instance } = {}
local failures: { [number]: number } = {} -- nombre d'échecs avant succès (math.huge = toujours)
local calls: { [number]: number } = {}
local NETWORK_DELAY = 5
InsertService.LoadAsset = function(_, id: number)
	calls[id] = (calls[id] or 0) + 1
	task.wait(NETWORK_DELAY)
	if (failures[id] or 0) >= calls[id] then
		error("HTTP 403 (Forbidden)")
	end
	local make = assets[id]
	if not make then
		error("Asset is not trusted for this place")
	end
	local container = Instance.new("Model")
	container.Name = "Model"
	make().Parent = container
	return container
end

-- Rotation de 180° + bascule de 90°, échelle 0,28 (mètres) : le pire cas d'import.
local WEIRD = CFrame.new(40, 7, -25) * CFrame.Angles(math.rad(90), math.pi, 0)
assets[111111111] = function()
	return imported("boutique_du_club", SHOP, WEIRD, 0.28, true)
end
assets[222222222] = function()
	return imported("campus_pavillon", {
		{ name = "Pavillon_Pierre", pos = Vector3.new(0, 5.25, -1.1), size = Models.FIT.CampusSports.size },
	}, CFrame.new(-3, 0, 9), 1, true)
end

-- Deux modèles publiés avant le démarrage (comme quand Nj aura collé ses numéros).
Models.ASSET_IDS.ClubShop = "111111111"
Models.ASSET_IDS.CampusSports = "rbxassetid://222222222"

local S = H.boot(MODULES)
local ModelLoader = mock.run(MODULES.ModelLoader)
local WorldBuilder = mock.run(MODULES.WorldBuilder)
local plotBuilds = 0
local refresh = S.ClubService.RefreshPlot
S.ClubService.RefreshPlot = function(...)
	plotBuilds += 1
	return refresh(...)
end

local owner = H.join(1)

H.test("deux modèles qui arrivent ensemble : le terrain n'est reconstruit qu'une fois", function()
	H.eq(ModelLoader.IsReady("ClubShop"), false, "pas encore chargé (réseau)")
	H.advance(NETWORK_DELAY + 0.5)
	H.ok(ModelLoader.IsReady("ClubShop") and ModelLoader.IsReady("CampusSports"), "les deux modèles sont prêts")
	H.eq(plotBuilds, 0, "reconstruction regroupée, pas encore faite")
	H.advance(S.ClubService.MODEL_REBUILD_DELAY + 0.5)
	H.eq(plotBuilds, 1, "une seule reconstruction pour 2 modèles")
end)

H.test("numéro faux : 3 essais espacés puis version en blocs, sans erreur", function()
	failures[333333333] = math.huge
	Models.ASSET_IDS.ClubVip = "333333333"
	ModelLoader.Preload()
	H.advance(60)
	H.eq(calls[333333333], 3, "3 essais")
	H.eq(ModelLoader.IsReady("ClubVip"), false, "pas de modèle")
	H.ok(warned("ClubVip (333333333) introuvable"), "avertissement clair")
	H.eq(ModelLoader.Place("ClubVip", workspace, CFrame.new(), nil, nil), nil, "Place renvoie nil : le code pose les blocs")
	Models.ASSET_IDS.ClubVip = ""
end)

H.test("réseau lent au démarrage : le 2e essai réussit", function()
	failures[444444444] = 1
	assets[444444444] = function()
		return imported("espace_vip", {
			{ name = "Vip_Pierre", pos = Vector3.new(0, 9.75, -1.8), size = Models.FIT.ClubVip.size },
		}, CFrame.new(), 1, true)
	end
	Models.ASSET_IDS.ClubVip = "444444444"
	ModelLoader.Preload()
	H.advance(30)
	H.eq(calls[444444444], 2, "un nouvel essai après l'échec")
	H.ok(ModelLoader.IsReady("ClubVip"), "modèle chargé au 2e essai")
	Models.ASSET_IDS.ClubVip = ""
end)

H.test("numéro d'une image ou d'un son : refusé, blocs gardés", function()
	assets[555555555] = function()
		local m = Instance.new("Model")
		m.Name = "logo"
		Instance.new("Decal").Parent = m
		return m
	end
	Models.ASSET_IDS.ClubAcademy = "555555555"
	ModelLoader.Preload()
	H.advance(30)
	H.eq(ModelLoader.IsReady("ClubAcademy"), false, "rien gardé")
	H.ok(warned("ClubAcademy : ce numéro n'est pas un modèle 3D"), "avertissement clair")
	Models.ASSET_IDS.ClubAcademy = ""
end)

H.test("numéro des voitures collé à la place d'un bâtiment : refusé", function()
	assets[666666666] = function()
		local m = Instance.new("Model")
		m.Name = "voitures"
		local p = Instance.new("MeshPart")
		p.Name = "Body@Car_sedan"
		p.Parent = m
		return m
	end
	Models.ASSET_IDS.ClubLockerRoom = "666666666"
	ModelLoader.Preload()
	H.advance(30)
	H.eq(ModelLoader.IsReady("ClubLockerRoom"), false, "rien gardé")
	H.ok(warned("ClubLockerRoom : ce numéro est celui des voitures"), "avertissement clair")
	Models.ASSET_IDS.ClubLockerRoom = ""
end)

H.test("repères : bon sens et bonne taille même avec un import tourné et à l'échelle 0,28", function()
	local holder = Instance.new("Model")
	holder.Parent = workspace
	local spot = CFrame.new(100, 0.4, 200) * CFrame.Angles(0, math.rad(90), 0)
	local red, blue = Color3.fromRGB(200, 20, 20), Color3.fromRGB(20, 20, 200)
	local mesh = ModelLoader.Place("ClubShop", holder, spot, nil, { primary = red, secondary = blue })
	H.ok(mesh, "modèle posé")
	H.eq(find(mesh, "MarkO"), nil, "repères retirés")
	local walls = find(mesh, "Shop_Pierre")
	H.ok(near(walls.Size, shopFit.size), "taille d'origine retrouvée")
	H.ok(near(walls.CFrame.Position, spot * Vector3.new(0, 19.5 / 2, -1.52)), "murs au bon endroit")
	local sign = find(mesh, "Shop_Accent")
	H.ok(near(sign.CFrame.Position, spot * Vector3.new(0, 12, -11)), "enseigne côté façade (pas à l'arrière)")
	H.ok(near(sign.CFrame.UpVector, Vector3.new(0, 1, 0)), "modèle debout")
	H.eq(sign.Color, red, "couleur principale du club")
	H.eq(walls.CanCollide, true, "murs solides")
	H.eq(find(mesh, "Shop_Verre").CanCollide, false, "vitrine traversable (porte)")
	for _, d in mesh:GetDescendants() do
		if d:IsA("BasePart") then
			H.ok(d.Anchored and not d.CanTouch, "pièce ancrée sans contact : " .. d.Name)
		end
	end
	-- Le modèle en mémoire n'est pas modifié : une 2e pose donne le même résultat.
	local again = ModelLoader.Place("ClubShop", holder, CFrame.new(), nil, nil)
	H.ok(near(find(again, "Shop_Pierre").Size, shopFit.size), "2e pose identique")
	holder:Destroy()
end)

H.test("mauvais fichier (autre bâtiment, autre taille) : refusé avant d'être posé", function()
	assets[777777777] = function()
		-- Le stade (157 × 27 × 131) publié sous le numéro de la boutique.
		return imported("stade", {
			{ name = "Stade_Beton", pos = Vector3.new(0, 13.6, 0), size = Models.FIT.ClubStadium.size },
		}, CFrame.new(), 1, true)
	end
	Models.ASSET_IDS.ClubShop = "777777777"
	ModelLoader.Preload()
	H.advance(30)
	H.ok(ModelLoader.IsReady("ClubShop"), "chargé")
	H.eq(ModelLoader.Place("ClubShop", workspace, CFrame.new(), nil, nil), nil, "refusé")
	H.ok(warned("ClubShop : taille inattendue"), "avertissement clair")
	Models.ASSET_IDS.ClubShop = "111111111"
	ModelLoader.Preload()
	H.advance(30)
end)

H.test("ancien fichier sans repères : posé au sol à la taille de Models.FIT", function()
	assets[888888888] = function()
		return imported("bureau", {
			{ name = "Bureau_Pierre", pos = Vector3.new(0, 12.75, 0), size = Models.FIT.CampusPresident.size },
		}, CFrame.new(7, 3, 2), 0.5, false)
	end
	Models.ASSET_IDS.CampusPresident = "888888888"
	ModelLoader.Preload()
	H.advance(30)
	local spot = CFrame.new(10, 0.4, -30)
	local mesh = ModelLoader.Place("CampusPresident", workspace, spot, nil, nil)
	H.ok(mesh, "posé")
	local part = find(mesh, "Bureau_Pierre")
	H.ok(near(part.Size, Models.FIT.CampusPresident.size), "remis à la bonne taille")
	H.ok(math.abs(part.CFrame.Position.Y - part.Size.Y / 2 - 0.4) < 0.02, "posé sur le sol")
	mesh:Destroy()
	Models.ASSET_IDS.CampusPresident = ""
end)

H.test("bus du club : couleurs du club, caisse solide, vitres traversables", function()
	assets[999999999] = function()
		return imported("bus_du_club", BUS, CFrame.Angles(0, math.rad(-90), 0), 1, true)
	end
	Models.ASSET_IDS.ClubBus = "999999999"
	ModelLoader.Preload()
	H.advance(30)
	local red, blue = Color3.fromRGB(200, 20, 20), Color3.fromRGB(20, 20, 200)
	local spot = CFrame.new(0, 0.2, 0)
	local mesh = ModelLoader.Place("ClubBus", workspace, spot, nil, { primary = red, secondary = blue })
	H.ok(mesh, "bus posé")
	local body = find(mesh, "Bus_Carrosserie")
	H.eq(body.Color, red, "caisse couleur principale")
	H.eq(find(mesh, "Bus_Livree").Color, blue, "livrée couleur secondaire")
	H.eq(body.CanCollide, true, "caisse solide")
	H.eq(find(mesh, "Bus_Vitres").CanCollide, false, "vitres traversables")
	H.ok(near(body.Size, Models.FIT.ClubBus.size), "17 studs de long, dans le sens de la place")
	H.ok(find(mesh, "Bus_Vitres").CFrame.Position.Z < -8, "pare-brise à l'avant (-Z)")
	mesh:Destroy()
end)

H.test("terrain réel : boutique niveau 5 posée avec le modèle, sans erreur", function()
	local data = S.PlayerDataService.GetData(owner)
	data.buildings.Shop = 5
	S.ClubService.RefreshPlot(owner)
	local plot = WorldBuilder.getPlot(S.ClubService.GetSlot(owner))
	local shop = find(plot, "ClubShop")
	H.ok(shop and shop:IsA("Model"), "modèle Blender de la boutique dans le terrain")
	H.ok(find(shop, "Shop_Pierre"), "pièces du modèle")
	H.eq(#H.errors, 0, "aucune erreur")
end)

H.finish()
