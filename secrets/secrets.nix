let
  epsylon = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDAJvbUOsV3cQoQqLoYtWC+D5iK/jJQSv5hGUncMchNH";
  worker01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMsodbjN8n5+cGgrzv9CzjfZmNg9SC9cVF+2saOlvT/+ root@nixos";
  worker02 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGXozSZ5kELvFtgABUo01zW57a2Fwr77dAi21uffPFai root@nixos";
  worker03 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAvGxL7f4+s2a0u8xeMUz/DJPMQqp1wao0vtKd6k18CT";
  worker04 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA2rton5QkrU9wsqod0IXWxxEU+PXZwLazRj6kOuZtC9";
  worker05 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ5PUBhb0OUgUsuEehNr3i+rblWBHtkkv3X0BXsDPXNn root@nixos";
  franky = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFyWsnvAIM23SRQCW4AIPKeNhVeCWtez/CV1hDegCunC";
  copernico = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINmlQTkbekyaFdhbzPVIEGOu1TjHj96xhiQUzhD7vFEP root@copernico";
  # Post-quantum hybrid recipients. During transition every file carries
  # BOTH classical and PQ recipients (decryptable everywhere, PQ benefit
  # not yet active). Final cutover = drop the classical lists + `agenix -r`.
  pq = import ./keys.nix;
in
{
  "k3s-s3-creds.yaml.age".publicKeys = [
    epsylon
    worker05
    franky
    pq.epsylon
    pq.worker05
    pq.franky
  ];
  "cluster-token.age".publicKeys = [
    epsylon
    worker05
    franky
    worker01
    worker02
    worker03
    worker04
    pq.epsylon
    pq.worker05
    pq.franky
    pq.worker01
    pq.worker02
    pq.worker03
    pq.worker04
  ];
  # Shared postgres password for all DBs hosted on copernico.
  # Rekey after editing recipients: `agenix -r`
  "psql-password.age".publicKeys = [
    copernico
    franky
    pq.copernico
    pq.franky
  ];
  "caddy-env.age".publicKeys = [
    copernico
    franky
    pq.copernico
    pq.franky
  ];
  "seaweed-s3-env.age".publicKeys = [
    copernico
    franky
    pq.copernico
    pq.franky
  ];
  # Tailscale auth key for copernico's exit-node advertisement.
  # Generate in admin console (reusable key), then `agenix -e secrets/tailscale-authkey.age`.
  "tailscale-authkey.age".publicKeys = [
    copernico
    franky
    pq.copernico
    pq.franky
  ];
  # K8s API OIDC drop-in (Pocket ID issuer + kubectl client ID). Content is
  # the full config.yaml.d snippet, so identifiers stay out of the public repo.
  # Rekey after editing recipients: `agenix -r`
  "k8s-oidc.yaml.age".publicKeys = [
    worker05
    franky
    pq.worker05
    pq.franky
  ];
}
