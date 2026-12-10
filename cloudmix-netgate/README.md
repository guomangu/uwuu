# cloudmix-netgate

Socle local du sidecar de passerelle : l'API et le contrat du driver sont exercés avec un mock inerte. L'intégration d'un tunnel réel reste différée jusqu'à la validation des API Sentinel, du canal de contrôle, de la séparation réseau et des règles fail-closed. Aucun tunnel ni accès réseau ami n'est configuré dans le workspace local.

## État de l’audit Sentinel — 9 décembre 2026

La voie explicitement retenue par la spécification maître reste `sentinel-dvpncli` v5 sur Sentinel Hub/Cosmos, avec le mode de sortie V2Ray et son proxy SOCKS5 interne. La documentation officielle décrit `connect` pour des sessions existantes, avec V2Ray, WireGuard et OpenVPN en exemples; le port SOCKS V2Ray est configurable (`1080` par défaut), donc `10808` du maître doit être passé explicitement. La documentation CLI indique `sentinelhub-2` comme chain ID. L’annonce officielle v5.0.0 énumère aussi WireGuard, AmneziaWG, OpenVPN, V2Ray, Xray et Hysteria2. Le `go.mod` de cette release déclare Go `1.25.5`, Sentinel Go SDK `v2.1.1-0.20260711125417-784a083d9d76` et `sentinelhub/v12`; ces versions devront être épinglées au driver construit. Cela confirme la forme de l’adaptateur par défaut à auditer; cela ne valide pas encore l’image, la configuration, le cycle de paiement ni le confinement réel du tunnel sur Fedora.

Sentinel documente aussi une pile dVPN Solana distincte (`sentinel-dvpn` + daemon `sentinel-dvpnd`, programme Anchor); ses pages citent plusieurs des mêmes protocoles, mais décrivent une architecture on-chain et CLI/daemon séparée. La page clients Solana est encore marquée « Draft » et indique que les commandes n’ont pas été exécutées de bout en bout sur devnet et que la source des tokens devnet n’est pas définie. Ne pas mélanger cette voie expérimentale avec le contrat master Sentinel Hub. Les protocoles d’entrée `sing-box` et le protocole de sortie du driver sont deux rôles de configuration distincts; le maître prévoit que `sing-box` termine l’entrée des amis puis relaie vers le SOCKS5 Sentinel.

Avant le code du driver ou les unités Quadlet : épingler une release et vérifier son artefact; établir une session V2Ray réelle et le SOCKS configurable; démontrer DNS/IP de sortie; prouver le blocage immédiat lors d’une perte de session; contrôler la compatibilité rootless/SELinux/Podman et les identifiants de paiement sans les écrire dans le dépôt. Conserver l’architecture réseau fail-closed maître et suspendre seulement les composants qui exigent ces preuves.

## Topologie requise pour le SOCKS Sentinel

Le maître définit le SOCKS V2Ray à `127.0.0.1:10808` comme destination de `sing-box`. `sentinel-dvpncli` v5.0.0 épingle Sentinel Go SDK `v2.1.1-0.20260711125417-784a083d9d76`; le template V2Ray de ce commit lie les inbounds API et SOCKS à `127.0.0.1`. La topologie partagée est donc confirmée par la source du commit exact, sous réserve d’une validation de l’artefact/runtime final.

