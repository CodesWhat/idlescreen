(() => {
  "use strict";
  const scene = window.aquariumStudy;
  if (!scene) throw new Error("Aquarium runtime did not initialize");
  scene.setMode("saver");
  scene.setConditionMode("ecosystem");
  scene.setMotion(false);
  let disposed = false;
  // Restoring a checkpoint also reconstructs designer objects. Only beginEditing
  // claims the surface for editing, including when the checkpoint is absent.
  let editing = false;
  let stockRevision=0;
  const stockAnimals=state=>state.ecology.animals.map(({id,kind,species,variant,alive})=>({id,kind,species,variant,alive}));
  addEventListener('aquarium-stock-change',event=>{
    if(disposed||scene.state.mode!=='desktop'||!scene.designer.active)return;
    window.webkit?.messageHandlers?.idleScreenStock?.postMessage(JSON.stringify({revision:++stockRevision,animals:event.detail}));
  });
  const editorSnapshot = () => {
    const state=scene.state;
    return {
      revision:state.presetRevision,stockRevision,layout:state.layoutId,
      layouts:AquariumTankConfiguration.layouts.map(({id,name,summary})=>({id,name,summary})),
      settings:((c)=>({light:c.light,room:c.room,surface:c.surface,pump:c.pump,rasterHeight:c.rasterHeight}))(AquariumTankConfiguration.capture(state)),
      objects:state.presetObjects,
      placedObjects:scene.designer.layout?.instances||[],
      catalog:AquariumDesignerModel.catalog,
      stockCatalog:AquariumTankConfiguration.stockCatalog,
      equipmentObjects:scene.equipment.objects,
      animals:stockAnimals(state)
    };
  };
  addEventListener("message", event => {
    if (event.source !== window || event.data?.type !== "aquarium-designer-pick"
      || scene.state.mode !== "desktop" || !scene.designer.active) return;
    if (disposed) return;
    const pick = event.data;
    window.webkit?.messageHandlers?.idleScreenEditor?.postMessage(JSON.stringify({
      revision: pick.revision, tool: pick.tool, toolGeneration: pick.toolGeneration,
      id: pick.id ?? null, positionCm: pick.positionCm ?? null
    }));
  });
  window.idleScreenScene = Object.freeze({
    editorSnapshot,
    shrimpStock() {
      if (disposed) return [];
      return stockAnimals(scene.state).filter(a => a.kind === 'shrimp' && a.alive);
    },
    present(request) {
      if (disposed || editing) return false;
      if (scene.state.mode !== "saver") scene.setMode("saver");
      return scene.present(request);
    },
    followShrimp(id) {
      if (disposed || !editing || scene.state.mode !== "desktop" || !scene.designer.active) return false;
      return scene.followShrimp(id);
    },
    prepareSettings(request) { try { return scene.prepareSettings(request.settings,{id:request.id,name:request.name}); } catch(error) { return {error:error.message}; } },
    exportTank(identity) { return scene.exportTank(identity); },
    addStock(request) { try { scene.addStock(request); return editorSnapshot(); } catch(error) { return {revision:scene.state.presetRevision,error:error.message}; } },
    reconcileStockPose(id) { try { scene.reconcileStockPose(id); return editorSnapshot(); } catch(error) { return {revision:scene.state.presetRevision,error:error.message}; } },
    prepareStockRemovalHistory(request) { try { return scene.prepareStockRemovalHistory(request.animalID,{id:request.id,name:request.name}); } catch(error) { return {error:error.message}; } },
    prepareStockRestoration(request) { try { return scene.prepareStockRestoration(request.archive,{id:request.id,name:request.name}); } catch(error) { return {error:error.message}; } },
    prepareStockRemoval(request) { return scene.prepareStockRemoval(request.animalID,{id:request.id,name:request.name}); },
    loadLayout(id) { try { scene.loadLayout(id); return editorSnapshot(); } catch(error) { return {revision:scene.state.presetRevision,error:error.message}; } },
    restoreTankJSON(text) {
      try { scene.restoreTankJSON(text); return editorSnapshot(); }
      catch (error) { return { revision: scene.state.presetRevision, error: error.message }; }
    },
    beginEditing() {
      editing = true;
      scene.setMode("desktop");
      if (!scene.designer.active || scene.designer.selectionScope !== "all") {
        const result = scene.applyDesigner({
          requestId: 0, selectionScope: "all",
          layout: scene.designer.layout || {
            schemaVersion: 1, units: "cm", name: "Planted tank",
            base: { setup: scene.state.sceneStyle }, instances: []
          }
        });
        if (result.error) return { revision: scene.state.presetRevision, error: result.error };
      }
      return editorSnapshot();
    },
    applyPresetObjects(request) {
      const result = scene.applyPresetObjects(request);
      return result.error ? result : editorSnapshot();
    },
    applyPlacedObjects(request) {
      const result = scene.applyPlacedObjects(request);
      return result.error ? result : editorSnapshot();
    },
    applyEquipmentObjects(request) {
      const result = scene.applyEquipmentObjects(request);
      return result.error ? result : editorSnapshot();
    },
    setEditorTool(request) {
      if (scene.state.mode !== "desktop" || !scene.designer.active)
        return { revision: scene.state.presetRevision, error: "Open the tank editor before choosing a tool" };
      if (!Number.isSafeInteger(request.generation) || request.generation < 1)
        return {revision: scene.state.presetRevision, error: "Invalid pointer tool generation"};
      const result = scene.applyDesigner({layout: scene.designer.layout, requestId: request.generation, selectionScope: "all",
        tool: request.tool, selectedId: request.selectedId, assetId: request.assetId});
      return result.error ? {revision: scene.state.presetRevision, error: result.error} : editorSnapshot();
    },
    dispose() {
      if (disposed) return;
      disposed = true;
      try { scene.setMotion(false); } catch (_) {}
      for (const canvas of document.querySelectorAll("canvas")) {
        try {
          const gl = canvas.getContext("webgl2") || canvas.getContext("webgl");
          gl?.getExtension("WEBGL_lose_context")?.loseContext();
        } catch (_) {}
        canvas.remove();
      }
      window.aquariumStudy = undefined;
      window.idleScreenScene = undefined;
    },
    setFrameRateCap(fps) {
      if (typeof fps !== "number" || !Number.isFinite(fps) || fps < 1) throw new TypeError("Frame rate cap must be a positive number");
      scene.setFrameRateCap(fps);
    },
    setRasterCeiling(height) {
      if (![648, 864, 1080].includes(height)) throw new TypeError("Unsupported raster height");
      scene.setRasterCeiling(height);
    },
    setAnimating(active) {
      if (typeof active !== "boolean") throw new TypeError("Animation state must be a boolean");
      scene.setMotion(active);
    }
  });
})();
