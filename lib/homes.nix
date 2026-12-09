# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/homes.nix — user homes as data: which home datasets a host carries, what is delivered into each one, and which consumer sees what.
#
# THE RULE: a home is one dataset `<pool>/<root>/<name>` (root defaults to `homes`), named after the system or the use it serves. It holds as
# little of value as possible: the files that matter are DELIVERED into it (content categories mounted at `~/<category>`, a per-OS app-data
# volume as the seat's Documents) or reached through a VIEW of it (the same home with chosen paths hidden). A home with nothing delivered is
# allowed: it is then simply the place its consumer writes to. Consumers (a host user, a container, a virtual machine) name the homes they get;
# every path, dataset declaration and drive they need is derived here, so no consumer writes a home path a second time.
#
# Facts (the consumer's private data; the same shape as in examples/homes/values.nix):
#   hosts.<host>      = { pool; root ? "homes";                    the pool the host's homes are in, and the tree below it
#                         appData ? "apps/data";                   where the per-OS app-data volumes sit on that pool
#                         properties ? { }; }                      the tree root's dataset properties (nixfs catalog shape)
#   categories.<name> = { source; home; scope; ... }               content delivered into homes: `source` (a path), `home` (the leaf below the
#                                                                  user's home), `scope` (a tag); other fields pass through to the renderer
#   appData.<name>    = { hosts = [ ]; properties ? { };           a per-OS app-data volume `<pool>/<appData>/<name>` on every host it lists
#                         rights ? null; }                         { owner; group; mode; } of its top directory, or null
#   views.<name>      = { ... }                                    a view of a home (opaque here: the hiding is the consumer's mechanism)
#   homes.<name>      = { hosts = [ ];                             the hosts that carry the dataset
#                         scopes ? { <host> = [ <tag> ... ]; };    the category scopes delivered into it, per host ([] or absent: nothing)
#                         documents ? null;                        the app-data volume its seat uses as Documents (a name of `appData`)
#                         at ? { <host> = "/home"; };              where the home is mounted for its user, when that is not its dataset path
#                         user ? null;                             the user directory inside the home (its user's $HOME = <at>/<user>)
#                         datasets ? { <host> = { <relative> = <row>; }; }; datasets nested in the home on that host (catalog rows)
#                         properties ? { };                        the home dataset's own properties
#                         rights ? null;                           { owner; group; mode; } of the home's top directory, or null (left alone)
#                         dirs ? { <relative> = <rights>; }; }     directories the home is filled with, each { owner; group; mode; }
#   consumers.<name>  = { hosts = [ ]; kind;                       "user" | "container" | "vm"
#                         drives ? { <tag> = <source>; }; }        what the consumer is given, by the tag it knows it under
#     <source>        = { home = <name>; dir ? null; letter ? null; }   the home itself, or one of its `dirs`
#                     | { home = <name>; view = <name>; letter ? null; } a view of the home's user directory
#                     | { appData = <name>; letter ? null; }            an app-data volume
#     A `home` or `appData` value may be an attribute set keyed by host instead of a name: the same consumer on two hosts then gets each
#     host's own home (a virtual machine that runs on a server and on a laptop sees the home of the machine it runs on).
#
# A name with a slash (`shared/desktop`) is a nested home; its parents are added to the catalog as plain datasets.
# Names are lowercase throughout (homes, directories, tags, scopes, letters): file systems and guests disagree on case sensitivity, so a name
# that differs only in case from another must never be possible.
{ }:
let
  inherit (builtins)
    attrNames
    attrValues
    concatLists
    concatMap
    concatStringsSep
    elem
    filter
    genList
    hasAttr
    isAttrs
    length
    listToAttrs
    match
    split
    isString
    ;
  segments = s: filter isString (split "/" s);
  # every proper prefix of a relative name: "a/b/c" -> [ "a" "a/b" ]
  parentsOf =
    rel:
    let
      s = segments rel;
    in
    genList (i: concatStringsSep "/" (genList (j: builtins.elemAt s j) (i + 1))) (length s - 1);
  filterAttrs = pred: set: listToAttrs (filter (e: pred e.name e.value) (map (n: { name = n; value = set.${n}; }) (attrNames set)));
  mapAttrs' = f: set: listToAttrs (map (n: f n set.${n}) (attrNames set));
  homeDefaults = {
    hosts = [ ];
    scopes = { };
    documents = null;
    at = { };
    user = null;
    datasets = { };
    properties = { };
    rights = null;
    dirs = { };
  };

  forHost =
    facts: host:
    let
      h =
        facts.hosts.${host} or (throw "homes: no host '${host}' in the facts (hosts: ${concatStringsSep ", " (attrNames (facts.hosts or { }))})");
      on = r: elem host (r.hosts or [ ]);
    in
    {
      inherit host;
      pool = h.pool;
      root = h.root or "homes";
      appDataRoot = h.appData or "apps/data";
      rootProperties = h.properties or { };
      categories = facts.categories or { };
      views = facts.views or { };
      appData = filterAttrs (_: on) (facts.appData or { });
      homes = mapAttrs' (n: v: {
        name = n;
        value = homeDefaults // v;
      }) (filterAttrs (_: on) (facts.homes or { }));
      # a consumer's drives with every per-host value picked for this host
      consumers = mapAttrs' (n: c: {
        name = n;
        value = c // {
          drives = mapAttrs' (t: s: {
            name = t;
            value = mapAttrs' (k: x: {
              name = k;
              value = if (k == "home" || k == "appData") && isAttrs x then x.${host} or (throw "homes: consumer '${n}' drive '${t}' names no ${k} for ${host}") else x;
            }) s;
          }) (c.drives or { });
        };
      }) (filterAttrs (_: on) (facts.consumers or { }));
    };

  resolve =
    v:
    let
      treeRoot = "${v.pool}/${v.root}";
      dataset = name: "${treeRoot}/${name}";
      path = name: "/${dataset name}";
      appDataDataset = name: "${v.pool}/${v.appDataRoot}/${name}";
      appDataPath = name: "/${appDataDataset name}";
      homeAt = name: v.homes.${name}.at.${v.host} or (path name);
      userDir =
        name:
        let
          u = v.homes.${name}.user;
        in
        if u == null then homeAt name else "${homeAt name}/${u}";
      categoriesOf =
        name:
        let
          scopes = v.homes.${name}.scopes.${v.host} or [ ];
        in
        filterAttrs (_: c: elem c.scope scopes) v.categories;

      # one drive of one consumer, resolved
      drive =
        consumer: tag: s:
        let
          letter = s.letter or null;
          where = "homes: consumer '${consumer}' drive '${tag}' on ${v.host}";
        in
        if s ? appData then
          if hasAttr s.appData v.appData then
            {
              kind = "dir";
              inherit letter;
              appData = s.appData;
              path = appDataPath s.appData;
            }
          else
            throw "${where}: app-data volume '${s.appData}' is not on this host"
        else if !(s ? home) then
          throw "${where}: names neither a home nor an app-data volume"
        else if !(hasAttr s.home v.homes) then
          throw "${where}: home '${s.home}' is not on this host"
        else if s ? view then
          if hasAttr s.view v.views then
            {
              kind = "view";
              inherit letter;
              inherit (s) home view;
              path = userDir s.home;
            }
          else
            throw "${where}: no view '${s.view}'"
        else if (s.dir or null) == null then
          {
            kind = "dir";
            inherit letter;
            inherit (s) home;
            path = path s.home;
          }
        else if hasAttr s.dir v.homes.${s.home}.dirs then
          {
            kind = "dir";
            inherit letter;
            inherit (s) home dir;
            path = "${path s.home}/${s.dir}";
          }
        else
          throw "${where}: home '${s.home}' declares no directory '${s.dir}'";

      drives = mapAttrs' (c: cv: {
        name = c;
        value = mapAttrs' (t: s: {
          name = t;
          value = drive c t s;
        }) (cv.drives or { });
      }) v.consumers;

      # which consumers use a home (directly, through a view or one of its directories)
      usersOf = name: filter (c: builtins.any (s: (s.home or null) == name) (attrValues (v.consumers.${c}.drives or { }))) (attrNames v.consumers);

      homeNames = attrNames v.homes;
      # the parents of nested homes that are not homes themselves (shared/desktop -> shared)
      groupParents = filter (p: !(elem p homeNames)) (concatMap parentsOf homeNames);
      row = props: if props == { } then { } else { properties = props; };
    in
    rec {
      inherit (v) host pool;
      root = "/${treeRoot}";
      inherit dataset path appDataPath appDataDataset;

      homes = mapAttrs' (n: hv: {
        name = n;
        value = {
          dataset = dataset n;
          path = path n;
          at = homeAt n;
          userDir = userDir n;
          scopes = hv.scopes.${v.host} or [ ];
          categories = categoriesOf n;
          documents = if hv.documents == null then null else appDataPath hv.documents;
          rights = hv.rights;
          dirs = mapAttrs' (d: r: {
            name = d;
            value = r // {
              path = "${path n}/${d}";
            };
          }) hv.dirs;
          consumers = usersOf n;
        };
      }) v.homes;

      appData = mapAttrs' (n: _: {
        name = n;
        value = {
          dataset = appDataDataset n;
          path = appDataPath n;
        };
      }) v.appData;

      inherit drives;

      # ZFS dataset declarations (the nixfs catalog shape): the tree root, every home, the plain parents of nested homes, the datasets nested
      # in a home, and the app-data volumes (their parent `<pool>/<appData>` belongs to the consumer's own catalog).
      catalog =
        {
          ${treeRoot} = row v.rootProperties;
        }
        // listToAttrs (map (p: {
          name = dataset p;
          value = { };
        }) groupParents)
        // listToAttrs (map (n: {
          name = dataset n;
          value = row v.homes.${n}.properties;
        }) homeNames)
        // listToAttrs (concatLists (map (n: let ds = v.homes.${n}.datasets.${v.host} or { }; in map (d: {
          name = "${dataset n}/${d}";
          value = ds.${d};
        }) (attrNames ds)) homeNames))
        // listToAttrs (map (n: {
          name = appDataDataset n;
          value = row (v.appData.${n}.properties or { });
        }) (attrNames v.appData));

      # the top directories whose owner and mode are declared: homes with `rights`, the directories they are filled with, app-data volumes
      rights =
        map (n: v.homes.${n}.rights // { path = path n; }) (filter (n: v.homes.${n}.rights != null) homeNames)
        ++ concatMap (n: map (d: v.homes.${n}.dirs.${d} // { path = "${path n}/${d}"; }) (attrNames v.homes.${n}.dirs)) homeNames
        ++ map (n: v.appData.${n}.rights // { path = appDataPath n; }) (filter (n: (v.appData.${n}.rights or null) != null) (attrNames v.appData));

      # what a fact names that does not exist or does not follow the rules; empty when the facts are consistent (drives throw with their own
      # message when resolved)
      errors =
        map (n: "name '${n}' is not lowercase") (filter (n: match ".*[A-Z].*" n != null) (
          homeNames
          ++ attrNames v.appData
          ++ attrNames v.categories
          ++ concatMap (n: attrNames v.homes.${n}.dirs ++ (v.homes.${n}.scopes.${v.host} or [ ])) homeNames
          ++ concatMap (c: [ c ] ++ attrNames (v.consumers.${c}.drives or { })
            ++ concatMap (t: let l = v.consumers.${c}.drives.${t}.letter or null; in if l == null then [ ] else [ l ]) (attrNames (v.consumers.${c}.drives or { }))) (attrNames v.consumers)
        ))
        ++
        concatMap (
          n:
          let
            hv = v.homes.${n};
          in
          (if hv.documents != null && !(hasAttr hv.documents v.appData) then [ "home '${n}': documents '${hv.documents}' is not an app-data volume on ${v.host}" ] else [ ])
          ++ map (s: "home '${n}': scope '${s}' delivers no category") (
            filter (s: !(builtins.any (c: c.scope == s) (attrValues v.categories))) (hv.scopes.${v.host} or [ ])
          )
        ) homeNames
        ++ concatMap (c: concatMap (t: let s = v.consumers.${c}.drives.${t}; in
          if s ? appData then (if hasAttr s.appData v.appData then [ ] else [ "consumer '${c}' drive '${t}': app-data volume '${s.appData}' is not on ${v.host}" ])
          else if !(hasAttr (s.home or "") v.homes) then [ "consumer '${c}' drive '${t}': home '${s.home or "?"}' is not on ${v.host}" ]
          else if s ? view && !(hasAttr s.view v.views) then [ "consumer '${c}' drive '${t}': no view '${s.view}'" ]
          else if (s.dir or null) != null && !(hasAttr s.dir v.homes.${s.home}.dirs) then [ "consumer '${c}' drive '${t}': home '${s.home}' declares no directory '${s.dir}'" ]
          else [ ]) (attrNames (v.consumers.${c}.drives or { }))) (attrNames v.consumers);
    };
in
{
  inherit forHost resolve;
  # the one call most consumers want: the resolved view of `host` in `facts`
  layout = facts: host: resolve (forHost facts host);
}
