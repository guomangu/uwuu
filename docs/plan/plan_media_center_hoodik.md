# Plan d’intégration — Media Center dans Hoodik

**Statut :** développement commencé; incréments Web optionnels implémentés dans `hoodik/web/`. Le catalogue chiffré et l’extraction enrichie à l’ingestion ne sont pas encore connectés. Les inspections MP4 et NFO à la demande sont raccordées aux détails de la Médiathèque.
**Autorité :** ce plan organise l’exécution Media Center. La spécification maître définit le périmètre et les invariants; les décisions d’architecture actives la précisent sans la remplacer. En cas de divergence, le maître prévaut sur toute décision ou tout plan dérivé, y compris celui-ci. Les propositions de ce plan ne sont pas des contrats approuvés.
**But :** faire évoluer le navigateur Hoodik vers une bibliothèque média agréable à parcourir, proche des usages d’un Media Center, tout en conservant l’interface, le chiffrement et les règles de sécurité de Hoodik.

**État courant — 10 décembre 2026 :** voir le [rapport d’avancement courant](rapport_avancement_2026-12-10.md). La validation navigateur réelle du lecteur reste à faire; aucun critère de >2 Gio, dix seeks, <150 Mo RAM ou zéro persistance navigateur n’est établi. Le contrat catalogue a été clarifié dans le maître et la décision v1 : deltas append-only `devices/delta_<deviceId>_<ts>_<opId>.json`, `extensions` retirées du wire v1, zone réservée identifiée côté serveur. Le code de persistance et le masquage serveur restent à implémenter; ne pas écrire de catalogue avant leurs tests.

### Avancement vérifié — 9 décembre 2026

- **Implémenté :** Web : bascule Fichiers/Médiathèque avec préférence navigateur par compte et dossier, grille des enfants directs par lots de 100, filtre par famille MIME, synthèse directe (y compris les dossiers vides), vignettes paresseuses, navigation, dépôt contrôlé, sélection accessible, raccourci `Ctrl+A` limité aux éléments visibles selon le filtre (les cartes masquées par un changement de filtre sont désélectionnées), actions groupées respectant les droits, et traductions FR/EN/DE/HR. Les liens profonds conservent leur fragment jusqu’au rendu de la cible et montrent le chargement jusqu’au déchiffrement/insertion des éléments. Les listes obsolètes ne réécrivent pas une ligne plus récente, des modifications locales ou des suppressions; les résultats partagés et les sondes de partage respectent aussi la navigation courante et les remises à zéro de compte. Android : la vue Icônes dispose maintenant du filtre par famille MIME et d’une synthèse directe; le filtre reste temporaire par dossier. Ces vues ne classifient pas un média comme film/série/saga sans métadonnées confirmées.
- **Socle préparé :** modèles TypeScript/Dart du catalogue conforme aux champs snake_case du maître, validation bornée, provenance locale par champ, et fusion déterministe qui invalide les valeurs automatiques périmées, garde les annotations manuelles et exige les sources réanalysées (avec portée fournisseur externe). La classification MIME Android est raccordée à la vue Icônes pour filtrer et compter les enfants directs, sans extraction ni persistance. Des extracteurs purs de suggestions existent côté Web et Dart pour les noms vidéo et les NFO Kodi (`movie`, `tvshow`, `episodedetails`); les valeurs `filename` et `nfo` restent des candidates non confirmées, avec preuve bornée. Les parseurs NFO refusent les déclarations DTD/ENTITY, les entrées dépassant 1 Mio UTF‑8, plus de 20 000 éléments, 64 niveaux d’imbrication ou 64 attributs par élément. Le Web précontrôle la structure avant construction du DOM; Dart consomme les événements XML sans construire de DOM. Les deux acceptent les séquences littérales de commentaires, CDATA et instructions de traitement. Ces parseurs restent purs et sans I/O; le nouvel adaptateur de lecture NFO Web est réservé au geste explicite depuis les détails de la Médiathèque. Les fonctions de catalogue et d’extraction ne sont pas raccordées à l’upload, à un catalogue persistant ni à la synchronisation; `extensions` reste uniquement dans le prototype local et est exclu du wire v1.
- **Incrément Web optionnel ajouté ensuite :** pipeline local qui combine les propositions nom/NFO sans I/O; adaptateurs TMDb de recherche et détails qui retournent des suggestions sourcées, non confirmées et éphémères; regroupement saga pur par ID explicite et ordre confirmé; composant `SagaLibrary.vue` masqué si son prop `enabled` est faux. Rien n’est raccordé à l’upload, au stockage du catalogue ou à une page applicative.
- **Inspection MP4 à la demande — incrément implémenté :** surface visible uniquement depuis les détails de la Médiathèque lorsque `VITE_CLOUDMIX_MEDIA_VIEW_ENABLED=true`; prise en charge de MP4 terminés et déchiffrables. Rien n’est lu avant le clic de l’utilisateur. Le navigateur lit les chunks chiffrés Hoodik à la demande, les déchiffre en mémoire et inspecte seulement les plages ISO BMFF requises. La boîte `moov` est plafonnée à 2 Mio et le lecteur garde au plus deux chunks de 4 Mio en cache. Durée et dimensions sont affichées comme suggestions `embedded` non confirmées; aucun fournisseur tiers, catalogue, stockage ou traitement d’upload n’est appelé. Une fermeture, désactivation ou changement de fichier arrête les lectures suivantes et écarte les résultats; un chunk déjà demandé peut terminer son transfert/déchiffrement. L’incrément ne change pas le wire format du catalogue maître v1.
- **Inspection NFO à la demande — incrément Web :** depuis les détails de la Médiathèque activée, l’utilisateur peut lire un unique fichier NFO frère direct dont le nom de base correspond exactement à la vidéo; une correspondance multiple bloque la lecture. Le fichier doit être terminé et déchiffrable, et la lecture ne commence qu’après le clic. Le lecteur refuse les NFO supérieurs à 1 Mio avant I/O, ne conserve pas de cache plaintext et transmet le texte au parseur XML local existant, qui refuse notamment DTD/ENTITY et les structures excessives. Hoodik fournit temporairement le chunk déchiffré complet (jusqu’à 4 Mio) via son API; le lecteur ne garde qu’un buffer d’assemblage borné à 1 Mio. Les résultats restent des suggestions `nfo` non confirmées en mémoire; aucun appel tiers, confirmation, écriture, upload ni changement du catalogue v1 n’a lieu. La fermeture, désactivation ou modification du fichier/version annule les lectures suivantes et écarte les résultats périmés.
- **Inspection WebM à la demande — incrément Web :** depuis les détails de la Médiathèque activée, l’utilisateur peut déclencher l’analyse d’un fichier terminé `video/webm` nommé `.webm`. La plage demandée au parseur est limitée au préfixe de 2 Mio; l’API de chunks Hoodik peut toutefois matérialiser temporairement un chunk déchiffré de 4 Mio, et le lecteur en garde au plus deux en cache. Le parseur EBML minimal recherche durée et dimensions et échoue sans élargir la fenêtre lorsque les métadonnées sont absentes, malformées ou hors préfixe. Les suggestions `embedded` restent non confirmées et en mémoire. Aucun MKV, scan, traitement d’upload, appel tiers, écriture ni modification du catalogue maître v1 n’est ajouté; les flux MP4 et NFO restent inchangés. La fermeture, désactivation ou modification du fichier/version annule les lectures suivantes et écarte les résultats périmés.
- **Inspection Matroska/MKV à la demande — incrément Web :** depuis les détails de la Médiathèque activée, l’utilisateur peut déclencher l’analyse des seuls fichiers terminés `video/x-matroska` nommés `.mkv`. Le lecteur EBML partagé exige `DocType="matroska"` et prend en charge `DocTypeReadVersion=1` (valeur par défaut EBML); un `DocTypeVersion` supérieur reste accepté si cette version de lecture est compatible. Il lit au plus 2 Mio, ignore les éléments inconnus uniquement après validation de leurs tailles, et s’arrête avant tout Cluster. L’API Hoodik peut matérialiser temporairement un chunk déchiffré de 4 Mio; le lecteur en garde au plus deux en cache. Seules durée et dimensions de piste vidéo sont proposées comme valeurs `embedded` non confirmées en mémoire. Aucun codec, audio-only, scan, upload, persistance, appel tiers, écriture ou changement du catalogue v1 n’est ajouté. La fermeture, désactivation ou modification du fichier/version annule les lectures suivantes et écarte les résultats périmés.
- **Suggestions locales regroupées — incrément Web :** dans les détails de la Médiathèque, le nom vidéo déjà déchiffré fournit des suggestions sans lecture de chunk. Les candidats `filename`, `nfo` et `embedded` sont regroupés par champ et affichent leur source, confiance et preuve; les valeurs contradictoires restent visibles comme alternatives, sans choix automatique. Les extractions NFO et MP4 restent déclenchées explicitement et annulables. Les chaînes de texte sont bornées avant affichage; toutes les suggestions restent non confirmées, en mémoire, sans persistance, appel tiers ou changement du catalogue v1.
- **Pas encore implémenté :** exécution asynchrone/worker de l’analyse à l’upload et sur fichiers existants, extraction embarquée généralisée aux autres conteneurs, catalogue synchronisé chiffré, fiches Markdown persistantes, badges d’index, synthèse récursive, flux UI de recherche/confirmation TMDb, vérification technique de route VPN, et raccordement des extracteurs au flux d’upload. Le chantier actuel donne priorité au Web; le développement Android est différé.
- **Historique — vérifications d’une vague précédente :** après le précontrôle lexical NFO et la correction de sélection des partages révoqués, la suite complète Web passait à 108 fichiers, 893/893 tests. `storage-error.test.ts` passait seul à 15/15; les tests NFO Web à 10/10 et les noms vidéo Web à 9/9. `yarn type-check`, ESLint ciblé et le build de production passaient. La build signalait trois chunks supérieurs à 500 kB (`PreviewMarkdown` 648,66 kB, `html2pdf` 975,76 kB, `wasm-bundle` 2 042,44 kB). Android/Dart : les tests `test/core/` et `test/features/` passaient à 1 834/1 834; les tests ciblés Media à 45/45; `dart analyze` ciblé ne relevait aucun problème. Le test de vitesse `TransferManager` passait à 44/44 et la suite complète sans échec. Le `flutter test` sans filtre avait détecté 0,19 % d’écart de pixels sur certaines images; les goldens n’avaient pas été régénérés.
- **Historique — vague des suggestions locales :** `yarn test:unit` passait à 119 fichiers et 953 tests; `yarn type-check`, ESLint ciblé, `git diff --check` et `yarn build` passaient. La build conservait les avertissements de taille sur trois bundles supérieurs à 500 kB. Les contrôles ciblés des services de projection et des composants passaient à 21/21. Pour l’état le plus récent, voir la Phase 5 ci-dessous et l’[audit de blocages](audit_causes_racines_blocages.md).


