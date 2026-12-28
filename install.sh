#!/bin/sh
set -eu
repo="${NEO_REPO:-scsystems/neo}"
core_root="${CORE_ROOT:-$HOME/core}"
dir="$core_root/repos/${repo%/*}"
name="${repo#*/}"
runs="$core_root/data/neo/runs.jsonl"
t0=$(date +%s)
gh_config="$HOME/.config/gh"
bin_dir="$HOME/.local/bin"
img=alpine:3.21
step=0
step() { step=$((step+1)); printf '\n[%s/6] %s\n' "$step" "$1"; }
log_install() { mkdir -p "${runs%/*}" && printf '{"time":"%s","host":"%s","cmd":"install","commit":"%s","rc":%s,"seconds":%s,"failed":"%s"}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(hostname)" "$repo" "$1" "$(( $(date +%s) - t0 ))" "$2" >> "$runs"; }
fail() { echo "$1"; log_install 1 "step $step"; exit 1; }

clip() {
  if command -v wl-copy >/dev/null 2>&1; then printf '%s' "$1" | wl-copy
  elif command -v pbcopy >/dev/null 2>&1; then printf '%s' "$1" | pbcopy
  fi
}
browse() {
  if command -v xdg-open >/dev/null 2>&1; then xdg-open "$1" >/dev/null 2>&1 &
  elif command -v open >/dev/null 2>&1; then open "$1"
  fi
}

step "Checking Docker"
command -v docker >/dev/null 2>&1 || fail "Docker is not installed."
if ! docker info >/dev/null 2>&1; then
  [ "$(uname)" = Linux ] || fail "Start Docker Desktop, then run this again."
  echo "Docker needs your sudo password once to let $USER use it."
  sudo mkdir -p /etc/systemd/system/docker.socket.d
  printf '[Socket]\nExecStartPost=/usr/bin/setfacl -m u:%s:rw /run/docker.sock\n' "$USER" | sudo tee /etc/systemd/system/docker.socket.d/user-access.conf >/dev/null
  sudo systemctl daemon-reload
  sudo systemctl enable --now docker.socket >/dev/null 2>&1
  sudo setfacl -m "u:$USER:rw" /run/docker.sock
  docker info >/dev/null 2>&1 || fail "Docker still refuses $USER. Check: systemctl status docker.socket"
fi
echo "Docker: ready"

in_gh() { docker run --rm -v "$gh_config:/gh" -e GH_CONFIG_DIR=/gh "$@"; }
mkdir -p "$gh_config" "$dir" "$bin_dir"

step "Signing in to GitHub"
if in_gh "$img" sh -c 'apk add -q github-cli >/dev/null && gh auth status -h github.com >/dev/null 2>&1'; then
  echo "GitHub: already signed in"
else
  c=$(docker run -d -v "$gh_config:/gh" -e GH_CONFIG_DIR=/gh "$img" sh -c 'apk add -q github-cli >/dev/null && gh auth login -h github.com -p https -w --skip-ssh-key')
  code=
  while [ -z "$code" ] && [ "$(docker inspect -f '{{.State.Running}}' "$c")" = true ]; do
    sleep 1
    code=$(docker logs "$c" 2>&1 | grep -oE '[A-Z0-9]{4}-[A-Z0-9]{4}' | head -1 || true)
  done
  [ -n "$code" ] || { out=$(docker logs "$c" 2>&1 | tail -3); docker rm -f "$c" >/dev/null; fail "GitHub sign-in did not start: $out"; }
  clip "$code"
  browse https://github.com/login/device
  echo "GitHub sign-in: your code $code is on the clipboard. In the page that opened, paste it and approve, including scsystems."
  [ "$(docker wait "$c")" = 0 ] || { out=$(docker logs "$c" 2>&1 | tail -3); docker rm -f "$c" >/dev/null; fail "GitHub sign-in did not finish: $out"; }
  docker rm -f "$c" >/dev/null
  echo "GitHub: signed in"
fi
in_gh "$img" chown -R "$(id -u):$(id -g)" /gh

step "Downloading $repo"
if [ -d "$dir/$name/.git" ]; then
  echo "$name: already in $dir/$name"
else
  mkdir -p "$dir"
  in_gh -v "$dir:/out" -e HOST_UID="$(id -u):$(id -g)" "$img" sh -c "
    set -e
    apk add -q git github-cli >/dev/null
    gh auth setup-git -h github.com
    git clone -q https://github.com/$repo.git /out/$name
    chown -R \"\$HOST_UID\" /out/$name /gh
  " || fail "Could not download $repo. Check that your GitHub account can read it."
fi

step "Adding gh and git sign-in"
docker build -q -t core-gh - >/dev/null <<'DOCKERFILE'
FROM alpine:3.21
RUN apk add --no-cache github-cli git
DOCKERFILE
cat > "$bin_dir/gh" <<WRAPPER
#!/bin/sh
t=
[ -t 0 ] && t=-t
exec docker run --rm -i \$t -u "\$(id -u):\$(id -g)" -e HOME=/tmp -e GH_CONFIG_DIR=/gh -v "$gh_config:/gh" -v "\$PWD:\$PWD" -w "\$PWD" core-gh gh "\$@"
WRAPPER
chmod +x "$bin_dir/gh"
git config --global credential.https://github.com.helper "!$bin_dir/gh auth git-credential"

step "Building every node ($name/bin/neo up)"
CORE_ROOT="$core_root" "$dir/$name/bin/neo" up || fail "$name/bin/neo up failed; $name/bin/neo stats names the failing task"

step "Interactive steps ($name/bin/neo after)"
CORE_ROOT="$core_root" "$dir/$name/bin/neo" after || true

log_install 0 ""
echo
CORE_ROOT="$core_root" "$dir/$name/bin/neo" status || true
echo "Done. Open a new terminal. Check any time: $dir/$name/bin/neo status"
