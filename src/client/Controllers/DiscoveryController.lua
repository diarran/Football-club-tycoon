--[[
	DiscoveryController
	« Nouveautés » côté client (shared/Discovery.lua, DiscoveryService) :
	  - bouton « ✨ Nouveautés » au-dessus de « Club », avec une pastille
	    (nouveautés pas encore vues + primes à récupérer) ;
	  - petite carte en haut à droite quand une découverte se débloque
	    (« Y aller » / « Plus tard ») ou quand elle est réussie (« Récupérer »).
	    Une seule carte à la fois, au plus une nouvelle toutes les 3 minutes,
	    jamais pendant le tutoriel ni pendant un match. Coupable dans le panneau ;
	  - panneau qui liste toutes les découvertes (cadenas + condition,
	    « Y aller », prime, « ✓ Fait ») ;
	  - repère sur la carte (BillboardGui au-dessus du guichet visé, avec la
	    distance) après « Y aller », retiré une fois arrivé ou la découverte faite.
	Le même panneau a un onglet « ❓ Aide » (shared/Help.lua) : courte FAQ et
	une fiche par système, celles du contexte (onglet ouvert, ville, voiture)
	en tête et ouvertes. Pas de second bouton sur l'écran : on y entre par
	« ✨ Nouveautés » (le panneau s'ouvre sur l'Aide quand il n'y a rien de neuf).
	Le client n'envoie que des demandes (RequestDiscovery, RequestCity) :
	primes et conditions sont vérifiées par le serveur.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Discovery = require(Shared.Discovery)
local Divisions = require(Shared.Divisions)
local Help = require(Shared.Help)
local Locale = require(Shared.Locale)
local Net = require(Shared.Net)

local player = Players.LocalPlayer

local DiscoveryController = {}

local COLORS = {
	panel = Color3.fromRGB(20, 21, 26),
	card = Color3.fromRGB(36, 38, 46),
	gold = Color3.fromRGB(212, 175, 55),
	text = Color3.fromRGB(240, 244, 250),
	muted = Color3.fromRGB(160, 166, 180),
	disabled = Color3.fromRGB(80, 84, 96),
	accent = Color3.fromRGB(46, 170, 90),
	red = Color3.fromRGB(210, 60, 60),
}

-- Arrivé à moins de cette distance du guichet visé : le repère disparaît.
local ARRIVED_DISTANCE = 14
local MARKER_SECONDS = 180

local gui, hudButton, badge, cardFrame, cardTitle, cardText, cardMain, cardLater, panel, list
local hooks = {}
local profile = nil
local snapshot = nil -- profile.discovery
local cardItem = nil -- { id, kind = "new" | "ready" } affichée
local lastCardAt = -math.huge
local lastStates = nil -- états au dernier profil (repère des découvertes qui viennent d'être réussies)
local readyQueue = {} -- découvertes réussies à annoncer
local tracked = nil -- { id, counter } repère sur la carte
local marker, markerLabel
local view = "news" -- « news » (Nouveautés) ou « help » (Aide)
local viewChosen = false -- le joueur a choisi un onglet du panneau lui-même
local expanded = {} -- fiches d'aide ouvertes / fermées à la main ([id] = bool)
local helpContext = nil -- contexte au moment de l'ouverture de l'Aide
local renderedHelpLang = nil -- l'Aide n'est reconstruite que si la langue change
local switchNews, switchHelp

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

local function padding(px: number)
	return create("UIPadding", {
		PaddingTop = UDim.new(0, px),
		PaddingBottom = UDim.new(0, px),
		PaddingLeft = UDim.new(0, px),
		PaddingRight = UDim.new(0, px),
	})
end

local function label(text: string, props)
	local base = {
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = text,
		TextColor3 = COLORS.text,
		TextSize = 16,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 20),
		AutomaticSize = Enum.AutomaticSize.Y,
	}
	for key, value in props or {} do
		base[key] = value
	end
	return create("TextLabel", base)
end

local function button(name: string, text: string, onClick, props)
	local base = {
		Name = name,
		AutoButtonColor = true,
		BackgroundColor3 = COLORS.accent,
		Font = Enum.Font.GothamBold,
		Text = text,
		TextColor3 = COLORS.text,
		TextSize = 16,
		TextScaled = true,
		Size = UDim2.new(0, 130, 0, 44), -- 44 px : confortable au doigt
	}
	for key, value in props or {} do
		base[key] = value
	end
	local instance = create("TextButton", base, {
		corner(8),
		create("UITextSizeConstraint", { MaxTextSize = base.TextSize, MinTextSize = 10 }),
		create("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }),
	})
	instance.Activated:Connect(onClick)
	return instance
end

local function request(action: string, arg)
	Net.Get("RequestDiscovery"):FireServer(action, arg)
end

local function itemById(id: string)
	if type(snapshot) ~= "table" or type(snapshot.list) ~= "table" then
		return nil
	end
	for _, item in snapshot.list do
		if item.id == id then
			return item
		end
	end
	return nil
end

local function name(id: string): string
	return T("discovery." .. id .. ".title")
end

-- Texte d'une découverte, avec le vrai nom du bouton ou de l'onglet (même langue).
local function textFor(id: string): string
	local entry = Discovery.Get(id)
	local go = entry and entry.go or {}
	return T("discovery." .. id .. ".text", {
		button = if go.car then T("city.hud.car") else T("city.hud.city"),
		tab = if go.tab then T("tab." .. go.tab) else "",
	})
end

local function lockText(item): string
	local entry = Discovery.Get(item.id)
	local rule = entry and entry.unlock or {}
	if item.lock == "division" and rule.division then
		local division = Divisions.Get(rule.division)
		return T("discovery.lock.division", { tier = division and division.tier or rule.division })
	elseif item.lock == "played" then
		return T("discovery.lock.played", { n = rule.played or 0 })
	elseif item.lock == "after" and rule.after then
		return T("discovery.lock.after", { name = name(rule.after) })
	end
	return T("discovery.lock.tutorial")
end

-- Pendant le tutoriel (et sans profil), rien n'est montré.
local function active(): boolean
	if type(profile) ~= "table" or type(snapshot) ~= "table" then
		return false
	end
	local tutorial = profile.tutorial
	return not (type(tutorial) == "table" and not tutorial.completed)
end

-- Repère sur la carte -----------------------------------------------------

-- Le serveur publie la position de chaque guichet (attribut « CityCounter_<kind> »
-- de Workspace) : avec le chargement progressif du décor (StreamingEnabled), le
-- guichet lointain n'existe pas encore chez le client. Le repère se pose alors
-- sur un petit point invisible local, et on évite de parcourir tout le monde.
local anchor: BasePart? = nil

local function anchorAt(position: Vector3): BasePart
	if not anchor or not anchor.Parent then
		local p = Instance.new("Part")
		p.Name = "DiscoveryAnchor"
		p.Size = Vector3.new(1, 1, 1)
		p.Transparency = 1
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Parent = workspace
		anchor = p
	end
	local a = anchor :: BasePart
	a.CFrame = CFrame.new(position)
	return a
end

local function findCounter(kind: string): BasePart?
	local published = workspace:GetAttribute("CityCounter_" .. kind)
	if typeof(published) == "Vector3" then
		return anchorAt(published)
	end
	for _, d in workspace:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("CityCounter") == kind then
			return d
		end
	end
	return nil
end

local function clearMarker()
	tracked = nil
	if marker then
		marker.Adornee = nil
		marker.Enabled = false
	end
end

local function track(id: string, counter: string, help: boolean?)
	local part = findCounter(counter)
	if not part then
		clearMarker()
		return
	end
	tracked = { id = id, counter = counter, part = part, at = os.clock(), help = help == true }
	if not marker then
		marker = create("BillboardGui", {
			Name = "DiscoveryMarker",
			AlwaysOnTop = true,
			Size = UDim2.fromOffset(190, 44),
			StudsOffset = Vector3.new(0, 7, 0),
			LightInfluence = 0,
		}, {})
		markerLabel = label("", {
			Name = "Text",
			BackgroundColor3 = COLORS.gold,
			BackgroundTransparency = 0.05,
			Font = Enum.Font.GothamBold,
			TextColor3 = COLORS.panel,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			AutomaticSize = Enum.AutomaticSize.None,
			TextScaled = true,
			Parent = marker,
		})
		corner(10).Parent = markerLabel
		marker.Parent = gui and gui.Parent or nil
	end
	marker.Adornee = part
	marker.Enabled = true
	DiscoveryController.UpdateMarker()
end

function DiscoveryController.UpdateMarker()
	if not tracked or not marker then
		return
	end
	local item = if tracked.help then nil else itemById(tracked.id)
	-- Le repère reste jusqu'à l'arrivée (même si la découverte vient d'être
	-- réussie en arrivant en ville), au plus MARKER_SECONDS.
	local gone = not tracked.help and (not item or item.state == "locked")
	if gone or not tracked.part.Parent or os.clock() - tracked.at > MARKER_SECONDS then
		clearMarker()
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local distance = if root then (root.CFrame.Position - tracked.part.CFrame.Position).Magnitude else nil
	if distance and distance < ARRIVED_DISTANCE then
		clearMarker()
		return
	end
	markerLabel.Text = T("discovery.marker", {
		name = if tracked.help then T("help." .. tracked.id .. ".title") else name(tracked.id),
		m = if distance then math.floor(distance + 0.5) else "?",
	})
end

function DiscoveryController.Tracked(): string?
	return tracked and tracked.id
end

-- « Y aller » ------------------------------------------------------------

local function goTo(id: string, go, help: boolean?)
	if go.city then
		local inCity = hooks.inCity and hooks.inCity()
		if not inCity then
			Net.Get("RequestCity"):FireServer("goto", "city")
		end
		track(id, go.city, help)
	elseif go.car then
		local out = profile and profile.city and profile.city.carOut
		if not out then
			Net.Get("RequestCity"):FireServer("spawnCar")
		end
	elseif go.guide and hooks.showGuide then
		-- Boutons au sol : la flèche guide se rallume vers la prochaine amélioration.
		hooks.showGuide()
	elseif go.tab and hooks.openTab then
		hooks.openTab(go.tab)
	end
	DiscoveryController.ClosePanel()
end

function DiscoveryController.Go(id: string)
	local entry = Discovery.Get(id)
	if entry then
		goTo(id, entry.go)
	end
end

-- « Y aller » d'une fiche d'aide (même chemin que les découvertes).
function DiscoveryController.GoHelp(id: string)
	local topic = Help.Get(id)
	if topic then
		goTo(id, topic.go, true)
	end
end

-- Carte « Nouveauté » ----------------------------------------------------

local function hideCard()
	cardItem = nil
	if cardFrame then
		cardFrame.Visible = false
	end
end

-- Carte cachée (sans être oubliée) pendant un match, une course, le menu
-- ou une fenêtre de la ville ouverte : elle ne couvre jamais leurs boutons.
local function blocked(): boolean
	return (hooks.busy and hooks.busy()) == true
		or (hooks.covered and hooks.covered()) == true
		or (panel ~= nil and panel.Visible == true)
end

-- Sous la bannière du tutoriel / des objectifs de départ (en haut au centre) :
-- sur téléphone ou tablette, elle s'étend jusque sous la carte.
local CARD_TOP = 72
local function placeCard()
	if not cardFrame or not gui then
		return
	end
	local top = CARD_TOP
	local tutorial = gui:FindFirstChild("Tutorial")
	if tutorial and tutorial.Visible == true then
		local ok, bottom = pcall(function()
			return tutorial.AbsolutePosition.Y + tutorial.AbsoluteSize.Y
		end)
		if ok and type(bottom) == "number" and bottom + 8 > top then
			top = math.floor(bottom + 8)
		end
	end
	cardFrame.Position = UDim2.new(1, -12, 0, top)
end

local function showCard(item, kind: string, again: boolean?)
	cardItem = { id = item.id, kind = kind }
	local entry = Discovery.Get(item.id)
	local icon = entry and entry.icon or "✨"
	if kind == "ready" then
		cardTitle.Text = T("discovery.readyTitle", { icon = icon, name = name(item.id) })
		cardText.Text = T("discovery.readyText")
		cardMain.Text = T("discovery.claim", { coins = item.reward })
		cardMain.BackgroundColor3 = COLORS.gold
		cardMain.TextColor3 = COLORS.panel
	else
		cardTitle.Text = T("discovery.cardTitle", { icon = icon, name = name(item.id) })
		cardText.Text = textFor(item.id) .. "\n" .. T("discovery.reward", { coins = item.reward })
		cardMain.Text = T("discovery.go")
		cardMain.BackgroundColor3 = COLORS.accent
		cardMain.TextColor3 = COLORS.text
	end
	cardLater.Text = T("discovery.later")
	placeCard()
	cardFrame.Visible = not blocked()
	if kind == "new" and not again then
		lastCardAt = os.clock()
		request("seen", item.id) -- plus jamais remontrée, même après reconnexion
	end
end

-- Choisit la carte à montrer (au plus une).
function DiscoveryController.MaybeShowCard()
	if not cardFrame or not active() then
		hideCard()
		return
	end
	if cardItem then
		local item = itemById(cardItem.id)
		local still = item
			and ((cardItem.kind == "ready" and item.state == "ready") or (cardItem.kind == "new" and item.state == "open"))
		if still then
			placeCard()
			cardFrame.Visible = not blocked()
			return
		end
		hideCard()
	end
	if blocked() then
		return
	end
	while #readyQueue > 0 do
		local item = itemById(table.remove(readyQueue, 1))
		if item and item.state == "ready" then
			showCard(item, "ready")
			return
		end
	end
	if os.clock() - lastCardAt < Discovery.CARD_GAP_SECONDS then
		return
	end
	local nextItem = Discovery.NextCard(snapshot)
	if nextItem then
		showCard(nextItem, "new")
	end
end

-- Panneau « Nouveautés » ---------------------------------------------------

local function statusText(item): string
	if item.state == "claimed" then
		return T("discovery.done")
	elseif item.state == "locked" then
		return "🔒 " .. lockText(item)
	end
	return T("discovery.reward", { coins = item.reward })
end

local function clearList()
	for _, child in list:GetChildren() do
		if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
			child:Destroy()
		end
	end
end

local function rowFrame(rowName: string, order: number)
	return create("Frame", {
		Name = rowName,
		BackgroundColor3 = COLORS.card,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = order,
		Parent = list,
	}, {
		corner(8),
		padding(8),
		create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
end

local renderPanel

-- Une fiche repliable : une ligne (bouton) ; ouverte, le texte et « Y aller ».
local function helpRow(id: string, order: number, title: string, body: string, isOpen: boolean, here: boolean, onGo)
	local row = rowFrame("Help_" .. id, order)
	local head = (if isOpen then "▾ " else "▸ ") .. title .. (if here then "  ·  " .. T("help.here") else "")
	button("HelpTopic_" .. id, head, function()
		expanded[id] = not isOpen
		renderedHelpLang = nil
		renderPanel()
	end, {
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundColor3 = if here then COLORS.gold else COLORS.panel,
		TextColor3 = if here then COLORS.panel else COLORS.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = row,
	})
	if isOpen then
		label(body, { Name = "Text", TextSize = 14, LayoutOrder = 2, Parent = row })
		if onGo then
			button("HelpGo_" .. id, T("discovery.go"), onGo, { LayoutOrder = 3, Parent = row })
		end
	end
end

local function renderHelp()
	local lang = Locale.ForPlayer(player)
	if renderedHelpLang == lang then
		return -- rien n'a changé : pas de reconstruction (léger sur téléphone)
	end
	renderedHelpLang = lang
	clearList()
	label(T("help.intro"), { TextColor3 = COLORS.muted, TextSize = 14, LayoutOrder = -1, Parent = list })
	-- Flèche guide vers la prochaine amélioration conseillée (boutons au sol).
	if hooks.showGuide then
		button("HelpGuide", T("pads.guideButton"), function()
			hooks.showGuide()
			DiscoveryController.ClosePanel()
		end, { LayoutOrder = 0, Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = COLORS.gold, TextColor3 = COLORS.panel, Parent = list })
	end
	local params = { city = T("city.hud.city"), car = T("city.hud.car") }
	for index, entry in Help.Ordered(helpContext) do
		local topic = entry.topic
		local isOpen = expanded[topic.id]
		if isOpen == nil then
			isOpen = entry.here
		end
		helpRow(
			topic.id,
			index,
			topic.icon .. " " .. T("help." .. topic.id .. ".title"),
			T("help." .. topic.id .. ".text", params),
			isOpen,
			entry.here,
			function()
				DiscoveryController.GoHelp(topic.id)
			end
		)
	end
	label(T("help.faqTitle"), {
		Name = "FaqTitle",
		Font = Enum.Font.GothamBold,
		TextColor3 = COLORS.gold,
		LayoutOrder = 100,
		Parent = list,
	})
	for index, id in Help.FAQ do
		local key = "faq_" .. id
		helpRow(key, 100 + index, "❔ " .. T("help.faq." .. id .. ".q"), T("help.faq." .. id .. ".a"), expanded[key] == true, false, nil)
	end
end

local function renderNews()
	clearList()
	label(T("discovery.panelHint"), { TextColor3 = COLORS.muted, TextSize = 14, LayoutOrder = 0, Parent = list })
	for index, item in (snapshot and snapshot.list) or {} do
		local entry = Discovery.Get(item.id)
		local locked = item.state == "locked"
		local row = create("Frame", {
			Name = "Discovery_" .. item.id,
			BackgroundColor3 = COLORS.card,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			LayoutOrder = index,
			Parent = list,
		}, {
			corner(8),
			padding(8),
			create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
		})
		label((entry and entry.icon or "✨") .. " " .. name(item.id), {
			Font = Enum.Font.GothamBold,
			TextColor3 = if locked then COLORS.muted else COLORS.text,
			LayoutOrder = 1,
			Parent = row,
		})
		if not locked then
			label(textFor(item.id), { TextSize = 14, LayoutOrder = 2, Parent = row })
		end
		label(statusText(item), {
			TextSize = 14,
			TextColor3 = if item.state == "claimed" then COLORS.accent else COLORS.muted,
			LayoutOrder = 3,
			Parent = row,
		})
		if item.state == "open" then
			button("Go_" .. item.id, T("discovery.go"), function()
				DiscoveryController.Go(item.id)
			end, { LayoutOrder = 4, Parent = row })
		elseif item.state == "ready" then
			button("Claim_" .. item.id, T("discovery.claim", { coins = item.reward }), function()
				request("claim", item.id)
			end, {
				LayoutOrder = 4,
				Size = UDim2.new(0, 200, 0, 44),
				BackgroundColor3 = COLORS.gold,
				TextColor3 = COLORS.panel,
				Parent = row,
			})
		end
	end
	-- Cartes de conseil : coupables (le bouton et le panneau restent).
	local quiet = snapshot and snapshot.quiet
	local tipsRow = create("Frame", {
		Name = "TipsRow",
		BackgroundColor3 = COLORS.card,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 100,
		Parent = list,
	}, {
		corner(8),
		padding(8),
		create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	label(T("discovery.tips"), { Font = Enum.Font.GothamBold, LayoutOrder = 1, Parent = tipsRow })
	button("DiscoveryTips", if quiet then T("settings.off") else T("settings.on"), function()
		request("quiet", not quiet)
	end, {
		LayoutOrder = 2,
		BackgroundColor3 = if quiet then COLORS.disabled else COLORS.accent,
		Parent = tipsRow,
	})
end

local function styleSwitch(b, on: boolean)
	if b then
		b.BackgroundColor3 = if on then COLORS.gold else COLORS.card
		b.TextColor3 = if on then COLORS.panel else COLORS.text
	end
end

function renderPanel()
	if not panel or not panel.Visible then
		return
	end
	panel.Title.Text = if view == "help" then T("help.title") else T("discovery.panelTitle")
	panel.Close.Text = T("discovery.close")
	switchNews.Text = T("help.newsView")
	switchHelp.Text = T("help.view")
	styleSwitch(switchNews, view == "news")
	styleSwitch(switchHelp, view == "help")
	if view == "help" then
		renderHelp()
	else
		renderedHelpLang = nil
		renderNews()
	end
end

-- Contexte des astuces : onglet du menu ouvert, en ville, au volant.
local function readContext()
	local ok, context = pcall(function()
		return hooks.context and hooks.context()
	end)
	return if ok and type(context) == "table" then context else {}
end

function DiscoveryController.ShowView(newView: string)
	if newView ~= "help" and newView ~= "news" then
		return
	end
	view = newView
	viewChosen = true
	renderedHelpLang = nil
	renderPanel()
end

function DiscoveryController.View(): string
	return view
end

function DiscoveryController.OpenPanel(newView: string?)
	if not panel then
		return
	end
	hideCard()
	helpContext = readContext()
	expanded = {} -- les fiches du contexte du moment s'ouvrent d'elles-mêmes
	renderedHelpLang = nil
	if newView == "help" or newView == "news" then
		view = newView
	elseif Discovery.BadgeCount(snapshot) > 0 then
		view = "news" -- quelque chose de neuf : on le montre d'abord
	elseif not viewChosen then
		view = "help"
	end
	panel.Visible = true
	renderPanel()
end

function DiscoveryController.ClosePanel()
	if panel then
		panel.Visible = false
	end
end

function DiscoveryController.IsPanelOpen(): boolean
	return panel ~= nil and panel.Visible
end

-- Mise à jour ------------------------------------------------------------

function DiscoveryController.Refresh()
	if not hudButton then
		return
	end
	local show = active()
	hudButton.Visible = show
	hudButton.Text = T("discovery.button")
	local count = Discovery.BadgeCount(snapshot)
	badge.Visible = show and count > 0
	badge.Text = tostring(count)
	hudButton.BackgroundColor3 = if count > 0 then COLORS.gold else COLORS.panel
	hudButton.TextColor3 = if count > 0 then COLORS.panel else COLORS.gold
	if not show then
		DiscoveryController.ClosePanel()
		clearMarker()
	end
	renderPanel()
	DiscoveryController.MaybeShowCard()
	if cardItem then
		-- Langue changée : retraduit la carte affichée.
		local item = itemById(cardItem.id)
		if item then
			showCard(item, cardItem.kind, true)
		end
	end
end

function DiscoveryController.SetProfile(newProfile)
	if type(newProfile) ~= "table" then
		return
	end
	profile = newProfile
	snapshot = if type(newProfile.discovery) == "table" then newProfile.discovery else nil
	-- Découvertes qui viennent d'être réussies : carte « Récupérer ».
	-- (Pas au premier profil : un ancien club voit ses primes dans le panneau.)
	-- Le repère éventuel reste jusqu'à l'arrivée au guichet.
	local states = {}
	for _, item in (snapshot and snapshot.list) or {} do
		states[item.id] = item.state
		if lastStates and item.state == "ready" and lastStates[item.id] ~= "ready" then
			table.insert(readyQueue, item.id)
		end
	end
	if snapshot then
		lastStates = states
	end
	DiscoveryController.Refresh()
end

-- Construction -----------------------------------------------------------

local function buildHud(parent: Instance)
	hudButton = button("DiscoveryButton", T("discovery.button"), function()
		if DiscoveryController.IsPanelOpen() then
			DiscoveryController.ClosePanel()
		else
			DiscoveryController.OpenPanel()
		end
	end, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, -64), -- au-dessus du bouton « Club »
		Size = UDim2.fromOffset(110, 46),
		BackgroundColor3 = COLORS.panel,
		TextColor3 = COLORS.gold,
		Visible = false,
		Parent = parent,
	})
	badge = label("", {
		Name = "Badge",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -2, 0, 2),
		Size = UDim2.fromOffset(22, 22),
		AutomaticSize = Enum.AutomaticSize.None,
		BackgroundColor3 = COLORS.red,
		BackgroundTransparency = 0,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		Parent = hudButton,
	})
	corner(11).Parent = badge
end

local function buildCard(parent: Instance)
	cardFrame = create("Frame", {
		Name = "DiscoveryCard",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 72),
		Size = UDim2.fromOffset(300, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.05,
		Visible = false,
		Parent = parent,
	}, {
		corner(10),
		padding(10),
		create("UIStroke", { Color = COLORS.gold, Thickness = 2 }),
		create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	cardTitle = label("", { Name = "Title", Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 })
	cardTitle.Parent = cardFrame
	cardText = label("", { Name = "Text", TextSize = 14, LayoutOrder = 2 })
	cardText.Parent = cardFrame
	local row = create("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 44),
		LayoutOrder = 3,
		Parent = cardFrame,
	}, {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	cardMain = button("DiscoveryCardMain", "", function()
		local item = cardItem
		if not item then
			return
		end
		if item.kind == "ready" then
			request("claim", item.id)
			hideCard()
		else
			hideCard()
			DiscoveryController.Go(item.id)
		end
	end, { LayoutOrder = 1, Size = UDim2.new(0.6, -4, 0, 44), Parent = row })
	cardLater = button("DiscoveryCardLater", "", function()
		hideCard()
	end, { LayoutOrder = 2, Size = UDim2.new(0.4, -4, 0, 44), BackgroundColor3 = COLORS.disabled, Parent = row })
end

local function buildPanel(parent: Instance)
	panel = create("Frame", {
		Name = "DiscoveryPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.9, 0, 0.8, 0),
		BackgroundColor3 = COLORS.panel,
		Visible = false,
		Parent = parent,
	}, {
		corner(12),
		create("UISizeConstraint", { MaxSize = Vector2.new(520, 620) }),
	})
	label(T("discovery.panelTitle"), {
		Name = "Title",
		Font = Enum.Font.GothamBold,
		TextSize = 20,
		TextColor3 = COLORS.gold,
		Position = UDim2.fromOffset(14, 12),
		Size = UDim2.new(1, -130, 0, 30),
		AutomaticSize = Enum.AutomaticSize.None,
		Parent = panel,
	})
	-- Deux onglets dans le même panneau : « ✨ Nouveautés » et « ❓ Aide ».
	local switchRow = create("Frame", {
		Name = "Views",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 56),
		Size = UDim2.new(1, -20, 0, 40),
		Parent = panel,
	}, {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	switchNews = button("ViewNews", T("help.newsView"), function()
		DiscoveryController.ShowView("news")
	end, { LayoutOrder = 1, Size = UDim2.new(0.5, -4, 0, 40), Parent = switchRow })
	switchHelp = button("ViewHelp", T("help.view"), function()
		DiscoveryController.ShowView("help")
	end, { LayoutOrder = 2, Size = UDim2.new(0.5, -4, 0, 40), Parent = switchRow })
	button("Close", T("discovery.close"), function()
		DiscoveryController.ClosePanel()
	end, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 6),
		Size = UDim2.fromOffset(100, 44),
		BackgroundColor3 = COLORS.disabled,
		Parent = panel,
	})
	list = create("ScrollingFrame", {
		Name = "List",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 104),
		Size = UDim2.new(1, -20, 1, -114),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		Parent = panel,
	}, {
		create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
end

-- hooks : openTab(tabId), inCity() -> bool, busy() -> bool (match en cours…),
-- covered() -> bool (menu ou fenêtre de la ville ouverts : carte cachée),
-- context() -> { tab, inCity, driving } (astuces de l'Aide)
function DiscoveryController.Init(parent: Instance, options)
	gui = parent
	hooks = options or {}
	buildHud(gui)
	buildCard(gui)
	buildPanel(gui)
	task.spawn(function()
		while gui and gui.Parent do
			task.wait(1)
			pcall(DiscoveryController.UpdateMarker)
			pcall(DiscoveryController.MaybeShowCard)
		end
	end)
end

return DiscoveryController
