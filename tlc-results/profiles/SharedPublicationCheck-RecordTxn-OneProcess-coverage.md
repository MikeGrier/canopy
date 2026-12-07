# TLC profile summary -- m13-11-SharedPublicationCheck-RecordTxn-OneProcess-coverage

- Configuration: `.scratch/tlc/estimate/SharedPublicationCheck-Est-RecordTxn-P1.cfg`
- Specification: `crates/canopy/spec/SharedPublicationCheck.tla`
- Model fingerprint: `cd5670be10273381ef6f96107f7c351bf2b2483c48261cd9b560eed94a232ac5`
- TLC: 1.8.0, `tla2tools.jar` SHA-256 `DF7CEF5D37BCCA879817424C001696E07FD094D68A72690449AF3045FD972469`
- JDK: major 25 (`openjdk version "25.0.5.1" 2026-11-17 LTS`)
- Workers: 16; heap: 34 GB; depth bound: none
- Instruments: coverage; coverage every 10 min
- Started (UTC): 2026-12-07T01:34:24Z
- Source log: `.scratch/tlc/m13-11-SharedPublicationCheck-RecordTxn-OneProcess-coverage.out`
- Sample interval: 10000 distinct states
- Samples: 0, kept outside the repository at `.scratch/tlc/profiles/SharedPublicationCheck-RecordTxn-OneProcess-coverage-samples.txt`
- TLC: fp 55 and seed -5105049107442781578 with 16 workers on 16 cores with 30948MB heap and 64MB offheap memory [pid: 29296] (Windows 11 10.0 amd64, Microsoft 25.0.5.1 64bit, MSBDiskFPSet, DiskStateQueue).
- TLC started: 2026-12-06 20:34:26

## Outcome

- Run complete: yes; outcome `PASS`
- States: 5223569 distinct, 25423257 generated, 0 left on queue
- Search depth: 252

## Progress by depth

The last progress line TLC printed at each depth.

| Depth | Distinct | Queue | Generated | Generated/min | Time |
|---:|---:|---:|---:|---:|---|
| 24 | 5,353 | 1,041 | 34,976 | 34,976 | 2026-12-06 20:34:29 |
| 56 | 267,574 | 26,956 | 1,566,048 | 1,531,072 | 2026-12-06 20:35:29 |
| 61 | 533,030 | 45,187 | 3,148,598 | 1,582,550 | 2026-12-06 20:36:29 |
| 67 | 807,555 | 53,854 | 4,744,951 | 1,596,353 | 2026-12-06 20:37:29 |
| 72 | 1,103,312 | 57,014 | 6,311,724 | 1,566,773 | 2026-12-06 20:38:29 |
| 77 | 1,389,945 | 55,650 | 7,901,128 | 1,589,404 | 2026-12-06 20:39:29 |
| 82 | 1,663,551 | 56,374 | 9,443,526 | 1,542,398 | 2026-12-06 20:40:29 |
| 87 | 1,923,857 | 56,568 | 10,988,595 | 1,545,069 | 2026-12-06 20:41:29 |
| 91 | 2,190,778 | 61,971 | 12,481,278 | 1,492,683 | 2026-12-06 20:42:29 |
| 95 | 2,458,658 | 65,195 | 13,940,756 | 1,459,478 | 2026-12-06 20:43:29 |
| 100 | 2,736,503 | 63,703 | 15,367,463 | 1,426,707 | 2026-12-06 20:44:29 |
| 105 | 3,047,301 | 57,069 | 16,798,998 | 1,431,535 | 2026-12-06 20:45:30 |
| 111 | 3,367,518 | 53,187 | 18,190,564 | 1,391,566 | 2026-12-06 20:46:30 |
| 117 | 3,702,848 | 50,031 | 19,497,173 | 1,306,609 | 2026-12-06 20:47:30 |
| 124 | 4,034,874 | 47,325 | 20,762,262 | 1,265,089 | 2026-12-06 20:48:30 |
| 132 | 4,353,024 | 38,110 | 22,007,030 | 1,244,768 | 2026-12-06 20:49:30 |
| 143 | 4,682,564 | 22,560 | 23,379,025 | 1,371,995 | 2026-12-06 20:50:30 |
| 163 | 5,004,159 | 11,023 | 24,673,196 | 1,294,171 | 2026-12-06 20:51:30 |

## Latest coverage

Reported at 2026-12-06 20:52:10, ordered by distinct states.

