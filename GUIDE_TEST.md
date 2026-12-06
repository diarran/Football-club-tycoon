# Tester le jeu (environ 45 minutes)

## 1. Récupérer le fichier du jeu

1. Clique sur ce lien : il télécharge toujours la **dernière version** construite
   (pas besoin d'être connecté) :
   https://nightly.link/diarran/Football-club-tycoon/workflows/build/main/FootballClubTycoon-place.zip
   Si le lien ne marche pas : sur GitHub, onglet **Actions** > **Construire la place** >
   le dernier passage avec une coche verte > en bas, **Artifacts** > `FootballClubTycoon-place`
   (https://github.com/diarran/Football-club-tycoon/actions/workflows/build.yml?query=branch%3Amain).
2. Un fichier `.zip` se télécharge. Double-clique dessus pour l'ouvrir : à l'intérieur se
   trouve `FootballClubTycoon.rbxlx`.

## 2. Ouvrir le jeu dans Roblox Studio

1. Installe Roblox Studio si besoin (https://create.roblox.com) et connecte-toi.
2. Double-clique sur `FootballClubTycoon.rbxlx` (ou, dans Studio : **Fichier** > **Ouvrir
   depuis un fichier**).
3. Ouvre la fenêtre des messages : onglet **Affichage** (View) > **Sortie** (Output).
   Les lignes en **rouge** sont des erreurs : copie-les si tu en vois.

## 3. Jouer seul

Clique sur **Play** (ou touche F5). Pour arrêter : **Stop** (Maj + F5).
Le message « Mode test : la progression n'est pas sauvegardée » est normal ici.

## 4. Jouer à 2

Onglet **Test** > dans la zone **Clients and Servers**, choisis **Local Server** et
**2 Players**, puis **Start**. Trois fenêtres s'ouvrent : le serveur et deux joueurs.
Joue dans les fenêtres des joueurs. Pour finir : **Cleanup** (ou Stop) dans la fenêtre
principale.

## 5. Ce qu'il faut vérifier (36 points, environ 69 minutes)

Note ✅ ou ❌ pour chaque point, avec son numéro. Si c'est ❌, fais une capture
d'écran. Pendant tout le test, la fenêtre **Sortie** ne doit montrer **aucune ligne
rouge**.

**Seul (Play)**

1. **Base** (déjà validée le 26/11) : ton personnage apparaît sur ton terrain, le haut
   de l'écran montre l'écusson, le club, **D7** et **2 500 FC** ; le bouton **Club**
   ouvre le menu.
2. **Début de partie** : les **9 onglets** sont visibles, mais **Gestion**,
   **Création**, **Classement** et **Prestige** ont un cadenas 🔒 (un clic explique quand ils
   s'ouvrent). Le bouton **Club** et l'onglet à utiliser sont en **doré**. Suis le
   bandeau vert du tutoriel jusqu'au bout : un message annonce « Nouvel onglet
   débloqué : Gestion », puis le bandeau montre **Objectif de départ 1/6**. Fais une
   2e amélioration dans **Stade** : le bandeau devient doré, **Récupérer +250 FC**
   ajoute 250 FC et passe à l'objectif 2/6.
2 bis. **Boutons au sol** : sur ton terrain, **3 carrés de couleur** sont posés au sol
   avec un panneau au-dessus (nom, niveau et prix, ex. « ⭐ Vestiaires · niv. 2 » et
   « 1 500 FC »). Un **rayon doré** part de ton personnage vers le bouton marqué ⭐,
   avec une flèche ⬇ qui flotte au-dessus. Marche sur un bouton **vert** : l'achat se
   fait (message vert, l'installation change, le solde baisse) et un **nouveau bouton**
   apparaît. Sur un bouton **rouge**, un message dit combien il te manque, rien n'est
   acheté. Dans **Paramètres**, coupe **Flèche vers la prochaine amélioration** : le
   rayon disparaît ; dans **✨ Nouveautés → ❓ Aide**, **🧭 Montrer la prochaine
   amélioration** le rallume. L'onglet **Stade** achète toujours comme avant.
3. **Code admin** : dans **Paramètres**, la carte **Code admin** est là (tu es le
   créateur). Ton code active l'argent illimité (**∞ FC**) et ouvre tous les onglets
   d'un coup ; chacun s'ouvre sans erreur. Garde-le activé pour la suite du test, puis
   à la fin, le même code le désactive et rend ton solde.
4. **Tableau de bord du club** (onglet **🏠 Accueil**, nouveau look noir et or) :
   - les onglets ont une **icône** devant leur nom ; l'onglet ouvert est **doré** ;
   - en haut, une **bannière** : écusson doré avec le sigle du club, « FOOTBALL CLUB
     TYCOON », le **nom du club en grand**, une pastille **Division 7** et, à droite,
     **SOLDE DU CLUB** en gros chiffres dorés (le même montant qu'en haut à gauche) ;
     derrière, un **stade dessiné** (tribunes dorées, pelouse rayée) ;
   - dessous, **4 tuiles** : **Montée en Division 6** (points + barre dorée + prime),
     **Réputation du club**, **Bilan** (blocs vert / gris / rouge V, N, D) et
     **Trophées** ;
   - en **deux colonnes** : **Missions du jour** (barre verte et prime dorée pour
     chacune) avec le **Cadeau du jour** (7 cases, le jour actuel en or), et à droite
     **Saison de la semaine** (tableau, ton club en doré) puis **Événement de la
     semaine** (barre orange, étapes) ; tout en bas, **Nom du club** et **Soutiens le
     jeu** ;
   - sous le solde (en haut à gauche), la ligne verte de l'événement **« fin dans … »**.
   Onglet **🏟️ Stade** : une **carte par installation** (icône, ruban « Niveau 1 / 5 »,
   barres dorées, description, gros bouton vert **Améliorer · prix**). Clique
   **Améliorer** sur le Terrain principal : le ruban passe à **Niveau 2 / 5**.
   Onglet **👕 Effectif** : en haut, **EFFECTIF**, le nombre de joueurs, la **note
   moyenne** et le bouton vert **Recruter** ; chaque joueur est une carte avec, à
   gauche, une pastille **or** (note 75+), **argent** (65+) ou **bronze**, sa note en
   grand et son poste ; une ★ marque les titulaires ; une barre d'énergie verte (orange
   si fatigué). Onglet **📅 Matchs** : chaque adversaire a une **affiche** (ton écusson
   doré **VS** le sien) et un grand bouton vert **▶ Jouer** ; la tactique choisie est
   **dorée**. Onglet **🏆 Classement** : la carte **Classement de la Division …** est
   un tableau avec un petit écusson par club, les points à droite et **ta ligne en
   doré**.
5. **Réputation et presse** : dans **Accueil**, la carte **Réputation du club** montre
   « … / 100 · Club local » avec une barre dorée. Gagne un match par 3 buts d'écart ou
   plus (ou monte de division) : le résultat affiche **« Réputation : +… »** et **« Les
   journalistes veulent te parler ! »**. Clique **Continuer** : la fenêtre **🎤
   Conférence de presse** pose une question avec **3 réponses** (humble, ambitieuse,
   provocante) et **Ne pas répondre**. Choisis une réponse : un message vert confirme
   l'effet, et la bannière de l'accueil affiche une pastille orange (ex. « 🔥 Fans
   chauds »). Tant que tu n'as pas répondu, un **bandeau doré « Les journalistes
   t'attendent »** avec un bouton **Répondre** reste sur l'accueil. Rien n'est jamais perdu en argent.
5 bis. **Interview d'après-match** : joue un match normal (par exemple un nul ou une
   victoire par 1 but). Le résultat affiche **« 🎙️ Un journaliste t'attend pour
   l'interview d'après-match ! »**. Clique **Continuer** : la fenêtre **🎙️ Interview
   d'après-match** pose une question qui dépend du score (victoire, nul ou défaite) avec
   **3 réponses** : humble, confiante, critique. Sous chaque réponse, son effet (ex.
   « Confiant · Réputation +2 · Supporters : billetterie +5 % au prochain match du
   championnat »).
   Choisis **la réponse confiante** : un message vert confirme, et la bannière de
   l'accueil affiche la pastille verte **« 📣 Supporters motivés »**. Au match
   suivant, le résultat affiche **« Effet de la presse et des supporters : +… »**, puis la ligne 📣
   disparaît. Après un gros score, c'est la **conférence de presse** qui s'ouvre, pas
   l'interview. Bonus : joue un match, **quitte le jeu sans répondre** et reviens dans
   les 15 minutes : la fenêtre de l'interview **se rouvre toute seule** (après l'accueil).
5 ter. **Derbys et rivalités** : dans **Matchs**, joue **3 matchs** contre le même club
   fictif (le même bouton **Jouer**). Sous son nom apparaît **« Bilan : … V · … N · … D »**,
   puis, après le 3e match, la bannière rouge **« 🔥 DERBY · billetterie +30 % »**. Joue
   ce derby : au coup d'envoi, la bannière commence par **« 🔥 DERBY »** ; le résultat
   affiche **« Derby (billetterie) : +… »** et **« 🔥 Derby gagné ! · Bilan face à … »**
   (ou « Derby joué » si tu ne gagnes pas). Juste après, sous ce club : **« Rival ·
   prochain derby dans … min »**. Sur l'**accueil**, la carte **🔥 Rivalités** montre ce
   club, son bilan et **« Derbys joués : 1 »**. Si tu as construit le **Musée**, le
   tableau du palmarès affiche **« Grand rival : … »**. À 2 joueurs (Jouer à 2) : sous le
   club de l'autre joueur, la bannière **DERBY** est là dès le premier match.
   **Un seul derby toutes les 10 min** : si un 2e club est aussi ton rival, le jouer
   juste après un derby n'est **pas** un derby (pas de ligne « Derby (billetterie) »).
   Dans **✨ Nouveautés → ❓ Aide**, les fiches **🔥 Derbys et rivalités** et **🎤
   Interviews et conférences de presse** sont là (en tête quand l'onglet Matchs ou
   Accueil est ouvert).
5 quater. **Fans et maillots** : sur l'**accueil**, la tuile **📣 Fans** montre le nombre
   de fans du club. Joue un match et gagne-le : dans le résultat, la ligne **« 📣 Fans : …
   (+…) »** est dorée (le nombre monte), puis **« 👕 … maillots vendus · le plus vendu : … »**.
   Perds un match : les fans baissent un peu (ligne grise, « -… »). Retourne à l'accueil :
   la tuile Fans a changé et le bloc **👕 Maillots les plus vendus** liste tes joueurs,
   le meilleur en tête (tes meilleurs joueurs vendent le plus). Plus tu montes de
   division et plus ta réputation est haute, plus tu as de fans.
6. **Match en 3D** : dans **Matchs**, clique **Jouer** sous un adversaire ; le match se
   joue sur ton terrain, les buts font jaillir des **confettis** avec un son. À la fin,
   la fenêtre de résultat montre les buteurs (une ligne par équipe), les récompenses et
   **« +… points d'événement »** ; la mission « Joue … matchs » avance.
7. **Tactique** : en haut de **Matchs**, **5 boutons** (Équilibrée, Offensive,
   Défensive, Contre-attaque, Pressing) et une phrase dit ce que bat le style choisi.
   Sous chaque adversaire, une ligne **« Style de jeu : … »** et un conseil. Clique le
   style conseillé : la ligne devient verte **« ✓ Avantage tactique »** ; un style
   contré la rend rouge **« ✗ Attention »**. Joue avec l'avantage : le match 3D
   commence par **« … contre … : coup d'envoi ! »** et le résultat affiche
   **« Avantage tactique : … »**.
8. **Météo et jour/nuit** : en haut de **Matchs**, la carte **« Météo au stade : … »**
   dit le temps du moment (☀️ Beau temps, ☁️ Nuageux, 🌧️ Pluie, 💨 Vent ; ❄️ Neige
   seulement de décembre à février), le style avantagé et la météo suivante. Le ciel
   suit : pluie qui tombe, léger brouillard. Une journée dure **20 minutes** : à la
   nuit, les **projecteurs** du stade et les lampadaires s'allument. Un match de nuit
   ou sous la pluie commence par « … · 🌧️ Pluie · 🌙 Nuit ». Dans **Paramètres**,
   **Effets météo** sur **Désactivé** fait disparaître la pluie et le brouillard.
9. **Coupe nationale** : dans **Matchs**, **sous les adversaires du championnat**, la
   carte **🏆 Coupe nationale** montre « 16es de finale : contre … (Division …,
   note … ) », le style de l'adversaire et la prime. Clique **Lancer le match de
   coupe** : le match se joue en 3D, puis le résultat dit **« Qualifié ! +… FC
   Coins »** (ou « Éliminé… »). La carte affiche le tour joué (✅ ou ❌) et
   **« Prochain tour possible dans 20 min »** ; l'énergie des joueurs et les points de
   division n'ont pas bougé.
10. **Coupe d'Europe** : dans **Matchs**, la carte **🌍 Coupe d'Europe des clubs**. Si
    ton club est sous la D3, la carte dit seulement qu'elle se débloque en D3. Si ton
    club est en D3 ou plus : **Inscrire mon club** fait apparaître un classement de 8
    clubs (👤 = club d'un vrai joueur ; dans Studio, des clubs fictifs, c'est normal).
    **Lancer le match européen** : le replay puis le résultat s'affichent, et la carte
    indique le prochain match dans 30 min.
11. **Entraînement et composition** : dans **Effectif**, clique **Entraîner** sous un
   joueur : sa ligne **XP** augmente et le bouton passe en **Repos**. Recrute jusqu'à
   6 joueurs : **Faire jouer** sur un remplaçant le rend **Titulaire** à la place d'un
   autre (il y a toujours 5 titulaires).
12. **Blessures et cartons** : joue une dizaine de matchs d'affilée (les joueurs se
    fatiguent) : de temps en temps, la fenêtre de résultat montre une ligne
    **Infirmerie** (🤕 blessé quelques minutes, 🟨 carton jaune, 🟥 carton rouge).
    Dans **Effectif**, ce joueur est marqué **Indisponible** avec le temps de retour,
    et un remplaçant joue à sa place. Après le match suivant, « ✅ … a purgé sa
    suspension » s'affiche pour un joueur suspendu.
13. **Gestion** : **Embaucher** le Médecin fait baisser le solde (ou reste à ∞ avec le
    code admin) ; **Signer le contrat** d'un sponsor le fait passer dans « Les contrats
    de sponsoring ».
14. **Mode Création** : onglet **Création** (ouvert grâce au code admin). En haut,
    **« Parcelles débloquées : 0 / 12 »** et une grille de 12 parcelles 🔒. Il faut
    être au moins en **D6** : si ton club est encore en D7, gagne encore quelques
    matchs. Clique **1 🔒**, puis **Débloquer** : la parcelle devient libre. Clique
    **Construire sur la parcelle 1** : le bâtiment apparaît en 3D derrière ton stade.
    Dans sa fiche, **Tourner** le fait pivoter et **Déplacer** l'envoie sur une autre
    parcelle débloquée (débloques-en une 2e). **Améliorer** le fait monter jusqu'au
    niveau 3.
14 bis. **Musée du club** : dans **Création**, construis le **Musée du club** sur une
    parcelle, puis entre dedans par la porte vitrée. Chaque vitrine montre un **vrai
    trophée** du club (bouclier pour une montée, coupe pour la coupe nationale, grande
    coupe d'argent pour la Coupe d'Europe…) avec une **petite plaque dorée** qui donne
    son nom ; une vitrine vide dit **« Prochain trophée ici »**. Sur le mur de gauche, le grand tableau **PALMARÈS** liste trophées,
    titres, coupes, bilan, plus large victoire et **meilleurs buteurs**. Joue un match
    de championnat avec au moins un but, reviens au musée : le buteur apparaît sur le
    tableau, sans que le décor se reconstruise. **Améliorer** le musée jusqu'au niveau
    3 donne 12 vitrines et ton plus beau trophée en géant au milieu de la salle.
15. **Prestige** : la salle des trophées et les objets de personnalisation s'affichent
    (la boutique Robux reste cachée tant que ses numéros ne sont pas renseignés).
16. **Succès** : gagne un match : un message annonce **« Succès débloqué : Première
    victoire »** et l'**Accueil** montre une carte dorée avec **Voir mes succès**. Ce
    bouton ouvre **Prestige**, où la carte **Succès : 1/20** liste les 20 succès avec
    leur progression (ex. « Progression : 1/10 »). **Récupérer 100 FC** ajoute 100 FC
    et la ligne passe à « Récompense déjà récupérée ». (Les badges Roblox ne se donnent
    pas dans Studio : c'est normal, voir GUIDE_BADGES.md.)
17. **Couleurs et maillot du club** : dans **Prestige**, tout en haut, la carte
    **Identité du club**. Clique une pastille de **Couleur principale** (par exemple
    violet) : un ✓ apparaît, l'aperçu du maillot change, et ton terrain (sièges des
    tribunes, drapeaux, portique) se repeint. Choisis un **Motif du maillot**
    (Moitié-moitié est gratuit) puis un **Écusson** (1 à 6) : l'écusson du HUD change.
    Lance un match : tes joueurs portent le motif et un short à ta couleur secondaire.
    **Tout remettre d'origine** remet tout comme avant.
18. **Supporters et passants** : reste sur ton terrain. Des supporters marchent
    vers la **Boutique** et le stade, des gardiens et des joueurs bougent ; toutes les
    45 secondes un **« +N »** apparaît et ton solde monte un peu. De temps en temps, un
    message dit **« Tes supporters ont dépensé … »**. Va dans la ville : tu ne gagnes
    plus rien des supporters tant que tu n'es pas à ton club.
18 bis. **Nouveautés** (après le tutoriel et **3 matchs joués**) : à gauche, au-dessus
    de **Club**, un bouton **✨ Nouveautés** apparaît (il est caché pendant le
    tutoriel : c'est normal). En haut à droite, une petite carte **« 🏙️ Nouveauté :
    Le centre-ville »** s'affiche. Clique **Y aller** : tu arrives en ville et une
    étiquette dorée **📍 Le centre-ville · … m** flotte au-dessus du concessionnaire
    (elle disparaît quand tu es devant). La carte devient **« ✅ Découverte réussie »** :
    **Récupérer +200 FC** ajoute 200 FC. Clique **✨ Nouveautés** : la liste montre
    les 9 découvertes, **✓ Fait** pour le centre-ville, un cadenas et la condition
    pour les autres (par exemple « Se débloque en division 5 » pour la villa). En
    bas, **Cartes de conseil** : **Désactivé** coupe les cartes (le bouton reste).
    Une nouvelle carte n'arrive jamais plus d'une fois toutes les 3 minutes.
18 ter. **Aide** : ouvre le menu sur l'onglet **Matchs**, puis clique **✨ Nouveautés**.
    En haut du panneau, deux onglets : **Nouveautés** et **Aide** (s'il n'y a rien
    de neuf, le panneau s'ouvre directement sur **Aide**). Dans **Aide**, les fiches
    **Les matchs**, **Les tactiques** et **Les coupes** sont en haut, en doré, avec
    **📍 Ici**, et déjà ouvertes. Touche **Le stade** : son texte s'ouvre ; **Y aller**
    ouvre l'onglet **Stade**. Touche **La banque** puis **Y aller** : tu vas en ville
    et l'étiquette **📍 La banque · … m** flotte au-dessus du guichet. En bas, les
    **Questions fréquentes** s'ouvrent au toucher. Change la langue dans
    **Paramètres** : l'Aide suit.
19. **Centre-ville et voiture** : à gauche de l'écran, sous **Club**, les boutons
    **Ma voiture** et **Ville** (ils restent cachés pendant le tutoriel : c'est
    normal). Clique **Ville** : tu arrives au centre-ville (rond-point au ballon
    géant, feux, voitures qui roulent). Clique **Ma voiture**, assieds-toi dedans et
    roule avec **Z Q S D** ou les flèches : un compteur de vitesse s'affiche. Au
    **Concessionnaire auto**, choisis une couleur de peinture ; à la **Banque du
    football**, **Emprunter** ajoute des FC Coins, puis **Rembourser** les retire.
    Si le code admin est actif, la banque répond « Mode illimité … la banque est
    fermée » : c'est voulu. Clique **Mon club** pour revenir.
20. **Villa, yacht et garage** : avec le code admin actif (tout est gratuit), va à
    l'**Agence des collines** (au nord de la ville), achète la villa, puis clique
    **Aller à ma villa** : elle est sur les collines, aux couleurs de ton club. À la
    **Marina** (au sud, au bord de la mer), achète le yacht. Change ta **Couleur
    principale** dans **Prestige** : la villa, le yacht et ta voiture sortie prennent
    la nouvelle couleur tout de suite. Au **Garage tuning**, essaie des jantes ; à la
    **Station-service**, fais le plein.
20 bis. **Style de la voiture, de la villa et du yacht** (code admin actif = tout est
    gratuit) : sors ta voiture et va au **Garage tuning**. Sous **Peintures spéciales**,
    choisis **Blanc nacré** : la voiture change tout de suite. Sous **Néons sous la
    voiture**, choisis **Bleu** : une lumière bleue apparaît sous la voiture. Sous
    **Plaques**, choisis **Noir et or** : le nom de ton club est écrit sur les plaques
    avant et arrière. Sous **Klaxons**, choisis **Mélodie**, monte dans la voiture et
    appuie sur le bouton **Klaxon** (à gauche du compteur, ou la touche H) : tu entends
    3 notes et les phares clignotent. Ta vitesse ne change pas (aucun avantage en course).
    À l'**Agence des collines**, sous **Décorations de la villa**, achète **Lumières du
    jardin**, **Jacuzzi** et **Statue dorée** puis **Aller à ma villa** : elles sont dans
    le jardin. Touche encore **Lumières du jardin** : elles disparaissent (gratuit pour
    les remettre). L'**Héliport** demande la villa niveau 2. À la **Marina**, sous
    **Coque du yacht**, choisis **Nuit et or** : le yacht devient noir avec une bande dorée.
21. **Classement** : la carte **Classement mondial** et ses 3 boutons (Cette semaine,
    Meilleurs clubs, Trophées) ; dans Studio elle dit « Mode test : seulement les clubs
    de ce serveur ». Sur la place, le grand panneau **CLASSEMENT MONDIAL** change de
    tableau toutes les 12 secondes.
22. **Langue et son** : dans **Paramètres**, 4 boutons de langue. **English**,
    **Español** puis **Português** traduisent tout le menu et les panneaux du stade
    (aucun mot français), puis remets **Français**. **Volume du son** sur **Muet**
    coupe les sons.
23. **Téléphone** : onglet **Test** > **Device**, choisis un téléphone. Les onglets
    passent sur **2 rangées**, tous lisibles, et le contenu reste dessous. Dans
    **Matchs**, le premier bouton **Jouer** arrive avant la Coupe nationale. Joue un
    match : si la fenêtre de résultat est plus haute que l'écran, on peut la faire
    défiler et le bouton **Continuer** reste atteignable. Marche ensuite jusqu'au
    terrain le plus éloigné : le décor se charge pendant que tu avances, et une fois
    arrivé rien ne manque (bâtiments, arbres, panneaux).

**À 2 joueurs (Local Server, 2 Players)**

24. **Deux clubs** : chaque joueur a son terrain et voit l'autre dans **Classement**.
25. **Défi** : dans **Matchs**, le joueur 1 clique **Défier** ; le joueur 2 accepte :
    les deux voient le résultat.
25 bis. **Match amical** : dans **Matchs**, le joueur 1 choisit un style (par exemple
    **Offensive**) puis clique **🤝 Match amical** sous le club du joueur 2. Le joueur 2
    voit **« Match amical proposé par … »** avec la ligne **« Ton style pour ce match »**,
    puis clique **Accepter**. Les deux voient le score, **« Ton style : … · Son style : … »**,
    le **Bilan face à …** et un petit bonus (+50, +75 pour le gagnant). Relance tout de
    suite un amical entre les mêmes clubs : un message dit **« Rejouez dans … min »**.
25 ter. **Ligue privée entre amis** : dans **Classement**, le joueur 1 clique
    **Créer une ligue** dans la carte **🏆 Ligue privée entre amis** : un code de
    6 caractères s'affiche (par exemple **K7MPQ2**). Le joueur 2 tape ce code dans la case
    **Code d'une ligue** puis clique **Rejoindre** : les deux voient **Clubs : 2 / 8** et
    leurs deux noms. Le joueur 1 clique **Lancer la saison** : un message dit
    **« 1re journée dans 10 min »**. Attends 10 minutes : la carte montre un classement de
    8 clubs (les 2 vôtres + 6 clubs fictifs), les résultats de la **Journée 1** et un petit
    gain en cas de victoire. Enfin le joueur 2 clique **Quitter la ligue** : la carte
    revient aux boutons **Créer** / **Rejoindre**.
26. **Visiteur et tournoi** : le joueur 2 va sur le terrain du joueur 1, qui lance un
    match : le joueur 2 voit le match se jouer, sans que sa caméra bouge. Environ
    **3 minutes** après le Start, inscris les deux joueurs au **tournoi** dans
    **Matchs** ; un vainqueur est annoncé.
26 bis. **Match en direct au stade** : le joueur 2 reste **loin** du terrain du joueur 1
    (par exemple sur son propre terrain). Le joueur 1 lance un match. Chez le joueur 2,
    un bandeau **« 🔴 En direct : … »** apparaît en haut avec **📺 Regarder** (il
    disparaît seul après quelques secondes). Dans **Matchs**, la carte **Matchs en
    direct au stade** montre le score et la minute. Le joueur 2 clique **📺 Regarder** :
    il est placé au bord du terrain du joueur 1, le match continue **au même moment**
    que chez le joueur 1 (même score), avec en haut **« 🔴 EN DIRECT »**, un bouton
    **🧍 Vue libre / 📺 Vue TV** et **Quitter**. Le joueur 1 reçoit **« 👀 … regarde ton
    match en direct ! »**. À chaque but, les supporters de l'équipe qui marque sautent
    (les autres restent assis) ; sur un arrêt, tout le stade se lève. **Quitter** rend la
    caméra ; le match ne revient pas tout seul. Bonus : relance un match et fais marcher
    le joueur 2 jusqu'au stade pendant le match : il le voit dès qu'il arrive.
    Caméra : avec le stade au **niveau 3, 4 ou 5** (tribunes avec toit), la caméra du
    match (et la **📺 Vue TV**) montre **tout le terrain vu d'en haut**, les joueurs et
    le ballon bien visibles ; le toit de la tribune ne cache plus rien.

27. **Couleurs vues par l'autre** : le joueur 1 change ses couleurs dans **Prestige** ;
    le joueur 2 voit le terrain du joueur 1 se repeindre.
28. **Marché des transferts entre joueurs** (dans Studio il est ouvert tout de suite ;
    dans le vrai jeu, à partir de la Division 5). Si le code admin est actif, retape-le
    pour revenir à ton vrai solde : le marché est fermé pendant l'argent illimité.
    Il faut au moins 4 joueurs dans l'effectif pour vendre. Dans **Effectif**, la carte
    **🔁 Marché des transferts entre joueurs** : le joueur 1 clique **Vendre**, puis un
    des 3 prix sous un de ses joueurs : le joueur quitte son équipe et apparaît dans
    **Tes joueurs en vente**. Le joueur 2 clique **Acheter** : il voit l'offre, clique
    **Acheter · … FC** : le joueur arrive dans son effectif, son solde baisse du prix,
    et le joueur 1 reçoit **« Vendu ! … »** avec 90 % du prix. Revends un autre joueur
    puis clique **Retirer de la vente** : il revient dans l'équipe.

28 ter. **Courses de voitures en ville** : les deux joueurs vont en ville (bouton **Ville**),
    sortent leur voiture (**Ma voiture**) et montent dedans. Pendant la conduite, un bouton
    **Courses** apparaît à côté du compteur (ou va au portique **« Départ des courses »** à
    l'entrée du boulevard). Le joueur 1 clique **Organiser la course** sous **Grand
    Boulevard** : le joueur 2 voit en haut **« … organise une course »** et clique
    **Rejoindre**. Le joueur 1 clique **Départ !** : les deux voitures sont posées sur la
    ligne à damier, bloquées pendant **3, 2, 1, Partez !**. Suivez la colonne dorée (le
    prochain point de passage) ; en haut s'affichent le point, la place et le chrono. À
    l'arrivée, le tableau **Résultats de la course** montre le classement et les FC Coins
    gagnés (+500 pour le premier en Division 7). Seul, la course est un entraînement :
    chrono et record, mais pas de FC Coins. Descendre de la voiture pendant la course =
    abandon au bout de 3 secondes. Pendant la course, ta voiture **passe à travers** les
    voitures des joueurs qui ne courent pas (une voiture garée sur la ligne ne bloque
    personne), puis redevient normale à l'arrivée. Sur téléphone, la bannière de la
    course est en haut à droite du cadre du club, sans le cacher.

**Dans le jeu publié (sauvegarde active)**

29. **Retour au jeu** : joue un peu, quitte, attends **5 minutes** et reviens : ton
    solde, ton staff, tes contrats, tes titulaires, ta coupe et tes couleurs sont toujours là, et une
    fenêtre **« Pendant ton absence… »** indique ce que ton club a rapporté.

30. **Modèles 3D Blender** (seulement si tu m'as déjà donné leurs numéros, sinon passe) :
    avec le code admin, monte la **Boutique** au niveau 5 et construis un bâtiment dans
    **Création** au niveau 3. Quelques secondes après le lancement, ils prennent leur
    version détaillée : **porte et vitrine face à l'allée** (pas tournées vers l'arrière),
    posés au sol (ni enfoncés, ni en l'air), à la bonne taille, avec les couleurs de ton
    club. Tu entres par la porte, tu ne traverses pas les murs. Le **bus** du dépôt est
    dans le sens de sa place. Si un modèle reste en blocs, la fenêtre **Sortie** affiche
    une ligne jaune « [ModelLoader] … » : envoie-la moi.

Envoie ensuite ta liste (numéro + ✅ / ❌ + captures + lignes rouges) dans le projet :
on corrige.