La grille ne déclare pas « film », « série » ou « saga » à partir du seul type MIME; elle affiche des familles de fichiers. Le compteur « Autre » évite de classer archives, polices et formats inconnus comme documents.

## 1. Décision d’orientation proposée

Construire la fonction comme une **facette de Hoodik**, intégrée à son navigateur de fichiers Vue 3, et non comme un second serveur de médias. L’arborescence Hoodik reste la structure principale. Une seconde vue présente les mêmes dossiers et fichiers comme une médiathèque, avec des affiches, des badges et une zone de synthèse sous la liste des enfants du dossier courant.

L’extraction, la classification et le déchiffrement des métadonnées restent côté client. Le serveur conserve les fichiers chiffrés et les objets de catalogue chiffrés comme des fichiers Hoodik ordinaires. Il ne reçoit ni titre média, ni réalisateur, ni synopsis, ni tags lisibles.

Le catalogue sert à mémoriser les informations locales et les résultats d’extraction. Chaque fichier et dossier utilisateur reçoit aussi une **fiche Markdown associée** : elle regroupe les métadonnées, leurs sources, les tags et les notes personnelles. L’écran peut présenter un résumé provisoire calculé à partir des fichiers actuellement visibles pendant que le client complète l’index du dossier.

**Distinction importante :** dans Hoodik, « réalisateur dominant » ou « genre fréquent » est une description calculée à partir des crédits des fichiers. Ce n’est pas une preuve que le dossier constitue une saga ou une collection éditoriale. Les catégories « film », « série » ou « saga » doivent avoir une source identifiable (métadonnées structurées, nom de collection confirmé, ou choix de l’utilisateur).

## 2. État de départ constaté dans le dépôt Hoodik

L’audit porte sur le checkout `hoodik/` actuellement présent dans ce workspace.

| Capacité Hoodik existante | Éléments constatés | Conséquence pour le plan |
|---|---|---|
| Navigation de fichiers | `IndexView.vue`, `LayoutFileBrowser.vue`, `TableFiles.vue`, breadcrumbs, tri, sélection et actions | Conserver ces composants et leurs habitudes d’interaction; ajouter une vue média parallèle plutôt que remplacer le navigateur. |
| Modèle de fichier | `AppFile` contient le nom client déchiffré, le MIME, la taille, les dates, le parent, les chunks et l’indicateur de vignette | Les métadonnées descriptives (genre, artiste, réalisateur, résolution, etc.) n’existent pas dans le modèle actuel. |
| Chiffrement | `services/storage/meta.ts` chiffre le nom et la vignette avec une clé de fichier; les listes sont déchiffrées dans le client | Un index riche doit suivre le même principe de chiffrement client. Ne pas ajouter de champs lisibles dans les réponses API. |
| Vignettes | Upload actuel : extraction d’une image ou d’une frame vidéo; vignette chiffrée; chargement paresseux dans `FileThumbnail.vue` | Réutiliser le flux chiffré et le composant, puis étendre les formats après validation. Les tags en surimpression sont du rendu UI. |
| Aperçus | Images, PDF, texte, Markdown et vidéo disposent de chemins de prévisualisation; la vidéo sait lire ses chunks et exploiter MediaSource quand le navigateur le permet | Réutiliser le mécanisme de lecture existant. L’audio seul, la reprise de lecture, les pistes et les détails musicaux nécessitent une phase dédiée. |
| Métadonnées serveur | `/api/storage` liste des lignes dont le nom et la vignette sont chiffrés; le serveur connaît néanmoins des informations opérationnelles comme MIME, taille, dates et relation parent-enfant | Garder le serveur aveugle aux nouvelles métadonnées sémantiques. Revoir séparément les métadonnées structurelles déjà visibles avant d’affirmer un zero-knowledge absolu. |
| Recherche | Les termes de recherche sont transformés côté client en tags de recherche indexables par le serveur | Ces tags servent à répondre à des recherches; ils ne permettent pas de reconstituer les métadonnées. Ne pas détourner ce mécanisme pour stocker des genres ou des crédits. |

Les documents existants [métadonnées vidéo](documentation_metadonnees_video.md) et [tri des sagas](documentation_tri_automatique_sagas.md) décrivent un pipeline `backend/src/watcher/` (NFO, `ffprobe`, TMDb, modèle EAV) qui n’apparaît pas dans le dépôt Hoodik audité. Ils sont utiles comme **références d’idées et de champs**, mais ne prouvent pas que ce pipeline est disponible ou déployable ici. Toute réutilisation de leur code suppose de retrouver et d’auditer le dépôt auquel ils se rapportent.

## 3. Expérience utilisateur visée

### 3.1 Entrée dans un dossier

1. L’utilisateur ouvre un dossier Hoodik existant.
2. Il choisit **Fichiers** ou **Médiathèque**. Le prototype mémorise le choix dans le stockage local du navigateur, dans un espace par compte et identifiant de dossier; cette préférence n’est pas synchronisée entre appareils. Le mode fichiers classique demeure immédiatement accessible.
3. La partie supérieure affiche le nom du dossier, son fil d’Ariane et des actions familières de Hoodik.
4. La première section présente les fichiers et sous-dossiers enfants, en vue liste ou en grille d’affiches.
5. Sous ces éléments, une section **« À propos de ce dossier »** affiche les catégories et informations tirées des enfants : nombre de films, genres les plus fréquents, réalisateurs, artistes, années, durées et qualité vidéo lorsque ces données sont connues.
6. La synthèse précise son périmètre et son avancement : par exemple **« 8 fichiers indexés sur 12 — synthèse partielle »**. Elle ne présente pas les déductions incertaines comme des faits.

