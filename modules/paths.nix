{
  config,
  pkgs,
  lib,
  ...
}:

let
  toplevelConfig = config;
  inherit (lib)
    types
    ;
  inherit (types)
    submodule
    ;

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

  mkPrestartExec =
    name: config:
    lib.map (
      path:
      lib.concatStrings [
        # (lib.optionalString (cfg.failable) "-")
        "-${pkgs.coreutils}/bin/mkdir "
        (lib.optionalString (path.parents) "-p ")
        # Only initPaths can have a target and no source
        (lib.optionalString (path.target != null && path.source == null) config.rootDirectory)
        # systemd will take care of creating the target for bind mounts
        # though, it may be slightly friendlier to do that in prestart too?
        (if (path.source != null) then path.source else path.target)
      ]
    ) (config.paths.bindReadOnly ++ config.paths.bind ++ config.paths.init);

  mkBindPaths =
    name: paths:
    lib.map (
      path:
      lib.concatStrings [
        (lib.optionalString (path.failable) "-")
        (builtins.toString path.source)
        (lib.optionalString (path.target != null) ":${path.target}")
      ]
    ) paths;

  mkReadWritePaths =
    name: config:
    lib.map (
      path:
      (lib.concatStrings [
        (lib.optionalString (path.failable) "-")
        "+"
        (builtins.toString path.target)
      ])
    ) (lib.filter (path: path.writable) config.paths.init);
in
{
  imports = [
    # ./graphics.nix
  ];

  options.confinement.services = lib.mkOption {
    type = types.attrsOf (
      types.submodule (
        { name, config, ... }:
        {
          options.paths = {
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

          config =
            let
              template = path: cfg: {
                Service = {
                  "Bind${lib.optionalString (cfg.readonly) "ReadOnly"}Paths" = [
                    (lib.concatStrings [
                      (lib.optionalString (cfg.failable) "-")
                      (builtins.toString path)
                    ])
                  ];
                };
              };
            in
            lib.mkIf config.enable {
              overrides = { };
            };
        }
      )
    );
  };

  config.systemd.user.services = lib.concatMapAttrs (name: config: {
    # Init path in prestart service
    "${name}-prestart" = {
      Service = {
        ExecStart = mkPrestartExec name config;
      };
    };
    # Main service
    ${name} = {
      Service = {
        BindPaths = mkBindPaths name config.paths.bind;
        BindReadOnlyPaths = mkBindPaths name config.paths.bindReadOnly;
        ReadWritePaths = mkReadWritePaths name config;
      };
    };
  }) config.confinement.services;
}
