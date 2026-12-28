import AppKit
import Foundation
import IdleScreenRenderer
import SwiftUI
import Testing
import WebKit

@Suite("Planted tank editor", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct PlantedTankEditorTests {
  /// A full settings change used to be one test with five loads. Each case below keeps to the
  /// loads it needs: the settings swap, the reopened checkpoint, and the animal history.
  private static func changedSettings(
    from settings: IdleScreenAquariumWebSurface.TankSettings
  ) -> IdleScreenAquariumWebSurface.TankSettings {
    var settings = settings
    settings.light.preset = "warm"
    settings.light.count = 1
    settings.light.output = 0.6
    settings.light.spread = "focused"
    settings.room.mode = "off"
    settings.room.manualLevel = 0
    settings.room.finish = "concrete"
    settings.surface = "lively"
    settings.pump = 1.2
    settings.rasterHeight = 1080
    return settings
  }

  @Test func tankSettingsReplaceTheSurfaceWithoutResettingTheEcosystemOrHistory() async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      await editor.addAnimal(assetID: "shrimp/blue-dream")
      await editor.deactivate()
      _ = try await editor.surface.view.evaluateJavaScript(
        "aquariumStudy.feed(); aquariumStudy.previewLifeEvent('molt'); aquariumStudy.previewLifeEvent('death'); true"
      )
      let stateQuery =
        "(()=>{const s=aquariumStudy.exportTank({id:'planted-tank',name:'Planted tank'});return JSON.stringify({domain:s.tank.document.checkpoint.data,runtime:s.runtime});})()"
      let before = try await editor.surface.view.evaluateJavaScript(stateQuery) as? String
      let previous = editor.surface
      let settings = Self.changedSettings(from: try #require(editor.snapshot).settings)
      await editor.applySettings(settings)
      #expect(editor.errorMessage == nil)
      #expect(editor.snapshot?.settings == settings)
      #expect(editor.surface !== previous && previous.state == .stopped)
      #expect(editor.surface.state == .paused && editor.canUndoAnimals)
      #expect(try await editor.surface.view.evaluateJavaScript(stateQuery) as? String == before)
    }
  }

  @Test func savedTankSettingsAreRestoredByAReopenedEditor() async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      let settings = Self.changedSettings(from: try #require(editor.snapshot).settings)
      await editor.applySettings(settings)
      #expect(editor.errorMessage == nil)
      #expect(editor.snapshot?.settings == settings)
      // No deactivate() here: it saves, which would mask a settings change that never wrote the
      // checkpoint. The reopened editor reads what applySettings itself persisted.
      let reopened = harness.makeEditor()
      try await reopened.activateSkippingOnWebGLLoss()
      #expect(reopened.errorMessage == nil && reopened.snapshot?.settings == settings)
    }
  }

  // This case takes four loads (open, add, settings, undo) because the animal history it checks
  // only exists after a stock edit.
  @Test func undoingAnAnimalAfterASettingsChangeKeepsTheNewSettings() async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      let originalIDs = try #require(editor.snapshot).animals.map(\.id)
      await editor.addAnimal(assetID: "shrimp/blue-dream")
      let settings = Self.changedSettings(from: try #require(editor.snapshot).settings)
      await editor.applySettings(settings)
      #expect(editor.snapshot?.settings == settings && editor.canUndoAnimals)
      await editor.undoAnimals()
      #expect(editor.errorMessage == nil && editor.snapshot?.settings == settings)
      #expect(editor.snapshot?.animals.map(\.id) == originalIDs)
    }
  }

  @MainActor
  private final class MotionBox {
    var enabled = false
    var handler: (@MainActor () -> Void)?
    var observerCount = 0
    var stopCount = 0
  }

  private func fireMotion(_ handler: (@MainActor () -> Void)?) throws {
    let handler = try #require(handler)
    handler()
  }

  private func isAnimating(_ editor: IdleScreenPlantedTankEditor) async throws -> Bool {
    let value = try await editor.surface.view.evaluateJavaScript("aquariumStudy.state.motion")
    return try #require(value as? Bool)
  }

  @Test func reduceMotionHoldsOneStillFrameFollowsTheSettingAndStaysStillAfterAnEdit() async throws
  {
    let motion = MotionBox()
    motion.enabled = true
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { motion.enabled },
      observeReduceMotion: { handler in
        motion.handler = handler
        motion.observerCount += 1
        return {
          motion.handler = nil
          motion.stopCount += 1
        }
      })
    try await editor.activateSkippingOnWebGLLoss()
    #expect(editor.errorMessage == nil && motion.observerCount == 1)
    #expect(editor.surface.state == .paused)
    #expect(try await isAnimating(editor) == false)

    motion.enabled = false
    try fireMotion(motion.handler)
    for _ in 0..<500 where editor.surface.state != .running { await Task.yield() }
    #expect(editor.surface.state == .running)
    #expect(try await isAnimating(editor) == true)

    motion.enabled = true
    try fireMotion(motion.handler)
    for _ in 0..<500 where editor.surface.state != .paused { await Task.yield() }
    #expect(editor.surface.state == .paused)
    #expect(try await isAnimating(editor) == false)

    // A tank swap loads a fresh surface, which has to start still too.
    let previous = editor.surface
    await editor.addAnimal(assetID: "fish/guppy-blue")
    #expect(editor.errorMessage == nil && editor.surface !== previous)
    #expect(editor.surface.state == .paused)
    #expect(try await isAnimating(editor) == false)

    await editor.deactivate()
    #expect(motion.stopCount == 1 && motion.handler == nil)
    try await editor.surface.shutdown()
  }

  // Each layout or stock edit loads a fresh WebGL surface, so the checkpoint tests below stay at
  // three loads or fewer to fit the suite's one-minute limit on a congested hosted runner.
  @Test(arguments: ["dutch-garden", "iwagumi"])
  func aLayoutChangeSavesACheckpointAReopenedEditorRestores(layout: String) async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      #expect(editor.snapshot?.layout == "driftwood-stone")
      let before = try #require(editor.snapshot).animals.count
      await editor.selectLayout(id: layout)
      #expect(editor.errorMessage == nil)
      #expect(editor.snapshot?.layout == layout)
      #expect(editor.snapshot?.animals.count == before)
      #expect(try await harness.savedLayout() == layout)
      await editor.deactivate()
      let reopened = harness.makeEditor()
      try await reopened.activateSkippingOnWebGLLoss()
      #expect(reopened.errorMessage == nil)
      #expect(reopened.snapshot?.layout == layout)
    }
  }

  @Test func anAddedAnimalIsSavedWithoutResettingTheChosenLayout() async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      let before = try #require(editor.snapshot).animals.count
      await editor.selectLayout(id: "dutch-garden")
      #expect(editor.errorMessage == nil)
      await editor.addAnimal(assetID: "fish/guppy-blue")
      #expect(editor.errorMessage == nil)
      #expect(editor.snapshot?.animals.count == before + 1)
      let added = try #require(editor.selectedID)
      #expect(try await harness.savedLayout() == "dutch-garden")
      #expect(try await harness.savedCheckpointContains(added) == true)
    }
  }

  @Test func aRemovedAnimalIsGoneFromTheSavedCheckpoint() async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      await editor.addAnimal(assetID: "fish/guppy-blue")
      #expect(editor.errorMessage == nil)
      let added = try #require(editor.selectedID)
      #expect(try await harness.savedCheckpointContains(added) == true)
      await editor.removeAnimal(id: added)
      #expect(editor.errorMessage == nil)
      #expect(editor.snapshot?.animals.contains { $0.id == added } == false)
      #expect(try await harness.savedCheckpointContains(added) == false)
    }
  }

  @Test func invalidAndStaleSettingsKeepTheCurrentTankAndSavedCheckpoint() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
    let editor = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    await editor.deactivate()
    let previous = editor.surface
    let saved = try await store.read()
    var settings = try #require(editor.snapshot).settings
    settings.light.output = 99
    await editor.applySettings(settings)
    #expect(editor.errorMessage != nil && editor.surface === previous)
    #expect(try await store.read().data == saved.data)
    settings.light.output = 0.5
    let external = try await previous.exportTank(id: "planted-tank", name: "External edit")
    _ = try await store.write(external, expectedRevision: saved.revision)
    await editor.applySettings(settings)
    #expect(editor.errorMessage != nil && editor.surface === previous)
    #expect(previous.state == .paused)
    #expect(try await store.read().data == external)
    try await previous.shutdown()
  }

  @Test func aReplacedTankCannotOverwriteTheCurrentAnimalInspector() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    let previous = editor.surface
    let callback = try #require(previous.onStockChange)
    let json = try #require(
      try await previous.view.evaluateJavaScript(
        "JSON.stringify({revision:999,animals:idleScreenScene.editorSnapshot().animals.map(a=>({...a,alive:false}))})"
      ) as? String)
    let late = try JSONDecoder().decode(
      IdleScreenAquariumWebSurface.StockUpdate.self, from: Data(json.utf8))
    await editor.addAnimal(assetID: "fish/chili")
    let current = try #require(editor.snapshot)
    callback(late)
    #expect(editor.surface !== previous && previous.state == .stopped)
    #expect(editor.snapshot == current)
    try await editor.surface.shutdown()
  }

  @Test func animalDeathsUpdateTheInspectorWithoutAnEditingCommand() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    await editor.deactivate()
    let original = try #require(editor.snapshot)
    let living = original.animals.filter(\.alive).count
    _ = try await editor.surface.view.evaluateJavaScript(
      "aquariumStudy.previewLifeEvent('death'); true")
    for _ in 0..<200 {
      if editor.snapshot?.animals.filter(\.alive).count == living - 1 { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(editor.snapshot?.animals.filter(\.alive).count == living - 1)
    #expect(editor.snapshot?.objects == original.objects)
    #expect(editor.surface.state == .paused)
    try await editor.surface.shutdown()
  }

  @Test func aNaturalHatchUpdatesTheInspectorWithoutAnEditingCommand() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
    let generator = IdleScreenAquariumWebSurface()
    try await generator.loadSkippingOnWebGLLoss(
      sceneURL: #require(IdleScreenAquariumRuntime.sceneURL))
    let savedJSON = try #require(
      try await generator.view.evaluateJavaScript(
        """
        (()=>{
          const saved=aquariumStudy.exportTank({id:'planted-tank',name:'Planted tank'});
          const domain=saved.tank.document.checkpoint.data,breeding=AquariumBreeding.create({maxAnimals:80});
          breeding.step(1,domain.ecology.animals,{shelter:1,light:1,stress:0});
          domain.breeding=breeding.snapshot();
          const boundary=28*86400;
          domain.ecology.seconds=boundary-.001;domain.breeding.seconds=boundary-.001;
          domain.breeding.nextCheck=boundary;domain.water.elapsedSeconds=boundary-.001;
          saved.runtime.clock=boundary-.001;saved.tank.document.checkpoint.elapsedSeconds=boundary-.001;
          return JSON.stringify(saved);
        })()
        """) as? String)
    try await generator.shutdown()
    _ = try await store.write(Data(savedJSON.utf8), expectedRevision: nil)
    let editor = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    editor.surface.view.configuration.userContentController.addUserScript(
      WKUserScript(
        source: """
          (()=>{
            Object.defineProperty(document,'hidden',{get:()=>false});
            let time=0,next=0;const callbacks=new Map();
            window.requestAnimationFrame=callback=>{const id=++next;callbacks.set(id,callback);return id;};
            window.cancelAnimationFrame=id=>callbacks.delete(id);
            window.advanceStockFrame=()=>{time+=50;const current=[...callbacks.values()];callbacks.clear();current.forEach(callback=>callback(time));};
          })();
          """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    try await editor.activateSkippingOnWebGLLoss()
    await editor.deactivate()
    let count = try #require(editor.snapshot).animals.count
    try await editor.surface.resume()
    _ = try await editor.surface.view.evaluateJavaScript(
      "advanceStockFrame(); advanceStockFrame(); true")
    for _ in 0..<200 {
      if (editor.snapshot?.animals.count ?? 0) > count { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(editor.snapshot?.animals.count == 80)
    #expect(editor.snapshot?.animals.contains { $0.id.hasPrefix("offspring-") } == true)
    try await editor.surface.shutdown()
  }

  @Test func animalUndoRestoresTheOriginalAnimalsAndLeavesLayoutHistory() async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      await editor.add(assetID: "rotala", positionCm: .init(x: -22, y: 5, z: 12))
      let plant = try #require(editor.snapshot?.placedObjects.first)
      let originalIDs = try #require(editor.snapshot).animals.map(\.id)
      await editor.addAnimal(assetID: "shrimp/blue-dream")
      #expect(editor.canUndoAnimals && editor.canUndo)
      await editor.undoAnimals()
      #expect(editor.errorMessage == nil)
      #expect(editor.snapshot?.animals.map(\.id) == originalIDs)
      #expect(editor.snapshot?.placedObjects == [plant])
      #expect(editor.canRedoAnimals && editor.canUndo)
    }
  }

  // Redo needs an edit, an undo and the redo itself, so this case takes four loads.
  @Test func animalRedoRestoresTheSameAddedAnimal() async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      let originalIDs = try #require(editor.snapshot).animals.map(\.id)
      await editor.addAnimal(assetID: "shrimp/blue-dream")
      let added = try #require(editor.snapshot?.animals.first { !originalIDs.contains($0.id) })
      await editor.undoAnimals()
      #expect(editor.canRedoAnimals)
      await editor.redoAnimals()
      #expect(editor.errorMessage == nil)
      #expect(editor.snapshot?.animals.contains { $0.id == added.id } == true)
    }
  }

  @Test func layoutUndoLeavesAnAnimalAddedAfterThePlant() async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      await editor.add(assetID: "rotala", positionCm: .init(x: -22, y: 5, z: 12))
      let originalIDs = try #require(editor.snapshot).animals.map(\.id)
      await editor.addAnimal(assetID: "shrimp/blue-dream")
      let added = try #require(editor.snapshot?.animals.first { !originalIDs.contains($0.id) })
      await editor.undo()
      #expect(editor.errorMessage == nil)
      #expect(editor.snapshot?.placedObjects.isEmpty == true)
      #expect(editor.snapshot?.animals.contains { $0.id == added.id } == true)
    }
  }

  @Test func undoingAnAnimalRemovalLeavesPlantHistoryIndependent() async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      await editor.add(assetID: "rotala", positionCm: .init(x: -22, y: 5, z: 12))
      let target = try #require(editor.snapshot?.animals.first { $0.alive }).id
      await editor.removeAnimal(id: target)
      await editor.undoAnimals()
      #expect(editor.snapshot?.animals.contains { $0.id == target && $0.alive } == true)
      await editor.undo()
      #expect(editor.snapshot?.placedObjects.isEmpty == true)
      #expect(editor.snapshot?.animals.contains { $0.id == target } == true)
    }
  }

  @Test func failedAnimalUndoRetainsHistoryAndReloadClearsIt() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
    let editor = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    await editor.addAnimal(assetID: "fish/chili")
    let current = editor.surface
    let ids = try #require(editor.snapshot).animals.map(\.id)
    let external = try await current.exportTank(id: "planted-tank", name: "External edit")
    let revision = try await store.read().revision
    _ = try await store.write(external, expectedRevision: revision)
    await editor.undoAnimals()
    #expect(editor.errorMessage != nil)
    #expect(editor.surface === current)
    #expect(editor.snapshot?.animals.map(\.id) == ids)
    #expect(editor.canUndoAnimals && !editor.canRedoAnimals)
    #expect(try await store.read().data == external)
    await editor.reloadCheckpoint()
    #expect(editor.errorMessage == nil)
    #expect(!editor.canUndoAnimals && !editor.canRedoAnimals)
    try await editor.surface.shutdown()
  }

  @Test func animalRedoStaysPausedAfterHidingDuringUndo() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    await editor.addAnimal(assetID: "fish/chili")
    let ids = try #require(editor.snapshot).animals.map(\.id)
    let old = editor.surface
    let undo = Task { await editor.undoAnimals() }
    for _ in 0..<1000 {
      if editor.isBusy { break }
      await Task.yield()
    }
    #expect(editor.isBusy)
    await editor.deactivate()
    await undo.value
    #expect(editor.errorMessage == nil && editor.canRedoAnimals)
    #expect(old.state == .stopped && editor.surface.state == .paused)
    await editor.redoAnimals()
    #expect(editor.errorMessage == nil)
    #expect(editor.snapshot?.animals.map(\.id) == ids)
    #expect(editor.surface.state == .paused)
    try await editor.surface.shutdown()
  }

  @Test func animalUndoDoesNotResurrectADeadAddition() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    await editor.addAnimal(assetID: "fish/chili")
    let count = try #require(editor.snapshot).animals.filter { $0.kind == "fish" }.count
    await editor.deactivate()
    _ = try await editor.surface.view.evaluateJavaScript(
      "for(let i=0;i<\(count);i++) aquariumStudy.previewLifeEvent('death'); true")
    let current = editor.surface
    let before = try await current.exportTank(id: "planted-tank", name: "Planted tank")
    await editor.undoAnimals()
    #expect(editor.errorMessage?.contains("living animal") == true)
    #expect(editor.surface === current && editor.surface.state == .paused)
    #expect(editor.canUndoAnimals && !editor.canRedoAnimals)
    #expect(try await current.exportTank(id: "planted-tank", name: "Planted tank") == before)
    try await editor.surface.shutdown()
  }

  @Test func animalUndoRetainsTheCurrentPopulationWhenCapacityChanged() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    let animal = try #require(editor.snapshot?.animals.first { $0.alive })
    await editor.removeAnimal(id: animal.id)
    await editor.deactivate()
    _ = try await editor.surface.view.evaluateJavaScript(
      """
      (() => {
        let i=0;
        while(aquariumStudy.state.ecology.animals.length<80) {
          aquariumStudy.addStock({assetID:'fish/chili',id:'stock-independent-'+i++});
        }
        return true;
      })()
      """)
    let current = editor.surface
    let before = try await current.exportTank(id: "planted-tank", name: "Planted tank")
    await editor.undoAnimals()
    #expect(editor.errorMessage?.contains("capacity") == true)
    #expect(editor.surface === current && editor.surface.state == .paused)
    #expect(editor.canUndoAnimals && !editor.canRedoAnimals)
    #expect(try await current.exportTank(id: "planted-tank", name: "Planted tank") == before)
    try await editor.surface.shutdown()
  }

  @Test func removingLivingStockReplacesTheSurfaceAndSurvivesReopening() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
    let editor = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    let original = editor.surface
    let animal = try #require(editor.snapshot?.animals.first { $0.alive })
    let retained = try #require(editor.snapshot).animals.map(\.id).filter { $0 != animal.id }
    await editor.removeAnimal(id: animal.id)
    #expect(editor.errorMessage == nil)
    #expect(editor.surface !== original)
    #expect(original.state == .stopped)
    #expect(editor.snapshot?.animals.map(\.id) == retained)
    await editor.deactivate()
    let reopened = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await reopened.activateSkippingOnWebGLLoss()
    #expect(reopened.errorMessage == nil)
    #expect(reopened.snapshot?.animals.map(\.id) == retained)
    await reopened.deactivate()
    try await editor.surface.shutdown()
    try await reopened.surface.shutdown()
  }

  @Test(arguments: [false, true])
  func aStaleStockSaveRetainsTheCurrentSurfaceAndExternalFile(adding: Bool) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
    let editor = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    await editor.save()
    let original = editor.surface
    let animal = try #require(editor.snapshot?.animals.first { $0.alive })
    let originalIDs = try #require(editor.snapshot).animals.map(\.id)
    let external = try await original.exportTank(id: "planted-tank", name: "External edit")
    let revision = try await store.read().revision
    _ = try await store.write(external, expectedRevision: revision)
    if adding {
      await editor.addAnimal(assetID: "fish/chili")
    } else {
      await editor.removeAnimal(id: animal.id)
    }
    #expect(editor.errorMessage != nil)
    #expect(editor.surface === original)
    #expect(editor.surface.state == .running)
    #expect(editor.snapshot?.animals.map(\.id) == originalIDs)
    #expect(try await store.read().data == external)
    try await editor.surface.shutdown()
  }

  @Test(arguments: [false, true])
  func stockReplacementRemainsPausedWhenTheWorkspaceHides(adding: Bool) async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    let original = editor.surface
    let animal = try #require(editor.snapshot?.animals.first { $0.alive })
    let count = try #require(editor.snapshot).animals.count
    let removal = Task {
      if adding {
        await editor.addAnimal(assetID: "fish/chili")
      } else {
        await editor.removeAnimal(id: animal.id)
      }
    }
    for _ in 0..<1000 {
      if editor.isBusy { break }
      await Task.yield()
    }
    #expect(editor.isBusy)
    await editor.deactivate()
    await removal.value
    #expect(editor.errorMessage == nil)
    #expect(editor.surface !== original)
    #expect(original.state == .stopped)
    #expect(editor.surface.state == .paused)
    #expect(editor.snapshot?.animals.contains { $0.id == animal.id } == adding)
    #expect(editor.snapshot?.animals.count == count + (adding ? 1 : -1))
    try await editor.surface.shutdown()
  }

  @Test func newStockSurvivesReopeningWithItsOwnIdentity() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
    let editor = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    let original = editor.surface
    let retainedIDs = try #require(editor.snapshot).animals.map(\.id)
    await editor.addAnimal(assetID: "shrimp/blue-dream")
    #expect(editor.errorMessage == nil)
    #expect(editor.surface !== original)
    #expect(original.state == .stopped)
    let added = try #require(editor.snapshot?.animals.first { !retainedIDs.contains($0.id) })
    #expect(added.kind == "shrimp" && added.variant == "blue-dream" && added.alive)
    #expect(editor.selectedID == added.id)
    #expect(editor.animalLabel(added) == "Blue Dream Shrimp")
    let cleaner = try #require(editor.snapshot?.animals.first { $0.species == "otocinclus" })
    #expect(editor.animalLabel(cleaner) == "Otocinclus")
    await editor.deactivate()
    let reopened = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await reopened.activateSkippingOnWebGLLoss()
    #expect(reopened.errorMessage == nil)
    #expect(reopened.snapshot?.animals.map(\.id).contains(added.id) == true)
    #expect(
      retainedIDs.allSatisfy { id in reopened.snapshot?.animals.contains { $0.id == id } == true })
    await reopened.deactivate()
    try await editor.surface.shutdown()
    try await reopened.surface.shutdown()
  }

  @Test func addedPlantsHaveIndependentHistoryAndSurviveReopening() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
    let editor = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    await editor.add(assetID: "rotala", positionCm: .init(x: -22, y: 5, z: 12))
    #expect(editor.errorMessage == nil)
    let plant = try #require(editor.snapshot?.placedObjects.first)
    #expect(editor.selectedID == plant.id)
    var rock = try #require(editor.snapshot?.objects.first { $0.id == "base-rock" })
    rock.positionCm.z += 3
    await editor.update(rock)
    await editor.undo()
    #expect(editor.snapshot?.placedObjects == [plant])
    await editor.undo()
    #expect(editor.snapshot?.placedObjects.isEmpty == true)
    await editor.redo()
    #expect(editor.snapshot?.placedObjects == [plant])
    await editor.redo()
    #expect(editor.snapshot?.objects.first { $0.id == rock.id }?.positionCm.z == rock.positionCm.z)
    let retained = editor.snapshot
    await editor.add(assetID: "rotala", positionCm: .init(x: 29, y: 5, z: 12))
    #expect(editor.errorMessage != nil)
    #expect(editor.snapshot == retained)
    #expect(!editor.canRedo)
    editor.selectedID = plant.id
    await editor.removeSelected()
    #expect(editor.snapshot?.placedObjects.isEmpty == true)
    await editor.undo()
    #expect(editor.snapshot?.placedObjects == [plant])
    await editor.deactivate()
    let reopened = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await reopened.activateSkippingOnWebGLLoss()
    #expect(reopened.errorMessage == nil)
    #expect(reopened.snapshot?.placedObjects == [plant])
    #expect(!reopened.canUndo)
    await reopened.deactivate()
    try await editor.surface.shutdown()
    try await reopened.surface.shutdown()
  }

  @Test func pointerPlacementAndMovementUseCollisionChecksAndCurrentSurface() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    await editor.beginPlacing(assetID: "rotala")
    #expect(editor.pointerTool == .place)
    let initial = try #require(editor.snapshot)
    await editor.handlePick(
      .init(
        revision: initial.revision - 1, tool: .place, id: nil,
        positionCm: .init(x: -22, y: 5, z: 12), toolGeneration: editor.surface.toolGeneration))
    #expect(editor.snapshot == initial)
    await editor.handlePick(
      .init(
        revision: initial.revision, tool: .place, id: nil,
        positionCm: .init(x: 29, y: 5, z: 12), toolGeneration: editor.surface.toolGeneration))
    #expect(editor.errorMessage != nil)
    #expect(editor.pointerTool == .place)
    #expect(editor.snapshot == initial)
    await editor.handlePick(
      .init(
        revision: initial.revision, tool: .place, id: nil,
        positionCm: .init(x: -22, y: 5, z: 12), toolGeneration: editor.surface.toolGeneration))
    #expect(editor.errorMessage == nil)
    #expect(editor.pointerTool == .select)
    let plant = try #require(editor.selectedObject)
    await editor.beginMoving()
    #expect(editor.pointerTool == .move)
    await editor.handlePick(
      .init(
        revision: try #require(editor.snapshot).revision, tool: .move,
        id: plant.id, positionCm: .init(x: -21, y: 5, z: 12),
        toolGeneration: editor.surface.toolGeneration))
    #expect(editor.errorMessage == nil)
    #expect(editor.pointerTool == .select)
    #expect(editor.selectedObject?.positionCm.x == -21)
    await editor.undo()
    #expect(editor.selectedObject?.positionCm.x == -22)
    await editor.beginPlacing(assetID: "rotala")
    await editor.cancelPointerTool()
    #expect(editor.pointerTool == .select)
    await editor.deactivate()
    try await editor.surface.shutdown()
  }

  @Test func aCanvasClickReachesTheNativeEditorAndCreatesAPlant() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    editor.surface.view.frame = NSRect(x: 0, y: 0, width: 640, height: 360)
    try await editor.activateSkippingOnWebGLLoss()
    await editor.beginPlacing(assetID: "rotala")
    let script = """
      (() => {
        const s=aquariumStudy.state,c=s.camera;
        const camera=new THREE.PerspectiveCamera(c.fov,c.aspect,.1,1000);
        camera.position.fromArray(c.position);camera.lookAt(...c.target);
        camera.projectionMatrix.elements[9]=2*c.horizonPercent/100-1;camera.updateMatrixWorld();
        const centerZ=(s.world.floorBackZ+s.world.floorFrontZ)/2;
        const p=new THREE.Vector3(-22/s.physical.cmPerUnit,5/s.physical.cmPerUnit,centerZ+12/s.physical.cmPerUnit).project(camera);
        const canvas=document.querySelector('canvas'),r=canvas.getBoundingClientRect();
        canvas.dispatchEvent(new PointerEvent('pointerdown',{button:0,clientX:r.left+(p.x+1)*r.width/2,clientY:r.top+(1-p.y)*r.height/2}));
        return 'clicked';
      })()
      """
    _ = try await editor.surface.view.evaluateJavaScript(script)
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while (editor.snapshot?.placedObjects.isEmpty == true || editor.isBusy)
      && ContinuousClock.now < deadline
    {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(editor.errorMessage == nil)
    let plant = try #require(editor.selectedObject)
    #expect(plant.assetId == "rotala")
    #expect(abs(plant.positionCm.x + 22) < 0.001)
    #expect(abs(plant.positionCm.z - 12) < 0.001)
    #expect(editor.pointerTool == .select)
    #expect(editor.canUndo)
    await editor.undo()
    #expect(editor.snapshot?.placedObjects.isEmpty == true)
    await editor.deactivate()
    try await editor.surface.shutdown()
  }

  @Test func hiddenEditorsIgnoreQueuedPointerHits() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    await editor.beginPlacing(assetID: "rotala")
    let initial = try #require(editor.snapshot)
    let oldGeneration = editor.surface.toolGeneration
    await editor.deactivate()
    #expect(editor.pointerTool == .select)
    try await editor.activateSkippingOnWebGLLoss()
    await editor.handlePick(
      .init(
        revision: initial.revision, tool: .place, id: nil,
        positionCm: .init(x: -22, y: 5, z: 12), toolGeneration: oldGeneration))
    #expect(editor.snapshot == initial)
    #expect(!editor.canUndo)
    await editor.deactivate()
    try await editor.surface.shutdown()
  }

  @Test func queuedPicksCannotCrossToolActivations() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    await editor.beginPlacing(assetID: "rotala")
    let oldGeneration = editor.surface.toolGeneration
    let initial = try #require(editor.snapshot)
    await editor.cancelPointerTool()
    await editor.beginPlacing(assetID: "rotala")
    await editor.handlePick(
      .init(
        revision: initial.revision, tool: .place, id: nil,
        positionCm: .init(x: -22, y: 5, z: 12), toolGeneration: oldGeneration))
    #expect(editor.snapshot == initial)
    #expect(!editor.canUndo)
    await editor.deactivate()
    try await editor.surface.shutdown()
  }

  @Test func presetSelectionAndPointerMovesUseExistingUndoHistory() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    let initial = try #require(editor.snapshot)
    let rock = try #require(initial.objects.first { $0.id == "base-rock" })
    await editor.handlePick(
      .init(
        revision: initial.revision, tool: .select, id: rock.id,
        positionCm: nil, toolGeneration: editor.surface.toolGeneration))
    #expect(editor.selectedID == rock.id)
    #expect(editor.canMoveSelected)
    await editor.beginMoving()
    #expect(editor.pointerTool == .move)
    var position = rock.positionCm
    position.z += 3
    await editor.handlePick(
      .init(
        revision: initial.revision, tool: .move, id: rock.id,
        positionCm: position, toolGeneration: editor.surface.toolGeneration))
    #expect(editor.errorMessage == nil)
    #expect(editor.pointerTool == .select)
    #expect(editor.snapshot?.objects.first { $0.id == rock.id }?.positionCm.z == position.z)
    #expect(editor.canUndo)
    await editor.undo()
    #expect(
      abs(
        try #require(editor.snapshot?.objects.first { $0.id == rock.id }).positionCm.z
          - rock.positionCm.z) < 1e-9)
    await editor.deactivate()
    try await editor.surface.shutdown()
  }

  @Test func equipmentEditsHaveHistoryAndCannotUseUnsupportedStockOperations() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
    let editor = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    let original = try #require(
      editor.snapshot?.equipmentObjects.first { $0.id == "equipment/filter" })
    var moved = original
    moved.positionCm.x = 18
    await editor.update(moved)
    #expect(editor.errorMessage == nil)
    #expect(editor.canUndo)
    #expect(editor.snapshot?.equipmentObjects.first { $0.id == original.id }?.positionCm.x == 18)
    editor.selectedID = original.id
    #expect(!editor.canRemoveSelected)
    #expect(!editor.canRotateSelected)
    await editor.removeSelected()
    #expect(editor.snapshot?.equipmentObjects.count == 3)
    await editor.undo()
    #expect(editor.snapshot?.equipmentObjects.first { $0.id == original.id } == original)
    await editor.redo()
    #expect(editor.snapshot?.equipmentObjects.first { $0.id == original.id }?.positionCm.x == 18)
    await editor.deactivate()
    let reopened = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await reopened.activateSkippingOnWebGLLoss()
    #expect(reopened.errorMessage == nil)
    #expect(reopened.snapshot?.equipmentObjects.first { $0.id == original.id }?.positionCm.x == 18)
    #expect(!reopened.canUndo)
    await reopened.deactivate()
    try await editor.surface.shutdown()
    try await reopened.surface.shutdown()
  }

  @Test func undoAndRedoUseCurrentRevisionsAndRejectedEditsLeaveHistoryIntact() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    #expect(editor.errorMessage == nil)
    let initial = try #require(editor.snapshot)
    let rock = try #require(initial.objects.first { $0.id == "base-rock" })
    var moved = rock
    moved.positionCm.z += 3
    await editor.update(moved)
    #expect(editor.canUndo)
    #expect(!editor.canRedo)
    #expect(editor.snapshot?.objects.first { $0.id == rock.id }?.positionCm.z == moved.positionCm.z)
    let edited = try #require(editor.snapshot)
    moved.positionCm.x = 50
    await editor.update(moved)
    #expect(editor.errorMessage != nil)
    #expect(editor.snapshot == edited)
    #expect(editor.canUndo)
    await editor.undo()
    #expect(editor.errorMessage == nil)
    #expect(!editor.canUndo)
    #expect(editor.canRedo)
    #expect(
      abs(
        try #require(editor.snapshot?.objects.first { $0.id == rock.id }).positionCm.z
          - rock.positionCm.z) < 1e-9)
    await editor.redo()
    #expect(editor.canUndo)
    #expect(!editor.canRedo)
    #expect(
      editor.snapshot?.objects.first { $0.id == rock.id }?.positionCm.z == rock.positionCm.z + 3)
    editor.selectedID = rock.id
    await editor.removeSelected()
    #expect(editor.snapshot?.objects.contains { $0.id == rock.id } == false)
    #expect(editor.selectedID == nil)
    await editor.undo()
    #expect(editor.snapshot?.objects.contains { $0.id == rock.id } == true)
    await editor.deactivate()
    #expect(editor.surface.state == .paused)
    let retained = editor.snapshot
    try await editor.activateSkippingOnWebGLLoss()
    #expect(editor.snapshot == retained)
    await editor.deactivate()
    try await editor.surface.shutdown()
  }

  @Test func disappearingDuringLoadDoesNotResumeTheHiddenSurface() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    let loading = Task { await editor.activate() }
    while editor.surface.state == .unloaded { await Task.yield() }
    await editor.deactivate()
    await loading.value
    #expect(editor.surface.state == .paused)
    #expect(editor.errorMessage == nil)
    try await editor.surface.shutdown()
  }
  @Test func returningDuringACancelledLoadResumesOnlyTheCurrentPresentation() async throws {
    let editor = IdleScreenPlantedTankEditor(
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    let loading = Task { await editor.activate() }
    while editor.surface.state == .unloaded { await Task.yield() }
    loading.cancel()
    await editor.deactivate()
    try await editor.activateSkippingOnWebGLLoss()
    await loading.value
    #expect(editor.surface.state == .running)
    await editor.deactivate()
    try await editor.surface.shutdown()
  }

  @Test func aSavedTankReopensWithoutResettingItsEditedLayout() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
    let first = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await first.activateSkippingOnWebGLLoss()
    var rock = try #require(first.snapshot?.objects.first { $0.id == "base-rock" })
    rock.positionCm.z += 3
    await first.update(rock)
    await first.save()
    #expect(first.savedAt != nil)
    #expect(first.errorMessage == nil)
    await first.deactivate()
    let second = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await second.activateSkippingOnWebGLLoss()
    #expect(second.errorMessage == nil)
    let reopened = try #require(second.snapshot?.objects.first { $0.id == rock.id })
    #expect(abs(reopened.positionCm.z - rock.positionCm.z) < 1e-9)
    #expect(!second.canUndo)
    await second.deactivate()
    try await first.surface.shutdown()
    try await second.surface.shutdown()
  }

  @Test func aSavedTankReopensWithAPlantOnTheFilterSpotItUsedToOccupy() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
    let first = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await first.activateSkippingOnWebGLLoss()
    let originalFilter = try #require(
      first.snapshot?.equipmentObjects.first { $0.id == "equipment/filter" })
    let keptPlant = try #require(first.snapshot?.objects.first { $0.id == "base-plant-0" })
    for stale in first.snapshot?.objects ?? [] where stale.id != keptPlant.id {
      first.selectedID = stale.id
      await first.removeSelected()
    }
    var filter = originalFilter
    filter.positionCm.x = -15
    filter.positionCm.z = 8
    await first.update(filter)
    #expect(first.errorMessage == nil)
    var plant = keptPlant
    plant.positionCm.x = originalFilter.positionCm.x
    plant.positionCm.z = originalFilter.positionCm.z
    await first.update(plant)
    #expect(first.errorMessage == nil)
    await first.save()
    #expect(first.savedAt != nil)
    await first.deactivate()
    let second = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    try await second.activateSkippingOnWebGLLoss()
    #expect(second.errorMessage == nil)
    let reopenedFilter = try #require(
      second.snapshot?.equipmentObjects.first { $0.id == filter.id })
    #expect(abs(reopenedFilter.positionCm.x - filter.positionCm.x) < 1e-9)
    #expect(abs(reopenedFilter.positionCm.z - filter.positionCm.z) < 1e-9)
    let reopenedPlant = try #require(second.snapshot?.objects.first { $0.id == plant.id })
    #expect(abs(reopenedPlant.positionCm.x - plant.positionCm.x) < 1e-9)
    #expect(abs(reopenedPlant.positionCm.z - plant.positionCm.z) < 1e-9)
    #expect(!second.canUndo)
    await second.deactivate()
    try await first.surface.shutdown()
    try await second.surface.shutdown()
  }

  @Test func anUnreadableCheckpointIsPreservedAndSavingStaysDisabled() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("tank.json")
    let corrupt = Data("{".utf8)
    try corrupt.write(to: url)
    let editor = IdleScreenPlantedTankEditor(
      store: IdleScreenPlantedTankStore(fileURL: url), reduceMotion: { false },
      observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    #expect(editor.errorMessage != nil)
    #expect(editor.snapshot == nil)
    #expect(!editor.canSave)
    #expect(editor.surface.state == .paused)
    await editor.save()
    await editor.deactivate()
    #expect(try Data(contentsOf: url) == corrupt)
    try await editor.surface.shutdown()
  }

  @Test(arguments: [1, 4_194_305])
  func aDamagedTankIsLeftAloneUntilMovedThenReopensAsANewTank(bytes: Int) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("tank.json")
    let damaged = Data(repeating: 32, count: bytes)
    try damaged.write(to: url)
    let failure: IdleScreenPlantedTankStore.StoreError =
      bytes > 1 ? .savedFileTooLarge : .invalidDocument
    let editor = IdleScreenPlantedTankEditor(
      store: IdleScreenPlantedTankStore(fileURL: url), reduceMotion: { false },
      observeReduceMotion: { _ in {} })
    try await editor.activateSkippingOnWebGLLoss()
    #expect(editor.errorMessage == failure.errorDescription)
    #expect(editor.damagedFileURL == url)

    // Leaving the tank screen and coming back keeps saying what is wrong.
    await editor.deactivate()
    try await editor.activateSkippingOnWebGLLoss()
    #expect(editor.errorMessage == failure.errorDescription)
    #expect(editor.damagedFileURL == url)

    await editor.reloadCheckpoint()
    #expect(editor.damagedFileURL == url)
    #expect(try Data(contentsOf: url) == damaged)

    let moved = directory.appendingPathComponent("moved.json")
    try FileManager.default.moveItem(at: url, to: moved)
    await editor.reloadCheckpoint()
    #expect(editor.errorMessage == nil)
    #expect(editor.damagedFileURL == nil)
    #expect(editor.snapshot != nil)
    await editor.save()
    #expect(FileManager.default.fileExists(atPath: url.path))
    #expect(try Data(contentsOf: moved) == damaged)
    await editor.deactivate()
    try await editor.surface.shutdown()
  }

  @Test func aRejectedExportLeavesTheSavedTankAloneAndReopensIt() async throws {
    try await withCheckpointHarness { harness in
      let editor = harness.makeEditor()
      try await editor.activateSkippingOnWebGLLoss()
      var rock = try #require(editor.snapshot?.objects.first { $0.id == "base-rock" })
      rock.positionCm.z += 3
      await editor.update(rock)
      #expect(editor.errorMessage == nil)
      let url = harness.directory.appendingPathComponent("tank.json")
      let saved = try Data(contentsOf: url)
      let savedDepth = rock.positionCm.z

      // The scene now hands back something the store won't accept.
      _ = try await editor.surface.view.evaluateJavaScript(
        "window.idleScreenScene = Object.assign({}, window.idleScreenScene, "
          + "{ exportTank: () => ({}) }); true")
      rock.positionCm.z -= 1
      await editor.update(rock)
      #expect(
        editor.errorMessage
          == IdleScreenPlantedTankStore.StoreError.invalidExport.errorDescription)
      #expect(editor.damagedFileURL == nil)
      #expect(try Data(contentsOf: url) == saved)

      await editor.reloadCheckpoint()
      #expect(editor.errorMessage == nil)
      let reopened = try #require(editor.snapshot?.objects.first { $0.id == rock.id })
      #expect(abs(reopened.positionCm.z - savedDepth) < 1e-9)
      #expect(try Data(contentsOf: url) == saved)
    }
  }

  @Test func theCompileGateWorkspaceCannotWriteTheUsersDevelopmentTank() async throws {
    let editor = IdleScreenPlantedTankEditor.makeWorkspaceEditor()
    #expect(editor !== IdleScreenPlantedTankEditor.shared)
    try await editor.activateSkippingOnWebGLLoss()
    #expect(editor.snapshot != nil)
    #expect(!editor.canSave)
    await editor.deactivate()
    try await editor.surface.shutdown()
  }

  @Test func reloadingAChangedCheckpointUsesAFreshSurface() async throws {
    try await withCheckpointHarness { harness in
      let first = harness.makeEditor()
      try await first.activateSkippingOnWebGLLoss()
      await first.save()
      let second = harness.makeEditor()
      try await second.activateSkippingOnWebGLLoss()
      var rock = try #require(second.snapshot?.objects.first { $0.id == "base-rock" })
      rock.positionCm.z += 3
      await second.update(rock)
      #expect(second.errorMessage == nil)
      await first.save()
      #expect(first.errorMessage != nil)
      // A newer save from elsewhere isn't a damaged file.
      #expect(first.damagedFileURL == nil)
      let oldSurface = first.surface
      let reopening = Task { await first.reloadCheckpoint() }
      while !first.isBusy { await Task.yield() }
      await first.deactivate()
      try await first.activateSkippingOnWebGLLoss()
      #expect(oldSurface.state != .running)
      await reopening.value
      #expect(first.errorMessage == nil)
      #expect(first.surface !== oldSurface)
      #expect(oldSurface.state == .stopped)
      #expect(
        abs(
          try #require(first.snapshot?.objects.first { $0.id == rock.id }).positionCm.z
            - rock.positionCm.z) < 1e-9)
    }
  }

  @Test func aFailedCheckpointReloadKeepsTheOldTank() async throws {
    try await withCheckpointHarness { harness in
      let first = harness.makeEditor()
      try await first.activateSkippingOnWebGLLoss()
      await first.save()
      let retainedSurface = first.surface
      let retained = try await first.surface.exportTank(id: "planted-tank", name: "Planted tank")
      try Data("{".utf8).write(to: harness.directory.appendingPathComponent("tank.json"))
      await first.reloadCheckpoint()
      #expect(first.errorMessage != nil)
      #expect(first.surface === retainedSurface)
      #expect(
        try await first.surface.exportTank(id: "planted-tank", name: "Planted tank") == retained)
      #expect(first.surface.state == .running)
    }
  }
}

