import IdleScreenCore
import SwiftUI

extension IdleScreenSceneLibraryEntry {
  var artwork: SaverTileArt {
    switch self {
    case .camera: .camera
    case .pattern(let pattern): .pattern(pattern)
    }
  }
}

/// What the gallery and General may say about screen saver setup. A check that hasn't answered, or couldn't, never reads as
/// unfinished setup.
enum SaverSetupState: Equatable {
  case checking
  case unavailable
  case ready
  case notSelected
  case notRegistered

  /// `isSelectedEverywhere` is nil until a check has answered. While a later check runs, the last answer stands.
  init(
    hasFreshStatus: Bool, isCheckPending: Bool, isCurrentBuild: Bool, isSelectedEverywhere: Bool?
  ) {
    if !hasFreshStatus, !isCheckPending {
      self = .unavailable
    } else if !hasFreshStatus, isSelectedEverywhere == nil {
      self = .checking
    } else if !isCurrentBuild {
      self = .notRegistered
    } else {
      self = isSelectedEverywhere == true ? .ready : .notSelected
    }
  }

  @MainActor
  init(model: IdleScreenAppModel) {
    self.init(
      hasFreshStatus: model.hasFreshSaverStatus, isCheckPending: model.isSaverCheckPending,
      isCurrentBuild: model.registrationAssessment.isCurrentBuild,
      isSelectedEverywhere: model.selection?.isSelectedEverywhere)
  }

  /// What stands in for the setup prompt while there is no answer.
  var statusText: String? {
    switch self {
    case .checking: "Checking…"
    case .unavailable: "Couldn't check"
    case .ready, .notSelected, .notRegistered: nil
    }
  }

  var actionTitle: String? {
    switch self {
    case .checking, .ready: nil
    case .unavailable: "Open Diagnostics"
    case .notSelected, .notRegistered: "Finish Mac Setup"
    }
  }

  @MainActor
  func perform(in navigation: IdleScreenCompanionNavigation) {
    switch self {
    case .checking, .ready: break
    case .unavailable: navigation.settings(.diagnostics)
    case .notSelected, .notRegistered: navigation.showSetup()
    }
  }
}

struct SaverGallery: View {
  typealias Entry = IdleScreenSceneLibraryEntry
  @Environment(IdleScreenAppModel.self) private var model
  @Environment(IdleScreenCompanionNavigation.self) private var navigation
  @FocusState private var focus: String?
  @State private var previousTile: String?
  private var workspace: SaverWorkspace { navigation.workspace }
  private var active: Entry { model.configuration.saver }
  /// Lets a render show a setup state without a status check.
  private let setupStateOverride: SaverSetupState?

  init(setupStateOverride: SaverSetupState? = nil) {
    self.setupStateOverride = setupStateOverride
  }

  static func savedLooksValue(_ count: Int) -> String {
    count == 1 ? "1 saved look" : "\(count) saved looks"
  }

  static let scenes: [Entry] = [.pattern(.aquarium), .camera, .pattern(.pixelMaterials)]
  static let special: [Entry] = [.pattern(.demoScroller), .pattern(.autoCycle)]
  static let patterns = IdleScreenCreativePattern.allCases.map(Entry.pattern).filter {
    !scenes.contains($0) && !special.contains($0)
  }

  var body: some View {
    GeometryReader { geometry in
      let compact = geometry.size.height < 700 || geometry.size.width < 1050
      let columns = geometry.size.width >= 1250 ? 6 : geometry.size.width >= 1050 ? 5 : 4
      VStack(spacing: 0) {
        HStack(spacing: 12) {
          Text("Screen Savers").font(DesignFont.display())
          Spacer()
          SaverUndoButton()
          Button("Settings", systemImage: "gearshape") { navigation.settings(.general) }
            .buttonStyle(.designSecondary).accessibilityIdentifier("gallery-settings")
        }
        .padding(.leading, 96).padding(.trailing, 24).frame(height: 58)
        DesignHairline()
        ScrollViewReader { reader in
          ScrollView {
            VStack(alignment: .leading, spacing: 22) {
              current(compact: compact)
              section("Scenes", entries: Self.scenes, columns: columns)
              section("Patterns", entries: Self.patterns, columns: columns)
              section("Text & Rotation", entries: Self.special, columns: columns)
            }
            .padding(.horizontal, 26).padding(.vertical, 20)
          }
          .onChange(of: focus) { _, id in
            if let id { reader.scrollTo(id) }
          }
        }
      }
      .background(DesignPalette.surface)
      .onChange(of: workspace.entry) { _, entry in
        if entry == nil { focus = previousTile }
      }
    }
  }