Par défaut, la liste initiale est celle des enfants directs, cohérente avec le navigateur actuel. La synthèse peut inclure tout le sous-arbre, car un dossier nommé « Tarantino » contient souvent des sous-dossiers. Le client parcourt donc progressivement les sous-dossiers, avec annulation, limite de profondeur et indication de couverture. Une préférence « enfants directs / tout le sous-arbre » pourra être proposée si la portée globale devient trop coûteuse ou surprenante.

### 3.2 Badges sur les fichiers et les dossiers

Les badges sont superposés à la vignette dans les grilles et repris sous forme compacte dans la liste. Ils utilisent une palette lisible en thème clair et sombre, restent visibles à petite taille et disposent d’une alternative accessible (`aria-label`/texte).

| Élément affiché | Exemple de badge | Règle proposée |
|---|---|---|
| Type de média | `FILM`, `SÉRIE`, `ÉPISODE`, `AUDIO`, `IMAGE`, `LIVRE`, `DOCUMENT` | Dérivé du format et des métadonnées; « Film » et « Série » exigent une classification suffisamment fiable. |
| Conteneur éditorial | `SAGA`, `COLLECTION`, `SAISON`, `ALBUM`, `ARTISTE` | Basé sur un type explicite, une collection confirmée ou une annotation manuelle; pas uniquement sur le nom du dossier. |
| Qualité vidéo | `4K`, `1080p`, `720p`, `SD` | Affiché uniquement si la résolution est connue, avec dimension d’image ou indication de source dans les détails. |
| Qualité audio / piste | `FLAC`, `Hi-Res`, `5.1`, langue | À afficher seulement si les métadonnées permettent de l’établir; ne pas assimiler codec à qualité perçue. |
| État de traitement | `À analyser`, `Partiel`, `Indisponible` | Identifie le statut de l’extraction sans masquer l’accès au fichier. |

Les badges sont informatifs : aucun clic ne déclenche une action destructive. Un clic sur un tag dans la synthèse peut filtrer la vue locale et, si la fonction est validée, naviguer vers les autres médias correspondants.

### 3.3 Synthèse du dossier : exemple Tarantino

Pour un dossier `Tarantino`, Hoodik pourra afficher sous les enfants :

> **Réalisation la plus fréquente : Quentin Tarantino (5 médias)** · **Genres présents : crime, thriller, drame** · **Période : 1992–2019**  
> 5 médias vidéo indexés sur 6. 2 sont reconnus comme réalisés par Quentin Tarantino. 3 autres portent ce nom dans le champ réalisateur. Aucun type « saga » n’est attribué automatiquement.

Si l’utilisateur associe le dossier à une entité externe ou le classe manuellement comme collection de réalisateur, une carte plus éditoriale peut présenter une biographie ou un texte de contexte, clairement séparé des statistiques calculées. La rédaction automatique à partir de simples genres ou noms de fichiers est exclue du premier jalon.

## 4. Données à extraire, par famille de média

Toutes les valeurs qui suivent sont des propositions de schéma, pas des informations actuellement stockées par Hoodik. Une valeur conserve sa **source**, sa **date**, son **niveau de confiance** et, lorsque pertinent, une indication « extrait du fichier », « lu dans un fichier associé », « enrichi par fournisseur externe » ou « ajouté par l’utilisateur ».

| Famille | Métadonnées locales prioritaires | Affichage Media Center |
|---|---|---|
| Vidéo | Titre et titre original; année/date; durée; dimensions; ratio; conteneur et codecs; langues, canaux et sous-titres si lisibles; chapitres; noms de fichiers associés `.nfo`; collection; genres; réalisation, scénario, distribution; certification; affiche et fanart | Carte film/série/épisode, résolution, année, durée, réalisateur, genres, saison/épisode, collection et pistes. |
| Audio | Titre, artiste, artiste d’album, album, piste/disque, année, genre, durée, codec, fréquence, profondeur et canaux si exposés; pochette embarquée | Carte album/artiste/piste, liste de lecture, durée, format et lecteur audio. |
| Image | Dimensions, orientation, date EXIF, modèle appareil et position GPS si présents | Galerie datée, dimensions et tags; toute donnée de localisation est masquée par défaut et n’est jamais envoyée en clair au serveur. |
| Texte et documents | Titre, auteur, langue, date, pages/mots, sujets/tags structurés; frontmatter Markdown; métadonnées PDF/EPUB/Office lorsque le format et la bibliothèque le permettent | Bibliothèque de livres/documents, auteur, collection, extrait local et type. Le contenu textuel n’est pas résumé par défaut. |
| Dossier | Nombre direct et récursif d’éléments par type; collections détectées; artistes/réalisateurs/auteurs fréquents; périodes, genres et qualités représentés | Carte de dossier avec une affiche représentative, les badges de catégorie et une synthèse expliquée. |

La lecture du conteneur ne garantit pas la disponibilité de tous les champs : chiffrement de fichier, format inconnu, fichier endommagé, navigateur ou décodeur incompatible, absence de balises ou absence de réseau peuvent produire une fiche partielle. L’index doit conserver ces cas sans bloquer la navigation ni l’upload.

## 5. Architecture proposée

### 5.1 Parcours d’ingestion et de lecture

```mermaid
flowchart LR
  A[Fichier choisi ou découvert dans Hoodik] --> B[Lire MIME, nom et version côté client]
  B --> C{Catalogue présent et empreinte inchangée ?}
  C -->|Oui| D[Lire et déchiffrer le catalogue]
  C -->|Non| E[Lire les chunks requis depuis Hoodik]
  E --> F[Déchiffrer en mémoire / worker]
  F --> G[Extracteurs par famille]
  G --> H[Normaliser valeurs et provenance]
  H --> I[Mettre à jour catalogue chiffré]
  D --> J[Construire cartes, badges et synthèse]
  I --> J
  J --> K[Vue liste ou grille + aperçu existant]
```

Les extracteurs travaillent côté client, sur le fichier déchiffré en mémoire ou dans un worker isolé. Ils privilégient les en-têtes et plages nécessaires quand le format le permet, réutilisent les API chunkées existantes et ne déclenchent pas de téléchargement intégral silencieux de grandes vidéos. Les extractions lourdes sont limitées en concurrence et annulables.

### 5.2 Catalogue logique chiffré

Le catalogue est conservé comme un espace réservé logique appartenant à l’application, invisible dans le navigateur normal et dans SAF. Ses noms sont chiffrés comme ceux des autres éléments Hoodik; son contenu est chiffré côté client. Le serveur ne reçoit pas de champ « catalogue média » en clair ni de métadonnée sémantique supplémentaire.

Proposition initiale de documents logiques :

Le catalogue synchronisé suit le maître : `/.cloudmix/catalog.index.json`, `catalog.sync_state.json`, `playback_state.json`, `playlists.json` et `netgate_roster.json`; chaque opération append-only est rangée sous `devices/delta_<deviceId>_<ts>_<opId>.json`. Les conflits, tombstones, générations, vecteur d’observation et règles de compaction sont décrits dans la [décision du catalogue v1](decision_media_record_v1.md). `extensions` est retiré du wire v1; provenance et suggestions restent en mémoire, et seuls les champs maître confirmés sont persistables. Le dossier `/.cloudmix/` est une zone réservée avec marqueur serveur, jamais un simple filtre client. Les règles sont décidées mais leur implémentation serveur/surfaces et leurs tests restent préalables à toute écriture. Ce plan n’introduit pas de sous-catalogues concurrents.

