# TLC profile summary -- SharedPublicationCheck-SingleFault-TwoWriters-Transactions

- Configuration: `crates/canopy/spec/SharedPublicationCheck-SingleFault-TwoWriters-Transactions.cfg`
- Specification: `crates/canopy/spec/SharedPublicationCheck.tla`
- Model fingerprint: `5e54600a2f7edb6afec0377210f286f51ca022e92a8ad8b7b9c2dbf3f71d8a87`
- TLC: 1.8.0, `tla2tools.jar` SHA-256 `28DB9AEFB82351B746C3D87CFAB58A9C82AE704EBCC9EE7544B79E68462D6F1B`
- JDK: major 25 (`openjdk version "25.0.5.1" 2026-11-17 LTS`)
- Workers: 8; heap: 12 GB; depth bound: none
- Instruments: all; coverage every 5 min
- Started (UTC): 2026-12-15T05:24:58Z
- Source log: `.scratch/tlc/SharedPublicationCheck-SingleFault-TwoWriters-Transactions.out`
- Sample interval: 50000 distinct states
- Samples: 21, kept outside the repository at `.scratch/tlc/profiles/SharedPublicationCheck-SingleFault-TwoWriters-Transactions-samples.txt`
- TLC: fp 122 and seed -9001812199640336638 with 8 workers on 32 cores with 10923MB heap and 64MB offheap memory [pid: 60136] (Windows 11 10.0 amd64, Microsoft 25.0.5.1 64bit, MSBDiskFPSet, DiskStateQueue).
- TLC started: 2026-12-15 00:24:59

## Outcome

- Run complete: yes; outcome `PASS`
- States: 1289384 distinct, 3949447 generated, 0 left on queue
- Search depth: 128

## Progress by depth

The last progress line TLC printed at each depth.

| Depth | Distinct | Queue | Generated | Generated/min | Time |
|---:|---:|---:|---:|---:|---|
| 27 | 3,256 | 859 | 14,446 | 14,446 | 2026-12-15 00:25:06 |
| 54 | 154,803 | 21,610 | 604,551 | 590,105 | 2026-12-15 00:26:06 |
| 61 | 296,227 | 27,157 | 1,197,742 | 593,191 | 2026-12-15 00:27:06 |
| 65 | 432,142 | 33,590 | 1,812,707 | 614,965 | 2026-12-15 00:28:06 |
| 68 | 579,271 | 46,301 | 2,407,770 | 595,063 | 2026-12-15 00:29:06 |
| 73 | 739,280 | 32,891 | 2,965,535 | 557,765 | 2026-12-15 00:30:06 |
| 80 | 950,167 | 24,460 | 3,429,098 | 463,563 | 2026-12-15 00:31:10 |
| 95 | 1,198,578 | 11,286 | 3,812,672 | 383,574 | 2026-12-15 00:32:10 |

## Latest coverage

Reported at 2026-12-15 00:32:33, ordered by distinct states.

