#!/usr/bin/env bash
# Offline regression test for scripts/live_compute_bench.sh compile-failure handling (#50).
set -euo pipefail
cd "$(dirname "$0")"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/ssh" <<'STUB'
#!/usr/bin/env bash
set -eu
port=""
while [[ $# -gt 0 ]]; do
  if [[ "$1" == "-p" ]]; then port="$2"; shift; fi
  shift
done
cat >/dev/null
printf '%s\n' "$port" >> "$BENCH_TEST_LOG"
if [[ -n "${BENCH_FAIL_PORT:-}" && "$port" == "$BENCH_FAIL_PORT" ]]; then
  exit 2
fi
STUB
chmod +x "$tmp/ssh"

cat > "$tmp/bash-env" <<'HOOK'
trap 'case "$BASH_COMMAND" in run_tier\ *) printf "REACHED_TIER\n"; exit 0;; esac' DEBUG
HOOK

run_case() {
  PATH="$tmp:$PATH" BASH_ENV="$tmp/bash-env" BENCH_TEST_LOG="$tmp/ssh.log" \
    BENCH_FAIL_PORT="$1" bash live_compute_bench.sh
}

if run_case 2292 > "$tmp/fail.out" 2>&1; then
  echo "FAIL: expected non-zero exit when vm2 compile fails" >&2
  cat "$tmp/fail.out" >&2
  exit 1
fi
grep -Fq 'guest compile failed in vm2 (exit 2)' "$tmp/fail.out"
if grep -Fq 'REACHED_TIER' "$tmp/fail.out"; then
  echo "FAIL: benchmark tier ran despite failed guest compile" >&2
  exit 1
fi
[[ "$(sort "$tmp/ssh.log")" == $'2291\n2292\n2293\n2294' ]]

: > "$tmp/ssh.log"
run_case "" > "$tmp/ok.out" 2>&1
grep -Fq 'REACHED_TIER' "$tmp/ok.out"
[[ "$(sort "$tmp/ssh.log")" == $'2291\n2292\n2293\n2294' ]]

echo "PASS: live_compute_bench.sh stops on guest compile failure and proceeds when all succeed"
