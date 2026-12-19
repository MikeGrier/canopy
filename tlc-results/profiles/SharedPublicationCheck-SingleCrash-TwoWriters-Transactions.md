# TLC profile summary -- SharedPublicationCheck-SingleCrash-TwoWriters-Transactions

- Configuration: `crates/canopy/spec/SharedPublicationCheck-SingleCrash-TwoWriters-Transactions.cfg`
- Specification: `crates/canopy/spec/SharedPublicationCheck.tla`
- Model fingerprint: `1e950daff1e15831626d042d976b0ed304cb9667537effa7830d3f74610cc95f`
- TLC: 1.8.0, `tla2tools.jar` SHA-256 `28DB9AEFB82351B746C3D87CFAB58A9C82AE704EBCC9EE7544B79E68462D6F1B`
- JDK: major 25 (`openjdk version "25.0.5.1" 2026-11-17 LTS`)
- Workers: 8; heap: 12 GB; depth bound: none
- Instruments: all; coverage every 30 min
- Started (UTC): 2026-12-15T17:15:45Z
- Source log: `.scratch/tlc/SharedPublicationCheck-SingleCrash-TwoWriters-Transactions.out`
- Sample interval: 50000 distinct states
- Samples: 18, kept outside the repository at `.scratch/tlc/profiles/SharedPublicationCheck-SingleCrash-TwoWriters-Transactions-samples.txt`
- TLC: fp 74 and seed 4751805416834460623 with 8 workers on 32 cores with 10923MB heap and 64MB offheap memory [pid: 58004] (Windows 11 10.0 amd64, Microsoft 25.0.5.1 64bit, MSBDiskFPSet, DiskStateQueue).
- TLC started: 2026-12-15 12:15:46

## Outcome

- Run complete: yes; outcome `PASS`
- States: 990099 distinct, 10914847 generated, 0 left on queue
- Search depth: 129

## Progress by depth

The last progress line TLC printed at each depth.

| Depth | Distinct | Queue | Generated | Generated/min | Time |
|---:|---:|---:|---:|---:|---|
| 19 | 2,277 | 1,060 | 19,540 | 19,540 | 2026-12-15 12:15:53 |
| 34 | 63,180 | 7,248 | 970,969 | 951,429 | 2026-12-15 12:16:53 |
| 48 | 162,587 | 13,726 | 1,874,222 | 903,253 | 2026-12-15 12:17:53 |
| 51 | 204,260 | 19,307 | 2,561,246 | 687,024 | 2026-12-15 12:18:53 |
| 53 | 242,226 | 20,034 | 3,239,630 | 678,384 | 2026-12-15 12:19:53 |
| 55 | 277,219 | 14,474 | 3,914,260 | 674,630 | 2026-12-15 12:20:53 |
| 60 | 348,063 | 13,441 | 4,557,344 | 643,084 | 2026-12-15 12:21:53 |
| 63 | 416,666 | 21,357 | 5,225,976 | 668,632 | 2026-12-15 12:22:53 |
| 65 | 461,960 | 25,890 | 5,909,291 | 683,315 | 2026-12-15 12:23:53 |
| 67 | 507,712 | 28,097 | 6,581,164 | 671,873 | 2026-12-15 12:24:53 |
| 69 | 554,729 | 25,400 | 7,251,901 | 670,737 | 2026-12-15 12:25:53 |
| 71 | 614,261 | 26,648 | 7,924,815 | 672,914 | 2026-12-15 12:26:53 |
| 74 | 680,937 | 24,324 | 8,583,782 | 658,967 | 2026-12-15 12:27:53 |
| 77 | 750,459 | 20,007 | 9,244,798 | 661,016 | 2026-12-15 12:28:53 |
| 82 | 832,810 | 15,032 | 9,856,915 | 612,117 | 2026-12-15 12:29:53 |
| 90 | 919,921 | 8,522 | 10,477,708 | 620,793 | 2026-12-15 12:30:53 |

## Latest coverage

Reported at 2026-12-15 12:31:38, ordered by distinct states.

