> ## *[Confinement](https://search.nixos.org/options?channel=unstable&query=systemd.services.%3Cname%3E.confinement&type=options) on steroids*

> [!NOTE]
> This is an unstable, loosely-tested, feature-incomplete, not-super-amazingly-documented system of abstractions. Use at your discretion, and pretty please report issues or suggestions!

There exist a [few different takes](https://discourse.nixos.org/t/what-are-the-differences-between-nix-bwrapper-nixpak-jail-nix-and-nixjail-and-which-one-should-i-chose/79202) at the idea of application hardening in Nix(OS), most of them basing the approach upon wrapping brwap (wrapception!), however, few take advantage of a neat little thing sitting readily available called... systemd.

There's a relatively obscure NixOS module called [confinement](https://github.com/NixOS/nixpkgs/blob/master/nixos/modules/security/systemd-confinement.nix) that allows binding nix store closures into a service. That, combined with some other systemd tricks, can create near container-like isolation with about as much overhead as a slightly longer spinup. The official submodule is more of a proof of concept than something that can just be enabled and forgotten, though. This souped-up version takes that idea and goes further with it by adding **configurable paths**, **expanded overrides** and the star of the show, **components**.

# Usage
## Flake
Only a home-manager module is provided at the moment. NixOS soon:tm:

Add to your flake inputs:
```nix
  confinement = {
    url = "git+https://tangled.org/zentheon.tngl.sh/confinement";
    inputs = {
      nixpkgs.follows = "nixpkgs";
    };
  };
```
Then, the module:
```nix
  modules = [
    inputs.confinement.homeModules.default
    # ...
  ];
```

## Overview
home-manager's systemd module is, unfortunately, a strange deviation from the NixOS (or hjem, for that matter) one, that doesn't really allow adding special options to individual services. For that reason, confinement ones are split off into a `config.confinement` submodule. Individual services reside in `config.confinement.services.<name>`, where `<name>` corresponds to a `config.systemd.user.services.<name>`.

Anyway, here's a decently extensive example using [zen-browser-flake](https://github.com/0xc000022070/zen-browser-flake). More proper docs "eventually"
```nix
{
  pkgs,
  lib,
  inputs,
  ...
}:
let
  zen-browser-pkg = inputs.zen-browser.packages."${pkgs.stdenv.hostPlatform.system}".default;
in
{
  confinement.services.zen-browser = {
    enable = true;
    hardening = "strict";
    components = {
      networking.enable = true;
      graphics.enable = true;
      gpu.enable = true;
      usb.enable = true;
      gui.enable = true;
      basedirs.enable = true;
      systemInfo.enable = true;
      dbus = {
        session.enable = true;
        system.enable = true;
      };
    };
    packages = [ pkgs.coreutils-full ];
    paths = {
      bind = [
        "%E/.mozilla"
        "%h/.zen"
        "%h/downloads"
      ];
      bindReadOnly = [
        "%t/app/org.keepassxc.KeePassXC.BrowserServer"
      ];
    };
  };

  systemd.user.services.zen-browser = {
    Unit = {
      Description = "Firefox fork focusing on customizability (hardened)";
    };
    Service = {
      Type = "simple";
      ExecStart = "${lib.getExe zen-browser-pkg}";
      MemoryDenyWriteExecute = false;
      BindReadOnlyPaths = [
        "-/etc/zen"
      ];
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_NETLINK"
      ];
    };
  };
}
```

### Wishlist 
- Better DBus component, with [proxying](https://github.com/flatpak/xdg-dbus-proxy)
- More convenient ad-hoc startup for user apps, like generated .desktop files or something.
- NixOS module
- Separate module/repository of pre-hardened services 
- Potentially [smfh](https://github.com/feel-co/smfh) for service-start fs setup stuff
- CLI of some sort to ptrace applications and generate configs off the results (emphasis on *wish*list...)

### Credits
- [original confinement module](https://github.com/NixOS/nixpkgs/blob/master/nixos/modules/security/systemd-confinement.nix) - obviously
- [jail.nix](https://sr.ht/~alexdavid/jail.nix) - source of some inspiration; particularly the "combinators"

### Sloppiness?
This code is written the old-fashioned way, with caffeine and a hint of autism. No clankers allowed.

### License 
- [MIT](./LICENSE)


Running user apps in particular as a service is a bit novel, but when paired with Nix, can be pretty powerful for isolation.
