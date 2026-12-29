# M3E projection workers

Each worker runs one point on the same checked-in 25,709-event trace. The header keeps all
7,138 model paths; each worker checks only its prefix, so the points compare the cost of the
same projection at increasing depth.

| Worker | Model | Prefix events | Result |
|---|---|---:|---|
| a | `MemFsDurabilityTrace` | 25 | `results/m3e/a/` |
| b | `VfsDurabilityTrace` | 25 | `results/m3e/b/` |
| c | `VfsDurabilityTrace` | 50 | `results/m3e/c/` |
| d | `VfsDurabilityTrace` | 100 | `results/m3e/d/` |

From a clean checkout of the pushed branch, run the matching command on each dev box:

```powershell
pwsh tools/run-m3e-projection.ps1 -Worker a -Push
pwsh tools/run-m3e-projection.ps1 -Worker b -Push
pwsh tools/run-m3e-projection.ps1 -Worker c -Push
pwsh tools/run-m3e-projection.ps1 -Worker d -Push
```

`-Push` commits only that worker's result directory and pushes it to
`refs/heads/m3e-results-<worker>`, so the four workers cannot collide. Without `-Push`, the
script writes the same separate directory and leaves it for a manual push. Each result holds
`result.json` and `tlc.log`; the log is also teed live. The fixture hashes are checked before
running. The default limit is eight hours; pass `-TimeLimitMinutes` to change it. The runner
prints a heartbeat every 15 seconds even when TLC emits nothing; `-ProgressSeconds` changes that
interval. The heartbeat reports elapsed and remaining time and, when TLC supplies them, generated
and distinct states, queued states, depth and rate; otherwise they are `unknown`. It also reports
the latest TLC phase and checkpoint status. The result
records the requested limit and heartbeat interval. Exit `3` / `STOPPED` means the timeout was
reached without a reported violation, not that the prefix passed.

The worker automatically resumes a completed checkpoint from its own scratch directory when the
same command is run again. TLC is configured to checkpoint every 30 minutes; `-CheckpointMinutes`
changes that interval. The local recovery manifest and state are under
`.scratch/m3e/<worker>/tlc/`; the public result directory contains only the log and result JSON.
The result records the latest checkpoint and, when resumed, the checkpoint it resumed from.
If the latest checkpoint was interrupted, automatic resume selects a previous completed one only
if it has a separate intact directory; it refuses a potentially overwritten checkpoint. If there
is no checkpoint, it starts fresh. `-Fresh` explicitly discards the local checkpoint and starts
over. The old runs had no checkpoint or recovery manifest to resume.

At the time limit the worker writes `.scratch/m3e/<worker>/tlc/stop-at-checkpoint` and waits for
the next completed checkpoint before exiting. It deletes that marker when a new invocation starts.
You can also create the marker yourself to request a stop at the next checkpoint. If no checkpoint
is reached, the worker keeps running; the marker is not a hard kill. For example, after an
eight-hour run stops at its checkpoint, run this to resume and allow another four hours:

```powershell
pwsh tools/run-m3e-projection.ps1 -Worker b -Push -TimeLimitMinutes 240
```

Run `pwsh tools/run-m3e-projection.ps1 -Worker <a|b|c|d> -Check` before launching. It verifies
PowerShell 7, Git and checkout identity, Microsoft OpenJDK 25 on `PATH`, the pinned TLC jar and
its SHA-256, the fixture and model, and that the heap fits the host. With `-Push`, it also checks
Git identity, origin access and whether the result branch can fast-forward. Failures name the
missing or mismatched item and the remediation command. `-PrepareOnly` runs the same checks and
prepares the prefix/config without starting TLC.
