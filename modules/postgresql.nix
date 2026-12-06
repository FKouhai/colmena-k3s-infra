# PostgreSQL on copernico (.19) — native service, no microVM.
# Hosts all six app DBs (same role/DB names as the NAS source so
# pg_dump/restore is a straight copy). Same major as source (17.x).
# Apps connect as the postgres superuser today, mirrored as-is;
# per-app least-privilege roles are a follow-up, not this move.
{
  config,
  lib,
  pkgs,
  agenix,
  ...
}:

{
  # Single shared postgres password for all DBs on this host.
  age.secrets.psql-password = {
    file = ../secrets/psql-password.age;
    owner = "postgres";
    mode = "0400";
  };

  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_17;
    # Listen on all; firewall below decides who gets in.
    enableTCPIP = true;
    # Self-contained first-init: password + DBs from the agenix
    # secret (read at runtime via psql backticks, so nothing leaks
    # into the store). Runs once ever; password rotation is manual.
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
    # NOTE: pods reach .19 SNAT'd to their node's LAN IP (Cilium BPF
    # masquerades everything outside 10.42.0.0/16), so Postgres sees
    # 192.168.0.0/24 sources, never pod IPs. HBA must allow the LAN.
    authentication = lib.mkOverride 10 ''
      local all all peer
      host all all 192.168.0.0/24 scram-sha-256
      host all all 127.0.0.1/32 scram-sha-256
      host all all ::1/128 scram-sha-256
    '';
  };

  # Client tools on PATH for manual maintenance (dumps, psql).
  environment.systemPackages = [ config.services.postgresql.package ];

  # The dump service runs as the postgres user and needs its target dir to
  # exist with the right ownership (mkdir as postgres cannot create
  # /var/backup). tmpfiles owns creation at boot, ExecStartPre covers the
  # case where the dir goes missing at runtime.
  systemd.tmpfiles.rules = [
    "d /var/backup 0755 root root -"
    "d /var/backup/postgresql 0700 postgres postgres -"
  ];

  # postgres_exporter for Prometheus. Runs as the postgres OS user with
  # peer auth, so no password in config. Scraped as 192.168.0.19:9187.
  services.prometheus.exporters.postgres = {
    enable = true;
    port = 9187;
    runAsLocalSuperUser = true;
  };

  # Pods reach .19 over the LAN bridge. (tailscale0 is a trusted interface,
  # so tailnet peers can also reach it — authenticated mesh, acceptable.)
  networking.firewall.interfaces.br0.allowedTCPPorts = [ 5432 9187 ];

  # Nightly compressed dumps of every hosted DB, 7-day local retention.
  # postgres-dump-sync below mirrors them to the NAS (off-box copy).
  systemd.services.postgres-dump-all = {
    description = "Nightly pg_dump of all hosted databases";
    serviceConfig = {
      Type = "oneshot";
      User = "postgres";
      # Belt-and-braces: mkdir as root so a missing /var/backup (tmpfiles
      # didn't run, dir deleted) can't fail the 02:00 job with
      # "cannot create directory '/var/backup': Permission denied".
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

  # Nightly mirror of the local dumps to the NAS (separate physical box).
  # Best-effort by design: dumps always land locally first, so a down or
  # unmounted NAS only fails this unit. RequiresMountsFor keeps it from
  # running half-blind; nofail on the mount keeps boot green regardless.
  systemd.services.postgres-dump-sync = {
    description = "Sync postgres dumps to NAS";
    after = [
      "postgres-dump-all.service"
      "mnt-NAS.mount"
    ];
    requires = [ "mnt-NAS.mount" ];
    script = ''
      mkdir -p /mnt/NAS/backups/postgresql
      # NAS is NFS with root squash: -a tries to chown and exits 23.
      # Ownership on the NAS copy doesn't matter, so skip it.
      ${pkgs.rsync}/bin/rsync -a --no-owner --no-group --delete /var/backup/postgresql/ /mnt/NAS/backups/postgresql/
    '';
    startAt = "02:30";
  };
}
