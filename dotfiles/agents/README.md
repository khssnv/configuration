# AI Agent Instructions

The instruction fragments are organized by agent and account profile. The
following example uses profiles named `personal` and `work`.

```text
agents/
├── common.md
├── codex.md
├── claude.md
├── personal/
│   ├── codex.md
│   ├── common.md
│   └── claude.md
├── work/
│   ├── common.md
│   └── claude.md
└── ...
```

A profile's context consists of the root `common.md`, root agent-specific file,
profile `common.md`, and profile agent-specific file, in that order. Empty
fragments are skipped. Home Manager assembles the context.

The table shows launch commands and instruction paths for the example profiles.
See [`nixos/agents.nix`](../../nixos/agents.nix) for the configured profiles.

| Command | Profile | Instruction file |
| --- | --- | --- |
| `codex` | `personal` | `~/.codex/AGENTS.md` |
| `claude` | `personal` | `~/.claude/CLAUDE.md` |
| `claude-work` | `work` | `~/.claude-work/CLAUDE.md` |

## Writing instructions

- Use level-two headings (`##`) for sections. The combined document has a
  single top-level title.
- Avoid positional references such as "above" or "below". Refer to a named
  rule or section only if it is included in every profile that uses the
  reference.
- Define each rule once. Put shared rules in the broadest applicable scope.
- Express exceptions with explicit conditions. File order alone does not
  resolve contradictory instructions.
- Use agent-specific files for tool names and agent-specific syntax.
  Resolve imports relative to the installed instruction file or use absolute
  paths.
