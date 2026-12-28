# get

One-line installers. Nothing secret lives here: each installer signs you in to GitHub before it downloads anything private.

## core_docker (cdr) on any host with Docker

```sh
curl -fsSL scsys.dev | sh
```

Asks for your sudo password once on Linux so you can use Docker without a reboot, puts the GitHub sign-in code on your clipboard and opens the page, clones one repo (`NEO_REPO`, default `scsystems/neo`) to `~/core/repos/<org>/<name>`, runs its `bin/neo up` (every other repo, vault, tool and command comes from that repo's rows), then `bin/neo after` (sign-ins) and `bin/neo status`. Every run is a line in `~/core/data/neo/runs.jsonl`. Safe to run again.

`scsys.dev` and `get.scsystems.dev` both redirect to this repo's `main/install.sh` (core_terraform `environments/scs-ops`).
