import CoreVideo
import Foundation
import WindowDelta
import WindowDeltaBlood

func require(_ condition: Bool, _ label: String) {
  if !condition { fatalError(label) }
}

@available(macOS 15, *)
func validate() throws {
  let engine = try Engine(71, 47, 1)
  var cv: CVPixelBuffer?
  let status = CVPixelBufferCreate(nil, 112, 64, kCVPixelFormatType_32BGRA, nil, &cv)
  guard status == kCVReturnSuccess, let cv else { throw VisionError.input }
  CVPixelBufferLockBaseAddress(cv, [])
  let stride = CVPixelBufferGetBytesPerRow(cv)
  let bytes = UnsafeMutableRawBufferPointer(
    start: CVPixelBufferGetBaseAddress(cv), count: stride * 64)
  bytes.initializeMemory(as: UInt8.self, repeating: 0)
  for y in 0..<64 {
    for x in 0..<112 {
      for j in 0..<3 { bytes[y * stride + x * 4 + j] = UInt8(x + y) }
    }
  }
  let box = CGRect(x: 7, y: 8, width: 71, height: 47)
  let borrowed = try engine.plane(bgra: UnsafeRawBufferPointer(bytes), stride: stride, crop: box)
  CVPixelBufferUnlockBaseAddress(cv, [])
  let pixels = try engine.plane(cv, crop: box).pixels
  require(
    pixels == borrowed.pixels && pixels.first == 15 && pixels.last == 131, "crop and luminance")
  do {
    _ = try engine.plane(cv, crop: box.offsetBy(dx: 100, dy: 0))
    fatalError("invalid crop")
  } catch VisionError.input {}
  require(
    TextMatch.exact.matches(" Saved ", "SAVED\n")
      && !TextMatch.exact.matches("Saved", "Saved successfully")
      && TextMatch.contains.matches("Saved", "Saved successfully"), "text matching")
  let legacy = Backend.selecting(supported: false) { fatalError("unexpected load") }
  require(legacy.active == .swift, "unsupported platform")
  require(Backend.selecting(supported: true) { nil }.active == .swift, "missing library")
  let failing = Backend.selecting(supported: true) {
    { _, _, _, _, out in
      out[0] = 999
      throw VisionError.kernel
    }
  }
  require(failing.active == .blood, "test loader")
  var buffer = [UInt64](repeating: 0, count: 1)
  let n = try failing.diff([0, 0], [39, 40], 2, 40, &buffer)
  require(n == 1 && buffer == [2] && failing.active == .swift, "same-call fallback")
  let auto = Backend.automatic
  require(auto.active == .blood, "bundled dynamic kernel")
  for w in [1, 7, 15, 16, 17, 31, 32, 71, 153] {
    let a = (0..<(w * 43)).map { UInt8(truncatingIfNeeded: $0 * 37) }
    let b = (0..<a.count).map { UInt8(truncatingIfNeeded: $0 * 11 + 40) }
    for threshold: UInt8 in [1, 20, 40, 255] {
      var expected = [UInt64]()
      for row in 0..<43 {
        for x in Swift.stride(from: 0, to: w, by: 16) {
          var mask: UInt64 = 0
          let i = row * w + x
          for j in 0..<min(16, w - x) where abs(Int(a[i + j]) - Int(b[i + j])) >= Int(threshold) {
            mask |= 1 << j
          }
          if mask != 0 { expected.append((UInt64(i) << 16) | mask) }
        }
      }
      for backend in [Backend.swift, .blood, auto] {
        var scratch = [UInt64](repeating: 0, count: a.count)
        let count = try backend.diff(a, b, w, threshold, &scratch)
        require(scratch.prefix(count).elementsEqual(expected), "mask parity")
      }
    }
  }
  let w = 960
  let h = 128
  let e = try Engine(w, h, 1)
  let base = [UInt8](repeating: 0, count: w * h * 4)
  let before = try e.plane(base)
  func block(_ width: Int) throws -> Plane {
    var a = base
    for y in 16..<36 { for x in 0..<width { for c in 0..<3 { a[(y * w + x) * 4 + c] = 255 } } }
    return try e.plane(a)
  }
  let wide = try block(900)
  let toggle = try block(40)
  let point = CGPoint(x: 20, y: 23)
  require(
    try e.analyze(before: before, after: wide, click: point).regions.first?.reason
      == "possibleHover", "wide hover")
  require(
    try e.analyze(before: before, after: toggle, click: point, control: .toggle).candidates.count
      == 1, "toggle")
  var noisy = base
  for y in Swift.stride(from: 0, to: h, by: 2) {
    for x in Swift.stride(from: 0, to: w, by: 2) { noisy[(y * w + x) * 4 + 1] = 255 }
  }
  let noise = try e.plane(noisy)
  require(
    try e.analyze(before: before, after: noise, click: point).wholeWindowChanged, "fragmented")
  require(
    try e.analyze(before: before, after: toggle, click: point, earlier: noise).summary
      == .inconclusive, "motion overflow")
  require(auto.active == .blood, "unexpected silent fallback")
  let shared = try Engine(w, h, 1)
  DispatchQueue.concurrentPerform(iterations: 32) { _ in
    let report = try? shared.analyze(before: before, after: toggle, click: .zero)
    require(report?.candidates.count == 1, "concurrent analysis")
  }
  require(shared.backend.active == .blood, "concurrent dynamic backend")
}

