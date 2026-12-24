{ config, lib, pkgs, agenix, ... }:

{
  imports = [
    ../modules/common.nix
    ../modules/microvm
    ../modules/k3s
  ];

  networking.hostName = "worker03";

  microvmGuest = {
    enable = true;
    ipv4 = "192.168.0.104";
    mac = "02:00:00:00:00:02";
  };

  cluster.k3s = {
    enable = true;
    role = "worker";
  };

  system.stateVersion = "24.11";
}
