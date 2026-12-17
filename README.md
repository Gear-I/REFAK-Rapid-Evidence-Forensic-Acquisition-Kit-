# REFAK-Rapid-Evidence-Forensic-Acquisition-Kit-
A lightweight, portable digital forensics and incident response (DFIR) toolkit designed for rapid evidence acquisition, endpoint triage, forensic artifact collection, and evidence integrity verification.

REFAK is a set of Windows PowerShell scripts with a guided menu. A desktop-support technician runs it from a USB stick or a
local folder on a Windows PC that has been isolated after a suspected compromise. It collects event logs and selected
system artifacts into a hashed evidence folder, verifies that folder, and can turn the event logs into text for an
organization-approved AI tool to review.

> **Status: development candidate (1.3.0-dev).** It is not authorized for production use
> (see `06_Authorization/ReleaseGate.md` in the toolkit). Read-only protection is software-only and is **not** a hardware
> write blocker. What has and has not been tested is listed in `REFAK_Handoff/release/docs/TEST_RESULTS.md` and
> `KNOWN_LIMITATIONS.md`. Passing these tests is not forensic validation on real cases.

## Contents

| Path | What |
|---|---|
| `REFAK_Handoff/release/REFAK_1.3_Portable.zip` | Portable edition, for running from a USB stick on the affected PC (menu default: Diagnostic) |
| `REFAK_Handoff/release/REFAK_1.3_Local.zip` | Local edition, for an analysis workstation (menu default: Verify) |
| `REFAK_Handoff/release/RELEASE_SHA256.txt` | SHA-256 of every file in the release |
| `REFAK_Handoff/release/docs/` | Deployment guide, test matrix and results, known limitations, change log |
| `REFAK_Handoff/release/baseline/` | The original v1.2 package, kept unchanged for comparison |
| `REFAK_Handoff/source/REFAK_1.3/` | Editable source of the toolkit |
| `REFAK_Handoff/source/tools/Build-Release.ps1` | Builds both editions and the release hash list |
| `REFAK_Handoff/HANDOFF.md` | Project notes: background, status, open questions |

The two editions contain the same scripts. They differ only in `EDITION.txt` and the menu default.

## Requirements

- Windows 11 (build 22000 or later), 64-bit Windows PowerShell 5.1 (built in). Nothing to install, no third-party programs.
- An **elevated** (Run as administrator) session for live collection (option 2) and raw device imaging (option 5).
- An existing evidence destination folder with a short path (case folders longer than 180 characters are refused),
  preferably on separate evidence media, never inside the toolkit folder.

## 1. Get and check the toolkit

1. On a trusted PC, check the zip against the release hash list. In PowerShell, from `REFAK_Handoff\release`:

   ```powershell
   Get-Content .\RELEASE_SHA256.txt | ForEach-Object { $h, $f = $_ -split '  ', 2; [pscustomobject]@{ File = $f; Match = ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -eq $h) } }
   ```

   Every line must show `Match = True`. Stop if any does not.
2. Extract the edition you need, for example:

   ```powershell
   Expand-Archive .\REFAK_1.3_Portable.zip -DestinationPath E:\
   ```

   This creates `E:\REFAK_1.3`. Use the Portable edition on a USB stick for the affected PC and the Local edition on an
   analysis workstation.
3. Check the extracted files against the package's own hash list. This prints nothing when every file matches:

   ```powershell
   Set-Location E:\REFAK_1.3
   Get-Content .\PACKAGE_SHA256.txt | ForEach-Object { $h, $f = $_ -split '  ', 2; if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne $h) { "MISMATCH $f" } }
   ```

4. If the zip came by browser or e-mail, Windows marks the files as downloaded. Only after the hashes match, run
   `Get-ChildItem -Recurse | Unblock-File` in the toolkit folder.

## 2. Start it

Open an **elevated Command Prompt** on the PC and run the launcher from the toolkit folder:

```
E:\REFAK_1.3\START_HERE.cmd
```

Windows 11 blocks all scripts by default (execution policy `Restricted`). If the launcher says scripts are disabled, stop
and use the option your organization has approved:

- **Signed scripts** (recommended for release): on hosts already using an organization-approved `AllSigned` or
  `RemoteSigned` policy, sign the `.ps1` files with your organization's code-signing certificate. Signing alone does not
  allow scripts under `Restricted`. This package is not signed.
- **Lab launcher** `START_HERE_LAB.cmd`: bypasses the policy for that one PowerShell process only. It does not change the
  machine setting, and Group Policy still overrides it. Use it only where approved.

REFAK never changes the execution policy or turns off security controls. Do not do so yourself.

## 3. The menu

Always run **1 (Diagnostic)** first and fix every `BLOCK` finding before collecting.
The menu closes after each choice: start `START_HERE.cmd` again for the next step.

