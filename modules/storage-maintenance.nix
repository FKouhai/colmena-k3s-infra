{
  nix = {
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };

    settings.auto-optimise-store = true;
  };

  services.journald.settings.Journal = {
    SystemMaxUse = "200M";
    SystemMaxFileSize = "50M";
    RuntimeMaxUse = "100M";
    MaxRetentionSec = "7day";
  };
}
