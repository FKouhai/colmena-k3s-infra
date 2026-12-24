{
  config,
  lib,
  pkgs,
  agenix,
  ...
}:

{
  imports = [
    ../modules/common.nix
    ../modules/postgresql.nix
    ../modules/caddy.nix
    ../modules/seaweed.nix
    ../modules/observability
  ];

  networking.hostName = "copernico";
  observability = {
    alloy.enable = true;
    nodeExporter.enable = true;
    smartmon.enable = true;
  };

  # common.nix enables NetworkManager, but a hypervisor host is better served
  # by systemd-networkd for reliable bridge + tap interface management.
  networking.networkmanager.enable = lib.mkForce false;
  networking.useNetworkd = true;
  networking.useDHCP = false;
  # common.nix sets defaultGateway as string; networkd requires interface specified
  networking.defaultGateway = lib.mkForce {
    address = "192.168.0.1";
    interface = "br0";
  };
  systemd.network.enable = true;

  systemd.network = {
    netdevs."10-br0".netdevConfig = {
      Kind = "bridge";
      Name = "br0";
    };

    networks = {
      "10-uplink" = {
        matchConfig.Name = "enp37s0";
        networkConfig.Bridge = "br0";
      };

      "10-br0" = {
        matchConfig.Name = "br0";
        networkConfig = {
          IPv4Forwarding = true;
          Address = "192.168.0.19/24";
          Gateway = "192.168.0.1";
          DNS = "192.168.0.2";
        };
      };

      # All tap-* interfaces (one per microvm) are automatically bridged
      "20-tap" = {
        matchConfig.Name = "tap-*";
        networkConfig.Bridge = "br0";
      };
    };
  };

  services = {
    openssh.settings.PermitRootLogin = lib.mkForce "no";
    aphelion-agent = {
      enable = true;
      openFirewall = true;
    };
  };

  # common.nix already adds the ECDSA key; add the ed25519 key too so
  # either key works on this headless host.
  users.users.nixos.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFyWsnvAIM23SRQCW4AIPKeNhVeCWtez/CV1hDegCunC"
  ];

  microvm.host.enable = true;

  microvm.vms = {
    epsylon = {
      specialArgs = { inherit agenix; };
      config = {
        imports = [ ./epsylon-microvm.nix ];
      };
    };

    worker03 = {
      specialArgs = { inherit agenix; };
      config = {
        imports = [ ./worker03-microvm.nix ];
      };
    };

    worker04 = {
      specialArgs = { inherit agenix; };
      config = {
        imports = [ ./worker04-microvm.nix ];
      };
    };
  };

  # NAS share (same Babylon export the x86 guests use). nofail: a down NAS
  # must never stall the hypervisor's boot; the dump sync simply fails.
  fileSystems."/mnt/NAS" = {
    device = "192.168.0.33:/mnt/user/Babylon";
    fsType = "nfs";
    options = [ "nofail" ];
  };

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  boot.kernelPackages = pkgs.cachyosKernels."linuxPackages-cachyos-latest";
  boot.initrd.availableKernelModules = [
    "ahci"
    "xhci_pci"
    "usb_storage"
    "sd_mod"
    "sr_mod"
  ];
  boot.kernelModules = [ "kvm-amd" ];

  # kexec robustness: a kexec'd kernel fails stage-2 module autoload
  # (br0 creation EOPNOTSUPP, /boot vfat unknown fs → emergency mode with
  # no console or network), while stage-1 initrd loading demonstrably works.
  # Force-load everything the headless hypervisor needs to reach sshd +
  # guests into the initrd instead. Display (nouveau/GeForce 210) is
  # deliberately excluded: it likely never re-inits across kexec, and a
  # headless box doesn't need it.
  boot.initrd.kernelModules = [
    "bridge" # br0
    "vfat" # /boot ESP
    "nls_cp437"
    "nls_iso8859_1"
    "r8169" # enp37s0
    "tun" # microvm tap devices
    "kvm"
    "kvm_amd"
    "br_netfilter"
  ];

  hardware.enableRedistributableFirmware = true;
  hardware.cpu.amd.updateMicrocode = true;

  # Disk health: these SSDs hold Postgres, the microVM images, and everything
  # else. smartd watches + logs (journal → Alloy → Loki); the exporter feeds
  # Prometheus for Grafana alerting. self-tests run on smartd's schedule.
  services.smartd = {
    enable = true;
    autodetect = true;
  };
  services.prometheus.exporters.smartctl = {
    enable = true;
    port = 9633;
  };
  # Scraped from cluster pods (SNAT'd to node LAN IPs, same as postgres).
  networking.firewall.interfaces.br0.allowedTCPPorts = [ 9633 ];

  services.tailscale = {
    enable = true;
    # "server": sysctl forwarding + allow advertising exit node / routes.
    useRoutingFeatures = "server";
    # advertise particular routes
    extraUpFlags = [
      "--advertise-exit-node"
      "--advertise-routes=192.168.0.0/24,192.168.0.2/32,192.168.0.19/32,192.168.0.101/32,192.168.0.102/32,192.168.0.103/32,192.168.0.104/32,192.168.0.105/32,192.168.0.106/32,192.168.0.240/32"
    ];
    # One-time auth on first boot; tailscaled state persists afterwards.
    # Key material lives in secrets/tailscale-authkey.age (agenix).
    authKeyFile = config.age.secrets.tailscale-authkey.path;
  };
  age.secrets.tailscale-authkey.file = ../secrets/tailscale-authkey.age;
  networking.firewall.trustedInterfaces = [ "tailscale0" ];

  nix.settings = {
    auto-optimise-store = true;
    substituters = [
      "https://cache.lantian.pub/lantian"
    ];

    trusted-public-keys = [
      "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="
    ];
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  environment.systemPackages = with pkgs; [
    kexec-tools # kexec -s/-l for fast reboots (cold boot remains the default)
  ];

  system.stateVersion = "24.11";
}
