# Audit des causes profondes qui bloquent la résolution

**État :** diagnostic non normatif, relevé le 10 décembre 2026. Il décrit le checkout local et ne remplace ni la spécification maître ni les décisions actives. Les constats portent sur les sources qui ralentissent, empêchent ou rendent incertaine la résolution des défauts; ils ne valent pas autorisation de contourner un contrat produit.

## Synthèse

Les blocages observés ne viennent pas d’une seule cause. Quatre familles se cumulent :

1. **État de session mal raccordé :** le runtime de ce workspace annonce six heures, tandis que le checkpoint Neon installé lit une autre configuration et annonce douze heures; `neon-status` est absent.
2. **Validation difficile à reprendre :** la chaîne complète reste fail-fast, mais les étapes sont désormais isolables et relançables via le wrapper. Le build diagnostique non-minifié instrumenté termine sous les plafonds de test relevés; la suite Flutter complète termine aussi, avec des échecs golden à résoudre. Les expirations antérieures restent des éléments historiques, pas l’état courant de ces étapes.
3. **Observabilité MSE incomplète :** des erreurs de lecture vidéo tardives peuvent être ignorées; les tests synthétiques ne modélisent pas plusieurs événements manquants ou erreurs de navigateur.
4. **Implémentation catalogue encore bloquante :** la décision du 10 décembre tranche le format des deltas append-only, retire `extensions` du wire v1 et définit l’identité serveur de `/.cloudmix/` ainsi que les règles de conflit/tombstone. Le stockage reste interdit tant que le marqueur, le contrôle d’accès, les exclusions de surface et la fusion Web/Dart ne sont pas implémentés et testés.

## Liste globale classée

Le rang indique l’ordre d’attention recommandé pour éviter d’abord une fuite ou une affirmation de sécurité erronée, puis les blocages de fiabilité et de validation. « Confirmé » qualifie le comportement du code/document; « conditionnel/probable » signifie que le risque d’exécution n’a pas été reproduit.

| Rang | Priorité | Problème | Statut |
|---:|---|---|---|
| 1 | P1 | Le catalogue ne peut pas être persisté sans appliquer les décisions de contrat et prouver le masquage/convergence. | Contrat fixé le 10 décembre; serveur, clients et tests d’exclusion/conflits manquants. |
| 2 | P1 | Les contrôles de quota additionnaient tailles et usage en `i64` sans contrôle uniforme; certains totaux perdaient aussi la précision via `f64`. | Arithmétique `u128` et parcours streaming exact appliqués; les tests quota storage/shares atteignent et passent leur exécution ciblée. Les tests ne valident pas encore les deux backends réels. |
| 3 | P1 | Netgate n’a qu’un mock; `kill_switch` ne prouve pas une règle système et le handler générique peut dépasser l’OpenAPI s’il reçoit un autre driver. | Mock-only confirmé; divergence latente, aucun tunnel réel. |
| 4 | P1 | Les unités locales pouvaient sortir de la slice vérifiée par drop-in; l’arrêt de la slice historique pouvait toucher un autre checkout. | Corrigé et couvert par test simulé; aucun vrai service démarré. |
| 5 | P1 | Les erreurs MSE tardives pouvaient être ignorées; des attentes d’événements pouvaient rester pendantes. | Corrigé et couvert par tests synthétiques; aucun navigateur réel testé. |
| 6 | P1 | Le wrapper complet est fail-fast; un échec d’une étape arrête encore la chaîne complète. | Modes isolés ajoutés; dispatch testé avec erreur enfant et timeout simulé. Les autres étapes peuvent être relancées indépendamment. |
| 7 | P1 | Le build Web avait un point d’arrêt dans `rendering chunks` sous ressources bornées. | Instrumentation Rollup incrémentale ajoutée; diagnostic non-minifié instrumenté terminé en 28 s sous les nouveaux plafonds. Le rôle exact des ressources et le build de production restent à valider. |
| 8 | P2 | Le checkpoint lit la configuration d’une autre installation Neon et `neon-status` manque. | Divergence confirmée. |
| 9 | P2 | TMDb se fie à un booléen appelant pour déclarer une route VPN protégée. | Risque de conception confirmé; aucun appelant intégré. |
| 10 | P2 | État de validation et prescriptions de plusieurs documents non datés se contredisent ou semblent actifs. | Dérive documentaire confirmée; statuts de reprise à synchroniser. |
| 11 | P2 | La CI ne lance aucun job Flutter/Dart, bien que le workflow local du README les inclue. | Absence confirmée; besoin de gate de fusion à décider. |
| 12 | P2 | Les modèles Web/Dart n’avaient pas de corpus de fixtures commun; précision numérique à vérifier. | Corpus partagé ajouté, Web testé; Dart et précision numérique restent à vérifier. |
| 13 | P3 | Arbres de travail très modifiés sans baseline propre; toolchains `stable` mutable. | Attribution difficile et risque de reproductibilité. |
| 14 | P1 | Les appels TMDb et les métadonnées hors wire v1 n’ont pas les licences, attribution et consentement opératoires approuvés. | Confirmation des seuls champs v1 est définie; conserver provenance/suggestions en mémoire, TMDb désactivé jusqu’aux approbations et à la preuve de route. |
| 15 | P1 | L’infrastructure réelle, ses probes, secrets, segmentation réseau et conditions de déploiement ne sont pas approuvés. | Blocage actif; cgroup simulé seulement, aucun service réel ou déploiement validé. |

## Problèmes classés — établis et risques à vérifier

### P2 — Le checkpoint d’orchestration ne suit pas la configuration du workspace

Le fichier `.neon/runtime-config.json` de ce dépôt fixe `NEON_DEV_HOURS=6`, mais `neon-loop-checkpoint --json` a rendu `dev_hours=12` et a indiqué `/home/gamo/neon-codex-portable/.env` comme source. Le binaire installé dans `~/.local/bin` pointe vers cette autre installation portable. `neon-status` n’est pas disponible dans le `PATH`.

**Impact :** le temps restant, les limites et l’état des vagues peuvent être rapportés pour le mauvais environnement. Les instructions de début de cycle demandent un état que l’installation courante ne peut pas fournir.

