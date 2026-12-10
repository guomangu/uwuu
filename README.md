# Cloudmix / Hoodik — workspace de développement

Ce dépôt initialise le workspace multi-projets décrit dans la spécification fournie. Le document joint est une entrée de conception, pas une commande à exécuter aveuglément : certaines affirmations doivent être vérifiées contre les dépôts et leurs versions actuelles.

## Hiérarchie documentaire

Pour ce workspace, la spécification maître définit le périmètre produit; les décisions d’architecture actives la précisent et priment sur les plans d’exécution antérieurs. Si une décision ou un plan contredit le maître, celui-ci prévaut. Cette règle couvre aussi les contrats nommés explicitement : chemins, fichiers, clés JSON, enums et responsabilités. Si le maître se contredit sur un même contrat, documenter les variantes et leurs emplacements, n’en choisir aucune localement et suspendre uniquement les travaux qui en dépendent. Une extension n’est utilisable qu’après approbation explicite et vérification de compatibilité; un plan ne peut pas l’ajouter seul ni remplacer le contrat maître par une structure parallèle. Avant tout développement, vérifier les liens et statuts des plans; corriger ou retirer tout document devenu trompeur plutôt que d’en faire une source de travail.

## Priorités de développement confirmées

Pour les incréments Web courants, appliquer Pareto 80/20 : prioriser le front Web et le serveur/backend central. Toute fonction Cloudmix ajoutée à Hoodik doit rester modulaire, désactivée par défaut et activable explicitement, avec retour intact au parcours Hoodik standard si le module est absent ou désactivé. Cette priorité n’exclut pas la feuille de route Android globale : la reprise autonome demandée inclut explicitement l’objectif Android/SAF, mais le classe hors du lot Web actuel. La compatibilité avec les mises à jour Hoodik prime sur la vitesse d’intégration : préférer les adaptateurs et points d’extension, minimiser et documenter toute modification amont. Ce cadrage est déjà confirmé par le propriétaire et ne doit pas être redemandé à chaque plan ou délégation.

## État initial

- `hoodik/` et `hoodik-client/` sont les dépôts amont officiels.
- `hoodik/` est épinglé sur le SHA attendu par `hoodik-client/HOODIK_REF`.
- `cloudmix-web/` et `infra-fedora44/` restent des espaces réservés; l'URL du projet Cloudmix Web existant n'était pas fournie. `cloudmix-netgate/` contient maintenant un socle Go facultatif, local et mocké; il n'est pas lancé par Hoodik et n'active aucun tunnel.
- `install.sh` installe les outils Fedora nécessaires, résout les dépendances Rust, Web, Go et Flutter/Dart, puis génère le WASM et le bundle de l’éditeur Web sous limites de ressources. Il conserve les sous-modules et `.env`, ne démarre aucun service et ne remplace jamais `start.sh`.
- `start.sh` démarre explicitement le profil local par défaut; il ne choisit jamais automatiquement des Quadlets. Le mode Quadlet refuse tant qu’un profil mock-only vérifiable n’existe pas. `stop.sh` arrête les unités locales E2EE et les Quadlets du projet reconnus sans les désactiver ni supprimer les données.

## Prérequis

Fedora ou distribution compatible Fedora, une session utilisateur systemd, au moins 2 Gio de mémoire disponible au lancement de l’installation, et une connexion réseau pour récupérer les dépendances. `install.sh` installe via DNF Git, Rust/Cargo (stable), Node.js 22+, Yarn 1.22.19, Go 1.24+, Flutter stable et les paquets natifs nécessaires; il résout aussi les dépendances Flutter/Dart. Si les versions fournies par Fedora sont trop anciennes, le script s’arrête avec la version requise. Android SDK/NDK et JDK ne sont pas inclus dans le profil serveur/local.

```bash
./install.sh
./start.sh --media
./start.sh status
./start.sh logs
./start.sh test
./stop.sh
```

Sur un VPS Fedora vierge, cloner le dépôt avec ses sous-modules puis installer : `git clone --recurse-submodules https://github.com/guomangu/uwuu.git && cd uwuu && ./install.sh`. `./install.sh` initialise un sous-module absent, mais ne change jamais la révision d’un sous-module déjà présent. Les `.env` du workspace et de `hoodik/` sont créés depuis leur exemple uniquement s’ils manquent; les valeurs existantes ne sont ni lues dans les logs ni remplacées. L’installation s’arrête avant DNF si les manifestes/lockfiles de dépendances ont des changements locaux, pour qu’aucun résolveur ne touche à ces modifications. Vérifie Fedora, le scope cgroup, la mémoire et les lockfiles sans installer avec `./install.sh --preflight`; simule les paquets et dépendances avec `./install.sh --dry-run`.

