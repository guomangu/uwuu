#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf -- "$TEMP_DIR"' EXIT
mkdir -p "$TEMP_DIR/bin"

# Source start.sh without running its CLI, then replace systemctl with a
# deterministic property responder. This exercises the same guards used by
# start_local without launching or stopping any service.
source "$ROOT/scripts/start.sh"
CGROUP_ROOT="$TEMP_DIR/cgroup"
FAKE_SLICE_GROUP="/user.slice/$SLICE_UNIT"
mkdir -p "$CGROUP_ROOT$FAKE_SLICE_GROUP/$API_UNIT" "$CGROUP_ROOT$FAKE_SLICE_GROUP/$WEB_UNIT"
systemctl() {
  [[ "${1:-}" == --user ]] || return 90
  shift
  [[ "${1:-}" == show ]] || return 90
  local unit="$2" property="${3#--property=}"
  case "$property" in
    Slice) printf '%s\n' "${FAKE_EFFECTIVE_SLICE:-$SLICE_UNIT}" ;;
    WorkingDirectory)
      if [[ "$unit" == "$LEGACY_API_UNIT" ]]; then echo /other/checkout/hoodik; else printf '%s\n' "$ROOT/hoodik"; fi
      ;;
    ControlGroup)
      if [[ "${FAKE_OUTSIDE_CGROUP:-false}" == true && "$unit" != "$SLICE_UNIT" ]]; then
        printf '/user.slice/other.slice/%s\n' "$unit"
      elif [[ "$unit" == "$SLICE_UNIT" ]]; then
        printf '%s\n' "$FAKE_SLICE_GROUP"
      else
        printf '%s/%s\n' "$FAKE_SLICE_GROUP" "$unit"
      fi
      ;;
    LoadState)
      if [[ "${FAKE_LEGACY_LOADED:-false}" == true && "$unit" == "$LEGACY_API_UNIT" ]]; then echo loaded; else echo not-found; fi
      ;;
    *) echo '' ;;
  esac
}

verify_service_slice_properties || { echo 'valid effective service properties were rejected' >&2; exit 1; }
if FAKE_EFFECTIVE_SLICE=foreign.slice verify_service_slice_properties; then
  echo 'start guard accepted a Slice= override outside the checkout slice' >&2
  exit 1
fi
if FAKE_OUTSIDE_CGROUP=true verify_service_cgroups; then
  echo 'start guard accepted service ControlGroup outside the verified slice' >&2
  exit 1
fi
verify_service_cgroups || { echo 'valid service ControlGroup below the verified slice was rejected' >&2; exit 1; }

if (FAKE_LEGACY_LOADED=true; refuse_legacy_units_from_other_checkout) > "$TEMP_DIR/legacy.out" 2>&1; then
  echo 'start guard accepted a static legacy unit from another checkout' >&2
  exit 1
fi
grep -Fq 'loaded from another checkout' "$TEMP_DIR/legacy.out" || {
  echo 'start guard failed without identifying the foreign legacy unit' >&2
  exit 1
}
cat > "$TEMP_DIR/bin/systemctl" <<'MOCK'
#!/usr/bin/env bash
set -Eeuo pipefail
if [[ "${1:-}" == --user ]]; then shift; fi
if [[ "${1:-}" == show-environment ]]; then exit 0; fi
[[ "${1:-}" == show ]] || {
  if [[ "${1:-}" == stop ]]; then
    shift
    printf '%s\n' "$@" >> "$FAKE_SYSTEMCTL_STOPS"
    exit 0
  fi
  echo "unexpected fake systemctl command: $*" >&2
  exit 90
}
shift
unit="$1"
property="${2#--property=}"
case "$property" in
  LoadState)
    case "$unit" in
      "$API_UNIT"|"$WEB_UNIT"|"$LEGACY_API_UNIT") echo loaded ;;
      *) echo not-found ;;
    esac
    ;;
  WorkingDirectory)
    case "$unit" in
      "$API_UNIT"|"$WEB_UNIT")
        if [[ "${FAKE_FOREIGN_DYNAMIC:-false}" == true ]]; then echo /other/checkout/hoodik; else echo "$ROOT/hoodik"; fi
        ;;
      "$LEGACY_API_UNIT") echo /other/checkout/hoodik ;;
      *) echo '' ;;
    esac
    ;;
  ActiveState)
    if [[ -f "$FAKE_SYSTEMCTL_STOPS" ]] && grep -Fxq "$unit" "$FAKE_SYSTEMCTL_STOPS"; then echo inactive; else echo active; fi
    ;;
  *) echo '' ;;
esac
MOCK
chmod +x "$TEMP_DIR/bin/systemctl"

export ROOT API_UNIT WEB_UNIT LEGACY_API_UNIT LEGACY_WEB_UNIT
export PATH="$TEMP_DIR/bin:$PATH"
export FAKE_SYSTEMCTL_STOPS="$TEMP_DIR/stops"
: > "$FAKE_SYSTEMCTL_STOPS"

"$ROOT/scripts/stop.sh" > "$TEMP_DIR/owned.out"
mapfile -t stopped < "$FAKE_SYSTEMCTL_STOPS"
[[ "${stopped[*]}" == "$API_UNIT $WEB_UNIT" ]] || {
  echo "expected only this checkout's API/Web services to stop; got: ${stopped[*]:-none}" >&2
  exit 1
}
if [[ " ${stopped[*]} " == *" $LEGACY_API_UNIT "* || " ${stopped[*]} " == *" $LEGACY_WEB_UNIT "* ]]; then
  echo 'stop.sh attempted to stop a legacy unit owned by another checkout' >&2
  exit 1
fi

: > "$FAKE_SYSTEMCTL_STOPS"
if FAKE_FOREIGN_DYNAMIC=true "$ROOT/scripts/stop.sh" > "$TEMP_DIR/foreign.out" 2>&1; then
  echo 'stop.sh accepted a per-checkout unit whose effective WorkingDirectory belongs elsewhere' >&2
  exit 1
fi
[[ ! -s "$FAKE_SYSTEMCTL_STOPS" ]] || {
  echo 'stop.sh issued stop before rejecting the foreign dynamic unit' >&2
  exit 1
}

echo 'cgroup ownership checks passed (units owned by another checkout were not stopped)'
