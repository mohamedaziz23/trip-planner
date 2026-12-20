# Trip Planner - application Flutter

Version **Flutter** (Android, iOS, web) de l'application Trip Planner. Elle reprend **les mêmes 7 modules et la même idée** que le PWA (`../trip-planner-web`) et parle à **la même API Express** (`../trip-planner-api`), qui n'a pas été réécrite : seul le client change.

Planification de voyage collaborative qui continue de fonctionner **hors ligne** : itinéraire sur une carte, budget partagé multi-devises, checklist générée, journal, forum, et un assistant IA qui crée un voyage à partir d'une conversation.

## Fonctionnalités par module

| Module | Ce que fait l'application |
|---|---|
| **Utilisateurs** | Inscription, connexion, mot de passe oublié / réinitialisation, profil (photo, devise, pays), changement de mot de passe, suppression de compte, tableau de bord administrateur (statistiques, modération du forum, utilisateurs) |
| **Voyages** | Liste (copie locale), création **manuelle** ou **par l'assistant IA**, vue d'ensemble, modification, couverture, participants, **invitations par email** (liens, en attente, renvoyer / annuler), lien de partage public, **export PDF avec copie par email**, **plan IA** (lieux par jour, budget prévu, éléments de valise ajoutés d'un coup et modifiables ; le dialogue accepte des **mots-clés** — « plages, temples, street food », avec des suggestions en un clic — et propose de **remplacer l'itinéraire** quand il contient déjà des lieux, seul moyen de replanifier un voyage complet), suppression |
| **Explorer la destination** | Onglet **Explore** d'un voyage : **vols** vers la destination (compagnies, escales, durées et fourchette de prix estimées par l'IA, plus des recherches pré-remplies sur Google Flights, Kayak et Skyscanner), **où dormir** — une seule carte avec deux modes : *Autour de la destination* (hôtels, auberges et appartements d'après OpenStreetMap : nom, adresse, étoiles, site, téléphone, distance du centre, filtrés par **niveau de prix** petit budget / intermédiaire / confort avec un **prix estimé par nuit**) et *Nuit par nuit* (un hébergement par jour, proche de ce qui est prévu ce jour-là, dans le niveau de prix choisi, ajouté au jour correspondant) ; et **quoi faire jour par jour** (idées datées, ajoutées une par une à l'itinéraire) |
| **Modifier l'itinéraire en parlant** | Bouton **« Ask to change »** (web) / bouton flottant ✨ (mobile) de l'onglet Itinéraire : on écrit ce qu'on veut (« déplace le château au jour 3 », « ajoute un dîner de poisson pas cher au jour 2 », « qu'est-ce qui est prévu le jour 1 ? »). L'assistant répond et **propose** les modifications (ajout, déplacement, horaire, suppression) : **rien n'est appliqué avant confirmation**, puis tout passe par les écritures hors ligne habituelles |
| **Lieux et itinéraire** | Carte OpenStreetMap, lieux par jour (glisser-déposer), marqueurs colorés, trajets et temps de déplacement (OSRM, estimation hors ligne), recherche d'adresse |
| **Dépenses** | Dépenses multi-devises converties automatiquement (estimation hors ligne), alerte à 80 % du budget, graphiques par catégorie et par jour, « qui doit combien à qui » |
| **Checklist** | Liste de valise générée selon les préférences du voyage, cases à cocher, ajout / modification, régénération sans écraser vos modifications |
| **Journal** | Entrées datées avec humeur, lieu, photos et position GPS |
| **Forum** | Recherche, catégories, tags, votes, réponses et commentaires, signalement, suivi, lecture hors ligne des derniers contenus |

### Deux designs, une seule application
| | **Navigateur (web)** | **Mobile (Android / iOS)** |
|---|---|---|
| Design | Celui de l'ancien PWA : page d'accueil publique, barre de navigation en haut, contenu centré (1152 px max), grilles de voyages, pages en colonnes, formulaires en fenêtres centrées | Design mobile : navigation en bas, écrans plein format, boutons flottants, formulaires en feuilles du bas |
| Choix | automatique : `kIsWeb` et largeur ≥ 640 px (`lib/core/ui/responsive.dart`) | tout le reste |

