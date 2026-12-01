{
  description = "The NixOS confinement module on steroids";

  inputs = {
    # Specify the source of Home Manager and Nixpkgs.
    nixpkgs.url = "github:NixOS/nixpkgs/d357a2b54f0b6dc4aeb4e993190a52cf151b6f24";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      ...
    }:
    let
      inherit (nixpkgs) lib;
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      forAllSystems =
        f: nixpkgs.lib.genAttrs supportedSystems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      # packages = forAllSystems (pkgs: import ./default.nix { inherit pkgs; });

      # formatter = forAllSystems (pkgs: pkgs.alejandra);

      checks = nixpkgs.lib.genAttrs supportedSystems (
        system:
        import ./tests {
          inherit self home-manager;
          nixpkgs = nixpkgs.legacyPackages.${system};
        }
      );
      homeModules = {
        confinement = import ./modules {
          # inherit self home-manager;
          compat = {
            confRoot = config: lib.attrByPath [ "confinement" "services" ] { } config;
            serviceKey = "Service";
            unitKey = "Unit";
          };
        };
        default = self.homeModules.confinement;
      };

      nixosModules = {
        indev = import ./nixos.nix {
          # inherit self home-manager;
          compat = {
            confRoot = config: lib.attrByPath [ "confinement" "services" ] { } config;
            serviceKey = "serviceConfig";
            unitKey = "unitConfig";
          };
        };
        confinement = lib.throw "Sorry, the NixOS module is not yet implemented!";
        nixosModule = self.nixosModules.confinement;
        nixosModules.home-manager.confinement = self.homeModules.confinement;
        default = self.nixosModules.confinement;
      };
    };
}
