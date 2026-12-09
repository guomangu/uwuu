#!/usr/bin/env bash
set -Eeuo pipefail

API_UNIT=e2ee-cloudmix-dev-api.service
WEB_UNIT=e2ee-cloudmix-dev-web.service
SLICE_UNIT=e2ee-cloudmix-local.slice
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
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

# Clean up the exact names used by the earlier local launcher only if the
# loaded unit's working directory proves it belongs to this checkout.
for legacy_unit in cloudmix-dev-api.service cloudmix-dev-web.service; do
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
  [[ "$state" == loaded ]] && loaded+=("$unit")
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

slice_state="$(systemctl --user show "$SLICE_UNIT" --property=ActiveState --value 2>/dev/null || true)"
if [[ "$slice_state" == active ]]; then
  systemctl --user stop "$SLICE_UNIT"
fi
slice_state="$(systemctl --user show "$SLICE_UNIT" --property=ActiveState --value 2>/dev/null || true)"
[[ "$slice_state" != active ]] || { printf 'stop: %s est encore active\n' "$SLICE_UNIT" >&2; exit 1; }
legacy_slice_description="$(systemctl --user show cloudmix-local.slice --property=Description --value 2>/dev/null || true)"
if [[ "$legacy_slice_description" == 'Bounded local E2EE development resource slice' ]]; then
  legacy_slice_state="$(systemctl --user show cloudmix-local.slice --property=ActiveState --value 2>/dev/null || true)"
  if [[ "$legacy_slice_state" == active ]]; then systemctl --user stop cloudmix-local.slice; fi
  legacy_slice_state="$(systemctl --user show cloudmix-local.slice --property=ActiveState --value 2>/dev/null || true)"
  [[ "$legacy_slice_state" != active ]] || { echo 'stop: cloudmix-local.slice est encore active' >&2; exit 1; }
fi
echo 'Installation, configuration, secrets et données conservés.'
