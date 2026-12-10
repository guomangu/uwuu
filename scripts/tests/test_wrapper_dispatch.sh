#!/usr/bin/env bash
set -Eeuo pipefail

if [[ "${FAKE_DISPATCH_CHILD_EXIT:-}" == 37 ]]; then exit 37; fi

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/scripts/test.sh"
TESTS_DIR="$ROOT/scripts/tests"
TIMEOUT_BIN="$(command -v timeout)"
TEMP_DIR="$(mktemp -d)"
SYMLINK="$TESTS_DIR/.wrapper-dispatch-symlink-$$.sh"
FLUTTER_TEST_SYMLINK="$ROOT/hoodik-client/test/.wrapper-dispatch-symlink-$$.dart"
trap 'rm -f -- "$SYMLINK" "$FLUTTER_TEST_SYMLINK"; rm -rf -- "$TEMP_DIR"' EXIT

fail() {
  printf 'wrapper-dispatch: %s\n' "$*" >&2
  exit 1
}

assert_rejected() {
  local label="$1"; shift
  if "$TIMEOUT_BIN" 15s "$SCRIPT" "$@" >"$TEMP_DIR/output" 2>&1; then
    fail "$label unexpectedly succeeded"
  fi
}

"$TIMEOUT_BIN" 15s "$SCRIPT" --help >"$TEMP_DIR/help"
grep -Fq -- '--script-unit <path>' "$TEMP_DIR/help" || fail 'help does not document --script-unit'
grep -Fq -- '--flutter-test-file <path>' "$TEMP_DIR/help" || fail 'help does not document --flutter-test-file'
grep -Fq -- '--rust-test <auth|storage|shares> [filter]' "$TEMP_DIR/help" || fail 'help does not document --rust-test'

assert_rejected 'traversal path' --script-unit scripts/tests/../test.sh
grep -Fq 'script unit path must be a .sh file under scripts/tests/' "$TEMP_DIR/output" || fail 'traversal rejection message missing'

ln -s -- test_wrapper_dispatch.sh "$SYMLINK"
assert_rejected 'symlink path' --script-unit "scripts/tests/$(basename -- "$SYMLINK")"
grep -Fq 'script unit must be a regular non-symlink file' "$TEMP_DIR/output" || fail 'symlink rejection message missing'
rm -f -- "$SYMLINK"

assert_rejected 'unknown mode' --unknown-mode
grep -Fq 'Usage: scripts/test.sh' "$TEMP_DIR/output" || fail 'unknown-mode usage message missing'
assert_rejected 'missing script-unit argument' --script-unit
grep -Fq 'Usage: scripts/test.sh' "$TEMP_DIR/output" || fail 'missing-argument usage message missing'
assert_rejected 'extra script-unit argument' --script-unit scripts/tests/test_wrapper_dispatch.sh scripts/tests/test_wrapper_dispatch.sh
grep -Fq 'Usage: scripts/test.sh' "$TEMP_DIR/output" || fail 'extra-argument usage message missing'

assert_rejected 'Flutter traversal path' --flutter-test-file hoodik-client/test/../pubspec.yaml
grep -Fq 'Flutter test path must be a .dart file under hoodik-client/test/' "$TEMP_DIR/output" || \
  fail 'Flutter traversal rejection message missing'
assert_rejected 'missing Flutter test-file argument' --flutter-test-file
grep -Fq 'Usage: scripts/test.sh' "$TEMP_DIR/output" || fail 'missing Flutter argument usage message missing'
assert_rejected 'extra Flutter test-file argument' --flutter-test-file \
  hoodik-client/test/tools/invariants_test.dart hoodik-client/test/tools/invariants_test.dart
grep -Fq 'Usage: scripts/test.sh' "$TEMP_DIR/output" || fail 'extra Flutter argument usage message missing'
ln -s -- tools/invariants_test.dart "$FLUTTER_TEST_SYMLINK"
assert_rejected 'Flutter symlink path' --flutter-test-file \
  "hoodik-client/test/$(basename -- "$FLUTTER_TEST_SYMLINK")"
grep -Fq 'Flutter test must be a regular non-symlink file' "$TEMP_DIR/output" || \
  fail 'Flutter symlink rejection message missing'
rm -f -- "$FLUTTER_TEST_SYMLINK"

assert_rejected 'unknown Rust package' --rust-test hoodik
grep -Fq 'Rust test package must be one of: auth, storage, shares' "$TEMP_DIR/output" || \
  fail 'unknown Rust package rejection message missing'
assert_rejected 'missing Rust package' --rust-test
grep -Fq 'Usage: scripts/test.sh' "$TEMP_DIR/output" || fail 'missing Rust package usage message missing'
assert_rejected 'extra Rust argument' --rust-test storage one two
grep -Fq 'Usage: scripts/test.sh' "$TEMP_DIR/output" || fail 'extra Rust argument usage message missing'
assert_rejected 'Rust option injection as filter' --rust-test storage --offline
grep -Fq 'Rust test filter must be a single non-option argument' "$TEMP_DIR/output" || \
  fail 'Rust filter option rejection message missing'

