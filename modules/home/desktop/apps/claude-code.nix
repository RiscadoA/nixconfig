# modules/home/desktop/apps/claude-code.nix
#
# Author: Ricardo Antunes <me@riscadoa.com>
# URL:    https://github.com/RiscadoA/nixconfig
#
# claude-code home configuration.

{ lib, config, pkgs, ... }:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.modules.desktop.apps.claude-code;
in
{
  options.modules.desktop.apps.claude-code.enable = mkEnableOption "claude-code";

  config = mkIf cfg.enable {
    programs.claude-code = {
      enable = true;
      package = pkgs.unstable.claude-code;
    };
  };
}
