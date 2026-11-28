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

      graphics = {
        enable = lib.mkEnableOption {
          description = ''
            hardware accelerated graphics drivers.

            This is required to allow most graphical applications and
            environments to use hardware rendering, video encode/decode
            acceleration, etc.
          '';
        };

        enable32Bit = lib.mkEnableOption {
          description = ''
            32-bit drivers on 64-bit systems, for 32-bit application emulation (such as Wine).
          '';
        };

        package = lib.mkOption {
          description = ''
            The package that provides the default driver set.
          '';
          type = types.package;
          default = topLevelConfig.confinement.graphics.package;
        };

        package32 = lib.mkOption {
          description = ''
            The package that provides the 32-bit driver set.
          '';
          type = types.package;
          default = topLevelConfig.confinement.graphics.package32;
        };

        extraPackages = lib.mkOption {
          description = ''
            Additional packages to add to the default graphics driver lookup path.
            This can be used to add OpenCL drivers, VA-API/VDPAU drivers, etc.

            ::: {.note}
            intel-media-driver supports hardware Broadwell (2014) or newer. Older hardware should use the mostly unmaintained intel-vaapi-driver driver.
            :::
          '';
          type = lib.types.listOf lib.types.package;
          default = [ ];
          example = lib.literalExpression "with pkgs; [ intel-media-driver intel-ocl intel-vaapi-driver ]";
        };

        extraPackages32 = lib.mkOption {
          description = ''
            Additional packages to add to 32-bit graphics driver lookup path on 64-bit systems.
            Used when {option}`enable32Bit` is set. This can be used to add OpenCL drivers, VA-API/VDPAU drivers, etc.

            ::: {.note}
            intel-media-driver supports hardware Broadwell (2014) or newer. Older hardware should use the mostly unmaintained intel-vaapi-driver driver.
            :::
          '';
          type = lib.types.listOf lib.types.package;
          default = [ ];
          example = lib.literalExpression "with pkgs.pkgsi686Linux; [ intel-media-driver intel-vaapi-driver ]";
        };

        packages = lib.mkOption {
          description = ''
            complete list of graphical packages to use in the built env.
          '';
          type = lib.types.listOf lib.types.package;
          default = [ ];
        };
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
    graphics =
      let
        cfg = config.components.graphics;

        graphicsPackages = lib.optionals cfg.enable ([ cfg.package ] ++ cfg.extraPackages);
        graphicsPackages32 = lib.optionals cfg.enable32Bit ([ cfg.package32 ] ++ cfg.extraPackages32);

        driversEnv = pkgs.buildEnv {
          name = "graphics-drivers";
          paths = graphicsPackages;
        };
        driversEnv32 = pkgs.buildEnv {
          name = "graphics-drivers-32bit";
          paths = graphicsPackages32;
        };
      in
      {
        confinement.packages = graphicsPackages ++ graphicsPackages32;
        Service.BindReadOnlyPaths =
          lib.optional config.components.graphics.enable "${driversEnv}:/run/opengl-driver"
          ++ lib.optional config.components.graphics.enable32Bit "${driversEnv32}:/run/opengl-driver32";
      };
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
    graphics = {
      enable = lib.mkEnableOption {
        description = ''
          hardware accelerated graphics drivers.

          Drivers are discovered and mounted from `/run/opengl-driver` unless {option}`useCustomDrivers` is enabled.

          This is required to allow most graphical applications and
          environments to use hardware rendering, video encode/decode
          acceleration, etc.
        '';
      };
      package = lib.mkOption {
        description = ''
          The package that provides the default driver set. Used when {option}`enable` and {option}`useCustomDrivers` are enabled.
        '';
        type = types.package;
        default = pkgs.mesa;
      };

      package32 = lib.mkOption {
        description = ''
          The package that provides the 32-bit driver set. Used when {option}`enable32Bit` and {option}`useCustomDrivers` are enabled.
        '';
        type = types.package;
        default = pkgs.mesa;
      };
    };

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

  config.assertions = lib.concatLists (
    lib.mapAttrsToList (
      name: cfg:
      let
        graphics = cfg.components.graphics;

        whatOpt =
          optName:
          "The option `confinement.graphics.${optName}` for"
          + " service '${name}' is enabled in conjunction with"
          + " 'confinement.enable'";
      in
      lib.optionals cfg.confinement.enable or false [
        {
          assertion = graphics.enable32Bit -> pkgs.stdenv.hostPlatform.isx86_64;
          message = "${whatOpt "enable32Bit"} is only supported on an x86_64 system.";
        }
        {
          # TODO: only check in a NixOS env
          assertion =
            graphics.enable32Bit -> (config.boot.kernelPackages.kernel.features.ia32Emulation or false);
          message = "${whatOpt "enable32Bit"} requires a kernel that supports 32-bit emulation";
        }
      ]
    ) config.confinement.services
  );
}
