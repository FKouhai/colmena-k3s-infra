{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ./worker01-hardware-configuration.nix
    ../modules/common.nix
    ../modules/hardware
    ../modules/storage-maintenance.nix
    ../modules/k3s
  ];

  cluster.k3s = {
    enable = true;
    role = "worker";
  };

  networking.hostName = "worker01";
  networking.interfaces.end0.useDHCP = false;
  networking.interfaces.end0.ipv4.addresses = [
    {
      address = "192.168.0.102";
      prefixLength = 24;
    }
  ];

  system.stateVersion = "24.11";
}
