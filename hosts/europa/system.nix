# hosts/europa/system.nix
#
# Europa: Raspberry Pi 400 under the living room TV, booting straight into
# Moonlight to stream games from mercury.
#
# Standalone: it is built with the nixpkgs pinned by nixos-raspberrypi (so the
# vendor kernel comes from its binary cache) and imports neither our modules
# nor home-manager.

{ config, pkgs, lib, nixos-raspberrypi, ... }:
let
  # The Raspberry Pi FFmpeg fork, needed for efficient hardware decoding.
  # Built against the regular dependencies (not `pkgs.rpi`), so that only FFmpeg
  # and Moonlight have to be compiled; everything else comes from caches.
  ffmpeg = pkgs.callPackage "${nixos-raspberrypi}/pkgs/ffmpeg_7-rpi.nix" {
    ffmpeg = pkgs.ffmpeg_7;
    ffmpegVariant = "small";
  };
  moonlight = pkgs.moonlight-qt.override { inherit ffmpeg; };

  usbip = config.boot.kernelPackages.usbip;

  lendPuck = pkgs.writeShellScript "lend-puck" ''
    set -eu
    for device in /sys/bus/usb/devices/*; do
      if [ "$(cat "$device/idVendor" 2>/dev/null):$(cat "$device/idProduct" 2>/dev/null)" = 28de:1304 ]; then
        busid=''${device##*/}
      fi
    done
    [ -n "''${busid:-}" ] || exit 0

    ${usbip}/bin/usbip bind -b "$busid" >&2
    trap '${usbip}/bin/usbip unbind -b "$busid" >&2 || true' EXIT
    echo "$busid"
    # Until mercury hangs up (end of input) or the puck is unplugged.
    while [ -e "/sys/bus/usb/devices/$busid/idVendor" ]; do
      # Heartbeat: mercury reconnects when it stops, e.g. after we reboot.
      echo
      status=0
      read -r -t 2 _ || status=$?
      # Above 128 is the timeout; anything else non-zero is end of input.
      [ "$status" = 0 ] || [ "$status" -gt 128 ] || break
    done
  '';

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

  # The login prompt on tty1 would take the screen (and stop Moonlight) whenever
  # a `nixos-rebuild switch` started it.
  systemd.services."getty@tty1".enable = false;
  systemd.services."autovt@tty1".enable = false;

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

  # The Steam Controller puck plugged into europa is lent to mercury over USB/IP
  # while a stream runs, so Steam sees the real controller. mercury asks for it
  # by connecting to port 3241, and it comes back when that connection closes.
  boot.kernelModules = [ "usbip-host" ];

  systemd.services.usbipd = {
    description = "USB/IP daemon";
    wantedBy = [ "multi-user.target" ];
    serviceConfig.ExecStart = "${usbip}/bin/usbipd";
  };

  systemd.sockets.steam-puck = {
    wantedBy = [ "sockets.target" ];
    socketConfig = {
      ListenStream = 3241;
      Accept = true;
      MaxConnections = 1;
      KeepAlive = true;
    };
  };

  systemd.services."steam-puck@" = {
    description = "Lend the Steam Controller puck";
    serviceConfig = {
      ExecStart = lendPuck;
      StandardInput = "socket";
      StandardError = "journal";
    };
  };

  # USB/IP (3240, 3241) has no authentication: only reachable from the wired
  # LAN. 8096 is the Jellyfin proxy below.
  networking.firewall.interfaces.end0.allowedTCPPorts = [ 3240 3241 8096 ];

  # Lets the TV reach Jellyfin on the NAS (in another house) over the tailnet,
  # since it can't run Tailscale itself.
  systemd.sockets.jellyfin-proxy = {
    wantedBy = [ "sockets.target" ];
    listenStreams = [ "8096" ];
  };
  systemd.services.jellyfin-proxy.serviceConfig.ExecStart =
    "${config.systemd.package}/lib/systemd/systemd-socket-proxyd 100.121.196.112:8096";

  services.openssh.enable = true;
  users.users.root.openssh.authorizedKeys.keys = sshKeys;

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  system.stateVersion = "26.05";
}
