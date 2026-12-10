# Décision — conformité au catalogue maître v1

**Statut :** décision révisée le 10 décembre 2026 à la demande du propriétaire. Le wire format maître v1 reste fermé aux clés `extensions`; les métadonnées confirmées utilisent seulement les champs v1 déjà définis. Les deltas append-only horodatés sont la forme normative. `/.cloudmix/` est une zone système réservée, identifiée et protégée côté serveur. La décision de contrat n’autorise pas encore la persistance dans le checkout courant : les protections serveur, toutes les exclusions de surface et la convergence multiappareil doivent d’abord être implémentées et vérifiées.
**Autorité :** cette décision précise la spécification maître (§5.2) et remplace les anciennes sections en attente de ce document. Le maître et cette décision forment désormais le contrat; tout plan dérivé doit s’y conformer.

## Forme de référence

L’enveloppe JSON est celle de la spécification maître :

```json
{
  "schema_version": 1,
  "updated_at": "2026-12-09T00:00:00Z",
  "items": {
    "<hoodik_file_uuid>": {
      "node_id": "<hoodik_file_uuid>",
      "parent_folder_id": "<hoodik_folder_uuid>",
      "category": "video",
      "mime_type": "video/mp4",
      "plaintext_size": 4294967296,
      "title": "Inception",
      "original_filename": "Inception.2010.1080p.mp4",
      "thumb_node_id": null,
      "created_at": "2026-12-08T20:15:00Z",
      "tags": ["sci-fi", "favoris"],
      "media": {
        "duration_sec": 8880,
        "width": 1920,
        "height": 1080,
        "video_codec": "avc1",
        "audio_codec": "mp4a",
        "series": null,
        "season": null,
        "episode": null,
        "artist": null,
        "album": null,
        "track_number": null,
        "excerpt": null
      },
      "playback": {
        "position_sec": 2535,
        "completed": false,
        "last_played_at": "2026-12-08T22:30:00Z"
      }
    }
  }
}
```

Les clés `schema_version`, `updated_at`, `items` et les champs d’élément listés dans la spécification maître forment le **wire format de base approuvé**, en `snake_case`. La catégorie de l’élément reste la famille primaire `video`, `audio`, `image` ou `document`; elle ne devient pas `movie`, `show` ou `episode` sur la seule base du MIME.

## Extensions retirées du wire v1

`extensions`, `media_metadata_provenance` et `media_fingerprint` sont retirés du wire v1. Les lecteurs et sérialiseurs v1 doivent rejeter les clés inconnues. L’état de provenance, les empreintes d’extraction et les suggestions non confirmées restent en mémoire uniquement. Une future extension exige une nouvelle version explicite du schéma, un corpus de compatibilité Web/Dart et une migration; aucun producteur v1 ne peut l’émettre.

La confirmation est un geste explicite portant sur une suggestion et ses champs affichés. Avant confirmation, aucun champ de suggestion n’est projeté dans le catalogue. Après confirmation, seules les propriétés existantes du maître v1 peuvent être écrites : `title`, `tags`, et les champs explicitement présents sous `media` ou `playback`; les champs absents du contrat (`year`, genres, affiche, backdrop, identifiants de collection et provenance) ne sont pas persistés. Le client garde localement la provenance et la preuve de confirmation; le serveur ne reçoit toujours que le blob chiffré.

`category` demeure la famille MIME maître et n’est jamais remplacée par une étiquette éditoriale. Les suggestions concurrentes gardent leur provenance dans l’interface et ne sont pas départagées automatiquement.

Les deux clients peuvent utiliser des propriétés idiomatiques en mémoire, mais leur parseur/sérialiseur v1 doit lire/écrire exactement les clés snake_case du maître. Aucun format camelCase concurrent n’est accepté. Les prototypes conservent encore des champs d’extension volatils pour la fusion locale; les parseurs/sérialiseurs wire v1 rejettent ces champs et ils ne sont pas raccordés à une écriture Hoodik.

