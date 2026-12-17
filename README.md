# Isabelle formal-modeling tooling

Host-side tooling for Isabelle/HOL projects, with a method for those that
build a bit-precise model of an implementation and prove properties about
it, and the same infrastructure for theory projects. Both workflows use
Isabelle2026. PIDE AI is the default and gives an agent a live proof session
over MCP. Choose `ic2-iq` for headless [ic2](AutoCorrode/ic2) workers in
separate worktrees, interactive jEdit with I/Q, and I/R proof REPLs.
The tooling targets Linux hosts only (GNU userland, bash 4 or later, the official Linux Isabelle
distribution).

This is a **tooling clone**: keep it outside every project checkout, at a
path of your choosing. Everything it builds — the I/R Python environment and
the ic2 JAR — stays inside the clone. It writes nothing under `$HOME` on its
own; the persistent steps that do are Isabelle's, jEdit's, and I/Q's
conventions, each shown below with its effect and undo.

```text
AutoCorrode/           pinned submodule (github.com/nano-o/AutoCorrode): ic2, I/Q, I/R
scripts/common.sh      descriptor parser, checkout resolver, shared helpers
scripts/ic2.sh         project entry point: start/stop/name/wait/health, preflight, worktree + `isabelle ic2 ...`
scripts/start-ic2.sh   native `ic2 server start` wrapper (base session, heap bound)
scripts/stop-ic2.sh    native `ic2 server stop` wrapper
scripts/build-ic2.sh   register the ic2 component and build its JAR
bin/isabelle-tooling   command interface: skills list/show, init/sync/update/remove, doctor
scripts/isabelle_tooling.py  its implementation; project_files.py installs and verifies managed files
scripts/new-project.sh the session renderer behind `init`, reading templates/ from the pinned commit
scripts/render-agents.sh  render the two host worker profiles from agents/
extension/             skills, worker profiles, the iq bridge launcher; project/ is what init installs
scripts/doctor.sh      check the whole setup, print remediations, run nothing
scripts/setup-ir-venv.sh      create the I/R Python environment (.venv/)
scripts/install-iq-plugin.sh  build/install/stamp the I/Q jEdit plugin
scripts/launch_jedit.sh        launch host jEdit with I/Q and I/R
tests/                 helper tests behind a mock `isabelle` (make validate)
docs/                  architecture; standing notes on isolation and security
```

## Prerequisites

- **Isabelle2026**, installed by you. Set `ISABELLE_TOOLING_ISABELLE2026`
  to the installation directory or executable. Otherwise the scripts try
  `isabelle` on PATH, then `ISABELLE_TOOLING_ISABELLE`. Use the 2026 binary
  for direct commands too. Download it from <https://isabelle.in.tum.de>.
- Git, Python 3.11 or newer, Make, OpenSSL; ShellCheck when changing the
  scripts; TeX Live only for a project's PDF document build.
- systemd with a user session, for the ic2 prover's memory bound (optional;
  without it ic2 servers start unbounded and `doctor` says so) and for the
  PIDE AI server's memory cap (Isabelle2026; the launcher refuses to start
  without it unless the cap is switched off).

## Setting up the tooling clone

```bash
git clone --recurse-submodules https://github.com/<you>/isabelle-formal-modeling-tooling
cd isabelle-formal-modeling-tooling
export ISABELLE_TOOLING_ROOT="$PWD"
export ISABELLE_TOOLING_ISABELLE2026=/path/to/Isabelle2026
scripts/setup-pide-ai.sh       # default workflow, with jEdit closed
```

For `ic2-iq`, run the following from the clone. Both workflows can be
installed in the same Isabelle2026 home. A project uses one at a time.

```bash
scripts/setup-ir-venv.sh        # .venv/ inside the clone
scripts/build-ic2.sh            # see below; the one ic2 step under $HOME
scripts/install-iq-plugin.sh    # for the jEdit workflow only; jEdit must be closed
```

