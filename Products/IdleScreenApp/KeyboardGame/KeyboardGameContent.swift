import Foundation

struct KeyboardGamePicture: Equatable {
  let word: String
  let emoji: String

  init(_ word: String, _ emoji: String) {
    self.word = word
    self.emoji = emoji
  }

  static let words: [Self] = [
    .init("ANT", "🐜"), .init("APE", "🦍"), .init("AXE", "🪓"), .init("BAG", "👜"),
    .init("BAT", "🦇"), .init("BED", "🛏️"), .init("BEE", "🐝"), .init("BOX", "📦"),
    .init("BUS", "🚌"), .init("CAR", "🚗"), .init("CAT", "🐈"), .init("COW", "🐄"),
    .init("CUP", "🥤"), .init("DOG", "🐕"), .init("EAR", "👂"), .init("EGG", "🥚"),
    .init("FAN", "🪭"), .init("FLY", "🪰"), .init("FOX", "🦊"), .init("GEM", "💎"),
    .init("HAT", "🎩"), .init("HEN", "🐔"), .init("ICE", "🧊"), .init("JET", "✈️"),
    .init("KEY", "🔑"), .init("LEG", "🦵"), .init("LIP", "👄"), .init("LOG", "🪵"),
    .init("MAP", "🗺️"), .init("NET", "🥅"), .init("NUT", "🥜"), .init("OWL", "🦉"),
    .init("PEN", "🖊️"), .init("PIE", "🥧"), .init("PIG", "🐖"), .init("RAM", "🐏"),
    .init("RAT", "🐀"), .init("SUN", "☀️"), .init("WEB", "🕸️"), .init("SAW", "🪚"),
  ]

  static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
  static let groups = ["SATPIN", "MDGOCK", "EURHBFL", "JVWXYZQ"].map {
    $0.map(String.init)
  }

  static let letterPictures: [String: Self] = Dictionary(
    uniqueKeysWithValues: zip(
      alphabet,
      [
        Self("APPLE", "🍎"), Self("BALL", "⚽"), Self("CAT", "🐈"), Self("DOG", "🐕"),
        Self("EGG", "🥚"), Self("FISH", "🐟"), Self("GOAT", "🐐"), Self("HAT", "🎩"),
        Self("ICE", "🧊"), Self("JET", "✈️"), Self("KEY", "🔑"), Self("LION", "🦁"),
        Self("MOON", "🌙"), Self("NEST", "🪺"), Self("OWL", "🦉"), Self("PIG", "🐖"),
        Self("QUEEN", "👸"), Self("RABBIT", "🐇"), Self("SUN", "☀️"), Self("TREE", "🌳"),
        Self("UMBRELLA", "☂️"), Self("VIOLIN", "🎻"), Self("WHALE", "🐋"), Self("FOX", "🦊"),
        Self("YARN", "🧶"), Self("ZEBRA", "🦓"),
      ]))

  static let wordsByName = Dictionary(uniqueKeysWithValues: words.map { ($0.word, $0) })

  var spokenName: String { word.capitalized }
}
