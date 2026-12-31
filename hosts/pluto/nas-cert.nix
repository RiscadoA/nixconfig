# TLS certificate for the apps on the Synology NAS, which proxies them itself.
# Pluto issues and renews it, and the NAS pulls it daily (see nas-cert-pull.sh).
# The DNS rewrites live in the CoreDNS zone in system.nix.
{ pkgs, ... }:
let
  domain = name: "${name}.home.riscadoa.com";
  certDir = "/var/lib/acme/nas";
  sshPort = 2222; # Tailscale SSH takes over port 22 on the tailnet.

  send = pkgs.writeShellScript "send-nas-cert" ''
    exec ${pkgs.gnutar}/bin/tar -C ${certDir} -chf - cert.pem chain.pem fullchain.pem key.pem
  '';
in
{
  security.acme.certs.nas = {
    domain = domain "jellyfin";
    extraDomainNames = map domain [ "seerr" "radarr" "sonarr" "prowlarr" "qbittorrent" ];
    group = "nas-cert";
  };

  users.groups.nas-cert = { };
  users.users.nas-cert = {
    isSystemUser = true;
    group = "nas-cert";
    shell = pkgs.bashInteractive; # Needed to run the forced command.
    # The NAS's key can only read this certificate, and only from the NAS.
    openssh.authorizedKeys.keys = [
      ''restrict,from="100.121.196.112",command="${send}" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIChp+oQC+0/3JBiCX+JHO62KZ5xZjNOsxJsCkbw3/Jsj nas-cert''
    ];
  };

  services.openssh.ports = [ 22 sshPort ];
  services.openssh.settings.AllowUsers = [ "nas-cert" ];
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ sshPort ];
}
