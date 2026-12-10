#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
WEB_DIR="$ROOT/hoodik/web"
NETGATE_DIR="$ROOT/cloudmix-netgate"
CLIENT_DIR="$ROOT/hoodik-client"
LOCAL_FLUTTER="$ROOT/.tools/flutter/bin/flutter"
SLICE=app.slice
MIN_AVAILABLE_KB=$((3 * 1024 * 1024))
CPU_QUOTA=150%
MEMORY_HIGH=1792M
MEMORY_MAX=2G
MEMORY_SWAP_MAX=0
TASKS_MAX=64
# Keep Node below the 2 GiB cgroup while leaving enough heap for the growing
# Vue/TypeScript graph and production bundle. The cgroup remains the hard cap.
NODE_OPTIONS=--max-old-space-size=1280
STEP_TIMEOUT=30m
WEB_TARGET_TIMEOUT=10m
FLUTTER_TARGET_TIMEOUT=10m
SCRIPT_UNIT_TIMEOUT=10m
RUST_TEST_TIMEOUT=30m
TIMEOUT_GRACE=20s
USAGE='Usage: scripts/test.sh [--help|--preflight|--web-unit <test-file>... [--name-pattern <regex>]|--script-unit <path>|--flutter-test-file <path>|--rust-test <auth|storage|shares> [filter]|--web-type-check|--web-build|--web-build-unminified|--go-test|--go-vet|--flutter-analyze|--flutter-test]'

fail() {
  printf 'test: %s\n' "$*" >&2
  exit 1
}

