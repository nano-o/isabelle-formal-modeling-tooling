---
name: isabelle-proving
description: Developing Isabelle proofs and specifications with this tooling, in either Isabelle release — proof discipline, closing goals with try0 and sledgehammer, searching with find_theorems and find_consts, testing a property with quickcheck and nitpick before proving it, abstract definitions and structured statements, sorry scaffolding, and the Isar pitfalls that cost agents hours. Use whenever a task touches a .thy file, a proof, a sorry, or an Isabelle error, together with the project's workflow skill (isabelle-ic2-iq or isabelle-pide-ai).
---

# Proving with Isabelle

These rules hold in every workflow. How to edit and check a theory, and how
to run a command against a goal and read what it prints, is in the
project's workflow skill: `isabelle-ic2-iq` (ic2 or Isabelle/IQ, in an
Isabelle2025-2 project) or `isabelle-pide-ai` (Isabelle2026). "At the goal"
below means in that way: in an I/R REPL at the command, or through the PIDE
AI tools.

## Proof discipline

- English explanations and proof sketches are optional, not required per
  declaration. Use clear names. Add prose when it records intent, modeling
  decisions, assumptions, or correspondence with an external source that
  the formal text alone does not convey. Preserve the source references and
  explanations of nonliteral correspondence required by `isabelle-modeling`
  for code-level models.
- No proof method with complex facts or arguments you have guessed before
  trying sledgehammer: `by (metis <hand-picked>)`, `by (rule foo [OF bar, of
  ...])`, `by (simp add: <unconfirmed lemmas>)`. Run `try0`, then
  sledgehammer, at the goal (see "Closing goals"), and write what they
  found. Plain `simp`, `auto`, `linarith`, `eval` without guessed arguments
  may be tried directly.
- A fact just proved in the current development, or located explicitly with
  `find_theorems`, is confirmed rather than guessed.  Apply a syntactically
  matching fact directly; do not run sledgehammer as a ritual when fact
  selection is already settled.
- If a claim resists proof, sledgehammer it rather than guessing further;
  isolate an intermediate `have` and hammer that.
- A method running over about 3 seconds is a failure: remove it.
- Theory files hold Isabelle symbols as ASCII escapes (`\<open>...\<close>`,
  `\<Rightarrow>`); a raw Unicode glyph in a file is a malformed command to
  the batch build. When reporting to the user, render escapes as Unicode
  mathematics where practical, and show raw markup only when discussing
  source spelling or giving a snippet to paste.
- Use `text ‹...›` blocks, not `(* ... *)`, for notes; in text, refer to terms
  with `@{term "..."}` and to facts with `@{thm [source] "..."}`; bare math
  symbols or underscored names outside antiquotations break the document.
  A text block before a declaration cannot use `@{const f}` for the constant
  it is about because `f` does not exist yet; use `@{text f}` there, and use
  `@{const f}` only after the declaration.
- Fix Isabelle warnings that take a one-line change; leave the rest.
- Before finishing: remove every `sorry`, `oops` and diagnostic command you
  added, `isabelle build` the session, and check that any accompanying prose
  is still accurate.

## Closing goals

- When the obvious method fails, run `try0` before sledgehammer.  It tries a
  fixed list of methods (`simp`, `auto`, `blast`, `presburger`, `linarith`,
  `metis`, ...) and prints `Try this:` with the fastest that worked.  It
  selects no facts, so pass the ones you suspect: `using foo try0 simp: f_def
  intro: bar_I`.  With `double n = n + n`, bare `try0` on `even (double n)`
  finds nothing and `try0 simp: double_def` finds `by (auto simp:
  double_def)`.  If it fails, sledgehammer, whose fact selection beats a
  hand search.  Run one sledgehammer at a time, with the short timeout the
  workflow skill gives.
