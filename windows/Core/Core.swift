import ATCore
import ATStore
import ATBridge
import ATStudio
import CWin
import Foundation
#if os(Windows)
private func copy(_ s: String) -> UnsafeMutablePointer<CChar>? { _strdup(s) }
#else
private func copy(_ s: String) -> UnsafeMutablePointer<CChar>? { strdup(s) }
private func cw_run_main_queue() {}
#endif

// The door between the Windows app and the shared core. Everything that passes is UTF-8 JSON.
// A call is a method name and an object. The answer is {"ok": value} or {"error": "a plain sentence"}.

typealias Object = [String: Any]
/// Where answers to slow calls and events go: a call's number with its answer, or 0 with {"event": name, …}.
typealias Listener = @convention(c) (Int64, UnsafePointer<CChar>) -> Void

/// The thread that calls this first loaded the library, so it is Swift's main thread. It stays here until the program ends.
@_cdecl("at_main") public func at_main() { cw_run_main_queue() }
@_cdecl("at_listen") public func at_listen(_ f: @escaping @convention(c) (Int64, UnsafePointer<CChar>) -> Void) { Core.shared.listener = f }
/// Answers at once. The answer must be given back to `at_free`.
@_cdecl("at_now") public func at_now(_ method: UnsafePointer<CChar>, _ json: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>? {
  let reply = Core.shared.now(String(cString: method), Core.object(json))
  return copy(reply)
}
/// Answers through the listener, on some other thread. `at_stop` with the same number gives it up.
@_cdecl("at_later") public func at_later(_ id: Int64, _ method: UnsafePointer<CChar>, _ json: UnsafePointer<CChar>) { Core.shared.later(id, String(cString: method), Core.object(json)) }
@_cdecl("at_stop") public func at_stop(_ id: Int64) { Core.shared.stop(id) }
@_cdecl("at_free") public func at_free(_ p: UnsafeMutablePointer<CChar>?) { free(p) }

final class Core: @unchecked Sendable {
  static let shared = Core()
  var listener: Listener?
  private let lock = NSLock()
  private var running: [Int64: Task<Void, Never>] = [:]
  let store = DiskStore(), crash = CrashGuard(), hooks = HookRunner()
  let settings = Box(ModelSettings()), auths = Guarded<[String: DriveAuth]>([:])
  private(set) lazy var studio: Studio = { let s = settings; return Studio(settings: { s.get() }) }()
  private(set) lazy var host = Host(self)
  private(set) lazy var server = BridgeServer(host: host)

  static func object(_ p: UnsafePointer<CChar>) -> Object { ((try? JSONSerialization.jsonObject(with: Data(bytes: p, count: strlen(p)))) as? Object) ?? [:] }
  static func text(_ o: Object) -> String {
    guard JSONSerialization.isValidJSONObject(o), let d = try? JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes) else { return #"{"error":"And Then could not put its answer into words. This is a bug."}"# }
    return String(decoding: d, as: UTF8.self)
  }

  func now(_ method: String, _ p: Object) -> String {
    guard let f = Self.quick[method] else { return Self.text(["error": "There is no \(method)."]) }
    do { return Self.text(["ok": try f(self, Params(p))]) } catch { return Self.text(["error": error.localizedDescription]) }
  }
  func later(_ id: Int64, _ method: String, _ p: Object) {
    lock.lock(); defer { lock.unlock() }
    let work = Params(p)
    running[id] = Task { [self] in
      var reply: Object
      if let f = Self.slow[method] {
        do { reply = ["ok": try await f(self, work)] } catch is CancellationError { reply = ["cancelled": true] } catch { reply = ["error": error.localizedDescription] }
      } else { reply = ["error": "There is no \(method)."] }
      lock.withLock { running[id] = nil }
      send(id, reply)
    }
  }
  func stop(_ id: Int64) { lock.withLock { running[id] }?.cancel() }
  func send(_ id: Int64, _ o: Object) { listener.map { f in Self.text(o).withCString { f(id, $0) } } }
  func tell(_ event: String, _ more: Object = [:]) { send(0, more.merging(["event": event]) { a, _ in a }) }

  typealias Quick = (Core, Params) throws -> Any
  typealias Slow = (Core, Params) async throws -> Any
  static let quick: [String: Quick] = [library, studioQuick, syncQuick, agents].reduce(into: [:]) { $0.merge($1) { a, _ in a } }
  static let slow: [String: Slow] = [librarySlow, studioSlow, syncSlow, storySlow].reduce(into: [:]) { $0.merge($1) { a, _ in a } }
}

/// What a call was given. Asking for something that is missing is an error, not a crash.
struct Params: @unchecked Sendable {
  let all: Object
  init(_ o: Object) { all = o }
  func string(_ k: String) throws -> String { guard let s = all[k] as? String else { throw ATError("\(k) is missing.") }; return s }
  func maybe(_ k: String) -> String? { all[k] as? String }
  func int(_ k: String) throws -> Int { guard let n = all[k] as? NSNumber else { throw ATError("\(k) is missing.") }; return n.intValue }
  func flag(_ k: String) -> Bool { (all[k] as? NSNumber)?.boolValue ?? false }
  func value<T: Decodable>(_ k: String, _ type: T.Type = T.self) throws -> T {
    guard let v = all[k] else { throw ATError("\(k) is missing.") }
    return try JSONDecoder().decode([T].self, from: JSONSerialization.data(withJSONObject: [v]))[0]
  }
}
/// A Swift value as plain JSON.
func plain<T: Encodable>(_ v: T) throws -> Any { (try JSONSerialization.jsonObject(with: JSONEncoder().encode([v])) as! [Any])[0] }
