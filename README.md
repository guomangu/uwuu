# Cloudmix / Hoodik — workspace de développement

Ce dépôt initialise le workspace multi-projets décrit dans la spécification fournie. Le document joint est une entrée de conception, pas une commande à exécuter aveuglément : certaines affirmations doivent être vérifiées contre les dépôts et leurs versions actuelles.

## Hiérarchie documentaire

Pour ce workspace, la spécification maître définit le périmètre produit; les décisions d’architecture actives la précisent et priment sur les plans d’exécution antérieurs. Si une décision ou un plan contredit le maître, celui-ci prévaut. Cette règle couvre aussi les contrats nommés explicitement : chemins, fichiers, clés JSON, enums et responsabilités. Si le maître se contredit sur un même contrat, documenter les variantes et leurs emplacements, n’en choisir aucune localement et suspendre uniquement les travaux qui en dépendent. Une extension n’est utilisable qu’après approbation explicite et vérification de compatibilité; un plan ne peut pas l’ajouter seul ni remplacer le contrat maître par une structure parallèle. Avant tout développement, vérifier les liens et statuts des plans; corriger ou retirer tout document devenu trompeur plutôt que d’en faire une source de travail.

## Priorités de développement confirmées

Pour les incréments en cours, appliquer Pareto 80/20 : prioriser le front Web et le serveur/backend central. Toute fonction Cloudmix ajoutée à Hoodik doit rester modulaire, désactivée par défaut et activable explicitement, avec retour intact au parcours Hoodik standard si le module est absent ou désactivé. Ne pas développer Android dans ce chantier. La compatibilité avec les mises à jour Hoodik prime sur la vitesse d’intégration : préférer les adaptateurs et points d’extension, minimiser et documenter toute modification amont. Ce cadrage est déjà confirmé par le propriétaire et ne doit pas être redemandé à chaque plan ou délégation.

## État initial

- `hoodik/` et `hoodik-client/` sont les dépôts amont officiels.
- `hoodik/` est épinglé sur le SHA attendu par `hoodik-client/HOODIK_REF`.
- `cloudmix-web/` et `infra-fedora44/` restent des espaces réservés; l'URL du projet Cloudmix Web existant n'était pas fournie. `cloudmix-netgate/` contient maintenant un socle Go facultatif, local et mocké; il n'est pas lancé par Hoodik et n'active aucun tunnel.
- `install.sh` installe `just` et `wasm-pack` via Cargo, prépare Flutter si absent et récupère les dépendances Flutter du client.
- `start.sh` / `stop.sh` pilotent soit le mode développement local (API Hoodik + PWA sur loopback), soit les Quadlets rootless `cloudmix-*.container` quand ils existent. Les unités systemd sont persistantes avec `Restart=always` (`RestartSec=5s`).

## Prérequis

Fedora/Ultramarine, Git, curl, Podman rootless et Rust/Cargo. `install.sh` installe Flutter stable, Android CLI/SDK/NDK, `just` et `wasm-pack`. Après installation, charger les variables Android avec `source ./env.sh`. Le JDK présent sur cette machine est Java 25; le build Android demandé par la spécification attend JDK 17, à installer avant compilation. Le driver Sentinel Go n'est nécessaire qu'à sa phase de développement.

```bash
./install.sh
source ./env.sh
./start.sh   # API http://127.0.0.1:5443 et PWA http://127.0.0.1:5173
./stop.sh
```

Le mode local ne lance que Hoodik et sa PWA amont, liés à `127.0.0.1`; il ne déploie pas le sidecar Sentinel ni une configuration publique. Les scripts ne provisionnent pas un compte administrateur système. Pour le VPS, utiliser un compte Unix dédié non privilégié avec Podman rootless, `loginctl enable-linger`, SELinux enforcing et pare-feu explicite. Le compte dédié réduit l'impact d'une compromission du service; il ne remplace ni la séparation des réseaux, ni la gestion des secrets.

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

- [Plan six heures — Sentinel, Netgate et métadonnées](docs/plan/plan_6h_sentinel_metadonnees.md) : lots, critères de sortie et choix ouverts.
- [Bonnes pratiques et erreurs à éviter pour les agents autonomes](docs/agents/bonnes_pratiques_et_antipatterns.md) : contrats, sécurité, orchestration, tests et compatibilité amont.
- [Inventaire des fichiers et dossiers du workspace](docs/inventaire_workspace.md) : index régénérable de la source, des tests, configurations et documentations; mise à jour par `python3 scripts/generate_workspace_inventory.py`.

## Frontière Agenda / Contacts / Tâches

Agenda, Contacts et Tâches sont délégués à SilentSuite (Etebase), conformément à la [spécification maître](docs/plan/sp_cification_ma_tre_contexte_agent_autonome_cloudmixnetflix_hoodik_e2ee_passerelle_sentinel_dvpn.md). Ils ne doivent pas être implémentés dans `hoodik/` ou `hoodik-client/`. Les notes Markdown de l’espace Drive/CloudmixNetflix restent dans Hoodik. Le plan antérieur d’intégration de ces modules dans Hoodik a été retiré; voir la [décision d’architecture](docs/plan/decision_agenda_contacts_silentsuite.md).

