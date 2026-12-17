# Validation records

`stable` names the commit that appended the newest entry below. Each entry
is a validation record commit: the commit at which the fixtures below
passed, plus the entry itself. The mechanical checks are rerun at exactly
that commit before `stable` moves to it.

The records from 2026-09-29 to 2026-10-29 ran earlier fixtures and are in
Git history: `git show f5460ce:docs/validation.md`.

## Fixtures

Run the acceptance fixtures in a fresh Git repository and a small existing
codebase. Use isolated host configurations on Claude Code and Codex CLI
and start sessions from the checkout root and a subdirectory. Run Codex
fixtures at medium reasoning effort in the background with stdin closed.

Confirm skill, agent and I/Q discovery, including the root `.mcp.json` and
symlinked skill aliases from a subdirectory. In link mode, make a skill edit
in the development worktree and confirm a fresh host session sees it. Run
`sync` to restore the copies and confirm the tree is clean. Connect through
I/Q and delegate one smoke proof to the worker.

Exercise the command interface: `skills show` emits exactly the selected
Git object's bytes, with no provenance on stdout; `skills list` reports the
same revision; inspection works without a prover or network. Cover the
project pin when the tooling checkout has a different `HEAD` or uncommitted
skill edits, inspection outside a project (reads `stable`), unknown skill
names, malformed descriptors and missing pinned objects. Check that `init`
installs the complete integration at `stable`, `sync` preserves the pin, and
only `update` changes it. Include a skill with a supporting reference file,
to show that installation preserves the directory and not just `SKILL.md`.

Installer tests cover unrelated MCP servers, TOML content outside the
managed block, unmanaged collisions, edited owned entries, blocks and files,
obsolete entries, missing pinned commits, runtime mismatch, a pre-existing
root `AGENTS.md`, `CLAUDE.md` as a symlink and as a regular file, refusal
with unstaged or untracked managed paths, concurrent installer runs,
destinations on another filesystem than the temporary directory, and an
injected failure after each publication step, including during Isabelle
`init`'s session scaffold: the printed commands restore the tree, `check`
and doctor fail until they do, and a retry then succeeds. Adoption runs
`update` against a snapshot of the offer-exchange checkout (a linked
worktree at its current commit), with its own `.claude/skills/`, root
`AGENTS.md` and `CLAUDE.md` symlink. Confirm that doctor is read-only by
checking Git status and listing files in the project and runtime checkouts
before and after.

In fresh sessions started at the root and in a subdirectory, list the
worker profiles and tools each host offers, and have the proof worker
attempt an I/Q call, which must be unavailable to it. Exactly one worker
definition and one main-session `iq` server may be visible, so that a
passing smoke proof cannot hide a user-level or plugin duplicate.

## 2026-11-25: Isabelle2026 with PIDE AI, and no agent-board

Candidates
: isabelle-formal-modeling-tooling `4df9533`, this commit's parent. The
  fixtures ran at `c9e0372`, which differs from it only in this file's
  opening paragraph. The candidate adds the opt-in Isabelle2026 release
  with the PIDE AI MCP server (`306d28c`, `25771f7`), removes the
  agent-board integration, and fixes the review findings (`d13a255`).
: AutoCorrode `9c06706`, unchanged. PIDE AI `6618654`, the tooling's pin of
  kappelmann/isabelle-pide-ai.

Hosts
: Claude Code 2.1.332 with claude-opus-5-5, in auto permission mode.
: Codex CLI 0.172.0 with gpt-6.2-astra at medium reasoning effort, with
  automatic review in the workspace-write sandbox.
: Isabelle2025-2 (`89701cf1768e`) and Isabelle2026 (`096842708b28`),
  Git 2.43.0, Python 3.12.3, on Linux.

Setup
: The runtime was the tooling checkout at the candidate. The fixtures used
  their own Isabelle user home (`USER_HOME`), holding the ic2 registration,
  the I/Q plugin and the PIDE AI registration for both releases.
: The hosts ran with the user's own configuration, which holds no Isabelle
  skill, worker profile, `iq` or PIDE server: fresh configuration roots
  would have needed copies of the hosts' login credentials.