| Action | Distinct | Generated |
|---|---:|---:|
| `WritesBounded` | 25,140,197 | 25,423,257 |
| `SplitQuotientAction123_SCrash` | 866,584 | 13,771,628 |
| `SplitQuotientAction059_STerminate` | 666,265 | 3,403,794 |
| `SplitQuotientAction020_Release` | 294,580 | 485,212 |
| `SplitQuotientAction009_Lock` | 290,802 | 290,802 |
| `RecoveryRequest` | 286,931 | 286,931 |
| `SplitQuotientAction021_Unlock` | 286,928 | 294,580 |
| `SplitQuotientAction001_Exit` | 286,925 | 286,931 |
| `SplitQuotientAction104_TxRen` | 284,076 | 304,516 |
| `SplitQuotientAction105_TxSync` | 257,760 | 284,076 |
| `SplitQuotientAction011_Record` | 241,795 | 576,154 |
| `SplitQuotientAction044_SRunStart` | 235,172 | 235,174 |
| `SplitQuotientAction015_SEndEmpty` | 153,724 | 153,740 |
| `SplitQuotientAction024_PlanNodeRemoval` | 143,910 | 143,910 |
| `SplitQuotientAction025_FinishNodePlan` | 139,201 | 143,910 |
| `SplitQuotientAction046_RunUnitEnd` | 126,302 | 126,660 |
| `SplitQuotientAction075_RvRecSync` | 97,776 | 97,776 |
| `SplitQuotientAction097_TxBegin` | 82,844 | 135,196 |
| `SplitQuotientAction058_SRecStop` | 59,054 | 1,141,612 |
| `SplitQuotientAction106_NodeRen` | 54,036 | 58,744 |
| `SplitQuotientAction074_RvBegin` | 48,888 | 48,888 |
| `SplitQuotientAction107_NodeSync` | 42,824 | 54,036 |
| `SplitQuotientAction016_SFailUnresolved` | 31,616 | 77,152 |
| `SplitQuotientAction094_RvCollSync` | 26,232 | 26,232 |
| `SplitQuotientAction093_RvCollRead` | 20,072 | 20,072 |
| `SplitQuotientAction053_SRecEnd` | 13,572 | 20,300 |
| `SplitQuotientAction055_SRecSweep` | 13,572 | 13,572 |
| `SplitQuotientAction031_SPrepareFails` | 10,744 | 10,744 |
| `SplitQuotientAction073_CollFails` | 9,256 | 13,816 |
| `SplitQuotientAction109_RbBegin` | 8,948 | 14,320 |
| `SplitQuotientAction111_RbCollSync` | 8,112 | 8,112 |
| `SplitQuotientAction023_PlanSwapCollision` | 8,071 | 74,880 |
| `SplitQuotientAction070_CollSync` | 7,452 | 7,452 |
| `SplitQuotientAction095_RvCollRem` | 6,948 | 8,744 |
| `SplitQuotientAction029_SkipIng` | 6,428 | 6,428 |
| `SplitQuotientAction098_DirectoryIntentAppend` | 6,232 | 18,232 |
| `SplitQuotientAction022_PlanTxn` | 5,998 | 224,640 |
| `SplitQuotientAction026_SBegin` | 5,808 | 11,532 |
| `SplitQuotientAction114_RbCollFails` | 5,768 | 17,812 |
| `SplitQuotientAction110_RbCollRead` | 5,408 | 5,408 |
| `SplitQuotientAction028_SIngest` | 5,372 | 5,372 |
| `SplitQuotientAction030_SPrepare` | 5,372 | 9,028 |
| `SplitQuotientAction108_NodeDone` | 5,092 | 5,092 |
| `SplitQuotientAction008_Request` | 3,871 | 286,931 |
| `SplitQuotientAction054_SRecReset` | 3,524 | 13,458 |
| `SplitQuotientAction056_RecCount` | 3,524 | 3,524 |
| `SplitQuotientAction057_RecClear` | 3,521 | 3,524 |
| `SplitQuotientAction100_DirectoryIntentSync` | 3,000 | 6,232 |
| `SplitQuotientAction101_DirectoryCreate` | 3,000 | 3,000 |
| `SplitQuotientAction102_DirectoryRename` | 3,000 | 3,000 |
| `SplitQuotientAction103_DirectoryResync` | 2,768 | 3,000 |
| `SplitQuotientAction048_SRecSwap1` | 2,712 | 4,068 |
| `SplitQuotientAction069_CollRead` | 2,484 | 2,484 |
| `SplitQuotientAction033_SEnd` | 2,160 | 2,160 |
| `SplitQuotientAction112_RbCollRem` | 2,116 | 2,704 |
| `SplitQuotientAction049_DirectorySync` | 2,088 | 2,088 |
| `SplitQuotientAction050_DirectoryClear` | 2,088 | 4,176 |
| `SplitQuotientAction042_Sweep` | 1,972 | 2,160 |
| `SplitQuotientAction017_SBeginClose` | 1,806 | 163,472 |
| `SplitQuotientAction019_CloseFails` | 1,805 | 1,806 |
| `SplitQuotientAction061_IngRen` | 1,788 | 1,788 |
| `SplitQuotientAction018_EndClose` | 1,701 | 1,806 |
| `SplitQuotientAction071_CollRem` | 1,564 | 2,484 |
| `SplitQuotientAction045_SRunEnd` | 1,518 | 1,519 |
| `SplitQuotientAction096_RvCollFsync` | 1,476 | 3,068 |
| `SplitQuotientAction051_DirectoryClearSync` | 1,392 | 2,088 |
| `SplitQuotientAction052_RecSwap2` | 1,356 | 2,712 |
| `SplitQuotientAction062_IngSync` | 1,352 | 1,788 |
| `SplitQuotientAction043_Quiesce` | 1,290 | 1,500 |
| `SplitQuotientAction072_CollFsync` | 584 | 1,396 |
| `SplitQuotientAction113_RbCollFsync` | 352 | 1,588 |
| `SplitQuotientAction032_SAbort` | 252 | 7,124 |
| `SplitQuotientAction012_BeginOpen` | 234 | 234 |
| `SplitQuotientAction013_EndOpen` | 234 | 234 |
| `SplitQuotientAction084_StartScrub` | 232 | 234 |
| `SplitQuotientAction085_ScrubList` | 232 | 232 |
| `SplitQuotientAction014_OpenFails` | 98 | 234 |
| `SplitQuotientAction002_BeginAttach` | 3 | 3 |
| `SplitQuotientAction003_TakeGateS` | 3 | 3 |
| `SplitQuotientAction004_TakeReaderS` | 3 | 3 |
| `SplitQuotientAction005_DropGate` | 3 | 3 |
| `SplitQuotientAction006_TakeWriterS` | 3 | 3 |
| `SplitQuotientAction007_SAdmit` | 3 | 3 |
| `SplitQuotientAction086_StartScrubVisit` | 2 | 2 |
| `SplitQuotientAction087_ScrubVisit` | 2 | 2 |
| `SplitQuotientAction088_ScrubFails` | 2 | 2 |
| `SpInit` | 1 | 1 |
| `SplitQuotientAction010_SetFence` | 0 | 0 |
| `SplitQuotientAction027_SReject` | 0 | 141,738 |
| `SplitQuotientAction034_ReadBefore` | 0 | 0 |
| `SplitQuotientAction035_ReadBefore2` | 0 | 0 |
| `SplitQuotientAction036_ObserveA` | 0 | 0 |
| `SplitQuotientAction037_ObserveB` | 0 | 0 |
| `SplitQuotientAction038_ReadAfter` | 0 | 0 |
| `SplitQuotientAction039_ReadAfter1` | 0 | 0 |
| `SplitQuotientAction040_ReadAfter2` | 0 | 0 |
| `SplitQuotientAction041_ReportedReadAfter` | 0 | 0 |
| `SplitQuotientAction047_RecWhole` | 0 | 0 |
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
| `SplitQuotientAction099_DirectoryIntentTorn` | 0 | 696 |
| `SplitQuotientAction115_PointerDamage` | 0 | 0 |
| `SplitQuotientAction116_BlobDamage` | 0 | 0 |
| `SplitQuotientAction117_PointerRepairRead` | 0 | 0 |
| `SplitQuotientAction118_PointerRepairRen` | 0 | 0 |
| `SplitQuotientAction119_PointerRepairSync` | 0 | 0 |
| `SplitQuotientAction120_BlobRepairRead` | 0 | 0 |
| `SplitQuotientAction121_BlobRepairRen` | 0 | 0 |
| `SplitQuotientAction122_BlobRepairSync` | 0 | 0 |
| `SplitQuotientAction124_Terminal` | 0 | 1,819,772 |
