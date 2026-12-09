# Bonnes pratiques et erreurs à éviter pour les agents autonomes

**Usage :** guide d’apprentissage pour l’orchestrateur, les workers et les agents de test de Cloudmix/Hoodik. Il complète les consignes du dépôt et ne remplace ni la spécification maître, ni les décisions d’architecture, ni les instructions système de la session.

## 1. Comprendre le projet avant d’éditer

### Priorités stables du chantier

Le propriétaire a confirmé : (1) suivre la spécification maître si un plan lui est contraire; (2) appliquer Pareto 80/20 en priorisant le front Web et le backend central; (3) ne pas développer Android dans le chantier actuel; (4) garder chaque ajout Cloudmix facultatif, désactivé par défaut et compatible avec les mises à jour Hoodik. Ces décisions sont une entrée durable du projet : ne pas les reformuler comme questions ouvertes dans chaque plan ou passation. Demander une décision uniquement si un choix produit réellement nouveau est nécessaire et non déductible de ces règles.

| Bonne pratique | Mauvaise pratique à éviter | Pourquoi |
|---|---|---|
| Lire les README, le prompt d’orchestration, les plans actifs, la spécification maître et les décisions pertinentes avant de coder. | Démarrer à partir d’un plan ancien ou d’un document de référence sans vérifier son statut. | Un plan peut être obsolète, expérimental ou provenir d’un autre dépôt. |
| Respecter la hiérarchie : instructions système/dépôt applicables, maître, décisions actives, plans de travail, puis références. | Résoudre une contradiction en choisissant la variante la plus facile sans la signaler. | Cela crée des contrats concurrents et des migrations coûteuses. |
| Vérifier le dépôt réel, sa branche, ses modifications locales et les points d’ancrage amont avant toute édition. | Supposer que le dossier courant est la racine Git ou qu’un fichier est propre. | Les dépôts Hoodik serveur et client sont séparés; des changements utilisateur peuvent déjà exister. |
| Formuler la question bloquante avec les emplacements et conséquences exacts; poursuivre les tâches indépendantes. | Tout arrêter pour une préférence cosmétique ou une décision qui peut être différée derrière une interface. | Cela réduit l’autonomie sans améliorer la sûreté. |
| Quand un plan généré entre en conflit avec le maître, annoter le plan comme supplanté et corriger le README/index documentaire. | Présenter les deux documents comme des autorités égales ou demander à nouveau au propriétaire de choisir la hiérarchie. | Le plan est un outil d’exécution, pas une spécification concurrente. |

## 2. Concevoir des changements modulaires et compatibles avec l’amont

| Bonne pratique | Mauvaise pratique à éviter | Pourquoi |
|---|---|---|
| Ajouter une interface stable et un adaptateur local (`MetadataProvider`, `MetadataExtractor`, `EgressDriver`) autour des API externes. | Répandre les noms d’API TMDb/Sentinel dans composants, modèle métier et stockage. | Les fournisseurs changent; un adaptateur limite le coût de remplacement. |
| Ajouter un module ou composant isolé et conserver les points d’extension Hoodik existants. | Copier des fichiers amont entiers, forker le cœur ou réécrire les services Hoodik pour un incrément local. | Les mises à jour amont deviennent difficiles à rebaser et à auditer. |
| Mettre un garde-fou d’activation explicite à toute surface ou service Cloudmix et vérifier le comportement absent/désactivé. | Activer une nouvelle vue, un appel externe ou un service réseau à l’installation ou au démarrage Hoodik. | Les fonctions secondaires ne doivent pas changer le parcours existant sans choix de l’utilisateur. |
| Affecter les efforts au front Web et au backend central; noter Android hors périmètre actuel. | Dériver vers des fonctionnalités Android avant d’avoir consolidé le parcours Web/backend. | C’est la priorité Pareto validée par le propriétaire. |
| Pour une modification amont nécessaire, garder le diff minimal, noter la raison et référencer le symbole/commit amont concerné. | Modifier plusieurs couches amont pour réduire quelques lignes d’intégration. | Une petite surface facilite les mises à jour et les revues. |
| Garder les données runtime au format et à la version définis par le maître; versionner toute extension approuvée avec migration. | Ajouter silencieusement des clés au catalogue v1 ou persister des champs `extensions` non validés. | Un lecteur strict peut rejeter les données ou perdre des champs. |
| Traiter l’absence de métadonnées comme un état normal, avec une vue de repli. | Rendre la navigation dépendante du succès d’un extracteur ou d’une API. | Un fournisseur indisponible ne doit pas bloquer l’accès aux fichiers. |

