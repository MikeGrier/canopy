# TLC profile summary -- SharedPublicationCheck-Est-HealthyTransactions-P1

- Configuration: `.scratch/tlc/estimate/SharedPublicationCheck-Est-HealthyTransactions-P1.cfg`
- Specification: `crates/canopy/spec/SharedPublicationCheck.tla`
- Model fingerprint: `cd5670be10273381ef6f96107f7c351bf2b2483c48261cd9b560eed94a232ac5`
- TLC: 1.8.0, `tla2tools.jar` SHA-256 `DF7CEF5D37BCCA879817424C001696E07FD094D68A72690449AF3045FD972469`
- JDK: major 25 (`openjdk version "25.0.5.1" 2026-11-17 LTS`)
- Workers: 16; heap: 34 GB; depth bound: none
- Instruments: coverage; coverage every 10 min
- Started (UTC): 2026-12-07T01:30:45Z
- Source log: `.scratch/tlc/SharedPublicationCheck-Est-HealthyTransactions-P1.out`
- Sample interval: 10000 distinct states
- Samples: 0, kept outside the repository at `.scratch/tlc/profiles/SharedPublicationCheck-HealthyTransactions-OneProcess-coverage-samples.txt`
- TLC: fp 1 and seed 8471670112742811362 with 16 workers on 16 cores with 30948MB heap and 64MB offheap memory [pid: 51888] (Windows 11 10.0 amd64, Microsoft 25.0.5.1 64bit, MSBDiskFPSet, DiskStateQueue).
- TLC started: 2026-12-06 20:30:46

## Outcome

- Run complete: yes; outcome `PASS`
- States: 1845216 distinct, 3357277 generated, 0 left on queue
- Search depth: 217

## Progress by depth

The last progress line TLC printed at each depth.

| Depth | Distinct | Queue | Generated | Generated/min | Time |
|---:|---:|---:|---:|---:|---|
| 35 | 11,956 | 1,115 | 21,908 | 21,908 | 2026-12-06 20:30:50 |
| 74 | 552,730 | 28,021 | 1,005,238 | 983,330 | 2026-12-06 20:31:50 |
| 95 | 1,140,560 | 27,897 | 2,017,074 | 1,011,836 | 2026-12-06 20:32:50 |
| 127 | 1,642,271 | 8,206 | 2,964,694 | 947,620 | 2026-12-06 20:33:50 |

## Latest coverage

Reported at 2026-12-06 20:34:18, ordered by distinct states.

