# Cahier des charges - Trip Planner

| | |
|---|---|
| **Projet** | Trip Planner : planification collaborative de voyages, utilisable hors ligne |
| **Type** | Projet académique (ESPRIT) |
| **Réalisation** | PWA (Next.js) puis application multiplateforme Flutter, sur une API Express commune |
| **Version du document** | 1.0 - décembre 2026 |
| **Auteur** | _à compléter (nom, classe)_ |
| **Module détaillé** | Module 2 : Voyages |

---

## 1. Contexte et objectifs

### 1.1 Contexte
Organiser un voyage à plusieurs oblige à jongler entre plusieurs outils : messages pour se coordonner, tableur pour le budget, notes pour la valise, cartes pour l'itinéraire. L'information est dispersée, et elle devient inaccessible à l'étranger quand la connexion manque ou coûte cher (roaming).

### 1.2 Objectif général
Fournir **une seule application** où un groupe prépare, vit et raconte son voyage, et qui **continue de fonctionner sans connexion**.

### 1.3 Objectifs spécifiques
1. Centraliser un voyage : itinéraire sur carte, budget partagé, checklist, journal.
2. Permettre la collaboration : invitations par email, participants, lien de partage public.
3. Garantir l'usage **hors ligne** : lecture et écriture locales, synchronisation automatique au retour du réseau.
4. Faciliter la création d'un voyage grâce à un **assistant IA** conversationnel.
5. Offrir une communauté de voyageurs (forum) et une administration (modération).
6. Proposer deux expériences adaptées : **site web** (design bureau) et **application mobile** (Android / iOS).

### 1.4 Hors périmètre
Réservation de transport ou d'hébergement, paiement en ligne, messagerie instantanée, application de bureau native.

---

## 2. Acteurs et rôles

| Acteur | Description | Droits principaux |
|---|---|---|
| **Visiteur** | Non connecté | Voir la page d'accueil, s'inscrire, se connecter, ouvrir un lien de partage public ou un lien d'invitation, lire le forum |
| **Membre** | Utilisateur connecté (`member`) | Gérer son profil, créer des voyages, utiliser tous les modules, participer au forum |
| **Propriétaire d'un voyage** (`owner`) | Créateur du voyage | Tout ce que fait un participant, plus : inviter ou retirer des participants, gérer le lien public, annuler des invitations, supprimer le voyage |
| **Participant** (`editor`) | Invité ayant accepté | Voir et modifier le voyage et ses contenus, exporter le PDF, quitter le voyage |
| **Administrateur** (`admin`) | Compte de gestion | Statistiques, modération du forum, gestion des utilisateurs |

L'invité devient toujours `editor`. Le propriétaire ne peut pas quitter son propre voyage : il doit le supprimer.

---

## 3. Besoins fonctionnels

Priorité : **M** = indispensable, **S** = souhaitable.

### 3.1 Utilisateurs et authentification
| Réf. | Exigence | Prio. |
|---|---|:-:|
| U1 | Inscription par nom, email et mot de passe | M |
| U2 | Connexion, déconnexion, session renouvelée automatiquement | M |
| U3 | Mot de passe oublié et réinitialisation par email (lien valable 1 h) | M |
| U4 | Profil : photo, devise de base, pays d'origine, notifications | M |
| U5 | Changement de mot de passe | M |
| U6 | Suppression du compte (supprime ses voyages et le retire des autres) | M |

