{
  config,
  lib,
  pkgs,
  ...
}:

{
  age.identityPaths = lib.mkForce [
    "/var/lib/ssh/ssh_host_ed25519_key"
    "/var/lib/age/pq-identity"
  ];

  services.openssh.hostKeys = [
    {
      path = "/var/lib/ssh/ssh_host_ed25519_key";
      type = "ed25519";
    }
    {
      path = "/var/lib/ssh/ssh_host_rsa_key";
      type = "rsa";
      bits = 4096;
    }
  ];

  systemd = {
    tmpfiles.rules = [
      "d /var/lib/ssh 0700 root root -"
      "d /var/lib/age 0700 root root -"
    ];

    services.sshd = {
      after = [ "var.mount" ];
      wants = [ "var.mount" ];
    };

    # First-boot PQ age identity: generates /var/lib/age/pq-identity (and the
    # harvestable .pub) once; the private key never leaves the guest. Operator
    # flow: boot → copy pq-identity.pub into secrets/keys.nix (pq.<host>) →
    # create .age files → rekey → rebuild with secrets enabled.
    services.pq-identity = {
      description = "Generate post-quantum age identity (first boot)";
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionPathExists = "!/var/lib/age/pq-identity";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = [
          "${lib.getExe' pkgs.age "age-keygen"} -pq -o /var/lib/age/pq-identity"
          "${lib.getExe' pkgs.age "age-keygen"} -y -o /var/lib/age/pq-identity.pub /var/lib/age/pq-identity"
        ];
      };
    };
  };

}
