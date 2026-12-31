{
  claudeSkillsUant,
  claudeUantConfigDir,
  config,
  lib,
  pkgs,
  ...
}:

let
  # Disable to restore the package's original link handling. Profile data stays
  # in its own writable directories.
  routeProfileLinks = true;
  claudeDesktopUantConfigHome = "${config.xdg.configHome}/claude-uant";
  browserMimeTypes = [
    "text/html"
    "application/xhtml+xml"
    "x-scheme-handler/http"
    "x-scheme-handler/https"
    "x-scheme-handler/chromium"
  ];

  braveUant = pkgs.writeShellScriptBin "brave-uant" ''
    export XDG_CONFIG_HOME=${lib.escapeShellArg claudeDesktopUantConfigHome}
    exec ${lib.getExe config.programs.brave.finalPackage} \
      --user-data-dir=${lib.escapeShellArg "${claudeDesktopUantConfigHome}/BraveSoftware/Brave-Browser"} \
      --disk-cache-dir=${lib.escapeShellArg "${config.xdg.cacheHome}/claude-uant/BraveSoftware/Brave-Browser"} \
      --no-default-browser-check "$@"
  '';

  # GNOME's xdg-open delegates to GIO, which can use the session's default
  # browser. Explicitly launch the work browser for HTTP(S) links from either
  # the Desktop process or Code commands with the normal XDG root restored.
  # Remove this shim when Desktop supports selecting a browser per profile.
  # https://github.com/anthropics/claude-code/issues/18435
  profileXdgOpen = pkgs.writeShellScriptBin "xdg-open" ''
    if [[ $# -eq 1 && ( "''${XDG_CONFIG_HOME-}" == ${lib.escapeShellArg claudeDesktopUantConfigHome} || "''${CLAUDE_CONFIG_DIR-}" == ${lib.escapeShellArg claudeUantConfigDir} ) ]]; then
      case "''${1,,}" in
        http://*|https://*)
          exec ${lib.getBin pkgs.glib}/bin/gio launch ${lib.escapeShellArg "${config.xdg.dataHome}/applications/brave-uant.desktop"} "$1"
          ;;
      esac
    fi
    exec ${pkgs.xdg-utils}/bin/xdg-open "$@"
  '';

  claudeDesktop = pkgs.callPackage ../../pkgs/claude-desktop.nix {
    profileXdgOpen = if routeProfileLinks then profileXdgOpen else null;
  };

  # Work around the alternate XDG_CONFIG_HOME inherited by Claude Code.
  # Restore the usual root for shell commands, shell-form hooks and stdio MCP
  # servers without managing their mutable settings. Remove this prefix when
  # Desktop supports a per-profile data directory without redirecting XDG.
  # https://code.claude.com/docs/en/env-vars
  claudeDesktopUantShellPrefix = pkgs.writeShellScript "claude-desktop-uant-shell-prefix" ''
    export XDG_CONFIG_HOME=${lib.escapeShellArg config.xdg.configHome}
    ${lib.optionalString routeProfileLinks ''
      export PATH=${lib.makeBinPath [ profileXdgOpen ]}:"$PATH"
      export BROWSER=${lib.getExe braveUant}
    ''}
    exec ${lib.getExe pkgs.bash} -c "$1"
  '';

  claudeDesktopUant = pkgs.writeShellScriptBin "claude-desktop-uant" ''
    # Prepare the shared work profile with the usual XDG root so gh can use its
    # existing login. As with claude-uant, a failed skill setup prevents launch.
    XDG_CONFIG_HOME=${lib.escapeShellArg config.xdg.configHome} \
      ${lib.getExe claudeSkillsUant} --ensure || exit $?
    # Desktop's bundled Code shares the CLI's work context, skills and settings.
    export CLAUDE_CONFIG_DIR=${lib.escapeShellArg claudeUantConfigDir}

    # Workaround for missing native multi-account profiles in Claude Desktop:
    # https://github.com/anthropics/claude-code/issues/18435
    # Signed builds ignore CLAUDE_USER_DATA_DIR (verified in 19.9903.1).
    # Electron uses XDG_CONFIG_HOME/Claude on Linux, keeping the work login
    # and app state in a separate, writable directory.
    # https://www.electronjs.org/docs/latest/api/app/#appgetpathname
    # Once Desktop supports a per-profile data directory, use it instead and
    # remove the shell prefix, GH_CONFIG_DIR override and manual XDG restoration.
    export XDG_CONFIG_HOME=${lib.escapeShellArg claudeDesktopUantConfigHome}
    ${lib.optionalString routeProfileLinks ''
      export BROWSER=${lib.getExe braveUant}
    ''}

    # Redirecting XDG also redirects gh, including when Desktop invokes it
    # outside Code sessions. Preserve the usual GitHub CLI login. Remove this
    # override together with the alternate XDG root.
    # https://cli.github.com/manual/gh_help_environment
    export GH_CONFIG_DIR="''${GH_CONFIG_DIR:-${config.xdg.configHome}/gh}"
    # Respect an explicitly configured prefix.
    export CLAUDE_CODE_SHELL_PREFIX="''${CLAUDE_CODE_SHELL_PREFIX-${claudeDesktopUantShellPrefix}}"

    # Desktop itself and processes outside the shell prefix still inherit the
    # alternate root. Set XDG_CONFIG_HOME=${config.xdg.configHome} in the work
    # Desktop's Local environment editor to restore it for all local Code
    # sessions and dev servers. If the editor is unavailable, set it in each
    # saved local environment (only those Code sessions receive it).
    # Desktop stores these editable values encrypted and has no documented
    # declarative interface for them. Remove the saved XDG_CONFIG_HOME override
    # from Desktop when the launcher stops redirecting XDG_CONFIG_HOME.
    # https://code.claude.com/docs/en/desktop#environment-variables-in-local-sessions
    exec ${lib.getExe claudeDesktop} "$@"
  '';

  # A shared default handler lets the user resolve the ambiguous target of
  # a claude:// link. Never display or log the link, which may contain a login
  # code. Cancel without opening either profile.
  claudeLinkHandler = pkgs.writeShellScript "claude-link-handler" ''
    [[ $# -gt 0 ]] || exit 1
    for uri in "$@"; do
      [[ "''${uri,,}" == claude://* ]] || exit 1
    done

    profile=$(${lib.getExe pkgs.zenity} --list --title="Open Claude link" \
      --text="Choose the Claude account for this link." \
      --column="Profile" --hide-header Personal UANT) || exit 0

    case "$profile" in
      Personal)
        if [[ "''${XDG_CONFIG_HOME-}" == ${lib.escapeShellArg claudeDesktopUantConfigHome} || "''${CLAUDE_CONFIG_DIR-}" == ${lib.escapeShellArg claudeUantConfigDir} ]]; then
          unset BROWSER CLAUDE_CODE_SHELL_PREFIX
        fi
        export XDG_CONFIG_HOME=${lib.escapeShellArg config.xdg.configHome}
        export CLAUDE_CONFIG_DIR=${lib.escapeShellArg config.programs.claude-code.configDir}
        exec ${lib.getExe claudeDesktop} "$@"
        ;;
      UANT)
        exec ${lib.getExe claudeDesktopUant} "$@"
        ;;
    esac
  '';
in
{
  home.packages = [
    claudeDesktop
    claudeDesktopUant
  ]
  ++ lib.optional routeProfileLinks braveUant;

  # Both profiles share an application ID, so GNOME may group their windows.
  xdg.desktopEntries = {
    "com.anthropic.Claude-uant" = {
      name = "Claude (UANT)";
      exec = "${lib.getExe claudeDesktopUant} %U";
      icon = "claude-desktop";
      categories = [
        "Utility"
        "Development"
      ];
    };
  }
  // lib.optionalAttrs routeProfileLinks {
    brave-uant = {
      name = "Brave (UANT)";
      exec = "${lib.getExe braveUant} %U";
      icon = "brave-browser";
      categories = [
        "Network"
        "WebBrowser"
      ];
      mimeType = browserMimeTypes;
    };
    claude-link-handler = {
      name = "Choose Claude profile";
      exec = "${claudeLinkHandler} %U";
      icon = "claude-desktop";
      noDisplay = true;
      mimeType = [ "x-scheme-handler/claude" ];
    };
  };

  xdg.mimeApps.defaultApplications."x-scheme-handler/claude" =
    lib.mkIf routeProfileLinks "claude-link-handler.desktop";

  xdg.configFile."claude-uant/mimeapps.list" = lib.mkIf routeProfileLinks {
    text = lib.generators.toINI { } {
      "Default Applications" = lib.mapAttrs (_: lib.concatStringsSep ";") (
        config.xdg.mimeApps.defaultApplications
        // lib.genAttrs browserMimeTypes (_: [ "brave-uant.desktop" ])
      );
    };
  };
}