Ces chemins logiques sont déchiffrés côté client; le serveur ne voit que des noms et contenus chiffrés. Audit du dépôt Hoodik au 9 décembre 2026 : aucun mécanisme de fichier système réservé/masqué ni de dossier `.cloudmix` n’a été trouvé dans le modèle `AppFile`, les réponses de liste ou l’interface actuelle; aucun `DocumentsProvider` Hoodik n’existe côté Android. Ne pas créer le dossier comme un dossier utilisateur ordinaire. Avant toute persistance, définir dans le contrat maître et implémenter les exclusions des listes, arborescences, recherches, sélecteurs, exports, MCP et partages, la protection des accès directs par identifiant, les droits en dossiers partagés, ainsi que le comportement de suppression/restauration. Voir l’[audit détaillé du masquage](decision_media_record_v1.md).

#### Fiche Markdown associée à chaque élément

Chaque fichier et dossier visible a une action **« Fiche Markdown »** dans ses détails. La fiche est un document logique chiffré, lié à l’ID Hoodik de l’élément. Elle existe même quand elle ne contient encore que le type, les dates Hoodik et l’état « métadonnées à compléter ». Un dossier a sa propre fiche en plus du résumé calculé depuis ses enfants.

La proposition est de ne pas créer un fichier Hoodik frère supplémentaire pour chaque média : cela doublerait les lignes, les opérations et les risques d’oubli lors des déplacements/suppressions. Le client conserve la fiche dans les enregistrements chiffrés du catalogue, l’affiche et l’édite dans un éditeur Markdown intégré, et peut exporter un vrai `.md` si l’utilisateur le demande. La fiche apparaît néanmoins comme un document Markdown associé à l’élément dans Hoodik.

Structure de la fiche :

```markdown
---
hoodik_item_id: "uuid-hoodik"
schema_version: 1
kind: movie
kind_source: nfo
kind_confidence: 0.96
title: "Pulp Fiction"
year: 1994
tags:
  - value: "Crime"
    source: "external"
    provider: "provider-id"
    external_id: "example-id"
    confidence: 0.96
    confirmed: true
sources:
  - provider: "provider-id"
    external_id: "example-id"
    updated_at: "2026-12-09T00:00:00Z"
---

# Pulp Fiction

<!-- cloudmix:auto:start -->
## Métadonnées
- Réalisation : Quentin Tarantino
- Genre : Crime
- Vidéo : 1920 × 1080 · AVC
<!-- cloudmix:auto:end -->

## Notes personnelles
À compléter par l’utilisateur.
```

Le frontmatter porte les valeurs structurées que le catalogue indexe; le bloc Markdown automatique rend la fiche lisible. La zone « Notes personnelles » n’est jamais remplacée par un rafraîchissement d’API. Une correction utilisateur devient prioritaire et est marquée comme manuelle. Le parseur doit préserver les champs inconnus, rejeter les structures trop lourdes et afficher un aperçu avant d’enregistrer un frontmatter invalide. Les contenus externes sont échappés avant rendu pour empêcher l’injection HTML/script dans la fiche.

Les métadonnées et le texte de la fiche sont chiffrés comme les autres contenus du catalogue. Un `.md` exporté est en clair sur l’appareil au moment de l’export : l’action est explicite et signale que l’utilisateur crée alors un fichier lisible hors du coffre.

Exemple conceptuel d’une fiche média avant chiffrement :

Le wire format de `catalog.index.json` est exactement celui du maître et rejette les clés inconnues, dont `extensions`. Les exemples d’extension plus bas sont uniquement historiques et locaux au prototype; ils ne décrivent pas un format persistant. Le format logique d’une fiche Markdown n’est pas un second wire format. Aucune persistance/synchronisation ne peut être raccordée avant le marqueur réservé serveur et les tests partagés du journal delta, des conflits et des suppressions. Les modèles TypeScript/Dart actuels ne prouvent pas ces comportements.

```json
{
  "schema_version": 1,
  "updated_at": "2026-12-09T00:00:00Z",
  "items": {
    "uuid-hoodik": {
      "node_id": "uuid-hoodik",
      "parent_folder_id": "uuid-parent",
      "category": "video",
      "mime_type": "video/mp4",
      "plaintext_size": 4294967296,
      "title": "Pulp Fiction",
      "original_filename": "Pulp.Fiction.1994.mkv",
      "thumb_node_id": null,
      "created_at": "2026-12-09T00:00:00Z",
      "tags": ["Crime"],
      "media": {
        "duration_sec": null,
        "width": 1920,
        "height": 1080,
        "video_codec": "avc1",
        "audio_codec": null,
        "series": null,
        "season": null,
        "episode": null,
        "artist": null,
        "album": null,
        "track_number": null,
        "excerpt": null
      },
      "playback": { "position_sec": 0, "completed": false, "last_played_at": null },
      "extensions": {
        "media_metadata_provenance": {
          "title": [{ "value": "Pulp Fiction", "source": "nfo", "confidence": 1.0, "updated_at": "2026-12-09T00:00:00Z" }],
          "media.width": [{ "value": 1920, "source": "embedded", "confidence": 1.0, "updated_at": "2026-12-09T00:00:00Z" }],
          "media.height": [{ "value": 1080, "source": "embedded", "confidence": 1.0, "updated_at": "2026-12-09T00:00:00Z" }],
          "tags": [{ "value": "Crime", "source": "nfo", "confidence": 0.9, "updated_at": "2026-12-09T00:00:00Z" }]
        }
      }
    }
  }
}
```

Ce JSON n’est qu’une forme logique lisible par l’application. Toute persistance et toute synchronisation passent par les API Hoodik et les mécanismes cryptographiques client existants. La clé de catalogue et son partage/renouvellement doivent être explicitement définis lors de la conception; le code ne réutilise pas la clé de recherche comme clé de chiffrement.

### 5.3 Stratégie de synchronisation

Un index unique réécrit à chaque changement est simple mais crée des conflits multi-appareils et devient coûteux à mesure que la bibliothèque grandit. Le plan propose plutôt des enregistrements incrémentaux et une consolidation client :

- chaque fiche média est associée à un identifiant Hoodik et à une empreinte de validité (`active_version`, taille, date de modification, nom et dossier parent);
- les changements sont émis par appareil avec un compteur monotone, sans se fier uniquement à l’heure locale;
- les mises à jour d’une même fiche suivent une règle de fusion déterministe, avec résolution de conflit conservant l’information manuelle; les suppressions d’annotations manuelles utilisent des marqueurs de suppression versionnés afin qu’une réplique ancienne ne les réintroduise pas;
- la synthèse d’un dossier est dérivée des fiches enfants et peut être reconstruite;
- un compactage périodique réduit le nombre de deltas sans supprimer une modification encore non répliquée;
- la suppression, le déplacement, le renommage, l’édition et le partage Hoodik invalident ou reparentent les fiches touchées;
- les catalogues ne sont jamais fusionnés entre comptes : un utilisateur qui voit un partage produit sa propre indexation avec ses droits d’accès.

Le mécanisme actuel de Hoodik, la taille acceptable des sidecars, les permissions sur les dossiers partagés et la restauration des versions devront être prototypés avant de figer ces détails.

### 5.4 Classification et enrichissement externe

La classification est organisée en niveaux :

1. **Déterministe local :** MIME/magic bytes, métadonnées internes, frontmatter, NFO déjà présent, chapitres et tags explicitement encodés.
2. **Heuristiques locales présentées comme suggestions :** nom de fichier, organisation en saisons/albums, répétition de réalisateur ou d’artiste. Toute catégorie déduite affiche sa provenance et peut être corrigée.
3. **Enrichissement externe facultatif :** le maître ne nomme que TMDb, pour les affiches et synopsis, depuis le client et avec opt-in. Cette fonction demeure désactivée jusqu’à son audit de confidentialité, licences, disponibilité, CORS et clés. Wikipedia, musique, livres et tout autre fournisseur nécessitent une décision utilisateur distincte et une mise à jour de la spécification maître avant développement. Les correspondances et résultats restent chiffrés dans la fiche.
4. **Annotation utilisateur :** tags, description, type de collection, affiche de dossier; cette donnée a priorité d’affichage, demeure chiffrée et peut être éditée ou supprimée.

#### Passage par VPN et confidentialité de la requête