## Démarrer et vérifier E2EE

Le lancement local utilise les services de développement Hoodik et la PWA Web, tous deux liés à loopback. `./start.sh` et `./start.sh local` démarrent ce mode; ils ne détectent pas et ne démarrent pas automatiquement des Quadlets. Le script redémarre les unités pour appliquer les options, puis attend que l’API réponde à `/api/liveness` et `/api/readiness` ainsi que l’interface Web à `/`. Les URLs locales sont l’API `http://127.0.0.1:5443` et l’interface Web `http://127.0.0.1:5173`.

Pour afficher la Médiathèque, démarrez avec `./start.sh --media` ou `./start.sh local --media`. Cette option transmet uniquement `VITE_CLOUDMIX_MEDIA_VIEW_ENABLED=true` au serveur Web de développement. Sans option, le flag n’est pas activé. Parcours manuel : ouvrez l’interface Web, connectez-vous à votre compte Hoodik local, vérifiez l’ouverture d’un dossier en mode Fichiers, puis sélectionnez Médiathèque et contrôlez l’affichage des médias. Les actions de lecture de métadonnées restent déclenchées explicitement depuis les détails d’un fichier admissible.

Commandes disponibles :

```bash
./start.sh [--media]       # mode local sûr
./start.sh local [--media] # même mode, forme explicite
./start.sh status          # état des services locaux gérés
./start.sh logs            # journaux des services locaux gérés
./stop.sh                   # arrête les services locaux et Quadlets Cloudmix du projet
./start.sh stop             # même commande d’arrêt
./start.sh test             # tests Web/Go et analyse/tests Flutter
./start.sh quadlet          # commande séparée; refuse sans profil mock-only vérifié
```

Les services locaux sont placés dans une slice systemd dérivée du chemin de ce checkout (`e2ee-cloudmix-local-<sha256>.slice`); leurs noms d’unités portent le même identifiant. Chaque slice applique `CPUQuota=150%`, `MemoryHigh=1G`, `MemoryMax=1536M`, `MemorySwapMax=0` et `TasksMax=64`. `start.sh` vérifie les propriétés effectives des unités après prise en compte des drop-ins, puis confirme que leurs cgroups sont descendants de la slice vérifiée. Les tests s’exécutent dans un scope systemd de `app.slice` avec `CPUQuota=150%`, `MemoryHigh=1792M`, `MemoryMax=2G`, sans swap et `TasksMax=64`, sans dépendre d’un démarrage préalable des services. Ces limites de test ont été relevées après mesures de pression et un OOM-kill sous les plafonds précédents; le garde exige maintenant 3 Gio de `MemAvailable` afin de préserver au moins 1 Gio hors du plafond du scope. Le script vérifie les valeurs cgroup v2 avant d’exécuter un build ou une suite. `./scripts/test.sh --preflight` vérifie uniquement ce scope sans lancer de test lourd. Si systemd/cgroup v2 ou les propriétés ne sont pas disponibles, les commandes échouent sans exécution sans limites.

La concurrence est limitée à un job Cargo, un worker Vitest et un processus Go à la fois; Go utilise `-p 1`, Cargo `--jobs=1`, et Node reçoit un tas maximal de 1 280 Mio. Les variables de visibilité GPU CUDA, HIP, ROCm et `GPU_DEVICE_ORDINAL` sont vidées; `DevicePolicy=closed` est appliqué au scope si le gestionnaire le prend en charge. E2EE n’a pas besoin de GPU pour le développement local ni pour ces validations.

`./start.sh test` exécute la suite Web complète (`yarn test:unit --maxWorkers=1`, `yarn type-check`, `yarn build`), les tests Rust des crates `auth`, `storage` et `shares`, les validations Netgate (`go test -p 1 ./...`, `go vet -p 1 ./...`) et l’analyse/tests Flutter en concurrence 1. L’analyse Flutter échoue sur les diagnostics `warning` et `error`; les diagnostics `info` restent affichés mais ne sont pas bloquants (`--no-fatal-infos`) pour conserver le signal des erreurs sans faire échouer le contrôle sur les 306 avis de style hérités relevés au 10 décembre 2026. `./install.sh` doit être lancé une fois avant les tests; le script de test n’installe rien et indique explicitement les dépendances manquantes.

Pour reprendre une étape seule sous les mêmes contrôles de mémoire/cgroup : `./scripts/test.sh --web-unit <fichiers>`, `--web-type-check`, `--web-build`, `--web-build-unminified` (diagnostic seulement), `--go-test`, `--go-vet`, `--flutter-analyze`, `--flutter-test`, `--flutter-test-file <chemin>` ou `--rust-test <auth|storage|shares> [filtre]`. Les deux derniers modes de Flutter/Rust restent bornés et refusent les chemins ou paquets hors allowlist. `--help` décrit les délais; ne lance pas `--run-scoped` directement.

Le diagnostic incrémental du rendu Rollup est opt-in : `HOODIK_VITE_CHUNK_TIMING=1 ./scripts/test.sh --web-build-unminified`. Les lignes `heartbeat` donnent le temps de phase et le nombre de chunks terminés même si le rendu reste bloqué; les journaux n’incluent ni noms de fichiers ni sources.

`./stop.sh` arrête les unités API/Web dont le `WorkingDirectory` prouve qu’elles appartiennent à ce checkout, les Quadlets définis sous `infra-fedora44/` et les unités E2EE/Cloudmix exactes déclarées dans [`infra-fedora44/quadlet-units.list`](infra-fedora44/quadlet-units.list). Le manifeste reste vide tant que le dépôt ne fournit pas de profil Quadlet audité. Pour gérer une unité Quadlet du projet ajoutée localement, inscris son nom complet (`e2ee-…service` ou `cloudmix-…service`) dans ce manifeste; aucune unité n’est ciblée par simple recherche globale. Les anciennes unités statiques ne sont arrêtées que si leur `WorkingDirectory` correspond à ce checkout; `start.sh` refuse leur réutilisation et demande de les arrêter avant la migration vers les noms par checkout. Le script emploie `systemctl --user stop`, jamais `disable` ou `rm`; les fichiers, images, volumes, données et dépendances restent installés. Les slices sont laissées chargées, car leur arrêt pourrait toucher des unités d’un autre checkout. Aucun service de reverse proxy n’est créé; les ports applicatifs restent liés à loopback pour que le propriétaire configure son proxy.

Le mode Quadlet n’est pas prêt : aucun profil Quadlet local mock-only vérifiable n’est présent. `./start.sh quadlet` échoue donc sans démarrer de service. Il ne lance jamais un tunnel Sentinel réel et ne fournit aucun secret. Le mode local ne démarre pas de service Sentinel. Les scripts ne provisionnent pas de compte administrateur système. Pour le VPS, utiliser un compte Unix dédié non privilégié avec Podman rootless, SELinux enforcing et pare-feu explicite; cela ne remplace ni la séparation des réseaux ni la gestion des secrets.

## Arborescence

```text
hoodik/             serveur Rust amont et PWA Web intégrée, base du front/back
hoodik-client/      client Flutter/Rust amont (pas de développement Android dans ce lot)
cloudmix-web/       espace réservé d’adaptation PWA
cloudmix-netgate/   service Go isolé, facultatif, local et mocké; pas de tunnel réel
infra-fedora44/     Quadlets, proxy et déploiement reproductible
docs/               décisions et contrats vérifiés
```

## Guides de travail

- [Index des connaissances E2EE](docs/ai/INDEX.md) : hiérarchie des sources et consignes de reprise pour les agents.
- [Plan six heures — Sentinel, Netgate et métadonnées](docs/plan/plan_6h_sentinel_metadonnees.md) : lots, critères de sortie et choix ouverts.
- [Audit des causes racines et blocages](docs/plan/audit_causes_racines_blocages.md) : état des obstacles de validation, MSE/SIDX, catalogue et orchestration, avec preuves et ordre de résolution.
- [Bonnes pratiques et erreurs à éviter pour les agents autonomes](docs/agents/bonnes_pratiques_et_antipatterns.md) : contrats, sécurité, orchestration, tests et compatibilité amont.
- L’inventaire du workspace est généré localement (et ignoré par Git) par `make inventory` ou `python3 scripts/generate_workspace_inventory.py`; il exclut les fichiers secrets et caches.

