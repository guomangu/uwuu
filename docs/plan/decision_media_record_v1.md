# Décision — conformité au catalogue maître v1

**Statut :** le wire format de base est fixé par le maître; les ajouts Media Center ci-dessous restent une proposition locale non approuvée pour stockage.  
**Autorité :** la spécification maître (§5.2) prévaut. Cette note retire les structures concurrentes de l’ancien plan et indique ce qui doit être validé avant toute extension persistée.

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

## Proposition locale en attente de compatibilité

Le prototype TypeScript/Dart accepte un objet optionnel `extensions` sous un élément, incluant `media_metadata_provenance` et `media_fingerprint`. **Ce champ n’est pas défini par le maître et ne fait pas partie du wire format v1 approuvé.** Il sert uniquement au modèle local et à ses tests synthétiques; il ne doit pas être écrit dans `catalog.index.json` avant une décision de compatibilité et de version.

Si une extension versionnée est approuvée ultérieurement, `media_metadata_provenance` pourra garder plusieurs candidats et leurs sources sans remplacer les champs maître. Chaque entrée contient le chemin de champ, la valeur candidate, `source`, `confidence`, `updated_at`, puis `confirmed`, `provider`, `external_id` et `evidence` facultatifs. Toute provenance `external` exige `provider`. Les champs additionnels d’un candidat sont préservés uniquement s’ils respectent les mêmes limites de profondeur, taille et collection que le reste du JSON; hors des conteneurs d’extension, l’enveloppe, chaque élément et la map `media` rejettent leurs clés inconnues. `evidence` est limitée à 16 chaînes de 256 unités UTF-16, sans extrait complet de fichier. Les sources sont `manual`, `nfo`, `embedded`, `external`, `filename` et `inferred`. Les scores sont finis dans `[0, 1]`, heuristiques et non probabilistes. Les suggestions de nom et inférences ne sont jamais confirmées implicitement. Les candidats de plusieurs fournisseurs restent distincts.

La proposition de cache d’extraction place `active_version` et `modified_at` sous `extensions.media_fingerprint`; les propriétés de base `plaintext_size`, `original_filename`, `node_id` et `parent_folder_id` ne sont pas renommées. Le type éditorial précis (`movie`, `show`, `episode`, `album`, etc.) serait un candidat de provenance `media_kind`; `category` conserverait les quatre familles du maître.

La projection vers les champs affichables suit la priorité `manual` (100), `nfo` (60), `embedded` (50), `external` (40), `filename` (20), `inferred` (10), puis confirmation, confiance, date et ordre stable pour départager. Une suggestion `filename`/`inferred` ou un résultat externe n’est pas projeté dans le titre, les champs techniques ou les tags tant qu’il n’est pas confirmé; il reste visible comme candidat à vérifier avec sa provenance. La famille `category` est toujours conservée depuis l’élément Hoodik/MIME.

Les deux clients peuvent utiliser des propriétés idiomatiques en mémoire, mais leur parseur/sérialiseur de base doit lire/écrire exactement les clés snake_case du maître. Aucun format camelCase concurrent n’est accepté. Les modèles et tests d’extension locaux ne démontrent pas que des lecteurs stricts du maître accepteront ces clés additionnelles.

## Ambiguïté interne du maître — chemin des deltas

La spécification maître donne deux noms différents : son arborescence (§5.2) indique `devices/delta_<deviceId>_<ts>.json`, tandis que sa description de fusion (§5.2) et son premier livrable de la Phase 2 indiquent `devices/delta_<deviceId>.json`. Aucune décision locale ne choisit entre eux. La synchronisation des deltas ne doit pas être implémentée ni persistée avant correction de la spécification maître; les modèles locaux de fiche ne dépendent pas de ce chemin.

## Bornes et erreurs du prototype local

La sérialisation JSON UTF-8 ne dépasse pas 2 MiB par catalogue et un catalogue contient au plus 10 000 éléments. TypeScript et Dart appliquent les mêmes limites : identifiants 128 caractères; noms 4096; 128 champs de provenance; 256 candidats par champ et tags; texte et extraits 32 000 caractères; profondeur JSON 12; listes et objets 1024 entrées; clés d’objet 256 caractères; fournisseur 256; identifiant externe 512. Les nombres doivent être finis. Les dates sont RFC3339 dans le sous-ensemble JavaScript accepté, sans seconde intercalaire et avec au plus neuf chiffres fractionnaires.

Le parseur retourne uniquement `too_large`, `invalid_json`, `unsupported_version` ou `invalid_shape`. Il n’écrit aucun journal contenant titre, nom, tag, extrait ou valeur de média.

Les prototypes Web `nfoSuggestions.ts` et Dart `nfo_suggestions.dart` sont distincts du parseur du catalogue : chacun accepte uniquement du XML fourni par son appelant, limite l’entrée à 1 Mio UTF‑8, refuse DTD/ENTITY, racines inconnues et XML invalide, puis retourne des candidats `nfo` non confirmés avec evidence limitée à 256 caractères. Les deux bornent la structure à 20 000 éléments, 64 niveaux d’imbrication et 64 attributs par élément au maximum; Web applique un précontrôle lexical avant le DOM et Dart analyse les événements XML sans DOM. Ils convertissent le runtime NFO de minutes vers `media.duration_sec` en secondes, limitent les suggestions de genres à 256 et traitent le contenu de commentaires, CDATA et instructions de traitement comme du texte littéral. Ils n’effectuent aucune lecture réseau/fichier et ne sont raccordés ni à l’upload, ni à l’interface, ni à la persistance. Ces limites techniques ne modifient pas le wire format du maître.

