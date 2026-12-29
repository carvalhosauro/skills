---
name: mobile-perf
description: Profile Android and React Native apps with mobileperf, Maestro and Perfetto. Use for slow launches, dropped frames, UI stalls, CPU or memory growth, and comparisons of recorded runs. Supports offline analysis of existing run directories.
---

# Android performance

Measure a specific user journey. Report in the user's language. Keep app changes
and device actions within the request. A request to analyze existing data needs
no device, app installation or code changes.

## Pick the entry point

- **Existing run** — read `manifest.json` and `summary.json`. For a report-only
  review preserve the originals. Use a private scratch copy if a command will
  write a summary. Check build, backend provenance, app, device, flow, start mode
  and sample counts. Reject debug builds and production captures. Resolve unknown
  provenance before relying on the numbers. Never read raw traces into context.
- **New recording** — follow [device and flow setup](references/recording.md).
  Verify homolog, authorized device access and a free device before launching.
  Keep orders, payments, messages and every configured forbidden action out of
  exploration, setup, subflows and measured steps.
- **Two runs** — check comparability and use [analysis](references/analysis.md).
  Use the CLI's verdict and report its warnings and skipped metrics.

## Interpret the run

Read [analysis](references/analysis.md) for the symptom at hand. Separate startup
from interaction. Check `notes`, failed iterations and per-metric sample counts
before ranking results. A missing metric is unknown. Use at least five valid
samples per side for a finding, preferably ten. One probe can select a flow.
For memory the sample is an independent process, never a replay within one.

Choose up to three symptoms by user impact. Connect each to a measured interval
or memory series. Distinguish running, runnable and blocked time. Require the
matching symbols or source maps before naming code hidden by minification.
State uncertainty when the data supports multiple explanations.

## Report

Give a short summary and rank findings by user impact and effort. For a saved
report use `perf/reports/<date>-<topic>.md` in the app, or `perf-findings.md`
outside it. Respect read-only requests. Use one JSON block per finding following
[the finding schema](schemas/finding.schema.json). Include the exact reproducible
command or SQL, sample size, median and p90 with units, run identifiers and an
explicit validation criterion. Scrub sensitive paths, identifiers and values.
Leave unsupported estimates and code locations null. If evidence is insufficient,
explain the missing measurement and skip the finding.

Only implement optimizations on request. Repeat the same protocol on the
candidate and check adjacent metrics for regressions.
