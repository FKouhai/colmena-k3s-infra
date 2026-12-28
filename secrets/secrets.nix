let
  # Post-quantum hybrid recipients
  pq = import ./keys.nix;
in
{
  "k3s-s3-creds.yaml.age".publicKeys = [
    pq.epsylon
    pq.worker05
    pq.franky
  ];
  "cluster-token.age".publicKeys = [
    pq.epsylon
    pq.worker05
    pq.franky
    pq.worker01
    pq.worker02
    pq.worker03
    pq.worker04
  ];
  # Shared postgres password for all DBs hosted on copernico.
  "psql-password.age".publicKeys = [
    pq.copernico
    pq.franky
  ];
  "caddy-env.age".publicKeys = [
    pq.copernico
    pq.franky
    pq.oci-builder
  ];
  "seaweed-s3-env.age".publicKeys = [
    pq.copernico
    pq.franky
  ];
  # Tailscale auth key for copernico's exit-node advertisement.
  "tailscale-authkey.age".publicKeys = [
    pq.copernico
    pq.franky
  ];
  # Tailscale auth key for oci-builder's (vulkan) tailnet join.
  "tailscale-builder-authkey.age".publicKeys = [
    pq.oci-builder
    pq.franky
  ];
  # Circus (vulkan): declarative admin login / API key, binary-cache
  # signing key, webhook-secret encryption key.
  "circus-admin-password.age".publicKeys = [
    pq.oci-builder
    pq.franky
  ];
  "circus-admin-api-key.age".publicKeys = [
    pq.oci-builder
    pq.franky
  ];
  "circus-signing-key.age".publicKeys = [
    pq.oci-builder
    pq.franky
  ];
  "circus-webhook-encryption-key.age".publicKeys = [
    pq.oci-builder
    pq.franky
  ];
  # Pocket ID OIDC client secret for Circus dashboard login.
  "circus-oidc-client-secret.age".publicKeys = [
    pq.oci-builder
    pq.franky
  ];
  # GitHub token (Statuses write) for Circus native commit statuses.
  "circus-github-token.age".publicKeys = [
    pq.oci-builder
    pq.franky
  ];

  # K8s API OIDC drop-in (Pocket ID issuer + kubectl client ID). Content is
  # the full config.yaml.d snippet, so identifiers stay out of the public repo.
  "k8s-oidc.yaml.age".publicKeys = [
    pq.worker05
    pq.franky
  ];
  # OpenCode provider key env (OPENCODE_API_KEY=...) for reviewer guest.
  # pq.reviewer added after first-boot identity generation + rekey.
  "opencode-env.age".publicKeys = [
    pq.reviewer
    pq.franky
  ];
  "opencode-server-password.age".publicKeys = [
    pq.reviewer
    pq.franky
  ];
  "opencode-webhook-secret.age".publicKeys = [
    pq.reviewer
    pq.franky
  ];
  "opencode-gitea-token.age".publicKeys = [
    pq.reviewer
    pq.franky
  ];
}