  private func move(_ direction: MoveCommandDirection, from entry: Entry, columns: Int) {
    let rows = [Self.scenes, Self.patterns, Self.special].flatMap { entries in
      stride(from: 0, to: entries.count, by: columns).map {
        Array(entries.dropFirst($0).prefix(columns))
      }
    }
    guard let row = rows.firstIndex(where: { $0.contains(entry) }),
      let col = rows[row].firstIndex(of: entry)
    else { return }
    let next = row + (direction == .up ? -1 : direction == .down ? 1 : 0)
    guard rows.indices.contains(next) else { return }
    let index =
      min(col, rows[next].count - 1) + (direction == .left ? -1 : direction == .right ? 1 : 0)
    if rows[next].indices.contains(index) { focus = rows[next][index].id }
  }

  private func edit(_ entry: Entry) {
    previousTile = entry.id
    navigation.cameraPreviewPaused = true
    workspace.open(entry, active: model.configuration)
  }

  private func current(compact: Bool) -> some View {
    let setup = setupStateOverride ?? SaverSetupState(model: model)
    let ready = setup == .ready
    return VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 18) {
        SaverTile(art: active.artwork, cornerRadius: 8)
          .frame(width: compact ? 132 : 312, height: compact ? 64 : 156)
        VStack(alignment: .leading, spacing: 4) {
          Text(ready ? "Current screen saver" : "Your choice").designEyebrow()
          Text(active.title).font(DesignFont.display(compact ? 28 : 38)).lineLimit(1)
          if !compact, setup == .notSelected || setup == .notRegistered {
            Text("Select IdleScreen in macOS to start it automatically.").font(.callout)
          }
        }
        Spacer()
        Button("Customize") { edit(active) }.buttonStyle(.designSecondary)
        if ready {
          Button("Start Now", systemImage: "play.fill") { model.startScreenSaver() }
            .buttonStyle(.designPrimary)
            .disabled(
              !model.hasFreshSaverStatus || model.isStartingScreenSaver || model.isRegistering
                || !model.isExtensionEmbedded)
        } else {
          if let status = setup.statusText {
            Text(status).font(.callout).foregroundStyle(DesignPalette.ink2)
          }
          if let title = setup.actionTitle {
            Button(title) { setup.perform(in: navigation) }.buttonStyle(.designPrimary)
          }
        }
      }
      if let error = model.saverActionError {
        HStack(spacing: 10) {
          DesignNotice(kind: .attention, text: UserFacingIssue.message(for: error))
          Button("Open Diagnostics") { navigation.settings(.diagnostics) }
            .buttonStyle(.designSecondary)
        }
      }
    }
    .padding(12).padding(.trailing, 6)
    .background(DesignPalette.bg, in: RoundedRectangle(cornerRadius: 14))
  }

  private func section(_ title: String, entries: [Entry], columns: Int) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(DesignFont.display(25)).accessibilityAddTraits(.isHeader)
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: columns), spacing: 20
      ) {
        ForEach(entries) { entry in
          let count = model.configuration.savedLooks.filter { $0.snapshot.saver == entry }.count
          let selected = entry == active
          let draft = workspace.hasDraft(entry)
          Button {
            edit(entry)
          } label: {
            VStack(alignment: .leading, spacing: 8) {
              SaverTile(art: entry.artwork, cornerRadius: 9)
                .aspectRatio(2, contentMode: .fit)
                .overlay {
                  if selected {
                    RoundedRectangle(cornerRadius: 11).stroke(
                      DesignPalette.accentMark, lineWidth: 2
                    ).padding(-3)
                  }
                }
                .overlay(alignment: .topLeading) {
                  if selected {
                    Label("Current", systemImage: "checkmark").font(DesignFont.sans(11, .semibold))
                      .padding(.horizontal, 8).padding(.vertical, 4)
                      .background(DesignPalette.accent, in: Capsule()).foregroundStyle(.white)
                      .padding(7)
                  }
                }
              HStack(spacing: 5) {
                Text(entry.title).font(DesignFont.sans(14, .semibold)).lineLimit(1)
                  .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                if draft { Text("Draft").foregroundStyle(DesignPalette.accentMark) }
                if count > 0 { Label("\(count)", systemImage: "bookmark.fill") }
              }.font(DesignFont.sans(11))
            }.contentShape(Rectangle())
          }
          .buttonStyle(.plain).focusable().focused($focus, equals: entry.id)
          .onMoveCommand { move($0, from: entry, columns: columns) }.id(entry.id)
          .accessibilityLabel(entry.title)
          .accessibilityValue(
            [
              selected ? "Current" : nil, draft ? "Draft" : nil,
              count > 0 ? Self.savedLooksValue(count) : nil,
            ].compactMap { $0 }.joined(separator: ", ")
          )
          .accessibilityAddTraits(selected ? .isSelected : [])
          .accessibilityIdentifier("scene-library-\(entry.id)")
        }
      }.focusSection()
    }
  }
}

struct SaverUndoButton: View {
  @Environment(IdleScreenAppModel.self) private var model
  @Environment(IdleScreenCompanionNavigation.self) private var navigation
  var body: some View {
    Button("Undo", systemImage: "arrow.uturn.backward") { navigation.workspace.undo(in: model) }
      .buttonStyle(.designSecondary).keyboardShortcut("z")
      .disabled(!navigation.workspace.canUndo)
  }
}