check_mem_available() {
  local available_kb
  available_kb="$(awk '/^MemAvailable:/ {print $2; exit}' /proc/meminfo)"
  [[ "$available_kb" =~ ^[0-9]+$ ]] || fail 'cannot read MemAvailable from /proc/meminfo'
  if (( available_kb < MIN_AVAILABLE_KB )); then
    printf 'test: build/tests need at least 3 GiB MemAvailable; found %s kB. Stop local services or free memory, then retry.\n' \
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
  [[ "$(cat "$cgroup_dir/memory.high" 2>/dev/null || true)" == 1879048192 ]] || fail 'scope MemoryHigh=1792M was not applied'
  [[ "$(cat "$cgroup_dir/memory.max" 2>/dev/null || true)" == 2147483648 ]] || fail 'scope MemoryMax=2G was not applied'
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
  local scope_path="$PATH"
  if [[ -x "$LOCAL_FLUTTER" ]]; then scope_path="$(dirname -- "$LOCAL_FLUTTER"):$PATH"; fi
  SCOPE_ARGS=(
    --user --scope
    --slice="$SLICE"
    --property="CPUQuota=$CPU_QUOTA"
    --property="MemoryHigh=$MEMORY_HIGH"
    --property="MemoryMax=$MEMORY_MAX"
    --property="MemorySwapMax=$MEMORY_SWAP_MAX"
    --property="TasksMax=$TASKS_MAX"
    --setenv="HOME=$HOME"
    --setenv="PATH=$scope_path"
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
  if [[ "${HOODIK_VITE_CHUNK_TIMING:-}" == 1 ]]; then
    SCOPE_ARGS+=(--setenv=HOODIK_VITE_CHUNK_TIMING=1)
  fi
  if [[ "${CLOUDMIX_DEVICE_POLICY_CLOSED:-false}" == true ]]; then
    SCOPE_ARGS+=(--property=DevicePolicy=closed)
  fi
}

select_flutter() {
  local version_output version_line
  if [[ -x "$LOCAL_FLUTTER" ]]; then
    FLUTTER_BIN="$LOCAL_FLUTTER"
  else
    FLUTTER_BIN="$(command -v flutter 2>/dev/null)" || fail 'Flutter is missing; install prerequisites manually and retry'
  fi
  version_output="$("$FLUTTER_BIN" --version 2>/dev/null)" || fail 'cannot run the selected Flutter binary'
  version_line="${version_output%%$'\n'*}"
  if [[ "$version_line" =~ ^Flutter[[:space:]]+([^[:space:]]+) ]]; then
    FLUTTER_VERSION="${BASH_REMATCH[1]}"
  else
    fail 'cannot parse the selected Flutter version'
  fi
  printf 'Flutter selected: %s (version %s)\n' "$FLUTTER_BIN" "$FLUTTER_VERSION"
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
  for tool in bash node yarn go cargo timeout; do
    command -v "$tool" >/dev/null 2>&1 || fail "required tool '$tool' is missing; install prerequisites manually and retry"
  done
  select_flutter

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

  run_step 'Web unit tests' "$WEB_DIR" yarn test:unit --maxWorkers=1
  run_step 'Web type check' "$WEB_DIR" yarn type-check
  run_step 'Web production build' "$WEB_DIR" yarn build
  run_step 'Hoodik auth Rust tests' "$ROOT/hoodik" cargo test --offline --jobs=1 --locked --package auth --lib
  run_step 'Hoodik storage Rust tests' "$ROOT/hoodik" cargo test --offline --jobs=1 --locked --package storage --lib
  run_step 'Hoodik shared-file Rust tests' "$ROOT/hoodik" cargo test --offline --jobs=1 --locked --package shares --lib
  run_step 'Netgate Go tests (offline dependency resolution)' "$NETGATE_DIR" go test -p 1 ./...
  run_step 'Netgate Go vet (offline dependency resolution)' "$NETGATE_DIR" go vet -p 1 ./...
  run_step 'Flutter client analysis (warnings/errors fail; info diagnostics remain visible)' "$CLIENT_DIR" flutter analyze --no-pub --no-fatal-infos
  run_step 'Flutter client tests (single worker, resolved dependencies)' "$CLIENT_DIR" flutter test --no-pub --concurrency=1
  printf '\nAll configured E2EE checks passed.\n'
}

run_step() {
  local label="$1" directory="$2" started ended status=0
  shift 2
  started="$(date +%s)"
  printf '\n== %s ==\n' "$label"
  (cd -- "$directory" && timeout --signal=INT --kill-after="$TIMEOUT_GRACE" "$STEP_TIMEOUT" "$@") || status=$?
  ended="$(date +%s)"
  printf 'Elapsed: %ss\n' "$((ended - started))"
  (( status == 0 )) || fail "step failed or timed out: $label (limit $STEP_TIMEOUT)"
}

check_go_prerequisites() {
  local go_version go_major go_minor
  for tool in go timeout; do command -v "$tool" >/dev/null 2>&1 || fail "required tool '$tool' is missing"; done
  [[ -f "$NETGATE_DIR/go.mod" ]] || fail "Netgate project not found: $NETGATE_DIR/go.mod"
  go_version="$(GOTOOLCHAIN=local go env GOVERSION 2>/dev/null)" || fail 'cannot determine the installed Go version'
  if [[ "$go_version" =~ ^go([0-9]+)\.([0-9]+) ]]; then
    go_major="${BASH_REMATCH[1]}"; go_minor="${BASH_REMATCH[2]}"
    (( go_major > 1 || (go_major == 1 && go_minor >= 24) )) || fail "Go 1.24 or newer is required by Netgate; found $go_version"
  else fail "cannot parse installed Go version: $go_version"; fi
}

check_flutter_prerequisites() {
  for tool in timeout; do command -v "$tool" >/dev/null 2>&1 || fail "required tool '$tool' is missing"; done
  select_flutter
  [[ -f "$CLIENT_DIR/pubspec.yaml" ]] || fail "Flutter client not found: $CLIENT_DIR/pubspec.yaml"
  [[ -f "$CLIENT_DIR/.dart_tool/package_config.json" ]] || fail 'Flutter dependencies are missing; run ./install.sh and retry'
}

check_web_build_prerequisites() {
  for tool in node yarn timeout; do command -v "$tool" >/dev/null 2>&1 || fail "required tool '$tool' is missing"; done
  [[ -f "$WEB_DIR/package.json" ]] || fail "Web project not found: $WEB_DIR/package.json"
  [[ -x "$WEB_DIR/node_modules/.bin/vite" ]] || fail 'Web dependencies are missing (vite not found); install dependencies manually and retry'
  [[ -f "$ROOT/hoodik/web/node_modules/transfer/transfer_bg.wasm" ]] || fail 'Web transfer WASM is missing; run ./install.sh and retry'
  [[ -f "$ROOT/hoodik/editor/dist/index.js" ]] || fail 'Web editor bundle is missing; run ./install.sh and retry'
  node -e 'const [major] = process.versions.node.split(".").map(Number); process.exit(major >= 22 ? 0 : 1)' \
    || fail 'Node.js 22 or newer is required by the Web project'
}

run_isolated_mode() {
  local mode="$1"
  if [[ "$mode" == --flutter-analyze || "$mode" == --flutter-test ]]; then select_flutter; fi
  case "$mode" in
    --web-build) run_step 'Web production build' "$WEB_DIR" yarn build ;;
    --web-build-unminified) run_step 'Web diagnostic build (minification disabled; not production validation)' "$WEB_DIR" yarn build --minify false ;;
    --go-test) run_step 'Netgate Go tests (offline dependency resolution)' "$NETGATE_DIR" go test -p 1 ./... ;;
    --go-vet) run_step 'Netgate Go vet (offline dependency resolution)' "$NETGATE_DIR" go vet -p 1 ./... ;;
    --flutter-analyze) run_step 'Flutter client analysis (warnings/errors fail; info diagnostics remain visible)' "$CLIENT_DIR" "$FLUTTER_BIN" analyze --no-pub --no-fatal-infos ;;
    --flutter-test) run_step 'Flutter client tests (single worker, resolved dependencies)' "$CLIENT_DIR" "$FLUTTER_BIN" test --no-pub --concurrency=1 ;;
    *) fail "unknown isolated mode: $mode" ;;
  esac
}

