# Déploiement Fedora 44

Emplacement réservé aux Quadlets et à la configuration Caddy. `./start.sh` démarre toujours le profil de développement local sur loopback; il ne détecte ni ne démarre des Quadlets. `./stop.sh` arrête les définitions Quadlet livrées par ce dossier et les noms explicitement inscrits dans [`quadlet-units.list`](./quadlet-units.list), sans les désactiver ni supprimer les données. Le manifeste reste vide jusqu’à validation d’un profil. Les unités de déploiement ne seront créées qu'après définition du domaine, des secrets, des volumes, des règles de pare-feu et des tests d'isolation.

La topologie Sentinel v5 et son exigence d’espace réseau partagé entre `sing-box` et `egress-sentinel` sont précisées dans la [spécification maître](../docs/plan/sp_cification_ma_tre_contexte_agent_autonome_cloudmixnetflix_hoodik_e2ee_passerelle_sentinel_dvpn.md#31-contraintes-système-fedora-44) et l’[audit cloudmix-netgate](../cloudmix-netgate/README.md). Elles ne sont pas déployées : vérifier d’abord la configuration Quadlet rootless et les scénarios fail-closed.

## SilentSuite

L’auto-hébergement SilentSuite comprend le serveur Etebase **et** PostgreSQL. Son Bridge CalDAV/CardDAV est un programme exécuté sur le poste bureau (`localhost:37358` selon la documentation amont auditée), pas un service du VPS; l’application/adapter Android est un autre composant. Le dépôt amont fournit un Compose, pas des Quadlets Fedora.

Le bundle `v0.5.24-beta` a été contrôlé en mode staging le 9 décembre 2026 : checksum/manifeste/archive et correspondance tag/commit conformes, image déclarée par digest, sans pull ni démarrage. Il reste à vérifier l’identité du registre et adapter les unités en préservant l’épinglage des images, les secrets, les sauvegardes, la confiance proxy et le bootstrap du premier compte. Ne pas exécuter l’installateur amont en mode installation depuis ce workspace : il écrit les secrets et démarre Docker. Voir la [décision d’intégration SilentSuite](../docs/plan/decision_agenda_contacts_silentsuite.md) avant tout changement.
