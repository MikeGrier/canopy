# PLANS

Tracks all CHECKLIST files in the `acadia` source-component and their status.

| Path to CHECKLIST.md | Status | Brief description | Design Notes |
|---|---|---|---|
| [CHECKLIST.md](CHECKLIST.md) | in progress | Ground acadia's models in its code: record executions of `MemFs` and `OsFs` locks, the Unix waiter queue, `MemFs` durability and coordination, and check them against BoundedLock, WaiterQueue, MemFsDurability, Creation and Coordination; state the durability and record-log contracts, refine `MemFsDurability` to them, verify `OsFs` against them by traces and crash suites, prove their safety theorems, align case comparison across MemFs and traces, and sample durability evidence automatically | [DESIGN-NOTES.md](DESIGN-NOTES.md), [DESIGN-SESSION-2026-12-21-trace-validation.md](design-sessions/DESIGN-SESSION-2026-12-21-trace-validation.md), [DESIGN-SESSION-2026-12-22-what-the-models-establish.md](design-sessions/DESIGN-SESSION-2026-12-22-what-the-models-establish.md) |

See [COMPLETED-PLANS.md](COMPLETED-PLANS.md) for completed shared-memory coordination.
