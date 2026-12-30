import IdleScreenCore
import SwiftUI

enum CompanionSettingsTab: String, CaseIterable {
  case general = "General"
  case displays = "Displays"
  case agents = "Agent Overlays"
  case diagnostics = "Diagnostics"

  var symbol: String {
    switch self {
    case .general: "gearshape"
    case .displays: "display.2"
    case .agents: "point.3.connected.trianglepath.dotted"
    case .diagnostics: "waveform.path.ecg"
    }
  }
}

/// The one save problem Settings shows above every tab. Settings that couldn't be read outrank a save that failed.
enum SettingsSaveProblem: Equatable {
  case unreadableSettings
  case unsavedChange
  case unsavedSettings

  init?(loadFailure: String?, saveFailure: String?, atLaunch: Bool = false) {
    if loadFailure != nil {
      self = .unreadableSettings
    } else if saveFailure != nil {
      self = atLaunch ? .unsavedSettings : .unsavedChange
    } else {
      return nil
    }
  }

  var message: String {
    switch self {
    case .unreadableSettings:
      "IdleScreen couldn't read your saved settings, so changes won't be saved."
    case .unsavedChange:
      "IdleScreen couldn't save that change. Your previous settings are still in place."
    case .unsavedSettings:
      "IdleScreen couldn't save your settings. Changes may not last after you quit."
    }
  }
}

struct CompanionSettings: View {
  @Environment(IdleScreenCompanionNavigation.self) private var navigation
  @Environment(IdleScreenAppModel.self) private var model
  @AppStorage(IdleScreenSetupStore.completedKey) private var setupCompleted = false
  /// Lets a render show a setup state without a status check.
  private let setupStateOverride: SaverSetupState?
  private let keyboardGame: KeyboardGameController?

  init(
    setupStateOverride: SaverSetupState? = nil,
    keyboardGame: KeyboardGameController? = nil
  ) {
    self.setupStateOverride = setupStateOverride
    self.keyboardGame = keyboardGame
  }

  var body: some View {
    @Bindable var navigation = navigation
    VStack(spacing: 0) {
      Picker("Settings", selection: $navigation.settingsTab) {
        ForEach(CompanionSettingsTab.allCases, id: \.self) { tab in
          Label(tab.rawValue, systemImage: tab.symbol).tag(tab)
        }
      }.pickerStyle(.segmented).labelsHidden().accessibilityLabel("Settings")
        .fixedSize().padding(.vertical, 14)
      Divider()
      saveProblemNotice
      switch navigation.settingsTab {
      case .general: ScrollView { general }
      case .displays: DisplaysView()
      case .agents: IntegrationsView()
      case .diagnostics:
        StatusView(detailsInitiallyExpanded: true, sitsUnderSaveNotice: true)
      }
    }
    .background(DesignPalette.surface)
    .frame(minWidth: 900, minHeight: 600)
    .onAppear { model.refresh() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in model.refresh() }
    .sheet(isPresented: $navigation.showingSetup) {
      SetupFlowView(
        onFinish: {
          setupCompleted = true
          navigation.showingSetup = false
        },
        onLater: {
          navigation.setupSession.deferSetup()
          navigation.showingSetup = false
        }
      ).frame(width: 850, height: 540)
    }
  }

  @ViewBuilder private var saveProblemNotice: some View {
    if let problem = SettingsSaveProblem(
      loadFailure: model.configurationLoadFailure, saveFailure: model.configurationSaveFailure,
      atLaunch: model.saveFailedAtLaunch)
    {
      HStack(spacing: 10) {
        DesignNotice(kind: .attention, text: problem.message)
        if problem == .unreadableSettings, let url = model.configurationFileURL {
          Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            .buttonStyle(.designSecondary)
        }
      }
      .padding(.horizontal, 36).padding(.vertical, 12)
    }
  }

  private var general: some View {
    let setup = setupStateOverride ?? SaverSetupState(model: model)
    let description =
      switch setup {
      case .checking, .unavailable: setup.statusText ?? ""
      case .ready: "IdleScreen is your Mac’s screen saver."
      case .notSelected: "Choose IdleScreen in macOS Screen Saver settings."
      case .notRegistered: "Connect IdleScreen to macOS to finish setup."
      }
    return VStack(alignment: .leading, spacing: 20) {
      Text("General").font(DesignFont.display())
      HStack(spacing: 18) {
        SaverTile(art: model.configuration.saver.artwork, cornerRadius: 10).frame(
          width: 160, height: 80)
        VStack(alignment: .leading, spacing: 6) {
          Text(model.configuration.saver.title).font(DesignFont.sans(18, .semibold))
          Text(description)
            .foregroundStyle(DesignPalette.ink2)
        }
      }
      if let title = setup.actionTitle {
        Button(title) { setup.perform(in: navigation) }.buttonStyle(.designPrimary)
      }
      if let error = model.errorBeyondSaveNotice {
        DesignNotice(kind: .attention, text: UserFacingIssue.message(for: error))
      }
      DesignHairline()
      Button("macOS Screen Saver Settings…") { model.openScreenSaverSettings() }.buttonStyle(
        .designSecondary)
      if let keyboardGame {
        DesignHairline()
        keyboardGameSection(keyboardGame)
      }
    }.frame(maxWidth: 620, alignment: .leading).padding(36)
      .frame(maxWidth: .infinity, alignment: .top)
  }

  private func keyboardGameSection(_ game: KeyboardGameController) -> some View {
    let available = game.isAvailable
    return KeyboardGameSettingsSection(
      preferences: game.preferences, play: { game.playNow() }, canPlay: available,
      screenSaverDelay: { available ? KeyboardGameSystem.screenSaverDelay() : nil },
      accessibilityAccess: { available && KeyboardGameSystem.hasAccessibilityAccess() })
  }
}
