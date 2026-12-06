--[[
	Help
	« Aide » du jeu : une courte FAQ et une fiche par système (stade, mode
	Création, matchs, tactiques, coupes, ligues, marché, charges du club,
	ville, voitures, courses, banque, quartiers…). Affichée dans le même panneau que les
	« Nouveautés » (DiscoveryController, onglet « ❓ Aide ») : pas de second
	bouton sur l'écran.

	Astuces contextuelles : les fiches qui parlent de ce que le joueur regarde
	(onglet du menu ouvert, centre-ville, voiture conduite) passent en tête,
	ouvertes et marquées « 📍 Ici ». Les autres restent repliées (une ligne),
	ce qui garde le panneau léger sur téléphone.

	Rien n'est envoyé au serveur : l'aide ne donne ni argent ni objet.
	Textes : « help.<id>.title », « help.<id>.text », « help.faq.<id>.q/.a ».
	go : même forme que dans Discovery (« Y aller ») ; go.guide = flèche guide
	vers la prochaine amélioration (PadController).
]]

local Help = {}

-- Fiches dans l'ordre de la progression. tabs : onglets du menu où la fiche
-- est une astuce contextuelle ; city / driving : en ville / en voiture.
Help.TOPICS = {
	{ id = "start", icon = "💰", go = { tab = "Home" }, tabs = { "Home" } },
	-- Boutons au sol : « Y aller » rallume la flèche vers la prochaine amélioration.
	{ id = "pads", icon = "🟢", go = { guide = true }, tabs = { "Stadium", "Creation" } },
	{ id = "stadium", icon = "🏟️", go = { tab = "Stadium" }, tabs = { "Stadium" } },
	{ id = "creation", icon = "🏗️", go = { tab = "Creation" }, tabs = { "Creation" } },
	{ id = "squad", icon = "👥", go = { tab = "Squad" }, tabs = { "Squad" } },
	{ id = "market", icon = "🔁", go = { tab = "Squad" }, tabs = { "Squad" } },
	{ id = "matches", icon = "⚽", go = { tab = "Matches" }, tabs = { "Matches" } },
	{ id = "tactics", icon = "📋", go = { tab = "Matches" }, tabs = { "Matches" } },
	{ id = "cups", icon = "🏆", go = { tab = "Matches" }, tabs = { "Matches" } },
	{ id = "rivals", icon = "🔥", go = { tab = "Matches" }, tabs = { "Matches", "Home" } },
	{ id = "press", icon = "🎤", go = { tab = "Home" }, tabs = { "Home" } },
	{ id = "leagues", icon = "🤝", go = { tab = "Ranking" }, tabs = { "Ranking" } },
	-- Fans et maillots (Fans.lua) : tuile et liste sur l'accueil.
	{ id = "fans", icon = "📣", go = { tab = "Home" }, tabs = { "Home" } },
	{ id = "management", icon = "💼", go = { tab = "Management" }, tabs = { "Management" } },
	{ id = "charges", icon = "🧾", go = { tab = "Management" }, tabs = { "Management" } },
	{ id = "prestige", icon = "⭐", go = { tab = "Prestige" }, tabs = { "Prestige" } },
	{ id = "city", icon = "🏙️", go = { city = "dealer" }, city = true },
	{ id = "cars", icon = "🚗", go = { car = true }, driving = true },
	{ id = "races", icon = "🏁", go = { city = "race" }, city = true, driving = true },
	{ id = "bank", icon = "🏦", go = { city = "bank" }, city = true },
	{ id = "districts", icon = "🏡", go = { city = "realty" }, city = true, driving = true },
}

-- Questions fréquentes (toujours en bas, repliées).
Help.FAQ = { "coins", "broke", "save", "locked", "friends", "language" }

local byId = {}
for _, topic in Help.TOPICS do
	byId[topic.id] = topic
end

function Help.Get(id: string)
	return byId[id]
end

-- context = { tab = onglet ouvert ou nil, inCity = bool, driving = bool }
function Help.InContext(topic, context): boolean
	if type(topic) ~= "table" or type(context) ~= "table" then
		return false
	end
	if context.driving == true and topic.driving then
		return true
	end
	if context.inCity == true and topic.city then
		return true
	end
	if type(context.tab) == "string" and topic.tabs then
		for _, tab in topic.tabs do
			if tab == context.tab then
				return true
			end
		end
	end
	return false
end

-- Liste ordonnée pour l'affichage : { topic, here = bool }, fiches du
-- contexte d'abord (dans l'ordre de TOPICS), puis toutes les autres.
function Help.Ordered(context)
	local first, rest = {}, {}
	for _, topic in Help.TOPICS do
		if Help.InContext(topic, context) then
			table.insert(first, { topic = topic, here = true })
		else
			table.insert(rest, { topic = topic, here = false })
		end
	end
	for _, entry in rest do
		table.insert(first, entry)
	end
	return first
end

return Help
