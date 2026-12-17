---
name: isabelle-pide-ai
description: Isabelle2026's setup steps and the project's PIDE AI MCP server — setup-pide-ai.sh, editing and live state, the sledgehammer and build_document tools, diagnostic commands through edit_get_state, symbols on disk, the memory cap, and checking before reporting. Use with isabelle-proving for theory or ML work in a project using pide-ai (the Isabelle2026 default), and with isabelle-setup when setting it up.
---

# Isabelle2026 and PIDE AI

This skill says how to set up Isabelle2026, and how to edit, check and query
theories through the project's PIDE AI server. How to develop the proofs themselves (closing goals,
searching, stating properties, pitfalls) is in `isabelle-proving`; there,
"at the goal" means through the tools and commands below. Binding a project,
pin changes and doctor are in `isabelle-setup`.

## Setup

This workflow's steps, between `isabelle-setup`'s runtime clone (§1) and its
doctor (§4):

- The user installs the official Isabelle2026 distribution; the tooling
  never downloads it. On a host with both releases, the user sets
  `ISABELLE_TOOLING_ISABELLE2026` to the 2026 installation or executable
  before starting the agent host. The bare `isabelle` on `PATH` may be
  another release, so name the 2026 executable in every command.
- Show the user `"$ISABELLE_TOOLING_ROOT/scripts/setup-pide-ai.sh"` and run
  it only when they say so. It fetches the tooling's pinned upstream commit
  into the clone, registers it and its Tool_Extensions (the `sledgehammer`
  and `build_document` tools) in the Isabelle2026 user home, builds their
  JARs, sets the preference that makes every PIDE AI session save ASCII
  escapes, and prints how to undo each. Run it while no Isabelle2026 jEdit
  runs, since jEdit rewrites the preferences when it exits.

## The server

The project's `isabelle-pide-mcp` server starts a session with the project
session's requirements and keeps the project theories editable. Use
`list_sessions` and `get_session_state` to check readiness. Read and edit a
theory with `read` and `edit_get_state`, and use `get_state` to inspect the
surrounding proof and diagnostics. Check the theory beyond the edited
commands, especially after changes to imports or declarations. Tool paths
are relative to the project root. The server speaks MCP over stdio only, so
PIDE AI's `pide_ai_cli` client is not available. The `build_document` tool
writes files: a session's LaTeX sources and PDF, into `output/` under the
project root unless its `out_dir` says otherwise, so a project that uses it
should git-ignore that directory. It needs a session whose ROOT sets
`document = pdf` and lists `document_files` (the scaffolded session sets
`document = false`), with its theories loaded first, for example by
`get_state`.

Tools that wait for a stable document state allow 10 seconds by default.
If that wait expires, retry the read or state query with a larger
`await_stable_document_state_timeout_ms`, for example `30000`. After an
edit timeout, read the file first. The edit may already be on disk even
if PIDE reports it as submitted but not yet applied. To see whether the
prover is busy, call `get_session_state` with `show_statistics: true` and
check `ml_tasks_running` and `ml_workers_active`.

## Commands at a goal

`isabelle-proving` says when to run `try0`, sledgehammer, `find_theorems`
and the other diagnostic commands. Under PIDE AI there are two ways:

- The `sledgehammer` tool leaves the file unchanged. Give the `node` and the
  `line` of the command that states the goal: a `lemma`, `have`, `show` or
  `apply`, never the `sorry` or `by` after it. If a later command shares that
  line, as in `have "P" by auto`, also pass `line_prefix`: the line from its
  first character, indentation included, to the end of the goal's command.
  The search timeout (`timeout_ms`) defaults to 30000 and starts after
  synchronization. The result's `proofs` lists what it found. If
  `list_extensions` does not list the tool, use the commands below, and run
  doctor before telling the user why. Doctor fails when Isabelle2026 does
  not load the pinned Tool_Extensions, which setup fixes, and notes a
  `pide_ai_tools_include` or `pide_ai_tools_exclude` preference that leaves
  tools out. If it reports neither, the server probably started before setup
  registered them: ask the user to restart it (`/mcp` in Claude Code).
- Diagnostic commands such as `try0`, `sledgehammer [timeout = 30]`,
  `find_theorems`, `find_consts`, `quickcheck` and `nitpick [timeout = 20]`,
  written into a theory with `edit_get_state`, report their output as info. `edit_get_state` and
  `get_state` return it only with `details: ["infos"]`; look for
  `Try this:`. To keep the rest of a proof checking meanwhile, follow the
  command with a temporary `sorry`, then replace both with the proof. Where
  re-checking the theory after each edit would be slow, use
  `create_scratch` for a scratch theory that imports it by its
  session-qualified name; scratch files go away when the session stops.

## Isabelle symbols on disk

Theory files hold Isabelle symbols as ASCII escapes, for example
`\<forall>` and `\<open>`. Isabelle's batch build rejects raw Unicode glyphs
such as `∀` and `‹`. PIDE AI shows and accepts glyphs, and saves escapes
where its option `pide_ai_unicode_symbols_disk` is false:

- The server's own session gets the option from the launcher. A session that
  you start with `start_session` takes it from the Isabelle user preferences,
  which setup writes; the launcher refuses to start without them. Also pass
  it yourself, so that the session saves escapes even if the preference was
  lost: `"options": ["pide_ai_unicode_symbols_disk=false"]`.
- After editing, check the files you changed for raw glyphs, for example with
  `grep -nP '[^\x00-\x7F]' FILE`; doctor also lists the project's theory
  sources that hold them. If a session saved glyphs, stop it, start it again
  with the option, and rewrite the file with `isabelle symbols FILE`, using
  the Isabelle2026 executable.

## Memory

The launcher runs the server in a systemd user scope with a memory cap, 8G by
default (`ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY`, or `pide_ai_max_memory` in
the project's descriptor), and limits each session's prover heap to what the
cap leaves beside the server's JVM. A runaway proof then fails with "Run out
of store - interrupting threads" in its own session; if that session's
prover exits ("Failed to recover - exiting"), start the session again and
change the proof. Several large sessions together can still reach the cap.
The whole server then ends and the host reports it disconnected: ask the
user to restart it (`/mcp` in Claude Code), and run fewer sessions at once.
Stop the sessions you no longer need.

## Editors

PIDE AI and jEdit maintain independent document state. Coordinate file
ownership before editing, and save or reload editor buffers before switching
between them. Independent agents can work in separate worktrees.

## Checking and finishing

While working, check theories with the server's live state (`get_state`,
`get_session_state`) rather than with `isabelle build`. A theory whose
status is ok has no errors, but it may still contain `sorry`, which
`get_state` counts as `bad` and `get_session_state` lists with
`show_bad: true`, and proofs abandoned with `oops`, which nothing reports.
So grep the changed files for both before reporting. The final build that
`isabelle-proving` asks for is `isabelle build -D <formal-root>` with the
Isabelle2026 executable; use the project's formal instructions for build
options and its conventions for proof completeness.
