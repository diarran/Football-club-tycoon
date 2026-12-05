--[[
	PadController
	Boutons de déblocage au sol (règles : Shared/UnlockPads) et flèche guide.

	- Pose au sol, sur le terrain de SON club, les prochains achats conseillés :
	  un carré vert (assez de FC Coins) ou rouge (pas encore), avec le nom et le
	  prix au-dessus (BillboardGui). Marcher dessus envoie la même demande que
	  l'onglet Stade / Création ; le serveur revérifie tout.
	- Flèche guide : un rayon doré du joueur vers la prochaine amélioration
	  conseillée et une flèche qui flotte au-dessus. Cachée en voiture, pendant
	  un match ou une course, loin du club, ou si le joueur la coupe
	  (Paramètres). L'aide du jeu la rallume (« Montrer la prochaine amélioration »).

	Léger sur téléphone : tout est local (rien n'est répliqué), 3 boutons de
	3 Parts au plus, aucune collision ni contact physique (la position du
	joueur est lue 6 fois par seconde), boutons reconstruits seulement quand
	la liste ou les prix changent.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Net = require(Shared.Net)
local UnlockPads = require(Shared.UnlockPads)

local player = Players.LocalPlayer

local PadController = {}

PadController.TICK = 1 / 6 -- secondes entre deux lectures de la position

local COLORS = {
	ready = Color3.fromRGB(46, 190, 90),
	locked = Color3.fromRGB(200, 60, 60),
	rim = Color3.fromRGB(24, 26, 32),
	gold = Color3.fromRGB(212, 175, 55),
	panel = Color3.fromRGB(20, 21, 26),
	text = Color3.fromRGB(240, 244, 250),
}

local profile = nil
local folder: Folder? = nil
local pads = {} -- { { data, model, base, label, price, attachment } } dans l'ordre conseillé
local signature = ""
local inside = {} -- [key] = true tant que le joueur reste sur le bouton
local lastFire = {} -- [key] = os.clock() du dernier envoi
local guideEnabled = true
local beam: Beam? = nil
local rootAttachment: Attachment? = nil
local arrow: BillboardGui? = nil
local hooks = {} -- notify(text, kind), busy(), driving()
local bob = 0
local lastSlot = "nil"

local function T(key: string, params: { [string]: any }?): string
	return Locale.T(Locale.ForPlayer(player), key, params)
end

local function formatCoins(amount: number): string
	local text = string.format("%.0f", math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
	return formatted .. " FC"
end

local function create(className: string, props)
	local instance = Instance.new(className)
	for key, value in props do
		if key ~= "Parent" then
			(instance :: any)[key] = value
		end
	end
	if props.Parent then
		instance.Parent = props.Parent
	end
	return instance
end

local function slot(): number?
	local value = player:GetAttribute("ClubSlot")
	return if type(value) == "number" then value else nil
end

local function root(): BasePart?
	local character = player.Character
	local part = character and character:FindFirstChild("HumanoidRootPart")
	return if part and part:IsA("BasePart") then part else nil
end

-- Titre affiché au-dessus du bouton (« Stade · niv. 2 », « Parcelle 3 »…).
function PadController.Title(pad): string
	local nameKey = UnlockPads.NameKey(pad)
	return T(UnlockPads.TitleKey(pad), {
		name = if nameKey then T(nameKey) else "",
		level = pad.level,
		n = pad.parcel or "",
	})
end

local function priceText(pad): string
	if UnlockPads.Affordable(profile, pad) then
		return "✅ " .. formatCoins(pad.cost)
	end
	return "🔒 " .. formatCoins(pad.cost)
end

local function clearPads()
	for _, entry in pads do
		entry.model:Destroy()
	end
	pads = {}
end

local function buildPad(parent: Instance, data, position: Vector3, isNext: boolean)
	local affordable = UnlockPads.Affordable(profile, data)
	local model = create("Model", { Name = "Pad_" .. data.key, Parent = parent })
	model:SetAttribute("PadKey", data.key)
	model:SetAttribute("Cost", data.cost)
	model:SetAttribute("Affordable", affordable) -- vert / rouge
	local size = UnlockPads.SIZE
	local rim = create("Part", {
		Name = "Rim",
		Size = Vector3.new(size + 1, 0.2, size + 1),
		CFrame = CFrame.new(position - Vector3.new(0, 0.05, 0)),
		Color = COLORS.rim,
		Material = Enum.Material.SmoothPlastic,
		Parent = model,
	})
	local base = create("Part", {
		Name = "Base",
		Size = Vector3.new(size, 0.3, size),
		CFrame = CFrame.new(position),
		Color = if affordable then COLORS.ready else COLORS.locked,
		Material = Enum.Material.Neon,
		Transparency = 0.15,
		Parent = model,
	})
	for _, part in { rim, base } do
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
	end
	local attachment = create("Attachment", { Name = "GuideTarget", Position = Vector3.new(0, 1, 0), Parent = base })
	local board = create("BillboardGui", {
		Name = "PadInfo",
		Size = UDim2.fromOffset(200, 64),
		StudsOffset = Vector3.new(0, 4.5, 0),
		MaxDistance = 140,
		LightInfluence = 0,
		AlwaysOnTop = false,
		Adornee = base,
		Parent = base,
	})
	local title = create("TextLabel", {
		Name = "Title",
		Text = (if isNext then "⭐ " else "") .. PadController.Title(data),
		Size = UDim2.new(1, 0, 0.5, 0),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.2,
		TextColor3 = if isNext then COLORS.gold else COLORS.text,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		Parent = board,
	})
	local price = create("TextLabel", {
		Name = "Price",
		Text = priceText(data),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0.5, 0),
		BackgroundColor3 = if affordable then COLORS.ready else COLORS.locked,
		BackgroundTransparency = 0.1,
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		Parent = board,
	})
	return { data = data, model = model, base = base, title = title, price = price, attachment = attachment, position = position }
end

-- Recalcule les boutons (seulement si la liste, un prix ou le solde suffisant change).
function PadController.Refresh()
	local s = slot()
	local list = if s and profile then UnlockPads.Visible(profile) else {}
	local parts = { tostring(s), Locale.ForPlayer(player) }
	for _, pad in list do
		table.insert(parts, pad.key .. "=" .. pad.cost .. (if UnlockPads.Affordable(profile, pad) then "+" else "-"))
	end
	local newSignature = table.concat(parts, "|")
	if newSignature == signature and #pads == #list then
		return
	end
	signature = newSignature
	clearPads()
	if not s or #list == 0 then
		PadController.UpdateGuide()
		return
	end
	if not folder or not folder.Parent then
		folder = create("Folder", { Name = "UnlockPads", Parent = Workspace }) :: Folder
	end
	for index, data in list do
		table.insert(pads, buildPad(folder :: Folder, data, UnlockPads.WorldPosition(s, data), index == 1))
	end
	PadController.UpdateGuide()
end

function PadController.SetProfile(newProfile)
	if type(newProfile) ~= "table" then
		return
	end
	profile = newProfile
	PadController.Refresh()
end

-- Boutons posés (pour les tests et l'aide) : liste de { key, cost, kind, id }.
function PadController.Pads()
	local out = {}
	for _, entry in pads do
		table.insert(out, entry.data)
	end
	return out
end

-- Le joueur marche sur un bouton : achat si assez de FC Coins.
local function trigger(entry)
	local data = entry.data
	local now = os.clock()
	if lastFire[data.key] and now - lastFire[data.key] < UnlockPads.RETRY_SECONDS then
		return
	end
	lastFire[data.key] = now
	if not UnlockPads.Affordable(profile, data) then
		if hooks.notify then
			hooks.notify(T("pads.missing", { n = formatCoins(data.cost - (tonumber(profile.coins) or 0)) }), "error")
		end
		return
	end
	local remote, args = UnlockPads.Request(data)
	Net.Get(remote):FireServer(table.unpack(args))
end

-- Lecture de la position : déclenche un bouton à l'entrée (pas en continu).
function PadController.Step()
	-- Terrain attribué après l'arrivée (ou changé) : boutons reposés.
	if tostring(slot()) ~= lastSlot then
		lastSlot = tostring(slot())
		PadController.Refresh()
	end
	local part = root()
	if not part then
		inside = {}
		return
	end
	local pos = part.CFrame.Position
	local driving = hooks.driving and hooks.driving()
	local seen = {}
	for _, entry in pads do
		local d = pos - entry.position
		local on = not driving
			and math.abs(d.X) <= UnlockPads.TRIGGER
			and math.abs(d.Z) <= UnlockPads.TRIGGER
			and d.Y > -2
			and d.Y < 8
		if on then
			seen[entry.data.key] = true
			if not inside[entry.data.key] then
				trigger(entry)
			end
		end
	end
	inside = seen
	PadController.UpdateGuide()
end

local function hideGuide()
	if beam then
		beam.Enabled = false
	end
	if arrow then
		arrow.Enabled = false
	end
end

-- La flèche guide est-elle montrée ? (pour les tests)
function PadController.GuideVisible(): boolean
	return beam ~= nil and beam.Enabled == true
end

function PadController.GuideTarget(): string?
	local first = pads[1]
	return if PadController.GuideVisible() and first then first.data.key else nil
end

function PadController.UpdateGuide()
	local target = pads[1]
	local part = root()
	local busy = hooks.busy and hooks.busy()
	local driving = hooks.driving and hooks.driving()
	if not guideEnabled or not target or not part or busy or driving then
		hideGuide()
		return
	end
	local distance = (part.CFrame.Position - target.position).Magnitude
	if distance > UnlockPads.GUIDE_RANGE then
		hideGuide()
		return
	end
	if not rootAttachment or rootAttachment.Parent ~= part then
		if rootAttachment then
			rootAttachment:Destroy()
		end
		rootAttachment = create("Attachment", { Name = "PadGuideFrom", Parent = part }) :: Attachment
	end
	if not beam then
		beam = create("Beam", {
			Name = "PadGuide",
			Color = ColorSequence.new(COLORS.gold),
			Transparency = NumberSequence.new(0.35),
			Width0 = 0.9,
			Width1 = 0.9,
			FaceCamera = true,
			LightEmission = 0.6,
			LightInfluence = 0,
			Segments = 12,
			Parent = Workspace,
		}) :: Beam
	end
	if not arrow then
		arrow = create("BillboardGui", {
			Name = "PadGuideArrow",
			Size = UDim2.fromOffset(60, 60),
			AlwaysOnTop = true,
			LightInfluence = 0,
			Parent = Workspace,
		}) :: BillboardGui
		create("TextLabel", {
			Name = "Arrow",
			Text = "⬇",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			TextColor3 = COLORS.gold,
			TextStrokeTransparency = 0.2,
			Font = Enum.Font.GothamBlack,
			TextScaled = true,
			Parent = arrow,
		})
	end
	local b = beam :: Beam
	local a = arrow :: BillboardGui
	b.Attachment0 = rootAttachment
	b.Attachment1 = target.attachment
	-- Arrivé sur le bouton : le rayon disparaît, la flèche reste.
	b.Enabled = distance > UnlockPads.SIZE
	bob = (bob + 1) % 6
	a.Adornee = target.base
	a.StudsOffset = Vector3.new(0, 9 + math.abs(bob - 3) * 0.35, 0)
	a.Enabled = true
end

-- Paramètres / aide : allume ou coupe la flèche guide.
function PadController.SetGuideEnabled(on: boolean)
	guideEnabled = on == true
	PadController.UpdateGuide()
end

function PadController.GuideEnabled(): boolean
	return guideEnabled
end

-- Prochaine amélioration conseillée (pour l'aide) : texte « Nom · prix » ou nil.
function PadController.NextText(): string?
	local first = pads[1]
	if not first then
		return nil
	end
	return PadController.Title(first.data) .. " · " .. formatCoins(first.data.cost)
end

-- options : notify(text, kind), busy() (match / course), driving() (en voiture).
function PadController.Init(options)
	hooks = options or {}
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < PadController.TICK then
			return
		end
		acc = 0
		local ok, err = pcall(PadController.Step)
		if not ok then
			warn("[Boutons] " .. tostring(err))
		end
	end)
end

-- Changement de langue : textes refaits.
function PadController.RefreshLanguage()
	signature = ""
	PadController.Refresh()
end

return PadController
