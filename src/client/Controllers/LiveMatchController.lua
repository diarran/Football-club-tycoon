--[[
	LiveMatchController
	Matchs en direct au stade, côté client.

	- Garde les matchs en cours sur le serveur (liste légère + replays reçus).
	- Annonce discrète « 🔴 En direct : A 1-0 B » avec un bouton « Regarder »
	  (au plus une annonce toutes les 45 s, jamais pour son propre match).
	- En passant près d'un stade où un match est en cours, le joueur le voit
	  tout de suite, au bon moment du match (vérifié toutes les 1,5 s, rien à
	  calculer le reste du temps : bon pour les téléphones).
	- Le bouton « Regarder » demande au serveur de nous placer au bord du
	  terrain ; le serveur renvoie le replay au bon instant.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LiveMatch = require(Shared:WaitForChild("LiveMatch"))
local Locale = require(Shared:WaitForChild("Locale"))
local MatchReplay = require(Shared:WaitForChild("MatchReplay"))
local Net = require(Shared:WaitForChild("Net"))

local MatchReplayController = require(script.Parent:WaitForChild("MatchReplayController"))

local player = Players.LocalPlayer

local LiveMatchController = {}

-- Rappel branché par Main.client.lua : la liste a changé (onglet Matchs).
LiveMatchController.OnChanged = nil -- function()

local clock = 0 -- secondes depuis le démarrage (avancé par Heartbeat)
local replays = {} -- [liveId] = { replay, startedAt (clock) }
local summaries = {} -- liste reçue du serveur : { summary, receivedAt (clock) }
local announced = {} -- [liveId] = true
local lastAnnounceAt = -math.huge
local autoTimer = 0
local announceGui = nil -- { gui, label, button, slot, hideAt }

local function T(key: string, params: { [string]: any }?): string
	return Locale.T(Locale.ForPlayer(player), key, params)
end

local function forget()
	for id, entry in replays do
		if clock - entry.startedAt > LiveMatch.Duration(entry.replay) + 1 then
			replays[id] = nil
		end
	end
end

-- Annonce ------------------------------------------------------------------

local function getAnnounce()
	if announceGui and announceGui.gui.Parent then
		return announceGui
	end
	local playerGui = player:FindFirstChild("PlayerGui")
	if not playerGui then
		return nil
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "LiveMatchGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 4
	gui.Enabled = false
	gui.Parent = playerGui

	local frame = Instance.new("Frame")
	frame.Name = "Announce"
	frame.Size = UDim2.new(0, 360, 0, 44)
	frame.Position = UDim2.new(0.5, 0, 0, 62)
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.BackgroundColor3 = Color3.fromRGB(15, 20, 30)
	frame.BackgroundTransparency = 0.1
	frame.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = frame

	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.new(1, -132, 1, -8)
	label.Position = UDim2.new(0, 10, 0, 4)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = ""
	label.Parent = frame

	local button = Instance.new("TextButton")
	button.Name = "Watch"
	button.Size = UDim2.new(0, 116, 1, -8)
	button.Position = UDim2.new(1, -4, 0, 4)
	button.AnchorPoint = Vector2.new(1, 0)
	button.BackgroundColor3 = Color3.fromRGB(220, 50, 60)
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Font = Enum.Font.GothamBold
	button.TextScaled = true
	button.Text = ""
	button.Parent = frame
	local corner2 = Instance.new("UICorner")
	corner2.CornerRadius = UDim.new(0, 8)
	corner2.Parent = button

	announceGui = { gui = gui, label = label, button = button }
	button.Activated:Connect(function()
		local slot = announceGui.slot
		gui.Enabled = false
		if slot then
			LiveMatchController.Watch(slot)
		end
	end)
	return announceGui
end

local function scoreText(summary): string
	return ("%s %d-%d %s"):format(summary.homeName, summary.home, summary.away, summary.awayName)
end

local function announce(summary)
	if clock - lastAnnounceAt < LiveMatch.ANNOUNCE_COOLDOWN then
		return
	end
	if MatchReplayController.IsPlaying() then
		return -- il regarde déjà un match (le sien ou un autre)
	end
	local a = getAnnounce()
	if not a then
		return
	end
	lastAnnounceAt = clock
	a.slot = summary.slotIndex
	a.hideAt = clock + LiveMatch.ANNOUNCE_SECONDS
	a.label.Text = "🔴 " .. T("live.announce", { match = scoreText(summary) })
	a.button.Text = "📺 " .. T("live.watch")
	a.gui.Enabled = true
end

-- Liste et replays -----------------------------------------------------------

-- Replay reçu du serveur (début d'un match d'un autre club, ou « Regarder »).
function LiveMatchController.OnReplay(replay, elapsed, watch)
	if type(replay) ~= "table" then
		return false
	end
	elapsed = tonumber(elapsed) or 0
	if type(replay.liveId) == "number" then
		replays[replay.liveId] = { replay = replay, startedAt = clock - elapsed }
	end
	return MatchReplayController.Play(replay, { spectator = true, startAt = elapsed, watch = watch == true })
end

function LiveMatchController.SetList(list)
	if type(list) ~= "table" then
		return
	end
	summaries = {}
	local ids = {}
	for _, summary in list do
		if type(summary) == "table" and type(summary.slotIndex) == "number" and type(summary.id) == "number" then
			table.insert(summaries, { summary = summary, receivedAt = clock })
			ids[summary.id] = true
			if not announced[summary.id] then
				announced[summary.id] = true
				if summary.host ~= player.UserId then
					announce(summary)
				end
			end
		end
	end
	-- Le match qu'on regarde n'est plus en direct (club parti, nouveau match).
	local watching = MatchReplayController.LiveId()
	if watching and not ids[watching] then
		local entry = replays[watching]
		local ended = entry and clock - entry.startedAt >= LiveMatch.Duration(entry.replay) - 0.5
		if not ended then
			MatchReplayController.StopLive(watching)
		end
	end
	if LiveMatchController.OnChanged then
		pcall(LiveMatchController.OnChanged)
	end
end

-- Matchs en cours (onglet Matchs), score et minute recalculés à l'instant.
function LiveMatchController.Entries()
	local list = {}
	for _, item in summaries do
		local s = item.summary
		local age = clock - item.receivedAt
		local remaining = (tonumber(s.remaining) or 0) - age
		if remaining > LiveMatch.MIN_REMAINING then
			local home, away, minute = s.home, s.away, s.minute
			local known = replays[s.id]
			if known then
				local t = clock - known.startedAt
				home, away = MatchReplay.ScoreAt(known.replay.timeline, t)
				minute = MatchReplay.MinuteAt(known.replay.timeline, t)
			end
			table.insert(list, {
				slotIndex = s.slotIndex,
				id = s.id,
				homeName = s.homeName,
				awayName = s.awayName,
				home = home,
				away = away,
				minute = minute,
				kind = s.kind,
				mine = s.host == player.UserId,
				watching = MatchReplayController.LiveId() == s.id,
			})
		end
	end
	return list
end

function LiveMatchController.Watch(slotIndex: number)
	Net.Get("RequestWatchMatch"):FireServer(slotIndex)
end

-- Boucle légère : annonce qui disparaît, entrée automatique près d'un stade.
function LiveMatchController.Step(dt: number)
	clock += dt
	if announceGui and announceGui.gui.Enabled and clock >= (announceGui.hideAt or 0) then
		announceGui.gui.Enabled = false
	end
	autoTimer += dt
	if autoTimer < LiveMatch.AUTO_JOIN_SECONDS then
		return
	end
	autoTimer = 0
	forget()
	if MatchReplayController.IsPlaying() then
		return
	end
	for _, entry in replays do
		local elapsed = clock - entry.startedAt
		if LiveMatch.CanJoin(entry.replay, elapsed) then
			-- Play vérifie la distance au terrain et les matchs quittés.
			if MatchReplayController.Play(entry.replay, { spectator = true, startAt = elapsed }) then
				if announceGui then
					announceGui.gui.Enabled = false
				end
				return
			end
		end
	end
end

function LiveMatchController.IsAnnouncing(): boolean
	return announceGui ~= nil and announceGui.gui.Enabled == true
end

function LiveMatchController.Init()
	if RunService.Heartbeat then
		RunService.Heartbeat:Connect(function(dt)
			local ok, err = pcall(LiveMatchController.Step, dt)
			if not ok then
				warn("[Direct] " .. tostring(err))
			end
		end)
	end
end

return LiveMatchController
