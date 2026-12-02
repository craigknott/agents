# TLA+ with TLC

Use TLA+ for behavior over time: protocols, state machines, retries, ordering, concurrency. Commands below were run
with tla2tools.jar v1.7.4 (TLC 2.19) on Java 21. Specs carry no comments; the property list and the code-to-model map
live in `formal/README.md`.

## Run

```sh
java -cp tla2tools.jar tla2sany.SANY formal/tla/Lock.tla
java -XX:+UseParallelGC -cp tla2tools.jar tlc2.TLC -workers auto -cleanup \
  -metadir "$(mktemp -d)" -config formal/tla/Lock.cfg formal/tla/Lock.tla
```

`sh formal/verify.sh` does both, downloads the checksum-pinned jar on first use, and maps the results. Manifest lines:

```
tla formal/tla/Lock.tla pass
tla formal/tla/LockBug.tla violation
tla formal/tla/Lock.tla violation formal/tla/LockWitness.cfg
```

The config defaults to the spec's basename with `.cfg`. A fourth field names another config for the same spec.

## Exit codes

| TLC exit | Meaning | verify.sh on a `pass` row | verify.sh on a `violation` row |
| --- | --- | --- | --- |
| 0 | no error | PASS | FAIL (no violation found) |
| 10 | assumption is false | FAIL | FAIL: not the expected violation |
| 11 | deadlock | FAIL | FAIL: not the expected violation |
| 12 | invariant | FAIL | PASS |
| 13 | temporal property or action property | FAIL | PASS |
| 14 | `Assert` | FAIL | PASS |
| 75, 76 | evaluation error (division by zero, type mix, unbounded set) | ERROR | ERROR |
| 150, 151 | parse or semantic error, config error | ERROR | ERROR |
| 255 | crash, missing config, or an evaluation error inside an action property | ERROR | ERROR |

A `violation` row passes only when TLC exits 12, 13, or 14 and its output carries the matching message and no other
`Error:` line. The messages, taken from TLC 2.19 runs:

| Exit | Message |
| --- | --- |
| 12 | `Error: Invariant NobodyCritical is violated.` or `Error: Invariant NeverStart is violated by the initial state:` |
| 13 | `Error: Action property NotIncreasing is violated.`, `Error: Temporal properties were violated.`, or `Error: Property P is violated by the initial state:` |
| 14 | `Error: The first argument of Assert evaluated to FALSE; the second argument was:` |

The exit code alone is not enough. In the TLC source (`EC.java`, v1.7.4) an assumption that cannot be evaluated
(`TLC_ASSUMPTION_EVALUATION_ERROR`) exits 10, and an action property that cannot be evaluated
(`TLC_ACTION_PROPERTY_EVALUATION_FAILED`) is mapped to 13, the code of a real temporal violation. In the runs here the
first printed `Error: Evaluating assumption ... failed.` and exited 10, and the second printed
`Error: Evaluating action property DivAction failed.` and exited 255. A real violation followed by an evaluation error
is also an ERROR. Exit 10 and 11 on a `violation` row are a FAIL: an assumption failure or a deadlock is not the
property violation the row promised, and a witness that deadlocks never reached its goal.

SANY exits 255 on a parse error but exits 0 on an unknown name and prints `*** Errors: 1`; verify.sh reads that line.

## Skeleton

```tla
---- MODULE Lock ----
EXTENDS TLC
CONSTANTS Procs, NoOwner
VARIABLES pc, owner
vars == <<pc, owner>>

TypeOK == /\ pc \in [Procs -> {"idle", "wait", "crit"}]
          /\ owner \in Procs \cup {NoOwner}

Init == /\ pc = [p \in Procs |-> "idle"]
        /\ owner = NoOwner

Request(p) == /\ pc[p] = "idle"
              /\ pc' = [pc EXCEPT ![p] = "wait"]
              /\ UNCHANGED owner

Acquire(p) == /\ pc[p] = "wait"
              /\ owner = NoOwner
              /\ owner' = p
              /\ pc' = [pc EXCEPT ![p] = "crit"]

Release(p) == /\ pc[p] = "crit"
              /\ owner' = NoOwner
              /\ pc' = [pc EXCEPT ![p] = "idle"]

Next == \E p \in Procs : Request(p) \/ Acquire(p) \/ Release(p)

Fairness == \A p \in Procs : SF_vars(Acquire(p)) /\ WF_vars(Release(p))

Spec == Init /\ [][Next]_vars /\ Fairness

MutualExclusion == \A p, q \in Procs : (pc[p] = "crit" /\ pc[q] = "crit") => p = q

EventuallyServed == \A p \in Procs : pc[p] = "wait" ~> pc[p] = "crit"

Perms == Permutations(Procs)
====
```

