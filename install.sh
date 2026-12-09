#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
MIN_AVAILABLE_KB=$((2 * 1024 * 1024))
DRY_RUN=false
PREFLIGHT=false
PREFLIGHT_HAS_DIRTY_MANIFESTS=false
VERIFY_SCOPE=false

usage() {
  cat <<'USAGE'
Usage: ./install.sh [--dry-run|--preflight] [--verify-scope] [--help]

Install the Fedora host tools and resolve dependencies for Hoodik (Rust),
the Web app (Node/Yarn), Netgate (Go), and Flutter/Dart client. Android
SDK/NDK and JDK are outside the server/local profile.
The script preserves .env and existing submodule worktrees; it never starts
services or overwrites the root start.sh.
USAGE
}

fail() { printf 'install: %s\n' "$*" >&2; exit 1; }
run() {
  if [[ "$DRY_RUN" == true ]]; then printf '+'; printf ' %q' "$@"; printf '\n'; else "$@"; fi
}

while (($#)); do
  case "$1" in
    --android) fail 'Android SDK/NDK installation is outside the Fedora server/local profile; install the mobile toolchain separately when Android builds are required' ;;
    --dry-run) DRY_RUN=true ;;
    --preflight) PREFLIGHT=true ;;
    --verify-scope) VERIFY_SCOPE=true ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; fail "option inconnue: $1" ;;
  esac
  shift
done

[[ -f /etc/os-release ]] || fail 'impossible de détecter le système; Fedora est requis'
# shellcheck disable=SC1091
source /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in
  *fedora*|*" rhel "*|*" centos "*) ;;
  *) fail "Fedora ou une distribution compatible Fedora est requise (détecté: ${PRETTY_NAME:-inconnu})" ;;
esac

if [[ "$DRY_RUN" != true && "$PREFLIGHT" != true && "$VERIFY_SCOPE" != true ]]; then
  available_kb="$(awk '/^MemAvailable:/ {print $2; exit}' /proc/meminfo)"
  [[ "$available_kb" =~ ^[0-9]+$ ]] || fail 'lecture MemAvailable impossible'
  (( available_kb >= MIN_AVAILABLE_KB )) || fail "installation/compilation des dépendances requiert 2 Gio disponibles; mesuré ${available_kb} kio. Arrête ./stop.sh et libère de la mémoire avant de réessayer."
fi

verify_scope() {
  local cgroup_rel cgroup_dir quota period
  cgroup_rel="$(awk -F: '$1 == "0" {print $3; exit}' /proc/self/cgroup)"
  [[ -n "$cgroup_rel" ]] || fail 'scope cgroup v2 introuvable'
  cgroup_dir="/sys/fs/cgroup$cgroup_rel"
  [[ "$(cat "$cgroup_dir/memory.high" 2>/dev/null || true)" == 1073741824 ]] || fail 'MemoryHigh=1G non appliqué'
  [[ "$(cat "$cgroup_dir/memory.max" 2>/dev/null || true)" == 1610612736 ]] || fail 'MemoryMax=1536M non appliqué'
  [[ "$(cat "$cgroup_dir/memory.swap.max" 2>/dev/null || true)" == 0 ]] || fail 'MemorySwapMax=0 non appliqué'
  [[ "$(cat "$cgroup_dir/pids.max" 2>/dev/null || true)" == 64 ]] || fail 'TasksMax=64 non appliqué'
  read -r quota period < "$cgroup_dir/cpu.max" || fail 'cpu.max illisible'
  [[ "$quota" =~ ^[0-9]+$ && "$period" =~ ^[0-9]+$ ]] && (( quota * 2 == period * 3 )) || fail 'CPUQuota=150% non appliqué'
  [[ -z "${CUDA_VISIBLE_DEVICES+x}" || -z "$CUDA_VISIBLE_DEVICES" ]] || fail 'CUDA_VISIBLE_DEVICES non masqué'
  [[ -z "${HIP_VISIBLE_DEVICES+x}" || -z "$HIP_VISIBLE_DEVICES" ]] || fail 'HIP_VISIBLE_DEVICES non masqué'
  [[ -z "${ROCR_VISIBLE_DEVICES+x}" || -z "$ROCR_VISIBLE_DEVICES" ]] || fail 'ROCR_VISIBLE_DEVICES non masqué'
  [[ -z "${GPU_DEVICE_ORDINAL+x}" || -z "$GPU_DEVICE_ORDINAL" ]] || fail 'GPU_DEVICE_ORDINAL non masqué'
}

if [[ "$VERIFY_SCOPE" == true ]]; then verify_scope; exit 0; fi

