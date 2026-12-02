---
name: isabelle-ic2-iq
description: Setting up, editing and checking Isabelle theories in an Isabelle2025-2 project — the release's setup steps (Isabelle on PATH, the I/R environment, the ic2 component, the I/Q plugin and token, jEdit), the two workflows (Isabelle/IQ in the jEdit worktree, or a native ic2 server in a dedicated ic2 worktree), the check-locates / REPL-iterates loop, the command timeout, prover-death recovery, diagnostic commands in the I/R REPL, and delegating proof work to the ic2-prover worker. Use with isabelle-proving whenever a task edits or checks a .thy file in such a project.
---

# Editing and checking theories with ic2 and Isabelle/IQ

This skill says how to edit, check and query theories in an Isabelle2025-2
project. How to develop the proofs themselves (closing goals, searching,
stating properties, pitfalls) is in `isabelle-proving`; there, "at the
goal" means in an I/R REPL at the command, as below.

Two workflows exist, and the invoker chooses one; never mix them in one
worktree.

- **Isabelle/IQ in the jEdit worktree**, the checkout where a human has
  jEdit open on the theory. Agents read and edit theory buffers only through
  the I/Q MCP server (`iq`) and iterate in its I/R REPL. Never write a theory
  file on disk there: jEdit owns the buffers and a disk write desynchronizes
  them. The jEdit session is the human's: edit through I/Q only when the
  invoker has given it to you, and never while another agent edits there.
- **ic2 in an ic2 worktree**, a dedicated worktree marked as one when it was
  created. No jEdit owns the files, so theories are edited directly on disk
  and checked through a native ic2 server that the worktree owns. This is the
  workflow for autonomous proof work and for the `ic2-prover` worker.

Plans and instructions must describe theory editing as "Isabelle/IQ in the
jEdit worktree, or ic2 in an ic2 worktree, as chosen by the invoker", not
hard-code one.

## ic2: one server per worktree

Everything goes through the tooling clone's entry point, run from inside the
checkout so it resolves that checkout's descriptor and derives that
worktree's own server name:

```bash
cd <worktree>
"$ISABELLE_TOOLING_ROOT/scripts/ic2.sh" preflight            # a marked ic2 worktree no jEdit owns?
"$ISABELLE_TOOLING_ROOT/scripts/ic2.sh" start --cpus 8       # already running is success
"$ISABELLE_TOOLING_ROOT/scripts/ic2.sh" server status
"$ISABELLE_TOOLING_ROOT/scripts/ic2.sh" check <Session>/<Theory>.thy --command-timeout 15
"$ISABELLE_TOOLING_ROOT/scripts/ic2.sh" wait --interval 15 --timeout 900
"$ISABELLE_TOOLING_ROOT/scripts/ic2.sh" query diagnostics <Session>/<Theory>.thy --json
"$ISABELLE_TOOLING_ROOT/scripts/ic2.sh" query sorry <Session>/<Theory>.thy --json
"$ISABELLE_TOOLING_ROOT/scripts/ic2.sh" repl-create /abs/path/<Theory>.thy:LINE rLINE
"$ISABELLE_TOOLING_ROOT/scripts/ic2.sh" stop
```

- The role of a checkout is recorded in its Git data, never inferred from
  Git's layout. `ic2.sh worktree add <path> -b <branch> [<base>]` creates an
  ic2 worktree and marks it; `ic2.sh worktree mark` marks an existing one.
  `preflight` passes only in a marked worktree that no running jEdit owns,
  and `start` and `check` refuse while a jEdit owns the checkout.
  `launch_jedit.sh` records the jEdit it starts and refuses while the
  checkout's ic2 server runs, so a finished worktree whose server has
  stopped can be opened in jEdit for inspection.
- The server starts from the descriptor's `ic2_base_session` (`HOL`), never
  from the project session: as the logic, project theories would be heap
  nodes with no per-command diagnostics or `sorry` positions after edits.
- `check` returns at submission; poll with `wait`, never with the interactive
  `check attach`. `wait` exits nonzero on `failed`, `idle`, timeout, or a
  detected prover death.