`build-ic2.sh` runs `isabelle components -u <clone>/AutoCorrode/ic2`, which
adds one line to `$ISABELLE_HOME_USER/etc/components` (Isabelle discovers
components only through that file), then builds `AutoCorrode/ic2/lib/ic2.jar`
inside the clone. Register exactly one ic2 component, from this clone; two
registrations make Isabelle load whichever comes first, and `doctor` fails on
it. Undo with `isabelle components -x <clone>/AutoCorrode/ic2`. When the clone
moves, unregister the old path and register the new one.

`install-iq-plugin.sh` places one JAR and a provenance stamp under
`$ISABELLE_HOME_USER/jedit/jars/`, where jEdit requires plugins to be. The
I/Q token lives at `~/.config/isabelle-iq/auth-token` (mode 600), the bridge's
own convention:

```bash
mkdir -p ~/.config/isabelle-iq && (umask 077; openssl rand -hex 32 > ~/.config/isabelle-iq/auth-token)
```

I/Q takes its token from `IQ_AUTH_TOKEN`, which `scripts/launch_jedit.sh`
sets from that file (see "The jEdit workflow"); without it, I/Q makes up a
random token. The project's `iq` server, `extension/bin/iq-bridge.sh`,
authenticates every connection with the same file (`IQ_TOKEN_FILE` overrides
the path for the launcher, the bridge and doctor alike), so agents never read
the token and need no permission for it. When the two disagree, every I/Q
call fails with "I/Q did not accept the token".

## PIDE AI setup

Setup fetches the pinned PIDE AI commit into `.pide-ai/` inside the tooling
clone, registers it in the Isabelle2026 user home, and compiles the component.
It also registers and compiles the pin's `Tool_Extensions`, an optional
upstream component that the pin's own component list leaves out, which adds
the `sledgehammer` and `build_document` tools. `sledgehammer` leaves files
unchanged; `build_document` writes a session's LaTeX sources and PDF into
`output/` under the project root by default, which a project that uses it
should git-ignore. It needs a session whose ROOT sets `document = pdf` and
lists `document_files`; the scaffolded session sets `document = false`. The setup command prints the
corresponding `components -x` commands for unregistering both. Run setup
again after a tooling update changes the pin or what setup installs, after
moving the tooling clone, or when using a different Isabelle user home. Setup
replaces the registrations of an earlier pin, core and `Tool_Extensions` in
one `components -x` call, since each call first compiles what is registered.
Before it changes any registration, it refuses every other PIDE AI component
that Isabelle2026 loads, including a hand-registered `Tool_Extensions` listed
before the pinned one, whose duplicate tools would stop the server.

Setup also sets `pide_ai_unicode_symbols_disk = false` in the Isabelle2026
user preferences, `$ISABELLE_HOME_USER/etc/preferences`, keeping the other
lines; delete that line to undo it. The option makes PIDE AI save Isabelle
symbols as ASCII escapes, which the batch build reads. The launcher passes it
with `-o` as well, but PIDE AI gives `-o` options only to the session that
the server starts itself: a session that an agent starts with the
`start_session` tool begins from the option defaults and the user
preferences, and without the preference it saves Unicode glyphs. The launcher
and doctor therefore check the preference. A running Isabelle2026 jEdit
rewrites the preferences from its own copy when it exits, which drops a line
added meanwhile: run setup while no such jEdit runs (setup warns otherwise),
and start jEdit afterwards. The option is PIDE AI's own, so jEdit is not
otherwise affected, and it applies to every PIDE AI server of that user home.

## Choose or change a workflow

New projects use `pide-ai` unless you pass `--workflow ic2-iq` to `init`.
A missing `isabelle_workflow` in an existing Isabelle2026 descriptor also
means PIDE AI. A plain `update REV` preserves that choice. To switch, stop
the project's server, close its editor, and run one of these commands in
the project after setting up the chosen workflow.

```bash
"$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling" update stable --workflow ic2-iq
"$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling" update stable --workflow pide-ai
```