## Chemin des deltas et fusion multiappareil

Le chemin unique est `devices/delta_<deviceId>_<ts>_<opId>.json`; `deviceId` est un identifiant CSPRNG opaque de 128 bits codé en base32 minuscule sans padding (26 caractères `[a-z2-7]`), `ts` est l’écriture décimale sans zéro initial de `physical_ms`, et `opId` un UUIDv4 canonique minuscule. Chaque fichier porte exactement une opération, est immuable et append-only, et son `op_id` et `physical_ms` doivent correspondre au nom.

Le JSON chiffré du delta contient `schema_version`, `device_id`, `device_seq`, `op_id`, `target_node_id`/`generation_id` selon l’action, `target_device_id` uniquement pour `revoke_device`, `source_generation_id` uniquement pour `restore_node`, `action` (`set_field`, `clear_field`, `delete_node`, `restore_node`, `acknowledge`, `revoke_device`), `field_path` et `value` selon l’action, `clock: {physical_ms, logical}`, `observed_vector`, `resolves_op_ids` pour une résolution de conflit de champ et `resolves_tombstones` pour une restauration. `resolves_op_ids` est une liste unique non vide d’au plus 256 UUIDv4, permise seulement pour `set_field`/`clear_field`; chaque identifiant doit désigner une version du frontier courant du même nœud, génération de projection et champ, observée par le vecteur. Après restauration, une version héritée conserve son `op_id` d’origine et peut donc porter un `generation_id` source différent de la génération de projection. Lorsqu’une opération observe une ou plusieurs alternatives d’un conflit courant, elle doit porter `resolves_op_ids` contenant exactement toutes les alternatives de ce champ/génération qu’elle observe; une mise à jour qui observe un conflit sans cette clé est mise en quarantaine. Les alternatives non observées restent en conflit. Un client ne supprime aucune alternative qu’il n’a pas explicitement citée. `physical_ms`, `logical` et `device_seq` sont des entiers sûrs JSON au plus `2^53-1`; avant épuisement, le client doit créer un nouvel identifiant d’appareil et conserver l’ancien dans le registre d’acquittement/révocation. Le nom du delta doit correspondre à la grammaire canonique; les valeurs mal formées sont rejetées. Pour les opérations ordinaires, le vecteur contient le plus grand préfixe contigu connu et appliqué par appareil; pour `acknowledge`, il désigne explicitement le vecteur acquitté. Une séquence reçue hors ordre reste en attente et ne fait pas sauter le trou. Une opération observe une autre opération si son vecteur couvre le `device_seq` de celle-ci. Soient l’état local `L=(L.p,L.l)`, la dernière horloge distante appliquée `R=(R.p,R.l)` (absente = `(0,0)`) et l’heure murale courante `W`; calculer `P=max(W,L.p,R.p)`, puis `C=max(L.l,R.l)+1` si `P=L.p=R.p`, `C=L.l+1` si seul `P=L.p`, `C=R.l+1` si seul `P=R.p`, sinon `C=0`. Enregistrer `(P,C)` avant émission. Les mises à jour sont fusionnées par champ, jamais par remplacement de fiche complète. Une écriture causale plus récente remplace l’ancienne; deux écritures concurrentes sont toutes deux conservées comme conflit. La valeur gagnante affichée est déterminée par l’ordre `(physical_ms, logical, device_id, op_id)` et les alternatives restent visibles jusqu’à résolution explicite, qui émet une nouvelle opération référençant les `op_id` observés. Un `op_id` déjà vu avec un contenu différent invalide toutes ses variantes : elles sont mises en quarantaine et exclues de la projection après reconstruction/union des snapshots; aucun résultat reconstruit ne dépend de leur ordre d’arrivée. Tant qu’un conflit d’`op_id` n’a pas été reconstruit sans ses variantes, la compaction est interdite. Un doublon de contenu est ignoré idempotemment.

