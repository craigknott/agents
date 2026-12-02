# Lean 4

Use Lean when the property is a theorem about a function or algorithm for all inputs, and bounded checking would not
convince: arithmetic identities, sorting, encodings, invariants of a pure function. Commands below were run with
Lean v4.36.0, Lake from elan 4.5.0, and core Lean only. Source files carry no comments; the property list and the
code-to-model map live in `formal/README.md`.

## Layout

```
formal/lean/
  lakefile.toml
  lean-toolchain
  lake-manifest.json
  Model.lean
```

```toml
name = "model"
defaultTargets = ["Model"]

[[lean_lib]]
name = "Model"
```

`lean-toolchain` holds one line, `leanprover/lean4:v4.36.0`. Pin an exact release so CI and laptops agree. The first
`lake build` creates `lake-manifest.json`; commit it. Set `defaultTargets`: without it Lake warns "no targets specified and no default targets configured" and builds nothing
(verified).
The first build also downloads the pinned toolchain through elan, which took about 20 seconds here.

## Run

```sh
cd formal/lean && lake build --wfail
```

`--wfail` turns any warning into a failed build (exit 1), including `declaration uses sorry`. Lake replays cached
messages, so repeat builds still fail (verified). `sh formal/verify.sh` runs this, drops Lake's `trace:` lines, and
then audits the log. Manifest lines (the path is the Lake project directory):

```
lean formal/lean pass
lean formal/lean-mutant violation
```

verify.sh audits the log and the sources. A Lean row has a violation when any of these holds:

- the build reports a proof failure: an `error:` whose message starts with `unsolved goals`, `Type mismatch`, a failed
  tactic (`` Tactic `rewrite` failed ``, `` Tactic `decide` proved that the proposition ... is false ``, `omega could
  not prove the goal`, `simp made no progress`), or `Not a definitional equality`. Only the text right after
  `error: <file>:<line>:<col>: ` is classified, anchored at its start, so `` Unknown identifier `«could not prove»` ``
  is not a proof failure (verified: it once was);
- the build reports `` declaration uses `sorry` ``;
- an axiom report lists `sorryAx` or any axiom other than `propext`, `Classical.choice`, and `Quot.sound`;
- a `.lean` file of the project (every file under the Lake project directory except `.lake/`, built or not) uses a
  construct that bypasses the checker: an `axiom` declaration, `sorry`, `native_decide`, `decide +native`,
  `implemented_by`, or `extern`. The scan ignores comments, string literals, and longer names such as `sorry_free`, and
  it ignores line breaks and spacing, so `decide` and `+native` on separate lines are still `decide +native`.

A `#print axioms` report covers only the theorem it names, so a model with one clean report and a custom axiom or
`decide +native` behind another theorem builds clean (verified, exit 0). Two guards close that gap. The source scan
flags the constructs above. The audit below requires a report for every theorem, which catches an axiom that arrives
through a macro or a tactic too. Lean models must not declare axioms or use `native_decide`, `implemented_by`, or
`extern`.

Every `theorem` or `lemma` declared in the project's own sources (outside `.lake/`) needs its own `#print axioms`, and
the build log must hold a report for its fully qualified name. verify.sh works that name out from `namespace`,
`section`, `mutual`, `end`, and `_root_.`, and accepts the `_private.<Module>.0.<name>` form Lean prints for a private
theorem. Names must match exactly: a report for `Nat.add_comm` does not audit `Unbuilt.add_comm`, and printing only
`Foo.bar` does not cover an unprinted root `bar`. A theorem without its report is a FAIL on both row types, unless
another violation is already present, and the failure names the theorem and its file:line.

After a successful build, every `.lean` source in the project (except `lakefile.lean`) must have a built `.olean` under
`.lake/build/lib/lean`. A source that no default target builds or imports is an ERROR on both row types, because none of
its theorems were checked. Import every model file from the library root or add it to a default target.

These are ERROR on both row types, never a violation: a parse or syntax error (`unexpected token ':='; expected term`,
`unterminated comment`), an unknown name (`` Unknown identifier `x` ``), any other error that is not a proof
failure, and a Lake or toolchain failure with no Lean diagnostic. One such error beside a real proof failure is an ERROR
too, because a syntax error can hide the rest of the file. A build whose only complaint is a warning, such as an unused
variable, is a FAIL on both row types.

Add `#print axioms` after every theorem, because the audit requires it and the report also proves which of the allowed
axioms a proof used. The build log must contain at least one report. Reports look like:

```
info: Model.lean:21:0: 'sumTo_formula' depends on axioms: [propext, Quot.sound]
info: Model.lean:22:0: 'sumTo_ten' does not depend on any axioms
```

