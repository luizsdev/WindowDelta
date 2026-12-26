# WindowDelta

Find what changed in one macOS window after a UI action. WindowDelta returns pixel rectangles, explains which changes it filtered out, and can check for expected text in a changed region.

Use it to test a Save button, locate an updated counter, or choose a smaller crop for a vision model. The caller performs the action. WindowDelta never clicks, types, or retries it.

**Experimental · Apple Silicon · macOS 14+**
Swift 6.0 or later. **No Blood installation required.** The default WindowDelta product automatically selects Blood SIMD on macOS 15+ Apple Silicon when available, with a native Swift SIMD fallback on macOS 14 or when loading fails. [Read the comparison](BENCHMARK.md).

## Install with Swift Package Manager

In Xcode, choose **File → Add Package Dependencies**, enter `https://github.com/luizsdev/WindowDelta.git`, select version **0.2.1**, and add the **WindowDelta** library product to your macOS target.

In a Swift package, set `platforms: [.macOS(.v14)]` or higher and add this dependency to `Package.swift`:

```swift
.package(url: "https://github.com/luizsdev/WindowDelta.git", exact: "0.2.1")
```

Add the library to the target that uses it:

```swift
.product(name: "WindowDelta", package: "WindowDelta")
```

Then use `import WindowDelta`. See [the Swift example](#use-the-swift-module) below.

## Try it without screen access

With Xcode or Swift Command Line Tools installed:

```sh
git clone https://github.com/luizsdev/WindowDelta.git
cd WindowDelta
swift run windowdelta demo
```

The demo compares two in-memory images. Expect one 10 × 12 region at (61, 7). It also checks that a transient change and a change outside the requested area are filtered out.

## Watch a window

Grant your terminal Screen Recording access in macOS Privacy & Security. Keep the window visible, on one display, and the same size throughout the test.

```sh
swift run windowdelta list
# Replace 123 with a listed window ID and set the intended click coordinates.
swift run windowdelta watch 123 310 600
# Limit the search to a rectangle and check an expected line of text.
swift run windowdelta watch 123 310 600 80 770 1100 520 "Saved successfully"
```

Coordinates are **pixels from the top left of the window**. The list shows sizes in points. On a 2× display, multiply point coordinates by two. Arguments after the click are left, top, width, height and expected text.

When prompted, perform the action within two seconds. The CLI captures two baseline frames 250 ms apart, then two more frames 420 ms apart after the action window. JSON goes to stdout and the prompt goes to stderr. The CLI keeps images in memory. Expected text is a command-line argument and may appear in shell history. Avoid passing secrets.

- `candidateCount` counts changed regions. One label can produce many regions.
- `report.regions` includes pixel bounds, changed pixel count and a reason such as `candidate`, `small`, `cursor`, `unstable`, `possibleHover` or `outsideExpectedArea`.
- `textConfirmed` appears when a text check was requested. A successful run exits with zero even when this value is false. Inspect the JSON before deciding what to do.

## Use the Swift module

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

## Reuse an existing capture stream

If your app already has a BGRA CVPixelBuffer, use it directly. No second stream or display-sized BGRA copy is needed.

```swift
import CoreVideo
import Foundation
import WindowDelta

func snapshot(_ frame: CVPixelBuffer, windowInPixels: CGRect, scale: Int) throws -> Plane {
    let engine = try Engine(width: Int(windowInPixels.width), height: Int(windowInPixels.height), scale: scale)
    return try engine.plane(frame, crop: windowInPixels)
}
```

For frequent calls, retain an engine for each crop size. Use integer pixel coordinates within the source. The engine width and height must match the crop. Convert click and expected area coordinates to the crop's local origin. For a borrowed raw buffer, call `engine.plane(bgra: bytes, stride: rowBytes, crop: rect)` and validate the visible width yourself when rows have padding. The method reads synchronously. Only the output luma plane is allocated for the crop. The CVPixelBuffer overload locks and unlocks the source for reading. Do not mutate the buffer during conversion.

Engine, Plane, Region and Report are Sendable. Calls sharing one engine serialize access to scratch storage. A full-display crop includes any overlays already in those pixels. Use isolated Capture only if appropriate. Capture accepts windows intersecting a display and requests BGRA sample buffers. Recreate it after window size or scale changes.

## Automatic backend selection

Use **only the WindowDelta product** for a single application targeting macOS 14 and later. The default initializer already selects automatically.

```swift
import WindowDelta

let engine = try Engine(width: 1920, height: 1080, scale: 1, backend: .automatic)
print(engine.backend.active.rawValue) // "blood" or "swift"
```

| Environment | Automatic behavior |
| --- | --- |
| macOS 14 | Swift SIMD. The Blood loader is never entered. |
| macOS 15+ on Apple Silicon, usable kernel | Blood SIMD after a small mask self-test. |
| Missing, blocked, incompatible or failed kernel | Swift SIMD. |
| Recoverable kernel error during comparison | Recompute the same diff in Swift and stay on Swift for this backend value. |

Pass `backend: .swift` to avoid loading Blood. Check `engine.backend.active` after analysis to detect a fallback. The CLI also reports `backend` in JSON. The automatic loader caches discovery for the process lifetime. Restart after replacing a missing library. It cannot recover from native crashes. Invalid frames and other unrelated errors still propagate.

### Packaging a Mac app

SwiftPM copies the prebuilt kernel as a resource. Keep the generated `WindowDelta_WindowDelta.bundle` with command-line executables. The standalone build uses `libWindowDeltaKernel.dylib` next to its executable. Bundled resource and standalone copies must match the shipped digest. The main executable has no mandatory link to the macOS 15 library.

For a custom app bundle or hardened runtime, embed `Sources/Resources/libWindowDeltaKernel.dylib` from the pinned checkout in `Contents/Frameworks/` and sign it with the app team before signing the outer bundle. This location takes precedence and relies on the app's signing policy. Keep library validation enabled. Check the active backend in the finished app. Preserve the bundled [license notices](Vendor/Blood). A manual linker using SwiftPM object files should include the generated resource accessor when present.

The separate `WindowDeltaBlood` product remains available for existing macOS 15+ clients that explicitly link the static kernel and request `.blood`. This mode propagates kernel errors. Do not add it to a macOS 14 target. Both Blood adapters bracket calls with thread entry and exit.

See [the benchmark](BENCHMARK.md) for the measured tradeoff.

## Interpreting visual evidence

- Check `report.summary` first. For `.regions`, inspect `report.candidates`. A fragmented baseline-to-final diff returns `.wholeWindowChanged` without individual boxes. This is a coarse overflow signal. Excessive temporal fragmentation returns `.inconclusive`. Neither confirms an action.
- A dense horizontal band around the click can be a hover, even across a wide row. Pass `control: .toggle` only for a known small toggle. Set `pointerLeft: true` only after observing the pointer leave.
- OCR defaults to normalized full-line matching. Opt in to `matching: .contains` for substrings. Both trim, fold case and collapse whitespace. Substrings can mislead, for example “saved” in “not saved”. Use exact matches for consequential actions.
- For existing 0.1 clients, the default backend has changed. Luminance uses unbiased vImage rounding, which can shift threshold-edge differences by one level.

## What the result means

ScreenCaptureKit isolates the target window. Accelerate converts BGRA to luminance. The selected SIMD backend emits sparse masks, and Swift groups adjacent changes and filters unstable regions. OCR checks English and Brazilian Portuguese for a matching line that overlaps a changed region.

In a small 0.1 prototype experiment with TextEdit and a Safari test page, a macOS banner produced zero candidate regions in the isolated windows. An in-page reminder still produced candidates. Checking the expected text rejected the reminder and accepted the confirmation in the same location. These observations cover those examples only.

A changed region alone cannot establish that an action succeeded. A matching message that was already present can mislead OCR. Separate sheets, menus and popovers may be outside the captured window. Tiny, low-contrast and equal-luminance color changes can be missed. Fragmented scenes can lose region-level detail. Treat errors and ambiguous results as inconclusive, especially before repeating an action with side effects.

## Development

Run `swift run -c release windowdelta demo` to check the packaged kernel. For a standalone module, dynamic library and CLI outside SwiftPM, run `./build.sh` and keep both generated dylibs next to `.build/standalone/windowdelta` for acceleration.

Only contributors changing the Blood SIMD kernel need [Blood 0.0.23](https://github.com/anomalyco/blood/releases/tag/v0.0.23) and Python 3. The rebuild script produces a dynamic kernel, its digest and a static XCFramework for explicit linking. To regenerate it on Apple Silicon using the default Blood installation:

```sh
(cd Kernel && blood test && blood check && blood lint)
./rebuild-kernel.sh
./benchmark.sh
```

Commit the updated `Vendor/`, `Sources/Resources/` and `Sources/KernelDigest.swift` with any kernel changes. The consumer build never runs the regeneration script.

## License

[MIT](LICENSE). See the [Blood license](Vendor/Blood/LICENSE) and [third-party notices](Vendor/Blood/THIRD-PARTY-NOTICES.md) for the bundled kernel.
