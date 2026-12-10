# Rapport d’avancement — 10 décembre 2026

Ce rapport est le relevé courant de la reprise autonome demandée pour les six objectifs. Il distingue les décisions de contrat, l’état du code et les preuves réellement disponibles. Il ne transforme ni un mock en validation réelle, ni un échec de prérequis en réussite.

## État du checkout et capacité de validation

- Les dépôts Hoodik et Hoodik Client contiennent chacun des modifications locales préexistantes, dont plusieurs nouveaux fichiers Media Center. Elles ont été préservées; aucune branche propre n’a servi de baseline. Les commandes de diff ciblées doivent donc être interprétées comme l’état combiné du checkout.
- Le wrapper `scripts/test.sh` impose au moins 3 Gio de mémoire disponible et des scopes cgroup bornés. Les mesures des workers étaient entre 2,35 et 2,58 Gio; les validations Go/Flutter et les suites/builds n’ont pas été forcées hors de ce garde.
- `./scripts/test.sh --help` et `./scripts/test.sh --preflight` ont répondu avec code 0. Un ancien essai `--go-test` s’était arrêté au garde mémoire (~2,35 Gio). À 3,05 Gio, `timeout --signal=INT --kill-after=10s 1800s ./scripts/test.sh --go-test` a ensuite passé : `cloudmix-netgate/internal/httpapi` et `internal/egress` OK; `cmd/netgate` sans test. Lors de cette reprise, le type-check Web et le build de production ont franchi le préflight mais échoué par OOM V8 (heap ~790 Mio, SIGABRT). Le heap Node du wrapper a été relevé de 768 à 1 280 Mio sans augmenter son plafond cgroup de 2 Gio; type-check/build doivent être retentés après retour à ≥3 Gio disponibles.

## 1. Web Media Center

**État :** grille, navigation, aperçu vidéo par chunks/MSE et tests synthétiques sont présents. Le lecteur limite le repli Blob à 32 Mio et les rafales de chunks à 32 Mio; la politique d’éviction MSE reste temporelle et ne garantit pas une borne RAM de 150 Mo.

**Preuves :** le plan consigne 45/45 tests vidéo ciblés, 1 019/1 019 tests Web et un type-check réussis le 10 décembre. Une nouvelle exécution du type-check a échoué en OOM V8 sous le wrapper (voir capacité de validation). La build de production a expiré après 30 minutes selon le relevé du plan; un nouvel essai attend le garde mémoire. Le worker a confirmé que les tests vidéo utilisent des faux objets MSE et des fixtures, sans dix seeks rapides réels dans Firefox/Chromium. Un échantillon ajouté au workspace, `Ghost in the Shell (1995).mkv`, fait 2 105 978 177 octets (2,11 Go décimaux, 1,96 Gio), en Matroska H.264/AAC, et se lit en clair; il permet un essai de gros fichier, mais ne satisfait pas le critère vidéo chiffrée. Le MCP BrowserOS Neo requis pour l’inspection réelle n’est pas connecté dans cette session; aucun autre navigateur n’a été substitué. Le code inspecté ne persiste pas le plaintext dans le stockage applicatif, mais aucune mesure système/navigateur ne prouve l’absence de rétention hors de ce code.

**À reprendre :** exécuter build de production quand le garde mémoire passe; tester un corpus chiffré >2 Go et dix seeks rapides dans les deux navigateurs; mesurer la mémoire du processus; vérifier le profil disque/cache et la fermeture du lecteur. Aucun de ces critères navigateur n’est validé ici.

## 2. Catalogue E2EE synchronisé

