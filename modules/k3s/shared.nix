{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.cluster.k3s;
in
{
  config = lib.mkIf cfg.enable {
    age.secrets.cluster-token = {
      file = ../../secrets/cluster-token.age;
      path = "/etc/rancher/k3s/token";
      owner = "root";
      mode = "0400";
    };

    services.k3s = {
      package = pkgs.k3s;
      enable = true;
      tokenFile = config.age.secrets.cluster-token.path;
    };
  };
}
