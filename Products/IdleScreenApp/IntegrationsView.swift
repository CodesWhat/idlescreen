import Foundation
import IdleScreenCore
import IdleScreenRenderer
import SwiftUI

struct IntegrationsView: View {
  @Environment(IdleScreenAppModel.self) private var model
  @Environment(IdleScreenCompanionNavigation.self) private var navigation
  @State private var expandedSnippet: IdleScreenAgentProvider?
  @State private var previewStartedAt = Date()
  @State private var sampleState: IdleScreenAgentSignalState?
  private let detailsInitiallyExpanded: Bool

  init(detailsInitiallyExpanded: Bool = false) {
    self.detailsInitiallyExpanded = detailsInitiallyExpanded
  }

  var body: some View {
    WorkbenchSplit(showsInspector: navigation.isInspectorVisible) {
      VStack(spacing: 0) {
        WorkbenchHeader(title: "Agents") {
          previewPicker
        }
        ScrollView {
          VStack(alignment: .leading, spacing: 22) {
            if let status = model.agentIntegration.status {
              DesignNotice(kind: Self.statusKind(status), text: status)
            }
            preview
            VStack(alignment: .leading, spacing: 12) {
              DesignEyebrow("Connections")
              DesignColumns(minColumnWidth: 268, spacing: 14) {
                providerSection(.codex)
                providerSection(.claude)
              }
              Label(
                "Agent signals exclude prompts, commands and transcripts.",
                systemImage: "lock"
              )
              .font(DesignFont.sans(DesignFont.caption)).foregroundStyle(DesignPalette.ink2)
              .accessibilityIdentifier("agents-privacy-note")
            }
            details
          }
          .frame(maxWidth: 1100)
          .padding(.horizontal, 24).padding(.vertical, 18)
          .frame(maxWidth: .infinity)
        }
        .background(DesignPalette.bg)
      }
    } inspector: {
      WorkbenchInspector(
        eyebrow: "Agents", title: "Presentation"
      ) {
        stateStyles
        presentationControls
      }
    }
    .onAppear {
      model.agentIntegration.refreshAgentHookInstallationStatus()
      model.agentIntegration.refreshAgentSignals()
    }
  }

  /// Failures and unavailable states read as errors, the rest as a plain result.
  static func statusKind(_ status: String) -> DesignStatusKind {
    let lower = status.lowercased()
    if lower.contains("failed") || lower.contains("unavailable") { return .error }
    if lower.hasPrefix("enable this provider") { return .attention }
    return .ok
  }

  private var previewPicker: some View {
    Picker("Preview agent state", selection: $sampleState) {
      Text("Auto").tag(nil as IdleScreenAgentSignalState?)
      Text("Working").tag(IdleScreenAgentSignalState.working)
      Text("Attention").tag(IdleScreenAgentSignalState.needsAttention)
      Text("Done").tag(IdleScreenAgentSignalState.done)
      Text("Error").tag(IdleScreenAgentSignalState.error)
    }
    .labelsHidden()
    .pickerStyle(.segmented)
    .fixedSize()
    .accessibilityLabel("Preview agent state")
    .help("Preview both characters without sending a signal. Auto follows live activity.")
    .onChange(of: sampleState) { previewStartedAt = Date() }
  }

