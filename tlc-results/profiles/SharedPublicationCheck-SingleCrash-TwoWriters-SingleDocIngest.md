# TLC profile summary -- SharedPublicationCheck-SingleCrash-TwoWriters-SingleDocIngest

- Configuration: `crates/canopy/spec/SharedPublicationCheck-SingleCrash-TwoWriters-SingleDocIngest.cfg`
- Specification: `crates/canopy/spec/SharedPublicationCheck.tla`
- Model fingerprint: `1e950daff1e15831626d042d976b0ed304cb9667537effa7830d3f74610cc95f`
- TLC: 1.8.0, `tla2tools.jar` SHA-256 `28DB9AEFB82351B746C3D87CFAB58A9C82AE704EBCC9EE7544B79E68462D6F1B`
- JDK: major 25 (`openjdk version "25.0.5.1" 2026-11-17 LTS`)
- Workers: 8; heap: 12 GB; depth bound: none
- Instruments: all; coverage every 30 min
- Started (UTC): 2026-12-15T17:33:19Z
- Source log: `.scratch/tlc/SharedPublicationCheck-SingleCrash-TwoWriters-SingleDocIngest.out`
- Sample interval: 100000 distinct states
- Samples: 90, kept outside the repository at `.scratch/tlc/profiles/SharedPublicationCheck-SingleCrash-TwoWriters-SingleDocIngest-samples.txt`
- TLC: fp 125 and seed 5623452693508068835 with 8 workers on 32 cores with 10923MB heap and 64MB offheap memory [pid: 40808] (Windows 11 10.0 amd64, Microsoft 25.0.5.1 64bit, MSBDiskFPSet, DiskStateQueue).
- TLC started: 2026-12-15 12:33:19

## Outcome

- Run complete: yes; outcome `PASS`
- States: 9315003 distinct, 69062504 generated, 0 left on queue
- Search depth: 121

## Progress by depth

The last progress line TLC printed at each depth.

