-- Modèles Blender (siège + stade) : habillage par nom, repli en blocs tant qu'aucun numéro.
local S = H.boot(MODULES)

H.test("sans numéro, siège et stade restent en blocs (repli)", function()
	local Models = mock.run(MODULES.Models)
	H.eq(Models.Id("ClubHeadquarters"), nil, "numéro du siège vide")
	H.eq(Models.Id("ClubStadium"), nil, "numéro du stade vide")
	for _, key in { "ClubHeadquarters", "ClubStadium", "ClubShop", "ClubAcademy", "ClubLockerRoom", "ClubVip",
		"CampusEsport", "CampusMuseum", "CampusPresident", "CampusRecovery", "CampusSports", "CampusIndoor", "CampusSecurity", "CampusWorkshop" } do
		H.ok(Models.FIT[key], "taille du modèle " .. key)
		H.eq(Models.Id(key), nil, "numéro vide " .. key)
	end
	local ModelLoader = mock.run(MODULES.ModelLoader)
	H.eq(ModelLoader.Place("ClubStadium", workspace, CFrame.new(), nil, nil), nil, "rien à poser")
end)

H.test("l'habillage applique matériaux, couleurs du club et collisions", function()
	local ModelLoader = mock.run(MODULES.ModelLoader)
	local model = Instance.new("Model")
	local function part(name)
		local p = Instance.new("Part")
		p.Name = name
		p.Parent = model
		return p
	end
	local accent, glass, seat2, concrete, roof =
		part("Stade_Nord_Accent"), part("Stade_Nord_Verre"), part("Stade_Nord_Siege2"), part("Stade_Nord_Beton"), part("Stade_Nord_Toit")
	local red, blue = Color3.fromRGB(200, 20, 20), Color3.fromRGB(20, 20, 200)
	ModelLoader.Dress(model, { primary = red, secondary = blue }, { Beton = true })
	H.eq(accent.Color, red, "bandeau LED à la couleur principale")
	H.eq(seat2.Color, blue, "sièges à la couleur secondaire")
	H.eq(glass.Material, Enum.Material.Glass, "verre")
	H.ok(glass.Transparency > 0, "verre transparent")
	H.eq(concrete.CanCollide, true, "gradins solides")
	H.eq(roof.CanCollide, false, "toit traversable")
end)
