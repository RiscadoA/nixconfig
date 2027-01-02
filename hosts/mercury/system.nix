# hosts/mercury/configuration.nix
#
# Author: Ricardo Antunes <me@riscadoa.com>
# URL:    https://github.com/RiscadoA/nixconfig
#
# Mercury system configuration.

{ config, pkgs, options, inputs, lib, configDir, ... }:
let
  # Borrows europa's Steam Controller puck for as long as this runs.
  borrowPuck = pkgs.writeShellScript "borrow-puck" ''
    set -eu
    exec 3<>/dev/tcp/europa.local/3241
    read -r -t 10 busid <&3
    ${config.boot.kernelPackages.usbip}/bin/usbip attach -r europa.local -b "$busid"
    # europa sends a line every 2 s. Silence means the connection is dead (it
    # rebooted, say), so exit and let systemd reconnect.
    while read -r -t 10 _ <&3; do :; done
  '';

  puck = action: "/run/current-system/sw/bin/systemctl ${action} --no-block steam-puck.service";

  # Invisible display for the headless T3 server, so agents can run graphical
  # programs (on the GPU) with nobody logged in.
  headlessSwayConfig = pkgs.writeText "t3-sway.conf" ''
    output HEADLESS-1 resolution 1920x1080
    exec ${pkgs.writeShellScript "t3-display-ready" ''
      printf 'WAYLAND_DISPLAY=%s\nDISPLAY=%s\n' "$WAYLAND_DISPLAY" "$DISPLAY" > "$XDG_RUNTIME_DIR/t3-display.env"
      ${pkgs.systemd}/bin/systemd-notify --ready
    ''}
  '';

  # Launcher entry that turns streaming on and off outside the guest account.
  tvStreaming = pkgs.writeShellScriptBin "tv-streaming" ''
    say() { ${pkgs.libnotify}/bin/notify-send --app-name="TV streaming" "TV streaming" "$1"; }

    if [ "$USER" = guest ]; then
      say "Always on in this account."
    elif systemctl --user --quiet is-active tv-streaming.service; then
      systemctl --user stop tv-streaming.service && say "Off"
    else
      systemctl --user start tv-streaming.service && say "On until you turn it off or log out."
    fi
  '';

  tvStreamingEntry = pkgs.makeDesktopItem {
    name = "tv-streaming";
    desktopName = "TV streaming";
    comment = "Turn streaming to the living room on or off";
    icon = "video-display";
    exec = "${tvStreaming}/bin/tv-streaming";
  };