- Les requêtes d’enrichissement partent du navigateur ou de l’application cliente vers l’API externe en HTTPS. Elles ne passent pas par le serveur Hoodik et ne lui demandent pas de déchiffrer ou relayer un titre.
- Sur Android, elles utilisent le VPN/dVPN système choisi par l’utilisateur; on ne crée aucun `VpnService` dans le client Hoodik. Sur ordinateur, elles suivent le tunnel réseau actif de l’utilisateur.
- Une option **« enrichissement uniquement quand le VPN est actif »** est proposée. Si l’état du tunnel ne peut pas être vérifié de façon fiable sur la plateforme, la fonction demande une confirmation explicite ou reste bloquée; elle ne bascule pas silencieusement vers une connexion directe.
- Le VPN masque l’adresse IP d’origine au fournisseur et protège le trajet local jusqu’au nœud de sortie, mais **ne masque pas le titre ou l’identifiant envoyé** : l’API externe voit la requête et l’adresse IP du nœud VPN. La résolution DNS doit aussi suivre le tunnel.
- L’interface montre le fournisseur, les champs qui lui seront transmis, la date de récupération et un consentement distinct. Un rafraîchissement peut être manuel, ciblé ou déclenché à l’indexation selon la préférence choisie.
- Aucune clé API privée partagée n’est intégrée au bundle Web. Les fournisseurs nécessitant un secret doivent être évités dans le flux PWA ou faire l’objet d’un schéma par utilisateur, conservé côté client, sans le transmettre au VPS. Les limites CORS ne justifient pas de proxy Hoodik qui recevrait les titres en clair.
- Si l’utilisateur exige le VPN et que la route, le tunnel ou l’API ne sont pas disponibles, la fiche garde les métadonnées locales et affiche « enrichissement en attente »; aucun essai direct de secours n’est lancé.

Une correspondance par titre/année/personne est proposée avec un score. Un identifiant externe présent dans un NFO ou confirmé manuellement est fiable; les titres ambigus présentent plusieurs résultats à choisir au lieu d’enregistrer automatiquement le premier. Les biographies et textes éditoriaux sont sourcés et séparés des statistiques calculées; aucune prose présentée comme un fait n’est produite à partir du seul comptage de tags.

## 6. Intégration dans l’interface Hoodik

### 6.1 Écrans et composants à faire évoluer

Les noms ci-dessous sont des points d’intégration pressentis, à confirmer au premier jalon technique.

| Zone | Évolution proposée |
|---|---|
| `IndexView.vue` | Ajouter un contrôle accessible « Fichiers / Médiathèque » et le contexte du dossier. |
| `TableFiles.vue` et ses lignes | Conserver sélection, actions et clavier; ajouter un rendu compact des badges sans réimplémenter les actions. |
| Vue grille Media Center | Nouveau composant de cartes réutilisant `FileThumbnail.vue`, style Hoodik, mêmes permissions, navigation et sélection/actions Hoodik. Le contrôle de sélection est distinct du bouton d’ouverture; les actions utilisent les handlers partagés de `LayoutFileBrowser`. |
| Nouvelle section sous les enfants | `FolderMediaSummary.vue` : catégories, tags fréquents, couverture de l’index, erreur/état de scan, sources et filtres. |
| Fiche Markdown par élément | Action depuis la carte, ligne ou panneau de détails; ouvre l’éditeur intégré avec le bloc auto, les sources et les notes personnelles séparés. |
| Aperçu média | Étendre le composant et le service preview; garder téléchargement, détails, précédent/suivant et actions existantes. Ajouter audio dédié et reprise seulement après un premier lecteur fonctionnel. |
| Détails d’un fichier | Ajouter un onglet ou accordéon « Médias » indiquant métadonnées, source, confiance, date d’extraction et bouton de correction. |
| Détails d’un dossier | Afficher résumé calculé et annotations manuelles distinctement. |

### 6.2 Règles de rendu

- La grille utilise un ratio d’image cohérent; les dossiers sans affiche ont un visuel de repli aux couleurs Hoodik.
- Deux ou trois badges maximum apparaissent sur la vignette; les autres sont dans le détail pour éviter de cacher l’affiche.
- Les badges de résolution s’affichent uniquement sur une vidéo et uniquement avec une donnée technique connue.
- Les badges de collection utilisent une catégorie confirmée; une détection heuristique affiche « Collection probable » dans le détail au lieu de déclarer « SAGA » sur la carte.
- Le clic sur un fichier garde le comportement existant d’ouverture; le bouton de lecture est explicite.
- Le mode Fichiers n’est jamais renommé ou réordonné de force par l’analyse média.
- État vide, déconnexion, fichier chiffré illisible, catalogue ancien, API externe indisponible et quota local plein ont un rendu et une action de reprise.

## 7. Périmètre par lots

### Phase 0 — Verrouillage du périmètre et audit des contrats

**Livrables :** décision sur les surfaces initiales (Web d’abord), dossiers partagés et limites de récursion; audit du TMDb nommé par le maître (aucun autre fournisseur sans modification préalable du maître); inventaire des formats d’upload/prévisualisation; contrats Hoodik de liste, métadonnées, chunks, vignettes, versions, suppression et partage; inventaire licences et dépendances possibles.

**Point de contrôle :** démontrer qu’un média peut être lu côté client, que sa vignette peut être mise à jour par le client et qu’aucune nouvelle donnée descriptive ne doit être visible par le serveur.

### Phase 1 — Schéma commun et règles de classification

**État :** modèles TypeScript/Dart de validation et de fusion locale existent pour les champs requis du format maître; une décision du 10 décembre retire `extensions` du wire v1. Le raccordement attend l’implémentation du dossier réservé marqué côté serveur, les exclusions sur toutes les surfaces et le journal/fusion multiappareil définis dans le maître. Les validateurs synthétiques ne démontrent ni persistance ni convergence.

**Livrables :** schéma versionné commun à TypeScript et Dart; vocabulaire contrôlé (type, genre, qualité, provenance); structure de fiche Markdown avec frontmatter; règles de fusion auto/manuelle; règles de confiance; identification de fichier par empreinte Hoodik; politique d’export; format d’erreur et migration.

**Point de contrôle :** exemples validés couvrant un film, une série/épisode, un album, une image EXIF, un PDF/EPUB, un dossier mixte et un fichier partiellement lisible.

### Phase 2 — Extraction client et couverture des formats

**État préparé :** Web et Dart ont des parseurs purs pour les indices de noms vidéo et les NFO Kodi. Un wrapper Web local combine maintenant leurs candidats et provenance; il accepte une chaîne NFO fournie par l’appelant, ne lit pas le fichier, n’appelle aucun réseau, et ne persiste pas les suggestions.

**Livrables :** pipeline client asynchrone/worker; lecteurs d’en-têtes, plages et tags par famille; génération ou remplacement de vignettes; création ou mise à jour des fiches Markdown logiques; limite de concurrence; annulation; compatibilité sans extraction; instrumentation sans contenu privé.

**Ordre conseillé :** images et vidéos courantes déjà prises en charge pour affichage; conteneurs vidéo et métadonnées techniques; tags audio et images de pochette; PDF/EPUB; autres formats après étude. Les bibliothèques candidates sont choisies et vérifiées ici; aucune dépendance nouvelle n’est présupposée par ce plan.

### Phase 3 — Catalogue E2EE, indexation et fusion

**Livrables :** stockage chiffré des fiches Markdown et manifests dans Hoodik; cache client; parcours récursif en lots; invalidation; delta/compactage; reconstruction après corruption; marqueurs de suppression pour tags/champs manuels; édition/conflits de frontmatter; exclusion de l’espace réservé des listes et exports ordinaires.

**Point de contrôle :** deux clients peuvent ajouter/éditer des fiches simultanément, se synchroniser, déplacer ou supprimer un média et retrouver un catalogue cohérent sans écraser un tag manuel.

### Phase 4 — Interface Media Center

**État :** premier incrément livré dans le navigateur Hoodik : bascule Fichiers/Médiathèque, grille progressive des enfants directs, filtres MIME, synthèse directe, vignettes paresseuses, navigation, dépôt, sélection accessible, actions groupées et traductions FR/EN/DE/HR. Un composant Web autonome `SagaLibrary.vue` rend une projection reçue en props et reste caché sans activation explicite; il n’est pas branché à la page car celle-ci ne fournit pas de catalogue et de provenance autorisés. Les filtres par tags, fiches Markdown, badges d’index, enrichissement UI et états d’indexation dépendent toujours du catalogue ou d’une confirmation.