| Action | Distinct | Generated |
|---|---:|---:|
| `WritesBounded` | 10,914,847 | 10,914,847 |
| `SplitReducedQuotientAction103_SCrash` | 207,240 | 2,831,822 |
| `SplitReducedQuotientAction026_PlanNodeRemoval` | 174,382 | 180,810 |
| `SplitReducedQuotientAction086_TxRen` | 66,966 | 66,984 |
| `SplitReducedQuotientAction087_TxSync` | 62,595 | 66,984 |
| `RecoveryRequest` | 39,086 | 117,646 |
| `SplitReducedQuotientAction011_Lock` | 35,180 | 35,287 |
| `SplitReducedQuotientAction007_SAdmit` | 29,961 | 73,358 |
| `SplitReducedQuotientAction004_TakeReaderS` | 29,943 | 73,358 |
| `SplitReducedQuotientAction005_DropGate` | 29,941 | 73,358 |
| `SplitReducedQuotientAction006_TakeWriterS` | 29,941 | 73,358 |
| `SplitReducedQuotientAction003_TakeGateS` | 29,933 | 73,358 |
| `SplitReducedQuotientAction002_BeginAttach` | 29,930 | 73,358 |
| `SplitReducedQuotientAction088_NodeRen` | 25,518 | 25,798 |
| `SplitReducedQuotientAction089_NodeSync` | 20,832 | 25,518 |
| `SplitReducedQuotientAction013_Record` | 17,716 | 36,250 |
| `SplitReducedQuotientAction044_SRunStart` | 15,556 | 15,562 |
| `SplitReducedQuotientAction061_CollSync` | 14,874 | 14,874 |
| `SplitReducedQuotientAction093_RbCollSync` | 10,995 | 11,064 |
| `SplitReducedQuotientAction079_TxBegin` | 9,608 | 15,008 |
| `SplitReducedQuotientAction030_SkipIng` | 7,425 | 7,462 |
| `SplitReducedQuotientAction031_SPrepare` | 6,639 | 10,644 |
| `SplitReducedQuotientAction029_SIngest` | 6,630 | 6,650 |
| `SplitReducedQuotientAction027_SBegin` | 6,570 | 12,162 |
| `SplitReducedQuotientAction025_PlanSwapCollision` | 6,534 | 188,160 |
| `SplitReducedQuotientAction024_PlanTxn` | 6,072 | 564,480 |
| `SplitReducedQuotientAction092_RbCollRead` | 5,744 | 5,816 |
| `SplitReducedQuotientAction046_RunUnitEnd` | 5,327 | 5,378 |
| `SplitReducedQuotientAction060_CollRead` | 4,957 | 4,958 |
| `SplitReducedQuotientAction091_RbBegin` | 4,792 | 4,884 |
| `SplitReducedQuotientAction094_RbCollRem` | 3,678 | 3,688 |
| `SplitReducedQuotientAction033_SEnd` | 3,654 | 3,780 |
| `SplitReducedQuotientAction042_Sweep` | 3,599 | 3,654 |
| `SplitReducedQuotientAction062_CollRem` | 3,475 | 4,958 |
| `SplitReducedQuotientAction090_NodeDone` | 2,888 | 2,888 |
| `SplitReducedQuotientAction023_Unlock` | 2,751 | 2,773 |
| `SplitReducedQuotientAction022_Release` | 2,750 | 2,903 |
| `SplitReducedQuotientAction001_Exit` | 2,412 | 117,646 |
| `SplitReducedQuotientAction057_IngSync` | 2,395 | 2,442 |
| `SplitReducedQuotientAction056_IngRen` | 2,378 | 2,442 |
| `SplitReducedQuotientAction009_Request` | 1,895 | 4,049 |
| `SplitReducedQuotientAction063_CollFsync` | 1,421 | 2,914 |
| `SplitReducedQuotientAction019_SBeginClose` | 1,276 | 1,423 |
| `SplitReducedQuotientAction047_SRecSwap1` | 1,216 | 1,816 |
| `SplitReducedQuotientAction020_EndClose` | 1,183 | 1,291 |
| `SplitReducedQuotientAction052_SRecEnd` | 1,172 | 2,892 |
| `SplitReducedQuotientAction054_SRecSweep` | 1,172 | 1,172 |
| `SplitReducedQuotientAction083_DirectoryCreate` | 1,152 | 1,152 |
| `SplitReducedQuotientAction084_DirectoryRename` | 1,152 | 1,152 |
| `SplitReducedQuotientAction082_DirectoryIntentSync` | 1,151 | 1,152 |
| `SplitReducedQuotientAction080_DirectoryIntentAppend` | 1,148 | 1,232 |
| `SplitReducedQuotientAction045_SRunEnd` | 934 | 953 |
| `SplitReducedQuotientAction048_DirectorySync` | 796 | 1,116 |
| `SplitReducedQuotientAction051_RecSwap2` | 624 | 1,216 |
| `SplitReducedQuotientAction043_Quiesce` | 576 | 787 |
| `SplitReducedQuotientAction017_SEndEmpty` | 503 | 12,348 |
| `SplitReducedQuotientAction015_EndOpen` | 292 | 294 |
| `SplitReducedQuotientAction014_BeginOpen` | 283 | 294 |
| `SplitReducedQuotientAction032_SAbort` | 280 | 3,096 |
| `SplitReducedQuotientAction067_StartScrub` | 278 | 294 |
| `SplitReducedQuotientAction068_ScrubList` | 276 | 281 |
| `SplitReducedQuotientAction095_RbCollFsync` | 242 | 2,030 |
| `SplitReducedQuotientAction053_SRunComplete` | 183 | 544 |
| `SplitReducedQuotientAction069_StartScrubVisit` | 13 | 13 |
| `SplitReducedQuotientAction106_ScrubVisit` | 13 | 13 |
| `SpInit` | 1 | 1 |
| `SplitReducedQuotientAction008_GiveUp` | 0 | 0 |
| `SplitReducedQuotientAction010_Withdraw` | 0 | 0 |
| `SplitReducedQuotientAction012_SetFence` | 0 | 7,641 |
| `SplitReducedQuotientAction016_OpenFails` | 0 | 0 |
| `SplitReducedQuotientAction018_SFailUnresolved` | 0 | 0 |
| `SplitReducedQuotientAction021_CloseFails` | 0 | 0 |
| `SplitReducedQuotientAction028_SReject` | 0 | 180,408 |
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
| `SplitReducedQuotientAction064_CollFails` | 0 | 0 |
| `SplitReducedQuotientAction065_StartPointerRepair` | 0 | 0 |
| `SplitReducedQuotientAction066_StartBlobRepair` | 0 | 0 |
| `SplitReducedQuotientAction070_ScrubFails` | 0 | 0 |
| `SplitReducedQuotientAction071_StartReportedRepair` | 0 | 0 |
| `SplitReducedQuotientAction072_ReportedDrain` | 0 | 0 |
| `SplitReducedQuotientAction073_ReportedRepairFails` | 0 | 0 |
| `SplitReducedQuotientAction074_ReportedRetry` | 0 | 0 |
| `SplitReducedQuotientAction075_RvCollRead` | 0 | 0 |
| `SplitReducedQuotientAction076_RvCollSync` | 0 | 0 |
| `SplitReducedQuotientAction077_RvCollRem` | 0 | 0 |
| `SplitReducedQuotientAction078_RvCollFsync` | 0 | 0 |
| `SplitReducedQuotientAction081_DirectoryIntentTorn` | 0 | 0 |
| `SplitReducedQuotientAction085_DirectoryResync` | 0 | 0 |
| `SplitReducedQuotientAction096_PointerDamage` | 0 | 0 |
| `SplitReducedQuotientAction097_BlobDamage` | 0 | 0 |
| `SplitReducedQuotientAction098_PointerRepairRead` | 0 | 0 |
| `SplitReducedQuotientAction099_PointerRepairRen` | 0 | 0 |
| `SplitReducedQuotientAction100_PointerRepairSync` | 0 | 0 |
| `SplitReducedQuotientAction101_BlobRepairRead` | 0 | 0 |
| `SplitReducedQuotientAction102_BlobRepairSync` | 0 | 0 |
| `SplitReducedQuotientAction104_Terminal` | 0 | 178,106 |
| `SplitReducedQuotientAction105_BlobRepairRen` | 0 | 0 |
| `SplitReducedQuotientAction107_StageStart` | 0 | 0 |
| `SplitReducedQuotientAction108_StageWrite` | 0 | 0 |
| `SplitReducedQuotientAction109_StageSync` | 0 | 0 |
| `SplitReducedQuotientAction110_SweepStaging` | 0 | 0 |
| `SplitReducedQuotientAction111_PlanStagedTxn` | 0 | 0 |
| `SplitReducedQuotientAction112_StageQuorumDone` | 0 | 0 |
| `SplitReducedQuotientAction113_PlaceStaged` | 0 | 0 |
| `SplitReducedQuotientAction114_SIngestTerminate` | 0 | 0 |
| `SplitReducedQuotientAction115_SIngestCrash` | 0 | 5,663,644 |
| `SplitReducedQuotientAction116_StageCopy` | 0 | 0 |
| `SplitReducedQuotientAction117_StageTopUp` | 0 | 0 |
