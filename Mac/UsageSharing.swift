import AppKit
import Foundation
import SystemConfiguration

// Configuration and Network.framework callbacks live on the main queue.
// Only the serial reader queue touches JSONL files or the reader's cache.
final class UsageSharing: ObservableObject {
  private let account = "usage-sharing-v1"
  @Published private var config = UsageConfiguration()
  @Published private(set) var status: [UUID: String] = [:]
  @Published private(set) var message = ""
  @Published private(set) var testing = false
  private var loaded = false
  @Published private(set) var listenerStatus = "Off"
  @Published private(set) var changingPort = false
  private var publisher: UsagePublisher?
  var port: UInt16 { config.port }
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
        config = try JSONDecoder().decode(UsageConfiguration.self, from: data)
      }
      loaded = true
      restartPublisher()
    } catch { message = "Cannot load usage settings. Allow Keychain access and restart Companion." }
  }

  private func save(_ new: UsageConfiguration) -> Bool {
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

  @discardableResult
  func grantAccess(to label: String) -> Bool {
    let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
    guard loaded, !changingPort else { return false }
    guard !name.isEmpty, name.count <= 60, grants.count < 8 else {
      message = "Enter a name up to 60 characters. Up to eight Macs can be paired."
      return false
    }
    var new = config
    new.grants.append(UsagePeer(host: address, port: port, label: name))
    guard save(new) else { return false }
    restartPublisher()
    message = "Copy the code to \(name). Keep it private."
    return true
  }

  func changePort(_ text: String) {
    guard loaded, !changingPort else { return }
    do {
      let proposed = try UsageConfiguration.parsePort(text)
      guard proposed != port else { return }
      if grants.isEmpty {
        var updated = config
        updated.setPort(proposed)
        if save(updated) { message = "Port saved. Sharing stays off until you create a code." }
      } else {
        changingPort = true
        message = "Checking port \(proposed)…"
        restartPublisher(proposed: proposed)
      }
    } catch { message = error.localizedDescription }
  }

  // Replace the TLS credential set as a unit. Closing the old listener also
  // terminates in-flight requests before any revoked key can receive a report.
  private func restartPublisher(proposed: UInt16? = nil) {
    publisher?.stop()
    publisher = nil
    guard !grants.isEmpty else {
      listenerStatus = "Off"
      return
    }
    var next = config
    if let proposed { next.setPort(proposed) }
    listenerStatus = "Starting"
    do {
      let listener = try UsagePublisher(grants: next.grants)
      publisher = listener
      listener.status = { [weak self, weak listener] value in
        guard let self, let listener, self.publisher === listener else { return }
        self.listenerStatus = value
        guard let proposed, self.changingPort else { return }
        self.changingPort = false
        guard value == "Listening" else {
          self.restorePort()
          return
        }
        // A source edit may have completed while the listener was binding.
        var updated = self.config
        updated.setPort(proposed)
        guard self.save(updated) else {
          self.restartPublisher()
          return
        }
        self.message = "Port saved. Update the source port on receiving Macs."
      }
      listener.start { [weak self] reply in self?.readLocal(allowCache: true, completion: reply) }
    } catch {
      if changingPort { restorePort() } else { listenerStatus = "Unable to start listener" }
    }
  }

  private func restorePort() {
    changingPort = false
    message = "Port unavailable. Keeping port \(port)."
    restartPublisher()
  }

  func revoke(_ grant: UsagePeer) {
    guard !changingPort else { return }
    var new = config
    new.grants.removeAll { $0.id == grant.id }
    guard save(new) else { return }
    restartPublisher()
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

  func changeSourcePort(_ source: UsagePeer, to text: String) {
    guard sources.contains(where: { $0.id == source.id }) else { return }
    do {
      var updated = source
      updated.port = try UsageConfiguration.parsePort(text)
      guard loaded, !testing else { return }
      testSource(updated, imported: false)
    } catch { message = error.localizedDescription }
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
      testSource(peer, imported: true)
    } catch { message = error.localizedDescription }
  }

  private func testSource(_ candidate: UsagePeer, imported: Bool) {
    let test = UsageFetch(peer: candidate)
    pending = test
    testing = true
    message = "Testing encrypted connection…"
    test.start { [weak self, weak test] report in
      guard let self, let test, self.pending === test else { return }
      self.pending = nil
      guard let report else {
        // An old code may be pasted after its publisher has already upgraded.
        // Never substitute another port for a manual Edit port request.
        if imported, let upgraded = candidate.upgradeCandidate {
          self.testSource(upgraded, imported: false)
          return
        }
        self.testing = false
        self.message = "Connection failed. Check the code, address and firewall."
        return
      }
      self.testing = false
      let verified = candidate.verifiedSource(report: report, imported: imported)
      var new = self.config
      new.sources.removeAll { $0.matchesSource(verified) }
      new.sources.append(verified)
      guard self.save(new) else { return }
      self.recentTest = (verified.id, report, .now())
      self.status[verified.id] = verified.legacyPort.map { "Legacy port \($0)" } ?? "Connected"
      self.message = "Connected to \(verified.host)."
      self.sourcesChanged()
    }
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
      func fetchReport(_ target: UsagePeer) {
        let fetch = UsageFetch(peer: target)
        fetches[peer.id] = fetch
        fetch.start { [weak self] report in
          guard let self, self.revision == generation else { return }
          if report == nil, let oldPort = target.legacyPort {
            var previous = target
            previous.port = oldPort
            previous.legacyPort = nil
            fetchReport(previous)
            return
          }
          if report != nil, target.legacyPort != nil,
            let index = self.sources.firstIndex(where: { $0.id == peer.id })
          {
            var migrated = self.config
            migrated.sources[index].legacyPort = nil
            _ = self.save(migrated)
          }
          self.fetches[peer.id] = nil
          self.status[peer.id] =
            report == nil
            ? "Offline" : (target.port == peer.port ? "Connected" : "Legacy port \(target.port)")
          remote[peer.id] = report
          remaining -= 1
          if remaining == 0 { deliver() }
        }
      }
      fetchReport(peer)
    }
  }
}