**Livrables :** bascule Fichiers/Médiathèque; grille/liste; affiches et badges; synthèse sous les enfants; filtres par tag; accès à la fiche Markdown de chaque fichier et dossier; présentation progressive; navigation par dossier; panneau de détail; états vides et partiels; localisation FR/EN; ergonomie clavier et tactile.

### Phase 5 — Lecture et fonctions de bibliothèque

**État Web partiel :** le lecteur vidéo intégré à Hoodik utilise son API de chunks et MSE. Pour un fMP4 terminé, il accepte un SIDX direct de version 0 ou 1 présent dans le premier chunk; les références hiérarchiques, les index absents ou non pris en charge reviennent à la lecture séquentielle. Les segments indexés sont limités à 8 Mio. Sans index, les seeks en avant chargent au plus huit chunks (32 Mio) par rafale, puis se limitent au bord encore bufferisé. L’éviction MSE suit une politique temporelle souple au-delà de 180 secondes avec conservation visée de 30 secondes derrière la tête de lecture; une erreur de quota déclenche au plus une éviction sûre et une nouvelle tentative d’append. Le repli Blob exige une taille connue et est plafonné à 32 Mio.

**Limites et validation :** ces seuils temporels ne constituent pas une limite dure en octets ni une preuve de budget RAM. Les tests présents sont synthétiques; aucun test réel Chromium/Firefox n’est attesté. Les trois tests Vitest ciblés passent (45/45), la suite Web complète passe (123 fichiers, 1 019 tests) et le type-check Web passe via `./scripts/test.sh`. Le build de production Web n’a pas rendu de résultat dans la limite de 30 minutes du wrapper; les étapes Go et Flutter n’ont donc pas été exécutées dans cette vague. Les détails d’usage et les bornes du lecteur figurent dans [`hoodik/web/README.md`](../../hoodik/web/README.md).

**À livrer :** lecture audio intégrée; états de lecture et reprise synchronisée; files de lecture; navigation film/série/album; traitement de pistes et formats non pris en charge; validation et consolidation du streaming vidéo par chunks.

La reprise de lecture et les historiques constituent eux-mêmes des métadonnées personnelles : ils sont ajoutés au catalogue chiffré et ne deviennent jamais des logs serveur lisibles.

### Phase 6 — Android et applications associées

**État préparé :** classification MIME, filtre local par famille et synthèse des enfants directs sont intégrés à la vue Icônes Android; un filtre par dossier n’est gardé qu’en mémoire et ne déclenche aucun scan.

**À livrer :** adaptation du schéma de catalogue au client Android; cache chiffré et index local après résolution des blocages de persistance; badges liés aux métadonnées confirmées; comportement en faible réseau; validation des lecteurs externes/SAF en cohérence avec les contraintes de déchiffrement en RAM.

Cette phase ne fait pas partie du premier incrément Web et ne justifie pas de développer un nouveau `VpnService` ou une intégration réseau dans Hoodik.

### Phase 7 — Durcissement, migration et publication

**Livrables :** tests de compatibilité inter-navigateurs; matrice des formats; migration de versions; analyse de fuite; documentation utilisateur; contrôles de taille et de batterie; plan de retour au mode Fichiers; décision licence avant redistribution.

### Phase 8 — Enrichissement TMDb via VPN/dVPN

**Livrables :** intégration TMDb côté client, conformément au maître, après audit; contrôle/confirmation de correspondance; préférences VPN obligatoire; contrôle de route lorsqu’il existe; affichage des champs qui quittent l’appareil; stockage chiffré de l’identifiant externe, des valeurs, de la licence, de la source et de la date dans un format préalablement approuvé; comportement de reprise « en attente » sans connexion directe de secours. Tout autre fournisseur nécessite une décision utilisateur et une modification préalable du maître.

**État ajouté :** les adaptateurs Web optionnels de recherche et détails TMDb existent et renvoient des suggestions temporaires. Le caller doit apporter le credential runtime et affirmer que la route protégée est prête; aucune page Hoodik ne les appelle encore. Les détails proposent provisoirement aussi année, genres, backdrop et collection pour permettre la vue par saga; ces champs excèdent les exemples explicites du maître et restent non confirmés/non persistés, à restreindre ou formaliser avant raccordement UI.

**Point de contrôle :** capturer le trafic d’un cas réel et confirmer que l’API voit la requête mais que le VPS Hoodik ne voit ni ne journalise le titre; démontrer que VPN inactif bloque réellement les appels si cette préférence est activée. Vérifier séparément les contraintes CORS et les clés API avant de sélectionner un fournisseur.

## 8. Critères d’acceptation proposés

### Confidentialité et intégrité

- Aucun titre, genre, tag, réalisateur, artiste, synopsis, résumé, EXIF GPS, pochette ou position de lecture lisible n’est envoyé dans les champs serveur, logs, télémétrie, noms de fichier ou requêtes externes sans consentement.
- Les nouvelles métadonnées sont chiffrées et authentifiées côté client avant écriture; leur clé n’est pas dérivée de la clé de recherche.
- En mode Fichiers, les objets du catalogue restent masqués et n’apparaissent ni dans la recherche normale ni dans un export de dossier utilisateur.
- Un utilisateur d’un partage ne peut ni lire ni modifier le catalogue privé du propriétaire sans droit explicite; sa propre indexation reste personnelle.
- Chaque élément Hoodik utilisateur ouvre sa fiche Markdown associée même si elle est encore vide; les fiches et leur frontmatter sont chiffrés avant synchronisation.
- L’édition d’une fiche conserve les annotations personnelles lors d’un rafraîchissement des métadonnées automatiques; un conflit est montré ou fusionné selon la provenance, jamais écrasé silencieusement.
- Quand l’option VPN obligatoire est active, une panne/inactivité du VPN empêche l’appel API au lieu de basculer en direct; la fiche indique les champs qui seraient transmis au fournisseur.
- Une défaillance d’extraction ou d’enrichissement ne bloque ni la lecture du dossier ni les opérations de fichiers.

### Produit et performances

- À l’ouverture, la liste Hoodik s’affiche sans attendre l’analyse complète; l’enrichissement continue et affiche son progrès.
- Un changement d’un fichier ne réanalyse que ce fichier et ne balaie pas de nouveau toute la bibliothèque.
- Une arborescence profonde donne le nombre d’éléments analysés, le nombre restant et un moyen d’annuler.
- Les listes longues restent virtualisables et les vignettes sont chargées à la demande.
- Les badges restent lisibles sur petits écrans et avec lecteurs d’écran. Les deux modes conservent les interactions Hoodik; la grille partage la sélection et les handlers d’action avec le mode Fichiers.

### Qualité et correction des données

- Chaque tag présente sa source et distingue valeur extraite, enrichie, inférée et manuelle.
- Les conflits de métadonnées ont une résolution déterministe et ne remplacent pas une annotation utilisateur par une extraction de confiance moindre.
- Une fiche erronée peut être corrigée ou réindexée sans retélécharger toutes les données du compte.
- Les contenus sans tags, sans affiche ou avec format non reconnu sont correctement représentés.

## 9. Risques et choix à présenter au jugement

