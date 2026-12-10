#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
WEB_DIR="$ROOT/hoodik/web"
NETGATE_DIR="$ROOT/cloudmix-netgate"
CLIENT_DIR="$ROOT/hoodik-client"
SLICE=app.slice
MIN_AVAILABLE_KB=$((2 * 1024 * 1024))
CPU_QUOTA=150%
MEMORY_HIGH=1G
MEMORY_MAX=1536M
MEMORY_SWAP_MAX=0
TASKS_MAX=64
NODE_OPTIONS=--max-old-space-size=768
STEP_TIMEOUT=30m
WEB_TARGET_TIMEOUT=10m
TIMEOUT_GRACE=20s
USAGE='Usage: scripts/test.sh [--help|--preflight|--web-unit <test-file>... [--name-pattern <regex>]|--web-type-check]'

fail() {
  printf 'test: %s\n' "$*" >&2
  exit 1
}

check_mem_available() {
  local available_kb
  available_kb="$(awk '/^MemAvailable:/ {print $2; exit}' /proc/meminfo)"
  [[ "$available_kb" =~ ^[0-9]+$ ]] || fail 'cannot read MemAvailable from /proc/meminfo'
  if (( available_kb < MIN_AVAILABLE_KB )); then
    printf 'test: build/tests need at least 2 GiB MemAvailable; found %s kB. Stop local services or free memory, then retry.\n' \
      "$available_kb" >&2
    exit 1
  fi
}

check_scope_limits() {
  local cgroup_rel cgroup_dir cpu_quota cpu_period
  cgroup_rel="$(awk -F: '$1 == "0" {print $3; exit}' /proc/self/cgroup)"
  [[ -n "$cgroup_rel" && "$cgroup_rel" == *'.scope' ]] || fail 'test is not running inside a cgroup v2 systemd scope'
  cgroup_dir="/sys/fs/cgroup$cgroup_rel"
  [[ -d "$cgroup_dir" ]] || fail "cannot inspect cgroup scope at $cgroup_dir"
  [[ "$(cat "$cgroup_dir/memory.high" 2>/dev/null || true)" == 1073741824 ]] || fail 'scope MemoryHigh=1G was not applied'
  [[ "$(cat "$cgroup_dir/memory.max" 2>/dev/null || true)" == 1610612736 ]] || fail 'scope MemoryMax=1536M was not applied'
  [[ "$(cat "$cgroup_dir/memory.swap.max" 2>/dev/null || true)" == 0 ]] || fail 'scope MemorySwapMax=0 was not applied'
  [[ "$(cat "$cgroup_dir/pids.max" 2>/dev/null || true)" == "$TASKS_MAX" ]] || fail "scope TasksMax=$TASKS_MAX was not applied"
  read -r cpu_quota cpu_period < "$cgroup_dir/cpu.max" || fail 'cannot read scope cpu.max'
  [[ "$cpu_quota" =~ ^[0-9]+$ && "$cpu_period" =~ ^[0-9]+$ ]] || fail 'scope CPUQuota is unlimited or invalid'
  (( cpu_quota * 2 == cpu_period * 3 )) || fail 'scope CPUQuota is not exactly 150%'
  [[ "${CUDA_VISIBLE_DEVICES+x}" == x && -z "$CUDA_VISIBLE_DEVICES" ]] || fail 'CUDA devices are not hidden in the test scope'
  [[ "${HIP_VISIBLE_DEVICES+x}" == x && -z "$HIP_VISIBLE_DEVICES" ]] || fail 'HIP devices are not hidden in the test scope'
  [[ "${ROCR_VISIBLE_DEVICES+x}" == x && -z "$ROCR_VISIBLE_DEVICES" ]] || fail 'ROCR devices are not hidden in the test scope'
  [[ "${GPU_DEVICE_ORDINAL+x}" == x && -z "$GPU_DEVICE_ORDINAL" ]] || fail 'GPU device ordinal is not hidden in the test scope'
}

