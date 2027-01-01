# get

```sh
curl -sL scsys.dev/d | sh                      # read a machine and save what was read; changes nothing, leaves nothing
curl -fsSL scsys.dev | sh                      # install, repair or update
curl -fsSL scsys.dev | sh -s -- --remove       # put the machine back as it was, with a backup in ~/matrix-archive
```

The next install puts the logins and sessions in the backup back. `--remove --all` deletes the backup too.

Needs Docker. Asks for your sudo password on Linux and one GitHub approval. What a machine gets is its row in the engine repo, written before the install; a machine with no row is refused. Then it runs the
engine in scsystems/core_matrix. Nothing secret lives here.

`--discover` is for a machine that has no row yet: it saves `<hostname>/discovery/<time>.txt` to the reports repo, so the row can be
written from facts before anything is installed. `tests/run-discover.sh` runs it and compares the machine before and after.

`scsys.dev` redirects to `install.sh` on main (core_terraform `environments/scs-ops`). `tests/run-install.sh <core_matrix checkout>` runs
the real piped line: install, update, remove, compare the machine, install again.