**Preuves :** [configuration du workspace](../../.neon/runtime-config.json); [instructions d’orchestration](../../prompt_orchestrator.md); sortie de `neon-loop-checkpoint --json` de cette session; résolveur du checkpoint dans `/home/gamo/neon-codex-portable/bin/neon-loop-checkpoint`.

**À résoudre :** raccorder les commandes Neon à la configuration de ce workspace ou afficher explicitement quel fichier est utilisé; rendre le statut disponible et refuser un checkpoint dont le budget ne correspond pas au runtime configuré. Ne pas modifier le `.env` portable ni ses secrets pour masquer l’écart.

Le runtime fixe aussi la concurrence à trois, alors qu’une vague peut demander un testeur et quatre workers. Les rotations sont donc indispensables; quatre workers ne peuvent pas être lancés simultanément sous la capacité déclarée. Le protocole générique mentionnait `docs/ai/INDEX.md` et `docs/AUDIT_INDEX.md`, qui étaient absents au début de la seconde passe. `docs/ai/INDEX.md` a maintenant été créé comme index non normatif vers les consignes et décisions; `docs/AUDIT_INDEX.md` reste absent et n’est requis que si un audit volumineux doit être consulté. Ces chemins manquants pouvaient faire omettre des règles.

## Causes déjà corrigées pendant la reprise

Ces causes ont été trouvées en isolant les trois tests vidéo; elles sont documentées pour éviter de les réintroduire. Leur contribution exacte à la première suite qui a duré plus d’une heure n’est pas démontrée comme cause unique.

- **Course entre montage asynchrone et assertion du test :** un test cherchait immédiatement l’élément vidéo après le montage alors que le lecteur ne l’avait pas encore rendu. Un échec avant le nettoyage laissait des composants montés. Le helper attend maintenant l’élément vidéo et `afterEach` démonte tous les wrappers enregistrés ([tests PreviewVideo](../../hoodik/web/tests/preview/PreviewVideo.test.ts:237)).
- **Limite de lecture anticipée qui comptait le segment courant :** le compteur ne permettait pas de charger le nombre attendu de segments supplémentaires. La boucle commence maintenant au segment suivant ([PreviewVideo](../../hoodik/web/src/components/preview/PreviewVideo.vue:446)).
- **Éviction avant append seulement :** un buffer à la limite pouvait dépasser la cible souple après l’ajout suivant. Le code réapplique maintenant l’éviction après append dans les chemins indexé et séquentiel ([PreviewVideo](../../hoodik/web/src/components/preview/PreviewVideo.vue:367)).
- **Garde de lecture empêchant la relecture après éviction :** « déjà chargé » ne distinguait pas un segment encore bufferisé d’un segment retiré du buffer. `bufferedOnce` permet de recharger un segment qui a réellement été bufferisé tout en évitant les répétitions serrées d’un append jamais visible ([PreviewVideo](../../hoodik/web/src/components/preview/PreviewVideo.vue:298)).
- **Assertions d’état lues avant la mise à jour Vue :** certains tests de seek vérifiaient le DOM avant le flush de la promesse; ils attendent maintenant `flushPromises` ([tests PreviewVideo](../../hoodik/web/tests/preview/PreviewVideo.test.ts:492)).
- **Fallback Blob masquant l’erreur quota d’origine :** quand la taille de fallback était inconnue ou dépassait le plafond, une erreur générique remplaçait `QuotaExceededError`; le message quota est désormais conservé ([PreviewVideo](../../hoodik/web/src/components/preview/PreviewVideo.vue:182)).

Après ces corrections, les tests ciblés passent 45/45 et la suite Web complète se termine avec 1 019/1 019. Cela valide les scénarios synthétiques concernés, pas la lecture navigateur réelle.

### P1 — Le wrapper complet était fail-fast et ne reprenait pas au dernier jalon

Au début de la reprise, le wrapper exécutait tous les contrôles en série et s’arrêtait au premier échec. La chaîne complète reste séquentielle et fail-fast, mais les étapes sont maintenant relançables indépendamment.

**Impact :** un blocage du build masque l’état de contrôles indépendants et oblige à répéter les étapes Web longues pour atteindre les validations suivantes.

**Correction apportée :** modes isolés Web build/diagnostic, Go tests/vet, Flutter analyse/tests par suite ou fichier, et tests shell ajoutés sous les mêmes contrôles `MemAvailable`, scope cgroup et délais. Les modes Flutter choisissent le binaire du checkout et affichent son chemin et sa version. Le test dispatch vérifie les arguments, traversal, symlink, code enfant non nul et timeout simulé. La suite complète reste séquentielle et fail-fast; chaque étape peut être relancée indépendamment.

### P1 — Les contrôles de quota peuvent déborder et les agrégats perdre de la précision

`CreateFile.size` accepte toute valeur `i64` non négative sans plafond métier (`hoodik/storage/src/data/create_file.rs:72-99`). Le chemin standard additionne `used_space + file_size` et `instance_used_space + file_size` directement (`storage/src/routes/create.rs:35-51`). Le fork et l’upload multikey font aussi `used + claimed_size` (`shares/src/repository/fork.rs:121-124`, `multikey_upload.rs:161-167`). Aucun `overflow-checks` explicite n’est configuré dans le workspace Cargo, donc le comportement de débordement diffère entre builds debug et release. L’upload tar convertit `advertised: u64` par `as i64` avant l’addition saturante (`storage/src/routes/upload_tar.rs:298-314`), ce qui peut transformer une valeur supérieure à `i64::MAX` en valeur négative.

Le contrôle de quota ne fait maintenant aucun `SUM` SQL via `Numeric(f64)`: `Query::used_bytes_where` et `Repository::instance_used_space` consomment un flux SeaORM de valeurs `Option<i64>`, ignorent les valeurs nulles et additionnent chaque taille en `u128` par `checked_add_file_size`. Un total négatif/invalide échoue fermé. Le flux garde une mémoire bornée par le tampon du backend, indépendante du nombre total de lignes, et n’introduit pas de conversion flottante sur PostgreSQL ou SQLite; l’agrégation reste une seule instruction SQL. `StreamTrait` est utilisé par les adaptateurs SeaORM SQLx de ces deux backends. L’import `Numeric` inutilisé a été retiré de `storage/src/repository/query.rs` après les validations quota; `storage/src/data/stats.rs` et les totaux de présentation multikey l’utilisent encore.

