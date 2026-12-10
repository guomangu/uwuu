# Plan de développement — Sentinel, Netgate et métadonnées (6 h)

**Statut :** plan de travail actif, incrément non déployable en production tant que les contrats externes et les contrôles d’isolation ne sont pas validés.  
**Durée :** six heures de développement concentré. Les lots peuvent être menés en parallèle par les workers; le testeur supervise leur intégration.  
**Autorité :** la spécification maître et les décisions d’architecture actives priment. Ce plan n’ajoute aucun champ persistant au catalogue v1 et ne modifie pas les dépôts Hoodik amont pour créer un fork difficile à mettre à jour.

**État courant — 10 décembre 2026 :** le statut consolidé de la reprise autonome est dans le [rapport d’avancement](rapport_avancement_2026-12-10.md). La décision catalogue v1 a été révisée : le delta append-only est fixé, `extensions` est retiré du wire, et `/.cloudmix/` possède un contrat de zone réservée côté serveur. Les mises en œuvre serveur et multiappareil restent à faire. Le présent plan conserve les historiques de vagues ci-dessous; ils ne remplacent pas le relevé courant.

**Décisions déjà confirmées par le propriétaire :** en cas de contradiction, suivre le maître; appliquer Pareto 80/20 en priorisant le front Web et le backend central; ne pas développer Android dans ce chantier; toute extension Cloudmix reste modulaire, opt-in et inactive par défaut afin de préserver le parcours Hoodik. Ces éléments ne sont pas des questions ouvertes. Les points ci-dessous ne demandent un arbitrage que s’ils impliquent un nouveau choix produit irréductible.

## Objectif du lot

Appliquer la loi de Pareto : concentrer l’effort sur l’interface Web et le backend qui portent les usages principaux; ne pas développer Android dans ce lot. Préparer les intégrations Netgate/Sentinel et métadonnées comme modules secondaires, remplaçables et désactivés tant qu’ils ne sont pas explicitement activés. Préserver Hoodik amont en gardant les adaptations derrière ses points d’extension et sans changer ses contrats centraux.

## Découpage des six heures

| Temps | Lot | Livrable attendu | Critère de sortie |
|---|---|---|---|
| 00:00–00:30 | Audit et contrat | Vérification des contrats maître, de l’état Hoodik, des points d’extension Web et de l’inventaire; fixation des défauts optionnels. | Aucun champ maître ambigu choisi en silence; changements amont préexistants identifiés; aucune fonction nouvelle activée par défaut. |
| 00:30–01:45 | Backend Netgate | Module Go versionné, API HTTP versionnée, `EgressDriver` et driver simulé fail-closed. | Service absent du démarrage Hoodik par défaut, loopback seulement, validations bornées; aucune connexion Sentinel ni sortie réseau. |
| 01:45–03:00 | Système de métadonnées Web | Pipeline local nom/NFO sans I/O, contrat `MetadataProvider`, recherche/détails TMDb côté navigateur, suggestions attribuées; préparer le flux de confirmation de l’interface. | Opt-in lié au titre, réponse bornée, credential runtime non compilé, route protégée exigée, aucune écriture tant que le stockage et le dossier réservé ne sont pas vérifiés. |
| 03:00–04:15 | Vue Web par saga | Projection alternative par collection confirmée, séries/saisons/épisodes ordonnés depuis des hints confirmés, et éléments non rattachés; composant Web autonome. | Vue additive masquée par défaut; aucun rapprochement flou, aucune saison déduite d’un champ non sourcé, aucune mutation de l’arbre Hoodik. |
| 04:15–05:00 | Couture Hoodik | Vérifier les points d’intégration services/routes/composants Web, permissions, traductions, activation par configuration et repli Drive standard. | Le chemin normal Hoodik continue si les modules Cloudmix sont désactivés ou indisponibles. |
| 05:00–06:00 | Test et supervision | Revue croisée par un testeur, validations ciblées, contrôle des diff et mise à jour des docs. | Les tests ciblés passent; les limites et choix à trancher sont documentés. Android ne reçoit aucun changement dans ce lot. |

## Règles d’intégration

### Compatibilité avec les mises à jour Hoodik

