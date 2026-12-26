import Accelerate
internal import CWindowDelta
import Foundation

public enum VisionError: Error { case dimensions, conversion, kernel, tooFragmented, input }
public struct Plane {
  public let w: Int, h: Int, pixels: [UInt8]
}
public struct Region: Encodable {
  public internal(set) var x: Int, y: Int, width: Int, height: Int, pixels: Int
  public internal(set) var reason = "candidate"
  public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
  mutating func add(_ r: Region) {
    width = max(x + width, r.x + r.width) - min(x, r.x)
    height = max(y + height, r.y + r.height) - min(y, r.y)
    x = min(x, r.x)
    y = min(y, r.y)
    pixels += r.pixels
  }
}
public struct Report: Encodable {
  public let temporal: Bool
  public let regions: [Region]
  public var candidates: [Region] { regions.filter { $0.reason == "candidate" } }
}
// Use one instance per serial stream. Input coordinates are image pixels.
public final class Engine {
  public let w: Int, h: Int, scale: Int
  private var scratch: [UInt64]
  public init(_ width: Int, _ height: Int, _ scale: Int) throws {
    guard width > 0, height > 0, width <= 16384, height <= 16384, width * height <= 40_000_000,
      (1...4).contains(scale)
    else { throw VisionError.dimensions }
    w = width
    h = height
    self.scale = scale
    scratch = Array(repeating: 0, count: ((width + 15) / 16) * height)
  }
  public func plane(_ bgra: [UInt8], stride: Int? = nil) throws -> Plane {
    let row = stride ?? w * 4
    guard row >= w * 4, row <= bgra.count / h else { throw VisionError.dimensions }
    var bytes = [UInt8](repeating: 0, count: w * h)
    let status = bgra.withUnsafeBytes { src in
      bytes.withUnsafeMutableBytes { dst in
        var a = vImage_Buffer(
          data: UnsafeMutableRawPointer(mutating: src.baseAddress!), height: UInt(h),
          width: UInt(w), rowBytes: row)
        var b = vImage_Buffer(data: dst.baseAddress!, height: UInt(h), width: UInt(w), rowBytes: w)
        return vImageMatrixMultiply_ARGB8888ToPlanar8(&a, &b, [29, 150, 77, 0], 256, nil, -128, 0)
      }
    }
    guard status == 0 else { throw VisionError.conversion }
    return Plane(w: w, h: h, pixels: bytes)
  }
  // Merge adjacent horizontal runs, then union touching runs on successive rows.
  private func components(_ a: Plane, _ b: Plane, _ threshold: UInt8) throws -> [Region] {
    guard a.w == w, b.w == w, a.h == h, b.h == h, a.pixels.count == w * h, b.pixels.count == w * h
    else { throw VisionError.dimensions }
    let n = vision_diff(
      a.pixels, w * h, b.pixels, w * h, UInt64(w), threshold, &scratch, scratch.count)
    guard n > 0 else { throw VisionError.kernel }
    struct Run { public internal(set) var x: Int, end: Int, y: Int }
    var runs = [Run]()
    for k in 0..<Int(n - 1) {
      let v = scratch[k]
      let offset = Int(v >> 16)
      let y = offset / w
      let start = offset % w
      var mask = UInt16(truncatingIfNeeded: v)
      while mask != 0 {
        let bit = mask.trailingZeroBitCount
        let len = (~(mask >> bit)).trailingZeroBitCount
        let x = start + bit
        if let last = runs.last, last.y == y, last.end == x {
          runs[runs.count - 1].end = x + len
        } else {
          guard runs.count < 150000 else { throw VisionError.tooFragmented }
          runs.append(Run(x: x, end: x + len, y: y))
        }
        mask &= UInt16.max << (bit + len)
      }
    }
    var parent = Array(runs.indices)
    func root(_ index: Int) -> Int {
      var i = index
      while parent[i] != i {
        parent[i] = parent[parent[i]]
        i = parent[i]
      }
      return i
    }
    var first = 0
    for (i, r) in runs.enumerated() {
      while first < i
        && (runs[first].y < r.y - 1 || (runs[first].y == r.y - 1 && runs[first].end < r.x))
      { first += 1 }
      var j = first
      while j < i && runs[j].y == r.y - 1 && runs[j].x <= r.end {
        let u = root(i)
        let v = root(j)
        if u != v { parent[max(u, v)] = min(u, v) }
        j += 1
      }
    }
    var groups = [Int: Region]()
    for (i, r) in runs.enumerated() {
      let id = root(i)
      let box = Region(x: r.x, y: r.y, width: r.end - r.x, height: 1, pixels: r.end - r.x)
      if groups[id] == nil { groups[id] = box } else { groups[id]!.add(box) }
      if groups.count > 8192 { throw VisionError.tooFragmented }
    }
    return groups.keys.sorted().map { groups[$0]! }
  }

  // Compare the final frame with the baseline. Unstable regions are withheld.
  public func analyze(
    before: Plane, after: Plane, click: CGPoint, oldCursor: CGPoint? = nil,
    earlier: Plane? = nil, settled: Plane? = nil, pointerLeft: Bool = false,
    expectedArea: CGRect? = nil
  ) throws -> Report {
    let last = settled ?? after
    var changes = try components(before, last, 40)
    var motion = [Region]()
    if let earlier { motion += try components(earlier, before, 20) }
    if let settled { motion += try components(after, settled, 20) }
    motion.removeAll { $0.pixels < 4 }
    guard changes.count * motion.count < 2_000_000 else { throw VisionError.tooFragmented }
    for i in changes.indices {
      let r = changes[i]
      let box = r.rect
      let aroundClick = box.insetBy(dx: -CGFloat(scale), dy: -CGFloat(scale)).contains(click)
      let reason: String
      if r.pixels < 10 || r.width < 6 * scale || r.height < 5 * scale {
        reason = "small"
      } else if let p = oldCursor,
        box.insetBy(dx: -CGFloat(scale), dy: -CGFloat(scale)).contains(p),
        max(r.width, r.height) <= 64 * scale
      {
        reason = "cursor"
      } else if let area = expectedArea, !area.intersects(box) {
        reason = "outsideExpectedArea"
      } else if motion.contains(where: { $0.rect.intersects(box) }) {
        reason = "unstable"
      } else if aroundClick && !pointerLeft && r.pixels * 10 >= r.width * r.height * 9
        && r.height <= 64 * scale && r.width <= 480 * scale
      {
        reason = "possibleHover"
      } else {
        reason = "candidate"
      }
      changes[i].reason = reason
    }
    return Report(temporal: earlier != nil || settled != nil, regions: changes)
  }
}