Les données, la synchronisation et l'API sont **les mêmes** dans les deux cas ; seule la mise en page change.

### Hors ligne (le cœur de l'application)
- Une **base locale** (Hive) garde une copie de chaque voyage ouvert : l'interface lit **toujours** cette copie.
- Toute écriture est appliquée localement **d'abord**, puis placée dans une **file d'attente** (outbox) rejouée dans l'ordre au retour du réseau (changement de connexion, vérification toutes les 15 s, retour au premier plan, bouton de synchronisation).
- Les identifiants sont générés sur l'appareil : un rejeu n'a jamais de doublon.
- Conflit : **dernière écriture gagnante**. L'API répond `409` avec sa version, qui est conservée, et l'utilisateur est prévenu.

## Technologies

| Besoin | Paquet |
|---|---|
| Interface | Flutter 3.50 (`material_ui`) |
| État | `flutter_riverpod` 3 |
| Navigation | `go_router` |
| HTTP | `dio` (token d'accès en mémoire, rafraîchissement automatique) |
| Base locale hors ligne | `hive_ce` |
| Session | `flutter_secure_storage` (refresh token) |
| Connexion réseau | `connectivity_plus` |
| Carte | `flutter_map` + `latlong2` (tuiles OpenStreetMap, sans clé) |
| Graphiques | `fl_chart` |
| Photos, GPS, fichiers | `image_picker`, `geolocator`, `path_provider`, `open_filex`, `share_plus` |

L'architecture détaillée (couches, flux de données hors ligne, conventions) est dans [`ARCHITECTURE.md`](ARCHITECTURE.md).

## Lancer l'application

Prérequis : Flutter (testé avec 3.50.1), l'API qui tourne (`../trip-planner-api`, voir le README racine), MongoDB (Docker).

```bash
flutter pub get

flutter run -d chrome --web-port 5000                       # navigateur
flutter run                                                 # émulateur Android (API vue sur 10.0.2.2:4000)
flutter run --dart-define=API_URL=http://192.168.1.20:4000  # téléphone réel sur le même Wi-Fi
```

L'adresse de l'API peut aussi être changée **dans l'application** (écran de connexion > « Server », ou Profil > Connection). Pour un téléphone réel, utilisez l'adresse IP de l'ordinateur qui fait tourner l'API.

Comptes de démonstration (`npm run seed:demo` dans l'API) : `demo@tripplanner.local` / `Demo12345!` et `admin@tripplanner.local` / `Admin12345!`.

### Construire l'application
```bash
flutter build apk --release      # build/app/outputs/flutter-apk/app-release.apk
flutter build web --release      # build/web
```

Points d'attention pour l'APK (rencontrés pendant le développement) :
- **Java 21** est nécessaire (l'outil lint d'Android plante avec Java 17).
- Si le projet est dans un dossier **OneDrive**, Gradle peut échouer avec « Unable to delete directory ... build » (la synchronisation verrouille des fichiers). Compilez depuis une copie hors d'OneDrive, par exemple `C:dev	rip-planner-flutter`.
- L'APK est signé avec la clé de debug (suffisant pour l'installer directement ; une publication sur le Play Store demande une clé de signature propre).

## Ce qui a été modifié côté API
Des changements **rétro-compatibles** (le PWA fonctionne comme avant) :
1. **Mode natif** : avec l'en-tête `X-Client-Type: native`, `/auth/login`, `/auth/register` et `/auth/refresh` renvoient aussi le `refreshToken` dans le corps, et `/auth/refresh` et `/auth/logout` l'acceptent dans le corps. Une application native ne dispose pas du cookie httpOnly du navigateur.
2. **CORS** : `CLIENT_ORIGIN` accepte plusieurs origines séparées par des virgules (ex. `http://localhost:3000,http://localhost:5000` pour le client Flutter web). La première est utilisée dans les liens des emails.
3. **Exploration de la destination** (nouveaux points d'entrée, utilisés par l'onglet Explore ; ils ne font que *proposer*, rien n'est enregistré) :
   - `POST /trips/:id/discover/flights` (corps : `{ origin }`) : vols estimés par le LLM déjà configuré, plus des liens de réservation pré-remplis. **Aucun prix n'est un vrai tarif** : l'application l'affiche clairement.
   - `GET /trips/:id/discover/hotels?radiusKm=&kind=` : lieux où dormir autour de la destination via **Overpass** (OpenStreetMap, sans clé, `OVERPASS_URL`). OSM n'a ni prix ni disponibilité.
   - `POST /trips/:id/discover/activities` : idées d'activités jour par jour, dont les coordonnées sont vérifiées contre la zone de la destination comme pour le plan IA.
   - `POST /trips/:id/discover/stays-by-day` (corps : `{ band, radiusKm? }`) : un hébergement **par jour**, ancré sur les lieux déjà prévus ce jour-là. Les jours proches partagent une recherche, pour ne pas proposer de changer d'hôtel chaque nuit.
4. **Modifier l'itinéraire en parlant** : `POST /trips/:id/ai/itinerary-chat` (corps : `{ messages }`). Sans état : le serveur relit l'itinéraire réel à chaque tour, les lieux sont désignés par leur numéro dans la liste, et la réponse ne contient que des **propositions** validées (un lieu inexistant ou un jour hors du voyage est écarté). Rien n'est enregistré côté serveur : le client applique après confirmation, via les écritures hors ligne.

## Tests

```bash
flutter analyze
flutter test                                   # 72 tests unitaires + 11 d'intégration
flutter test test/core_integration_test.dart   # nécessite l'API démarrée sur localhost:4000
```

- Tests unitaires : logique pure de chaque module (résumé du budget, trajets estimés, filtres, validations, modèles).
- **Test d'intégration** : le vrai code client (HTTP, authentification, base locale, synchronisation) contre l'API en cours d'exécution : connexion native et rotation du token, copie d'un voyage, écritures hors ligne rejouées, création idempotente, conflit 409, expiration du token, requêtes simultanées, coupure réseau puis reprise, déconnexion.

## Limites connues
- **Pas de notifications push** : le push du PWA repose sur Web Push (VAPID). Sur mobile il faudrait Firebase Cloud Messaging et un projet Firebase, non configuré ici.
- **Pas de liens profonds** vers l'application : les liens des emails d'invitation et de partage ouvrent le PWA. Dans l'application, utilisez « Join with an invitation » (icône enveloppe de la liste des voyages) et collez le lien.
- Les images d'un voyage ne sont pas mises en cache pour une consultation hors ligne (le texte et les données le sont).
- L'assistant IA, les invitations, la couverture, le lien public, l'onglet **Explore** et le forum (écriture) demandent une connexion.
- **Vols** : les compagnies, horaires et prix de l'onglet Explore sont **estimés par l'IA**, pas des tarifs réservables (aucune API de vol gratuite sans clé). Les boutons de réservation ouvrent la vraie recherche sur Google Flights, Kayak ou Skyscanner.
- **Hébergements** : OpenStreetMap donne les lieux et leurs coordonnées, **jamais les prix ni les disponibilités**, et sa couverture dépend des contributeurs.
  Les prix par nuit affichés sont donc des **estimations de l'IA** pour vos dates et votre groupe, pas des tarifs réservables ; quand l'estimation échoue, la liste
  est affichée **sans filtrage par niveau de prix** et le dit clairement.
- **Overpass** : les instances publiques d'Overpass sont souvent saturées ou refusent une adresse IP trop active. L'API abandonne au bout de 8 s et bascule sur
  **Nominatim**, qui contient les mêmes données OpenStreetMap. `OVERPASS_URL` permet de pointer une autre instance.
- iOS : la configuration est prête, mais l'application n'a pas pu être compilée ni testée ici (macOS et Xcode requis).
- Les écrans ont été vérifiés dans un navigateur (Edge) contre la vraie API ; ils n'ont pas été essayés sur un appareil Android réel.
