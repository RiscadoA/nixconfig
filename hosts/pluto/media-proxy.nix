# Nice tailnet-only names for the media apps running on the Synology NAS.
# Their DNS rewrites live in the CoreDNS zone in system.nix.
{ lib, ... }:
let
  inherit (lib) mapAttrs' nameValuePair;

  domain = "home.riscadoa.com";
  synology = "100.121.196.112";

  ports = {
    jellyfin = 8096;
    seerr = 5055;
    radarr = 7878;
    sonarr = 8989;
    prowlarr = 9696;
    qbittorrent = 8080;
  };
in
{
  # A wildcard keeps the service names out of certificate transparency logs.
  security.acme.certs.${domain}.domain = "*.${domain}";

  services.nginx.virtualHosts = mapAttrs'
    (name: port: nameValuePair "${name}.${domain}" {
      useACMEHost = domain;
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://${synology}:${toString port}";
        proxyWebsockets = true;
        # Don't spool media streams through Pluto's disk.
        extraConfig = lib.optionalString (name == "jellyfin") "proxy_buffering off;";
      };
    })
    ports;
}