| Sujet | Proposition de départ | Conséquence à arbitrer |
|---|---|---|
| Surface initiale | Web Hoodik d’abord | Valide l’UX et le schéma avant le coût Android. |
| Arborescence résumé | Enfants directs tout de suite; sous-arbre en arrière-plan | Meilleure réactivité, mais le résumé est partiel tant que le parcours n’est pas fini. |
| Enrichissement TMDb (maître) | Désactivé par défaut; opt-in depuis le client, après audit | Plus privé; moins de synopsis automatiques. Tout autre fournisseur exige une décision distincte. |
| Format de fiche | Markdown logique intégré au catalogue; export `.md` à la demande | Fournit une fiche à chaque élément sans créer un fichier Hoodik additionnel pour chacun. |
| Chemin réseau externe | VPN/dVPN du système client; pas de relai applicatif Hoodik | Le fournisseur voit toujours le titre demandé; l’adresse IP présentée est celle du nœud VPN. |
| Règles de collection | Source NFO/ID externe confirmée ou choix manuel | Évite les fausses sagas; une simple répétition de réalisateur reste une statistique. |
| Audio | Métadonnées avant lecteur complet | Permet de valider la taxonomie et les albums avant d’engager playlist, arrière-plan et reprise. |
| Catalogue partagé | Index privé par compte; pas de fusion du catalogue du propriétaire | Plus simple et plus sûr, mais le partage des annotations sera à concevoir ultérieurement si souhaité. |
| Dossier existant | Utiliser l’arbre Hoodik, sans imposer une structure importée Jellyfin | S’intègre à Hoodik; la normalisation saisons/sagas dépend des tags, d’un NFO ou de corrections utilisateur. |

## 10. Première démonstration cible

Le premier incrément jugé devrait fonctionner sur un dossier de test contenant : un film avec vignette et crédits, un film sans métadonnées, deux sous-dossiers, quelques images, un morceau audio, un PDF et un document Markdown.

La démonstration doit montrer :

1. La même arborescence dans le navigateur Hoodik actuel.
2. Le passage à la grille Media Center avec badges distincts : `FILM`, `VIDÉO · 1080p`, `IMAGE`, `AUDIO`, `DOCUMENT`.
3. La section sous les enfants avec compteurs et tags fréquents, marquée partielle pendant le scan puis complète.
4. Une fiche « Tarantino » qui dit « réalisateur le plus fréquent » uniquement si les crédits enfants l’étayent, et ne l’appelle « saga » que si cette collection a été confirmée.
5. Une vérification réseau montrant que les requêtes vers Hoodik ne contiennent pas le texte de ces tags; le catalogue et les vignettes stockés sur le serveur restent chiffrés.
6. Une fiche Markdown ouverte depuis un film, un dossier, une image et un document; modification d’une note puis mise à jour d’une métadonnée API sans perte de la note.
7. Un enrichissement avec VPN actif, puis un essai alors que le VPN est indisponible : la requête réussit via le tunnel dans le premier cas et reste en attente sans route directe dans le second.

## 11. Carte de code de départ

- Navigateur : `hoodik/web/src/views/files/IndexView.vue`, `hoodik/web/src/views/files/index-view/TableFiles.vue`, `hoodik/web/src/layouts/LayoutFileBrowser.vue`.
- Fichiers et vignettes : `hoodik/web/types/file.ts`, `hoodik/web/src/components/files/FileThumbnail.vue`, `hoodik/web/services/storage/upload/thumbnail.ts`, `hoodik/web/services/storage/meta.ts`.
- Aperçus : `hoodik/web/services/preview/`, `hoodik/web/src/components/preview/`, `hoodik/web/src/views/files/file-view/FileView.vue`.
- Client de stockage et de navigation : `hoodik/web/services/storage/index.ts`.
- Prototype local Media Center : `hoodik/web/services/media/` contient classification/synthèse MIME, modèle et fusion de catalogue, candidats issus des noms et parseur NFO; `hoodik/web/src/views/files/index-view/MediaGrid.vue` porte la vue grille. Les parseurs Dart de suggestions sont dans `hoodik-client/lib/features/media/filename_suggestions.dart` et `nfo_suggestions.dart`; la classification MIME et son filtre temporaire se trouvent dans `media_classification.dart` et `media_filter_provider.dart`, raccordés à `FilesList`.
- Les parseurs Web et Dart consomment des noms ou contenus XML fournis par leur appelant. Ils ne lisent pas de fichier et ne sont raccordés ni au flux d’upload, ni à l’interface de suggestions, ni à un stockage de catalogue.
- Contrat serveur actuel : `hoodik/storage/src/routes/index.rs`, `hoodik/storage/src/routes/metadata.rs`, `hoodik/storage/src/routes/thumbnail.rs`, `hoodik/storage/src/data/app_file.rs`, `hoodik/storage/src/data/query.rs`.

Ces fichiers sont des points d’entrée de l’audit; toute implémentation devra se synchroniser avec les changements amont et éviter de modifier le serveur lorsqu’un fichier chiffré Hoodik et le client suffisent.

## 12. Apports analysés du projet Universal Media Center

Les documents de Universal Media Center (UMC) sont une source d’expérience et d’idées, pas une spécification à copier. Ils décrivent plusieurs couches différentes : comportement du pipeline vidéo présenté comme existant, audits de défauts observés, architecture cible beaucoup plus large et notes de développement très détaillées. Les performances et résultats annoncés dans ces documents n’ont pas été revérifiés dans ce dépôt; ils servent ici de pistes à reproduire ou à écarter après validation.

### 12.1 Pipeline d’identification en cascade, adapté au chiffrement Hoodik

UMC apporte une bonne idée de séquencement : commencer par les indices locaux fiables et ne solliciter le réseau qu’en dernier recours. À adapter à une application E2EE où l’API Hoodik ne peut pas lire le contenu :

1. **Découverte Hoodik** : parcourir les éléments accessibles et conserver leur identifiant Hoodik, leur parent, leur version et leurs propriétés structurelles. Traiter les déplacements comme une mise à jour de relation, pas comme un nouveau média.
2. **Lecture locale consentie** : quand le client a accès au contenu déchiffré, lire le format, les propriétés intégrées, les chapitres, les dimensions, les pistes et les tags. Pour les formats ou capacités non disponibles dans le navigateur, afficher « analyse technique indisponible sur cet appareil »; ne pas envoyer le contenu au serveur pour contourner cette limite.
3. **Fichiers compagnons** : repérer les NFO, sous-titres, jaquettes et autres fichiers voisins en utilisant des règles d’association explicites. Présenter leur lien au fichier média comme une hypothèse confirmable; ne pas les fusionner ou les supprimer.
4. **Nom et contexte de dossier** : analyser les noms, motifs saison/épisode, années et dossiers comme indices de secours. Conserver séparément le nom original et le titre proposé.
5. **API externes facultatives** : interroger un fournisseur seulement après consentement, selon les règles de la phase 8 (client, tunnel VPN/dVPN, aucun repli direct si VPN obligatoire).
6. **Résolution et confirmation** : attribuer à chaque champ sa source et son niveau de confiance. Demander une confirmation pour plusieurs correspondances plausibles ou une réorganisation de la hiérarchie.

Ce flux devient une file de tâches reprenable et annulable. L’interface montre les étapes « à analyser », « analyse locale », « à confirmer », « enrichissement en attente », « terminé » et « erreur réessayable ». Une panne d’API ou un format inconnu ne bloque jamais l’accès au fichier.

### 12.2 Modèle de données : idées UMC à adapter au maître

Les schémas UMC montrent l’intérêt de séparer la fiche principale, les valeurs répétables (personnes, genres, langues, studios) et les propriétés techniques. Les noms de champs, listes multi-valeurs et extensions sont des options de conception, pas un format approuvé pour Hoodik. Le format de base de `catalog.index.json` reste celui de la spécification maître. Une extension Media Center chiffrée ne pourra être persistée qu’après vérification de sa compatibilité avec les lecteurs v1 stricts et décision de version/migration.

Si cette extension est acceptée, elle pourra conserver les champs inconnus issus de NFO ou d’autres sources avec limites et provenance. Il ne faut pas créer un tag affiché pour chaque balise XML arbitraire : certains champs sont techniques, redondants ou dangereux à afficher. L’utilisateur peut choisir ceux qui deviennent visibles ou recherchables. Garder les originaux, les valeurs normalisées et les traductions séparés évite d’écraser un titre français par un titre original ou de perdre une valeur source.

### 12.3 Hiérarchies et collections sans faux regroupements

La distinction UMC entre fichier, épisode, série, saison, collection et univers est utile pour la navigation. Dans Hoodik, elle constitue une proposition d’indexation qui ne peut être persistée qu’après l’approbation compatible du modèle de catalogue. Si elle est retenue, elle sera superposée à l’arborescence réelle, sans déplacer ni renommer les fichiers. Séparer explicitement :

