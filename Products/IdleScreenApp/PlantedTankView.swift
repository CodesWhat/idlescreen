import AppKit
import IdleScreenRenderer
import SwiftUI

/// The app's aquarium screen: pick one of the built-in tank layouts, then add or remove animals.
/// Every change saves the tank the screen saver restores.
struct IdleScreenAquariumWorkspaceView: View {
  @Environment(IdleScreenAppModel.self) private var model
  @Environment(IdleScreenCompanionNavigation.self) private var navigation
  @State private var editor = IdleScreenPlantedTankEditor.shared

  @State private var following: String?
  @State private var changingView = false
  @State private var viewError: String?

  private func showInScene(_ id: String) {
    navigation.workspace.updateAquarium {
      $0.shrimpID = id
      $0.view = .macro
    }
    navigation.previewDisplayIdentifier = nil
    navigation.destination = .studio
  }

  private func follow(_ id: String?) {
    guard !changingView else { return }
    changingView = true
    let target = editor.surface
    Task { @MainActor in
      defer { changingView = false }
      do {
        try await target.followShrimp(id: id)
        guard target === editor.surface else { return }
        following = id
        viewError = nil
      } catch {
        if target === editor.surface {
          viewError = IdleScreenPlantedTankEditor.followMessage(for: error)
        }
      }
    }
  }

  /// The animal's name for VoiceOver. Rows that share a name are told apart by their place in the list.
  static func spokenName(at row: Int, in names: [String]) -> String {
    names.filter { $0 == names[row] }.count > 1 ? "\(names[row]), row \(row + 1)" : names[row]
  }

  private var layoutSelection: Binding<String?> {
    Binding(
      get: { editor.snapshot?.layout },
      set: { id in
        guard let id else { return }
        Task { await editor.selectLayout(id: id) }
      })
  }

  private var residents: [IdleScreenAquariumWebSurface.StockAnimal] {
    editor.snapshot?.animals.filter(\.alive) ?? []
  }

  var body: some View {
    GeometryReader { bounds in
      let compact = bounds.size.width < 1100
      VStack(alignment: .leading, spacing: 0) {
        WorkbenchHeader(title: "Manage Tank", summary: "60 × 36 × 36 cm") {
          HStack(spacing: 12) {
            if compact {
              Picker("Layout", selection: layoutSelection) {
                if editor.snapshot?.layout == nil {
                  Text(editor.snapshot == nil ? "Loading…" : "Custom").tag(nil as String?)
                }
                ForEach(editor.snapshot?.layouts ?? []) { layout in
                  Text(layout.name).tag(layout.id as String?)
                }
              }
              .fixedSize()
              .disabled(editor.isBusy || editor.snapshot == nil)
            }
            if following != nil {
              Button("Show whole tank") { follow(nil) }
                .disabled(changingView || editor.isBusy)
            }
          }
        }
        .accessibilityIdentifier("aquarium-title")
        HSplitView {
          if !compact {
            VStack(alignment: .leading, spacing: 10) {
              DesignEyebrow("Layout")
              List(selection: layoutSelection) {
                ForEach(editor.snapshot?.layouts ?? []) { layout in
                  VStack(alignment: .leading, spacing: 2) {
                    Text(layout.name).font(DesignFont.sans(DesignFont.body, .semibold))
                    Text(layout.summary).font(DesignFont.sans(DesignFont.caption)).foregroundStyle(
                      // The selection fill needs the system's own text colour.
                      editor.snapshot?.layout == layout.id
                        ? AnyShapeStyle(.primary) : AnyShapeStyle(DesignPalette.ink2)
                    )
                    .fixedSize(horizontal: false, vertical: true)
                  }
                  .padding(.vertical, 2)
                  .tag(layout.id as String?)
                }
              }
              .disabled(editor.isBusy)
            }
            .padding()
            .frame(minWidth: 200, idealWidth: 220, maxWidth: 246)
            .background(DesignPalette.surface)
          }
          PlantedTankSurface(surface: editor.surface)
            .id(ObjectIdentifier(editor.surface))
            .frame(minWidth: 400, minHeight: 300)
            .overlay {
              if editor.snapshot == nil && editor.errorMessage == nil {
                ZStack {
                  DesignPalette.previewGround
                  ProgressView("Loading tank…").environment(\.colorScheme, .dark)
                }
              }
            }
          Group {
            VStack(alignment: .leading, spacing: 8) {
              PlantedTankStockPicker(editor: editor)
              Divider()
              HStack {
                DesignEyebrow("In the tank")
                Spacer()
                Text("\(residents.count)").font(DesignFont.mono(DesignFont.detail)).foregroundStyle(
                  DesignPalette.ink2)
              }
              List {
                let names = residents.map(editor.animalLabel)
                ForEach(Array(residents.enumerated()), id: \.element.id) { row, animal in
                  let name = Self.spokenName(at: row, in: names)
                  HStack {
                    VStack(alignment: .leading) {
                      Text(editor.animalLabel(animal))
                      Text(animal.kind.capitalized).font(.caption).foregroundStyle(
                        DesignPalette.ink2)
                    }
                    Spacer()
                    if animal.kind == "shrimp" {
                      Button {
                        follow(following == animal.id ? nil : animal.id)
                      } label: {
                        Image(
                          systemName: following == animal.id ? "minus.magnifyingglass" : "scope")
                      }
                      .buttonStyle(.borderless)
                      .accessibilityLabel(
                        following == animal.id ? "Stop following \(name)" : "Follow \(name)"
                      )
                      .help(following == animal.id ? "Show whole tank" : "Follow this shrimp at 5×")
                      .disabled(changingView || editor.isBusy)
                      Button {
                        showInScene(animal.id)
                      } label: {
                        Image(systemName: "viewfinder")
                      }
                      .buttonStyle(.borderless)
                      .accessibilityLabel("Preview Macro on main display, \(name)")
                      .help("Preview this shrimp in Macro without applying the saver")
                    }
                    Menu {
                      Button("Remove from tank", role: .destructive) {
                        Task { await editor.removeAnimal(id: animal.id) }
                      }
                      .help("Takes this animal and any carried brood out of the tank.")
                    } label: {
                      Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Actions for \(name)")
                    .disabled(editor.isBusy || changingView)
                  }
                }
              }
            }
            .padding()
            .frame(minWidth: 246, idealWidth: 270, maxWidth: 296)
            .background(DesignPalette.surface)
          }
        }
        PlantedTankErrorBar(
          editorError: editor.errorMessage, viewError: viewError, canReopen: editor.canReopen,
          savedFileURL: editor.damagedFileURL,
          reopen: { Task { await editor.reloadCheckpoint() } })
      }
    }
    .onChange(of: ObjectIdentifier(editor.surface)) {
      following = nil
      viewError = nil
    }
    .onChange(of: editor.snapshot?.animals) {
      if let following,
        editor.snapshot?.animals.contains(where: { $0.alive && $0.id == following }) != true
      {
        self.following = nil
      }
    }
    .task { await editor.activate() }
    .onDisappear { Task { await editor.deactivate() } }
  }
}

struct PlantedTankErrorBar: View {
  let editorError: String?
  let viewError: String?
  let canReopen: Bool
  /// Set when the saved file can't be read, so the user can go and move it.
  var savedFileURL: URL?
  var reveal: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
  let reopen: () -> Void

