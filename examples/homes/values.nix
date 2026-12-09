# SPDX-License-Identifier: MIT OR Apache-2.0
# Placeholder facts for lib/homes.nix: one storage host with a container seat and two virtual machines, and a laptop that carries one of the
# same homes on its own pool. Nothing here is real; every name, path and property is invented for the check (checks/homes-eval.nix).
let
  user = "alice";
  builder = {
    owner = "builder";
    group = "builder";
  };
in
{
  hosts = {
    server = {
      pool = "tank";
      properties = {
        acltype = "posixacl";
        casesensitivity = "sensitive";
        recordsize = "128K";
      };
    };
    laptop = {
      pool = "tank";
      properties = {
        acltype = "posix";
        casesensitivity = "sensitive";
      };
    };
  };

  # content that lives elsewhere and is delivered into homes as ~/<home>
  categories = {
    music = { source = "/cold/music"; home = "music"; scope = "common"; mount = "zfs"; };
    desktop = { source = "/tank/homes/shared/desktop"; home = "desktop"; scope = "common"; mount = "rbind"; };
    tools = { source = "/tank/tools"; home = "tools"; scope = "server"; mount = "zfs"; };
    chat = { source = "/tank/apps/chat/seat"; home = "chat"; scope = "seat"; mount = "zfs"; };
  };

  # the per-OS app-data volumes: what applications dump into "Documents"
  appData = {
    linux = { hosts = [ "server" "laptop" ]; rights = { owner = user; group = user; mode = "2750"; }; };
    win = { hosts = [ "server" "laptop" ]; };
    mac = { hosts = [ "server" ]; properties.recordsize = "1M"; };
  };

  views.guest = { hidden = [ ".ssh" ".gnupg" ]; };

  homes = {
    # the storage host's own /home: categories of two scopes
    host = {
      hosts = [ "server" ];
      scopes.server = [ "common" "server" ];
      documents = "linux";
      at.server = "/home";
      inherit user;
    };
    # the desktop container's /home, carried by the laptop too (its own dataset there, delivered by other means)
    seat = {
      hosts = [ "server" "laptop" ];
      scopes.server = [ "common" "seat" ];
      documents = "linux";
      at.laptop = "/home";
      inherit user;
      # nested datasets of this home on the server only (the laptop's pool is laid out by other means)
      datasets.server = {
        work = { properties.recordsize = "1M"; };
        "work/scratch" = { properties.sync = "disabled"; };
      };
    };
    # host-side state of the macOS virtual machine: nothing delivered
    mac.hosts = [ "server" ];
    # a home that is only a category source (nested: its parent `shared` is a plain dataset)
    "shared/desktop".hosts = [ "server" "laptop" ];
    # a build machine's home: filled with two directories, none of the owner's files
    build = {
      hosts = [ "server" ];
      rights = builder // { mode = "0750"; };
      dirs = {
        home = builder // { mode = "0750"; };
        win = builder // { mode = "0770"; };
      };
    };
  };

  consumers = {
    host-user = { hosts = [ "server" ]; kind = "user"; drives.home = { home = "host"; }; };
    seat = { hosts = [ "server" ]; kind = "container"; drives.home = { home = "seat"; }; };
    windows = {
      hosts = [ "server" "laptop" ];
      kind = "vm";
      drives = {
        # a value keyed by host picks per host: on the server the guest sees the host user's home, on the laptop the seat home
        home = { home = { server = "host"; laptop = "seat"; }; view = "guest"; letter = "H"; };
        win = { appData = "win"; letter = "W"; };
      };
    };
    windows-build = {
      hosts = [ "server" ];
      kind = "vm";
      drives = {
        home = { home = "build"; dir = "home"; letter = "H"; };
        win = { home = "build"; dir = "win"; letter = "W"; };
      };
    };
  };
}
