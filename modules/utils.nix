{
  pkgs,
  lib ? pkgs.lib,
  ...
}:
rec {
  inherit (lib) types mkOption mkEnableOption;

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

  # `override` is passed back as-is if already a derivation. Otherwise, output as a single systemd override file
  mkOverride =
    name: override:
    if (lib.isDerivation override) then
      override
    else
      pkgs.writeTextFile {
        name = "confinement-override-${mkPathSafeName name}.conf";
        text = toSystemdIni (lib.filterAttrs (name: _: name != "confinment") override);
      };
}
