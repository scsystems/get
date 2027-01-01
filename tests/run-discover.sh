#!/usr/bin/env bash
# shellcheck disable=SC2016
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
sock="${DOCKER_SOCK:-/var/run/docker.sock}"
id="matrix-disctest-$$"
home="/var/lib/docker/volumes/$id/_data"
trap 'docker volume rm -f "$id" >/dev/null 2>&1 || true' EXIT
docker build -q -t matrix-insttest-host - >/dev/null <<'D'
FROM alpine:3.21
RUN apk add --no-cache bash coreutils git docker-cli util-linux-misc
D
docker volume create "$id" >/dev/null
host() { docker run --rm -i --hostname newbox -e HOME="$home" -v "$id:$home" -v "$sock:/var/run/docker.sock" matrix-insttest-host bash -c "$1"; }
host 'mkdir -p "$HOME/.fixture" && cat > "$HOME/.fixture/install.sh"' < "$root/install.sh"
host 'cat > "$HOME/.fixture/scenario.sh"' <<'S'
set -uo pipefail
fail() { echo "FAIL: $*"; [ -f /tmp/out ] && tail -n 40 /tmp/out; exit 1; }
cd "$HOME"; f="$HOME/.fixture"; export USER=me
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=user.email GIT_CONFIG_VALUE_0=t@t GIT_CONFIG_KEY_1=user.name GIT_CONFIG_VALUE_1=t
git init -q --bare -b main "$f/reports.git"; git clone -q "$f/reports.git" /tmp/seed 2>/dev/null; git -C /tmp/seed commit -q --allow-empty -m start; git -C /tmp/seed push -q origin HEAD:main
chmod -R a+rwX "$f/reports.git"
printf '# my shell\n' > .bashrc; mkdir -p Documents; echo d > Documents/d
snap() { find . -path ./.fixture -prune -o -type d -print -o -type f -exec md5sum {} + | LC_ALL=C sort; }
snap > /tmp/before; gh_before=$(docker image inspect core-gh >/dev/null 2>&1 && echo yes || echo no)
export MATRIX_REPORTS_URL="file://$f/reports.git"
bash --posix -s -- --discover < "$f/install.sh" > /tmp/out 2>&1 || fail "the discover line"
grep -q "^hostname	newbox$" /tmp/out || fail "the facts were not shown"
grep -q "^docker_answers	yes$" /tmp/out || fail "Docker was not read"
grep -q 'Nothing was left on this machine' /tmp/out || fail "it did not say it was saved"
saved=$(git -C "$f/reports.git" ls-tree -r --name-only main | grep '^newbox/discovery/.*\.txt$') || fail "nothing was saved"
git -C "$f/reports.git" show "main:$saved" | grep -q "^hostname	newbox$" || fail "what was saved is not what was read"
git -C "$f/reports.git" log -1 --format=%s main | grep -qx 'newbox: discovered' || fail "the save was not logged"
snap > /tmp/after; diff /tmp/before /tmp/after || fail "the home folder is not what it was"
[ "$(docker image inspect core-gh >/dev/null 2>&1 && echo yes || echo no)" = "$gh_before" ] || fail "an image was left or taken"
ls /tmp | grep -q '^tmp\.' && fail "a temporary folder was left"
exit 0
S
host 'bash "$HOME/.fixture/scenario.sh"' || exit 1
echo "PASS run-discover: one line reads the machine, saves and logs what it read, and leaves the machine as it was"
