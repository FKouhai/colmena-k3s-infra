{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf config.observability.smartmon.enable {
    services = {
      smartd = {
        enable = true;
        autodetect = true;
      };

      prometheus.exporters.smartctl = {
        enable = true;
        port = 9633;
      };
    };
  };
}
