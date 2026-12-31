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
    ${pkgs.coreutils}/bin/cat <&3
  '';

  puck = action: "/run/current-system/sw/bin/systemctl ${action} --no-block steam-puck.service";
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

  # Boot straight into guest, so the living room can stream without anyone at
  # the desk. Logging out brings up the usual greeter.
  services.greetd.settings.initial_session = {
    user = "guest";
    command = "${config.programs.niri.package}/bin/niri-session";
  };

  # Only guest serves streams: the TV can never reach another user's session.
  systemd.user.services.sunshine.unitConfig.ConditionUser = "guest";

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
  # Sunshine runs as guest, which may start and stop just that service.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "steam-puck.service" &&
          subject.user == "guest") {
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
