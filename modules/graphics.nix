{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) types;

  topLevelConfig = config;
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

    services = lib.mkOption {
      type = types.attrsOf (
        types.submodule (
          { name, config, ... }: {
            options.graphics = {
              enable = lib.mkEnableOption {
                description = ''
                  hardware accelerated graphics drivers.

                  Drivers are discovered and mounted from `/run/opengl-driver` unless {option}`useCustomDrivers` is enabled.

                  This is required to allow most graphical applications and
                  environments to use hardware rendering, video encode/decode
                  acceleration, etc.
                '';
              };

              enable32Bit = lib.mkEnableOption {
                description = ''
                  32-bit drivers on 64-bit systems, for 32-bit application emulation (such as Wine).

                  Drivers are discovered and mounted from `/run/opengl-driver32` unless {option}`useCustomDrivers` is enabled.
                '';
              };

              package = lib.mkOption {
                description = ''
                  The package that provides the default driver set. Used when {option}`enable` and {option}`useCustomDrivers` are enabled.
                '';
                type = types.package;
                default = topLevelConfig.confinement.graphics.package;
              };

              package32 = lib.mkOption {
                description = ''
                  The package that provides the 32-bit driver set. Used when {option}`enable32Bit` and {option}`useCustomDrivers` are enabled.
                '';
                type = types.package;
                default = topLevelConfig.confinement.graphics.package32;
              };

              extraPackages = lib.mkOption {
                description = ''
                  Additional packages to add to the default graphics driver lookup path.
                  This can be used to add OpenCL drivers, VA-API/VDPAU drivers, etc.

                  Used when {option}`enable` and {option}`useCustomDrivers` are enabled.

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

                  Used when {option}`enable32Bit` and {option}`useCustomDrivers` are enabled.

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

            config =
              let
                graphics = config.graphics;

                graphicsPackages = lib.optionals graphics.enable ([ graphics.package ] ++ graphics.extraPackages);
                graphicsPackages32 = lib.optionals graphics.enable32Bit (
                  [ graphics.package32 ] ++ graphics.extraPackages32
                );

                driversEnv = pkgs.buildEnv {
                  name = "graphics-drivers";
                  paths = graphicsPackages;
                };
                driversEnv32 = pkgs.buildEnv {
                  name = "graphics-drivers-32bit";
                  paths = graphicsPackages32;
                };

                graphicsDriver =
                  pkgs.runCommand "confinement-graphics-override.conf"
                    {
                      driversEnv = "${driversEnv}";
                      driversEnv32 = "${driversEnv32}";

                      enable = graphics.enable;
                      enable32Bit = graphics.enable32Bit;
                    }
                    ''
                      echo '[Service]' > "$out"
                      # Easier to just make a bind mount instead of trying to symlink to the driver env
                      # from inside the chroot. The symlinks within will just point to the service's store
                      if ($enable32Bit); then
                        echo "BindReadOnlyPaths=$driversEnv:/run/opengl-driver" >> "$out"
                      fi
                      if ($enable); then
                        echo "BindReadOnlyPaths=$driversEnv32:/run/opengl-driver32" >> "$out"
                      fi
                    '';
              in
              lib.mkIf (config.graphics.enable || graphics.enable32Bit) {
                overrides = [ graphicsDriver ];
                packages = graphicsPackages ++ graphicsPackages32;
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
        graphics = cfg.graphics;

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
          assertion =
            graphics.enable32Bit -> (config.boot.kernelPackages.kernel.features.ia32Emulation or false);
          message = "${whatOpt "enable32Bit"} requires a kernel that supports 32-bit emulation";
        }
      ]
    ) config.confinement.services
  );
}
