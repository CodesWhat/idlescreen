import Foundation

final class KeyboardGameResources {
  static let bundle = Bundle(for: KeyboardGameResources.self)
}

struct KeyboardGamePicture: Equatable {
  let word: String

  static let words = [
    "ANT", "APE", "AXE", "BAG", "BAT", "BED", "BEE", "BIB", "BOX", "BUS",
    "CAN", "CAR", "CAT", "COW", "CUP", "DOG", "EGG", "EYE", "FAN", "FOX",
    "GEM", "HAT", "HEN", "JAR", "JET", "KEY", "LOG", "MOP", "OWL", "PAN",
    "PIE", "PIG", "RAT", "SAW", "SUB", "SUN", "TIE", "TOP", "TUB", "VAN",
  ].map(Self.init)

  static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
  static let groups = ["SATPIN", "MDGOCK", "EURHBFL", "JVWXYZQ"].map {
    $0.map(String.init)
  }

  static let letterPictures = Dictionary(
    uniqueKeysWithValues: zip(
      alphabet,
      [
        "APPLE", "BALL", "CAT", "DOG", "EGG", "FISH", "GOAT", "HAT", "IGLOO", "JET", "KEY",
        "LION", "MOON", "NEST", "OWL", "PIG", "QUEEN", "RABBIT", "SUN", "TREE", "UMBRELLA",
        "VOLCANO", "WHALE", "FOX", "YOYO", "ZEBRA",
      ].map(Self.init)))

  static let wordsByName = Dictionary(uniqueKeysWithValues: words.map { ($0.word, $0) })

  var url: URL? {
    KeyboardGameResources.bundle.url(
      forResource: word.lowercased(), withExtension: "json", subdirectory: "Meshes")
  }

  var spokenName: String { word.capitalized }
}
