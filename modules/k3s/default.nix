{
  config,
  lib,
  ...
}:
let
  cfg = config.cluster.k3s;
in
{
  imports = [
    ./shared.nix
    ./master.nix
    ./worker.nix
    ./microvm.nix
  ];

  options.cluster.k3s = {
    enable = lib.mkEnableOption "k3s cluster node";

    role = lib.mkOption {
      type = lib.types.enum [
        "worker"
        "master"
      ];
      description = "k3s role: master (single control plane) or worker (agent)";
    };

    serverAddr = lib.mkOption {
      type = lib.types.str;
      default = "https://192.168.0.101:6443";
      description = "k3s server URL workers join (worker role only)";
    };
  };

  config.assertions = [
    {
      assertion = !cfg.enable || cfg.role == "master" || cfg.serverAddr != "";
      message = "cluster.k3s.serverAddr must be set for the worker role";
    }
  ];
}