: Fixtures: fresh `git init` repositories, a shallow clone of stellar-core,
  and clones of the three offer-exchange projects at their commits pinned
  to `43cb769`.

Passed
: `make validate` (44 Python tests, the shell tests and the rendered
  profiles) and `make check-isabelle` on Isabelle2025-2 and on
  Isabelle2026: export-check fixtures, the model runner including a
  resident-mode input failure, and both template kinds including FSet. Run
  at the candidate and again at this record commit.
: `setup-pide-ai.sh` in the fixtures' user home: it fetched the pin,
  registered it and built its JARs.
: 90 mechanical checks, at the candidate and again at this record commit:
  - On Isabelle2025-2: `init` of a code project in a fresh repository and
    in stellar-core, and of a theory project; the installed skills, worker
    profiles, `iq` server and blocks, with no agent-board text;
    `sync --check`, `sync` keeping the pin, read-only doctors and session
    builds.
  - On Isabelle2026: `init` of a theory and a code project, with
    `isabelle-pide-ai` and neither `isabelle-proving` nor `isabelle-setup`,
    the PIDE server and its Codex timeouts, and no ic2 worker or `iq`;
    read-only doctors and session builds. Doctor fails without the PIDE AI
    registration and, given Isabelle2025-2 as Isabelle2026, names
    `ISABELLE_TOOLING_ISABELLE2026`.
  - Switching a project to Isabelle2026, where `ic2.sh` still runs `name`
    but refuses `start`, and back, which restores the original files.
  - `update` of the three offer-exchange projects from `43cb769`, after
    which their installed files no longer mention agent-board and their
    doctors pass.
  - The command interface: `skills show` matching the pinned Git object
    from a subdirectory, `skills list` naming the pin, `--project-root`,
    unknown skills, a skill of the other release, a malformed descriptor and
    a missing pinned commit.
: Claude Code discovery from the root and from `formal/`. An Isabelle2025-2
  project showed one copy of each of its five skills, one `ic2-prover` and
  one `iq` server. An Isabelle2026 project showed only `isabelle-pide-ai`
  and `isabelle-pide-mcp`, with its 14 tools.
: Codex discovery of the project's skills from the root and from
  `formal/`, for both releases.
: The worker smoke proof on both hosts: the coordinator created the ic2
  worktree with `ic2.sh worktree add`, the worker passed `preflight`, had no
  I/Q tool on Claude Code, proved the lemma through ic2, built the session,
  committed and stopped its server, and the coordinator reviewed the diff.
  On Codex the worker role and `iq` server came from the overrides below;
  no session there had an I/Q tool, since the `iq` server cannot start
  without a jEdit, so that probe shows nothing about the profile.
: The PIDE AI smoke proof on both hosts, in the main session: doctor,
  `list_sessions`, `get_session_state`, `read`, `edit_get_state` and
  `get_state` proved the lemma with Isabelle symbols kept escaped on disk;
  the Isabelle2026 session build passed and the change was committed.

Not rerun
: Codex's loading of a trusted project's `.codex/config.toml`. Trusting the
  fixtures would have changed the user's Codex configuration, so the Codex
  sessions received the managed block's MCP server and the worker role as
  one-off `-c` overrides with the same values.
: An I/Q connection, the jEdit fixture, link mode on a host and the
  behavioural scenarios. No jEdit ran, so Claude Code listed the `iq`
  server as failed. The bridge, the link code and the jEdit worktree guard
  are unchanged. `launch_jedit.sh` only gained a refusal for Isabelle2026
  projects, which no test covers; a dry run refused an Isabelle2026 fixture
  and printed the command for an Isabelle2025-2 one.
: The phase 4 modeling fixture: the modeling skill changed only in naming
  each release's proof skill, and the setup skill only in dropping its
  board section.

Observations
: Without trust, Codex discovered the project's skills but not its MCP
  server or worker role, and warned that untrusted project-local
  configuration is disabled.
: `ic2.sh start` refuses in an Isabelle2026 project with exit status 2,
  like its other refusals.
: On Codex, the coordinator's first `ic2.sh worktree add` failed in the
  sandbox and passed when retried with approval.
: The six Claude Code sessions cost $2.31. The two Codex smoke proofs'
  coordinators read 0.93M input tokens, 94% of them cached, and wrote 3.1k.

