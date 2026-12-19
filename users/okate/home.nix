{ pkgs, config, lib, ... }:
let
  # GNOME extensions
  enabledGnomeExtensions = [
    "Bluetooth-Battery-Meter@maniacx.github.com"
    "claude-usage@dvdstelt.github.io"
    "clipboard-indicator@tudmotu.com"
    "dash-to-dock@micxgx.gmail.com"
    "kimpanel@kde.org"
    "top-bar-organizer-plus@shibasishpaul.github.com"
    "Vitals@CoreCoding.com"
    "workspace-indicator@gnome-shell-extensions.gcampax.github.com"
  ];

  # starship
  starshipSettings = import ./starship/settings.nix;

  # ghostty
  ghosttyVersion = "1.3.1";
  ghosttySettings = import ./ghostty/settings.nix;
  ghosttyFormat = pkgs.formats.keyValue {
    listsAsDuplicateKeys = true;
    mkKeyValue = pkgs.lib.generators.mkKeyValueDefault { } " = ";
  };

  # herdr
  herdrSettings = import ./herdr/settings.nix;
  herdrPlugins = [
    { id = "persiyanov.reviewr"; repo = "persiyanov/herdr-reviewr"; }
  ];
  herdrNewWorkspace = pkgs.writeShellApplication {
    name = "herdr-new-workspace";
    runtimeInputs = with pkgs; [ coreutils direnv findutils fzf git jq ];
    text = builtins.readFile ./herdr/new-workspace.sh;
  };
