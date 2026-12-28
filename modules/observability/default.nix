{ lib, ... }:
{
  imports = [
    ./alloy.nix
    ./node-exporter.nix
    ./smartmon.nix
  ];

  options.observability = {
    alloy.enable = lib.mkEnableOption "Alloy journal shipping to Loki";
    alloy.prometheusRemoteWrite.enable = lib.mkEnableOption "Alloy Prometheus scrape + remote_write (push model for hosts the Prometheus server cannot scrape)";
    alloy.prometheusRemoteWrite.url = lib.mkOption {
      type = lib.types.str;
      default = "https://prometheus.fkouhailabs.net/api/v1/write";
      description = "Prometheus remote-write endpoint";
    };
    alloy.prometheusRemoteWrite.scrapeTargets = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            address = lib.mkOption {
              type = lib.types.str;
              description = "host:port to scrape";
            };
            metricsPath = lib.mkOption {
              type = lib.types.str;
              default = "/metrics";
            };
            scheme = lib.mkOption {
              type = lib.types.str;
              default = "http";
            };
          };
        }
      );
      default = { };
      description = "Named scrape targets forwarded to remote_write; job label = target name, instance label = networking.hostName";
    };
    nodeExporter.enable = lib.mkEnableOption "Prometheus node exporter";
    smartmon.enable = lib.mkEnableOption "smartd + smartctl exporter";
    lokiUrl = lib.mkOption {
      type = lib.types.str;
      default = "https://loki.fkouhailabs.net/loki/api/v1/push";
      description = "Loki push endpoint for Alloy log shipping";
    };
  };
}