| Depth | Distinct | Queue | Generated | Generated/min | Time |
|---:|---:|---:|---:|---:|---|
| 18 | 3,353 | 1,441 | 12,602 | 12,602 | 2026-12-15 12:33:26 |
| 27 | 97,321 | 28,146 | 636,462 | 623,860 | 2026-12-15 12:34:26 |
| 29 | 181,295 | 46,206 | 1,266,711 | 630,249 | 2026-12-15 12:35:26 |
| 30 | 257,322 | 59,179 | 1,908,015 | 641,304 | 2026-12-15 12:36:26 |
| 31 | 332,228 | 69,348 | 2,515,978 | 607,963 | 2026-12-15 12:37:26 |
| 32 | 408,071 | 77,444 | 3,114,597 | 598,619 | 2026-12-15 12:38:26 |
| 33 | 487,130 | 86,197 | 3,707,036 | 592,439 | 2026-12-15 12:39:26 |
| 34 | 572,278 | 96,420 | 4,312,425 | 605,389 | 2026-12-15 12:40:26 |
| 35 | 715,970 | 107,147 | 5,495,723 | 614,307 | 2026-12-15 12:42:26 |
| 36 | 797,657 | 113,962 | 6,083,439 | 587,716 | 2026-12-15 12:43:26 |
| 37 | 940,304 | 122,113 | 7,308,599 | 630,385 | 2026-12-15 12:45:26 |
| 38 | 1,123,128 | 134,941 | 8,507,318 | 603,291 | 2026-12-15 12:47:26 |
| 39 | 1,185,837 | 140,892 | 9,133,037 | 625,719 | 2026-12-15 12:48:26 |
| 40 | 1,334,650 | 148,668 | 10,351,212 | 631,458 | 2026-12-15 12:50:26 |
| 41 | 1,566,272 | 155,394 | 12,193,751 | 616,173 | 2026-12-15 12:53:26 |
| 42 | 1,694,042 | 156,395 | 13,422,117 | 612,926 | 2026-12-15 12:55:26 |
| 43 | 1,838,454 | 154,143 | 14,646,595 | 620,449 | 2026-12-15 12:57:26 |
| 44 | 1,999,559 | 146,118 | 15,849,399 | 609,074 | 2026-12-15 12:59:26 |
| 45 | 2,080,034 | 140,302 | 16,445,659 | 596,260 | 2026-12-15 13:00:26 |
| 46 | 2,233,423 | 127,327 | 17,637,575 | 626,906 | 2026-12-15 13:02:26 |
| 47 | 2,330,596 | 122,023 | 18,207,189 | 569,614 | 2026-12-15 13:03:27 |
| 48 | 2,430,680 | 113,941 | 18,798,151 | 590,962 | 2026-12-15 13:04:30 |
| 49 | 2,608,221 | 99,469 | 19,946,949 | 566,756 | 2026-12-15 13:06:30 |
| 50 | 2,689,508 | 95,226 | 20,487,952 | 541,003 | 2026-12-15 13:07:30 |
| 51 | 2,776,006 | 91,243 | 21,019,394 | 531,442 | 2026-12-15 13:08:30 |
| 52 | 2,879,504 | 87,110 | 21,585,304 | 565,910 | 2026-12-15 13:09:31 |
| 54 | 2,980,207 | 85,425 | 22,141,767 | 556,463 | 2026-12-15 13:10:31 |
| 55 | 3,076,592 | 87,965 | 22,721,895 | 580,128 | 2026-12-15 13:11:31 |
| 56 | 3,175,901 | 94,255 | 23,315,013 | 593,118 | 2026-12-15 13:12:31 |
| 57 | 3,278,274 | 104,333 | 23,916,088 | 601,075 | 2026-12-15 13:13:31 |
| 58 | 3,467,298 | 129,879 | 25,133,191 | 621,736 | 2026-12-15 13:15:31 |
| 59 | 3,564,825 | 145,366 | 25,744,713 | 611,522 | 2026-12-15 13:16:31 |
| 60 | 3,740,799 | 172,353 | 26,938,788 | 639,099 | 2026-12-15 13:18:31 |
| 61 | 3,978,029 | 203,808 | 28,802,782 | 629,103 | 2026-12-15 13:21:31 |
| 62 | 4,247,018 | 237,459 | 30,668,875 | 608,337 | 2026-12-15 13:24:31 |
| 63 | 4,467,693 | 257,221 | 32,569,763 | 636,198 | 2026-12-15 13:27:31 |
| 64 | 4,719,991 | 277,248 | 34,458,559 | 652,847 | 2026-12-15 13:30:31 |
| 65 | 5,019,255 | 289,932 | 36,943,031 | 648,242 | 2026-12-15 13:34:31 |
| 66 | 5,350,079 | 301,816 | 39,415,116 | 627,104 | 2026-12-15 13:38:35 |
| 67 | 5,679,277 | 307,629 | 41,903,634 | 618,648 | 2026-12-15 13:42:35 |
| 68 | 6,012,001 | 309,644 | 44,414,801 | 610,977 | 2026-12-15 13:46:35 |
| 69 | 6,324,451 | 304,474 | 46,860,572 | 586,139 | 2026-12-15 13:50:35 |
| 70 | 6,622,225 | 297,837 | 49,216,676 | 547,302 | 2026-12-15 13:54:35 |
| 71 | 6,905,660 | 288,819 | 51,460,831 | 533,168 | 2026-12-15 13:58:35 |
| 72 | 7,087,861 | 273,896 | 53,214,556 | 601,836 | 2026-12-15 14:01:35 |
| 73 | 7,334,681 | 252,362 | 55,040,164 | 621,183 | 2026-12-15 14:04:35 |
| 74 | 7,573,175 | 231,328 | 56,911,381 | 643,232 | 2026-12-15 14:07:39 |
| 75 | 7,836,565 | 206,994 | 58,669,376 | 560,416 | 2026-12-15 14:10:39 |
| 76 | 7,977,909 | 185,413 | 59,898,261 | 639,930 | 2026-12-15 14:12:39 |
| 77 | 8,143,623 | 160,451 | 61,121,606 | 638,510 | 2026-12-15 14:14:39 |
| 78 | 8,254,676 | 144,114 | 61,857,011 | 735,405 | 2026-12-15 14:15:39 |
| 79 | 8,394,190 | 124,490 | 62,996,882 | 606,137 | 2026-12-15 14:17:39 |
| 80 | 8,488,940 | 111,935 | 63,568,754 | 571,872 | 2026-12-15 14:18:39 |
| 81 | 8,577,678 | 100,490 | 64,125,474 | 556,720 | 2026-12-15 14:19:39 |
| 82 | 8,723,844 | 83,357 | 65,211,367 | 512,337 | 2026-12-15 14:21:39 |
| 83 | 8,792,808 | 76,093 | 65,707,205 | 495,838 | 2026-12-15 14:22:39 |
| 84 | 8,865,967 | 67,270 | 66,184,211 | 477,006 | 2026-12-15 14:23:39 |
| 86 | 8,944,314 | 57,417 | 66,689,866 | 505,655 | 2026-12-15 14:24:39 |
| 88 | 9,034,719 | 44,527 | 67,264,367 | 574,501 | 2026-12-15 14:25:39 |
| 90 | 9,117,199 | 32,299 | 67,843,951 | 579,584 | 2026-12-15 14:26:39 |
| 94 | 9,210,525 | 14,872 | 68,405,050 | 561,099 | 2026-12-15 14:27:39 |
| 110 | 9,299,899 | 4,135 | 68,971,459 | 566,409 | 2026-12-15 14:28:39 |

