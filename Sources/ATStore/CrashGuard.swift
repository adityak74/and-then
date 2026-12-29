import ATCore
import Foundation

/// Knows whether the last run ended without saying goodbye, from a small file that exists only while the app runs.
public final class CrashGuard {
  #if os(Windows)
  typealias PID = UInt32
  private static var me: PID { PID(ProcessInfo.processInfo.processIdentifier) }
  #else
  typealias PID = pid_t
  private static var me: PID { getpid() }
  #endif
  private let marker: URL
  private var active = false
  public init(root: URL = ATPaths.root) { marker = root.appendingPathComponent("running") }

  /// True if the last run ended badly. A second copy of the app running right now does not count as a crash.
  public func begin() -> Bool {
    guard !active else { return false }
    let last = try? String(contentsOf: marker, encoding: .utf8)
    if let last, let pid = last.split(separator: " ").first.flatMap({ PID($0) }), pid != Self.me, last == Self.identity(pid) { return false }
    active = true
    try? FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? Self.identity(Self.me)?.write(to: marker, atomically: true, encoding: .utf8)
    return last != nil
  }
  public func end() {
    if active { try? FileManager.default.removeItem(at: marker) }
    active = false
  }

  /// Process id and start time, because ids are reused.
  static func identity(_ pid: PID) -> String? {
    #if os(Windows)
    let t = Win.started(pid)
    return t == 0 ? nil : "\(pid) \(t)"
    #else
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
    return "\(pid) \(info.pbi_start_tvsec).\(info.pbi_start_tvusec)"
    #endif
  }
}
