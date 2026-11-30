--[[
	Finance
	Charges régulières du club : salaires des footballeurs et du staff,
	entretien des installations (stade) et des bâtiments du mode Création.

	Règles (partagées par le serveur, MatchService, et le client, qui affiche) :
	- les charges sont prélevées UNIQUEMENT sur les gains d'un match de
	  championnat, jamais sur le solde : un club ne peut pas être en faillite,
	  ni bloqué, ni passer sous 0 ;
	- elles ne prennent jamais plus de MAX_SHARE (20 %) des gains du match ;
	- gratuites en D7 et D6 (le début de partie ne change pas), à moitié en D5,
	  aux trois quarts en D4, entières à partir de la D3 (DIVISION_FACTOR) ;
	- rien hors ligne, rien sur les coupes, tournois, courses ou cadeaux.

	Équilibré avec tools/economy-sim.js (docs/economy/README.md, 30/11/2026).
]]

local Buildings = require(script.Parent.Buildings)
local Staff = require(script.Parent.Staff)
local Campus = require(script.Parent.Campus)

local Finance = {}

Finance.MAX_SHARE = 0.2 -- part maximale des gains d'un match
Finance.WAGE_FREE_RATING = 55 -- un footballeur noté 55 ou moins ne coûte rien
Finance.WAGE_PER_POINT = 2 -- FC par match et par point de note au-dessus de 55
Finance.STAFF_WAGE_PER_LEVEL = 10 -- FC par match et par niveau de staff
Finance.UPKEEP_PER_LEVEL = 8 -- FC par match et par niveau d'installation au-dessus du 1
Finance.CAMPUS_UPKEEP_PER_LEVEL = 6 -- FC par match et par niveau de bâtiment du mode Création
Finance.DIVISION_FACTOR = { D7 = 0, D6 = 0, D5 = 0.5, D4 = 0.75, D3 = 1, D2 = 1, D1 = 1 }

local function count(value): number
	return if type(value) == "number" and value == value and value > 0 and value < math.huge then math.floor(value) else 0
end

function Finance.Factor(divisionId: any): number
	return Finance.DIVISION_FACTOR[divisionId] or 0
end

-- Charges par match du club (avant le plafond de MAX_SHARE) :
-- { wages, staff, upkeep, campus, total }. Tolère un profil incomplet.
function Finance.Charges(data)
	local result = { wages = 0, staff = 0, upkeep = 0, campus = 0, total = 0 }
	if type(data) ~= "table" then
		return result
	end
	local factor = Finance.Factor(type(data.club) == "table" and data.club.division)
	if factor <= 0 then
		return result
	end
	local wages = 0
	if type(data.squad) == "table" then
		for _, footballer in data.squad do
			local rating = type(footballer) == "table" and count(footballer.rating) or 0
			wages += math.max(0, rating - Finance.WAGE_FREE_RATING) * Finance.WAGE_PER_POINT
		end
	end
	local staffLevels = 0
	if type(data.staff) == "table" then
		for _, def in Staff.List() do
			staffLevels += math.min(count(data.staff[def.id]), #def.levels)
		end
	end
	local buildingLevels = 0
	if type(data.buildings) == "table" then
		for _, def in Buildings.List() do
			buildingLevels += math.max(0, math.min(count(data.buildings[def.id]), #def.levels) - 1)
		end
	end
	local campusLevels = 0
	for _, def in Campus.List() do
		campusLevels += math.min(count(Campus.Level(data.campus, def.id)), #def.levels)
	end
	result.wages = math.floor(wages * factor + 0.5)
	result.staff = math.floor(staffLevels * Finance.STAFF_WAGE_PER_LEVEL * factor + 0.5)
	result.upkeep = math.floor(buildingLevels * Finance.UPKEEP_PER_LEVEL * factor + 0.5)
	result.campus = math.floor(campusLevels * Finance.CAMPUS_UPKEEP_PER_LEVEL * factor + 0.5)
	result.total = result.wages + result.staff + result.upkeep + result.campus
	return result
end

-- Montant réellement prélevé sur un match qui rapporte `gross` FC Coins :
-- jamais plus que MAX_SHARE de ce gain, jamais négatif.
function Finance.ChargeFor(data, gross: number): number
	gross = count(gross)
	local total = Finance.Charges(data).total
	return math.clamp(math.min(total, math.floor(gross * Finance.MAX_SHARE)), 0, gross)
end

return Finance
