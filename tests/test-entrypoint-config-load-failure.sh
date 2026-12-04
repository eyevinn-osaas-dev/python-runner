#!/usr/bin/env bash
# Behavioural tests for the CONFIG_SVC load block in scripts/docker-entrypoint.sh.
# The real block is extracted from the entrypoint and run under `set -e` with
# stub `osc`, `curl` and `timeout` on PATH.

ENTRYPOINT="scripts/docker-entrypoint.sh"
PASS=0
FAIL=0
pass() { echo "PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1"; FAIL=$((FAIL + 1)); }

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir "$sandbox/bin"

awk '/^# Load environment variables from config service if configured/{f=1} /^# Install Python dependencies/{f=0} f' "$ENTRYPOINT" > "$sandbox/block.sh"
# The entrypoint calls the CLI by absolute path; point it at the stub.
sed -i "s#/usr/local/bin/osc#$sandbox/bin/osc#g" "$sandbox/block.sh"
grep -q "$sandbox/bin/osc" "$sandbox/block.sh" || { echo "FAIL: CLI call not found in config block"; exit 1; }
if [ ! -s "$sandbox/block.sh" ]; then
  fail "could not extract config block from entrypoint"
  exit 1
fi

cat > "$sandbox/bin/curl" <<'STUB'
#!/bin/bash
exit 22
STUB
# timeout stub: STUB_MODE=timeout simulates exit 124, otherwise run the command
cat > "$sandbox/bin/timeout" <<'STUB'
#!/bin/bash
if [ "$STUB_MODE" = "timeout" ]; then exit 124; fi
shift
exec "$@"
STUB
cat > "$sandbox/bin/osc" <<'STUB'
#!/bin/bash
case "$STUB_MODE" in
  fail) echo "boom 401 unauthorized" >&2; exit 2 ;;
  empty) exit 0 ;;
  garbled) echo "npm notice something"; echo "export my-key=1"; exit 0 ;;
  stderr_only) echo "npm warn noise" >&2; exit 0 ;;
  ok) echo "export FOO=bar"; echo "export BAZ=qux"; exit 0 ;;
  leak_fail) echo "export DB_PASS='S3CR3T-canary'"; echo "boom 401 unauthorized" >&2; exit 2 ;;
  leak_invalid_key) echo "export MY-KEY='S3CR3T-canary'"; exit 0 ;;
  token_stderr)
    echo "auth failed for ${OSC_ACCESS_TOKEN} with ghp_abcdefghijklmnopqrstuvwxyz0123456789 and eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.c2lnbmF0dXJl" >&2
    exit 2 ;;
  sigterm) echo "x" >&2; kill -TERM $$ ;;
  npmsigterm) echo "npm error signal SIGTERM" >&2; exit 1 ;;
  leak_hint) echo "export X='expired 401'"; echo "boom" >&2; exit 2 ;;
esac
STUB
chmod +x "$sandbox/bin/"*

run_block() {
  # $1 = mode; remaining args are env assignments
  local mode=$1; shift
  env -i PATH="$sandbox/bin:/usr/bin:/bin" STUB_MODE="$mode" "$@" \
    bash -c 'set -e; '"$(cat "$sandbox/block.sh")"'; echo "REACHED_PIP FOO=${FOO:-}"' 2>"$sandbox/stderr" >"$sandbox/stdout"
  echo $?
}

ENVV=(OSC_ACCESS_TOKEN=tok CONFIG_SVC=store OSAAS_CLI_VERSION=4.35.0)

# Failure paths: non-zero exit and never reach the next phase
rc=$(run_block timeout "${ENVV[@]}")
if [ "$rc" = "124" ] && ! grep -q REACHED_PIP "$sandbox/stdout" && grep -q '\[CONFIG\] ERROR' "$sandbox/stderr"; then pass "timeout exits 124 before pip install"; else fail "timeout (rc=$rc)"; fi

rc=$(run_block fail "${ENVV[@]}")
if [ "$rc" = "2" ] && ! grep -q REACHED_PIP "$sandbox/stdout" && grep -q '\[CONFIG\] ERROR' "$sandbox/stderr" && grep -q refresh-app-config "$sandbox/stderr"; then pass "non-zero exit propagates and prints refresh hint"; else fail "non-zero exit (rc=$rc)"; fi

rc=$(run_block garbled "${ENVV[@]}")
if [ "$rc" != "0" ] && ! grep -q REACHED_PIP "$sandbox/stdout" && grep -q '\[CONFIG\] ERROR' "$sandbox/stderr"; then pass "non-empty output with no valid exports exits non-zero"; else fail "garbled output (rc=$rc)"; fi

# Passing paths
rc=$(run_block empty "${ENVV[@]}")
if [ "$rc" = "0" ] && grep -q "REACHED_PIP" "$sandbox/stdout" && grep -q "has no parameters" "$sandbox/stdout"; then pass "empty store logs and continues"; else fail "empty store (rc=$rc)"; fi

rc=$(run_block stderr_only "${ENVV[@]}")
if [ "$rc" = "0" ] && grep -q "REACHED_PIP" "$sandbox/stdout"; then pass "stderr noise with empty stdout still continues"; else fail "stderr only (rc=$rc)"; fi