`clear_field` produit un tombstone de champ. `delete_node` produit un tombstone du `generation_id` courant et domine toutes les écritures concurrentes/antérieures de cette génération. `restore_node` crée un nouveau `generation_id`, porte `source_generation_id` et référence dans `resolves_tombstones` tous les tombstones observés de cette génération source, et seulement ceux-là. Le client restaure explicitement cette génération source; ses champs sont copiés vers la nouvelle génération. Des suppressions concurrentes d’autres générations restent conservées comme branches supprimées et ne sont pas choisies implicitement. Les opérations tardives de l’ancienne génération ne sont pas appliquées à la nouvelle. Deux restaurations concurrentes restent en conflit; la génération gagnante est déterminée par HLC total, mais l’autre génération et ses valeurs sont gardées jusqu’à résolution explicite. Le déplacement ne modifie que `parent_folder_id`. `catalog.sync_state.json` est l’état dérivé chiffré des générations, gagnants/conflits, tombstones et vecteur de compaction. Un instantané immutable unique `snapshots/snapshot_<snapshotId>.json` regroupe l’index et cet état dérivé; les caches `catalog.index.json` et `catalog.sync_state.json` sont reconstruisibles. L’instantané est écrit en un seul nouvel objet immuable et devient candidat après relecture/déchiffrement et validation complète. Les instantanés concurrents restent tous conservés; on choisit comme base le snapshot dont le vecteur domine les autres, ou on rejoue l’union des deltas si les vecteurs sont incomparables. Une opération invalide/corrompue est mise en quarantaine sans perdre les autres données. Un `acknowledge` porte exactement le vecteur contigu effectivement appliqué (il ne s’acquitte pas lui-même); le client doit déjà posséder ce vecteur. La compaction est refusée si son vecteur dépasse l’état local, et ne supprime ni delta ni tombstone avant un `acknowledge` qui couvre ce vecteur compacté, pour chaque appareil actif; un `revoke_device` explicite porte `target_device_id` et le retire de l’ensemble actif après contrôle du propriétaire. Une opération dont l’identité, l’horloge, la séquence contiguë et le lien nom/contenu sont valides mais dont la sémantique est rejetée est consommée : son `op_id`/contenu est mémorisé pour l’idempotence, le vecteur contigu, la dernière HLC par appareil et la HLC globale avancent; elle est mise en quarantaine sans projection ni effet d’acquittement/révocation. L’opération mal formée ou hors séquence reste en quarantaine/en attente sans faire sauter un trou. Ces règles doivent être codées et testées dans les deux clients avant activation de l’écriture.

## Bornes et erreurs du prototype local

La sérialisation JSON UTF-8 ne dépasse pas 2 MiB par catalogue et un catalogue contient au plus 10 000 éléments. TypeScript et Dart appliquent les mêmes limites : identifiants 128 caractères; noms 4096; 128 champs de provenance; 256 candidats par champ et tags; texte et extraits 32 000 caractères; profondeur JSON 12; listes et objets 1024 entrées; clés d’objet 256 caractères; fournisseur 256; identifiant externe 512. Les nombres doivent être finis. Les dates sont RFC3339 dans le sous-ensemble JavaScript accepté, sans seconde intercalaire et avec au plus neuf chiffres fractionnaires.

Le parseur retourne uniquement `too_large`, `invalid_json`, `unsupported_version` ou `invalid_shape`. Il n’écrit aucun journal contenant titre, nom, tag, extrait ou valeur de média.

