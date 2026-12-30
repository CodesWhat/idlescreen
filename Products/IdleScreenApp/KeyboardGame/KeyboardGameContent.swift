import Foundation

final class KeyboardGameResources {
  static let bundle = Bundle(for: KeyboardGameResources.self)
}

struct KeyboardGamePicture: Equatable {
  let word: String

  static let words = [
    "ANT", "APE", "AXE", "BAG", "BAT", "BED", "BEE", "BOX", "BUS", "CAR",
    "CAT", "COW", "CUP", "DOG", "EAR", "EGG", "FAN", "FLY", "FOX", "GEM",
    "HAT", "HEN", "ICE", "JET", "KEY", "LOG", "MAP", "MOP", "NET", "NUT",
    "OWL", "PEN", "PIE", "PIG", "RAM", "RAT", "SAW", "SUN", "TUB", "WEB",
  ].map(Self.init)

  static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
  static let groups = ["SATPIN", "MDGOCK", "EURHBFL", "JVWXYZQ"].map {
    $0.map(String.init)
  }

  static let letterPictures = Dictionary(
    uniqueKeysWithValues: zip(
      alphabet,
      [
        "APPLE", "BALL", "CAT", "DOG", "EGG", "FISH", "GOAT", "HAT", "ICE", "JET", "KEY",
        "LION", "MOON", "NEST", "OWL", "PIG", "QUEEN", "RABBIT", "SUN", "TREE", "UMBRELLA",
        "VIOLIN", "WHALE", "FOX", "YARN", "ZEBRA",
      ].map(Self.init)))

  static let wordsByName = Dictionary(uniqueKeysWithValues: words.map { ($0.word, $0) })

  var url: URL? {
    KeyboardGameResources.bundle.url(
      forResource: word.lowercased(), withExtension: "webp", subdirectory: "Pictures")
  }

  var spokenName: String { word.capitalized }
}