Review the managed files and descriptor, run `doctor` and restart the host.
In PIDE AI projects `ic2.sh` allows only `name`, `server status`, `stop`
and `worktree unmark` to finish winding down the old workflow.

### Moving from Isabelle2025-2

An old project can stay on its original tooling commit in a separate clone.
Before replacing an older AutoCorrode checkout, stop its servers and remove
its ic2 registration with the **old** executable and `components -x`, or
keep that registration pointed at the old clone. The new ic2 sources are
incompatible with Isabelle2025-2. Keep the two releases' JARs separate.

Build a copy of the project with Isabelle2026 and resolve proof changes
before updating it. A plain update to this revision refuses a 2025-2
descriptor. To keep ic2 and I/Q, use the following command. Choose
`--workflow pide-ai` for the default workflow.

```bash
"$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling" update stable --isabelle-version Isabelle2026 --workflow ic2-iq
```

Review project-owned instructions and rebuild the session. To roll back,
run `update PREVIOUS_REV --isabelle-version Isabelle2025-2` with the new
CLI. It drops the workflow key for that older revision. Restore proof edits
from Git and use the matching historical runtime and component registration.

## The PIDE AI server

The managed `isabelle-pide-mcp` server runs over stdio. It loads the project's
session requirements, keeps project theories editable, and writes escaped
Isabelle symbols to disk. Codex and Claude Code must inherit the exported
variables. PIDE AI has a separate document session from jEdit. Coordinate
file ownership when using both. Use the Isabelle2026 executable with
`build -D <formal-root>` for final verification. Without the registered
`Tool_Extensions`, the launcher warns on standard error and starts the server
with the core tools only, and doctor fails until setup is rerun. The launcher
refuses to start when Isabelle2026 loads a PIDE AI component from outside the
pin, or when the pinned `Tool_Extensions` lack their JAR.

The launcher never passes `pide_mcp -p PORT`, so the server serves no TCP
port: PIDE AI's TCP port has no authentication, and any local user could
drive the server and edit the project through it. This leaves out PIDE AI's
command-based protocol and its `pide_ai_cli` client.

The launcher, `extension/bin/pide-ai.sh`, caps the server's memory. It runs
the server in a transient systemd user scope, `pide-ai-<checkout>-<pid>.scope`,
with `MemoryMax` set to the cap and `MemorySwapMax=0`; the scope holds the
server's JVM and the Poly/ML prover of every session it starts. The cap is
`ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY` if set, else the descriptor's
`pide_ai_max_memory`, else 8G; a size such as `12G` or `12288M`, or `none` to
start without a cap. Poly/ML sizes its heap from the machine's memory rather
than the cgroup's, so the launcher also limits every prover's heap to the cap
minus the JVM's `-Xmx` (4G) and 1G (`--maxheap`, through the `ML_OPTIONS`
settings). A runaway proof then fails in its own session with "Run out of
store", or that session's prover exits, while the server and its other
sessions continue. Only several large sessions together reach the cap; the
kernel then kills one process and systemd stops the whole server
(`OOMPolicy=stop`), since a prover outlives its JVM while it is still busy.
`journalctl --user -u 'pide-ai-*'` shows `oom-kill` then. A scope keeps the
host's stdio, the server's pid and its exit status. When the scope cannot be
created, for want of `systemd-run` or a user D-Bus (`XDG_RUNTIME_DIR` or
`DBUS_SESSION_BUS_ADDRESS`, which the Codex block forwards), the launcher
refuses to start and says why. On macOS, which has no cgroups, it starts with
the per-prover heap limit only and warns; that path is untested.

Measured on a theory project, a server with its own session and a second
session that had loaded a 1650-line theory peaked at 5.1 GiB under the
default 8G cap: 3.9 GiB for the JVM, whose garbage collector keeps most of its
`-Xmx` committed, and 0.3 and 0.9 GiB for the two provers. A project that runs
several large sessions at once should raise `pide_ai_max_memory`.