Les prototypes Web `nfoSuggestions.ts` et Dart `nfo_suggestions.dart` sont distincts du parseur du catalogue : chacun accepte uniquement du XML fourni par son appelant, limite l’entrée à 1 Mio UTF‑8, refuse DTD/ENTITY, racines inconnues et XML invalide, puis retourne des candidats `nfo` non confirmés avec evidence limitée à 256 caractères. Les deux bornent la structure à 20 000 éléments, 64 niveaux d’imbrication et 64 attributs par élément au maximum; Web applique un précontrôle lexical avant le DOM et Dart analyse les événements XML sans DOM. Ils convertissent le runtime NFO de minutes vers `media.duration_sec` en secondes, limitent les suggestions de genres à 256 et traitent le contenu de commentaires, CDATA et instructions de traitement comme du texte littéral. Ils n’effectuent aucune lecture réseau/fichier et ne sont raccordés ni à l’upload, ni à l’interface, ni à la persistance. Ces limites techniques ne modifient pas le wire format du maître.

Les parseurs de noms `filenameSuggestions.ts` et `filename_suggestions.dart` inspectent uniquement un nom et un MIME fournis par leur appelant. Ils ignorent les MIME hors `video/`, extensions non reconnues et noms dépassant 4 096 unités UTF‑16; ils retournent des suggestions de titre, année, épisode et résolution avec evidence limitée à 256 unités. Ces résultats `filename` sont toujours non confirmés et ne transforment pas la famille MIME en type éditorial confirmé. Aucun parseur ne lit le fichier, n’effectue de réseau ou ne persiste ses suggestions. `extensions.declared_resolution` reste uniquement un chemin candidat local et n’est pas approuvé pour le wire format.

## Fusion locale du prototype et limites

Un rafraîchissement doit nommer les sources réanalysées, même lorsqu’elles ne produisent plus de valeur; les appels externes peuvent être limités à des fournisseurs. Les annotations manuelles et les notes survivent aux rafraîchissements automatiques. Les valeurs automatiques périmées après changement du contenu sont écartées. La fusion locale garde les alternatives fournisseurs et reste déterministe. Une position de lecture courante n’est conservée que si l’empreinte du contenu correspond; elle ne doit pas être transposée à une nouvelle version du fichier.

### Zone réservée `/.cloudmix/` et masquage

Le nom logique `/.cloudmix/` du maître est conservé. Le serveur marque l’unique dossier racine comme `reserved_kind=cloudmix_catalog` dans ses métadonnées internes au moment de sa création. Cette marque n’est jamais fournie à l’utilisateur ni déterminée à partir d’un nom déchiffré; un dossier utilisateur déjà nommé `.cloudmix` n’est jamais adopté automatiquement. La création est idempotente et limitée à une API de service authentifiée du compte propriétaire. Le maître place aussi l’état dérivé `catalog.sync_state.json` à côté de l’index.

Le marqueur crée une frontière d’autorisation, pas seulement un filtre d’affichage : API de liste/recherche et accès direct refusés aux clients Drive ordinaires; sélecteurs, arborescences, exports, MCP, cache hors ligne et futur SAF omettent le dossier et ses descendants; les partages récursifs d’un parent excluent cette branche côté serveur et les partages visant la branche sont refusés. Les opérations catalogue utilisent une capacité réservée chiffrée et limitée au compte; elles n’accordent pas de droits aux participants d’un partage parent. Les contrôles doivent inclure lecture par UUID, copie, déplacement, suppression, pagination et réponses d’erreur pour empêcher tout oracle d’existence.

Le serveur a maintenant une migration pour le marqueur interne, une capability owner-scoped et un endpoint authentifié de bootstrap du dossier racine vide. Les filtres serveur couvrent les permissions ordinaires, listings/breadcrumbs, accès `by_id`, recherche/reindex pending et arbres de partage. Le test Rust ciblé reste à exécuter sous le garde mémoire; une revue vérifie les autres routes directes et la concurrence du bootstrap. Les surfaces client (sélecteurs, exports, MCP, cache hors ligne et futur SAF), l’API de deltas, la persistance et la synchronisation multiappareils ne sont pas livrées. Tant que ces contrôles et les tests Web/serveur/Flutter ne passent pas, aucun catalogue, delta ou autre donnée ne peut être écrit dans le Drive.

