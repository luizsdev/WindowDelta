import Accelerate
import CoreVideo
import Foundation

extension Engine {
  public func plane(_ bgra: [UInt8], stride: Int? = nil) throws -> Plane {
    try bgra.withUnsafeBytes { try plane(bgra: $0, stride: stride ?? w * 4) }
  }

  /// The source is borrowed synchronously. The returned plane owns only the crop's luminance.
  public func plane(bgra: UnsafeRawBufferPointer, stride: Int, crop: CGRect? = nil) throws -> Plane
  {
    guard stride >= w * 4, let base = bgra.baseAddress else { throw VisionError.dimensions }
    let box = crop ?? CGRect(x: 0, y: 0, width: w, height: h)
    guard box.width == CGFloat(w), box.height == CGFloat(h), box.size.width > 0,
      box.size.height > 0,
      let x = Int(exactly: box.origin.x), let y = Int(exactly: box.origin.y),
      x >= 0, y >= 0, x <= stride / 4 - w, y <= bgra.count / stride,
      (bgra.count - y * stride) >= (x + w) * 4,
      (bgra.count - y * stride - (x + w) * 4) / stride >= h - 1
    else { throw VisionError.dimensions }
    var pixels = [UInt8](repeating: 0, count: w * h)
    let status = pixels.withUnsafeMutableBytes { dst in
      var a = vImage_Buffer(
        data: UnsafeMutableRawPointer(mutating: base.advanced(by: y * stride + x * 4)),
        height: UInt(h), width: UInt(w), rowBytes: stride)
      var b = vImage_Buffer(data: dst.baseAddress, height: UInt(h), width: UInt(w), rowBytes: w)
      return vImageMatrixMultiply_ARGB8888ToPlanar8(&a, &b, [29, 150, 77, 0], 256, nil, 0, 0)
    }
    guard status == 0 else { throw VisionError.conversion }
    return Plane(w: w, h: h, pixels: pixels)
  }

  public func plane(_ buffer: CVPixelBuffer, crop: CGRect? = nil) throws -> Plane {
    let frame = CGRect(
      x: 0, y: 0, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
    let rect = crop ?? frame
    guard frame.contains(rect),
      CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
      CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess
    else { throw VisionError.input }
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw VisionError.input }
    let row = CVPixelBufferGetBytesPerRow(buffer)
    return try plane(
      bgra: UnsafeRawBufferPointer(start: base, count: row * CVPixelBufferGetHeight(buffer)),
      stride: row, crop: rect)
  }
}
