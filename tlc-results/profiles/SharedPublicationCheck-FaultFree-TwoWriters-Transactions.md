# TLC profile summary -- SharedPublicationCheck-FaultFree-TwoWriters-Transactions

- Configuration: `crates/canopy/spec/SharedPublicationCheck-FaultFree-TwoWriters-Transactions.cfg`
- Specification: `crates/canopy/spec/SharedPublicationCheck.tla`
- Model fingerprint: `2f4e4af30ffcfdf401266a8973ed40ec236a461a92d36440507bed3aa1b316a2`
- TLC: 1.8.0, `tla2tools.jar` SHA-256 `28DB9AEFB82351B746C3D87CFAB58A9C82AE704EBCC9EE7544B79E68462D6F1B`
- JDK: major 25 (`openjdk version "25.0.5.1" 2026-11-17 LTS`)
- Workers: 8; heap: 12 GB; depth bound: none
- Instruments: all; coverage every 5 min
- Started (UTC): 2026-12-14T16:26:20Z
- Source log: `.scratch/tlc/SharedPublicationCheck-FaultFree-TwoWriters-Transactions.out`
- Sample interval: 100000 distinct states
- Samples: 79, kept outside the repository at `.scratch/tlc/profiles/SharedPublicationCheck-FaultFree-TwoWriters-Transactions-samples.txt`
- TLC: fp 6 and seed 2197237408037715770 with 8 workers on 32 cores with 10923MB heap and 64MB offheap memory [pid: 50864] (Windows 11 10.0 amd64, Microsoft 25.0.5.1 64bit, MSBDiskFPSet, DiskStateQueue).
- TLC started: 2026-12-14 11:26:20

## Outcome

- Run complete: yes; outcome `PASS`
- States: 7920487 distinct, 21735373 generated, 0 left on queue
- Search depth: 163

## Progress by depth

The last progress line TLC printed at each depth.

| Depth | Distinct | Queue | Generated | Generated/min | Time |
|---:|---:|---:|---:|---:|---|
| 23 | 18,207 | 6,660 | 44,070 | 44,070 | 2026-12-14 11:26:24 |
| 42 | 386,592 | 23,491 | 1,134,635 | 1,090,565 | 2026-12-14 11:27:24 |
| 53 | 784,076 | 73,981 | 2,239,123 | 1,104,488 | 2026-12-14 11:28:24 |
| 57 | 1,158,396 | 95,449 | 3,363,057 | 1,123,934 | 2026-12-14 11:29:24 |
| 61 | 1,538,130 | 109,089 | 4,467,598 | 1,104,541 | 2026-12-14 11:30:24 |
| 64 | 1,933,693 | 150,458 | 5,578,808 | 1,111,210 | 2026-12-14 11:31:24 |
| 66 | 2,322,997 | 175,197 | 6,699,603 | 1,120,795 | 2026-12-14 11:32:24 |
| 68 | 2,692,573 | 164,047 | 7,813,546 | 1,113,943 | 2026-12-14 11:33:24 |
| 71 | 3,061,130 | 142,919 | 8,931,739 | 1,118,193 | 2026-12-14 11:34:24 |
| 73 | 3,453,913 | 143,850 | 10,023,115 | 1,091,376 | 2026-12-14 11:35:24 |
| 76 | 3,863,803 | 168,527 | 11,143,757 | 1,120,642 | 2026-12-14 11:36:24 |
| 78 | 4,273,376 | 194,680 | 12,275,580 | 1,131,823 | 2026-12-14 11:37:24 |
| 80 | 4,676,410 | 216,226 | 13,391,453 | 1,115,873 | 2026-12-14 11:38:24 |
| 82 | 5,048,350 | 204,846 | 14,480,029 | 1,088,576 | 2026-12-14 11:39:24 |
| 84 | 5,420,652 | 186,024 | 15,537,972 | 1,057,943 | 2026-12-14 11:40:24 |
| 86 | 5,806,322 | 160,273 | 16,587,420 | 1,049,448 | 2026-12-14 11:41:24 |
| 89 | 6,200,150 | 134,112 | 17,621,997 | 1,034,577 | 2026-12-14 11:42:24 |
| 92 | 6,614,942 | 107,686 | 18,676,732 | 1,054,735 | 2026-12-14 11:43:24 |
| 98 | 7,031,816 | 64,015 | 19,682,012 | 1,005,280 | 2026-12-14 11:44:25 |
| 112 | 7,466,629 | 23,923 | 20,525,925 | 843,913 | 2026-12-14 11:45:25 |
| 131 | 7,855,922 | 16,169 | 21,559,140 | 1,033,215 | 2026-12-14 11:46:25 |