**Limite de preuve :** les tests ciblés exécutent seulement l’arithmétique quota (`quota::tests`), pas des scans d’intégration sur des bases PostgreSQL et SQLite. Les agrégats statistiques de `stats.rs` qui passent encore par `Numeric(f64)` peuvent toujours perdre de la précision au-delà de `2^53`; ils ne servent pas au contrôle de quota couvert ici et restent à traiter séparément si l’exactitude des statistiques est requise.

**Impact :** risque de dépasser les quotas par utilisateur ou instance et de rendre les compteurs incohérents. La valeur déclarée fonde ensuite l’allocation maximale des chunks (`storage/src/allowance.rs:43-53`). L’ampleur dépend aussi du quota, des limites de chunks et de la capacité physique, mais l’addition non vérifiée est un défaut établi.

**État :** les additions et conversions de quota sont maintenant vérifiées, et les totaux utilisés pour la décision de quota sont streamés en `u128` sans `f64`. Les tests couvrent les limites signées, les sommes au-delà de `i64::MAX`, les dépassements et le reliquat de quota. Avant de considérer la parité base entièrement validée, ajouter des tests d’intégration sous PostgreSQL et SQLite; ne pas inventer de plafond métier sans contrat.

### P1 — Le build Web a un point d’arrêt connu, mais sa cause interne reste inconnue

Le diagnostic non-minifié précédent s’était arrêté à `rendering chunks` après 12m40 sous les anciens plafonds, avec RSS Node ~983–985 Mio et `memory.events high` en hausse, sans OOM observé avant l’interruption. Une instrumentation opt-in est maintenant présente dans `vite.config.ts`: hooks `renderChunk` avant/après, durée par chunk sans nom d’asset, et heartbeat de phase toutes les 45 s.

**Résultat instrumenté :** `HOODIK_VITE_CHUNK_TIMING=1 timeout --signal=INT --kill-after=30s 1860s ./scripts/test.sh --web-build-unminified` a réussi (code 0) en 28,29 s; Vite indique 2 450 modules transformés et `built in 26.40s`. Le scope a atteint un pic mémoire de 1,3 Gio sous `MemoryHigh=1792M` / `MemoryMax=2G`. Les mesures hook par chunk ont été émises pendant `rendering chunks`; leur résumé détaillé n’a pas été conservé dans le journal de cette passe. Cela confirme qu’un build diagnostique peut terminer sous les nouveaux plafonds, sans prouver un build de production ni isoler à lui seul l’effet des ressources, du code ou des plugins.

Le prochain diagnostic peut comparer une seule variable à la fois, en conservant le wrapper et l’instrumentation. Ne pas relancer le build non-minifié sans mesures; aucune suite Web plus large n’a été lancée dans cette reprise.

### P1 — Le statut Netgate ne prouve ni tunnel ni kill switch système

Le serveur ne configure que le driver mock; le README indique que les routes simulées ne lancent pas de tunnel et ne sont ni un kill switch système ni une API de production ([README Netgate](../../cloudmix-netgate/README.md:3)). La valeur `kill_switch: armed` est une réponse HTTP statique, pas une règle pare-feu. OpenAPI impose `egress_ready=false` pour le service simulé ([contrat](../../cloudmix-netgate/openapi.yaml:273)); le handler générique pourrait cependant répondre `true` si un futur driver répond `Ready` ([handler](../../cloudmix-netgate/internal/httpapi/handler.go:191)). Le binaire courant instancie exclusivement le mock, qui retourne toujours `Ready=false`.

La topologie future est bloquée : l’API/SOCKS du pod Sentinel écoute loopback tandis que Netgate est un conteneur séparé; aucun canal de commande authentifié à privilèges minimaux n’est défini ([README Netgate](../../cloudmix-netgate/README.md:73)). Le Bearer token standalone n’est pas l’authentification forte exigée pour une intégration d’administration; le dépôt renvoie cette responsabilité au proxy et au contexte de confiance ([README Netgate](../../cloudmix-netgate/README.md:46)).

**Impact :** état d’API/client potentiellement trompeur, future divergence de contrat et possibilité d’exposer une commande d’egress sans kill switch système prouvé.

**À résoudre avant intégration réelle :** versionner le contrat d’état et aligner tests/handler/OpenAPI; concevoir puis auditer le canal de commande; démontrer fail-closed, DNS/IP de sortie et auth forte. Garder les services réels, tunnel, paiement et exposition publique désactivés.

### P1 — L’isolation cgroup des services n’était pas vérifiée après leur démarrage

`start.sh` vérifie les limites de `e2ee-cloudmix-local.slice`, puis redémarre les unités sans vérifier leurs `ControlGroup` (`scripts/start.sh:116`, `:270-277`). Les gardes de collision examinent les fichiers d’unité directs, pas les drop-ins (`:160-165`). Si un drop-in redéfinit `Slice=`, les services peuvent sortir de la slice validée alors que le démarrage rapporte les limites attendues.

`stop.sh` arrête aussi l’ancienne `cloudmix-local.slice` lorsque sa description correspond (`scripts/stop.sh:85-90`). Cette description n’identifie pas un checkout; deux clones sous le même compte peuvent donc partager cette slice historique et un arrêt depuis l’un peut toucher l’autre.

**Impact :** le plafond CPU/RAM/GPU annoncé peut ne pas s’appliquer aux services; l’arrêt peut affecter un service d’un autre checkout si l’ancienne slice existe.

**Correction apportée :** noms d’unités/slice dérivés du chemin du checkout; propriétés effectives `Slice` et `WorkingDirectory` vérifiées avant start; `ControlGroup` vérifié après start; l’arrêt ne cible que les unités dont le `WorkingDirectory` prouve l’appartenance et ne stoppe aucune slice. `timeout 660s ./scripts/test.sh --script-unit scripts/tests/test_cgroup_ownership.sh` a réussi (code 0). Le test simule systemd et ne démarre aucun service réel. Le README décrit la migration des unités legacy.

