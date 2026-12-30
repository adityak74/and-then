import AppKit
import ATCore
import ATStore
import SwiftUI

/// New versions of the app. One quiet line says there is one; nothing is downloaded or changed until the writer says so.
extension AppModel {
  static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
  static let site = URL(string: "https://adityakarnam.com/and-then/#install")!
  /// Only a released copy looks by itself. One built from source looks when it is asked to.
  static let released = Bundle.main.object(forInfoDictionaryKey: "ATReleased") as? Bool == true

  var updater: Updater {
    // Test runs may be pointed at a stand-in on this Mac.
    let stand = Prefs.isTest ? ProcessInfo.processInfo.environment["ANDTHEN_RELEASES"].flatMap(URL.init(string:)) : nil
    return Updater(app: Bundle.main.bundleURL, current: AppModel.version, releases: stand ?? Updater.releases)
  }

  /// Every time the app opens, and about once an hour while it stays open.
  func watchForUpdates(opening: Bool = true) {
    guard AppModel.released else { return }
    after("update", opening ? 5 : 3_600) { [weak self] in
      guard let self else { return }
      if opening { if self.prefs.updates { self.lookForUpdate(asked: false) } } else { self.lookIfDue() }
      self.watchForUpdates(opening: false)
    }
  }
  /// Timers stand still while the Mac sleeps, so coming back to the app asks too.
  func lookIfDue() {
    guard AppModel.released, prefs.updates, !updating, update == nil else { return }
    let s = Date().timeIntervalSince(prefs.store.object(forKey: "updateCheck") as? Date ?? .distantPast)
    if s >= 3_500 || s < 0 { lookForUpdate(asked: false) }
  }

  func lookForUpdate(asked: Bool) {
    if updating { if asked { say("The new version is on its way.") }; return }
    if let r = update { offerRestart(r); return }
    prefs.store.set(Date(), forKey: "updateCheck")
    let u = updater
    Task {
      do {
        guard let v = try await u.check() else { if asked { say("You have the newest version, \(AppModel.version).") }; return }
        if asked { offer(v) } else { offerWhenQuiet(v) }
      } catch { if asked { say(error is ATError ? plain(error) : "GitHub could not be reached. Check your connection and try again.") } }
    }
  }
  /// Not while words are arriving, not in focus mode, and not about the same version again the same day.
  private func offerWhenQuiet(_ v: String) {
    if prefs.store.string(forKey: "updateTold") == v, let d = prefs.store.object(forKey: "updateToldAt") as? Date, Date().timeIntervalSince(d) < 86_400 { return }
    guard !typing, !focusMode, showing == nil, screen != .firstRun else { after("offer", 20) { [weak self] in self?.offerWhenQuiet(v) }; return }
    prefs.store.set(v, forKey: "updateTold"); prefs.store.set(Date(), forKey: "updateToldAt")
    offer(v)
  }
  private func offer(_ v: String) {
    if updater.canReplace { say("And Then \(v) is ready.", action: "Update and Reopen", lasting: true) { [weak self] in self?.getUpdate(v) } }
    else { say("And Then \(v) is ready.", action: "Get It", lasting: true) { NSWorkspace.shared.open(AppModel.site) } }
  }

  func getUpdate(_ v: String) {
    guard !updating else { return }
    updating = true
    let u = updater, n = edits, getting = "Getting And Then \(v). You can keep writing."
    say(getting, lasting: true)
    Task {
      do {
        let r = try await u.prepare(v)
        updating = false; update = r; drop(getting)
        // Whoever went on writing is asked again; nobody loses the page in the middle of a sentence.
        if edits == n, showing == nil { restart() } else { offerRestart(r) }
      } catch { updating = false; drop(getting); say(error is ATError ? plain(error) : "The download did not finish. Check your connection and try again.", action: "Try Again", lasting: true) { [weak self] in self?.getUpdate(v) } }
    }
  }
  private func offerRestart(_ r: Updater.Ready) { say("And Then \(r.version) is ready. It opens where you are now.", action: "Reopen Now", lasting: true) { [weak self] in self?.restart() } }
  private func drop(_ text: String) { withAnimation(Motion.quick) { notices.removeAll { $0.text == text } } }
  private func restart() { reopening = true; NSApp.terminate(nil) }
  private var handover: Handover { Handover(name: Prefs.isTest ? "test" : "app") }
  private func secrets() -> [Handover.Secret] {
    guard prefs.sync == .drive else { return [] }
    return [("Google Drive", prefs.driveKey.id), ("Google Client", prefs.driveClient)].compactMap { what, account in
      let k = Prefs.keychain(what)
      guard !account.isEmpty, let v = (try? k.get(account)) ?? nil else { return nil }
      return .init(service: k.service, account: account, value: v)
    }
  }
  /// The first start after an update: what the old version kept in the keychain becomes this one's.
  func takeOver() {
    for s in handover.take() where s.service.hasPrefix("And Then ") { try? Keychain(service: s.service).set(s.value, for: s.account) }
  }
  /// The last thing before the app goes: hands the new version to the helper that puts it in place.
  func finishUpdate() {
    guard let r = update else { return }
    guard reopening else { updater.tidy(); return }
    let kept = secrets()
    do {
      try handover.leave(kept)
      try updater.swap(r, after: ProcessInfo.processInfo.processIdentifier, reopen: true, home: Prefs.isTest ? ATPaths.root.path : nil)
      // Only the version that put a secret in the keychain may take it out. If the swap fails, this one reads the file again when it opens.
      for s in kept { try? Keychain(service: s.service).delete(s.account) }
    } catch { handover.clear() }
  }
}
