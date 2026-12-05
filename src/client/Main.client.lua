--[[
	Main (client)
	Point d'entrée du client : HUD, menus, caméra, tutoriel.
	Le client affiche l'état reçu du serveur et envoie des demandes ;
	il ne décide jamais d'un prix, d'un solde ou d'un résultat.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net"))

local Controllers = script.Parent:WaitForChild("Controllers")
local UIController = require(Controllers.UIController)
local CameraController = require(Controllers.CameraController)
local TutorialController = require(Controllers.TutorialController)
local WorldTextController = require(Controllers.WorldTextController)
local MatchReplayController = require(Controllers.MatchReplayController)
local SoundController = require(Controllers.SoundController)
local WeatherController = require(Controllers.WeatherController)
local DetailController = require(Controllers.DetailController)
local CityController = require(Controllers.CityController)
local CarController = require(Controllers.CarController)
local TrafficController = require(Controllers.TrafficController)
local NpcController = require(Controllers.NpcController)
local RaceController = require(Controllers.RaceController)
local DiscoveryController = require(Controllers.DiscoveryController)
local LiveMatchController = require(Controllers.LiveMatchController)
local PadController = require(Controllers.PadController)

-- Chaque contrôleur démarre séparément : si l'un échoue (caméra, tutoriel…),
-- le menu et le HUD restent utilisables et l'erreur s'affiche dans la sortie.
local function start(label: string, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		warn(("[Client] %s a échoué : %s"):format(label, tostring(err)))
	end
end

UIController.Init() -- indispensable : sans lui, rien ne s'affiche
start("CameraController", CameraController.Init)
start("TutorialController", TutorialController.Init, UIController.GetScreenGui())
start("WorldTextController", WorldTextController.Init)
start("WeatherController", WeatherController.Init)
start("DetailController", DetailController.Init)
-- Centre-ville : boutons « Ma voiture » / « Ville », guichets, conduite, circulation.
start("CityController", CityController.Init, UIController.GetScreenGui())
start("CarController", CarController.Init, UIController.GetScreenGui())
start("TrafficController", TrafficController.Init)
-- Courses entre joueurs : bannière, compte à rebours, repère du point de passage.
start("RaceController", RaceController.Init, UIController.GetScreenGui(), {
	openCity = CityController.Open,
	drivenSeat = CarController.DrivenSeat,
})
-- Boutons de déblocage au sol + flèche vers la prochaine amélioration.
start("PadController", PadController.Init, {
	notify = UIController.Notify,
	busy = function()
		local race = RaceController.GetState()
		local racing = type(race) == "table" and (race.phase == "countdown" or race.phase == "racing")
		return MatchReplayController.IsPlaying() or racing
	end,
	driving = function()
		return CarController.DrivenSeat() ~= nil
	end,
})
-- « Nouveautés » : découvertes progressives, carte de conseil, repère sur la carte.
start("DiscoveryController", DiscoveryController.Init, UIController.GetScreenGui(), {
	openTab = function(tabId)
		-- Onglet encore verrouillé (débutant) : message « s'ouvre après N matchs »,
		-- le menu reste fermé.
		if not UIController.IsTabUnlocked(tabId) then
			UIController.TryOpenTab(tabId)
			return
		end
		UIController.SetMenuOpen(true)
		UIController.OpenTab(tabId)
	end,
	inCity = CityController.InCity,
	busy = function()
		local race = RaceController.GetState()
		local racing = type(race) == "table" and (race.phase == "countdown" or race.phase == "racing")
		return MatchReplayController.IsPlaying() or racing
	end,
	covered = function()
		return UIController.HasOpenWindow() or (CityController.IsOpen())
	end,
	-- Aide : « Montrer la prochaine amélioration » rallume la flèche guide.
	showGuide = function()
		UIController.SetSetting("guideArrow", true)
		PadController.SetGuideEnabled(true)
	end,
	nextUpgrade = PadController.NextText,
	-- Aide : les fiches de ce que le joueur regarde passent en tête.
	context = function()
		return {
			tab = UIController.CurrentTab(),
			inCity = CityController.InCity(),
			driving = CarController.DrivenSeat() ~= nil,
		}
	end,
})
-- Matchs en direct au stade : annonce « Regarder » et entrée automatique près d'un stade.
start("LiveMatchController", LiveMatchController.Init)
start("NpcController", NpcController.Init) -- PNJ : supporters, joueurs, gardiens, passants
start("SoundController", function()
	SoundController.Init()
	-- Son de clic sur tous les boutons (menus, replay, tutoriel…).
	local playerGui = UIController.GetScreenGui().Parent
	if playerGui then
		SoundController.HookButtons(playerGui)
	end
end)

-- Liens entre les contrôleurs ---------------------------------------------

UIController.OnMenuOpened = function()
	CameraController.EnterManagementView()
	TutorialController.Signal("OpenMenu")
end

UIController.OnMenuClosed = function()
	CameraController.ExitManagementView()
end

UIController.OnTabOpened = function(tabId)
	if tabId == "Squad" then
		TutorialController.Signal("CheckSquad")
	end
end

UIController.OnMatchResultClosed = function()
	TutorialController.Signal("SeeRewards")
end

UIController.OnSettingChanged = function(settingId, value)
	if settingId == "managementCamera" then
		CameraController.SetEnabled(value)
	elseif settingId == "showTutorial" then
		TutorialController.SetVisible(value)
	elseif settingId == "volume" then
		SoundController.SetVolume(value)
	elseif settingId == "music" then
		SoundController.SetMusicEnabled(value)
	elseif settingId == "weatherEffects" then
		WeatherController.SetEffectsEnabled(value)
	elseif settingId == "guideArrow" then
		PadController.SetGuideEnabled(value)
	elseif settingId == "details" then
		DetailController.SetEnabled(value)
		TrafficController.SetDetails(value)
		NpcController.SetDetailsEnabled(value)
	end
end

UIController.OnLanguageChanged = function()
	TutorialController.RefreshLanguage()
	WorldTextController.RefreshAll()
	CityController.Refresh()
	pcall(PadController.RefreshLanguage)
	pcall(DiscoveryController.Refresh)
end

-- Ambiance du replay 3D : public, clameur et son de but.
MatchReplayController.OnStart = function(crowdLevel, spectator, slotIndex)
	SoundController.StartMatch(crowdLevel, spectator)
	pcall(NpcController.MatchDay, slotIndex) -- les supporters rejoignent les tribunes
	pcall(WeatherController.SetMatchMode, true) -- projecteurs du match
end
MatchReplayController.OnGoal = function(side, _spectator, slotIndex)
	SoundController.Goal()
	pcall(NpcController.Cheer, slotIndex, side) -- les supporters autour du stade fêtent le but
end
MatchReplayController.OnEnd = function()
	SoundController.EndMatch()
	pcall(WeatherController.SetMatchMode, false)
end

-- Messages du serveur ------------------------------------------------------

local function onProfile(profile)
	UIController.SetProfile(profile)
	CityController.SetProfile(profile)
	TutorialController.Update(profile)
	pcall(PadController.SetProfile, profile)
	pcall(DiscoveryController.SetProfile, profile)
end

Net.Get("ProfileUpdated").OnClientEvent:Connect(onProfile)
Net.Get("ClubsUpdated").OnClientEvent:Connect(UIController.SetClubs)
-- Match : d'abord le replay 3D sur le terrain du club, puis la fenêtre de
-- résultat (tout de suite si le replay ne peut pas se lancer, ou pour un défi).
Net.Get("MatchResult").OnClientEvent:Connect(function(result)
	if type(result) == "table" and result.replay then
		UIController.SetMenuOpen(false)
		local started = MatchReplayController.Play(result.replay, {
			onDone = function()
				UIController.ShowMatchResult(result)
			end,
		})
		if started then
			return
		end
	end
	UIController.ShowMatchResult(result)
end)
-- Match en direct d'un autre club : les visiteurs proches du terrain le
-- regardent tout de suite ; les autres peuvent venir (« Regarder »).
Net.Get("MatchReplay").OnClientEvent:Connect(LiveMatchController.OnReplay)
Net.Get("LiveMatchesUpdated").OnClientEvent:Connect(LiveMatchController.SetList)
LiveMatchController.OnChanged = UIController.OnLiveMatchesChanged
UIController.LiveMatches = LiveMatchController.Entries
UIController.WatchLiveMatch = LiveMatchController.Watch
Net.Get("Notify").OnClientEvent:Connect(function(message, kind)
	UIController.Notify(message, kind)
	if kind == "success" then
		SoundController.Play("Piece")
	end
end)
Net.Get("ChallengeUpdated").OnClientEvent:Connect(UIController.SetChallenges)
Net.Get("TournamentUpdated").OnClientEvent:Connect(UIController.SetTournament)
Net.Get("LeaderboardUpdated").OnClientEvent:Connect(UIController.SetLeaderboard)
Net.Get("MarketUpdated").OnClientEvent:Connect(UIController.SetMarket)

-- État initial (si le profil était déjà chargé avant ce script).
task.spawn(function()
	local ok, snapshot = pcall(function()
		return Net.Get("GetSnapshot"):InvokeServer()
	end)
	if ok and snapshot then
		onProfile(snapshot)
	end
end)
