# Publier le jeu sur Roblox et y jouer sur ton téléphone (environ 20 minutes)

À faire **sur ton ordinateur** (PC ou Mac), dans **Roblox Studio**.
Ce n'est pas Android Studio : Android Studio ne sert pas pour Roblox.
Le téléphone ne sert qu'à la toute fin, pour jouer.

Avant de commencer : fais d'abord le test du [GUIDE_TEST.md](GUIDE_TEST.md), puis ouvre
le fichier `FootballClubTycoon.rbxlx` dans Roblox Studio (même méthode).

---

## Étape 1. Publier le jeu

1. Dans Roblox Studio, clique sur **File** (Fichier) en haut à gauche, puis
   **Publish to Roblox** (Publier sur Roblox).
2. Une fenêtre s'ouvre. Choisis **Create new experience** (Créer une nouvelle expérience).
3. Remplis :
   - **Name** (Nom) : `Football Club Tycoon`
   - **Description** : copie le texte français de la partie « Textes de la page du jeu »
     plus bas.
   - **Genre** : `Simulation` (ou `Tycoon` si le choix existe).
   - **Devices** (Appareils) : coche **Computer**, **Phone** et **Tablet**.
4. Clique sur **Create** (Créer). Attends le message « Published » / « Publié ».

Le jeu est maintenant sur Roblox, mais **personne d'autre que toi ne peut y jouer** :
il est privé par défaut. C'est ce qu'on veut pour tester.

> Plus tard, après chaque nouvelle version : ouvre le nouveau fichier, puis
> **File > Publish to Roblox** et choisis le jeu existant `Football Club Tycoon`
> (il ne faut pas en créer un nouveau, sinon les sauvegardes repartent de zéro).

## Étape 2. Activer la sauvegarde (accès aux API)

1. Onglet **Home** (Accueil) > bouton **Game Settings** (Paramètres du jeu).
2. À gauche, clique sur **Security** (Sécurité).
3. Active **Enable Studio Access to API Services** (le bouton devient bleu/vert).
4. Clique sur **Save** (Enregistrer) en bas.

Sans ça, dans Studio tu vois « Mode test : la progression n'est pas sauvegardée ».
**Dans le vrai jeu (sur ton téléphone), la sauvegarde marche toujours**, même sans ce réglage.

## Étape 3. Régler le nombre de joueurs et les appareils

Toujours dans **Game Settings** :

1. **Places** (ou **Places** > les trois petits points > **Edit**) : mets
   **Max Players** (nombre de joueurs maximum) à **6**. Le jeu a 6 terrains par serveur.
2. **Basic Info** (Infos de base) : vérifie que **Computer**, **Phone** et **Tablet**
   sont cochés dans **Playable Devices** (Appareils).
3. Clique sur **Save**.

## Étape 4. Ajouter l'icône et l'image du jeu

Les images sont dans le dépôt GitHub, dossier `assets/brand`, et dans les fichiers du
projet Claude (dossier `identite-visuelle`) :
- `icon-512.png` : l'icône (le petit carré)
- `thumbnail-1920x1080.png` : la grande image de présentation

1. **Game Settings** > **Basic Info**.
2. **Game Icon** (Icône) : clique sur le cadre, choisis `icon-512.png`.
3. **Thumbnails** (Miniatures) : clique sur **+**, choisis `thumbnail-1920x1080.png`.
4. **Save**.

Si ce n'est pas proposé dans Studio : va sur **https://create.roblox.com** >
**Creations** (Créations) > clique sur ton jeu > menu de gauche **Places** /
**Configure** > **Icon** et **Thumbnails**.
Roblox vérifie les images : elles peuvent mettre quelques minutes à apparaître.

## Étape 5. Jouer sur ton téléphone Android

1. Le lien de ton jeu est : **https://www.roblox.com/games/75942746782438**
   (numéro du jeu : `75942746782438`).
2. Envoie-toi ce lien sur ton téléphone (par message ou par e-mail).
3. Sur le téléphone, installe l'appli **Roblox** depuis le **Play Store** et connecte-toi
   **avec le même compte** que dans Studio.
4. Ouvre le lien reçu sur le téléphone : la page du jeu s'ouvre dans l'appli Roblox.
   Appuie sur le gros bouton **▶ Jouer**.

Comme le jeu est privé, seul ton compte peut le lancer. C'est normal.

## Étape 6 (plus tard). Ouvrir le jeu à tout le monde

Ne le fais qu'une fois le test sur téléphone réussi.

