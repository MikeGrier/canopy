# Design session 2026-12-07 -- what the transaction closures' profiles show

No decision resulted from this session. It records the first reading of the profiles of
[profiled-transaction-closures](../CHECKLIST.md#profiled-transaction-closures), taken while the
`RecordTxn` closure was still running, and the candidate simplifications they suggest, for the
engineer to choose among. The full attribution remains `M13+-1`'s.

## What was measured

- The two-process `SharedPublicationCheck-HealthyTransactions` closed on 2026-12-07: 190,489,786
  distinct states, depth 304, 6 hours 51 minutes with sampling, every invariant and property
  holding. Its 2,657 samples, one per 100,000 distinct states in discovery order, are decoded by
  position in `QuotientView`.
- The one-process closures were run with coverage:
  [HealthyTransactions](../../../tlc-results/profiles/SharedPublicationCheck-HealthyTransactions-OneProcess-coverage.md)
  (1,845,216 states) and
  [RecordTxn](../../../tlc-results/profiles/SharedPublicationCheck-RecordTxn-OneProcess-coverage.md)
  (5,223,569 states).

The samples are not one per stored state. The sampling invariant runs on every successor TLC
checks, including the ones the `WritesBounded` constraint then discards and never stores, and every
successor checked while the distinct count sits at a multiple of K prints. Of the 2,657 samples,
760 have `ordinaryRequests = 3` and lie outside the constraint, and keeping one sample per
distinct count of the remaining 1,897 leaves 1,658. The figures below are over those 1,658.

In the two-process `HealthyTransactions` samples, which have no crash, termination or damage
budget:

| Share of sampled states | What holds |
|---|---|
| 98.7% | both writes are done |
| 85.3% | the fence is set |
| 92.0% | at least one process holds a saved recovery run |
| 80.6% | at least one process intends to recover |
| 63.1% | the log holds a prepared transaction |
| 65.3% | no document work is in progress (`wph = "none"`) |

The process pairs are spread across acquiring, attaching, between operations and recovering, and
mirror-image pairs occur about equally often (`told`/`waiting` 60 samples, `waiting`/`told` 44).

In the one-process coverage, `RecordTxn` has exactly twice `HealthyTransactions`'s distinct states
for every action that is not a fault (`Release` 294,580 against 147,270, `Lock` 290,802 against
145,380), and `SCrash` and `STerminate` add 1,532,849 more. The acquisition cycle -- `Request`,
`Lock`, `Record`, `Release`, `Unlock`, `RecoveryRequest`, `Exit` -- produces 7 to 8 percent of the
states each, and `SRecStop` is generated 570,782 times for 29,532 new states.

## What it suggests

The space is not dominated by the publication work: that ends early, in nearly every state both
writes are done. It is dominated by what follows a failure: two processes, each able to request
recovery without spending a budget, to stop a recovery between any two steps and to resume its own
saved run, interleaving with the other's acquisitions and attachment. A spent fault budget then
copies that whole space once.

## The sampler needs filtering

Before `M13+-1` reads the samples, the profile wrapper's sampling predicate should sample only
states the configuration's constraint admits, and the summary should keep one sample per distinct
count; until then the samples are filtered as above.

## Candidates

1. **The request budget as a guard rather than a constraint.** Proposed from the unfiltered
   samples as removing 28.6 percent of the states. Withdrawn as a reduction: TLC never stores a
   state the constraint discards, and with the guard in place the one-process closure is unchanged
   at 1,845,216 states, generating 4 percent fewer successors. Kept as a neutral change.
2. **Process symmetry through the view.** The two writers are interchangeable in these
   configurations, and mirror-image states occur about equally often. A view that orders the
   per-process components canonically could nearly halve the space. `SYMMETRY` was rejected
   because the specification indexes processes by number and a "no process" sentinel is a
   number; a view sidesteps both, and the obligation is a process-permutation renaming diamond of
   the kind `M13-6` checks for versions. Model only.
3. **A stop inside recovery ends the instance.** `SRecStop` may stop a recovery between any two of
   its steps and the process keeps its run to resume. In `Store` a run stops inside a unit only on
   an I/O error. Taking the pre-approved simplification "A fault while handling a fault may end in
   a clean terminal state" for recovery -- an error inside recovery stops the instance cleanly, and
   a new instance starts a new run -- removes the resumption of a run interrupted by an error.
   Model and implementation; needs the engineer's sign-off as that decision requires.
4. **Recovery without per-process memory.** `Store::Recovery` keeps its phase and what it has done
   between steps, and the model keeps `runPhase`, `runCount`, `unitReady`, `unitIntervened` and
   `runDirectories` for each process. If every step derived its unit from durable state alone --
   which `Store` mostly does already, measuring each phase from what is durable -- two processes'
   recoveries would differ only in where they are in the acquisition cycle, and those per-process
   variables would go. The cost is the progress report (`done`, `known`), which would be
   recomputed rather than remembered. Implementation and model.
5. **A recovery request has a budget.** Recovery requests are free, so the acquisition cycle can
   repeat until the other variables stop changing. A budget like the faults' would bound how often a
   process retries; it limits behaviour, so it is a simplification needing sign-off, and its value
   depends on 3 and 4.
6. **Checking recovery against the durable states a failure leaves.** Most states have the fence set
   and both writes done, so the composition mostly checks recovery. Checking ordinary operation up
   to the failure, and recovery from every durable state a failure can leave with the second process
   reduced to its acquisitions, is the composition question `M13+-1` asks; larger work.
