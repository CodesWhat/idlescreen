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
    model.showShrimpPortrait(id)
    navigation.previewDisplayIdentifier = nil
    navigation.showsSavedLooks = false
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
        if target === editor.surface { viewError = error.localizedDescription }
      }
    }
  }

  private var layoutSelection: Binding<String?> {
    Binding(
      get: { editor.snapshot?.layout },
      set: { id in
        guard let id else { return }
        Task { await editor.selectLayout(id: id) }
      })
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        VStack(alignment: .leading) {
          Text("Aquarium").font(.title2.bold())
            .accessibilityIdentifier("aquarium-title")
          Text("60 × 36 × 36 cm · Changes save automatically and show in the screen saver")
            .font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        if let viewError {
          Text(viewError).font(.caption).foregroundStyle(.secondary)
        }
        if following != nil {
          Button("Show whole tank") { follow(nil) }
            .disabled(changingView || editor.isBusy)
        }
      }
      .padding()
      HSplitView {
        VStack(alignment: .leading, spacing: 8) {
          Text("Layout").font(.headline)
          List(selection: layoutSelection) {
            ForEach(editor.snapshot?.layouts ?? []) { layout in
              VStack(alignment: .leading, spacing: 2) {
                Text(layout.name)
                Text(layout.summary).font(.caption).foregroundStyle(.secondary)
              }
              .padding(.vertical, 2)
              .tag(layout.id as String?)
            }
          }
          .disabled(editor.isBusy)
        }
        .padding()
        .frame(minWidth: 200, idealWidth: 240, maxWidth: 300)
        PlantedTankSurface(surface: editor.surface)
          .id(ObjectIdentifier(editor.surface))
          .frame(minWidth: 320, minHeight: 300)
        VStack(alignment: .leading, spacing: 8) {
          PlantedTankStockPicker(editor: editor)
          Divider()
          Text("In the tank").font(.headline)
          List {
            ForEach(editor.snapshot?.animals.filter(\.alive) ?? []) { animal in
              HStack {
                VStack(alignment: .leading) {
                  Text(editor.animalLabel(animal))
                  Text(animal.kind.capitalized).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if animal.kind == "shrimp" {
                  Button {
                    follow(following == animal.id ? nil : animal.id)
                  } label: {
                    Image(systemName: following == animal.id ? "minus.magnifyingglass" : "scope")
                  }
                  .buttonStyle(.borderless)
                  .accessibilityLabel(following == animal.id ? "Show whole tank" : "Follow shrimp")
                  .help(following == animal.id ? "Show whole tank" : "Follow this shrimp at 5×")
                  .disabled(changingView || editor.isBusy)
                }
                Menu {
                  if animal.kind == "shrimp" {
                    Button("Show Macro on main display", systemImage: "viewfinder") {
                      showInScene(animal.id)
                    }
                    Divider()
                  }
                  Button("Remove from tank", role: .destructive) {
                    Task { await editor.removeAnimal(id: animal.id) }
                  }
                  .help("Takes this animal and any carried brood out of the tank.")
                } label: {
                  Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Actions for \(editor.animalLabel(animal))")
                .disabled(editor.isBusy || changingView)
              }
            }
          }
        }
        .padding()
        .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)
      }
      if let error = editor.errorMessage {
        HStack {
          Text(error).font(.callout).foregroundStyle(.red)
          Spacer()
          Button("Reopen tank") { Task { await editor.reloadCheckpoint() } }
            .disabled(!editor.canReopen)
            .help("Reloads the saved tank so changes can save again.")
        }
        .padding()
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

private struct PlantedTankStockPicker: View {
  let editor: IdleScreenPlantedTankEditor
  @State private var assetID = "fish/chili"

  var body: some View {
    VStack(alignment: .leading) {
      Text("Add an animal").font(.headline)
      Picker("Animal", selection: $assetID) {
        ForEach(editor.snapshot?.stockCatalog ?? []) { asset in
          Text(asset.label).tag(asset.id)
        }
      }
      Button("Add to tank") { Task { await editor.addAnimal(assetID: assetID) } }
      HStack {
        Button("Undo") { Task { await editor.undoAnimals() } }.disabled(!editor.canUndoAnimals)
        Button("Redo") { Task { await editor.redoAnimals() } }.disabled(!editor.canRedoAnimals)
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
