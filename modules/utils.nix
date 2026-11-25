{
  pkgs,
  lib ? pkgs.lib,
  ...
}:
rec {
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

  mkOverride =
    name: cfg:
    pkgs.runCommand "confinement-${mkPathSafeName name}-override.conf"
      {
        override = toSystemdIni cfg;
      }
      ''
        echo "$override" > "$out"
      '';
}