# Simulate failure to create even the verification scope; this checks fail-closed
# error propagation without creating a nested cgroup.
mkdir -p "$TEMP_DIR/bin"
cat >"$TEMP_DIR/bin/systemctl" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
cat >"$TEMP_DIR/bin/systemd-run" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' failed >>"$FAKE_SYSTEMD_RUN_LOG"
exit 73
MOCK
chmod +x "$TEMP_DIR/bin/systemctl" "$TEMP_DIR/bin/systemd-run"
: >"$TEMP_DIR/systemd-run.log"
if PATH="$TEMP_DIR/bin:$PATH" FAKE_SYSTEMD_RUN_LOG="$TEMP_DIR/systemd-run.log" \
  timeout 15s "$SCRIPT" --script-unit scripts/tests/test_wrapper_dispatch.sh >"$TEMP_DIR/output" 2>&1; then
  fail 'script-unit succeeded after fake systemd-run failures'
fi
grep -Fq 'cannot create and verify the bounded systemd test scope; refusing unbounded tests' "$TEMP_DIR/output" || \
  fail 'bounded-scope failure was not propagated'
[[ "$(wc -l <"$TEMP_DIR/systemd-run.log")" -eq 2 ]] || fail 'expected exactly two bounded scope creation attempts'

# Exercise a real internal dispatch from this already bounded test scope.
if FAKE_DISPATCH_CHILD_EXIT=37 "$TIMEOUT_BIN" 15s "$SCRIPT" --run-scoped --script-unit \
  scripts/tests/test_wrapper_dispatch.sh >"$TEMP_DIR/output" 2>&1; then
  fail 'script-unit succeeded after its child returned 37'
fi
grep -Fq 'script unit failed or timed out: scripts/tests/test_wrapper_dispatch.sh (limit 10m)' "$TEMP_DIR/output" || \
  fail 'script-unit child failure was not propagated'

# A fake timeout returns the standard timeout status immediately, without sleeping.
mkdir -p "$TEMP_DIR/fake-timeout/bin"
cat >"$TEMP_DIR/fake-timeout/bin/timeout" <<'MOCK'
#!/usr/bin/env bash
exit 124
MOCK
chmod +x "$TEMP_DIR/fake-timeout/bin/timeout"
if PATH="$TEMP_DIR/fake-timeout/bin:$PATH" "$TIMEOUT_BIN" 15s "$SCRIPT" --run-scoped --script-unit \
  scripts/tests/test_wrapper_dispatch.sh >"$TEMP_DIR/output" 2>&1; then
  fail 'script-unit succeeded after the fake timeout expired'
fi
grep -Fq 'script unit failed or timed out: scripts/tests/test_wrapper_dispatch.sh (limit 10m)' "$TEMP_DIR/output" || \
  fail 'script-unit timeout was not propagated'

# Use fake Cargo to verify Rust dispatch and child failure without starting
# Cargo or compiling anything.
mkdir -p "$TEMP_DIR/fake-cargo/bin"
cat >"$TEMP_DIR/fake-cargo/bin/cargo" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$FAKE_CARGO_ARGS"
exit "${FAKE_CARGO_EXIT:-0}"
MOCK
chmod +x "$TEMP_DIR/fake-cargo/bin/cargo"
if PATH="$TEMP_DIR/fake-cargo/bin:$PATH" FAKE_CARGO_ARGS="$TEMP_DIR/cargo.args" \
  "$TIMEOUT_BIN" 15s "$SCRIPT" --run-scoped --rust-test auth negative_user_quota \
  >"$TEMP_DIR/output" 2>&1; then
  :
else
  fail 'auth Rust package dispatch was rejected'
fi
grep -Fxq -- 'auth' "$TEMP_DIR/cargo.args" || fail 'Rust dispatch omitted the auth package'
grep -Fxq -- 'negative_user_quota' "$TEMP_DIR/cargo.args" || \
  fail 'Rust dispatch omitted the auth quota test filter'

if PATH="$TEMP_DIR/fake-cargo/bin:$PATH" FAKE_CARGO_ARGS="$TEMP_DIR/cargo.args" FAKE_CARGO_EXIT=37 \
  "$TIMEOUT_BIN" 15s "$SCRIPT" --run-scoped --rust-test storage quota_filter \
  >"$TEMP_DIR/output" 2>&1; then
  fail 'Rust dispatch succeeded after fake cargo returned 37'
fi
grep -Fq 'Rust tests failed or timed out: package storage (limit 30m)' "$TEMP_DIR/output" || \
  fail 'Rust child failure was not propagated'
grep -Fxq -- '--offline' "$TEMP_DIR/cargo.args" || fail 'Rust dispatch omitted Cargo offline mode'
grep -Fxq -- '--jobs=1' "$TEMP_DIR/cargo.args" || fail 'Rust dispatch omitted single-job limit'
grep -Fxq -- 'quota_filter' "$TEMP_DIR/cargo.args" || fail 'Rust dispatch omitted the optional test filter'

printf 'wrapper dispatch checks passed (script, Flutter and Rust arguments; symlinks; child failure and timeout propagation)\n'