## Quick start: a new project

With the tooling clone set up (above), `ISABELLE_TOOLING_ROOT` naming it in
the shell the agent host starts from, and the clone checked out at `stable`,
the validated commit, run this in the project before starting a host session
there:

```bash
"$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling" init --session MyProject   # --formal-rel formal --source-rel . by default
git add -A -- PATHS...                                                    # the paths init printed; it never stages or commits
git commit -m "Add the Isabelle tooling"
```

For a theory project, one with no implementation to model, such as a
protocol specification or mathematics, add `--kind theory` to `init` (see
"Project kinds" below).

`init` writes the descriptor `isabelle-tooling.conf` pinned at `stable`, an
empty session under `formal/`, and the project files: the skills of the
project's kind under `.agents/skills/` (Claude Code sees them through
`.claude/skills/`), a block in the root `AGENTS.md`, and the selected MCP
server in `.mcp.json` and `.codex/config.toml`. The default server is
`isabelle-pide-mcp`. The ic2 workflow installs `iq` and the `ic2-prover`
worker profiles for Claude Code and Codex.

Trust the project in Codex CLI or approve its MCP server in Claude Code,
then start a session and ask the agent to finish the setup:
the `isabelle-setup` skill walks through what is left and runs `isabelle-tooling
doctor`. The steps only you can do are the ones under "Setting up the tooling
clone" that write under your home directory, and removing an installed
Isabelle plugin, a user-level `iq` server or `ic2-prover` profile, which
doctor names with the command to run.

Later:

- `isabelle-tooling sync --check` compares the project files with the pinned
  commit, read-only; `sync` reinstalls exactly that commit's files and
  refuses to overwrite a managed file someone edited.
- `isabelle-tooling update REV` (a commit, or `stable`) is the only command
  that moves the pin. The runtime clone must be at the pin: one clone serves
  every project pinned to its commit, and doctor fails for a project on
  another.
- `isabelle-tooling remove` takes the project files and descriptor out,
  leaving the session and the instruction files.
- `isabelle-tooling skills list` and `skills show NAME` print the skills of
  the project's pin (outside a project, of `stable`) from Git, never from a
  working tree, and need no prover.
- To develop the skills, work in a separate worktree of this repository and
  run `isabelle-tooling sync --link --source <worktree>` in a project: the
  installed skills become symlinks into it until `sync` restores the copies.
  Link mode is never committed, and doctor fails on it without
  `--allow-dirty`.

A project whose descriptor predates project files adopts them with
`isabelle-tooling update REV`, which refuses if any file it would install is
already there. The contracts behind all of this are in
[docs/delivery-contracts.md](docs/delivery-contracts.md).

## Project kinds

A project is one of two kinds, recorded in its descriptor:

- `code`, the default, models an implementation. It gets every skill of its
  workflow, a session whose entry theory imports `HOL-Library.Word`, and a
  conventions block in `formal/AGENTS.md` for the code-level model.
- `theory`, from `init --kind theory`, is for Isabelle theories with no
  implementation to model. It gets only the setup, proving and workflow
  skills (`isabelle-setup`, `isabelle-proving`, and `isabelle-ic2-iq` or
  `isabelle-pide-ai`), the same worker
  profiles and MCP server as a code project, a blank session that
  imports `Main` (its `ROOT` still makes `HOL-Library` importable), and a
  `formal/AGENTS.md` without conventions. The project supplies its own
  method. The descriptor says `model_kind=theory`.

