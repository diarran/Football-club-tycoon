--[[
	CityController
	Interface du centre-ville côté client :
	  - deux boutons sous « Club » : « Ma voiture » (sortir / ranger sa voiture)
	    et « Ville » / « Mon club » (aller en ville ou revenir au club) ;
	  - les fenêtres du concessionnaire, de la banque et de l'hôtel, ouvertes
	    par les ProximityPrompt des guichets (Part « Counter » du centre-ville).
	Le client n'envoie que des demandes (RequestCity) : prix, soldes et règles
	sont vérifiés par le serveur (CityService).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local City = require(Shared.City)
local Divisions = require(Shared.Divisions)
local Locale = require(Shared.Locale)
local Monetization = require(Shared.Monetization)
local Net = require(Shared.Net)
local Race = require(Shared.Race)

local player = Players.LocalPlayer

local CityController = {}

local COLORS = {
	panel = Color3.fromRGB(20, 21, 26),
	card = Color3.fromRGB(36, 38, 46),
	gold = Color3.fromRGB(212, 175, 55),
	goldDark = Color3.fromRGB(150, 120, 34),
	text = Color3.fromRGB(240, 244, 250),
	muted = Color3.fromRGB(160, 166, 180),
	disabled = Color3.fromRGB(80, 84, 96),
	accent = Color3.fromRGB(46, 170, 90),
	chip = Color3.fromRGB(58, 62, 74),
}

local gui, popup, body, title, carButton, cityButton
local current = nil -- "dealer", "bank", "hotel" ou nil
local profile = nil
local inCity = false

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

local function coins(amount: number): string
	local text = string.format("%.0f", math.floor(amount or 0))
	return text:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "") .. " FC"
end

local function minutes(seconds: number): string
	local m = math.max(1, math.ceil((seconds or 0) / 60))
	if m >= 60 then
		return T("time.hm", { h = m // 60, m = m % 60 })
	end
	return T("time.m", { m = m })
end

local function label(text: string, props)
	local base = {
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = text,
		TextColor3 = COLORS.text,
		TextSize = 17,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 22),
		AutomaticSize = Enum.AutomaticSize.Y,
	}
	for key, value in props or {} do
		base[key] = value
	end
	return create("TextLabel", base)
end

local function button(text: string, onClick, props)
	local base = {
		AutoButtonColor = true,
		BackgroundColor3 = COLORS.gold,
		Font = Enum.Font.GothamBold,
		Text = text,
		TextColor3 = COLORS.panel,
		TextSize = 17,
		Size = UDim2.new(0, 150, 0, 44),
	}
	for key, value in props or {} do
		base[key] = value
	end
	base.TextScaled = true
	local instance = create("TextButton", base, {
		corner(8),
		create("UITextSizeConstraint", { MaxTextSize = base.TextSize, MinTextSize = 10 }),
		create("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }),
	})
	instance.Activated:Connect(onClick)
	return instance
end

local function card(children)
	return create("Frame", {
		BackgroundColor3 = COLORS.card,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	}, {
		corner(8),
		create("UIPadding", {
			PaddingTop = UDim.new(0, 10),
			PaddingBottom = UDim.new(0, 10),
			PaddingLeft = UDim.new(0, 10),
			PaddingRight = UDim.new(0, 10),
		}),
		create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
		table.unpack(children),
	})
end

local function row(children)
	return create("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 44),
	}, {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Center,
		}),
		table.unpack(children),
	})
end

local function request(action: string, arg: any?)
	Net.Get("RequestCity"):FireServer(action, arg)
end

local function division(): string
	return profile and profile.club and profile.club.division or "D7"
end

local function divisionAllows(required: string): boolean
	local mine, need = Divisions.Get(division()), Divisions.Get(required)
	return mine ~= nil and need ~= nil and mine.tier <= need.tier
end

local function divisionLabel(id: string): string
	local d = Divisions.Get(id)
	return if d then T("division.label", { tier = d.tier }) else id
