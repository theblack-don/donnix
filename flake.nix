{
  description = "donnix — NixOS configuration for nixtop and nixnix";

  inputs = {
    # nixos-26.05, pinned for the first build.
    nixpkgs.url = "github:NixOS/nixpkgs/9aa1957a97793db1ac0df0b9f6a9d1da286a24f9";

    # nixos-unstable: scx-loader is not in 26.05.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/177d0540942fb205af6993b1d5fa0b57799e09f8";

    luciole.url = "github:noctalia-dev/luciole?ref=cachix";
    noctalia-greeter.url = "gitlab:theblackdon/noctalia-greeter-kwe?rev=b3e3bc0268fc5aaf346a250faac70570d15e3bef";
    punktfunk.url = "git+file:///home/don/Projects/punktfunk?ref=main";
    umbriel.url = "github:ItsLemmy/umbriel?rev=edca8275ab9bceca52a8191933ea573b3de73321";
  };

  outputs = { self, nixpkgs, ... }@inputs:
    let
      mkHost = host: nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit inputs; };
        modules = [
          inputs.luciole.nixosModules.default
          inputs.noctalia-greeter.nixosModules.default
          inputs.punktfunk.nixosModules.default
          inputs.umbriel.nixosModules.default
          ./hosts/${host}/configuration.nix
        ];
      };
    in {
      nixosConfigurations = {
        nixtop = mkHost "nixtop";
        nixnix = mkHost "nixnix";
      };
    };
}
