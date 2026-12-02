---
name: isabelle-setup
description: Set up and check the Isabelle formal-modeling tooling for a project checkout, in either Isabelle release — the runtime tooling clone at the project's pin, binding a project and its project files (init, sync, update, remove), what to do after a pin change, and doctor. Use when the user asks to "set up Isabelle for this project", to add formal modelling to a codebase, after changing the tooling pin, or when doctor fails. The release's own setup steps are in its workflow skill (isabelle-ic2-iq or isabelle-pide-ai).
---

# Setting up Isabelle for a project

The tooling reaches a project as committed files: this skill and the others
the project's release and kind install, under `.agents/skills/` (Claude Code
sees them through `.claude/skills/`), the project's MCP server in
`.mcp.json` and `.codex/config.toml`, and a block in the root `AGENTS.md`.
The descriptor, `isabelle-tooling.conf`, names the release in
`isabelle_version`:

- **Isabelle2025-2**: the `iq` server, the `ic2-prover` worker profiles, and
  the workflow skill `isabelle-ic2-iq`, which holds this release's setup
  steps (Isabelle on `PATH`, the I/R environment, the ic2 component, the I/Q
  plugin and token, jEdit).
- **Isabelle2026**: the `isabelle-pide-mcp` server and the workflow skill
  `isabelle-pide-ai`, which holds this release's setup steps
  (`setup-pide-ai.sh`, `ISABELLE_TOOLING_ISABELLE2026`).

`isabelle-tooling init` installed the files before this session started,
pinned at the commit recorded as `tooling_revision` in the descriptor. You
never install or configure the agent host itself. Every step below reads,
runs a tooling command, or *shows* the user a command that touches their
home directory; run those only when the user says so.

The entry point is `"$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling"`, written
`isabelle-tooling` below.

## 1. The runtime tooling clone

`ISABELLE_TOOLING_ROOT` names the clone of `isabelle-formal-modeling-tooling`
at a path the user chose, never inside a project checkout. The project's
MCP server and proof worker find the tooling only through it.

```bash
test -x "$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling" && echo ok
git -C "$ISABELLE_TOOLING_ROOT" rev-parse HEAD
```

If the variable is unset or wrong, stop and tell the user to set it in their
shell profile and restart the host session. The clone must be checked out,
clean, at the project's `tooling_revision`; one clone serves every project on
that pin, and a project on another pin fails doctor with the revision it
needs. Keep that clone at the `stable` branch and develop the tooling in a
separate worktree of it.

If every tooling command, doctor included, stops with `unknown key:
model_kind`, the project is a theory project (§2) and the clone predates
project kinds: it must be checked out at the project's `tooling_revision`,
as above.

Then take the release's own setup steps from its workflow skill, and have
the user approve the project's configuration once per host: Codex CLI reads
`.codex/config.toml` only in a trusted project, and Claude Code asks to
approve the MCP server from `.mcp.json` at the first start (or the user
lists it in `enabledMcpjsonServers` in `.claude/settings.local.json`).

## 2. Binding a project

If the checkout has no `isabelle-tooling.conf` yet, the user runs, before a
host session starts there (ask for the session name, an Isabelle identifier,
the project's kind and release, and where the formal artifacts go: default
`formal/`, code at `.`):

```bash
"$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling" init --session <Name> [--kind code|theory] [--isabelle-version Isabelle2026] [--formal-rel formal] [--source-rel .]
```

Without `--isabelle-version` the project uses Isabelle2025-2. The kind is
what the project models. `code`, the default, is a model of an
implementation: the project gets every skill of its release and a session
that imports `HOL-Library.Word`. `theory` is for Isabelle theories with no
implementation to model, such as a protocol specification or mathematics:
the project gets only this skill, `isabelle-proving` and its release's
workflow skill, and a session that imports only `Main`. When the checkout
has no code under study, ask the user whether it is a theory project. The
descriptor records a theory project as `model_kind=theory`; changing the
kind later is a migration, described in the tooling's README.