Le contrat d’implémentation est un `cloudmix-gateway.pod` Quadlet raccordé à `cloudmix-netgate.network`, avec `Pod=cloudmix-gateway.pod` dans les unités `sing-box.container` et `egress-sentinel.container`. La documentation Quadlet confirme que `Pod=` attache les conteneurs au pod et que la publication de ports d’un pod se configure au niveau `.pod`; les ports entrants nécessaires y sont publiés, tandis que le SOCKS et l’API Sentinel ne le sont pas. `cloudmix-netgate` reste séparé sur le réseau privé. (Références : [template V2Ray du commit SDK exact v5.0.0](https://raw.githubusercontent.com/sentinel-official/sentinel-go-sdk/784a083d9d76/v2ray/client.json.tmpl), [unités Quadlet](https://docs.podman.io/en/stable/markdown/podman-systemd.unit.5.html), [création de pods Podman](https://docs.podman.io/en/stable/markdown/podman-pod-create.1.html).)

Le partage de namespace réduit la séparation entre `sing-box` et Sentinel : les deux processus voient loopback et l’ensemble des ports du pod. La validation doit contrôler les API/ports écoutés, les utilisateurs de conteneur, les flux de contrôle nécessaires, et démontrer que l’indisponibilité du SOCKS ne déclenche aucun outbound Internet direct depuis `sing-box`. La session Sentinel peut avoir besoin de communications réseau directes vers ses nœuds/son plan de contrôle; le filtrage et les tests doivent distinguer ce transport de l’egress client. Cette topologie est précisée dans la spécification maître mais n’est pas déployée.

La configuration sing-box maître route les requêtes DNS vers son module DNS intégré avec `action: "hijack-dns"`; l’ancien outbound `type: "dns"` est déprécié. La version sing-box reste à épingler avant de figer ou valider l’exemple de configuration. (Références : [migration sing-box DNS](https://sing-box.sagernet.org/migration/), [action de routage `hijack-dns`](https://sing-box.sagernet.org/configuration/route/rule_action/).)

Un autre prérequis de phase reste ouvert : le canal de contrôle par lequel le conteneur séparé `cloudmix-netgate` gère les sessions Sentinel du pod. Le commit SDK épinglé lie l’API locale à loopback; elle n’est donc pas joignable depuis le conteneur réseau séparé. Ne pas publier l’API Sentinel sur l’hôte ni présumer qu’un SDK/CLI interne est accessible. Définir un canal étroit et authentifié (par exemple socket Unix avec permissions dédiées ou relais de commandes limité), puis tester ses droits et son comportement fail-closed avant l’implémentation de l’`EgressManager`.

Références : [CLI Sentinel officiel](https://github.com/sentinel-official/sentinel-dvpncli), [release officielle v5.0.0](https://github.com/sentinel-official/sentinel-dvpncli/releases/tag/v5.0.0), [`go.mod` v5.0.0](https://github.com/sentinel-official/sentinel-dvpncli/blob/v5.0.0/go.mod), [template SOCKS du SDK au commit exact v5.0.0](https://raw.githubusercontent.com/sentinel-official/sentinel-go-sdk/784a083d9d76/v2ray/client.json.tmpl), [commande `connect` et flags](https://docs.sentinel.co/dvpn-cli/commands/list), [aperçu Sentinel Solana](https://docs.sentinel.co/solana), [statut client Solana](https://docs.sentinel.co/solana/clients).

## Socle API local

Le dépôt contient une API Go minimale et versionnée sous `/api/netgate/v1`, avec un `EgressDriver` étroit et un `MockDriver` déterministe. Le mock ne contacte aucun nœud, ne crée aucune session on-chain et n’écrit aucun secret. Son ordre stable est latence croissante, bande passante décroissante, prix croissant, puis identifiant. Une sélection mock reste toujours `egress_ready: false` et conserve `kill_switch: unavailable`.

Routes livrées :

- `GET /api/netgate/v1/status`
- `GET /api/netgate/v1/sentinel/nodes?country=CH&proto=v2ray`
- `POST /api/netgate/v1/sentinel/connect` avec `{"node_id":"mock-ch-v2ray"}` ou `{"auto_best":true,"country":"CH","proto":"v2ray","max_price_udvpn":20}`
- `POST /api/netgate/v1/sentinel/disconnect`

Le contrat OpenAPI est dans [`openapi.yaml`](./openapi.yaml); il décrit les endpoints de santé et les quatre routes admin effectivement implémentées. Les routes de gestion des pairs décrites par la spécification maître ne sont pas encore livrées. Toutes les réponses, y compris les erreurs, portent `Cache-Control: no-store`.

`GET /healthz` confirme que le processus répond. `GET /readyz` confirme que le driver configuré répond, sans transformer sa disponibilité en preuve d’egress. `egress_ready` reste toujours `false` et `kill_switch` vaut `unavailable` tant qu’aucun contrôleur pare-feu système et vérificateur de route ne sont injectés. Ces deux endpoints sont sans authentification pour les contrôles locaux et ne prétendent jamais qu’un tunnel ou une sortie réseau est actif.

Les paramètres de `GET /sentinel/nodes` sont optionnels et chacun ne peut apparaître qu’une fois : `country`, `proto`, `max_price_udvpn`. Les noms et valeurs doivent être sous leur forme ASCII littérale. Les clés inconnues, doublons, paires vides, valeurs vides et encodages URL (y compris `%` et `+`) sont refusés, afin qu’une requête n’ait qu’une interprétation. Les routes status/connect/disconnect n’acceptent aucun paramètre de query. Les POST authentifiés `connect` et `disconnect` sont limités à 30 changements par minute et par adresse IP socket; les adresses venant d’en-têtes `Forwarded` ne sont pas utilisées. La table de clients est bornée à 256 entrées.

`POST /sentinel/connect` exige `Content-Type: application/json` (UTF-8; `charset=utf-8` est accepté), un corps d’au plus 16 Kio, un objet JSON unique, sans clés inconnues ni noms de membres dupliqués. Le choix contient un `node_id` ou `auto_best: true`, avec filtres facultatifs `country`, `proto` et `max_price_udvpn`. Les appels simulés ne démarrent pas de tunnel. Les erreurs JSON exposent les codes stables `admin_auth_required`, `not_found`, `method_not_allowed`, `unsupported_media_type`, `invalid_query`, `duplicate_filter`, `invalid_filter`, `invalid_country`, `invalid_protocol`, `invalid_max_price`, `invalid_json`, `choose_node_or_auto_best`, `invalid_node_id`, `body_too_large`, `node_not_found`, `driver_error`, `not_ready` et `rate_limited`.

Les routes admin exigent un Bearer token dans le binaire autonome; le token est chargé depuis `/run/secrets/netgate_api_token`, ou depuis le chemin donné par `NETGATE_API_TOKEN_FILE`. Le démarrage échoue fermé si le secret manque ou ne contient pas entre 32 et 256 caractères ASCII imprimables. Le secret doit être généré aléatoirement; fournir une seule fin de ligne LF ou CRLF est accepté. Ne placez jamais sa valeur dans `.env`, Git ou les logs. Les intégrations de la bibliothèque doivent injecter leur propre `AdminAuthorizer`. `NewHandler` et toute construction avec autorisateur absent refusent les routes admin (`401 admin_auth_required`). Aucun en-tête `X-Admin`, `X-Forwarded-User` ou équivalent présenté par le client n’accorde l’accès. Les erreurs d’authentification sont remplacées par une réponse générique.

Le contrat ne prescrit pas JWT, Passkey ou mTLS. L’intégrateur doit fournir une implémentation qui vérifie une identité authentifiée via un contexte de confiance, tout en conservant derrière Caddy les gardes réseau et d’authentification forte exigées par la spécification maître. Une simple présence d’en-tête ou une valeur transmise par un proxy non fiable est insuffisante. Les tests injectent un autorisateur permissif uniquement pour exercer le contrat HTTP; ce n’est pas une configuration de production.

### Exécuter localement

Depuis ce répertoire :

```sh
go test ./...
install -m 600 /dev/null /tmp/netgate-api-token
python3 -c 'import secrets; print(secrets.token_urlsafe(32))' > /tmp/netgate-api-token
chmod 600 /tmp/netgate-api-token
CLOUDMIX_NETGATE_ENABLED=true NETGATE_API_TOKEN_FILE=/tmp/netgate-api-token go run ./cmd/netgate
```

Le serveur ne démarre que si `CLOUDMIX_NETGATE_ENABLED=true`; sans cette valeur, il reste arrêté. Il écoute uniquement sur `127.0.0.1:8080`. Aucun réglage d’adresse d’écoute n’est exposé. Le fichier `/tmp/netgate-api-token` ci-dessus sert uniquement au développement local; préférez un secret Podman en environnement conteneurisé. Vérification manuelle possible dans un second terminal :

```sh
curl --fail http://127.0.0.1:8080/healthz
curl --fail http://127.0.0.1:8080/readyz
curl --fail -H "Authorization: Bearer $(cat /tmp/netgate-api-token)" http://127.0.0.1:8080/api/netgate/v1/status
curl --fail -H "Authorization: Bearer $(cat /tmp/netgate-api-token)" 'http://127.0.0.1:8080/api/netgate/v1/sentinel/nodes?country=CH&proto=v2ray'
```

Supprimez le secret temporaire après l’arrêt du serveur avec `rm -f /tmp/netgate-api-token`.

Le contrat d’adaptation Sentinel reste volontairement à définir avant tout driver réel : `cloudmix-netgate` ne doit pas tenter d’appeler le SOCKS/API lié au loopback du pod depuis son propre conteneur séparé. L’adaptateur futur devra passer par un canal étroit, authentifié et à privilèges minimaux, validé séparément. Le mock et les routes actuelles ne constituent ni un Kill-Switch système, ni une configuration `sing-box`, ni une API de production authentifiée.
