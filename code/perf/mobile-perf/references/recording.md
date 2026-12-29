# Device and flow setup

The local CLI supports Android 12+ full capture. Android 8–11 basic capture,
Hermes sampling and heap attribution are pending. Check `mobileperf record --help`
before using a different build. Use the project's tool paths. The CLI expects
`adb`, Maestro, Java 17+ and `trace_processor_shell` on PATH, or `MOBILEPERF_TP`
for the trace processor. Offline PSS analysis needs only the CLI.

For a local checkout with the existing WSL tool layout, enable the missing
tools just for this session. Check the paths first and keep working overrides.

```bash
export JAVA_HOME="$(mise where java@temurin-17)"
export PATH="$HOME/.maestro/bin:$JAVA_HOME/bin:$HOME/repo/me/mobileperf/bin:$PATH"
```

1. Read `perf/mobileperf.yaml` and verify the installed build targets homolog.
   The YAML declaration alone cannot verify a backend. Review `critical_flows`,
   `forbidden`, `setup_flow` and all referenced files. Keep recordings private
   and ignored by Git. Prefer an existing test session. Maestro debug output and
   screenshots may contain private data even after log redaction.
2. Run `mobileperf doctor` with the same config and device as the recording.
   Use `--serial` when several devices are connected. Stop on blocking problems.
   Use a release build. Prefer a dedicated profileable build, required for memory.
   Check refresh rate, battery above 50%, thermal stability and an unlocked screen.
   Avoid concurrent captures. Emulator results support relative comparisons only.
3. Explore via Maestro's hierarchy if available. Read one screen at a time, use
   stable resource IDs or React Native testIDs and assert the final state. Stop
   before any irreversible action. Avoid screenshots and animation waits during
   measurement. Write a single-purpose flow under `perf/flows/` when authorized.
   Keep lifecycle commands out of all documents. Static subflows are validated.
   Configuration paths resolve from the app root, subflows from the calling file.

This example ends when the catalog becomes visible after a cold start.

```yaml
# Measures cold start to the catalog. Use --start cold.
appId: com.example.app
---
- assertVisible:
    id: "catalog.list"
```

Replace example IDs with observed IDs. For scrolling use `--start none`, enter
the correct screen first and restore it on every replay. A cold start stops
the process and preserves app data. Neither mode should mix several journeys.

```bash
set -o pipefail
probe_dir=$(mobileperf record --flow perf/flows/catalog.yaml --start cold -n 1 | jq -er .run_dir) &&
  mobileperf summarize "$probe_dir"
```

Verify the replay, markers and target process before scaling up. A probe runs
a warm-up by default. Pick the requested mode and review the output before
starting another run.

```bash
timing_dir=$(mobileperf record --flow perf/flows/catalog.yaml --start cold -n 10 | jq -er .run_dir) &&
  mobileperf summarize "$timing_dir"
```

```bash
memory_dir=$(mobileperf record --flow perf/flows/round-trip.yaml --mode memory --processes 5 -n 10 | jq -er .run_dir) &&
  mobileperf summarize "$memory_dir"
```

For memory, each process cold-starts once. The flow must return to the starting
screen every time, including during warm-up. A process restart invalidates the series.
