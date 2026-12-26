import AppKit
import ScreenCaptureKit

public struct Capture {
  public let window: SCWindow
  public let engine: Engine
  public let scale: Int
  public init(id: CGWindowID) async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    guard let win = content.windows.first(where: { $0.windowID == id }),
      content.displays.contains(where: { $0.frame.contains(win.frame) })
    else { throw VisionError.input }
    window = win
    let factor = Int(SCContentFilter(desktopIndependentWindow: win).pointPixelScale.rounded())
    scale = factor
    engine = try Engine(Int(win.frame.width) * factor, Int(win.frame.height) * factor, factor)
  }
  public func frame() async throws -> Plane {
    let cfg = SCStreamConfiguration()
    cfg.width = engine.w
    cfg.height = engine.h
    cfg.showsCursor = false
    cfg.ignoreShadowsSingleWindow = true
    cfg.ignoreGlobalClipSingleWindow = true
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let image = try await SCScreenshotManager.captureImage(
      contentFilter: filter, configuration: cfg)
    guard image.width == engine.w, image.height == engine.h else { throw VisionError.dimensions }
    var bytes = [UInt8](repeating: 0, count: engine.w * engine.h * 4)
    try bytes.withUnsafeMutableBytes { dst in
      guard
        let context = CGContext(
          data: dst.baseAddress, width: engine.w, height: engine.h, bitsPerComponent: 8,
          bytesPerRow: engine.w * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue)
      else { throw VisionError.input }
      context.draw(image, in: CGRect(x: 0, y: 0, width: engine.w, height: engine.h))
    }
    return try engine.plane(bytes)
  }
}