| Option | What it does | Use it |
|---|---|---|
| 1 | Diagnostic: checks PowerShell, Windows build, elevation, destination, free space, path length. Collects nothing; only writes and deletes a small test file in the destination | Before every collection |
| 2 | Live event log collection from **this** PC (Priority profile; AllEnabled only if specifically authorized) | On the affected PC, elevated |
| 3 | Lists storage devices. `SYSTEM` = this PC's own OS disk, never an evidence source. `CANDIDATE` = possible evidence | Before options 4 and 5 |
| 4 | Targeted acquisition from an **offline** Windows volume: system registry hives (SAM, SECURITY, SOFTWARE, SYSTEM, DEFAULT), event logs, Prefetch, Amcache, SRUM, scheduled tasks, NTUSER.DAT, UsrClass.dat. **SAM, SECURITY and SYSTEM together contain local account password hashes and other secrets**; handle the case folder accordingly. No user documents or browser data | On a forensic workstation, with the evidence mounted read-only or behind a write blocker |
| 5 | Raw (dd-style) image of a disk (`\\.\PhysicalDriveN`, elevated) or an image file, with hashes before, during and after. Needs free space equal to the source size. No E01 output | On a forensic workstation |
| 6 | Verifies an evidence folder against its `SHA256.csv`: any changed, missing or extra file fails | After transfer, before analysis |
| 7 | Writes a report, `<folder>.report.txt`, beside the evidence folder | Analysis workstation |
| 8 | Converts the evidence folder's event logs to text for AI review, in `<folder>.text` beside the evidence folder | Analysis workstation; see section 6 |
| Q | Quit | |

Options 2, 4 and 5 ask for a case reference (letters, digits, `-` and `_`, up to 64 characters) and the destination
folder, then ask you to type `AUTHORIZED`. Only type it after confirming scope, authority, source and destination with
the incident lead. Option 5 also asks you to type the source again exactly.

## 4. Typical workflows

**Live PC (Portable edition, Mode 1)**
1. Record the case ID, device, its state and the time. Do not reboot, log off, clear logs or change network containment.
   If memory capture is needed, stop and ask the incident lead first: REFAK does not capture memory.
2. Plug in the REFAK USB stick and, ideally, a second drive for evidence.
3. Elevated Command Prompt, `START_HERE.cmd`, option 1. When it ends, run `START_HERE.cmd` again and choose option 2.
4. Record the evidence folder path, the State and the manifest SHA-256 shown on screen.

Running any live tool changes the PC a little (for example new PowerShell log entries and Prefetch files). These changes
are listed in `docs/DEPLOYMENT.md`.

**Offline evidence disk (Mode 2)**
1. Attach the evidence disk behind a hardware write blocker, or mount a disk image read-only:
   `Mount-DiskImage -ImagePath <file> -Access ReadOnly`.
