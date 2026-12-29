# Escale Idle

Jeu mobile Android de gestion d'aéroport en mode « idle ». Les passagers descendent du bus, passent l'enregistrement puis la sûreté, s'arrêtent parfois au café, à la boutique ou au salon VIP, puis attendent en salle d'embarquement avant de monter dans l'avion. Chaque décollage rapporte des pièces, qu'on réinvestit pour accélérer le terminal, agrandir les avions et ouvrir de nouvelles lignes.

Prototype 0.1 réalisé avec **Godot 4.8** (GDScript).

| Marrakech | Séoul (plan libre) | Lignes |
|---|---|---|
| ![Marrakech](docs/home.png) | ![Séoul](docs/plan-libre.png) | ![Lignes](docs/routes.png) |

## Style visuel

Le style s'appelle « Relief doux » : vue de dessus, ombres douces, murs en relief, vrais personnages et icônes. Chaque aéroport a son sol, ses murs, sa moquette et ses arbres (`THEMES` dans `scripts/art.gd`).

Les images (`assets/`) et le fichier `scripts/art_atlas.gd` sont générés à partir de dessins SVG. Pour en modifier une, changer son dessin dans `tools/art/gen_art.js`, puis lancer :

```bash
npm install --no-save playwright && npx playwright install chromium   # la première fois
node tools/art/gen_art.js
```

La police est Nunito (licence libre OFL, voir `assets/fonts/OFL.txt`).

## Ce qui marche déjà

- **Simulation des passagers** : file d'attente, postes d'enregistrement et de sûreté, salle d'embarquement de 24 sièges, embarquement et rotation des avions. Les passagers suivent les allées (entre les guichets, par les portiques, entre les rangées de sièges), avec des virages arrondis et chacun son rythme de marche. Une file pleine fait attendre le passager au guichet précédent, donc le terminal ne déborde pas.
- **Améliorations par aéroport** en 3 onglets :
  - Terminal : vitesse de marche, rapidité des agents, postes supplémentaires.
  - Avion : prix du billet, nombre de sièges, durée de rotation, nouvelles portes.
  - Bus : descente rapide (voyageurs par minute), quais d'arrivée et quais de départ (1 à 4 places chacun).
  - Commerces : chance qu'un passager s'arrête en boutique, montant du panier moyen.
- **Bus et circulation** : devant le terminal, les bus se garent en marche avant, nez vers l'aéroport. Les bus jaunes (« Départs ») amènent 100 voyageurs chacun puis repartent en marche arrière ; un nouveau bus arrive ensuite. Les bus bleus (« Arrivées ») attendent les voyageurs qui descendent des avions et partent quand ils sont pleins (100 places). Tous les bus partagent une seule voie : quand trop de bus arrivent ou repartent en même temps, ça bouchonne, et les bus en attente s'affichent à gauche (« +3 bus »).
- **Voyageurs à l'arrivée** : quand un avion se gare, ses voyageurs descendent d'abord (avec une petite valise), passent parfois par un commerce, puis sortent par la porte « Arrivées » et attendent un bus bleu sur le trottoir. Si le trottoir est bondé (30 personnes), les avions arrêtent de débarquer, donc d'embarquer : il faut assez de quais de départ.
- **Plusieurs portes et plusieurs avions** : l'amélioration « Nouvelle porte » (onglet Avion) ajoute une porte et un avion, jusqu'à 2 portes à Lyon, 3 à Lisbonne et 4 à partir de Marrakech. Les avions des lignes lointaines sont plus grands et ont plus de sièges.
- **Un plan par aéroport** : couleurs propres, plan inversé une fois sur deux, et 3 zones commerciales différentes dans chaque aéroport (Salon de thé et Artisanat à Marrakech, Aire de jeux à Montréal, Duty free et Spa à Séoul…). Les vols internationaux (Marrakech et au-delà) ajoutent un contrôle des passeports après la sûreté.
- **Événements à toucher** : de temps en temps, une bulle apparaît dans le terminal pendant 12 secondes. Passager VIP et Bagage oublié rapportent des pièces (ou parfois 2 gemmes pour le bagage). Un Retard bloque le départ d'un avion jusqu'à ce qu'on le règle.
- **Carte des lignes** : 6 aéroports (Lyon, Lisbonne, Marrakech, Montréal, Séoul, Sydney). Chaque aéroport a son propre multiplicateur de revenus et rapporte des gemmes à l'ouverture. Les aéroports qu'on quitte continuent de produire en arrière-plan.
- **Plan libre** à partir de Montréal (3e ligne ouverte après Lyon) : le terminal devient une grille sur laquelle on place soi-même guichets d'enregistrement, portiques de sûreté, contrôles des passeports, salles d'embarquement, commerces et plantes (onglet **Plan**). On touche un élément pour le déplacer ou le revendre (50 % du prix). Les passagers trouvent leur chemin tout seuls (A* sur la grille), et une pose qui couperait l'accès à l'entrée, à la sortie ou à un élément est refusée.
- **Comptes** à partir de Séoul : le terminal a des dépenses récurrentes (salaires des agents de chaque poste, entretien des salles, commerces et plantes, redevances des portes) prélevées en continu, et chaque achat de mobilier est noté. L'onglet **Comptes** détaille recettes et dépenses de la dernière minute et depuis l'ouverture, et le panneau du haut affiche le bénéfice par minute. Le coût par minute de chaque élément est indiqué dans l'onglet Plan. Réglages : `LEDGER_FROM` et `UPKEEP` dans `scripts/game_data.gd`.
- **Équipage** : bonus globaux achetés avec des gemmes.
- **Revenus/min**, boost ×2 pendant 3 minutes (emplacement prévu pour une pub récompensée), coffre de gemmes toutes les 4 h.
- **Sauvegarde automatique** en JSON, avec des gains hors ligne (50 % des revenus, plafonnés à 3 h).