It creates the descriptor and `<formal>/{ROOTS,AGENTS.md,README.md,
CLAUDE.md -> AGENTS.md}` and `<formal>/<Name>/{ROOT,<Name>.thy}`, installs
the project files, prints every path it touched and the `git add` command
for them, and never stages, commits or overwrites anything. The files are
committed with the project, so every clone and worktree has them.

To move an existing project to the other release, first build its theories
with that release and resolve any release-specific proof changes. Then run
`isabelle-tooling update REV --isabelle-version Isabelle2026` (or
`Isabelle2025-2` to go back), and review the changed project files, the
descriptor, and any project-owned instructions that name the old release.

Afterwards:

- `isabelle-tooling sync --check` checks the project files against the pin,
  read-only.
- `isabelle-tooling sync` reinstalls exactly the pinned files; it refuses
  rather than overwrite a managed file someone edited.
- `isabelle-tooling update REV` (or `update stable`) is the only command that
  moves the pin (§3).
- `isabelle-tooling remove` takes the project files out again, leaving the
  session and the instruction files.
- `isabelle-tooling skills list` and `skills show NAME` print the skills of
  the pinned revision without installing anything.

A project whose descriptor predates project files (no
`.isabelle-tooling/inventory.json`) adopts them with `update REV`.

**Changing the tooling's skills.** In a development worktree of the tooling,
`isabelle-tooling sync --link --source <worktree>` replaces the installed
skills with symlinks into it, so an edit shows in the next session without a
reinstall. That is development state: nothing in it may be committed, doctor
fails on it without `--allow-dirty`, and `isabelle-tooling sync` restores the
copies.

## 3. After a pin change

1. `isabelle-tooling update REV` installs the project files of `REV`; review
   and commit them. The runtime clone must then be at `REV` too.
2. Redo the release's setup steps that the new revision changes. Under
   Isabelle2026, rerun `setup-pide-ai.sh` when the PIDE AI pin or what setup
   installs changes, as when the `Tool_Extensions` were added; under
   Isabelle2025-2, rerun the script whose product doctor reports stale.
   Doctor names the script in either case.
3. Restart the project's MCP server (`/mcp` in Claude Code) or start a new
   session: a host sees changed skills, profiles or MCP servers only in a
   new session, and a running server keeps the code it started with.
4. Run doctor (§4).

## 4. Doctor, then build

```bash
"$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling" doctor
isabelle build -D <formal>   # with the release's executable
```

Doctor reads only; it prints remediation commands and runs none. Fix what it
reports, in order, then rerun it. In both releases it checks the descriptor,
`ISABELLE_TOOLING_ROOT`, the Isabelle release, a clean clone at the pin, the
project files (`sync --check`), and the hosts' configuration: it fails while
an Isabelle formal-modeling plugin or its marketplace is installed in either
host, or a user-level copy of the project's MCP server or worker profile
exists, and prints the command that removes each one; show it to the user.
Under Isabelle2025-2 it also checks the AutoCorrode submodule, the ic2
component and its JAR, systemd user scopes, the I/Q plugin and token, and
the I/R environment. Under Isabelle2026 it checks the PIDE AI component, its
`Tool_Extensions` and their JARs, the preference that saves ASCII symbols,
the server's memory cap, and raw symbol glyphs in the theory sources, and
notes a preference that leaves the server's tools out.

A green doctor and a building empty session is the finished setup. Then
hand over to `isabelle-proving` with the release's workflow skill; in a code
project, first to `isabelle-modeling` (the conventions interview comes
first), later to `isabelle-differential`, and to `isabelle-assurance` for
the statement of what was established.

## What this skill never does

Install or configure Claude Code or Codex CLI, or an Isabelle plugin for
them; download Isabelle; write under `$HOME` on its own; register a
project's own AutoCorrode copy as a component; nest the tooling clone inside
a project checkout.