2. Option 3: find the evidence disk by model, serial and size. Never use a disk marked `SYSTEM`.
3. Start `START_HERE.cmd` again: option 4 for selected artifacts (give the volume root, for example `G:\`), or option 5 for a full raw image.
   For E01 images use FTK Imager as described in `01_FTK/Preparation.md`.

**Analysis (Local edition, Mode 4)**
1. Option 6 to verify the evidence folder you received.
2. Start `START_HERE.cmd` again for option 7 (report), and again for option 8 (AI-review text extract). Work on copies only.

The bootable USB mode (Mode 3) is not built yet; see `docs/BOOTABLE_FEASIBILITY.md`.

## 5. The evidence folder

Each run creates a new folder in the destination, named `<CaseID>_<EVT|OFF|IMG>_<UTC time>_<random>`, plus a sidecar file
`<folder>.manifest-sha256.txt` beside it holding the manifest hash. Nothing is ever overwritten.

| File | Contents |
|---|---|
| `SHA256.csv` | Hash of every other file in the folder (the manifest) |
| `metadata.json` | Case, host, operator, times, elevation, counts and the final `State` |
| `collection.csv` (live logs) / `artifacts.csv` (offline) | One row per log or file: acquired, failed (with the reason) or not found. Raw images record their hashes in `metadata.json` and `acquisition.log` |
| `acquisition.log` | Timestamped log of the run |
| `chain_of_custody.csv` | Initial custody record |
| `INCOMPLETE.txt` | Note that the final status comes from `metadata.json` and `SHA256.csv` |
| `log_NNNN.evtx`, `art_NNNNN.*`, `image.raw` | The collected evidence (live logs, offline artifacts, raw image) |

**State and exit codes:** `0` complete, `1` failure, `2` partial. Partial means some items failed; the reasons are in the
CSV journal. In offline acquisition, folders that cannot be read are reported as failed, not as absent.

**After collection**
- Record the folder path, State and manifest hash in your case system.
- Never edit, add to or delete anything inside the evidence folder, and never rerun into the same folder.
- Move the whole folder plus its sidecar file by approved channels. Record later transfers in a separate custody log
  **outside** the evidence folder (for example a copy of `04_SOP/ChainOfCustody.csv` saved as `<folder>.custody.csv`).
  Editing the `chain_of_custody.csv` inside makes verification fail.
- The receiving analyst verifies independently with option 6.

## 6. Converting logs for AI review (option 8)

Option 8 only runs on a folder that passes verification and never writes inside it. It produces `SUMMARY.md`,
`PROMPT.txt`, `key_events*.txt` (split into parts of about 300 KB) and its own `SHA256.csv`.

- Give these files **only to your organization's approved AI tool**. They contain account names, host names and IP addresses.
- The extract is a reading aid, not evidence. Treat AI conclusions as leads to check against the original logs.
- Logs that could not be collected or read are listed in `SUMMARY.md`; missing events there prove nothing.
- Events tagged `[mentions REFAK script path, unverified]` only contain a REFAK script path. They are often REFAK's own
  activity, but that is a text match, not proof. Judge them on their content.

From the command line, for a narrower or fuller extract:

```powershell
.\07_Analysis\ConvertTo-AIText.ps1 -EvidenceFolder D:\Evidence\CASE01_EVT_... -Since 2026-12-01
.\07_Analysis\ConvertTo-AIText.ps1 -EvidenceFolder D:\Evidence\CASE01_EVT_... -IncludeAllEvents
```

`-IncludeAllEvents` adds every event as one line and can be very large.

## 7. Command-line use

Run these from the toolkit folder in an elevated PowerShell session where scripts are allowed (signed scripts, or a
process started with `powershell -ExecutionPolicy Bypass` where that is approved):

```powershell
.\Preflight.ps1                    -Destination D:\Evidence -Diagnostic
.\02_Collector\Collect.ps1         -Destination D:\Evidence -CaseId CASE01 -Authorized
.\02_Collector\Collect.ps1         -Destination D:\Evidence -CaseId CASE01 -Authorized -Profile AllEnabled   # only if specifically authorized
.\02_Collector\Inventory.ps1
.\02_Collector\OfflineAcquire.ps1  -SourceRoot G:\ -Destination D:\Evidence -CaseId CASE01 -Authorized
.\02_Collector\RawImage.ps1        -Source \\.\PhysicalDrive2 -Destination D:\Evidence -CaseId CASE01 -Authorized
.\03_Integrity\Verify.ps1          -EvidenceFolder D:\Evidence\CASE01_EVT_...
.\03_Integrity\Report.ps1          -EvidenceFolder D:\Evidence\CASE01_EVT_... -OutFile D:\Reports\case01.txt
```

`-AllowNonAdmin` (Collect) and `-LabSource` (OfflineAcquire) are for lab testing only and are recorded in the metadata.

## 8. Stop and contact the incident lead if

the authority or scope is unclear, the classification does not match, memory must be captured first, scripts are
blocked, there is not enough space, any hash does not match, or the evidence disk is shown as `SYSTEM`.

## 9. Limits

- Event log exports, targeted file copies and raw images only. No memory capture and no E01 output.
- Read-only access is a software control. It does not stop Windows writing to a volume mounted read-write; use a
  validated hardware write blocker or a read-only mount.
- Tested on one Windows 11 build with synthetic data and a disposable virtual disk. Not yet tested: a real external
  evidence disk, running from a physical USB stick, a hardware write blocker, other Windows builds, and the quality of
  AI verdicts. Details: `docs/KNOWN_LIMITATIONS.md` and `docs/TEST_MATRIX.md`.

## For developers

**Tests** (synthetic data only; each needs a new, empty lab folder with a short path):

```powershell
powershell -ExecutionPolicy Bypass -File .\REFAK_Handoff\source\REFAK_1.3\05_Test\Run-Tests.ps1 -LabRoot C:\lab1 -ResultsCsv C:\lab1_results.csv
```

The elevated suite creates, uses and deletes a 256 MB disposable virtual disk inside the lab folder. Run it from an
elevated PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\REFAK_Handoff\source\REFAK_1.3\05_Test\Run-ElevatedTests.ps1 -LabRoot C:\lab2 -ResultsCsv C:\lab2_results.csv
```

Add `-Toolkit <extracted edition folder>` to test a built edition instead of the source. Both suites refuse a lab folder
that already exists. The lab folders keep copies of this PC's event logs afterwards; delete them when done.

**Building a release:** see "How to work on it" in `REFAK_Handoff/HANDOFF.md`. `Build-Release.ps1` deletes its output
folder first, so copy the baseline zip and the release-only files (`INDEX.md`, `TEST_MATRIX.md`, `TEST_RESULTS.md`,
`results/`, `tools/Build-Release.ps1`) out of it before rebuilding.

## License

MIT. See [LICENSE](LICENSE).
