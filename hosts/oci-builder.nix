{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ../modules/common.nix
    ../modules/storage-maintenance.nix
  ];

  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";

  networking = {
    hostName = "oci-builder";

    networkmanager.enable = lib.mkForce false;
    useNetworkd = true;
    useDHCP = false;
    defaultGateway = lib.mkForce null;
    nameservers = lib.mkForce [ ];
  };

  systemd.network = {
    enable = true;
    networks."10-default" = {
      matchConfig.Name = "e*";
      networkConfig.DHCP = "yes";
    };
  };

  services.resolved.enable = true;

  boot = {
    kernelPackages = pkgs.linuxPackages_latest;

    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };

    initrd = {
      availableKernelModules = [
        "virtio_blk"
        "virtio_pci"
        "virtio_scsi"
        "virtio_net"
      ];
      kernelModules = [
        "virtio_pci"
        "virtio_blk"
        "virtio_scsi"
        "nls_cp437"
        "nls_ascii"
      ];
    };

    kernelParams = [ "console=ttyAMA0,115200n8" ];
  };

  environment.systemPackages = with pkgs; [ kexec-tools ];

  system.stateVersion = "24.11";
}
