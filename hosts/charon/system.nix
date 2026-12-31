{ config, pkgs, options, inputs, lib, configDir, ... }:
{
  # Modules configuration.
  modules = {
    services.tailscale.enable = true;
  };

  boot.tmp.cleanOnBoot = true;
  boot.loader.grub.enable = false;
  boot.loader.generic-extlinux-compatible.enable = true;

  services.openssh.enable = true;
  # A freshly flashed card has no passwords set (so no sudo): root over SSH is
  # the way in.
  users.users.root.openssh.authorizedKeys.keys =
    config.users.users.riscadoa.openssh.authorizedKeys.keys;
  networking.networkmanager.enable = true;
  systemd.services.NetworkManager-wait-online.enable = false;

  # charon is always on, so it can wake mercury from anywhere on the tailnet.
  environment.systemPackages = [
    pkgs.wakeonlan
    (pkgs.writeShellScriptBin "wake-mercury" ''
      exec ${pkgs.wakeonlan}/bin/wakeonlan 50:eb:f6:21:87:74
    '')
  ];
}
