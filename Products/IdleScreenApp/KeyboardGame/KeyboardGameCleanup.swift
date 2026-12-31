import Carbon.HIToolbox

@MainActor
final class KeyboardGameCleanup {
  private var actions: [() -> Void] = []
  private(set) var isClosed = false
  private let restorePolicy: () -> Void

  init(restorePolicy: @escaping () -> Void = {}) {
    self.restorePolicy = restorePolicy
  }

  func restoreOnClose(_ action: @escaping () -> Void) {
    actions.append(action)
  }

  func suppressSystemShortcuts(
    push: (OptionBits) -> UnsafeMutableRawPointer? = PushSymbolicHotKeyMode,
    pop: @escaping (UnsafeMutableRawPointer) -> Void = PopSymbolicHotKeyMode
  ) {
    guard !isClosed,
      let request = push(OptionBits(kHIHotKeyModeAllDisabledExceptUniversalAccess))
    else { return }
    // Carbon records the request even when Accessibility access hasn't been granted.
    restoreOnClose { pop(request) }
  }

  func close(restoreFocus: () -> Void = {}) {
    guard !isClosed else { return }
    isClosed = true
    let restoring = actions.reversed()
    actions = []
    for action in restoring { action() }
    // Returning to accessory mode first gives Finder the activation instead.
    restoreFocus()
    restorePolicy()
  }
}
