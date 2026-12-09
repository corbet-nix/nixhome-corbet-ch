# SPDX-License-Identifier: MIT OR Apache-2.0
# Asserts lib/homes.nix against the placeholder facts in examples/homes/values.nix: every path, catalog row and drive a consumer reads is
# derived as documented, a fact that names something absent is reported, and a per-host value picks the right home on each host.
{
  pkgs,
  lib ? pkgs.lib,
}:
let
  homes = import ../lib/homes.nix { };
  facts = import ../examples/homes/values.nix;
  server = homes.layout facts "server";
  laptop = homes.layout facts "laptop";

  expect = cond: msg: if cond then true else throw "homes-eval: ${msg}";
  eq = a: b: msg: expect (a == b) "${msg}: expected ${builtins.toJSON b}, got ${builtins.toJSON a}";
  throws = x: !(builtins.tryEval (builtins.deepSeq x x)).success;

  # one fact wrong at a time: each must be reported
  broken = f: (homes.layout (f facts) "server").errors;

  results = [
    (eq server.root "/tank/homes" "the tree root")
    (eq server.homes.host.path "/tank/homes/host" "a home's dataset path")
    (eq server.homes.host.userDir "/home/alice" "the user directory of a home mounted at /home")
    (eq (lib.attrNames server.homes.host.categories) [ "desktop" "music" "tools" ] "categories delivered by the home's scopes")
    (eq (lib.attrNames server.homes.seat.categories) [ "chat" "desktop" "music" ] "the seat's categories")
    (eq server.homes.mac.categories { } "a home with no scopes gets nothing")
    (eq server.homes.host.documents "/tank/apps/data/linux" "the Documents volume")
    (eq server.errors [ ] "the example facts are consistent on the server")
    (eq laptop.errors [ ] "the example facts are consistent on the laptop")

    (eq (lib.attrNames server.catalog) [
      "tank/apps/data/linux"
      "tank/apps/data/mac"
      "tank/apps/data/win"
      "tank/homes"
      "tank/homes/build"
      "tank/homes/host"
      "tank/homes/mac"
      "tank/homes/seat"
      "tank/homes/seat/work"
      "tank/homes/seat/work/scratch"
      "tank/homes/shared"
      "tank/homes/shared/desktop"
    ] "the server's catalog rows (the plain parent `shared` included)")
    (eq server.catalog."tank/homes".properties.recordsize "128K" "the root carries the host's properties")
    (eq server.catalog."tank/homes/shared" { } "a plain parent states nothing")
    (eq server.catalog."tank/apps/data/mac" { properties.recordsize = "1M"; } "an app-data volume carries its own properties")
    (eq (lib.attrNames laptop.catalog) [ "tank/apps/data/linux" "tank/apps/data/win" "tank/homes" "tank/homes/seat" "tank/homes/shared" "tank/homes/shared/desktop" ] "the laptop's catalog rows (nested datasets are per host)")

    (eq server.drives.windows.home { kind = "view"; letter = "h"; home = "host"; view = "guest"; path = "/home/alice"; } "a view drive on the server")
    (eq laptop.drives.windows.home.home "seat" "a per-host value picks the laptop's home")
    (eq laptop.drives.windows.home.path "/home/alice" "the laptop's seat home is mounted at /home")
    (eq server.drives.windows.win.path "/tank/apps/data/win" "an app-data drive")
    (eq server.drives.windows-build.home.path "/tank/homes/build/home" "a directory of a home as a drive")
    (eq server.drives.windows-build.win.path "/tank/homes/build/win" "the second directory of the same home")
    (eq server.homes.build.consumers [ "windows-build" ] "who uses a home")
    (eq (map (r: r.path) server.rights) [ "/tank/homes/build" "/tank/homes/build/home" "/tank/homes/build/win" "/tank/apps/data/linux" ] "declared rights")

    (expect (broken (f: f // { consumers = f.consumers // { x = { hosts = [ "server" ]; kind = "vm"; drives.d = { home = "nope"; }; }; }; }) != [ ]) "an absent home is reported")
    (expect (broken (f: f // { consumers = f.consumers // { x = { hosts = [ "server" ]; kind = "vm"; drives.d = { home = "build"; dir = "nope"; }; }; }; }) != [ ]) "an undeclared directory is reported")
    (expect (broken (f: f // { consumers = f.consumers // { x = { hosts = [ "server" ]; kind = "vm"; drives.d = { home = "host"; view = "nope"; }; }; }; }) != [ ]) "an absent view is reported")
    (expect (broken (f: f // { homes = f.homes // { host = f.homes.host // { scopes.server = [ "nope" ]; }; }; }) != [ ]) "a scope that delivers nothing is reported")
    (expect (broken (f: f // { homes = f.homes // { host = f.homes.host // { documents = "nope"; }; }; }) != [ ]) "an absent Documents volume is reported")
    (expect (broken (f: f // { homes = f.homes // { Build = f.homes.build; }; }) != [ ]) "a name with a capital is reported")
    (expect (broken (f: f // { consumers = f.consumers // { windows-build = f.consumers.windows-build // { drives = f.consumers.windows-build.drives // { win = f.consumers.windows-build.drives.win // { letter = "W"; }; }; }; }; }) != [ ]) "a capital drive letter is reported")
    (expect (throws (homes.layout facts "nowhere")) "an unknown host is refused")
  ];
in
pkgs.runCommand "homes-eval" { } ''
  echo ${toString (builtins.length (lib.filter (x: x) results))} assertions > $out
''
