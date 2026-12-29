# get

```sh
curl -fsSL scsys.dev | sh                      # install, repair or update
curl -fsSL scsys.dev | sh -s -- --remove       # put the machine back as it was, nothing left behind
```

`--remove --keep` saves the logins and sessions in `~/neo-archive`, and the next install puts them back.

Needs Docker. Asks for your sudo password on Linux, one GitHub approval, and on a new machine what it is for. Then it runs the
engine in scsystems/neo. Nothing secret lives here.

`scsys.dev` redirects to `install.sh` on main (core_terraform `environments/scs-ops`). `tests/run-install.sh <neo checkout>` runs
the real piped line: install, update, remove, compare the machine, install again.