scope_args() {
  SCOPE_ARGS=(
    --user --scope
    --slice="$SLICE"
    --property="CPUQuota=$CPU_QUOTA"
    --property="MemoryHigh=$MEMORY_HIGH"
    --property="MemoryMax=$MEMORY_MAX"
    --property="MemorySwapMax=$MEMORY_SWAP_MAX"
    --property="TasksMax=$TASKS_MAX"
    --setenv="HOME=$HOME"
    --setenv="PATH=$PATH"
    --setenv="NODE_OPTIONS=$NODE_OPTIONS"
    --setenv=CARGO_BUILD_JOBS=1
    --setenv=GOMAXPROCS=1
    --setenv=GOTOOLCHAIN=local
    --setenv=GOPROXY=off
    --setenv=CUDA_VISIBLE_DEVICES=
    --setenv=HIP_VISIBLE_DEVICES=
    --setenv=ROCR_VISIBLE_DEVICES=
    --setenv=GPU_DEVICE_ORDINAL=
  )
  if [[ "${CLOUDMIX_DEVICE_POLICY_CLOSED:-false}" == true ]]; then
    SCOPE_ARGS+=(--property=DevicePolicy=closed)
  fi
}

run_scope() {
  local command_status=0
  systemd-run "${SCOPE_ARGS[@]}" -- "$@" || command_status=$?
  return "$command_status"
}

verify_scope_support() {
  command -v systemd-run >/dev/null 2>&1 || fail 'systemd-run is missing; cannot run bounded tests'
  command -v systemctl >/dev/null 2>&1 || fail 'systemctl is missing; cannot run bounded tests'
  systemctl --user show-environment >/dev/null 2>&1 || fail 'systemd user manager is unavailable; refusing unbounded tests'
  [[ "$(stat -fc '%T' /sys/fs/cgroup 2>/dev/null || true)" == cgroup2fs ]] || fail 'cgroup v2 is unavailable; refusing unbounded tests'
  local controllers
  controllers="$(cat /sys/fs/cgroup/cgroup.controllers 2>/dev/null || true)"
  [[ " $controllers " == *' cpu '* && " $controllers " == *' memory '* && " $controllers " == *' pids '* ]] || \
    fail 'cgroup v2 cpu, memory, or pids controllers are unavailable; refusing unbounded tests'

  # First prove the resource caps. DevicePolicy is optional on user managers;
  # if systemd rejects it, retry the same bounded scope without that property.
  CLOUDMIX_DEVICE_POLICY_CLOSED=true
  scope_args
  if run_scope "$SCRIPT_DIR/test.sh" --verify-scope; then
    return 0
  fi
  printf 'test: DevicePolicy=closed is unavailable for this user scope; GPU visibility will still be disabled by environment.\n' >&2
  CLOUDMIX_DEVICE_POLICY_CLOSED=false
  scope_args
  run_scope "$SCRIPT_DIR/test.sh" --verify-scope || fail 'cannot create and verify the bounded systemd test scope; refusing unbounded tests'
}