Dans l’architecture amont auditée, l’auto-hébergement SilentSuite comprend son serveur Etebase et PostgreSQL; le Bridge CalDAV/CardDAV tourne sur le poste bureau, et l’application/adapter Android SilentSuite reste séparée de Hoodik. Le guide de déploiement ne constitue pas encore une configuration Quadlet Fedora validée. La décision documente le commit et la release audités, les limites du staging vérifié et les contrôles requis avant installation.

## État du Media Center

Le premier incrément Web comprend une vue grille fondée sur le MIME, préférence locale au navigateur par compte et dossier, filtre par famille de fichiers, affichage progressif par lots, synthèse des enfants directs, vignettes Hoodik chargées à proximité de la zone visible, navigation, sélection accessible et actions réutilisant les handlers Hoodik. Elle reste masquée par défaut et n’est présentée que si le build Web définit `VITE_CLOUDMIX_MEDIA_VIEW_ENABLED=true`; le mode liste Hoodik reste le repli même lorsqu’une ancienne préférence locale indique la grille. `Ctrl+A` sélectionne seulement les éléments correspondant au filtre affiché, et changer le filtre désélectionne les cartes qu’il masque. Les liens profonds gardent leur cible pendant le chargement/déchiffrement. Les réponses concurrentes obsolètes ne réécrivent pas des éléments plus récents, des modifications locales ou des suppressions; le reset de compte invalide également les déchiffrements en attente. Le glisser-déposer respecte les droits des dossiers partagés, et les actions groupées de suppression/renommage respectent les règles de propriété dans les vues liste et grille. Les parseurs de noms vidéo et de NFO Kodi Web/Dart restent locaux et bornés. Dans les détails vidéo de la Médiathèque Web, les suggestions tirées du nom déjà déchiffré sont affichées sans lecture de contenu ni requête. Les candidats `filename`, `nfo` et `embedded` sont regroupés par champ avec leur source, confiance et preuve; des valeurs contradictoires restent des alternatives distinctes. Les lectures NFO du frère direct exact (1 Mio maximum) et MP4 (boîte `moov` plafonnée à 2 Mio, cache d’au plus deux chunks Hoodik de 4 Mio) exigent toujours un clic explicite. Tous les candidats restent non confirmés et en mémoire; rien n’est persisté et aucun service tiers n’est contacté. Les modèles TypeScript/Dart et la fusion locale du catalogue ne sont pas raccordés à une persistance. Un adaptateur TMDb optionnel produit des suggestions non confirmées de recherche et détails côté navigateur, exige un consentement lié au titre et une route protégée confirmée; il n’est raccordé à aucune page et ne stocke aucune clé. La projection saga pure permet le regroupement déterministe par identifiant confirmé et l’ordre par année confirmée; `SagaLibrary.vue` est un composant autonome désactivé si `enabled` est faux et n’est pas encore branché faute de catalogue autorisé dans la page. Le socle Netgate Go reste local, mocké et désactivé sans `CLOUDMIX_NETGATE_ENABLED=true`; même activé, l’API refuse par défaut toutes les requêtes tant qu’un `AdminAuthorizer` fiable n’est pas injecté. Le contrôle réseau et l’authentification forte Caddy du maître restent également requis. Ces extensions ne sont pas démarrées ni présentées automatiquement; Android est hors lot actuel. Les champs `extensions` sont une proposition non approuvée, sans stockage. La persistance attend aussi la définition du masquage de l’espace réservé et la correction de l’incohérence maître sur le nom des deltas. Voir le [plan Media Center](docs/plan/plan_media_center_hoodik.md), le [plan six heures](docs/plan/plan_6h_sentinel_metadonnees.md) et la [décision du catalogue v1](docs/plan/decision_media_record_v1.md).

## Décisions de sécurité

- Ne pas publier de secrets, `.env`, clés VPN ou configs client dans Git.
- Les noms réels d'amis restent dans le catalogue chiffré côté client; le service réseau ne reçoit que des identifiants opaques.
- Ne pas démarrer d'egress réseau avant d'avoir des règles testées fail-closed et une segmentation validée.
- Le contrat Sentinel retenu par le maître est Sentinel Hub/Cosmos via `sentinel-dvpncli` v5 en sortie V2Ray/SOCKS5. Le commit SDK exact épinglé par v5 lie le SOCKS/API à loopback : la topologie spécifie un pod Quadlet partagé entre Sentinel et sing-box; les ports SOCKS/API restent internes et les ports publics sont publiés au niveau du pod. Il reste à valider l’artefact/runtime et définir un canal de contrôle Sentinel authentifié pour le conteneur netgate séparé. La nouvelle voie Solana reste expérimentale dans la documentation officielle auditée. Voir l’[état d’audit de la passerelle](cloudmix-netgate/README.md) avant toute implémentation.
- La licence du client Hoodik amont est CC BY-NC 4.0; vérifier les licences de chaque composant avant redistribution ou usage commercial.
