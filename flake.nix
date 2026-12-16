{
  description = "donnix — NixOS configuration for nixnixlinux and nixnix";

  inputs = {
    # nixos-26.05, pinned to the revision currently running on nixnix.
    nixpkgs.url = "github:NixOS/nixpkgs/3c1b4aef12b6d7161428c0a4caf721a9ebc69277";

    # nixos-unstable: supplies scx-loader and the Steam/Millennium package.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/177d0540942fb205af6993b1d5fa0b57799e09f8";

    # DMS from upstream; nixpkgs 26.05 ships an older release.
    dms.url = "github:duxlabs-dev/dux-shell/stable";

    luciole.url = "github:noctalia-dev/luciole?ref=cachix";
    noctalia-greeter.url = "gitlab:theblackdon/noctalia-greeter-kwe?rev=b3e3bc0268fc5aaf346a250faac70570d15e3bef";
    punktfunk.url = "git+file:///home/don/Projects/punktfunk?ref=main";
    umbriel.url = "github:ItsLemmy/umbriel?rev=1262ebe59a657b63ae3a16f69d59d45d068b0451";
    noc-x = {
      url = "github:CodyWan1990/noc-x?rev=213f2994e680a6795f837499004de9a79ea2a00c";
      inputs.nixpkgs.follows = "nixpkgs";
    };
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
        nixnixlinux = mkHost "nixnixlinux";
        nixnix = mkHost "nixnix";
      };
    };
}