rc=$(run_block ok "${ENVV[@]}")
if [ "$rc" = "0" ] && grep -q "REACHED_PIP FOO=bar" "$sandbox/stdout" && grep -q "Loaded 2 environment variable" "$sandbox/stdout" && ! grep -q qux "$sandbox/stdout" "$sandbox/stderr"; then pass "valid exports are evaluated and values are not logged"; else fail "success path (rc=$rc)"; fi

# Secret-redaction paths: decrypted stdout must never reach either stream
rc=$(run_block leak_fail "${ENVV[@]}")
if [ "$rc" = "2" ] && grep -q 'Failed to load config (exit 2)' "$sandbox/stderr" && grep -q refresh-app-config "$sandbox/stderr" && ! grep -q 'S3CR3T-canary' "$sandbox/stdout" "$sandbox/stderr"; then pass "failure with secret on stdout does not log it"; else fail "leak_fail (rc=$rc)"; fi

rc=$(run_block leak_invalid_key "${ENVV[@]}")
if [ "$rc" != "0" ] && ! grep -q REACHED_PIP "$sandbox/stdout" && grep -q 'no valid export lines' "$sandbox/stderr" && grep -q 'MY-KEY' "$sandbox/stderr" && ! grep -q 'S3CR3T-canary' "$sandbox/stdout" "$sandbox/stderr"; then pass "invalid key name logged without its value"; else fail "leak_invalid_key (rc=$rc)"; fi

rc=$(run_block token_stderr OSC_ACCESS_TOKEN=osc-literal-token-9f3a CONFIG_SVC=store OSAAS_CLI_VERSION=4.35.0)
if [ "$rc" = "2" ] && grep -q '\[REDACTED\]' "$sandbox/stderr" && ! grep -qE 'osc-literal-token-9f3a|ghp_abcdefghijklmnopqrstuvwxyz0123456789|eyJhbGciOiJIUzI1NiJ9' "$sandbox/stdout" "$sandbox/stderr"; then pass "tokens in stderr are redacted"; else fail "token_stderr (rc=$rc)"; fi

rc=$(run_block leak_hint "${ENVV[@]}")
if [ "$rc" = "2" ] && ! grep -q refresh-app-config "$sandbox/stderr" && ! grep -q 'expired 401' "$sandbox/stdout" "$sandbox/stderr"; then pass "stdout no longer drives the refresh hint"; else fail "leak_hint (rc=$rc)"; fi

# A CLI killed by SIGTERM at the timeout is the timeout case: same message, same failed state
for mode in sigterm npmsigterm; do
  rc=$(run_block "$mode" "${ENVV[@]}")
  if [ "$rc" = "124" ] && ! grep -q REACHED_PIP "$sandbox/stdout" && grep -q 'Timed out loading config' "$sandbox/stderr"; then pass "$mode: timeout reason, non-zero exit before pip install"; else fail "$mode (rc=$rc)"; fi
done

# The CLI comes from the image: no npx and no @latest in the entrypoint or any Dockerfile
if grep -n 'npx\|@latest' "$ENTRYPOINT" Dockerfile* | grep -v '^[^:]*:[0-9]*:[[:space:]]*#' | grep -q .; then
  fail "npx or @latest still referenced in entrypoint/Dockerfile"
else
  pass "no npx and no @latest in entrypoint/Dockerfile"
fi
for df in Dockerfile*; do
  grep -q 'npm install --global --prefix /usr/local.*"@osaas/cli@${OSAAS_CLI_VERSION}"' "$df" && pass "$df installs the CLI from OSAAS_CLI_VERSION" || fail "$df does not install the CLI from OSAAS_CLI_VERSION"
  df_path=$(sed -n 's#.*test -x \(/[^ ]*\).*#\1#p' "$df" | head -1)
  ep_path=$(grep -o '/[^ ]*/bin/osc ' "$ENTRYPOINT" | head -1 | tr -d ' ')
  [ -n "$df_path" ] && [ "$df_path" = "$ep_path" ] && pass "$df test -x path matches entrypoint osc path ($df_path)" || fail "$df test -x path ($df_path) != entrypoint osc path ($ep_path)"
  [ "$(grep -c '^ENV OSAAS_CLI_VERSION=' "$df")" = "1" ] && pass "$df pins the version once" || fail "$df must pin the version exactly once"
  # the install RUN (continuation lines joined) must remove the npm cache in the same layer
  install_run=$(awk '{ if (sub(/\\$/, "")) { buf = buf $0 } else { print buf $0; buf = "" } }' "$df" | grep 'npm install --global' | head -1)
  if echo "$install_run" | grep -q 'npm cache clean --force' && echo "$install_run" | grep -q 'rm -rf /root/.npm'; then pass "$df removes the npm cache in the install layer"; else fail "$df install RUN has no npm cache cleanup"; fi
done

rc=$(run_block fail OSC_ACCESS_TOKEN=tok)
if [ "$rc" = "0" ] && grep -q "REACHED_PIP" "$sandbox/stdout"; then pass "no CONFIG_SVC: block skipped"; else fail "no CONFIG_SVC (rc=$rc)"; fi

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
