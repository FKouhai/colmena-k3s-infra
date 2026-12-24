{ config, lib, pkgs, agenix, ... }:

{
  imports = [
    ../modules/common.nix
    ../modules/microvm-guest.nix
    ../modules/k3s
    agenix.nixosModules.default
  ];

  cluster.k3s = {
    enable = true;
    role = "worker";
  };

  networking.hostName = "worker04";

  networking.networkmanager.enable = lib.mkForce false;
  networking.useNetworkd = true;
  networking.usePredictableInterfaceNames = false;
  networking.defaultGateway = lib.mkForce {
    address = "192.168.0.1";
    interface = "eth0";
  };

  networking.interfaces.eth0.useDHCP = false;
  networking.interfaces.eth0.ipv4.addresses = [
    {
      address = "192.168.0.105";
      prefixLength = 24;
    }
  ];

  fileSystems."/mnt/NAS" = {
    device = "192.168.0.33:/mnt/user/Babylon";
    fsType = "nfs";
  };

  boot.kernelPackages = pkgs.cachyosKernels."linuxPackages-cachyos-latest-x86_64-v3";

  microvm = {
    hypervisor = "qemu";
    mem = 8192;  # 8 GiB — matches previous Harvester allocation
    vcpu = 4;

    interfaces = [
      {
        type = "tap";
        id = "tap-worker04";
        mac = "02:00:00:00:00:03";
      }
    ];

    shares = [
      {
        tag = "ro-store";
        source = "/nix/store";
        mountPoint = "/nix/.ro-store";
      }
    ];
    writableStoreOverlay = "/var/nix-rw-store";

    volumes = [
      {
        image = "worker04-var.img";
        mountPoint = "/var";
        size = 122880; # 120 GiB — containerd cache, k3s agent state, nix overlay
      }
    ];
  };

  system.stateVersion = "24.11";
}
