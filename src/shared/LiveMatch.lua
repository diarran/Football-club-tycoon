--[[
	LiveMatch
	Matchs en direct au stade : règles communes au serveur (LiveMatchService)
	et au client (MatchReplayController, onglet Matchs).

	- Un match « en direct » est le replay 3D d'un match qui vient d'être joué,
	  rejoué en temps réel sur le terrain du club hôte. Tous les joueurs du
	  serveur le voient au même moment : le serveur donne le temps écoulé,
	  chaque client démarre le replay à cet instant (aucun flux continu).
	- Aucune donnée sauvegardée, aucun effet sur le résultat ni sur l'argent.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local MatchReplay = require(Shared:WaitForChild("MatchReplay"))
local WorldConfig = require(Shared:WaitForChild("WorldConfig"))

local LiveMatch = {}

LiveMatch.MIN_REMAINING = 3 -- on ne rejoint plus un match à moins de 3 s de la fin
LiveMatch.WATCH_COOLDOWN = 2 -- secondes entre deux demandes « Regarder »
LiveMatch.ANNOUNCE_COOLDOWN = 45 -- une annonce « en direct » au plus toutes les 45 s
LiveMatch.ANNOUNCE_SECONDS = 9 -- durée d'affichage de l'annonce
LiveMatch.AUTO_JOIN_SECONDS = 1.5 -- vérification « je suis près d'un stade en direct »
LiveMatch.KINDS = { league = true, cup = true, euro = true }

-- Durée totale d'un replay (0 s'il est invalide).
function LiveMatch.Duration(replay): number
	local timeline = type(replay) == "table" and replay.timeline
	return if type(timeline) == "table" and type(timeline.duration) == "number" then timeline.duration else 0
end

-- Le replay peut-il passer en direct ?
function LiveMatch.IsValid(replay): boolean
	return type(replay) == "table"
		and type(replay.slotIndex) == "number"
		and WorldConfig.SLOTS[replay.slotIndex] ~= nil
		and LiveMatch.Duration(replay) > 0
end

-- Secondes restantes (0 = terminé ou impossible à rejoindre).
function LiveMatch.Remaining(replay, elapsed: number): number
	return math.max(0, LiveMatch.Duration(replay) - (tonumber(elapsed) or 0))
end

function LiveMatch.CanJoin(replay, elapsed: number): boolean
	return LiveMatch.IsValid(replay) and LiveMatch.Remaining(replay, elapsed) > LiveMatch.MIN_REMAINING
end

-- Résumé léger envoyé à tous (onglet Matchs, annonce) : jamais le replay entier.
function LiveMatch.Summary(entry, elapsed: number)
	local replay = entry.replay
	local timeline = replay.timeline
	local t = math.clamp(tonumber(elapsed) or 0, 0, LiveMatch.Duration(replay))
	local home, away = MatchReplay.ScoreAt(timeline, t)
	return {
		id = entry.id,
		slotIndex = replay.slotIndex,
		homeName = tostring(replay.homeName or "?"),
		awayName = tostring(replay.awayName or "?"),
		home = home,
		away = away,
		minute = MatchReplay.MinuteAt(timeline, t),
		remaining = LiveMatch.Remaining(replay, t),
		kind = if LiveMatch.KINDS[entry.kind] then entry.kind else "league",
		host = entry.hostUserId,
		watchers = entry.watcherCount or 0,
	}
end

-- Endroit où se placer pour regarder : au bord du terrain, côté tribune
-- principale (nord), en face du rond central, tourné vers la pelouse.
function LiveMatch.WatchSpot(slotIndex: number): CFrame
	local layout = WorldConfig.LAYOUT.Pitch
	local origin = WorldConfig.getPlotCFrame(slotIndex) * CFrame.new(layout.x, WorldConfig.PLOT_GROUND_TOP, layout.z)
	local halfW = WorldConfig.PITCH_SIZE.Y / 2
	local spot = origin * Vector3.new(12, 3.5, halfW + WorldConfig.PITCH_RUNOFF * 0.5)
	local target = origin * Vector3.new(0, 3.5, 0)
	return CFrame.lookAt(spot, target)
end

return LiveMatch