@available(macOS 15, *)
func benchmark(_ w: Int, _ h: Int, dense: Bool = false) throws {
  let engines = try [Backend.swift, .blood].map { try Engine(w, h, 1, backend: $0) }
  var bgra = [UInt8](repeating: 60, count: w * h * 4)
  let before = try engines[0].plane(bgra)
  for y in (h / 2)..<(h / 2 + 24) {
    for x in (w / 2)..<(w / 2 + 160) { for j in 0..<3 { bgra[(y * w + x) * 4 + j] = 200 } }
  }
  if dense { bgra = [UInt8](repeating: 200, count: w * h * 4) }
  let after = try engines[0].plane(bgra)
  var scratch = [UInt64](repeating: 0, count: ((w + 15) / 16) * h)
  var golden = [UInt64]()
  var reference: Report?
  for stage in ["mask", "pair", "temporal"] {
    var times = [[UInt64](), [UInt64]()]
    for round in 0..<105 {
      for j in 0...1 {
        let i = (round + j) % 2
        let engine = engines[i]
        let start = DispatchTime.now().uptimeNanoseconds
        let elapsed: UInt64
        if stage == "mask" {
          let count = try engine.backend.diff(before.pixels, after.pixels, w, 40, &scratch)
          elapsed = DispatchTime.now().uptimeNanoseconds - start
          if golden.isEmpty { golden = Array(scratch.prefix(count)) }
          require(count > 0 && scratch.prefix(count).elementsEqual(golden), "mask")
        } else {
          let t = stage == "temporal"
          let r = try engine.analyze(
            before: before, after: after, click: .zero, earlier: t ? before : nil,
            settled: t ? after : nil)
          elapsed = DispatchTime.now().uptimeNanoseconds - start
          if reference?.temporal != t { reference = r }
          require(r == reference && r.candidates.first?.pixels == (dense ? w * h : 3840), "report")
        }
        if round >= 5 { times[i].append(elapsed) }
      }
    }
    for i in 0...1 {
      let v = times[i].sorted()
      print(
        w, dense ? "dense" : "sparse", stage, i == 0 ? "Swift" : "Blood",
        Double(v[49] + v[50]) / 2e6, Double(v[94]) / 1e6)
    }
  }
}
if #available(macOS 15, *) {
  try validate()
  print("Validation passed. Width workload stage backend p50_ms p95_ms")
  for (w, h) in [(1920, 1080), (3024, 1964), (3840, 2160)] { try benchmark(w, h) }
  try benchmark(3840, 2160, dense: true)
} else {
  print("The optional Blood comparison requires macOS 15 or later.")
}
