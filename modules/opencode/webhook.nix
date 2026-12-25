{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.opencode-webhook;
  script = pkgs.writeText "opencode-webhook.py" (builtins.readFile ./opencode-webhook.py);
in
{
  options.services.opencode-webhook = {
    enable = lib.mkEnableOption "OpenCode PR-review webhook receiver (Gitea)";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8090;
      description = "Port the webhook receiver listens on";
    };

    bind = lib.mkOption {
      type = lib.types.str;
      default = "0.0.0.0";
      description = "Bind address (firewall scopes exposure)";
    };

    webhookSecretFile = lib.mkOption {
      type = lib.types.path;
      description = "File with the Gitea webhook HMAC secret (e.g. agenix secret path)";
    };

    giteaTokenFile = lib.mkOption {
      type = lib.types.path;
      description = "File with the Gitea bot token (PR comment + clone read access)";
    };

    giteaApiBase = lib.mkOption {
      type = lib.types.str;
      default = "https://git.fkouhailabs.net/api/v1";
      description = "Gitea API base URL";
    };

    botUsername = lib.mkOption {
      type = lib.types.str;
      default = "opencode-bot";
      description = "Bot user login (its own comments never retrigger)";
    };

    model = lib.mkOption {
      type = lib.types.str;
      description = "Model for headless reviews, e.g. opencode-go/muse-ember-1.1";
    };

    trigger = lib.mkOption {
      type = lib.types.str;
      default = "/opencode review";
      description = "PR comment prefix that triggers a review";
    };

    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Env file with provider credentials for `opencode run` (e.g. agenix template)";
    };
  };

  config = lib.mkIf cfg.enable {
    # Default code-review skill, injected into review workspaces that don't
    # ship their own .opencode/skills/code-review/SKILL.md.
    environment.etc."opencode-webhook/skills/code-review/SKILL.md".text =
      builtins.readFile ./opencode-webhook-skill.md;

    # Read-only review permissions for headless runs (config enforced by
    # OPENCODE_CONFIG in the unit environment).
    environment.etc."opencode-webhook/opencode.json".text = builtins.toJSON {
      "$schema" = "https://opencode.ai/config.json";
      permissions = [
        { action = "read"; resource = "*"; effect = "allow"; }
        { action = "read"; resource = "*.env"; effect = "deny"; }
        { action = "read"; resource = "*.env.*"; effect = "deny"; }
        { action = "grep"; resource = "*"; effect = "allow"; }
        { action = "glob"; resource = "*"; effect = "allow"; }
        { action = "skill"; resource = "*"; effect = "allow"; }
        { action = "websearch"; resource = "*"; effect = "allow"; }
        { action = "edit"; resource = "*"; effect = "deny"; }
        { action = "shell"; resource = "*"; effect = "deny"; }
        { action = "subagent"; resource = "*"; effect = "deny"; }
        { action = "external_directory"; resource = "*"; effect = "deny"; }
        { action = "question"; resource = "*"; effect = "deny"; }
        # webfetch: public docs/changelog domains only — LAN/private
        # ranges are denied by omission (last match wins).
        { action = "webfetch"; resource = "*"; effect = "deny"; }
        { action = "webfetch"; resource = "https://github.com/*"; effect = "allow"; }
        { action = "webfetch"; resource = "https://raw.githubusercontent.com/*"; effect = "allow"; }
        { action = "webfetch"; resource = "https://*.readthedocs.io/*"; effect = "allow"; }
        { action = "webfetch"; resource = "https://pkg.go.dev/*"; effect = "allow"; }
        { action = "webfetch"; resource = "https://docs.rs/*"; effect = "allow"; }
      ];
    };

    networking.firewall.allowedTCPPorts = [ cfg.port ];

    systemd.services.opencode-webhook = {
      description = "OpenCode PR-review webhook receiver (Gitea)";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      path = [
        pkgs.git
        pkgs.opencode
      ];
      environment = {
        WEBHOOK_BIND = cfg.bind;
        WEBHOOK_PORT = toString cfg.port;
        WEBHOOK_SECRET_FILE = toString cfg.webhookSecretFile;
        GITEA_TOKEN_FILE = toString cfg.giteaTokenFile;
        GITEA_API_BASE = cfg.giteaApiBase;
        BOT_USERNAME = cfg.botUsername;
        MODEL = cfg.model;
        TRIGGER = cfg.trigger;
        WORKSPACE_DIR = "/var/lib/opencode/workspace";
        OPENCODE_CONFIG = "/etc/opencode-webhook/opencode.json";
      };
      serviceConfig = {
        User = "opencode";
        Group = "opencode";
        Type = "simple";
        Restart = "on-failure";
        RestartSec = 5;
        WorkingDirectory = "/var/lib/opencode";
        EnvironmentFile = lib.mkIf (cfg.environmentFile != null) [ cfg.environmentFile ];
        ExecStart = "${pkgs.python3}/bin/python3 ${script}";
        UMask = "0077";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ "/var/lib/opencode" ];
      };
    };
  };
}
