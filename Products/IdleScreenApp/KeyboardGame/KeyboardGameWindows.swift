import AppKit
import SwiftUI

@MainActor
private final class KeyboardGameWindow: NSWindow {
  let showsGame: Bool

  override var canBecomeKey: Bool { showsGame }
  override var canBecomeMain: Bool { showsGame }

  override func close() {
    contentView = nil
    super.close()
  }

  init(screen: NSScreen, showsGame: Bool) {
    self.showsGame = showsGame
    super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    backgroundColor = .black
    isOpaque = true
    hasShadow = false
    hidesOnDeactivate = true
    setFrame(screen.frame, display: false)
  }
}

@MainActor
final class KeyboardGameWindows {
  private var windows: [KeyboardGameWindow] = []

  func rebuild(play: KeyboardGamePlay) -> Bool {
    let screens = NSScreen.screens
    // NSScreen.main tracks the key window. The first screen owns the main display.
    guard let primary = screens.first else { return false }
    let previous = windows
    windows = screens.map { screen in
      let window = KeyboardGameWindow(screen: screen, showsGame: screen === primary)
      if window.showsGame {
        window.contentView = NSHostingView(rootView: KeyboardGameLiveView(play: play))
        window.title = "Keyboard game"
      }
      return window
    }
    focus()
    for window in previous { window.close() }
    return true
  }

  func focus() {
    for window in windows where !window.showsGame { window.orderFront(nil) }
    windows.first(where: \.showsGame)?.makeKeyAndOrderFront(nil)
  }

  func close() {
    for window in windows { window.close() }
    windows = []
  }
}

@MainActor
private struct KeyboardGameLiveView: View {
  @ObservedObject var play: KeyboardGamePlay

  var body: some View {
    KeyboardGameView(display: play.display)
  }
}