check_isolated_prerequisites() {
  case "$1" in
    --web-build|--web-build-unminified) check_web_build_prerequisites ;;
    --go-test|--go-vet) check_go_prerequisites ;;
    --flutter-analyze|--flutter-test) check_flutter_prerequisites ;;
    *) fail "unknown isolated mode: $1" ;;
  esac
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

validate_script_unit_target() {
  local target="$1" test_dir resolved
  [[ "$target" == scripts/tests/*.sh && "$target" != *'..'* ]] || \
    fail 'script unit path must be a .sh file under scripts/tests/'
  test_dir="$ROOT/scripts/tests"
  [[ -d "$test_dir" && ! -L "$test_dir" ]] || fail 'scripts/tests must be a regular directory'
  [[ -f "$ROOT/$target" && ! -L "$ROOT/$target" ]] || fail "script unit must be a regular non-symlink file: $target"
  command -v realpath >/dev/null 2>&1 || fail 'required tool realpath is missing'
  resolved="$(realpath -e -- "$ROOT/$target")" || fail "cannot resolve script unit path: $target"
  test_dir="$(realpath -e -- "$test_dir")" || fail 'cannot resolve scripts/tests directory'
  [[ "$resolved" == "$test_dir/"* && "$resolved" == *.sh ]] || fail 'script unit resolves outside scripts/tests/ or is not a .sh file'
  SCRIPT_UNIT_TARGET="$resolved"
}

validate_flutter_test_file() {
  local target="$1" test_dir resolved
  [[ "$target" == hoodik-client/test/*.dart && "$target" != *'..'* ]] || \
    fail 'Flutter test path must be a .dart file under hoodik-client/test/'
  test_dir="$CLIENT_DIR/test"
  [[ -d "$test_dir" && ! -L "$test_dir" ]] || fail 'hoodik-client/test must be a regular directory'
  [[ -f "$ROOT/$target" && ! -L "$ROOT/$target" ]] || fail "Flutter test must be a regular non-symlink file: $target"
  command -v realpath >/dev/null 2>&1 || fail 'required tool realpath is missing'
  resolved="$(realpath -e -- "$ROOT/$target")" || fail "cannot resolve Flutter test path: $target"
  test_dir="$(realpath -e -- "$test_dir")" || fail 'cannot resolve hoodik-client/test directory'
  [[ "$resolved" == "$test_dir/"* && "$resolved" == *.dart ]] || \
    fail 'Flutter test resolves outside hoodik-client/test/ or is not a .dart file'
  FLUTTER_TEST_TARGET="$resolved"
}

validate_rust_test_args() {
  local package="$1" filter="${2:-}"
  case "$package" in
    auth|storage|shares) ;;
    *) fail "Rust test package must be one of: auth, storage, shares (got '$package')" ;;
  esac
  [[ -z "$filter" || ( "$filter" != -* && "$filter" != *$'\n'* ) ]] || \
    fail 'Rust test filter must be a single non-option argument'
  [[ -f "$ROOT/hoodik/Cargo.toml" && -f "$ROOT/hoodik/$package/Cargo.toml" ]] || \
    fail "Rust workspace package is missing: $package"
  RUST_TEST_PACKAGE="$package"
  RUST_TEST_FILTER="$filter"
}

mode="${1:-}"
case "$mode" in
  --help|-h)
    [[ "$#" -eq 1 ]] || fail "$USAGE"
    printf '%s\n' "$USAGE" 'Runs the full Web/Rust/Go/Flutter suite in a verified cgroup v2 scope, with a 30-minute cap per check step.' 'The --web-unit mode runs selected Web test files in the same scope with a 10-minute cap; --name-pattern optionally filters test names.'
    printf '%s\n' 'The --script-unit mode runs one regular, non-symlink .sh file under scripts/tests/ via bash in the same bounded scope with a 10-minute cap.'
    printf '%s\n' 'The --flutter-test-file mode runs one regular, non-symlink .dart file under hoodik-client/test in the same bounded scope with a 10-minute cap.'
    printf '%s\n' 'The --rust-test mode runs only the auth, storage or shares Cargo package offline with one job and a 30-minute cap; an optional test-name filter is accepted.'
    printf '%s\n' 'The --web-type-check, --web-build, --go-test, --go-vet, --flutter-analyze and --flutter-test modes each run one step in the same bounded scope with a 30-minute cap.'
    printf '%s\n' 'The --web-build-unminified diagnostic runs Vite with --minify false under the same guards and timeout; it does not validate the production build.'
    exit 0
    ;;
  --verify-scope)
    [[ "$#" -eq 1 ]] || fail "$USAGE"
    check_scope_limits
    exit 0
    ;;
  --run-scoped)
    [[ "$#" -ge 2 && "$#" -le 4 ]] || fail "$USAGE"
    check_mem_available
    check_scope_limits
    case "$2" in
      --full) [[ "$#" -eq 2 ]] || fail "$USAGE"; run_checks ;;
      --script-unit)
        [[ "$#" -eq 3 ]] || fail "$USAGE"
        validate_script_unit_target "$3"
        printf '\n== Script unit: %s ==\n' "$3"
        started="$(date +%s)"
        status=0
        (cd -- "$ROOT" && timeout --signal=INT --kill-after="$TIMEOUT_GRACE" "$SCRIPT_UNIT_TIMEOUT" bash "$SCRIPT_UNIT_TARGET") || status=$?
        ended="$(date +%s)"
        printf 'Elapsed: %ss\n' "$((ended - started))"
        (( status == 0 )) || fail "script unit failed or timed out: $3 (limit $SCRIPT_UNIT_TIMEOUT)"
        ;;
      --flutter-test-file)
        [[ "$#" -eq 3 ]] || fail "$USAGE"
        validate_flutter_test_file "$3"
        select_flutter
        printf '\n== Flutter test file: %s ==\n' "$3"
        started="$(date +%s)"
        status=0
        (cd -- "$CLIENT_DIR" && timeout --signal=INT --kill-after="$TIMEOUT_GRACE" "$FLUTTER_TARGET_TIMEOUT" \
          "$FLUTTER_BIN" test --no-pub --concurrency=1 "$FLUTTER_TEST_TARGET") || status=$?
        ended="$(date +%s)"
        printf 'Elapsed: %ss\n' "$((ended - started))"
        (( status == 0 )) || fail "Flutter test file failed or timed out: $3 (limit $FLUTTER_TARGET_TIMEOUT)"
        ;;
      --rust-test)
        [[ "$#" -eq 3 || "$#" -eq 4 ]] || fail "$USAGE"
        [[ "$#" -eq 3 || -n "$4" ]] || fail 'Rust test filter must not be empty'
        validate_rust_test_args "$3" "${4:-}"
        RUST_TEST_ARGS=()
        [[ -z "$RUST_TEST_FILTER" ]] || RUST_TEST_ARGS+=("$RUST_TEST_FILTER")
        printf '\n== Rust tests: %s%s ==\n' "$RUST_TEST_PACKAGE" \
          "${RUST_TEST_FILTER:+ (filter: $RUST_TEST_FILTER)}"
        started="$(date +%s)"
        status=0
        (cd -- "$ROOT/hoodik" && timeout --signal=INT --kill-after="$TIMEOUT_GRACE" "$RUST_TEST_TIMEOUT" \
          cargo test --offline --jobs=1 --package "$RUST_TEST_PACKAGE" "${RUST_TEST_ARGS[@]}") || status=$?
        ended="$(date +%s)"
        printf 'Elapsed: %ss\n' "$((ended - started))"
        (( status == 0 )) || fail "Rust tests failed or timed out: package $RUST_TEST_PACKAGE (limit $RUST_TEST_TIMEOUT)"
        ;;
      *) [[ "$#" -eq 2 ]] || fail "$USAGE"; run_isolated_mode "$2" ;;
    esac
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
    started="$(date +%s)"
    status=0
    run_scope timeout --signal=INT --kill-after="$TIMEOUT_GRACE" "$WEB_TARGET_TIMEOUT" \
      yarn --cwd "$WEB_DIR" test:unit --maxWorkers=1 "${WEB_TEST_ARGS[@]}" || status=$?
    ended="$(date +%s)"
    printf 'Elapsed: %ss\n' "$((ended - started))"
    (( status == 0 )) || fail "bounded targeted Web unit tests failed or timed out (limit $WEB_TARGET_TIMEOUT)"
    exit 0
    ;;
  --web-type-check)
    [[ "$#" -eq 1 ]] || fail "$USAGE"
    check_mem_available
    check_web_type_prerequisites
    verify_scope_support
    scope_args
    started="$(date +%s)"
    status=0
    run_scope timeout --signal=INT --kill-after="$TIMEOUT_GRACE" "$STEP_TIMEOUT" \
      yarn --cwd "$WEB_DIR" type-check || status=$?
    ended="$(date +%s)"
    printf 'Elapsed: %ss\n' "$((ended - started))"
    (( status == 0 )) || fail "bounded Web type check failed or timed out (limit $STEP_TIMEOUT)"
    exit 0
    ;;
  --script-unit)
    [[ "$#" -eq 2 ]] || fail "$USAGE"
    validate_script_unit_target "$2"
    check_mem_available
    command -v bash >/dev/null 2>&1 || fail 'required tool bash is missing'
    command -v timeout >/dev/null 2>&1 || fail 'required tool timeout is missing'
    verify_scope_support
    scope_args
    run_scope "$SCRIPT_DIR/test.sh" --run-scoped --script-unit "$2" || fail "bounded script unit failed: $2"
    exit 0
    ;;
  --flutter-test-file)
    [[ "$#" -eq 2 ]] || fail "$USAGE"
    validate_flutter_test_file "$2"
    check_mem_available
    check_flutter_prerequisites
    verify_scope_support
    scope_args
    run_scope "$SCRIPT_DIR/test.sh" --run-scoped --flutter-test-file "$2" || fail "bounded Flutter test file failed: $2"
    exit 0
    ;;
  --rust-test)
    [[ "$#" -eq 2 || "$#" -eq 3 ]] || fail "$USAGE"
    [[ "$#" -eq 2 || -n "$3" ]] || fail 'Rust test filter must not be empty'
    validate_rust_test_args "$2" "${3:-}"
    check_mem_available
    command -v cargo >/dev/null 2>&1 || fail 'required tool cargo is missing'
    verify_scope_support
    scope_args
    RUST_TEST_SCOPE_ARGS=(--run-scoped --rust-test "$2")
    [[ "$#" -eq 2 ]] || RUST_TEST_SCOPE_ARGS+=("$3")
    run_scope "$SCRIPT_DIR/test.sh" "${RUST_TEST_SCOPE_ARGS[@]}" || \
      fail "bounded Rust tests failed: package $2 (limit $RUST_TEST_TIMEOUT)"
    exit 0
    ;;
  --web-build|--web-build-unminified|--go-test|--go-vet|--flutter-analyze|--flutter-test)
    [[ "$#" -eq 1 ]] || fail "$USAGE"
    check_mem_available
    check_isolated_prerequisites "$mode"
    verify_scope_support
    scope_args
    run_scope "$SCRIPT_DIR/test.sh" --run-scoped "$mode" || fail "bounded $mode failed; see the error above"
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
run_scope "$SCRIPT_DIR/test.sh" --run-scoped --full || fail 'bounded test scope failed; see the error above'
