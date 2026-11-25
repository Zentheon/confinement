{
  config,
  pkgs,
  lib,
  ...
}:

let
  topLevelConfig = config;
  inherit (lib) types;
  utils = import ./utils.nix pkgs;
in
{
  options.confinement = {
    fonts = {
      systemPackages = lib.mkOption {
        description = ''
          The existing fonts from the NixOS system. (Has to be manually supplied when standalone...)
        '';
        type = types.listOf types.package;
        default = [ ];
      };
      confPackages = lib.mkOption {
        description = ''
          The fontconfig packages from the system. (Has to be manually supplied when standalone...)
        '';
        type = types.listOf types.package;
        default = [ ];
      };
    };

    timeZone.package = lib.mkOption {
      description = ''
        The tzdata package to use.
      '';
      type = types.package;
      default = pkgs.tzdata;
    };

    services = lib.mkOption {
      type = types.attrsOf (
        types.submodule (
          { name, config, ... }:
          let
            cfg = config;
          in
          {
            options.initReadOnlyBinds = lib.mkOption {
              type = types.listOf (types.str);
              default = [ ];
              description = ''
                Read-only paths that are also (attempted) to be initialized before service start
              '';
            };
            options.initBinds = lib.mkOption {
              type = types.listOf (types.str);
              default = [ ];
              description = ''
                Read-write paths that are also (attempted) to be initialized to before service start
              '';
            };

            options.usb.enable = lib.mkEnableOption {
              description = ''
                access to USB devices in the confined service.
              '';
            };

            options.gpu.enable = lib.mkEnableOption {
              description = ''
                access to GPU devices in the confined service.

                ::: {.note}
                This does not include graphics drivers.
                :::
              '';
            };

            options.gui.enable = lib.mkEnableOption {
              description = ''
                binding general GUI application configs and sockets
              '';
            };

            options.wayland.enable = lib.mkOption {
              description = ''
                wayland socket binding
              '';
              type = types.bool;
              default = cfg.gui.enable;
            };

            options.pulse.enable = lib.mkEnableOption {
              description = ''
                pulseaudio binding
              '';
            };

            options.pipewire.enable = lib.mkEnableOption {
              description = ''
                pipewire socket binds
              '';
            };

            options.gtk.enable = lib.mkOption {
              description = ''
                GTK-related config bindings
              '';
              type = types.bool;
              default = cfg.gui.enable;
            };

            options.qt.enable = lib.mkOption {
              description = ''
                QT-related config bindings
              '';
              type = types.bool;
              default = cfg.gui.enable;
            };

            options.icons.enable = lib.mkOption {
              description = ''
                read access to icon directories
              '';
              type = types.bool;
              default = cfg.gui.enable;
            };

            options.fonts.enable = lib.mkOption {
              description = ''
                font-related config bindings
              '';
              type = types.bool;
              default = cfg.gui.enable;
            };

            options.dbus.enable = lib.mkEnableOption {
              description = ''
                user dbus binding
              '';
            };

            options.networking.enable = lib.mkEnableOption {
              description = ''
                general IP socket binding and config mounts
              '';
            };

            options.timeZone.enable = lib.mkEnableOption {
              description = ''
                access to timezone information.
              '';
            };

            options.locale.enable = lib.mkEnableOption {
              description = ''
                access to locale information.
              '';
            };

            options.mime.enable = lib.mkOption {
              description = ''
                Whether to enable the service being able to see mimeapp configuration
              '';
              type = types.bool;
              default = cfg.gui.enable;
            };

            # Maybe internal?
            options.overrides = lib.mkOption {
              # type = types.listOf types.package;
              default = [ ];
              description = ''
                The list of override "packages" as single-file store paths.
              '';
            };

            config = lib.mkIf cfg.enable {
              # TODO: ideally make the closures apart of their respective overrides
              packages = lib.concatLists [
                (lib.optionals cfg.graphics.enable [
                  topLevelConfig.confinement.graphics.package
                  topLevelConfig.confinement.graphics.package32
                ])
                (lib.optional cfg.timeZone.enable topLevelConfig.confinement.timeZone.package)
                (lib.optionals cfg.fonts.enable (
                  topLevelConfig.confinement.fonts.systemPackages ++ topLevelConfig.confinement.fonts.confPackages
                ))
              ];
              overrides = lib.concatLists [
                (lib.optional cfg.gpu.enable (
                  utils.mkOverride "gpu" {
                    Service = {
                      PrivateDevices = false;
                      DeviceAllow = [
                        "/dev/dri"
                      ];
                    };
                  }
                ))
                (lib.optional cfg.usb.enable (
                  utils.mkOverride "usb" {
                    Service = {
                      RestrictAddressFamilies = lib.optional (cfg.hardening == "strict") [ "AF_NETLINK" ];
                      PrivateDevices = false;
                      DeviceAllow = [
                        "/dev/bus/usb"
                      ];
                    };
                  }
                ))
                (lib.optional cfg.wayland.enable (
                  utils.mkOverride "wayland" {
                    Unit.After = [
                      "networking.target"
                    ];
                    Service.BindReadOnlyPaths = [
                      "%t/wayland-1"
                    ];
                  }
                ))
                (lib.optional cfg.gtk.enable (
                  utils.mkOverride "gtk" {
                    Service.BindReadOnlyPaths = [
                      "-%E/gtkrc"
                      "-%E/gtk-3.0"
                      "-%E/gtk-4.0"
                    ];
                  }
                ))
                (lib.optional cfg.qt.enable (
                  utils.mkOverride "qt" {
                    Service.BindReadOnlyPaths = [
                      "-%E/qt6ct"
                    ];
                  }
                ))
                (lib.optional cfg.icons.enable (
                  utils.mkOverride "icons" {
                    Service.BindReadOnlyPaths = [
                      "-%D/icons"
                      "-%h/.icons"
                      "/run/current-system/sw/share/icons"
                    ];
                  }
                ))
                (lib.optional cfg.fonts.enable (
                  utils.mkOverride "fonts" {
                    Service.BindReadOnlyPaths = [
                      "-/etc/fonts"
                      "-%h/.fonts.conf"
                      "-%E/fonts"
                    ];
                  }
                ))
                (lib.optional cfg.mime.enable (
                  utils.mkOverride "mime" {
                    Service.BindReadOnlyPaths = [
                      "-%E/mimeapps.list"
                    ];
                  }
                ))
                (lib.optional cfg.pipewire.enable (
                  utils.mkOverride "pipewire" {
                    Service.BindReadOnlyPaths = [
                      "-/run/pipewire"
                      "-%t/pipewire-0"
                    ];
                  }
                ))
                (lib.optional cfg.pulse.enable (
                  utils.mkOverride "pulse" {
                    Service.BindReadOnlyPaths = [
                      "-/run/pulse"
                      "-%t/pulse"
                    ];
                  }
                ))
                (lib.optional cfg.networking.enable (
                  utils.mkOverride "networking" {
                    Unit.After = [
                      "networking.target"
                    ];
                    Service = {
                      RestrictAddressFamilies = lib.optional (cfg.hardening == "strict") [
                        "AF_INET"
                        "AF_INET6"
                      ];
                      BindReadOnlyPaths = [
                        "/etc/ssl/certs/ca-certificates.crt"
                        "-/etc/ssl/certs/ca-bundle.crt"
                        "-/etc/resolv.conf"
                        "-/etc/nsswitch.conf"
                        "-/etc/host.conf"
                        "-/etc/hosts"
                      ];
                    };
                  }
                ))
                (lib.optional cfg.timeZone.enable (
                  utils.mkOverride "timezone" {
                    Service.BindReadOnlyPaths = [
                      "-/etc/localtime"
                      "-/etc/zoneinfo"
                    ];
                  }
                ))
              ];
            };
          }
        )
      );
    };
  };

  # 4: convert the list into the final attrset
  config.xdg.configFile = lib.listToAttrs (
    # 3: concat lists into [ { name, value } ]
    lib.concatLists (
      # 1: mapping user services to a list
      lib.mapAttrsToList (
        name: cfg:
        # 2: mapping each service's confinement overrides to a list of attrs. Atp the type looks like:
        # [ [ { name, value } ] ]
        # lib.optionals cfg.enable (
        lib.map (override: {
          name = "systemd/user/${name}.service.d/${override.name}";
          value = {
            source = builtins.toString override;
          };
        }) cfg.overrides
        # )
      ) config.confinement.services
    )
  );
}
