{
  config,
  pkgs,
  lib,
  ...
}:

let
  topLevelConfig = config;
  inherit (lib) types mkOption;
  inherit (types) submodule;
  utils = import ./utils.nix pkgs;

  pathSubmodule = submodule [
    {
      options = {
        source = lib.mkOption {
          type = types.nullOr types.str;
          default = null;
          description = ''
            Source path on the host.
          '';
        };
        target = lib.mkOption {
          type = types.nullOr types.str;
          default = null;
          description = ''
            Target location within the confined service's chroot

            ::: {.note}
            This path is relative to the `RootDirectory`, which confinement sets to `%t/confinement/[service name]`
            :::
          '';
        };
        parentDirectory = ""; # TODO
        init = lib.mkOption {
          type = types.bool;
          default = true;
          description = ''
            Attempt to initialize path before service start.
          '';
        };
        type = lib.mkOption {
          type = types.enum [
            "directory"
            "file"
          ];
          default = "directory";
          description = ''
            What kind of file this is.
          '';
        };
        # maybe internal?
        override = lib.mkOption {
          type = types.nullOr types.str;
          default = null;
          description = ''
            What override this path belongs to, if any
          '';
        };
        writable = lib.mkOption {
          type = types.bool;
          default = false;
          description = ''
            Whether the service is allowed to write to this path.
          '';
        };
        failable = lib.mkOption {
          type = types.bool;
          default = true;
          description = ''
            If the file is allowed to be missing or otherwise unavailable when the service starts.
          '';
        };
        parents = lib.mkOption {
          type = types.bool;
          default = true;
          description = ''
            Whether to also create the parent directories of the path.
          '';
        };
      };
    }
  ];

  pathsSubmodule = {
    init = lib.mkOption {
      type = types.listOf (types.coercedTo types.str (p: { target = p; }) pathSubmodule);
      default = [ ];
      example = [
        "%E"
        "%D"
      ];
      description = ''
        Ensure certain paths exist within the chroot before starting, and optionally make them writable.

        ::: {.note}
        Paths are relative to the `RootDirectory`, which confinement sets to `%t/confinement/<service name>`
        :::
      '';
    };
    bindReadOnly = lib.mkOption {
      type = types.listOf (types.coercedTo types.str (p: { source = p; }) pathSubmodule);
      default = [ ];
      example = [
        "%h/documents"
      ];
      description = ''
        `BindReadOnlyPaths` `[Service]` option, but also created before service start
      '';
    };
    bind = lib.mkOption {
      type = types.listOf (types.coercedTo types.str (p: { source = p; }) pathSubmodule);
      default = [ ];
      example = [
        "%h/documents"
      ];
      description = ''
        `BindPaths` `[Service]` option, but also created before service start
      '';
    };
  };

  # TODO: tests that ensure configs exist for each component and vice versa
  componentOptions =
    config:
    let
      cmp = config.components;
    in
    {
      basedirs = {
        enable = lib.mkEnableOption {
          description = ''
            general read/write access to XDG basedir locations within the service, without
            mounting the real basedirs.
          '';
        };
      };

      usb.enable = lib.mkEnableOption {
        description = ''
          access to USB devices in the confined service.
        '';
      };

      gpu.enable = lib.mkEnableOption {
        description = ''
          access to GPU devices in the confined service.

          ::: {.note}
          This does not include graphics drivers.
          :::
        '';
      };

      gui.enable = lib.mkEnableOption {
        description = ''
          binding general GUI application configs and sockets
        '';
      };

      wayland.enable = mkOption {
        description = ''
          wayland socket binding
        '';
        type = types.bool;
        default = cmp.gui.enable;
      };

      pulse.enable = lib.mkEnableOption {
        description = ''
          pulseaudio binding
        '';
      };

      pipewire.enable = lib.mkEnableOption {
        description = ''
          pipewire socket binds
        '';
      };

      gtk.enable = mkOption {
        description = ''
          GTK-related config bindings
        '';
        type = types.bool;
        default = cmp.gui.enable;
      };

      qt.enable = mkOption {
        description = ''
          QT-related config bindings
        '';
        type = types.bool;
        default = cmp.gui.enable;
      };

      icons.enable = mkOption {
        description = ''
          read access to icon directories
        '';
        type = types.bool;
        default = cmp.gui.enable;
      };

      fonts.enable = mkOption {
        description = ''
          font-related config bindings
        '';
        type = types.bool;
        default = cmp.gui.enable;
      };

      dbus.enable = lib.mkEnableOption {
        description = ''
          user dbus binding
        '';
      };

      networking.enable = lib.mkEnableOption {
        description = ''
          general IP socket binding and config mounts
        '';
      };

      timeZone.enable = lib.mkEnableOption {
        description = ''
          access to timezone information.
        '';
      };

      locale.enable = lib.mkEnableOption {
        description = ''
          access to locale information.
        '';
      };

      mime.enable = mkOption {
        description = ''
          Whether to enable the service being able to see mimeapp configuration
        '';
        type = types.bool;
        default = cmp.gui.enable;
      };
    };

  componentConfigs = config: topLevelConfig: {
    gpu = {
      Service = {
        PrivateDevices = false;
        DeviceAllow = [
          "/dev/dri"
        ];
      };
    };
    basedirs = {
      confinement.paths.init = [
        {
          target = "%E";
          writable = true;
        }
        {
          target = "%C";
          writable = true;
        }
        {
          target = "%D";
          writable = true;
        }
      ];
    };
    usb = {
      Service = {
        RestrictAddressFamilies = lib.optional (config.hardening == "strict") [ "AF_NETLINK" ];
        PrivateDevices = false;
        DeviceAllow = [
          "/dev/bus/usb"
        ];
      };
    };
    wayland = {
      Unit.After = [
        "networking.target"
      ];
      Service.BindReadOnlyPaths = [
        "%t/wayland-1"
      ];
    };
    gtk = {
      Service.BindReadOnlyPaths = [
        "-%E/gtkrc"
        "-%E/gtk-3.0"
        "-%E/gtk-4.0"
      ];
    };
    qt = {
      Service.BindReadOnlyPaths = [
        "-%E/qt6ct"
      ];
    };
    icons = {
      Service.BindReadOnlyPaths = [
        "-%D/icons"
        "-%h/.icons"
        "/run/current-system/sw/share/icons"
      ];
    };
    fonts = {
      confinement.packages =
        topLevelConfig.confinement.fonts.systemPackages ++ topLevelConfig.confinement.fonts.confPackages;
      Service.BindReadOnlyPaths = [
        "-/etc/fonts"
        "-%h/.fonts.conf"
        "-%E/fonts"
      ];
    };
    mime = {
      Service.BindReadOnlyPaths = [
        "-%E/mimeapps.list"
      ];
    };
    pipewire = {
      Service.BindReadOnlyPaths = [
        "-/run/pipewire"
        "-%t/pipewire-0"
      ];
    };
    pulse = {
      Service.BindReadOnlyPaths = [
        "-/run/pulse"
        "-%t/pulse"
      ];
    };
    networking = {
      Unit.After = [
        "networking.target"
      ];
      Service = {
        RestrictAddressFamilies = lib.optional (config.hardening == "strict") [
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
    };
    timeZone = {
      confinement.packages = [ topLevelConfig.confinement.timeZone.package ];
      Service.BindReadOnlyPaths = [
        "-/etc/localtime"
        "-/etc/zoneinfo"
      ];
    };
  };
in
{
  options.confinement = {
    fonts = {
      systemPackages = mkOption {
        description = ''
          The existing fonts from the NixOS system. (Has to be manually supplied when standalone...)
        '';
        type = types.listOf types.package;
        default = [ ];
      };
      confPackages = mkOption {
        description = ''
          The fontconfig packages from the system. (Has to be manually supplied when standalone...)
        '';
        type = types.listOf types.package;
        default = [ ];
      };
    };

    timeZone.package = mkOption {
      description = ''
        The tzdata package to use.
      '';
      type = types.package;
      default = pkgs.tzdata;
    };

    services = mkOption {
      type = types.attrsOf (
        types.submodule (
          { name, config, ... }:
          {
            options.components = componentOptions config;

            # Maybe internal?
            options.overrides = mkOption {
              type = types.attrsOf (
                types.submodule (
                  { name, config, ... }: {
                    options = {
                      confinement = {
                        paths = pathsSubmodule;
                        packages = mkOption { type = types.listOf (types.either types.package types.str); };
                      };
                      Service = mkOption {
                        type = types.anything;
                        default = { };
                      };
                      Unit = mkOption {
                        type = types.anything;
                        default = { };
                      };
                      Install = mkOption {
                        type = types.anything;
                        default = { };
                      };
                    };
                  }
                )
              );
              default = { };
              description = ''
                Attribute set of configurations defining overrides in the style of service units,
                including confinement `paths` and `packages` options.
              '';
            };

            config = lib.mkIf config.enable {
              overrides = lib.filterAttrs (name: _: config.components.${name}.enable == true) (
                componentConfigs config topLevelConfig
              );
              # TODO: ideally make the closures apart of their respective overrides
              packages = lib.concatLists [
                (lib.optionals config.graphics.enable [
                  topLevelConfig.confinement.graphics.package
                  topLevelConfig.confinement.graphics.package32
                ])
              ];
            };
          }
        )
      );
    };
  };

  config.xdg.configFile = lib.concatMapAttrs (
    name: service:
    lib.concatMapAttrs (
      oName: override:
      let
        deriv = utils.mkOverride oName override;
      in
      {
        "systemd/user/${name}.service.d/${deriv.name}".source = builtins.toString deriv;
      }
    ) service.overrides
  ) config.confinement.services;
}
