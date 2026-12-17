# Mode 3 (bootable USB) - feasibility assessment

Result for this cycle: **no bootable ISO was built.** Validation was not possible on the development host:
- No ISO authoring tool present (`oscdimg` from the Windows ADK, or `xorriso`).
- No hypervisor for isolated VM testing: Windows 11 Home has no Hyper-V, and VirtualBox/QEMU are not installed.
  The requirement to validate in a VM before physical hardware therefore cannot be met here.
- No elevation in the test session (needed for WinPE image servicing with DISM).

## Recommended design (to build when the above are available)
Base: **WinPE (Windows ADK + WinPE add-on, amd64)** with optional components WinPE-WMI, WinPE-NetFX,
WinPE-Scripting, WinPE-PowerShell, WinPE-StorageWMI. Reason: REFAK 1.3 options 3 to 7 use only PowerShell 5.1,
CIM and .NET, which these components supply. A Linux base would need a rewrite.

Evidence protection inside WinPE:
1. In the WinPE image, set the SAN policy to OfflineAll so that newly found disks stay offline and are not
   auto-mounted writable. The command is `diskpart: san policy=OfflineAll`, or an unattend `SanPolicy`=4
   (Microsoft-Windows-PartitionManager).
2. Bring an evidence disk online read-only only when needed: `Set-Disk -Number N -IsReadOnly $true` first, then
   `Set-Disk -IsOffline $false`. The order matters.
3. Write evidence only to a destination disk the examiner explicitly brings online read-write.
4. Still a software control; hardware blockers remain the reference.

Firmware compatibility to test (VM first, then physical):
| Item | Plan |
|---|---|
| UEFI | WinPE `MakeWinPEMedia /ISO` produces a UEFI-bootable ISO (`efisys.bin`) |
| Legacy BIOS | Same ISO via `etfsboot.com`; must be tested |
| Secure Boot | WinPE boot files are Microsoft-signed, so Secure Boot should pass while unmodified. Adding unsigned drivers breaks it |
| USB | `MakeWinPEMedia /UFD`. FAT32 is needed for UEFI boot; files over 4 GB need a split WIM or a second partition |

VM validation steps: Hyper-V Gen 2 VM (UEFI + Secure Boot) and Gen 1 VM (BIOS), each with an attached disposable
VHDX holding the synthetic tree from `05_Test/New-SyntheticEvidence.ps1`. Confirm the evidence disk is offline at boot,
run Inventory, offline acquisition and raw image, then compare the VHDX hash before and after (same as test E08).
