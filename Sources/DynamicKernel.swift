import CryptoKit
import Foundation
import os

extension Backend {
  // Each automatic backend value owns its failure state. A new engine can try again.
  package static func selecting(supported: Bool, load: () -> Diff?) -> Backend {
    guard supported, let fast = load() else { return .swift }
    let disabled = OSAllocatedUnfairLock(initialState: false)
    return Backend(current: { disabled.withLock { $0 ? .swift : .blood } }) { a, b, w, t, out in
      if !disabled.withLock({ $0 }) {
        do {
          let count = try fast(a, b, w, t, &out)
          guard count >= 0, count <= out.count else { throw VisionError.kernel }
          return count
        } catch VisionError.kernel {
          disabled.withLock { $0 = true }
        }
      }
      return try Backend.swift.diff(a, b, w, t, &out)
    }
  }
}

#if arch(arm64)
  @available(macOS 15, *)
  enum DynamicKernel {
    typealias Enter = @convention(c) () -> Int32
    typealias Leave = @convention(c) () -> Void
    typealias Diff =
      @convention(c) (
        UnsafePointer<UInt8>, Int, UnsafePointer<UInt8>, Int, UInt64, UInt8,
        UnsafeMutablePointer<UInt64>, Int
      ) -> UInt64

    // Never search PATH, the current directory, or an arbitrary library name.
    // A missing SwiftPM bundle must not invoke Bundle.module's fatalError.
    static let shared: Backend.Diff? = {
      let app = Bundle.main
      let name = "libWindowDeltaKernel.dylib"
      let isApp = app.bundleURL.pathExtension == "app"
      if isApp, let frameworks = app.privateFrameworksURL,
        let kernel = load(frameworks.appendingPathComponent(name).path)
      {
        return kernel
      }
      let roots = [app.resourceURL, app.executableURL?.deletingLastPathComponent()].compactMap {
        $0
      }
      for root in roots {
        var locations = [
          root.appendingPathComponent("WindowDelta_WindowDelta.bundle/Contents/Resources"),
          root.appendingPathComponent("WindowDelta_WindowDelta.bundle"),
        ]
        #if !SWIFT_PACKAGE
          if !isApp { locations.append(root) }
        #endif
        for directory in locations {
          let file = directory.appendingPathComponent(name)
          guard let data = try? Data(contentsOf: file),
            SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == kernelDigest
          else { continue }
          if let kernel = load(file.path) { return kernel }
        }
      }
      return nil
    }()

    private static func load(_ path: String) -> Backend.Diff? {
      guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL | RTLD_FIRST) else { return nil }
      guard let e = dlsym(handle, "blood_thread_enter"),
        let l = dlsym(handle, "blood_thread_leave"),
        let d = dlsym(handle, "vision_diff")
      else {
        dlclose(handle)
        return nil
      }
      let enter = unsafeBitCast(e, to: Enter.self)
      let leave = unsafeBitCast(l, to: Leave.self)
      let run = unsafeBitCast(d, to: Diff.self)
      // Keep the successful handle alive for process lifetime, including thread-exit hooks.
      let kernel: Backend.Diff = { a, b, w, t, out in
        guard enter() == 0 else { throw VisionError.kernel }
        defer { leave() }
        let n = run(a, a.count, b, b.count, UInt64(w), t, &out, out.count)
        guard n > 0, n <= out.count + 1 else { throw VisionError.kernel }
        return Int(n - 1)
      }
      var words = [UInt64](repeating: 0, count: 2)
      var sample = [UInt8](repeating: 0, count: 17)
      sample[0] = 39
      sample[15] = 40
      sample[16] = 255
      guard (try? kernel(Array(repeating: 0, count: 17), sample, 17, 40, &words)) == 2,
        words == [32768, (16 << 16) | 1]
      else { return nil }
      return kernel
    }
  }
#endif
