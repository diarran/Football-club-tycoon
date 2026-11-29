--[[
	TransferMarket
	Marché des transferts entre vrais joueurs (tous les serveurs du jeu).
	Règles et montants partagés par le serveur (MarketService) et le client.

	- Un club de Division 5 ou plus met en vente un de ses footballeurs à un
	  prix en FC Coins (entre MinPrice et MaxPrice, calculés d'après la note).
	- Le joueur vendu quitte l'effectif tout de suite (il est « en vitrine »)
	  et revient si l'annonce expire ou si le vendeur la retire.
	- L'acheteur paie le prix ; le vendeur reçoit le prix moins la taxe du
	  marché (les FC Coins de la taxe disparaissent : pas d'argent créé).
	- Code admin (mode illimité) : ni achat ni vente, et un footballeur recruté
	  ou entraîné avec l'argent illimité ne peut jamais être vendu.
]]

local Config = require(script.Parent.Config)
local PlayerConfig = require(script.Parent.PlayerConfig)

local TransferMarket = {}

TransferMarket.RECORD_STORE = "TransferMarket_v1" -- DataStore : une clé par annonce (source de vérité)
TransferMarket.INDEX_MAP = "TransferMarketIndex_v1" -- MemoryStore : vitrine lue par tous les serveurs

TransferMarket.MAX_LISTINGS = 3 -- annonces en cours par club
TransferMarket.DURATION_SECONDS = 48 * 3600 -- durée d'une annonce
TransferMarket.TAX = 0.10 -- part du prix retenue par le marché
TransferMarket.MIN_PRICE = 100
TransferMarket.MAX_PRICE_FACTOR = 3 -- prix maximum = 3 × prix conseillé
TransferMarket.MIN_PRICE_FACTOR = 0.25 -- prix minimum = 1/4 du prix conseillé
TransferMarket.PRICE_PRESETS = { 0.75, 1, 1.5 } -- boutons « bas / conseillé / haut »
TransferMarket.BROWSE_CACHE_SECONDS = 15 -- une lecture de la vitrine par serveur au plus
TransferMarket.CHECK_SECONDS = 30 -- vérification des ventes des clubs présents
TransferMarket.MAX_SHOWN = 40 -- offres affichées
TransferMarket.MAX_NAME_LENGTH = 40

-- Clé de la vitrine (MemoryStore) : les annonces les plus récentes d'abord
-- (fin la plus lointaine en tête), pour que la lecture des 200 premières
-- lignes montre toujours les dernières offres, quel que soit le vendeur.
function TransferMarket.IndexKey(id: string, expiresAt: number): string
	local rest = math.clamp(9999999999 - math.floor(tonumber(expiresAt) or 0), 0, 9999999999)
	return string.format("%010d", rest) .. "_" .. id
end

local function round(amount: number, step: number): number
	return math.floor(amount / step + 0.5) * step
end

-- Prix conseillé d'après la note et le potentiel (proche des transferts des
-- divisions : note 56 ≈ 6 000 FC, note 76 ≈ 48 000 FC).
function TransferMarket.SuggestedPrice(rating: number, potential: number?): number
	rating = tonumber(rating) or 40
	potential = math.max(rating, tonumber(potential) or rating)
	local effective = rating + 0.3 * (potential - rating)
	local price = 6000 * 1.11 ^ (effective - 56)
	return math.max(TransferMarket.MIN_PRICE, round(price, 50))
end

function TransferMarket.MinPrice(rating: number, potential: number?): number
	return math.max(
		TransferMarket.MIN_PRICE,
		round(TransferMarket.SuggestedPrice(rating, potential) * TransferMarket.MIN_PRICE_FACTOR, 50)
	)
end

function TransferMarket.MaxPrice(rating: number, potential: number?): number
	return round(TransferMarket.SuggestedPrice(rating, potential) * TransferMarket.MAX_PRICE_FACTOR, 50)
end

-- Prix proposés par les boutons de mise en vente.
function TransferMarket.Presets(rating: number, potential: number?): { number }
	local suggested = TransferMarket.SuggestedPrice(rating, potential)
	local list = {}
	for _, factor in TransferMarket.PRICE_PRESETS do
		table.insert(
			list,
			math.clamp(
				round(suggested * factor, 50),
				TransferMarket.MinPrice(rating, potential),
				TransferMarket.MaxPrice(rating, potential)
			)
		)
	end
	return list
end

function TransferMarket.ValidPrice(price, rating: number, potential: number?): boolean
	return type(price) == "number"
		and price == price
		and price == math.floor(price)
		and price >= TransferMarket.MinPrice(rating, potential)
		and price <= TransferMarket.MaxPrice(rating, potential)
end

-- Somme reçue par le vendeur.
function TransferMarket.SellerShare(price: number): number
	return math.floor(price * (1 - TransferMarket.TAX))
end

local function int(v, lo: number, hi: number, default: number): number
	v = tonumber(v)
	if not v or v ~= v then
		return default
	end
	return math.clamp(math.floor(v), lo, hi)
end

-- Fiche du footballeur publiée dans l'annonce (seulement ce que l'acheteur
-- reçoit) : jamais de champ venu tel quel d'un autre serveur.
function TransferMarket.SanitizeFootballer(f)
	if type(f) ~= "table" then
		return nil
	end
	local position = if type(f.position) == "string" and PlayerConfig.Positions[f.position] then f.position else nil
	local name = if type(f.name) == "string" then string.sub(f.name, 1, TransferMarket.MAX_NAME_LENGTH) else nil
	if not position or not name or name == "" then
		return nil
	end
	local rating = int(f.rating, 1, PlayerConfig.MAX_RATING, 40)
	return {
		name = name,
		age = int(f.age, 15, 45, PlayerConfig.AGE_MIN),
		position = position,
		rating = rating,
		potential = int(f.potential, rating, PlayerConfig.MAX_RATING, rating),
	}
end

-- Ligne de la vitrine (MemoryStore) ou annonce lue d'un autre serveur.
function TransferMarket.SanitizeOffer(o)
	if type(o) ~= "table" or type(o.id) ~= "string" or #o.id > 40 then
		return nil
	end
	local f = TransferMarket.SanitizeFootballer(o.f)
	local price = tonumber(o.price)
	if not f or not price or price ~= price or price < 0 or price > Config.MAX_COINS then
		return nil
	end
	return {
		id = o.id,
		seller = int(o.seller, 0, 2 ^ 53, 0),
		club = if type(o.club) == "string" then string.sub(o.club, 1, 40) else "?",
		f = f,
		price = math.floor(price),
		expiresAt = int(o.expiresAt, 0, 2 ^ 53, 0),
	}
end

return TransferMarket
