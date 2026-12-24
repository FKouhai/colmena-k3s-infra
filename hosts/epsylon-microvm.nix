{ config, lib, pkgs, agenix, ... }:

{
  imports = [
    ../modules/common.nix
    ../modules/microvm
    ../modules/k3s
  ];

  networking.hostName = "epsylon";

  microvmGuest = {
    enable = true;
    ipv4 = "192.168.0.106";
    mac = "02:00:00:00:00:01";
    mem = 6144;
    nasMount.enable = true;
  };

  cluster.k3s = {
    enable = true;
    role = "worker";
  };

  system.stateVersion = "24.11";
}
