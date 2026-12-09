# Tri automatique des médias et rattachement aux sagas

> **Référence d’un autre projet, pas une spécification Hoodik/Cloudmix.** Ce document décrit l’indexeur du projet associé à `backend/src/watcher/`, absent du workspace courant. Ses relations automatiques, seuils et intégrations externes ne doivent pas être portés dans Hoodik. La spécification maître et la décision [catalogue média v1](decision_media_record_v1.md) gouvernent le travail de ce workspace; les heuristiques similaires doivent rester des suggestions côté client et ne fusionnent jamais une saga sans confirmation/signal explicite.

Cette documentation décrit les règles effectivement appliquées par l’indexeur. Elle complète [la documentation des métadonnées](documentation_metadonnees_video.md). Ici, « tri » désigne la constitution de la hiérarchie et l’ordre des médias, pas seulement le tri visuel d’une liste.

## Réponse courte : pourquoi plusieurs vidéos partagent-elles une saga ?

Les vidéos deviennent enfants d’un même nœud `COLLECTION` lorsque le système obtient des noms de collection qui correspondent : d’abord un nom explicite dans le NFO, sinon une saga reconnue dans le chemin/dossier, ou encore la collection renvoyée par TMDb (`belongs_to_collection`). `findOrCreateCollectionNode` cherche une collection existante par titre exact, puis par nom normalisé (accents, ponctuation et suffixes comme « Saga », « Collection », « trilogie » retirés); si elle n’en trouve pas, il crée le conteneur. Chaque film reçoit alors le même `parent_id`.

Genre, acteurs, réalisateur, studio, année proche, qualité vidéo et empreinte de fichier ne sont pas la règle générale d’association à une saga. En particulier, deux films d’action ou deux films avec le même acteur ne sont pas regroupés automatiquement pour ces seules raisons. Les métadonnées peuvent aider à découvrir/réparer le graphe, mais le rattachement exige un signal de collection ou une règle de réparation explicite.

## Chronologie du pipeline

| Étape | Action et indices | Résultat dans le graphe |
|---|---|---|
| 1. Découverte physique | Scan des racines configurées, fichiers vidéo et NFO; inspection des noms et dossiers. | Candidats à indexer. |
| 2. Classification | Le parseur NFO détermine `MOVIE`, `SHOW`, `EPISODE`, etc. Les expressions saison/épisode, le contexte de dossier et les identifiants NFO/nom de fichier servent à éviter de confondre films et épisodes. | Type de nœud et premiers indices de hiérarchie. |
| 3. Parent local d’un film | Priorité au `<set><name>`/`<collection>` du NFO. À défaut, `detectSagaNameFromFolder` cherche des marqueurs de dossier comme saga, intégrale, collection, trilogie, boxset, univers, ou des formes explicites « N films ». | `findOrCreateCollectionNode(nom)` retourne/crée la saga; son ID devient `parent_id` du film. Un film ne doit pas dépendre d’un `SHOW`. |
| 4. Parent local d’une série | Le NFO racine `tvshow.nfo`, la racine de dossier, le titre canonique du SHOW et le code épisode servent à retrouver le SHOW parent. Saisons sont inférées; les épisodes sont ordonnés par numéro de saison/épisode ou numéro absolu d’anime. | `SHOW → EPISODE`; le schéma admet aussi les nœuds `SEASON`, bien que la réparation supprime les nœuds de saison matérialisés. |
| 5. Déduplication et ingestion | Les NFO/vidéos déjà connus sont retrouvés par chemin exact, puis par nom de fichier et détection de déplacement. Le titre, les champs de fiche, le chemin, `parent_id` et les tags locaux sont insérés/mis à jour. | Une mise à jour réutilise le nœud existant et évite de créer une fiche doublon pour le même chemin. |
| 6. Enrichissement distant | TMDb est recherché via ID connu ou titre. Pour un film, `belongs_to_collection` fournit le nom/ID/visuels de collection. La file favorise aussi certains films orphelins dont les deux premiers mots du titre se répètent. | Si la réponse Movie identifie une collection, elle est créée/réutilisée puis assignée comme parent du film. Le genre et le casting seuls n’affectent pas ce parent. |
| 7. Réparation hiérarchique | `repairAllMediaHierarchy` réexamine films, NFO, chemins et séries. Pour un film orphelin : `<set>` du NFO, puis dossier-saga. Il corrige également les parents de type SHOW erronés et requalifie certains nœuds film/épisode à partir des codes et du contexte. | `MOVIE → COLLECTION` si un signal reconnu existe; sinon film orphelin (parent nul). Les séries retrouvent leur SHOW selon chemins/titres et heuristiques de similarité. |
| 8. Ordre dans le conteneur | Pour les films rattachés lors de la réparation, l’index utilise généralement l’année de sortie comme `order_index`. Les épisodes utilisent numéro saison/épisode ou numéro absolu pour l’ordre. | Les films d’une saga peuvent être affichés dans un ordre chronologique de sortie. L’ordre ne prouve pas l’appartenance à la saga. |
| 9. Univers partagés | Une règle dédiée repère certains films Tolkien par titre, titre original ou chemin; à partir d’au moins deux correspondances, elle crée/réutilise `Univers Terre du Milieu - Saga` et construit le lien d’univers. | Cas particulier de méta-franchise (LOTR + Hobbit), pas une règle générique basée sur les genres. |

