{
  config,
  pkgs,
  userName,
  ...
}:

{
  imports = [ ./shares.nix ];

  zramSwap.enable = true;

  networking.networkmanager = {
    enable = true;
    plugins = [ pkgs.networkmanager-openvpn ];
  };

  # Desktop and laptop hardware commonly needs redistributable firmware for
  # Wi-Fi, Bluetooth, audio DSPs, and CPU microcode.
  hardware.enableRedistributableFirmware = true;

  # Keep *.lan names resolvable while a VPN is active.
  services.resolved.enable = true;

  services.xserver = {
    enable = true;
    xkb.layout = "us,ru,kz";
  };

  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;

  # GSConnect implements KDE Connect protocol for GNOME. This NixOS option
  # installs the extension and opens the protocol ports in the firewall.
  programs.kdeconnect = {
    enable = true;
    package = pkgs.gnomeExtensions.gsconnect;
  };

  time.timeZone = "Asia/Almaty";

  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_AU.UTF-8";
    LC_IDENTIFICATION = "en_AU.UTF-8";
    LC_MEASUREMENT = "en_AU.UTF-8";
    LC_MONETARY = "en_AU.UTF-8";
    LC_NAME = "en_AU.UTF-8";
    LC_NUMERIC = "en_AU.UTF-8";
    LC_PAPER = "en_AU.UTF-8";
    LC_TELEPHONE = "en_AU.UTF-8";
    LC_TIME = "en_AU.UTF-8";
  };

  fonts = {
    packages = [ pkgs.jetbrains-mono ];

    fontconfig.defaultFonts.monospace = [ "JetBrains Mono" ];
  };

  services.printing.enable = true;

  services.netdata = {
    enable = true;
    # Nixpkgs excludes the dashboard from the default package.
    # See https://wiki.nixos.org/wiki/Netdata.
    package = pkgs.netdata.override { withCloudUi = true; };
  };

  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  users.users.${userName} = {
    isNormalUser = true;
    description = "Alisher Khassanov";
    shell = pkgs.zsh;
    extraGroups = [
      "docker"
      "networkmanager"
      "wheel"
    ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKLB7lnUc9iy4UYdAl5q2qmrB1VEuRMcucluAe6WFpYV a.khssnv@gmail.com"
    ];
  };

  programs.zsh.enable = true;

  # Brave reads managed policies from /etc; other profile settings stay editable.
  environment.etc."brave/policies/managed/downloads.json".text = builtins.toJSON {
    DownloadDirectory = "/home/\${user_name}/Downloads/Brave";
  };

  environment.etc."slack-desktop.conf".text = builtins.toJSON {
    defaults.DownloadPath = "/home/${userName}/Downloads/Slack";
  };

  # Using system config to keep the user config mutable.
  #
  # TODO: Disable automatic compaction when Codex supports it natively.
  # https://github.com/openai/codex/issues/4106
  environment.etc."codex/config.toml".source =
    (pkgs.formats.toml { }).generate "codex-system-config"
      {
        mcp_servers.terraform.command =
          config.home-manager.users.${userName}.programs.mcp.servers.terraform.command;
      };

  security.sudo.wheelNeedsPassword = false;

  nixpkgs.config.allowUnfree = true;

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  environment.systemPackages = with pkgs; [
    curl
    dmidecode
    ethtool
    htop
    inxi
    iw
    lm_sensors
    lshw
    lsscsi
    nvme-cli
    pciutils
    powertop# TODO: consider `powerManagement.powertop.enable = true;` for laptops.
    smartmontools # TODO: consider `services.smartd.enable = true;` for periodic smart checks.
    usbutils
    vim
    wget
  ];

  # udev rules for Ledger hardware wallets.
  hardware.ledger.enable = true;

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  virtualisation.docker.enable = true;
}
