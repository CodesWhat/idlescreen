import AppKit
import SwiftUI

struct IdleScreenMenuBar: View {
  @Environment(IdleScreenAppModel.self) private var model

  var body: some View {
    Text(model.configuration.saver.title)
    Button("Start Now") {
      model.startScreenSaver()
    }
    .keyboardShortcut("s")
    .disabled(
      !isReady || model.isRegistering || model.isStartingScreenSaver || !model.isExtensionEmbedded
    )
    .onAppear {
      model.refresh()
    }

    if model.saverActionError != nil {
      Button("Couldn’t finish. Open Diagnostics…") {
        (NSApp.delegate as? IdleScreenAppDelegate)?.showDiagnostics()
      }
    }

    Divider()

    Button("Play Keyboard Game") {
      (NSApp.delegate as? IdleScreenAppDelegate)?.playKeyboardGame()
    }
    .disabled(
      !IdleScreenLaunchPolicy.allowsKeyboardGame(arguments: ProcessInfo.processInfo.arguments))

    Button("Choose Screen Saver…") {
      (NSApp.delegate as? IdleScreenAppDelegate)?.showStudio()
    }

    Button("IdleScreen Settings…") {
      (NSApp.delegate as? IdleScreenAppDelegate)?.showSettings()
    }
    Button("macOS Screen Saver Settings…") {
      model.openScreenSaverSettings()
    }

    Button("Open Diagnostics…") {
      (NSApp.delegate as? IdleScreenAppDelegate)?.showDiagnostics()
    }

    if model.isRefreshing {
      Divider()
      Label("Checking IdleScreen…", systemImage: "arrow.clockwise")
    } else if !model.registrationAssessment.isCurrentBuild {
      Divider()
      Button(registrationActionTitle) {
        model.registerExtension()
      }
      .disabled(
        model.isRegistering
          || model.isStartingScreenSaver
          || !model.isExtensionEmbedded
      )
    } else if needsSelection {
      // Start Now is disabled because another screen saver is chosen. Say what to do about it.
      Divider()
      Button(registrationActionTitle) {
        model.openScreenSaverSettings()
      }
    }

    Divider()

    Button("Quit IdleScreen") {
      NSApp.terminate(nil)
    }
    .keyboardShortcut("q")
  }

  private var isReady: Bool {
    model.hasFreshSaverStatus
      && model.registrationAssessment.isCurrentBuild
      && model.selection?.isSelectedEverywhere == true
  }

  /// Registered, and macOS has answered that IdleScreen isn't the chosen screen saver.
  private var needsSelection: Bool {
    model.hasFreshSaverStatus && model.selection?.isSelectedEverywhere == false
  }

  private var registrationActionTitle: String {
    if model.registrationAssessment.isCurrentBuild {
      return "Choose IdleScreen in Settings"
    }
    return switch model.registrationAssessment.location {
    case .currentBuild: "Choose IdleScreen in Settings"
    case .differentCopy: "Repair IdleScreen"
    case .notRegistered: "Set Up IdleScreen"
    }
  }
}
