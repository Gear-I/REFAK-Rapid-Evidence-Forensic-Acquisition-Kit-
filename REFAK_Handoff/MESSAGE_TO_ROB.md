Subject: REFAK 1.3: test results, AI-ready log summaries, and why v1.2 should not be used

Hi Rob,

I've tested REFAK v1.2 and built 1.3 from it. The v1.2 package is kept unchanged as the baseline.

**v1.2 should not be used as is.** Two blocking defects:
- It won't start on a default Windows 11 machine. The default PowerShell execution policy blocks the scripts.
- Every collection fails its own integrity check, so every run ends "STOP / ESCALATE" even when the exports worked.

Both are fixed in 1.3, along with missing error codes for failed log exports and no check on path length.

**What 1.3 adds:**
- Guided menu: live event logs, a drive list that marks the PC's own OS disk, collection from an offline Windows drive, raw imaging with before/after hashes, verification and reports
- Acquisition log and chain-of-custody record for each case
- Portable (USB) and Local editions
- **New: event logs to text for your internal AI tool (menu option 8).** The .evtx files can't be pasted into an AI. Option 8 checks the evidence hashes first, then writes a separate folder with:
  - a summary: which logs were collected, how far back they go, logon activity and items to review
  - the security-relevant events as plain text, split into files of about 300 KB for upload limits
  - a ready-made prompt asking the AI for a compromise verdict with confidence, the exact events behind it, a timeline, what the logs can't show, and next steps for the tech

  REFAK's own PowerShell activity is labelled so the AI doesn't flag the toolkit itself. The text includes account names and IP addresses, so it should only go to your approved tool.

**Test results.** Windows 11 test PC, synthetic data and a disposable virtual disk only:
- Standard user: 46 of 46 tests pass on both editions, including 9 for option 8.
- Administrator: 8 of 8 pass, covering the Security log, a read-only virtual evidence disk that refused writes, collection from it, and a raw image whose hashes matched before and after. These were run on the build before option 8 was added; the collection and imaging scripts haven't changed since.
- On a real collection of about 93,000 events, option 8 took about 16 seconds and left the evidence unchanged.

**Not validated or not delivered:**
- Bootable ISO: not built (no ISO tools or virtual machine software on the test PC). A Windows PE design is in the docs.
- E01 output: not implemented. That stays with FTK Imager.
- Not tested yet: a real external disk, running from a physical USB stick, a hardware write blocker, other Windows builds, and how well the AI tool judges the output. All read-only protection is software-only.

**Decisions needed from you:**
1. Execution policy: sign the scripts, or approve the lab launcher (which bypasses the policy for that one window only)?
2. Should the two lab-only test switches be removed from the release build? The menu never uses them.

The release set has a SHA-256 hash for every file, plus deployment instructions, test matrix, results, known limitations and the changelog.

Suggested next step: one acquisition from a physical test disk behind a write blocker, then run option 8 on it and try the output in your AI tool.

Thanks,
[Your name]
