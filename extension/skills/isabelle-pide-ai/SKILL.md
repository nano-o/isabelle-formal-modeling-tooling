---
name: isabelle-pide-ai
description: Set up Isabelle2026 and use the project's PIDE AI MCP server to develop, inspect, and verify Isabelle proofs, including closing goals with try0 and sledgehammer and searching with find_theorems. Use for theory or ML work in a project with isabelle_version=Isabelle2026.
---

# Proving with Isabelle2026 and PIDE AI

Run `"$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling" doctor` from the project.
If the PIDE AI component needs setup, use the tooling clone's
`scripts/setup-pide-ai.sh`. It fetches the tooling's pinned upstream commit,
registers it and its Tool_Extensions (the `sledgehammer` and
`build_document` tools) in the Isabelle2026 user home, builds their JARs, and
sets the preference that makes every PIDE AI session save ASCII escapes. On a
host with both Isabelle releases, point `ISABELLE_TOOLING_ISABELLE2026` at
the 2026 installation or executable before starting the agent host.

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
should git-ignore that directory.

## Closing goals

Do not guess proof steps by trial. When the method you expect does not close
a goal at once, let Isabelle search:

- `try0` runs the standard methods (`simp`, `auto`, `blast`, `force`,
  `metis`, `linarith`, ...) for a few seconds. It selects no facts, so give
  it the ones you suspect: `using foo try0 simp: f_def intro: bar_I`.
- `sledgehammer` also selects facts, from every imported theory, and calls
  external provers. Use it when `try0` fails or you do not know the lemmas.
  Run one at a time, with a timeout of about 30 seconds.

There are two ways to run them:

- The `sledgehammer` tool leaves the file unchanged. Give the `node` and the
  `line` of the command that states the goal: a `lemma`, `have`, `show` or
  `apply`, never the `sorry` or `by` after it. If a later command shares that
  line, as in `have "P" by auto`, also pass `line_prefix`: the line from its
  first character, indentation included, to the end of the goal's command.
  Set `timeout_ms` to 30000. The result's `proofs` lists what it found. If
  `list_extensions` does not list the tool, use the commands below and tell
  the user that the tooling setup is out of date (doctor fails).
- Diagnostic commands such as `try0`, `sledgehammer [timeout = 30]` and
  `find_theorems`, written into a theory with `edit_get_state`, report their
  output as info. `edit_get_state` and `get_state` return it only with
  `details: ["infos"]`; look for `Try this:`. To keep the rest of a proof
  checking meanwhile, follow the command with a temporary `sorry`, then
  replace both with the proof. Never leave a diagnostic command in a theory:
  every later check and the build run it again. Where re-checking the theory
  after each edit would be slow, use `create_scratch` for a scratch theory
  that imports it by its session-qualified name; scratch files go away when
  the session stops.

Choose among the proofs found for speed and robustness, not readability:
readers follow the specifications and the main theorem statements, not the
proofs. A one-line `metis` or `smt` proof is fine. Take the fastest one and
skip any reported as slow or timing out. Copy it with its `using` facts,
since it proves the goal from them. A method that runs for more than about
10 seconds probably loops; replace it. If nothing is found, split the goal:
unfold the definitions it mentions, or state an intermediate `have` or a
separate lemma, and search for each part.

## Searching

- Run `find_theorems` and `find_consts` as diagnostic commands, as above.
  Unlike grep, they also find the facts that commands such as `datatype` and
  `inductive` generate. In `find_theorems` patterns, write unknowns as `_` or
  `?x`, since a free `x` matches only a variable named `x`. The criteria
  `intro`, `elim`, `dest` and `solves` search for rules about the current
  goal, `name:` searches fact names, and `find_theorems (10) ...` limits the
  output. `find_consts "_ list => nat"` searches by type, and `strict:`
  requires the whole type to match.
- These commands and sledgehammer see only the theories imported where they
  run. Search other theories' sources as text, such as the Isabelle2026
  distribution's `src/HOL`.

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
`sorry` is fine as temporary scaffolding, for example to check that planned
lemmas suffice for a main result before proving them. Before reporting work
as finished, remove every `sorry` and `oops` you added (grep the changed
files for both), then run `isabelle build -D <formal-root>` with the
Isabelle2026 executable, as the project requires. Use the project's formal
instructions for build options and its conventions for proof completeness.
