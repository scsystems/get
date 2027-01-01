#!/usr/bin/env bash
# shellcheck disable=SC2016
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
engine="${1:?usage: tests/run-install.sh <a scsystems/core_matrix checkout>}"
sock="${DOCKER_SOCK:-/var/run/docker.sock}"
id="matrix-insttest-$$"
home="/var/lib/docker/volumes/$id/_data"
cleanup() { docker ps -aq --filter "name=^$id-own" | xargs -r docker rm -f; docker volume rm -f "$id" "$id-own" "$id-before"; docker network rm "$id-net"; docker image rm -f "$id-image"; }
trap 'cleanup >/dev/null 2>&1 || true' EXIT
docker build -q -t matrix-insttest-host - >/dev/null <<'D'
FROM alpine:3.21
RUN apk add --no-cache bash coreutils git docker-cli util-linux-misc
D
docker volume create "$id" >/dev/null
docker volume create "$id-before" >/dev/null
host() { docker run --rm -i --hostname newbox -e HOME="$home" -e id="$id" -e MATRIX_TOOL_PREFIX="$id-" -e MATRIX_STORE_NAME="$id-store" -v "$id:$home" -v "$sock:/var/run/docker.sock" matrix-insttest-host bash -c "$1"; }
tar -C "$engine" --exclude=.git -cf - . | host 'mkdir -p /tmp/x "$HOME/.fixture/matrix" && tar -xof - -C "$HOME/.fixture/matrix"'
host 'cat > "$HOME/.fixture/install.sh"' < "$root/install.sh"
host 'cat > "$HOME/.fixture/scenario.sh"' <<'S'
set -uo pipefail
fail() { echo "FAIL: $*"; [ -f /tmp/out ] && tail -n 40 /tmp/out; exit 1; }
step() { echo "ok: $*"; }
cd "$HOME"; f="$HOME/.fixture"; mkdir -p "$f/stubs" core/repos/test
printf '#!/bin/sh\necho "$*" >> %s/systemctl.log\n' "$f" > "$f/stubs/systemctl"; printf '#!/bin/sh\necho base\n' > "$f/stubs/pacman"; printf '#!/bin/sh\nexec "$@"\n' > "$f/stubs/sudo"; printf '#!/bin/sh\necho "$*" >> %s/setfacl.log\n' "$f" > "$f/stubs/setfacl"
chmod +x "$f"/stubs/*; export PATH="$f/stubs:$PATH" USER=me
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=user.email GIT_CONFIG_VALUE_0=t@t GIT_CONFIG_KEY_1=user.name GIT_CONFIG_VALUE_1=t
cd "$f/matrix"
rm graph/nodes/{core_docker,core_docker-secrets,dat-cdr,scs-cdr,cdr}.yml graph/hosts/*
n() { cat > "graph/nodes/$1.yml"; }
printf 'brick: report\nurl: file://%s/core/repos/test/reports.git\n' "$HOME" | n report
printf "brick: command\nrun: sh \$CORE_ROOT/repos/test/matrix/app.sh\ncheck: docker image inspect $id-image\nowns:\n  - {kind: container, name: '^$id-own'}\n  - {kind: volume, name: $id-own}\n  - {kind: volume, name: $id-before}\n  - {kind: network, name: $id-net}\n  - {kind: image, name: $id-image}\n  - {kind: path, name: .config/app}\n" | n app
printf 'brick: signin\nneeds: [app]\nrun: touch "$HOME/.signed-in"\ncheck: test ! -e /tmp/signed-out\n' | n login
printf 'brick: group\nabout: A login\nneeds: [login]\n' | n login-set
git init -q --bare -b main "$HOME/core/repos/test/reports.git"
git clone -q "$HOME/core/repos/test/reports.git" /tmp/seed 2>/dev/null; git -C /tmp/seed commit -q --allow-empty -m start; git -C /tmp/seed push -q origin HEAD:main
seen() { git -C "$HOME/core/repos/test/reports.git" show "main:$(uname -n)/report.json" 2>/dev/null; }
cat > app.sh <<R
set -e
printf 'FROM alpine:3.21\n' | docker build -q -t $id-image -
docker network create $id-net; docker volume create $id-own
docker run --rm -v $id-own:/v $id-image sh -c 'echo session > /v/session'
docker run -d --name $id-own-1 --network $id-net -v $id-own:/v $id-image sleep 600
mkdir -p "\$HOME/.config/app"; echo cfg > "\$HOME/.config/app/c"
R
git init -q -b main; git add -A; git commit -qm one; git clone -q --bare . "$HOME/core/repos/test/up.git"; git remote add origin "$HOME/core/repos/test/up.git"; git fetch -q; git branch -q -u origin/main; cd "$HOME"
printf '# my shell\nalias mine=x\n' > .bashrc; mkdir -p .config/hypr Documents core/repos/mine core/notes/empty; git init -q core/repos/mine/bystander; echo a > .config/hypr/a.conf; echo d > Documents/d
export MATRIX_REPO=test/matrix MATRIX_URL="file://$HOME/core/repos/test/up.git"
line() { cat "$f/install.sh" | bash --posix -s -- "$@" > /tmp/out 2>&1; }
snap() { find . \( -path ./.fixture -o -path "./core/repos/test/*.git" -o -path ./matrix-archive \) -prune -o -type d -print -o -type l -print -o -type f -exec md5sum {} + | LC_ALL=C sort; }
snap > /tmp/before

line --remove || fail "remove with nothing installed"; grep -q 'Nothing to remove' /tmp/out || fail "message when nothing is installed"
line && fail "a machine with no row was installed"; grep -q "newbox has no row" /tmp/out || fail "it did not say the row is missing"; if [ -e .local/bin/jq ] || grep -q matrix .bashrc; then fail "it was given something nobody chose"; fi
typed() { script -qec "cat $f/install.sh | bash --posix" /dev/null > /tmp/out 2>&1 < /dev/null; }
printf 'wants: [login-set, tools]\n' > /tmp/w; git -C "$f/matrix" pull -q; cp /tmp/w "$f/matrix/graph/hosts/newbox.yml"; git -C "$f/matrix" add -A; git -C "$f/matrix" commit -qm row; git -C "$f/matrix" push -q
typed || fail "the install line"; grep -q 'What is' /tmp/out && fail "it asked a question"; [ -e .local/bin/jq ] || fail "the row was not built"; [ -e "$HOME/.config/systemd/user/matrix-sync.timer" ] && fail "it installed something not in the row"
printf 'wants: [login-set, tools, managed]\n' > /tmp/w; git -C "$f/matrix" pull -q; cp /tmp/w "$f/matrix/graph/hosts/newbox.yml"; git -C "$f/matrix" commit -qam more; git -C "$f/matrix" push -q
line || fail "the install line again"; grep -q 'What is newbox for?' /tmp/out && fail "it asked twice"
grep -q '^Done' /tmp/out || fail "not done"; grep -q '^Done' /tmp/out || fail "the script did not run to its last line"; grep -q FAIL /tmp/out && fail "status has a FAIL"
grep -q 'login: already done' /tmp/out || fail "sign-in step"
seen | grep -q '"state": "ok"' && seen | grep '"last"' | grep -q '"cmd":"install".*"rc":0' || fail "the install did not report itself"
touch /tmp/signed-out; line && fail "said yes without the sign-in"; grep -q '^Done' /tmp/out && fail "said Done without the sign-in"; seen | grep -q '"state": "failing"' && seen | grep '"last"' | grep -q '"cmd":"install".*"rc":1.*Not finished' || fail "the missing sign-in was not reported"
rm /tmp/signed-out; line || fail "retry"
step "one piped line asks nothing, refuses a machine with no row, and installs only what its row says"

git -C "$f/matrix" commit -q --allow-empty -m two; git -C "$f/matrix" push -q; sed -i '/my shell/a # my later edit' .bashrc
line || fail "the same line again"; grep -q ' two$' /tmp/out || fail "the second run did not update matrix"; grep -q '^Done' /tmp/out || fail "second run did not finish"
step "the same line upgrades"
sed -i '/# my later edit/d' .bashrc

mkdir -p /etc/systemd/system/docker.socket.d; echo x > /etc/systemd/system/docker.socket.d/user-access.conf
line --remove --all || fail "the remove line"
grep -q 'bystander' /tmp/out && fail "said it kept a repo that is not its own"
snap > /tmp/after; diff /tmp/before /tmp/after || fail "the home folder is not what it was"
for k in "container $id-own-1" "volume $id-own" "network $id-net" "image $id-image"; do docker ${k% *} inspect "${k#* }" >/dev/null 2>&1 && fail "left behind: $k"; done
git -C core/repos/mine/bystander fsck >/dev/null 2>&1 && git -C core/repos/test/up.git rev-parse main >/dev/null 2>&1 || fail "another repo was damaged"
docker volume inspect "$id-before" >/dev/null 2>&1 || fail "removed a volume that was there before the install"
[ -e /etc/systemd/system/docker.socket.d ] && fail "Docker access was not taken back"; grep -q -- '-x u:me' "$f/setfacl.log" || fail "the socket permission was not taken back"
[ ! -e matrix-archive ] || fail "left the archive behind"; grep -q "Nothing is left behind" /tmp/out || fail "did not say so"
seen | grep -q '"state": "removed"' || fail "the removal did not report itself"
step "one line removes it, and with --all the machine is what it was, nothing left behind"

line || fail "install after remove"; grep -q '^Done' /tmp/out || fail "reinstall did not finish"
grep -q 'Put back' /tmp/out && fail "something survived --all"
docker run --rm -v "$id-own:/v" alpine:3.21 sh -c 'echo mine > /v/login'; mkdir -p .config/gh; echo token > .config/gh/hosts.yml
line --remove || fail "a plain remove"; [ "$(cat matrix-archive/gh/hosts.yml)" = token ] && [ ! -e .config/gh ] || fail "the GitHub login was not saved"
a=$(ls matrix-archive/*.tar.gz); [ "$(stat -c %a "$a")" = 600 ] || fail "archive mode"; tar xzOf "$a" "./volumes/$id-own/session" | grep -x session >/dev/null || fail "the archive lacks the session"; tar tzf "$a" | grep 'matrix/runs.jsonl' >/dev/null || fail "the archive lacks the run log"
mv matrix-archive neo-archive; line || fail "install after a plain remove"; [ ! -e neo-archive ] || fail "a backup under the old name was not moved"; grep -q 'Put back from' /tmp/out || fail "nothing was put back"; [ "$(docker run --rm -v "$id-own:/v" alpine:3.21 cat /v/login)" = mine ] && [ "$(cat .config/gh/hosts.yml)" = token ] || fail "the logins did not come back"
step "a plain remove leaves a backup, and the next install has the logins and sessions back"
echo x > core/repos/test/matrix/mine; line --remove || fail "remove with local work"; [ -f core/repos/test/matrix/mine ] || fail "local work was deleted"; grep -q 'not pushed' /tmp/out || fail "kept work was not reported"
line --remove --all || fail "remove the backup too"; [ ! -e matrix-archive ] || fail "--all left the backup"
step "it installs again, and removing never deletes unpushed work"
S
host 'bash "$HOME/.fixture/scenario.sh"' || exit 1
echo "PASS run-install"