## Frontière Agenda / Contacts / Tâches

Agenda, Contacts et Tâches sont délégués à SilentSuite (Etebase), conformément à la [spécification maître](docs/plan/sp_cification_ma_tre_contexte_agent_autonome_cloudmixnetflix_hoodik_e2ee_passerelle_sentinel_dvpn.md). Ils ne doivent pas être implémentés dans `hoodik/` ou `hoodik-client/`. Les notes Markdown de l’espace Drive/CloudmixNetflix restent dans Hoodik. Le plan antérieur d’intégration de ces modules dans Hoodik a été retiré; voir la [décision d’architecture](docs/plan/decision_agenda_contacts_silentsuite.md).

Dans l’architecture amont auditée, l’auto-hébergement SilentSuite comprend son serveur Etebase et PostgreSQL; le Bridge CalDAV/CardDAV tourne sur le poste bureau, et l’application/adapter Android SilentSuite reste séparée de Hoodik. Le guide de déploiement ne constitue pas encore une configuration Quadlet Fedora validée. La décision documente le commit et la release audités, les limites du staging vérifié et les contrôles requis avant installation.

## État du Media Center

Le premier incrément Web comprend une vue grille fondée sur le MIME, préférence locale au navigateur par compte et dossier, filtre par famille de fichiers, affichage progressif par lots, synthèse des enfants directs, vignettes Hoodik chargées à proximité de la zone visible, navigation, sélection accessible et actions réutilisant les handlers Hoodik. Elle reste masquée par défaut et n’est présentée que si le build Web définit `VITE_CLOUDMIX_MEDIA_VIEW_ENABLED=true`; le mode liste Hoodik reste le repli même lorsqu’une ancienne préférence locale indique la grille. `Ctrl+A` sélectionne seulement les éléments correspondant au filtre affiché, et changer le filtre désélectionne les cartes qu’il masque. Les liens profonds gardent leur cible pendant le chargement/déchiffrement. Les réponses concurrentes obsolètes ne réécrivent pas des éléments plus récents, des modifications locales ou des suppressions; le reset de compte invalide également les déchiffrements en attente. Le glisser-déposer respecte les droits des dossiers partagés, et les actions groupées de suppression/renommage respectent les règles de propriété dans les vues liste et grille. Les parseurs de noms vidéo et de NFO Kodi Web/Dart restent locaux et bornés. Dans les détails vidéo de la Médiathèque Web, les suggestions tirées du nom déjà déchiffré sont affichées sans lecture de contenu ni requête. Les candidats `filename`, `nfo` et `embedded` sont regroupés par champ avec leur source, confiance et preuve; des valeurs contradictoires restent des alternatives distinctes. Les lectures NFO du frère direct exact (1 Mio maximum) et MP4 (boîte `moov` plafonnée à 2 Mio, cache d’au plus deux chunks Hoodik de 4 Mio) exigent toujours un clic explicite. Une inspection WebM distincte est également disponible à la demande depuis les détails de la Médiathèque, uniquement pour `video/webm` avec extension `.webm` : le parseur demande au plus un préfixe de 2 Mio et ne recherche que durée et dimensions EBML. L’API Hoodik peut matérialiser temporairement un chunk déchiffré de 4 Mio; le lecteur en garde au plus deux en cache. Les suggestions restent non confirmées et en mémoire; un contenu malformé ou des métadonnées hors préfixe ne déclenchent aucun scan supplémentaire. Une inspection Matroska/MKV est aussi disponible explicitement pour les fichiers terminés `video/x-matroska` nommés `.mkv`; elle exige `DocType="matroska"` et `DocTypeReadVersion=1`, lit au plus 2 Mio avant le premier Cluster et ne propose que durée et dimensions de piste vidéo. Le lecteur EBML partagé accepte un `DocTypeVersion` supérieur si sa version de lecture reste compatible. Aucun codec, fichier audio-only, traitement d’upload, écriture catalogue ni appel tiers n’est ajouté; les suggestions restent non confirmées et éphémères. Les suggestions restent non confirmées jusqu’au clic explicite; la confirmation ne prend que les champs v1 autorisés et conserve temporairement la provenance dans le modal. Aucun catalogue n’est encore écrit et aucun service tiers n’est contacté. Les modèles TypeScript/Dart et la fusion locale du catalogue ne sont pas raccordés à une persistance. Un adaptateur TMDb optionnel produit des suggestions non confirmées de recherche et détails côté navigateur, exige un consentement lié au titre et une route protégée confirmée; il n’est raccordé à aucune page et ne stocke aucune clé. La projection saga pure permet le regroupement déterministe par identifiant confirmé et l’ordre par année confirmée; `SagaLibrary.vue` est un composant autonome désactivé si `enabled` est faux et n’est pas encore branché faute de catalogue autorisé dans la page. Le socle Netgate Go reste local et mocké, désactivé sans `CLOUDMIX_NETGATE_ENABLED=true` et lié à loopback. Quand il est activé, le binaire exige un Bearer token fourni par fichier secret; les intégrations de bibliothèque gardent un refus par défaut sans `AdminAuthorizer` injecté. Le contrôle réseau et l’authentification forte Caddy du maître restent également requis. Ces extensions ne sont pas démarrées ni présentées automatiquement; Android reste hors de l’incrément Web actuel; l’objectif Android/SAF de la reprise globale est suivi séparément dans le [contrat d’intégration](hoodik-client/android/SAF_INTEGRATION.md). Le contrat du 10 décembre retire `extensions` du wire v1 et fixe les deltas append-only ainsi que le marqueur serveur de la zone réservée; le rapport d’avancement courant précise que le code d’accès, les exclusions de surface et la fusion multiappareil restent à implémenter avant toute écriture. Voir le [rapport d’avancement](docs/plan/rapport_avancement_2026-12-10.md), le [plan Media Center](docs/plan/plan_media_center_hoodik.md), le [plan six heures](docs/plan/plan_6h_sentinel_metadonnees.md) et la [décision du catalogue v1](docs/plan/decision_media_record_v1.md).