  private var preview: some View {
    TimelineView(.periodic(from: .now, by: 1)) { timeline in
      let live = model.agentIntegration.agentPresentations(at: timeline.date)
      let showingLive = sampleState == nil && !live.isEmpty
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          DesignEyebrow("Saver preview")
          Spacer()
          if showingLive {
            DesignStatus(kind: .ok, text: "Live")
          } else {
            Text(sampleState == nil ? "Sample · Waiting for activity" : "Sample · No signal sent")
              .font(DesignFont.sans(DesignFont.caption)).foregroundStyle(DesignPalette.ink2)
          }
        }
        IdleScreenMetalPreview(
          configuration: previewConfiguration(showingLive ? live : samplePresentations),
          mode: .generative,
          cameraFrame: nil
        )
        .environment(\.colorScheme, .dark)
        .frame(height: 188)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel("Saver preview with agent status sprites")
      }
    }
  }

  private func badge(_ kind: IdleScreenAgentSpriteKind) -> some View {
    let rows = kind.badgePixels
    return Canvas { context, size in
      let origin = (size.width - CGFloat(rows[0].count) * 2) / 2
      for (y, row) in rows.enumerated() {
        for (x, pixel) in row.enumerated() {
          guard let pixel else { continue }
          let rect = CGRect(x: origin + CGFloat(x * 2), y: CGFloat(8 + y * 2), width: 2, height: 2)
          context.fill(
            Path(rect),
            with: .color(
              Color(
                red: Double(pixel.x), green: Double(pixel.y), blue: Double(pixel.z))))
        }
      }
    }
    .frame(width: 62, height: 52)
    .background(DesignPalette.previewGround, in: RoundedRectangle(cornerRadius: 9))
    .accessibilityHidden(true)
  }

  private func providerSection(_ provider: IdleScreenAgentProvider) -> some View {
    let name = provider.displayName
    let enabled = model.configuration.agentIntegration.isEnabled(for: provider)
    let installed =
      provider == .codex
      ? model.agentIntegration.codexHooksInstalled : model.agentIntegration.claudeHooksInstalled
    return DesignCard {
      HStack(spacing: 12) {
        badge(provider == .codex ? .codex : .claude)
        VStack(alignment: .leading, spacing: 4) {
          Text(name).font(DesignFont.sans(16, .semibold)).accessibilityAddTraits(.isHeader)
          Text(installed ? "Hooks installed" : "No hooks installed")
            .font(DesignFont.sans(DesignFont.caption)).foregroundStyle(DesignPalette.ink2)
        }
        Spacer(minLength: 0)
        Toggle("Show \(name) status", isOn: providerEnabledBinding(provider))
          .labelsHidden().accessibilityLabel("Show \(name) status")
          .help("Show \(name) activity on the saver").toggleStyle(.designSwitch)
      }
      .padding(14)
      HStack(spacing: 8) {
        if installed {
          Button("Uninstall hooks") { model.agentIntegration.uninstallAgentHooks(for: provider) }
            .buttonStyle(.designDestructive)
            .accessibilityHint("Removes IdleScreen's \(name) hooks")
        } else if model.hasSharedContainer {
          Button("Install hooks") { model.agentIntegration.installAgentHooks(for: provider) }
            .buttonStyle(.designPrimary)
            .accessibilityHint("Adds IdleScreen's \(name) hooks")
            .disabled(!enabled)
            .help(enabled ? "Connect \(name)" : "Turn on \(name) status first")
        } else {
          Text("Hooks need a signed build")
            .font(DesignFont.sans(DesignFont.caption)).foregroundStyle(DesignPalette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        Button("Send test") { model.agentIntegration.testAgentSignal(for: provider) }
          .buttonStyle(.designSecondary)
          .accessibilityHint("Sends a sample \(name) status")
          .disabled(!enabled)
          .help(enabled ? "Send a sample \(name) status" : "Turn on \(name) status first")
      }
      .padding(14)
    }
  }

  private var presentationControls: some View {
    DesignSection(eyebrow: "Messages") {
      DesignRow(
        title: "Message timeout",
        detail: "How long a status stays on screen."
      ) {
        Slider(value: timeoutBinding, in: 15...600, step: 15) {
          Text("Message timeout")
        }
        .labelsHidden()
        .accessibilityLabel("Message timeout")
        .accessibilityValue("\(Int(model.configuration.agentIntegration.messageTimeout)) seconds")
        .frame(width: 140)
        Text("\(Int(model.configuration.agentIntegration.messageTimeout)) sec")
          .font(DesignFont.mono(DesignFont.detail))
          .foregroundStyle(DesignPalette.ink2)
          .frame(width: 60, alignment: .trailing)
          .accessibilityHidden(true)
      }
      DesignRow(title: "Show on", detail: "Which displays show the status.") {
        DesignPopup(
          title: "Show on",
          selection: destinationBinding,
          choices: [
            DesignChoice("All displays", IdleScreenAgentDisplayDestination.all),
            DesignChoice("Primary display", IdleScreenAgentDisplayDestination.primary),
            DesignChoice("Focus display", IdleScreenAgentDisplayDestination.focus),
          ]
        )
      }
      DesignRow(
        title: "Show provider name",
        detail: "Label each status with Codex or Claude."
      ) {
        Toggle("Show provider name", isOn: showsProviderBinding)
          .labelsHidden()
          .accessibilityLabel("Show provider name")
          .toggleStyle(.designSwitch)
      }
      DesignRow(
        title: "Show message text",
        detail: "Include the short message when the agent sends one."
      ) {
        Toggle("Show message text", isOn: showsMessageBinding)
          .labelsHidden()
          .accessibilityLabel("Show message text")
          .toggleStyle(.designSwitch)
      }
      DesignRow(
        title: "Quiet hours",
        detail: "Hide agent status during a daily window."
      ) {
        Toggle("Quiet hours", isOn: quietHoursEnabledBinding)
          .labelsHidden()
          .accessibilityLabel("Quiet hours")
          .toggleStyle(.designSwitch)
      }
      if model.configuration.agentIntegration.quietHours != nil {
        DesignRow(title: "Quiet from") {
          DatePicker(
            "Quiet hours start",
            selection: quietStartBinding,
            displayedComponents: .hourAndMinute
          )
          .labelsHidden()
          .accessibilityLabel("Quiet hours start")
        }
        DesignRow(title: "Quiet until") {
          DatePicker(
            "Quiet hours end",
            selection: quietEndBinding,
            displayedComponents: .hourAndMinute
          )
          .labelsHidden()
          .accessibilityLabel("Quiet hours end")
        }
      }
    }
  }

  private var stateStyles: some View {
    DesignSection(eyebrow: "State styles") {
      stateStyleRow("Working", keyPath: \.working)
      stateStyleRow("Needs attention", keyPath: \.needsAttention)
      stateStyleRow("Done", keyPath: \.done)
      stateStyleRow("Error", keyPath: \.error)
    }
  }

  private var details: some View {
    DesignDetails(initiallyExpanded: detailsInitiallyExpanded) {
      DesignRow(title: "Active signal") {
        DesignValueText(activeSignalSummary)
      }
      DesignRow(title: "Ignored events") {
        DesignValueText(
          "Codex \(model.agentIntegration.agentIgnoredEventCounts[.codex, default: 0]) · "
            + "Claude \(model.agentIntegration.agentIgnoredEventCounts[.claude, default: 0])"
        )
      }
      if let status = model.agentIntegration.status {
        DesignRow(title: "Last result") {
          DesignValueText(status)
        }
      }
      DesignRow(title: "Codex events", detail: "How Codex events map to states.") {
        DesignValueText(providerMapping(.codex))
      }
      DesignRow(title: "Claude events", detail: "How Claude events map to states.") {
        DesignValueText(providerMapping(.claude))
      }
      hookConfigRow(.codex)
      hookConfigRow(.claude)
      DesignRow(title: "Clear signals", detail: "Remove every active agent status.") {
        Button("Clear all signals") {
          model.agentIntegration.clearAgentSignals()
        }
        .buttonStyle(.designDestructive)
        .accessibilityLabel("Clear all signals")
        .accessibilityHint("Removes every active agent status")
      }
    }
  }

  @ViewBuilder
  private func hookConfigRow(_ provider: IdleScreenAgentProvider) -> some View {
    let name = provider.displayName
    let isExpanded = expandedSnippet == provider
    DesignRow(
      title: "\(name) hook config",
      detail: "The entries IdleScreen adds to \(name)."
    ) {
      Button(isExpanded ? "Hide hook config" : "Show hook config") {
        expandedSnippet = isExpanded ? nil : provider
      }
      .buttonStyle(.designSecondary)
      .accessibilityLabel(isExpanded ? "Hide hook config" : "Show hook config")
      .accessibilityHint("\(name) hook entries")
    }
    if isExpanded {
      VStack(alignment: .leading, spacing: 8) {
        ScrollView(.horizontal) {
          Text(model.agentIntegration.previewAgentHookConfiguration(for: provider))
            .font(DesignFont.mono(DesignFont.caption))
            .foregroundStyle(DesignPalette.ink)
            .textSelection(.enabled)
            .padding(10)
        }
        .background(DesignPalette.bg, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("\(name) hook config")
        Text(
          provider == .codex
            ? "Codex asks you to review and trust non-managed command hooks with /hooks after installation."
            : "Installation merges these entries into ~/.claude/settings.json and keeps your other settings."
        )
        .font(DesignFont.sans(DesignFont.caption))
        .foregroundStyle(DesignPalette.ink2)
        .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.horizontal, DesignMetrics.rowHorizontalPadding)
      .padding(.vertical, DesignMetrics.rowVerticalPadding)
    }
  }

  private var activeSignalSummary: String {
    guard let signal = model.agentIntegration.activeAgentSignal else { return "No active signal" }
    return "\(signal.provider.displayName) \(stateSentence(signal.state)). "
      + "Clears at \(signal.expiresAt.formatted(date: .omitted, time: .shortened))."
  }

  private func stateSentence(_ state: IdleScreenAgentSignalState) -> String {
    switch state {
    case .working: "is working"
    case .needsAttention: "needs attention"
    case .done: "is done"
    case .error: "hit an error"
    case .idle: "is idle"
    }
  }

  private func styleName(_ style: IdleScreenAgentVisualStyle) -> String {
    switch style {
    case .subtle: "Subtle"
    case .active: "Active"
    case .attention: "Attention"
    case .success: "Success"
    case .failure: "Failure"
    case .hidden: "Hidden"
    }
  }

  private func previewConfiguration(_ presentations: [IdleScreenAgentOverlayPresentation])
    -> IdleScreenRendererConfiguration
  {
    var configuration = model.configuration.rendererConfiguration(
      for: nil,
      agentPresentations: presentations,
      reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    )
    configuration.glyphScale = 0
    return configuration
  }

  private var samplePresentations: [IdleScreenAgentOverlayPresentation] {
    let integration = model.configuration.agentIntegration
    func sample(
      _ provider: IdleScreenAgentProvider,
      _ state: IdleScreenAgentSignalState,
      _ style: IdleScreenAgentVisualStyle,
      startedAt: Date
    ) -> IdleScreenAgentOverlayPresentation {
      IdleScreenAgentOverlayPresentation(
        provider: provider,
        state: state,
        providerLabel: nil,
        title: "",
        message: nil,
        style: style,
        position: integration.overlayPosition,
        accessibilityLabel: "",
        expiresAt: startedAt.addingTimeInterval(3_600),
        startedAt: startedAt
      )
    }
    if let sampleState {
      return [IdleScreenAgentProvider.claude, .codex].map {
        sample(
          $0, sampleState, integration.stateVisuals.style(for: sampleState),
          startedAt: previewStartedAt)
      }
    }
    return [
      sample(
        .claude, .working, integration.stateVisuals.working, startedAt: previewStartedAt),
      sample(
        .codex, .needsAttention, integration.stateVisuals.needsAttention,
        startedAt: previewStartedAt.addingTimeInterval(-30)),
    ].filter { $0.style != .hidden }
  }

  private func providerEnabledBinding(
    _ provider: IdleScreenAgentProvider
  ) -> Binding<Bool> {
    Binding(
      get: { model.configuration.agentIntegration.isEnabled(for: provider) },
      set: { enabled in
        model.updateAgentIntegration {
          if provider == .codex { $0.codexEnabled = enabled } else { $0.claudeEnabled = enabled }
        }
      }
    )
  }

  private var timeoutBinding: Binding<Double> {
    Binding(
      get: { model.configuration.agentIntegration.messageTimeout },
      set: { value in model.updateAgentIntegration { $0.messageTimeout = value } }
    )
  }

  private var destinationBinding: Binding<IdleScreenAgentDisplayDestination> {
    Binding(
      get: { model.configuration.agentIntegration.displayDestination },
      set: { value in model.updateAgentIntegration { $0.displayDestination = value } }
    )
  }

  private var showsProviderBinding: Binding<Bool> {
    Binding(
      get: { model.configuration.agentIntegration.showsProviderLabel },
      set: { value in model.updateAgentIntegration { $0.showsProviderLabel = value } }
    )
  }

  private var showsMessageBinding: Binding<Bool> {
    Binding(
      get: { model.configuration.agentIntegration.showsMessage },
      set: { value in model.updateAgentIntegration { $0.showsMessage = value } }
    )
  }

  private var quietHoursEnabledBinding: Binding<Bool> {
    Binding(
      get: { model.configuration.agentIntegration.quietHours != nil },
      set: { enabled in
        model.updateAgentIntegration {
          $0.quietHours =
            enabled
            ? IdleScreenAgentQuietHours(startMinute: 1_320, endMinute: 420)
            : nil
        }
      }
    )
  }

  private var quietStartBinding: Binding<Date> { quietDateBinding(isStart: true) }
  private var quietEndBinding: Binding<Date> { quietDateBinding(isStart: false) }

  private func quietDateBinding(isStart: Bool) -> Binding<Date> {
    Binding(
      get: {
        let quiet =
          model.configuration.agentIntegration.quietHours
          ?? .init(startMinute: 1_320, endMinute: 420)
        return date(for: isStart ? quiet.startMinute : quiet.endMinute)
      },
      set: { date in
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        model.updateAgentIntegration {
          let quiet =
            $0.quietHours
            ?? .init(startMinute: 1_320, endMinute: 420)
          $0.quietHours = .init(
            startMinute: isStart ? minute : quiet.startMinute,
            endMinute: isStart ? quiet.endMinute : minute
          )
        }
      }
    )
  }

  private func stateStyleRow(
    _ label: String,
    keyPath: WritableKeyPath<IdleScreenAgentStateVisuals, IdleScreenAgentVisualStyle>
  ) -> some View {
    HStack {
      Text(label).font(DesignFont.sans(DesignFont.detail, .medium))
      Spacer(minLength: 4)
      DesignPopup(
        title: "\(label) style",
        selection: Binding(
          get: { model.configuration.agentIntegration.stateVisuals[keyPath: keyPath] },
          set: { value in
            model.updateAgentIntegration { $0.stateVisuals[keyPath: keyPath] = value }
          }
        ),
        choices: IdleScreenAgentVisualStyle.allCases.map {
          DesignChoice(styleName($0), $0)
        }
      )
    }
    .padding(.vertical, 5)
  }

  private func date(for minute: Int) -> Date {
    Calendar.current.date(
      bySettingHour: minute / 60,
      minute: minute % 60,
      second: 0,
      of: Date()
    ) ?? Date()
  }

  private func providerMapping(_ provider: IdleScreenAgentProvider) -> String {
    switch provider {
    case .codex:
      "Start or prompt: working\nPermission: needs attention\nStop: done\nSession end: clears"
    case .claude:
      "Start or prompt: working\nPermission or notification: needs attention\nStop: done\nFailure: error\nSession end: clears"
    }
  }
}
