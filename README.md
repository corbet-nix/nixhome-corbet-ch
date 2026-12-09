# nixhome

A catalogue of the self-hosted applications that run a household, and a nixidy module that
declares them: applications whose record is **what you own** (`belongings`) and applications whose
record is **what runs out or comes round** (`housekeeping`). The module defines into
[nixk3s](https://git.corbet.ch/corbet-nix/nixk3s-corbet-ch)'s app grammar and renders no Kubernetes
object of its own.

This repository is one module in a family of independently usable `nix*` repositories. It takes
`nixk3s` (the app grammar and the consumer-module factory) and `nixidy` (the renderer) as flake
inputs. No other repository in the family lists this one as a flake input.

## The catalogue

[`lib/trackers.nix`](lib/trackers.nix) holds one entry per application. Each entry carries the
knowledge that makes the application run: container ports, the directories it writes, its probe
shape and timing, the environment it needs in order to be correct, its identity model, the
credential variables it cannot start without, and what it does while nobody is looking.

The catalogue has two groups:

- **`trackers`** — applications whose product is a record that outlives every session with it, and
  which are authoritative for what they record.
- **`companions`** — applications that exist only to feed a tracker. They keep no record of their
  own; everything they do becomes a change in somebody else's database.

Every tracker names a `domain`. The split is structural: a workload's namespace is resolved from
its domain.

| Key | Group | Domain | `unit` | Image | Primary port | State directories | Identity model | Background work | Required secret env |
|---|---|---|---|---|---|---|---|---|---|
| `dumbassets` | tracker | `belongings` | `object` | `dumbwareio/dumbassets` | 3000 | `data` → `/app/data` | `root` | none | `DUMBASSETS_PIN` |
| `homebox` | tracker | `belongings` | `object` | `ghcr.io/sysadminsmedia/homebox` | 7745 | `data` → `/data` | `runAsUser` | none | `HBOX_AUTH_API_KEY_PEPPER` |
| `grocy` | tracker | `housekeeping` | `product` | `lscr.io/linuxserver/grocy` | 80 | `config` → `/config` | `puid` | none | none |
| `donetick` | tracker | `housekeeping` | `task` | `donetick/donetick` | 2021 | `config` → `/config`, `data` → `/usr/src/app/data` | `runAsUser` | reminder scheduler and realtime channel | none |
| `barcodebuddy` | companion (serves `grocy`) | `housekeeping` (inherited) | — | `f0rc3/barcodebuddy` | 80 | `config` → `/config` | not established (`null`) | none | none |

`identity` is always a model — `root`, `puid`, or `runAsUser` — or an explicit `null`; it never
carries a UID or GID. Those numbers are consumer values.

The two `object` trackers answer the same question and are both in `belongings`; `grocy` tracks a
product type with a level, not individual objects. [`checks/catalogue-eval.nix`](checks/catalogue-eval.nix)
asserts that this relationship stays true.

## Flake outputs

| Output | Contents |
|---|---|
| `nixidyModules.nixhome` | The module. Composed into a nixidy environment alongside `nixk3s.nixidyModules.apps`. |
| `nixidyModules.default` | Alias of `nixidyModules.nixhome`. |
| `lib.cluster` | The same module, for a consumer that wants to inspect it. |
| `lib.trackers` | The raw catalogue. |
| `lib.homes` | User homes as data: a pure library over a consumer's facts ([docs/homes.md](docs/homes.md)). |
| `checks.<system>.*` | `catalogue-eval`, `cluster-eval`, `cluster-render`, `homes-eval`. |
| `formatter.<system>` | `nixfmt-rfc-style`. |

There are no `nixosModules`, no `homeManagerModules`, no `systemManagerModules`, and no `packages`.
A household's record lives in a cluster and is read through a browser, so this repository has no
host plane to declare. `lib.homes` is a separate subject: user homes on a storage host (which home
datasets exist, what is delivered into each, which drive a container or virtual machine gets). It
is a library only and shares nothing with the catalogue.

## Usage

The module requires the nixk3s app grammar to be imported beside it, because `nixk3s.apps` is
declared there. When slots are handed to the nixk3s band model, the addressing module is imported
too.

```nix
nixidy.lib.mkEnv {
  inherit pkgs;
  modules = [
    nixk3s.nixidyModules.apps          # required: declares nixk3s.apps
    nixk3s.nixidyModules.addressing    # only when using the band model
    nixhome.nixidyModules.nixhome
    ./values.nix
  ];
}
```

A minimal `values.nix` for that environment:

```nix
{
  nixidy.target.repository = "https://example.org/example-org/example-gitops.git";
  nixidy.target.branch = "main";

  # nixk3s: the node that holds node-path state, and the band model the
  # origin below hands slots to.
  nixk3s.appPlatform.hostPathNodeSelector = {
    "kubernetes.io/hostname" = "host-a";
  };
  nixk3s.addressing = {
    enable = true;
    bands.example-personal = {
      base = 64;
      size = 16;
    };
    bindings.nixhome = "example-personal";
  };

  nixhome.homePlatform = {
    namespaces = {
      belongings = "example-belongings";
      housekeeping = "example-housekeeping";
    };
    project = "example-home";
    origin = "nixhome"; # optional: hand declared slots to the band model
  };

  nixhome.trackers.example-assets = {
    tracker = "dumbassets";
    version = "1.2.3";
    slot = 64;
    createNamespace = true;
    state.data.hostPath = "/srv/example/assets";
    secretEnv.DUMBASSETS_PIN = {
      secret = "example-assets";
      key = "pin";
    };
  };

  nixhome.trackers.example-groceries = {
    tracker = "grocy";
    version = "1.2.3";
    slot = 66;
    scaling = "scale-to-zero";
    createNamespace = true;
    state.config.hostPath = "/srv/example/groceries";
    env = {
      PUID = "1234";
      PGID = "1234";
      TZ = "UTC";
    };
  };

  nixhome.companions.example-scanner = {
    companion = "barcodebuddy";
    serves = "example-groceries";
    version = "1.2.3";
    slot = 68;
    scaling = "scale-to-zero";
    reaches = "front";
    state.config.hostPath = "/srv/example/groceries/scanner";
  };
}
```

[`examples/all/values.nix`](examples/all/values.nix) is the complete placeholder household the
render check uses. Nothing in it is a real fleet fact.

## Options

All options live under the `nixhome` namespace. Names, types, and defaults below are taken from
[`modules/cluster.nix`](modules/cluster.nix), or from the shared consumer factory where the table
says so.

### `nixhome.homePlatform.*`

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixhome.homePlatform.namespaces` | submodule | `{ }` | Namespace per catalogue domain. |
| `nixhome.homePlatform.namespaces.belongings` | string | no default | Namespace for the `belongings` domain. Required once a workload of that domain is declared. |
| `nixhome.homePlatform.namespaces.housekeeping` | string | no default | Namespace for the `housekeeping` domain. Required once a workload of that domain is declared. |
| `nixhome.homePlatform.project` | string | `"default"` | Delivery project the rendered Applications belong to. |
| `nixhome.homePlatform.origin` | string or `null` | `null` | When set, hands each declared slot to the nixk3s band model under that origin name. |

### `nixhome.trackers.<name>.*`

`<name>` is a declaration key chosen by the consumer. The workload's namespace is resolved from
the catalogue domain of the tracker it selects.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixhome.trackers.<name>.tracker` | catalogue key (required) | — | Which catalogue tracker to run. |
| `nixhome.trackers.<name>.enable` | bool | `true` | Whether to render this workload. Declaring the attribute declares the workload. |
| `nixhome.trackers.<name>.version` | string | required, no default | Image tag. Two catalogue applications migrate their schema on start, so this is a deliberate choice. |
| `nixhome.trackers.<name>.image` | string or `null` | `null` | Whole image reference, replacing the catalogue repository plus `version`. |
| `nixhome.trackers.<name>.namespace` | string or `null` | `null` | Namespace override. `null` uses `homePlatform.namespaces` for the workload's domain. |
| `nixhome.trackers.<name>.createNamespace` | bool | `false` | Whether this workload anchors its namespace. At most one workload may anchor a namespace. |
| `nixhome.trackers.<name>.project` | string | `config.nixhome.homePlatform.project` | Delivery project for this workload's Application. |
| `nixhome.trackers.<name>.slot` | unsigned integer or `null` | `null` | Position this workload claims in the fleet's ordered identity space. |
| `nixhome.trackers.<name>.exposure` | `"internal"`, `"nb"`, or `"public"` | `"internal"` | Reachability class. A class, never an address. |
| `nixhome.trackers.<name>.scaling` | `"always"` or `"scale-to-zero"` | `"always"` | Whether the workload always runs or may idle at zero replicas. |
| `nixhome.trackers.<name>.state` | attribute set of backing submodules | `{ }` | What backs each directory the application writes, keyed by the catalogue's directory name. Every catalogue directory must appear. |
| `nixhome.trackers.<name>.secretEnv` | attribute set of secret-reference submodules | `{ }` | Environment variables sourced from individual Secret keys. |
| `nixhome.trackers.<name>.envFromSecrets` | list of strings | `[ ]` | Existing Secrets loaded wholesale into the environment. |
| `nixhome.trackers.<name>.env` | attribute set of strings | `{ }` | Extra plain environment, merged over the catalogue environment. |
| `nixhome.trackers.<name>.args` | list of strings | `[ ]` | Extra entrypoint arguments, appended to the catalogue arguments. |

### `nixhome.companions.<name>.*`

`<name>` is a declaration key chosen by the consumer. A companion inherits the domain — and
therefore the namespace — of the tracker it serves, unless `namespace` is overridden.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixhome.companions.<name>.companion` | catalogue key (required) | — | Which catalogue companion to run. |
| `nixhome.companions.<name>.serves` | string (required) | — | Declaration in `nixhome.trackers` that this companion feeds. It must exist and run the catalogue tracker the companion actually speaks to. |
| `nixhome.companions.<name>.reaches` | `"in-cluster"` or `"front"` | `"in-cluster"` | How the companion reaches its tracker. The in-cluster route is refused when the served tracker scales to zero. |
| `nixhome.companions.<name>.enable` | bool | `true` | Whether to render this workload. |
| `nixhome.companions.<name>.version` | string | required, no default | Image tag. |
| `nixhome.companions.<name>.image` | string or `null` | `null` | Whole image reference, replacing the catalogue repository plus `version`. |
| `nixhome.companions.<name>.namespace` | string or `null` | `null` | Namespace override. `null` uses the served tracker's domain namespace. |
| `nixhome.companions.<name>.createNamespace` | bool | `false` | Whether this workload anchors its namespace. At most one workload may anchor a namespace. |
| `nixhome.companions.<name>.project` | string | `config.nixhome.homePlatform.project` | Delivery project for this workload's Application. |
| `nixhome.companions.<name>.slot` | unsigned integer or `null` | `null` | Position this workload claims in the fleet's ordered identity space. |
| `nixhome.companions.<name>.exposure` | `"internal"`, `"nb"`, or `"public"` | `"internal"` | Reachability class. |
| `nixhome.companions.<name>.scaling` | `"always"` or `"scale-to-zero"` | `"always"` | Whether the workload always runs or may idle at zero replicas. |
| `nixhome.companions.<name>.state` | attribute set of backing submodules | `{ }` | What backs each directory the application writes. |
| `nixhome.companions.<name>.secretEnv` | attribute set of secret-reference submodules | `{ }` | Environment variables sourced from individual Secret keys. |
| `nixhome.companions.<name>.envFromSecrets` | list of strings | `[ ]` | Existing Secrets loaded wholesale into the environment. |
| `nixhome.companions.<name>.env` | attribute set of strings | `{ }` | Extra plain environment. |
| `nixhome.companions.<name>.args` | list of strings | `[ ]` | Extra entrypoint arguments. |

### `nixhome.trackers.<name>.state.<directory>.*` and the companion equivalent

The same sub-options exist under `nixhome.companions.<name>.state.<directory>`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixhome.trackers.<name>.state.<directory>.claim` | string or `null` | `null` | Name of an existing PersistentVolumeClaim backing this directory. Nothing here creates it. |
| `nixhome.trackers.<name>.state.<directory>.hostPath` | string or `null` | `null` | Path on the node backing this directory instead of a claim. Pins the workload to the node holding the path. |
| `nixhome.trackers.<name>.state.<directory>.hostPathType` | `"Directory"` or `"DirectoryOrCreate"` | `"Directory"` | Whether a missing node path is an error or is created empty. `"Directory"` is the default so an empty directory is not silently initialised as an empty store. |
| `nixhome.trackers.<name>.state.<directory>.readOnly` | bool | `false` | Mount this directory read-only. |

Exactly one of `claim` and `hostPath` must be set for every directory the catalogue entry writes.

### `nixhome.trackers.<name>.secretEnv.<VARIABLE>.*` and the companion equivalent

The same sub-options exist under `nixhome.companions.<name>.secretEnv.<VARIABLE>`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixhome.trackers.<name>.secretEnv.<VARIABLE>.secret` | string | required | Name of an existing Secret. A name, never a value. |
| `nixhome.trackers.<name>.secretEnv.<VARIABLE>.key` | string | required | Key inside that Secret carrying this variable. |

### Report options

These are read-only and computed from the resolved declarations. `slots`, `domains`, `namespaces`,
and `dormantWhileAsleep` are declared in `modules/cluster.nix`; the route reports come from the
shared consumer factory.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixhome.slots` | attribute set of unsigned integers | computed | Workload to the fleet slot it claims. |
| `nixhome.domains` | attribute set of strings | computed | Workload to its catalogue domain. |
| `nixhome.namespaces` | attribute set of strings | computed | Declared domain to the namespace it resolved to. |
| `nixhome.dormantWhileAsleep` | list of strings | computed | Sleeping workloads whose background work stops while they are at zero. |
| `nixhome.clusterSlots` | attribute set of unsigned integers | computed | Factory slot report; `nixhome.slots` is an exact alias. |
| `nixhome.renderedByGrammar` | list of strings | computed | Workloads rendered through the app grammar. |
| `nixhome.renderedDirectly` | list of strings | computed | Workloads rendered outside the grammar. Empty in this repository. |
| `nixhome.notRendered` | list of strings | computed | Workloads not rendered. |

## Guards and warnings

Evaluation refuses, with a message naming the workload:

- a directory the catalogue says the application writes that is not backed;
- a directory backed by neither or both of `claim` and `hostPath`;
- a required credential variable that no `secretEnv` entry and no `envFromSecrets` covers;
- a companion whose `serves` names no declared tracker, or names a declaration running a different
  catalogue tracker;
- a companion reaching a scale-to-zero tracker in-cluster instead of through the wake front;
- two workloads claiming one slot, or two workloads anchoring one namespace;
- a namespace value equal to a catalogue application name;
- one namespace holding workloads from more than one domain.

Evaluation warns, without failing:

- a workload with background work declared `scale-to-zero` — the warning names the work that stops;
- a workload that requires named credential variables but receives whole Secrets, so a missing key
  cannot be checked at evaluation time;
- a namespace that no declared workload anchors.

## Checks and tests

`nix flake check` evaluates four checks for `x86_64-linux` and `aarch64-linux`:

| Check | What it verifies |
|---|---|
| `catalogue-eval` | The catalogue's integrity: no domain or unit is named after an application; a companion never shares a name with a tracker; exactly the two domains exist and both are populated; exactly three units exist; the two `object` trackers are exactly the two `belongings` entries; no entry carries a version and every image is an untagged repository; every entry has at least one port and an absolute state path, a complete probe, an explicit `background` (including `null`), an identity model or explicit `null`, a `requiredSecretEnv` list, and a note; the root-only image and the scheduled application are exactly the two trap entries the studies are about; every companion serves a catalogue tracker and names nothing about where to find it; no tracker names a companion. |
| `cluster-eval` | The module resolves an empty household to no apps and no assertions, and a complete household to exactly its declared workloads, all through the grammar. It asserts namespace resolution from domain, companion inheritance, catalogue knowledge reaching the grammar (image, port, mount path, probes, environment, merged policy), credentials as references, slot reports, band-model origin behaviour, and the default project. It then requires eleven deliberately broken declarations each to be refused by this module's own guard, and asserts the text of the wake and unbacked-directory messages. |
| `homes-eval` | `lib.homes` against placeholder facts: home and user paths, delivered categories, catalog rows (plain parents included), view, directory and app-data drives, a per-host pick, declared rights, the report of an absent home, directory, view, Documents volume or scope, and of a name that is not lowercase. |
| `cluster-render` | It parses the manifests rendered from [`examples/all/values.nix`](examples/all/values.nix) with `yq-go` and asserts them field by field: namespaces, images, container and Service ports, mount paths and host-path backings, `Recreate` strategy, node pinning, `secretKeyRef` references with no rendered Secret, catalogue environment merged with declared policy, probe paths and timing, replica counts and scale-to-zero handling, the `Prune=false` annotation on created namespaces, project and destination, absence of verbatim manifests, and absence of pinned addresses, external IPs, and node ports. |

The checks are derivations: `catalogue-eval` returns an empty file or throws, `cluster-eval` returns
a text file listing the refused cases or throws, and `cluster-render` runs a build that parses the
rendered tree. `homes-eval` resolves [`examples/homes/values.nix`](examples/homes/values.nix) on two
hosts, asserts every derived path, catalog row and drive, and requires each of seven broken facts to be
reported. The render check forces evaluation of the whole manifest tree because it builds the
environment package.

CI is configured in [`.ci/ccid.toml`](.ci/ccid.toml) and run by [`.ci/run-cached.sh`](.ci/run-cached.sh).
The `verify` job runs the `native` and `list` selections on Forgejo; the runner also accepts the
`eval` selection. `eval` evaluates every declared system without building it, so no `aarch64-linux`
derivation is built or run.

[`experiments/probe-readiness.sh`](experiments/probe-readiness.sh) is a hand-run cold-start
measurement, not part of `nix flake check`. It reads names, images, ports, probe paths, and initial
delays from the catalogue, starts each image against an empty directory, and measures how long the
declared readiness endpoint takes to answer. It needs a container runtime and network access.

## Repository layout

| Path | Purpose |
|---|---|
| `flake.nix` | Module outputs, `lib.*`, `checks`, `formatter`. |
| `lib/trackers.nix` | The catalogue: four trackers and one companion, with their domains, units, and runtime knowledge. |
| `modules/cluster.nix` | The module: translates declarations into `nixk3s.apps`, resolves namespaces from domains, and governs companions. |
| `checks/` | The four checks above. |
| `examples/all/values.nix` | Placeholder household used by the render check. |
| `lib/homes.nix`, `docs/homes.md`, `examples/homes/values.nix` | The homes library, its documentation and its placeholder facts. |
| `experiments/probe-readiness.sh` | Hand-run readiness measurement. |
| `studies/` | Written-up findings that changed decisions in the repository. |
| `.ci/`, `.forgejo/` | CI selection and the Forgejo workflow adapter. |

## Public mechanism, private layout

The catalogue and the module carry no address, no slot number, no namespace value, no node path, no
UID, and no hostname. The example household supplies invented placeholders for all of those. Every
one of them is a fleet fact and is a parameter the consumer supplies.

`nixhome.homePlatform.namespaces` has no default for any domain: a workload of a domain whose
namespace is unset fails evaluation rather than falling back to a default. Which words a cluster
uses for the two namespaces is not fixed here; that there are two domains is.

Slots are checked for collisions within one household. Which range a slot may come from is the
nixk3s band model's question: `nixhome.homePlatform.origin` hands the declared slots to it, and the
band that the origin binds is fleet layout owned elsewhere.

## Status

Pre-alpha. The catalogue, the module, the homes library and the four checks are in place.

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
