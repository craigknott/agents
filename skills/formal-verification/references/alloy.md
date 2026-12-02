# Alloy 6

Use Alloy for structure and relations: data models, permissions, configuration rules, invariants over finite
instances. Alloy 6 adds temporal `var` state and `always`, `eventually`, and prime (`'`). Commands below were run with
Alloy 6.2.0 (`org.alloytools.alloy.dist.jar`, SAT4J solver) on Java 21. Models carry no comments; the property list
and the code-to-model map live in `formal/README.md`.

## Run

```sh
java -jar alloy.jar exec -f -o "$(mktemp -d)/out" formal/alloy/Chain.als
```

`exec` runs every `check` and `run` in the file and prints one line each:

```
00. check NoSelfLoop               0       UNSAT
01. run   hasLink                  0    1/1     SAT
```

`check` UNSAT means no counterexample in scope. `run` SAT means an instance exists. `-c <name or index>` selects
one command, and `-o - -t text -c <name>` prints that instance or counterexample on the console. Without `-o -`, the
output directory holds `<command>-solution-0.md` and `receipt.json`.

Exit status, observed: 0 when every `expect` held; 1 when a command contradicts its `expect` and also for a syntax
error, a type error (`The name "B" cannot be found`), or a missing file. A contradiction prints:

```
Error
  0. 'Check NoSelfLoop for 5 expect 0' was satisfied against expectation
```

and the table line gains ` expects=0`. For a `run` the message reads `was not satisfied against expectation`.
`receipt.json` records `expects` only when it is not 0, so a `check ... expect 0` cannot be told from a command with
no `expect` there. verify.sh therefore scans the model for commands before running Alloy and fails the row, whatever
its expectation, for any `run` or `check` without `expect` on the same line, for a `check` whose `expect` is not 0,
and for a `run` whose `expect` is not 1. The failure names the command. The scan removes string literals, `//` and `--`
line comments, and `/* ... */` block comments (several lines or inline) first, so a stale command or `expect` inside a
comment or a string such as `"expect 0"` counts for nothing, and it finds a command anywhere on a line, for example
behind `/* x */`. After Alloy runs, the kinds of its
result lines (`run` or `check`) must match the commands in the file, in order, and any ` expects=N` that Alloy prints
must equal the `expect` in the file; a disagreement is an ERROR. The pairing matters because `check X for 5
expect 1` turns a counterexample into the expected result: Alloy then exits 0, and a `pass` row would accept a broken
model (verified). A command that must show a contradiction is expressed by a `violation` row, not by a different
`expect`.

verify.sh then reads one result line per command. Each must end in exactly `SAT` or `UNSAT` (optionally followed by
` expects=N`). A solver exception prints the command and a `!`-prefixed message instead, and the `Errors` list gains a
`command ... could not be solved` entry:

```
00. run   allSubsets           !Type error in formal/alloy/ChainHigherOrder.als at line 5 column 23:
Analysis cannot be performed since it requires higher-order quantification that could not be skolemized.
```

A row like that, a `could not be solved` or `failed to save receipt` message, or an uncaught `Exception in thread` is an
ERROR on both `pass` and `violation` rows, never a contradicted command. Alloy also exits 1 for these, so only the
parsed results tell them apart from a real contradiction.

Manifest lines (`violation` means at least one command returns a result that contradicts its `expect`, used for
planted bugs):

```
alloy formal/alloy/Chain.als pass
alloy formal/alloy/ChainBug.als violation
```

## Skeleton

```alloy
module Chain

sig Node { next: lone Node }

fact Acyclic { no n: Node | n in n.^next }

pred hasLink { some n: Node | some n.next }

assert NoSelfLoop { no n: Node | n.next = n }

check NoSelfLoop for 5 expect 0
run hasLink for 3 expect 1
```

Temporal model (verified): a `var` field, `always`, and a step bound.

```alloy
module Door

sig Item {}

one sig Door { var held: set Item }

fact Start { no Door.held }

fact Step { always (some i: Item | Door.held' = Door.held + i or Door.held' = Door.held) }

assert Monotone { always (Door.held in Door.held') }

pred eventuallyHeld { eventually some Door.held }

check Monotone for 3 but 1..6 steps expect 0
run eventuallyHeld for 3 but 1..6 steps expect 1
```

`open` is a reserved word, so `var open: set Item` is a syntax error. Put each command on one line, `expect` last:
`expect 0` on every `check`, `expect 1` on every `run`.
Name assertions and predicates, so the result table shows names instead of `check$3`.

## Witness and mutation

Every `check` can pass because the facts are contradictory. Pair each model with `run ... expect 1` predicates that
show the interesting states exist. `ChainVacuous.als` replaces the acyclicity fact with `no Node`: the `check` still
passes, the `run hasLink ... expect 1` becomes UNSAT, and the run contradicts its `expect`, which proves the witness
would catch it.

Plant a bug by deleting a fact (`ChainBug.als` drops `Acyclic`). The `check` then finds a counterexample, which
contradicts `expect 0`. Run each mutant once with a temporary `violation` line in `formal/checks`, record the result
in `formal/README.md`, then delete the copy and the line. The witnesses stay in the committed model.

Read a counterexample as a set of atoms and relation tuples. `this/Node<:next={Node$0->Node$0}` says the atom
`Node$0` points to itself. Skolem lines such as `skolem $NoSelfLoop_n={Node$0}` name the witness for the quantified
variable. For temporal models the trace shows one block per state and marks the loop state.

## Pitfalls

- A passing `check` covers only the stated scope. `for 5` is five atoms per signature, not a proof. Raise the scope
  until runs take about a second, and keep the scope the same in CI.
- Integers are 4-bit by default: `Int` ran from -8 to 7 in the dump, and `a.n = 100` was still satisfiable because the
  literal wraps. Widen with `for 5 but 8 Int` or avoid arithmetic in structural models.
- Scope too small for the witness: a `run` that needs three atoms with `for 2` is UNSAT, which looks like a
  contradiction. Give every `run` enough atoms.
- Temporal commands need `but 1..N steps` for the trace length. Properties that need a longer loop than N are not
  checked.
- Exact scopes (`exactly 3 Node`) and `one sig` hide cases. Use them only when the system really has that shape.
- Other solvers (`-s`), `-r` for several solutions, and `exec` on a model that opens other modules were not tried
  here. Commands in an opened module show up in the result table, and verify.sh then reports a count mismatch as
  ERROR.
