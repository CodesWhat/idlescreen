import Foundation
import Testing
import simd

@Suite("Keyboard game meshes")
struct KeyboardGameMeshTests {
  typealias Renderer = KeyboardGameRenderer

  private struct Model: Codable {
    var vertices: [SIMD3<Int32>]
    var faces: [SIMD3<Int32>]
    var colors: [Int]
    var eyes: [[Int]]
    var yaw, pitch: Float

    var closed: Bool {
      var directed = Set<SIMD2<Int32>>()
      for triangle in faces {
        let a = SIMD3<Float>(vertices[Int(triangle.x)])
        let b = SIMD3<Float>(vertices[Int(triangle.y)])
        let c = SIMD3<Float>(vertices[Int(triangle.z)])
        guard cross(b - a, c - a) != .zero else { return false }
        for i in 0..<3 {
          let edge = SIMD2(triangle[i], triangle[(i + 1) % 3])
          guard directed.insert(edge).inserted else { return false }
        }
      }
      return directed.allSatisfy { directed.contains(SIMD2($0.y, $0.x)) }
    }
  }

  private let facesWithEyes: Set<String> = [
    "ALLIGATOR", "ANT", "APE", "ARMADILLO", "BAT", "BEAR", "BEE", "BUTTERFLY", "CAMEL", "CAT",
    "CATERPILLAR", "COW", "CRAB", "DENTIST", "DINOSAUR", "DOCTOR", "DOG", "DOLL", "DOLPHIN",
    "DONKEY", "DRAGON", "DRAGONFLY", "DUCK", "EAGLE", "ELEPHANT", "ELF", "FIREFIGHTER", "FISH",
    "FLAMINGO", "FOX", "FROG", "GHOST", "GIRAFFE", "GOAT", "GRASSHOPPER", "HEDGEHOG", "HEN",
    "HIPPO", "IGUANA", "JAGUAR", "KANGAROO", "KING", "KOALA", "LADYBUG", "LION", "LOBSTER",
    "NARWHAL", "NURSE", "OCTOPUS", "ORCA", "OSTRICH", "OTTER", "OWL", "PANDA", "PENGUIN", "PIG",
    "QUAIL", "QUARTERBACK", "QUEEN", "QUETZAL", "QUIET", "RABBIT", "RACCOON", "RAT", "RHINO",
    "ROBOT", "SNAKE", "SPIDER", "TURTLE", "UMPIRE", "UNICORN", "VAMPIRE", "VET", "VULTURE",
    "WALRUS", "WHALE", "WOODPECKER", "XENOPS", "XERUS", "XOLO", "YAK", "YETI", "ZEBRA", "ZOMBIE",
    "ZOOKEEPER",
  ]

  @Test func pigAndVolcanoKeepDistinctMaterialsWhileTurning() throws {
    let brown = Set(Renderer.inks[8].prefix(4))
    let lava = Set(Renderer.inks[14].prefix(4))
    let pink = Set((Renderer.inks[9] + Renderer.inks[10]))
    for word in ["PIG", "VOLCANO"] {
      let url = try #require(KeyboardGamePicture(word: word).url)
      let mesh = try Renderer.Mesh(data: Data(contentsOf: url))
      for angle in [-KeyboardGameBoard.swing, 0, KeyboardGameBoard.swing, .pi / 2, .pi] {
        let frame = Renderer.render(mesh, angle: angle)
        let visible = frame.pixels.filter { $0 != 0xff00_0000 }
        if word == "PIG" {
          #expect(visible.count(where: pink.contains) * 4 > visible.count * 3)
        } else {
          let base = frame.pixels.suffix(frame.width * frame.height / 4).filter {
            $0 != 0xff00_0000
          }
          #expect(!base.isEmpty && base.allSatisfy(brown.contains))
          #expect(visible.count(where: brown.contains) * 2 > visible.count)
          #expect(visible.count(where: lava.contains) > 50)
        }
      }
    }
  }

