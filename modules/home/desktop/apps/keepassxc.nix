# modules/home/desktop/apps/keepassxc.nix
#
# Author: Ricardo Antunes <me@riscadoa.com>
# URL:    https://github.com/RiscadoA/nixconfig
#
# KeePassXC home configuration, with browser integration and a rofi menu.

{ lib, config, pkgs, configDir, ... }:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.modules.desktop.apps.keepassxc;

  python = pkgs.python3.withPackages (ps: [ ps.pykeepass ]);

  rofi-keepass = pkgs.writeShellScriptBin "rofi-keepass" ''
    PATH=${lib.makeBinPath [ config.programs.rofi.package pkgs.wl-clipboard pkgs.keyutils ]}:$PATH
    exec ${python}/bin/python3 -I ${configDir + "/rofi-keepass.py"}
  '';
in
{
  options.modules.desktop.apps.keepassxc.enable = mkEnableOption "keepassxc";

  config = mkIf cfg.enable {
    home.packages = [ pkgs.keepassxc rofi-keepass ];

    programs.firefox = mkIf config.modules.desktop.apps.firefox.enable {
      nativeMessagingHosts = [ pkgs.keepassxc ];
      policies.ExtensionSettings."keepassxc-browser@keepassxc.org" = {
        installation_mode = "normal_installed";
        install_url = "https://addons.mozilla.org/firefox/downloads/latest/keepassxc-browser/latest.xpi";
      };
    };
  };
}