## Lancer le jeu

1. Installer [Godot 4.8](https://godotengine.org/download) (version standard, pas .NET).
2. Ouvrir `project.godot` dans Godot, puis appuyer sur F5.

## Obtenir l'APK Android

La CI GitHub (`.github/workflows/android.yml`) lance d'abord le test de simulation, puis exporte un APK de debug. Pour le récupérer : onglet **Actions** du dépôt, choisir un run, puis télécharger l'artefact `escale-idle-apk`.

### Mises à jour sans perdre sa partie

Android ne garde la partie que si le nouvel APK est signé avec la même clé que celui déjà installé. La CI lit cette clé dans le secret `ANDROID_SIGNING_KEY` du dépôt (*Settings → Secrets and variables → Actions*), au format `motdepasse:keystore PKCS12 en base64`, alias `escaleidle`. Il ne faut jamais la mettre dans le dépôt, et il faut en garder une copie : si elle est perdue, il faudra désinstaller le jeu pour changer de clé.

Sans ce secret, l'artefact s'appelle `escale-idle-apk-cle-temporaire` : il sert à essayer le jeu, mais ne peut ni mettre à jour une version installée, ni être mis à jour. Le numéro de version suit le numéro du run.

Pour exporter en local : dans Godot, ouvrir *Éditeur → Gérer les modèles d'export* pour les installer, renseigner le SDK Android dans les paramètres de l'éditeur, puis faire *Projet → Exporter → Android*.

## Tests

```bash
godot --headless --editor --quit           # import initial
SIM_MINUTES=30 godot --headless -s tests/sim_test.gd
SIM_START=montreal SIM_MINUTES=10 godot --headless -s tests/sim_test.gd   # partie commencée à Montréal
godot --headless -s tests/save_test.gd      # anciennes parties, sauvegarde coupée ou abîmée
godot --headless -s tests/build_test.gd     # pose, déplacement, vente, sauvegarde du plan libre
```

Ce test simule un joueur qui achète toujours l'amélioration la moins chère. Il affiche la progression minute par minute et échoue si l'économie se bloque.

Pour faire une capture d'écran :

```bash
godot --resolution 720x1280 -- --screenshot=home.png --screen=home --wait=20
# Options : --airport=marrakech --gates=3 --zones (ouvre les zones), --coins=5000
```

Le mode capture ne modifie pas la sauvegarde.

## Organisation du code

| Fichier | Rôle |
|---|---|
| `scripts/game_data.gd` | Toutes les valeurs d'équilibrage : aéroports, améliorations, zones, équipage |
| `scripts/game_state.gd` | Singleton `Game` : monnaies, achats, multiplicateurs, sauvegarde, hors ligne |
| `scripts/airport_view.gd` | Simulation des passagers et des avions, et dessin du terminal |
| `scripts/build_view.gd` | Terminal en plan libre : grille, pose des éléments, chemins des passagers |
| `scripts/art.gd` | Style visuel : images, sols, police, couleurs de chaque aéroport |
| `scripts/map_view.gd` | Carte des lignes |
| `scripts/main.gd` | Interface (barre du haut, panneau d'améliorations, navigation) |

## Pistes pour la suite

- Ajouter sons et musique, et un cycle jour/nuit.
- Brancher les publicités récompensées (boost ×2, gains hors ligne doublés) et les achats intégrés de gemmes.
- Ajouter un tutoriel, des objectifs et des succès.
