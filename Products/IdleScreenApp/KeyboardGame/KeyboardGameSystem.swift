import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import IOKit.hid
import IOKit.pwr_mgt

enum KeyboardGameSystem {
  private static let exitModifiers: NSEvent.ModifierFlags = [.control, .option, .command]
  private static let displayAssertion = "PreventUserIdleDisplaySleep"
  private static let protectedApplications: Set<String> = [
    "com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.ScreenSaver.Engine.legacy",
  ]

  static let inputEvents: NSEvent.EventTypeMask = [
    .keyDown, .keyUp, .flagsChanged,
    .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp,
    .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged, .mouseMoved,
    .mouseEntered, .mouseExited, .mouseCancelled, .scrollWheel, .tabletPoint, .tabletProximity,
    .gesture, .magnify, .smartMagnify, .swipe, .rotate, .pressure, .directTouch, .changeMode,
    .systemDefined, .cursorUpdate,
    NSEvent.EventTypeMask(rawValue: 1 << NSEvent.EventType.quickLook.rawValue),
  ]

  static func externalKeyboard(builtIn: Bool?, transport: String?) -> Bool {
    guard builtIn != true, let transport else { return false }
    return [
      kIOHIDTransportUSBValue, kIOHIDTransportBluetoothValue,
      kIOHIDTransportBluetoothLowEnergyValue, "Bluetooth Low Energy",
    ].contains(transport)
  }

  // Read only connected keyboard metadata once per game. No device is opened.
  static func detectedLayout() -> KeyboardGameLayout {
    guard let matching = IOServiceMatching(kIOHIDDeviceKey) else { return .macBook }
    let dictionary = matching as NSMutableDictionary
    dictionary[kIOPropertyMatchKey] = [
      kIOHIDPrimaryUsagePageKey: kHIDPage_GenericDesktop,
      kIOHIDPrimaryUsageKey: kHIDUsage_GD_Keyboard,
    ]
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
    else { return .macBook }
    defer { IOObjectRelease(iterator) }
    while case let device = IOIteratorNext(iterator), device != 0 {
      defer { IOObjectRelease(device) }
      func value(_ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(device, key as CFString, kCFAllocatorDefault, 0)?
          .takeRetainedValue()
      }
      if externalKeyboard(
        builtIn: value(kIOHIDBuiltInKey) as? Bool, transport: value(kIOHIDTransportKey) as? String)
      {
        return .compact
      }
    }
    return .macBook
  }

  static func isExit(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
    let flags = modifiers.intersection(.deviceIndependentFlagsMask)
      .subtracting([.capsLock, .function, .numericPad])
    return keyCode == kVK_ANSI_K && flags == exitModifiers
  }

  static func lessonKey(_ event: NSEvent) -> KeyboardGameKey? {
    guard event.modifierFlags.isDisjoint(with: exitModifiers) else { return nil }
    switch Int(event.keyCode) {
    case kVK_Space: return .space
    case kVK_UpArrow: return .arrow(.up)
    case kVK_DownArrow: return .arrow(.down)
    case kVK_LeftArrow: return .arrow(.left)
    case kVK_RightArrow: return .arrow(.right)
    default: break
    }
    guard let character = event.charactersIgnoringModifiers?.uppercased() else { return nil }
    if KeyboardGamePicture.alphabet.contains(character) { return .letter(character) }
    if character.count == 1, let digit = Int(character), (0...9).contains(digit) {
      return .number(digit)
    }
    return nil
  }

  static func presentationOptions(allowScreenCornerOption: Bool = true)
    -> NSApplication.PresentationOptions
  {
    // HideDock pairs with HideMenuBar and permits the process, force-quit and session restrictions.
    var options: NSApplication.PresentationOptions = [
      .hideDock, .hideMenuBar, .disableAppleMenu, .disableProcessSwitching,
      .disableForceQuit, .disableSessionTermination, .disableHideApplication,
    ]
    if #available(macOS 27, *), allowScreenCornerOption {
      // NSApplicationPresentationDisableScreenCornerInteractions in the macOS 27 SDK.
      // Use its published bit so the project still builds with Xcode 26.
      options.insert(.init(rawValue: 1 << 15))
    }
    return options
  }

  static var idleSeconds: TimeInterval {
    // kCGAnyInputEventType is an SDK macro whose cast is not imported by Swift.
    guard let anyInput = CGEventType(rawValue: .max) else { return 0 }
    return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
  }

  static func hasAccessibilityAccess() -> Bool {
    AXIsProcessTrusted()
  }

  static func screenSaverDelay() -> Int? {
    CFPreferencesCopyValue(
      "idleTime" as CFString, "com.apple.screensaver" as CFString,
      kCFPreferencesCurrentUser, kCFPreferencesCurrentHost
    ) as? Int
  }

  static var isConsoleSessionActive: Bool {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    return session[kCGSessionOnConsoleKey as String] as? Bool == true
      && session[kCGSessionLoginDoneKey as String] as? Bool == true
  }

  @MainActor
  static var screenUnavailable: Bool {
    // The public session dictionary describes login and console ownership. Check the display
    // and foreground system UI too. The controller also requires successful app activation.
    guard CGDisplayIsAsleep(CGMainDisplayID()) == 0,
      let foreground = NSWorkspace.shared.frontmostApplication
    else { return true }
    if let identifier = foreground.bundleIdentifier, protectedApplications.contains(identifier) {
      return true
    }
    // loginwindow can shield an otherwise active app. Inspect only owner and layer metadata.
    guard
      let visible = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
        as? [[String: Any]]
    else { return true }
    let saverLevel = CGWindowLevelForKey(.screenSaverWindow)
    return visible.contains { window in
      guard let level = window[kCGWindowLayer as String] as? Int32, level >= saverLevel,
        let owner = window[kCGWindowOwnerPID as String] as? pid_t
      else { return false }
      let identifier = NSRunningApplication(processIdentifier: owner)?.bundleIdentifier
      return window[kCGWindowOwnerName as String] as? String == "loginwindow"
        || (identifier.map(protectedApplications.contains) ?? false)
    }
  }

  static func displaySleepPrevented() -> Bool {
    var assertions: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&assertions) == kIOReturnSuccess,
      let processes = assertions?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
    else { return true }
    let pid = ProcessInfo.processInfo.processIdentifier
    return processes.contains { owner, entries in
      owner.int32Value != pid
        && entries.contains { entry in
          let type = entry["AssertType"] as? String
          let level = entry["AssertLevel"] as? Int
          return (type == displayAssertion || type == "NoDisplaySleepAssertion") && (level ?? 0) > 0
        }
    }
  }

  static func preventDisplaySleep() -> IOPMAssertionID? {
    var assertion = IOPMAssertionID(0)
    let result = IOPMAssertionCreateWithName(
      displayAssertion as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
      "IdleScreen keyboard game" as CFString, &assertion)
    return result == kIOReturnSuccess ? assertion : nil
  }

  static func releaseDisplaySleep(_ assertion: IOPMAssertionID) {
    IOPMAssertionRelease(assertion)
  }
}
