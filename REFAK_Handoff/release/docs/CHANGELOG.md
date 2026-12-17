# REFAK version history

## 1.3.0-dev, revision 6 (2026-12-17)
Test-only change; no toolkit behaviour changed. Test results: `TEST_RESULTS.md` section 11.
- T84 also fails if the bounded converter output contains an event ID that the unbounded output does not.
- T85 no longer depends on the toolkit folder name or on the host's earlier PowerShell activity. Before the live
  collection, the suite starts one `powershell.exe` child whose command line holds a unique REFAK-style script path
  (text only; nothing is created or run at that path). Windows logs it as Windows PowerShell event 400, and T85
  requires that event to be in the extract and tagged.

## 1.3.0-dev, revision 5 (2026-12-17)
Test results: `TEST_RESULTS.md` section 10. No collector logic changed.
- Documentation fix: offline acquisition copies the SAM, SECURITY and SYSTEM hives, which contain local account
  password hashes, cached domain logon data and other system secrets. DEPLOYMENT.md and a comment in
  `OfflineAcquire.ps1` wrongly said credential stores were excluded. READ_FIRST.txt, KNOWN_LIMITATIONS.md and the
  Technician option 4 warning now say so.
- `Run-Tests.ps1`: tests T80 to T86 cover the revision-4 fixes (no write probe after a blocking finding, destination
  inside the source refused before any write, unlistable folders recorded as Failed, failed offline event logs listed
  by the converter, newest-N selection with bounded buffers, unverified REFAK path tag, refusal of an existing lab
  folder). Each of T80 to T83 and T85 fails against the revision-3 scripts.
- `Run-Tests.ps1`: a test whose observed value was empty could be printed as FAIL but left out of the results CSV.
  The recorder now always stores the row.

## 1.3.0-dev, revision 4 (2026-12-17)
Review fixes. Test results: `TEST_RESULTS.md` section 8. The elevated suite has not been run on revision 4.
- Preflight skips its write probe once a blocking check has failed. Offline acquisition rejects a destination
  inside, or on the same volume as, the source before Preflight runs; raw imaging rejects a destination on the
  physical disk being imaged before Preflight runs. A rejected destination is no longer written to.
- Offline acquisition records folders it cannot list (access denied etc.) as `Failed` rows in `artifacts.csv`,
  so the case becomes `Partial` instead of `Complete`. Unreadable is no longer reported as absent.
- Converter: the `[REFAK self]` tag is now `[mentions REFAK script path, unverified]`. It is a text match, not
  proof of origin, and no longer removes events from the suspicious 4104 count or tells the AI they are expected.
- Converter: failed, missing or unlistable event logs in offline cases are listed under "Logs NOT available".
- Converter: keeps at most about 2 x `-MaxPerEventId` records per event ID while reading (bounded memory).
- READ_FIRST: custody transfers go in a separate log outside the case folder; editing the sealed
  `chain_of_custody.csv` broke verification.
- `Run-Tests.ps1` refuses an existing `-LabRoot` instead of deleting it.
- `Build-Release.ps1` refuses a `-Baseline` or `-Source` inside `-Out` (it deletes `-Out` first).

## 1.3.0-dev, revision 3 (2026-12-17)
- New `07_Analysis/ConvertTo-AIText.ps1` and Technician option 8: convert a verified evidence folder's .evtx logs into
  plain text for an organization-approved AI tool. Output is `SUMMARY.md` (logs read and how far back each reaches,
  logs not collected, security-relevant event counts, items to review, grouped logons), `key_events*.txt` (curated
  security-relevant events with named fields, newest 100 per event ID, split into parts of about 300 KB), `PROMPT.txt`
  (suggested instructions for the AI) and `SHA256.csv`. Optional `-IncludeAllEvents` and `-Since`.
- The converter refuses a folder that fails verification, never writes inside the evidence folder, never overwrites,
  and writes to `.partial` until complete. Events caused by REFAK's own scripts are tagged `[REFAK self]`.
- Reads .evtx with .NET EventLogReader. Get-WinEvent took 203 s for a 28,662-event Security log; EventLogReader takes 0.7 s.
- Tests T70 to T78 added (non-elevated suite now 46 tests).