if [[ "$DRY_RUN" != true ]]; then
  command -v dnf >/dev/null 2>&1 || fail 'dnf est requis sur Fedora'
  command -v systemd-run >/dev/null 2>&1 || fail 'systemd-run est requis pour imposer les plafonds de ressources'
  command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1 || fail 'session systemd utilisateur indisponible; ouvre une session Fedora utilisateur'
  command -v git >/dev/null 2>&1 || fail 'git est nécessaire avant de résoudre les sous-modules'
  (( EUID != 0 )) || fail 'exécute ./install.sh depuis un compte utilisateur normal; le script utilise sudo uniquement pour DNF'
  command -v sudo >/dev/null 2>&1 || fail 'sudo est nécessaire pour installer les paquets Fedora'
fi

check_dependency_manifests() {
  local dependency_repo dirty
  local -a dependency_paths
  for dependency_repo in hoodik hoodik-client .; do
    case "$dependency_repo" in
      hoodik)
        [[ -f "$ROOT/hoodik/Cargo.toml" ]] || continue
        dependency_paths=(package.json yarn.lock Cargo.toml Cargo.lock)
        ;;
      hoodik-client)
        [[ -f "$ROOT/hoodik-client/pubspec.yaml" ]] || continue
        dependency_paths=(pubspec.yaml pubspec.lock)
        ;;
      .) dependency_paths=(cloudmix-netgate/go.mod cloudmix-netgate/go.sum) ;;
    esac
    dirty="$(git -C "$ROOT/$dependency_repo" status --porcelain -- "${dependency_paths[@]}")" || fail "git status impossible pour les manifestes de dépendances ($dependency_repo)"
    if [[ -n "$dirty" ]]; then
      if [[ "$PREFLIGHT" == true ]]; then
        printf 'Préflight: manifestes/lockfiles modifiés dans %s; un résolveur doit être bloqué pour préserver ces changements:\n%s\n' "$dependency_repo" "$dirty" >&2
        PREFLIGHT_HAS_DIRTY_MANIFESTS=true
      else
        printf 'install: manifestes/lockfiles de dépendances modifiés dans %s; sauvegarde/commit ces changements avant l’installation pour éviter qu’un résolveur les remplace:\n%s\n' "$dependency_repo" "$dirty" >&2
        exit 1
      fi
    fi
  done
}
if [[ "$DRY_RUN" != true && "$PREFLIGHT" != true ]]; then check_dependency_manifests; fi

packages=(git curl ca-certificates gcc gcc-c++ make pkgconf-pkg-config openssl-devel perl cmake clang llvm libclang-devel nodejs npm golang unzip xz tar gzip python3-devel gtk3-devel mesa-libGL-devel)

export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
device_policy=false
bounded=()
refresh_bounded_scope() {
  bounded=(--user --scope --property=CPUQuota=150% --property=MemoryHigh=1G --property=MemoryMax=1536M --property=MemorySwapMax=0 --property=TasksMax=64 --setenv="HOME=$HOME" --setenv="PATH=$PATH" --setenv=CARGO_BUILD_JOBS=1 --setenv=GOMAXPROCS=1 --setenv=NODE_OPTIONS=--max-old-space-size=768 --setenv=CUDA_VISIBLE_DEVICES= --setenv=HIP_VISIBLE_DEVICES= --setenv=ROCR_VISIBLE_DEVICES= --setenv=GPU_DEVICE_ORDINAL=)
  if [[ "$device_policy" == true ]]; then bounded+=(--property=DevicePolicy=closed); fi
  return 0
}
refresh_bounded_scope
if [[ "$DRY_RUN" != true ]]; then
  if systemd-run --user --scope --quiet --property=DevicePolicy=closed -- /usr/bin/true >/dev/null 2>&1; then
    device_policy=true
    refresh_bounded_scope
  else
    printf 'install: avertissement: DevicePolicy=closed indisponible; CUDA/HIP/ROCm restent masqués par environnement.\n' >&2
  fi
  systemd-run "${bounded[@]}" -- "$ROOT/install.sh" --verify-scope >/dev/null 2>&1 || fail 'systemd/cgroup ne peut pas appliquer les plafonds CPU/RAM/GPU; aucun paquet ni aucune dépendance ne seront installés sans limites vérifiées'
fi

if [[ "$DRY_RUN" == true ]]; then
  printf 'Fedora: paquets hôte requis:'; printf ' %s' "${packages[@]}"; printf '\n'
elif [[ "$PREFLIGHT" == true ]]; then
  printf 'Préflight: paquets hôte qui seraient installés:'; printf ' %s' "${packages[@]}"; printf '\n'
