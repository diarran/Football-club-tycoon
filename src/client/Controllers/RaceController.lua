--[[
	RaceController
	Courses de voitures côté client (règles et vérifications : RaceService) :
	  - bouton « Courses » à côté du compteur de vitesse quand on conduit sa voiture
	    (il ouvre la fenêtre des circuits de CityController) ;
	  - bannière en haut de l'écran : course qui se prépare (Rejoindre / Quitter /
	    Départ !), puis pendant la course : point de passage, place et chrono ;
	  - gros compte à rebours 3, 2, 1, Partez ! ;
	  - repère lumineux sur le prochain point de passage (2 Parts locales, sans
	    collision : rien à calculer pour le moteur physique) ;
	  - tableau des résultats à l'arrivée.
	Le client n'envoie que des demandes (RequestRace).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Net = require(Shared.Net)
local Race = require(Shared.Race)

local player = Players.LocalPlayer

local RaceController = {}

RaceController.BANNER_LEFT = 368 -- juste après le cadre du club (UIController : HUD)

local COLORS = {
	panel = Color3.fromRGB(20, 21, 26),
	card = Color3.fromRGB(36, 38, 46),
	gold = Color3.fromRGB(212, 175, 55),
	text = Color3.fromRGB(240, 244, 250),
	muted = Color3.fromRGB(160, 166, 180),
	accent = Color3.fromRGB(46, 170, 90),
	danger = Color3.fromRGB(170, 50, 50),
}

local gui, banner, bannerText, joinButton, leaveButton, startButton, bigText, raceButton
local results, resultsBody
local marker = nil -- { disc, beam }
local state = { phase = "idle" }
local receivedAt = 0
local openCity = nil -- branché par Main (CityController.Open)
local carCheck = nil -- branché par Main (CarController.DrivenSeat)

local function T(key: string, params: { [string]: any }?): string
	return Locale.T(Locale.ForPlayer(player), key, params)
end

local function create(className: string, props, children)
	local instance = Instance.new(className)
	for key, value in props or {} do
		if key ~= "Parent" then
			instance[key] = value
		end
	end
	for _, child in children or {} do
		child.Parent = instance
	end
	if props and props.Parent then
		instance.Parent = props.Parent
	end
	return instance
end

local function corner(radius: number?)
	return create("UICorner", { CornerRadius = UDim.new(0, radius or 10) })
end

local function button(name: string, text: string, onClick, color: Color3?)
	local b = create("TextButton", {
		Name = name,
		AutoButtonColor = true,
		BackgroundColor3 = color or COLORS.gold,
		Font = Enum.Font.GothamBold,
		Text = text,
		TextColor3 = if color then COLORS.text else COLORS.panel,
		TextScaled = true,
		Size = UDim2.new(0, 110, 0, 40),
	}, {
		corner(8),
		create("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 10 }),
		create("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }),
	})
	b.Activated:Connect(onClick)
	return b
end

local function request(action: string, arg: any?)
	Net.Get("RequestRace"):FireServer(action, arg)
end

--------------------------------------------------------------------------------
-- Lecture de l'état
--------------------------------------------------------------------------------

local function me()
	if type(state.racers) ~= "table" then
		return nil
	end
	for _, r in state.racers do
		if r.userId == player.UserId then
			return r
		end
	end
	return nil
end

local function since(): number
	return os.clock() - receivedAt
end

local function circuitName(): string
	return if state.circuit then T("race.circuit." .. state.circuit) else ""
end

function RaceController.GetState()
	return state
end

--------------------------------------------------------------------------------
-- Repère du prochain point de passage
--------------------------------------------------------------------------------

local function clearMarker()
	if marker then
		marker.disc:Destroy()
		marker.beam:Destroy()
		marker = nil
	end
end

local function showMarker(point, last: boolean)
	local pos = Race.CheckpointWorld(point)
	if not marker then
		local disc = Instance.new("Part")
		disc.Name = "RaceCheckpoint"
		disc.Shape = Enum.PartType.Cylinder
		disc.Material = Enum.Material.Neon
		disc.Transparency = 0.55
		local beam = Instance.new("Part")
		beam.Name = "RaceBeam"
		beam.Material = Enum.Material.Neon
		beam.Transparency = 0.6
		for _, part in { disc, beam } do
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.CastShadow = false
			part.Parent = Workspace
		end
		marker = { disc = disc, beam = beam }
	end
	local color = if last then Color3.fromRGB(240, 240, 240) else COLORS.gold
	marker.disc.Color = color
	marker.beam.Color = color
	marker.disc.Size = Vector3.new(0.3, point.r * 2, point.r * 2)
	marker.disc.CFrame = CFrame.new(pos + Vector3.new(0, 0.35, 0)) * CFrame.Angles(0, 0, math.rad(90))
	marker.beam.Size = Vector3.new(2, 40, 2)
	marker.beam.CFrame = CFrame.new(pos + Vector3.new(0, 20, 0))
end

--------------------------------------------------------------------------------
-- Affichage
--------------------------------------------------------------------------------

local function showResults()
	if not results then
		return
	end
	for _, child in resultsBody:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	local list = table.clone(state.racers or {})
	table.sort(list, function(a, b)
		return (a.position or 99) < (b.position or 99)
	end)
	for i, r in list do
		local text
		if r.finished then
			text = T("race.result.line", { position = r.position or i, name = r.name, time = Race.FormatTime(r.time) })
			if r.reward then
				text ..= "  +" .. tostring(r.reward) .. " FC"
			end
		else
			text = T("race.result.out", { name = r.name })
		end
		create("TextLabel", {
			Name = "Result" .. i,
			BackgroundTransparency = 1,
			Font = if r.userId == player.UserId then Enum.Font.GothamBold else Enum.Font.Gotham,
			Text = text,
			TextColor3 = if r.userId == player.UserId then COLORS.gold else COLORS.text,
			TextSize = 17,
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 0, 26),
			LayoutOrder = i,
			Parent = resultsBody,
		})
	end
	if not state.paid then
		create("TextLabel", {
			Name = "ResultPractice",
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = T("race.result.practice", { min = Race.MIN_RACERS_REWARD }),
			TextColor3 = COLORS.muted,
			TextSize = 15,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 0, 40),
			LayoutOrder = 99,
			Parent = resultsBody,
		})
	end
	results.Visible = true
end

-- Textes qui bougent (chronos) : appelé ~10 fois par seconde.
function RaceController.Update()
	if not banner then
		return
	end
	local mine = me()
	local phase = state.phase
	local driving = carCheck ~= nil and carCheck() ~= nil
	if raceButton then
		raceButton.Visible = driving and (phase == "idle" or phase == "done")
	end
	banner.Visible = false
	bigText.Visible = false
	joinButton.Visible = false
	leaveButton.Visible = false
	startButton.Visible = false
	if phase == "lobby" then
		local left = math.max(0, math.ceil((state.lobbyLeft or 0) - since()))
		local count = #(state.racers or {})
		banner.Visible = true
		if mine then
			bannerText.Text = T("race.banner.waiting", { circuit = circuitName(), count = count, max = Race.MAX_RACERS, seconds = left })
			leaveButton.Visible = true
			startButton.Visible = state.hostId == player.UserId
		else
			bannerText.Text = T("race.banner.invite", { host = state.host or "?", circuit = circuitName(), count = count, max = Race.MAX_RACERS, seconds = left })
			joinButton.Visible = count < Race.MAX_RACERS
		end
	elseif phase == "countdown" and mine then
		local left = (state.startsIn or 0) - since()
		bigText.Visible = true
		bigText.Text = if left > 0 then tostring(math.ceil(left)) else T("race.go")
	elseif phase == "racing" and mine then
		local elapsed = (state.elapsed or 0) + since()
		if elapsed < 1 then
			bigText.Visible = true
			bigText.Text = T("race.go")
		end
		banner.Visible = true
		local circuit = Race.GetCircuit(state.circuit)
		local total = circuit and #circuit.checkpoints or 0
		if mine.finished then
			bannerText.Text = T("race.banner.finished", { position = mine.position or 1, time = Race.FormatTime(mine.time) })
		elseif mine.out then
			bannerText.Text = T("race.banner.out")
		else
			bannerText.Text = T("race.banner.racing", {
				cp = mine.cp or 0,
				total = total,
				position = mine.position or 1,
				count = #(state.racers or {}),
				time = Race.FormatTime(elapsed),
			})
			leaveButton.Visible = true
		end
	end
end

-- Nouvel état reçu du serveur.
function RaceController.OnState(newState)
	if type(newState) ~= "table" then
		return
	end
	state = newState
	receivedAt = os.clock()
	local mine = me()
	if state.phase == "done" and mine then
		clearMarker()
		showResults()
	elseif state.phase == "racing" and mine and not mine.finished and not mine.out then
		local circuit = Race.GetCircuit(state.circuit)
		local point = circuit and circuit.checkpoints[(mine.cp or 0) + 1]
		if point then
			showMarker(point, (mine.cp or 0) + 1 == #circuit.checkpoints)
		else
			clearMarker()
		end
	elseif state.phase == "countdown" and mine then
		local circuit = Race.GetCircuit(state.circuit)
		if circuit then
			showMarker(circuit.checkpoints[1], false)
		end
	else
		clearMarker()
	end
	RaceController.Update()
end

local function build(parent: Instance)
	-- Bannière à droite du cadre du club (HUD : x 76 à 356) : rien ne se cache,
	-- même sur un téléphone à l'horizontale ou un écran de 1280 px.
	banner = create("Frame", {
		Name = "RaceBanner",
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.fromOffset(RaceController.BANNER_LEFT, 12),
		Size = UDim2.new(1, -(RaceController.BANNER_LEFT + 12), 0, 56),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.1,
		Visible = false,
		Parent = parent,
	}, {
		corner(12),
		create("UISizeConstraint", { MaxSize = Vector2.new(640, 56) }),
		create("UIStroke", { Color = COLORS.gold, Thickness = 2 }),
	})
	bannerText = create("TextLabel", {
		Name = "Text",
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = "",
		TextColor3 = COLORS.text,
		TextScaled = true,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -250, 1, -12),
		Parent = banner,
	}, { create("UITextSizeConstraint", { MaxTextSize = 17, MinTextSize = 10 }) })
	local buttons = create("Frame", {
		Name = "Buttons",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.new(0, 230, 0, 40),
		Parent = banner,
	}, {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			Padding = UDim.new(0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	joinButton = button("RaceJoin", T("race.join"), function()
		request("join")
	end)
	startButton = button("RaceStart", T("race.start"), function()
		request("start")
	end, COLORS.accent)
	leaveButton = button("RaceLeave", T("race.leave"), function()
		request("leave")
	end, COLORS.danger)
	joinButton.Parent = buttons
	startButton.Parent = buttons
	leaveButton.Parent = buttons

	bigText = create("TextLabel", {
		Name = "RaceCountdown",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.38),
		Size = UDim2.fromOffset(320, 120),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBlack,
		Text = "",
		TextColor3 = COLORS.gold,
		TextStrokeTransparency = 0.3,
		TextScaled = true,
		Visible = false,
		Parent = parent,
	})

	raceButton = button("RaceMenuButton", T("race.menu"), function()
		if openCity then
			openCity("race")
		end
	end)
	raceButton.AnchorPoint = Vector2.new(0, 1)
	raceButton.Position = UDim2.new(0.5, 84, 1, -16)
	raceButton.Visible = false
	raceButton.Parent = parent

	results = create("Frame", {
		Name = "RaceResults",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.6),
		BackgroundColor3 = COLORS.panel,
		Visible = false,
		ZIndex = 5,
		Parent = parent,
	}, {
		corner(14),
		create("UISizeConstraint", { MaxSize = Vector2.new(460, 380) }),
		create("UIStroke", { Color = COLORS.gold, Thickness = 2 }),
		create("TextLabel", {
			Name = "Title",
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			Text = T("race.result.title"),
			TextColor3 = COLORS.gold,
			TextScaled = true,
			Position = UDim2.fromOffset(14, 10),
			Size = UDim2.new(1, -80, 0, 34),
		}),
	})
	local close = button("RaceResultsClose", "X", function()
		results.Visible = false
	end, COLORS.card)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -10, 0, 8)
	close.Size = UDim2.fromOffset(44, 44)
	close.Parent = results
	resultsBody = create("ScrollingFrame", {
		Name = "Body",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(14, 56),
		Size = UDim2.new(1, -28, 1, -66),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		BorderSizePixel = 0,
		Parent = results,
	}, {
		create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
end

-- options.openCity(kind) ouvre une fenêtre de CityController ; options.drivenSeat() = siège conduit.
function RaceController.Init(parent: Instance, options)
	gui = parent
	options = options or {}
	openCity = options.openCity
	carCheck = options.drivenSeat
	build(gui)
	Net.Get("RaceUpdated").OnClientEvent:Connect(function(newState)
		local ok, err = pcall(RaceController.OnState, newState)
		if not ok then
			warn("[Course] " .. tostring(err))
		end
	end)
	local acc = 0
	local signal = RunService.Heartbeat
	signal:Connect(function(dt)
		acc += dt
		if acc < 0.1 then
			return
		end
		acc = 0
		local ok, err = pcall(RaceController.Update)
		if not ok then
			warn("[Course] " .. tostring(err))
		end
	end)
end

return RaceController
