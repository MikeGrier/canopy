# TLC profile summary -- SharedPublicationCheck-DoubleFault-TwoWriters-Transactions

- Configuration: `crates/canopy/spec/SharedPublicationCheck-DoubleFault-TwoWriters-Transactions.cfg`
- Specification: `crates/canopy/spec/SharedPublicationCheck.tla`
- Model fingerprint: `e885c7f45ade7f7b3555fb3e4d5aa6aa8dcfec9e47992e994552e590d9ee949e`
- TLC: 1.8.0, `tla2tools.jar` SHA-256 `28DB9AEFB82351B746C3D87CFAB58A9C82AE704EBCC9EE7544B79E68462D6F1B`
- JDK: major 25 (`openjdk version "25.0.5.1" 2026-11-17 LTS`)
- Workers: 8; heap: 12 GB; depth bound: none
- Instruments: all; coverage every 30 min
- Started (UTC): 2026-12-15T20:26:32Z
- Source log: `.scratch/tlc/SharedPublicationCheck-DoubleFault-TwoWriters-Transactions.out`
- Sample interval: 100000 distinct states
- Samples: 24, kept outside the repository at `.scratch/tlc/profiles/SharedPublicationCheck-DoubleFault-TwoWriters-Transactions-samples.txt`
- TLC: fp 97 and seed -6951786747687415950 with 8 workers on 32 cores with 10923MB heap and 64MB offheap memory [pid: 42600] (Windows 11 10.0 amd64, Microsoft 25.0.5.1 64bit, MSBDiskFPSet, DiskStateQueue).
- TLC started: 2026-12-15 15:26:33

## Outcome

- Run complete: yes; outcome `PASS`
- States: 3020394 distinct, 6988695 generated, 0 left on queue
- Search depth: 128

## Progress by depth

The last progress line TLC printed at each depth.

| Depth | Distinct | Queue | Generated | Generated/min | Time |
|---:|---:|---:|---:|---:|---|
| 25 | 2,324 | 864 | 10,199 | 10,199 | 2026-12-15 15:26:41 |
| 53 | 148,697 | 20,603 | 551,792 | 541,593 | 2026-12-15 15:27:41 |
| 59 | 284,142 | 23,847 | 1,097,540 | 545,748 | 2026-12-15 15:28:41 |
| 63 | 432,816 | 52,144 | 1,641,959 | 544,419 | 2026-12-15 15:29:41 |
| 65 | 588,971 | 55,474 | 2,170,315 | 528,356 | 2026-12-15 15:30:41 |
| 68 | 757,739 | 73,635 | 2,705,410 | 535,095 | 2026-12-15 15:31:41 |
| 70 | 935,248 | 75,541 | 3,229,997 | 524,587 | 2026-12-15 15:32:41 |
| 73 | 1,142,380 | 77,050 | 3,712,963 | 482,966 | 2026-12-15 15:33:41 |
| 76 | 1,369,120 | 82,785 | 4,167,968 | 455,005 | 2026-12-15 15:34:41 |
| 78 | 1,585,872 | 82,975 | 4,579,875 | 411,907 | 2026-12-15 15:35:41 |
| 81 | 1,828,855 | 81,569 | 5,000,968 | 421,093 | 2026-12-15 15:36:41 |
| 84 | 2,076,485 | 76,193 | 5,418,001 | 417,033 | 2026-12-15 15:37:41 |
| 88 | 2,319,643 | 67,362 | 5,821,029 | 403,028 | 2026-12-15 15:38:41 |
| 91 | 2,549,722 | 53,564 | 6,206,966 | 385,937 | 2026-12-15 15:39:41 |
| 97 | 2,786,561 | 34,098 | 6,601,299 | 394,333 | 2026-12-15 15:40:41 |

## Latest coverage

Reported at 2026-12-15 15:41:40, ordered by distinct states.