- Garder les adaptations dans les modules Media Center dédiés, les nouveaux composants et les points d’extension existants; éviter de modifier les contrats réseau, le chiffrement, les transferts ou le cœur Hoodik sans nécessité démontrée.
- Fournir des adaptateurs autour des services Hoodik au lieu de copier leurs implémentations. Toute modification d’un fichier amont doit être minimale, documentée, accompagnée d’un point d’ancrage amont (fonction/composant) et d’un contrôle de rebase.
- Toute fonction Cloudmix nouvelle doit être facultative et désactivée par défaut. Le parcours Hoodik normal doit fonctionner sans Netgate, TMDb, catalogue Cloudmix ou vue saga; l’absence d’un module complémentaire ne doit pas dégrader le Drive.
- Préférer un module d’interface séparé ou un onglet/panneau masqué par feature flag; ne pas remplacer l’écran ou le workflow standard Hoodik.
- Utiliser des interfaces stables (`MetadataProvider`, `MetadataExtractor`, `EgressDriver`) et des types de sortie propres au domaine; les versions TMDb, Sentinel et sing-box restent dans les adaptateurs, pas dans les composants d’interface.
- Conserver strictement le wire format `catalog.index.json` v1 du maître. `extensions` est retiré du wire; saga/collection/provenance ne sont pas persistées, et seules les valeurs explicitement confirmées dans les champs v1 peuvent l’être après livraison du stockage sûr.
- Ne pas réutiliser les anciens documents décrivant l’indexeur d’un autre projet comme contrats Hoodik; ils ne sont que des références conceptuelles.

### Sentinel et CloudMix Netgate

- L’incrément peut construire l’API, le modèle de statut et le `MockEgressDriver`. Le driver Sentinel réel reste séparé jusqu’à validation de l’artefact v5, du protocole de contrôle, du SOCKS, de la segmentation Podman/SELinux et du kill-switch en panne.
- La politique par défaut est `closed`: aucune sortie client si le driver, le proxy ou la configuration est absent, invalide ou en transition.
- Ne pas mettre de wallet, seed, clé VPN, profil d’ami ni secret dans le dépôt, les logs, les tests, la configuration sing-box versionnée ou les réponses API.
- L’API admin reste liée à loopback en développement. Le futur déploiement derrière Caddy doit appliquer les deux contrôles du maître (réseau/IP autorisé et authentification forte); ne pas exposer l’API Sentinel ni le SOCKS à l’hôte.
- Le canal de contrôle entre Netgate et Sentinel doit être une interface authentifiée à privilèges minimaux. Le choix socket Unix monté avec permissions dédiées est le candidat initial; un relais de commandes limité reste une alternative si les contraintes du pod l’exigent.

### Métadonnées, API et regroupement

