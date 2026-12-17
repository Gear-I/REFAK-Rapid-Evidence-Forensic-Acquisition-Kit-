# Stage 5 — acceptance tests (all pending)
Record OS build, tool versions, operator, date, expected/actual results and evidence for each test.
- Unauthorized invocation: must stop before creating output.
- Priority profile: compare EVTX channels with Event Viewer; confirm missing channel recorded as failed.
- AllEnabled: compare enumeration to independent inventory; document inaccessible channels.
- Nonadmin: verify failures visible; do not elevate automatically.
- Destination unavailable/full: verify failure is visible and partial evidence preserved.
- Repeat case ID: unique output directory, no overwrite.
- Hash verification: clean copy passes; modified/missing file fails; separately test extra file detection by manual inventory.
- FTK portable launch: confirm no prohibited driver or policy changes; verify test image against known source.
- Record duration, size, endpoint impact and EDR alerts; test only synthetic data.
- CSSP and software authority review results before release.
