#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
t=$(mktemp -d); trap 'rm -r "$t"' EXIT
fail() { echo "FAIL: $*"; cat "$t/out"; exit 1; }
sed '$d' install.sh > "$t/lib.sh"
cat > "$t/run.sh" <<'S'
. "$1/lib.sh"
gh_config=$1/g saved_gh=$1/s clone_parent=$1/p bin_dir=$1/b core_root=$1/c url=https://github.com/a/b
clip() { :; }; browse() { echo "browser $1"; }; sleep() { :; }; in_gh() { return 1; }
fail() { echo "stopped: $1"; exit 1; }
docker() {
  case "$1" in
    build) cat >/dev/null ;;
    run) echo x >> "$gh_config/runs"; echo id ;;
    inspect) echo false ;;
    logs) if [ "$(wc -l < "$gh_config/runs")" -gt "$bad" ]; then echo "code: AB12-CD34"; else echo "request_failed"; fi ;;
    wait) echo 0 ;;
  esac
}
github_sign_in
S
bad=2 sh "$t/run.sh" "$t" > "$t/out" 2>&1 || fail "two refusals stopped the install"
[ "$(grep -c 'trying again' "$t/out")" = 2 ] || fail "retries"; grep -q 'AB12-CD34' "$t/out" || fail "no code"; [ "$(grep -c '^browser' "$t/out")" = 1 ] || fail "browser"
rm "$t/g/runs"
bad=99 sh "$t/run.sh" "$t" > "$t/out" 2>&1 && fail "never gave up"
grep -q 'after 5 tries.*' "$t/out" && grep -q 'request_failed' "$t/out" || fail "did not say why"
echo "PASS run-github-retry: a refused start is tried again, and after five it stops and says why"