## Latest coverage

Reported at 2026-12-14 11:46:36, ordered by distinct states.

| Action | Distinct | Generated |
|---|---:|---:|
| `WritesBounded` | 21,735,373 | 21,735,373 |
| `SplitQuotientAction015_SEndEmpty` | 1,877,201 | 1,890,846 |
| `SplitQuotientAction024_PlanNodeRemoval` | 1,761,929 | 1,769,970 |
| `SplitQuotientAction025_FinishNodePlan` | 1,732,323 | 1,769,970 |
| `SplitQuotientAction085_TxRen` | 380,950 | 380,972 |
| `SplitQuotientAction086_TxSync` | 369,581 | 380,972 |
| `SplitQuotientAction087_NodeRen` | 209,907 | 214,792 |
| `SplitQuotientAction088_NodeSync` | 175,045 | 209,916 |
| `SplitQuotientAction060_CollSync` | 140,764 | 140,772 |
| `SplitQuotientAction029_SkipIng` | 103,289 | 103,440 |
| `SplitQuotientAction092_RbCollSync` | 98,748 | 98,808 |
| `SplitQuotientAction026_SBegin` | 91,982 | 138,184 |
| `SplitQuotientAction030_SPrepare` | 90,500 | 150,804 |
| `SplitQuotientAction028_SIngest` | 90,485 | 90,532 |
| `SplitQuotientAction023_PlanSwapCollision` | 83,216 | 920,960 |
| `SplitQuotientAction091_RbCollRead` | 67,582 | 67,768 |
| `SplitQuotientAction022_PlanTxn` | 64,926 | 2,762,880 |
| `SplitQuotientAction090_RbBegin` | 57,111 | 57,328 |
| `SplitQuotientAction059_CollRead` | 46,923 | 46,924 |
| `RecoveryRequest` | 43,870 | 1,237,968 |
| `SplitQuotientAction032_SEnd` | 39,418 | 39,422 |
| `SplitQuotientAction041_Sweep` | 38,075 | 39,422 |
| `SplitQuotientAction061_CollRem` | 35,784 | 46,924 |
| `SplitQuotientAction093_RbCollRem` | 32,927 | 32,936 |
| `SplitQuotientAction055_IngRen` | 28,521 | 28,664 |
| `SplitQuotientAction056_IngSync` | 26,754 | 28,664 |
| `SplitQuotientAction009_Lock` | 24,400 | 25,296 |
| `SplitQuotientAction089_NodeDone` | 21,509 | 21,510 |
| `SplitQuotientAction021_Unlock` | 15,943 | 15,998 |
| `SplitQuotientAction020_Release` | 15,930 | 17,482 |
| `SplitQuotientAction001_Exit` | 15,481 | 1,237,968 |
| `SplitQuotientAction079_DirectoryIntentAppend` | 13,848 | 13,848 |
| `SplitQuotientAction082_DirectoryCreate` | 13,848 | 13,848 |
| `SplitQuotientAction083_DirectoryRename` | 13,848 | 13,848 |
| `SplitQuotientAction081_DirectoryIntentSync` | 13,847 | 13,848 |
| `SplitQuotientAction017_SBeginClose` | 12,167 | 1,903,788 |
| `SplitQuotientAction011_Record` | 11,766 | 25,296 |
| `SplitQuotientAction018_EndClose` | 11,415 | 12,214 |
| `SplitQuotientAction062_CollFsync` | 11,259 | 28,276 |
| `SplitQuotientAction044_SRunEnd` | 5,272 | 5,320 |
| `SplitQuotientAction031_SAbort` | 4,193 | 41,544 |
| `SplitQuotientAction008_Request` | 3,516 | 226,264 |
| `SplitQuotientAction042_Quiesce` | 3,497 | 5,704 |
| `SplitQuotientAction043_SRunStart` | 3,489 | 3,510 |
| `SplitQuotientAction045_RunUnitEnd` | 3,485 | 3,510 |
| `SplitQuotientAction013_EndOpen` | 2,877 | 2,878 |
| `SplitQuotientAction012_BeginOpen` | 2,802 | 2,878 |
| `SplitQuotientAction067_ScrubList` | 2,324 | 2,330 |
| `SplitQuotientAction066_StartScrub` | 2,320 | 2,878 |
| `SplitQuotientAction094_RbCollFsync` | 1,964 | 17,748 |
| `SplitQuotientAction068_StartScrubVisit` | 547 | 548 |
| `SplitQuotientAction105_ScrubVisit` | 547 | 548 |
| `SplitQuotientAction047_DirectorySync` | 525 | 526 |
| `SplitQuotientAction007_SAdmit` | 21 | 612,898 |
| `SplitQuotientAction006_TakeWriterS` | 11 | 612,898 |
| `SplitQuotientAction005_DropGate` | 9 | 612,898 |
| `SplitQuotientAction004_TakeReaderS` | 7 | 612,898 |
| `SplitQuotientAction002_BeginAttach` | 4 | 612,898 |
| `SplitQuotientAction003_TakeGateS` | 4 | 612,898 |
| `SpInit` | 1 | 1 |
| `SplitQuotientAction010_SetFence` | 0 | 0 |
| `SplitQuotientAction014_OpenFails` | 0 | 0 |
| `SplitQuotientAction016_SFailUnresolved` | 0 | 0 |
| `SplitQuotientAction019_CloseFails` | 0 | 0 |
| `SplitQuotientAction027_SReject` | 0 | 1,746,906 |
| `SplitQuotientAction033_ReadBefore` | 0 | 0 |
| `SplitQuotientAction034_ReadBefore2` | 0 | 0 |
| `SplitQuotientAction035_ObserveA` | 0 | 0 |
| `SplitQuotientAction036_ObserveB` | 0 | 0 |
| `SplitQuotientAction037_ReadAfter` | 0 | 0 |
| `SplitQuotientAction038_ReadAfter1` | 0 | 0 |
| `SplitQuotientAction039_ReadAfter2` | 0 | 0 |
| `SplitQuotientAction040_ReportedReadAfter` | 0 | 0 |
| `SplitQuotientAction046_SRecSwap1` | 0 | 0 |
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
| `SplitQuotientAction080_DirectoryIntentTorn` | 0 | 0 |
| `SplitQuotientAction084_DirectoryResync` | 0 | 0 |
| `SplitQuotientAction095_PointerDamage` | 0 | 0 |
| `SplitQuotientAction096_BlobDamage` | 0 | 0 |
| `SplitQuotientAction097_PointerRepairRead` | 0 | 0 |
| `SplitQuotientAction098_PointerRepairRen` | 0 | 0 |
| `SplitQuotientAction099_PointerRepairSync` | 0 | 0 |
| `SplitQuotientAction100_BlobRepairRead` | 0 | 0 |
| `SplitQuotientAction101_BlobRepairSync` | 0 | 0 |
| `SplitQuotientAction102_SCrash` | 0 | 0 |
| `SplitQuotientAction103_Terminal` | 0 | 1,834 |
| `SplitQuotientAction104_BlobRepairRen` | 0 | 0 |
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
