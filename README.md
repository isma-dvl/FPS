# Low Poly FPS — Godot 4

Prototype jouable de FPS 3D multijoueur (PC) avec :
- serveur/hôte ENet et connexion client par adresse IP ;
- déplacement ZQSD/WASD, sprint, saut et souris ;
- arme low-poly visible, tir hitscan, chargeur et rechargement ;
- dégâts, éliminations et réapparition ;
- arène 3D générée par code.

## Version
Prévu pour Godot 4.3 ou plus récent (GDScript 2).

## Lancer le jeu
1. Décompresse `LowPolyFPS_Godot4.zip`.
2. Ouvre Godot.
3. Clique sur **Importer** et sélectionne le `project.godot`.
4. Lance le projet avec F6/F5.

## Tester le multijoueur sur un seul PC
1. Lance une première instance du jeu et clique **CRÉER UNE PARTIE**.
2. Lance une deuxième instance du jeu (depuis l'éditeur : menu Exécuter > Lancer une deuxième instance, ou lance l'exécutable exporté une deuxième fois).
3. Dans la deuxième instance, laisse `127.0.0.1` et clique **REJOINDRE**.

## Jouer en réseau local
- L'hôte clique sur **CRÉER UNE PARTIE**.
- Les autres joueurs saisissent l'adresse IPv4 locale de l'hôte et cliquent sur **REJOINDRE**.
- Le port UDP `2456` doit être autorisé dans le pare-feu de l'hôte.

## Contrôles
- ZQSD / WASD : déplacement
- Souris : regarder
- Clic gauche : tirer
- R : recharger
- Espace : sauter
- Shift : courir
- Tab (maintenu) : tableau des scores
- Échap : capturer/libérer la souris

## Phase 2 — Graphismes (fait)
- arme low-poly détaillée (chargeur, organes de visée, finitions) avec mains gantées et manches ;
- animations : balancement à la marche, inclinaison au sprint, recul, inertie souris, réaction à l'atterrissage, rechargement (chargeur qui sort/rentre) ;
- effets de tir : flash de bouche avec lumière, traînée de balle, étincelles, impacts de balles sur les murs, éclaboussures sur les joueurs, visibles aussi par les autres joueurs ;
- retours : croix de visée dynamique, marqueur de touche, flash rouge quand on subit des dégâts ;
- textures générées par code (sol, murs, caisses) et ciel procédural, sans fichier externe.

## Phase 3 — Multijoueur (fait)
- **Équipes** BLEU / ORANGE, équilibrées automatiquement ; pseudo saisi dans le menu ; pas de tir ami.
- **Manches** : échauffement (réapparition libre) tant qu'il manque un adversaire, puis départ automatique 5 s après que chaque équipe a un joueur. Chaque manche : 4 s de préparation (joueurs figés), 120 s de combat, élimination définitive jusqu'à la manche suivante. La manche est gagnée quand l'équipe adverse est éliminée (ou au plus de survivants à la fin du temps). Premier à 5 manches gagne ; la partie repart ensuite en échauffement.
- **Tableau des scores** (Tab, ou automatique en fin de partie) : kills, morts, joueurs éliminés en gris. Fil des éliminations en haut à droite, score des équipes et chrono en haut.
- **Synchronisation renforcée** : le serveur décide de tout (vie, éliminations, manches). Chaque tir est validé côté serveur : cadence maximale, équipe, distance du point d'impact à la cible, ligne de vue sans décor. Les déplacements sont vérifiés (vitesse maximale, pas de téléportation) et le serveur replace un client fautif. Positions envoyées à 30 Hz en mode « unreliable ordered », sans envoi vers un client qui n'a pas fini de charger. Un joueur qui arrive reçoit l'état complet (équipes, scores, manche). Un joueur qui part est retiré proprement ; si une équipe se vide, retour à l'échauffement. Un client qui perd le serveur revient au menu.

## Limites de cette première version
C'est une base multijoueur jouable, pas encore un jeu commercial final :
- pas de matchmaking Internet ni d'interface publique pour créer ou choisir des salons ;
- pas encore de sons, animations de bras, modèles d'armes externes ou plusieurs cartes ;
- le système réseau et les dégâts devront être renforcés avant une mise en ligne publique.

## Déployer le serveur sur Render

Ce dépôt peut être lancé comme un serveur WebSocket dédié sur Render.

1. Sur Render, crée un nouveau **Web Service** et connecte ce dépôt.
2. Render détectera automatiquement `render.yaml` ou utilise le `Dockerfile` du dépôt.
3. Déploie le service.
4. Dans le jeu Godot, saisit l'URL publique Render commençant par `wss://`, par exemple :
   `wss://low-poly-fps-server.onrender.com`
5. Clique sur **REJOINDRE**.

Le serveur est lancé avec Render qui fournit automatiquement la variable `PORT`. Nginx expose ce port publiquement, relaie les WebSockets vers Godot sur le port interne `2457` et fournit `/health` pour les vérifications Render. Il reste possible de créer une partie locale en cliquant sur **CRÉER UNE PARTIE**, ou de rejoindre une partie LAN avec une adresse `IP:port`.
