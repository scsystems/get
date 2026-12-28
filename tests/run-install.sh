#!/usr/bin/env bash
# shellcheck disable=SC2016
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
engine="${1:?usage: tests/run-install.sh <a scsystems/neo checkout>}"
sock="${DOCKER_SOCK:-/var/run/docker.sock}"
id="neo-insttest-$$"
home="/var/lib/docker/volumes/$id/_data"
cleanup() { docker ps -aq --filter "name=^$id-own" | xargs -r docker rm -f; docker volume rm -f "$id" "$id-own" "$id-before"; docker network rm "$id-net"; docker image rm -f "$id-image"; }
trap 'cleanup >/dev/null 2>&1' EXIT
docker build -q -t neo-insttest-host - >/dev/null <<'D'
FROM alpine:3.21
RUN apk add --no-cache bash coreutils git docker-cli
D
docker volume create "$id" >/dev/null
docker volume create "$id-before" >/dev/null
host() { docker run --rm -i -e HOME="$home" -e id="$id" -v "$id:$home" -v "$sock:/var/run/docker.sock" neo-insttest-host bash -c "$1"; }
tar -C "$engine" --exclude=.git -cf - . | host 'mkdir -p /tmp/x "$HOME/.fixture/neo" && tar -xof - -C "$HOME/.fixture/neo"'
host 'cat > "$HOME/.fixture/install.sh"' < "$root/install.sh"
host 'cat > "$HOME/.fixture/scenario.sh"' <<'S'
set -uo pipefail
fail() { echo "FAIL: $*"; [ -f /tmp/out ] && tail -n 40 /tmp/out; exit 1; }
step() { echo "ok: $*"; }
cd "$HOME"; f="$HOME/.fixture"; mkdir -p "$f/stubs" core/repos/test
printf '#!/bin/sh\necho "$*" >> %s/systemctl.log\n' "$f" > "$f/stubs/systemctl"; printf '#!/bin/sh\necho base\n' > "$f/stubs/pacman"; printf '#!/bin/sh\nexec "$@"\n' > "$f/stubs/sudo"; printf '#!/bin/sh\necho "$*" >> %s/setfacl.log\n' "$f" > "$f/stubs/setfacl"
chmod +x "$f"/stubs/*; export PATH="$f/stubs:$PATH" USER=me
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=user.email GIT_CONFIG_VALUE_0=t@t GIT_CONFIG_KEY_1=user.name GIT_CONFIG_VALUE_1=t
cd "$f/neo"
echo 'neo_repos: [{org: test, name: neo}]' > settings/repos.yml; echo 'neo_vaults: []' > settings/vaults.yml; : > settings/adopted.tsv
sed -i 's/neo-tool-/neo-insttest-/' settings/neo.yml
cat > settings/commands.yml <<R
neo_commands:
  - name: app
    image: $id-image
    run: "sh {{ playbook_dir }}/app.sh"
R
cat > app.sh <<R
set -e
printf 'FROM alpine:3.21\n' | docker build -q -t $id-image -
docker network create $id-net; docker volume create $id-own
docker run --rm -v $id-own:/v $id-image sh -c 'echo session > /v/session'
docker run -d --name $id-own-1 --network $id-net -v $id-own:/v $id-image sleep 600
mkdir -p "\$HOME/.config/app"; echo cfg > "\$HOME/.config/app/c"
R
printf 'container\t^%s-own\nvolume\t%s-own\nvolume\t%s-before\nnetwork\t%s-net\nimage\t%s-image\npath\t.config/app\n' "$id" "$id" "$id" "$id" "$id" > settings/owns.tsv
echo "file://$HOME/core/repos/test/reports.git" > settings/report.url; git init -q --bare -b main "$HOME/core/repos/test/reports.git"
git clone -q "$HOME/core/repos/test/reports.git" /tmp/seed 2>/dev/null; git -C /tmp/seed commit -q --allow-empty -m start; git -C /tmp/seed push -q origin HEAD:main
seen() { git -C "$HOME/core/repos/test/reports.git" show "main:$(uname -n)/report.json" 2>/dev/null; }
printf 'sign in\ttouch "$HOME/.signed-in"\ttest ! -e /tmp/signed-out\n' > settings/after.tsv
git init -q -b main; git add -A; git commit -qm one; git clone -q --bare . "$HOME/core/repos/test/up.git"; git remote add origin "$HOME/core/repos/test/up.git"; git fetch -q; git branch -q -u origin/main; cd "$HOME"
printf '# my shell\nalias mine=x\n' > .bashrc; mkdir -p .config/hypr Documents core/repos/mine core/notes/empty; git init -q core/repos/mine/bystander; echo a > .config/hypr/a.conf; echo d > Documents/d
export NEO_REPO=test/neo NEO_URL="file://$HOME/core/repos/test/up.git"
line() { cat "$f/install.sh" | bash --posix -s -- "$@" > /tmp/out 2>&1; }
snap() { find . \( -path ./.fixture -o -path "./core/repos/test/*.git" -o -path ./neo-archive \) -prune -o -type d -print -o -type l -print -o -type f -exec md5sum {} + | LC_ALL=C sort; }
snap > /tmp/before

line --remove || fail "remove with nothing installed"; grep -q 'Nothing to remove' /tmp/out || fail "message when nothing is installed"
line || fail "the install line"; grep -q '^Done' /tmp/out || fail "the script did not run to its last line"; grep -q FAIL /tmp/out && fail "status has a FAIL"
grep -q 'sign in: already done' /tmp/out || fail "sign-in step"
seen | grep -q '"state": "ok"' && seen | grep '"last"' | grep -q '"cmd":"install".*"rc":0' || fail "the install did not report itself"
touch /tmp/signed-out; line && fail "said yes without the sign-in"; grep -q '^Done' /tmp/out && fail "said Done without the sign-in"; seen | grep -q '"state": "failing"' && seen | grep '"last"' | grep -q '"cmd":"install".*"rc":1.*Not finished' || fail "the missing sign-in was not reported"
rm /tmp/signed-out; line || fail "retry"
step "one piped line installs everything and runs to the end"

git -C "$f/neo" commit -q --allow-empty -m two; git -C "$f/neo" push -q; sed -i '/my shell/a # my later edit' .bashrc
line || fail "the same line again"; grep -q ' two$' /tmp/out || fail "the second run did not update neo"; grep -q '^Done' /tmp/out || fail "second run did not finish"
step "the same line upgrades"
sed -i '/# my later edit/d' .bashrc

mkdir -p /etc/systemd/system/docker.socket.d; echo x > /etc/systemd/system/docker.socket.d/user-access.conf
line --remove || fail "the remove line"
snap > /tmp/after; diff /tmp/before /tmp/after || fail "the home folder is not what it was"
for k in "container $id-own-1" "volume $id-own" "network $id-net" "image $id-image"; do docker ${k% *} inspect "${k#* }" >/dev/null 2>&1 && fail "left behind: $k"; done
git -C core/repos/mine/bystander fsck >/dev/null 2>&1 && git -C core/repos/test/up.git rev-parse main >/dev/null 2>&1 || fail "another repo was damaged"
docker volume inspect "$id-before" >/dev/null 2>&1 || fail "removed a volume that was there before the install"
[ -e /etc/systemd/system/docker.socket.d ] && fail "Docker access was not taken back"; grep -q -- '-x u:me' "$f/setfacl.log" || fail "the socket permission was not taken back"
a=$(ls neo-archive/*.tar.gz); [ "$(stat -c %a "$a")" = 600 ] || fail "archive mode"; tar xzOf "$a" "./volumes/$id-own/session" | grep -qx session || fail "the archive lacks the session"; tar tzf "$a" | grep -q 'neo/runs.jsonl' || fail "the archive lacks the run log"
seen | grep -q '"state": "removed"' || fail "the removal did not report itself"
step "one line removes it, and the machine is what it was, with the data saved"

line || fail "install after remove"; grep -q '^Done' /tmp/out || fail "reinstall did not finish"
echo x > core/repos/test/neo/mine; line --remove || fail "remove with local work"; [ -f core/repos/test/neo/mine ] || fail "local work was deleted"; grep -q 'not pushed' /tmp/out || fail "kept work was not reported"
step "it installs again, and removing never deletes unpushed work"
S
host 'bash "$HOME/.fixture/scenario.sh"' || exit 1
echo "PASS run-install"
