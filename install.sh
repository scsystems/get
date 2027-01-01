#!/bin/sh
# shellcheck disable=SC2016,SC1003
set -eu

step() { step=$((step+1)); printf '\n[%s/%s] %s\n' "$step" "$steps" "$1"; }
log_line() { mkdir -p "${runs%/*}" && printf '{"time":"%s","host":"%s","cmd":"%s","repo":"%s","rc":%s,"seconds":%s,"failed":"%s","changed":"","by":"install","user":"%s"}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(uname -n)" "$action" "$repo" "$1" "$(( $(date +%s) - t0 ))" "$(printf '%s' "$2" | tr -d '"\\' | tr '\n\t' '  ' | cut -c1-300)" "$(id -un)" >> "$runs"; }
fail() { printf '\n%s\n' "$1"; log_line 1 "step $step: $1"; if [ -x "$clone/bin/matrix" ]; then engine report || true; fi; exit 1; }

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

in_gh() { docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -e GH_CONFIG_DIR=/gh -v "$gh_config:/gh" -v "$core_root:$core_root" core-gh "$@"; }
engine() { MATRIX_BY=install CORE_ROOT="$core_root" "$clone/bin/matrix" "$@" < /dev/null; }

docker_access() {
  command -v docker >/dev/null 2>&1 || fail "Docker is not installed."
  if ! docker info >/dev/null 2>&1; then
    [ "$(uname)" = Linux ] || fail "Start Docker Desktop, then run this again."
    echo "Docker needs your sudo password once to let $USER use it."
    sudo mkdir -p "${access%/*}"
    printf '[Socket]\nExecStartPost=/usr/bin/setfacl -m u:%s:rw /run/docker.sock\n' "$USER" | sudo tee "$access" >/dev/null
    sudo systemctl daemon-reload
    sudo systemctl enable --now docker.socket >/dev/null 2>&1
    sudo setfacl -m "u:$USER:rw" /run/docker.sock
    docker info >/dev/null 2>&1 || fail "Docker still refuses $USER. Check: systemctl status docker.socket"
  fi
  echo "Docker: ready"
}

