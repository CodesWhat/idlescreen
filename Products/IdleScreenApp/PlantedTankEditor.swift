import AppKit
import Foundation
import IdleScreenRenderer
import OSLog
import Observation

@MainActor
@Observable
final class IdleScreenPlantedTankEditor {
  typealias Object = IdleScreenAquariumWebSurface.PresetObject
  static let shared = makeWorkspaceEditor()

  /// Builds the editor the app's workspace uses. Tests call this for their own instance
  /// instead of sharing `shared`, which other tests and views also activate.
  static func makeWorkspaceEditor() -> IdleScreenPlantedTankEditor {
    #if IDLESCREEN_APP_COMPILE_GATE
      return IdleScreenPlantedTankEditor()
    #else
      return IdleScreenPlantedTankEditor(
        store: IdleScreenPlantedTankStore(
          fileURL: IdleScreenAquariumProduct.storeDirectory()
            .appendingPathComponent("planted-tank-v1.json")))
    #endif
  }
  private(set) var surface = IdleScreenAquariumWebSurface()
  private(set) var snapshot: IdleScreenAquariumWebSurface.EditorSnapshot?
  private(set) var errorMessage: String? {
    didSet { if errorMessage == nil { damagedFileURL = nil } }
  }
  /// The saved tank file, while the current error says it can't be read. The tank screen offers to show it in Finder.
  private(set) var damagedFileURL: URL?
  private(set) var isBusy = false
  private(set) var savedAt: Date?
  @ObservationIgnored private let store: IdleScreenPlantedTankStore?
  @ObservationIgnored private var storedRevision: String?
  var selectedID: String?
  private(set) var pointerTool = IdleScreenAquariumWebSurface.EditorTool.select
  private(set) var placingAssetID: String?
  private var movingID: String?
  private enum ObjectKind { case preset, placed, equipment }
  private struct LayoutEdit {
    let kind: ObjectKind
    let objects: [Object]
  }
  private var undoStack: [LayoutEdit] = []
  private var redoStack: [LayoutEdit] = []
  @ObservationIgnored private var wantsVisible = false
  @ObservationIgnored private var isActivating = false
  @ObservationIgnored private var isReloading = false
  @ObservationIgnored private let reduceMotion: () -> Bool
  @ObservationIgnored private let observeReduceMotion:
    (@escaping @MainActor () -> Void) -> () -> Void
  @ObservationIgnored private var stopObservingReduceMotion: (() -> Void)?

  init(
    store: IdleScreenPlantedTankStore? = nil,
    reduceMotion: @escaping () -> Bool = {
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    },
    observeReduceMotion: @escaping (@escaping @MainActor () -> Void) -> () -> Void = {
      observeIdleScreenAppReduceMotionChanges($0)
    }
  ) {
    self.store = store
    self.reduceMotion = reduceMotion
    self.observeReduceMotion = observeReduceMotion
    bind(surface)
  }

  nonisolated private static let logger = Logger(
    subsystem: "com.idlescreen.app", category: "PlantedTank")
  nonisolated static let somethingWentWrongMessage =
    "Something went wrong in the tank. Choose Reopen tank."

  /// What the tank screen says about a failure. The store's errors, the tank's own refusals and file errors already say what
  /// happened. Anything else from the surface or its runtime is internal.
  nonisolated static func userMessage(for error: Error) -> String {
    if error is IdleScreenPlantedTankStore.StoreError { return error.localizedDescription }
    if case .rejected(let reason) = error as? IdleScreenAquariumWebSurface.EditorError {
      return reason
    }
    let failure = error as NSError
    if failure.domain == NSPOSIXErrorDomain
      || failure.domain == NSCocoaErrorDomain
        && (NSFileErrorMinimum...NSFileErrorMaximum).contains(failure.code)
    {
      return error.localizedDescription
    }
    return somethingWentWrongMessage
  }

  nonisolated static let followFailedMessage = "Couldn't change the view. Try again."

  /// Following a shrimp or going back to the whole tank only moves the preview camera, so the tank screen offers no Reopen tank for it.
  nonisolated static func followMessage(for error: Error) -> String {
    let message = userMessage(for: error)
    return message == somethingWentWrongMessage ? followFailedMessage : message
  }

  private func report(_ error: Error) {
    // The raw text can name a file, so it stays private in the log.
    Self.logger.error("Tank error: \(String(describing: error), privacy: .private)")
    errorMessage = Self.userMessage(for: error)
    let damaged = (error as? IdleScreenPlantedTankStore.StoreError)?.isDamagedFile == true
    damagedFileURL = damaged ? store?.fileURL : nil
  }

