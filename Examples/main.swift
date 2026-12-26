import AppKit
import ScreenCaptureKit
import WindowDelta

func emit(_ report: Report, backend: Backend, confirmed: Bool? = nil) throws {
  struct Result: Encodable {
    let backend: String
    let report: Report
    let candidateCount: Int
    let textConfirmed: Bool?
  }
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
  print(
    String(
      decoding: try encoder.encode(
        Result(
          backend: backend.active.rawValue, report: report, candidateCount: report.candidates.count,
          textConfirmed: confirmed)),
      as: UTF8.self))
}

func demo() throws {
  let engine = try Engine(71, 47, 1)
  var bytes = [UInt8](repeating: 25, count: 71 * 47 * 4)
  for i in stride(from: 3, to: bytes.count, by: 4) { bytes[i] = 255 }
  let before = try engine.plane(bytes)
  for y in 7..<19 {
    for x in 61..<71 {
      let i = (y * 71 + x) * 4
      for j in 0..<3 { bytes[i + j] = 200 }
    }
  }
  let after = try engine.plane(bytes)
  let click = CGPoint(x: 22, y: 22)
  let report = try engine.analyze(before: before, after: after, click: click)
  guard report.candidates.count == 1,
    report.candidates.first?.rect == CGRect(x: 61, y: 7, width: 10, height: 12),
    try engine.analyze(before: before, after: after, click: click, settled: before).candidates
      .isEmpty,
    try engine.analyze(
      before: before, after: after, click: click,
      expectedArea: CGRect(x: 0, y: 0, width: 20, height: 20)
    ).candidates.isEmpty
  else { throw VisionError.kernel }
  try emit(report, backend: engine.backend)
}

let usage = """
  Usage:
    windowdelta demo
    windowdelta list
    windowdelta watch WINDOW_ID CLICK_X CLICK_Y [LEFT TOP WIDTH HEIGHT "expected text"]
  """
@MainActor func run() async throws {
  let a = Array(CommandLine.arguments.dropFirst())
  if a == ["demo"] {
    try demo()
    return
  }
  if a.isEmpty || a == ["--help"] {
    print(usage)
    return
  }
  _ = NSApplication.shared
  if a == ["list"] {
    let content = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    print("ID\tSize (points)\tApplication")
    for window in content.windows
    where window.windowLayer == 0 && window.frame.width > 1 && window.frame.height > 1 {
      print(
        "\(window.windowID)\t\(Int(window.frame.width))x\(Int(window.frame.height))\t\(window.owningApplication?.applicationName ?? "Unknown")"
      )
    }
    return
  }
  guard a.first == "watch", a.count == 4 || a.count == 9, let id = UInt32(a[1]), let x = Int(a[2]),
    let y = Int(a[3])
  else { throw VisionError.input }
  let c = try await Capture(id: id)
  guard (0..<c.engine.w).contains(x), (0..<c.engine.h).contains(y) else {
    throw VisionError.dimensions
  }
  var area: CGRect?
  if a.count == 9 {
    guard let left = Int(a[4]), let top = Int(a[5]), let width = Int(a[6]), let height = Int(a[7]),
      width > 0, height > 0
    else { throw VisionError.input }
    area = CGRect(x: left, y: top, width: width, height: height)
  }
  let early = try await c.frame()
  try await Task.sleep(nanoseconds: 250_000_000)
  let before = try await c.frame()
  FileHandle.standardError.write(Data("Perform the action now (2 seconds).\n".utf8))
  try await Task.sleep(nanoseconds: 2_000_000_000)
  let after = try await c.frame()
  try await Task.sleep(nanoseconds: 420_000_000)
  let final = try await c.frame()
  let report = try c.engine.analyze(
    before: before, after: after, click: CGPoint(x: x, y: y), earlier: early, settled: final,
    expectedArea: area)
  if let area {
    try emit(
      report, backend: c.engine.backend,
      confirmed: confirms(a[8], in: area, report: report, final: final))
  } else {
    try emit(report, backend: c.engine.backend)
  }
}
do { try await run() } catch {
  FileHandle.standardError.write(Data("WindowDelta error: \(error)\n\(usage)\n".utf8))
  exit(1)
}
