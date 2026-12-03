{
  config,
  pkgs,
  lib,
  ...
}:
let
  # topLevelConfig = config;

  inherit (lib)
    types
    mkOption
    mkEnableOption
    optional
    optionals
    concatLists
    ;
  inherit (types)
    listOf
    bool
    str
    package
    ;

  components =
    name:
    let
      cfg = config.confinement.services.${name};
      # unit = config.systemd.services.${name};
    in
    {
      # ==============
      # || Hardware ||
      # ==============

      usb = {
        opt = {
          enable = mkEnableOption {
            description = ''
              access to USB devices in the confined service.
            '';
          };
        };
        override = self: {
          Service = {
            RestrictAddressFamilies = optional (cfg.hardening == "strict") [ "AF_NETLINK" ];
            PrivateDevices = false;
            DeviceAllow = [
              "/dev/bus/usb"
            ];
          };
        };
      };

      graphics = {
        opt = {
          enable = mkEnableOption {
            description = ''
              hardware accelerated graphics drivers.

              This is required to allow most graphical applications and
              environments to use hardware rendering, video encode/decode
              acceleration, etc.
            '';
          };

          enable32Bit = mkEnableOption {
            description = ''
              32-bit drivers on 64-bit systems, for 32-bit application emulation (such as Wine).
            '';
          };

          package = mkOption {
            description = ''
              The package that provides the default driver set.
            '';
            type = package;
            default = config.confinement.graphics.package;
          };

          package32 = mkOption {
            description = ''
              The package that provides the 32-bit driver set.
            '';
            type = package;
            default = config.confinement.graphics.package32;
          };

          extraPackages = mkOption {
            description = ''
              Additional packages to add to the default graphics driver lookup path.
              This can be used to add OpenCL drivers, VA-API/VDPAU drivers, etc.

              ::: {.note}
              intel-media-driver supports hardware Broadwell (2014) or newer. Older hardware should use the mostly unmaintained intel-vaapi-driver driver.
              :::
            '';
            type = listOf package;
            default = [ ];
            example = lib.literalExpression "with pkgs; [ intel-media-driver intel-ocl intel-vaapi-driver ]";
          };

          extraPackages32 = mkOption {
            description = ''
              Additional packages to add to 32-bit graphics driver lookup path on 64-bit systems.
              Used when {option}`enable32Bit` is set. This can be used to add OpenCL drivers, VA-API/VDPAU drivers, etc.

              ::: {.note}
              intel-media-driver supports hardware Broadwell (2014) or newer. Older hardware should use the mostly unmaintained intel-vaapi-driver driver.
              :::
            '';
            type = listOf package;
            default = [ ];
            example = lib.literalExpression "with pkgs.pkgsi686Linux; [ intel-media-driver intel-vaapi-driver ]";
          };

          packages = mkOption {
            description = ''
              complete list of graphical packages to use in the built env.
            '';
            type = listOf package;
            default = [ ];
          };
        };
        override =
          self:
          let
            graphicsPackages = optionals self.enable ([ self.package ] ++ self.extraPackages);
            graphicsPackages32 = optionals self.enable32Bit ([ self.package32 ] ++ self.extraPackages32);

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
              optional cfg.components.graphics.enable "${driversEnv}:/run/opengl-driver"
              ++ optional cfg.components.graphics.enable32Bit "${driversEnv32}:/run/opengl-driver32";
          };
      };

      gpu = {
        opt = {
          enable = mkEnableOption {
            description = ''
              access to GPU devices in the confined service.

              ::: {.note}
              This does not include graphics drivers.
              :::
            '';
          };
        };
        override = self: {
          Service = {
            PrivateDevices = false;
            DeviceAllow = [
              "/dev/dri"
            ];
            PassEnvironment = [ "AMD_VULKAN_ICD" ];
          };
        };
      };

      # =============
      # || Network ||
      # =============

      networking = {
        opt = {
          enable = mkEnableOption {
            description = ''
              general IP socket binding and config mounts
            '';
          };
        };
        override = self: {
          Unit.After = [
            "networking.target"
          ];
          Service = {
            RestrictAddressFamilies = optional (cfg.hardening == "strict") [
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
      };

      ssh-agent = {
        opt = {
          enable = mkEnableOption {
            description = ''
              general IP socket binding and config mounts
            '';
          };
          socket = mkOption {
            description = ''
              Path pointing to the ssh agent socket.
            '';
            type = str;
            default = "%t/ssh-agent";
          };
        };
        override = self: {
          Service = {
            BindReadOnlyPaths = [ self.socket ];
            Environment = {
              "SSH_AUTH_SOCK" = self.socket;
            };
          };
        };
      };

      # ===================
      # || Streams/Audio ||
      # ===================

      pulse = {
        opt = {
          enable = mkEnableOption {
            description = ''
              pulseaudio binding
            '';
          };
        };
        override = self: {
          Service.BindReadOnlyPaths = [
            "-/run/pulse"
            "-%t/pulse"
          ];
        };
      };

      pipewire = {
        opt = {
          enable = mkEnableOption {
            description = ''
              pipewire socket binds
            '';
          };
        };
        override = self: {
          Service.BindReadOnlyPaths = [
            "-/run/pipewire"
            "-%t/pipewire-0"
          ];
        };
      };

      # =========
      # || GUI ||
      # =========

      gui = {
        opt = {
          enable = mkEnableOption {
            description = ''
              binding general GUI application configs and sockets
            '';
          };
        };
        override = self: { };
      };

      wayland = {
        opt = {
          enable = mkOption {
            description = ''
              wayland socket binding
            '';
            type = bool;
            default = cfg.components.gui.enable;
          };
        };
        override = self: {
          Unit.After = [
            "graphical.target"
          ];
          Service = {
            BindReadOnlyPaths = [
              "%t/wayland-1"
            ];
            PassEnvironment = [
              "XCURSOR_SIZE"
              "DISPLAY"
              "WAYLAND_DISPLAY"
            ];
          };
        };
      };

      xorg = {
        opt = {
          enable = mkOption {
            description = ''
              giving the service access to the X11 instance.

              ::: {.note}
              exposing X11 itself isn't very safe. If on Wayland, prefer xwayland-satellite (todo)
              :::
            '';
            type = bool;
            default = false;
          };
        };
        override = self: {
          Unit.After = [
            "graphical.target"
          ];
          Service = {
            BindReadOnlyPaths = [
              "/tmp/.X11-unix"
            ];
            PassEnvironment = [
              "XCURSOR_SIZE"
              "DISPLAY"
            ];
          };
        };
      };

      gtk = {
        opt = {
          enable = mkOption {
            description = ''
              GTK-related config bindings
            '';
            type = bool;
            default = cfg.components.gui.enable;
          };
        };
        override = self: {
          Service = {
            BindReadOnlyPaths = [
              "-%E/gtkrc"
              "-%E/gtk-3.0"
              "-%E/gtk-4.0"
            ];
            PassEnvironment = [
              "GTK_PATH"
            ];
          };
        };
      };

      qt = {
        opt = {
          enable = mkOption {
            description = ''
              QT-related config bindings
            '';
            type = bool;
            default = cfg.components.gui.enable;
          };
        };
        override = self: {
          Service = {
            BindReadOnlyPaths = [
              "-%E/qt6ct"
            ];
            PassEnvironment = [
              "QT_QPA_PLATFORM"
              "QT_QPA_PLATFORMTHEME"
              "QT_QPA_PLATFORMTHEME_QT6"
            ];
          };
        };
      };

      icons = {
        opt = {
          enable = mkOption {
            description = ''
              read access to icon directories
            '';
            type = bool;
            default = cfg.components.gui.enable;
          };
        };
        override = self: {
          Service.BindReadOnlyPaths = [
            "-%D/icons"
            "-%h/.icons"
            "/run/current-system/sw/share/icons"
          ];
        };
      };

      fonts = {
        opt = {
          enable = mkOption {
            description = ''
              font-related config bindings
            '';
            type = bool;
            default = cfg.components.gui.enable;
          };
        };
        override = self: {
          confinement.packages =
            config.confinement.fonts.systemPackages ++ config.confinement.fonts.confPackages;
          Service.BindReadOnlyPaths = [
            "-/etc/fonts"
            "-%h/.fonts.conf"
            "-%E/fonts"
          ];
        };
      };

      # ==========
      # || DBus ||
      # ==========

      dbus = {
        opt = {
          enable = mkOption {
            type = bool;
            default = cfg.components.dbus.session.enable || cfg.components.dbus.system.enable;
            description = ''
              Whether to enable dbus access for the service.

              ::: {.note}
              This option does nothing by itself, and is `true` when either {option}`session.enable` or {option}`system.enable` are.
              :::
            '';
          };
          session.enable = mkEnableOption {
            description = ''
              access to the session/user dbus.
            '';
          };
          system.enable = mkEnableOption {
            description = ''
              access to the system bus socket.
            '';
          };
        };
        override = self: {
          Service = {
            BindReadOnlyPaths = (
              (optional self.session.enable "%t/bus")
              ++ (optional self.session.enable "/run/dbus/system_bus_socket")
            );
            PassEnvironment = (optional self.session.enable "DBUS_SESSION_BUS_ADDRESS");
          };
        };
      };

      # ============
      # || System ||
      # ============

      systemInfo = {
        opt = {
          enable = mkEnableOption {
            description = ''
              access to mostly benign system information like locale and OS type.
            '';
          };
        };
        override = self: {
          Service.BindReadOnlyPaths = [
            "-/etc/os-release"
          ];
        };
      };

      timeZone = {
        opt = {
          enable = mkOption {
            description = ''
              Whether to enable access to timezone information.
            '';
            type = bool;
            default = cfg.components.systemInfo.enable;
          };
        };
        override =
          self:
          let
            pkg = config.confinement.timeZone.package;
          in
          {
            confinement.packages = [ pkg ];
            Service = {
              BindReadOnlyPaths = [
                "-/etc/localtime"
                "-/etc/zoneinfo"
              ];
              Environment = {
                TZDIR = "${pkg}/share/zoneinfo";
              };
            };
          };
      };

      locale = {
        opt = {
          enable = mkOption {
            type = bool;
            default = cfg.components.systemInfo.enable;
            description = ''
              Whether to enable access to `locale.conf`.
            '';
          };
        };
        override = self: {
          confinement.paths.bindReadOnly = [ "/etc/locale.conf" ];
          Service = {
            PassEnvironment = [
              "LOCALE_ARCHIVE"
            ];
          };
        };
      };

      # =========
      # || XDG ||
      # =========

      basedirs = {
        opt = {
          enable = mkEnableOption {
            description = ''
              general read/write access to XDG basedir locations within the service, without
              mounting the real basedirs.
            '';
          };
        };
        override = self: {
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
          Service = {
            PassEnvironment = [
              "XDG_DATA_DIRS"
              "XDG_DATA_HOME"
              "XDG_CACHE_HOME"
              "XDG_CONFIG_DIRS"
            ];
          };
        };
      };

      mime = {
        opt = {
          enable = mkOption {
            description = ''
              Whether to enable the service being able to see mimeapp configuration
            '';
            type = bool;
            default = cfg.components.gui.enable;
          };
        };
        override = self: {
          Service.BindReadOnlyPaths = [
            "-%E/mimeapps.list"
          ];
        };
      };
    };
in
{
  options.confinement = {
    graphics = {
      enable = mkEnableOption {
        description = ''
          hardware accelerated graphics drivers.

          Drivers are discovered and mounted from `/run/opengl-driver` unless {option}`useCustomDrivers` is enabled.

          This is required to allow most graphical applications and
          environments to use hardware rendering, video encode/decode
          acceleration, etc.
        '';
      };
      package = mkOption {
        description = ''
          The package that provides the default driver set. Used when {option}`enable` and {option}`useCustomDrivers` are enabled.
        '';
        type = package;
        default = pkgs.mesa;
      };

      package32 = mkOption {
        description = ''
          The package that provides the 32-bit driver set. Used when {option}`enable32Bit` and {option}`useCustomDrivers` are enabled.
        '';
        type = package;
        default = pkgs.mesa;
      };
    };

    fonts = {
      systemPackages = mkOption {
        description = ''
          The existing fonts from the NixOS system. (Has to be manually supplied when standalone...)
        '';
        type = types.listOf package;
        default = [ ];
      };
      confPackages = mkOption {
        description = ''
          The fontconfig packages from the system. (Has to be manually supplied when standalone...)
        '';
        type = types.listOf package;
        default = [ ];
      };
    };

    timeZone.package = mkOption {
      description = ''
        The tzdata package to use.
      '';
      type = package;
      default = pkgs.tzdata;
    };

    services = mkOption {
      type = types.attrsOf (
        types.submodule (
          { name, config, ... }:
          {
            options.components = lib.mapAttrs (name: cmp: cmp.opt) (components name);

            config = lib.mkIf config.enable {
              overrides =
                let
                  # Condense enabled components
                  filtered = lib.filterAttrs (name: _: config.components.${name}.enable == true) (components name);
                in
                # Build the overrides
                lib.mapAttrs (name: component: component.override config.components.${name}) filtered;
            };
          }
        )
      );
    };
  };

  config.assertions = concatLists (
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
      optionals cfg.confinement.enable or false [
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
