# Design session 2026-12-04 -- state growth after live transactions, and what could reduce it

No decision resulted from this session. Its open questions are carried by `M13-1` and `M13+-2` in
[CHECKLIST.md](../CHECKLIST.md); the measurements below are dated observations.

## What was measured

After `M13-0` (live transactions end without recovery), the reduced control
`SharedPublicationCheck-Control-PreparedTransactionRolledBack`, at the bounds it had then (two
processes, two documents, two writes, one crash, one termination), took 53 min 47 s and 17,685,806
distinct states to reach its violation at depth 65. On 2026-11-30, before `M13-0`, it had taken
11 min 11 s and 4,289,336 distinct states, also at depth 65.

On 2026-12-03 the control was run with TLC's `-coverage` twice side by side, seven workers each,
against the specification at HEAD (before `M13-0`) and against the working tree. Distinct states
first counted at each search depth, from the progress lines:

| depth | HEAD | working tree | ratio |
|---|---|---|---|
| 28 | 203,144 | 196,664 | 0.97 |
| 36 | 769,324 | 764,825 | 0.99 |
| 39 | 1,104,395 | 1,108,667 | 1.00 |
| 41 | 1,226,270 | 1,365,555 | 1.11 |
| 45 | 1,728,834 | 2,125,442 | 1.23 |
| 48 | 2,098,860 | 2,802,595 | 1.34 |
| 50 | 2,218,517 | 3,526,984 | 1.59 |
| 51 | 2,327,619 | 3,912,758 | 1.68 |

HEAD reached the violation at depth 65 with 4,396,221 distinct states. The working-tree run was
stopped at depth 51, past that count.

## What the measurement says, and what it does not

The two searches match level by level through depth 40 and diverge from 41 on. Depth 41 is about
where the first transaction can end on its own: attachment, acquisition, open, plan, begin,
ingest, prepare, and the rename-and-sync rounds over three replicas. Before `M13-0` a transaction
could not pass that point except through a failure and recovery, so most of the added states are
behaviours the model could not reach before -- the collection after a commit, the close, and the
other writer's work following a successful transaction -- not redundancy. The smaller count at HEAD
was the size of a model that missed them.

The run does not say which actions produce the added states. TLC's coverage counts distinct states
per action only for the actions it can name, and it names them by unfolding the next-state
relation through disjunction, existential quantification and definitions, never through a
conjunction. `SpNext` is `SpNextCore /\ SpStepFrame`, and `QuotientNext`, `SpFileNext` and
`SpSharedNext` each conjoin a further condition, so every publication action is reached through one
conjunction and coverage credits every state to `QuotientNext`. The figures beneath it in the
coverage report are evaluation counts of subexpressions, not distinct states per action.

## Candidates for simplification

1. **Name the actions.** Write the next-state relation so that each action, or each family, is a
   disjunct TLC can name, with the frame and each wrapper's condition distributed into every
   disjunct. It changes no behaviour, and it is what lets coverage attribute states, so it comes
   before any reduction is chosen. Rewriting the committed specification that way touches about a
   hundred disjuncts, the probes that match on definitions, and the shape every later edit
   follows. A wrapper module generated from the specification's text under `.scratch/`, logically
   equal to the original relation and checked by equal distinct-state counts and outcomes, gets
   the attribution without that cost, and matches the scratch wrapper the profiling item (`M13-9`)
   already plans.
2. **Commute the waiting process's local steps with the holder's document steps.** With two
   processes, the second one's attachment phases, its request and its waiting touch only its own
   state, yet they interleave with every step of the holder's operation, and the interleavings
   multiply with its length. A divergence that widens with depth fits that, without proving it.
   Sized by running the former-bounds control with one process and with two.
3. **Fuse runs of steps that change nothing observable.** After a transaction that ended normally,
   `TxSync` has already made every replica durable, so each of collection's `CollSync` steps sets
   `ptrDur` to the value it holds and changes only `wix` and `wph`, and each `CollRem` step for a
   replica with nothing to remove changes only `wix`. The view keeps `wph` and `wix`, so each is a
   distinct state and a point at which a crash, a termination or the other process can
   interleave, and a crash at any of them leaves the same durable state. These are the cheapest
   fusions to prove. A rename or sync that changes a replica is not a candidate, because a crash
   between two of them observes the difference. Sized by compressing the collection loop in a
   scratch copy at the former bounds.
4. **Symmetry over documents and processes.** It could halve or quarter the space, but needs model
   values where the specification indexes by number, conflicts with the rule that a "no process"
   sentinel is a number, and is restricted by TLC under liveness checking. Not pursued.

Candidates 2 and 3 are interleaving reductions. [DESIGN-NOTES.md](../DESIGN-NOTES.md) "The
recovery view's soundness is proved per action" schedules those after the view proof, each fusion
with its own obligation, because a crash, a termination or damage between two steps can observe
the state between them. Moving either earlier departs from that order and is the engineer's
decision.

## Open questions

- Which actions produce the states added by `M13-0`? Answered by the split relation and the
  attribution runs of `M13-1`.
- How much of the space is the second process's interleaving, and how much would fusing
  collection's no-op steps remove? Measured in `M13-1`; the reductions themselves are `M13+-2`'s.
- Whether either reduction should move before the view proof is put to the engineer when `M13-1`
  reports.
