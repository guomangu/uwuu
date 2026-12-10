#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
CHECKOUT_ID="$(printf '%s' "$ROOT" | sha256sum | awk '{print $1}')"
API_UNIT="e2ee-cloudmix-$CHECKOUT_ID-dev-api.service"
WEB_UNIT="e2ee-cloudmix-$CHECKOUT_ID-dev-web.service"
LEGACY_API_UNIT=e2ee-cloudmix-dev-api.service
LEGACY_WEB_UNIT=e2ee-cloudmix-dev-web.service
QUADLET_SOURCE_DIR="$ROOT/infra-fedora44"
QUADLET_MANIFEST="$QUADLET_SOURCE_DIR/quadlet-units.list"

if (($#)); then
  echo 'Usage: ./stop.sh' >&2
  exit 2
fi
command -v systemctl >/dev/null 2>&1 || { echo 'stop: systemctl est requis' >&2; exit 1; }
systemctl --user show-environment >/dev/null 2>&1 || { echo 'stop: session systemd utilisateur indisponible' >&2; exit 1; }

declare -A known_units=()
known_units["$API_UNIT"]=1
known_units["$WEB_UNIT"]=1

# Clean up units from the previous launcher only when their effective
# WorkingDirectory proves they belong to this checkout.
for legacy_unit in "$LEGACY_API_UNIT" "$LEGACY_WEB_UNIT" cloudmix-dev-api.service cloudmix-dev-web.service; do
  legacy_directory="$(systemctl --user show "$legacy_unit" --property=WorkingDirectory --value 2>/dev/null || true)"
  if [[ "$legacy_directory" == "$ROOT/hoodik" ]]; then
    known_units["$legacy_unit"]=1
  fi
done

# Use only the exact basenames of Quadlet definitions shipped by this project.
# A global cloudmix-* scan can capture another checkout's units under the same
# user account, so locally installed but untracked units are intentionally not
# considered project-owned by this script.
if [[ -d "$QUADLET_SOURCE_DIR" ]]; then
  while IFS= read -r -d '' definition; do
    name="$(basename -- "$definition")"
    case "$name" in
      *.container|*.kube|*.pod)
        known_units["${name%.*}.service"]=1
        ;;
    esac
  done < <(find "$QUADLET_SOURCE_DIR" -type f \( -name '*.container' -o -name '*.kube' -o -name '*.pod' \) -print0)
fi
if [[ -f "$QUADLET_MANIFEST" ]]; then
  while IFS= read -r entry || [[ -n "$entry" ]]; do
    entry="${entry%%#*}"
    entry="${entry//[[:space:]]/}"
    [[ -z "$entry" ]] && continue
    [[ "$entry" =~ ^(cloudmix|e2ee)-[A-Za-z0-9_.@:-]+\.service$ ]] || {
      echo "stop: entrée Quadlet invalide dans $QUADLET_MANIFEST: $entry" >&2
      exit 1
    }
    known_units["$entry"]=1
  done < "$QUADLET_MANIFEST"
fi

mapfile -t units < <(printf '%s\n' "${!known_units[@]}" | sort)
loaded=()
for unit in "${units[@]}"; do
  state="$(systemctl --user show "$unit" --property=LoadState --value 2>/dev/null || true)"
  [[ "$state" == loaded ]] || continue
  case "$unit" in
    "$API_UNIT"|"$WEB_UNIT")
      working_directory="$(systemctl --user show "$unit" --property=WorkingDirectory --value 2>/dev/null || true)"
      if [[ "$working_directory" != "$ROOT/hoodik" ]]; then
        echo "stop: refusing to stop $unit because its WorkingDirectory does not prove ownership by this checkout" >&2
        exit 1
      fi
      loaded+=("$unit")
      ;;
    *) loaded+=("$unit") ;;
  esac
done

if ((${#loaded[@]})); then
  systemctl --user stop "${loaded[@]}"
  for unit in "${loaded[@]}"; do
    active="$(systemctl --user show "$unit" --property=ActiveState --value 2>/dev/null || true)"
    [[ "$active" == inactive || "$active" == failed || "$active" == not-found ]] || {
      echo "stop: $unit est encore dans l’état $active" >&2
      exit 1
    }
  done
  printf 'Services E2EE/Cloudmix arrêtés: %s\n' "${loaded[*]}"
else
  echo 'Aucun service local ou Quadlet du projet n’était chargé.'
fi

echo 'Les slices restent chargées pour éviter d’arrêter une slice partagée.'
echo 'Installation, configuration, secrets et données conservés.'
