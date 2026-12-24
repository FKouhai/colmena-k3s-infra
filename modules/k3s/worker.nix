{
  config,
  lib,
  ...
}:
let
  cfg = config.cluster.k3s;
in
{
  config = lib.mkIf (cfg.enable && cfg.role == "worker") {
    services.k3s = {
      role = "agent";
      serverAddr = cfg.serverAddr;
    };
  };
}
