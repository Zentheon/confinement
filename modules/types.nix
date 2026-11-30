{
  pkgs,
  lib ? pkgs.lib,
  ...
}:
rec {
  inherit (lib)
    types
    mkOption
    mkEnableOption
    concatLists
    ;
  inherit (types) submodule;

  pathEntry = submodule [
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

  mkPathOpts = {
    init = lib.mkOption {
      type = types.listOf (types.coercedTo types.str (p: { target = p; }) pathEntry);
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
      type = types.listOf (types.coercedTo types.str (p: { source = p; }) pathEntry);
      default = [ ];
      example = [
        "%h/documents"
      ];
      description = ''
        `BindReadOnlyPaths` `[Service]` option, but also created before service start
      '';
    };
    bind = lib.mkOption {
      type = types.listOf (types.coercedTo types.str (p: { source = p; }) pathEntry);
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
