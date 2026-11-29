--!strict
--[[
	RaceTrack — portique « Départ des courses » à l'entrée ouest du boulevard :
	deux piliers noir et or, bandeau traduit des deux côtés, ligne à damier au
	sol et guichet (ProximityPrompt, CityCounter = "race") qui ouvre la fenêtre
	des courses (CityController). Les circuits eux-mêmes empruntent les rues
	existantes : seul le client dessine le prochain point de passage.

	Repère : `origin` = centre du rond-point au sol (City.ORIGIN). Plan : Shared.Race.
	Budget : une trentaine de Parts, presque toutes des « détails ».
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CityConfig = require(Shared:WaitForChild("City"))
local Locale = require(Shared:WaitForChild("Locale"))
local Race = require(Shared:WaitForChild("Race"))
local WorldConfig = require(Shared:WaitForChild("WorldConfig"))
local World = script.Parent
local PartUtil = require(World:WaitForChild("PartUtil"))

local RaceTrack = {}

local C = WorldConfig.COLORS
local GOLD = C.Gold
local TRIM = PartUtil.TRIM
local WHITE = Color3.fromRGB(240, 240, 240)
local BLACK = Color3.fromRGB(20, 20, 22)

local function v(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end

function RaceTrack.build(parent: Instance, origin: CFrame): Model
	local model = PartUtil.model(parent, "RaceStart")
	local x = Race.START_X
	local half = CityConfig.BOULEVARD / 2 + CityConfig.SIDEWALK / 2 -- piliers au milieu des trottoirs
	local height = 16

	-- Piliers et poutre du portique.
	for _, side in { -1, 1 } do
		PartUtil.block(model, origin, "GantryPillar", v(1.8, height, 1.8), v(x, 0, side * half), TRIM, Enum.Material.Metal)
		PartUtil.detail(PartUtil.block(model, origin, "GantryTrim", v(2.2, 0.4, 2.2), v(x, height - 2, side * half), GOLD, Enum.Material.Metal, {
			canCollide = false,
		}))
	end
	PartUtil.block(model, origin, "GantryBeam", v(2, 1.2, half * 2 + 2), v(x, height, 0), TRIM, Enum.Material.Metal, { canCollide = false })
	local banner = PartUtil.box(model, origin, "GantryBanner", v(2 * half - 4, 3.4, 0.4), v(x, height - 1.6, 0), TRIM, Enum.Material.SmoothPlastic, {
		canCollide = false,
		rotY = 90,
	})
	PartUtil.label(banner, Enum.NormalId.Front, "city.race.sign", GOLD)
	PartUtil.label(banner, Enum.NormalId.Back, "city.race.sign", GOLD)
	-- Feux de départ (décor) au milieu de la poutre.
	for i = -1, 1 do
		PartUtil.detail(PartUtil.box(model, origin, "StartLamp", v(0.6, 0.9, 0.9), v(x - 1.3, height + 0.2, i * 1.4), Color3.fromRGB(200, 30, 30), Enum.Material.Neon, {
			canCollide = false,
		}))
	end

	-- Ligne à damier sur toute la largeur du boulevard (2 rangées).
	local road = CityConfig.BOULEVARD
	PartUtil.detail(PartUtil.block(model, origin, "StartLine", v(4, 0.04, road), v(x, 0.15, 0), BLACK, Enum.Material.SmoothPlastic, {
		canCollide = false,
	}))
	local squares = 10
	local size = road / squares
	for row = 0, 1 do
		for i = 0, squares - 1 do
			if (i + row) % 2 == 0 then
				local z = -road / 2 + size * (i + 0.5)
				PartUtil.detail(PartUtil.block(model, origin, "Checker", v(2, 0.05, size), v(x - 1 + row * 2, 0.16, z), WHITE, Enum.Material.SmoothPlastic, {
					canCollide = false,
				}))
			end
		end
	end
	-- Cases de la grille : un trait blanc devant chaque place.
	for _, slot in Race.GRID do
		PartUtil.detail(PartUtil.block(model, origin, "GridMark", v(0.5, 0.04, 7), v(slot.X + 7, 0.15, slot.Z), WHITE, Enum.Material.SmoothPlastic, {
			canCollide = false,
		}))
	end

	-- Guichet des courses : petite borne avec enseigne et ProximityPrompt.
	local c = Race.COUNTER
	PartUtil.block(model, origin, "RaceKiosk", v(3, 4, 1.2), v(c.X, 0, c.Z + 3), TRIM, Enum.Material.Metal)
	PartUtil.frontSign(model, origin, "city.race.sign", Vector2.new(6, 1.6), v(c.X, 5, c.Z + 3), GOLD, TRIM)
	local counter = PartUtil.box(model, origin, "Counter", v(4, 4, 4), v(c.X, 2, c.Z), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, {
		canCollide = false,
		transparency = 1,
		castShadow = false,
	})
	counter.CanQuery = false
	counter.CanTouch = false
	counter:SetAttribute("CityCounter", "race")
	-- Position publiée pour le repère « Nouveautés » (le guichet lointain n'est
	-- pas encore chargé chez le client avec StreamingEnabled).
	if workspace:GetAttribute("CityCounter_" .. "race") == nil then
		workspace:SetAttribute("CityCounter_" .. "race", counter.CFrame.Position)
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "CityPrompt"
	prompt:SetAttribute("CityCounter", "race")
	Locale.Tag(prompt, "city.race.prompt", nil, "ActionText")
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 16
	prompt.RequiresLineOfSight = false
	prompt.Parent = counter
	return model
end

return RaceTrack
