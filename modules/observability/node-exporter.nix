{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf config.observability.nodeExporter.enable {
    services.prometheus.exporters.node = {
      enable = true;
      enabledCollectors = [ "systemd" ];
      openFirewall = true;
    };
  };
}
