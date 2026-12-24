{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf config.observability.alloy.enable {
    services.alloy = {
      enable = true;
    };
    environment.etc."alloy/config.alloy".text = ''
      // NOTE: __journal_* internal labels are dropped by loki.source.journal
      // *before* forwarding, so relabel rules must be passed via relabel_rules
      // (applied inside the source). A standalone loki.relabel chained in
      // forward_to never sees __journal__systemd_unit and silently adds no
      // `unit` label, which is how the Postgres-dump alert broke.
      loki.relabel "journal" {
        forward_to = []
        rule {
          source_labels = ["__journal__systemd_unit"]
          target_label  = "unit"
        }
      }

      loki.source.journal "read" {
        forward_to    = [loki.write.endpoint.receiver]
        relabel_rules = loki.relabel.journal.rules
        labels     = {job = "systemd-journal", host = "${config.networking.hostName}"}
        max_age    = "12h"
      }

      loki.write "endpoint" {
        endpoint {
          url = "${config.observability.lokiUrl}"
        }
      }
    '';
  };
}
