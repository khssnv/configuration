{
  claudeSkillsUant,
  claudeUantConfigDir,
  config,
  lib,
  pkgs,
  ...
}:

let
  claudeDesktop = pkgs.callPackage ../../pkgs/claude-desktop.nix { };
  claudeDesktopUantConfigHome = "${config.xdg.configHome}/claude-uant";

  # Work around the alternate XDG_CONFIG_HOME inherited by Claude Code.
  # Restore the usual root for shell commands, shell-form hooks and stdio MCP
  # servers without managing their mutable settings. Remove this prefix when
  # Desktop supports a per-profile data directory without redirecting XDG.
  # https://code.claude.com/docs/en/env-vars
  claudeDesktopUantShellPrefix = pkgs.writeShellScript "claude-desktop-uant-shell-prefix" ''
    export XDG_CONFIG_HOME=${lib.escapeShellArg config.xdg.configHome}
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
in
{
  home.packages = [
    claudeDesktop
    claudeDesktopUant
  ];

  # Both profiles share an application ID, so GNOME may group their windows.
  # Global claude:// links can open the personal instance. Keep protocol and
  # MIME associations on the package-provided launcher to avoid competing
  # handlers. Use native profile-specific launchers once Desktop provides them.
  xdg.desktopEntries."com.anthropic.Claude-uant" = {
    name = "Claude (UANT)";
    exec = "${lib.getExe claudeDesktopUant} %U";
    icon = "claude-desktop";
    categories = [
      "Utility"
      "Development"
    ];
  };
}
