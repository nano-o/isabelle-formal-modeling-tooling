---
name: isabelle-pide-ai
description: Set up Isabelle2026 and use the project's PIDE AI MCP server to develop, inspect, and verify Isabelle proofs. Use for theory or ML work in a project with isabelle_version=Isabelle2026.
---

# Proving with Isabelle2026 and PIDE AI

Run `"$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling" doctor` from the project.
If the PIDE AI component needs setup, use the tooling clone's
`scripts/setup-pide-ai.sh`. It fetches the tooling's pinned upstream commit,
registers it in the Isabelle2026 user home, builds its JARs, and sets the
preference that makes every PIDE AI session save ASCII escapes. On a host
with both Isabelle releases, point `ISABELLE_TOOLING_ISABELLE2026` at the
2026 installation or executable before starting the agent host.

The project's `isabelle-pide-mcp` server starts a session with the project
session's requirements and keeps the project theories editable. Use
`list_sessions` and `get_session_state` to check readiness. Read and edit a
theory with `read` and `edit_get_state`, and use `get_state` to inspect the
surrounding proof and diagnostics. Check the theory beyond the edited
commands, especially after changes to imports or declarations. Tool paths
are relative to the project root.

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

## Editors and validation

PIDE AI and jEdit maintain independent document state. Coordinate file
ownership before editing, and save or reload editor buffers before switching
between them. Independent agents can work in separate worktrees.

Use `isabelle build -D <formal-root>` with the Isabelle2026 executable for
final validation. Use the project's formal instructions for build options
and its conventions for proof completeness.