## Décisions de sécurité

- Ne pas publier de secrets, `.env`, clés VPN ou configs client dans Git.
- Les noms réels d'amis restent dans le catalogue chiffré côté client; le service réseau ne reçoit que des identifiants opaques.
- Ne pas démarrer d'egress réseau avant d'avoir des règles testées fail-closed et une segmentation validée.
- Le contrat Sentinel retenu par le maître est Sentinel Hub/Cosmos via `sentinel-dvpncli` v5 en sortie V2Ray/SOCKS5. Le commit SDK exact épinglé par v5 lie le SOCKS/API à loopback : la topologie spécifie un pod Quadlet partagé entre Sentinel et sing-box; les ports SOCKS/API restent internes et les ports publics sont publiés au niveau du pod. Il reste à valider l’artefact/runtime et définir un canal de contrôle Sentinel authentifié pour le conteneur netgate séparé. La nouvelle voie Solana reste expérimentale dans la documentation officielle auditée. Voir l’[état d’audit de la passerelle](cloudmix-netgate/README.md) avant toute implémentation.
- La licence du client Hoodik amont est CC BY-NC 4.0; vérifier les licences de chaque composant avant redistribution ou usage commercial.

## Licence et contraintes tierces

Ce workspace agrège plusieurs projets et ne possède pas de licence globale attribuable à partir des dépôts existants. Les dépôts amont Hoodik et Hoodik Client embarqués déclarent chacun CC BY-NC 4.0 dans [`hoodik/LICENSE.md`](hoodik/LICENSE.md) et [`hoodik-client/LICENSE.md`](hoodik-client/LICENSE.md); cette licence interdit l’usage commercial de leurs contenus et n’autorise pas à conclure que les fichiers propres à ce workspace ont la même licence. Leurs conditions continuent de s’appliquer aux copies et modifications de ces dépôts.

Les fichiers propres au workspace — notamment `cloudmix-netgate/`, les scripts et `infra-fedora44/` — n’ont pas reçu de licence de redistribution dans ce dépôt. Aucun `LICENSE` racine ne doit donc être interprété comme une autorisation de réutilisation. Une décision du titulaire est nécessaire avant d’ajouter une licence globale ou d’autoriser l’usage commercial. Avant toute redistribution, dresser également l’inventaire des licences des dépendances verrouillées. Si un usage commercial est envisagé, isoler les interfaces d’intégration de Hoodik et faire confirmer séparément les droits portant sur le code amont; un découplage d’interface seul ne modifie pas les droits de licence.
