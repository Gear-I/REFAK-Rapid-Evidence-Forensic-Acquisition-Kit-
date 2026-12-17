# REFAK 1.3 – handoff notes (2026-12-17)

Read this first. It replaces the earlier conversation, which stayed on the other PC.

## Background
- Rob (a friend) built REFAK v1.2: a PowerShell toolkit a basic desktop-support tech runs from USB on a Windows PC isolated after a suspected compromise. Collected data goes to his organization's internal, approved AI tool to judge whether the PC was compromised. Next steps on his side: customer-support techs test it, then government approval if needed.
- The task was a spec to expand REFAK to four deployment modes (1 portable USB, 2 forensic workstation, 3 bootable USB, 4 local workstation), with hashing, logging, chain of custody, error handling, partial-acquisition reporting, verification, warnings, plus deliverables (editions, ISO if feasible, deployment docs, test matrix, results, limitations, changelog, SHA-256 manifest).
- Rules from the spec: synthetic lab data and disposable virtual disks only; never acquire personal files from the host; don't modify physical disks, partitions, firmware or security settings without explicit authorization; keep the v1.2 package unchanged as a baseline; never call anything validated without actual test results; distinguish software read-only controls from validated hardware write protection.
- The user asked: never mention PALADIN in anything for Rob.

## What's in this folder
| Path | What |
|---|---|
| `release/` | The deliverable (revision 6). `INDEX.md` maps each deliverable. `RELEASE_SHA256.txt` covers all 23 files. |
| `release/REFAK_1.3_Portable.zip`, `REFAK_1.3_Local.zip` | The two editions (differ only in `EDITION.txt` and the menu default). |
| `release/baseline/REFAK_Technician_v1.2.zip` | Rob's original, unchanged. SHA-256 `A535AF0A5FDFFB5E04D96B9982C3AF9A6E8EFB312412505BA43220A355E96819`. |
| `release/docs/` | DEPLOYMENT, CHANGELOG, KNOWN_LIMITATIONS, BOOTABLE_FEASIBILITY, TEST_MATRIX, TEST_RESULTS. |
| `release/results/` | Raw test result CSVs. |
| `source/REFAK_1.3/` | Editable source of 1.3 (build input). |
| `source/tools/Build-Release.ps1` | Builds both editions and the release manifest. |

## Status
**Done and tested**
- v1.2 tested: 7 defects found (D1 launcher blocked by default execution policy; D2 manifest lists its own hash file so Verify always fails; D3 wevtutil exit code lost; D4 no path-length check; D5 diagnostic stops at admin check; D6 no write probe; D7 mojibake in docs). All fixed in 1.3.
- 1.3: menu `Technician.ps1` options 1–8: live logs, drive inventory, offline collection, read-only mount guidance, raw image, verify, report, and **8 = convert event logs to text for the AI tool** (`07_Analysis/ConvertTo-AIText.ps1`).
- Non-admin suite `05_Test/Run-Tests.ps1`: **53/53** on both built editions (revisions 5 and 6, including T80 to T86 for the revision-4 fixes); 46/46 on revisions 3 and 4.
- Admin suite `05_Test/Run-ElevatedTests.ps1`: **8/8** (run 3) on the extracted revision-4 Portable zip, using a 256 MB disposable VHDX; earlier 8/8 on revision 2 (run 2). Run 1 found D8 (raw imaging of a device failed: FileStream bufferSize 0); fixed. The Local edition was not run elevated.
- Converter: tested on a real admin collection of ~93,000 events: ~16 s, evidence unchanged, REFAK's own PowerShell events tagged (since revision 4 the tag reads `[mentions REFAK script path, unverified]`). (That output contains the user's account name and is deliberately not included here.)

**Not done / not validated**
- Bootable ISO (mode 3): not built – no Hyper-V, VirtualBox or oscdimg on the test PC. A WinPE design is in `BOOTABLE_FEASIBILITY.md`.
- E01 output: not implemented (FTK Imager procedure covers it).
- Not tested: real external evidence disk, running from a physical USB stick, hardware write blocker, other Windows builds, quality of the AI tool's verdicts. All write protection is software-only.
- Revision-4 refusal paths not exercised with a real volume or device: a destination on the evidence volume (offline acquisition) or on the disk being imaged (raw imaging).

**Waiting on Rob** (the email draft to Rob is kept outside the repository and has not been sent)
1. Execution policy: sign the scripts, or approve `START_HERE_LAB.cmd` (process-scope Bypass)?
2. Remove the lab-only switches (`-AllowNonAdmin`, `-LabSource`) from a release build?

**Result CSVs:** since revision 5, no CSV in `release/results/` contains the test PC's user name. Three revision-3 CSVs had local paths with it; those paths now read `<LAB>\` and `<WORKSPACE>`, with nothing else changed.

## How to work on it
Windows PowerShell 5.1. Downloaded files carry Mark-of-the-Web; if scripts are blocked, run `Get-ChildItem -Recurse | Unblock-File` on this folder first.

Run the non-admin tests (needs a new, empty lab folder with a short path, e.g. `C:\lab1`):
```powershell
powershell -ExecutionPolicy Bypass -File .\source\REFAK_1.3\05_Test\Run-Tests.ps1 -LabRoot C:\lab1 -ResultsCsv C:\lab1_results.csv
```
(`-Toolkit <folder>` tests an extracted edition instead of the source; it defaults to the folder above `05_Test`.)
Run the admin tests (elevated PowerShell; creates and deletes a disposable VHDX in the lab folder):
```powershell
powershell -ExecutionPolicy Bypass -File .\source\REFAK_1.3\05_Test\Run-ElevatedTests.ps1 -LabRoot C:\lab2 -ResultsCsv C:\lab2_results.csv
```
(`-KeepVhd` keeps the disposable disk afterwards.)

Rebuild the release. **Warning:** `Build-Release.ps1` deletes `-Out` first, and the release-only files (`release/INDEX.md`, `release/docs/TEST_MATRIX.md`, `release/docs/TEST_RESULTS.md`, `release/results/`, `release/tools/Build-Release.ps1`) are not produced by the build. Copy them and the baseline zip aside, rebuild, copy the release-only files back, then re-hash. The script refuses a `-Baseline` or `-Source` inside `-Out`.
```powershell
Copy-Item .\release\baseline\REFAK_Technician_v1.2.zip C:\refak_baseline_v1.2.zip
.\source\tools\Build-Release.ps1 -Source .\source\REFAK_1.3 -Baseline C:\refak_baseline_v1.2.zip -Out .\release
.\source\tools\Build-Release.ps1 -Out .\release -ManifestOnly
```
Check the rebuilt baseline still has SHA-256 `A535AF0A…6819`.

**Release is revision 6 (rebuilt 2026-12-17).** Revision 6 changes only the test suite: T84 and T85 no longer depend on the host's logs or the toolkit folder name (`TEST_RESULTS.md` section 11; results in `release/results/v1.3r6_*`). Revision 5 before it: Corrects the documentation about credential material (offline collection copies the SAM, SECURITY and SYSTEM hives, which hold password hashes) and adds tests T80 to T86 for the revision-4 fixes (top entry of the CHANGELOG). Non-elevated suite 53/53 on the source and on both extracted editions (`TEST_RESULTS.md` section 10); elevated suite 8/8 on the revision-4 Portable edition (section 9), not rerun on revision 5. Results in `release/results/v1.3r5_*`. `RELEASE_SHA256.txt` now covers 23 files.

## Gotchas learned
- PowerShell variable names are case-insensitive (`$K` and `$k` are the same variable).
- In PS 5.1, `$PSScriptRoot` is empty inside `param()` defaults.
- Write UTF-8 explicitly; `Get-Content`/`Set-Content` defaults caused mojibake.
- Use `EventLogReader` rather than `Get-WinEvent` for big logs (0.7 s vs 203 s on the Security log).
- Keep lab paths short; deep paths hit MAX_PATH.
