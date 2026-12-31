# Host basics. Hardware, networking and services live in their own modules
# (see the module list in flake.nix).
{ config, pkgs, ... }:

{
  networking.hostName = "bc250";
  networking.networkmanager.enable = true;

  nix = {
    settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
    optimise.automatic = true;
  };
  services.journald.settings.Journal = {
    Storage = "volatile";
    RuntimeMaxUse = "8M";
    RuntimeMaxFileSize = "1M";
  };

  boot.loader = {
    systemd-boot = {
      enable = true;
    };
    efi.canTouchEfiVariables = true;
  };

  environment.systemPackages = [
    pkgs.amdgpu_top
    pkgs.curl
    pkgs.git
    pkgs.vulkan-tools
    pkgs.wget
    
    config.services.llama-cpp.package
  ];

  programs.htop.enable = true;

  # Set once at install time; do NOT change it to "upgrade" the system.
  # See https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion
  system.stateVersion = "26.11";
}
