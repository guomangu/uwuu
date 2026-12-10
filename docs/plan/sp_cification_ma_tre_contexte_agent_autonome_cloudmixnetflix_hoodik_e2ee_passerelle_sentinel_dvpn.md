# Spécification d'Architecture & Contexte Maître — Projet « CloudmixNetflix » sur Cœur E2EE Hoodik & Passerelle Anti-Censure Sentinel dVPN

> **Destinataire :** Agent de développement autonome (coding agent).  
> **Rôle de ce document :** Source de vérité unique définissant l'architecture complète, les invariants de sécurité, les choix technologiques verrouillés, les protocoles de chiffrement, les mécanismes Web/Android, la passerelle réseau anti-censure Sentinel dVPN et le plan d'exécution séquentiel du projet.  
> **Version :** v2.0 (Intégration **Option B** Zero-Knowledge strict + **Phase 6** Passerelle VPN/Proxy Anti-Censure $\rightarrow$ Sentinel dVPN / écosystème NORSE Labs).  
> **Statut des décisions :** Les choix ci-dessous sont **verrouillés**. Ne pas substituer les briques majeures sans validation explicite de l'utilisateur.

---

## 1. Vision du Projet & Invariants Non Négociables

### 1.1 Objectif Global
Construire un écosystème personnel **100 % chiffré de bout en bout (E2EE / Zero-Knowledge)** auto-hébergé sur un **VPS Fedora 44**, combinant stockage souverain, médiathèque personnelle et passerelle réseau anti-censure, exploitable depuis :
1. **Un PC Fedora Desktop** (via navigateur / PWA + pont local Agenda/Contacts + accès privé VPN/anti-censure).
2. **Un Google Pixel 8 Pro non rooté** (via application Android native unifiée + accès transparent pour les applications tierces + accès privé VPN/anti-censure).
3. **Les appareils d'amis de confiance** (uniquement sur le plan réseau isolé VPN/Proxy $\rightarrow$ Sentinel dVPN, sans aucun accès au Drive ni au réseau interne du VPS).

L'écosystème repose sur deux plans strictement isolés sur le même VPS :
* **Plan Stockage & Médias (Cœur unique Hoodik) :**
  * Un **Drive E2EE complet** (fichiers, arborescence, recherche chiffrée, notes Markdown, sauvegarde photos, partages sécurisés).
  * Une expérience **« CloudmixNetflix »** (tri automatique côté client des vidéos, audios, textes et images, vue médiathèque/streaming fluide et reprise de lecture synchronisée).
  * Une exposition système **Android Storage Access Framework (`DocumentsProvider`)** permettant aux applications tierces du Pixel 8 Pro (VLC, lecteurs FLAC, éditeurs, PDF) de lire et streamer les fichiers chiffrés **sans root** et **sans jamais copier de fichier en clair sur le stockage partagé**.
  * Une brique compagnon **SilentSuite** pour Agenda, Contacts et Tâches E2EE.
* **Plan Réseau « Performance & Anti-Censure » (Sidecar `cloudmix-netgate` + `sing-box` + Sentinel dVPN) :**
  * Une passerelle multi-protocoles en entrée (**WireGuard**, **VLESS + XTLS-REALITY**, **Hysteria 2**, **Shadowsocks-2022**) dont **100 % du trafic Internet sort par le réseau décentralisé Sentinel dVPN** (écosystème NORSE Labs / Sentinel Hub) avec **Kill-Switch fail-closed absolu**.
  * Un panneau d'administration intégré dans le frontend Web Cloudmix/Hoodik permettant de créer, limiter (quota/expiration) et révoquer des accès pour les amis en un clic, tout en gardant leurs noms chiffrés E2EE dans Hoodik.

### 1.2 Invariants de Sécurité (Règles Absolues pour l'Agent)
1. **Zero-Knowledge strict côté serveur (Option B verrouillée) :** Le VPS Fedora 44 ne doit **jamais** recevoir de mot de passe en clair, de clé de chiffrement, de nom de fichier en clair, de miniature non chiffrée, ni de métadonnée CloudmixNetflix non chiffrée. **Aucun client BitTorrent / téléchargeur en clair ne doit être installé sur le VPS** ; les téléchargements éventuels restent exclusivement sur le poste local Fedora avant upload chiffré vers Hoodik.
2. **Zéro réinvention cryptographique ou protocole réseau :**
   * Pour le Drive : réutiliser **strictement** les crates Rust officielles de Hoodik (`cryptfns` et `transfer`) compilées en **WASM** (Web) et liées en natif via **Rust FFI** (`flutter_rust_bridge`) pour Android.
   * Pour la passerelle VPN/Proxy : ne jamais recoder WireGuard, Shadowsocks, VLESS ou BitTorrent. Orchestrer **`sing-box`** et **`sentinel-dvpncli` / `sentinel-go-sdk`**.
