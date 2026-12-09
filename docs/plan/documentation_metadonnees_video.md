# Métadonnées vidéo : sources, API et stockage

> **Référence d’un autre projet, pas une spécification Hoodik/Cloudmix.** Le dépôt `backend/src/watcher/` décrit ici n’est pas présent dans le workspace courant. Ses services, dépendances, API, seuils et choix de stockage ne sont ni disponibles ni autorisés implicitement pour Hoodik. La spécification maître et la décision [catalogue média v1](decision_media_record_v1.md) gouvernent le travail de ce workspace; toute réutilisation exige un audit séparé de la source, des licences, du consentement et du chemin réseau côté client. Ne jamais recopier d’identifiants ou de clés observés dans un projet de référence.

Cette documentation décrit le comportement observé dans `backend/src/watcher/`. Elle suit le chemin d’un média, de la découverte du fichier à sa présentation dans la bibliothèque. Les sources principales sont `nfoParser.ts`, `mediaIngester.ts`, `ffprobeProbe.ts`, `externalMetadata.ts`, `metadataEnricher.ts` et les schémas `nodes.ts` / `eav.ts`.

## Flux chronologique

```mermaid
flowchart LR
  A[Découverte fichiers et NFO] --> B[Parsing local NFO / nom / dossier]
  B --> C[Probe ffprobe et empreinte]
  C --> D[Création ou mise à jour MediaNode]
  D --> E[Tags EAV locaux]
  D --> F[Recherche TMDb / Wikipedia]
  F --> G[Tags EAV distants + collection]
  G --> H[Réparation de hiérarchie]
```

### 1. Découverte et identification locale

Le scanner repère les vidéos et fichiers `.nfo` associés. Le parseur XML (`parseNfoXml`) lit les informations Kodi/Emby/TMM : type de média, titre local et original, année, résumé, genres, mots-clés, studios, pays, réalisateurs, scénaristes, producteurs, compositeurs, acteurs/rôles, certification, chapitres, images et détails de flux éventuellement déclarés dans le NFO.

Les balises `<set><name>…</name></set>` ou `<collection>…</collection>` sont lues comme nom de saga; l’identifiant TMDb de collection peut également être capturé. Les noms de fichiers et dossiers apportent des indices complémentaires : année, saison/épisode, arc, édition, bonus et nom probable de saga. Pour un film, le rattachement local privilégie le nom de collection du NFO, puis le nom de dossier reconnu comme saga.

### 2. Inspection technique du fichier

Pour une vidéo trouvée, `probeMediaFile` lance `ffprobe` avec `-show_format -show_streams -show_chapters`. Il relève durée, codec vidéo, dimensions, ratio, pistes audio (langue, codec, canaux), sous-titres (langue, codec, forced/SDH) et chapitres. La qualité est catégorisée en SD, 480p SD, 720p HD, 1080p FHD/Scope ou 4K UHD/Scope. Pour les fichiers suffisamment longs en FHD/4K, un contrôle `ffmpeg cropdetect` échantillonne des images pour détecter les bandes noires et ajuster le ratio actif.

L’ingester complète l’inspection par une empreinte OSHash et CRC32 si disponibles, et repère les éditions/bonus dans le nom. La durée est enregistrée dans `media_nodes.runtime_seconds`, les chapitres dans `chapters_json`, les empreintes dans `oshash` et `crc32`, l’édition dans `edition`. Les attributs techniques passent principalement par les tags EAV : `video_quality`, `video_codec`, `audio_codec`, `audio_channels`, `audio_language`, `subtitle_codec`, `subtitle_language`, `edition`, `extra` et `arc`. Le type de conteneur vidéo n’est pas stocké comme champ dédié par ce probe.

### 3. Enregistrement de la fiche et des tags

La table `media_nodes` contient les champs de fiche et de hiérarchie : `node_type`, `parent_id`, titres, année, résumé, durée, note, chemins, affiches, empreintes et chapitres. Les caractéristiques répétables/descriptives sont normalisées dans le modèle EAV : `eav_attributes` définit le type de donnée, `eav_values` la valeur, et `node_eav_links` l’association au média. Les personnes peuvent avoir un `context_role` (par exemple le rôle joué), ainsi que des métadonnées d’image `thumbUrl`.

Codes EAV courants : `genre`, `subject`, `studio`, `country`, `certification`, `actor`, `director`, `writer`, `producer`, `composer`, et les codes techniques ci-dessus. L’interface d’administration des attributs positionne notamment acteurs/réalisateurs/auteurs/producteurs/compositeurs dans le carrousel de personnes, et les détails de flux dans le volet technique.

### 4. Enrichissement distant : recherches et endpoints

`fetchExternalMetadata(title, nodeType, externalIds?)` route selon le type : `MOVIE` vers TMDb Movie, `SHOW`/`EPISODE` vers TMDb TV, `COLLECTION` vers TMDb Collections. Les identifiants TMDb connus sont préférés. Sinon, le titre nettoyé est recherché; le code choisit le meilleur titre ou titre original par similarité, avec seuil, puis tente une normalisation phonétique et des suggestions Wikipedia en cas d’échec.

