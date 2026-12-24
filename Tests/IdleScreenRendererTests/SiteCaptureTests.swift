import AppKit
import CoreGraphics
import Foundation
import ImageIO
import MetalKit
import Testing
import UniformTypeIdentifiers
import WebKit

@testable import IdleScreenRenderer

/// Renders the marketing-site screenshots offscreen with the app's real renderers: Metal for the
/// character scenes and `IdleScreenAquariumWebSurface` for the 3D planted tank.
///
/// Gated by `IDLESCREEN_SITE_CAPTURE_DIR` (pass it through xcodebuild as
/// `TEST_RUNNER_IDLESCREEN_SITE_CAPTURE_DIR`). Without it the test is a no-op, so
/// normal test runs write nothing. The Metal shots are deterministic: per-shot configuration
/// listed below, fixed scene seed, fixed timestamps. The tank is captured at rest (scene time 0,
/// built-in seeds), but WebKit's WebGL output may differ between machines and OS versions.
/// See `website/README.md`.
@Suite("Site capture")
struct SiteCaptureTests {
  private static let width = 1_600
  private static let height = 1_000

  private final class CompletionCounter: IdleScreenRendererPerformanceObserving,
    @unchecked Sendable
  {
    private let lock = NSLock()
    private var completed = 0
    func rendererDidRecordPerformance(_ event: IdleScreenRendererPerformanceEvent) {
      if case .completed = event {
        lock.lock()
        completed += 1
        lock.unlock()
      }
    }
    var count: Int {
      lock.lock()
      defer { lock.unlock() }
      return completed
    }
  }

  private struct Shot {
    let name: String
    let configuration: IdleScreenRendererConfiguration
    let frames: Int
  }

  @MainActor
  @Test("writes site captures when IDLESCREEN_SITE_CAPTURE_DIR is set")
  func writeSiteCaptures() throws {
    guard
      let directory = ProcessInfo.processInfo.environment[
        "IDLESCREEN_SITE_CAPTURE_DIR"]
    else { return }
    let outputURL = URL(fileURLWithPath: directory, isDirectory: true)
    try FileManager.default.createDirectory(
      at: outputURL, withIntermediateDirectories: true)

    func configuration(
      _ pattern: String,
      palette: String,
      glyphScale: Double,
      intensity: Double = 0.5,
      materials: IdleScreenPixelMaterialsRendererSettings = .init()
    ) -> IdleScreenRendererConfiguration {
      var value = IdleScreenRendererConfiguration.default
      value.patternRawValue = pattern
      value.sceneSeed = 7
      value.palette = palette
      // Smaller glyphs than a preview and full contrast so the frames fill the card
      // and still read at ~360px wide.
      value.glyphScale = glyphScale
      value.contrast = 1
      value.proceduralSettings.intensity = intensity
      value.pixelMaterialsSettings = materials
      return value
    }

    // Pixel Materials: sand and water together on terraces, coarser cells (cellScale 2),
    // three wide emitters, captured mid-flow (frame 480 at 30 fps, 16 seconds in).
    let sandAndWater = IdleScreenPixelMaterialsRendererSettings(
      material: .mixed, terrainStyle: .terraces,
      emitterCount: 3, emitterWidth: 8, emitterRate: 8,
      cellScale: 2, paletteRawValue: "canyon")

    let shots = [
      Shot(
        name: "warp-phosphor",
        configuration: configuration("warp", palette: "Phosphor", glyphScale: 0.6, intensity: 1),
        frames: 1),
      Shot(
        name: "pixel-materials-sand-water",
        configuration: configuration(
          "pixelMaterials", palette: "Ember", glyphScale: 0.9, materials: sandAndWater),
        frames: 480),
      Shot(
        name: "pulse-blueprint",
        configuration: configuration("pulse", palette: "Blueprint", glyphScale: 0.6, intensity: 1),
        frames: 1),
    ]
    for shot in shots {
      try render(shot, to: outputURL.appendingPathComponent("\(shot.name).png"))
    }
  }