  var message: String? { editorError ?? viewError }
  var offersReopen: Bool { editorError != nil }
  var fileToShow: URL? { editorError == nil ? nil : savedFileURL }

  var body: some View {
    if let message {
      HStack {
        Text(message).font(.callout).foregroundStyle(DesignPalette.danger)
        Spacer()
        if let fileToShow {
          Button("Show in Finder") { reveal(fileToShow) }
        }
        if offersReopen {
          Button("Reopen tank", action: reopen)
            .disabled(!canReopen)
            .help("Reloads the saved tank so changes can save again.")
        }
      }
      .padding()
    }
  }
}

private struct PlantedTankStockPicker: View {
  let editor: IdleScreenPlantedTankEditor
  @State private var assetID = "fish/chili"

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      DesignEyebrow("Add an animal")
      Picker("Animal", selection: $assetID) {
        ForEach(editor.snapshot?.stockCatalog ?? []) { asset in
          Text(asset.label).tag(asset.id)
        }
      }
      .labelsHidden().accessibilityLabel("Animal")
      HStack {
        Button {
          Task { await editor.addAnimal(assetID: assetID) }
        } label: {
          Label("Add to tank", systemImage: "plus")
        }
        .buttonStyle(.designPrimary)
        Spacer()
        Button("Undo", systemImage: "arrow.uturn.backward") { Task { await editor.undoAnimals() } }
          .labelStyle(.iconOnly).help("Undo animal change").disabled(!editor.canUndoAnimals)
        Button("Redo", systemImage: "arrow.uturn.forward") { Task { await editor.redoAnimals() } }
          .labelStyle(.iconOnly).help("Redo animal change").disabled(!editor.canRedoAnimals)
      }
    }
    .disabled(editor.isBusy || editor.snapshot == nil)
  }
}

private struct PlantedTankSurface: NSViewRepresentable {
  let surface: IdleScreenAquariumWebSurface
  func makeNSView(context: Context) -> NSView { surface.view }
  func updateNSView(_ view: NSView, context: Context) {}
}
