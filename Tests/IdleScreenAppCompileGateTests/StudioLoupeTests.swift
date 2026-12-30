import AppKit
import IdleScreenCore
import IdleScreenRenderer
import QuartzCore
import SwiftUI
import Testing

@MainActor
@Suite("Studio cell loupe")
struct StudioLoupeTests {
  private static let columns = 40
  private static let rows = 30

  private func configuration(
    framing: IdleScreenRendererFraming
  ) -> IdleScreenRendererConfiguration {
    .init(
      glyphScale: 0.38, contrast: 0.58, palette: "Cobalt", patternRawValue: "plasma",
      viewport: .init(x: 0.5, y: 0, width: 0.5, height: 1), sceneSeed: 7, framing: framing)
  }

  private func canvas(
    _ configuration: IdleScreenRendererConfiguration, mode: IdleScreenRendererMode
  ) -> IdleScreenLoupeCanvas {
    IdleScreenLoupeCanvas(
      configuration: configuration, mode: mode, cameraFrame: nil,
      canvasSize: CGSize(width: 400, height: 300), sourcePoint: .zero, magnification: 2.25,
      elapsedTime: 5.5)
  }

  private func cells(_ canvas: IdleScreenLoupeCanvas) -> [IdleScreenProceduralCellRules.Cell] {
    let rules = canvas.cellRules(columns: Self.columns, rows: Self.rows)
    return (0..<Self.rows).flatMap { row in
      (0..<Self.columns).map { column in
        canvas.resolvedCell(
          column: column, row: row, columns: Self.columns, rows: Self.rows, rules: rules)
      }
    }
  }

  @Test(
    "the loupe draws the renderer's cells for a framed, seeded display slice",
    arguments: [IdleScreenRendererMode.generative, .camera])
  func matchesSharedRules(mode: IdleScreenRendererMode) {
    let framed = configuration(framing: .horizon)
    let rules = IdleScreenProceduralCellRules(
      configuration: framed, columns: Self.columns, rows: Self.rows,
      glyphCount: IdleScreenRenderer.glyphFace().ramp.count)
    let expected = (0..<Self.rows).flatMap { row in
      (0..<Self.columns).map { column in
        rules.cell(column: column, row: row, elapsed: 5.5, autoCycleOffset: 0)
      }
    }
    let drawn = cells(canvas(framed, mode: mode))
    #expect(drawn == expected)
    #expect(drawn != cells(canvas(configuration(framing: .none), mode: mode)))
  }

  @Test("Inspect Cells is offered only where the lens matches the canvas")
  func availability() {
    func offered(
      _ pattern: IdleScreenCreativePattern, camera: Bool = false, quiet: Bool = false,
      tank: Bool = false
    ) -> Bool {
      IdleScreenLoupeCanvas.isOffered(
        cameraSourceSelected: camera, pattern: pattern, isQuietPreview: quiet,
        isTankPresenting: tank)
    }
    #expect(offered(.plasma))
    #expect(offered(.plasma, camera: true))
    #expect(offered(.aquarium, camera: true))
    #expect(!offered(.plasma, quiet: true))
    #expect(!offered(.plasma, camera: true, quiet: true))
    #expect(!offered(.plasma, camera: true, tank: true))
    #expect(!offered(.pixelMaterials))
    #expect(!offered(.demoScroller))
    #expect(!offered(.aquarium))
  }

  @Test("a canvas rebuilt after the window was away reports its new clock")
  func canvasClock() async throws {
    let clock = CanvasClock()
    let size = NSRect(x: 0, y: 0, width: 320, height: 200)
    let host = NSHostingView(rootView: ClockedPreview(clock: clock))
    host.frame = size
    let window = NSWindow(
      contentRect: size, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.close() }

    for expected in 1...2 {
      let before = CACurrentMediaTime()
      clock.isShown = true
      try await until(host) { clock.starts.count == expected }
      let started = try #require(clock.starts.last)
      #expect(started >= before && started <= CACurrentMediaTime())
      clock.isShown = false
      try await until(host) { !clock.isMounted }
    }
  }

  private func until(_ host: NSView, _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(20))
    while !condition() {
      try #require(ContinuousClock.now < deadline, "timed out waiting for the canvas")
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(10))
    }
  }
}

@MainActor
@Observable
private final class CanvasClock {
  var isShown = false
  @ObservationIgnored var isMounted = false
  @ObservationIgnored var starts: [CFTimeInterval] = []
}

private struct ClockedPreview: View {
  let clock: CanvasClock

  var body: some View {
    if clock.isShown {
      IdleScreenMetalPreview(
        configuration: .init(
          glyphScale: 0.38, contrast: 0.58, palette: "Cobalt", patternRawValue: "plasma"),
        mode: .generative,
        cameraFrame: nil,
        rendererDidStart: { clock.starts.append($0) }
      )
      .onAppear { clock.isMounted = true }
      .onDisappear { clock.isMounted = false }
    }
  }
}
