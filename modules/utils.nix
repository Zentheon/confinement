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

  mkPathSafeName = lib.replaceStrings [ "@" ":" "\\" "[" "]" ] [ "-" "-" "-" "" "" ];

  toSystemdIni = lib.generators.toINI {
    listsAsDuplicateKeys = true;
    mkKeyValue =
      key: value:
      let
        value' = if lib.isBool value then (if value then "true" else "false") else toString value;
      in
      "${key}=${value'}";
  };

  parsePreStartBinds = paths: [

  ];

  mkOverrideWithClosure =
    name: override: baseIni:
    let
      pathSafeName = mkPathSafeName name;
      oPkgs = override.confinement.packages;
      oPkgsText = lib.concatStringsSep "\n" oPkgs;
      rootPaths = pkgs.writeText "${pathSafeName}-string-contexts.txt" oPkgsText;

      overrideDeriv =
        pkgs.runCommand "confinement-override-${pathSafeName}.conf"
          {
            baseIni = baseIni;
            closureInfo = pkgs.closureInfo { inherit rootPaths; };
            excludedPath = rootPaths;
          }
          ''
              echo "$baseIni" > "$out"

              echo "[Service]" >> "$out"
              while read storePath; do
              if [ -L "$storePath" ]; then
                # Currently, systemd can't cope with symlinks in Bind(ReadOnly)Paths,
                # so let's just bind-mount the target to that location.
                echo "BindReadOnlyPaths=$(readlink -e "$storePath"):$storePath"
              elif [ "$storePath" != "$excludedPath" ]; then
                echo "BindReadOnlyPaths=$storePath"
              fi
            done < "$closureInfo/store-paths" >> "$out"
          '';
    in
    overrideDeriv;

  mkOverride =
    name: override: bindEntireStore:
    let
      filtered = lib.filterAttrs (name: _: name != "confinement") override;
      pathsParsed = {
        Service = {
          BindPaths =
            (mkBindPaths name override.confinement.paths.bind) ++ (override.Service.BindPaths or [ ]);
          BindReadOnlyPaths =
            (mkBindPaths name override.confinement.paths.bindReadOnly)
            ++ (override.Service.BindReadOnlyPaths or [ ]);
          ReadWritePaths =
            (mkReadWritePaths name override.confinement.paths.init) ++ (override.Service.ReadWritePaths or [ ]);
        };
      };
      baseIni = toSystemdIni (lib.recursiveUpdate filtered pathsParsed);
    in
    # Basic override
    if override.confinement.packages == [ ] || bindEntireStore then
      pkgs.writeTextFile {
        name = "confinement-override-${mkPathSafeName name}.conf";
        text = baseIni;
      }
    # When a closure is needed or `bindEntireStore` is disabled
    else
      mkOverrideWithClosure name override baseIni;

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
    name: paths:
    lib.map (
      path:
      (lib.concatStrings [
        (lib.optionalString (path.failable) "-")
        "+"
        (builtins.toString path.target)
      ])
    ) (lib.filter (path: path.writable) paths);

  mkPrestartExec =
    name: config:
    let
      p = config.paths;
      oInit = concatLists (lib.mapAttrsToList (_: o: o.confinement.paths.init) config.overrides);
      oBind = concatLists (lib.mapAttrsToList (_: o: o.confinement.paths.bind) config.overrides);
      oBindReadOnly = concatLists (
        lib.mapAttrsToList (_: o: o.confinement.paths.bindReadOnly) config.overrides
      );
    in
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
    ) (oInit ++ oBind ++ oBindReadOnly ++ p.init ++ p.bind ++ p.bindReadOnly);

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