- **Arborescence physique Hoodik** : relations réelles parent/enfant et navigation habituelle.
- **Regroupement éditorial** : saga, série, album, auteur/réalisateur, univers ou collection thématique, avec source et décision de l’utilisateur.
- **Résumé calculé du dossier** : statistiques d’enfants, tags fréquents et personnes dominantes; ce résumé ne crée pas implicitement une saga.

Les signaux forts pour une saga sont un identifiant externe explicite confirmé, une balise de collection dans un NFO, ou un choix utilisateur. Les similarités de titre, dossiers nommés « intégrale », et répétitions de réalisateur/artiste ne génèrent que des propositions. La normalisation Unicode, accents, ponctuation, chiffres romains et titres alternatifs aide à trouver les candidats, mais une correspondance partielle ne suffit pas à fusionner deux collections. L’ordre par date de sortie ne prouve pas l’appartenance. Les cas « univers partagé » (par exemple deux sagas reliées) sont des liens distincts, pas une fusion de leurs enfants.

### 12.4 Qualité des données et écran de résolution

Les audits UMC insistent sur des défauts concrets : années confondues avec numéros d’épisode, résolutions interprétées comme épisodes, titre local remplacé par titre original, mauvais parent de série, faux badge de qualité Scope. Hoodik peut éviter ces erreurs avec des garde-fous génériques :

- un type `film` ne reçoit jamais les badges saison/épisode;
- dimensions et codec viennent de l’inspection technique locale, pas d’une API de synopsis;
- le nom de fichier n’écrase jamais le titre confirmé;
- type média et parent sont validés ensemble (un épisode ne devient pas film uniquement à cause du dossier);
- les champs importés sont fusionnés par champ et provenance : les notes manuelles et confirmations gagnent sur une suggestion plus faible;
- les résultats incertains arrivent dans une vue « À vérifier » avec comparaison côte à côte, sources, score explicable et actions « accepter », « choisir une autre fiche », « ignorer » et « corriger ».

Ne pas reprendre comme garanties les seuils et scores spécifiques UMC (seuils de similarité, bonus de priorité, durées d’exécution, couverture de formats) sans les mesurer sur des exemples Hoodik. Le hash complet d’un fichier volumineux peut aussi révéler une identité connue et coûter du temps; toute empreinte doit être locale, explicitement justifiée et optionnelle, sans être envoyée à une API sans consentement.

### 12.5 Indexation progressive, cache privé et mode hors ligne

À retenir de l’architecture cache UMC : rendre la liste Hoodik immédiatement, effectuer l’analyse en arrière-plan, invalider seulement les éléments changés et permettre une reprise après interruption. Pour Hoodik, les fiches et index locaux doivent être chiffrés au repos avec les clés déjà disponibles côté client; ne pas stocker les titres ou tags en clair dans `localStorage`, CacheStorage, Service Worker, journaux ou télémétrie. Une copie hors ligne reste liée au compte et est purgée à la déconnexion/verrouillage selon la politique de session. Les fichiers vidéo complets ne sont pas téléchargés en cache implicitement.

Le cache des fiches, résumés, vignettes et résultats externes doit être versionné et invalidé par ID/version Hoodik, version de schéma, langue et fournisseur. Un cache chiffré par compte empêche qu’un appareil partagé révèle les tags d’un autre compte. En absence de réseau, navigation et recherche locale fonctionnent sur les données déjà déchiffrées et disponibles; les appels externes restent en file d’attente.

### 12.6 Droits, partages et vues adaptées aux profils

Les notes UMC sur RBAC/ABAC et les conteneurs parentaux sont pertinentes pour les profils familiaux, mais Hoodik ne doit pas introduire des règles fondées sur des chemins de serveur ou un filtrage SQL sur des métadonnées en clair. Le plan devra définir séparément : capacités de compte (voir, télécharger, éditer les fiches, exporter), annotations privées ou partagées, et filtres de profil comme l’âge ou les tags sensibles. Un parent de saga/série ne doit jamais exposer par son résumé ou son cache un enfant auquel le compte n’a pas accès. Les résultats, compteurs, rails, suggestions et recherches doivent appliquer les mêmes droits que l’ouverture directe.

La portée des métadonnées est explicite : **privée au compte** par défaut; partageable seulement par consentement et avec la clé/permission appropriée. Les notes UMC de « zéro fuite » inspirent une matrice de vérification, mais leur modèle serveur ne se transpose pas tel quel au stockage E2EE.

### 12.7 Idées à garder pour une phase ultérieure

Les fonctions lecteur avancé, profils TV, pistes audio/sous-titres sélectionnables, reprise de lecture, transcodage, Cast, IPTV, EPG, Watch Party, réseau social, recommandations communautaires, moteur géospatial, administration universelle et UI configurable sont présentes dans les documents UMC ou son white paper. Elles sont hors du premier périmètre Media Center Hoodik. Le lecteur existant peut recevoir plus tard les informations techniques détectées; Cast/transcodage et services sociaux exigeraient une étude dédiée des clés E2EE, permissions de partage, compatibilité appareils et exposition du contenu. Aucun proxy d’images ou de métadonnées par le VPS Hoodik ne sera ajouté simplement pour contourner CORS si cela transmet des titres en clair.

Les conseils UX transférables sont une hiérarchie visuelle immédiate, des badges courts près de l’image, des informations secondaires regroupées dans les détails, des actions contextuelles près du champ modifié et une saisie progressive. Ils complètent l’interface Hoodik existante plutôt que d’imposer une nouvelle charte (glassmorphisme, rayons ou palette UMC). Conserver le mode tableau, l’accessibilité clavier et lecteur d’écran, les commandes tactiles et l’affichage adaptatif; limiter le nombre de badges visibles puis ouvrir le détail pour la provenance complète.

### 12.8 Table de transfert des idées

| Apport des documents UMC | Décision proposée pour Hoodik | Où l’intégrer |
|---|---|---|
| Cascade NFO/conteneur/nom/contexte/API | Reprendre le séquencement, exécuter l’analyse sur le client déchiffrant | Phases 1, 2 et 8 |
| Champs EAV riches et tags multi-valeurs | Reprendre la taxonomie souple; schéma typé et extensions chiffrées plutôt que base serveur lisible | Phase 1 |
| Résolution de séries/sagas et réparation de graphe | Ajouter des relations éditoriales distinctes; propositions réversibles, sans fusion floue automatique | Phases 2 et 3 |
| Score de confiance et éléments à vérifier | Ajouter une file locale d’arbitrage avec source et raison du score | Phases 2 et 4 |
| Scanner progressif et reprise | Ajouter tâches annulables/reprenables et statuts par élément | Phases 2 et 3 |
| Cache client hors ligne | Reprendre cache hiérarchique, chiffré, isolé par compte et purgé selon session | Phases 3 et 4 |
| Contrôle d’accès sur les conteneurs | Appliquer les permissions aux résumés, agrégats, recherches et enfants | Audit sécurité avant phase 4 |
| UX en cartes, tags compacts et formulaires progressifs | Réutiliser les principes dans l’interface Hoodik en préservant ses composants et modes d’accès | Phase 4 |
| Lecteur, Cast, IPTV, social, UI universelle | Reporter; ne pas élargir le lot Media Center initial | Étude ultérieure |

### 12.9 Documents de référence consultés

- [Documentation du pipeline de métadonnées vidéo](documentation_metadonnees_video.md) et [rattachement automatique aux sagas](documentation_tri_automatique_sagas.md), conservés ici comme références importées d’un autre projet.
- Les autres documents de Universal Media Stack consultés appartiennent à un dépôt externe non inclus ici; ils ne constituent ni des références navigables ni des instructions de développement pour Hoodik.

Les éléments provenant de `mémoire_actions_AI_dev.md`, `bonne_pratique.md` et `mauvaise_pratique.md` décrivent le dépôt UMC et son environnement d’exécution; leurs commandes, chemins, technologies, prétentions de validation et règles adressées aux agents ne sont pas des instructions à appliquer à Hoodik. Seuls les principes transférables retenus ci-dessus alimentent le présent plan.