| Action | Distinct | Generated |
|---|---:|---:|
| `WritesBounded` | 6,988,695 | 6,988,695 |
| `SplitReducedQuotientAction086_TxRen` | 412,441 | 433,856 |
| `SplitReducedQuotientAction087_TxSync` | 382,721 | 413,116 |
| `SplitReducedQuotientAction026_PlanNodeRemoval` | 361,258 | 364,080 |
| `SplitReducedQuotientAction011_Lock` | 194,239 | 202,026 |
| `RecoveryRequest` | 142,893 | 712,140 |
| `SplitReducedQuotientAction088_NodeRen` | 141,280 | 149,034 |
| `SplitReducedQuotientAction001_Exit` | 131,991 | 712,140 |
| `SplitReducedQuotientAction022_Release` | 128,901 | 129,162 |
| `SplitReducedQuotientAction023_Unlock` | 128,896 | 128,932 |
| `SplitReducedQuotientAction013_Record` | 128,716 | 386,474 |
| `SplitReducedQuotientAction044_SRunStart` | 124,569 | 125,830 |
| `SplitReducedQuotientAction089_NodeSync` | 113,436 | 141,372 |
| `SplitReducedQuotientAction018_SFailUnresolved` | 101,453 | 243,192 |
| `SplitReducedQuotientAction079_TxBegin` | 96,113 | 160,140 |
| `SplitReducedQuotientAction046_RunUnitEnd` | 29,755 | 30,082 |
| `SplitReducedQuotientAction061_CollSync` | 25,301 | 25,302 |
| `SplitReducedQuotientAction030_SkipIng` | 19,080 | 19,084 |
| `SplitReducedQuotientAction093_RbCollSync` | 17,299 | 17,316 |
| `SplitReducedQuotientAction027_SBegin` | 16,999 | 30,992 |
| `SplitReducedQuotientAction031_SPrepare` | 16,456 | 27,584 |
| `SplitReducedQuotientAction029_SIngest` | 16,455 | 16,456 |
| `SplitReducedQuotientAction090_NodeDone` | 13,900 | 13,910 |
| `SplitReducedQuotientAction025_PlanSwapCollision` | 13,080 | 378,880 |
| `SplitReducedQuotientAction064_CollFails` | 12,724 | 46,896 |
| `SplitReducedQuotientAction048_DirectorySync` | 12,137 | 16,282 |
| `SplitReducedQuotientAction092_RbCollRead` | 12,131 | 12,156 |
| `SplitReducedQuotientAction024_PlanTxn` | 12,051 | 1,136,640 |
| `SplitReducedQuotientAction091_RbBegin` | 10,369 | 10,408 |
| `SplitReducedQuotientAction075_RvCollRead` | 9,594 | 9,648 |
| `SplitReducedQuotientAction060_CollRead` | 8,434 | 8,434 |
| `SplitReducedQuotientAction076_RvCollSync` | 7,833 | 7,836 |
| `SplitReducedQuotientAction033_SEnd` | 6,705 | 7,108 |
| `SplitReducedQuotientAction042_Sweep` | 6,561 | 6,706 |
| `SplitReducedQuotientAction080_DirectoryIntentAppend` | 6,110 | 6,928 |
| `SplitReducedQuotientAction047_SRecSwap1` | 6,000 | 8,966 |
| `SplitReducedQuotientAction082_DirectoryIntentSync` | 5,840 | 6,112 |
| `SplitReducedQuotientAction019_SBeginClose` | 5,838 | 15,185 |
| `SplitReducedQuotientAction083_DirectoryCreate` | 5,838 | 5,840 |
| `SplitReducedQuotientAction084_DirectoryRename` | 5,838 | 5,840 |
| `SplitReducedQuotientAction020_EndClose` | 5,609 | 5,842 |
| `SplitReducedQuotientAction062_CollRem` | 5,457 | 8,434 |
| `SplitReducedQuotientAction056_IngRen` | 5,185 | 5,204 |
| `SplitReducedQuotientAction045_SRunEnd` | 4,661 | 4,756 |
| `SplitReducedQuotientAction057_IngSync` | 4,610 | 5,204 |
| `SplitReducedQuotientAction094_RbCollRem` | 4,307 | 5,772 |
| `SplitReducedQuotientAction043_Quiesce` | 4,178 | 4,640 |
| `SplitReducedQuotientAction051_RecSwap2` | 3,156 | 6,000 |
| `SplitReducedQuotientAction052_SRecEnd` | 3,156 | 6,312 |
| `SplitReducedQuotientAction054_SRecSweep` | 3,156 | 3,156 |
| `SplitReducedQuotientAction077_RvCollRem` | 1,959 | 2,612 |
| `SplitReducedQuotientAction063_CollFsync` | 1,641 | 4,726 |
| `SplitReducedQuotientAction017_SEndEmpty` | 1,151 | 24,869 |
| `SplitReducedQuotientAction095_RbCollFsync` | 916 | 2,704 |
| `SplitReducedQuotientAction009_Request` | 899 | 1,724 |
| `SplitReducedQuotientAction053_SRunComplete` | 855 | 1,724 |
| `SplitReducedQuotientAction078_RvCollFsync` | 843 | 1,950 |
| `SplitReducedQuotientAction032_SAbort` | 797 | 7,156 |
| `SplitReducedQuotientAction015_EndOpen` | 604 | 605 |
| `SplitReducedQuotientAction067_StartScrub` | 587 | 592 |
| `SplitReducedQuotientAction068_ScrubList` | 587 | 587 |
| `SplitReducedQuotientAction014_BeginOpen` | 575 | 605 |
| `SplitReducedQuotientAction085_DirectoryResync` | 187 | 408 |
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
| `SplitReducedQuotientAction081_DirectoryIntentTorn` | 0 | 2,448 |
| `SplitReducedQuotientAction096_PointerDamage` | 0 | 0 |
| `SplitReducedQuotientAction097_BlobDamage` | 0 | 0 |
| `SplitReducedQuotientAction098_PointerRepairRead` | 0 | 0 |
| `SplitReducedQuotientAction099_PointerRepairRen` | 0 | 0 |
| `SplitReducedQuotientAction100_PointerRepairSync` | 0 | 0 |
| `SplitReducedQuotientAction101_BlobRepairRead` | 0 | 0 |
| `SplitReducedQuotientAction102_BlobRepairSync` | 0 | 0 |
| `SplitReducedQuotientAction103_SCrash` | 0 | 0 |
| `SplitReducedQuotientAction104_Terminal` | 0 | 43,098 |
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