@Suite("Planted tank error bar")
@MainActor
struct PlantedTankErrorBarTests {
  private static func bar(
    editor: String?, view: String?, canReopen: Bool = true
  ) -> PlantedTankErrorBar {
    PlantedTankErrorBar(editorError: editor, viewError: view, canReopen: canReopen, reopen: {})
  }

  private static func pixels(_ bar: PlantedTankErrorBar) throws -> Data {
    let view = NSHostingView(rootView: bar)
    view.appearance = NSAppearance(named: .aqua)
    view.setFrameSize(NSSize(width: 600, height: 80))
    view.layoutSubtreeIfNeeded()
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return try #require(bitmap.tiffRepresentation)
  }

  @Test func anEditorErrorWinsAndOffersReopen() {
    let bar = Self.bar(editor: "Save failed.", view: "Follow failed.")
    #expect(bar.message == "Save failed.")
    #expect(bar.offersReopen)
  }

  @Test func aFailedFollowNeverOffersReopen() {
    let bar = Self.bar(editor: nil, view: "Follow failed.")
    #expect(bar.message == "Follow failed.")
    #expect(!bar.offersReopen)
  }

  @Test func noErrorShowsNoBar() {
    let bar = Self.bar(editor: nil, view: nil)
    #expect(bar.message == nil)
    #expect(!bar.offersReopen)
    #expect(NSHostingView(rootView: bar).fittingSize.height == 0)
  }