in
{
  # Modules configuration.
  modules = {
    hardware = {
      arctis9.enable = true;
      qmk.enable = true;
    };

    desktop = {
      wayland.enable = true;
      niri.enable = true;
      greetd.enable = true;
      fonts.enable = true;
      games.steam.enable = true;
    };

    services.minecraft = {
      enable = true;
      servers = [ "create" "castro" ];
    };

    services.tailscale.enable = true;

    # vm.vfio = {
    #   mode = "single";
    #   devices = [ "10de:13c0" "10de:0fbb" ];
    # };
  };

  # Extra packages.
  environment.systemPackages = [
    tvStreaming
    tvStreamingEntry
    # For agents to screenshot and type into graphical programs.
    pkgs.grim
    pkgs.wtype
    pkgs.wineWow64Packages.stable
    pkgs.bindfs
  ];

  powerManagement.cpuFreqGovernor = "performance";

  # Required by vscode
  services.gnome.gnome-keyring.enable = true;

  boot = {
    kernelParams = [ "quiet" "nvidia-drm.modeset=1" ];

    loader = {
      grub = {
        enable = true;
        device = "nodev";
        efiSupport = true;
        default = "saved";
        # Also use GRUB as the fallback loader, in case the firmware forgets its
        # boot entries (e.g. after a BIOS update).
        extraInstallCommands = ''
          ${pkgs.coreutils}/bin/cp /boot/EFI/NixOS-boot/grubx64.efi /boot/EFI/BOOT/BOOTX64.EFI
        '';
      };
      efi.canTouchEfiVariables = true;
    };

    binfmt.emulatedSystems = [ "aarch64-linux" ];

    consoleLogLevel = 3;
  };

  hardware = {
    graphics.enable = true;
    nvidia = {
      open = false;
      package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
      nvidiaSettings = true;
    };
  };

  # Required even though we're using Wayland
  services.xserver.videoDrivers = [ "nvidia" ];

  # The SSD is trimmed by the weekly fstrim timer, so no "discard" here.
  fileSystems."/".options = [ "noatime" ];

  nix.gc = {
    automatic = true;
    # Keep a month of rollback generations.
    options = "--delete-older-than 30d";
  };

  networking = {
    firewall.enable = false;
    networkmanager.enable = true;

    interfaces.enp6s0 = {
      wakeOnLan = {
        enable = true;
        policy = [ "magic" ];
      };
    };
  };

  # The I225-V sometimes hangs ("transmit queue timed out") and resets, which
  # ends Sunshine streams. Do packet segmentation on the CPU instead.
  # Merged into the .link file that wakeOnLan generates: udev applies only one.
  systemd.network.links."40-enp6s0".linkConfig = {
    TCPSegmentationOffload = false;
    TCP6SegmentationOffload = false;
    GenericSegmentationOffload = false;
  };

  # Share the steam library
  fileSystems."/srv/steam" = {
    device = "/srv/steam-storage";
    fsType = "fuse.bindfs";
    options = [
      "perms=0660:+X"
      "mirror-only=riscadoa\\,guest"
    ];
  };

  systemd.services.NetworkManager-wait-online.enable = false;

  services.openssh = {
    enable = true;
    startWhenNeeded = true;
  };

  services.blueman.enable = true;
  hardware = {
    bluetooth = {
      enable = true;
      input = {
        General = {
          ClassicBondedOnly = false;
        };
      };
    };
    cpu.intel.updateMicrocode = true;
  };

  services.pipewire = {
    enable = true;
    alsa = {
      enable = true;
      support32Bit = true;
    };
    pulse.enable = true;
  };

  # Sunshine always serves guest. Other accounts only while they have switched
  # on tv-streaming, which ends with their graphical session. (`|` means either
  # condition is enough.)
  systemd.user.services.sunshine.unitConfig = {
    ConditionUser = "|guest";
    ConditionPathExists = "|%t/tv-streaming";
  };
  # Records Steam Controller input so dropouts can be debugged afterwards:
  # `journalctl --user -u puck-recorder`.
  systemd.user.services.puck-recorder = {
    description = "Steam Controller puck flight recorder";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.perl}/bin/perl ${./puck-recorder.pl}";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };

  systemd.user.services.tv-streaming = {
    description = "Stream this session to the living room";
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = [
        "${pkgs.coreutils}/bin/touch %t/tv-streaming"
        "/run/current-system/sw/bin/systemctl --user start --no-block sunshine.service"
      ];
      ExecStop = [
        "${pkgs.coreutils}/bin/rm -f %t/tv-streaming"
        "/run/current-system/sw/bin/systemctl --user stop --no-block sunshine.service"
        "/run/current-system/sw/bin/systemctl stop --no-block steam-puck.service"
      ];
    };
  };

  # T3 Code reachable without logging in: after a boot, a headless server runs
  # under riscadoa. Only one server can use ~/.t3, so logging in graphically
  # stops it (the desktop app takes over) and logging out starts it again.
  users.users.riscadoa.linger = true;
  systemd.user.services.t3-headless = {
    description = "T3 Code server while logged out";
    wantedBy = [ "default.target" ];
    wants = [ "t3-display.service" ];
    after = [ "t3-display.service" ];
    path = [ "/run/wrappers" "/etc/profiles/per-user/riscadoa" "/run/current-system/sw" ];
    unitConfig = {
      ConditionUser = "riscadoa";
      StartLimitIntervalSec = 0;
    };
    environment.XDG_SESSION_TYPE = "wayland";
    serviceConfig = {
      EnvironmentFile = "-%t/t3-display.env";
      # Never alongside a graphical session (e.g. started by a rebuild).
      ExecCondition = "${pkgs.writeShellScript "no-graphical-session" ''
        ! /run/current-system/sw/bin/systemctl --user --quiet is-active graphical-session.target
      ''}";
      ExecStart = "${pkgs.zsh}/bin/zsh -lc 'exec t3 serve --lan --port 3773'";
      WorkingDirectory = "%h";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
  systemd.user.services.t3-display = {
    description = "Headless display for T3 Code agents";
    partOf = [ "t3-headless.service" ];
    path = [ pkgs.xwayland "/run/current-system/sw" ];
    unitConfig.ConditionUser = "riscadoa";
    environment = {
      WLR_BACKENDS = "headless";
      WLR_LIBINPUT_NO_DEVICES = "1";
    };
    serviceConfig = {
      Type = "notify";
      NotifyAccess = "all";
      ExecStart = "${pkgs.sway}/bin/sway --unsupported-gpu -c ${headlessSwayConfig}";
    };
  };
  systemd.user.services.t3-handover = {
    description = "Hand T3 Code over to the graphical session";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    unitConfig.ConditionUser = "riscadoa";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "/run/current-system/sw/bin/systemctl --user stop t3-headless.service";
      ExecStop = "/run/current-system/sw/bin/systemctl --user start --no-block t3-headless.service";
    };
  };

  # Cache for europa's (Raspberry Pi) kernel and video packages.
  nix.settings = {
    extra-substituters = [ "https://nixos-raspberrypi.cachix.org" ];
    extra-trusted-public-keys = [
      "nixos-raspberrypi.cachix.org-1:4iMO9LXa8BqhU+Rpg6LQKiGa2lsNh/j2oiYLNOQ5sPI="
    ];
  };

  # Resolve .local names (europa.local).
  services.avahi.nssmdns4 = true;

  # The Steam Controller by the TV, forwarded from europa while streaming.
  boot.kernelModules = [ "vhci-hcd" ];
  systemd.services.steam-puck = {
    description = "Steam Controller puck from europa";
    serviceConfig = {
      ExecStart = borrowPuck;
      # Borrow it again if it is replugged (or europa restarts) mid-stream.
      Restart = "always";
      RestartSec = 3;
    };
    unitConfig.StartLimitIntervalSec = 0;
  };
  # The accounts that stream may start and stop just that service.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "steam-puck.service" &&
          (subject.user == "guest" || subject.user == "riscadoa")) {
        return polkit.Result.YES;
      }
    });
  '';

  services.sunshine = {
    applications.apps = [
      {
        name = "Steam";
        detached = [ "${pkgs.util-linux}/bin/setsid /run/current-system/sw/bin/steam steam://open/bigpicture" ];
        prep-cmd = [
          {
            do = puck "start";
            undo = "${pkgs.util-linux}/bin/setsid /run/current-system/sw/bin/steam steam://close/bigpicture";
          }
          {
            do = "";
            undo = puck "stop";
          }
        ];
      }
      {
        name = "Desktop";
        prep-cmd = [ { do = puck "start"; undo = puck "stop"; } ];
      }
      {
        name = "Shut down mercury";
        detached = [ "/run/current-system/sw/bin/systemctl poweroff" ];
      }
    ];
    # CUDA is needed for NVENC, otherwise it encodes on the CPU. CUDA 13
    # dropped the GTX 980's generation.
    package = pkgs.unstable.sunshine.override {
      cudaSupport = true;
      cudaPackages = pkgs.unstable.cudaPackages_12_9;
    };
    # Without this it also probes the screen share portal, which makes niri ask
    # for permission at every startup.
    settings.capture = "wlr";
    enable = true;
    autoStart = true;
    capSysAdmin = true;
    openFirewall = true;
  };

  virtualisation.docker.enable = true;

  # Required for gtk.
  services.dbus.packages = [ pkgs.dconf ];
}
