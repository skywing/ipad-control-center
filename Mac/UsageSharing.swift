import AppKit
import Foundation
import SystemConfiguration

// Configuration and Network.framework callbacks live on the main queue.
// Only the serial reader queue touches JSONL files or the reader's cache.
final class UsageSharing: ObservableObject {
  private struct Configuration: Codable {
    var grants: [UsagePeer] = []
    var sources: [UsagePeer] = []
  }
  private let account = "usage-sharing-v1"
  @Published private var config = Configuration()
  @Published private(set) var status: [UUID: String] = [:]
  @Published private(set) var message = ""
  @Published private(set) var testing = false
  private var loaded = false
  private var publishers: [UUID: UsagePublisher] = [:]
  private var pending: UsageFetch?
  private var fetches: [UUID: UsageFetch] = [:]
  private let queue = DispatchQueue(label: "icc.usage", qos: .utility)
  private let reader = UsageReader()
  private var cached: UsageReport?
  private var revision = UUID()
  var changed: () -> Void = {}
  var grants: [UsagePeer] { config.grants }
  var sources: [UsagePeer] { config.sources }
  var address: String {
    if let name = SCDynamicStoreCopyLocalHostName(nil) { return (name as String) + ".local" }
    return ProcessInfo.processInfo.hostName
  }

  init() {
    do {
      if let data = try Vault.readData(account: account) {
        config = try JSONDecoder().decode(Configuration.self, from: data)
      }
      loaded = true
      for grant in grants { publish(grant) }
    } catch { message = "Cannot load usage settings. Allow Keychain access and restart Companion." }
  }

  private func save(_ new: Configuration) -> Bool {
    guard loaded else { return false }
    do {
      try Vault.saveData(try JSONEncoder().encode(new), account: account)
      config = new
      return true
    } catch {
      message = "Could not save usage settings to Keychain."
      return false
    }
  }

  func grantAccess(to label: String) {
    let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
    guard loaded else { return }
    guard !name.isEmpty, name.count <= 60, grants.count < 8 else {
      message = "Enter a name up to 60 characters. Up to eight Macs can be paired."
      return
    }
    guard
      let port = (UInt16(14335)...14342).first(where: { p in !grants.contains { $0.port == p } })
    else { return }
    let grant = UsagePeer(host: address, port: port, label: name)
    var new = config
    new.grants.append(grant)
    guard save(new) else { return }
    publish(grant)
    message = "Copy the code to \(name). Keep it private."
  }

  private func publish(_ grant: UsagePeer) {
    do {
      let publisher = try UsagePublisher(peer: grant)
      publishers[grant.id] = publisher
      publisher.status = { [weak self] value in self?.status[grant.id] = value }
      publisher.start { [weak self] reply in self?.readLocal(allowCache: true, completion: reply) }
    } catch { status[grant.id] = "Unable to start listener" }
  }

  func revoke(_ grant: UsagePeer) {
    var new = config
    new.grants.removeAll { $0.id == grant.id }
    guard save(new) else { return }
    publishers.removeValue(forKey: grant.id)?.stop()
    status[grant.id] = nil
    message = "Access revoked for \(grant.label)."
  }

  func copyCode(_ grant: UsagePeer) {
    var current = grant
    current.host = address
    guard UsageClipboard.copy(current.code) else {
      message = "Could not copy the code. Try again."
      return
    }
    message = "Copied for 90 seconds. This private key stays valid until you revoke it."
  }

  func connect(_ code: String, addressOverride: String) {
    guard loaded, !testing else { return }
    do {
      var peer = try UsagePeer.parse(code)
      let host = addressOverride.trimmingCharacters(in: .whitespacesAndNewlines)
      if !host.isEmpty {
        peer.host = host
        peer.label = host
        peer = try UsagePeer.parse(peer.code)
      }
      guard !grants.contains(where: { $0.id == peer.id }) else {
        throw Problem("Use this code on the other Mac.")
      }
      guard sources.count < 8 || sources.contains(where: { $0.matchesSource(peer) }) else {
        throw Problem("Remove a source before adding another.")
      }
      let candidate = peer
      let test = UsageFetch(peer: candidate)
      pending = test
      testing = true
      message = "Testing encrypted connection…"
      test.start { [weak self, weak test] report in
        guard let self, let test, self.pending === test else { return }
        self.pending = nil
        self.testing = false
        guard let report else {
          self.message = "Connection failed. Check the code, address and firewall."
          return
        }
        var new = self.config
        new.sources.removeAll {
          $0.matchesSource(candidate)
        }
        new.sources.append(candidate)
        guard self.save(new) else { return }
        self.recentTest = (candidate.id, report, .now())
        self.status[candidate.id] = "Connected"
        self.message = "Connected to \(candidate.host)."
        self.sourcesChanged()
      }
    } catch { message = error.localizedDescription }
  }

  private var recentTest: (UUID, UsageReport, DispatchTime)?
  func remove(_ source: UsagePeer) {
    var new = config
    new.sources.removeAll { $0.id == source.id }
    guard save(new) else { return }
    if let test = pending, test.peer.matchesSource(source) {
      pending = nil
      testing = false
      test.cancel()
    }
    status[source.id] = nil
    recentTest = nil
    message = "Source removed."
    sourcesChanged()
  }
  private func sourcesChanged() {
    revision = UUID()
    let old = fetches
    fetches.removeAll()
    for fetch in old.values { fetch.cancel() }
    changed()
  }

  private func readLocal(allowCache: Bool, completion: @escaping (UsageReport) -> Void) {
    queue.async { [self] in
      let report: UsageReport
      if allowCache, let cached, Date().timeIntervalSince(cached.updated) < 10,
        Calendar.current.isDateInToday(cached.updated)
      {
        report = cached
      } else {
        report = reader.read()
        cached = report
      }
      DispatchQueue.main.async { completion(report) }
    }
  }

  // Publish local results as soon as they are ready, even if a remote Mac sleeps.
  func refresh(_ update: @escaping (Usage, SharedUsage?, Bool) -> Void) {
    let generation = revision
    let peers = sources
    var local: UsageReport?
    var remote: [UUID: UsageReport] = [:]
    var remaining = peers.count
    func deliver() {
      guard generation == revision, let local else { return }
      let localStats = UsageReport.summarize([local])
      if peers.isEmpty {
        update(localStats, nil, true)
        return
      }
      if remaining > 0 {
        update(localStats, SharedUsage(refreshing: true), false)
        return
      }
      let reports = peers.compactMap { remote[$0.id] }
      let shared = SharedUsage(
        remote: reports.isEmpty ? nil : UsageReport.summarize(reports),
        combined: UsageReport.summarize([local] + reports),
        online: peers.filter { remote[$0.id] != nil }.map(\.label),
        offline: peers.filter { remote[$0.id] == nil }.map(\.label))
      update(localStats, shared, true)
    }
    readLocal(allowCache: false) { report in
      local = report
      deliver()
    }
    for peer in peers {
      if let (id, report, received) = recentTest, id == peer.id, DispatchTime.now() < received + 2 {
        remote[id] = report
        remaining -= 1
        continue
      }
      let fetch = UsageFetch(peer: peer)
      fetches[peer.id] = fetch
      fetch.start { [weak self] report in
        guard let self, self.revision == generation else { return }
        self.fetches[peer.id] = nil
        self.status[peer.id] = report == nil ? "Offline" : "Connected"
        remote[peer.id] = report
        remaining -= 1
        if remaining == 0 { deliver() }
      }
    }
  }
}