  /// Starts a paused surface animating, or with Reduce Motion on, draws one frame and leaves
  /// it stopped.
  private func startMotion(_ target: IdleScreenAquariumWebSurface) async throws {
    if reduceMotion() {
      if target.state == .running {
        try await target.pause()
      } else {
        try await target.renderStillFrame()
      }
    } else {
      try await target.resume()
    }
  }

  /// Brings the visible surface in line with Reduce Motion: pauses a running scene, or
  /// resumes a held one.
  private func reconcileMotion() async {
    guard wantsVisible else { return }
    let target = surface
    let still = reduceMotion()
    do {
      if still, target.state == .running {
        try await target.pause()
      } else if !still, target.state == .paused {
        try await target.resume()
      }
    } catch {
      report(error)
    }
  }

  private func reduceMotionChanged() {
    // A load or tank swap reads the setting itself and reconciles when it finishes.
    guard wantsVisible, !isActivating, !isReloading else { return }
    Task { [weak self] in
      // A swap may have started between the notification and this hop.
      guard let self, self.wantsVisible, !self.isActivating, !self.isReloading else { return }
      await self.reconcileMotion()
    }
  }

  private func bind(_ source: IdleScreenAquariumWebSurface) {
    source.onStockChange = { [weak self, weak source] update in
      guard let self, let source, self.surface === source, let snapshot = self.snapshot else {
        return
      }
      self.snapshot = snapshot.updatingStock(update)
    }
    source.onEditorPick = { [weak self, weak source] pick in
      Task { [weak self, weak source] in
        guard let self, let source, self.surface === source else { return }
        await self.handlePick(pick)
      }
    }
  }

  private var isEquipmentSelected: Bool {
    snapshot?.equipmentObjects.contains(where: { $0.id == selectedID }) == true
  }
  var canRemoveSelected: Bool { selectedObject != nil && !isEquipmentSelected }
  var canRotateSelected: Bool { !isEquipmentSelected }
  var canChangeDepthSelected: Bool {
    !["equipment/heater", "equipment/thermometer"].contains(selectedID ?? "")
  }

  var canMoveSelected: Bool {
    allObjects.contains(where: { $0.id == selectedID })
  }

  func beginPlacing(assetID: String) async {
    guard snapshot?.catalog.contains(where: { $0.id == assetID }) == true else { return }
    if await chooseTool(.place, assetID: assetID) { selectedID = nil }
  }

  func beginMoving() async {
    guard canMoveSelected, let selectedID else { return }
    _ = await chooseTool(.move, selectedID: selectedID)
  }

  func cancelPointerTool() async {
    _ = await chooseTool(.select, selectedID: canMoveSelected ? selectedID : nil)
  }

  func syncSelection() async {
    guard pointerTool == .select else { return }
    _ = await chooseTool(
      .select, selectedID: canMoveSelected ? selectedID : nil, clearsError: false)
  }

  private func chooseTool(
    _ tool: IdleScreenAquariumWebSurface.EditorTool,
    selectedID: String? = nil, assetID: String? = nil, clearsError: Bool = true
  ) async -> Bool {
    guard !isBusy, !isReloading, snapshot != nil else { return false }
    isBusy = true
    defer { isBusy = false }
    do {
      snapshot = try await surface.setEditorTool(tool, selectedID: selectedID, assetID: assetID)
      pointerTool = tool
      placingAssetID = assetID
      movingID = tool == .move ? selectedID : nil
      if clearsError { errorMessage = nil }
      return true
    } catch {
      report(error)
      return false
    }
  }

  func handlePick(_ pick: IdleScreenAquariumWebSurface.EditorPick) async {
    guard wantsVisible, !isBusy, !isReloading, pick.revision == snapshot?.revision,
      pick.tool == pointerTool, pick.toolGeneration == surface.toolGeneration
    else { return }
    switch pick.tool {
    case .select:
      guard pick.positionCm == nil else { return }
      selectedID = allObjects.first { $0.id == pick.id }?.id
      await syncSelection()
    case .place:
      guard let assetID = placingAssetID, let position = pick.positionCm else { return }
      await add(assetID: assetID, positionCm: position)
    case .move:
      guard let movingID, pick.id == movingID, let position = pick.positionCm,
        var object = allObjects.first(where: { $0.id == movingID })
      else { return }
      object.positionCm = position
      await update(object)
    }
  }

  var canSave: Bool { store != nil && snapshot != nil && !isBusy }
  var canReopen: Bool { store != nil && !isBusy && !isActivating }