- A check aborts as a whole when one command exceeds `--command-timeout`
  seconds (default 5). This is the "no proof method may run longer than a few
  seconds" rule, enforced server-side; `check status` names the culprit with
  `file:line`. Raise the limit for a check that legitimately needs it rather
  than disabling it.
- Do not re-check after every tactic edit: a check costs a client JVM, one
  more per status poll, and re-execution of everything from the edit to the
  end of the theory, and answers with a verdict, not a goal. `check` locates
  a failure and confirms a finished proof; iterate in between in an I/R REPL
  forked at the failing command. `check status` prints the exact
  `repl-create` command for a located failure; copy it. A watchdog culprit is
  not forkable (it was cancelled mid-evaluation); fix that one from the
  source.
- After a check, inspect both `query diagnostics --json` and `query sorry
  --json`. An `ok` with a remaining `sorry` is not a proof.
- Prover death: `server status` reports `state=failed` with a prover-died
  reason and an in-flight check settles as `failed reason=prover_died` (the
  descriptor's `ic2_max_heap` bounds the prover in a cgroup, so a runaway
  proof is killed rather than the host). Recover with `stop` then `start`.
  `health` shows the server's memory and CPU.
- The ic2 check validates proofs, not the session document. Final validation
  is `isabelle build -D <formal root>` on the host.

## Isabelle/IQ and the I/R REPL

- The `iq` server authenticates by itself, including after jEdit restarts:
  never read or print the I/Q token. A call failing with "I/Q did not accept
  the token" means jEdit was not started with the tooling's
  `scripts/launch_jedit.sh`; tell the human.
- I/Q may be a deferred MCP tool: search the tool registry for `list_files`
  under the `iq` server before concluding it is absent. Do
  not use `ps`, `pgrep`, or `ss` as evidence that jEdit or I/Q is missing; the
  agent shell may run in isolated PID and network namespaces.
- In a shared session, agree who owns a passage before editing it; after an
  edit, wait for PIDE processing and report diagnostics before asking the
  human to continue.
- REPL: `repl_connect` first. `repl_init` can import only theories in the
  daemon's initial heap (`Main` with a `HOL` heap; not `HOL-Library.Word`).
  For project or library theories, open the project theory with `open_file`
  and `view = true`, wait until it is processed with no errors, then
  `repl_init_from_source` at a completed command after the declarations you
  need, and confirm with `repl_state`.
- `repl_init_from_source` positions the REPL *after* the matched command; to
  see the goal a failing `by` faces, match the command before it.
- Initializing from a theorem statement leaves the REPL in `proof (prove)`
  mode, where a bare `have` is illegal (see the Isar pitfalls in
  `isabelle-proving`).
- A failed `repl_step` leaves the state unchanged; do not `repl_back` after
  it. One step may contain several Isar commands, accepted or rejected as a
  unit.
- Avoid literal semicolons inside one `repl_step` payload: the I/R transport
  can misread them as an SML `unclosed string literal`. Use `bind` forms or
  nested `let` instead of `do` blocks with `;`, or split into separate steps.
  The theory file may still use `do` notation.
- `repl_sledgehammer` returns only when every prover has finished or timed
  out; keep its timeout at 5 seconds.
- Other diagnostic commands (`try0`, `find_consts`, `print_facts`, `thm`,
  `term`) go in as REPL steps.  Such a step succeeds and is recorded: back
  it out afterwards (`repl_back`, or the I/R verb `back R` under ic2), or the
  REPL's text carries it into the theory.  `find_theorems` has its own
  calls: I/Q `repl_find_theorems(repl, query, max_results)`, the I/R verb
  `find-theorems R N 'QUERY'` under ic2 (N before the query), or I/Q
  `explore` with `query='find_theorems'` at a document position.
- For a bounded Nitpick experiment, bound both layers: set the REPL step
  timeout with `repl_timeout` and give Nitpick its own shorter
  `nitpick [timeout = N]`.  Nitpick can spend time interrupting or cleaning up
  after its internal limit; a timeout is inconclusive, not evidence for the
  conjecture.
- `fork`'s last REPL argument is a state index (`0` base, `-1` latest), not a
  subgoal number; REPL names must be fresh (`remove` first).
