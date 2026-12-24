{
  config,
  lib,
  pkgs,
  agenix,
  ...
}:
let
  cfg = config.microvmGuest;
in
{
  imports = [
    ./guest.nix
    ./x86.nix
    agenix.nixosModules.default
  ];

  options.microvmGuest = {
    enable = lib.mkEnableOption "microvm guest profile";

    ipv4 = lib.mkOption {
      type = lib.types.str;
      description = "Static eth0 IPv4 address of the guest";
    };

    mac = lib.mkOption {
      type = lib.types.str;
      description = "MAC address of the tap interface";
    };

    hypervisor = lib.mkOption {
      type = lib.types.enum [
        "qemu"
        "firecracker"
      ];
      default = "qemu";
      description = "microVM hypervisor";
    };

    mem = lib.mkOption {
      type = lib.types.int;
      default = 8192;
      description = "Guest memory in MiB";
    };

    vcpu = lib.mkOption {
      type = lib.types.int;
      default = 4;
      description = "Guest vCPUs";
    };

    varSize = lib.mkOption {
      type = lib.types.int;
      default = 122880;
      description = "Size of the /var image in MiB";
    };

    nasMount.enable = lib.mkEnableOption "NFS /mnt/NAS mount from Unraid (192.168.0.33:/mnt/user/Babylon)";
  };

  config = lib.mkIf cfg.enable {
    # microvm.nix uses eth0 for the first virtio-net interface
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
        address = cfg.ipv4;
        prefixLength = 24;
      }
    ];

    fileSystems."/mnt/NAS" = lib.mkIf cfg.nasMount.enable {
      device = "192.168.0.33:/mnt/user/Babylon";
      fsType = "nfs";
    };

    microvm = {
      hypervisor = cfg.hypervisor;
      mem = cfg.mem;
      vcpu = cfg.vcpu;

      interfaces = [
        {
          type = "tap";
          id = "tap-${config.networking.hostName}";
          mac = cfg.mac;
        }
      ];

      volumes = [
        {
          image = "${config.networking.hostName}-var.img";
          mountPoint = "/var";
          size = cfg.varSize; # 120 GiB — containerd cache, k3s state, nix overlay
        }
      ];
    }
    # Share the host nix store read-only (QEMU only — 9p/virtiofs shares are
    # not implemented for Firecracker; FC guests carry their store in the
    # root image instead). microvm.nix overlays a writable tmpfs layer so
    # the VM sees a normal /nix/store.
    // lib.optionalAttrs (cfg.hypervisor == "qemu") {
      shares = [
        {
          tag = "ro-store";
          source = "/nix/store";
          mountPoint = "/nix/.ro-store";
        }
      ];
      writableStoreOverlay = "/var/nix-rw-store";
    };
  };
}
