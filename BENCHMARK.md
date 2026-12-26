# WindowDelta 0.2.0 • Swift SIMD and Blood SIMD

Run `./benchmark.sh` on Apple Silicon with macOS 15 or later and Swift 6. No Blood installation, screen access or network calls are required.

The benchmark runs the same row-major algorithm with two implementations. Both compare absolute differences in 16-byte blocks, apply the same inclusive threshold and emit the same packed offset and bitmask. Swift handles partial blocks with a scalar tail. Both use the same grouping, temporal logic and report code. Each measurement alternates backend order and discards five warm-up rounds before recording 100 runs per backend. The harness verifies masks against a scalar reference for nine row widths and four thresholds, then checks equality of masks and reports for the timed inputs.

As of 0.2.1, validation also compares automatic dynamic loading with the scalar reference, simulates platform exclusion and missing code, injects a recoverable kernel error and checks concurrent use. The timing loop still compares the explicit Swift and static Blood backends. The following 0.2.0 results exclude dynamic loading and startup.

## Results on one M4 Pro, Swift 6.4, optimized build

Median analysis time in milliseconds. Sparse frames change a 160 × 24 rectangle. Dense frames change every pixel. Temporal analysis uses one changed pair plus two unchanged motion comparisons. Timings include backend invocation, including Blood thread entry and exit. Luminance planes are already in memory. Capture, conversion, frame waits, OCR and UI latency are excluded.

| Input | Swift pair | Blood pair | Swift temporal | Blood temporal |
|---|---:|---:|---:|---:|
| 1920 × 1080 sparse | 0.171 | 0.085 | 0.506 | 0.251 |
| 3024 × 1964 sparse | 0.482 | 0.243 | 1.424 | 0.713 |
| 3840 × 2160 sparse | 0.676 | 0.340 | 2.016 | 1.012 |
| 3840 × 2160 dense | 2.843 | 1.457 | 4.162 | 2.129 |

Blood saved about one millisecond in the sparse 4K temporal case. Use the native backend when macOS 14 compatibility or avoiding foreign code matters more. These synthetic inputs do not establish real-world detection accuracy or an end-to-end speedup.

## Recorded measurements

```text
Validation passed. Width workload stage backend p50_ms p95_ms
1920 sparse mask Swift 0.173416 0.290667
1920 sparse mask Blood 0.0863125 0.159208
1920 sparse pair Swift 0.1712915 0.181417
1920 sparse pair Blood 0.085083 0.090417
1920 sparse temporal Swift 0.505708 0.527084
1920 sparse temporal Blood 0.2505625 0.273667
3024 sparse mask Swift 0.478292 0.504291
3024 sparse mask Blood 0.239521 0.254292
3024 sparse pair Swift 0.481875 0.506959
3024 sparse pair Blood 0.2428335 0.256917
3024 sparse temporal Swift 1.4239785 1.476583
3024 sparse temporal Blood 0.7129375 0.755125
3840 sparse mask Swift 0.6857085 0.715875
3840 sparse mask Blood 0.339521 0.357125
3840 sparse pair Swift 0.6759375 0.714875
3840 sparse pair Blood 0.34025 0.359667
3840 sparse temporal Swift 2.015646 2.118583
3840 sparse temporal Blood 1.011708 1.067792
3840 dense mask Swift 1.7386455 1.7955
3840 dense mask Blood 0.34575 0.366917
3840 dense pair Swift 2.843333 2.982167
3840 dense pair Blood 1.457167 1.525083
3840 dense temporal Swift 4.1617915 4.324375
3840 dense temporal Blood 2.1289165 2.21125
```
