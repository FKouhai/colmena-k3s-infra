{
  config,
  pkgs,
  ...
}:

{
  imports = [ ./projects.nix ];

  programs.ssh.knownHosts."kraken-builder" = {
    hostNames = [ "kraken.tailde593.ts.net" ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIMKNtRP+7S2gVUaZPN0q4iae+LK2/neJjpnnTs3LGpB";
  };

  nix = {
    distributedBuilds = true;

    settings = {
      min-free = 16106127360; # 15 GiB
      max-free = 32212254720; # 30 GiB
    };
    buildMachines = [
      {
        hostName = "kraken.tailde593.ts.net";
        sshUser = "franky";
        sshKey = "/root/.ssh/id_ed25519";
        system = "x86_64-linux";
        supportedFeatures = [ "big-parallel" ];
        mandatoryFeatures = [ ];
        maxJobs = 4;
        protocol = "ssh-ng";
        publicHostKey = "a3Jha2VuLnRhaWxkZTU5My50cy5uZXQgc3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUlNS050UlArN1MyZ1ZVYVpQTjBxNGlhZStMSzIvbmVKanBublRzM0xHcEI=";
      }
    ];
  };

  services.circus = {
    enable = true;
    server.enable = true;
    evaluator.enable = true;
    queueRunner.enable = true;

    settings = {
      server = {
        host = "127.0.0.1";
        port = 3000;
        force_secure_cookies = true;
        rate_limit_rps = 100;
        rate_limit_burst = 20;
        webhook_secret_encryption_key_file = config.age.secrets.circus-webhook-encryption-key.path;
      };

      evaluator = {
        poll_interval = 300;
        restrict_eval = true;
      };

      queue_runner = {
        workers = 1;
        build_timeout = 7200;
        local_systems = [
          "aarch64-linux"
          "x86_64-linux"
        ];
        local_features = [ "big-parallel" ];
      };

      gc = {
        enabled = true;
        max_age_days = 21;
        keep_successful_builds = 3;
      };

      cache = {
        enabled = true;
        cache_url = "https://cache.fkouhailabs.net/nix-cache";
      };

      logs.compress = true;

      notifications = {
        public_url = "https://oci-builder.tailde593.ts.net";
        github_token_file = config.age.secrets.circus-github-token.path;
      };

      signing = {
        enabled = true;
        key_file = config.age.secrets.circus-signing-key.path;
        public_key = "circus-1:agt2bH8qL7nOXFh1RwCh3QGgGwVQkH235fKs+h09kNo=";
      };

      oauth.oidc.pocketid = {
        display_name = "Pocket ID";
        issuer_url = "https://id.fkouhailabs.net";
        client_id = "915120e8-4647-4d1f-a5db-009ff7558f1a";
        client_secret_file = config.age.secrets.circus-oidc-client-secret.path;
        redirect_uri = "https://oci-builder.tailde593.ts.net/api/v1/auth/oidc/pocketid/callback";
        allowed_groups = [ "admin" ];
        role_mappings = [
          {
            group = "admin";
            role = "admin";
          }
        ];
      };

      declarative = {
        users = [
          {
            username = "admin";
            email = "admin@example.org";
            password_file = config.age.secrets.circus-admin-password.path;
            role = "admin";
          }
        ];
        api_keys = [
          {
            name = "admin-key";
            key_file = config.age.secrets.circus-admin-api-key.path;
            role = "admin";
          }
        ];
      };
    };
  };

  services.caddy = {
    enable = true;
    package = pkgs.caddy.withPlugins {
      plugins = [ "github.com/caddy-dns/cloudflare@v0.2.4" ];
      hash = "sha256-rpvV/CHi6aqTqJbMtoSDuOUIENkhOdXwbOiXtOkJEmw=";
    };
    virtualHosts."cache.fkouhailabs.net".extraConfig = ''
      bind 10.0.0.76

      tls {
        dns cloudflare {env.CF_API_TOKEN}
        resolvers 1.1.1.1
        propagation_timeout 300s
      }

      handle /nix-cache/* {
        reverse_proxy 127.0.0.1:3000
      }

      handle {
        respond "not found" 404
      }
    '';
  };

  systemd.services.caddy.serviceConfig.EnvironmentFile = [ config.age.secrets.caddy-env.path ];

  networking.firewall.allowedTCPPorts = [ 443 ];

  age.secrets = {
    circus-admin-password.file = ../../secrets/circus-admin-password.age;
    circus-admin-api-key.file = ../../secrets/circus-admin-api-key.age;
    circus-signing-key.file = ../../secrets/circus-signing-key.age;
    circus-webhook-encryption-key.file = ../../secrets/circus-webhook-encryption-key.age;
    circus-oidc-client-secret.file = ../../secrets/circus-oidc-client-secret.age;
    circus-github-token.file = ../../secrets/circus-github-token.age;
    caddy-env.file = ../../secrets/caddy-env.age;
  };
}