3. **Zéro fuite en clair sur Android non rooté :** Ne jamais écrire de fichiers déchiffrés dans `/sdcard/Download`, le stockage externe partagé ou un dossier temporaire non chiffré. Tout déchiffrement pour streaming (lecteur intégré ou `DocumentsProvider`) s'effectue **en mémoire (RAM)** ou transite par le cache LRU chiffré interne de l'application.
4. **Tri et indexation 100 % côté client :** Le serveur étant aveugle, l'extraction de métadonnées (MIME, durée, résolution, tags ID3, miniatures, classification) s'exécute exclusivement sur le client avant chiffrement.
5. **Conformité licence Hoodik :** Hoodik (`hoodik` et `hoodik-client`) est sous licence **CC BY-NC 4.0** (usage personnel et non commercial uniquement). Ne pas inclure de modules de monétisation commerciale sur cette base.
6. **Séparation Agenda/Contacts :** **Ne pas développer** de serveur CalDAV/CardDAV ni de `SyncAdapter` Android dans Hoodik. Déléguer intégralement Agenda, Contacts et Tâches E2EE à **SilentSuite** (protocole Etebase).
7. **Isolation stricte du binaire Hoodik (Zéro privilège réseau) :** Ne **jamais** modifier le backend Rust de Hoodik pour piloter des tunnels VPN, et ne jamais lui accorder `CAP_NET_ADMIN`. La passerelle VPN/dVPN est un sidecar découplé (`cloudmix-netgate`) sur un réseau isolé.
8. **Kill-Switch Fail-Closed & Zéro-Log Réseau :** Si le nœud de sortie Sentinel dVPN tombe, le trafic des utilisateurs doit être **immédiatement bloqué** (jamais de bascule silencieuse vers l'IP publique directe du VPS). Les logs de navigation et de requêtes DNS sont strictement désactivés en production.
9. **Micro-segmentation Amis $\neq$ Admin :** Les profils créés pour les amis ne peuvent **jamais** joindre `127.0.0.1`, les plages RFC1918, le réseau Podman interne, SSH, PostgreSQL ni le panneau `cloudmix-netgate`. Seul le profil `admin` dispose d'un accès interne au VPS.
10. **Zéro client `VpnService` embarqué dans le fork Android `hoodik-client` :** Sur Android non rooté, un seul `VpnService` système peut tourner à la fois. Les connexions VPN/anti-censure sur Pixel 8 Pro utilisent les applications dédiées (WireGuard / Hiddify / sing-box / NORSE Labs DVPN), jamais un VPN codé dans `hoodik-client`.

---

## 2. Topologie de la Chaîne Logistique Complète

```text
====================================================================================
                          VPS FEDORA 44 (Podman Rootless + SELinux)
====================================================================================
   [HTTPS :443 TCP/UDP]                             [Entrées Passerelle Anti-Censure]
            |                                       - WireGuard UDP   (ex. :51820)
            v                                       - VLESS-REALITY   (TCP :8443 ou SNI :443)
  +-----------------------+                         - Hysteria 2 UDP  (ex. :8443)
  | Caddy Reverse Proxy   |                         - Shadowsocks2022 (ex. :8388)
  | (TLS Auto, HTTP/2-3)  |                                       |
  +--+--------+--------+--+                                       v
     |        |        |                            +-------------------------------+
     |        |        +--(Admin VPN / JWT)-------->| Sidecar: cloudmix-netgate     |
     |        |                                     | (Rust/Go, ~15 Mo RAM)         |
     |        |                                     | - Gen clés WG/VLESS/SS/Hy2    |
     |        |                                     | - Hot-reload sing-box         |
     |        |                                     | - Quotas / Expirations        |
     |        |                                     | - Contrôle egress-sentinel    |
     |        |                                     +---------------+---------------+
     |        |                                                     |
     v        v                                                     v
+-------------------+  +-------------------+        +-------------------------------+
| HOODIK (E2EE)     |  | SILENTSUITE       |        | Conteneur: SING-BOX           |
| (Rust, :5443)     |  | (Etebase AGPL)    |        | (Zero-Log, Multi-Protocoles)  |
| - OPAQUE RFC9807  |  | - Blobs chiffrés  |        | - friend_* -> BLOCK RFC1918   |
| - Postgres/SQLite |  |   Agenda/Contacts |        | - admin    -> ALLOW VPS LAN   |
| - Blobs Disque/S3 |  +---------+---------+        | - Internet -> OUTBOUND ONLY   |
| - NO CAP_NET_ADMIN|            |                  +---------------+---------------+
+---------+---------+            |                                  | (SOCKS5 interne
          |                      |                                  |  ou NetNS isolé)
          |                      |                                  v
          |                      |                  +-------------------------------+
          |                      |                  | Conteneur: EGRESS-SENTINEL    |
          |                      |                  | (sentinel-dvpncli v5 / SDK v2 |
          |                      |                  |  + Adaptateur pluggable)      |
          |                      |                  | - Kill-Switch fail-closed     |
          |                      |                  +---------------+---------------+
====================================================================|===============
          |                      |                                  v
          |                      |                    [Réseau Décentralisé SENTINEL]
          |                      |                    (2000+ nœuds / 100+ pays)
          |                      |                    (WireGuard / V2Ray / Anti-DPI)
          |                      |                                  |
          |                      |                                  v
          |                      |                             [Internet]
          |                      |
    +-----+----------------------+---------------+------------------+
    |                                            |                  |
    v                                            v                  v
+-------------------------------+  +-------------------------+  +--------------------+
| POSTE FEDORA DESKTOP          |  | PIXEL 8 PRO (NON ROOTÉ) |  | APPAREILS AMIS     |
| - PWA Web (Drive + Cloudmix   |  | - Fork hoodik-client    |  | (Android/iOS/PC)   |
|   + Onglet Admin Netgate)     |  |   (Drive+Cloudmix+SAF   |  | - WireGuard ou     |
| - Service Worker HTTP 206     |  |    DocumentsProvider -> |  |   Hiddify/sing-box |
| - Bridge SilentSuite Local    |  |    VLC/PDF/Audio RAM)   |  | - Profils générés  |
|   (127.0.0.1 CalDAV/CardDAV)  |  | - App Native SilentSuite|  |   par QR Code /    |
| - Torrents locaux (Option B)  |  | - Client WG / Hiddify / |  |   lien E2EE #key   |
|   -> upload E2EE vers Hoodik  |  |   NORSE Labs DVPN       |  | - ZÉRO accès Drive |
+-------------------------------+  +-------------------------+  +--------------------+
```

---

## 3. Spécification de l'Infrastructure VPS (Fedora 44)

### 3.1 Contraintes Système Fedora 44
* **Runtime conteneurs :** **Podman rootless** géré via **systemd Quadlet** (`/home/<user>/.config/containers/systemd/*.container` et `*.network`) avec `loginctl enable-linger <user>`.
* **SELinux :** Actif en mode `Enforcing`. **Obligatoire :** suffixer tous les montages de volumes locaux avec `:Z` (ex. `/srv/hoodik/data:/data:Z`) pour le ré-étiquetage SELinux automatique.
* **Séparation en 2 réseaux Podman :**
  * `cloudmix-app.network` : Caddy, Hoodik, PostgreSQL, SilentSuite.
  * `cloudmix-netgate.network` : `cloudmix-netgate`, `sing-box`, `egress-sentinel` (aucune route vers PostgreSQL ni vers les volumes Hoodik).
  * **Topologie interne Sentinel v5 :** `sentinel-dvpncli` v5.0.0 épingle Sentinel Go SDK `v2.1.1-0.20260711125417-784a083d9d76`; le template V2Ray de ce commit lie bien les inbounds API et SOCKS à `127.0.0.1`. En conséquence, l’architecture cible pour le contrat maître `127.0.0.1:10808` est un pod Quadlet `cloudmix-gateway.pod` raccordé à `cloudmix-netgate.network`, avec `sing-box.container` et `egress-sentinel.container` attachés à ce pod via `Pod=cloudmix-gateway.pod`. Publier les seuls ports d’entrée requis au niveau du pod; ne publier sur l’hôte ni le SOCKS ni l’API Sentinel. `cloudmix-netgate` reste séparé sur le réseau privé. Tout le trafic client routé par `sing-box` passe par le SOCKS; aucun outbound Internet direct n’est prévu pour lui. La validation runtime doit confirmer que l’artefact construit suit bien ce template et vérifier les surfaces loopback partagées ainsi que les flux de contrôle/tunnel Sentinel nécessaires au fail-closed.
* **Pare-feu (`firewalld`) :**
  * Ports publics autorisés : `80/tcp`, `443/tcp`, `443/udp` (Caddy HTTP/3), plus les ports d'entrée de la passerelle `sing-box` : `51820/udp` (WireGuard), `8443/tcp` (VLESS-REALITY, ou multiplexé sur `443/tcp` via SNI proxy), `8443/udp` (Hysteria 2), `8388/tcp+udp` (Shadowsocks-2022, optionnel si activé).
  * Ports strictement privés (confinés au réseau Podman ou accessibles **uniquement via l'interface VPN profil `admin`**) : SSH (`22/tcp` restreint au VPN après bootstrap), API admin `cloudmix-netgate`, Hoodik `:5443`, PostgreSQL `:5432`, SilentSuite.

### 3.2 Configuration du Conteneur Hoodik (`hudik/hoodik:latest`)
* **Image officielle :** `docker.io/hudik/hoodik:latest` (multi-arch `amd64`/`arm64`, empreinte ~20 Mo RAM).
* **Port interne :** `5443` (Hoodik génère un certificat TLS auto-signé dans `DATA_DIR` par défaut ; configurer Caddy avec `transport http { tls_insecure_skip_verify }` vers le backend local ou le mode HTTP interne selon version).
* **Variables d'environnement clés :**
  * `DATA_DIR=/data`
  * `APP_URL=https://drive.domaine.tld`
  * `USE_HEADERS_FOR_AUTH=true` — **Critique pour l'architecture découplée :** force Hoodik à émettre les jetons via en-têtes HTTP (`Authorization: Bearer <token>`) au lieu de cookies `HttpOnly`, permettant à la PWA CloudmixNetflix de consommer l'API proprement.
  * **Base de données :** SQLite natif pour le prototypage rapide, ou **PostgreSQL** (`DATABASE_URL`) recommandé en production pour les accès concurrents Web + Mobile + SAF.
* **Configuration Stockage S3 & `S3_DIRECT_TRANSFER` (optionnel) :**
  * Si `S3_DIRECT_TRANSFER` est activé, le client transfère les chunks chiffrés directement depuis le bucket.
  * **4 prérequis vérifiés au démarrage par Hoodik (dont un preflight CORS réel) :**
    1. Endpoint S3 servi strictement en **HTTPS**.
    2. **Certificat TLS publiquement reconnu** (Let's Encrypt, pas de CA interne).
    3. **Règles CORS** sur le bucket autorisant `APP_URL` avec les méthodes `GET` et `PUT` (et headers `ETag`, `Range`, `Content-Type`).
    4. **Un seul hostname d'endpoint** résolvable à la fois par le serveur Hoodik (qui signe l'URL) et par les clients externes (Fedora + Pixel 8 Pro).

### 3.3 Configuration Reverse Proxy (Caddy)
* Désactiver tout buffering bloquant sur les flux de chunks (`flush_interval -1`).
* Configurer les en-têtes de sécurité (HSTS, `X-Content-Type-Options: nosniff`) tout en autorisant WASM / Service Worker (`Service-Worker-Allowed: /`).
* Exposer l'API admin `cloudmix-netgate` sous un sous-domaine ou chemin dédié (`/api/netgate/*`) protégé par **double garde** : vérification d'IP source (réseau VPN `admin` ou liste blanche) **+** authentification forte JWT/Passkey dédiée.

### 3.4 Conteneur Compagnon SilentSuite (Agenda / Contacts / Tâches)
* **Dépôt source :** `https://github.com/silent-suite/silentsuite` (fork actif AGPL-3.0 basé sur le protocole Etebase/EteSync, crypto `XChaCha20-Poly1305` + `Argon2id` + `libsodium`).
* **Déploiement :** Conteneur dédié derrière Caddy (`https://sync.domaine.tld`).
* **Clients zéro-dev :**
  * **Fedora Desktop :** Binaire officiel **SilentSuite Bridge** en service utilisateur systemd sur `127.0.0.1` (expose CalDAV/CardDAV en clair uniquement sur loopback pour GNOME Agenda, GNOME Contacts, Thunderbird).
  * **Pixel 8 Pro :** Application Android officielle **SilentSuite** enregistrée dans les providers natifs Android (Calendrier, Contacts, Tâches).

---

## 4. Anatomie Technique du Cœur Unique : Hoodik

### 4.1 Dépôts & Arborescence de Développement Obligatoire
Le client natif `hoodik-client` consomme les crates Rust du serveur `hoodik` via des **chemins locaux relatifs** (`rust/.cargo/config.toml` pointe sur `../../hoodik/cryptfns` et `../../hoodik/transfer`). L'agent doit impérativement organiser le workspace ainsi :

```text
workspace/
├── hoodik/                 # https://github.com/hudikhq/hoodik.git (serveur Rust + Vue 3 + crates crypto)
│   ├── cryptfns/           # Crate crypto partagée (WASM + FFI)
│   └── transfer/           # Crate transferts par chunks partagée (WASM + FFI)
├── hoodik-client/          # Fork de https://github.com/hudikhq/hoodik-client.git (Flutter + Rust FFI + Kotlin SAF)
│   └── HOODIK_REF          # SHA exact du commit ../hoodik attendu (vérifier avec `just hoodik-pin`)
├── cloudmix-web/           # Projet GitHub existant de l'utilisateur adapté en PWA E2EE sur l'API Hoodik + UI Netgate
├── cloudmix-netgate/       # Sidecar Rust/Go de gestion passerelle VPN/Proxy -> Sentinel dVPN (Phase 6)
└── infra-fedora44/         # Quadlets Podman rootless, Caddyfile, templates sing-box & scripts vérif
```

### 4.2 Pile Cryptographique Existante (`cryptfns` & `transfer`)
* **Authentification :** **OPAQUE** (RFC 9807, `ristretto255-SHA512`) + `Argon2id` KSF. Le mot de passe ne quitte jamais l'appareil. Clé privée enveloppée par une KEK dérivée via `HKDF-SHA512` de l'`export_key` OPAQUE. Support 2FA TOTP.
* **Enveloppement des clés fichiers :** Hybride post-quantique **X25519 + ML-KEM-768** (+ signatures `Ed25519` ; fallback `RSA-2048` legacy).
* **Chiffrement symétrique des données (par chunks) :** `AEGIS-128L`, `AEGIS-256`, `Ascon-128a`, `ChaCha20-Poly1305`.
* **Transferts par chunks (`transfer`) :** Découpage en chunks chiffrés indépendants avec vérification d'intégrité **CRC-16** et transferts concurrents.
* **Recherche E2EE :** Tokenisation locale (tokenizer BERT dans `cryptfns`) + hachage/HMAC des tokens dérivé de la clé privée.
* **Liens publics :** Clé de lien aléatoire placée uniquement dans le fragment d'URL (`#key`) jamais transmis au serveur HTTP (utilisable aussi pour partager en sécurité une configuration VPN/dVPN à un ami !).

### 4.3 Prérequis Outillage de Build (Client Android / Rust / Web / Netgate)
* **Flutter :** `>= 3.41` (canal stable, Dart `>= 3.11`).
* **Rust :** `>= 1.91` via `rustup` + cibles Android (`aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android`) et Web (`wasm32-unknown-unknown` + `wasm-pack`).
* **Go :** utiliser Go `1.25.5` pour compiler Sentinel CLI v5.0.0 (la valeur `go` déclarée dans son `go.mod`). Le service `cloudmix-netgate` peut utiliser Go `>= 1.24` si son propre build est séparé et compatible avec la version de SDK Sentinel épinglée. Toute compilation custom de `sing-box` devra suivre le toolchain exigé par sa version choisie.
* **Android SDK / NDK :** JDK 17 + `ANDROID_NDK_HOME`.
* **Build tool :** `just` (`just hoodik-pin`, `just release-check`, `just release-check-fast`).
* **Note Linux Desktop :** Ne **pas** cibler le build Linux Desktop de `hoodik-client` (l'éditeur Markdown échoue à cause de `webview_flutter`). Sur Fedora Desktop, l'interface officielle est la **PWA Web**.

---

## 5. Architecture Fonctionnelle « CloudmixNetflix » (Unifiée Web & Android)

### 5.1 Pipeline d'Ingestion & Tri Automatique (100 % Côté Client)
Lors de tout upload depuis la PWA ou l'app Android :
1. **Détection de type (avant chiffrement) :** Inspection des *magic bytes* + extension dans 4 catégories primaires :
   * `video` (`.mp4`, `.mkv`, `.webm`, `.mov`, `.avi`)
   * `audio` (`.flac`, `.mp3`, `.ogg`, `.opus`, `.m4a`, `.wav`)
   * `image` (`.jpg`, `.png`, `.webp`, `.avif`, `.heic`, `.gif`)
   * `document` (`.md`, `.txt`, `.pdf`, `.epub`, `.json`, code source)
2. **Extraction de métadonnées locales (Web Worker / Dart Isolate) :**
   * **Vidéo :** Durée, résolution, codecs (via MediaInfo WASM / `mp4box.js` sur Web ; `MediaMetadataRetriever` / Media3 sur Android), miniature frame chiffrée, parsing regex (`Titre`, `Année`, `Saison`, `Épisode`).
   * **Audio :** Tags ID3 / Vorbis / FLAC (Artiste, Album, Piste, Année, Durée, Genre), pochette embarquée.
   * **Images :** Dimensions, EXIF date/orientation, miniature chiffrée.
   * **Texte / Documents :** Nombre de pages/mots, extrait de 200 caractères, format.
   * *Optionnel (opt-in strict utilisateur) :* Enrichissement affiche/synopsis via API TMDB depuis le client uniquement (jamais depuis le serveur VPS).
3. **Upload & Indexation :** Upload chunked via `transfer`, puis ajout de l'entrée dans le catalogue chiffré synchronisé.

### 5.2 Modèle de Données du Catalogue Chiffré (Stocké dans Hoodik)
Dossier réservé `/.cloudmix/` dans le Drive de l'utilisateur (masqué de la vue Drive et du `DocumentsProvider` SAF par défaut) :

```text
/.cloudmix/
├── catalog.index.json              # Index principal léger (chargé en RAM au démarrage)
├── catalog.sync_state.json         # Horloges, générations, conflits et vecteur de compaction
├── snapshots/
│   └── snapshot_<snapshotId>.json   # Instantané chiffré atomique (index + état de fusion)
├── playback_state.json             # Positions de lecture vidéo/audio (« Reprendre »)
├── playlists.json                  # Playlists audio/vidéo utilisateur
├── netgate_roster.json             # Correspondance E2EE peer_id -> Nom réel de l'ami (Phase 6)
└── devices/
    └── delta_<deviceId>_<ts>_<opId>.json  # Journal append-only de deltas CRDT
```

`/.cloudmix/` est une zone système réservée. À sa création, le serveur pose sur l’unique dossier racine un marqueur interne `reserved_kind=cloudmix_catalog`, indépendant du nom chiffré. Une API de service authentifiée crée/retrouve ce dossier de façon idempotente pour le compte propriétaire. Un dossier utilisateur existant qui porte le même nom n’est jamais adopté. Le marqueur reste interne et n’est pas renvoyé aux clients ordinaires.

Les listes/recherches ordinaires, l’accès direct par UUID, les sélecteurs, arborescences, exports, MCP, caches hors ligne et le futur DocumentsProvider SAF omettent ou refusent la zone et ses descendants. La génération côté serveur des partages récursifs d’un parent exclut cette branche; partager directement la zone est interdit. Seul le client catalogue authentifié peut lire/écrire sous une capacité limitée au compte. Aucun catalogue ne doit être écrit tant que ces contrôles ne sont pas présents sur toutes les surfaces.

**Schéma JSON d'un élément de `catalog.index.json` :**
```json
{
  "schema_version": 1,
  "updated_at": "2026-12-09T02:50:00Z",
  "items": {
    "<hoodik_file_uuid>": {
      "node_id": "<hoodik_file_uuid>",
      "parent_folder_id": "<hoodik_folder_uuid>",
      "category": "video | audio | image | document",
      "mime_type": "video/mp4",
      "plaintext_size": 4294967296,
      "title": "Inception",
      "original_filename": "Inception.2010.1080p.mp4",
      "thumb_node_id": "<optional_custom_poster_uuid>",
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

**Journal et fusion multiappareil :** chaque fichier delta contient exactement une opération et est immuable, append-only : `devices/delta_<deviceId>_<ts>_<opId>.json`. `deviceId` est opaque, stable par installation et encodé en base32 RFC 4648 minuscule sans padding sur exactement 128 bits (26 caractères `[a-z2-7]`); il est généré aléatoirement avec un CSPRNG. `ts` est l’écriture décimale sans zéro initial de `physical_ms` en millisecondes depuis l’époque Unix. `opId` est un UUIDv4 minuscule canonique. Le JSON chiffré contient `schema_version: 1`, `device_id`, `device_seq` (compteur strictement croissant), `op_id`, `target_node_id` si applicable, `target_device_id` uniquement pour `revoke_device`, `generation_id` si applicable, `source_generation_id` uniquement pour `restore_node`, `action` (`set_field`, `clear_field`, `delete_node`, `restore_node`, `acknowledge`, `revoke_device`), `field_path` et `value` selon l’action, `clock: {physical_ms, logical}`, `observed_vector` et `resolves_tombstones` pour une restauration. `physical_ms`, `logical` et `device_seq` sont des entiers sûrs JSON au plus `2^53-1`; avant épuisement, le client utilise un nouvel `device_id`. Pour une opération normale, `observed_vector` est le plus grand préfixe contigu connu/appliqué par appareil; pour `acknowledge`, il désigne explicitement le vecteur acquitté, qui doit être couvert par l’état local et ne peut pas régresser par rapport au dernier ACK de l’appareil. Seul un appareil autorisé du compte peut émettre `revoke_device`; il retire le `target_device_id` de la liste des appareils actifs après validation du propriétaire.

L’horloge logique hybride est calculée avec l’état HLC local `L=(L.p,L.l)`, l’horloge distante la plus récente reçue et appliquée `R=(R.p,R.l)` (absente = `(0,0)`), et l’heure murale courante `W` en millisecondes : `P=max(W,L.p,R.p)`; si `P=L.p=R.p`, `C=max(L.l,R.l)+1`; sinon si `P=L.p`, `C=L.l+1`; sinon si `P=R.p`, `C=R.l+1`; sinon `C=0`. L’état local devient `(P,C)` avant émission. À la réception d’un delta valide, le client fusionne d’abord son `observed_vector`, applique les opérations causalement disponibles en ordre croissant `(physical_ms,logical,device_id,op_id)`, puis fait avancer HLC avec la règle ci-dessus avant toute nouvelle écriture. `observed_vector[device_id]` est le plus grand préfixe contigu entièrement appliqué pour cet appareil; une séquence reçue hors ordre reste en attente et ne fait pas avancer le préfixe au-delà du trou. Une opération B observe A seulement si son vecteur contient au moins `A.device_seq` pour l’appareil de A. Un `op_id` déjà vu avec un contenu différent invalide toutes ses variantes : elles sont mises en quarantaine et exclues de la projection après reconstruction/union des snapshots; aucun résultat reconstruit ne dépend de leur ordre d’arrivée. Tant qu’un conflit d’`op_id` n’a pas été reconstruit sans ses variantes, la compaction est interdite. Un doublon byte-pour-byte est ignoré idempotemment. Deux mises à jour d’un champ causalement ordonnées gardent la plus récente. Les mises à jour concurrentes sont toutes conservées comme conflit; l’interface affiche la valeur gagnante déterministe selon `(physical_ms, logical, device_id, op_id)` et expose les alternatives jusqu’à résolution explicite. Cette résolution émet une nouvelle opération `set_field`/`clear_field` qui porte `resolves_op_ids`, une liste unique non vide des UUIDv4 des alternatives affichées pour ce même nœud, génération et champ; chaque référence doit appartenir au frontier courant du nœud, génération de projection et champ visés, et être couverte par `observed_vector`. Une version héritée après restauration garde son `op_id` d’origine et peut donc conserver un `generation_id` source différent de la génération de projection. Lorsqu’une opération observe une ou plusieurs alternatives d’un conflit courant, elle doit porter `resolves_op_ids` contenant exactement toutes les alternatives de ce champ/génération qu’elle observe; une mise à jour qui observe un conflit sans cette clé est mise en quarantaine. Les alternatives non observées restent en conflit. Une référence absente, d’un autre champ ou non observée est mise en quarantaine; un client ne retire aucune alternative qu’il n’a pas explicitement citée. Les champs différents fusionnent indépendamment.

Une suppression d’annotation est un `clear_field` concurrentiel sur le chemin du champ. La suppression d’un média est un tombstone `delete_node` pour son `generation_id`; il domine toute écriture concurrente ou antérieure de cette génération. `restore_node` crée un nouveau `generation_id`, porte `source_generation_id` et référence dans `resolves_tombstones` tous les tombstones observés de cette génération source, et seulement ceux-là. Le client restaure explicitement cette génération source; ses champs sont copiés vers la nouvelle génération. Des suppressions concurrentes d’autres générations restent des branches supprimées et ne sont pas choisies implicitement; les opérations tardives de l’ancienne génération ne peuvent donc pas ressusciter ni modifier la nouvelle. Deux restaurations concurrentes créant des générations différentes restent en conflit; la génération gagnante affichée est déterminée par l’ordre total HLC, et l’interface permet de conserver cette génération ou une autre explicitement. Un déplacement est une mise à jour concurrente du seul champ `parent_folder_id`.

`catalog.sync_state.json` est un état dérivé chiffré qui contient les générations, gagnants/conflits par champ, tombstones et vecteur; il se reconstruit en rejouant l’instantané puis l’union des deltas valides. Un instantané immutable `snapshots/snapshot_<snapshotId>.json` regroupe l’index et l’état de fusion dans un seul blob afin que sa publication soit atomique. `catalog.index.json` et `catalog.sync_state.json` sont des caches récupérables, jamais la seule source. Une opération dont identité, horloge, séquence contiguë et lien nom/contenu sont valides mais dont la sémantique est rejetée est consommée : son `op_id`/contenu est mémorisé pour l’idempotence, le vecteur contigu, la dernière HLC par appareil et la HLC globale avancent; elle est mise en quarantaine sans projection ni effet d’acquittement/révocation. Une opération mal formée ou hors séquence reste en quarantaine/en attente sans faire sauter un trou. Un `acknowledge` porte exactement le vecteur contigu effectivement appliqué (il ne s’acquitte pas lui-même); le client doit déjà posséder ce vecteur. La compaction est refusée si son vecteur dépasse l’état local, et ne supprime aucun delta ni tombstone avant que chaque appareil actif ait produit un `acknowledge` couvrant le vecteur de l’instantané. `revoke_device` retire explicitement un appareil perdu/révoqué de l’ensemble actif; sa reconnexion doit récupérer l’instantané et les deltas conservés. Ces règles ne sont activables qu’après tests identiques Web/Dart de causalité avec trous de séquence, restaurations concurrentes, convergence, conflits, clear, suppression/restauration, révocation, compaction et reconstruction.

### 5.3 Navigation Unifiée (3 Vues)
1. **Vue Drive :** Arborescence classique, gestion dossiers, partage `#key`, Notes Markdown E2EE, upload/download, recherche E2EE par tokens.
2. **Vue CloudmixNetflix :** Accueil (« Reprendre », Récents, Carrousels), Cinéma (Films/Séries), Musique (Artistes/Albums/Playlists + lecture arrière-plan), Galerie (grille virtualisée), Bibliothèque (Docs/PDF/Markdown).
3. **Vue Admin « Passerelle dVPN » (Web uniquement, visible par le compte Admin) :** Pilotage du sidecar `cloudmix-netgate` (Phase 6).

---

## 6. Solution 1 — Double Surface Applicative Intégrée

### 6.1 Surface A : PWA Web (PC Fedora Desktop & Navigateurs)
* **Auth & API :** `USE_HEADERS_FOR_AUTH=true`, handshake **OPAQUE** via WASM `hoodik/cryptfns`, clé privée strictement en RAM (jamais en clair dans `localStorage` ; persistance optionnelle uniquement via `CryptoKey` non-extractible dans `IndexedDB`).
* **Pipeline de Streaming Vidéo E2EE avec Seeking (`HTTP 206 Partial Content`) :**
  * La balise `<video src="/sw-stream/<node_id>">` émet des requêtes `Range: bytes=start-end`.
  * Le **Service Worker (`/sw.js`)** calcule les indices de chunks couvrant `[start, end]` : pour une taille de chunk en clair $C$, $\text{chunk\_start} = \lfloor \text{start} / C \rfloor$ et $\text{chunk\_end} = \lfloor \text{end} / C \rfloor$.
  * Accès aléatoire en $O(1)$ obligatoire (indispensable lorsque l'atome `moov` d'un MP4 se situe en fin de fichier).
  * Téléchargement concurrent des seuls chunks requis (+ prefetch $N+1$), déchiffrement + vérification AEAD/CRC-16 dans un **Web Worker WASM**, découpage exact des octets, réponse `206 Partial Content` avec `Cache-Control: no-store`.
  * **Sécurité mémoire :** Aucun octet déchiffré dans `CacheStorage` ; cache `Map` LRU en RAM plafonné à 32–64 Mo, purgé à la fermeture du lecteur.

### 6.2 Surface B : Application Native Android (Fork `hoodik-client` sur Pixel 8 Pro)
* **Base préservée :** Flutter `>= 3.41`, Riverpod, GoRouter, 3 Worker Isolates (`upload`, `download`, `decrypt`), Drift SQLite, Dio, Cache LRU hors-ligne chiffré (8 Go), biométrie empreinte Pixel 8 Pro, `flutter_rust_bridge` v2.11.1 (`libhoodik_mobile.so`).
* **Extensions CloudmixNetflix :**
  * `CatalogService` synchronisant `/.cloudmix/` avec miroir indexé Drift local chiffré.
  * Routes `/cloudmix`, `/cloudmix/videos`, `/cloudmix/audio`, `/cloudmix/gallery`, `/cloudmix/docs`, `/player/video/:nodeId`, `/player/audio/:nodeId`.
  * **Lecteur Média Natif E2EE (Media3 / ExoPlayer ou `media_kit`) :** Alimenté soit par un `DataSource` Media3 Kotlin connecté au déchiffreur Rust en RAM, soit par un micro-serveur loopback `127.0.0.1:<ephemeral_port>` protégé par jeton aléatoire 256 bits servant `206 Partial Content` depuis la RAM. Exploite le décodage matériel Tensor G3 (AV1, HEVC 10-bit, H.264, VP9, MKV, FLAC, Opus) + MediaSession pour l'audio en arrière-plan.

---

## 7. Solution 2 — Pont Natif Android `DocumentsProvider` (SAF) pour Apps Tierces

Intégré dans `android/app/src/main/kotlin/.../saf/` du fork `hoodik-client`, permettant à **VLC, mpv, lecteurs FLAC, éditeurs et visionneuses PDF** d'ouvrir directement les fichiers chiffrés sur Pixel 8 Pro **non rooté** et **sans copie en clair sur disque**.

### 7.1 Déclaration `AndroidManifest.xml`
```xml
<provider
    android:name=".saf.HoodikDocumentsProvider"
    android:authorities="${applicationId}.documents"
    android:exported="true"
    android:grantUriPermissions="true"
    android:permission="android.permission.MANAGE_DOCUMENTS">
    <intent-filter>
        <action android:name="android.content.action.DOCUMENTS_PROVIDER" />
    </intent-filter>
</provider>
```

### 7.2 Spécification Technique du `HoodikDocumentsProvider`
* **Identifiants :** `root:<account_id>` et `node:<account_id>:<hoodik_node_uuid>`. Masquer `/.cloudmix/`.
* **Lecture aléatoire seekable (`HoodikProxyFileCallback`) :**
  * Utiliser impérativement `StorageManager.openProxyFileDescriptor(mode, callback, ioHandler)` sur un `HandlerThread` dédié (jamais `createPipe()`, qui casse `lseek()` dans VLC et les lecteurs PDF).
  * `onGetSize()` retourne la taille exacte en clair.
  * `onRead(offset, size, buf)` mappe `[offset, offset + size]` vers les chunks Hoodik via un `LruCache<ChunkKey, ByteArray>` RAM borné à 48 Mo (+ read-ahead du chunk $k+1$ dès 50 % de lecture du chunk $k$, + repli transparent sur les chunks chiffrés locaux d'`OfflineManager` si épinglé hors-ligne).
  * Purge de la RAM sur `ComponentCallbacks2.onTrimMemory` et sur `onRelease()`.
* **Cold Start & Biométrie :**
  * Appels natifs via bridge JNI direct vers `libhoodik_mobile.so` (démarrage $< 50\text{ ms}$ sans réveiller tout l'engine Flutter).
  * Si le coffre est verrouillé en RAM, lever **`android.app.AuthenticationRequiredException`** avec un `PendingIntent` vers `UnlockActivity` (`BiometricPrompt` Pixel 8 Pro / PIN).
  * Auto-verrouillage configurable (ex. 15 min après le dernier `onRelease()`, jamais pendant qu'un descripteur de lecture vidéo est actif).
* **Recherche & Miniatures SAF :** `querySearchDocuments()` branché sur les tokens hachés E2EE de Hoodik ; `openDocumentThumbnail()` déchiffrant la miniature en RAM vers un pipe `ParcelFileDescriptor`.
* **Écriture SAF (Phase 5b optionnelle) :** MVP en lecture seule (`FLAG_SUPPORTS_THUMBNAIL`). En Phase 5b, support `FLAG_SUPPORTS_WRITE` via buffer temporaire dans `context.cacheDir` **chiffré AES-GCM par clé éphémère Android Keystore**, puis upload chunked atomique sur `onRelease()` et destruction immédiate du fichier temporaire.

---

## 8. Phase 6 — Passerelle Anti-Censure VPN/Proxy $\rightarrow$ Sentinel dVPN (Écosystème NORSE Labs)

### 8.1 Clarification Technique Critique : NORSE Labs vs Sentinel Core sur VPS Headless
Pour éviter toute impasse de développement lors de l'implémentation par l'agent autonome, il faut distinguer précisément les deux couches de l'écosystème Sentinel :
1. **NORSE Labs (`norselabs.io` — App *DVPN* / *DVPN Plus* / *DVPN Bot*) :**
   * Service grand public et anti-censure de référence **bâti sur le réseau décentralisé Sentinel** (2 000+ serveurs, 100+ pays, supportant WireGuard, AmneziaWG, V2Ray, XRay REALITY/Vision, Hysteria 2, multihop).
   * **Point important :** NORSE Labs cible les terminaux clients (Android/F-Droid, iOS, macOS, Windows, TV, extension navigateur, Telegram Bot + QuickClient) et ne publie pas de daemon Linux headless officiel pour routeur/VPS.
2. **Réseau & SDK Officiels Sentinel (`sentinel-official/sentinel-dvpncli` v5.0+ & `sentinel-go-sdk` v2.1+) :**
   * Open source (**Apache-2.0**), conçu nativement pour tourner en **daemon headless sur serveur Linux / routeur / VPS** et se connecter aux **mêmes nœuds communautaires décentralisés du réseau Sentinel** (WireGuard et V2Ray) sans intermédiaire central. Le `go.mod` de la release CLI v5.0.0 déclare Go `1.25.5`; utiliser cette version pour compiler la release auditée. Le code `cloudmix-netgate` peut garder Go `1.24+` uniquement si sa compilation est séparée et compatible avec son SDK épinglé.
   * **Modèle de paiement headless :**
     * **Direct On-Chain (Cosmos SDK / Sentinel Hub) :** Paiement au gigaoctet ou par plan d'abonnement on-chain en jeton **`$P2P`** (ex-`$DVPN`, unité de base `udvpn`), directement de wallet serveur à nœud (zéro compte, zéro KYC, zéro PII).
     * **Autonome USDC (`x402.sentinel.co`) :** Option de paiement autonome en USDC (Base/Solana) pour sessions temporaires sans gestion manuelle de plan.

**Décision d'architecture pour la passerelle VPS :**
* **En entrée (Clients $\rightarrow$ VPS Fedora 44) :** Reproduire le meilleur de la pile anti-censure de NORSE Labs grâce au moteur unifié **`sing-box`** (**WireGuard** + **VLESS/XTLS-REALITY** + **Hysteria 2** + **Shadowsocks-2022**).
* **En sortie (VPS Fedora 44 $\rightarrow$ Internet) :** Implémenter une interface abstraite **`EgressDriver`** avec 3 drivers supportés :
  1. **`sentinel-v2ray` (Défaut recommandé en Podman Rootless) :** Piloté par `sentinel-dvpncli` v5 / `sentinel-go-sdk` v2. Ouvre un tunnel V2Ray vers le nœud Sentinel choisi et expose un **proxy SOCKS5 interne (`127.0.0.1:10808`)** vers `sing-box`, selon le template du commit SDK épinglé par v5.0.0. **Avantage attendu :** nécessite **ZÉRO privilège noyau (`CAP_NET_ADMIN` inutile)** et peut tourner rootless sur Fedora 44.
  2. **`sentinel-wg` (Mode Haute Performance) :** Piloté par `sentinel-dvpncli` en mode WireGuard dans un conteneur `egress-sentinel` muni de son propre namespace réseau (`NetNS`) et de règles `nftables` fail-closed, exposant un relais SOCKS5/HTTP ou une interface interne à `sing-box`.
  3. **`custom-outbound` (Adaptateur Universel / Secours) :** Permet à l'administrateur d'injecter un profil sortant standard (`WireGuard`, `VLESS-REALITY`, `Hysteria2`, `SOCKS5`) issu d'un fournisseur externe ou d'un export tiers si nécessaire, sans modifier l'UI ni `sing-box`.

### 8.2 Matrice des Protocoles d'Entrée (`sing-box`) — Performance & Anti-Censure

| Protocole Inbound | Transport / Port | Chiffrement | Cas d'usage cible | Client recommandé (Amis & Admin) |
| :--- | :--- | :--- | :--- | :--- |
| **WireGuard** | UDP `:51820` | Curve25519 + ChaCha20-Poly1305 | **Performance max & batterie** (4G/5G, fibre, usage quotidien). | App officielle **WireGuard** ou **Hiddify** / **sing-box**. |
| **VLESS + XTLS-REALITY** | TCP `:8443` *(ou `:443` via SNI)* | TLS 1.3 réel usurpant une cible SNI légitime (ex. domaine TLS 1.3 majeur) | **Anti-censure ultime (anti-DPI)** sur Wi-Fi filtrés, hôtels, entreprises, pays restrictifs. | **Hiddify** (Android/iOS/Win/Mac/Linux) ou **sing-box**. |
| **Hysteria 2** | UDP `:8443` (QUIC) | TLS 1.3 + contrôle congestion Brutal + obfuscation Salamander | **Performance sur réseaux mobiles instables / forte perte de paquets** + anti-censure. | **Hiddify** ou **sing-box**. |
| **Shadowsocks-2022** | TCP+UDP `:8388` | `2022-blake3-aes-256-gcm` | **Fallback léger** à faible coût CPU. | **Hiddify**, **sing-box**, **Shadowsocks**. |

> **Note sur les ports & SNI :** Pour une furtivité maximale sur les pare-feux n'autorisant que les ports 80 et 443, l'agent peut configurer un démultiplexeur TLS SNI léger (ou `caddy-l4`) sur `443/tcp` routant :
> * `drive.domaine.tld` & `sync.domaine.tld` $\rightarrow$ Caddy HTTP/HTTPS
> * `SNI cible REALITY` $\rightarrow$ `sing-box` inbound `vless-reality`

### 8.3 Routage, Micro-Segmentation & Kill-Switch (`sing-box`)
Structure de routage **obligatoire** générée dynamiquement par `cloudmix-netgate` (montée en `tmpfs` dans le conteneur `sing-box`) :

```json
{
  "log": {
    "disabled": true,
    "level": "error"
  },
  "dns": {
    "servers": [
      {
        "tag": "dns_remote",
        "address": "https://9.9.9.9/dns-query",
        "detour": "dvpn_sentinel_egress"
      },
      {
        "tag": "dns_block",
        "address": "rcode://refused"
      }
    ],
    "final": "dns_remote",
    "strategy": "prefer_ipv4"
  },
  "inbounds": [
    { "type": "wireguard", "tag": "in_wg_admin", "...": "..." },
    { "type": "wireguard", "tag": "in_wg_friends", "...": "..." },
    { "type": "vless", "tag": "in_vless_reality", "...": "..." },
    { "type": "hysteria2", "tag": "in_hysteria2", "...": "..." },
    { "type": "shadowsocks", "tag": "in_ss2022", "...": "..." }
  ],
  "outbounds": [
    {
      "type": "socks",
      "tag": "dvpn_sentinel_egress",
      "server": "127.0.0.1",
      "server_port": 10808,
      "version": "5",
      "udp_over_tcp": true
    },
    {
      "type": "direct",
      "tag": "admin_vps_lan_only"
    },
    {
      "type": "block",
      "tag": "block"
    }
  ],
  "route": {
    "rules": [
      { "protocol": "dns", "action": "hijack-dns" },
      {
        "auth_user": ["admin_primary"],
        "ip_cidr": ["10.89.0.0/16", "127.0.0.1/32"],
        "action": "route",
        "outbound": "admin_vps_lan_only"
      },
      {
        "ip_is_private": true,
        "action": "route",
        "outbound": "block"
      },
      {
        "ip_cidr": ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8", "169.254.0.0/16", "fc00::/7", "fe80::/10"],
        "action": "route",
        "outbound": "block"
      },
      {
        "port": [22, 25, 465, 587, 5432, 5443],
        "action": "route",
        "outbound": "block"
      }
    ],
    "final": "dvpn_sentinel_egress",
    "auto_detect_interface": false
  }
}
```
* **Pourquoi `final: "dvpn_sentinel_egress"` :** Même en cas de bug ou de coupure brutale du nœud Sentinel, tout trafic client Internet de `sing-box` reste dirigé vers le SOCKS Sentinel et échoue si celui-ci est indisponible. L’outbound `direct` n’est qu’une exception pour les destinations d’administration/LAN explicitement autorisées; il ne constitue jamais une sortie Internet de secours. La règle DNS emploie `hijack-dns` vers le module DNS intégré, sans l’ancien outbound `dns` déprécié.
* **Blocage SMTP (`25, 465, 587`) :** Empêche tout risque de spam sortant depuis les accès amis.
* **DNS anti-fuite :** Toutes les résolutions DNS sortent exclusivement via `detour: "dvpn_sentinel_egress"` (DoH Quad9 ou Cloudflare/AdGuard au choix).

### 8.4 Spécification du Sidecar `cloudmix-netgate` (Rust ou Go)

#### 8.4.1 Responsabilités
1. **Gestion du cycle de vie Sentinel (`EgressManager`) :**
   * Interroge la liste des nœuds Sentinel actifs (filtrables par pays, protocole `v2ray`/`wireguard`, débit mesuré, prix max en `udvpn`/`P2P`, réputation/uptime) via `sentinel-go-sdk` v2.1+ ou `sentinel-dvpncli`.
   * Ouvre, renouvelle et ferme proprement les sessions on-chain (le wallet Sentinel serveur ne contient que le solde opérationnel limité en `$P2P`, chiffré au repos via secret systemd/Podman).
   * **Healthcheck & Auto-Failover :** Sonde toutes les 30 secondes la connectivité et la latence à travers `egress-sentinel`. Si 3 sondes échouent, bascule automatiquement vers un nœud Sentinel de secours dans le pays sélectionné (pendant la bascule, le Kill-Switch bloque tout trafic non protégé).
2. **Gestion des Accès Amis (`PeerManager`) :**
   * Génère des identifiants opaques (`peer_<8_hex>`). **Ne stocke jamais de nom réel, d'email ni d'IP client sur le disque du serveur.**
   * Génère les credentials cryptographiques selon les protocoles demandés (paire Curve25519 WireGuard, UUID VLESS, mot de passe Hysteria 2, clé PSK Shadowsocks-2022).
   * Applique les politiques par pair :
     * **Quota de bande passante** (ex. $50\text{ Go}$ / mois ; rappel : la bande passante VPS consommée est de $2 \times$ le volume téléchargé par l'ami : $1 \times$ entrant depuis Sentinel + $1 \times$ sortant vers l'ami).
     * **Date d'expiration automatique** (ex. 7 jours, 30 jours, illimité).
     * **Suspension / Révocation instantanée** $\rightarrow$ régénère la config `sing-box` en `tmpfs` et déclenche un rechargement à chaud sans couper les autres amis.
   * Lit les compteurs de trafic temps réel via l'API locale interne Clash/V2Ray stats de `sing-box` (uniquement les compteurs d'octets agrégés par `peer_id`, jamais les domaines visités).
3. **Génération de Profils Clients Prêts à l'Emploi :**
   * **Fichier `.conf` + QR Code WireGuard** (import 1 clic dans l'app WireGuard).
   * **URI multi-protocoles + QR Code Hiddify / sing-box** (contenant WireGuard + VLESS-REALITY + Hysteria 2 + Shadowsocks-2022 pour basculer en mode anti-censure en 1 tap).
   * **Partage sécurisé via Hoodik :** Le frontend peut packager le profil en fichier texte dans un dossier temporaire Hoodik et générer un **lien public E2EE `#key` à usage unique / expirant**, de sorte que les clés VPN de l'ami ne transitent jamais en clair par SMS ou messagerie non chiffrée.

#### 8.4.2 Contrat API REST Interne (`cloudmix-netgate`)
Base path derrière Caddy (accès restreint Admin uniquement) : `/api/netgate/v1`

| Méthode | Endpoint | Description |
| :--- | :--- | :--- |
| `GET` | `/status` | État global : Kill-Switch (`armed`/`tripped`), nœud Sentinel actif (pays, protocole, latence ms, solde wallet `$P2P`, session ID), nombre de pairs actifs. |
| `GET` | `/sentinel/nodes?country=CH&proto=v2ray` | Liste des nœuds Sentinel disponibles triés par latence/bande passante/prix. |
| `POST` | `/sentinel/connect` | Bascule le tunnel sortant vers un nœud/pays précis (ou mode auto-best) et met à jour le nœud de secours. |
| `POST` | `/sentinel/disconnect` | Coupe la sortie dVPN (le Kill-Switch reste verrouillé : aucun trafic ami ne passe). |
| `GET` | `/peers` | Liste les pairs opaques (`peer_id`, protocoles actifs, octets consommés, quota max, date d'expiration, statut `active`/`revoked`/`quota_exceeded`). |
| `POST` | `/peers` | Crée un nouvel accès ami (paramètres : `protocols[]`, `quota_gb`, `expires_at`). Retourne `peer_id` + payloads de config (WG `.conf`, VLESS URI, Hy2 URI, SS2022 URI, profil JSON `sing-box`). |
| `PATCH` | `/peers/{peer_id}` | Modifie le quota, l'expiration ou l'état (`active`/`paused`). |
| `DELETE` | `/peers/{peer_id}` | Révoque immédiatement l'accès, supprime les clés et recharge `sing-box`. |

#### 8.4.3 Fusion Zero-Knowledge des Noms d'Amis côté Frontend
* Le fichier `/.cloudmix/netgate_roster.json` (stocké chiffré E2EE dans le Drive Hoodik de l'admin) associe chaque identifiant opaque à son étiquette humaine :
  ```json
  {
    "schema_version": 1,
    "peers": {
      "peer_9f2c8a1b": {
        "label": "Thomas — Pixel 8",
        "notes": "Accès voyage anti-censure",
        "created_at": "2026-12-09T03:00:00Z"
      }
    }
  }
  ```
* Lorsque l'admin ouvre l'onglet **« Passerelle dVPN »** dans la PWA :
  1. Le navigateur déchiffre `/.cloudmix/netgate_roster.json` depuis Hoodik en RAM.
  2. Le navigateur appelle `GET /api/netgate/v1/peers`.
  3. L'UI fusionne les deux uniquement en mémoire : le VPS `cloudmix-netgate` ne sait jamais à qui appartient `peer_9f2c8a1b`.

---

## 9. Plan d'Exécution Séquentiel pour l'Agent Autonome

L'agent doit exécuter le projet par jalons vérifiables, sans sauter les étapes de validation cryptographique et d'isolation réseau.

### Phase 0 — Audit du Repo GitHub Existant & Environnement
1. Inspecter le dépôt GitHub existant fourni par l'utilisateur (framework front, gestion d'état, lecteur vidéo, schéma, dépendances).
2. Configurer le workspace sibling `../hoodik` + `../hoodik-client` et verrouiller le commit via `just hoodik-pin`.
3. Documenter le contrat d'API exact de la version de `hoodik` clonée (auth OPAQUE, arborescence, métadonnées, chunks, S3 Direct Transfer, recherche tokens).

### Phase 1 — Infrastructure VPS Fedora 44 (IaC Reproductible)
1. Générer les fichiers systemd Quadlet Podman rootless dans `infra-fedora44/` (`cloudmix-app.network`, `postgres.container`, `hoodik.container`, `silentsuite.container`, `caddy.container`) avec étiquettes SELinux `:Z`.
2. Générer le `Caddyfile` complet (reverse proxy HTTPS, CORS, streaming `flush_interval -1`, en-têtes sécurité) et la config optionnelle S3 Direct Transfer (vérification des 4 règles bloquantes).
3. Écrire un script de vérification post-déploiement (TLS, `USE_HEADERS_FOR_AUTH`, CORS preflight, isolation `firewalld`).

### Phase 2 — Socle Commun CloudmixNetflix (Schéma & Moteur d'Ingestion)
1. Implémenter le schéma `/.cloudmix/catalog.index.json` + journal append-only `devices/delta_<deviceId>_<ts>_<opId>.json` et fusion CRDT champ par champ avec tests identiques en TypeScript (Web) et Dart (Android).
2. Implémenter le moteur d'extraction de métadonnées et tri automatique (vidéo, audio, image, document) 100 % côté client.
3. Valider par tests unitaires la fusion sans conflit entre 2 clients concurrents (Fedora + Pixel 8 Pro).

### Phase 3 — Surface Web / PWA (Adaptation du Projet GitHub + Streaming E2EE)
1. Compiler `hoodik/cryptfns` et `hoodik/transfer` en WASM et les intégrer à `cloudmix-web/`.
2. Implémenter l'authentification OPAQUE + gestion `Authorization: Bearer`.
3. Implémenter le **Service Worker de streaming E2EE (`HTTP 206 Partial Content`)** avec mappage $O(1)$ `[start, end]` $\rightarrow$ chunks, Web Worker WASM, prefetch $N+1$ et cache RAM LRU borné.
4. Connecter les vues Drive + CloudmixNetflix et la reprise de lecture synchronisée.
5. **Validation Phase 3 :** Lire une vidéo chiffrée $> 2\text{ Go}$ sur Fedora (Firefox & Chromium), effectuer 10 sauts rapides (`seeking`), vérifier que la RAM reste bornée ($< 150\text{ Mo}$) et qu'aucun octet clair n'est écrit dans `CacheStorage` ou `localStorage`.

### Phase 4 — Surface Native Android (Fork `hoodik-client` + UI CloudmixNetflix)
1. Configurer le fork `hoodik-client` et vérifier le build release APK (`flutter build apk --release` et `just release-check`).
2. Intégrer `CatalogService` (Drift) et les vues CloudmixNetflix en réutilisant les 3 isolates et le cache LRU chiffré de 8 Go.
3. Brancher le lecteur vidéo/audio natif sur le flux déchiffré en RAM (décodage matériel Tensor G3, seeking fluide, MediaSession audio arrière-plan).

### Phase 5 — Pont Natif Android `DocumentsProvider` (SAF) sur Pixel 8 Pro Non Rooté
1. Implémenter `HoodikDocumentsProvider.kt` et `HoodikProxyFileCallback.kt` dans `android/app/src/main/kotlin/.../saf/`.
2. Connecter le bridge JNI direct vers `libhoodik_mobile.so` + cache LRU RAM 48 Mo + read-ahead + support `OfflineManager`.
3. Implémenter la gestion du cold start et `AuthenticationRequiredException` $\rightarrow$ `UnlockActivity` biométrique.
4. Brancher `querySearchDocuments` (tokens E2EE) et `openDocumentThumbnail`.
5. **Validation Phase 5 (Tests réels sur Pixel 8 Pro non rooté) :**
   * Déverrouillage biométrique en cold start depuis le sélecteur Android.
   * Lecture + seeking à 50 % et 90 % d'une vidéo MKV 4K/1080p directement dans **VLC Android** via SAF.
   * Ouverture FLAC + PDF dans des apps tierces.
   * Audit via `adb shell` de `/sdcard/` et `/data/data/<pkg>/cache` prouvant **zéro fichier déchiffré sur disque**.
6. *(Phase 5b optionnelle)* : Support `FLAG_SUPPORTS_WRITE` avec buffer temporaire chiffré par Android Keystore + re-upload chunked sur `onRelease()`.

### Phase 6 — Passerelle Anti-Censure VPN/Proxy $\rightarrow$ Sentinel dVPN (`cloudmix-netgate`)
1. Épingler une release et un digest d’image de `sentinel-dvpncli`, le commit exact de `sentinel-go-sdk`, ainsi qu’une release `sing-box` avec son schéma de configuration compatible; compiler la CLI v5.0.0 avec Go 1.25.5. Générer les Quadlets Podman isolés sur `cloudmix-netgate.network` : `cloudmix-gateway.pod` (raccordé au réseau et propriétaire de la publication des seuls ports entrants autorisés), `egress-sentinel.container` et `sing-box.container` tous deux attachés via `Pod=cloudmix-gateway.pod`, puis `cloudmix-netgate.container` séparé. Le pod fournit le loopback partagé attendu; ne pas publier SOCKS/API Sentinel. Définir avant le code un canal de contrôle étroit, authentifié et à privilèges minimaux entre `cloudmix-netgate` (conteneur séparé) et le client Sentinel; ne pas supposer que le service peut joindre une API liée au loopback du pod. Valider que l’artefact exécuté correspond à la source épinglée, ainsi que l’isolation rootless/SELinux, avant de démarrer le tunnel. `sing-box` conserve sa configuration en `tmpfs`, `log.disabled: true` et aucun fallback Internet direct.
2. Développer le sidecar `cloudmix-netgate` (API REST `/api/netgate/v1`, `EgressDriver` Sentinel + pluggable, healthcheck + auto-failover, `PeerManager` avec génération WireGuard / VLESS-REALITY / Hysteria 2 / Shadowsocks-2022, quotas et expirations, rechargement à chaud `sing-box`).
3. Développer l'onglet Admin **« Passerelle dVPN »** dans `cloudmix-web/` :
   * Tableau de bord Sentinel (pays, latence, Kill-Switch, sélection nœuds, solde `$P2P`).
   * Création/révocation d'accès amis avec fusion E2EE de `/.cloudmix/netgate_roster.json`.
   * Export QR Codes (WireGuard & Hiddify/sing-box) + partage en 1 clic via lien public E2EE Hoodik `#key`.
4. **Validation Sécurité Phase 6 (Tests Obligatoires) :**
   * **Test IP publique :** Vérifier depuis un client ami (WireGuard, VLESS-REALITY et Hysteria 2) que l'IP de sortie et les serveurs DNS affichés appartiennent exclusivement au nœud Sentinel choisi, jamais au VPS Fedora 44.
   * **Test Kill-Switch (Fail-Closed) :** Tuer brutalement le conteneur `egress-sentinel` pendant un téléchargement ami $\rightarrow$ vérifier que 100 % des paquets sont bloqués immédiatement (zéro fuite sur l'IP du VPS).
   * **Test Micro-Segmentation :** Depuis un profil `friend_*`, tenter de joindre `127.0.0.1`, l'IP privée Podman, le port SSH (`22`), PostgreSQL (`5432`) et `cloudmix-netgate` $\rightarrow$ vérifier 100 % de refus (`BLOCK`).
   * **Test Anti-Censure :** Vérifier que le handshake VLESS+REALITY passe à travers un pare-feu restrictif n'autorisant que TCP 443 et imite un certificat TLS 1.3 légitime lors d'une sonde active.
   * **Test Révocation & Quota :** Révoquer un pair depuis l'UI $\rightarrow$ vérifier la coupure de session en $< 5\text{ s}$ sans interrompre les autres utilisateurs connectés.

---

## 10. Checklist d'Entrée pour l'Agent (À Compléter dès Réception du Repo GitHub)

Dès que l'utilisateur fournira son dépôt GitHub existant et ses paramètres d'infrastructure, l'agent devra consigner :
- [ ] Stack frontend actuelle de `cloudmix-web/` (framework, bundler, lecteur média, compatibilité WASM/SW).
- [ ] Composants UI média existants réutilisables et logique backend à supprimer/migrer côté client pour le Zero-Knowledge.
- [ ] Noms de domaine cibles (`drive.<domaine>`, `sync.<domaine>`, optionnel `s3.<domaine>`, domaine cible SNI pour REALITY).
- [ ] Forfait bande passante mensuelle du VPS Fedora 44 (pour calibrer les quotas par défaut des amis sachant le facteur $2 \times$).
- [ ] Mode de financement Sentinel choisi sur le VPS : wallet on-chain `$P2P` (recommandé pour sessions continues / plans) ou mode autonome USDC `x402.sentinel.co`, et pays de sortie prioritaires par défaut.
- [ ] Préférence d'enrichissement média : 100 % local (regex + métadonnées embarquées) ou option TMDB activable côté client.