`sync`, `update` and doctor recompute the expected files from the kind on
every run. A tooling clone older than project kinds refuses a theory
project's descriptor: every command, doctor included, stops with `unknown
key: model_kind` and changes nothing. The clone must be checked out at the
project's pin. For the same reason `update` refuses to move a theory
project to a revision from before kinds.

**Changing a project's kind** is a migration, not just a key edit: `init`
renders `formal/AGENTS.md`, `ROOT` and the entry theory once, and they keep
the old kind's text. From code to theory:

1. Set `model_kind=theory` in `isabelle-tooling.conf`. If `source_rel`
   names an implementation directory that will go away, set it to `.`.
2. Edit the project-owned files by hand, with the theory templates in
   `templates/theory/` as the reference: in `formal/AGENTS.md`, remove the
   "Conventions" section and the mentions of the code-level model and
   differential testing, and keep "Notes specific to this project" and any
   other project text; in `formal/README.md`, reword the sentence saying
   that `AGENTS.md` carries the modelling conventions; in the entry theory,
   remove the `text` block asking for one theory per source module and the
   `HOL-Library.Word` import unless a theory still needs it; in `ROOT`,
   reword the description and keep `sessions "HOL-Library"`.
3. Run `isabelle-tooling sync`. It removes the three code-only skills and
   their Claude aliases, and refuses if one of them was edited.
4. Check that doctor passes and `isabelle build -D formal` succeeds, then
   stage the edits and the removals and commit.

From theory to code: remove `model_kind` (or set it to `code`) and run
`sync`, which adds the three skills. Check that `ROOT` still lists
`sessions "HOL-Library"`, since the code-level model imports
`HOL-Library.Word`, and review the `ROOT` description and
`formal/README.md`, which the theory template words for theories. The
`isabelle-modeling` skill creates the conventions block in
`formal/AGENTS.md` at its interview. Until the `sync`, in either direction,
doctor reports the mismatch through `sync --check`.

A project where `init` ran without `--kind` and nothing it wrote is
committed yet can instead start over as a theory project. Stage, without
committing, the descriptor, `.isabelle-tooling/`, the session files, the
root `AGENTS.md` and `CLAUDE.md`, `.agents/`, `.claude/agents/`,
`.claude/skills/`, `.codex/` and `.mcp.json`; run `isabelle-tooling
remove`; delete the files `init` rendered under the formal directory from
the index (`git rm --cached`) and from disk; stage what `remove` printed;
then run `init --kind theory`. Deleting the untracked paths by hand instead
would lose what the project added since, such as its own text in the root
`AGENTS.md` or Claude Code's `.claude/settings.local.json`; `remove` deletes
only what its inventory records.

## The extension directory

The manifests in `extension/project/` select the project files.
`manifest-pide-ai.json` installs `isabelle-pide-ai` and
`manifest.json` installs `isabelle-ic2-iq`. Both include `isabelle-setup`
and `isabelle-proving`. Code projects also receive `isabelle-modeling`,
`isabelle-differential` and `isabelle-assurance`.

The ic2 workflow includes the
worker profiles `agents/ic2-prover.md` (Claude Code) and
`agents/ic2_prover.toml` (Codex CLI), both rendered from
`agents/ic2-prover.instructions.md` by `scripts/render-agents.sh` (`make
validate` fails when either is stale); `bin/iq-bridge.sh`, the `iq` server's
launcher; and `project/`, the manifest and the templates of the managed
entries and blocks.

The two `iq` declarations differ on purpose. Claude Code expands
`${ISABELLE_TOOLING_ROOT}` in a `.mcp.json` `command`; Codex CLI expands no
variable in a stdio `command` and passes a server only the variables its
`env_vars` names, so its block runs the launcher through `bash -c` and
forwards `ISABELLE_TOOLING_ROOT` and the token variables.
`tests/extension_manifest_test.py` holds both shapes in place.

Until extension v0.7.1 the tooling was also delivered as a Claude Code and
Codex CLI plugin, from a `release` branch with its own marketplaces and a
release script. That route was removed after the project files replaced it;
the `v0.x` tags keep it, and it can be restored from Git. Doctor still fails
while either host has an Isabelle plugin or its marketplace installed, since
it would duplicate the project's files.

## Binding a project: the descriptor

A project checkout carries one committed file at its root,
`isabelle-tooling.conf`. It is data in a small `key=value` format — UTF-8, one
key per line with LF line endings, full-line `#` comments, the value is
everything after the first `=` — never sourced or passed to `eval`. The
parser rejects duplicate keys, unknown keys, missing required keys, an
unsupported `format_version`, a `model_kind` other than `code` or `theory`,
absolute path values, any `..` component, and a carriage return or NUL byte
anywhere, so a descriptor saved with CRLF line endings is refused.

