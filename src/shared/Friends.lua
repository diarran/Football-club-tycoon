--[[
	Friends
	Clubs entre amis : invitations Roblox, indicateur « Ami », matchs amicaux.

	- Inviter : fenêtre officielle de Roblox (SocialService). Quand un ami
	  rejoint le jeu grâce à une invitation ou un lien de parrainage Roblox,
	  le serveur le voit (GetJoinData().ReferredByPlayerId) :
	    • l'ami reçoit INVITEE_WELCOME une seule fois par compte ;
	    • celui qui a invité reçoit INVITER_REWARD une fois par ami,
	      MAX_INVITER_REWARDS fois au maximum (même s'il n'est pas sur le
	      même serveur : la prime l'attend jusqu'à sa prochaine connexion).
	  C'est le « système de parrainage » prévu par Roblox : la prime n'est
	  versée que si l'ami vient vraiment jouer, jamais pour un simple envoi.
	- Match amical : défi sans mise entre deux clubs du serveur (amis Roblox
	  ou non). Chaque club joue avec ses titulaires et le style qu'il choisit
	  au moment d'envoyer ou d'accepter. Petit bonus FRIENDLY_BONUS pour
	  chacun (+ FRIENDLY_WIN_BONUS au gagnant), FRIENDLY_BONUS_PER_DAY fois
	  par jour. Anti-abus : la même paire de clubs ne peut rejouer un amical
	  qu'après FRIENDLY_PAIR_COOLDOWN_SECONDS. Bilan face à face gardé pour
	  les FRIENDLY_RECORD_MAX derniers adversaires.
]]

local Friends = {}

Friends.INVITEE_WELCOME = 500
Friends.INVITER_REWARD = 500
Friends.MAX_INVITER_REWARDS = 10
Friends.FRIENDLY_BONUS = 50
Friends.FRIENDLY_BONUS_PER_DAY = 3
Friends.FRIENDLY_WIN_BONUS = 25 -- en plus pour le gagnant (seulement si bonus du jour)
Friends.FRIENDLY_PAIR_COOLDOWN_SECONDS = 300 -- même paire : un amical toutes les 5 min
Friends.FRIENDLY_RECORD_MAX = 30 -- adversaires gardés dans le bilan face à face
Friends.PENDING_STORE = "Referrals_v1" -- primes de parrainage en attente (inviteur absent)
Friends.MAX_PENDING = 20

return Friends
