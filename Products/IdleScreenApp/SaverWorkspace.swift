import Foundation
import IdleScreenCore
import Observation

extension IdleScreenConfiguration {
  var saver: IdleScreenSceneLibraryEntry {
    IdleScreenSceneLibrary.selection(source: source, pattern: creative.pattern)
  }
}

extension IdleScreenLookSnapshot {
  var saver: IdleScreenSceneLibraryEntry {
    IdleScreenSceneLibrary.selection(source: source, pattern: creative.pattern)
  }
}

/// Only the applied configuration owns the revision, displays, agent preferences and look library.
struct SaverVisual: Codable, Equatable {
  let look: IdleScreenLookSnapshot
  let camera: IdleScreenCameraConfiguration

  init(_ configuration: IdleScreenConfiguration) {
    look = .init(
      source: configuration.source, appearance: configuration.appearance,
      creative: configuration.creative, materials: configuration.materials)
    camera = configuration.camera
  }

  func merging(into current: IdleScreenConfiguration) -> IdleScreenConfiguration {
    var result = current
    result.source = look.source
    result.creative = look.creative
    result.appearance = look.appearance
    result.materials = look.materials
    result.camera = camera
    return result
  }
}

@MainActor
@Observable
final class SaverWorkspace: SaverEditing {
  private struct Library: Codable {
    var drafts: [String: SaverVisual] = [:]
    var applied: [String: SaverVisual] = [:]
  }

  private struct PendingCommit: Codable {
    let revision: UInt64
    let visual: SaverVisual
    let library: Library
  }

  private struct Change {
    let before: Library
    let entry: IdleScreenSceneLibraryEntry
    let active: SaverVisual?
  }

  private static let key = "studio.saverLibrary.v1"
  private static let pendingKey = key + ".pending"
  private let preferences: UserDefaults?
  private var library: Library
  private var history: [Change] = []
  private(set) var entry: IdleScreenSceneLibraryEntry?
  private var baseline = SaverVisual(.default)
  var configuration = IdleScreenConfiguration.default
  var canUndo: Bool { !history.isEmpty }
  var error: String?

  init(preferences: UserDefaults? = nil) {
    self.preferences = preferences
    library =
      preferences?.data(forKey: Self.key).flatMap {
        try? JSONDecoder().decode(Library.self, from: $0)
      } ?? Library()
  }

  func hasDraft(_ target: IdleScreenSceneLibraryEntry) -> Bool {
    library.drafts[target.id]?.look.saver == target
  }

  func recoverPendingCommit(active: IdleScreenConfiguration) {
    if let data = preferences?.data(forKey: Self.pendingKey) {
      if let pending = try? JSONDecoder().decode(PendingCommit.self, from: data),
        active.revision == pending.revision, SaverVisual(active) == pending.visual
      {
        library = pending.library
        persist()
      }
      preferences?.removeObject(forKey: Self.pendingKey)
    }
  }

  func open(_ target: IdleScreenSceneLibraryEntry, active: IdleScreenConfiguration) {
    recoverPendingCommit(active: active)
    entry = target
    var seed = active
    if target != active.saver {
      if let previous = library.applied[target.id], previous.look.saver == target {
        seed = previous.merging(into: active)
      } else {
        switch target {
        case .camera: seed.source = .camera
        case .pattern(let pattern):
          seed.source = .generative
          seed.creative.pattern = pattern
        }
      }
    }
    if target != .camera { seed.camera = active.camera }
    baseline = SaverVisual(IdleScreenAppModel.normalizingActivePalette(in: seed))
    let saved = hasDraft(target) ? library.drafts[target.id] : nil
    configuration = (saved ?? baseline).merging(into: active)
    if target != .camera { configuration.camera = active.camera }
    error = nil
  }

  func requiresCameraApply(_ active: IdleScreenConfiguration) -> Bool {
    entry == .camera
      && (configuration.camera.selection != active.camera.selection
        || configuration.camera.preferredDeviceIdentifier != active.camera.preferredDeviceIdentifier)
  }

  func close() { entry = nil }

  private func remember(_ entry: IdleScreenSceneLibraryEntry, active: SaverVisual? = nil) {
    history.append(Change(before: library, entry: entry, active: active))
    if history.count > 80 { history.removeFirst() }
  }

  private func persist() {
    guard let preferences else { return }
    do { preferences.set(try JSONEncoder().encode(library), forKey: Self.key) } catch {
      self.error = "This draft could not be saved on this Mac."
    }
  }

  func finishVisualEdit() {
    guard let entry, entry == configuration.saver else { return }
    let next = SaverVisual(configuration)
    guard next != (library.drafts[entry.id] ?? baseline) else { return }
    remember(entry)
    library.drafts[entry.id] = next == baseline ? nil : next
    persist()
  }

  func discard() {
    guard let entry, hasDraft(entry) else { return }
    remember(entry)
    library.drafts[entry.id] = nil
    configuration = baseline.merging(into: configuration)
    persist()
  }

  func load(_ look: IdleScreenSavedLook) {
    guard entry == look.snapshot.saver else { return }
    configuration.appearance = look.snapshot.appearance
    configuration.creative = look.snapshot.creative
    configuration.materials = look.snapshot.materials
    configuration = IdleScreenAppModel.normalizingActivePalette(in: configuration)
    finishVisualEdit()
  }

  private func commit(_ visual: SaverVisual, library next: Library, to model: IdleScreenAppModel)
    -> Bool
  {
    if let preferences {
      let pending = PendingCommit(
        revision: model.configuration.revision &+ 1, visual: visual, library: next)
      guard let data = try? JSONEncoder().encode(pending) else { return false }
      preferences.set(data, forKey: Self.pendingKey)
    }
    guard model.applyVisual(visual) else {
      preferences?.removeObject(forKey: Self.pendingKey)
      return false
    }
    return true
  }

  func apply(to model: IdleScreenAppModel) {
    guard let entry, entry == configuration.saver else { return }
    let current = model.configuration
    guard current.saver != entry || hasDraft(entry) else { return }
    if entry != .camera { configuration.camera = current.camera }
    let next = SaverVisual(configuration)
    var updated = library
    updated.applied[current.saver.id] = SaverVisual(current)
    updated.applied[entry.id] = next
    updated.drafts[entry.id] = nil
    guard commit(next, library: updated, to: model) else {
      error = "Couldn’t apply this saver. Check Settings → Diagnostics."
      return
    }
    remember(entry, active: SaverVisual(current))
    library = updated
    baseline = next
    error = nil
    persist()
    preferences?.removeObject(forKey: Self.pendingKey)
  }

  func undo(in model: IdleScreenAppModel) {
    guard let change = history.last else { return }
    if let previous = change.active, !commit(previous, library: change.before, to: model) {
      error = "Couldn’t undo this change. Check Settings → Diagnostics."
      return
    }
    history.removeLast()
    library = change.before
    persist()
    preferences?.removeObject(forKey: Self.pendingKey)
    if entry != nil || change.active == nil { open(change.entry, active: model.configuration) }
  }
}