### P1 — Certaines erreurs MSE tardives pouvaient rester invisibles

Dans [`PreviewVideo.vue`](../../hoodik/web/src/components/preview/PreviewVideo.vue:68), `onVideoError` retourne dès que `mediaSource` existe. Les événements `SourceBuffer.error` sont écoutés pendant l’append puis retirés à la fin de l’opération (`:193-219`); le listener `MediaSource.error` visible sert à l’ouverture (`:260-279`). Une erreur de décodage/lecture émise après `updateend` peut donc être ignorée au lieu d’afficher une erreur ou une reprise.

**Statut :** risque probable à forte priorité, identifié par lecture du flux; pas encore reproduit dans un vrai navigateur.

**Correction apportée :** listeners de durée de lecture sur vidéo, `MediaSource` et `SourceBuffer`, avec nettoyage aux transitions de source et aux erreurs. Les tests ciblés couvrent erreurs tardives, timeout sans événement terminal et annulation/remplacement. La commande `timeout 660s ./scripts/test.sh --web-unit services/media/videoSidx.spec.ts services/media/mseBufferPolicy.spec.ts tests/preview/PreviewVideo.test.ts` a réussi : 3 fichiers, 49 tests, 23 s. Cela ne remplace pas un essai Chromium/Firefox.

### P2 — Les attentes MSE n’étaient pas bornées par un délai interne

`appendChunk` se résout sur `updateend`, rejette sur `error`/annulation, et l’éviction attend aussi les événements du `SourceBuffer`. Si le navigateur n’émet aucun événement terminal, le travail asynchrone peut rester suspendu jusqu’à une annulation externe. Les faux objets des tests terminent leurs opérations en microtâche et ne simulent pas ce silence.

**Correction apportée :** append et remove/éviction partagent un watchdog de 30 secondes; à expiration, la génération est invalidée et le lecteur nettoyé une fois, sans réessayer un append à l’état inconnu. Les tests synthétiques passent; l’absence d’essais navigateur réels et le caractère fixe du délai restent des limites.

### P1 — Le prototype catalogue ne peut pas encore devenir un stockage E2EE

La décision révisée le 10 décembre fixe le delta immuable `devices/delta_<deviceId>_<ts>_<opId>.json`, retire les extensions du wire v1, et définit `/.cloudmix/` comme zone réservée reconnue et protégée côté serveur ([décision](decision_media_record_v1.md)). Le serveur voit des noms chiffrés; le filtre seul ne protège pas listes, recherches, sélecteurs, exports, MCP, accès directs ou partages récursifs. Cette décision ne lève pas le blocage d’implémentation : aucun stockage ne peut démarrer avant les contrôles d’accès et tests d’exclusion, ni avant que les clients Web/Dart implémentent les opérations, causalité, conflits, tombstones, restauration, compaction et reconstruction du maître.

Les modèles TypeScript/Dart sont des prototypes locaux. Le code de fusion précise qu’il s’agit d’une projection locale, pas d’un résolveur de conflits interappareils ([catalog.ts](../../hoodik/web/services/media/catalog.ts:492)); pourtant le point de contrôle de Phase 3 exige éditions concurrentes et suppressions cohérentes ([plan Media Center](plan_media_center_hoodik.md:314)).

**Impact :** connecter maintenant ces parseurs au stockage créerait un format non approuvé, risquerait une fuite des noms/catalogue et laisserait les conflits multiappareils irrésolus.

**À résoudre :** implémenter le contrat désormais défini : marqueur/capacité serveur pour la zone réservée; exclusions de liste, recherche, accès UUID, sélecteurs, exports, MCP, cache/SAF et partage récursif; validation d’un schéma delta exact partagé; convergence causale, conflits exposés, tombstones, restauration, appareils actifs, compaction et reconstruction. En attendant, ne rien persister et garder les suggestions locales/non confirmées.

### P2 — Les validations Web/Dart ne partagent pas encore un corpus contractuel

Les parseurs et modèles sont dans deux sous-dépôts et leurs tests sont séparés. Les audits n’ont pas trouvé de fixtures communes qui prouvent l’égalité de sérialisation. Les deux côtés acceptent des nombres finis; la conversion des entiers JSON supérieurs à la précision sûre JavaScript mérite un test de parité avant d’être utilisée pour des identifiants ou tailles.

**Impact :** un client peut accepter puis réécrire différemment une fiche que l’autre client lit; les entiers JSON supérieurs à `Number.MAX_SAFE_INTEGER` peuvent notamment perdre de la précision côté JavaScript. Ce risque devient critique seulement lorsque la persistance sera autorisée.

**Correction partielle :** corpus partagé v1 base-only créé avec un cas valide et six invalides; Web passe 29 tests sur `catalog.spec.ts` et `tmdbProvider.spec.ts`. Les tests Dart n’ont pas été exécutés. La précision des nombres au-delà de `Number.MAX_SAFE_INTEGER`, les doublons et toutes les limites de taille/profondeur restent à établir selon le contrat, sans inventer de nouvelles bornes.

### P2 — TMDb ne peut pas encore prouver le passage par le VPN

L’adaptateur TMDb exige un booléen `protectedRouteReady` fourni par l’appelant ([tmdbProvider.ts](../../hoodik/web/services/media/providers/tmdbProvider.ts:21)); le README fournisseur demande aussi de confirmer la route protégée et CORS ([README providers](../../hoodik/web/services/media/providers/README.md:7)). Aucun appelant intégré ne fournit actuellement une preuve liée à l’état réel du tunnel.

**Impact :** si un futur écran passe `true` par simple déclaration, des titres et identifiants pourraient sortir par la connexion directe, contrairement au contrat. Le fournisseur doit rester désactivé tant que l’état réseau n’est pas prouvé.

**À résoudre :** définir un signal de route vérifiable par le mécanisme VPN approuvé, valider CORS et attribution TMDb, et tester que tunnel indisponible implique zéro requête directe. Pas de proxy transmettant des titres en clair.

