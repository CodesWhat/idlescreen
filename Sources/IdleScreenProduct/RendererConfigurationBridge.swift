import Foundation
import IdleScreenCore
import IdleScreenDisplay
import IdleScreenRenderer

/// The single product-edge mapping used by the Studio and screen saver. Core
/// owns persistence, Renderer owns execution, and this source is compiled into
/// both hosts so neither can silently omit a new visual setting.
enum IdleScreenRendererConfigurationBridge {
  static func configuration(
    for configuration: IdleScreenConfiguration,
    assignment: DisplaySceneAssignment?,
    agentPresentations: [IdleScreenAgentOverlayPresentation] = [],
    reduceMotion: Bool = false
  ) -> IdleScreenRendererConfiguration {
    let creative = configuration.creative
    let settings = creative.settings
    let materials = configuration.materials.normalized
    let viewport = assignment?.viewport?.normalizedFrame
    let sceneBrightness: Double
    switch assignment?.role {
    case .quiet(.black): sceneBrightness = 0
    case .quiet(.subdued): sceneBrightness = 0.18
    case .none, .panorama, .independent, .focus:
      sceneBrightness = 1
    }
    return IdleScreenRendererConfiguration(
      glyphScale: configuration.appearance.glyphScale,
      contrast: configuration.appearance.contrast,
      palette: configuration.appearance.palette,
      patternRawValue: creative.pattern.rawValue,
      cameraIsMirrored: configuration.camera.isMirrored,
      cameraTreatment: {
        switch creative.cameraStyle {
        case .classic: return .classic
        case .contour: return .contour
        case .relief: return .relief
        case .negative: return .negative
        }
      }(),
      proceduralSettings: IdleScreenProceduralPatternSettings(
        speed: settings.speed,
        scale: settings.scale,
        intensity: settings.intensity,
        trailing: settings.trailing,
        autoCycleInterval: settings.autoCycleInterval,
        matrixTrailLength: settings.matrixTrailLength,
        rainbowAmplitude: settings.rainbowAmplitude,
        fireDecay: settings.fireDecay,
        qualityLevel: settings.qualityLevel,
        autoCyclePatterns: settings.autoCyclePatterns.map(\.rawValue)
      ),
      viewport: viewport.map {
        .init(x: $0.x, y: $0.y, width: $0.width, height: $0.height)
      } ?? .full,
      sceneSeed: assignment?.scene?.seed ?? 0,
      sceneBrightness: sceneBrightness,
      pixelMaterialsSettings: .init(
        material: IdleScreenRenderedMaterial(
          rawValue: materials.material.rawValue
        ) ?? .water,
        terrainStyle: IdleScreenPixelTerrainStyle(
          rawValue: materials.terrainFamily.rawValue
        ) ?? .watershed,
        seed: materials.seed,
        basinCount: materials.basinCount,
        basinDepth: materials.basinDepth,
        minimumBasinCapacity: materials.minimumBasinCapacity,
        channelConnectivity: materials.channelConnectivity,
        channelWidth: materials.channelWidth,
        rockRatio: materials.rockRatio,
        soilRatio: materials.soilRatio,
        emitterCount: materials.emitterCount,
        emitterPosition: materials.emitterPosition,
        emitterWidth: materials.emitterWidth,
        emitterRate: materials.emitterRate,
        gravity: materials.gravity,
        cellScale: materials.cellScale,
        waterLateralFlow: materials.waterLateralFlow,
        waterEqualization: materials.waterEqualization,
        waterPressure: materials.waterPressure,
        spillRate: materials.spillRate,
        drainRate: materials.drainRate,
        evaporationRate: materials.evaporationRate,
        obstacleDensity: materials.obstacleDensity,
        paletteRawValue: materials.palette.rawValue,
        persistence: materials.persistence,
        outerBoundaryBehavior: IdleScreenPixelBoundaryBehavior(
          rawValue: configuration.display.outerBoundaryBehavior.rawValue
        ) ?? .wall,
        phaseDurations: .init(
          quiet: materials.phaseDurations.quiet,
          filling: materials.phaseDurations.filling,
          settled: materials.phaseDurations.settled,
          draining: materials.phaseDurations.draining
        ),
        regenerationCadence: materials.regenerationCadence
      ),
      agentSprites: agentSprites(
        from: agentPresentations,
        reduceMotion: reduceMotion
      ),
      framing: IdleScreenRendererFraming(rawValue: creative.framing.rawValue) ?? .none,
      demoScrollerPhrase: creative.pattern == .demoScroller
        ? IdleScreenCreativeSettings.sanitizedScrollerPhrase(settings.scrollerPhrase) : nil,
      reduceMotion: reduceMotion
    )
  }

  /// Maps presentation-policy output to scene sprites. Every gate (expiry,
  /// quiet hours, enablement, hidden style, display destination) has already
  /// run in `IdleScreenAgentPresentationPolicy`; this only translates.
  static func agentSprites(
    from presentations: [IdleScreenAgentOverlayPresentation],
    reduceMotion: Bool
  ) -> [IdleScreenAgentSprite] {
    presentations.compactMap { presentation in
      guard let startedAt = presentation.startedAt else { return nil }
      let state: IdleScreenAgentSpriteState
      switch presentation.state {
      case .working: state = .working
      case .needsAttention: state = .needsAttention
      case .done: state = .done
      case .error: state = .error
      case .idle: return nil
      }
      return IdleScreenAgentSprite(
        kind: presentation.provider == .claude ? .claude : .codex,
        state: state,
        startedAt: startedAt,
        reduceMotion: reduceMotion
      )
    }
  }
}

extension IdleScreenTankPresentation {
  func presentation(
    isPrimary: Bool, isFocus: Bool = false,
    agents: IdleScreenAgentIntegrationConfiguration = .default,
    activity: [IdleScreenAgentOverlayPresentation] = [], at date: Date = Date()
  ) -> IdleScreenAquariumWebSurface.Presentation {
    let layout = resolvedHabitat(isPrimary: isPrimary)
    let components = Calendar.current.dateComponents([.hour, .minute], from: date)
    let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
    let visible = IdleScreenAgentPresentationPolicy.isVisible(
      destination: agents.displayDestination, display: .init(isPrimary: isPrimary, isFocus: isFocus)
    )
    func resident(_ provider: IdleScreenAgentProvider) -> String {
      guard visible, agents.isEnabled(for: provider),
        agents.quietHours?.contains(minuteOfDay: minute) != true
      else { return "off" }
      return activity.first { $0.provider == provider && $0.expiresAt > date }?.state.rawValue
        ?? "idle"
    }
    return .init(
      view: resolvedView(isPrimary: isPrimary).rawValue,
      lighting: lighting.rawValue, shrimpID: shrimpID,
      room: layout.room.rawValue, shape: layout.shape.rawValue, size: layout.size.rawValue,
      scene: layout.scene.rawValue, crab: resident(.claude), jelly: resident(.codex))
  }
}