| Action | Distinct | Generated |
|---|---:|---:|
| `WritesBounded` | 3,215,751 | 3,357,277 |
| `SplitQuotientAction020_Release` | 147,270 | 242,575 |
| `SplitQuotientAction009_Lock` | 145,380 | 145,380 |
| `RecoveryRequest` | 143,453 | 143,453 |
| `SplitQuotientAction001_Exit` | 143,453 | 143,453 |
| `SplitQuotientAction021_Unlock` | 143,452 | 147,270 |
| `SplitQuotientAction104_TxRen` | 142,038 | 152,258 |
| `SplitQuotientAction105_TxSync` | 128,880 | 142,038 |
| `SplitQuotientAction011_Record` | 120,882 | 288,045 |
| `SplitQuotientAction044_SRunStart` | 117,574 | 117,574 |
| `SplitQuotientAction015_SEndEmpty` | 76,862 | 76,870 |
| `SplitQuotientAction024_PlanNodeRemoval` | 71,955 | 71,955 |
| `SplitQuotientAction025_FinishNodePlan` | 69,251 | 71,955 |
| `SplitQuotientAction046_RunUnitEnd` | 63,137 | 63,321 |
| `SplitQuotientAction075_RvRecSync` | 48,882 | 48,882 |
| `SplitQuotientAction097_TxBegin` | 41,422 | 67,598 |
| `SplitQuotientAction058_SRecStop` | 29,532 | 570,782 |
| `SplitQuotientAction106_NodeRen` | 27,018 | 29,372 |
| `SplitQuotientAction074_RvBegin` | 24,441 | 24,441 |
| `SplitQuotientAction107_NodeSync` | 21,412 | 27,018 |
| `SplitQuotientAction016_SFailUnresolved` | 15,808 | 38,576 |
| `SplitQuotientAction094_RvCollSync` | 13,116 | 13,116 |
| `SplitQuotientAction093_RvCollRead` | 10,036 | 10,036 |
| `SplitQuotientAction053_SRecEnd` | 6,786 | 10,150 |
| `SplitQuotientAction055_SRecSweep` | 6,786 | 6,786 |
| `SplitQuotientAction031_SPrepareFails` | 5,372 | 5,372 |
| `SplitQuotientAction073_CollFails` | 4,628 | 6,908 |
| `SplitQuotientAction109_RbBegin` | 4,474 | 7,160 |
| `SplitQuotientAction023_PlanSwapCollision` | 4,344 | 37,440 |
| `SplitQuotientAction111_RbCollSync` | 4,056 | 4,056 |
| `SplitQuotientAction070_CollSync` | 3,726 | 3,726 |
| `SplitQuotientAction095_RvCollRem` | 3,474 | 4,372 |
| `SplitQuotientAction029_SkipIng` | 3,214 | 3,214 |
| `SplitQuotientAction098_DirectoryIntentAppend` | 3,116 | 9,116 |
| `SplitQuotientAction022_PlanTxn` | 3,040 | 112,320 |
| `SplitQuotientAction026_SBegin` | 2,904 | 5,766 |
| `SplitQuotientAction114_RbCollFails` | 2,884 | 8,906 |
| `SplitQuotientAction110_RbCollRead` | 2,704 | 2,704 |
| `SplitQuotientAction028_SIngest` | 2,686 | 2,686 |
| `SplitQuotientAction030_SPrepare` | 2,686 | 4,514 |
| `SplitQuotientAction108_NodeDone` | 2,546 | 2,546 |
| `SplitQuotientAction008_Request` | 1,927 | 143,453 |
| `SplitQuotientAction054_SRecReset` | 1,759 | 6,726 |
| `SplitQuotientAction056_RecCount` | 1,759 | 1,759 |
| `SplitQuotientAction057_RecClear` | 1,759 | 1,759 |
| `SplitQuotientAction100_DirectoryIntentSync` | 1,500 | 3,116 |
| `SplitQuotientAction101_DirectoryCreate` | 1,500 | 1,500 |
| `SplitQuotientAction102_DirectoryRename` | 1,500 | 1,500 |
| `SplitQuotientAction103_DirectoryResync` | 1,384 | 1,500 |
| `SplitQuotientAction048_SRecSwap1` | 1,356 | 2,034 |
| `SplitQuotientAction069_CollRead` | 1,242 | 1,242 |
| `SplitQuotientAction033_SEnd` | 1,080 | 1,080 |
| `SplitQuotientAction112_RbCollRem` | 1,058 | 1,352 |
| `SplitQuotientAction049_DirectorySync` | 1,044 | 1,044 |
| `SplitQuotientAction050_DirectoryClear` | 1,044 | 2,088 |
| `SplitQuotientAction042_Sweep` | 986 | 1,080 |
| `SplitQuotientAction017_SBeginClose` | 903 | 81,736 |
| `SplitQuotientAction019_CloseFails` | 903 | 903 |
| `SplitQuotientAction061_IngRen` | 894 | 894 |
| `SplitQuotientAction018_EndClose` | 859 | 903 |
| `SplitQuotientAction071_CollRem` | 782 | 1,242 |
| `SplitQuotientAction045_SRunEnd` | 759 | 760 |
| `SplitQuotientAction096_RvCollFsync` | 738 | 1,534 |
| `SplitQuotientAction051_DirectoryClearSync` | 696 | 1,044 |
| `SplitQuotientAction052_RecSwap2` | 678 | 1,356 |
| `SplitQuotientAction062_IngSync` | 676 | 894 |
| `SplitQuotientAction043_Quiesce` | 629 | 750 |
| `SplitQuotientAction072_CollFsync` | 292 | 698 |
| `SplitQuotientAction113_RbCollFsync` | 176 | 794 |
| `SplitQuotientAction032_SAbort` | 126 | 3,562 |
| `SplitQuotientAction012_BeginOpen` | 117 | 117 |
| `SplitQuotientAction013_EndOpen` | 117 | 117 |
| `SplitQuotientAction084_StartScrub` | 116 | 117 |
| `SplitQuotientAction085_ScrubList` | 116 | 116 |
| `SplitQuotientAction014_OpenFails` | 51 | 117 |
| `SpInit` | 1 | 1 |
| `SplitQuotientAction002_BeginAttach` | 1 | 1 |
| `SplitQuotientAction003_TakeGateS` | 1 | 1 |
| `SplitQuotientAction004_TakeReaderS` | 1 | 1 |
| `SplitQuotientAction005_DropGate` | 1 | 1 |
| `SplitQuotientAction006_TakeWriterS` | 1 | 1 |
| `SplitQuotientAction007_SAdmit` | 1 | 1 |
| `SplitQuotientAction086_StartScrubVisit` | 1 | 1 |
| `SplitQuotientAction087_ScrubVisit` | 1 | 1 |
| `SplitQuotientAction088_ScrubFails` | 1 | 1 |
| `SplitQuotientAction010_SetFence` | 0 | 0 |
| `SplitQuotientAction027_SReject` | 0 | 70,869 |
| `SplitQuotientAction034_ReadBefore` | 0 | 0 |
| `SplitQuotientAction035_ReadBefore2` | 0 | 0 |
| `SplitQuotientAction036_ObserveA` | 0 | 0 |
| `SplitQuotientAction037_ObserveB` | 0 | 0 |
| `SplitQuotientAction038_ReadAfter` | 0 | 0 |
| `SplitQuotientAction039_ReadAfter1` | 0 | 0 |
| `SplitQuotientAction040_ReadAfter2` | 0 | 0 |
| `SplitQuotientAction041_ReportedReadAfter` | 0 | 0 |
| `SplitQuotientAction047_RecWhole` | 0 | 0 |
| `SplitQuotientAction059_STerminate` | 0 | 0 |
| `SplitQuotientAction060_Pick` | 0 | 0 |
| `SplitQuotientAction063_RecWrite` | 0 | 0 |
| `SplitQuotientAction064_RecSync` | 0 | 0 |
| `SplitQuotientAction065_PtrRen` | 0 | 0 |
| `SplitQuotientAction066_PtrSync` | 0 | 0 |
| `SplitQuotientAction067_RecClr` | 0 | 0 |
| `SplitQuotientAction068_RecClrSync` | 0 | 0 |
| `SplitQuotientAction076_RvRen` | 0 | 0 |
| `SplitQuotientAction077_RvSync` | 0 | 0 |
| `SplitQuotientAction078_RvClr` | 0 | 0 |
| `SplitQuotientAction079_RvClrSync` | 0 | 0 |
| `SplitQuotientAction080_RsRen` | 0 | 0 |
| `SplitQuotientAction081_RsSync` | 0 | 0 |
| `SplitQuotientAction082_StartPointerRepair` | 0 | 0 |
| `SplitQuotientAction083_StartBlobRepair` | 0 | 0 |
| `SplitQuotientAction089_StartReportedRepair` | 0 | 0 |
| `SplitQuotientAction090_ReportedDrain` | 0 | 0 |
| `SplitQuotientAction091_ReportedRepairFails` | 0 | 0 |
| `SplitQuotientAction092_ReportedRetry` | 0 | 0 |
| `SplitQuotientAction099_DirectoryIntentTorn` | 0 | 348 |
| `SplitQuotientAction115_PointerDamage` | 0 | 0 |
| `SplitQuotientAction116_BlobDamage` | 0 | 0 |
| `SplitQuotientAction117_PointerRepairRead` | 0 | 0 |
| `SplitQuotientAction118_PointerRepairRen` | 0 | 0 |
| `SplitQuotientAction119_PointerRepairSync` | 0 | 0 |
| `SplitQuotientAction120_BlobRepairRead` | 0 | 0 |
| `SplitQuotientAction121_BlobRepairRen` | 0 | 0 |
| `SplitQuotientAction122_BlobRepairSync` | 0 | 0 |
| `SplitQuotientAction123_SCrash` | 0 | 0 |
| `SplitQuotientAction124_Terminal` | 0 | 143,453 |
