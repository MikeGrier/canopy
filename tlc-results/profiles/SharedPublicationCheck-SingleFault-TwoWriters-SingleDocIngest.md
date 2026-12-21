# TLC profile summary -- SharedPublicationCheck-SingleFault-TwoWriters-SingleDocIngest

- Configuration: `crates/canopy/spec/SharedPublicationCheck-SingleFault-TwoWriters-SingleDocIngest.cfg`
- Specification: `crates/canopy/spec/SharedPublicationCheck.tla`
- Model fingerprint: `5e54600a2f7edb6afec0377210f286f51ca022e92a8ad8b7b9c2dbf3f71d8a87`
- TLC: 1.8.0, `tla2tools.jar` SHA-256 `28DB9AEFB82351B746C3D87CFAB58A9C82AE704EBCC9EE7544B79E68462D6F1B`
- JDK: major 25 (`openjdk version "25.0.5.1" 2026-11-17 LTS`)
- Workers: 8; heap: 12 GB; depth bound: none
- Instruments: all; coverage every 5 min
- Started (UTC): 2026-12-15T05:34:00Z
- Source log: `.scratch/tlc/SharedPublicationCheck-SingleFault-TwoWriters-SingleDocIngest.out`
- Sample interval: 100000 distinct states
- Samples: 120, kept outside the repository at `.scratch/tlc/profiles/SharedPublicationCheck-SingleFault-TwoWriters-SingleDocIngest-samples.txt`
- TLC: fp 103 and seed -4907883462569187064 with 8 workers on 32 cores with 10923MB heap and 64MB offheap memory [pid: 27720] (Windows 11 10.0 amd64, Microsoft 25.0.5.1 64bit, MSBDiskFPSet, DiskStateQueue).
- TLC started: 2026-12-15 00:34:01

## Outcome

- Run complete: yes; outcome `PASS`
- States: 12719893 distinct, 62510571 generated, 0 left on queue
- Search depth: 120

## Progress by depth

The last progress line TLC printed at each depth.