  var canUndo: Bool { !isBusy && !undoStack.isEmpty }
  var canRedo: Bool { !isBusy && !redoStack.isEmpty }
  var selectedObject: Object? {
    allObjects.first { $0.id == selectedID }
  }
  var allObjects: [Object] {
    (snapshot?.objects ?? []) + (snapshot?.placedObjects ?? []) + (snapshot?.equipmentObjects ?? [])
  }

  private func objects(_ kind: ObjectKind) -> [Object] {
    switch kind {
    case .preset: snapshot?.objects ?? []
    case .placed: snapshot?.placedObjects ?? []
    case .equipment: snapshot?.equipmentObjects ?? []
    }
  }

  func activate() async {
    guard !Task.isCancelled else { return }
    wantsVisible = true
    guard !isReloading else { return }
    guard !isActivating else { return }
    isActivating = true
    defer { isActivating = false }
    do {
      if surface.state == .unloaded {
        guard let url = IdleScreenAquariumRuntime.sceneURL else {
          throw IdleScreenAquariumWebSurface.SurfaceError.invalidLocalResource
        }
        try await surface.load(sceneURL: url)
        if let saved = try await store?.read() {
          if let data = saved.data { _ = try await surface.restoreTank(from: data) }
          storedRevision = saved.revision
        }
        snapshot = try await surface.beginEditing()
      }
      // A damaged file left nothing to edit. Keep saying so instead of replacing it with a generic error.
      if snapshot == nil, damagedFileURL != nil { return }
      guard snapshot != nil else { throw IdleScreenAquariumWebSurface.SurfaceError.invalidState }
      guard wantsVisible else { return }
      try await startMotion(surface)
      if stopObservingReduceMotion == nil {
        stopObservingReduceMotion = observeReduceMotion { [weak self] in
          self?.reduceMotionChanged()
        }
      }
      // The setting may have changed while the load was awaiting, before the observer existed.
      await reconcileMotion()
    } catch {
      report(error)
    }
  }

  func deactivate() async {
    wantsVisible = false
    stopObservingReduceMotion?()
    stopObservingReduceMotion = nil
    if pointerTool != .select { await cancelPointerTool() }
    do {
      if surface.state == .running { try await surface.pause() }
      // A follow crop belongs to the visible editor, never to its saved checkpoint.
      if snapshot != nil, !wantsVisible { try? await surface.followShrimp(id: nil) }
      await save()
    } catch {
      report(error)
    }
  }

  func add(assetID: String, positionCm: IdleScreenAquariumWebSurface.PositionCm) async {
    guard !isBusy, let snapshot, snapshot.catalog.contains(where: { $0.id == assetID }) else {
      return
    }
    let object = Object(
      id: "placed-" + UUID().uuidString, assetId: assetID,
      positionCm: positionCm, rotationY: 0)
    if await edit(snapshot.placedObjects + [object], kind: .placed) {
      selectedID = object.id
      await syncSelection()
    }
  }

  func update(_ object: Object) async {
    guard allObjects.contains(where: { $0.id == object.id }) else { return }
    let kind: ObjectKind =
      snapshot?.equipmentObjects.contains(where: { $0.id == object.id }) == true
      ? .equipment
      : snapshot?.placedObjects.contains(where: { $0.id == object.id }) == true ? .placed : .preset
    _ = await edit(objects(kind).map { $0.id == object.id ? object : $0 }, kind: kind)
  }

  func removeSelected() async {
    guard canRemoveSelected, let selectedID, allObjects.contains(where: { $0.id == selectedID })
    else { return }
    let kind: ObjectKind =
      snapshot?.placedObjects.contains(where: { $0.id == selectedID }) == true ? .placed : .preset
    _ = await edit(objects(kind).filter { $0.id != selectedID }, kind: kind)
  }

  private func edit(_ proposed: [Object], kind: ObjectKind) async -> Bool {
    guard !isBusy, snapshot != nil else { return false }
    let previous = objects(kind)
    guard proposed != previous else { return false }
    if await apply(LayoutEdit(kind: kind, objects: proposed)) {
      undoStack.append(LayoutEdit(kind: kind, objects: previous))
      if undoStack.count > 100 { undoStack.removeFirst() }
      redoStack.removeAll()
      return true
    }
    return false
  }

  func undo() async {
    guard canUndo, let edit = undoStack.last else { return }
    let current = LayoutEdit(kind: edit.kind, objects: objects(edit.kind))
    if await apply(edit) {
      undoStack.removeLast()
      redoStack.append(current)
    }
  }

