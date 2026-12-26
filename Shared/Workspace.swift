import Foundation

struct Problem: LocalizedError {
  let detail: String
  init(_ message: String) { detail = message }
  var errorDescription: String? { detail }
}

#if os(macOS)
  typealias Object = [String: Any]
  struct Workspace {
    var sessions: [Session] = []
    var current: String?
    var folder: String?
    init(_ tree: Object, _ status: Object) {
      let blocked = (status["overlays"] as? [Any])?.isEmpty == false
      for space in tree["spaces"] as? [Object] ?? [] {
        for tab in space["tabs"] as? [Object] ?? [] {
          for term in tab["terminals"] as? [Object] ?? [] {
            guard let id = term["terminal"] as? String, let pane = term["pane"] as? String else {
              continue
            }
            sessions.append(
              Session(
                id: id, pane: pane, app: term["app"] as? String ?? "Shell",
                name: term["name"] as? String ?? "", space: space["name"] as? String ?? "Space",
                tab: tab["name"] as? String ?? "Tab", status: term["status"] as? String ?? "idle"))
            if !blocked, space["active"] as? Bool == true, tab["active"] as? Bool == true,
              status["focused_pane"] as? String == pane
            {
              current = id
              if space["machine"] as? String == nil { folder = space["folder"] as? String }
            }
          }
        }
      }
    }
    func validate(_ request: Request) throws -> Session {
      guard let id = request.target, let session = sessions.first(where: { $0.id == id }),
        request.action == .focus || current == id
      else { throw Problem("Focus changed. Select the target again.") }
      if request.action == .prompt {
        guard session.ready else { throw Problem("Select an idle Claude or Codex session.") }
        guard let text = request.message,
          !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= 16000,
          !text.contains("\0")
        else { throw Problem("Enter a prompt of up to 16 KB.") }
      }
      return session
    }
  }
#endif