else
  run systemd-run "${bounded[@]}" -- sudo dnf install -y "${packages[@]}"
fi

if ! command -v rustup >/dev/null 2>&1; then
  if [[ "$DRY_RUN" == true || "$PREFLIGHT" == true ]]; then
    printf '+ install Rust stable via https://sh.rustup.rs (minimal profile)\n'
  else
    rustup_script="$(mktemp)"
    curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs -o "$rustup_script"
    run systemd-run "${bounded[@]}" -- sh "$rustup_script" -y --profile minimal --default-toolchain stable --no-modify-path
    rm -f -- "$rustup_script"
    export PATH="$HOME/.cargo/bin:$PATH"
    refresh_bounded_scope
  fi
fi
if [[ "$DRY_RUN" != true && "$PREFLIGHT" != true ]]; then
  run systemd-run "${bounded[@]}" -- rustup toolchain install stable --profile minimal
  run systemd-run "${bounded[@]}" -- rustup default stable
  run systemd-run "${bounded[@]}" -- rustup target add wasm32-unknown-unknown
  for tool in rustc cargo; do command -v "$tool" >/dev/null || fail "$tool est introuvable après installation de Rust"; done
  node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 22 ? 0 : 1)' || fail "Node.js 22+ est requis; Fedora fournit $(node --version). Mets Fedora à niveau ou installe Node 22+ dans ton compte utilisateur."
  go_version="$(GOTOOLCHAIN=local go env GOVERSION 2>/dev/null || true)"
  if [[ "$go_version" =~ ^go([0-9]+)\.([0-9]+) ]]; then
    go_major="${BASH_REMATCH[1]}" go_minor="${BASH_REMATCH[2]}"
    (( go_major > 1 || (go_major == 1 && go_minor >= 24) )) || fail "Go 1.24+ est requis par Netgate; Fedora fournit $go_version. Mets Fedora à niveau ou installe Go 1.24+."
  else
    fail "impossible de détecter Go 1.24+ après installation (détecté: ${go_version:-absent})"
  fi
fi

# Initialize only absent submodules. Never fetch, reset, or checkout an existing
# worktree: developer changes in either nested repository must remain intact.
for submodule in hoodik hoodik-client; do
  if [[ "$DRY_RUN" == true ]]; then
    printf '+ verify submodule commit and preserve existing worktree: %s\n' "$submodule"
    continue
  fi
  expected="$(git -C "$ROOT" ls-tree HEAD "$submodule" | awk '{print $3}')"
  [[ -n "$expected" ]] || fail "le sous-module $submodule n'est pas enregistré dans le dépôt principal"
  if [[ "$PREFLIGHT" == true ]]; then
    source_file="$ROOT/$submodule/Cargo.toml"
    [[ "$submodule" != hoodik-client ]] || source_file="$ROOT/$submodule/pubspec.yaml"
    if [[ -f "$source_file" ]]; then
      actual="$(git -C "$ROOT/$submodule" rev-parse HEAD 2>/dev/null)" || fail "sous-module $submodule présent mais non initialisé correctement"
      [[ "$actual" == "$expected" ]] || fail "$submodule est au commit $actual au lieu de $expected; le préflight ne modifiera pas son worktree"
      printf 'Sous-module %s initialisé au commit attendu.\n' "$submodule"
    else
      printf 'Sous-module %s absent; ./install.sh l’initialisera sans checkout d’un worktree existant.\n' "$submodule"
    fi
    continue
  fi
  if [[ ! -e "$ROOT/$submodule/Cargo.toml" && ! -e "$ROOT/$submodule/pubspec.yaml" ]]; then
    run systemd-run "${bounded[@]}" --working-directory="$ROOT" -- git submodule update --init -- "$submodule"
  fi
  actual="$(git -C "$ROOT/$submodule" rev-parse HEAD 2>/dev/null)" || fail "sous-module $submodule absent; exécute git submodule update --init --recursive puis ./install.sh"
  [[ "$actual" == "$expected" ]] || fail "$submodule est au commit $actual au lieu de $expected; install.sh ne modifiera pas son worktree. Vérifie/sauvegarde tes changements puis synchronise le sous-module manuellement."
done
if [[ "$DRY_RUN" != true ]]; then check_dependency_manifests; fi

if [[ "$DRY_RUN" == true ]]; then
  printf '+ bounded dependency resolution (CPU 150%%, RAM max 1536 MiB, swap 0, tasks 64; GPU hidden)\n'
  printf '+ cargo fetch --locked; yarn install --frozen-lockfile; wasm-pack install/build; build Web editor; go mod download; flutter pub get\n'
  exit 0