### P2 — Les plans de validation divergent et vieillissent

Le [plan de six heures](plan_6h_sentinel_metadonnees.md:135) conserve des résultats antérieurs et des validations annoncées comme en attente. Le haut du [plan Media Center](plan_media_center_hoodik.md:18) conserve aussi des suites à 893 et 953 tests et un build annoncé réussi; la Phase 5 (`:330`) reflète maintenant la validation du 10 décembre : tests ciblés 45/45, suite 1 019/1 019, type-check réussi, build expiré à 30 minutes. Ces textes sont des snapshots de vagues différentes, mais ils ne sont pas tous datés ou signalés comme historiques; un agent peut reprendre un état dépassé ou contradictoire.

**Impact :** décisions et reprises sont faites sur des statuts contradictoires, ce qui entraîne tests répétés ou conclusions fausses.

**À résoudre :** garder l’historique daté, mais désigner un seul état courant par vague et faire pointer les plans anciens vers ce journal; préciser commande, code de sortie, durée et limite.

### P2 — Des documents de référence peuvent être pris pour des instructions actives

Le README E2EE dit que le [document de remédiation externe](../../../plan_de_rem_diation_et_sp_cification_agent_autonome_uwuu.md) est une entrée de conception et que la spécification maître et les décisions actives priment. Ce document externe contient toutefois des prescriptions incompatibles avec les consignes courantes, dont une licence racine à créer, une application `cloudmix-web` séparée et des commits atomiques. Le plan de six heures répète la hiérarchie correcte, mais un agent qui ouvre d’abord le document importé peut prendre ces propositions pour un mandat.

Le plan Media Center a aussi une Phase 6 décrivant des changements déjà préparés dans le client Flutter. La demande active exclut le développement Android dans cette vague; ces modifications doivent rester préservées sans devenir une priorité implicite.

**À résoudre :** lier chaque document importé à son statut (historique, hypothèse, non normatif), conserver la règle de priorité près de chaque plan exécutable et demander que toute tâche worker cite la décision maîtresse pertinente. Garder Android, licence globale et nouvelle application Web hors périmètre tant que les instructions actives ne les autorisent pas.

### P3 — Les toolchains installées ne sont pas toutes épinglées

`install.sh` installe Rust `stable` et Flutter `stable`, tandis que Node et Go sont contrôlés par une version minimale plutôt que verrouillés à une version exacte ([install.sh Rust](../../install.sh:153), [install.sh Flutter](../../install.sh:226)). Les submodules Hoodik et client, eux, concordent avec les gitlinks de `HEAD`.

**Impact :** un checkout identique peut compiler différemment après évolution des canaux `stable`, ce qui rend les régressions difficiles à reproduire.

**À résoudre :** confirmer le niveau de reproductibilité attendu; si nécessaire, fixer les versions Rust/Flutter/Node/Go utilisées par la CI et le développeur et consigner leur provenance. Ne pas changer les versions avant de connaître les contraintes amont.

### P3 — L’état Git ne fournit pas de baseline propre pour attribuer les régressions

Le dépôt racine et les deux sous-dépôts sont modifiés, avec de nombreux fichiers non suivis, notamment des modules Media Center et leurs tests. Les tests exécutés reflètent donc l’ensemble du checkout local, pas une seule série de diffs attribuable à cette vague. Aucun nettoyage ou reset n’a été effectué.

**Impact :** une régression ou une lenteur ne peut pas être imputée avec certitude à une modification précise sans baseline propre; les comparaisons de performance sont fragiles.

**À résoudre :** conserver ce checkout intact et, si une comparaison devient nécessaire, créer un worktree/clone isolé à partir d’une révision connue; ne pas déplacer ni supprimer les fichiers locaux existants.

## Solutions associées à chaque problème

Les numéros ci-dessous correspondent au classement global. Les lignes marquées **bloquées** ne doivent pas être transformées en code tant que l’autorité citée n’a pas tranché. Les autres corrections peuvent être développées sur le checkout actuel en gardant les voies de fichiers disjointes.

### Rang 1 — Catalogue E2EE : appliquer le contrat et prouver le masquage avant tout stockage (**bloqué**)

1. Implémenter le schéma delta exact et le `catalog.sync_state.json`; partager le code/fixtures de causalité, HLC et vecteur contigu Web/Dart.
2. Appliquer le marqueur serveur `cloudmix_catalog`, le contrôle d’accès réservé et les exclusions de liste, recherche, accès direct, sélecteurs, exports, MCP, partage récursif, cache hors ligne et SAF.
3. Implémenter conflits visibles, tombstones, restaurations concurrentes, déplacement, ack/revocation d’appareil, compaction atomique en snapshot et reprise après corruption.
4. Tant que tous les tests d’exclusion et de convergence ne passent pas, garder extraction/projection en mémoire; ne pas créer le dossier, écrire/synchroniser/chiffrer le catalogue ni persister des extensions.

**Critère de sortie :** le contrat maître révisé est appliqué; tests de lecture/écriture et non-exposition sur toutes les surfaces, tests multiappareils et de reprise passent; le corpus prouve la compatibilité des lecteurs v1 stricts. Aucun de ces critères ne peut être remplacé par un filtre de grille.

### Rang 2 — Quotas et agrégats : empêcher l’overflow et préserver les entiers

1. Utiliser une comparaison qui ne peut pas déborder pour l’usage existant plus la taille demandée; traiter un total négatif/incohérent ou un dépassement comme quota dépassé. Appliquer la même règle à création, tar, fork, upload multikey et limites d’instance.
2. Refuser les conversions implicites `u64 as i64`; garder les valeurs en `u64`/`u128` jusqu’à une validation et une conversion explicitement bornée.
3. Remplacer l’agrégat `Numeric(f64)` sur les chemins de quota par la lecture des tailles entières exactes et une accumulation `u128` vérifiée, portable PostgreSQL/SQLite.
4. Tester somme sous la limite, limite égale, dépassement de `i64::MAX`, quota nul, usage négatif et entrée `u64::MAX` via le wrapper Rust, pas par `cargo test` direct.

