import Foundation
import ATCore
#if os(Windows)
import CWin
#endif

/// Runs `hooks/<event name>` with the event as JSON on stdin. Returns at once; hooks run in the background, four at a time.
/// On Windows the file is `<event name>.exe`, `.cmd` or `.bat`.
/// Only a regular executable file that belongs to the user, and that nobody else can change, is run.
public final class HookRunner: @unchecked Sendable {
  private let folder: URL, timeout: Double
  private let queue = OperationQueue()
  public convenience init(folder: URL = ATPaths.hooks) { self.init(folder: folder, timeout: 30) }
  init(folder: URL, timeout: Double) {
    self.folder = folder; self.timeout = timeout
    queue.maxConcurrentOperationCount = 4
    queue.qualityOfService = .utility
  }

  public func fire(_ event: AgentEvent) {
    guard queue.operationCount < 64 else { return }
    queue.addOperation { [self] in
      #if os(Windows)
      guard let problem = run(event) else { return }
      NSLog("And Then hook \(event.name.rawValue): \(problem)")
      #else
      let path = folder.appendingPathComponent(event.name.rawValue).path
      guard let problem = run(path, event) else { return }
      NSLog("And Then hook %@: %@", event.name.rawValue, problem)
      #endif
    }
  }

  #if os(Windows)
  /// nil when there is no hook or it went well.
  private func run(_ event: AgentEvent) -> String? {
    guard let hook = ["exe", "cmd", "bat"].map({ folder.appendingPathComponent("\(event.name.rawValue).\($0)") }).first(where: { Win.kind($0) != .missing }) else { return nil }
    guard Win.kind(hook) == .file else { return "not run, because it is not a regular file" }
    guard let json = Wire.line(["event": event.name.rawValue, "payload": event.payload]) else { return "could not write the event" }
    var env = ProcessInfo.processInfo.environment
    Win.set("ANDTHEN_EVENT", event.name.rawValue, in: &env)
    let path = Win.path(hook), start = hook.pathExtension == "exe" ? (hook, "\"\(path)\"") : Win.prompt("\"\(path)\"")
    do {
      let r = try Win.Command(start.0, line: start.1, environment: env, folder: folder).finish(json, timeout: timeout)
      if r.late { return "stopped after \(Int(timeout)) seconds" }
      return r.status == 0 ? nil : "ended with exit code \(r.status)"
    } catch { return "not run: \(error.localizedDescription)" }
  }
  #else
  /// nil when there is no hook or it went well.
  private func run(_ path: String, _ event: AgentEvent) -> String? {
    var i = stat()
    guard lstat(path, &i) == 0 else { return nil }
    guard i.st_mode & S_IFMT == S_IFREG else { return "not run, because it is not a regular file" }
    guard i.st_uid == getuid() else { return "not run, because it belongs to another user" }
    guard i.st_mode & 0o022 == 0 else { return "not run, because other users can change it (chmod go-w)" }
    guard i.st_mode & S_IXUSR != 0 else { return "not run, because it is not executable (chmod +x)" }

    // An unlinked file as stdin: a hook that never reads it cannot block us or raise SIGPIPE.
    var name = Array((NSTemporaryDirectory() + "andthen-hook-XXXXXX").utf8CString)
    let input = mkstemp(&name)
    guard input >= 0 else { return "no temporary file: \(String(cString: strerror(errno)))" }
    defer { close(input) }
    unlink(name)
    guard let json = Wire.line(["event": event.name.rawValue, "payload": event.payload]), Wire.writeAll(input, json), lseek(input, 0, SEEK_SET) == 0 else { return "could not write the event" }

    // posix_spawn rather than Process, to give the hook its own group and stop everything it started.
    var files: posix_spawn_file_actions_t?, attr: posix_spawnattr_t?
    posix_spawn_file_actions_init(&files); posix_spawnattr_init(&attr)
    defer { posix_spawn_file_actions_destroy(&files); posix_spawnattr_destroy(&attr) }
    posix_spawn_file_actions_adddup2(&files, input, 0)
    posix_spawn_file_actions_addopen(&files, 1, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_addopen(&files, 2, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_addchdir_np(&files, folder.path)
    posix_spawnattr_setpgroup(&attr, 0)
    var none = sigset_t(), usual = sigset_t()
    sigemptyset(&none); sigfillset(&usual)
    posix_spawnattr_setsigmask(&attr, &none); posix_spawnattr_setsigdefault(&attr, &usual)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
    var env = ProcessInfo.processInfo.environment
    env["ANDTHEN_EVENT"] = event.name.rawValue
    var argv: [UnsafeMutablePointer<CChar>?] = [strdup(path), nil]
    var envp: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
    defer { (argv + envp).forEach { free($0) } }
    var pid = pid_t()
    let e = posix_spawn(&pid, path, &files, &attr, &argv, &envp)
    guard e == 0 else { return e == ENOEXEC ? "not run, because it has no #! first line" : "not run: \(String(cString: strerror(e)))" }

    var status: Int32 = 0
    let deadline = Date().addingTimeInterval(timeout)
    var asked = false
    while true {
      let r = waitpid(pid, &status, WNOHANG)
      if r == pid || (r < 0 && errno != EINTR) { break }
      if Date() > deadline.addingTimeInterval(1) { kill(-pid, SIGKILL) } else if !asked, Date() > deadline { asked = true; kill(-pid, SIGTERM) }
      usleep(20_000)
    }
    if asked { kill(-pid, SIGKILL); return "stopped after \(Int(timeout)) seconds" }
    return status == 0 ? nil : "ended with \(status & 0x7f == 0 ? "exit code \((status >> 8) & 0xff)" : "signal \(status & 0x7f)")"
  }
  #endif
}
