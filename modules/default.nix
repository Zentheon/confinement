{ compat, ... }:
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
  inherit (import ./types.nix pkgs) mkPathOpts;

  utils = import ./utils.nix pkgs;
in
{
  imports = [
    ./components.nix
  ];

  options.confinement.services = lib.mkOption {
    type = types.attrsOf (
      types.submodule (
        { name, config, ... }: {
          options.enable = lib.mkEnableOption {
            description = ''
              bind-mounting all the required runtime store paths for this service into a
              `tmpfs`-based {manpage}`chroot(2)`.
            '';
          };

          options.rootDirectory = lib.mkOption {
            description = ''
              The path that will be the used as the service's chroot.
            '';
            type = types.str;
            default = "%t/confinement/${name}.service";
          };

          options.bindEntireStore = lib.mkEnableOption {
            description = ''
              mounting the entire Nix store into the service's chroot. Useful for debugging, or when some sort of tty is exposed.
            '';
          };

          options.fullUnit = lib.mkEnableOption {
            description = ''
              the inclusion of all closures present in the systemd unit file into the
              chroot, instead of just the dependencies for the executables.

              ::: {.warning}
              While it may be tempting to just enable this option to
              make things work quickly, please be aware that this might add paths
              to the closure of the chroot that you didn't anticipate. It's better
              to use {option}`confinement.packages` to **explicitly** add additional store paths to the
              chroot.
              :::
            '';
          };

          options.packages = lib.mkOption {
            type = types.listOf (types.either types.str types.package);
            default = [ ];
            description =
              let
                mkScOption = optName: "{option}`Service.${optName}`";
              in
              ''
                Additional packages or strings with context to add to the closure of
                the chroot. By default, this includes all the packages from the
                ${
                  lib.concatMapStringsSep ", " mkScOption [
                    "ExecReload"
                    "ExecStartPost"
                    "ExecStartPre"
                    "ExecStop"
                    "ExecStopPost"
                  ]
                } and ${mkScOption "ExecStart"} options. If you want to have all the
                dependencies of this systemd unit, you can use
                {option}`confinement.fullUnit`.

                ::: {.note}
                The store paths listed in {option}`path` are
                **not** included in the closure as
                well as paths from other options except those listed
                above.
                :::
              '';
          };

          options.hardening = lib.mkOption {
            description = ''
              basic hardening settings.

              Many of these options are either redundant (due to the chroot or other related settings)
              or don't have a significant impact, but will add more green to the output of
              `systemd-analyze security <unit name>`

              Certain options that do tend to cause breakage (such as `MemoryDenyWriteExecute` when `strict`) should
              be disabled explicitly.

              ::: {.note}
              Some hardening-related settings are already implied by confinement itself, and `confinement.mode`.
              :::
            '';
            type = types.enum [
              "default"
              "strict"
            ];
            default = "default";
          };

          options.shPackage = lib.mkOption {
            type = types.nullOr types.package;
            # should find actual default
            # toplevelConfig.environment.binsh;
            default = pkgs.bash;
            description = ''
              The program to make available as {file}`/bin/sh` inside
              the chroot. If this is set to `null`, no
              {file}`/bin/sh` is provided at all.

              This is useful for some applications, which for example use the
              {manpage}`system(3)` library function to execute commands.
            '';
          };

          options.mode = lib.mkOption {
            type = types.enum [
              "full-apivfs"
              "chroot-only"
            ];
            default = "full-apivfs";
            description = ''
              The value `full-apivfs` (the default) sets up
              private {file}`/dev`, {file}`/proc`,
              {file}`/sys`, {file}`/tmp` and {file}`/var/tmp` file systems
              in a separate user name space.

              If this is set to `chroot-only`, only the file
              system name space is set up along with the call to
              {manpage}`chroot(2)`.

              In all cases, unless `Service.PrivateTmp=true` is set,
              both {file}`/tmp` and {file}`/var/tmp` paths are added to `InaccessiblePaths=`.
              This is to overcome options like `DynamicUser=true`
              implying `PrivateTmp=true` without letting it being turned off.
              Beware however that giving processes the `CAP_SYS_ADMIN` and `@mount` privileges
              can let them undo the effects of `InaccessiblePaths=`.

              ::: {.note}
              This doesn't cover network namespaces and is solely for
              file system level isolation.
              :::
            '';
          };

          options.paths = mkPathOpts;

          # Maybe internal?
          options.overrides = mkOption {
            type = types.attrsOf (
              types.submodule (
                { name, config, ... }: {
                  options = {
                    confinement = {
                      paths = mkPathOpts;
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

          config =
            let
              unit = topLevelConfig.systemd.user.services.${name};
            in
            lib.mkIf config.enable {
              packages =
                let
                  execOpts = [
                    "ExecReload"
                    "ExecStart"
                    "ExecStartPost"
                    "ExecStartPre"
                    "ExecStop"
                    "ExecStopPost"
                  ];
                  execPkgs = lib.concatMap (
                    opt:
                    let
                      isSet = unit.${compat.serviceKey} ? ${opt};
                    in
                    lib.flatten (lib.optional (isSet) unit.${compat.serviceKey}.${opt})
                  ) execOpts;
                  unitAttrs = topLevelConfig.systemd.user.units."${name}.service";
                  allPkgs = lib.singleton (builtins.toJSON unitAttrs);
                  unitPkgs = if config.fullUnit then allPkgs else execPkgs;
                in
                unitPkgs ++ lib.optional (config.shPackage != null) config.shPackage;
              overrides = lib.mkIf (!config.bindEntireStore) {
                "${name}-closure" = {
                  confinement.packages = config.packages;
                };
              };
            };
        }
      )
    );
  };

  config.assertions = lib.concatLists (
    lib.mapAttrsToList (
      name: cfg:
      let
        whatOpt =
          optName:
          "The 'Service' option '${optName}' for"
          + " service '${name}' is enabled in conjunction with"
          + " 'confinement.enable'";
      in
      lib.optionals cfg.enable [
        {
          assertion = !config.systemd.user.services.${name}.Service.RootDirectoryStartOnly or false;
          message =
            "${whatOpt "RootDirectoryStartOnly"}, but right now systemd"
            + " doesn't support restricting bind-mounts to 'ExecStart'."
            + " Please either define a separate service or find a way to run"
            + " commands other than ExecStart within the chroot.";
        }
      ]
    ) config.confinement.services
  );

  config.systemd.user.services = lib.concatMapAttrs (
    name: config:
    let
      unit = topLevelConfig.systemd.user.services.${name};
      wantsAPIVFS = lib.mkDefault (config.mode == "full-apivfs");
    in
    {
      "${name}-prestart" = {
        Unit = {
          Description = "Confinement environment setup for ${name}";
          PartOf = [
            "${name}.service"
          ];
          Before = [
            "${name}.service"
          ];
        };
        Service = {
          Type = "oneshot";
          ExecStart = [
            "${pkgs.coreutils}/bin/mkdir -p ${config.rootDirectory}"
          ]
          ++ utils.mkPrestartExec name config;
        };
        Install = {
          RequiredBy = [
            "${name}.service"
          ];
        };
      };
      ${name} = {
        Service = {
          RootDirectory = config.rootDirectory;
          RuntimeDirectory = [ "confinement/%n" ];
          InaccessiblePaths = [
            "-+/run/confinement/%n"
          ]
          # If DynamicUser= is enabled, PrivateTmp=true is implied (and cannot be turned off).
          # so disable them unless PrivateTmp=true is explicitely set.
          #
          # note: DynamicUser is incompatible with user services
          # ++ lib.optionals (!unit.Service.PrivateTmp) [ #FIXME: infinite recursion
          #   "-+/tmp"
          #   "-+/var/tmp"
          # ]
          ;

          ReadWritePaths = utils.mkReadWritePaths name config.paths.init;
          BindPaths = utils.mkBindPaths name config.paths.bind;
          BindReadOnlyPaths = lib.concatLists [
            (lib.optional (config.shPackage != null) "${lib.getExe config.shPackage}:/bin/sh")
            (lib.optional (config.bindEntireStore) builtins.storeDir)
            (utils.mkBindPaths name config.paths.bindReadOnly)
          ];

          # https://github.com/NixOS/nixpkgs/issues/14645 is a future attempt
          # to change some of these to default to true.
          #
          # If we run in chroot-only mode, having something like PrivateDevices
          # set to true by default will mount /dev within the chroot, whereas
          # with "chroot-only" it's expected that there are no /dev, /proc and
          # /sys file systems available.
          #
          # However, if this suddenly becomes true, the attack surface will
          # increase, so let's explicitly set these options to true/false
          # depending on the mode.
          MountAPIVFS = wantsAPIVFS;
          PrivateDevices = wantsAPIVFS;
          PrivateTmp = wantsAPIVFS;
          PrivateMounts = lib.mkDefault true;
          PrivateUsers = wantsAPIVFS;
          ProtectControlGroups = wantsAPIVFS;
          ProtectKernelModules = wantsAPIVFS;
          ProtectKernelTunables = wantsAPIVFS;
        }
        // lib.optionalAttrs (config.hardening == "strict") {
          ReadOnlyPaths = [ "+/" ];
          RestrictNamespaces = lib.mkDefault true;
          RestrictRealtime = lib.mkDefault true;
          RestrictSUIDSGID = lib.mkDefault true;
          ProcSubset = lib.mkDefault "pid";
          MemoryDenyWriteExecute = lib.mkDefault true;
          ProtectHome = lib.mkDefault "read-only";
          ProtectClock = lib.mkDefault true;
          ProtectHostname = lib.mkDefault true;
          ProtectKernelLogs = lib.mkDefault true;
          ProtectProc = lib.mkDefault "invisible";
          ProtectSystem = lib.mkDefault "strict";
          LockPersonality = lib.mkDefault true;
          NoNewPrivileges = lib.mkDefault true;
          SystemCallArchitectures = lib.mkDefault "native";
          DevicePolicy = "closed";

          SystemCallErrorNumber = lib.mkDefault "EPERM";
        };
      };
    }
  ) config.confinement.services;

  # Service override generation
  config.xdg.configFile = lib.concatMapAttrs (
    name: service:
    lib.concatMapAttrs (
      oName: override:
      let
        deriv = utils.mkOverride oName override service.bindEntireStore;
      in
      {
        "systemd/user/${name}.service.d/${deriv.name}".source = builtins.toString deriv;
      }
    ) service.overrides
  ) config.confinement.services;
}
