# Décision d’architecture — Agenda, Contacts et Tâches

**Statut : plan initial retiré — erreur de périmètre reconnue le 9 décembre 2026.**

Ce document remplace le plan d’intégration qui proposait d’implémenter Agenda et Contacts dans Hoodik. Ce plan était erroné et ne doit plus servir de spécification, de backlog ou de source de critères d’acceptation.

## Décision retenue

La [spécification maître](sp_cification_ma_tre_contexte_agent_autonome_cloudmixnetflix_hoodik_e2ee_passerelle_sentinel_dvpn.md) est la source de vérité :

- **Agenda, Contacts et Tâches** sont délégués intégralement à **SilentSuite**, selon le protocole Etebase.
- **Aucun module Agenda, carnet de contacts, gestionnaire de tâches, serveur CalDAV/CardDAV ou SyncAdapter** ne doit être ajouté à `hoodik/` ou `hoodik-client/`.
- **Les notes Markdown de l’espace Drive/CloudmixNetflix restent dans Hoodik**, conformément au périmètre du maître et aux fonctions existantes de son serveur et de ses clients. SilentSuite a aussi des notes Markdown expérimentales dans son application; cette décision ne définit aucun lien, migration ou synchronisation entre ces notes et celles de Hoodik.
- Les liens entre notes Hoodik et objets SilentSuite ne sont pas définis par cette décision. Ils nécessitent un contrat d’intégration séparé avant tout développement; le plan retiré ne les autorise pas.
- L’intégration prévue suit la spécification maître : SilentSuite Bridge local sur ordinateur et application SilentSuite sur Android. Ne pas réimplémenter ces fonctions dans Hoodik.

## Règle pour les travaux futurs

En cas de divergence avec un ancien plan, la spécification maître prévaut; la présente décision en consigne l’application à Agenda, Contacts et Tâches. Toute proposition de modifier cette frontière doit être arbitrée explicitement avant la conception ou le code. Les exigences, phases, interfaces et critères de l’ancien plan Hoodik ne sont pas adoptés.

## Frontière d’intégration vérifiée

Audit du dépôt amont `silent-suite/silentsuite` le 9 décembre 2026, branche `main` au commit `8294b576d5707ac4985dc1382366d7fe82bfacef`. Le bundle publié `v0.5.24-beta` a été extrait en mode `--stage-only` : checksum, manifeste, inventaire de l’archive et liaison tag/commit vérifiés; ce mode n’a ni téléchargé l’image du registre ni démarré de service. Il désigne le commit `3362caccc8fc3c36f3a53ef617613ca7545c08d9` et l’image `ghcr.io/silent-suite/silentsuite-server@sha256:155df5ae49b5c24c2887592796015f310595dc883a35b9f354edac07b8d0210f`. Toute nouvelle installation doit refaire l’audit sur la release choisie.

- L’auto-hébergement amont utilise deux services côté serveur : l’API Etebase SilentSuite et son PostgreSQL. L’API est publiée sur `127.0.0.1:3735` par défaut; PostgreSQL n’a pas de port publié sur l’hôte dans le Compose amont. Ce Compose est une référence de configuration, pas une unité Quadlet Fedora. Le manifeste amont et le contrôle de l’image effectivement tirée doivent être vérifiés avant un déploiement.
- Le **SilentSuite Bridge est un programme exécuté sur le poste bureau**, pas le conteneur du serveur : il fournit localement CalDAV/CardDAV aux applications compatibles, sur `localhost:37358` selon le guide amont audité. Il n’appartient pas au serveur Hoodik et ne doit pas être exposé publiquement. L’application/adapter Android SilentSuite est un autre composant, séparé du client Hoodik.
- L’installateur amont écrit des secrets et démarre Docker; ne pas lancer son mode installation dans ce workspace. La conversion en Quadlets, la politique Caddy/`TRUSTED_PROXY_IPS`, les volumes SELinux, les sauvegardes, le premier compte et la fermeture des inscriptions doivent être conçus et vérifiés avant une installation Fedora. `--stage-only` vérifie les artefacts publiés mais ne remplace pas le contrôle d’identité de l’image au registre.
- Le jeton de bootstrap de la première inscription est transporté dans l’URL et peut rester dans l’historique navigateur ou les journaux du proxy; l’inscription doit être restreinte après création du compte initial selon la procédure amont. Le compte Django administrateur reste distinct du premier compte applicatif.
- L’upstream indique que le dépôt est public mais n’a pas encore reçu d’audit de sécurité indépendant. Les licences diffèrent selon les sous-arbres (serveur/self-host, Bridge, Android); toute redistribution doit les revérifier.

Références : [dépôt SilentSuite](https://github.com/silent-suite/silentsuite), [guide auto-hébergement](https://github.com/silent-suite/silentsuite/blob/main/self-host/SELF-HOSTING.md), [Compose amont](https://github.com/silent-suite/silentsuite/blob/main/self-host/docker-compose.yml), [guide Bridge](https://docs.silentsuite.io/user-guide/getting-started), [modèle de sécurité](https://silentsuite.io/security).
