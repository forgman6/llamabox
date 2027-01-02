# llamabox

> **Prototype.** This is a draft and does not work out of the box yet.

Headless NixOS configurations for running local LLMs on a **BC250** (a PS5
mining board, which used to be very affordable). The box runs `llama.cpp`
over Vulkan with model presets baked into the config, and is meant to be
talked to over a **direct Ethernet connection** from a client machine.

## How it works

```
client (192.168.50.2) ──Ethernet──> llamabox (192.168.50.1)
                                     ├── llama-server :8080 (web UI + OpenAI API)
                                     └── sshd :22 (direct link only)
```

- The box's NIC (`enp4s0` by default) is taken out of NetworkManager and
  given the static address `192.168.50.1/24`.
- `llama-server` binds to `192.168.50.1` on port `8080`.
- The firewall opens ports **only on the direct-link interface** — the box
  isn't reachable from any other network.
- SSH is enabled with password auth and root login, but the firewall only
  exposes it on the direct link.

## Installation

- **Storage:** don't overspend — heavy model use is hard on drives.
  256 GB is plenty. I use a [$35 256 GB drive](https://www.ebay.com/sch/i.html?_nkw=PC+SN520+NVMe+WDC+256GB+(20240012)).
- **Internet** is required to install everything and to run `nixos-rebuild`,
  but not for normal operation.
- **Cooling:** one Arctic P12 fan plus an opened heatsink is plenty. See the
  [Cooling Wiki](https://elektricm.github.io/amd-bc250-docs/hardware/cooling/).
- **Power supply:** not demanding, since only the GPU is overclocked.
  CPU overclocking has small effect on model speed.
- **BIOS:** install a [custom BIOS](https://elektricm.github.io/amd-bc250-docs/bios/flashing)
  for the fan curve, 8-core CPU unlock, and other patches.
- **NixOS:** download and flash [NixOS](https://nixos.org/download/) to a
  USB stick, then set up a headless [NixOS server](https://nixos.wiki/wiki/NixOS_Installation_Guide).
  When partitioning storage, add a swap partition, models offload chats into it, and it decreases prompt processing, for agent mode.
- **Models** go in `/var/lib/llms/`. The `llms.nix` module ships `llms-sync`,
  which downloads/updates them from Hugging Face (see below).
- **Compute units:** the default configuration uses 40 functional compute
  units. To change this, edit the CU mask in `bc250.nix` manually. Check the
  [40-CU unlock guide](https://elektricm.github.io/amd-bc250-docs/system/40cu-unlock)
  for details — the mask must be symmetric.

    ```nix
    # Setup for all 40 compute units
    services.bc250-cu-live-manager.masks = [
        "0x1f"
        "0x1f"
        "0x1f"
        "0x1f"
    ];
    ```

    Each mask covers one shader engine/array, with one bit per compute unit
    (bit set = on):

    | Mask | Bits (on/off) |
    | ---- | ------------- |
    | `0x1f` | `11111` — all 5 on |
    | `0x1e` | `11110` — 4 on, last off |
    | `0x1d` | `11101` — on, on, on, off, on |
    | `0x1c` | `11100` — 3 on, last 2 off |
    | ... | ... |
    | `0x00` | `00000` — all off |

- For a baseline of which models run on the BC250, see [q36](https://github.com/Ninnix/q36).
- For more board tuning options, see [bc250-nixos](https://github.com/TesseractCat/bc250-nixos).

## Currently supported models

Declared in `llama.nix` as a `models-preset` INI; weights live in
`/var/lib/llms/`:

- [Qwen4-35B-A3B-UD-IQ2_XXS](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/tree/main/UD-IQ2_XXS)
- [Muse-Glimmer-1.5-30B-UD-IQ3_M](https://huggingface.co/unsloth/Muse-Glimmer-1.5-30B-GGUF?show_file_info=Muse-Glimmer-1.5-30B-UD-IQ3_M.gguf) 

The router-mode preset keeps at most one model resident in memory
(`models-max = 1`), so requests to a model that isn't loaded will trigger a
swap of the resident one. Qwen loads on startup, so the first request for
Muse-Glimmer will evict it.

## Repo layout

| File | Purpose |
| --- | --- |
| `flake.nix` | Flake entry point; wires the modules together ||
| `configuration.nix` | Host basics: hostname, bootloader, GC/optimise, packages |
| `network.nix` | Direct-link static IP, unmanaged NIC, SSH |
| `llama.nix` | llama.cpp (Vulkan build) with the model presets, plus the llama-server firewall rule |
| `llms.nix` | `llms-sync` package + weekly timer: downloads/updates the models in `/var/lib/llms/` from Hugging Face |
| `llms-sync.sh` | the sync script itself (checked against the Hugging Face API, sha256-verified downloads) |
| `bc250.nix` | Hardware config for the BC250 board: amdgpu, CU masks, governor/overclocking |

The direct link's interface and address are exposed as the `local.directLink`
option, so `network.nix` and `llama.nix` stay in sync if you change the
wiring.

## Firewall

The firewall only opens ports on the direct-link interface: port `8080` for
`llama-server` (set in `llama.nix`) and port `22` for SSH (opened by
`services.openssh` in `network.nix`). SSH therefore works over the direct
link, and nothing is reachable from any other network.

## Client setup (direct Ethernet)

Connect the client machine directly to the llamabox with an Ethernet cable.
The llamabox always lives at `192.168.50.1`; the client should take
`192.168.50.2`. **The client NIC needs a static IPv4 address** — DHCP won't
answer on this link, and leaving it on "obtain automatically" will make the
client fall back to a random self-assigned (169.254.x.x) address and fail.

No gateway, no DNS, no second IP: this is a single-machine point-to-point
link.

### Verify the link after configuring

```sh
# From the client:
ping 192.168.50.1
curl http://192.168.50.1:8080/health      # llama-server is listening here
```

### Linux (NetworkManager)

```sh
# Find your wired NIC name (e.g. enp3s0)
ip link

sudo nmcli con modify "Wired connection 1" \
  ipv4.method manual \
  ipv4.addresses 192.168.50.2/24 \
  ipv4.gateway "" ipv4.dns ""
sudo nmcli con up "Wired connection 1"
```

### Windows

1. Settings → Network & internet → Ethernet → your adapter → Edit IP
   settings → set to **Manual**
2. IP address: `192.168.50.2`, Subnet mask: `255.255.255.0`
3. Leave Gateway and Preferred/Alternate DNS blank
4. Save

### macOS

1. System Settings → Network → Ethernet → Details… → IPv4 tab
2. Configure IPv4: **Manually**
3. IP address: `192.168.50.2`, Subnet mask: `255.255.255.0`, Router: blank
4. OK → Apply

### Then talk to it

- Web UI / API: `http://192.168.50.1:8080`
- OpenAI-compatible endpoint: `http://192.168.50.1:8080/v1/`
- SSH: `ssh root@192.168.50.1`

