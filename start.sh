#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'USAGE'
Usage:
  ./start.sh [--media]          Start the safe local development services
  ./start.sh local [--media]    Start the safe local development services
  ./start.sh quadlet            Start only with an explicit mock-only Quadlet profile; otherwise refuses
  ./start.sh test               Run the local validation suite
  ./start.sh status             Show local service status
  ./start.sh logs               Follow service logs
  ./start.sh stop               Stop the managed services

Builds and tests require at least 2 GiB of MemAvailable. Local services use
e2ee-cloudmix-local.slice; builds and tests use a transient app.slice scope.
Both apply CPUQuota=150%, MemoryHigh=1G, MemoryMax=1536M, MemorySwapMax=0 and
TasksMax=64. Cargo, Vitest and Go use one job/worker; Node is limited to a 768
MiB heap. GPU visibility is disabled; device access is closed when the systemd
manager supports it. No unbounded fallback is used when the required cgroup
limits cannot be applied.
USAGE
}

command="local"
if (($# > 0)) && [[ "$1" != --media ]]; then
  command="$1"
  shift
fi

case "$command" in
  -h|--help|help)
    (($# == 0)) || { usage >&2; exit 2; }
    usage
    exit 0
    ;;
  local)
    for argument in "$@"; do
      [[ "$argument" == --media ]] || { usage >&2; exit 2; }
    done
    exec "$SCRIPT_DIR/scripts/start.sh" local "$@"
    ;;
  quadlet)
    (($# == 0)) || { usage >&2; exit 2; }
    exec "$SCRIPT_DIR/scripts/start.sh" quadlet
    ;;
  test)
    (($# == 0)) || { usage >&2; exit 2; }
    exec "$SCRIPT_DIR/scripts/test.sh"
    ;;
  status|logs)
    (($# == 0)) || { usage >&2; exit 2; }
    exec "$SCRIPT_DIR/scripts/start.sh" "$command"
    ;;
  stop)
    (($# == 0)) || { usage >&2; exit 2; }
    exec "$SCRIPT_DIR/scripts/stop.sh"
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac
