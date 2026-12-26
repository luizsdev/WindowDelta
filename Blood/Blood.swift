internal import CWindowDelta
import WindowDelta

extension Backend {
  @available(macOS 15, *)
  public static let blood = Backend(current: { .blood }) { a, b, w, t, out in
    guard blood_thread_enter() == 0 else { throw VisionError.kernel }
    defer { blood_thread_leave() }
    let n = vision_diff(a, a.count, b, b.count, UInt64(w), t, &out, out.count)
    guard n > 0, n <= out.count + 1 else { throw VisionError.kernel }
    return Int(n - 1)
  }
}
