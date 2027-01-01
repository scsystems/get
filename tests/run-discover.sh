#!/usr/bin/env bash
# shellcheck disable=SC2016
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
id="matrix-disctest-$$"
home="/var/lib/docker/volumes/$id/_data"
trap 'docker volume rm -f "$id" >/dev/null 2>&1 || true' EXIT
docker build -q -t matrix-disctest-host - >/dev/null <<'D'
FROM alpine:3.21
RUN apk add --no-cache bash coreutils curl python3
D
docker volume create "$id" >/dev/null
host() { docker run --rm -i --hostname newbox -e HOME="$home" -v "$id:$home" matrix-disctest-host bash -c "$1"; }
host 'mkdir -p "$HOME/.fixture" && cat > "$HOME/.fixture/install.sh"' < "$root/install.sh"
host 'cat > "$HOME/.fixture/endpoint.py"' <<'P'
import http.server
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        ok = self.path == "/d"
        if ok:
            open("/tmp/posted", "wb").write(body)
            open("/tmp/posted.type", "w").write(self.headers["Content-Type"])
        self.send_response(200 if ok else 400); self.end_headers()
        self.wfile.write(b"Saved as newbox/discovery/20270101T120000Z-0a1b2c3d.txt\n" if ok else b"Not saved: too few facts\n")
    def log_message(self, *a): pass
http.server.HTTPServer(("127.0.0.1", 8099), H).serve_forever()
P
host 'cat > "$HOME/.fixture/scenario.sh"' <<'S'
set -uo pipefail
fail() { echo "FAIL: $*"; [ -f /tmp/out ] && tail -n 40 /tmp/out; exit 1; }
cd "$HOME"; f="$HOME/.fixture"; export USER=me
command -v docker >/dev/null 2>&1 && fail "this machine must have no Docker"
command -v git >/dev/null 2>&1 && fail "this machine must have no git"
python3 "$f/endpoint.py" & server=$!; trap 'kill $server 2>/dev/null' EXIT
for _ in 1 2 3 4 5 6 7 8 9 10; do curl -s -o /dev/null http://127.0.0.1:8099/ && break; sleep 0.3; done
printf '# my shell\n' > .bashrc; mkdir -p Documents; echo d > Documents/d
snap() { find . -path ./.fixture -prune -o -type d -print -o -type f -exec md5sum {} + | LC_ALL=C sort; }
snap > /tmp/before
export MATRIX_DISCOVER_URL=http://127.0.0.1:8099/d
bash --posix -s -- --discover < "$f/install.sh" > /tmp/out 2>&1 || fail "the discover line"
grep -q "^hostname	newbox$" /tmp/out || fail "the facts were not shown"
grep -q "^docker_answers	no$" /tmp/out || fail "Docker was not read as absent"
grep -qx 'Saved as newbox/discovery/20270101T120000Z-0a1b2c3d.txt Nothing was left on this machine.' /tmp/out || fail "it did not say where it was saved"
sed -n '/^time	/,/^managed_already	/p' /tmp/out | cmp -s - /tmp/posted || fail "what was posted is not what was shown"
grep -qx 'text/plain' /tmp/posted.type || fail "the post was not plain text"
snap > /tmp/after; diff /tmp/before /tmp/after || fail "the home folder is not what it was"
ls /tmp | grep -q '^tmp\.' && fail "a temporary folder was left"
MATRIX_DISCOVER_URL=http://127.0.0.1:8099/refuses bash --posix -s -- --discover < "$f/install.sh" > /tmp/out 2>&1 && fail "a refused save must fail"
grep -q '^Not saved: http://127.0.0.1:8099/refuses answered 400 Not saved: too few facts' /tmp/out || fail "a refused save did not say why"
MATRIX_DISCOVER_URL=http://127.0.0.1:1/d bash --posix -s -- --discover < "$f/install.sh" > /tmp/out 2>&1 && fail "an unreachable endpoint must fail"
grep -q '^Not saved: http://127.0.0.1:1/d answered 000 ' /tmp/out || fail "an unreachable endpoint did not say so"
grep -q "^hostname	newbox$" /tmp/out || fail "the facts were not shown when the save failed"
snap > /tmp/after; diff /tmp/before /tmp/after || fail "the home folder changed after a failed save"
ls /tmp | grep -q '^tmp\.' && fail "a temporary folder was left after a failed save"
exit 0
S
host 'bash "$HOME/.fixture/scenario.sh"' || exit 1
echo "PASS run-discover: on a machine with no Docker and no git, one line reads it, posts exactly what it showed, says why when the save is refused, and leaves the machine as it was"