end

--------------------------------------------------------------------------------
-- Contenu des fenêtres
--------------------------------------------------------------------------------

local function add(instance, order: number)
	instance.LayoutOrder = order
	instance.Parent = body
	return instance
end

local function renderDealer(city)
	add(label(T("city.dealer.intro"), { TextColor3 = COLORS.muted, TextSize = 15 }), 1)
	for i, car in City.CARS do
		local owned = city.cars and city.cars[car.id]
		local selected = city.car == car.id
		local details = T("city.carStats", { speed = car.speed, price = coins(car.price) })
		local action
		if selected then
			action = button(T("city.selected"), function() end, { BackgroundColor3 = COLORS.disabled, TextColor3 = COLORS.text, AutoButtonColor = false })
		elseif owned then
			action = button(T("city.select"), function()
				request("selectCar", car.id)
			end)
		elseif divisionAllows(car.division) then
			action = button(T("city.buy"), function()
				request("buyCar", car.id)
			end)
		else
			action = button(divisionLabel(car.division), function() end, { BackgroundColor3 = COLORS.disabled, TextColor3 = COLORS.text, AutoButtonColor = false })
		end
		action.Name = "Car_" .. car.id
		add(card({
			label(T("city.car." .. car.id), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
			label(details, { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 2 }),
			row({ action }),
		}), 10 + i)
	end
	-- Peintures gratuites : petits boutons de couleur (les spéciales sont au garage tuning).
	local swatches = {}
	for i, paint in City.PAINTS do
		if paint.price or paint.robux then
			continue
		end
		local club = type(city.clubColor) == "table" and city.clubColor
		local color = paint.color or (if club then Color3.new(club[1] or 0, club[2] or 0, club[3] or 0) else COLORS.gold)
		local chosen = city.paint == paint.id
		local b = button(if chosen then "✓" else "", function()
			request("paint", paint.id)
		end, {
			Name = "Paint_" .. paint.id,
			BackgroundColor3 = color,
			Size = UDim2.new(0, 40, 0, 40),
			TextColor3 = if paint.id == "white" or paint.id == "gold" or paint.id == "silver" then COLORS.panel else COLORS.text,
			LayoutOrder = i,
		})
		table.insert(swatches, b)
	end
	add(card({
		label(T("city.paintTitle"), { Font = Enum.Font.GothamBold, LayoutOrder = 1 }),
		label(T("city.paint." .. (city.paint or "club")), { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 2 }),
		row(swatches),
	}), 30)
end

--------------------------------------------------------------------------------
-- Style (néons, klaxon, plaques, peintures spéciales, coque du yacht, villa)
--------------------------------------------------------------------------------

local function styleOf(city)
	return type(city.style) == "table" and city.style or { owned = {}, villa = {} }
end

-- Grille de boutons de 2 colonnes (même rendu que les jantes).
local function grid(buttons, order: number)
	return create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order }, {
		create("UIGridLayout", { CellSize = UDim2.new(0.5, -4, 0, 40), CellPadding = UDim2.new(0, 8, 0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
		table.unpack(buttons),
	})
end

-- Bouton d'un objet de style : ✓ porté, nom si acheté, prix sinon, division si verrouillé.
-- state = "equipped" | "owned" | "buy" | "locked" ; extra = texte du prix ou de la condition.
local function styleButton(name: string, text: string, state: string, order: number, onClick)
	local chosen = state == "equipped"
	return button(text, onClick, {
		Name = name,
		Size = UDim2.new(0, 150, 0, 40),
		TextSize = 15,
		LayoutOrder = order,
		AutoButtonColor = state ~= "locked",
		BackgroundColor3 = if chosen then COLORS.gold elseif state == "locked" then COLORS.disabled else COLORS.chip,
		TextColor3 = if chosen then COLORS.panel else COLORS.text,
	})
end

-- Carte d'une catégorie « un seul choix » de City.STYLE (néon, klaxon, plaque, yacht).
local function styleCard(city, category: string, order: number, gate: string?)
	local style = styleOf(city)
	local buttons = {}
	for i, item in City.STYLE[category] do
		local name = T("city.style." .. category .. "." .. item.id)
		local owned = item.price <= 0 or (style.owned and style.owned[category .. ":" .. item.id])
		local state, text
		if style[category] == item.id then
			state, text = "equipped", "✓ " .. name
		elseif owned then
			state, text = "owned", name
		elseif gate then
			state, text = "locked", name .. " · " .. gate
		elseif item.division and not divisionAllows(item.division) then
			state, text = "locked", name .. " · " .. divisionLabel(item.division)
		else
			state, text = "buy", name .. " · " .. coins(item.price)
		end
		table.insert(buttons, styleButton("Style_" .. category .. "_" .. item.id, text, state, i, function()
			if state ~= "locked" then
				request("style", category .. ":" .. item.id)
			end
		end))
	end
	add(card({
		label(T("city.style." .. category .. "Title"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
		label(T("city.style." .. category .. "Rule"), { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 2 }),
		grid(buttons, 3),
	}), order)
end

-- Peintures spéciales (FC Coins) et peinture exclusive (Robux, visible si ouverte ou possédée).
local function specialPaintCard(city, order: number)
	local style = styleOf(city)
	local buttons = {}
	for i, paint in City.PAINTS do
		if not (paint.price or paint.robux) then
			continue
		end
		local key = "paint:" .. paint.id
		local owned = style.owned and style.owned[key]
		local product = paint.robux and Monetization.ForCityStyle(key)
		if paint.robux and not owned and not Monetization.IsAvailable(product) then
			continue
		end
		local name = T("city.paint." .. paint.id)
		local state, text
		if city.paint == paint.id then
			state, text = "equipped", "✓ " .. name
		elseif owned then
			state, text = "owned", name
		elseif paint.robux then
			state, text = "buy", name .. " · Robux"
		elseif paint.division and not divisionAllows(paint.division) then
			state, text = "locked", name .. " · " .. divisionLabel(paint.division)
		else
			state, text = "buy", name .. " · " .. coins(paint.price)
		end
		local b = styleButton("Style_paint_" .. paint.id, text, state, i, function()
			if state == "locked" then
				return
			elseif paint.robux and not owned then
				Net.Get("RequestBuyExclusive"):FireServer(product.key)
			else
				request("style", key)
			end
		end)
		if state ~= "equipped" then
			-- Pastille de la couleur à gauche du nom.
			create("Frame", {
				Name = "Swatch",
				BackgroundColor3 = paint.color,
				Size = UDim2.fromOffset(10, 24),
				Position = UDim2.new(0, -2, 0.5, -12),
				Parent = b,
			}, { corner(4) })
		end
		table.insert(buttons, b)
	end
	add(card({
		label(T("city.style.paintTitle"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
		label(T("city.style.paintRule"), { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 2 }),
		grid(buttons, 3),
	}), order)
end

-- Décorations de la villa : achetées une fois, puis affichées / masquées gratuitement.
local function villaDecorCard(city, order: number)
	local style = styleOf(city)
	local level = city.villa or 0
	local buttons = {}
	for i, decor in City.VILLA_DECOR do
		local name = T("city.style.villa." .. decor.id)
		local owned = style.owned and style.owned["villa:" .. decor.id]
		local state, text
		if owned and style.villa and style.villa[decor.id] then
			state, text = "equipped", "✓ " .. name
		elseif owned then
			state, text = "owned", name
		elseif level < decor.villa then
			state, text = "locked", name .. " · " .. T("city.style.needVilla", { level = decor.villa })
		else
			state, text = "buy", name .. " · " .. coins(decor.price)
		end
		table.insert(buttons, styleButton("Style_villa_" .. decor.id, text, state, i, function()
			if state ~= "locked" then
				request("style", "villa:" .. decor.id)
			end
		end))
	end
	add(card({
		label(T("city.style.villaTitle"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
		label(T("city.style.villaRule"), { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 2 }),
		grid(buttons, 3),
	}), order)
end

local function renderBank(city)
	add(label(T("city.bank.intro"), { TextColor3 = COLORS.muted, TextSize = 15 }), 1)
	local loanCard
	if (city.loan or 0) > 0 then
		loanCard = card({
			label(T("city.loanTitle"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
			label(T("city.loanOpen", { due = coins(city.loan) }), { LayoutOrder = 2 }),
			label(T("city.loanAuto", { share = math.floor(City.LOAN_REPAY_SHARE * 100) }), { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 3 }),
			row({ button(T("city.repay"), function()
				request("repay")
			end, { Name = "Repay" }) }),
		})
	else
		loanCard = card({
			label(T("city.loanTitle"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
			label(T("city.loanOffer", { amount = coins(city.loanMax or 0), due = coins(City.LoanDue(city.loanMax or 0)) }), { LayoutOrder = 2 }),
			label(T("city.loanAuto", { share = math.floor(City.LOAN_REPAY_SHARE * 100) }), { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 3 }),
			row({ button(T("city.borrow"), function()
				request("loan")
			end, { Name = "Borrow" }) }),
		})
	end
	add(loanCard, 10)

	local investLines = {
		label(T("city.investTitle"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
		label(T("city.investRule", { rate = math.floor(City.INVEST_RATE * 100), hours = City.INVEST_SECONDS // 3600, max = coins(city.investMax or 0) }), {
			TextColor3 = COLORS.muted,
			TextSize = 15,
			LayoutOrder = 2,
		}),
	}
	if (city.invest or 0) > 0 then
		local status = if (city.investReadyIn or 0) > 0
			then T("city.investWaiting", { amount = coins(city.invest), time = minutes(city.investReadyIn) })
			else T("city.investReady", { amount = coins(city.investValue or city.invest) })
		table.insert(investLines, label(status, { LayoutOrder = 3 }))
	end
	local buttons = {
		button(T("city.invest"), function()
			request("invest")
		end, { Name = "Invest", LayoutOrder = 1 }),
	}
	if (city.invest or 0) > 0 then
		table.insert(buttons, button(T("city.withdraw"), function()
			request("withdraw")
		end, { Name = "Withdraw", LayoutOrder = 2, BackgroundColor3 = COLORS.accent, TextColor3 = COLORS.text }))
	end
	table.insert(investLines, row(buttons))
	add(card(investLines), 20)
end

local function renderHotel(city)
	add(label(T("city.hotel.intro"), { TextColor3 = COLORS.muted, TextSize = 15 }), 1)
	local lines = {
		label(T("city.hotelTitle"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
		label(T("city.hotelRule", { price = coins(city.hotelPrice or 0) }), { LayoutOrder = 2 }),
	}
	if (city.hotelReadyIn or 0) > 0 then
		table.insert(lines, label(T("city.hotelWait", { time = minutes(city.hotelReadyIn) }), { TextColor3 = COLORS.muted, LayoutOrder = 3 }))
	else
		table.insert(lines, row({ button(T("city.book"), function()
			request("hotel")
		end, { Name = "Book" }) }))
	end
	add(card(lines), 10)
end

local function locked(text: string)
	return button(text, function() end, { BackgroundColor3 = COLORS.disabled, TextColor3 = COLORS.text, AutoButtonColor = false })
end

-- Agence immobilière : villa du président (3 niveaux), aller à sa villa.
local function renderRealty(city)
	add(label(T("city.realty.intro"), { TextColor3 = COLORS.muted, TextSize = 15 }), 1)
	local level = city.villa or 0
	for i, def in City.VILLA_LEVELS do
		local action
		if i <= level then
			action = locked(T("city.owned"))
		elseif i > level + 1 then
			action = locked(T("city.villa.needPrevious"))
		elseif divisionAllows(def.division) then
			action = button(T(if i == 1 then "city.buy" else "city.upgrade"), function()
				request("villa")
			end)
		else
			action = locked(divisionLabel(def.division))
		end
		action.Name = "Villa_" .. i
		add(card({
			label(T("city.villa.level" .. i), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
			label(T("city.villa.desc" .. i, { price = coins(def.price) }), { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 2 }),
			row({ action }),
		}), 10 + i)
	end
	if level > 0 then
		add(row({ button(T("city.villa.go"), function()
			request("goto", "villa")
			CityController.Close()
		end, { Name = "GoVilla", Size = UDim2.new(0, 200, 0, 44) }) }), 20)
		villaDecorCard(city, 30)
	end
end

-- Capitainerie : yacht du club.
local function renderMarina(city)
	add(label(T("city.marina.intro"), { TextColor3 = COLORS.muted, TextSize = 15 }), 1)
	local action
	if city.yacht then
		action = locked(T("city.owned"))
	elseif divisionAllows(City.YACHT_DIVISION) then
		action = button(T("city.buy"), function()
			request("yacht")
		end)
	else
		action = locked(divisionLabel(City.YACHT_DIVISION))
	end
	action.Name = "BuyYacht"
	add(card({
		label(T("city.yachtTitle"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
		label(T("city.yachtDesc", { price = coins(City.YACHT_PRICE) }), { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 2 }),
		row({ action }),
	}), 10)
	styleCard(city, "yacht", 20, if city.yacht then nil else T("city.style.needYacht"))
end

-- Garage tuning : jantes (achetées une fois) et turbo.
local function renderTuning(city)
	add(label(T("city.tuning.intro"), { TextColor3 = COLORS.muted, TextSize = 15 }), 1)
	local rimsButtons = {}
	for i, rims in City.RIMS do
		local owned = city.rimsOwned and city.rimsOwned[rims.id]
		local text = if city.rims == rims.id then "✓ " .. T("city.rims." .. rims.id)
			elseif owned then T("city.rims." .. rims.id)
			else T("city.rims." .. rims.id) .. " · " .. coins(rims.price)
		local b = button(text, function()
			request("rims", rims.id)
		end, {
			Name = "Rims_" .. rims.id,
			Size = UDim2.new(0, 150, 0, 40),
			TextSize = 15,
			LayoutOrder = i,
			BackgroundColor3 = if city.rims == rims.id then COLORS.gold else COLORS.chip,
			TextColor3 = if city.rims == rims.id then COLORS.panel else COLORS.text,
		})
		table.insert(rimsButtons, b)
	end
	local grid = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 }, {
		create("UIGridLayout", { CellSize = UDim2.new(0.5, -4, 0, 40), CellPadding = UDim2.new(0, 8, 0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
		table.unpack(rimsButtons),
	})
	add(card({
		label(T("city.rimsTitle"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
		label(T("city.rimsRule"), { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 2 }),
		grid,
	}), 10)

	local level = city.turbo or 0
	local nextDef = City.TURBO[level + 1]
	local turboButton = if nextDef
		then button(T("city.turboBuy", { level = level + 1, price = coins(nextDef.price) }), function()
			request("turbo")
		end, { Size = UDim2.new(0, 240, 0, 44) })
		else locked(T("city.turboMaxed"))
	turboButton.Name = "Turbo"
	add(card({
		label(T("city.turboTitle"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
		label(T("city.turboRule", { level = level, max = #City.TURBO, percent = math.floor(City.TURBO_BONUS * 100 * level + 0.5) }), {
			TextColor3 = COLORS.muted,
			TextSize = 15,
			LayoutOrder = 2,
		}),
		row({ turboButton }),
	}), 20)
	-- Style : purement visuel (aucun effet sur la vitesse ni les courses).
	specialPaintCard(city, 30)
	styleCard(city, "neon", 40)
	styleCard(city, "plate", 50)
	styleCard(city, "horn", 60)
end

-- Station-service : plein de super.
local function renderFuel(city)
	add(label(T("city.fuel.intro"), { TextColor3 = COLORS.muted, TextSize = 15 }), 1)
	local lines = {
		label(T("city.fuelTitle"), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
		label(T("city.fuelRule", { price = coins(City.FUEL_PRICE), percent = math.floor(City.FUEL_BONUS * 100), minutes = City.FUEL_SECONDS // 60 }), { LayoutOrder = 2 }),
	}
	if (city.fuelLeft or 0) > 0 then
		table.insert(lines, label(T("city.fuelActive", { time = minutes(city.fuelLeft) }), { TextColor3 = COLORS.muted, LayoutOrder = 3 }))
	else
		table.insert(lines, row({ button(T("city.fill"), function()
			request("fuel")
		end, { Name = "Fill" }) }))
	end
	add(card(lines), 10)
end

-- Départ des courses : choix du circuit, records et gains du jour.
local function renderRace(_city)
	local stats = profile and type(profile.race) == "table" and profile.race or {}
	add(label(T("city.race.intro"), { TextColor3 = COLORS.muted, TextSize = 15 }), 1)
	add(label(T("city.race.rules", {
		max = Race.DAILY_REWARDS,
		left = stats.rewardsLeft or Race.DAILY_REWARDS,
		wins = stats.wins or 0,
	}), { TextSize = 15 }), 2)
	local best = type(stats.best) == "table" and stats.best or {}
	for i, circuit in Race.CIRCUITS do
		local record = best[circuit.id]
		local action = button(T("city.race.create"), function()
			Net.Get("RequestRace"):FireServer("create", circuit.id)
			CityController.Close()
		end, { Name = "Race_" .. circuit.id, Size = UDim2.new(0, 200, 0, 44) })
		add(card({
			label(T("race.circuit." .. circuit.id), { Font = Enum.Font.GothamBold, TextColor3 = COLORS.gold, LayoutOrder = 1 }),
			label(T("race.desc." .. circuit.id, {
				km = string.format("%.1f", circuit.length * 0.3 / 1000),
				points = #circuit.checkpoints,
			}), { TextColor3 = COLORS.muted, TextSize = 15, LayoutOrder = 2 }),
			label(if record then T("city.race.best", { time = Race.FormatTime(record) }) else T("city.race.noBest"), { TextSize = 15, LayoutOrder = 3 }),
			row({ action }),
		}), 10 + i)
	end
end

local RENDERERS = {
	race = renderRace,
	dealer = renderDealer,
	bank = renderBank,
	hotel = renderHotel,
	realty = renderRealty,
	marina = renderMarina,
	tuning = renderTuning,
	fuel = renderFuel,
}

-- Pendant le tutoriel, les boutons « Ma voiture » et « Ville » restent cachés :
-- le nouveau joueur reste à son club jusqu'à son premier match.
function CityController.HudVisible(): boolean
	if type(profile) ~= "table" then
		return false
	end
	local tutorial = profile.tutorial
	return not (type(tutorial) == "table" and not tutorial.completed)
end

function CityController.Refresh()
	local hud = CityController.HudVisible()
	if carButton then
		carButton.Visible = hud
	end
	if cityButton then
		cityButton.Visible = hud
	end
	if carButton then
		local out = profile and profile.city and profile.city.carOut
		carButton.Text = if out then T("city.hud.park") else T("city.hud.car")
	end
	if cityButton then
		cityButton.Text = if inCity then T("city.hud.club") else T("city.hud.city")
	end
	if not popup or not popup.Visible or not current then
		return
	end
	title.Text = T("city." .. current .. ".title")
	for _, child in body:GetChildren() do
		if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
			child:Destroy()
		end
	end
	local city = profile and profile.city
	if type(city) ~= "table" then
		add(label(T("hud.loading")), 1)
		return
	end
	RENDERERS[current](city)
end

function CityController.Open(kind: string)
	if not RENDERERS[kind] or not popup then
		return
	end
	current = kind
	popup.Visible = true
	CityController.Refresh()
end

function CityController.Close()
	current = nil
	if popup then
		popup.Visible = false
	end
end

function CityController.InCity(): boolean
	return inCity
end

function CityController.IsOpen(): (boolean, string?)
	return popup ~= nil and popup.Visible, current
end

function CityController.SetProfile(newProfile)
	if type(newProfile) ~= "table" then
		return
	end
	profile = newProfile
	CityController.Refresh()
end

-- Le personnage est-il dans le centre-ville ? (bouton « Ville » / « Mon club »)
function CityController.UpdatePosition()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local now = root ~= nil and City.IsInside(root.CFrame.Position, 20)
	if now ~= inCity then
		inCity = now
		CityController.Refresh()
	end
end

local function buildHud(parent: Instance)
	carButton = button(T("city.hud.car"), function()
		local out = profile and profile.city and profile.city.carOut
		request(if out then "despawnCar" else "spawnCar")
	end, {
		Name = "CarButton",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, 64),
		Size = UDim2.fromOffset(110, 46),
		BackgroundColor3 = COLORS.panel,
		TextColor3 = COLORS.gold,
		Parent = parent,
	})
	cityButton = button(T("city.hud.city"), function()
		request("goto", if inCity then "club" else "city")
	end, {
		Name = "CityButton",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, 116),
		Size = UDim2.fromOffset(110, 46),
		BackgroundColor3 = COLORS.panel,
		TextColor3 = COLORS.gold,
		Parent = parent,
	})
end

local function buildPopup(parent: Instance)
	popup = create("Frame", {
		Name = "CityPopup",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.8),
		BackgroundColor3 = COLORS.panel,
		Visible = false,
		ZIndex = 5,
		Parent = parent,
	}, {
		corner(14),
		create("UISizeConstraint", { MaxSize = Vector2.new(520, 520) }),
		create("UIStroke", { Color = COLORS.gold, Thickness = 2 }),
	})
	title = label("", {
		Name = "Title",
		Font = Enum.Font.GothamBold,
		TextColor3 = COLORS.gold,
		TextSize = 22,
		Position = UDim2.fromOffset(14, 10),
		Size = UDim2.new(1, -80, 0, 34),
		AutomaticSize = Enum.AutomaticSize.None,
		TextScaled = true,
		Parent = popup,
	})
	button("X", CityController.Close, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 8),
		Size = UDim2.fromOffset(44, 44),
		BackgroundColor3 = COLORS.card,
		TextColor3 = COLORS.text,
		Parent = popup,
	})
	body = create("ScrollingFrame", {
		Name = "Body",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 58),
		Size = UDim2.new(1, -20, 1, -68),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		BorderSizePixel = 0,
		Parent = popup,
	}, {
		create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
end

-- Guichets du centre-ville : le ProximityPrompt ouvre la bonne fenêtre.
local function hookPrompts()
	local ok, service = pcall(function()
		return game:GetService("ProximityPromptService")
	end)
	if not ok or not service or not service.PromptTriggered then
		return
	end
	service.PromptTriggered:Connect(function(prompt)
		local kind = prompt:GetAttribute("CityCounter")
		if type(kind) == "string" then
			CityController.Open(kind)
		end
	end)
end

function CityController.Init(parent: Instance)
	gui = parent
	buildHud(gui)
	CityController.Refresh()
	buildPopup(gui)
	hookPrompts()
	task.spawn(function()
		while gui and gui.Parent do
			task.wait(1)
			pcall(CityController.UpdatePosition)
		end
	end)
end

return CityController
