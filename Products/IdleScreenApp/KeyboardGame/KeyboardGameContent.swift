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

  static let examples: [String: [Self]] = [
    "A": ["APPLE", "ANT", "AIRPLANE", "ALLIGATOR", "AVOCADO", "AMBULANCE", "AXE", "ARMADILLO"],
    "B": [
      "BALL", "BUS", "BEE", "BANANA", "BED", "BOOK", "BAG", "BAT", "BOX", "BOAT", "BICYCLE",
      "BALLOON",
      "BUTTERFLY", "BEAR",
    ],
    "C": [
      "CAT", "CAR", "COW", "COOKIE", "CARROT", "CORN", "CATERPILLAR", "CAMEL", "CLOCK", "CRAB",
    ],
    "D": [
      "DOG", "DUCK", "DRUM", "DOOR", "DONUT", "DINOSAUR", "DICE", "DRAGON", "DOLPHIN", "DRAGONFLY",
      "DIAMOND", "DONKEY", "DOCTOR", "DENTIST", "DOLL",
    ],
    "E": [
      "EGG", "ELEPHANT", "EAR", "ELBOW", "EGGPLANT", "EAGLE", "EYE", "ENGINE", "ERASER", "ELF",
      "EASEL", "EXCAVATOR",
    ],
    "F": [
      "FISH", "FOX", "FROG", "FORK", "FAN", "FLOWER", "FOOTBALL", "FIRE TRUCK", "FLAMINGO",
      "FINGER", "FRIES", "FIREFIGHTER", "FIRE", "FLASHLIGHT", "FOSSIL",
    ],
    "G": ["GOAT", "GRAPES", "GUITAR", "GLASSES", "GHOST", "GRASSHOPPER", "GEM", "GIRAFFE"],
    "H": ["HAT", "HOUSE", "HEART", "HAMMER", "HIPPO", "HAMBURGER", "HOT DOG", "HEDGEHOG"],
    "I": ["IGLOO", "INK", "ICE", "IGUANA", "ICE CREAM", "ISLAND", "IRON", "ICEBERG"],
    "J": [
      "JET", "JUICE", "JAR", "JELLYFISH", "JACKET", "JEANS", "JAGUAR", "JOYSTICK", "JELLYBEANS",
      "JUG",
    ],
    "K": [
      "KEY", "KITE", "KING", "KANGAROO", "KOALA", "KEYBOARD", "KIWI", "KETCHUP", "KAZOO", "KNEE",
    ],
    "L": ["LION", "LEAF", "LEMON", "LOG", "LADDER", "LADYBUG", "LOBSTER", "LIGHTHOUSE"],
    "M": ["MOON", "MOP", "MUG", "MAP", "MUSHROOM", "MAGNET", "MAILBOX", "MANGO", "MOTORCYCLE"],
    "N": ["NEST", "NET", "NOSE", "NAIL", "NEEDLE", "NEWSPAPER", "NACHOS", "NARWHAL", "NURSE"],
    "O": [
      "OWL", "ORANGE", "OCTOPUS", "OVEN", "ONION", "OTTER", "OSTRICH", "OLIVE", "ORCA", "OYSTER",
    ],
    "P": ["PIG", "PIE", "PIZZA", "PENCIL", "PENGUIN", "PANDA", "POPCORN", "PINEAPPLE"],
    "Q": [
      "QUEEN", "QUILT", "QUESTION MARK", "QUILL", "QUARTER", "QUAIL", "QUAD BIKE", "QUESADILLA",
      "QUETZAL", "QUIZ", "QUIET", "QUARTERBACK",
    ],
    "R": ["RABBIT", "RING", "ROBOT", "ROCKET", "RAT", "RHINO", "RACCOON", "RULER", "RASPBERRY"],
    "S": [
      "SUN", "SOCK", "SNAKE", "STAR", "SPOON", "SPIDER", "SAW", "SUB", "STRAWBERRY", "SEASHELL",
    ],
    "T": ["TREE", "TRUCK", "TURTLE", "TRAIN", "TOOTH", "TACO", "TIE", "TUB", "TOP", "TRACTOR"],
    "U": ["UMBRELLA", "UNICORN", "UFO", "UNICYCLE", "UNDERWEAR", "UTENSILS", "UMPIRE", "UKULELE"],
    "V": [
      "VOLCANO", "VAN", "VIOLIN", "VASE", "VEST", "VACUUM", "VAMPIRE", "VET", "VEGETABLES",
      "VULTURE",
    ],
    "W": [
      "WHALE", "WATCH", "WAGON", "WATERMELON", "WAFFLE", "WEB", "WHEEL", "WALRUS", "WOODPECKER",
    ],
    "X": [
      "X-RAY", "XYLOPHONE", "X-RAY FISH", "X'S AND O'S", "XIAOLONGBAO", "XOLO", "XENOPS", "XERUS",
    ],
    "Y": ["YOYO", "YARN", "YOGURT", "YAK", "YOLK", "YETI", "YOGA MAT", "YURT"],
    "Z": ["ZEBRA", "ZIPPER", "ZOO", "ZERO", "ZIGZAG", "ZUCCHINI", "ZOMBIE", "ZOOKEEPER"],
  ].mapValues { $0.map(Self.init) }

  static let letterPictures = examples.compactMapValues(\.first)
  static let wordsByName = Dictionary(uniqueKeysWithValues: words.map { ($0.word, $0) })

  struct Practice: Equatable {
    var capitals: Set<String> = []
    var lowercase: Set<String> = []

    func pictures(for letter: String) -> ArraySlice<KeyboardGamePicture> {
      let pictures = examples[letter] ?? []
      let upper = capitals.contains(letter)
      let lower = lowercase.contains(letter)
      if upper && lower { return pictures[...] }
      // X has fewer familiar examples. Keep the uncommon animal names for later.
      if upper || lower { return pictures.prefix(letter == "X" ? 4 : 6) }
      return pictures.prefix(letter == "X" ? 2 : 3)
    }
  }

  func introduction(for letter: String) -> String {
    let name =
      switch word {
      case "X-RAY", "X-RAY FISH", "X'S AND O'S", "UFO": spokenName
      default: word.lowercased()
      }
    return "\(letter) is for \(name)!"
  }

  var url: URL? {
    let name = word.lowercased().replacingOccurrences(of: "'", with: "")
      .replacingOccurrences(of: " ", with: "-")
    return KeyboardGameResources.bundle.url(
      forResource: name, withExtension: "json", subdirectory: "Meshes")
  }

  var spokenName: String {
    switch word {
    case "X-RAY": "X-ray"
    case "X-RAY FISH": "X-ray fish"
    case "X'S AND O'S": "X's and O's"
    case "UFO": word
    default: word.capitalized
    }
  }
}