**État :** correctif appliqué aux crates storage/shares. La commande wrapper a compilé jusqu’à `storage` puis a reçu SIGINT volontaire après 742 s pendant le linking, avant le démarrage des tests; les tests `shares` ne sont pas lancés. Le dispatch du wrapper Rust est testé, code 0; les helpers Rust ne sont pas validés. Un warning d’import `Numeric` devenu inutilisé subsiste dans `storage/src/repository/query.rs`.

**Risque résiduel :** les nouvelles agrégations exactes lisent toutes les tailles de fichiers puis font `.all()` en mémoire dans storage (usage utilisateur et instance) et shares (instance). Le coût est O(nombre de fichiers) et peut augmenter la latence/RAM; une agrégation SQL exacte commune PostgreSQL/SQLite n’a pas été retenue, car SeaORM décode BigDecimal SQLite via `f64`. Les statistiques d’usage non utilisées par les gardes quota conservent encore `Numeric(f64)` et peuvent perdre de la précision au-delà de `2^53`.

### Rang 3 — Netgate/Sentinel : rendre l’état mock explicite et garder l’egress réel bloqué

1. Pour le binaire actuel, conserver le mock seul et vérifier par test qu’il ne retourne jamais `Ready=true`; garder `egress_ready=false` dans la réponse du service simulé.
2. Ne pas assouplir l’OpenAPI ni ajouter une valeur/propriété (`simulated`, `unknown`, etc.) sans vérifier le contrat maître et obtenir une décision compatible. Lorsqu’un driver réel sera autorisé, réviser simultanément la sémantique du contrat, le handler et les tests; `kill_switch: armed` ne doit jamais être traité seul comme preuve pare-feu.
3. Définir un canal inter-conteneurs étroit, authentifié et à privilèges minimaux, avec contrôle d’accès vérifiable; ne jamais tenter de joindre directement un endpoint loopback du pod depuis Netgate.
4. Avant production seulement : épingler SDK/CLI/sing-box, implémenter `Driver`, prouver fail-closed, DNS/IP de sortie, perte de tunnel et micro-segmentation, puis fournir l’authentification forte exigée par l’Admin.

**Critère de sortie de cette vague :** le mock reste explicitement simulé dans la documentation, le test garantit `Ready=false`, et les consommateurs ne l’interprètent pas comme egress protégé. Le décalage latent handler/OpenAPI est conservé comme prérequis d’une future révision, pas corrigé en inventant un statut. Aucun driver réel, wallet, RPC, tunnel, service ou exposition publique ne doit être lancé.

### Rang 4 — Limites cgroup et propriété des services (**corrigé, couverture partielle**)

Le correctif décrit ci-dessus est en place : identifiants par chemin, vérification des propriétés effectives avant et après démarrage et arrêt limité aux unités du checkout; les slices ne sont pas arrêtées.

**État restant :** `scripts/tests/test_cgroup_ownership.sh` réussit via le wrapper (code 0), mais ne couvre pas explicitement les clones concurrents, l’absence de slice et tous les chemins d’un démarrage complet simulé. Ajouter ces cas si l’on prolonge ce lot. Les vrais services n’ont pas été démarrés.

### Rang 5 — Lecteur MSE : erreurs visibles, attentes bornées et limites explicites (**correctif synthétique validé**)

Listeners de cycle de vie et watchdog 30 secondes sont implémentés; les tests ciblés couvrent événements tardifs, absence d’événement terminal et annulation/remplacement. Garder les limites suivantes visibles : SIDX direct v0/v1 seulement, fallback sans index borné, éviction temporelle souple; aucun seuil temporel ne prouve un budget RAM.

**État restant :** 49/49 tests synthétiques sur les trois fichiers vidéo (23 s). Essais fMP4 dans Chromium et Firefox et mesures de seek/RAM restent à faire; aucune revendication de conformité navigateur ou budget mémoire.

### Rang 6 — Wrapper de tests : permettre les reprises par étape

Les modes isolés Web build, build diagnostique non-minifié, Go test/vet, Flutter analyse/tests et test shell sont ajoutés; ils repassent par le garde mémoire, le scope cgroup et les délais du wrapper. Les étapes impriment leur durée. Le SDK Flutter du checkout est sélectionné avant le PATH générique. Le dispatch et les cas d’arguments, traversal, symlink et échec de création de scope sont testés. La suite complète reste séquentielle et fail-fast, mais une étape peut se relancer seule.

**État restant :** Go tests/vet, type-check Web et tests shell dispatch/cgroup passent. L’analyse Flutter via le SDK du checkout ne signale plus les deux warnings Dart corrigés, mais termine non-zéro avec 306 diagnostics `info`, surtout imports Flutter dépréciés; ne pas les masquer globalement. La suite Flutter complète a rendu 76 tests réussis, deux tests d’auth ont expiré après 30 s, puis SIGINT volontaire à 10m33 pendant le chargement de `files_client_virtual_id_test.dart`. Aucun résultat de ce dernier fichier n’est attesté; le SIGINT et les erreurs de nettoyage qui suivent ne sont pas des échecs du test lui-même. Isoler ces trois fichiers avec `--flutter-test-file`. Le test dispatch vérifie codes enfants non nuls et timeout simulé.

### Rang 7 — Build Web : obtenir des mesures avant de changer les limites

**État expérimental :** le wrapper a exécuté `--web-build-unminified` sous les mêmes plafonds; après 12m40 il est resté à `rendering chunks` et a été interrompu par SIGINT. À la dernière mesure, Node utilisait ~985 Mio RSS, le scope ~1,09 Gio et `memory.events high` dépassait 1,19 million, avec `max=0` et `oom=0`. La minification seule n’explique donc pas le point d’arrêt; le coût de rendu des chunks/plugins et la pression répétée au seuil mémoire restent à isoler.

1. Exécuter `vite build` uniquement par un nouveau mode isolé du wrapper, initialement sous les mêmes plafonds.
2. Journaliser durée par phase, RSS et `memory.events`; activer le diagnostic Rollup/Vite et GC dans une exécution reproductible. Comparer les modes média désactivé/activé sans modifier d’autres variables.
3. Si la trace pointe vers un hook/service worker, isoler sa contribution; si elle montre de la pression mémoire, optimiser le graphe ou le build avant de revoir les limites, après preuve de compatibilité cgroup.
4. Ne jamais attribuer l’expiration au seul module média et ne pas relever CPU/RAM/swap simplement pour obtenir un succès.