| Action | Distinct | Generated |
|---|---:|---:|
| `WritesBounded` | 3,949,447 | 3,949,447 |
| `SplitReducedQuotientAction026_PlanNodeRemoval` | 361,038 | 364,080 |
| `SplitReducedQuotientAction086_TxRen` | 144,130 | 149,320 |
| `SplitReducedQuotientAction087_TxSync` | 136,006 | 144,176 |
| `SplitReducedQuotientAction088_NodeRen` | 56,257 | 58,470 |
| `SplitReducedQuotientAction011_Lock` | 49,387 | 50,578 |
| `SplitReducedQuotientAction089_NodeSync` | 46,287 | 56,268 |
| `RecoveryRequest` | 34,685 | 326,778 |
| `SplitReducedQuotientAction013_Record` | 31,084 | 91,200 |
| `SplitReducedQuotientAction001_Exit` | 31,043 | 326,778 |
| `SplitReducedQuotientAction023_Unlock` | 30,590 | 30,640 |
| `SplitReducedQuotientAction022_Release` | 30,564 | 30,870 |
| `SplitReducedQuotientAction044_SRunStart` | 27,190 | 27,278 |
| `SplitReducedQuotientAction061_CollSync` | 25,299 | 25,302 |
| `SplitReducedQuotientAction018_SFailUnresolved` | 21,404 | 43,122 |
| `SplitReducedQuotientAction079_TxBegin` | 20,663 | 32,376 |
| `SplitReducedQuotientAction030_SkipIng` | 19,070 | 19,084 |
| `SplitReducedQuotientAction093_RbCollSync` | 17,313 | 17,316 |
| `SplitReducedQuotientAction027_SBegin` | 16,986 | 30,992 |
| `SplitReducedQuotientAction029_SIngest` | 16,456 | 16,456 |
| `SplitReducedQuotientAction031_SPrepare` | 16,455 | 27,584 |
| `SplitReducedQuotientAction025_PlanSwapCollision` | 12,550 | 378,880 |
| `SplitReducedQuotientAction092_RbCollRead` | 12,149 | 12,156 |
| `SplitReducedQuotientAction024_PlanTxn` | 12,023 | 1,136,640 |
| `SplitReducedQuotientAction091_RbBegin` | 10,391 | 10,408 |
| `SplitReducedQuotientAction060_CollRead` | 8,434 | 8,434 |
| `SplitReducedQuotientAction046_RunUnitEnd` | 7,726 | 7,754 |
| `SplitReducedQuotientAction033_SEnd` | 6,706 | 7,108 |
| `SplitReducedQuotientAction042_Sweep` | 6,563 | 6,706 |
| `SplitReducedQuotientAction090_NodeDone` | 5,797 | 5,798 |
| `SplitReducedQuotientAction062_CollRem` | 5,455 | 8,434 |
| `SplitReducedQuotientAction056_IngRen` | 5,195 | 5,204 |
| `SplitReducedQuotientAction057_IngSync` | 4,621 | 5,204 |
| `SplitReducedQuotientAction064_CollFails` | 4,504 | 11,640 |
| `SplitReducedQuotientAction094_RbCollRem` | 4,308 | 5,772 |
| `SplitReducedQuotientAction019_SBeginClose` | 3,526 | 6,965 |
| `SplitReducedQuotientAction020_EndClose` | 3,318 | 3,538 |
| `SplitReducedQuotientAction080_DirectoryIntentAppend` | 2,984 | 3,104 |
| `SplitReducedQuotientAction082_DirectoryIntentSync` | 2,944 | 2,984 |
| `SplitReducedQuotientAction083_DirectoryCreate` | 2,944 | 2,944 |
| `SplitReducedQuotientAction084_DirectoryRename` | 2,944 | 2,944 |
| `SplitReducedQuotientAction045_SRunEnd` | 2,687 | 2,704 |
| `SplitReducedQuotientAction076_RvCollSync` | 2,505 | 2,508 |
| `SplitReducedQuotientAction075_RvCollRead` | 2,440 | 2,446 |
| `SplitReducedQuotientAction043_Quiesce` | 1,846 | 2,336 |
| `SplitReducedQuotientAction048_DirectorySync` | 1,842 | 2,442 |
| `SplitReducedQuotientAction047_SRecSwap1` | 1,752 | 2,622 |
| `SplitReducedQuotientAction063_CollFsync` | 1,639 | 4,726 |
| `SplitReducedQuotientAction017_SEndEmpty` | 1,145 | 24,869 |
| `SplitReducedQuotientAction095_RbCollFsync` | 916 | 2,704 |
| `SplitReducedQuotientAction009_Request` | 907 | 1,724 |
| `SplitReducedQuotientAction051_RecSwap2` | 900 | 1,752 |
| `SplitReducedQuotientAction052_SRecEnd` | 900 | 1,800 |
| `SplitReducedQuotientAction054_SRecSweep` | 900 | 900 |
| `SplitReducedQuotientAction032_SAbort` | 798 | 7,156 |
| `SplitReducedQuotientAction077_RvCollRem` | 627 | 836 |
| `SplitReducedQuotientAction015_EndOpen` | 603 | 605 |
| `SplitReducedQuotientAction067_StartScrub` | 587 | 592 |
| `SplitReducedQuotientAction068_ScrubList` | 587 | 587 |
| `SplitReducedQuotientAction014_BeginOpen` | 570 | 605 |
| `SplitReducedQuotientAction078_RvCollFsync` | 398 | 618 |
| `SplitReducedQuotientAction053_SRunComplete` | 296 | 540 |
| `SplitReducedQuotientAction085_DirectoryResync` | 33 | 60 |
| `SplitReducedQuotientAction007_SAdmit` | 20 | 37 |
| `SplitReducedQuotientAction006_TakeWriterS` | 6 | 37 |
| `SplitReducedQuotientAction005_DropGate` | 5 | 37 |
| `SplitReducedQuotientAction069_StartScrubVisit` | 5 | 5 |
| `SplitReducedQuotientAction070_ScrubFails` | 5 | 5 |
| `SplitReducedQuotientAction106_ScrubVisit` | 5 | 5 |
| `SplitReducedQuotientAction004_TakeReaderS` | 4 | 37 |
| `SplitReducedQuotientAction003_TakeGateS` | 3 | 37 |
| `SplitReducedQuotientAction002_BeginAttach` | 2 | 37 |
| `SpInit` | 1 | 1 |
| `SplitReducedQuotientAction008_GiveUp` | 0 | 0 |
| `SplitReducedQuotientAction010_Withdraw` | 0 | 0 |
| `SplitReducedQuotientAction012_SetFence` | 0 | 0 |
| `SplitReducedQuotientAction016_OpenFails` | 0 | 0 |
| `SplitReducedQuotientAction021_CloseFails` | 0 | 0 |
| `SplitReducedQuotientAction028_SReject` | 0 | 356,768 |
| `SplitReducedQuotientAction034_ReadBefore` | 0 | 0 |
| `SplitReducedQuotientAction035_ReadBefore2` | 0 | 0 |
| `SplitReducedQuotientAction036_ObserveA` | 0 | 0 |
| `SplitReducedQuotientAction037_ObserveB` | 0 | 0 |
| `SplitReducedQuotientAction038_ReadAfter` | 0 | 0 |
| `SplitReducedQuotientAction039_ReadAfter1` | 0 | 0 |
| `SplitReducedQuotientAction040_ReadAfter2` | 0 | 0 |
| `SplitReducedQuotientAction041_ReportedReadAfter` | 0 | 0 |
| `SplitReducedQuotientAction049_DirectoryClear` | 0 | 0 |
| `SplitReducedQuotientAction050_DirectoryClearSync` | 0 | 0 |
| `SplitReducedQuotientAction055_STerminate` | 0 | 0 |
| `SplitReducedQuotientAction058_PtrRen` | 0 | 0 |
| `SplitReducedQuotientAction059_PtrSync` | 0 | 0 |
| `SplitReducedQuotientAction065_StartPointerRepair` | 0 | 0 |
| `SplitReducedQuotientAction066_StartBlobRepair` | 0 | 0 |
| `SplitReducedQuotientAction071_StartReportedRepair` | 0 | 0 |
| `SplitReducedQuotientAction072_ReportedDrain` | 0 | 0 |
| `SplitReducedQuotientAction073_ReportedRepairFails` | 0 | 0 |
| `SplitReducedQuotientAction074_ReportedRetry` | 0 | 0 |
| `SplitReducedQuotientAction081_DirectoryIntentTorn` | 0 | 360 |
| `SplitReducedQuotientAction096_PointerDamage` | 0 | 0 |
| `SplitReducedQuotientAction097_BlobDamage` | 0 | 0 |
| `SplitReducedQuotientAction098_PointerRepairRead` | 0 | 0 |
| `SplitReducedQuotientAction099_PointerRepairRen` | 0 | 0 |
| `SplitReducedQuotientAction100_PointerRepairSync` | 0 | 0 |
| `SplitReducedQuotientAction101_BlobRepairRead` | 0 | 0 |
| `SplitReducedQuotientAction102_BlobRepairSync` | 0 | 0 |
| `SplitReducedQuotientAction103_SCrash` | 0 | 0 |
| `SplitReducedQuotientAction104_Terminal` | 0 | 10,334 |
| `SplitReducedQuotientAction105_BlobRepairRen` | 0 | 0 |
| `SplitReducedQuotientAction107_StageStart` | 0 | 0 |
| `SplitReducedQuotientAction108_StageWrite` | 0 | 0 |
| `SplitReducedQuotientAction109_StageSync` | 0 | 0 |
| `SplitReducedQuotientAction110_SweepStaging` | 0 | 0 |
| `SplitReducedQuotientAction111_PlanStagedTxn` | 0 | 0 |
| `SplitReducedQuotientAction112_StageQuorumDone` | 0 | 0 |
| `SplitReducedQuotientAction113_PlaceStaged` | 0 | 0 |
| `SplitReducedQuotientAction114_SIngestTerminate` | 0 | 0 |
| `SplitReducedQuotientAction115_SIngestCrash` | 0 | 0 |
| `SplitReducedQuotientAction116_StageCopy` | 0 | 0 |
| `SplitReducedQuotientAction117_StageTopUp` | 0 | 0 |