  func redo() async {
    guard canRedo, let edit = redoStack.last else { return }
    let current = LayoutEdit(kind: edit.kind, objects: objects(edit.kind))
    if await apply(edit) {
      redoStack.removeLast()
      undoStack.append(current)
    }
  }

  var selectedAnimal: IdleScreenAquariumWebSurface.StockAnimal? {
    snapshot?.animals.first { $0.id == selectedID }
  }

  func animalLabel(_ animal: IdleScreenAquariumWebSurface.StockAnimal) -> String {
    let variant = animal.species == "otocinclus" ? animal.species : animal.variant ?? animal.species
    return snapshot?.stockCatalog.first { $0.id == animal.kind + "/" + variant }?.label
      ?? variant.replacingOccurrences(of: "-", with: " ").capitalized
  }

  private enum ReplacementEdit {
    case remove(String)
    case add(assetID: String, id: String)
    case restore(archive: Data, id: String)
    case settings(IdleScreenAquariumWebSurface.TankSettings)
    case layout(String)
  }
  private var animalUndoStack: [ReplacementEdit] = []
  private var animalRedoStack: [ReplacementEdit] = []
  var canUndoAnimals: Bool { !isBusy && !animalUndoStack.isEmpty }
  var canRedoAnimals: Bool { !isBusy && !animalRedoStack.isEmpty }

  func applySettings(_ settings: IdleScreenAquariumWebSurface.TankSettings) async {
    guard settings != snapshot?.settings else { return }
    _ = await replaceTank(.settings(settings))
  }

  /// Rebuilds the tank in a built-in layout and saves it. The animals already in the tank stay.
  func selectLayout(id: String) async {
    guard let snapshot, snapshot.layout != id, snapshot.layouts.contains(where: { $0.id == id })
    else { return }
    _ = await replaceTank(.layout(id))
  }

  func addAnimal(assetID: String) async {
    guard snapshot?.stockCatalog.contains(where: { $0.id == assetID }) == true else { return }
    await recordAnimalEdit(.add(assetID: assetID, id: "stock-" + UUID().uuidString.lowercased()))
  }

  func removeAnimal(id: String) async {
    guard snapshot?.animals.contains(where: { $0.id == id && $0.alive }) == true else { return }
    await recordAnimalEdit(.remove(id))
  }

  private func recordAnimalEdit(_ edit: ReplacementEdit) async {
    guard let inverse = await replaceTank(edit) else { return }
    animalUndoStack.append(inverse)
    if animalUndoStack.count > 100 { animalUndoStack.removeFirst() }
    animalRedoStack.removeAll()
  }

  func undoAnimals() async {
    guard canUndoAnimals, let edit = animalUndoStack.last else { return }
    if let inverse = await replaceTank(edit) {
      animalUndoStack.removeLast()
      animalRedoStack.append(inverse)
    }
  }

  func redoAnimals() async {
    guard canRedoAnimals, let edit = animalRedoStack.last else { return }
    if let inverse = await replaceTank(edit) {
      animalRedoStack.removeLast()
      animalUndoStack.append(inverse)
    }
  }

