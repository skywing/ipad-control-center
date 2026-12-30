import SwiftUI

struct UsageSettings: View {
  @ObservedObject var sharing: UsageSharing
  @State private var name = ""
  @State private var code = ""
  @State private var host = ""
  @State private var port = ""
  @State private var editing: UUID?
  @State private var sourcePort = ""
  var body: some View {
    Form {
      Section("Share this Mac’s usage") {
        HStack {
          TextField("TCP port", text: $port).frame(width: 170)
          Button("Apply") { sharing.changePort(port) }
            .disabled(port == String(sharing.port) || sharing.changingPort)
          Spacer()
          Text(sharing.listenerStatus).foregroundStyle(.secondary)
        }
        Text(
          "One port for all receiving Macs. Default 14335. After changing it, update the source port on each receiving Mac."
        )
        .font(.caption).foregroundStyle(.secondary)
        Text(
          "Create a separate code for each Mac that can read this Mac’s Claude and Codex statistics. Keep codes private. Anyone with a code can read usage until you revoke it."
        ).font(.callout)
        ForEach(sharing.grants) { peer in
          HStack {
            VStack(alignment: .leading) {
              Text(peer.label).bold()
              Text("\(sharing.address):\(String(peer.port))")
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Copy code") { sharing.copyCode(peer) }.disabled(
              sharing.listenerStatus != "Listening")
            Button("Revoke", role: .destructive) { sharing.revoke(peer) }.disabled(
              sharing.changingPort)
          }
        }
        HStack {
          TextField("Receiving Mac name", text: $name)
          Button("Create code") {
            if sharing.grantAccess(to: name) { name = "" }
          }.disabled(
            name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sharing.changingPort
              || port != String(sharing.port))
        }
      }
      Section("Read usage from another Mac") {
        ForEach(sharing.sources) { peer in
          HStack {
            Text("\(peer.host):\(String(peer.port))")
            Spacer()
            Text(sharing.status[peer.id] ?? "Saved").foregroundStyle(.secondary)
            Button("Edit port") {
              editing = peer.id
              sourcePort = String(peer.port)
            }.disabled(sharing.testing)
            Button("Remove") { sharing.remove(peer) }
          }
          if editing == peer.id {
            HStack {
              TextField("Source port", text: $sourcePort)
              Button("Cancel") { editing = nil }
              Button("Test & save") {
                sharing.changeSourcePort(peer, to: sourcePort)
                editing = nil
              }.disabled(sharing.testing)
            }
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

    }.formStyle(.grouped).frame(minWidth: 540, minHeight: 480)
      .safeAreaInset(edge: .bottom) {
        if !sharing.message.isEmpty {
          Text(sharing.message).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).background(.bar)
        }
      }
      .onAppear { port = String(sharing.port) }
      .onChange(of: sharing.port) { port = String($0) }
      .onChange(of: sharing.changingPort) { if !$0 { port = String(sharing.port) } }
      .onDisappear {
        code = ""
        editing = nil
      }
  }
}
