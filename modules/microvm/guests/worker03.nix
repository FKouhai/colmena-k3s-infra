{
  config,
  lib,
  pkgs,
  agenix,
  ...
}:

{
  imports = [
    ../../common.nix
    ../default.nix
    ../../k3s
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
