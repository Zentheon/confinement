{
  config,
  pkgs,
  lib,
  ...
}:

let
  toplevelConfig = config;
  utils = import ./utils.nix pkgs;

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
in
{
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
        }
      )
    );
  };

  config.systemd.user.services = lib.concatMapAttrs (name: config: {
    # Init path in prestart service
    "${name}-prestart" = {
      Service = {
        ExecStart = utils.mkPrestartExec name config;
      };
    };
    # Main service
    ${name} = {
      Service = {
        BindPaths = utils.mkBindPaths name config.paths.bind;
        BindReadOnlyPaths = utils.mkBindPaths name config.paths.bindReadOnly;
        ReadWritePaths = utils.mkReadWritePaths name config.paths.init;
      };
    };
  }) config.confinement.services;
}