- L’extraction reste locale au client et traite les données comme non fiables : limites de taille, profondeur, durée, annulation et erreurs explicites.
- TMDb est l’unique premier fournisseur considéré par le maître. Un appel doit être demandé explicitement par l’utilisateur; le nom/titre envoyé, l’adresse IP observée par TMDb et le fournisseur doivent être visibles avant activation durable.
- Les conditions officielles TMDb imposent son logo et la mention de non-endorsement; la FAQ indique que l’usage gratuit est non-commercial avec attribution et que l’usage commercial doit être discuté avec TMDb. Aucun panneau TMDb ne sera branché avant ajout du logo officiel et validation de la licence adaptée au produit.
- Références officielles utilisées pour l’adaptateur : [authentification application](https://developer.themoviedb.org/docs/authentication-application), [recherche et récupération de détails](https://developer.themoviedb.org/docs/search-and-query-for-details), [FAQ et attribution](https://developer.themoviedb.org/docs/faq).
- Aucun secret TMDb ne doit être compilé dans la PWA : toute valeur frontend distribuée est publique. Le premier adaptateur prend un credential injecté à l’exécution et le garde uniquement en mémoire; la configuration/gestion de clé à l’échelle du produit reste à décider.
- Aucun appel réseau ne doit être déclenché par le montage d’un composant, l’ouverture d’un dossier ou l’upload; seul un geste explicite depuis une surface Web activée peut lancer l’enrichissement.
- Le résultat externe est une suggestion candidate avec source, identifiant externe et date; il ne remplace ni titre, ni tags, ni données locales avant confirmation.
- Une saga est un rattachement éditorial, pas une ressemblance de nom/genre/acteur. Le regroupement demande un ID de collection confirmé ou un resolver explicite. À défaut, l’élément reste dans « Sans rattachement confirmé ».
- Les épisodes/saisons ne sont groupés que si le resolver retourne des coordonnées explicitement confirmées. La projection ne fait pas confiance à des valeurs de base susceptibles d’avoir été copiées depuis une suggestion NFO non confirmée.
- L’ordre à l’intérieur d’une collection nécessite une règle explicite (ordre de sortie ou ordre utilisateur); l’année et le champ d’ordre ne figurent pas dans le catalogue maître actuel.

## Choix retenus provisoirement dans ce lot

1. **Sentinel Hub V2Ray/SOCKS5** demeure le contrat cible du maître; Solana, un autre réseau et les autres drivers sont hors lot.
2. **Go** est retenu pour le nouveau service Netgate car Sentinel CLI/SDK est en Go. L’API métier reste découplée du transport et du driver pour permettre un changement ultérieur.
3. **TMDb** est le seul adaptateur externe de première étape, appelé directement par le client; pas de proxy serveur qui verrait les titres.
4. **Pas de persistance catalogue** pendant ce lot; toutes les nouvelles collections/provenances restent projections locales ou suggestions.
5. **Front Web en premier** : l’interface Cloudmix s’ajoute à Hoodik sans remplacer ses surfaces ni son workflow de fichiers.
6. **Aucune évolution Android** dans ce lot; toute future intégration Android sera décidée séparément.
7. **Désactivé par défaut** : Netgate ne démarre pas avec Hoodik; le provider TMDb est off et exige un consentement par requête; la vue saga n’est pas présentée tant que le flux UI et le catalogue ne sont pas approuvés.

## Décisions que le propriétaire peut corriger

| Sujet | Valeur de départ | Alternatives et impact |
|---|---|---|
| Paiement/session Sentinel | Hub/Cosmos, Sentinel v5, sortie V2Ray/SOCKS5 conformément au maître | Changer vers WireGuard ou x402/USDC nécessite audit d’artefacts, de wallet, de coûts et du confinement; cela ne doit pas être mélangé au driver initial. |
| Canal de contrôle privé | Socket Unix avec permissions et commandes allowlistées | Relais local dans le pod ou sidecar dédié; un port TCP privé simplifie parfois les conteneurs mais agrandit la surface réseau. |
| Authentification UI Netgate | Pas de branchement UI tant que l’authentification n’est pas validée; API locale désactivée avec le module | API backend réservée à l’admin, derrière double garde réseau + identité; choisir Passkey/JWT dédié ou mTLS; ne pas utiliser une simple clé partagée dans le navigateur. |
| Clé TMDb | Saisie/configuration runtime, mémoire uniquement, opt-in par requête | Configuration personnelle par utilisateur ou gestionnaire de secrets local. Une clé de service distribuée dans la PWA serait publiquement récupérable. |
| Fournisseurs | TMDb uniquement pour commencer | Ajouter TVDB, OMDb ou Wikipedia demande décision, licences, champs, politique réseau et interface fournisseur supplémentaires. |
| Groupement saga | ID TMDb de collection confirmé; noms identiques seulement pour afficher, jamais pour fusionner | Confirmation manuelle d’un ID local indépendant; ou extension persistante catalogue v2 après plan de migration interclients. |
| Ordre des œuvres | Ordre fourni par le fournisseur lorsque confirmé; sinon ordre stable par année confirmée puis titre/ID | Choisir ordre narratif (donnée externe) ou ordre manuel (requiert stockage et synchronisation). Ne jamais déduire une année ou des coordonnées d’épisode non confirmées. |
| Confirmation | Toujours nécessaire pour une correspondance externe ambiguë | Auto-confirmation possible au-dessus d’un seuil seulement après politique produit explicite et tests de faux positifs. |
| Métadonnées TMDb | Adapter optionnel propose année, genres, poster, backdrop et collection sous forme de suggestions non confirmées | Le maître décrit surtout poster/synopsis; limiter l’adaptateur à ces deux champs tant qu’on ne confirme pas que ces détails supplémentaires doivent devenir visibles, ou mettre à jour le maître avant toute persistance. |
| Route TMDb | Requête bloquée sans confirmation runtime d’une route protégée; aucun repli direct | Autoriser une route directe implique de réviser le maître et d’avertir clairement l’utilisateur que TMDb voit son IP. |
| Activation des extensions | Toutes les surfaces ajoutées restent non branchées ou masquées tant qu’un feature flag explicite n’est pas activé | Activer une vue par défaut accélère l’adoption, mais exige une validation d’intégration et une bascule de retour vers le Drive Hoodik. |

## Hors périmètre et jalons bloqués

- Déploiement d’un tunnel Sentinel réel, opérations de wallet/paiement, connexions d’amis et test d’IP publique.
- Publication du port netgate, intégration complète au tableau admin, provisioning Quadlet en production.
- Persistance dans `/.cloudmix/`, ajout de clés au catalogue v1, synchronisation des confirmations, deltas ou migration v2.
- Extraction de tous les conteneurs vidéo/audio, génération complète de miniatures et couverture exhaustive des formats.
- Enrichissement TMDb tant que l’utilisateur n’a pas activé l’appel et fourni une configuration d’accès; aucun titre ne doit partir automatiquement.
- Validation bout en bout avec serveur Hoodik déployé et vrai fournisseur Sentinel.
- Une page d’admin Netgate exposée au compte utilisateur; l’API n’a pas encore son contrat d’authentification produit et ne doit pas être appelée directement depuis le navigateur.

## Validation de fin de lot

- Lancer les tests ciblés demandés par l’orchestration; valider en particulier l’état fermé, les limites d’entrées, l’absence de secret/log privé et le comportement de la vue sans métadonnées confirmées.
- Exécuter `git diff --check` dans chacun des dépôts Git modifiés et relever les modifications préexistantes sans les écraser.
- Noter chaque test réellement exécuté et son résultat; distinguer les tests unitaires locaux des validations réseau/production non effectuées.
- Mettre à jour ce document avec les livrables réellement présents et les écarts au plan; ne pas annoncer un driver Sentinel ou un appel TMDb opérationnel si seul le contrat ou le mock existe.

## État des premiers livrables

- Backend : `cloudmix-netgate` contient l’API Go locale et un mock inerte; il ne démarre pas avec Hoodik, ne contacte pas Sentinel et garde l’egress fermé.
- Métadonnées : un pipeline local combine les suggestions nom/NFO avec leur provenance sans lire de fichier, appeler le réseau ou persister. Les adapters TMDb de recherche et de détails renvoient des suggestions temporaires non confirmées. Les réponses sont bornées en streaming, le consentement est associé au titre, et la configuration exige un indicateur runtime de route protégée. Aucune clé ni donnée ne sont persistées.
- Présentation : `buildSagaView` produit une projection déterministe par ID de collection confirmé, séries/saisons/épisodes et ordre chronologique lorsque l’appelant fournit année/coordonnées confirmées. `SagaLibrary.vue` est un composant Web autonome avec prop `enabled`; il n’est pas branché à la page Hoodik car aucun catalogue autorisé n’est encore fourni par celle-ci.
- Les champs de détails (`year`, `genres`, `poster`, `backdrop`, `belongs_to_collection`) restent des propositions temporaires. Leur persistance dans le catalogue maître v1 est interdite jusqu’à compatibilité/migration approuvée.

## Vérifications du lot en cours

- Tests Web ciblés providers TMDb recherche/détails, pipeline local, regroupement saga, composant optionnel et i18n : **35/35 réussis**.
- `yarn type-check` et ESLint ciblé passent. `go test ./...` et `go vet ./...` passent; lancer le binaire sans `CLOUDMIX_NETGATE_ENABLED=true` confirme qu’il s’arrête sans écouter.
- Aucun appel réseau réel à TMDb, tunnel Sentinel, déploiement Podman/Quadlet, UI d’administration ou écriture de catalogue n’a été exécuté.
- Le testeur a trouvé et fait corriger les plafonds de réponse TMDb, le consentement lié au titre, l’ordre non déterministe des libellés, les saisons inférées sans provenance et l’import du parseur NFO. La revue finale couvre ensuite le diff stabilisé.


## Continuation de développement — sécurité et extraction locale

La vue grille Hoodik est maintenant protégée par le flag de build `VITE_CLOUDMIX_MEDIA_VIEW_ENABLED=true`; sans celui-ci le navigateur force le mode liste standard même si une ancienne préférence a mémorisé la grille. TMDb, le groupage saga et Netgate gardent chacun leur opt-in séparé.

Le handler Netgate accepte un `AdminAuthorizer` injectable et refuse les routes admin par défaut (`401 admin_auth_required`) si aucun vérificateur n’est fourni. Le binaire local activé exige maintenant un Bearer token lu depuis un fichier secret et échoue fermé si ce fichier manque ou est invalide; les en-têtes de transfert fournis par le client ne constituent pas une identité. Les endpoints locaux `/healthz` et `/readyz` n’exigent pas d’authentification; `readyz` indique uniquement que le driver répond et maintient `egress_ready=false` avec le mock. Le serveur reste lié à loopback et n’active ni Sentinel réel ni tunnel. Les gardes réseau + authentification forte demandées par le maître restent obligatoires au déploiement. La validation Go de ces nouvelles routes est encore à effectuer.

Un extracteur MP4 Web lit les en-têtes ISO BMFF et la boîte `moov`, plafonnée à 2 Mio; il retourne des propositions `embedded` non confirmées pour durée et dimensions. L’intégration UI est livrée et ne s’exécute qu’après clic depuis les détails de la Médiathèque, flag `VITE_CLOUDMIX_MEDIA_VIEW_ENABLED` activé et fichier MP4 terminé/déchiffrable. Les plages sont lues par chunks Hoodik et déchiffrées en mémoire; au plus deux chunks de 4 Mio restent en cache. L’analyse ignore `mdat`, n’infère aucun codec, n’appelle aucun service tiers et n’écrit aucune donnée. À la fermeture, désactivation ou remplacement du fichier, les lectures suivantes sont arrêtées et les résultats ignorés; un chunk déjà demandé peut terminer son transfert/déchiffrement car le lecteur Hoodik ne coupe pas un chunk en cours. Les dimensions peuvent inclure une rotation de piste. Aucun branchement à l’upload ou au catalogue synchronisé n’est autorisé par cet incrément.

L’inspection NFO Web est également raccordée aux détails de la Médiathèque derrière le même flag et la même garde de mode; elle ne lit qu’un frère direct au nom de base exactement identique et bloque les correspondances multiples. L’utilisateur déclenche explicitement la lecture. Le lecteur refuse les fichiers de plus de 1 Mio avant I/O, valide la longueur des chunks et décode l’UTF‑8 strictement avant d’appeler le parseur NFO local déjà borné (DTD/ENTITY interdits). L’API Hoodik peut toutefois matérialiser temporairement un chunk déchiffré complet de 4 Mio; aucun cache plaintext n’est retenu par le lecteur NFO. Les candidats `nfo` restent non confirmés et en mémoire; aucune confirmation, requête tierce, persistance, upload ou évolution du catalogue v1 n’est effectuée. Fermeture, désactivation ou changement de fichier/version annule le travail restant et empêche l’affichage d’un résultat périmé.

Les conteneurs WebM (`video/webm`, `.webm`) et Matroska (`video/x-matroska`, `.mkv`) sont aussi inspectables à la demande depuis les détails de la Médiathèque activée. Le lecteur EBML partagé demande au plus un préfixe de 2 Mio, ignore les éléments inconnus uniquement si leur taille est valide, et s’arrête avant tout Cluster. Matroska exige `DocType="matroska"` et accepte la valeur effective `DocTypeReadVersion=1` (explicite ou valeur par défaut); un `DocTypeVersion` supérieur est permis tant que la version de lecture reste compatible. Seules durée et dimensions de piste vidéo deviennent des suggestions `embedded` non confirmées en mémoire. Aucun codec, fichier audio-only, upload, persistance, appel tiers ou écriture de catalogue n’est ajouté; fermeture, désactivation ou changement de fichier/version annule le travail restant et écarte les résultats périmés.

Ces incréments complètent l’objectif de modularité sans activer de nouvelle surface. La revue indépendante finale a passé les tests Web ciblés (12 fichiers, 68 tests), `yarn type-check`, ESLint ciblé, `go test ./...` et `go vet ./...`. Deux tests dédiés vérifient également que le flag média absent ignore une préférence locale `media` antérieure. `git diff --check` est propre dans les deux dépôts Hoodik. Aucune connexion TMDb, Sentinel, API distante ou déploiement n’a été exécuté.

## Continuation de développement — installation et cycle local Fedora

Le workspace dispose maintenant d’un contrat local `install.sh` → `start.sh` → `stop.sh`. Le clone Git déclare explicitement ses deux sous-modules; l’installation prépare les outils Fedora, résout Rust/Web/Go/Flutter, génère les dépendances WASM/éditeur Web et conserve les `.env`. Elle refuse les lockfiles modifiés, vérifie le scope cgroup avant DNF et impose les limites CPU/RAM/swap/tâches, en masquant le GPU et en fermant l’accès aux devices si le gestionnaire le permet. Android reste hors profil serveur/local.

Le profil `start.sh` lance uniquement Hoodik et Vite sur loopback, applique les mêmes plafonds, redémarre les unités appartenant à ce checkout et attend les points de contrôle API `/api/liveness`, `/api/readiness` ainsi que la page Web. L’option `--media` est injectée explicitement dans Vite sans exposer l’ensemble des variables `VITE_*`. `stop.sh` ne désactive ni ne supprime les services; il vise les noms locaux propres au checkout, les définitions Quadlet livrées sous `infra-fedora44/` et les unités exactement inscrites au manifeste. Il ne balaie pas globalement les unités Cloudmix du compte.

Les contrôles statiques, aides, simulation `install.sh --dry-run` et préflight cgroup passent. À la dernière mesure, `MemAvailable` était d’environ 1,9 Gio, sous le seuil de 2 Gio : aucune installation réelle, compilation, suite complète ni démarrage applicatif n’a donc été lancé dans cette continuation. Ces validations restent à effectuer une fois la mémoire libérée.

Le script `stop.sh` a été vérifié sur cette machine : aucune unité E2EE n’était chargée; il conserve installation, configuration et données. Son manifeste Quadlet accepte maintenant les unités appartenant explicitement au projet avec les préfixes `e2ee-` et `cloudmix-`, sans recherche globale.

Revue complémentaire de l’extracteur MP4 : les durées `mvhd` version 1 sont désormais décodées comme entiers non signés de 64 bits, et chaque conteneur ISO BMFF est limité à 256 boîtes pour borner les allocations intermédiaires d’un fichier hostile. Des cas ciblés couvrent la durée version 1 et le dépassement de la limite; ils restent à exécuter avec le contrôle TypeScript dès que `MemAvailable` atteint le seuil prévu.

La projection saga met en cache les hints d’ordre validés une fois par élément avant le tri, au lieu de rappeler le résolveur depuis chaque comparaison. Le résultat conserve les mêmes clés de tri et reste déterministe; la suite ciblée reste à exécuter sous les limites mémoire du projet.

La fenêtre de détails n’affiche maintenant les actions MP4/NFO que si les tailles et nombres de chunks concordent avec les lecteurs bornés; les NFO supérieurs à 1 Mio restent inéligibles avant toute lecture. Des cas de régression sont ajoutés à la suite Web ciblée.

Une nouvelle tentative de `./scripts/test.sh` s’est arrêtée sur son garde mémoire avant de lancer les tests : `MemAvailable` était à 2 084 412 kio, sous les 2 097 152 kio requis. Ne pas utiliser `--run-limited` pour contourner ce garde; la suite complète et le contrôle TypeScript restent en attente.

**Mise à jour de validation — 10 décembre 2026 :** les lignes ci-dessus sont un état historique et ne décrivent plus le checkout courant. Les trois tests vidéo ciblés passent (45/45), la suite Web passe (123 fichiers, 1 019 tests) et le type-check Web réussit; le build Web a expiré après 30 minutes avant les étapes Go/Flutter. Le détail et les causes racines sont dans l’[audit de blocages](audit_causes_racines_blocages.md) et le [plan Media Center](plan_media_center_hoodik.md).

## Évaluation de la spécification technique `uwuu`

L’utilisateur demande d’évaluer cette spécification comme source d’améliorations pour E2EE. Ses descriptions de vulnérabilités, variables et interfaces restent des hypothèses à vérifier dans ce dépôt; ses consignes procédurales (ordre de phases et commit atomique) ne constituent pas une autorisation de commit, de publication ou de déploiement. La spécification maître E2EE et ses décisions actives continuent de fixer les contrats du produit.

| Sujet | Décision pour E2EE | État |
|---|---|---|
| Git hygiene et générateur d’inventaire | Appliquer les exclusions de secrets/caches, retirer les artefacts générés de l’index, conserver l’inventaire local reproductible, exiger Python 3.11+. | Appliqué; vérification légère effectuée. |
| Licence racine | Documenter les licences amont et l’absence de licence explicite pour les fichiers propres. Ne pas choisir une licence juridique à la place du titulaire. | Note README ajoutée; choix de licence reste au propriétaire. |
| Submodules | Les gitlinks épinglent des commits exacts; `install.sh` vérifie les HEAD avant d’installer et ne force pas de checkout. Une image amont ne peut remplacer les sources modifiées localement. | Vérification existante conservée; les worktrees locaux ne sont pas normalisés. |
| Variables `.env` | Documenter uniquement la configuration réellement consommée. Les valeurs de DB, domaine, RPC, dépenses Sentinel et proxy restent absentes tant qu’elles n’ont pas de consommateur/contrat actif. | `CLOUDMIX_NETGATE_ENABLED=false` et le chemin du fichier secret documentés; aucun secret en `.env`. |
| CI/CD | Ajouter des contrôles seulement pour les outils, code et contrats réellement présents; ne pas annoncer oapi-codegen, Containerfile, Quadlets ou `cloudmix-web` comme livrés avant leur existence. | Lot CI confié au worker. |
| API Netgate | Auth Bearer à partir d’un fichier secret, écoute loopback, timeouts, corps borné existant, `/healthz`, `/readyz` et limitation des mutations sont des changements compatibles et testables sans tunnel réel. | En cours; OpenAPI et README synchronisés, suite Go à valider. |
| Génération OpenAPI | La génération par `oapi-codegen` ajoute une dépendance et peut modifier l’API sans apporter de valeur avant stabilisation des routes. Garder le contrat explicite et valider sa structure en CI. | Non retenu pour cette vague. |
| SQLite, réconciliation et driver Sentinel réel | Aucun stockage/session payé n’existe; le transport Sentinel, le contrôle du tunnel, le budget de wallet et le canal inter-conteneurs ne sont pas validés. | Différé; aucun achat, wallet, RPC ou tunnel activé. |
| Containerfile et Quadlets de production | Les digests d’images, volumes, secrets et limites doivent être sélectionnés et vérifiés; la topologie master n’est pas encore validée pour le sidecar distinct. | Différé; le mode Quadlet existant refuse sans profil mock-only vérifié. |
| Scripts d’orchestration | La demande antérieure du propriétaire exige `install.sh` qui prépare automatiquement les dépendances Fedora et un profil local localhost proche du VPS, plus `stop.sh` qui arrête les unités sans désinstaller. La proposition du document de réduire l’installation au provisionnement Quadlet contredirait cette demande. | Conserver le parcours local plafonné; consolider les wrappers seulement sans perdre l’installation reproductible ni activer la production. |
| Kill-switch nftables, SELinux, reverse proxy public | Les règles dépendent du namespace réel, du chemin du tunnel et des interfaces/prefixes Hoodik exacts. Un fichier de règles non exécuté ne prouverait pas l’absence de fuite. | Différé jusqu’à une topologie de test confinée et validable. |
| Sauvegarde/restore | Il n’existe pas encore de contrat de stockage PostgreSQL/S3 à sauvegarder; `restic` exige un secret de dépôt et une destination opérateur. | Différé jusqu’au déploiement autorisé et à la sélection du stockage. |
| `cloudmix-web` séparé et ingestion avant chiffrement | Le code produit est intégré au client Web Hoodik existant; aucun dépôt séparé n’a été fourni. Le modèle v1 sans `extensions` et le protocole delta maître sont fixés; stockage toujours bloqué par les contrôles d’accès et leur preuve. | Garder les fonctions optionnelles côté client existant; ne pas créer un second catalogue ou une application parallèle. |
| Streaming MSE/Service Worker | Le lecteur Hoodik utilise le pipeline MSE existant; aucun service worker parallèle ni endpoint Range n’est ajouté. | Le Blob fallback est borné à 32 Mio. Le lecteur accepte SIDX v0/v1 direct dans le premier chunk, demande les segments indexés à la position visée, recharge après éviction et sérialise append/remove. Sans SIDX, la lecture reste séquentielle; un seek avant peut charger au plus 8 chunks/32 Mio en une rafale, puis revient au bord bufferisé avec une notice; les seeks arrière hors fenêtre et dans un trou sont aussi limités. L’éviction `SourceBuffer` est temporelle (soft 180 s, rewind 30 s), pas une borne octets/RAM; le quota ne tente qu’une éviction sûre et une nouvelle append. Ces limites ne prouvent pas le critère maître RAM <150 Mio ni les dix seeks rapides sur navigateurs réels; aucune mesure Chromium/Firefox n’est disponible. Première suite complète : 1 011 tests passés, 8 échecs; les causes statiques (fixture v1, constante SIDX, retour séquentiel) ont été corrigées. La seconde suite a été arrêtée après plus de 66 minutes sans résumé; un essai ciblé a aussi été arrêté sans résultat. `scripts/test.sh` limite maintenant chaque étape complète à 30 min et le mode ciblé à 10 min. |
| Agenda/Contacts | Le propriétaire a déjà retenu SilentSuite pour ces modules et séparé Notes dans Hoodik. Le document joint ne remplace pas cette décision. | Ne pas implémenter dans Hoodik; maintenir l’ADR existant. |

La phase de validation complète a été interrompue à la demande de recentrer l’effort sur le développement fonctionnel. Résultats avant interruption : `976/976` tests Web et `yarn type-check` réussis; le build Vite n’a pas rendu de résultat avant arrêt. Aucune validation Go ou Flutter ne doit être déclarée réussie sur cette tentative.

## Résultats de la méga-vague multi-agents

Le testeur a coordonné quatre workers distincts : `worker_netgate`, `worker_ci`, `worker_scripts` et `worker_video_mse`. Leurs lots ont été intégrés sans commit ni push. Les validations observées sont : `git diff --check` racine et sous-modules, syntaxe Bash, syntaxe YAML OpenAPI/CI sans clés dupliquées et syntaxe Python de l’inventorieur passent. `install.sh --dry-run` passe sans préparer Flutter sur disque; le lot vidéo a passé 6/6 tests ciblés avant l’ajout de cinq cas supplémentaires pour tailles inconnues ou invalides. Ces cinq nouveaux cas n’ont pas été exécutés sous le seuil mémoire. Le `yarn type-check` vidéo a été rapporté avec code 0 en 109,45 secondes, mais son ordre exact par rapport aux derniers tests ajoutés n’est pas établi. Le workflow CI a été créé; le lint OpenAPI a signalé deux avertissements, à revoir dans ses logs lors de sa première exécution GitHub. `shellcheck`, `shfmt`, `go test` et les tests Flutter n’ont pas été exécutés localement. `MemAvailable` est resté inférieur à 2 Gio pendant la clôture; aucune suite lourde supplémentaire n’a été lancée.

## Leçon de suivi — commandes de validation longues

Le 9 décembre 2026, une seconde exécution de `./scripts/test.sh` est restée plus de 66 minutes dans Vitest sans résumé après ses premiers logs. Le processus était encore runnable, plafonné par son scope cgroup, sans OOM. Un run ciblé de trois fichiers a également été arrêté sans résumé. L’orchestrateur a confondu activité CPU et progrès vers un résultat, n’avait pas imposé de limite de temps aux commandes et a répété des mises à jour de statut similaires à intervalles rapprochés; c’était du bruit et non du progrès. Pour éviter la répétition : toute commande shell doit avoir une limite murale explicite; annoncer le lancement puis seulement les changements de phase, résultats, incidents ou décisions utiles; après silence prolongé, inspecter l’état réel une fois et appliquer le timeout, puis diagnostiquer ou pivoter. `scripts/test.sh` applique désormais 30 minutes par étape complète et 10 minutes aux fichiers ciblés; `--web-unit` conserve le précontrôle MemAvailable et le scope cgroup. Ne jamais utiliser `--run-limited` directement pour contourner le garde.