github_sign_in() {
  mkdir -p "$gh_config" "$clone_parent" "$bin_dir"
  if [ ! -e "$gh_config/hosts.yml" ] && [ -s "$saved_gh/hosts.yml" ]; then cp -p "$saved_gh"/* "$gh_config/"; echo "GitHub: using the login saved at the last removal"; fi
  docker build -q -t core-gh - >/dev/null <<'DOCKERFILE'
FROM alpine:3.21
RUN apk add --no-cache github-cli git
DOCKERFILE
  case "$url" in https://github.com/*) ;; *) echo "GitHub: not needed for $url"; return 0 ;; esac
  if in_gh gh auth status -h github.com >/dev/null 2>&1; then echo "GitHub: already signed in"; return 0; fi
  code='' try=1
  while :; do
    c=$(docker run -d -u "$(id -u):$(id -g)" -e HOME=/tmp -e GH_CONFIG_DIR=/gh -v "$gh_config:/gh" core-gh gh auth login -h github.com -p https -w --skip-ssh-key)
    while [ -z "$code" ]; do
      running=$(docker inspect -f '{{.State.Running}}' "$c")
      code=$(docker logs "$c" 2>&1 | grep -oE '[A-Z0-9]{4}-[A-Z0-9]{4}' | head -1 || true)
      [ "$running" = true ] || break
      sleep 1
    done
    [ -z "$code" ] || break
    out=$(docker logs "$c" 2>&1 | tail -3); docker rm -f "$c" >/dev/null
    [ "$try" -lt 5 ] || fail "GitHub sign-in did not start after $try tries. Run this line again in a minute. GitHub said: $out"
    echo "GitHub did not answer the sign-in; trying again"
    sleep $((try * 3)); try=$((try + 1))
  done
  clip "$code"
  browse https://github.com/login/device
  echo "GitHub sign-in: your code $code is on the clipboard. In the page that opened, paste it and approve."
  [ "$(docker wait "$c")" = 0 ] || { out=$(docker logs "$c" 2>&1 | tail -3); docker rm -f "$c" >/dev/null; fail "GitHub sign-in did not finish: $out"; }
  docker rm -f "$c" >/dev/null
  echo "GitHub: signed in"
}

latest() {
  if [ -d "$clone/.git" ]; then
    in_gh sh -c 'gh auth setup-git -h github.com 2>/dev/null; cd "$1" && git pull -q --ff-only' sh "$clone" \
      || { [ "$action" = remove ] || fail "Could not update $clone. It has local commits or edits; push or move them, then run this again."; }
  else
    in_gh sh -c 'gh auth setup-git -h github.com 2>/dev/null; git clone -q "$1" "$2"' sh "$url" "$clone" \
      || fail "Could not download $repo. Check that your GitHub account can read it."
  fi
  echo "$repo: $(in_gh git -C "$clone" log -1 --format='%h %s')"
}

git_sign_in() {
  cat > "$bin_dir/gh" <<WRAPPER
#!/bin/sh
t=
[ -t 0 ] && t=-t
exec docker run --rm -i \$t -u "\$(id -u):\$(id -g)" -e HOME=/tmp -e GH_CONFIG_DIR=/gh -v "$gh_config:/gh" -v "\$PWD:\$PWD" -w "\$PWD" core-gh gh "\$@"
WRAPPER
  chmod +x "$bin_dir/gh"
  git config --global credential.https://github.com.helper "$helper"
}

install() {
  steps=5
  if [ -d "$HOME/neo-archive" ] && [ ! -e "$HOME/matrix-archive" ]; then mv "$HOME/neo-archive" "$HOME/matrix-archive"; echo "Backup: moved from the old name, ~/neo-archive"; fi
  step "Docker"; docker_access
  step "GitHub"; github_sign_in
  step "Getting $repo"; latest; git_sign_in
  step "Building every node"
  engine wanted >/dev/null || fail "$(uname -n) has no row in $repo, so there is nothing to build. Add graph/hosts/$(uname -n).yml there, then run this line again."
  engine up || fail "$name up failed. The failing task is above; run this line again after it is fixed."
  step "Sign-ins"
  engine after || true
  echo
  engine status || fail "Not finished: see the FAIL above. Run this line again to retry it."
  log_line 0 ""
  engine report || true
  printf '\nDone. Open a new terminal.\n'
}

remove() {
  steps=3
  [ -d "$clone/.git" ] || { echo "Nothing to remove: $clone is not there."; exit 0; }
  step "Docker"; docker_access
  step "Removing every node"
  mkdir -p "$gh_config"
  if docker image inspect core-gh >/dev/null 2>&1; then latest; fi
  engine remove $all || fail "The removal stopped before it finished. Run this line again."
  step "Removing the installer's own files"
  kept=
  if [ -z "$(git -C "$clone" status --porcelain)" ] && [ -z "$(git -C "$clone" log --branches --not --remotes --oneline)" ]; then rm -rf "$clone"; fi
  rm -rf "$core_root/data/matrix"
  if grep -qs core-gh "$bin_dir/gh"; then rm -f "$bin_dir/gh"; fi
  if ! command -v gh >/dev/null 2>&1; then
    if [ -z "$all" ] && [ -s "$gh_config/hosts.yml" ]; then mkdir -p "$saved_gh"; chmod 700 "$HOME/matrix-archive" "$saved_gh"; cp -p "$gh_config"/* "$saved_gh/"; fi
    rm -rf "$gh_config"
  fi
  if [ "$(git config --global --get credential.https://github.com.helper || true)" = "$helper" ]; then git config --global --remove-section credential.https://github.com; fi
  if [ -f "$HOME/.gitconfig" ] && [ ! -s "$HOME/.gitconfig" ]; then rm -f "$HOME/.gitconfig"; fi
  docker image rm -f core-gh matrix-ansible >/dev/null 2>&1 || true
  for d in "$core_root"/repos/* "$core_root/repos" "$core_root/data" "$core_root"; do rmdir "$d" 2>/dev/null || true; done
  for d in .ansible/tmp .ansible .config/systemd/user/timers.target.wants .config/systemd/user .config/systemd .config .local/bin .local .cache; do rmdir "$HOME/$d" 2>/dev/null || true; done
  if [ -f "$access" ]; then
    echo "Taking back the Docker access needs your sudo password."
    sudo rm -f "$access"
    sudo rmdir "${access%/*}" 2>/dev/null || true
    sudo systemctl daemon-reload
    sudo setfacl -x "u:$USER" /run/docker.sock
  fi
  if [ -d "$core_root/repos" ]; then
    kept=$(find "$core_root/repos" -maxdepth 3 -name .git | while read -r g; do
      r=${g%/.git}
      if [ -n "$(git -C "$r" status --porcelain)$(git -C "$r" log --branches --not --remotes --oneline 2>/dev/null)" ]; then echo "$r"; fi
    done)
  fi
  if [ -z "$all" ]; then printf '\nRemoved. Your logs, logins and sessions are in %s, and the next install puts them back.\n' "$HOME/matrix-archive"
  else
    rm -rf "$saved_gh"; rmdir "$HOME/matrix-archive" 2>/dev/null || true
    printf '\nRemoved. Nothing is left behind.\n'
  fi
  if [ -n "$kept" ]; then printf 'Kept, because of work that is not pushed:\n%s\n' "$kept"; fi
}

main() {
  action=install all=''
  case "$*" in '') ;; --remove) action=remove ;; '--remove --all') action=remove all=all ;; *) echo "usage: install.sh [--remove [--all]]" >&2; exit 2 ;; esac
  repo="${MATRIX_REPO:-scsystems/core_matrix}"
  url="${MATRIX_URL:-https://github.com/$repo.git}"
  name="${repo#*/}"
  core_root="${CORE_ROOT:-$HOME/core}"
  clone_parent="$core_root/repos/${repo%/*}"
  clone="$clone_parent/$name"
  runs="$core_root/data/matrix/runs.jsonl"
  gh_config="$HOME/.config/gh"
  saved_gh="$HOME/matrix-archive/gh"
  bin_dir="$HOME/.local/bin"
  helper="!$bin_dir/gh auth git-credential"
  access=/etc/systemd/system/docker.socket.d/user-access.conf
  step=0 t0=$(date +%s)
  USER="${USER:-$(id -un)}"
  "$action"
}

main "$@"