Les parseurs de noms `filenameSuggestions.ts` et `filename_suggestions.dart` inspectent uniquement un nom et un MIME fournis par leur appelant. Ils ignorent les MIME hors `video/`, extensions non reconnues et noms dépassant 4 096 unités UTF‑16; ils retournent des suggestions de titre, année, épisode et résolution avec evidence limitée à 256 unités. Ces résultats `filename` sont toujours non confirmés et ne transforment pas la famille MIME en type éditorial confirmé. Aucun parseur ne lit le fichier, n’effectue de réseau ou ne persiste ses suggestions. `extensions.declared_resolution` reste uniquement un chemin candidat local et n’est pas approuvé pour le wire format.

## Fusion locale du prototype et limites

Un rafraîchissement doit nommer les sources réanalysées, même lorsqu’elles ne produisent plus de valeur; les appels externes peuvent être limités à des fournisseurs. Les annotations manuelles et les notes survivent aux rafraîchissements automatiques. Les valeurs automatiques périmées après changement du contenu sont écartées. La fusion locale garde les alternatives fournisseurs et reste déterministe. Une position de lecture courante n’est conservée que si l’empreinte du contenu correspond; elle ne doit pas être transposée à une nouvelle version du fichier.

Cette décision n’autorise ni création de `/.cloudmix/`, ni persistance, synchronisation, chiffrement ou modification serveur. Le maître exige que le catalogue soit chiffré côté client dans ce dossier réservé et masqué des vues Drive/SAF; l’audit Hoodik actuel n’a pas trouvé de mécanisme de dossier réservé. De plus, la compatibilité des clés `extensions` avec un lecteur v1 strict n’est pas encore démontrée. Un jalon dédié doit statuer sur cette extension, vérifier la lecture/écriture des lecteurs concernés et implémenter les exclusions du dossier avant toute écriture. Les conflits interappareils et tombstones de suppressions ne sont pas résolus ici.

## Audit du masquage de l’espace réservé

L’absence de SAF Hoodik est confirmée : le client Android ne déclare pas de `DocumentsProvider` aujourd’hui. Le besoin du maître concerne donc le masquage dans le futur fournisseur SAF et les surfaces Drive existantes. Un filtre limité à la grille ne suffit pas : la liste et la recherche Web déchiffrent les noms à plusieurs endroits, les sélecteurs de dossiers et les exports parcourent aussi l’arbre, et MCP expose des noms. Côté Flutter, la recherche, les sélecteurs, les exports et MCP peuvent exposer les objets après déchiffrement. Le serveur ne voit que des noms chiffrés et ne sait pas distinguer une entrée réservée d’un élément ordinaire.

Le partage récursif Web/serveur exige la liste exacte de tous les descendants; filtrer un descendant réservé côté client peut rendre invalide le partage de son parent. L’accès direct par identifiant resterait aussi possible si seule l’interface est filtrée. Il faut donc définir dans le contrat maître l’identité de l’espace réservé, le traitement serveur des accès/partages et la règle pour un parent qui le contient, puis couvrir liste, recherche, sélecteurs, arborescence, exports, MCP, cache hors ligne et futur SAF. Aucun fichier catalogue ne peut être persisté avant cette décision et ces contrôles.

Points d’entrée audités : [listing Web](../../hoodik/web/services/storage/index.ts), [recherche Web](../../hoodik/web/services/storage/meta.ts), [sélecteur de dossiers Web](../../hoodik/web/src/components/ui/FolderPicker.vue), [sous-arbre de partage Web](../../hoodik/web/services/shares/subtree.ts), [export d’arbre Web](../../hoodik/web/services/storage/download/folder.ts), [route de liste serveur](../../hoodik/storage/src/routes/index.rs), [route de recherche serveur](../../hoodik/storage/src/routes/search.rs), [chargement Flutter](../../hoodik-client/lib/features/files/providers/files_notifier.dart), [recherche Flutter](../../hoodik-client/lib/features/search/screens/search_screen.dart), [sélecteur de dossiers Flutter](../../hoodik-client/lib/features/files/widgets/folder_picker_dialog.dart), [sous-arbre de partage Flutter](../../hoodik-client/lib/features/shares/services/folder_share_subtree.dart), [export Flutter](../../hoodik-client/lib/features/files/controllers/files_export_batch.dart), [gestionnaire MCP Flutter](../../hoodik-client/lib/core/mcp/mcp_tool_handler.dart), [registre des outils MCP](../../hoodik-client/lib/core/mcp/mcp_tool_registry.dart) et [manifeste Android](../../hoodik-client/android/app/src/main/AndroidManifest.xml).

Les dépôts `hoodik/` et `hoodik-client/` étant séparés, chacun doit avoir des cas synthétiques conformes à l’exemple maître. Tout changement du format après persistance nécessitera une nouvelle version et une migration.