### Confirmation et fournisseurs externes

Les suggestions locales issues du nom, des NFO ou des métadonnées embarquées sont affichées avec leur source et exigent une action « Confirmer » par candidat/champ avant toute écriture. Le parcours de confirmation doit afficher les valeurs retenues et les champs qui seront enregistrés. La provenance reste une annotation locale temporaire, faute de champ v1 autorisé.

TMDb demeure désactivé et sans appel externe tant que le propriétaire n’a pas validé l’attribution/licence et le texte de consentement précis, et tant que l’application ne produit pas une preuve runtime vérifiable que la requête emprunte la route protégée approuvée. Un booléen appelant ne constitue pas cette preuve. Le consentement doit nommer TMDb, les champs transmis et l’adresse réseau visible, et être associé au titre exact; annulation, route indisponible, CORS ou absence de credential entraînent zéro requête.

## Audit du masquage de l’espace réservé

L’absence de SAF Hoodik est confirmée : le client Android ne déclare pas de `DocumentsProvider` aujourd’hui. Le besoin du maître concerne donc le masquage dans le futur fournisseur SAF et les surfaces Drive existantes. Un filtre limité à la grille ne suffit pas : la liste et la recherche Web déchiffrent les noms à plusieurs endroits, les sélecteurs de dossiers et les exports parcourent aussi l’arbre, et MCP expose des noms. Côté Flutter, la recherche, les sélecteurs, les exports et MCP peuvent exposer les objets après déchiffrement. Le serveur ne voit que des noms chiffrés et ne sait pas distinguer une entrée réservée d’un élément ordinaire.

Le partage récursif Web/serveur exige la liste exacte de tous les descendants; filtrer un descendant réservé côté client peut invalider le partage de son parent. L’accès direct par identifiant resterait possible si seule l’interface était filtrée. Le serveur a maintenant le marqueur et les premiers contrôles d’accès direct/partage parent; la revue et les tests sont en cours. Les contrôles clients et toutes les surfaces liste, recherche, sélecteurs, arborescence, exports, MCP, cache hors ligne et futur SAF restent à couvrir. Aucun fichier catalogue ne peut être persisté avant ces contrôles.

Points d’entrée audités : [listing Web](../../hoodik/web/services/storage/index.ts), [recherche Web](../../hoodik/web/services/storage/meta.ts), [sélecteur de dossiers Web](../../hoodik/web/src/components/ui/FolderPicker.vue), [sous-arbre de partage Web](../../hoodik/web/services/shares/subtree.ts), [export d’arbre Web](../../hoodik/web/services/storage/download/folder.ts), [route de liste serveur](../../hoodik/storage/src/routes/index.rs), [route de recherche serveur](../../hoodik/storage/src/routes/search.rs), [chargement Flutter](../../hoodik-client/lib/features/files/providers/files_notifier.dart), [recherche Flutter](../../hoodik-client/lib/features/search/screens/search_screen.dart), [sélecteur de dossiers Flutter](../../hoodik-client/lib/features/files/widgets/folder_picker_dialog.dart), [sous-arbre de partage Flutter](../../hoodik-client/lib/features/shares/services/folder_share_subtree.dart), [export Flutter](../../hoodik-client/lib/features/files/controllers/files_export_batch.dart), [gestionnaire MCP Flutter](../../hoodik-client/lib/core/mcp/mcp_tool_handler.dart), [registre des outils MCP](../../hoodik-client/lib/core/mcp/mcp_tool_registry.dart) et [manifeste Android](../../hoodik-client/android/app/src/main/AndroidManifest.xml).

Les dépôts `hoodik/` et `hoodik-client/` étant séparés, chacun doit avoir des cas synthétiques conformes à l’exemple maître. Tout changement du format après persistance nécessitera une nouvelle version et une migration.