```ini
format_version=1
source_rel=.              # where the code under study lives, relative to the checkout root
formal_rel=formal         # where ROOT/ROOTS and the theories live
tooling_revision=<40-hex> # the pin: the tooling commit whose project files are installed
build_session=MyProject
session_dir=MyProject     # relative to formal_rel
ic2_base_session=HOL      # the logic ic2 starts from: never the project session
ic2_max_heap=12G          # prover memory bound; optional
isabelle_version=Isabelle2026
isabelle_workflow=pide-ai # or ic2-iq
pide_ai_max_memory=12G    # Isabelle2026: PIDE AI server memory cap; optional, 8G by default
model_kind=theory         # optional: a theory project; absent means code
```

`source_rel` and `formal_rel` are independent, so an in-tree layout (`.` and
`formal`) and an assurance repository that holds the theories and references
the code (`X` and `.`) are the same mechanism. A theory project has no code
under study, and its `source_rel` is the checkout, `.`. `init` writes
`model_kind` only for a theory project, because tooling revisions from
before kinds refuse the key; an explicit `model_kind=code` is accepted but
ties the project to revisions with kinds. `ic2_base_session` is
deliberately not the project session: when the project session is the
server's logic, its theories are heap nodes and ic2 cannot expose their
per-command diagnostics or `sorry` positions after edits. Optional keys
`export_name`, `model_dispatch`, and `audit_collection` configure the model
runner and the export check (below). `tooling_revision` is optional in the
format, but project files need it: `init` writes it and `update` is the only
command that changes it, touching only that line.

Every entry point resolves the project the same way: `--project-root DIR`
reads the descriptor there; otherwise the nearest ancestor of the current
directory that contains the descriptor wins, so the scripts work from any
directory inside a checkout, including a fresh Git worktree, which carries
the descriptor like every other checkout. No descriptor on the path is an
error that names the flag.

## The ic2 workflow

Each checkout gets its own server, named
`ic2-<checkout basename>-<8 hex of sha256(checkout path)>` with its socket
and log under `$ISABELLE_HOME_USER/ic2/`. Servers share the host's read-only
base heap; nothing is built per worktree. From anywhere inside the checkout:

```bash
ic2.sh worktree add ../proof-1 -b proof-1    # a new linked worktree, marked as an ic2 worktree
ic2.sh preflight                             # ok only in a marked ic2 worktree no jEdit owns
ic2.sh start --cpus 8                        # idempotent: already running is success
ic2.sh server status                         # without -n, `isabelle ic2 server status` lists every server
ic2.sh check MyProject/Theory.thy --command-timeout 15
ic2.sh wait --timeout 900                    # poll to ok / failed / idle; never use `check attach`
ic2.sh query diagnostics MyProject/Theory.thy --json
ic2.sh query sorry MyProject/Theory.thy --json
ic2.sh repl-create /abs/path/MyProject/Theory.thy:87 r87
ic2.sh health                                # RSS and CPU of the server's process tree
ic2.sh stop
```

`check` takes paths relative to the formal root; `repl-create` takes an
absolute path, and `check status` prints the exact command for a located
failure. `start` passes `-o document_variants=` so the headless server never
tries to typeset, and, where `systemd-run --user` works, wraps the Poly/ML
process in a transient scope with `MemoryMax` set from `ic2_max_heap` (or
`--max-heap`). That is a resource limit, not a security boundary; when the
prover exceeds it the kernel kills it, the daemon reports `state=failed
reason=prover process terminated (rc=137)`, the in-flight check settles as
`failed reason=prover_died`, and check, query, and REPL requests are refused
until `stop` and `start`. The wrapper's own liveness check — a Poly/ML
descendant of the server pid — is a fallback that is inconclusive from a
shell in a private PID namespace and says nothing then.

