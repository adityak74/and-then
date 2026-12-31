import AppKit
import ATCore
import ATStore
import SwiftUI

extension AppModel {
  private func digest(_ s: String) -> String { var h: UInt64 = 5381; for b in s.utf8 { h = h &* 33 &+ UInt64(b) }; return String(h, radix: 36) }
  func driveAuth() -> DriveAuth { let key = prefs.driveKey; return DriveAuth(clientID: key.id, clientSecret: key.secret, openURL: { u in DispatchQueue.main.async { NSWorkspace.shared.open(u) } }, keychain: Prefs.keychain("Google Drive")) }
  private func remote() throws -> (RemoteStore, URL)? {
    switch prefs.sync {
    case .off: return nil
    case .folder:
      guard !prefs.syncFolder.isEmpty else { throw ATError("Choose a folder to sync with in Settings.") }
      return (FolderRemote(folder: URL(fileURLWithPath: prefs.syncFolder, isDirectory: true)), ATPaths.root.appendingPathComponent("sync-\(digest(prefs.syncFolder)).json"))
    case .drive:
      let a = driveAuth()
      guard a.isSignedIn else { throw ATError("Connect Google Drive in Settings to sync.") }
      return (DriveRemote(auth: a), driveState)
    }
  }
  private var driveState: URL { ATPaths.root.appendingPathComponent("sync-drive-\(digest(prefs.driveKey.id)).json") }
  func signOutOfDrive() { driveAuth().signOut(); try? FileManager.default.removeItem(at: driveState); prefs.sync = .off; prefs.lastSync = nil }

  /// Never holds up writing: everything happens elsewhere and failures are one plain line in Settings and the menu.
  func sync(asked: Bool) {
    if asked { flush() }
    story?.flush()
    guard !syncing else { return }
    let r: (RemoteStore, URL)
    do { guard let x = try remote() else { if asked { say("Saved.") }; return }; r = x } catch { syncError = plain(error); if asked { say(plain(error)) }; return }
    syncing = true
    let engine = SyncEngine(library: store.library, remote: r.0, stateFile: r.1)
    Task {
      do {
        let report = try await engine.sync()
        syncing = false; syncError = nil; prefs.lastSync = Date()
        pulled(report.pulled)
        if !report.conflicts.isEmpty { saidTwice(report.conflicts.count) }
        else if asked { say("Saved and synced.") }
      } catch {
        syncing = false; syncError = plain(error)
        if asked { say("Saved on this Mac. Sync did not finish: \(plain(error))") }
      }
    }
  }
  func saidTwice(_ n: Int) { say(n == 1 ? "Something changed on two Macs at once. Both versions are in your library." : "\(n) things changed on two Macs at once. Both versions of each are in your library.", lasting: true) }
  func refreshLater() { after("sync", 5) { [weak self] in self?.sync(asked: false) } }

  /// Brings changes from elsewhere onto the page, unless the writer has words that are not on disk yet.
  private func pulled(_ ids: [String]) {
    guard !ids.isEmpty else { return }
    refreshPieces()
    if let p = project, ids.contains(p.id) { story?.reload() }
    guard let p = project, ids.contains(p.id) else { return }
    // The title, notes and panels are taken even while the writer types: what is here is saved already, and an old list would undo the new one.
    if let fresh = try? store.projects().first(where: { $0.id == p.id }) { project = fresh; story?.project = fresh; window?.title = fresh.title }
    panels = (try? store.panels(of: p.id)) ?? panels; notes = (try? store.notes(of: p.id)) ?? notes; marks()
    if let v = try? store.voices(of: p.id), v != voices { voices = v; voices.forEach(place); for x in openVoices where x.text == nil && hasRecording(x) { hear(x.id, in: p.id) } }
    guard edits == savedEdits else { return }
    saver.sync {}
    guard let t = try? store.text(of: p.id) else { return }
    if t != editor.text { let y = editor.scroll.contentView.bounds.minY; editor.load(t, kind: p.kind, caret: editor.view.selectedRange().location); editor.scrollTo(y); editor.paint(palette.c); lastDisk = t; voices.forEach(place) }
    study()
  }

  // MARK: History

  func restore(_ s: Snapshot, of p: Project) {
    do {
      if project?.id != p.id || screen != .writing { showing = nil; open(p.id) }
      flush()
      let t = try store.snapshotText(s, of: p.id)
      try store.takeSnapshot(of: p.id, reason: "Before going back")
      showing = nil
      guard t != editor.text else { return }
      editor.apply(t, over: NSRange(location: 0, length: editor.length), name: "Restore Version")
      editor.view.setSelectedRange(NSRange(location: editor.length, length: 0)); editor.center(editor.length)
      save()
    } catch { say(plain(error)) }
  }
}
