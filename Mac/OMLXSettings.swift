import SwiftUI
import UniformTypeIdentifiers

struct OMLXSettings: View {
  @ObservedObject var server: Server
  @State private var address = ""
  @State private var token = ""
  @State private var original: OMLXEndpoint?
  @State private var reuseKey = false
  @State private var allowHTTP = false
  @State private var customTrust = false
  @State private var root: OMLXRoot?
  @State private var message = ""
  @State private var testing = false

  private var isHTTP: Bool {
    address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("http://")
  }
  private var canReuseKey: Bool {
    !isHTTP && original?.base.absoluteString == address && original?.hasKey == true
  }

  var body: some View {
    Form {
      Section("Server") {
        TextField(
          "Base URL",
          text: Binding(
            get: { address },
            set: { value in
              address = value
              token = ""
              reuseKey = false
              allowHTTP = false
              root = nil
              customTrust = false
              message = ""
            }), prompt: Text("https://server.local:18443"))
        if canReuseKey {
          Toggle("Use existing API key for this address", isOn: $reuseKey)
        }
        if !canReuseKey || !reuseKey { SecureField("API key (optional)", text: $token) }
        if isHTTP {
          Toggle("Allow unencrypted HTTP", isOn: $allowHTTP)
          Text("HTTP exposes the key and readings on the network.").foregroundStyle(.orange)
        }
      }
      if !isHTTP {
        Section("Certificate trust") {
          Picker("Trust", selection: $customTrust) {
            Text("System default").tag(false)
            Text("Custom root CA").tag(true)
          }.pickerStyle(.segmented).labelsHidden().onChange(of: customTrust) { _ in message = "" }
          if customTrust {
            if let root {
              Text(root.name).font(.headline)
              Text("Expires \(root.expires.formatted(date: .abbreviated, time: .omitted))")
              Text("SHA-256  " + root.fingerprint).font(.system(.caption, design: .monospaced))
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
              Button(root == nil ? "Import certificate…" : "Replace…") { chooseCertificate() }
              if root != nil {
                Button("Remove") {
                  root = nil
                  customTrust = false
                  message = "Test & use to save system trust."
                }
              }
            }
            Text(
              "Choose a public root CA (.pem, .crt, .cer or .der). Check its fingerprint before saving. Never select a private key."
            )
            .font(.callout).foregroundStyle(.secondary)
          } else {
            Text("Use the certificates trusted by macOS.").font(.callout).foregroundStyle(
              .secondary)
          }
          Text(
            "Custom trust applies only to Companion’s oMLX requests. Your browser uses its own trust settings."
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
      Section {
        HStack {
          Button(testing ? "Testing…" : "Test & use") { test() }
            .disabled(address.isEmpty || (isHTTP && !allowHTTP) || (customTrust && root == nil))
            .keyboardShortcut(.defaultAction)
          if server.customServer != nil {
            Button("Use this Mac") {
              do {
                try server.setServer(nil)
                load()
                message = "Using local oMLX settings."
              } catch { message = "Could not remove the saved server." }
            }.help(
              "Remove the custom URL, key and root CA from Keychain and use local oMLX settings.")
          }
        }
        if !message.isEmpty { Text(message).fixedSize(horizontal: false, vertical: true) }
      } header: {
        Text("Active server · " + (server.customServer?.serverName ?? "This Mac"))
      }
    }.formStyle(.grouped).disabled(testing).frame(minWidth: 530, minHeight: 500)
      .onAppear { if !testing { load() } }
      .onDisappear { token = "" }
  }

  private func load() {
    let local = try? OMLXEndpoint.local()
    original = server.customServer ?? (local?.isHTTPS == true ? local : nil)
    address = original?.base.absoluteString ?? OMLXEndpoint.suggestedAddress
    reuseKey = canReuseKey
    token = ""
    allowHTTP = false
    message = ""
    customTrust = original?.rootDER != nil
    root = nil
    if let data = original?.rootDER {
      do { root = try OMLXRoot(data) } catch { message = error.localizedDescription }
    }
  }

  private func chooseCertificate() {
    let panel = NSOpenPanel()
    panel.title = "Choose a public root CA"
    panel.allowedContentTypes = ["pem", "crt", "cer", "der"].compactMap {
      UTType(filenameExtension: $0)
    }
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
        throw Problem("Select a certificate file.")
      }
      let file = try FileHandle(forReadingFrom: url)
      defer { try? file.close() }
      root = try OMLXRoot(file.read(upToCount: 65537) ?? Data())
      message = "Test & use to save this certificate."
    } catch {
      root = nil
      message = (error as? Problem)?.detail ?? "Could not read this certificate."
    }
  }

  private func test() {
    let candidate: OMLXEndpoint
    do {
      guard !customTrust || root != nil else { throw Problem("Import a root CA first.") }
      let selected = customTrust ? root : nil
      if canReuseKey, reuseKey, let original {
        candidate = try original.changingRoot(selected)
      } else {
        candidate = try OMLXEndpoint(
          address: address, key: token, allowHTTP: allowHTTP, root: selected)
      }
    } catch {
      message = error.localizedDescription
      return
    }
    testing = true
    message = ""
    Task { @MainActor in
      defer { testing = false }
      do {
        let reading = try await candidate.read()
        do {
          try server.setServer(candidate, reading: reading)
          load()
          message = "Connected. Saved in Keychain."
        } catch { message = "Connected, but could not save in Keychain." }
      } catch {
        message =
          (error as? Problem)?.detail
          ?? "Cannot connect. Check the URL, certificate hostname, root CA and network."
      }
    }
  }
}
