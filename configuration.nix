{ config, pkgs, inputs, ... }:


{
  imports = [
    ./hardware-configuration.nix
    ./editor.nix
    ./shell.nix
    ./wm-common.nix
    ./sway.nix
    ./hyprland.nix
    ./tinywl.nix
    ./foot.nix
    ./borg.nix
  ];

  ## boot ##
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelPackages = pkgs.linuxPackages_latest;
  boot.kernelModules = [ "kvm-amd" "k10temp" "sg" "nct6775" ];
  zramSwap.enable = true;
  fileSystems."/boot".options = [ "fmask=0077" "dmask=0077" ];
  boot.extraModulePackages = [ ];
  boot.extraModprobeConfig = ''
  '';
  boot.kernelParams = [ "video=HDMI-A-1:2560x1440@60e" ];
  boot.binfmt.emulatedSystems = [ "aarch64-linux" "armv6l-linux" ];
  boot.tmp.cleanOnBoot = true;
  boot.loader.systemd-boot.consoleMode = "max";
  boot.blacklistedKernelModules = [ "ucsi_ccg" ];
  # #

  # documentation #
  documentation = {
    enable = true;
    doc.enable = true;
    man = {
      enable = true;
      cache.enable = false; # https://discourse.nixos.org/t/slow-build-at-building-man-cache/52365/14
    };
    info.enable = true;
  };
  # #

  # nixpkgs and nix #
  nixpkgs = {
    config = {
      allowUnfree = true;
      enableParallelBuildingByDefault = false;
      rocmSupport = true;
    };
  };
  ## overlays ##
  nixpkgs.overlays = [
    (self: super: {
      mpv-unwrapped = super.mpv-unwrapped.override {
        libbluray = super.libbluray.override {
          withAACS = true;
          withBDplus = true;
        };
      };
    })
  ];
  # FIXME: this nixPath nonsense...
  # specialArgs = { inherit inputs; }—dumb
  # registry.nixpkgs.flake = inputs.nixpkgs—ugh
  nix = {
    settings = {
      trusted-users = [ "root" "rjpc" ];
      auto-optimise-store = true;
      show-trace = true;

      # Public binary caches (cache.nixos.org is enabled by default by NixOS,
      # and cache.flakehub.com is configured by the Determinate module).
      extra-substituters = [
        "https://cache.numtide.com"
        "https://cache.thalheim.io"
        "https://nix-community.cachix.org"
      ];
      extra-trusted-public-keys = [
        "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
        "cache.thalheim.io-1:R7msbosLEZKrxk/lKxf9BTjOOH7Ax3H0Qj0/6wiHOgc="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };
    nixPath = [ "nixpkgs=flake:nixpkgs" ];
    channel.enable = false;
    registry.nixpkgs.flake = inputs.nixpkgs;
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
    extraOptions = ''
      experimental-features = nix-command flakes auto-allocate-uids
    '';
  };
  services.journald.settings.Journal.SystemMaxUse = "500M";
  # #

  # systemd services #
  systemd.services = {
    backup-diary-service = {
      path = [
        pkgs.openssh
        pkgs.rsync
      ];
      script = ''
        scp /home/rjpc/writing/diary.uniq rjpc@nemo.home.arpa:~ || true
        scp /home/rjpc/writing/diary.uniq rjpc@192.168.12.80:/vault/zits/diary/ || true
        rsync -av --exclude="result*" --exclude=".git" /etc/nixos/ rjpc@192.168.12.80:/vault/zits/nixos/ || true
      ''
      ;
      serviceConfig = {
        User = config.users.users.rjpc.name;
      };
      startAt = "hourly";
    };
  };
  # #

  # TIME ZONE
  time.timeZone = "America/Los_Angeles";
  # #
  # Linux console #
  console = {
    earlySetup = true;
    font = "${pkgs.terminus_font}/share/consolefonts/ter-v16n.psf.gz";
    packages = with pkgs; [ terminus_font ];
    keyMap = "us";
    # HABAMAX-ALIGNED PALETTE
    # Kept in step with wayland.colors in wm-common.nix.
    colors = [
      "1c1c1c" # Color 0:  Black          (habamax color00 - dark bg)
      "af5f5f" # Color 1:  Red            (habamax color01 - muted brick red)
      "5faf5f" # Color 2:  Green          (habamax color02 - muted mid green)
      "af875f" # Color 3:  Yellow         (habamax color03 - warm tan/brown)
      "5f87af" # Color 4:  Blue           (habamax color04 - steel blue)
      "af87af" # Color 5:  Magenta        (habamax color05 - dusty mauve)
      "5f8787" # Color 6:  Cyan           (habamax color06 - muted teal)
      "9e9e9e" # Color 7:  White          (habamax color07 - medium grey)
      "767676" # Color 8:  Bright Black   (habamax color08 - visible dark grey)
      "d75f87" # Color 9:  Bright Red     (habamax color09 - pink-red)
      "87d787" # Color 10: Bright Green   (habamax color10 - soft lime green)
      "d7af87" # Color 11: Bright Yellow  (habamax color11 - warm sand)
      "5fafd7" # Color 12: Bright Blue    (habamax color12 - sky blue)
      "d787d7" # Color 13: Bright Magenta (habamax color13 - soft violet)
      "87afaf" # Color 14: Bright Cyan    (habamax color14 - pale cyan)
      "c7c7c7" # Color 15: Bright White   (habamax color15 - light grey white)
    ];
  };
  # General Services #
  services.dictd.enable = false;
  services.gnome.gnome-keyring.enable = true;
  services.seatd.enable = true;
  services.geoclue2.enable = false; # see: https://askubuntu.com/questions/1537682/geoclue3863-failed-to-query-location-query-location-soup-error-not-found
  services.mullvad-vpn = {
    enable = true;
    gui.enable = true;
  };
  services.flatpak.enable = true;
  programs.steam.enable = true;
  # seahorse is a UI for keyring
  programs.seahorse.enable = true;
  # git
  programs.git.enable = true;
  programs.nix-ld.enable = true;
  # General Purpose Mouse daemon—enables mouse support in virtual consoles
  services.gpm.enable = true;
  services.kmscon.enable = false;
  # ollama
  services.ollama = {
    enable = true;
    host = "0.0.0.0";
    port = 11434;
    package = pkgs.ollama-rocm;
    rocmOverrideGfx = "11.0.0";
    # Models live on the /slammy NVMe (the root drive was filling up).
    user = "ollama";
    home = "/slammy/ollama";
    modelsDir = "/slammy/ollama/models";
    environmentVariables = {
      OLLAMA_DEBUG = "1";
      OLLAMA_FLASH_ATTENTION = "1";
      OLLAMA_KV_CACHE_TYPE = "q8_0";
      OLLAMA_KEEP_ALIVE = "5m";
      OLLAMA_CONTEXT_LENGTH = "16384";
      OLLAMA_GPU_OVERHEAD = "4294967296";
      # Enforce the same 4 GiB VRAM headroom inside Ollama 0.40+'s llama-server fitter,
      # and disallow multi-model / multi-slot KV cache multiplication on the shared desktop GPU.
      LLAMA_ARG_FIT = "on";
      LLAMA_ARG_FIT_TARGET = "4096";
      OLLAMA_MAX_LOADED_MODELS = "1";
      OLLAMA_NUM_PARALLEL = "1";
      HCC_AMDGPU_TARGET = "gfx1100";
    };
  };

  systemd.services.ollama.unitConfig.RequiresMountsFor = [ "/slammy" ];
  systemd.services.ollama.after = [ "display-manager.service" ];

  services.redshift.enable = false; # not in Wayland
  location.latitude = 47.608013;
  location.longitude = -122.335167;

  services.udev.extraRules = ''
    # PS5 DualSense controller over USB hidraw
    KERNEL=="hidraw*", ATTRS{idVendor}=="054c", ATTRS{idProduct}=="0ce6", MODE="0660", TAG+="uaccess"
    # PS5 DualSense controller over bluetooth hidraw
    KERNEL=="hidraw*", KERNELS=="*054C:0CE6*", MODE="0660", TAG+="uaccess"
    # NuPhy keyboard WebHID access for NuPhyIO
    KERNEL=="hidraw*", ATTRS{idVendor}=="19f5", MODE="0666"
    # NeoGeo
    SUBSYSTEM=="input", ATTRS{name}=="*GHICCod USB Gamepad*", MODE="0660", GROUP="input"
  '';
  # #
  # #

  # Internationalisation properties #
  i18n.defaultLocale = "en_US.UTF-8";
  # #

  # Enable DDC/CI (i2c-dev) for software monitor input/brightness control via ddcutil
  hardware.i2c.enable = true;

  # Enable the OpenSSH daemon.
  services.openssh.enable = true;
  services.openssh.allowSFTP = true;
  services.openssh.settings.X11Forwarding = false;
  services.openssh.settings.PasswordAuthentication = false;
  services.openssh.settings.KbdInteractiveAuthentication = false;
  services.openssh.settings.PermitRootLogin = "no";
  services.resolved.settings.Resolve.LLMNR = "false";
  services.resolved.settings.Resolve.MulticastDNS = "false";
  # #

  ## MINIDLNA
  services.minidlna = {
    enable = true;
    openFirewall = true;
    settings.media_dir = [ "/mnt/elements" "/mnt/toshiba" ];
    settings.inotify = "yes";
  };
  systemd.services.minidlna = {
    after = [ "mnt-elements.mount" "mnt-toshiba.mount" ];
    wants = [ "mnt-elements.mount" "mnt-toshiba.mount" ];
  };
  ##

  # SOPS
  sops.defaultSopsFile = "/home/rjpc/secrets/zits.yaml";
  sops.validateSopsFiles = false;
  sops.secrets."wireless.env" = { };
  # #

  # Security
  security.rtkit.enable = true;
  security.doas = {
    enable = false;
    wheelNeedsPassword = false;
  };
  security.sudo.wheelNeedsPassword = false;
  # #

  # Anti-virus #
  services.clamav.daemon.enable = false;
  services.clamav.updater.enable = false;
  # #

  # Fonts #
  fonts.enableGhostscriptFonts = true; # see how nix can confuse?
  fonts = {
    enableDefaultPackages = true;

    # Install standard system fonts & popular browser web fonts
    packages = with pkgs; [
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-color-emoji
      liberation_ttf          # Drop-in replacement for Arial, Times New Roman, Courier
      # corefonts               # Microsoft fonts (Arial, Times, Verdana, etc.)
      dejavu_fonts
      font-awesome            # Icon font widely used on web pages
      roboto
    ];

    # Fine-tune font rendering and defaults for browsers
    fontconfig = {
      enable = true;

      # Crisp font rendering settings
      antialias = true;
      hinting = {
        enable = true;
        style = "slight";     # "slight" or "full" prevents blurry text
      };
      subpixel = {
        rgba = "rgb";         # Subpixel rendering for LCD/LED screens
        lcdfilter = "default";
      };

      # Set default font fallbacks so browsers don't use ugly defaults
      defaultFonts = {
        serif = [ "Liberation Serif" "Noto Serif" ];
        sansSerif = [ "Liberation Sans" "Noto Sans" ];
        monospace = [ "Liberation Mono" "Noto Sans Mono" ];
        emoji = [ "Noto Color Emoji" ];
      };
    };
  };
  # #

  # Power Management & Performance #
  powerManagement.cpuFreqGovernor = "powersave";

  # Networking #
  networking.useNetworkd = true;
  systemd.network.enable = true;
  systemd.network.wait-online.enable = false;
  # Bridge enp13s0f2u1u1 (LAN uplink) + enp10s0 (Pi 4 kiosk) into br0
  # Prevent br_netfilter (loaded by Docker/libvirt) from dropping bridged IPv6 frames for porthole
  boot.kernel.sysctl."net.bridge.bridge-nf-call-ip6tables" = 0;
  systemd.network.netdevs."20-br0" = {
    netdevConfig = {
      Kind = "bridge";
      Name = "br0";
      MACAddress = "44:67:52:26:2f:54";
    };
  };
  systemd.network.networks."30-br0-uplink" = {
    matchConfig.Name = "enp13s0f2u1u1";
    networkConfig.Bridge = "br0";
    linkConfig.RequiredForOnline = "enslaved";
  };
  systemd.network.networks."30-br0-lan-port" = {
    matchConfig.Name = "enp10s0";
    networkConfig.Bridge = "br0";
    linkConfig.RequiredForOnline = "no";
  };
  systemd.network.networks."40-br0" = {
    matchConfig.Name = "br0";
    address = [ "2001:470:b:68e::58/64" ];
    networkConfig = {
      DHCP = "yes";
      DNS = [ "192.168.12.122" "192.168.12.80" ];
      Domains = [ "home.arpa" "~." ];
      DNSDefaultRoute = true;
    };
    dhcpV4Config = {
      ClientIdentifier = "mac";
      RouteMetric = 100;
      UseDNS = false;
    };
    ipv6AcceptRAConfig = {
      RouteMetric = 100;
      UseDNS = false;
    };
    routes = [
      { Destination = "192.168.14.0/24"; Gateway = "192.168.12.72"; GatewayOnLink = true; Metric = 100; }
      { Destination = "192.168.8.0/24"; Gateway = "192.168.12.178"; GatewayOnLink = true; Metric = 100; }
    ];
  };
  networking.interfaces.wlan0.useDHCP = true;
  systemd.network.networks."40-wlan0" = {
    matchConfig.Name = pkgs.lib.mkForce "wlan*";
    networkConfig = {
      DHCP = pkgs.lib.mkForce "yes";
      DNSDefaultRoute = false;
    };
    dhcpV4Config.RouteMetric = 600;
    ipv6AcceptRAConfig.RouteMetric = 600;
    routes = [
      { Destination = "192.168.14.0/24"; Gateway = "192.168.12.72"; GatewayOnLink = true; Metric = 600; }
    ];
  };
  networking.hostName = "zits";
  networking.enableIPv6 = true;
  networking.wireless = {
    iwd.enable = true;
    iwd.settings = {
      Rank.BandModifier6GHz = 2.0;
      Rank.BandModifier5GHz = 1.5;
      Rank.BandModifier2_4GHz = 1.0;
    };
    enable = false;
    secretsFile = config.sops.secrets."wireless.env".path;
    userControlled.enable = true;
    scanOnLowSignal = false;
    networks = {
      "ext:ssid" = {
        pskRaw = "ext:psk";
        #keyMgmt = "EXTERNAL_AUTH";
        extraConfig = ''
        '';
      };
    };
  };

  # see: https://discourse.nixos.org/t/a-fast-way-for-modifying-etc-hosts-using-networking-extrahosts/4190
  # note: the hosts mode is to allow vpn split to work for mct (no longer needed but will del later - July 2024)
  # environment.etc.hosts.mode = "0644";
  # not sure this extraHosts stuff is even working?
  networking.extraHosts = ''
    172.17.0.1 host.docker.internal
    192.168.12.80 rock.home.arpa rock
    0.0.0.0 www.asusrouter.com
  '';

  # Firewall
  networking.firewall.enable = true;
  # synergy is 24800; but we do not use synergy anymore
  # 11434: Ollama API, 8188: ComfyUI Diffusion
  networking.firewall.allowedTCPPorts = [ 11434 8188 ];
  # https://datatracker.ietf.org/doc/html/rfc6056
  # allows tftp
  # networking.firewall.allowedUDPPortRanges = [ { from = 0; to = 65535; } ];
  # #

  # CUPS and SANE #
  services.printing.enable = true;
  # If true and not using printer often
  # the jounrnal will get polluted with messages
  # Also needed for geoclue and redshift?
  services.avahi.enable = true;
  # Enable SANE for scanning
  hardware.sane.enable = true;
  services.avahi.nssmdns4 = true;
  # Needed since this is an HP scanner
  # hardware.sane.extraBackends = [ pkgs.hplipWithPlugin ];
  # use below as above does not seem to scan but sees scanner
  # see: https://github.com/alexpevzner/sane-airscan
  hardware.sane.extraBackends = [ pkgs.sane-airscan ];
  # for a WiFi printer
  services.avahi.openFirewall = true;
  # using brother printer
  services.printing.drivers = [ pkgs.brlaser pkgs.brgenml1lpr pkgs.brgenml1cupswrapper ];
  # #

  # Audio and Sound #
  services.pipewire = {
    enable = true;
    audio.enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    jack.enable = false;
    wireplumber.enable = true;
    pulse.enable = true;
    extraConfig.pipewire = {
      "99-disable-bell" = {
        "context.properties" = {
          "module.x11.bell" = false;
        };
      };
    };
    wireplumber.extraConfig."51-audio-defaults" = {
      "monitor.alsa.rules" = [
        {
          matches = [
            { "node.name" = "alsa_output.usb-Jieli_Technology_USB_Composite_Device_4250315A35353802-01.analog-stereo"; }
          ];
          actions = {
            update-props = {
              "node.description" = "USB Speakers";
              "node.nick" = "USB Speakers";
              "priority.driver" = 1500;
              "priority.session" = 1500;
            };
          };
        }
        {
          matches = [
            { "node.name" = "alsa_output.pci-0000_0f_00.4.analog-stereo"; }
          ];
          actions = {
            update-props = {
              "node.description" = "Receiver (Mini-Jack)";
              "node.nick" = "Receiver";
              "priority.driver" = 1000;
              "priority.session" = 1000;
            };
          };
        }
      ];
    };
  };
  # #

  # related to bluetooth HSP/HFP mode
  # see: https://nixos.wiki/wiki/Bluetooth#No_audio_when_using_headset_in_HSP.2FHFP_mode
  hardware.enableAllFirmware = true;
  hardware.enableRedistributableFirmware = true;

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Name = "Zits";
        ControllerMode = "dual";
        FastConnectable = "true";
        Experimental = "true";
      };
      Policy = { AutoEnable = "true"; };
      # 1 is enabled and is enabled by default
      LE = { EnableAdvMonInterleaveScan = "1"; };
    };
  };

  # X11 et al #
  hardware.graphics.enable = true;
  hardware.amdgpu.opencl.enable = true;
  hardware.amdgpu.overdrive.enable = true;
  services.lact.enable = true;
  # Use raw YAML text instead of services.lact.settings because pkgs.formats.yaml
  # quotes numeric map keys ('50'), whereas lactd expects integer keys (i32) in curve:.
  environment.etc."lact/config.yaml".text = ''
    version: 7
    daemon:
      log_level: info
      admin_group: wheel
      disable_clocks_cleanup: false
    apply_settings_timer: 5
    gpus:
      1002:744C-1002:1002-0000:0d:00.0:
        fan_control_enabled: true
        fan_control_settings:
          mode: curve
          temperature_key: junction
          interval_ms: 500
          spindown_delay_ms: 5000
          change_threshold: 2
          # RDNA3 requires exactly 5 curve points (temp C -> duty 0.0..1.0)
          curve:
            50: 0.25
            68: 0.50
            80: 0.75
            90: 0.90
            98: 1.0
        power_cap: 231.0
        voltage_offset: -50
  '';
  systemd.services.lactd.restartTriggers = [
    config.environment.etc."lact/config.yaml".source
  ];
  hardware.graphics.extraPackages = [
    pkgs.rocmPackages.clr.icd
    pkgs.rocmPackages.hipblaslt
  ];
  services.xserver = {
    enable = true;
    xkb.layout = "us";
    autorun = true;
    xkb.options = "compose:ralt";
    exportConfiguration = true;
    displayManager.startx.enable = false;
    displayManager.lightdm = {
      enable = false;
      greeters.gtk.indicators = [
        "~host"
        "~spacer"
        "~clock"
        "~spacer"
        "~session"
        "~power"
      ];
      greeters.gtk.clock-format = "%A %F %I:%M%p";
    };
    windowManager.cwm.enable = true;
    desktopManager.xfce.enable = true;
    desktopManager.wallpaper.mode = "scale";
  };
  services.displayManager.gdm.enable = true;


  # TODO: explain in detail or link to somewhere that does
  # what these settings mean...
  services.libinput = {
    enable = true;
    mouse = {
      middleEmulation = false;
      tapping = false;
      tappingButtonMap = "lmr";
    };
  };
  # #

  # TODO: learn more about xdg—still confusing to me
  xdg.menus.enable = true;
  xdg.portal = {
    enable = true;
    configPackages = [ pkgs.gnome-session ];
    extraPortals = [ pkgs.xdg-desktop-portal-gtk pkgs.xdg-desktop-portal-wlr ];
  };
  # #

  # Docker et al
  virtualisation.docker = {
    enable = true;
    logDriver = "journald";
    liveRestore = true;
    # package = pkgs.docker_27; # if you want a version other than latest?
    daemon.settings = {
      ipv6 = true;
      "fixed-cidr-v6" = "2001:db8:1::/64";
    };
  };
  virtualisation.docker.autoPrune = {
    enable = true;
    flags = [ "--all, --volumes" ];
  };
  virtualisation.podman.enable = false;
  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      package = pkgs.qemu_kvm;
      runAsRoot = true;
      swtpm.enable = true;
    };
  };
  virtualisation.spiceUSBRedirection.enable = true;
  programs.virt-manager.enable = true;
  virtualisation.virtualbox.host.enable = false;
  # #

  # system and users #
  environment.pathsToLink = [ "/share/zsh" ];
  environment.wordlist.enable = true;
  environment.systemPackages = with pkgs; [
    ddcutil
    mailutils
    age
    arandr
    awscli2
    bluez-tools
    bc
    btrfs-progs
    curl
    cmake
    quickemu
    virt-viewer
    drawterm-wayland
    talosctl
    kubectl
    # https://github.com/nix-community/colmena
    colmena
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-desktop
    direnv
    dust
    ed
    eslint
    fastfetch
    fd
    feh
    ffmpeg-full
    fortune
    gh
    inputplug
    go
    gopls
    grpcui
    jq
    lact
    libreoffice
    makemkv # WARNING got 525 SSL Handshake failed...
    nixd
    nixpkgs-fmt
    nixpkgs-review
    pamixer
    pciutils
    poppler-utils
    rpi-imager
    ripgrep
    screen
    scrot
    slack
    unzip
    usbutils
    wget
    xdg-utils
    # nwg-look is the GTK settings editor the Hyprland FAQ recommends.
    nwg-look

    # Cursor themes. Being in systemPackages is what makes these visible:
    # nwg-look and Hyprland both scan XDG_DATA_DIRS, which already contains
    # /run/current-system/sw/share, so no symlinking is needed. Without at
    # least one, the cursor list in nwg-look only offers Adwaita and there
    # is nothing to switch back to the stock cursor from.
    apple-cursor           # macOS, and macOS-White
    bibata-cursors         # Bibata, material-style, has many variants
    breeze-hacked-cursor-theme # closest to a Windows 11 look
    catppuccin-cursors
    libXft
    xev
    xmodmap
    xbindkeys
    xscreensaver
    zathura
    zoom-us
    clamav
    firefox
    htop
    gnupg
    gnumake
    google-chrome
    antigravity-cli
    antigravity-fhs
    libaacs
    libbluray
    mons
    mpv-unwrapped # see overlays
    (pkgs.writeScriptBin "mplay" (builtins.readFile ./mplay.py))
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.opencode2
    overskride
    polybar
    p11-kit
    (python3.withPackages (ps: with ps; [
      mcp
      beautifulsoup4
      markdownify
      requests
      httpx
    ]))
    (pkgs.writeShellScriptBin "mcp-kiwix" ''
      exec python3 /home/rjpc/.local/share/mcp-servers/kiwix/mcp_kiwix.py "$@"
    '')
    (pkgs.writeShellScriptBin "mcp-sentinel" ''
      exec python3 /home/rjpc/.local/share/mcp-servers/sentinel/mcp_sentinel.py "$@"
    '')
    (pkgs.writeShellScriptBin "mcp-fetch" ''
      exec python3 /home/rjpc/.local/share/mcp-servers/fetch/mcp_fetch.py "$@"
    '')
    sshfs
    sops
    (vscode-with-extensions.override {
      vscodeExtensions = with vscode-extensions; [
        bbenoist.nix
        dracula-theme.theme-dracula
        eamodio.gitlens
        enkia.tokyo-night
        golang.go
        mechatroner.rainbow-csv
        ms-azuretools.vscode-docker
        ms-toolsai.jupyter
        ms-python.python
        ms-vscode.makefile-tools
        naumovs.color-highlight
        jnoortheen.nix-ide
      ];
    })
    # wine
    #(pkgs.lutris.override {
    #  extraPkgs = pkgs: [
    #    pkgs.wineWow64Packages.stagingFull
    #    pkgs.winetricks
    #  ];
    # })
  ];
  users.users.rjpc = {
    isNormalUser = true;
    extraGroups = [
      "audio"
      "cdrom"
      "dialout"
      "docker"
      "i2c"
      "kvm"
      "libvirtd"
      "lp"
      "lxd"
      "scanner"
      "sound"
      "wheel"
      "seat"
    ];
    shell = "${pkgs.zsh}${pkgs.zsh.shellPath}";
    openssh.authorizedKeys.keys = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDSyXlhHmdEqtgjmaai2E1LLswqBh+PiNMiArJbci/hzAGvc6k3LfTwIic4o7nrTxBrF/IGJ0C9fPuFVq0k2qcKOICgte9Ff4stzlAt07VoSpK36GySEO7xuUM9izFy5f12cWU2JUJ75PkdB2RAQz30iPWouW5GFjQlYQEi7mOqSijYBkf7FAwDZXgr3XCRUx4/2t5riJOK7Xe3wQrPEp7TMvzDgxt33OAByoymqC4klMni+HmYjPEMFZU20M7AwXN0PHilc3u3lOWVmLSEqNPwNmo3VHmD5teUpuQTdQSX9933PNfM68Cga806Dktn7QghAcTVSL70oLelAGtdPNWqnazEO2O4jYGkCEn08BzNOn2PEvJZN/CmFRYkLfWpxcOUh74EnYziTkhNTWuNGBlf5mOkBX/cqk2idGmk/XlRGnlmlmthp6eXsYsRCce98kXzcle1fYuTM7t+jvtCxRs2p/EqbVKVx6mV1mITABuITZy+H/Bz//Vm7WScHRKLj7Fa2X5z6jcP/80eNB/t9T0TFda1zF1Ng0HDfZBN61hwbBKrRHAh/vLT8yWviJtW/2oRdUwUdb0Q/kVLsv8MPjVq2t3bXIXNSy4pkdblnzVgmjZxqqYktOVtSrXf2Tj5CHLlN+LX5/eOauZ3oFCBBEB9/bQgE5isdWuxM8jBKVEBfQ== root@wyvern.home.arpa"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILholwnT7Oplq6htidYfkxf8Z/aSpaSW6yU3YENQm3FC rjpc@zerocool"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJNo24kFmOht87GEejqv4uWquucROWu4Fw8v8JaElomJ rjpc@alphonse"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDRD43YeRHIv/H4S8Hj9bw0uoGRo0W9mCMMOZvtHPBLi rjpc@air"
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCvODA0utimDS5vMsmJ8JpcR9VWRIcb8mMPVm5MNZZkvqqnlqSIu0N98aHQJkp3rWEAYHCUWGSDYRi4qjdJ2p/llQSINrZhUwgUWukdUxOwU7Ru0bMZ7aBBoUXjgFFZLF1WlKVETW/wy3O39zb3L/MSTJIrAwwI3trNcqln3EEOix7cyfZteL8FbdTtus0vVAyi5iiqOcx9gv+jGAagxhd7Yh0pWo0a6MZb0sDDbHN8tXC21RFYBKa6IMmJQ505gx0N76bSb6xmSSaH1nb2khttBkT8sdu57uagnE4foDz00hSuBpOrIgawPMTyuyX2hvuDfchHet+/XBzOXH4eudHw92AE2m99cFHgrQuE9aMXN4a/iM3g/3ig1kU86GKaVWg1llzJ3oTjEBNzLXAb2zt9ZBAmkCwd+EF+n35mqD0UiIclyuTgZzUbmF7LCM/tUDaFOSl6PbY0tW6FcN26aFsWEgreTZ6edALKNO/bG7jlCxA+MxAoYgUbdp2Aa5Ywcu76nBECesvQRFaw4khF/+Lj39izA1pwenWM7fVSbX5DF3S0XwTA2OZINIxcVnE48+vup2NH8Oy27Kkc5j7MnlmueRUb9ptvUqk+vTZ49qnxipabp729q+fojoAENUz0xeQugDwVXPBBXTJGg29DYdsUYOxbIvkgY0QQmcKF6snaOw== rjpc@x13s"
    ];
  };
  security.pki.certificateFiles = [ ./certs/rock-ca.crt ];

  services.glances = {
    enable = true;
    openFirewall = true;
  };

  ## LAN UNIX MAIL SERVER (OpenSMTPD -> ~/Maildir, read with `mail`)
  environment.variables.MAIL = "$HOME/Maildir";
  services.opensmtpd = {
    enable = true;
    setSendmail = true;
    serverConfiguration = ''
      listen on 0.0.0.0 port 25
      listen on ::1 port 25
      action "local" maildir
      match from local for local action "local"
      match from src 192.168.12.0/24 for domain { "zits", "zits.home.arpa" } action "local"
    '';
  };
  networking.firewall.interfaces.br0.allowedTCPPorts = [ 25 ];

  system.stateVersion = "22.11";
}
