# modules/home/desktop/apps/keepassxc.nix
#
# Author: Ricardo Antunes <me@riscadoa.com>
# URL:    https://github.com/RiscadoA/nixconfig
#
# KeePassXC home configuration, with browser integration and a rofi menu.

{ lib, config, pkgs, ... }:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.modules.desktop.apps.keepassxc;

  # keepmenu calls a bare wl-copy. Mark what it copies as sensitive, so that
  # cliphist doesn't keep passwords in its history.
  sensitive-wl-copy = pkgs.writeShellScriptBin "wl-copy" ''
    exec ${pkgs.wl-clipboard}/bin/wl-copy --sensitive "$@"
  '';

  keepmenu = pkgs.writeShellScriptBin "keepmenu" ''
    PATH=${lib.makeBinPath [ sensitive-wl-copy pkgs.wtype ]}:$PATH
    exec ${pkgs.keepmenu}/bin/keepmenu "$@"
  '';
in
{
  options.modules.desktop.apps.keepassxc.enable = mkEnableOption "keepassxc";

  config = mkIf cfg.enable {
    home.packages = [ pkgs.keepassxc keepmenu ];

    xdg.configFile."keepmenu/config.ini".text = ''
      [dmenu]
      dmenu_command = ${config.programs.rofi.package}/bin/rofi -dmenu -i

      [dmenu_passphrase]
      obscure = True

      [database]
      database_1 = ${config.home.homeDirectory}/passwords/passwords.kdbx
      pw_cache_period_min = 60
      type_library = wtype
    '';

    programs.firefox = mkIf config.modules.desktop.apps.firefox.enable {
      nativeMessagingHosts = [ pkgs.keepassxc ];
      policies.ExtensionSettings."keepassxc-browser@keepassxc.org" = {
        installation_mode = "normal_installed";
        install_url = "https://addons.mozilla.org/firefox/downloads/latest/keepassxc-browser/latest.xpi";
      };
    };
  };
}
