# Architecture

## Components

For the default workflow, the host owns the Isabelle2025-2 installation, the project Git
worktrees, the agent, Isabelle/jEdit for human review, and this tooling clone
with its AutoCorrode submodule, I/R Python environment, and built ic2 JAR.

Projects can opt in to Isabelle2026 in their descriptor. The managed agent
configuration then launches PIDE AI over stdio for that checkout. The launcher
loads the project's session requirements, leaving its theories editable.
Setup keeps the pinned PIDE AI source and JARs under `.pide-ai/` in the
tooling clone, registers the component and its `Tool_Extensions` (the
`sledgehammer` and `build_document` tools) in the Isabelle2026 user home, and
sets the user preference that makes every PIDE AI session save Isabelle
symbols as ASCII escapes. The server speaks MCP over stdio only; the launcher
opens no TCP port, which PIDE AI serves without authentication.

The launcher reads the Isabelle2026 settings environment once (`isabelle
getenv -d`), adds a Poly/ML heap limit to its ML options, and replaces itself
with `env -i SETTINGS systemd-run --user --scope … -- isabelle pide_mcp …`.
Because the environment carries `ISABELLE_SETTINGS_PRESENT`, Isabelle and the
JVM keep those settings rather than reading the settings files again, and
every prover the server starts gets the limit. In scope mode `systemd-run`
runs the server itself, so the server keeps the launcher's pid and stdio:

```text
pide-ai-<checkout>-<pid>.scope           (MemoryMax = cap, MemorySwapMax = 0)
  bash …/lib/Tools/java                  (the launcher's pid; Isabelle's wrapper)
    └── java … isabelle.Isabelle_Tool pide_mcp   (the MCP server)
          ├── poly --maxheap … (one per session)  + ML statistics monitor
          └── …
```

A signal to the launcher's pid reaches Isabelle's wrapper, as without the
scope; the JVM then ends when the host closes its stdin, and stays in the
scope until then.

The earlier containerized design (in this repository's history and in the
project that extracted it) is gone from the core workflow; isolation is
deferred and will return as a wrapper around the native commands described
here. See [jai-agent-isolation.md](jai-agent-isolation.md) and
[security.md](security.md) for the preserved design and threat notes.

## Lifecycle

`start-ic2.sh` runs `isabelle ic2 server start --daemon` from the project's
formal root, with the base session as logic, the formal root as a session
directory, `-o document_variants=` to suppress typesetting, and, where
available, `-o process_policy=systemd-run --user --scope -p MemoryMax=…`,
which Isabelle prefixes to the Poly/ML command:

```text
isabelle ic2 server start --daemon -n ic2-<checkout>-<hash>   (JVM daemon)
  ├── systemd-run --user --scope … poly …                     (Headless.Session prover)
  └── python3 …/AutoCorrode/ir/repl.py                        (I/R bridge, from the clone's .venv)
```

`--daemon` returns once the server is serving; a cold heap build continues in
the background and `server status` shows the phase. The daemon subscribes to
the session's phase changes: if the prover process terminates it marks the
server failed with the exit code, cancels the in-flight check with reason
`prover_died`, tears down the I/R bridge, and refuses further work until the
server is stopped and started again.

## Control path

```text
agent
  → scripts/ic2.sh ACTION            (resolves the checkout, derives the server name)
  → isabelle ic2 … -n NAME           (client JVM, cwd = formal root)
  → $ISABELLE_HOME_USER/ic2/NAME.sock
  → resident Headless.Session
```

The control socket is a Unix-domain socket in a mode-0700 directory; there is
no network listener unless `--mcp` is requested. Several servers coexist by
name; `isabelle ic2 server status` without `-n` lists them all, so an orphaned
server is visible rather than hidden.

## Resolution

Every script derives the project from the committed descriptor at the
checkout root, found by `--project-root` or by walking up from the current
directory, and the tooling clone from its own location. See the README for
the descriptor format and the naming rule.

## Checkout roles

A checkout is either the jEdit worktree, where a human's jEdit owns the
theory buffers and agents edit through I/Q, or an ic2 worktree, where
workers edit theories on disk. The role is recorded, never inferred from
Git's layout: in a `.bare` repository every checkout, the jEdit worktree
included, is a linked worktree. Two files under `git rev-parse --git-path
isabelle-tooling/`, per-worktree Git data that is never committed, carry
it:

- `ic2-worktree`, written by `ic2.sh worktree add` and `worktree mark`;
- `jedit`, written by `launch_jedit.sh` with jEdit's pid and I/Q write
  root. jEdit inherits an exclusive lock on it across the launcher's final
  `exec`, so the record is live exactly while that jEdit runs, whatever
  PID namespace reads it.

`ic2.sh preflight` passes only in a marked checkout that no live jEdit
owns, and `start` and `check` refuse beside a live jEdit. The launcher
refuses while the checkout's ic2 server runs, so a finished ic2 worktree
can be opened in jEdit once its server has stopped. A plain `isabelle
jedit` records nothing; the marker is the safeguard and the record a
backstop.

## Delivery to projects

A project receives the tooling's instructions and configuration as
committed files, installed by `bin/isabelle-tooling init`, `sync` and
`update` from the Git object its descriptor pins, never from a working
tree: the skills, the two worker profiles, the `iq` MCP server entries for
both hosts and a block in the root instruction files. An inventory in
`.isabelle-tooling/` records what was installed, so `sync --check` and
doctor detect drift and partial installs. The code those files call still
runs from the one tooling clone that `ISABELLE_TOOLING_ROOT` names, which
must be at the project's pin. Each release has its own manifest: the
release-independent skills, `isabelle-setup` and `isabelle-proving`, go to
both, with `isabelle-ic2-iq` for the setup and the ic2 and I/Q workflows
under Isabelle2025-2 and `isabelle-pide-ai` for the setup and PIDE AI under
Isabelle2026, which also receives the `isabelle-pide-mcp` server entries
instead of `iq` and no worker profiles.
