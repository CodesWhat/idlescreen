import AppKit

@MainActor
final class KeyboardGameController {
  private let defaults: UserDefaults?
  let isAvailable: Bool
  private let hasBlockingInterface: () -> Bool
  private let presentationChanged: () -> Void

  lazy var preferences = KeyboardGamePreferences(defaults: defaults) { [weak self] in
    self?.updateIdlePolling()
  }

  private var idleTimer: Timer?
  private var cleanup: KeyboardGameCleanup?
  private var play: KeyboardGamePlay?
  private var activationTask: Task<Void, Never>?
  private let windows = KeyboardGameWindows()
  private var needsWindowRebuild = false
  private var lastKeyPress: TimeInterval = 0
  private var closedAt: TimeInterval?
  private var previousApp: NSRunningApplication?
  private weak var previousWindow: NSWindow?
  private var restoringOtherApp = false

  var isOpen: Bool { cleanup != nil }
  var suppressesCompanionPresentation: Bool { isOpen || restoringOtherApp }

  init(
    defaults: UserDefaults?, isAvailable: Bool, hasBlockingInterface: @escaping () -> Bool,
    presentationChanged: @escaping () -> Void
  ) {
    self.defaults = defaults
    self.isAvailable = isAvailable
    self.hasBlockingInterface = hasBlockingInterface
    self.presentationChanged = presentationChanged
  }

  func updateIdlePolling() {
    guard isAvailable, preferences.enabled else {
      idleTimer?.invalidate()
      idleTimer = nil
      return
    }
    guard idleTimer == nil else { return }
    idleTimer = Self.timer(every: 10) { [weak self] in self?.checkIdle() }
  }

  func playNow() {
    guard isAvailable, !isOpen, !hasBlockingInterface(),
      KeyboardGameSystem.isConsoleSessionActive, !KeyboardGameSystem.screenUnavailable
    else { return }
    open()
  }

  func didBecomeActive() {
    restoringOtherApp = false
    guard isOpen, cleanup?.isClosed == false else { return }
    activationTask?.cancel()
    activationTask = nil
    guard KeyboardGameSystem.isConsoleSessionActive, !KeyboardGameSystem.screenUnavailable else {
      close(restoreFocus: false)
      return
    }
    if play == nil { presentGame() } else { updateDisplays() }
  }

  func didResignActive() {
    restoringOtherApp = false
    guard isOpen, cleanup?.isClosed == false else { return }
    awaitActivation()
  }

  func displaysChanged() {
    needsWindowRebuild = true
    if NSApp.isActive { updateDisplays() }
  }

  func shutdown() {
    idleTimer?.invalidate()
    idleTimer = nil
    close(restoreFocus: false)
  }

  private func checkIdle() {
    let seconds = KeyboardGameSystem.idleSeconds
    guard !isOpen, seconds.isFinite, seconds >= preferences.delay.seconds else { return }
    // An idle saver that is already due can own the screen before activation succeeds.
    let saverDue = KeyboardGameSystem.screenSaverDelay().map { $0 > 0 && seconds >= Double($0) }
    let idle = KeyboardGameIdleState(
      enabled: preferences.enabled, idleSeconds: seconds, delay: preferences.delay,
      screenLocked: saverDue == true || KeyboardGameSystem.screenUnavailable,
      sessionActive: KeyboardGameSystem.isConsoleSessionActive,
      displaySleepPrevented: KeyboardGameSystem.displaySleepPrevented(),
      gameOpen: isOpen,
      inputSinceClose: KeyboardGameIdleState.hasInputSinceClose(
        now: Self.uptime, idleSeconds: seconds, closedAt: closedAt),
      setupOrFilePanelOpen: hasBlockingInterface())
    if idle.shouldStart { open() }
  }

  private func open() {
    let previousPolicy = NSApp.activationPolicy()
    let session = KeyboardGameCleanup {
      if NSApp.activationPolicy() != previousPolicy { NSApp.setActivationPolicy(previousPolicy) }
    }
    cleanup = session
    previousApp = NSWorkspace.shared.frontmostApplication
    lastKeyPress = Self.uptime
    presentationChanged()

    previousWindow = NSApp.keyWindow
    guard
      let monitor = NSEvent.addLocalMonitorForEvents(
        matching: KeyboardGameSystem.inputEvents,
        handler: { [weak self] event in
          MainActor.assumeIsolated { self?.consume(event) }
          return nil
        })
    else {
      close()
      return
    }
    session.restoreOnClose { NSEvent.removeMonitor(monitor) }
    session.restoreOnClose { [weak self] in
      self?.activationTask?.cancel()
      self?.activationTask = nil
    }
    watchSession(session)

    if previousPolicy != .regular, !NSApp.setActivationPolicy(.regular) {
      close()
      return
    }
    if NSApp.isActive { didBecomeActive() } else { awaitActivation(retry: true) }
  }

