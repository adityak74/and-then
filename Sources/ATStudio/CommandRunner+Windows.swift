#if os(Windows)
import ATCore
import Foundation

/// Runs a command with input, a time limit and real cancellation: cancelling the Task kills the command and what it started.
public enum CommandRunner {
  public static func run(_ executable: URL, _ arguments: [String], stdin: Data = Data(), environment: [String: String]? = nil,
                         folder: URL? = nil, timeout: TimeInterval = 120) async throws -> CommandResult {
    let (exe, first) = try unwrap(executable)
    return try await run(exe, line: Win.commandLine([Win.path(exe)] + first + arguments), stdin, environment, folder, timeout)
  }
  /// A line as the writer would type it in the command prompt.
  static func run(prompt line: String, stdin: Data, environment: [String: String]?, timeout: TimeInterval) async throws -> CommandResult {
    let p = Win.prompt(line)
    return try await run(p.exe, line: p.line, stdin, environment, nil, timeout)
  }

  private static func run(_ exe: URL, line: String, _ stdin: Data, _ environment: [String: String]?, _ folder: URL?, _ timeout: TimeInterval) async throws -> CommandResult {
    try Task.checkCancellation()
    let scratch = folder == nil ? try scratchFolder() : nil    // an empty place to work in, so nothing nearby is picked up
    defer { if let scratch { try? FileManager.default.removeItem(at: scratch) } }
    let command: Win.Command
    do { command = try Win.Command(exe, line: line, environment: environment, folder: folder ?? scratch!) } catch { throw CommandFailure.couldNotStart(error.localizedDescription) }
    let r = await withTaskCancellationHandler {
      await withCheckedContinuation { (c: CheckedContinuation<Win.Command.Ended, Never>) in
        Thread.detachNewThread { c.resume(returning: command.finish(stdin, timeout: timeout)) }
      }
    } onCancel: { command.stop() }
    if r.stopped { throw CancellationError() }
    if r.late { throw CommandFailure.timedOut }
    return CommandResult(status: r.status, stdout: r.out, stderr: r.err)
  }

  static func scratchFolder() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("andthen-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
  }

  // MARK: Finding commands. The PATH an app was started with can be older than what has been installed since.
  static var usualFolders: [String] {
    let env = ProcessInfo.processInfo.environment, home = NSHomeDirectory()
    return ["\(home)/.local/bin", Win.get("APPDATA", in: env).map { "\($0)/npm" }, Win.get("LOCALAPPDATA", in: env).map { "\($0)/Microsoft/WinGet/Links" },
            Win.get("ProgramFiles", in: env).map { "\($0)/nodejs" }].compactMap { $0?.replacingOccurrences(of: "/", with: "\\") }
  }
  public static func find(_ name: String) async -> URL? {
    guard name.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) }) else { return nil }
    for end in [".exe", ".cmd"] {
      for f in usualFolders where FileManager.default.fileExists(atPath: "\(f)\\\(name)\(end)") { return URL(fileURLWithPath: "\(f)\\\(name)\(end)") }
      if let hit = Win.search(name + end) { return hit }
    }
    return nil
  }

  /// npm installs a command as a small .cmd file. The command prompt would mangle quotes and line ends on the way through it,
  /// so what it starts is started directly.
  static func unwrap(_ exe: URL) throws -> (URL, [String]) {
    guard ["cmd", "bat"].contains(exe.pathExtension.lowercased()) else { return (exe, []) }
    let text = (try? String(contentsOf: exe, encoding: .utf8)) ?? "", n = text as NSString, home = exe.deletingLastPathComponent()
    let re = try! NSRegularExpression(pattern: #""%(?:~dp0|dp0%)\\?([^"%]+\.(exe|js|cjs|mjs))""#, options: .caseInsensitive)
    let targets = re.matches(in: text, range: NSRange(location: 0, length: n.length)).map { home.appendingPathComponent(n.substring(with: $0.range(at: 1)).replacingOccurrences(of: "\\", with: "/")) }
    if let script = targets.first(where: { $0.pathExtension.lowercased() != "exe" }) {
      let beside = home.appendingPathComponent("node.exe")
      guard let node = FileManager.default.fileExists(atPath: beside.path) ? beside : Win.search("node.exe") ?? usualFolders.map({ URL(fileURLWithPath: "\($0)\\node.exe") }).first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
        throw CommandFailure.couldNotStart("It needs Node.js, which was not found.")
      }
      return (node, [Win.path(script)])
    }
    guard let program = targets.first(where: { $0.lastPathComponent.lowercased() != "node.exe" }) else { throw CommandFailure.couldNotStart("\(exe.lastPathComponent) is not a kind of command And Then can start.") }
    return (program, [])
  }

  /// The child's environment: no API keys, so the writer's own signed-in plan is used, and a PATH that finds node and friends.
  static func environment(_ base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
    var env = base
    for k in ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "OPENAI_API_KEY", "CODEX_API_KEY", "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT"] { Win.set(k, nil, in: &env) }
    Win.set("PATH", (usualFolders + [Win.get("PATH", in: base) ?? Win.systemFolder]).joined(separator: ";"), in: &env)
    return env
  }
}
#endif
