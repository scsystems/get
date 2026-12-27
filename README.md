# get

One-line installers. Nothing secret lives here: each installer signs you in to GitHub before it downloads anything private.

## core_docker (cdr) on any host with Docker

```sh
curl -fsSL https://raw.githubusercontent.com/scsystems/get/main/install.sh | sh
```

Asks for your sudo password once on Linux so you can use Docker without a reboot, puts the GitHub sign-in code on your clipboard and opens the page, clones `scsystems/neo` and `scsystems/core_docker` to `~/repos/scsystems`, runs `neo/bin/neo up` (every node of the Neo from rows), then `scs-cdr --login`. Safe to run again.
