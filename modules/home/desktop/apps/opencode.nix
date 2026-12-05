# modules/home/desktop/apps/opencode.nix
#
# Author: Ricardo Antunes <me@riscadoa.com>
# URL:    https://github.com/RiscadoA/nixconfig
#
# opencode home configuration.

{ lib, config, pkgs, ... }:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.modules.desktop.apps.opencode;
in
{
  options.modules.desktop.apps.opencode.enable = mkEnableOption "opencode";

  config = mkIf cfg.enable {
    home.packages = [ pkgs.uv ];

    programs.opencode = {
      enable = true;
      package = pkgs.opencode-upstream;
      settings.permission = {
        "*" = "ask";
        "git log *" = "allow";
        "git status" = "allow";
        "timew *" = "allow";
        "grep *" = "allow";
      };
      settings.mcp.servers.blender = {
        type = "local";
        command = [
          "${pkgs.uv}/bin/uv"
          "tool"
          "run"
          "--from"
          "git+https://projects.blender.org/lab/blender_mcp.git@v1.0.3#subdirectory=mcp"
          "blender-mcp"
        ];
        environment = {
          BLENDER_MCP_HOST = "localhost";
          BLENDER_MCP_PORT = "9876";
        };
      };
    };
  };
}
