# REFAK 1.3 - Compatibility and functionality test matrix

Legend: **VALIDATED** = passed an actual runtime test (test IDs given) · **FAILED** · **NOT RUN** = test exists, not executed ·
**NOT TESTED** = no test yet · **N/I** = not implemented · **N/F** = not feasible in this environment

Test host: Windows 11 Home build 26300, Windows PowerShell 5.1.26100 x64, NTFS fixed disks. Non-elevated suite plus elevated runs 1 (6/8), 2 (8/8) and 3 (8/8, revision 4).
Non-elevated suite passes on the development tree, the extracted Portable zip and the extracted Local zip: 46/46 in revisions 3 and 4 (TEST_RESULTS.md section 8), 53/53 in revision 5 with the revision-4 checks added as T80 to T86 (section 10), and 53/53 in revision 6 (section 11).
Elevated suite: 8/8 on revision 2 (run 2) and again 8/8 on the extracted revision-4 Portable zip (run 3, TEST_RESULTS.md section 9). Not rerun on revision 5 (no collector logic changed). The Local edition was not run elevated.

## Compatibility
| Item | Status | Evidence |
|---|---|---|
| Windows 11 build 26300, PS 5.1 x64 | VALIDATED (non-elevated) | all T-tests |
| Other Windows 11 builds, Windows 10 | NOT TESTED | preflight blocks builds < 22000 |
| Default execution policy (Restricted) | VALIDATED: blocked, with guidance | T02 |
| Lab launcher (process-scope Bypass) | VALIDATED | T03 |
| Signed scripts (AllSigned/RemoteSigned) | NOT TESTED | - |
| Run from removable USB (FAT32/exFAT) | NOT TESTED | run from fixed NTFS only |
| Elevated session | VALIDATED (8/8, run 2, revision 2; 8/8, run 3, revision 4 Portable) | E01 to E08 |
| UEFI / legacy BIOS / Secure Boot | N/F | BOOTABLE_FEASIBILITY.md |

## Functionality by mode
| Requirement | M1 Portable | M2 Workstation | M3 Bootable | M4 Local | Evidence |
|---|---|---|---|---|---|
| Runs with no installation | VALIDATED | VALIDATED | N/F | VALIDATED | T03, T61, T60 |
| Admin privilege detection | VALIDATED | VALIDATED | N/F | n/a | T04, T10, T29 |
| Portable dependencies (in-box only) | VALIDATED | VALIDATED | N/F | VALIDATED | T03 preflight (wevtutil, PS) |
| Live event log acquisition, non-elevated lab mode | VALIDATED (12/14 channels) | n/a | n/a | n/a | T13, T14 |
| Live event log acquisition, elevated (incl. Security) | VALIDATED (13/14; Sysmon not installed) | n/a | n/a | n/a | E01, E02 |
| Diagnostic function | VALIDATED | VALIDATED | N/F | VALIDATED | T03, T04, T61 |
| Writes only to destination (toolkit untouched) | VALIDATED | VALIDATED | N/F | VALIDATED | T50, T51, T07 |
| Host changes documented | VALIDATED (measured) | n/a | n/a | n/a | TEST_RESULTS.md, H1 |
| Detect external storage devices | n/a | VALIDATED (7 disks enumerated; attached evidence disk shown as CANDIDATE) | N/F | n/a | T20, E05 |
| Distinguish OS disk from evidence disks | n/a | VALIDATED | N/F | n/a | T20, T28, T23 |
| Read-only access to offline volume (software) | n/a | VALIDATED: synthetic tree, plus read-only-attached NTFS VHDX (writes rejected, hash unchanged) | N/F | n/a | T22; E04, E06, E08 |
| Targeted artifact acquisition | n/a | VALIDATED (synthetic tree + read-only NTFS volume) | N/F | n/a | T21, T26 |
| Raw image, image-file source | n/a | VALIDATED | N/F | n/a | T27 |
| Raw image, physical device source | n/a | VALIDATED on attached virtual disk (run 2, after D8 fix; run 3, revision 4); real external disk not tested; refusal of a destination on the imaged disk not exercised | N/F | n/a | E07 |
| E01 imaging | n/a | N/I (FTK procedure) | N/I | n/a | - |
| Pre/post-acquisition source hashes | n/a | VALIDATED (file source; VHDX before/after E08) | N/F | n/a | T27, T22 |
| Prevent writable auto-mount of evidence | n/a | n/a | N/F (design only) | n/a | - |
| Hardware write blocker | NOT TESTED | NOT TESTED | NOT TESTED | n/a | - |
| Analysis of previously acquired evidence | n/a | n/a | n/a | VALIDATED | T43, T44 |
| Convert evidence logs to text for AI review | n/a | n/a | n/a | VALIDATED (non-elevated cases automated; elevated Security log by hand) | T70 to T78 |
| Quality of AI conclusions from the extract | n/a | n/a | n/a | NOT TESTED | - |

## Common requirements
| Requirement | Status | Evidence |
|---|---|---|
| Guided technician interface | VALIDATED (options 1, 2-refusal, 4-cancel, 5-cancel, 6, 7) | T03, T10, T44, T46, T47, T48, T60 |
| Source and destination identification | VALIDATED | T20, T05 to T09, T23 to T25 |
| SHA-256 hashing of evidence | VALIDATED | T15, T21, T27 |
| Acquisition logging | VALIDATED | T16 |
| Chain-of-custody record | VALIDATED (initial row generated; transfer columns manual) | T16 |
| Error handling and recovery | VALIDATED | T05 to T09, T26 |
| Partial acquisition reporting | VALIDATED | T13, T26 |
| Evidence integrity verification | VALIDATED (modify/missing/extra/traversal detected) | T40 to T43, T46 |
| Warnings before risky operations | VALIDATED (typed AUTHORIZED; typed source confirmation for imaging) | T47, T48 |
