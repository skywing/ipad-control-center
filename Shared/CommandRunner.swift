#if os(macOS)
  import Foundation
  import Darwin

  // Called on the serial command queue. A child can exit while its descendants
  // still hold stdout open, so both EOF and termination need the same deadline.
  func run(_ path: String, _ args: [String] = [], timeout: Double = 6) throws -> Data {
    let p = Process()
    let out = Pipe()
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    var env = ProcessInfo.processInfo.environment
    env["PATH"] =
      home + "/.local/bin:" + home
      + "/.npm-global/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    p.environment = env
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    let exited = DispatchSemaphore(value: 0)
    p.terminationHandler = { _ in exited.signal() }
    try p.run()
    let deadline = DispatchTime.now() + timeout
    defer {
      try? out.fileHandleForReading.close()
      if p.isRunning {
        p.terminate()
        if exited.wait(timeout: .now() + 0.25) == .timedOut, p.isRunning {
          kill(p.processIdentifier, SIGKILL)
          _ = exited.wait(timeout: .now() + 0.25)
        }
      }
    }
    let timedOut = Problem("Command timed out. Check the Mac before retrying.")
    let readError = Problem("Cannot read command output.")
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 32768)
    var pipe = pollfd(
      fd: out.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
    while true {
      let now = DispatchTime.now()
      guard now < deadline else { throw timedOut }
      let ms = (deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000 + 1
      let ready = poll(&pipe, 1, Int32(clamping: ms))
      if ready == 0 { throw timedOut }
      if ready < 0 && errno == EINTR { continue }
      guard ready > 0 else { throw readError }
      let count = Darwin.read(pipe.fd, &buffer, buffer.count)
      if count < 0 && errno == EINTR { continue }
      guard count >= 0 else { throw readError }
      if count == 0 { break }
      data.append(buffer, count: count)
    }
    guard exited.wait(timeout: deadline) == .success else { throw timedOut }
    guard p.terminationStatus == 0 else {
      throw Problem("Command failed. Check the app, target and Mac permissions.")
    }
    return data
  }
#endif