| Depth | Distinct | Queue | Generated | Generated/min | Time |
|---:|---:|---:|---:|---:|---|
| 22 | 3,147 | 1,035 | 9,734 | 9,734 | 2026-12-15 00:34:08 |
| 33 | 103,194 | 21,468 | 584,012 | 574,278 | 2026-12-15 00:35:08 |
| 37 | 201,102 | 33,323 | 1,144,221 | 560,209 | 2026-12-15 00:36:08 |
| 39 | 304,525 | 47,403 | 1,687,744 | 543,523 | 2026-12-15 00:37:08 |
| 41 | 410,667 | 59,549 | 2,229,556 | 541,812 | 2026-12-15 00:38:08 |
| 43 | 522,847 | 68,252 | 2,762,783 | 533,227 | 2026-12-15 00:39:08 |
| 44 | 634,313 | 72,890 | 3,312,949 | 550,166 | 2026-12-15 00:40:11 |
| 46 | 752,835 | 75,885 | 3,818,509 | 505,560 | 2026-12-15 00:41:11 |
| 47 | 872,085 | 80,415 | 4,317,844 | 499,335 | 2026-12-15 00:42:11 |
| 49 | 997,187 | 86,999 | 4,804,564 | 486,720 | 2026-12-15 00:43:11 |
| 50 | 1,118,844 | 97,892 | 5,306,738 | 502,174 | 2026-12-15 00:44:11 |
| 51 | 1,242,159 | 108,920 | 5,812,905 | 506,167 | 2026-12-15 00:45:11 |
| 52 | 1,366,806 | 122,081 | 6,342,174 | 529,269 | 2026-12-15 00:46:15 |
| 53 | 1,485,298 | 135,395 | 6,853,213 | 511,039 | 2026-12-15 00:47:15 |
| 54 | 1,718,351 | 161,767 | 7,871,182 | 522,429 | 2026-12-15 00:49:15 |
| 55 | 1,821,524 | 176,335 | 8,384,498 | 513,316 | 2026-12-15 00:50:15 |
| 56 | 2,043,944 | 203,974 | 9,455,892 | 555,780 | 2026-12-15 00:52:18 |
| 57 | 2,259,851 | 231,050 | 10,507,152 | 534,139 | 2026-12-15 00:54:18 |
| 58 | 2,579,746 | 270,105 | 12,105,627 | 519,640 | 2026-12-15 00:57:18 |
| 59 | 2,897,683 | 310,023 | 13,745,290 | 528,468 | 2026-12-15 01:00:22 |
| 60 | 3,199,064 | 345,563 | 15,381,322 | 522,671 | 2026-12-15 01:03:22 |
| 61 | 3,606,712 | 386,998 | 17,577,317 | 536,172 | 2026-12-15 01:07:25 |
| 62 | 4,125,215 | 428,354 | 20,344,146 | 560,248 | 2026-12-15 01:12:29 |
| 63 | 4,512,988 | 449,053 | 22,536,147 | 565,007 | 2026-12-15 01:16:32 |
| 64 | 5,001,439 | 467,722 | 25,244,004 | 539,268 | 2026-12-15 01:21:32 |
| 65 | 5,492,661 | 479,127 | 27,934,862 | 541,966 | 2026-12-15 01:26:37 |
| 66 | 5,980,477 | 484,979 | 30,611,584 | 520,758 | 2026-12-15 01:31:40 |
| 67 | 6,469,450 | 484,663 | 33,280,214 | 530,567 | 2026-12-15 01:36:44 |
| 68 | 6,957,046 | 477,731 | 35,925,971 | 528,441 | 2026-12-15 01:41:47 |
| 69 | 7,338,073 | 464,009 | 37,997,275 | 491,023 | 2026-12-15 01:45:47 |
| 70 | 7,850,907 | 442,651 | 40,623,904 | 515,790 | 2026-12-15 01:50:51 |
| 71 | 8,257,520 | 416,779 | 42,689,238 | 501,832 | 2026-12-15 01:54:55 |
| 72 | 8,668,596 | 389,508 | 44,745,164 | 531,092 | 2026-12-15 01:58:58 |
| 73 | 8,975,640 | 365,115 | 46,209,861 | 463,346 | 2026-12-15 02:01:58 |
| 74 | 9,294,914 | 340,459 | 47,712,638 | 544,009 | 2026-12-15 02:05:02 |
| 75 | 9,660,806 | 311,285 | 49,309,997 | 518,418 | 2026-12-15 02:08:02 |
| 76 | 9,889,989 | 292,621 | 50,365,099 | 529,162 | 2026-12-15 02:10:02 |
| 77 | 10,136,741 | 273,257 | 51,443,072 | 552,448 | 2026-12-15 02:12:05 |
| 78 | 10,385,732 | 252,688 | 52,512,243 | 551,417 | 2026-12-15 02:14:05 |
| 79 | 10,632,031 | 231,659 | 53,556,202 | 534,022 | 2026-12-15 02:16:05 |
| 80 | 10,880,018 | 209,967 | 54,594,997 | 518,797 | 2026-12-15 02:18:09 |
| 81 | 11,000,332 | 201,061 | 55,125,681 | 530,684 | 2026-12-15 02:19:09 |
| 82 | 11,243,440 | 178,422 | 56,162,379 | 525,774 | 2026-12-15 02:21:09 |
| 83 | 11,361,035 | 167,866 | 56,684,621 | 522,242 | 2026-12-15 02:22:09 |
| 84 | 11,488,940 | 157,544 | 57,213,366 | 528,745 | 2026-12-15 02:23:12 |
| 85 | 11,726,752 | 132,117 | 58,235,436 | 509,564 | 2026-12-15 02:25:12 |
| 86 | 11,845,639 | 119,903 | 58,747,879 | 512,443 | 2026-12-15 02:26:12 |
| 88 | 11,963,713 | 107,912 | 59,252,041 | 504,162 | 2026-12-15 02:27:12 |
| 89 | 12,083,235 | 96,219 | 59,768,513 | 516,472 | 2026-12-15 02:28:12 |
| 90 | 12,207,766 | 81,873 | 60,293,540 | 525,027 | 2026-12-15 02:29:15 |
| 92 | 12,325,655 | 68,640 | 60,807,726 | 514,186 | 2026-12-15 02:30:15 |
| 94 | 12,445,234 | 51,668 | 61,319,279 | 511,553 | 2026-12-15 02:31:15 |
| 97 | 12,561,596 | 32,914 | 61,822,298 | 503,019 | 2026-12-15 02:32:15 |
| 104 | 12,677,373 | 10,481 | 62,329,228 | 506,930 | 2026-12-15 02:33:15 |

## Latest coverage

Reported at 2026-12-15 02:33:37, ordered by distinct states.

