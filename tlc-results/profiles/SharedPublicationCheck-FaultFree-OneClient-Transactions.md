# TLC profile summary -- SharedPublicationCheck-FaultFree-OneClient-Transactions

- Configuration: `crates/canopy/spec/SharedPublicationCheck-FaultFree-OneClient-Transactions.cfg`
- Specification: `crates/canopy/spec/SharedPublicationCheck.tla`
- Model fingerprint: `2f4e4af30ffcfdf401266a8973ed40ec236a461a92d36440507bed3aa1b316a2`
- TLC: 1.8.0, `tla2tools.jar` SHA-256 `28DB9AEFB82351B746C3D87CFAB58A9C82AE704EBCC9EE7544B79E68462D6F1B`
- JDK: major 25 (`openjdk version "25.0.5.1" 2026-11-17 LTS`)
- Workers: 4; heap: 4 GB; depth bound: none
- Instruments: all; coverage every 1 min
- Started (UTC): 2026-12-14T16:25:41Z
- Source log: `.scratch/tlc/SharedPublicationCheck-FaultFree-OneClient-Transactions.out`
- Sample interval: 100 distinct states
- Samples: 25, kept outside the repository at `.scratch/tlc/profiles/SharedPublicationCheck-FaultFree-OneClient-Transactions-samples.txt`
- TLC: fp 85 and seed 7975492582107451169 with 4 workers on 32 cores with 3641MB heap and 64MB offheap memory [pid: 25952] (Windows 11 10.0 amd64, Microsoft 25.0.5.1 64bit, MSBDiskFPSet, DiskStateQueue).
- TLC started: 2026-12-14 11:25:42

## Outcome

- Run complete: yes; outcome `PASS`
- States: 2681 distinct, 5266 generated, 0 left on queue
- Search depth: 63
- Finished: 2026-12-14 11:25:43, after 01s

## Progress by depth

The last progress line TLC printed at each depth.

| Depth | Distinct | Queue | Generated | Generated/min | Time |
|---:|---:|---:|---:|---:|---|

## Latest coverage

Reported at 2026-12-14 11:25:43, ordered by distinct states.

