{ config, lib, pkgs, agenix, ... }:

{
  imports = [
    ../modules/common.nix
    ../modules/microvm
    ../modules/k3s
  ];

  networking.hostName = "worker04";

  microvmGuest = {
    enable = true;
    ipv4 = "192.168.0.105";
    mac = "02:00:00:00:00:03";
    nasMount.enable = true;
  };

  cluster.k3s = {
    enable = true;
    role = "worker";
  };

  system.stateVersion = "24.11";
}