  @Test func onlyADamagedFileErrorOffersShowInFinder() throws {
    let url = URL(fileURLWithPath: "/tmp/idlescreen-test/planted-tank-v1.json")
    func bar(editor: String?, view: String?, file: URL?) -> PlantedTankErrorBar {
      PlantedTankErrorBar(
        editorError: editor, viewError: view, canReopen: true, savedFileURL: file, reopen: {})
    }
    let damaged = bar(editor: "Can't read.", view: nil, file: url)
    #expect(damaged.fileToShow == url)
    #expect(damaged.offersReopen)
    #expect(bar(editor: "Save failed.", view: nil, file: nil).fileToShow == nil)
    #expect(bar(editor: nil, view: "Follow failed.", file: url).fileToShow == nil)
    #expect(
      try Self.pixels(damaged)
        != Self.pixels(bar(editor: "Can't read.", view: nil, file: nil)))
  }

  @Test(
    "the damaged tank bar renders in light and dark",
    arguments: [
      IdleScreenPlantedTankStore.StoreError.invalidDocument, .savedFileTooLarge,
    ])
  func damagedBarRenders(failure: IdleScreenPlantedTankStore.StoreError) throws {
    for dark in [false, true] {
      let size = NSSize(width: 900, height: 80)
      let view = NSHostingView(
        rootView: PlantedTankErrorBar(
          editorError: failure.errorDescription, viewError: nil, canReopen: true,
          savedFileURL: URL(fileURLWithPath: "/tmp/tank.json"), reopen: {}
        )
        .frame(width: size.width, height: size.height)
        .background(DesignPalette.surface))
      view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      view.setFrameSize(size)
      view.layoutSubtreeIfNeeded()
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      if let directory = ProcessInfo.processInfo.environment["IDLESCREEN_RENDER_DIR"] {
        let url = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(
          to: url.appending(
            path: "tank-bar-\(String(describing: failure))-\(dark ? "dark" : "light").png"))
      }
    }
  }

  @Test func rowsThatShareANameAreToldApartByPosition() {
    let names = ["Blue Dream Shrimp", "Otocinclus", "Blue Dream Shrimp"]
    #expect(
      names.indices.map { IdleScreenAquariumWorkspaceView.spokenName(at: $0, in: names) }
        == ["Blue Dream Shrimp, row 1", "Otocinclus", "Blue Dream Shrimp, row 3"])
  }

  @Test func aTankThatCannotReopenShowsADisabledButton() throws {
    let enabled = try Self.pixels(Self.bar(editor: "Save failed.", view: nil))
    let disabled = try Self.pixels(Self.bar(editor: "Save failed.", view: nil, canReopen: false))
    #expect(try Self.pixels(Self.bar(editor: "Save failed.", view: nil)) == enabled)
    #expect(disabled != enabled)
    // The same message with no button, so a disabled button that vanished would match it.
    let noButton = try Self.pixels(Self.bar(editor: nil, view: "Save failed."))
    #expect(disabled != noButton)
  }
}

