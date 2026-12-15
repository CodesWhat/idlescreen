import Testing

@testable import IdleScreenCore

@Suite("Scene library partition")
struct SceneLibraryCoreTests {
  @Test("more glyphs exclude every family and featured glyph")
  func moreGlyphsExcludeOtherGroups() {
    for entry in IdleScreenSceneLibrary.moreGlyphs {
      #expect(!IdleScreenSceneLibrary.families.contains(entry))
      #expect(!IdleScreenSceneLibrary.featuredGlyphs.contains(entry))
    }
  }

  @Test("families, featured and more glyphs cover every pattern exactly once")
  func groupsPartitionEveryPattern() {
    let entries =
      IdleScreenSceneLibrary.families + IdleScreenSceneLibrary.featuredGlyphs
      + IdleScreenSceneLibrary.moreGlyphs
    let patterns = entries.compactMap { entry -> IdleScreenCreativePattern? in
      if case .pattern(let pattern) = entry { pattern } else { nil }
    }
    #expect(entries.count == IdleScreenCreativePattern.allCases.count + 1)
    #expect(entries.filter { $0 == .camera }.count == 1)
    #expect(patterns.count == IdleScreenCreativePattern.allCases.count)
    #expect(Set(patterns) == Set(IdleScreenCreativePattern.allCases))
  }

  @Test("camera source selects the camera entry for any pattern")
  func cameraSelection() {
    for pattern in IdleScreenCreativePattern.allCases {
      #expect(IdleScreenSceneLibrary.selection(source: .camera, pattern: pattern) == .camera)
    }
  }

  @Test("every non-camera source selects the pattern entry")
  func nonCameraSelection() {
    for source in IdleScreenSource.allCases where source != .camera {
      for pattern in IdleScreenCreativePattern.allCases {
        #expect(
          IdleScreenSceneLibrary.selection(source: source, pattern: pattern) == .pattern(pattern))
      }
    }
  }
}
