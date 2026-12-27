# get

One-line installers. Nothing secret lives here: each installer signs you in to GitHub before it downloads anything private.

## core_docker (cdr) on any host with Docker

```sh
curl -fsSL https://raw.githubusercontent.com/scsystems/get/main/install.sh | sh
```

Asks for your sudo password once on Linux so you can use Docker without a reboot, puts the GitHub sign-in code on your clipboard and opens the page, clones `scsystems/core_docker` and `scsystems/core_ansible` to `~/work`, runs `core_ansible/bin/neo` (the toolbox from `group_vars/neo/features.yml`), then core_docker's `install-host.sh`, which builds dat-cdr and signs you in to scs-cdr. Safe to run again.
