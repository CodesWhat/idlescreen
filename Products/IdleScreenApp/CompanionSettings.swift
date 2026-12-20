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

struct CompanionSettings: View {
  @Environment(IdleScreenCompanionNavigation.self) private var navigation
  @Environment(IdleScreenAppModel.self) private var model
  @AppStorage(IdleScreenSetupStore.completedKey) private var setupCompleted = false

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
      switch navigation.settingsTab {
      case .general: general
      case .displays: DisplaysView()
      case .agents: IntegrationsView()
      case .diagnostics: StatusView(detailsInitiallyExpanded: true)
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

  private var general: some View {
    let registered = model.registrationAssessment.isCurrentBuild
    let selected = model.selection?.isSelectedEverywhere == true
    let ready = selected && registered
    return VStack(alignment: .leading, spacing: 20) {
      Text("General").font(DesignFont.display())
      HStack(spacing: 18) {
        SaverTile(art: model.configuration.saver.artwork, cornerRadius: 10).frame(
          width: 160, height: 80)
        VStack(alignment: .leading, spacing: 6) {
          Text(model.configuration.saver.title).font(DesignFont.sans(18, .semibold))
          Text(
            ready
              ? "IdleScreen is your Mac’s screen saver."
              : registered
                ? "Choose IdleScreen in macOS Screen Saver settings."
                : "Connect IdleScreen to macOS to finish setup."
          )
          .foregroundStyle(DesignPalette.ink2)
        }
      }
      if !ready {
        Button("Finish Mac Setup") {
          navigation.showSetup()
        }.buttonStyle(.designPrimary)
      }
      if let error = model.lastError {
        DesignNotice(kind: .attention, text: UserFacingIssue.message(for: error))
      }
      DesignHairline()
      Button("macOS Screen Saver Settings…") { model.openScreenSaverSettings() }.buttonStyle(
        .designSecondary)
      Spacer()
    }.frame(maxWidth: 620, alignment: .leading).padding(36).frame(
      maxWidth: .infinity, maxHeight: .infinity)
  }
}