ic2 workers edit theories on disk, so they work only in an ic2 worktree,
never beside the human's jEdit. The role is recorded in the checkout's
per-worktree Git data, never inferred from Git's layout, which in a `.bare`
repository makes every checkout a linked worktree: `worktree add` marks the
worktree it creates, `worktree mark` marks an existing one, and `worktree
unmark` removes the mark. `preflight` passes only in a marked checkout that
no running jEdit owns; `start` and `check FILE...` refuse while a jEdit owns
the checkout.

Final validation of a session, including its document, stays the host command
`isabelle build -D <formal root>`.

## The jEdit workflow

```bash
scripts/launch_jedit.sh --project <formal root> --session MyProject --venv <clone>/.venv MyProject/Theory.thy
```

The launcher accepts `--read-root DIR` for directories I/Q may read outside
the project. It refuses while the checkout's ic2 server runs, and records the
jEdit it starts in the checkout's Git data, so ic2 refuses that checkout until
the jEdit exits. To inspect a finished ic2 worktree, launch jEdit there once
its server has stopped. A plain `isabelle jedit` records nothing. Agents
reach the live PIDE document through the I/Q MCP bridge,
`AutoCorrode/iq/iq_bridge.py`, launched from this clone.

## Differential testing: the model runner and the export check

Differential testing is a method the `isabelle-differential` skill teaches,
not a framework; the corpus, the validator, the mutation policy, and the
implementation adapter are project code. Two pieces are the same for every
project and live here. They need an exported Isabelle program and an audit
collection, not an implementation, so they work in either kind; only the
skill, which compares against an implementation, is for code projects.

`scripts/model-runner.sh` evaluates the exported code-level model over
records. It builds the session, exports the code named by the descriptor's
`export_name`, loads it into `isabelle ML_process` together with the
project's `model_dispatch` file and `model-runner/runner.ML`, and keeps
input and output rows aligned. Records are opaque: each non-comment line goes
to the project's `Model_Dispatch.dispatch : string -> string`, whose result
is appended after a tab; `Model_Dispatch.Reject` marks a malformed record.
The dispatch file is trusted semantic code that converts and routes but never
decides (see the skill).

```bash
"$ISABELLE_TOOLING_ROOT/scripts/model-runner.sh" batch corpus.tsv model.tsv
"$ISABELLE_TOOLING_ROOT/scripts/model-runner.sh" resident   # answers stdin line by line
```

Batch mode installs the output atomically and aborts on a rejected record or
a dispatch failure. Resident mode prints `#ready`, then one answer per input
line: the echoed record with its suffix, `#reject<TAB>LINE<TAB>MESSAGE`,
`#error<TAB>LINE<TAB>MESSAGE`, or `#` for a blank line. Everything before
`#ready` is loader output the client discards.

`scripts/export-check.sh` checks that the executable model is the proved one.
It audits every code equation of every constant in the exported program and
every fact of the descriptor's `audit_collection` (default `export_audit`, a
`named_theorems` the theories add their refinement theorems to): no oracle
may appear in a derivation (`sorry` is the `skip_proof` oracle), and no axiom
declared by a project theory unless it is a definition, a typedef, or HOL's
contentless `type`-class arity; axioms of the distribution and imported
libraries are the trusted baseline. It also scans project sources for
`code_printing`, `code_module`, and `code_reserved` declarations touching a
symbol of the exported program, accepted only through `--allow SYMBOL`.

```bash
"$ISABELLE_TOOLING_ROOT/scripts/export-check.sh"            # from inside the checkout
"$ISABELLE_TOOLING_ROOT/scripts/export-check.sh" --verbose  # list every audited theorem
```

