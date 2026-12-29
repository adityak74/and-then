import ATBridge
import ATCore
import Foundation

/// Agents that ask the app something. The app answers with `agentReply`, except for what the core can answer by itself.
final class Host: AgentHost, @unchecked Sendable {
  unowned let core: Core
  private let waiting = Guarded<[Int: CheckedContinuation<Object, Error>]>([:])
  private let numbers = Guarded(0)
  init(_ c: Core) { core = c }

  func handle(method: String, params: [String: Any], agent: String) async throws -> [String: Any] {
    let n = numbers.withLock { $0 += 1; return $0 }
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { k in
        waiting.withLock { $0[n] = k }
        core.tell("agent", ["number": n, "method": method, "params": params, "agent": agent])
        if Task.isCancelled { finish(n, .failure(CancellationError())) }
      }
    } onCancel: { core.tell("agentGone", ["number": n]); finish(n, .failure(CancellationError())) }
  }
  func finish(_ n: Int, _ r: Result<Object, Error>) { waiting.withLock { $0.removeValue(forKey: n) }?.resume(with: r) }
}

extension Core {
  static let agents: [String: Quick] = [
    "listen": { c, _ in try c.server.start(); return true },
    "hush": { c, _ in c.server.stop(); return true },
    "listeners": { c, _ in c.server.listeningAgents },
    "agentReply": { c, p in
      let n = try p.int("number")
      if let e = p.maybe("error") { c.host.finish(n, .failure(ATError(e))) } else { c.host.finish(n, .success(p.all["result"] as? Object ?? [:])) }
      return true
    },
    // Tells agents and hooks what happened.
    "emit": { c, p in
      guard let name = AgentEvent.Name(rawValue: try p.string("name")) else { throw ATError("There is no such event.") }
      let e = AgentEvent(name, p.all["payload"] as? [String: String] ?? [:])
      c.server.emit(e); c.hooks.fire(e)
      return true
    },
  ]
}