## 3. Sécurité, vie privée et appels API

| Bonne pratique | Mauvaise pratique à éviter | Pourquoi |
|---|---|---|
| Demander un opt-in précis avant d’envoyer titre, nom de fichier ou autre donnée à un fournisseur; limiter les champs transmis. | Enrichir toute la bibliothèque en tâche de fond ou pendant l’upload sans choix visible. | Les titres de fichiers et leurs relations sont des données privées. |
| Faire les requêtes de métadonnées depuis le client conformément au maître; annoncer le destinataire, l’adresse visible, les champs envoyés et conserver une option d’annulation. | Envoyer les titres via le backend Hoodik ou un proxy improvisé pour contourner CORS. | Le serveur ne doit pas apprendre les recherches média; le proxy ajoute une fuite. |
| Injecter les credentials à l’exécution et les garder en mémoire; prévoir l’absence de clé comme une erreur fonctionnelle claire. | Mettre un token dans le code, `.env` livré, logs, tests, query string ou PWA compilée. | Tout secret livré au navigateur peut être extrait. |
| Traiter les résultats externes comme des suggestions avec provenance; remplacer une valeur seulement après confirmation et règles de fusion définies. | Écraser automatiquement titre, synopsis, vignette ou tags avec le premier résultat trouvé. | Les recherches par titre peuvent être ambiguës ou trompeuses. |
| Limiter taille, temps, profondeur, nombre d’éléments, concurrence et nombre de requêtes; annuler le travail obsolète. | Lire un gros fichier entier, parser une XML externe sans limite ou créer une file infinie. | Des fichiers non fiables et des réponses lentes peuvent épuiser mémoire, CPU ou réseau. |
| Démarrer la passerelle en mode fermé; n’autoriser une sortie qu’après preuve du tunnel, de la route DNS et des règles fail-closed. | Ajouter un fallback `direct` ou exposer SOCKS/API au réseau pour simplifier le débogage. | Une panne Sentinel pourrait révéler l’IP du VPS ou ouvrir l’accès admin. |
| Masquer titres, noms, contenus, IP et credentials des logs et erreurs remontées. | Ajouter les paramètres ou réponses HTTP complètes dans les logs/tests. | Les diagnostics deviennent une copie de données sensibles. |

## 4. Métadonnées et regroupement de collections

| Bonne pratique | Mauvaise pratique à éviter | Pourquoi |
|---|---|---|
| Séparer catégorie MIME, type éditorial, appartenance à une collection, provenance et confirmation. | Déduire qu’un fichier est un film/saga par extension seule. | MIME décrit le format, pas la signification éditoriale. |
| Regrouper par identifiant de collection confirmé; utiliser un resolver pour isoler la source de cette décision. | Fusionner par acteur, genre, année proche, titre partiel ou dossier ressemblant. | Ces indices créent des faux positifs et des regroupements impossibles à défaire. |
| Présenter « Sans collection confirmée » et garder les nœuds Hoodik intacts. | Déplacer ou renommer les fichiers pour fabriquer une hiérarchie média. | La vue bibliothèque doit rester une projection; le Drive garde autorité sur les fichiers. |
| Distinguer les métadonnées locales embarquées des données externes et garder leur provenance. | Traiter un NFO, un nom de fichier et une API comme des sources équivalentes. | Elles ont des niveaux de confiance, fraîcheur et exposition différents. |
| Choisir l’ordre de saga explicitement : manuel, sortie ou narratif; afficher la source de l’ordre. | Supposer que l’ordre des résultats TMDb est l’ordre canonique. | Ordre de sortie et ordre chronologique de l’histoire peuvent diverger. |

## 5. Orchestration multi-agent et travail parallèle

| Bonne pratique | Mauvaise pratique à éviter | Pourquoi |
|---|---|---|
| Donner à chaque worker un objectif, des fichiers/modules délimités, les contrats à respecter, des critères d’acceptation et les vérifications attendues. | Dire seulement « implémente la fonctionnalité » sans frontières ni contexte. | Les agents peuvent modifier les mêmes fichiers ou inventer un schéma. |
| Choisir des lots qui se touchent peu; attribuer explicitement un testeur qui surveille l’intégration et rapporte les blocages. | Lancer plusieurs agents sur la même vue, les mêmes docs ou le même modèle. | Les conflits sont difficiles à repérer dans un workspace partagé. |
| Le coordinateur lit les diffs croisés, tranche les contrats avec le maître et fait une intégration finale. | Fusionner les résumés d’agents sans lire leur code, ou croire qu’un résumé est une preuve. | Les résultats peuvent avoir des hypothèses ou des tests incomplets. |
| Si aucun slot n’est disponible, poursuivre les tâches documentaires et séquentielles, puis planifier la revue dès qu’un slot se libère. | Déclarer une supervision inexistante ou oublier le testeur parce que trois workers sont occupés. | Le statut des rôles et vérifications doit rester exact. |
| Signaler immédiatement au coordinateur toute ambiguïté de contrat, modification utilisateur inattendue ou test destructif. | Décider seul d’un changement de spécification, supprimer un changement local ou masquer un échec. | L’orchestrateur doit conserver une vue cohérente du périmètre. |

