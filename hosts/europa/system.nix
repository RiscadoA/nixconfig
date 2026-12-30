# hosts/europa/system.nix
#
# Europa: Raspberry Pi 400 under the living room TV, booting straight into
# Moonlight to stream games from mercury.
#
# Standalone: it is built with the nixpkgs pinned by nixos-raspberrypi (so the
# vendor kernel comes from its binary cache) and imports neither our modules
# nor home-manager.

{ pkgs, lib, nixos-raspberrypi, ... }:
let
  # The Raspberry Pi FFmpeg fork, needed for efficient hardware decoding.
  # Built against the regular dependencies (not `pkgs.rpi`), so that only FFmpeg
  # and Moonlight have to be compiled; everything else comes from caches.
  ffmpeg = pkgs.callPackage "${nixos-raspberrypi}/pkgs/ffmpeg_7-rpi.nix" {
    ffmpeg = pkgs.ffmpeg_7;
    ffmpegVariant = "small";
  };
  moonlight = pkgs.moonlight-qt.override { inherit ffmpeg; };

  sshKeys = [
    # The key on mercury, used to deploy updates.
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILtwxzyXwqiJWEr3s2lj70NTzFg4KNGNRsMtdRQmm/Ql me@riscadoa.com"
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDT8C1xA3eNDJ1qoEOmyIseU/n8ClLKCtGfCgD/QBYsG0BAeBqJ9t0s41vf8rBMjmZo2AfPY5os16J9Z2FOxgNKYMgPJmmnHGPzhBQ+66LDnTwDISiINqxhSh0/2EXp4YlOiSDwpbPXeqVZx2kFXAqLQgg+D+AjQAXxfrYI1JAoGUbvHCOTN5TX2rBpdgHsUGVxhsS+lHPfMTihxc1R+KSiYFGxG9l3+QfB03GQ9w5/FyGh2/HuQrNk8iTiKxIMoZTEEd1fk0iW7qqiTirOSAdaG7YkTmF6c42boZ120YhDZjMfmSMxEaptxGt8Njp3DofqDHR8Ushj7rzyr8UDS+xZ"
  ];

  # Qt has to be told which DRM card drives the HDMI port, and card numbering
  # isn't stable across boots.
  startMoonlight = pkgs.writeShellScript "start-moonlight" ''
    for connector in /sys/class/drm/card*-HDMI-A-1; do
      card=''${connector##*/}
      card=''${card%%-*}
    done
    # The TV prefers 4096x2160 at 30 Hz, which halves the frame rate and
    # pillarboxes the 16:9 stream.
    echo "{ \"device\": \"/dev/dri/$card\", \"outputs\": [ { \"name\": \"HDMI1\", \"mode\": \"1920x1080@60\" } ] }" > "$RUNTIME_DIRECTORY/kms.json"
    export QT_QPA_EGLFS_KMS_CONFIG="$RUNTIME_DIRECTORY/kms.json"
    exec ${moonlight}/bin/moonlight
  '';
in
{
  imports = with nixos-raspberrypi.nixosModules; [
    raspberry-pi-4.base
    raspberry-pi-4.display-vc4
    raspberry-pi-4.bluetooth
    sd-image
  ];

  networking.hostName = "europa";
  time.timeZone = "Europe/Lisbon";

  # The SD image's base profile pulls in ZFS, which we don't need to build.
  boot.supportedFilesystems.zfs = lib.mkForce false;

  # GPU userspace drivers; without them Qt can't open the display.
  hardware.graphics.enable = true;

  # Display and video decoding need a large contiguous memory pool (the default
  # is too small). The Pi 400 can't reserve 512 MiB and then falls back to 32.
  hardware.raspberry-pi.config.all.dt-overlays.vc4-kms-v3d = {
    enable = true;
    params.cma-256.enable = true;
  };

  users.users.couch = {
    isNormalUser = true;
    extraGroups = [ "audio" "input" "render" "video" ];
  };

  # Moonlight drawing directly on the display, without a desktop.
  systemd.services.moonlight = {
    description = "Moonlight kiosk";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-user-sessions.service" "bluetooth.service" "sound.target" "getty@tty1.service" ];
    conflicts = [ "getty@tty1.service" ];
    environment = {
      QT_QPA_PLATFORM = "eglfs";
      QT_QPA_EGLFS_INTEGRATION = "eglfs_kms";
      QT_QPA_EGLFS_ALWAYS_SET_MODE = "1";
    };
    serviceConfig = {
      User = "couch";
      PAMName = "login";
      TTYPath = "/dev/tty1";
      TTYReset = true;
      TTYVHangup = true;
      StandardInput = "tty";
      StandardOutput = "journal";
      StandardError = "journal";
      RuntimeDirectory = "moonlight";
      ExecStart = startMoonlight;
      Restart = "always";
      RestartSec = 2;
    };
  };

  # Sound goes to the TV.
  environment.etc."asound.conf".text = ''
    pcm.!default "sysdefault:CARD=vc4hdmi0"
  '';

  hardware.bluetooth = {
    powerOnBoot = true;
    # DS3 controllers don't support bonding.
    input.General.ClassicBondedOnly = false;
  };

  # So that mercury.local and europa.local resolve.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    publish = {
      enable = true;
      addresses = true;
    };
  };

  # Joined to the tailnet by hand (`tailscale up`), so no auth key ends up in
  # the image or the repo.
  services.tailscale.enable = true;

  services.openssh.enable = true;
  users.users.root.openssh.authorizedKeys.keys = sshKeys;

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  system.stateVersion = "26.05";
}