## Latest coverage

Reported at 2026-12-15 14:28:50, ordered by distinct states.

| Action | Distinct | Generated |
|---|---:|---:|
| `WritesBounded` | 69,062,504 | 69,062,504 |
| `SplitReducedQuotientAction115_SIngestCrash` | 1,943,086 | 36,272,836 |
| `SplitReducedQuotientAction116_StageCopy` | 1,397,123 | 5,882,994 |
| `SplitReducedQuotientAction110_SweepStaging` | 897,320 | 8,536,579 |
| `RecoveryRequest` | 521,723 | 1,421,257 |
| `SplitReducedQuotientAction011_Lock` | 445,531 | 684,350 |
| `SplitReducedQuotientAction109_StageSync` | 337,137 | 812,162 |
| `SplitReducedQuotientAction026_PlanNodeRemoval` | 306,004 | 951,660 |
| `SplitReducedQuotientAction001_Exit` | 281,255 | 1,421,257 |
| `SplitReducedQuotientAction108_StageWrite` | 238,055 | 812,162 |
| `SplitReducedQuotientAction013_Record` | 232,693 | 716,798 |
| `SplitReducedQuotientAction088_NodeRen` | 200,881 | 307,218 |
| `SplitReducedQuotientAction086_TxRen` | 189,911 | 292,263 |
| `SplitReducedQuotientAction107_StageStart` | 188,265 | 804,826 |
| `SplitReducedQuotientAction044_SRunStart` | 187,563 | 272,444 |
| `SplitReducedQuotientAction087_TxSync` | 184,215 | 292,263 |
| `SplitReducedQuotientAction089_NodeSync` | 166,825 | 295,794 |
| `SplitReducedQuotientAction007_SAdmit` | 140,195 | 264,005 |
| `SplitReducedQuotientAction006_TakeWriterS` | 139,954 | 264,005 |
| `SplitReducedQuotientAction005_DropGate` | 139,329 | 264,005 |
| `SplitReducedQuotientAction004_TakeReaderS` | 137,999 | 264,005 |
| `SplitReducedQuotientAction003_TakeGateS` | 136,091 | 264,005 |
| `SplitReducedQuotientAction002_BeginAttach` | 133,486 | 264,005 |
| `SplitReducedQuotientAction079_TxBegin` | 54,765 | 120,944 |
| `SplitReducedQuotientAction061_CollSync` | 51,338 | 74,889 |
| `SplitReducedQuotientAction046_RunUnitEnd` | 48,873 | 89,470 |
| `SplitReducedQuotientAction062_CollRem` | 45,095 | 72,801 |
| `SplitReducedQuotientAction023_Unlock` | 39,226 | 79,431 |
| `SplitReducedQuotientAction022_Release` | 38,032 | 83,475 |
| `SplitReducedQuotientAction093_RbCollSync` | 32,521 | 79,956 |
| `SplitReducedQuotientAction031_SPrepare` | 28,691 | 88,667 |
| `SplitReducedQuotientAction029_SIngest` | 25,846 | 62,805 |
| `SplitReducedQuotientAction094_RbCollRem` | 25,638 | 52,692 |
| `SplitReducedQuotientAction063_CollFsync` | 24,189 | 45,291 |
| `SplitReducedQuotientAction054_SRecSweep` | 20,992 | 26,176 |
| `SplitReducedQuotientAction052_SRecEnd` | 20,230 | 61,960 |
| `SplitReducedQuotientAction045_SRunEnd` | 20,126 | 30,640 |
| `SplitReducedQuotientAction090_NodeDone` | 19,582 | 29,486 |
| `SplitReducedQuotientAction019_SBeginClose` | 19,337 | 38,543 |
| `SplitReducedQuotientAction027_SBegin` | 19,329 | 108,063 |
| `SplitReducedQuotientAction020_EndClose` | 18,007 | 38,543 |
| `SplitReducedQuotientAction033_SEnd` | 16,630 | 31,389 |
| `SplitReducedQuotientAction042_Sweep` | 16,288 | 26,391 |
| `SplitReducedQuotientAction060_CollRead` | 16,114 | 24,963 |
| `SplitReducedQuotientAction009_Request` | 14,514 | 101,679 |
| `SplitReducedQuotientAction030_SkipIng` | 12,443 | 35,515 |
| `SplitReducedQuotientAction092_RbCollRead` | 12,026 | 35,220 |
| `SplitReducedQuotientAction091_RbBegin` | 11,181 | 35,220 |
| `SplitReducedQuotientAction025_PlanSwapCollision` | 11,138 | 884,928 |
| `SplitReducedQuotientAction017_SEndEmpty` | 9,433 | 77,607 |
| `SplitReducedQuotientAction095_RbCollFsync` | 9,034 | 39,672 |
| `SplitReducedQuotientAction047_SRecSwap1` | 8,250 | 16,488 |
| `SplitReducedQuotientAction043_Quiesce` | 7,478 | 17,716 |
| `SplitReducedQuotientAction048_DirectorySync` | 5,633 | 8,800 |
| `SplitReducedQuotientAction057_IngSync` | 5,598 | 17,610 |
| `SplitReducedQuotientAction056_IngRen` | 5,487 | 17,610 |
| `SplitReducedQuotientAction051_RecSwap2` | 5,252 | 11,144 |
| `SplitReducedQuotientAction024_PlanTxn` | 5,217 | 1,562,112 |
| `SplitReducedQuotientAction015_EndOpen` | 4,998 | 8,136 |
| `SplitReducedQuotientAction084_DirectoryRename` | 4,047 | 5,148 |
| `SplitReducedQuotientAction083_DirectoryCreate` | 3,846 | 5,148 |
| `SplitReducedQuotientAction080_DirectoryIntentAppend` | 3,843 | 5,604 |
| `SplitReducedQuotientAction082_DirectoryIntentSync` | 3,833 | 5,148 |
| `SplitReducedQuotientAction053_SRunComplete` | 3,298 | 22,214 |
| `SplitReducedQuotientAction068_ScrubList` | 2,794 | 7,500 |
| `SplitReducedQuotientAction067_StartScrub` | 2,764 | 8,136 |
| `SplitReducedQuotientAction111_PlanStagedTxn` | 2,691 | 8,610 |
| `SplitReducedQuotientAction032_SAbort` | 2,636 | 12,538 |
| `SplitReducedQuotientAction113_PlaceStaged` | 2,443 | 2,583 |
| `SplitReducedQuotientAction112_StageQuorumDone` | 2,325 | 2,583 |
| `SplitReducedQuotientAction014_BeginOpen` | 2,273 | 8,136 |
| `SplitReducedQuotientAction117_StageTopUp` | 2,012 | 5,166 |
| `SplitReducedQuotientAction105_BlobRepairRen` | 1,398 | 2,088 |
| `SplitReducedQuotientAction066_StartBlobRepair` | 462 | 1,392 |
| `SplitReducedQuotientAction101_BlobRepairRead` | 462 | 696 |
| `SplitReducedQuotientAction102_BlobRepairSync` | 316 | 696 |
| `SplitReducedQuotientAction069_StartScrubVisit` | 197 | 636 |
| `SplitReducedQuotientAction106_ScrubVisit` | 190 | 636 |
| `SpInit` | 1 | 1 |
| `SplitReducedQuotientAction008_GiveUp` | 0 | 0 |
| `SplitReducedQuotientAction010_Withdraw` | 0 | 0 |
| `SplitReducedQuotientAction012_SetFence` | 0 | 133,707 |
| `SplitReducedQuotientAction016_OpenFails` | 0 | 0 |
| `SplitReducedQuotientAction018_SFailUnresolved` | 0 | 0 |
| `SplitReducedQuotientAction021_CloseFails` | 0 | 0 |
| `SplitReducedQuotientAction028_SReject` | 0 | 898,905 |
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
| `SplitReducedQuotientAction103_SCrash` | 0 | 0 |
| `SplitReducedQuotientAction104_Terminal` | 0 | 2,428,308 |
| `SplitReducedQuotientAction114_SIngestTerminate` | 0 | 0 |