Appels effectivement construits dans le code :

| Besoin | Endpoint appelé | Données utilisées |
|---|---|---|
| Trouver une série | `GET https://api.themoviedb.org/3/search/tv?query={titre}&language=fr-FR` | ID du meilleur résultat; comparaison titre et titre original |
| Trouver un film | `GET https://api.themoviedb.org/3/search/movie?query={titre}&language=fr-FR` | Même principe |
| Fiche série | `GET /3/tv/{id}?language=fr-FR&append_to_response=aggregate_credits,content_ratings,keywords` | Titres, date, synopsis, genres, réseaux/sociétés, mots-clés, notes, certification, casting et équipe |
| Fiche série en anglais | `GET /3/tv/{id}?language=en-US&append_to_response=aggregate_credits` | Secours de synopsis et noms romanisés des crédits |
| Fiche film | `GET /3/movie/{id}?language=fr-FR&append_to_response=credits,release_dates,keywords` | Données de film, crédits, certifications, mots-clés et `belongs_to_collection` |
| Fiche film en anglais | `GET /3/movie/{id}?language=en-US&append_to_response=credits` | Secours synopsis/noms de crédits |
| Trouver une saga | `GET /3/search/collection?query={nom}&language=fr-FR`, puis `GET /3/collection/{id}?language=fr-FR` | Nom, synopsis, visuels, films de la collection et agrégation des genres des films |
| Secours descriptif | Wikipedia OpenSearch (`/w/api.php?action=opensearch…`) puis `/api/rest_v1/page/summary/{titre}` | Résumé et miniature si le synopsis de collection manque; suggestions de titre pour la résolution TMDb |

TMDb est authentifié par l’en-tête `Authorization: Bearer …` (jeton lu depuis `THEMOVIEDB_API_ACCESS_TOKEN`, avec valeur de repli présente dans le code). Les appels ont des délais d’expiration. Le code source est la référence pour la configuration réelle du déploiement.

### 5. Acteurs, équipe, catégories et attributs techniques issus des API

Pour un film, `credits.cast` fournit les acteurs. Le code conserve au plus 30 entrées, avec nom, personnage et portrait. `credits.crew` fournit l’équipe : les postes `Director`/`Co-Director` deviennent `director`; départements/postes d’écriture et scénario deviennent `writer`; musique/son deviennent `composer`; département Production et postes producer/executive producer deviennent `producer`. Pour une série, l’équivalent vient de `aggregate_credits.cast` et `aggregate_credits.crew` (jusqu’à 30 acteurs agrégés). Les compagnies de production et, pour la TV, les networks alimentent `studio`.

Les catégories de contenu viennent de `genres` (TMDb renvoie des objets genre avec identifiants et noms). Les mots-clés viennent de `keywords`; ils sont stockés comme `subject`, distincts des genres. Les certifications proviennent des résultats de classification français, puis américains en secours. La saga d’un film provient de `belongs_to_collection`. Les saisons/épisodes, codecs, résolutions, pistes audio et sous-titres ne viennent pas de cette fiche TMDb : leurs sources sont le NFO, le nom/dossier et l’analyse locale `ffprobe`.

La série TV et le film conservent une fiche française et des traductions `fr`/`en`; les crédits sont pris en priorité de la réponse anglaise lorsqu’elle est disponible afin d’obtenir des noms romanisés. L’enrichisseur ajoute les valeurs distantes au même EAV. Il remplit plusieurs champs de fiche uniquement lorsqu’ils sont absents (synopsis, titre original, note, visuels, etc.), puis lie les genres/personnes/studios/pays/certifications.

### 6. Limites de synchronisation

Le pipeline appelle `enrichLibraryMetadata(150)` lors d’un scan, en classant d’abord les fiches les plus incomplètes. Le lot est limité; un média non traité pourra l’être lors d’un enrichissement ultérieur. Les appels TMDb/Wikipedia sont donc opportunistes et peuvent échouer ou ne rien trouver. Les données locales du NFO peuvent suffire sans API. `MOVIE` et `SHOW` obtiennent crédits et genres; la collection TMDb fournit notamment ses visuels/synopsis et les genres agrégés des films, mais aucun casting/équipe propre à la collection dans le type de retour actuel.

## Références de code

- `backend/src/watcher/nfoParser.ts`, `types.ts`
- `backend/src/watcher/mediaIngester.ts`, `metadataEnricher.ts`
- `backend/src/watcher/externalMetadata.ts`
- `backend/src/watcher/pipeline/ffprobeProbe.ts`, `binaryFingerprint.ts`, `lexicalParser.ts`
- `backend/src/watcher/tagExtractor.ts`, `backend/src/db/schema/nodes.ts`, `eav.ts`