## 1.3.0-dev, revision 2 (2026-12-17)
Found by the first elevated test run (E01 to E08, see TEST_RESULTS.md):
- D8: `RawImage.ps1` failed on every physical device. It built the device stream with bufferSize 0, which
  .NET Framework rejects ("Positive number required"). The failure happened before any case folder was created.
  Fixed: bufferSize 1 (unbuffered).
- Test harness: `Run-ElevatedTests.ps1` E05 parsed the Inventory JSON as a single object and reported a false FAIL.
  Fixed. `Inventory.ps1` was not at fault.

## 1.3.0-dev (2026-12-17) - development candidate

Defects found by runtime testing of the v1.2 baseline (see TEST_RESULTS.md), fixed in 1.3:
- D1 (blocking): `START_HERE.cmd` cannot run under the Windows 11 default execution policy (`Restricted`).
  1.3 keeps the policy-respecting launcher, adds guidance when blocked, and adds `START_HERE_LAB.cmd`
  (process-scope Bypass, lab use only). Signed scripts are the recommended release path.
- D2 (critical): `Collect.ps1` listed `SHA256.csv` in its own manifest with an empty hash, because the file was
  created while its folder was still being enumerated. `Verify.ps1` therefore rejected **every** collection and
  the technician run always ended "STOP / ESCALATE", exit 1. Fixed: the folder is enumerated before the manifest is written.
- D3: a failed channel export recorded no wevtutil exit code: stderr plus `ErrorActionPreference=Stop` raised an
  exception first. Fixed: the exit code and stderr text are recorded (e.g. Security: exit 5, Access is denied).
- D4: no path-length check. A deep destination made case-folder creation fail with PathTooLongException. Fixed:
  preflight blocks case-folder paths over 180 characters before writing.
- D5: Diagnostic (CHECK) stopped at the elevation check, so a non-elevated technician saw no other findings.
  Fixed: diagnostic reports every check with OK/WARN/BLOCK.
- D6: v1.2 diagnostic did not test destination write permission. Fixed: write probe (created and removed).
- D7: `01_FTK/Preparation.md` and `05_Test/TestPlan.md` contained mis-encoded characters. Fixed in carried docs.

New in 1.3:
- Guided menu covering modes 1, 2 and 4 (diagnostic, live logs, device inventory, offline targeted acquisition,
  raw imaging, verify, report). Typing CHECK still works.
- `Inventory.ps1`: distinguishes the workstation OS disk (SYSTEM) and the toolkit disk from candidate evidence disks.
- `OfflineAcquire.ps1`: targeted artifacts from an offline Windows volume, with per-file source/destination SHA-256,
  timestamps and partial reporting. It refuses the running OS volume and a destination inside the source.
- `RawImage.ps1`: raw image from a device or image file, with pre-, acquisition- and post-hashes. It refuses the
  workstation system disk. E01 is not implemented.
- `Report.ps1`: re-verifies a folder and writes a summary beside it (never inside it).
- Acquisition log (`acquisition.log`), per-case chain-of-custody record (`chain_of_custody.csv`) and manifest-hash
  sidecar (`<folder>.manifest-sha256.txt`).
- Preflight: toolkit drive type, destination on system volume (warn), destination inside toolkit (block), write probe.
- Free-space floor checked before each channel export (256 MiB). A shortfall stops the run cleanly as Partial.
- Case folders are named `<Case>_<EVT|OFF|IMG>_<UTC>_<id>`; v1.2 used `<Case>_<GUID>`.
- Portable and Local editions (same code; `EDITION.txt` sets the menu default).
- Test suites: `05_Test/Run-Tests.ps1` (37 non-elevated tests) and `05_Test/Run-ElevatedTests.ps1` (VHDX-based).
- `Verify.ps1` is unchanged from 1.2, byte for byte, so 1.2 and 1.3 evidence folders verify the same way.

Policy changes for reviewer attention: `-AllowNonAdmin` (Collect) and `-LabSource` (OfflineAcquire) exist for lab
testing and are recorded in metadata. The technician menu never uses them.

## 1.2 (baseline, preserved unchanged)
Exit code propagation, preflight, incremental journal, discovery error recording, partial status, manifest hash
display and size check. No Windows runtime testing had been done. Original zip SHA-256:
A535AF0A5FDFFB5E04D96B9982C3AF9A6E8EFB312412505BA43220A355E96819