  private func awaitActivation(retry: Bool = false) {
    guard activationTask == nil else { return }
    activationTask = Task { [weak self] in
      // Request focus after leaving the current event or activation notification.
      guard !Task.isCancelled, let self else { return }
      if NSApp.isActive {
        self.didBecomeActive()
        return
      }
      NSApp.activate(ignoringOtherApps: true)
      try? await Task.sleep(for: .milliseconds(250))
      if retry && !Task.isCancelled && !NSApp.isActive { Self.reopenApp() }
      try? await Task.sleep(for: .milliseconds(1750))
      guard !Task.isCancelled else { return }
      if NSApp.isActive { self.didBecomeActive() } else { self.close() }
    }
  }

  private func presentGame() {
    guard let cleanup, let assertion = KeyboardGameSystem.preventDisplaySleep() else {
      close()
      return
    }
    cleanup.restoreOnClose { KeyboardGameSystem.releaseDisplaySleep(assertion) }

    let previousOptions = NSApp.presentationOptions
    NSApp.presentationOptions = KeyboardGameSystem.presentationOptions()
    cleanup.restoreOnClose { NSApp.presentationOptions = previousOptions }
    NSCursor.hide()
    cleanup.restoreOnClose { NSCursor.unhide() }

    let play = KeyboardGamePlay(
      preferences: preferences, speech: SpokenKeyboardGameSpeech(),
      detectLayout: KeyboardGameSystem.detectedLayout)
    self.play = play
    cleanup.restoreOnClose { play.close() }
    cleanup.restoreOnClose { [windows] in windows.close() }
    cleanup.suppressSystemShortcuts()
    needsWindowRebuild = true
    updateDisplays()
    if isOpen { play.speakPrompt() }
  }

  private func updateDisplays() {
    guard let play, cleanup?.isClosed == false else { return }
    if needsWindowRebuild {
      needsWindowRebuild = false
      if !windows.rebuild(play: play) { close() }
    } else {
      windows.focus()
    }
  }

  private func consume(_ event: NSEvent) {
    guard cleanup?.isClosed == false else { return }
    if event.type == .flagsChanged { lastKeyPress = Self.uptime }
    guard event.type == .keyDown, !event.isARepeat else { return }
    lastKeyPress = Self.uptime
    if KeyboardGameSystem.isExit(keyCode: event.keyCode, modifiers: event.modifierFlags) {
      close()
    } else {
      play?.press(KeyboardGameSystem.lessonKey(event))
    }
  }

  private func watchSession(_ session: KeyboardGameCleanup) {
    let center = NSWorkspace.shared.notificationCenter
    let names = [
      NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
      NSWorkspace.sessionDidResignActiveNotification,
    ]
    for name in names {
      let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.close(restoreFocus: false) }
      }
      session.restoreOnClose { center.removeObserver(observer) }
    }
    let timer = Self.timer(every: 1) { [weak self] in
      guard let self else { return }
      if !KeyboardGameSystem.isConsoleSessionActive || KeyboardGameSystem.screenUnavailable {
        self.close(restoreFocus: false)
      } else if Self.uptime - self.lastKeyPress >= 3_600 {
        self.close()
      }
    }
    session.restoreOnClose { timer.invalidate() }
  }

  private func close(restoreFocus: Bool = true) {
    guard let cleanup, !cleanup.isClosed else { return }
    let prior = previousApp
    let returnsToCompanion =
      restoreFocus
      && prior?.processIdentifier == ProcessInfo.processInfo.processIdentifier
    let shouldRestoreOtherApp = restoreFocus && !returnsToCompanion && NSApp.isActive
    cleanup.close {
      if shouldRestoreOtherApp, let prior, !prior.isTerminated,
        NSWorkspace.shared.frontmostApplication != prior
      {
        restoringOtherApp = prior.activate() && NSApp.isActive
      }
    }
    if returnsToCompanion, NSApp.isActive, previousWindow?.isVisible == true {
      previousWindow?.makeKeyAndOrderFront(nil)
    }
    closedAt = Self.uptime
    self.cleanup = nil
    play = nil
    previousApp = nil
    previousWindow = nil
    if returnsToCompanion { presentationChanged() }
  }

  /// macOS can refuse a background app that activates itself. Opening the app again,
  /// like a click on its Dock icon, brings it forward.
  private static func reopenApp() {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    configuration.addsToRecentItems = false
    NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
  }

  private static var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

  private static func timer(every seconds: TimeInterval, _ action: @escaping @MainActor () -> Void)
    -> Timer
  {
    let timer = Timer(timeInterval: seconds, repeats: true) { _ in
      MainActor.assumeIsolated { action() }
    }
    timer.tolerance = seconds * 0.1
    RunLoop.main.add(timer, forMode: .common)
    return timer
  }
}
