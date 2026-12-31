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
        "VOLCANO", "WHALE", "X-RAY", "YOYO", "ZEBRA",
      ].map(Self.init)))

  static let examples: [String: [Self]] = {
    let extra = [
      "DRUM", "DONUT", "EAR", "GRAPES", "HOUSE", "ICE", "INK", "JUICE", "KITE", "KING",
      "LEAF", "MUG", "MAP", "NET", "NUT", "ORANGE", "OVEN", "QUILT", "QUILL", "RING", "UNICORN",
      "UFO", "VASE", "WATCH", "WAGON", "XYLOPHONE", "YARN", "YACHT", "ZIPPER", "ZOO",
    ].map(Self.init)
    var result = letterPictures.mapValues { [$0] }
    for picture in words + extra {
      let initial = String(picture.word.prefix(1))
      if letterPictures[initial] != picture {
        result[initial, default: []].append(picture)
      }
    }
    result["X", default: []] += ["T-REX", "BOX", "FOX"].map(Self.init)
    return result
  }()

  func introduction(for letter: String) -> String {
    let name =
      switch word {
      case "X-RAY", "T-REX": spokenName
      case "UFO": word
      default: word.lowercased()
      }
    if letter == "X", word.hasSuffix("X") { return "X is in \(name)!" }
    return "\(letter) is for \(name)!"
  }

  static let wordsByName = Dictionary(uniqueKeysWithValues: words.map { ($0.word, $0) })

  var url: URL? {
    KeyboardGameResources.bundle.url(
      forResource: word.lowercased(), withExtension: "json", subdirectory: "Meshes")
  }

  var spokenName: String {
    switch word {
    case "X-RAY": "X-ray"
    case "T-REX": "T. rex"
    default: word.capitalized
    }
  }
}
