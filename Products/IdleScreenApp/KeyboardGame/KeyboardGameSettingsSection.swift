import SwiftUI

struct KeyboardGameSettingsSection: View {
  @Environment(\.openURL) private var openURL
  @ObservedObject var preferences: KeyboardGamePreferences
  let play: () -> Void
  var canPlay = true
  var screenSaverDelay: () -> Int? = { nil }
  var accessibilityAccess: () -> Bool = { false }

  private static let accessibilitySettingsURL = URL(
    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

  var body: some View {
    let progress = preferences.practiceProgress
    VStack(alignment: .leading, spacing: 10) {
      Text("Keyboard game")
        .font(DesignFont.sans(18, .semibold))
        .accessibilityAddTraits(.isHeader)
      Picker("Practice", selection: $preferences.level) {
        ForEach(KeyboardGameLevel.allCases, id: \.self) { level in
          Text(level.title).tag(level)
        }
      }
      .fixedSize()
      Text(progress.summary)
        .foregroundStyle(DesignPalette.ink2)
      if let next = progress.suggestedLevel(after: preferences.level) {
        Button("Try \(next.title)") { preferences.level = next }
          .buttonStyle(.designSecondary)
      }
      Text("Practice stays at the level you choose.")
        .foregroundStyle(DesignPalette.ink2)
      Picker("Keyboard layout", selection: $preferences.layout) {
        Text("Automatic").tag(KeyboardGameLayoutChoice.automatic)
        Text("MacBook Pro").tag(KeyboardGameLayoutChoice.macBook)
        Text("75%").tag(KeyboardGameLayoutChoice.compact)
      }
      .fixedSize()
      if preferences.layout == .automatic {
        Text(
          "The game shows the MacBook Pro layout. If a USB or Bluetooth keyboard is connected when you start, it shows the 75% layout."
        )
        .foregroundStyle(DesignPalette.ink2)
      }
      Toggle("Open when the Mac is idle", isOn: $preferences.enabled)
        .toggleStyle(.switch)
        .fixedSize()
      Picker("Idle for", selection: $preferences.delay) {
        ForEach(KeyboardGameDelay.allCases, id: \.self) { delay in
          Text("\(delay.rawValue) minutes").tag(delay)
        }
      }
      .fixedSize()
      .disabled(!preferences.enabled)
      if preferences.delay.screenSaverStartsFirst(after: preferences.screenSaverSeconds) {
        Text("The screen saver will start first.")
          .foregroundStyle(DesignPalette.ink2)
      }
      Text(
        "The game opens only while IdleScreen is running. The Mac stays unlocked while you play."
      )
      .foregroundStyle(DesignPalette.ink2)
      Text(
        preferences.level == .firstSounds
          ? "Turn on sound for this activity. Press Space to hear the word again."
          : "You can play with the sound off. Turn it on to hear letters, words and counting."
      )
      .foregroundStyle(DesignPalette.ink2)
      Text("To exit, hold Control, Option and Command, then press K.")
        .foregroundStyle(DesignPalette.ink2)
      if preferences.hasAccessibilityAccess {
        Text("Shortcuts like Spotlight are blocked during the game.")
          .foregroundStyle(DesignPalette.ink2)
      } else {
        Text(
          "Some shortcuts, like Spotlight, can still open. To block them, allow IdleScreen in Accessibility settings."
        )
        .foregroundStyle(DesignPalette.ink2)
        if let url = Self.accessibilitySettingsURL {
          Button("Accessibility Settings…") { openURL(url) }
            .buttonStyle(.designSecondary)
        }
      }
      HStack(spacing: 10) {
        Button("Play Now", action: play)
          .buttonStyle(.designPrimary)
          .disabled(!canPlay)
        Button("Start Over") { preferences.startOver() }
          .buttonStyle(.designSecondary)
      }
    }
    .onAppear { refreshSystemState() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in refreshSystemState() }
  }

  private func refreshSystemState() {
    preferences.refreshSystemState(
      screenSaverDelay: screenSaverDelay, accessibilityAccess: accessibilityAccess)
  }
}