| Action | Distinct | Generated |
|---|---:|---:|
| `WritesBounded` | 5,266 | 5,266 |
| `SplitQuotientAction015_SEndEmpty` | 657 | 657 |
| `SplitQuotientAction024_PlanNodeRemoval` | 615 | 615 |
| `SplitQuotientAction025_FinishNodePlan` | 613 | 615 |
| `SplitQuotientAction060_CollSync` | 72 | 72 |
| `SplitQuotientAction085_TxRen` | 72 | 72 |
| `SplitQuotientAction086_TxSync` | 72 | 72 |
| `SplitQuotientAction092_RbCollSync` | 72 | 72 |
| `SplitQuotientAction059_CollRead` | 24 | 24 |
| `SplitQuotientAction061_CollRem` | 24 | 24 |
| `SplitQuotientAction062_CollFsync` | 24 | 24 |
| `SplitQuotientAction091_RbCollRead` | 24 | 24 |
| `SplitQuotientAction093_RbCollRem` | 24 | 24 |
| `SplitQuotientAction009_Lock` | 23 | 23 |
| `SplitQuotientAction011_Record` | 23 | 23 |
| `RecoveryRequest` | 22 | 22 |
| `SplitQuotientAction001_Exit` | 22 | 22 |
| `SplitQuotientAction023_PlanSwapCollision` | 22 | 320 |
| `SplitQuotientAction020_Release` | 21 | 21 |
| `SplitQuotientAction021_Unlock` | 21 | 21 |
| `SplitQuotientAction022_PlanTxn` | 20 | 960 |
| `SplitQuotientAction090_RbBegin` | 20 | 20 |
| `SplitQuotientAction026_SBegin` | 14 | 14 |
| `SplitQuotientAction028_SIngest` | 14 | 14 |
| `SplitQuotientAction029_SkipIng` | 14 | 14 |
| `SplitQuotientAction030_SPrepare` | 14 | 16 |
| `SplitQuotientAction032_SEnd` | 14 | 14 |
| `SplitQuotientAction041_Sweep` | 14 | 14 |
| `SplitQuotientAction044_SRunEnd` | 13 | 13 |
| `SplitQuotientAction017_SBeginClose` | 11 | 671 |
| `SplitQuotientAction018_EndClose` | 11 | 11 |
| `SplitQuotientAction055_IngRen` | 10 | 10 |
| `SplitQuotientAction056_IngSync` | 10 | 10 |
| `SplitQuotientAction042_Quiesce` | 9 | 9 |
| `SplitQuotientAction043_SRunStart` | 9 | 9 |
| `SplitQuotientAction045_RunUnitEnd` | 9 | 9 |
| `SplitQuotientAction087_NodeRen` | 6 | 6 |
| `SplitQuotientAction088_NodeSync` | 6 | 6 |
| `SplitQuotientAction089_NodeDone` | 2 | 2 |
| `SplitQuotientAction094_RbCollFsync` | 2 | 14 |
| `SpInit` | 1 | 1 |
| `SplitQuotientAction002_BeginAttach` | 1 | 1 |
| `SplitQuotientAction003_TakeGateS` | 1 | 1 |
| `SplitQuotientAction004_TakeReaderS` | 1 | 1 |
| `SplitQuotientAction005_DropGate` | 1 | 1 |
| `SplitQuotientAction006_TakeWriterS` | 1 | 1 |
| `SplitQuotientAction007_SAdmit` | 1 | 1 |
| `SplitQuotientAction008_Request` | 1 | 1 |
| `SplitQuotientAction012_BeginOpen` | 1 | 1 |
| `SplitQuotientAction013_EndOpen` | 1 | 1 |
| `SplitQuotientAction066_StartScrub` | 1 | 1 |
| `SplitQuotientAction067_ScrubList` | 1 | 1 |
| `SplitQuotientAction010_SetFence` | 0 | 0 |
| `SplitQuotientAction014_OpenFails` | 0 | 0 |
| `SplitQuotientAction016_SFailUnresolved` | 0 | 0 |
| `SplitQuotientAction019_CloseFails` | 0 | 0 |
| `SplitQuotientAction027_SReject` | 0 | 641 |
| `SplitQuotientAction031_SAbort` | 0 | 8 |
| `SplitQuotientAction033_ReadBefore` | 0 | 0 |
| `SplitQuotientAction034_ReadBefore2` | 0 | 0 |
| `SplitQuotientAction035_ObserveA` | 0 | 0 |
| `SplitQuotientAction036_ObserveB` | 0 | 0 |
| `SplitQuotientAction037_ReadAfter` | 0 | 0 |
| `SplitQuotientAction038_ReadAfter1` | 0 | 0 |
| `SplitQuotientAction039_ReadAfter2` | 0 | 0 |
| `SplitQuotientAction040_ReportedReadAfter` | 0 | 0 |
| `SplitQuotientAction046_SRecSwap1` | 0 | 0 |
| `SplitQuotientAction047_DirectorySync` | 0 | 0 |
| `SplitQuotientAction048_DirectoryClear` | 0 | 0 |
| `SplitQuotientAction049_DirectoryClearSync` | 0 | 0 |
| `SplitQuotientAction050_RecSwap2` | 0 | 0 |
| `SplitQuotientAction051_SRecEnd` | 0 | 0 |
| `SplitQuotientAction052_SRunComplete` | 0 | 0 |
| `SplitQuotientAction053_SRecSweep` | 0 | 0 |
| `SplitQuotientAction054_STerminate` | 0 | 0 |
| `SplitQuotientAction057_PtrRen` | 0 | 0 |
| `SplitQuotientAction058_PtrSync` | 0 | 0 |
| `SplitQuotientAction063_CollFails` | 0 | 0 |
| `SplitQuotientAction064_StartPointerRepair` | 0 | 0 |
| `SplitQuotientAction065_StartBlobRepair` | 0 | 0 |
| `SplitQuotientAction068_StartScrubVisit` | 0 | 0 |
| `SplitQuotientAction069_ScrubFails` | 0 | 0 |
| `SplitQuotientAction070_StartReportedRepair` | 0 | 0 |
| `SplitQuotientAction071_ReportedDrain` | 0 | 0 |
| `SplitQuotientAction072_ReportedRepairFails` | 0 | 0 |
| `SplitQuotientAction073_ReportedRetry` | 0 | 0 |
| `SplitQuotientAction074_RvCollRead` | 0 | 0 |
| `SplitQuotientAction075_RvCollSync` | 0 | 0 |
| `SplitQuotientAction076_RvCollRem` | 0 | 0 |
| `SplitQuotientAction077_RvCollFsync` | 0 | 0 |
| `SplitQuotientAction078_TxBegin` | 0 | 0 |
| `SplitQuotientAction079_DirectoryIntentAppend` | 0 | 0 |
| `SplitQuotientAction080_DirectoryIntentTorn` | 0 | 0 |
| `SplitQuotientAction081_DirectoryIntentSync` | 0 | 0 |
| `SplitQuotientAction082_DirectoryCreate` | 0 | 0 |
| `SplitQuotientAction083_DirectoryRename` | 0 | 0 |
| `SplitQuotientAction084_DirectoryResync` | 0 | 0 |
| `SplitQuotientAction095_PointerDamage` | 0 | 0 |
| `SplitQuotientAction096_BlobDamage` | 0 | 0 |
| `SplitQuotientAction097_PointerRepairRead` | 0 | 0 |
| `SplitQuotientAction098_PointerRepairRen` | 0 | 0 |
| `SplitQuotientAction099_PointerRepairSync` | 0 | 0 |
| `SplitQuotientAction100_BlobRepairRead` | 0 | 0 |
| `SplitQuotientAction101_BlobRepairSync` | 0 | 0 |
| `SplitQuotientAction102_SCrash` | 0 | 0 |
| `SplitQuotientAction103_Terminal` | 0 | 22 |
| `SplitQuotientAction104_BlobRepairRen` | 0 | 0 |
| `SplitQuotientAction105_ScrubVisit` | 0 | 0 |
| `SplitQuotientAction106_StageStart` | 0 | 0 |
| `SplitQuotientAction107_StageWrite` | 0 | 0 |
| `SplitQuotientAction108_StageSync` | 0 | 0 |
| `SplitQuotientAction109_SweepStaging` | 0 | 0 |
| `SplitQuotientAction110_PlanStagedTxn` | 0 | 0 |
| `SplitQuotientAction111_StageQuorumDone` | 0 | 0 |
| `SplitQuotientAction112_PlaceStaged` | 0 | 0 |
| `SplitQuotientAction113_SIngestCrash` | 0 | 0 |
| `SplitQuotientAction114_StageCopy` | 0 | 0 |
| `SplitQuotientAction115_StageTopUp` | 0 | 0 |
