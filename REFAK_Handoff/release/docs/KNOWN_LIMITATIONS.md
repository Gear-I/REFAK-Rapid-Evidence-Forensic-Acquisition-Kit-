# REFAK 1.3 - Known limitations and unresolved defects

## Validated elevated (Portable edition, revision 2, run 2 on 2026-12-17: 8/8)
Security log export; Technician option 2 end to end; disposable VHDX attached read-only rejecting writes; Inventory
marking the attached disk as CANDIDATE; offline acquisition from a real read-only NTFS volume; raw image of
`\\.\PhysicalDrive7` (the VHDX) with matching pre, post and image hashes; VHDX hash unchanged afterwards.
See TEST_RESULTS.md sections 5 and 6.

## Not validated (no test evidence yet)
- **Real external evidence disk**: raw imaging and offline acquisition were tested only on a virtual disk (VHDX), not on
  a physical USB/SATA disk.
- **Local edition, elevated**: the elevated suite ran on the Portable edition only (same code, different EDITION.txt).
- **AllEnabled profile**: not exercised in the automated suite (slow, host-dependent).
- **Physical USB execution**: all runs used a fixed NTFS disk. Running from a real removable USB drive
  (FAT32/exFAT, drive-type detection = Removable) has not been tested.
- **Other Windows builds**: tested only on Windows 11 build 26300 (Home), PowerShell 5.1.26100.
- **Signed-script deployment** (execution policy option A): not tested; scripts are unsigned.
- **Hardware write protection**: no hardware write blocker was tested. Every read-only claim in this package is a
  software control (read-only file handles; OS read-only VHDX attach in the elevated suite).
  Independent validation of a hardware write blocker (e.g. NIST CFTT method) is still required.

## Not implemented
- E01 (EWF) output. Use the examiner-directed FTK Imager procedure. Raw imaging only.
- Bootable ISO (Mode 3). See BOOTABLE_FEASIBILITY.md.
- Memory acquisition (deliberately out of scope).
- Imaging of individual partitions/volumes (`\\.\G:`). Only whole physical devices and image files are supported.
- BitLocker-locked volumes are not detected or unlocked; acquisition from them fails per file.
- Resume of an interrupted raw image. Rerun into a new case folder.

## Evidence-to-text converter (`07_Analysis/ConvertTo-AIText.ps1`)
- It extracts event **fields**, not the rendered Windows message text, so it works on any analysis workstation.
  Some events (e.g. Windows PowerShell 400/800) carry unnamed fields, which appear as Data0, Data1, and so on.
- The list of security-relevant event IDs is fixed in the script. Events outside it appear only in SUMMARY counts by
  log, or in `-IncludeAllEvents` output.
- "Items to review" are counts of known patterns, not detections. Many are normal (e.g. service installs from
  software updates, the built-in "SCM Event Log Consumer" WMI subscription).
- Only .evtx files are converted. Registry hives, Prefetch, Amcache and SRUM from offline cases are not parsed.
- The quality of any AI conclusion has not been evaluated. REFAK only prepares the input.
- Tested on non-elevated collections (automated, T70 to T78) and by hand on a copy of an elevated collection that
  included the Security log (28,662 events). The converter itself needs no elevation.

## Known behaviour to be aware of
- A hard interruption (power loss, killed process) can leave a case folder with no manifest. `INCOMPLETE.txt`
  remains. Preserve it and do not rerun into the same folder (a rerun always creates a new folder).
- Opening files for read can update NTFS LastAccessTime on volumes where access-time updates are enabled.
  Test T22 confirmed content and LastWriteTime unchanged; LastAccessTime is recorded per artifact before copy but
  is not asserted.
- Raw imaging reads the source three times (pre-hash, image, post-hash). `-SkipPreHash` reduces this to two;
  the skip is recorded.
- The free-space check before imaging uses the source length plus 256 MiB; NTFS cluster overhead is not modelled.
- The 256 MiB per-channel floor protects against a full destination but does not estimate total size.
- `Inventory.ps1` relies on WMI associations. Storage Spaces, dynamic disks and some RAID controllers can
  report no volume mapping. Confirm by serial number.
- The offline target list is fixed in `OfflineAcquire.ps1`. It is not configurable per case yet.
- Offline acquisition copies the SAM, SECURITY and SYSTEM hives, which together contain local account password
  hashes, cached domain logon data and other system secrets. Earlier documentation wrongly said credential stores
  were excluded. Case folders from option 4 need the same protection as credentials.
- Hashes prove integrity after acquisition. They do not prove the source logs are complete or authentic.

## Open questions for the release authority
- Is the process-scope Bypass lab launcher acceptable, or must deployment wait for signed scripts?
- Is `-AllowNonAdmin` acceptable in a release build, or should it be stripped?
