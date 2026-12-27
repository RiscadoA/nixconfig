{ config, pkgs, ... }:
{
  systemd.services.pluto-deploy = {
    description = "Activate a signed Pluto release";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    restartIfChanged = false;
    stopIfChanged = false;
    path = with pkgs; [ coreutils curl jq openssh config.nix.package config.system.build.nixos-rebuild ];
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "pluto-deploy";
      StateDirectoryMode = "0700";
      WorkingDirectory = "/var/lib/pluto-deploy";
      UMask = "0077";
    };
    environment.SIGNERS = toString (pkgs.writeText "pluto-signers" (builtins.readFile ./allowed-signers));
    script = builtins.readFile ./deploy.sh;
  };

  systemd.timers.pluto-deploy = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitInactiveSec = "15min";
    };
  };
}
