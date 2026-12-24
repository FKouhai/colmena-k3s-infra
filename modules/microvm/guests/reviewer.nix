{
  config,
  lib,
  pkgs,
  agenix,
  ...
}:

{
  imports = [
    ../../common.nix
    ../default.nix
    ../../opencode.nix
    ../../opencode-webhook.nix
  ];

  networking.hostName = "reviewer";

  microvmGuest = {
    enable = true;
    ipv4 = "192.168.0.107";
    mac = "02:00:00:00:00:06";
    mem = 1536;
    vcpu = 2;
    varSize = 4096;
    hypervisor = "firecracker";
  };

  # Webhook port: only from k3s node IPs (Gitea pods SNAT to node LAN IPs),
  # not LAN-wide. 22 (ssh) + 4096 (opencode server) stay open as usual.
  networking.firewall = {
    allowedTCPPorts = lib.mkForce [ 22 4096 ];
    extraCommands = ''
      nft add rule inet filter input ip saddr { 192.168.0.101, 192.168.0.102, 192.168.0.103, 192.168.0.104, 192.168.0.105, 192.168.0.106 } tcp dport 8090 accept
    '';
  };

  age.secrets.opencode-server-password = {
    file = ../../../secrets/opencode-server-password.age;
    owner = "opencode";
  };
  age.secrets.opencode-env = {
    file = ../../../secrets/opencode-env.age;
  };

  services.opencode-server = {
    enable = true;
    passwordFile = config.age.secrets.opencode-server-password.path;
    environmentFile = config.age.secrets.opencode-env.path;
  };

  # Webhook glue (secret files created during Gitea-side setup):
  # - opencode-webhook-secret: shared HMAC secret with the Gitea webhooks
  # - opencode-gitea-token: bot token (PR comments + repo read for clones)
  age.secrets.opencode-webhook-secret = {
    file = ../../../secrets/opencode-webhook-secret.age;
    owner = "opencode";
  };
  age.secrets.opencode-gitea-token = {
    file = ../../../secrets/opencode-gitea-token.age;
    owner = "opencode";
  };

  services.opencode-webhook = {
    enable = true;
    botUsername = "review_bot";
    webhookSecretFile = config.age.secrets.opencode-webhook-secret.path;
    giteaTokenFile = config.age.secrets.opencode-gitea-token.path;
    model = "opencode-go/muse-ember-1.1";
    environmentFile = config.age.secrets.opencode-env.path;
  };

  system.stateVersion = "24.11";
}