**Critère de sortie :** build complet terminé dans son plafond, ou rapport de profilage qui identifie le coût et un correctif mesuré; aucun artefact ignoré ne doit être présenté comme livrable validé sans statut Git inspecté.

### Rang 8 — Orchestration Neon : aligner la source de vérité sans toucher aux secrets

1. Faire utiliser au checkpoint l’installation et la configuration propres au workspace, en donnant explicitement le chemin de projet; installer/réparer `neon-status` ou faire échouer le protocole de démarrage clairement. Cela dépend de l’installation Neon portable hors du dépôt et ne doit pas modifier son `.env`.
2. Comparer le budget effectif retourné à `.neon/runtime-config.json` et s’arrêter si les six heures, la concurrence ou les délais diffèrent; ne pas lire ni afficher les valeurs secrètes du `.env`.
3. [Fait] `docs/ai/INDEX.md` pointe vers README E2EE, bonnes pratiques, décisions et plans sans dupliquer de règle normative. Garder les tâches sur voies disjointes et faire tourner quatre workers si le plafond effectif ne permet pas de les lancer simultanément.

**Critère de sortie :** status/checkpoint explicite et concordant, règles projet découvrables, limite de concurrence respectée. L’index E2EE est en place; le raccordement des commandes Neon à la bonne configuration reste externe et non résolu.

### Rang 9 — TMDb : remplacer l’affirmation par une preuve de route (**bloqué pour activation**)

Garder `enabled=false` tant que le tunnel n’est pas approuvé et observable. Avant intégration, remplacer le booléen libre `protectedRouteReady` par une capacité provenant du contrôleur VPN approuvé, qui peut prouver l’état du tunnel, de la route et du DNS. Tester zéro requête quand la preuve est absente, expirée ou révoquée; vérifier CORS, consentement et attribution TMDb. Aucun proxy ne doit recevoir les titres en clair.

**Critère de sortie :** tests sur fausse preuve/coupure dans un harnais local; activation réelle différée jusqu’à validation de sécurité et contrat.

### Rang 10 — Documentation : conserver l’historique sans le confondre avec l’état courant

Garder un journal courant daté par vague avec commandes, codes, durées et limites; marquer explicitement les anciens résultats comme historiques; faire pointer les plans et README vers le journal et l’audit. Le 10 décembre, le plan six heures a reçu un état de validation courant et le haut du plan Media Center a été marqué historique.

**Critère de sortie :** aucun plan actif ne présente un ancien résultat comme statut actuel et chaque nouvelle vague remplace le pointeur d’état courant sans effacer l’historique utile.

### Rang 11 — CI Flutter/Dart : décider et expliciter la couverture automatisée

Le workflow `.github/workflows/ci.yml` n’exécute pas Flutter/Dart, alors que le script local README les inclut. Si l’analyse et les tests client doivent bloquer une fusion, ajouter un job CI reproductible avec version Flutter explicite, cache de dépendances contrôlé et commandes `flutter analyze`/`flutter test`. Si ce coût est volontairement exclu, indiquer clairement que les contrôles Flutter sont locaux et suivre leur résultat dans le journal de validation. Ne pas masquer les diagnostics `info` par défaut sans décision de qualité.

**Critère de sortie :** la politique de gate Flutter est décidée et les documents/CI concordent; toute nouvelle job passe les tests du workflow sans lancer Android.

### Rang 12 — Parité TypeScript/Dart (**corpus commun ajouté; exécution Dart en attente**)

Créer un corpus commun de JSON conforme au wire format maître v1 uniquement, sans champ `extensions` non approuvé. Faire exécuter les mêmes fixtures dans les deux dépôts pour parse, validation, sérialisation et round-trip; inclure précision entière, dates, limites de profondeur/taille, champs inconnus, doublons et formes malformées.

**Critère de sortie :** les deux clients donnent les mêmes catégories d’erreur et le même JSON canonique pour chaque fixture, sans persistance branchée.

### Rang 13 — Reproductibilité et attribution des régressions

1. Garder le checkout courant et tous ses fichiers non suivis intacts.
2. Pour profiler une régression, faire une comparaison dans un checkout isolé à SHA connu et épingler les deux gitlinks; relever versions exactes de Node, Go, Rust, Flutter, Yarn et dépendances.
3. Ne figer les toolchains dans `install.sh` qu’après accord sur leur matrice de support et validation sur Fedora ciblée.

**Critère de sortie :** une régression peut être reproduite sur le même SHA et le même ensemble de toolchains sans normaliser les modifications locales actuelles.

## Limites de preuve à conserver