- Shape the goal before sledgehammer: one equation or inequality over a few
  terms. Unfold with `simp only: c_def Let_def`, split cases, and hammer the
  leaves; a goal still containing the characterized constant or an `if`/`let`
  tree will time out.
- Choose among the proofs found for speed and robustness, not readability:
  readers follow the specifications and the main theorem statements, not
  the proofs.  A one-line `metis` or `smt` proof is fine.  Take the fastest
  suggestion and skip any reported as slow or timing out.
- A suggestion is relative to the chained facts; keep them in scope (`using`)
  when copying it into the theory. If the found proof uses a library lemma
  that already states the whole step, use it directly.
- Diagnostic commands (`try0`, `sledgehammer`, `find_theorems`,
  `find_consts`, `print_facts`, `thm`, `term`) only print.  Remove each one
  once you have read its output, so that none reaches the finished theory.

## Searching

- `find_theorems` searches the facts of its context, including those that
  commands such as `datatype` and `inductive` generate, which grep cannot
  find.  Criteria combine: a term pattern (the default), `name: foo`,
  `simp: "pattern"`, `intro`, `elim` and `dest` (rules for the current
  goal), `solves` (facts that close it), each negatable (`-name: foo`);
  `find_theorems (10) ...` limits the output.  A pattern's variables must
  be schematic or wildcards: `"rev (rev ?xs) = ?xs"` and `"rev (_ @ _)"`
  match, while `"rev (rev xs) = xs"` names a free variable and finds
  nothing, also inside a proof that fixes `xs`.
- `find_consts` criteria: a type pattern matched as a subterm (the default),
  `strict:` for the whole type, `name: foo`.  Type variables instantiate,
  except inside a proof whose statement fixes them: there `'a` is the goal's
  type and matches no polymorphic constant, so write `_` or a type variable
  the goal does not use (`find_consts "_ list => _ list => _ list"`).
- These commands and sledgehammer see only theories imported into the
  context.  For material in a theory that is not imported, grep the
  sources (the installation's `src/HOL`, an AFP checkout) rather than
  importing a large dependency just to look; import it once the development
  uses it.
- Attributes: `[simp]` only on rules that rewrite toward a simpler normal
  form, never on a rule together with its converse or with rules that undo
  it; a looping simp set shows up as a command that never finishes.
  `[intro]` for rules concluding a predicate, `[elim]` for case analysis on
  it, `[dest]` for its consequences, and only when the classical reasoner
  should use them every time; otherwise pass them (`auto intro: foo_I`).

## Stating and proving a property

- State a property over the model's definitions (in a code-level model,
  over the code-level definitions or a characterization already proved
  equal to them, `isabelle-modeling`). For principal specifications and
  results, include enough prose to review their correspondence with the
  intended claims.
- Before proof effort on a new user-facing property, run `quickcheck` and a
  bounded `nitpick` at its statement.  A counterexample means the property
  or its precondition is wrong, or a definition is.  In a code-level model,
  where the source is the fixed reference, fix the statement, never the
  model.  Elsewhere, investigate both, and change definitions only within
  the task's scope.  Do not repeat both tools mechanically for every routine
  supporting lemma.
  Quickcheck is usually cheap; Nitpick is most useful on structurally small
  finite problems.  Merely having 64- or 128-bit word types does not make its
  search tractable, and refinement statements over unbounded integers are
  often poor Nitpick targets.  Give Nitpick its own `nitpick [timeout = N]`,
  shorter than any limit the workflow puts on the command, since Nitpick can
  spend time cleaning up after its own.  A timeout is inconclusive, not
  evidence for the conjecture: report it and continue with proof
  development.
- Prove a property of a code-level definition, or a basic rule of any
  definition, on the simplest equal form: unfold the definition with `simp
  only: f_def Let_def`, split on the branches, and discharge the leaves with
  `sledgehammer`.  In a code-level model, split on the result type too, and
  a word-level goal usually needs the no-wrap fact (`uint`/`sint` bounds and
  `unat`/`uint` arithmetic lemmas) stated as a `have` first.
