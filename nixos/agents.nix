# Coding agents: the CLIs, shared skills, and MCP servers.
#
# Home Manager manages the agents' context and skills in their config
# directories. Shared MCP servers use Codex's system config and a Claude Code
# plugin. Claude Code's UANT profile has its own configuration and plugins.

{
  config,
  inputs,
  lib,
  pkgs,
  pkgsUnstable,
  ...
}:

let
  mkContext =
    profile: agent:
    let
      dir = ../dotfiles/agents;
      fragments = map (file: lib.trim (builtins.readFile (dir + "/${file}"))) [
        "common.md"
        "${agent}.md"
        "${profile}/common.md"
        "${profile}/${agent}.md"
      ];
    in
    lib.concatStringsSep "\n\n" ([ "# Agent instructions" ] ++ lib.filter (text: text != "") fragments)
    + "\n";

  # Both agents share upstream skills and local directories containing SKILL.md.
  localSkills = lib.mapAttrs (name: _: ../skills + "/${name}") (
    lib.filterAttrs (
      name: type: type == "directory" && builtins.pathExists (../skills + "/${name}/SKILL.md")
    ) (builtins.readDir ../skills)
  );
  skills = {
    # Upstream ships a skill per directory; `caveman` itself is the compression
    # mode, the rest (caveman-commit, caveman-review, ...) are extras.
    caveman = "${inputs.caveman}/skills/caveman";
  }
  // localSkills;

  claudeUant = {
    configDir = "${config.home.homeDirectory}/.claude-uant";
    skillsCheckout = "${config.xdg.dataHome}/claude-uant/claude-skills";
    context = mkContext "uant" "claude";
    skills = { inherit (skills) caveman; };
    mcpServers = { };
    plugins = [ ];
    settings = { };
  };

  # The upstream installer writes to ~/.agents, other agent tools, and
  # CLAUDE.md. Use it once it supports profile-local links and a managed
  # CLAUDE.md. The private checkout also keeps team files outside the Nix store.
  claudeSkillsUant = pkgs.writeShellApplication {
    name = "claude-skills-uant";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.git
      pkgs.util-linux
      config.programs.gh.package
    ];
    text = ''
      checkout=${lib.escapeShellArg claudeUant.skillsCheckout}
      profile=${lib.escapeShellArg claudeUant.configDir}
      repo=https://github.com/pin-to-pay/claude-skills.git

      if [[ $# -gt 1 || ( $# -eq 1 && ''${1-} != --ensure ) ]]; then
        echo "Usage: claude-skills-uant [--ensure]" >&2
        exit 2
      fi

      umask 077
      install -d -m 0700 "$(dirname "$checkout")"
      exec 9>"$checkout.lock"
      flock 9

      # Use the user's GitHub CLI login without changing global Git config.
      github_git=(git -c credential.https://github.com.helper= \
        -c 'credential.https://github.com.helper=!gh auth git-credential')
      if [[ ! -d "$checkout/.git" ]]; then
        "''${github_git[@]}" clone "$repo" "$checkout"
      elif [[ $(git -C "$checkout" config --get remote.origin.url) != "$repo" ]]; then
        echo "Unexpected origin in $checkout" >&2
        exit 1
      elif [[ $# -eq 0 ]]; then
        "''${github_git[@]}" -C "$checkout" pull --ff-only
      fi

      if [[ ! -f "$checkout/.claude/CLAUDE.md" ]]; then
        echo "Missing Claude Code overlay in $checkout" >&2
        exit 1
      fi

      shopt -s nullglob
      declare -A sources=()
      # Claude-specific skills take precedence over shared team skills.
      for skill in "$checkout/.agents/skills/"* "$checkout/skills/"*; do
        [[ -f "$skill/SKILL.md" ]] || continue
        sources["$profile/skills/''${skill##*/}"]=$skill
      done
      for agent in "$checkout/.claude/agents/"*.md; do
        [[ -f "$agent" ]] || continue
        sources["$profile/agents/''${agent##*/}"]=$agent
      done

      if [[ -L "$profile/skills" || -L "$profile/agents" ]]; then
        echo "Expected profile-local skills and agents directories in $profile" >&2
        exit 1
      fi
      mkdir -p "$profile/skills" "$profile/agents"
      # Existing profile entries outside the checkout take precedence.
      for target in "$profile/skills/"* "$profile/agents/"*; do
        source=''${sources[$target]-}
        current=
        if [[ -L "$target" ]]; then
          current=$(readlink "$target")
        fi
        if [[ "$current" == "$checkout/"* ]]; then
          if [[ -z "$source" ]]; then
            rm -- "$target"
          elif [[ "$current" != "$source" ]]; then
            ln -sfnT "$source" "$target"
          fi
        elif [[ -n "$source" ]]; then
          echo "Keeping existing profile entry: $target" >&2
        fi
        unset 'sources[$target]'
      done
      # Only entries that do not exist in the profile remain.
      for target in "''${!sources[@]}"; do
        ln -sT "''${sources[$target]}" "$target"
      done
    '';
  };

  jsonFormat = pkgs.formats.json { };
  claudeMcpPluginUant = pkgs.runCommand "claude-code-uant-mcp" { } ''
    install -Dm644 ${
      jsonFormat.generate "claude-uant-plugin.json" {
        name = "claude-code-uant-mcp";
      }
    } "$out/.claude-plugin/plugin.json"
    install -Dm644 ${
      jsonFormat.generate "claude-uant-mcp.json" {
        mcpServers = lib.mapAttrs (_: lib.hm.mcp.addType) claudeUant.mcpServers;
      }
    } "$out/.mcp.json"
  '';
  claudePluginArgsUant = lib.concatMap (plugin: [
    "--plugin-dir"
    (toString plugin)
  ]) (lib.optional (claudeUant.mcpServers != { }) claudeMcpPluginUant ++ claudeUant.plugins);
  claudePackageUant = pkgs.writeShellScriptBin "claude-uant" ''
    export CLAUDE_CONFIG_DIR=${lib.escapeShellArg claudeUant.configDir}
    ${lib.getExe claudeSkillsUant} --ensure || exit $?
    # The Home Manager finalPackage includes the personal profile's plugins.
    export DISABLE_AUTO_COMPACT=1
    exec ${lib.getExe config.programs.claude-code.package} ${lib.escapeShellArgs claudePluginArgsUant} "$@"
  '';

  claudeProfilePackage = pkgs.writeShellScriptBin "claude" ''
    export DISABLE_AUTO_COMPACT=1
    personal=${lib.escapeShellArg config.programs.claude-code.configDir}
    uant=${lib.escapeShellArg claudeUant.configDir}
    profile=''${CLAUDE_CONFIG_DIR:-$personal}

    if [[ "$profile" == "$uant" || "$profile" -ef "$uant" ]]; then
      exec ${lib.getExe claudePackageUant} "$@"
    elif [[ "$profile" == "$personal" || "$profile" -ef "$personal" ]]; then
      exec ${lib.getExe config.programs.claude-code.finalPackage} "$@"
    fi

    # Other configuration directories use their own plugins.
    exec ${lib.getExe config.programs.claude-code.package} "$@"
  '';
in
{
  _module.args = {
    inherit claudeProfilePackage;
    # The Desktop launcher shares the CLI's work profile and skill installer.
    inherit claudeSkillsUant;
    claudeUantConfigDir = claudeUant.configDir;
  };

  home.packages = [
    (lib.hiPrio claudeProfilePackage) # Takes precedence over Home Manager's finalPackage in PATH.
    claudePackageUant
    claudeSkillsUant
    pkgs.bubblewrap # Codex Linux sandbox.
    pkgs.pi-coding-agent # `pi`, the agent little-coder is built on.
    pkgsUnstable.terraform-mcp-server # Stable still packages 0.5.2.

    # Token usage and cost reports from the agents' local session logs, which
    # the VS Code extensions share with the CLIs. Absent from stable.
    #
    # Main commans:
    # ccusage daily --by-agent
    # ccusage monthly
    # ccusage session
    # ccusage claude blocks
    pkgsUnstable.ccusage
  ];

  home.file = {
    ".pi/agent/settings.json".source = ../dotfiles/pi/settings.json;

    "${claudeUant.configDir}/CLAUDE.md".text = ''
      ${lib.trim claudeUant.context}

      @${claudeUant.skillsCheckout}/.claude/CLAUDE.md

      ## UANT workflow paths

      Resolve team workflow paths under the project's `.agents/` when present,
      otherwise under `${claudeUant.skillsCheckout}/.agents/`.
      References to `~/.agents/` in the team process use this private checkout.
    '';
  }
  // lib.mapAttrs' (
    name: source:
    lib.nameValuePair "${claudeUant.configDir}/skills/${name}" {
      inherit source;
      recursive = true;
    }
  ) claudeUant.skills
  // lib.optionalAttrs (claudeUant.settings != { }) {
    "${claudeUant.configDir}/settings.json".source =
      jsonFormat.generate "claude-uant-settings.json" claudeUant.settings;
  };

  programs = {
    mcp = {
      enable = true;
      servers.terraform.command = "${pkgsUnstable.terraform-mcp-server}/bin/terraform-mcp-server";
    };

    claude-code = {
      enable = true;
      enableMcpIntegration = true;
      package = pkgsUnstable.claude-code;
      context = mkContext "personal" "claude";

      inherit skills;
    };

    codex = {
      enable = true;
      package = pkgsUnstable.codex;
      context = mkContext "personal" "codex";

      inherit skills;
    };
  };
}