The audit runs inside the session heap, so the check builds with
`isabelle build -b`; the first run rebuilds the session once even after a
plain build passed. Heaps record theorem names and oracles but not full proof
terms, so an axiom used from ML without ever being stored as a named fact is
invisible; the check cannot vouch for the code generator, Poly/ML, or the
dispatch ML either. `tests/fixtures/export-check/` holds a clean fixture and
three that must fail: a `code_printing` override, a code equation proved by
a declared `oracle`, and a code equation resting on an `axiomatization` in an
imported theory.

## Doctor

```bash
"$ISABELLE_TOOLING_ROOT/bin/isabelle-tooling" doctor [--project-root DIR] [--allow-dirty]
```

Checks, in order: the descriptor, the project's kind and its roots; that `ISABELLE_TOOLING_ROOT`
names this clone; Isabelle and its version; the AutoCorrode submodule
against the recorded gitlink; a clean tooling clone and submodule (modified
scripts execute while `HEAD` still matches, so a dirty clone fails unless
`--allow-dirty`, which passes and marks the report); the project files
against the pin and the clone against the pin (`sync --check`; link mode is
a note only with `--allow-dirty`); the host configuration of both hosts, read
from `CLAUDE_CONFIG_DIR` and `CODEX_HOME` when set, where an Isabelle plugin
or its marketplace, a user-level `iq` MCP server or a user-level
`ic2-prover` profile fails; exactly one ic2 component, registered from this
clone, with its JAR built; systemd user scopes; the I/Q plugin stamp and
token; and the I/R environment against the lock file. For a PIDE AI
project, doctor checks the PIDE AI component, its `Tool_Extensions` and their
JARs instead of the AutoCorrode submodule, the ic2 component, systemd user scopes, the I/Q plugin
and token, and the I/R environment, and then the preference that makes
sessions started with `start_session` save ASCII escapes, a
`pide_ai_tools_include` or `pide_ai_tools_exclude` preference that leaves
tools out (a note), the server's memory
cap as the launcher would apply it, and the project's theory sources for raw
Isabelle symbol glyphs, which the batch build rejects (`isabelle symbols FILE`
rewrites them as escapes). Doctor prints remediation commands without running
them or writing files.

## Validation

```bash
make validate         # bash -n, ShellCheck, the tests behind a mock isabelle, the project-file tests
make check-isabelle   # export-check fixtures and the model runner, against a real Isabelle
```

Host fixtures (a fresh session driving the setup skill, a doctor run, an
`isabelle build`) are run non-interactively in a checkout that has the
project files: `claude -p ...`, and `codex exec -C <checkout> ...` once the
checkout is trusted.
Under Codex, pass `-c model_reasoning_effort=medium` for these runs; the
user's default of `xhigh` turns a two-minute fixture into a ten-minute one and
adds nothing to a smoke check. Run them in the background with a timeout.

The Phase 4 host fixture, `tests/host/phase4-fixture.sh claude|codex WORKDIR`,
copies the C project in `tests/fixtures/host/fee/` into a fresh checkout,
installs the project files with `isabelle-tooling init`, and drives one host
through two turns: setup and the conventions interview, then
the user's answers and the whole method (model, differential test, one
proved property, assurance section). `tests/host/phase4-check.sh PROJECT`
then runs the mechanical acceptance (doctor, settled conventions, clean
build, export check, `run.sh`, the named property); the side-by-side review
of the theory against `src/fee.c` is a reader's job, by section 4 of the
`isabelle-modeling` skill. Run the fixture separately for each host, with
distinct `--session` names if both run at once, so their heaps do not
collide.

See [docs/architecture.md](docs/architecture.md) for the process layout, and
the standing notes [docs/security.md](docs/security.md) and
[docs/jai-agent-isolation.md](docs/jai-agent-isolation.md), which describe the
isolation design that this native workflow deliberately defers.

## License

Copyright 2026 Stellar Development Foundation. This repository is licensed
under the [Apache License, Version 2.0](LICENSE); see [NOTICE](NOTICE).
The AutoCorrode submodule is a separate project under its own license
(MIT; see `AutoCorrode/LICENSE`).