/// Shared setup for the checkpoint tests: a temporary store, editors that all read and write it,
/// and cleanup that releases every surface and the store directory even when a test throws or skips.
@MainActor
private final class CheckpointHarness {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  let store: IdleScreenPlantedTankStore
  private var editors: [IdleScreenPlantedTankEditor] = []

  init() {
    store = IdleScreenPlantedTankStore(fileURL: directory.appendingPathComponent("tank.json"))
  }

  func makeEditor() -> IdleScreenPlantedTankEditor {
    let editor = IdleScreenPlantedTankEditor(
      store: store, reduceMotion: { false }, observeReduceMotion: { _ in {} })
    editors.append(editor)
    return editor
  }

  func savedLayout() async throws -> String? {
    let data = try #require(try await store.read().data)
    let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let tank = try #require(root["tank"] as? [String: Any])
    return (tank["configuration"] as? [String: Any])?["layout"] as? String
  }

  func savedCheckpointContains(_ id: String) async throws -> Bool? {
    try await store.read().data.map { String(validating: $0, as: UTF8.self)?.contains(id) ?? false }
  }

  func release() async {
    for editor in editors {
      await editor.deactivate()
      try? await editor.surface.shutdown()
    }
    try? FileManager.default.removeItem(at: directory)
  }
}

@MainActor
private func withCheckpointHarness(
  _ body: (CheckpointHarness) async throws -> Void
) async throws {
  let harness = CheckpointHarness()
  do {
    try await body(harness)
  } catch {
    await harness.release()
    throw error
  }
  await harness.release()
}
