#if os(macOS)
  import AppKit

  enum UsageClipboard {
    // Advisory markers for clipboard managers. Set both before publishing
    // the string so observers never see an unmarked intermediate copy.
    static func copy(_ code: String, to board: NSPasteboard = .general, lifetime: TimeInterval = 90)
      -> Bool
    {
      let item = NSPasteboardItem()
      guard item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType")),
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType")),
        item.setString(code, forType: .string)
      else { return false }
      board.clearContents()
      guard board.writeObjects([item]) else { return false }
      let change = board.changeCount
      DispatchQueue.main.asyncAfter(deadline: .now() + lifetime) {
        if board.changeCount == change { board.clearContents() }
      }
      return true
    }
  }
#endif