in
{
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5.addons = [ pkgs.fcitx5-mozc ];
  };
    
  fonts = {
    fontconfig = {
      enable = true;
      defaultFonts = {
        sansSerif = [ "Noto Sans CJK JP" "DejaVu Sans" ];
        serif = [ "Noto Serif JP" "DejaVu Serif" ];
      };
    };
  };

  xdg = {
    enable = true;
    localBinInPath = true;
    configFile = {
      "ghostty/config".source = ghosttyFormat.generate "ghostty-config" ghosttySettings;
    };
  };

  home = {
    stateVersion = "25.11";
    username = "okate";
    homeDirectory = "/home/okate";

    file = {
      ".gitconfig".source = config.lib.file.mkOutOfStoreSymlink "${config.xdg.configHome}/git/config";
      ".gitignore_global".source = config.lib.file.mkOutOfStoreSymlink "${config.xdg.configHome}/git/ignore";
    };

    packages = with pkgs; [
      dejavu_fonts
      fira-code
      fira-code-symbols
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-color-emoji
      hackgen-nf-font
      udev-gothic-nf

      blesh
      devbox
      distrobox
      gnome-extensions-cli
      nil
      nixpkgs-fmt

      herdrNewWorkspace
    ];

    activation = {
      installGnomeExtensions = config.lib.dag.entryAfter [ "writeBoundary" "installPackages" ] ''
        export PATH=${lib.makeBinPath [ pkgs.gnome-extensions-cli ]}:$PATH

        ${lib.concatMapStringsSep "\n" (uuid: ''
          if [ ! -d "$HOME/.local/share/gnome-shell/extensions/${uuid}" ]; then
            echo "Installing GNOME Extension: ${uuid}"
            gext install "${uuid}" || echo "Failed to install ${uuid}, skipping..."
          fi
        '') enabledGnomeExtensions}
      '';

      installHerdrPlugins = config.lib.dag.entryAfter [ "writeBoundary" "installPackages" ] ''
        export PATH=${lib.makeBinPath [
          pkgs.herdr
          pkgs.bash
          pkgs.coreutils
          pkgs.curl
          pkgs.gawk
          pkgs.git
          pkgs.gnugrep
          pkgs.gnused
          pkgs.gnutar
          pkgs.gzip
        ]}:$PATH

        installed=$(herdr plugin list --json 2>/dev/null || echo "")

        ${lib.concatMapStringsSep "\n" (plugin: ''
          if ! printf '%s' "$installed" | grep -q '"plugin_id":"${plugin.id}"'; then
            echo "Installing Herdr plugin: ${plugin.repo}"
            herdr plugin install "${plugin.repo}" --yes || echo "Failed to install ${plugin.repo}, skipping..."
          fi
        '') herdrPlugins}
      '';

      installGhosttyAppImage = config.lib.dag.entryAfter [ "writeBoundary" "installPackages" "flatpak-managed-install" ] ''
        export PATH=${lib.makeBinPath [ pkgs.curl pkgs.coreutils pkgs.flatpak ]}:$PATH

        if flatpak run it.mijorus.gearlever --list-installed 2>/dev/null | grep -qi "ghostty"; then
          echo "Ghostty is already installed."
        else
          APP_IMAGE_FILE="Ghostty-${ghosttyVersion}-x86_64.AppImage"
          TMP_FILE="/tmp/$APP_IMAGE_FILE"
          URL="https://github.com/pkgforge-dev/ghostty-appimage/releases/download/v${ghosttyVersion}/$APP_IMAGE_FILE"

          curl -L -sS "$URL" -o "$TMP_FILE"
          chmod +x "$TMP_FILE"
          flatpak run it.mijorus.gearlever --integrate --yes --replace "$TMP_FILE"
          rm -f "$TMP_FILE"
        fi
      '';
    };
  };

  services = {
    flatpak = {
      enable = true;
      packages = [
        "ca.desrt.dconf-editor"
        "com.bitwarden.desktop"
        "com.github.marhkb.Pods"
        "com.github.tchx84.Flatseal"
        "org.gnome.Builder"
        "com.google.Chrome"
        "com.mattjakeman.ExtensionManager"
        "com.slack.Slack"
        "io.gitlab.news_flash.NewsFlash"
        "it.mijorus.gearlever"
        "me.iepure.devtoolbox"
        "org.gnome.Extensions"
        "org.gnome.World.Iotas"
        "org.gnome.seahorse.Application"
      ];
    };
  };

  programs = {
    bash = {
      enable = true;
      enableVteIntegration = true;

      bashrcExtra = ''
        [[ $- == *i* ]] && source -- ${pkgs.blesh}/share/blesh/ble.sh --attach=none
        # Suppress the "[ble: EOF]" marker shown when output lacks a trailing newline
        [[ $BLE_VERSION ]] && bleopt prompt_eol_mark=
      '';

      initExtra = lib.mkMerge [
        ''eval "$(devbox global shellenv)"''
        # Load aliases/functions that are managed outside of Nix.
        # Sourced late so that it can override anything defined above.
        (lib.mkOrder 1500 ''
          if [[ -r ~/.bash_aliases ]]; then
            source ~/.bash_aliases
          fi
        '')
        # ble-attach must run after all other integrations (starship, direnv, etc.)
        # so that ble.sh can properly integrate with their PROMPT_COMMAND hooks
        (lib.mkOrder 9999 ''[[ ! $BLE_VERSION- ]] || ble-attach'')
      ];
    };

    claude-code.enable = true;
    difftastic.enable = true;
    home-manager.enable = true;
    rclone.enable = true;
    ripgrep.enable = true;

    direnv = {
      enable = true;
      enableBashIntegration = true;
    };

    starship = {
      enable = true;
      enableBashIntegration = true;
      settings = starshipSettings;
    };

    navi = {
      enable = true;
      enableBashIntegration = true;
    };

    eza = {
      enable = true;
      enableBashIntegration = true;
      icons = "auto";
    };

    fzf = {
      enable = true;
      enableBashIntegration = true;
    };

    git = {
      enable = true;
      settings = {    
        user = {
          name = "keito-osaki";
          email = "o.keito317@gmail.com";
        };
      };
      ignores = [
        ".envrc"
        ".direnv"
        ".claude/settings.local.json"
      ];
    };

    herdr = {
      enable = true;
      settings = herdrSettings;
    };

    vim = {
      enable = true;
      defaultEditor = true;
      packageConfigurable = pkgs.vim;
      settings = {
        number = true;
      };
    };
  };

  dconf = {
    enable = true;
    settings = {
      "org/gnome/desktop/interface" = {
        color-scheme = "prefer-dark";
        clock-format = "24h";
        gtk-key-theme = "Emacs";
        show-battery-percentage = true;
      };
      "org/gnome/desktop/input-sources" = {
        sources = [ (lib.hm.gvariant.mkTuple [ "xkb" "us" ]) ];
        xkb-options = [ "ctrl:swapcaps" ];
      };
      "org/gnome/shell" = {
        enabled-extensions = enabledGnomeExtensions;
        favorite-apps = [
          "org.gnome.Calendar.desktop"
          "org.gnome.Nautilus.desktop"
          "org.gnome.Settings.desktop"
          "org.gnome.Software.desktop"
          "com.google.Chrome.desktop"
          "com.slack.Slack.desktop"
          "ghostty.desktop"
        ];
      };
      "org/gnome/shell/extensions/paperwm" = {
        default-focus-mode = 1;
        horizontal-margin = 20;
        selection-border-radius-bottom = 10;
        selection-border-radius-top = 10;
        selection-border-size = 8;
        show-window-position-bar = false;
        show-workspace-indicator = false;
        vertical-margin = 16;
        vertical-margin-bottom = 16;
        window-gap = 18;
      };
      "org/gnome/shell/extensions/paperwm/keybindings" = {
        switch-left = [ "<Alt>s" ];
        switch-right = [ "<Alt>d" ];
      };
      "org/gnome/mutter" = {
        attach-modal-dialogs = false;
        edge-tiling = false;
        workspaces-only-on-primary = true;
      };
      "org/gnome/shell/extensions/vitals" = {
        alphabetize = true;
        fixed-widths = true;
        hot-sensors = [ "_memory_usage_" "_processor_usage_" ];
        icon-style = 1;
        menu-centered = true;
        show-battery = true;
        show-gpu = true;
        use-higher-precision = false;
      };
      "org/gnome/shell/extensions/claude-usage" = {
        profiles = ''[{"id":"pmvq03bh41","label":"Claude","configDir":"/home/okate/.claude"}]'';
        profiles-initialized = true;
      };
      "org/gnome/shell/extensions/workspace-indicator" = {
        embed-previews = false;
      };
      # device-list / airpods-list are runtime state (paired devices,
      # connection times), so only the preferences are declared here.
      "org/gnome/shell/extensions/Bluetooth-Battery-Meter" = {
        circle-widget-custom-colors = [ "#ff7800" "#ff7800" "#15c931" "#15c931" "#15c931" "#15c931" "#15c931" "#15c931" "#15c931" "#15c931" ];
        level-indicator-custom-colors = [ "#ff7800" "#ff7800" "#15c931" "#15c931" "#15c931" "#15c931" "#15c931" "#15c931" "#15c931" "#15c931" ];
        enable-airpods-device = true;
        swap-icon-text = false;
      };
      # item-creators is a registry the extension fills in by itself, so only
      # the layout is declared here.
      "org/gnome/shell/extensions/top-bar-organizer-plus" = {
        left-box-order = [ "activities" "workspace-indicator" "vitalsMenu" ];
        center-box-order = [ "dateMenu" ];
        right-box-order = [ "claude-usage@dvdstelt.github.io" "kimpanel" "screenRecording" "clipboardIndicator" "screenSharing" "dwellClick" "a11y" "keyboard" "quickSettings" ];
        hide = [ "activities" ];
      };
      "org/gnome/builder/editor" = {
        style-scheme-name = "Adwaita-dark";
        keybindings = "vim";
        use-custom-font = true;
        font-name = "HackGen35 Console NF 13";
      };
      "org/gnome/builder/terminal" = {
        use-custom-font = true;
        font-name = "HackGen35 Console NF 13";
      };
      "org/gnome/builder/editor/language/nix" = {
        insert-spaces-instead-of-tabs = true;
        tab-width = 2;
      };
    };
  };
}
