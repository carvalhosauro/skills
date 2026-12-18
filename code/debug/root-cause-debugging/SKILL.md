---
name: root-cause-debugging
description: Use when diagnosing or fixing a bug, regression, flaky test, build or CI failure, integration error, or unexpected slowdown. Also applies to diagnosis-only requests. For routine coverage work without a failure, use the project's normal testing workflow.
---

# Root cause debugging

Find the first point where behavior departs from the contract. Show how it produces
the symptom before changing the code. For a simple bug, a failing example and a
short trace may be enough.

Respect the requested scope. For diagnosis only, keep the workspace unchanged and
report the evidence. Follow project rules for test commands, isolation and concurrency.
Keep reproductions local and disposable. Never replay a live write to reproduce a bug.

## 1. Capture the failure

- Establish expected behavior from the request, contract or a known good case.
  Record the actual result and the first relevant error, including its cause chain.
- Run the smallest safe reproduction. Keep the failing input, command and relevant
  conditions so you can repeat it after the fix. Check that the failure matches the
  report. A broken setup or a run that selected zero tests proves nothing about the bug.
- If it only happens in CI or production, use existing traces and compare the failing
  revision, configuration and runtime with a working run. Keep secrets and customer
  data out of logs and reports.

## 2. Locate the divergence

Compare the closest passing case. Trace the bad value or missing event backwards
through callers, state changes and boundaries. Check relevant diffs against that path.
For a request crossing services, follow the same request ID and compare what each
side sent and received. If needed and in scope, add a temporary probe at the last
known good or first suspect boundary.

For example, if a free delivery quote becomes a charge, compare `0`, a positive
fee and an absent fee. If the service returns zero and the mapper replaces it with
a default, changing the invoice renderer would leave other consumers overcharging.

## 3. Test the explanation

State a falsifiable prediction. If X causes the failure, changing only X should
produce Y. Pick the cheapest check that distinguishes it from the next plausible
cause. Use a controlled input, trace or reversible experiment.

- **Order-dependent tests** — run the victim alone, then after the suspected
  predecessor in the same process. Shrink the preceding set while preserving order
  and starting each run clean. Check for leaked state and real cross-request bugs.
- **Intermittent failures** — preserve the seed, schedule or event order. Force the
  interleaving with a barrier or controlled clock when possible. Count failures
  over comparable runs. One passing retry cannot establish a fix.
- **Slowdowns** — compare the same workload and warm-up conditions. Measure the
  suspected operation separately from end-to-end latency.

If the prediction fails, remove your experimental change and revise the hypothesis.
If attempts keep failing, revisit the reproduction, shared state and design assumptions
before trying another patch. If evidence runs out, label the cause unconfirmed and
name the next observation that would distinguish the remaining explanations.

## 4. Fix and verify

When asked to fix a confirmed cause, reuse a failing test or add a regression test at
the affected behavior. See it fail for the right reason first. If automation is
impractical, keep an equivalent before/after check and state its limits.

Make the smallest change at the source. Preserve the passing case. Add a second
guard only if a distinct path can bypass the first. For asynchronous work, wait for
the relevant event or fresh state with a bounded timeout. Keep timing assertions
when timing itself is the contract.

Remove temporary probes. Run the unchanged regression check, the original reproduction
and relevant neighboring checks. If a check fails, compare against the baseline
before attributing it to unrelated work.

Report briefly in the user's language. Give the cause and decisive evidence, what
changed, the before/after results and any remaining uncertainty. Identify temporary
mitigations separately from verified fixes.
