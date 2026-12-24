{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.opencode-server;
in
{
  options.services.opencode-server = {
    enable = lib.mkEnableOption "OpenCode server (opencode serve)";

    port = lib.mkOption {
      type = lib.types.port;
      default = 4096;
      description = "Port the OpenCode server listens on";
    };

    hostname = lib.mkOption {
      type = lib.types.str;
      default = "0.0.0.0";
      description = "Bind address for opencode serve (firewall scopes exposure)";
    };

    passwordFile = lib.mkOption {
      type = lib.types.path;
      description = "File containing the server password (OPENCODE_SERVER_PASSWORD), e.g. an agenix secret path";
    };

    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "Env file with provider credentials (e.g. OPENCODE_API_KEY), e.g. an agenix secret path";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.opencode = {
      isSystemUser = true;
      group = "opencode";
      home = "/var/lib/opencode";
      description = "OpenCode server";
      # System users default to nologin, which breaks tool execution ("This
      # account is currently not available") — give the agent a real shell.
      shell = pkgs.bash;
    };
    users.groups.opencode = { };

    networking.firewall.allowedTCPPorts = [ cfg.port ];

    systemd.services.opencode-server = {
      description = "OpenCode server";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      path = [ pkgs.git ];
      serviceConfig = {
        User = "opencode";
        Group = "opencode";
        Type = "simple";
        Restart = "on-failure";
        RestartSec = 5;
        EnvironmentFile = lib.mkIf (cfg.environmentFile != null) [ cfg.environmentFile ];
        StateDirectory = "opencode";
        WorkingDirectory = "/var/lib/opencode";
        ExecStart = "${
          pkgs.writeShellScript "opencode-server" ''
            set -eu
            export OPENCODE_SERVER_PASSWORD="$(${lib.getExe' pkgs.coreutils "cat"} ${lib.escapeShellArg (toString cfg.passwordFile)})"
            exec ${pkgs.opencode}/bin/opencode serve --hostname ${cfg.hostname} --port ${toString cfg.port}
          ''
        }";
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