fi

if [[ "$PREFLIGHT" == true ]]; then
  available_kb="$(awk '/^MemAvailable:/ {print $2; exit}' /proc/meminfo)"
  printf 'Préflight Fedora/cgroup terminé. MemAvailable=%s kio (seuil installation/build: %s kio).\n' "$available_kb" "$MIN_AVAILABLE_KB"
  if [[ "$PREFLIGHT_HAS_DIRTY_MANIFESTS" == true ]]; then
    printf 'Préflight incomplet: sauvegarde ou commit les manifestes listés avant une installation réelle.\n' >&2
    exit 1
  fi
  printf 'Aucun paquet, fichier .env, sous-module ou service n’a été modifié.\n'
  exit 0
fi

if ! command -v yarn >/dev/null 2>&1 || [[ "$(yarn --version 2>/dev/null || true)" != 1.22.19 ]]; then
  run systemd-run "${bounded[@]}" -- npm install --global --prefix "$HOME/.local" yarn@1.22.19
  export PATH="$HOME/.local/bin:$PATH"
  refresh_bounded_scope
fi
if [[ -x "$ROOT/.tools/flutter/bin/flutter" ]]; then
  export PATH="$ROOT/.tools/flutter/bin:$PATH"
  refresh_bounded_scope
elif ! command -v flutter >/dev/null 2>&1; then
  if [[ -e "$ROOT/.tools/flutter" ]]; then
    fail "un chemin existe déjà à $ROOT/.tools/flutter mais Flutter n'y est pas installé; déplace-le manuellement, puis relance"
  fi
  mkdir -p "$ROOT/.tools"
  run systemd-run "${bounded[@]}" -- git clone --depth 1 --branch stable https://github.com/flutter/flutter.git "$ROOT/.tools/flutter"
  export PATH="$ROOT/.tools/flutter/bin:$PATH"
  refresh_bounded_scope
fi
for tool in rustup cargo node yarn go flutter; do command -v "$tool" >/dev/null 2>&1 || fail "outil manquant après installation: $tool"; done
node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 22 ? 0 : 1)' || fail "Node.js 22+ requis, détecté $(node --version)"
go_version="$(GOTOOLCHAIN=local go env GOVERSION 2>/dev/null || true)"
if [[ "$go_version" =~ ^go([0-9]+)\.([0-9]+) ]]; then
  go_major="${BASH_REMATCH[1]}" go_minor="${BASH_REMATCH[2]}"
  (( go_major > 1 || (go_major == 1 && go_minor >= 24) )) || fail "Go 1.24+ requis, détecté $go_version"
else
  fail "Go 1.24+ requis, version introuvable: ${go_version:-absent}"
fi

run systemd-run "${bounded[@]}" --working-directory="$ROOT/hoodik" -- cargo fetch --locked
run systemd-run "${bounded[@]}" --working-directory="$ROOT/hoodik" -- yarn install --frozen-lockfile
run systemd-run "${bounded[@]}" -- cargo install --locked --version 0.15.1 wasm-pack
run systemd-run "${bounded[@]}" --working-directory="$ROOT/hoodik" -- yarn workspace @hoodik/transfer run wasm-pack
mkdir -p "$ROOT/hoodik/web/node_modules/transfer"
run cp -R "$ROOT/hoodik/transfer/pkg/." "$ROOT/hoodik/web/node_modules/transfer/"
run systemd-run "${bounded[@]}" --working-directory="$ROOT/hoodik" -- yarn workspace @hoodik/editor run build
run systemd-run "${bounded[@]}" --working-directory="$ROOT/cloudmix-netgate" -- go mod download
run systemd-run "${bounded[@]}" --working-directory="$ROOT/hoodik-client" -- flutter pub get

for env_pair in "$ROOT/.env.example:$ROOT/.env" "$ROOT/hoodik/.env.example:$ROOT/hoodik/.env"; do
  example="${env_pair%%:*}"
  local_env="${env_pair#*:}"
  if [[ ! -e "$local_env" && -f "$example" ]]; then
    cp -- "$example" "$local_env"
    chmod 600 "$local_env"
    printf 'Fichier local %s créé depuis son exemple; il reste ignoré par Git.\n' "${local_env#"$ROOT"/}"
  fi
done

printf '\nInstallation des dépendances terminée. Aucun service n’a été démarré.\n'
printf 'Lance ./start.sh pour le mode local sur 127.0.0.1, ./start.sh test pour les validations, puis ./stop.sh pour arrêter.\n'
