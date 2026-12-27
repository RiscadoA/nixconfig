# modules/home/desktop/waybar.nix
#
# Author: Ricardo Antunes <me@riscadoa.com>
# URL:    https://github.com/RiscadoA/nixconfig
#
# waybar home configuration.

{ lib, config, pkgs, configDir, secrets, ... }:
let
  inherit (lib) mkEnableOption mkOption types mkIf mkMerge;
  cfg = config.modules.desktop.waybar;

  sbGmail = pkgs.writeShellScriptBin "sb-gmail" ''
    GMAIL_USERNAME_FILE=${config.age.secrets.gmail-username.path} \
    GMAIL_PASSWORD_FILE=${config.age.secrets.gmail-password.path} \
    printf '\uf0e0 '
    exec ${pkgs.python3}/bin/python3 ${configDir}/bin/sb-gmail.py
  '';

  text-color = "#cfc9c2";
  text-hovered-color = "#ffffff";
  text-active-color = "#ffffff";
  background-color = "#1f2335";
  background-hovered-color = "#292e42";
  background-active-color = "#7aa2f7";
  border-color = "#414868";

  string-dim = value: builtins.toString (value * cfg.sizeMultiplier);
  float-dim = value: value * cfg.sizeMultiplier;
  int-dim = value: builtins.ceil (value * cfg.sizeMultiplier);

  base-clock-calendar = {
    tooltip-format = "<tt><small>{calendar}</small></tt>";
    calendar = {
      mode-mon-col = 3;
      weeks-pos = "right";
      on-scroll = 1;
      format = {
        months = "<b>{}</b>";
        days = "{}";
        weeks = "<b>W{}</b>";
        weekdays = "<b>{}</b>";
        today = "<b><u>{}</u></b>";
      };
    };
    actions = {
      on-click-right = "mode";
      on-scroll-up = "shift_up";
      on-scroll-down = "shift_down";
    };
  };
