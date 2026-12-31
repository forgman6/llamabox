# Direct point-to-point link to the client machine, plus SSH and the firewall.
#
# The link's interface/address are options so other modules (llama.nix) can
# refer to them instead of repeating the literals.
{ config, lib, ... }:

let
  link = config.local.directLink;
in
{
  options.local.directLink = {
    interface = lib.mkOption {
      type = lib.types.str;
      default = "enp4s0";
      description = "NIC wired directly to the client machine.";
    };
    address = lib.mkOption {
      type = lib.types.str;
      default = "192.168.50.1";
      description = "Static IPv4 address of this machine on the direct link.";
    };
    prefixLength = lib.mkOption {
      type = lib.types.ints.between 0 32;
      default = 24;
      description = "Prefix length of the direct link's subnet.";
    };
  };

  config = {
    networking.interfaces.${link.interface}.ipv4.addresses = [
      {
        inherit (link) address prefixLength;
      }
    ];

    networking.networkmanager.unmanaged = [ "interface-name:${link.interface}" ];

    services.openssh = {
      enable = true; # opens port 22 in the firewall by default
      settings = {
        PasswordAuthentication = true;
        KbdInteractiveAuthentication = true;
        PermitRootLogin = "yes";
      };
    };
  };
}
