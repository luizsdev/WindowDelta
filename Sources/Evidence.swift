import Foundation
import Vision

// Call only for a known, expected text in a changed region.
// No recognition output is stored or logged.
public func confirms(_ text: String, in area: CGRect, report: Report, final: Plane) throws -> Bool {
  let crop = area.integral.intersection(CGRect(x: 0, y: 0, width: final.w, height: final.h))
  guard !crop.isEmpty, !text.isEmpty,
    report.candidates.contains(where: { crop.intersects($0.rect) })
  else { return false }
  let provider = CGDataProvider(data: Data(final.pixels) as CFData)!
  guard
    let img = CGImage(
      width: final.w, height: final.h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: final.w,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)?.cropping(
        to: crop)
  else { throw VisionError.input }
  let req = VNRecognizeTextRequest()
  req.recognitionLevel = .accurate
  req.recognitionLanguages = ["en-US", "pt-BR"]
  req.usesLanguageCorrection = false
  try VNImageRequestHandler(cgImage: img).perform([req])
  for observation in req.results ?? [] {
    guard let result = observation.topCandidates(1).first, result.confidence >= 0.6,
      result.string.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        == text.lowercased()
    else { continue }
    let b = observation.boundingBox
    let r = CGRect(
      x: crop.minX + b.minX * crop.width, y: crop.minY + (1 - b.maxY) * crop.height,
      width: b.width * crop.width, height: b.height * crop.height)
    if report.candidates.contains(where: { r.intersects($0.rect) }) { return true }
  }
  return false
}
