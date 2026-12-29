import Foundation

public struct CommandResult: Sendable {
  public var status: Int32, stdout: Data, stderr: Data
  public var output: String { String(decoding: stdout, as: UTF8.self) }
  public var errors: String { String(decoding: stderr, as: UTF8.self) }
}
public enum CommandFailure: Error, Equatable, Sendable { case timedOut, couldNotStart(String) }

#if !os(Windows)
/// Runs a command with input, a time limit and real cancellation: cancelling the Task kills the command and what it started.
public enum CommandRunner {
  public static func run(_ executable: URL, _ arguments: [String], stdin: Data = Data(), environment: [String: String]? = nil,
                         folder: URL? = nil, timeout: TimeInterval = 120) async throws -> CommandResult {
    try Task.checkCancellation()
    let scratch = folder == nil ? try scratchFolder() : nil    // an empty place to work in, so nothing nearby is picked up
    defer { if let scratch { try? FileManager.default.removeItem(at: scratch) } }
    let job = Job(executable, arguments, environment, folder ?? scratch!)
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { c in
        DispatchQueue.global(qos: .userInitiated).async { job.start(stdin, timeout, c) }
      }
    } onCancel: { job.stop(CancellationError()) }
  }

  static func scratchFolder() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("andthen-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    return u
  }

  // MARK: Finding commands. Apps started from the Dock do not get the shell's PATH.
  static var usualFolders: [String] {
    let home = NSHomeDirectory()
    return ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.claude/local"]
  }
  public static func find(_ name: String) async -> URL? {
    if let hit = usualFolders.map({ "\($0)/\(name)" }).first(where: FileManager.default.isExecutableFile) { return URL(fileURLWithPath: hit) }
    guard name.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) }),
          let r = try? await run(URL(fileURLWithPath: "/bin/zsh"), ["-lc", "command -v \(name)"], timeout: 10) else { return nil }
    let path = r.output.split(separator: "\n").last.map(String.init) ?? ""
    return path.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
  }
  /// The child's environment: no API keys, so the writer's own signed-in plan is used, and a PATH that finds node and friends.
  static func environment(_ base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
    var env = base
    for k in ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "OPENAI_API_KEY", "CODEX_API_KEY", "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT"] { env[k] = nil }
    env["PATH"] = (usualFolders + [base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")
    return env
  }
}

private final class Job: @unchecked Sendable {
  private let lock = NSLock(), process = Process(), readers = DispatchGroup()
  private var out = Data(), err = Data(), failure: Error?, launched = false, ended = false

  init(_ exe: URL, _ args: [String], _ env: [String: String]?, _ folder: URL) {
    process.executableURL = exe; process.arguments = args; process.currentDirectoryURL = folder
    if let env { process.environment = env }
  }

  func start(_ input: Data, _ timeout: TimeInterval, _ c: CheckedContinuation<CommandResult, Error>) {
    let i = Pipe(), o = Pipe(), e = Pipe()
    process.standardInput = i; process.standardOutput = o; process.standardError = e
    let limit = DispatchWorkItem { [weak self] in self?.stop(CommandFailure.timedOut) }
    process.terminationHandler = { [self] _ in
      DispatchQueue.global(qos: .userInitiated).async { [self] in
        limit.cancel()
        signal(SIGKILL)                                     // anything it left running would hold the pipes open
        _ = readers.wait(timeout: .now() + 2)
        lock.lock(); ended = true
        let r = CommandResult(status: process.terminationStatus, stdout: out, stderr: err), f = failure
        lock.unlock()
        if let f { c.resume(throwing: f) } else { c.resume(returning: r) }
      }
    }
    lock.lock()
    if let failure { lock.unlock(); return c.resume(throwing: failure) }
    do { try process.run() } catch {
      lock.unlock(); return c.resume(throwing: CommandFailure.couldNotStart(error.localizedDescription))
    }
    launched = true
    lock.unlock()
    try? i.fileHandleForReading.close(); try? o.fileHandleForWriting.close(); try? e.fileHandleForWriting.close()
    read(o) { self.out.append(contentsOf: $0) }
    read(e) { self.err.append(contentsOf: $0) }
    DispatchQueue.global(qos: .userInitiated).async {
      let fd = i.fileHandleForWriting.fileDescriptor
      _ = fcntl(fd, F_SETNOSIGPIPE, 1)
      input.withUnsafeBytes { b in
        var n = 0
        while n < b.count { let w = write(fd, b.baseAddress! + n, b.count - n); if w <= 0 { if errno == EINTR { continue }; break }; n += w }
      }
      try? i.fileHandleForWriting.close()
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: limit)
  }

  private func read(_ pipe: Pipe, _ add: @escaping (UnsafeRawBufferPointer) -> Void) {
    readers.enter()
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      let fd = pipe.fileHandleForReading.fileDescriptor
      let buf = UnsafeMutableRawBufferPointer.allocate(byteCount: 65536, alignment: 1)
      defer { buf.deallocate(); try? pipe.fileHandleForReading.close(); readers.leave() }
      while true {
        let n = Darwin.read(fd, buf.baseAddress, buf.count)
        if n < 0 && errno == EINTR { continue }
        if n <= 0 { return }
        lock.lock(); add(UnsafeRawBufferPointer(rebasing: buf[0..<n])); lock.unlock()
      }
    }
  }

  func stop(_ why: Error) {
    lock.lock()
    guard !ended, failure == nil else { lock.unlock(); return }
    failure = why
    let live = launched
    lock.unlock()
    guard live else { return }
    signal(SIGTERM)
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) { [self] in
      lock.lock(); let done = ended; lock.unlock()
      if !done { signal(SIGKILL) }
    }
  }
  private func signal(_ s: Int32) {
    let pid = process.processIdentifier
    guard pid > 1 else { return }
    if kill(-pid, s) != 0, process.isRunning { kill(pid, s) }   // the whole group when it leads one
  }
}
#endif
