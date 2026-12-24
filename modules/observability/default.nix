{ lib, ... }:
{
  imports = [
    ./alloy.nix
    ./node-exporter.nix
    ./smartmon.nix
  ];

  options.observability = {
    alloy.enable = lib.mkEnableOption "Alloy journal shipping to Loki";
    nodeExporter.enable = lib.mkEnableOption "Prometheus node exporter";
    smartmon.enable = lib.mkEnableOption "smartd + smartctl exporter";
    lokiUrl = lib.mkOption {
      type = lib.types.str;
      default = "https://loki.fkouhailabs.net/loki/api/v1/push";
      description = "Loki push endpoint for Alloy log shipping";
    };
  };
}