### 3.2 Voyages (module détaillé)
| Réf. | Exigence | Prio. |
|---|---|:-:|
| V1 | Lister mes voyages (cartes avec phase : à venir, en cours, passé ; indicateur « non synchronisé ») | M |
| V2 | Créer un voyage **manuellement** : titre, destination, pays, dates, budget, devise, préférences (type, activités, hébergement, transport, voyageurs, besoins particuliers) | M |
| V3 | Créer un voyage **avec l'assistant IA** : l'utilisateur décrit son voyage, l'assistant demande ce qui manque, puis l'utilisateur confirme ou ouvre le formulaire pré-rempli | S |
| V4 | Vue d'ensemble : chiffres clés (lieux, dépensé, valise, journal), programme jour par jour, participants, préférences | M |
| V5 | Modifier les détails, importer une image de couverture | M |
| V6 | Inviter des personnes **par email** : si la personne n'a pas de compte, elle reçoit un email avec un lien pour s'inscrire et rejoindre | M |
| V7 | Gérer les invitations en attente (liste, renvoi, annulation) et les participants (retrait, départ volontaire) | M |
| V8 | Créer et révoquer un **lien de partage public** en lecture seule (itinéraire uniquement, sans budget ni journal) | S |
| V9 | **Exporter l'itinéraire en PDF** et en envoyer une copie par email à l'utilisateur connecté | S |
| V10 | Supprimer un voyage (suppression en cascade pour tous les participants) | M |
| V11 | **Plan IA après création** : un popup propose à l'utilisateur de laisser l'IA ajouter des lieux pour chaque jour, un budget prévu par catégorie (comparé aux dépenses réelles dans l'onglet Budget) et des éléments de valise propres à la destination ; tout est créé directement et reste modifiable ou supprimable. Disponible aussi depuis la vue d'ensemble | S |
| V12 | Règles : date de fin non antérieure au début ; création transactionnelle (voyage + checklist) ; checklist resynchronisée quand préférences, dates ou pays changent sans effacer les éléments édités ou cochés | M |

### 3.3 Lieux et itinéraire
| Réf. | Exigence | Prio. |
|---|---|:-:|
| L1 | Carte OpenStreetMap avec marqueurs colorés par jour | M |
| L2 | Ajouter, modifier, supprimer un lieu ; recherche d'adresse | M |
| L3 | Affecter un lieu à un jour, réordonner (glisser-déposer) | M |
| L4 | Trajets entre lieux avec durées (estimation hors ligne) | S |

### 3.4 Budget et dépenses
| Réf. | Exigence | Prio. |
|---|---|:-:|
| B1 | Saisir des dépenses dans n'importe quelle devise, converties dans la devise du voyage (taux en cache hors ligne) | M |
| B2 | Répartition entre participants et « qui doit combien à qui » | M |
| B3 | Alerte à 80 % du budget | M |
| B4 | Graphiques par catégorie et par jour ; justificatif photo | S |

### 3.5 Checklist
| Réf. | Exigence | Prio. |
|---|---|:-:|
| C1 | Liste de valise générée selon type de voyage, activités, saison, voyageurs et besoins | M |
| C2 | Cocher, ajouter, modifier, supprimer ; filtres par catégorie | M |
| C3 | Régénération qui ne supprime jamais les éléments modifiés par l'utilisateur | M |

### 3.6 Journal
| Réf. | Exigence | Prio. |
|---|---|:-:|
| J1 | Entrées datées avec titre, texte, humeur, lieu | M |
| J2 | Photos et position GPS | S |

### 3.7 Forum
| Réf. | Exigence | Prio. |
|---|---|:-:|
| F1 | Publier, modifier, supprimer un message ; catégories, tags, destinations | M |
| F2 | Recherche, tri, filtres, pagination | M |
| F3 | Votes, réponses, commentaires | M |
| F4 | Signalement ; suivi d'un message avec notification des réponses | S |
| F5 | Lecture hors ligne des derniers messages consultés | S |

### 3.8 Administration
| Réf. | Exigence | Prio. |
|---|---|:-:|
| A1 | Statistiques (utilisateurs, voyages, forum, top destinations) | M |
| A2 | File de modération des signalements | M |
| A3 | Gestion des utilisateurs : recherche, rôle, activation / désactivation | M |

### 3.9 Hors ligne et synchronisation (transversal)
| Réf. | Exigence | Prio. |
|---|---|:-:|
| O1 | Chaque voyage ouvert est copié sur l'appareil ; l'interface lit toujours cette copie | M |
| O2 | Toute écriture est appliquée localement d'abord, puis mise en file d'attente et rejouée dans l'ordre au retour du réseau | M |
| O3 | Rejeu sans doublon : identifiants générés côté client, opérations idempotentes | M |
| O4 | Conflit : dernière écriture gagnante ; l'API répond `409` avec sa version, conservée, et l'utilisateur est prévenu | M |
| O5 | Indicateur d'état (synchronisé, en attente, hors ligne) | M |
| O6 | Fonctions qui exigent une connexion, signalées clairement : invitations, lien public, couverture, assistant IA, forum en écriture | M |

---

## 4. Besoins non fonctionnels

| Domaine | Exigence |
|---|---|
| **Disponibilité hors ligne** | Un voyage déjà ouvert reste consultable et modifiable sans réseau |
| **Performance** | Listes paginées (20 par défaut, 100 maximum) ; chargement d'un voyage complet en un seul appel |
| **Sécurité** | Voir section 7 |
| **Ergonomie** | Interface en anglais, responsive, deux designs (section 6), états de chargement, d'erreur et vides explicites |
| **Portabilité** | Navigateur moderne (Edge, Chrome), Android, iOS |
| **Maintenabilité** | Code TypeScript / Dart typé, validation des entrées, architecture en modules, documentation (`README.md`, `ARCHITECTURE.md`) |
| **Fiabilité des données** | Transactions MongoDB pour la création et la suppression en cascade |
| **Coût** | Solutions gratuites : assistant IA sur le niveau gratuit de Gemini, cartes OpenStreetMap |

---

## 5. Architecture et technologies

### 5.1 Vue d'ensemble
```
Client web (Next.js PWA)  ─┐
                           ├─►  API REST Express  ─►  MongoDB 7 (replica set)
Client Flutter (web+mobile)─┘          │
                                       ├─► SMTP (Gmail) : invitations, réinitialisation, export PDF
                                       ├─► LLM (Gemini par défaut) : assistant IA
                                       └─► Services externes : taux de change, OSRM (itinéraires)
```
Les deux clients utilisent **la même API** ; seule l'interface change.

### 5.2 Technologies
| Couche | Technologies |
|---|---|
| **API** | Node.js 22, Express 5, TypeScript, Mongoose, zod, JWT, bcrypt, helmet, nodemailer, pdfkit |
| **Base de données** | MongoDB 7 en replica set (Docker Compose) |
| **PWA** | Next.js, React, Tailwind CSS, Dexie (IndexedDB), service worker |
| **Flutter** | Flutter 3.50 / Dart 3.14, Riverpod, go_router, dio, Hive (base locale), flutter_map, fl_chart |
| **IA** | Couche LLM interchangeable : Gemini, Groq, OpenRouter, Ollama, compatible OpenAI |
| **Outils** | Docker Desktop, Git, flutter analyze / flutter test |

### 5.3 Principes
- **Offline-first** : base locale → moteur de synchronisation (outbox) → API.
- **API unique** : enveloppe de réponse `{ data, message, errors }`.
- **Mode natif** : en-tête `X-Client-Type: native` pour que le client mobile reçoive le jeton de rafraîchissement dans le corps de la réponse plutôt que dans un cookie.

---

## 6. Interfaces

### 6.1 Deux designs, une seule application
| | **Navigateur (largeur ≥ 640 px)** | **Mobile (Android / iOS)** |
|---|---|---|
| Accueil | Page d'accueil publique (héros, fonctionnalités) | Écran de connexion direct |
| Navigation | Barre en haut : Trips, Forum, Admin, état de synchro, menu du compte | Barre en bas : Trips, Forum, Profil |
| Contenu | Colonne centrée (1152 px max), grilles à 2 ou 3 colonnes | Écrans plein format |
| Voyage | En-tête dégradé avec onglets, pages en colonnes | Onglets défilants |
| Formulaires | Fenêtres centrées | Feuilles du bas |
| Actions | Boutons dans l'en-tête de page | Boutons flottants |

Données, synchronisation et règles métier sont **identiques** ; seule la mise en page change.

### 6.2 Écrans principaux
Accueil, connexion, inscription, mot de passe oublié / réinitialisation, mes voyages, nouveau voyage (IA ou manuel), voyage (Overview, Itinerary, Budget, Checklist, Journal, Settings), invitation, voyage partagé, forum (liste, message, nouveau message), profil, administration.

---

## 7. Sécurité

- JWT d'accès de 15 min gardé en mémoire ; jeton de rafraîchissement de 7 jours **tourné à chaque usage**, avec détection de réutilisation (toutes les sessions sont alors révoquées).
- Mots de passe hachés avec bcrypt (coût 12) ; jeton de réinitialisation stocké haché (SHA-256), valable 1 h.
- Validation de toutes les entrées (zod) ; recherches échappées ; champs de tri en liste blanche.
- Contrôle d'accès par appartenance au voyage et par rôle.
- helmet, CORS restreint aux origines autorisées, limitation de débit (300 requêtes/min en général, 20 tentatives/15 min pour l'authentification, 20 invitations/heure, 40 échanges d'assistant IA/15 min).
- Secrets (JWT, SMTP, clé d'IA) uniquement côté serveur, dans un fichier `.env` non versionné. Côté mobile, jetons dans le stockage sécurisé de l'appareil.

---

## 8. Données principales

| Collection | Contenu |
|---|---|
| `users` | nom, email, mot de passe haché, rôle, devise, pays, préférences de notification |
| `trips` | titre, destination, pays, dates, budget, devise, couverture, propriétaire, participants, préférences, jeton de partage |
| `trip_invitations` | voyage, email, invitant, jeton haché, statut, expiration (index TTL) |
| `places` | nom, coordonnées, adresse, catégorie, jour, ordre, durée, coût estimé |
| `expenses` | libellé, montant, devise, montant converti, catégorie, date, répartition |
| `checklist_items` | libellé, catégorie, quantité, coché, source |
| `journal_entries` | titre, texte, humeur, date, photos |
| `forum_*` | messages, réponses, commentaires, votes, signalements, suivis |

---

## 9. Contraintes

- Environnement local : Docker Desktop (MongoDB), Node 22+, Flutter.
- La compilation Android doit se faire hors du dossier OneDrive (verrouillage du dossier `build/`).
- Le téléphone atteint l'API par l'adresse IP du PC sur le Wi-Fi ; l'adresse peut changer.
- Projet académique : solutions gratuites uniquement, pas d'hébergement de production.
- Les clés (SMTP, IA) utilisées pendant le développement doivent être **révoquées** après la démonstration.

---

## 10. Livrables

| Livrable | Emplacement |
|---|---|
| API Express (code source) | `trip-planner-api/` |
| Client web PWA | `trip-planner-web/` |
| Client Flutter (web, Android, iOS) | `trip-planner-flutter/` |
| Application Android installable | `trip-planner-flutter/dist/trip-planner.apk` |
| README global et détail du module Voyages | `README.md` |
| Documentation Flutter | `trip-planner-flutter/README.md`, `ARCHITECTURE.md` |
| Ce cahier des charges | `CAHIER_DES_CHARGES.md` |

---

## 11. Recette et critères d'acceptation

| Scénario | Résultat attendu |
|---|---|
| Inscription puis connexion | Accès à « My trips » |
| Création d'un voyage manuel | Voyage visible dans la liste, checklist générée |
| Création avec l'assistant IA | Voyage créé après confirmation, ou formulaire pré-rempli |
| Invitation d'une personne sans compte | Email reçu, inscription via le lien, la personne rejoint le voyage |
| Ajout de lieux, dépenses, éléments de valise | Visibles dans la vue d'ensemble, alerte à 80 % du budget |
| Coupure du réseau puis modifications | Écritures acceptées localement, marquées « non synchronisé » |
| Retour du réseau | Synchronisation automatique, sans doublon |
| Modification concurrente | Réponse `409`, version serveur conservée, utilisateur prévenu |
| Export PDF | Fichier téléchargé et copie reçue par email |
| Lien de partage public | Itinéraire lisible sans compte, budget et journal invisibles ; lien révocable |
| Accès à un voyage d'un autre utilisateur | Refusé |
| Navigateur et mobile | Design web et design mobile conformes à la section 6 |

**Vérifications automatiques** : `flutter analyze` sans erreur ; 83 tests passent (dont 11 d'intégration contre l'API réelle).

---

## 12. Planification (phases)

| Phase | Contenu |
|---|---|
| 1. Analyse | Étude du PWA existant, rôles, cas d'usage, cahier des charges |
| 2. Module Voyages (PWA) | Invitations par email, assistant IA, export PDF avec copie par email, interface Settings compacte |
| 3. Portage Flutter | Client Flutter sur la même API, mode d'authentification natif, base locale et synchronisation |
| 4. Mobile | APK Android, installation sur téléphone, écran de connexion |
| 5. Design web | Page d'accueil, barre de navigation, grilles et pages en colonnes dans le navigateur |
| 6. Recette et documentation | Tests, README, architecture, cahier des charges, démonstration |

---

## 13. Risques

| Risque | Impact | Réponse |
|---|---|---|
| Réseau instable pendant la démonstration | Synchronisation retardée | Mode hors ligne, indicateur d'état |
| Quota gratuit de l'IA dépassé | Assistant indisponible | Création manuelle toujours possible ; fournisseur interchangeable |
| Envoi d'emails bloqué (SMTP) | Invitations non reçues | Le lien d'invitation reste copiable ; configuration documentée |
| Changement d'adresse IP du PC | Mobile « hors ligne » | Réglage de l'adresse du serveur dans l'application |
| Conflits d'édition | Perte d'une modification | Dernière écriture gagnante, avertissement à l'utilisateur |

## 14. Limites connues et évolutions possibles

- Le forum est en lecture seule hors ligne ; invitations, lien public, couverture et assistant IA exigent une connexion.
- Pas de résolution de conflit champ par champ (dernière écriture gagnante).
- Pistes : notifications push sur mobile, rôles plus fins (lecteur / éditeur), duplication de voyage, partage de dépenses avec remboursement, publication sur les stores.
