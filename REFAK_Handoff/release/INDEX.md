# REFAK 1.3.0-dev release set, revision 4 (2026-12-17)

| # | Deliverable | Location | Status |
|---|---|---|---|
| 1 | Updated development package | `REFAK_1.3_Portable.zip` / `REFAK_1.3_Local.zip` (same source; `05_Test` suites included) + `tools/Build-Release.ps1` | Delivered |
| 2 | Non-bootable portable USB edition | `REFAK_1.3_Portable.zip` | Delivered; non-elevated and elevated suites pass; running from a physical USB stick not tested |
| 3 | Local workstation edition | `REFAK_1.3_Local.zip` | Delivered; validated (non-elevated); includes evidence-to-text converter for AI review (menu option 8) |
| 4 | Bootable ISO prototype | `docs/BOOTABLE_FEASIBILITY.md` | **Not delivered**: no ISO tooling, hypervisor or elevation on the build host |
| 5 | Deployment instructions, each mode | `docs/DEPLOYMENT.md` | Delivered |
| 6 | Compatibility and functionality test matrix | `docs/TEST_MATRIX.md` | Delivered |
| 7 | Documented runtime test results | `docs/TEST_RESULTS.md`, `results/*.csv` | Delivered: non-elevated 46/46 (both editions, revision 4), elevated 8/8 (run 2, revision 2; **not re-run on revision 4**) |
| 8 | Known limitations and unresolved defects | `docs/KNOWN_LIMITATIONS.md` | Delivered |
| 9 | Version history and change log | `docs/CHANGELOG.md` | Delivered |
| 10 | SHA-256 release manifest | `RELEASE_SHA256.txt` (and `PACKAGE_SHA256.txt` inside each zip) | Delivered |

Baseline: `baseline/REFAK_Technician_v1.2.zip`, unchanged
(SHA-256 a535af0a5fdffb5e04d96b9982c3af9a6e8efb312412505ba43220a355e96819).
