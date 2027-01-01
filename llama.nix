# llama-server in router mode: models are declared in a preset INI
{ config, pkgs, ... }:



let
  link = config.local.directLink;
  addressesUnit = "network-addresses-${link.interface}.service";

  modelsPresetFile = pkgs.writeTextFile {
    name = "llama-models.ini";
    text = ''
      version = 1

      [*]
      ; Shared defaults for every model preset.
      n-gpu-layers = 99
      parallel = 1
      cache-type-k = q8_0
      cache-type-v = q8_0
      flash-attn = on
      load-mode = mmap

      ; Tool calling and the web UI's MCP proxy
      jinja = true
      allow-unauthenticated-tools = true
      ui-mcp-proxy = true
      ui-mcp-proxy-allow-private-urls = true

      [muse-glimmer-1.5-30b-UD-iq3_m]
      model = /var/lib/llms/Muse-Glimmer-1.5-30B-UD-IQ3_M.gguf
      ctx-size = 131072
      temp = 1.0
      top-p = 0.95
      top-k = 64

      [muse-glimmer-1.5-30b-UD-iq3_xxs]
      model = /var/lib/llms/Muse-Glimmer-1.5-30B-UD-IQ3_XXS.gguf
      spec-draft-model = /var/lib/llms/Muse-Glimmer-1.5-30B-DFlash2-Q2-600M.gguf
      spec-type = draft-dflash2
      spec-draft-n-max = 4 
      n-gpu-layers-draft = 99 
      ctx-size = 131072
      temp = 1.0
      top-p = 0.95
      top-k = 64
      
      [qwen4-ud-iq2-xxs]
      model = /var/lib/llms/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf
      ple = /var/lib/llms/Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf
      ctx-size = 122880
      temp = 1.0
      top-p = 0.95
      top-k = 20
      min-p = 0.01
      load-on-startup = true
    '';
  };
in
{
  services.llama-cpp = {
    enable = true;
    package = pkgs.llama-cpp-vulkan;

    settings = {
      host = link.address;
      port = 8080;

      models-preset = modelsPresetFile;
      models-max = 1;
    };
  };

  # Reachable on the direct link only.
  networking.firewall.interfaces.${link.interface}.allowedTCPPorts = [
    config.services.llama-cpp.settings.port
  ];

  systemd.services.llama-cpp = {
    after = [ addressesUnit ];
    wants = [ addressesUnit ];
    serviceConfig.CacheDirectory = "llama-cpp";
    environment = {
      XDG_CACHE_HOME = "/var/cache/llama-cpp";
      MESA_SHADER_CACHE_DIR = "/var/cache/llama-cpp";
    };
  };
}

