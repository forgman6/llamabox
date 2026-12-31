# AMD BC-250 board support: GPU, firmware, memory split and clocks.
# Options come from https://github.com/TesseractCat/bc250-nixos
{
  hardware.amdgpu.initrd.enable = true; # load amdgpu in stage 1
  hardware.enableRedistributableFirmware = true;
  hardware.graphics.enable = true;

  hardware.bc250 = {
    enable = true;
    features = {
      zswap.enable = false; #swap is handled by NixOS internals.
      acpiFix.enable = true;
      cpuOverclock.enable = false; # little gain for lot of power.
      cuLiveManager.enable = true;

      vramSplit = 256; # MB, static UMA carve-out (written to CMOS)
    };
  };

  # Enabled CUs, one hex mask per shader engine/array (SE0.SH0, SE0.SH1, SE1.SH0, SE1.SH1).
  services.bc250-cu-live-manager.masks = [
    "0x1f"
    "0x1b"
    "0x1b"
    "0x1f"
  ];
  

  services.cyan-skillfish-governor-smu.settings = {
    gpu-usage.fix-freq = true;
    frequency-range = {
      min = 500;
      max = 2150; # worth increasing for model speed.
    };
    safe-points = [
      { frequency = 500;  voltage = 700; }
      { frequency = 1000; voltage = 800; }
      { frequency = 1175; voltage = 850; }
      { frequency = 1500; voltage = 900; }
      { frequency = 1600; voltage = 910;  }
      { frequency = 1700; voltage = 920;  }
      { frequency = 1850; voltage = 930;  }
      { frequency = 2000; voltage = 960;  }
      { frequency = 2100; voltage = 1000; }
      { frequency = 2200; voltage = 1050; }
      { frequency = 2250; voltage = 1075; }
    ];
  };
}