```
SPECIFICATION Spec
CONSTANTS
  Procs = {p1, p2}
  NoOwner = NoOwner
INVARIANTS TypeOK MutualExclusion
PROPERTY EventuallyServed
```

Constants are model values (`p1`, `NoOwner = NoOwner`). Do not compare a model value with a string: TLC raises an
error. Keep `Procs` to two or three elements.

## Witness, mutation, and counterexamples

A passing run proves nothing if the model cannot reach the interesting states. Add a witness: an invariant that
says the goal never happens, in its own config, expected to be violated.

```
NobodyCritical == \A p \in Procs : pc[p] /= "crit"
```

`LockWitness.cfg` is `Lock.cfg` with `INVARIANT NobodyCritical` only. TLC exits 12 with a trace to the goal, so the
manifest line is `tla formal/tla/Lock.tla violation formal/tla/LockWitness.cfg`. A witness that does not violate its
invariant means the goal is unreachable and the main checks are vacuous.

When the model can terminate (a bounded counter, a protocol that finishes), TLC reports a deadlock at the final state,
and the run can stop with exit 11 before it reaches the goal, or the goal may truly be unreachable. verify.sh fails a
`violation` row that exits 11. Put `CHECK_DEADLOCK FALSE` in the witness config so the goal invariant decides the
result:

```
SPECIFICATION Spec
INVARIANT NeverTwo
CHECK_DEADLOCK FALSE
```

With that line, a reachable goal exits 12 and an unreachable one exits 0, which fails the row (verified with
`Term.tla`: `NeverTwo` exits 12, `NeverThree` exits 0, and without the line `NeverThree` exits 11). Keep deadlock
checking on in the configs that claim a property holds, unless stopping is intended.

Plant a mutation to show the checks can fail: copy the spec under a new module name and delete one guard.
`LockBug.tla` drops `owner = NoOwner` from `Acquire` and must violate `MutualExclusion` (exit 12, trace ends with both
processes in `"crit"`). `LockNoFair.tla` sets `Fairness == TRUE` and must violate `EventuallyServed` (exit 13). Run
each mutant once with a temporary `violation` line in `formal/checks`, record the result in `formal/README.md`, then
delete the copy and the line. Commit the witness, not the mutants: a copied spec goes stale as the real one changes.

Read a trace top to bottom: `State 1` is `Init`, each later header names the action taken, and the variables follow.
For a temporal violation the trace ends in `Stuttering` (the system stopped while the goal was still pending) or
`Back to state N` (a loop where the goal never happens).

## Pitfalls

- Weak fairness is often not enough. With `WF_vars(Acquire(p))` the lock still starves a waiter, because `Acquire(p)`
  is enabled only intermittently while others hold the lock; TLC found that loop. Use `SF` when the action is
  repeatedly disabled (verified).
- `SYMMETRY` with a `PROPERTY` gives wrong liveness results. With symmetry on, TLC printed a warning and reported a
  violation that disappeared without it (verified). Use `SYMMETRY Perms` only in safety-only configs, as in
  `LockSymmetry.cfg`, and check liveness without it.
- Do not reuse one `-metadir` for runs that start in the same second; TLC aborts because its timestamped directory
  exists (verified). verify.sh creates a fresh one per check.
- A dead end is reported as a deadlock (exit 11), which verify.sh treats as a FAIL on both row types. If stopping is
  legitimate, add a stuttering step to `Next` or set `CHECK_DEADLOCK FALSE`, and always set it in witness configs of a
  model that can terminate.
- Unbounded sets fail: `x \in Nat` stops with "right side of \IN is not enumerable" (verified). Bound every number
  with a constant, such as `0..MaxCount`, and keep the constant small.
- State explosion: each added process, message, or counter multiplies the space. Start with two processes and one or
  two messages, raise a bound only when a run finishes in seconds, and add `VIEW` or `CONSTRAINT` only with a reason
  recorded in `formal/README.md`. A `CONSTRAINT` silently hides states, so keep it out of the checks that claim a
  property holds.
- Not verified here: `-simulate` mode, `-coverage`, and TLAPS proofs.
