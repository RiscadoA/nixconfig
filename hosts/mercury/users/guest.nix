# hosts/mercury/users/guest.nix
#
# Author: Ricardo Antunes <me@riscadoa.com>
# URL:    https://github.com/RiscadoA/nixconfig
#
# Home configuration for user 'guest'.

{ pkgs, lib, configDir, ... }:
{
  user = {
    isNormalUser = true;
    shell = pkgs.zsh;
    extraGroups = [ "steam" "nopasswdlogin" ];
  };

  # guest is what the living room TV streams (see system.nix). Gamepad input
  # doesn't count as activity, so the screen would lock in the middle of a game.
  modules.desktop.hyprlock.enable = lib.mkForce false;

  wayland.windowManager.hyprland.settings = {
    exec-once = [
      "[workspace 1 silent] kitty --title Keybinds -e less +0 ${configDir + "/keybinds.txt"}"
    ];
    windowrule = [
      "float, title:^(Keybinds)$"
      "size 600 400, title:^(Keybinds)$"
      "center, title:^(Keybinds)$"
    ];
  };
}
