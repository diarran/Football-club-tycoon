--[[
	DiscoveryService
	« Nouveautés » (shared/Discovery.lua) : découvertes débloquées petit à
	petit, avec une petite prime unique vérifiée ici.

	RequestDiscovery(action, id) :
	  "seen", id      la carte « Nouveauté » a été montrée (plus jamais remontrée)
	  "claim", id     récupérer la prime d'une découverte réussie
	  "quiet", bool   couper / remettre les cartes (le bouton reste)

	Les découvertes « aller en ville » et « sortir sa voiture » sont notées
	par CityService (CityService.OnAction), les autres se lisent dans le
	profil (courses courues, amicaux joués, annonces du marché…).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Discovery = require(ReplicatedStorage.Shared.Discovery)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Net = require(ReplicatedStorage.Shared.Net)
local EconomyService = require(script.Parent.EconomyService)
local PlayerDataService = require(script.Parent.PlayerDataService)
local CityService = require(script.Parent.CityService)

local DiscoveryService = {}

local function stateOf(data)
	data.discovery = Discovery.Sanitize(data.discovery)
	return data.discovery
end

-- Note une découverte faite en jeu (ex. « city », « drive »).
function DiscoveryService.Mark(player: Player, id: string)
	local data = PlayerDataService.GetData(player)
	if not data or not Discovery.Get(id) then
		return
	end
	local state = stateOf(data)
	if not state.marks[id] then
		state.marks[id] = true
		PlayerDataService.MarkChanged(player)
	end
end

-- Renvoie "granted", "notReady", "admin" ou "none", et la prime.
-- Mode argent illimité (code admin) : la prime serait perdue au retour du vrai
-- solde, elle reste donc « à récupérer » jusqu'à la fin de ce mode.
function DiscoveryService.Claim(player: Player, id: any): (string, number?)
	local data = PlayerDataService.GetData(player)
	local entry = Discovery.Get(id)
	if not data or not entry then
		return "none", nil
	end
	local state = stateOf(data)
	if state.claimed[entry.id] then
		return "none", nil
	end
	if not Discovery.IsUnlocked(data, entry.id) or not Discovery.IsDone(data, entry.id) then
		return "notReady", nil
	end
	if type(data.admin) == "table" and data.admin.unlimited == true then
		return "admin", nil
	end
	state.claimed[entry.id] = true
	state.seen[entry.id] = true
	EconomyService.Add(player, entry.reward, "découverte " .. entry.id)
	PlayerDataService.MarkChanged(player)
	return "granted", entry.reward
end

function DiscoveryService.Handle(player: Player, action: any, arg: any)
	local data = PlayerDataService.GetData(player)
	if not data then
		return
	end
	if action == "seen" then
		local entry = Discovery.Get(arg)
		local state = stateOf(data)
		if entry and not state.seen[entry.id] and Discovery.IsUnlocked(data, entry.id) then
			state.seen[entry.id] = true
			PlayerDataService.MarkChanged(player)
		end
	elseif action == "claim" then
		local result, reward = DiscoveryService.Claim(player, arg)
		if result == "granted" then
			Net.FireClient("Notify", player, Locale.TP(player, "discovery.claimed", { coins = reward }), "success")
		elseif result == "admin" then
			Net.FireClient("Notify", player, Locale.TP(player, "discovery.error.admin"), "info")
		end
	elseif action == "quiet" and type(arg) == "boolean" then
		local state = stateOf(data)
		if state.quiet ~= arg then
			state.quiet = arg
			PlayerDataService.MarkChanged(player)
		end
	end
end

function DiscoveryService.Init()
	PlayerDataService.AddSnapshotField("discovery", function(_, data)
		return Discovery.Snapshot(data)
	end)
	Net.Handle("RequestDiscovery", DiscoveryService.Handle)
	CityService.OnAction(function(player, action, arg)
		if action == "goto" and arg == "city" then
			DiscoveryService.Mark(player, "city")
		elseif action == "spawnCar" then
			DiscoveryService.Mark(player, "drive")
		end
	end)
end

return DiscoveryService