## 2026-12-01: PIDE AI's memory cap, Tool_Extensions and workflow skills

Candidates
: isabelle-formal-modeling-tooling `8c07b97`, this commit's parent. Since
  `6d72982` it caps the PIDE AI server's memory and saves ASCII symbols from
  every session (`c3fafbc`, which isabelle-ivy pinned without a record),
  registers PIDE AI's Tool_Extensions, which serve the `sledgehammer` and
  `build_document` tools (`399fa4f`, review fixes in `6dd1c07`), teaches
  `isabelle-pide-ai` to close goals with them (`c8ae564`, `4b40681`,
  `ef61606`), and splits `isabelle-proving` into release-independent
  guidance and the workflow skills `isabelle-ic2-iq` and `isabelle-pide-ai`,
  with `isabelle-setup` covering both releases (`3ff4d4d`, `f8a2b3f`,
  `f8575ad`).
: AutoCorrode `9c06706` and PIDE AI `6618654`, unchanged.

Hosts
: Claude Code 2.1.334 with claude-opus-5-5, in auto permission mode.
: Codex CLI 0.172.0 with gpt-6.2-astra at medium reasoning effort, with
  automatic review in the workspace-write sandbox.
: Isabelle2025-2 (`89701cf1768e`) and Isabelle2026 (`096842708b28`),
  Git 2.43.0, Python 3.12.3, on Linux.

Setup
: The runtime was a clone of the tooling at the candidate, with `stable`
  there, so that the user's runtime checkout could stay at `c3fafbc` for
  isabelle-ivy. The fixtures used their own Isabelle user home
  (`USER_HOME`), holding the ic2 registration, the I/Q plugin and the
  PIDE AI registration for both releases.
: The hosts ran with the user's own configuration, which holds no Isabelle
  skill, worker profile, `iq` or PIDE server. The user's Codex
  configuration trusted the two Codex host fixtures for the run, and those
  entries were removed afterwards. Claude Code approved each host fixture's
  project MCP servers through `enabledMcpjsonServers` in its
  `.claude/settings.local.json`.
: Fixtures: fresh `git init` repositories, a shallow clone of stellar-core,
  clones of the three offer-exchange projects and simplex-blog at their
  commits pinned to `6d72982`, and of isabelle-ivy at its commit pinned to
  `c3fafbc`.

Passed
: `make validate` (47 Python tests, the shell tests and the rendered
  profiles) and `make check-isabelle` on Isabelle2025-2 and on
  Isabelle2026: export-check fixtures, the model runner and both template
  kinds. Run at the candidate and again at this record commit.
: `setup-pide-ai.sh` in the fixtures' user home: it registered the pin with
  its Tool_Extensions and built their JARs.
: 110 mechanical checks, at the candidate and again at this record commit:
  - On Isabelle2025-2: `init` of a code project in a fresh repository and
    in stellar-core, with its six skills, and of a theory project, with
    `isabelle-setup`, `isabelle-proving` and `isabelle-ic2-iq`; the worker
    profiles, the `iq` server and the root block; `sync --check`, `sync`
    keeping the pin, read-only doctors and session builds.
  - On Isabelle2026: `init` of a theory and a code project, with
    `isabelle-setup`, `isabelle-pide-ai` and `isabelle-proving`, the PIDE
    server and its Codex timeouts, and no ic2 worker; read-only doctors that
    check the Tool_Extensions, and session builds. Doctor fails without the
    PIDE AI registration and, given Isabelle2025-2 as Isabelle2026, names
    `ISABELLE_TOOLING_ISABELLE2026`.
  - A user home holding only the PIDE AI core, as the previous setup left
    it: doctor fails on the missing Tool_Extensions and notes a
    `pide_ai_tools_exclude` preference; rerunning setup adds the
    Tool_Extensions, and doctor then passes.
  - Switching a project to Isabelle2026, where `ic2.sh` refuses `start`
    with status 2, and back, which restores every file.
  - `update` of the three offer-exchange projects and simplex-blog from
    `6d72982`, and of isabelle-ivy from `c3fafbc`, after which each has its
    release's skills and passes a read-only doctor.
  - The command interface: `skills show` matching the pinned Git object
    from a subdirectory and ignoring uncommitted skill edits, `skills list`
    naming the pin and, outside a project, reading `stable`,
    `--project-root`, unknown skills, a skill of the other release in each
    direction, a malformed descriptor and a missing pinned commit.
