import Foundation

struct SavedMac: Codable, Identifiable, Equatable {
  let pairing: Pairing
  var host = ""
  var nickname = ""
  var id: UUID { pairing.id }
  var name: String { nickname.isEmpty ? host : nickname }
  var fallback: String { "Mac · " + id.uuidString.prefix(6) }
}

struct PairedMacs: Codable, Equatable {
  private(set) var entries: [SavedMac] = []
  private(set) var selectedID: UUID?
  var selected: SavedMac? { entries.first { $0.id == selectedID } }

  // Read the original single pairing in place. The first edit atomically
  // replaces it with the full list in the same device-only Keychain item.
  static func load(_ data: Data?) throws -> Self {
    guard let data else { return Self() }
    let decoder = JSONDecoder()
    if let old = try? decoder.decode(Pairing.self, from: data) {
      var list = Self()
      list.add(old)
      return list
    }
    return try decoder.decode(Self.self, from: data)
  }

  func label(for mac: SavedMac) -> String {
    guard !mac.name.isEmpty else { return mac.fallback }
    if entries.contains(where: { $0.id != mac.id && $0.name == mac.name }) {
      return mac.name + " · " + mac.id.uuidString.prefix(6)
    }
    return mac.name
  }

  mutating func add(_ pairing: Pairing) {
    if let i = entries.firstIndex(where: { $0.id == pairing.id }) {
      if entries[i].pairing != pairing { entries[i] = SavedMac(pairing: pairing) }
    } else {
      entries.append(SavedMac(pairing: pairing))
    }
    selectedID = pairing.id
  }

  mutating func select(_ id: UUID) {
    if entries.contains(where: { $0.id == id }) { selectedID = id }
  }

  mutating func forget(_ id: UUID) {
    entries.removeAll { $0.id == id }
    if selectedID == id { selectedID = nil }
  }

  mutating func rename(_ id: UUID, to value: String) {
    guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
    entries[i].nickname = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
  }

  mutating func learnHost(_ value: String) {
    guard let i = entries.firstIndex(where: { $0.id == selectedID }) else { return }
    entries[i].host = String(value.prefix(128))
  }
}