- Validations réussies antérieures : Web ciblé 78/78 sur cinq fichiers, type-check Web (41 s), Go tests (code 0), Go vet (code 0), tests dispatch wrapper (code 0) et cgroup simulé (code 0). Les anciens résultats Web complets 1 019/1 019 et vidéo 45/45 datent d’avant ces derniers changements.
- Analyse Flutter via le SDK du checkout : deux warnings `unawaited_return_in_try_block` ont été corrigés avec `await`; nouvel essai terminé avec 306 diagnostics `info` et code non nul. Il reste à isoler une analyse fichier ciblée, sans masquer les informations globalement.
- Tests Flutter ciblés, via `./scripts/test.sh --flutter-test-file <fichier>` avec plafond wrapper de 600 s (enveloppe observée de 660 s) : `auth_client_register_test.dart` 4/4 en 4,70 s; `auth_client_signature_login_test.dart` 4/4 en 3,69 s; `files_client_virtual_id_test.dart` 3/3 en 4,36 s. Les deux tests d’auth utilisent un adaptateur HTTP local simulé; les timeouts internes de 30 s du run précédent ne se reproduisent ni isolément ni dans le run complet final. Classement : timeout de contexte runner/surcharge probable, cause précise non établie; aucune dépendance réseau externe démontrée.
- Suite Flutter complète, `timeout --signal=INT --kill-after=30s 1860s ./scripts/test.sh --flutter-test` : fin en 312,49 s, 1 853 réussis, 32 échoués, 3 ignorés, code non nul. Les 32 échecs rapportés sont des comparaisons golden (fichiers `account`, `login`, `preview` observés; différences jusqu’à 84,41 % / 1 111 376 pixels et aussi 0,12 % / 1 594 pixels). Les fichiers de diagnostic restent sous `hoodik-client/test/goldens/failures`; aucune golden n’a été régénérée. Aucun timeout d’auth dans ce run.
- Tentatives Flutter complètes interrompues : à `MemoryHigh=1280M` / `MemoryMax=1536M`, SIGINT après 1 399 s au test `log_redactor_screen_test.dart` (1 236 réussis); le runner était dans `mem_cgroup_handle_over_high`, pression mémoire complète jusqu’à 66,98 %, sans OOM. Avec `MemoryHigh=1472M` / `MemoryMax=1536M`, le scope a ensuite subi un OOM-kill à 301,8 s et 1,5 Gio de pic. Le wrapper applique maintenant `MemoryHigh=1792M`, `MemoryMax=2G`, aucun swap, garde préalable `MemAvailable >= 3 Gio`; `./scripts/test.sh --preflight` passe. Ces plafonds concernent les tests; les limites des services locaux restent à 1G/1536M.
- Tests quota Rust, sous wrapper et plafonds antérieurs de test `MemoryHigh=1280M` / `MemoryMax=1536M` : `./scripts/test.sh --rust-test storage quota::tests` passe, 1/1 en 24,89 s; `./scripts/test.sh --rust-test shares quota::tests` passe, 1/1 en 12,79 s. Les commandes ont réellement affiché `Running unittests` et le résumé de test. Avant le relèvement du seuil mémoire, les deux commandes avaient chacune expiré à 1 800 s dans l’édition de liens, avant le démarrage des tests; `memory.events high` était fortement incrémenté, sans OOM observé pour le scope shares. Le correctif en flux storage a été retesté et ne produit plus le warning d’import `Numeric` dans `query.rs`.
- Build Web diagnostique instrumenté : `HOODIK_VITE_CHUNK_TIMING=1 timeout --signal=INT --kill-after=30s 1860s ./scripts/test.sh --web-build-unminified` passe en 28,29 s (Vite `built in 26.40s`, 2 450 modules transformés, pic cgroup 1,3 Gio). Les hooks de rendu par chunk ont fonctionné; le heartbeat de 45 s n’a pas été observé puisque le build a fini avant son premier intervalle. Le diagnostic non-minifié antérieur avait été arrêté à 12m40 sous les anciens plafonds; aucune suite Web plus large ni aucun build de production n’a été lancé dans cette reprise.
- CI : le workflow GitHub ne comporte pas de job Flutter/Dart. Décider si cette couverture est exigée avant d’ajouter un job; documenter l’absence dans tous les cas.
- Aucun Chromium/Firefox réel, mesure de budget RAM MSE, Sentinel réel, egress, tunnel ou stockage catalogue n’a été validé ou activé.

- Les tests MSE sont synthétiques; aucun test Chromium/Firefox réel, seek rapide réel ou mesure RAM navigateur n’est attesté.
- SIDX direct v0/v1 seulement; références hiérarchiques/non prises en charge reviennent au séquentiel. Le fallback sans index est borné et ne sait pas garantir un seek arbitraire hors fenêtre.
- L’éviction MSE est une limite temporelle souple (180 s / 30 s arrière), pas un budget mémoire dur.
- L’ancienne analyse Flutter arrêtée code 143 à cause du PATH SDK incorrect est historique; le nouveau wrapper affiche maintenant chemin/version SDK. Les résultats actuels sont ceux énumérés ci-dessus.
- Aucun Sentinel réel, paiement, tunnel, exposition publique ou déploiement n’est couvert par cet audit.
- Les blocages d’implémentation restent actifs pour le catalogue; consentement/licence et preuve de route restent nécessaires à TMDb; Sentinel réel et l’infrastructure attendent encore leurs contrôles/approbations externes. Le contrat catalogue a été clarifié, mais la décision seule ne lève aucun prérequis technique.

## Ordre de travail recommandé

1. Raccorder le runtime Neon au workspace et rendre le budget/état sans ambiguïté.
2. Implémenter le marqueur/contrôle d’accès réservé et la fusion Web/Dart définis par le maître avant tout raccordement au stockage; ne pas contourner les décisions actives.
3. Aligner le contrat Netgate avec les comportements déclarés; concevoir et auditer le canal isolé avant toute intégration réelle.
4. Vérifier l’appartenance cgroup des unités démarrées et l’isolation par checkout avant d’affirmer leurs plafonds.
5. Traiter les 32 comparaisons golden échouées dans la suite Flutter complète; garder les diagnostics Web instrumentés et n’élargir les validations Web que si les tests ciblés l’indiquent.
6. Corriger l’observabilité des erreurs MSE tardives et tester les événements manquants dans le harnais synthétique; planifier ensuite les essais navigateur réels.
7. Ajouter des fixtures communes TS/Dart et prouver le garde VPN/CORS avant d’activer TMDb.
8. Faire pointer les anciens plans vers un statut de vague daté et unique et épingler les toolchains si requis.

## Méthode et traçabilité

### État de clôture de la première passe d’audit (historique, avant implémentation)

Seconde passe sur orchestration, scripts, cgroups, submodules, lecteur MSE/SIDX, catalogue/TMDb et Netgate/OpenAPI, complétée par lecture des décisions/plans et états Git. À la clôture de cette passe, la suite Web complète avait passé **123 fichiers / 1 019 tests**, les tests ciblés vidéo **45/45**, et le type-check Web avait réussi. Le build avait expiré à 30 minutes, avant Go/Flutter. Aucun changement produit n’avait été effectué pendant cette passe d’audit. Les résultats post-implémentation figurent dans « Limites de preuve à conserver » ci-dessus et remplacent ce snapshot pour l’état actuel.