: The PIDE AI server through the launcher on Isabelle2026: it listed 16
  tools; `sledgehammer` proposed `by simp`; `build_document` wrote the PDF
  of a session that defines a document. The server ran in a systemd scope
  with `MemoryMax`, `MemorySwapMax=0` and `OOMPolicy=stop`. A theory written
  through a second session, started with `start_session`, kept `\<forall>`
  escaped on disk. Under a 6G cap, which leaves each prover a 1024M Poly/ML
  heap, a runaway ML computation ran its session out of store and ended it;
  the server went on answering, and the other session checked a new theory.
  The cgroup killed nothing.
: Claude Code discovery from the root and from `formal/`. An Isabelle2025-2
  project showed one copy each of its three skills, one `ic2-prover` and
  the `iq` server. An Isabelle2026 project showed its three skills, no
  worker, and `isabelle-pide-mcp` connected with its 16 tools.
: Codex discovery from the root and from `formal/`: the same skills for
  each release and, for Isabelle2025-2, the `ic2_prover` role from the
  trusted project's `.codex/config.toml`.
: The worker smoke proof on Isabelle2025-2, on both hosts: the coordinator
  created the ic2 worktree, the worker proved both lemmas through ic2 with
  no I/Q tool, built the session, committed and stopped its server, and the
  coordinator reviewed the diff. On Codex the worker ran in the
  `ic2_prover` role from the project's configuration.
: The PIDE AI smoke proof on Isabelle2026, on both hosts, in the main
  session: doctor, then the server's `read`, `sledgehammer`,
  `edit_get_state` and `get_state` closed both lemmas, one with the proof
  `sledgehammer` proposed, with Isabelle symbols kept escaped on disk; the
  session build passed and the change was committed. On Codex the server
  came from the trusted project's configuration.
: Each of the four smoke commits' sessions rebuilt with `isabelle build -c`.

Not rerun
: An I/Q connection, the jEdit fixture, link mode on a host and the
  behavioural scenarios. No jEdit ran, so Claude Code listed the `iq`
  server as failed. The bridge, the link code, `launch_jedit.sh` and the
  jEdit worktree guard are unchanged.
: The phase 4 modeling fixture: the modeling skill changed only in naming
  the workflow skills.

Observations
: `build_document` first refused the scaffolded session, which sets
  `document = false`, though the skill did not say a document was needed;
  `ef61606` says so.
: Asked to list their MCP servers without calling a tool, the Codex
  discovery sessions reported none, while `codex mcp list` showed
  `isabelle-pide-mcp` enabled from the trusted project and the Codex smoke
  proof called six of its tools.
: Claude Code did not apply `enableAllProjectMcpServers` given through
  `--settings` to the fixtures; `enabledMcpjsonServers` in the project's
  `.claude/settings.local.json` did.
: When the Codex Isabelle2026 smoke session ended, its server's scope stayed
  active, holding only Isabelle's Naproche server (10 MB), until stopped by
  hand. The Claude Code sessions' scopes ended with their servers.
: The six Claude Code sessions cost $2.16. The two Codex smoke proofs'
  coordinators read 0.86M input tokens, 92% of them cached, and wrote 2.0k.

## 2026-12-17: PIDE AI timeouts and session statistics

Candidates
: isabelle-formal-modeling-tooling `b6925ba`, this commit's parent.
  The PIDE AI skill explains how to check an edit after a timeout and
  how to inspect the prover's task and worker counts.
: PIDE AI `0771b11` from the Isabelle2026 branch, up from `6618654`.
  AutoCorrode stays at `9c06706`.

Environment
: Isabelle2026 (`096842708b28`), Git 2.43.0 and Python 3.12.3 on Linux.
  The fixtures used a separate tooling worktree and Isabelle user homes.
  A Python client spoke MCP over stdio through the project launcher.