  @Test func wheelsAndCabDetailsStayVisibleOnBothSides() throws {
    for (word, materials) in [
      ("TRAIN", [5, 11, 4]), ("TRUCK", [5, 16]), ("TRACTOR", [5, 11]), ("VACUUM", [5]),
    ] {
      let url = try #require(KeyboardGamePicture(word: word).url)
      let mesh = try Renderer.Mesh(data: Data(contentsOf: url))
      let left = Renderer.render(mesh, angle: -mesh.yaw)
      let right = Renderer.render(mesh, angle: .pi - mesh.yaw)
      for material in materials {
        let shades = Set(Renderer.inks[material].prefix(4))
        let a = left.pixels.count(where: shades.contains)
        let b = right.pixels.count(where: shades.contains)
        #expect(
          min(a, b) * 100 > max(a, b) * 95, "\(word) material \(material) covers \(a) vs \(b)")
      }
    }
  }

  @Test func diamondStaysCenteredAboveTheBandAsTheRingTurns() throws {
    let url = try #require(KeyboardGamePicture(word: "RING").url)
    let mesh = try Renderer.Mesh(data: Data(contentsOf: url))
    let stone = Set(Renderer.inks[0].prefix(4) + Renderer.inks[16].prefix(4))
    let gold = Set(Renderer.inks[11].prefix(4))
    for step in 0..<24 {
      let frame = Renderer.render(mesh, angle: Float(step) * .pi / 12, width: 74, height: 64)
      let diamond = frame.pixels.indices.filter { stone.contains(frame.pixels[$0]) }
      let band = frame.pixels.indices.filter { gold.contains(frame.pixels[$0]) }
      let center = frame.width - 1
      for part in [diamond, band] {
        let columns = part.map { $0 % frame.width }
        let left = try #require(columns.min())
        let right = try #require(columns.max())
        #expect(abs(left + right - center) <= 2)
      }
      #expect(diamond.count > 80 && band.count > 90)
      if step == 0 {
        #expect(
          frame.pixels[(frame.height * 7 / 12) * frame.width + frame.width / 2] == 0xff00_0000)
      }
    }
  }

  @Test func iceBlendsBlueLayersAndKeepsWhiteHighlightsOpaque() throws {
    let url = try #require(KeyboardGamePicture(word: "ICE").url)
    let data = try Data(contentsOf: url)
    let mesh = try Renderer.Mesh(data: data)
    var raw = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let material = try #require(raw["translucency"] as? [String: Int])
    #expect(material == ["ink": 4, "opacity": 77])
    let frame = Renderer.render(mesh, angle: 0, width: 122, height: 100)
    // Blue over black, blue over a lighter face, and an unobscured white top.
    #expect(frame.pixels.contains(0xff1e_77c1))
    #expect(frame.pixels.contains(0xff31_9bee))
    #expect(frame.pixels.contains(Renderer.inks[0][3]))

    let faces = try #require(raw["faces"] as? [[Int]])
    let colors = try #require(raw["colors"] as? [Int])
    raw["faces"] = Array(faces.reversed())
    raw["colors"] = Array(colors.reversed())
    let reversed = try Renderer.Mesh(data: JSONSerialization.data(withJSONObject: raw))
    for angle: Float in [0, .pi / 4, .pi / 2, .pi] {
      let original = Renderer.render(mesh, angle: angle, width: 122, height: 100)
      let reordered = Renderer.render(reversed, angle: angle, width: 122, height: 100)
      #expect(original.pixels == reordered.pixels)
    }
    for invalid in [
      ["ink": -1, "opacity": 77], ["ink": 4, "opacity": 0], ["ink": 4, "opacity": 101],
    ] {
      raw["translucency"] = invalid
      let malformed = try JSONSerialization.data(withJSONObject: raw)
      #expect(throws: Renderer.Mesh.Invalid.self) { try Renderer.Mesh(data: malformed) }
    }
  }

  @Test func xRayFilmBlendsBlueWhileBonesAndRimStaySolid() throws {
    let url = try #require(KeyboardGamePicture(word: "X-RAY").url)
    let data = try Data(contentsOf: url)
    let raw = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let material = try #require(raw["translucency"] as? [String: Int])
    #expect(material == ["ink": 7, "opacity": 66])
    let mesh = try Renderer.Mesh(data: data)
    let swing = KeyboardGameBoard.swing
    for angle: Float in [-swing, 0, swing, .pi] {
      let frame = Renderer.render(mesh, angle: angle, width: 122, height: 100)
      // Check the film over black and bone, then the uncovered bone and rim.
      #expect(frame.pixels.count { $0 == 0xff0d_3987 } > 800)
      #expect(frame.pixels.count { $0 == 0xff58_88de } > 25)
      #expect(frame.pixels.count { $0 == Renderer.inks[0][2] } > 100)
      #expect(frame.pixels.count { $0 == Renderer.inks[4][2] } > 100)
    }
  }

  @Test(arguments: [("DRAGONFLY", 57, 1), ("VACUUM", 49, 3)])
  func translucentPartsBlendWhileTheBodyStaysOpaque(
    word: String, opacity: Int, opaqueInk: Int
  ) throws {
    let url = try #require(KeyboardGamePicture(word: word).url)
    let data = try Data(contentsOf: url)
    let raw = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let material = try #require(raw["translucency"] as? [String: Int])
    #expect(material == ["ink": 4, "opacity": opacity])
    let mesh = try Renderer.Mesh(data: data)
    let palette = Set(Renderer.inks.flatMap { $0.prefix(4) }).union([0xff00_0000])
    for angle: Float in [0, .pi / 2, .pi] {
      let frame = Renderer.render(mesh, angle: angle)
      #expect(frame.pixels.contains { !palette.contains($0) })
      #expect(frame.pixels.contains { Renderer.inks[opaqueInk].prefix(4).contains($0) })
    }
  }

  @Test func everyPictureHasADistinctClosedMesh() throws {
    let pictures = KeyboardGamePicture.examples.values.flatMap { $0 }
    let names = Set((pictures + KeyboardGamePicture.words).map(\.word))
    var rendered = Set<[UInt32]>()
    let palette = Set(Renderer.inks.flatMap { $0.prefix(4) }).union([0xff00_0000])
    for word in names.sorted() {
      let url = try #require(KeyboardGamePicture(word: word).url, "Missing mesh for \(word)")
      let data = try Data(contentsOf: url)
      let mesh = try Renderer.Mesh(data: data)
      let model = try JSONDecoder().decode(Model.self, from: data)
      #expect((80...400).contains(model.faces.count), "\(word)")
      #expect(model.closed, "\(word)")
      #expect(model.colors.count == model.faces.count)
      #expect(model.colors.allSatisfy { Renderer.inks.indices.contains($0) })
      #expect(model.eyes.count == (facesWithEyes.contains(word) ? 2 : 0), "\(word)")
      let home = Renderer.render(mesh, angle: 0)
      let distinct = rendered.insert(home.pixels)
      #expect(distinct.inserted, "\(word) repeats another picture")
      #expect(home.pixels == Renderer.render(mesh, angle: 2 * .pi).pixels)
      for angle: Float in [0, -KeyboardGameBoard.swing, KeyboardGameBoard.swing, .pi / 2, .pi] {
        let sample = Renderer.render(mesh, angle: angle)
        let again = Renderer.render(mesh, angle: angle)
        #expect(sample.pixels == again.pixels, "\(word) at \(angle)")
        if ["ICE", "X-RAY", "DRAGONFLY", "VACUUM"].contains(word) {
          #expect(sample.pixels.allSatisfy { ($0 >> 24) == 255 })
        } else {
          #expect(sample.pixels.allSatisfy { palette.contains($0) })
        }
        #expect(sample.pixels.contains { $0 != 0xff00_0000 })
      }
      for eye in model.eyes {
        try verifyEye(eye, word: word, model: model, mesh: mesh)
      }
    }
    #expect(facesWithEyes.isSubset(of: names))
  }

  // Recolour just the pupil. Only pixels that survived the depth test can change.
  private func verifyEye(_ eye: [Int], word: String, model: Model, mesh: Renderer.Mesh) throws {
    var marked = model
    try #require(!eye.isEmpty && eye.allSatisfy { model.colors.indices.contains($0) })
    for face in eye {
      #expect(model.colors[face] == 5)
      marked.colors[face] = 1
    }
    let highlighted = try Renderer.Mesh(data: JSONEncoder().encode(marked))
    let swing = KeyboardGameBoard.swing
    for angle in [-swing, -swing / 2, 0, swing / 2, swing] {
      let a = Renderer.render(mesh, angle: angle, width: 100, height: 86)
      let b = Renderer.render(highlighted, angle: angle, width: 100, height: 86)
      let visible = zip(a.pixels, b.pixels).count { $0 != $1 }
      #expect(visible >= 5, "\(word) pupil at \(angle) covers only \(visible) pixels")
    }
  }
}
