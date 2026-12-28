import SwiftUI

struct UsageSettings: View {
  @ObservedObject var sharing: UsageSharing
  @State private var name = ""
  @State private var code = ""
  @State private var host = ""
  var body: some View {
    Form {
      Section("Share this Mac’s usage") {
        Text(
          "Create a separate code for each Mac that can read this Mac’s Claude and Codex statistics. Keep codes private. Anyone with a code can read usage until you revoke it."
        ).font(.callout)
        ForEach(sharing.grants) { peer in
          HStack {
            VStack(alignment: .leading) {
              Text(peer.label).bold()
              Text(
                "\(sharing.address):\(String(peer.port)) · \(sharing.status[peer.id] ?? "Starting")"
              )
              .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Copy code") { sharing.copyCode(peer) }
            Button("Revoke", role: .destructive) { sharing.revoke(peer) }
          }
        }
        HStack {
          TextField("Receiving Mac name", text: $name)
          Button("Create code") {
            sharing.grantAccess(to: name)
            name = ""
          }.disabled(name.isEmpty)
        }
      }
      Section("Read usage from another Mac") {
        ForEach(sharing.sources) { peer in
          HStack {
            Text("\(peer.host):\(String(peer.port))")
            Spacer()
            Text(sharing.status[peer.id] ?? "Saved").foregroundStyle(.secondary)
            Button("Remove") { sharing.remove(peer) }
          }
        }
        SecureField("Paste usage code", text: $code)
        TextField("Host override (optional)", text: $host, prompt: Text("aistudio.local"))
        Button(sharing.testing ? "Testing…" : "Test & connect") {
          sharing.connect(code, addressOverride: host)
          code = ""
        }.disabled(sharing.testing || code.isEmpty)
        Text(
          "The host and port are included in the code. Use the override only if the Mac’s host name has changed or cannot be resolved."
        ).font(.caption).foregroundStyle(.secondary)
      }
      if !sharing.message.isEmpty { Text(sharing.message).foregroundStyle(.secondary) }
    }.formStyle(.grouped).frame(minWidth: 520, minHeight: 450).onDisappear { code = "" }
  }
}
