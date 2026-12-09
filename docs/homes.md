# Homes

`lib.homes` declares user homes as data. It is a pure library (no module, no package): a consumer passes
its own facts and a host name and receives every path, dataset declaration and drive that host needs.

```nix
homes = nixhome.lib.homes.layout (import ./homes-values.nix) "server";
homes.homes.seat.path            # "/tank/homes/seat"
homes.drives.windows.win.path    # "/tank/apps/data/win"
homes.catalog                    # dataset rows in the nixfs catalog shape
```

## The model

| Piece | What it is |
|---|---|
| home | one dataset `<pool>/<root>/<name>` (root `homes` by default), named after the system or the use it serves. It holds as little of value as possible. |
| category | content that lives elsewhere (a media tree, a shared desktop, a project tree) and is delivered into a home at `~/<leaf>`. A home takes the categories whose `scope` it lists for that host. |
| app-data volume | `<pool>/apps/data/<name>`, one per operating system and machine: where applications put their default "Documents". A home names the one its seat uses. |
| view | the same home seen with chosen paths hidden (private keys, logins). The library records which view a consumer gets; the hiding itself is the consumer's mechanism. |
| directory | a home may be filled with named directories, each with its own owner and mode, when its use needs them. |
| consumer | a host user, a container or a virtual machine. It names what it gets, by the tag it knows it under: a home, a directory of a home, a view of a home, or an app-data volume. |

A home with nothing delivered into it is allowed: it is then simply the place its consumer writes to. A
virtual machine that must not see anyone's files gets a home of its own for its use case rather than a
directory beside its disk.

## Facts

The full field list is in the header of [`lib/homes.nix`](../lib/homes.nix); a complete placeholder set is
[`examples/homes/values.nix`](../examples/homes/values.nix).

| Field | Meaning |
|---|---|
| `hosts.<host>` | the pool, the tree root and its dataset properties |
| `categories.<name>` | `source`, `home` (the leaf under the user's home), `scope`; other fields pass through to the renderer |
| `appData.<name>` | the hosts that carry the volume, its own properties and the rights of its top directory |
| `views.<name>` | opaque to the library |
| `homes.<name>` | `hosts`, `scopes.<host>`, `documents`, `at.<host>`, `user`, `datasets.<host>`, `properties`, `rights`, `dirs` |
| `consumers.<name>` | `hosts`, `kind`, `drives.<tag>`; a `home` or `appData` value keyed by host picks per host |

## What it derives

| Output | Content |
|---|---|
| `homes.<name>` | dataset, path, mount point, user directory, scopes, the delivered categories, the Documents volume, rights, directories, the consumers that use it |
| `appData.<name>` | dataset and path |
| `drives.<consumer>.<tag>` | `kind` (`dir` or `view`), `letter`, `path` and what it came from |
| `catalog` | the tree root, every home, the plain parents of nested homes (`shared` for `shared/desktop`), the datasets nested in a home, the app-data volumes |
| `rights` | owner, group and mode of every home, directory and app-data volume that declares them |
| `errors` | facts that name something absent (a home, a directory, a view, a volume, a scope that delivers nothing), and any name that is not lowercase (homes, volumes, categories, directories, scopes, consumers, tags, letters) |

## Checks

`checks/homes-eval.nix` resolves the placeholder facts on two hosts, asserts each derived value, and feeds
one broken fact at a time to prove it is reported.