  /// The 3D tank at rest: the bundled page loads paused, so its scene clock stays at 0 and every
  /// animal and plant sits where the page's fixed seeds put it. Room lighting is set explicitly
  /// because the automatic room follows the wall clock. Agent residents stay off.
  @MainActor
  @Test(
    "writes the planted tank capture when IDLESCREEN_SITE_CAPTURE_DIR is set",
    .timeLimit(.minutes(2)))
  func writeAquariumCapture() async throws {
    guard
      let directory = ProcessInfo.processInfo.environment[
        "IDLESCREEN_SITE_CAPTURE_DIR"]
    else { return }
    let outputURL = URL(fileURLWithPath: directory, isDirectory: true)
    try FileManager.default.createDirectory(
      at: outputURL, withIntermediateDirectories: true)

    let surface = IdleScreenAquariumWebSurface()
    defer { surface.releaseResources() }
    surface.view.frame = NSRect(x: 0, y: 0, width: Self.width, height: Self.height)
    let sceneURL = try #require(IdleScreenAquariumRuntime.sceneURL)
    try await surface.loadRetryingTransientWebGLFailure(sceneURL: sceneURL)
    _ = try await surface.loadLayout(id: "dutch-garden")
    try await surface.present(
      .init(lighting: "daylight", room: "studio", size: "fit", crab: "off", jelly: "off"))
    // The page renders 864 rows by default. 1080 is the tank's own top resolution setting and
    // covers the 1,000 rows of this frame without upscaling.
    _ = try await surface.view.evaluateJavaScript(
      """
      window.dispatchEvent(new MessageEvent('message',
        { data: { type: 'aquarium-resolution', height: 1080 }, source: window })); true
      """)
    try await surface.renderStillFrame()
    // Let WebKit composite the drawn frame before the snapshot.
    try await Task.sleep(for: .seconds(2))

    let snapshot = WKSnapshotConfiguration()
    snapshot.afterScreenUpdates = true
    let image = try await surface.view.takeSnapshot(configuration: snapshot)
    let bytes = try rgba(image)
    try requireDrawnFrame(bytes)
    try write(rgba: bytes, to: outputURL.appendingPathComponent("aquarium-dutch-garden.png"))
    try await surface.shutdown()
  }

  private func rgba(_ image: NSImage) throws -> [UInt8] {
    let source = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
    var bytes = [UInt8](repeating: 0, count: Self.width * Self.height * 4)
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: Self.width, height: Self.height,
          bitsPerComponent: 8, bytesPerRow: Self.width * 4, space: colorSpace,
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return false }
      context.interpolationQuality = .none
      context.draw(source, in: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
      return true
    }
    #expect(drawn)
    return bytes
  }

  /// An offscreen web view can snapshot blank. A drawn tank has many colors and no single one
  /// covering most of the frame.
  private func requireDrawnFrame(_ bytes: [UInt8]) throws {
    var counts: [Int: Int] = [:]
    for index in stride(from: 0, to: bytes.count, by: 4) {
      let key =
        Int(bytes[index] >> 4) << 8 | Int(bytes[index + 1] >> 4) << 4 | Int(bytes[index + 2] >> 4)
      counts[key, default: 0] += 1
    }
    let dominant = Double(counts.values.max() ?? 0) / Double(Self.width * Self.height)
    try #require(
      counts.count > 64 && dominant < 0.6,
      "blank or flat frame: \(counts.count) colors, dominant share \(dominant)")
  }

  @MainActor
  private func render(_ shot: Shot, to url: URL) throws {
    let view = MTKView(
      frame: .init(x: 0, y: 0, width: Self.width / 2, height: Self.height / 2))
    view.autoResizeDrawable = false
    view.drawableSize = .init(width: Self.width, height: Self.height)
    view.framebufferOnly = false
    let counter = CompletionCounter()
    let renderer = try IdleScreenRenderer(
      metalView: view,
      configuration: shot.configuration,
      mode: .generative,
      automaticallyDraws: false,
      pixelMaterialsCoordinator: .init(),
      performanceObserver: counter
    )
    defer { renderer.shutdown() }
    view.drawableSize = .init(width: Self.width, height: Self.height)
    #expect(Int(view.drawableSize.width) == Self.width)
    (view.layer as? CAMetalLayer)?.drawableSize = .init(width: Self.width, height: Self.height)

    var lastTexture: (any MTLTexture)?
    for index in 0..<shot.frames {
      let drawable = try #require(view.currentDrawable)
      lastTexture = drawable.texture
      #expect(
        drawable.texture.width == Self.width,
        "drawable \(drawable.texture.width)x\(drawable.texture.height)")
      let before = counter.count
      let time = shot.frames == 1 ? 20.0 : Double(index) / 30
      #expect(renderer.draw(at: time))
      let deadline = Date().addingTimeInterval(10)
      while counter.count == before, Date() < deadline {
        Thread.sleep(forTimeInterval: 0.002)
      }
      #expect(counter.count > before)
    }
    try write(texture: try #require(lastTexture), to: url)
  }

  private func write(texture: any MTLTexture, to url: URL) throws {
    let width = texture.width
    let height = texture.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    texture.getBytes(
      &bytes, bytesPerRow: width * 4,
      from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    // BGRA to opaque RGBA so the PNG is independent of the drawable's alpha.
    for index in stride(from: 0, to: bytes.count, by: 4) {
      bytes.swapAt(index, index + 2)
      bytes[index + 3] = 255
    }
    try write(rgba: bytes, to: url)
  }

  private func write(rgba input: [UInt8], to url: URL) throws {
    var bytes = input
    let width = Self.width
    let height = Self.height
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let image = try #require(
      bytes.withUnsafeMutableBytes { buffer in
        CGContext(
          data: buffer.baseAddress, width: width, height: height,
          bitsPerComponent: 8, bytesPerRow: width * 4,
          space: colorSpace,
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )?.makeImage()
      })
    let destination = try #require(
      CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
  }
}
