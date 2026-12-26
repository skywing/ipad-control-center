import SwiftUI

struct OMLXSettings: View {
  @ObservedObject var server: Server
  @State private var expanded = false
  @State private var address = ""
  @State private var token = ""
  @State private var allowHTTP = false
  @State private var message = ""
  @State private var testing = false

  private var isHTTP: Bool {
    address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("http://")
  }

  var body: some View {
    DisclosureGroup(isExpanded: $expanded) {
      VStack(alignment: .leading, spacing: 10) {
        Text("Custom server").font(.headline)
        TextField("https://server.local:8000", text: $address)
          .onChange(of: address) { _ in
            token = ""
            allowHTTP = false
            message = ""
          }
        SecureField("API key (optional)", text: $token)
        if isHTTP {
          Toggle("Allow unencrypted HTTP", isOn: $allowHTTP)
          Text("HTTP exposes the key and readings on the network. Use only on a trusted LAN.").font(
            .caption
          ).foregroundStyle(.orange)
        }
        HStack {
          Button(testing ? "Testing…" : "Test & use") { test() }
            .disabled(address.isEmpty || (isHTTP && !allowHTTP))
          if server.customServer != nil {
            Button("Use this Mac") {
              do {
                try server.setServer(nil)
                address = ""
                token = ""
                allowHTTP = false
                message = "Using local oMLX settings."
              } catch { message = "Could not remove the saved server." }
            }.help("Remove the custom URL and key from Keychain and use local oMLX settings.")
          }
        }
        if !message.isEmpty {
          Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
      }.padding(.vertical, 8).disabled(testing)
    } label: {
      HStack {
        Text("oMLX server")
        Spacer()
        Text(server.customServer?.serverName ?? "This Mac").lineLimit(1)
          .truncationMode(.middle).foregroundStyle(.secondary)
      }
    }.onChange(of: expanded) { open in
      address = open ? server.customServer?.base.absoluteString ?? "" : ""
      token = ""
      allowHTTP = false
      message = ""
    }.onDisappear {
      expanded = false
      token = ""
    }
  }

  private func test() {
    let candidate: OMLXEndpoint
    do {
      candidate = try OMLXEndpoint(address: address, key: token, allowHTTP: allowHTTP)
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
          token = ""
          message = "Connected. Saved in Keychain."
        } catch { message = "Connected, but could not save in Keychain." }
      } catch {
        message =
          (error as? Problem)?.detail
          ?? "Cannot reach this server. Check its URL, network and TLS certificate."
      }
    }
  }
}
