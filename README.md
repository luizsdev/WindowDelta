# WindowDelta

Find what changed in one macOS window after a UI action. WindowDelta returns pixel rectangles, explains which changes it filtered out, and can check for expected text in a changed region.

Use it to test a Save button, locate an updated counter, or choose a smaller crop for a vision model. The caller performs the action. WindowDelta never clicks, types, or retries it.

**Experimental · Apple Silicon · macOS 15+**
Built locally with Swift 6.4 and [Blood 0.0.23](https://github.com/anomalyco/blood/releases/tag/v0.0.23). The build script produces a Swift module, a dynamic library with the Blood kernel linked in, and a CLI. There is no Swift Package Manager distribution yet.

## Try it without screen access

Install Xcode Command Line Tools and Blood 0.0.23. Check that both `swiftc` and `blood` are on your PATH.

```sh
git clone https://github.com/luizsdev/WindowDelta.git
cd WindowDelta
./build.sh
.build/windowdelta demo
```

The demo compares two in-memory images. Expect one 10 × 12 region at (61, 7). It also checks that a transient change and a change outside the requested area are filtered out.

## Watch a window

Grant your terminal Screen Recording access in macOS Privacy & Security. Keep the window visible, on one display, and the same size throughout the test.

```sh
.build/windowdelta list
# Replace 123 with a listed window ID and set the intended click coordinates.
.build/windowdelta watch 123 310 600
# Limit the search to a rectangle and check an expected line of text.
.build/windowdelta watch 123 310 600 80 770 1100 520 "Saved successfully"
```

Coordinates are **pixels from the top left of the window**. The list shows sizes in points. On a 2× display, multiply point coordinates by two. Arguments after the click are left, top, width, height and expected text.

When prompted, perform the action within two seconds. The CLI captures two baseline frames 250 ms apart, then two more frames 420 ms apart after the action window. JSON goes to stdout and the prompt goes to stderr. The CLI keeps images in memory. Expected text is a command-line argument and may appear in shell history. Avoid passing secrets.

- `candidateCount` counts changed regions. One label can produce many regions.
- `report.regions` includes pixel bounds, changed pixel count and a reason such as `candidate`, `small`, `cursor`, `unstable`, `possibleHover` or `outsideExpectedArea`.
- `textConfirmed` appears when a text check was requested. A successful run exits with zero even when this value is false. Inspect the JSON before deciding what to do.

## Use the Swift module

For a local Swift tool, build WindowDelta, then compile your client with the same toolchain. Keep the library next to the executable.

```sh
swiftc -I .build -L .build -lWindowDelta -Xlinker -rpath -Xlinker @executable_path client.swift -o .build/client
```

Example for an app that already owns BGRA buffers, with no screen permission required by the comparison itself:

```swift
import Foundation
import WindowDelta

func changedRegions(old: [UInt8], new: [UInt8]) throws -> [CGRect] {
    let engine = try Engine(1920, 1080, 1) // width, height, pixels per point
    let before = try engine.plane(old)
    let after = try engine.plane(new)
    let report = try engine.analyze(
        before: before, after: after, click: CGPoint(x: 310, y: 600))
    return report.candidates.map(\.rect)
}
```

Use `plane(_:stride:)` for padded rows. Reuse one engine per serial stream. For a live Mac window, create `let capture = try await Capture(id: windowID)`, get frames with `try await capture.frame()` and compare with `capture.engine`. Pass `earlier:` and `settled:` to filter motion. Call `try confirms("Saved successfully", in: area, report: report, final: settled)` for an optional local Apple Vision check. Use the same final frame for both operations.

## What the result means

ScreenCaptureKit isolates the target window. Accelerate converts BGRA to luminance. Blood SIMD emits sparse masks, and Swift groups adjacent changes and filters unstable regions. OCR checks English and Brazilian Portuguese for a matching line that overlaps a changed region.

In a small local experiment with TextEdit and a Safari test page, a macOS banner produced zero candidate regions in the isolated windows. An in-page reminder still produced candidates. Checking the expected text rejected the reminder and accepted the confirmation in the same location. These observations cover those examples only.

A changed region alone cannot establish that an action succeeded. A matching message that was already present can mislead OCR. Separate sheets, menus and popovers may be outside the captured window. Tiny, low-contrast and equal-luminance color changes can be missed. Extremely fragmented frames can throw an error. Treat errors and ambiguous results as inconclusive, especially before repeating an action with side effects.

## Development

```sh
(cd Kernel && blood test && blood check && blood lint)
./build.sh
.build/windowdelta demo
```

## License

[MIT](LICENSE)
