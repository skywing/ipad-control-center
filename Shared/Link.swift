import CryptoKit
import Foundation
import Network
import Security

struct Pairing: Codable, Equatable {
  static let service = "_ipadcc._tcp"
  var id = UUID()
  var secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
  var name: String { "ICC-" + id.uuidString }
  var endpoint: NWEndpoint {
    .service(name: name, type: Self.service, domain: "local.", interface: nil)
  }
  var code: String { "ICC1." + id.uuidString + "." + secret.base64EncodedString() }
  static func parse(_ text: String) -> Self? {
    let p = text.components(separatedBy: ".")
    guard p.count == 3, p[0] == "ICC1", let id = UUID(uuidString: p[1]),
      let key = Data(base64Encoded: p[2]), key.count == 32
    else { return nil }
    return Self(id: id, secret: key)
  }

  // Bonjour publishes only the random service name. The secret travels by camera.
  var parameters: NWParameters { Self.parameters(secret: secret, identityName: name) }

  static func parameters(secret: Data, identityName: String) -> NWParameters {
    parameters(credentials: [(secret, identityName)])
  }

  static func parameters(credentials: [(Data, String)]) -> NWParameters {
    let tls = NWProtocolTLS.Options()
    let opts = tls.securityProtocolOptions
    for (secret, identityName) in credentials {
      let key = secret.withUnsafeBytes { DispatchData(bytes: $0) }
      let identity = Data(identityName.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
      sec_protocol_options_add_pre_shared_key(
        opts, key as __DispatchData, identity as __DispatchData)
    }
    sec_protocol_options_set_min_tls_protocol_version(opts, .TLSv12)
    sec_protocol_options_set_max_tls_protocol_version(opts, .TLSv12)
    sec_protocol_options_add_tls_ciphersuite(opts, SSLCipherSuite(TLS_PSK_WITH_AES_128_GCM_SHA256))
    let tcp = NWProtocolTCP.Options()
    tcp.connectionTimeout = 8
    let params = NWParameters(tls: tls, tcp: tcp)
    return params
  }
}

enum Vault {
  private static func query(_ account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Bundle.main.bundleIdentifier ?? "dev.skywing.ipadcc",
      kSecAttrAccount as String: account,
    ]
  }
  static func read() throws -> Pairing? {
    guard let data = try readData(account: "companion-v1") else { return nil }
    return try JSONDecoder().decode(Pairing.self, from: data)
  }
  static func save(_ pair: Pairing?) throws {
    try saveData(pair.map { try JSONEncoder().encode($0) }, account: "companion-v1")
  }
  static func readData(account: String) throws -> Data? {
    var q = query(account)
    q[kSecReturnData as String] = true
    var item: CFTypeRef?
    let result = SecItemCopyMatching(q as CFDictionary, &item)
    if result == errSecItemNotFound { return nil }
    guard result == errSecSuccess, let data = item as? Data else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(result))
    }
    return data
  }
  static func saveData(_ data: Data?, account: String) throws {
    let query = query(account)
    var result: OSStatus
    if let data {
      let attrs =
        [
          kSecValueData as String: data,
          kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ] as [String: Any]
      result = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
      if result == errSecItemNotFound {
        result = SecItemAdd(query.merging(attrs) { $1 } as CFDictionary, nil)
      }
    } else {
      result = SecItemDelete(query as CFDictionary)
      if result == errSecItemNotFound { return }
    }
    guard result == errSecSuccess else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(result))
    }
  }
}

// All state and callbacks run on the main queue.
final class Link {
  private let connection: NWConnection
  var ready: () -> Void = {}
  var received: (Packet) -> Void = { _ in }
  var ended: () -> Void = {}
  private var lastRead = Date()
  private var timer: Timer?
  private var closed = false
  init(_ connection: NWConnection) { self.connection = connection }
  func start() {
    connection.stateUpdateHandler = { [weak self] state in
      guard let self, !self.closed else { return }
      switch state {
      case .ready:
        self.receive()
        self.ready()
      case .waiting, .cancelled, .failed: self.stop()
      default: break
      }
    }
    timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
      if let self, Date().timeIntervalSince(self.lastRead) > 15 { self.stop() }
    }
    connection.start(queue: .main)
  }
  func stop() {
    guard !closed else { return }
    closed = true
    timer?.invalidate()
    connection.cancel()
    ended()
  }
  func send(_ packet: Packet) {
    guard !closed, let data = try? JSONEncoder().encode(packet) else { return }
    guard data.count <= 1_048_576 else {
      stop()
      return
    }
    var size = UInt32(data.count).bigEndian
    let frame = withUnsafeBytes(of: &size) { Data($0) } + data
    connection.send(
      content: frame,
      completion: .contentProcessed { [weak self] error in if error != nil { self?.stop() } })
  }
  private func receive() {
    read(4) { link, header in
      let count = Int(header.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) })
      guard (1...1_048_576).contains(count) else {
        link.stop()
        return
      }
      link.read(count) { link, data in
        guard let packet = try? JSONDecoder().decode(Packet.self, from: data) else {
          link.stop()
          return
        }
        link.lastRead = Date()
        link.received(packet)
        if !link.closed { link.receive() }
      }
    }
  }
  private func read(_ count: Int, then: @escaping (Link, Data) -> Void) {
    connection.receive(minimumIncompleteLength: count, maximumLength: count) {
      [weak self] data, _, _, error in
      guard let self, !self.closed else { return }
      guard error == nil, let data, data.count == count else {
        self.stop()
        return
      }
      then(self, data)
    }
  }
}
