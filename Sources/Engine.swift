import Foundation
import os

public enum ControlHint: Sendable { case unknown, toggle }
public enum VisionError: Error { case dimensions, conversion, kernel, tooFragmented, input }
public struct Plane: Sendable {
  public let w: Int, h: Int, pixels: [UInt8]
}
public struct Region: Encodable, Sendable, Equatable {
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
public struct Report: Encodable, Sendable, Equatable {
  public enum Summary: String, Encodable, Sendable {
    case regions, wholeWindowChanged, inconclusive
  }
  public let summary: Summary
  public var wholeWindowChanged: Bool { summary == .wholeWindowChanged }
  public let temporal: Bool
  public let regions: [Region]
  public var candidates: [Region] { regions.filter { $0.reason == "candidate" } }
}
// Scratch storage is serialized. Input coordinates are image pixels.
public final class Engine: Sendable {
  public let w: Int, h: Int, scale: Int
  public let backend: Backend
  private let storage: OSAllocatedUnfairLock<[UInt64]>
  public convenience init(width: Int, height: Int, scale: Int, backend: Backend = .automatic) throws
  {
    try self.init(width, height, scale, backend: backend)
  }
  public init(_ width: Int, _ height: Int, _ scale: Int, backend: Backend = .automatic) throws {
    guard width > 0, height > 0, width <= 16384, height <= 16384, width * height <= 40_000_000,
      (1...4).contains(scale)
    else { throw VisionError.dimensions }
    w = width
    h = height
    self.scale = scale
    self.backend = backend
    storage = OSAllocatedUnfairLock(
      initialState: Array(repeating: 0, count: ((width + 15) / 16) * height))
  }
  // Merge adjacent horizontal runs, then union touching runs on successive rows.
  private func components(_ a: Plane, _ b: Plane, _ threshold: UInt8) throws -> [Region] {
    guard a.w == w, b.w == w, a.h == h, b.h == h, a.pixels.count == w * h, b.pixels.count == w * h
    else { throw VisionError.dimensions }
    return try storage.withLock { scratch in
      let n = try backend.diff(a.pixels, b.pixels, w, threshold, &scratch)
      struct Run { var x: Int, end: Int, y: Int }
      var runs = [Run]()
      for k in 0..<n {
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
  }

  // Compare the final frame with the baseline. Unstable regions are withheld.
  public func analyze(
    before: Plane, after: Plane, click: CGPoint, oldCursor: CGPoint? = nil,
    earlier: Plane? = nil, settled: Plane? = nil, pointerLeft: Bool = false,
    expectedArea: CGRect? = nil, control: ControlHint = .unknown
  ) throws -> Report {
    let last = settled ?? after
    let temporal = earlier != nil || settled != nil
    for frame in [before, after, earlier, settled].compactMap({ $0 }) {
      guard frame.w == w, frame.h == h else { throw VisionError.dimensions }
    }
    var changes: [Region]
    do { changes = try components(before, last, 40) } catch VisionError.tooFragmented {
      return Report(summary: .wholeWindowChanged, temporal: temporal, regions: [])
    }
    do {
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
          && r.height <= 64 * scale && !(control == .toggle && r.width <= 100 * scale)
        {
          reason = "possibleHover"
        } else {
          reason = "candidate"
        }
        changes[i].reason = reason
      }
      return Report(summary: .regions, temporal: temporal, regions: changes)
    } catch VisionError.tooFragmented {
      return Report(summary: .inconclusive, temporal: temporal, regions: [])
    }
  }
}