- Every locale with assumptions, its own or inherited, has a model: a lemma
  next to the locale proving that concrete parameters satisfy them, such as
  `lemma child_model: "child 7 3" by unfold_locales simp_all`.  A locale
  whose assumptions contradict each other makes every theorem in it
  provable, and neither `quickcheck` nor `nitpick` can notice, because a
  counterexample must satisfy the assumptions.  A small finite instance is
  enough, and a model of a locale is a model of every locale it extends.
  Prefer this lemma about the locale's predicate to a global
  `interpretation`, which also copies the locale's later theorems into the
  theory.  While developing, `nitpick [falsify = false]` on the assumptions
  finds a model or reports that there is none.  A locale still without a
  model is unfinished work: say so in the report.
- A finished property has no `sorry`, no `oracle`, no `axiomatization` under
  it, and the session builds without `quick_and_dirty`.  The workflow skill
  says how to list the `sorry`s that remain, and the export check confirms
  it where the project exports a model.  A property stated in a locale is
  finished only once that locale has its model lemma.

## Abstract definitions and statements

For a specification or a theory project; a code-level model follows
`isabelle-modeling` instead.

- Search before defining: a general concept or lemma is probably in HOL,
  HOL-Library or the AFP already.  Use `find_consts` and `find_theorems`,
  grep, and Find Facts (`https://search.isabelle.in.tum.de`) for the AFP.  A
  library constant brings its lemmas; a private copy brings none.  When a
  large development hinges on whether something exists, ask the user.
- Work in layers: definitions and statements first, every proof a `sorry`,
  and the statements reviewed against the intended claims (and
  `quickcheck` and `nitpick`, as above) before any proof effort.  Then each
  proof as a skeleton with a `sorry` per step, and the `sorry`s filled one
  at a time.  A step you cannot see how to fill is a missing intermediate
  lemma: state it as a lemma of its own and prove it separately.  These
  `sorry`s are scaffolding; none may remain in finished work.
- Write statements in structured form: `fixes`, named `assumes`, and
  `shows`, or `for` and `⋀`, rather than `∀x. P x ⟶ Q x`; `obtains` rather
  than `∃` in a conclusion; `shows "A" and "B"` rather than `A ∧ B` (but see
  the `[OF ...]` pitfall below).  The structured form gives named facts and
  rules that automation applies as they are.
- Never weaken a statement to get it proved.  A generalization is fine when
  the original follows by instantiation; say so in the report.
- After a definition, prove its basic rules: introduction and elimination
  (or destruction) rules for a predicate, an equation per constructor or
  case for a function.  Later proofs use those rules and leave the
  definition folded, so they do not depend on its body.
- Write proofs in whatever form is fast and robust: an `apply` script, a
  one-line `metis` or `smt` call and an Isar proof are all acceptable.
  Avoid forms that break easily, such as a long `apply` script whose steps
  depend on the number and order of the subgoals that `auto` or `simp`
  leave.  Split a long or slow proof into named lemmas, which check
  separately and break one at a time.

## Isar pitfalls

- Do not name a fact with a reserved keyword such as `prop` or `term`, or use
  the outer keyword `value` as a variable name.
- Do not name a fact `sym`; it shadows HOL's theorem.
- Do not use `quotient` as a bound term variable; Isabelle can parse it as
  quotient syntax (shown as `(//)`) and report a misleading function-type
  error.
- Names introduced by `defines` must also occur in `fixes`, or Isabelle
  reports "Extra variables on rhs".
- On a lemma with several `shows`, `[OF ..., of ...]` instantiates every
  exported fact and can report "More instantiations than variables"; split
  the lemma or use `where`.
- Directly after a theorem statement, Isabelle is in `prove` mode, where a
  bare `have` is illegal: start a structured proof with `proof -` or
  `proof (...)` first.
