# Reading evidence

Check `manifest.json` for failed iterations and `summary.json` for exclusions.
For runs from older CLI versions, regenerate summaries on private copies before
comparing. A missing end marker can otherwise include unrelated activity.

## Timing

- **Startup** — TTID measures the first display. TTFD depends on the app's
  fully drawn signal. Verify the ready marker represents usable content.
  Check synchronous initialization, I/O and layout in the startup interval.
- **Frames** — inspect janky and total frames together. Compare each run's p90
  with the refresh budget (1000 / Hz in ms). Missing frame ends can bias the
  distribution. Flag this before claiming an improvement.
- **CPU and stalls** — check `threads.main.state_breakdown_ms`, top slices,
  binder and GC. A long slice includes time off CPU. Running suggests CPU work,
  runnable suggests scheduling delay. Sleeping alone cannot identify a lock.
  Check which event overlaps the missed frame before attributing it.
- **React Native** — compare main, RenderThread and JS (`mqt_js`, `mqt_v_js`).
  Check item rendering and list recycling for scroll stalls. JS CPU alone
  cannot identify a component. Maestro also adds accessibility work to the UI.

For drill-down, use one iteration and a bounded interval on the trace clock.
Use the last complete recording window only after verifying the most recent
marker closed. For `--start none`, use the first delivered input within it
when present. Obtain the target process and thread IDs from the same trace.
Use `trace_processor_shell query --no-agent --quiet -f query.sql <trace.pftrace>`
and return aggregates.

```sql
SELECT ts, ts + dur AS end_ns, dur
FROM slice WHERE name = 'mobileperf:flow' ORDER BY ts DESC LIMIT 1;
```

Replace the three numeric placeholders below with the measured start, end
and main thread utid. Clip intervals at both boundaries.

```sql
WITH bounds(lo, hi, target) AS (VALUES (1000000, 2000000, 123))
SELECT state, sum(min(ts + dur, hi) - max(ts, lo)) / 1e6 AS ms
FROM thread_state, bounds
WHERE utid = target AND dur > 0 AND ts < hi AND ts + dur > lo
GROUP BY state ORDER BY ms DESC LIMIT 10;
```

## Memory

Each `iter-NN/memory.json` starts with PSS after warm-up, then one snapshot
per replay. Check PID continuity, PSS trajectory and available Java, native
and graphics categories. Categories need not sum to PSS. The summary reports
least-squares growth in MB per replay and final PSS across independent processes.
The CLI flags growth only when at least five valid processes all have positive
slopes and each exceeds the configured final-minus-first threshold (default 5 MB).
A positive signal warrants a longer run to distinguish cache growth from sustained
growth. Establish retention with separate heap evidence before claiming a leak.

## Validation

Use `mobileperf compare <base-dir> <candidate-dir>`. Keep app, flow hash, device,
Android version, refresh rate, mode, start, ready signal, replay count, build
settings and session state comparable. Record both commit IDs. Different build
versions may be intentional. Verify baseline and candidate are independent.

Require five valid observations for **each metric** on each side. A lower median
is an improvement only if the two-sided Mann–Whitney p-value is below 0.05
and the absolute median difference exceeds the baseline IQR. Treat `noise` as
inconclusive. Report absolute changes when a baseline is zero or negative.
