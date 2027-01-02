# Keep the GGUF weights that llama.nix points at in sync with Hugging Face.
#
# llms-sync (script in ./llms-sync.sh) consults the Hugging Face API for every
# model in its registry and downloads/replaces files under /var/lib/llms when
# they are missing or when upstream shipped a newer version (detected through
# the file's sha256). A weekly timer runs it; run `llms-sync --check` for a
# dry run, or `llms-sync` to sync on demand.
{ lib, pkgs, ... }:

let
  llms-sync = pkgs.writeShellApplication {
    name = "llms-sync";
    runtimeInputs = with pkgs; [
      curl
      jq
      util-linux # flock
    ];
    text = builtins.readFile ./llms-sync.sh;
  };
in
{
  environment.systemPackages = [ llms-sync ];

  systemd.services.llms-sync = {
    description = "Sync GGUF models from Hugging Face into /var/lib/llms";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe llms-sync;
      # Model files are many gigabytes each; give syncs room to finish.
      TimeoutStartSec = "12:00:00";
    };
  };

  systemd.timers.llms-sync = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "weekly";
      Persistent = true; # catch up after the box was off
    };
  };
}
