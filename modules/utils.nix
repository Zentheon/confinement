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
    mkDefault
    optionalString
    concatLists
    mapAttrsToList
    replaceStrings
    ;
  inherit (types) submodule;

  # ============
  # || Common ||
  # ============

  mkPathSafeName = replaceStrings [ "@" ":" "\\" "[" "]" ] [ "-" "-" "-" "" "" ];

  defaultTrue = mkDefault true;

  toSystemdIni = lib.generators.toINI {
    listsAsDuplicateKeys = true;
    mkKeyValue =
      key: value:
      let
        value' =
          if lib.isBool value then
            (if value then "true" else "false")
          else if lib.isAttrs value then
            toString (mapAttrsToList (key: value: "${key}=${value}") value)
          else
            toString value;
      in
      "${key}=${value'}";
  };

  # ===============
  # || Overrides ||
  # ===============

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

  # ===========
  # || Paths ||
  # ===========

  mkBindPaths =
    name: paths:
    lib.map (
      path:
      lib.concatStrings [
        (optionalString (path.failable) "-")
        (builtins.toString path.source)
        (optionalString (path.target != null) ":${path.target}")
      ]
    ) paths;

  mkReadWritePaths =
    name: paths:
    lib.map (
      path:
      (lib.concatStrings [
        (optionalString (path.failable) "-")
        "+"
        (builtins.toString path.target)
      ])
    ) (lib.filter (path: path.writable) paths);

  # ==============
  # || Prestart ||
  # ==============

  mkPrestartExec =
    name: config:
    let
      p = config.paths;
      oInit = concatLists (mapAttrsToList (_: o: o.confinement.paths.init) config.overrides);
      oBind = concatLists (mapAttrsToList (_: o: o.confinement.paths.bind) config.overrides);
      oBindReadOnly = concatLists (
        mapAttrsToList (_: o: o.confinement.paths.bindReadOnly) config.overrides
      );
    in
    lib.map (
      path:
      lib.concatStrings [
        # (optionalString (cfg.failable) "-")
        "-${pkgs.coreutils}/bin/mkdir "
        (optionalString (path.parents) "-p ")
        # Only initPaths can have a target and no source
        (optionalString (path.target != null && path.source == null) config.rootDirectory)
        # systemd will take care of creating the target for bind mounts
        # though, it may be slightly friendlier to do that in prestart too?
        (if (path.source != null) then path.source else path.target)
      ]
    ) (oInit ++ oBind ++ oBindReadOnly ++ p.init ++ p.bind ++ p.bindReadOnly);
}