run_checks() {
  local go_version go_major go_minor
  for tool in bash node yarn go flutter timeout; do
    command -v "$tool" >/dev/null 2>&1 || fail "required tool '$tool' is missing; install prerequisites manually and retry"
  done

  [[ -f "$WEB_DIR/package.json" ]] || fail "Web project not found: $WEB_DIR/package.json"
  [[ -f "$NETGATE_DIR/go.mod" ]] || fail "Netgate project not found: $NETGATE_DIR/go.mod"
  [[ -f "$CLIENT_DIR/pubspec.yaml" ]] || fail "Flutter client not found: $CLIENT_DIR/pubspec.yaml"
  [[ -f "$CLIENT_DIR/.dart_tool/package_config.json" ]] || fail 'Flutter dependencies are missing; run ./install.sh and retry'
  [[ -f "$ROOT/hoodik/web/node_modules/transfer/transfer_bg.wasm" ]] || fail 'Web transfer WASM is missing; run ./install.sh and retry'
  [[ -f "$ROOT/hoodik/editor/dist/index.js" ]] || fail 'Web editor bundle is missing; run ./install.sh and retry'
  [[ -x "$WEB_DIR/node_modules/.bin/vitest" ]] || fail 'Web dependencies are missing (vitest not found); install dependencies manually and retry'
  [[ -x "$WEB_DIR/node_modules/.bin/vue-tsc" ]] || fail 'Web dependencies are missing (vue-tsc not found); install dependencies manually and retry'
  [[ -x "$WEB_DIR/node_modules/.bin/vite" ]] || fail 'Web dependencies are missing (vite not found); install dependencies manually and retry'

  node -e 'const [major] = process.versions.node.split(".").map(Number); process.exit(major >= 22 ? 0 : 1)' \
    || fail 'Node.js 22 or newer is required by the Web project'

  go_version="$(GOTOOLCHAIN=local go env GOVERSION 2>/dev/null)" || fail 'cannot determine the installed Go version'
  if [[ "$go_version" =~ ^go([0-9]+)\.([0-9]+) ]]; then
    go_major="${BASH_REMATCH[1]}"
    go_minor="${BASH_REMATCH[2]}"
    (( go_major > 1 || (go_major == 1 && go_minor >= 24) )) || fail "Go 1.24 or newer is required by Netgate; found $go_version"
  else
    fail "cannot parse installed Go version: $go_version"
  fi

  run_step() {
    local label="$1" directory="$2"
    shift 2
    printf '\n== %s ==\n' "$label"
    if ! (cd -- "$directory" && timeout --signal=INT --kill-after="$TIMEOUT_GRACE" "$STEP_TIMEOUT" "$@"); then
      fail "step failed or timed out: $label (limit $STEP_TIMEOUT)"
    fi
  }

  run_step 'Web unit tests' "$WEB_DIR" yarn test:unit --maxWorkers=1
  run_step 'Web type check' "$WEB_DIR" yarn type-check
  run_step 'Web production build' "$WEB_DIR" yarn build
  run_step 'Netgate Go tests (offline dependency resolution)' "$NETGATE_DIR" go test -p 1 ./...
  run_step 'Netgate Go vet (offline dependency resolution)' "$NETGATE_DIR" go vet -p 1 ./...
  run_step 'Flutter client analysis (resolved dependencies)' "$CLIENT_DIR" flutter analyze --no-pub
  run_step 'Flutter client tests (single worker, resolved dependencies)' "$CLIENT_DIR" flutter test --no-pub --concurrency=1
  printf '\nAll configured E2EE checks passed.\n'
}

