import IdleScreenRenderer
import SwiftUI

/// The app's aquarium screen: pick one of the built-in tank layouts, then add or remove animals.
/// Every change saves the tank the screen saver restores.
struct IdleScreenAquariumWorkspaceView: View {
  @State private var editor = IdleScreenPlantedTankEditor.shared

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
                Button("Remove", role: .destructive) {
                  Task { await editor.removeAnimal(id: animal.id) }
                }
                .disabled(editor.isBusy)
                .help("Takes this animal and any carried brood out of the tank.")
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