## Ce qui fait correspondre deux noms de saga

`findOrCreateCollectionNode` applique les tests suivants dans cet ordre :

1. Titre ou `sortTitle` identique au nom reçu.
2. Normalisation du titre : minuscules, accents et ponctuation supprimés; mots de suffixe (saga, collection, intégrale, coffret, boxset, trilogie, etc.) enlevés. Correspondance si les bases sont égales ou si l’une contient l’autre.
3. Création d’un nouveau nœud `COLLECTION` si aucune entrée ne correspond.

Cela réunit par exemple « Exemple - Saga » et « Exemple Collection ». La règle d’inclusion partielle est pratique mais peut aussi fusionner des noms proches de façon trop large; le contrôle du nom normalisé mérite attention si des collections homonymes existent. Dans le chemin TMDb, les résultats de recherche collection ont en plus un seuil de similarité de 0,55 avant chargement du détail.

## Les autres métadonnées et leur rôle

- **Genres et sujets** : permettent caractérisation, recherche et filtres. Ils n’établissent pas de parent commun.
- **Casting et équipe technique** : attachés à la fiche du film/série sous forme EAV; aucune règle générale ne fusionne une saga selon acteurs ou réalisateur.
- **Année** : sert notamment à ordonner des films déjà rattachés. Elle n’est pas à elle seule une preuve d’appartenance.
- **Empreinte/hash** : sert à reconnaître le fichier et gérer les doublons/déplacements; pas à reconnaître une franchise narrative.
- **Titre** : utilisé pour les recherches externes, la résolution de séries et la priorité de réenrichissement. Pour les collections, il sert à normaliser le nom du conteneur.
- **Réparation spéciale** : il existe quelques rattachements de réparation codés explicitement pour des titres/franchises particuliers. Ces cas ciblés ne doivent pas être confondus avec l’algorithme générique.

## Enrichissement et boucle d’ordre

Au scan de démarrage, les fichiers sont d’abord parcourus et ingérés. L’enrichissement externe s’exécute ensuite par lots (150 dans le flux du scanner); les nœuds incomplets et certaines sagas/films orphelins sont prioritaires. Enfin, la réparation hiérarchique est relancée afin d’exploiter les collections découvertes par TMDb et les noms contenus dans NFO/dossiers. Le réconciliateur final nettoie les résidus.

L’enrichisseur applique également un boost de priorité aux films orphelins lorsque plusieurs films commencent par les mêmes deux mots normalisés. Cela provoque une nouvelle tentative de recherche; ce n’est pas le rattachement lui-même. Une fois les résultats TMDb obtenus, c’est bien `belongs_to_collection` qui peut attribuer le parent.

## Limites à garder en tête

- Un média sans balise de collection, sans dossier marqué comme saga et sans résultat TMDb `belongs_to_collection` peut rester sans parent.
- Une recherche TMDb par titre ambigu peut échouer ou sélectionner un résultat incorrect malgré le seuil de similarité; un ID externe connu est plus précis.
- Les collections TMDb distinctes ne sont pas automatiquement réunies sous une même franchise supérieure, sauf règle spéciale (ex. Terre du Milieu).
- Un dossier de saga reconnu dépend de ses mots-clés et de sa position dans le chemin; un rangement physique sans marqueur explicite peut ne pas être détecté.
- La ressemblance du nom de saga autorise une inclusion partielle; elle peut provoquer une fusion inattendue de noms proches.

## Références de code

- Découverte/ingestion : `backend/src/watcher/bootScanner.ts`, `mediaIngester.ts`, `nfoParser.ts`
- Détection de dossier : `backend/src/watcher/hierarchyResolver.ts` (`detectSagaNameFromFolder`)
- Déduplication de collections : `backend/src/watcher/hierarchyResolver.ts` (`findOrCreateCollectionNode`)
- Enrichissement externe : `backend/src/watcher/externalMetadata.ts`, `metadataEnricher.ts`
- Réparation : `backend/src/watcher/hierarchyRepair.ts`, `mediaReconciler.ts`
- Hiérarchie stockée : `backend/src/db/schema/nodes.ts` (`parent_id`, `node_type`, `order_index`)