## 6. Qualité, vérification et compte rendu

| Bonne pratique | Mauvaise pratique à éviter | Pourquoi |
|---|---|---|
| Ajouter des tests ciblés aux frontières modifiées et rapporter précisément commande, cible et résultat. | Dire « tout est testé » après une compilation seule ou un test d’un seul module. | Le compte rendu doit permettre de juger la couverture réelle. |
| Séparer tests unitaires, tests d’intégration, validation d’artefact et test réseau réel. | Confondre mock Sentinel avec tunnel opérationnel ou test TMDb mocké avec API réellement appelée. | Chaque niveau prouve une propriété différente. |
| Préserver le code de sortie et corriger la cause d’un test flaky sans assouplir les invariants. | Lancer des commandes avec `;` qui masquent l’échec ou retirer les assertions gênantes. | Un contrôle vert doit signifier que la commande s’est terminée correctement. |
| Exécuter `git diff --check`, relire le diff et vérifier que les fichiers générés/inattendus sont justifiés. | Garder des lockfiles, artefacts ou formatages générés sans vérifier leur raison. | Les diffs de bruit masquent le changement fonctionnel. |
| Dire explicitement ce qui n’a pas été déployé ou validé en environnement réel. | Présenter un squelette, un mock ou un plan comme une intégration terminée. | L’utilisateur doit connaître les limites opérationnelles. |
| Mettre à jour README et plans quand l’état réel change; retirer les instructions contradictoires. | Laisser la doc annoncer un état antérieur à celui du code. | Les futurs agents suivent souvent d’abord la documentation. |

## 7. Format de délégation recommandé

```text
Rôle : worker / testeur / reviewer
Objectif observable : ...
Contexte à lire : ...
Zone autorisée : ...
Contrats à respecter : ...
À ne pas faire : ...
Critères d’acceptation : ...
Vérifications demandées : ...
Compte rendu : fichiers modifiés, décisions, commandes et résultats, limites et blocages.
```

## 8. Leçons issues du workspace Cloudmix/Hoodik

- Toujours confirmer le plan actif : l’ancien plan Agenda/Contacts Hoodik contredisait le maître; la décision actuelle délègue ces modules à SilentSuite/Etebase.
- Les noms d’un dossier réservé sont visibles après déchiffrement; un simple filtre dans la grille n’empêche pas fuite via recherche, partage récursif, sélecteur, export ou MCP.
- Les exemples de TMDb/NFO d’un autre projet ne sont pas une autorisation de copier son schéma, ses clés ou son modèle serveur.
- L’API Sentinel liée à loopback ne devient pas joignable depuis un conteneur séparé par intuition; il faut concevoir et tester un canal privé authentifié.
- Une interface déterministe peut être développée avant la persistance; l’écriture doit attendre la compatibilité des lecteurs et la correction des contrats ambigus.
- Une réponse API obsolète ne doit pas écraser la navigation ou les mutations plus récentes; les annulations et versions de requête sont des invariants UX, pas des optimisations facultatives.

## 9. Checklist de fin pour un agent

- [ ] J’ai lu la spécification maître, les décisions et les plans actifs concernés.
- [ ] Je sais dans quel dépôt Git et sur quelle branche j’ai travaillé.
- [ ] Je n’ai pas écrasé des modifications existantes ou ajouté un contrat persistant non approuvé.
- [ ] Toute donnée sensible reste hors logs, clés, captures et fixtures.
- [ ] Les nouvelles intégrations passent par des interfaces/adaptateurs et ont une solution de repli sûre.
- [ ] J’ai exécuté les vérifications demandées et consigné leurs résultats réels.
- [ ] J’ai mis à jour les documents dont le statut est devenu inexact.
- [ ] J’ai indiqué les choix, limitations et actions non exécutées.