- `write_file` can finish the edited command range while dependent commands
  later in the theory are still processing.  Before reporting the edit as
  clean, wait for whole-document status and then inspect diagnostics and
  `sorry` positions.

## Setup

This release's steps, between `isabelle-setup`'s runtime clone (§1) and its
doctor (§4). The ic2 and I/Q code lives in the tooling clone's `AutoCorrode`
submodule; if `$ISABELLE_TOOLING_ROOT/AutoCorrode/ic2/etc/build.props` is
missing, the submodule is not populated: show
`git -C "$ISABELLE_TOOLING_ROOT" submodule update --init`.

### Locate Isabelle

Order, fixed: `isabelle` on `PATH`, else the executable or installation named
by `ISABELLE_TOOLING_ISABELLE`. Its `isabelle version` must print
Isabelle2025-2. If none is found, **stop**: name the release and its
download page, <https://isabelle.in.tum.de>, and tell the user to unpack it
where they like and put its `bin/` on `PATH` or set
`ISABELLE_TOOLING_ISABELLE`. Do not download or install Isabelle; do not
continue to later steps.

### Build products inside the clone

This writes only inside the tooling clone:

```bash
"$ISABELLE_TOOLING_ROOT/scripts/setup-ir-venv.sh"   # .venv/ for the I/R bridge
```

### The steps that touch the home directory (user runs them)

Show each with what it writes and how to undo it. Run one only when the user
says so.

- **Register the ic2 component and build its JAR.**
  `"$ISABELLE_TOOLING_ROOT/scripts/build-ic2.sh"` runs
  `isabelle components -u $ISABELLE_TOOLING_ROOT/AutoCorrode/ic2`, adding one
  line to `$ISABELLE_HOME_USER/etc/components`, then `isabelle scala_build`,
  which writes the JAR inside the clone. Exactly one ic2 component may be
  registered; if `isabelle components -l` already lists another `ic2`, show
  the pair `isabelle components -x OLD` then `-u NEW`. Undo: `isabelle
  components -x $ISABELLE_TOOLING_ROOT/AutoCorrode/ic2`.
- **Install the I/Q jEdit plugin** (jEdit workflow only; jEdit must be closed):
  `"$ISABELLE_TOOLING_ROOT/scripts/install-iq-plugin.sh"` writes one JAR and a
  stamp under `$ISABELLE_HOME_USER/jedit/jars/`. Undo: delete those two files.
- **Create the I/Q token** at `~/.config/isabelle-iq/auth-token`, mode 600:
  `mkdir -p ~/.config/isabelle-iq && (umask 077; openssl rand -hex 32 >
  ~/.config/isabelle-iq/auth-token)`. The jEdit launcher and the project's
  `iq` server read it; agents never do, and never print it.

### Starting jEdit

For the jEdit workflow, start jEdit through the tooling, never with a plain
`isabelle jedit`:

```bash
"$ISABELLE_TOOLING_ROOT/scripts/launch_jedit.sh" --project <formal root> --session <Name> --venv "$ISABELLE_TOOLING_ROOT/.venv" <Name>/<Name>.thy
```

The launcher passes I/Q the token from `~/.config/isabelle-iq/auth-token` in
`IQ_AUTH_TOKEN` and limits it to the formal root; the project's `iq` server
authenticates with the same file. A jEdit started without the launcher has a
random token, and every I/Q call then fails with "I/Q did not accept the
token".

## Delegating autonomous proof work

When asked to take ownership of a proof job, the coordinator creates the
branch and ic2 worktree with `ic2.sh worktree add` (inside the session's
allowed directories, or asks the human to restart with `--add-dir`), inspects
the jEdit worktree first and
asks which committed state to use if relevant uncommitted changes make the
base ambiguous (never stash, copy, or discard them), and delegates to the
`ic2-prover` worker with an absolute worktree path, the exact proof target,
the edit scope, commit authority, and any check-in boundary. The coordinator
does not edit the delegated worktree while the worker runs, reviews the diff
and validation report on return, verifies the worker stopped its server, and
reports the worktree path, branch, and commit. It never merges, cherry-picks, or removes the worktree or
branch unless asked. Worktrees no longer need a submodule populated: the
tooling and AutoCorrode live in the tooling clone.