  private func replaceTank(_ edit: ReplacementEdit) async -> ReplacementEdit? {
    guard !isBusy, !isReloading, snapshot != nil else { return nil }
    isBusy = true
    isReloading = true
    defer {
      isBusy = false
      isReloading = false
    }
    let previous = surface
    let candidate = IdleScreenAquariumWebSurface()
    bind(candidate)
    var committed = false
    var inverse: ReplacementEdit?
    do {
      if previous.state == .running { try await previous.pause() }
      var data: Data
      switch edit {
      case .layout:
        data = try await previous.exportTank(id: "planted-tank", name: "Planted tank")
      case .settings(let settings):
        data = try await previous.prepareSettings(
          settings, id: "planted-tank", name: "Planted tank")
      case .remove(let id):
        let removal = try await previous.prepareStockRemovalHistory(
          animalID: id, id: "planted-tank", name: "Planted tank")
        data = removal.checkpoint
        inverse = .restore(archive: removal.archive, id: id)
      case .add:
        data = try await previous.exportTank(id: "planted-tank", name: "Planted tank")
      case .restore(let archive, _):
        data = try await previous.prepareStockRestoration(
          archive: archive, id: "planted-tank", name: "Planted tank")
      }
      guard let url = IdleScreenAquariumRuntime.sceneURL else {
        throw IdleScreenAquariumWebSurface.SurfaceError.invalidLocalResource
      }
      try await candidate.load(sceneURL: url)
      _ = try await candidate.restoreTank(from: data)
      var restored = try await candidate.beginEditing()
      var returnedID: String?
      switch edit {
      case .layout(let id):
        restored = try await candidate.loadLayout(id: id)
        data = try await candidate.exportTank(id: "planted-tank", name: "Planted tank")
        inverse = snapshot?.layout.map { .layout($0) }
      case .add(let assetID, let id):
        restored = try await candidate.stageStockAddition(assetID: assetID, id: id)
        data = try await candidate.exportTank(id: "planted-tank", name: "Planted tank")
        returnedID = id
        inverse = .remove(id)
      case .restore(_, let id):
        restored = try await candidate.reconcileStockPose(id: id)
        data = try await candidate.exportTank(id: "planted-tank", name: "Planted tank")
        returnedID = id
        inverse = .remove(id)
      case .settings: returnedID = selectedID
      case .remove: break
      }
      if let store {
        storedRevision = try await store.write(data, expectedRevision: storedRevision)
        savedAt = Date()
      }
      surface = candidate
      snapshot = restored
      selectedID = returnedID
      pointerTool = .select
      placingAssetID = nil
      movingID = nil
      errorMessage = nil
      committed = true
      try? await previous.shutdown()
      if wantsVisible { try await startMotion(candidate) }
      await reconcileMotion()
      return inverse
    } catch {
      if !committed {
        try? await candidate.shutdown()
        if wantsVisible && previous.state == .paused { try? await startMotion(previous) }
      }
      report(error)
      return committed ? inverse : nil
    }
  }

  func reloadCheckpoint() async {
    guard canReopen, let store else { return }
    isBusy = true
    isReloading = true
    defer {
      isBusy = false
      isReloading = false
    }
    let previous = surface
    let wasRunning = previous.state == .running
    let candidate = IdleScreenAquariumWebSurface()
    bind(candidate)
    do {
      if wasRunning { try await previous.pause() }
      let saved = try await store.read()
      guard let url = IdleScreenAquariumRuntime.sceneURL else {
        throw IdleScreenAquariumWebSurface.SurfaceError.invalidLocalResource
      }
      try await candidate.load(sceneURL: url)
      if let data = saved.data { _ = try await candidate.restoreTank(from: data) }
      let restored = try await candidate.beginEditing()
      if wantsVisible { try await startMotion(candidate) }
      surface = candidate
      snapshot = restored
      storedRevision = saved.revision
      selectedID = nil
      pointerTool = .select
      placingAssetID = nil
      movingID = nil
      undoStack.removeAll()
      redoStack.removeAll()
      animalUndoStack.removeAll()
      animalRedoStack.removeAll()
      savedAt = nil
      errorMessage = nil
      try? await previous.shutdown()
      await reconcileMotion()
    } catch {
      try? await candidate.shutdown()
      if wantsVisible && previous.state == .paused { try? await startMotion(previous) }
      report(error)
    }
  }

  func save() async {
    guard canSave else { return }
    isBusy = true
    defer { isBusy = false }
    do {
      try await persist()
      errorMessage = nil
    } catch {
      report(error)
    }
  }

  private func persist() async throws {
    guard let store else { return }
    let data = try await surface.exportTank(id: "planted-tank", name: "Planted tank")
    storedRevision = try await store.write(data, expectedRevision: storedRevision)
    savedAt = Date()
  }

  private func apply(_ edit: LayoutEdit) async -> Bool {
    guard !isBusy, let snapshot else { return false }
    isBusy = true
    defer { isBusy = false }
    do {
      switch edit.kind {
      case .preset:
        self.snapshot = try await surface.applyPresetObjects(
          expectedRevision: snapshot.revision, objects: edit.objects)
      case .placed:
        self.snapshot = try await surface.applyPlacedObjects(
          expectedRevision: snapshot.revision, objects: edit.objects)
      case .equipment:
        self.snapshot = try await surface.applyEquipmentObjects(
          expectedRevision: snapshot.revision, objects: edit.objects)
      }
      if !allObjects.contains(where: { $0.id == selectedID }) { selectedID = nil }
      pointerTool = .select
      placingAssetID = nil
      movingID = nil
      errorMessage = nil
      do {
        _ = try await surface.setEditorTool(.select, selectedID: canMoveSelected ? selectedID : nil)
        try await persist()
      } catch { report(error) }
      return true
    } catch {
      report(error)
      self.snapshot = (try? await surface.editorSnapshot()) ?? snapshot
      return false
    }
  }
}