Passed
: `make validate`, including 47 Python tests, and `make check-isabelle`
  with Isabelle2026. The first run reached the 4 GiB scope limit during
  the template tests. The full Isabelle suite passed in a 6 GiB scope
  with a 2 GiB JVM heap and two prover threads.
: Fresh setup compiled the core and Tool_Extensions. In a second user
  home, setup replaced both registrations of the earlier pin. The two
  resulting component lists matched.
: A fresh theory project passed `sync --check` and doctor. Updating a
  second fixture from `7a09e9f` changed only the PIDE AI skill, the
  inventory and the descriptor. Both host skill paths matched the
  bytes from `skills show`.
: The server listed 16 tools. Sledgehammer with the default timeout
  proposed `by simp`. An edit applied the proof and added a second lemma
  with a quantifier, saved as `\<forall>` on disk. With a 1 ms limit on
  waiting for a stable document, a further edit timed out. A read with a
  longer wait showed the change exactly once. The theory reached `ok`
  and the session built. Session statistics included `ml_tasks_running`,
  `ml_workers_active` and JVM measurements.
: One outer 6 GiB systemd scope covered the client, server and prover
  together, with the launcher's own scope disabled for the test.

Not rerun
: Interactive Codex and Claude Code sessions, document generation and the
  Isabelle2025-2 integration fixtures.

## 2026-12-17: AutoCorrode and PIDE AI on Isabelle2026

Candidates
: isabelle-formal-modeling-tooling `70d8142`, this commit's parent.
  New projects use PIDE AI by default. The `ic2-iq` workflow uses the
  same Isabelle release. Migrating a 2025-2 descriptor is explicit.
: AutoCorrode `2d939e5` on the fork's `tooling-2026` branch, based on
  awslabs `02cdb0f`. The two local patches rebased unchanged. A third
  withdraws the I/R endpoint before reporting prover death and reads it
  once when preparing REPL connection details. PIDE AI stays at `0771b11`.

Environment
: Isabelle2026 (`096842708b28`), Git 2.43.0, Python 3.12.3, Codex CLI
  0.178.0 and Claude Code 2.1.352 on Linux. The fixtures used an isolated
  clone and user home, with both components registered together. Each
  build and proof check ran in a memory-limited systemd scope.

Passed
: `make validate` (48 Python tests, shell tests and static checks) and
  `make check-isabelle` (export checks, model runners and templates).
: Fresh setup built ic2 and the I/Q plugin. All 50 ic2 tests passed.
  Before the third patch, `prover_death_mid_check` saw a stale endpoint.
  The I/Q suite passed, including 15 Python tests. I/P ran 26 tests
  with one skip. All 62 I/R tests passed, including the stress cases.
  In a separate theory-loading test, editing an import invalidated its
  dependent, a failed reload cleared both and a correction restored both.
: Fresh theory projects for both workflows passed `sync --check`, doctor
  and batch builds. Over stdio, PIDE AI found `by simp` with Sledgehammer,
  applied edits, recovered after a short wait timed out and returned
  session statistics. In a marked worktree ic2 checked the theory and
  reported zero sorry positions.
: In a separate worktree jEdit ran under Xvfb and blocked an ic2 start.
  Two successive I/Q bridge connections authenticated, listed 38 tools
  without exposing the authentication tool and found the open theory.
: Both host CLIs discovered the expected MCP server at each project root
  and under `formal/`. Claude Code listed it as pending approval. The live
  tool calls above used direct clients. No interactive agent sessions or
  delegated proofs ran.
: Copies of the managed files and formal sources from isabelle-offer-exchange
  (`e362c7c`), opti-rbc-proof (`94a768f`) and simplex-blog (`af62cd7`)
  passed update, sync checks and doctor. Rollback restored each original
  tree byte for byte. A plain update refused both 2025-2 pins before
  migration. OptiRBC built unchanged on 2026.

Project migration
: Isabelle2026 reserves `options`. The unmodified OfferExchange session
  failed at uses of that name in outer syntax. Quoting or renaming those
  identifiers in three theories in the copy let the full session and PDF
  build pass. A 7 GiB trial hit the memory limit. The successful run used
  a 13 GiB scope and two prover threads. The installer leaves the theories
  to the project.
