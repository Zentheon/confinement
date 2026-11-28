{
  config,
  pkgs,
  lib,
  ...
}:
let
  topLevelConfig = config;

  inherit (lib) types mkOption mkEnableOption;

  # TODO: tests that ensure configs exist for each component and vice versa
  mkComponentOpts =
    config:
    let
      cmp = config.components;
    in
    {
      basedirs = {
        enable = mkEnableOption {
          description = ''
            general read/write access to XDG basedir locations within the service, without
            mounting the real basedirs.
          '';
        };
      };

      usb.enable = mkEnableOption {
        description = ''
          access to USB devices in the confined service.
        '';
      };

      gpu.enable = mkEnableOption {
        description = ''
          access to GPU devices in the confined service.

          ::: {.note}
          This does not include graphics drivers.
          :::
        '';
      };

      gui.enable = mkEnableOption {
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

      pulse.enable = mkEnableOption {
        description = ''
          pulseaudio binding
        '';
      };

      pipewire.enable = mkEnableOption {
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

      dbus.enable = mkEnableOption {
        description = ''
          user dbus binding
        '';
      };

      networking.enable = mkEnableOption {
        description = ''
          general IP socket binding and config mounts
        '';
      };

      timeZone.enable = mkEnableOption {
        description = ''
          access to timezone information.
        '';
      };

      locale.enable = mkEnableOption {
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

  mkComponentCfg = config: topLevelConfig: {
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

    services = lib.mkOption {
      type = types.attrsOf (
        types.submodule (
          { name, config, ... }: {
            options.components = mkComponentOpts config;

            config = lib.mkIf config.enable {
              overrides = lib.filterAttrs (name: _: config.components.${name}.enable == true) (
                mkComponentCfg config topLevelConfig
              );
            };
          }
        )
      );
    };
  };
}
