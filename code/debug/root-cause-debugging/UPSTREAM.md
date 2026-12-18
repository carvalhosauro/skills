Source: https://github.com/obra/superpowers
Path: /skills/systematic-debugging
License: MIT
Pinned: v7.0.2 @ 22f0b463e7a5e579904dd6211a520321035526f7

## Local changes

- Renamed to `root-cause-debugging` so the installed Superpowers skill can coexist.
  Copied `LICENSE` from the upstream root.
- Rewrote the four phases as a standalone workflow, including diagnosis-only requests,
  a passing control, explicit predictions and verification against the original symptom.
- Replaced the fixed three-attempt architecture verdict with a reassessment of the evidence.
- Condensed tracing, defense in depth and condition-based waiting into the main file.
  Omitted the project-specific TypeScript example and the npm-only test search script.
  Use the target project's runner and preserve test order and process state.
- Added local evaluation scenarios under `tests/`.