**Décisions de contrat prises à la demande du propriétaire :** les deltas sont immuables sous `devices/delta_<deviceId>_<ts>_<opId>.json`; la fusion est champ par champ avec horloge logique hybride, tombstones explicites, restauration qui référence le tombstone, compaction après acquittement des appareils actifs et reconstruction tolérant un delta corrompu. Les clés `extensions` sont retirées du wire v1; seules les propriétés existantes du maître peuvent être confirmées et persistées. `/.cloudmix/` reste le nom logique du dossier réservé, mais son identité repose sur un marqueur interne serveur et une capacité d’accès réservée, jamais sur son nom déchiffré. Les partages récursifs d’un parent excluent cette branche côté serveur.

Les validateurs TypeScript et Dart ont été ajustés pour rejeter les extensions à la frontière v1; le sérialiseur Dart omet les champs de prototype et refuse une tentative de sérialiser un objet qui en contient. Les tests correspondants et une fixture JSON commune de rejet ont été ajoutés. Tentative `timeout --signal=INT --kill-after=10s 660s ./scripts/test.sh --web-unit services/media/catalog.spec.ts` : arrêt avant lancement par le garde, qui mesurait `MemAvailable=3 000 564 kio` (< 3 Gio). L’analyse/tests Dart n’ont pas été lancés; la compatibilité des deux clients n’est donc pas encore prouvée.

Les reducers en mémoire et leurs tests couvrent causalité, conflits, restore successifs, ACK/révocation, compaction et round-trip/fusion de snapshots. Après le correctif qui préserve les quarantaines de transport lors d’un rebuild de collision `op_id`, les tests via wrapper passent : Web `catalogDelta.spec.ts` 21/21, Dart `catalog_delta_test.dart` 14/14, `media_record_test.dart` 27/27; le validateur Web `catalog.spec.ts` passe 21/21 avec la fixture commune `unknown_item_extension.json`. Le correctif d’assertion Flutter a résolu l’unique échec précédent. La revue statique finale n’a identifié aucune autre divergence dans les surfaces examinées. Aucun moteur n’effectue d’I/O ni ne rend le catalogue persistant.

Le serveur a maintenant une migration de marqueur interne `reserved_kind`/`reserved_owner_id`, une capability liée au propriétaire, des filtres dans les permissions ordinaires, listings/breadcrumbs, accès `by_id`, recherche/reindex pending et arbres de partage, ainsi qu’un endpoint authentifié de bootstrap du dossier racine vide conçu comme idempotent. Un test Rust ciblé couvre l’exclusion, mais le wrapper l’a refusé avant compilation à 2,15 Gio disponibles (<3 Gio); une revue vérifie encore les routes directes et la course concurrente du bootstrap. Le bootstrap n’implémente pas le journal, la persistance du catalogue ni les opérations/synchronisation multiappareils. Ces décisions sont consignées dans la [décision catalogue v1](decision_media_record_v1.md) et la [spécification maître](sp_cification_ma_tre_contexte_agent_autonome_cloudmixnetflix_hoodik_e2ee_passerelle_sentinel_dvpn.md). Aucun catalogue utilisateur n’a été écrit.

## 3. Métadonnées et fournisseur

Le modal Details propose maintenant une confirmation par candidat local. Le helper n’accepte que les champs déjà présents dans le wire v1 (titre, tags additifs et champs `media.*` autorisés), rejette les valeurs tronquées/invalides, les champs hors contrat et les sources externes. Le changement et sa provenance (source, confiance, preuve et date) sont émis localement; rien n’est encore enregistré ni envoyé, et une note UI l’indique. Les tests helper et composant sont ajoutés mais attendent le garde mémoire. `year`, genres, affiche, backdrop et identifiants de collection ne sont pas persistables par le contrat actuel.

TMDb demeure désactivé : l’adaptateur n’est pas raccordé à une page et une valeur booléenne ne prouve pas une route protégée. Il manque attribution/licence validée, texte de consentement par titre, CORS vérifié et preuve runtime vérifiable que la requête suit la route protégée. Aucun appel externe n’a été effectué.

## 4. Android et SAF

