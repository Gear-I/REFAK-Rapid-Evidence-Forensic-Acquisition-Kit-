# REFAK 1.3 - Deployment instructions

Status: development candidate. Nothing here is a production authorization (see `06_Authorization/ReleaseGate.md`).
All modes need 64-bit Windows PowerShell 5.1 on Windows 11 (build 22000 or later). No installation, no
third-party binaries, no drivers. REFAK uses only `powershell.exe`, `wevtutil.exe` and built-in .NET/CIM.

## Before any mode

1. Verify the package: compare every file with `PACKAGE_SHA256.txt` on a trusted machine
   (`Get-FileHash -Algorithm SHA256`). Compare the zip with `RELEASE_SHA256.txt`.
2. If the zip came through a browser or e-mail, Windows marks the files as downloaded (Mark of the Web).
   After the hashes match, run `Get-ChildItem -Recurse | Unblock-File` in the package folder, or extract it
   with a tool that does not carry the mark across.
3. Prepare an evidence destination folder that already exists, on separate evidence media where possible.
   Keep the destination path short (REFAK refuses case folders longer than 180 characters).

### Execution policy

Windows 11 client editions default to `Restricted`, which blocks every script. This was confirmed on the
test host: v1.2's `START_HERE.cmd` could not run at all (test T02). Pick one of these, as decided by the release authority:

| Option | How | Notes |
|---|---|---|
| A. Signed scripts (recommended for release) | Sign all `.ps1` files with an organization code-signing certificate; hosts use `AllSigned` or `RemoteSigned` by policy | No per-run override. Signing is not done in this package. |
| B. Lab launcher | `START_HERE_LAB.cmd` | Adds `-ExecutionPolicy Bypass` for that one PowerShell process only. It does not change the machine or user setting, and a Group Policy setting still overrides it. Use it only where approved. |
| C. Stop | `START_HERE.cmd` shows the block and exits 1 | This is the v1.2 behaviour |

REFAK never changes the persistent execution policy.

## Mode 1 - Non-bootable portable USB (live host)

1. Copy the **Portable** edition folder to an ordinary USB drive (FAT32/exFAT/NTFS). No boot sector needed.
2. Prefer a second USB drive or partition for evidence. If evidence goes to the toolkit drive, use a separate
   top-level folder. REFAK refuses a destination inside the toolkit folder.
3. On the target host, open an elevated Command Prompt, then run `E:\REFAK_1.3\START_HERE.cmd`
   (or the lab launcher). Choose `1` (Diagnostic) first and fix every BLOCK finding.
4. Choose `2`, enter the case ID and destination, choose the profile, then type `AUTHORIZED`.
5. Record the evidence folder path, State and manifest SHA-256 shown on screen. The same hash is saved
   beside the folder in `<folder>.manifest-sha256.txt`.
6. Exit codes: 0 complete, 1 failure, 2 partial.

Host changes caused by a Mode 1 run (documented, cannot be avoided by a live tool):
- Process creation of `powershell.exe` and `wevtutil.exe`. This can create Prefetch files, Security 4688 events
  (if auditing is enabled), PowerShell engine events (Windows PowerShell log 400/403/600) and,
  if enabled by policy, script block logging (4104) and transcription.
- Event log service reads. `wevtutil epl` reads the channel and does not clear it.
- Diagnostic and collection create and delete a write-probe file inside the destination folder.
- Nothing is written to the toolkit folder (test T50). Nothing outside the destination is written by REFAK itself
  (test T51 checks the destination; OS-generated artifacts above are outside REFAK's control).
- If the destination is on the host OS volume, preflight warns: writing evidence there changes the host disk.

## Mode 2 - Forensic workstation (offline evidence media)

1. Install nothing. Copy the **Local** or **Portable** edition to the workstation.
2. Attach evidence **behind a validated hardware write blocker**, or for disk images use
   `Mount-DiskImage -ImagePath <file> -Access ReadOnly`. Do not plug evidence directly into a read-write port
   unless the examiner accepts the risk. Windows may mount NTFS read-write and replay the journal.
3. Run Technician option `3` (or `02_Collector\Inventory.ps1`). The disk holding the running OS is marked
   `SYSTEM` and is never a valid source. Confirm the evidence disk by model, serial and size.
4. Targeted acquisition: option `4`, giving the evidence volume root (e.g. `G:\`). It collects registry
   hives (SAM, SECURITY, SOFTWARE, SYSTEM, DEFAULT), event logs, Prefetch, Amcache, SRUM, scheduled tasks,
   NTUSER.DAT and UsrClass.dat. **SAM, SECURITY and SYSTEM together contain local account password hashes,
   cached domain logon data and other system secrets**: treat the case folder as highly sensitive. It does not
   collect user documents or browser data. Locked or unreadable files are journaled as Failed
   and the case is marked Partial.
5. Raw image: option `5`, with `\\.\PhysicalDriveN` (elevated) or an image file. REFAK hashes the
   source before imaging, during imaging and after imaging, then hashes the image file. Free space equal to the
   source size is required. **E01 output is not implemented**: use the FTK Imager procedure (`01_FTK`).

Read-only controls: REFAK opens sources with read-only handles. This is a **software** control.
It does not stop Windows writing to a volume mounted read-write. Hardware write protection must be validated
separately (see `KNOWN_LIMITATIONS.md`).

## Mode 3 - Bootable USB

Not delivered in 1.3. See `BOOTABLE_FEASIBILITY.md`. Options 3 to 7 are written so they can run unchanged from a
WinPE environment that includes the PowerShell optional component. This has not been tested.

## Mode 4 - Local workstation (analysis of acquired evidence)

1. Extract the **Local** edition to a local folder, e.g. `C:\Tools\REFAK_1.3`. No USB is involved.
   The Local edition's menu defaults to option `6` (Verify).
2. Option `6`: verify an evidence folder against its `SHA256.csv`. Any modified, missing or extra file fails.
3. Option `7`: report. It writes `<folder>.report.txt` beside the folder, never inside it.
4. Option `8`: convert the event logs in an evidence folder to text for AI review. It writes `<folder>.text`
   beside the folder (never inside it) and refuses a folder that fails verification. Give `SUMMARY.md`, `PROMPT.txt`
   and the `key_events` file(s) **only to the organization's approved AI tool**. The extract contains account
   names, host names and IP addresses. Treat AI output as leads to confirm against the original evidence.
   For a narrower extract: `ConvertTo-AIText.ps1 -EvidenceFolder <folder> -Since 2026-12-01`. `-IncludeAllEvents`
   adds every event as one line each; this is large (about 93,000 events made 100 files and took 2.5 minutes in testing).
5. Analyze copies only. Record the manifest hash in the trusted case system.

## Command-line use (all modes)

```
.\02_Collector\Collect.ps1        -Destination D:\Evidence -CaseId CASE01 -Authorized [-Profile AllEnabled]
.\02_Collector\Inventory.ps1
.\02_Collector\OfflineAcquire.ps1 -SourceRoot G:\ -Destination D:\Evidence -CaseId CASE01 -Authorized
.\02_Collector\RawImage.ps1       -Source \\.\PhysicalDrive2 -Destination D:\Evidence -CaseId CASE01 -Authorized
.\03_Integrity\Verify.ps1         -EvidenceFolder D:\Evidence\CASE01_EVT_...
.\03_Integrity\Report.ps1         -EvidenceFolder D:\Evidence\CASE01_EVT_... -OutFile D:\Reports\case01.txt
```
`-AllowNonAdmin` (Collect) and `-LabSource` (OfflineAcquire) are for lab testing only and are recorded in metadata.
