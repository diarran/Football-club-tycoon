--!strict
--[[
	MuseumBoard — tableau du palmarès accroché dans le Musée du club.

	Une seule Part (panneau sombre) avec une SurfaceGui : un titre et une ligne
	par information (Museum.BoardLines). Chaque ligne est marquée avec
	Locale.Tag : chaque client la lit dans sa langue (WorldTextController).

	Après un match, le serveur remplit à nouveau le tableau (MuseumBoard.fill)
	sans reconstruire le terrain : les nouvelles lignes sont de nouveaux objets,
	donc traduites par le client dès leur arrivée. Rien n'est refait si
	l'empreinte des lignes (Museum.Signature) n'a pas changé.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local Museum = require(Shared:WaitForChild("Museum"))

local MuseumBoard = {}

MuseumBoard.PANEL_NAME = "PalmaresBoard"
MuseumBoard.GUI_NAME = "Palmares"
MuseumBoard.MAX_LINES = 16

local GOLD = Color3.fromRGB(212, 175, 55)
local TEXT = Color3.fromRGB(240, 236, 226)

local function row(gui: SurfaceGui, index: number, total: number, key: string, params: { [string]: any }?, color: Color3, font: Enum.Font)
	local label = Instance.new("TextLabel")
	label.Name = "Line" .. index
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(0.92, 0.9 / total)
	label.Position = UDim2.fromScale(0.04, 0.05 + (index - 1) * 0.9 / total)
	label.TextScaled = true
	label.TextXAlignment = if index == 1 then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
	label.TextColor3 = color
	label.Font = font
	Locale.Tag(label, key, params)
	label.Parent = gui
end

-- (Re)remplit le panneau `panel` avec `lines`. Renvoie true si quelque chose a changé.
-- Le texte est sur la face droite (+X) du panneau, tournée vers la salle.
function MuseumBoard.fill(panel: BasePart, lines: { any }?): boolean
	local list = lines or {}
	local signature = Museum.Signature(list)
	if panel:GetAttribute("Signature") == signature and panel:FindFirstChild(MuseumBoard.GUI_NAME) then
		return false
	end
	local old = panel:FindFirstChild(MuseumBoard.GUI_NAME)
	if old then
		old:Destroy()
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = MuseumBoard.GUI_NAME
	gui.Face = Enum.NormalId.Right
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.15
	local count = math.min(#list, MuseumBoard.MAX_LINES - 1)
	local total = count + 1
	row(gui, 1, total, "museum.board.title", nil, GOLD, Enum.Font.GothamBlack)
	for i = 1, count do
		local line = list[i]
		local heading = line.key == "museum.board.scorersTitle"
		row(gui, i + 1, total, line.key, line.params, if heading then GOLD else TEXT, if heading then Enum.Font.GothamBold else Enum.Font.Gotham)
	end
	gui.Parent = panel
	panel:SetAttribute("Signature", signature)
	panel:SetAttribute("Lines", count)
	return true
end

-- Cherche le tableau du musée dans un terrain et le met à jour.
function MuseumBoard.refresh(plot: Instance?, lines: { any }?): boolean
	if not plot then
		return false
	end
	-- Le musée est dans la zone de création (Campus > ParcelN > Museum).
	local campus = plot:FindFirstChild("Campus")
	for _, descendant in (campus or plot):GetDescendants() do
		if descendant.Name == MuseumBoard.PANEL_NAME and descendant:IsA("BasePart") then
			return MuseumBoard.fill(descendant, lines)
		end
	end
	return false
end

return MuseumBoard
