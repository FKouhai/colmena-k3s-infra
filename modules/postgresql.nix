{
  config,
  lib,
  pkgs,
  agenix,
  ...
}:

{
  age.secrets.psql-password = {
    file = ../secrets/psql-password.age;
    owner = "postgres";
    mode = "0400";
  };

  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_17;
    enableTCPIP = true;
    initialScript = pkgs.writeText "copernico-init.sql" ''
      \set pw `cat ${config.age.secrets.psql-password.path}`
      ALTER ROLE postgres WITH PASSWORD :'pw';
      SELECT 'CREATE DATABASE "atuin" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'atuin')\gexec
      SELECT 'CREATE DATABASE "grafana" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'grafana')\gexec
      SELECT 'CREATE DATABASE "openbao" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'openbao')\gexec
      SELECT 'CREATE DATABASE "sonarr_main" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'sonarr_main')\gexec
      SELECT 'CREATE DATABASE "sonarr_log" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'sonarr_log')\gexec
      SELECT 'CREATE DATABASE "radarr_main" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'radarr_main')\gexec
      SELECT 'CREATE DATABASE "radarr_log" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'radarr_log')\gexec
      SELECT 'CREATE DATABASE "prowlarr_main" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'prowlarr_main')\gexec
      SELECT 'CREATE DATABASE "prowlarr_log" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'prowlarr_log')\gexec
      SELECT 'CREATE DATABASE "pocketid" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'pocketid')\gexec
      SELECT 'CREATE DATABASE "gitea" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'gitea')\gexec
      SELECT 'CREATE DATABASE "homarr" OWNER postgres'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'homarr')\gexec
    '';

    authentication = lib.mkOverride 10 ''
      local all all peer
      host all all 192.168.0.0/24 scram-sha-256
      host all all 127.0.0.1/32 scram-sha-256
      host all all ::1/128 scram-sha-256
    '';
  };

  environment.systemPackages = [ config.services.postgresql.package ];

  systemd.tmpfiles.rules = [
    "d /var/backup 0755 root root -"
    "d /var/backup/postgresql 0700 postgres postgres -"
  ];

  services.prometheus.exporters.postgres = {
    enable = true;
    port = 9187;
    runAsLocalSuperUser = true;
  };

  networking.firewall.interfaces.br0.allowedTCPPorts = [
    5432
    9187
  ];

  systemd.services.postgres-dump-all = {
    description = "Nightly pg_dump of all hosted databases";
    serviceConfig = {
      Type = "oneshot";
      User = "postgres";
      ExecStartPre = "+${pkgs.coreutils}/bin/install -d -m0700 -o postgres -g postgres /var/backup/postgresql";
    };
    script = ''
      mkdir -p /var/backup/postgresql
      # Enumerate live DBs instead of a hardcoded list (previously missed
      # tinyauth, rss_outbox, rss_config, rss_aggregator entirely).
      for db in $(${config.services.postgresql.package}/bin/psql -tAc "SELECT datname FROM pg_database WHERE datistemplate = false"); do
        ${config.services.postgresql.package}/bin/pg_dump "$db" \
          | ${pkgs.zstd}/bin/zstd -f -o /var/backup/postgresql/"$db"-$(date +%F).sql.zst
      done
      find /var/backup/postgresql -name '*.sql.zst' -mtime +7 -delete
    '';
    startAt = "02:00";
  };

  systemd.services.postgres-dump-sync = {
    description = "Sync postgres dumps to NAS";
    after = [
      "postgres-dump-all.service"
      "mnt-NAS.mount"
    ];
    requires = [ "mnt-NAS.mount" ];
    script = ''
      mkdir -p /mnt/NAS/backups/postgresql
      ${pkgs.rsync}/bin/rsync -a --no-owner --no-group --delete /var/backup/postgresql/ /mnt/NAS/backups/postgresql/
    '';
    startAt = "02:30";
  };
}
