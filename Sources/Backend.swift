import Foundation

public struct Backend: Sendable {
  package typealias Diff = @Sendable ([UInt8], [UInt8], Int, UInt8, inout [UInt64]) throws -> Int
  package let diff: Diff
  public enum Kind: String, Sendable { case swift, blood }
  private let current: @Sendable () -> Kind
  public var active: Kind { current() }
  package init(current: @escaping @Sendable () -> Kind = { .swift }, _ diff: @escaping Diff) {
    self.current = current
    self.diff = diff
  }
  public static let swift = Backend { a, b, w, t, out in
    try a.withUnsafeBytes { p in
      try b.withUnsafeBytes { q in
        try out.withUnsafeMutableBufferPointer { result in
          var count = 0
          let weights = SIMD16<UInt8>(1, 2, 4, 8, 16, 32, 64, 128, 1, 2, 4, 8, 16, 32, 64, 128)
          for start in stride(from: 0, to: a.count, by: w) {
            var i = start
            let end = start + w
            while i + 16 <= end {
              let x = p.loadUnaligned(fromByteOffset: i, as: SIMD16<UInt8>.self)
              let y = q.loadUnaligned(fromByteOffset: i, as: SIMD16<UInt8>.self)
              let delta = pointwiseMax(x, y) &- pointwiseMin(x, y)
              if delta.max() >= t {
                let active = delta .>= SIMD16(repeating: t)
                let v = SIMD16<UInt8>.zero.replacing(with: weights, where: active)
                let mask = UInt64(v.lowHalf.wrappedSum()) | (UInt64(v.highHalf.wrappedSum()) << 8)
                guard count < result.count else { throw VisionError.kernel }
                result[count] = (UInt64(i) << 16) | mask
                count += 1
              }
              i += 16
            }
            var mask: UInt64 = 0
            for j in i..<end where abs(Int(p[j]) - Int(q[j])) >= Int(t) { mask |= 1 << (j - i) }
            if mask != 0 {
              guard count < result.count else { throw VisionError.kernel }
              result[count] = (UInt64(i) << 16) | mask
              count += 1
            }
          }
          return count
        }
      }
    }
  }
  public static var automatic: Backend {
    #if arch(arm64)
      if #available(macOS 15, *) {
        return selecting(supported: true, load: { DynamicKernel.shared })
      }
    #endif
    return .swift
  }
}