validate_web_test_targets() {
  WEB_TEST_TARGETS=()
  WEB_TEST_PATTERN=''
  while (($# > 0)); do
    if [[ "$1" == --name-pattern ]]; then
      shift
      (($# > 0)) || fail '--name-pattern requires a non-empty expression'
      [[ -n "$1" ]] || fail '--name-pattern requires a non-empty expression'
      [[ "$#" -eq 1 ]] || fail '--name-pattern must be the final option'
      WEB_TEST_PATTERN="$1"
      shift
      continue
    fi

    target="$1"
    [[ "$target" != *'..'* ]] || fail 'Web test paths may not contain parent-directory components'
    case "$target" in
      tests/*|services/*) ;;
      *) fail "Web test path must be under tests/ or services/: $target" ;;
    esac
    [[ "$target" =~ \.(test|spec)\.ts$ ]] || fail "Web test path must end in .test.ts or .spec.ts: $target"
    [[ -f "$WEB_DIR/$target" && ! -L "$WEB_DIR/$target" ]] || fail "Web test file not found or symlinked: $target"
    WEB_TEST_TARGETS+=("$target")
    shift
  done
  ((${#WEB_TEST_TARGETS[@]} > 0)) || fail 'at least one Web test file is required'
}

check_web_test_prerequisites() {
  for tool in node yarn timeout; do
    command -v "$tool" >/dev/null 2>&1 || fail "required tool '$tool' is missing"
  done
  [[ -f "$WEB_DIR/package.json" ]] || fail "Web project not found: $WEB_DIR/package.json"
  [[ -x "$WEB_DIR/node_modules/.bin/vitest" ]] || fail 'Web dependencies are missing (vitest not found)'
  node -e 'const [major] = process.versions.node.split(".").map(Number); process.exit(major >= 22 ? 0 : 1)' \
    || fail 'Node.js 22 or newer is required by the Web project'
}

check_web_type_prerequisites() {
  for tool in node yarn timeout; do
    command -v "$tool" >/dev/null 2>&1 || fail "required tool '$tool' is missing"
  done
  [[ -f "$WEB_DIR/package.json" ]] || fail "Web project not found: $WEB_DIR/package.json"
  [[ -x "$WEB_DIR/node_modules/.bin/vue-tsc" ]] || fail 'Web dependencies are missing (vue-tsc not found)'
  node -e 'const [major] = process.versions.node.split(".").map(Number); process.exit(major >= 22 ? 0 : 1)' \
    || fail 'Node.js 22 or newer is required by the Web project'
}

mode="${1:-}"
case "$mode" in
  --help|-h)
    [[ "$#" -eq 1 ]] || fail "$USAGE"
    printf '%s\n' "$USAGE" 'Runs the full Web/Go/Flutter suite in a verified cgroup v2 scope, with a 30-minute cap per check step.' 'The --web-unit mode runs selected Web test files in the same scope with a 10-minute cap; --name-pattern optionally filters test names.'
    printf '%s\n' 'The --web-type-check mode runs only the Web type check in the same scope with a 30-minute cap.'
    exit 0
    ;;
  --verify-scope)
    [[ "$#" -eq 1 ]] || fail "$USAGE"
    check_scope_limits
    exit 0
    ;;
  --run-limited)
    [[ "$#" -eq 1 ]] || fail "$USAGE"
    check_scope_limits
    run_checks
    exit 0
    ;;
  --preflight)
    [[ "$#" -eq 1 ]] || fail "$USAGE"
    verify_scope_support
    printf 'Bounded test scope verified. MemAvailable threshold is still checked before build/tests.\n'
    exit 0
    ;;
  --web-unit)
    [[ "$#" -ge 2 ]] || fail "$USAGE"
    shift
    validate_web_test_targets "$@"
    check_mem_available
    check_web_test_prerequisites
    verify_scope_support
    scope_args
    WEB_TEST_ARGS=("${WEB_TEST_TARGETS[@]}")
    if [[ -n "$WEB_TEST_PATTERN" ]]; then
      WEB_TEST_ARGS+=(--testNamePattern "$WEB_TEST_PATTERN")
    fi
    run_scope timeout --signal=INT --kill-after="$TIMEOUT_GRACE" "$WEB_TARGET_TIMEOUT" \
      yarn --cwd "$WEB_DIR" test:unit --maxWorkers=1 "${WEB_TEST_ARGS[@]}" \
      || fail "bounded targeted Web unit tests failed or timed out (limit $WEB_TARGET_TIMEOUT)"
    exit 0
    ;;
  --web-type-check)
    [[ "$#" -eq 1 ]] || fail "$USAGE"
    check_mem_available
    check_web_type_prerequisites
    verify_scope_support
    scope_args
    run_scope timeout --signal=INT --kill-after="$TIMEOUT_GRACE" "$STEP_TIMEOUT" \
      yarn --cwd "$WEB_DIR" type-check \
      || fail "bounded Web type check failed or timed out (limit $STEP_TIMEOUT)"
    exit 0
    ;;
  '')
    [[ "$#" -eq 0 ]] || fail "$USAGE"
    ;;
  *) fail "$USAGE" ;;
esac

check_mem_available
verify_scope_support
scope_args
run_scope "$SCRIPT_DIR/test.sh" --run-limited || fail 'bounded test scope failed; see the error above'
