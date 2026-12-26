import AppKit
import CoreMedia
import ScreenCaptureKit

public struct Capture {
  public let window: SCWindow
  public let engine: Engine
  public let scale: Int
  public init(id: CGWindowID, backend: Backend = .automatic) async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    guard let win = content.windows.first(where: { $0.windowID == id }),
      content.displays.contains(where: { $0.frame.intersects(win.frame) })
    else { throw VisionError.input }
    window = win
    let factor = Int(SCContentFilter(desktopIndependentWindow: win).pointPixelScale.rounded())
    scale = factor
    engine = try Engine(
      Int(win.frame.width) * factor, Int(win.frame.height) * factor, factor, backend: backend)
  }
  public func frame() async throws -> Plane {
    let cfg = SCStreamConfiguration()
    cfg.width = engine.w
    cfg.height = engine.h
    cfg.showsCursor = false
    cfg.ignoreShadowsSingleWindow = true
    cfg.ignoreGlobalClipSingleWindow = true
    let filter = SCContentFilter(desktopIndependentWindow: window)
    cfg.pixelFormat = kCVPixelFormatType_32BGRA
    let sample = try await SCScreenshotManager.captureSampleBuffer(
      contentFilter: filter, configuration: cfg)
    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { throw VisionError.input }
    return try engine.plane(buffer)
  }
}
