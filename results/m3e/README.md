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
running. The default limit is four hours; pass `-TimeLimitMinutes` to change it.
