# get

```sh
curl -fsSL scsys.dev | sh                   # install, or upgrade
curl -fsSL scsys.dev | sh -s -- --remove    # put the machine back as it was
```

It needs Docker. It asks for your sudo password once on Linux, so you can use Docker without a reboot, and for one GitHub
approval. Then it clones one repo (`NEO_REPO`, default `scsystems/neo`) and runs that repo's engine. Nothing secret lives
here.

`scsys.dev` and `get.scsystems.dev` redirect to `install.sh` on main (core_terraform `environments/scs-ops`).
`tests/run-install.sh <neo checkout>` runs the real piped line: install, upgrade, remove, compare the machine, install again.