| Action | Distinct | Generated |
|---|---:|---:|
| `WritesBounded` | 62,510,571 | 62,510,571 |
| `SplitReducedQuotientAction116_StageCopy` | 2,843,423 | 15,823,134 |
| `SplitReducedQuotientAction026_PlanNodeRemoval` | 1,066,327 | 2,604,630 |
| `RecoveryRequest` | 865,363 | 3,210,178 |
| `SplitReducedQuotientAction088_NodeRen` | 667,357 | 1,002,870 |
| `SplitReducedQuotientAction001_Exit` | 606,207 | 3,210,178 |
| `SplitReducedQuotientAction089_NodeSync` | 573,848 | 930,132 |
| `SplitReducedQuotientAction011_Lock` | 550,449 | 779,211 |
| `SplitReducedQuotientAction086_TxRen` | 513,833 | 792,666 |
| `SplitReducedQuotientAction110_SweepStaging` | 508,524 | 10,630,352 |
| `SplitReducedQuotientAction087_TxSync` | 500,602 | 771,030 |
| `SplitReducedQuotientAction109_StageSync` | 444,347 | 2,166,502 |
| `SplitReducedQuotientAction013_Record` | 339,137 | 1,163,047 |
| `SplitReducedQuotientAction023_Unlock` | 246,724 | 440,860 |
| `SplitReducedQuotientAction022_Release` | 243,993 | 452,668 |
| `SplitReducedQuotientAction044_SRunStart` | 241,898 | 304,578 |
| `SplitReducedQuotientAction108_StageWrite` | 201,653 | 2,166,502 |
| `SplitReducedQuotientAction079_TxBegin` | 141,381 | 274,005 |
| `SplitReducedQuotientAction061_CollSync` | 139,961 | 181,809 |
| `SplitReducedQuotientAction107_StageStart` | 123,888 | 2,134,284 |
| `SplitReducedQuotientAction031_SPrepare` | 122,987 | 339,363 |
| `SplitReducedQuotientAction029_SIngest` | 115,115 | 234,231 |
| `SplitReducedQuotientAction046_RunUnitEnd` | 98,943 | 129,922 |
| `SplitReducedQuotientAction062_CollRem` | 96,710 | 150,615 |
| `SplitReducedQuotientAction027_SBegin` | 87,713 | 429,528 |
| `SplitReducedQuotientAction020_EndClose` | 84,531 | 148,804 |
| `SplitReducedQuotientAction045_SRunEnd` | 83,749 | 117,510 |
| `SplitReducedQuotientAction019_SBeginClose` | 83,004 | 190,074 |
| `SplitReducedQuotientAction018_SFailUnresolved` | 81,340 | 409,212 |
| `SplitReducedQuotientAction093_RbCollSync` | 64,703 | 111,240 |
| `SplitReducedQuotientAction090_NodeDone` | 63,045 | 82,398 |
| `SplitReducedQuotientAction033_SEnd` | 51,275 | 90,087 |
| `SplitReducedQuotientAction042_Sweep` | 47,319 | 67,155 |
| `SplitReducedQuotientAction064_CollFails` | 47,252 | 132,624 |
| `SplitReducedQuotientAction030_SkipIng` | 47,104 | 125,859 |
| `SplitReducedQuotientAction060_CollRead` | 44,484 | 60,603 |
| `SplitReducedQuotientAction063_CollFsync` | 41,621 | 79,161 |
| `SplitReducedQuotientAction043_Quiesce` | 41,591 | 90,749 |
| `SplitReducedQuotientAction094_RbCollRem` | 40,520 | 67,812 |
| `SplitReducedQuotientAction025_PlanSwapCollision` | 39,805 | 2,412,448 |
| `SplitReducedQuotientAction017_SEndEmpty` | 35,414 | 213,969 |
| `SplitReducedQuotientAction092_RbCollRead` | 29,617 | 70,776 |
| `SplitReducedQuotientAction091_RbBegin` | 27,750 | 70,776 |
| `SplitReducedQuotientAction024_PlanTxn` | 19,762 | 4,389,888 |
| `SplitReducedQuotientAction015_EndOpen` | 18,798 | 22,946 |
| `SplitReducedQuotientAction095_RbCollFsync` | 15,631 | 49,422 |
| `SplitReducedQuotientAction047_SRecSwap1` | 15,341 | 27,333 |
| `SplitReducedQuotientAction076_RvCollSync` | 15,198 | 17,796 |
| `SplitReducedQuotientAction056_IngRen` | 14,426 | 35,388 |
| `SplitReducedQuotientAction077_RvCollRem` | 14,375 | 17,328 |
| `SplitReducedQuotientAction057_IngSync` | 13,088 | 35,388 |
| `SplitReducedQuotientAction075_RvCollRead` | 12,301 | 16,592 |
| `SplitReducedQuotientAction068_ScrubList` | 12,279 | 22,474 |
| `SplitReducedQuotientAction067_StartScrub` | 12,114 | 22,864 |
| `SplitReducedQuotientAction084_DirectoryRename` | 12,021 | 15,588 |
| `SplitReducedQuotientAction083_DirectoryCreate` | 11,806 | 15,588 |
| `SplitReducedQuotientAction082_DirectoryIntentSync` | 11,621 | 15,840 |
| `SplitReducedQuotientAction032_SAbort` | 11,509 | 38,878 |
| `SplitReducedQuotientAction080_DirectoryIntentAppend` | 11,498 | 16,596 |
| `SplitReducedQuotientAction078_RvCollFsync` | 11,201 | 14,535 |
| `SplitReducedQuotientAction111_PlanStagedTxn` | 10,884 | 24,390 |
| `SplitReducedQuotientAction048_DirectorySync` | 10,840 | 16,824 |
| `SplitReducedQuotientAction051_RecSwap2` | 8,782 | 18,390 |
| `SplitReducedQuotientAction054_SRecSweep` | 8,684 | 9,573 |
| `SplitReducedQuotientAction009_Request` | 8,536 | 40,744 |
| `SplitReducedQuotientAction052_SRecEnd` | 8,508 | 19,146 |
| `SplitReducedQuotientAction113_PlaceStaged` | 7,265 | 7,317 |
| `SplitReducedQuotientAction014_BeginOpen` | 7,224 | 22,946 |
| `SplitReducedQuotientAction112_StageQuorumDone` | 6,801 | 7,317 |
| `SplitReducedQuotientAction105_BlobRepairRen` | 5,631 | 7,216 |
| `SplitReducedQuotientAction053_SRunComplete` | 4,542 | 6,153 |
| `SplitReducedQuotientAction117_StageTopUp` | 3,745 | 14,634 |
| `SplitReducedQuotientAction101_BlobRepairRead` | 2,059 | 2,464 |
| `SplitReducedQuotientAction066_StartBlobRepair` | 2,056 | 4,928 |
| `SplitReducedQuotientAction102_BlobRepairSync` | 1,159 | 2,464 |
| `SplitReducedQuotientAction069_StartScrubVisit` | 287 | 390 |
| `SplitReducedQuotientAction106_ScrubVisit` | 286 | 390 |
| `SplitReducedQuotientAction070_ScrubFails` | 283 | 390 |
| `SplitReducedQuotientAction085_DirectoryResync` | 178 | 378 |
| `SplitReducedQuotientAction007_SAdmit` | 8 | 457 |
| `SplitReducedQuotientAction006_TakeWriterS` | 6 | 457 |
| `SplitReducedQuotientAction005_DropGate` | 5 | 457 |
| `SplitReducedQuotientAction004_TakeReaderS` | 4 | 457 |
| `SplitReducedQuotientAction003_TakeGateS` | 3 | 457 |
| `SplitReducedQuotientAction002_BeginAttach` | 2 | 457 |
| `SpInit` | 1 | 1 |
| `SplitReducedQuotientAction008_GiveUp` | 0 | 0 |
| `SplitReducedQuotientAction010_Withdraw` | 0 | 0 |
| `SplitReducedQuotientAction012_SetFence` | 0 | 0 |
| `SplitReducedQuotientAction016_OpenFails` | 0 | 0 |
| `SplitReducedQuotientAction021_CloseFails` | 0 | 0 |
| `SplitReducedQuotientAction028_SReject` | 0 | 2,325,880 |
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
| `SplitReducedQuotientAction071_StartReportedRepair` | 0 | 0 |
| `SplitReducedQuotientAction072_ReportedDrain` | 0 | 0 |
| `SplitReducedQuotientAction073_ReportedRepairFails` | 0 | 0 |
| `SplitReducedQuotientAction074_ReportedRetry` | 0 | 0 |
| `SplitReducedQuotientAction081_DirectoryIntentTorn` | 0 | 2,268 |
| `SplitReducedQuotientAction096_PointerDamage` | 0 | 0 |
| `SplitReducedQuotientAction097_BlobDamage` | 0 | 0 |
| `SplitReducedQuotientAction098_PointerRepairRead` | 0 | 0 |
| `SplitReducedQuotientAction099_PointerRepairRen` | 0 | 0 |
| `SplitReducedQuotientAction100_PointerRepairSync` | 0 | 0 |
| `SplitReducedQuotientAction103_SCrash` | 0 | 0 |
| `SplitReducedQuotientAction104_Terminal` | 0 | 118,776 |
| `SplitReducedQuotientAction114_SIngestTerminate` | 0 | 0 |
| `SplitReducedQuotientAction115_SIngestCrash` | 0 | 0 |
