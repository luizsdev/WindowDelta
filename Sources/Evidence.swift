import Foundation
import Vision

public enum TextMatch: Sendable {
  case exact, contains
  package func matches(_ expected: String, _ recognized: String) -> Bool {
    func normalize(_ s: String) -> String {
      s.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
    let needle = normalize(expected)
    let line = normalize(recognized)
    return !needle.isEmpty && (self == .exact ? line == needle : line.contains(needle))
  }
}
// Call only for a known, expected text in a changed region.
// No recognition output is stored or logged.
public func confirms(
  _ text: String, in area: CGRect, report: Report, final: Plane, matching: TextMatch = .exact
) throws -> Bool {
  let crop = area.integral.intersection(CGRect(x: 0, y: 0, width: final.w, height: final.h))
  guard !crop.isEmpty, !text.isEmpty,
    report.candidates.contains(where: { crop.intersects($0.rect) })
  else { return false }
  let x = Int(crop.minX)
  let y = Int(crop.minY)
  let w = Int(crop.width)
  let h = Int(crop.height)
  var bytes = Data(count: w * h)
  bytes.withUnsafeMutableBytes { dst in
    final.pixels.withUnsafeBytes { src in
      for row in 0..<h {
        dst[(row * w)..<((row + 1) * w)].copyBytes(
          from: src[((y + row) * final.w + x)..<((y + row) * final.w + x + w)])
      }
    }
  }
  guard let provider = CGDataProvider(data: bytes as CFData),
    let img = CGImage(
      width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
      provider: provider,
      decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  else { throw VisionError.input }
  let req = VNRecognizeTextRequest()
  req.recognitionLevel = .accurate
  req.recognitionLanguages = ["en-US", "pt-BR"]
  req.usesLanguageCorrection = false
  try VNImageRequestHandler(cgImage: img).perform([req])
  for observation in req.results ?? [] {
    guard let result = observation.topCandidates(1).first, result.confidence >= 0.6,
      matching.matches(text, result.string)
    else { continue }
    let b = observation.boundingBox
    let r = CGRect(
      x: crop.minX + b.minX * crop.width, y: crop.minY + (1 - b.maxY) * crop.height,
      width: b.width * crop.width, height: b.height * crop.height)
    if report.candidates.contains(where: { r.intersects($0.rect) }) { return true }
  }
  return false
}