1. **https://create.roblox.com** > **Creations** > ton jeu > **Questionnaire**
   (questionnaire de maturité) : réponds aux questions (le jeu n'a ni violence, ni
   achats d'argent réel, ni chat spécial). Roblox l'exige avant d'ouvrir le jeu.
2. Puis **Privacy** (Confidentialité) ou le bouton **Public** : choisis **Public**.

Pour faire tester à quelques amis seulement : laisse le jeu privé et, dans
**Game Settings** > **Permissions**, ajoute leurs comptes Roblox.

---

## Étape 7 (facultatif). Ouvrir la boutique Robux

Le jeu reste gratuit. La boutique ne vend que de l'apparence (4 objets exclusifs
du Prestige : couleurs néon, projecteurs rubis, statue de cristal, maillot
carbone, et la peinture de voiture « Aurore » au garage tuning), jamais
d'avantage dans les matchs ni dans les courses. Tant que tu ne fais rien, elle
reste **cachée** dans le jeu.

1. Va sur [create.roblox.com](https://create.roblox.com), ouvre **Football Club Tycoon**.
2. Dans le menu de gauche : **Monetization** puis **Developer Products**.
3. Clique **Create a Developer Product** et crée ces 5 produits (nom au choix, prix conseillé) :
   - « Couleurs néon » : 99 Robux
   - « Projecteurs rubis » : 79 Robux
   - « Statue de cristal » : 149 Robux
   - « Maillot carbone » : 99 Robux
   - « Peinture Aurore » (voiture) : 49 Robux
4. Pour chaque produit, copie son **ID** (un grand nombre, bouton « Copy Product ID »).
5. Envoie-moi les 5 IDs dans le chat en disant lequel est lequel : je les colle
   dans le jeu (fichier `src/shared/Monetization.lua`) et la boutique apparaît
   dans l'onglet **Prestige** (la peinture Aurore apparaît au **Garage tuning**).

À savoir :
- Le paiement est vérifié par le serveur du jeu : un achat n'est donné qu'une
  fois, même si le joueur se déconnecte ou si la sauvegarde a un raté.
- Dans Studio, les achats sont des tests gratuits : rien n'est débité.
- Il existe aussi un « boost de revenus » (+50 % pendant 30 min). Il est
  **coupé** et le restera tant qu'on ne décide pas ensemble de l'ouvrir.
  Ne crée pas de produit pour lui pour l'instant.

## Étape 8 (facultatif, 5 minutes). Choisir la musique et le bruit du public

Le jeu a déjà ses clics, son de but et confettis (sons livrés avec Roblox). La musique de
fond et le public du stade attendent que tu choisisses des sons dans la bibliothèque
gratuite de Roblox, car on ne peut pas vérifier depuis GitHub quels sons sont publics.

1. Dans Studio, ouvre la **Boîte à outils** (onglet Accueil > Boîte à outils), catégorie
   **Audio**. Garde de préférence les sons publiés par **Roblox** (gratuits pour tous les jeux).
2. Cherche par exemple « stadium crowd », écoute avec ▶, puis **glisse** le son choisi
   sur le dossier **ReplicatedStorage > Sons** (dans l'Explorateur).
3. **Renomme-le** exactement avec un de ces noms :
   - **Musique** : musique de fond (en boucle, baisse pendant les matchs) ;
   - **Foule** : brouhaha du public pendant les matchs (plus fort avec de grandes tribunes) ;
   - **Chants** : chants de supporters (à partir des tribunes niveau 3) ;
   - **Clameur** : cri du public au moment d'un but ;
   - **Sifflet** : coup de sifflet au début et à la fin du match ;
   - (facultatif) **But**, **Clic**, **Piece** pour remplacer les sons fournis.
4. Republie le jeu (Fichier > Publier sur Roblox). Un nom absent ou un son qui ne charge
   pas reste simplement muet : rien ne casse.

## Textes de la page du jeu

### Français

- **Titre** : Football Club Tycoon
- **Description** :
  ⚽ Construis le club de football de tes rêves ! Améliore ton stade, tes tribunes et ton
  centre d'entraînement, recrute des joueurs et gagne des FC Coins. Joue des matchs
  simulés, monte de la division 7 jusqu'à la division 1, défie les autres clubs du serveur
  et remporte le tournoi. Jusqu'à 6 clubs par serveur. Ta progression est sauvegardée
  automatiquement. Jouable sur ordinateur, téléphone et tablette, en français, anglais,
  espagnol et portugais.
- **Mots-clés / tags** : Gestion, Simulation, Football, Tycoon, Multijoueur

### English (traduit avec DeepL)

- **Title**: Football Club Tycoon (le nom du jeu ne se traduit pas)
- **Description**:
  ⚽ Build the soccer club of your dreams! Upgrade your stadium, stands, and training
  center; recruit players; and earn FC Coins. Play simulated matches, climb from
  Division 7 to Division 1, challenge other clubs on the server, and win the tournament.
  Up to 6 clubs per server. Your progress is saved automatically. Playable on computers,
  phones, and tablets in French, English, Spanish, and Portuguese.
- **Tags**: Management, Simulation, Soccer, Tycoon, Multiplayer

### Español (traduit avec DeepL)

- **Título**: Football Club Tycoon
- **Descripción**:
  ⚽ ¡Crea el club de fútbol de tus sueños! Mejora tu estadio, tus gradas y tu centro de
  entrenamiento, ficha jugadores y gana FC Coins. Juega partidos simulados, asciende desde
  la 7.ª división hasta la 1.ª, desafía a los demás clubes del servidor y gana el torneo.
  Hasta 6 clubes por servidor. Tu progreso se guarda automáticamente. Se puede jugar en
  ordenador, móvil y tableta, en francés, inglés, español y portugués.
- **Etiquetas**: Gestión, Simulación, Fútbol, Tycoon, Multijugador

### Português do Brasil (traduit avec DeepL)

- **Título**: Football Club Tycoon
- **Descrição**:
  ⚽ Construa o clube de futebol dos seus sonhos! Melhore seu estádio, suas arquibancadas e
  seu centro de treinamento, contrate jogadores e ganhe FC Coins. Jogue partidas simuladas,
  suba da 7ª divisão até a 1ª divisão, desafie os outros clubes do servidor e conquiste o
  torneio. Até 6 clubes por servidor. Seu progresso é salvo automaticamente. Jogável no
  computador, celular e tablet, em francês, inglês, espanhol e português.
- **Tags**: Gestão, Simulação, Futebol, Tycoon, Multijogador

Pour ajouter les autres langues : **create.roblox.com** > ton jeu > **Localization**
(Traduction) > **Add language**, puis, pour chaque langue, colle le titre et la
description de la partie qui correspond :

1. **English** : partie « English ».
2. **Spanish (Español)** : partie « Español ».
3. **Portuguese (Português)** : partie « Português do Brasil ».

Dans le jeu, rien à faire : les menus s'affichent tout seuls dans la langue du compte
Roblox du joueur (français, anglais, espagnol ou portugais, sinon anglais), et chacun
peut changer de langue dans **Paramètres**.

---

## Ce qui change une fois publié (déjà réglé dans le code)

- **Sauvegarde** : dans le jeu publié, la progression est toujours enregistrée
  (toutes les quelques minutes et quand tu quittes). Le message « Mode test » n'apparaît
  que dans Studio quand l'accès aux API est désactivé.
- **Panne de Roblox au démarrage** : le jeu publié ne passe jamais en « mode test ».
  Si la sauvegarde ne répond pas, il réessaie, et au pire il te demande de revenir
  plus tard, sans rien effacer.
- **Un seul serveur à la fois par joueur** : si tu lances le jeu sur l'ordinateur et le
  téléphone en même temps, le second attend que l'autre libère ta
  sauvegarde, ou te demande de réessayer (protection contre les pertes de progression).
- **Logo et écussons en image** (facultatif) : le jeu les dessine déjà tout seul. Pour
  afficher les vraies images, suis [GUIDE_IMAGES.md](GUIDE_IMAGES.md) (10 minutes :
  importer 7 images dans Studio et envoyer leurs numéros à Claude).
- **Lien du jeu à partager** : affiché dans l'onglet Classement (carte Amis), les joueurs
  peuvent le copier : https://www.roblox.com/games/75942746782438

- **Inviter des amis** (onglet Classement, bouton « Inviter des amis ») : marche dès que
  le jeu est publié. Quand un ami arrive grâce à l'invitation, il reçoit 500 FC Coins et
  toi aussi (10 amis maximum). Facultatif, un jour après la publication : sur le
  Creator Hub, **Engagement → Referral Rewards**, tu peux créer la bannière officielle
  « Invite tes amis : 500 FC Coins pour toi et ton ami, 10 fois maximum ».

## En cas de souci

- **« Publish to Roblox » est grisé** : connecte-toi à Roblox dans Studio (en haut à droite).
- **Le lien ne s'ouvre pas dans l'appli** : ouvre l'appli Roblox, puis le lien depuis
  Chrome ; ou vérifie que c'est le même compte que dans Studio.
- **Message rouge ou écran bloqué** : fais une capture d'écran et envoie-la à Claude.