Le filtre MIME et le compteur des enfants directs sont présents dans la vue Icônes Android. Le modèle catalogue reste local; aucun service de catalogue persistant ou cache catalogue chiffré n’a été trouvé. Le manifeste ne déclare pas de `DocumentsProvider`; aucun `openProxyFileDescriptor`/`ProxyFileDescriptorCallback` n’est présent. L’audit a confirmé que les clés, API authentifiée et le déchiffreur résident en Dart/Riverpod et qu’aucun pont MethodChannel fichier n’existe. Le contrat d’intégration SAF lecture seule, sans plaintext disque, avec bail révocable et identifiants liés au compte est documenté dans `hoodik-client/android/SAF_INTEGRATION.md`; il ne constitue pas un provider livré. Le parcours biométrique demandé, l’ouverture/seek VLC et la preuve d’absence d’écriture déchiffrée sur disque ne sont pas livrés. `adb devices -l` n’a trouvé aucun appareil.

Agenda, Contacts et Tâches restent délégués à SilentSuite conformément à la décision existante; aucun développement de ces modules dans Hoodik n’est engagé.

## 5. Netgate / Sentinel

Le worker confirme que `cloudmix-netgate` n’instancie qu’un mock lié à loopback et désactivé par défaut. Le code a été durci pour que `kill_switch` signale maintenant `unavailable` et que la disponibilité d’un driver ne puisse pas affirmer `egress_ready`; un test synthétique couvre un driver déclarant pourtant `Ready=true`. Le correctif passe `./scripts/test.sh --go-test` (`internal/httpapi` OK) et `./scripts/test.sh --go-vet`. L’auth Bearer de bootstrap et le refus par défaut sans `AdminAuthorizer` ne constituent pas une auth forte d’administration ni un kill switch système. `infra-fedora44/` ne contient que son README et la liste vide des unités Quadlet. Aucun driver Sentinel, tunnel, contrôle DNS/IP de sortie, canal de commande authentifié, révocation, quota, isolation ou absence de fuite réseau n’a été validé. Les tests Go de la passerelle passent, mais ils ne valident aucun tunnel ni egress réel.

## 6. Déploiement et vérifiabilité

Le workspace documente `install.sh`, `start.sh` et `stop.sh`; l’infrastructure de déploiement Fedora, reverse proxy, secrets opérationnels, sauvegarde/restauration et SilentSuite n’ont pas été déployés ou validés en environnement réel. Aucun service ou tunnel n’a été activé. Les 32 échecs goldens Flutter et les 306 diagnostics « info » avec code d’analyse non nul sont des résultats antérieurs cités par la demande/le plan, pas des réexécutions de cette passe. Le test quota SQLite étendu (agrégat utilisateur et instance multi-propriétaire, égalité à la limite, dépassement) passe via wrapper (1/1); la même vérification PostgreSQL 16 passe (1/1) sur un conteneur Podman éphémère ensuite arrêté et supprimé.

## Suite de travail

1. Libérer au moins 3 Gio pour les contrôles ciblés du wrapper, sans contourner le préflight; démarrer par tests unitaires catalogue Web/Dart, Go, puis build Web de production et Flutter analyse/tests.
2. Implémenter le marqueur serveur `cloudmix_catalog` et prouver toutes les exclusions (UUID direct, liste/recherche, sélecteurs, exports, MCP, partage récursif, cache/SAF) avant le moindre stockage.
3. Implémenter et tester les opérations/deltas partagés Web/Dart, y compris conflits champ par champ, tombstones, restauration, appareil révoqué, compaction et reconstruction.
4. Livrer le fournisseur SAF en lecture seule et son pont seekable, puis valider sur Pixel et applications tierces avec une preuve disque/mémoire.
5. Garder TMDb, Sentinel réel, egress et exposition publique désactivés tant que consentement/licence, route protégée, canal de contrôle, auth forte, segmentation et kill switch ne sont pas vérifiés.
6. Définir les contrats de sauvegarde et SilentSuite puis faire une validation Fedora reproductible avec secrets injectés hors du dépôt.