The scan is lexical. It does not see an axiom that a macro generates or one that a dependency declares, and it does not
look for `unsafe`, `opaque`, or `set_option debug.skipKernelTC`; only `#print axioms` covers dependencies.

If `lake` is not on PATH the check is an ERROR that prints the elan install command,
`curl https://elan.lean-lang.org/elan-init.sh -sSf | sh`. The runner never installs elan. It also looks in
`$ELAN_HOME/bin` and `~/.elan/bin`.

## Skeleton

```lean
def sumTo : Nat → Nat
  | 0 => 0
  | n + 1 => sumTo n + (n + 1)

theorem sumTo_formula (n : Nat) : 2 * sumTo n = n * (n + 1) := by
  induction n with
  | zero => rfl
  | succ k ih =>
    simp only [sumTo]
    rw [Nat.mul_add, ih]
    simp only [Nat.mul_add, Nat.add_mul, Nat.mul_one, Nat.one_mul]
    omega

theorem sumTo_ten : sumTo 10 = 55 := by decide

theorem sumTo_mono (a b : Nat) (h : a ≤ b) : sumTo a ≤ sumTo b := by
  induction h with
  | refl => exact Nat.le_refl _
  | step _ ih => simp only [sumTo]; omega

#print axioms sumTo_formula
#print axioms sumTo_ten
#print axioms sumTo_mono
```

Patterns: `decide` for small closed facts, `omega` for linear arithmetic over `Nat` and `Int`, `simp only [f]` to unfold a
definition, `induction ... with` for recursive functions, `rfl` for definitional equalities. State the theorem
about the real definition the code mirrors, not a restated copy.

## Witness and mutation

A theorem about an empty hypothesis proves nothing. Prove the hypotheses can hold: add an example, such as
`example : ∃ n, sumTo n = 55 := ⟨10, by decide⟩`, next to each conditional theorem. Plant a mutation by changing the
definition or the statement, for example `n * (n + 2)`; the proof then fails with an `error:` line, which is a
violation, not an ERROR. Two ready mutations: replace a proof with `sorry`, or add `axiom trusted (n : Nat) : ...`
and use it. The build succeeds for the second, and the source scan and the axiom audit catch it. Run each mutant once in a copy
of the project with a temporary `violation` line in `formal/checks`, record the result in `formal/README.md`, then
delete the copy and the line.

A proof failure looks like this and counts as a violation only when the manifest expects one:

```
error: ProofError.lean:1:33: Tactic `decide` proved that the proposition
  1 = 2
is false
```

When a proof fails, `#print axioms` for it reports `[sorryAx]`, so the same log also shows a disallowed axiom. A syntax
error looks like this and is always an ERROR, even though its log also lists `sorryAx`:

```
error: ProofSyntax.lean:1:20: unexpected token ':='; expected term
```

## Pitfalls

- `decide`, `rfl`, and `simp` stop with `maximum recursion depth has been reached` on `sumTo 2000 = 2001000`
  (verified). Prove the general theorem by induction instead of evaluating large inputs.
- `native_decide` solved that goal but adds an axiom named like `...native_decide.ax_1_1`, and `decide +native` adds
  `...decide.ax_1_1` (verified). verify.sh rejects both by the axiom report and by the source scan, which also catches
  them when no report covers the theorem. Do not use either in checked models.
- Failure messages differ by tactic. `decide` says the proposition is false, `omega` lists a possible counterexample
  over its atoms (`a := ↑(sumTo k)`), and most others print only the unsolved goal. Read the goal and hypotheses.
- Warnings fail the build under `--wfail`, so an unused variable or a deprecated lemma fails the check. Fix them.
- Avoid Mathlib unless the proof needs it (real analysis, algebraic structures). It adds a large dependency and long
  first builds even with its cache; this was not measured here. Core Lean has `omega`, `simp`, `decide`, and
  induction. If core lacks a list or finite-map lemma, add Batteries as a `[[require]]`; that was not tried here.
- Unicode symbols in the skeleton (`→`, `≤`, `∃`) are standard Lean; type them or paste them, do not substitute ASCII
  lookalikes.

## CI

The workflow template installs elan with `leanprover/lean-action@v1`, then `sh formal/verify.sh` does the build and
audit. Its "Install Lean" step runs only when `formal/lean/lakefile.toml` or `formal/lean/lakefile.lean` exists.
Delete that step when the project has no Lean model. The action requires a committed `lake-manifest.json` in its
`lake-package-directory` (it exits with an error otherwise, per its source at v1.7.1); change
`lake-package-directory` if the Lake project is not at `formal/lean`. The step was not run on GitHub here.