in
{
  options.modules.desktop.waybar = {
    enable = mkEnableOption "waybar";
    compositor = mkOption {
      type = types.enum [ "hyprland" "niri" ];
      description = "Which compositor to configure Waybar for.";
    };
    sizeMultiplier = mkOption {
      type = types.float;
      default = 1.0;
      description = "Multiplier for the size of the Waybar icons, fonts and other elements.";
      example = 2.0;
    };
    compact = mkOption {
      type = types.bool;
      default = false;
      description = "Whether to use a compact layout for the Waybar.";
      example = true;
    };
    gmail = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Show the Gmail unread-count module. This decrypts the gmail agenix
        secrets, so it must only be enabled for users who own those secrets
        (i.e. riscadoa, not the `work` user).
      '';
      example = true;
    };
  };

  config = mkIf cfg.enable {
    age.identityPaths = mkIf (cfg.gmail && builtins.pathExists (secrets + "/recipients.json")) [
      "${config.home.homeDirectory}/.config/agenix/identity.agekey"
    ];

    age.secrets = mkIf cfg.gmail {
      gmail-username.file = "${secrets}/gmail-username.age";
      gmail-password.file = "${secrets}/gmail-password.age";
    };

    programs.waybar = {
      enable = true;
      systemd.enable = true;
      settings = {
        mainBar = {
          # `top` keeps the bar visible across the niri overview as
          # compositor chrome; `bottom` would render it inside each
          # workspace preview, making it appear per-workspace.
          layer = "top";
          position = "top";
          height = int-dim 34;
          spacing = 0;
          margin-left = int-dim 2;
          margin-right = int-dim 2;
          margin-top = int-dim 2;
          margin-bottom = -4;
          # Power/logout menu is kept even in compact mode (used by halley).
          modules-left = [ "custom/power" ] ++
            [ "${cfg.compositor}/workspaces" "tray" ];
          modules-center = [ "${cfg.compositor}/window" ];
          modules-right = (if cfg.gmail then [ "custom/mail" ] else [ ])
            ++ [ "wireplumber" "network" "battery" ]
            ++ (if cfg.compact then [ "clock" ] else [ "clock#time" "clock#calendar" ]);

          "custom/power" = {
            format = "󰐥";
            tooltip = false;
            on-click = let
              logoutCmd =
                if cfg.compositor == "niri"
                then "niri msg action quit"
                else "uwsm stop";
            in ''
              sh -c 'choice=$(printf "󰌾  Lock\n󰍃  Logout\n󰤄  Suspend\n󰐥  Shutdown\n󰑓  Reboot" \
                | ${pkgs.fuzzel}/bin/fuzzel --dmenu --prompt="  " --width=15 --lines=5) \
                && case "$choice" in \
                  *Lock*) hyprlock ;; \
                  *Logout*) ${logoutCmd} ;; \
                  *Suspend*) systemctl suspend ;; \
                  *Shutdown*) systemctl poweroff ;; \
                  *Reboot*) systemctl reboot ;; \
                esac'
            '';
          };

          "hyprland/workspaces" = mkIf (cfg.compositor == "hyprland") {
            disable-scroll = false;
            all-outputs = true;
            format = "{icon}";
            persistent-workspaces = {
              "*" = [1 2 3 4 5 6];
            };
            format-icons = {
              "1" = "󰲠";
              "2" = "󰲢";
              "3" = "󰲤";
              "4" = "󰲦";
              "5" = "󰲨";
              "6" = "󰲪";
            };
          };

          "niri/workspaces" = mkIf (cfg.compositor == "niri") {
            disable-scroll = false;
            all-outputs = false;
            hide-empty = true;
            format = "{icon}";
            format-icons = {
              "home" = "󰋜";
              "1" = "󰲠";
              "2" = "󰲢";
              "3" = "󰲤";
              "4" = "󰲦";
              "5" = "󰲨";
              "6" = "󰲪";
              "7" = "󰲬";
              "8" = "󰲮";
              "9" = "󰲰";
              "default" = "●";
            };
          };

          "${cfg.compositor}/window" = {
            icon = true;
            icon-size = float-dim 17;
          };

          tray = {
            icon-size = int-dim 17;
            spacing = 0;
            show-passive-items = true;
          };

          battery = {
            states = {
              good = 90;
              warning = 50;
              critical = 20;
            };
            format = "{icon} {capacity}%";
            format-full = "{icon} {capacity}%";
            format-charging = "󰂄 {capacity}%";
            format-plugged = "󰂄 {capacity}%";
            format-alt = "{icon} {time}";
            format-icons = [ "󰁺" "󰁻" "󰁼" "󰁽" "󰁾" "󰁿" "󰂀" "󰂁" "󰂂" "󰁹" ];
          };

          clock = mkMerge [
            base-clock-calendar
            {
              format = "󰥔 {:%H:%M}";
              format-alt = "󰃭 {:%d-%m-%Y}";
            }
          ];

          "clock#time" = {
            interval = 1;
            format = "󰥔 {:%H:%M:%S}";
          };

          "clock#calendar" = mkMerge [
            base-clock-calendar
            {
              format = "󰃭 {:%d-%m-%Y}";
            }
          ];

          network = {
            family = "ipv4";
            format-ethernet = if cfg.compact then "󰈀" else "󰈀 {ipaddr}";
            format-wifi = if cfg.compact then "󰖩" else "󰖩 {essid}";
            format-disconnected = "󰖪 Disconnected";
            format-disabled = "󰖪 Disabled";
            tooltip-format-ethernet = "<big>{ifname}</big>\n<tt><small>{ipaddr}</small></tt>";
            tooltip-format-wifi = "<big>{essid}</big>\n<tt><small>{ipaddr}</small></tt>\n<small>Signal: {signalStrength}%</small>";
          };

          wireplumber = {
            format = "{icon} {volume}%";
            format-icons = [ "󰕿" "󰖀" "󰕾" ];
            format-muted = "󰖁 {volume}%";
            on-click = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
          };

          "custom/mail" = mkIf cfg.gmail {
            exec = "${sbGmail}/bin/sb-gmail";
            interval = 30;
            tooltip = false;
          };
        };
      };
      style = ''
        /* Tokyo Night — rounded pills */

        #waybar {
          background: transparent;
          border: none;
          box-shadow: none;
          font-family: "JetBrainsMono Nerd Font", "Noto Sans Mono";
          font-weight: 900;
          font-size: ${string-dim 14}px;
          color: ${text-color};
        }

        /* Rounded pill modules */
        #custom-power,
        #workspaces,
        #tray,
        #window,
        #custom-mail,
        #wireplumber,
        #network,
        #battery,
        #clock {
          background-color: ${background-color};
          border: ${string-dim 2}px solid ${border-color};
          border-radius: ${string-dim 12}px;
          margin: ${string-dim 2}px ${string-dim 3}px;
          padding: 0 ${string-dim 10}px;
        }

        #workspaces,
        #tray {
          padding: 0;
        }

        /* The power glyph (U+F0425) sits slightly right of its em-box
           center; nudge with asymmetric padding so it looks centered. */
        #custom-power {
          padding: 0 ${string-dim 11}px 0 ${string-dim 10}px;
        }

        #custom-power:hover,
        #custom-mail:hover,
        #wireplumber:hover,
        #network:hover,
        #battery:hover,
        #clock:hover {
          color: ${text-hovered-color};
          background-color: ${background-hovered-color};
        }

        #workspaces button:hover {
          color: ${text-hovered-color};
          background-color: ${background-hovered-color};
          border-radius: ${string-dim 10}px;
        }

        /* niri uses .focused; hyprland uses .active — cover both */
        #workspaces button.focused,
        #workspaces button.active {
          color: ${text-active-color};
          background-color: ${background-active-color};
          border-radius: ${string-dim 10}px;
        }

        #workspaces button.urgent {
          color: #f7768e;
          border-radius: ${string-dim 10}px;
        }

        #workspaces button {
          color: ${text-color};
          background: transparent;
          border: none;
          margin: 0;
          padding: ${string-dim 2}px ${string-dim 6}px;
          border-radius: ${string-dim 10}px;
          font-family: "JetBrainsMono Nerd Font Propo";
          font-size: ${string-dim 16}px;
          min-height: 0;
          min-width: 0;
        }

        #waybar.empty #window {
          background: transparent;
          border: none;
        }

        #waybar:not(.empty) #window {
          color: ${text-color};
        }

        #waybar.fullscreen #window {
          color: ${text-active-color};
          background-color: ${background-active-color};
        }

        #tray *:hover {
          color: ${text-hovered-color};
          background-color: ${background-hovered-color};
          border-radius: ${string-dim 12}px;
        }

        #tray * {
          margin: 0;
          padding: 0 ${string-dim 4}px;
          border-radius: ${string-dim 12}px;
        }

        #tray .passive {
          -gtk-icon-effect: dim;
        }

        #tray .needs-attention {
          -gtk-icon-effect: highlight;
        }

        /* Popup menus (clock calendar, custom/power XML menu, etc.) */
        decoration {
          box-shadow: none;
          border: ${string-dim 2}px solid ${border-color};
          border-radius: 0;
          margin: 0;
          padding: 0;
          background-color: ${background-color};
        }

        decoration-overlay {
          box-shadow: none;
          border-radius: 0;
          margin: 0;
          padding: 0;
        }

        menu {
          background-color: ${background-color};
          border: none;
          border-radius: 0;
          padding: 4px 0;
          margin: 0;
          box-shadow: none;
        }

        menuitem {
          background-color: ${background-color};
          color: ${text-color};
          border-radius: 0;
          padding: 4px 8px;
          margin: 0;
        }

        menuitem:hover {
          background-color: ${border-color};
          color: ${text-color};
        }

        separator {
          background-color: #565f89;
          min-height: 1px;
          padding: 0;
          margin: 4px 8px;
        }

        #battery.charging, #battery.plugged {
          background-color: #9ece6a;
          color: #282828;
        }

        #battery.warning:not(.charging) {
          background-color: #e0af68;
          color: #282828;
        }

        @keyframes blink {
          to {
            background-color: #282828;
            color: ${text-color};
          }
        }

        #battery.critical:not(.charging) {
          background-color: #cc241d;
          color: ${text-color};
          animation-name: blink;
          animation-duration: 0.5s;
          animation-timing-function: steps(12);
          animation-iteration-count: infinite;
          animation-direction: alternate;
        }
      '';
    };
  };
}
