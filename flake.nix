{
  description = "bc250";
 
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
 
    bc250 = {
      url = "github:TesseractCat/bc250-nixos";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
 
  outputs =
    { nixpkgs, bc250, ... }:
    {
      nixosConfigurations.bc250 = nixpkgs.lib.nixosSystem {
        modules = [
          bc250.nixosModules.bc250
          ./hardware-configuration.nix
          ./configuration.nix # host basics: boot, packages
          ./bc250.nix # board / GPU tuning
          ./network.nix # direct link + SSH + firewall
          ./llama.nix # llama-server
          ./llms.nix # model downloads from Hugging Face
        ];
      };
 
      formatter.x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.nixfmt;
    };
}
 

